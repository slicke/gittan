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
var
  Secure: boolean;
  Host, Path, Last: string;
  Port, i: integer;
begin
  Result := False;
  { No user:password@, which would hide the host. }
  if not SplitUrl(AUrl, Secure, Host, Port, Path) or not Secure or
    (Pos('@', Host) > 0) or (Pos(':', Host) > 0) then
    Exit;
  Host := LowerCase(Host);
  { "127.0.0.1#.example.com" is another host to who fetches it. }
  for i := 1 to Length(Host) do
    if not (Host[i] in ['a'..'z', '0'..'9', '-', '_', '.']) then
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
