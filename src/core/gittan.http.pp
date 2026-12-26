unit gittan.http;

{** HTTP and HTTPS through what each platform has: NSURLSession on macOS,
  WinHTTP on Windows and libcurl elsewhere, loaded when the first request
  is made so Gittan starts without it. Gittan links no TLS library of its
  own; these take the system's certificates and proxy. The backends come
  from Trndi's (nsutils.web.urlrequest, winutils.httpclient, trndi.curl),
  cut down to one request that waits for its answer, which a job's thread
  makes, and gives it up when the caller says to (TGittanHttpCancel).
  Redirects are followed; HttpGetWithin follows only those its caller
  lets through, and ends a body that grows too large. Defining GITTAN_CURL builds the libcurl one on
  macOS too, which is how it is tested there. No LCL. }

{$mode objfpc}{$H+}
{$IF DEFINED(DARWIN) AND NOT DEFINED(GITTAN_CURL)}
  {$DEFINE GITTAN_COCOA}
  {$modeswitch objectivec1}
{$ELSEIF DEFINED(WINDOWS)}
  {$DEFINE GITTAN_WINHTTP}
{$ELSE}
  {$DEFINE GITTAN_CURL}
{$ENDIF}

interface

uses
  Classes, SysUtils;

const
  {** Seconds a request may take before it is given up. }
  DefaultHttpTimeout = 30;
  {** The User-Agent sent when the headers name none; GitHub's API
    refuses a request without one. }
  HttpUserAgent = 'Gittan';
  {** What carries the requests in this build, for the About page. }
  HttpBackend = {$IF DEFINED(GITTAN_COCOA)}'NSURLSession'
    {$ELSEIF DEFINED(GITTAN_WINHTTP)}'WinHTTP'{$ELSE}'libcurl'{$ENDIF};
  {** The error of a request given up (Status 0). }
  HttpGivenUp = 'The request was given up.';
  {** The error of a body over HttpGetWithin's limit (Status 0). }
  HttpTooLarge = 'The answer is too large.';
  {** How many redirects are followed. }
  MaxHttpRedirects = 10;

type
  {** Asked every quarter second while a request waits, when the caller
    gives one: True gives the request up, which comes back with Status 0
    and HttpGivenUp. }
  TGittanHttpCancel = function: boolean of object;
  {** Whether an address may be asked. }
  TGittanHttpAllow = function(const AUrl: string): boolean;

  {** What a server answered: its status (200, 404) and its body, or
    Status 0 and why no answer came (no network, no libcurl, a timeout).
    Location is where a redirect that was not followed leads, as the
    server wrote it, or resolved. }
  TGittanHttpResponse = record
    Status: integer;
    Body: string;
    Error: string;
    Location: string;
  end;

{** Sends a request and waits for the answer. AHeaders are lines of the
  form 'Name: value'; ABody, when not empty, is sent as it is (UTF-8 for
  text). Any status counts as an answer: a 404 comes back with its body.
  ACancel, when given, is asked as the request waits and gives it up. }
function HttpRequest(const AMethod, AUrl: string;
  const AHeaders: array of string; const ABody: string = '';
  ATimeoutSeconds: integer = DefaultHttpTimeout;
  ACancel: TGittanHttpCancel = nil): TGittanHttpResponse;

function HttpGet(const AUrl: string; const AHeaders: array of string;
  ATimeoutSeconds: integer = DefaultHttpTimeout;
  ACancel: TGittanHttpCancel = nil): TGittanHttpResponse;

{** A GET that asks no address AAllow refuses, neither AUrl nor one it is
  redirected to, and gives the request up as soon as the body, unpacked,
  is over AMaxBytes (0 for no limit). ATimeoutSeconds is for all of it,
  the redirects included. With APublicOnly each host's name is looked up
  first, and one that leads to this machine or a private network is not
  asked (HostNetwork). }
function HttpGetWithin(const AUrl: string; const AHeaders: array of string;
  AAllow: TGittanHttpAllow; AMaxBytes: int64;
  ATimeoutSeconds: integer = DefaultHttpTimeout;
  ACancel: TGittanHttpCancel = nil; APublicOnly: boolean = False): TGittanHttpResponse;

{** Whether the server answered with a 2xx status. }
function HttpOk(const AResponse: TGittanHttpResponse): boolean;

{** Why AResponse is not a success, for a message: the error when no
  answer came, else the status; empty for a 2xx. }
function HttpFailure(const AResponse: TGittanHttpResponse): string;

{** Splits a header line 'Name: value' at its first colon, both halves
  trimmed; False when it has no colon or no name. }
function SplitHeader(const ALine: string; out AName, AValue: string): boolean;

{** Splits an http or https URL into what WinHTTP connects with: whether
  it is https, the host (an IPv6 one without its brackets), the port (the
  scheme's when none is given) and the path with its query, '/' when
  none. False for another scheme or no host. }
function SplitUrl(const AUrl: string; out ASecure: boolean; out AHost: string;
  out APort: integer; out APath: string): boolean;

{** Where ALocation, a redirect's, leads from AUrl, without its fragment.
  Only the text is put together: what is escaped stays so (%2F is no
  slash), and what no URL may hold, a blank or a letter outside ASCII, is
  escaped. }
function RedirectUrl(const AUrl, ALocation: string): string;

implementation

uses
{$IF DEFINED(GITTAN_COCOA)}
  Math, CocoaAll, gittan.hostaddr;
{$ELSEIF DEFINED(GITTAN_WINHTTP)}
  Windows, Math, gittan.hostaddr;
{$ELSE}
  ctypes, dynlibs, Math, gittan.hostaddr;
{$ENDIF}

type
  TGittanHttpRequest = record
    Method, Url, Body: string;
    Headers: array of string;
    TimeoutSeconds: integer;
    Cancel: TGittanHttpCancel;
    { A redirect is the answer, with its Location, rather than followed. }
    StayPut: boolean;
    { The largest body taken, 0 for any. }
    MaxBytes: int64;
  end;
  PGittanHttpRequest = ^TGittanHttpRequest;

function SplitHeader(const ALine: string; out AName, AValue: string): boolean;
var
  P: integer;
begin
  P := Pos(':', ALine);
  AName := Trim(Copy(ALine, 1, P - 1));
  AValue := Trim(Copy(ALine, P + 1, MaxInt));
  Result := (P > 0) and (AName <> '');
end;

function SplitUrl(const AUrl: string; out ASecure: boolean; out AHost: string;
  out APort: integer; out APath: string): boolean;
var
  Rest, HostPort: string;
  P, Close: integer;
begin
  Result := False;
  ASecure := False;
  AHost := '';
  APort := 0;
  APath := '/';
  P := Pos('://', AUrl);
  if P = 0 then
    Exit;
  case LowerCase(Copy(AUrl, 1, P - 1)) of
    'http': APort := 80;
    'https':
      begin
        ASecure := True;
        APort := 443;
      end;
  else
    Exit;
  end;
  Rest := Copy(AUrl, P + 3, MaxInt);
  { The path starts at the first slash, or at a query with no path. }
  P := Pos('/', Rest);
  Close := Pos('?', Rest);
  if (Close > 0) and ((P = 0) or (Close < P)) then
    P := Close;
  if P > 0 then
  begin
    HostPort := Copy(Rest, 1, P - 1);
    APath := Copy(Rest, P, MaxInt);
    if APath[1] = '?' then
      APath := '/' + APath;
  end
  else
    HostPort := Rest;
  { user:password@ is not for a request Gittan makes; drop it. }
  P := LastDelimiter('@', HostPort);
  if P > 0 then
    Delete(HostPort, 1, P);
  if (HostPort <> '') and (HostPort[1] = '[') then
  begin
    Close := Pos(']', HostPort);
    if Close = 0 then
      Exit;
    AHost := Copy(HostPort, 2, Close - 2);
    Delete(HostPort, 1, Close);
    if (HostPort <> '') and (HostPort[1] <> ':') then
      Exit;
  end
  else
  begin
    P := Pos(':', HostPort);
    if P = 0 then
      P := Length(HostPort) + 1;
    AHost := Copy(HostPort, 1, P - 1);
    Delete(HostPort, 1, P - 1);
  end;
  if HostPort <> '' then
  begin
    APort := StrToIntDef(Copy(HostPort, 2, MaxInt), -1);
    if (APort < 1) or (APort > 65535) then
      Exit;
  end;
  Result := AHost <> '';
end;

{ The User-Agent the headers name, else HttpUserAgent; the headers
  without it in AOthers. }
function UserAgentOf(const AHeaders: array of string;
  out AOthers: TStringArray): string;
var
  Line, Name, Value: string;
begin
  Result := HttpUserAgent;
  AOthers := nil;
  for Line in AHeaders do
    if SplitHeader(Line, Name, Value) then
      if SameText(Name, 'User-Agent') then
        Result := Value
      else
        AOthers := Concat(AOthers, [Name + ': ' + Value]);
end;

{ Whether the caller gave the request up. }
function GivenUp(const ARequest: TGittanHttpRequest): boolean;
begin
  Result := Assigned(ARequest.Cancel) and ARequest.Cancel();
end;

{ Whether AMore bytes after AHave are more than AMax, 0 for no limit. }
function OverLimit(AMax, AHave, AMore: int64): boolean;
begin
  Result := (AMax > 0) and (AHave + AMore > AMax);
end;

{$IF DEFINED(GITTAN_COCOA)}

{ Apple's frameworks expect the FPU's exceptions masked, as C code has
  them; FPC unmasks them on its threads, and on a GCD thread it adopts,
  so CFNetwork's float divisions fault on Apple Silicon. }
const
  AppleFpuMask = [exInvalidOp, exDenormalized, exZeroDivide, exOverflow,
    exUnderflow, exPrecision];

type
  { A completion handler, a C block: FPC 3.2 makes none, but one that is
    given can be called through the function its ABI has at this place. }
  TRedirectAnswer = procedure(ABlock, ARequest: Pointer); cdecl;
  PRedirectBlock = ^TRedirectBlock;
  TRedirectBlock = record
    Isa: Pointer;
    Flags, Reserved: longint;
    Invoke: TRedirectAnswer;
  end;

  { Collects the body and says when the task has ended. The session
    calls it on a queue of its own while Send waits for Done. }
  TGittanSessionDelegate = objcclass(NSObject, NSURLSessionDataDelegateProtocol)
  public
    Body: NSMutableData;
    Failure: NSError;
    Completed: boolean;
    Done: PRTLEvent;
    { The request's own, and whether the body was over MaxBytes. }
    MaxBytes: int64;
    StayPut, TooLarge: boolean;
    { Where a redirect goes: nowhere when the request stays put, and its
      own answer is then the task's. }
    procedure URLSession_task_willPerformHTTPRedirection({%H-}session: NSURLSession;
      {%H-}task: NSURLSessionTask; {%H-}response: NSHTTPURLResponse;
      request: NSURLRequest; completionHandler: Pointer);
      message 'URLSession:task:willPerformHTTPRedirection:newRequest:completionHandler:';
    procedure URLSession_dataTask_didReceiveData({%H-}session: NSURLSession;
      dataTask: NSURLSessionDataTask; data: NSData);
      message 'URLSession:dataTask:didReceiveData:';
    procedure URLSession_task_didCompleteWithError({%H-}session: NSURLSession;
      {%H-}task: NSURLSessionTask; error: NSError);
      message 'URLSession:task:didCompleteWithError:';
  end;

procedure TGittanSessionDelegate.URLSession_dataTask_didReceiveData(
  {%H-}session: NSURLSession; dataTask: NSURLSessionDataTask; data: NSData);
begin
  SetExceptionMask(AppleFpuMask);
  if TooLarge then
    Exit;
  if OverLimit(MaxBytes, Body.length, data.length) then
  begin
    TooLarge := True;
    dataTask.cancel;
    Exit;
  end;
  Body.appendData(data);
end;

procedure TGittanSessionDelegate.URLSession_task_willPerformHTTPRedirection(
  {%H-}session: NSURLSession; {%H-}task: NSURLSessionTask;
  {%H-}response: NSHTTPURLResponse; request: NSURLRequest; completionHandler: Pointer);
begin
  SetExceptionMask(AppleFpuMask);
  if StayPut then
    PRedirectBlock(completionHandler)^.Invoke(completionHandler, nil)
  else
    PRedirectBlock(completionHandler)^.Invoke(completionHandler, request);
end;

procedure TGittanSessionDelegate.URLSession_task_didCompleteWithError(
  {%H-}session: NSURLSession; {%H-}task: NSURLSessionTask; error: NSError);
begin
  SetExceptionMask(AppleFpuMask);
  if error <> nil then
    Failure := NSError(error.retain);
  Completed := True;
  RTLEventSetEvent(Done);
end;

{ Never nil, which NSURL.URLWithString would raise an Objective-C
  exception on: a string that is not UTF-8 gives an empty one. }
function NSStr(const S: string): NSString;
begin
  Result := NSString.stringWithUTF8String(PChar(S));
  if Result = nil then
    Result := NSString.stringWithUTF8String('');
end;

{ An ephemeral session per request with a delegate, since FPC 3.2 has no
  blocks for a completion handler; nothing is cached or kept as a cookie. }
procedure Send(const ARequest: TGittanHttpRequest;
  var AResponse: TGittanHttpResponse);
var
  Mask: TFPUExceptionMask;
  Pool: NSAutoreleasePool;
  Url: NSURL;
  Request: NSMutableURLRequest;
  Config: NSURLSessionConfiguration;
  Delegate: TGittanSessionDelegate;
  Session: NSURLSession;
  Task: NSURLSessionDataTask;
  Others: TStringArray;
  Line, Name, Value: string;
  Deadline: QWord;
  Moved: NSString;
begin
  Mask := GetExceptionMask;
  SetExceptionMask(AppleFpuMask);
  Pool := NSAutoreleasePool.alloc.init;
  try
    Url := NSURL.URLWithString(NSStr(ARequest.Url));
    if Url = nil then
    begin
      AResponse.Error := 'Not a URL: ' + ARequest.Url;
      Exit;
    end;
    Request := NSMutableURLRequest.requestWithURL_cachePolicy_timeoutInterval(
      Url, NSURLRequestReloadIgnoringLocalCacheData, ARequest.TimeoutSeconds);
    Request.setHTTPMethod(NSStr(ARequest.Method));
    Request.setValue_forHTTPHeaderField(
      NSStr(UserAgentOf(ARequest.Headers, Others)), NSStr('User-Agent'));
    for Line in Others do
      if SplitHeader(Line, Name, Value) then
        Request.addValue_forHTTPHeaderField(NSStr(Value), NSStr(Name));
    if ARequest.Body <> '' then
      Request.setHTTPBody(NSData.dataWithBytes_length(PChar(ARequest.Body),
        Length(ARequest.Body)));

    Config := NSURLSessionConfiguration.ephemeralSessionConfiguration;
    Config.setTimeoutIntervalForResource(ARequest.TimeoutSeconds);
    Delegate := TGittanSessionDelegate.alloc.init;
    Delegate.Body := NSMutableData.alloc.init;
    Delegate.Done := RTLEventCreate;
    Delegate.MaxBytes := ARequest.MaxBytes;
    Delegate.StayPut := ARequest.StayPut;
    Session := NSURLSession.sessionWithConfiguration_delegate_delegateQueue(
      Config, NSURLSessionDelegateProtocol(Pointer(Delegate)), nil);
    Task := Session.dataTaskWithRequest(Request);
    Task.resume;
    { The session's own timeout ends the task; the margin is for one that
      hangs anyway. The wait is in steps, so a request given up is
      cancelled at once. A cancelled task still reports, soon. }
    Deadline := GetTickCount64 + QWord(ARequest.TimeoutSeconds + 5) * 1000;
    while not Delegate.Completed and (GetTickCount64 < Deadline) and
      not GivenUp(ARequest) do
      RTLEventWaitFor(Delegate.Done, 250);
    if not Delegate.Completed then
    begin
      Task.cancel;
      RTLEventWaitFor(Delegate.Done, 5000);
    end;
    if not Delegate.Completed then
    begin
      { It could still call the delegate: keep it rather than free what
        it would touch. }
      Session.invalidateAndCancel;
      AResponse.Error := 'The request timed out.';
      Exit;
    end;

    if Delegate.TooLarge then
      AResponse.Error := HttpTooLarge
    else if Delegate.Failure <> nil then
      AResponse.Error := StrPas(Delegate.Failure.localizedDescription.UTF8String)
    else if (Task.response <> nil) and
      Task.response.isKindOfClass(NSHTTPURLResponse.classClass) then
    begin
      AResponse.Status := NSHTTPURLResponse(Task.response).statusCode;
      Moved := NSString(NSHTTPURLResponse(Task.response).allHeaderFields.objectForKey(
        NSStr('Location')));
      if Moved <> nil then
        AResponse.Location := StrPas(Moved.UTF8String);
      SetLength(AResponse.Body, Delegate.Body.length);
      if AResponse.Body <> '' then
        Move(Delegate.Body.bytes^, AResponse.Body[1], Length(AResponse.Body));
    end;
    Session.finishTasksAndInvalidate;
    RTLEventDestroy(Delegate.Done);
    Delegate.Body.release;
    if Delegate.Failure <> nil then
      Delegate.Failure.release;
    Delegate.release;
  finally
    Pool.release;
    SetExceptionMask(Mask);
  end;
end;

{$ELSEIF DEFINED(GITTAN_WINHTTP)}

type
  HINTERNET = Pointer;

const
  WinHttpDll = 'winhttp.dll';
  WINHTTP_ACCESS_TYPE_DEFAULT_PROXY = 0;
  { The system's proxy settings and its auto-configuration, Windows 8.1
    and later. }
  WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY = 4;
  WINHTTP_FLAG_SECURE = $00800000;
  WINHTTP_OPTION_RECEIVE_RESPONSE_TIMEOUT = 7;
  WINHTTP_OPTION_SECURE_PROTOCOLS = 84;
  WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2 = $00000800;
  WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_3 = $00002000;
  WINHTTP_OPTION_REDIRECT_POLICY = 88;
  WINHTTP_OPTION_REDIRECT_POLICY_NEVER = 0;
  WINHTTP_OPTION_DECOMPRESSION = 118;
  WINHTTP_DECOMPRESSION_FLAG_ALL = 3;
  WINHTTP_QUERY_STATUS_CODE = 19;
  WINHTTP_QUERY_LOCATION = 33;
  WINHTTP_QUERY_FLAG_NUMBER = $20000000;
  ERROR_WINHTTP_TIMEOUT = 12002;

function WinHttpOpen(pszAgent: PWideChar; dwAccessType: DWORD;
  pszProxy, pszProxyBypass: PWideChar; dwFlags: DWORD): HINTERNET;
  stdcall; external WinHttpDll;
function WinHttpSetTimeouts(hInternet: HINTERNET; nResolveTimeout,
  nConnectTimeout, nSendTimeout, nReceiveTimeout: integer): BOOL;
  stdcall; external WinHttpDll;
function WinHttpSetOption(hInternet: HINTERNET; dwOption: DWORD;
  lpBuffer: Pointer; dwBufferLength: DWORD): BOOL;
  stdcall; external WinHttpDll;
function WinHttpConnect(hSession: HINTERNET; pswzServerName: PWideChar;
  nServerPort: word; dwReserved: DWORD): HINTERNET;
  stdcall; external WinHttpDll;
function WinHttpOpenRequest(hConnect: HINTERNET; pwszVerb, pwszObjectName,
  pwszVersion, pwszReferrer: PWideChar; ppwszAcceptTypes: Pointer;
  dwFlags: DWORD): HINTERNET;
  stdcall; external WinHttpDll;
function WinHttpSendRequest(hRequest: HINTERNET; lpszHeaders: PWideChar;
  dwHeadersLength: DWORD; lpOptional: Pointer; dwOptionalLength: DWORD;
  dwTotalLength: DWORD; dwContext: DWORD_PTR): BOOL;
  stdcall; external WinHttpDll;
function WinHttpReceiveResponse(hRequest: HINTERNET; lpReserved: Pointer): BOOL;
  stdcall; external WinHttpDll;
function WinHttpQueryHeaders(hRequest: HINTERNET; dwInfoLevel: DWORD;
  pwszName: PWideChar; lpBuffer: Pointer; var lpdwBufferLength: DWORD;
  lpdwIndex: Pointer): BOOL;
  stdcall; external WinHttpDll;
function WinHttpReadData(hRequest: HINTERNET; lpBuffer: Pointer;
  dwNumberOfBytesToRead: DWORD; var lpdwNumberOfBytesRead: DWORD): BOOL;
  stdcall; external WinHttpDll;
function WinHttpCloseHandle(hInternet: HINTERNET): BOOL;
  stdcall; external WinHttpDll;

{ WinHTTP's 12xxx codes are in winhttp.dll's message table, not the
  system's that SysErrorMessage reads. }
function WinHttpMessage(ACode: DWORD): string;
var
  Buffer: array[0..511] of WideChar;
  Len: DWORD;
  Text: UnicodeString;
begin
  Len := FormatMessageW(FORMAT_MESSAGE_FROM_HMODULE or
    FORMAT_MESSAGE_FROM_SYSTEM or FORMAT_MESSAGE_IGNORE_INSERTS,
    Pointer(GetModuleHandle(WinHttpDll)), ACode, 0, @Buffer[0],
    Length(Buffer), nil);
  if Len = 0 then
    Exit(Format('WinHTTP error %d', [ACode]));
  SetString(Text, PWideChar(@Buffer[0]), Len);
  Result := Trim(UTF8Encode(Text));
end;

procedure SendSync(const ARequest: TGittanHttpRequest;
  var AResponse: TGittanHttpResponse);
var
  Secure: boolean;
  Host, Path, Agent, Line: string;
  Port: integer;
  Others: TStringArray;
  Headers: UnicodeString;
  HeadersPtr: PWideChar;
  Session, Connect, Request: HINTERNET;
  Value, Size, Got: DWORD;
  Buffer: array[0..16383] of byte;
  Body: TMemoryStream;
  Deadline: QWord;
  Moved: UnicodeString;

  procedure Fail;
  var
    Code: DWORD;
  begin
    Code := GetLastError;
    if Code = ERROR_WINHTTP_TIMEOUT then
      AResponse.Error := 'The request timed out.'
    else
      AResponse.Error := WinHttpMessage(Code);
  end;

begin
  { WinHTTP's timeouts are for each step, so a server that sends a byte
    now and then would keep the request going for good: the whole of it
    gets TimeoutSeconds, as libcurl's CURLOPT_TIMEOUT and the macOS
    session's resource timeout give it. }
  Deadline := GetTickCount64 + QWord(ARequest.TimeoutSeconds) * 1000;
  if not SplitUrl(ARequest.Url, Secure, Host, Port, Path) then
  begin
    AResponse.Error := 'Not a URL: ' + ARequest.Url;
    Exit;
  end;
  Agent := UserAgentOf(ARequest.Headers, Others);
  Headers := '';
  for Line in Others do
    Headers := Headers + UTF8Decode(Line) + #13#10;

  Session := WinHttpOpen(PWideChar(UTF8Decode(Agent)),
    WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, nil, nil, 0);
  if Session = nil then
    Session := WinHttpOpen(PWideChar(UTF8Decode(Agent)),
      WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, nil, nil, 0);
  if Session = nil then
  begin
    Fail;
    Exit;
  end;
  Connect := nil;
  Request := nil;
  Body := TMemoryStream.Create;
  try
    WinHttpSetTimeouts(Session, ARequest.TimeoutSeconds * 1000,
      ARequest.TimeoutSeconds * 1000, ARequest.TimeoutSeconds * 1000,
      ARequest.TimeoutSeconds * 1000);
    { The wait for the answer's headers has a timeout of its own, 90 s
      unless set, which WinHttpSetTimeouts leaves. }
    Value := ARequest.TimeoutSeconds * 1000;
    WinHttpSetOption(Session, WINHTTP_OPTION_RECEIVE_RESPONSE_TIMEOUT, @Value,
      SizeOf(Value));
    { Windows 7 and 8 leave TLS 1.2 off unless asked; 1.3 is refused
      before Windows 11, so 1.2 alone then. }
    Value := WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2 or WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_3;
    if not WinHttpSetOption(Session, WINHTTP_OPTION_SECURE_PROTOCOLS, @Value,
      SizeOf(Value)) then
    begin
      Value := WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2;
      WinHttpSetOption(Session, WINHTTP_OPTION_SECURE_PROTOCOLS, @Value,
        SizeOf(Value));
    end;
    Value := WINHTTP_DECOMPRESSION_FLAG_ALL;
    WinHttpSetOption(Session, WINHTTP_OPTION_DECOMPRESSION, @Value, SizeOf(Value));
    if ARequest.StayPut then
    begin
      Value := WINHTTP_OPTION_REDIRECT_POLICY_NEVER;
      if not WinHttpSetOption(Session, WINHTTP_OPTION_REDIRECT_POLICY, @Value,
        SizeOf(Value)) then
      begin
        Fail;
        Exit;
      end;
    end;

    Connect := WinHttpConnect(Session, PWideChar(UTF8Decode(Host)), Port, 0);
    if Connect = nil then
    begin
      Fail;
      Exit;
    end;
    if Secure then
      Value := WINHTTP_FLAG_SECURE
    else
      Value := 0;
    Request := WinHttpOpenRequest(Connect, PWideChar(UTF8Decode(ARequest.Method)),
      PWideChar(UTF8Decode(Path)), nil, nil, nil, Value);
    if Request = nil then
    begin
      Fail;
      Exit;
    end;
    if Headers <> '' then
      HeadersPtr := PWideChar(Headers)
    else
      HeadersPtr := nil;
    if not WinHttpSendRequest(Request, HeadersPtr, Length(Headers),
      PChar(ARequest.Body), Length(ARequest.Body), Length(ARequest.Body), 0)
      or not WinHttpReceiveResponse(Request, nil) then
    begin
      Fail;
      Exit;
    end;
    Size := SizeOf(Value);
    if not WinHttpQueryHeaders(Request, WINHTTP_QUERY_STATUS_CODE or
      WINHTTP_QUERY_FLAG_NUMBER, nil, @Value, Size, nil) then
    begin
      Fail;
      Exit;
    end;
    { Its size in bytes first, the closing NUL with it. }
    Size := 0;
    if not WinHttpQueryHeaders(Request, WINHTTP_QUERY_LOCATION, nil, nil, Size, nil) and
      (GetLastError = ERROR_INSUFFICIENT_BUFFER) then
    begin
      SetLength(Moved, Size div SizeOf(WideChar));
      if WinHttpQueryHeaders(Request, WINHTTP_QUERY_LOCATION, nil, PWideChar(Moved),
        Size, nil) then
        AResponse.Location := UTF8Encode(UnicodeString(PWideChar(Moved)));
    end;
    repeat
      Got := 0;
      if not WinHttpReadData(Request, @Buffer[0], SizeOf(Buffer), Got) then
      begin
        Fail;
        Exit;
      end;
      if OverLimit(ARequest.MaxBytes, Body.Size, Got) then
      begin
        AResponse.Error := HttpTooLarge;
        Exit;
      end;
      Body.WriteBuffer(Buffer[0], Got);
      if (Got > 0) and (GetTickCount64 > Deadline) then
      begin
        AResponse.Error := 'The request timed out.';
        Exit;
      end;
    until Got = 0;
    AResponse.Status := Value;
    SetLength(AResponse.Body, Body.Size);
    if Body.Size > 0 then
      Move(Body.Memory^, AResponse.Body[1], Body.Size);
  finally
    Body.Free;
    if Request <> nil then
      WinHttpCloseHandle(Request);
    if Connect <> nil then
      WinHttpCloseHandle(Connect);
    WinHttpCloseHandle(Session);
  end;
end;

type
  { SendSync in a thread of its own, so a request can be given up, by its
    caller or as its time is up, while a WinHTTP call still waits:
    WinHTTP's documentation rules out
    closing the handle of a synchronous request from another thread. The
    caller waits for Done in steps; one that gives up (Abandon) leaves
    the thread to end on its own, by its timeouts at the latest, and to
    free itself then. The lock keeps the two from doing both. }
  TGittanWinHttpSender = class(TThread)
  private
    FRequest: TGittanHttpRequest;
    FResponse: TGittanHttpResponse;
    FLock: TRTLCriticalSection;
    FEnded, FAbandoned: boolean;
  protected
    procedure Execute; override;
  public
    Done: PRTLEvent;
    constructor Create(const ARequest: TGittanHttpRequest);
    destructor Destroy; override;
    { Whether the request has ended. }
    function Ended: boolean;
    { Leaves the thread to itself; True when the request had ended
      already, so the caller takes its answer and frees the thread. }
    function Abandon: boolean;
    property Response: TGittanHttpResponse read FResponse;
  end;

constructor TGittanWinHttpSender.Create(const ARequest: TGittanHttpRequest);
begin
  inherited Create(True);
  FRequest := ARequest;
  FRequest.Cancel := nil;
  FResponse := Default(TGittanHttpResponse);
  InitCriticalSection(FLock);
  Done := RTLEventCreate;
end;

destructor TGittanWinHttpSender.Destroy;
begin
  inherited Destroy;
  RTLEventDestroy(Done);
  DoneCriticalSection(FLock);
end;

procedure TGittanWinHttpSender.Execute;
begin
  try
    SendSync(FRequest, FResponse);
  except
    on E: Exception do
    begin
      FResponse.Status := 0;
      FResponse.Error := E.Message;
    end;
  end;
  EnterCriticalSection(FLock);
  try
    FEnded := True;
    FreeOnTerminate := FAbandoned;
  finally
    LeaveCriticalSection(FLock);
  end;
  RTLEventSetEvent(Done);
end;

function TGittanWinHttpSender.Ended: boolean;
begin
  EnterCriticalSection(FLock);
  try
    Result := FEnded;
  finally
    LeaveCriticalSection(FLock);
  end;
end;

function TGittanWinHttpSender.Abandon: boolean;
begin
  EnterCriticalSection(FLock);
  try
    Result := FEnded;
    FAbandoned := not FEnded;
  finally
    LeaveCriticalSection(FLock);
  end;
end;

procedure Send(const ARequest: TGittanHttpRequest;
  var AResponse: TGittanHttpResponse);
var
  Sender: TGittanWinHttpSender;
  Deadline, Now_: QWord;
begin
  { WinHTTP's timeouts are for each step, so one may wait past the time
    the whole request has. }
  Deadline := GetTickCount64 + QWord(ARequest.TimeoutSeconds) * 1000;
  Sender := TGittanWinHttpSender.Create(ARequest);
  Sender.Start;
  while True do
  begin
    Now_ := GetTickCount64;
    if Now_ < Deadline then
      RTLEventWaitFor(Sender.Done, Min(250, integer(Deadline - Now_)));
    if Sender.Ended then
      Break;
    if (GivenUp(ARequest) or (GetTickCount64 >= Deadline)) and not Sender.Abandon then
    begin
      AResponse.Error := 'The request timed out.';
      Exit;
    end;
  end;
  AResponse := Sender.Response;
  Sender.Free;
end;

{$ELSE}

{ libcurl through dlopen: a Linux without it still starts and says so
  when asked for a request. The values are curl.h's, a stable part of
  its ABI. curl_easy_setopt and curl_easy_getinfo are variadic, which
  Apple's arm64 ABI passes on the stack, so their types say varargs. }
const
  CURLE_OK = 0;
  CURL_GLOBAL_DEFAULT = 3;
  CURL_ERROR_SIZE = 256;
  CURLOPT_WRITEDATA = 10001;
  CURLOPT_URL = 10002;
  CURLOPT_ERRORBUFFER = 10010;
  CURLOPT_WRITEFUNCTION = 20011;
  CURLOPT_TIMEOUT = 13;
  CURLOPT_POSTFIELDS = 10015;
  CURLOPT_USERAGENT = 10018;
  CURLOPT_HTTPHEADER = 10023;
  CURLOPT_CUSTOMREQUEST = 10036;
  CURLOPT_NOPROGRESS = 43;
  CURLOPT_NOBODY = 44;
  CURLOPT_FOLLOWLOCATION = 52;
  CURLOPT_POSTFIELDSIZE = 60;
  CURLOPT_MAXREDIRS = 68;
  CURLOPT_NOSIGNAL = 99;
  CURLOPT_ACCEPT_ENCODING = 10102;
  CURLOPT_XFERINFODATA = 10057;
  CURLOPT_XFERINFOFUNCTION = 20219;
  CURLINFO_RESPONSE_CODE = $200002;
  CURLINFO_REDIRECT_URL = $10001F;
  CurlNames: array[0..2] of string = (
    {$IFDEF DARWIN}'libcurl.4.dylib', 'libcurl.dylib', ''
    {$ELSE}'libcurl.so.4', 'libcurl.so', 'libcurl-gnutls.so.4'{$ENDIF});

type
  PCurlSlist = Pointer;
  { What CurlWrite writes to. }
  TCurlBody = record
    Stream: TMemoryStream;
    MaxBytes: int64;
    TooLarge: boolean;
  end;
  PCurlBody = ^TCurlBody;

var
  CurlLock: TRTLCriticalSection;
  CurlTried: boolean;
  CurlLib: TLibHandle = NilHandle;
  curl_global_init: function(flags: clong): cint; cdecl;
  curl_easy_init: function: Pointer; cdecl;
  curl_easy_setopt: function(handle: Pointer; option: cint): cint; cdecl; varargs;
  curl_easy_perform: function(handle: Pointer): cint; cdecl;
  curl_easy_getinfo: function(handle: Pointer; info: cint): cint; cdecl; varargs;
  curl_easy_cleanup: procedure(handle: Pointer); cdecl;
  curl_easy_strerror: function(code: cint): PChar; cdecl;
  curl_slist_append: function(list: PCurlSlist; s: PChar): PCurlSlist; cdecl;
  curl_slist_free_all: procedure(list: PCurlSlist); cdecl;

{ Loads libcurl the first time; the lock keeps two jobs from doing it at
  once, and curl_global_init is not safe to run beside other threads'
  curl calls, which it comes before here. }
function CurlLoaded: boolean;
var
  Name: string;
begin
  EnterCriticalSection(CurlLock);
  try
    if not CurlTried then
    begin
      CurlTried := True;
      for Name in CurlNames do
        if (Name <> '') and (CurlLib = NilHandle) then
          CurlLib := LoadLibrary(Name);
      if CurlLib <> NilHandle then
      begin
        Pointer(curl_global_init) := GetProcAddress(CurlLib, 'curl_global_init');
        Pointer(curl_easy_init) := GetProcAddress(CurlLib, 'curl_easy_init');
        Pointer(curl_easy_setopt) := GetProcAddress(CurlLib, 'curl_easy_setopt');
        Pointer(curl_easy_perform) := GetProcAddress(CurlLib, 'curl_easy_perform');
        Pointer(curl_easy_getinfo) := GetProcAddress(CurlLib, 'curl_easy_getinfo');
        Pointer(curl_easy_cleanup) := GetProcAddress(CurlLib, 'curl_easy_cleanup');
        Pointer(curl_easy_strerror) := GetProcAddress(CurlLib, 'curl_easy_strerror');
        Pointer(curl_slist_append) := GetProcAddress(CurlLib, 'curl_slist_append');
        Pointer(curl_slist_free_all) := GetProcAddress(CurlLib, 'curl_slist_free_all');
        if not Assigned(curl_global_init) or not Assigned(curl_easy_init)
          or not Assigned(curl_easy_setopt) or not Assigned(curl_easy_perform)
          or not Assigned(curl_easy_getinfo) or not Assigned(curl_easy_cleanup)
          or not Assigned(curl_easy_strerror) or not Assigned(curl_slist_append)
          or not Assigned(curl_slist_free_all)
          or (curl_global_init(CURL_GLOBAL_DEFAULT) <> CURLE_OK) then
        begin
          UnloadLibrary(CurlLib);
          CurlLib := NilHandle;
        end;
      end;
    end;
    Result := CurlLib <> NilHandle;
  finally
    LeaveCriticalSection(CurlLock);
  end;
end;

{ Taking less than it was given ends the request (CURLE_WRITE_ERROR). }
function CurlWrite(ABuffer: PChar; ASize, ACount: csize_t;
  AData: Pointer): csize_t; cdecl;
begin
  Result := ASize * ACount;
  with PCurlBody(AData)^ do
    if OverLimit(MaxBytes, Stream.Size, Result) then
    begin
      TooLarge := True;
      Result := 0;
    end
    else
      Stream.WriteBuffer(ABuffer^, Result);
end;

{ Called at least once a second while the request runs, waiting for the
  answer too; not 0 ends it (CURLE_ABORTED_BY_CALLBACK). }
function CurlProgress(AData: Pointer; {%H-}ADownTotal, {%H-}ADown,
  {%H-}AUpTotal, {%H-}AUp: cint64): cint; cdecl;
begin
  Result := Ord(GivenUp(PGittanHttpRequest(AData)^));
end;

procedure Send(const ARequest: TGittanHttpRequest;
  var AResponse: TGittanHttpResponse);
var
  Curl: Pointer;
  List, Next: PCurlSlist;
  Others: TStringArray;
  Agent, Line: string;
  Errors: array[0..CURL_ERROR_SIZE] of char;
  Code: cint;
  Status: clong;
  Body: TMemoryStream;
  Taken: TCurlBody;
  Moved: PChar;
begin
  if not CurlLoaded then
  begin
    AResponse.Error := 'libcurl is not installed.';
    Exit;
  end;
  Curl := curl_easy_init();
  if Curl = nil then
  begin
    AResponse.Error := 'libcurl could not start a request.';
    Exit;
  end;
  List := nil;
  Body := TMemoryStream.Create;
  try
    Agent := UserAgentOf(ARequest.Headers, Others);
    { Keep curl from waiting a second for a 100 Continue on a big body. }
    for Line in Concat(Others, ['Expect:']) do
    begin
      Next := curl_slist_append(List, PChar(Line));
      if Next <> nil then
        List := Next;
    end;
    Errors[0] := #0;
    Taken.Stream := Body;
    Taken.MaxBytes := ARequest.MaxBytes;
    Taken.TooLarge := False;
    curl_easy_setopt(Curl, CURLOPT_URL, PChar(ARequest.Url));
    curl_easy_setopt(Curl, CURLOPT_USERAGENT, PChar(Agent));
    curl_easy_setopt(Curl, CURLOPT_HTTPHEADER, List);
    curl_easy_setopt(Curl, CURLOPT_ERRORBUFFER, @Errors[0]);
    curl_easy_setopt(Curl, CURLOPT_FOLLOWLOCATION, clong(Ord(not ARequest.StayPut)));
    curl_easy_setopt(Curl, CURLOPT_MAXREDIRS, clong(MaxHttpRedirects));
    curl_easy_setopt(Curl, CURLOPT_TIMEOUT, clong(ARequest.TimeoutSeconds));
    { No SIGALRM for the timeout, which would hit any thread. }
    curl_easy_setopt(Curl, CURLOPT_NOSIGNAL, clong(1));
    curl_easy_setopt(Curl, CURLOPT_ACCEPT_ENCODING, PChar(''));
    curl_easy_setopt(Curl, CURLOPT_WRITEFUNCTION, @CurlWrite);
    curl_easy_setopt(Curl, CURLOPT_WRITEDATA, Pointer(@Taken));
    if Assigned(ARequest.Cancel) then
    begin
      curl_easy_setopt(Curl, CURLOPT_XFERINFOFUNCTION, @CurlProgress);
      curl_easy_setopt(Curl, CURLOPT_XFERINFODATA, Pointer(@ARequest));
      curl_easy_setopt(Curl, CURLOPT_NOPROGRESS, clong(0));
    end;
    if ARequest.Method = 'HEAD' then
      curl_easy_setopt(Curl, CURLOPT_NOBODY, clong(1))
    else if ARequest.Method <> 'GET' then
    begin
      curl_easy_setopt(Curl, CURLOPT_POSTFIELDSIZE, clong(Length(ARequest.Body)));
      curl_easy_setopt(Curl, CURLOPT_POSTFIELDS, PChar(ARequest.Body));
      if ARequest.Method <> 'POST' then
        curl_easy_setopt(Curl, CURLOPT_CUSTOMREQUEST, PChar(ARequest.Method));
    end;
    Code := curl_easy_perform(Curl);
    if Code <> CURLE_OK then
    begin
      AResponse.Error := StrPas(@Errors[0]);
      if Taken.TooLarge then
        AResponse.Error := HttpTooLarge;
      if AResponse.Error = '' then
        AResponse.Error := StrPas(curl_easy_strerror(Code));
      Exit;
    end;
    Status := 0;
    curl_easy_getinfo(Curl, CURLINFO_RESPONSE_CODE, @Status);
    AResponse.Status := Status;
    Moved := nil;
    curl_easy_getinfo(Curl, CURLINFO_REDIRECT_URL, @Moved);
    if Moved <> nil then
      AResponse.Location := StrPas(Moved);
    SetLength(AResponse.Body, Body.Size);
    if Body.Size > 0 then
      Move(Body.Memory^, AResponse.Body[1], Body.Size);
  finally
    Body.Free;
    curl_slist_free_all(List);
    curl_easy_cleanup(Curl);
  end;
end;

{$ENDIF}

{ Sends ARequest, whatever it raises, with a reason when no answer came. }
function Answer(const ARequest: TGittanHttpRequest): TGittanHttpResponse;
begin
  Result := Default(TGittanHttpResponse);
  try
    Send(ARequest, Result);
  except
    on E: Exception do
    begin
      Result.Status := 0;
      Result.Error := E.Message;
    end;
  end;
  if Result.Status = 0 then
  begin
    Result.Body := '';
    { Given up: whatever the backend said of the task it cancelled. }
    if GivenUp(ARequest) then
      Result.Error := HttpGivenUp
    else if Result.Error = '' then
      Result.Error := 'No answer from ' + ARequest.Url;
  end;
end;

function HttpRequest(const AMethod, AUrl: string;
  const AHeaders: array of string; const ABody: string;
  ATimeoutSeconds: integer; ACancel: TGittanHttpCancel): TGittanHttpResponse;
var
  Request: TGittanHttpRequest;
  i: integer;
begin
  Request := Default(TGittanHttpRequest);
  Request.Cancel := ACancel;
  Request.Method := UpperCase(AMethod);
  Request.Url := AUrl;
  Request.Body := ABody;
  SetLength(Request.Headers, Length(AHeaders));
  for i := 0 to High(AHeaders) do
    Request.Headers[i] := AHeaders[i];
  Request.TimeoutSeconds := ATimeoutSeconds;
  if Request.TimeoutSeconds < 1 then
    Request.TimeoutSeconds := 1;
  Result := Answer(Request);
end;

function RedirectUrl(const AUrl, ALocation: string): string;
var
  Loc, Origin, Path, Query, Part, Kept: string;
  p, i: integer;
  c: char;
  Last: boolean;
begin
  Loc := Trim(ALocation);
  p := Pos('#', Loc);
  if p > 0 then
    SetLength(Loc, p - 1);
  Result := '';
  for c in Loc do
    if c in [#33..#126] - ['"', '<', '>', '\', '^', '`', '{', '|', '}'] then
      Result := Result + c
    else
      Result := Result + '%' + IntToHex(Ord(c), 2);
  Loc := Result;
  { A scheme of its own. }
  p := 1;
  while (p <= Length(Loc)) and (Loc[p] in ['A'..'Z', 'a'..'z', '0'..'9', '+', '-', '.']) do
    Inc(p);
  if (p > 1) and (p <= Length(Loc)) and (Loc[p] = ':') then
    Exit;
  p := Pos('://', AUrl);
  if Copy(Loc, 1, 2) = '//' then
    Exit(Copy(AUrl, 1, p) + Loc);
  i := p + 3;
  while (i <= Length(AUrl)) and not (AUrl[i] in ['/', '?', '#']) do
    Inc(i);
  Origin := Copy(AUrl, 1, i - 1);
  Path := Copy(AUrl, i, MaxInt);
  p := Pos('#', Path);
  if p > 0 then
    SetLength(Path, p - 1);
  if Loc = '' then
    Exit(Origin + Path);
  p := Pos('?', Path);
  if p > 0 then
    SetLength(Path, p - 1);
  if Loc[1] = '?' then
    Exit(Origin + Path + Loc);
  Query := '';
  p := Pos('?', Loc);
  if p > 0 then
  begin
    Query := Copy(Loc, p, MaxInt);
    SetLength(Loc, p - 1);
  end;
  if Loc[1] = '/' then
    Path := Loc
  else
    Path := Copy(Path, 1, LastDelimiter('/', Path)) + Loc;
  if Path[1] <> '/' then
    Path := '/' + Path;
  { Without its . and .. parts. }
  Kept := '';
  p := 2;
  repeat
    i := p;
    while (i <= Length(Path)) and (Path[i] <> '/') do
      Inc(i);
    Part := Copy(Path, p, i - p);
    Last := i > Length(Path);
    p := i + 1;
    if (Part = '.') or (Part = '..') then
    begin
      if Part = '..' then
        SetLength(Kept, Max(0, LastDelimiter('/', Kept) - 1));
      if Last then
        Kept := Kept + '/';
    end
    else
      Kept := Kept + '/' + Part;
  until Last;
  Result := Origin + Kept + Query;
end;

{ The redirects are followed here rather than by the backend, so each
  address is looked at before it is asked. }
function HttpGetWithin(const AUrl: string; const AHeaders: array of string;
  AAllow: TGittanHttpAllow; AMaxBytes: int64; ATimeoutSeconds: integer;
  ACancel: TGittanHttpCancel; APublicOnly: boolean): TGittanHttpResponse;
var
  Request: TGittanHttpRequest;
  Deadline, Now_: QWord;
  Host, Path: string;
  Network: THostNetwork;
  Secure: boolean;
  i, Hops, Port: integer;
begin
  Request := Default(TGittanHttpRequest);
  Request.Method := 'GET';
  Request.Url := AUrl;
  Request.Cancel := ACancel;
  Request.StayPut := True;
  Request.MaxBytes := AMaxBytes;
  SetLength(Request.Headers, Length(AHeaders));
  for i := 0 to High(AHeaders) do
    Request.Headers[i] := AHeaders[i];
  Deadline := GetTickCount64 + QWord(Max(1, ATimeoutSeconds)) * 1000;
  for Hops := 0 to MaxHttpRedirects do
  begin
    Result := Default(TGittanHttpResponse);
    if Assigned(AAllow) and not AAllow(Request.Url) then
    begin
      Result.Error := 'Not an address to ask: ' + Request.Url;
      Exit;
    end;
    Now_ := GetTickCount64;
    Network := hnPublic;
    if APublicOnly and (Now_ < Deadline) and
      SplitUrl(Request.Url, Secure, Host, Port, Path) then
      Network := HostNetwork(Host, Deadline - Now_, ACancel);
    if Network = hnPrivate then
    begin
      Result.Error := 'An address of a private network: ' + Request.Url;
      Exit;
    end;
    if GivenUp(Request) then
    begin
      Result.Error := HttpGivenUp;
      Exit;
    end;
    Now_ := GetTickCount64;
    if (Now_ >= Deadline) or (Network = hnNoAnswer) then
    begin
      Result.Error := 'The request timed out.';
      Exit;
    end;
    Request.TimeoutSeconds := (Deadline - Now_ + 999) div 1000;
    Result := Answer(Request);
    case Result.Status of
      301, 302, 303, 307, 308: ;
      else
        Exit;
    end;
    if Result.Location = '' then
      Exit;
    Request.Url := RedirectUrl(Request.Url, Result.Location);
  end;
  Result := Default(TGittanHttpResponse);
  Result.Error := 'Too many redirects.';
end;

function HttpGet(const AUrl: string; const AHeaders: array of string;
  ATimeoutSeconds: integer; ACancel: TGittanHttpCancel): TGittanHttpResponse;
begin
  Result := HttpRequest('GET', AUrl, AHeaders, '', ATimeoutSeconds, ACancel);
end;

function HttpOk(const AResponse: TGittanHttpResponse): boolean;
begin
  Result := (AResponse.Status >= 200) and (AResponse.Status < 300);
end;

function HttpFailure(const AResponse: TGittanHttpResponse): string;
begin
  if HttpOk(AResponse) then
    Result := ''
  else if AResponse.Status = 0 then
    Result := AResponse.Error
  else
    Result := Format('The server answered %d.', [AResponse.Status]);
end;

{$IFDEF GITTAN_CURL}
initialization
  InitCriticalSection(CurlLock);

finalization
  DoneCriticalSection(CurlLock);
{$ENDIF}
end.
