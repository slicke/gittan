unit gittan.imageguard;

{** What an image file whose header says little of what reading it takes
  really holds: an OpenRaster file is a zip whose picture has a size of
  its own (MergedImageOf), and so has the picture in a LazPaint file
  (LazPaintPixels). Nothing here is unpacked further than asked. No LCL;
  tested in tests/testwebimages.pp. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

{** Whether AData is a zip file by its first bytes. }
function IsZipData(const AData: RawByteString): boolean;

{** The picture of the whole of the OpenRaster file AData, a PNG
  (mergedimage.png); '' when there is none, it is no PNG or is over
  AMaxBytes unpacked, where the unpacking ends. }
function MergedImageOf(const AData: RawByteString; AMaxBytes: int64): RawByteString;

{** The pixels of the picture in the LazPaint file AData, by the picture's
  own size, not the header's; -1 when it cannot be read, or would unpack
  to more than that size takes. }
function LazPaintPixels(const AData: RawByteString): double;

implementation

uses
  zipper, zstream;

const
  PngSignature = #$89'PNG'#13#10#26#10;

type
  { Takes at most Limit bytes. }
  TLimitedStream = class(TMemoryStream)
  public
    Limit: int64;
    function Write(const ABuffer; ACount: longint): longint; override;
  end;

  { Unpacks one file of a zip in memory into another stream in memory. A
    class of its own, since UnZipOneFile is protected in FPC 3.2.2, where
    it does not open the zip either. }
  TMemoryUnzip = class(TUnZipper)
  private
    FInput, FOutput: TStream;
    procedure OpenInputStream(Sender: TObject; var AStream: TStream);
    procedure CloseInputStream(Sender: TObject; var AStream: TStream);
    procedure OpenOutputStream(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
    procedure CloseOutputStream(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
  public
    constructor Create(AInput, AOutput: TStream);
    { Unpacks the file AName, the first one of that name; false for none. }
    function Unpack(const AName: string): boolean;
  end;

function TLimitedStream.Write(const ABuffer; ACount: longint): longint;
begin
  if Position + ACount > Limit then
    raise EStreamError.Create('Too much data');
  Result := inherited Write(ABuffer, ACount);
end;

procedure TMemoryUnzip.OpenInputStream(Sender: TObject; var AStream: TStream);
begin
  FInput.Position := 0;
  AStream := FInput;
end;

{ Both streams are the caller's to free. }
procedure TMemoryUnzip.CloseInputStream(Sender: TObject; var AStream: TStream);
begin
  AStream := nil;
end;

procedure TMemoryUnzip.OpenOutputStream(Sender: TObject; var AStream: TStream;
  AItem: TFullZipFileEntry);
begin
  AStream := FOutput;
end;

procedure TMemoryUnzip.CloseOutputStream(Sender: TObject; var AStream: TStream;
  AItem: TFullZipFileEntry);
begin
  AStream := nil;
end;

constructor TMemoryUnzip.Create(AInput, AOutput: TStream);
begin
  inherited Create;
  FInput := AInput;
  FOutput := AOutput;
  OnOpenInputStream := @OpenInputStream;
  OnCloseInputStream := @CloseInputStream;
  OnCreateStream := @OpenOutputStream;
  OnDoneStream := @CloseOutputStream;
end;

function TMemoryUnzip.Unpack(const AName: string): boolean;
var
  i: integer;
begin
  Result := False;
  OpenInput;
  try
    ReadZipDirectory;
    for i := 0 to Entries.Count - 1 do
      if Entries.FullEntries[i].ArchiveFileName = AName then
      begin
        UnZipOneFile(Entries.FullEntries[i]);
        Exit(True);
      end;
  finally
    CloseInput;
  end;
end;

function IsZipData(const AData: RawByteString): boolean;
begin
  Result := Copy(AData, 1, 4) = 'PK'#3#4;
end;

function MergedImageOf(const AData: RawByteString; AMaxBytes: int64): RawByteString;
var
  Zip: TMemoryUnzip;
  Input: TMemoryStream;
  Output: TLimitedStream;
begin
  Result := '';
  if not IsZipData(AData) then
    Exit;
  Input := TMemoryStream.Create;
  Output := TLimitedStream.Create;
  Zip := TMemoryUnzip.Create(Input, Output);
  try
    Input.WriteBuffer(AData[1], Length(AData));
    Output.Limit := AMaxBytes;
    try
      if Zip.Unpack('mergedimage.png') then
        SetLength(Result, Output.Size);
      if Result <> '' then
        Move(Output.Memory^, Result[1], Length(Result));
    except
      on E: Exception do
        Result := '';
    end;
  finally
    Zip.Free;
    Output.Free;
    Input.Free;
  end;
  if Copy(Result, 1, Length(PngSignature)) <> PngSignature then
    Result := '';
end;

function LazPaintPixels(const AData: RawByteString): double;
const
  { TLazPaintImageHeader: where its previewOffset and compressionMode are. }
  OffsetAt = 29;
  ModeAt = 37;
  RunLengths = 2;
var
  p: int64;
  Failed: boolean;

  { The 32-bit number at p, which goes past it. }
  function Next: int64;
  var
    i: integer;
  begin
    Result := 0;
    if (p < 1) or (p + 3 > Length(AData)) then
    begin
      Failed := True;
      Exit;
    end;
    for i := 3 downto 0 do
      Result := Result shl 8 or Ord(AData[p + i]);
    Inc(p, 4);
  end;

  { How many bytes the ACount ones packed at p say they become. }
  function Unpacked(ACount: int64): int64;
  var
    Packed_: TStringStream;
    Stream: TDecompressionStream;
    Size: longword;
  begin
    Result := -1;
    Packed_ := TStringStream.Create(Copy(AData, p, ACount));
    try
      Stream := TDecompressionStream.Create(Packed_, True);
      try
        Size := 0;
        Stream.ReadBuffer(Size, SizeOf(Size));
        Result := LEtoN(Size);
      except
        on E: Exception do
          Result := -1;
      end;
      Stream.Free;
    finally
      Packed_.Free;
    end;
  end;

var
  W, H, Name, Left, Top, Right, Bottom, Count, Size, Part, Total, i: int64;
  RunLength: boolean;
begin
  Result := -1;
  Failed := False;
  p := 1;
  RunLength := False;
  if Copy(AData, 1, 8) = 'LazPaint' then
  begin
    p := ModeAt;
    RunLength := Next and $FF = RunLengths;
    p := OffsetAt;
    p := Next + 1;
  end;
  W := Next;
  H := Next;
  Name := Next;
  if Failed or (Name > Length(AData) - p + 1) or (W > MaxInt) or (H > MaxInt) then
    Exit;
  if RunLength or (W = 0) or (H = 0) then
    Exit(double(W) * H);
  Inc(p, Name);
  Left := Next;
  Top := Next;
  Right := Next;
  Bottom := Next;
  Next;
  Count := Next;
  if Failed or (Left > Right) or (Right > W) or (Top > Bottom) or (Bottom > H) or
    (Count > (Length(AData) - p + 1) div 4) then
    Exit;
  Total := 0;
  i := 0;
  while i < Count do
  begin
    Size := Next;
    if Failed or (Size = 0) or (Size > Length(AData) - p + 1) then
      Exit;
    Part := Unpacked(Size);
    { 0 would have the reader unpack all there is. }
    if (Part <= 0) or (Part > MaxInt) then
      Exit;
    Total := Total + Part;
    if Total > double(W) * H * 4 then
      Exit;
    Inc(p, Size);
    Inc(i);
  end;
  Result := double(W) * H;
end;

end.
