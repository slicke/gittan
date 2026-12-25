unit testwebimages;

{** Tests of gittan.webimages: which addresses an image is fetched from. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.webimages;

type
  TWebImagesTest = class(TTestCase)
  published
    procedure TestMayFetch;
    procedure TestMayNotFetch;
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

initialization
  RegisterTest(TWebImagesTest);
end.
