unit testaskpass;

{** Tests of gittan.askpass: the script git and ssh run for a password,
  answered and given up, and git itself asking through it. Unix only, as
  the unit is. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Process, fpcunit, testregistry, testhelpers, gittan.askpass, gittan.git;

type
  TAskpassTest = class(TTestCase)
  private
    FAsk: TGittanAskpass;
    function WaitNext(out AId, APrompt, AKind: string): boolean;
    function Started(const AArgs: array of string; const AEnv: array of string): TProcess;
    function OutputOf(AProcess: TProcess): string;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestPrompts;
    procedure TestAnswer;
    procedure TestCancel;
    procedure TestGitAsks;
    procedure TestRemoteEnvironment;
    procedure TestStaleLeavesOthers;
    procedure TestUnreadableQuestion;
    procedure TestGoneAsker;
  end;

implementation

{$IFDEF UNIX}
uses
  BaseUnix;

procedure WriteText(const APath, AText: string);
var
  S: TFileStream;
begin
  S := TFileStream.Create(APath, fmCreate);
  try
    if AText <> '' then
      S.WriteBuffer(AText[1], Length(AText));
  finally
    S.Free;
  end;
end;
{$ENDIF}

procedure TAskpassTest.SetUp;
begin
  FAsk := TGittanAskpass.Create;
end;

procedure TAskpassTest.TearDown;
begin
  SetAskpass(nil);
  FAsk.Free;
end;

{ The next question, waiting up to five seconds for the script to ask. }
function TAskpassTest.WaitNext(out AId, APrompt, AKind: string): boolean;
var
  i: integer;
begin
  for i := 1 to 100 do
  begin
    if FAsk.Next(AId, APrompt, AKind) then
      Exit(True);
    Sleep(50);
  end;
  Result := False;
end;

{ AArgs run in the background, with AEnv in the environment in place of
  what it had by those names: of two GIT_ASKPASS the first counts, and VS
  Code's terminal sets one, so git asked there and the test waited. }
function TAskpassTest.Started(const AArgs: array of string;
  const AEnv: array of string): TProcess;
var
  i: integer;
  Line: string;

  function Replaced(const ALine: string): boolean;
  var
    Added: string;
  begin
    for Added in AEnv do
      if Copy(ALine, 1, Pos('=', ALine)) = Copy(Added, 1, Pos('=', Added)) then
        Exit(True);
    Result := False;
  end;

begin
  Result := TProcess.Create(nil);
  Result.Executable := AArgs[0];
  for i := 1 to High(AArgs) do
    Result.Parameters.Add(AArgs[i]);
  { EnvironmentStrings, not GetEnvironmentString: that counts once and
    keeps the number, so it missed the variables set since (the last of
    GIT_CONFIG_KEY_0 and GIT_CONFIG_VALUE_0 the submodule tests add, and
    git refused a count without its value). }
  for Line in EnvironmentStrings do
    if not Replaced(Line) then
      Result.Environment.Add(Line);
  for i := 0 to High(AEnv) do
    Result.Environment.Add(AEnv[i]);
  Result.Options := [poUsePipes];
  Result.Execute;
end;

{ What is left in AStream, a pipe of a process that ended. }
function StreamText(AStream: TStream): string;
var
  Buf: array[0..1023] of char;
  n: integer;
begin
  Result := '';
  if AStream = nil then
    Exit;
  repeat
    n := AStream.Read(Buf, SizeOf(Buf));
    if n > 0 then
      Result := Result + Copy(Buf, 0, n);
  until n <= 0;
end;

{ What AProcess wrote, once it ended. }
function TAskpassTest.OutputOf(AProcess: TProcess): string;
var
  Buf: array[0..1023] of char;
  n: integer;
begin
  Result := '';
  repeat
    n := AProcess.Output.Read(Buf, SizeOf(Buf));
    if n > 0 then
      Result := Result + Copy(Buf, 0, n);
  until n <= 0;
  AProcess.WaitOnExit;
end;

procedure TAskpassTest.TestPrompts;
begin
  AssertEquals('Cancelled: git asked for the password for ''http://ann@127.0.0.1:8765'' and got no answer.',
    AskpassError('error: unable to read askpass response from ''/tmp/x/askpass.sh''' + #10 +
    'fatal: could not read Password for ''http://ann@127.0.0.1:8765'': terminal prompts disabled' + #10));
  AssertEquals('fatal: Authentication failed', AskpassError('fatal: Authentication failed'));
  AssertTrue(AskpassEchoes('Username for ''https://example.com'': '));
  AssertFalse(AskpassEchoes('Password for ''https://ann@example.com'': '));
  AssertFalse(AskpassEchoes('Enter passphrase for key ''/home/ann/.ssh/id_ed25519'': '));
  AssertTrue(AskpassYesNo('Are you sure you want to continue connecting (yes/no/[fingerprint])? '));
  AssertTrue(AskpassEchoes('Are you sure you want to continue connecting (yes/no)? '));
  AssertFalse(AskpassYesNo('Password: '));
end;

procedure TAskpassTest.TestAnswer;
var
  P: TProcess;
  Id, Other, Prompt, Kind: string;
begin
  {$IFNDEF UNIX}
  Ignore('Unix only');
  {$ENDIF}
  AssertTrue('ok', FAsk.Ok);
  { A folder of a Gittan that is gone is removed by the next. }
  Other := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'gittan-askpass-999999-0000';
  ForceDirectories(Other);
  FileClose(FileCreate(Other + '/askpass.sh'));
  TGittanAskpass.Create.Free;
  AssertFalse('stale folder removed', DirectoryExists(Other));
  AssertEquals(3, Length(FAsk.Environment));
  AssertEquals('GIT_ASKPASS=' + FAsk.Script, FAsk.Environment[0]);
  AssertFalse('none yet', FAsk.Next(Id, Prompt, Kind));
  P := Started([FAsk.Script, 'Password for ''https://ann@example.com'': '], ['SSH_ASKPASS_PROMPT=']);
  try
    AssertTrue('asked', WaitNext(Id, Prompt, Kind));
    AssertEquals('Password for ''https://ann@example.com'':', Prompt);
    AssertEquals('', Kind);
    AssertFalse('given once', FAsk.Next(Other, Prompt, Kind));
    AssertTrue('answered', FAsk.Answer(Id, 'sec''ret $x'));
    AssertEquals('sec''ret $x' + LineEnding, OutputOf(P));
    AssertEquals(0, P.ExitStatus);
    AssertFalse('gone', FAsk.Answer(Id, 'again'));
  finally
    P.Free;
  end;
  { ssh's confirmation: the exit status is the answer. }
  P := Started([FAsk.Script, 'Allow use of key?'], ['SSH_ASKPASS_PROMPT=confirm']);
  try
    AssertTrue('confirm asked', WaitNext(Id, Prompt, Kind));
    AssertEquals('confirm', Kind);
    AssertTrue('confirmed', FAsk.Answer(Id, ''));
    OutputOf(P);
    AssertEquals(0, P.ExitStatus);
  finally
    P.Free;
  end;
  { A notice with nothing to answer is not asked. }
  P := Started([FAsk.Script, 'Confirm user presence'], ['SSH_ASKPASS_PROMPT=none']);
  try
    OutputOf(P);
    AssertEquals(0, P.ExitStatus);
    AssertFalse('none not asked', FAsk.Next(Id, Prompt, Kind));
  finally
    P.Free;
  end;
end;

procedure TAskpassTest.TestCancel;
var
  P: TProcess;
  Id, Prompt, Kind: string;
begin
  {$IFNDEF UNIX}
  Ignore('Unix only');
  {$ENDIF}
  P := Started([FAsk.Script, 'Password: '], ['SSH_ASKPASS_PROMPT=']);
  try
    AssertTrue(WaitNext(Id, Prompt, Kind));
    FAsk.Cancel(Id);
    AssertEquals('', OutputOf(P));
    AssertEquals(1, P.ExitStatus);
  finally
    P.Free;
  end;
  { Every question given up, this one before it was taken. }
  P := Started([FAsk.Script, 'Password: '], ['SSH_ASKPASS_PROMPT=']);
  try
    while P.Running and not FileExists(ExtractFilePath(FAsk.Script) + IntToStr(P.ProcessID) +
      '.ask') do
      Sleep(10);
    FAsk.CancelAll;
    AssertEquals('', OutputOf(P));
    AssertEquals(1, P.ExitStatus);
    AssertFalse('nothing left to ask', FAsk.Next(Id, Prompt, Kind));
  finally
    P.Free;
  end;
  { Once the askpass is closing, a script asks nothing. }
  FileClose(FileCreate(ExtractFilePath(FAsk.Script) + 'closed'));
  P := Started([FAsk.Script, 'Password: '], ['SSH_ASKPASS_PROMPT=']);
  try
    AssertEquals('', OutputOf(P));
    AssertEquals(1, P.ExitStatus);
    AssertFalse(FAsk.Next(Id, Prompt, Kind));
  finally
    P.Free;
  end;
  DeleteFile(ExtractFilePath(FAsk.Script) + 'closed');
  { Freed with a question waiting: the script ends. }
  P := Started([FAsk.Script, 'Password: '], ['SSH_ASKPASS_PROMPT=']);
  try
    AssertTrue(WaitNext(Id, Prompt, Kind));
    FreeAndNil(FAsk);
    OutputOf(P);
    AssertEquals(1, P.ExitStatus);
  finally
    P.Free;
  end;
end;

{ git asks for the user name and the password of a host no credential
  helper knows through GIT_ASKPASS, as for a fetch over HTTPS, and
  gives what was answered back. }
procedure TAskpassTest.TestGitAsks;
var
  P: TProcess;
  Id, Prompt, Kind, Input, Output: string;
begin
  {$IFNDEF UNIX}
  Ignore('Unix only');
  {$ENDIF}
  P := Started(['git', '-c', 'credential.helper=', 'credential', 'fill'], FAsk.Environment);
  try
    Input := 'protocol=https' + #10 + 'host=example.invalid' + #10 + #10;
    P.Input.Write(Input[1], Length(Input));
    P.CloseInput;
    if not WaitNext(Id, Prompt, Kind) then
    begin
      { What git said, for a failure on a machine of CI's. }
      if P.Running then
        P.Terminate(1);
      P.WaitOnExit;
      Fail('no question for the user name; git exited ' + IntToStr(P.ExitStatus) + ': ' +
        StreamText(P.Stderr) + ' / ' + StreamText(P.Output));
    end;
    AssertTrue(Prompt, Pos('Username for ''https://example.invalid''', Prompt) = 1);
    AssertTrue(AskpassEchoes(Prompt));
    AssertTrue(FAsk.Answer(Id, 'ann'));
    AssertTrue('password', WaitNext(Id, Prompt, Kind));
    AssertTrue(Prompt, Pos('Password for ''https://ann@example.invalid''', Prompt) = 1);
    AssertFalse(AskpassEchoes(Prompt));
    AssertTrue(FAsk.Answer(Id, 'hunter2'));
    Output := OutputOf(P);
    AssertTrue(Output, Pos('username=ann' + #10, Output) > 0);
    AssertTrue(Output, Pos('password=hunter2' + #10, Output) > 0);
  finally
    P.Free;
  end;
end;

{ With the app's askpass, a command the user started asks: no batch
  mode for ssh, and the variables; unasked ones are as before, and the
  user's own core.askPass is kept. }
procedure TAskpassTest.TestRemoteEnvironment;
var
  Env: TStringArray;
  Dir, All, Output, Err: string;
  i: integer;

  function Joined(const AEnv: TStringArray): string;
  var
    j: integer;
  begin
    Result := '';
    for j := 0 to High(AEnv) do
      Result := Result + AEnv[j] + #10;
  end;

begin
  {$IFNDEF UNIX}
  Ignore('Unix only');
  {$ENDIF}
  if (GetEnvironmentVariable('GIT_SSH_COMMAND') <> '') or (GetEnvironmentVariable('GIT_SSH') <> '') or
    (GetEnvironmentVariable('GIT_ASKPASS') <> '') or (GetEnvironmentVariable('SSH_ASKPASS') <> '') then
    Ignore('the environment runs ssh or asks its own way');
  Dir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'gittan-askpass-test-' +
    IntToStr(GetProcessID);
  ForceDirectories(Dir);
  try
    AssertTrue(RunGitIn(Dir, ['init', '-q'], Output, Err));
    All := Joined(RemoteEnvironmentIn(Dir, 0, False, True));
    AssertTrue('none set yet: batch mode', Pos('BatchMode=yes', All) > 0);
    AssertTrue(Pos('ASKPASS', All) = 0);
    SetAskpass(FAsk);
    All := Joined(RemoteEnvironmentIn(Dir));
    AssertTrue('not asked for', Pos('BatchMode=yes', All) > 0);
    AssertTrue(Pos('ASKPASS', All) = 0);
    Env := RemoteEnvironmentIn(Dir, 0, False, True);
    All := Joined(Env);
    AssertTrue(All, Pos('BatchMode', All) = 0);
    AssertTrue(All, Pos('GIT_ASKPASS=' + FAsk.Script + #10, All) > 0);
    AssertTrue(All, Pos('SSH_ASKPASS=' + FAsk.Script + #10, All) > 0);
    AssertTrue(All, Pos('SSH_ASKPASS_REQUIRE=force' + #10, All) > 0);
    AssertTrue(RunGitIn(Dir, ['config', 'core.askPass', '/usr/local/bin/my-askpass'], Output, Err));
    All := Joined(RemoteEnvironmentIn(Dir, 0, False, True));
    AssertTrue('the user''s own', Pos('GIT_ASKPASS=', All) = 0);
    AssertTrue('ssh still asks', Pos('SSH_ASKPASS=', All) > 0);
    for i := 0 to High(Env) do
      AssertTrue(Env[i] <> '');
  finally
    RemoveTree(Dir);
  end;
end;

{ A link named as a stale folder (a dead process id) in the temporary
  folder, as another user could put in a shared /tmp, is not followed:
  what it points at stays. }
procedure TAskpassTest.TestStaleLeavesOthers;
{$IFDEF UNIX}
var
  Target, Link: string;
  Ask: TGittanAskpass;
{$ENDIF}
begin
  {$IFDEF UNIX}
  Target := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'gittan-stale-target-' +
    IntToStr(GetProcessID);
  Link := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'gittan-askpass-999999999-' +
    IntToStr(GetProcessID);
  ForceDirectories(Target);
  WriteText(Target + '/keep', 'keep');
  AssertEquals(0, FpSymlink(PChar(Target), PChar(Link)));
  try
    Ask := TGittanAskpass.Create;
    Ask.Free;
    AssertTrue('the file the link points at stays', FileExists(Target + '/keep'));
  finally
    DeleteFile(Link);
    DeleteFile(Target + '/keep');
    RemoveDir(Target);
  end;
  {$ENDIF}
end;

{ A question that cannot be read is given up, and the next one is
  reached. }
procedure TAskpassTest.TestUnreadableQuestion;
{$IFDEF UNIX}
var
  Dir, Id, Prompt, Kind: string;
{$ENDIF}
begin
  {$IFDEF UNIX}
  if not FAsk.Ok then
    Fail('no askpass');
  { root reads a file of mode 000 (Haiku, the FreeBSD VM). }
  if FpGetuid = 0 then
    Exit;
  Dir := ExtractFileDir(FAsk.Script);
  { A question no one may read, and one after it. }
  WriteText(Dir + '/1.ask', IntToStr(GetProcessID) + #10#10'Lost: ');
  AssertEquals(0, FpChmod(Dir + '/1.ask', 0));
  WriteText(Dir + '/2.ask', IntToStr(GetProcessID) + #10#10'Password: ');
  AssertTrue('the next question is reached', FAsk.Next(Id, Prompt, Kind));
  AssertEquals('2', Id);
  AssertEquals('Password:', Prompt);
  { The folder's order is the file system's: the unreadable one is given
    up by this call or the one before. }
  AssertFalse(FAsk.Next(Id, Prompt, Kind));
  AssertFalse('the unreadable one is gone', FileExists(Dir + '/1.ask'));
  {$ENDIF}
end;

{ A question whose asker has ended (a fetch given up: git ended, not the
  script it ran) is not asked, and the script ends. }
procedure TAskpassTest.TestGoneAsker;
{$IFDEF UNIX}
var
  P: TProcess;
  Dir, Id, Prompt, Kind: string;
  Info: TSearchRec;
  i: integer;
  Left, Asked: boolean;
{$ENDIF}
begin
  {$IFDEF UNIX}
  if not FAsk.Ok then
    Fail('no askpass');
  Dir := ExtractFileDir(FAsk.Script);
  Asked := False;
  { The shell waits on the script, as git does, and is ended once the
    question is out; the script is not. }
  P := Started(['/bin/sh', '-c', '"$0" "Password: " </dev/null >/dev/null 2>&1 & wait', FAsk.Script],
    ['SSH_ASKPASS_PROMPT=']);
  try
    for i := 1 to 100 do
    begin
      if FindFirst(Dir + '/*.ask', faAnyFile, Info) = 0 then
      begin
        FindClose(Info);
        Asked := True;
        Break;
      end;
      Sleep(50);
    end;
    P.Terminate(1);
    P.WaitOnExit;
  finally
    P.Free;
  end;
  { Else what follows passes with nothing asked at all. }
  AssertTrue('the script asked', Asked);
  AssertFalse('not asked', FAsk.Next(Id, Prompt, Kind));
  { The script was given the question up: its FIFO goes as it ends. }
  for i := 1 to 100 do
  begin
    Left := FindFirst(Dir + '/*.answer', faAnyFile, Info) = 0;
    if Left then
      FindClose(Info)
    else
      Break;
    Sleep(50);
  end;
  AssertFalse('the script ended', Left);
  {$ENDIF}
end;

initialization
  RegisterTest(TAskpassTest);
end.
