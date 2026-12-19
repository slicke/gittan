unit testcompose;

{** Tests of gittan.compose: the changes of a file as blocks, the plan
  kept in step with them, what a commit of the plan leaves out, and the
  plan read from an agent's answer. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, StrUtils, fpcunit, testregistry, gittan.keep, gittan.leaveout, gittan.compose,
  gittan.textfile, fpjson;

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
    procedure TestSyncTwins;
    procedure TestSyncTwinsUnsure;
    procedure TestSyncSwapped;
    procedure TestSyncWholeToBlocks;
    procedure TestSyncWholeEdited;
    procedure TestPlanPaths;
    procedure TestWholeNotShown;
    procedure TestChangeLost;
    procedure TestSyncRedrawn;
    procedure TestSyncBlocksToWhole;
    procedure TestSyncWholeToTwo;
    procedure TestSyncMany;
    procedure TestSyncManyFirstGone;
    procedure TestSyncManyMoved;
    procedure TestSyncManyDistinct;
    procedure TestSyncManyAlike;
    procedure TestChangeLostManyAlike;
    procedure TestParseManyDescending;
    procedure TestWholeCut;
    procedure TestNoNewline;
    procedure TestNoNewlineLost;
    procedure TestCrLost;
    procedure TestFindJSONArray;
    procedure TestInput;
    procedure TestParse;
    procedure TestParseCase;
    procedure TestParseNames;
    procedure TestLineBreakName;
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

{ A file past the limit of files diffed is planned whole; once a commit
  before it brings it within the limit it comes in blocks, and those
  stay in the commit the file was in. }
procedure TComposeTest.TestSyncWholeToBlocks;
var
  Now, Part: TGittanChanges;
  Plan: TGittanComposePlan;
begin
  Now := nil;
  Insert(FileChangesOf('a.txt', nil, False, 1, 0)[0], Now, 0);
  Insert(FileChangesOf('z.pas', nil, False, 2, 0)[0], Now, 1);
  Plan := OnePerFilePlan(Now);
  Plan[0].Message := 'A';
  Plan[1].Message := 'Z';
  Lines(['+one', ' two', ' three', ' four', ' five', ' six', ' seven', ' eight', '+nine']);
  Part := FileChangesOf('z.pas', FLines, True, 2, 0);
  AssertEquals(2, Length(Part));
  Now := nil;
  Insert(FileChangesOf('a.txt', nil, False, 1, 0)[0], Now, 0);
  Insert(Part[0], Now, 1);
  Insert(Part[1], Now, 2);
  SyncPlan(Plan, Now);
  AssertEquals('no commit without a message', 2, Length(Plan));
  AssertEquals('Z', Plan[1].Message);
  AssertEquals(2, Length(Plan[1].Changes));
  AssertEquals(1, Plan[1].Changes[0].Block);
  AssertEquals(2, Plan[1].Changes[1].Block);
end;

{ A file taken whole is the same change after an edit (SameChange), and
  SyncPlan keeps it; SameShown tells Commit All it is not what was
  reviewed. }
procedure TComposeTest.TestSyncWholeEdited;
var
  Shown, Now: TGittanChanges;
  Plan: TGittanComposePlan;
begin
  Lines([' one', '-two', '+TWO']);
  Shown := FileChangesOf('a.txt', FLines, False, 1, 1);
  Plan := OneCommitPlan(Shown, 'Shout');
  SyncPlan(Plan, Shown);
  AssertTrue('as shown', SameShown(Shown[0], Plan[0].Changes[0]));
  Lines([' one', '-two', '+TWO', '+secret']);
  Now := FileChangesOf('a.txt', FLines, False, 2, 1);
  SyncPlan(Plan, Now);
  AssertEquals('kept', 1, Length(Plan));
  AssertEquals(1, Length(Plan[0].Changes));
  AssertTrue(SameChange(Shown[0], Plan[0].Changes[0]));
  AssertFalse('edited', SameShown(Shown[0], Plan[0].Changes[0]));
  { The same counts, another text. }
  Lines([' one', '-two', '+Two']);
  Now := FileChangesOf('a.txt', FLines, False, 1, 1);
  AssertFalse(SameShown(Shown[0], Now[0]));
  { A text not read, past the files diffed, is told by the counts. }
  Now := FileChangesOf('a.txt', nil, False, 1, 1);
  AssertTrue(SameShown(Now[0], Shown[0]));
  Now := FileChangesOf('a.txt', nil, False, 2, 1);
  AssertFalse(SameShown(Now[0], Shown[0]));
end;

procedure TComposeTest.TestPlanPaths;
var
  C: TGittanChanges;
  Plan: TGittanComposePlan;
  Paths: TStringArray;
begin
  C := Sample;
  { src/a.pas in two blocks, then src/b.pas. }
  Plan := OneCommitPlan(Copy(C, 0, 3), 'Two files');
  Paths := PlanPaths(Plan, 0);
  AssertEquals('a file once', 2, Length(Paths));
  AssertEquals('src/a.pas', Paths[0]);
  AssertEquals('src/b.pas', Paths[1]);
  AssertEquals('no such commit', 0, Length(PlanPaths(Plan, 1)));
end;

procedure TComposeTest.TestWholeNotShown;
var
  Shown, Now: TGittanChanges;
begin
  Lines([' one', '-two', '+TWO']);
  Shown := FileChangesOf('a.txt', FLines, False, 1, 1);
  Insert(Sample[0], Shown, Length(Shown));
  Now := Copy(Shown);
  AssertEquals('as shown', '', WholeNotShown(Shown, Now));
  Lines([' one', '-two', '+TWO', '+secret']);
  Now[0] := FileChangesOf('a.txt', FLines, False, 2, 1)[0];
  AssertEquals('edited', 'a.txt', WholeNotShown(Shown, Now));
  { src/a.pas was shown in blocks: whole now, it was not shown so. }
  Now := FileChangesOf('src/a.pas', nil, False, 2, 1);
  AssertEquals('shown in blocks', 'src/a.pas', WholeNotShown(Shown, Now));
  AssertEquals('blocks are passed over', '', WholeNotShown(Shown, Copy(Sample, 0, 2)));
  AssertEquals('not shown', 'new.txt',
    WholeNotShown(Shown, FileChangesOf('new.txt', nil, False, 1, 0)));
end;

procedure TComposeTest.TestChangeLost;
var
  C, Now: TGittanChanges;
begin
  C := Sample;
  AssertEquals('each there', '', ChangeLost(C, C));
  { The second block of src/a.pas edited: its pairs are others. }
  Now := Copy(C);
  Lines([' one', '-two', '+TWO', ' three', ' four', ' five', ' six', ' seven', ' eight',
    ' nine', '+TEN']);
  Now[1] := FileChangesOf('src/a.pas', FLines, True, 2, 1)[1];
  AssertEquals('a block edited', 'src/a.pas', ChangeLost(C, Now));
  { Undone. }
  Now := Copy(C);
  Delete(Now, 3, 1);
  AssertEquals('a block undone', 'README.md', ChangeLost(C, Now));
  { Where the block is does not matter. }
  Now := Copy(C);
  Now[0].Line := 40;
  AssertEquals('moved', '', ChangeLost(C, Now));
  { A file agreed to whole that is in blocks now. }
  Now := Copy(C);
  Now[2] := C[0];
  Now[2].Path := 'src/b.pas';
  AssertEquals('whole, in blocks now', '', ChangeLost(Copy(C, 2, 1), Now));
  AssertEquals('whole, gone', 'src/b.pas', ChangeLost(Copy(C, 2, 1), Copy(C, 0, 2)));
  AssertEquals('more there is fine', '', ChangeLost(Copy(C, 0, 1), C));
  { The same edit twice in a file: one block now stands for one of the
    two agreed to, so one undone is missed. }
  Lines([' one', '+same', ' two', ' three', ' four', ' five', ' six', ' seven', ' eight',
    ' nine', '+same']);
  C := FileChangesOf('twice.txt', FLines, True, 2, 0);
  AssertEquals(2, Length(C));
  AssertTrue('alike', SameChange(C[0], C[1]));
  AssertEquals('both there', '', ChangeLost(C, Copy(C)));
  AssertEquals('one undone', 'twice.txt', ChangeLost(C, Copy(C, 1, 1)));
  { The same edit at three places: the first undone and made at a
    third, which SyncPlan, going by order, gives the first's commit.
    The lines around it tell the occurrences apart. }
  Lines([' a', ' b', '-x', '+y', ' c', ' d', ' e', ' f', ' g', ' h', '-x', '+y', ' i',
    ' j', ' k', ' l', ' m', ' n', ' x', ' o', ' p']);
  C := FileChangesOf('rep.txt', FLines, True, 2, 2);
  AssertEquals(2, Length(C));
  Lines([' a', ' b', ' x', ' c', ' d', ' e', ' f', ' g', ' h', '-x', '+y', ' i',
    ' j', ' k', ' l', ' m', ' n', '-x', '+y', ' o', ' p']);
  Now := FileChangesOf('rep.txt', FLines, True, 2, 2);
  AssertEquals(2, Length(Now));
  AssertTrue('alike', SameChange(C[0], Now[0]));
  AssertEquals('another occurrence', 'rep.txt', ChangeLost(Copy(C, 0, 1), Copy(Now, 0, 1)));
  AssertEquals('the second kept', '', ChangeLost(Copy(C, 1, 1), Copy(Now, 0, 1)));
  { Lines added above one leave it where it was among its lines; and a
    block beside it committed (its added line now unchanged) too. }
  Lines([' a', ' b', '-x', '+y', ' c', ' d', ' e', ' new', ' f', ' g', ' h', '-x', '+y',
    ' i', ' j', ' k', ' l', ' m', ' n', ' x', ' o', ' p']);
  Now := FileChangesOf('rep.txt', FLines, True, 2, 2);
  AssertEquals('lines came above', '', ChangeLost(C, Now));
  Lines([' a', '+q', ' b', '-x', '+y', ' c']);
  C := FileChangesOf('near.txt', FLines, True, 2, 1);
  Lines([' a', ' q', ' b', '-x', '+y', ' c']);
  Now := FileChangesOf('near.txt', FLines, True, 1, 1);
  AssertEquals('a block beside it committed', '', ChangeLost(Copy(C, 1, 1), Now));
end;

{ HEAD a a a a b, the work tree b a b b a: git's three blocks, and once
  the last is committed, the two left as one. That one goes into the
  first commit that had a part of it, with both messages; an edit made
  meanwhile, with a line of its own, is no such block. }
procedure TComposeTest.TestSyncRedrawn;
var
  Before: TGittanChanges;
  Plan, Kept: TGittanComposePlan;
  Merged: TStringArray;
  Follow: integer;
begin
  Lines(['+b', ' a', '-a', '-a', '-a', ' b', '+b', '+a']);
  Before := FileChangesOf('f', FLines, True, 3, 3);
  AssertEquals(3, Length(Before));
  Plan := nil;
  SetLength(Plan, 3);
  Plan[0].Message := 'Append';
  Insert(Before[2], Plan[0].Changes, 0);
  Plan[1].Message := 'Insert';
  Insert(Before[0], Plan[1].Changes, 0);
  Plan[2].Message := 'Remove';
  Insert(Before[1], Plan[2].Changes, 0);
  Kept := Copy(Plan);

  Lines(['-a', '-a', '-a', '+b', ' a', ' b', ' b', ' a']);
  Follow := -1;
  SyncPlan(Plan, FileChangesOf('f', FLines, True, 1, 3), Follow, Merged);
  AssertEquals(1, Length(Merged));
  AssertEquals('f', Merged[0]);
  AssertEquals('the commit made gone, the two as one', 1, Length(Plan));
  AssertEquals(1, Length(Plan[0].Changes));
  AssertEquals('Insert'#10#10'Remove', Plan[0].Message);

  { The block has a line none of them had: an edit, as before. }
  Plan := Kept;
  Lines(['-a', '-a', '-a', '+c', ' a', ' b', ' b', ' a']);
  SyncPlan(Plan, FileChangesOf('f', FLines, True, 1, 3), Follow, Merged);
  AssertEquals(0, Length(Merged));
  AssertEquals('only the commit without a message', 1, Length(Plan));
  AssertEquals('', Plan[0].Message);

  { The same lines, but the b added now ends in a CR: an edit too. }
  Plan := Kept;
  Lines(['-a', '-a', '-a', '+b', ' a', ' b', ' b', ' a']);
  FLines.Objects[3] := CrMark;
  SyncPlan(Plan, FileChangesOf('f', FLines, True, 1, 3), Follow, Merged);
  AssertEquals('a CR is no redraw', 0, Length(Merged));
  AssertEquals(1, Length(Plan));
  AssertEquals('', Plan[0].Message);

  { Two of the three a's deleted now: the block that deleted three does
    not fit them, each line counts as often as it is there. }
  Plan := Kept;
  Lines(['-a', '-a', '+b', ' a', ' a', ' b', ' b', ' a']);
  SyncPlan(Plan, FileChangesOf('f', FLines, True, 1, 2), Follow, Merged);
  AssertEquals('too few lines is no redraw', 0, Length(Merged));
  AssertEquals(1, Length(Plan));
  AssertEquals('', Plan[0].Message);
end;

{ A file planned in blocks over two commits that is one whole change
  now (binary now): it goes to the first, which takes the second's
  message, and is told of. }
procedure TComposeTest.TestSyncBlocksToWhole;
var
  Before: TGittanChanges;
  Plan: TGittanComposePlan;
  Merged: TStringArray;
  Follow: integer;
begin
  Lines(['+one', ' two', ' three', ' four', ' five', ' six', ' seven', ' eight', '+nine']);
  Before := FileChangesOf('f', FLines, True, 2, 0);
  AssertEquals(2, Length(Before));
  Plan := nil;
  SetLength(Plan, 2);
  Plan[0].Message := 'Top';
  Insert(Before[0], Plan[0].Changes, 0);
  Plan[1].Message := 'Bottom';
  Insert(Before[1], Plan[1].Changes, 0);
  Follow := 1;
  SyncPlan(Plan, FileChangesOf('f', nil, True, 0, 0), Follow, Merged);
  AssertEquals(1, Length(Merged));
  AssertEquals('f', Merged[0]);
  AssertEquals(1, Length(Plan));
  AssertEquals(1, Length(Plan[0].Changes));
  AssertEquals(0, Plan[0].Changes[0].Block);
  AssertEquals('Top'#10#10'Bottom', Plan[0].Message);
  AssertEquals(-1, Follow);
end;

{ A commit whose blocks of two files went to two others gives its
  message to both, not to the first alone. }
procedure TComposeTest.TestSyncWholeToTwo;
var
  F, G, Now: TGittanChanges;
  Plan: TGittanComposePlan;
  Merged: TStringArray;
  Follow: integer;
begin
  Lines(['+one', ' two', ' three', ' four', ' five', ' six', ' seven', ' eight', '+nine']);
  F := FileChangesOf('f', FLines, True, 2, 0);
  G := FileChangesOf('g', FLines, True, 2, 0);
  Plan := nil;
  SetLength(Plan, 3);
  Plan[0].Message := 'F';
  Insert(F[0], Plan[0].Changes, 0);
  Plan[1].Message := 'G';
  Insert(G[0], Plan[1].Changes, 0);
  Plan[2].Message := 'Both';
  Insert(F[1], Plan[2].Changes, 0);
  Insert(G[1], Plan[2].Changes, 1);
  Now := Concat(FileChangesOf('f', nil, True, 0, 0), FileChangesOf('g', nil, True, 0, 0));
  Follow := -1;
  SyncPlan(Plan, Now, Follow, Merged);
  AssertEquals(2, Length(Merged));
  AssertEquals(2, Length(Plan));
  AssertEquals('F'#10#10'Both', Plan[0].Message);
  AssertEquals('G'#10#10'Both', Plan[1].Message);
end;

{ Thousands of one edit in a file: paired without a table of them
  squared. }
procedure TComposeTest.TestSyncMany;
const
  Count = 6000;
var
  Now: TGittanChanges;
  Plan: TGittanComposePlan;
  i: integer;
begin
  FLines.Clear;
  for i := 1 to Count do
  begin
    FLines.Add('-old');
    FLines.Add('+new');
    FLines.Add(' same');
  end;
  Now := FileChangesOf('big.sql', FLines, True, Count, Count);
  AssertEquals(Count, Length(Now));
  Plan := OneCommitPlan(Now, 'All');
  SyncPlan(Plan, Now);
  AssertEquals(1, Length(Plan));
  AssertEquals(Count, Length(Plan[0].Changes));
  AssertEquals(Count, Plan[0].Changes[Count - 1].Block);
  { One fewer now: over the table's limit, in order from the start. }
  Delete(Now, Count - 1, 1);
  SyncPlan(Plan, Now);
  AssertEquals(1, Length(Plan));
  AssertEquals(Count - 1, Length(Plan[0].Changes));
end;

{ The first of thousands of one edit committed, the others in another
  commit: they are where they were, so each stays in its commit, over
  the table's limit too, where pairing from the start gave the commit
  made the next one's first. }
procedure TComposeTest.TestSyncManyFirstGone;
const
  Count = 6000;
var
  Now: TGittanChanges;
  Plan: TGittanComposePlan;
  i, Second: integer;
begin
  FLines.Clear;
  for i := 1 to Count do
  begin
    FLines.Add('-old');
    FLines.Add('+new');
    FLines.Add(' same');
  end;
  Now := FileChangesOf('big.sql', FLines, True, Count, Count);
  Plan := OneCommitPlan(Now, 'Rest');
  AssertEquals(1, MoveChange(Plan, 0, 0, 1));
  { The first is in a new commit after the others: the first made. }
  Plan[1].Message := 'First';
  AssertEquals(0, MoveCommit(Plan, 1, -1));
  Second := Now[1].Line;
  Delete(Now, 0, 1);
  SyncPlan(Plan, Now);
  AssertEquals('the commit made is gone', 1, Length(Plan));
  AssertEquals('Rest', Plan[0].Message);
  AssertEquals(Count - 1, Length(Plan[0].Changes));
  AssertEquals(Second, Plan[0].Changes[0].Line);
  { And the last: the others stay as well. }
  Delete(Now, High(Now), 1);
  SyncPlan(Plan, Now);
  AssertEquals(1, Length(Plan));
  AssertEquals(Count - 2, Length(Plan[0].Changes));
  AssertEquals(Second, Plan[0].Changes[0].Line);
end;

{ Thousands of one edit, each a commit's own, the first gone and one
  come after the last: none is where a planned one was but by chance
  (the second's old place is the first's now), and every planned one
  still gets one, in order, so no commit goes with its message. }
procedure TComposeTest.TestSyncManyMoved;
const
  Count = 2100;
var
  Now: TGittanChanges;
  Plan: TGittanComposePlan;
  i: integer;
begin
  FLines.Clear;
  for i := 1 to Count + 2 do
  begin
    FLines.Add('-old');
    FLines.Add('+new');
    FLines.Add(' same');
  end;
  Now := FileChangesOf('big.sql', FLines, True, Count + 2, Count + 2);
  AssertEquals(Count + 2, Length(Now));
  { Planned: all but the last two, the first in a commit of its own. }
  Plan := nil;
  SetLength(Plan, 2);
  Plan[0].Message := 'First';
  Insert(Now[0], Plan[0].Changes, 0);
  Plan[1].Message := 'Rest';
  for i := 1 to Count - 1 do
    Insert(Now[i], Plan[1].Changes, i - 1);
  { Now: all but the first. }
  Delete(Now, 0, 1);
  SyncPlan(Plan, Now);
  AssertEquals(3, Length(Plan));
  AssertEquals('First', Plan[0].Message);
  AssertEquals(1, Length(Plan[0].Changes));
  AssertEquals(Count - 1, Length(Plan[1].Changes));
  AssertEquals('the one more has no commit', 1, Length(Plan[2].Changes));
  AssertEquals('', Plan[2].Message);
  { Paired from the start: the first commit has the first that is
    left, and the one without a commit is the last. }
  AssertEquals(Now[0].Line, Plan[0].Changes[0].Line);
  AssertEquals(Now[High(Now)].Line, Plan[2].Changes[0].Line);
end;

{ Thousands of different edits in a file, in two commits by turns: each
  is held against those of its content alone and stays in its commit,
  with lines come in above them all. }
procedure TComposeTest.TestSyncManyDistinct;
const
  Count = 8000;
var
  Now: TGittanChanges;
  Plan: TGittanComposePlan;
  i: integer;
begin
  FLines.Clear;
  for i := 1 to Count do
  begin
    FLines.Add('-old ' + IntToStr(i));
    FLines.Add('+new ' + IntToStr(i));
    FLines.Add(' same');
  end;
  Now := FileChangesOf('big.sql', FLines, True, Count, Count);
  AssertEquals(Count, Length(Now));
  Plan := nil;
  SetLength(Plan, 2);
  Plan[0].Message := 'Odd';
  Plan[1].Message := 'Even';
  for i := 0 to Count - 1 do
    Insert(Now[i], Plan[i mod 2].Changes, Length(Plan[i mod 2].Changes));
  FLines.Insert(0, ' above');
  FLines.Insert(0, ' above');
  Now := FileChangesOf('big.sql', FLines, True, Count, Count);
  SyncPlan(Plan, Now);
  AssertEquals(2, Length(Plan));
  AssertEquals(Count div 2, Length(Plan[0].Changes));
  AssertEquals(Count div 2, Length(Plan[1].Changes));
  AssertEquals(3, Plan[0].Changes[0].Line);
  AssertEquals(1, Plan[0].Changes[0].Block);
  AssertEquals(2, Plan[1].Changes[0].Block);
  AssertEquals(Count, Plan[1].Changes[Count div 2 - 1].Block);
end;

{ Blocks left out of a whole file's text are said to be. }
procedure TComposeTest.TestWholeCut;
var
  C: TGittanChanges;
  i: integer;
begin
  FLines.Clear;
  { With its heading and the three lines after it. }
  for i := 1 to ComposeWholeLines - 4 do
    FLines.Add('+new');
  C := FileChangesOf('new.txt', FLines, False, ComposeWholeLines - 4, 0);
  AssertTrue('all of it', Pos('not shown', C[0].Text) = 0);
  AssertFalse('shown whole', ShownInPart(C[0]));
  { The first block and its heading fill the limit; the second is
    skipped. }
  for i := 1 to 10 do
    FLines.Add(' same');
  FLines.Add('+last');
  C := FileChangesOf('new.txt', FLines, False, ComposeWholeLines - 3, 0);
  AssertTrue('cut', Pos('not shown', C[0].Text) > 0);
  AssertTrue('shown in part', ShownInPart(C[0]));
  AssertTrue('no text read', ShownInPart(FileChangesOf('big.bin', nil, False, 0, 0)[0]));
  C := FileChangesOf('new.txt', FLines, True, ComposeWholeLines - 3, 0);
  AssertFalse('a block is no file shown', ShownInPart(C[0]));
end;

{ A side that ends without a newline says so in the block's text. }
procedure TComposeTest.TestNoNewline;
var
  C: TGittanChanges;
begin
  Lines([' one', '-two', '+two']);
  FLines.Objects[1] := NoNewlineMark;
  C := FileChangesOf('a.txt', FLines, True, 1, 1);
  AssertEquals('@@ line 2 @@'#10' one'#10'-two'#10 + NoNewlineNote + #10'+two'#10, C[0].Text);
  AssertEquals(1, C[0].Added);
  AssertEquals(1, C[0].Deleted);
end;

procedure TComposeTest.TestNoNewlineLost;
var
  C, Now: TGittanChanges;
begin
  { The same line added, with a newline when agreed to and without one
    now: the pairs are alike, the change is not. }
  Lines([' one', '+two']);
  C := FileChangesOf('a.txt', FLines, True, 1, 0);
  Lines([' one', '+two']);
  FLines.Objects[1] := NoNewlineMark;
  Now := FileChangesOf('a.txt', FLines, True, 1, 0);
  AssertEquals(1, Length(C));
  AssertEquals(1, Length(Now));
  AssertFalse('newline taken away', SameChange(C[0], Now[0]));
  AssertEquals('lost, newline taken away', 'a.txt', ChangeLost(C, Now));
  AssertEquals('lost, newline added', 'a.txt', ChangeLost(Now, C));
  AssertTrue('as it was', SameChange(Now[0], Copy(Now)[0]));
  AssertEquals('none lost', '', ChangeLost(Now, Copy(Now)));
end;

{ A line whose end went from LF to CRLF is another change, though its
  text is the same; the same lines further down are the same change. }
procedure TComposeTest.TestCrLost;
var
  C, Now: TGittanChanges;
begin
  Lines([' one', '-two', '+TWO']);
  C := FileChangesOf('a.txt', FLines, True, 1, 1);
  Lines([' one', '-two', '+TWO']);
  FLines.Objects[2] := CrMark;
  Now := FileChangesOf('a.txt', FLines, True, 1, 1);
  AssertEquals('01', Now[0].Ends);
  AssertFalse('a CR added', SameChange(C[0], Now[0]));
  AssertEquals('lost, a CR added', 'a.txt', ChangeLost(C, Now));
  Lines([' zero', ' one', '-two', '+TWO']);
  FLines.Objects[3] := CrMark;
  C := FileChangesOf('a.txt', FLines, True, 1, 1);
  AssertTrue('moved down a line', SameChange(Now[0], C[0]));
  { A CR before no newline is another end than either alone. }
  Lines([' one', '-two', '+TWO']);
  FLines.Objects[2] := NoNewlineCrMark;
  C := FileChangesOf('a.txt', FLines, True, 1, 1);
  AssertFalse('no newline after the CR', SameChange(Now[0], C[0]));
  FLines.Objects[2] := NoNewlineMark;
  AssertFalse('no CR before no newline',
    SameChange(FileChangesOf('a.txt', FLines, True, 1, 1)[0], C[0]));
  { LF made CRLF, the text as it was: the preview marks the CR. The
    pairs have the line alone. }
  Lines([' one', '-two', '+two']);
  FLines.Objects[2] := CrMark;
  C := FileChangesOf('a.txt', FLines, True, 1, 1);
  AssertTrue(C[0].Text, Pos(#10'+two' + CrNote, C[0].Text) > 0);
  AssertTrue(C[0].Text, Pos(#10'-two'#10, C[0].Text) > 0);
  AssertEquals('two', C[0].Pairs[0].New);
  { Every line with a CR (a CRLF file): nothing to mark. }
  FLines.Objects[1] := CrMark;
  C := FileChangesOf('a.txt', FLines, True, 1, 1);
  AssertEquals(0, Pos(CrNote, C[0].Text));
end;

procedure TComposeTest.TestFindJSONArray;

  function Count(AData: TJSONArray): string;
  begin
    if AData = nil then
      Exit('nil');
    try
      Result := IntToStr(AData.Count);
    finally
      AData.Free;
    end;
  end;

  function Found(const AText: string): string;
  var
    Data: TJSONArray;
  begin
    Data := FindJSONArray(AText, True);
    Result := Count(Data);
  end;

begin
  AssertEquals('an object after null', '2', Found('[null,{"a":1}]'));
  AssertEquals('empty', '0', Found('[]'));
  AssertEquals('broken, a comma too many', 'nil', Found('[null, {"a":1,}] and []'));
  AssertEquals('broken, no JSON', 'nil', Found('[null, {"a":1 x}] and []'));
  { GetJSON takes a valid start: a "[]" before the answer is not read
    as the whole up to the answer's ']'. }
  AssertEquals('a [] before', '1',
    Found('Use [] or here: [{"changes":["a"],"message":"m"}]'));
  AssertEquals('a [] before, strict', '1',
    Count(FindJSONArray('Use [] or here: [{"changes":["a"],"message":"m"}]')));
  AssertEquals('a [] after', '1', Found('[{"a":"x ] y"}] and []'));
  AssertEquals('a [1] after', '1', Found('[{"a":1}] then [1]'));
  AssertEquals('broken, a [] before it', 'nil', Found('[{"a":1,}] [] and []'));
  { Examples after the answer do not use up the brackets tried. }
  AssertEquals('twenty [0] after', '1',
    Found('[{"a":1}]' + DupeString(' e.g. [0]', 20)));
  { An example "[]" is not the answer when the brackets tried run out
    before the answer's. }
  AssertEquals('[] and nineteen [0] before', 'nil',
    Found('Use [] ' + DupeString(' e.g. [0]', 19) + ' [{"a":1}]'));
  AssertEquals('[] and eighteen [0] before', '1',
    Found('Use [] ' + DupeString(' e.g. [0]', 18) + ' [{"a":1}]'));
  AssertEquals('[] after the answer, nested past the tries', '2',
    Found('[{"a":[[[[[[[[[[[[[[[[[[[[[1]]]]]]]]]]]]]]]]]]]]]},{"b":2}] or []'));
  { A brace in bracketed prose is no item that opens an object. }
  AssertEquals('bracketed prose before', '1', Found('[See {details}] [{"a":1}]'));
  AssertEquals('bracketed prose, strict', '1',
    Count(FindJSONArray('[See {details}] [{"a":1}]')));
  { Nor is notation quoted in the prose a broken answer. }
  AssertEquals('quoted notation before', '1',
    Found('The notation "[{example}]" is illustrative: [{"a":1}]'));
  AssertEquals('notation in backticks, strict', '1',
    Count(FindJSONArray('Like `[{...}]`: [{"changes":["a"],"message":"m"}]')));
  AssertEquals('broken, quoted on one side only', 'nil',
    Found('"[{"a":1,}] and [{"a":1}]'));
  AssertEquals('broken, an object after a string', 'nil',
    Found('["x, {y}", {"a":1,}] and []'));
  { An array inside an answer is no answer of its own, though the
    answer's items are no objects; read item by item, the answer is
    the outer array, whose items are passed over. }
  AssertEquals('nested, strict', 'nil',
    Count(FindJSONArray('[[{"path":"a","line":1,"body":"x"}]]')));
  AssertEquals('nested', '1', Found('[[{"path":"a","line":1,"body":"x"}]]'));
  { An answer that is an array alone is one, whatever its items; with
    prose around it an array of objects is still wanted. }
  AssertEquals('null alone', '1', Found('[null]'));
  AssertEquals('null in a fence', '1', Found('```json'#10'[null]'#10'```'));
  AssertEquals('null with prose', 'nil', Found('None: [null]'));
  AssertEquals('null alone, strict', 'nil', Count(FindJSONArray('[null]')));
  { An array of other objects after the answer is not it, when the
    answer's keys are given. }
  AssertEquals('metadata after, keyed', '2', Count(FindJSONArray(
    '[{"path":"a","body":"x"},{"path":"b","body":"y"}] Example metadata: [{"count":1}]',
    True, ['path'])));
  AssertEquals('metadata after, no keys', '1', Found(
    '[{"path":"a","body":"x"},{"path":"b","body":"y"}] Example metadata: [{"count":1}]'));
  AssertEquals('after null, keyed', '2',
    Count(FindJSONArray('[null,{"path":"a"}]', True, ['path'])));
  AssertEquals('empty, keyed', '0', Count(FindJSONArray('[]', True, ['path'])));
  { A quoted example of the answer's own shape after it is not taken in
    its place; an answer in backticks alone is still the answer. }
  AssertEquals('quoted example after, keyed', '2', Count(FindJSONArray(
    '[{"path":"a","line":3,"body":"Bug."},{"path":"b","line":1,"body":"x"}] ' +
    'Each finding looks like `[{"path":"x"}]`.', True, ['path'])));
  AssertEquals('quoted example after, strict', '2', Count(FindJSONArray(
    '[{"changes":["a"],"message":"m"},{"changes":["b"],"message":"n"}] ' +
    'The shape is "[{"changes":[]}]".')));
  AssertEquals('answer in backticks', '1',
    Count(FindJSONArray('Found: `[{"path":"a"}]`', True, ['path'])));
  { An example "[]" before an answer cut off is no answer. }
  AssertEquals('[] before a cut answer', 'nil',
    Count(FindJSONArray('Example: [] then [{"changes":["a"],"message":"A"')));
  AssertEquals('[] before a cut answer, any object', 'nil',
    Found('Example: [] then [{"changes":["a"],"message":"A"'));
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

{ Two blocks of a file in one commit that changed places (lines moved
  around them): the commit has them in line order again. }
procedure TComposeTest.TestSyncSwapped;
var
  C, Now: TGittanChanges;
  Plan: TGittanComposePlan;
begin
  Lines([' one', '-two', '+TWO', ' three', ' four', ' five', ' six', ' seven', ' eight',
    ' nine', '+ten']);
  C := FileChangesOf('src/a.pas', FLines, True, 2, 1);
  AssertEquals(2, Length(C));
  C[0].Line := 10;
  C[1].Line := 50;
  Plan := OneCommitPlan(C, 'Both');
  Now := nil;
  SetLength(Now, 2);
  Now[0] := C[1];
  Now[0].Block := 1;
  Now[0].Line := 5;
  Now[1] := C[0];
  Now[1].Block := 2;
  Now[1].Line := 60;
  SyncPlan(Plan, Now);
  AssertEquals(1, Length(Plan));
  AssertEquals(2, Length(Plan[0].Changes));
  AssertEquals('the lower one first now', 5, Plan[0].Changes[0].Line);
  AssertEquals(1, Plan[0].Changes[0].Block);
  AssertEquals(60, Plan[0].Changes[1].Line);
  AssertEquals(2, Plan[0].Changes[1].Block);
end;

{ The same edit twice in a file, in two commits: each commit keeps its
  own when lines come in over both, and when one of them is gone. }
procedure TComposeTest.TestSyncTwins;
var
  C, Now: TGittanChanges;
  Plan: TGittanComposePlan;
  i: integer;
begin
  Lines([' a', '-x', '+y', ' b', ' c', ' d', ' e', ' f', ' g', ' h', '-x', '+y', ' i']);
  C := FileChangesOf('t.txt', FLines, True, 2, 2);
  AssertEquals(2, Length(C));
  AssertTrue('the same content', SameChange(C[0], C[1]));
  Plan := OneCommitPlan(C, 'Upper');
  MoveChange(Plan, 0, 1, 1);
  Plan[1].Message := 'Lower';
  AssertEquals(2, Plan[0].Changes[0].Line);
  AssertEquals(10, Plan[1].Changes[0].Line);
  { Seven lines come in at the top, in a block of their own: the lower
    twin's old line (10) is now nearer the upper one (9) than its own
    (17). }
  FLines.Clear;
  for i := 1 to 7 do
    FLines.Add('+new');
  FLines.AddStrings([' a', '-x', '+y', ' b', ' c', ' d', ' e', ' f', ' g', ' h', '-x', '+y',
    ' i']);
  Now := FileChangesOf('t.txt', FLines, True, 9, 2);
  AssertEquals(3, Length(Now));
  SyncPlan(Plan, Now);
  AssertEquals(3, Length(Plan));
  AssertEquals('Upper', Plan[0].Message);
  AssertEquals(9, Plan[0].Changes[0].Line);
  AssertEquals('Lower', Plan[1].Message);
  AssertEquals(17, Plan[1].Changes[0].Line);
  AssertEquals('the new lines in a commit of their own', 1, Plan[2].Changes[0].Line);
  { The upper one is committed: the lower commit keeps the one left. }
  Lines([' a', ' y', ' b', ' c', ' d', ' e', ' f', ' g', ' h', '-x', '+y', ' i']);
  Now := FileChangesOf('t.txt', FLines, True, 1, 1);
  Plan := Copy(Plan, 0, 2);
  Plan[0].Changes[0].Line := 2;
  Plan[1].Changes[0].Line := 10;
  SyncPlan(Plan, Now);
  AssertEquals(1, Length(Plan));
  AssertEquals('Lower', Plan[0].Message);
  AssertEquals(10, Plan[0].Changes[0].Line);
  { And the lower one: the upper commit keeps its own. A commit that is
    followed is found where it went, or said to be gone. }
  Plan := OneCommitPlan(C, 'Upper');
  MoveChange(Plan, 0, 1, 1);
  Plan[1].Message := 'Lower';
  Lines([' a', '-x', '+y', ' b', ' c', ' d', ' e', ' f', ' g', ' h', ' y', ' i']);
  Now := FileChangesOf('t.txt', FLines, True, 1, 1);
  i := 1;
  SyncPlan(Plan, Now, i);
  AssertEquals(1, Length(Plan));
  AssertEquals('Upper', Plan[0].Message);
  AssertEquals('the lower commit is gone', -1, i);
  Plan := OneCommitPlan(C, 'Upper');
  MoveChange(Plan, 0, 1, 1);
  Plan[1].Message := 'Lower';
  Lines([' a', ' y', ' b', ' c', ' d', ' e', ' f', ' g', ' h', '-x', '+y', ' i']);
  Now := FileChangesOf('t.txt', FLines, True, 1, 1);
  i := 1;
  SyncPlan(Plan, Now, i);
  AssertEquals('the lower commit moved up', 0, i);
  AssertEquals('Lower', Plan[i].Message);
end;

{ The same edit in two commits, one of them undone: the one left is
  told as unsure when it is not on the line it was, since no line says
  which of the two it is; on its line, or with both there, or with both
  in one commit, it is not. }
procedure TComposeTest.TestSyncTwinsUnsure;
var
  C, Now: TGittanChanges;
  Plan: TGittanComposePlan;
  Merged, Unsure: TStringArray;
  Follow: integer;

  procedure Twins(ASplit: boolean);
  begin
    Lines([' a', '-x', '+y', '+z', ' b', ' c', '-x', '+y', '+z', ' i']);
    C := FileChangesOf('t.txt', FLines, True, 4, 2);
    AssertEquals(2, Length(C));
    Plan := OneCommitPlan(C, 'Upper');
    if ASplit then
    begin
      MoveChange(Plan, 0, 1, 1);
      Plan[1].Message := 'Lower';
    end;
    Follow := -1;
  end;

begin
  { The upper one undone: the lower moves up a line. }
  Twins(True);
  Lines([' a', ' x', ' b', ' c', '-x', '+y', '+z', ' i']);
  Now := FileChangesOf('t.txt', FLines, True, 2, 1);
  SyncPlan(Plan, Now, Follow, Merged, Unsure);
  AssertEquals(1, Length(Unsure));
  AssertEquals('t.txt', Unsure[0]);
  { Whichever commit got the one left has the other's message too. }
  AssertEquals(1, Length(Plan));
  AssertTrue(Plan[0].Message, Pos('Upper', Plan[0].Message) > 0);
  AssertTrue(Plan[0].Message, Pos('Lower', Plan[0].Message) > 0);
  { The message goes to a later commit, with a commit between them
    dropped for an edit of its own undone: the later one is found where
    it is, not where it was before that one went. }
  Lines([' a', '-x', '+y', '+z', ' b', '-m', '+n', ' c', '-x', '+y', '+z', ' i']);
  C := FileChangesOf('t.txt', FLines, True, 5, 3);
  AssertEquals(3, Length(C));
  Plan := OneCommitPlan(C, 'Upper');
  MoveChange(Plan, 0, 1, 1);
  Plan[1].Message := 'Middle';
  MoveChange(Plan, 0, 1, 2);
  Plan[2].Message := 'Lower';
  Lines([' a', ' x', ' b', ' m', ' c', '-x', '+y', '+z', ' i']);
  Now := FileChangesOf('t.txt', FLines, True, 2, 1);
  Follow := 2;
  SyncPlan(Plan, Now, Follow, Merged, Unsure);
  AssertEquals(1, Length(Unsure));
  AssertEquals(1, Length(Plan));
  AssertTrue(Plan[0].Message, Pos('Upper', Plan[0].Message) > 0);
  AssertTrue(Plan[0].Message, Pos('Lower', Plan[0].Message) > 0);
  AssertEquals('the middle one is gone with its edit', 0, Pos('Middle', Plan[0].Message));
  { The upper one committed: the lower stays on its line. }
  Twins(True);
  Lines([' a', ' y', ' z', ' b', ' c', '-x', '+y', '+z', ' i']);
  Now := FileChangesOf('t.txt', FLines, True, 2, 1);
  SyncPlan(Plan, Now, Follow, Merged, Unsure);
  AssertEquals('one committed', 0, Length(Unsure));
  AssertEquals(1, Length(Plan));
  AssertEquals('Lower', Plan[0].Message);
  { Both there, lines come in above them. }
  Twins(True);
  Lines(['+new', ' a', '-x', '+y', '+z', ' b', ' c', '-x', '+y', '+z', ' i']);
  Now := FileChangesOf('t.txt', FLines, True, 5, 2);
  SyncPlan(Plan, Now, Follow, Merged, Unsure);
  AssertEquals('both there', 0, Length(Unsure));
  { Both in one commit: whichever is left is that commit's. }
  Twins(False);
  Lines([' a', ' x', ' b', ' c', '-x', '+y', '+z', ' i']);
  Now := FileChangesOf('t.txt', FLines, True, 2, 1);
  SyncPlan(Plan, Now, Follow, Merged, Unsure);
  AssertEquals('one commit', 0, Length(Unsure));
end;

{ Thousands of one edit in two commits, the later lines in the first:
  sorted by line at once, not each put in its place in turn (billions
  of steps at 100,000). }
procedure TComposeTest.TestSyncManyAlike;
const
  Count = 40000;
var
  Now: TGittanChanges;
  Plan: TGittanComposePlan;
  Start: QWord;
  i: integer;
begin
  FLines.Clear;
  for i := 1 to Count do
  begin
    FLines.Add('-old');
    FLines.Add('+new');
    FLines.Add(' same');
  end;
  Now := FileChangesOf('big.sql', FLines, True, Count, Count);
  AssertEquals(Count, Length(Now));
  Plan := nil;
  SetLength(Plan, 2);
  Plan[0].Message := 'Upper';
  Plan[1].Message := 'Lower';
  SetLength(Plan[0].Changes, Count div 2);
  SetLength(Plan[1].Changes, Count div 2);
  for i := 0 to Count div 2 - 1 do
  begin
    Plan[1].Changes[i] := Now[i];
    Plan[0].Changes[i] := Now[Count div 2 + i];
  end;
  Start := GetTickCount64;
  SyncPlan(Plan, Now);
  { Sorted by insertion it took minutes; this takes milliseconds, so a
    loose bound tells the one from the other on a busy machine too. }
  AssertTrue('fast', GetTickCount64 - Start < 10000);
  AssertEquals(2, Length(Plan));
  AssertEquals(Count div 2, Length(Plan[0].Changes));
  AssertEquals(Now[Count div 2].Line, Plan[0].Changes[0].Line);
  AssertEquals(Now[0].Line, Plan[1].Changes[0].Line);
end;

{ Thousands of one edit agreed to and there: each agreed block takes the
  first of its hash not taken yet, not going through those taken again
  (billions of steps at 40,000). }
procedure TComposeTest.TestChangeLostManyAlike;
const
  Count = 40000;
var
  Now, Fewer: TGittanChanges;
  Start: QWord;
  i: integer;
begin
  FLines.Clear;
  for i := 1 to Count do
  begin
    FLines.Add('-old');
    FLines.Add('+new');
    FLines.Add(' same');
  end;
  Now := FileChangesOf('big.sql', FLines, True, Count, Count);
  AssertEquals(Count, Length(Now));
  Start := GetTickCount64;
  AssertEquals('each there', '', ChangeLost(Now, Now));
  AssertTrue('fast', GetTickCount64 - Start < 10000);
  AssertEquals('one undone', 'big.sql', ChangeLost(Now, Copy(Now, 1, Count - 1)));
  { One in the middle, with the same lines around it as its neighbours:
    each agreed block takes a block of its own, so one is missing. }
  Fewer := Copy(Now);
  Delete(Fewer, Count div 2, 1);
  AssertEquals('one in the middle undone', 'big.sql', ChangeLost(Now, Fewer));
end;

{ An agent that names 40,000 blocks of one file from the last up, in
  one commit: sorted once, in time, by path and line. }
procedure TComposeTest.TestParseManyDescending;
const
  Count = 40000;
var
  C: TGittanChanges;
  Plan: TGittanComposePlan;
  Names: TStringBuilder;
  Start: QWord;
  i: integer;
begin
  FLines.Clear;
  for i := 1 to Count do
  begin
    FLines.Add('-old' + IntToStr(i));
    FLines.Add('+new' + IntToStr(i));
    FLines.Add(' same');
  end;
  C := FileChangesOf('big.sql', FLines, True, Count, Count);
  AssertEquals(Count, Length(C));
  Names := TStringBuilder.Create;
  try
    Names.Append('[{"changes": [');
    for i := Count downto 1 do
    begin
      Names.Append('"big.sql#' + IntToStr(i) + '"');
      if i > 1 then
        Names.Append(',');
    end;
    Names.Append('], "message": "All"}]');
    Start := GetTickCount64;
    AssertTrue(ParseComposePlan(Names.ToString, C, 10, Plan));
  finally
    Names.Free;
  end;
  AssertTrue('fast', GetTickCount64 - Start < 10000);
  AssertEquals(1, Length(Plan));
  AssertEquals(Count, Length(Plan[0].Changes));
  for i := 1 to Count - 1 do
    if Plan[0].Changes[i].Line <= Plan[0].Changes[i - 1].Line then
      Fail('out of order at ' + IntToStr(i));
end;

{ A name with a line break: shown as a JSON string, on its line, and
  read back from the agent decoded or as shown. }
procedure TComposeTest.TestLineBreakName;
var
  C: TGittanChanges;
  Plan: TGittanComposePlan;
  Text: string;
begin
  C := FileChangesOf('draft'#10'notes.txt', nil, False, 1, 0);
  Insert(FileChangesOf('plain.txt', nil, False, 1, 0)[0], C, 1);
  Text := ComposeInput(C);
  AssertTrue(Pos('=== "draft\nnotes.txt"' + LineEnding, Text) > 0);
  AssertTrue(Pos(LineEnding + '"draft\nnotes.txt"' + LineEnding + 'plain.txt', Text) > 0);
  AssertTrue(ParseComposePlan('[{"changes": ["draft\nnotes.txt"], "message": "D"}]', C, 10,
    Plan));
  AssertEquals(2, Length(Plan));
  AssertEquals('draft'#10'notes.txt', Plan[0].Changes[0].Path);
  AssertTrue(ParseComposePlan('[{"changes": ["\"draft\\nnotes.txt\""], "message": "D"}]',
    C, 10, Plan));
  AssertEquals(2, Length(Plan));
  AssertEquals('draft'#10'notes.txt', Plan[0].Changes[0].Path);
  { A file named with the quotes and the backslash themselves is shown
    quoted too, so the two read apart, and each is given back. }
  Insert(FileChangesOf('"draft\nnotes.txt"', nil, False, 1, 0)[0], C, 2);
  Text := ComposeInput(C);
  AssertTrue(Pos(LineEnding + '"\"draft\\nnotes.txt\""' + LineEnding, Text) > 0);
  AssertTrue(ParseComposePlan('[{"changes": ["\"\\\"draft\\\\nnotes.txt\\\"\""], ' +
    '"message": "Q"}, {"changes": ["\"draft\\nnotes.txt\""], "message": "D"}]', C, 10, Plan));
  AssertEquals('"draft\nnotes.txt"', Plan[0].Changes[0].Path);
  AssertEquals('draft'#10'notes.txt', Plan[1].Changes[0].Path);
  { A name in quotes that is no JSON string (a "\u" that starts no
    code) is no name of the list: the plan is read without it. }
  AssertTrue(ParseComposePlan('[{"changes": ["\"C:\\users\\x\"", "plain.txt"], ' +
    '"message": "P"}]', C, 10, Plan));
  AssertEquals('plain.txt', Plan[0].Changes[0].Path);
  AssertEquals('P', Plan[0].Message);
  { Nor is one with an escape JSON does not know ("\q"), which the
    decoder would drop and so name another file of the list. }
  Insert(FileChangesOf('draftnotes.txt', nil, False, 1, 0)[0], C, 3);
  AssertTrue(ParseComposePlan('[{"changes": ["\"draft\\qnotes.txt\"", "plain.txt"], ' +
    '"message": "P"}]', C, 10, Plan));
  AssertEquals('plain.txt', Plan[0].Changes[0].Path);
  AssertEquals(1, Length(Plan[0].Changes));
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
  AssertFalse('a list of no commit', ParseComposePlan('["cannot split"]', C, 10, Plan));
  AssertFalse('commits of no change given', ParseComposePlan(
    '[{"changes": ["gone.pas"], "message": "x"}]', C, 10, Plan));
  AssertEquals(0, Length(Plan));
  AssertFalse(ParseComposePlan('[not json]', C, 10, Plan));
  { Brackets in the prose around the array. }
  AssertTrue('a bracket before', ParseComposePlan('See [1] below.'#10 +
    '[{"changes":["src/b.pas"],"message":"B"}]', C, 10, Plan));
  AssertEquals('B', Plan[0].Message);
  AssertEquals('src/b.pas', Plan[0].Changes[0].Path);
  AssertTrue('a bracket after', ParseComposePlan(
    '[{"changes":["src/b.pas"],"message":"B"}]'#10'[note]', C, 10, Plan));
  AssertEquals('B', Plan[0].Message);
  AssertEquals('src/b.pas', Plan[0].Changes[0].Path);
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
  { The third spelling alone and first, where taking either file for
    it would show: its commit holds nothing and is not made. }
  AssertTrue(ParseComposePlan('[{"changes": ["SRC/b.PAS"], "message": "Odd"}, ' +
    '{"changes": ["src/B.pas"], "message": "Big"}, ' +
    '{"changes": ["src/b.pas"], "message": "Small"}]', C, 10, Plan));
  AssertEquals('Big', Plan[0].Message);
  AssertEquals('src/B.pas', Plan[0].Changes[0].Path);
  AssertEquals('Small', Plan[1].Message);
  AssertEquals('src/b.pas', Plan[1].Changes[0].Path);
  { A path with a # in it is a path first. }
  C := FileChangesOf('notes#2', nil, False, 1, 0);
  AssertTrue(ParseComposePlan('[{"changes": ["notes#2"], "message": "n"}]', C, 10, Plan));
  AssertEquals('n', Plan[0].Message);
end;

{ No two changes have one name, and a name is read as it was given. }
procedure TComposeTest.TestParseNames;
var
  C, More: TGittanChanges;
  Plan: TGittanComposePlan;
begin
  { A file called what the first block of another is. }
  Lines([' one', '-two', '+TWO', ' three', ' four', ' five', ' six', ' seven', ' eight',
    ' nine', '+ten']);
  C := FileChangesOf('notes', FLines, True, 2, 1);
  More := FileChangesOf('notes#1', nil, False, 1, 0);
  Insert(More[0], C, Length(C));
  AssertEquals('notes#1~', ChangeName(C, 0));
  AssertEquals('notes#2', ChangeName(C, 1));
  AssertEquals('notes#1', ChangeName(C, 2));
  AssertEquals('every name at once', 'notes#1~|notes#2|notes#1', string.Join('|', ChangeNames(C)));
  { A tidied name is that change too, before it is read as a path and
    a number. }
  AssertTrue(ParseComposePlan('[{"changes": ["./notes#1~"], "message": "block"}]', C, 10, Plan));
  AssertEquals(2, Length(Plan));
  AssertEquals(1, Length(Plan[0].Changes));
  AssertEquals(1, Plan[0].Changes[0].Block);
  { And with a diff's prefix put to it. }
  AssertTrue(ParseComposePlan('[{"changes": ["a/notes#1~"], "message": "block"}]', C, 10, Plan));
  AssertEquals(2, Length(Plan));
  AssertEquals(1, Length(Plan[0].Changes));
  AssertEquals('notes', Plan[0].Changes[0].Path);
  AssertEquals(1, Plan[0].Changes[0].Block);
  AssertTrue(ParseComposePlan('[{"changes": ["notes#1~"], "message": "block"}, ' +
    '{"changes": ["notes#1"], "message": "file"}, {"changes": ["notes"], ' +
    '"message": "rest"}]', C, 10, Plan));
  AssertEquals(3, Length(Plan));
  AssertEquals('notes', Plan[0].Changes[0].Path);
  AssertEquals(1, Plan[0].Changes[0].Block);
  AssertEquals('notes#1', Plan[1].Changes[0].Path);
  AssertEquals('the file''s path is what is left of it', 2, Plan[2].Changes[0].Block);
  { A given name in another case, which is no path and a number. }
  AssertTrue(ParseComposePlan('[{"changes": ["NOTES#1~"], "message": "block"}, ' +
    '{"changes": ["notes#1"], "message": "file"}]', C, 10, Plan));
  AssertEquals(3, Length(Plan));
  AssertEquals('notes', Plan[0].Changes[0].Path);
  AssertEquals(1, Plan[0].Changes[0].Block);
  AssertEquals('notes#1', Plan[1].Changes[0].Path);
  { A given name with the prefix before a file of it in another case:
    a/notes#1 is the block, not a file NOTES#1. }
  C := FileChangesOf('notes', FLines, True, 2, 1);
  More := FileChangesOf('NOTES#1', nil, False, 1, 0);
  Insert(More[0], C, Length(C));
  AssertEquals('notes#1|notes#2|NOTES#1', string.Join('|', ChangeNames(C)));
  AssertTrue(ParseComposePlan('[{"changes": ["a/notes#1"], "message": "block"}]', C, 10, Plan));
  AssertEquals(2, Length(Plan));
  AssertEquals(1, Length(Plan[0].Changes));
  AssertEquals('notes', Plan[0].Changes[0].Path);
  AssertEquals(1, Plan[0].Changes[0].Block);
  { a/notes taken whole beside notes in two blocks: a/notes#2 is no
    block of a/notes, so it is notes#2 with the prefix. }
  C := FileChangesOf('notes', FLines, True, 2, 1);
  More := FileChangesOf('a/notes', nil, False, 1, 0);
  Insert(More[0], C, Length(C));
  AssertTrue(ParseComposePlan('[{"changes": ["a/notes#2"], "message": "m"}]', C, 10, Plan));
  AssertEquals(2, Length(Plan));
  AssertEquals(1, Length(Plan[0].Changes));
  AssertEquals('notes', Plan[0].Changes[0].Path);
  AssertEquals(2, Plan[0].Changes[0].Block);
  { Two files that differ in a blank at the end, each with two blocks,
    so a path names every block of one: the name as given first. }
  C := FileChangesOf('draft ', FLines, True, 2, 1);
  More := FileChangesOf('draft', FLines, True, 2, 1);
  Insert(More[0], C, Length(C));
  Insert(More[1], C, Length(C));
  AssertTrue(ParseComposePlan('[{"changes": ["draft "], "message": "blank"}, ' +
    '{"changes": [" draft#2", "draft#1 "], "message": "plain"}]', C, 10, Plan));
  AssertEquals(2, Length(Plan));
  AssertEquals(2, Length(Plan[0].Changes));
  AssertEquals('draft ', Plan[0].Changes[0].Path);
  AssertEquals('draft ', Plan[0].Changes[1].Path);
  AssertEquals('tidied when it names nothing as given', 2, Length(Plan[1].Changes));
  AssertEquals('draft', Plan[1].Changes[0].Path);
  { "./" alone off before the blank is: "./draft " is "draft ". }
  AssertTrue(ParseComposePlan('[{"changes": ["./draft "], "message": "blank"}]', C, 10, Plan));
  AssertEquals(2, Length(Plan));
  AssertEquals(2, Length(Plan[0].Changes));
  AssertEquals('draft ', Plan[0].Changes[0].Path);
  AssertEquals('draft ', Plan[0].Changes[1].Path);
end;

initialization
  RegisterTest(TComposeTest);

end.
