unit testcmdlog;

{** Tests of gittan.cmdlog: the log of the commands Gittan runs, and
  that gittan.git's RunTool writes to it. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.cmdlog, gittan.git, testhelpers;

type
  TCmdLogTest = class(TTestCase)
  published
    procedure TestRing;
    procedure TestLine;
    procedure TestHidePassword;
    procedure TestDuration;
    procedure TestCutPassword;
    procedure TestSecret;
    procedure TestCleared;
    procedure TestSecretCommand;
    procedure TestGitByAnotherName;
    procedure TestSecretArgs;
    procedure TestManyEnvSettings;
    procedure TestRunToolLogs;
  end;

implementation

procedure TCmdLogTest.TestRing;
var
  Log: TGittanCmdLog;
  E: TGittanCmdEntries;
  i: integer;
begin
  Log := TGittanCmdLog.Create(3);
  try
    AssertEquals(0, Log.Last);
    AssertEquals(1, Log.First);
    AssertEquals(0, Length(Log.Since(0)));
    for i := 1 to 5 do
      Log.Add('/usr/bin/git', '/repo', ['status', IntToStr(i)], i, True, 0, 'out', '');
    { The last three are kept, under the numbers they got. }
    AssertEquals(5, Log.Last);
    AssertEquals(3, Log.First);
    E := Log.Since(0);
    AssertEquals(3, Length(E));
    AssertEquals(3, E[0].Seq);
    AssertEquals('3', E[0].Args[1]);
    AssertEquals('5', E[2].Args[1]);
    AssertEquals('git', E[0].Tool);
    AssertEquals('/repo', E[0].Dir);
    E := Log.Since(4);
    AssertEquals(1, Length(E));
    AssertEquals(5, E[0].Seq);
    AssertEquals(0, Length(Log.Since(5)));
    AssertEquals(0, Length(Log.Since(9)));
    { What a command wrote is cut, its size kept. }
    Log.Add('gh.exe', '', [], 0, False, -1, StringOfChar('x', CmdLogOutput + 10), 'e');
    E := Log.Since(5);
    AssertEquals('gh', E[0].Tool);
    AssertEquals(CmdLogOutput, Length(E[0].Output));
    AssertEquals(CmdLogOutput + 10, E[0].OutputSize);
    AssertFalse(E[0].Started);
    Log.Clear;
    AssertEquals(0, Length(Log.Since(0)));
    AssertEquals(6, Log.Last);
    Log.Add('git', '', ['a'], 0, True, 0, '', '');
    AssertEquals(7, Log.Since(6)[0].Seq);
  finally
    Log.Free;
  end;
end;

procedure TCmdLogTest.TestLine;
var
  Log: TGittanCmdLog;
  E: TGittanCmdEntry;
begin
  Log := TGittanCmdLog.Create(2);
  try
    Log.Add('/usr/bin/git', '', ['-c', 'core.quotepath=false', '-c', 'a.b=c d', 'commit', '-m',
      'It''s done', '--', 'my file.txt', '*.pp'], 0, True, 0, '', '');
    E := Log.Since(0)[0];
    { The settings of every call go, the command's own stays. }
    AssertEquals('git -c ''a.b=c d'' commit -m ''It''\''''s done'' -- ''my file.txt'' ''*.pp''',
      CmdLogLine(E));
    { In full, with the path of the program that ran. }
    AssertEquals('/usr/bin/git -c core.quotepath=false -c ''a.b=c d'' commit -m ' +
      '''It''\''''s done'' -- ''my file.txt'' ''*.pp''', CmdLogLine(E, True));
    { Only git's own leading settings are left out. }
    Log.Add('/opt/gh', '', ['-c', 'x', 'pr', 'view'], 0, True, 0, '', '');
    AssertEquals('gh -c x pr view', CmdLogLine(Log.Since(1)[0]));
  finally
    Log.Free;
  end;
  AssertEquals('''''', ShellWord(''));
  AssertEquals('HEAD^', ShellWord('HEAD^'));
  AssertEquals('''HEAD~1''', ShellWord('HEAD~1'));
  AssertEquals('räksmörgås', ShellWord('räksmörgås'));
end;

procedure TCmdLogTest.TestHidePassword;
begin
  AssertEquals('https://me:***@host/x.git', HideUrlPassword('https://me:secret@host/x.git'));
  AssertEquals('https://me@host/x.git', HideUrlPassword('https://me@host/x.git'));
  AssertEquals('https://host:8080/a@b', HideUrlPassword('https://host:8080/a@b'));
  AssertEquals('a https://u:***@h b ssh://v:***@i', HideUrlPassword('a https://u:p@h b ssh://v:q@i'));
  AssertEquals('git@github.com:me/x.git', HideUrlPassword('git@github.com:me/x.git'));
  AssertEquals('', HideUrlPassword(''));
  { A token alone in the user part. }
  AssertEquals('https://***@github.com/o/r.git',
    HideUrlPassword('https://ghp_AbC123dEf456@github.com/o/r.git'));
  AssertEquals('https://***@gitlab.com/o/r.git',
    HideUrlPassword('https://glpat-xYz789@gitlab.com/o/r.git'));
  AssertEquals('https://***@host/r.git',
    HideUrlPassword('https://0123456789abcdef0123456789abcdef@host/r.git'));
  { Read decoded: %67 is g. }
  AssertEquals('https://***@host',
    HideUrlPassword('https://%67lpat-abcdefghijklmnopqrst@host'));
  AssertEquals('a https://***@h b https://me@i',
    HideUrlPassword('a https://github_pat_11AB@h b https://me@i'));
  { A token as the name, with a filler as the password. }
  AssertEquals('https://***:***@github.com/o/r.git',
    HideUrlPassword('https://ghp_AbC123dEf456:x-oauth-basic@github.com/o/r.git'));
  AssertEquals('a https://***:***@h b https://me:***@i',
    HideUrlPassword('a https://glpat-xYz789:x@h b https://me:pw@i'));
  { The header of http.extraheader, to the end of its line. }
  AssertEquals('http.extraheader=Authorization: ***',
    HideAuthHeader('http.extraheader=Authorization: Basic QWxhZGRpbg=='));
  AssertEquals('a AUTHORIZATION: ***'#10'b authorization: ***'#10'c',
    HideAuthHeader('a AUTHORIZATION: Bearer x'#10'b authorization:y'#10'c'));
  AssertEquals('no header', HideAuthHeader('no header'));
end;

{ A stream cut inside an address keeps no start of its password. }
procedure TCmdLogTest.TestCutPassword;
const
  Url = 'https://me:secretsecret@host/x.git';
var
  Log: TGittanCmdLog;
  E: TGittanCmdEntries;
  Lead: string;
  Cut: integer;
begin
  AssertEquals('to https://me:***', HideUrlPassword('to https://me:sec', True));
  AssertEquals('to https://me:sec', HideUrlPassword('to https://me:sec', False));
  AssertEquals('https://u:***@h and https://host:***',
    HideUrlPassword('https://u:p@h and https://host:80', True));
  AssertEquals('https://host/pa', HideUrlPassword('https://host/pa', True));
  AssertEquals('https://me', HideUrlPassword('https://me', True));
  AssertEquals('to https://***', HideUrlPassword('to https://ghp_AbC1', True));
  Log := TGittanCmdLog.Create(2);
  try
    { The limit at every place in the address. }
    for Cut := 1 to Length(Url) do
    begin
      Lead := StringOfChar('x', CmdLogOutput - Cut - 1) + ' ';
      Log.Clear;
      Log.Add('git', '', [], 0, True, 0, Lead + Url + ' more', Lead + Url);
      E := Log.Since(0);
      AssertEquals('cut at ' + IntToStr(Cut), 0, Pos('sec', E[0].Output));
      AssertEquals('cut at ' + IntToStr(Cut), 0, Pos('sec', E[0].Error));
      AssertEquals(Length(Lead + Url + ' more'), E[0].OutputSize);
    end;
    { A token with no prefix to tell it by, cut one character short:
      known for a token by the whole of it. }
    Lead := StringOfChar('x', CmdLogOutput - 8 - 31);
    Log.Clear;
    Log.Add('git', '', [], 0, True, 0, Lead + 'https://' + StringOfChar('k', 32) + '@host/r',
      Lead + 'https://' + StringOfChar('k', 32) + '@host/r');
    E := Log.Since(0);
    AssertEquals(0, Pos('kkk', E[0].Output));
    AssertEquals(0, Pos('kkk', E[0].Error));
  finally
    Log.Free;
  end;
end;

{ What a tool wrote under CmdLogSecret is not kept, its sizes are. }
procedure TCmdLogTest.TestSecret;
var
  Log: TGittanCmdLog;
  E: TGittanCmdEntries;
begin
  Log := TGittanCmdLog.Create(4);
  try
    CmdLogSecret(True);
    try
      CmdLogSecret(True);
      CmdLogSecret(False);
      { A command IsSecretCommand does not know, so CmdLogSecret alone
        keeps its output out. }
      Log.Add('xcrun', '', ['env', '-0'], 0, True, 0, 'HOME=/x', 'warning');
    finally
      CmdLogSecret(False);
    end;
    Log.Add('gh', '', ['pr', 'list'], 0, True, 0, 'list', '');
    E := Log.Since(0);
    AssertEquals('', E[0].Output);
    AssertEquals('', E[0].Error);
    AssertEquals(7, E[0].OutputSize);
    AssertEquals('-0', E[0].Args[1]);
    AssertEquals('list', E[1].Output);
  finally
    Log.Free;
  end;
end;

{ A command that prints a token is kept without its output whoever ran
  it, with no CmdLogSecret held (an extension's ExecRun). }
procedure TCmdLogTest.TestSecretCommand;
var
  Log: TGittanCmdLog;
  E: TGittanCmdEntries;
begin
  AssertTrue(IsSecretCommand('/opt/homebrew/bin/gh', ['auth', 'token']));
  AssertTrue(IsSecretCommand('gh', ['auth', 'token', '--hostname', 'github.com']));
  AssertTrue(IsSecretCommand('gh', ['auth', 'status', '--show-token']));
  AssertTrue(IsSecretCommand('C:\Tools\glab.exe', ['auth', 'token']));
  AssertTrue(IsSecretCommand('gcloud', ['auth', 'print-access-token']));
  AssertTrue(IsSecretCommand('/usr/bin/git', ['credential', 'fill']));
  AssertTrue(IsSecretCommand('git', ['-c', 'core.quotepath=false', '-C', '/r', 'credential-osxkeychain', 'get']));
  AssertTrue(IsSecretCommand('git-credential-manager', ['get']));
  AssertTrue(IsSecretCommand('/usr/bin/security', ['find-generic-password', '-s', 'x', '-w']));
  AssertTrue(IsSecretCommand('/usr/bin/env', []));
  AssertFalse(IsSecretCommand('gh', ['pr', 'list']));
  AssertFalse(IsSecretCommand('gh', ['auth', 'status']));
  AssertFalse(IsSecretCommand('git', ['-c', 'credential.helper=x', 'log']));
  AssertTrue(IsSecretCommand('git', ['--config-env', 'credential.helper=H', 'credential', 'fill']));
  AssertTrue(IsSecretCommand('git', ['--attr-source', 'HEAD', 'credential', 'fill']));
  AssertTrue(IsSecretCommand('git', ['--shallow-file', '/tmp/s', 'credential', 'fill']));
  AssertTrue(IsSecretCommand('git', ['--super-prefix', 'sub/', 'credential', 'fill']));
  AssertFalse(IsSecretCommand('git', ['--shallow-file', '/tmp/s', 'log']));
  AssertFalse(IsSecretCommand('git', ['--config-env=a.b=H', 'log']));
  AssertFalse(IsSecretCommand('git', ['--config-env', 'credential.x=H', 'log']));
  AssertFalse(IsSecretCommand('git', ['log', 'credential']));
  AssertFalse(IsSecretCommand('/usr/bin/security', ['find-generic-password', '-s', 'x']));
  AssertTrue(IsSecretCommand('/usr/bin/security', ['find-generic-password', '-s', 'x', '-g']));
  AssertTrue(IsSecretCommand('/usr/bin/security', ['find-internet-password', '-gs', 'host']));
  AssertTrue(IsSecretCommand('/usr/bin/security', ['-q', 'find-internet-password', '-a', 'me', '-wl', 'L']));
  AssertTrue(IsSecretCommand('/usr/bin/security', ['dump-keychain', '-d']));
  AssertFalse(IsSecretCommand('/usr/bin/security', ['dump-keychain']));
  AssertFalse(IsSecretCommand('/usr/bin/security', ['find-certificate', '-a', '-g']));
  AssertFalse(IsSecretCommand('/usr/bin/security', ['find-internet-password', '-s', 'gw']));
  Log := TGittanCmdLog.Create(4);
  try
    Log.Add('/usr/local/bin/gh', '', ['auth', 'token'], 0, True, 0, 'gho_token', 'warning');
    Log.Add('git', '', ['credential', 'fill'], 0, True, 0, 'password=hunter2', '');
    Log.Add('gh', '', ['pr', 'list'], 0, True, 0, 'list', '');
    E := Log.Since(0);
    AssertEquals('', E[0].Output);
    AssertEquals('', E[0].Error);
    AssertEquals(9, E[0].OutputSize);
    AssertEquals(7, E[0].ErrorSize);
    AssertEquals('', E[1].Output);
    AssertEquals(16, E[1].OutputSize);
    AssertEquals('list', E[2].Output);
  finally
    Log.Free;
  end;
end;

{ A git whose file has another name is git when it is the one Gittan
  runs (SetCmdLogGitExes, which SetGitExe calls): its credential command
  keeps no output and its line drops the every-call settings. }
procedure TCmdLogTest.TestGitByAnotherName;
var
  Log: TGittanCmdLog;
  E: TGittanCmdEntries;
begin
  AssertFalse('not known yet', IsSecretCommand('/opt/x/mygit',
    ['-c', 'a=b', 'credential', 'fill']));
  SetCmdLogGitExes('/opt/x/mygit', '/opt/x/mygit-run');
  try
    AssertTrue(IsSecretCommand('/opt/x/mygit', ['-c', 'a=b', 'credential', 'fill']));
    AssertTrue('the one started', IsSecretCommand('/opt/x/mygit-run', ['credential', 'fill']));
    AssertFalse(IsSecretCommand('/opt/x/mygit', ['status']));
    AssertFalse('another program', IsSecretCommand('/opt/y/mygit', ['credential', 'fill']));
  finally
    { As SetGitExe left it. }
    SetCmdLogGitExes(GitExe, GitRunExe);
  end;
  AssertFalse('forgotten', IsSecretCommand('/opt/x/mygit', ['credential', 'fill']));
  AssertTrue('the real git still is', IsSecretCommand(GitRunExe, ['credential', 'fill']));
  Log := TGittanCmdLog.Create(2);
  try
    Log.SetGitExes('/opt/x/mygit', '');
    Log.Add('/opt/x/mygit', '', ['-c', 'core.quotepath=false', 'credential', 'fill'], 0,
      True, 0, 'password=hunter2', '');
    E := Log.Since(0);
    AssertEquals('git', E[0].Tool);
    AssertEquals('', E[0].Output);
    AssertEquals('git credential fill', CmdLogLine(E[0]));
    AssertEquals('/opt/x/mygit -c core.quotepath=false credential fill',
      CmdLogLine(E[0], True));
  finally
    Log.Free;
  end;
  { Git when it started is git when it ends, though the path was changed
    in between (RunTool asks IsGitExe at the start). }
  Log := TGittanCmdLog.Create(2);
  try
    Log.SetGitExes('/opt/x/other', '');
    Log.Add('/opt/x/mygit', '', ['credential', 'fill'], True, 0, True, 0,
      'password=hunter2', '');
    E := Log.Since(0);
    AssertEquals('git', E[0].Tool);
    AssertEquals('', E[0].Output);
    AssertEquals(Length('password=hunter2'), E[0].OutputSize);
  finally
    Log.Free;
  end;
end;

{ Where the log was emptied comes with what is new. }
{ A secret given as an argument (an extension's exec of security
  add-generic-password -w) is starred in the entry, which Copy Command
  copies; the caller's own arguments stay as they are. }
procedure TCmdLogTest.TestSecretArgs;
var
  Log: TGittanCmdLog;
  E: TGittanCmdEntries;
  Args: TStringArray;
begin
  Args := TStringArray.Create('add-generic-password', '-a', 'x', '-s', 'y', '-w', 'SECRET');
  Log := TGittanCmdLog.Create(16);
  try
    Log.Add('/usr/bin/security', '', Args, 0, True, 0, '', '');
    Log.Add('/usr/bin/security', '', ['find-generic-password', '-s', 'x', '-w'], 0, True, 0, '', '');
    Log.Add('tool', '', ['--token=abc', '--password', 'pw', '--name', 'n'], 0, True, 0, '', '');
    Log.Add('tool', '', ['-w', 'kept', '--password=', '--token', '--x'], 0, True, 0, '', '');
    Log.Add('/usr/bin/env', '', ['A=b', 'cmd', 'X=y'], 0, True, 0, '', '');
    Log.Add('/usr/bin/env', '', ['-u', 'NAME', 'A=b', 'cmd', 'X=y'], 0, True, 0, '', '');
    Log.Add('/usr/bin/env', '', ['-iuNAME', '--unset', 'N', '-C', 'd=x', '--', 'A=b', 'B=c',
      'cmd', '-u', 'X=y'], 0, True, 0, '', '');
    Log.Add('/usr/bin/env', '', ['-S', 'GH_TOKEN=secret sh -c true'], 0, True, 0, '', '');
    Log.Add('/usr/bin/env', '', ['-iSGH_TOKEN=secret sh', '--split-string=T=s x',
      '--split-string', 'U=v y', '-S', 'cmd arg', 'A=b', 'cmd', '-S', 'X=y'], 0, True, 0, '', '');
    Log.Add('/usr/bin/env', '', ['-S', '-u X TOKEN=secret SOME=1 /usr/bin/true',
      '--split-string', '-i T=s x'], 0, True, 0, '', '');
    E := Log.Since(0);
    AssertEquals('SECRET', Args[6]);
    AssertEquals('***', E[0].Args[6]);
    AssertEquals('y', E[0].Args[4]);
    AssertEquals(0, Pos('SECRET', CmdLogLine(E[0], True)));
    AssertEquals('find-generic-password -s x -w',
      string.Join(' ', E[1].Args));
    AssertEquals('--token=*** --password *** --name n', string.Join(' ', E[2].Args));
    AssertEquals('-w kept --password=*** --token --x', string.Join(' ', E[3].Args));
    { env's settings before the command, not the command's arguments. }
    AssertEquals('A=*** cmd X=y', string.Join(' ', E[4].Args));
    AssertEquals('env ''A=***'' cmd X=y', CmdLogLine(E[4], False));
    { The word -u, --unset and -C take is not the command. }
    AssertEquals('-u NAME A=*** cmd X=y', string.Join(' ', E[5].Args));
    AssertEquals('-iuNAME --unset N -C d=x -- A=*** B=*** cmd -u X=y',
      string.Join(' ', E[6].Args));
    { -S's string sets variables too: starred whole when it has an =,
      given after the option or in its word; the command's -S stays. }
    AssertEquals('-S ***', string.Join(' ', E[7].Args));
    AssertEquals('-iS*** --split-string=*** --split-string *** -S cmd arg A=*** cmd -S X=y',
      string.Join(' ', E[8].Args));
    { A string after -S that starts with a dash is still the string, not
      an option holding it: starred whole. }
    AssertEquals('-S *** --split-string ***', string.Join(' ', E[9].Args));
  finally
    Log.Free;
  end;
end;

{ env's words are told apart in one pass: fifty thousand settings
  before the command take as long as their number, not its square (the
  old scan from the first word for each word took over a billion steps
  here), and the boundary between settings and command stays. }
procedure TCmdLogTest.TestManyEnvSettings;
const
  Count = 50000;
var
  Log: TGittanCmdLog;
  E: TGittanCmdEntries;
  Args: TStringArray;
  i: integer;
begin
  Args := nil;
  SetLength(Args, Count + 2);
  for i := 0 to Count - 1 do
    Args[i] := Format('K%d=x', [i]);
  Args[Count] := '/bin/true';
  Args[Count + 1] := 'A=b';
  Log := TGittanCmdLog.Create(4);
  try
    { No clock: a paused worker would fail it. A pass per word would
      make the suite take minutes here, which is noticed. }
    Log.Add('/usr/bin/env', '', Args, 0, True, 0, '', '');
    E := Log.Since(0);
    AssertEquals('K0=***', E[0].Args[0]);
    AssertEquals(Format('K%d=***', [Count - 1]), E[0].Args[Count - 1]);
    AssertEquals('/bin/true', E[0].Args[Count]);
    AssertEquals('A=b', E[0].Args[Count + 1]);
  finally
    Log.Free;
  end;
end;

procedure TCmdLogTest.TestCleared;
var
  Log: TGittanCmdLog;
  E: TGittanCmdEntries;
  Cleared: QWord;
begin
  Log := TGittanCmdLog.Create(4);
  try
    Log.Add('git', '', ['a'], 0, True, 0, '', '');
    Log.Add('git', '', ['b'], 0, True, 0, '', '');
    E := Log.Since(0, Cleared);
    AssertEquals(2, Length(E));
    AssertEquals(0, Cleared);
    AssertEquals(2, Log.Clear);
    { One added right after is over the number Clear gave. }
    Log.Add('git', '', ['c'], 0, True, 0, '', '');
    E := Log.Since(2, Cleared);
    AssertEquals(1, Length(E));
    AssertEquals('c', E[0].Args[0]);
    AssertEquals(2, Cleared);
    { A reader that was at 1 gets the new one alone, and the mark. }
    E := Log.Since(1, Cleared);
    AssertEquals(1, Length(E));
    AssertEquals(2, Cleared);
  finally
    Log.Free;
  end;
end;

procedure TCmdLogTest.TestDuration;
begin
  AssertEquals('12 ms', CmdLogDuration(12));
  AssertEquals('1.4 s', CmdLogDuration(1450));
  AssertEquals('2 min 5 s', CmdLogDuration(125000));
end;

procedure TCmdLogTest.TestRunToolLogs;
var
  Output, Error, Dir: string;
  Before: QWord;
  E: TGittanCmdEntries;
  i: integer;
  Found: boolean;
begin
  Before := CmdLog.Last;
  AssertTrue(RunGitIn(GetTempDir, ['version'], Output, Error));
  { Other threads may run git too: the entry is among the new ones. }
  E := CmdLog.Since(Before);
  Found := False;
  for i := 0 to High(E) do
    if (CmdLogLine(E[i]) = 'git version') and E[i].Started and (E[i].Status = 0) and
      (Pos('git version', E[i].Output) = 1) then
      Found := True;
  AssertTrue('git version is in the log', Found);
  { The exit code, not Unix's wait status (256 for 1): in a repository
  of its own, where rev-parse --verify --quiet ends with 1 for a ref
  there is not (outside one it would end with 128). }
  Dir := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-cmdlog-' +
    IntToStr(GetProcessID) + PathDelim;
  RemoveTree(Dir);
  ForceDirectories(Dir);
  try
    AssertTrue(RunGitIn(Dir, ['init', '-q'], Output, Error));
    Before := CmdLog.Last;
    RunGitIn(Dir, ['rev-parse', '--verify', '--quiet', 'no-such-ref'], Output, Error);
    E := CmdLog.Since(Before);
    Found := False;
    for i := 0 to High(E) do
      if (Pos('no-such-ref', CmdLogLine(E[i])) > 0) and E[i].Started and
        (ExcludeTrailingPathDelimiter(E[i].Dir) = ExcludeTrailingPathDelimiter(Dir)) then
      begin
        AssertEquals('the exit code is decoded', 1, E[i].Status);
        Found := True;
      end;
    AssertTrue('the command is in the log', Found);
  finally
    RemoveTree(Dir);
  end;
end;

initialization
  RegisterTest(TCmdLogTest);
end.
