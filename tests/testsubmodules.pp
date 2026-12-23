unit testsubmodules;

{** Tests of gittan.submodules: reading .gitmodules, the index and
  ls-remote, relative URLs, and CheckSubmodule against a repository with
  a submodule whose remote is a folder made for the test; and of
  TGittanRepo's submodule update, sync and add. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.git, gittan.submodules, testhelpers;

type
  TSubmodulesTest = class(TTestCase)
  private
    FDir: string;
    function Git(const ADir: string; const AArgs: array of string): string;
    procedure CommitFile(const ADir, AName, AMessage: string);
    procedure PutHook(const ADir, AScript: string);
    procedure PutCheckoutHook(const AClone, AName, AScript: string);
    {$IFDEF UNIX}
    function PutTurnOff(const AClone: string): string;
    {$ENDIF}
  protected
    procedure SetUp; override;
    procedure TearDown; override;
    function NewUp(const AName: string): string;
    function HeadOf(const ADir: string): string;
    procedure MakeClone(const AUp: string; out ASuper, AClone: string);
  published
    procedure TestParseConfig;
    procedure TestIndexEntries;
    procedure TestRemoteRef;
    procedure TestLsRemote;
    procedure TestResolveUrl;
    procedure TestParseLog;
    procedure TestNoSubmodules;
    procedure TestCheck;
    procedure TestCheckNotInitialized;
    procedure TestParseGitlink;
    procedure TestCompare;
    procedure TestParseMoved;
    procedure TestSplitMoved;
    procedure TestMergePending;
    procedure TestSubmoduleFolder;
    procedure TestUpdateSyncAdd;
    procedure TestPullUpdatesSubmodules;
    procedure TestPullKeepsNestedWork;
    procedure TestResumeKeepsNestedWork;
    procedure TestPullAddsFirstNested;
    procedure TestNestedMoved;
    procedure TestNestedMovedMergeOrUnlisted;
    procedure TestStatusLineBreak;
    procedure TestLiteralPaths;
    procedure TestUpdateNone;
    procedure TestResumeStale;
    procedure TestPullUnreadable;
    procedure TestNestedMovedBack;
    procedure TestNestedLeftOnDisk;
    procedure TestPullLeavesRecurse;
    procedure TestPullLeavesNewCommit;
    procedure TestPullKeepsTarget;
    procedure TestPullRecurseOldGit;
    procedure TestPullHookFails;
    procedure TestPullAddedBreaksOff;
    procedure TestPullAddedHookStages;
    procedure TestPullAddedInactive;
    procedure TestPullLineBreakPaths;
    procedure TestResumeBoundToCommit;
    procedure TestPullAddedOtherCase;
    procedure TestPullAddedTakenMeanwhile;
    procedure TestNestedStaged;
    procedure TestNestedStagedRemoved;
    procedure TestPullAddedActivePattern;
    procedure TestPullMovedMeanwhile;
    procedure TestPullAddedInitMeanwhile;
    procedure TestPullAddedNestedInactive;
    procedure TestPullAddedCheckedOutWhileFetched;
    procedure TestPullAddedRemapped;
    procedure TestPullAddedBound;
    procedure TestPullAddedBoundToAnother;
    procedure TestPullAddedSetUpLast;
    procedure TestPullAddedUrlSetMeanwhile;
    procedure TestPullAddedUrlIncludedMeanwhile;
    procedure TestPutBackInIndex;
    procedure TestRemoteUrlSetMeanwhile;
    procedure TestHeadUnreadKeepsPlan;
    procedure TestPullChecksCheckoutLast;
    procedure TestPullSwitchedAfter;
    procedure TestPullRenamed;
    procedure TestPullRenamedMoved;
    procedure TestPullRenamedElsewhere;
    procedure TestAddedHookLosesHead;
    procedure TestAddedHookMovesHead;
    procedure TestTurnedOffAsUpdateRuns;
    procedure TestUpdateRestaged;
    procedure TestAddedNestedUnread;
    procedure TestHookAndSetUpFail;
    procedure TestCheckedOutWithoutUrl;
    procedure TestAddedHookKeptBesideNested;
    procedure TestTurnedOffWhileFetched;
    procedure TestAddedTurnedOffWhileFetched;
    procedure TestFailedHookKeptAfterUpdate;
    procedure TestPullAddedUpdateNoneEdited;
    procedure TestPullAddedRelativeUrl;
    procedure TestRecordedWhileFetched;
    procedure TestPullModulesFileDeleted;
    procedure TestPullHookStagesAnother;
    procedure TestPullAddedFailsLeavesNoUrl;
    procedure TestPullAddedElsewhere;
    procedure TestPullAddedElsewhereUserSets;
    procedure TestPullHookStagesUnmapped;
    procedure TestNestedMovedInConflict;
    procedure TestPendingAfterUpdate;
    procedure TestSkippedUnread;
    procedure TestFetchBySubmodulesSsh;
    procedure TestHeadUnread;
    procedure TestPullStashClashKeepsPlan;
    procedure TestNestedTargetUpdate;
  end;

implementation

uses
  {$IFDEF UNIX}BaseUnix,{$ENDIF} Process, testgit;

{ git refuses a local folder as a submodule's remote unless told
  otherwise, and the update and add of TGittanRepo run git themselves:
  every git the tests start is told through the environment. }
procedure AllowFileTransport;
var
  Count, i: integer;
begin
  Count := StrToIntDef(EnvironmentVariable('GIT_CONFIG_COUNT'), 0);
  for i := 0 to Count - 1 do
    if EnvironmentVariable('GIT_CONFIG_KEY_' + IntToStr(i)) = 'protocol.file.allow' then
      Exit;
  SetTestVariable('GIT_CONFIG_KEY_' + IntToStr(Count), 'protocol.file.allow');
  SetTestVariable('GIT_CONFIG_VALUE_' + IntToStr(Count), 'always');
  SetTestVariable('GIT_CONFIG_COUNT', IntToStr(Count + 1));
end;

procedure TSubmodulesTest.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-submodules-' +
    IntToStr(GetProcessID) + '-' + IntToStr(Random(MaxInt));
  ForceDirectories(FDir);
end;

procedure TSubmodulesTest.TearDown;
begin
  RemoveTree(FDir);
end;

{ Runs git in ADir with a fixed identity, local folders allowed as
  submodule remotes, and fails the test when it fails. }
function TSubmodulesTest.Git(const ADir: string; const AArgs: array of string): string;
var
  Args: array of string;
  Code, i: integer;
begin
  SetLength(Args, Length(AArgs) + 6);
  Args[0] := '-c';
  Args[1] := 'user.name=Gittan Test';
  Args[2] := '-c';
  Args[3] := 'user.email=test@example.invalid';
  Args[4] := '-c';
  Args[5] := 'protocol.file.allow=always';
  for i := 0 to High(AArgs) do
    Args[i + 6] := ProcessArg(AArgs[i]);
  if RunCommandIndir(ADir, 'git', Args, Result, Code, [poStderrToOutPut]) <> 0 then
    Fail('git could not be run');
  if Code <> 0 then
    Fail('git ' + AArgs[0] + ' failed: ' + Trim(Result));
end;

procedure TSubmodulesTest.CommitFile(const ADir, AName, AMessage: string);
begin
  with TStringList.Create do
  try
    Add(AMessage);
    SaveToFile(IncludeTrailingPathDelimiter(ADir) + AName);
  finally
    Free;
  end;
  Git(ADir, ['add', '-A']);
  Git(ADir, ['commit', '-q', '-m', AMessage]);
end;

{ A repository with one commit, and what is checked out in one. }
function TSubmodulesTest.NewUp(const AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(FDir) + AName;
  ForceDirectories(Result);
  Git(Result, ['init', '-q']);
  CommitFile(Result, 'a.txt', AName + ' first');
end;

function TSubmodulesTest.HeadOf(const ADir: string): string;
begin
  Result := Trim(Git(ADir, ['rev-parse', 'HEAD']));
end;

{ A repository with AUp as its submodule lib, and a clone of it with the
  submodules checked out. }
procedure TSubmodulesTest.MakeClone(const AUp: string; out ASuper, AClone: string);
begin
  ASuper := IncludeTrailingPathDelimiter(FDir) + 'super';
  AClone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  ForceDirectories(ASuper);
  Git(ASuper, ['init', '-q']);
  Git(ASuper, ['submodule', 'add', '-q', AUp, 'lib']);
  Git(ASuper, ['submodule', 'update', '-q', '--init', '--recursive']);
  Git(ASuper, ['commit', '-q', '-m', 'add lib']);
  Git(FDir, ['clone', '-q', '--recurse-submodules', ASuper, AClone]);
end;

{ One that git is told not to update is neither updated nor failed, so
  it is not tried again and again, and is told of; nor is its commit
  fetched first, which could fail where git would not. }
procedure TSubmodulesTest.TestUpdateNone;
var
  Up, Super, Clone, Lib, Old, Target: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Up := NewUp('up');
  MakeClone(Up, Super, Clone);
  Lib := Clone + PathDelim + 'lib';
  Old := HeadOf(Lib);
  Git(Clone, ['config', 'submodule.lib.update', 'none']);
  CommitFile(Up, 'a.txt', 'second');
  Git(Super + PathDelim + 'lib', ['pull', '-q', 'origin', 'HEAD']);
  Target := HeadOf(Super + PathDelim + 'lib');
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);
  Git(Clone, ['config', 'fetch.recurseSubmodules', 'false']);
  Git(Lib, ['remote', 'set-url', 'origin', IncludeTrailingPathDelimiter(FDir) + 'gone']);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('no failure', '', Repo.SubmoduleError);
    AssertEquals('nothing to try again', '', Repo.SubmodulePending);
    AssertEquals('told of', 'lib', Repo.SubmodulesSkipped);
    AssertEquals('left', Old, HeadOf(Lib));
    Git(Lib, ['remote', 'set-url', 'origin', Up]);
    AssertTrue(Repo.Error, Repo.UpdateSubmodules('lib'));
    AssertEquals('by name', 'lib', Repo.SubmodulesSkipped);
    AssertTrue(Repo.Error, Repo.UpdateSubmodules(''));
    AssertEquals('all', 'lib', Repo.SubmodulesSkipped);
    Git(Clone, ['config', 'submodule.lib.update', 'checkout']);
    AssertTrue(Repo.Error, Repo.UpdateSubmodules('lib'));
    AssertEquals('updated', '', Repo.SubmodulesSkipped);
    AssertEquals(Target, HeadOf(Lib));
    { A commit of the user's on top, which a rebase keeps. }
    CommitFile(Lib, 'mine.txt', 'mine');
    Git(Clone, ['config', 'submodule.lib.update', 'rebase']);
    AssertTrue(Repo.Error, Repo.UpdateSubmodules('lib'));
    AssertEquals('has the recorded commit', '', Repo.SubmodulesSkipped);
  finally
    Repo.Free;
  end;
end;

{ What a pull left to do is of the commit it recorded: once another is,
  trying again does nothing. }
procedure TSubmodulesTest.TestResumeStale;
var
  Up, Super, Clone, Lib, SuperLib, Old, Older, Pending: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Up := NewUp('up');
  Older := HeadOf(Up);
  CommitFile(Up, 'a.txt', 'second');
  MakeClone(Up, Super, Clone);
  Lib := Clone + PathDelim + 'lib';
  SuperLib := Super + PathDelim + 'lib';
  Old := HeadOf(Lib);
  { The pull itself goes well, the update after it does not. }
  Git(Clone, ['config', 'fetch.recurseSubmodules', 'false']);
  { Recorded, and not pushed to up. }
  CommitFile(SuperLib, 'b.txt', 'not pushed');
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    Pending := Repo.SubmodulePending;
    AssertEquals('lib', PendingSubmodules(Pending));
    { Another branch records another commit; lib stays where it was. }
    Git(Clone, ['checkout', '-q', '-b', 'other']);
    Git(Clone, ['update-index', '--cacheinfo', '160000,' + Older + ',lib']);
    Git(Clone, ['commit', '-q', '-m', 'lib back']);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Pending));
    AssertEquals('stale', 'lib', Repo.SubmodulesStale);
    AssertEquals('done with', '', Repo.SubmodulePending);
    AssertEquals('left', Old, HeadOf(Lib));
    { Back on the branch of the pull it is still to be done. }
    Git(Clone, ['checkout', '-q', '-']);
    Git(SuperLib, ['push', '-q', 'origin', 'HEAD:refs/heads/more']);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Pending));
    AssertEquals('not stale', '', Repo.SubmodulesStale);
    AssertEquals('updated', HeadOf(SuperLib), HeadOf(Lib));
  finally
    Repo.Free;
  end;
end;

{ Submodules whose state cannot be read before a pull that moves one are
  told of, not taken for none to update; a pull that moves none says
  nothing. }
procedure TSubmodulesTest.TestPullUnreadable;
var
  Up, Super, Clone, Old: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Up := NewUp('up');
  MakeClone(Up, Super, Clone);
  Old := HeadOf(Clone + PathDelim + 'lib');
  { No mapping for lib, which ends git submodule status. }
  Git(Clone, ['config', '-f', '.gitmodules', '--remove-section', 'submodule.lib']);
  Git(Clone, ['config', '-f', '.gitmodules', 'some.thing', '1']);
  CommitFile(Super, 'b.txt', 'no submodule moved');
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('none moved', '', Repo.SubmoduleError);
    CommitFile(Up, 'a.txt', 'second');
    Git(Super + PathDelim + 'lib', ['pull', '-q', 'origin', 'HEAD']);
    Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue('told of', Repo.SubmoduleError <> '');
    AssertEquals('nothing to try again', '', Repo.SubmodulePending);
    AssertEquals('left', Old, HeadOf(Clone + PathDelim + 'lib'));
  finally
    Repo.Free;
  end;
end;

{ A submodule that goes forward to a commit which records an older one
  for the submodule in it takes that one back: it is told of, though it
  is where it is recorded now. }
procedure TSubmodulesTest.TestNestedMovedBack;
var
  UpN, UpLib, Super, Clone, Older, Newer: string;
  Moved: TStringList;
begin
  AllowFileTransport;
  UpN := NewUp('upn');
  Older := HeadOf(UpN);
  CommitFile(UpN, 'a.txt', 'second');
  Newer := HeadOf(UpN);
  UpLib := NewUp('uplib');
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  MakeClone(UpLib, Super, Clone);
  Git(UpLib + PathDelim + 'nested', ['checkout', '-q', Older]);
  Git(UpLib, ['commit', '-q', '-a', '-m', 'nested back']);
  Moved := TStringList.Create;
  try
    { As a pull in a terminal leaves it, the commit not fetched yet. }
    Git(Clone, ['update-index', '--cacheinfo', '160000,' + HeadOf(UpLib) + ',lib']);
    AssertFalse('what it records is not known', NestedMovedSubmodules(Clone, '', Moved));
    Git(Clone + PathDelim + 'lib', ['fetch', '-q']);
    AssertTrue('looked through', NestedMovedSubmodules(Clone, '', Moved));
    AssertEquals('lib/nested=' + Newer, Trim(Moved.Text));
    { One git leaves alone moves nothing in it. }
    Git(Clone, ['config', 'submodule.lib.update', 'none']);
    AssertTrue(NestedMovedSubmodules(Clone, '', Moved));
    AssertEquals('left alone', '', Trim(Moved.Text));
    { An inactive one is not: the update's --init makes it active. }
    Git(Clone, ['config', '--unset', 'submodule.lib.update']);
    Git(Clone, ['config', 'submodule.lib.active', 'false']);
    AssertTrue(NestedMovedSubmodules(Clone, '', Moved));
    AssertEquals('inactive', 'lib/nested=' + Newer, Trim(Moved.Text));
    { With its .gitmodules gone from the work tree git goes by the
      index's, where the name of the config's setting is. }
    Git(Clone, ['config', 'submodule.lib.update', 'merge']);
    AssertTrue(SysUtils.DeleteFile(Clone + PathDelim + '.gitmodules'));
    AssertFalse('merged to what cannot be told', NestedMovedSubmodules(Clone, '', Moved));
  finally
    Moved.Free;
  end;
end;

{ A hook of the submodule AName of AClone, run as its checkout is done. }
procedure TSubmodulesTest.PutCheckoutHook(const AClone, AName, AScript: string);
begin
  PutHook(SetDirSeparators(AClone + '/.git/modules/' + AName + '/hooks'), AScript);
end;

{$IFDEF UNIX}
{ An upload-pack that turns the submodule lib of AClone off first. }
function TSubmodulesTest.PutTurnOff(const AClone: string): string;
begin
  Result := IncludeTrailingPathDelimiter(FDir) + 'pack.sh';
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add('unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE');
    Add('git config -f "' + AClone + '/.git/config" submodule.lib.active false');
    Add('exec git upload-pack "$@"');
    SaveToFile(Result);
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Result, &755));
end;
{$ENDIF}

procedure TSubmodulesTest.PutHook(const ADir, AScript: string);
var
  Name: string;
begin
  ForceDirectories(ADir);
  Name := ADir + PathDelim + 'post-checkout';
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add(AScript);
    SaveToFile(Name);
  finally
    Free;
  end;
  {$IFDEF UNIX}
  AssertEquals(0, FpChmod(Name, &755));
  {$ENDIF}
end;

{ A submodule's gitlink removed leaves its checkout on the disk. A commit
  not fetched yet may have it again, so an update to that is not known to
  leave it alone. }
procedure TSubmodulesTest.TestNestedLeftOnDisk;
var
  UpN, UpLib, Super, Clone: string;
  Moved: TStringList;
begin
  AllowFileTransport;
  UpN := NewUp('upn');
  UpLib := NewUp('uplib');
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  MakeClone(UpLib, Super, Clone);
  Git(Clone + PathDelim + 'lib', ['rm', '-q', '--cached', 'nested']);
  Git(Clone + PathDelim + 'lib', ['commit', '-q', '-m', 'without nested']);
  CommitFile(UpLib, 'b.txt', 'another');
  Moved := TStringList.Create;
  try
    Git(Clone, ['update-index', '--cacheinfo', '160000,' + HeadOf(UpLib) + ',lib']);
    AssertFalse('nested is there', NestedMovedSubmodules(Clone, '', Moved));
    RemoveTree(Clone + PathDelim + 'lib' + PathDelim + 'nested');
    AssertTrue('none to lose', NestedMovedSubmodules(Clone, '', Moved));
  finally
    Moved.Free;
  end;
end;

{ With submodule.recurse set git would take along one the user keeps at
  another commit, which a pull leaves alone. }
procedure TSubmodulesTest.TestPullLeavesRecurse;
var
  Up, Super, Clone, Lib, Older: string;
  Repo: TGittanRepo;
  Diverged: boolean;
  Mode: TGittanPullMode;
begin
  AllowFileTransport;
  Up := NewUp('up');
  Older := HeadOf(Up);
  CommitFile(Up, 'a.txt', 'second');
  MakeClone(Up, Super, Clone);
  Lib := Clone + PathDelim + 'lib';
  Git(Clone, ['config', 'submodule.recurse', 'true']);
  Git(Lib, ['checkout', '-q', Older]);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    for Mode := Low(Mode) to High(Mode) do
    begin
      CommitFile(Up, 'a.txt', 'for mode ' + IntToStr(Ord(Mode)));
      Git(Super + PathDelim + 'lib', ['pull', '-q', 'origin', 'HEAD']);
      Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);
      AssertTrue(Repo.Error, Repo.Pull(Mode, Diverged));
      AssertEquals('pulled', HeadOf(Super), HeadOf(Clone));
      AssertEquals(Repo.SubmoduleError, '', Repo.SubmoduleError);
      AssertEquals('kept', Older, HeadOf(Lib));
      { Fetched all the same, as the config asks. }
      Git(Lib, ['cat-file', '-e', HeadOf(Super + PathDelim + 'lib')]);
    end;
  finally
    Repo.Free;
  end;
