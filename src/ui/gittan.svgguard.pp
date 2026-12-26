unit gittan.svgguard;

{** Keeps a hostile SVG from hanging Gittan. BGRASVG draws what a <use>
  or a mask names with no limit but on cycles, so ten groups of ten uses
  of the group before are ten thousand million elements in two kilobytes,
  and a long enough chain of uses overflows the stack. }

{$mode objfpc}{$H+}

interface

uses
  BGRASVG;

{** Whether drawing ASvg draws far more elements than it has, or goes
  deeper than MaxNesting elements, through its uses and masks. }
function SvgTooHeavy(ASvg: TBGRASVG): boolean;

{** Takes the pictures in ASvg (an <image> with a data: address) away
  that together would be decoded to more pixels than one picture may
  have, and those whose size cannot be told before they are decoded: a
  few kilobytes of PNG may be gigabytes of pixels. }
procedure DropLargeImages(ASvg: TBGRASVG);

implementation

uses
  Classes, SysUtils, Types, Math, fgl, base64, BGRABitmapTypes, BGRASVGShapes, BGRASVGType,
  gittan.imagediff, gittan.textfile, gittan.webimages, gittan.imageguard;

const
  { The elements any SVG may draw again through uses and masks, and what
    it may for each element it has. }
  BaseDraws = 1000;
  DrawsPerElement = 10;
  { A mask is a bitmap as large as the drawing, beside what it draws. }
  MaskDraws = 100;
  { Too many, whatever is added. }
  TooMany = 1e15;

type
  TElementCosts = specialize TFPGMap<Pointer, double>;

  TSvgMeter = class
  private
    FCosts: TElementCosts;
    FElements: int64;
    FDepth: integer;
    FTooDeep: boolean;
    function Named(AElement: TSVGElement): double;
    function Cost(AElement: TSVGElement): double;
    function ContentCost(AContent: TSVGContent): double;
  public
    constructor Create;
    destructor Destroy; override;
  end;

constructor TSvgMeter.Create;
begin
  inherited Create;
  FCosts := TElementCosts.Create;
  FCosts.Sorted := True;
end;

destructor TSvgMeter.Destroy;
begin
  FCosts.Free;
  inherited Destroy;
end;

{ What AElement draws of the element it uses and its mask. }
function TSvgMeter.Named(AElement: TSVGElement): double;
var
  Other: TSVGElement;
  NotFound: boolean;
  Url: string;
begin
  Result := 0;
  if AElement.DataLink = nil then
    Exit;
  if AElement is TSVGUse then
  begin
    Other := AElement.DataLink.FindElementByRef(TSVGUse(AElement).XlinkHref, nil);
    if Other <> nil then
      Result := Cost(Other);
  end;
  Url := AElement.mask;
  if Url <> '' then
  begin
    Other := AElement.DataLink.FindElementByRef(Url, True, TSVGMask, NotFound);
    if Other <> nil then
      Result := Result + MaskDraws + Cost(Other);
  end;
end;

{ The elements drawn for AElement, itself included. One that is being
  counted further up, a cycle, is too many: what BGRASVG draws of it
  depends on the way there. }
function TSvgMeter.Cost(AElement: TSVGElement): double;
var
  i: integer;
begin
  if FCosts.Find(AElement, i) then
    Exit(FCosts.Data[i]);
  if FDepth >= MaxNesting then
    FTooDeep := True;
  if FTooDeep then
    Exit(TooMany);
  Inc(FElements);
  FCosts.Add(AElement, TooMany);
  Inc(FDepth);
  Result := 1 + Named(AElement);
  if AElement is TSVGElementWithContent then
    Result := Result + ContentCost(TSVGElementWithContent(AElement).Content);
  Dec(FDepth);
  if Result > TooMany then
    Result := TooMany;
  if FCosts.Find(AElement, i) then
    FCosts.Data[i] := Result;
end;

function TSvgMeter.ContentCost(AContent: TSVGContent): double;
var
  i: integer;
begin
  Result := 0;
  for i := 0 to AContent.ElementCount - 1 do
    if AContent.IsSVGElement[i] then
      Result := Result + Cost(AContent.Element[i]);
end;

function SvgTooHeavy(ASvg: TBGRASVG): boolean;
var
  Meter: TSvgMeter;
  Draws: double;
begin
  Meter := TSvgMeter.Create;
  try
    Draws := Meter.ContentCost(ASvg.Content);
    Result := Meter.FTooDeep or
      (Draws > Meter.FElements * (DrawsPerElement + 1.0) + BaseDraws);
  finally
    Meter.Free;
  end;
end;

{ The pixels of the picture in AUrl, a data: address, by its header; 0
  when it cannot be told. }
function DataImagePixels(const AUrl: string): double;
const
  Mark = 'base64,';
var
  Text: TStringStream;
  Decoder: TBase64DecodingStream;
  Bytes: TMemoryStream;
  Data: RawByteString;
  Size: TPoint;
  p: integer;
begin
  Result := 0;
  { As BGRASVG reads it: right after the first ; or not at all. }
  p := Pos(';', AUrl);
  if (p = 0) or (Copy(AUrl, p + 1, Length(Mark)) <> Mark) then
    Exit;
  try
    Text := TStringStream.Create(Copy(AUrl, p + 1 + Length(Mark), MaxInt));
    try
      Decoder := TBase64DecodingStream.Create(Text, bdmMIME);
      try
        Bytes := TMemoryStream.Create;
        try
          Bytes.CopyFrom(Decoder, Decoder.Size);
          Bytes.Position := 0;
          SetLength(Data, Bytes.Size);
          if Data <> '' then
            Bytes.ReadBuffer(Data[1], Length(Data));
          Bytes.Position := 0;
          { An SVG in it has a size, which says nothing of what it draws;
            nor does the header of an OpenRaster file, a zip that telling
            the format unpacks already, or of a LazPaint file. }
          if IsZipData(Data) or (DetectFileFormat(Bytes) in [ifSvg, ifLazPaint]) or (Pos('<svg', Copy(Data, 1, 4096)) > 0) then
            Exit;
          Bytes.Position := 0;
          Size := GetImageSizeInStream(Bytes);
          Result := Max(Abs(double(Size.X)) * Abs(double(Size.Y)), GifPixels(Data));
        finally
          Bytes.Free;
        end;
      finally
        Decoder.Free;
      end;
    finally
      Text.Free;
    end;
  except
    Result := 0;
  end;
end;

procedure DropLargeImages(ASvg: TBGRASVG);
var
  Pixels: double;

  procedure Look(AContent: TSVGContent; ADepth: integer);
  var
    Element: TSVGElement;
    Image: TSVGImage;
    Own: double;
    i: integer;
  begin
    if ADepth > MaxNesting then
      Exit;
    for i := 0 to AContent.ElementCount - 1 do
    begin
      if not AContent.IsSVGElement[i] then
        Continue;
      Element := AContent.Element[i];
      if Element is TSVGImage then
      begin
        Image := TSVGImage(Element);
        if Copy(Image.xlinkHref, 1, 5) = 'data:' then
        begin
          Own := DataImagePixels(Image.xlinkHref);
          if (Own = 0) or ImageTooLarge(Pixels + Own, 1) then
            Image.xlinkHref := ''
          else
            Pixels := Pixels + Own;
        end;
      end;
      if Element is TSVGElementWithContent then
        Look(TSVGElementWithContent(Element).Content, ADepth + 1);
    end;
  end;

begin
  Pixels := 0;
  Look(ASvg.Content, 0);
end;

end.
