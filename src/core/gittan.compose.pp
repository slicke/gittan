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
  Classes, SysUtils, gittan.keep;

const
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
  of it with the same pairs (where they are aside). }
function SameChange(const A, B: TGittanChange): boolean;

{** How a change is named: its path, with "#" and the block's number
  when it is a block and AChanges holds another change of the file. }
function ChangeName(const AChanges: TGittanChanges; AIndex: integer): string;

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
  it has no message, else into one more without. }
procedure SyncPlan(var APlan: TGittanComposePlan; const ANow: TGittanChanges);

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

{** The first line of a message. }
function MessageSubject(const AMessage: string): string;

{** What the agent is shown of AChanges: each under a "=== name" line
  (ChangeName) with its text, then the names alone, a line each. }
function ComposeInput(const AChanges: TGittanChanges): string;

{** The plan in AText, the agent's answer: a JSON array of objects with
  changes (or files), the names ComposeInput gave, and message; it may
  come inside a code fence or after a sentence. A name is taken with
  "./" off it, and "a/" or "b/" when it names nothing with it, in
  another case when that is one file alone; a file's path alone is
  every change of it not yet taken. Each change goes in the first
  commit that names it, a commit left with nothing is dropped, at most
  AMax commits are read, and the changes none took go in one more
  without a message, so the plan holds every change. False when AText
  holds no such array. }
function ParseComposePlan(const AText: string; const AChanges: TGittanChanges;
  AMax: integer; out APlan: TGittanComposePlan): boolean;

implementation

uses
  fpjson, jsonparser;

resourcestring
  rsComposeCut = '(the rest of the file''s changes are not shown)';

{ The lines of the block at AFirst..ALast with the unchanged lines
  around it, up to ComposeContext and no further than the next block,
  under its "@@ line N @@" line. }
procedure AddBlockText(ALines: TStrings; AFirst, ALast, ANewLine: integer;
  AText: TStrings);
var
  i, From, Till: integer;
begin
  From := AFirst;
  while (From > 0) and (AFirst - From < ComposeContext) and (ALines[From - 1][1] = ' ') do
    Dec(From);
  Till := ALast;
  while (Till < ALines.Count - 1) and (Till - ALast < ComposeContext) and
    (ALines[Till + 1][1] = ' ') do
    Inc(Till);
  AText.Add(Format('@@ line %d @@', [ANewLine]));
  for i := From to Till do
    AText.Add(ALines[i]);
end;

function JoinLines(AText: TStrings): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to AText.Count - 1 do
    Result := Result + AText[i] + #10;
end;

function FileChangesOf(const APath: string; ALines: TStrings; ASplit: boolean;
  AAdded, ADeleted: integer): TGittanChanges;
var
  Text, Whole: TStringList;
  Change: TGittanChange;
  i, First, NewLine, Seen, n: integer;
begin
  Result := nil;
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
      Inc(n);
      Text.Clear;
      AddBlockText(ALines, First, i - 1, NewLine, Text);
      if Whole.Count < ComposeWholeLines then
        Whole.AddStrings(Text);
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
    if Whole.Count > ComposeWholeLines then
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
end;

function ChangeName(const AChanges: TGittanChanges; AIndex: integer): string;
var
  i: integer;
begin
  Result := AChanges[AIndex].Path;
  if AChanges[AIndex].Block = 0 then
    Exit;
  for i := 0 to High(AChanges) do
    if (i <> AIndex) and (AChanges[i].Path = Result) then
      Exit(Result + '#' + IntToStr(AChanges[AIndex].Block));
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

procedure SyncPlan(var APlan: TGittanComposePlan; const ANow: TGittanChanges);
var
  Taken: array of boolean;
  Rest: TGittanChanges;
  i, j, k, Found: integer;
begin
  Taken := nil;
  SetLength(Taken, Length(ANow));
  for i := High(APlan) downto 0 do
    for j := High(APlan[i].Changes) downto 0 do
    begin
      { The nearest of those with its content, as a keep finds its pair:
        the same edit may be in a file twice. }
      Found := -1;
      for k := 0 to High(ANow) do
        if not Taken[k] and SameChange(APlan[i].Changes[j], ANow[k]) and
          ((Found < 0) or (Abs(ANow[k].Line - APlan[i].Changes[j].Line) <
          Abs(ANow[Found].Line - APlan[i].Changes[j].Line))) then
          Found := k;
      if Found < 0 then
        Delete(APlan[i].Changes, j, 1)
      else
      begin
        Taken[Found] := True;
        APlan[i].Changes[j] := ANow[Found];
      end;
    end;
  for i := High(APlan) downto 0 do
    if APlan[i].Changes = nil then
      Delete(APlan, i, 1);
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
  i, j: integer;
  Has: boolean;