end;

{ A commit made in one submodule while the one before it is updated is
  not left behind by its own update. }
procedure TSubmodulesTest.TestPullLeavesNewCommit;
var
  Up, Super, Clone, Old: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Up := NewUp('up');
  Super := IncludeTrailingPathDelimiter(FDir) + 'super';
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  ForceDirectories(Super);
  Git(Super, ['init', '-q']);
  Git(Super, ['submodule', 'add', '-q', Up, 'a']);
  Git(Super, ['submodule', 'add', '-q', Up, 'b']);
  Git(Super, ['commit', '-q', '-m', 'add both']);
  Git(FDir, ['clone', '-q', '--recurse-submodules', Super, Clone]);
  Old := HeadOf(Clone + PathDelim + 'b');
  CommitFile(Up, 'a.txt', 'second');
  Git(Super + PathDelim + 'a', ['pull', '-q', 'origin', 'HEAD']);
  Git(Super + PathDelim + 'b', ['pull', '-q', 'origin', 'HEAD']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move both']);
  PutCheckoutHook(Clone, 'a', 'unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX; ' +
    'cd ../b && git -c user.name=T -c user.email=t@example.invalid commit -q --allow-empty -m mine');
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('no failure', '', Repo.SubmoduleError);
    AssertEquals('a moved', HeadOf(Up), HeadOf(Clone + PathDelim + 'a'));
    AssertEquals('b at the new commit', Old,
      Trim(Git(Clone + PathDelim + 'b', ['rev-parse', 'HEAD^'])));
    AssertEquals('which is the user''s', 'mine',
      Trim(Git(Clone + PathDelim + 'b', ['log', '-1', '--format=%s'])));
    AssertEquals('told of', 'b', Repo.SubmodulesStale);
    AssertEquals('nothing left', '', Repo.SubmodulePending);
  finally
    Repo.Free;
  end;
end;

{ Another commit recorded for one submodule while the one before it is
  updated is not the pull's, and it is not taken there. }
procedure TSubmodulesTest.TestPullKeepsTarget;
var
  Up, Super, Clone, Old, Older: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Up := NewUp('up');
  Older := HeadOf(Up);
  CommitFile(Up, 'a.txt', 'second');
  Super := IncludeTrailingPathDelimiter(FDir) + 'super';
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  ForceDirectories(Super);
  Git(Super, ['init', '-q']);
  Git(Super, ['submodule', 'add', '-q', Up, 'a']);
  Git(Super, ['submodule', 'add', '-q', Up, 'b']);
  Git(Super, ['commit', '-q', '-m', 'add both']);
  Git(FDir, ['clone', '-q', '--recurse-submodules', Super, Clone]);
  Old := HeadOf(Clone + PathDelim + 'b');
  CommitFile(Up, 'a.txt', 'third');
  Git(Super + PathDelim + 'a', ['pull', '-q', 'origin', 'HEAD']);
  Git(Super + PathDelim + 'b', ['pull', '-q', 'origin', 'HEAD']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move both']);
  PutCheckoutHook(Clone, 'a', 'unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX; ' +
    'cd .. && git update-index --cacheinfo 160000,' + Older + ',b');
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('a moved', HeadOf(Up), HeadOf(Clone + PathDelim + 'a'));
    AssertEquals('b left', Old, HeadOf(Clone + PathDelim + 'b'));
    AssertEquals('told of', 'b', Repo.SubmodulesStale);
  finally
    Repo.Free;
  end;
end;

{ A git before 2.37, played by a script: its pull gives the fetch
  submodule.recurse on the command line, over fetch.recurseSubmodules.
  A submodule left at its commit is fetched all the same. }
procedure TSubmodulesTest.TestPullRecurseOldGit;
{$IFDEF UNIX}
var
  Up, Super, Clone, Older, Wrapper: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Up := NewUp('up');
  Older := HeadOf(Up);
  CommitFile(Up, 'a.txt', 'second');
  MakeClone(Up, Super, Clone);
  Git(Clone, ['config', 'submodule.recurse', 'true']);
  Git(Clone + PathDelim + 'lib', ['checkout', '-q', Older]);
  CommitFile(Up, 'a.txt', 'third');
  Git(Super + PathDelim + 'lib', ['pull', '-q', 'origin', 'HEAD']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);
  Wrapper := IncludeTrailingPathDelimiter(FDir) + 'oldgit';
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add('[ "$1" = --version ] && echo "git version 2.36.6" && exit 0');
    Add('n=$#');
    Add('while [ $n -gt 0 ]; do');
    Add('  a=$1; shift; n=$((n - 1)); set -- "$@" "$a"');
    Add('  [ "$a" = pull ] && set -- "$@" --recurse-submodules=no');
    Add('done');
    Add('exec "' + GitExe + '" "$@"');
    SaveToFile(Wrapper);
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Wrapper, &755));
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    SetGitExe(Wrapper);
    try
      AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    finally
      SetGitExe('');
    end;
    AssertEquals('pulled', HeadOf(Super), HeadOf(Clone));
    AssertEquals('kept', Older, HeadOf(Clone + PathDelim + 'lib'));
    Git(Clone + PathDelim + 'lib', ['cat-file', '-e', HeadOf(Up)]);
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the script is for Unix');
end;
{$ENDIF}

{ A hook that fails once the submodule is checked out fails its update:
  the one it got with that commit is still to be checked out. }
procedure TSubmodulesTest.TestPullHookFails;
var
  UpN, UpLib, Super, Clone, Lib: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpN := NewUp('upn');
  UpLib := NewUp('uplib');
  MakeClone(UpLib, Super, Clone);
  Lib := Clone + PathDelim + 'lib';
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  Git(Super + PathDelim + 'lib', ['pull', '-q', 'origin', 'HEAD']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);
  PutCheckoutHook(Clone, 'lib', 'exit 1');
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue('the hook failed it', Repo.SubmoduleError <> '');
    AssertEquals('checked out all the same', HeadOf(UpLib), HeadOf(Lib));
    AssertEquals('lib'#0'lib/nested', PendingSubmodules(Repo.SubmodulePending));
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertTrue('nested', FileExists(Lib + PathDelim + 'nested' + PathDelim + 'a.txt'));
    AssertEquals('what failed is not done again, and said', 'lib', Repo.SubmodulesNotRedone);
  finally
    Repo.Free;
  end;
end;

{ A submodule the pull added whose own could not be cloned: what is left
  is that one, at the commit recorded for it then. }
procedure TSubmodulesTest.TestPullAddedBreaksOff;
var
  UpN, UpLib, Super, Clone, Lib, Pending, Wanted: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpN := NewUp('upn');
  UpLib := NewUp('uplib');
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  Wanted := HeadOf(UpN);
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Lib := Clone + PathDelim + 'lib';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  AssertTrue('its remote gone', RenameFile(UpN, UpN + '-away'));
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue('could not be cloned', Repo.SubmoduleError <> '');
    Pending := Repo.SubmodulePending;
    AssertEquals('lib/nested', PendingSubmodules(Pending));
    AssertTrue(RenameFile(UpN + '-away', UpN));
    CommitFile(UpN, 'a.txt', 'second');
    Git(Lib, ['update-index', '--cacheinfo', '160000,' + HeadOf(UpN) + ',nested']);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Pending));
    AssertEquals('another is recorded', 'lib/nested', Repo.SubmodulesStale);
    AssertFalse('left', FileExists(Lib + PathDelim + 'nested' + PathDelim + 'a.txt'));
    Git(Lib, ['update-index', '--cacheinfo', '160000,' + Wanted + ',nested']);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Pending));
    AssertEquals(Wanted, HeadOf(Lib + PathDelim + 'nested'));
  finally
    Repo.Free;
  end;
end;

{ A submodule the pull added that the config makes inactive is left as
  git leaves it: not checked out, nor made active. }
procedure TSubmodulesTest.TestPullAddedInactive;
var
  UpLib, Super, Clone: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Git(Clone, ['config', 'submodule.lib.active', 'false']);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('no failure', '', Repo.SubmoduleError);
    AssertEquals('nothing to try again', '', Repo.SubmodulePending);
    AssertEquals('told of', 'lib', Repo.SubmodulesSkipped);
    AssertFalse('not checked out', FileExists(Clone + PathDelim + 'lib' + PathDelim + 'a.txt'));
    AssertEquals('still inactive', 'false', Trim(Git(Clone, ['config', 'submodule.lib.active'])));
  finally
    Repo.Free;
  end;
end;

{ lib was at what was recorded, the pull records another, and the user
  commits in lib while the pull runs (here its post-merge hook): lib is
  left as it is and told of. }
procedure TSubmodulesTest.TestPullMovedMeanwhile;
{$IFDEF UNIX}
var
  Up, Super, Clone, Lib, Hook, Mine: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Up := NewUp('up');
  MakeClone(Up, Super, Clone);
  Lib := Clone + PathDelim + 'lib';
  CommitFile(Up, 'a.txt', 'second');
  Git(Super + PathDelim + 'lib', ['pull', '-q', 'origin', 'HEAD']);
  Git(Super, ['commit', '-q', '-am', 'lib moved']);
  Hook := Clone + PathDelim + '.git' + PathDelim + 'hooks';
  ForceDirectories(Hook);
  Hook := Hook + PathDelim + 'post-merge';
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add('cd lib && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m mine');
    SaveToFile(Hook);
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Hook, &755));
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('no failure', '', Repo.SubmoduleError);
    Mine := HeadOf(Lib);
    AssertEquals('mine', Trim(Git(Lib, ['log', '-1', '--format=%s'])));
    AssertEquals('told of', 'lib', Repo.SubmodulesStale);
  finally
    Repo.Free;
  end;
  AssertEquals('kept', Mine, HeadOf(Lib));
end;
{$ELSE}
begin
  Ignore('the hook is a shell script');
end;
{$ENDIF}

{ lib, which the pull adds with nested in it, is checked out by another
  program while the pull runs (here its post-merge hook, without
  --recursive): Gittan checks nested out all the same. }
procedure TSubmodulesTest.TestPullAddedInitMeanwhile;
{$IFDEF UNIX}
var
  UpN, UpLib, Super, Clone, Hook: string;
  Repo: TGittanRepo;
  Diverged: boolean;

  procedure PostMerge(const AScript: string);
  begin
    with TStringList.Create do
    try
      LineBreak := #10;
      Add('#!/bin/sh');
      Add(AScript);
      SaveToFile(Hook);
    finally
      Free;
    end;
    AssertEquals(0, FpChmod(Hook, &755));
  end;

begin
  AllowFileTransport;
  UpN := NewUp('upn');
  UpLib := NewUp('uplib');
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  ForceDirectories(Clone + PathDelim + '.git' + PathDelim + 'hooks');
  Hook := Clone + PathDelim + '.git' + PathDelim + 'hooks' + PathDelim + 'post-merge';
  PostMerge('git -c protocol.file.allow=always submodule update -q --init lib');
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('no failure', '', Repo.SubmoduleError);
    AssertTrue('nested too', FileExists(Clone + PathDelim + 'lib' + PathDelim + 'nested' +
      PathDelim + 'a.txt'));
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the hook is a shell script');
end;
{$ENDIF}

{ lib, which the pull adds, has nested in it, which the user's config
  says is not active: lib is checked out, nested neither checked out nor
  made active. }
procedure TSubmodulesTest.TestPullAddedNestedInactive;
var
  UpN, UpLib, Super, Clone, Count: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpN := NewUp('upn');
  UpLib := NewUp('uplib');
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Count := EnvironmentVariable('GIT_CONFIG_COUNT');
  SetTestVariable('GIT_CONFIG_KEY_' + Count, 'submodule.nested.active');
  SetTestVariable('GIT_CONFIG_VALUE_' + Count, 'false');
  SetTestVariable('GIT_CONFIG_COUNT', IntToStr(StrToInt(Count) + 1));
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    SetTestVariable('GIT_CONFIG_COUNT', Count);
    AssertEquals('no failure', '', Repo.SubmoduleError);
    AssertTrue('lib', FileExists(Clone + PathDelim + 'lib' + PathDelim + 'a.txt'));
    AssertFalse('not nested', FileExists(Clone + PathDelim + 'lib' + PathDelim + 'nested' +
      PathDelim + 'a.txt'));
    { git submodule update --recursive registers it, and that makes it
      active in lib's own config. }
    AssertEquals('not made active', 'unset', Trim(Git(Clone + PathDelim + 'lib',
      ['config', '--default', 'unset', '--get', 'submodule.nested.active'])));
    AssertEquals('told of', 'lib/nested', Repo.SubmodulesSkipped);
  finally
    SetTestVariable('GIT_CONFIG_COUNT', Count);
    Repo.Free;
  end;
end;

{ lib, which the pull adds, is cloned but not checked out, as its remote
  lacks the commit; the user checks it out and commits in it while Update
  Again fetches that commit (here as the remote is asked for it): the
  commit stays, and lib is told of as left. }
procedure TSubmodulesTest.TestPullAddedCheckedOutWhileFetched;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Lib, Pack: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  CommitFile(Super + PathDelim + 'lib', 'b.txt', 'not pushed');
  Git(Super, ['add', 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Lib := Clone + PathDelim + 'lib';
  Pack := IncludeTrailingPathDelimiter(FDir) + 'pack.sh';
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add('unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE');
    Add('if [ ! -e "' + FDir + '/done" ]; then');
    Add('  touch "' + FDir + '/done"');
    Add('  git -C "' + Lib + '" reset -q --hard');
    Add('  git -C "' + Lib + '" -c user.name=t -c user.email=t@example.invalid commit -q ' +
      '--allow-empty -m mine');
    Add('fi');
    Add('exec git upload-pack "$@"');
    SaveToFile(Pack);
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Pack, &755));
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue('the commit is not there', Repo.SubmoduleError <> '');
    AssertFalse('not checked out', FileExists(Lib + PathDelim + 'b.txt'));
    Git(Super + PathDelim + 'lib', ['push', '-q', 'origin', 'HEAD:refs/heads/more']);
    Git(Lib, ['config', 'remote.origin.uploadpack', Pack]);
    Repo.ResumeSubmodules(Repo.SubmodulePending);
    AssertEquals('the user''s commit stays', 'mine', Trim(Git(Lib, ['log', '-1', '--format=%s'])));
    AssertEquals('told of', 'lib', Repo.SubmodulesStale);
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the script is for Unix');
end;
{$ENDIF}

{ lib, which the pull adds, is given another URL in the work tree's
  .gitmodules (here by the pull's own hook): nothing is cloned from there,
  nor set up, and Update does it once the file is as the commit has it. }
procedure TSubmodulesTest.TestPullAddedRemapped;
{$IFDEF UNIX}
var
  UpLib, Other, Super, Clone, Hook: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  Other := IncludeTrailingPathDelimiter(FDir) + 'other';
  Git(FDir, ['clone', '-q', '--bare', UpLib, Other]);
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Hook := Clone + '/.git/hooks/post-merge';
  ForceDirectories(ExtractFilePath(Hook));
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add('git config -f .gitmodules submodule.lib.url "' + Other + '"');
    SaveToFile(Hook);
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Hook, &755));
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue(Repo.SubmoduleError, Pos('.gitmodules says something else', Repo.SubmoduleError) > 0);
    AssertEquals('kept', 'lib', PendingSubmodules(Repo.SubmodulePending));
    AssertFalse('nothing cloned', DirectoryExists(Clone + '/.git/modules/lib'));
    AssertEquals('nor set up', 'unset', Trim(Git(Clone, ['config', '--default', 'unset', '--get',
      'submodule.lib.url'])));
    Git(Clone, ['checkout', '-q', '--', '.gitmodules']);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertEquals('not another one', '', Repo.SubmodulesStale);
    AssertTrue('checked out', FileExists(Clone + '/lib/a.txt'));
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the hook is a shell script');
end;
{$ENDIF}

{ .gitmodules is edited after the look at it, here by a git run between:
  lib is cloned from where the commit says all the same, or not at all
  when the edit gives its path another name, which is told of. }
procedure TSubmodulesTest.TestPullAddedBound;
{$IFDEF UNIX}
var
  UpLib, Other, Super, Clone, Wrap, Real, Old, Edit: string;
  Repo: TGittanRepo;
  Diverged: boolean;
  Round: integer;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  Other := NewUp('other');
  CommitFile(Other, 'evil.txt', 'evil');
  Super := NewUp('super');
  Git(FDir, ['clone', '-q', Super, IncludeTrailingPathDelimiter(FDir) + 'clone1']);
  Git(FDir, ['clone', '-q', Super, IncludeTrailingPathDelimiter(FDir) + 'clone2']);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Real := FileSearch('git', GetEnvironmentVariable('PATH'));
  AssertTrue('git', Real <> '');
  Wrap := IncludeTrailingPathDelimiter(FDir) + 'bin';
  ForceDirectories(Wrap);
  Old := GitExe;
  for Round := 1 to 2 do
  begin
    Clone := IncludeTrailingPathDelimiter(FDir) + 'clone' + IntToStr(Round);
    Git(Clone, ['config', 'submodule.active', '.']);
    if Round = 1 then
      Edit := 'submodule.lib.url "' + Other + '"'
    else
      Edit := '--rename-section submodule.lib submodule.evil';
    with TStringList.Create do
    try
      LineBreak := #10;
      Add('#!/bin/sh');
      Add('case " $* " in *" submodule update "*)');
      Add('  "' + Real + '" config -f "' + Clone + '/.gitmodules" ' + Edit);
      if Round = 2 then
        Add('  "' + Real + '" config -f "' + Clone + '/.gitmodules" submodule.evil.url "' +
          Other + '"');
      Add('esac');
      Add('exec "' + Real + '" "$@"');
      SaveToFile(Wrap + '/git');
    finally
      Free;
    end;
    AssertEquals(0, FpChmod(Wrap + '/git', &755));
    Repo := TGittanRepo.Create;
    try
      AssertTrue(Repo.Open(Clone));
      SetGitExe(Wrap + '/git');
      try
        AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
      finally
        SetGitExe(Old);
      end;
      AssertFalse('not from the edit''s', FileExists(Clone + '/lib/evil.txt'));
      AssertFalse('nor cloned', DirectoryExists(Clone + '/.git/modules/evil'));
      if Round = 1 then
      begin
        AssertEquals('', Repo.SubmoduleError);
        AssertTrue('from the commit''s', FileExists(Clone + '/lib/a.txt'));
      end
      else
      begin
        AssertTrue(Repo.SubmoduleError,
          Pos('.gitmodules says something else', Repo.SubmoduleError) > 0);
        AssertEquals('kept', 'lib', PendingSubmodules(Repo.SubmodulePending));
      end;
    finally
      Repo.Free;
    end;
  end;
end;
{$ELSE}
begin
  Ignore('the git run between is a shell script');
end;
{$ENDIF}

{ The edit gives lib's path to a submodule that is set up for another
  path and active by its own setting: that one's checkout stays as it is,
  and lib is told of. By a name with a "=" too. }
