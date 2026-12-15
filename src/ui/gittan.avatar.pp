unit gittan.avatar;

{** The forge user's picture as the forge sent it, decoded once and
  drawn as a disc wherever the user is shown: the head of the forge page
  (gittan.forgepage) and the banner in the window's chrome (the own
  title bar; the macOS toolbar decodes the same bytes with NSImage). The
  bytes are PNG or JPEG, read with BGRABitmap; the disc is resampled to
  the pixels asked for and cut round with a mask, kept until the size
  changes; bytes PictureFits refuses (no PNG or JPEG, or too large a
  side) are no picture. See spec/github.md. With Radius it draws a
  square with round corners instead: the repository's picture in the
  status bar's tile (.gittan/icon.png). A picture that is not square is
  cut to its middle square, not stretched. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Graphics, BGRABitmap;

type

  { TGittanAvatar }

  TGittanAvatar = class
  private
    FData: string;
    FImage, FDisc: TBGRABitmap;
    FRadius: integer;
    procedure SetRadius(AValue: integer);
  public
    destructor Destroy; override;
    {** The picture's bytes, '' for none; the same bytes keep what was
      decoded. True when they changed. }
    function SetData(const AData: string): boolean;
    {** Whether there is a picture that could be read. }
    function HasImage: boolean;
    {** Draws the picture cut round in the square ASize wide at ALeft,
      ATop on ACanvas, in ASize * AScale pixels (the canvas's scale
      factor). Nothing without a picture. }
    procedure Draw(ACanvas: TCanvas; ALeft, ATop, ASize: integer; AScale: double);
    {** The corners' radius in the units of Draw's ASize; 0 (the
      default) for a disc. }
    property Radius: integer read FRadius write SetRadius;
  end;

implementation

uses
  Math, BGRABitmapTypes, gittan.forge;

destructor TGittanAvatar.Destroy;
begin
  FDisc.Free;
  FImage.Free;
  inherited Destroy;
end;

function TGittanAvatar.SetData(const AData: string): boolean;
var
  Stream: TStringStream;
begin
  Result := AData <> FData;
  if not Result then
    Exit;
  FData := AData;
  FreeAndNil(FDisc);
  FreeAndNil(FImage);
  { Only a PNG or JPEG of a size worth drawing, its size read from its
    header: the decoder makes the whole bitmap before the pixels. }
  if not PictureFits(AData) then
    Exit;
  Stream := TStringStream.Create(AData);
  try
    try
      FImage := TBGRABitmap.Create(Stream);
      if (FImage.Width = 0) or (FImage.Height = 0) then
        FreeAndNil(FImage);
    except
      FreeAndNil(FImage);
    end;
  finally
    Stream.Free;
  end;
end;

procedure TGittanAvatar.SetRadius(AValue: integer);
begin
  if FRadius = AValue then
    Exit;
  FRadius := AValue;
  FreeAndNil(FDisc);
end;

function TGittanAvatar.HasImage: boolean;
begin
  Result := FImage <> nil;
end;

procedure TGittanAvatar.Draw(ACanvas: TCanvas; ALeft, ATop, ASize: integer; AScale: double);
var
  Pixels, Side: integer;
  Mask, Square: TBGRABitmap;
  R: single;
begin
  if FImage = nil then
    Exit;
  Pixels := Max(1, Round(ASize * AScale));
  if (FDisc = nil) or (FDisc.Width <> Pixels) then
  begin
    FreeAndNil(FDisc);
    Side := Min(FImage.Width, FImage.Height);
    if FImage.Width = FImage.Height then
      Square := FImage
    else
      Square := FImage.GetPart(Bounds((FImage.Width - Side) div 2,
        (FImage.Height - Side) div 2, Side, Side)) as TBGRABitmap;
    try
      Square.ResampleFilter := rfBestQuality;
      FDisc := Square.Resample(Pixels, Pixels, rmFineResample) as TBGRABitmap;
    finally
      if Square <> FImage then
        Square.Free;
    end;
    Mask := TBGRABitmap.Create(Pixels, Pixels, BGRAPixelTransparent);
    try
      if FRadius > 0 then
      begin
        R := FRadius * AScale;
        Mask.FillRoundRectAntialias(0, 0, Pixels - 1, Pixels - 1, R, R, BGRAWhite);
      end
      else
        Mask.FillEllipseAntialias((Pixels - 1) / 2, (Pixels - 1) / 2, Pixels / 2, Pixels / 2,
          BGRAWhite);
      FDisc.ApplyMask(Mask);
    finally
      Mask.Free;
    end;
  end;
  FDisc.Draw(ACanvas, Rect(ALeft, ATop, ALeft + ASize, ATop + ASize), False);
end;

end.
