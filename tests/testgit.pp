unit testgit;

{** Tests of gittan.git. The status parsing is tested on its own; the
  rest runs the real git against a repository made in a temporary folder
  for each test, so git must be on PATH. }

{$mode objfpc}{$H+}

interface

uses
  { gittan.repoinfo first: its ParseTags is not the one tested here. }
  Classes, SysUtils, fpcunit, testregistry, gittan.repoinfo, gittan.git, gittan.history,
  gittan.graph, gittan.rebase, gittan.blame, gittan.conflicts, gittan.discard, gittan.issuelinks,
  gittan.keep, gittan.leaveout, testhelpers;

type
  TGitRepoTest = class(TTestCase)
  private
    FDir: string;
    FRepo: TGittanRepo;
    FCollected: string;
    function Git(const AArgs: array of string): string;
    procedure WriteFile(const APath, AContent: string);
    procedure Commit(const AMessage: string);
    procedure MakeHistory;
    function FindStat(const AStats: TGittanFileStats; const APath: string): TGittanFileStat;
    function Joined(AList: TStrings): string;
    procedure Collect(const AText: string);
    function GiveUp: boolean;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestWindowsArg;
    procedure TestEmptyArgument;
    procedure TestNulArgument;
    procedure TestLargeOutput;
    procedure TestTagWithSigningOn;
    procedure TestNoEditor;
    procedure TestClearGitEnvironment;
    procedure TestInsteadOf;
    procedure TestChangeKind;
    procedure TestStageFlags;
    procedure TestOpenNonRepo;
    procedure TestOpenSubfolderFindsRoot;
    procedure TestChangeStats;
    procedure TestChangeStatsUnreadable;
    procedure TestFileChanges;
    procedure TestIgnoreWhitespace;
    procedure TestSuppressBlankEmpty;
    procedure TestUnbornRepository;
    procedure TestBase;
    procedure TestRange;
    procedure TestFingerprint;
    procedure TestFiles;
    procedure TestGrep;
    procedure TestSnapshot;
    procedure TestSnapshotNoIndex;
    procedure TestBlame;
    procedure TestBlameSha256;
    procedure TestInputClosed;
    procedure TestInputHeldElsewhere;
    procedure TestSpawnCloseOnExec;
    procedure TestRefreshIndex;
    procedure TestConflictCrlf;
    procedure TestCommitRange;
    procedure TestLineHistory;
    procedure TestRemoteFor;
    procedure TestUserName;
    procedure TestFileBlob;
    procedure TestFileSize;
    procedure TestLfsPointer;
    procedure TestLfsFiles;
    procedure TestLfsDownload;
    procedure TestLastFetch;
    procedure TestFetchPullRequest;
    procedure TestPublishedAs;
    procedure TestPullSince;
    procedure TestPullSinceRewrittenBase;
    procedure TestPullSinceMergeDriver;
    procedure TestFetchReviewed;
    procedure TestDefaultBranchAndMergeBase;
    procedure TestAheadBehind;
    procedure TestCommitIdAndCount;
    procedure TestSyncCommits;
    procedure TestRecentCommits;
    procedure TestGraphCommits;
    procedure TestGraphOptions;
    procedure TestGraphBranchFilter;
    procedure TestNotes;
    procedure TestArchive;
    procedure TestIssueTracker;
    procedure TestPathCommits;
    procedure TestOperation;
    procedure TestBranchesAndSwitch;
    procedure TestSwitchTrack;
    procedure TestCompareRef;
    procedure TestConflictMarkerSize;
    procedure TestGoneBranches;
    procedure TestGoneUpstreams;
    procedure TestCommit;
    procedure TestCommitAmendAndHook;
    procedure TestHeadPaths;
    procedure TestCommitUnborn;
    procedure TestCommitUnbornRaced;
    procedure TestCommitParts;
    procedure TestCommitPartsKeepCr;
    procedure TestCommitPartsKeepBareCr;
    procedure TestPathsBetweenGitlink;
    procedure TestCommitPartOfDeletedScript;
    procedure TestCommitDeletedNowFolder;
    procedure TestCommitThroughIndexRaced;
    procedure TestCommitHeadMovedPrepared;
    procedure TestCommitCherryPickRaced;
    procedure TestCommitCheckoutRaced;
    procedure TestCommitTipAdvanced;
    procedure TestCommitSeen;
    procedure TestCommitSeenRename;
    procedure TestCommitBranchSwitched;
    procedure TestCommitPlannedWhole;
    procedure TestCommitBranchRenamed;
    procedure TestCommitWrittenElsewhere;
    procedure TestCommitWrittenById;
    procedure TestCommitWrittenNotByName;
    procedure TestLockIndexLinked;
    procedure TestUnlockIndexLockLeft;
    procedure TestCommitAgreedHead;
    procedure TestChangedPathsSources;
    procedure TestCommitUnchecked;
    procedure TestCommitMerge;
    procedure TestCommitRenameBack;
    procedure TestCommitRenameBackLink;
    procedure TestCommitRenameEmptyFolder;
    procedure TestCommitRenameCase;
    procedure TestToolSearchPath;
    procedure TestNodeManagerBins;
    procedure TestPushFetchPull;
    procedure TestPushTarget;
    procedure TestDiscardFinalNewline;
    procedure TestPushHook;
    procedure TestPullDiverged;
    procedure TestCommitTemplate;
    procedure TestRemoteEnvironment;
    procedure TestEnvironmentUtf8;
    procedure TestTempDirUtf8;
    procedure TestResolveMerge;
    procedure TestResolveRebase;
    procedure TestMarkResolvedAndAbort;
    procedure TestUnresolve;
    procedure TestContinueExtras;
    procedure TestSkip;
    procedure TestCommitActions;
    procedure TestCommitActionConflicts;
    procedure TestMergeWays;
    procedure TestFastForward;
    procedure TestCoAuthors;
    procedure TestBranchManagement;
    procedure TestMoveToBranch;
    procedure TestMoveToBranchEdges;
    procedure TestSwitchBlocked;
    procedure TestRevertFiles;
    procedure TestRevertLinks;
    procedure TestFileChangesLoneCR;
    procedure TestDecodedChanges;
    procedure TestDecodedUnborn;
    procedure TestDecodedLfsGone;
    procedure TestFileFingerprint;
    procedure TestFileStatStamp;
    procedure TestKernelLinkTarget;
    procedure TestReadOwnBytes;
    procedure TestFileChangesLiteral;
    procedure TestBranchBesideTag;
    procedure TestGraphOnOrphanBranch;
    procedure TestRebaseStashClash;
    procedure TestMoveAndRemove;
    procedure TestRebaseOnto;
    procedure TestBehindDefault;
    procedure TestBehindNoChanges;
    procedure TestMergeConflicts;
    procedure TestUpstreamInReflog;
    procedure TestRebaseOntoConflicts;
    procedure TestRebaseStray;
    procedure TestRebaseInteractive;
    procedure TestRebaseInteractiveMissing;
    procedure TestRebaseInteractiveEdit;
    procedure TestRebaseInteractiveFixup;
    procedure TestRebaseOneCommit;
    procedure TestRebaseInteractiveConflicts;
    procedure TestStashes;
    procedure TestStashConflicts;
    procedure TestForcePush;
    procedure TestPushLocalUpstream;
    procedure TestOptionRefsRefused;
    procedure TestParseGitVersion;
    procedure TestGitNotRun;
    procedure TestUpstream;
    procedure TestParseTags;
    procedure TestTags;
    procedure TestParseReflog;
    procedure TestReflog;
    procedure TestReflogMany;
    procedure TestParseCleanPreview;
    procedure TestClean;
    procedure TestParseTreeEntries;
    procedure TestTreeEntries;
    procedure TestCloneFolderName;
    procedure TestLooksLikeCloneUrl;
    procedure TestIsWebUrl;
    procedure TestDeadlineEndsTool;
    procedure TestCloneAndInit;
    procedure TestEditRemotes;
    procedure TestParseBisectRefs;
    procedure TestBisect;
    procedure TestIsMailPatch;
    procedure TestPatches;
  end;

{** Sets a variable in the test's own environment, where every git the
  tests start finds it. }
procedure SetTestVariable(const AName, AValue: string);
procedure UnsetTestVariable(const AName: string);

implementation

uses
  {$ifdef unix}BaseUnix,{$endif} Types, Process, gittan.textfile;

const
  { A name git quotes C-style in its line output, to check that the -z
    forms come through as they are. Windows forbids a quote in a file
    name, so there the test settles for an apostrophe. }
  QuoteName = {$ifdef MSWINDOWS}'q''uote.txt'{$else}'q"uote.txt'{$endif};

procedure TGitRepoTest.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-test-' +
    IntToStr(GetProcessID) + '-' + IntToStr(Random(MaxInt));
  ForceDirectories(FDir);
  FRepo := TGittanRepo.Create;
end;

procedure TGitRepoTest.TearDown;
begin
  FRepo.Free;
  RemoveTree(FDir);
end;

{ Runs git in the test folder with a fixed identity and fails the test
  when it fails. }
function TGitRepoTest.Git(const AArgs: array of string): string;
var
  Args: array of string;
  Code, i: integer;
begin
  SetLength(Args, Length(AArgs) + 4);
  Args[0] := '-c';
  Args[1] := 'user.name=Gittan Test';
  Args[2] := '-c';
  Args[3] := 'user.email=test@example.invalid';
  for i := 0 to High(AArgs) do
    Args[i + 4] := ProcessArg(AArgs[i]);
  if RunCommandIndir(FDir, 'git', Args, Result, Code, [poStderrToOutPut]) <> 0 then
    Fail('git could not be run');
  if Code <> 0 then
    Fail('git ' + AArgs[0] + ' failed: ' + Trim(Result));
end;

{ Writes AContent as it is, so the line endings are what the test says. }
procedure TGitRepoTest.WriteFile(const APath, AContent: string);
var
  Stream: TFileStream;
  FileName: string;
begin
  FileName := IncludeTrailingPathDelimiter(FDir) + SetDirSeparators(APath);
  ForceDirectories(ExtractFileDir(FileName));
  Stream := TFileStream.Create(FileName, fmCreate);
  try
    if AContent <> '' then
      Stream.WriteBuffer(AContent[1], Length(AContent));
  finally
    Stream.Free;
  end;
end;

procedure TGitRepoTest.Commit(const AMessage: string);
begin
  Git(['add', '-A']);
  Git(['commit', '-q', '-m', AMessage]);
end;

{ One commit with the files the tests change. }
procedure TGitRepoTest.MakeHistory;
begin
  Git(['init', '-q']);
  WriteFile('a.txt', 'one'#10'two'#10'three'#10);
  WriteFile('dir sp/fil å.txt', 'a'#10);
  WriteFile(QuoteName, 'x'#10);
  WriteFile('del.txt', 'gone'#10);
  WriteFile('staged.txt', 'old'#10);
  Commit('files');
end;

function TGitRepoTest.FindStat(const AStats: TGittanFileStats;
  const APath: string): TGittanFileStat;
var
  i: integer;
begin
  for i := 0 to High(AStats) do
    if AStats[i].Path = APath then
      Exit(AStats[i]);
  Fail('not in the stats: ' + APath);
  Result := Default(TGittanFileStat);
end;

function TGitRepoTest.GiveUp: boolean;
begin
  Result := True;
end;

function TGitRepoTest.Joined(AList: TStrings): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to AList.Count - 1 do
    Result := Result + AList[i] + '|';
end;

{ As the C runtime of Windows reads it back: 2n backslashes and a quote
  are n backslashes and the end of the quotes, 2n+1 and a quote are n and
  a quote; other backslashes are themselves. }
procedure TGitRepoTest.TestInsteadOf;
begin
  { The longest prefix wins; a URL no rule fits stays as it is; the
    rules' lines are left out. }
  AssertEquals('remote.origin.url git@github.com:slicke/gittan.git'#10 +
    'remote.up.url https://example.org/a.git'#10 +
    'remote.work.url https://ghe.example.com/team/x'#10,
    ApplyInsteadOf('url.git@github.com:.insteadof gh:'#10 +
    'remote.origin.url gh:slicke/gittan.git'#10 +
    'url.https://ghe.example.com/.insteadof work:'#10 +
    'url.https://ghe.example.com/team/.insteadof work:t/'#10 +
    'remote.up.url https://example.org/a.git'#10 +
    'remote.work.url work:t/x'#10));
  AssertEquals('', ApplyInsteadOf(''));
end;

procedure TGitRepoTest.TestWindowsArg;
begin
  AssertEquals('plain', WindowsArg('plain'));
  AssertEquals('C:\dir\a.txt', WindowsArg('C:\dir\a.txt'));
  AssertEquals('""', WindowsArg(''));
  AssertEquals('"two words"', WindowsArg('two words'));
  AssertEquals('"\"quoted\" subject"', WindowsArg('"quoted" subject'));
  AssertEquals('"say \"hi\""', WindowsArg('say "hi"'));
  AssertEquals('"a\\\"b"', WindowsArg('a\"b'));
  AssertEquals('"C:\my dir\\"', WindowsArg('C:\my dir\'));
  AssertEquals('"tab'#9'here"', WindowsArg('tab'#9'here'));
end;

procedure TGitRepoTest.TestChangeKind;
begin
  AssertTrue(TGittanRepo.ChangeKind(' M') = ckModified);
  AssertTrue(TGittanRepo.ChangeKind('M ') = ckModified);
  AssertTrue(TGittanRepo.ChangeKind('MM') = ckModified);
  AssertTrue('type change counts as modified', TGittanRepo.ChangeKind(' T') = ckModified);
  AssertTrue(TGittanRepo.ChangeKind('A ') = ckAdded);
  AssertTrue(TGittanRepo.ChangeKind('AM') = ckAdded);
  AssertTrue(TGittanRepo.ChangeKind('D ') = ckDeleted);
  AssertTrue(TGittanRepo.ChangeKind(' D') = ckDeleted);
  AssertTrue('deleted after rename', TGittanRepo.ChangeKind('RD') = ckDeleted);
  AssertTrue(TGittanRepo.ChangeKind('R ') = ckRenamed);
  AssertTrue(TGittanRepo.ChangeKind('RM') = ckRenamed);
  AssertTrue(TGittanRepo.ChangeKind('C ') = ckRenamed);
  AssertTrue(TGittanRepo.ChangeKind('??') = ckUntracked);
  AssertTrue(TGittanRepo.ChangeKind('UU') = ckConflict);
  AssertTrue(TGittanRepo.ChangeKind('AU') = ckConflict);
  AssertTrue(TGittanRepo.ChangeKind('AA') = ckConflict);
  AssertTrue(TGittanRepo.ChangeKind('DD') = ckConflict);
  AssertTrue('empty is modified', TGittanRepo.ChangeKind('') = ckModified);
end;

procedure TGitRepoTest.TestStageFlags;
begin
  AssertEquals(flagUnstaged, TGittanRepo.StageFlags(' M'));
  AssertEquals(flagStaged, TGittanRepo.StageFlags('M '));
  AssertEquals(flagStaged or flagUnstaged, TGittanRepo.StageFlags('MM'));
  AssertEquals(flagStaged, TGittanRepo.StageFlags('A '));
  AssertEquals(flagStaged, TGittanRepo.StageFlags('R '));
  AssertEquals(0, TGittanRepo.StageFlags('??'));
  AssertEquals(0, TGittanRepo.StageFlags('!!'));
  AssertEquals(0, TGittanRepo.StageFlags(''));
  { Unmerged: both columns name the sides of the conflict. }
  AssertEquals(0, TGittanRepo.StageFlags('UU'));
  AssertEquals(0, TGittanRepo.StageFlags('AA'));
  AssertEquals(0, TGittanRepo.StageFlags('DU'));
end;

procedure TGitRepoTest.TestOpenNonRepo;
begin
  AssertFalse(FRepo.Open(FDir));
  AssertEquals('Not a git repository: ' + FDir, FRepo.Error);
  AssertEquals('', FRepo.Root);
  AssertFalse(FRepo.Open(IncludeTrailingPathDelimiter(FDir) + 'missing'));
  AssertEquals(1, Pos('Folder not found: ', FRepo.Error));
end;

procedure TGitRepoTest.TestOpenSubfolderFindsRoot;
var
  Top: string;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(IncludeTrailingPathDelimiter(FDir) + 'dir sp'));
  Top := Trim(Git(['rev-parse', '--show-toplevel']));
  AssertEquals(Top, FRepo.Root);
  AssertTrue(FileExists(IncludeTrailingPathDelimiter(FRepo.Root) + 'a.txt'));
  FRepo.Close;
  AssertEquals('', FRepo.Root);
  { A folder whose name ends in a space keeps it, in the root and the
    git directory. Windows has no such folders. }
  {$ifdef unix}
  Git(['init', '-q', 'trail ']);
  AssertTrue(FRepo.Error, FRepo.Open(IncludeTrailingPathDelimiter(FDir) + 'trail '));
  AssertEquals('trail ', ExtractFileName(FRepo.Root));
  AssertEquals(IncludeTrailingPathDelimiter(FRepo.Root) + '.git', FRepo.GitDir);
  {$endif}
end;

{ An untracked file that cannot be read when it is counted (gone since
  git listed it, or no permission) counts nothing instead of raising out
  of ChangeStats, which ended the watcher's thread. Root reads a file
  with mode 0, so the test has nothing to show then (a CI container). }
procedure TGitRepoTest.TestChangeStatsUnreadable;
var
  Stats: TGittanFileStats;
  S: TGittanFileStat;
  FileName: string;
begin
  {$ifdef unix}
  if FpGeteuid = 0 then
    Exit;
  MakeHistory;
  WriteFile('locked.txt', 'l1'#10'l2'#10);
  FileName := IncludeTrailingPathDelimiter(FDir) + 'locked.txt';
  AssertEquals(0, FpChmod(FileName, 0));
  try
    AssertTrue(FRepo.Open(FDir));
    AssertTrue(FRepo.ChangeStats(Stats));
    S := FindStat(Stats, 'locked.txt');
    AssertTrue(S.Kind = ckUntracked);
    AssertEquals(0, S.Added);
  finally
    FpChmod(FileName, &644);
  end;
  {$endif}
end;

procedure TGitRepoTest.TestChangeStats;
var
  Stats: TGittanFileStats;
  S: TGittanFileStat;
begin
  MakeHistory;
  WriteFile('a.txt', 'one'#10'zwei'#10'three'#10);
  Git(['mv', 'dir sp/fil å.txt', 'dir sp/ny.txt']);
  WriteFile(QuoteName, 'x'#10'y'#10);
  Git(['rm', '-q', 'del.txt']);
  WriteFile('staged.txt', 'new'#10);
  Git(['add', 'staged.txt']);
  WriteFile('new.txt', 'n1'#10'n2');
  WriteFile('bin.dat', 'ab'#0'cd');
  WriteFile('newdir/sub/inner.txt', 'i'#10);
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.ChangeStats(Stats));
  AssertEquals(8, Length(Stats));

  S := FindStat(Stats, 'a.txt');
  AssertTrue(S.Kind = ckModified);
  AssertEquals(1, S.Added);
  AssertEquals(1, S.Deleted);
  AssertFalse(S.Staged);
  AssertTrue(S.Unstaged);

  S := FindStat(Stats, 'dir sp/ny.txt');
  AssertTrue('a rename is listed under its new path', S.Kind = ckRenamed);
  AssertTrue(S.Staged);
  AssertEquals('the new path of a rename gets the counts', 1, S.Added);

  S := FindStat(Stats, QuoteName);
  AssertTrue(S.Kind = ckModified);
  AssertEquals(1, S.Added);
  AssertEquals(0, S.Deleted);

  S := FindStat(Stats, 'del.txt');
  AssertTrue(S.Kind = ckDeleted);
  AssertEquals(1, S.Deleted);
  AssertTrue(S.Staged);

  S := FindStat(Stats, 'staged.txt');
  AssertTrue(S.Kind = ckModified);
  AssertTrue(S.Staged);
  AssertFalse(S.Unstaged);

  S := FindStat(Stats, 'new.txt');
  AssertTrue(S.Kind = ckUntracked);
  AssertEquals('an unterminated last line counts', 2, S.Added);
  AssertFalse(S.Staged or S.Unstaged);

  S := FindStat(Stats, 'bin.dat');
  AssertTrue(S.Kind = ckUntracked);
  AssertTrue(S.Binary);
  AssertEquals(0, S.Added);

  S := FindStat(Stats, 'newdir/sub/inner.txt');
  AssertTrue('a file in an untracked directory is listed by itself, not as the directory',
    S.Kind = ckUntracked);
  AssertEquals(1, S.Added);
end;

procedure TGitRepoTest.TestFileChanges;
var
  Lines: TStringList;
begin
  MakeHistory;
  WriteFile('a.txt', 'one'#10'zwei'#10'three'#10);
  WriteFile('new.txt', 'n1'#10'n2');
  Git(['rm', '-q', 'del.txt']);
  AssertTrue(FRepo.Open(FDir));
  Lines := TStringList.Create;
  try
    AssertTrue(FRepo.FileChanges('a.txt', Lines));
    AssertEquals(' one|-two|+zwei| three|', Joined(Lines));
    AssertTrue(FRepo.FileChanges('new.txt', Lines));
    AssertEquals('an untracked file is all new', '+n1|+n2|', Joined(Lines));
    AssertTrue('its last line has no line end', Lines.Objects[1] = NoNewlineMark);
    AssertTrue(Lines.Objects[0] = nil);
    WriteFile('new.txt', 'n1'#10'n2'#10);
    AssertTrue(FRepo.FileChanges('new.txt', Lines));
    AssertTrue('nor when it has', Lines.Objects[1] = nil);
    AssertTrue(FRepo.FileChanges('del.txt', Lines));
    AssertEquals('a deleted file is all gone', '-gone|', Joined(Lines));
    AssertTrue(FRepo.FileChanges('staged.txt', Lines));
    AssertEquals('an unchanged tracked file is shown as it is', ' old|', Joined(Lines));
  finally
    Lines.Free;
  end;
end;

procedure TGitRepoTest.TestIgnoreWhitespace;
var
  Lines: TStringList;
  Stats: TGittanFileStats;
begin
  MakeHistory;
  WriteFile('a.txt', 'one'#10'two  '#10'three'#10);
  AssertTrue(FRepo.Open(FDir));
  Lines := TStringList.Create;
  try
    AssertTrue(FRepo.FileChanges('a.txt', Lines));
    AssertEquals(' one|-two|+two  | three|', Joined(Lines));
    FRepo.IgnoreWhitespace := True;
    AssertTrue(FRepo.FileChanges('a.txt', Lines));
    AssertEquals('with -w the file has no changes', ' one| two  | three|', Joined(Lines));
    AssertTrue(FRepo.ChangeStats(Stats));
    AssertEquals(1, Length(Stats));
    AssertEquals(0, Stats[0].Added + Stats[0].Deleted);
  finally
    Lines.Free;
  end;
end;

procedure TGitRepoTest.TestSuppressBlankEmpty;
var
  Lines: TStringList;
begin
  Git(['init', '-q']);
  WriteFile('a.txt', 'one'#10#10'two'#10'three'#10);
  Commit('first');
  Git(['config', 'diff.suppressBlankEmpty', 'true']);
  WriteFile('a.txt', 'one'#10#10'two'#10'drei'#10);
  AssertTrue(FRepo.Open(FDir));
  Lines := TStringList.Create;
  try
    AssertTrue(FRepo.FileChanges('a.txt', Lines));
    AssertEquals('the blank context line is kept', ' one| | two|-three|+drei|',
      Joined(Lines));
  finally
    Lines.Free;
  end;
end;

procedure TGitRepoTest.TestUnbornRepository;
var
  Stats: TGittanFileStats;
  Lines: TStringList;
begin
  Git(['init', '-q']);
  WriteFile('first.txt', 'hello'#10);
  AssertTrue(FRepo.Open(FDir));
  AssertTrue('the branch is named before its first commit', FRepo.Branch <> '');
  AssertTrue(FRepo.ChangeStats(Stats));
  AssertEquals(1, Length(Stats));
  AssertTrue(Stats[0].Kind = ckUntracked);
  Git(['add', 'first.txt']);
  AssertTrue('the empty tree stands in for HEAD', FRepo.ChangeStats(Stats));
  AssertEquals(1, Length(Stats));
  AssertTrue(Stats[0].Kind = ckAdded);
  AssertEquals(1, Stats[0].Added);
  Lines := TStringList.Create;
  try
    AssertTrue(FRepo.FileChanges('first.txt', Lines));
    AssertEquals('+hello|', Joined(Lines));
  finally
    Lines.Free;
  end;
  AssertTrue(FRepo.Fingerprint <> '');
end;

procedure TGitRepoTest.TestBase;
var
  Stats: TGittanFileStats;
  Refs: TStringList;
begin
  MakeHistory;
  Git(['tag', 'first']);
  WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10);
  Commit('second');
  WriteFile('new.txt', 'n'#10);
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.ChangeStats(Stats));
  AssertEquals('against HEAD only the untracked file', 1, Length(Stats));

  FRepo.Base := 'first';
  AssertTrue(FRepo.ChangeStats(Stats));
  AssertEquals(2, Length(Stats));
  AssertTrue(FindStat(Stats, 'a.txt').Kind = ckModified);
  AssertEquals(1, FindStat(Stats, 'a.txt').Added);
  AssertFalse('no stage flags against a base', FindStat(Stats, 'a.txt').Staged);
  AssertTrue(FindStat(Stats, 'new.txt').Kind = ckUntracked);

  Refs := TStringList.Create;
  try
    AssertTrue(FRepo.Refs(Refs));
    AssertTrue(Refs.IndexOf('first') >= 0);
    AssertTrue(Refs.IndexOf(FRepo.Branch) >= 0);
  finally
    Refs.Free;
  end;

  FRepo.Base := 'no-such-ref';
  AssertFalse('an unknown base is an error', FRepo.ChangeStats(Stats));
  AssertTrue(FRepo.Error <> '');
end;

{ A range compares two commits: the work tree and its untracked files
  are out, a file without a diff comes from the right commit, and the
  three-dot form takes the branch's changes since the merge base. }
procedure TGitRepoTest.TestRange;
var
  Stats: TGittanFileStats;
  Lines: TStringList;
  Main: string;
begin
  AssertEquals('main..feature', ToggleRangeDots('main...feature'));
  AssertEquals('main...feature', ToggleRangeDots('main..feature'));
  AssertEquals('...HEAD~2', ToggleRangeDots('..HEAD~2'));
  AssertEquals('v1..', ToggleRangeDots('v1...'));
  AssertEquals('not a range', 'main', ToggleRangeDots('main'));
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  Main := FRepo.Branch;
  Git(['tag', 'first']);
  Git(['checkout', '-q', '-b', 'feature']);
  WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10);
  Commit('on feature');
  Git(['checkout', '-q', Main]);

  WriteFile('del.txt', 'gone'#10'later'#10);
  Commit('on main');
  WriteFile('new.txt', 'n'#10);

  FRepo.Base := 'first..feature';
  AssertTrue(FRepo.IsRange);
  AssertTrue(FRepo.ChangeStats(Stats));
  AssertEquals('only the commits count', 1, Length(Stats));
  AssertEquals('a.txt', Stats[0].Path);
  AssertEquals(1, Stats[0].Added);
  Lines := TStringList.Create;
  try
    AssertTrue(FRepo.FileChanges('a.txt', Lines));
    AssertEquals(4, Lines.Count);
    AssertEquals('+four', Lines[3]);
    { The merge base of main and feature is "first", so main's own
      commit is left out; del.txt has no diff and is read from feature. }
    FRepo.Base := Main + '...feature';
    AssertTrue(FRepo.ChangeStats(Stats));
    AssertEquals(1, Length(Stats));
    AssertEquals('a.txt', Stats[0].Path);
    AssertTrue(FRepo.FileChanges('del.txt', Lines));
    AssertEquals(1, Lines.Count);
    AssertEquals(' gone', Lines[0]);
    FRepo.Base := Main + '..feature';
    AssertTrue(FRepo.ChangeStats(Stats));
    AssertEquals('two commits apart', 2, Length(Stats));
  finally
    Lines.Free;
  end;
  AssertTrue(FRepo.Fingerprint <> '');
end;

{ The tabs of the line of AFingerprint that starts with APath and a tab. }
function TabsOfLine(const AFingerprint, APath: string): integer;
var
  Line: string;
  c: char;
begin
  Result := -1;
  for Line in AFingerprint.Split([#10]) do
    if Pos(APath + #9, Line) = 1 then
    begin
      Result := 0;
      for c in Line do
        if c = #9 then
          Inc(Result);
    end;
end;

{ The line of APath in AFingerprint. }
function LineOf(const AFingerprint, APath: string): string;
var
  Line: string;
begin
  Result := '';
  for Line in AFingerprint.Split([#10]) do
    if Pos(APath + #9, Line) = 1 then
      Exit(Line);
end;

procedure TGitRepoTest.TestFingerprint;

var
  A, B, Id: string;
  Stamp: TDateTime;
begin
  MakeHistory;
  WriteFile('a.txt', 'one'#10'zwei'#10'three'#10);
  WriteFile('new.txt', 'n'#10);
  AssertTrue(FRepo.Open(FDir));
  A := FRepo.Fingerprint;
  AssertTrue(A <> '');
  AssertEquals('stable while nothing changes', A, FRepo.Fingerprint);
  { An edit that keeps the size and the line count. }
  WriteFile('a.txt', 'one'#10'drei'#10'three'#10);
  B := FRepo.Fingerprint;
  AssertTrue('content change seen', A <> B);
  WriteFile('new.txt', 'm'#10);
  A := FRepo.Fingerprint;
  AssertTrue('untracked content change seen', A <> B);
  Git(['commit', '-q', '--amend', '--allow-empty', '-m', 'files again']);
  B := FRepo.Fingerprint;
  AssertTrue('a moved HEAD seen', A <> B);
  Git(['add', 'a.txt']);
  A := FRepo.Fingerprint;
  AssertTrue('staging seen', A <> B);
  { A fetch moves the upstream alone, which the ahead and behind counts
    follow. }
  Git(['branch', 'up']);
  Git(['branch', '-q', '--set-upstream-to=up']);
  A := FRepo.Fingerprint;
  Git(['update-ref', 'refs/heads/up', Trim(Git(['commit-tree', 'HEAD^{tree}', '-p', 'HEAD',
    '-m', 'fetched'])), 'HEAD']);
  B := FRepo.Fingerprint;
  AssertTrue('a moved upstream seen', A <> B);
  { A bisect started on a clean tree moves nothing else. }
  Git(['bisect', 'start']);
  A := FRepo.Fingerprint;
  AssertTrue('an operation begun seen', A <> B);
  Git(['bisect', 'reset']);
  A := FRepo.Fingerprint;
  { A stash made, and one dropped from under the top, which leaves the
    tip as it was. }
  Id := Trim(Git(['stash', 'create']));
  AssertEquals('a stash commit', 40, Length(Id));
  Git(['stash', 'store', '-m', 'one', Trim(Git(['commit-tree', Id + '^{tree}', '-p', Id + '^1',
    '-p', Id + '^2', '-m', 'another stash']))]);
  Git(['stash', 'store', '-m', 'two', Id]);
  B := FRepo.Fingerprint;
  AssertTrue('a stash seen', A <> B);
  Git(['stash', 'drop', '-q', 'stash@{1}']);
  A := FRepo.Fingerprint;
  AssertTrue('a stash dropped under the top seen', A <> B);
  { HEAD detached, on no branch for-each-ref could mark, and moved there
    to a commit of the same tree. }
  Git(['checkout', '-q', '--detach']);
  B := FRepo.Fingerprint;
  AssertTrue('a detached HEAD seen', A <> B);
  Git(['update-ref', '--no-deref', 'HEAD', Trim(Git(['commit-tree', 'HEAD^{tree}', '-p', 'HEAD',
    '-m', 'detached'])), 'HEAD']);
  A := FRepo.Fingerprint;
  AssertTrue('a detached HEAD moved seen', A <> B);
  Git(['checkout', '-q', '-']);
  B := FRepo.Fingerprint;
  AssertTrue('back on the branch seen', A <> B);
  { A tag made in a terminal. }
  Git(['tag', 'seen']);
  A := FRepo.Fingerprint;
  AssertTrue('a tag seen', A <> B);
  { A remote added outside, which the forge is found by. }
  A := FRepo.Fingerprint;
  Git(['remote', 'add', 'origin', 'https://github.com/o/r.git']);
  B := FRepo.Fingerprint;
  AssertTrue('a remote added seen', A <> B);
  { A file the config includes, changed alone: the push goes elsewhere
    with no file of the repository's changed. }
  WriteFile('.git/include.cfg', '[branch "main"]'#10#9'pushRemote = origin'#10);
  Git(['config', 'include.path', 'include.cfg']);
  A := FRepo.Fingerprint;
  AssertEquals('stable with an include', A, FRepo.Fingerprint);
  WriteFile('.git/include.cfg', '[branch "main"]'#10#9'pushRemote = backup-remote'#10);
  B := FRepo.Fingerprint;
  AssertTrue('an included file changed seen', A <> B);
  { Between two commits the files on disk count not, the repository's
    own settings do, and the personal commands file in .git, which no
    status lists. }
  FRepo.Base := 'HEAD..HEAD';
  A := FRepo.Fingerprint;
  WriteFile('.gittan/repo.toml', '[commit]'#10'subject-max = 60'#10);
  B := FRepo.Fingerprint;
  AssertTrue('repo.toml seen in a range', A <> B);
  WriteFile('.git/gittan/commands.toml', '[commands.x]'#10'run = "echo"'#10);
  A := FRepo.Fingerprint;
  AssertTrue('the personal file seen', A <> B);
  WriteFile('a.txt', 'changed in the work tree'#10);
  AssertEquals('a work tree file not, in a range', A, FRepo.Fingerprint);
  { A file written now is hashed, one an hour old not (a 512 MB file
    made every poll take 1.7 s): a write after it gives a newer time. }
  FRepo.Base := '';
  WriteFile('new.txt', 'k'#10);
  AssertEquals('fresh: time, size and hash', 3, TabsOfLine(FRepo.Fingerprint, 'new.txt'));
  AssertEquals(0, FileSetDate(FDir + PathDelim + 'new.txt', DateTimeToFileDate(Now - 1 / 24)));
  AssertEquals('old: time and size', 2, TabsOfLine(FRepo.Fingerprint, 'new.txt'));
  { A write of the same size at the same time as one hashed while fresh,
    seen only once the file has settled: it is hashed once more then. }
  { The stamp as the file system keeps it: Windows's file dates go by
    two seconds, so Now less a little could already be past fresh. }
  Stamp := FileDateToDateTime(DateTimeToFileDate(Now));
  WriteFile('new.txt', 'k'#10);
  AssertEquals(0, FileSetDate(FDir + PathDelim + 'new.txt', DateTimeToFileDate(Stamp)));
  A := LineOf(FRepo.Fingerprint, 'new.txt');
  WriteFile('new.txt', 'j'#10);
  AssertEquals(0, FileSetDate(FDir + PathDelim + 'new.txt', DateTimeToFileDate(Stamp)));
  Sleep(3200);
  B := LineOf(FRepo.Fingerprint, 'new.txt');
  AssertEquals('settled: hashed', 3, TabsOfLine(B + #10, 'new.txt'));
  AssertTrue('the write seen once settled', A <> B);
  AssertEquals('and then kept', B, LineOf(FRepo.Fingerprint, 'new.txt'));
end;

{ A snapshot holds the untracked files, and the whole tree comparison
  against it sees only what changed since: an untracked file it holds is
  no change, a new one is added, a deleted one deleted; the repository's
  own index stays as it was. }
{ A repository with nothing staged since init has no index file; the
  temporary index must then be absent, not empty, which git refuses
  (GetTempFileName makes the file on Windows). }
procedure TGitRepoTest.TestSnapshotNoIndex;
var
  Id: string;
  Stats: TGittanFileStats;
begin
  Git(['init', '-q']);
  WriteFile('a.txt', 'a'#10);
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.Error, FRepo.TakeSnapshot(Id));
  AssertTrue('a.txt is in the snapshot', Pos('a.txt', Git(['ls-tree', '--name-only', Id])) > 0);
  FRepo.Base := Id;
  FRepo.WholeTree := True;
  AssertTrue(FRepo.Error, FRepo.ChangeStats(Stats));
  AssertEquals('nothing since the snapshot', 0, Length(Stats));
end;

procedure TGitRepoTest.TestSnapshot;
var
  Id, Porcelain: string;
  Stats: TGittanFileStats;
  Lines: TStringList;
begin
  MakeHistory;
  WriteFile('a.txt', 'one'#10'zwei'#10'three'#10);
  WriteFile('new.txt', 'n'#10);
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.TakeSnapshot(Id));
  AssertEquals('a full id', 40, Length(Id));
  AssertTrue(FRepo.HasCommit(Id));
  AssertFalse(FRepo.HasCommit('no-such-ref'));
  Porcelain := Git(['status', '--porcelain']);
  AssertTrue('new.txt still untracked', Pos('?? new.txt', Porcelain) > 0);
  AssertTrue('a.txt still unstaged', Pos(' M a.txt', Porcelain) > 0);

  FRepo.Base := Id;
  FRepo.WholeTree := True;
  AssertTrue(FRepo.ChangeStats(Stats));
  AssertEquals('nothing since the snapshot', 0, Length(Stats));

  WriteFile('new.txt', 'n'#10'm'#10);
  WriteFile('later.txt', 'l'#10);
  DeleteFile(IncludeTrailingPathDelimiter(FDir) + 'del.txt');
  AssertTrue(FRepo.ChangeStats(Stats));
  AssertEquals(3, Length(Stats));
  AssertTrue(FindStat(Stats, 'new.txt').Kind = ckModified);
  AssertEquals(1, FindStat(Stats, 'new.txt').Added);
  AssertTrue('new since the snapshot is added, not untracked',
    FindStat(Stats, 'later.txt').Kind = ckAdded);
  AssertEquals(1, FindStat(Stats, 'later.txt').Added);
  AssertTrue(FindStat(Stats, 'del.txt').Kind = ckDeleted);
  Lines := TStringList.Create;
  try
    AssertTrue(FRepo.FileChanges('new.txt', Lines));
    AssertEquals(' n|+m|', Joined(Lines));
    AssertTrue(FRepo.FileChanges('later.txt', Lines));
    AssertEquals('+l|', Joined(Lines));
  finally
    Lines.Free;
  end;
  Porcelain := Git(['status', '--porcelain']);
  AssertTrue('later.txt untracked for git', Pos('?? later.txt', Porcelain) > 0);

  { Without WholeTree the snapshot's untracked file reads as deleted and
    untracked at once: what WholeTree is for. }
  FRepo.WholeTree := False;
  AssertTrue(FRepo.ChangeStats(Stats));
  AssertTrue(FindStat(Stats, 'later.txt').Kind = ckUntracked);
end;

procedure TGitRepoTest.TestFiles;
var
  L: TStringList;
begin
  MakeHistory;
  WriteFile('new/untracked.txt', 'x');
  WriteFile('ignored.log', 'x');
  WriteFile('.gitignore', '*.log'#10);
  AssertTrue(FRepo.Open(FDir));
  L := TStringList.Create;
  try
    AssertTrue(FRepo.Files(L));
    AssertTrue('tracked file listed', L.IndexOf('a.txt') >= 0);
    AssertTrue('untracked file listed', L.IndexOf('new/untracked.txt') >= 0);
    AssertTrue('ignore file listed', L.IndexOf('.gitignore') >= 0);
    AssertEquals('ignored file left out', -1, L.IndexOf('ignored.log'));
  finally
    L.Free;
  end;
end;

{ Whole words over the tracked and untracked files, as path, row and
  text; case only on request; no match is an empty success. }
procedure TGitRepoTest.TestGrep;
var
  Words: TStringList;
  Output: string;
begin
  MakeHistory;
  WriteFile('b.txt', 'twofold'#10'Two words'#10);
  WriteFile('new/u.txt', 'two'#10);
  { A user's color setting must not reach the output that is parsed. }
  Git(['config', 'color.grep', 'always']);
  AssertTrue(FRepo.Open(FDir));
  Words := TStringList.Create;
  try
    Words.Add('two');
    AssertTrue(FRepo.Grep(Words, False, Output));
    AssertTrue('tracked row', Pos('a.txt'#0'2'#0'two'#10, Output) > 0);
    AssertTrue('untracked row', Pos('new/u.txt'#0'1'#0'two'#10, Output) > 0);
    AssertEquals('whole words only', 0, Pos('twofold', Output));
    AssertEquals('case kept', 0, Pos('Two words', Output));
    AssertTrue(FRepo.Grep(Words, True, Output));
    AssertTrue('case ignored', Pos('b.txt'#0'2'#0'Two words'#10, Output) > 0);
    Words[0] := 'nothingatall';
    AssertTrue('no match is no failure', FRepo.Grep(Words, False, Output));
    AssertEquals('', Output);
  finally
    Words.Free;
  end;
end;

{ Each side of a diff blamed in its version: the base names the commit
  of every line, the work tree the uncommitted ones under zeros. An
  untracked file cannot be blamed. }
procedure TGitRepoTest.TestBlame;
var
  Output, Left, Right, Head: string;
begin
  MakeHistory;
  Git(['tag', 'first']);
  WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10);
  Commit('second');
  WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10'five'#10);
  WriteFile('new.txt', 'n'#10);
  AssertTrue(FRepo.Open(FDir));
  Head := Trim(Git(['rev-parse', 'HEAD']));

  FRepo.DiffSides(Left, Right);
  AssertEquals('HEAD', Left);
  AssertEquals('the work tree', '', Right);
  AssertTrue(FRepo.Blame('a.txt', '', Output));
  AssertTrue('the commit of line four', Pos(Head + ' 4 4', Output) > 0);
  AssertTrue('line five is not committed',
    Pos(StringOfChar('0', 40) + ' 5 5', Output) > 0);
  AssertTrue(Pos('author Gittan Test', Output) > 0);
  AssertTrue(Pos('summary second', Output) > 0);

  AssertTrue(FRepo.Blame('a.txt', 'first', Output));
  AssertTrue('three lines in the first commit', Pos(' 3 3', Output) > 0);
  AssertFalse(Pos(' 4 4', Output) > 0);
  AssertTrue(Pos('summary files', Output) > 0);

  AssertFalse('untracked', FRepo.Blame('new.txt', '', Output));
  AssertFalse('not in the commit', FRepo.Blame('new.txt', 'first', Output));

  FRepo.Base := 'first..HEAD';
  FRepo.DiffSides(Left, Right);
  AssertEquals('first', Left);
  AssertEquals('HEAD', Right);

  { A three-dot range is diffed from the merge base, not from its left
    end. }
  Git(['tag', 'second']);
  Git(['checkout', '-q', '-f', 'first']);
  WriteFile('b.txt', 'b'#10);
  Commit('third');
  Git(['tag', 'third']);
  FRepo.Base := 'second...third';
  FRepo.DiffSides(Left, Right);
  AssertEquals('the merge base', Trim(Git(['rev-parse', 'first'])), Left);
  AssertEquals('third', Right);
end;

{ The blame of a repository with SHA-256 ids reads as one with SHA-1. }
procedure TGitRepoTest.TestBlameSha256;
var
  Output, Head: string;
  Blame: TGittanBlame;
begin
  Git(['init', '-q', '--object-format=sha256']);
  WriteFile('a.txt', 'one'#10'two'#10);
  Commit('first');
  WriteFile('a.txt', 'one'#10'two'#10'three'#10);
  AssertTrue(FRepo.Open(FDir));
  Head := Trim(Git(['rev-parse', 'HEAD']));
  AssertEquals(64, Length(Head));
  AssertTrue(FRepo.Blame('a.txt', '', Output));
  Blame := TGittanBlame.Create;
  try
    AssertTrue(Blame.Parse(Output));
    AssertEquals(3, Blame.LineCount);
    AssertEquals(Head, Blame.Commits[Blame.CommitOf(1)].Hash);
    AssertEquals('first', Blame.Commits[Blame.CommitOf(2)].Summary);
    AssertTrue(Blame.Commits[Blame.CommitOf(3)].Uncommitted);
  finally
    Blame.Free;
  end;
end;

{ Nothing is written to git, so a hook or alias that reads its input
  gets the end of it at once rather than waiting for ever. }
procedure TGitRepoTest.TestInputClosed;
var
  Output, Err: string;
begin
  AssertTrue(Err, RunGitIn(FDir, ['-c', 'alias.readall=!cat; echo read', 'readall'],
    Output, Err));
  AssertEquals('read', Trim(Output));
end;

{ A tool that ends without reading its input while a process it left
  behind holds the pipe, as a hook's background job may: RunTool
  returns at once rather than when that process ends. }
procedure TGitRepoTest.TestInputHeldElsewhere;
{$IFDEF UNIX}
var
  Output, Err: string;
  Code: integer;
  Started: QWord;
{$ENDIF}
begin
  {$IFDEF UNIX}
  Started := GetTickCount64;
  AssertTrue(RunTool('/bin/sh', '', ['-c', 'exec 3<&0; sleep 4 <&3 3<&- >/dev/null 2>&1 & exit 0'],
    [], [], Output, Err, Code, nil, StringOfChar('a', 4 * 1024 * 1024)));
  AssertEquals(0, Code);
  AssertTrue('returned in ' + IntToStr(GetTickCount64 - Started) + ' ms',
    GetTickCount64 - Started < 2500);
  {$ENDIF}
  {$IFNDEF UNIX}
  Ignore('not on Windows');
  {$ENDIF}
end;

{ A process started through SpawnProcess keeps its pipes from what is
  started after it: its ends are closed on exec. One without pipes
  starts too. }
procedure TGitRepoTest.TestSpawnCloseOnExec;
{$IFDEF UNIX}
var
  P: TProcess;
{$ENDIF}
begin
  {$IFDEF UNIX}
  P := TProcess.Create(nil);
  try
    P.Executable := '/bin/cat';
    P.Options := [poUsePipes];
    SpawnProcess(P);
    AssertEquals('input', 1, FpFcntl(P.Input.Handle, F_GETFD) and 1);
    AssertEquals('output', 1, FpFcntl(P.Output.Handle, F_GETFD) and 1);
    AssertEquals('stderr', 1, FpFcntl(P.Stderr.Handle, F_GETFD) and 1);
    P.CloseInput;
    P.WaitOnExit;
  finally
    P.Free;
  end;
  P := TProcess.Create(nil);
  try
    P.Executable := '/bin/sh';
    P.Parameters.Add('-c');
    P.Parameters.Add('exit 0');
    P.Options := [poWaitOnExit];
    SpawnProcess(P);
    AssertEquals(0, P.ExitStatus);
  finally
    P.Free;
  end;
  {$ENDIF}
  {$IFNDEF UNIX}
  Ignore('not on Windows');
  {$ENDIF}
end;

{ A file touched but not changed: the index's time is old, which
  diff-files reports, until RefreshIndex; not while index.lock is
  there. }
procedure TGitRepoTest.TestRefreshIndex;
var
  Lock: string;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  Git(['update-index', '-q', '--refresh']);
  AssertEquals('', Trim(Git(['diff-files', '--name-only'])));
  FileSetDate(IncludeTrailingPathDelimiter(FDir) + 'a.txt',
    DateTimeToFileDate(Now - 1));
  AssertEquals('stale', 'a.txt', Trim(Git(['diff-files', '--name-only'])));
  Lock := IncludeTrailingPathDelimiter(FDir) + '.git' + PathDelim + 'index.lock';
  WriteFile('.git' + PathDelim + 'index.lock', '');
  try
    AssertFalse('not while locked', FRepo.RefreshIndex);
    AssertEquals('still stale', 'a.txt', Trim(Git(['diff-files', '--name-only'])));
  finally
    DeleteFile(Lock);
  end;
  AssertTrue(FRepo.RefreshIndex);
  AssertEquals('known again', '', Trim(Git(['diff-files', '--name-only'])));
end;

{ The range of a commit runs from its parent; a root commit, which has
  none, from the empty tree, so every file of it reads as added. }
procedure TGitRepoTest.TestRemoteFor;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  AssertEquals('', FRepo.RemoteFor('foo/bar'));
  Git(['remote', 'add', 'upstream', 'https://github.com/Foo/Bar.git']);
  Git(['remote', 'add', 'origin', 'git@github.com:me/bar.git']);
  AssertEquals('upstream', FRepo.RemoteFor('foo/bar'));
  AssertEquals('origin', FRepo.RemoteFor('me/bar'));
  { Unknown: origin when there is one, else the first remote git lists. }
  AssertEquals('origin', FRepo.RemoteFor('nobody/nothing'));
  AssertEquals('origin', FRepo.RemoteFor(''));
  { HasRemoteFor never falls back, and wants the whole path. }
  AssertTrue(FRepo.HasRemoteFor('foo/bar'));
  AssertTrue(FRepo.HasRemoteFor('ME/BAR'));
  AssertFalse(FRepo.HasRemoteFor('foo/ba'));
  AssertFalse(FRepo.HasRemoteFor('nobody/nothing'));
  AssertFalse(FRepo.HasRemoteFor(''));
  Git(['remote', 'remove', 'origin']);
  AssertEquals('upstream', FRepo.RemoteFor('nobody/nothing'));
  AssertFalse(FRepo.HasRemoteFor('me/bar'));
  { Another owner whose name ends with the one asked for is not it. }
  Git(['remote', 'add', 'fork', 'https://github.com/notme/bar.git']);
  AssertFalse(FRepo.HasRemoteFor('me/bar'));
  AssertEquals('upstream', FRepo.RemoteFor('me/bar'));
  AssertTrue(FRepo.HasRemoteFor('notme/bar'));
end;

procedure TGitRepoTest.TestUserName;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  Git(['config', 'user.name', '  Björn Lindh ']);
  AssertEquals('Björn Lindh', FRepo.UserName);
  AssertTrue(FRepo.SetIdentity('Gittan Test', 'test@example.invalid', False));
  AssertEquals('Gittan Test', FRepo.UserName);
  AssertEquals('test@example.invalid', FRepo.UserEmail);
  AssertTrue(FRepo.HasLocalIdentity);
  Git(['config', '--unset', 'user.name']);
  Git(['config', '--unset', 'user.email']);
  AssertFalse(FRepo.HasLocalIdentity);
  { A key with several values is replaced, and the global choice takes
    every local one out (the global config is the test's own, see
    gittantests.lpr). }
  Git(['config', '--add', 'user.name', 'Someone Else']);
  Git(['config', '--add', 'user.name', 'Someone Else']);
  AssertTrue('local over two', FRepo.SetIdentity('Gittan Local', 'local@example.invalid', False));
  AssertEquals('Gittan Local', FRepo.UserName);
  Git(['config', '--add', 'user.name', 'Someone Else']);
  AssertTrue('global over two', FRepo.SetIdentity('Gittan Global', 'global@example.invalid', True));
  AssertFalse('local left', FRepo.HasLocalIdentity);
  AssertEquals('Gittan Global', FRepo.UserName);
  AssertEquals('global@example.invalid', FRepo.UserEmail);
end;

{ The bytes come back as they are, a NUL and a CR LF included. }
procedure TGitRepoTest.TestFileBlob;
var
  Data: RawByteString;
begin
  MakeHistory;
  WriteFile('pic.bin', 'one'#0#13#10'two');
  Git(['add', 'pic.bin']);
  Git(['commit', '-q', '-m', 'Add pic']);
  WriteFile('pic.bin', 'three');
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.FileBlob('pic.bin', 'HEAD', Data));
  AssertEquals('one'#0#13#10'two', Data);
  AssertTrue(FRepo.FileBlob('pic.bin', '', Data));
  AssertEquals('three', Data);
  AssertFalse(FRepo.FileBlob('none.bin', 'HEAD', Data));
  AssertFalse(FRepo.FileBlob('none.bin', '', Data));
end;

procedure TGitRepoTest.TestFileSize;
var
  Size: int64;
  {$ifdef unix}Info: TSearchRec;{$endif}
begin
  MakeHistory;
  WriteFile('pic.bin', 'one'#0#13#10'two');
  Git(['add', 'pic.bin']);
  Git(['commit', '-q', '-m', 'Add pic']);
  WriteFile('pic.bin', 'three');
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.FileSize('pic.bin', 'HEAD', Size));
  AssertEquals(9, Size);
  AssertTrue(FRepo.FileSize('pic.bin', '', Size));
  AssertEquals(5, Size);
  AssertFalse(FRepo.FileSize('none.bin', 'HEAD', Size));
  AssertFalse(FRepo.FileSize('none.bin', '', Size));
  {$ifdef unix}
  { A name FindFirst reads as a pattern is that file alone, not a
    neighbour it matches; Windows allows no * in a name. }
  WriteFile('aXb.bin', 'neighbour');
  AssertFalse('gone, the neighbour aside', FRepo.FileSize('a*b.bin', '', Size));
  WriteFile('a*b.bin', 'ab');
  AssertTrue(FRepo.FileSize('a*b.bin', '', Size));
  AssertEquals(2, Size);
  { Found after the neighbours it matches, whichever the folder lists
    first. }
  WriteFile('a0b.bin', 'zero');
  WriteFile('azb.bin', 'zed');
  AssertTrue(FRepo.FileSize('a*b.bin', '', Size));
  AssertEquals(2, Size);
  AssertTrue(StatExact(FDir + PathDelim + 'a*b.bin', Info));
  AssertEquals('a*b.bin', Info.Name);
  FindClose(Info);
  {$endif}
  {$ifdef darwin}
  { A folder that spells a name otherwise (case does not count on
    macOS's file system) still has the file. }
  AssertTrue('another case', StatExact(FDir + PathDelim + 'PIC.BIN', Info));
  FindClose(Info);
  {$endif}
  AssertTrue(IsBinaryFile(FDir + PathDelim + 'pic.bin') = False);
  WriteFile('pic.bin', 'a'#0'b');
  AssertTrue(IsBinaryFile(FDir + PathDelim + 'pic.bin'));
  AssertFalse(IsBinaryFile(FDir + PathDelim + 'none.bin'));
end;

function LfsPointer(const AOid: string; ASize: int64): string;
begin
  Result := 'version https://git-lfs.github.com/spec/v1'#10'oid sha256:' + AOid + #10 +
    'size ' + IntToStr(ASize) + #10;
end;

procedure TGitRepoTest.TestLfsPointer;
var
  Oid: string;
  Size: int64;
begin
  AssertTrue(ParseLfsPointer(LfsPointer(StringOfChar('a', 64), 12345), Oid, Size));
  AssertEquals(StringOfChar('a', 64), Oid);
  AssertEquals(12345, Size);
  AssertTrue('an extension', ParseLfsPointer('version https://git-lfs.github.com/spec/v1'#10 +
    'ext-0-foo sha256:' + StringOfChar('c', 64) + #10'oid sha256:' + StringOfChar('b', 64) +
    #10'size 0'#10, Oid, Size));
  AssertEquals(StringOfChar('b', 64), Oid);
  AssertEquals(0, Size);
  AssertTrue('hawser', ParseLfsPointer('version https://hawser.github.com/spec/v1'#10 +
    'oid sha256:' + StringOfChar('1', 64) + #10'size 3'#10, Oid, Size));
  AssertFalse('no last line feed', ParseLfsPointer(Copy(LfsPointer(StringOfChar('a', 64), 1),
    1, 108), Oid, Size));
  AssertEquals('', Oid);
  AssertFalse('another version', ParseLfsPointer(StringReplace(LfsPointer(StringOfChar('a', 64), 1),
    'v1', 'v2', []), Oid, Size));
  AssertFalse('upper case', ParseLfsPointer(LfsPointer(StringOfChar('A', 64), 1), Oid, Size));
  AssertFalse('short oid', ParseLfsPointer(LfsPointer(StringOfChar('a', 63), 1), Oid, Size));
  AssertFalse('negative size', ParseLfsPointer(LfsPointer(StringOfChar('a', 64), -1), Oid, Size));
  AssertFalse('no size', ParseLfsPointer('version https://git-lfs.github.com/spec/v1'#10 +
    'oid sha256:' + StringOfChar('a', 64) + #10, Oid, Size));
  AssertFalse('too long', ParseLfsPointer(LfsPointer(StringOfChar('a', 64), 1) +
    'x-pad ' + StringOfChar('x', 1000) + #10, Oid, Size));
  AssertFalse('text', ParseLfsPointer('version 1'#10, Oid, Size));
  AssertFalse('empty', ParseLfsPointer('', Oid, Size));
end;

{ git-lfs is not needed: without its filter git keeps the pointer as it
  is, which is what git holds with it, and the object is put in the
  store by hand. }
procedure TGitRepoTest.TestLfsFiles;
var
  Lines: TStringList;
  Enc: string;
  OldOid, NewOid: string;
  Data: RawByteString;
  Size: int64;
  Missing: boolean;
  Stats: TGittanFileStats;
  Tree: TGittanRepo;
  State: TGittanLfsState;

  procedure Store(const AOid, AContent: string);
  var
    Stream: TFileStream;
  begin
    ForceDirectories(ExtractFileDir(FRepo.LfsObjectFile(AOid)));
    Stream := TFileStream.Create(FRepo.LfsObjectFile(AOid), fmCreate);
    try
      Stream.WriteBuffer(AContent[1], Length(AContent));
    finally
      Stream.Free;
    end;
  end;

begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.LfsState(State));
  AssertEquals('no file in Git LFS', 0, State.Files);
  AssertFalse('not looked for without one', State.Installed);
  OldOid := StringOfChar('a', 64);
  NewOid := StringOfChar('b', 64);
  WriteFile('.gitattributes', '*.psd filter=lfs diff=lfs merge=lfs -text'#10);
  WriteFile('art.psd', LfsPointer(OldOid, 9));
  Commit('Add art');
  WriteFile('art.psd', LfsPointer(NewOid, 7));
  AssertTrue(FRepo.Open(FDir));
  WriteFile('real.psd', 'real'#0'content');
  Git(['add', 'real.psd']);
  Git(['commit', '-q', '-m', 'Add art']);
  AssertTrue(FRepo.LfsState(State));
  AssertEquals(2, State.Files);
  AssertEquals('the pointer in the work tree', 1, State.Pointers);
  AssertEquals('art.psd real.psd', string.Join(' ', State.Lockable));
  AssertEquals(FindTool('git-lfs') <> '', State.Installed);
  AssertFalse('the tests'' config has no filter', State.SetUp);
  Git(['config', 'filter.lfs.process', 'git-lfs filter-process']);
  AssertTrue(FRepo.LfsState(State));
  AssertTrue(State.SetUp);
  Git(['config', '--unset', 'filter.lfs.process']);
  Git(['rm', '-q', 'real.psd']);
  Git(['commit', '-q', '-m', 'Drop the real one']);
  { A lockable file outside Git LFS may be locked too, once. }
  WriteFile('.gitattributes', '*.psd filter=lfs diff=lfs merge=lfs -text'#10 +
    '*.psd lockable'#10'plan.txt lockable'#10);
  WriteFile('plan.txt', 'plan'#10);
  Git(['add', '.gitattributes', 'plan.txt']);
  AssertTrue(FRepo.LfsState(State));
  AssertEquals(1, State.Files);
  AssertEquals('art.psd plan.txt', string.Join(' ', State.Lockable));
  Git(['rm', '-q', '--cached', 'plan.txt']);
  WriteFile('.gitattributes', '*.psd filter=lfs diff=lfs merge=lfs -text'#10);
  Git(['add', '.gitattributes']);
  DeleteFile(FDir + PathDelim + 'plan.txt');
  AssertEquals(ExpandFileName(IncludeTrailingPathDelimiter(FRepo.GitDir) + 'lfs') + PathDelim +
    'objects' + PathDelim + 'aa' + PathDelim + 'aa' + PathDelim + OldOid,
    FRepo.LfsObjectFile(OldOid));
  { Not downloaded: the pointer. }
  AssertTrue(FRepo.FileBlob('art.psd', 'HEAD', Data));
  AssertEquals(LfsPointer(OldOid, 9), Data);
  AssertTrue(FRepo.FileBlob('art.psd', '', Data));
  AssertEquals(LfsPointer(NewOid, 7), Data);
  AssertTrue(FRepo.LfsMissing('art.psd', 'HEAD'));
  AssertTrue(FRepo.LfsMissing('art.psd', ''));
  AssertFalse(FRepo.LfsMissing('a.txt', 'HEAD'));
  AssertFalse(FRepo.LfsMissing('a.txt', ''));
  AssertFalse(FRepo.LfsMissing('none.psd', 'HEAD'));
  { FileSize tells the same, from the one read of the pointer. }
  AssertTrue(FRepo.FileSize('art.psd', 'HEAD', Size, Missing));
  AssertEquals(9, Size);
  AssertTrue(Missing);
  AssertTrue(FRepo.FileSize('a.txt', '', Size, Missing));
  AssertFalse(Missing);
  Store(OldOid, 'old'#0'image');
  Store(NewOid, 'new'#0'img');
  AssertFalse(FRepo.LfsMissing('art.psd', 'HEAD'));
  AssertFalse(FRepo.LfsMissing('art.psd', ''));
  AssertTrue(FRepo.FileBlob('art.psd', 'HEAD', Data));
  AssertEquals('old'#0'image', Data);
  AssertTrue(FRepo.FileBlob('art.psd', '', Data));
  AssertEquals('new'#0'img', Data);
  { By the object's own size, whatever the pointer gives. }
  Store(OldOid, 'larger than the 9 of its pointer');
  Store(NewOid, 'larger than the 7 of its pointer');
  AssertFalse('a commit''s', FRepo.FileBlob('art.psd', 'HEAD', Data, 9));
  AssertEquals('', Data);
  AssertFalse('the work tree''s', FRepo.FileBlob('art.psd', '', Data, 9));
  AssertEquals('', Data);
  AssertTrue('as large as may be', FRepo.FileBlob('art.psd', 'HEAD', Data, 32));
  AssertEquals(32, Length(Data));
  { Text on both sides, read through the pointers. }
  Store(OldOid, #$FF#$FE'a'#0#10#0);
  Store(NewOid, #$FF#$FE'b'#0#10#0);
  Lines := TStringList.Create;
  try
    AssertTrue(FRepo.Error, FRepo.DecodedChanges('art.psd', False, Lines, Enc));
    AssertEquals('-a|+b|', Joined(Lines));
  finally
    Lines.Free;
  end;
  Store(OldOid, 'old'#0'image');
  Store(NewOid, 'new'#0'img');
  AssertTrue(FRepo.FileSize('art.psd', 'HEAD', Size, Missing));
  AssertFalse(Missing);
  AssertTrue(FRepo.FileSize('art.psd', 'HEAD', Size));
  AssertEquals(9, Size);
  AssertTrue(FRepo.FileSize('art.psd', '', Size));
  AssertEquals(7, Size);
  AssertTrue(FRepo.FileSize('a.txt', 'HEAD', Size));
  AssertEquals(14, Size);
  { Binary, not the pointers' lines. }
  AssertTrue(FRepo.ChangeStats(Stats));
  AssertTrue(FindStat(Stats, 'art.psd').Binary);
  AssertEquals(0, FindStat(Stats, 'art.psd').Added);
  { A linked worktree reads the store of the common folder. }
  Git(['worktree', 'add', '-q', 'wt']);
  Tree := TGittanRepo.Create;
  try
    AssertTrue(Tree.Open(FDir + PathDelim + 'wt'));
    AssertTrue(Tree.FileBlob('art.psd', 'HEAD', Data));
    AssertEquals('old'#0'image', Data);
  finally
    Tree.Free;
  end;
  { The store folder is found once per open: lfs.storage set later
    counts from the next. }
  Git(['config', 'lfs.storage', 'elsewhere']);
  AssertTrue(FRepo.Open(FDir));
  AssertEquals(ExpandFileName(IncludeTrailingPathDelimiter(FRepo.GitDir) + 'elsewhere') + PathDelim +
    'objects' + PathDelim + 'aa' + PathDelim + 'aa' + PathDelim + OldOid,
    FRepo.LfsObjectFile(OldOid));
  AssertTrue(FRepo.FileBlob('art.psd', 'HEAD', Data));
  AssertEquals(LfsPointer(OldOid, 9), Data);
end;

{ With git-lfs (GitHub's runners have it) a real download from a remote
  in a folder, which git-lfs serves itself; without it the message that
  says so. The clone checks out with smudge skipped, as
  GIT_LFS_SKIP_SMUDGE would, so only pointers come. }
procedure TGitRepoTest.TestLfsDownload;
var
  Data: RawByteString;
  State: TGittanLfsState;
begin
  Git(['init', '-q', 'up']);
  if FindTool('git-lfs') = '' then
  begin
    AssertTrue(FRepo.Open(FDir + PathDelim + 'up'));
    AssertFalse(FRepo.LfsDownload('art.psd', ['']));
    AssertTrue(FRepo.Error, Pos('Git LFS is not installed', FRepo.Error) = 1);
    Exit;
  end;
  Git(['-C', 'up', 'lfs', 'install', '--local']);
  WriteFile('up/.gitattributes', '*.psd filter=lfs diff=lfs merge=lfs -text'#10);
  WriteFile('up/art.psd', 'one'#0'image');
  WriteFile('up/a,b [v2].psd', 'odd'#0'name');
  Git(['-C', 'up', 'add', '-A']);
  Git(['-C', 'up', 'commit', '-q', '-m', 'one']);
  WriteFile('up/art.psd', 'two'#0'image!');
  Git(['-C', 'up', 'commit', '-q', '-a', '-m', 'two']);
  Git(['clone', '-q', '--no-checkout', 'up', 'down']);
  Git(['-C', 'down', 'lfs', 'install', '--local', '--skip-smudge']);
  Git(['-C', 'down', 'reset', '-q', '--hard']);
  Git(['-C', 'down', 'lfs', 'install', '--local', '--force']);
  AssertTrue(FRepo.Open(FDir + PathDelim + 'down'));
  AssertTrue(FRepo.LfsMissing('art.psd', ''));
  AssertTrue(FRepo.LfsMissing('art.psd', 'HEAD~1'));
  AssertTrue(FRepo.Error, FRepo.LfsDownload('art.psd', ['HEAD~1', '']));
  AssertFalse(FRepo.LfsMissing('art.psd', ''));
  AssertFalse(FRepo.LfsMissing('art.psd', 'HEAD~1'));
  AssertTrue(FRepo.FileBlob('art.psd', '', Data));
  AssertEquals('two'#0'image!', Data);
  AssertTrue(FRepo.FileBlob('art.psd', 'HEAD~1', Data));
  AssertEquals('one'#0'image', Data);
  { A name git-lfs would read as two patterns, one with a set in it. }
  AssertTrue(FRepo.LfsMissing('a,b [v2].psd', ''));
  AssertTrue(FRepo.Error, FRepo.LfsDownload('a,b [v2].psd', ['']));
  AssertFalse(FRepo.LfsMissing('a,b [v2].psd', ''));
  AssertTrue(FRepo.FileBlob('a,b [v2].psd', '', Data));
  AssertEquals('odd'#0'name', Data);
  { The whole work tree again: a pointer back in place of the file. }
  Git(['-C', 'down', 'lfs', 'install', '--local', '--skip-smudge']);
  DeleteFile(FDir + PathDelim + 'down' + PathDelim + 'art.psd');
  Git(['-C', 'down', 'checkout', '-q', '--', 'art.psd']);
  Git(['-C', 'down', 'lfs', 'install', '--local', '--force']);
  AssertTrue(FRepo.LfsState(State));
  AssertEquals(1, State.Pointers);
  AssertTrue(State.SetUp);
  AssertTrue(FRepo.Error, FRepo.LfsPull);
  AssertTrue(FRepo.LfsState(State));
  AssertEquals(0, State.Pointers);
  Git(['-C', 'down', 'remote', 'remove', 'origin']);
  AssertFalse(FRepo.LfsDownload('art.psd', ['HEAD']));
  AssertEquals('The repository has no remote to download from.', FRepo.Error);
end;

{ The repository fetched from itself writes FETCH_HEAD, in the root's
  .git and in a linked worktree's own folder. }
procedure TGitRepoTest.TestLastFetch;
var
  Tree: TGittanRepo;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  AssertEquals('never fetched', 0, FRepo.LastFetch, 0);
  Git(['remote', 'add', 'self', '.']);
  Git(['fetch', '-q', 'self']);
  AssertTrue('just now', Abs(Now - FRepo.LastFetch) < 1 / 24 / 60);
  Git(['worktree', 'add', '-q', 'wt']);
  Tree := TGittanRepo.Create;
  try
    AssertTrue(Tree.Open(FDir + PathDelim + 'wt'));
    AssertEquals('the worktree never fetched', 0, Tree.LastFetch, 0);
  finally
    Tree.Free;
  end;
end;

procedure TGitRepoTest.TestPublishedAs;
var
  Remote, Name: string;
begin
  MakeHistory;
  Git(['remote', 'add', 'origin', FDir + '-none']);
  Git(['remote', 'add', 'fork', FDir + '-none2']);
  Git(['config', 'push.default', 'simple']);
  Git(['branch', 'topic']);
  Git(['update-ref', 'refs/remotes/origin/main', 'HEAD']);
  AssertTrue(FRepo.Open(FDir));
  AssertFalse('no upstream', FRepo.PublishedAs('topic', Remote, Name));
  AssertEquals('', Remote);
  AssertEquals('topic', Name);
  Git(['config', 'remote.pushDefault', 'fork']);
  AssertFalse('no upstream, but where to push', FRepo.PublishedAs('topic', Remote, Name));
  AssertEquals('fork', Remote);
  Git(['config', 'branch.topic.pushRemote', 'origin']);
  AssertFalse(FRepo.PublishedAs('topic', Remote, Name));
  AssertEquals('the branch''s own first', 'origin', Remote);
  Git(['config', '--unset', 'branch.topic.pushRemote']);
  Git(['config', '--unset', 'remote.pushDefault']);
  { Made from origin/main: a push goes to a branch of its own. }
  Git(['branch', '--set-upstream-to=origin/main', 'topic']);
  AssertFalse('not pushed', FRepo.PublishedAs('topic', Remote, Name));
  AssertEquals('origin', Remote);
  AssertEquals('topic', Name);
  Git(['update-ref', 'refs/remotes/origin/topic', 'HEAD']);
  AssertTrue(FRepo.PublishedAs('topic', Remote, Name));
  AssertEquals('origin', Remote);
  AssertEquals('topic', Name);
  { To be pushed to a fork, where it is not yet, and then is. }
  Git(['branch', '--set-upstream-to=origin/topic', 'topic']);
  Git(['config', 'remote.pushDefault', 'fork']);
  AssertTrue(FRepo.PublishedAs('topic', Remote, Name));
  AssertEquals('origin', Remote);
  Git(['update-ref', 'refs/remotes/fork/topic', 'HEAD']);
  AssertTrue(FRepo.PublishedAs('topic', Remote, Name));
  AssertEquals('fork', Remote);
  { Pushed to its upstream whatever that is called. }
  Git(['config', '--unset', 'remote.pushDefault']);
  Git(['config', 'push.default', 'upstream']);
  Git(['branch', '--set-upstream-to=origin/main', 'topic']);
  AssertTrue(FRepo.PublishedAs('topic', Remote, Name));
  AssertEquals('main', Name);
  { Deleted on the server, and fetched so: still its upstream. }
  Git(['branch', '--set-upstream-to=origin/topic', 'topic']);
  Git(['update-ref', '-d', 'refs/remotes/origin/topic']);
  AssertFalse('gone', FRepo.PublishedAs('topic', Remote, Name));
  AssertEquals('origin', Remote);
  AssertEquals('topic', Name);
end;

{ A bare repository stands in for GitHub: it serves the pull request as
  refs/pull/7/head, as GitHub does. }
procedure TGitRepoTest.TestFetchPullRequest;
var
  Remote, Branch, Head, HeadRef, BaseRef, Output: string;
  Code: integer;
begin
  MakeHistory;
  Remote := FDir + '-remote';
  if RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], Output, Code,
    [poStderrToOutPut]) = 0 then
  try
    Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
    Git(['remote', 'add', 'origin', Remote]);
    Git(['push', '-q', 'origin', Branch]);
    WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10);
    Commit('the pull request');
    Head := Trim(Git(['rev-parse', 'HEAD']));
    Git(['push', '-q', 'origin', 'HEAD:refs/pull/7/head']);
    Git(['reset', '-q', '--hard', 'HEAD^']);
    AssertTrue(FRepo.Open(FDir));
    AssertTrue(FRepo.FetchPullRequest('origin', 7, 'refs/pull/7/head', Branch, HeadRef, BaseRef));
    AssertEquals('refs/gittan/pr/7', HeadRef);
    AssertEquals(Head, Trim(Git(['rev-parse', HeadRef])));
    AssertTrue(FRepo.HasCommit('origin/' + Branch));
    AssertFalse(FRepo.FetchPullRequest('origin', 8, 'refs/pull/8/head', Branch, HeadRef, BaseRef));
    AssertFalse(FRepo.FetchPullRequest('', 7, 'refs/pull/7/head', Branch, HeadRef, BaseRef));
    AssertEquals('No remote to fetch the pull request from', FRepo.Error);
    AssertFalse(FRepo.FetchPullRequest('origin', 7, '', Branch, HeadRef, BaseRef));
    AssertEquals('The forge gave no ref for the pull request', FRepo.Error);
    AssertTrue(FRepo.FetchPullRequest('origin', 7, 'refs/pull/7/head', Branch, HeadRef, BaseRef));
    AssertEquals('origin/' + Branch, BaseRef);
    FRepo.Base := BaseRef + '...' + HeadRef;
    AssertTrue(FRepo.IsRange);
    { The base is not followed, as in a clone of another branch alone; one
      from before that is of no use. }
    Git(['config', 'remote.origin.fetch', '+refs/heads/other:refs/remotes/origin/other']);
    Git(['update-ref', 'refs/remotes/origin/' + Branch, Head]);
    AssertTrue(FRepo.FetchPullRequest('origin', 7, 'refs/pull/7/head', Branch, HeadRef, BaseRef));
    AssertEquals('refs/gittan/pr/7-base', BaseRef);
    AssertEquals(Trim(Git(['rev-parse', 'HEAD'])), Trim(Git(['rev-parse', BaseRef])));
  finally
    RemoveTree(Remote);
  end
  else
    Fail('could not make a bare repository');
end;

{ What came since a review: the new commits, the same after an amend,
  only the pull request's own part after a rebase, and nothing when a
  rebase is all there was. }
{ What a merge driver prints stands before the merged tree's id. }
procedure TGitRepoTest.TestPullSinceMergeDriver;
var
  Main, Reviewed, Range: string;
  Conflicts: TStringArray;
begin
  if not GitHasMergeTree then
    Exit;
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  Git(['config', 'merge.loud.driver', 'echo driver-ran']);
  AssertTrue(FRepo.Open(FDir));
  Main := FRepo.Branch;
  WriteFile('.gitattributes', 'd.txt merge=loud'#10);
  WriteFile('d.txt', 'one'#10);
  Commit('d');
  Git(['checkout', '-q', '-b', 'side']);
  WriteFile('d.txt', 'side'#10);
  Commit('side');
  Reviewed := Trim(Git(['rev-parse', 'HEAD']));
  Git(['checkout', '-q', Main]);
  WriteFile('d.txt', 'main'#10);
  Commit('main');
  Git(['checkout', '-q', '-B', 'side', Main]);
  WriteFile('d.txt', 'both'#10);
  Commit('side again');
  AssertTrue(FRepo.PullSince(Main, 'side', Reviewed, Range, Conflicts) = psRange);
  AssertEquals(0, Length(Conflicts));
  Git(['config', 'merge.loud.driver', 'echo driver-ran; false']);
  AssertTrue(FRepo.PullSince(Main, 'side', Reviewed, Range, Conflicts) = psRange);
  AssertEquals(1, Length(Conflicts));
  AssertEquals('d.txt', Conflicts[0]);
end;

procedure TGitRepoTest.TestPullSince;
var
  Main, Reviewed, Amended, Range, Tree: string;
  Conflicts: TStringArray;

  function Changed: string;
  begin
    Result := Trim(Git(['diff', '--name-only', Range]));
  end;

begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Main := FRepo.Branch;
  Git(['checkout', '-q', '-b', 'side']);
  WriteFile('side.txt', 'one'#10);
  Commit('side');
  Reviewed := Trim(Git(['rev-parse', 'HEAD']));
  AssertTrue(FRepo.PullSince(Main, 'side', Reviewed, Range, Conflicts) = psNothing);
  AssertEquals('', Range);

  WriteFile('new.txt', 'new'#10);
  Git(['add', '-A']);
  Git(['commit', '-q', '--amend', '-m', 'side, amended']);
  Amended := Trim(Git(['rev-parse', 'HEAD']));
  AssertTrue(FRepo.PullSince(Main, 'side', Reviewed, Range, Conflicts) = psRange);
  AssertEquals('the head by its id, as the ref may move', Reviewed + '..' + Amended, Range);
  AssertEquals('new.txt', Changed);

  Git(['checkout', '-q', Main]);
  WriteFile('base.txt', 'base'#10);
  Commit('base');
  Git(['checkout', '-q', 'side']);
  Git(['rebase', '-q', Main]);
  if GitHasMergeTree then
  begin
    AssertTrue(FRepo.PullSince(Main, 'side', Reviewed, Range, Conflicts) = psRange);
    AssertEquals('without the base''s', 'new.txt', Changed);
    AssertEquals(0, Length(Conflicts));
    AssertTrue('a rebase alone', FRepo.PullSince(Main, 'side', Amended, Range,
      Conflicts) = psNothing);
    FRepo.Cancel := @GiveUp;
    AssertTrue('given up', FRepo.PullSince(Main, 'side', Reviewed, Range,
      Conflicts) = psFailed);
    AssertEquals('', Range);
    FRepo.Cancel := nil;

    { git that fails is not a git too old: a tree of the commit is gone. }
    Tree := Trim(Git(['rev-parse', Reviewed + '^{tree}']));
    Tree := FDir + PathDelim + '.git' + PathDelim + 'objects' + PathDelim +
      Copy(Tree, 1, 2) + PathDelim + Copy(Tree, 3, MaxInt);
    AssertTrue(RenameFile(Tree, Tree + '.away'));
    AssertTrue('git failed', FRepo.PullSince(Main, 'side', Reviewed, Range,
      Conflicts) = psFailed);
    AssertTrue('and says why', FRepo.Error <> '');
    AssertTrue(RenameFile(Tree + '.away', Tree));

    { The base wrote the same file: its conflict is told. }
    Git(['checkout', '-q', Main]);
    WriteFile('side.txt', 'other'#10);
    Commit('clash');
    Git(['checkout', '-q', '-B', 'side', Main]);
    WriteFile('side.txt', 'both'#10);
    Commit('side again');
    AssertTrue(FRepo.PullSince(Main, 'side', Reviewed, Range, Conflicts) = psRange);
    AssertEquals(1, Length(Conflicts));
    AssertEquals('side.txt', Conflicts[0]);
    AssertEquals('side.txt', Changed);
  end
  else
  begin
    AssertTrue(FRepo.PullSince(Main, 'side', Reviewed, Range, Conflicts) = psWithBase);
    AssertTrue(Pos('base.txt', Changed) > 0);
  end;
  AssertTrue(FRepo.PullSince(Main, 'side', 'no-such', Range, Conflicts) = psFailed);
end;

{ The base was rewritten between the review and now: what only the old one
  had is not told as taken away by the pull request. }
procedure TGitRepoTest.TestPullSinceRewrittenBase;
var
  Main, Root, Reviewed, Range: string;
  Conflicts: TStringArray;
begin
  if not GitHasMergeTree then
    Exit;
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Main := FRepo.Branch;
  Root := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('base-only.txt', 'old base'#10);
  Commit('old base');
  Git(['checkout', '-q', '-b', 'side']);
  WriteFile('feature.txt', 'feature'#10);
  Commit('feature');
  Reviewed := Trim(Git(['rev-parse', 'HEAD']));
  Git(['checkout', '-q', Main]);
  Git(['reset', '-q', '--hard', Root]);
  WriteFile('new-base.txt', 'new base'#10);
  Commit('new base');
  Git(['checkout', '-q', '-B', 'side', Main]);
  Git(['cherry-pick', Reviewed]);
  AssertTrue('the same patch', FRepo.PullSince(Main, 'side', Reviewed, Range,
    Conflicts, True) = psNothing);
  WriteFile('new.txt', 'new'#10);
  Commit('more');
  AssertTrue(FRepo.PullSince(Main, 'side', Reviewed, Range, Conflicts, True) = psRange);
  AssertEquals('new.txt', Trim(Git(['diff', '--name-only', Range])));
  { A diff program of the user's says nothing of whether they differ. }
  Git(['config', 'diff.external', 'true']);
  Git(['config', 'diff.trustExitCode', 'true']);
  AssertTrue(FRepo.PullSince(Main, 'side', Reviewed, Range, Conflicts, True) = psRange);
  Git(['config', '--unset', 'diff.external']);

  { Without the reflog nothing says what the old base was. }
  Git(['reflog', 'expire', '--expire=all', '--all']);
  AssertTrue(FRepo.PullSince(Main, 'side', Reviewed, Range, Conflicts, True) = psWithBase);
  AssertTrue(RemoteLacksCommit('fatal: remote error: upload-pack: not our ref 1234'));
  AssertFalse(RemoteLacksCommit('fatal: unable to access: Could not resolve host'));
end;

{ A commit a force push left behind, fetched by its id. }
procedure TGitRepoTest.TestFetchReviewed;
var
  Remote, Clone, Old, Output: string;
  Code: integer;
  Repo: TGittanRepo;
begin
  MakeHistory;
  Remote := FDir + '-remote';
  Clone := FDir + '-clone';
  Repo := TGittanRepo.Create;
  try
    AssertEquals(0, RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], Output,
      Code, [poStderrToOutPut]));
    RunCommandIndir(Remote, 'git', ['config', 'uploadpack.allowAnySHA1InWant', 'true'],
      Output, Code, [poStderrToOutPut]);
    Git(['remote', 'add', 'origin', Remote]);
    Git(['push', '-q', 'origin', 'HEAD:refs/heads/main']);
    WriteFile('a.txt', 'reviewed'#10);
    Commit('reviewed');
    Old := Trim(Git(['rev-parse', 'HEAD']));
    Git(['push', '-q', 'origin', 'HEAD:refs/pull/7/head']);
    Git(['push', '-q', '-f', 'origin', 'HEAD^:refs/pull/7/head']);
    AssertEquals(0, RunCommandIndir(FDir, 'git', ['clone', '-q', '--no-local', '--branch',
      'main', Remote, Clone], Output, Code, [poStderrToOutPut]));
    AssertTrue(Repo.Open(Clone));
    AssertFalse(Repo.HasCommit(Old));
    AssertTrue(Repo.FetchReviewed('origin', 7, Old));
    AssertTrue(Repo.HasCommit('refs/gittan/pr/7-reviewed'));
    AssertTrue('here already', Repo.FetchReviewed('', 7, Old));
    AssertFalse(Repo.FetchReviewed('origin', 7, StringOfChar('1', Length(Old))));
    AssertFalse(Repo.FetchReviewed('origin', 7, ''));
  finally
    Repo.Free;
    RemoveTree(Remote);
    RemoveTree(Clone);
  end;
end;

{ A bare repository as the remote; the test's branch is pushed to it. }
procedure TGitRepoTest.TestDefaultBranchAndMergeBase;
var
  Remote, Branch, Base, Hash: string;
  Output: string;
  Code: integer;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  AssertEquals('', FRepo.DefaultBranch);
  AssertFalse(FRepo.MergeBase('', Hash));
  AssertFalse(FRepo.MergeBase('nothing', Hash));
  Remote := FDir + '-remote';
  if RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], Output, Code,
    [poStderrToOutPut]) <> 0 then
    Fail('could not make a bare repository');
  try
    Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
    Base := Trim(Git(['rev-parse', 'HEAD']));
    Git(['remote', 'add', 'origin', Remote]);
    Git(['push', '-q', 'origin', Branch]);
    { Populate the origin/* remote-tracking refs the way a clone or fetch
      does: a plain push no longer updates them on git 2.55, where it still
      did on older git. }
    Git(['fetch', '-q', 'origin']);
    { No origin/HEAD yet: main or master on the remote, when the branch
      is one of them, is the fallback. }
    if (Branch = 'main') or (Branch = 'master') then
      AssertEquals('origin/' + Branch, FRepo.DefaultBranch);
    Git(['remote', 'set-head', 'origin', Branch]);
    AssertEquals('origin/' + Branch, FRepo.DefaultBranch);
    Git(['checkout', '-q', '-b', 'topic']);
    WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10);
    Commit('on topic');
    AssertTrue(FRepo.MergeBase('origin/' + Branch, Hash));
    AssertEquals(Base, Hash);
  finally
    RemoveTree(Remote);
  end;
end;

procedure TGitRepoTest.TestCommitIdAndCount;
var
  First: string;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  First := FRepo.CommitId('HEAD');
  AssertEquals('a full id', 40, Length(First));
  AssertEquals(Trim(Git(['rev-parse', 'HEAD'])), First);
  AssertEquals('no such ref', '', FRepo.CommitId('no-such-ref'));
  WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10);
  Commit('second');
  WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10'five'#10);
  Commit('third');
  AssertEquals(2, FRepo.CountCommits(First, 'HEAD'));
  AssertEquals(0, FRepo.CountCommits('HEAD', First));
  AssertEquals(-1, FRepo.CountCommits('no-such-ref', 'HEAD'));
  AssertEquals('besides none', 2, FRepo.CountCommitsBesides(First, 'HEAD', ''));
  AssertEquals('besides one', 1, FRepo.CountCommitsBesides(First, 'HEAD', 'HEAD~1'));
  AssertEquals('all there', 0, FRepo.CountCommitsBesides(First, 'HEAD', 'HEAD'));
  AssertEquals('unknown', -1, FRepo.CountCommitsBesides('no-such-ref', 'HEAD', ''));
end;

procedure TGitRepoTest.TestAheadBehind;
var
  Remote, Branch, Output: string;
  Code, Ahead, Behind: integer;
  Snap: TGittanRepoSnapshot;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  AssertFalse(FRepo.AheadBehind(Ahead, Behind));
  FRepo.Snapshot(Snap);
  AssertEquals('', Snap.UpstreamName);
  Remote := FDir + '-remote';
  if RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], Output, Code,
    [poStderrToOutPut]) <> 0 then
    Fail('could not make a bare repository');
  try
    Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
    Git(['remote', 'add', 'origin', Remote]);
    Git(['push', '-q', '-u', 'origin', Branch]);
    AssertTrue(FRepo.AheadBehind(Ahead, Behind));
    AssertEquals(0, Ahead);
    AssertEquals(0, Behind);
    { The hints name the upstream a push goes to. }
    FRepo.Snapshot(Snap);
    AssertTrue(Snap.HasUpstream);
    AssertEquals('origin/' + Branch, Snap.UpstreamName);
    AssertEquals('the push goes to the upstream', 'origin/' + Branch, Snap.PushName);
    { A branch made from the upstream is pushed under its own name, and
      the push hints name that, not the upstream. }
    Git(['checkout', '-q', '-b', 'topic', '--track', 'origin/' + Branch]);
    FRepo.Snapshot(Snap);
    AssertEquals('origin/' + Branch, Snap.UpstreamName);
    AssertEquals('own name', 'origin/topic', Snap.PushName);
    Git(['config', 'push.default', 'upstream']);
    FRepo.Snapshot(Snap);
    AssertEquals('push.default upstream', 'origin/' + Branch, Snap.PushName);
    Git(['config', '--unset', 'push.default']);
    Git(['checkout', '-q', Branch]);
    Git(['branch', '-q', '-D', 'topic']);
    WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10);
    Commit('ahead one');
    WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10'five'#10);
    Commit('ahead two');
    AssertTrue(FRepo.AheadBehind(Ahead, Behind));
    AssertEquals(2, Ahead);
    AssertEquals(0, Behind);
    { The remote moves on without us: push the two from a detached
      commit of their own, then drop one locally. }
    Git(['push', '-q', 'origin', 'HEAD:' + Branch]);
    Git(['reset', '-q', '--hard', 'HEAD^']);
    AssertTrue(FRepo.AheadBehind(Ahead, Behind));
    AssertEquals(0, Ahead);
    AssertEquals(1, Behind);
  finally
    RemoveTree(Remote);
  end;
end;

procedure TGitRepoTest.TestSyncCommits;
var
  Remote, Branch, Output: string;
  Code: integer;
  Commits: TGittanCommitLines;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  AssertFalse(FRepo.SyncCommits(True, Commits));
  Remote := FDir + '-remote';
  if RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], Output, Code,
    [poStderrToOutPut]) <> 0 then
    Fail('could not make a bare repository');
  try
    Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
    Git(['remote', 'add', 'origin', Remote]);
    Git(['push', '-q', '-u', 'origin', Branch]);
    AssertTrue(FRepo.SyncCommits(True, Commits));
    AssertEquals(0, Length(Commits));
    WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10);
    Commit('ahead one');
    WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10'five'#10);
    Commit('ahead two');
    AssertTrue(FRepo.SyncCommits(True, Commits));
    AssertEquals(2, Length(Commits));
    AssertEquals('ahead two', Commits[0].Subject);
    AssertEquals('ahead one', Commits[1].Subject);
    AssertEquals(Trim(Git(['rev-parse', 'HEAD'])), Commits[0].Hash);
    AssertEquals(Trim(Git(['rev-parse', '--short', 'HEAD'])), Commits[0].Short);
    AssertTrue(Length(Commits[0].Short) < Length(Commits[0].Hash));
    AssertTrue(FRepo.SyncCommits(False, Commits));
    AssertEquals(0, Length(Commits));
    { Only the newest when asked for one. }
    AssertTrue(FRepo.SyncCommits(True, Commits, 1));
    AssertEquals(1, Length(Commits));
    AssertEquals('ahead two', Commits[0].Subject);
    { The remote moves on without us, as in TestAheadBehind. }
    Git(['push', '-q', 'origin', 'HEAD:' + Branch]);
    Git(['reset', '-q', '--hard', 'HEAD^']);
    AssertTrue(FRepo.SyncCommits(True, Commits));
    AssertEquals(0, Length(Commits));
    AssertTrue(FRepo.SyncCommits(False, Commits));
    AssertEquals(1, Length(Commits));
    AssertEquals('ahead two', Commits[0].Subject);
  finally
    RemoveTree(Remote);
  end;
end;

procedure TGitRepoTest.TestRecentCommits;
var
  Remote, Branch, Output: string;
  Code: integer;
  Commits: TGittanCommitLines;
  Snap: TGittanRepoSnapshot;
begin
  Git(['init', '-q']);
  AssertTrue(FRepo.Open(FDir));
  { Nothing before the first commit. }
  AssertFalse(FRepo.RecentCommits(Commits));
  AssertEquals(0, Length(Commits));
  MakeHistory;
  WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10);
  Commit('"quoted" subject · ok');
  AssertTrue(FRepo.RecentCommits(Commits));
  AssertEquals(2, Length(Commits));
  AssertEquals('"quoted" subject · ok', Commits[0].Subject);
  AssertEquals('files', Commits[1].Subject);
  AssertEquals(Trim(Git(['rev-parse', 'HEAD'])), Commits[0].Hash);
  AssertEquals(Trim(Git(['rev-parse', '--short', 'HEAD'])), Commits[0].Short);
  AssertEquals(Trim(Git(['log', '-1', '--format=%an'])), Commits[0].Author);
  AssertTrue(Commits[0].Date > 0);
  { No upstream: nothing counts as not pushed. }
  AssertFalse(Commits[0].Unpushed);
  AssertTrue(FRepo.RecentCommits(Commits, 1));
  AssertEquals(1, Length(Commits));
  { A clean tree carries them in the snapshot. }
  AssertTrue(FRepo.Snapshot(Snap));
  AssertEquals(2, Length(Snap.Recent));
  Remote := FDir + '-remote';
  if RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], Output, Code,
    [poStderrToOutPut]) <> 0 then
    Fail('could not make a bare repository');
  try
    Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
    Git(['remote', 'add', 'origin', Remote]);
    Git(['push', '-q', '-u', 'origin', Branch]);
    WriteFile('a.txt', 'one'#10);
    Commit('ahead');
    AssertTrue(FRepo.RecentCommits(Commits));
    AssertEquals(3, Length(Commits));
    AssertTrue(Commits[0].Unpushed);
    AssertFalse(Commits[1].Unpushed);
    AssertFalse(Commits[2].Unpushed);
    { A changed tree leaves them out. }
    WriteFile('a.txt', 'changed'#10);
    AssertTrue(FRepo.Snapshot(Snap));
    AssertEquals(0, Length(Snap.Recent));
  finally
    RemoveTree(Remote);
  end;
end;

{ A branch merged back: the merge has two parents, the root none; the
  refs come through, and against an upstream the commits on one side
  only are marked. }
procedure TGitRepoTest.TestGraphCommits;
var
  Remote, Branch, Output: string;
  Code, i: integer;
  Commits: TGittanGraphCommits;
  One: TGittanGraphCommit;
begin
  Git(['init', '-q']);
  AssertTrue(FRepo.Open(FDir));
  AssertFalse(FRepo.GraphCommits(Commits));
  MakeHistory;
  Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  Git(['checkout', '-q', '-b', 'side']);
  WriteFile('b.txt', 'side'#10);
  Commit('on side');
  Git(['checkout', '-q', Branch]);
  WriteFile('a.txt', 'main'#10);
  Git(['add', '-A']);
  Git(['commit', '-q', '-m', 'on main', '-m', 'A body'#10#10'of two paragraphs']);
  Git(['merge', '-q', '--no-ff', '-m', 'merge side', 'side']);
  Git(['tag', 'v1']);
  AssertTrue(FRepo.GraphCommits(Commits));
  AssertEquals(4, Length(Commits));
  AssertEquals('merge side', Commits[0].Subject);
  AssertEquals('', Commits[0].Body);
  for i := 0 to High(Commits) do
    if Commits[i].Subject = 'on main' then
      AssertEquals('A body'#10#10'of two paragraphs', Commits[i].Body);
  AssertEquals(2, Length(Commits[0].Parents));
  AssertEquals(0, Length(Commits[3].Parents));
  AssertEquals('files', Commits[3].Subject);
  AssertEquals(Trim(Git(['log', '-1', '--format=%an'])), Commits[0].Author);
  AssertEquals(Trim(Git(['log', '-1', '--format=%ae'])), Commits[0].AuthorEmail);
  AssertTrue(Commits[0].Date > 0);
  AssertEquals(2, Length(Commits[0].Refs));
  AssertEquals(Branch, Commits[0].Refs[0].Name);
  AssertTrue(Commits[0].Refs[0].Kind = grHead);
  AssertEquals('v1', Commits[0].Refs[1].Name);
  AssertEquals(2, GraphWidth(Commits));
  AssertFalse(Commits[0].Unpushed);
  { One commit, as the graph has it. }
  AssertTrue(FRepo.GraphCommit(Commits[0].Hash, One));
  AssertEquals(Commits[0].Hash, One.Hash);
  AssertEquals('merge side', One.Subject);
  AssertEquals(2, Length(One.Parents));
  AssertEquals(2, Length(One.Refs));
  AssertEquals('v1', One.Refs[1].Name);
  AssertFalse('no such commit', FRepo.GraphCommit('0123456789abcdef0123456789abcdef01234567', One));
  Remote := FDir + '-remote';
  if RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], Output, Code,
    [poStderrToOutPut]) <> 0 then
    Fail('could not make a bare repository');
  try
    Git(['remote', 'add', 'origin', Remote]);
    Git(['push', '-q', '-u', 'origin', Branch]);
    Git(['reset', '-q', '--hard', 'HEAD~1']);
    WriteFile('c.txt', 'ahead'#10);
    Commit('ahead');
    AssertTrue(FRepo.GraphCommits(Commits));
    AssertEquals('ahead', Commits[0].Subject);
    AssertTrue(Commits[0].Unpushed);
    AssertEquals('merge side', Commits[1].Subject);
    AssertTrue(Commits[1].Unpulled);
    AssertFalse(Commits[1].Unpushed);
  finally
    RemoveTree(Remote);
  end;
end;

{ First parent leaves the merged branch's commits out and cuts the
  merge's other parents, so the lanes stay in one line; no merges
  leaves the merge out. }
procedure TGitRepoTest.TestGraphOptions;
var
  Branch: string;
  Commits: TGittanGraphCommits;
  i: integer;
  Found: boolean;
begin
  MakeHistory;
  Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  Git(['checkout', '-q', '-b', 'side']);
  WriteFile('b.txt', 'side'#10);
  Commit('on side');
  Git(['checkout', '-q', Branch]);
  WriteFile('a.txt', 'main'#10);
  Commit('on main');
  Git(['merge', '-q', '--no-ff', '-m', 'merge side', 'side']);
  { The side branch is deleted, so only the merge leads to its commit. }
  Git(['branch', '-D', 'side']);
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.GraphCommits(Commits, 500));
  AssertEquals(4, Length(Commits));
  AssertTrue(FRepo.GraphCommits(Commits, 500, True, False));
  AssertEquals(3, Length(Commits));
  AssertEquals('merge side', Commits[0].Subject);
  AssertEquals(1, Length(Commits[0].Parents));
  AssertEquals(1, GraphWidth(Commits));
  for i := 0 to High(Commits) do
    AssertFalse('on side left out', Commits[i].Subject = 'on side');
  AssertTrue(FRepo.GraphCommits(Commits, 500, False, True));
  AssertEquals(3, Length(Commits));
  Found := False;
  for i := 0 to High(Commits) do
  begin
    AssertFalse('merge left out', Commits[i].Subject = 'merge side');
    Found := Found or (Commits[i].Subject = 'on side');
  end;
  AssertTrue('on side kept', Found);
  AssertTrue(FRepo.GraphCommits(Commits, 500, True, True));
  AssertEquals(2, Length(Commits));
  AssertEquals('on main', Commits[0].Subject);  { A commit on the merge: the layout leaves out the parent the list
    lacks, the commit keeps it (a fixup rebases onto it). }
  WriteFile('a.txt', 'after'#10);
  Commit('after the merge');
  AssertTrue(FRepo.GraphCommits(Commits, 500, False, True));
  AssertEquals('after the merge', Commits[0].Subject);
  AssertEquals(Trim(Git(['rev-parse', 'HEAD~1'])), Commits[0].Parents[0]);
  AssertEquals('no lane kept open for the merge', 0, Length(Commits[0].BottomEdges));
end;

{ A hidden branch's commits and chip go, but for the branch HEAD is on;
  a branch alone shows only its history; a gone one shows them all. }
procedure TGitRepoTest.TestGraphBranchFilter;
var
  Branch: string;
  Commits: TGittanGraphCommits;

  function Has(const ASubject: string): boolean;
  var
    i: integer;
  begin
    Result := False;
    for i := 0 to High(Commits) do
      if Commits[i].Subject = ASubject then
        Exit(True);
  end;

  function HasChip(const AName: string): boolean;
  var
    i, k: integer;
  begin
    Result := False;
    for i := 0 to High(Commits) do
      for k := 0 to High(Commits[i].Refs) do
        if Commits[i].Refs[k].Name = AName then
          Exit(True);
  end;

begin
  MakeHistory;
  Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  Git(['branch', 'level']);
  Git(['checkout', '-q', '-b', 'side']);
  WriteFile('b.txt', 'side'#10);
  Commit('on side');
  Git(['checkout', '-q', Branch]);
  WriteFile('a.txt', 'main'#10);
  Commit('on main');
  AssertTrue(FRepo.Open(FDir));
  AssertEquals(0, Length(FRepo.GraphHidden));
  AssertEquals('', FRepo.GraphOnly);

  AssertTrue(FRepo.SetGraphHidden(TStringArray.Create('refs/heads/side', 'refs/heads/level')));
  AssertEquals(2, Length(FRepo.GraphHidden));
  AssertTrue(FRepo.GraphCommits(Commits, 500));
  AssertFalse('side hidden', Has('on side'));
  AssertTrue(Has('on main'));
  AssertFalse('level''s chip hidden', HasChip('level'));
  { HEAD's branch stays, hidden or not. }
  AssertTrue(FRepo.SetGraphHidden(TStringArray.Create('refs/heads/' + Branch)));
  AssertTrue(FRepo.GraphCommits(Commits, 500));
  AssertTrue(Has('on main'));
  AssertTrue(Has('on side'));
  AssertTrue(HasChip(Branch));
  AssertTrue(FRepo.SetGraphHidden(nil));
  AssertEquals(0, Length(FRepo.GraphHidden));
  { A remote's HEAD pointing at a hidden remote branch goes with it. }
  Git(['update-ref', 'refs/remotes/origin/side', 'side']);
  Git(['symbolic-ref', 'refs/remotes/origin/HEAD', 'refs/remotes/origin/side']);
  AssertTrue(FRepo.SetGraphHidden(TStringArray.Create('refs/heads/side', 'refs/remotes/origin/side')));
  AssertTrue(FRepo.GraphCommits(Commits, 500));
  AssertFalse('origin/HEAD hidden with origin/side', Has('on side'));
  AssertTrue(Has('on main'));
  AssertTrue(FRepo.SetGraphHidden(nil));
  AssertTrue('nothing to clear is no failure', FRepo.SetGraphHidden(nil));
  Git(['symbolic-ref', '-d', 'refs/remotes/origin/HEAD']);
  Git(['update-ref', '-d', 'refs/remotes/origin/side']);

  AssertTrue(FRepo.SetGraphOnly('refs/heads/side'));
  AssertEquals('refs/heads/side', FRepo.GraphOnly);
  AssertTrue(FRepo.GraphCommits(Commits, 500));
  AssertTrue(Has('on side'));
  AssertFalse('main left out', Has('on main'));
  Git(['branch', '-D', 'side']);
  AssertTrue(FRepo.GraphCommits(Commits, 500));
  AssertTrue('a gone branch shows them all', Has('on main'));
  AssertTrue(FRepo.SetGraphOnly(''));
  AssertEquals('', FRepo.GraphOnly);
end;

{ A note is set, read by the graph and the details, replaced and
  removed. }
procedure TGitRepoTest.TestNotes;
var
  Head: string;
  Commits: TGittanGraphCommits;
  One: TGittanGraphCommit;
  Line: TGittanCommitLine;
  Body: string;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  Head := Trim(Git(['rev-parse', 'HEAD']));
  AssertTrue(FRepo.GraphCommits(Commits));
  AssertEquals('', Commits[0].Note);
  AssertTrue(FRepo.CommitDetails(Head, Line, Body));
  AssertEquals('', Line.Note);
  AssertTrue('set: ' + FRepo.Error, FRepo.SetNote(Head, 'Reviewed by QA'#10'Twice'));
  AssertTrue(FRepo.GraphCommits(Commits));
  AssertEquals('Reviewed by QA'#10'Twice', Commits[0].Note);
  AssertEquals('files', Commits[0].Subject);
  AssertEquals('', Commits[0].Body);
  AssertTrue('graph commit', FRepo.GraphCommit(Head, One));
  AssertEquals('Reviewed by QA'#10'Twice', One.Note);
  AssertTrue(FRepo.CommitDetails(Head, Line, Body));
  AssertEquals('Reviewed by QA'#10'Twice', Line.Note);
  AssertEquals('', Body);
  { Replaced, not added to. }
  AssertTrue('replace: ' + FRepo.Error, FRepo.SetNote(Head, 'Other'));
  AssertTrue(FRepo.CommitDetails(Head, Line, Body));
  AssertEquals('Other', Line.Note);
  AssertTrue('remove: ' + FRepo.Error, FRepo.SetNote(Head, ''));
  AssertTrue(FRepo.CommitDetails(Head, Line, Body));
  AssertEquals('', Line.Note);
  { Removing a note that is not there is fine. }
  AssertTrue('remove again: ' + FRepo.Error, FRepo.SetNote(Head, '  '));
  { A unit separator in the body stays in it, the note apart. }
  Git(['commit', '--allow-empty', '-q', '-m', 'odd'#10#10'a'#31'b']);
  Head := Trim(Git(['rev-parse', 'HEAD']));
  AssertTrue(FRepo.SetNote(Head, 'n'));
  AssertTrue(FRepo.CommitDetails(Head, Line, Body));
  AssertEquals('a'#31'b', Body);
  AssertEquals('n', Line.Note);
  AssertTrue(FRepo.GraphCommits(Commits));
  AssertEquals('a'#31'b', Commits[0].Body);
  AssertEquals('n', Commits[0].Note);
  { A full id git cannot resolve is still taken as an object name, so
    the refusal is tested with a name that is none. }
  AssertFalse('bad object', FRepo.SetNote('no-such-ref', 'x'));
end;

{ An archive of HEAD as a zip and as a tar.gz, with a folder prefix; a
  ref git does not know fails. }
procedure TGitRepoTest.TestArchive;
var
  Target: string;
  Listing: string;
  Code: integer;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  Target := IncludeTrailingPathDelimiter(FDir) + 'out.zip';
  AssertTrue(FRepo.Archive('HEAD', Target, 'proj/'));
  AssertTrue(FileExists(Target));
  with TFileStream.Create(Target, fmOpenRead) do
    try
      AssertTrue(Size > 0);
    finally
      Free;
    end;
  Target := IncludeTrailingPathDelimiter(FDir) + 'out.tar.gz';
  AssertTrue(FRepo.Archive('HEAD', Target, ''));
  AssertTrue(FileExists(Target));
  { git itself lists the archive's format for the extension. }
  if RunCommandIndir(FDir, 'git', ['archive', '--list'], Listing, Code, [poStderrToOutPut]) = 0 then
    AssertTrue(Pos('tar.gz', Listing) > 0);
  AssertFalse(FRepo.Archive('no-such-ref', IncludeTrailingPathDelimiter(FDir) + 'x.zip', ''));
  AssertFalse(FRepo.Archive('', Target, ''));
  AssertFalse(FRepo.Archive('HEAD', '', ''));
end;

{ The tracker written into the config is read by the snapshot's
  IssueTrackerIn, a two-line regular expression included, and taken
  out again. }
procedure TGitRepoTest.TestIssueTracker;
var
  T, Read: TGittanIssueTracker;
  Snap: TGittanRepoSnapshot;
  Included: string;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  Read := IssueTrackerIn(FDir);
  AssertEquals('', Read.Url);
  AssertEquals('', Read.LogRegex);
  T.Url := 'https://example.test/issues/%BUGID%';
  T.LogRegex := '[Ii]ssues?:?(\s*#\d+)+'#10'(\d+)';
  AssertTrue(FRepo.SetIssueTracker(T));
  Read := IssueTrackerIn(FDir);
  AssertEquals(T.Url, Read.Url);
  AssertEquals(T.LogRegex, Read.LogRegex);
  AssertEquals(T.Url, Trim(Git(['config', 'bugtraq.url'])));
  FRepo.Snapshot(Snap);
  AssertEquals('the snapshot''s', T.Url, Snap.IssueTracker.Url);
  AssertEquals(T.LogRegex, Snap.IssueTracker.LogRegex);
  T.LogRegex := '#(\d+)';
  AssertTrue(FRepo.SetIssueTracker(T));
  Read := IssueTrackerIn(FDir);
  AssertEquals('#(\d+)', Read.LogRegex);
  { An expression that starts with a dash is no option to git config. }
  T.LogRegex := '-(\d+)-';
  AssertTrue(FRepo.SetIssueTracker(T));
  AssertEquals('-(\d+)-', IssueTrackerIn(FDir).LogRegex);
  T.Url := '';
  T.LogRegex := '';
  AssertTrue(FRepo.SetIssueTracker(T));
  Read := IssueTrackerIn(FDir);
  AssertEquals('', Read.Url);
  AssertEquals('', Read.LogRegex);
  { Taking out what is not there is fine. }
  AssertTrue(FRepo.SetIssueTracker(T));
  { A tracker from a config file the local one does not hold (an
    include here, the global config mostly) is hidden by empty keys. }
  Included := IncludeTrailingPathDelimiter(FDir) + 'tracker.inc';
  with TStringList.Create do
    try
      Add('[bugtraq]');
      Add(#9'url = https://example.test/%BUGID%');
      Add(#9'logregex = ABC-([0-9]+)');
      SaveToFile(Included);
    finally
      Free;
    end;
  Git(['config', 'include.path', Included]);
  AssertEquals('ABC-([0-9]+)', IssueTrackerIn(FDir).LogRegex);
  AssertTrue(FRepo.SetIssueTracker(T));
  Read := IssueTrackerIn(FDir);
  AssertEquals('', Read.Url);
  AssertEquals('', Read.LogRegex);
  AssertTrue('again', FRepo.SetIssueTracker(T));
  AssertEquals('', IssueTrackerIn(FDir).LogRegex);
  T.LogRegex := '#(\d+)';
  AssertTrue(FRepo.SetIssueTracker(T));
  AssertEquals('#(\d+)', IssueTrackerIn(FDir).LogRegex);
end;

{ A file is followed through its rename; a folder lists what changed
  under it. }
procedure TGitRepoTest.TestPathCommits;
var
  Hashes: TStringList;
begin
  Hashes := TStringList.Create;
  try
    Git(['init', '-q']);
    AssertTrue(FRepo.Open(FDir));
    AssertFalse(FRepo.PathCommits('a.txt', Hashes));
    MakeHistory;
    WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10);
    Commit('a again');
    Git(['mv', 'a.txt', 'b.txt']);
    Commit('renamed');
    WriteFile('dir sp/other.txt', 'b'#10);
    Commit('in the folder');
    AssertTrue(FRepo.PathCommits('b.txt', Hashes));
    AssertEquals(3, Hashes.Count);
    AssertEquals(Trim(Git(['rev-parse', 'HEAD~1'])), Hashes[0]);
    AssertEquals(Trim(Git(['rev-parse', 'HEAD~3'])), Hashes[2]);
    AssertTrue(FRepo.PathCommits('dir sp', Hashes));
    AssertEquals(2, Hashes.Count);
    AssertEquals(Trim(Git(['rev-parse', 'HEAD'])), Hashes[0]);
    AssertTrue(FRepo.PathCommits('missing.txt', Hashes));
    AssertEquals(0, Hashes.Count);
    AssertTrue(FRepo.PathCommits(QuoteName, Hashes));
    AssertEquals(1, Hashes.Count);
  finally
    Hashes.Free;
  end;
end;

{ A merge and a rebase that stop on a conflict, each aborted after. }
procedure TGitRepoTest.TestOperation;
var
  Branch, Output: string;
  Stats: TGittanFileStats;
  Code, Step, Total: integer;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  AssertEquals('', FRepo.Operation);
  AssertEquals('', FRepo.RebaseBranch);
  AssertTrue(DirectoryExists(FRepo.GitDir));
  Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  Git(['checkout', '-q', '-b', 'topic']);
  WriteFile('a.txt', 'topic'#10);
  Commit('topic');
  Git(['checkout', '-q', Branch]);
  WriteFile('a.txt', 'main'#10);
  Commit('main');

  { git merge fails on the conflict, so it runs without the helper. }
  RunCommandIndir(FDir, 'git', ['-c', 'user.name=T', '-c', 'user.email=t@example.invalid',
    'merge', 'topic'], Output, Code, [poStderrToOutPut]);
  AssertTrue('merge stops', Code <> 0);
  AssertEquals('merging', FRepo.Operation);
  AssertTrue(FRepo.ChangeStats(Stats));
  AssertEquals(Ord(ckConflict), Ord(FindStat(Stats, 'a.txt').Kind));
  Git(['merge', '--abort']);
  AssertEquals('', FRepo.Operation);

  Git(['checkout', '-q', 'topic']);
  RunCommandIndir(FDir, 'git', ['-c', 'user.name=T', '-c', 'user.email=t@example.invalid',
    'rebase', Branch], Output, Code, [poStderrToOutPut]);
  AssertTrue('rebase stops', Code <> 0);
  AssertEquals('rebasing', FRepo.Operation);
  AssertEquals('topic', FRepo.RebaseBranch);
  { The one commit of topic is the first and the last to replay. }
  AssertTrue('progress', FRepo.OperationProgress(Step, Total));
  AssertEquals(1, Step);
  AssertEquals(1, Total);
  Git(['rebase', '--abort']);
  AssertEquals('', FRepo.Operation);
  AssertEquals('', FRepo.RebaseBranch);
  AssertFalse('no progress', FRepo.OperationProgress(Step, Total));
  AssertEquals(0, Total);
end;

procedure TGitRepoTest.TestCommitRange;
var
  Stats: TGittanFileStats;
  Root, Second, Third, Body: string;
  Details: TGittanCommitLine;
begin
  MakeHistory;
  Root := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10);
  Commit('second');
  Second := Trim(Git(['rev-parse', 'HEAD']));
  AssertTrue(FRepo.Open(FDir));
  AssertEquals(Second + '^..' + Second, FRepo.CommitRange(Second));
  AssertEquals('4b825dc642cb6eb9a060e54bf8d69288fbee4904..' + Root, FRepo.CommitRange(Root));

  FRepo.Base := FRepo.CommitRange(Second);
  AssertTrue(FRepo.ChangeStats(Stats));
  AssertEquals(1, Length(Stats));
  AssertEquals('a.txt', Stats[0].Path);
  AssertEquals(1, Stats[0].Added);

  FRepo.Base := FRepo.CommitRange(Root);
  AssertTrue(FRepo.ChangeStats(Stats));
  AssertEquals(5, Length(Stats));
  AssertTrue(FindStat(Stats, 'a.txt').Kind = ckAdded);
  AssertEquals(3, FindStat(Stats, 'a.txt').Added);

  { The details of a commit: the subject, the author, and the body
    without the blank line after the subject. }
  WriteFile('a.txt', 'one'#10);
  Git(['add', '-A']);
  Git(['commit', '-q', '-m', 'Third: cut', '-m', 'Why it goes.'#10'Second line.']);
  Third := Trim(Git(['rev-parse', 'HEAD']));
  AssertTrue(FRepo.CommitDetails(Third, Details, Body));
  AssertEquals(Third, Details.Hash);
  AssertEquals(Copy(Third, 1, Length(Details.Short)), Details.Short);
  AssertEquals('Third: cut', Details.Subject);
  AssertEquals('Gittan Test', Details.Author);
  AssertTrue(Details.Date > 0);
  AssertEquals('Why it goes.'#10'Second line.', Body);
  AssertTrue(FRepo.CommitDetails(Root, Details, Body));
  AssertEquals('', Body);
  AssertFalse(FRepo.CommitDetails('0123456789abcdef0123456789abcdef01234567', Details, Body));
end;

{ The history of a range follows the lines through the commits that
  changed them and leaves out the commits that changed other lines; the
  history of the whole file has every commit. The output is read by
  TGittanHistory, so it is checked through that. }
procedure TGitRepoTest.TestLineHistory;
var
  Output, First, Third: string;
  H: TGittanHistory;
begin
  Git(['init', '-q']);
  WriteFile('f.txt', 'head'#10'begin'#10'  a'#10'end'#10'tail'#10);
  Commit('first');
  First := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('f.txt', 'head'#10'begin'#10'  b'#10'end'#10'tail'#10);
  Commit('second');
  WriteFile('f.txt', 'head'#10'begin'#10'  b'#10'  c'#10'end'#10'tail'#10);
  Commit('third');
  Third := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('f.txt', 'head'#10'begin'#10'  b'#10'  c'#10'end'#10'tail changed'#10);
  Commit('fourth');
  AssertTrue(FRepo.Open(FDir));

  H := TGittanHistory.Create;
  try
    { begin..end in HEAD is lines 2..5. }
    AssertTrue(FRepo.LineHistory('f.txt', '', 2, 5, 10, Output));
    AssertTrue(H.Parse(Output));
    AssertEquals('the commit of the tail is not among them', 3, H.Count);
    AssertEquals(Third, H.Commits[0].Info.Hash);
    AssertEquals('third', H.Commits[0].Info.Summary);
    AssertEquals('Gittan Test', H.Commits[0].Info.Author);
    AssertTrue(H.Commits[0].Info.Time > 0);
    AssertEquals(1, Length(H.Commits[0].Hunks));
    AssertEquals(2, H.Commits[0].Hunks[0].NewStart);
    AssertEquals('+  c', H.Commits[0].Hunks[0].Lines[2]);
    AssertEquals('second', H.Commits[1].Info.Summary);
    AssertEquals('-  a', H.Commits[1].Hunks[0].Lines[1]);
    AssertEquals('+  b', H.Commits[1].Hunks[0].Lines[2]);
    AssertEquals(First, H.Commits[2].Info.Hash);

    AssertTrue(FRepo.LineHistory('f.txt', '', 2, 5, 2, Output));
    AssertTrue(H.Parse(Output));
    AssertEquals('at most two', 2, H.Count);

    { The range in an older commit, and the whole file. }
    AssertTrue(FRepo.LineHistory('f.txt', Third + '^', 2, 4, 10, Output));
    AssertTrue(H.Parse(Output));
    AssertEquals(2, H.Count);
    AssertEquals('second', H.Commits[0].Info.Summary);

    AssertTrue(FRepo.LineHistory('f.txt', '', 0, 0, 10, Output));
    AssertTrue(H.Parse(Output));
    AssertEquals(4, H.Count);
    AssertEquals('fourth', H.Commits[0].Info.Summary);
    AssertEquals('line 6 with three lines of context', 3, H.Commits[0].Hunks[0].OldStart);

    { An end past the file is clamped by git, a start past it is an error. }
    AssertTrue(FRepo.LineHistory('f.txt', '', 2, 50, 10, Output));
    AssertFalse('past the end', FRepo.LineHistory('f.txt', '', 40, 50, 10, Output));
    AssertFalse('unknown file', FRepo.LineHistory('nope.txt', '', 1, 2, 10, Output));
  finally
    H.Free;
  end;
end;

{ The local branches are listed and switched to; a switch git refuses
  (an unknown name, a local change it would overwrite) fails with its
  reason and leaves the branch alone. }
{ The file APath as HEAD has it, or '' when HEAD has no such file. }
function HeadFile(const ADir, APath: string): string;
var
  Code: integer;
begin
  if (RunCommandIndir(ADir, 'git', ['show', 'HEAD:' + APath], Result, Code, []) <> 0) or
    (Code <> 0) then
    Result := '';
end;

{ Only the chosen files go in, as they are in the work tree, whatever
  the index holds; the rest stays as it was, staged or untracked. }
procedure TGitRepoTest.TestCommit;
const
  Message = 'Subject'#10#10'# not a comment'#10'body';
var
  Paths: TStringList;
  Id, Text: string;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  WriteFile('a.txt', 'changed'#10);
  WriteFile('staged.txt', 'staged'#10);
  Git(['add', 'staged.txt']);
  WriteFile('staged.txt', 'work tree'#10);
  WriteFile('dir sp/fil å.txt', 'left staged'#10);
  Git(['add', 'dir sp/fil å.txt']);
  Git(['rm', '-q', 'del.txt']);
  Git(['mv', QuoteName, 'moved.txt']);
  WriteFile('br[a].txt', 'literal'#10);
  WriteFile('bra.txt', 'not chosen'#10);
  Paths := TStringList.Create;
  try
    AssertFalse('nothing chosen', FRepo.Commit(Message, Paths, False, Id));
    AssertTrue(FRepo.Error <> '');
    Paths.Add('a.txt');
    Paths.Add('staged.txt');
    Paths.Add('del.txt');
    Paths.Add('moved.txt');
    Paths.Add('br[a].txt');
    AssertTrue(FRepo.Error, FRepo.Commit(Message, Paths, False, Id));
  finally
    Paths.Free;
  end;
  AssertEquals(Trim(Git(['rev-parse', 'HEAD'])), Id);
  AssertEquals('changed'#10, HeadFile(FDir, 'a.txt'));
  AssertEquals('the work tree, not the index', 'work tree'#10, HeadFile(FDir, 'staged.txt'));
  AssertEquals('', HeadFile(FDir, 'del.txt'));
  AssertEquals('the old path of the rename', '', HeadFile(FDir, QuoteName));
  AssertEquals('x'#10, HeadFile(FDir, 'moved.txt'));
  AssertEquals('literal'#10, HeadFile(FDir, 'br[a].txt'));
  AssertEquals('', HeadFile(FDir, 'bra.txt'));
  AssertEquals('a'#10, HeadFile(FDir, 'dir sp/fil å.txt'));
  Text := Git(['status', '--porcelain', '-z']);
  AssertEquals('M  dir sp/fil å.txt'#0'?? bra.txt'#0, Text);
  AssertTrue(FRepo.HeadMessage(Text));
  AssertEquals(Message, Text);
end;

{ The paths an amend keeps: a first commit's every file, then what HEAD
  changed, a rename as both paths, and a merge against its first parent
  alone. }
procedure TGitRepoTest.TestHeadPaths;
var
  Paths: TStringList;
begin
  Paths := TStringList.Create;
  try
    Git(['init', '-q', '-b', 'main']);
    AssertTrue(FRepo.Open(FDir));
    AssertFalse('before the first commit', FRepo.HeadPaths(Paths));
    WriteFile('a.txt', 'a'#10);
    WriteFile('dir sp/b.txt', 'b'#10);
    Commit('first');
    AssertTrue(FRepo.Error, FRepo.HeadPaths(Paths));
    AssertEquals('a.txt|dir sp/b.txt|', Joined(Paths));
    Git(['mv', '--', 'a.txt', '-a.txt']);
    WriteFile('c.txt', 'c'#10);
    Commit('second');
    AssertTrue(FRepo.Error, FRepo.HeadPaths(Paths));
    AssertEquals('-a.txt|a.txt|c.txt|', Joined(Paths));
    Git(['checkout', '-q', '-b', 'side']);
    WriteFile('side.txt', 's'#10);
    Commit('side');
    Git(['checkout', '-q', 'main']);
    WriteFile('main.txt', 'm'#10);
    Commit('main');
    Git(['merge', '-q', '--no-edit', 'side']);
    AssertTrue(FRepo.Error, FRepo.HeadPaths(Paths));
    AssertEquals('side.txt|', Joined(Paths));
  finally
    Paths.Free;
  end;
end;

{ Amend without paths changes only the message; a hook that fails
  stops the commit, with its output as the error (its color sequence at
  the start kept), and the untracked file added for it is untracked
  again. }
procedure TGitRepoTest.TestCommitAmendAndHook;
var
  Paths: TStringList;
  Parent, Id, Text, Hook: string;
  Code: integer;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  WriteFile('a.txt', 'staged'#10);
  Git(['add', 'a.txt']);
  Parent := Trim(Git(['rev-parse', 'HEAD~0']));
  Paths := TStringList.Create;
  try
    AssertTrue(FRepo.Error, FRepo.Commit('renamed', Paths, True, Id));
    AssertTrue(Id <> Parent);
    AssertTrue(FRepo.HeadMessage(Text));
    AssertEquals('renamed', Text);
    AssertEquals('one'#10'two'#10'three'#10, HeadFile(FDir, 'a.txt'));
    AssertEquals('M  a.txt'#0, Git(['status', '--porcelain', '-z']));

    WriteFile('.git/hooks/pre-commit',
      '#!/bin/sh'#10'printf ''\033[31mhook says no\033[0m\n'' >&2'#10'exit 1'#10);
    Hook := IncludeTrailingPathDelimiter(FDir) + SetDirSeparators('.git/hooks/pre-commit');
    {$ifdef UNIX}
    RunCommandIndir(FDir, 'chmod', ['+x', Hook], Text, Code, []);
    {$endif}
    WriteFile('new.txt', 'new'#10);
    Paths.Add('new.txt');
    AssertFalse(FRepo.Commit('blocked', Paths, False, Id));
    AssertEquals(FRepo.Error, 1, Pos(#27'[31mhook says no', FRepo.Error));
    AssertEquals('M  a.txt'#0'?? new.txt'#0, Git(['status', '--porcelain', '-z']));
    { Past the hook, signed off. }
    AssertTrue(FRepo.Error, FRepo.Commit('past the hook', Paths, False, Id, nil,
      [coNoVerify, coSignOff]));
    AssertTrue(FRepo.HeadMessage(Text));
    AssertEquals(Text, 1, Pos('past the hook'#10#10'Signed-off-by: ', Text));
    AssertEquals('new'#10, HeadFile(FDir, 'new.txt'));

    AssertFalse(FRepo.SignOff);
    AssertTrue(FRepo.SetSignOff(True));
    AssertTrue(FRepo.SignOff);
    AssertEquals('true', Trim(Git(['config', '--local', 'gittan.signOff'])));
    AssertTrue(FRepo.SetSignOff(False));
    AssertFalse(FRepo.SignOff);
    AssertTrue('off when off', FRepo.SetSignOff(False));
    { With repo.toml's sign-off = true as the default: on until turned
      off, which the key then says, and back on drops the key. }
    AssertTrue('the default while no key', FRepo.SignOff(True));
    AssertTrue(FRepo.SetSignOff(False, True));
    AssertFalse(FRepo.SignOff(True));
    AssertEquals('false', Trim(Git(['config', '--local', 'gittan.signOff'])));
    AssertTrue(FRepo.SetSignOff(True, True));
    AssertTrue(FRepo.SignOff(True));
    AssertFalse('the key gone', FRepo.SignOff(False));
  finally
    Paths.Free;
  end;
end;

procedure TGitRepoTest.TestCommitUnborn;
var
  Paths: TStringList;
  Id: string;
begin
  Git(['init', '-q']);
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  WriteFile('first.txt', 'first'#10);
  WriteFile('later.txt', 'later'#10);
  Paths := TStringList.Create;
  try
    Paths.Add('first.txt');
    AssertTrue(FRepo.Error, FRepo.Commit('first', Paths, False, Id));
  finally
    Paths.Free;
  end;
  AssertEquals('first'#10, HeadFile(FDir, 'first.txt'));
  AssertEquals('?? later.txt'#0, Git(['status', '--porcelain', '-z']));
end;

{ The first commit made on an unborn branch by another while the
  temporary index, begun empty, is made, and the look at HEAD right
  before git commit failing (git runs through a script, SetGitExe, that
  makes that commit at the second look and fails it): a look that
  fails is not taken for a branch still unborn, the branch is asked
  about again, and nothing is written, as the commit would have the
  other one as its parent and none of its files. }
procedure TGitRepoTest.TestCommitUnbornRaced;
{$IFDEF UNIX}
var
  Paths: TStringList;
  Id, Text, Wrapper, Outside: string;
  Code: integer;
{$ENDIF}
begin
  {$IFDEF UNIX}
  Git(['init', '-q']);
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  Wrapper := IncludeTrailingPathDelimiter(FDir) + '.git/git-first-outside';
  WriteFile('.git/git-first-outside',
    '#!/bin/sh'#10 +
    'git="' + GitExe + '"'#10 +
    'case " $* " in'#10 +
    '*" rev-parse --verify -q HEAD^{commit} "*)'#10 +
    '  if [ ! -e .git/looked-once ]; then'#10 +
    '    touch .git/looked-once'#10 +
    '  elif [ ! -e .git/outside-done ]; then'#10 +
    '    (unset GIT_INDEX_FILE'#10 +
    '    blob=$(echo outside | "$git" hash-object -w --stdin) &&'#10 +
    '    tree=$(printf "100644 blob %s\tother.txt\n" $blob | "$git" mktree) &&'#10 +
    '    "$git" update-ref HEAD $("$git" commit-tree -m outside $tree) &&'#10 +
    '    touch .git/outside-done) >/dev/null 2>&1'#10 +
    '    exit 1'#10 +
    '  fi;;'#10 +
    'esac'#10 +
    'exec "$git" "$@"'#10);
  RunCommandIndir(FDir, 'chmod', ['+x', '.git/git-first-outside'], Text, Code, []);
  AssertTrue(FRepo.Open(FDir));
  WriteFile('first.txt', 'first'#10);
  Paths := TStringList.Create;
  try
    Paths.Add('first.txt');
    SetGitExe(Wrapper);
    try
      AssertFalse('nothing written', FRepo.Commit('first', Paths, False, Id, nil,
        [coNoOperation], #0));
    finally
      SetGitExe('');
    end;
    AssertTrue('the other commit was made', FileExists(IncludeTrailingPathDelimiter(FDir) +
      '.git/outside-done'));
    AssertTrue(FRepo.Error, Pos('Not committed: HEAD could not be read', FRepo.Error) > 0);
    AssertEquals('no id', '', Id);
    Outside := Trim(Git(['rev-parse', 'HEAD']));
    AssertEquals('the other commit alone', 'outside', Trim(Git(['log', '--format=%s'])));
    AssertEquals('outside'#10, Git(['show', 'HEAD:other.txt']));
    AssertFalse('no index.lock left', FileExists(IncludeTrailingPathDelimiter(FDir) +
      '.git/index.lock'));
    { On that commit the same file is committed, and keeps the other. }
    Git(['reset', '-q', '--mixed', 'HEAD']);
    AssertTrue(FRepo.Error, FRepo.Commit('first', Paths, False, Id, nil, [coNoOperation],
      Outside));
    AssertEquals('first'#10, HeadFile(FDir, 'first.txt'));
    AssertEquals('outside'#10, Git(['show', 'HEAD:other.txt']));
  finally
    Paths.Free;
  end;
  {$ENDIF}
end;

{ A part goes in with its own text, the work tree's mode and the rest
  of the chosen files; the real index then holds the committed text, so
  what was left out shows as not staged, and a staged file not chosen
  stays staged. A hook that fails leaves the index as it was; an amend
  takes parts too. }
{ A deleted file with lines left out of the commit is gone from the
  temporary index after add -A; its part keeps the mode HEAD has. }
{ A block left out of a commit goes in as HEAD has it, a CRLF line in
  an LF file with its CR (FileChanges' CrMark, LeaveOutText). }
procedure TGitRepoTest.TestCommitPartsKeepCr;
var
  Paths, Lines: TStringList;
  Parts: TGittanCommitParts;
  Left: array of TGittanKeep;
  Res: RawByteString;
  Id, Err: string;
  Found: integer;
begin
  Git(['init', '-q']);
  Git(['config', 'core.autocrlf', 'false']);
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  WriteFile('m.txt', 'one'#10'two'#13#10'three'#10'four'#10);
  Commit('files');
  WriteFile('m.txt', 'one'#10'TWO'#10'three'#10'FOUR'#10);
  AssertTrue(FRepo.Open(FDir));
  Lines := TStringList.Create;
  Paths := TStringList.Create;
  try
    AssertTrue(FRepo.Error, FRepo.FileChanges('m.txt', Lines));
    Left := nil;
    SetLength(Left, 1);
    Left[0].HasOld := True;
    Left[0].HasNew := True;
    Left[0].Old := 'two';
    Left[0].New := 'TWO';
    Left[0].Line := 2;
    AssertTrue(Err, LeaveOutText(ReadFileBytes(IncludeTrailingPathDelimiter(FDir) + 'm.txt'),
      Lines, Left, Res, Found, Err));
    AssertEquals(1, Found);
    Parts := nil;
    SetLength(Parts, 1);
    Parts[0].Path := 'm.txt';
    Parts[0].Text := Res;
    Paths.Add('m.txt');
    AssertTrue(FRepo.Error, FRepo.Commit('part', Paths, False, Id, Parts));
    AssertEquals('the blob as HEAD had the line', 'one'#10'two'#13#10'three'#10'FOUR'#10,
      HeadFile(FDir, 'm.txt'));
  finally
    Paths.Free;
    Lines.Free;
  end;
end;

{ A last line that ends in a CR of its own and no newline is put back
  with its CR (NoNewlineCrMark). }
procedure TGitRepoTest.TestCommitPartsKeepBareCr;
var
  Paths, Lines: TStringList;
  Parts: TGittanCommitParts;
  Left: array of TGittanKeep;
  Res: RawByteString;
  Id, Err: string;
  Found: integer;
begin
  Git(['init', '-q']);
  Git(['config', 'core.autocrlf', 'false']);
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  WriteFile('m.txt', 'one'#10'two'#10'three'#13);
  Commit('files');
  WriteFile('m.txt', 'ONE'#10'two'#10'THREE');
  AssertTrue(FRepo.Open(FDir));
  Lines := TStringList.Create;
  Paths := TStringList.Create;
  try
    AssertTrue(FRepo.Error, FRepo.FileChanges('m.txt', Lines));
    AssertEquals('-one|+ONE| two|-three|+THREE|', Joined(Lines));
    AssertTrue('the old last line', Lines.Objects[3] = NoNewlineCrMark);
    AssertTrue('the new last line', Lines.Objects[4] = NoNewlineMark);
    Left := nil;
    SetLength(Left, 1);
    Left[0].HasOld := True;
    Left[0].HasNew := True;
    Left[0].Old := 'three';
    Left[0].New := 'THREE';
    Left[0].Line := 3;
    AssertTrue(Err, LeaveOutText(ReadFileBytes(IncludeTrailingPathDelimiter(FDir) + 'm.txt'),
      Lines, Left, Res, Found, Err));
    AssertEquals(1, Found);
    AssertEquals('ONE'#10'two'#10'three'#13, Res);
    Parts := nil;
    SetLength(Parts, 1);
    Parts[0].Path := 'm.txt';
    Parts[0].Text := Res;
    Paths.Add('m.txt');
    AssertTrue(FRepo.Error, FRepo.Commit('part', Paths, False, Id, Parts));
    AssertEquals('the blob as HEAD had its end', 'ONE'#10'two'#10'three'#13,
      HeadFile(FDir, 'm.txt'));
  finally
    Paths.Free;
    Lines.Free;
  end;
end;

{ A gitlink that moved is a path between the commits, also with
  .gitmodules' ignore = all, which hides it from what is shown. }
procedure TGitRepoTest.TestPathsBetweenGitlink;
var
  List: TStringList;
  First: string;
begin
  Git(['init', '-q']);
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  WriteFile('.gitmodules', '[submodule "sub"]'#10#9'path = sub'#10#9'url = ./sub'#10 +
    #9'ignore = all'#10);
  Git(['add', '.gitmodules']);
  Git(['update-index', '--add', '--cacheinfo',
    '160000,1111111111111111111111111111111111111111,sub']);
  Git(['commit', '-q', '-m', 'one']);
  First := Trim(Git(['rev-parse', 'HEAD']));
  Git(['update-index', '--cacheinfo', '160000,2222222222222222222222222222222222222222,sub']);
  Git(['commit', '-q', '-m', 'two']);
  AssertTrue(FRepo.Open(FDir));
  List := TStringList.Create;
  try
    AssertTrue(FRepo.Error, FRepo.PathsBetween(First, 'HEAD', List));
    AssertEquals('sub|', Joined(List));
  finally
    List.Free;
  end;
end;

procedure TGitRepoTest.TestCommitPartOfDeletedScript;
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Id: string;
begin
  MakeHistory;
  WriteFile('run.sh', 'one'#10'two'#10);
  Git(['add', 'run.sh']);
  Git(['update-index', '--chmod=+x', 'run.sh']);
  Git(['commit', '-q', '-m', 'script']);
  DeleteFile(IncludeTrailingPathDelimiter(FDir) + 'run.sh');
  AssertTrue(FRepo.Open(FDir));
  Parts := nil;
  SetLength(Parts, 1);
  Parts[0].Path := 'run.sh';
  Parts[0].Text := 'one'#10;
  Paths := TStringList.Create;
  try
    Paths.Add('run.sh');
    AssertTrue(FRepo.Error, FRepo.Commit('part', Paths, False, Id, Parts));
    AssertEquals('one'#10, HeadFile(FDir, 'run.sh'));
    AssertEquals('100755', Copy(Git(['ls-tree', 'HEAD', 'run.sh']), 1, 6));
  finally
    Paths.Free;
  end;
end;

{ A chosen deletion with a folder in its place takes the deletion
  alone, with a part of another file and without: the file in the
  folder is not chosen, and stays untracked. }
procedure TGitRepoTest.TestCommitDeletedNowFolder;
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Id: string;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  DeleteFile(IncludeTrailingPathDelimiter(FDir) + 'del.txt');
  AssertTrue(ForceDirectories(IncludeTrailingPathDelimiter(FDir) + 'del.txt'));
  WriteFile('del.txt' + PathDelim + 'child', 'child'#10);
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  AssertTrue(FRepo.Open(FDir));
  Parts := nil;
  SetLength(Parts, 1);
  Parts[0].Path := 'a.txt';
  Parts[0].Text := 'ONE'#10'two'#10'three'#10;
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    Paths.Add('del.txt');
    AssertTrue(FRepo.Error, FRepo.Commit('part', Paths, False, Id, Parts, [coNoOperation]));
    AssertEquals('M'#9'a.txt'#10'D'#9'del.txt'#10,
      Git(['diff', '--name-status', 'HEAD~1', 'HEAD']));
    AssertEquals(' M a.txt'#0'?? del.txt/child'#0,
      Git(['status', '--porcelain', '-z', '--untracked-files=all']));
    { Without a part: git commit --only refuses the path. }
    Git(['reset', '-q', '--hard', 'HEAD~1']);
    DeleteFile(IncludeTrailingPathDelimiter(FDir) + 'del.txt');
    AssertTrue(ForceDirectories(IncludeTrailingPathDelimiter(FDir) + 'del.txt'));
    WriteFile('del.txt' + PathDelim + 'child', 'child'#10);
    Paths.Clear;
    Paths.Add('del.txt');
    AssertTrue(FRepo.Error, FRepo.Commit('gone', Paths, False, Id));
    AssertEquals('D'#9'del.txt'#10, Git(['diff', '--name-status', 'HEAD~1', 'HEAD']));
    AssertEquals('?? del.txt/child'#0,
      Git(['status', '--porcelain', '-z', '--untracked-files=all']));
    { One of its lines deleted alone: the commit has the file with the
      other, and so has the real index, not a deletion staged. }
    Git(['reset', '-q', '--hard', 'HEAD~1']);
    WriteFile('del.txt', 'one'#10'two'#10);
    Git(['commit', '-q', '-am', 'two lines']);
    DeleteFile(IncludeTrailingPathDelimiter(FDir) + 'del.txt');
    AssertTrue(ForceDirectories(IncludeTrailingPathDelimiter(FDir) + 'del.txt'));
    WriteFile('del.txt' + PathDelim + 'child', 'child'#10);
    Parts := nil;
    SetLength(Parts, 1);
    Parts[0].Path := 'del.txt';
    Parts[0].Text := 'two'#10;
    AssertTrue(FRepo.Error, FRepo.Commit('one line', Paths, False, Id, Parts, [coNoOperation]));
    AssertEquals('two'#10, Git(['show', 'HEAD:del.txt']));
    AssertEquals(' D del.txt'#0'?? del.txt/child'#0,
      Git(['status', '--porcelain', '-z', '--untracked-files=all']));
  finally
    Paths.Free;
  end;
end;

{ A commit made on the branch between the last look at HEAD and git's
  own (git runs through a script, SetGitExe, that makes one right
  before git commit runs): the commit is made on top of it, with its
  id, and said; the real index takes the committed file as the new
  HEAD has it. }
procedure TGitRepoTest.TestCommitThroughIndexRaced;
{$IFDEF UNIX}
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Id, Text, Wrapper: string;
  Code: integer;
{$ENDIF}
begin
  {$IFDEF UNIX}
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  Wrapper := IncludeTrailingPathDelimiter(FDir) + '.git/git-outside-first';
  WriteFile('.git/git-outside-first',
    '#!/bin/sh'#10 +
    'git="' + GitExe + '"'#10 +
    'case " $* " in'#10 +
    '*" commit -F "*)'#10 +
    '  if [ ! -e .git/outside-done ]; then'#10 +
    '    touch .git/outside-done'#10 +
    '    (unset GIT_INDEX_FILE'#10 +
    '    echo outside > staged.txt'#10 +
    '    "$git" add staged.txt'#10 +
    '    "$git" commit -q --no-verify -m outside) >/dev/null 2>&1'#10 +
    '  fi;;'#10 +
    'esac'#10 +
    'exec "$git" "$@"'#10);
  RunCommandIndir(FDir, 'chmod', ['+x', '.git/git-outside-first'], Text, Code, []);
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  AssertTrue(FRepo.Open(FDir));
  Parts := nil;
  SetLength(Parts, 1);
  Parts[0].Path := 'a.txt';
  Parts[0].Text := 'ONE'#10'two'#10'three'#10;
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    SetGitExe(Wrapper);
    try
      AssertFalse(FRepo.Commit('part', Paths, False, Id, Parts));
    finally
      SetGitExe('');
    end;
    AssertTrue('the other commit was made', FileExists(IncludeTrailingPathDelimiter(FDir) +
      '.git/outside-done'));
    AssertTrue(FRepo.Error, Pos('Another commit', FRepo.Error) > 0);
    AssertEquals(Trim(Git(['rev-parse', 'HEAD'])), Id);
    AssertEquals('outside', Trim(Git(['log', '-1', '--format=%s', 'HEAD~1'])));
    AssertEquals(' M a.txt'#0'M  staged.txt'#0, Git(['status', '--porcelain', '-z']));
    { Without one, the same commit goes through. }
    Git(['reset', '-q', '--mixed', 'HEAD']);
    Parts[0].Text := 'one'#10'two'#10'THREE'#10;
    AssertTrue(FRepo.Error, FRepo.Commit('part', Paths, False, Id, Parts));
    AssertEquals('part', Trim(Git(['log', '-1', '--format=%s', 'HEAD'])));
    AssertEquals('part', Trim(Git(['log', '-1', '--format=%s', 'HEAD~1'])));
  finally
    Paths.Free;
  end;
  {$ENDIF}
end;

{ A commit made on the branch while the temporary index is made (by an
  fsmonitor hook, which git add runs in that index), after HEAD was
  read and found to be the commit agreed to: HEAD is read again before
  git commit, under index.lock for a planned commit, and nothing is
  written, as the commit would have the other one as its parent and
  undo its change with the old tree's files. The same for a commit
  held to nothing. }
procedure TGitRepoTest.TestCommitHeadMovedPrepared;
{$IFDEF UNIX}
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Id, Text, Branch, Head, Outside: string;
  Code: integer;
{$ENDIF}
begin
  {$IFDEF UNIX}
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  Head := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('.git/outside.sh',
    '#!/bin/sh'#10 +
    '[ -n "$GIT_INDEX_FILE" ] || exit 1'#10 +
    '[ -e .git/outside-done ] && exit 1'#10 +
    'touch .git/outside-done'#10 +
    'unset GIT_INDEX_FILE'#10 +
    'echo outside >> staged.txt'#10 +
    'git -c core.fsmonitor= add staged.txt'#10 +
    'git -c core.fsmonitor= commit -q --no-verify -m outside'#10 +
    'exit 1'#10);
  RunCommandIndir(FDir, 'chmod', ['+x', '.git/outside.sh'], Text, Code, []);
  Git(['config', 'core.fsmonitor', '.git/outside.sh']);
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  AssertTrue(FRepo.Open(FDir));
  Parts := nil;
  SetLength(Parts, 1);
  Parts[0].Path := 'a.txt';
  Parts[0].Text := 'ONE'#10'two'#10'three'#10;
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    AssertFalse('planned', FRepo.Commit('part', Paths, False, Id, Parts, [coNoOperation], Head,
      Branch));
    AssertTrue('the hook ran', FileExists(IncludeTrailingPathDelimiter(FDir) +
      '.git/outside-done'));
    AssertTrue(FRepo.Error, Pos('HEAD moved to another commit while the commit was prepared',
      FRepo.Error) > 0);
    AssertEquals('no commit to say', '', Id);
    Outside := Trim(Git(['-c', 'core.fsmonitor=', 'rev-parse', 'HEAD']));
    AssertEquals('outside', Trim(Git(['-c', 'core.fsmonitor=', 'log', '-1', '--format=%s',
      'HEAD'])));
    AssertEquals('on the commit agreed to', Head, Trim(Git(['-c', 'core.fsmonitor=',
      'rev-parse', 'HEAD~1'])));
    AssertEquals('the index and the file as they were', ' M a.txt'#0,
      Git(['-c', 'core.fsmonitor=', 'status', '--porcelain', '-z']));
    AssertFalse('no index.lock left', FileExists(IncludeTrailingPathDelimiter(FDir) +
      '.git/index.lock'));
    { Held to nothing, and no lock: the same look. }
    DeleteFile(IncludeTrailingPathDelimiter(FDir) + '.git/outside-done');
    AssertFalse('held to nothing: ' + FRepo.Error, FRepo.Commit('part', Paths, False, Id, Parts));
    AssertTrue(FRepo.Error, Pos('HEAD moved to another commit while the commit was prepared',
      FRepo.Error) > 0);
    AssertEquals('', Id);
    AssertEquals('outside', Trim(Git(['-c', 'core.fsmonitor=', 'log', '-1', '--format=%s',
      'HEAD'])));
    AssertEquals(Outside, Trim(Git(['-c', 'core.fsmonitor=', 'rev-parse', 'HEAD~1'])));
    { With nothing in between, on the commit agreed to: made. }
    Git(['config', '--unset', 'core.fsmonitor']);
    Outside := Trim(Git(['rev-parse', 'HEAD']));
    AssertTrue(FRepo.Error, FRepo.Commit('part', Paths, False, Id, Parts, [coNoOperation],
      Outside, Branch));
    AssertEquals(Trim(Git(['rev-parse', 'HEAD'])), Id);
    AssertEquals(Outside, Trim(Git(['rev-parse', Id + '^'])));
  finally
    Paths.Free;
  end;
  {$ENDIF}
end;

{ A cherry-pick begun while a commit laid out as its files alone is
  made (by the pre-commit hook, inside git commit, after the last look),
  which git commit would end as its own: it cannot write the index,
  whose lock the commit holds, so it does not begin, and the commit is
  an ordinary one with its files alone. }
procedure TGitRepoTest.TestCommitCherryPickRaced;
{$IFDEF UNIX}
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Id, Text, Branch: string;
  Code: integer;
{$ENDIF}
begin
  {$IFDEF UNIX}
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  Git(['checkout', '-q', '-b', 'topic']);
  WriteFile('staged.txt', 'topic'#10);
  Commit('topic');
  Git(['checkout', '-q', Branch]);
  WriteFile('staged.txt', 'main'#10);
  Commit('main');
  WriteFile('.git/hooks/pre-commit',
    '#!/bin/sh'#10 +
    '[ -e .git/pick-tried ] && exit 0'#10 +
    'touch .git/pick-tried'#10 +
    'unset GIT_INDEX_FILE'#10 +
    'git cherry-pick topic >.git/pick-said 2>&1'#10 +
    'exit 0'#10);
  RunCommandIndir(FDir, 'chmod', ['+x', '.git/hooks/pre-commit'], Text, Code, []);
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  AssertTrue(FRepo.Open(FDir));
  Parts := nil;
  SetLength(Parts, 1);
  Parts[0].Path := 'a.txt';
  Parts[0].Text := 'ONE'#10'two'#10'three'#10;
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    AssertTrue(FRepo.Error, FRepo.Commit('part', Paths, False, Id, Parts, [coNoOperation]));
  finally
    Paths.Free;
  end;
  AssertTrue('the hook ran', FileExists(IncludeTrailingPathDelimiter(FDir) +
    '.git/pick-tried'));
  { Refused at the lock, not by the changed file or anything else. }
  Text := ReadFileBytes(IncludeTrailingPathDelimiter(FDir) + '.git/pick-said');
  AssertTrue('refused at index.lock: ' + Text, Pos('index.lock', Text) > 0);
  AssertEquals('', FRepo.Operation);
  AssertEquals(Trim(Git(['rev-parse', 'HEAD'])), Id);
  AssertEquals('part', Trim(Git(['log', '-1', '--format=%s', 'HEAD'])));
  AssertEquals('main', Trim(Git(['log', '-1', '--format=%s', 'HEAD~1'])));
  AssertEquals('a.txt'#10, Git(['diff-tree', '--no-commit-id', '--name-only', '-r', 'HEAD']));
  { The cherry-pick did not begin: no conflict in its file. }
  AssertEquals(' M a.txt'#0, Git(['status', '--porcelain', '-z']));
  AssertEquals('main'#10, ReadFileBytes(IncludeTrailingPathDelimiter(FDir) + 'staged.txt'));
  AssertEquals('no index.lock left', False, FileExists(IncludeTrailingPathDelimiter(FDir) +
    '.git/index.lock'));
  {$ENDIF}
end;

{ Another branch checked out right after a commit through the temporary
  index (by the post-commit hook): the index is that branch's now, and
  the commit's files are not staged into it; CommitNote says it was
  left. }
procedure TGitRepoTest.TestCommitCheckoutRaced;
{$IFDEF UNIX}
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Id, Text, Branch: string;
  Code: integer;
{$ENDIF}
begin
  {$IFDEF UNIX}
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  Git(['branch', 'topic']);
  WriteFile('.git/hooks/post-commit',
    '#!/bin/sh'#10 +
    'unset GIT_INDEX_FILE'#10 +
    'git checkout -q topic'#10);
  RunCommandIndir(FDir, 'chmod', ['+x', '.git/hooks/post-commit'], Text, Code, []);
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  AssertTrue(FRepo.Open(FDir));
  Parts := nil;
  SetLength(Parts, 1);
  Parts[0].Path := 'a.txt';
  Parts[0].Text := 'ONE'#10'two'#10'three'#10;
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    AssertTrue(FRepo.Error, FRepo.Commit('part', Paths, False, Id, Parts));
  finally
    Paths.Free;
  end;
  AssertEquals('topic', Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD'])));
  AssertEquals(Trim(Git(['rev-parse', Branch])), Id);
  AssertTrue('said', FRepo.CommitNote <> '');
  AssertEquals('nothing staged on topic', '', Git(['diff', '--cached', '--name-only']));
  AssertEquals(' M a.txt'#0, Git(['status', '--porcelain', '-z']));
  {$ENDIF}
end;

{ A tag named like the short id git prints for the commit it wrote,
  on the commit before, and HEAD pointed at another branch there (both
  by the post-commit hook, which runs before git prints): the short id
  is read as an object's id, not as the tag, so the commit is found on
  the branch it was meant for and the commit is made as agreed to. Read
  as a name it would be the commit before, found at HEAD, and the
  commit said as made on the other branch with that id. }
procedure TGitRepoTest.TestCommitWrittenNotByName;
{$IFDEF UNIX}
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Id, Text, Branch, Head: string;
  Code: integer;
{$ENDIF}
begin
  {$IFDEF UNIX}
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  Head := Trim(Git(['rev-parse', 'HEAD']));
  Git(['branch', 'topic']);
  WriteFile('.git/hooks/post-commit',
    '#!/bin/sh'#10 +
    'git tag $(git rev-parse --short HEAD) ' + Head + ' &&'#10 +
    'git symbolic-ref HEAD refs/heads/topic'#10);
  RunCommandIndir(FDir, 'chmod', ['+x', '.git/hooks/post-commit'], Text, Code, []);
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  AssertTrue(FRepo.Open(FDir));
  Parts := nil;
  SetLength(Parts, 1);
  Parts[0].Path := 'a.txt';
  Parts[0].Text := 'ONE'#10'two'#10'three'#10;
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    FRepo.Commit('part', Paths, False, Id, Parts, [coNoOperation], Head, Branch);
    AssertEquals('HEAD was pointed elsewhere', 'topic',
      Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD'])));
    AssertEquals('the tag is the commit before', Head,
      Trim(Git(['rev-parse', 'refs/tags/' + Trim(Git(['rev-parse', '--short', Branch]))])));
    AssertTrue('a new commit', Id <> Head);
    AssertEquals('the commit written', Trim(Git(['rev-parse', 'refs/heads/' + Branch])), Id);
    AssertEquals(FRepo.Error, 0, Pos('made on the branch topic', FRepo.Error));
    AssertEquals(FRepo.Error, 0, Pos('could not be checked', FRepo.Error));
    AssertFalse('no index.lock left', FileExists(IncludeTrailingPathDelimiter(FDir) +
      '.git/index.lock'));
  finally
    Paths.Free;
  end;
  {$ENDIF}
end;

{ An index that is a symbolic link is locked where git locks it, beside
  the file the link leads to: a git add meanwhile is refused at that
  lock, the new index goes into the file and the link stays a link. A
  link through more others than git follows is not locked at all. }
procedure TGitRepoTest.TestLockIndexLinked;
{$IFDEF UNIX}
var
  GitDir, Text: string;
  Code, i: integer;
{$ENDIF}
begin
  {$IFDEF UNIX}
  MakeHistory;
  GitDir := IncludeTrailingPathDelimiter(FDir) + '.git/';
  AssertTrue(ForceDirectories(GitDir + 'elsewhere'));
  AssertTrue(RenameFile(GitDir + 'index', GitDir + 'elsewhere/index'));
  AssertEquals(0, FpSymlink(PChar('elsewhere/index'), PChar(GitDir + 'index')));
  WriteFile('new.txt', 'new'#10);
  WriteFile('other.txt', 'other'#10);
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.Error, FRepo.LockIndex);
  try
    AssertTrue('locked beside the file', FileExists(GitDir + 'elsewhere/index.lock'));
    AssertFalse('not beside the link', FileExists(GitDir + 'index.lock'));
    AssertEquals(0, RunCommandIndir(FDir, 'git', ['add', 'other.txt'], Text, Code,
      [poStderrToOutPut]));
    AssertTrue('git add is refused', Code <> 0);
    AssertTrue(Text, Pos('index.lock', Text) > 0);
    AssertTrue(FRepo.Error, FRepo.RunLocked(['add', 'new.txt'], Text));
    AssertTrue(FRepo.Error, FRepo.UnlockIndex(True));
  finally
    FRepo.UnlockIndex(False);
  end;
  AssertEquals('', FRepo.LockLeft);
  AssertFalse(FileExists(GitDir + 'elsewhere/index.lock'));
  AssertEquals('still a link', 'elsewhere/index', fpReadLink(GitDir + 'index'));
  AssertEquals('A  new.txt'#0'?? other.txt'#0, Git(['status', '--porcelain', '-z']));
  { Five links git follows, and locks beside the sixth name: l1 to l5
    after the index's own make six. }
  DeleteFile(GitDir + 'index');
  AssertEquals(0, FpSymlink(PChar('l1'), PChar(GitDir + 'index')));
  for i := 1 to 4 do
    AssertEquals(0, FpSymlink(PChar('l' + IntToStr(i + 1)), PChar(GitDir + 'l' + IntToStr(i))));
  AssertEquals(0, FpSymlink(PChar('elsewhere/index'), PChar(GitDir + 'l5')));
  AssertFalse(FRepo.LockIndex);
  AssertTrue(FRepo.Error, Pos('symbolic link', FRepo.Error) > 0);
  AssertFalse(FileExists(GitDir + 'elsewhere/index.lock'));
  { One fewer is followed to its end, as git does. }
  DeleteFile(GitDir + 'l4');
  AssertEquals(0, FpSymlink(PChar('elsewhere/index'), PChar(GitDir + 'l4')));
  AssertTrue(FRepo.Error, FRepo.LockIndex);
  AssertTrue(FileExists(GitDir + 'elsewhere/index.lock'));
  AssertTrue(FRepo.Error, FRepo.UnlockIndex(False));
  { A colon or a backslash in a target is a character of a name here,
    not a drive or a separator: the target is beside its link, the
    link 'b\l' too, whose own target is put in its folder, not after
    the backslash. }
  for i := 1 to 5 do
    DeleteFile(GitDir + 'l' + IntToStr(i));
  DeleteFile(GitDir + 'index');
  AssertTrue(RenameFile(GitDir + 'elsewhere/index', GitDir + 'a:index'));
  AssertEquals(0, FpSymlink(PChar('b\l'), PChar(GitDir + 'index')));
  AssertEquals(0, FpSymlink(PChar('a:index'), PChar(GitDir + 'b\l')));
  AssertTrue(FRepo.Error, FRepo.LockIndex);
  try
    AssertTrue('locked beside the file', FileExists(GitDir + 'a:index.lock'));
    AssertEquals(0, RunCommandIndir(FDir, 'git', ['add', 'other.txt'], Text, Code,
      [poStderrToOutPut]));
    AssertTrue('git add is refused', Code <> 0);
    AssertTrue(Text, Pos('index.lock', Text) > 0);
    AssertFalse('not beside the link', FileExists(GitDir + 'index.lock'));
    AssertFalse('nor after the backslash', FileExists(GitDir + 'b\a:index.lock'));
    AssertTrue(FRepo.Error, FRepo.RunLocked(['add', 'other.txt'], Text));
    AssertTrue(FRepo.Error, FRepo.UnlockIndex(True));
  finally
    FRepo.UnlockIndex(False);
  end;
  AssertFalse(FileExists(GitDir + 'a:index.lock'));
  AssertEquals('still a link', 'b\l', fpReadLink(GitDir + 'index'));
  AssertEquals('A  new.txt'#0'A  other.txt'#0, Git(['status', '--porcelain', '-z']));
  {$ENDIF}
end;

{ An index.lock that cannot be removed (the git directory read-only by
  then) is said with its path and kept in LockLeft; a commit made says
  it in its note, beside the index that could not be written. }
procedure TGitRepoTest.TestUnlockIndexLockLeft;
{$IFDEF UNIX}
var
  GitDir, Lock, Id, Text: string;
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Code: integer;
{$ENDIF}
begin
  {$IFDEF UNIX}
  { Root removes a file from any folder. }
  if FpGetEUid = 0 then
    Exit;
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  GitDir := IncludeTrailingPathDelimiter(FDir) + '.git';
  AssertTrue(FRepo.Open(FDir));
  { As the repository names it: the temporary folder is a link here. }
  Lock := IncludeTrailingPathDelimiter(FRepo.GitDir) + 'index.lock';
  AssertTrue(FRepo.Error, FRepo.LockIndex);
  try
    AssertEquals(0, FpChmod(GitDir, &555));
    AssertFalse('not removed', FRepo.UnlockIndex(False));
  finally
    FpChmod(GitDir, &755);
  end;
  AssertEquals(Lock, FRepo.LockLeft);
  AssertTrue(FRepo.Error, Pos(Lock, FRepo.Error) > 0);
  AssertTrue('still there', FileExists(Lock));
  AssertTrue(DeleteFile(Lock));
  { The folder closed to searching too: the lock cannot be removed nor
    looked for, which is not the lock gone. }
  AssertTrue(FRepo.Error, FRepo.LockIndex);
  try
    AssertEquals(0, FpChmod(GitDir, &444));
    AssertFalse('not removed, nor seen', FRepo.UnlockIndex(False));
  finally
    FpChmod(GitDir, &755);
  end;
  AssertEquals(Lock, FRepo.LockLeft);
  AssertTrue(FRepo.Error, Pos(Lock, FRepo.Error) > 0);
  AssertFalse('nothing written', FRepo.IndexWritten);
  AssertTrue('still there', FileExists(Lock));
  AssertTrue(DeleteFile(Lock));
  { Taken and given back again, nothing is left. }
  AssertTrue(FRepo.Error, FRepo.LockIndex);
  AssertTrue(FRepo.Error, FRepo.UnlockIndex(False));
  AssertEquals('', FRepo.LockLeft);
  AssertFalse(FileExists(Lock));
  { A commit holding the lock, whose post-commit hook takes the
    writing away from the git directory. }
  WriteFile('.git/hooks/post-commit', '#!/bin/sh'#10'chmod 555 .git'#10);
  RunCommandIndir(FDir, 'chmod', ['+x', '.git/hooks/post-commit'], Text, Code, []);
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  Parts := nil;
  SetLength(Parts, 1);
  Parts[0].Path := 'a.txt';
  Parts[0].Text := 'ONE'#10'two'#10'three'#10;
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    try
      AssertTrue(FRepo.Error, FRepo.Commit('part', Paths, False, Id, Parts, [coNoOperation]));
    finally
      FpChmod(GitDir, &755);
    end;
    AssertEquals(Trim(Git(['rev-parse', 'HEAD'])), Id);
    AssertEquals(Lock, FRepo.LockLeft);
    AssertTrue(FRepo.CommitNote, Pos(Lock, FRepo.CommitNote) > 0);
    AssertTrue(FRepo.CommitNote, Pos('could not be written', FRepo.CommitNote) > 0);
    AssertFalse(FRepo.IndexWritten);
    AssertTrue(DeleteFile(Lock));
  finally
    Paths.Free;
  end;
  {$ENDIF}
end;

{ A commit made on the branch from outside after a commit through the
  temporary index, before its files are reset in the real index: the
  index has that later commit's entries, which a reset to the earlier
  one would stage the reversal of, so it is left as it is, with a
  note. The other commit is made at a known moment: git runs through a
  script here, which makes it, and sets the index to it, right after
  the rev-list that reads the id of the commit just made, before it
  gives that answer back. }
procedure TGitRepoTest.TestCommitTipAdvanced;
{$IFDEF UNIX}
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Id, Text, Real, Wrapper: string;
  Code: integer;
{$ENDIF}
begin
  {$IFDEF UNIX}
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  Real := GitExe;
  Wrapper := IncludeTrailingPathDelimiter(FDir) + '.git/git-then-later';
  WriteFile('.git/git-then-later',
    '#!/bin/sh'#10 +
    'git="' + Real + '"'#10 +
    '"$git" "$@"'#10 +
    'code=$?'#10 +
    'case " $* " in'#10 +
    '*" rev-list --parents -n 1 "*)'#10 +
    '  if [ ! -e .git/later-done ]; then'#10 +
    '    unset GIT_INDEX_FILE'#10 +
    '    blob=$(echo descendant | "$git" hash-object -w --stdin) &&'#10 +
    '    "$git" read-tree HEAD &&'#10 +
    '    "$git" update-index --cacheinfo 100644,$blob,a.txt &&'#10 +
    '    tree=$("$git" write-tree) &&'#10 +
    '    "$git" update-ref HEAD $("$git" commit-tree -p HEAD -m later $tree) &&'#10 +
    '    touch .git/later-done'#10 +
    '  fi >/dev/null 2>&1;;'#10 +
    'esac'#10 +
    'exit $code'#10);
  RunCommandIndir(FDir, 'chmod', ['+x', '.git/git-then-later'], Text, Code, []);
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  AssertTrue(FRepo.Open(FDir));
  Parts := nil;
  SetLength(Parts, 1);
  Parts[0].Path := 'a.txt';
  Parts[0].Text := 'ONE'#10'two'#10'three'#10;
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    SetGitExe(Wrapper);
    try
      AssertTrue(FRepo.Error, FRepo.Commit('part', Paths, False, Id, Parts));
    finally
      SetGitExe('');
    end;
  finally
    Paths.Free;
  end;
  AssertTrue('the other commit was made', FileExists(IncludeTrailingPathDelimiter(FDir) +
    '.git/later-done'));
  AssertEquals('later', Trim(Git(['log', '-1', '--format=%s', 'HEAD'])));
  AssertEquals(Trim(Git(['rev-parse', 'HEAD~1'])), Id);
  AssertTrue(FRepo.CommitNote, Pos('another commit made, while the commit was made',
    FRepo.CommitNote) > 0);
  AssertTrue(FRepo.CommitNote, Pos('the index was left as it was', FRepo.CommitNote) > 0);
  AssertEquals('the index keeps the later commit''s file', '',
    Git(['diff', '--cached', '--name-only']));
  AssertEquals('descendant'#10, Git(['show', ':a.txt']));
  AssertFalse('no index.lock left', FileExists(IncludeTrailingPathDelimiter(FDir) +
    '.git/index.lock'));
  {$ENDIF}
end;

{ Another branch at the same commit checked out while the temporary
  index is made (by an fsmonitor hook, which git add runs in it): the
  commit would go to that branch, so it is not made, asked once
  index.lock is held, against the branch agreed to and without one
  against the branch the index was made on. A branch agreed to that is
  not the one checked out commits nothing either. }
{ A commit held to its files as they were looked at (ASeen): one edited
  since is not committed, and neither is another file of the commit
  with it; as it was looked at, it is. }
procedure TGitRepoTest.TestCommitSeen;
var
  Paths: TStringList;
  Seen: TGittanSeenFiles;
  Id, Head: string;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Head := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('seen.txt', 'reviewed'#10);
  WriteFile('other.txt', 'other'#10);
  Seen := nil;
  SetLength(Seen, 2);
  Seen[0].Path := 'seen.txt';
  Seen[0].Stamp := FileFingerprint(IncludeTrailingPathDelimiter(FDir) + 'seen.txt');
  Seen[1].Path := 'other.txt';
  Seen[1].Stamp := FileFingerprint(IncludeTrailingPathDelimiter(FDir) + 'other.txt');
  Paths := TStringList.Create;
  try
    Paths.Add('seen.txt');
    Paths.Add('other.txt');
    WriteFile('seen.txt', 'edited since'#10);
    AssertFalse('an edited file is not committed', FRepo.Commit('seen', Paths, False, Id, nil,
      [], '', '', Seen));
    AssertTrue(FRepo.Error, Pos('Not committed: seen.txt was edited', FRepo.Error) > 0);
    AssertEquals('no commit made', Head, Trim(Git(['rev-parse', 'HEAD'])));
    AssertEquals('nothing staged', '', Trim(Git(['diff', '--cached', '--name-only'])));
    AssertFalse('no index.lock left', FileExists(IncludeTrailingPathDelimiter(FDir) +
      '.git/index.lock'));
    WriteFile('seen.txt', 'reviewed'#10);
    AssertTrue(FRepo.Error, FRepo.Commit('seen', Paths, False, Id, nil, [], '', '', Seen));
    AssertEquals('reviewed'#10, HeadFile(FDir, 'seen.txt'));
    AssertEquals('other'#10, HeadFile(FDir, 'other.txt'));
    { Looked at as an edit, and taken out of the index since with its
      bytes kept: the commit would delete it. As a deletion looked at,
      it does. }
    WriteFile('seen.txt', 'edited'#10);
    Head := Trim(Git(['rev-parse', 'HEAD']));
    Paths.Clear;
    Paths.Add('seen.txt');
    SetLength(Seen, 1);
    Seen[0].Stamp := FileFingerprint(IncludeTrailingPathDelimiter(FDir) + 'seen.txt');
    Seen[0].Kinds := 1 shl Ord(ckModified);
    Git(['rm', '--cached', '-q', 'seen.txt']);
    AssertFalse('an edit that is a deletion now', FRepo.Commit('edit', Paths, False, Id, nil,
      [coNoOperation], '', '', Seen));
    AssertTrue(FRepo.Error, Pos('another kind of change', FRepo.Error) > 0);
    AssertEquals('no commit made', Head, Trim(Git(['rev-parse', 'HEAD'])));
    Seen[0].Kinds := 1 shl Ord(ckDeleted);
    AssertTrue(FRepo.Error, FRepo.Commit('drop', Paths, False, Id, nil, [coNoOperation], '',
      '', Seen));
    AssertEquals('gone from the commit', '',
      Trim(Git(['ls-tree', '--name-only', Id, '--', 'seen.txt'])));
    { An edit staged since is the same kind, and goes in. }
    WriteFile('other.txt', 'other, edited'#10);
    Paths.Clear;
    Paths.Add('other.txt');
    Seen[0].Path := 'other.txt';
    Seen[0].Stamp := FileFingerprint(IncludeTrailingPathDelimiter(FDir) + 'other.txt');
    Seen[0].Kinds := 1 shl Ord(ckModified);
    Git(['add', 'other.txt']);
    AssertTrue(FRepo.Error, FRepo.Commit('staged', Paths, False, Id, nil, [coNoOperation], '',
      '', Seen));
    AssertEquals('other, edited'#10, HeadFile(FDir, 'other.txt'));
    { A merge to conclude takes the whole index, which no file is read
      for: not with files held. }
    Git(['checkout', '-q', '-b', 'side', 'HEAD~1']);
    WriteFile('side.txt', 'side'#10);
    Git(['add', 'side.txt']);
    Git(['commit', '-q', '-m', 'side']);
    Git(['checkout', '-q', '-']);
    Git(['merge', '-q', '--no-ff', '--no-commit', 'side']);
    Head := Trim(Git(['rev-parse', 'HEAD']));
    AssertFalse('the whole index with files held', FRepo.Commit('merge', Paths, False, Id,
      nil, [], '', '', Seen));
    AssertTrue(FRepo.Error, Pos('would take the whole index', FRepo.Error) > 0);
    AssertEquals('no commit made', Head, Trim(Git(['rev-parse', 'HEAD'])));
  finally
    Paths.Free;
  end;
end;

{ A commit held to its renames as they were looked at (ASeen's Source):
  two files of the same bytes, one staged as deleted and the new path
  added, which git pairs; with the other deleted in its place git takes
  that one for the source, and nothing is committed, nor when the file
  was no rename then, or is none now. As it was looked at, it is. }
procedure TGitRepoTest.TestCommitSeenRename;
var
  Paths: TStringList;
  Seen: TGittanSeenFiles;
  Id, Head, Text: string;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  Text := 'the same lines'#10'in both of them'#10'for git to pair'#10;
  WriteFile('one.txt', Text);
  WriteFile('two.txt', Text);
  Git(['add', 'one.txt', 'two.txt']);
  Git(['commit', '-q', '-m', 'twins']);
  AssertTrue(FRepo.Open(FDir));
  Head := Trim(Git(['rev-parse', 'HEAD']));
  Git(['mv', 'one.txt', 'new.txt']);
  Seen := nil;
  SetLength(Seen, 1);
  Seen[0].Path := 'new.txt';
  Seen[0].Stamp := FileFingerprint(IncludeTrailingPathDelimiter(FDir) + 'new.txt');
  Paths := TStringList.Create;
  try
    Paths.Add('new.txt');
    { Looked at as no rename. }
    AssertFalse('a rename not looked at', FRepo.Commit('moved', Paths, False, Id, nil, [],
      '', '', Seen));
    AssertTrue(FRepo.Error, Pos('renamed from one.txt', FRepo.Error) > 0);
    { Looked at as a rename of the other twin. }
    Seen[0].Source := 'two.txt';
    AssertFalse('another source', FRepo.Commit('moved', Paths, False, Id, nil, [], '', '',
      Seen));
    AssertTrue(FRepo.Error, Pos('renamed from one.txt', FRepo.Error) > 0);
    AssertEquals('no commit made', Head, Trim(Git(['rev-parse', 'HEAD'])));
    { As it is. }
    Seen[0].Source := 'one.txt';
    AssertTrue(FRepo.Error, FRepo.Commit('moved', Paths, False, Id, nil, [], '', '', Seen));
    AssertEquals(Text, HeadFile(FDir, 'new.txt'));
    AssertEquals('the old path is not in the commit', '',
      Trim(Git(['ls-tree', '--name-only', Id, '--', 'one.txt'])));
    AssertEquals('nor in the index', '', Trim(Git(['ls-files', 'one.txt'])));
    { A planned commit takes the old path out by its name. }
    Git(['mv', 'new.txt', 'newer.txt']);
    Paths.Clear;
    Paths.Add('newer.txt');
    Seen[0].Path := 'newer.txt';
    Seen[0].Stamp := FileFingerprint(IncludeTrailingPathDelimiter(FDir) + 'newer.txt');
    Seen[0].Source := 'new.txt';
    Seen[0].Kinds := 1 shl Ord(ckRenamed);
    AssertTrue(FRepo.Error, FRepo.Commit('moved on', Paths, False, Id, nil, [coNoOperation],
      '', '', Seen));
    AssertEquals('the old path is not in the planned commit', '',
      Trim(Git(['ls-tree', '--name-only', Id, '--', 'new.txt'])));
    AssertEquals('newer.txt', Trim(Git(['ls-tree', '--name-only', Id, '--', 'newer.txt'])));
    AssertEquals('nothing left staged', '', Trim(Git(['status', '--porcelain'])));
    Seen[0].Kinds := 0;
    { A plain edit looked at as a rename is none now. }
    WriteFile('two.txt', Text + 'more'#10);
    Paths.Clear;
    Paths.Add('two.txt');
    Seen[0].Path := 'two.txt';
    Seen[0].Stamp := '';
    Seen[0].Source := 'gone.txt';
    Head := Trim(Git(['rev-parse', 'HEAD']));
    AssertFalse('no rename any more', FRepo.Commit('edit', Paths, False, Id, nil, [], '', '',
      Seen));
    AssertTrue(FRepo.Error, Pos('no longer has two.txt as renamed from gone.txt',
      FRepo.Error) > 0);
    AssertEquals('no commit made', Head, Trim(Git(['rev-parse', 'HEAD'])));
  finally
    Paths.Free;
  end;
end;

procedure TGitRepoTest.TestCommitBranchSwitched;
{$IFDEF UNIX}
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Id, Text, Branch, Head: string;
  Code: integer;
{$ENDIF}
begin
  {$IFDEF UNIX}
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  Head := Trim(Git(['rev-parse', 'HEAD']));
  Git(['branch', 'topic']);
  WriteFile('.git/outside.sh',
    '#!/bin/sh'#10 +
    '[ -n "$GIT_INDEX_FILE" ] || exit 1'#10 +
    '[ -e .git/outside-done ] && exit 1'#10 +
    'touch .git/outside-done'#10 +
    'unset GIT_INDEX_FILE'#10 +
    'git -c core.fsmonitor= checkout -q topic'#10 +
    'exit 1'#10);
  RunCommandIndir(FDir, 'chmod', ['+x', '.git/outside.sh'], Text, Code, []);
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  AssertTrue(FRepo.Open(FDir));
  Parts := nil;
  SetLength(Parts, 1);
  Parts[0].Path := 'a.txt';
  Parts[0].Text := 'ONE'#10'two'#10'three'#10;
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    { Not the branch agreed to, before anything is made. }
    AssertFalse(FRepo.Commit('part', Paths, False, Id, Parts, [coNoOperation], '', 'topic'));
    AssertTrue(FRepo.Error, Pos('another branch', FRepo.Error) > 0);
    AssertFalse(FRepo.Commit('part', Paths, False, Id, Parts, [coNoOperation], '', #0));
    AssertTrue(FRepo.Error, Pos('another branch', FRepo.Error) > 0);
    { Checked out while the index is made. }
    Git(['config', 'core.fsmonitor', '.git/outside.sh']);
    AssertFalse(FRepo.Commit('part', Paths, False, Id, Parts, [coNoOperation], Head, Branch));
    AssertTrue('the hook ran', FileExists(IncludeTrailingPathDelimiter(FDir) +
      '.git/outside-done'));
    AssertTrue(FRepo.Error, Pos('another branch is checked out', FRepo.Error) > 0);
    AssertEquals('topic', Trim(Git(['-c', 'core.fsmonitor=', 'rev-parse', '--abbrev-ref',
      'HEAD'])));
    AssertEquals('nothing on topic', Head, Trim(Git(['rev-parse', 'topic'])));
    AssertEquals('nothing on the branch', Head, Trim(Git(['rev-parse', Branch])));
    AssertFalse('no index.lock left', FileExists(IncludeTrailingPathDelimiter(FDir) +
      '.git/index.lock'));
    { With no branch agreed to: the one the index was made on. }
    Git(['-c', 'core.fsmonitor=', 'checkout', '-q', Branch]);
    DeleteFile(IncludeTrailingPathDelimiter(FDir) + '.git/outside-done');
    AssertFalse(FRepo.Commit('part', Paths, False, Id, Parts));
    AssertTrue(FRepo.Error, Pos('while the commit was prepared', FRepo.Error) > 0);
    AssertEquals('nothing on topic', Head, Trim(Git(['rev-parse', 'topic'])));
    AssertEquals('nothing on the branch', Head, Trim(Git(['rev-parse', Branch])));
    { On the branch agreed to, and no checkout: made. }
    Git(['config', '--unset', 'core.fsmonitor']);
    Git(['checkout', '-q', Branch]);
    AssertTrue(FRepo.Error, FRepo.Commit('part', Paths, False, Id, Parts, [coNoOperation],
      Head, Branch));
    AssertEquals(Trim(Git(['rev-parse', Branch])), Id);
    AssertEquals(Head, Trim(Git(['rev-parse', 'topic'])));
  finally
    Paths.Free;
  end;
  {$ENDIF}
end;

{ A commit held to a branch or to no operation, of whole files alone
  (no parts, nothing git commit --only could not take): made through
  the index of its own all the same, so the branch is asked about once
  index.lock is held. Another branch at the same commit checked out
  while the index is made (the fsmonitor hook of TestCommitBranchSwitched)
  gets no commit, an untracked file among the paths is not left added,
  and the commit that is made leaves the real index with its files. }
procedure TGitRepoTest.TestCommitPlannedWhole;
{$IFDEF UNIX}
var
  Paths: TStringList;
  Id, Text, Branch, Head, Before: string;
  Code: integer;
{$ENDIF}
begin
  {$IFDEF UNIX}
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  Head := Trim(Git(['rev-parse', 'HEAD']));
  Git(['branch', 'topic']);
  WriteFile('.git/outside.sh',
    '#!/bin/sh'#10 +
    '[ -n "$GIT_INDEX_FILE" ] || exit 1'#10 +
    '[ -e .git/outside-done ] && exit 1'#10 +
    'touch .git/outside-done'#10 +
    'unset GIT_INDEX_FILE'#10 +
    'git -c core.fsmonitor= checkout -q topic'#10 +
    'exit 1'#10);
  RunCommandIndir(FDir, 'chmod', ['+x', '.git/outside.sh'], Text, Code, []);
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  WriteFile('new.txt', 'new'#10);
  Before := Git(['status', '--porcelain', '-z']);
  AssertTrue(FRepo.Open(FDir));
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    Paths.Add('new.txt');
    { Not the branch agreed to, with the option and without. }
    AssertFalse(FRepo.Commit('whole', Paths, False, Id, nil, [coNoOperation], Head, 'topic'));
    AssertTrue(FRepo.Error, Pos('another branch', FRepo.Error) > 0);
    AssertFalse(FRepo.Commit('whole', Paths, False, Id, nil, [], '', 'topic'));
    AssertTrue(FRepo.Error, Pos('another branch', FRepo.Error) > 0);
    AssertEquals('', Id);
    AssertEquals('nothing added', Before, Git(['status', '--porcelain', '-z']));
    { Nor on another commit than the one agreed to. }
    AssertFalse(FRepo.Commit('whole', Paths, False, Id, nil, [], #0));
    AssertTrue(FRepo.Error, Pos('HEAD has moved', FRepo.Error) > 0);
    { Checked out while the index is made. }
    Git(['config', 'core.fsmonitor', '.git/outside.sh']);
    AssertFalse(FRepo.Commit('whole', Paths, False, Id, nil, [coNoOperation], Head, Branch));
    AssertTrue('the hook ran', FileExists(IncludeTrailingPathDelimiter(FDir) +
      '.git/outside-done'));
    AssertTrue(FRepo.Error, Pos('another branch is checked out', FRepo.Error) > 0);
    Git(['config', '--unset', 'core.fsmonitor']);
    AssertEquals('topic', Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD'])));
    AssertEquals('nothing on topic', Head, Trim(Git(['rev-parse', 'topic'])));
    AssertEquals('nothing on the branch', Head, Trim(Git(['rev-parse', Branch])));
    AssertEquals('nothing added', Before, Git(['status', '--porcelain', '-z']));
    AssertFalse('no index.lock left', FileExists(IncludeTrailingPathDelimiter(FDir) +
      '.git/index.lock'));
    { On the branch agreed to, and no checkout: made, both files. }
    Git(['checkout', '-q', Branch]);
    AssertTrue(FRepo.Error, FRepo.Commit('whole', Paths, False, Id, nil, [coNoOperation],
      Head, Branch));
    AssertEquals(Trim(Git(['rev-parse', Branch])), Id);
    AssertEquals(Head, Trim(Git(['rev-parse', Id + '^'])));
    AssertEquals(Head, Trim(Git(['rev-parse', 'topic'])));
    AssertEquals('', FRepo.CommitNote);
    AssertEquals('a.txt'#10'new.txt'#10, Git(['show', '--format=', '--name-only', Id]));
    AssertEquals('the index has them as committed', '', Git(['status', '--porcelain', '-z']));
  finally
    Paths.Free;
  end;
  {$ENDIF}
end;

{ The branch renamed after the last look at it, index.lock held (by
  the pre-commit hook; a rename takes no index lock): git writes the
  commit to the branch under its new name. Said as not made as agreed
  to, with that name and the id of the commit written, and the real
  index left as it was. }
procedure TGitRepoTest.TestCommitBranchRenamed;
{$IFDEF UNIX}
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Id, Text, Branch, Head: string;
  Code: integer;
{$ENDIF}
begin
  {$IFDEF UNIX}
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  Head := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('.git/hooks/pre-commit',
    '#!/bin/sh'#10 +
    '[ -e .git/index.lock ] || exit 1'#10 +
    'git branch -m renamed'#10);
  RunCommandIndir(FDir, 'chmod', ['+x', '.git/hooks/pre-commit'], Text, Code, []);
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  AssertTrue(FRepo.Open(FDir));
  Parts := nil;
  SetLength(Parts, 1);
  Parts[0].Path := 'a.txt';
  Parts[0].Text := 'ONE'#10'two'#10'three'#10;
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    AssertFalse(FRepo.Commit('part', Paths, False, Id, Parts, [coNoOperation], Head, Branch));
    AssertEquals('the commit written', Trim(Git(['rev-parse', 'refs/heads/renamed'])), Id);
    AssertEquals('on the commit agreed to', Head, Trim(Git(['rev-parse', Id + '^'])));
    AssertEquals('ONE'#10'two'#10'three'#10, Git(['show', Id + ':a.txt']));
    AssertTrue(FRepo.Error, Pos('made on the branch renamed, not on the branch ' + Branch,
      FRepo.Error) > 0);
    AssertTrue(FRepo.Error, Pos('The index was left as it was', FRepo.Error) > 0);
    AssertTrue(FRepo.Error, Pos('could not be checked', FRepo.Error) = 0);
    AssertEquals('the index as it was', 'one'#10'two'#10'three'#10, Git(['show', ':a.txt']));
    AssertFalse('no index.lock left', FileExists(IncludeTrailingPathDelimiter(FDir) +
      '.git/index.lock'));
  finally
    Paths.Free;
  end;
  {$ENDIF}
end;

{ A commit that holds no index.lock while git makes it (no
  coNoOperation), and another branch at the same commit checked out
  just before git writes (by the pre-commit hook): the commit goes to
  that branch. The id given is that commit's, not the old tip of the
  branch the index was made on, and the error names both branches. }
procedure TGitRepoTest.TestCommitWrittenElsewhere;
{$IFDEF UNIX}
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Id, Text, Branch, Head: string;
  Code: integer;
{$ENDIF}
begin
  {$IFDEF UNIX}
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  Head := Trim(Git(['rev-parse', 'HEAD']));
  Git(['branch', 'topic']);
  WriteFile('.git/hooks/pre-commit',
    '#!/bin/sh'#10 +
    'unset GIT_INDEX_FILE'#10 +
    'git checkout -q topic'#10);
  RunCommandIndir(FDir, 'chmod', ['+x', '.git/hooks/pre-commit'], Text, Code, []);
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  AssertTrue(FRepo.Open(FDir));
  Parts := nil;
  SetLength(Parts, 1);
  Parts[0].Path := 'a.txt';
  Parts[0].Text := 'ONE'#10'two'#10'three'#10;
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    AssertFalse(FRepo.Commit('part', Paths, False, Id, Parts));
    AssertEquals('the branch it was meant for stays', Head, Trim(Git(['rev-parse', Branch])));
    AssertEquals('the commit written', Trim(Git(['rev-parse', 'topic'])), Id);
    AssertTrue('a new commit', Id <> Head);
    AssertEquals(Head, Trim(Git(['rev-parse', Id + '^'])));
    AssertTrue(FRepo.Error, Pos('made on the branch topic, not on the branch ' + Branch,
      FRepo.Error) > 0);
    AssertEquals('the index as it was', 'one'#10'two'#10'three'#10, Git(['show', ':a.txt']));
    AssertFalse('no index.lock left', FileExists(IncludeTrailingPathDelimiter(FDir) +
      '.git/index.lock'));
  finally
    Paths.Free;
  end;
  {$ENDIF}
end;

{ The commit written to another branch (the pre-commit hook points HEAD
  at topic, which takes no index lock) while the branch it was meant
  for gets another commit with the same tree on the same parent (from
  the post-commit hook): that one is not taken for the commit made.
  The id given is the one git said it wrote, the commit on topic, and
  the error names both branches. }
procedure TGitRepoTest.TestCommitWrittenById;
{$IFDEF UNIX}
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Id, Text, Branch, Head, Other: string;
  Code: integer;
{$ENDIF}
begin
  {$IFDEF UNIX}
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  Head := Trim(Git(['rev-parse', 'HEAD']));
  Git(['branch', 'topic']);
  WriteFile('.git/hooks/pre-commit',
    '#!/bin/sh'#10 +
    'git symbolic-ref HEAD refs/heads/topic'#10);
  WriteFile('.git/hooks/post-commit',
    '#!/bin/sh'#10 +
    'git update-ref refs/heads/' + Branch + ' $(git commit-tree -p ' + Head +
    ' -m other "HEAD^{tree}")'#10);
  RunCommandIndir(FDir, 'chmod', ['+x', '.git/hooks/pre-commit', '.git/hooks/post-commit'],
    Text, Code, []);
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  AssertTrue(FRepo.Open(FDir));
  Parts := nil;
  SetLength(Parts, 1);
  Parts[0].Path := 'a.txt';
  Parts[0].Text := 'ONE'#10'two'#10'three'#10;
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    AssertFalse(FRepo.Commit('part [x 0123abc] said', Paths, False, Id, Parts,
      [coNoOperation], Head, Branch));
    Other := Trim(Git(['rev-parse', Branch]));
    AssertEquals('other', Trim(Git(['log', '-1', '--format=%s', Other])));
    AssertEquals('the same tree', Trim(Git(['rev-parse', 'topic^{tree}'])),
      Trim(Git(['rev-parse', Other + '^{tree}'])));
    AssertTrue('not the branch''s other commit', Id <> Other);
    AssertEquals('the commit written', Trim(Git(['rev-parse', 'topic'])), Id);
    AssertEquals('part [x 0123abc] said', Trim(Git(['log', '-1', '--format=%s', Id])));
    AssertTrue(FRepo.Error, Pos('made on the branch topic, not on the branch ' + Branch,
      FRepo.Error) > 0);
    AssertTrue(FRepo.Error, Pos('The index was left as it was', FRepo.Error) > 0);
    AssertFalse('no index.lock left', FileExists(IncludeTrailingPathDelimiter(FDir) +
      '.git/index.lock'));
  finally
    Paths.Free;
  end;
  {$ENDIF}
end;

{ A commit through the temporary index given the commit HEAD was
  agreed to be at (AHead) reads its tree there and is made on it: with
  HEAD at another commit, or at a commit where an unborn branch was
  agreed to (#0), nothing is committed. }
procedure TGitRepoTest.TestCommitAgreedHead;
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Id, First, Second: string;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  First := Trim(Git(['rev-parse', 'HEAD']));
  Git(['commit', '-q', '--allow-empty', '-m', 'outside']);
  Second := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  AssertTrue(FRepo.Open(FDir));
  Parts := nil;
  SetLength(Parts, 1);
  Parts[0].Path := 'a.txt';
  Parts[0].Text := 'ONE'#10'two'#10'three'#10;
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    AssertFalse('HEAD moved since', FRepo.Commit('part', Paths, False, Id, Parts, [],
      First));
    AssertTrue(FRepo.Error, Pos('HEAD has moved', FRepo.Error) > 0);
    AssertEquals('', Id);
    AssertFalse('unborn agreed to', FRepo.Commit('part', Paths, False, Id, Parts, [], #0));
    AssertTrue(FRepo.Error, Pos('HEAD has moved', FRepo.Error) > 0);
    AssertEquals('nothing committed', Second, Trim(Git(['rev-parse', 'HEAD'])));
    AssertTrue(FRepo.Error, FRepo.Commit('part', Paths, False, Id, Parts, [], Second));
    AssertEquals(Second, Trim(Git(['rev-parse', Id + '^'])));
  finally
    Paths.Free;
  end;
end;

{ ChangedPaths gives the old path of a staged rename beside its new
  one when asked. }
procedure TGitRepoTest.TestChangedPathsSources;
var
  List, Sources: TStringList;
begin
  MakeHistory;
  Git(['mv', 'a.txt', 'b.txt']);
  AssertTrue(FRepo.Open(FDir));
  List := TStringList.Create;
  Sources := TStringList.Create;
  try
    AssertTrue(FRepo.Error, FRepo.ChangedPaths(List, Sources));
    AssertTrue(List.IndexOf('b.txt') >= 0);
    AssertEquals(1, Sources.Count);
    AssertEquals('b.txt'#0'a.txt', Sources[0]);
  finally
    Sources.Free;
    List.Free;
  end;
end;

{ A commit made whose branch cannot be read after it (a post-commit
  hook deletes it): said as made but not checked, with the index left
  as it was, which the error says too. }
procedure TGitRepoTest.TestCommitUnchecked;
{$IFDEF UNIX}
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Id, Text: string;
  Code: integer;
{$ENDIF}
begin
  {$IFDEF UNIX}
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  WriteFile('.git/hooks/post-commit',
    '#!/bin/sh'#10'git update-ref -d "$(git symbolic-ref HEAD)"'#10);
  RunCommandIndir(FDir, 'chmod', ['+x', '.git/hooks/post-commit'], Text, Code, []);
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  AssertTrue(FRepo.Open(FDir));
  Parts := nil;
  SetLength(Parts, 1);
  Parts[0].Path := 'a.txt';
  Parts[0].Text := 'ONE'#10'two'#10'three'#10;
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    AssertFalse(FRepo.Commit('part', Paths, False, Id, Parts));
    AssertEquals('?', Id);
    AssertTrue(FRepo.Error, Pos('could not be checked', FRepo.Error) > 0);
    AssertTrue(FRepo.Error, Pos('The index was left as it was', FRepo.Error) > 0);
  finally
    Paths.Free;
  end;
  {$ENDIF}
end;

procedure TGitRepoTest.TestCommitParts;
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Parent, Id, Text, Hook: string;
  Code: integer;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Parent := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  {$ifdef UNIX}
  RunCommandIndir(FDir, 'chmod', ['+x', 'a.txt'], Text, Code, []);
  {$endif}
  WriteFile('staged.txt', 'staged'#10);
  Git(['add', 'staged.txt']);
  WriteFile('new.txt', 'new'#10);
  Parts := nil;
  SetLength(Parts, 1);
  Parts[0].Path := 'a.txt';
  Parts[0].Text := 'ONE'#10'two'#10'three'#10;
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    Paths.Add('new.txt');
    AssertTrue(FRepo.Error, FRepo.Commit('part', Paths, False, Id, Parts));
    AssertEquals(Trim(Git(['rev-parse', 'HEAD'])), Id);
    AssertEquals(Parent, Trim(Git(['rev-parse', 'HEAD~1'])));
    AssertEquals('ONE'#10'two'#10'three'#10, HeadFile(FDir, 'a.txt'));
    AssertEquals('new'#10, HeadFile(FDir, 'new.txt'));
    AssertEquals('old'#10, HeadFile(FDir, 'staged.txt'));
    {$ifdef UNIX}
    AssertEquals('the mode of the work tree', '100755', Copy(Git(['ls-tree', 'HEAD', 'a.txt']), 1, 6));
    {$endif}
    AssertEquals(' M a.txt'#0'M  staged.txt'#0, Git(['status', '--porcelain', '-z']));

    WriteFile('.git/hooks/pre-commit',
      '#!/bin/sh'#10'echo "hook says no" >&2'#10'exit 1'#10);
    Hook := IncludeTrailingPathDelimiter(FDir) + SetDirSeparators('.git/hooks/pre-commit');
    {$ifdef UNIX}
    RunCommandIndir(FDir, 'chmod', ['+x', Hook], Text, Code, []);
    {$endif}
    Paths.Clear;
    Paths.Add('a.txt');
    Parts[0].Text := 'ONE'#10'two'#10'THREE'#10;
    AssertFalse(FRepo.Commit('blocked', Paths, False, Id, Parts));
    AssertTrue(FRepo.Error, Pos('hook says no', FRepo.Error) > 0);
    AssertEquals(' M a.txt'#0'M  staged.txt'#0, Git(['status', '--porcelain', '-z']));

    { Through the temporary index too: past the hook, signed off. }
    AssertTrue(FRepo.Error, FRepo.Commit('amended', Paths, True, Id, Parts,
      [coNoVerify, coSignOff]));
    AssertEquals(Parent, Trim(Git(['rev-parse', 'HEAD~1'])));
    AssertEquals('ONE'#10'two'#10'THREE'#10, HeadFile(FDir, 'a.txt'));
    AssertEquals('the amended commit keeps its files', 'new'#10, HeadFile(FDir, 'new.txt'));
    AssertTrue(FRepo.HeadMessage(Text));
    AssertEquals(Text, 1, Pos('amended'#10#10'Signed-off-by: ', Text));
    AssertEquals('M  staged.txt'#0, Git(['status', '--porcelain', '-z']));
    AssertEquals('', FRepo.CommitNote);

    { Committed, but another git holds the index: said. }
    WriteFile('a.txt', 'ONE'#10'two'#10'four'#10);
    Parts[0].Text := 'ONE'#10'two'#10'four'#10;
    WriteFile('.git/index.lock', '');
    AssertTrue(FRepo.Error, FRepo.Commit('locked', Paths, False, Id, Parts, [coNoVerify]));
    AssertTrue(FRepo.CommitNote, Pos('index.lock', FRepo.CommitNote) > 0);
    DeleteFile(IncludeTrailingPathDelimiter(FDir) + SetDirSeparators('.git/index.lock'));
  finally
    Paths.Free;
  end;
end;

{ A merge cannot commit some files only: while a conflict is left it
  is refused, once it is resolved the chosen files are added and the
  whole index committed, with both parents. }
procedure TGitRepoTest.TestCommitMerge;
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Branch, Output, Id, Head, Staged: string;
  Code: integer;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  Git(['checkout', '-q', '-b', 'topic']);
  WriteFile('a.txt', 'topic'#10);
  Commit('topic');
  Git(['checkout', '-q', Branch]);
  WriteFile('a.txt', 'main'#10);
  Commit('main');
  RunCommandIndir(FDir, 'git', ['merge', 'topic'], Output, Code, [poStderrToOutPut]);
  AssertTrue('merge stops', Code <> 0);
  WriteFile('a.txt', 'both'#10);
  WriteFile('extra.txt', 'extra'#10);
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    Paths.Add('extra.txt');
    { A commit laid out as its files alone is not made of a merge. }
    AssertFalse(FRepo.Commit('planned', Paths, False, Id, nil, [coNoOperation]));
    AssertTrue(FRepo.Error, Pos('merging', FRepo.Error) > 0);
    AssertEquals('merging', FRepo.Operation);
    AssertFalse(FRepo.Commit('merged', Paths, False, Id));
    AssertTrue(FRepo.Error, Pos('a.txt', FRepo.Error) > 0);
    Git(['add', 'a.txt']);
    { Resolved too, it is not made: the merge is still going on. }
    Head := Trim(Git(['rev-parse', 'HEAD']));
    Staged := Git(['status', '--porcelain', '-z']);
    AssertFalse(FRepo.Commit('planned', Paths, False, Id, nil, [coNoOperation]));
    AssertTrue(FRepo.Error, Pos('merging', FRepo.Error) > 0);
    AssertEquals('HEAD stays', Head, Trim(Git(['rev-parse', 'HEAD'])));
    AssertEquals('the index stays', Staged, Git(['status', '--porcelain', '-z']));
    AssertEquals('merging', FRepo.Operation);
    { A part goes into the index the merge commits. }
    WriteFile('extra.txt', 'extra'#10'left out'#10);
    SetLength(Parts, 1);
    Parts[0].Path := 'extra.txt';
    Parts[0].Text := 'extra'#10;
    AssertTrue(FRepo.Error, FRepo.Commit('merged', Paths, False, Id, Parts));
  finally
    Paths.Free;
  end;
  AssertEquals('', FRepo.Operation);
  AssertEquals(Trim(Git(['rev-parse', 'topic'])), Trim(Git(['rev-parse', 'HEAD^2'])));
  AssertEquals('both'#10, HeadFile(FDir, 'a.txt'));
  AssertEquals('extra'#10, HeadFile(FDir, 'extra.txt'));
  AssertEquals(' M extra.txt'#0, Git(['status', '--porcelain', '-z']));
end;

{ A planned commit of a rename whose source is on disk again is not
  made: the source's path would commit that file back beside the new
  one. }
procedure TGitRepoTest.TestCommitRenameBack;
var
  Paths: TStringList;
  Head, Id: string;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Git(['mv', 'a.txt', 'b.txt']);
  WriteFile('a.txt', 'back'#10);
  Head := Trim(Git(['rev-parse', 'HEAD']));
  Paths := TStringList.Create;
  try
    Paths.Add('b.txt');
    AssertFalse(FRepo.Commit('renamed', Paths, False, Id, nil, [coNoOperation]));
    AssertTrue(FRepo.Error, Pos('on disk again', FRepo.Error) > 0);
    AssertTrue(FRepo.Error, Pos('a.txt', FRepo.Error) > 0);
    AssertEquals('HEAD stays', Head, Trim(Git(['rev-parse', 'HEAD'])));
    { Without it gone, the rename is made. }
    DeleteFile(IncludeTrailingPathDelimiter(FDir) + 'a.txt');
    AssertTrue(FRepo.Error, FRepo.Commit('renamed', Paths, False, Id, nil, [coNoOperation]));
    AssertTrue(Head <> Trim(Git(['rev-parse', 'HEAD'])));
    AssertEquals('one'#10'two'#10'three'#10, HeadFile(FDir, 'b.txt'));
  finally
    Paths.Free;
  end;
end;

{ An empty folder at a rename's old path is no file back: the planned
  commit takes the rename, with a part of another file too; a folder
  with a file in it is refused, as that file would go in. }
procedure TGitRepoTest.TestCommitRenameEmptyFolder;
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Head, Id: string;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Git(['mv', 'a.txt', 'b.txt']);
  AssertTrue(ForceDirectories(IncludeTrailingPathDelimiter(FDir) + 'a.txt'));
  WriteFile('a.txt' + PathDelim + 'f', 'f'#10);
  WriteFile('staged.txt', 'new'#10'more'#10);
  Head := Trim(Git(['rev-parse', 'HEAD']));
  Paths := TStringList.Create;
  try
    Paths.Add('b.txt');
    Paths.Add('staged.txt');
    Parts := nil;
    SetLength(Parts, 1);
    Parts[0].Path := 'staged.txt';
    Parts[0].Text := 'new'#10;
    AssertFalse('a file in the folder',
      FRepo.Commit('renamed', Paths, False, Id, Parts, [coNoOperation]));
    AssertTrue(FRepo.Error, Pos('on disk again', FRepo.Error) > 0);
    AssertEquals('HEAD stays', Head, Trim(Git(['rev-parse', 'HEAD'])));
    DeleteFile(IncludeTrailingPathDelimiter(FDir) + 'a.txt' + PathDelim + 'f');
    AssertTrue(FRepo.Error, FRepo.Commit('renamed', Paths, False, Id, Parts, [coNoOperation]));
    AssertEquals('', HeadFile(FDir, 'a.txt'));
    AssertEquals('one'#10'two'#10'three'#10, HeadFile(FDir, 'b.txt'));
    AssertEquals('new'#10, HeadFile(FDir, 'staged.txt'));
    AssertEquals('old path out of the index', '', Trim(Git(['ls-files', '--', 'a.txt'])));
    { Without a part, too. }
    Git(['mv', 'b.txt', 'c.txt']);
    AssertTrue(ForceDirectories(IncludeTrailingPathDelimiter(FDir) + 'b.txt'));
    Paths.Clear;
    Paths.Add('c.txt');
    AssertTrue(FRepo.Error, FRepo.Commit('again', Paths, False, Id, nil, [coNoOperation]));
    AssertEquals('', HeadFile(FDir, 'b.txt'));
    AssertEquals('one'#10'two'#10'three'#10, HeadFile(FDir, 'c.txt'));
  finally
    Paths.Free;
  end;
end;

{ A source on disk again as a hard link to the new file is the same
  inode, but a name of its own: on disk again, as a copy would be. }
procedure TGitRepoTest.TestCommitRenameBackLink;
{$IFDEF UNIX}
var
  Paths: TStringList;
  Head, Id: string;
{$ENDIF}
begin
  {$IFDEF UNIX}
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Git(['mv', 'a.txt', 'b.txt']);
  // Haiku's BFS has no hard links.
  if FpLink(IncludeTrailingPathDelimiter(FDir) + 'b.txt',
    IncludeTrailingPathDelimiter(FDir) + 'a.txt') <> 0 then
  begin
    Ignore('the file system has no hard links');
    Exit;
  end;
  Head := Trim(Git(['rev-parse', 'HEAD']));
  Paths := TStringList.Create;
  try
    Paths.Add('b.txt');
    AssertFalse(FRepo.Commit('renamed', Paths, False, Id, nil, [coNoOperation]));
    AssertTrue(FRepo.Error, Pos('on disk again', FRepo.Error) > 0);
    AssertTrue(FRepo.Error, Pos('a.txt', FRepo.Error) > 0);
    AssertEquals('HEAD stays', Head, Trim(Git(['rev-parse', 'HEAD'])));
  finally
    Paths.Free;
  end;
  {$ENDIF}
  {$IFNDEF UNIX}
  Ignore('hard links made on Unix alone');
  {$ENDIF}
end;

{ A rename in case alone on a volume that ignores case finds the new
  file under the old name too: the same file, no source back. }
procedure TGitRepoTest.TestCommitRenameCase;
var
  Paths: TStringList;
  Head, Id, Tree: string;
begin
  MakeHistory;
  WriteFile('x.txt', 'x');
  if not FileExists(IncludeTrailingPathDelimiter(FDir) + 'X.TXT') then
    Exit;
  DeleteFile(IncludeTrailingPathDelimiter(FDir) + 'x.txt');
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Git(['mv', 'a.txt', 'A.txt']);
  Head := Trim(Git(['rev-parse', 'HEAD']));
  Paths := TStringList.Create;
  try
    Paths.Add('A.txt');
    AssertTrue(FRepo.Error, FRepo.Commit('renamed', Paths, False, Id, nil, [coNoOperation]));
    AssertTrue(Head <> Trim(Git(['rev-parse', 'HEAD'])));
    Tree := Git(['ls-tree', '-z', '--name-only', 'HEAD']);
    AssertTrue(Tree, Pos('A.txt'#0, Tree) > 0);
    AssertFalse(Tree, Pos('a.txt'#0, Tree) > 0);
    AssertEquals('nothing left over', '', Git(['status', '--porcelain', '-z']));
    { A script keeps its executable bit through the commit's own index,
      where git add would give it 100644 with core.filemode false. }
    WriteFile('Tool.sh', '#!/bin/sh'#10);
    Git(['add', 'Tool.sh']);
    Git(['update-index', '--chmod=+x', 'Tool.sh']);
    Git(['commit', '-q', '-m', 'script']);
    Git(['config', 'core.filemode', 'false']);
    Git(['mv', 'Tool.sh', 'tool.sh']);
    Paths.Clear;
    Paths.Add('tool.sh');
    AssertTrue(FRepo.Error, FRepo.Commit('renamed script', Paths, False, Id, nil,
      [coNoOperation]));
    AssertEquals('the mode it had', '100755', Copy(Git(['ls-tree', 'HEAD', 'tool.sh']), 1, 6));
    {$IFDEF UNIX}
    { A hard link elsewhere gives the file two links: the old spelling
      is still no name of its own. }
    if FpLink(IncludeTrailingPathDelimiter(FDir) + 'tool.sh',
      IncludeTrailingPathDelimiter(FDir) + 'backup.sh') = 0 then
    begin
      Git(['mv', 'tool.sh', 'TOOL.sh']);
      Paths.Clear;
      Paths.Add('TOOL.sh');
      AssertTrue(FRepo.Error, FRepo.Commit('renamed linked script', Paths, False, Id, nil,
        [coNoOperation]));
      Tree := Git(['ls-tree', '-z', '--name-only', 'HEAD']);
      AssertTrue(Tree, Pos('TOOL.sh'#0, Tree) > 0);
      AssertFalse(Tree, Pos('tool.sh'#0, Tree) > 0);
    end;
    {$ENDIF}
  finally
    Paths.Free;
  end;
end;

{ Gittan's PATH comes first and no folder twice; git is found on it,
  and the hooks git runs get it as their PATH. }
procedure TGitRepoTest.TestToolSearchPath;
var
  Dirs: TStringList;
  Paths: TStringList;
  Own, Id, Text, Err: string;
  Code: integer;
begin
  Own := EnvironmentVariable('PATH');
  AssertTrue(ToolSearchPath, Pos(Own, ToolSearchPath) = 1);
  Dirs := TStringList.Create;
  try
    Dirs.Sorted := True;
    Dirs.Duplicates := dupError;
    for Text in Copy(ToolSearchPath, Length(Own) + 1, MaxInt).Split([PathSeparator]) do
      if Text <> '' then
      begin
        AssertTrue('not in PATH already: ' + Text,
          Pos(PathSeparator + Text + PathSeparator, PathSeparator + Own + PathSeparator) = 0);
        Dirs.Add(Text);
      end;
  finally
    Dirs.Free;
  end;
  AssertTrue(FindTool('git') <> '');
  AssertEquals('', FindTool('no-such-tool-gittan'));
  AssertEquals('git runs by the git found', FindTool('git'), GitExe);
  SetGitExe('/no/such/git');
  AssertEquals('/no/such/git', GitExe);
  SetGitExe('');
  AssertEquals('back to the git found', FindTool('git'), GitExe);
  { Apple's /usr/bin/git stands in for the developer folder's: that one
    is started, with what xcrun gives a tool (SDKROOT) for git's hooks
    and aliases. }
  {$ifdef darwin}
  if (GitExe = '/usr/bin/git') and (GitRunExe <> GitExe) then
  begin
    AssertTrue('the git behind /usr/bin/git: ' + GitRunExe, FileExists(GitRunExe));
    AssertTrue(RunGitIn(FDir, ['-c', 'alias.sdk=!echo "sdk=$SDKROOT"', 'sdk'], Text, Err));
    AssertTrue('SDKROOT as xcrun gives it: ' + Text, Length(Trim(Text)) > Length('sdk='));
    { The same path set again asks xcrun again and keeps what it finds. }
    Text := GitRunExe;
    SetGitExe('');
    AssertEquals('found again', Text, GitRunExe);
  end
  else
    AssertEquals('git is started as named', GitExe, GitRunExe);
  {$else}
  AssertEquals('git is started as named', GitExe, GitRunExe);
  {$endif}
  {$ifdef UNIX}
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  WriteFile('.git/hooks/pre-commit', '#!/bin/sh'#10'printf %s "$PATH" > ../hook-path'#10);
  RunCommandIndir(FDir, 'chmod', ['+x', '.git/hooks/pre-commit'], Text, Code, []);
  WriteFile('a.txt', 'hooked'#10);
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    AssertTrue(FRepo.Error, FRepo.Commit('hooked', Paths, False, Id));
  finally
    Paths.Free;
  end;
  Dirs := TStringList.Create;
  try
    Dirs.LoadFromFile(ExtractFileDir(ExcludeTrailingPathDelimiter(FDir)) + '/hook-path');
    { git puts its own exec path first. }
    AssertTrue(Dirs.Text, Pos(ToolSearchPath, Dirs.Text) > 0);
  finally
    Dirs.Free;
    DeleteFile(ExtractFileDir(ExcludeTrailingPathDelimiter(FDir)) + '/hook-path');
  end;
  {$endif}
end;

{ A second clone of ARemote in AOther commits AFile and pushes, so the
  remote moves on without the test's repository. }
procedure PushFromOther(const ARemote, AOther, AFile: string);
var
  Output: string;
  Code: integer;
  Lines: TStringList;
begin
  if not DirectoryExists(AOther) then
    RunCommandIndir(ExtractFileDir(AOther), 'git', ['clone', '-q', ARemote, AOther],
      Output, Code, [poStderrToOutPut]);
  RunCommandIndir(AOther, 'git', ['pull', '-q', '--ff-only'], Output, Code,
    [poStderrToOutPut]);
  Lines := TStringList.Create;
  try
    Lines.Text := AFile;
    Lines.SaveToFile(IncludeTrailingPathDelimiter(AOther) + AFile);
  finally
    Lines.Free;
  end;
  RunCommandIndir(AOther, 'git', ['add', '-A'], Output, Code, [poStderrToOutPut]);
  RunCommandIndir(AOther, 'git', ['-c', 'user.name=Other', '-c',
    'user.email=other@example.invalid', 'commit', '-q', '-m', AFile], Output, Code,
    [poStderrToOutPut]);
  if Code <> 0 then
    raise Exception.Create('other commit failed: ' + Output);
  RunCommandIndir(AOther, 'git', ['push', '-q'], Output, Code, [poStderrToOutPut]);
  if Code <> 0 then
    raise Exception.Create('other push failed: ' + Output);
end;

{ A push without an upstream makes one; a fetch sees what another clone
  pushed, a pull fast-forwards to it; a push behind the remote is
  rejected. }
{ nvm's default alias is followed through the alias files to a version
  folder, a bare number means the newest version that starts with it,
  and no alias or one naming a version not installed gives the newest
  installed; fnm's default alias is its own folder. }
{ The node folders are named with PathDelim, a backslash on Windows, so
  the expected ones are too. Windows allows no * in a file name, so there
  the default alias names lts/iron itself rather than going through lts/*. }
procedure TGitRepoTest.TestNodeManagerBins;
var
  Nvm, Fnm, Versions: string;
begin
  Nvm := FDir + '-nvm';
  Fnm := FDir + '-fnm';
  Versions := Nvm + '/versions/node/';
  try
    AssertEquals('', NvmNodeBin(Nvm));
    ForceDirectories(Versions + 'v18.20.8/bin');
    ForceDirectories(Versions + 'v20.20.2/bin');
    ForceDirectories(Versions + 'v20.9.0/bin');
    ForceDirectories(Versions + 'v24.21.0/bin');
    ForceDirectories(Versions + 'v9.11.2/bin');
    AssertEquals('newest without alias', SetDirSeparators(Versions + 'v24.21.0/bin'), NvmNodeBin(Nvm));
    ForceDirectories(Nvm + '/alias/lts');
    {$ifdef windows}
    WriteFile('../' + ExtractFileName(Nvm) + '/alias/default', 'lts/iron'#10);
    {$else}
    WriteFile('../' + ExtractFileName(Nvm) + '/alias/default', 'lts/*'#10);
    WriteFile('../' + ExtractFileName(Nvm) + '/alias/lts/*', 'lts/iron'#10);
    {$endif}
    WriteFile('../' + ExtractFileName(Nvm) + '/alias/lts/iron', 'v20.20.2'#10);
    AssertEquals('through the aliases', SetDirSeparators(Versions + 'v20.20.2/bin'), NvmNodeBin(Nvm));
    WriteFile('../' + ExtractFileName(Nvm) + '/alias/default', '20'#10);
    AssertEquals('newest 20', SetDirSeparators(Versions + 'v20.20.2/bin'), NvmNodeBin(Nvm));
    WriteFile('../' + ExtractFileName(Nvm) + '/alias/default', '20.9'#10);
    AssertEquals('newest 20.9', SetDirSeparators(Versions + 'v20.9.0/bin'), NvmNodeBin(Nvm));
    WriteFile('../' + ExtractFileName(Nvm) + '/alias/default', 'v16.20.2'#10);
    AssertEquals('not installed', SetDirSeparators(Versions + 'v24.21.0/bin'), NvmNodeBin(Nvm));
    WriteFile('../' + ExtractFileName(Nvm) + '/alias/default', 'loop'#10);
    WriteFile('../' + ExtractFileName(Nvm) + '/alias/loop', 'loop'#10);
    AssertEquals('alias loop', SetDirSeparators(Versions + 'v24.21.0/bin'), NvmNodeBin(Nvm));

    AssertEquals('', FnmNodeBin(Fnm));
    ForceDirectories(Fnm + '/node-versions/v22.0.0/installation/bin');
    ForceDirectories(Fnm + '/node-versions/v23.1.0/installation/bin');
    AssertEquals(SetDirSeparators(Fnm + '/node-versions/v23.1.0/installation/bin'), FnmNodeBin(Fnm));
    ForceDirectories(Fnm + '/aliases/default/bin');
    AssertEquals(SetDirSeparators(Fnm + '/aliases/default/bin'), FnmNodeBin(Fnm));
  finally
    RemoveTree(Nvm);
    RemoveTree(Fnm);
  end;
end;

procedure TGitRepoTest.Collect(const AText: string);
begin
  FCollected := FCollected + AText;
end;

procedure TGitRepoTest.TestPushFetchPull;
var
  Remote, Other, Output: string;
  Code, Ahead, Behind: integer;
  Rejected, Diverged: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  AssertFalse('no remote', FRepo.Push(Rejected));
  AssertFalse(Rejected);
  Remote := FDir + '-remote';
  Other := FDir + '-other';
  RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], Output, Code,
    [poStderrToOutPut]);
  try
    Git(['remote', 'add', 'origin', Remote]);
    AssertTrue(FRepo.Error, FRepo.Push(Rejected));
    AssertEquals('what was pushed', FRepo.Branch, FRepo.PushedBranch);
    AssertTrue('upstream set', FRepo.AheadBehind(Ahead, Behind));
    AssertEquals(0, Ahead);
    WriteFile('a.txt', 'pushed'#10);
    Commit('to push');
    AssertTrue(FRepo.AheadBehind(Ahead, Behind));
    AssertEquals(1, Ahead);
    AssertTrue(FRepo.Error, FRepo.Push(Rejected));
    AssertTrue(FRepo.AheadBehind(Ahead, Behind));
    AssertEquals(0, Ahead);

    PushFromOther(Remote, Other, 'other.txt');
    AssertTrue(FRepo.AheadBehind(Ahead, Behind));
    AssertEquals('not fetched yet', 0, Behind);
    AssertTrue(FRepo.Error, FRepo.Fetch);
    AssertTrue(FRepo.AheadBehind(Ahead, Behind));
    AssertEquals(1, Behind);
    AssertTrue(FRepo.Error, FRepo.Pull(pmAuto, Diverged));
    AssertTrue(FRepo.AheadBehind(Ahead, Behind));
    AssertEquals(0, Behind);
    AssertTrue(FileExists(IncludeTrailingPathDelimiter(FDir) + 'other.txt'));

    PushFromOther(Remote, Other, 'more.txt');
    WriteFile('a.txt', 'mine'#10);
    Commit('mine');
    AssertFalse(FRepo.Push(Rejected));
    AssertTrue(FRepo.Error, Rejected);
  finally
    RemoveTree(Remote);
    RemoveTree(Other);
  end;
end;

{ FileChanges marks a side's last line without a newline, so Discard
  of a block at the end gives the file back as HEAD has it: git sees no
  change left. }
procedure TGitRepoTest.TestDiscardFinalNewline;

  procedure Check(const AHead, AWork, AName: string);
  var
    Lines: TStringList;
    Err: string;
    i: integer;
  begin
    WriteFile('a.txt', AHead);
    Commit(AName);
    WriteFile('a.txt', AWork);
    Lines := TStringList.Create;
    try
      AssertTrue(FRepo.Error, FRepo.FileChanges('a.txt', Lines));
      i := 0;
      while (i < Lines.Count) and (Lines[i][1] = ' ') do
        Inc(i);
      AssertTrue(AName + ': a block', i < Lines.Count);
      AssertTrue(AName + ': ' + Err, DiscardBlock(DiffBlock(Lines, i,
        IncludeTrailingPathDelimiter(FDir) + 'a.txt'), Err));
    finally
      Lines.Free;
    end;
    AssertEquals(AName, '', Git(['status', '--porcelain', '--', 'a.txt']));
  end;

begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Check('a'#10'b'#10, 'a'#10'b'#10'c', 'a line added without a newline');
  Check('a'#10'b', 'a'#10'b'#10'c'#10, 'lines added after one without');
  Check('a'#10'b'#10, 'a'#10'b', 'the newline taken away');
  Check('a'#10'b', 'a'#10'b'#10, 'a newline added');
end;

{ A branch made from origin/main tracks main but is pushed under its own
  name, as git's push.default simple would have it, unless push.default
  is upstream; remote.pushDefault sends it to another remote. }
procedure TGitRepoTest.TestPushTarget;
var
  Remote, Fork, Output, Main, MainTip: string;
  Code: integer;
  Rejected, Stale, Unseen: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Remote := FDir + '-remote';
  Fork := FDir + '-fork';
  RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], Output, Code,
    [poStderrToOutPut]);
  RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Fork], Output, Code,
    [poStderrToOutPut]);
  try
    Git(['remote', 'add', 'origin', Remote]);
    AssertTrue(FRepo.Error, FRepo.Push(Rejected));
    Main := Trim(Git(['branch', '--show-current']));
    MainTip := Trim(Git(['rev-parse', 'HEAD']));
    Git(['checkout', '-q', '-b', 'fix', '--track', 'origin/' + Main]);
    WriteFile('a.txt', 'fix'#10);
    Commit('fix');
    AssertTrue(FRepo.Error, FRepo.Push(Rejected));
    AssertEquals('main untouched', MainTip,
      Trim(Git(['--git-dir=' + Remote, 'rev-parse', 'refs/heads/' + Main])));
    AssertEquals('pushed as fix', Trim(Git(['rev-parse', 'HEAD'])),
      Trim(Git(['--git-dir=' + Remote, 'rev-parse', 'refs/heads/fix'])));
    Git(['commit', '-q', '--amend', '-m', 'fix again']);
    AssertTrue(FRepo.Error, FRepo.ForcePush(Stale, Unseen));
    AssertEquals('force left main alone', MainTip,
      Trim(Git(['--git-dir=' + Remote, 'rev-parse', 'refs/heads/' + Main])));
    AssertEquals('force moved fix', Trim(Git(['rev-parse', 'HEAD'])),
      Trim(Git(['--git-dir=' + Remote, 'rev-parse', 'refs/heads/fix'])));

    Git(['remote', 'add', 'fork', Fork]);
    Git(['config', 'remote.pushDefault', 'fork']);
    AssertEquals('fork', FRepo.PushRemote);
    AssertTrue(FRepo.Error, FRepo.Push(Rejected));
    AssertEquals('pushed to the fork', Trim(Git(['rev-parse', 'HEAD'])),
      Trim(Git(['--git-dir=' + Fork, 'rev-parse', 'refs/heads/fix'])));
    Git(['config', '--unset', 'remote.pushDefault']);
    AssertEquals('origin', FRepo.PushRemote);

    { A new branch with no upstream goes where pushRemote says, not to
      origin. }
    Git(['checkout', '-q', '-b', 'fresh']);
    Git(['config', 'branch.fresh.pushRemote', 'fork']);
    AssertEquals('fork', FRepo.PushRemote);
    AssertTrue(FRepo.Error, FRepo.Push(Rejected));
    AssertEquals('fresh on the fork', Trim(Git(['rev-parse', 'HEAD'])),
      Trim(Git(['--git-dir=' + Fork, 'rev-parse', 'refs/heads/fresh'])));
    AssertEquals('fresh not on origin', '',
      Trim(Git(['--git-dir=' + Remote, 'branch', '--list', 'fresh'])));
    { Nor where remote.<name>.push maps it. }
    Git(['checkout', '-q', '-b', 'topic']);
    Git(['config', 'remote.origin.push', 'refs/heads/topic:refs/heads/mapped']);
    AssertTrue(FRepo.Error, FRepo.Push(Rejected));
    AssertEquals('by its own name', Trim(Git(['rev-parse', 'HEAD'])),
      Trim(Git(['--git-dir=' + Remote, 'rev-parse', 'refs/heads/topic'])));
    AssertEquals('not as mapped', '',
      Trim(Git(['--git-dir=' + Remote, 'branch', '--list', 'mapped'])));
    Git(['config', '--unset', 'remote.origin.push']);
    Git(['checkout', '-q', 'fix']);

    Git(['config', 'push.default', 'upstream']);
    Git(['reset', '-q', '--hard', 'origin/' + Main]);
    WriteFile('a.txt', 'onto main'#10);
    Commit('onto main');
    AssertTrue(FRepo.Error, FRepo.Push(Rejected));
    AssertEquals('upstream mode pushes onto main', Trim(Git(['rev-parse', 'HEAD'])),
      Trim(Git(['--git-dir=' + Remote, 'rev-parse', 'refs/heads/' + Main])));
  finally
    RemoveTree(Remote);
    RemoveTree(Fork);
  end;
end;

{ A pre-push hook that refuses (husky's, say) stops the push, with its
  output as the error and not as a rejection, unless NoVerify skips it;
  the hook runs with Gittan's PATH, so it finds node wherever nvm or the
  like put it. }
procedure TGitRepoTest.TestPushHook;
var
  Remote, Output, Text: string;
  Code: integer;
  Rejected: boolean;
  Lines: TStringList;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Remote := FDir + '-remote';
  RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], Output, Code,
    [poStderrToOutPut]);
  try
    Git(['remote', 'add', 'origin', Remote]);
    AssertFalse('no hook yet', FRepo.HasHook('pre-push'));
    WriteFile('.git/hooks/pre-push',
      '#!/bin/sh'#10'printf %s "$PATH" > ../hook-path'#10'echo "hook says no"'#10'exit 1'#10);
    {$ifdef UNIX}
    RunCommandIndir(FDir, 'chmod', ['+x', '.git/hooks/pre-push'], Text, Code, []);
    {$endif}
    AssertTrue('hook', FRepo.HasHook('pre-push'));
    AssertFalse('other hook', FRepo.HasHook('pre-commit'));
    FRepo.OnOutput := @Collect;
    AssertFalse(FRepo.Push(Rejected));
    AssertFalse(Rejected);
    AssertTrue(FRepo.Error, Pos('hook says no', FRepo.Error) > 0);
    AssertTrue(FCollected, Pos('hook says no', FCollected) > 0);
    AssertTrue(FCollected, Pos('failed to push', FCollected) > 0);
    { husky keeps the hooks under core.hooksPath. }
    Git(['config', 'core.hooksPath', '.husky/_']);
    AssertFalse('hooksPath empty', FRepo.HasHook('pre-push'));
    WriteFile('.husky/_/pre-push', '#!/bin/sh'#10'exit 0'#10);
    AssertTrue('hooksPath', FRepo.HasHook('pre-push'));
    Git(['config', '--unset', 'core.hooksPath']);
    AssertEquals('nothing pushed', '', Trim(Git(['ls-remote', '--heads', 'origin'])));
    {$ifdef UNIX}
    Lines := TStringList.Create;
    try
      Lines.LoadFromFile(ExtractFileDir(ExcludeTrailingPathDelimiter(FDir)) + '/hook-path');
      AssertTrue(Lines.Text, Pos(ToolSearchPath, Lines.Text) > 0);
    finally
      Lines.Free;
      DeleteFile(ExtractFileDir(ExcludeTrailingPathDelimiter(FDir)) + '/hook-path');
    end;
    {$endif}
    { NoVerify pushes past the hook, which then does not run. }
    FCollected := '';
    FRepo.NoVerify := True;
    AssertTrue(FRepo.Error, FRepo.Push(Rejected));
    AssertTrue(FCollected, Pos('hook says no', FCollected) = 0);
    AssertTrue('pushed', Trim(Git(['ls-remote', '--heads', 'origin'])) <> '');
    FRepo.NoVerify := False;
    DeleteFile(IncludeTrailingPathDelimiter(FDir) + SetDirSeparators('.git/hooks/pre-push'));
    AssertTrue(FRepo.Error, FRepo.Push(Rejected));
  finally
    RemoveTree(Remote);
  end;
end;

{ Told nothing, a pull only fast-forwards and says when the branch has
  diverged; merge and rebase then join the two, the rebase with a local
  change stashed for the time it runs. The config is set here, so the
  user's own pull settings do not count. }
procedure TGitRepoTest.TestPullDiverged;
var
  Remote, Other, Output: string;
  Code: integer;
  Rejected, Diverged: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Remote := FDir + '-remote';
  Other := FDir + '-other';
  RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], Output, Code,
    [poStderrToOutPut]);
  try
    Git(['remote', 'add', 'origin', Remote]);
    AssertTrue(FRepo.Error, FRepo.Push(Rejected));
    PushFromOther(Remote, Other, 'one.txt');
    WriteFile('a.txt', 'mine'#10);
    Commit('mine');
    Git(['config', 'pull.rebase', 'false']);
    Git(['config', 'pull.ff', 'only']);
    AssertFalse(FRepo.Pull(pmAuto, Diverged));
    AssertTrue(FRepo.Error, Diverged);
    AssertTrue(FRepo.Error, FRepo.Pull(pmMerge, Diverged));
    { A merge commit: its second parent is there (Git fails otherwise). }
    Git(['rev-parse', '-q', '--verify', 'HEAD^2']);
    AssertTrue(FRepo.Error, FRepo.Push(Rejected));

    PushFromOther(Remote, Other, 'two.txt');
    WriteFile('a.txt', 'mine again'#10);
    Commit('mine again');
    WriteFile('del.txt', 'local change'#10);
    AssertTrue(FRepo.Error, FRepo.Pull(pmRebase, Diverged));
    RunCommandIndir(FDir, 'git', ['rev-parse', '-q', '--verify', 'HEAD^2'], Output, Code, []);
    AssertTrue('no merge commit', Code <> 0);
    AssertTrue(FileExists(IncludeTrailingPathDelimiter(FDir) + 'two.txt'));
    AssertEquals(' M del.txt'#0, Git(['status', '--porcelain', '-z']));
    Git(['checkout', '--', 'del.txt']);

    { Always merge, kept in the repository's config: past pull.ff=only. }
    PushFromOther(Remote, Other, 'three.txt');
    WriteFile('a.txt', 'mine once more'#10);
    Commit('mine once more');
    AssertTrue(FRepo.Error, FRepo.SetPullMode(False));
    AssertTrue(FRepo.Error, FRepo.Pull(pmAuto, Diverged));
    Git(['rev-parse', '-q', '--verify', 'HEAD^2']);
    AssertTrue(FRepo.Error, FRepo.Push(Rejected));
    { Always rebase. }
    PushFromOther(Remote, Other, 'four.txt');
    WriteFile('a.txt', 'mine at last'#10);
    Commit('mine at last');
    WriteFile('del.txt', 'local change once more'#10);
    AssertTrue(FRepo.Error, FRepo.SetPullMode(True));
    AssertEquals('true'#10, Git(['config', '--local', 'pull.rebase']));
    AssertTrue(FRepo.Error, FRepo.Pull(pmAuto, Diverged));
    RunCommandIndir(FDir, 'git', ['rev-parse', '-q', '--verify', 'HEAD^2'], Output, Code, []);
    AssertTrue('rebased, no merge commit', Code <> 0);
    { The local change was stashed and put back. }
    AssertEquals(' M del.txt'#0, Git(['status', '--porcelain', '-z']));
    Git(['checkout', '--', 'del.txt']);
    { The branch's own setting comes first: Always merge sets it too. }
    PushFromOther(Remote, Other, 'five.txt');
    WriteFile('a.txt', 'mine past the branch'#10);
    Commit('mine past the branch');
    Git(['config', 'branch.' + FRepo.Branch + '.rebase', 'true']);
    AssertTrue(FRepo.Error, FRepo.SetPullMode(False));
    AssertEquals('false'#10, Git(['config', '--local', 'branch.' + FRepo.Branch + '.rebase']));
    AssertTrue(FRepo.Error, FRepo.Pull(pmAuto, Diverged));
    Git(['rev-parse', '-q', '--verify', 'HEAD^2']);
  finally
    RemoveTree(Remote);
    RemoveTree(Other);
  end;
end;

procedure TGitRepoTest.TestCommitTemplate;
var
  Outside, Name: string;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  AssertEquals('none set', '', FRepo.CommitTemplate);
  WriteFile('tmpl.txt', 'Subject'#10#10'# say why'#10'Body'#10#10'# the end'#10#10);
  Git(['config', 'commit.template', 'tmpl.txt']);
  AssertEquals('relative to the root, the comments out',
    'Subject' + LineEnding + LineEnding + 'Body', FRepo.CommitTemplate);
  Git(['config', 'core.commentChar', ';']);
  WriteFile('tmpl.txt', 'Subject'#10'# kept'#10'; dropped'#10);
  Git(['config', 'commit.template', 'tmpl.txt']);
  AssertEquals('git''s comment character', 'Subject' + LineEnding + '# kept',
    FRepo.CommitTemplate);
  Git(['config', 'core.commentChar', 'auto']);
  AssertEquals('auto is #', 'Subject' + LineEnding + '; dropped', FRepo.CommitTemplate);
  Git(['config', 'commit.template', 'missing.txt']);
  AssertEquals('', FRepo.CommitTemplate);
  AssertEquals('git config''s even when its file is missing', '',
    FRepo.CommitTemplate('tmpl.txt'));
  Git(['config', '--unset', 'commit.template']);
  AssertEquals('repo.toml''s when git config names none', 'Subject' + LineEnding + '; dropped',
    FRepo.CommitTemplate('tmpl.txt'));
  AssertEquals('', FRepo.CommitTemplate('  '));
  { A clone's file names nothing outside the checkout. }
  Outside := ExcludeTrailingPathDelimiter(FDir) + '-outside.txt';
  with TStringList.Create do
    try
      Text := 'secret';
      SaveToFile(Outside);
    finally
      Free;
    end;
  try
    AssertEquals('not beside the root', '',
      FRepo.CommitTemplate('../' + ExtractFileName(Outside)));
    AssertEquals('not an absolute path', '', FRepo.CommitTemplate(Outside));
    AssertEquals('nothing of git''s own', '', FRepo.CommitTemplate('.git/config'));
    AssertEquals('nothing of git''s own, by another case', '',
      FRepo.CommitTemplate('.GIT/config'));
    { What Windows takes for .git, here folders of their own. }
    AssertTrue(ForceDirectories(IncludeTrailingPathDelimiter(FDir) + 'git~x'));
    WriteFile('git~x/t.txt', 'kept'#10);
    AssertEquals('another name', 'kept', FRepo.CommitTemplate('git~x/t.txt'));
    {$IFDEF UNIX}
    for Name in TStringArray.Create('.git.', '.git ', '.git. .', 'GIT~1', '.git::$INDEX_ALLOCATION') do
    begin
      AssertTrue(ForceDirectories(IncludeTrailingPathDelimiter(FDir) + Name));
      WriteFile(Name + '/t.txt', 'secret'#10);
      AssertEquals(Name, '', FRepo.CommitTemplate(Name + '/t.txt'));
    end;
    {$ENDIF}
    {$IFDEF UNIX}
    AssertEquals(0, fpSymlink(PChar(Outside), PChar(IncludeTrailingPathDelimiter(FDir) +
      'link.txt')));
    AssertEquals('not through a link', '', FRepo.CommitTemplate('link.txt'));
    {$ENDIF}
  finally
    DeleteFile(Outside);
  end;
end;

procedure TGitRepoTest.TestRemoteEnvironment;
var
  Env: TStringArray;
  i: integer;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  Env := FRepo.RemoteEnvironment;
  if (GetEnvironmentVariable('GIT_SSH_COMMAND') = '') and
    (GetEnvironmentVariable('GIT_SSH') = '') and
    (GetEnvironmentVariable('GIT_HTTP_LOW_SPEED_LIMIT') = '') and
    (GetEnvironmentVariable('GIT_HTTP_LOW_SPEED_TIME') = '') then
  begin
    AssertEquals(3, Length(Env));
    AssertEquals('GIT_SSH_COMMAND=ssh -o BatchMode=yes -o ConnectTimeout=30 ' +
      '-o ServerAliveInterval=15 -o ServerAliveCountMax=4', Env[0]);
    AssertEquals('GIT_HTTP_LOW_SPEED_LIMIT=1', Env[1]);
    AssertEquals('GIT_HTTP_LOW_SPEED_TIME=60', Env[2]);
    Env := FRepo.RemoteEnvironment(True);
    AssertEquals('a push has no lowest speed', 1, Length(Env));
    Env := RemoteEnvironmentIn(FDir, 20);
    AssertTrue('a shorter time to connect',
      Pos(' -o ConnectTimeout=20 ', Env[0]) > 0);
    { A lowest speed for one host is the user's choice too. }
    Git(['config', 'http.https://example.invalid/.lowSpeedTime', '600']);
    Env := FRepo.RemoteEnvironment;
    AssertEquals(1, Length(Env));
    AssertEquals('GIT_SSH_COMMAND=', Copy(Env[0], 1, Length('GIT_SSH_COMMAND=')));
  end;
  { The ssh part alone: the HTTP variables may come from the tests'
    own environment, or not. }
  Git(['config', 'core.sshCommand', 'ssh -i key']);
  Env := FRepo.RemoteEnvironment;
  for i := 0 to High(Env) do
    AssertFalse('the user runs ssh their own way', Pos('GIT_SSH_COMMAND=', Env[i]) = 1);
end;

{ Sets a variable in the test's own environment, as the shell that
  started Gittan would have. On Windows the process has one environment,
  which SetEnvironmentVariableW changes (the Windows unit's
  SetEnvironmentVariable is the ANSI one, which could not carry an ö).
  On Unix the RTL's GetEnvironmentString reads envp, the array the
  program started with, while a libc-based lookup (fpgetenv on macOS)
  reads libc's own, so both get the variable: in envp in the place of
  the one the program started with, if it had it (a process given the
  name twice may read the first), else in a longer copy of envp, last. }
{$ifdef windows}
function SetEnvironmentVariableW(AName, AValue: PWideChar): LongBool; stdcall;
  external 'kernel32' name 'SetEnvironmentVariableW';
{$else}
function setenv(AName, AValue: PChar; AOverwrite: longint): longint; cdecl;
  external 'c';
function unsetenv(AName: PChar): longint; cdecl;
  external 'c';
{$endif}

{ Whether the test's environment has AName at all, empty or not. }
function HasTestVariable(const AName: string): boolean;
var
  Env: string;
begin
  Result := False;
  for Env in EnvironmentStrings do
    if Pos(UpperCase(AName) + '=', UpperCase(Env)) = 1 then
      Exit(True);
end;

{ Takes AName out of the test's environment, as SetTestVariable puts it
  in: libc's and envp, or Windows' one. }
procedure UnsetTestVariable(const AName: string);
{$ifndef windows}
var
  i, j: integer;
{$endif}
begin
  {$ifdef windows}
  SetEnvironmentVariableW(PWideChar(UnicodeString(AName)), nil);
  {$else}
  unsetenv(PChar(AName));
  i := 0;
  while envp[i] <> nil do
    if StrLComp(envp[i], PChar(AName + '='), Length(AName) + 1) = 0 then
    begin
      j := i;
      while envp[j] <> nil do
      begin
        envp[j] := envp[j + 1];
        Inc(j);
      end;
    end
    else
      Inc(i);
  {$endif}
end;
procedure SetTestVariable(const AName, AValue: string);
{$ifndef windows}
var
  Count: integer;
  Wider: PPChar;
{$endif}
begin
  {$ifdef windows}
  SetEnvironmentVariableW(PWideChar(UnicodeString(AName)),
    PWideChar(UnicodeString(AValue)));
  {$else}
  setenv(PChar(AName), PChar(AValue), 1);
  Count := 0;
  while envp[Count] <> nil do
  begin
    if StrLComp(envp[Count], PChar(AName + '='), Length(AName) + 1) = 0 then
    begin
      envp[Count] := StrNew(PChar(AName + '=' + AValue));
      Exit;
    end;
    Inc(Count);
  end;
  Wider := GetMem((Count + 2) * SizeOf(PChar));
  Move(envp^, Wider^, Count * SizeOf(PChar));
  Wider[Count] := StrNew(PChar(AName + '=' + AValue));
  Wider[Count + 1] := nil;
  envp := Wider;
  {$endif}
end;

{ A variable with a non-ASCII value reaches git as it is: on Windows the
  RTL's own environment functions turn the ö of USERPROFILE=C:\Users\Björn
  into ÷, and git could not lock C:/Users/Bj÷rn/.gitconfig. The alias
  runs in git's shell, which prints what git was given. }
procedure TGitRepoTest.TestEnvironmentUtf8;
var
  Env, Output, Err: string;
  Found: boolean;
begin
  SetTestVariable('GITTAN_TEST_NAME', 'Björn');
  AssertEquals('Björn', EnvironmentVariable('GITTAN_TEST_NAME'));
  AssertEquals('', EnvironmentVariable('GITTAN_TEST_UNSET'));
  Found := False;
  for Env in EnvironmentStrings do
    if Env = 'GITTAN_TEST_NAME=Björn' then
      Found := True;
  AssertTrue('GITTAN_TEST_NAME=Björn in EnvironmentStrings', Found);
  AssertTrue(Err, RunGitIn(FDir, ['-c', 'alias.gittan-env=!echo "$GITTAN_TEST_NAME"',
    'gittan-env'], Output, Err));
  AssertEquals('Björn', Trim(Output));
end;

{ GetTempDir names the temporary folder of a user named Björn, and a
  file is made there: FPC's own read TEMP as EnvironmentVariable says
  it must not, and every temporary file of a commit or a stash failed. }
procedure TGitRepoTest.TestTempDirUtf8;
const
  Name = {$ifdef windows}'TEMP'{$else}'TMPDIR'{$endif};
var
  Old, Dir, Temp: string;
  Had: boolean;
begin
  Old := EnvironmentVariable(Name);
  { Unset is not empty: git takes an empty TMPDIR for the root, where
    no file can be made, and every later signing test failed. }
  Had := HasTestVariable(Name);
  Dir := FDir + PathDelim + 'Björn';
  AssertTrue(Dir, CreateDir(Dir));
  SetTestVariable(Name, Dir);
  try
    AssertEquals(IncludeTrailingPathDelimiter(Dir), GetTempDir);
    AssertTrue(GetTempDir, DirectoryExists(GetTempDir));
    Temp := GetTempFileName(GetTempDir, 'gittan-test-');
    FileClose(FileCreate(Temp));
    AssertTrue(Temp, FileExists(Temp));
    DeleteFile(Temp);
  finally
    if Had then
      SetTestVariable(Name, Old)
    else
      UnsetTestVariable(Name);
  end;
end;

{ Two branches that change a.txt each their own way, topic also
  deleting del.txt where the default branch changes it; the default
  branch is checked out. Answers its name. }
function MakeDiverged(ATest: TGitRepoTest): string;
begin
  ATest.MakeHistory;
  ATest.Git(['config', 'user.name', 'Gittan Test']);
  ATest.Git(['config', 'user.email', 'test@example.invalid']);
  Result := Trim(ATest.Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  ATest.Git(['checkout', '-q', '-b', 'topic']);
  ATest.WriteFile('a.txt', 'topic'#10);
  ATest.Git(['rm', '-q', 'del.txt']);
  ATest.Commit('topic');
  ATest.Git(['checkout', '-q', Result]);
  ATest.WriteFile('a.txt', 'main'#10);
  ATest.WriteFile('del.txt', 'changed'#10);
  ATest.Commit('main');
end;

{ git stops on a conflict with a failure, so it runs without the helper. }
procedure GitStops(const ADir: string; const AArgs: array of string);
var
  Output: string;
  Code: integer;
begin
  RunCommandIndir(ADir, 'git', AArgs, Output, Code, [poStderrToOutPut]);
  if Code = 0 then
    raise Exception.Create('git did not stop: ' + Output);
end;

{ The file's bytes as they are: a TStringList's Text would end every line
  with LineEnding, CRLF on Windows, whatever the file has. }
function FileText(const AFileName: string): string;
var
  F: TFileStream;
begin
  F := TFileStream.Create(AFileName, fmOpenRead);
  try
    SetLength(Result, F.Size);
    if F.Size > 0 then
      F.ReadBuffer(Result[1], F.Size);
  finally
    F.Free;
  end;
end;

{ A conflict in a file with CRLF line ends, with the base between the
  sides: the change view's lines have no CRs left, so every marker reads
  as one, and resolving it keeps the file's line ends. }
procedure TGitRepoTest.TestConflictCrlf;
var
  Lines: TStringList;
  Roles: TIntegerDynArray;
  Block: TGittanDiscard;
  Err: string;
  i: integer;
begin
  Git(['init', '-q', '-b', 'main']);
  Git(['config', 'core.autocrlf', 'false']);
  Git(['config', 'merge.conflictStyle', 'diff3']);
  WriteFile('f.txt', 'one'#13#10'two'#13#10'three'#13#10);
  Commit('base');
  Git(['checkout', '-q', '-b', 'other']);
  WriteFile('f.txt', 'one'#13#10'TWO other'#13#10'three'#13#10);
  Commit('other');
  Git(['checkout', '-q', 'main']);
  WriteFile('f.txt', 'one'#13#10'TWO main'#13#10'three'#13#10);
  Commit('main');
  GitStops(FDir, ['merge', 'other']);
  AssertTrue(FRepo.Open(FDir));
  Lines := TStringList.Create;
  try
    AssertTrue(FRepo.FileChanges('f.txt', Lines));
    { Line by line: Text would join them with LineEnding, CRLF on
      Windows. }
    for i := 0 to Lines.Count - 1 do
      AssertEquals('no CR left in line ' + IntToStr(i), 0, Pos(#13, Lines[i]));
    Roles := ConflictRoles(Lines);
    AssertEquals(1, ConflictCount(Roles, Lines));
    AssertEquals('the four markers', 4, Ord(Roles[1] = crMarker) + Ord(Roles[3] = crMarker) +
      Ord(Roles[5] = crMarker) + Ord(Roles[7] = crMarker));
    AssertEquals(crOurs, Roles[2]);
    AssertEquals(crBase, Roles[4]);
    AssertEquals(crTheirs, Roles[6]);
    Block := ResolveBlock(Lines, Roles, 1, cpOurs, FRepo.Root + PathDelim + 'f.txt');
    AssertTrue(Err, DiscardBlock(Block, Err));
  finally
    Lines.Free;
  end;
  AssertEquals('one'#13#10'TWO main'#13#10'three'#13#10, FileText(FDir + PathDelim + 'f.txt'));
end;

procedure TGitRepoTest.TestResolveMerge;
var
  Branch: string;
begin
  Branch := MakeDiverged(Self);
  { git comments the conflicts out of the message with this. }
  Git(['config', 'core.commentChar', ';']);
  AssertTrue(FRepo.Open(FDir));
  GitStops(FDir, ['merge', 'topic']);
  AssertEquals('merging', FRepo.Operation);
  AssertTrue(FRepo.MergeMessage, Pos('Merge branch ''topic''', FRepo.MergeMessage) = 1);
  AssertEquals('the comments left out', 0, Pos('Conflicts', FRepo.MergeMessage));
  AssertFalse('conflicts left', FRepo.ContinueOperation);
  AssertEquals('merging', FRepo.Operation);
  AssertTrue(FRepo.Error, FRepo.ResolveConflict('a.txt', csTheirs));
  AssertEquals('topic'#10, FileText(IncludeTrailingPathDelimiter(FDir) + 'a.txt'));
  AssertTrue(FRepo.Error, FRepo.ResolveConflict('del.txt', csTheirs));
  AssertFalse('theirs deleted it', FileExists(IncludeTrailingPathDelimiter(FDir) + 'del.txt'));
  AssertTrue(FRepo.Error, FRepo.ContinueOperation);
  AssertEquals('', FRepo.Operation);
  AssertEquals(Trim(Git(['rev-parse', 'topic'])), Trim(Git(['rev-parse', 'HEAD^2'])));
  AssertEquals(Branch, FRepo.Branch);
end;

{ In a rebase mine is the commit being replayed, git's theirs. }
procedure TGitRepoTest.TestResolveRebase;
var
  Branch: string;
begin
  Branch := MakeDiverged(Self);
  AssertTrue(FRepo.Open(FDir));
  Git(['checkout', '-q', 'topic']);
  GitStops(FDir, ['rebase', Branch]);
  AssertEquals('rebasing', FRepo.Operation);
  AssertTrue(FRepo.Error, FRepo.ResolveConflict('a.txt', csMine));
  AssertEquals('topic'#10, FileText(IncludeTrailingPathDelimiter(FDir) + 'a.txt'));
  AssertTrue(FRepo.Error, FRepo.ResolveConflict('del.txt', csMine));
  AssertFalse(FileExists(IncludeTrailingPathDelimiter(FDir) + 'del.txt'));
  AssertTrue(FRepo.Error, FRepo.ContinueOperation);
  AssertEquals('', FRepo.Operation);
  AssertEquals('topic', FRepo.Branch);
  AssertEquals(Trim(Git(['rev-parse', Branch])), Trim(Git(['rev-parse', 'HEAD^'])));
end;

procedure TGitRepoTest.TestMarkResolvedAndAbort;
begin
  MakeDiverged(Self);
  AssertTrue(FRepo.Open(FDir));
  GitStops(FDir, ['merge', 'topic']);
  WriteFile('a.txt', 'both'#10);
  AssertTrue(FRepo.Error, FRepo.MarkResolved('a.txt'));
  { Deleted on disk: resolved as deleted. }
  DeleteFile(IncludeTrailingPathDelimiter(FDir) + 'del.txt');
  AssertTrue(FRepo.Error, FRepo.MarkResolved('del.txt'));
  AssertEquals('', Git(['ls-files', '-u']));
  AssertTrue(FRepo.Error, FRepo.AbortOperation);
  AssertEquals('', FRepo.Operation);
  AssertEquals('main'#10, FileText(IncludeTrailingPathDelimiter(FDir) + 'a.txt'));
  AssertFalse('nothing to abort', FRepo.AbortOperation);
end;

{ Undo Discard of the pick that took a file's last conflict: the markers
  are written back and the file is in conflict again, edited or deleted. }
procedure TGitRepoTest.TestUnresolve;
var
  Version: string;
  Major, Minor: integer;
begin
  MakeDiverged(Self);
  AssertTrue(FRepo.Open(FDir));
  GitStops(FDir, ['merge', 'topic']);
  WriteFile('a.txt', 'both'#10);
  AssertTrue(FRepo.Error, FRepo.MarkResolved('a.txt'));
  DeleteFile(IncludeTrailingPathDelimiter(FDir) + 'del.txt');
  AssertTrue(FRepo.Error, FRepo.MarkResolved('del.txt'));
  AssertEquals('', Git(['ls-files', '-u']));
  WriteFile('a.txt', '<<<<<<< HEAD'#10'main'#10'======='#10'topic'#10'>>>>>>> topic'#10);
  AssertTrue(FRepo.Error, FRepo.Unresolve('a.txt'));
  AssertEquals('<<<<<<< HEAD'#10'main'#10'======='#10'topic'#10'>>>>>>> topic'#10,
    FileText(IncludeTrailingPathDelimiter(FDir) + 'a.txt'));
  { A file resolved as deleted comes back from git 2.42 on (Apple's git
    on macOS 14 is older), and says why before. }
  AssertTrue(GitVersion(Version, Major, Minor));
  if (Major > 2) or ((Major = 2) and (Minor >= 42)) then
  begin
    AssertTrue(FRepo.Error, FRepo.Unresolve('del.txt'));
    AssertEquals(5, Length(Trim(Git(['ls-files', '-u'])).Split([#10])));
  end
  else
  begin
    AssertFalse(FRepo.Unresolve('del.txt'));
    AssertTrue(FRepo.Error, Pos('2.42', FRepo.Error) > 0);
    AssertEquals(3, Length(Trim(Git(['ls-files', '-u'])).Split([#10])));
  end;
  AssertFalse('conflicts again', FRepo.ContinueOperation);
  { Nothing kept for a file that never was in conflict. }
  WriteFile('new.txt', 'new'#10);
  Git(['add', 'new.txt']);
  AssertFalse(FRepo.Unresolve('new.txt'));
end;

{ At a stop with conflicts, the files changed besides them; the
  resolved ones are no extras, edited again or not. }
procedure TGitRepoTest.TestContinueExtras;
var
  Branch: string;
  Extras: TStringArray;
begin
  Branch := MakeDiverged(Self);
  AssertTrue(FRepo.Open(FDir));
  Git(['checkout', '-q', 'topic']);
  GitStops(FDir, ['rebase', Branch]);
  AssertTrue(FRepo.Error, FRepo.ResolveConflict('a.txt', csMine));
  AssertTrue(FRepo.Error, FRepo.ResolveConflict('del.txt', csMine));
  AssertEquals(0, Length(FRepo.ContinueExtras));
  WriteFile('a.txt', 'topic, edited'#10);
  WriteFile('staged.txt', 'new'#10);
  WriteFile('dir sp/fil å.txt', 'b'#10);
  Extras := FRepo.ContinueExtras;
  AssertEquals(2, Length(Extras));
  AssertEquals('dir sp/fil å.txt', Extras[0]);
  AssertEquals('staged.txt', Extras[1]);
  AssertTrue(FRepo.Error, FRepo.ContinueOperation);
  AssertEquals('', FRepo.Operation);
  AssertEquals('new', Trim(Git(['show', 'HEAD:staged.txt'])));
end;

procedure TGitRepoTest.TestSkip;
var
  Branch: string;
begin
  Branch := MakeDiverged(Self);
  AssertTrue(FRepo.Open(FDir));
  GitStops(FDir, ['merge', 'topic']);
  AssertFalse('a merge has nothing to skip', FRepo.SkipOperation);
  Git(['merge', '--abort']);
  Git(['checkout', '-q', 'topic']);
  GitStops(FDir, ['rebase', Branch]);
  { A skip git refuses is not taken for one that stopped further on. }
  WriteFile('.git/index.lock', '');
  AssertFalse('refused', FRepo.SkipOperation);
  AssertTrue(FRepo.Error, Pos('index.lock', FRepo.Error) > 0);
  AssertEquals('rebasing', FRepo.Operation);
  DeleteFile(IncludeTrailingPathDelimiter(FDir) + SetDirSeparators('.git/index.lock'));
  AssertTrue(FRepo.Error, FRepo.SkipOperation);
  AssertEquals('', FRepo.Operation);
  AssertEquals(Trim(Git(['rev-parse', Branch])), Trim(Git(['rev-parse', 'HEAD'])));
end;

{ Two commits on side are replayed onto main, a local change stashed
  along; with an upstream that has the first of them, that one counts as
  pushed. }
procedure TGitRepoTest.TestRebaseOnto;
var
  Main, Base: string;
  Count, Pushed: integer;
  Conflicts: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Main := FRepo.Branch;
  Git(['checkout', '-q', '-b', 'side']);
  WriteFile('b.txt', 'b'#10);
  Commit('side one');
  WriteFile('c.txt', 'c'#10);
  Commit('side two');
  Git(['checkout', '-q', Main]);
  WriteFile('d.txt', 'd'#10);
  Commit('main');
  Base := Trim(Git(['rev-parse', 'HEAD']));
  Git(['checkout', '-q', 'side']);

  AssertTrue(FRepo.Error, FRepo.CommitsToRebase(Main, Count, Pushed));
  AssertEquals(2, Count);
  AssertEquals('no upstream', 0, Pushed);
  AssertTrue(FRepo.CommitsToRebase('HEAD', Count, Pushed));
  AssertEquals('nothing since itself', 0, Count);
  AssertFalse(FRepo.CommitsToRebase('no-such-ref', Count, Pushed));
  Git(['branch', 'pub', 'HEAD~1']);
  Git(['branch', '-u', 'pub']);
  AssertTrue(FRepo.Error, FRepo.CommitsToRebase(Main, Count, Pushed));
  AssertEquals(2, Count);
  AssertEquals('side one is on pub', 1, Pushed);

  WriteFile('a.txt', 'edited'#10);
  AssertTrue(FRepo.Error, FRepo.RebaseOnto(Main, Conflicts));
  AssertFalse(Conflicts);
  AssertEquals('', FRepo.Operation);
  AssertEquals('side', FRepo.Branch);
  AssertEquals('on top of main', Base, Trim(Git(['rev-parse', 'HEAD~2'])));
  AssertEquals('side two', Trim(Git(['log', '-1', '--format=%s'])));
  AssertEquals('the local change came back', 'edited'#10,
    FileText(IncludeTrailingPathDelimiter(FDir) + 'a.txt'));
  AssertTrue(FRepo.CommitsToRebase(Main, Count, Pushed));
  AssertEquals(2, Count);
  AssertEquals('rewritten, so no longer on pub', 0, Pushed);
end;

{ How far a branch is behind the default branch: the commits of
  origin/main it lacks, none for a branch that tracks it, for the
  default branch's own name, or on a detached HEAD. A branch without an
  upstream also counts its commits on no remote. }
procedure TGitRepoTest.TestBehindDefault;
var
  Main: string;
  Snap: TGittanRepoSnapshot;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Main := FRepo.Branch;
  Git(['remote', 'add', 'origin', 'https://example.invalid/repo.git']);
  Git(['checkout', '-q', '-b', 'side']);
  WriteFile('b.txt', 'b'#10);
  Commit('side');
  Git(['checkout', '-q', Main]);
  WriteFile('c.txt', 'c'#10);
  Commit('main one');
  WriteFile('d.txt', 'd'#10);
  Commit('main two');
  Git(['update-ref', 'refs/remotes/origin/main', 'HEAD']);
  Git(['checkout', '-q', 'side']);

  AssertEquals('origin/main', FRepo.DefaultBranch);
  AssertEquals(2, FRepo.BehindDefault('side', 'origin/main'));
  AssertTrue(FRepo.Snapshot(Snap));
  AssertEquals(2, Snap.BehindDefault);
  if GitHasMergeTree then
    AssertEquals('merges cleanly', 0, Snap.DefaultConflicts)
  else
    AssertEquals('git older than 2.38', -1, Snap.DefaultConflicts);
  AssertFalse('two files are new', Snap.DefaultNoChanges);
  AssertEquals('side is on no remote', 1, Snap.NotOnRemote);
  AssertEquals(1, FRepo.NotOnRemotes);
  AssertTrue('its commit is not pushed', Snap.Recent[0].Unpushed);
  AssertFalse('the history is on origin/main', Snap.Recent[1].Unpushed);
  AssertEquals('the default branch itself', 0, FRepo.BehindDefault('main', 'origin/main'));
  AssertEquals('no default branch', 0, FRepo.BehindDefault('side', ''));
  Git(['branch', '-q', '-u', 'origin/main']);
  AssertEquals('tracks it', 0, FRepo.BehindDefault('side', 'origin/main'));
  AssertTrue(FRepo.Snapshot(Snap));
  AssertEquals('with an upstream', -1, Snap.NotOnRemote);
  Git(['branch', '-q', '--unset-upstream']);
  Git(['checkout', '-q', '--detach']);
  AssertTrue(FRepo.Snapshot(Snap));
  AssertEquals('detached', 0, Snap.BehindDefault);
  AssertEquals('detached', -1, Snap.NotOnRemote);
end;

{ The branch was merged into the default branch with a merge commit and
  went on: it lacks that commit, which changes nothing. }
procedure TGitRepoTest.TestBehindNoChanges;
var
  Main: string;
  Snap: TGittanRepoSnapshot;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Main := FRepo.Branch;
  Git(['remote', 'add', 'origin', 'https://example.invalid/repo.git']);
  Git(['checkout', '-q', '-b', 'side']);
  WriteFile('b.txt', 'b'#10);
  Commit('side');
  Git(['checkout', '-q', Main]);
  Git(['merge', '-q', '--no-ff', '-m', 'merge side', 'side']);
  Git(['update-ref', 'refs/remotes/origin/main', 'HEAD']);
  Git(['checkout', '-q', 'side']);
  WriteFile('c.txt', 'c'#10);
  Commit('side goes on');
  AssertTrue(FRepo.Snapshot(Snap));
  AssertEquals(1, Snap.BehindDefault);
  AssertTrue('only the merge', Snap.DefaultNoChanges);
  AssertTrue(FRepo.Snapshot(Snap));
  AssertTrue('kept for the next snapshot', Snap.DefaultNoChanges);

  Git(['checkout', '-q', Main]);
  WriteFile('d.txt', 'd'#10);
  Commit('main goes on');
  Git(['update-ref', 'refs/remotes/origin/main', 'HEAD']);
  Git(['checkout', '-q', 'side']);
  AssertTrue(FRepo.Snapshot(Snap));
  AssertEquals(2, Snap.BehindDefault);
  AssertFalse('a file is new', Snap.DefaultNoChanges);
end;

{ A merge in memory finds the files both sides changed, and touches
  neither the work tree nor the index. }
procedure TGitRepoTest.TestMergeConflicts;
var
  Main: string;
  Paths: TStringArray;
  Snap: TGittanRepoSnapshot;
begin
  if not GitHasMergeTree then
    Exit;
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Main := FRepo.Branch;
  Git(['remote', 'add', 'origin', 'https://example.invalid/repo.git']);
  Git(['checkout', '-q', '-b', 'side']);
  WriteFile('b.txt', 'side'#10);
  WriteFile(QuoteName, 'side'#10);
  Commit('side');
  Git(['checkout', '-q', Main]);
  WriteFile('b.txt', 'main'#10);
  WriteFile(QuoteName, 'main'#10);
  WriteFile('c.txt', 'c'#10);
  Commit('main');
  Git(['update-ref', 'refs/remotes/origin/main', 'HEAD']);
  Git(['checkout', '-q', 'side']);
  WriteFile('b.txt', 'changed'#10);

  AssertEquals(2, FRepo.MergeConflicts('origin/main', Paths));
  AssertEquals(2, Length(Paths));
  AssertEquals('b.txt', Paths[0]);
  AssertEquals(QuoteName, Paths[1]);
  AssertTrue(FRepo.Snapshot(Snap));
  AssertEquals('the work tree and the index are left alone', 1, Length(Snap.Stats));
  AssertEquals('b.txt', Snap.Stats[0].Path);
  AssertEquals(1, Snap.BehindDefault);
  AssertEquals(2, Snap.DefaultConflicts);
  { The next snapshot takes the merge it kept, and makes it again once
    the default branch moved: to a commit with nothing new in it, which
    merges cleanly. }
  AssertTrue(FRepo.Snapshot(Snap));
  AssertEquals(2, Snap.DefaultConflicts);
  AssertEquals(2, Length(Snap.DefaultConflictPaths));
  Git(['update-ref', 'refs/remotes/origin/main',
    Trim(Git(['commit-tree', 'side~1^{tree}', '-p', 'side~1', '-m', 'empty']))]);
  AssertTrue(FRepo.Snapshot(Snap));
  AssertEquals(1, Snap.BehindDefault);
  AssertEquals('merges cleanly now', 0, Snap.DefaultConflicts);
  AssertEquals(0, Length(Snap.DefaultConflictPaths));
  AssertEquals(-1, FRepo.MergeConflicts('no-such-ref', Paths));
  AssertEquals(0, Length(Paths));
  AssertEquals('nothing to merge', 0, FRepo.MergeConflicts('side~1', Paths));
end;

{ An amend of a pushed commit leaves the upstream's tip in the branch's
  reflog, so the branch counts as rewritten; a commit pushed to the
  upstream from elsewhere does not, so a pull is the next step then. }
procedure TGitRepoTest.TestUpstreamInReflog;
var
  Snap: TGittanRepoSnapshot;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Git(['checkout', '-q', '-b', 'side']);
  WriteFile('b.txt', 'b'#10);
  Commit('side');
  Git(['branch', 'pub']);
  Git(['branch', '-q', '-u', 'pub']);
  AssertFalse('nothing to replace', FRepo.Snapshot(Snap) and Snap.Rewritten);

  Git(['commit', '-q', '--amend', '-m', 'side, amended']);
  AssertTrue(FRepo.UpstreamInReflog('side'));
  AssertTrue(FRepo.Snapshot(Snap));
  AssertEquals(1, Snap.Ahead);
  AssertEquals(1, Snap.Behind);
  AssertTrue('amended', Snap.Rewritten);

  Git(['checkout', '-q', 'pub']);
  WriteFile('c.txt', 'c'#10);
  Commit('pushed from elsewhere');
  Git(['checkout', '-q', 'side']);
  AssertFalse(FRepo.UpstreamInReflog('side'));
  AssertTrue(FRepo.Snapshot(Snap));
  AssertFalse('a commit the branch never had', Snap.Rewritten);
  AssertFalse('no upstream', FRepo.UpstreamInReflog('pub'));
end;

{ A rebase that stops with conflicts is left for the Commit section,
  and can be aborted. }
procedure TGitRepoTest.TestRebaseOntoConflicts;
var
  Branch: string;
  Conflicts: boolean;
begin
  Branch := MakeDiverged(Self);
  AssertTrue(FRepo.Open(FDir));
  Git(['checkout', '-q', 'topic']);
  AssertFalse(FRepo.RebaseOnto(Branch, Conflicts));
  AssertTrue('conflicts', Conflicts);
  AssertEquals('rebasing', FRepo.Operation);
  AssertEquals('topic', FRepo.RebaseBranch);
  { The markers hold the base, for the merge editor. }
  AssertTrue('base in the markers',
    Pos('|||||||', FileText(IncludeTrailingPathDelimiter(FDir) + 'a.txt')) > 0);
  AssertTrue(FRepo.Error, FRepo.AbortOperation);
  AssertEquals('', FRepo.Operation);
  AssertEquals('topic', FRepo.Branch);
  { A style the repository sets itself is kept. }
  AssertEquals(2, Length(ConflictStyleArgs(FDir)));
  AssertEquals('-c', ConflictStyleArgs(FDir)[0]);
  Git(['config', 'merge.conflictStyle', 'merge']);
  AssertEquals(0, Length(ConflictStyleArgs(FDir)));
  Git(['config', '--unset', 'merge.conflictStyle']);
  AssertEquals(2, Length(ConflictStyleArgs(FDir)));
  { The answer is kept by the config file's time and size (RepoConfigPath):
    the main checkout's .git/config, a worktree's through its .git file. }
  AssertEquals(IncludeTrailingPathDelimiter(FDir) + '.git' + PathDelim + 'config',
    RepoConfigPath(FDir));
  { git writes the worktree's gitdir with its links resolved (/private/var
    on macOS), so the main checkout's file is known by its tail. }
  Git(['worktree', 'add', '-q', 'wtstyle']);
  AssertEquals('config', ExtractFileName(RepoConfigPath(
    IncludeTrailingPathDelimiter(FDir) + 'wtstyle')));
  AssertEquals('.git', ExtractFileName(ExtractFileDir(RepoConfigPath(
    IncludeTrailingPathDelimiter(FDir) + 'wtstyle'))));
  AssertTrue('the main checkout''s config', FileExists(RepoConfigPath(
    IncludeTrailingPathDelimiter(FDir) + 'wtstyle')) and
    (Pos(PathDelim + 'wtstyle', RepoConfigPath(IncludeTrailingPathDelimiter(FDir) + 'wtstyle')) = 0));
  AssertEquals(2, Length(ConflictStyleArgs(IncludeTrailingPathDelimiter(FDir) + 'wtstyle')));
  Git(['config', 'merge.conflictStyle', 'merge']);
  AssertEquals(0, Length(ConflictStyleArgs(IncludeTrailingPathDelimiter(FDir) + 'wtstyle')));
  Git(['config', '--unset', 'merge.conflictStyle']);
  AssertEquals('', RepoConfigPath(IncludeTrailingPathDelimiter(FDir) + 'nowhere'));
  AssertEquals('', RepoConfigPath(''));
end;

{ A rebase left behind: it stopped with conflicts, they were resolved,
  and a checkout in a terminal put HEAD on another branch, where a commit
  was made. git still has the rebase going, of the topic branch, while
  HEAD is on the other one, which the snapshot tells apart; --quit
  forgets the rebase and keeps HEAD, the commit and the files. }
procedure TGitRepoTest.TestRebaseStray;
var
  Branch, Head: string;
  Conflicts: boolean;
  Snap: TGittanRepoSnapshot;
begin
  Branch := MakeDiverged(Self);
  AssertTrue(FRepo.Open(FDir));
  Git(['checkout', '-q', 'topic']);
  AssertFalse(FRepo.RebaseOnto(Branch, Conflicts));
  AssertTrue('conflicts', Conflicts);
  { Stopped: HEAD is detached, the snapshot names the rebased branch. }
  AssertTrue(FRepo.Snapshot(Snap));
  AssertTrue('detached', Snap.Detached);
  AssertEquals(FRepo.CommitId('HEAD'), Snap.Head);
  AssertEquals('rebasing', Snap.Operation);
  AssertEquals('topic', Snap.RebaseBranch);
  AssertTrue(FRepo.ResolveConflict('a.txt', csMine));
  AssertTrue(FRepo.MarkResolved('del.txt'));
  Git(['checkout', '-q', Branch]);
  WriteFile('b.txt', 'on main'#10);
  Commit('on main');
  Head := Trim(Git(['rev-parse', 'HEAD']));
  AssertTrue(FRepo.Snapshot(Snap));
  AssertFalse('detached', Snap.Detached);
  AssertEquals(Branch, Snap.Branch);
  AssertEquals('rebasing', Snap.Operation);
  AssertEquals('topic', Snap.RebaseBranch);
  AssertTrue(FRepo.Error, FRepo.QuitOperation);
  AssertEquals('', FRepo.Operation);
  AssertEquals(Branch, FRepo.Branch);
  AssertEquals(Head, Trim(Git(['rev-parse', 'HEAD'])));
  AssertEquals('on main', Trim(Git(['log', '-1', '--format=%s', 'HEAD'])));
  AssertEquals('topic', Trim(Git(['log', '-1', '--format=%s', 'topic'])));
  AssertFalse(FRepo.QuitOperation);
end;

{ The commits after the first, replayed in another order: the fourth
  squashed into the third with the messages joined, then the second
  with another message. }
{ A commit made after the list was read (from the terminal while the
  dialog was open) is in none of its lines: git refuses rather than
  drop it, and the branch is as it was. }
procedure TGitRepoTest.TestRebaseInteractiveMissing;
var
  First, Late: string;
  Steps: TGittanRebaseSteps;
  Merges, Conflicts, Stopped: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  First := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('b.txt', 'b'#10);
  Commit('second');
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.Error, FRepo.RebaseSteps(First, Steps, Merges));
  AssertEquals(1, Length(Steps));
  WriteFile('c.txt', 'c'#10);
  Commit('late');
  Late := Trim(Git(['rev-parse', 'HEAD']));
  AssertFalse('refused', FRepo.RebaseInteractive(First, Steps, Conflicts, Stopped));
  AssertTrue(FRepo.Error, Pos('nothing was rebased', FRepo.Error) > 0);
  AssertFalse(Conflicts);
  AssertFalse(Stopped);
  AssertEquals('no rebase left begun', '', FRepo.Operation);
  AssertEquals('the late commit kept', Late, Trim(Git(['rev-parse', 'HEAD'])));
end;

procedure TGitRepoTest.TestRebaseInteractive;
var
  First, Main: string;
  Steps: TGittanRebaseSteps;
  Swap: TGittanRebaseStep;
  Merges, Conflicts, Stopped: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  First := Trim(Git(['rev-parse', 'HEAD']));
  Main := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  WriteFile('b.txt', 'b'#10);
  Commit('second');
  WriteFile('c.txt', 'c'#10);
  Commit('third'#10#10'third body');
  WriteFile('d.txt', 'd'#10);
  Commit('fourth');
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.Error, FRepo.RebaseSteps(First, Steps, Merges));
  AssertFalse('merges', Merges);
  AssertEquals(3, Length(Steps));
  AssertEquals('second', Steps[0].Subject);
  AssertEquals('third', Steps[1].Subject);
  AssertEquals('third body', Steps[1].Body);
  AssertEquals('third' + LineEnding + LineEnding + 'third body', Steps[1].Message);
  AssertEquals('fourth', Steps[2].Subject);
  AssertEquals('Gittan Test', Steps[2].Author);
  AssertFalse('pushed', Steps[0].Pushed);
  AssertTrue(Steps[0].Action = raPick);

  Steps[0].Action := raReword;
  Steps[0].Message := 'second, reworded';
  Steps[2].Action := raSquash;
  Swap := Steps[0];
  Steps[0] := Steps[1];
  Steps[1] := Steps[2];
  Steps[2] := Swap;
  AssertTrue(FRepo.Error, FRepo.RebaseInteractive(First, Steps, Conflicts, Stopped));
  AssertFalse(Conflicts);
  AssertFalse(Stopped);
  AssertEquals('', FRepo.Operation);
  AssertEquals(Main, FRepo.Branch);
  AssertEquals('second, reworded|third|files', Trim(Git(['log', '--format=%s', '-n', '3'])).Replace(#10, '|'));
  AssertEquals('third'#10#10'third body'#10#10'fourth', Trim(Git(['log', '-1', '--format=%B',
    'HEAD~1'])));
  AssertEquals('c.txt d.txt', Trim(Git(['diff', '--name-only', 'HEAD~2', 'HEAD~1'])).Replace(#10, ' '));
  AssertEquals('b.txt', Trim(Git(['diff', '--name-only', 'HEAD~1', 'HEAD'])));
  AssertFalse('files left', DirectoryExists(IncludeTrailingPathDelimiter(FRepo.GitDir) +
    'gittan-rebase'));

  { A merge among the commits is reported. }
  Git(['checkout', '-q', '-b', 'side', First]);
  WriteFile('s.txt', 's'#10);
  Commit('side');
  Git(['checkout', '-q', Main]);
  Git(['merge', '-q', '--no-ff', '-m', 'merge side', 'side']);
  AssertTrue(FRepo.Error, FRepo.RebaseSteps(First, Steps, Merges));
  AssertTrue('merges', Merges);
  AssertEquals(4, Length(Steps));
end;

{ The commit menu's Reword and Drop: a rebase onto the commit's parent
  with only that commit changed, the newest one too, uncommitted
  changes kept. }
procedure TGitRepoTest.TestRebaseOneCommit;
var
  First, Second: string;
  Steps: TGittanRebaseSteps;
  Merges, Conflicts, Stopped: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  First := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('b.txt', 'b'#10);
  Commit('second');
  Second := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('c.txt', 'c'#10);
  Commit('third');
  WriteFile('a.txt', 'dirty'#10);
  AssertTrue(FRepo.Open(FDir));

  AssertTrue(FRepo.Error, FRepo.RebaseSteps(Second + '^', Steps, Merges));
  AssertEquals(2, Length(Steps));
  Steps[0].Action := raReword;
  Steps[0].Message := 'second, reworded';
  AssertTrue(FRepo.Error, FRepo.RebaseInteractive(Second + '^', Steps, Conflicts, Stopped));
  AssertEquals('third|second, reworded', Trim(Git(['log', '--format=%s', '-n', '2'])).Replace(#10, '|'));
  AssertEquals('dirty kept', 'a.txt', Trim(Git(['diff', '--name-only'])));

  { The newest commit alone. }
  AssertTrue(FRepo.Error, FRepo.RebaseSteps('HEAD^', Steps, Merges));
  AssertEquals(1, Length(Steps));
  Steps[0].Action := raReword;
  Steps[0].Message := 'third, reworded';
  AssertTrue(FRepo.Error, FRepo.RebaseInteractive('HEAD^', Steps, Conflicts, Stopped));
  AssertEquals('third, reworded', Trim(Git(['log', '-1', '--format=%s'])));

  AssertTrue(FRepo.Error, FRepo.RebaseSteps('HEAD^', Steps, Merges));
  Steps[0].Action := raDrop;
  AssertTrue(FRepo.Error, FRepo.RebaseInteractive('HEAD^', Steps, Conflicts, Stopped));
  AssertFalse(Conflicts);
  AssertEquals('second, reworded', Trim(Git(['log', '-1', '--format=%s'])));
  AssertFalse(FileExists(FDir + PathDelim + 'c.txt'));
  AssertEquals('dirty kept', 'a.txt', Trim(Git(['diff', '--name-only'])));
  AssertEquals(First, Trim(Git(['rev-parse', 'HEAD^'])));
end;

{ A fixup! commit, named as Fixup with the Ticked Files names it,
  folds into the commit it names through AutosquashSteps and the
  rebase. }
procedure TGitRepoTest.TestRebaseInteractiveFixup;
var
  First: string;
  Steps: TGittanRebaseSteps;
  Merges, Conflicts, Stopped: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  First := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('b.txt', 'b'#10);
  Commit('second');
  WriteFile('c.txt', 'c'#10);
  Commit('third');
  WriteFile('b.txt', 'b2'#10);
  Commit('fixup! second');
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.Error, FRepo.RebaseSteps(First, Steps, Merges));
  AssertEquals(3, Length(Steps));
  AutosquashSteps(Steps);
  AssertEquals('second', Steps[0].Subject);
  AssertEquals('fixup! second', Steps[1].Subject);
  AssertTrue(Steps[1].Action = raFixup);
  AssertEquals('third', Steps[2].Subject);
  AssertTrue(FRepo.Error, FRepo.RebaseInteractive(First, Steps, Conflicts, Stopped));
  AssertFalse(Conflicts);
  AssertFalse(Stopped);
  AssertEquals('third|second|files', Trim(Git(['log', '--format=%s', '-n', '3'])).Replace(#10, '|'));
  AssertEquals('b2', Trim(Git(['show', 'HEAD~1:b.txt'])));
  AssertEquals('b.txt', Trim(Git(['diff', '--name-only', 'HEAD~2', 'HEAD~1'])));
end;

{ An edit stops the rebase after the commit, with nothing in conflict;
  the Commit section's Continue amends what is changed into it. }
procedure TGitRepoTest.TestRebaseInteractiveEdit;
var
  First: string;
  Steps: TGittanRebaseSteps;
  Merges, Conflicts, Stopped: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  First := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('b.txt', 'b'#10);
  Commit('second');
  WriteFile('c.txt', 'c'#10);
  Commit('third');
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.Error, FRepo.RebaseSteps(First, Steps, Merges));
  Steps[0].Action := raEdit;
  AssertFalse(FRepo.RebaseInteractive(First, Steps, Conflicts, Stopped));
  AssertTrue('stopped', Stopped);
  AssertFalse('conflicts', Conflicts);
  AssertEquals('rebasing', FRepo.Operation);
  AssertEquals(Steps[0].Hash, FRepo.RebaseStoppedAt);
  WriteFile('b.txt', 'edited'#10);
  AssertEquals('an edit stop takes them unasked', 0, Length(FRepo.ContinueExtras));
  AssertTrue(FRepo.Error, FRepo.ContinueOperation);
  AssertEquals('', FRepo.Operation);
  AssertEquals('', FRepo.RebaseStoppedAt);
  AssertEquals('third|second|files', Trim(Git(['log', '--format=%s', '-n', '3'])).Replace(#10, '|'));
  AssertEquals('edited', Trim(Git(['show', 'HEAD~1:b.txt'])));
  AssertFalse('files left', DirectoryExists(IncludeTrailingPathDelimiter(FRepo.GitDir) +
    'gittan-rebase'));
end;

{ Two commits to the same lines in the other order clash; the abort
  puts the branch back. }
procedure TGitRepoTest.TestRebaseInteractiveConflicts;
var
  First, Head: string;
  Steps: TGittanRebaseSteps;
  Swap: TGittanRebaseStep;
  Merges, Conflicts, Stopped: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  First := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('a.txt', 'second'#10);
  Commit('second');
  WriteFile('a.txt', 'third'#10);
  Commit('third');
  Head := Trim(Git(['rev-parse', 'HEAD']));
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.Error, FRepo.RebaseSteps(First, Steps, Merges));
  Swap := Steps[0];
  Steps[0] := Steps[1];
  Steps[1] := Swap;
  AssertFalse(FRepo.RebaseInteractive(First, Steps, Conflicts, Stopped));
  AssertTrue('conflicts', Conflicts);
  AssertFalse('stopped', Stopped);
  AssertEquals('rebasing', FRepo.Operation);
  AssertTrue(FRepo.Error, FRepo.AbortOperation);
  AssertEquals('', FRepo.Operation);
  AssertEquals(Head, Trim(Git(['rev-parse', 'HEAD'])));
  AssertFalse('files left', DirectoryExists(IncludeTrailingPathDelimiter(FRepo.GitDir) +
    'gittan-rebase'));
end;

procedure TGitRepoTest.TestCommitActions;
var
  First, Side, Main: string;
  Conflicts: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  First := Trim(Git(['rev-parse', 'HEAD']));
  Main := FRepo.Branch;
  AssertTrue(FRepo.IsBranchName('feature/x'));
  AssertFalse(FRepo.IsBranchName('bad..name'));
  AssertFalse(FRepo.IsBranchName(''));
  AssertTrue(FRepo.IsTagName('v1.2'));
  AssertTrue(FRepo.IsTagName('release/1'));
  AssertFalse(FRepo.IsTagName('bad..name'));
  AssertFalse(FRepo.IsTagName('ends.lock'));
  AssertFalse(FRepo.IsTagName(''));
  AssertFalse('a leading dash', FRepo.IsTagName('-release'));

  AssertTrue(FRepo.Error, FRepo.CreateBranch('side', First, False));
  AssertEquals('not switched', Main, FRepo.Branch);
  AssertFalse('taken', FRepo.CreateBranch('side', First, False));
  AssertFalse(FRepo.CreateBranch('bad..name', First, False));
  AssertTrue(FRepo.Error, FRepo.CreateTag('v1', First, ''));
  AssertEquals('commit', Trim(Git(['cat-file', '-t', 'v1'])));
  AssertTrue(FRepo.Error, FRepo.CreateTag('v2', First, 'Release two'));
  AssertEquals('annotated', 'tag', Trim(Git(['cat-file', '-t', 'v2'])));
  { A tag of a tree names no commit but is a ref all the same. }
  Git(['tag', 'tree-tag', First + '^{tree}']);
  AssertFalse(FRepo.HasCommit('refs/tags/tree-tag'));
  AssertTrue(FRepo.HasRef('refs/tags/tree-tag'));
  AssertFalse(FRepo.HasRef('refs/tags/none'));

  Git(['checkout', '-q', 'side']);
  WriteFile('b.txt', 'b'#10);
  Commit('side change');
  Side := Trim(Git(['rev-parse', 'HEAD']));
  Git(['checkout', '-q', Main]);
  AssertTrue(FRepo.IsAncestor(First, Side));
  AssertFalse(FRepo.IsAncestor(Side, 'HEAD'));

  AssertTrue(FRepo.Error, FRepo.CherryPick(Side, Conflicts));
  AssertFalse(Conflicts);
  AssertEquals('side change', Trim(Git(['log', '-1', '--format=%s'])));
  AssertTrue(FileExists(IncludeTrailingPathDelimiter(FDir) + 'b.txt'));
  AssertTrue(FRepo.Error, FRepo.RevertCommit('HEAD', Conflicts));
  AssertFalse(FileExists(IncludeTrailingPathDelimiter(FDir) + 'b.txt'));
  AssertTrue(Pos('Revert', Git(['log', '-1', '--format=%s'])) = 1);

  AssertTrue(FRepo.Error, FRepo.Reset(First, rmSoft));
  AssertEquals(First, Trim(Git(['rev-parse', 'HEAD'])));
  AssertTrue(FRepo.Error, FRepo.MergeRef('side', Conflicts));
  AssertEquals('a fast-forward', Side, Trim(Git(['rev-parse', 'HEAD'])));
  WriteFile('a.txt', 'local'#10);
  AssertTrue(FRepo.Error, FRepo.Reset(First, rmMixed));
  AssertEquals('local'#10, FileText(IncludeTrailingPathDelimiter(FDir) + 'a.txt'));
  AssertTrue(FileExists(IncludeTrailingPathDelimiter(FDir) + 'b.txt'));
  AssertTrue(FRepo.Error, FRepo.Reset(First, rmHard));
  { The mixed reset left b.txt untracked, and a hard one keeps those. }
  AssertEquals('?? b.txt'#0, Git(['status', '--porcelain', '-z']));
  AssertEquals('one'#10'two'#10'three'#10, FileText(IncludeTrailingPathDelimiter(FDir) + 'a.txt'));

  AssertFalse('the switch would overwrite b.txt', FRepo.CreateBranch('new', Side, True));
  AssertFalse('nor is the branch made', FRepo.HasCommit('refs/heads/new'));
  DeleteFile(IncludeTrailingPathDelimiter(FDir) + 'b.txt');
  AssertTrue(FRepo.Error, FRepo.CreateBranch('new', Side, True));
  AssertEquals('new', FRepo.Branch);
  AssertEquals(Side, Trim(Git(['rev-parse', 'HEAD'])));
end;

{ A cherry-pick or merge that stops with conflicts says so, and leaves
  git in the middle of it. }
procedure TGitRepoTest.TestCommitActionConflicts;
var
  Conflicts: boolean;
begin
  MakeDiverged(Self);
  AssertTrue(FRepo.Open(FDir));
  AssertFalse(FRepo.CherryPick('topic', Conflicts));
  AssertTrue(FRepo.Error, Conflicts);
  AssertTrue(FRepo.Error <> '');
  AssertEquals('cherry-picking', FRepo.Operation);
  AssertTrue(FRepo.AbortOperation);
  AssertFalse(FRepo.MergeRef('topic', Conflicts));
  AssertTrue(Conflicts);
  AssertEquals('merging', FRepo.Operation);
  AssertTrue(FRepo.AbortOperation);
  AssertFalse('no such commit', FRepo.CherryPick('nothing', Conflicts));
  AssertFalse(Conflicts);
end;

{ The ways to merge: a branch with no commits of its own can move
  forward, or take a merge commit anyway; a squash stages the changes
  with git's message and no commit; a diverged branch cannot fast-forward
  and a squash of it stops on the conflicts as a merge does. }
{ The branch moves forward to the ref with the work tree's changes kept,
  and git refuses once the branch has a commit of its own. }
procedure TGitRepoTest.TestFastForward;
var
  Main, Side: string;
  Conflicts: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Main := FRepo.Branch;
  Git(['checkout', '-q', '-b', 'side']);
  WriteFile('b.txt', 'b'#10);
  Commit('side one');
  Side := Trim(Git(['rev-parse', 'HEAD']));
  Git(['checkout', '-q', Main]);

  WriteFile('a.txt', 'edited'#10);
  AssertTrue(FRepo.Error, FRepo.FastForward('side', Conflicts));
  AssertFalse(Conflicts);
  AssertEquals(Main, FRepo.Branch);
  AssertEquals('moved to side', Side, Trim(Git(['rev-parse', 'HEAD'])));
  AssertEquals('the local change came back', 'edited'#10,
    FileText(IncludeTrailingPathDelimiter(FDir) + 'a.txt'));
  AssertEquals('no stash left', '', Trim(Git(['stash', 'list'])));

  Git(['checkout', '-q', '-b', 'apart', 'HEAD~1']);
  Git(['checkout', '-q', 'a.txt']);
  WriteFile('d.txt', 'd'#10);
  Commit('apart');
  AssertFalse('gone apart', FRepo.FastForward('side', Conflicts));
  AssertFalse(Conflicts);
  AssertTrue('git says why', FRepo.Error <> '');
end;

procedure TGitRepoTest.TestMergeWays;
var
  Main, First, Side: string;
  Count: integer;
  Forward, Conflicts: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Main := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  First := Trim(Git(['rev-parse', 'HEAD']));
  Git(['checkout', '-q', '-b', 'side']);
  WriteFile('b.txt', 'b'#10);
  Commit('side one');
  WriteFile('c.txt', 'c'#10);
  Commit('side two');
  Side := Trim(Git(['rev-parse', 'HEAD']));
  Git(['checkout', '-q', Main]);

  AssertTrue(FRepo.Error, FRepo.CommitsToMerge('side', Count, Forward));
  AssertEquals(2, Count);
  AssertTrue('nothing of its own', Forward);
  AssertTrue(FRepo.Error, FRepo.CommitsToMerge('HEAD', Count, Forward));
  AssertEquals('already in', 0, Count);
  AssertFalse(Forward);
  AssertFalse(FRepo.CommitsToMerge('no-such-branch', Count, Forward));
  AssertTrue('git''s own reason: ' + FRepo.Error, Trim(FRepo.Error) <> '');

  AssertTrue(FRepo.Error, FRepo.MergeRef('side', Conflicts, mwMergeCommit));
  AssertEquals('two parents', First + ' ' + Side, Trim(Git(['log', '-1', '--format=%P'])));
  AssertTrue(FRepo.Reset(First, rmHard));

  AssertTrue(FRepo.Error, FRepo.MergeRef('side', Conflicts, mwFastForward));
  AssertEquals(Side, Trim(Git(['rev-parse', 'HEAD'])));
  AssertTrue(FRepo.Reset(First, rmHard));

  AssertFalse(FRepo.SquashPending);
  AssertTrue(FRepo.Error, FRepo.MergeRef('side', Conflicts, mwSquash));
  AssertEquals('no commit', First, Trim(Git(['rev-parse', 'HEAD'])));
  AssertEquals('', FRepo.Operation);
  AssertTrue(FRepo.SquashPending);
  AssertEquals('A  b.txt'#0'A  c.txt'#0, Git(['status', '--porcelain', '-z']));
  AssertTrue(FRepo.MergeMessage, Pos('Squashed commit of the following:', FRepo.MergeMessage) = 1);
  AssertTrue(FRepo.MergeMessage, Pos('side two', FRepo.MergeMessage) > 0);
  Git(['commit', '-q', '-m', 'squashed']);
  AssertFalse('the commit took it', FRepo.SquashPending);
  AssertEquals('', FRepo.MergeMessage);
  AssertTrue(FRepo.Reset(First, rmHard));

  { Its changes discarded one by one leave git's file and no squash;
    giving it up takes the changes back. }
  AssertTrue(FRepo.Error, FRepo.MergeRef('side', Conflicts, mwSquash));
  Git(['rm', '-q', '-f', 'b.txt', 'c.txt']);
  AssertFalse('nothing staged', FRepo.SquashPending);
  AssertTrue('git''s file is left to git', FileExists(IncludeTrailingPathDelimiter(FDir) +
    SetDirSeparators('.git/SQUASH_MSG')));
  { So work staged later is not taken for the squash. }
  WriteFile('later.txt', 'later'#10);
  Git(['add', 'later.txt']);
  AssertFalse('staged since', FRepo.SquashPending);
  AssertEquals('', FRepo.MergeMessage);
  Git(['rm', '-q', '-f', 'later.txt']);
  AssertFalse(FRepo.AbortOperation);
  AssertTrue(FRepo.Error, FRepo.MergeRef('side', Conflicts, mwSquash));
  AssertTrue(FRepo.Error, FRepo.AbortOperation);
  AssertFalse(FRepo.SquashPending);
  AssertEquals('', Git(['status', '--porcelain', '-z']));

  WriteFile('b.txt', 'main'#10);
  Commit('main b');
  AssertTrue(FRepo.Error, FRepo.CommitsToMerge('side', Count, Forward));
  AssertEquals(2, Count);
  AssertFalse('diverged', Forward);
  AssertFalse('cannot fast-forward', FRepo.MergeRef('side', Conflicts, mwFastForward));
  AssertFalse(Conflicts);
  AssertTrue(FRepo.Error <> '');
  AssertFalse(FRepo.MergeRef('side', Conflicts, mwSquash));
  AssertTrue('a squash stops on conflicts too', Conflicts);
  AssertEquals('', FRepo.Operation);
  AssertTrue('pending with its conflicts', FRepo.SquashPending);
  AssertTrue(FRepo.Error, FRepo.AbortOperation);
  AssertEquals('given up', '', Git(['status', '--porcelain', '-z']));
  AssertEquals('main'#10, Git(['show', 'HEAD:b.txt']));
end;

{ Co-authored-by trailers go in a paragraph of their own, or join a
  trailer block the message ends with; one already there is not
  repeated. RecentAuthors lists each author once, the latest first. }
procedure TGitRepoTest.TestCoAuthors;
var
  Authors: TStringArray;
  Id: string;
  Paths: TStringList;
begin
  AssertEquals('', WithCoAuthors('', []));
  AssertEquals('Subject', WithCoAuthors('Subject'#10#10, []));
  AssertEquals('Subject'#10#10'Co-authored-by: Ada <ada@example.invalid>',
    WithCoAuthors('Subject'#10, ['Ada <ada@example.invalid>']));
  AssertEquals('Subject'#10#10'Body here.'#10#10'Co-authored-by: Ada <ada@example.invalid>'#10 +
    'Co-authored-by: Bo <bo@example.invalid>',
    WithCoAuthors('Subject'#10#10'Body here.', ['Ada <ada@example.invalid>', ' Bo <bo@example.invalid>']));
  AssertEquals('a CRLF message, its trailer found',
    'Subject'#10#10'Co-authored-by: Ada <ada@example.invalid>',
    WithCoAuthors('Subject'#13#10#13#10'Co-authored-by: Ada <ada@example.invalid>'#13#10,
    ['Ada <ada@example.invalid>']));
  AssertEquals('joins the trailers',
    'Subject'#10#10'Body.'#10#10'Fixes: #1'#10'Co-authored-by: Ada <ada@example.invalid>',
    WithCoAuthors('Subject'#10#10'Body.'#10#10'Fixes: #1', ['Ada <ada@example.invalid>']));
  AssertEquals('a subject with a colon is no trailer block',
    'Fix: the thing'#10#10'Co-authored-by: Ada <ada@example.invalid>',
    WithCoAuthors('Fix: the thing', ['Ada <ada@example.invalid>']));
  AssertEquals('not twice',
    'Subject'#10#10'Co-authored-by: Ada <ada@example.invalid>',
    WithCoAuthors('Subject'#10#10'Co-authored-by: Ada <ada@example.invalid>', ['Ada <ada@example.invalid>']));
  AssertEquals('the line in the body is no trailer',
    'Subject'#10#10'Co-authored-by: Ada <ada@example.invalid>'#10#10'More.'#10#10 +
    'Co-authored-by: Ada <ada@example.invalid>',
    WithCoAuthors('Subject'#10#10'Co-authored-by: Ada <ada@example.invalid>'#10#10'More.',
    ['Ada <ada@example.invalid>']));
  AssertEquals('not twice when asked twice',
    'Subject'#10#10'Co-authored-by: Ada <ada@example.invalid>',
    WithCoAuthors('Subject', ['Ada <ada@example.invalid>', 'Ada <ada@example.invalid>']));

  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  WriteFile('x.txt', 'x'#10);
  Git(['add', 'x.txt']);
  Git(['-c', 'user.name=Ada', '-c', 'user.email=ada@example.invalid', 'commit', '-q', '-m', 'by ada']);
  WriteFile('x.txt', 'y'#10);
  Git(['add', 'x.txt']);
  Git(['commit', '-q', '-m', 'by test']);
  AssertTrue(FRepo.Open(FDir));
  Authors := FRepo.RecentAuthors;
  AssertTrue('at least two', Length(Authors) >= 2);
  AssertEquals('Gittan Test <test@example.invalid>', Authors[0]);
  AssertEquals('Ada <ada@example.invalid>', Authors[1]);
  AssertEquals('one of each', 1, Length(FRepo.RecentAuthors(1)));
  WriteFile('x.txt', 'z'#10);
  Paths := TStringList.Create;
  try
    Paths.Add('x.txt');
    AssertTrue(FRepo.Error, FRepo.Commit(WithCoAuthors('with ada', ['Ada <ada@example.invalid>']),
      Paths, False, Id, nil, [coSignOff]));
  finally
    Paths.Free;
  end;
  AssertEquals('the sign-off joins the block',
    'with ada'#10#10'Co-authored-by: Ada <ada@example.invalid>'#10 +
    'Signed-off-by: Gittan Test <test@example.invalid>',
    Trim(Git(['log', '-1', '--format=%B'])));
end;

{ Files taken out of the current branch into a new one: the commit is
  there, HEAD is back, and the other changes are as they were. }
procedure TGitRepoTest.TestMoveToBranch;
var
  Paths: TStringList;
  Parts, Rest: TGittanCommitParts;
  Head, Id, Text, Hook: string;
  Back: boolean;
  Code: integer;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Git(['switch', '-c', 'work']);
  Head := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('a.txt', 'ONE'#10'two'#10'THREE'#10);
  WriteFile('staged.txt', 'staged'#10);
  Git(['add', 'staged.txt']);
  WriteFile('new.txt', 'new'#10);
  WriteFile('other.txt', 'other'#10);
  Paths := TStringList.Create;
  try
    Paths.Add('new.txt');
    AssertFalse('a bad name', FRepo.MoveToBranch('bad..name', 'm', Paths, Id, Back));
    AssertFalse('a taken name', FRepo.MoveToBranch('work', 'm', Paths, Id, Back));
    AssertEquals('work', Trim(Git(['branch', '--show-current'])));

    { A whole file: committed on the new branch and gone from here. }
    AssertTrue(FRepo.Error, FRepo.MoveToBranch('side', 'new file', Paths, Id, Back));
    AssertTrue(FRepo.Error, Back);
    AssertEquals('work', Trim(Git(['branch', '--show-current'])));
    AssertEquals(Head, Trim(Git(['rev-parse', 'HEAD'])));
    AssertEquals(Id, Trim(Git(['rev-parse', 'side'])));
    AssertEquals(Head, Trim(Git(['rev-parse', 'side~1'])));
    AssertEquals('new'#10, Git(['show', 'side:new.txt']));
    AssertFalse(FileExists(IncludeTrailingPathDelimiter(FDir) + 'new.txt'));
    AssertEquals(' M a.txt'#0'M  staged.txt'#0'?? other.txt'#0,
      Git(['status', '--porcelain', '-z']));

    { A part of a file: the rest of its changes stays behind. }
    Parts := nil;
    SetLength(Parts, 1);
    Parts[0].Path := 'a.txt';
    Parts[0].Text := 'ONE'#10'two'#10'three'#10;
    Rest := nil;
    SetLength(Rest, 1);
    Rest[0].Path := 'a.txt';
    Rest[0].Text := 'one'#10'two'#10'THREE'#10;
    Paths.Clear;
    Paths.Add('a.txt');
    AssertTrue(FRepo.Error, FRepo.MoveToBranch('part', 'part', Paths, Id, Back, Parts, Rest));
    AssertTrue(FRepo.Error, Back);
    AssertEquals('work', Trim(Git(['branch', '--show-current'])));
    AssertEquals('ONE'#10'two'#10'three'#10, Git(['show', 'part:a.txt']));
    AssertEquals('one'#10'two'#10'THREE'#10, ReadFileBytes(IncludeTrailingPathDelimiter(FDir) + 'a.txt'));
    AssertEquals(' M a.txt'#0'M  staged.txt'#0'?? other.txt'#0,
      Git(['status', '--porcelain', '-z']));

    { A file with changes left out that HEAD lacks is refused before
      anything is done. }
    Parts[0].Path := 'other.txt';
    Rest[0].Path := 'other.txt';
    Paths.Clear;
    Paths.Add('other.txt');
    AssertFalse(FRepo.MoveToBranch('newpart', 'newpart', Paths, Id, Back, Parts, Rest));
    AssertTrue(FRepo.Error, Pos('other.txt has changes left out', FRepo.Error) = 1);
    AssertFalse(Back);
    AssertEquals('work', Trim(Git(['branch', '--show-current'])));
    AssertFalse(FRepo.HasCommit('refs/heads/newpart'));
    AssertEquals(' M a.txt'#0'M  staged.txt'#0'?? other.txt'#0,
      Git(['status', '--porcelain', '-z']));
    Paths.Clear;
    Paths.Add('a.txt');

    { A commit the hook refuses leaves no branch and HEAD where it was. }
    WriteFile('.git/hooks/pre-commit',
      '#!/bin/sh'#10'echo "hook says no" >&2'#10'exit 1'#10);
    Hook := IncludeTrailingPathDelimiter(FDir) + SetDirSeparators('.git/hooks/pre-commit');
    {$ifdef UNIX}
    RunCommandIndir(FDir, 'chmod', ['+x', Hook], Text, Code, []);
    {$endif}
    AssertFalse(FRepo.MoveToBranch('blocked', 'blocked', Paths, Id, Back));
    AssertTrue(FRepo.Error, Pos('hook says no', FRepo.Error) > 0);
    AssertEquals('work', Trim(Git(['branch', '--show-current'])));
    AssertFalse(FRepo.HasCommit('refs/heads/blocked'));
    AssertEquals(' M a.txt'#0'M  staged.txt'#0'?? other.txt'#0,
      Git(['status', '--porcelain', '-z']));
    DeleteFile(Hook);

    {$ifdef UNIX}
    { A commit written but not as asked (another made on top of it by a
      post-commit hook): kept, with HEAD on the new branch. }
    WriteFile('.git/hooks/post-commit',
      '#!/bin/sh'#10'[ -f .git/once ] && exit 0'#10'touch .git/once'#10 +
      'git commit -q --allow-empty -m other'#10);
    Hook := IncludeTrailingPathDelimiter(FDir) + SetDirSeparators('.git/hooks/post-commit');
    RunCommandIndir(FDir, 'chmod', ['+x', Hook], Text, Code, []);
    Git(['stash', '-u']);
    WriteFile('a.txt', 'kept'#10);
    { Through the temporary index, which a part takes. }
    Parts[0].Path := 'a.txt';
    Parts[0].Text := 'kept'#10;
    AssertFalse('kept fails', FRepo.MoveToBranch('kept', 'kept', Paths, Id, Back, Parts));
    AssertTrue(FRepo.Error, Pos('The commit is kept on kept', FRepo.Error) > 0);
    AssertFalse('not back', Back);
    AssertEquals('kept', Trim(Git(['branch', '--show-current'])));
    AssertEquals('kept'#10, Git(['show', 'kept~1:a.txt']));
    AssertEquals('kept', Trim(Git(['log', '-1', '--format=%s', 'kept~1'])));
    DeleteFile(Hook);
    Git(['switch', '-q', 'work']);
    Git(['stash', 'pop', '-q']);
    {$endif}

    { From a detached HEAD it goes back to the commit. }
    Git(['stash', '-u']);
    Git(['switch', '--detach', 'HEAD']);
    WriteFile('a.txt', 'changed'#10);
    AssertTrue(FRepo.Error, FRepo.MoveToBranch('loose', 'loose', Paths, Id, Back));
    AssertTrue(FRepo.Error, Back);
    AssertEquals('', Trim(Git(['branch', '--show-current'])));
    AssertEquals(Head, Trim(Git(['rev-parse', 'HEAD'])));
    AssertEquals('changed'#10, Git(['show', 'loose:a.txt']));
    AssertEquals('', Git(['status', '--porcelain', '-z']));
  finally
    Paths.Free;
  end;
end;

{ A branch that shares its name with a tag: symbolic-ref --short gave
  heads/<name>, which git switch refused, so every move stayed on the new
  branch. A file git rm --cached took out and left on disk is refused
  before anything is done, since git would refuse the switch back. }
procedure TGitRepoTest.TestMoveToBranchEdges;
var
  Paths: TStringList;
  Id, Main: string;
  Back: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Main := Trim(Git(['branch', '--show-current']));
  Git(['tag', Main]);
  AssertEquals('the branch, not heads/', Main, FRepo.Branch);
  WriteFile('a.txt', 'moved'#10);
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    AssertTrue(FRepo.Error, FRepo.MoveToBranch('side', 'side', Paths, Id, Back));
    AssertTrue('back on it: ' + FRepo.Error, Back);
    AssertEquals(Main, Trim(Git(['branch', '--show-current'])));
    AssertEquals('moved'#10, Git(['show', 'side:a.txt']));

    Git(['rm', '--cached', '-q', 'del.txt']);
    Paths.Clear;
    Paths.Add('del.txt');
    AssertFalse(FRepo.MoveToBranch('gone', 'gone', Paths, Id, Back));
    AssertTrue(FRepo.Error, Pos('no longer tracked', FRepo.Error) > 0);
    AssertFalse('no branch made', FRepo.HasCommit('refs/heads/gone'));
    AssertEquals(Main, Trim(Git(['branch', '--show-current'])));
    AssertTrue('the file kept', FileExists(IncludeTrailingPathDelimiter(FDir) + 'del.txt'));
  finally
    Paths.Free;
  end;
end;

procedure TGitRepoTest.TestBranchManagement;
var
  Remote, Main, R, B: string;
  Code: integer;
  NotMerged, Rejected: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Main := FRepo.Branch;
  Remote := FDir + '-remote';
  RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], R, Code,
    [poStderrToOutPut]);
  try
    Git(['remote', 'add', 'origin', Remote]);
    { A remote's name may have a slash of its own. }
    Git(['remote', 'add', 'team/fork', Remote]);
    AssertTrue(FRepo.SplitRemoteRef('origin/feature/x', R, B));
    AssertEquals('origin', R);
    AssertEquals('feature/x', B);
    AssertTrue(FRepo.SplitRemoteRef('team/fork/y', R, B));
    AssertEquals('team/fork', R);
    AssertEquals('y', B);
    AssertFalse(FRepo.SplitRemoteRef('nowhere/z', R, B));
    Git(['remote', 'remove', 'team/fork']);

    AssertTrue(FRepo.CreateBranch('work', 'HEAD', True));
    AssertTrue(FRepo.Push(Rejected));
    AssertEquals('origin/work', FRepo.Upstream('work'));
    AssertEquals('', FRepo.Upstream(Main));
    AssertTrue(FRepo.Error, FRepo.RenameBranch('work', 'job'));
    AssertEquals('job', FRepo.Branch);
    AssertEquals('the upstream goes along', 'origin/work', FRepo.Upstream('job'));
    AssertFalse(FRepo.RenameBranch('job', 'bad..name'));

    WriteFile('a.txt', 'only on job'#10);
    Commit('only on job');
    Git(['checkout', '-q', Main]);
    AssertFalse(FRepo.DeleteBranch('job', False, NotMerged));
    AssertTrue(FRepo.Error, NotMerged);
    AssertTrue(FRepo.Error, FRepo.DeleteBranch('job', True, NotMerged));
    AssertFalse(FRepo.HasCommit('refs/heads/job'));
    AssertFalse('the current one', FRepo.DeleteBranch(Main, True, NotMerged));
    AssertFalse(NotMerged);

    AssertTrue(FRepo.HasCommit('refs/remotes/origin/work'));
    { A tag of the same name on the remote makes the bare name
      ambiguous. }
    Git(['tag', 'work']);
    Git(['push', '-q', 'origin', 'refs/tags/work']);
    AssertTrue(FRepo.Error, FRepo.DeleteRemoteBranch('origin/work'));
    AssertFalse(FRepo.HasCommit('refs/remotes/origin/work'));
    RunCommandIndir(Remote, 'git', ['rev-parse', '--verify', '-q', 'refs/heads/work'], R,
      Code, []);
    AssertTrue('gone from the remote', Code <> 0);
    AssertFalse(FRepo.DeleteRemoteBranch('nowhere/work'));
  finally
    RemoveTree(Remote);
  end;
end;

{ A remote branch picked from the list becomes a local branch tracking
  that very ref: with two remotes that both have feature, the name
  alone is refused by git (or goes to checkout.defaultRemote), the ref
  is not. A remote with a slash in its name gives the right branch
  name. The remote-tracking refs are set by hand, no remote is
  reached. }
procedure TGitRepoTest.TestSwitchTrack;
var
  First, Second: string;
  Remotes: TStringList;
  Remote: string;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  WriteFile('a.txt', 'second'#10);
  Commit('second');
  AssertTrue(FRepo.Open(FDir));
  First := Trim(Git(['rev-parse', 'HEAD~1']));
  Second := Trim(Git(['rev-parse', 'HEAD']));
  Git(['remote', 'add', 'origin', 'https://example.invalid/a.git']);
  Git(['remote', 'add', 'upstream', 'https://example.invalid/b.git']);
  Git(['remote', 'add', 'team/x', 'https://example.invalid/c.git']);
  Git(['update-ref', 'refs/remotes/origin/feature', Second]);
  Git(['update-ref', 'refs/remotes/upstream/feature', First]);
  Git(['update-ref', 'refs/remotes/team/x/topic/one', First]);
  Git(['config', 'checkout.defaultRemote', 'origin']);
  { A tag of the same name is passed over. }
  Git(['tag', 'upstream/feature', Second]);

  AssertTrue(FRepo.Error, FRepo.Switch('feature', False, False, 'upstream/feature'));
  AssertEquals('feature', FRepo.Branch);
  AssertEquals('the picked remote''s commit', First, Trim(Git(['rev-parse', 'HEAD'])));
  AssertEquals('tracks the picked remote', 'upstream', Trim(Git(['config', 'branch.feature.remote'])));
  AssertEquals('refs/heads/feature', Trim(Git(['config', 'branch.feature.merge'])));

  Remotes := TStringList.Create;
  try
    AssertTrue(FRepo.Remotes(Remotes));
    AssertEquals('topic/one', RemoteRefBranch('team/x/topic/one', Remotes, Remote));
    AssertEquals('team/x', Remote);
    AssertEquals('', RemoteRefBranch('elsewhere/topic', Remotes, Remote));
    AssertEquals('', Remote);
  finally
    Remotes.Free;
  end;
  AssertTrue(FRepo.Error, FRepo.Switch('topic/one', False, False, 'team/x/topic/one'));
  AssertEquals('topic/one', FRepo.Branch);
  AssertEquals('team/x/topic/one', FRepo.Upstream('topic/one'));
end;

{ The markers' length from .gitattributes, 7 without it. }
procedure TGitRepoTest.TestConflictMarkerSize;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  AssertEquals(7, FRepo.ConflictMarkerSize('a.txt'));
  WriteFile('.gitattributes', '*.txt conflict-marker-size=10'#10'odd.md conflict-marker-size=x'#10);
  AssertEquals(10, FRepo.ConflictMarkerSize('a.txt'));
  AssertEquals(10, FRepo.ConflictMarkerSize('dir sp/fil å.txt'));
  AssertEquals('not a number', 7, FRepo.ConflictMarkerSize('odd.md'));
  AssertEquals(7, FRepo.ConflictMarkerSize('other.md'));
end;

{ What Compare With takes: a commit or a range of commits, never a side
  git would read as an option. }
procedure TGitRepoTest.TestCompareRef;
begin
  MakeHistory;
  WriteFile('a.txt', 'second'#10);
  Commit('second');
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.IsCompareRef('HEAD~1'));
  AssertTrue(FRepo.IsCompareRef('HEAD~1..HEAD'));
  AssertTrue(FRepo.IsCompareRef('HEAD~1...HEAD'));
  AssertTrue('the other side is HEAD', FRepo.IsCompareRef('HEAD~1..'));
  AssertTrue(FRepo.IsCompareRef('..HEAD~1'));
  AssertFalse(FRepo.IsCompareRef(''));
  AssertFalse(FRepo.IsCompareRef('..'));
  AssertFalse(FRepo.IsCompareRef('no-such-ref'));
  AssertFalse(FRepo.IsCompareRef('HEAD..no-such-ref'));
  AssertFalse(FRepo.IsCompareRef('--output=' + FDir + '/out..HEAD'));
  AssertFalse(FRepo.IsCompareRef('HEAD..-p'));
  AssertFalse(FRepo.IsCompareRef('-p'));
  AssertFalse(FileExists(IncludeTrailingPathDelimiter(FDir) + 'out'));
end;

{ A switch the local changes block names the files; a stash clears the
  way, and --merge brings them along. }
procedure TGitRepoTest.TestSwitchBlocked;
var
  Main: string;
  Files: TStringList;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  Main := FRepo.Branch;
  Git(['checkout', '-q', '-b', 'other']);
  WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10);
  Commit('four');
  Git(['checkout', '-q', Main]);
  WriteFile('a.txt', 'zero'#10'one'#10'two'#10'three'#10);
  WriteFile('new.txt', 'untracked'#10);
  Files := TStringList.Create;
  try
    AssertFalse(FRepo.Switch('other'));
    AssertTrue(FRepo.Error, SwitchBlockedFiles(FRepo.Error, Files));
    AssertEquals('a.txt', Files.Text.Trim);
    AssertFalse(SwitchBlockedFiles('fatal: invalid reference: x', Files));

    AssertTrue(FRepo.Error, FRepo.Switch('other', True));
    AssertEquals('other', FRepo.Branch);
    AssertEquals('both changes', 'zero'#10'one'#10'two'#10'three'#10'four'#10,
      FileText(IncludeTrailingPathDelimiter(FDir) + 'a.txt'));

    Git(['checkout', '-q', '-f', Main]);
    WriteFile('a.txt', 'local'#10);
    AssertTrue(FRepo.Error, FRepo.Stash('before switching'));
    AssertEquals('', Git(['status', '--porcelain']));
    AssertTrue(Pos('before switching', Git(['stash', 'list'])) > 0);
    AssertTrue(FRepo.Switch('other'));
  finally
    Files.Free;
  end;
end;

{ Modified, staged, deleted, added, untracked and renamed files go back
  to HEAD; what was on disk comes back with RestoreReverted. }
{ A link is reverted and put back as the link it is: before, its target
  was saved and written back through the link the revert restored, so
  another file got the content and the link stayed as HEAD had it. A
  file HEAD has as a link is written back as a file, not through the
  link, and a dangling link or one to a folder is saved too. }
procedure TGitRepoTest.TestRevertLinks;
{$IFDEF UNIX}
var
  Paths, Saved: TStringList;
  Root: string;
  Info: Stat;
begin
  MakeHistory;
  Root := IncludeTrailingPathDelimiter(FDir);
  AssertEquals(0, fpSymlink('a.txt', PChar(Root + 'link')));
  AssertEquals(0, fpSymlink('a.txt', PChar(Root + 'l2')));
  Commit('links');
  WriteFile('b.txt', 'B'#10);
  Git(['add', 'b.txt']);
  Commit('b');
  AssertTrue(FRepo.Open(FDir));
  DeleteFile(Root + 'link');
  AssertEquals(0, fpSymlink('b.txt', PChar(Root + 'link')));
  DeleteFile(Root + 'l2');
  WriteFile('l2', 'mine'#10);
  AssertEquals(0, fpSymlink('nowhere', PChar(Root + 'dangle')));
  AssertEquals(0, fpSymlink('dir sp', PChar(Root + 'dirlink')));
  Paths := TStringList.Create;
  Saved := TStringList.Create;
  try
    Paths.Add('link');
    Paths.Add('l2');
    Paths.Add('dangle');
    Paths.Add('dirlink');
    AssertTrue(FRepo.Error, FRepo.RevertFiles(Paths, Saved));
    AssertEquals('every one saved', 4, Saved.Count);
    AssertEquals('as HEAD has it', 'a.txt', fpReadLink(Root + 'link'));
    AssertEquals('a link again', 'a.txt', fpReadLink(Root + 'l2'));
    AssertTrue('the dangling link gone', fpLstat(Root + 'dangle', Info) <> 0);
    AssertTrue('the folder link gone', fpLstat(Root + 'dirlink', Info) <> 0);
    AssertTrue('the folder kept', DirectoryExists(Root + 'dir sp'));

    AssertTrue(FRepo.Error, FRepo.RestoreReverted(Saved));
    AssertEquals('the link back', 'b.txt', fpReadLink(Root + 'link'));
    AssertEquals('nothing written through it', 'one'#10'two'#10'three'#10,
      FileText(Root + 'a.txt'));
    AssertEquals('B'#10, FileText(Root + 'b.txt'));
    AssertTrue('a file again', (fpLstat(Root + 'l2', Info) = 0) and
      not fpS_ISLNK(Info.st_mode));
    AssertEquals('mine'#10, FileText(Root + 'l2'));
    AssertEquals('nowhere', fpReadLink(Root + 'dangle'));
    AssertEquals('dir sp', fpReadLink(Root + 'dirlink'));
  finally
    Paths.Free;
    Saved.Free;
    { Before TearDown's RemoveTree, which would follow it. }
    fpUnlink(PChar(Root + 'dirlink'));
  end;
end;
{$ELSE}
begin
end;
{$ENDIF}

{ A lone CR is part of its line: TStrings.Text broke the line there, so
  the rows below it were counted one line too far down and Discard put a
  deleted line back one line low. }
{ A path is a file name, not a pattern: [ab].txt is not also a.txt, and
  an untracked n*.txt is new beside a tracked nx.txt. }
procedure TGitRepoTest.TestFileChangesLiteral;
var
  Lines: TStringList;
begin
  MakeHistory;
  WriteFile('[ab].txt', 'y'#10);
  WriteFile('nx.txt', 'x'#10);
  Commit('glob names');
  WriteFile('a.txt', 'changed'#10);
  WriteFile('[ab].txt', 'y2'#10);
  {$IFNDEF WINDOWS}
  WriteFile('n*.txt', 'n'#10);
  {$ENDIF}
  AssertTrue(FRepo.Open(FDir));
  Lines := TStringList.Create;
  try
    AssertTrue(FRepo.FileChanges('[ab].txt', Lines));
    AssertEquals('-y|+y2|', Joined(Lines));
    { Windows takes no * in a file name. }
    {$IFNDEF WINDOWS}
    AssertTrue(FRepo.FileChanges('n*.txt', Lines));
    AssertEquals('untracked, so new', '+n|', Joined(Lines));
    {$ENDIF}
  finally
    Lines.Free;
  end;
end;

{ UTF-16 is diffed as the text it is; a side made UTF-8 stays text, and
  text with a NUL in it only as plain text when asked. }
procedure TGitRepoTest.TestDecodedChanges;

  function Le16(const S: string): string;
  var
    i: integer;
  begin
    Result := #$FF#$FE;
    for i := 1 to Length(S) do
      Result := Result + S[i] + #0;
  end;

var
  Lines: TStringList;
  Enc, Id: string;
begin
  MakeHistory;
  WriteFile('w.txt', Le16('one'#13#10'two'#13#10));
  WriteFile('n.txt', 'x'#0'y'#10);
  WriteFile('u.txt', 'same'#10);
  Commit('wide');
  WriteFile('w.txt', Le16('one'#13#10'three'#13#10));
  WriteFile('n.txt', 'x'#0'z'#10);
  WriteFile('new.txt', Le16('fresh'));
  AssertTrue(FRepo.Open(FDir));
  Lines := TStringList.Create;
  try
    AssertTrue('wide: ' + FRepo.Error, FRepo.DecodedChanges('w.txt', False, Lines, Enc));
    AssertEquals('UTF-16LE', Enc);
    AssertEquals(' one|-two|+three|', Joined(Lines));
    AssertTrue('the CR is kept as for any CRLF file', HasCr(Lines, 0));
    AssertTrue('new: ' + FRepo.Error, FRepo.DecodedChanges('new.txt', False, Lines, Enc));
    AssertEquals('+fresh|', Joined(Lines));
    AssertTrue('no newline at the end', HasNoNewline(Lines, 0));
    AssertFalse('a NUL in UTF-8', FRepo.DecodedChanges('n.txt', False, Lines, Enc));
    AssertFalse('no wide side', FRepo.DecodedChanges('u.txt', False, Lines, Enc));
    AssertTrue('plain: ' + FRepo.Error, FRepo.DecodedChanges('n.txt', True, Lines, Enc));
    AssertEquals('UTF-8', Enc);
    AssertEquals('-x'#$E2#$90#$80'y|+x'#$E2#$90#$80'z|', Joined(Lines));
    { The user's own attributes apply to the temporary files too. }
    WriteFile('attributes', '* -diff'#10);
    SetTestVariable('GIT_CONFIG_COUNT', '1');
    SetTestVariable('GIT_CONFIG_KEY_0', 'core.attributesFile');
    SetTestVariable('GIT_CONFIG_VALUE_0', IncludeTrailingPathDelimiter(FDir) + 'attributes');
    try
      AssertTrue('attributes: ' + FRepo.Error, FRepo.DecodedChanges('w.txt', False, Lines, Enc));
    finally
      SetTestVariable('GIT_CONFIG_COUNT', '0');
    end;
    AssertEquals(' one|-two|+three|', Joined(Lines));
    AssertTrue('unchanged', FRepo.DecodedChanges('u.txt', True, Lines, Enc));
    AssertEquals(' same|', Joined(Lines));
    WriteFile('w.txt', 'one'#13#10'two'#13#10);
    AssertTrue('converted: ' + FRepo.Error, FRepo.DecodedChanges('w.txt', False, Lines, Enc));
    AssertEquals('converted', 'UTF-16LE → UTF-8', Enc);
    AssertEquals('the same text', ' one| two|', Joined(Lines));
    { Bytes that are no UTF-8 are not made into it. }
    WriteFile('w.txt', #$FF#10);
    AssertFalse('no encoding known', FRepo.DecodedChanges('w.txt', False, Lines, Enc));
    { A control character and the picture it is shown as are two texts. }
    WriteFile('w.txt', #$FF#$FE + 'a'#0#1#0#10#0);
    Commit('control');
    WriteFile('w.txt', #$FF#$FE + 'a'#0#1#$24#10#0);
    AssertTrue('control: ' + FRepo.Error, FRepo.DecodedChanges('w.txt', False, Lines, Enc));
    AssertEquals('-a'#$E2#$90#$81'|+a'#$E2#$90#$81'|', Joined(Lines));
    { Out of the index and still on the disk: deleted, to git. }
    Git(['rm', '-q', '--cached', 'w.txt']);
    AssertTrue('out of the index: ' + FRepo.Error, FRepo.DecodedChanges('w.txt', False,
      Lines, Enc));
    AssertEquals('-a'#$E2#$90#$81'|', Joined(Lines));
    Git(['reset', '-q']);
    { A link committed, and a file of text in its place. }
    WriteFile('target', 'w.txt');
    Id := Trim(Git(['hash-object', '-w', 'target']));
    Git(['update-index', '--add', '--cacheinfo', '120000,' + Id + ',link']);
    Git(['commit', '-q', '-m', 'link']);
    WriteFile('link', Le16('text'));
    AssertFalse('a link', FRepo.DecodedChanges('link', False, Lines, Enc));
    { A side git cannot read is no empty one. }
    Id := Trim(Git(['rev-parse', 'HEAD:w.txt']));
    Id := FDir + '/.git/objects/' + Copy(Id, 1, 2) + '/' + Copy(Id, 3, MaxInt);
    FileSetAttr(Id, 0);
    AssertTrue('the object gone', DeleteFile(Id));
    AssertFalse('a side not read', FRepo.DecodedChanges('w.txt', False, Lines, Enc));
  finally
    Lines.Free;
  end;
end;

{ A Git LFS object that goes between the look at its size and the read
  leaves the pointer, which is no text of the file. }
procedure TGitRepoTest.TestDecodedLfsGone;
{$ifdef unix}
const
  Oid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
var
  Lines: TStringList;
  Enc, Real, Old, Obj, Wrap: string;
begin
  MakeHistory;
  WriteFile('w.txt', 'version https://git-lfs.github.com/spec/v1'#10'oid sha256:' + Oid +
    #10'size 6'#10);
  Commit('pointer');
  WriteFile('w.txt', #$FF#$FE'a'#0'b'#0#10#0);
  AssertTrue(FRepo.Open(FDir));
  Obj := FRepo.LfsObjectFile(Oid);
  ForceDirectories(ExtractFileDir(Obj));
  Lines := TStringList.Create;
  try
    Lines.LineBreak := #10;
    Lines.Text := 'hello';
    Lines.SaveToFile(Obj);
    AssertTrue('there: ' + FRepo.Error, FRepo.DecodedChanges('w.txt', False, Lines, Enc));
    AssertEquals('-hello|+ab|', Joined(Lines));
    Real := FileSearch('git', GetEnvironmentVariable('PATH'));
    Wrap := IncludeTrailingPathDelimiter(FDir) + 'gitwrap';
    Lines.Clear;
    Lines.Add('#!/bin/sh');
    { The first reads the pointer for the size. }
    Lines.Add('case " $* " in *" cat-file blob "*)');
    Lines.Add('  if [ -e "' + Wrap + '-asked" ]; then rm -f "' + Obj + '"; fi');
    Lines.Add('  touch "' + Wrap + '-asked" ;;');
    Lines.Add('esac');
    Lines.Add('exec "' + Real + '" "$@"');
    Lines.SaveToFile(Wrap);
    AssertEquals(0, FpChmod(Wrap, &755));
    Old := GitExe;
    SetGitExe(Wrap);
    try
      AssertFalse('gone', FRepo.DecodedChanges('w.txt', False, Lines, Enc));
    finally
      SetGitExe(Old);
    end;
    AssertFalse('the object', FileExists(Obj));
  finally
    Lines.Free;
  end;
end;
{$else}
begin
  Ignore('the git run between is a shell script');
end;
{$endif}

{ Before the first commit every file is new. }
procedure TGitRepoTest.TestDecodedUnborn;
var
  Lines: TStringList;
  Enc: string;
begin
  Git(['init', '-q']);
  WriteFile('w.txt', #$FF#$FE'a'#0'b'#0);
  Git(['add', 'w.txt']);
  AssertTrue(FRepo.Open(FDir));
  Lines := TStringList.Create;
  try
    AssertTrue(FRepo.Error, FRepo.DecodedChanges('w.txt', False, Lines, Enc));
    AssertEquals('+ab|', Joined(Lines));
    { One under the name of the branch is not the branch. }
    Git(['commit', '-q', '-m', 'first']);
    Git(['branch', 'feature/foo']);
    Git(['checkout', '-q', '--orphan', 'feature']);
    AssertTrue('beside another: ' + FRepo.Error, FRepo.DecodedChanges('w.txt', False, Lines, Enc));
    AssertEquals('+ab|', Joined(Lines));
  finally
    Lines.Free;
  end;
end;

{ A branch with a tag of the same name is listed by its name, which git
  switch takes, not as heads/foo. }
procedure TGitRepoTest.TestBranchBesideTag;
var
  Local, Remote: TStringList;
begin
  MakeHistory;
  Git(['branch', 'foo']);
  Git(['tag', 'foo']);
  AssertTrue(FRepo.Open(FDir));
  Local := TStringList.Create;
  Remote := TStringList.Create;
  try
    AssertTrue(FRepo.Branches(Local, Remote));
    AssertTrue(Local.Text, Local.IndexOf('foo') >= 0);
    AssertEquals(-1, Local.IndexOf('heads/foo'));
  finally
    Local.Free;
    Remote.Free;
  end;
end;

{ On an orphan branch with no commit yet the other branches' history is
  still there to show. }
procedure TGitRepoTest.TestGraphOnOrphanBranch;
var
  Commits: TGittanGraphCommits;
  Hashes: TStringList;
begin
  MakeHistory;
  Git(['checkout', '-q', '--orphan', 'pages']);
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.Error, FRepo.GraphCommits(Commits));
  AssertTrue(Length(Commits) > 0);
  Hashes := TStringList.Create;
  try
    AssertTrue(FRepo.Error, FRepo.PathCommits('a.txt', Hashes));
    AssertTrue(Hashes.Count > 0);
  finally
    Hashes.Free;
  end;
end;

{ --autostash puts the local change back after the rebase; a clash there
  exits 0 with the file in conflict, which is no success. }
procedure TGitRepoTest.TestRebaseStashClash;
var
  Main: string;
  Conflicts: boolean;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  Main := FRepo.Branch;
  Git(['checkout', '-q', '-b', 'side']);
  WriteFile('b.txt', 'b'#10);
  Commit('side');
  Git(['checkout', '-q', Main]);
  WriteFile('a.txt', 'main'#10);
  Commit('main');
  Git(['checkout', '-q', 'side']);
  WriteFile('a.txt', 'local'#10);
  AssertFalse('reported as done', FRepo.RebaseOnto(Main, Conflicts));
  AssertTrue(Conflicts);
  AssertEquals(StashClashMessage, FRepo.Error);
  AssertEquals('the rebase itself went through', '', FRepo.Operation);
  AssertEquals('side', Trim(Git(['log', '-1', '--format=%s'])));
end;

procedure TGitRepoTest.TestFileChangesLoneCR;
var
  Lines: TStringList;
  Block: TGittanDiscard;
  Err: string;
  {$ifdef windows}
  Made: string;
  Code: integer;
  {$endif}
begin
  MakeHistory;
  WriteFile('cr.txt', 'a'#13' b'#10'c'#10'd'#10'e'#10);
  Commit('cr');
  WriteFile('cr.txt', 'a'#13' b'#10'c'#10'e'#10);
  AssertTrue(FRepo.Open(FDir));
  Lines := TStringList.Create;
  try
    AssertTrue(FRepo.FileChanges('cr.txt', Lines));
    AssertEquals(4, Lines.Count);
    AssertEquals(' a'#13' b', Lines[0]);
    AssertEquals('-d', Lines[2]);
    Block := DiffBlock(Lines, 2, IncludeTrailingPathDelimiter(FDir) + 'cr.txt');
    AssertEquals('the line it goes back before', 3, Block.Line);
    AssertTrue(Err, DiscardBlock(Block, Err));
    AssertEquals('a'#13' b'#10'c'#10'd'#10'e'#10,
      FileText(IncludeTrailingPathDelimiter(FDir) + 'cr.txt'));
    { And a file with CRLF ends keeps losing only its CRs. }
    WriteFile('crlf.txt', 'x'#13#10'y'#13#10);
    AssertTrue(FRepo.FileChanges('crlf.txt', Lines));
    AssertEquals('+x|+y|', Joined(Lines));
    { A tracked file made a link: git gives two diffs, and the second's
      header is no line of the first. }
    {$ifdef unix}
    { A backslash is part of a file's name, no separator. }
    WriteFile('back\slash.txt', 'text'#10);
    AssertTrue(FileExists(IncludeTrailingPathDelimiter(FDir) + SetDirSeparators('back\slash.txt')));
    AssertEquals('back\slash.txt', ExtractFileName(ExpandFileName(IncludeTrailingPathDelimiter(FDir) + SetDirSeparators('back\slash.txt'))));
    AssertTrue(FRepo.FileChanges('back\slash.txt', Lines));
    AssertEquals('+text|', Joined(Lines));
    DeleteFile(IncludeTrailingPathDelimiter(FDir) + 'cr.txt');
    AssertEquals(0, fpSymlink('target', PChar(IncludeTrailingPathDelimiter(FDir) + 'cr.txt')));
    AssertTrue(FRepo.FileChanges('cr.txt', Lines));
    AssertEquals('-a'#13' b|-c|-d|-e|+target|', Joined(Lines));
    {$endif}
    { On Windows a link new to git is where it was written to lead,
      not that made whole from its folder, and so is one to nothing.
      Without the right to make links there is nothing to check. }
    {$ifdef windows}
    ForceDirectories(IncludeTrailingPathDelimiter(FDir) + 'sub');
    WriteFile('real.txt', 'not shown'#10);
    if (RunCommandIndir(FDir, 'cmd', ['/c', 'mklink', 'sub\rel.txt', '..\real.txt'], Made, Code,
      [poStderrToOutPut]) = 0) and (Code = 0) and
      (RunCommandIndir(FDir, 'cmd', ['/c', 'mklink', 'gone.txt', 'no\where'], Made, Code,
      [poStderrToOutPut]) = 0) and (Code = 0) then
    begin
      AssertTrue(FRepo.FileChanges('sub/rel.txt', Lines));
      AssertEquals('+../real.txt|', Joined(Lines));
      AssertTrue(FRepo.FileChanges('gone.txt', Lines));
      AssertEquals('+no/where|', Joined(Lines));
    end;
    {$endif}
  finally
    Lines.Free;
  end;
end;

{ A file taken whole is told by what it holds and its mode, not by its
  size and time. }
procedure TGitRepoTest.TestFileFingerprint;
var
  Name, Was, Out1, Out2: string;
  Ok: boolean;
begin
  Name := IncludeTrailingPathDelimiter(FDir) + 'whole.bin';
  AssertEquals('-', FileFingerprint(Name));
  WriteFile('whole.bin', 'abc');
  Was := FileFingerprint(Name);
  AssertEquals(Was, FileFingerprint(Name));
  { The same size, within the same second. }
  WriteFile('whole.bin', 'abd');
  AssertTrue(Was <> FileFingerprint(Name));
  { The last byte past the hash's buffer and its words, and a zero
    where the end is filled with zeros. }
  WriteFile('whole.bin', StringOfChar('x', 1 shl 20) + 'a');
  Was := FileFingerprint(Name);
  WriteFile('whole.bin', StringOfChar('x', 1 shl 20) + 'b');
  AssertTrue('the last byte', Was <> FileFingerprint(Name));
  WriteFile('whole.bin', StringOfChar('x', 33));
  Was := FileFingerprint(Name);
  WriteFile('whole.bin', StringOfChar('x', 32) + #0);
  AssertTrue('a zero at the end', Was <> FileFingerprint(Name));
  WriteFile('whole.bin', 'abd');
  FileFingerprint(Name, Ok);
  AssertTrue('read', Ok);
  FileFingerprint(IncludeTrailingPathDelimiter(FDir) + 'none', Ok);
  AssertTrue('no file is a fingerprint too', Ok);
  {$ifdef unix}
  { A file that cannot be read is no fingerprint to compare, nor one in
    a folder that cannot be searched, which is not gone. Root reads and
    searches them all the same. }
  if FpGeteuid <> 0 then
  begin
    AssertEquals(0, FpChmod(Name, &000));
    try
      Was := FileFingerprint(Name, Ok);
      AssertFalse(Was, Ok);
    finally
      FpChmod(Name, &644);
    end;
    ForceDirectories(IncludeTrailingPathDelimiter(FDir) + 'shut');
    WriteFile('shut' + PathDelim + 'f.txt', 'f');
    AssertEquals(0, FpChmod(IncludeTrailingPathDelimiter(FDir) + 'shut', &000));
    try
      Was := FileFingerprint(IncludeTrailingPathDelimiter(FDir) + 'shut' + PathDelim +
        'f.txt', Ok);
      AssertFalse('in a folder that cannot be searched: ' + Was, Ok);
      AssertEquals('not gone', '-?', Was);
    finally
      FpChmod(IncludeTrailingPathDelimiter(FDir) + 'shut', &755);
    end;
    FileFingerprint(IncludeTrailingPathDelimiter(FDir) + 'none', Ok);
    AssertTrue('no file is still a fingerprint', Ok);
  end;
  Was := FileFingerprint(Name);
  AssertEquals(0, FpChmod(Name, &755));
  AssertTrue('the mode alone', Was <> FileFingerprint(Name));
  Was := FileFingerprint(Name);
  DeleteFile(Name);
  AssertEquals(0, fpSymlink('abd', PChar(Name)));
  AssertEquals('labd', FileFingerprint(Name));
  { A FIFO is told by its mode, never opened: opening it to hash it
    waited for a writer, and this test hung. }
  Name := IncludeTrailingPathDelimiter(FDir) + 'pipe';
  AssertEquals(0, FpMkFifo(Name, &644));
  Was := FileFingerprint(Name);
  AssertEquals(Was, 's', Copy(Was, 1, 1));
  {$endif}
  { A submodule's folder: the commit checked out in it, which a checkout
    there moves while the folder stays as it was; one with no .git of
    its own is not asked, or git would answer for this repository. }
  Name := IncludeTrailingPathDelimiter(FDir) + 'sub';
  ForceDirectories(Name);
  AssertEquals('d-', FileFingerprint(Name));
  AssertTrue(RunGitIn(Name, ['init', '-q'], Out1, Out2));
  WriteFile('sub' + PathDelim + 'f', 'one');
  AssertTrue(RunGitIn(Name, ['add', 'f'], Out1, Out2));
  AssertTrue(RunGitIn(Name, ['-c', 'user.name=T', '-c', 'user.email=t@x', 'commit', '-q',
    '-m', 'a'], Out1, Out2));
  AssertTrue(RunGitIn(Name, ['-c', 'user.name=T', '-c', 'user.email=t@x', 'commit', '-q',
    '--allow-empty', '-m', 'b'], Out1, Out2));
  Was := FileFingerprint(Name);
  AssertEquals('d', Copy(Was, 1, 1));
  AssertTrue(Length(Was) > 30);
  AssertTrue(RunGitIn(Name, ['checkout', '-q', 'HEAD^'], Out1, Out2));
  AssertTrue('another commit checked out', Was <> FileFingerprint(Name));
end;

{ What stat tells of a file: the same while it is left alone, another
  after a write of the same size or a change of the mode. }
procedure TGitRepoTest.TestFileStatStamp;
var
  Name, Was: string;
begin
  Name := IncludeTrailingPathDelimiter(FDir) + 'stamped.bin';
  AssertEquals('no file', '', FileStatStamp(Name));
  WriteFile('stamped.bin', 'abc');
  Was := FileStatStamp(Name);
  AssertTrue(Was <> '');
  AssertEquals('the size first', '3@', Copy(Was, 1, 2));
  AssertEquals(Was, FileStatStamp(Name));
  { The clock the file times come from moves in steps (a jiffy on Linux,
    about 16 ms on Windows): a write in the same step keeps the times. }
  Sleep(50);
  WriteFile('stamped.bin', 'abd');
  AssertTrue('written again', Was <> FileStatStamp(Name));
  {$ifdef unix}
  Was := FileStatStamp(Name);
  AssertEquals(0, FpChmod(Name, &755));
  AssertTrue('the mode alone', Was <> FileStatStamp(Name));
  { A link itself, not where it leads. }
  AssertEquals(0, fpSymlink('stamped.bin', PChar(Name + '.link')));
  AssertEquals('11@', Copy(FileStatStamp(Name + '.link'), 1, 3));
  {$endif}
end;

{ A link's target as Windows keeps it, with git's slashes. }
procedure TGitRepoTest.TestKernelLinkTarget;
begin
  AssertEquals('//srv/sh/f.txt', KernelLinkTarget('\??\UNC\srv\sh\f.txt'));
  AssertEquals('C:/x/y', KernelLinkTarget('\??\C:\x\y'));
  AssertEquals('../a.txt', KernelLinkTarget('..\a.txt'));
  AssertEquals('a.txt', KernelLinkTarget('a.txt'));
end;

{$ifdef windows}
function CreateSymbolicLinkW(ALink, ATarget: PWideChar; AFlags: cardinal): boolean; stdcall;
  external 'kernel32' name 'CreateSymbolicLinkW';
{$endif}

{ A file's own bytes, never those of what a link in its place leads to:
  on Windows too, where the name is opened without following it. }
procedure TGitRepoTest.TestReadOwnBytes;
const
  { SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE, with Developer Mode. }
  Unprivileged = 2;
var
  Root: string;
  Bytes: RawByteString;
begin
  Root := IncludeTrailingPathDelimiter(FDir);
  WriteFile('own.txt', 'mine'#10);
  AssertTrue(ReadOwnBytes(Root + 'own.txt', Bytes));
  AssertEquals('mine'#10, string(Bytes));
  AssertFalse('no file', ReadOwnBytes(Root + 'none.txt', Bytes));
  {$ifdef unix}
  { A FIFO is no file to read: refused, without waiting for a writer. }
  AssertEquals(0, FpMkFifo(Root + 'fifo.txt', &600));
  AssertFalse('a FIFO', ReadOwnBytes(Root + 'fifo.txt', Bytes));
  AssertEquals(0, FpUnlink(Root + 'fifo.txt'));
  AssertEquals(0, fpSymlink('own.txt', PChar(Root + 'link.txt')));
  {$else}
  {$ifdef windows}
  if not CreateSymbolicLinkW(PWideChar(UnicodeString(Root + 'link.txt')), 'own.txt',
    Unprivileged) then
    Ignore('no symbolic links without Developer Mode');
  {$else}
  Exit;
  {$endif}
  {$endif}
  AssertFalse('a link', ReadOwnBytes(Root + 'link.txt', Bytes));
  AssertEquals('', string(Bytes));
end;

procedure TGitRepoTest.TestRevertFiles;
var
  Paths, Saved: TStringList;
  Root: string;

  {$ifdef unix}
  function ModeOf(const AFile: string): integer;
  var
    Info: Stat;
  begin
    AssertEquals(0, fpStat(AFile, Info));
    Result := Info.st_mode and &777;
  end;
  {$endif}

begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  Root := IncludeTrailingPathDelimiter(FDir);
  WriteFile('a.txt', 'changed'#10);
  WriteFile('staged.txt', 'staged'#10);
  Git(['add', 'staged.txt']);
  DeleteFile(Root + 'del.txt');
  WriteFile('added.txt', 'added'#10);
  {$ifdef unix}
  { A new script. }
  fpChmod(Root + 'added.txt', &755);
  {$endif}
  Git(['add', 'added.txt']);
  WriteFile('un=tracked.txt', 'untracked'#10);
  Git(['mv', QuoteName, 'moved.txt']);
  WriteFile('dir sp/fil å.txt', 'kept'#10);
  {$ifdef unix}
  { A change that adds the executable bit too. }
  fpChmod(Root + 'a.txt', &755);
  {$endif}
  Paths := TStringList.Create;
  Saved := TStringList.Create;
  try
    Paths.Add('a.txt');
    Paths.Add('staged.txt');
    Paths.Add('del.txt');
    Paths.Add('added.txt');
    Paths.Add('un=tracked.txt');
    Paths.Add('moved.txt');
    AssertTrue(FRepo.Error, FRepo.RevertFiles(Paths, Saved));
    AssertEquals('the old path of the rename too', 7, Saved.Count);
    AssertEquals('one'#10'two'#10'three'#10, FileText(Root + 'a.txt'));
    AssertEquals('old'#10, FileText(Root + 'staged.txt'));
    AssertEquals('gone'#10, FileText(Root + 'del.txt'));
    AssertFalse(FileExists(Root + 'added.txt'));
    AssertFalse(FileExists(Root + 'un=tracked.txt'));
    AssertFalse(FileExists(Root + 'moved.txt'));
    AssertEquals('x'#10, FileText(Root + QuoteName));
    AssertEquals('not chosen', 'M "dir sp/fil \303\245.txt"', Trim(Git(['-c',
      'core.quotepath=true', 'status', '--porcelain'])));

    AssertTrue(FRepo.Error, FRepo.RestoreReverted(Saved));
    AssertEquals('changed'#10, FileText(Root + 'a.txt'));
    AssertEquals('staged'#10, FileText(Root + 'staged.txt'));
    AssertFalse('it was deleted', FileExists(Root + 'del.txt'));
    AssertEquals('added'#10, FileText(Root + 'added.txt'));
    AssertEquals('untracked'#10, FileText(Root + 'un=tracked.txt'));
    AssertEquals('x'#10, FileText(Root + 'moved.txt'));
    {$ifdef unix}
    AssertEquals('the new script is executable again', &755, ModeOf(Root + 'added.txt'));
    AssertEquals('and the changed file', &755, ModeOf(Root + 'a.txt'));
    {$endif}
  finally
    Paths.Free;
    Saved.Free;
  end;
end;

procedure TGitRepoTest.TestBranchesAndSwitch;
var
  Branch: string;
  Local, Remote: TStringList;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
  Git(['branch', 'topic']);
  Local := TStringList.Create;
  Remote := TStringList.Create;
  try
    AssertTrue(FRepo.Branches(Local, Remote));
    AssertEquals(2, Local.Count);
    AssertTrue(Local.IndexOf(Branch) >= 0);
    AssertTrue(Local.IndexOf('topic') >= 0);
    AssertEquals(0, Remote.Count);
  finally
    Local.Free;
    Remote.Free;
  end;
  AssertTrue(FRepo.Switch('topic'));
  AssertEquals('topic', FRepo.Branch);
  AssertFalse(FRepo.Switch('nothing'));
  AssertTrue(FRepo.Error <> '');
  AssertEquals('topic', FRepo.Branch);
  WriteFile('a.txt', 'topic'#10);
  Commit('topic');
  AssertTrue(FRepo.Switch(Branch));
  AssertEquals(Branch, FRepo.Branch);
  WriteFile('a.txt', 'local'#10);
  AssertFalse('a local change the switch would overwrite', FRepo.Switch('topic'));
  AssertTrue(Pos('overwritten', FRepo.Error) > 0);
  AssertEquals(Branch, FRepo.Branch);
end;

{ A branch whose upstream ref is missing is gone; one tracking a ref
  that is there, or tracking nothing, is not. No remote is reached:
  the config and the remote-tracking ref are set by hand. }
procedure TGitRepoTest.TestGoneBranches;
var
  Gone: TStringList;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  Git(['branch', 'topic']);
  Git(['branch', 'kept']);
  Git(['branch', 'loose']);
  Git(['remote', 'add', 'origin', FDir + '-nowhere']);
  Git(['update-ref', 'refs/remotes/origin/kept', 'HEAD']);
  Git(['branch', '-q', '-u', 'origin/kept', 'kept']);
  Git(['config', 'branch.topic.remote', 'origin']);
  Git(['config', 'branch.topic.merge', 'refs/heads/topic']);
  Gone := TStringList.Create;
  try
    AssertTrue(FRepo.GoneBranches(Gone));
    AssertEquals(1, Gone.Count);
    AssertEquals('topic', Gone[0]);
  finally
    Gone.Free;
  end;
end;

{ The branch is deleted on the remote behind our back, as GitHub does
  after a merge: the remote-tracking ref stays, so only the remote
  knows. }
procedure TGitRepoTest.TestGoneUpstreams;
var
  Remote, Branch, Output: string;
  Code: integer;
  Gone: TStringList;

  function GoneText: string;
  begin
    GoneUpstreamsIn(FDir, Gone);
    Result := Trim(Gone.Text);
  end;

begin
  Gone := TStringList.Create;
  MakeHistory;
  Remote := FDir + '-remote';
  if RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], Output, Code,
    [poStderrToOutPut]) <> 0 then
    Fail('could not make a bare repository');
  try
    Branch := Trim(Git(['rev-parse', '--abbrev-ref', 'HEAD']));
    AssertEquals('no upstream', '', GoneText);
    Git(['remote', 'add', 'origin', Remote]);
    Git(['push', '-q', '-u', 'origin', Branch]);
    Git(['branch', 'topic']);
    Git(['push', '-q', '-u', 'origin', 'topic']);
    Git(['branch', 'loose']);
    AssertEquals('still there', '', GoneText);
    if RunCommandIndir(Remote, 'git', ['update-ref', '-d', 'refs/heads/' + Branch],
      Output, Code, [poStderrToOutPut]) <> 0 then
      Fail('could not delete the branch on the remote');
    AssertTrue(Trim(Git(['rev-parse', 'origin/' + Branch])) <> '');
    AssertEquals('deleted on the remote', Branch, GoneText);
    { Pull requests fetched as branches: theirs are not among the heads. }
    Git(['push', '-q', 'origin', 'loose:refs/pull/7/head']);
    Git(['config', '--add', 'remote.origin.fetch', '+refs/pull/*/head:refs/remotes/origin/pr/*']);
    Git(['fetch', '-q', 'origin']);
    Git(['branch', 'pr7', 'loose']);
    Git(['config', 'branch.pr7.remote', 'origin']);
    Git(['config', 'branch.pr7.merge', 'refs/pull/7/head']);
    Git(['branch', 'pr/7', 'loose']);
    Git(['config', 'branch.pr/7.remote', 'origin']);
    Git(['config', 'branch.pr/7.merge', 'refs/heads/pr/7']);
    AssertEquals('a pull request is not gone', Branch, GoneText);
  finally
    RemoveTree(Remote);
  end;
  try
    AssertEquals('remote unreachable', '', GoneText);
  finally
    Gone.Free;
  end;
end;

{ A stash of everything, of some files, listed with its branch, message
  and untracked files, applied, dropped, popped and made into a branch. }
procedure TGitRepoTest.TestStashes;
var
  List: TGittanStashes;
  Paths: TStringList;
  Branch, Msg: string;
  Conflicts: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.Stashes(List));
  AssertEquals(0, Length(List));

  ParseStashSubject('On main: my work', Branch, Msg);
  AssertEquals('main', Branch);
  AssertEquals('my work', Msg);
  ParseStashSubject('WIP on feature/x: 1234abc files', Branch, Msg);
  AssertEquals('feature/x', Branch);
  AssertEquals('1234abc files', Msg);
  ParseStashSubject('On (no branch): loose', Branch, Msg);
  AssertEquals('', Branch);
  AssertEquals('loose', Msg);
  ParseStashSubject('odd', Branch, Msg);
  AssertEquals('', Branch);
  AssertEquals('odd', Msg);

  { Nothing to stash is no failure, and makes no stash. }
  AssertTrue(FRepo.Error, FRepo.Stash('nothing'));
  AssertTrue(FRepo.Stashes(List));
  AssertEquals(0, Length(List));

  WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10);
  WriteFile('new.txt', 'untracked'#10);
  AssertTrue(FRepo.Error, FRepo.Stash('all of it'));
  AssertEquals('', Git(['status', '--porcelain']));
  AssertTrue(FRepo.Stashes(List));
  AssertEquals(1, Length(List));
  AssertEquals(0, List[0].Index);
  AssertEquals(FRepo.Branch, List[0].Branch);
  AssertEquals('all of it', List[0].Message);
  AssertTrue('holds new.txt', List[0].Untracked);
  AssertTrue(List[0].Time > 0);
  AssertEquals(0, FRepo.StashIndex(List[0].Id));
  AssertEquals(-1, FRepo.StashIndex('0000000000000000000000000000000000000000'));
  AssertTrue('made on HEAD', FRepo.CommitId(List[0].Id + '^') = FRepo.CommitId('HEAD'));
  AssertEquals('its base', FRepo.CommitId('HEAD'), List[0].Base);
  { The range of a stash with untracked files runs to a commit that
    holds them too. }
  AssertTrue(FRepo.StashRange(List[0].Id, Branch));
  AssertTrue(Branch, Pos(List[0].Id + '^..', Branch) = 1);
  AssertTrue('another commit', Branch <> List[0].Id + '^..' + List[0].Id);
  AssertEquals('a.txt'#10'new.txt'#10, Git(['diff', '--name-only', Branch]));
  { Gittan's own commits need no identity of the user's: with a name
    git refuses, the range still gets the commit with the untracked
    files, and a snapshot is made. }
  Git(['config', 'user.name', '<>']);
  AssertTrue(FRepo.StashRange(List[0].Id, Msg));
  AssertTrue('the commit with the untracked files', Msg <> List[0].Id + '^..' + List[0].Id);
  AssertTrue(FRepo.Error, FRepo.TakeSnapshot(Msg));
  Git(['config', '--unset', 'user.name']);
  AssertEquals('what the stash holds', 'untracked'#10, Git(['show',
    Copy(Branch, Pos('..', Branch) + 2, MaxInt) + ':new.txt']));
  AssertFalse(FRepo.StashRange('0000000000000000000000000000000000000000', Branch));

  { Some files only: the others stay as they are. }
  WriteFile('a.txt', 'one'#10'two'#10'three'#10'five'#10);
  WriteFile('del.txt', 'changed too'#10);
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    AssertTrue(FRepo.Error, FRepo.Stash('', Paths));
  finally
    Paths.Free;
  end;
  AssertEquals(' M del.txt', TrimRight(Git(['status', '--porcelain'])));
  AssertTrue(FRepo.Stashes(List));
  AssertEquals(2, Length(List));
  AssertEquals('the newest first', 'all of it', List[1].Message);
  AssertEquals(1, List[1].Index);
  AssertTrue('named after HEAD', Pos('files', List[0].Message) > 0);
  AssertFalse('nothing untracked', List[0].Untracked);
  AssertTrue(FRepo.StashRange(List[0].Id, Branch));
  AssertEquals('the plain range', List[0].Id + '^..' + List[0].Id, Branch);
  AssertEquals(1, FRepo.StashIndex(List[1].Id));

  { Apply keeps the stash, drop takes it away. }
  AssertTrue(FRepo.Error, FRepo.StashApply(List[0].Id, False, Conflicts));
  AssertEquals('one'#10'two'#10'three'#10'five'#10,
    FileText(IncludeTrailingPathDelimiter(FDir) + 'a.txt'));
  AssertEquals(2, Length(List));
  AssertEquals(0, FRepo.StashIndex(List[0].Id));
  AssertTrue(FRepo.Error, FRepo.StashDrop(List[0].Id));
  AssertEquals(-1, FRepo.StashIndex(List[0].Id));
  AssertEquals(0, FRepo.StashIndex(List[1].Id));
  AssertFalse(FRepo.StashDrop(List[0].Id));
  AssertFalse(FRepo.StashApply(List[0].Id, True, Conflicts));
  AssertFalse(Conflicts);

  { Pop puts the untracked file back too and drops the stash. }
  Git(['checkout', '-q', '--', '.']);
  Git(['clean', '-q', '-f']);
  AssertTrue(FRepo.Error, FRepo.StashApply(List[1].Id, True, Conflicts));
  AssertEquals('one'#10'two'#10'three'#10'four'#10,
    FileText(IncludeTrailingPathDelimiter(FDir) + 'a.txt'));
  AssertEquals('untracked'#10, FileText(IncludeTrailingPathDelimiter(FDir) + 'new.txt'));
  AssertTrue(FRepo.Stashes(List));
  AssertEquals(0, Length(List));

  { A branch from a stash starts where the stash was made, with its
    changes, and the stash goes. }
  AssertTrue(FRepo.Error, FRepo.Stash('for a branch'));
  AssertTrue(FRepo.Stashes(List));
  AssertEquals(1, Length(List));
  AssertFalse(FRepo.StashBranch('bad..name', List[0].Id));
  AssertTrue(FRepo.Error, FRepo.StashBranch('from-stash', List[0].Id));
  AssertEquals('from-stash', FRepo.Branch);
  AssertEquals('one'#10'two'#10'three'#10'four'#10,
    FileText(IncludeTrailingPathDelimiter(FDir) + 'a.txt'));
  AssertTrue(FRepo.Stashes(List));
  AssertEquals(0, Length(List));
end;

{ A stash whose changes clash with the work tree leaves the file in
  conflict and keeps the stash. }
procedure TGitRepoTest.TestStashConflicts;
var
  List: TGittanStashes;
  Conflicts: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  WriteFile('a.txt', 'one'#10'two'#10'stashed'#10);
  AssertTrue(FRepo.Error, FRepo.Stash('clash'));
  WriteFile('a.txt', 'one'#10'two'#10'committed'#10);
  Commit('committed');
  AssertTrue(FRepo.Stashes(List));
  AssertEquals(1, Length(List));
  AssertFalse(FRepo.StashApply(List[0].Id, True, Conflicts));
  AssertTrue(FRepo.Error, Conflicts);
  AssertTrue('left in conflict', Pos('UU a.txt', Git(['status', '--porcelain'])) > 0);
  AssertEquals('the stash is kept', 0, FRepo.StashIndex(List[0].Id));
  AssertEquals('', FRepo.Operation);
  Git(['checkout', '-q', 'HEAD', '--', 'a.txt']);
  AssertTrue(FRepo.Error, FRepo.StashDrop(List[0].Id));
end;

{ A rebase rewrites a pushed commit: a plain push is rejected, the
  forced one goes through while the remote is where the last fetch saw
  it, and is refused as stale once someone else pushed. }
procedure TGitRepoTest.TestForcePush;
var
  Remote, Other, Output: string;
  Code, Ahead, Behind: integer;
  Rejected, Stale, Unseen: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  AssertFalse('no upstream', FRepo.ForcePush(Stale, Unseen));
  AssertFalse(Stale);
  AssertFalse(Unseen);
  Remote := FDir + '-remote';
  Other := FDir + '-other';
  RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], Output, Code,
    [poStderrToOutPut]);
  try
    Git(['remote', 'add', 'origin', Remote]);
    WriteFile('a.txt', 'pushed'#10);
    Commit('to rewrite');
    AssertTrue(FRepo.Error, FRepo.Push(Rejected));
    Git(['commit', '-q', '--amend', '-m', 'rewritten']);
    AssertTrue(FRepo.AheadBehind(Ahead, Behind));
    AssertEquals(1, Ahead);
    AssertEquals(1, Behind);
    AssertFalse(FRepo.Push(Rejected));
    AssertTrue(Rejected);
    AssertTrue(FRepo.Error, FRepo.ForcePush(Stale, Unseen));
    AssertTrue(FRepo.AheadBehind(Ahead, Behind));
    AssertEquals(0, Ahead);
    AssertEquals(0, Behind);
    AssertEquals('rewritten', Trim(Git(['log', '-1', '--format=%s', 'origin/' +
      FRepo.Branch])));

    PushFromOther(Remote, Other, 'other.txt');
    Git(['commit', '-q', '--amend', '-m', 'again']);
    AssertFalse('the remote moved', FRepo.ForcePush(Stale, Unseen));
    AssertTrue(FRepo.Error, Stale);
    AssertFalse(Unseen);

    { Fetched, so the lease holds, but never taken into the branch. }
    AssertTrue(FRepo.Error, FRepo.Fetch);
    AssertFalse('fetched, not taken in', FRepo.ForcePush(Stale, Unseen));
    AssertFalse(Stale);
    AssertTrue(FRepo.Error, Unseen);
    AssertTrue(FRepo.Error, FRepo.Pull(pmRebase, Rejected));
    AssertTrue('taken in', FRepo.ForcePush(Stale, Unseen));
  finally
    RemoveTree(Remote);
    RemoveTree(Other);
  end;
end;

{ A branch tracking a local one has "." as its remote: Push and
  ForcePush send it to the remote under its own name, and leave the
  local branch it tracks where it was. }
procedure TGitRepoTest.TestPushLocalUpstream;
var
  Remote, Output, Main, Feat: string;
  Code: integer;
  Rejected, Stale, Unseen: boolean;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  Remote := FDir + '-remote';
  RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], Output, Code,
    [poStderrToOutPut]);
  try
    Git(['remote', 'add', 'origin', Remote]);
    Main := Trim(Git(['symbolic-ref', '--short', 'HEAD']));
    Git(['switch', '-q', '-c', 'feat', '--track', Main]);
    AssertEquals('.', Trim(Git(['config', 'branch.feat.remote'])));
    WriteFile('a.txt', 'feature'#10);
    Commit('feature');
    Feat := Trim(Git(['rev-parse', 'HEAD']));
    AssertTrue(FRepo.Open(FDir));
    AssertTrue(FRepo.Error, FRepo.Push(Rejected));
    AssertFalse('the local branch not moved', Trim(Git(['rev-parse', Main])) = Feat);
    AssertEquals('the remote has it', Feat,
      Trim(Git(['--git-dir=' + Remote, 'rev-parse', 'refs/heads/feat'])));
    AssertEquals('the upstream kept', '.', Trim(Git(['config', 'branch.feat.remote'])));

    Git(['fetch', '-q', 'origin']);
    Git(['commit', '-q', '--amend', '-m', 'rewritten']);
    AssertTrue(FRepo.Error, FRepo.ForcePush(Stale, Unseen));
    AssertFalse('the local branch still not moved',
      Trim(Git(['rev-parse', Main])) = Trim(Git(['rev-parse', 'HEAD'])));
    AssertEquals('rewritten', Trim(Git(['--git-dir=' + Remote, 'log', '-1', '--format=%s',
      'refs/heads/feat'])));
  finally
    RemoveTree(Remote);
  end;
end;

{ A ref or hash that starts with "-" would be an option to git, which an
  extension could pass: --output= writes a file, --contents= reads one. }
procedure TGitRepoTest.TestOptionRefsRefused;
var
  Line: TGittanCommitLine;
  Body, Output, Target: string;
  Data: RawByteString;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  Target := IncludeTrailingPathDelimiter(FDir) + 'written.txt';
  AssertFalse(FRepo.CommitDetails('--output=' + Target, Line, Body));
  AssertFalse('no file written', FileExists(Target));
  AssertTrue('a real hash still', FRepo.CommitDetails('HEAD', Line, Body));
  AssertFalse(FRepo.Blame('a.txt', '--contents=' + IncludeTrailingPathDelimiter(FDir) +
    'del.txt', Output));
  AssertEquals('', Output);
  AssertFalse(FRepo.FileBlob('a.txt', '--batch', Data));
end;

{ An empty argument is refused on Unix, where TProcess would end the
  argument list there and git config would read the key instead of
  setting it; on Windows it goes through as "". }
procedure TGitRepoTest.TestEmptyArgument;
var
  Output, Err: string;
begin
  Git(['init', '-q']);
  Git(['config', 'gittan.test', 'before']);
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  AssertFalse('refused', RunGitIn(FDir, ['config', '--local', 'gittan.test', ''], Output, Err));
  AssertTrue(Err, Pos('empty argument', Err) > 0);
  AssertTrue(Err, Pos('after "gittan.test"', Err) > 0);
  AssertEquals('nothing run', 'before', Trim(Git(['config', 'gittan.test'])));
  AssertFalse('a tool too', RunCli('git', FDir, ['config', 'gittan.test', ''], [], Output, Err));
  AssertTrue(Err, Pos('empty argument', Err) > 0);
  {$ELSE}
  AssertTrue(Err, RunGitIn(FDir, ['config', '--local', 'gittan.test', ''], Output, Err));
  AssertEquals('set, empty', '', Trim(Git(['config', 'gittan.test'])));
  {$ENDIF}
end;

{ A NUL would end the C string the argument is passed as, so the tool
  would get less than was checked: refused on every system. }
{ A large output comes whole and fast: each piece appended to the
  string copied all of it, 7.5 s for 130 MB. NUL bytes straight from
  head, as a filter such as tr took most of the time itself and hid
  the copying: some 0.03 s read into the buffer, 1.8 s copied whole. }
procedure TGitRepoTest.TestLargeOutput;
{$IFDEF UNIX}
var
  Output, Err: string;
  Code: integer;
  T: QWord;
begin
  T := GetTickCount64;
  AssertTrue(RunTool('/bin/sh', '', ['-c', 'head -c 40000000 /dev/zero; printf b'],
    [], [], Output, Err, Code, nil));
  AssertEquals(40000001, Length(Output));
  AssertEquals(#0, Output[1]);
  AssertEquals('b', Output[Length(Output)]);
  AssertEquals('', Err);
  AssertTrue('took ' + IntToStr(GetTickCount64 - T) + ' ms', GetTickCount64 - T < 1000);
end;
{$ELSE}
begin
  Ignore('not on Windows');
end;
{$ENDIF}

procedure TGitRepoTest.TestNulArgument;
var
  Output, Err: string;
begin
  Git(['init', '-q']);
  Git(['config', 'gittan.test', 'before']);
  AssertFalse('refused', RunGitIn(FDir, ['config', '--local', 'gittan.test', 'after'#0'x'],
    Output, Err));
  AssertTrue(Err, Pos('NUL', Err) > 0);
  AssertEquals('nothing run', 'before', Trim(Git(['config', 'gittan.test'])));
  AssertFalse('a tool too', RunCli('git', FDir, ['config', 'gittan.test'#0, 'x'], [], Output, Err));
  AssertTrue(Err, Pos('NUL', Err) > 0);
end;

{ Gittan's signing sets tag.gpgSign, with which git wants a message for
  any tag and starts an editor for it ("Terminal is dumb" from the Dock).
  A tag without a message is a lightweight one, never signed. }
procedure TGitRepoTest.TestTagWithSigningOn;
begin
  MakeHistory;
  Git(['config', 'tag.gpgSign', 'true']);
  Git(['config', 'core.editor', 'false']);
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.Error, FRepo.CreateTag('v1', 'HEAD', ''));
  AssertEquals('lightweight', 'commit', Trim(Git(['cat-file', '-t', 'v1'])));
end;

{ No command starts an editor: one that wants a text gets an empty one,
  whatever core.editor says (false would fail as the editor). }
procedure TGitRepoTest.TestNoEditor;
var
  Output, Err, Was: string;
begin
  MakeHistory;
  Git(['config', 'core.editor', 'false']);
  { A GIT_EDITOR the tests were started with (an agent's true) would
    stand in for Gittan's. }
  Was := GetEnvironmentVariable('GIT_EDITOR');
  UnsetTestVariable('GIT_EDITOR');
  try
    AssertFalse('no message, no commit', RunGitIn(FDir, ['commit', '--allow-empty'],
      Output, Err));
    AssertTrue(Err, Pos('empty', LowerCase(Err)) > 0);
  finally
    if Was <> '' then
      SetTestVariable('GIT_EDITOR', Was);
  end;
end;

{ What a git alias that starts Gittan exports is gone from what Gittan
  starts, so git works in the folder it is run in. }
procedure TGitRepoTest.TestClearGitEnvironment;
var
  Output, Err: string;
begin
  MakeHistory;
  SetTestVariable('GIT_DIR', FDir + PathDelim + 'nowhere');
  SetTestVariable('GIT_PREFIX', 'sub/');
  ClearGitEnvironment;
  AssertEquals('', EnvironmentVariable('GIT_DIR'));
  AssertEquals('', EnvironmentVariable('GIT_PREFIX'));
  AssertTrue('the others stay', EnvironmentVariable('GIT_CONFIG_GLOBAL') <> '');
  AssertTrue(Err, RunGitIn(FDir, ['rev-parse', 'HEAD'], Output, Err));
end;

procedure TGitRepoTest.TestParseGitVersion;
var
  Version: string;
  Major, Minor: integer;
begin
  AssertTrue(ParseGitVersion('git version 2.39.5 (Apple Git-154)'#10, Version, Major, Minor));
  AssertEquals('2.39.5', Version);
  AssertEquals(2, Major);
  AssertEquals(39, Minor);
  AssertTrue(ParseGitVersion('git version 2.30.1.windows.1', Version, Major, Minor));
  AssertEquals('2.30.1', Version);
  AssertEquals(30, Minor);
  AssertTrue(ParseGitVersion('git version 3.0', Version, Major, Minor));
  AssertEquals(3, Major);
  AssertFalse(ParseGitVersion('hub version 2.14', Version, Major, Minor));
  AssertFalse(ParseGitVersion('git version abc', Version, Major, Minor));
  AssertTrue(GitVersionSupported(2, 30));
  AssertTrue(GitVersionSupported(2, 54));
  AssertTrue(GitVersionSupported(3, 0));
  AssertFalse(GitVersionSupported(2, 29));
  AssertFalse(GitVersionSupported(1, 99));
  AssertTrue('the git the tests run', GitVersion(Version, Major, Minor));
  AssertTrue(Version, GitVersionSupported(Major, Minor));
end;

procedure TGitRepoTest.TestGitNotRun;
var
  Output, Err, Missing: string;
begin
  AssertEquals('git was not found. Install git, or set the path of one under Tools in ' +
    'the settings.', GitNotRunMessage('git'));
  AssertTrue(Pos('Could not run git at /x/git.', GitNotRunMessage('/x/git')) = 1);
  AssertTrue(IsMissingDeveloperTools('xcode-select: note: No developer tools were found, ' +
    'requesting install.'));
  AssertTrue(IsMissingDeveloperTools('xcrun: error: invalid active developer path ' +
    '(/Library/Developer/CommandLineTools), missing xcrun at: ' +
    '/Library/Developer/CommandLineTools/usr/bin/xcrun'));
  AssertFalse(IsMissingDeveloperTools('fatal: not a git repository'));
  Missing := IncludeTrailingPathDelimiter(FDir) + 'no-such-git';
  SetGitExe(Missing);
  try
    AssertFalse(RunGitIn(FDir, ['--version'], Output, Err));
    AssertEquals(GitNotRunMessage(Missing), Err);
    AssertFalse(FRepo.Open(FDir));
    AssertEquals(GitNotRunMessage(Missing), FRepo.Error);
  finally
    SetGitExe('');
  end;
  AssertTrue('git again', RunGitIn(FDir, ['--version'], Output, Err));
end;

procedure TGitRepoTest.TestUpstream;
var
  Remote, Output, Main: string;
  Code: integer;
  List: TStringList;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  Main := FRepo.Branch;
  Remote := FDir + '-remote';
  RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], Output, Code,
    [poStderrToOutPut]);
  List := TStringList.Create;
  try
    AssertTrue(FRepo.Remotes(List));
    AssertEquals(0, List.Count);
    AssertEquals('', FRepo.PushRemote);
    Git(['remote', 'add', 'upstream', Remote]);
    Git(['remote', 'add', 'origin', Remote]);
    AssertTrue(FRepo.Remotes(List));
    AssertEquals('origin|upstream|', Joined(List));
    AssertEquals('origin', FRepo.PushRemote);

    Git(['branch', 'topic']);
    AssertTrue(FRepo.Error, FRepo.PushBranch('topic', 'upstream'));
    AssertEquals('upstream/topic', FRepo.Upstream('topic'));
    AssertEquals('', FRepo.Upstream(Main));
    AssertTrue(FRepo.Error, FRepo.SetUpstream(Main, 'upstream/topic'));
    AssertEquals('upstream/topic', FRepo.Upstream(Main));
    AssertEquals('the current branch''s remote', 'upstream', FRepo.PushRemote);
    AssertTrue(FRepo.Error, FRepo.SetUpstream(Main, ''));
    AssertEquals('', FRepo.Upstream(Main));
    AssertFalse('no such branch', FRepo.SetUpstream(Main, 'origin/nothing'));
  finally
    List.Free;
    RemoveTree(Remote);
  end;
end;

procedure TGitRepoTest.TestParseTags;
var
  Tags: TGittanTags;
begin
  Tags := ParseTags('v2'#31'aaa'#31'ccc'#31'1700000000'#31'Release: 2'#10 +
    'v1'#31'bbb'#31#31'1600000000'#31'commit subject'#10'broken'#31'x'#10);
  AssertEquals(2, Length(Tags));
  AssertEquals('v2', Tags[0].Name);
  AssertTrue(Tags[0].Annotated);
  AssertEquals('an annotated tag names the commit', 'ccc', Tags[0].Commit);
  AssertEquals(1700000000, Tags[0].Time);
  AssertEquals('Release: 2', Tags[0].Subject);
  AssertFalse(Tags[1].Annotated);
  AssertEquals('bbb', Tags[1].Commit);
  AssertEquals('commit subject', Tags[1].Subject);
end;

procedure TGitRepoTest.TestTags;
var
  Remote, Output, Head, First: string;
  Code: integer;
  Tags: TGittanTags;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  First := FRepo.CommitId('HEAD');
  AssertTrue(FRepo.CreateTag('v1', 'HEAD', ''));
  WriteFile('a.txt', 'later'#10);
  Commit('later');
  Head := FRepo.CommitId('HEAD');
  AssertTrue(FRepo.CreateTag('v2', 'HEAD', 'Second release'));
  AssertTrue(FRepo.Tags(Tags));
  AssertEquals(2, Length(Tags));
  { Newest first, and the highest version first when both were made in
    the same second. }
  AssertEquals('v2', Tags[0].Name);
  AssertEquals(Head, Tags[0].Commit);
  AssertTrue(Tags[0].Annotated);
  AssertEquals('Second release', Tags[0].Subject);
  AssertEquals(First, Tags[1].Commit);
  AssertEquals('files', Tags[1].Subject);

  AssertTrue(FRepo.Error, FRepo.Switch('v1', False, True));
  AssertEquals(First, FRepo.CommitId('HEAD'));
  AssertEquals('', Trim(Git(['branch', '--show-current'])));
  AssertFalse('a tag is no branch', FRepo.Switch('v2'));

  Remote := FDir + '-remote';
  RunCommandIndir(FDir, 'git', ['init', '-q', '--bare', Remote], Output, Code,
    [poStderrToOutPut]);
  try
    Git(['remote', 'add', 'origin', Remote]);
    AssertTrue(FRepo.Error, FRepo.PushTag('origin', 'v1'));
    RunCommandIndir(Remote, 'git', ['tag'], Output, Code, [poStderrToOutPut]);
    AssertEquals('v1', Trim(Output));
    AssertTrue(FRepo.Error, FRepo.PushTag('origin', ''));
    RunCommandIndir(Remote, 'git', ['tag'], Output, Code, [poStderrToOutPut]);
    AssertEquals('v1'#10'v2', Trim(AdjustLineBreaks(Output, tlbsLF)));
    AssertTrue(FRepo.Error, FRepo.DeleteRemoteTag('origin', 'v2'));
    RunCommandIndir(Remote, 'git', ['tag'], Output, Code, [poStderrToOutPut]);
    AssertEquals('v1', Trim(Output));
    AssertTrue(FRepo.Error, FRepo.DeleteTag('v2'));
    AssertTrue(FRepo.Tags(Tags));
    AssertEquals(1, Length(Tags));
    AssertFalse(FRepo.DeleteTag('v2'));
  finally
    RemoveTree(Remote);
  end;
end;

procedure TGitRepoTest.TestParseReflog;
var
  Log: TGittanReflog;
begin
  Log := ParseReflog('aaa'#31'HEAD@{1700000000}'#31'reset: moving to HEAD~1'#10 +
    'bbb'#31'HEAD@{1600000000}'#31'commit: a: b'#10'broken'#31'x'#10);
  AssertEquals(2, Length(Log));
  AssertEquals('aaa', Log[0].Commit);
  AssertEquals(1700000000, Log[0].Time);
  AssertEquals('reset: moving to HEAD~1', Log[0].Subject);
  AssertEquals('commit: a: b', Log[1].Subject);
  AssertFalse(Log[1].Lost);
end;

procedure TGitRepoTest.TestReflog;
var
  Log: TGittanReflog;
  First, Second: string;
begin
  Git(['init', '-q']);
  AssertTrue(FRepo.Open(FDir));
  AssertTrue('an unborn HEAD has an empty reflog', FRepo.Reflog(Log));
  AssertEquals(0, Length(Log));
  MakeHistory;
  First := FRepo.CommitId('HEAD');
  WriteFile('a.txt', 'later'#10);
  Commit('later');
  Second := FRepo.CommitId('HEAD');
  AssertTrue(FRepo.Error, FRepo.Reset(First, rmHard));
  AssertTrue(FRepo.Error, FRepo.Reflog(Log));
  AssertEquals(3, Length(Log));
  AssertEquals(First, Log[0].Commit);
  AssertEquals('reset: moving to ' + First, Log[0].Subject);
  AssertTrue(Log[0].Time > 0);
  AssertFalse(Log[0].Lost);
  AssertEquals(Second, Log[1].Commit);
  AssertEquals('commit: later', Log[1].Subject);
  AssertTrue('only the reflog keeps it', Log[1].Lost);
  AssertFalse(Log[2].Lost);
  AssertTrue(FRepo.Reflog(Log, 1));
  AssertEquals(1, Length(Log));

  AssertTrue(FRepo.Error, FRepo.CreateBranch('saved', Second, False));
  AssertTrue(FRepo.Reflog(Log));
  AssertFalse('a branch keeps it now', Log[1].Lost);
end;

{ More commits only in the reflog than one command line takes on
  Windows (about 41 characters an id, 32767 at most): every one is
  still marked lost. The commits are written as files and stored by
  one hash-object, with no pipe to git's input; the reflog is written
  as git writes it, newest last. }
procedure TGitRepoTest.TestReflogMany;
const
  Count = 950;
var
  Args: array of string;
  Tree, Line, Prev: string;
  Ids: TStringList;
  Log: TGittanReflog;
  F: TextFile;
  i, Lost: integer;
begin
  MakeHistory;
  Tree := Trim(Git(['rev-parse', 'HEAD^{tree}']));
  SetLength(Args, Count + 4);
  Args[0] := 'hash-object';
  Args[1] := '-w';
  Args[2] := '-t';
  Args[3] := 'commit';
  for i := 1 to Count do
  begin
    WriteFile('c/' + IntToStr(i), 'tree ' + Tree + #10 +
      'author Gittan Test <test@example.invalid> 1700000000 +0000'#10 +
      'committer Gittan Test <test@example.invalid> 1700000000 +0000'#10#10 +
      IntToStr(i) + #10);
    Args[3 + i] := 'c/' + IntToStr(i);
  end;
  Ids := TStringList.Create;
  try
    Ids.Text := Git(Args);
    AssertEquals(Count, Ids.Count);
    Prev := Trim(Git(['rev-parse', 'HEAD']));
    AssignFile(F, IncludeTrailingPathDelimiter(FDir) + SetDirSeparators('.git/logs/HEAD'));
    Append(F);
    try
      for i := 0 to Ids.Count - 1 do
      begin
        Line := Prev + ' ' + Ids[i] + ' Gittan Test <test@example.invalid> 1700000000 +0000'#9 +
          'commit: ' + IntToStr(i + 1);
        Write(F, Line, #10);
        Prev := Ids[i];
      end;
    finally
      CloseFile(F);
    end;
  finally
    Ids.Free;
  end;
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.Error, FRepo.Reflog(Log, 1000));
  AssertEquals(Count + 1, Length(Log));
  Lost := 0;
  for i := 0 to High(Log) do
    if Log[i].Lost then
      Inc(Lost);
  AssertEquals('every commit only the reflog keeps', Count, Lost);
  AssertFalse('HEAD''s commit is on a branch', Log[High(Log)].Lost);
end;

procedure TGitRepoTest.TestMoveAndRemove;
var
  Stats: TGittanFileStats;
  Paths: TStringList;
  Id: string;
  i, n: integer;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.IsTracked('a.txt'));
  AssertTrue(FRepo.IsTracked('dir sp/fil å.txt'));
  AssertFalse('a folder is no file', FRepo.IsTracked('dir sp'));
  WriteFile('new.txt', 'n'#10);
  AssertFalse(FRepo.IsTracked('new.txt'));

  { Into a folder that is not there yet; git shows it as a rename. }
  AssertTrue(FRepo.Error, FRepo.MovePath('a.txt', 'moved/b.txt'));
  AssertFalse(FileExists(FDir + PathDelim + 'a.txt'));
  AssertTrue(FileExists(FDir + PathDelim + 'moved' + PathDelim + 'b.txt'));
  AssertTrue(FRepo.ChangeStats(Stats));
  AssertTrue(FindStat(Stats, 'moved/b.txt').Kind = ckRenamed);
  AssertFalse('untracked', FRepo.MovePath('new.txt', 'other.txt'));
  AssertFalse('the target exists', FRepo.MovePath(QuoteName, 'new.txt'));

  Paths := TStringList.Create;
  try
    { Kept on disk, untracked from now on. }
    Paths.Add(QuoteName);
    AssertTrue(FRepo.Error, FRepo.RemovePaths(Paths, True));
    AssertTrue(FileExists(FDir + PathDelim + QuoteName));
    AssertFalse(FRepo.IsTracked(QuoteName));
    AssertEquals('D  ' + QuoteName + #0'?? ' + QuoteName + #0,
      Git(['status', '--porcelain', '-z', '--', QuoteName]));
    { Listed once, as the deletion to commit. }
    AssertTrue(FRepo.ChangeStats(Stats));
    AssertTrue(FindStat(Stats, QuoteName).Kind = ckDeleted);
    n := 0;
    for i := 0 to High(Stats) do
      if Stats[i].Path = QuoteName then
        Inc(n);
    AssertEquals(1, n);
    { The commit takes it out of HEAD and leaves it on disk, untracked. }
    AssertTrue(FRepo.Error, FRepo.Commit('untrack', Paths, False, Id));
    AssertEquals('?? ' + QuoteName + #0, Git(['status', '--porcelain', '-z', '--',
      QuoteName]));
    AssertTrue('the rename stays out', Pos('R  a.txt -> moved/b.txt', Git(['status', '--porcelain'])) > 0);
    AssertEquals('', Git(['ls-tree', '--name-only', 'HEAD', '--', QuoteName]));

    Paths[0] := 'del.txt';
    AssertTrue(FRepo.Error, FRepo.RemovePaths(Paths, False));
    AssertFalse(FileExists(FDir + PathDelim + 'del.txt'));
    AssertTrue(FRepo.ChangeStats(Stats));
    AssertTrue(FindStat(Stats, 'del.txt').Kind = ckDeleted);

    { git keeps a file with changes not committed from being deleted. }
    WriteFile('staged.txt', 'changed'#10);
    Paths[0] := 'staged.txt';
    AssertFalse(FRepo.RemovePaths(Paths, False));
    AssertTrue(FileExists(FDir + PathDelim + 'staged.txt'));
  finally
    Paths.Free;
  end;
end;

procedure TGitRepoTest.TestParseCleanPreview;
var
  Paths: TStringList;
begin
  Paths := TStringList.Create;
  try
    ParseCleanPreview('Would remove a.txt'#10'Would remove build/'#10 +
      'Would skip repository sub/'#10'Would remove "q\"uote \303\245\t.txt"'#10, Paths);
    AssertEquals('a.txt|build/|q"uote å'#9'.txt|', Joined(Paths));
  finally
    Paths.Free;
  end;
  AssertEquals('plain', UnquoteCPath('plain'));
  AssertEquals('a\b', UnquoteCPath('"a\\b"'));
end;

procedure TGitRepoTest.TestClean;
var
  Paths: TStringList;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  WriteFile('.gitignore', '*.log'#10'build/'#10);
  Git(['add', '.gitignore']);
  Commit('ignore');
  WriteFile('new.txt', 'n'#10);
  WriteFile('newdir/x.txt', 'x'#10);
  WriteFile(QuoteName + '.new', 'q'#10);
  WriteFile('run.log', 'l'#10);
  WriteFile('build/out.o', 'o'#10);
  Paths := TStringList.Create;
  try
    AssertTrue(FRepo.Error, FRepo.CleanPreview(cnUntracked, Paths));
    Paths.Sort;
    AssertEquals('new.txt|newdir/|' + QuoteName + '.new|', Joined(Paths));
    AssertTrue(FRepo.Error, FRepo.CleanPreview(cnIgnored, Paths));
    Paths.Sort;
    AssertEquals('build/|run.log|', Joined(Paths));
    AssertTrue(FRepo.Error, FRepo.CleanPreview(cnAll, Paths));
    AssertEquals(5, Paths.Count);

    { Only the paths chosen go, and an ignored file stays when the
      untracked ones are cleaned. }
    Paths.Clear;
    Paths.Add('newdir/');
    Paths.Add(QuoteName + '.new');
    Paths.Add('run.log');
    AssertTrue(FRepo.Error, FRepo.Clean(cnUntracked, Paths));
    AssertFalse(DirectoryExists(FDir + PathDelim + 'newdir'));
    AssertFalse(FileExists(FDir + PathDelim + QuoteName + '.new'));
    AssertTrue(FileExists(FDir + PathDelim + 'new.txt'));
    AssertTrue('not untracked, so not cleaned as one', FileExists(FDir + PathDelim + 'run.log'));

    Paths.Clear;
    Paths.Add('build/');
    AssertTrue(FRepo.Error, FRepo.Clean(cnIgnored, Paths));
    AssertFalse(DirectoryExists(FDir + PathDelim + 'build'));
    AssertTrue(FileExists(FDir + PathDelim + 'run.log'));
    AssertTrue(FRepo.Error, FRepo.CleanPreview(cnAll, Paths));
    Paths.Sort;
    AssertEquals('new.txt|run.log|', Joined(Paths));
  finally
    Paths.Free;
  end;
end;

procedure TGitRepoTest.TestParseTreeEntries;
var
  List: TGittanTreeEntries;
begin
  List := ParseTreeEntries('100644 blob aaa     12'#9'a.txt'#0 +
    '120000 blob bbb      5'#9'link'#0'040000 tree ccc       -'#9'src'#0 +
    '160000 commit ddd       -'#9'sub'#0'100755 blob eee   7'#9'z run.sh'#0 +
    'broken'#0, 'dir');
  AssertEquals(5, Length(List));
  AssertEquals('folders first', 'src', List[0].Name);
  AssertTrue(List[0].Kind = tkFolder);
  AssertEquals(-1, List[0].Size);
  AssertEquals('dir/src', List[0].Path);
  AssertEquals('a.txt', List[1].Name);
  AssertTrue(List[1].Kind = tkFile);
  AssertEquals(12, List[1].Size);
  AssertEquals('aaa', List[1].Id);
  AssertFalse(List[1].Executable);
  AssertTrue(List[2].Kind = tkLink);
  AssertTrue(List[3].Kind = tkSubmodule);
  AssertEquals('z run.sh', List[4].Name);
  AssertTrue(List[4].Executable);
  List := ParseTreeEntries('100644 blob aaa 1'#9'a'#0, '');
  AssertEquals('a', List[0].Path);
end;

procedure TGitRepoTest.TestTreeEntries;
var
  List: TGittanTreeEntries;
  First: string;
  Data: RawByteString;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  First := FRepo.CommitId('HEAD');
  WriteFile('dir sp/new.txt', 'later'#10);
  Git(['rm', '-q', 'del.txt']);
  Git(['add', '.']);
  Commit('later');
  AssertTrue(FRepo.Error, FRepo.TreeEntries(First, '', List));
  AssertEquals(5, Length(List));
  AssertEquals('dir sp', List[0].Name);
  AssertTrue(List[0].Kind = tkFolder);
  AssertEquals('a.txt', List[1].Name);
  AssertEquals(14, List[1].Size);
  AssertEquals('del.txt', List[2].Name);
  AssertTrue(FRepo.Error, FRepo.TreeEntries(First, 'dir sp', List));
  AssertEquals(1, Length(List));
  AssertEquals('dir sp/fil å.txt', List[0].Path);
  AssertTrue(FRepo.TreeEntries('HEAD', 'dir sp', List));
  AssertEquals(2, Length(List));
  AssertTrue(FRepo.FileBlob('del.txt', First, Data));
  AssertEquals('gone'#10, Data);
  AssertFalse('no such folder', FRepo.TreeEntries('HEAD', 'nope', List));
end;

procedure TGitRepoTest.TestCloneFolderName;
begin
  AssertEquals('gittan', CloneFolderName('https://github.com/bjorn/gittan.git'));
  AssertEquals('gittan', CloneFolderName('https://github.com/bjorn/gittan/'));
  AssertEquals('gittan', CloneFolderName('git@github.com:bjorn/gittan.git'));
  AssertEquals('b', CloneFolderName('ssh://git@host.example:2222/a/b.git'));
  AssertEquals('repo', CloneFolderName('/Users/bjorn/repo/.git'));
  AssertEquals('repo', CloneFolderName('C:\repos\repo'));
  AssertEquals('host.example', CloneFolderName('https://host.example:8080/'));
  AssertEquals('host.example', CloneFolderName('ssh://me@host.example'));
  AssertEquals('b', CloneFolderName('  ../b.bundle  '));
  AssertEquals('', CloneFolderName(''));
end;

{ Only the web and mail go to the system: a link in a comment or a README
  may name a scheme that starts an application. }
{ A deadline as the cancel ends a tool that does not answer (an agent's
  --version, which quitting waits for). }
procedure TGitRepoTest.TestDeadlineEndsTool;
{$ifdef unix}
var
  Deadline: TGittanDeadline;
  Output, Err: string;
  Start: QWord;
begin
  Deadline := TGittanDeadline.Create(1);
  try
    Start := GetTickCount64;
    AssertFalse(RunAgentCli('/bin/sh', FDir, ['-c', 'sleep 30'], '', @Deadline.Passed,
      Output, Err, []));
    AssertTrue('ended at the deadline', GetTickCount64 - Start < 10000);
  finally
    Deadline.Free;
  end;
  { A tool that closes its output and goes on: the wait for its exit
    asks the deadline too. }
  Deadline := TGittanDeadline.Create(1);
  try
    Start := GetTickCount64;
    AssertFalse(RunAgentCli('/bin/sh', FDir, ['-c', 'exec >&- 2>&-; sleep 30'], '',
      @Deadline.Passed, Output, Err, []));
    AssertTrue('ended at the deadline, its output closed', GetTickCount64 - Start < 10000);
  finally
    Deadline.Free;
  end;
  { A variable a skip prefix names is not in the tool's environment
    (Copilot's COPILOT_ALLOW_ALL and GITHUB_COPILOT_PROMPT_MODE_*). }
  Deadline := TGittanDeadline.Create(10);
  try
    AssertTrue(Err, RunAgentCli('/bin/sh', FDir, ['-c', 'printf "[%s]" "$HOME"'], '',
      @Deadline.Passed, Output, Err, ['HOM']));
    AssertEquals('[]', Output);
  finally
    Deadline.Free;
  end;
end;
{$else}
begin
  Ignore('not on Windows');
end;
{$endif}

procedure TGitRepoTest.TestIsWebUrl;
begin
  AssertTrue(IsWebUrl('https://github.com/o/r'));
  AssertTrue(IsWebUrl('HTTP://example.com'));
  AssertTrue(IsWebUrl('mailto:a@example.com'));
  AssertFalse(IsWebUrl('file:///Applications/Calculator.app'));
  AssertFalse(IsWebUrl('vscode://file/etc/passwd'));
  AssertFalse(IsWebUrl('javascript:alert(1)'));
  AssertFalse(IsWebUrl('smb://host/share'));
  AssertFalse(IsWebUrl(''));
end;

procedure TGitRepoTest.TestLooksLikeCloneUrl;
begin
  AssertTrue(LooksLikeCloneUrl('https://github.com/a/b.git'));
  AssertTrue(LooksLikeCloneUrl(' git@github.com:a/b.git'#10));
  AssertTrue(LooksLikeCloneUrl('ssh://git@host:22/a/b'));
  AssertTrue(LooksLikeCloneUrl('file:///tmp/b'));
  AssertFalse('a sentence', LooksLikeCloneUrl('see https://github.com/a/b'));
  AssertFalse('two lines', LooksLikeCloneUrl('https://a/b'#10'https://c/d'));
  AssertFalse('a scheme alone', LooksLikeCloneUrl('https://'));
  AssertFalse('a mail address', LooksLikeCloneUrl('me@example.com'));
  AssertFalse('a path', LooksLikeCloneUrl('/Users/bjorn/b'));
  AssertFalse('empty', LooksLikeCloneUrl(''));
end;

procedure TGitRepoTest.TestCloneAndInit;
var
  Target, Err, Fresh: string;
begin
  MakeHistory;
  Target := FDir + '-clone';
  Fresh := FDir + '-new';
  try
    AssertTrue(Err, CloneRepository(FDir, Target, True, Err));
    AssertTrue(FileExists(Target + PathDelim + 'a.txt'));
    AssertTrue(FRepo.Open(Target));
    { The temporary folder may be reached through a link (/var on macOS). }
    AssertEquals(ExtractFileName(Target), ExtractFileName(ExcludeTrailingPathDelimiter(FRepo.Root)));
    AssertEquals('origin', FRepo.PushRemote);
    AssertFalse('the folder is not empty', CloneRepository(FDir, Target, False, Err));
    AssertTrue(Err <> '');
    AssertFalse('no parent', CloneRepository(FDir, Target + PathDelim + 'x' + PathDelim + 'y',
      False, Err));
    AssertFalse('no repository there', CloneRepository(FDir + '-nothing', Fresh, False, Err));
    AssertFalse('git removes what it made', DirectoryExists(Fresh));

    AssertFalse('no folder', InitRepository(Fresh, Err));
    ForceDirectories(Fresh);
    AssertTrue(Err, InitRepository(Fresh, Err));
    AssertTrue(FRepo.Open(Fresh));
    AssertEquals(ExtractFileName(Fresh), ExtractFileName(ExcludeTrailingPathDelimiter(FRepo.Root)));
  finally
    RemoveTree(Target);
    RemoveTree(Fresh);
  end;
end;

procedure TGitRepoTest.TestEditRemotes;
var
  R: TGittanRemotes;
  Err: string;
  Local, Remote: TStringList;
begin
  MakeHistory;
  AssertTrue(FRepo.Open(FDir));
  AssertTrue(FRepo.Error, FRepo.AddRemote('origin', 'https://example.invalid/a.git'));
  AssertFalse('taken', FRepo.AddRemote('origin', 'https://example.invalid/b.git'));
  AssertTrue(FRepo.Error <> '');
  AssertFalse('no name', FRepo.AddRemote('bad name', 'https://example.invalid/b.git'));
  AssertTrue(ReadRemotes(FDir, R, Err));
  AssertEquals(1, Length(R));
  AssertEquals('https://example.invalid/a.git', R[0].Url);
  AssertEquals('https://example.invalid/a.git', R[0].PushUrl);

  AssertTrue(FRepo.Error, FRepo.SetRemoteUrls('origin', 'https://example.invalid/c.git',
    'git@example.invalid:c.git'));
  AssertTrue(ReadRemotes(FDir, R, Err));
  AssertEquals('https://example.invalid/c.git', R[0].Url);
  AssertEquals('git@example.invalid:c.git', R[0].PushUrl);
  AssertTrue(FRepo.Error, FRepo.SetRemoteUrls('origin', 'https://example.invalid/d.git', ''));
  AssertTrue(ReadRemotes(FDir, R, Err));
  AssertEquals('https://example.invalid/d.git', R[0].PushUrl);
  { Two push URLs: only the first is the one edited. }
  Git(['config', '--add', 'remote.origin.pushurl', 'one']);
  Git(['config', '--add', 'remote.origin.pushurl', 'two']);
  AssertTrue(FRepo.Error, FRepo.SetRemoteUrls('origin', 'https://example.invalid/d2.git', 'one'));
  AssertEquals('one'#10'two'#10, Git(['config', '--get-all', 'remote.origin.pushurl']));
  AssertTrue(FRepo.Error, FRepo.SetRemoteUrls('origin', 'https://example.invalid/d2.git', 'three'));
  AssertEquals('three'#10'two'#10, Git(['config', '--get-all', 'remote.origin.pushurl']));
  AssertTrue(FRepo.Error, FRepo.SetRemoteUrls('origin', 'https://example.invalid/d.git', ''));
  AssertEquals('cleared, the URL itself', 'https://example.invalid/d.git'#10'two'#10,
    Git(['config', '--get-all', 'remote.origin.pushurl']));
  Git(['config', '--unset-all', 'remote.origin.pushurl']);
  AssertTrue('without a push URL to unset', FRepo.SetRemoteUrls('origin',
    'https://example.invalid/d.git', 'https://example.invalid/d.git'));
  { The URLs as the config has them, not rewritten: an edit writes
    them back, and a rewritten push URL would become a pushurl. }
  Git(['config', 'url.git@example.invalid:.pushInsteadOf', 'https://example.invalid/']);
  Git(['config', 'url.https://example.invalid/.insteadOf', 'ex:']);
  Git(['remote', 'set-url', 'origin', 'ex:e.git']);
  AssertTrue(ReadRemotes(FDir, R, Err));
  AssertEquals('ex:e.git', R[0].Url);
  AssertEquals('no pushurl of its own', 'ex:e.git', R[0].PushUrl);
  AssertEquals('the web page git reaches', 'https://example.invalid/e', R[0].Web);
  Git(['config', '--unset', 'url.git@example.invalid:.pushInsteadOf']);
  Git(['config', '--unset', 'url.https://example.invalid/.insteadOf']);
  { Two urls (a push to a mirror as well): the first is the one fetch
    takes, which --get alone would not give. }
  Git(['config', '--add', 'remote.' + R[0].Name + '.url', 'https://example.invalid/mirror.git']);
  AssertTrue(ReadRemotes(FDir, R, Err));
  AssertEquals('the first url', 'ex:e.git', R[0].Url);
  Git(['config', '--unset', 'remote.' + R[0].Name + '.url', 'mirror']);
  { A value may hold a line break, which ends no value of -z. }
  Git(['config', '--add', 'remote.' + R[0].Name + '.pushurl', '/tmp/up'#10'stream.git']);
  AssertTrue(ReadRemotes(FDir, R, Err));
  AssertEquals('a line break kept', '/tmp/up'#10'stream.git', R[0].PushUrl);
  Git(['config', '--unset-all', 'remote.' + R[0].Name + '.pushurl']);

  { A rename takes the remote-tracking branches and the upstream along. }
  Git(['update-ref', 'refs/remotes/origin/main', 'HEAD']);
  Git(['config', 'branch.' + FRepo.Branch + '.remote', 'origin']);
  Git(['config', 'branch.' + FRepo.Branch + '.merge', 'refs/heads/main']);
  AssertTrue(FRepo.Error, FRepo.RenameRemote('origin', 'upstream'));
  AssertEquals('upstream/main', FRepo.Upstream(FRepo.Branch));
  Local := TStringList.Create;
  Remote := TStringList.Create;
  try
    AssertTrue(FRepo.Branches(Local, Remote));
    AssertEquals('upstream/main|', Joined(Remote));
    AssertTrue(FRepo.Error, FRepo.RemoveRemote('upstream'));
    AssertTrue(FRepo.Branches(Local, Remote));
    AssertEquals(0, Remote.Count);
    AssertEquals('', FRepo.Upstream(FRepo.Branch));
    AssertFalse('gone', FRepo.RemoveRemote('upstream'));
  finally
    Local.Free;
    Remote.Free;
  end;
  AssertTrue(ReadRemotes(FDir, R, Err));
  AssertEquals(0, Length(R));
end;

procedure TGitRepoTest.TestParseBisectRefs;
var
  Bad: string;
  Good, Skipped: TStringArray;
begin
  ParseBisectRefs('b1 refs/bisect/bad'#10'g1 refs/bisect/good-g1'#10 +
    'g2 refs/bisect/good-g2'#10's1 refs/bisect/skip-s1'#10'odd'#10, Bad, Good, Skipped);
  AssertEquals('b1', Bad);
  AssertEquals(2, Length(Good));
  AssertEquals('g2', Good[1]);
  AssertEquals(1, Length(Skipped));
  AssertEquals('s1', Skipped[0]);
  ParseBisectRefs('', Bad, Good, Skipped);
  AssertEquals('', Bad);
  AssertEquals(0, Length(Good));
end;

{ Eight commits c1..c8, the bug in c5: bad from c5 on. }
procedure TGitRepoTest.TestBisect;
var
  Ids: array[1..8] of string;
  State: TGittanBisect;
  Graph: TGittanGraphCommits;
  i: integer;

  function HasRef(const ARefs: TGittanGraphRefs; const AName: string): boolean;
  var
    Ref: TGittanGraphRef;
  begin
    Result := False;
    for Ref in ARefs do
      if (Ref.Kind = grBisect) and (Ref.Name = AName) then
        Result := True;
  end;

  function Buggy: boolean;
  var
    Text: TStringList;
  begin
    Text := TStringList.Create;
    try
      Text.LoadFromFile(FDir + PathDelim + 'n.txt');
      Result := StrToInt(Trim(Text.Text)) >= 5;
    finally
      Text.Free;
    end;
  end;

begin
  Git(['init', '-q']);
  for i := 1 to 8 do
  begin
    WriteFile('n.txt', IntToStr(i) + #10);
    Commit('c' + IntToStr(i));
  end;
  AssertTrue(FRepo.Open(FDir));
  for i := 8 downto 1 do
    Ids[i] := FRepo.CommitId('HEAD~' + IntToStr(8 - i));
  AssertEquals('', FRepo.Operation);

  { Started with the bad commit alone, it waits for a good one. }
  AssertTrue(FRepo.Error, FRepo.BisectStart(Ids[8], ''));
  AssertEquals('bisecting', FRepo.Operation);
  AssertTrue(FRepo.BisectState(State));
  AssertEquals(Ids[8], State.Bad);
  AssertEquals(0, Length(State.Good));
  AssertEquals(-1, State.Left);
  AssertTrue(FRepo.GraphCommits(Graph));
  AssertTrue('the graph shows the mark', HasRef(Graph[0].Refs, 'bad'));
  AssertTrue(FRepo.Error, FRepo.BisectMark(Ids[1], bmGood));
  AssertTrue(FRepo.BisectState(State));
  AssertEquals(6, State.Left);
  AssertTrue('git checked out one to test', FRepo.CommitId('HEAD') <> Ids[8]);

  { Marking what is checked out leads to c5. }
  for i := 1 to 8 do
  begin
    if State.Found <> '' then
      Break;
    if Buggy then
      AssertTrue(FRepo.Error, FRepo.BisectMark('HEAD', bmBad))
    else
      AssertTrue(FRepo.Error, FRepo.BisectMark('HEAD', bmGood));
    AssertTrue(FRepo.BisectState(State));
  end;
  AssertEquals(Ids[5], State.Found);
  AssertEquals('c5', State.Subject);
  AssertEquals(0, State.Left);
  AssertFalse('a bad commit is not good too', FRepo.BisectMark(Ids[5], bmGood));
  AssertTrue(FRepo.Error, FRepo.BisectEnd);
  AssertEquals('', FRepo.Operation);
  AssertEquals(Ids[8], FRepo.CommitId('HEAD'));

  { Skipping the neighbours of the bug leaves suspects instead. }
  AssertTrue(FRepo.Error, FRepo.BisectStart(Ids[8], Ids[1]));
  AssertTrue(FRepo.Error, FRepo.BisectMark(Ids[3], bmGood));
  AssertTrue(FRepo.Error, FRepo.BisectMark(Ids[7], bmBad));
  AssertTrue(FRepo.Error, FRepo.BisectMark(Ids[4], bmSkip));
  AssertTrue(FRepo.Error, FRepo.BisectMark(Ids[6], bmBad));
  AssertTrue(FRepo.BisectState(State));
  AssertEquals(1, State.Left);
  AssertTrue('only skipped ones left counts as marked', FRepo.BisectMark(Ids[5], bmSkip));
  AssertTrue(FRepo.BisectState(State));
  AssertEquals(0, State.Left);
  AssertEquals('', State.Found);
  AssertEquals(3, Length(State.Suspects));
  AssertEquals(Ids[6], State.Suspects[2]);
  AssertTrue(FRepo.Error, FRepo.BisectEnd);
  AssertEquals('', FRepo.Operation);
end;

procedure TGitRepoTest.TestIsMailPatch;
begin
  AssertTrue(IsMailPatch('From 1234abcd Mon Sep 17 00:00:00 2001'#10'From: A <a@b>'#10));
  AssertTrue('blank lines first', IsMailPatch(#10#10'From 1234 Mon'#10));
  AssertTrue('a header alone', IsMailPatch('Date: today'#10'From: A <a@b>'#10 +
    'Subject: [PATCH] x'#10'  folded on'#10#10'body'#10));
  AssertTrue('any case', IsMailPatch('FROM: A'#10'SUBJECT: x'#10));
  AssertFalse('no subject', IsMailPatch('From: A <a@b>'#10#10'Subject: x'#10));
  AssertFalse('a plain diff', IsMailPatch('diff --git a/x b/x'#10'--- a/x'#10'+++ b/x'#10));
  AssertFalse('the header ends at a line that is none', IsMailPatch('From: A'#10 +
    'not a header'#10'Subject: x'#10));
  AssertFalse(IsMailPatch(''));
  AssertFalse(IsMailPatchFile(FDir + PathDelim + 'missing.patch'));
end;

procedure TGitRepoTest.TestPatches;
var
  First, Second, Last, Out: string;
  Commits: TGittanPatchCommits;
  Files, One: TStringList;
  Conflicts: boolean;
  Applied: integer;
begin
  MakeHistory;
  Git(['config', 'user.name', 'Gittan Test']);
  Git(['config', 'user.email', 'test@example.invalid']);
  AssertTrue(FRepo.Open(FDir));
  First := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('a.txt', 'one'#10'TWO'#10'three'#10);
  Commit('second');
  Second := Trim(Git(['rev-parse', 'HEAD']));
  WriteFile('b.txt', 'b'#10);
  Commit('third');
  Last := Trim(Git(['rev-parse', 'HEAD']));

  AssertTrue(FRepo.Error, FRepo.PatchCommits('', Last, Commits));
  AssertEquals(1, Length(Commits));
  AssertEquals('third', Commits[0].Subject);
  AssertEquals(Last, Commits[0].Hash);
  AssertTrue(FRepo.Error, FRepo.PatchCommits(Second, Last, Commits));
  AssertEquals(2, Length(Commits));
  AssertEquals('oldest first', 'second', Commits[0].Subject);
  AssertTrue(FRepo.Error, FRepo.PatchCommits(First, Last, Commits));
  AssertEquals('from the root commit', 3, Length(Commits));
  AssertEquals('files', Commits[0].Subject);

  Out := FDir + PathDelim + 'out';
  Files := TStringList.Create;
  One := TStringList.Create;
  try
    AssertTrue(FRepo.Error, FRepo.FormatPatches('', Last, Out + '1', True, Files));
    AssertEquals(2, Files.Count);
    AssertEquals('0000-cover-letter.patch', ExtractFileName(Files[0]));
    AssertEquals('0001-third.patch', ExtractFileName(Files[1]));
    AssertTrue(FRepo.Error, FRepo.FormatPatches(First, Last, Out + '2', False, Files));
    AssertEquals('from the root commit', 3, Files.Count);
    AssertTrue(FRepo.Error, FRepo.FormatPatches(Second, Last, Out, False, Files));
    AssertEquals(2, Files.Count);
    AssertEquals('0001-second.patch', ExtractFileName(Files[0]));
    AssertEquals('0002-third.patch', ExtractFileName(Files[1]));
    AssertTrue(FileExists(Files[1]));
    AssertTrue(IsMailPatchFile(Files[0]));
    { A folder given relative is the root's, not this process's. }
    AssertTrue(FRepo.Error, FRepo.FormatPatches(Second, Last, 'rel', False, One));
    AssertEquals(2, One.Count);
    { Root has git's slashes on Windows; the names are expanded. }
    AssertEquals(ExpandFileName(IncludeTrailingPathDelimiter(FRepo.Root) + 'rel' + PathDelim +
      '0001-second.patch'), One[0]);
    AssertTrue(FileExists(One[0]));
    One.Clear;

    { Committed, as their author made them. }
    Git(['reset', '-q', '--hard', First]);
    AssertTrue(FRepo.Error, FRepo.ApplyPatches(Files, True, Conflicts, Applied));
    AssertEquals(2, Applied);
    AssertEquals('third'#10'second'#10'files'#10, Git(['log', '--format=%s']));

    { Into the work tree alone. }
    Git(['reset', '-q', '--hard', First]);
    AssertTrue(FRepo.Error, FRepo.ApplyPatches(Files, False, Conflicts, Applied));
    AssertEquals(2, Applied);
    AssertFalse(Conflicts);
    AssertEquals(First, Trim(Git(['rev-parse', 'HEAD'])));
    AssertEquals(' M a.txt'#10'?? b.txt'#10, Git(['status', '--porcelain', '--',
      'a.txt', 'b.txt']));

    { Changed but not staged, what --3way alone would refuse. }
    Git(['reset', '-q', '--hard', First]);
    Git(['clean', '-q', '-f', 'b.txt']);
    WriteFile('a.txt', 'one'#10'two'#10'three'#10'four'#10);
    One.Add(Files[0]);
    AssertTrue(FRepo.Error, FRepo.ApplyPatches(One, False, Conflicts, Applied));
    AssertEquals(1, Applied);

    { A patch that does not fit merges with conflicts; the rest wait. }
    Git(['reset', '-q', '--hard', First]);
    WriteFile('a.txt', 'one'#10'deux'#10'three'#10);
    Commit('deux');
    AssertFalse(FRepo.ApplyPatches(Files, False, Conflicts, Applied));
    AssertTrue(Conflicts);
    AssertEquals(1, Applied);
    AssertFalse('the second waits', FileExists(FDir + PathDelim + 'b.txt'));
    AssertTrue(Pos('a.txt', Git(['ls-files', '-u'])) > 0);
    AssertEquals('', FRepo.Operation);

    { An am stops there, for the Commit section to carry on. }
    Git(['reset', '-q', '--hard']);
    AssertFalse(FRepo.ApplyPatches(Files, True, Conflicts, Applied));
    AssertTrue(Conflicts);
    AssertEquals(0, Applied);
    AssertEquals('applying patches', FRepo.Operation);
    AssertTrue(FRepo.Error, FRepo.AbortOperation);
    AssertEquals('', FRepo.Operation);
    AssertEquals('deux', Trim(Git(['log', '-1', '--format=%s'])));
  finally
    One.Free;
    Files.Free;
  end;
end;

initialization
  Randomize;
  { CI's Intel macOS leg leaves this suite out (GITTAN_SKIP_GIT_REPO_TESTS
    set): under Rosetta its hundreds of git processes take ten minutes
    where the arm64 leg, which runs it, takes one. }
  if GetEnvironmentVariable('GITTAN_SKIP_GIT_REPO_TESTS') = '' then
    RegisterTest(TGitRepoTest);
end.
