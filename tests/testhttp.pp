unit testhttp;

{** Tests of gittan.http: the header and URL splitting, and requests to
  a server of the test's own on 127.0.0.1, over plain HTTP, through the
  backend this build has (built with -dGITTAN_CURL, through libcurl on
  macOS too). The server answers one connection at a time: /echo with the
  method, the X-Test and User-Agent headers and the body, a line each;
  /missing with a 404; /moved with a redirect to /echo, /away with one to
  /missing and /round with one to itself; /big with BigBytes bytes; /slow after
  SlowMs, far longer than the timeout the test gives, and before a
  request given up comes back, or as soon as the test ends. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, sockets, gittan.http;

type
  TTestServer = class(TThread)
  private
    FSocket: longint;
    FPort: integer;
    FStopping: boolean;
    procedure Serve(AClient: longint);
  protected
    procedure Execute; override;
  public
    constructor Create;
    destructor Destroy; override;
    property Port: integer read FPort;
  end;

  THttpTest = class(TTestCase)
  private
    { Started by the first Url, so a test that asks nothing has none. }
    FServer: TTestServer;
    FGiveUpAt: QWord;
    function Url(const APath: string): string;
    function GiveUp: boolean;
  protected
    procedure TearDown; override;
  published
    procedure TestSplitHeader;
    procedure TestSplitUrl;
    procedure TestGet;
    procedure TestPost;
    procedure TestUserAgent;
    procedure TestNotFound;
    procedure TestRedirect;
    procedure TestRedirectUrl;
    procedure TestWithin;
    procedure TestWithinSize;
    procedure TestRefused;
    procedure TestTimeout;
    procedure TestGivenUp;
  end;

implementation

uses
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}BaseUnix{$ELSE}WinSock2{$ENDIF};

const
  { How often the server looks whether it is to stop. }
  AcceptStepMs = 100;
  { Far beyond TestTimeout's second: WinHTTP gives a request given 1 s up
    after about 2 s, so with 2.5 s it now and then had /slow's answer
    first. The server stops waiting when the test ends, so the length
    costs no time. }
  SlowMs = 10000;
  { When TestGivenUp gives its request up: after it has started, while
    /slow is still waiting. }
  GiveUpMs = 500;
  { Far more than one piece of a body. }
  BigBytes = 300000;

function LoopbackAddr(APort: integer): TInetSockAddr;
begin
  Result := Default(TInetSockAddr);
  Result.sin_family := AF_INET;
  Result.sin_port := htons(APort);
  Result.sin_addr.s_addr := htonl($7F000001);
end;

{ A port nothing listens on: one the system gave and took back. }
function FreePort: integer;
var
  S: longint;
  Addr: TInetSockAddr;
  Len: TSockLen;
begin
  S := fpSocket(AF_INET, SOCK_STREAM, 0);
  Addr := LoopbackAddr(0);
  fpBind(S, @Addr, SizeOf(Addr));
  Len := SizeOf(Addr);
  fpGetSockName(S, @Addr, @Len);
  Result := ntohs(Addr.sin_port);
  CloseSocket(S);
end;

function HeaderOf(const AHead, AName: string): string;
var
  Lines: TStringList;
  i: integer;
  Name, Value: string;
begin
  Result := '';
  Lines := TStringList.Create;
  try
    Lines.Text := AHead;
    for i := 1 to Lines.Count - 1 do
      if SplitHeader(Lines[i], Name, Value) and SameText(Name, AName) then
        Exit(Value);
  finally
    Lines.Free;
  end;
end;

{ TTestServer }

constructor TTestServer.Create;
var
  Addr: TInetSockAddr;
  Len: TSockLen;
begin
  FSocket := fpSocket(AF_INET, SOCK_STREAM, 0);
  Addr := LoopbackAddr(0);
  if (fpBind(FSocket, @Addr, SizeOf(Addr)) <> 0) or (fpListen(FSocket, 4) <> 0) then
  begin
    CloseSocket(FSocket);
    FSocket := -1;
    raise Exception.Create('The test server could not listen');
  end;
  Len := SizeOf(Addr);
  fpGetSockName(FSocket, @Addr, @Len);
  FPort := ntohs(Addr.sin_port);
  inherited Create(False);
end;

{ The thread sees FStopping within AcceptStepMs. A connection made here to
  wake its accept, and closed at once, did not always: a system may drop
  one closed before it was accepted, and the thread then waited for good
  (seen on Haiku). A server whose Create failed has no thread to wait
  for. }
destructor TTestServer.Destroy;
begin
  if FSocket >= 0 then
  begin
    FStopping := True;
    WaitFor;
    CloseSocket(FSocket);
  end;
  inherited Destroy;
