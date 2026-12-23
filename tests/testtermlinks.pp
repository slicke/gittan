unit testtermlinks;

{** Tests of gittan.termlinks: the addresses, the files' names and the
  commits' ids found in a line of a terminal. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.termlinks;

type
  TTermLinksTest = class(TTestCase)
  private
    { The links of AText as `kind target line col` joined by `|`, the
      text each reaches over in brackets. Every word could be a file's
      name: the bare ones (no folder, no dot, no line) only with
      AWords. }
    function Links(const AText: string; AWords: boolean = False): string;
  published
    procedure TestUrls;
    procedure TestFiles;
    procedure TestPlaces;
    procedure TestCommits;
    procedure TestLinkAt;
    procedure TestCommitFallback;
  end;

implementation

function TTermLinksTest.Links(const AText: string; AWords: boolean): string;
const
  Kinds: array[TGittanTermLinkKind] of string = ('none', 'url', 'file', 'commit');
var
  Found: TGittanTermLinks;
  i: integer;
begin
  Result := '';
  Found := FindTermLinks(AText);
  for i := 0 to High(Found) do
  begin
    if not AWords and (Found[i].Kind = tlFile) and (Found[i].Line = 0) and
      (Pos('/', Found[i].Target) = 0) and (Pos('\', Found[i].Target) = 0) and
      (Pos('.', Found[i].Target) = 0) then
      Continue;
    if Result <> '' then
      Result := Result + '|';
    Result := Result + Kinds[Found[i].Kind] + ' ' + Found[i].Target;
    if (Found[i].Line <> 0) or (Found[i].Col <> 0) then
      Result := Result + Format(' %d %d', [Found[i].Line, Found[i].Col]);
    Result := Result + ' [' + Copy(AText, Found[i].Start, Found[i].Len) + ']';
  end;
end;

procedure TTermLinksTest.TestUrls;
begin
  AssertEquals('url https://example.com/a?b=1&c=2#d [https://example.com/a?b=1&c=2#d]',
    Links('see https://example.com/a?b=1&c=2#d for more'));
  { The sentence's punctuation and the bracket around it are not the
    address's; a bracket of its own is. }
  AssertEquals('url http://x.org/a [http://x.org/a]', Links('(http://x.org/a).'));
  AssertEquals('url https://x.org/a_(b) [https://x.org/a_(b)]', Links('at https://x.org/a_(b), then'));
  AssertEquals('url https://x.org [https://x.org]', Links('<https://x.org>'));
  AssertEquals('url file:///tmp/notes! [file:///tmp/notes!]', Links('<file:///tmp/notes!>'));
  AssertEquals('url https://x.org/a [https://x.org/a]', Links('<https://x.org/a.'));
  { A bracket closes one of its own kind only. }
  AssertEquals('url https://x.org/a(b [https://x.org/a(b]', Links('[https://x.org/a(b]'));
  AssertEquals('url http://[::1]:8080/a [http://[::1]:8080/a]', Links('(http://[::1]:8080/a)'));
  { Only the closing brackets at the end that close none opened in the
    address are left out, also with one in the middle that closes none. }
  AssertEquals('url https://x/a)b(c) [https://x/a)b(c)]', Links('see https://x/a)b(c) now'));
  AssertEquals('url https://x/(a) [https://x/(a)]', Links('(https://x/(a)).'));
  AssertEquals('url file:///tmp/a%20b [file:///tmp/a%20b]', Links('"file:///tmp/a%20b"'));
  AssertEquals('url http://a.se [http://a.se]|url http://b.se [http://b.se]',
    Links('http://a.se http://b.se'));  { A web address's scheme in capitals, as a browser takes it. }
  AssertEquals('url HTTP://Example.com/A [HTTP://Example.com/A]',
    Links('see HTTP://Example.com/A.'));
  AssertEquals('url FILE:///tmp/Notes.txt [FILE:///tmp/Notes.txt]',
    Links('see FILE:///tmp/Notes.txt'));
  AssertEquals('url HtTpS://x/y [HtTpS://x/y]', Links('HtTpS://x/y'));
end;

procedure TTermLinksTest.TestFiles;
begin
  AssertEquals('file src/ui/umain.pp [src/ui/umain.pp]', Links('  modified:   src/ui/umain.pp'));
  AssertEquals('file Makefile [Makefile]|file src [src]', Links('Makefile  src', True));
  AssertEquals('file a/src/x.pp [a/src/x.pp]|file b/src/x.pp [b/src/x.pp]',
    Links('--- a/src/x.pp +++ b/src/x.pp'));
  AssertEquals('file ~/kod/a.txt [~/kod/a.txt]', Links('cat ~/kod/a.txt.'));
  AssertEquals('file C:\Users\me\a.txt [C:\Users\me\a.txt]', Links('type C:\Users\me\a.txt'));
  AssertEquals('file räksmörgås.txt [räksmörgås.txt]', Links('"räksmörgås.txt"'));
  AssertEquals('', Links('... -- ::: ()'));
end;

procedure TTermLinksTest.TestPlaces;
begin
  AssertEquals('file src/a.pp 12 0 [src/a.pp:12]', Links('src/a.pp:12: begin'));
  AssertEquals('file src/a.pp 12 5 [src/a.pp:12:5]', Links('src/a.pp:12:5: error: x'));
  AssertEquals('file umain.pp 120 7 [umain.pp(120,7)]', Links('umain.pp(120,7) Error: Identifier'));
  AssertEquals('file a.c 3 0 [a.c(3)]', Links('a.c(3): warning'));
  AssertEquals('file tool.py 12 0 [tool.py]', Links('  File "tool.py", line 12, in main'));
  { A quoted name with a space: not its last word, which may be another
    file's name. }
  AssertEquals('', Links('  File "my tool.py", line 12, in main'));
  { Nor its first word, though that looks like a file's name. }
  AssertEquals('', Links('  File "tool.py helper.py", line 12, in main'));
  { Nor a word after a bracket or a quote in it: the whole field is
    passed over, from its opening quote. }
  AssertEquals('', Links('  File "[my tool.py", line 12, in main'));
  AssertEquals('no word', 0, Pos('[my]', Links('  File "[my", line 12, in main', True)));
  AssertEquals('', Links('  File "<stdin>", line 1, in <module>'));
  AssertEquals('', Links('  File "a''b.py", line 3'));
  { A quote in the name: nothing, not the part after it. }
  AssertEquals('', Links('  File "a"b.py", line 12, in main'));
  AssertEquals('file b.py 2 0 [b.py]', Links('  File "x and File "b.py", line 2'));
  AssertEquals('', Links('  File "", line 3'));
  { Two fields in a row, and a Windows path in one. }
  AssertEquals('file a.py 1 0 [a.py]|file b.py 2 0 [b.py]',
    Links('File "a.py", line 1 File "b.py", line 2'));
  AssertEquals('file C:\x\t.py 7 0 [C:\x\t.py]', Links('  File "C:\x\t.py", line 7'));
  { A quote with no `, line` after it is no field: the words in it are
    found as anywhere else. }
  AssertEquals('file a.py [a.py]', Links('File "a.py" is missing'));
  AssertEquals('file b.py [b.py]', Links('File "my b.py" is missing'));
  { A colon or a bracket with no number after it ends the name. }
  AssertEquals('file a.pp [a.pp]', Links('a.pp: no such file'));
  AssertEquals('file main [main]', Links('main()', True));
  AssertEquals('file a.pp [a.pp]|file x [x]', Links('a.pp(x)', True));
  AssertEquals('file C:\a\b.pp 4 0 [C:\a\b.pp:4]', Links('C:\a\b.pp:4'));
  { A number of more than 9 digits is no line, nor its start one. }
  AssertEquals('file x.pas [x.pas]|commit 12345678901 [12345678901]',
    Links('x.pas:12345678901'));
  AssertEquals('file x.pas 12 0 [x.pas:12]|commit 12345678901 [12345678901]',
    Links('x.pas:12:12345678901'));
  AssertEquals('file x.pas 123456789 0 [x.pas:123456789]', Links('x.pas:123456789'));
end;

procedure TTermLinksTest.TestCommits;
begin
  AssertEquals('commit 62a8e2d [62a8e2d]|file Add [Add]|file a [a]|file button [button]',
    Links('62a8e2d Add a button', True));
  AssertEquals('commit 62a8e2d0ff8b11dab287bf30368e105f9b6d0c95 ' +
    '[62a8e2d0ff8b11dab287bf30368e105f9b6d0c95]',
    Links('62a8e2d0ff8b11dab287bf30368e105f9b6d0c95'));
  { A whole id of a SHA-256 repository. }
  AssertEquals('commit 62a8e2d0ff8b11dab287bf30368e105f9b6d0c9562a8e2d0ff8b11dab287bf30 ' +
    '[62a8e2d0ff8b11dab287bf30368e105f9b6d0c9562a8e2d0ff8b11dab287bf30]',
    Links('62a8e2d0ff8b11dab287bf30368e105f9b6d0c9562a8e2d0ff8b11dab287bf30'));
  AssertEquals('commit a197f86 [a197f86]|commit 62a8e2d [62a8e2d]', Links('a197f86..62a8e2d'));
  AssertEquals('commit a197f86 [a197f86]|commit 62a8e2d [62a8e2d]', Links('a197f86...62a8e2d'));
  { Too short, a word of letters, and one with a line after it. }
  AssertEquals('file 62a8e2 [62a8e2]', Links('62a8e2', True));
  AssertEquals('file defaced [defaced]', Links('defaced', True));
  AssertEquals('file 1234567 3 0 [1234567:3]', Links('1234567:3'));
end;

procedure TTermLinksTest.TestLinkAt;
var
  Link: TGittanTermLink;
begin
  AssertTrue(TermLinkAt('x src/a.pp:12 y', 3, Link));
  AssertEquals('src/a.pp', Link.Target);
  AssertEquals(12, Link.Line);
  AssertTrue(TermLinkAt('x src/a.pp:12 y', 13, Link));
  AssertFalse(TermLinkAt('x src/a.pp:12 y', 2, Link));
  AssertFalse(TermLinkAt('x src/a.pp:12 y', 14, Link));
  AssertFalse(TermLinkAt('', 1, Link));
end;

{ An id standing alone may be a file's name when it names no commit;
  the halves of a range are commits only, and a name with a line is a
  file. }
procedure TTermLinksTest.TestCommitFallback;
var
  Found: TGittanTermLinks;
  Link: TGittanTermLink;
begin
  AssertTrue(TermLinkAt('deadbee1', 1, Link));
  AssertTrue(Link.Kind = tlCommit);
  AssertTrue(Link.Fallback = tlFile);
  AssertEquals('deadbee1', Link.Target);
  Found := FindTermLinks('a197f86..62a8e2d');
  AssertEquals(2, Length(Found));
  AssertTrue(Found[0].Kind = tlCommit);
  AssertTrue(Found[0].Fallback = tlNone);
  AssertTrue(Found[1].Kind = tlCommit);
  AssertTrue(Found[1].Fallback = tlNone);
  AssertTrue(TermLinkAt('deadbee1:3', 1, Link));
  AssertTrue(Link.Kind = tlFile);
  AssertTrue(Link.Fallback = tlNone);
  AssertEquals('deadbee1', Link.Target);
  AssertEquals(3, Link.Line);
  AssertTrue(TermLinkAt('see https://x.org', 6, Link));
  AssertTrue(Link.Fallback = tlNone);
end;

initialization
  RegisterTest(TTermLinksTest);
end.
