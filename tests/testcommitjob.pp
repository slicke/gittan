unit testcommitjob;

{** Tests of gittan.commitjob and gittan.remotejob against a repository made in a temporary
  folder with the real git, and the freeing of a running job, the pull
  request job of gittan.github among them. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.git, gittan.commitjob, gittan.remotejob,
  gittan.forge, gittan.github, testhelpers;

type
  TCommitJobTest = class(TTestCase)
  private
    FDir: string;
    FDone: integer;
    FOutputs: integer;
    procedure JobOutput(Sender: TObject);
    procedure Git(const AArgs: array of string);
    procedure WriteFile(const AName, AContent: string);
    procedure JobDone(Sender: TObject);
    procedure RunJob(AJob: TThread);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestCommits;
    procedure TestFails;
    procedure TestStopped;
    procedure TestOnHead;
    procedure TestFreeRunning;
    procedure TestRemoteJob;
    procedure TestAbortFetch;
    procedure TestStopPush;
    procedure TestRemoteJobProgress;
    procedure TestPullJobChecksCheckout;
    procedure TestSubmoduleJobKeepsPlan;
    procedure TestTerminalText;
    procedure TestTransferProgress;
  end;

implementation

uses
  {$ifdef unix}BaseUnix,{$endif} Process;

procedure TCommitJobTest.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-commitjob-' +
    IntToStr(GetProcessID) + '-' + IntToStr(Random(MaxInt));
  ForceDirectories(FDir);
  FDone := 0;
  Git(['init', '-q']);
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
end;

procedure TCommitJobTest.TearDown;
begin
  RemoveTree(FDir);
end;

procedure TCommitJobTest.Git(const AArgs: array of string);
var
  Output: string;
  Code: integer;
begin
  if RunCommandIndir(FDir, 'git', AArgs, Output, Code, [poStderrToOutPut]) <> 0 then
    Fail('git could not be run');
  if Code <> 0 then
    Fail('git ' + AArgs[0] + ' failed: ' + Trim(Output));
end;

procedure TCommitJobTest.WriteFile(const AName, AContent: string);
var
  Lines: TStringList;
begin
  Lines := TStringList.Create;
  try
    Lines.Text := AContent;
    Lines.SaveToFile(IncludeTrailingPathDelimiter(FDir) + AName);
  finally
    Lines.Free;
  end;
end;

{ Waits up to five seconds for AFileName to appear. }
procedure WaitForFile(const AFileName: string);
var
  i: integer;
begin
  for i := 1 to 500 do
  begin
    if FileExists(AFileName) then
      Exit;
    Sleep(10);
  end;
end;

procedure TCommitJobTest.JobDone(Sender: TObject);
begin
  Inc(FDone);
end;

{ Runs the job to its end and lets its queued notification through, as
  the application's message loop would. }
procedure TCommitJobTest.RunJob(AJob: TThread);
begin
  AJob.Start;
  AJob.WaitFor;
  CheckSynchronize(0);
end;

procedure TCommitJobTest.TestCommits;
var
  Paths: TStringList;
  Job: TGittanCommitJob;
begin
  WriteFile('a.txt', 'a');
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    Job := TGittanCommitJob.Create(FDir, 'first', Paths, False);
  finally
    Paths.Free;
  end;
  try
    Job.OnDone := @JobDone;
    RunJob(Job);
    AssertEquals(1, FDone);
    AssertTrue(Job.Error, Job.Ok);
    AssertEquals(40, Length(Job.Id));
    AssertEquals('', Job.Error);
  finally
    Job.Free;
  end;
end;

procedure TCommitJobTest.TestFails;
var
  Paths: TStringList;
  Job: TGittanCommitJob;
begin
  Paths := TStringList.Create;
  try
    Job := TGittanCommitJob.Create(FDir, 'nothing', Paths, False);
  finally
    Paths.Free;
  end;
  try
    Job.OnDone := @JobDone;
    RunJob(Job);
    AssertEquals(1, FDone);
    AssertFalse(Job.Ok);
    AssertEquals('', Job.Id);
    AssertTrue(Job.Error <> '');
  finally
    Job.Free;
  end;
end;

{ A stopped job still commits, but says nothing. }
procedure TCommitJobTest.TestStopped;
var
  Paths: TStringList;
  Job: TGittanCommitJob;
begin
  WriteFile('a.txt', 'a');
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    Job := TGittanCommitJob.Create(FDir, 'first', Paths, False);
  finally
    Paths.Free;
  end;
  try
    Job.OnDone := @JobDone;
    Job.Start;
    Job.Stop(True);
    CheckSynchronize(0);
    AssertEquals(0, FDone);
    AssertTrue(Job.Error, Job.Ok);
  finally
    Job.Free;
  end;
end;

{ A job given the commit HEAD was agreed to be at (OnHead) commits
  there, #0 standing for a branch without commits, and nowhere else:
  a detached HEAD moved to another commit with the same files, which
  OnBranch cannot tell apart, is refused. }
procedure TCommitJobTest.TestOnHead;
var
  Paths: TStringList;
  Job: TGittanCommitJob;
  First, Second: string;

  function Commit(const AFile, AHead: string; ADetached: boolean): TGittanCommitJob;
  begin
    WriteFile(AFile, AFile);
    Paths.Clear;
    Paths.Add(AFile);
    Result := TGittanCommitJob.Create(FDir, AFile, Paths, False);
    if ADetached then
      Result.OnBranch := #0;
    Result.OnHead := AHead;
    RunJob(Result);
  end;

begin
  Paths := TStringList.Create;
  try
    { Unborn: #0 is HEAD, and a commit id is not. }
    Job := Commit('a.txt', StringOfChar('0', 40), False);
    try
      AssertFalse('an unborn HEAD is not a commit', Job.Ok);
    finally
      Job.Free;
    end;
    { A HEAD git cannot read, here one on a tag of a blob, is not taken
      for an unborn branch. }
    WriteFile('blob.txt', 'blob');
    Git(['add', 'blob.txt']);
    Git(['tag', 'blob', ':blob.txt']);
    Git(['rm', '-q', '--cached', 'blob.txt']);
    DeleteFile(IncludeTrailingPathDelimiter(FDir) + 'blob.txt');
    Git(['symbolic-ref', 'HEAD', 'refs/tags/blob']);
    Job := Commit('a.txt', #0, False);
    try
      AssertFalse('an unreadable HEAD is not unborn', Job.Ok);
      AssertTrue(Job.Error, Pos('could not tell', Job.Error) > 0);
    finally
      Job.Free;
    end;
    Git(['symbolic-ref', 'HEAD', 'refs/heads/unborn']);
    Job := Commit('a.txt', #0, False);
    try
      AssertTrue(Job.Error, Job.Ok);
      First := Job.Id;
    finally
      Job.Free;
    end;
    Git(['commit', '-q', '--allow-empty', '-m', 'second']);
    Git(['checkout', '-q', '--detach', 'HEAD']);
    Job := Commit('b.txt', First, True);
    try
      AssertFalse('HEAD moved from outside', Job.Ok);
      AssertEquals('', Job.Id);
      AssertTrue(Pos('HEAD has moved', Job.Error) > 0);
    finally
      Job.Free;
    end;
    Git(['checkout', '-q', '--detach', First]);
    Job := Commit('b.txt', First, True);
    try
      AssertTrue(Job.Error, Job.Ok);
      Second := Job.Id;
    finally
      Job.Free;
    end;
    { Its own commit moved HEAD: the next goes on from there. }
    Job := Commit('c.txt', Second, True);
    try
      AssertTrue(Job.Error, Job.Ok);
      Second := Job.Id;
    finally
      Job.Free;
    end;
    { Written, but HEAD unreadable after it (a post-commit hook moves
      it to a branch without commits): made but unchecked, which is no
      commit to go on from, nor a refusal (Id set, to the commit git
      said it wrote, which is on no branch now). }
    {$ifdef unix}
    ForceDirectories(IncludeTrailingPathDelimiter(FDir) + '.git' + PathDelim + 'hooks');
    WriteFile('.git/hooks/post-commit', '#!/bin/sh' + LineEnding +
      'git symbolic-ref HEAD refs/heads/nowhere');
    FpChmod(IncludeTrailingPathDelimiter(FDir) + '.git/hooks/post-commit', &755);
    Job := Commit('d.txt', Second, True);
    try
      AssertFalse('written but unchecked', Job.Ok);
      AssertTrue('the commit written: ' + Job.Id, (Job.Id <> '?') and (Job.Id <> Second) and
        (Length(Job.Id) >= 40));
      { On the one before it: each the other's ancestor, or git fails. }
      Git(['merge-base', '--is-ancestor', Job.Id + '^', Second]);
      Git(['merge-base', '--is-ancestor', Second, Job.Id + '^']);
      AssertTrue(Job.Error, Pos('could not be checked', Job.Error) > 0);
    finally
      Job.Free;
    end;
    DeleteFile(IncludeTrailingPathDelimiter(FDir) + '.git/hooks/post-commit');
    {$endif}
  finally
    Paths.Free;
  end;
end;

{ A push to a bare repository beside the test's, then one with no
  remote left, which fails with git's reason. }
{ A job freed while it runs waits for its thread before it frees what
  the thread works with, and says nothing. Each job is freed once the git
  it runs has started (a job freed before its thread starts never runs):
  the commit job's in a pre-commit hook, the pull request job's in the
  "pr" alias of the git that stands in for gh, both of which mark that
  they started and then take a while. }
procedure TCommitJobTest.TestFreeRunning;
const
  Slow = 'touch started; sleep 0.3';
var
  Paths: TStringList;
  Job: TGittanCommitJob;
  Pulls: TGittanPullRequestJob;
  Forge: TGittanForge;
  Started: string;
begin
  Started := IncludeTrailingPathDelimiter(FDir) + 'started';
  ForceDirectories(IncludeTrailingPathDelimiter(FDir) + '.git' + PathDelim + 'hooks');
  WriteFile('.git/hooks/pre-commit', '#!/bin/sh' + LineEnding + Slow);
  {$ifdef unix}
  FpChmod(IncludeTrailingPathDelimiter(FDir) + '.git/hooks/pre-commit', &755);
  {$endif}
  WriteFile('a.txt', 'a');
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    Job := TGittanCommitJob.Create(FDir, 'first', Paths, False);
  finally
    Paths.Free;
  end;
  Job.OnDone := @JobDone;
  Job.Start;
  WaitForFile(Started);
  Job.Free;
  CheckSynchronize(0);
  AssertEquals('the commit job', 0, FDone);
  Git(['rev-parse', '--verify', '-q', 'HEAD']);

  DeleteFile(Started);
  Git(['config', 'alias.pr', '!' + Slow + '; true']);
  { The job takes what it needs from the forge, so it outlives it. }
  Forge := TGittanGitHubForge.Create(GitExe);
  Pulls := Forge.PullJob(FDir, 'main', '');
  Forge.Free;
  Pulls.OnDone := @JobDone;
  Pulls.Start;
  WaitForFile(Started);
  Pulls.Free;
  CheckSynchronize(0);
  AssertEquals('the pull request job', 0, FDone);
end;

procedure TCommitJobTest.JobOutput(Sender: TObject);
begin
  Inc(FOutputs);
  AssertTrue('progress so far', TGittanRemoteJob(Sender).Progress <> '');
end;

{ A push reports its progress as it goes (--progress, so git counts its
  objects without a terminal), in the main thread, and the output of a
  pre-push hook is in it. }
procedure TCommitJobTest.TestRemoteJobProgress;
var
  Remote, Text: string;
  Job: TGittanRemoteJob;
  Code: integer;
begin
  WriteFile('a.txt', 'a');
  Git(['add', '-A']);
  Git(['commit', '-q', '-m', 'first']);
  Remote := ExcludeTrailingPathDelimiter(FDir) + '-remote';
  Git(['init', '-q', '--bare', Remote]);
  try
    Git(['remote', 'add', 'origin', Remote]);
    WriteFile('.git/hooks/pre-push', '#!/bin/sh'#10'echo "hook at work"'#10);
    {$ifdef UNIX}
    RunCommandIndir(FDir, 'chmod', ['+x', '.git/hooks/pre-push'], Text, Code, []);
    {$endif}
    Job := TGittanRemoteJob.Create(FDir, rkPush);
    try
      Job.OnDone := @JobDone;
      Job.OnOutput := @JobOutput;
      RunJob(Job);
      AssertEquals(1, FDone);
      AssertTrue(Job.Error, Job.Ok);
      AssertTrue('told of output', FOutputs > 0);
      AssertTrue(Job.Progress, Pos('hook at work', Job.Progress) > 0);
      AssertTrue(Job.Progress, PushTransferStarted(Job.Progress));
      AssertTrue(Job.Progress, Pos(#13, Job.Progress) = 0);
    finally
      Job.Free;
    end;
  except
    RemoveTree(Remote);
    raise;
  end;
  RemoveTree(Remote);
end;

{ A pull asked for on one branch pulls nothing once another is checked
  out: its Checkout is what it was of. }
procedure TCommitJobTest.TestPullJobChecksCheckout;
var
  Job: TGittanRemoteJob;
  Branch: string;
begin
  WriteFile('a.txt', 'a');
  Git(['add', '-A']);
  Git(['commit', '-q', '-m', 'first']);
  Branch := 'start';
  Git(['switch', '-q', '-c', Branch]);
  Git(['switch', '-q', '-c', 'other']);
  Job := TGittanRemoteJob.Create(FDir, rkPull);
  try
    Job.OnDone := @JobDone;
    Job.Checkout := Branch;
    RunJob(Job);
    AssertFalse('not pulled', Job.Ok);
    AssertTrue(Job.Error, Pos('another branch is checked out', Job.Error) > 0);
    AssertEquals('what it was of', Branch, Job.Checkout);
  finally
    Job.Free;
  end;
end;

{ An update of submodules in a repository that does not open leaves all
  a pull left to do, by either of the two it is given. }
procedure TCommitJobTest.TestSubmoduleJobKeepsPlan;
var
  Job: TGittanRemoteJob;
  Again: boolean;
begin
  for Again in boolean do
  begin
    Job := TGittanRemoteJob.Create(FDir + PathDelim + 'gone', rkSubmoduleUpdate);
    try
      Job.OnDone := @JobDone;
      if Again then
        Job.Pending := 'left'
      else
        Job.Planned := 'left';
      RunJob(Job);
      AssertFalse('not updated', Job.Ok);
      AssertEquals('all of it left', 'left', Job.SubmodulePending);
    finally
      Job.Free;
    end;
  end;
end;

{ A carriage return starts the line over, also across chunks; one before
  a newline is that newline; the transfer marks are known at a line's
  start only. }
procedure TCommitJobTest.TestTerminalText;
var
  Text: string;
  Return: boolean;
begin
  Text := '';
  Return := False;
  AppendTerminalText(Text, Return, 'hook'#10'Writing objects:  33%'#13'Writing objects:  66%');
  AssertEquals('hook'#10'Writing objects:  66%', Text);
  AppendTerminalText(Text, Return, #13);
  AssertTrue(Return);
  AppendTerminalText(Text, Return, 'Writing objects: 100%, done.'#13#10'To origin'#10);
  AssertFalse(Return);
  AssertEquals('hook'#10'Writing objects: 100%, done.'#10'To origin'#10, Text);

  AssertFalse(PushTransferStarted('running tests'));
  AssertFalse(PushTransferStarted('note: Writing objects: is a git phrase'));
  AssertTrue(PushTransferStarted('hook'#10'Enumerating objects: 3, done.'));
  AssertTrue(PushTransferStarted('Everything up-to-date'));
  AssertTrue(PushTransferStarted('x'#10'remote: Resolving deltas'));
  AssertTrue('a deletion', PushTransferStarted('To /git/o.git'#10' - [deleted]         bar'));
  AssertTrue('a deletion of a ref the remote lacks',
    PushTransferStarted('error: unable to delete ''nope'': remote ref does not exist'));
  AssertFalse('the hook said no', PushTransferStarted('hook says no'#10 +
    'error: failed to push some refs to ''/git/o.git'''));
end;

{ The furthest step with a percentage counts, at a line's start only;
  a count without one, or a line cut short, says nothing. }
procedure TCommitJobTest.TestTransferProgress;
begin
  AssertEquals('nothing yet', -1, TransferProgress(''), 0.001);
  AssertEquals('a count', -1, TransferProgress('Enumerating objects: 5, done.'#10 +
    'Counting objects: 5, done.'), 0.001);
  AssertEquals('cut short', -1, TransferProgress('Writing obj'), 0.001);
  AssertEquals('no sign yet', -1, TransferProgress('Writing objects:  50'), 0.001);
  AssertEquals('a hook', -1, TransferProgress('lint: Writing objects:  50% (1/2)'), 0.001);
  AssertEquals('no percentage', -1, TransferProgress('Writing objects: 999%'), 0.001);
  AssertEquals('counted', 0.05, TransferProgress('Counting objects: 100% (5/5), done.'), 0.001);
  AssertEquals('half written', 0.525, TransferProgress(
    'Counting objects: 100% (5/5), done.'#10'Compressing objects: 100% (3/3), done.'#10 +
    'Writing objects:  50% (2/4), 1.20 MiB | 600.00 KiB/s'), 0.001);
  AssertEquals('pushed', 1, TransferProgress('Writing objects: 100% (4/4), done.'#10 +
    'remote: Resolving deltas: 100% (2/2), done.        '#10'To origin'#10), 0.001);
  AssertEquals('half received', 0.475, TransferProgress(
    'remote: Counting objects: 100% (5/5), done.'#10'Receiving objects:  50% (2/4)'), 0.001);
  AssertEquals('cloned', 1, TransferProgress('Resolving deltas: 100% (2/2), done.'#10 +
    'Updating files: 100% (9/9), done.'), 0.001);
  { A second remote starts over: the first one's end still counts. }
  AssertEquals('the furthest', 0.9, TransferProgress('Resolving deltas: 100% (2/2), done.'#10 +
    'Receiving objects:  10% (1/10)'), 0.001);
end;

procedure TCommitJobTest.TestRemoteJob;
var
  Remote: string;
  Job: TGittanRemoteJob;
begin
  WriteFile('a.txt', 'a');
  Git(['add', '-A']);
  Git(['commit', '-q', '-m', 'first']);
  Remote := ExcludeTrailingPathDelimiter(FDir) + '-remote';
  Git(['init', '-q', '--bare', Remote]);
  try
    Git(['remote', 'add', 'origin', Remote]);
    Job := TGittanRemoteJob.Create(FDir, rkPush);
    try
      Job.OnDone := @JobDone;
      RunJob(Job);
      AssertEquals(1, FDone);
      AssertTrue(Job.Error, Job.Ok);
      AssertFalse(Job.Rejected);
    finally
      Job.Free;
    end;
    { Removing the remote drops the branch's upstream too. }
    Git(['remote', 'remove', 'origin']);
    Job := TGittanRemoteJob.Create(FDir, rkPush);
    try
      Job.OnDone := @JobDone;
      RunJob(Job);
      AssertEquals(2, FDone);
      AssertFalse(Job.Ok);
      AssertTrue(Job.Error <> '');
    finally
      Job.Free;
    end;
  except
    RemoveTree(Remote);
    raise;
  end;
  RemoveTree(Remote);
end;

{ A fetch given up ends its git at once: the remote's ssh, which stands
  in for a server that does not answer, marks that it started and then
  takes its time; the job's thread is done long before it would end.
  A push is not Abortable. }
procedure TCommitJobTest.TestAbortFetch;
var
  Job: TGittanRemoteJob;
  Started: string;
  T: QWord;
begin
  {$ifdef unix}
  Started := IncludeTrailingPathDelimiter(FDir) + 'started';
  Git(['config', 'core.sshCommand', 'touch ''' + Started + '''; sleep 5; false']);
  Git(['remote', 'add', 'origin', 'ssh://example.invalid/repo.git']);
  Job := TGittanRemoteJob.Create(FDir, rkFetch);
  try
    AssertTrue(Job.Abortable);
    Job.OnDone := @JobDone;
    Job.Start;
    WaitForFile(Started);
    AssertTrue('ssh started', FileExists(Started));
    T := GetTickCount64;
    Job.Abort;
    Job.WaitFor;
    AssertTrue('ended at once', GetTickCount64 - T < 2500);
    CheckSynchronize(0);
    AssertEquals('nothing told after Abort', 0, FDone);
    AssertFalse(Job.Ok);
  finally
    Job.Free;
  end;
  {$endif}
  Job := TGittanRemoteJob.Create(FDir, rkPush);
  try
    AssertFalse(Job.Abortable);
    AssertTrue(Job.Stoppable);
  finally
    Job.Free;
  end;
  {$IFNDEF UNIX}
  Ignore('not on Windows');
  {$ENDIF}
end;

{ A push stopped ends its git at once, is told as any other and gives no
  reason; a pull is not Stoppable. }
procedure TCommitJobTest.TestStopPush;
var
  Job: TGittanRemoteJob;
  Started: string;
  T: QWord;
begin
  {$ifdef unix}
  WriteFile('a.txt', 'a');
  Git(['add', '-A']);
  Git(['commit', '-q', '-m', 'first']);
  Started := IncludeTrailingPathDelimiter(FDir) + 'started';
  Git(['config', 'core.sshCommand', 'touch ''' + Started + '''; sleep 5; false']);
  Git(['remote', 'add', 'origin', 'ssh://example.invalid/repo.git']);
  Job := TGittanRemoteJob.Create(FDir, rkPush);
  try
    Job.OnDone := @JobDone;
    Job.Start;
    WaitForFile(Started);
    AssertTrue('ssh started', FileExists(Started));
    AssertFalse(Job.Stopped);
    Sleep(20);
    AssertTrue('silent', Job.SilentMs > 0);
    T := GetTickCount64;
    Job.StopPush;
    Job.WaitFor;
    AssertTrue('ended at once', GetTickCount64 - T < 2500);
    CheckSynchronize(0);
    AssertEquals('told', 1, FDone);
    AssertTrue(Job.Stopped);
    AssertFalse(Job.Ok);
    AssertEquals('no reason', '', Job.Error);
  finally
    Job.Free;
  end;
  {$endif}
  Job := TGittanRemoteJob.Create(FDir, rkPull);
  try
    AssertFalse(Job.Stoppable);
    Job.StopPush;
    AssertFalse(Job.Stopped);
  finally
    Job.Free;
  end;
  {$IFNDEF UNIX}
  Ignore('not on Windows');
  {$ENDIF}
end;

initialization
  Randomize;
  RegisterTest(TCommitJobTest);
end.