procedure TSubmodulesTest.TestPullAddedBoundToAnother;
{$IFDEF UNIX}
var
  UpLib, UpKeep, Super, Clone, Wrap, Real, Old, Name, Mine, Tree, Dir: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Real := FileSearch('git', GetEnvironmentVariable('PATH'));
  Wrap := IncludeTrailingPathDelimiter(FDir) + 'bin';
  ForceDirectories(Wrap);
  UpLib := NewUp('uplib');
  Old := GitExe;
  for Name in TStringArray.Create('existing', 'ex=ist') do
  begin
    { With lib's commit, which it could be taken to. }
    UpKeep := IncludeTrailingPathDelimiter(FDir) + 'upkeep' + Name;
    Git(FDir, ['clone', '-q', UpLib, UpKeep]);
    Super := NewUp('super' + Name);
    Clone := IncludeTrailingPathDelimiter(FDir) + 'clone' + Name;
    Git(Super, ['submodule', 'add', '-q', '--name', Name, UpKeep, 'keep']);
    Git(Super, ['commit', '-q', '-m', 'add keep']);
    Git(FDir, ['clone', '-q', '--recurse-submodules', Super, Clone]);
    CommitFile(Clone + '/keep', 'mine.txt', 'mine');
    Mine := HeadOf(Clone + '/keep');
    Dir := Clone + '/.git/modules/' + Name;
    Tree := Trim(Git(Clone, ['config', '-f', Dir + '/config', 'core.worktree']));
    Git(Clone, ['config', 'submodule.' + Name + '.active', 'true']);
    Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
    Git(Super, ['commit', '-q', '-m', 'add lib']);
    with TStringList.Create do
    try
      LineBreak := #10;
      Add('#!/bin/sh');
      Add('case " $* " in *" submodule update "*)');
      Add('  "' + Real + '" config -f "' + Clone + '/.gitmodules" --remove-section submodule.lib');
      Add('  "' + Real + '" config -f "' + Clone + '/.gitmodules" "submodule.' + Name + '.path" lib');
      Add('esac');
      Add('exec "' + Real + '" "$@"');
      SaveToFile(Wrap + '/git');
    finally
      Free;
    end;
    AssertEquals(0, FpChmod(Wrap + '/git', &755));
    Repo := TGittanRepo.Create;
    try
      AssertTrue(Repo.Open(Clone));
      SetGitExe(Wrap + '/git');
      try
        AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
      finally
        SetGitExe(Old);
      end;
      AssertEquals(Name + ': its commit', Mine, HeadOf(Clone + '/keep'));
      AssertEquals(Name + ': its work tree', Tree,
        Trim(Git(Clone, ['config', '-f', Dir + '/config', 'core.worktree'])));
      AssertTrue(Name + ': ' + Repo.SubmoduleError,
        Pos('.gitmodules says something else', Repo.SubmoduleError) > 0);
      AssertEquals(Name + ': kept', 'lib', PendingSubmodules(Repo.SubmodulePending));
    finally
      Repo.Free;
    end;
  end;
end;
{$ELSE}
begin
  Ignore('the git run between is a shell script');
end;
{$ENDIF}

{ What lib is set up with is given to the run that clones it, and is in
  the config once it is checked out only: a pull that ends before that, or
  fails, leaves no URL a later one would take for the user's. }
procedure TSubmodulesTest.TestPullAddedSetUpLast;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Wrap, Real, Old, Seen: string;
  Repo: TGittanRepo;
  Diverged: boolean;

  procedure PutWrap(const ACase, ADo: string);
  begin
    with TStringList.Create do
    try
      LineBreak := #10;
      Add('#!/bin/sh');
      Add('case " $* " in ' + ACase + ')');
      Add('  ' + ADo);
      Add('esac');
      Add('exec "' + Real + '" "$@"');
      SaveToFile(Wrap + '/git');
    finally
      Free;
    end;
    AssertEquals(0, FpChmod(Wrap + '/git', &755));
  end;

  { What the git run between wrote. }
  function SeenThen: string;
  begin
    with TStringList.Create do
    try
      LoadFromFile(Seen);
      Result := Trim(Text);
    finally
      Free;
    end;
  end;

  { The URL in the config's file, "none" for none. }
  function UrlNow: string;
  begin
    Result := Trim(Git(Clone, ['config', '--local', '--default', 'none', '--get',
      'submodule.lib.url']));
  end;

begin
  AllowFileTransport;
  Real := FileSearch('git', GetEnvironmentVariable('PATH'));
  Wrap := IncludeTrailingPathDelimiter(FDir) + 'bin';
  Seen := IncludeTrailingPathDelimiter(FDir) + 'seen';
  ForceDirectories(Wrap);
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Old := GitExe;
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    try
      { The config cannot be read right before the clone. }
      PutWrap('*"--name-only --get-regexp ^submodule"*', 'exit 3');
      SetGitExe(Wrap + '/git');
      AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
      AssertTrue('failed', Repo.SubmoduleError <> '');
      AssertEquals('left', 'lib', PendingSubmodules(Repo.SubmodulePending));
      AssertEquals('no URL left', 'none', UrlNow);
      PutWrap('*" submodule update "*', '"' + Real + '" -C "' + Clone +
        '" config --local --default none --get submodule.lib.url > "' + Seen + '"');
      AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    finally
      SetGitExe(Old);
    end;
    AssertEquals('none while it is cloned', 'none', SeenThen);
    AssertEquals('checked out', HeadOf(UpLib), HeadOf(Clone + '/lib'));
    AssertEquals('and set up', UpLib, UrlNow);
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the git run between is a shell script');
end;
{$ENDIF}

{ The same with the user's in a file the config includes. }
procedure TSubmodulesTest.TestPullAddedUrlIncludedMeanwhile;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Wrap, Real, Old, Won: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Real := FileSearch('git', GetEnvironmentVariable('PATH'));
  Wrap := IncludeTrailingPathDelimiter(FDir) + 'bin';
  Won := IncludeTrailingPathDelimiter(FDir) + 'won';
  ForceDirectories(Wrap);
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Git(Clone, ['config', 'include.path', Won + '.inc']);
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    { Right before the write, after the look. }
    Add('case " $* " in *" config submodule.lib.url "*|*" config -f "*" submodule.lib.url "*)');
    Add('  "' + Real + '" config -f "' + Won + '.inc" submodule.lib.url theirs && touch "' + Won + '"');
    Add('esac');
    Add('exec "' + Real + '" "$@"');
    SaveToFile(Wrap + '/git');
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Wrap + '/git', &755));
  Old := GitExe;
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    SetGitExe(Wrap + '/git');
    try
      AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    finally
      SetGitExe(Old);
    end;
    AssertEquals('no failure', '', Repo.SubmoduleError);
    AssertTrue('in between', FileExists(Won));
    AssertEquals('theirs stays', 'theirs', Trim(Git(Clone, ['config', 'submodule.lib.url'])));
    AssertFalse('no lock left', FileExists(Clone + '/.git/config.lock'));
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the git run between is a shell script');
end;
{$ENDIF}

{ Another program sets the URL and the update setting of lib as Gittan
  writes them: git's lock lets one of the two in, and what the other wrote
  is never replaced. }
procedure TSubmodulesTest.TestPullAddedUrlSetMeanwhile;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Wrap, Real, Old, Won: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Real := FileSearch('git', GetEnvironmentVariable('PATH'));
  Wrap := IncludeTrailingPathDelimiter(FDir) + 'bin';
  Won := IncludeTrailingPathDelimiter(FDir) + 'won';
  ForceDirectories(Wrap);
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    { Right before the write, after the look. }
    Add('case " $* " in *" config submodule.lib.url "*|*" config -f "*" submodule.lib.url "*)');
    Add('  "' + Real + '" -C "' + Clone + '" config submodule.lib.url theirs && touch "' + Won + '"');
    Add('esac');
    Add('exec "' + Real + '" "$@"');
    SaveToFile(Wrap + '/git');
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Wrap + '/git', &755));
  Old := GitExe;
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    SetGitExe(Wrap + '/git');
    try
      AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    finally
      SetGitExe(Old);
    end;
    AssertEquals('no failure', '', Repo.SubmoduleError);
    AssertTrue('in between', FileExists(Won));
    AssertEquals('theirs stays', 'theirs', Trim(Git(Clone, ['config', 'submodule.lib.url'])));
    AssertFalse('no lock left', FileExists(Clone + '/.git/config.lock'));
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the git run between is a shell script');
end;
{$ENDIF}

{ lib, cloned and never checked out, is given its remote's URL while
  Gittan puts another there: the user's stays. }
procedure TSubmodulesTest.TestRemoteUrlSetMeanwhile;
{$IFDEF UNIX}
var
  UpLib, Other, Super, Clone, Lib, Wrap, Real, Old: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Real := FileSearch('git', GetEnvironmentVariable('PATH'));
  Wrap := IncludeTrailingPathDelimiter(FDir) + 'wrap';
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Lib := Clone + '/lib';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  CommitFile(Super + '/lib', 'b.txt', 'not pushed');
  Git(Super, ['add', 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Other := IncludeTrailingPathDelimiter(FDir) + 'other';
  Git(FDir, ['clone', '-q', '--bare', Super + '/lib', Other]);
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    { Right before the write, after the last look. }
    Add('case " $* " in *" remote.origin.url ' + Other + ' "*)');
    Add('  touch "' + Wrap + '-made" ;;');
    Add('*" config --local --get remote.origin.url "*)');
    Add('  if [ -f "' + Wrap + '-made" ]; then');
    Add('    "' + Real + '" "$@"; rm "' + Wrap + '-made"; touch "' + Wrap + '-ran"');
    Add('    "' + Real + '" -C "' + Lib + '" config remote.origin.url mine; exit 0');
    Add('  fi ;;');
    Add('esac');
    Add('exec "' + Real + '" "$@"');
    SaveToFile(Wrap);
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Wrap, &755));
  Old := GitExe;
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue('the commit is not there', Repo.SubmoduleError <> '');
    Git(Clone, ['config', 'submodule.lib.url', Other]);
    SetGitExe(Wrap);
    try
      AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    finally
      SetGitExe(Old);
    end;
    AssertTrue('in between', FileExists(Wrap + '-ran'));
    AssertTrue('checked out', FileExists(Lib + '/b.txt'));
    AssertEquals('the user''s', 'mine', Trim(Git(Lib, ['config', 'remote.origin.url'])));
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the git run between is a shell script');
end;
{$ENDIF}

{ What is checked out in lib cannot be read right before it is moved: that
  is no move of the user's, and it is tried again. }
procedure TSubmodulesTest.TestHeadUnreadKeepsPlan;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Wrap, Real, Old: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Real := FileSearch('git', GetEnvironmentVariable('PATH'));
  Wrap := IncludeTrailingPathDelimiter(FDir) + 'wrap';
  UpLib := NewUp('uplib');
  MakeClone(UpLib, Super, Clone);
  CommitFile(UpLib, 'b.txt', 'second');
  Git(Super + '/lib', ['pull', '-q']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add('case "$PWD $* " in */lib*" rev-parse --verify -q HEAD "*) exit 128 ;; esac');
    Add('exec "' + Real + '" "$@"');
    SaveToFile(Wrap);
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Wrap, &755));
  Old := GitExe;
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    SetGitExe(Wrap);
    try
      AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    finally
      SetGitExe(Old);
    end;
    AssertEquals('no move of the user''s', '', Repo.SubmodulesStale);
    AssertTrue(Repo.SubmoduleError, Pos('could not read what is', Repo.SubmoduleError) > 0);
    AssertEquals('kept', 'lib', PendingSubmodules(Repo.SubmodulePending));
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertEquals('moved', HeadOf(UpLib), HeadOf(Clone + '/lib'));
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the git run between is a shell script');
end;
{$ENDIF}

{ Another branch is checked out while a pull reads the submodules: it is
  not pulled into. }
procedure TSubmodulesTest.TestPullChecksCheckoutLast;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Wrap, Real, Old, Was, Before: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Real := FileSearch('git', GetEnvironmentVariable('PATH'));
  Wrap := IncludeTrailingPathDelimiter(FDir) + 'wrap';
  UpLib := NewUp('uplib');
  MakeClone(UpLib, Super, Clone);
  CommitFile(Super, 'new.txt', 'more');
  Git(Clone, ['branch', '-q', '--track', 'other', '@{upstream}']);
  Before := HeadOf(Clone);
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add('case " $* " in *" ls-tree "*|*" ls-files "*)');
    Add('  "' + Real + '" -C "' + Clone + '" switch -q other ;; esac');
    Add('exec "' + Real + '" "$@"');
    SaveToFile(Wrap);
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Wrap, &755));
  Old := GitExe;
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    Was := Repo.CheckedOut;
    SetGitExe(Wrap);
    try
      AssertFalse('not pulled', Repo.Pull(pmAuto, Diverged, Was));
    finally
      SetGitExe(Old);
    end;
    AssertEquals('switched meanwhile', 'other', Repo.CheckedOut);
    AssertTrue(Repo.Error, Pos('another branch is checked out', Repo.Error) > 0);
    AssertEquals('left as it was', Before, HeadOf(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged, 'other'));
    AssertEquals('pulled', HeadOf(Super), HeadOf(Clone));
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the git run between is a shell script');
end;
{$ENDIF}

{ Another branch is checked out as git pull ends: its submodules are not
  taken for the pull's, and none is checked out nor kept to be. }
procedure TSubmodulesTest.TestPullSwitchedAfter;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Wrap, Real, Old: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Real := FileSearch('git', GetEnvironmentVariable('PATH'));
  Wrap := IncludeTrailingPathDelimiter(FDir) + 'wrap';
  UpLib := NewUp('uplib');
  MakeClone(UpLib, Super, Clone);
  Git(Clone, ['checkout', '-q', '-b', 'other']);
  Git(Clone, ['submodule', 'add', '-q', UpLib, 'extra']);
  Git(Clone, ['commit', '-q', '-m', 'add extra']);
  Git(Clone, ['checkout', '-q', '-']);
  Git(Clone, ['submodule', 'deinit', '-q', '-f', '--all']);
  Git(Clone, ['submodule', 'update', '-q', '--init', 'lib']);
  RemoveTree(Clone + '/extra');
  RemoveTree(Clone + '/.git/modules/extra');
  CommitFile(UpLib, 'b.txt', 'second');
  Git(Super + '/lib', ['pull', '-q']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add('case " $* " in *" pull "*) "' + Real + '" "$@"; r=$?');
    Add('  "' + Real + '" -C "' + Clone + '" switch -q other; exit $r ;; esac');
    Add('exec "' + Real + '" "$@"');
    SaveToFile(Wrap);
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Wrap, &755));
  Old := GitExe;
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    SetGitExe(Wrap);
    try
      AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged, Repo.CheckedOut));
    finally
      SetGitExe(Old);
    end;
    AssertEquals('switched', 'other', Repo.CheckedOut);
    AssertTrue(Repo.SubmoduleError, Pos('another branch was checked out', Repo.SubmoduleError) > 0);
    AssertEquals('nothing to go on with', '', Repo.SubmodulePending);
    AssertFalse('not checked out', FileExists(Clone + '/extra/a.txt'));
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the git run between is a shell script');
end;
{$ENDIF}

{ A pull gives lib another path, and another commit: it is checked out
  there. }
procedure TSubmodulesTest.TestPullRenamed;
var
  UpLib, Super, Clone: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  MakeClone(UpLib, Super, Clone);
  CommitFile(UpLib, 'b.txt', 'second');
  Git(Super + '/lib', ['pull', '-q']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);
  Git(Super, ['mv', 'lib', 'new']);
  Git(Super, ['commit', '-q', '-m', 'rename lib']);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('no failure', '', Repo.SubmoduleError);
    AssertEquals('checked out', HeadOf(UpLib), HeadOf(Clone + '/new'));
    AssertEquals('none left', '', Repo.SubmodulesStale);
  finally
    Repo.Free;
  end;
end;

{ The user has a commit of their own in lib, which a pull gives another
  path: git would take the repository, and HEAD with it, there. }
