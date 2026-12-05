unit gittan.reposearch;

{** A search for a text in every file of the repository, for the Search
  view of the panel under the editor: `git grep` over the work tree, the
  untracked files too and the ignored and the binary ones left out, as
  the files the tree lists.

  SearchArgs gives git's arguments for what is asked (a text as it is or
  an extended regular expression, the case ignored unless asked for,
  whole words only when asked), ParseSearch reads what git printed into
  hits (the file, the row, the row's text cut to fit a list and where on
  it the match is), and TGittanSearchJob does both on a thread. A text
  that is on most rows would print the whole repository: the job ends
  git once it has written MaxSearchBytes and says there was more (More),
  as it does when there are more hits than asked for. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, gittan.git, gittan.job;

const
  {** What git may write before the job ends it. }
  MaxSearchBytes = 8 * 1024 * 1024;
  {** The bytes of a row a hit keeps. }
  MaxSearchLine = 300;

type
  TGittanSearchOptions = record
    Text: string;
    MatchCase, WholeWord, Regex: boolean;
  end;

  TGittanSearchHit = record
    {** The file, relative to the root, with "/". }
    Path: string;
    {** The row in the file and the byte column of its first match, both
      from 1. }
    Row, Col: integer;
    {** The row's text for a list: without the blanks before it, a tab as
      a space, and cut around the match when it is long (three dots
      where something was cut). }
    Line: string;
    {** The match in Line: its first byte from 1 and its bytes, 0 when
      it is not known (a regular expression this unit cannot read). }
    Start, Len: integer;
  end;

  TGittanSearchHits = array of TGittanSearchHit;

  {** Searches the repository at ARoot on a thread and raises OnDone in
    the main thread with Hits, More when there were more than AMax or
    than git was let write, and Error git's reason when it failed (a
    regular expression it cannot read). Options is what it was asked
    for. Stop ends git. }
  TGittanSearchJob = class(TGittanJob)
  private
    FRoot: string;
    FOptions: TGittanSearchOptions;
    FMax: integer;
    FHits: TGittanSearchHits;
    FMore, FTooMuch: boolean;
    FBytes: SizeInt;
    function Cancelled: boolean;
    procedure Wrote(const AText: string);
  protected
    procedure Execute; override;
  public
    constructor Create(const ARoot: string; const AOptions: TGittanSearchOptions;
      AMax: integer);
    property Options: TGittanSearchOptions read FOptions;
    property Hits: TGittanSearchHits read FHits;
    property More: boolean read FMore;
    property Error: string read FError;
  end;

{** The arguments of the `git grep` that searches for AOptions, run in
  the root. }
function SearchArgs(const AOptions: TGittanSearchOptions): TStringArray;

{** The hits in AOutput, what the git of SearchArgs printed (`-z -n
  --column`: the path, the row, the column and the text, NUL separated,
  one row per line), at most AMax of them; AMore when there were more. A
  last row that was cut off (git ended while writing) is left out. }
function ParseSearch(const AOutput: string; const AOptions: TGittanSearchOptions;
  AMax: integer; out AMore: boolean): TGittanSearchHits;

{** How many files AHits are in (the hits of a file come together). }
function SearchFileCount(const AHits: TGittanSearchHits): integer;

{** "No results", "1 result in 1 file", "42 results in 7 files", with
  "More than" before it when AMore. }
function SearchSummary(AHits, AFiles: integer; AMore: boolean): string;

implementation

uses
  RegExpr;

resourcestring
  rsSearchNone = 'No results';
  rsSearchCut = 'The results were cut off before the first whole one';
  rsSearchOne = '1 result in 1 file';
  rsSearchOneFile = '%d results in 1 file';
  rsSearchMany = '%d results in %d files';
  rsSearchMoreOneFile = 'More than %d results in 1 file';
  rsSearchMoreMany = 'More than %d results in %d files';

const
  { A regular expression is tried on a row no longer than this, to find
    how long its match is. }
  MaxRegexLine = 2000;
  { What is kept of a long row before its match. }
  LeadBytes = 40;
  Dots = '...';

function SearchArgs(const AOptions: TGittanSearchOptions): TStringArray;
var
  n: integer;

  procedure Add(const AArg: string);
  begin
    Result[n] := AArg;
    Inc(n);
  end;

