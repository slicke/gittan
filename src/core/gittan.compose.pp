unit gittan.compose;

{** Composing commits: the changes of the work tree laid out as a plan
  of commits, each with a message and the changes it takes. A change
  (TGittanChange) is a file as a whole, or one block of a file's diff
  against HEAD, kept as the pairs gittan.keep makes of it, so a file's
  blocks can go into different commits: a commit takes its files with
  the blocks of the other commits left out (PlanLeftOut, which the
  frame hands to gittan.leaveout as it does a block left out by hand).
  A block is found again by its content, so the plan outlives a commit
  of a part of it and a refresh of the diff (SyncPlan). The plan comes
  from the user, who moves changes between commits, or from an agent's
  answer (ComposeInput is what it is shown, ParseComposePlan reads what
  it says). No LCL; tested in tests/testcompose.pp. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson, gittan.keep;

const
  {** The line after one that ends its side of a diff without a newline,
    in a change's Text. }
  NoNewlineNote = '\ No newline at end of file';

const
  {** After a changed line of a block's text that ends in a CR, when
    another changed line of the block does not: an edit of the line
    ending alone shows so. The text alone has it, not the pairs. }
  CrNote = ' '#$E2#$90#$8D;
  {** The unchanged lines a block's text has before and after it. }
  ComposeContext = 3;
  {** The most lines of a file taken whole that its text holds. }
  ComposeWholeLines = 200;

type
  {** One thing a commit of the plan takes: the file Path as a whole
    (Block 0), or the block numbered Block among those of its diff
    (from 1), with its Pairs. Line is the new file's line the block is
    at (0 for a whole file), Added and Deleted its line counts, and
    Text its lines as a diff, marker first, a "@@ line N @@" line
    before each block, for a preview and for the agent. }
  TGittanChange = record
    Path: string;
    Block: integer;
    Pairs: TGittanKeepArray;
    Line, Added, Deleted: integer;
    Text: string;
    {** How a block's added and deleted lines end, a character each in
      their order: '0', '1' with a CR (CrMark), '2' without a newline
      at the end, '3' both. The pairs hold the lines alone, so an edit
      of a line's ending, LF to CRLF or of the last line's newline, is
      seen here alone. }
    Ends: string;
    {** Of a block, the lines of the new file around it, up to
      ComposeContext before and after (the work tree's, whichever block
      they are in, so a commit of another block leaves them as they
      are): which of the same edit made in two places it is, which
      ChangeLost holds an agreed block to. }
    Around: string;
  end;
  TGittanChanges = array of TGittanChange;

  {** A commit of the plan: its message ('' while it has none) and what
    it takes. }
  TGittanComposedCommit = record
    Message: string;
    Changes: TGittanChanges;
  end;
  TGittanComposePlan = array of TGittanComposedCommit;

{** The changes of the file APath, whose diff against HEAD is ALines
  (the whole file as context, ' ', '-' and '+' in column 1; nil or
  empty when there is none to show, a binary): one per block when
  ASplit, else the file as one, with AAdded and ADeleted as its counts
  and the blocks' lines, at most ComposeWholeLines, as its text. A file
  to split whose diff has no block is one whole change too. }
function FileChangesOf(const APath: string; ALines: TStrings; ASplit: boolean;
  AAdded, ADeleted: integer): TGittanChanges;

{** Whether A and B are the same change: the same file whole, or blocks
  of it with the same pairs (where they are aside) and the same Ends:
  a CR or none, and a newline or none at the end. }
function SameChange(const A, B: TGittanChange): boolean;

{** Whether A and B show the same: the same line counts and text, which
  tells an edit of a file taken whole that SameChange does not. A text
  not read on one side (empty: a binary, a file past the diffs read)
  is not compared, the counts alone. }
function SameShown(const A, B: TGittanChange): boolean;

{** Whether AChange is a file taken whole whose text does not show all
  of it: none read (a binary, a file past the diffs read, a change of
  the mode alone) or cut at ComposeWholeLines. An edit of it may leave
  its text and counts as they were (SameShown cannot see it). }
function ShownInPart(const AChange: TGittanChange): boolean;

{** The path of a file ANow takes whole that is not as AShown has it
  (SameShown), or that AShown has in blocks or not at all; '' when each
  is as shown. AShown's blocks are passed over. }
function WholeNotShown(const AShown, ANow: TGittanChanges): string;

{** The path of a change of AAgreed that ANow does not have (SameChange,
  where they are aside, and a block with the same lines around it,
  Around), '' when ANow has each: a block edited or undone since it was
  agreed to is gone from the plan once it is synced, and so is one whose
  place the same edit made elsewhere took, which SyncPlan, going by
  order, may have given its commit. A block of ANow stands for one
  agreed block alone, so the same edit agreed to twice needs it twice. A file agreed to whole may be in blocks now, as SyncPlan puts them in its
  place (WholeNotShown looks at it while it is whole). }
function ChangeLost(const AAgreed, ANow: TGittanChanges): string;

{** How a change is named: its path, with "#" and the block's number
  when it is a block and AChanges holds another change of the file. No
  two changes have one name: a block whose name is also a file's path
  (notes#1 beside a file notes#1) gets a "~" after it. }
function ChangeName(const AChanges: TGittanChanges; AIndex: integer): string;

{** The name of every change in AChanges (ChangeName), from one look at
  the list: for the many blocks of a large file. }
function ChangeNames(const AChanges: TGittanChanges): TStringArray;

{** A plan of one commit that takes every change, with AMessage; as in
  every commit of a plan, the changes go by path and line. Nil without
  changes. }
function OneCommitPlan(const AChanges: TGittanChanges; const AMessage: string): TGittanComposePlan;

{** A plan with a commit per file of AChanges, in the order of their
  paths, each with every change of its file and no message: a start
  for a plan whose commits follow the files. }
function OnePerFilePlan(const AChanges: TGittanChanges): TGittanComposePlan;

{** Brings APlan in step with ANow, the changes as they are: a change
  that is gone (committed, or edited away) is dropped, one kept gets
  its number, line and text from ANow, a commit left with nothing is
  dropped, and the changes no commit has go into the last commit when
  it has no message, else into one more without. Changes with the same
  content (the same edit twice in a file) keep their order by line, so
  each stays in its commit when lines come in above them. AFollow, the
  index of a commit, is where that commit is afterwards, -1 when it was
  dropped.

  Git may draw a file's blocks anew once some of them are committed
  (lines alike near each other: two blocks become one). Blocks of ANow
  that no planned change is, whose lines are those of planned blocks
  gone (the commit just made is not in the diff any more), go into the
  first commit that had one of those, and a commit they leave empty
  gives it its message, which follows the one there; AMerged has their
  files, each once, for the user to look at before a commit goes on. }
procedure SyncPlan(var APlan: TGittanComposePlan; const ANow: TGittanChanges);
procedure SyncPlan(var APlan: TGittanComposePlan; const ANow: TGittanChanges;
  var AFollow: integer);
procedure SyncPlan(var APlan: TGittanComposePlan; const ANow: TGittanChanges;
  var AFollow: integer; out AMerged: TStringArray);
{** With AUnsure, the files, each once, where it is not known which of
  the same edit is which any more: changes with the same content that
  commits of the plan share, fewer or more of them now than planned,
  and one kept that is not on the line it was. Which commit's the one
  left is cannot be told then (the first of two undone moves the
  second up to where no line says it is the second), and going by
  order may have given a commit the other's; the user looks at the
  plan before a commit of it is made, and a commit left with nothing
  by it gives its message to those that kept one of the edit, after
  their own, so none is lost to the guess. As many now as planned are
  paired in the order of their lines and not named, nor are the ones
  left on their lines when one was committed. One undone and the same
  edit made again elsewhere keeps the count: that is not seen here,
  and is another block to ChangeLost only by the lines around it. }
procedure SyncPlan(var APlan: TGittanComposePlan; const ANow: TGittanChanges;
  var AFollow: integer; out AMerged, AUnsure: TStringArray);

{** The files the commit AIndex takes, each once, in the plan's order. }
function PlanPaths(const APlan: TGittanComposePlan; AIndex: integer): TStringArray;

{** The pairs of APath that the commits other than AIndex take: what is
  left out of the file when AIndex is committed. }
function PlanLeftOut(const APlan: TGittanComposePlan; AIndex: integer;
  const APath: string): TGittanKeepArray;

{** Moves the change AChange of the commit AFrom to the commit ATo
  (one past the last makes a new commit without a message), where it
  goes among the others by path and line; a commit left with nothing
  is dropped. Gives the index of the commit it went to, as the plan is
  afterwards, or -1 when nothing moved. }
function MoveChange(var APlan: TGittanComposePlan; AFrom, AChange, ATo: integer): integer;

{** Moves the commit AIndex one place up (ADelta -1) or down (1). Gives
  where it is afterwards. }
function MoveCommit(var APlan: TGittanComposePlan; AIndex, ADelta: integer): integer;

{** The JSON array in AText, an agent's answer, whatever is around it
  (a "[1]" in a sentence before or after): from the last ']' and then
  each one before it, to each '[' in turn whose own ']' it is (the
  brackets counted, JSON strings passed over, so a "[]" in the prose
  before it is not read as the whole), the first that parses as an
  array whose first item is an object and is not inside another array
  that parses ([[{...}]] has no such array); failing that the first
  empty one; nil when none does. With AAnyObject an array with an
  object anywhere in it does too, for the answers whose items are read
  one by one and a stray one is passed over, and failing all that an
  answer that is a valid array alone, in a code fence at most, whatever
  its items ("[null]", no findings). Nil too when a '[' before the one
  found opens objects (a brace next, or with AAnyObject a brace that
  starts a later item of its own, after one of its commas) and does not
  parse up to its own ']': the answer was broken, and a later "[]" or
  an array nested in its items is not it. Only the first 20 '['s are
  tried, each with its own ']', so examples after the answer do not
  crowd it out; an empty array is no answer when a '[' past those, and
  outside the arrays they close, was not tried, nor when any other '['
  opens objects and does not parse (an answer cut off after an example
  "[]"). With AKeys an array of objects counts only when one of its
  objects (the first, without AAnyObject) has one of those keys, so an
  array of other objects after the answer (an example of metadata)
  is not taken for it; a key such as 'path+line' asks for all the keys
  it joins in one object. The caller frees it. }
function FindJSONArray(const AText: string; AAnyObject: boolean = False): TJSONArray;
function FindJSONArray(const AText: string; AAnyObject: boolean;
  const AKeys: array of string): TJSONArray;

{** The first line of a message. }
function MessageSubject(const AMessage: string): string;

{** A name as the agent is shown it: one with a line break or another
  control character in it, or that begins with a double quote, as a JSON
  string, so that it stays on its line, cannot be taken for another and
  can be given back as it is. }
function ShownName(const AName: string): string;

{** What the agent is shown of AChanges: each under a "=== name" line
  (ChangeName) with its text, then the names alone, a line each. }
function ComposeInput(const AChanges: TGittanChanges): string;

{** ComposeInput in its two parts: the changes under their names, and
  in ANames the names alone after a blank line, apart since a path may
  hold any line, the one that heads the names too. }
function ComposeInput(const AChanges: TGittanChanges; out ANames: string): string;

{** The plan in AText, the agent's answer: a JSON array of objects with
  changes (or files), the names ComposeInput gave, and message; it may
  come inside a code fence or after a sentence. A name is taken with
  "./" off it, and "a/" or "b/" when it names nothing with it, in
  another case when that is one file alone; a file's path alone is
  every change of it not yet taken. Each change goes in the first
  commit that names it, a commit left with nothing is dropped, at most
  AMax commits that name a change are kept, and the changes none took,
  those of the commits past the last kept too, go in one more without
  a message, so the plan holds every change. False when AText
  holds no such array. }
function ParseComposePlan(const AText: string; const AChanges: TGittanChanges;
  AMax: integer; out APlan: TGittanComposePlan): boolean;

implementation

uses
  Math, Types, jsonparser, gittan.textfile;

resourcestring
  rsComposeCut = '(the rest of the file''s changes are not shown)';

{ The lines of the block at AFirst..ALast with the unchanged lines
  around it, up to ComposeContext and no further than the next block,
  under its "@@ line N @@" line. A block whose lines end otherwise, some
  in a CR and some not, has CrNote after each that does: LF made CRLF
  is two lines of the same text otherwise. }
procedure AddBlockText(ALines: TStrings; AFirst, ALast, ANewLine: integer;
  AText: TStrings);
var
  i, From, Till: integer;
  Cr, Lf: boolean;
begin
  Cr := False;
  Lf := False;
  for i := AFirst to ALast do
    if HasCr(ALines, i) then
      Cr := True
    else
      Lf := True;
  From := AFirst;
  while (From > 0) and (AFirst - From < ComposeContext) and (ALines[From - 1][1] = ' ') do
    Dec(From);
  Till := ALast;
  while (Till < ALines.Count - 1) and (Till - ALast < ComposeContext) and
    (ALines[Till + 1][1] = ' ') do
    Inc(Till);
  AText.Add(Format('@@ line %d @@', [ANewLine]));
  for i := From to Till do
  begin
    if Cr and Lf and (i >= AFirst) and (i <= ALast) and HasCr(ALines, i) then
      AText.Add(ALines[i] + CrNote)
    else
      AText.Add(ALines[i]);
    { As git writes it: an edit of the last line's ending alone is two
      lines of the same text otherwise. }
    if HasNoNewline(ALines, i) then
      AText.Add(NoNewlineNote);
  end;
end;

{ The new file's lines before AFirst and after ALast, ComposeContext
  each way, the deleted lines passed over and without their markers
  (an added line of another block is unchanged once that is
  committed), as one text: each line ended by #1, #2 between them. }
function AroundOf(ALines: TStrings; AFirst, ALast: integer): string;
var
  i, n: integer;
begin
  Result := '';
  i := AFirst - 1;
  n := 0;
  while (i >= 0) and (n < ComposeContext) do
  begin
    if ALines[i][1] <> '-' then
    begin
      Result := Copy(ALines[i], 2, MaxInt) + #1 + Result;
      Inc(n);
    end;
    Dec(i);
  end;
  Result := Result + #2;
  i := ALast + 1;
  n := 0;
  while (i < ALines.Count) and (n < ComposeContext) do
  begin
    if ALines[i][1] <> '-' then
    begin
      Result := Result + Copy(ALines[i], 2, MaxInt) + #1;
      Inc(n);
    end;
    Inc(i);
  end;
end;

function JoinLines(AText: TStrings): string;
var
  Builder: TStringBuilder;
  i: integer;
begin
  Builder := TStringBuilder.Create;
  try
    for i := 0 to AText.Count - 1 do
    begin
      Builder.Append(AText[i]);
      Builder.Append(#10);
    end;
    Result := Builder.ToString;
  finally
    Builder.Free;
  end;
end;

function FileChangesOf(const APath: string; ALines: TStrings; ASplit: boolean;
  AAdded, ADeleted: integer): TGittanChanges;
var
  Text, Whole: TStringList;
  Change: TGittanChange;
  i, k, First, NewLine, Seen, n: integer;
  Skipped: boolean;
begin
  Result := nil;
  Skipped := False;
  Text := TStringList.Create;
  Whole := TStringList.Create;
  try
    NewLine := 1;
    Seen := 0;
    n := 0;
    i := 0;
    while (ALines <> nil) and (i < ALines.Count) do
    begin
      if ALines[i][1] = ' ' then
      begin
        Inc(i);
        Continue;
      end;
      First := i;
      NewLine := NextNewLine(ALines, Seen, NewLine, First);
      Seen := First;
      Change := Default(TGittanChange);
      Change.Path := APath;
      Change.Line := NewLine;
      while (i < ALines.Count) and (ALines[i][1] <> ' ') do
      begin
        if ALines[i][1] = '-' then
          Inc(Change.Deleted)
        else
          Inc(Change.Added);
        Inc(i);
      end;
      Change.Around := AroundOf(ALines, First, i - 1);
      SetLength(Change.Ends, i - First);
      for k := First to i - 1 do
        Change.Ends[k - First + 1] := Chr(Ord('0') + Ord(HasCr(ALines, k)) +
          2 * Ord(HasNoNewline(ALines, k)));
      Inc(n);
      Text.Clear;
      AddBlockText(ALines, First, i - 1, NewLine, Text);
      if Whole.Count < ComposeWholeLines then
        Whole.AddStrings(Text)
      else
        Skipped := True;
      if ASplit then
      begin
        Change.Block := n;
        Change.Pairs := BlockPairsAt(ALines, First, NewLine);
        Change.Text := JoinLines(Text);
        Insert(Change, Result, Length(Result));
      end;
    end;
    if Result <> nil then
      Exit;
    Change := Default(TGittanChange);
    Change.Path := APath;
    Change.Added := AAdded;
    Change.Deleted := ADeleted;
    if Skipped or (Whole.Count > ComposeWholeLines) then
    begin
      while Whole.Count > ComposeWholeLines do
        Whole.Delete(Whole.Count - 1);
      Whole.Add(rsComposeCut);
    end;
    Change.Text := JoinLines(Whole);
    Insert(Change, Result, 0);
  finally
    Whole.Free;
    Text.Free;
  end;
end;

function SameChange(const A, B: TGittanChange): boolean;
var
  i: integer;
begin
  Result := (A.Path = B.Path) and ((A.Block = 0) = (B.Block = 0)) and
    (Length(A.Pairs) = Length(B.Pairs));
  if Result then
    for i := 0 to High(A.Pairs) do
      if not SameKeep(A.Pairs[i], B.Pairs[i]) then
        Exit(False);
  if Result and (A.Block <> 0) then
    Result := A.Ends = B.Ends;
end;

function SameShown(const A, B: TGittanChange): boolean;
begin
  Result := (A.Added = B.Added) and (A.Deleted = B.Deleted) and
    ((A.Text = B.Text) or (A.Text = '') or (B.Text = ''));
end;

function ShownInPart(const AChange: TGittanChange): boolean;
var
  Text: string;
begin
  if AChange.Block <> 0 then
    Exit(False);
  Text := TrimRight(AChange.Text);
  Result := (Text = '') or (Copy(Text, Length(Text) - Length(rsComposeCut) + 1, MaxInt) =
    rsComposeCut);
end;

function WholeNotShown(const AShown, ANow: TGittanChanges): string;
var
  Shown: TStringList;
  i, At: integer;
begin
  Result := '';
  Shown := TStringList.Create;
  try
    Shown.UseLocale := False;
    Shown.CaseSensitive := True;
    Shown.Sorted := True;
    Shown.Duplicates := dupIgnore;
    for i := 0 to High(AShown) do
      if AShown[i].Block = 0 then
        Shown.AddObject(AShown[i].Path, TObject(PtrInt(i)));
    for i := 0 to High(ANow) do
      if (ANow[i].Block = 0) and (not Shown.Find(ANow[i].Path, At) or
        not SameShown(AShown[PtrInt(Shown.Objects[At])], ANow[i])) then
        Exit(ANow[i].Path);
  finally
    Shown.Free;
  end;
end;

function ChangeName(const AChanges: TGittanChanges; AIndex: integer): string;
var
  i: integer;
  Other: boolean;
begin
  Result := AChanges[AIndex].Path;
  if AChanges[AIndex].Block = 0 then
    Exit;
  Other := False;
  for i := 0 to High(AChanges) do
    if (i <> AIndex) and (AChanges[i].Path = Result) then
      Other := True;
  if not Other then
    Exit;
  Result := Result + '#' + IntToStr(AChanges[AIndex].Block);
  { Two blocks never share a name (the last # parts path and number),
    but a file may be called what a block is. }
  repeat
    Other := False;
    for i := 0 to High(AChanges) do
      if AChanges[i].Path = Result then
        Other := True;
    if Other then
      Result := Result + '~';
  until not Other;
end;

function ChangeNames(const AChanges: TGittanChanges): TStringArray;
var
  Paths: TStringList;
  i, At: integer;
begin
  Result := nil;
  SetLength(Result, Length(AChanges));
  { Each path once, with how many changes are of it. }
  Paths := TStringList.Create;
  try
    Paths.UseLocale := False;
    Paths.CaseSensitive := True;
    Paths.Sorted := True;
    for i := 0 to High(AChanges) do
      if Paths.Find(AChanges[i].Path, At) then
        Paths.Objects[At] := TObject(PtrInt(Paths.Objects[At]) + 1)
      else
        Paths.AddObject(AChanges[i].Path, TObject(PtrInt(1)));
    for i := 0 to High(AChanges) do
    begin
      Result[i] := AChanges[i].Path;
      if (AChanges[i].Block = 0) or not Paths.Find(Result[i], At) or
        (PtrInt(Paths.Objects[At]) < 2) then
        Continue;
      Result[i] := Result[i] + '#' + IntToStr(AChanges[i].Block);
      while Paths.Find(Result[i], At) do
        Result[i] := Result[i] + '~';
    end;
  finally
    Paths.Free;
  end;
end;

{ Whether A comes before B in a commit: by path, then by line. }
function ChangeBefore(const A, B: TGittanChange): boolean;
begin
  if A.Path <> B.Path then
    Result := A.Path < B.Path
  else
    Result := A.Line < B.Line;
end;

{ AChange into AChanges, among the others by path and line. }
procedure PlaceChange(var AChanges: TGittanChanges; const AChange: TGittanChange);
var
  i: integer;
begin
  i := Length(AChanges);
  while (i > 0) and ChangeBefore(AChange, AChanges[i - 1]) do
    Dec(i);
  Insert(AChange, AChanges, i);
end;

{ AChanges in order by path and line, those alike left as they were (a
  merge sort: an agent may name 40,000 blocks of a generated file from
  the last up, which an insertion sort took as many squared steps for). }
procedure SortChanges(var AChanges: TGittanChanges);
var
  Other, Swap: TGittanChanges;
  Width, Lo, Mid, Hi, a, b, k, n: integer;
  Sorted: boolean;
begin
  n := Length(AChanges);
  { Mostly in order already (SyncPlan's): no copy then. }
  Sorted := True;
  for k := 1 to n - 1 do
    if ChangeBefore(AChanges[k], AChanges[k - 1]) then
    begin
      Sorted := False;
      Break;
    end;
  if Sorted then
    Exit;
  Other := nil;
  SetLength(Other, n);
  Width := 1;
  while Width < n do
  begin
    Lo := 0;
    while Lo < n do
    begin
      Mid := Min(Lo + Width, n);
      Hi := Min(Lo + 2 * Width, n);
      a := Lo;
      b := Mid;
      for k := Lo to Hi - 1 do
        if (a < Mid) and ((b >= Hi) or not ChangeBefore(AChanges[b], AChanges[a])) then
        begin
          Other[k] := AChanges[a];
          Inc(a);
        end
        else
        begin
          Other[k] := AChanges[b];
          Inc(b);
        end;
      Lo := Hi;
    end;
    Swap := AChanges;
    AChanges := Other;
    Other := Swap;
    Width := Width * 2;
  end;
end;

function OneCommitPlan(const AChanges: TGittanChanges; const AMessage: string): TGittanComposePlan;
var
  i: integer;
begin
  Result := nil;
  if AChanges = nil then
    Exit;
  SetLength(Result, 1);
  Result[0].Message := AMessage;
  for i := 0 to High(AChanges) do
    PlaceChange(Result[0].Changes, AChanges[i]);
end;

function OnePerFilePlan(const AChanges: TGittanChanges): TGittanComposePlan;
var
  All: TGittanComposePlan;
  i: integer;
begin
  Result := nil;
  { By path and line first: a file's changes then lie together. }
  All := OneCommitPlan(AChanges, '');
  if All = nil then
    Exit;
  for i := 0 to High(All[0].Changes) do
  begin
    if (i = 0) or (All[0].Changes[i].Path <> All[0].Changes[i - 1].Path) then
      SetLength(Result, Length(Result) + 1);
    Insert(All[0].Changes[i], Result[High(Result)].Changes,
      Length(Result[High(Result)].Changes));
  end;
end;

{ For each line of APlanned the index in ANow of the line it goes with,
  -1 for none: as many pairs as the shorter list has, in the order both
  are in (the first of one never with a later one than the second's),
  and of those the pairs whose lines lie nearest in all. Both lists are
  in rising order. }
function PairInOrder(const APlanned, ANow: array of integer): TIntegerDynArray;
const
  Far = High(int64) div 2;
  { The most cells of the table, 8 bytes each: 16 MB of them. }
  MaxCells = 2 * 1024 * 1024;
var
  Cost: array of array of int64;
  Swap: boolean;
  m, n, a, b, p, q, k: integer;

  function Short(AIndex: integer): integer;
  begin
    if Swap then
      Result := ANow[AIndex]
    else
      Result := APlanned[AIndex];
  end;

  function Long(AIndex: integer): integer;
  begin
    if Swap then
      Result := APlanned[AIndex]
    else
      Result := ANow[AIndex];
  end;

  procedure Put(AShort, ALong: integer);
  begin
    if Swap then
      Result[ALong] := AShort
    else
      Result[AShort] := ALong;
  end;

begin
  Result := nil;
  SetLength(Result, Length(APlanned));
  for a := 0 to High(Result) do
    Result[a] := -1;
  { Every line of the shorter list gets one of the longer. }
  Swap := Length(APlanned) > Length(ANow);
  if Swap then
  begin
    m := Length(ANow);
    n := Length(APlanned);
  end
  else
  begin
    m := Length(APlanned);
    n := Length(ANow);
  end;
  if m = 0 then
    Exit;
  { As many of each go together one way only, which is every time
    nothing came or went. }
  if m = n then
  begin
    for a := 0 to m - 1 do
      Result[a] := a;
    Exit;
  end;
  { A group too large for the table (thousands of one edit in a
    generated file): the lines that are where they were go together
    first, which is all that are left after a commit took some of them
    (the work tree's lines stay), and between two such the rest from
    the start, in order still, rather than by the nearest lines. Two
    lines at one place go together only when those of the shorter list
    before them, and those after, still have as many of the longer to
    go with: every line of the shorter gets one here too. }
  if int64(m + 1) * (n + 1) > MaxCells then
  begin
    a := 0;
    b := 0;
    while a < m do
    begin
      p := a;
      q := b;
      while (p < m) and (q < n) and ((Short(p) <> Long(q)) or (p - a > q - b) or
        (m - p > n - q)) do
        if Short(p) < Long(q) then
          Inc(p)
        else
          Inc(q);
      if (p >= m) or (q >= n) then
      begin
        p := m;
        q := n;
      end;
      for k := 0 to Min(p - a, q - b) - 1 do
        Put(a + k, b + k);
      if p < m then
        Put(p, q);
      a := p + 1;
      b := q + 1;
    end;
    Exit;
  end;
  { Cost[a, b]: the least for the first a of the shorter among the
    first b of the longer. }
  Cost := nil;
  SetLength(Cost, m + 1, n + 1);
  for a := 1 to m do
    for b := 0 to n do
      if b < a then
        Cost[a, b] := Far
      else
        Cost[a, b] := Min(Cost[a, b - 1],
          Min(Far, Cost[a - 1, b - 1] + Abs(int64(Short(a - 1)) - Long(b - 1))));
  a := m;
  b := n;
  while a > 0 do
    if (b > a) and (Cost[a, b] = Cost[a, b - 1]) then
      Dec(b)
    else
    begin
      Put(a - 1, b - 1);
      Dec(a);
      Dec(b);
    end;
end;

{ A number of what SameChange compares, the same for two changes it
  calls the same (FNV-1a, which wraps around). }
{$PUSH}{$Q-}{$R-}
function ChangeHash(const AChange: TGittanChange): cardinal;

  procedure Mix(AByte: byte);
  begin
    Result := (Result xor AByte) * 16777619;
  end;

  procedure MixText(const AText: string);
  var
    i: integer;
  begin
    for i := 1 to Length(AText) do
      Mix(Ord(AText[i]));
    Mix(0);
  end;

var
  i: integer;
begin
  Result := 2166136261;
  MixText(AChange.Path);
  Mix(Ord(AChange.Block = 0));
  for i := 0 to High(AChange.Pairs) do
  begin
    Mix(Ord(AChange.Pairs[i].HasOld) + 2 * Ord(AChange.Pairs[i].HasNew));
    if AChange.Pairs[i].HasOld then
      MixText(AChange.Pairs[i].Old);
    if AChange.Pairs[i].HasNew then
      MixText(AChange.Pairs[i].New);
  end;
  { Blocks that differ in their line ends alone are not one group: a
    match would go past every one of the other kind first. }
  if AChange.Block <> 0 then
    MixText(AChange.Ends);
end;
{$POP}

function ChangeLost(const AAgreed, ANow: TGittanChanges): string;
var
  Have: TStringList;
  Used: array of boolean;
  { At the first entry of each group of a hash, the first of the group
    that may still be unused: thousands of one edit are not gone through
    again from the start for each agreed one. }
  Skip: array of integer;
  i, At, Start, Other: integer;
  Key: string;
  Kept: boolean;
begin
  Result := '';
  { A block of ANow stands for one agreed block alone, so of the same
    edit agreed to twice, one undone is missed. }
  Used := nil;
  SetLength(Used, Length(ANow));
  Skip := nil;
  { Each change of ANow under its hash and each file under its path, so
    a commit of thousands of blocks is not held against itself. }
  Have := TStringList.Create;
  try
    Have.UseLocale := False;
    Have.CaseSensitive := True;
    Have.Sorted := True;
    Have.Duplicates := dupAccept;
    for i := 0 to High(ANow) do
    begin
      Have.AddObject('#' + IntToHex(ChangeHash(ANow[i]), 8) + #0 + ANow[i].Around,
        TObject(PtrInt(i)));
      Have.AddObject('/' + ANow[i].Path, TObject(PtrInt(i)));
    end;
    SetLength(Skip, Have.Count);
    for i := 0 to High(Skip) do
      Skip[i] := i;
    for i := 0 to High(AAgreed) do
    begin
      if AAgreed[i].Block = 0 then
        Kept := Have.Find('/' + AAgreed[i].Path, At)
      else
      begin
        Kept := False;
        { With the lines around it: the same edit made elsewhere, in
          place of one undone, is another block. }
        Key := '#' + IntToHex(ChangeHash(AAgreed[i]), 8) + #0 + AAgreed[i].Around;
        if Have.Find(Key, At) then
        begin
          { From the first of those alike not taken yet. A hash shared
            by changes that differ leaves those not taken, which
            SameChange still tells apart. }
          while (At > 0) and (Have[At - 1] = Key) do
            Dec(At);
          Start := At;
          At := Skip[Start];
          while not Kept and (At < Have.Count) and (Have[At] = Key) do
          begin
            Other := PtrInt(Have.Objects[At]);
            Kept := not Used[Other] and SameChange(AAgreed[i], ANow[Other]);
            if Kept then
              Used[Other] := True;
            Inc(At);
          end;
          At := Skip[Start];
          while (At < Have.Count) and (Have[At] = Key) and
            Used[PtrInt(Have.Objects[At])] do
            Inc(At);
          Skip[Start] := At;
        end;
      end;
      if not Kept then
        Exit(AAgreed[i].Path);
    end;
  finally
    Have.Free;
  end;
end;

procedure SyncPlan(var APlan: TGittanComposePlan; const ANow: TGittanChanges);
var
  Follow: integer;
begin
  Follow := -1;
  SyncPlan(APlan, ANow, Follow);
end;

procedure SyncPlan(var APlan: TGittanComposePlan; const ANow: TGittanChanges;
  var AFollow: integer);
var
  Merged: TStringArray;
begin
  SyncPlan(APlan, ANow, AFollow, Merged);
end;

{ The lines of AChange's pairs, each its side's letter and text, and
  its lines' ends, each '~' and its Ends character: a block redrawn
  holds the same lines with the same ends, a CR or a newline at the end
  that came or went is an edit. The ends are counted, not tied to their
  lines (Ends has no sides), which tells every edit but two lines that
  traded their ends. }
procedure AddPairLines(const AChange: TGittanChange; ALines: TStrings);
var
  k: integer;
begin
  for k := 0 to High(AChange.Pairs) do
  begin
    if AChange.Pairs[k].HasOld then
      ALines.Add('-' + AChange.Pairs[k].Old);
    if AChange.Pairs[k].HasNew then
      ALines.Add('+' + AChange.Pairs[k].New);
  end;
  for k := 1 to Length(AChange.Ends) do
    ALines.Add('~' + AChange.Ends[k]);
end;

{ The order of AKeys' indexes by key, those of one key in the order
  they are in (a merge sort: thousands of one edit in a generated file
  were millions of steps as an insertion sort). }
function StableOrder(const AKeys: TIntegerDynArray): TIntegerDynArray;
var
  Other, Swap: TIntegerDynArray;
  Width, Lo, Mid, Hi, a, b, k: integer;
begin
  Result := nil;
  SetLength(Result, Length(AKeys));
  for k := 0 to High(Result) do
    Result[k] := k;
  Other := nil;
  SetLength(Other, Length(AKeys));
  Width := 1;
  while Width < Length(AKeys) do
  begin
    Lo := 0;
    while Lo < Length(AKeys) do
    begin
      Mid := Min(Lo + Width, Length(AKeys));
      Hi := Min(Lo + 2 * Width, Length(AKeys));
      a := Lo;
      b := Mid;
      for k := Lo to Hi - 1 do
        if (a < Mid) and ((b >= Hi) or (AKeys[Result[a]] <= AKeys[Result[b]])) then
        begin
          Other[k] := Result[a];
          Inc(a);
        end
        else
        begin
          Other[k] := Result[b];
          Inc(b);
        end;
      Lo := Hi;
    end;
    Swap := Result;
    Result := Other;
    Other := Swap;
    Width := Width * 2;
  end;
end;

procedure SyncPlan(var APlan: TGittanComposePlan; const ANow: TGittanChanges;
  var AFollow: integer; out AMerged: TStringArray);
var
  Unsure: TStringArray;
begin
  SyncPlan(APlan, ANow, AFollow, AMerged, Unsure);
end;

procedure SyncPlan(var APlan: TGittanComposePlan; const ANow: TGittanChanges;
  var AFollow: integer; out AMerged, AUnsure: TStringArray);
type
  TPlace = record
    Commit, Change: integer;
  end;
var
  Taken: array of boolean;
  Done, Gone: array of array of boolean;
  Same: array of TPlace;
  Rest: TGittanChanges;
  Blocks: array of TGittanChanges;
  Planned, Lines, Fresh, Pairs, Gave, Found, Order: TIntegerDynArray;
  { The commits that took a commit's blocks, each once, lowest first. }
  Donor: array of TIntegerDynArray;
  Flat: array of TPlace;
  NowPaths, Left, Own, WholePaths: TStringList;
  NowOf, GoneOf: array of TIntegerDynArray;
  Whole: TIntegerDynArray;
  t, Target, Remaining: integer;
  Fits, Shared, Moved: boolean;
  Sides: array of byte;
  Losers, Keepers: TIntegerDynArray;
  FlatKey, NowKey: array of cardinal;
  FlatHead, FlatNext, NowHead, NowNext: TIntegerDynArray;
  i, j, k, p, q, f, g, n, Total, Size: integer;

  procedure GaveTo(AFrom, ATo: integer);
  var
    k: integer;
  begin
    if AFrom = ATo then
      Exit;
    k := 0;
    while (k <= High(Donor[AFrom])) and (Donor[AFrom][k] < ATo) do
      Inc(k);
    if (k > High(Donor[AFrom])) or (Donor[AFrom][k] <> ATo) then
      Insert(ATo, Donor[AFrom], k);
  end;

begin
  AMerged := nil;
  AUnsure := nil;
  Sides := nil;
  Donor := nil;
  SetLength(Donor, Length(APlan));
  Taken := nil;
  SetLength(Taken, Length(ANow));
  Done := nil;
  SetLength(Done, Length(APlan));
  Gone := nil;
  SetLength(Gone, Length(APlan));
  for i := 0 to High(APlan) do
  begin
    SetLength(Done[i], Length(APlan[i].Changes));
    SetLength(Gone[i], Length(APlan[i].Changes));
  end;
  { The plan's changes and those there are now, each in the list of its
    content's hash (ChangeHash), in their order: a change is held
    against those of its list alone. Each against every other was 500
    million comparisons for a file of 16,000 blocks, at every showing of
    the plan. }
  Total := 0;
  for i := 0 to High(APlan) do
    Inc(Total, Length(APlan[i].Changes));
  Size := 16;
  while Size < 2 * (Total + Length(ANow)) do
    Size := Size * 2;
  Flat := nil;
  SetLength(Flat, Total);
  FlatKey := nil;
  SetLength(FlatKey, Total);
  FlatNext := nil;
  SetLength(FlatNext, Total);
  NowKey := nil;
  SetLength(NowKey, Length(ANow));
  NowNext := nil;
  SetLength(NowNext, Length(ANow));
  FlatHead := nil;
  SetLength(FlatHead, Size);
  NowHead := nil;
  SetLength(NowHead, Size);
  for k := 0 to Size - 1 do
  begin
    FlatHead[k] := -1;
    NowHead[k] := -1;
  end;
  f := 0;
  for i := 0 to High(APlan) do
    for j := 0 to High(APlan[i].Changes) do
    begin
      Flat[f].Commit := i;
      Flat[f].Change := j;
      FlatKey[f] := ChangeHash(APlan[i].Changes[j]);
      Inc(f);
    end;
  for f := Total - 1 downto 0 do
  begin
    k := FlatKey[f] and cardinal(Size - 1);
    FlatNext[f] := FlatHead[k];
    FlatHead[k] := f;
  end;
  for g := High(ANow) downto 0 do
  begin
    NowKey[g] := ChangeHash(ANow[g]);
    k := NowKey[g] and cardinal(Size - 1);
    NowNext[g] := NowHead[k];
    NowHead[k] := g;
  end;
  for f := 0 to Total - 1 do
  begin
    i := Flat[f].Commit;
    j := Flat[f].Change;
    if Done[i][j] then
      Continue;
    { The same edit may be in a file twice, and in two commits: the
      plan's changes with this content and those there are now, each
      by line, go together in that order. The nearest alone would
      swap two of them once lines came in over both (10 and 20, now
      110 and 120: the second is nearer 110). }
    Found := nil;
    Lines := nil;
    n := 0;
    g := FlatHead[FlatKey[f] and cardinal(Size - 1)];
    while g >= 0 do
    begin
      p := Flat[g].Commit;
      q := Flat[g].Change;
      if (FlatKey[g] = FlatKey[f]) and not Done[p][q] and
        SameChange(APlan[i].Changes[j], APlan[p].Changes[q]) then
      begin
        Done[p][q] := True;
        if n = Length(Found) then
        begin
          SetLength(Found, 2 * n + 4);
          SetLength(Lines, 2 * n + 4);
        end;
        Found[n] := g;
        Lines[n] := APlan[p].Changes[q].Line;
        Inc(n);
      end;
      g := FlatNext[g];
    end;
    SetLength(Found, n);
    SetLength(Lines, n);
    Order := StableOrder(Lines);
    Same := nil;
    SetLength(Same, n);
    Planned := nil;
    SetLength(Planned, n);
    for k := 0 to n - 1 do
    begin
      Same[k] := Flat[Found[Order[k]]];
      Planned[k] := Lines[Order[k]];
    end;
    Found := nil;
    Lines := nil;
    n := 0;
    g := NowHead[FlatKey[f] and cardinal(Size - 1)];
    while g >= 0 do
    begin
      if (NowKey[g] = FlatKey[f]) and not Taken[g] and
        SameChange(APlan[i].Changes[j], ANow[g]) then
      begin
        if n = Length(Found) then
        begin
          SetLength(Found, 2 * n + 4);
          SetLength(Lines, 2 * n + 4);
        end;
        Found[n] := g;
        Lines[n] := ANow[g].Line;
        Inc(n);
      end;
      g := NowNext[g];
    end;
    SetLength(Found, n);
    SetLength(Lines, n);
    Order := StableOrder(Lines);
    Fresh := nil;
    SetLength(Fresh, n);
    for k := 0 to n - 1 do
    begin
      Fresh[k] := Found[Order[k]];
      Order[k] := Lines[Order[k]];
    end;
    Lines := Order;
    Pairs := PairInOrder(Planned, Lines);
    { Another count of the same edit than planned, over more than one
      commit, and one kept that is not where it was: which is which is
      a guess (AUnsure). A list sorted by path, as the plan's changes
      are not across commits. }
    if (Length(Same) <> Length(Lines)) and (Length(Same) > 1) then
    begin
      Shared := False;
      Moved := False;
      for k := 0 to High(Same) do
      begin
        Shared := Shared or (Same[k].Commit <> Same[0].Commit);
        Moved := Moved or ((Pairs[k] >= 0) and (Planned[k] <> Lines[Pairs[k]]));
      end;
      if Shared and Moved then
      begin
        k := 0;
        while (k <= High(AUnsure)) and (AUnsure[k] <> APlan[i].Changes[j].Path) do
          Inc(k);
        if k > High(AUnsure) then
          Insert(APlan[i].Changes[j].Path, AUnsure, k);
        { The one left may be the edit of a commit that got none: its
          message goes to each commit that kept one, should it be left
          with nothing, so the user has every message to look at. }
        { Each commit once, as one that lost the edit (1) or kept it
          (2): thousands of the edit in two commits are one pair of
          commits, not millions of pairs of blocks. }
        if Sides = nil then
          SetLength(Sides, Length(APlan));
        Losers := nil;
        Keepers := nil;
        for k := 0 to High(Same) do
        begin
          p := Same[k].Commit;
          if (Pairs[k] < 0) and (Sides[p] and 1 = 0) then
          begin
            Sides[p] := Sides[p] or 1;
            Insert(p, Losers, Length(Losers));
          end
          else if (Pairs[k] >= 0) and (Sides[p] and 2 = 0) then
          begin
            Sides[p] := Sides[p] or 2;
            Insert(p, Keepers, Length(Keepers));
          end;
        end;
        for k := 0 to High(Losers) do
          for p := 0 to High(Keepers) do
            GaveTo(Losers[k], Keepers[p]);
        for k := 0 to High(Losers) do
          Sides[Losers[k]] := 0;
        for k := 0 to High(Keepers) do
          Sides[Keepers[k]] := 0;
      end;
    end;
    for k := 0 to High(Same) do
      if Pairs[k] < 0 then
        Gone[Same[k].Commit][Same[k].Change] := True
      else
      begin
        Taken[Fresh[Pairs[k]]] := True;
        APlan[Same[k].Commit].Changes[Same[k].Change] := ANow[Fresh[Pairs[k]]];
      end;
  end;
  { A file planned whole that is in blocks now (one past the limit of
    files diffed, which a commit before it brought within it): the file
    is the same, and its blocks take its place in its commit. }
  Blocks := nil;
  SetLength(Blocks, Length(APlan));
  for i := 0 to High(APlan) do
    for j := 0 to High(APlan[i].Changes) do
      if Gone[i][j] and (APlan[i].Changes[j].Block = 0) then
        for k := 0 to High(ANow) do
          if not Taken[k] and (ANow[k].Block <> 0) and
            (ANow[k].Path = APlan[i].Changes[j].Path) then
          begin
            Taken[k] := True;
            Insert(ANow[k], Blocks[i], Length(Blocks[i]));
          end;
  { Blocks git drew anew: per file, the lines of its blocks no change
    took are matched against those of its planned blocks gone, from the
    last commit back (the commit just made is the first, and its lines
    are in no block now). Only when every line is one of theirs are the
    blocks theirs; an edit made meanwhile has lines of its own. }
  { A file planned in blocks that is one whole change now (binary now,
    deleted, or taken out of the index): it goes to the first commit
    that had a block of it, the commits it empties give that one their
    messages, and the user looks at it before it is committed. }
  WholePaths := TStringList.Create;
  try
    WholePaths.UseLocale := False;
    WholePaths.CaseSensitive := True;
    WholePaths.Sorted := True;
    WholePaths.Duplicates := dupIgnore;
    for k := 0 to High(ANow) do
      if not Taken[k] and (ANow[k].Block = 0) then
        WholePaths.AddObject(ANow[k].Path, TObject(PtrInt(k)));
    if WholePaths.Count > 0 then
    begin
      Whole := nil;
      SetLength(Whole, WholePaths.Count);
      for t := 0 to High(Whole) do
        Whole[t] := -1;
      for f := 0 to Total - 1 do
      begin
        i := Flat[f].Commit;
        j := Flat[f].Change;
        if not Gone[i][j] or (APlan[i].Changes[j].Block = 0) or
          not WholePaths.Find(APlan[i].Changes[j].Path, t) then
          Continue;
        if Whole[t] < 0 then
        begin
          Whole[t] := i;
          k := PtrInt(WholePaths.Objects[t]);
          Taken[k] := True;
          Insert(ANow[k], Blocks[i], Length(Blocks[i]));
          Insert(ANow[k].Path, AMerged, Length(AMerged));
        end
        else
          GaveTo(i, Whole[t]);
      end;
    end;
  finally
    WholePaths.Free;
  end;
  NowPaths := TStringList.Create;
  Left := TStringList.Create;
  Own := TStringList.Create;
  try
    { Each file with blocks no change took, and per file those blocks
      and its planned blocks gone, from the last commit back: one look
      per change, not one per file at every change. }
    NowPaths.UseLocale := False;
    NowPaths.CaseSensitive := True;
    NowPaths.Sorted := True;
    NowPaths.Duplicates := dupIgnore;
    for k := 0 to High(ANow) do
      if not Taken[k] and (ANow[k].Block <> 0) then
        NowPaths.Add(ANow[k].Path);
    NowOf := nil;
    SetLength(NowOf, NowPaths.Count);
    GoneOf := nil;
    SetLength(GoneOf, NowPaths.Count);
    if NowPaths.Count > 0 then
    begin
      for k := 0 to High(ANow) do
        if not Taken[k] and NowPaths.Find(ANow[k].Path, t) then
          Insert(k, NowOf[t], Length(NowOf[t]));
      for f := Total - 1 downto 0 do
      begin
        i := Flat[f].Commit;
        j := Flat[f].Change;
        if Gone[i][j] and (APlan[i].Changes[j].Block <> 0) and
          NowPaths.Find(APlan[i].Changes[j].Path, t) then
          Insert(f, GoneOf[t], Length(GoneOf[t]));
      end;
    end;
    { What is left as each line once and its count (Objects): a sorted
      list a line was added to and deleted from, one at a time, moved
      its tail at every step, billions of moves for a generated file of
      40,000 blocks that all changed. }
    Left.UseLocale := False;
    Left.CaseSensitive := True;
    Own.UseLocale := False;
    Own.CaseSensitive := True;
    for t := 0 to NowPaths.Count - 1 do
    begin
      Own.Clear;
      for k := 0 to High(NowOf[t]) do
        AddPairLines(ANow[NowOf[t][k]], Own);
      Own.Sort;
      Left.Sorted := False;
      Left.Clear;
      for k := 0 to Own.Count - 1 do
        if (Left.Count > 0) and (Left[Left.Count - 1] = Own[k]) then
          Left.Objects[Left.Count - 1] := TObject(PtrInt(Left.Objects[Left.Count - 1]) + 1)
        else
          Left.AddObject(Own[k], TObject(PtrInt(1)));
      Left.Sorted := True;
      Remaining := Own.Count;
      Target := -1;
      Gave := nil;
      for g := 0 to High(GoneOf[t]) do
      begin
        if Remaining = 0 then
          Break;
        i := Flat[GoneOf[t][g]].Commit;
        j := Flat[GoneOf[t][g]].Change;
        { Taken out of what is left when all its lines are there, each
          as many times as it has it. }
        Own.Clear;
        AddPairLines(APlan[i].Changes[j], Own);
        Own.Sort;
        Fits := Own.Count > 0;
        k := 0;
        while Fits and (k < Own.Count) do
        begin
          n := k + 1;
          while (n < Own.Count) and (Own[n] = Own[k]) do
            Inc(n);
          Fits := Left.Find(Own[k], p) and (PtrInt(Left.Objects[p]) >= n - k);
          k := n;
        end;
        if Fits then
        begin
          for k := 0 to Own.Count - 1 do
            if Left.Find(Own[k], p) then
              Left.Objects[p] := TObject(PtrInt(Left.Objects[p]) - 1);
          Dec(Remaining, Own.Count);
          Insert(i, Gave, Length(Gave));
          Target := i;
        end;
      end;
      if (Target < 0) or (Remaining > 0) then
        Continue;
      for k := 0 to High(Gave) do
        GaveTo(Gave[k], Target);
      for k := 0 to High(NowOf[t]) do
      begin
        Taken[NowOf[t][k]] := True;
        Insert(ANow[NowOf[t][k]], Blocks[Target], Length(Blocks[Target]));
      end;
      Insert(NowPaths[t], AMerged, Length(AMerged));
    end;
  finally
    Own.Free;
    Left.Free;
    NowPaths.Free;
  end;
  for i := High(APlan) downto 0 do
  begin
    { The changes kept moved down over the gone ones in one pass: a
      Delete each would move the rest every time. }
    k := 0;
    for j := 0 to High(APlan[i].Changes) do
      if not Gone[i][j] then
      begin
        if k <> j then
          APlan[i].Changes[k] := APlan[i].Changes[j];
        Inc(k);
      end;
    SetLength(APlan[i].Changes, k);
    { A change kept took its line from now, and two blocks of a file
      may have changed places: in order again before more are placed. }
    SortChanges(APlan[i].Changes);
    for k := 0 to High(Blocks[i]) do
      PlaceChange(APlan[i].Changes, Blocks[i][k]);
  end;
  { The messages before a commit is taken out of the plan: a commit may
    give its message to a later one (AUnsure), whose place in the plan
    a commit dropped before it would have moved. }
  for i := High(APlan) downto 0 do
    { Its blocks went to other commits: its message goes with them, to
      each that took some, since it may tell of what any of them has;
      the plan stops for the user to look at it (AMerged, AUnsure). }
    if (APlan[i].Changes = nil) and (Trim(APlan[i].Message) <> '') then
      for k := 0 to High(Donor[i]) do
        if Trim(APlan[Donor[i][k]].Message) = '' then
          APlan[Donor[i][k]].Message := APlan[i].Message
        else
          APlan[Donor[i][k]].Message := TrimRight(APlan[Donor[i][k]].Message) + #10#10 +
            APlan[i].Message;
  for i := High(APlan) downto 0 do
  begin
    if APlan[i].Changes = nil then
    begin
      Delete(APlan, i, 1);
      if i = AFollow then
        AFollow := -1
      else if i < AFollow then
        Dec(AFollow);
    end;
  end;
  Rest := nil;
  for k := 0 to High(ANow) do
    if not Taken[k] then
      Insert(ANow[k], Rest, Length(Rest));
  if Rest = nil then
    Exit;
  if (APlan = nil) or (APlan[High(APlan)].Message <> '') then
    SetLength(APlan, Length(APlan) + 1);
  for k := 0 to High(Rest) do
    PlaceChange(APlan[High(APlan)].Changes, Rest[k]);
end;

function PlanPaths(const APlan: TGittanComposePlan; AIndex: integer): TStringArray;
var
  i: integer;
begin
  Result := nil;
  if (AIndex < 0) or (AIndex > High(APlan)) then
    Exit;
  { A commit's changes go by path (PlaceChange), so a file's lie
    together. }
  for i := 0 to High(APlan[AIndex].Changes) do
    if (Result = nil) or (Result[High(Result)] <> APlan[AIndex].Changes[i].Path) then
      Insert(APlan[AIndex].Changes[i].Path, Result, Length(Result));
end;

function PlanLeftOut(const APlan: TGittanComposePlan; AIndex: integer;
  const APath: string): TGittanKeepArray;
var
  i, j, k: integer;
begin
  Result := nil;
  for i := 0 to High(APlan) do
    if i <> AIndex then
      for j := 0 to High(APlan[i].Changes) do
        if APlan[i].Changes[j].Path = APath then
          for k := 0 to High(APlan[i].Changes[j].Pairs) do
            Insert(APlan[i].Changes[j].Pairs[k], Result, Length(Result));
end;

function MoveChange(var APlan: TGittanComposePlan; AFrom, AChange, ATo: integer): integer;
var
  Change: TGittanChange;
begin
  Result := -1;
  if (AFrom < 0) or (AFrom > High(APlan)) or (ATo < 0) or (ATo > Length(APlan)) or
    (ATo = AFrom) or (AChange < 0) or (AChange > High(APlan[AFrom].Changes)) then
    Exit;
  { The only change of a commit into a new one would only lose the
    message. }
  if (ATo = Length(APlan)) and (Length(APlan[AFrom].Changes) = 1) then
    Exit;
  Change := APlan[AFrom].Changes[AChange];
  Delete(APlan[AFrom].Changes, AChange, 1);
  if ATo = Length(APlan) then
    SetLength(APlan, Length(APlan) + 1);
  PlaceChange(APlan[ATo].Changes, Change);
  Result := ATo;
  if APlan[AFrom].Changes = nil then
  begin
    Delete(APlan, AFrom, 1);
    if AFrom < Result then
      Dec(Result);
  end;
end;

function MoveCommit(var APlan: TGittanComposePlan; AIndex, ADelta: integer): integer;
var
  Commit: TGittanComposedCommit;
begin
  Result := AIndex;
  if (AIndex < 0) or (AIndex > High(APlan)) or (AIndex + ADelta < 0) or
    (AIndex + ADelta > High(APlan)) or (ADelta = 0) then
    Exit;
  Commit := APlan[AIndex];
  APlan[AIndex] := APlan[AIndex + ADelta];
  APlan[AIndex + ADelta] := Commit;
  Result := AIndex + ADelta;
end;

function FindJSONArray(const AText: string; AAnyObject: boolean): TJSONArray;
begin
  Result := FindJSONArray(AText, AAnyObject, []);
end;

function FindJSONArray(const AText: string; AAnyObject: boolean;
  const AKeys: array of string): TJSONArray;

  { An object of the answer's shape: with one of AKeys, when given. A
    key such as 'path+line' asks for all of the keys it joins. }
  function Shaped(AData: TJSONData): boolean;
  var
    k: integer;
    Parts: TStringArray;
    Part: string;
    All: boolean;
  begin
    if not (AData is TJSONObject) then
      Exit(False);
    if Length(AKeys) = 0 then
      Exit(True);
    for k := 0 to High(AKeys) do
    begin
      Parts := AKeys[k].Split(['+']);
      All := Length(Parts) > 0;
      for Part in Parts do
        if TJSONObject(AData).Find(Part) = nil then
          All := False;
      if All then
        Exit(True);
    end;
    Result := False;
  end;

  function HasObject(AData: TJSONData): boolean;
  var
    k: integer;
  begin
    if AData.Count = 0 then
      Exit(True);
    if not AAnyObject then
      Exit(Shaped(AData.Items[0]));
    for k := 0 to AData.Count - 1 do
      if Shaped(AData.Items[k]) then
        Exit(True);
    Result := False;
  end;

  { The '[' at AText[AAt] opens an array of objects: an opening brace
    comes next, whitespace passed over. With AAnyObject, where an object
    may come after other items, a brace that starts a later item does
    too: one after a comma of the array's own, not one nested in an
    item or inside a JSON string, so "[See {this}]" in the prose is no
    array of objects. }
  function OpensObjects(AAt: integer): boolean;
  var
    k, Depth: integer;
    AtItem, InString: boolean;
  begin
    Depth := 0;
    AtItem := True;
    InString := False;
    k := AAt + 1;
    while k <= Length(AText) do
    begin
      if InString then
      begin
        if AText[k] = '\' then
          Inc(k)
        else if AText[k] = '"' then
          InString := False;
      end
      else if not (AText[k] in [' ', #9, #10, #13]) then
      begin
        if AtItem and (Depth = 0) and (AText[k] = '{') then
          Exit(True);
        if not AAnyObject then
          Exit(False);
        AtItem := False;
        case AText[k] of
          '"': InString := True;
          '[', '{': Inc(Depth);
          ']', '}':
            if Depth = 0 then
              Exit(False)
            else
              Dec(Depth);
          ',': AtItem := Depth = 0;
        end;
      end;
      Inc(k);
    end;
    Result := False;
  end;

  { Where the bracket at AText[AAt] closes: the closing bracket or brace
    that brings the count of them back to none, those in a JSON string
    passed over; 0 when none does. GetJSON takes a valid start and leaves the
    rest ("[] or [...]" is []), so a '[' and a ']' are tried together
    only when this ']' is that '['s own. }
  function MatchClose(AAt: integer): integer;
  var
    k, Depth: integer;
    InString: boolean;
  begin
    Depth := 0;
    InString := False;
    k := AAt;
    while k <= Length(AText) do
    begin
      if InString then
      begin
        if AText[k] = '\' then
          Inc(k)
        else if AText[k] = '"' then
          InString := False;
      end
      else
        case AText[k] of
          '"': InString := True;
          '[', '{': Inc(Depth);
          ']', '}':
          begin
            Dec(Depth);
            if Depth = 0 then
              Exit(k);
          end;
        end;
      Inc(k);
    end;
    Result := 0;
  end;

  { The '[' at AAt parses up to its own ']'. }
  function ParsesFrom(AAt: integer): boolean;
  var
    m: integer;
    Tried: TJSONData;
  begin
    m := MatchClose(AAt);
    if m = 0 then
      Exit(False);
    try
      Tried := GetJSON(Copy(AText, AAt, m - AAt + 1));
    except
      Exit(False);
    end;
    Tried.Free;
    Result := True;
  end;

  { The '[' at AAt and its own ']' are quoted in the prose, a quote or
    backtick right before and the same right after: "[{example}]" is
    notation, not an answer that broke. One cut off has no ']'. }
  function Quoted(AAt: integer): boolean;
  var
    m: integer;
  begin
    m := MatchClose(AAt);
    Result := (m > 0) and (AAt > 1) and (m < Length(AText)) and
      (AText[AAt - 1] in ['"', '''', '`']) and (AText[m + 1] = AText[AAt - 1]);
  end;

const
  { The first '['s tried, so prose full of them costs little. }
  MaxTries = 20;
var
  Opens, Matches, Order: array of integer;
  Data: TJSONData;
  i, o, n, k, First, Last, LastOpen, Reach: integer;
  Empty, Hidden, InQuotes: boolean;

  { The '[' Opens[AOpen] is inside an array that parses: an item of it,
    or deeper, and no answer of its own, as in [[{...}]]. }
  function InsideArray(AOpen: integer): boolean;
  var
    j: integer;
  begin
    for j := 0 to AOpen - 1 do
      if (Matches[j] > Matches[AOpen]) and ParsesFrom(Opens[j]) then
        Exit(True);
    Result := False;
  end;

  { AText[AFirst..ALast] without the blanks around it and, when it is
    in a code fence, the fence's lines. }
  procedure Fenced(var AFirst, ALast: integer);

    procedure TrimEnds;
    begin
      while (AFirst <= ALast) and (AText[AFirst] in [' ', #9, #10, #13]) do
        Inc(AFirst);
      while (ALast >= AFirst) and (AText[ALast] in [' ', #9, #10, #13]) do
        Dec(ALast);
    end;

  begin
    TrimEnds;
    if (ALast - AFirst >= 5) and (Copy(AText, AFirst, 3) = '```') and
      (Copy(AText, ALast - 2, 3) = '```') then
    begin
      while (AFirst <= ALast) and (AText[AFirst] <> #10) do
        Inc(AFirst);
      Dec(ALast, 3);
      TrimEnds;
    end;
  end;

begin
  Result := nil;
  Opens := nil;
  LastOpen := 0;
  for i := 1 to Length(AText) do
    if AText[i] = '[' then
    begin
      LastOpen := i;
      if Length(Opens) < MaxTries then
        Insert(i, Opens, Length(Opens));
    end;
  Matches := nil;
  SetLength(Matches, Length(Opens));
  Reach := 0;
  for o := 0 to High(Opens) do
  begin
    Matches[o] := MatchClose(Opens[o]);
    if Matches[o] > Reach then
      Reach := Matches[o];
  end;
  { A '[' past those tried and past every array they close: the answer
    may be there, so an example "[]" before it is not taken for it. }
  Hidden := (Length(Opens) > 0) and (LastOpen > Opens[High(Opens)]) and (LastOpen > Reach);
  { The '['s with a ']' of their own, the last ']' first: the budget
    goes on whole arrays, so a run of "[0]" examples after the answer
    does not use up the ']'s to try before its own is reached. }
  Order := nil;
  for o := 0 to High(Opens) do
    if Matches[o] > 0 then
    begin
      n := Length(Order);
      while (n > 0) and (Matches[Order[n - 1]] < Matches[o]) do
        Dec(n);
      Insert(o, Order, n);
    end;
  { An array with objects first, an empty one ("[]" in the prose after
    or before the answer) only when there is none and no '[' was left
    untried. One quoted in the prose (an example of the answer's shape
    in backticks after it) only when no other is an answer: an
    answer wrapped in backticks alone is still read. }
  for Empty := False to not Hidden do
    for InQuotes := False to True do
      for i := 0 to High(Order) do
      begin
        o := Order[i];
        if (Quoted(Opens[o]) <> InQuotes) or InsideArray(o) then
          Continue;
        try
          Data := GetJSON(Copy(AText, Opens[o], Matches[o] - Opens[o] + 1));
        except
          Continue;
        end;
        if (Data is TJSONArray) and ((Data.Count = 0) = Empty) and HasObject(Data) then
        begin
          { An array of objects before it that is broken (an item that
            is no JSON, a comma too many) was the answer: what comes
            later, a "[]" in the prose or an array inside one of its
            items, is not taken in its place. An empty one is no answer
            beside a broken one after it either: an example "[]" before
            an answer cut off. One quoted in the prose is no answer. }
          for k := 0 to High(Opens) do
            if ((k < o) or (Empty and (k <> o))) and OpensObjects(Opens[k]) and
              not ParsesFrom(Opens[k]) and not Quoted(Opens[k]) then
            begin
              Data.Free;
              Exit(nil);
            end;
          Exit(TJSONArray(Data));
        end;
        Data.Free;
      end;
  { An answer that is an array and nothing else, a code fence around it
    at most, is the answer whatever its items are, for the answers read
    item by item: "[null]" is no finding, not a broken answer. }
  if AAnyObject then
  begin
    First := 1;
    Last := Length(AText);
    Fenced(First, Last);
    if (First <= Last) and (AText[First] = '[') and (MatchClose(First) = Last) then
    begin
      try
        Data := GetJSON(Copy(AText, First, Last - First + 1));
      except
        Exit;
      end;
      if Data is TJSONArray then
        Exit(TJSONArray(Data));
      Data.Free;
    end;
  end;
end;

function MessageSubject(const AMessage: string): string;
var
  i: integer;
begin
  Result := AMessage;
  i := Pos(#10, Result);
  if i > 0 then
    Result := Copy(Result, 1, i - 1);
  Result := TrimRight(Result);
end;

function ComposeInput(const AChanges: TGittanChanges): string;
var
  Names: string;
begin
  Result := ComposeInput(AChanges, Names) + Names;
end;

function ShownName(const AName: string): string;
var
  i: integer;
begin
  { A name that begins with a quote is quoted too, or "a\nb" as named
    would read as a, a line break and b. }
  if (AName <> '') and (AName[1] = '"') then
    Exit('"' + StringToJSONString(AName) + '"');
  for i := 1 to Length(AName) do
    if AName[i] < ' ' then
      Exit('"' + StringToJSONString(AName) + '"');
  Result := AName;
end;

function ComposeInput(const AChanges: TGittanChanges; out ANames: string): string;
var
  Text: TStringBuilder;
  Names: TStringArray;
  i: integer;
begin
  Names := ChangeNames(AChanges);
  for i := 0 to High(Names) do
    Names[i] := ShownName(Names[i]);
  Text := TStringBuilder.Create;
  try
    Text.Append('The changes, each under the name to give it:').Append(LineEnding);
    for i := 0 to High(AChanges) do
    begin
      Text.Append('=== ').Append(Names[i]).Append(LineEnding);
      if AChanges[i].Text = '' then
        Text.Append('(no text to show: see the summary)').Append(LineEnding)
      else
        Text.Append(AChanges[i].Text);
    end;
    Result := Text.ToString;
    Text.Clear;
    Text.Append(LineEnding).Append('The names:').Append(LineEnding);
    for i := 0 to High(AChanges) do
      Text.Append(Names[i]).Append(LineEnding);
    ANames := Text.ToString;
  finally
    Text.Free;
  end;
end;

{ Whether AChanges has the path APath, as spelled; in ASpelled the one
  path it is in another case, '' for none or for two, when ACase lets
  another case do. }
function HasPath(const AChanges: TGittanChanges; const APath: string;
  out ASpelled: string; ACase: boolean = True): boolean;
var
  i: integer;
  Two: boolean;
begin
  ASpelled := '';
  Two := False;
  for i := 0 to High(AChanges) do
    if AChanges[i].Path = APath then
    begin
      ASpelled := APath;
      Exit(True);
    end
    else if ACase and SameText(AChanges[i].Path, APath) then
    begin
      if (ASpelled <> '') and (ASpelled <> AChanges[i].Path) then
        Two := True;
      ASpelled := AChanges[i].Path;
    end;
  if Two then
    ASpelled := '';
  Result := ASpelled <> '';
end;

{ Whether AChanges has block ABlock of the file APath. }
function HasBlock(const AChanges: TGittanChanges; const APath: string;
  ABlock: integer): boolean;
var
  i: integer;
begin
  for i := 0 to High(AChanges) do
    if (AChanges[i].Path = APath) and (AChanges[i].Block = ABlock) then
      Exit(True);
  Result := False;
end;

{ The file a name is of, in the list's spelling, and the block it names
  (0 for the file: every change of it); False for a name of nothing.
  A path in another case does only with ACase. }
function ResolveName(const AChanges: TGittanChanges; AName: string; out APath: string;
  out ABlock: integer; ACase: boolean): boolean;
var
  i, Hash: integer;
  Path: string;
begin
  ABlock := 0;
  { The name as it is, then without a diff's prefix; each as a path
    first, since a path may hold a #, then as a path and a number. }
  for i := 0 to 1 do
  begin
    if i = 1 then
      if (Copy(AName, 1, 2) = 'a/') or (Copy(AName, 1, 2) = 'b/') then
        Delete(AName, 1, 2)
      else
        Break;
    if HasPath(AChanges, AName, APath, ACase) then
      Exit(True);
    Hash := LastDelimiter('#', AName);
    if Hash > 1 then
    begin
      Path := Copy(AName, 1, Hash - 1);
      ABlock := StrToIntDef(Copy(AName, Hash + 1, MaxInt), 0);
      { Only a block there is: a/notes#2 is block 2 of notes when
        a/notes is a file taken whole. }
      if (ABlock > 0) and HasPath(AChanges, Path, APath, ACase) and
        HasBlock(AChanges, APath, ABlock) then
        Exit(True);
      ABlock := 0;
    end;
  end;
  Result := False;
end;

{ A name tidied: blanks off its ends, a backslash as a slash, "./" off. }
function TidyName(const AName: string): string;
begin
  Result := StringReplace(Trim(AName), '\', '/', [rfReplaceAll]);
  if Copy(Result, 1, 2) = './' then
    Delete(Result, 1, 2);
end;

function ParseComposePlan(const AText: string; const AChanges: TGittanChanges;
  AMax: integer; out APlan: TGittanComposePlan): boolean;
var
  Data, Names: TJSONData;
  Item: TJSONObject;
  Taken: array of boolean;
  Commit: TGittanComposedCommit;
  Given: TStringArray;
  Index: TStringList;
  i, j, k, t, Block, Named, Count: integer;
  Path, Name: string;
  Found: boolean;

  { AChanges[AIndex] into the commit, at its end: sorted once it has
    all (SortChanges), not placed one at a time. }
  procedure Take(AIndex: integer);
  begin
    Taken[AIndex] := True;
    if Count = Length(Commit.Changes) then
      SetLength(Commit.Changes, 2 * Count + 16);
    Commit.Changes[Count] := AChanges[AIndex];
    Inc(Count);
  end;

  procedure Close;
  begin
    SetLength(Commit.Changes, Count);
    SortChanges(Commit.Changes);
  end;

  { The change of the one name given that is AName in another case
    (NOTES#1~ for notes#1~), -1 for none or two. }
  function GivenCase(const AName: string): integer;
  var
    n: integer;
  begin
    Result := -1;
    for n := 0 to High(Given) do
      if SameText(Given[n], AName) then
        if Result >= 0 then
          Exit(-1)
        else
          Result := n;
  end;

  { A name shown as a JSON string (ShownName) and given back with its
    quotes: where the name it stands for is in Index. One that is no
    JSON string (a path in quotes with a "\u" that starts no code) is
    not such a name, and is tried as it was given. }
  function ShownAt(const AName: string; out AAt: integer): boolean;
  var
    Inner: string;
    k: integer;
  begin
    Result := False;
    AAt := -1;
    if (Length(AName) < 2) or (AName[1] <> '"') or (AName[Length(AName)] <> '"') then
      Exit;
    { JSONStringToString drops an escape it does not know ("\q") without a
      word, and so would make another name of it: such a one is no JSON
      string. }
    Inner := Copy(AName, 2, Length(AName) - 2);
    k := 1;
    while k <= Length(Inner) do
    begin
      if Inner[k] = '\' then
      begin
        if (k = Length(Inner)) or not (Inner[k + 1] in ['\', '"', '/', 'b', 'f', 'n', 'r', 't', 'u']) then
          Exit;
        Inc(k);
      end;
      Inc(k);
    end;
    try
      Result := Index.Find(JSONStringToString(Inner), AAt);
    except
      on Exception do
        Result := False;
    end;
  end;

begin
  APlan := nil;
  Data := FindJSONArray(AText, False, ['changes', 'files']);
  if Data = nil then
    Exit(False);
  Index := TStringList.Create;
  try
    Result := True;
    Taken := nil;
    SetLength(Taken, Length(AChanges));
    { The names the agent was given, each of one change, and where each
      is in the list. }
    Given := ChangeNames(AChanges);
    Index.UseLocale := False;
    Index.CaseSensitive := True;
    Index.Sorted := True;
    for k := 0 to High(Given) do
      if Index.Find(Given[k], t) then
        Index.Objects[t] := TObject(PtrInt(k))
      else
        Index.AddObject(Given[k], TObject(PtrInt(k)));
    for i := 0 to Data.Count - 1 do
    begin
      if Length(APlan) >= AMax then
        Break;
      if not (Data.Items[i] is TJSONObject) then
        Continue;
      Item := TJSONObject(Data.Items[i]);
      Names := Item.Find('changes');
      if not (Names is TJSONArray) then
        Names := Item.Find('files');
      if not (Names is TJSONArray) then
        Continue;
      Commit := Default(TGittanComposedCommit);
      Count := 0;
      for j := 0 to Names.Count - 1 do
      begin
        if not (Names.Items[j] is TJSONString) then
          Continue;
        Name := Names.Items[j].AsString;
        if ShownAt(Name, t) then
          Name := Index[t];
        { A name as it was given is that change and no other, whatever
          else it could be read as (a block notes#1 beside a file of
          that name). It is tried as it was given before it is tidied,
          then with no more than a "./" off it: "draft " and "draft" may
          be two files, and "./draft " names the second. }
        Named := -1;
        Found := False;
        for k := 0 to 2 do
        begin
          if k = 1 then
          begin
            if Copy(Name, 1, 2) <> './' then
              Continue;
            Delete(Name, 1, 2);
          end
          else if k = 2 then
          begin
            if TidyName(Name) = Name then
              Break;
            Name := TidyName(Name);
          end;
          if Index.Find(Name, t) then
            Named := PtrInt(Index.Objects[t]);
          Found := (Named >= 0) or ResolveName(AChanges, Name, Path, Block, False);
          { A given name with a diff's prefix put to it (a/notes#1~),
            which ResolveName cannot read as a path and a number; before
            a path in another case, so a/notes#1 is not a file NOTES#1. }
          if not Found and ((Copy(Name, 1, 2) = 'a/') or (Copy(Name, 1, 2) = 'b/')) and
            Index.Find(Copy(Name, 3, MaxInt), t) then
          begin
            Named := PtrInt(Index.Objects[t]);
            Found := True;
          end;
          if not Found then
            Found := ResolveName(AChanges, Name, Path, Block, True);
          { A given name in another case, when it is one name alone;
            ResolveName tries a path so, but cannot read notes#1~. }
          if not Found then
          begin
            Named := GivenCase(Name);
            if (Named < 0) and ((Copy(Name, 1, 2) = 'a/') or (Copy(Name, 1, 2) = 'b/')) then
              Named := GivenCase(Copy(Name, 3, MaxInt));
            Found := Named >= 0;
          end;
          if Found then
            Break;
        end;
        if not Found then
          Continue;
        if Named >= 0 then
        begin
          if not Taken[Named] then
            Take(Named);
          Continue;
        end;
        for k := 0 to High(AChanges) do
          if not Taken[k] and (AChanges[k].Path = Path) and
            ((Block = 0) or (AChanges[k].Block = Block)) then
            Take(k);
      end;
      Close;
      if Commit.Changes = nil then
        Continue;
      Commit.Message := Trim(Item.Get('message', ''));
      Insert(Commit, APlan, Length(APlan));
    end;
    { An empty list is an answer, of no commits; a list where not one
      commit names a change given is not (["cannot split"], or a number
      in prose), and is not read as one commit of everything. }
    if (Data.Count > 0) and (APlan = nil) then
      Exit(False);
    { What the agent left out, or what came after the most it may plan,
      is one more commit for the user to describe. }
    Commit := Default(TGittanComposedCommit);
    Count := 0;
    for k := 0 to High(AChanges) do
      if not Taken[k] then
        Take(k);
    Close;
    if Commit.Changes <> nil then
      Insert(Commit, APlan, Length(APlan));
  finally
    Index.Free;
    Data.Free;
  end;
end;

end.
