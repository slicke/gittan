unit testkeep;

{** Tests of gittan.keep: the pairs of a block, and a diff rewritten
  with the kept pairs as plain code. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, fpcunit, testregistry, gittan.keep, gittan.textfile;

type
  TKeepTest = class(TTestCase)
  private
    FLines: TStringList;
    FKeptOf: TIntegerDynArray;
    procedure Lines(const ADiff: array of string);
    function Joined: string;
    function Keep(const AOld, ANew: string; ALine: integer): TGittanKeep;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestPairs;
    procedure TestKeepPair;
    procedure TestKeepSplitsBlock;
    procedure TestKeepDeletedOnly;
    procedure TestKeepAddedOnly;
    procedure TestKeepWholeBlock;
    procedure TestOldNumbers;
    procedure TestKeptDeletionInMiddle;
    procedure TestNearestWins;
    procedure TestUnmatched;
    procedure TestNoBlocks;
    procedure TestNoNewlineMarks;
    procedure TestKeeps;
    procedure TestMatch;
    procedure TestMatchManyAlike;
    procedure TestLinear;
    procedure TestLineMap;
  end;

implementation

procedure TKeepTest.SetUp;
begin
  FLines := TStringList.Create;
end;

procedure TKeepTest.TearDown;
begin
  FLines.Free;
end;

procedure TKeepTest.Lines(const ADiff: array of string);
var
  s: string;
begin
  FLines.Clear;
  for s in ADiff do
    FLines.Add(s);
end;

function TKeepTest.Joined: string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to FLines.Count - 1 do
    Result := Result + FLines[i] + '|';
end;

{ A pair from its texts, '' for a side that is not there. }
function TKeepTest.Keep(const AOld, ANew: string; ALine: integer): TGittanKeep;
begin
  Result.HasOld := AOld <> '';
  Result.HasNew := ANew <> '';
  Result.Old := AOld;
  Result.New := ANew;
  Result.Line := ALine;
end;

{ Three deleted and two added lines make three pairs: two full ones and
  a deleted line that goes after the added ones. }
procedure TKeepTest.TestPairs;
var
  P: TGittanKeepArray;
begin
  Lines([' a', '-b', '-c', '-d', '+B', '+C', ' e']);
  P := BlockPairs(FLines, 1);
  AssertEquals('pairs', 3, Length(P));
  AssertEquals('first old', 'b', P[0].Old);
  AssertEquals('first new', 'B', P[0].New);
  AssertEquals('first line', 2, P[0].Line);
  AssertEquals('second line', 3, P[1].Line);
  AssertTrue('third has old', P[2].HasOld);
  AssertFalse('third has no new', P[2].HasNew);
  AssertEquals('third line', 4, P[2].Line);
end;

{ The kept pair's deleted line goes, its added line is plain code; the
  rest of the block stays a block, and KeptOf points at the keep. }
procedure TKeepTest.TestKeepPair;
begin
  Lines([' a', '-b', '-c', '+B', '+C', ' d']);
  AssertEquals(1, ApplyKeeps(FLines, [Keep('b', 'B', 2)], FKeptOf));
  AssertEquals(' a| B|-c|+C| d|', Joined);
  AssertEquals('kept of', 0, FKeptOf[1]);
  AssertEquals('not kept', -1, FKeptOf[2]);
  AssertEquals('kept of length', FLines.Count, Length(FKeptOf));
end;

{ A kept pair in the middle leaves a block on each side of it. }
procedure TKeepTest.TestKeepSplitsBlock;
begin
  Lines([' a', '-b', '-c', '-d', '+B', '+C', '+D', ' e']);
  ApplyKeeps(FLines, [Keep('c', 'C', 3)], FKeptOf);
  AssertEquals(' a|-b|+B| C|-d|+D| e|', Joined);
end;

{ A kept deleted line with no partner leaves nothing behind. }
procedure TKeepTest.TestKeepDeletedOnly;
begin
  Lines([' a', '-b', '-c', '+B', ' d']);
  ApplyKeeps(FLines, [Keep('c', '', 3)], FKeptOf);
  AssertEquals(' a|-b|+B| d|', Joined);
end;

procedure TKeepTest.TestKeepAddedOnly;
begin
  Lines([' a', '+x', '+y', ' d']);
  ApplyKeeps(FLines, [Keep('', 'y', 3)], FKeptOf);
  AssertEquals(' a|+x| y| d|', Joined);
  AssertEquals(0, FKeptOf[2]);
end;

{ The old file's lines: a kept added line has none and moves nothing
  after it, a kept deleted line is still counted. }
procedure TKeepTest.TestOldNumbers;
var
  OldNum: TIntegerDynArray;
begin
  Lines([' a', '+x', ' b', '-c', ' d']);
  ApplyKeeps(FLines, [Keep('', 'x', 2), Keep('c', '', 4)], FKeptOf, OldNum);
  AssertEquals(' a| x| b| d|', Joined);
  AssertEquals(1, OldNum[0]);
  AssertEquals('kept, not the old file''s', 0, OldNum[1]);
  AssertEquals(2, OldNum[2]);
  AssertEquals('after the kept deletion', 4, OldNum[3]);
  { No keeps: git's numbers. }
  Lines([' a', '-b', '+B', ' c']);
  ApplyKeeps(FLines, [], FKeptOf, OldNum);
  AssertEquals(' a|-b|+B| c|', Joined);
  AssertEquals(2, OldNum[1]);
  AssertEquals(0, OldNum[2]);
  AssertEquals(3, OldNum[3]);
end;

{ A kept deletion in the middle of a block leaves the block whole, its
  deleted lines before its added ones. }
procedure TKeepTest.TestKeptDeletionInMiddle;
begin
  Lines([' x', '-a', '-b', '-c', '+A', ' y']);
  ApplyKeeps(FLines, [Keep('b', '', 3)], FKeptOf);
  AssertEquals(' x|-a|-c|+A| y|', Joined);
end;

{ Every pair kept: the block is plain code of the new file. }
procedure TKeepTest.TestKeepWholeBlock;
var
  P: TGittanKeepArray;
begin
  Lines([' a', '-b', '-c', '-d', '+B', '+C', ' e']);
  P := BlockPairs(FLines, 1);
  AssertEquals(3, ApplyKeeps(FLines, P, FKeptOf));
  AssertEquals(' a| B| C| e|', Joined);
  AssertEquals(1, FKeptOf[2]);
end;

{ Two pairs with the same text: the keep takes the one nearest the
  line it was made at, and a second keep the other. }
procedure TKeepTest.TestNearestWins;
begin
  Lines([' a', '-x', '+X', ' b', ' c', ' d', '-x', '+X', ' e']);
  ApplyKeeps(FLines, [Keep('x', 'X', 6)], FKeptOf);
  AssertEquals(' a|-x|+X| b| c| d| X| e|', Joined);
  Lines([' a', '-x', '+X', ' b', ' c', ' d', '-x', '+X', ' e']);
  ApplyKeeps(FLines, [Keep('x', 'X', 6), Keep('x', 'X', 6)], FKeptOf);
  AssertEquals(' a| X| b| c| d| X| e|', Joined);
  AssertEquals('second keep', 1, FKeptOf[1]);
end;

{ A keep whose lines are gone changes nothing. }
procedure TKeepTest.TestUnmatched;
begin
  Lines([' a', '-b', '+B', ' c']);
  AssertEquals(0, ApplyKeeps(FLines, [Keep('q', 'Q', 2)], FKeptOf));
  AssertEquals(' a|-b|+B| c|', Joined);
  AssertEquals(-1, FKeptOf[1]);
end;

procedure TKeepTest.TestNoBlocks;
begin
  Lines([' a', ' b']);
  AssertEquals(0, ApplyKeeps(FLines, [Keep('a', 'b', 1)], FKeptOf));
  AssertEquals(' a| b|', Joined);
  AssertEquals(2, Length(FKeptOf));
end;

{ The marks of a last line without a newline go through, kept or not,
  so a discard after ends the file as git said. }
procedure TKeepTest.TestNoNewlineMarks;
begin
  Lines([' a', '-old', '+new']);
  FLines.Objects[1] := NoNewlineMark;
  FLines.Objects[2] := NoNewlineMark;
  AssertEquals(0, ApplyKeeps(FLines, [], FKeptOf));
  AssertEquals(' a|-old|+new|', Joined);
  AssertTrue('old side bare', FLines.Objects[1] = NoNewlineMark);
  AssertTrue('new side bare', FLines.Objects[2] = NoNewlineMark);
  Lines([' a', '-old', '+new']);
  FLines.Objects[2] := NoNewlineMark;
  AssertEquals(1, ApplyKeeps(FLines, [Keep('old', 'new', 2)], FKeptOf));
  AssertEquals(' a| new|', Joined);
  AssertTrue('kept line bare', FLines.Objects[1] = NoNewlineMark);
end;

{ The keeps of a session by path: added, counted, removed by the index
  Apply numbers them with, cleared. }
procedure TKeepTest.TestKeeps;
var
  K: TGittanKeeps;
begin
  K := TGittanKeeps.Create;
  try
    K.Add('a.txt', Keep('b', 'B', 2));
    K.Add('a.txt', Keep('c', 'C', 3));
    K.Add('other.txt', Keep('b', 'B', 2));
    AssertEquals('count', 2, K.Count('a.txt'));
    AssertEquals('none', 0, K.Count('none.txt'));
    Lines([' a', '-b', '-c', '+B', '+C', ' d']);
    K.Apply('a.txt', FLines, FKeptOf);
    AssertEquals(' a| B| C| d|', Joined);
    K.Remove('a.txt', FKeptOf[1]);
    AssertEquals('after remove', 1, K.Count('a.txt'));
    Lines([' a', '-b', '-c', '+B', '+C', ' d']);
    K.Apply('a.txt', FLines, FKeptOf);
    AssertEquals(' a|-b|+B| C| d|', Joined);
    Lines([' a', '-b', '+B', ' d']);
    K.Apply('none.txt', FLines, FKeptOf);
    AssertEquals('untouched', ' a|-b|+B| d|', Joined);
    AssertEquals('kept of for untouched', 4, Length(FKeptOf));
    { Prune drops the keep the diff does not hold, Items gives the rest. }
    K.Add('a.txt', Keep('x', 'X', 9));
    Lines([' a', '-b', '-c', '+B', '+C', ' d']);
    K.Prune('a.txt', FLines);
    AssertEquals('pruned', 1, K.Count('a.txt'));
    AssertEquals('C', K.Items('a.txt')[0].New);
    AssertEquals('no items', 0, Length(K.Items('none.txt')));
    K.Clear('a.txt');
    AssertEquals(0, K.Count('a.txt'));
    AssertEquals(1, K.Count('other.txt'));
    K.ClearAll;
    AssertEquals(0, K.Count('other.txt'));
  finally
    K.Free;
  end;
end;

{ Both lines of a matched pair get the keep's index; a deleted line
  past the added ones is matched on its own. }
procedure TKeepTest.TestMatch;
var
  M: TIntegerDynArray;
begin
  Lines([' a', '-b', '-c', '+B', ' d']);
  M := MatchKeeps(FLines, [Keep('c', '', 3), Keep('b', 'B', 2)]);
  AssertEquals(5, Length(M));
  AssertEquals(-1, M[0]);
  AssertEquals(1, M[1]);
  AssertEquals(0, M[2]);
  AssertEquals(1, M[3]);
  AssertEquals(-1, M[4]);
end;

{ Pairs alike in great numbers, as a generated file has them: each
  keep takes what it took when every keep looked at every pair (the
  nearest free one, the one before it when two are as near, the first
  on a line), and 8,000 keeps over 16,000 blocks are quick (they took
  940 ms that way). }
procedure TKeepTest.TestMatchManyAlike;
const
  Texts: array[0..2] of string = ('x', 'y', '');
var
  Starts, M, Want: TIntegerDynArray;
  Blocks: TGittanKeepArrays;
  Keeps: array of TGittanKeep;
  Taken: array of array of boolean;
  i, b, k, n, Round, Best, BestB, BestK, Dist, Old: integer;
  T: QWord;
begin
  RandSeed := 7;
  for Round := 1 to 200 do
  begin
    FLines.Clear;
    FLines.Add(' top');
    for b := 0 to 1 + Random(8) do
    begin
      for k := 0 to Random(3) do
        FLines.Add('-' + Texts[Random(2)]);
      for k := 0 to Random(3) - 1 do
        FLines.Add('+' + Texts[Random(2)]);
      for k := 0 to Random(2) do
        FLines.Add(' c');
    end;
    Starts := nil;
    for i := 0 to FLines.Count - 1 do
      if (FLines[i][1] <> ' ') and (FLines[i - 1][1] = ' ') then
        Insert(i, Starts, Length(Starts));
    Blocks := BlockPairsOf(FLines, Starts);
    Keeps := nil;
    for k := 0 to Random(6) do
      Insert(Keep(Texts[Random(3)], Texts[Random(3)], 1 + Random(12)), Keeps, Length(Keeps));
    for k := 0 to High(Keeps) do
      if not Keeps[k].HasOld and not Keeps[k].HasNew then
        Keeps[k] := Keep('x', '', Keeps[k].Line);
    { Every keep against every pair, as it was. }
    Want := nil;
    SetLength(Want, FLines.Count);
    for i := 0 to High(Want) do
      Want[i] := -1;
    Taken := nil;
    SetLength(Taken, Length(Blocks));
    for b := 0 to High(Blocks) do
      SetLength(Taken[b], Length(Blocks[b]));
    for n := 0 to High(Keeps) do
    begin
      Best := -1;
      BestB := -1;
      BestK := -1;
      for b := 0 to High(Blocks) do
        for k := 0 to High(Blocks[b]) do
          if not Taken[b][k] and SameKeep(Blocks[b][k], Keeps[n]) then
          begin
            Dist := Abs(Blocks[b][k].Line - Keeps[n].Line);
            if (Best < 0) or (Dist < Best) then
            begin
              Best := Dist;
              BestB := b;
              BestK := k;
            end;
          end;
      if BestB < 0 then
        Continue;
      Taken[BestB][BestK] := True;
      Old := 0;
      while FLines[Starts[BestB] + Old][1] = '-' do
        Inc(Old);
      if Blocks[BestB][BestK].HasOld then
        Want[Starts[BestB] + BestK] := n;
      if Blocks[BestB][BestK].HasNew then
        Want[Starts[BestB] + Old + BestK] := n;
    end;
    M := MatchKeeps(FLines, Keeps);
    for i := 0 to FLines.Count - 1 do
      AssertEquals('round ' + IntToStr(Round) + ', line ' + IntToStr(i), Want[i], M[i]);
  end;

  { Lines with a #0 in them, which SameKeep tells apart: so does the
    key. }
  FLines.Clear;
  FLines.Add(' c');
  FLines.Add('-a'#0'nb');
  FLines.Add('+c');
  M := MatchKeeps(FLines, [Keep('a', 'b'#0'nc', 2)]);
  for i := 0 to FLines.Count - 1 do
    AssertEquals('#0, line ' + IntToStr(i), -1, M[i]);

  FLines.Clear;
  for b := 0 to 15999 do
  begin
    FLines.Add(' c');
    FLines.Add('-x');
    FLines.Add('+y');
  end;
  Keeps := nil;
  SetLength(Keeps, 8000);
  for k := 0 to High(Keeps) do
    Keeps[k] := Keep('x', 'y', 1 + (k * 7919) mod 48000);
  T := GetTickCount64;
  M := MatchKeeps(FLines, Keeps);
  AssertTrue('took ' + IntToStr(GetTickCount64 - T) + ' ms', GetTickCount64 - T < 300);
  n := 0;
  for i := 0 to High(M) do
    if M[i] >= 0 then
      Inc(n);
  AssertEquals('both lines of every keep', 16000, n);
end;

{ Every block's pairs with a running count are those BlockPairs counts
  from the top, no keeps take the fast way with the slow way's result,
  and a long diff takes linear time (20,000 lines and 2,000 blocks took
  350 ms, 100,000 lines 8.7 s). }
procedure TKeepTest.TestLinear;
var
  Starts, Fast, Slow, OldFast, OldSlow: TIntegerDynArray;
  Blocks: TGittanKeepArrays;
  Copy: TStringList;
  i, b, k: integer;
  T: QWord;
begin
  Lines([' a', '-b', '+B', '+C', ' c', ' d', '-e', ' f', '-x', '+g', '+h', ' i']);
  Starts := nil;
  for i := 0 to FLines.Count - 1 do
    if (FLines[i][1] <> ' ') and ((i = 0) or (FLines[i - 1][1] = ' ')) then
    begin
      SetLength(Starts, Length(Starts) + 1);
      Starts[High(Starts)] := i;
    end;
  Blocks := BlockPairsOf(FLines, Starts);
  AssertEquals(3, Length(Blocks));
  for b := 0 to High(Starts) do
    for k := 0 to High(Blocks[b]) do
      AssertEquals(BlockPairs(FLines, Starts[b])[k].Line, Blocks[b][k].Line);
  AssertEquals('the third block''s line', 7, Blocks[2][0].Line);

  { The fast way, with no keeps, gives what the whole rewrite gives. }
  Copy := TStringList.Create;
  try
    Copy.Assign(FLines);
    ApplyKeeps(FLines, [], Fast, OldFast);
    ApplyKeeps(Copy, [Keep('nothing', 'here', 1)], Slow, OldSlow);
    AssertEquals(Copy.Text, FLines.Text);
    for i := 0 to FLines.Count - 1 do
    begin
      AssertEquals(Slow[i], Fast[i]);
      AssertEquals(OldSlow[i], OldFast[i]);
    end;
  finally
    Copy.Free;
  end;

  FLines.Clear;
  for i := 0 to 49999 do
    if i mod 10 = 5 then
    begin
      FLines.Add('-old ' + IntToStr(i));
      FLines.Add('+new ' + IntToStr(i));
    end
    else
      FLines.Add(' line ' + IntToStr(i));
  T := GetTickCount64;
  ApplyKeeps(FLines, [], Fast, OldFast);
  for i := 0 to 1 do
  begin
    Copy := TStringList.Create;
    try
      Copy.Assign(FLines);
      ApplyKeeps(Copy, [Keep('old 5', 'new 5', 6)], Slow, OldSlow);
    finally
      Copy.Free;
    end;
  end;
  AssertTrue('took ' + IntToStr(GetTickCount64 - T) + ' ms', GetTickCount64 - T < 2000);
end;

{ A line of the diff before a keep finds itself after it, and back: the
  new file's lines by their place, a deleted line among the deleted ones
  before the same line. }
procedure TKeepTest.TestLineMap;
var
  Before, After: TStringList;
  Map: TIntegerDynArray;

  function Mapped: string;
  var
    i: integer;
  begin
    Result := '';
    for i := 0 to High(Map) do
      Result := Result + IntToStr(Map[i]) + ' ';
  end;

begin
  Before := TStringList.Create;
  After := TStringList.Create;
  try
    Lines([' a', '-b', '-c', '-d', '+B', '+C', '+D', ' e', '-f', ' g']);
    Before.Assign(FLines);
    ApplyKeeps(FLines, [Keep('c', 'C', 3)], FKeptOf);
    After.Assign(FLines);
    AssertEquals(' a|-b|+B| C|-d|+D| e|-f| g|', Joined);
    Map := KeepLineMap(Before, After);
    AssertEquals('0 1 1 1 2 3 5 6 7 8 ', Mapped);
    Map := KeepLineMap(After, Before);
    AssertEquals('0 1 4 5 6 6 7 8 9 ', Mapped);
    { All of a block kept: the line under it stays the line under it. }
    Lines([' a', '-b', '-c', '-d', ' e']);
    Before.Assign(FLines);
    ApplyKeeps(FLines, [Keep('b', '', 2), Keep('c', '', 3), Keep('d', '', 4)], FKeptOf);
    After.Assign(FLines);
    AssertEquals(' a| e|', Joined);
    Map := KeepLineMap(Before, After);
    AssertEquals('0 1 1 1 1 ', Mapped);
    Map := KeepLineMap(After, Before);
    AssertEquals('0 4 ', Mapped);
  finally
    Before.Free;
    After.Free;
  end;
end;

initialization
  RegisterTest(TKeepTest);

end.
