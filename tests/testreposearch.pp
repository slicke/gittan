unit testreposearch;

{** Tests of gittan.reposearch: git's arguments for a search, the hits
  read from what it prints (the match marked, a long row cut around it,
  a cut off last row left out, the limit), the words of the summary, and
  the job in a repository made for the test (tracked and untracked files
  searched, ignored ones not, the case, whole words, a regular
  expression and git's reason for one it cannot read). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.git, gittan.reposearch, testhelpers;

type
  TRepoSearchTest = class(TTestCase)
  private
    FDir: string;
    FDone: boolean;
    procedure JobDone(Sender: TObject);
    procedure Save(const AName, AText: string);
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
    procedure TestSummary;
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
  finally
    Job.Free;
  end;
end;

procedure TRepoSearchTest.TestArgs;
var
  A: TStringArray;
begin
  A := SearchArgs(Opt('a b'));
  AssertEquals('grep -z -n --column -I --untracked --no-color -F -i -e a b -- .',
    string.Join(' ', A));
  A := SearchArgs(Opt('-x', True, True, True));
  AssertEquals('grep -z -n --column -I --untracked --no-color -E -w -e -x -- .',
    string.Join(' ', A));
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
end;

procedure TRepoSearchTest.TestRegexLength;
var
  H: TGittanSearchHits;
  More: boolean;
begin
  H := ParseSearch(Rec('a', 1, 5, 'x = foo123;'), Opt('FOO[0-9]+', False, False, True), 10, More);
  AssertEquals('foo123', Copy(H[0].Line, H[0].Start, H[0].Len));
  { With the case: no match here, so nothing to mark but the place. }
  H := ParseSearch(Rec('a', 1, 5, 'x = foo123;'), Opt('FOO[0-9]+', True, False, True), 10, More);
  AssertEquals(5, H[0].Start);
  AssertEquals(0, H[0].Len);
  { An expression that cannot be read here marks nothing. }
  H := ParseSearch(Rec('a', 1, 1, 'abc'), Opt('a(b', False, False, True), 10, More);
  AssertEquals(1, Length(H));
  AssertEquals(0, H[0].Len);
end;

procedure TRepoSearchTest.TestSummary;
begin
  AssertEquals('No results', SearchSummary(0, 0, False));
  AssertEquals('The results were cut off before the first whole one',
    SearchSummary(0, 0, True));
  AssertEquals('1 result in 1 file', SearchSummary(1, 1, False));
  AssertEquals('3 results in 1 file', SearchSummary(3, 1, False));
  AssertEquals('42 results in 7 files', SearchSummary(42, 7, False));
  AssertEquals('More than 500 results in 7 files', SearchSummary(500, 7, True));
  AssertEquals('More than 500 results in 1 file', SearchSummary(500, 1, True));
end;

procedure TRepoSearchTest.TestJob;
var
  H: TGittanSearchHits;
  Output, Err: string;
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
  AssertEquals('needles', Copy(H[0].Line, H[0].Start, H[0].Len));
  H := Search('nothing like it', False, False, False, Err);
  AssertEquals(0, Length(H));
  AssertEquals('', Err);
  H := Search('a(b', False, False, True, Err);
  AssertEquals(0, Length(H));
  AssertTrue('git says why: ' + Err, Err <> '');
  AssertEquals(0, Pos('fatal', Err));
  H := Search('needle', False, False, False, Err, 2);
  AssertEquals(2, Length(H));
end;

initialization
  RegisterTest(TRepoSearchTest);

end.
