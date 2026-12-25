unit gittan.webimages;

{** The images a Markdown page shows from the web: which addresses may be
  asked for one (MayFetchImage) and a job that fetches one
  (TGittanWebImageJob). A README comes with a cloned repository, so its
  addresses are a stranger's: only https is asked, and no host that is
  one of this machine's or its network's by its name, nor is a redirect
  to one followed. No LCL; tested in
  tests/testwebimages.pp. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, gittan.job;

const
  {** The largest image kept, in bytes. }
  MaxWebImageBytes = 20 * 1024 * 1024;

{** Whether an image may be fetched from AUrl: an https address of a host
  with a domain, so not localhost, a bare or a .local name, nor an IP
  address. A host in other letters than ASCII's goes by its xn-- name. }
function MayFetchImage(const AUrl: string): boolean;

{** The pixels of the largest picture reading the GIF AData takes room for:
  its screen, or a frame, which may say that it is far larger; 0 for what
  is no GIF. }
function GifPixels(const AData: RawByteString): int64;

type
  {** Fetches the image at Url, by redirects MayFetchImage lets through
    alone. Bytes is empty when it did not come or is over
    MaxWebImageBytes, where the transfer ends. }
  TGittanWebImageJob = class(TGittanJob)
  private
    FUrl: string;
    FBytes: RawByteString;
    function Cancelled: boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(const AUrl: string);
    property Url: string read FUrl;
    property Bytes: RawByteString read FBytes;
  end;

implementation

uses
  gittan.http;

function MayFetchImage(const AUrl: string): boolean;
const
  Scheme = 'https://';
var
  Secure: boolean;
  Host, Path, Last: string;
  Port, i: integer;
begin
  Result := False;
  if not SplitUrl(AUrl, Secure, Host, Port, Path) or not Secure then
    Exit;
  Host := LowerCase(Host);
  { Who fetches it reads the address anew, and "a.internal#@example.com"
    is another host to libcurl than to SplitUrl. So the host has to stand
    right after the scheme, in letters no one reads two ways, and end
    where everyone ends it: no user:password@, no # in it. }
  for i := 1 to Length(Host) do
    if not (Host[i] in ['a'..'z', '0'..'9', '-', '_', '.']) then
      Exit;
  if LowerCase(Copy(AUrl, 1, Length(Scheme) + Length(Host))) <> Scheme + Host then
    Exit;
  i := Length(Scheme) + Length(Host) + 1;
  if Copy(AUrl, i, 1) = ':' then
    repeat
      Inc(i);
    until (i > Length(AUrl)) or not (AUrl[i] in ['0'..'9']);
  if (i <= Length(AUrl)) and not (AUrl[i] in ['/', '?', '#']) then
    Exit;
  if (Host <> '') and (Host[Length(Host)] = '.') then
    SetLength(Host, Length(Host) - 1);
  i := LastDelimiter('.', Host);
  if i <= 1 then
    Exit;
  Last := Copy(Host, i + 1, MaxInt);
  { An IPv4 address ends in a number, 0x7f too; a domain never does. }
  if (Last = '') or (Last[1] in ['0'..'9']) then
    Exit;
  Result := (Last <> 'local') and (Last <> 'localhost') and (Last <> 'internal') and
    (Last <> 'lan') and (Last <> 'arpa');
end;

function GifPixels(const AData: RawByteString): int64;
var
  p, Flags: integer;

  function At(i: integer): integer;
  begin
    if i <= Length(AData) then
      Result := Ord(AData[i])
    else
      Result := 0;
  end;

  procedure Take(i: integer);
  var
    Own: int64;
  begin
    Own := int64(At(i) + At(i + 1) shl 8) * (At(i + 2) + At(i + 3) shl 8);
    if Own > Result then
      Result := Own;
  end;

  { The blocks of data at p, up to the empty one. }
  procedure Skip;
  var
    Count: integer;
  begin
    repeat
      Count := At(p);
      Inc(p, Count + 1);
    until (Count = 0) or (p > Length(AData));
  end;

begin
  Result := 0;
  if (Copy(AData, 1, 6) <> 'GIF89a') and (Copy(AData, 1, 6) <> 'GIF87a') then
    Exit;
  Take(7);
  p := 14;
  if At(11) and $80 <> 0 then
    Inc(p, 3 * (1 shl ((At(11) and 7) + 1)));
  while p <= Length(AData) do
    case At(p) of
      $21:
        begin
          Inc(p, 2);
          Skip;
        end;
      $2C:
        begin
          Take(p + 5);
          Flags := At(p + 9);
          Inc(p, 10);
          if Flags and $80 <> 0 then
            Inc(p, 3 * (1 shl ((Flags and 7) + 1)));
          Inc(p);
          Skip;
        end;
      else
        Break;
    end;
end;

constructor TGittanWebImageJob.Create(const AUrl: string);
begin
  inherited Create(True);
  FUrl := AUrl;
end;

function TGittanWebImageJob.Cancelled: boolean;
begin
  Result := Terminated;
end;

procedure TGittanWebImageJob.Execute;
var
  Response: TGittanHttpResponse;
begin
  Response := HttpGetWithin(FUrl, [], @MayFetchImage, MaxWebImageBytes,
    DefaultHttpTimeout, @Cancelled);
  if HttpOk(Response) then
    FBytes := Response.Body;
  Done;
end;

end.
