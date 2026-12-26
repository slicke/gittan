unit gittan.reviews;

{** The review comments of a pull request: its threads, the notes of its
  conversation that are on no line, the base of the job that reads them
  in a thread (a forge's, see gittan.forge; GitHub's reads them in
  gittan.github), and the mapping of a line of the pull request's head
  to the same line in the work tree. Nothing here needs the LCL. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, gittan.job;

type
  {** One comment of a thread. Created is in UTC, 0 when GitHub gave no
    time. }
  TGittanReviewComment = record
    Author, Body, Url: string;
    Created: TDateTime;
  end;
  TGittanReviewComments = array of TGittanReviewComment;

  {** One review thread: the comments on a line (or the lines StartLine..
    Line) of a file. Line is in the pull request's head, or with LeftSide
    in its base (a removed line); 0 when the thread is outdated (the line
    changed since) or is on the whole file (OnFile). OriginalLine is the
    line in the commit the comment was made on. A thread an AI agent
    wrote (gittan.ai) has the agent's name in Agent and how much the
    finding weighs in Severity (bug, risk, question); its Line is the
    shown diff's own, in the old side with LeftSide, and it has one
    comment, with no address. A card an extension put there
    (gittan.ext.api) has the extension's id in Extension and its name
    in Agent. }
  TGittanReviewThread = record
    Path: string;
    Line, StartLine, OriginalLine: integer;
    LeftSide, Resolved, Outdated, OnFile: boolean;
    Comments: TGittanReviewComments;
    Agent, Severity, Extension: string;
  end;
  TGittanReviewThreads = array of TGittanReviewThread;

  {** What a note of the pull request's conversation is: a comment of
    its own, or a submitted review with that outcome. }
  TGittanPullNoteKind = (pnComment, pnCommented, pnApproved, pnChangesRequested,
    pnDismissed);

  {** A note that is on no line: a comment in the pull request's
    conversation, or the text a review was submitted with (what a
    reviewer writes when requesting changes or approving). Created is in
    UTC, 0 when GitHub gave no time. }
  TGittanPullNote = record
    Kind: TGittanPullNoteKind;
    Author, Body, Url: string;
    Created: TDateTime;
  end;
  TGittanPullNotes = array of TGittanPullNote;

{** The line ALine of a file, counted in the old side of ADiff (what
  `git diff -U0` prints for the file), on the new side: shifted by the
  lines added and removed above it, or, for a line ADiff changes, the
  line in the same place of the change (its first line when the change
  only removes). An empty diff leaves the line alone. }
function MapLine(const ADiff: string; ALine: integer): integer;

{** How long ago AThen was at ANow, both in UTC, for the header of a
  comment: just now, 5 minutes ago, 3 hours ago, yesterday, 4 days ago,
  then the date. }
function ReviewAge(AThen, ANow: TDateTime): string;

{** How long ago AThen was at ANow, both in UTC, as ReviewAge says it
  up to a month and then in months and years (3 months ago, 1 year ago)
  rather than as the date, for a list of pull requests that may be
  years old. }
function RelativeAge(AThen, ANow: TDateTime): string;

{** The threads that are neither resolved nor outdated. }
function OpenThreads(const AThreads: TGittanReviewThreads): integer;

{** The name a card shows for the author ALogin: an app's login without
  the "[bot]" GitHub ends it with, AIsBot set for one. }
function AuthorName(const ALogin: string; out AIsBot: boolean): string;

{** The letter on the tile of the author AName: its first letter or
  digit (a UTF-8 sequence kept whole), in upper case when it is ASCII;
  "?" when the name has none. }
function AuthorInitial(const AName: string): string;

{** Which of ACount colors the tile of the author AName has, from 0: the
  same for the same name, whatever its case. }
function AuthorColorIndex(const AName: string; ACount: integer): integer;

type
  {** What a part of a comment's body is: Markdown, or a <details> block
    (its summary). }
  TGittanCommentPartKind = (cpText, cpDetails);

  {** What a part is quoted as (SplitQuotes): not at all, a plain quote,
    or one of GitHub's alerts ("> [!NOTE]"). }
  TGittanQuoteKind = (qkNone, qkPlain, qkNote, qkTip, qkImportant, qkWarning, qkCaution);

  {** A part of a comment's body. Text is Markdown, or for a cpDetails
    its summary, on one line ("Details" when it has none). A cpDetails
    at Depth d holds the parts after it deeper than d, up to the next
    one at d or above. }
  TGittanCommentPart = record
    Kind: TGittanCommentPartKind;
    Depth: integer;
    Text: string;
    Quote: TGittanQuoteKind;
  end;
  TGittanCommentParts = array of TGittanCommentPart;

{** A comment's body as a card shows it, cut at its <details> blocks,
  the HTML a bot writes in it (CodeRabbit's, say) made Markdown or taken
  out: HTML comments go, an image of the web, as HTML or Markdown,
  becomes a link to it named by its alt text, for a card draws none, and
  any other <img>, or one in a link, its alt text; an <a href> becomes a
  Markdown link, and the block tags (p, div, table, lists, headings and
  the like) go with a line break or a blank line in their place; a
  heading is bold, as a card has no room for a big one, and a badge, an
  <img> in a <sub> or <sup>, text of the size around it. Code (fenced or
  between backticks) is left as it is, and inline tags and anything
  else that looks like a tag (Vec<T>) are left for the Markdown
  converter to pass or show. }
function CommentParts(const ABody: string): TGittanCommentParts;

{** AParts with each quote in a text ("> ...", not one in a list or in
  code) a part of its own, without its ">" and, for an alert, without
  the line that says which it is, so a card can draw its bar. A quote in
  a quote stays Markdown. }
function SplitQuotes(const AParts: TGittanCommentParts): TGittanCommentParts;

{** The link reference definitions ("[label]: url") in the text parts of
  AParts, quoted or not, outside code, one to a line: to be given with
  the Markdown of each part, as a link resolves against those of its own
  text alone. }
function LinkDefinitions(const AParts: TGittanCommentParts): string;

{** The Markdown of a comment's body with its <details> blocks folded:
  the parts of CommentParts at the top, a block as "▸ " and its summary
  on a line of its own. }
function CommentMarkdown(const ABody: string): string;

const
  {** The scheme of a link LinkFilePaths makes to a file of the
    repository: "gittan-file:src/main.pp#L42". }
  FileLinkScheme = 'gittan-file:';

type
  {** Whether APath, relative to the repository's root with / between
    its folders, is a file there. }
  TGittanPathTest = function(const APath: string): boolean of object;

{** AMarkdown with each path in its text that AExists says is a file of
  the repository made a link to it (FileLinkScheme), with the line when
  ":42", ":42-50" or "#L42" follows it: "src/main.pp:42" becomes
  "[src/main.pp:42](gittan-file:src/main.pp#L42)". A code span that
  holds only such a path becomes a link around it. A path needs a / or a
  . in it; one in a link already, a URL, a tag or code (fenced) is left
  as it is. }
function LinkFilePaths(const AMarkdown: string; AExists: TGittanPathTest): string;

{** AMarkdown with a space put into a run of text without one that is full
  of markup: LazInk measures the rest of a word for each piece of it, so
  a file of one such word took minutes. Code fences stay as they are, and
  so does whatever anyone writes. }
function TameMarkdown(const AMarkdown: string): string;

{** AMarkdown with its line breaks kept, as a forge draws a comment and a
  pull request's description, where Markdown would run the lines of a
  paragraph together: a line followed by another gets the two spaces that
  break it. Code stays as it is. }
function CommentBreaks(const AMarkdown: string): string;

{** The path and the line (0 for none) of a link LinkFilePaths made;
  false for any other address. }
function FileOfLink(const ALink: string; out APath: string; out ALine: integer): boolean;

type
  {** Reads the review threads of pull request Number of RepoPath
    ("owner/name") and the notes of its conversation, every page of
    them, in a thread. OnDone is called in the main thread when it is
    done, as long as the job has not been stopped; Error is the forge's
    or its tool's message when it failed. A forge (gittan.forge) fills in
    Ask, which sets Threads, Notes and HeadOid through the protected
    fields. }
  TGittanReviewJob = class(TGittanJob)
  private
    FRoot, FRepoPath: string;
    FNumber: integer;
  protected
    FThreads: TGittanReviewThreads;
    FNotes: TGittanPullNotes;
    FHeadOid: string;
    FCut: boolean;
    {** Reads the threads, the notes and the head commit; false with the
      reason in AError when they could not be read. May return early
      when Terminated. }
    function Ask(out AError: string): boolean; virtual; abstract;
    procedure Execute; override;
    property Root: string read FRoot;
  public
    constructor Create(const ARoot, ARepoPath: string; ANumber: integer);
    property Number: integer read FNumber;
    property RepoPath: string read FRepoPath;
    property Threads: TGittanReviewThreads read FThreads;
    {** The conversation, from the first page. }
    property Notes: TGittanPullNotes read FNotes;
    {** The commit at the head of the pull request. }
    property HeadOid: string read FHeadOid;
    {** Whether the forge had more threads or replies than were read:
      the job stops at a number of pages, and a page at a number of
      replies to a thread. }
    property Cut: boolean read FCut;
    property Error: string read FError;
  end;

implementation

uses
  Math, DateUtils;

{ "-12,3" or "+7" of a hunk header: the start and the count (1 when
  left out). }
function ReadRange(const S: string; out AStart, ACount: integer): boolean;
var
  p: integer;
begin
  p := Pos(',', S);
  if p = 0 then
  begin
    ACount := 1;
    Result := TryStrToInt(Copy(S, 2, MaxInt), AStart);
  end
  else
    Result := TryStrToInt(Copy(S, 2, p - 2), AStart) and
      TryStrToInt(Copy(S, p + 1, MaxInt), ACount);
end;

function MapLine(const ADiff: string; ALine: integer): integer;
var
  Lines, Parts: TStringList;
  i, OldStart, OldCount, NewStart, NewCount, OldNext, NewNext: integer;
begin
  Result := ALine;
  Lines := TStringList.Create;
  Parts := TStringList.Create;
  try
    Lines.Text := ADiff;
    Parts.Delimiter := ' ';
    Parts.StrictDelimiter := True;
    for i := 0 to Lines.Count - 1 do
    begin
      { Of a binary file, UTF-16 too, git tells that it differs alone. }
      if Copy(Lines[i], 1, Length('Binary files ')) = 'Binary files ' then
        Exit(0);
      if Copy(Lines[i], 1, 3) <> '@@ ' then
        Continue;
      Parts.DelimitedText := Lines[i];
      if (Parts.Count < 3) or not ReadRange(Parts[1], OldStart, OldCount) or
        not ReadRange(Parts[2], NewStart, NewCount) then
        Continue;
      { The hunks come in order, so one past the line is past every
        change that moves it. A count of 0 gives the line before the
        change as its start. }
      if OldCount = 0 then
        OldNext := OldStart + 1
      else
        OldNext := OldStart + OldCount;
      if NewCount = 0 then
        NewNext := NewStart + 1
      else
        NewNext := NewStart + NewCount;
      if (OldCount > 0) and (ALine < OldStart) then
        Break;
      if (OldCount = 0) and (ALine <= OldStart) then
        Break;
      if ALine < OldNext then
      begin
        { A line the change replaced: its place among the new lines. }
        if NewCount > 0 then
          Result := NewStart + Min(ALine - OldStart, NewCount - 1)
        else
          Result := Max(1, NewStart);
        Exit;
      end;
      Result := ALine - OldNext + NewNext;
    end;
  finally
    Parts.Free;
    Lines.Free;
  end;
end;

function ReviewAge(AThen, ANow: TDateTime): string;
var
  Minutes: int64;
begin
  if AThen <= 0 then
    Exit('');
  Minutes := MinutesBetween(ANow, AThen);
  if (ANow < AThen) or (Minutes < 1) then
    Result := 'just now'
  else if Minutes = 1 then
    Result := '1 minute ago'
  else if Minutes < 60 then
    Result := IntToStr(Minutes) + ' minutes ago'
  else if Minutes < 120 then
    Result := '1 hour ago'
  else if Minutes < 24 * 60 then
    Result := IntToStr(Minutes div 60) + ' hours ago'
  else if Minutes < 48 * 60 then
    Result := 'yesterday'
  else if Minutes < 30 * 24 * 60 then
    Result := IntToStr(Minutes div (24 * 60)) + ' days ago'
  else
    Result := FormatDateTime('yyyy-mm-dd', AThen);
end;

function RelativeAge(AThen, ANow: TDateTime): string;
var
  Days: int64;
begin
  if (AThen <= 0) or (ANow < AThen) or (MinutesBetween(ANow, AThen) < 30 * 24 * 60) then
    Exit(ReviewAge(AThen, ANow));
  Days := DaysBetween(ANow, AThen);
  if Days < 60 then
    Result := '1 month ago'
  else if Days < 365 then
    Result := IntToStr(Days div 30) + ' months ago'
  else if Days < 2 * 365 then
    Result := '1 year ago'
  else
    Result := IntToStr(Days div 365) + ' years ago';
end;

function OpenThreads(const AThreads: TGittanReviewThreads): integer;
var
  i: integer;
begin
  Result := 0;
  for i := 0 to High(AThreads) do
    if not AThreads[i].Resolved and not AThreads[i].Outdated then
      Inc(Result);
end;

function AuthorName(const ALogin: string; out AIsBot: boolean): string;
const
  BotEnd = '[bot]';
begin
  Result := ALogin;
  AIsBot := (Length(ALogin) > Length(BotEnd)) and
    (CompareText(Copy(ALogin, Length(ALogin) - Length(BotEnd) + 1, MaxInt), BotEnd) = 0);
  if AIsBot then
    SetLength(Result, Length(ALogin) - Length(BotEnd));
end;

function AuthorInitial(const AName: string): string;
var
  i, n: integer;
begin
  i := 1;
  while (i <= Length(AName)) and (Ord(AName[i]) < $80) and
    not (AName[i] in ['A'..'Z', 'a'..'z', '0'..'9']) do
    Inc(i);
  if i > Length(AName) then
    Exit('?');
  n := 1;
  while (i + n <= Length(AName)) and (Ord(AName[i + n]) and $C0 = $80) do
    Inc(n);
  Result := UpperCase(Copy(AName, i, n));
end;

function AuthorColorIndex(const AName: string; ACount: integer): integer;
var
  Hash: cardinal;
  S: string;
  i: integer;
begin
  if ACount <= 0 then
    Exit(0);
  { FNV-1a, which spreads names that differ in one letter. }
  S := LowerCase(AName);
  Hash := 2166136261;
  for i := 1 to Length(S) do
    Hash := cardinal((Hash xor Ord(S[i])) * QWord(16777619));
  Result := Hash mod cardinal(ACount);
end;

{ ---------------------------------------------------------------------------
  The body as a card shows it
  --------------------------------------------------------------------------- }

{ The value of attribute AName in the tag ATag ("<img alt="x" ...>"),
  quoted with " or ' or not at all; '' when it has none. }
function TagAttr(const ATag, AName: string): string;
var
  L: string;
  p, q: integer;
  Quote: char;
begin
  Result := '';
  L := LowerCase(ATag);
  p := Pos(' ' + AName + '=', L);
  if p = 0 then
    Exit;
  Inc(p, Length(AName) + 2);
  if (p <= Length(ATag)) and (ATag[p] in ['"', '''']) then
  begin
    Quote := ATag[p];
    Inc(p);
    q := p;
    while (q <= Length(ATag)) and (ATag[q] <> Quote) do
      Inc(q);
  end
  else
  begin
    q := p;
    while (q <= Length(ATag)) and not (ATag[q] in [' ', '>', '/']) do
      Inc(q);
  end;
  Result := Copy(ATag, p, q - p);
end;

{ How many columns the blanks ABlanks take, a tab to the next of four. }
function Columns(const ABlanks: string): integer;
var
  C: char;
begin
  Result := 0;
  for C in ABlanks do
    if C = #9 then
      Result := (Result div 4 + 1) * 4
    else
      Inc(Result);
end;

{ How many columns ALine is indented by, ARest being ALine without its
  leading blanks. }
function IndentOf(const ALine, ARest: string): integer;
begin
  Result := Columns(Copy(ALine, 1, Length(ALine) - Length(ARest)));
end;

{ Whether AText, without the blanks it starts with, starts an item of a
  list: a -, * or +, or a number and . or ), then a blank or nothing. }
function StartsItem(const AText: string): boolean;
var
  n: integer;
begin
  n := 0;
  if (AText <> '') and (AText[1] in ['-', '*', '+']) then
    n := 1
  else
  begin
    while (n < 9) and (n < Length(AText)) and (AText[n + 1] in ['0'..'9']) do
      Inc(n);
    if (n = 0) or (n = Length(AText)) or not (AText[n + 1] in ['.', ')']) then
      Exit(False);
    Inc(n);
  end;
  Result := (n = Length(AText)) or (AText[n + 1] in [' ', #9]);
end;

{ Whether the line AText, without the blanks it starts with, is a
  heading or a rule: a block of its own, which no line goes on as it
  would on a paragraph. }
function HeadingOrRule(const AText: string): boolean;
var
  n: integer;
  Marks: string;
begin
  n := 0;
  while (n < Length(AText)) and (AText[n + 1] = '#') do
    Inc(n);
  if (n >= 1) and (n <= 6) and ((n = Length(AText)) or (AText[n + 1] in [' ', #9])) then
    Exit(True);
  Marks := StringReplace(StringReplace(Trim(AText), ' ', '', [rfReplaceAll]), #9, '',
    [rfReplaceAll]);
  Result := (Length(Marks) >= 3) and (Marks[1] in ['-', '*', '_']) and
    (Marks = StringOfChar(Marks[1], Length(Marks)));
end;

{ The fence a line opens or closes, ``` or ~~~ and longer; '' for a
  line that is not one. }
function FenceOf(const ALine: string): string;
var
  T: string;
  n: integer;
begin
  Result := '';
  T := TrimLeft(ALine);
  if (IndentOf(ALine, T) > 3) or (Length(T) < 3) or not (T[1] in ['`', '~']) then
    Exit;
  n := 1;
  while (n < Length(T)) and (T[n + 1] = T[1]) do
    Inc(n);
  { With a ` after them they are the marks of a code span. }
  if (n >= 3) and ((T[1] = '~') or (Pos('`', T, n + 1) = 0)) then
    Result := Copy(T, 1, n);
end;

{ ALine without the ">" of the quotes it is in, at most AMax of them, and
  the blank after each; ADepth is how many went. }
{ ALine with each tab of what it starts with, blanks and ">", put as the
  blanks it takes at its column, a tab to the next of four: a ">" and the
  blank after it then take what they take of a tab, and the rest stays
  as far in as it was. }
function QuoteLead(const ALine: string): string;
var
  i, Column: integer;
begin
  Result := '';
  Column := 0;
  i := 1;
  while (i <= Length(ALine)) and (ALine[i] in [' ', #9, '>']) do
  begin
    if ALine[i] = #9 then
    begin
      Result := Result + StringOfChar(' ', 4 - Column mod 4);
      Inc(Column, 4 - Column mod 4);
    end
    else
    begin
      Result := Result + ALine[i];
      Inc(Column);
    end;
    Inc(i);
  end;
  Result := Result + Copy(ALine, i, MaxInt);
end;

function CutQuotes(const ALine: string; AMax: integer; out ADepth: integer): string;
var
  T: string;
begin
  Result := ALine;
  if Copy(TrimLeft(ALine), 1, 1) = '>' then
    Result := QuoteLead(ALine);
  ADepth := 0;
  while ADepth < AMax do
  begin
    T := TrimLeft(Result);
    if (T = '') or (T[1] <> '>') or (IndentOf(Result, T) > 3) then
      Break;
    Delete(T, 1, 1);
    if Copy(T, 1, 1) = ' ' then
      Delete(T, 1, 1);
    Result := T;
    Inc(ADepth);
  end;
end;

{ How far in the text of the item is that the line T begins, after
  AIndent columns; 0 for a line that begins none. ARest is that text
  without the blanks before it, and AAt the column it is at. }
function ItemText(const T: string; AIndent: integer; out ARest: string;
  out AAt: integer): integer;
var
  n, Blanks, Column, Width: integer;
begin
  ARest := '';
  AAt := 0;
  n := 0;
  if (T <> '') and (T[1] in ['-', '*', '+']) then
    n := 1
  else
  begin
    while (n < 9) and (n < Length(T)) and (T[n + 1] in ['0'..'9']) do
      Inc(n);
    if (n = 0) or (n = Length(T)) or not (T[n + 1] in ['.', ')']) then
      Exit(0);
    Inc(n);
  end;
  { In columns, a tab to the next of four from where it is: "- " and a
    tab set the text in as far as "-   " does. }
  Blanks := 0;
  Column := AIndent + n;
  while (n + Blanks < Length(T)) and (T[n + Blanks + 1] in [' ', #9]) do
  begin
    if T[n + Blanks + 1] = #9 then
      Column := Column + 4 - Column mod 4
    else
      Inc(Column);
    Inc(Blanks);
  end;
  Width := Column - AIndent - n;
  if (Width = 0) and (n < Length(T)) then
    Exit(0);
  ARest := Copy(T, n + Blanks + 1, MaxInt);
  AAt := Column;
  if (Width = 0) or (Width > 4) then
    Width := 1;
  Result := AIndent + n + Width;
end;

const
  { Tags that stand for a blank line, and for a line break. }
  ParaTags: array[0..13] of string = ('p', 'div', 'table', 'blockquote', 'ul', 'ol',
    'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'center', 'hr');
  LineTags: array[0..2] of string = ('tr', 'li', 'dt');
  { Tags that go without a trace. }
  GoneTags: array[0..8] of string = ('td', 'th', 'thead', 'tbody', 'tfoot', 'picture',
    'source', 'dd', 'dl');
  { With those, but for picture, the ones that begin a block of their own
    at the start of a line, in a paragraph too. }
  BlockTags: array[0..1] of string = ('details', 'summary');

{ Whether AName is one of AList. }
function IsIn(const AName: string; const AList: array of string): boolean;
var
  k: integer;
begin
  for k := 0 to High(AList) do
    if AList[k] = AName then
      Exit(True);
  Result := False;
end;

{ Whether AText, a line without what it is set in by, begins a block of
  HTML, which ends the paragraph before it. }
function BeginsBlock(const AText: string): boolean;
var
  k: integer;
  Word: string;
begin
  if Copy(AText, 1, 4) = '<!--' then
    Exit(True);
  if Copy(AText, 1, 1) <> '<' then
    Exit(False);
  k := 2;
  if Copy(AText, k, 1) = '/' then
    Inc(k);
  Word := '';
  while (k <= Length(AText)) and (AText[k] in ['a'..'z', 'A'..'Z', '0'..'9']) do
  begin
    Word := Word + LowerCase(AText[k]);
    Inc(k);
  end;
  Result := ((k > Length(AText)) or (AText[k] in [' ', #9, '>', '/'])) and
    (IsIn(Word, BlockTags) or IsIn(Word, ParaTags) or IsIn(Word, LineTags) or
    IsIn(Word, GoneTags) and (Word <> 'picture'));
end;

type
  { What FencedLine keeps from one line to the next: the fence open, ''
    for none; the quotes and the items of lists that are open, the inmost
    last, 0 for a quote and for an item how far in its text is from where
    it is; and how many quotes the line is in, before any item. Of a line
    that is no code by a fence, Rest is its text inside those, and Begins
    whether one of them begins on it. InPara is whether its text is of a
    paragraph, which the next line may go on, and Code whether it is code
    set in by four columns. }
  TFences = record
    Open: string;
    Depth: integer;
    Boxes: array of integer;
    Rest: string;
    Begins, InPara, Code: boolean;
  end;

{ AText, which starts at the column AAt of its line, with the tabs it
  starts with put as the blanks they take there. }
function BlanksOut(const AText: string; AAt: integer): string;
var
  i, Column: integer;
begin
  i := 1;
  Column := AAt;
  while (i <= Length(AText)) and (AText[i] in [' ', #9]) do
  begin
    if AText[i] = #9 then
      Column := Column + 4 - Column mod 4
    else
      Inc(Column);
    Inc(i);
  end;
  Result := StringOfChar(' ', Column - AAt) + Copy(AText, i, MaxInt);
end;

{ Takes a quote's ">" and the blank after it from AText (BlanksOut), which
  starts at the column AAt; False when it begins with none. }
function CutQuote(var AText: string; var AAt: integer): boolean;
var
  n: integer;
begin
  n := Length(AText) - Length(TrimLeft(AText));
  Result := (n < 4) and (Copy(AText, n + 1, 1) = '>');
  if not Result then
    Exit;
  Inc(AAt, n + 1);
  AText := BlanksOut(Copy(AText, n + 2, MaxInt), AAt);
  if Copy(AText, 1, 1) = ' ' then
  begin
    Delete(AText, 1, 1);
    Inc(AAt);
  end;
end;

{ The number AText begins with, 0 for none; ItemText takes at most nine
  digits. }
function NumberOf(const AText: string): integer;
var
  n: integer;
begin
  Result := 0;
  n := 1;
  while (n <= Length(AText)) and (n <= 9) and (AText[n] in ['0'..'9']) do
  begin
    Result := Result * 10 + Ord(AText[n]) - Ord('0');
    Inc(n);
  end;
end;

{ Whether ALine is code or a fence around it, also in a quote or in the
  item of a list, one in the other in any order, where the fence may
  follow the item's marker. Code in a quote ends with the quote, and code
  in an item with the first line that is not set in as the item's text
  is. A paragraph in them goes on over a line that is not, when that
  begins nothing else, and they with it. }
function FencedLine(const ALine: string; var AFences: TFences): boolean;
var
  Text, T, Rest, Close: string;
  At, n, Next, RestAt: integer;
  Fits, GoesOn: boolean;
  Before: array of integer;
begin
  AFences.Code := False;
  At := 0;
  Text := BlanksOut(ALine, 0);
  { Those of the line before that the line goes on. }
  n := 0;
  Fits := True;
  while Fits and (n < Length(AFences.Boxes)) do
  begin
    if AFences.Boxes[n] = 0 then
      Fits := CutQuote(Text, At)
    { A blank line ends no item. }
    else if Trim(Text) <> '' then
    begin
      Fits := Length(Text) - Length(TrimLeft(Text)) >= AFences.Boxes[n];
      if Fits then
      begin
        Delete(Text, 1, AFences.Boxes[n]);
        Inc(At, AFences.Boxes[n]);
      end;
    end;
    if Fits then
      Inc(n);
  end;
  if (AFences.Open <> '') and Fits then
  begin
    { A fence that closes has nothing after it. }
    Close := FenceOf(Text);
    if (Close <> '') and (Copy(Close, 1, Length(AFences.Open)) = AFences.Open) and
      (Trim(Text) = Close) then
      AFences.Open := '';
    Exit(True);
  end;
  AFences.Open := '';
  Before := Copy(AFences.Boxes);
  SetLength(AFences.Boxes, n);
  AFences.Begins := False;
  { And those it begins: an item may start right after the marker of
    another ("- - text"), and a quote after one ("- > text"). }
  repeat
    if CutQuote(Text, At) then
    begin
      AFences.Begins := True;
      AFences.Boxes := Concat(AFences.Boxes, [0]);
    end
    else
    begin
      T := TrimLeft(Text);
      n := Length(Text) - Length(T);
      if (T = '') or (n >= 4) or HeadingOrRule(T) then
        Break;
      Next := ItemText(T, At + n, Rest, RestAt);
      { In a paragraph only an item with text begins, and of the numbered
        ones the first: the others follow one that ended. }
      if (Next = 0) or AFences.InPara and Fits and not AFences.Begins and
        ((Rest = '') or (T[1] in ['0'..'9']) and
        (NumberOf(T) <> 1)) then
        Break;
      AFences.Begins := True;
      AFences.Boxes := Concat(AFences.Boxes, [Next - At]);
      Text := StringOfChar(' ', RestAt - Next) + Rest;
      At := Next;
    end;
  until False;
  T := TrimLeft(Text);
  n := Length(Text) - Length(T);
  AFences.Open := FenceOf(Text);
  { Whether the text goes on the paragraph before it. }
  GoesOn := AFences.InPara and not AFences.Begins and (T <> '') and (AFences.Open = '') and
    ((n >= 4) or not (HeadingOrRule(T) or BeginsBlock(T)));
  if GoesOn then
    AFences.Boxes := Before;
  AFences.Code := (n >= 4) and (T <> '') and not GoesOn;
  AFences.InPara := GoesOn or (T <> '') and (n < 4) and (AFences.Open = '') and
    not HeadingOrRule(T) and not BeginsBlock(T);
  AFences.Depth := 0;
  while (AFences.Depth < Length(AFences.Boxes)) and (AFences.Boxes[AFences.Depth] = 0) do
    Inc(AFences.Depth);
  AFences.Rest := Text;
  Result := AFences.Open <> '';
end;

{ The text of the line AText inside the quotes and items it begins with:
  ADepth is how many quotes, and AItem whether there is an item. }
function InmostText(const AText: string; out ADepth: integer; out AItem: boolean): string;
var
  T, Rest: string;
  Depth, Next, At: integer;
begin
  Result := AText;
  ADepth := 0;
  AItem := False;
  repeat
    Result := CutQuotes(Result, MaxInt, Depth);
    Inc(ADepth, Depth);
    T := TrimLeft(Result);
    if (T = '') or (IndentOf(Result, T) >= 4) or HeadingOrRule(T) then
      Exit;
    Next := ItemText(T, 0, Rest, At);
    if Next = 0 then
      Exit;
    AItem := True;
    Result := StringOfChar(' ', At - Next) + Rest;
  until False;
end;

{ Whether ADef is a link's address with a title after it or not, and
  nothing else: <a b> or a word, then "title", 'title' or (title). }
function IsDestination(const ADef: string): boolean;
var
  S, Title: string;
  n: integer;

  { Whether Title ends in AClose, and has none before it but one a
    backslash escapes: "The \"docs\"". }
  function Closed(AClose: char): boolean;
  var
    i: integer;
  begin
    if Title[Length(Title)] <> AClose then
      Exit(False);
    i := 2;
    while i < Length(Title) do
    begin
      if Title[i] = '\' then
        Inc(i)
      else if (Title[i] = AClose) or (AClose = ')') and (Title[i] = '(') then
        Exit(False);
      Inc(i);
    end;
    { A backslash before the last escapes it: then it closes nothing. }
    Result := i = Length(Title);
  end;

begin
  S := Trim(ADef);
  if S = '' then
    Exit(False);
  if S[1] = '<' then
  begin
    n := Pos('>', S);
    { <> is no address to LazInk, which would show the line. }
    if (n <= 2) or (Pos(#10, Copy(S, 1, n)) > 0) then
      Exit(False);
  end
  else
  begin
    n := 1;
    while (n < Length(S)) and not (S[n + 1] in [' ', #9]) do
      Inc(n);
  end;
  Title := Trim(Copy(S, n + 1, MaxInt));
  if Title = '' then
    Exit(True);
  { The title starts after a blank. }
  if not (S[n + 1] in [' ', #9]) or (Length(Title) < 2) then
    Exit(False);
  case Title[1] of
    '"': Result := Closed('"');
    '''': Result := Closed('''');
    '(': Result := Closed(')');
  else
    Result := False;
  end;
end;

function LinkDefinitions(const AParts: TGittanCommentParts): string;
var
  Part: TGittanCommentPart;
  Lines: TStringList;
  S, T, Next: string;
  Fences: TFences;
  i, Depth, LastDepth, NextDepth, Close: integer;
  { Whether the line before was a paragraph's, which a definition
    cannot interrupt (it is the paragraph's text then). }
  InParagraph: boolean;
begin
  Result := '';
  Lines := TStringList.Create;
  try
    for Part in AParts do
    begin
      if Part.Kind <> cpText then
        Continue;
      Lines.Text := Part.Text;
      Fences := Default(TFences);
      InParagraph := False;
      LastDepth := 0;
      i := -1;
      while i < Lines.Count - 1 do
      begin
        Inc(i);
        S := Lines[i];
        if FencedLine(S, Fences) then
        begin
          InParagraph := False;
          Continue;
        end;
        S := CutQuotes(S, MaxInt, Depth);
        T := TrimLeft(S);
        { A quote that begins or ends begins a block. }
        if Depth <> LastDepth then
          InParagraph := False;
        LastDepth := Depth;
        if T = '' then
        begin
          InParagraph := False;
          Continue;
        end;
        if not InParagraph and (IndentOf(S, T) > 3) then
          { Code. }
          Continue;
        Close := Pos(']:', T);
        { A label has more than blanks and no ] or [ of its own, and an address follows it,
          with a title or not and nothing more: anything else is the text
          it was, where it was. }
        if InParagraph or (Copy(T, 1, 1) <> '[') or (Copy(T, 1, 2) = '[^') or (Close <= 2) or
          (Trim(Copy(T, 2, Close - 2)) = '') or
          (Pos('[', Copy(T, 2, Close - 2)) > 0) or (Pos(']', Copy(T, 2, Close - 2)) > 0) then
        begin
          InParagraph := not HeadingOrRule(T);
          Continue;
        end;
        if Trim(Copy(T, Close + 2, MaxInt)) <> '' then
        begin
          if IsDestination(Copy(T, Close + 2, MaxInt)) then
            Result := Result + Trim(T) + LineEnding
          else
            InParagraph := True;
        end
        else if i < Lines.Count - 1 then
        begin
          { The address on the next line, put on the label's. }
          Next := Trim(CutQuotes(Lines[i + 1], MaxInt, NextDepth));
          if (Next <> '') and (Next[1] <> '[') and (FenceOf(Next) = '') and
            (NextDepth = Depth) and IsDestination(Next) then
          begin
            Result := Result + Trim(T) + ' ' + Next + LineEnding;
            Inc(i);
          end
          else
            InParagraph := True;
        end
        else
          InParagraph := True;
      end;
    end;
  finally
    Lines.Free;
  end;
end;

{ How many ` follow each other in AText from AAt. }
function RunAt(const AText: string; AAt: integer): integer;
begin
  Result := 0;
  while (AAt + Result <= Length(AText)) and (AText[AAt + Result] = '`') do
    Inc(Result);
end;

{ Where ATicks ` and no more follow each other in AText, from AFrom on;
  0 for nowhere. }
function TicksFrom(const AText: string; AFrom, ATicks: integer): integer;
begin
  Result := AFrom;
  while (Result <= Length(AText)) and
    ((AText[Result] <> '`') or (RunAt(AText, Result) <> ATicks)) do
    Inc(Result, Max(1, RunAt(AText, Result)));
  if Result > Length(AText) then
    Result := 0;
end;

{ Where the code span ends that the ATicks ` at AAt of AText begin: the
  place of as many ` and no more, 0 for none. }
function SpanEnd(const AText: string; AAt, ATicks: integer): integer;
begin
  Result := TicksFrom(AText, AAt + ATicks, ATicks);
end;

{ Whether a line after the one at AIndex of ALines, in the same paragraph,
  has the ATicks ` that end a code span; AFences is as FencedLine left it
  for that one. }
function EndsLater(ALines: TStrings; AIndex, ATicks: integer; const AFences: TFences): boolean;
var
  Ahead: TFences;
  k: integer;
  Rest: string;
begin
  Result := False;
  Ahead := AFences;
  for k := AIndex + 1 to ALines.Count - 1 do
  begin
    if FencedLine(ALines[k], Ahead) or Ahead.Begins then
      Exit;
    Rest := TrimLeft(Ahead.Rest);
    { Set in by four columns it is text of the paragraph, whatever it
      looks like. }
    if (Rest = '') or (IndentOf(Ahead.Rest, Rest) < 4) and
      (HeadingOrRule(Rest) or BeginsBlock(Rest)) then
      Exit;
    if TicksFrom(ALines[k], 1, ATicks) > 0 then
      Exit(True);
  end;
end;

{ A Markdown link to the image AUrl named AAlt; '' for an address that is
  not of the web. }
function ImageLink(const AAlt, AUrl: string): string;
var
  Url: string;
begin
  Url := LowerCase(AUrl);
  if (Copy(Url, 1, 8) <> 'https://') and (Copy(Url, 1, 7) <> 'http://') then
    Exit('');
  Url := AUrl;
  if LastDelimiter(' ()', Url) > 0 then
    Url := '<' + Url + '>';
  Result := '[' + StringReplace(StringReplace(AAlt, '[', '\[', [rfReplaceAll]), ']', '\]',
    [rfReplaceAll]) + '](' + Url + ')';
end;

type
  TPlaces = array of integer;

{ For each [ of AText, at its place less one, the place of its own ],
  past the pairs in between and what is escaped; 0 for one that nothing
  closes. AWithin says of each whether it is in the text of a link: in
  another pair, or after a [ that a later line may close, unless that is
  an image's. Found in one pass, since a line may have any number of
  them. }
function LabelEnds(const AText: string; out AWithin: TPlaces): TPlaces;
var
  Opened, Around: TPlaces;
  i, n, Out_: integer;
begin
  Around := nil;
  SetLength(Around, Length(AText));
  AWithin := nil;
  SetLength(AWithin, Length(AText));
  Result := nil;
  SetLength(Result, Length(AText));
  Opened := nil;
  SetLength(Opened, Length(AText));
  n := 0;
  i := 1;
  while i <= Length(AText) do
  begin
    case AText[i] of
      '\': Inc(i);
      '[':
        begin
          if n > 0 then
            Around[i - 1] := Opened[n - 1];
          Opened[n] := i;
          Inc(n);
        end;
      ']':
        if n > 0 then
        begin
          Dec(n);
          Result[Opened[n] - 1] := i;
        end;
    end;
    Inc(i);
  end;
  { What is around a [ stands before it, and is known then. }
  for i := 1 to Length(AText) do
  begin
    Out_ := Around[i - 1];
    if (Out_ > 0) and ((AWithin[Out_ - 1] <> 0) or (Result[Out_ - 1] <> 0) or
      (Out_ = 1) or (AText[Out_ - 1] <> '!')) then
      AWithin[i - 1] := 1;
  end;
end;

{ Whether the ! at AAt of AText begins a Markdown image of the web that
  is in no link, "![alt](https://...)", so that it is a link without the
  !. AEnds and AWithin are AText's (LabelEnds). ANamed says whether it has an alt text. }
function WebImageAt(const AText: string; AAt: integer; const AEnds, AWithin: TPlaces;
  out ANamed: boolean): boolean;
var
  Close: integer;
  Dest: string;
begin
  Result := False;
  ANamed := False;
  if (Copy(AText, AAt, 2) <> '![') or (AAt > 1) and (AText[AAt - 1] = '\') then
    Exit;
  Close := AEnds[AAt];
  if (Close = 0) or (Copy(AText, Close, 2) <> '](') then
    Exit;
  Dest := LowerCase(TrimLeft(Copy(AText, Close + 2, 16)));
  if Copy(Dest, 1, 1) = '<' then
    Delete(Dest, 1, 1);
  if (Copy(Dest, 1, 8) <> 'https://') and (Copy(Dest, 1, 7) <> 'http://') then
    Exit;
  if AWithin[AAt] <> 0 then
    Exit;
  ANamed := Trim(Copy(AText, AAt + 2, Close - AAt - 2)) <> '';
  Result := True;
end;

function CommentParts(const ABody: string): TGittanCommentParts;
const
  { What an image without an alt text is called. }
  NoAlt = 'Image';
var
  Lines: TStringList;
  Out, Summary, Href, Tag, Name, S, Inner: string;
  Fences: TFences;
  i, p, q, Depth, Ticks, Span: integer;
  InComment, InSummary, InText, Closing, InBadge, AfterPicture, Named: boolean;
  { The parts of the <details> blocks open, innermost last. }
  Open: array of integer;
  { LabelEnds of the line S, once it is asked for. }
  Ends, Within: TPlaces;

  { Whether an image of the web begins at p. }
  function WebImageIn(out ANamed: boolean): boolean;
  begin
    if Ends = nil then
      Ends := LabelEnds(S, Within);
    Result := WebImageAt(S, p, Ends, Within, ANamed);
  end;

  { Text that goes to the part being read, or to the summary being
    read. }
  procedure Emit(const AText: string);
  begin
    if InSummary then
      Summary := Summary + AText
    else
      Out := Out + AText;
  end;

  function EndsIn(const AText: string; AChar: char): boolean;
  begin
    Result := (AText <> '') and (AText[Length(AText)] = AChar);
  end;

  { Whether the text ends with what opens a link or bold text, where a
    blank would be underlined, or leave the asterisks as they are. }
  function JustOpened: boolean;
  var
    T: string;
    n: integer;
  begin
    if InSummary then
      T := Summary
    else
      T := Out;
    if EndsIn(T, '[') then
      Exit(Href <> '');
    n := Length(T);
    while (n > 0) and (T[n] = '*') do
      Dec(n);
    Result := (n < Length(T)) and ((n = 0) or (T[n] in [' ', #9, #10, #13, '(', '[']));
  end;

  { Whether the text ends inside the [ ] of a Markdown link, where an
    image can be no link of its own. }
  function InBrackets: boolean;
  var
    T: string;
    n: integer;
  begin
    Result := False;
    if InSummary then
      T := Summary
    else
      T := Out;
    for n := Length(T) downto 1 do
      if (T[n] in ['[', ']']) and ((n = 1) or (T[n - 1] <> '\')) then
        Exit(T[n] = '[')
      else if (T[n] = #10) and (n > 1) and (T[n - 1] = #10) then
        Exit;
  end;

  { Takes a <sub> or <sup> AText ends with away, the blanks of tags that went
    after it too. }
  function CutSub(var AText: string): boolean;
  var
    T: string;
  begin
    T := TrimRight(AText);
    Result := EndsIn(T, '>') and
      IsIn(LowerCase(Copy(T, Length(T) - Length('<sub>') + 1, MaxInt)), ['<sub>', '<sup>']);
    if Result then
      AText := Copy(T, 1, Length(T) - Length('<sub>'));
  end;

  { The text of a summary: on one line, without the blanks a bot sets it
    in with. }
  function SummaryText(const AText: string): string;
  const
    Blanks: array[0..1] of string = ('&nbsp;', #$C2#$A0);
  var
    k: integer;
    Cut: boolean;
  begin
    Result := StringReplace(AText, LineEnding, ' ', [rfReplaceAll]);
    repeat
      Result := Trim(Result);
      Cut := False;
      for k := Low(Blanks) to High(Blanks) do
        if Copy(Result, 1, Length(Blanks[k])) = Blanks[k] then
        begin
          Delete(Result, 1, Length(Blanks[k]));
          Cut := True;
        end;
    until not Cut;
  end;

  { AText with one blank line between paragraphs, none at the start or
    the end, since what was taken out leaves blank lines, and its
    headings bold. Code keeps its own. }
  function Tidy(const AText: string): string;
  var
    L: TStringList;
    T, Last, Quote, Lead, After, SetIn: string;
    Fences: TFences;
    k, n, Depth, HeadAt, AfterDepth, LastDepth: integer;
    Broke, Prose, LastProse: boolean;
  begin
    Result := '';
    L := TStringList.Create;
    try
      L.Text := AText;
      Fences := Default(TFences);
      HeadAt := 0;
      Last := '';
      Prose := False;
      for k := 0 to L.Count - 1 do
      begin
        LastProse := Prose;
        Prose := not FencedLine(L[k], Fences);
        if Prose then
        begin
          if Trim(L[k]) = '' then
          begin
            if (Result <> '') and (Last <> '') then
              Result := Result + LineEnding;
            Last := '';
            Continue;
          end;
          { A heading, one in a quote too, is bold text: a card has no room
            for a big one. }
          T := TrimLeft(L[k]);
          { What went before the first word leaves blanks; four columns,
            a tab, make code. Not those of an item: a quote set in after
            it as far would go into the item, not after the list. }
          if (Result = '') and (IndentOf(L[k], T) < 4) and not StartsItem(T) then
            L[k] := T;
          Quote := CutQuotes(L[k], MaxInt, Depth);
          { A line that is not in the quote of the heading before it is
            no more of the quote: as bold text it would be. The blank
            line between is of the quotes the line is still in. }
          Broke := (HeadAt > 0) and (Depth < HeadAt);
          if Broke then
          begin
            Lead := '';
            if Depth > 0 then
              Lead := QuoteLead(L[k]);
            Result := Result + TrimRight(Copy(Lead, 1, Length(Lead) - Length(Quote))) +
              LineEnding;
          end;
          HeadAt := 0;
          T := TrimLeft(Quote);
          n := 1;
          while (n <= Length(T)) and (T[n] = '#') and (n < 7) do
            Inc(n);
          if (n > 1) and (n <= Length(T)) and (T[n] = ' ') and
            (IndentOf(Quote, T) < 4) then
          begin
            T := Trim(Copy(T, n + 1, MaxInt));
            { Closing hashes, after a blank: C# keeps its own. }
            n := Length(T);
            while (n > 0) and (T[n] = '#') do
              Dec(n);
            if (n = 0) or (T[n] = ' ') then
              T := Copy(T, 1, n);
            { Where the quote was set in, as in a list, it stays. Quote is
              the end of the line with its tabs put as blanks, and so is
              what goes before it. }
            if Quote <> L[k] then
              L[k] := QuoteLead(L[k]);
            Lead := Copy(L[k], 1, Length(L[k]) - Length(Quote));
            { One outside the quote of the paragraph before it ends that
              quote, which bold text would go on as a line without ">"
              does: a blank line before it. }
            if not Broke and LastProse and (Last <> '') and (Pos(LineEnding, Last) = 0) then
            begin
              CutQuotes(Last, MaxInt, LastDepth);
              if LastDepth > Depth then
                Result := Result + TrimRight(Lead) + LineEnding;
            end;
            { Set in as it was, which keeps it in the item before it; one
              that begins the text is in none. }
            SetIn := '';
            if Result <> '' then
              SetIn := Copy(Quote, 1, Length(Quote) - Length(TrimLeft(Quote)));
            L[k] := Lead + SetIn + '**' + Trim(T) + '**';
            { Code set in after a heading starts its own block; after bold
              text it would go on its paragraph: a blank line between, in
              the quote. }
            if k < L.Count - 1 then
            begin
              After := CutQuotes(L[k + 1], MaxInt, AfterDepth);
              if (AfterDepth >= Depth) and (Trim(After) <> '') and
                (IndentOf(After, TrimLeft(After)) >= 4) then
                L[k] := L[k] + LineEnding + TrimRight(Lead);
            end;
            HeadAt := Depth;
          end;
        end;
        Last := L[k];
        Result := Result + L[k] + LineEnding;
      end;
      Result := TrimRight(Result);
    finally
      L.Free;
    end;
  end;

  { The text read so far as a part at the depth it is in. }
  procedure Flush;
  begin
    Out := Tidy(Out);
    if Out <> '' then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)].Kind := cpText;
      Result[High(Result)].Depth := Depth;
      Result[High(Result)].Text := Out;
    end;
    Out := '';
  end;

begin
  Result := nil;
  Open := nil;
  Out := '';
  Summary := '';
  Href := '';
  Fences := Default(TFences);
  Depth := 0;
  Span := 0;
  InComment := False;
  InText := False;
  InSummary := False;
  InBadge := False;
  AfterPicture := False;
  Lines := TStringList.Create;
  try
    Lines.Text := ABody;
    for i := 0 to Lines.Count - 1 do
    begin
      S := Lines[i];
      Ends := nil;
      { A line of code, or the fence around it, as it is. }
      if not InComment and FencedLine(S, Fences) then
      begin
        Emit(S + LineEnding);
        InText := False;
        Continue;
      end;
      { So is code set in by four columns, which goes on no paragraph. }
      if not InComment and not InSummary then
      begin
        Inner := TrimLeft(Fences.Rest);
        if Inner = '' then
          InText := False
        else if (Length(Fences.Rest) - Length(Inner) >= 4) and (Fences.Begins or not InText) then
        begin
          Emit(S + LineEnding);
          InText := False;
          Continue;
        end
        else
          InText := not HeadingOrRule(Inner);
      end;
      p := 1;
      { The code span of a line before: as it is, up to its end. }
      if Span > 0 then
      begin
        q := TicksFrom(S, 1, Span);
        if q = 0 then
          p := Length(S) + 1
        else
        begin
          p := q + Span;
          Span := 0;
        end;
        Emit(Copy(S, 1, p - 1));
      end;
      while p <= Length(S) do
      begin
        if InComment then
        begin
          q := Pos('-->', Copy(S, p, MaxInt));
          if q = 0 then
            p := Length(S) + 1
          else
          begin
            Inc(p, q + 2);
            InComment := False;
          end;
          Continue;
        end;
        if Copy(S, p, 4) = '<!--' then
        begin
          InComment := True;
          Inc(p, 4);
          Continue;
        end;
        { A code span, as it is: it ends at as many ` as it begins with.
          It may be on a later line of the paragraph. Several that nothing
          ends begin none; the text after one alone is left. }
        if S[p] = '`' then
        begin
          Ticks := RunAt(S, p);
          q := SpanEnd(S, p, Ticks);
          if q > 0 then
            Inc(q, Ticks)
          else if EndsLater(Lines, i, Ticks, Fences) then
          begin
            Span := Ticks;
            q := Length(S) + 1;
          end
          else if Ticks > 1 then
            q := p + Ticks
          else
            q := Length(S) + 1;
          Emit(Copy(S, p, q - p));
          p := q;
          Continue;
        end;
        if (S[p] = '!') and not InSummary and (Href = '') and WebImageIn(Named) then
        begin
          if Named then
            Emit('[')
          else
            Emit('[' + NoAlt);
          Inc(p, 2);
          AfterPicture := False;
          Continue;
        end;
        if S[p] <> '<' then
        begin
          if not (AfterPicture and (S[p] = ' ') and JustOpened) then
          begin
            Emit(S[p]);
            AfterPicture := False;
          end;
          Inc(p);
          Continue;
        end;
        { A tag: "<", maybe "/", a name, anything up to ">" on the line. }
        q := p + 1;
        Closing := (q <= Length(S)) and (S[q] = '/');
        if Closing then
          Inc(q);
        Name := '';
        while (q <= Length(S)) and (S[q] in ['a'..'z', 'A'..'Z', '0'..'9']) and
          ((Name <> '') or (S[q] in ['a'..'z', 'A'..'Z'])) do
        begin
          Name := Name + LowerCase(S[q]);
          Inc(q);
        end;
        while (q <= Length(S)) and (S[q] <> '>') and (S[q] <> '<') do
          Inc(q);
        if (Name = '') or (q > Length(S)) or (S[q] <> '>') or
          not ((S[p + 1 + Ord(Closing) + Length(Name)] in [' ', '>', '/', #9])) then
        begin
          Emit('<');
          Inc(p);
          Continue;
        end;
        Tag := Copy(S, p, q - p + 1);
        p := q + 1;
        if Name = 'details' then
        begin
          InSummary := False;
          if not Closing then
          begin
            Flush;
            SetLength(Result, Length(Result) + 1);
            Result[High(Result)].Kind := cpDetails;
            Result[High(Result)].Depth := Depth;
            Result[High(Result)].Text := '';
            SetLength(Open, Length(Open) + 1);
            Open[High(Open)] := High(Result);
            Inc(Depth);
          end
          else if Depth > 0 then
          begin
            Flush;
            SetLength(Open, Length(Open) - 1);
            Dec(Depth);
          end;
        end
        else if Name = 'summary' then
        begin
          if not Closing and (Length(Open) > 0) then
          begin
            InSummary := True;
            Summary := '';
          end
          else if Closing and InSummary then
          begin
            InSummary := False;
            Result[Open[High(Open)]].Text := SummaryText(Summary);
          end;
        end
        else if Name = 'img' then
        begin
          if InSummary then
            InBadge := CutSub(Summary) or InBadge
          else
            InBadge := CutSub(Out) or InBadge;
          AfterPicture := True;
          Inner := '';
          if not InSummary and not InBadge and (Href = '') and (TagAttr(Tag, 'alt') <> '') and
            not InBrackets then
            Inner := ImageLink(TagAttr(Tag, 'alt'), TagAttr(Tag, 'src'));
          if Inner = '' then
            Inner := TagAttr(Tag, 'alt');
          Emit(Inner);
        end
        else if ((Name = 'sub') or (Name = 'sup')) and Closing and InBadge then
          InBadge := False
        else if Name = 'a' then
        begin
          if not Closing then
          begin
            Href := TagAttr(Tag, 'href');
            if Href <> '' then
              Emit('[');
          end
          else if Href <> '' then
          begin
            Emit('](' + Href + ')');
            Href := '';
          end;
        end
        else if Name = 'br' then
          Emit('<br>')
        else if IsIn(Name, ParaTags) then
          Emit(LineEnding + LineEnding)
        else if IsIn(Name, LineTags) then
        begin
          Emit(LineEnding);
          if (Name = 'li') and not Closing then
            Emit('- ');
        end
        else if IsIn(Name, GoneTags) then
        begin
          if JustOpened then
            AfterPicture := True
          else
            Emit(' ');
        end
        else
          Emit(Tag);
      end;
      Emit(LineEnding);
    end;
  finally
    Lines.Free;
  end;
  { A <details> left open holds the rest. }
  Flush;
  for i := 0 to High(Result) do
    if (Result[i].Kind = cpDetails) and (Result[i].Text = '') then
      Result[i].Text := 'Details';
end;

{ Whether ALine is the row under the head of a table: only |, -, : and
  blanks, with a | and a -. }
function TableRule(const ALine: string): boolean;
var
  C: char;
  Bar, Dash: boolean;
begin
  Bar := False;
  Dash := False;
  for C in ALine do
    case C of
      '|': Bar := True;
      '-': Dash := True;
      ':', ' ', #9: ;
    else
      Exit(False);
    end;
  Result := Bar and Dash;
end;

function SplitQuotes(const AParts: TGittanCommentParts): TGittanCommentParts;
const
  Alerts: array[qkNote..qkCaution] of string = ('[!NOTE]', '[!TIP]', '[!IMPORTANT]',
    '[!WARNING]', '[!CAUTION]');
var
  Lines: TStringList;
  Text, S, T, Last, Inner: string;
  Fences: TFences;
  Part: TGittanCommentPart;
  Quote: TGittanQuoteKind;
  i, Indent, Item, Depth, LastDepth: integer;
  Code, Within, QuoteCode, AfterBlank, Begins: boolean;

  procedure Flush;
  var
    P: TGittanCommentPart;
  begin
    P := Part;
    P.Quote := Quote;
    P.Text := TrimRight(Text);
    if (Trim(P.Text) <> '') or (Quote > qkPlain) then
      Result := Concat(Result, [P]);
    Text := '';
    Quote := qkNone;
  end;

  { ItemText of the line T, after AIndent columns. }
  function ItemAt(AIndent: integer): integer;
  var
    Rest: string;
    At: integer;
  begin
    Result := ItemText(T, AIndent, Rest, At);
  end;

  { Whether the line T goes on the paragraph of the quote before it,
    though it has no ">": a line of text does, also one that begins with a
    number, and any set in by four columns (Indent), which can be no code
    there; a heading, a rule or an item that may start a list in a
    paragraph does not, nor a table: a line with a | first that the row
    under the head of a table follows. }
  function GoesOn: boolean;
  var
    Rest: string;
    At: integer;
  begin
    Result := (Last <> '') and (T <> '') and (FenceOf(Last) = '');
    if Result and (Indent >= 4) then
      Exit(True);
    if not Result or HeadingOrRule(T) then
      Exit(False);
    if (ItemText(T, 0, Rest, At) > 0) and (Trim(Rest) <> '') and
      ((T[1] in ['-', '*', '+']) or (Copy(T, 1, 2) = '1.') or (Copy(T, 1, 2) = '1)')) then
      Exit(False);
    Result := (T[1] <> '|') or (i = Lines.Count - 1) or not TableRule(Lines[i + 1]);
  end;

  { Whether T says which alert the quote is. }
  function IsAlert: boolean;
  var
    k: TGittanQuoteKind;
  begin
    Result := False;
    { Set in by four columns it is code that shows a marker. }
    if (Quote <> qkPlain) or (Trim(Text) <> '') or (IndentOf(T, TrimLeft(T)) >= 4) then
      Exit;
    for k := Low(Alerts) to High(Alerts) do
      if SameText(Trim(T), Alerts[k]) then
      begin
        Quote := k;
        Exit(True);
      end;
  end;

begin
  Result := nil;
  Text := '';
  Quote := qkNone;
  Lines := TStringList.Create;
  try
    for Part in AParts do
    begin
      if Part.Kind <> cpText then
      begin
        Result := Concat(Result, [Part]);
        Continue;
      end;
      Lines.Text := Part.Text;
      Fences := Default(TFences);
      Last := '';
      LastDepth := 0;
      Item := 0;
      AfterBlank := True;
      for i := 0 to Lines.Count - 1 do
      begin
        S := Lines[i];
        T := TrimLeft(S);
        Indent := IndentOf(S, T);
        { A line of code in a quote that has no ">" is after the quote. }
        Within := Fences.Open <> '';
        QuoteCode := Within and (Fences.Depth > 0);
        Code := FencedLine(S, Fences) and (Fences.Depth = 0);
        { In the text of a list's item it is the item's. }
        if not Code and (Copy(T, 1, 1) = '>') and (Indent < 4) and
          ((Item = 0) or (Indent < Item)) then
        begin
          Item := 0;
          if Quote = qkNone then
          begin
            Flush;
            Quote := qkPlain;
            { A paragraph before it goes on in no new quote. }
            Last := '';
          end;
          T := TrimLeft(QuoteLead(S));
          Delete(T, 1, 1);
          if Copy(T, 1, 1) = ' ' then
            Delete(T, 1, 1);
          { Code set in by four columns starts no paragraph that a line
            without ">" could go on, nor do a heading and a rule, also in
            a quote or an item in the quote. After a paragraph's line four
            columns make neither: it goes on, but not in a quote or an
            item that begins there. }
          Inner := InmostText(T, Depth, Begins);
          Begins := Begins or (Depth > LastDepth);
          LastDepth := Depth;
          if IndentOf(Inner, TrimLeft(Inner)) >= 4 then
          begin
            if (Last <> '') and not Begins then
              Last := Trim(Inner)
            else
              Last := '';
          end
          else if HeadingOrRule(TrimLeft(Inner)) then
            Last := ''
          else
            Last := Trim(Inner);
          if not IsAlert then
            Text := Text + T + LineEnding
          else
            Last := '';
          Continue;
        end;
        if (Quote <> qkNone) and (Code or QuoteCode or not GoesOn) then
          Flush;
        { The line a fence opens on is of an item, or ends one, as any. }
        if not (Code and Within) and (T <> '') and (Quote = qkNone) then
        begin
          { The item goes on until a line after a blank one is not set in
            as its text is. }
          if (Item > 0) and (Indent < Item) and AfterBlank then
            Item := 0;
          { A rule or a heading not set in as the item's text is ends the
            list, and is no item itself, "* * *" neither. }
          if (Indent < 4) and ((Item = 0) or (Indent < Item)) and HeadingOrRule(T) then
            Item := 0
          else if Item = 0 then
            Item := ItemAt(Indent)
          else if (Indent < Item) and (ItemAt(Indent) > 0) then
            Item := ItemAt(Indent);
        end;
        AfterBlank := T = '';
        if (Text <> '') or (T <> '') then
          Text := Text + S + LineEnding;
      end;
      Flush;
    end;
  finally
    Lines.Free;
  end;
end;

function CommentMarkdown(const ABody: string): string;
var
  Parts: TGittanCommentParts;
  i: integer;
begin
  Result := '';
  Parts := CommentParts(ABody);
  for i := 0 to High(Parts) do
    if Parts[i].Depth = 0 then
    begin
      if Result <> '' then
        Result := Result + LineEnding + LineEnding;
      if Parts[i].Kind = cpDetails then
        Result := Result + '▸ ' + Parts[i].Text
      else
        Result := Result + Parts[i].Text;
    end;
end;

{ ---------------------------------------------------------------------------
  Paths in the text
  --------------------------------------------------------------------------- }

const
  { What a path is made of. }
  PathChars = ['A'..'Z', 'a'..'z', '0'..'9', '.', '_', '-', '/', '+', '~', #128..#255];

{ The line after a path at AText[P]: ":42", ":42-50", "#L42" or
  "#L42-L50"; ALen is how long it is, 0 (and the line 0) for none. }
function LineSuffix(const AText: string; P: integer; out ALen: integer): integer;
var
  q: integer;
begin
  Result := 0;
  ALen := 0;
  q := P;
  if Copy(AText, q, 1) = ':' then
    Inc(q)
  else if Copy(AText, q, 2) = '#L' then
    Inc(q, 2)
  else
    Exit;
  while (q <= Length(AText)) and (AText[q] in ['0'..'9']) do
  begin
    if Result < 10000000 then
      Result := Result * 10 + Ord(AText[q]) - Ord('0');
    Inc(q);
  end;
  if (Result = 0) or ((q <= Length(AText)) and (AText[q] in PathChars - ['-', '.'])) then
    Exit(0);
  ALen := q - P;
  { The end of a range, which the link leaves out. }
  if (Copy(AText, q, 1) = '-') then
  begin
    Inc(q);
    if Copy(AText, q, 1) = 'L' then
      Inc(q);
    if (q <= Length(AText)) and (AText[q] in ['0'..'9']) then
    begin
      while (q <= Length(AText)) and (AText[q] in ['0'..'9']) do
        Inc(q);
      ALen := q - P;
    end;
  end;
end;

{ The file APath is about, as AExists is asked for it: without "./" in
  front; '' when it cannot be a path of the repository. }
function RepoPathOf(const APath: string): string;
begin
  Result := APath;
  if Copy(Result, 1, 2) = './' then
    Delete(Result, 1, 2);
  if (Result = '') or (Result[1] = '/') or (Result[Length(Result)] = '/') or
    ((Pos('/', Result) = 0) and (Pos('.', Result) = 0)) or (Pos('//', Result) > 0) or
    (Result = '..') or (Copy(Result, 1, 3) = '../') or (Pos('/../', Result) > 0) or
    (Copy(Result, Length(Result) - 2, 3) = '/..') then
    Result := '';
end;

function FileLink(const APath: string; ALine: integer): string;
begin
  Result := FileLinkScheme + APath;
  if ALine > 0 then
    Result := Result + '#L' + IntToStr(ALine);
end;

function TameMarkdown(const AMarkdown: string): string;
const
  { The marks of a word before it is cut. }
  MaxMarks = 200;
var
  i, From, Marks: integer;
  Fence, Start: boolean;
  Mark: string;
begin
  Result := '';
  From := 1;
  Marks := 0;
  Fence := False;
  Start := True;
  for i := 1 to Length(AMarkdown) do
    case AMarkdown[i] of
      #10, #13:
      begin
        Start := True;
        Marks := 0;
      end;
      ' ', #9:
        Marks := 0;
      else
      begin
        if Start then
        begin
          Mark := Copy(AMarkdown, i, 3);
          if (Mark = '```') or (Mark = '~~~') then
            Fence := not Fence;
        end;
        Start := False;
        if not Fence and (AMarkdown[i] in ['*', '_', '~', '`', '<', '[']) then
        begin
          Inc(Marks);
          if Marks > MaxMarks then
          begin
            Result := Result + Copy(AMarkdown, From, i - From) + ' ';
            From := i;
            Marks := 1;
          end;
        end;
      end;
    end;
  if From = 1 then
    Result := AMarkdown
  else
    Result := Result + Copy(AMarkdown, From, MaxInt);
end;

function CommentBreaks(const AMarkdown: string): string;
var
  Lines: TStringList;
  Fences: TFences;
  Line, S: string;
  i, p, q, Ticks, Span: integer;
begin
  Result := '';
  Fences := Default(TFences);
  { The ticks of a code span the line before left open: a break in it
    would be spaces in the code. }
  Span := 0;
  Lines := TStringList.Create;
  try
    for Line in AMarkdown.Split([#10]) do
      Lines.Add(Line);
    for i := 0 to Lines.Count - 1 do
    begin
      S := Lines[i];
      if FencedLine(S, Fences) or Fences.Code or (Trim(S) = '') then
        Span := 0
      else
      begin
        p := 1;
        if Span > 0 then
        begin
          q := TicksFrom(S, 1, Span);
          if q = 0 then
            p := Length(S) + 1
          else
          begin
            p := q + Span;
            Span := 0;
          end;
        end;
        while p <= Length(S) do
          case S[p] of
            '\': Inc(p, 2);
            '`':
            begin
              Ticks := RunAt(S, p);
              q := SpanEnd(S, p, Ticks);
              if q > 0 then
                p := q + Ticks
              else if EndsLater(Lines, i, Ticks, Fences) then
              begin
                Span := Ticks;
                p := Length(S) + 1;
              end
              else
                Inc(p, Ticks);
            end;
            else
              Inc(p);
          end;
        if (Span = 0) and (i < Lines.Count - 1) and (Trim(Lines[i + 1]) <> '') then
        begin
          { A \ at the end is a break already, and would be a \ with
            blanks after it. }
          p := Length(S);
          while (p > 0) and (S[p] = '\') do
            Dec(p);
          if Odd(Length(S) - p) then
            SetLength(S, Length(S) - 1);
          S := TrimRight(S) + '  ';
        end;
      end;
      if i > 0 then
        Result := Result + #10;
      Result := Result + S;
    end;
  finally
    Lines.Free;
  end;
end;

function LinkFilePaths(const AMarkdown: string; AExists: TGittanPathTest): string;
var
  Lines: TStringList;
  S, Path, Code: string;
  Fences: TFences;
  i, p, q, n, k, m, Line, Len, Span: integer;
begin
  Result := '';
  Fences := Default(TFences);
  Span := 0;
  Lines := TStringList.Create;
  try
    Lines.Text := AMarkdown;
    for i := 0 to Lines.Count - 1 do
    begin
      S := Lines[i];
      if i > 0 then
        Result := Result + LineEnding;
      if FencedLine(S, Fences) or Fences.Code then
      begin
        Result := Result + S;
        Continue;
      end;
      p := 1;
      { The code span of a line before, which holds more than a path. }
      if Span > 0 then
      begin
        q := TicksFrom(S, 1, Span);
        if q = 0 then
        begin
          Result := Result + S;
          Continue;
        end;
        p := q + Span;
        Span := 0;
        Result := Result + Copy(S, 1, p - 1);
      end;
      while p <= Length(S) do
      begin
        case S[p] of
          '\':
          begin
            Result := Result + Copy(S, p, 2);
            Inc(p, 2);
          end;
          { A code span: a link around it when it holds only a path. }
          '`':
          begin
            n := p + RunAt(S, p);
            q := SpanEnd(S, p, n - p);
            if q = 0 then
            begin
              if EndsLater(Lines, i, n - p, Fences) then
              begin
                Span := n - p;
                n := Length(S) + 1;
              end;
              Result := Result + Copy(S, p, n - p);
              p := n;
              Continue;
            end;
            Code := Trim(Copy(S, n, q - n));
            Line := 0;
            Len := Length(Code);
            k := LastDelimiter(':#', Code);
            if (k > 0) and (LineSuffix(Code, k, m) > 0) and (k + m - 1 = Length(Code)) then
            begin
              Line := LineSuffix(Code, k, m);
              Len := k - 1;
            end;
            Path := RepoPathOf(Copy(Code, 1, Len));
            q := q + (n - p);
            if (Path <> '') and AExists(Path) then
              Result := Result + '[' + Copy(S, p, q - p) + '](' + FileLink(Path, Line) + ')'
            else
              Result := Result + Copy(S, p, q - p);
            p := q;
          end;
          { A link, with its address, as it is: this bracket's own ]
            (nested ones counted) right before a (. Any other bracket,
            a task's [ ] or an index, is text, its paths linked. }
          '[':
          begin
            q := p + 1;
            k := 1;
            while q <= Length(S) do
            begin
              if S[q] = '\' then
                Inc(q)
              else if S[q] = '[' then
                Inc(k)
              else if S[q] = ']' then
              begin
                Dec(k);
                if k = 0 then
                  Break;
              end;
              Inc(q);
            end;
            n := 0;
            if (q < Length(S)) and (S[q + 1] = '(') then
              n := Pos(')', S, q);
            if n > 0 then
            begin
              Result := Result + Copy(S, p, n - p + 1);
              p := n + 1;
            end
            else
            begin
              Result := Result + '[';
              Inc(p);
            end;
          end;
          { A tag or an address between < and >. }
          '<':
          begin
            q := Pos('>', S, p);
            if q = 0 then
              q := p;
            Result := Result + Copy(S, p, q - p + 1);
            p := q + 1;
          end;
          else
            if not (S[p] in PathChars) then
            begin
              Result := Result + S[p];
              Inc(p);
            end
            else
            begin
              q := p;
              while (q <= Length(S)) and (S[q] in PathChars) do
                Inc(q);
              { A URL, up to the space after it. }
              if (Copy(S, q, 3) = '://') or (Copy(S, q, 1) = '@') or
                ((Copy(S, q, 1) = ':') and (LowerCase(Copy(S, p, q - p)) = 'mailto')) then
              begin
                while (q <= Length(S)) and not (S[q] in [' ', #9]) do
                  Inc(q);
                Result := Result + Copy(S, p, q - p);
                p := q;
                Continue;
              end;
              { A sentence goes on after it. }
              while (q > p) and (S[q - 1] in ['.', '-']) do
                Dec(q);
              Path := RepoPathOf(Copy(S, p, q - p));
              Line := LineSuffix(S, q, Len);
              if (Path <> '') and ((p = 1) or not (S[p - 1] in ['@', '#', '$', '%', '&'])) and
                AExists(Path) then
              begin
                Result := Result + '[' + Copy(S, p, q + Len - p) + '](' + FileLink(Path, Line) + ')';
                p := q + Len;
              end
              else
              begin
                if q = p then
                  q := p + 1;
                Result := Result + Copy(S, p, q - p);
                p := q;
              end;
            end;
        end;
      end;
    end;
    if (AMarkdown <> '') and (AMarkdown[Length(AMarkdown)] in [#10, #13]) then
      Result := Result + LineEnding;
  finally
    Lines.Free;
  end;
end;

function FileOfLink(const ALink: string; out APath: string; out ALine: integer): boolean;
var
  p: integer;
begin
  APath := '';
  ALine := 0;
  Result := Copy(ALink, 1, Length(FileLinkScheme)) = FileLinkScheme;
  if not Result then
    Exit;
  APath := Copy(ALink, Length(FileLinkScheme) + 1, MaxInt);
  p := Pos('#L', APath);
  if p > 0 then
  begin
    ALine := StrToIntDef(Copy(APath, p + 2, MaxInt), 0);
    SetLength(APath, p - 1);
  end;
  Result := APath <> '';
end;

{ ---------------------------------------------------------------------------
  The job
  --------------------------------------------------------------------------- }

constructor TGittanReviewJob.Create(const ARoot, ARepoPath: string; ANumber: integer);
begin
  inherited Create(True);
  FRoot := ARoot;
  FRepoPath := ARepoPath;
  FNumber := ANumber;
end;

procedure TGittanReviewJob.Execute;
begin
  if not Ask(FError) and (FError = '') then
    FError := 'Could not read the review comments.';
  if not Terminated then
    Done;
end;

end.