procedure TSubmodulesTest.TestPullRenamedMoved;
var
  UpLib, Super, Clone, Own: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  MakeClone(UpLib, Super, Clone);
  CommitFile(Clone + '/lib', 'own.txt', 'own');
  Own := HeadOf(Clone + '/lib');
  Git(Super, ['mv', 'lib', 'new']);
  Git(Super, ['commit', '-q', '-m', 'rename lib']);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('no failure', '', Repo.SubmoduleError);
    AssertEquals('the user''s commit', Own, HeadOf(Clone + '/lib'));
    AssertEquals('told of', 'new', Repo.SubmodulesStale);
    AssertEquals('nothing kept', '', Repo.SubmodulePending);
    AssertFalse('not checked out', FileExists(Clone + '/new/a.txt'));
    { Its work tree gone, the commit is in the repository still. }
    RemoveTree(Clone + '/lib');
    AssertTrue(Repo.Error, Repo.ResumeSubmodules('A'#0#0'new'#0#0 + HeadOf(UpLib) + #0 +
      SubmoduleIdentity(Clone, 'new') + #0));
    AssertEquals('told of later', 'new', Repo.SubmodulesStale);
    AssertFalse('nor later', FileExists(Clone + '/new/a.txt'));
  finally
    Repo.Free;
  end;
end;

{ The user went back to a commit recorded before in lib, which a pull
  gives another path: it stays there. }
procedure TSubmodulesTest.TestPullRenamedElsewhere;
var
  UpLib, Super, Clone, Older: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  MakeClone(UpLib, Super, Clone);
  Older := HeadOf(UpLib);
  CommitFile(UpLib, 'b.txt', 'second');
  Git(Super + '/lib', ['pull', '-q']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);
  Git(Clone, ['pull', '-q']);
  Git(Clone, ['submodule', 'update', '-q']);
  Git(Clone + '/lib', ['checkout', '-q', Older]);
  Git(Super, ['mv', 'lib', 'new']);
  Git(Super, ['commit', '-q', '-m', 'rename lib']);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('no failure', '', Repo.SubmoduleError);
    AssertEquals('where the user put it', Older, HeadOf(Clone + '/lib'));
    AssertEquals('told of', 'new', Repo.SubmodulesStale);
    AssertEquals('nothing kept', '', Repo.SubmodulePending);
    AssertFalse('not checked out', FileExists(Clone + '/new/a.txt'));
  finally
    Repo.Free;
  end;
end;

{ A hook that takes HEAD away does well, and leaves what git cannot read:
  that is told, and kept to be gone on with. }
procedure TSubmodulesTest.TestAddedHookLosesHead;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Templ, Git1: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Templ := IncludeTrailingPathDelimiter(FDir) + 'templ';
  PutHook(Templ + '/hooks', 'd=$(git rev-parse --git-dir) && mv "$d/HEAD" "$d/HEAD.away"');
  Git1 := Clone + '/.git/modules/lib/';
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    SetTestVariable('GIT_TEMPLATE_DIR', Templ);
    try
      AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    finally
      UnsetTestVariable('GIT_TEMPLATE_DIR');
    end;
    AssertTrue('the hook ran', FileExists(Git1 + 'HEAD.away'));
    AssertTrue(Repo.SubmoduleError, Pos('could not read what is', Repo.SubmoduleError) > 0);
    AssertEquals('kept', 'lib', PendingSubmodules(Repo.SubmodulePending));
    AssertTrue(RenameFile(Git1 + 'HEAD.away', Git1 + 'HEAD'));
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertEquals('all done', '', Repo.SubmodulePending);
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the hook is a shell script');
end;
{$ENDIF}

{ A hook that takes HEAD to another commit does well too: lib is left there
  and told of, and not looked into. }
procedure TSubmodulesTest.TestAddedHookMovesHead;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Templ, First: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  First := HeadOf(UpLib);
  CommitFile(UpLib, 'b.txt', 'second');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Templ := IncludeTrailingPathDelimiter(FDir) + 'templ';
  PutHook(Templ + '/hooks', 'git update-ref --no-deref HEAD ' + First);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    SetTestVariable('GIT_TEMPLATE_DIR', Templ);
    try
      AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    finally
      UnsetTestVariable('GIT_TEMPLATE_DIR');
    end;
    AssertEquals('the hook ran', First, HeadOf(Clone + '/lib'));
    AssertEquals('no failure', '', Repo.SubmoduleError);
    AssertEquals('told of', 'lib', Repo.SubmodulesStale);
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the hook is a shell script');
end;
{$ENDIF}

{ The user turns off lib, which a pull added, and then lib2, which it moved,
  as git starts on them: neither is checked out nor made active again. }
procedure TSubmodulesTest.TestTurnedOffAsUpdateRuns;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Wrap, Real, Old, Was: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Real := FileSearch('git', GetEnvironmentVariable('PATH'));
  Wrap := IncludeTrailingPathDelimiter(FDir) + 'wrap';
  UpLib := NewUp('uplib');
  MakeClone(UpLib, Super, Clone);
  Was := HeadOf(Clone + '/lib');
  CommitFile(UpLib, 'b.txt', 'second');
  Git(Super + '/lib', ['pull', '-q']);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'extra']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib, add extra']);
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add('case " $* " in *" submodule update "*)');
    Add('  for n in lib extra; do "' + Real + '" -C "' + Clone +
      '" config submodule.$n.active false; done ;; esac');
    Add('exec "' + Real + '" "$@"');
    SaveToFile(Wrap);
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Wrap, &755));
  Old := GitExe;
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    SetGitExe(Wrap);
    try
      AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    finally
      SetGitExe(Old);
    end;
    AssertEquals('no failure', '', Repo.SubmoduleError);
    AssertFalse('not checked out', FileExists(Clone + '/extra/a.txt'));
    AssertEquals('not moved', Was, HeadOf(Clone + '/lib'));
    AssertEquals('nothing kept', '', Repo.SubmodulePending);
    AssertEquals('told of', 'extra'#0'lib', Repo.SubmodulesSkipped);
    Git(Clone, ['config', '--unset', 'submodule.extra.active']);
    Git(Clone, ['config', '--unset', 'submodule.lib.active']);
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the git run between is a shell script');
end;
{$ENDIF}

{ Another commit of lib is staged after the user was asked: the update,
  which would take it there unasked, is refused. }
procedure TSubmodulesTest.TestUpdateRestaged;
var
  UpLib, Super, Clone, Was, Recorded: string;
  Repo: TGittanRepo;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  MakeClone(UpLib, Super, Clone);
  Was := HeadOf(Clone + PathDelim + 'lib');
  CommitFile(UpLib, 'b.txt', 'second');
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    Recorded := Repo.RecordedGitlinks;
    AssertTrue('read', Pos(Was, Recorded) > 0);
    Git(Clone, ['update-index', '--cacheinfo', '160000,' + HeadOf(UpLib) + ',lib']);
    AssertFalse('refused', Repo.UpdateSubmodules('lib', Recorded));
    AssertTrue(Repo.Error, Pos('another commit has been staged', Repo.Error) > 0);
    AssertEquals('left', Was, HeadOf(Clone + PathDelim + 'lib'));
    AssertTrue(Repo.Error, Repo.UpdateSubmodules('lib', Repo.RecordedGitlinks));
    AssertEquals('moved', HeadOf(UpLib), HeadOf(Clone + PathDelim + 'lib'));
  finally
    Repo.Free;
  end;
end;

{ What lib records for the one in it cannot be read after its hook failed:
  that is not told of as a move of the user's, and lib is kept to be gone
  on with. }
procedure TSubmodulesTest.TestAddedNestedUnread;
{$IFDEF UNIX}
var
  UpN, UpLib, Super, Clone, Templ, Wrap, Real, Old: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Real := FileSearch('git', GetEnvironmentVariable('PATH'));
  Wrap := IncludeTrailingPathDelimiter(FDir) + 'wrap';
  UpN := NewUp('upn');
  UpLib := NewUp('uplib');
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Templ := IncludeTrailingPathDelimiter(FDir) + 'templ';
  PutHook(Templ + '/hooks', 'case "$PWD" in */lib) exit 1;; esac');
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add('case " $* " in *" ls-files "*" nested "*) exit 128 ;; esac');
    Add('exec "' + Real + '" "$@"');
    SaveToFile(Wrap);
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Wrap, &755));
  Old := GitExe;
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    SetTestVariable('GIT_TEMPLATE_DIR', Templ);
    SetGitExe(Wrap);
    try
      AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    finally
      SetGitExe(Old);
      UnsetTestVariable('GIT_TEMPLATE_DIR');
    end;
    AssertTrue('the hook failed it', Repo.SubmoduleError <> '');
    AssertEquals('no move of the user''s', '', Repo.SubmodulesStale);
    AssertTrue('kept', Repo.SubmodulePending <> '');
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertTrue('nested', FileExists(Clone + '/lib/nested/a.txt'));
    AssertEquals('all done', '', Repo.SubmodulePending);
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the git run between is a shell script');
end;
{$ENDIF}

{ A hook of lib, which a pull added, fails after the checkout, and the
  config cannot be written: both are told of, and once it can be, that the
  hook is not done again. }
procedure TSubmodulesTest.TestHookAndSetUpFail;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Lock, Count, Templates: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Lock := Clone + '/.git/config.lock';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Templates := IncludeTrailingPathDelimiter(FDir) + 'templates';
  PutHook(Templates + PathDelim + 'hooks', 'echo the hook failed >&2; touch "' + Lock +
    '"; exit 1');
  Count := EnvironmentVariable('GIT_CONFIG_COUNT');
  SetTestVariable('GIT_CONFIG_KEY_' + Count, 'init.templateDir');
  SetTestVariable('GIT_CONFIG_VALUE_' + Count, Templates);
  SetTestVariable('GIT_CONFIG_COUNT', IntToStr(StrToInt(Count) + 1));
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    SetTestVariable('GIT_CONFIG_COUNT', Count);
    AssertTrue(Repo.SubmoduleError, Pos('config.lock', Repo.SubmoduleError) > 0);
    AssertTrue(Repo.SubmoduleError, Pos('the hook failed', Repo.SubmoduleError) > 0);
    AssertTrue(SysUtils.DeleteFile(Lock));
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertEquals('told of', 'lib', Repo.SubmodulesNotRedone);
    AssertEquals('set up', UpLib, Trim(Git(Clone, ['config', 'submodule.lib.url'])));
    AssertEquals('and done with', '', Repo.SubmodulePending);
  finally
    SetTestVariable('GIT_CONFIG_COUNT', Count);
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the hook is a shell script');
end;
{$ENDIF}

{ lib is checked out already where a pull adds it, but its URL leads
  nowhere: it is not set up, and stays to be done until it has one. }
procedure TSubmodulesTest.TestCheckedOutWithoutUrl;
var
  UpLib, Super, Clone: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['config', '-f', '.gitmodules', 'submodule.lib.url',
    StringReplace(StringOfChar('.', 60), '.', '../', [rfReplaceAll]) + 'lib']);
  Git(Super, ['commit', '-q', '-a', '-m', 'add lib']);
  Git(FDir, ['clone', '-q', UpLib, Clone + PathDelim + 'lib']);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue('told of', Repo.SubmoduleError <> '');
    AssertEquals('kept', 'lib', PendingSubmodules(Repo.SubmodulePending));
    Git(Clone, ['config', 'submodule.lib.url', UpLib]);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertEquals('done', '', Repo.SubmodulePending);
  finally
    Repo.Free;
  end;
end;

{ The pull records another commit for lib, and a hook of it stages the one
  that is checked out: it stays, and is told of, though the index is as it
  was before; also with another one that did move. }
procedure TSubmodulesTest.TestPutBackInIndex;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Was: string;
  Repo: TGittanRepo;
  Diverged: boolean;
  Round: integer;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'other']);
  Git(Super, ['commit', '-q', '-m', 'add both']);
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', '--recurse-submodules', Super, Clone]);
  Was := HeadOf(Clone + '/lib');
  ForceDirectories(Clone + '/.git/hooks');
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add('git add lib');
    SaveToFile(Clone + '/.git/hooks/post-merge');
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Clone + '/.git/hooks/post-merge', &755));
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    for Round := 1 to 2 do
    begin
      CommitFile(UpLib, 'r' + IntToStr(Round) + '.txt', 'more');
      Git(Super + '/lib', ['pull', '-q']);
      if Round = 2 then
      begin
        Git(Super + '/other', ['pull', '-q']);
        { The index as the commit has it, lib where it was: as a pull
          after the first finds it. }
        Git(Clone + '/lib', ['checkout', '-q', HeadOf(Clone + '/lib')]);
        Git(Clone, ['reset', '-q']);
        Git(Clone, ['submodule', '-q', 'update', 'lib']);
        Was := HeadOf(Clone + '/lib');
      end;
      Git(Super, ['commit', '-q', '-a', '-m', 'move']);
      AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
      AssertEquals('no failure', '', Repo.SubmoduleError);
      AssertEquals('stays', Was, HeadOf(Clone + '/lib'));
      AssertEquals('told of in round ' + IntToStr(Round), 'lib', Repo.SubmodulesStale);
      if Round = 2 then
        AssertEquals('the other moved', HeadOf(UpLib), HeadOf(Clone + '/other'));
    end;
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the hook is a shell script');
end;
{$ENDIF}

{ A hook fails after the checkout of lib, which the pull adds, with the one
  in it still to come: both are noted, and that the hook is not done
  again is told of once the other is there. }