begin
  Result := nil;
  if (AIndex < 0) or (AIndex > High(APlan)) then
    Exit;
  for i := 0 to High(APlan[AIndex].Changes) do
  begin
    Has := False;
    for j := 0 to High(Result) do
      if Result[j] = APlan[AIndex].Changes[i].Path then
        Has := True;
    if not Has then
      Insert(APlan[AIndex].Changes[i].Path, Result, Length(Result));
  end;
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
  Text: TStringBuilder;
  i: integer;
begin
  Text := TStringBuilder.Create;
  try
    Text.Append('The changes, each under the name to give it:').Append(LineEnding);
    for i := 0 to High(AChanges) do
    begin
      Text.Append('=== ').Append(ChangeName(AChanges, i)).Append(LineEnding);
      if AChanges[i].Text = '' then
        Text.Append('(no text to show: see the summary)').Append(LineEnding)
      else
        Text.Append(AChanges[i].Text);
    end;
    Text.Append(LineEnding).Append('The names:').Append(LineEnding);
    for i := 0 to High(AChanges) do
      Text.Append(ChangeName(AChanges, i)).Append(LineEnding);
    Result := Text.ToString;
  finally
    Text.Free;
  end;
end;

{ Whether AChanges has the path APath, as spelled; in ASpelled the one
  path it is in another case, '' for none or for two. }
function HasPath(const AChanges: TGittanChanges; const APath: string;
  out ASpelled: string): boolean;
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
    else if SameText(AChanges[i].Path, APath) then
    begin
      if (ASpelled <> '') and (ASpelled <> AChanges[i].Path) then
        Two := True;
      ASpelled := AChanges[i].Path;
    end;
  if Two then
    ASpelled := '';
  Result := ASpelled <> '';
end;

{ The file a name is of, in the list's spelling, and the block it names
  (0 for the file: every change of it); False for a name of nothing. }
function ResolveName(const AChanges: TGittanChanges; AName: string; out APath: string;
  out ABlock: integer): boolean;
var
  i, Hash: integer;
  Path: string;
begin
  ABlock := 0;
  AName := StringReplace(Trim(AName), '\', '/', [rfReplaceAll]);
  if Copy(AName, 1, 2) = './' then
    Delete(AName, 1, 2);
  { The name as it is, then without a diff's prefix; each as a path
    first, since a path may hold a #, then as a path and a number. }
  for i := 0 to 1 do
  begin
    if i = 1 then
      if (Copy(AName, 1, 2) = 'a/') or (Copy(AName, 1, 2) = 'b/') then
        Delete(AName, 1, 2)
      else
        Break;
    if HasPath(AChanges, AName, APath) then
      Exit(True);
    Hash := LastDelimiter('#', AName);
    if Hash > 1 then
    begin
      Path := Copy(AName, 1, Hash - 1);
      ABlock := StrToIntDef(Copy(AName, Hash + 1, MaxInt), 0);
      if (ABlock > 0) and HasPath(AChanges, Path, APath) then
        Exit(True);
      ABlock := 0;
    end;
  end;
  Result := False;
end;

function ParseComposePlan(const AText: string; const AChanges: TGittanChanges;
  AMax: integer; out APlan: TGittanComposePlan): boolean;
var
  Data, Names: TJSONData;
  Item: TJSONObject;
  Taken: array of boolean;
  Commit: TGittanComposedCommit;
  First, Last, i, j, k, Block: integer;
  Path: string;
begin
  APlan := nil;
  First := Pos('[', AText);
  Last := LastDelimiter(']', AText);
  if (First = 0) or (Last < First) then
    Exit(False);
  try
    Data := GetJSON(Copy(AText, First, Last - First + 1));
  except
    Exit(False);
  end;
  try
    Result := Data is TJSONArray;
    if not Result then
      Exit;
    Taken := nil;
    SetLength(Taken, Length(AChanges));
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
      for j := 0 to Names.Count - 1 do
      begin
        if not (Names.Items[j] is TJSONString) or
          not ResolveName(AChanges, Names.Items[j].AsString, Path, Block) then
          Continue;
        for k := 0 to High(AChanges) do
          if not Taken[k] and (AChanges[k].Path = Path) and
            ((Block = 0) or (AChanges[k].Block = Block)) then
          begin
            Taken[k] := True;
            PlaceChange(Commit.Changes, AChanges[k]);
          end;
      end;
      if Commit.Changes = nil then
        Continue;
      Commit.Message := Trim(Item.Get('message', ''));
      Insert(Commit, APlan, Length(APlan));
    end;
    { What the agent left out, or what came after the most it may plan,
      is one more commit for the user to describe. }
    Commit := Default(TGittanComposedCommit);
    for k := 0 to High(AChanges) do
      if not Taken[k] then
        PlaceChange(Commit.Changes, AChanges[k]);
    if Commit.Changes <> nil then
      Insert(Commit, APlan, Length(APlan));
  finally
    Data.Free;
  end;
end;

end.