end;

{ Whether a connection waits at ASocket, after AMs milliseconds at most. }
function ConnectionWaits(ASocket: longint; AMs: integer): boolean;
var
  Fds: TFDSet;
  {$IF NOT (DEFINED(UNIX) OR DEFINED(HAIKU))}
  Time: TTimeVal;
  {$ENDIF}
begin
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  fpFD_ZERO(Fds);
  fpFD_SET(ASocket, Fds);
  Result := fpSelect(ASocket + 1, @Fds, nil, nil, AMs) > 0;
  {$ELSE}
  FD_ZERO(Fds);
  FD_SET(TSocket(ASocket), Fds);
  Time.tv_sec := 0;
  Time.tv_usec := AMs * 1000;
  Result := select(0, @Fds, nil, nil, @Time) > 0;
  {$ENDIF}
end;

procedure TTestServer.Execute;
var
  Client: longint;
begin
  while not FStopping do
  begin
    if not ConnectionWaits(FSocket, AcceptStepMs) then
      Continue;
    Client := fpAccept(FSocket, nil, nil);
    if Client < 0 then
      Continue;
    Serve(Client);
    CloseSocket(Client);
  end;
end;

procedure TTestServer.Serve(AClient: longint);
var
  Data, Head, Body, Path, Status, Extra, Answer, Chunk: string;
  Buffer: array[0..4095] of char;
  Got, Ends, Wanted: integer;
  Started: QWord;
