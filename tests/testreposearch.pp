unit testreposearch;

{** Tests of gittan.reposearch: git's arguments for a search, the hits
  read from what it prints (the match marked, a long row cut around it,
  a cut off last row left out, the limit), the words of the summary, and
  the job in a repository made for the test (tracked and untracked files
  searched, ignored ones not, the case, whole words, a regular
  expression and git's reason for one it cannot read, and what it says of
  a file it cannot read beside the hits in the others). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, StrUtils, {$ifdef unix}BaseUnix,{$endif} fpcunit, testregistry, gittan.git, gittan.reposearch, gittan.pty, testhelpers;

type
  TRepoSearchTest = class(TTestCase)
  private
    FDir: string;
    FDone: boolean;
    { The last job's Warning. }
    FWarning: string;
    procedure JobDone(Sender: TObject);
    procedure Save(const AName, AText: string);
    function Yes: boolean;
    function Search(const AText: string; AMatchCase, AWholeWord, ARegex: boolean;
      out AError: string; AMax: integer = 100): TGittanSearchHits;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestArgs;
    procedure TestParse;
    procedure TestLongLine;
    procedure TestRegexLength;
    procedure TestRegexLongRow;
    procedure TestLiteralCaseLength;
    procedure TestSummary;
    procedure TestEnd;
    procedure TestJob;
  end;

implementation

function Opt(const AText: string; AMatchCase: boolean = False; AWholeWord: boolean = False;
  ARegex: boolean = False): TGittanSearchOptions;
begin
  Result.Text := AText;
  Result.MatchCase := AMatchCase;
  Result.WholeWord := AWholeWord;
  Result.Regex := ARegex;
end;

function Rec(const APath: string; ARow, ACol: integer; const AText: string): string;
begin
  Result := APath + #0 + IntToStr(ARow) + #0 + IntToStr(ACol) + #0 + AText + #10;
end;

procedure TRepoSearchTest.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-search-' +
    IntToStr(GetProcessID) + '-' + IntToStr(Random(MaxInt));
  ForceDirectories(FDir);
end;

procedure TRepoSearchTest.TearDown;
begin
  RemoveTree(FDir);
end;

procedure TRepoSearchTest.JobDone(Sender: TObject);
begin
  FDone := True;
end;

{ The bytes as given: a TStringList would end the lines with CR LF on
  Windows, and git's $ is before the LF, so "needles$" found nothing
  there. }
procedure TRepoSearchTest.Save(const AName, AText: string);
var
  F: TFileStream;
  Path: string;
begin
  Path := IncludeTrailingPathDelimiter(FDir) + SetDirSeparators(AName);
  ForceDirectories(ExtractFileDir(Path));
  F := TFileStream.Create(Path, fmCreate);
  try
    if AText <> '' then
      F.WriteBuffer(AText[1], Length(AText));
  finally
    F.Free;
  end;
end;

function TRepoSearchTest.Search(const AText: string; AMatchCase, AWholeWord,
  ARegex: boolean; out AError: string; AMax: integer): TGittanSearchHits;
var
  Job: TGittanSearchJob;
  i: integer;
begin
  FDone := False;
  Job := TGittanSearchJob.Create(FDir, Opt(AText, AMatchCase, AWholeWord, ARegex), AMax);
  try
    Job.OnDone := @JobDone;
    Job.Start;
    for i := 1 to 2000 do
    begin
      CheckSynchronize(10);
      if FDone then
        Break;
    end;
    AssertTrue('the job ended', FDone);
    Result := Copy(Job.Hits, 0, Length(Job.Hits));
    AError := Job.Error;
    FWarning := Job.Warning;
  finally
    Job.Free;
  end;
end;

procedure TRepoSearchTest.TestArgs;
var
  A: TStringArray;
begin
  A := SearchArgs(Opt('a b', True));
  { A text with a blank is one argument, after -e and before the --. }
  AssertEquals(13, Length(A));
  AssertEquals('-e', A[9]);
  AssertEquals('a b', A[10]);
  AssertEquals('--', A[11]);
  AssertEquals('grep -z -n --column -I --untracked --no-recurse-submodules --no-color -F -e a b -- .',
    string.Join(' ', A));
  { A text whose case is ignored is colored too, to be measured: its
    match may have other bytes. }
  A := SearchArgs(Opt('a b'));
  AssertEquals('-c color.grep.filename=normal -c color.grep.linenumber=normal ' +
    '-c color.grep.column=normal -c color.grep.separator=normal ' +
    '-c color.grep.selected=normal -c color.grep.context=normal ' +
    '-c color.grep.function=normal -c color.grep.match=bold red ' +
    '-c color.grep.matchSelected=bold red -c color.grep.matchContext=bold red ' +
    'grep -z -n --column -I --untracked --no-recurse-submodules --color=always -F -i -e a b -- .',
    string.Join(' ', A));
  A := SearchArgs(Opt('-x', True, True, True));
  { A regular expression's matches are colored, and nothing else. }
  AssertEquals('-c color.grep.filename=normal -c color.grep.linenumber=normal ' +
    '-c color.grep.column=normal -c color.grep.separator=normal ' +
    '-c color.grep.selected=normal -c color.grep.context=normal ' +
    '-c color.grep.function=normal -c color.grep.match=bold red ' +
    '-c color.grep.matchSelected=bold red -c color.grep.matchContext=bold red ' +
    'grep -z -n --column -I --untracked --no-recurse-submodules --color=always -E -w -e -x -- .',
    string.Join(' ', A));
  { Every switch at once, the most arguments there are. }
  A := SearchArgs(Opt('x', False, True, True));
  AssertEquals(35, Length(A));
  AssertEquals('-i -w -e x -- .', string.Join(' ', Copy(A, 29, 6)));
end;

procedure TRepoSearchTest.TestParse;
var
  H: TGittanSearchHits;
  More: boolean;
  Output: string;
begin
  Output := Rec('src/a.pp', 12, 11, #9'  Foo := Bar;'#13) + Rec('src/a.pp', 40, 1, 'bar') +
    Rec('b c.txt', 3, 5, 'the bar');
  H := ParseSearch(Output, Opt('bar'), 100, More);
  AssertFalse(More);
  AssertEquals(3, Length(H));
  AssertEquals('src/a.pp', H[0].Path);
  AssertEquals(12, H[0].Row);
  AssertEquals(11, H[0].Col);
  { The blanks before the row and the return after it are gone. }
  AssertEquals('Foo := Bar;', H[0].Line);
  AssertEquals('Bar', Copy(H[0].Line, H[0].Start, H[0].Len));
  AssertEquals('bar', H[1].Line);
  AssertEquals(1, H[1].Start);
  AssertEquals('b c.txt', H[2].Path);
  AssertEquals(2, SearchFileCount(H));
  { The limit, and a row git did not get to end. }
  H := ParseSearch(Output, Opt('bar'), 2, More);
  AssertTrue(More);
  AssertEquals(2, Length(H));
  H := ParseSearch(Output + 'd.txt'#0'1'#0'1'#0'half a ro', Opt('bar'), 100, More);
  AssertFalse(More);
  AssertEquals(3, Length(H));
  AssertEquals(0, Length(ParseSearch('', Opt('bar'), 100, More)));
  AssertEquals(0, SearchFileCount(nil));
end;

procedure TRepoSearchTest.TestLongLine;
var
  H: TGittanSearchHits;
  More: boolean;
  Line: string;
begin
  { A match far into a long row: the row starts a little before it. }
  Line := StringOfChar('x', 500) + 'needle' + StringOfChar('y', 500);
  H := ParseSearch(Rec('a', 1, 501, Line), Opt('needle'), 10, More);
  AssertEquals(1, Length(H));
  AssertEquals('...', Copy(H[0].Line, 1, 3));
  AssertEquals('...', Copy(H[0].Line, Length(H[0].Line) - 2, 3));
  AssertTrue(Length(H[0].Line) <= MaxSearchLine + 6);
  AssertEquals('needle', Copy(H[0].Line, H[0].Start, H[0].Len));
  { One at the start: only the end is cut. }
  H := ParseSearch(Rec('a', 1, 3, '  needle' + StringOfChar('y', 500)), Opt('needle'), 10, More);
  AssertEquals('needle', Copy(H[0].Line, 1, 6));
  AssertEquals(1, H[0].Start);
  { A character of several bytes is not cut in two. }
  Line := StringOfChar('x', 199) + 'ååååå needle';
  H := ParseSearch(Rec('a', 1, Length(Line) - 5, Line), Opt('needle'), 10, More);
  AssertEquals('needle', Copy(H[0].Line, H[0].Start, H[0].Len));
  AssertTrue(Ord(H[0].Line[4]) and $C0 <> $80);
  { The cut falls on byte 171, here the second of an å: the row starts
    after it, one byte further on. }
  Line := StringOfChar('x', 169) + 'å' + StringOfChar('x', 28) + 'ååååå needle';
  H := ParseSearch(Rec('a', 1, Length(Line) - 5, Line), Opt('needle'), 10, More);
  AssertEquals('...xx', Copy(H[0].Line, 1, 5));
  AssertEquals(43, H[0].Start);
  AssertEquals('needle', Copy(H[0].Line, H[0].Start, H[0].Len));
  { A long run of bytes that start no character (no UTF-8) is cut all
    the same, not kept to its end. }
  Line := 'needle ' + StringOfChar(#$A9, 100000);
  H := ParseSearch(Rec('a', 1, 1, Line), Opt('needle'), 10, More);
  AssertEquals(MaxSearchLine + 3 + 3, Length(H[0].Line));
  AssertEquals('needle', Copy(H[0].Line, H[0].Start, H[0].Len));
end;

procedure TRepoSearchTest.TestRegexLength;
const
  On = #27'[1;31m';
  Off = #27'[m';
var
  H: TGittanSearchHits;
  More: boolean;
begin
  { The match is what git colored at its column; the colors are not the
    row's. }
  H := ParseSearch(Rec('a', 1, 5, 'x = ' + On + 'foo123' + Off + '; ' + On + 'foo9' + Off + '.'),
    Opt('foo[0-9]+', False, False, True), 10, More);
  AssertEquals('x = foo123; foo9.', H[0].Line);
  AssertEquals(5, H[0].Start);
  AssertEquals('foo123', Copy(H[0].Line, H[0].Start, H[0].Len));
  { Two matches with nothing between them, and a match to the row's
    end. }
  H := ParseSearch(Rec('a', 1, 1, On + 'ab' + Off + On + 'ab' + Off),
    Opt('ab', False, False, True), 10, More);
  AssertEquals('abab', H[0].Line);
  AssertEquals(2, H[0].Len);
  { Nothing colored at the column: the place alone, the row as it
    came. }
  H := ParseSearch(Rec('a', 1, 5, 'x = foo123;'), Opt('x*', True, False, True), 10, More);
  AssertEquals(5, H[0].Start);
  AssertEquals(0, H[0].Len);
  AssertEquals('x = foo123;', H[0].Line);
  { An empty match where the file has a color of its own: the file's
    sequence is no mark, and nothing is measured. }
  H := ParseSearch(Rec('a', 1, 1, #27'[32mgreen'#27'[m tail'), Opt('^', False, False, True),
    10, More);
  AssertEquals(1, H[0].Start);
  AssertEquals(0, H[0].Len);
  AssertEquals(' [32mgreen [m tail', H[0].Line);
  { An escape sequence of the file's own before the match stays, as a
    blank each control character. }
  H := ParseSearch(Rec('a', 1, 6, 'a'#27'[m ' + On + 'b' + Off), Opt('b', False, False, True),
    10, More);
  AssertEquals('a [m b', H[0].Line);
  AssertEquals('b', Copy(H[0].Line, H[0].Start, H[0].Len));
  { A match of one byte of a longer character is not marked, nor one
    that ends inside one; a whole character is. }
  H := ParseSearch(Rec('a', 1, 1, On + #$C3 + Off + #$89 + 'a'), Opt('.', False, False, True),
    10, More);
  AssertEquals('Éa', H[0].Line);
  AssertEquals(0, H[0].Len);
  H := ParseSearch(Rec('a', 1, 2, #$C3 + On + #$89 + 'a' + Off), Opt('.a', False, False, True),
    10, More);
  AssertEquals(0, H[0].Len);
  H := ParseSearch(Rec('a', 1, 1, On + 'É' + Off + 'a'), Opt('É', False, False, True), 10, More);
  AssertEquals('É', Copy(H[0].Line, H[0].Start, H[0].Len));
  { A color without its end marks nothing. }
  H := ParseSearch(Rec('a', 1, 1, On + 'abc'), Opt('abc', False, False, True), 10, More);
  AssertEquals('abc', H[0].Line);
  AssertEquals(0, H[0].Len);
end;

procedure TRepoSearchTest.TestLiteralCaseLength;
const
  On = #27'[1;31m';
  Off = #27'[m';
var
  H: TGittanSearchHits;
  More: boolean;
begin
  { Folding the case changed the length: "straße" (7 bytes) found as
    "STRAẞE" (8), which git colored. }
  H := ParseSearch(Rec('a', 1, 3, 'x ' + On + 'STRAẞE' + Off + ' y'), Opt('straße'), 10, More);
  AssertEquals('x STRAẞE y', H[0].Line);
  AssertEquals(3, H[0].Start);
  AssertEquals(8, H[0].Len);
  AssertEquals('STRAẞE', Copy(H[0].Line, H[0].Start, H[0].Len));
end;

function TRepoSearchTest.Yes: boolean;
begin
  Result := True;
end;

procedure TRepoSearchTest.TestRegexLongRow;
const
  On = #27'[1;31m';
  Off = #27'[m';
var
  H: TGittanSearchHits;
  More: boolean;
  Tick: QWord;
begin
  { A row with a match all along it is read once: past what the hit
    keeps the colors stay, only the dots tell of it. }
  Tick := GetTickCount64;
  H := ParseSearch(Rec('a', 1, 5, 'x = ' + DupeString(On + 'ab' + Off, 20000)),
    Opt('ab', False, False, True), 10, More);
  AssertTrue(GetTickCount64 - Tick < 2000);
  AssertEquals(1, Length(H));
  AssertEquals(5, H[0].Col);
  AssertEquals(5, H[0].Start);
  AssertEquals(2, H[0].Len);
  AssertEquals(Copy('x = ' + DupeString('ab', 200), 1, MaxSearchLine) + '...', H[0].Line);
  { A match that starts inside a run of bytes no character starts with
    is still on the row shown, after the dots. }
  H := ParseSearch(Rec('a', 1, 401, StringOfChar(#$A9, 400) + On + #$A9'x' + Off),
    Opt('.x', False, False, True), 10, More);
  AssertEquals(4, H[0].Start);
  AssertEquals(#$A9'x', Copy(H[0].Line, H[0].Start, 2));
  { Given up: no row is read. }
  H := ParseSearch(Rec('a', 1, 1, 'ab') + Rec('b', 1, 1, 'ab'), Opt('ab'), 10, More, @Yes);
  AssertEquals(0, Length(H));
end;

procedure TRepoSearchTest.TestSummary;
begin
  AssertEquals('No results', SearchSummary(0, 0, False));
  AssertEquals('The results were cut off before the first whole one',
    SearchSummary(0, 0, True));
  AssertEquals('1 result in 1 file', SearchSummary(1, 1, False));
  AssertEquals('3 results in 1 file', SearchSummary(3, 1, False));
  AssertEquals('42 results in 7 files', SearchSummary(42, 7, False));
  AssertEquals('More than 500 results; those shown are in 7 files', SearchSummary(500, 7, True));
  AssertEquals('More than 500 results; those shown are in 1 file', SearchSummary(500, 1, True));
  { Stopped between two rows: as many as were read, not "More than". }
  AssertEquals('2 results in 1 file before the search stopped',
    SearchSummary(2, 1, False, True));
  AssertEquals('No results before the search stopped', SearchSummary(0, 0, False, True));
  AssertEquals('More than 500 results; those shown are in 7 files',
    SearchSummary(500, 7, True, True));
end;

{ Where git was ended (the byte limit) and what it said beside hits. }
procedure TRepoSearchTest.TestEnd;
var
  Output: string;
begin
  Output := Rec('a', 1, 1, 'needle') + Rec('b', 2, 1, 'needle');
  AssertFalse('ended at a row''s end', SearchRowCut(Output));
  AssertFalse('nothing written', SearchRowCut(''));
  AssertTrue('ended inside a row', SearchRowCut(Output + 'c'#0'3'));
  AssertEquals('', SearchWarning(''));
  AssertEquals('failed to stat ''b.txt'': Permission denied'#10 +
    'failed to stat ''c.txt'': Permission denied',
    SearchWarning('error: failed to stat ''b.txt'': Permission denied'#10 +
    'error: failed to stat ''c.txt'': Permission denied'#10 +
    'error: failed to stat ''b.txt'': Permission denied'#10));
end;

procedure TRepoSearchTest.TestJob;
var
  H: TGittanSearchHits;
  Output, Err, CErr: string;
  Handle: THandle;
begin
  if not RunGitIn(FDir, ['init', '-q'], Output, Err) then
    Fail('git init failed: ' + Err);
  Save('.gitignore', 'out/');
  Save('src/a.txt', 'first'#10'  The Needle is here'#10'needles');
  Save('new.txt', 'a needle, untracked');
  Save('out/b.txt', 'needle, ignored');
  if not RunGitIn(FDir, ['add', '.gitignore', 'src/a.txt'], Output, Err) then
    Fail('git add failed: ' + Err);

  H := Search('needle', False, False, False, Err);
  AssertEquals('', Err);
  AssertEquals(3, Length(H));
  AssertEquals('new.txt', H[0].Path);
  AssertEquals('src/a.txt', H[1].Path);
  AssertEquals(2, H[1].Row);
  AssertEquals(7, H[1].Col);
  AssertEquals('Needle', Copy(H[1].Line, H[1].Start, H[1].Len));
  AssertEquals(3, H[2].Row);

  H := Search('Needle', True, False, False, Err);
  AssertEquals(1, Length(H));
  H := Search('needle', False, True, False, Err);
  AssertEquals(2, Length(H));
  H := Search('ne+dles$', False, False, True, Err);
  AssertEquals(1, Length(H));
  AssertEquals('needles', H[0].Line);
  AssertEquals('needles', Copy(H[0].Line, H[0].Start, H[0].Len));
  { The length is git's own, whatever color.grep the user has, and an
    expression that a backtracking reader never finishes (this one took
    RegExpr 2^40 steps on the row) costs nothing. }
  Save('aaa.txt', 'x ' + StringOfChar('a', 40) + ' y');
  if not RunGitIn(FDir, ['config', 'color.grep.filename', 'green'], Output, Err) or
    not RunGitIn(FDir, ['config', 'color.grep.matchSelected', 'blue'], Output, Err) then
    Fail('git config failed: ' + Err);
  H := Search('(a+)+b|a{5,}', True, False, True, Err);
  AssertEquals('', Err);
  AssertEquals(1, Length(H));
  AssertEquals('aaa.txt', H[0].Path);
  AssertEquals(3, H[0].Col);
  AssertEquals('x ' + StringOfChar('a', 40) + ' y', H[0].Line);
  AssertEquals(40, H[0].Len);
  H := Search('nothing like it', False, False, False, Err);
  AssertEquals(0, Length(H));
  AssertEquals('', Err);
  H := Search('a(b', False, False, True, Err);
  AssertEquals(0, Length(H));
  AssertTrue('git says why: ' + Err, Err <> '');
  AssertEquals(0, Pos('fatal', Err));
  H := Search('needle', False, False, False, Err, 2);
  AssertEquals(2, Length(H));
  AssertEquals('', FWarning);
  {$ifdef unix}
  { A file git cannot read: the hits in the others, and why not all
    files were searched (not as root, who reads it all the same). }
  Save('locked.txt', 'needle');
  if FpChmod(IncludeTrailingPathDelimiter(FDir) + 'locked.txt', 0) = 0 then
    try
      Handle := FileOpen(IncludeTrailingPathDelimiter(FDir) + 'locked.txt', fmOpenRead);
      if Handle >= 0 then
        FileClose(Handle)
      else
      begin
        H := Search('needle', True, False, False, Err);
        AssertEquals('', Err);
        AssertEquals(2, Length(H));
        AssertTrue('a warning: ' + FWarning, Pos('locked.txt', FWarning) > 0);
      end;
    finally
      FpChmod(IncludeTrailingPathDelimiter(FDir) + 'locked.txt', &644);
      DeleteFile(IncludeTrailingPathDelimiter(FDir) + 'locked.txt');
    end;
  {$endif}
  {$if not defined(windows) and not defined(haiku)}
  { The case of more than ASCII is folded: git runs in a UTF-8 locale,
    when the machine has one. }
  if FallbackLang = '' then
    Exit;
  Save('fr.txt', #$C3#$85'tg'#$C3#$A4'rd'#10#$C3#$89'cole');
  H := Search(#$C3#$A5'tg'#$C3#$A4'rd', False, False, False, Err);
  AssertEquals('', Err);
  AssertEquals(1, Length(H));
  AssertEquals(1, H[0].Row);
  H := Search('^'#$C3#$A9'cole$', False, False, True, Err);
  AssertEquals(1, Length(H));
  AssertEquals(2, H[0].Row);
  { Its messages are still the ones git gives under LC_ALL=C (RunGitIn). }
  H := Search('a(b', False, False, True, Err);
  RunGitIn(FDir, SearchArgs(Opt('a(b', False, False, True)), Output, CErr);
  AssertTrue('as under C: ' + Err + ' / ' + CErr, (Err <> '') and (Pos(Err, CErr) > 0));
  {$ifend}
end;

initialization
  RegisterTest(TRepoSearchTest);

end.
