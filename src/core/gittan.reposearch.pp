unit gittan.reposearch;

{** A search for a text in every file of the repository, for the Search
  view of the panel under the editor: `git grep` over the work tree, the
  untracked files too and the ignored and the binary ones left out, as
  the files the tree lists.

  SearchArgs gives git's arguments for what is asked (a text as it is or
  an extended regular expression, the case ignored unless asked for,
  whole words only when asked), ParseSearch reads what git printed into
  hits (the file, the row, the row's text cut to fit a list and where on
  it the match is: for a regular expression, and for a text whose case
  is ignored, git colors its matches, and the colors say how long the
  first is, so no second reader of the expression has to agree with
  git's or be kept from running on and on, nor the length of the text
  be taken for its match's when folding the case changes it, `straße`
  found as `STRAẞE`), and TGittanSearchJob does both on a thread. A text
  that is on most rows would print the whole repository: the job ends
  git once it has written MaxSearchBytes: it says there was more (More)
  when a row was cut off there, and else that it stopped (Halted), since
  whether git had more to write is not known; More too when there are
  more hits than asked for. What git says of the files it could not read
  while it found hits in the others is kept apart (Warning). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, gittan.git, gittan.job, gittan.pty;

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
      it is not known (a regular expression's match git did not mark). }
    Start, Len: integer;
  end;

  TGittanSearchHits = array of TGittanSearchHit;

  {** Searches the repository at ARoot on a thread and raises OnDone in
    the main thread with Hits, More when there were more than AMax or
    git was ended in a row past what it was let write, Halted when it
    was ended there between two rows (more may have followed or not),
    Error git's reason when it failed (a regular expression it cannot
    read) and Warning what it said while it found hits (files it could
    not read, SearchWarning). Options is what it was asked for. Stop
    ends git. }
  TGittanSearchJob = class(TGittanJob)
  private
    FRoot: string;
    FOptions: TGittanSearchOptions;
    FMax: integer;
    FHits: TGittanSearchHits;
    FMore, FHalted, FTooMuch: boolean;
    FWarning: string;
    FBytes: SizeInt;
    function Cancelled: boolean;
    function GivenUp: boolean;
    procedure Wrote(const AText: string);
  protected
    procedure Execute; override;
  public
    constructor Create(const ARoot: string; const AOptions: TGittanSearchOptions;
      AMax: integer);
    property Options: TGittanSearchOptions read FOptions;
    property Hits: TGittanSearchHits read FHits;
    property More: boolean read FMore;
    property Halted: boolean read FHalted;
    property Error: string read FError;
    property Warning: string read FWarning;
  end;