begin
  Data := '';
  Ends := 0;
  repeat
    Got := fpRecv(AClient, @Buffer[0], SizeOf(Buffer), 0);
    if Got <= 0 then
      Exit;
    SetString(Chunk, PChar(@Buffer[0]), Got);
    Data := Data + Chunk;
    Ends := Pos(#13#10#13#10, Data);
  until Ends > 0;
  Head := Copy(Data, 1, Ends - 1);
  Body := Copy(Data, Ends + 4, MaxInt);
  Wanted := StrToIntDef(HeaderOf(Head, 'Content-Length'), 0);
  while Length(Body) < Wanted do
  begin
    Got := fpRecv(AClient, @Buffer[0], SizeOf(Buffer), 0);
    if Got <= 0 then
      Exit;
    SetString(Chunk, PChar(@Buffer[0]), Got);
    Body := Body + Chunk;
  end;
  { The request line: METHOD /path HTTP/1.1 }
  Path := Copy(Head, Pos(' ', Head) + 1, MaxInt);
  Path := Copy(Path, 1, Pos(' ', Path) - 1);
  Status := '200 OK';
  Extra := '';
  if Path = '/echo' then
    Body := Copy(Head, 1, Pos(' ', Head) - 1) + #10 + HeaderOf(Head, 'X-Test') +
      #10 + HeaderOf(Head, 'User-Agent') + #10 + Body
  else if Path = '/moved' then
  begin
    Status := '302 Found';
    Extra := 'Location: /echo'#13#10;
    Body := '';
  end
  else if (Path = '/away') or (Path = '/round') then
  begin
    Status := '302 Found';
    Extra := 'Location: /round'#13#10;
    if Path = '/away' then
      Extra := 'Location: /missing'#13#10;
    Body := '';
  end
  else if Path = '/big' then
    Body := StringOfChar('x', BigBytes)
  else if Path = '/slow' then
  begin
    Started := GetTickCount64;
    while not FStopping and (GetTickCount64 - Started < SlowMs) do
      Sleep(20);
    Body := 'late';
  end
  else
  begin
    Status := '404 Not Found';
    Body := 'nothing here';
  end;
  Answer := 'HTTP/1.1 ' + Status + #13#10 + Extra +
    'Content-Type: text/plain'#13#10 +
    'Content-Length: ' + IntToStr(Length(Body)) + #13#10 +
    'Connection: close'#13#10#13#10 + Body;
  { A large one goes in pieces, until the client has had enough. }
  while Answer <> '' do
  begin
    Got := fpSend(AClient, PChar(Answer), Length(Answer),
      {$IF DECLARED(MSG_NOSIGNAL)}MSG_NOSIGNAL{$ELSE}0{$ENDIF});
    if Got <= 0 then
      Exit;
    Delete(Answer, 1, Got);
  end;
end;

{ THttpTest }

function THttpTest.Url(const APath: string): string;
begin
  if FServer = nil then
    FServer := TTestServer.Create;
  Result := Format('http://127.0.0.1:%d%s', [FServer.Port, APath]);
end;

procedure THttpTest.TearDown;
begin
  FreeAndNil(FServer);
end;

procedure THttpTest.TestSplitHeader;
var
  Name, Value: string;
begin
  AssertTrue(SplitHeader('Accept: application/json', Name, Value));
  AssertEquals('Accept', Name);
  AssertEquals('application/json', Value);
  AssertTrue('the first colon splits', SplitHeader('X-Time:12:30', Name, Value));
  AssertEquals('12:30', Value);
  AssertTrue('an empty value', SplitHeader('Expect:', Name, Value));
  AssertEquals('', Value);
  AssertFalse('no colon', SplitHeader('Accept', Name, Value));
  AssertFalse('no name', SplitHeader(': value', Name, Value));
end;

procedure THttpTest.TestSplitUrl;
var
  Secure: boolean;
  Host, Path: string;
  Port: integer;
begin
  AssertTrue(SplitUrl('https://api.github.com/repos/slicke/gittan?x=1',
    Secure, Host, Port, Path));
  AssertTrue(Secure);
  AssertEquals('api.github.com', Host);
  AssertEquals(443, Port);
  AssertEquals('/repos/slicke/gittan?x=1', Path);

  AssertTrue(SplitUrl('http://127.0.0.1:8080', Secure, Host, Port, Path));
  AssertFalse(Secure);
  AssertEquals('127.0.0.1', Host);
  AssertEquals(8080, Port);
  AssertEquals('/', Path);

  AssertTrue(SplitUrl('HTTP://example.com?q', Secure, Host, Port, Path));
  AssertEquals(80, Port);
  AssertEquals('example.com', Host);
  AssertEquals('/?q', Path);

  AssertTrue('a slash in the query', SplitUrl('http://h?q=/x', Secure, Host, Port, Path));
  AssertEquals('h', Host);
  AssertEquals('/?q=/x', Path);

  AssertTrue(SplitUrl('https://[::1]:8443/x', Secure, Host, Port, Path));
  AssertEquals('::1', Host);
  AssertEquals(8443, Port);
  AssertEquals('/x', Path);

  AssertTrue('a user is dropped',
    SplitUrl('https://me:secret@example.com/', Secure, Host, Port, Path));
  AssertEquals('example.com', Host);

  AssertFalse('another scheme', SplitUrl('ftp://example.com/', Secure, Host, Port, Path));
  AssertFalse('no scheme', SplitUrl('example.com/', Secure, Host, Port, Path));
  AssertFalse('no host', SplitUrl('https:///x', Secure, Host, Port, Path));
  AssertFalse('a bad port', SplitUrl('http://example.com:99999/', Secure, Host, Port, Path));
end;

procedure THttpTest.TestGet;
var
  R: TGittanHttpResponse;
begin
  R := HttpGet(Url('/echo'), ['X-Test: one']);
  AssertEquals(R.Error, 200, R.Status);
  AssertTrue(HttpOk(R));
  AssertEquals('', HttpFailure(R));
  AssertEquals('GET'#10'one'#10 + HttpUserAgent + #10, R.Body);
end;

procedure THttpTest.TestPost;
var
  R: TGittanHttpResponse;
begin
  R := HttpRequest('post', Url('/echo'), ['Content-Type: application/json'],
    '{"text":"Gr'#$C3#$A5'"}');
  AssertEquals(R.Error, 200, R.Status);
  AssertEquals('POST'#10#10 + HttpUserAgent + #10'{"text":"Gr'#$C3#$A5'"}', R.Body);
end;

procedure THttpTest.TestUserAgent;
var
  R: TGittanHttpResponse;
begin
  R := HttpGet(Url('/echo'), ['User-Agent: Other/1.0']);
  AssertEquals(R.Error, 200, R.Status);
  AssertEquals('GET'#10#10'Other/1.0'#10, R.Body);
end;

procedure THttpTest.TestNotFound;
var
  R: TGittanHttpResponse;
begin
  R := HttpGet(Url('/missing'), []);
  AssertEquals(R.Error, 404, R.Status);
  AssertEquals('the body of an error comes too', 'nothing here', R.Body);
  AssertFalse(HttpOk(R));
  AssertEquals('The server answered 404.', HttpFailure(R));
end;

procedure THttpTest.TestRedirectUrl;
const
  Page = 'https://a.example/x/y.png?q=1#f';
begin
  AssertEquals('https://a.example/image/a%2Fb.png?c=%26',
    RedirectUrl(Page, '/image/a%2Fb.png?c=%26'));
  AssertEquals('https://a.example/x/z.png', RedirectUrl(Page, 'z.png'));
  AssertEquals('https://a.example/z.png?u=../a', RedirectUrl(Page, '../../z.png?u=../a'));
  AssertEquals('https://a.example/x/', RedirectUrl(Page, './'));
  AssertEquals('https://a.example/', RedirectUrl(Page, '..'));
  AssertEquals('https://a.example/x/y.png?r=2', RedirectUrl(Page, '?r=2'));
  AssertEquals('https://b.example/z', RedirectUrl(Page, '//b.example/z'));
  AssertEquals('http://b.example/z%2F', RedirectUrl(Page, 'http://b.example/z%2F#part'));
  AssertEquals('https://a.example/z', RedirectUrl('https://a.example', 'z'));
  AssertEquals('https://a.example/x/a%20%C3%B6', RedirectUrl(Page, 'a '#$C3#$B6));
  { No port there is; an address all the same, which is then refused. }
  AssertEquals('https://b.example:99999999999/', RedirectUrl(Page,
    'https://b.example:99999999999/'));
end;

procedure THttpTest.TestRedirect;
var
  R: TGittanHttpResponse;
begin
  R := HttpGet(Url('/moved'), ['X-Test: two']);
  AssertEquals(R.Error, 200, R.Status);
  AssertEquals('the headers go along', 'GET'#10'two'#10 + HttpUserAgent + #10, R.Body);
end;

function NotMissing(const AUrl: string): boolean;
begin
  Result := Pos('/missing', AUrl) = 0;
end;

{ A redirect goes only where it may, however often it is redirected. }
procedure THttpTest.TestWithin;
var
  R: TGittanHttpResponse;
begin
  R := HttpGetWithin(Url('/moved'), ['X-Test: two'], @NotMissing, 0);
  AssertEquals(R.Error, 200, R.Status);
  AssertEquals('GET'#10'two'#10 + HttpUserAgent + #10, R.Body);
  R := HttpGetWithin(Url('/away'), [], @NotMissing, 0);
  AssertEquals('not asked', 0, R.Status);
  AssertTrue(R.Error, Pos('/missing', R.Error) > 0);
  R := HttpGetWithin(Url('/missing'), [], @NotMissing, 0);
  AssertEquals('nor the first', 0, R.Status);
  R := HttpGetWithin(Url('/moved'), [], nil, 0, 30, nil, True);
  AssertEquals('this machine is no public host', 0, R.Status);
  AssertTrue(R.Error, Pos('private network', R.Error) > 0);
  R := HttpGetWithin(Url('/round'), [], @NotMissing, 0);
  AssertEquals('not for good', 0, R.Status);
  AssertEquals('Too many redirects.', R.Error);
end;

procedure THttpTest.TestWithinSize;
var
  R: TGittanHttpResponse;
begin
  R := HttpGetWithin(Url('/big'), [], nil, BigBytes);
  AssertEquals(R.Error, 200, R.Status);
  AssertEquals(BigBytes, Length(R.Body));
  R := HttpGetWithin(Url('/big'), [], nil, BigBytes - 1);
  AssertEquals(0, R.Status);
  AssertEquals(HttpTooLarge, R.Error);
  AssertEquals('', R.Body);
end;

procedure THttpTest.TestRefused;
var
  R: TGittanHttpResponse;
begin
  R := HttpGet(Format('http://127.0.0.1:%d/', [FreePort]), [], 5);
  AssertEquals(0, R.Status);
  AssertTrue('says why', R.Error <> '');
  AssertEquals(R.Error, HttpFailure(R));
end;

procedure THttpTest.TestTimeout;
var
  R: TGittanHttpResponse;
  Started, Took: QWord;
begin
  Started := GetTickCount64;
  R := HttpGet(Url('/slow'), [], 1);
  Took := GetTickCount64 - Started;
  AssertTrue(Format('given up near its second, not after %d ms', [Took]),
    Took < SlowMs);
  AssertEquals(0, R.Status);
  AssertTrue('says why', R.Error <> '');
  AssertEquals('', R.Body);
end;

{ False until GiveUpMs after the request started, so the request must be
  given up as it waits, not before. }
function THttpTest.GiveUp: boolean;
begin
  Result := GetTickCount64 >= FGiveUpAt;
end;

procedure THttpTest.TestGivenUp;
var
  R: TGittanHttpResponse;
  Started: QWord;
begin
  Started := GetTickCount64;
  FGiveUpAt := Started + GiveUpMs;
  R := HttpGet(Url('/slow'), [], 10, @GiveUp);
  AssertEquals(0, R.Status);
  AssertEquals(HttpGivenUp, R.Error);
  AssertEquals('', R.Body);
  AssertTrue('not before it was asked to', GetTickCount64 - Started >= GiveUpMs);
  AssertTrue('soon after, before the answer or the timeout',
    GetTickCount64 - Started < SlowMs);
end;

initialization
  RegisterTest(THttpTest);
end.