begin
  Result := nil;
  SetLength(Result, 14);
  n := 0;
  Add('grep');
  Add('-z');
  Add('-n');
  Add('--column');
  Add('-I');
  Add('--untracked');
  { color.ui or color.grep set to always would color the matches. }
  Add('--no-color');
  if AOptions.Regex then
    Add('-E')
  else
    Add('-F');
  if not AOptions.MatchCase then
    Add('-i');
  if AOptions.WholeWord then
    Add('-w');
  Add('-e');
  Add(AOptions.Text);
  Add('--');
  Add('.');
  SetLength(Result, n);
end;

{ The first byte of a UTF-8 character at or after APos. }
function CharStart(const S: string; APos: integer): integer;
begin
  Result := APos;
  while (Result <= Length(S)) and (Ord(S[Result]) and $C0 = $80) do
    Inc(Result);
end;

{ How many bytes the expression matches at ACol of ALine, 0 when it does
  not or cannot be read: git's expressions are POSIX's, read here by
  RegExpr, which takes most of them the same way. }
function RegexLen(ARegex: TRegExpr; const ALine: string; ACol: integer): integer;
begin
  Result := 0;
  if (ARegex = nil) or (Length(ALine) > MaxRegexLine) then
    Exit;
  try
    ARegex.InputString := ALine;
    if ARegex.ExecPos(ACol) and (ARegex.MatchPos[0] = ACol) then
      Result := ARegex.MatchLen[0];
  except
    on ERegExpr do
      Result := 0;
  end;
end;

{ AText, a file's row with its match at ACol for ALen bytes, as a hit
  shows it. }
procedure FitLine(const AText: string; ACol, ALen: integer; var AHit: TGittanSearchHit);
var
  S: string;
  First, Start, Stop, i: integer;
