unit testwebimages;

{** Tests of gittan.webimages: which addresses an image is fetched from. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, zipper, zstream, gittan.webimages,
  gittan.hostaddr, gittan.imageguard;

type
  TWebImagesTest = class(TTestCase)
  published
    procedure TestMayFetch;
    procedure TestMayNotFetch;
    procedure TestPrivateAddress;
    procedure TestHostNetwork;
    procedure TestMergedImage;
    procedure TestLazPaintPixels;
  end;

implementation

procedure TWebImagesTest.TestMayFetch;
begin
  AssertTrue(MayFetchImage('https://example.com/a.png'));
  AssertTrue(MayFetchImage('HTTPS://img.example.com:8443/badge/a-b.svg?style=flat'));
end;

procedure TWebImagesTest.TestMayNotFetch;
begin
  AssertFalse('nothing', MayFetchImage(''));
  AssertFalse('not encrypted', MayFetchImage('http://example.com/a.png'));
  AssertFalse('a file', MayFetchImage('file:///etc/passwd'));
  AssertFalse('this machine', MayFetchImage('https://localhost/a.png'));
  AssertFalse('a bare name', MayFetchImage('https://router/a.png'));
  AssertFalse('the local network', MayFetchImage('https://printer.local/a.png'));
  AssertFalse('with the root''s dot', MayFetchImage('https://printer.local./a.png'));
  AssertFalse('an IPv4 address', MayFetchImage('https://192.168.1.1/a.png'));
  AssertFalse('an IPv4 address in hex', MayFetchImage('https://127.0.0.0x1/a.png'));
  AssertFalse('an IPv6 address', MayFetchImage('https://[::1]/a.png'));
  AssertFalse('an address before a fragment',
    MayFetchImage('https://127.0.0.1#.example.com/a.png'));
  AssertFalse('a dot of another script', MayFetchImage('https://a.local。/a.png'));
  AssertFalse('a user before the host', MayFetchImage('https://example.com@localhost/a.png'));
  AssertFalse('a host that ends at a #', MayFetchImage('https://service.internal#@example.com/a.png'));
  AssertFalse('or at a ?', MayFetchImage('https://service.internal?@example.com/a.png'));
  AssertFalse('or at a \', MayFetchImage('https://service.internal\@example.com/a.png'));
  AssertFalse('any user', MayFetchImage('https://me:pass@example.com/a.png'));
  AssertTrue('a port', MayFetchImage('https://example.com:8443/a.png'));
  AssertTrue('a fragment', MayFetchImage('HTTPS://Example.com/a.svg#dark'));
  AssertEquals('no GIF', 0, GifPixels('PNG'));
  AssertEquals('its screen', 6, GifPixels('GIF89a'#2#0#3#0#0#0#0#59));
  AssertEquals('a frame larger than it', 50000 * 40000, GifPixels('GIF89a'#1#0#1#0#128#0#0 +
    #0#0#0#255#255#255#33#249#4#0#0#0#0#0#44#0#0#0#0#$50#$C3#$40#$9C#0#2#1#0#0#59));
end;

procedure TWebImagesTest.TestPrivateAddress;

  function V4(a, b, c, d: byte): boolean;
  begin
    Result := PrivateAddress([a, b, c, d]);
  end;

  { An IPv6 address of its first eight and its last eight bytes. }
  function V6(AFirst, ALast: QWord): boolean;
  var
    B: array[0..15] of byte;
    i: integer;
  begin
    for i := 0 to 7 do
    begin
      B[i] := (AFirst shr (56 - 8 * i)) and $FF;
      B[i + 8] := (ALast shr (56 - 8 * i)) and $FF;
    end;
    Result := PrivateAddress(B);
  end;

begin
  AssertFalse(V4(140, 82, 121, 4));
  AssertFalse(V4(172, 15, 0, 1));
  AssertFalse(V4(172, 32, 0, 1));
  AssertFalse(V4(100, 63, 0, 1));
  AssertFalse(V4(192, 0, 78, 1));
  AssertTrue(V4(127, 0, 0, 1));
  AssertTrue(V4(0, 0, 0, 0));
  AssertTrue(V4(10, 1, 2, 3));
  AssertTrue(V4(172, 16, 0, 1));
  AssertTrue(V4(172, 31, 255, 1));
  AssertTrue(V4(192, 168, 1, 1));
  AssertTrue('the cloud''s own', V4(169, 254, 169, 254));
  AssertTrue('a VPN', V4(100, 100, 1, 1));
  AssertTrue('measuring', V4(198, 18, 0, 1));
  AssertTrue('measuring', V4(198, 19, 255, 1));
  AssertFalse(V4(198, 17, 255, 1));
  AssertFalse(V4(198, 20, 0, 1));
  AssertTrue('::ffff:198.18.0.1', V6(0, QWord($0000FFFFC6120001)));
  AssertTrue('multicast', V4(224, 0, 0, 251));
  AssertFalse('GitHub''s', V6(QWord($2606500080010000), $154));
  AssertTrue('::', V6(0, 0));
  AssertTrue('::1', V6(0, 1));
  AssertTrue('fe80::1', V6(QWord($FE80000000000000), 1));
  AssertTrue('fd00::1', V6(QWord($FD00000000000000), 1));
  AssertTrue('ff02::fb', V6(QWord($FF02000000000000), $FB));
  AssertTrue('::ffff:192.168.1.1', V6(0, QWord($0000FFFFC0A80101)));
  AssertFalse('::ffff:140.82.121.4', V6(0, QWord($0000FFFF8C527904)));
  AssertTrue('64:ff9b::10.0.0.1', V6(QWord($0064FF9B00000000), $0A000001));
  AssertFalse('64:ff9b::140.82.121.4', V6(QWord($0064FF9B00000000), $8C527904));
  AssertTrue('2002:0a00:1::', V6(QWord($20020A0000010000), 1));
  AssertTrue('neither', PrivateAddress([1, 2, 3]));
end;

procedure TWebImagesTest.TestHostNetwork;
begin
  AssertTrue('this machine', HostNetwork('localhost', 20000) = hnPrivate);
  AssertTrue('an address', HostNetwork('127.0.0.1', 20000) = hnPrivate);
  AssertTrue('a public one', HostNetwork('140.82.121.4', 20000) = hnPublic);
end;

procedure TWebImagesTest.TestMergedImage;
const
  Png = #$89'PNG'#13#10#26#10;

  function ZipOf(const AName: string; const AData: RawByteString): RawByteString;
  var
    Zip: TZipper;
    Input: TStringStream;
    Output: TMemoryStream;
  begin
    Zip := TZipper.Create;
    Input := TStringStream.Create(AData);
    Output := TMemoryStream.Create;
    try
      Zip.Entries.AddFileEntry(Input, AName);
      Zip.SaveToStream(Output);
      SetLength(Result, Output.Size);
      Move(Output.Memory^, Result[1], Output.Size);
    finally
      Zip.Free;
      Input.Free;
      Output.Free;
    end;
  end;

var
  Long: RawByteString;
begin
  AssertEquals(Png + 'x', MergedImageOf(ZipOf('mergedimage.png', Png + 'x'), 100));
  AssertEquals('no PNG', '', MergedImageOf(ZipOf('mergedimage.png', 'PK'#3#4), 100));
  AssertEquals('another file', '', MergedImageOf(ZipOf('data/a.png', Png), 100));
  AssertEquals('no zip', '', MergedImageOf(Png, 100));
  AssertEquals('cut off', '', MergedImageOf('PK'#3#4'x', 100));
  Long := Png + StringOfChar(#0, 1000000);
  AssertEquals(Length(Long), Length(MergedImageOf(ZipOf('mergedimage.png', Long), Length(Long))));
  AssertEquals('too much', '', MergedImageOf(ZipOf('mergedimage.png', Long), Length(Long) - 1));
end;

procedure TWebImagesTest.TestLazPaintPixels;

  function D(AValue: longword): RawByteString;
  begin
    SetLength(Result, 4);
    AValue := NtoLE(AValue);
    Move(AValue, Result[1], 4);
  end;

  { A file whose header says 1 by 1. }
  function Headed(AMode: longword; const APicture: RawByteString): RawByteString;
  begin
    Result := 'LazPaint' + D(0) + D(48) + D(1) + D(1) + D(1) + D(48) + D(0) + D(AMode) +
      D(0) + D(0) + APicture;
  end;

  { A packed picture that says it unpacks to ASays bytes. }
  function Packed_(W, H, ARight, ASays: longword): RawByteString;
  var
    Output: TStringStream;
    Stream: TCompressionStream;
    Text: RawByteString;
  begin
    Output := TStringStream.Create('');
    try
      Stream := TCompressionStream.Create(cldefault, Output, True);
      Text := D(ASays) + 'data';
      Stream.WriteBuffer(Text[1], Length(Text));
      Stream.Free;
      Text := Output.DataString;
    finally
      Output.Free;
    end;
    Result := D(W) + D(H) + D(2) + 'ab' + D(0) + D(0) + D(ARight) + D(H) + D(0) + D(1) +
      D(Length(Text)) + Text;
  end;

begin
  AssertEquals('the picture''s own size', 9e8,
    LazPaintPixels(Headed(2, D(30000) + D(30000) + D(0))), 0);
  AssertEquals('no overflow', 65536.0 * 65536,
    LazPaintPixels(Headed(2, D(65536) + D(65536) + D(0))), 0);
  AssertEquals('a name past the end', -1, LazPaintPixels(Headed(2, D(2) + D(2) + D(999))), 0);
  AssertEquals('packed', 6, LazPaintPixels(Headed(1, Packed_(2, 3, 2, 24))), 0);
  AssertEquals('without a header', 6, LazPaintPixels(Packed_(2, 3, 2, 24)), 0);
  AssertEquals('unpacks to more', -1, LazPaintPixels(Packed_(2, 3, 2, 25)), 0);
  AssertEquals('unpacks to all there is', -1, LazPaintPixels(Packed_(2, 3, 2, 0)), 0);
  AssertEquals('wider than itself', -1, LazPaintPixels(Packed_(2, 3, 3, 24)), 0);
  AssertEquals('cut off', -1, LazPaintPixels('LazPaint'), 0);
end;

initialization
  RegisterTest(TWebImagesTest);
end.