{** The arguments of the `git grep` that searches for AOptions, run in
  the root. For a regular expression, and for a text whose case is
  ignored, the matches are colored and nothing else is, whatever the
  user's color.grep says. }
function SearchArgs(const AOptions: TGittanSearchOptions): TStringArray;

{** The hits in AOutput, what the git of SearchArgs printed (`-z -n
  --column`: the path, the row, the column and the text, NUL separated,
  one row per line; for a regular expression or a text whose case is
  ignored with the matches between a color's escape sequence and the
  reset), at most AMax of them; AMore
  when there were more. A last row that was cut off (git ended while
  writing) is left out. ACancel, when given, is asked once a row and
  ends the reading when it says yes (the hits so far kept). }
function ParseSearch(const AOutput: string; const AOptions: TGittanSearchOptions;
  AMax: integer; out AMore: boolean; ACancel: TGittanCancelEvent = nil): TGittanSearchHits;

{** Whether AOutput, what git printed before it was ended, ends inside
  a row: a hit there was left out (ParseSearch), so there are more. }
function SearchRowCut(const AOutput: string): boolean;

{** What git wrote on its error stream while it found hits and ended
  well (a file it could not read, "failed to stat 'a.txt': Permission
  denied"), as lines without "error: " or "warning: " before them, each
  once, at most MaxWarnings of them; '' for nothing. }
function SearchWarning(const AError: string): string;

{** How many files AHits are in (the hits of a file come together). }
function SearchFileCount(const AHits: TGittanSearchHits): integer;

{** "No results", "1 result in 1 file", "42 results in 7 files"; when
  AMore "More than 500 results; those shown are in 7 files", since the
  files of the hits left out are not known; when AHalted (and not
  AMore) "42 results in 7 files before the search stopped", since
  whether there were more is not known. }
function SearchSummary(AHits, AFiles: integer; AMore: boolean;
  AHalted: boolean = False): string;

implementation

uses
  Math, StrUtils;

{ Whether git colors the matches for AOptions, to be measured
  (UnmarkLine): a regular expression's, and a text's whose case is
  ignored, as its match may have other bytes than it has (`ß` and
  `ẞ`). }
function Colored(const AOptions: TGittanSearchOptions): boolean;
begin
  Result := AOptions.Regex or not AOptions.MatchCase;
end;

resourcestring
  rsSearchNone = 'No results';
  rsSearchCut = 'The results were cut off before the first whole one';
  rsSearchOne = '1 result in 1 file';
  rsSearchOneFile = '%d results in 1 file';
  rsSearchMany = '%d results in %d files';
  rsSearchMoreOneFile = 'More than %d results; those shown are in 1 file';
  rsSearchMoreMany = 'More than %d results; those shown are in %d files';
  rsSearchHalted = '%s before the search stopped';

const
  { The lines of git's error stream a warning keeps. }
  MaxWarnings = 10;
  { What git colors a regular expression's matches with, and the slots
    of color.grep it gives no color at all. }
  MatchColor = 'bold red';
  PlainSlots: array[0..6] of string = ('filename', 'linenumber', 'column', 'separator',
    'selected', 'context', 'function');
  MatchSlots: array[0..2] of string = ('match', 'matchSelected', 'matchContext');
  { The end of a color, as git writes it. }
  ColorReset = #27'[m';
  { MatchColor as git writes it. }
  MatchMark = #27'[1;31m';
  { What is kept of a long row before its match. }
  LeadBytes = 40;
  Dots = '...';

function SearchArgs(const AOptions: TGittanSearchOptions): TStringArray;
var
  n, i: integer;

  procedure Add(const AArg: string);
  begin
    Result[n] := AArg;
    Inc(n);
  end;

begin
  Result := nil;
  SetLength(Result, 15 + 2 * (Length(PlainSlots) + Length(MatchSlots)));
  n := 0;
  if Colored(AOptions) then
  begin
    for i := 0 to High(PlainSlots) do
    begin
      Add('-c');
      Add('color.grep.' + PlainSlots[i] + '=normal');
    end;
    for i := 0 to High(MatchSlots) do
    begin
      Add('-c');
      Add('color.grep.' + MatchSlots[i] + '=' + MatchColor);
    end;
  end;
  Add('grep');
  Add('-z');
  Add('-n');
  Add('--column');
  Add('-I');
  Add('--untracked');
  { With submodule.recurse set git refuses --untracked. }
  Add('--no-recurse-submodules');
  { color.ui or color.grep set to always would color the matches of a
    text whose case is to match; a regular expression's, and a text's
    whose case is ignored, are colored to be measured (UnmarkLine). }
  if Colored(AOptions) then
    Add('--color=always')
  else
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

{ The first byte of a UTF-8 character at or after APos, looking no
  further than AMax, which it is when none starts before (a run of
  bytes that start no character, which is no UTF-8). }
function CharStart(const S: string; APos, AMax: integer): integer;
begin
  Result := APos;
  while (Result < AMax) and (Result <= Length(S)) and (Ord(S[Result]) and $C0 = $80) do
    Inc(Result);
end;

{ ALine, a row as git printed it with its matches colored, becomes the
  row as the file has it, and the result is how many bytes its first
  match has, the one at ACol; 0, with the row left as it came, when
  git's MatchMark does not start there (an empty match, even on a row
  whose own bytes have another color there). Nothing comes before the
  first match but the file's own bytes, so the mark at ACol is git's,
  and it is taken out further on, each with the reset after it. A row
  with that very sequence in it loses it from
  the list's text; the file is opened by its row and column all the
  same. FitLine keeps no more than MaxSearchLine bytes from ACol on and
  ends them where a character starts, so once such a byte is there past
  those the rest is left as it came: it only has to be there, for the
  dots. }
function UnmarkLine(var ALine: string; ACol: integer): integer;
var
  Mark, Plain: string;
  P, E, n, Limit, Scan: integer;
  First: boolean;

  { Appends ALine's bytes from AFrom on, ACount of them. }
  procedure Put(AFrom, ACount: integer);
  begin
    if ACount <= 0 then
      Exit;
    Move(ALine[AFrom], Plain[n + 1], ACount);
    Inc(n, ACount);
  end;

begin
  Result := 0;
  Mark := MatchMark;
  if (ACol < 1) or (Copy(ALine, ACol, Length(Mark)) <> Mark) then
    Exit;
  { The marks only take bytes away. }
  SetLength(Plain, Length(ALine));
  n := 0;
  Limit := ACol + MaxSearchLine;
  Scan := Limit;
  Put(1, ACol - 1);
  P := ACol;
  First := True;
  while P > 0 do
  begin
    Inc(P, Length(Mark));
    if n >= Limit then
    begin
      while (Scan <= n) and (Ord(Plain[Scan]) and $C0 = $80) do
        Inc(Scan);
      if Scan <= n then
      begin
        Put(P, Length(ALine) - P + 1);
        Break;
      end;
    end;
    E := PosEx(ColorReset, ALine, P);
    if E = 0 then
    begin
      Put(P, Length(ALine) - P + 1);
      Break;
    end;
    if First then
      Result := E - P;
    First := False;
    Put(P, E - P);
    E := E + Length(ColorReset);
    P := PosEx(Mark, ALine, E);
    if P = 0 then
      Put(E, Length(ALine) - E + 1)
    else
      Put(E, P - E);
  end;
  SetLength(Plain, n);
  ALine := Plain;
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
  { A long row starts a little before its match, and never after it
    (a run of bytes that do not start a character). }
  if (Start > 0) and (Start - First > MaxSearchLine div 2) then
    First := CharStart(S, Start - LeadBytes, Start);
  Stop := Length(S) + 1;
  if Stop - First > MaxSearchLine then
    { A character has no more than three bytes after its first. }
    Stop := CharStart(S, First + MaxSearchLine, First + MaxSearchLine + 3);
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
    { Git matches bytes (a "." one byte of a longer character): a mark
      that starts or ends inside a character would be painted as two
      broken ones, so there is none. }
    if (S[Start] in [#$80..#$BF]) or ((Start + AHit.Len <= Length(S)) and
      (S[Start + AHit.Len] in [#$80..#$BF])) then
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
  AMax: integer; out AMore: boolean; ACancel: TGittanCancelEvent): TGittanSearchHits;
var
  P, Z1, Z2, Z3, Stop, n, Row, Col, Len: integer;
  Line: string;
begin
  Result := nil;
  AMore := False;
  n := 0;
  P := 1;
  while P <= Length(AOutput) do
  begin
    if Assigned(ACancel) and ACancel() then
      Break;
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
      Len := 0;
      if Colored(AOptions) then
        Len := UnmarkLine(Line, Col);
      { A text matches with its own bytes when its case is to match;
        with nothing colored at its column (none to read) it is the
        best guess there is. }
      if (Len = 0) and not AOptions.Regex then
        Len := Length(AOptions.Text);
      Result[n].Path := Copy(AOutput, P, Z1 - P);
      Result[n].Row := Row;
      Result[n].Col := Col;
      FitLine(Line, Col, Len, Result[n]);
      Inc(n);
    end;
    P := Stop + 1;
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

function SearchSummary(AHits, AFiles: integer; AMore, AHalted: boolean): string;
begin
  if AHalted and not AMore then
    Exit(Format(rsSearchHalted, [SearchSummary(AHits, AFiles, False)]));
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

function SearchRowCut(const AOutput: string): boolean;
begin
  Result := (AOutput <> '') and (AOutput[Length(AOutput)] <> #10);
end;

function SearchWarning(const AError: string): string;
var
  Lines: TStringArray;
  Seen: TStringList;
  Line: string;
  i: integer;
begin
  Result := '';
  Lines := AError.Split([#10]);
  Seen := TStringList.Create;
  try
    Seen.Sorted := True;
    Seen.CaseSensitive := True;
    for i := 0 to High(Lines) do
    begin
      Line := Trim(Lines[i]);
      if Pos('error: ', Line) = 1 then
        Delete(Line, 1, Length('error: '))
      else if Pos('warning: ', Line) = 1 then
        Delete(Line, 1, Length('warning: '));
      if (Line = '') or (Seen.IndexOf(Line) >= 0) then
        Continue;
      if Seen.Count = MaxWarnings then
      begin
        Result := Result + #10'...';
        Break;
      end;
      Seen.Add(Line);
      if Result <> '' then
        Result := Result + #10;
      Result := Result + Line;
    end;
  finally
    Seen.Free;
  end;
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

{ The job was given up: what git wrote is read no further. Past
  MaxSearchBytes it still is (Cancelled). }
function TGittanSearchJob.GivenUp: boolean;
begin
  Result := Terminated;
end;

{ Both streams come here; the error's few bytes count too. }
procedure TGittanSearchJob.Wrote(const AText: string);
begin
  Inc(FBytes, Length(AText));
  if FBytes > MaxSearchBytes then
    FTooMuch := True;
end;

{ A UTF-8 locale rather than git's usual C, so that -i folds the case of
  more than ASCII (åtgärd finds Åtgärd); the messages stay English, with
  LANGUAGE emptied, which gettext would otherwise follow under any locale
  but C. None where there is no such locale, or on Windows. }
function SearchEnv: TStringArray;
var
  Lang: string;
begin
  Lang := FallbackLang;
  if Lang = '' then
    Result := nil
  else
    Result := TStringArray.Create('LC_ALL=' + Lang, 'LANGUAGE=');
end;

procedure TGittanSearchJob.Execute;
var
  Output, Err: string;
  Cut: boolean;
begin
  { git grep ends with 1 and says nothing when no row matched. With
    hits it ends with 0, also when it could not read some files, which
    it says on its error stream. }
  if RunGitEnv(FRoot, SearchArgs(FOptions), SearchEnv, Output, Err, '', @Wrote, @Cancelled) or
    FTooMuch then
  begin
    FHits := ParseSearch(Output, FOptions, FMax, Cut, @GivenUp);
    { Ended past MaxSearchBytes: a row cut off is a hit left out; ended
      between two rows, git may have had more to write or none. }
    FMore := Cut or (FTooMuch and SearchRowCut(Output));
    FHalted := FTooMuch and not FMore;
    FWarning := SearchWarning(Err);
  end
  else if not Terminated then
    FError := GitReason(Err);
  Done;
end;

end.
