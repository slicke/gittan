unit gittan.keep;

{** Keeping a change: a changed line the user has looked at and
  accepted is shown as plain code, no longer as a diff, for the rest of
  the session. The file and git are not touched; only the diff the
  view is built from is rewritten.

  A kept change is one pair of a block: the k-th deleted line of the
  block with the k-th added line (as the side-by-side view shows
  them), a deleted line past the added ones, or
  an added line past the deleted ones. Keeping a whole block is
  keeping every pair of it. A keep is kept by its content (TGittanKeep)
  and found again in a fresh diff by it, so it survives the diff being
  taken again after the file changed elsewhere, and goes by itself when
  the lines it names are gone; Line, where the pair was, tells apart
  two pairs with the same text, the nearest wins.

  ApplyKeeps rewrites a diff (the whole file as context, ' ', '-' and
  '+' markers in column 1): a kept pair's deleted line is dropped and
  its added line becomes a context line, so the view paints it as code;
  the unkept pairs around it stay blocks of their own, so a block is
  split around a kept line. TGittanKeeps holds the keeps of every file
  of the session by path. No LCL; tested in tests/testkeep.pp. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types;

type
  {** One pair of a block: the deleted line (HasOld) and the added line
    in its place (HasNew), and the new file's line the pair is at. }
  TGittanKeep = record
    HasOld, HasNew: boolean;
    Old, New: string;
    Line: integer;
  end;
  TGittanKeepArray = array of TGittanKeep;
  TGittanKeepArrays = array of TGittanKeepArray;

  { TGittanKeeps }

  {** The keeps of every file, by path. }
  TGittanKeeps = class
  private
    FPaths: TStringList;
    FLists: array of TGittanKeepArray;
    function IndexOf(const APath: string): integer;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(const APath: string; const AKeep: TGittanKeep);
    {** Removes the keep ApplyKeeps numbered AIndex. }
    procedure Remove(const APath: string; AIndex: integer);
    function Count(const APath: string): integer;
    {** The keeps of the file, in the order they were added. }
    function Items(const APath: string): TGittanKeepArray;
    {** Drops the keeps of the file that ALines does not hold. }
    procedure Prune(const APath: string; ALines: TStrings);
    procedure Clear(const APath: string);
    procedure ClearAll;
    {** ApplyKeeps with the file's keeps; AKeptOf gives, for every line
      of the rewritten diff, the keep it comes from, or -1. }
    procedure Apply(const APath: string; ALines: TStrings; out AKeptOf: TIntegerDynArray);
      overload;
    {** As Apply, with the old file's line of each line (see ApplyKeeps). }
    procedure Apply(const APath: string; ALines: TStrings;
      out AKeptOf, AOldNum: TIntegerDynArray); overload;
  end;

{** The pairs of the block that starts at diff line AStart, in order.
  It counts the new file's line from the top: a walk over every block
  takes BlockPairsAt with a running count (NextNewLine) instead, or it
  is quadratic in the diff's length. }
function BlockPairs(ALines: TStrings; AStart: integer): TGittanKeepArray;
{** BlockPairs with ANewLine, the new file's line (1-based) at diff line
  AStart, given. }
function BlockPairsAt(ALines: TStrings; AStart, ANewLine: integer): TGittanKeepArray;
{** The new file's line at diff line ATo, from ANewLine at diff line
  AFrom (AFrom <= ATo): every line between that is not a deletion is one
  of the new file. }
function NextNewLine(ALines: TStrings; AFrom, ANewLine, ATo: integer): integer;
{** BlockPairs of each block that starts at AStarts (in ascending
  order), in one pass over the diff. }
function BlockPairsOf(ALines: TStrings; const AStarts: array of integer): TGittanKeepArrays;

{** Whether two keeps name the same change (Line aside). }
function SameKeep(const A, B: TGittanKeep): boolean;

{** For every line of ALines, the index in AKeeps of the keep its pair
  is (both lines of a pair get it), or -1: each keep takes the nearest
  pair with its content that no keep took. }
function MatchKeeps(ALines: TStrings; const AKeeps: array of TGittanKeep): TIntegerDynArray;

{** Rewrites ALines with the kept pairs as plain code (see the unit
  comment). AKeptOf gives, for every line of the result, the index in
  AKeeps of the keep it comes from, or -1. Returns how many keeps
  were found in the diff. }
function ApplyKeeps(ALines: TStrings; const AKeeps: array of TGittanKeep;
  out AKeptOf: TIntegerDynArray): integer;
{** As above, with AOldNum: for every line of the result, its line in the
  old file, as git's diff numbers it (1-based), or 0 for none (an added
  line, a kept one too). A kept line is not the old file's, and a kept
  deleted line still is, so blame and history find the old lines where
  they are. }
function ApplyKeeps(ALines: TStrings; const AKeeps: array of TGittanKeep;
  out AKeptOf, AOldNum: TIntegerDynArray): integer;

{** For every line of AOld, a diff before keeps were added or taken
  away, its line in ANew, the same diff after: the new file's lines are
  in both, in order (a keep only takes a deleted line out or puts it
  back, and makes an added line context), so a line goes by the new
  file's line it is or comes before, and a deleted line by its place
  among the deleted lines there, the nearest one left when fewer are. }
function KeepLineMap(AOld, ANew: TStrings): TIntegerDynArray;

implementation

uses
  Math, gittan.discard;

function KeepLineMap(AOld, ANew: TStrings): TIntegerDynArray;
var
  Starts: TIntegerDynArray;
  i, n, Dashes, Run, Start, Next: integer;
begin
  Result := nil;
  SetLength(Result, AOld.Count);
  { Starts[n]: where the deleted lines before the new file's n-th line
    (0-based; one past the last for the end) start in ANew. }
  SetLength(Starts, 1);
  Starts[0] := 0;
  for i := 0 to ANew.Count - 1 do
    if (ANew[i] = '') or (ANew[i][1] <> '-') then
    begin
      SetLength(Starts, Length(Starts) + 1);
      Starts[High(Starts)] := i + 1;
    end;
  n := 0;
  Dashes := 0;
  for i := 0 to AOld.Count - 1 do
  begin
    Start := Starts[Min(n, High(Starts))];
    { The new file's line n in ANew, or the end. }
    if n + 1 <= High(Starts) then
      Next := Starts[n + 1] - 1
    else
      Next := ANew.Count;
    Run := Next - Start;
    if (AOld[i] <> '') and (AOld[i][1] = '-') then
    begin
      Inc(Dashes);
      if Run > 0 then
        Result[i] := Start + Min(Dashes, Run) - 1
      else
        Result[i] := Next;
    end
    else
    begin
      Result[i] := Next;
      Inc(n);
      Dashes := 0;
    end;
    if Result[i] > ANew.Count - 1 then
      Result[i] := ANew.Count - 1;
  end;
end;

function SameKeep(const A, B: TGittanKeep): boolean;
begin
  Result := (A.HasOld = B.HasOld) and (A.HasNew = B.HasNew) and
    (not A.HasOld or (A.Old = B.Old)) and (not A.HasNew or (A.New = B.New));
end;

function NextNewLine(ALines: TStrings; AFrom, ANewLine, ATo: integer): integer;
var
  i: integer;
begin
  Result := ANewLine;
  for i := AFrom to ATo - 1 do
    if ALines[i][1] <> '-' then
      Inc(Result);
end;

function BlockPairsOf(ALines: TStrings; const AStarts: array of integer): TGittanKeepArrays;
var
  b, NewLine, Seen: integer;
begin
  Result := nil;
  SetLength(Result, Length(AStarts));
  NewLine := 1;
  Seen := 0;
  for b := 0 to High(AStarts) do
  begin
    if AStarts[b] >= Seen then
      NewLine := NextNewLine(ALines, Seen, NewLine, AStarts[b])
    else
      NewLine := NextNewLine(ALines, 0, 1, AStarts[b]);
    Seen := AStarts[b];
    Result[b] := BlockPairsAt(ALines, AStarts[b], NewLine);
  end;
end;

function BlockPairs(ALines: TStrings; AStart: integer): TGittanKeepArray;
begin
  Result := BlockPairsAt(ALines, AStart, NextNewLine(ALines, 0, 1, AStart));
end;

function BlockPairsAt(ALines: TStrings; AStart, ANewLine: integer): TGittanKeepArray;
var
  B: TGittanDiscard;
  k, i, Old, New: integer;
begin
  { DiffBlock's lines without its count from the top. }
  B.Line := ANewLine;
  B.OldLines := nil;
  B.NewLines := nil;
  Old := 0;
  New := 0;
  i := AStart;
  while (i < ALines.Count) and (ALines[i][1] <> ' ') do
  begin
    if ALines[i][1] = '-' then
    begin
      SetLength(B.OldLines, Old + 1);
      B.OldLines[Old] := Copy(ALines[i], 2, MaxInt);
      Inc(Old);
    end
    else
    begin
      SetLength(B.NewLines, New + 1);
      B.NewLines[New] := Copy(ALines[i], 2, MaxInt);
      Inc(New);
    end;
    Inc(i);
  end;
  Result := nil;
  if Old > New then
    SetLength(Result, Old)
  else
    SetLength(Result, New);
  for k := 0 to High(Result) do
  begin
    Result[k].HasOld := k < Old;
    Result[k].HasNew := k < New;
    Result[k].Old := '';
    Result[k].New := '';
    if Result[k].HasOld then
      Result[k].Old := B.OldLines[k];
    if Result[k].HasNew then
      Result[k].New := B.NewLines[k];
    if k < New then
      Result[k].Line := B.Line + k
    else
      Result[k].Line := B.Line + New;
  end;
end;

{ What a keep is matched by: its sides, each only when it has it, as
  SameKeep compares them. The old side goes with its length: a line may
  hold a #0 (text past git's look for binary), and no line may end one
  side and start the other. }
function KeepKey(const AKeep: TGittanKeep): string;
begin
  if AKeep.HasOld then
    Result := 'o' + IntToStr(Length(AKeep.Old)) + ':' + AKeep.Old
  else
    Result := '-';
  if AKeep.HasNew then
    Result := Result + 'n' + AKeep.New
  else
    Result := Result + '-';
end;

{ FNV-1a of AText. }
{$PUSH}{$Q-}{$R-}
function KeyHash(const AText: string): cardinal;
var
  i: integer;
begin
  Result := 2166136261;
  for i := 1 to Length(AText) do
    Result := (Result xor Ord(AText[i])) * 16777619;
end;
{$POP}

function MatchKeeps(ALines: TStrings; const AKeeps: array of TGittanKeep): TIntegerDynArray;
type
  TCandidate = record
    Pair: TGittanKeep;
    { Old: the deleted lines of the block, counted once for all its
      pairs, since a block of 40,000 was 40,000 counts each. }
    Start, Old, Index, Keep: integer;
  end;
var
  Cands: array of TCandidate;
  Pairs: TGittanKeepArray;
  Keys: TStringArray;
  KeyOf, Head, Next, Group, First, Count, Members, FreeL, FreeR: TIntegerDynArray;
  i, j, k, n, Old, NewLine, Seen, Size, Groups, G, Lo, Hi, Mid, L, R, At, Base: integer;
  Key: string;

  { The nearest member of a group not taken at or after AAt (Count of
    the group when none), and at or before it (-1 when none), each
    pointer moved on past the taken ones it went over. }
  function FreeRight(AAt: integer): integer;
  var
    x, y: integer;
  begin
    x := AAt;
    while FreeR[Base + x] <> x do
      x := FreeR[Base + x];
    while AAt <> x do
    begin
      y := FreeR[Base + AAt];
      FreeR[Base + AAt] := x;
      AAt := y;
    end;
    Result := x;
  end;

  function FreeLeft(AAt: integer): integer;
  var
    x, y: integer;
  begin
    x := AAt;
    while (x >= 0) and (FreeL[Base + x + 1] <> x) do
      x := FreeL[Base + x + 1];
    while (AAt >= 0) and (AAt <> x) do
    begin
      y := FreeL[Base + AAt + 1];
      FreeL[Base + AAt + 1] := x;
      AAt := y;
    end;
    Result := x;
  end;

  { The first member of group G on line ALine or after it. }
  function LowerBound(ALine: integer): integer;
  begin
    Lo := 0;
    Hi := Count[G];
    while Lo < Hi do
    begin
      Mid := (Lo + Hi) div 2;
      if Cands[Members[First[G] + Mid]].Pair.Line < ALine then
        Lo := Mid + 1
      else
        Hi := Mid;
    end;
    Result := Lo;
  end;

begin
  Result := nil;
  SetLength(Result, ALines.Count);
  for i := 0 to High(Result) do
    Result[i] := -1;
  if Length(AKeeps) = 0 then
    Exit;
  { Every pair of every block is a candidate for a keep. }
  Cands := nil;
  NewLine := 1;
  Seen := 0;
  i := 0;
  while i < ALines.Count do
  begin
    if ALines[i][1] = ' ' then
    begin
      Inc(i);
      Continue;
    end;
    NewLine := NextNewLine(ALines, Seen, NewLine, i);
    Seen := i;
    Pairs := BlockPairsAt(ALines, i, NewLine);
    Old := 0;
    while (i + Old < ALines.Count) and (ALines[i + Old][1] = '-') do
      Inc(Old);
    n := Length(Cands);
    SetLength(Cands, n + Length(Pairs));
    for k := 0 to High(Pairs) do
    begin
      Cands[n + k].Pair := Pairs[k];
      Cands[n + k].Start := i;
      Cands[n + k].Old := Old;
      Cands[n + k].Index := k;
      Cands[n + k].Keep := -1;
    end;
    while (i < ALines.Count) and (ALines[i][1] <> ' ') do
      Inc(i);
  end;
  { The candidates in groups of one content each, in the diff's order,
    which is by line. Each keep against every candidate was 128 million
    comparisons for 8,000 keeps of a generated file's 16,000 blocks. }
  Size := 16;
  while Size < 2 * Length(Cands) do
    Size := Size * 2;
  Head := nil;
  SetLength(Head, Size);
  for k := 0 to Size - 1 do
    Head[k] := -1;
  Keys := nil;
  Next := nil;
  KeyOf := nil;
  SetLength(KeyOf, Length(Cands));
  Groups := 0;
  for k := 0 to High(Cands) do
  begin
    Key := KeepKey(Cands[k].Pair);
    i := KeyHash(Key) and cardinal(Size - 1);
    G := Head[i];
    while (G >= 0) and (Keys[G] <> Key) do
      G := Next[G];
    if G < 0 then
    begin
      G := Groups;
      Inc(Groups);
      SetLength(Keys, Groups);
      SetLength(Next, Groups);
      Keys[G] := Key;
      Next[G] := Head[i];
      Head[i] := G;
    end;
    KeyOf[k] := G;
  end;
  First := nil;
  SetLength(First, Groups + 1);
  Count := nil;
  SetLength(Count, Groups);
  for k := 0 to High(Cands) do
    Inc(Count[KeyOf[k]]);
  for G := 1 to Groups do
    First[G] := First[G - 1] + Count[G - 1];
  Members := nil;
  SetLength(Members, Length(Cands));
  for G := 0 to Groups - 1 do
    Count[G] := 0;
  for k := 0 to High(Cands) do
  begin
    G := KeyOf[k];
    Members[First[G] + Count[G]] := k;
    Inc(Count[G]);
  end;
  { Per group, one past each member to the right (FreeR) and one before
    each to the left (FreeL, shifted by one, -1 for none): a member
    points at itself while it is free. }
  FreeR := nil;
  SetLength(FreeR, Length(Cands) + Groups);
  FreeL := nil;
  SetLength(FreeL, Length(Cands) + Groups);
  for G := 0 to Groups - 1 do
  begin
    Base := First[G] + G;
    for k := 0 to Count[G] do
      FreeR[Base + k] := k;
    for k := -1 to Count[G] - 1 do
      FreeL[Base + k + 1] := k;
  end;
  { Each keep takes the nearest pair with its content that no keep took,
    the one before it when two are as near, the first of those on one
    line. }
  for j := 0 to High(AKeeps) do
  begin
    Key := KeepKey(AKeeps[j]);
    G := Head[KeyHash(Key) and cardinal(Size - 1)];
    while (G >= 0) and (Keys[G] <> Key) do
      G := Next[G];
    if G < 0 then
      Continue;
    Base := First[G] + G;
    At := LowerBound(AKeeps[j].Line);
    R := FreeRight(At);
    L := FreeLeft(At - 1);
    if L >= 0 then
      { The first free one on that line. }
      L := FreeRight(LowerBound(Cands[Members[First[G] + L]].Pair.Line));
    if (L >= 0) and ((R >= Count[G]) or (AKeeps[j].Line - Cands[Members[First[G] + L]].Pair.Line <=
      Cands[Members[First[G] + R]].Pair.Line - AKeeps[j].Line)) then
      At := L
    else if R < Count[G] then
      At := R
    else
      Continue;
    Cands[Members[First[G] + At]].Keep := j;
    FreeR[Base + At] := At + 1;
    FreeL[Base + At + 1] := At - 1;
  end;
  { A pair's deleted line is the Index-th of its block, its added line
    the Index-th after the deleted ones. }
  for k := 0 to High(Cands) do
    if Cands[k].Keep >= 0 then
    begin
      i := Cands[k].Start;
      if Cands[k].Pair.HasOld then
        Result[i + Cands[k].Index] := Cands[k].Keep;
      if Cands[k].Pair.HasNew then
        Result[i + Cands[k].Old + Cands[k].Index] := Cands[k].Keep;
    end;
end;

function ApplyKeeps(ALines: TStrings; const AKeeps: array of TGittanKeep;
  out AKeptOf: TIntegerDynArray): integer;
var
  OldNum: TIntegerDynArray;
begin
  Result := ApplyKeeps(ALines, AKeeps, AKeptOf, OldNum);
end;

{ ApplyKeeps without keeps: the lines stay as they are, so only the
  numbers are made, in one pass. False when a block has a deletion after
  an addition, which ApplyKeeps would put in order. }
function NoKeeps(ALines: TStrings; out AKeptOf, AOldNum: TIntegerDynArray): boolean;
var
  i, OldLine: integer;
begin
  Result := False;
  AKeptOf := nil;
  AOldNum := nil;
  SetLength(AKeptOf, ALines.Count);
  SetLength(AOldNum, ALines.Count);
  OldLine := 0;
  for i := 0 to ALines.Count - 1 do
  begin
    AKeptOf[i] := -1;
    case ALines[i][1] of
      ' ', '-':
        begin
          if (ALines[i][1] = '-') and (i > 0) and (ALines[i - 1][1] = '+') then
            Exit;
          Inc(OldLine);
          AOldNum[i] := OldLine;
        end;
    else
      AOldNum[i] := 0;
    end;
  end;
  Result := True;
end;

function ApplyKeeps(ALines: TStrings; const AKeeps: array of TGittanKeep;
  out AKeptOf, AOldNum: TIntegerDynArray): integer;
var
  Match, OldNos: TIntegerDynArray;
  Pairs: TGittanKeepArray;
  i, k, Keep, Old, OldLine, NewLine, Seen: integer;
  Out: TStringList;
  Olds, News: TStringList;

  { AMark is the line's Objects entry, NoNewlineMark for a last line
    without one, which a discard and an undo read to end the file. }
  procedure Emit(const ALine: string; AKeep, AOld: integer; AMark: TObject);
  begin
    Out.AddObject(ALine, AMark);
    if Out.Count > Length(AKeptOf) then
    begin
      SetLength(AKeptOf, 2 * Out.Count);
      SetLength(AOldNum, 2 * Out.Count);
    end;
    AKeptOf[Out.Count - 1] := AKeep;
    AOldNum[Out.Count - 1] := AOld;
  end;

  procedure Flush;
  var
    n: integer;
  begin
    for n := 0 to Olds.Count - 1 do
      Emit('-' + Olds[n], -1, OldNos[n], Olds.Objects[n]);
    for n := 0 to News.Count - 1 do
      Emit('+' + News[n], -1, 0, News.Objects[n]);
    Olds.Clear;
    News.Clear;
  end;

begin
  Result := 0;
  AKeptOf := nil;
  AOldNum := nil;
  OldNos := nil;
  OldLine := 0;
  NewLine := 1;
  Seen := 0;
  if (Length(AKeeps) = 0) and NoKeeps(ALines, AKeptOf, AOldNum) then
    Exit;
  AKeptOf := nil;
  AOldNum := nil;
  Match := MatchKeeps(ALines, AKeeps);
  Out := TStringList.Create;
  Olds := TStringList.Create;
  News := TStringList.Create;
  try
    i := 0;
    while i < ALines.Count do
    begin
      if ALines[i][1] = ' ' then
      begin
        Inc(OldLine);
        Emit(ALines[i], -1, OldLine, ALines.Objects[i]);
        Inc(i);
        Continue;
      end;
      NewLine := NextNewLine(ALines, Seen, NewLine, i);
      Seen := i;
      Pairs := BlockPairsAt(ALines, i, NewLine);
      Old := 0;
      while (i + Old < ALines.Count) and (ALines[i + Old][1] = '-') do
        Inc(Old);
      { A place for each old line of the block, wherever it stands. }
      SetLength(OldNos, Length(Pairs));
      for k := 0 to High(Pairs) do
      begin
        if Pairs[k].HasOld then
          Keep := Match[i + k]
        else
          Keep := Match[i + Old + k];
        if Keep < 0 then
        begin
          if Pairs[k].HasOld then
          begin
            OldNos[Olds.Count] := OldLine + k + 1;
            Olds.AddObject(Pairs[k].Old, ALines.Objects[i + k]);
          end;
          if Pairs[k].HasNew then
            News.AddObject(Pairs[k].New, ALines.Objects[i + Old + k]);
        end
        else
        begin
          Inc(Result);
          { A kept deletion alone leaves nothing in the text, so the
            block goes on round it: -a +A -c stays -a -c +A. }
          if Pairs[k].HasNew then
          begin
            Flush;
            Emit(' ' + Pairs[k].New, Keep, 0, ALines.Objects[i + Old + k]);
          end;
        end;
      end;
      Flush;
      Inc(OldLine, Old);
      while (i < ALines.Count) and (ALines[i][1] <> ' ') do
        Inc(i);
    end;
    ALines.Assign(Out);
    SetLength(AKeptOf, ALines.Count);
    SetLength(AOldNum, ALines.Count);
  finally
    News.Free;
    Olds.Free;
    Out.Free;
  end;
end;

{ TGittanKeeps }

constructor TGittanKeeps.Create;
begin
  inherited Create;
  FPaths := TStringList.Create;
  FPaths.CaseSensitive := True;
end;

destructor TGittanKeeps.Destroy;
begin
  FPaths.Free;
  inherited Destroy;
end;

function TGittanKeeps.IndexOf(const APath: string): integer;
begin
  Result := FPaths.IndexOf(APath);
end;

procedure TGittanKeeps.Add(const APath: string; const AKeep: TGittanKeep);
var
  i: integer;
begin
  i := IndexOf(APath);
  if i < 0 then
  begin
    i := FPaths.Add(APath);
    SetLength(FLists, i + 1);
    FLists[i] := nil;
  end;
  SetLength(FLists[i], Length(FLists[i]) + 1);
  FLists[i][High(FLists[i])] := AKeep;
end;

procedure TGittanKeeps.Remove(const APath: string; AIndex: integer);
var
  i, k: integer;
begin
  i := IndexOf(APath);
  if (i < 0) or (AIndex < 0) or (AIndex > High(FLists[i])) then
    Exit;
  for k := AIndex to High(FLists[i]) - 1 do
    FLists[i][k] := FLists[i][k + 1];
  SetLength(FLists[i], Length(FLists[i]) - 1);
end;

function TGittanKeeps.Count(const APath: string): integer;
var
  i: integer;
begin
  i := IndexOf(APath);
  if i < 0 then
    Result := 0
  else
    Result := Length(FLists[i]);
end;

function TGittanKeeps.Items(const APath: string): TGittanKeepArray;
var
  i: integer;
begin
  i := IndexOf(APath);
  if i < 0 then
    Result := nil
  else
    Result := Copy(FLists[i]);
end;

procedure TGittanKeeps.Prune(const APath: string; ALines: TStrings);
var
  Match: TIntegerDynArray;
  Found: array of boolean;
  i, k, n: integer;
begin
  i := IndexOf(APath);
  if (i < 0) or (Length(FLists[i]) = 0) then
    Exit;
  Match := MatchKeeps(ALines, FLists[i]);
  Found := nil;
  SetLength(Found, Length(FLists[i]));
  for k := 0 to High(Match) do
    if Match[k] >= 0 then
      Found[Match[k]] := True;
  n := 0;
  for k := 0 to High(FLists[i]) do
    if Found[k] then
    begin
      FLists[i][n] := FLists[i][k];
      Inc(n);
    end;
  SetLength(FLists[i], n);
end;

procedure TGittanKeeps.Clear(const APath: string);
var
  i: integer;
begin
  i := IndexOf(APath);
  if i >= 0 then
    FLists[i] := nil;
end;

procedure TGittanKeeps.ClearAll;
begin
  FPaths.Clear;
  FLists := nil;
end;

procedure TGittanKeeps.Apply(const APath: string; ALines: TStrings;
  out AKeptOf: TIntegerDynArray);
var
  OldNum: TIntegerDynArray;
begin
  Apply(APath, ALines, AKeptOf, OldNum);
end;

procedure TGittanKeeps.Apply(const APath: string; ALines: TStrings;
  out AKeptOf, AOldNum: TIntegerDynArray);
var
  i: integer;
begin
  i := IndexOf(APath);
  if i < 0 then
    ApplyKeeps(ALines, [], AKeptOf, AOldNum)
  else
    ApplyKeeps(ALines, FLists[i], AKeptOf, AOldNum);
end;

end.
