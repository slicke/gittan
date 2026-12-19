unit testpty;

{** Tests of gittan.pty: programs started on a terminal of their own,
  /bin/sh (cmd on Windows) doing what a shell in Gittan's terminal
  would. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, {$ifdef unix}BaseUnix,{$endif}
  {$ifdef freebsd}Process,{$endif} gittan.pty;

type
  TPtyTest = class(TTestCase)
  private
    FPty: TGittanPty;
    FOutput: string;
    procedure StartSh(const ALine: string; AEnv: TStrings = nil;
      const ADir: string = ''; ACols: integer = 80; ARows: integer = 24);
    {** Reads until AText came, or for AMs; true when it came. }
    function ReadUntil(const AText: string; AMs: integer = 5000): boolean;
    {** Reads until the terminal closes; true when it did within AMs. }
    function ReadToEnd(AMs: integer = 5000): boolean;
    function WaitExit(AMs: integer = 5000): boolean;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestTerminalAndSize;
    procedure TestEnvironmentAndDir;
    procedure TestInput;
    procedure TestResize;
    procedure TestTerminate;
    procedure TestMissingProgram;
    procedure TestReader;
    procedure TestReaderParts;
    procedure TestWriteDoesNotWait;
    procedure TestPasteIsTaken;
    procedure TestFreeReaps;
    procedure TestHighFileClosed;
  end;

implementation

{$if (defined(unix) and not defined(haiku)) or defined(windows)}
{$define HAS_PTY}
{$endif}

procedure TPtyTest.SetUp;
begin
  {$ifndef HAS_PTY}
  Ignore('no pty here yet');
  {$endif}
  FPty := TGittanPty.Create;
  FOutput := '';
end;

procedure TPtyTest.TearDown;
begin
  FreeAndNil(FPty);
end;

procedure TPtyTest.StartSh(const ALine: string; AEnv: TStrings; const ADir: string;
  ACols, ARows: integer);
{$ifdef windows}
var
  Shell: string;
{$endif}
begin
  {$ifdef windows}
  { cmd.exe where Windows keeps it when ComSpec is not set. }
  Shell := GetEnvironmentVariable('ComSpec');
  if Shell = '' then
    Shell := IncludeTrailingPathDelimiter(GetEnvironmentVariable('SystemRoot')) +
      'System32\cmd.exe';
  { /v:on for !NAME!, read when the line runs rather than when it is
    read. }
  AssertTrue('start: ' + FPty.Error, FPty.Start(Shell,
    ['/v:on', '/c', ALine], ADir, AEnv, ACols, ARows));
  {$else}
  AssertTrue('start: ' + FPty.Error, FPty.Start('/bin/sh', ['-c', ALine], ADir, AEnv,
    ACols, ARows));
  {$endif}
  AssertTrue('pid', FPty.Pid > 0);
end;

function TPtyTest.ReadUntil(const AText: string; AMs: integer): boolean;
var
  Stop: QWord;
  Buf: array[0..4095] of char;
  N: integer;
begin
  Stop := GetTickCount64 + AMs;
  while Pos(AText, FOutput) = 0 do
  begin
    if GetTickCount64 > Stop then
      Exit(False);
    if not FPty.WaitReadable(50) then
      Continue;
    N := FPty.Read(Buf, SizeOf(Buf));
    if N < 0 then
      Continue;
    if N = 0 then
      Exit(Pos(AText, FOutput) > 0);
    FOutput := FOutput + Copy(Buf, 1, N);
  end;
  Result := True;
end;

function TPtyTest.ReadToEnd(AMs: integer): boolean;
var
  Stop: QWord;
  Buf: array[0..4095] of char;
  N: integer;
begin
  Stop := GetTickCount64 + AMs;
  repeat
    if GetTickCount64 > Stop then
      Exit(False);
    { Continue goes to the until: N must not end the loop. }
    N := 1;
    if not FPty.WaitReadable(50) then
      Continue;
    N := FPty.Read(Buf, SizeOf(Buf));
    if N < 0 then
      N := 1
    else if N > 0 then
      FOutput := FOutput + Copy(Buf, 1, N);
  until N <= 0;
  Result := True;
end;

function TPtyTest.WaitExit(AMs: integer): boolean;
var
  Stop: QWord;
begin
  Stop := GetTickCount64 + AMs;
  while FPty.Running do
  begin
    if GetTickCount64 > Stop then
      Exit(False);
    Sleep(10);
  end;
  Result := True;
end;

procedure TPtyTest.TestTerminalAndSize;
begin
  {$ifdef windows}
  { mode con speaks of the console it runs on. }
  StartSh('echo IS-TTY& mode con', nil, '', 100, 30);
  AssertTrue('read to end', ReadToEnd);
  AssertTrue(FOutput, Pos('IS-TTY', FOutput) > 0);
  AssertTrue(FOutput, Pos(': 30'#13#10, FOutput) + Pos(':          30', FOutput) > 0);
  AssertTrue(FOutput, Pos('100', FOutput) > 0);
  {$else}
  StartSh('test -t 0 && test -t 1 && echo IS-TTY; stty size', nil, '', 100, 30);
  AssertTrue('read to end', ReadToEnd);
  AssertTrue(FOutput, Pos('IS-TTY', FOutput) > 0);
  AssertTrue(FOutput, Pos('30 100', FOutput) > 0);
  { The terminal turns a line end into CR LF, as a terminal window gets. }
  AssertTrue(FOutput, Pos('IS-TTY'#13#10, FOutput) > 0);
  {$endif}
  AssertTrue('exit', WaitExit);
  AssertEquals(0, FPty.ExitCode);
end;

procedure TPtyTest.TestEnvironmentAndDir;
var
  Env: TStringList;
  Dir: string;
begin
  { A space in the folder's name, as a user's folder may have. }
  Dir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'gittan pty test ' +
    IntToStr(GetProcessID);
  ForceDirectories(Dir);
  Env := TStringList.Create;
  try
    TermEnvironment(Env);
    Env.Add('GITTAN_PTY_TEST=hello there åäö');
    {$ifdef windows}
    { A folder named in the environment that is not all ASCII, as
      APPDATA is under a user name such as Björn: the name must come
      through the environment block whole for cd to find it. cd takes
      the rest of its line as the folder, where if exist would stop at a
      space in the name. }
    ForceDirectories(Dir + '\Björn åäö');
    Env.Add('GITTAN_PTY_DIR=' + Dir + '\Björn åäö');
    StartSh('echo [!GITTAN_PTY_TEST!]& cd& cd /d !GITTAN_PTY_DIR!&& echo DIR-OK',
      Env, Dir);
    {$else}
    StartSh('echo "[$GITTAN_PTY_TEST]"; pwd', Env, Dir);
    {$endif}
    AssertTrue('read to end', ReadToEnd);
  finally
    Env.Free;
    {$ifdef windows}
    RemoveDir(Dir + '\Björn åäö');
    {$endif}
    RemoveDir(Dir);
  end;
  AssertTrue(FOutput, Pos('[hello there åäö]', FOutput) > 0);
  AssertTrue(FOutput, Pos(ExtractFileName(Dir), FOutput) > 0);
  {$ifdef windows}
  AssertTrue(FOutput, Pos('DIR-OK', FOutput) > 0);
  {$endif}
end;

procedure TPtyTest.TestInput;
begin
  {$ifdef windows}
  StartSh('set /p L=name? & echo got:!L!& exit 3');
  {$else}
  StartSh('printf "name? "; read L; echo "got:$L"; exit 3');
  {$endif}
  {$ifdef windows}
  { The console draws its screen: a space at the end of a line is not
    sent until something follows it. }
  AssertTrue('prompt', ReadUntil('name?'));
  {$else}
  AssertTrue('prompt', ReadUntil('name? '));
  {$endif}
  { Return is CR on a terminal; the line discipline makes it the line's
    end and echoes what was typed. }
  AssertTrue('write', FPty.Write('abc'#13));
  AssertTrue(FOutput, ReadUntil('got:abc'));
  AssertTrue(FOutput, Pos('abc', FOutput) < Pos('got:abc', FOutput));
  {$ifndef windows}
  AssertTrue(FOutput, Pos('name? abc', FOutput) > 0);
  {$endif}
  AssertTrue('read to end', ReadToEnd);
  AssertTrue('exit', WaitExit);
  AssertEquals(3, FPty.ExitCode);
end;

procedure TPtyTest.TestResize;
{$ifdef windows}
var
  R, C: integer;

  { Where ' '+S stands last on its line in the output, ended either way;
    0 when nowhere. }
  function At(const S: string): integer;
  var
    Crlf, Erase: integer;
  begin
    Crlf := Pos(' ' + S + #13#10, FOutput);
    Erase := Pos(' ' + S + #27'[K', FOutput);
    if (Crlf = 0) or ((Erase > 0) and (Erase < Crlf)) then
      Result := Erase
    else
      Result := Crlf;
  end;
{$endif}

begin
  {$ifdef windows}
  { cmd has no signal to wait for: it asks once the line it waits for
    comes, after the resize. }
  StartSh('echo ready& set /p L=& mode con');
  AssertTrue(FOutput, ReadUntil('ready'));
  FPty.Resize(50, 10);
  AssertEquals(50, FPty.Cols);
  AssertEquals(10, FPty.Rows);
  AssertTrue('write', FPty.Write('go'#13));
  { mode con's answer ends cmd. The height and the width each stand
    last on their line (the word before is in the system's language):
    the line's end comes right after, or, where conhost draws the
    screen again after the resize (seen on Windows on Arm), an erase to
    the line's end first. Rows and Cols above are only what was asked
    for; this is what the console became. }
  AssertTrue('read to end', ReadToEnd(10000));
  { The height (Lines) comes before the width (Columns). }
  R := At('10');
  C := At('50');
  AssertTrue(FOutput, (R > 0) and (C > R));
  {$else}
  StartSh('trap "stty size; exit 0" WINCH; echo ready; ' +
    'while :; do sleep 0.1; done');
  AssertTrue(FOutput, ReadUntil('ready'));
  FPty.Resize(50, 10);
  AssertEquals(50, FPty.Cols);
  AssertEquals(10, FPty.Rows);
  AssertTrue(FOutput, ReadUntil('10 50'));
  {$endif}
  AssertTrue('exit', WaitExit);
end;

procedure TPtyTest.TestTerminate;
begin
  {$ifdef windows}
  StartSh('echo up& ping -n 30 127.0.0.1 >nul& echo late');
  {$else}
  StartSh('echo up; sleep 30; echo late');
  {$endif}
  AssertTrue(FOutput, ReadUntil('up'));
  AssertTrue('running', FPty.Running);
  FPty.Terminate;
  AssertTrue('read to end', ReadToEnd);
  AssertTrue('exit', WaitExit);
  {$ifdef windows}
  { TerminateProcess's code, not -1, which Running keeps when it cannot
    read one. }
  AssertEquals('ended by TerminateProcess', 1, FPty.ExitCode);
  {$else}
  AssertEquals('ended by SIGHUP', 129, FPty.ExitCode);
  {$endif}
  AssertEquals(FOutput, 0, Pos('late', FOutput));
end;

procedure TPtyTest.TestMissingProgram;
begin
  {$ifdef windows}
  { CreateProcess says so itself. }
  AssertFalse(FPty.Start('C:\nonexistent\gittan-program.exe', [], '', nil, 80, 24));
  AssertTrue(FPty.Error, FPty.Error <> '');
  Exit;
  {$endif}
  { The child reports the failed exec before Start returns. }
  AssertFalse(FPty.Start('/nonexistent/gittan-program', [], '', nil, 80, 24));
  AssertTrue(FPty.Error, Pos('/nonexistent/gittan-program: ', FPty.Error) = 1);
  { So does a folder that is gone, rather than starting in Gittan's. }
  FreeAndNil(FPty);
  FPty := TGittanPty.Create;
  AssertFalse(FPty.Start('/bin/sh', ['-c', 'true'], '/nonexistent/gittan-dir', nil, 80, 24));
  AssertTrue(FPty.Error, Pos('/nonexistent/gittan-dir: ', FPty.Error) = 1);
end;

procedure TPtyTest.TestReader;
var
  Reader: TGittanPtyReader;
  Stop: QWord;
  S: string;
begin
  {$ifdef windows}
  StartSh('for /l %i in (0,1,1999) do @echo line %i');
  {$else}
  StartSh('i=0; while [ $i -lt 2000 ]; do echo "line $i"; i=$((i+1)); done');
  {$endif}
  Reader := TGittanPtyReader.Create(FPty);
  try
    S := '';
    Stop := GetTickCount64 + 10000;
    while not Reader.Ended and (GetTickCount64 < Stop) do
    begin
      S := S + Reader.Take;
      Sleep(10);
    end;
    AssertTrue('ended', Reader.Ended);
    S := S + Reader.Take;
  finally
    Reader.Free;
  end;
  AssertTrue('first', Pos('line 0'#13#10, S) > 0);
  AssertTrue('last', Pos('line 1999'#13#10, S) > 0);
end;

{ Bytes as text, the control ones as #n: what a failed comparison shows. }
function Shown(const S: string): string;
var
  i: integer;
begin
  Result := '';
  for i := 1 to Length(S) do
    if S[i] < ' ' then
      Result := Result + '#' + IntToStr(Ord(S[i]))
    else
      Result := Result + S[i];
end;

procedure TPtyTest.TestReaderParts;
{$ifndef windows}
var
  Reader: TGittanPtyReader;
  Stop: QWord;
  S, Part, Want: string;
  Done: boolean;
  i: integer;
{$endif}
begin
  {$ifdef windows}
  Ignore('seq is Unix');
  {$else}
  { More than the reader keeps (it waits when full), taken in small
    parts: every byte comes, in order, and none twice. Without ONLCR:
    macOS's terminal driver writes a CR twice now and then when its
    queue fills between the CR and the LF it makes of a newline, and
    this tests the reader, not the driver. }
  StartSh('stty -onlcr; seq 1 300000');
  Reader := TGittanPtyReader.Create(FPty);
  try
    S := '';
    Stop := GetTickCount64 + 30000;
    repeat
      { Ended first: what came before it is all in the buffer. }
      Done := Reader.Ended;
      Part := Reader.Take(100);
      AssertTrue('part size', Length(Part) <= 100);
      if Part <> '' then
        S := S + Part
      else if Done then
        Break
      else
        Sleep(1);
    until GetTickCount64 > Stop;
    AssertTrue('ended', Reader.Ended);
  finally
    Reader.Free;
  end;
  Want := '';
  for i := 1 to 300000 do
    Want := Want + IntToStr(i) + #10;
  if Want <> S then
  begin
    i := 1;
    while (i <= Length(Want)) and (i <= Length(S)) and (Want[i] = S[i]) do
      Inc(i);
    Fail(Format('length %d, wanted %d; from byte %d: %s, wanted %s',
      [Length(S), Length(Want), i, Shown(Copy(S, i - 20, 60)), Shown(Copy(Want, i - 20, 60))]));
  end;
  {$endif}
end;

procedure TPtyTest.TestWriteDoesNotWait;
var
  Start: QWord;
begin
  {$ifdef windows}
  { A program that reads nothing: the writer thread has the paste, and
    freeing the terminal ends a write still waiting. }
  StartSh('echo up& ping -n 4 127.0.0.1 >nul');
  AssertTrue(FOutput, ReadUntil('up'));
  Start := GetTickCount64;
  AssertTrue('write', FPty.Write(StringOfChar('x', 2000000)));
  AssertTrue('came back at once', GetTickCount64 - Start < 500);
  FPty.Terminate;
  AssertTrue('exit', WaitExit);
  FreeAndNil(FPty);
  AssertTrue('freed at once', GetTickCount64 - Start < 3000);
  {$else}
  {$ifndef unix}
  Ignore('no terminal here');
  {$else}
  { A program that reads nothing: what the terminal cannot take is kept,
    and Write comes back at once. }
  StartSh('stty raw -echo; echo up; sleep 2');
  AssertTrue(FOutput, ReadUntil('up'));
  Start := GetTickCount64;
  AssertTrue('write', FPty.Write(StringOfChar('x', 200000)));
  AssertTrue('came back at once', GetTickCount64 - Start < 500);
  AssertTrue('kept the rest', FPty.HasPending);
  FPty.Terminate;
  AssertTrue('exit', WaitExit);
  {$endif}
  {$endif}
end;

{ A paste the program reads goes at the program's pace, not a piece of
  the terminal's buffer for each call: 300 KB took over four seconds on
  macOS at one write every 15 ms. }
procedure TPtyTest.TestPasteIsTaken;
{$if defined(unix) and defined(HAS_PTY)}
var
  Stop: QWord;
begin
  StartSh('stty raw -echo; echo up; cat >/dev/null');
  AssertTrue(FOutput, ReadUntil('up'));
  AssertTrue('write', FPty.Write(StringOfChar('x', 300000)));
  Stop := GetTickCount64 + 2000;
  while FPty.HasPending and (GetTickCount64 < Stop) do
  begin
    Sleep(15);
    AssertTrue('flush', FPty.Flush);
  end;
  AssertFalse('taken', FPty.HasPending);
  FPty.Terminate;
  AssertTrue('exit', WaitExit);
end;
{$else}
begin
  Ignore('the writer thread writes here');
end;
{$endif}

procedure TPtyTest.TestFreeReaps;
{$ifdef unix}
var
  Pid: longint;
  Status: cint;
{$endif}
begin
  {$ifndef unix}
  Ignore('no zombies on Windows');
  {$else}
  StartSh('echo up; sleep 30');
  AssertTrue(FOutput, ReadUntil('up'));
  Pid := FPty.Pid;
  FreeAndNil(FPty);
  { Reaped already: waitpid knows no such child. }
  AssertTrue('reaped', FpWaitPid(Pid, Status, WNOHANG) < 0);
  {$endif}
end;

{ A file left open above the limit (the limit lowered after it was
  opened) does not reach the shell. Whether the shell has it open is
  asked of /dev/fd, which lists the open ones on Linux and macOS, and on
  FreeBSD, whose /dev/fd lists 0 to 2 only without fdescfs, of procstat;
  the same question asked of Gittan itself first must find it open, so
  an answer of closed means closed. }
procedure TPtyTest.TestHighFileClosed;
{$if defined(unix) and declared(RLIMIT_NOFILE)}
const
  High = 2000;
var
  Old, Raised: TRLimit;
  Null, Fd: cint;
  {$ifdef freebsd}
  Answer: string;
  {$endif}

  { A line for sh that prints still-open or was-closed for descriptor
    High of the process APid; on FreeBSD procstat-failed when procstat
    does, whose empty answer would look closed. }
  function OpenCheck(const APid: string): string;
  begin
    {$ifdef freebsd}
    Result := 'if out=$(procstat -f ' + APid + '); then echo "$out" | awk ''$3 == "' +
      IntToStr(High) + '" { f = 1 } END { if (f) print "still-open"; else print "was-closed" }''; ' +
      'else echo procstat-failed; fi';
    {$else}
    Result := 'if [ -e /dev/fd/' + IntToStr(High) + ' ]; then echo still-open; ' +
      'else echo was-closed; fi';
    {$endif}
  end;
{$endif}
begin
  {$if not (defined(unix) and declared(RLIMIT_NOFILE))}
  Ignore('no descriptor limit here');
  {$else}
  AssertEquals('getrlimit', 0, FpGetRLimit(RLIMIT_NOFILE, @Old));
  if Old.rlim_max <= High then
    Ignore('the hard limit is too low');
  Raised := Old;
  Raised.rlim_cur := High + 1;
  AssertEquals('raise', 0, FpSetRLimit(RLIMIT_NOFILE, @Raised));
  { fcntl's F_DUPFD, 0 on Linux and macOS; not close-on-exec. }
  Null := FpOpen('/dev/null', O_RDONLY);
  Fd := FpFcntl(Null, 0, High);
  FpClose(Null);
  try
    AssertEquals('dup', High, Fd);
    Raised.rlim_cur := 1024;
    AssertEquals('lower', 0, FpSetRLimit(RLIMIT_NOFILE, @Raised));
    { The check sees the file where it is open: in Gittan. }
    {$ifdef freebsd}
    AssertTrue('procstat', RunCommand('/bin/sh', ['-c', OpenCheck(IntToStr(GetProcessID))],
      Answer, [poNoConsole]));
    AssertTrue(Answer, Pos('still-open', Answer) > 0);
    {$else}
    AssertTrue('/dev/fd shows it', FileExists('/dev/fd/' + IntToStr(High)));
    {$endif}
    StartSh(OpenCheck('$$'));
    AssertTrue(FOutput, ReadUntil('-'));
    AssertTrue(FOutput, ReadToEnd);
    AssertTrue(FOutput, Pos('was-closed', FOutput) > 0);
  finally
    if Fd >= 0 then
      FpClose(Fd);
    FpSetRLimit(RLIMIT_NOFILE, @Old);
  end;
  {$endif}
end;

initialization
  RegisterTest(TPtyTest);

end.
