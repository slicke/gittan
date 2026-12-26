unit testreviews;

{** Tests of gittan.reviews: the review threads of a pull request as
  gittan.github reads them from GitHub's answer, the mapping of a line
  through a diff and the age of a comment. The fetch itself is not
  tested; it needs the network. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DateUtils, fpcunit, testregistry, gittan.reviews, gittan.github;

type
  TReviewsTest = class(TTestCase)
  private
    function IsFile(const APath: string): boolean;
  published
    procedure TestParseThreads;
    procedure TestParsePages;
    procedure TestParseNotAnAnswer;
    procedure TestParseNotes;
    procedure TestMapLineWithoutDiff;
    procedure TestMapLineShifted;
    procedure TestMapLineChanged;
    procedure TestMapLineRemoved;
    procedure TestReviewAge;
    procedure TestAuthorTile;
    procedure TestRelativeAge;
    procedure TestCommentMarkdown;
    procedure TestCommentMarkdownCode;
    procedure TestCommentParts;
    procedure TestCommentBadge;
    procedure TestCommentImages;
    procedure TestSplitQuotes;
    procedure TestQuotedCode;
    procedure TestQuoteInList;
    procedure TestLinkDefinitions;
    procedure TestLinkFilePaths;
    procedure TestLinkFilePathsLeftAlone;
    procedure TestTameMarkdown;
    procedure TestCommentBreaks;
    procedure TestFileOfLink;
  end;

implementation

const
  Answer =
    '{"data":{"repository":{"pullRequest":{"headRefOid":"abc123","reviewThreads":{' +
    '"pageInfo":{"hasNextPage":true,"endCursor":"Y3Vy"},"nodes":[' +
    '{"isResolved":false,"isOutdated":false,"path":"src/a.pas","line":12,"startLine":10,' +
    '"originalLine":11,"diffSide":"RIGHT","subjectType":"LINE","comments":{"nodes":[' +
    '{"author":{"login":"alice"},"body":"Why not\r\nhere?","createdAt":"2026-10-01T08:30:00Z",' +
    '"url":"https://github.com/o/r/pull/3#discussion_r1"},' +
    '{"author":null,"body":"Fixed.","createdAt":"2026-10-02T08:30:00Z","url":""}]}},' +
    '{"isResolved":true,"isOutdated":true,"path":"b.pas","line":null,"startLine":null,' +
    '"originalLine":4,"diffSide":"LEFT","subjectType":"LINE","comments":{"nodes":[' +
    '{"author":{"login":"bob"},"body":"Gone","createdAt":"2026-10-03T00:00:00Z","url":""}]}},' +
    '{"isResolved":false,"isOutdated":false,"path":"c.pas","line":null,"startLine":null,' +
    '"originalLine":null,"diffSide":"RIGHT","subjectType":"FILE","comments":{"nodes":[' +
    '{"author":{"login":"carol"},"body":"Whole file","createdAt":"","url":""}]}},' +
    '{"isResolved":false,"isOutdated":false,"path":"d.pas","line":1,"diffSide":"RIGHT",' +
    '"comments":{"nodes":[]}}' +
    ']}}}}}';

procedure TReviewsTest.TestParseThreads;
var
  T: TGittanReviewThreads;
  Head, Cursor: string;
  HasNext, Cut: boolean;
begin
  T := nil;
  AssertTrue(ParseReviewThreads(Answer, T, Head, HasNext, Cursor));
  AssertEquals('abc123', Head);
  AssertTrue(HasNext);
  AssertEquals('Y3Vy', Cursor);
  AssertEquals('a thread without comments is left out', 3, Length(T));
  AssertEquals('src/a.pas', T[0].Path);
  AssertEquals(12, T[0].Line);
  AssertEquals(10, T[0].StartLine);
  AssertEquals(11, T[0].OriginalLine);
  AssertFalse(T[0].LeftSide);
  AssertFalse(T[0].Resolved);
  AssertEquals(2, Length(T[0].Comments));
  AssertEquals('alice', T[0].Comments[0].Author);
  AssertEquals('Why not'#10'here?', T[0].Comments[0].Body);
  AssertEquals('https://github.com/o/r/pull/3#discussion_r1', T[0].Comments[0].Url);
  AssertEquals(EncodeDateTime(2026, 10, 1, 8, 30, 0, 0), T[0].Comments[0].Created);
  AssertEquals('a deleted account', 'ghost', T[0].Comments[1].Author);
  AssertEquals(0, T[1].Line);
  AssertEquals(4, T[1].OriginalLine);
  AssertTrue(T[1].LeftSide);
  AssertTrue(T[1].Resolved);
  AssertTrue(T[1].Outdated);
  AssertTrue(T[2].OnFile);
  AssertEquals(0.0, T[2].Comments[0].Created);
  AssertEquals(2, OpenThreads(T));
  { totalCount past the replies read marks the answer cut. }
  T := nil;
  Cut := False;
  AssertTrue(ParseReviewThreads(Answer, T, Head, HasNext, Cursor, Cut));
  AssertFalse('no totalCount, not cut', Cut);
  T := nil;
  AssertTrue(ParseReviewThreads(StringReplace(Answer, '"comments":{"nodes":[{"author":{"login":"bob"}',
    '"comments":{"totalCount":150,"nodes":[{"author":{"login":"bob"}', []), T, Head, HasNext,
    Cursor, Cut));
  AssertTrue('more replies than read', Cut);
end;

procedure TReviewsTest.TestParsePages;
var
  T: TGittanReviewThreads;
  Head, Cursor: string;
  HasNext: boolean;
begin
  T := nil;
  AssertTrue(ParseReviewThreads(Answer, T, Head, HasNext, Cursor));
  AssertTrue(ParseReviewThreads(StringReplace(Answer, '"hasNextPage":true',
    '"hasNextPage":false', []), T, Head, HasNext, Cursor));
  AssertEquals('a page adds to the threads', 6, Length(T));
  AssertFalse(HasNext);
end;

procedure TReviewsTest.TestParseNotAnAnswer;
var
  T: TGittanReviewThreads;
  Head, Cursor: string;
  HasNext: boolean;
begin
  T := nil;
  AssertFalse(ParseReviewThreads('not json', T, Head, HasNext, Cursor));
  AssertFalse(ParseReviewThreads('{"data":{"repository":{"pullRequest":null}}}',
    T, Head, HasNext, Cursor));
  AssertFalse(ParseReviewThreads('{"errors":[{"message":"x"}]}', T, Head, HasNext, Cursor));
  AssertEquals(0, Length(T));
end;

const
  NotesAnswer =
    '{"data":{"repository":{"pullRequest":{"headRefOid":"abc123",' +
    '"reviews":{"nodes":[' +
    '{"state":"COMMENTED","body":"","author":{"login":"alice"},' +
    '"submittedAt":"2026-10-01T09:00:00Z","url":"r1"},' +
    '{"state":"CHANGES_REQUESTED","body":"Please fix\r\nthis.","author":{"login":"bob"},' +
    '"submittedAt":"2026-10-02T09:00:00Z","url":"r2"},' +
    '{"state":"PENDING","body":"Draft","author":{"login":"bob"},"submittedAt":null,"url":"r3"},' +
    '{"state":"APPROVED","body":"","author":null,"submittedAt":"2026-10-04T09:00:00Z","url":"r4"}]},' +
    '"comments":{"nodes":[' +
    '{"author":{"login":"carol"},"body":"Looks big.","createdAt":"2026-10-03T09:00:00Z","url":"c1"},' +
    '{"author":{"login":"carol"},"body":"  ","createdAt":"2026-10-03T10:00:00Z","url":"c2"},' +
    '{"author":{"login":"dave"},"body":"First!","createdAt":"2026-09-30T09:00:00Z","url":"c3"}]},' +
    '"reviewThreads":{"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[]}}}}}';

procedure TReviewsTest.TestParseNotes;
var
  N: TGittanPullNotes;
begin
  AssertTrue(ParsePullNotes(NotesAnswer, N));
  AssertEquals('empty comments, line-only and pending reviews are left out', 4, Length(N));
  AssertEquals('oldest first', 'c3', N[0].Url);
  AssertTrue(N[0].Kind = pnComment);
  AssertEquals('r2', N[1].Url);
  AssertTrue(N[1].Kind = pnChangesRequested);
  AssertEquals('bob', N[1].Author);
  AssertEquals('Please fix'#10'this.', N[1].Body);
  AssertEquals(EncodeDateTime(2026, 10, 2, 9, 0, 0, 0), N[1].Created);
  AssertEquals('c1', N[2].Url);
  AssertEquals('an approval without text is kept', 'r4', N[3].Url);
  AssertTrue(N[3].Kind = pnApproved);
  AssertEquals('ghost', N[3].Author);
  AssertTrue('threads alone have no notes', ParsePullNotes(Answer, N));
  AssertEquals(0, Length(N));
  AssertFalse(ParsePullNotes('not json', N));
end;

procedure TReviewsTest.TestMapLineWithoutDiff;
begin
  AssertEquals(7, MapLine('', 7));
  AssertEquals('a binary one has no lines', 0, MapLine('diff --git a/f b/f'#10'index 1..2 100644'#10 +
    'Binary files a/f and b/f differ'#10, 7));
  AssertEquals('a line that says so', 7, MapLine('@@ -9 +9 @@'#10'-Binary files a and b differ'#10'+x'#10, 7));
end;

const
  { Two lines added after line 3, line 10 replaced by three, lines 20
    and 21 removed. }
  Diff =
    'diff --git a/f b/f'#10'index 1..2 100644'#10'--- a/f'#10'+++ b/f'#10 +
    '@@ -3,0 +4,2 @@ x'#10'+a'#10'+b'#10 +
    '@@ -10 +12,3 @@ y'#10'-old'#10'+n1'#10'+n2'#10'+n3'#10 +
    '@@ -20,2 +23,0 @@ z'#10'-r1'#10'-r2'#10;

procedure TReviewsTest.TestMapLineShifted;
begin
  AssertEquals('above every change', 3, MapLine(Diff, 3));
  AssertEquals('below the insertion', 6, MapLine(Diff, 4));
  AssertEquals(11, MapLine(Diff, 9));
  AssertEquals('below the replacement', 15, MapLine(Diff, 11));
  AssertEquals(23, MapLine(Diff, 19));
  AssertEquals('below the removal', 24, MapLine(Diff, 22));
end;

procedure TReviewsTest.TestMapLineChanged;
begin
  AssertEquals('a replaced line goes to the first new one', 12, MapLine(Diff, 10));
end;

procedure TReviewsTest.TestMapLineRemoved;
begin
  AssertEquals('a removed line goes to the line before the removal', 23, MapLine(Diff, 20));
  AssertEquals(23, MapLine(Diff, 21));
  AssertEquals(1, MapLine('@@ -1 +0,0 @@'#10'-x'#10, 1));
end;

procedure TReviewsTest.TestAuthorTile;
var
  Bot: boolean;
begin
  AssertEquals('ada', AuthorName('ada', Bot));
  AssertFalse(Bot);
  AssertEquals('coderabbitai', AuthorName('coderabbitai[bot]', Bot));
  AssertTrue(Bot);
  AssertEquals('[bot]', AuthorName('[bot]', Bot));
  AssertFalse(Bot);
  AssertEquals('A', AuthorInitial('ada'));
  AssertEquals('S', AuthorInitial('-sam'));
  AssertEquals('7', AuthorInitial('7up'));
  AssertEquals('ö', AuthorInitial('örjan'));
  AssertEquals('?', AuthorInitial(''));
  AssertEquals('?', AuthorInitial('--'));
  AssertEquals(AuthorColorIndex('Ada', 8), AuthorColorIndex('ada', 8));
  AssertTrue(AuthorColorIndex('ada', 8) in [0..7]);
  AssertTrue(AuthorColorIndex('ada', 8) <> AuthorColorIndex('adb', 8));
  AssertEquals(0, AuthorColorIndex('ada', 0));
end;

procedure TReviewsTest.TestReviewAge;
var
  Now_: TDateTime;
begin
  Now_ := EncodeDateTime(2026, 10, 15, 12, 0, 0, 0);
  AssertEquals('', ReviewAge(0, Now_));
  AssertEquals('just now', ReviewAge(IncSecond(Now_, -20), Now_));
  AssertEquals('1 minute ago', ReviewAge(IncMinute(Now_, -1), Now_));
  AssertEquals('5 minutes ago', ReviewAge(IncMinute(Now_, -5), Now_));
  AssertEquals('3 hours ago', ReviewAge(IncHour(Now_, -3), Now_));
  AssertEquals('yesterday', ReviewAge(IncHour(Now_, -30), Now_));
  AssertEquals('4 days ago', ReviewAge(IncDay(Now_, -4), Now_));
  AssertEquals('2026-08-01', ReviewAge(EncodeDateTime(2026, 8, 1, 0, 0, 0, 0), Now_));
end;

procedure TReviewsTest.TestRelativeAge;
var
  Now_: TDateTime;
begin
  Now_ := EncodeDateTime(2026, 10, 15, 12, 0, 0, 0);
  AssertEquals('', RelativeAge(0, Now_));
  AssertEquals('3 hours ago', RelativeAge(IncHour(Now_, -3), Now_));
  AssertEquals('4 days ago', RelativeAge(IncDay(Now_, -4), Now_));
  AssertEquals('1 month ago', RelativeAge(IncDay(Now_, -45), Now_));
  AssertEquals('3 months ago', RelativeAge(IncDay(Now_, -100), Now_));
  AssertEquals('1 year ago', RelativeAge(IncDay(Now_, -400), Now_));
  AssertEquals('12 years ago', RelativeAge(EncodeDateTime(2014, 7, 10, 0, 0, 0, 0), Now_));
end;

procedure TReviewsTest.TestCommentMarkdown;
const
  NL = LineEnding;
begin
  AssertEquals('plain Markdown as it is', '**Bug**: off by one.' + NL + NL + 'Use `<=`.',
    CommentMarkdown('**Bug**: off by one.'#10#10'Use `<=`.'));
  AssertEquals('comments go', 'Before' + NL + NL + 'after',
    CommentMarkdown('Before'#10'<!-- fingerprinting:abc'#10'more -->'#10#10'after<!-- x -->'));
  AssertEquals('a details block folds to its summary',
    'Intro' + NL + NL + '▸ 🤖 Prompt for AI Agents' + NL + NL + 'Outro',
    CommentMarkdown('Intro'#10'<details>'#10'<summary>🤖 Prompt for AI Agents</summary>'#10#10 +
    'Inside'#10'<details><summary>Nested</summary>Deeper</details>'#10'```'#10'</details>'#10'```'#10 +
    '</details>'#10'Outro'));
  AssertEquals('a details block without summary', '▸ Details',
    CommentMarkdown('<details>Hidden</details>'));
  AssertEquals('one left open', 'A' + NL + NL + '▸ Open',
    CommentMarkdown('A'#10'<details><summary>Open</summary>'#10'never closed'));
  AssertEquals('img and a', 'See [the docs](https://x.y/d) logo',
    CommentMarkdown('See <a href="https://x.y/d">the docs</a> <img src="l.png" alt="logo"/>'));
  AssertEquals('block tags break lines', 'One' + NL + NL + 'Two' + NL + NL + '- three',
    CommentMarkdown('<p>One</p><div>Two<ul><li>three</li></ul></div>'));
  AssertEquals('headings are bold', '**Summary by CodeRabbit**' + NL + NL + '**Walk** x' + NL + '#hashtag',
    CommentMarkdown('## Summary by CodeRabbit ##'#10#10'**Walk** x'#10'#hashtag'));
  AssertEquals('other tags are left', 'Vec<T> and <b>bold</b><br> a < b',
    CommentMarkdown('Vec<T> and <b>bold</b><br/> a < b'));
end;

procedure TReviewsTest.TestCommentMarkdownCode;
const
  NL = LineEnding;
begin
  AssertEquals('a fence keeps its tags and blank lines',
    '```html' + NL + '<p>x</p>' + NL + NL + NL + '<!-- y -->' + NL + '```',
    CommentMarkdown('```html'#10'<p>x</p>'#10#10#10'<!-- y -->'#10'```'));
  AssertEquals('a heading in a fence stays', '```' + NL + '# not a heading' + NL + '```',
    CommentMarkdown('```'#10'# not a heading'#10'```'));
  AssertEquals('a code span too', 'Write `<details>` here',
    CommentMarkdown('Write `<details>` here'));
  AssertEquals('a suggestion stays', '```suggestion' + NL + 'x := 1;' + NL + '```',
    CommentMarkdown('```suggestion'#10'x := 1;'#10'```'));
end;

{ An image of the web is a link to it; one in a link, a badge and one
  that is not of the web are their text. }
procedure TReviewsTest.TestCommentImages;
var
  Many: string;
  Start: QWord;
begin
  AssertEquals('as GitHub pastes one', 'See [Shot](https://x.y/a) here',
    CommentMarkdown('See <img width="900" alt="Shot" src="https://x.y/a" /> here'));
  AssertEquals('Markdown', 'See [Shot](https://x.y/a.png) here',
    CommentMarkdown('See ![Shot](https://x.y/a.png) here'));
  AssertEquals('two on a line', '[a](https://x.y/a) [b](https://x.y/b)',
    CommentMarkdown('![a](https://x.y/a) ![b](https://x.y/b)'));
  AssertEquals('without an alt text', '[Image](https://x.y/a.png)',
    CommentMarkdown('![](https://x.y/a.png)'));
  AssertEquals('brackets and blanks', '[a \[1\]](<https://x.y/a (1).png>)',
    CommentMarkdown('<img alt="a [1]" src="https://x.y/a (1).png">'));
  AssertEquals('in a Markdown link', '[![b](https://x.y/b)](https://x.y)',
    CommentMarkdown('[![b](https://x.y/b)](https://x.y)'));
  AssertEquals('in an HTML link', '[b](https://x.y)',
    CommentMarkdown('<a href="https://x.y"><img alt="b" src="https://x.y/b"></a>'));
  AssertEquals('a badge', 'A Major ', CommentMarkdown('A <sub><img alt="Major" src="https://x.y/b"></sub> x')
    .Substring(0, 8));
  AssertEquals('not of the web', 'l ![l](docs/l.png)',
    CommentMarkdown('<img alt="l" src="docs/l.png"> ![l](docs/l.png)'));
  AssertEquals('an HTML one in a Markdown link', '[CI](https://x.y/actions)',
    CommentMarkdown('[<img alt="CI" src="https://x.y/ci.png">](https://x.y/actions)'));
  AssertEquals('one the line does not end, and one it does',
    '![x \] [a](https://x.y/a)', CommentMarkdown('![x \] ![a](https://x.y/a)'));
  AssertEquals('in a link with brackets of its own',
    '[outer [inner] ![shot](https://x.y/i)](https://x.y/page)',
    CommentMarkdown('[outer [inner] ![shot](https://x.y/i)](https://x.y/page)'));
  AssertEquals('after brackets', '[x] [shot](https://x.y/i)',
    CommentMarkdown('[x] ![shot](https://x.y/i)'));
  { Read once, however many begin and none ends. }
  Many := StringReplace(StringOfChar('!', 100000), '!', '![', [rfReplaceAll]);
  Start := GetTickCount64;
  AssertEquals(Many, CommentMarkdown(Many));
  AssertTrue('in time', GetTickCount64 - Start < 5000);
  AssertEquals('no image, and a link after it', '![literal] and [docs](https://x.y/docs)',
    CommentMarkdown('![literal] and [docs](https://x.y/docs)'));
  AssertEquals('brackets in the label', '[a \[b\]](https://x.y/a)',
    StringReplace(CommentMarkdown('![a [b]](https://x.y/a)'), 'a [b]', 'a \[b\]', []));
  AssertEquals('in code', '`![a](https://x.y/a)`', CommentMarkdown('`![a](https://x.y/a)`'));
end;

{ A badge is text of the size around it, without the blanks before it; a
  <sub> of its own stays. }
procedure TReviewsTest.TestCommentBadge;
var
  P: TGittanCommentParts;
begin
  P := CommentParts('<details>'#10'<summary>&nbsp;&nbsp;<sub><picture><source media="x" srcset="y">' +
    '<img alt="Major" src="z"></picture></sub> · Why</summary>'#10#10'H<sub>2</sub>O'#10'</details>');
  AssertEquals(2, Length(P));
  AssertEquals('Major  · Why', P[0].Text);
  AssertEquals('H<sub>2</sub>O', P[1].Text);
  AssertEquals('blanks before the first word', 'Go',
    CommentMarkdown('<picture><img alt="Go"></picture>'));
  AssertEquals('in a <sup>', 'Checks: Passed  3',
    CommentMarkdown('Checks: <sup><picture><img alt="Passed"></picture></sup> 3'));
  AssertEquals('a picture without a text in bold', '**Minor** · **Quick** win',
    CommentMarkdown('**<picture><img src="x" alt=""></picture> Minor** · **Quick** win'));
  AssertEquals('nor in a link', '[Go ](https://x.y)',
    CommentMarkdown('<a href="https://x.y"><picture><img alt="Go"></picture></a>'));
  AssertEquals('a heading in a quote', '> **Paused**' + LineEnding + '> text',
    CommentMarkdown('> ## Paused'#10'> text'));
end;

procedure TReviewsTest.TestSplitQuotes;
var
  P: TGittanCommentParts;
begin
  P := SplitQuotes(CommentParts('Before'#10'> [!WARNING]'#10'> ## Paused'#10'>'#10'> It is'#10'lazy'#10#10 +
    'Between'#10#10'> said'#10'> > nested'#10'- after'#10#10'```'#10'> code'#10'```'));
  AssertEquals(5, Length(P));
  AssertEquals('Before', P[0].Text);
  AssertTrue(P[0].Quote = qkNone);
  AssertTrue(P[1].Quote = qkWarning);
  AssertEquals('**Paused**' + LineEnding + LineEnding + 'It is' + LineEnding + 'lazy', P[1].Text);
  AssertEquals('Between', P[2].Text);
  AssertTrue(P[3].Quote = qkPlain);
  AssertEquals('said' + LineEnding + '> nested', P[3].Text);
  AssertTrue(P[4].Quote = qkNone);
  AssertEquals('- after' + LineEnding + LineEnding + '```' + LineEnding + '> code' + LineEnding +
    '```', P[4].Text);
  P := SplitQuotes(CommentParts('> a'#10'<details><summary>S</summary>'#10'> b'#10'</details>'));
  AssertEquals(3, Length(P));
  AssertTrue(P[1].Kind = cpDetails);
  AssertTrue(P[2].Quote = qkPlain);
  AssertEquals(1, P[2].Depth);
  P := SplitQuotes(CommentParts('> Returned'#10'-'#9'x'));
  AssertEquals('an item set in by a tab ends it', 2, Length(P));
  AssertEquals('Returned', P[0].Text);
  AssertTrue(P[1].Quote = qkNone);
  P := SplitQuotes(CommentParts('> Returned'#10'- '));
  AssertEquals('one without text does not', 1, Length(P));
end;

{ Code in a quote is left as it is, and a fence closes only with nothing
  after it. }
procedure TReviewsTest.TestQuotedCode;
var
  S: string;
  P: TGittanCommentParts;
begin
  AssertEquals('> ```' + LineEnding + '> # literal <div>' + LineEnding + '> ```' + LineEnding +
    '> **Heading**',
    CommentMarkdown('> ```'#10'> # literal <div>'#10'> ```'#10'> # Heading'));
  AssertEquals('ends with the quote', '> ```' + LineEnding + '> # a' + LineEnding + '**b**',
    CommentMarkdown('> ```'#10'> # a'#10'# b'));
  P := SplitQuotes(CommentParts('> # Heading'#10'Outside'));
  AssertEquals('a heading ends the quote', 2, Length(P));
  AssertEquals('**Heading**', P[0].Text);
  AssertTrue(P[1].Quote = qkNone);
  AssertEquals('Outside', P[1].Text);
  AssertEquals('C# keeps its hash', '> **C#**', CommentMarkdown('> # C#'));
  AssertEquals('in an item of the quote', '> - item'#10'>'#10'>   **Heading**'#10'>'#10'>   goes on',
    StringReplace(CommentMarkdown('> - item'#10'>'#10'>   ## Heading'#10'>'#10'>   goes on'),
    LineEnding, #10, [rfReplaceAll]));
  AssertEquals('and in one of no quote', '- item'#10#10'  **Heading**'#10#10'  goes on',
    StringReplace(CommentMarkdown('- item'#10#10'  ## Heading'#10#10'  goes on'),
    LineEnding, #10, [rfReplaceAll]));
  AssertEquals('code in a quote in an item', '- > ```'#10'  > # literal'#10'  > ```'#10'  > **H**',
    StringReplace(CommentMarkdown('- > ```'#10'  > # literal'#10'  > ```'#10'  > # H'),
    LineEnding, #10, [rfReplaceAll]));
  AssertEquals('which ends with the quote', '- > ```'#10'  > # literal'#10#10'**H**',
    StringReplace(CommentMarkdown('- > ```'#10'  > # literal'#10#10'# H'),
    LineEnding, #10, [rfReplaceAll]));
  AssertEquals('in an item in a quote in one', '1. > - ~~~'#10'   >   # literal'#10'   >   ~~~',
    StringReplace(CommentMarkdown('1. > - ~~~'#10'   >   # literal'#10'   >   ~~~'),
    LineEnding, #10, [rfReplaceAll]));
  AssertEquals('code set in by a tab', #9'```'#10#9'<details>literal</details>'#10#9'```',
    StringReplace(CommentMarkdown(#9'```'#10#9'<details>literal</details>'#10#9'```'),
    LineEnding, #10, [rfReplaceAll]));
  AssertEquals('and in an item', '- a'#10#10'      <br/><b>',
    StringReplace(CommentMarkdown('- a'#10#10'      <br/><b>'), LineEnding, #10, [rfReplaceAll]));
  AssertEquals('a paragraph goes on', 'text'#10'    [a](u)',
    StringReplace(CommentMarkdown('text'#10'    <a href="u">a</a>'), LineEnding, #10, [rfReplaceAll]));
  AssertEquals('a span of three', '```a`<details>literal</details>```',
    CommentMarkdown('```a`<details>literal</details>```'));
  AssertEquals('two that end nowhere', '``a [b](u)', CommentMarkdown('``a <a href="u">b</a>'));
  AssertEquals('closing ones go', '**Heading**', CommentMarkdown('# Heading ###'));
  AssertEquals('a tab is code', #9'print(1)', CommentMarkdown(#9'print(1)'));
  P := SplitQuotes(CommentParts('>     literal'#10'Outside'));
  AssertEquals('code goes on no paragraph', 2, Length(P));
  AssertEquals('Outside', P[1].Text);
  P := SplitQuotes(CommentParts('> paragraph'#10#10'>     literal'#10'Outside'));
  AssertEquals('nor on the paragraph of a quote before', 'Outside', P[High(P)].Text);
  AssertTrue(P[High(P)].Quote = qkNone);
  P := SplitQuotes(CommentParts('> Returned'#10'404 Not Found'#10'1. a list'));
  AssertEquals('a number goes on', 2, Length(P));
  AssertEquals('Returned' + LineEnding + '404 Not Found', P[0].Text);
  AssertEquals('1. a list', P[1].Text);
  P := SplitQuotes(CommentParts('> Returned'#10'    # retry'));
  AssertEquals('a marker set in by four goes on', 1, Length(P));
  AssertTrue(P[0].Quote = qkPlain);
  P := SplitQuotes(CommentParts('> Returned'#10'>     # retry'#10'404 Not Found'));
  AssertEquals('one in the quote set in by four does too', 1, Length(P));
  P := SplitQuotes(CommentParts('> Returned'#10'> # retry'#10'404 Not Found'));
  AssertEquals('a heading in the quote does not', 2, Length(P));
  P := SplitQuotes(CommentParts('> Returned'#10'# retry'));
  AssertEquals('one not set in is a heading', 2, Length(P));
  P := SplitQuotes(CommentParts('> Returned'#10'| pending'));
  AssertEquals('a | without a table goes on', 1, Length(P));
  AssertTrue(P[0].Quote = qkPlain);
  P := SplitQuotes(CommentParts('> Returned'#10'| a | b |'#10'| - | - |'));
  AssertEquals('a table ends it', 2, Length(P));
  AssertTrue(P[1].Quote = qkNone);
  P := SplitQuotes(CommentParts('> [!WARNING]'#10'> > # Heading'#10'> Warning text'));
  AssertEquals('a quote in an alert ends in it', 1, Length(P));
  AssertTrue(P[0].Quote = qkWarning);
  AssertEquals('> **Heading**' + LineEnding + LineEnding + 'Warning text', P[0].Text);
  P := SplitQuotes(CommentParts('> [!WARNING]'#10'> > quoted'#10'> # Heading'));
  AssertEquals('a heading after one too', 1, Length(P));
  AssertTrue(P[0].Quote = qkWarning);
  AssertEquals('> quoted' + LineEnding + LineEnding + '**Heading**', P[0].Text);
  P := SplitQuotes(CommentParts('> ```'#10'> a'#10'after'));
  AssertEquals(2, Length(P));
  AssertEquals('```' + LineEnding + 'a', P[0].Text);
  AssertEquals('after', P[1].Text);
  P := SplitQuotes(CommentParts('```text'#10'```not-a-close'#10'> literal'#10'```'#10'> quoted'));
  AssertEquals(2, Length(P));
  AssertTrue(P[0].Quote = qkNone);
  AssertEquals('```text' + LineEnding + '```not-a-close' + LineEnding + '> literal' + LineEnding +
    '```', P[0].Text);
  AssertTrue(P[1].Quote = qkPlain);
  { A tab indents as four blanks: code, not a quote nor a fence. }
  P := SplitQuotes(CommentParts(#9'> literal'));
  AssertEquals(1, Length(P));
  AssertTrue(P[0].Quote = qkNone);
  { A fence after an item's marker: the one that closes it opens none,
    and what the next has in it is code. }
  S := '- ```'#10'  x'#10'  ```'#10'```'#10'> # literal'#10'```';
  AssertEquals('a fence in an item', StringReplace(S, #10, LineEnding, [rfReplaceAll]),
    CommentMarkdown(S));
  AssertEquals(1, Length(SplitQuotes(CommentParts(S))));
  S := '10. a'#10#10'    ```'#10'    # literal'#10'    ```'#10'# Heading';
  AssertEquals('set in as its text', StringReplace(StringReplace(S, '# Heading', '**Heading**', []),
    #10, LineEnding, [rfReplaceAll]), CommentMarkdown(S));
  AssertEquals('in a quote and two lists', '> - 1. ~~~' + LineEnding + '>      # literal' + LineEnding +
    '>      ~~~' + LineEnding + '> **Heading**',
    CommentMarkdown('> - 1. ~~~'#10'>      # literal'#10'>      ~~~'#10'> # Heading'));
  AssertEquals('ends with the item', '- ```' + LineEnding + '  x' + LineEnding + '**Heading**',
    CommentMarkdown('- ```'#10'  x'#10'# Heading'));
  AssertEquals('a code span opens none', '- ```x``` y' + LineEnding + LineEnding + '**Heading**',
    CommentMarkdown('- ```x``` y'#10#10'# Heading'));
  P := SplitQuotes(CommentParts('- ```'#10'  x'#10'  ```'#10'  > of the item'#10#10'> quoted'));
  AssertEquals('a quote after the code in an item', 2, Length(P));
  AssertEquals('quoted', P[1].Text);
  P := SplitQuotes(CommentParts(#9'```'#10'> quoted'));
  AssertEquals('no fence', 2, Length(P));
  AssertTrue(P[1].Quote = qkPlain);
  P := SplitQuotes(CommentParts('- item'#10'* * *'#10'  > quoted'));
  AssertEquals('a rule ends the list', 2, Length(P));
  AssertTrue('the quote is one', P[1].Quote = qkPlain);
  P := SplitQuotes(CommentParts('* * *'#10'  > quoted'));
  AssertEquals('a rule is no item', 2, Length(P));
  AssertTrue(P[1].Quote = qkPlain);
  P := SplitQuotes(CommentParts('  - item'#10#10'  > quoted'));
  AssertEquals('the first line set in', 2, Length(P));
  AssertTrue(P[1].Quote = qkPlain);
  P := SplitQuotes(CommentParts('- '#9'item'#10#10'  > quoted'));
  AssertEquals('a tab after the mark', 2, Length(P));
  AssertTrue(P[1].Quote = qkPlain);
  P := SplitQuotes(CommentParts('-   item'#10#10'  > quoted'));
  AssertEquals('as blanks', 2, Length(P));
  AssertTrue(P[1].Quote = qkPlain);
  P := SplitQuotes(CommentParts('- item'#10#10'  > in the item'));
  AssertEquals('still in the item', 1, Length(P));
  P := SplitQuotes(CommentParts('> ---'#10'Outside'));
  AssertEquals('a rule ends the paragraph', 2, Length(P));
  AssertTrue(P[1].Quote = qkNone);
  P := SplitQuotes(CommentParts('> > ---'#10'Outside'));
  AssertEquals('one in a quote in it too', 2, Length(P));
  P := SplitQuotes(CommentParts('> text'#10'> >     code'#10'Outside'));
  AssertEquals('and code', 2, Length(P));
  P := SplitQuotes(CommentParts('> - ---'#10'Outside'));
  AssertEquals('and a rule after an item''s marker', 2, Length(P));
  P := SplitQuotes(CommentParts('> > text'#10'goes on'));
  AssertEquals('a paragraph there goes on', 1, Length(P));
  P := SplitQuotes(CommentParts('> - text'#10'goes on'));
  AssertEquals('and an item''s', 1, Length(P));
  { A tab after ">" goes to the next of four columns, of which the ">"
    and its blank take two: what follows is set in by two, no code. }
  AssertEquals('a heading', '> **literal**', CommentMarkdown('>  '#9'# literal'));
  { Code after a heading stays code, after the bold text too. }
  AssertEquals('code after', '> **Heading**'#10'>'#10'>     literal',
    StringReplace(CommentMarkdown('> # Heading'#10'>     literal'), LineEnding, #10, [rfReplaceAll]));
  AssertEquals('text after', '> **Heading**'#10'> text',
    StringReplace(CommentMarkdown('> # Heading'#10'> text'), LineEnding, #10, [rfReplaceAll]));
  { The tab grows to more than it was: the ">" stays all the same. }
  AssertEquals('a tab alone', '> **Heading**', CommentMarkdown('>'#9'# Heading'));
  P := SplitQuotes(CommentParts('>'#9'# Heading'));
  AssertEquals(1, Length(P));
  AssertTrue('still a quote', P[0].Quote = qkPlain);
  { Set in by four in the quote, the marker is code. }
  P := SplitQuotes(CommentParts('>     [!WARNING]'#10'>     example'));
  AssertEquals(1, Length(P));
  AssertTrue('code is no alert', P[0].Quote = qkPlain);
  AssertTrue(Pos('[!WARNING]', P[0].Text) > 0);
  P := SplitQuotes(CommentParts('> [!WARNING]'#10'> example'));
  AssertTrue('an alert', P[0].Quote = qkWarning);
  P := SplitQuotes(CommentParts('>'#9'Returned'#10'404 Not Found'));
  AssertEquals('a tab after the mark', 1, Length(P));
  AssertTrue(P[0].Quote = qkPlain);
  AssertEquals('as with blanks', SplitQuotes(CommentParts('>   Returned'#10'404 Not Found'))[0].Text,
    P[0].Text);
  AssertEquals('code after a tab and more', 2, Length(SplitQuotes(CommentParts(
    '>'#9'    code'#10'after'))));
end;

{ A quote in a list's item stays with the list; one after the list does
  not. }
procedure TReviewsTest.TestQuoteInList;
var
  P: TGittanCommentParts;
  List: string;
begin
  List := '- item'#10#10'  > quoted'#10#10'  continuation';
  P := SplitQuotes(CommentParts(List));
  AssertEquals(1, Length(P));
  AssertEquals(StringReplace(List, #10, LineEnding, [rfReplaceAll]), P[0].Text);
  P := SplitQuotes(CommentParts('1. item'#10'   > quoted'#10'> out'));
  AssertEquals(2, Length(P));
  AssertEquals('out', P[1].Text);
  P := SplitQuotes(CommentParts('- item'#10#10'text'#10#10'  > out'));
  AssertEquals(2, Length(P));
  AssertTrue(P[1].Quote = qkPlain);
end;

{ The definitions of the whole text, quoted or not, not those in code. }
procedure TReviewsTest.TestLinkDefinitions;
begin
  AssertEquals('[a]: https://a.example' + LineEnding + '[b]: https://b.example' + LineEnding,
    LinkDefinitions(SplitQuotes(CommentParts('See [a] and [b].'#10#10'> quoted [a]'#10#10 +
    '[a]: https://a.example'#10'> [b]: https://b.example'#10#10'```'#10'[c]: https://c.example'#10 +
    '```'#10'[^1]: a footnote'))));
  AssertEquals('none in code', '', LinkDefinitions(CommentParts(#9'[a]: https://a.example')));
  AssertEquals('none in a paragraph', '', LinkDefinitions(SplitQuotes(CommentParts(
    'Example:'#10'[x]: https://example.com'#10#10'> See [x]'))));
  AssertEquals('after a rule', '[x]: https://x.example' + LineEnding, LinkDefinitions(
    CommentParts('Text'#10#10'***'#10'[x]: https://x.example')));
  AssertEquals('one after another, and at a quote''s start', '[a]: https://a.example' +
    LineEnding + '[b]: https://b.example' + LineEnding + '[c]: https://c.example' + LineEnding,
    LinkDefinitions(SplitQuotes(CommentParts('Text'#10#10'[a]: https://a.example'#10 +
    '[b]: https://b.example'#10'Text'#10'> [c]: https://c.example'))));
  AssertEquals('not an address', '', LinkDefinitions(SplitQuotes(CommentParts(
    'Before'#10#10'> Quote'#10#10'[x]: two words'))));
  AssertEquals('with a title', '[x]: https://x.example "The X"' + LineEnding + '[y]: https://y.example (y)' +
    LineEnding, LinkDefinitions(CommentParts('[x]: https://x.example "The X"'#10'[y]: https://y.example (y)')));
  AssertEquals('more after the title', '', LinkDefinitions(CommentParts(
    '[x]: https://x.example "The X" and more')));
  AssertEquals('an escaped quote', '[d]: https://d.example "The \"docs\""' + LineEnding,
    LinkDefinitions(CommentParts('[d]: https://d.example "The \"docs\""')));
  AssertEquals('an escaped bracket', '[d]: https://d.example (a \) b)' + LineEnding,
    LinkDefinitions(CommentParts('[d]: https://d.example (a \) b)')));
  AssertEquals('the last escaped', '', LinkDefinitions(CommentParts(
    '[d]: https://d.example "open\"')));
  AssertEquals('one not escaped', '', LinkDefinitions(CommentParts(
    '[d]: https://d.example "a "b" c"')));
  AssertEquals('a blank label', '', LinkDefinitions(CommentParts('[ ]: https://example.com')));
  AssertEquals('an empty address', '', LinkDefinitions(CommentParts('[x]: <>'#10#10'[y]: <> "Y"')));
  AssertEquals('one in angle brackets', '[x]: <https://x.example>' + LineEnding,
    LinkDefinitions(CommentParts('[x]: <https://x.example>')));
  AssertEquals('the address on the next line', '[docs]: https://example.com' + LineEnding,
    LinkDefinitions(SplitQuotes(CommentParts('> See [docs].'#10#10'[docs]:'#10'  https://example.com'))));
end;

procedure TReviewsTest.TestCommentParts;
var
  P: TGittanCommentParts;
begin
  P := CommentParts('Intro'#10'<details>'#10'<summary>Outer <b>one</b></summary>'#10#10 +
    'Inside'#10'<details><summary>Nested</summary>Deeper</details>'#10'```'#10'</details>'#10'```'#10 +
    'After'#10'</details>'#10'<details>Bare</details>'#10'Outro');
  AssertEquals(9, Length(P));
  AssertTrue(P[0].Kind = cpText);
  AssertEquals(0, P[0].Depth);
  AssertEquals('Intro', P[0].Text);
  AssertTrue(P[1].Kind = cpDetails);
  AssertEquals(0, P[1].Depth);
  AssertEquals('Outer <b>one</b>', P[1].Text);
  AssertEquals(1, P[2].Depth);
  AssertEquals('Inside', P[2].Text);
  AssertTrue(P[3].Kind = cpDetails);
  AssertEquals(1, P[3].Depth);
  AssertEquals('Nested', P[3].Text);
  AssertEquals(2, P[4].Depth);
  AssertEquals('Deeper', P[4].Text);
  AssertEquals('a fence inside keeps its tag', 1, P[5].Depth);
  AssertEquals('```' + LineEnding + '</details>' + LineEnding + '```' + LineEnding + 'After', P[5].Text);
  AssertTrue(P[6].Kind = cpDetails);
  AssertEquals(0, P[6].Depth);
  AssertEquals('Details', P[6].Text);
  AssertEquals('the text of a block without summary', 1, P[7].Depth);
  AssertEquals('Bare', P[7].Text);
  AssertEquals(0, P[8].Depth);
  AssertEquals('Outro', P[8].Text);
  { As GitHub has them. }
  P := CommentParts('```a`b'#10'see <details> x'#10'c``` <br> d');
  AssertEquals('a code span over lines', 1, Length(P));
  AssertEquals('```a`b' + LineEnding + 'see <details> x' + LineEnding + 'c``` <br> d', P[0].Text);
  P := CommentParts('one `a'#10'x <td>b` <td>c');
  AssertEquals('one ` too', 'one `a' + LineEnding + 'x <td>b`  c', P[0].Text);
  P := CommentParts('```a`b'#10'<details>'#10'x c```');
  AssertEquals('a block ends its paragraph', 3, Length(P));
  AssertTrue(P[1].Kind = cpDetails);
  P := CommentParts('```a`b'#10'    <details>literal'#10'c```');
  AssertEquals('one set in by four is text', 1, Length(P));
  P := CommentParts('```a`b'#10'2. <details>literal'#10'c```');
  AssertEquals('a second item begins in no paragraph', 1, Length(P));
  P := CommentParts('```a`b'#10'1. <details>'#10'c```');
  AssertEquals('a first one does', 3, Length(P));
  P := CommentParts('1. ```a`b'#10'2. <details>'#10'c```');
  AssertEquals('and a second after a first', 3, Length(P));
  P := CommentParts('10. item'#10'lazy'#10#9'~~~html'#10#9'<details>literal</details>'#10#9'~~~');
  AssertEquals('an item goes on after a line not set in', 1, Length(P));
  P := CommentParts('10. item'#10#10'text'#10#9'~~~html'#10#9'<details>x</details>'#10#9'~~~');
  AssertTrue('not after a blank one', Length(P) > 1);
  P := CommentParts('one ``a'#10#10'x <details>b`` two');
  AssertEquals('and so does a blank line', 3, Length(P));
end;

{ The files of a pretend repository. }
function TReviewsTest.IsFile(const APath: string): boolean;
begin
  Result := (APath = 'src/ui/umain.pp') or (APath = 'README.md') or (APath = 'a/b-c.pp');
end;

procedure TReviewsTest.TestLinkFilePaths;
begin
  AssertEquals('a span over lines', '```a`b' + LineEnding + 'README.md' + LineEnding +
    'c``` [README.md](gittan-file:README.md)',
    LinkFilePaths('```a`b'#10'README.md'#10'c``` README.md', @IsFile));
  AssertEquals('code set in by a tab', #9'~~~' + LineEnding + #9'README.md' + LineEnding + #9'~~~',
    LinkFilePaths(#9'~~~'#10#9'README.md'#10#9'~~~', @IsFile));
  AssertEquals('a paragraph goes on', 'See' + LineEnding + #9'[README.md](gittan-file:README.md)',
    LinkFilePaths('See'#10#9'README.md', @IsFile));
  AssertEquals('one nothing ends', '`a' + LineEnding + '[README.md](gittan-file:README.md)',
    LinkFilePaths('`a'#10'README.md', @IsFile));
  AssertEquals('a span ends at as many ` as it began with', '```README.md```` suffix```',
    LinkFilePaths('```README.md```` suffix```', @IsFile));
  AssertEquals('See [src/ui/umain.pp](gittan-file:src/ui/umain.pp) here.',
    LinkFilePaths('See src/ui/umain.pp here.', @IsFile));
  AssertEquals('the line', '[src/ui/umain.pp:42](gittan-file:src/ui/umain.pp#L42), then',
    LinkFilePaths('src/ui/umain.pp:42, then', @IsFile));
  AssertEquals('a range', 'In [src/ui/umain.pp:42-50](gittan-file:src/ui/umain.pp#L42).',
    LinkFilePaths('In src/ui/umain.pp:42-50.', @IsFile));
  AssertEquals('GitHub''s anchor', '[./src/ui/umain.pp#L7-L9](gittan-file:src/ui/umain.pp#L7)',
    LinkFilePaths('./src/ui/umain.pp#L7-L9', @IsFile));
  AssertEquals('a name alone with a dot', '([README.md](gittan-file:README.md))',
    LinkFilePaths('(README.md)', @IsFile));
  AssertEquals('a dash in it', '[a/b-c.pp](gittan-file:a/b-c.pp)', LinkFilePaths('a/b-c.pp', @IsFile));
  AssertEquals('code', 'Open [`src/ui/umain.pp:3`](gittan-file:src/ui/umain.pp#L3)',
    LinkFilePaths('Open `src/ui/umain.pp:3`', @IsFile));
  AssertEquals('escaped backticks', '\`[README.md](gittan-file:README.md)\`',
    LinkFilePaths('\`README.md\`', @IsFile));
  AssertEquals('lines', 'x [README.md](gittan-file:README.md)' + LineEnding +
    'y [README.md](gittan-file:README.md)' + LineEnding,
    LinkFilePaths('x README.md'#10'y README.md'#10, @IsFile));
  AssertEquals('a task before a link',
    '- [ ] fix [README.md](gittan-file:README.md), see [docs](https://a.b)',
    LinkFilePaths('- [ ] fix README.md, see [docs](https://a.b)', @IsFile));
  AssertEquals('an index', 'a[i] in [README.md](gittan-file:README.md)',
    LinkFilePaths('a[i] in README.md', @IsFile));
end;

procedure TReviewsTest.TestCommentBreaks;
begin
  AssertEquals('', CommentBreaks(''));
  AssertEquals('One  '#10'two'#10#10'three'#10, CommentBreaks('One'#10'two'#10#10'three'#10));
  AssertEquals('- a  '#10'- b', CommentBreaks('- a'#10'- b'));
  AssertEquals('a code fence', '```pascal'#10'a'#10'b'#10'```'#10#10'x  '#10'y',
    CommentBreaks('```pascal'#10'a'#10'b'#10'```'#10#10'x'#10'y'));
  AssertEquals('a code span over lines', '`a'#10'b` c  '#10'd',
    CommentBreaks('`a'#10'b` c'#10'd'));
  AssertEquals('two ticks', 'x ``a`'#10'b`` `c`  '#10'd',
    CommentBreaks('x ``a`'#10'b`` `c`'#10'd'));
  AssertEquals('a tick alone', 'a ` b  '#10'c', CommentBreaks('a ` b'#10'c'));
  AssertEquals('an escaped one', '\`a  '#10'b`', CommentBreaks('\`a'#10'b`'));
  AssertEquals('a break already', 'a  '#10'b', CommentBreaks('a\'#10'b'));
  AssertEquals('an escaped backslash', 'a\\  '#10'b', CommentBreaks('a\\'#10'b'));
end;

procedure TReviewsTest.TestTameMarkdown;
var
  S, T: string;
  i, Marks, Most: integer;
begin
  S := 'A **b** `c` [d](e) <f>'#10'- *g*'#10;
  AssertEquals('what one writes', S, TameMarkdown(S));
  S := '';
  for i := 1 to 1000 do
    S := S + '**a**b';
  T := TameMarkdown(S);
  AssertEquals('nothing but spaces', S, StringReplace(T, ' ', '', [rfReplaceAll]));
  Marks := 0;
  Most := 0;
  for i := 1 to Length(T) do
  begin
    if T[i] = ' ' then
      Marks := 0
    else if T[i] = '*' then
      Inc(Marks);
    if Marks > Most then
      Most := Marks;
  end;
  AssertEquals('each piece within the limit', 200, Most);
  S := '```'#10 + S + #10'```'#10;
  AssertEquals('a code fence', S, TameMarkdown(S));
end;

procedure TReviewsTest.TestLinkFilePathsLeftAlone;
const
  Fenced = '```' + LineEnding + 'src/ui/umain.pp' + LineEnding + '```';
begin
  AssertEquals('not a file', 'see src/ui/other.pp and 1.2.3',
    LinkFilePaths('see src/ui/other.pp and 1.2.3', @IsFile));
  AssertEquals('a link', '[x](src/ui/umain.pp) and [src/ui/umain.pp](https://a.b)',
    LinkFilePaths('[x](src/ui/umain.pp) and [src/ui/umain.pp](https://a.b)', @IsFile));
  AssertEquals('a link with brackets in it', '[a [README.md] b](https://a.b)',
    LinkFilePaths('[a [README.md] b](https://a.b)', @IsFile));
  AssertEquals('a URL', 'https://example.com/src/ui/umain.pp done',
    LinkFilePaths('https://example.com/src/ui/umain.pp done', @IsFile));
  AssertEquals('a tag', '<a href="README.md">', LinkFilePaths('<a href="README.md">', @IsFile));
  AssertEquals('fenced code', Fenced, LinkFilePaths(Fenced, @IsFile));
  AssertEquals('code with more in it', '`cat README.md`', LinkFilePaths('`cat README.md`', @IsFile));
  AssertEquals('part of a word', 'x@README.md', LinkFilePaths('x@README.md', @IsFile));
  AssertEquals('out of the repository', '../README.md /README.md',
    LinkFilePaths('../README.md /README.md', @IsFile));
end;

procedure TReviewsTest.TestFileOfLink;
var
  Path: string;
  Line: integer;
begin
  AssertTrue(FileOfLink('gittan-file:src/a.pp#L42', Path, Line));
  AssertEquals('src/a.pp', Path);
  AssertEquals(42, Line);
  AssertTrue(FileOfLink('gittan-file:README.md', Path, Line));
  AssertEquals('README.md', Path);
  AssertEquals(0, Line);
  AssertFalse(FileOfLink('https://github.com/o/r', Path, Line));
  AssertFalse(FileOfLink('gittan-file:', Path, Line));
end;

initialization
  RegisterTest(TReviewsTest);
end.
