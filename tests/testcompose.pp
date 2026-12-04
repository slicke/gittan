unit testcompose;

{** Tests of gittan.compose: the changes of a file as blocks, the plan
  kept in step with them, what a commit of the plan leaves out, and the
  plan read from an agent's answer. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.keep, gittan.leaveout, gittan.compose;

type
  TComposeTest = class(TTestCase)
  private
    FLines: TStringList;
    procedure Lines(const ADiff: array of string);
    { a.pas with two blocks, b.pas whole and README.md with one block. }
    function Sample: TGittanChanges;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestBlocks;
    procedure TestWhole;
    procedure TestNames;
    procedure TestLeftOut;
    procedure TestMove;
    procedure TestOnePerFile;
    procedure TestSync;
    procedure TestInput;
    procedure TestParse;
    procedure TestParseCase;
  end;

implementation

procedure TComposeTest.SetUp;
begin
  FLines := TStringList.Create;
end;

procedure TComposeTest.TearDown;
begin
  FLines.Free;
end;

procedure TComposeTest.Lines(const ADiff: array of string);
var
  s: string;
begin
  FLines.Clear;
  for s in ADiff do
    FLines.Add(s);
end;

function TComposeTest.Sample: TGittanChanges;
var
  More: TGittanChanges;
begin
  Lines([' one', '-two', '+TWO', ' three', ' four', ' five', ' six', ' seven', ' eight',
    ' nine', '+ten']);
  Result := FileChangesOf('src/a.pas', FLines, True, 2, 1);
  More := FileChangesOf('src/b.pas', nil, False, 4, 0);
  Insert(More[0], Result, Length(Result));
  Lines([' # Title', '-old', '+new']);
  More := FileChangesOf('README.md', FLines, True, 1, 1);
  Insert(More[0], Result, Length(Result));
end;

procedure TComposeTest.TestBlocks;
var
  C: TGittanChanges;
begin
  C := Sample;
  AssertEquals(4, Length(C));
  AssertEquals(1, C[0].Block);
  AssertEquals(2, C[0].Line);
  AssertEquals(1, C[0].Added);
  AssertEquals(1, C[0].Deleted);
  AssertEquals(1, Length(C[0].Pairs));
  AssertEquals('two', C[0].Pairs[0].Old);
  AssertEquals('TWO', C[0].Pairs[0].New);
  AssertEquals('three lines of context, not into the next block',
    '@@ line 2 @@'#10' one'#10'-two'#10'+TWO'#10' three'#10' four'#10' five'#10, C[0].Text);
  AssertEquals(2, C[1].Block);
  AssertEquals(10, C[1].Line);
  AssertFalse(C[1].Pairs[0].HasOld);
  AssertEquals('@@ line 10 @@'#10' seven'#10' eight'#10' nine'#10'+ten'#10, C[1].Text);
  AssertEquals('a file to split with one block is a block', 1, C[3].Block);
end;

procedure TComposeTest.TestWhole;
var
  C: TGittanChanges;
  i: integer;
begin
  Lines([' a', '-b', '+B', ' c', '+d']);
  C := FileChangesOf('x', FLines, False, 2, 1);
  AssertEquals(1, Length(C));
  AssertEquals(0, C[0].Block);
  AssertEquals(0, Length(C[0].Pairs));
  AssertEquals(2, C[0].Added);
  AssertEquals('@@ line 2 @@'#10' a'#10'-b'#10'+B'#10' c'#10'@@ line 4 @@'#10' c'#10'+d'#10,
    C[0].Text);
  C := FileChangesOf('bin', nil, True, 0, 0);
  AssertEquals('no diff, one change', 1, Length(C));
  AssertEquals('', C[0].Text);
  FLines.Clear;
  for i := 1 to 500 do
    FLines.Add('+line');
  C := FileChangesOf('new', FLines, False, 500, 0);
  FLines.Text := C[0].Text;
  AssertEquals('cut, with a line that says so', ComposeWholeLines + 1, FLines.Count);
end;

procedure TComposeTest.TestNames;
var
  C: TGittanChanges;
begin
  C := Sample;
  AssertEquals('src/a.pas#1', ChangeName(C, 0));
  AssertEquals('src/a.pas#2', ChangeName(C, 1));
  AssertEquals('src/b.pas', ChangeName(C, 2));
  AssertEquals('the only block of its file', 'README.md', ChangeName(C, 3));
end;

procedure TComposeTest.TestLeftOut;
var
  C: TGittanChanges;
  Plan: TGittanComposePlan;
  Left: TGittanKeepArray;
  Paths: TStringArray;
  Res: RawByteString;
  Found: integer;
  Err: string;
begin
  C := Sample;
  Plan := OneCommitPlan(C, 'All');
  AssertEquals(0, Length(PlanLeftOut(Plan, 0, 'src/a.pas')));
  { By path: README.md, src/a.pas#1, src/a.pas#2, src/b.pas. }
  AssertEquals(2, Plan[0].Changes[2].Block);
  AssertEquals(1, MoveChange(Plan, 0, 2, 1));
  Paths := PlanPaths(Plan, 0);
  AssertEquals(3, Length(Paths));
  Paths := PlanPaths(Plan, 1);
  AssertEquals('a file once', 1, Length(Paths));
  AssertEquals('src/a.pas', Paths[0]);
  Left := PlanLeftOut(Plan, 0, 'src/a.pas');
  AssertEquals(1, Length(Left));
  AssertEquals('ten', Left[0].New);
  AssertEquals(0, Length(PlanLeftOut(Plan, 0, 'README.md')));
  { The first commit's text of the file: the second block as HEAD has it. }
  Lines([' one', '-two', '+TWO', ' three', '+ten']);
  AssertTrue(LeaveOutText('one'#10'TWO'#10'three'#10'ten'#10, FLines, Left, Res, Found, Err));
  AssertEquals('one'#10'TWO'#10'three'#10, Res);
  Left := PlanLeftOut(Plan, 1, 'src/a.pas');
  AssertEquals('two', Left[0].Old);
end;

procedure TComposeTest.TestMove;
var
  Plan: TGittanComposePlan;
begin
  Plan := OneCommitPlan(Sample, 'All');
  AssertEquals('nowhere', -1, MoveChange(Plan, 0, 0, 0));
  AssertEquals('no such change', -1, MoveChange(Plan, 0, 9, 1));
  AssertEquals('a new commit', 1, MoveChange(Plan, 0, 3, 1));
  AssertEquals(2, Length(Plan));
  AssertEquals('', Plan[1].Message);
  AssertEquals('src/b.pas', Plan[1].Changes[0].Path);
  AssertEquals('its only change into a new one', -1, MoveChange(Plan, 1, 0, 2));
  Plan[1].Message := 'B';
  AssertEquals(0, MoveCommit(Plan, 1, -1));
  AssertEquals('B', Plan[0].Message);
  AssertEquals('at the top already', 0, MoveCommit(Plan, 0, -1));
  { The last change of a commit moved away: the commit goes, and the
    one it went to has another index. }
  AssertEquals(0, MoveChange(Plan, 0, 0, 1));
  AssertEquals(1, Length(Plan));
  AssertEquals('All', Plan[0].Message);
  AssertEquals(4, Length(Plan[0].Changes));
end;

procedure TComposeTest.TestOnePerFile;
var
  Plan: TGittanComposePlan;
begin
  Plan := OnePerFilePlan(Sample);
  AssertEquals(3, Length(Plan));
  AssertEquals('README.md', Plan[0].Changes[0].Path);
  AssertEquals('both blocks of the file', 2, Length(Plan[1].Changes));
  AssertEquals('src/a.pas', Plan[1].Changes[1].Path);
  AssertEquals('src/b.pas', Plan[2].Changes[0].Path);
  AssertEquals('', Plan[1].Message);
  AssertEquals(0, Length(OnePerFilePlan(nil)));
end;

procedure TComposeTest.TestSync;
var
  C, Now: TGittanChanges;
  Plan: TGittanComposePlan;
begin
  C := Sample;
  Plan := OneCommitPlan(C, 'First');
  MoveChange(Plan, 0, 2, 1); //src/a.pas#2 to a second commit
  Plan[1].Message := 'Second';
  { The first commit is made: only the second block of a.pas is left,
    the first of its file now, and a new file has come. }
  Lines([' one', ' TWO', ' three', '+ten']);
  Now := FileChangesOf('src/a.pas', FLines, True, 1, 0);
  Insert(FileChangesOf('new.txt', nil, False, 3, 0)[0], Now, 1);
  SyncPlan(Plan, Now);
  AssertEquals(2, Length(Plan));
  AssertEquals('Second', Plan[0].Message);
  AssertEquals(1, Length(Plan[0].Changes));
  AssertEquals('renumbered', 1, Plan[0].Changes[0].Block);
  AssertEquals(4, Plan[0].Changes[0].Line);
  AssertEquals('what no commit has, in one without a message', '', Plan[1].Message);
  AssertEquals('new.txt', Plan[1].Changes[0].Path);
  { Into the last commit while it has no message. }
  Insert(FileChangesOf('more.txt', nil, False, 1, 0)[0], Now, 2);
  SyncPlan(Plan, Now);
  AssertEquals(2, Length(Plan));
  AssertEquals(2, Length(Plan[1].Changes));
  AssertEquals('by path', 'more.txt', Plan[1].Changes[0].Path);
  SyncPlan(Plan, nil);
  AssertEquals(0, Length(Plan));
end;

procedure TComposeTest.TestInput;
var
  Text: string;
begin
  Text := ComposeInput(Sample);
  AssertTrue(Pos('=== src/a.pas#1' + LineEnding + '@@ line 2 @@'#10' one'#10'-two', Text) > 0);
  AssertTrue(Pos('=== src/b.pas' + LineEnding + '(no text to show', Text) > 0);
  AssertTrue(Pos('The names:' + LineEnding + 'src/a.pas#1' + LineEnding + 'src/a.pas#2' +
    LineEnding + 'src/b.pas' + LineEnding + 'README.md' + LineEnding, Text) > 0);
end;

procedure TComposeTest.TestParse;
var
  C: TGittanChanges;
  Plan: TGittanComposePlan;
begin
  C := Sample;
  AssertTrue(ParseComposePlan('The plan:'#10'```json'#10'[{"changes": ["src/a.pas#2", ' +
    '"./src/b.pas"], "message": "Add ten\n\nBecause."}, {"changes": ["b/src/a.pas", ' +
    '"src/b.pas", "nowhere.pas", "src/a.pas#7"], "message": "Shout"}, {"changes": ' +
    '["gone.pas"], "message": "Nothing"}]'#10'```', C, 10, Plan));
  AssertEquals('the empty one dropped, the left out added', 3, Length(Plan));
  AssertEquals(2, Length(Plan[0].Changes));
  AssertEquals(2, Plan[0].Changes[0].Block);
  AssertEquals('src/b.pas', Plan[0].Changes[1].Path);
  AssertEquals('Add ten'#10#10'Because.', Plan[0].Message);
  AssertEquals('the file''s path is what is left of it', 1, Length(Plan[1].Changes));
  AssertEquals(1, Plan[1].Changes[0].Block);
  AssertEquals('README.md', Plan[2].Changes[0].Path);
  AssertEquals('', Plan[2].Message);
  AssertTrue('nothing planned', ParseComposePlan('[]', C, 10, Plan));
  AssertEquals(1, Length(Plan));
  AssertEquals(4, Length(Plan[0].Changes));
  AssertTrue('files, as the plan was once asked for', ParseComposePlan(
    '[{"files": ["src/a.pas", "src/b.pas", "README.md#1"], "message": "All"}]', C, 10, Plan));
  AssertEquals(1, Length(Plan));
  AssertEquals(4, Length(Plan[0].Changes));
  AssertTrue(ParseComposePlan('[{"changes": ["src/a.pas#1"], "message": "1"}, ' +
    '{"changes": ["src/a.pas#2"], "message": "2"}, {"changes": ["src/b.pas"], ' +
    '"message": "3"}]', C, 2, Plan));
  AssertEquals('two read, the rest in one more', 3, Length(Plan));
  AssertEquals('', Plan[2].Message);
  AssertEquals(2, Length(Plan[2].Changes));
  AssertFalse(ParseComposePlan('Commit it all at once.', C, 10, Plan));
  AssertFalse(ParseComposePlan('[not json]', C, 10, Plan));
end;

procedure TComposeTest.TestParseCase;
var
  C: TGittanChanges;
  Plan: TGittanComposePlan;
begin
  C := Sample;
  AssertTrue(ParseComposePlan('[{"changes": ["SRC/A.pas#1", "readme.md"], "message": "x"}]',
    C, 10, Plan));
  AssertEquals(2, Length(Plan[0].Changes));
  AssertEquals('the list''s spelling', 'README.md', Plan[0].Changes[0].Path);
  AssertEquals('src/a.pas', Plan[0].Changes[1].Path);
  { Two paths that differ in case alone: each as spelled, a third
    spelling neither. }
  Insert(FileChangesOf('src/B.pas', nil, False, 1, 0)[0], C, Length(C));
  AssertTrue(ParseComposePlan('[{"changes": ["src/B.pas"], "message": "Big"}, ' +
    '{"changes": ["SRC/b.PAS", "src/b.pas"], "message": "Small"}]', C, 10, Plan));
  AssertEquals('src/B.pas', Plan[0].Changes[0].Path);
  AssertEquals('the ambiguous one skipped', 1, Length(Plan[1].Changes));
  AssertEquals('src/b.pas', Plan[1].Changes[0].Path);
  { A path with a # in it is a path first. }
  C := FileChangesOf('notes#2', nil, False, 1, 0);
  AssertTrue(ParseComposePlan('[{"changes": ["notes#2"], "message": "n"}]', C, 10, Plan));
  AssertEquals('n', Plan[0].Message);
end;

initialization
  RegisterTest(TComposeTest);

end.