begin
  S := AText;
  if (S <> '') and (S[Length(S)] = #13) then
    SetLength(S, Length(S) - 1);
  for i := 1 to Length(S) do
    if S[i] < ' ' then
      S[i] := ' ';
  First := 1;
  while (First <= Length(S)) and (S[First] = ' ') do
    Inc(First);
  Start := ACol;
  if (Start < 1) or (Start > Length(S)) then
  begin
    Start := 0;
    ALen := 0;
  end;
  if (Start > 0) and (Start < First) then
    First := Start;
  { A long row starts a little before its match. }
  if (Start > 0) and (Start - First > MaxSearchLine div 2) then
    First := CharStart(S, Start - LeadBytes);
  Stop := Length(S) + 1;
  if Stop - First > MaxSearchLine then
    Stop := CharStart(S, First + MaxSearchLine);
  AHit.Line := Copy(S, First, Stop - First);
  if Stop <= Length(S) then
    AHit.Line := AHit.Line + Dots;
  AHit.Start := 0;
  AHit.Len := 0;
  if Start > 0 then
  begin
    AHit.Start := Start - First + 1;
    AHit.Len := ALen;
    if Start + ALen > Stop then
      AHit.Len := Stop - Start;
    if AHit.Len < 0 then
      AHit.Len := 0;
  end;
  if (First > 1) and (Trim(Copy(S, 1, First - 1)) <> '') then
  begin
    AHit.Line := Dots + AHit.Line;
    if AHit.Start > 0 then
      Inc(AHit.Start, Length(Dots));
  end;
end;

function ParseSearch(const AOutput: string; const AOptions: TGittanSearchOptions;
  AMax: integer; out AMore: boolean): TGittanSearchHits;
var
  Regex: TRegExpr;
  P, Z1, Z2, Z3, Stop, n, Row, Col, Len: integer;
  Line: string;
begin
  Result := nil;
  AMore := False;
  n := 0;
  Regex := nil;
  if AOptions.Regex then
  begin
    Regex := TRegExpr.Create;
    try
      Regex.ModifierI := not AOptions.MatchCase;
      Regex.Expression := AOptions.Text;
      Regex.Compile;
    except
      on ERegExpr do
        FreeAndNil(Regex);
    end;
  end;
  try
    P := 1;
    while P <= Length(AOutput) do
    begin
      Z1 := Pos(#0, AOutput, P);
      if Z1 = 0 then
        Break;
      Z2 := Pos(#0, AOutput, Z1 + 1);
      if Z2 = 0 then
        Break;
      Z3 := Pos(#0, AOutput, Z2 + 1);
      if Z3 = 0 then
        Break;
      Stop := Pos(#10, AOutput, Z3 + 1);
      { Without its end the row was cut off. }
      if Stop = 0 then
        Break;
      Row := StrToIntDef(Copy(AOutput, Z1 + 1, Z2 - Z1 - 1), 0);
      Col := StrToIntDef(Copy(AOutput, Z2 + 1, Z3 - Z2 - 1), 0);
      if Row > 0 then
      begin
        if n >= AMax then
        begin
          AMore := True;
          Break;
        end;
        if n = Length(Result) then
          SetLength(Result, n * 2 + 64);
        Line := Copy(AOutput, Z3 + 1, Stop - Z3 - 1);
        if AOptions.Regex then
          Len := RegexLen(Regex, Line, Col)
        else
          Len := Length(AOptions.Text);
        Result[n].Path := Copy(AOutput, P, Z1 - P);
        Result[n].Row := Row;
        Result[n].Col := Col;
        FitLine(Line, Col, Len, Result[n]);
        Inc(n);
      end;
      P := Stop + 1;
    end;
  finally
    Regex.Free;
  end;
  SetLength(Result, n);
end;

function SearchFileCount(const AHits: TGittanSearchHits): integer;
var
  i: integer;
begin
  Result := 0;
  for i := 0 to High(AHits) do
    if (i = 0) or (AHits[i].Path <> AHits[i - 1].Path) then
      Inc(Result);
end;

function SearchSummary(AHits, AFiles: integer; AMore: boolean): string;
begin
  { Cut off before one whole result (a row longer than the limit): not
    "No results", as there is at least that one. }
  if (AHits = 0) and AMore then
    Result := rsSearchCut
  else if AHits = 0 then
    Result := rsSearchNone
  else if AMore then
  begin
    if AFiles = 1 then
      Result := Format(rsSearchMoreOneFile, [AHits])
    else
      Result := Format(rsSearchMoreMany, [AHits, AFiles]);
  end
  else if AHits = 1 then
    Result := rsSearchOne
  else if AFiles = 1 then
    Result := Format(rsSearchOneFile, [AHits])
  else
    Result := Format(rsSearchMany, [AHits, AFiles]);
end;

{ git's message as one line: the first that says something, without the
  "fatal: " and the option's name git puts before it. }
function GitReason(const AError: string): string;
var
  Lines: TStringArray;
  i: integer;
begin
  Result := '';
  Lines := AError.Split([#10]);
  for i := 0 to High(Lines) do
  begin
    Result := Trim(Lines[i]);
    if Result <> '' then
      Break;
  end;
  if Pos('fatal: ', Result) = 1 then
    Delete(Result, 1, Length('fatal: '));
  { "-e option, 'a(b': parentheses not balanced": the text is ours. }
  if Pos('-e option, ', Result) = 1 then
    Delete(Result, 1, Length('-e option, '));
end;

{ TGittanSearchJob }

constructor TGittanSearchJob.Create(const ARoot: string;
  const AOptions: TGittanSearchOptions; AMax: integer);
begin
  inherited Create(True);
  FRoot := ARoot;
  FOptions := AOptions;
  FMax := AMax;
end;

function TGittanSearchJob.Cancelled: boolean;
begin
  Result := Terminated or FTooMuch;
end;

{ Both streams come here; the error's few bytes count too. }
procedure TGittanSearchJob.Wrote(const AText: string);
begin
  Inc(FBytes, Length(AText));
  if FBytes > MaxSearchBytes then
    FTooMuch := True;
end;

procedure TGittanSearchJob.Execute;
var
  Output, Err: string;
  Cut: boolean;
begin
  { git grep ends with 1 and says nothing when no row matched. }
  if RunGitEnv(FRoot, SearchArgs(FOptions), [], Output, Err, '', @Wrote, @Cancelled) or
    FTooMuch then
  begin
    FHits := ParseSearch(Output, FOptions, FMax, Cut);
    FMore := Cut or FTooMuch;
  end
  else if not Terminated then
    FError := GitReason(Err);
  Done;
end;

end.
