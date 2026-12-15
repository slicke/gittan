unit testlastcommits;

{** Tests of gittan.lastcommits: the log's fields told apart, and the
  last commit of each entry of a folder in a repository made for the
  test (a folder by the files inside it, a file added by the first
  commit, one settled in a merge, names with spaces and brackets, and
  the history read in two batches). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.git, gittan.lastcommits, testhelpers;

type
  TLastCommitsTest = class(TTestCase)
  private
    FDir: string;
    procedure Git(const AArgs: array of string);
    procedure WriteFile(const AName, AText: string);
    procedure Commit(const AMessage: string);
    function Read(const AFolder: string; const ANames: TStringArray;
      ASkip, AMax: integer; out AMore: boolean): TGittanLastCommits;
    function Cancel: boolean;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestParse;
    procedure TestRead;
    procedure TestMerge;
  end;

implementation

procedure TLastCommitsTest.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-lastcommits-' +
    IntToStr(GetProcessID) + '-' + IntToStr(Random(MaxInt));
  ForceDirectories(FDir);
  Git(['init', '-q', '-b', 'main']);
  Git(['config', 'user.name', 'Test']);
  Git(['config', 'user.email', 'test@example.com']);
end;

procedure TLastCommitsTest.TearDown;
begin
  RemoveTree(FDir);
end;

function TLastCommitsTest.Cancel: boolean;
begin
  Result := True;
end;

procedure TLastCommitsTest.Git(const AArgs: array of string);
var
  Output, Err: string;
begin
  if not RunGitIn(FDir, AArgs, Output, Err) then
    Fail('git ' + AArgs[0] + ' failed: ' + Err);
end;

procedure TLastCommitsTest.WriteFile(const AName, AText: string);
var
  FileName: string;
  Stream: TFileStream;
begin
  FileName := IncludeTrailingPathDelimiter(FDir) + SetDirSeparators(AName);
  ForceDirectories(ExtractFileDir(FileName));
  Stream := TFileStream.Create(FileName, fmCreate);
  try
    Stream.WriteBuffer(AText[1], Length(AText));
  finally
    Stream.Free;
  end;
end;

procedure TLastCommitsTest.Commit(const AMessage: string);
begin
  Git(['add', '-A']);
  Git(['commit', '-q', '-m', AMessage]);
end;

function TLastCommitsTest.Read(const AFolder: string; const ANames: TStringArray;
  ASkip, AMax: integer; out AMore: boolean): TGittanLastCommits;
var
  Error: string;
begin
  if not ReadLastCommits(FDir, 'HEAD', AFolder, ANames, ASkip, AMax, nil, Result,
    AMore, Error) then
    Fail('git log failed: ' + Error);
end;

procedure TLastCommitsTest.TestParse;
var
  List: TGittanLastCommits;
  Count: integer;
begin
  { A merge with no names of its own, then two commits. }
  List := ParseLastCommits(#1'm'#0'30'#0'Merge'#0#0#1'b'#0'20'#0'Second'#0#10'src/a.pp'#0 +
    'readme'#0#0#1'a'#0'10'#0'First'#0#10'src/b.pp'#0'old'#0, '',
    ['src', 'readme', 'old', 'gone'], Count);
  AssertEquals(3, Count);
  AssertEquals('b', List[0].Hash);
  AssertEquals('Second', List[0].Subject);
  AssertEquals(20, List[0].Time);
  AssertEquals('b', List[1].Hash);
  AssertEquals('a', List[2].Hash);
  AssertEquals('not in the log', '', List[3].Hash);
  List := ParseLastCommits(#1'b'#0'20'#0#0#10'src/sub/a'#0'srcs/x'#0'x'#0, 'src',
    ['sub', 'x'], Count);
  AssertEquals('b', List[0].Hash);
  AssertEquals('an empty subject', '', List[0].Subject);
  AssertEquals('outside the folder', '', List[1].Hash);
  List := ParseLastCommits('', '', ['a'], Count);
  AssertEquals(0, Count);
  AssertEquals(1, Length(List));
end;

procedure TLastCommitsTest.TestRead;
var
  List: TGittanLastCommits;
  More: boolean;
  Error: string;
begin
  WriteFile('a.txt', 'one');
  WriteFile('dir sp/[x].txt', 'one');
  WriteFile('dir sp/å.txt', 'one');
  Commit('first');
  WriteFile('dir sp/[x].txt', 'two');
  Commit('second');
  WriteFile('b.txt', 'one');
  Commit('third');
  List := Read('', ['dir sp', 'a.txt', 'b.txt'], 0, 100, More);
  AssertFalse(More);
  AssertEquals('second', List[0].Subject);
  AssertEquals('the first commit', 'first', List[1].Subject);
  AssertEquals('third', List[2].Subject);
  AssertTrue(List[2].Time > 0);
  List := Read('dir sp', ['[x].txt', 'å.txt'], 0, 100, More);
  AssertEquals('second', List[0].Subject);
  AssertEquals('first', List[1].Subject);
  { In batches: the first does not reach a.txt. }
  List := Read('', ['a.txt', 'b.txt'], 0, 1, More);
  AssertTrue(More);
  AssertEquals('', List[0].Hash);
  AssertEquals('third', List[1].Subject);
  List := Read('', ['a.txt'], 1, 100, More);
  AssertFalse(More);
  AssertEquals('first', List[0].Subject);
  AssertFalse('ended', ReadLastCommits(FDir, 'HEAD', '', ['a.txt'], 0, 100, @Cancel,
    List, More, Error));
  AssertFalse('no such commit', ReadLastCommits(FDir, 'nope', '', ['a.txt'], 0, 100, nil,
    List, More, Error));
end;

procedure TLastCommitsTest.TestMerge;
var
  List: TGittanLastCommits;
  More: boolean;
  Output, Err: string;
begin
  WriteFile('a.txt', 'one');
  WriteFile('b.txt', 'one');
  Commit('first');
  Git(['switch', '-q', '-c', 'side']);
  WriteFile('a.txt', 'side');
  WriteFile('b.txt', 'side');
  Commit('on the side');
  Git(['switch', '-q', 'main']);
  WriteFile('a.txt', 'main');
  Commit('on main');
  { A conflict, settled in the merge as neither side had it. }
  AssertFalse(RunGitIn(FDir, ['merge', '-q', 'side'], Output, Err));
  WriteFile('a.txt', 'both');
  Commit('the merge');
  List := Read('', ['a.txt', 'b.txt'], 0, 100, More);
  AssertEquals('the merge', List[0].Subject);
  AssertEquals('on the side', List[1].Subject);
end;

initialization
  RegisterTest(TLastCommitsTest);
end.