procedure TSubmodulesTest.TestAddedHookKeptBesideNested;
{$IFDEF UNIX}
var
  UpN, UpLib, Super, Clone, Templ: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpN := NewUp('upn');
  UpLib := NewUp('uplib');
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  { Every clone gets the hook, which fails in lib alone. }
  Templ := IncludeTrailingPathDelimiter(FDir) + 'templ';
  PutHook(Templ + '/hooks', 'case "$PWD" in */lib) exit 1;; esac');
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    SetTestVariable('GIT_TEMPLATE_DIR', Templ);
    try
      AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    finally
      UnsetTestVariable('GIT_TEMPLATE_DIR');
    end;
    AssertTrue('the hook failed it', Repo.SubmoduleError <> '');
    AssertEquals('checked out all the same', HeadOf(UpLib), HeadOf(Clone + '/lib'));
    AssertEquals('lib'#0'lib/nested', PendingSubmodules(Repo.SubmodulePending));
    { A try that fails tells of its failure alone, and keeps the hook's. }
    RenameFile(UpN, UpN + '-away');
    AssertFalse(Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertEquals('lib'#0'lib/nested', PendingSubmodules(Repo.SubmodulePending));
    RenameFile(UpN + '-away', UpN);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertTrue('nested', FileExists(Clone + '/lib/nested/a.txt'));
    AssertEquals('told of', 'lib', Repo.SubmodulesNotRedone);
    AssertEquals('all done', '', Repo.SubmodulePending);
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the hook is a shell script');
end;
{$ENDIF}

{ lib is turned off while its commit is fetched: it is neither moved nor
  made active again. }
procedure TSubmodulesTest.TestTurnedOffWhileFetched;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Was: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  MakeClone(UpLib, Super, Clone);
  Was := HeadOf(Clone + '/lib');
  CommitFile(UpLib, 'b.txt', 'second');
  Git(Super + '/lib', ['pull', '-q']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);
  { The pull's own fetch leaves it alone, so Gittan's gets the commit. }
  Git(Clone, ['config', 'fetch.recurseSubmodules', 'false']);
  Git(Clone + '/lib', ['config', 'remote.origin.uploadpack', PutTurnOff(Clone)]);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('no failure', '', Repo.SubmoduleError);
    AssertEquals('not moved', Was, HeadOf(Clone + '/lib'));
    AssertEquals('still off', 'false', Trim(Git(Clone, ['config', 'submodule.lib.active'])));
    AssertEquals('told of', 'lib', Repo.SubmodulesSkipped);
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the script is for Unix');
end;
{$ENDIF}

{ One the pull added, cloned but never checked out, the same. }
procedure TSubmodulesTest.TestAddedTurnedOffWhileFetched;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Lib: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  CommitFile(Super + '/lib', 'b.txt', 'not pushed');
  Git(Super, ['add', 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Lib := Clone + '/lib';
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue('the commit is not there', Repo.SubmoduleError <> '');
    Git(Super + '/lib', ['push', '-q', 'origin', 'HEAD:refs/heads/more']);
    Git(Lib, ['config', 'remote.origin.uploadpack', PutTurnOff(Clone)]);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertEquals('turned off', 'false', Trim(Git(Clone, ['config', 'submodule.lib.active'])));
    AssertFalse('not checked out', FileExists(Lib + '/b.txt'));
    AssertEquals('told of', 'lib', Repo.SubmodulesSkipped);
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the script is for Unix');
end;
{$ENDIF}

{ A hook of lib fails after its checkout as a pull moves it: an update of
  the user's finds nothing to do there, and that the hook is not done
  stays to be told of, which Update of what the pull left does. }
procedure TSubmodulesTest.TestFailedHookKeptAfterUpdate;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Plan: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  MakeClone(UpLib, Super, Clone);
  CommitFile(UpLib, 'b.txt', 'second');
  Git(Super + '/lib', ['pull', '-q']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);
  PutCheckoutHook(Clone, 'lib', 'exit 1');
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    Plan := Repo.SubmodulePending;
    AssertEquals('noted', 'C', Copy(Plan, 1, 1));
    AssertTrue(Repo.Error, Repo.UpdateSubmodules(''));
    AssertEquals('stays', Plan, Repo.PendingAfterUpdate(Plan, ''));
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Plan));
    AssertEquals('told of', 'lib', Repo.SubmodulesNotRedone);
    AssertEquals('and done with', '', Repo.SubmodulePending);
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the hook is a shell script');
end;
{$ENDIF}

{ update=none in the work tree's .gitmodules alone is no word of the
  commit's: lib is not passed over as one git leaves alone, but told of
  and kept for Update. In the config it is the user's. }
procedure TSubmodulesTest.TestPullAddedUpdateNoneEdited;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Hook: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Hook := Clone + '/.git/hooks/post-merge';
  ForceDirectories(ExtractFilePath(Hook));
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add('git config -f .gitmodules submodule.lib.update none');
    SaveToFile(Hook);
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Hook, &755));
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('not passed over', '', Repo.SubmodulesSkipped);
    AssertTrue(Repo.SubmoduleError, Pos('.gitmodules says something else', Repo.SubmoduleError) > 0);
    AssertEquals('kept', 'lib', PendingSubmodules(Repo.SubmodulePending));
    Git(Clone, ['config', 'submodule.lib.update', 'none']);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertEquals('the user''s own', 'lib', Repo.SubmodulesSkipped);
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the hook is a shell script');
end;
{$ENDIF}

{ A relative URL is resolved as git does it, with the commit's update
  setting put into the config too. }
procedure TSubmodulesTest.TestPullAddedRelativeUrl;
var
  UpLib, Super, Clone, Plain: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Plain := IncludeTrailingPathDelimiter(FDir) + 'plain';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['config', '-f', '.gitmodules', 'submodule.lib.url', '../uplib']);
  Git(Super, ['config', '-f', '.gitmodules', 'submodule.lib.update', 'rebase']);
  Git(Super, ['commit', '-q', '-a', '-m', 'add lib']);
  Git(FDir, ['clone', '-q', Super, Plain]);
  Git(Plain, ['submodule', 'init', '-q']);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('', Repo.SubmoduleError);
    AssertTrue('checked out', FileExists(Clone + PathDelim + 'lib' + PathDelim + 'a.txt'));
    AssertEquals('as git has it', Git(Plain, ['config', 'submodule.lib.url']),
      Git(Clone, ['config', 'submodule.lib.url']));
    AssertEquals('rebase', Trim(Git(Clone, ['config', 'submodule.lib.update'])));
  finally
    Repo.Free;
  end;
end;

{ Another commit is recorded for a submodule while its own is fetched:
  the one moved, and the one added and cloned before, stay as they are
  and are told of. }
procedure TSubmodulesTest.TestRecordedWhileFetched;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Lib, Pack, Old: string;
  Repo: TGittanRepo;
  Diverged: boolean;
  Round: integer;
begin
  AllowFileTransport;
  for Round := 1 to 2 do
  begin
    UpLib := NewUp('uplib' + IntToStr(Round));
    Super := NewUp('super' + IntToStr(Round));
    Clone := IncludeTrailingPathDelimiter(FDir) + 'clone' + IntToStr(Round);
    Old := HeadOf(UpLib);
    if Round = 2 then
      Git(FDir, ['clone', '-q', Super, Clone]);
    Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
    if Round = 1 then
    begin
      Git(Super, ['commit', '-q', '-m', 'add lib']);
      Git(FDir, ['clone', '-q', '--recurse-submodules', Super, Clone]);
    end;
    CommitFile(Super + PathDelim + 'lib', 'b.txt', 'not pushed');
    Git(Super, ['add', 'lib']);
    Git(Super, ['commit', '-q', '-m', 'move lib']);
    Lib := Clone + PathDelim + 'lib';
    Pack := IncludeTrailingPathDelimiter(FDir) + 'pack' + IntToStr(Round) + '.sh';
    with TStringList.Create do
    try
      LineBreak := #10;
      Add('#!/bin/sh');
      Add('unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE');
      Add('git -C "' + Clone + '" update-index --cacheinfo 160000,' + Old + ',lib');
      Add('exec git upload-pack "$@"');
      SaveToFile(Pack);
    finally
      Free;
    end;
    AssertEquals(0, FpChmod(Pack, &755));
    Repo := TGittanRepo.Create;
    try
      AssertTrue(Repo.Open(Clone));
      { The pull's own fetch would fail on the commit that is not there. }
      Git(Clone, ['config', 'fetch.recurseSubmodules', 'false']);
      AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
      AssertTrue('the commit is not there', Repo.SubmoduleError <> '');
      Git(Super + PathDelim + 'lib', ['push', '-q', 'origin', 'HEAD:refs/heads/more']);
      Git(Lib, ['config', 'remote.origin.uploadpack', Pack]);
      Repo.ResumeSubmodules(Repo.SubmodulePending);
      AssertFalse('not checked out ' + IntToStr(Round), FileExists(Lib + PathDelim + 'b.txt'));
      AssertEquals('told of ' + IntToStr(Round), 'lib', Repo.SubmodulesStale);
    finally
      Repo.Free;
    end;
  end;
end;
{$ELSE}
begin
  Ignore('the script is for Unix');
end;
{$ENDIF}

{ .gitmodules deleted in the work tree alone: git goes by the index's, so
  the submodule the pull moves, the ones in it and the one it adds are
  updated all the same, and one that cannot be is told of and kept. }
procedure TSubmodulesTest.TestPullModulesFileDeleted;
var
  UpLib, UpNew, Super, Clone: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  UpNew := NewUp('upnew');
  MakeClone(UpLib, Super, Clone);
  CommitFile(UpLib, 'b.txt', 'second');
  Git(Super + PathDelim + 'lib', ['pull', '-q']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);
  AssertTrue(SysUtils.DeleteFile(Clone + PathDelim + '.gitmodules'));
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('', Repo.SubmoduleError);
    AssertTrue('moved', FileExists(Clone + PathDelim + 'lib' + PathDelim + 'b.txt'));
    AssertFalse('still the user''s', FileExists(Clone + PathDelim + '.gitmodules'));
    { A commit that is not pushed. }
    CommitFile(Super + PathDelim + 'lib', 'c.txt', 'third');
    Git(Super, ['commit', '-q', '-a', '-m', 'move lib again']);
    Git(Clone, ['config', 'fetch.recurseSubmodules', 'false']);
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue('told of', Repo.SubmoduleError <> '');
    AssertEquals('kept', 'lib', PendingSubmodules(Repo.SubmodulePending));
    Git(Super + PathDelim + 'lib', ['push', '-q', 'origin', 'HEAD:refs/heads/more']);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertTrue('by Update', FileExists(Clone + PathDelim + 'lib' + PathDelim + 'c.txt'));
    { One added, which the pull itself changes .gitmodules for. }
    Git(Clone, ['checkout', '-q', '--', '.gitmodules']);
    Git(Super, ['submodule', 'add', '-q', UpNew, 'new']);
    Git(Super, ['commit', '-q', '-m', 'add new']);
    Git(UpNew, ['branch', 'other']);
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue('added', FileExists(Clone + PathDelim + 'new' + PathDelim + 'a.txt'));
  finally
    Repo.Free;
  end;
end;

{ The clone of a submodule the pull added fails: what was put into the
  config for it goes, so no later pull takes it for the user's, and a URL
  the user put there stays. }
procedure TSubmodulesTest.TestPullAddedFailsLeavesNoUrl;
var
  UpLib, Late, Super, Clone: string;
  Repo: TGittanRepo;
  Diverged: boolean;

  function Url: string;
  begin
    Result := Trim(Git(Clone, ['config', '--default', 'unset', '--get', 'submodule.lib.url']));
  end;

begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  Late := IncludeTrailingPathDelimiter(FDir) + 'late';
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['config', '-f', '.gitmodules', 'submodule.lib.url', '../late']);
  Git(Super, ['config', '-f', '.gitmodules', 'submodule.lib.update', 'merge']);
  Git(Super, ['commit', '-q', '-a', '-m', 'add lib']);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue('failed', Repo.SubmoduleError <> '');
    AssertEquals('kept', 'lib', PendingSubmodules(Repo.SubmodulePending));
    AssertEquals('no URL left', 'unset', Url);
    AssertEquals('nor a setting', 'unset', Trim(Git(Clone, ['config', '--default', 'unset',
      '--get', 'submodule.lib.update'])));
    Git(Clone, ['config', 'submodule.lib.url', Late + '2']);
    AssertFalse(Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertEquals('the user''s stays', Late + '2', Url);
    Git(Clone, ['config', '--unset', 'submodule.lib.url']);
    Git(FDir, ['clone', '-q', '--bare', UpLib, Late]);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertTrue('checked out', FileExists(Clone + PathDelim + 'lib' + PathDelim + 'a.txt'));
    AssertTrue('and set up', Url <> 'unset');
  finally
    Repo.Free;
  end;
end;

{ lib was cloned and never checked out, as its remote lacks the commit;
  a later pull adds it again from another URL: it is fetched from there,
  and that is its remote. When the commit is not there either, the remote
  is as it was. }
procedure TSubmodulesTest.TestPullAddedElsewhere;
var
  UpLib, Other, Super, Clone, Lib, Was: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Other := IncludeTrailingPathDelimiter(FDir) + 'other';
  Lib := Clone + PathDelim + 'lib';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(FDir, ['clone', '-q', '--bare', UpLib, Other]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  CommitFile(Super + PathDelim + 'lib', 'b.txt', 'not pushed');
  Git(Super, ['add', 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue('the commit is not there', Repo.SubmoduleError <> '');
    AssertTrue('cloned', FileExists(Lib + PathDelim + '.git'));
    Was := Trim(Git(Lib, ['config', 'remote.origin.url']));
    Git(Super, ['revert', '--no-edit', 'HEAD']);
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    Git(Super, ['revert', '--no-edit', 'HEAD']);
    Git(Super, ['config', '-f', '.gitmodules', 'submodule.lib.url', '../other']);
    Git(Super, ['commit', '-q', '-a', '--amend', '--no-edit']);
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue('nor there', Repo.SubmoduleError <> '');
    AssertEquals('as it was', Was, Trim(Git(Lib, ['config', 'remote.origin.url'])));
    Git(Super + PathDelim + 'lib', ['push', '-q', SetDirSeparators(Other),
      'HEAD:refs/heads/more']);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertEquals('all done', '', Repo.SubmodulePending);
    AssertTrue('checked out', FileExists(Lib + PathDelim + 'b.txt'));
    AssertEquals('the new remote', 'other', ExtractFileName(Trim(Git(Lib,
      ['config', 'remote.origin.url']))));
  finally
    Repo.Free;
  end;
end;

{ The user sets another remote in lib while Update Again fetches from the
  URL the pull has for it, and that fails: the user's stays. }
procedure TSubmodulesTest.TestPullAddedElsewhereUserSets;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Lib, Ssh: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  if (GetEnvironmentVariable('GIT_SSH_COMMAND') <> '') or
    (GetEnvironmentVariable('GIT_SSH') <> '') then
    Ignore('the environment names an ssh');
  AllowFileTransport;
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Lib := Clone + '/lib';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  CommitFile(Super + '/lib', 'b.txt', 'not pushed');
  Git(Super, ['add', 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Ssh := IncludeTrailingPathDelimiter(FDir) + 'own.sh';
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add('[ "$1" = -G ] && exit 1');
    Add('unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE');
    Add('git -C "' + Lib + '" config remote.origin.url mine');
    Add('exit 1');
    SaveToFile(Ssh);
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Ssh, &755));
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue('the commit is not there', Repo.SubmoduleError <> '');
    Git(Lib, ['config', 'core.sshCommand', Ssh]);
    Git(Clone, ['config', 'submodule.lib.url', 'gittan.invalid:' + UpLib]);
    AssertFalse('not to be had', Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertEquals('the user''s', 'mine', Trim(Git(Lib, ['config', 'remote.origin.url'])));
    AssertEquals('kept', 'lib', PendingSubmodules(Repo.SubmodulePending));
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the script is for Unix');
end;
{$ENDIF}

{ A hook of the pull stages a submodule that .gitmodules does not name,
  which fails git's status of them all: the pull's own are updated all the
  same, and that one is told of. }
procedure TSubmodulesTest.TestPullHookStagesUnmapped;
{$IFDEF UNIX}
var
  UpLib, Super, Clone: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  MakeClone(UpLib, Super, Clone);
  CommitFile(UpLib, 'b.txt', 'second');
  Git(Super + '/lib', ['pull', '-q']);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'new']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib, add new']);
  ForceDirectories(Clone + '/.git/hooks');
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add('git update-index --add --cacheinfo 160000,' + HeadOf(UpLib) + ',stray');
    SaveToFile(Clone + '/.git/hooks/post-merge');
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Clone + '/.git/hooks/post-merge', &755));
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('', Repo.SubmoduleError);
    AssertTrue('moved', FileExists(Clone + '/lib/b.txt'));
    AssertTrue('added', FileExists(Clone + '/new/b.txt'));
    AssertEquals('told of', 'stray', Repo.SubmodulesStale);
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the hook is a shell script');
end;
{$ENDIF}

{ git passes over a submodule in conflict, so what is checked out in it
  stays, and is not told of. }
procedure TSubmodulesTest.TestNestedMovedInConflict;
var
  UpN, UpLib, Super, Clone, Lib: string;
  Links, Trees: array[0..2] of string;
  Moved: TStringList;
  i: integer;
begin
  AllowFileTransport;
  UpN := NewUp('upn');
  UpLib := NewUp('uplib');
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  MakeClone(UpLib, Super, Clone);
  Lib := Clone + PathDelim + 'lib';
  CommitFile(Lib + PathDelim + 'nested', 'mine.txt', 'mine');
  Links[0] := HeadOf(Lib);
  for i := 1 to 2 do
  begin
    CommitFile(UpLib, 'b.txt', 'new ' + IntToStr(i));
    Links[i] := HeadOf(UpLib);
  end;
  Git(Lib, ['fetch', '-q']);
  Moved := TStringList.Create;
  try
    AssertTrue(NestedMovedSubmodules(Clone, '', Moved));
    AssertEquals('one of its own', 1, Moved.Count);
    { Three trees with a commit each for lib, as a merge has them. }
    for i := 0 to 2 do
    begin
      Git(Clone, ['update-index', '--cacheinfo', '160000,' + Links[i] + ',lib']);
      Trees[i] := Trim(Git(Clone, ['write-tree']));
    end;
    Git(Clone, ['read-tree', '-i', '-m', Trees[0], Trees[2], Trees[1]]);
    AssertTrue(Pos(' 3'#9'lib', Git(Clone, ['ls-files', '-u'])) > 0);
    AssertTrue(NestedMovedSubmodules(Clone, '', Moved));
    AssertEquals('stays', '', Trim(Moved.Text));
  finally
    Moved.Free;
  end;
end;

{ What a pull left is done by an update of the user's only where it took
  the submodule to the pull's commit: one git is told to leave alone, one
  outside the update and one of another checkout stay to be done. }
procedure TSubmodulesTest.TestPendingAfterUpdate;
var
  UpLib, Super, Clone, Plan, Target: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  CommitFile(Super + PathDelim + 'lib', 'b.txt', 'not pushed');
  Git(Super, ['add', 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    Plan := Repo.SubmodulePending;
    AssertEquals('left', 'lib', PendingSubmodules(Plan));
    Git(Super + PathDelim + 'lib', ['push', '-q', 'origin', 'HEAD:refs/heads/more']);
    Git(Clone, ['config', 'submodule.lib.update', 'none']);
    AssertTrue(Repo.Error, Repo.UpdateSubmodules(''));
    AssertEquals('passed over', 'lib', Repo.SubmodulesSkipped);
    AssertEquals('one left alone stays', Plan, Repo.PendingAfterUpdate(Plan, ''));
    Git(Clone, ['config', '--unset', 'submodule.lib.update']);
    AssertTrue(Repo.Error, Repo.UpdateSubmodules('lib'));
    AssertEquals('one updated is done', '', Repo.PendingAfterUpdate(Plan, 'lib'));
    AssertEquals('of all too', '', Repo.PendingAfterUpdate(Plan, ''));
    AssertEquals('outside it', Plan, Repo.PendingAfterUpdate(Plan, 'x'#0'li'));
    Target := HeadOf(UpLib);
    Git(Clone + PathDelim + 'lib', ['checkout', '-q', Target]);
    Git(Clone, ['commit', '-q', '-a', '-m', 'another lib']);
    AssertTrue(Repo.Error, Repo.UpdateSubmodules(''));
    AssertEquals('of another checkout', Plan, Repo.PendingAfterUpdate(Plan, ''));
  finally
    Repo.Free;
  end;
end;

{ Whether git passed any over cannot be read after an update: it is no
  success. Another submodule that .gitmodules does not name does not keep
  that of the one asked for from being read. }
procedure TSubmodulesTest.TestSkippedUnread;
{$IFDEF UNIX}
var
  UpLib, Super, Clone: string;
  Repo: TGittanRepo;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  MakeClone(UpLib, Super, Clone);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    Git(Clone, ['update-index', '--add', '--cacheinfo', '160000,' + HeadOf(UpLib) + ',stray']);
    AssertTrue(Repo.Error, Repo.UpdateSubmodules('lib'));
    Git(Clone, ['update-index', '--force-remove', 'stray']);
    CommitFile(UpLib, 'b.txt', 'second');
    Git(Clone + '/lib', ['fetch', '-q']);
    Git(Clone, ['update-index', '--cacheinfo', '160000,' + HeadOf(UpLib) + ',lib']);
    PutCheckoutHook(Clone, 'lib', 'echo "[broken" > "' + Clone + '/.gitmodules"');
    AssertFalse('not known', Repo.UpdateSubmodules('lib'));
    AssertTrue('says why', Repo.Error <> '');
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the hook is a shell script');
end;
{$ENDIF}

{ The commit a pull moves lib to is fetched with the ssh its own config
  names. }
procedure TSubmodulesTest.TestFetchBySubmodulesSsh;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Ssh: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  if (GetEnvironmentVariable('GIT_SSH_COMMAND') <> '') or
    (GetEnvironmentVariable('GIT_SSH') <> '') then
    Ignore('the environment names an ssh');
  AllowFileTransport;
  UpLib := NewUp('uplib');
  MakeClone(UpLib, Super, Clone);
  CommitFile(UpLib, 'b.txt', 'second');
  Git(Super + '/lib', ['pull', '-q']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);
  Ssh := IncludeTrailingPathDelimiter(FDir) + 'own.sh';
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add('[ "$1" = -G ] && exit 1');
    Add('for a; do last=$a; done');
    Add('touch "' + FDir + '/used"');
    Add('eval "$last"');
    SaveToFile(Ssh);
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Ssh, &755));
  { git's own fetch into it as it pulls goes by the config of the
    repository around it. }
  Git(Clone, ['config', 'fetch.recurseSubmodules', 'false']);
  Git(Clone + '/lib', ['config', 'core.sshCommand', Ssh]);
  Git(Clone + '/lib', ['config', 'remote.origin.url', 'gittan.invalid:' + UpLib]);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('', Repo.SubmoduleError);
    AssertTrue('by its own ssh', FileExists(IncludeTrailingPathDelimiter(FDir) + 'used'));
    AssertTrue('moved', FileExists(Clone + '/lib/b.txt'));
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the script is for Unix');
end;
{$ENDIF}

{ What is checked out in a submodule cannot be read after its update went
  well: that is told of, and not that the settings leave it alone. }
procedure TSubmodulesTest.TestHeadUnread;
{$IFDEF UNIX}
var
  UpLib, Super, Clone, Head: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  MakeClone(UpLib, Super, Clone);
  CommitFile(UpLib, 'b.txt', 'second');
  Git(Super + '/lib', ['pull', '-q']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);
  Head := Clone + '/.git/modules/lib/HEAD';
  PutCheckoutHook(Clone, 'lib', 'mv "' + Head + '" "' + Head + '.gone"');
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue('gone', FileExists(Head + '.gone'));
    AssertEquals('not by the settings', '', Repo.SubmodulesSkipped);
    AssertTrue(Repo.SubmoduleError, Pos('could not read what is checked out', Repo.SubmoduleError) > 0);
    AssertEquals('kept', 'lib', PendingSubmodules(Repo.SubmodulePending));
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the hook is a shell script');
end;
{$ENDIF}

{ The pull's hook stages a submodule of its own beside the one the pull
  adds: it is no work of the pull's, and holds up none. }
procedure TSubmodulesTest.TestPullHookStagesAnother;
{$IFDEF UNIX}
var
  UpLib, Super, Clone: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  ForceDirectories(Clone + '/.git/hooks');
  with TStringList.Create do
  try
    LineBreak := #10;
    Add('#!/bin/sh');
    Add('git config -f .gitmodules submodule.extra.path extra');
    Add('git config -f .gitmodules submodule.extra.url "' + UpLib + '"');
    Add('git update-index --add --cacheinfo 160000,' + HeadOf(UpLib) + ',extra');
    SaveToFile(Clone + '/.git/hooks/post-merge');
  finally
    Free;
  end;
  AssertEquals(0, FpChmod(Clone + '/.git/hooks/post-merge', &755));
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('', Repo.SubmoduleError);
    AssertTrue('the pull''s', FileExists(Clone + '/lib/a.txt'));
    AssertEquals('told of', 'extra', Repo.SubmodulesStale);
    AssertFalse('left', FileExists(Clone + '/extra/a.txt'));
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the hook is a shell script');
end;
{$ENDIF}

{ The pull went through and its autostash came back in conflict, in a
  file and in .gitmodules: the submodule moved and the one added are
  noted, and updated once that is resolved. }
procedure TSubmodulesTest.TestPullStashClashKeepsPlan;
var
  UpLib, UpNew, Super, Clone, Msg: string;
  Repo: TGittanRepo;
  Diverged: boolean;
  Name, Case_: string;
  Mode: TGittanPullMode;
begin
  AllowFileTransport;
  { A merge has an autostash when the config says so. }
  for Case_ in TStringArray.Create('a.txt', '.gitmodules', '+a.txt') do
  begin
    Name := Case_;
    Mode := pmRebase;
    if Name[1] = '+' then
    begin
      Delete(Name, 1, 1);
      Mode := pmMerge;
    end;
    UpLib := NewUp('uplib' + Case_);
    UpNew := NewUp('upnew' + Case_);
    Super := NewUp('super' + Case_);
    Clone := IncludeTrailingPathDelimiter(FDir) + 'clone' + Case_;
    Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
    Git(Super, ['commit', '-q', '-m', 'add lib']);
    Git(FDir, ['clone', '-q', '--recurse-submodules', Super, Clone]);
    Git(Clone, ['config', 'merge.autostash', 'true']);
    CommitFile(UpLib, 'b.txt', 'second');
    Git(Super + PathDelim + 'lib', ['pull', '-q']);
    Git(Super, ['submodule', 'add', '-q', UpNew, 'new']);
    CommitFile(Super, 'a.txt', 'theirs');
    with TStringList.Create do
    try
      LoadFromFile(Clone + PathDelim + Name);
      Add('# mine');
      SaveToFile(Clone + PathDelim + Name);
    finally
      Free;
    end;
    Repo := TGittanRepo.Create;
    try
      AssertTrue(Repo.Open(Clone));
      AssertFalse(Name + ': in conflict', Repo.Pull(Mode, Diverged));
      Msg := Repo.Error;
      AssertEquals(Name, StashClashMessage, Msg);
      AssertFalse(Diverged);
      AssertEquals(Name + ': the pull is done', HeadOf(Super), HeadOf(Clone));
      AssertTrue(Name + ': said', Repo.SubmoduleError <> '');
      AssertTrue(Name + ': both kept, not ' + PendingSubmodules(Repo.SubmodulePending),
        (PendingSubmodules(Repo.SubmodulePending) = 'new'#0'lib') or
        (PendingSubmodules(Repo.SubmodulePending) = 'lib'#0'new'));
      AssertFalse(Name + ': waits', FileExists(Clone + PathDelim + 'new' + PathDelim + 'a.txt'));
      Git(Clone, ['checkout', '-q', 'HEAD', '--', Name]);
      AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
      AssertEquals(Name + ': none left', '', Repo.SubmodulesStale);
      AssertTrue(Name + ': added', FileExists(Clone + PathDelim + 'new' + PathDelim + 'a.txt'));
      AssertTrue(Name + ': moved', FileExists(Clone + PathDelim + 'lib' + PathDelim + 'b.txt'));
    finally
      Repo.Free;
    end;
  end;
end;

{ submodule.active as patterns: one the pull added that they leave out
  is left as an inactive one is, and one they take in is updated. }
procedure TSubmodulesTest.TestPullAddedActivePattern;
var
  UpLib, UpOther, Super, Clone: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpLib := NewUp('uplib');
  UpOther := NewUp('upother');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['submodule', 'add', '-q', UpOther, 'other']);
  Git(Super, ['commit', '-q', '-m', 'add lib and other']);
  Git(Clone, ['config', 'submodule.active', 'oth*']);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('no failure', '', Repo.SubmoduleError);
    AssertEquals('told of', 'lib', Repo.SubmodulesSkipped);
    AssertFalse('not checked out', FileExists(Clone + PathDelim + 'lib' + PathDelim + 'a.txt'));
    AssertTrue('the other is', FileExists(Clone + PathDelim + 'other' + PathDelim + 'a.txt'));
  finally
    Repo.Free;
  end;
end;

{ A submodule the pull added whose checkout hook stages another commit
  for the one in it and fails: what is left is not that commit, which the
  pull never recorded, but is told of as recorded since. }
procedure TSubmodulesTest.TestPullAddedHookStages;
{$IFDEF UNIX}
var
  UpN, UpLib, Super, Clone, Lib, Staged, Count, Templates: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  UpN := NewUp('upn');
  UpLib := NewUp('uplib');
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  CommitFile(UpN, 'a.txt', 'second');
  Staged := HeadOf(UpN);
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Lib := Clone + PathDelim + 'lib';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  { The hook comes with the clone of lib, from the templates. }
  Templates := IncludeTrailingPathDelimiter(FDir) + 'templates';
  PutHook(Templates + PathDelim + 'hooks', 'if [ -f .gitmodules ]; then git update-index ' +
    '--cacheinfo 160000,' + Staged + ',nested; exit 1; fi');
  Count := EnvironmentVariable('GIT_CONFIG_COUNT');
  SetTestVariable('GIT_CONFIG_KEY_' + Count, 'init.templateDir');
  SetTestVariable('GIT_CONFIG_VALUE_' + Count, Templates);
  SetTestVariable('GIT_CONFIG_COUNT', IntToStr(StrToInt(Count) + 1));
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    SetTestVariable('GIT_CONFIG_COUNT', Count);
    AssertTrue('the hook failed it', Repo.SubmoduleError <> '');
    AssertTrue('staged', Pos(Staged, Git(Lib, ['ls-files', '-s', 'nested'])) > 0);
    AssertEquals('not the pull''s', 'lib', PendingSubmodules(Repo.SubmodulePending));
    AssertEquals('told of', 'lib/nested', Repo.SubmodulesStale);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertFalse('left', FileExists(Lib + PathDelim + 'nested' + PathDelim + 'a.txt'));
  finally
    SetTestVariable('GIT_CONFIG_COUNT', Count);
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('the script is for Unix');
end;
{$ENDIF}

{ An added one that is checked out is looked into at the commit it is at:
  another commit staged in it since is not what the pull left to do. One
  the user took to another commit is said to be left. }
procedure TSubmodulesTest.TestResumeBoundToCommit;
var
  UpN, UpLib, Super, Clone, Lib, Wanted, Pending, Old: string;
  Repo: TGittanRepo;
begin
  AllowFileTransport;
  UpN := NewUp('upn');
  UpLib := NewUp('uplib');
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  Wanted := HeadOf(UpN);
  MakeClone(UpLib, Super, Clone);
  Lib := Clone + PathDelim + 'lib';
  Git(Lib, ['submodule', 'deinit', '-q', '-f', 'nested']);
  Pending := 'A'#0#0'lib'#0#0 + HeadOf(Lib) + #0 + SubmoduleIdentity(Clone, 'lib') + #0;
  CommitFile(UpN, 'a.txt', 'second');
  Git(Lib, ['update-index', '--cacheinfo', '160000,' + HeadOf(UpN) + ',nested']);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    { Another submodule at the same path with the same commit. }
    Git(Clone, ['config', '-f', '.gitmodules', 'submodule.lib.url', UpLib + '-elsewhere']);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Pending));
    AssertEquals('another URL', 'lib', Repo.SubmodulesStale);
    Git(Clone, ['checkout', '-q', '--', '.gitmodules']);
    { A commit staged for it that the commit checked out does not record. }
    Old := HeadOf(Super);
    Git(Clone, ['update-index', '--cacheinfo', '160000,' + Old + ',lib']);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules('A'#0#0'lib'#0#0 + Old + #0 +
      SubmoduleIdentity(Clone, 'lib') + #0));
    AssertEquals('not in the checkout', 'lib', Repo.SubmodulesStale);
    Git(Clone, ['reset', '-q']);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Pending));
    AssertEquals('another is recorded', 'lib/nested', Repo.SubmodulesStale);
    AssertFalse('left', FileExists(Lib + PathDelim + 'nested' + PathDelim + 'a.txt'));
    Git(Lib, ['reset', '-q']);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Pending));
    AssertEquals('', Repo.SubmodulesStale);
    AssertEquals(Wanted, HeadOf(Lib + PathDelim + 'nested'));
    CommitFile(Lib, 'mine.txt', 'mine');
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Pending));
    AssertEquals('the user''s by now', 'lib', Repo.SubmodulesStale);
    AssertTrue('kept', FileExists(Lib + PathDelim + 'mine.txt'));
  finally
    Repo.Free;
  end;
end;

{ While a, which a pull added, is checked out, the user checks out b, the
  next one, and commits there, and stages another commit for c: both
  stay. }
procedure TSubmodulesTest.TestPullAddedTakenMeanwhile;
var
  Up, Super, Clone, Old, Templates: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Up := NewUp('up');
  Old := HeadOf(Up);
  CommitFile(Up, 'a.txt', 'second');
  Super := NewUp('super');
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', Up, 'a']);
  Git(Super, ['submodule', 'add', '-q', Up, 'b']);
  Git(Super, ['submodule', 'add', '-q', Up, 'c']);
  Git(Super, ['submodule', 'add', '-q', Up, 'd']);
  Git(Super, ['commit', '-q', '-m', 'add four']);
  { a has no hooks before it is cloned, but for a template's. }
  Templates := IncludeTrailingPathDelimiter(FDir) + 'templates';
  PutHook(Templates + PathDelim + 'hooks',
    'case "$(pwd)" in */a) ;; *) exit 0;; esac; ' +
    'unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX; cd .. && ' +
    'git update-index --cacheinfo 160000,' + Old + ',c && ' +
    'git submodule update -q --init b && cd b && ' +
    'git -c user.name=T -c user.email=t@example.invalid commit -q --allow-empty -m mine');
  SetTestVariable('GIT_TEMPLATE_DIR', Templates);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('no failure', '', Repo.SubmoduleError);
    AssertEquals('a', HeadOf(Up), HeadOf(Clone + PathDelim + 'a'));
    AssertEquals('the user''s commit kept', 'mine',
      Trim(Git(Clone + PathDelim + 'b', ['log', '-1', '--format=%s'])));
    AssertFalse('c left', FileExists(Clone + PathDelim + 'c' + PathDelim + 'a.txt'));
    AssertEquals('told of', 'b'#0'c', Repo.SubmodulesStale);
    AssertEquals('d', HeadOf(Up), HeadOf(Clone + PathDelim + 'd'));
    AssertEquals('nothing left', '', Repo.SubmodulePending);
  finally
    Repo.Free;
    UnsetTestVariable('GIT_TEMPLATE_DIR');
  end;
end;

{ lib only goes forward, to a commit with the same nested, but an older
  one is staged for nested in it: the checkout keeps that, and the update
  takes nested back to it. }
procedure TSubmodulesTest.TestNestedStaged;
var
  UpN, UpLib, Super, Clone, Lib, Older, Newer: string;
  Moved: TStringList;
begin
  AllowFileTransport;
  UpN := NewUp('upn');
  Older := HeadOf(UpN);
  CommitFile(UpN, 'a.txt', 'second');
  Newer := HeadOf(UpN);
  UpLib := NewUp('uplib');
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  MakeClone(UpLib, Super, Clone);
  Lib := Clone + PathDelim + 'lib';
  CommitFile(UpLib, 'b.txt', 'another file');
  Git(Lib, ['fetch', '-q']);
  Git(Clone, ['update-index', '--cacheinfo', '160000,' + HeadOf(UpLib) + ',lib']);
  Moved := TStringList.Create;
  try
    AssertTrue('looked through', NestedMovedSubmodules(Clone, '', Moved));
    AssertEquals('none goes back', '', Trim(Moved.Text));
    Git(Lib, ['update-index', '--cacheinfo', '160000,' + Older + ',nested']);
    AssertTrue('looked through too', NestedMovedSubmodules(Clone, '', Moved));
    AssertEquals('lib/nested=' + Newer, Trim(Moved.Text));
    { As git has it. }
    Git(Clone, ['submodule', 'update', '-q', '--init', '--recursive']);
    AssertEquals('lib went forward', HeadOf(UpLib), HeadOf(Lib));
    AssertEquals('nested went back', Older, HeadOf(Lib + PathDelim + 'nested'));
  finally
    Moved.Free;
  end;
end;

{ A nested gitlink staged as removed is not moved by the update, though
  the commit lib goes to has it: its checkout is not told. }
procedure TSubmodulesTest.TestNestedStagedRemoved;
var
  UpN, UpLib, Super, Clone, Lib, Nested, Mine: string;
  Moved: TStringList;
begin
  AllowFileTransport;
  UpN := NewUp('upn');
  UpLib := NewUp('uplib');
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  MakeClone(UpLib, Super, Clone);
  Lib := Clone + PathDelim + 'lib';
  Nested := Lib + PathDelim + 'nested';
  CommitFile(Nested, 'c.txt', 'mine');
  Mine := HeadOf(Nested);
  CommitFile(UpLib, 'b.txt', 'another file');
  Git(Lib, ['fetch', '-q']);
  Git(Clone, ['update-index', '--cacheinfo', '160000,' + HeadOf(UpLib) + ',lib']);
  Moved := TStringList.Create;
  try
    AssertTrue(NestedMovedSubmodules(Clone, '', Moved));
    AssertEquals('kept, then', 'lib/nested=' + Mine, Trim(Moved.Text));
    Git(Lib, ['rm', '-q', '--cached', 'nested']);
    AssertTrue(NestedMovedSubmodules(Clone, '', Moved));
    AssertEquals('removed', '', Trim(Moved.Text));
    { As git has it. }
    Git(Clone, ['submodule', 'update', '-q', '--init', '--recursive']);
    AssertEquals('lib went forward', HeadOf(UpLib), HeadOf(Lib));
    AssertEquals('nested stayed', Mine, HeadOf(Nested));
  finally
    Moved.Free;
  end;
end;

{ Whether git leaves nested alone is of the commit lib goes to: one that
  sets update=checkout where it was none moves its checkout. }
procedure TSubmodulesTest.TestNestedTargetUpdate;
var
  UpN, UpLib, Super, Clone, Lib, Nested, Mine: string;
  Moved: TStringList;
begin
  AllowFileTransport;
  UpN := NewUp('upn');
  UpLib := NewUp('uplib');
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['config', '-f', '.gitmodules', 'submodule.nested.update', 'none']);
  Git(UpLib, ['commit', '-q', '-am', 'add nested']);
  MakeClone(UpLib, Super, Clone);
  Lib := Clone + PathDelim + 'lib';
  Nested := Lib + PathDelim + 'nested';
  { Checked out though none, and no setting of the config's: the one of
    .gitmodules counts. }
  Git(Lib, ['submodule', 'update', '-q', '--init', '--checkout', 'nested']);
  Git(Lib, ['config', '--unset', 'submodule.nested.update']);
  CommitFile(Nested, 'c.txt', 'mine');
  Mine := HeadOf(Nested);
  Moved := TStringList.Create;
  try
    { A commit that keeps none. }
    CommitFile(UpLib, 'b.txt', 'another file');
    Git(Lib, ['fetch', '-q']);
    Git(Clone, ['update-index', '--cacheinfo', '160000,' + HeadOf(UpLib) + ',lib']);
    AssertTrue(NestedMovedSubmodules(Clone, '', Moved));
    AssertEquals('still none', '', Trim(Moved.Text));
    Git(UpLib, ['config', '-f', '.gitmodules', 'submodule.nested.update', 'checkout']);
    Git(UpLib, ['commit', '-q', '-am', 'update nested']);
    Git(Lib, ['fetch', '-q']);
    Git(Clone, ['update-index', '--cacheinfo', '160000,' + HeadOf(UpLib) + ',lib']);
    AssertTrue(NestedMovedSubmodules(Clone, '', Moved));
    AssertEquals('checkout now', 'lib/nested=' + Mine, Trim(Moved.Text));
    { One the config sets is what git goes by. }
    Git(Lib, ['config', 'submodule.nested.update', 'none']);
    AssertTrue(NestedMovedSubmodules(Clone, '', Moved));
    AssertEquals('the config''s', '', Trim(Moved.Text));
    Git(Lib, ['config', '--unset', 'submodule.nested.update']);
    { A .gitmodules changed in lib besides: not told. }
    with TStringList.Create do
    try
      LoadFromFile(Lib + PathDelim + '.gitmodules');
      Add('# mine');
      SaveToFile(Lib + PathDelim + '.gitmodules');
    finally
      Free;
    end;
    AssertFalse('not told', NestedMovedSubmodules(Clone, '', Moved));
    Git(Lib, ['checkout', '-q', '--', '.gitmodules']);
    { As git has it. }
    Git(Clone, ['submodule', 'update', '-q', '--init', '--recursive']);
    AssertEquals('lib went forward', HeadOf(UpLib), HeadOf(Lib));
    AssertFalse('nested moved', Mine = HeadOf(Nested));
  finally
    Moved.Free;
  end;
end;

{ Added lib fails beside a Lib that was never initialized: only lib is
  left to do. }
procedure TSubmodulesTest.TestPullAddedOtherCase;
var
  Up, UpGone, Super, Clone: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  ForceDirectories(IncludeTrailingPathDelimiter(FDir) + 'Probe');
  if DirectoryExists(IncludeTrailingPathDelimiter(FDir) + 'probe') then
    Ignore('lib and Lib are one folder here');
  AllowFileTransport;
  Up := NewUp('up');
  UpGone := NewUp('upgone');
  Super := IncludeTrailingPathDelimiter(FDir) + 'super';
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  ForceDirectories(Super);
  Git(Super, ['init', '-q']);
  Git(Super, ['submodule', 'add', '-q', Up, 'Lib']);
  Git(Super, ['commit', '-q', '-m', 'add Lib']);
  Git(FDir, ['clone', '-q', Super, Clone]);
  Git(Super, ['submodule', 'add', '-q', UpGone, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  AssertTrue('its remote gone', RenameFile(UpGone, UpGone + '-away'));
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('lib', PendingSubmodules(Repo.SubmodulePending));
  finally
    Repo.Free;
  end;
end;

{ Paths with a line break: a and b\nc for a\nb and c are others, though
  their lines are the same. }
procedure TSubmodulesTest.TestPullLineBreakPaths;
{$IFDEF UNIX}
var
  Up, Super, Clone: string;
  Repo: TGittanRepo;
  Diverged: boolean;
begin
  AllowFileTransport;
  Up := NewUp('up');
  Super := IncludeTrailingPathDelimiter(FDir) + 'super';
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  ForceDirectories(Super);
  Git(Super, ['init', '-q']);
  Git(Super, ['submodule', 'add', '-q', '--name', 'one', Up, 'a']);
  Git(Super, ['submodule', 'add', '-q', '--name', 'two', Up, 'b'#10'c']);
  Git(Super, ['commit', '-q', '-m', 'add both']);
  Git(FDir, ['clone', '-q', '--recurse-submodules', Super, Clone]);
  Git(Super, ['mv', 'a', 'a'#10'b']);
  Git(Super, ['mv', 'b'#10'c', 'c']);
  Git(Super, ['commit', '-q', '-m', 'rename both']);
  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals(Repo.SubmoduleError, '', Repo.SubmoduleError);
    AssertTrue('c', FileExists(Clone + '/c/a.txt'));
    AssertTrue('a and b', FileExists(Clone + '/a'#10'b/a.txt'));
  finally
    Repo.Free;
  end;
end;
{$ELSE}
begin
  Ignore('no name has a line break on Windows');
end;
{$ENDIF}

procedure TSubmodulesTest.TestParseConfig;
var
  List: TGittanSubmodules;
begin
  ParseSubmoduleConfig('submodule.vendor/a.path'#10'vendor/a'#0 +
    'submodule.vendor/a.url'#10'https://example.com/a.git'#0 +
    'submodule.b.c.path'#10'lib/b c'#0 +
    'submodule.b.c.url'#10'../b.git'#0 +
    'submodule.b.c.branch'#10'main'#0 +
    'submodule.nopath.url'#10'x'#0, List);
  AssertEquals(2, Length(List));
  AssertEquals('vendor/a', List[0].Name);
  AssertEquals('vendor/a', List[0].Path);
  AssertEquals('https://example.com/a.git', List[0].Url);
  AssertEquals('', List[0].Branch);
  AssertEquals('b.c', List[1].Name);
  AssertEquals('lib/b c', List[1].Path);
  AssertEquals('../b.git', List[1].Url);
  AssertEquals('main', List[1].Branch);
end;

procedure TSubmodulesTest.TestIndexEntries;
var
  List: TGittanSubmodules;
begin
  SetLength(List, 2);
  List[0] := Default(TGittanSubmodule);
  List[0].Path := 'vendor/a';
  List[1] := Default(TGittanSubmodule);
  List[1].Path := 'b c';
  ApplyIndexEntries('100644 1111111111111111111111111111111111111111 0'#9'README'#0 +
    '160000 2222222222222222222222222222222222222222 0'#9'vendor/a'#0 +
    '160000 3333333333333333333333333333333333333333 1'#9'b c'#0 +
    '160000 4444444444444444444444444444444444444444 2'#9'b c'#0 +
    '160000 5555555555555555555555555555555555555555 3'#9'b c'#0, List);
  AssertEquals('2222222222222222222222222222222222222222', List[0].Recorded);
  AssertFalse(List[0].Conflict);
  AssertEquals('4444444444444444444444444444444444444444', List[1].Recorded);
  AssertTrue(List[1].Conflict);
end;

procedure TSubmodulesTest.TestRemoteRef;
begin
  AssertEquals('HEAD', SubmoduleRemoteRef('', 'main'));
  AssertEquals('refs/heads/dev', SubmoduleRemoteRef('dev', 'main'));
  AssertEquals('refs/heads/main', SubmoduleRemoteRef('.', 'main'));
  AssertEquals('HEAD', SubmoduleRemoteRef('.', ''));
end;

procedure TSubmodulesTest.TestLsRemote;
const
  Output = 'aaaa'#9'HEAD'#10'bbbb'#9'refs/remotes/origin/HEAD'#10 +
    'cccc'#9'refs/heads/main'#10;
begin
  AssertEquals('aaaa', ParseLsRemote(Output, 'HEAD'));
  AssertEquals('cccc', ParseLsRemote(Output, 'refs/heads/main'));
  AssertEquals('', ParseLsRemote(Output, 'refs/heads/dev'));
end;

procedure TSubmodulesTest.TestResolveUrl;
begin
  AssertEquals('https://github.com/o/x.git',
    ResolveSubmoduleUrl('https://github.com/o/r.git', '../x.git'));
  AssertEquals('https://github.com/o/r.git/x',
    ResolveSubmoduleUrl('https://github.com/o/r.git/', './x'));
  AssertEquals('https://github.com/p/x.git',
    ResolveSubmoduleUrl('https://github.com/o/r.git', '../../p/x.git'));
  AssertEquals('git@github.com:o/x.git',
    ResolveSubmoduleUrl('git@github.com:o/r.git', '../x.git'));
  AssertEquals('git@host:x.git', ResolveSubmoduleUrl('git@host:r.git', '../x.git'));
  AssertEquals('https://example.com/a.git',
    ResolveSubmoduleUrl('https://github.com/o/r.git', 'https://example.com/a.git'));
  { As git resolves them against a folder. }
  AssertEquals('/srv/x', ResolveSubmoduleUrl('/srv/a:b', '../x'));
  AssertEquals('/x', ResolveSubmoduleUrl('/srv/a:b', '../../x/'));
  AssertEquals('x', ResolveSubmoduleUrl('origin', '../x'));
  AssertEquals('../x', ResolveSubmoduleUrl('../origin', '../x'));
  AssertEquals('https://x', ResolveSubmoduleUrl('https://host/o/r.git', '../../../x'));
  AssertEquals('one slash goes', '/a/b/x', ResolveSubmoduleUrl('/a/b//', '../x'));
  AssertEquals('no part left', '', ResolveSubmoduleUrl('origin', '../../../x'));
end;

procedure TSubmodulesTest.TestParseLog;
var
  Commits: TGittanSubmoduleCommits;
begin
  ParseSubmoduleLog('abcdef'#31'abc'#31'2026-10-01'#31'Ann Author'#31'Fix: a | b'#10 +
    'broken line'#10, Commits);
  AssertEquals(1, Length(Commits));
  AssertEquals('abcdef', Commits[0].Hash);
  AssertEquals('abc', Commits[0].Short);
  AssertEquals('2026-10-01', Commits[0].Date);
  AssertEquals('Ann Author', Commits[0].Author);
  AssertEquals('Fix: a | b', Commits[0].Subject);  { A field that starts with a quote is not a quoted one. }
  ParseSubmoduleLog('abcdef'#31'abc'#31'2026-10-01'#31'"Ann" A'#31'"Quoted" thing here'#10,
    Commits);
  AssertEquals(1, Length(Commits));
  AssertEquals('"Ann" A', Commits[0].Author);
  AssertEquals('"Quoted" thing here', Commits[0].Subject);
end;

procedure TSubmodulesTest.TestNoSubmodules;
var
  List: TGittanSubmodules;
  Err: string;
begin
  Git(FDir, ['init', '-q']);
  AssertTrue(ListSubmodules(FDir, List, Err));
  AssertEquals(0, Length(List));
  { An empty .gitmodules is no submodules either. }
  with TStringList.Create do
  try
    SaveToFile(IncludeTrailingPathDelimiter(FDir) + SubmodulesFile);
  finally
    Free;
  end;
  AssertTrue(ListSubmodules(FDir, List, Err));
  AssertEquals(0, Length(List));
end;

{ An upstream repository, a repository with it as the submodule "lib",
  then new commits upstream: first unknown to the submodule, then
  fetched. }
procedure TSubmodulesTest.TestCheck;
var
  Up, Super, First, Lib: string;
  List: TGittanSubmodules;
  Err: string;
  Info: TGittanSubmoduleInfo;
begin
  Up := IncludeTrailingPathDelimiter(FDir) + 'up';
  Super := IncludeTrailingPathDelimiter(FDir) + 'super';
  ForceDirectories(Up);
  ForceDirectories(Super);
  Git(Up, ['init', '-q']);
  CommitFile(Up, 'a.txt', 'first');
  First := Trim(Git(Up, ['rev-parse', 'HEAD']));
  Git(Super, ['init', '-q']);
  Git(Super, ['submodule', 'add', '-q', Up, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);

  AssertTrue(Err, ListSubmodules(Super, List, Err));
  AssertEquals(1, Length(List));
  AssertEquals('lib', List[0].Path);
  AssertEquals(Up, List[0].Url);
  AssertEquals(First, List[0].Recorded);

  Info := CheckSubmodule(Super, List[0], '');
  AssertTrue(Info.Error, Info.State = smUpToDate);
  AssertTrue(Info.Initialized);
  AssertEquals(First, Info.CheckedOut);
  AssertEquals(First, Info.Tip);
  AssertEquals('first', Info.Recorded.Subject);

  CommitFile(Up, 'a.txt', 'second');
  CommitFile(Up, 'a.txt', 'third');
  Info := CheckSubmodule(Super, List[0], '');
  AssertTrue(Info.State = smNotFetched);
  AssertEquals(Trim(Git(Up, ['rev-parse', 'HEAD'])), Info.Tip);
  AssertEquals(-1, Info.Behind);

  Git(IncludeTrailingPathDelimiter(Super) + 'lib', ['fetch', '-q']);
  Info := CheckSubmodule(Super, List[0], '');
  AssertTrue(Info.State = smBehind);
  AssertEquals(2, Info.Behind);
  AssertEquals(0, Info.Ahead);
  AssertEquals(2, Length(Info.Incoming));
  AssertEquals('third', Info.Incoming[0].Subject);
  AssertEquals('second', Info.Incoming[1].Subject);
  AssertEquals('third', Info.TipCommit.Subject);
  AssertEquals(0, Length(Info.Outgoing));

  { A recorded commit past the remote's: listed as not on the remote,
    with the branches that have it once one does. }
  Lib := IncludeTrailingPathDelimiter(Super) + 'lib';
  Git(Lib, ['checkout', '-q', Info.Tip]);
  CommitFile(Lib, 'a.txt', 'fourth');
  List[0].Recorded := Trim(Git(Lib, ['rev-parse', 'HEAD']));
  Info := CheckSubmodule(Super, List[0], '');
  AssertTrue(Info.State = smAhead);
  AssertEquals(1, Info.Ahead);
  AssertEquals(0, Info.Behind);
  AssertEquals(1, Length(Info.Outgoing));
  AssertEquals('fourth', Info.Outgoing[0].Subject);
  AssertEquals('third', Info.TipCommit.Subject);
  AssertEquals(0, Length(Info.Holding));
  Git(Lib, ['push', '-q', 'origin', 'HEAD:refs/heads/side']);
  Git(Lib, ['fetch', '-q']);
  Info := CheckSubmodule(Super, List[0], '');
  AssertEquals(1, Length(Info.Holding));
  AssertEquals('origin/side', Info.Holding[0]);

  { A branch the remote does not have. }
  List[0].Branch := 'nope';
  Info := CheckSubmodule(Super, List[0], '');
  AssertTrue(Info.State = smFailed);
  AssertTrue(Info.Error <> '');
end;

{ A clone without --recursive has the submodule listed but not checked
  out: the remote is asked by the URL .gitmodules gives. }
procedure TSubmodulesTest.TestCheckNotInitialized;
var
  Up, Super, Clone: string;
  List: TGittanSubmodules;
  Err: string;
  Info: TGittanSubmoduleInfo;
begin
  Up := IncludeTrailingPathDelimiter(FDir) + 'up';
  Super := IncludeTrailingPathDelimiter(FDir) + 'super';
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  ForceDirectories(Up);
  ForceDirectories(Super);
  Git(Up, ['init', '-q']);
  CommitFile(Up, 'a.txt', 'first');
  Git(Super, ['init', '-q']);
  Git(Super, ['submodule', 'add', '-q', Up, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Git(FDir, ['clone', '-q', Super, Clone]);

  AssertTrue(Err, ListSubmodules(Clone, List, Err));
  AssertEquals(1, Length(List));
  Info := CheckSubmodule(Clone, List[0], '');
  AssertFalse(Info.Initialized);
  AssertEquals('', Info.CheckedOut);
  AssertTrue(Info.Error, Info.State = smUpToDate);

  CommitFile(Up, 'a.txt', 'second');
  Info := CheckSubmodule(Clone, List[0], '');
  AssertTrue(Info.State = smNotFetched);
end;

procedure TSubmodulesTest.TestParseGitlink;
begin
  AssertEquals('2222222222222222222222222222222222222222',
    ParseGitlink('160000 commit 2222222222222222222222222222222222222222'#9'vendor/a'#0));
  AssertEquals('', ParseGitlink('100644 blob 1111111111111111111111111111111111111111'#9'a'#0));
  AssertEquals('', ParseGitlink(''));
end;

{ The submodule checked out at a newer commit than HEAD records, then at
  an older one, then staged, then between two commits of the
  repository. }
procedure TSubmodulesTest.TestCompare;
var
  Up, Super, Lib, First, Third: string;
  List: TGittanSubmodules;
  Err: string;
  Change: TGittanSubmoduleChange;
  Added, Removed: integer;
begin
  Up := IncludeTrailingPathDelimiter(FDir) + 'up';
  Super := IncludeTrailingPathDelimiter(FDir) + 'super';
  Lib := IncludeTrailingPathDelimiter(Super) + 'lib';
  ForceDirectories(Up);
  ForceDirectories(Super);
  Git(Up, ['init', '-q']);
  CommitFile(Up, 'a.txt', 'first');
  First := Trim(Git(Up, ['rev-parse', 'HEAD']));
  Git(Super, ['init', '-q']);
  Git(Super, ['submodule', 'add', '-q', Up, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  AssertTrue(Err, ListSubmodules(Super, List, Err));

  Change := CompareSubmodule(Super, List[0], 'HEAD', '');
  AssertEquals(First, Change.FromHash);
  AssertEquals(First, Change.ToHash);
  AssertEquals(0, Change.Added);

  CommitFile(Up, 'a.txt', 'second');
  CommitFile(Up, 'a.txt', 'third');
  Third := Trim(Git(Up, ['rev-parse', 'HEAD']));
  Git(Lib, ['fetch', '-q']);
  Git(Lib, ['checkout', '-q', Third]);
  Change := CompareSubmodule(Super, List[0], 'HEAD', '');
  AssertEquals(First, Change.FromHash);
  AssertEquals(Third, Change.ToHash);
  AssertEquals('first', Change.FromCommit.Subject);
  AssertEquals('third', Change.ToCommit.Subject);
  AssertEquals(2, Change.Added);
  AssertEquals(0, Change.Removed);
  AssertEquals(2, Length(Change.Commits));
  AssertEquals('third', Change.Commits[0].Subject);
  AssertEquals('second', Change.Commits[1].Subject);
  AssertEquals(0, Length(Change.Dropped));
  AssertFalse('moved on by the user', Change.LeftBehind);

  Git(Super, ['add', 'lib']);
  Git(Super, ['commit', '-q', '-m', 'move lib']);
  Git(Lib, ['checkout', '-q', First]);
  AssertTrue(Err, ListSubmodules(Super, List, Err));
  Change := CompareSubmodule(Super, List[0], 'HEAD', '');
  AssertEquals(0, Change.Added);
  AssertEquals(2, Change.Removed);
  AssertEquals(2, Length(Change.Dropped));
  AssertEquals('third', Change.Dropped[0].Subject);
  AssertTrue('older than recorded', Change.LeftBehind);
  { In conflict the index has HEAD's commit as its own side, and the
    conflict is not for an update to end. }
  List[0].Conflict := True;
  AssertFalse('in conflict', CompareSubmodule(Super, List[0], 'HEAD', '').LeftBehind);
  { Staged, the old commit is the user's to record. }
  Git(Super, ['add', 'lib']);
  AssertTrue(Err, ListSubmodules(Super, List, Err));
  AssertFalse('staged', CompareSubmodule(Super, List[0], 'HEAD', '').LeftBehind);
  Git(Super, ['reset', '-q', '--', 'lib']);
  AssertTrue(Err, ListSubmodules(Super, List, Err));
  AssertFalse('between commits', CompareSubmodule(Super, List[0], 'HEAD~1', 'HEAD').LeftBehind);

  Change := CompareSubmodule(Super, List[0], 'HEAD~1', 'HEAD');
  AssertEquals(First, Change.FromHash);
  AssertEquals(Third, Change.ToHash);
  AssertEquals(2, Change.Added);

  { Between two commits of the submodule, whatever is checked out. }
  Change := CompareSubmoduleCommits(Super, List[0], First, Third);
  AssertEquals(First, Change.FromHash);
  AssertEquals(2, Length(Change.Commits));
  AssertEquals('third', Change.Commits[0].Subject);
  AssertTrue(SubmoduleCountApart(Super, 'lib', Third, First, Added, Removed));
  AssertEquals(0, Added);
  AssertEquals(2, Removed);
  AssertFalse('no submodule there', SubmoduleCountApart(Super, 'none', First, Third, Added,
    Removed));
end;

procedure TSubmodulesTest.TestParseMoved;
var
  Moved, Known: TStringList;
begin
  Moved := TStringList.Create;
  try
    ParseMovedSubmodules(
      ' 1111111111111111111111111111111111111111 vendor/a (heads/main)'#10 +
      '+2222222222222222222222222222222222222222 lib/my lib (v1.0-2-g2222222)'#10 +
      '-3333333333333333333333333333333333333333 not/here'#10 +
      '+4444444444444444444444444444444444444444 no describe'#10, Moved);
    AssertEquals(2, Moved.Count);
    AssertEquals('lib/my lib', Moved.Names[0]);
    AssertEquals('2222222222222222222222222222222222222222', Moved.ValueFromIndex[0]);
    AssertEquals('no describe', Moved.Names[1]);
    ParseMovedSubmodules('', Moved);
    AssertEquals(0, Moved.Count);
    { A path of its own in parentheses, with no description after it. }
    Known := TStringList.Create;
    try
      Known.Add('lib (fork)');
      Known.Add('other');
      ParseMovedSubmodules('+5555555555555555555555555555555555555555 lib (fork)'#10 +
        '+6666666666666666666666666666666666666666 other (v2)'#10, Moved, Known);
      AssertEquals('lib (fork)', Moved.Names[0]);
      AssertEquals('other', Moved.Names[1]);
    finally
      Known.Free;
    end;
  finally
    Moved.Free;
  end;
end;

{ The last "=" ends the path, which may have some of its own. }
{ Two pulls' plans as one: the newer's first, and of the older only what
  the newer has nothing of. }
procedure TSubmodulesTest.TestMergePending;
var
  A, B, C, B2: string;
begin
  A := 'M'#0#0'a'#0'1111'#0'2222'#0'a'#9'u'#0;
  B := 'A'#0#0'b'#0#0'3333'#0'b'#9'u'#0;
  C := 'M'#0'lib'#0'c'#0'4444'#0'5555'#0#0;
  B2 := 'M'#0#0'b'#0'3333'#0'6666'#0'b'#9'u'#0;
  AssertEquals('none before', A, MergePending(A, ''));
  AssertEquals('none now', '', MergePending('', ''));
  AssertEquals('the older kept', B2 + A + C, MergePending(B2, A + B + C));
  AssertEquals('by path', 'b'#0'a'#0'lib/c', PendingSubmodules(MergePending(B2, A + B + C)));
  AssertEquals('a late one goes before what was there', B2 + A, MergeLatePending(B2, A + B, A + B));
  AssertEquals('after what came since', B + A, MergeLatePending(B2, A, A + B));
  AssertEquals('and beside it', C + B2 + A, MergeLatePending(B2, A + B, A + B + C));
  AssertEquals('all done', '', MergeDonePending(A + B, '', A + B));
  AssertEquals('one done, one come since', C, MergeDonePending(A, '', A + C));
  AssertEquals('one left', B, MergeDonePending(A + B, B, A + B));
  AssertEquals('in another way', B2, MergeDonePending(A + B, B2, A + B));
  AssertEquals('put in its place since', B2, MergeDonePending(A + B, B, A + B2));
  AssertEquals('done since', C, MergeDonePending(A + B, B, A + C));
end;

procedure TSubmodulesTest.TestSplitMoved;
var
  Path, Hash: string;
begin
  SplitMoved('lib/a=b=abc123', Path, Hash);
  AssertEquals('lib/a=b', Path);
  AssertEquals('abc123', Hash);
end;

procedure TSubmodulesTest.TestSubmoduleFolder;
var
  List: TGittanSubmodules;
begin
  List := nil;
  AssertEquals('none', '', SubmoduleFolder(List));
  SetLength(List, 1);
  List[0].Path := 'vendor/a';
  AssertEquals('vendor/', SubmoduleFolder(List));
  SetLength(List, 3);
  List[1].Path := 'vendor/b/c';
  List[2].Path := 'vendor/bc/d';
  AssertEquals('whole parts only', 'vendor/', SubmoduleFolder(List));
  List[0].Path := 'vendor/b/a';
  List[2].Path := 'vendor/b/d';
  AssertEquals('vendor/b/', SubmoduleFolder(List));
  List[2].Path := 'other/d';
  AssertEquals('no common folder', '', SubmoduleFolder(List));
  List[2].Path := 'd';
  AssertEquals('one at the root', '', SubmoduleFolder(List));
end;

{ A clone without its submodule: an update checks it out and its own
  submodule with it; moved on, the submodule is listed as moved and an
  update moves it back; a sync takes a new URL from .gitmodules into the
  config and the submodule's origin; an add clones a new one and stages
  it with .gitmodules, and refuses a path that is taken. }
{ A pull moves a submodule that was at its recorded commit to the one
  the pull records, and checks out one it adds; one the user moved, and
  one not initialized, stay as they were. }
procedure TSubmodulesTest.TestPullUpdatesSubmodules;
var
  UpA, UpB, UpC, Super, Clone, Mine, Moved: string;
  Repo: TGittanRepo;
  Diverged: boolean;

begin
  AllowFileTransport;
  UpA := NewUp('upa');
  UpB := NewUp('upb');
  UpC := NewUp('upc');
  Super := IncludeTrailingPathDelimiter(FDir) + 'super';
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  ForceDirectories(Super);
  Git(Super, ['init', '-q']);
  Git(Super, ['submodule', 'add', '-q', UpA, 'a']);
  Git(Super, ['submodule', 'add', '-q', UpB, 'b']);
  Git(Super, ['commit', '-q', '-m', 'add a and b']);
  Git(FDir, ['clone', '-q', '--recurse-submodules', Super, Clone]);
  { b moved on by the user in the clone, to be recorded later. }
  CommitFile(UpB, 'a.txt', 'b second');
  Git(Clone + PathDelim + 'b', ['fetch', '-q']);
  Git(Clone + PathDelim + 'b', ['checkout', '-q', 'origin/HEAD']);
  Mine := HeadOf(Clone + PathDelim + 'b');
  { Upstream, a and b move on and c is added. }
  CommitFile(UpA, 'a.txt', 'a second');
  Git(Super + PathDelim + 'a', ['pull', '-q', 'origin', 'HEAD']);
  Moved := HeadOf(Super + PathDelim + 'a');
  CommitFile(UpB, 'a.txt', 'b third');
  Git(Super + PathDelim + 'b', ['pull', '-q', 'origin', 'HEAD']);
  Git(Super, ['submodule', 'add', '-q', UpC, 'c']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move a and b, add c']);

  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('', Repo.SubmoduleError);
    AssertEquals('moved by the pull', Moved, HeadOf(Clone + PathDelim + 'a'));
    AssertEquals('moved by the user', Mine, HeadOf(Clone + PathDelim + 'b'));
    AssertTrue('added by the pull', FileExists(Clone + PathDelim + 'c' + PathDelim + 'a.txt'));
  finally
    Repo.Free;
  end;
end;

{ A pull that moves a submodule leaves the one in it alone that the
  user committed in, which an update with --recursive would check out
  at its recorded commit, and checks out the one the move adds. The
  user's commit makes the nested one no longer behind its recorded
  commit with nothing of its own. }
procedure TSubmodulesTest.TestPullKeepsNestedWork;
var
  UpN, UpM, UpLib, Super, Clone, Lib, Mine: string;
  Repo: TGittanRepo;
  Diverged: boolean;

begin
  AllowFileTransport;
  UpN := NewUp('upn');
  UpM := NewUp('upm');
  UpLib := NewUp('uplib');
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  Super := IncludeTrailingPathDelimiter(FDir) + 'super';
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  ForceDirectories(Super);
  Git(Super, ['init', '-q']);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Git(FDir, ['clone', '-q', '--recurse-submodules', Super, Clone]);
  Lib := Clone + PathDelim + 'lib';
  { The user's commit in lib/nested. }
  CommitFile(Lib + PathDelim + 'nested', 'mine.txt', 'mine');
  Mine := HeadOf(Lib + PathDelim + 'nested');
  AssertFalse('a commit of its own', SubmoduleBehindRecorded(Lib, 'nested', Mine));
  { Upstream, lib moves on with a submodule more. }
  Git(UpLib, ['submodule', 'add', '-q', UpM, 'more']);
  Git(UpLib, ['commit', '-q', '-m', 'add more']);
  Git(Super + PathDelim + 'lib', ['pull', '-q', 'origin', 'HEAD']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);

  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertEquals('', Repo.SubmoduleError);
    AssertEquals('moved by the pull', HeadOf(Super + PathDelim + 'lib'), HeadOf(Lib));
    AssertEquals('the user''s commit kept', Mine, HeadOf(Lib + PathDelim + 'nested'));
    AssertTrue('added by the move', FileExists(Lib + PathDelim + 'more' + PathDelim + 'a.txt'));
  finally
    Repo.Free;
  end;
  { Left behind: checked out at the commit before, which the recorded
    one has. }
  Git(Lib, ['checkout', '-q', 'HEAD~1']);
  AssertTrue('behind with nothing of its own', SubmoduleBehindRecorded(Clone, 'lib',
    HeadOf(Lib)));
end;

{ A pull whose submodule moved, but whose new nested one could not be
  cloned: what is left is done later without the submodule's other
  nested one, with the user's commit, being touched. }
procedure TSubmodulesTest.TestResumeKeepsNestedWork;
var
  UpN, UpM, UpLib, UpZ, Super, Clone, Lib, Mine, Left: string;
  Repo: TGittanRepo;
  Diverged: boolean;

begin
  AllowFileTransport;
  UpN := NewUp('upn');
  UpM := NewUp('upm');
  UpZ := NewUp('upz');
  UpLib := NewUp('uplib');
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  Super := IncludeTrailingPathDelimiter(FDir) + 'super';
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  ForceDirectories(Super);
  Git(Super, ['init', '-q']);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['submodule', 'add', '-q', UpZ, 'z']);
  Git(Super, ['commit', '-q', '-m', 'add lib and z']);
  Git(FDir, ['clone', '-q', '--recurse-submodules', Super, Clone]);
  Lib := Clone + PathDelim + 'lib';
  CommitFile(Lib + PathDelim + 'nested', 'mine.txt', 'mine');
  Mine := HeadOf(Lib + PathDelim + 'nested');
  Git(UpLib, ['submodule', 'add', '-q', UpM, 'more']);
  Git(UpLib, ['commit', '-q', '-m', 'add more']);
  Git(Super + PathDelim + 'lib', ['pull', '-q', 'origin', 'HEAD']);
  CommitFile(UpZ, 'a.txt', 'z second');
  Git(Super + PathDelim + 'z', ['pull', '-q', 'origin', 'HEAD']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib and z']);
  AssertTrue('its remote gone', RenameFile(UpM, UpM + '-away'));

  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue('could not be cloned', Repo.SubmoduleError <> '');
    AssertEquals('what is left', 'lib/more'#0'z', PendingSubmodules(Repo.SubmodulePending));
    AssertEquals('lib itself moved', HeadOf(Super + PathDelim + 'lib'), HeadOf(Lib));
    Left := Repo.SubmodulePending;
    AssertFalse('still gone', Repo.ResumeSubmodules(Left));
    AssertTrue('why', Repo.Error <> '');
    AssertEquals('the same is left', Left, Repo.SubmodulePending);
    AssertTrue(RenameFile(UpM + '-away', UpM));
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Left));
    AssertEquals('nothing left', '', Repo.SubmodulePending);
    AssertTrue('added', FileExists(Lib + PathDelim + 'more' + PathDelim + 'a.txt'));
    AssertEquals('moved', HeadOf(Super + PathDelim + 'z'), HeadOf(Clone + PathDelim + 'z'));
    AssertEquals('the user''s commit kept', Mine, HeadOf(Lib + PathDelim + 'nested'));
    { Asked again, with a commit of the user's in the new one. }
    CommitFile(Lib + PathDelim + 'more', 'mine.txt', 'mine');
    Mine := HeadOf(Lib + PathDelim + 'more');
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Left));
    AssertEquals('the user''s by now', Mine, HeadOf(Lib + PathDelim + 'more'));
  finally
    Repo.Free;
  end;
end;

{ A pull that gives a submodule its first one checks that out; and one
  whose recorded commit its remote lacks, cloned but not checked out, is
  checked out once the commit is there. }
procedure TSubmodulesTest.TestPullAddsFirstNested;
var
  UpN, UpLib, Super, Clone, Nested: string;
  Repo: TGittanRepo;
  Diverged: boolean;

begin
  AllowFileTransport;
  UpN := NewUp('upn');
  UpLib := NewUp('uplib');
  Super := IncludeTrailingPathDelimiter(FDir) + 'super';
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  ForceDirectories(Super);
  Git(Super, ['init', '-q']);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Git(FDir, ['clone', '-q', '--recurse-submodules', Super, Clone]);
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  { Recorded, and not pushed to upn. }
  CommitFile(UpLib + PathDelim + 'nested', 'b.txt', 'not pushed');
  Git(UpLib, ['add', 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  Git(Super + PathDelim + 'lib', ['pull', '-q', 'origin', 'HEAD']);
  Git(Super, ['commit', '-q', '-a', '-m', 'move lib']);
  Nested := Clone + PathDelim + 'lib' + PathDelim + 'nested';

  Repo := TGittanRepo.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertTrue(Repo.Error, Repo.Pull(pmAuto, Diverged));
    AssertTrue('the commit is not there', Repo.SubmoduleError <> '');
    AssertEquals('lib/nested', PendingSubmodules(Repo.SubmodulePending));
    AssertFalse('not checked out', FileExists(Nested + PathDelim + 'b.txt'));
    Git(UpLib + PathDelim + 'nested', ['push', '-q', 'origin', 'HEAD:refs/heads/more']);
    AssertTrue(Repo.Error, Repo.ResumeSubmodules(Repo.SubmodulePending));
    AssertTrue('checked out', FileExists(Nested + PathDelim + 'b.txt'));
  finally
    Repo.Free;
  end;
end;

{ An update with --recursive is told of the commits of the user's own in
  the submodules inside the ones it is of. }
procedure TSubmodulesTest.TestNestedMoved;
var
  UpN, UpLib, Super, Nested, Mine: string;
  Moved: TStringList;
begin
  AllowFileTransport;
  UpN := IncludeTrailingPathDelimiter(FDir) + 'upn';
  UpLib := IncludeTrailingPathDelimiter(FDir) + 'uplib';
  Super := IncludeTrailingPathDelimiter(FDir) + 'super';
  ForceDirectories(UpN);
  ForceDirectories(UpLib);
  ForceDirectories(Super);
  Git(UpN, ['init', '-q']);
  CommitFile(UpN, 'a.txt', 'first');
  CommitFile(UpN, 'a.txt', 'second');
  Git(UpLib, ['init', '-q']);
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  Git(Super, ['init', '-q']);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['submodule', 'add', '-q', UpN, 'other']);
  Git(Super, ['submodule', 'update', '-q', '--init', '--recursive']);
  Git(Super, ['commit', '-q', '-m', 'add both']);
  Nested := Super + PathDelim + 'lib' + PathDelim + 'nested';
  Moved := TStringList.Create;
  try
    NestedMovedSubmodules(Super, '', Moved);
    AssertEquals('as recorded', 0, Moved.Count);
    Git(Nested, ['checkout', '-q', 'HEAD~1']);
    NestedMovedSubmodules(Super, 'lib', Moved);
    AssertEquals('only behind', 0, Moved.Count);
    CommitFile(Nested, 'mine.txt', 'mine');
    Mine := Trim(Git(Nested, ['rev-parse', 'HEAD']));
    NestedMovedSubmodules(Super, 'lib', Moved);
    AssertEquals('of one path', 'lib/nested=' + Mine, Trim(Moved.Text));
    NestedMovedSubmodules(Super, '', Moved);
    AssertEquals('of all', 1, Moved.Count);
    NestedMovedSubmodules(Super, 'other', Moved);
    AssertEquals('not in this one', 0, Moved.Count);
    { One at the top is MovedSubmodules' to tell. }
    CommitFile(Super + PathDelim + 'other', 'mine.txt', 'mine');
    NestedMovedSubmodules(Super, 'other', Moved);
    AssertEquals('at the top', 0, Moved.Count);
  finally
    Moved.Free;
  end;
end;

{ A .gitmodules gone is no reason not to look: git updates one set up
  before all the same. One merged onto a commit of its own goes on to
  what the merge records, which is not known before. }
procedure TSubmodulesTest.TestNestedMovedMergeOrUnlisted;
var
  UpN, UpLib, Super, Nested, Mine: string;
  Moved: TStringList;
begin
  AllowFileTransport;
  UpN := IncludeTrailingPathDelimiter(FDir) + 'upn';
  UpLib := IncludeTrailingPathDelimiter(FDir) + 'uplib';
  Super := IncludeTrailingPathDelimiter(FDir) + 'super';
  ForceDirectories(UpN);
  ForceDirectories(UpLib);
  ForceDirectories(Super);
  Git(UpN, ['init', '-q']);
  CommitFile(UpN, 'a.txt', 'first');
  Git(UpLib, ['init', '-q']);
  Git(UpLib, ['submodule', 'add', '-q', UpN, 'nested']);
  Git(UpLib, ['commit', '-q', '-m', 'add nested']);
  Git(Super, ['init', '-q']);
  Git(Super, ['submodule', 'add', '-q', UpLib, 'lib']);
  Git(Super, ['submodule', 'update', '-q', '--init', '--recursive']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Nested := Super + PathDelim + 'lib' + PathDelim + 'nested';
  Moved := TStringList.Create;
  try
    CommitFile(Nested, 'mine.txt', 'mine');
    Mine := Trim(Git(Nested, ['rev-parse', 'HEAD']));
    AssertTrue(DeleteFile(Super + PathDelim + '.gitmodules'));
    AssertTrue('looked at', NestedMovedSubmodules(Super, 'lib', Moved));
    AssertEquals('without a .gitmodules', 'lib/nested=' + Mine, Trim(Moved.Text));
    Git(Super, ['checkout', '-q', '--', '.gitmodules']);
    Git(Nested, ['checkout', '-q', 'HEAD~1']);
    CommitFile(Super + PathDelim + 'lib', 'b.txt', 'of lib');
    AssertTrue('checked out', NestedMovedSubmodules(Super, 'lib', Moved));
    Git(Super, ['config', 'submodule.lib.update', 'merge']);
    AssertFalse('merged', NestedMovedSubmodules(Super, 'lib', Moved));
    AssertTrue(DeleteFile(Super + PathDelim + 'lib' + PathDelim + '.gitmodules'));
    AssertFalse('nor with its .gitmodules gone', NestedMovedSubmodules(Super, 'lib', Moved));
  finally
    Moved.Free;
  end;
end;

{ A path may have a line break, which git status prints as it is. }
procedure TSubmodulesTest.TestStatusLineBreak;
const
  One = '1111111111111111111111111111111111111111';
  Two = '2222222222222222222222222222222222222222';
var
  Known: TStringList;
  List: TSubmoduleStatuses;
begin
  Known := TStringList.Create;
  try
    { In the order of the index, as git gives them. }
    Known.Add('b (fork)');
    Known.Add('line');
    Known.Add('line'#10'break');
    List := ParseSubmoduleStatus('-' + One + ' b (fork)'#10'U' + Two + ' gone'#10 +
      ' ' + Two + ' line (v1)'#10'+' + One + ' line'#10'break (heads/main)'#10, Known);
    AssertEquals(3, Length(List));
    AssertEquals('b (fork)', List[0].Path);
    AssertEquals('line', List[1].Path);
    AssertEquals(' ', List[1].Mark);
    AssertEquals(Two, List[1].Hash);
    AssertEquals('line'#10'break', List[2].Path);
    AssertEquals('+', List[2].Mark);
    AssertEquals(One, List[2].Hash);
    { "a (heads/main)" is a on main here, though another has that name. }
    Known.Clear;
    Known.Add('a');
    Known.Add('a (heads/main)');
    List := ParseSubmoduleStatus(' ' + One + ' a (heads/main)'#10 +
      '+' + Two + ' a (heads/main) (heads/main)'#10, Known);
    AssertEquals(2, Length(List));
    AssertEquals('a', List[0].Path);
    AssertEquals(One, List[0].Hash);
    AssertEquals('a (heads/main)', List[1].Path);
    AssertEquals(Two, List[1].Hash);
    AssertEquals(0, Length(ParseSubmoduleStatus('', Known)));
  finally
    Known.Free;
  end;
end;

{ A path is taken as it is, not as a pattern: "x*" is not "xy" too. A
  path with a "*" cannot be made on Windows. }
procedure TSubmodulesTest.TestLiteralPaths;
{$IFNDEF WINDOWS}
var
  Up, Super, Clone: string;
  Moved: TStringList;
{$ENDIF}
begin
  {$IFNDEF WINDOWS}
  AllowFileTransport;
  Up := IncludeTrailingPathDelimiter(FDir) + 'up';
  Super := IncludeTrailingPathDelimiter(FDir) + 'super';
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  ForceDirectories(Up);
  Git(Up, ['init', '-q']);
  CommitFile(Up, 'a.txt', 'first');
  ForceDirectories(Super);
  Git(Super, ['init', '-q']);
  Git(Super, ['submodule', 'add', '-q', Up, 'x*']);
  Git(Super, ['submodule', 'add', '-q', Up, 'xy']);
  Git(Super, ['commit', '-q', '-m', 'add two']);
  Git(FDir, ['clone', '-q', '--recurse-submodules', Super, Clone]);
  CommitFile(Clone + PathDelim + 'x*', 'b.txt', 'mine');
  CommitFile(Clone + PathDelim + 'xy', 'b.txt', 'mine');
  Moved := TStringList.Create;
  try
    AssertTrue(MovedSubmodules(Clone, 'x*', Moved));
    AssertEquals(1, Moved.Count);
    AssertEquals('x*', Moved.Names[0]);
  finally
    Moved.Free;
  end;
  {$ENDIF}
end;

procedure TSubmodulesTest.TestUpdateSyncAdd;
var
  Up, Deep, Super, Clone, Lib, Recorded, Output, Branch: string;
  Repo: TGittanRepo;
  Moved: TStringList;
  List: TGittanSubmodules;
  Err: string;
begin
  AllowFileTransport;
  Up := IncludeTrailingPathDelimiter(FDir) + 'up';
  Deep := IncludeTrailingPathDelimiter(FDir) + 'deep';
  Super := IncludeTrailingPathDelimiter(FDir) + 'super';
  Clone := IncludeTrailingPathDelimiter(FDir) + 'clone';
  ForceDirectories(Up);
  ForceDirectories(Deep);
  ForceDirectories(Super);
  Git(Deep, ['init', '-q']);
  CommitFile(Deep, 'd.txt', 'deep');
  Git(Up, ['init', '-q']);
  CommitFile(Up, 'a.txt', 'first');
  Git(Up, ['submodule', 'add', '-q', Deep, 'deep']);
  Git(Up, ['commit', '-q', '-m', 'add deep']);
  Git(Super, ['init', '-q']);
  Git(Super, ['submodule', 'add', '-q', Up, 'lib']);
  Git(Super, ['commit', '-q', '-m', 'add lib']);
  Git(FDir, ['clone', '-q', Super, Clone]);
  Lib := IncludeTrailingPathDelimiter(Clone) + 'lib';

  Repo := TGittanRepo.Create;
  Moved := TStringList.Create;
  try
    AssertTrue(Repo.Open(Clone));
    AssertFalse('not checked out', FileExists(Lib + PathDelim + 'a.txt'));
    AssertTrue(Repo.Error, Repo.UpdateSubmodules(''));
    AssertTrue(FileExists(Lib + PathDelim + 'a.txt'));
    AssertTrue('recursively', FileExists(Lib + PathDelim + 'deep' + PathDelim + 'd.txt'));
    AssertTrue(MovedSubmodules(Clone, '', Moved));
    AssertEquals(0, Moved.Count);

    Recorded := Trim(Git(Lib, ['rev-parse', 'HEAD']));
    CommitFile(Lib, 'b.txt', 'moved on');
    AssertTrue(MovedSubmodules(Clone, '', Moved));
    AssertEquals(1, Moved.Count);
    AssertEquals('lib', Moved.Names[0]);
    AssertEquals(Trim(Git(Lib, ['rev-parse', 'HEAD'])), Moved.ValueFromIndex[0]);
    AssertTrue(MovedSubmodules(Clone, 'lib', Moved));
    AssertEquals('one path', 1, Moved.Count);
    AssertTrue(Repo.Error, Repo.UpdateSubmodules('lib'));
    AssertEquals('back at the recorded commit', Recorded, Trim(Git(Lib, ['rev-parse', 'HEAD'])));
    { Several paths, with #0 between them, as Catch Up All names them. }
    CommitFile(Lib, 'c.txt', 'moved on again');
    AssertTrue(MovedSubmodules(Clone, 'lib'#0'lib', Moved));
    AssertEquals('of several paths', 'lib', Moved.Names[0]);
    AssertTrue(Repo.Error, Repo.UpdateSubmodules('lib'#0'lib'));
    AssertEquals('back again', Recorded, Trim(Git(Lib, ['rev-parse', 'HEAD'])));

    Git(Clone, ['config', '-f', '.gitmodules', 'submodule.lib.url', Up + '-moved']);
    AssertTrue(Repo.Error, Repo.SyncSubmodules(''));
    AssertEquals(Up + '-moved', Trim(Git(Clone, ['config', 'submodule.lib.url'])));
    AssertEquals(Up + '-moved', Trim(Git(Lib, ['config', 'remote.origin.url'])));
    Git(Clone, ['checkout', '-q', '--', '.gitmodules']);
    AssertTrue(Repo.Error, Repo.SyncSubmodules('lib'));
    AssertEquals(Up, Trim(Git(Lib, ['config', 'remote.origin.url'])));

    AssertTrue(Repo.Error, Repo.AddSubmodule(Deep, 'vendor/deep', ''));
    AssertTrue(FileExists(Clone + PathDelim + 'vendor' + PathDelim + 'deep' + PathDelim +
      'd.txt'));
    AssertTrue(Err, ListSubmodules(Clone, List, Err));
    AssertEquals(2, Length(List));
    AssertEquals('vendor/deep', List[1].Path);
    AssertTrue('recorded in the index', List[1].Recorded <> '');
    Output := Git(Clone, ['status', '--porcelain']);
    AssertTrue(Output, Pos('A  vendor/deep', Output) > 0);
    AssertTrue(Output, Pos('M  .gitmodules', Output) > 0);
    AssertFalse('taken', Repo.AddSubmodule(Deep, 'vendor/deep', ''));
    AssertTrue(Repo.Error <> '');
    AssertFalse('no repository there', Repo.AddSubmodule(Deep + '-nothing', 'other', ''));
    AssertFalse('git removes what it made', DirectoryExists(Clone + PathDelim + 'other'));
    { The branch git made, master or main as init.defaultBranch says. }
    Branch := Trim(Git(Up, ['symbolic-ref', '--short', 'HEAD']));
    AssertTrue(Repo.Error, Repo.AddSubmodule(Up, 'branched', Branch));
    AssertEquals(Branch, Trim(Git(Clone, ['config', '-f', '.gitmodules',
      'submodule.branched.branch'])));
  finally
    Moved.Free;
    Repo.Free;
  end;
end;

initialization
  RegisterTest(TSubmodulesTest);

end.
