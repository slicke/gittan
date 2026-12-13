unit testtermscreen;

{** Tests of gittan.termscreen: what shells, line editors and full
  screen programs write, read into the grid as xterm would. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.terminal, gittan.termscreen;

type
  TTermScreenTest = class(TTestCase)
  private
    FScreen: TGittanTermScreen;
    procedure CheckRows(const AExpected: array of string);
    procedure CheckCursor(AX, AY: integer);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestTextAndWrap;
    procedure TestCursorMoves;
    procedure TestErase;
    procedure TestLineEditorRedraw;
    procedure TestScrollAndHistory;
    procedure TestLostWrapped;
    procedure TestScrollEndsWrap;
    procedure TestResizeEndsWrap;
    procedure TestEraseEndsWrap;
    procedure TestScrollRegion;
    procedure TestAltScreen;
    procedure TestWideAndCombining;
    procedure TestStyles;
    procedure TestResponses;
    procedure TestResize;
    procedure TestResizeWrapPending;
    procedure TestResizeHeightWrapPending;
    procedure TestResizeAltScreen;
    procedure TestEraseWide;
    procedure TestWideEdits;
    procedure TestTabsAtTheEdge;
    procedure TestRestoreInRegion;
    procedure TestLimits;
    procedure TestWriteSome;
    procedure TestVersion;
    procedure TestLineDrawing;
    procedure TestSplitInput;
    procedure TestOsc;
    procedure TestHyperlinks;
    procedure TestInsertDelete;
    procedure TestTabs;
    procedure TestJoinerThenTab;
    procedure TestJoinerThenScroll;
    procedure TestModes;
    procedure TestCharWidth;
    procedure TestResizeSavedWrap;
    procedure TestResizeCutCursorRow;
    procedure TestOscCut;
    procedure TestStringEnds;
    procedure TestEraseMoved;
  end;

implementation

const
  Esc = #27;

procedure TTermScreenTest.SetUp;
begin
  FScreen := TGittanTermScreen.Create(10, 4, 100);
end;

procedure TTermScreenTest.TearDown;
begin
  FScreen.Free;
end;

procedure TTermScreenTest.CheckRows(const AExpected: array of string);
var
  i: integer;
begin
  for i := 0 to High(AExpected) do
    AssertEquals('row ' + IntToStr(i), AExpected[i], FScreen.RowText(i));
end;

procedure TTermScreenTest.CheckCursor(AX, AY: integer);
begin
  AssertEquals('cursor x', AX, FScreen.CursorX);
  AssertEquals('cursor y', AY, FScreen.CursorY);
end;

procedure TTermScreenTest.TestTextAndWrap;
begin
  FScreen.Write('hello'#13#10'world');
  CheckRows(['hello', 'world', '', '']);
  CheckCursor(5, 1);
  { The tenth character stays in the last column, the eleventh wraps. }
  FScreen.Write(#13#10'0123456789');
  CheckRows(['hello', 'world', '0123456789', '']);
  CheckCursor(9, 2);
  AssertFalse('not wrapped yet', FScreen[2]^.Wrapped);
  FScreen.Write('ab');
  CheckRows(['hello', 'world', '0123456789', 'ab']);
  AssertTrue('wrapped', FScreen[2]^.Wrapped);
  AssertEquals('joined', 'world' + LineEnding + '0123456789ab',
    FScreen.TextRange(1, 0, 3, 10));
  { A line feed alone keeps the column. }
  FScreen.Reset;
  FScreen.Write('ab'#10'cd');
  CheckRows(['ab', '  cd']);
end;

procedure TTermScreenTest.TestCursorMoves;
begin
  FScreen.Write(Esc + '[3;4Hx');
  CheckCursor(4, 2);
  AssertEquals('   x', FScreen.RowText(2));
  FScreen.Write(Esc + '[2A' + Esc + '[1Cy');
  AssertEquals('     y', FScreen.RowText(0));
  FScreen.Write(Esc + '[10Bz');
  CheckCursor(7, 3);
  FScreen.Write(Esc + '[H');
  CheckCursor(0, 0);
  FScreen.Write(Esc + '[99;99H');
  CheckCursor(9, 3);
  FScreen.Write(Esc + '[2G' + Esc + '[2d');
  CheckCursor(1, 1);
  FScreen.Write(Esc + '7' + Esc + '[4;8H' + Esc + '8');
  CheckCursor(1, 1);
  FScreen.Write(Esc + '[s' + Esc + '[H' + Esc + '[u');
  CheckCursor(1, 1);
  { A backspace in the last column after it was written moves back one,
    as in xterm: the wrap that was due is off. }
  FScreen.Write(Esc + '[1;1H0123456789'#8'X');
  AssertEquals('01234567X9', FScreen.RowText(0));
end;

procedure TTermScreenTest.TestErase;
begin
  FScreen.Write('aaaaaaaaaa' + 'bbbbbbbbbb' + 'cccccccccc' + 'dddddd');
  FScreen.Write(Esc + '[2;5H' + Esc + '[K');
  CheckRows(['aaaaaaaaaa', 'bbbb', 'cccccccccc', 'dddddd']);
  FScreen.Write(Esc + '[1K');
  AssertEquals('', FScreen.RowText(1));
  FScreen.Write(Esc + '[3;3H' + Esc + '[J');
  CheckRows(['aaaaaaaaaa', '', 'cc', '']);
  FScreen.Write(Esc + '[1;4H' + Esc + '[3X');
  AssertEquals('aaa   aaaa', FScreen.RowText(0));
  FScreen.Write(Esc + '[2J');
  CheckRows(['', '', '', '']);
  { Erasing takes the background in use. }
  FScreen.Write(Esc + '[41m' + Esc + '[2K');
  AssertEquals(1, FScreen[FScreen.CursorY]^.Cells[5].Style.Back);
  { ECH under a wrap waiting at the last column ends the wait, as xterm:
    the next character goes in the same cell. }
  FScreen.Reset;
  FScreen.Write('0123456789' + Esc + '[X' + 'Z');
  CheckRows(['012345678Z', '', '', '']);
  CheckCursor(9, 0);
end;

procedure TTermScreenTest.TestLineEditorRedraw;
begin
  { What PSReadLine and zle do while a line is edited: back to the
    start of the input, erase to the end, write it anew. }
  FScreen.Write('PS> git st');
  FScreen.Write(Esc + '[5G' + Esc + '[K' + 'git status');
  AssertEquals('PS> git st', FScreen.RowText(0));
  AssertEquals('atus', FScreen.RowText(1));
  FScreen.Write(Esc + '[1A' + Esc + '[5G' + Esc + '[J' + 'ls');
  CheckRows(['PS> ls', '']);
  CheckCursor(6, 0);
end;

procedure TTermScreenTest.TestScrollAndHistory;
var
  i: integer;
begin
  for i := 1 to 6 do
    FScreen.Write('line' + IntToStr(i) + #13#10);
  CheckRows(['line4', 'line5', 'line6', '']);
  AssertEquals(3, FScreen.HistoryCount);
  AssertEquals('line1', FScreen.RowText(-3));
  AssertEquals('line3', FScreen.RowText(-1));
  { The history keeps at most Scrollback lines. }
  for i := 7 to 200 do
    FScreen.Write('line' + IntToStr(i) + #13#10);
  AssertEquals(100, FScreen.HistoryCount);
  AssertEquals('line197', FScreen.RowText(-1));
  AssertEquals('line98', FScreen.RowText(-100));
  FScreen.Write(Esc + '[3J');
  AssertEquals(0, FScreen.HistoryCount);
end;

procedure TTermScreenTest.TestLostWrapped;
var
  S: TGittanTermScreen;
  i: integer;
  Ops: TStringArray;
begin
  S := TGittanTermScreen.Create(10, 2, 2);
  try
    { A line of two rows, the first of them lost: the oldest row kept
      goes on from it. }
    S.Write('/abc/defghREADME.md'#13#10'x'#13#10);
    AssertEquals(2, S.HistoryCount);
    AssertEquals('/abc/defgh', S.RowText(-2));
    AssertFalse(S.LostWrapped);
    S.Write('y'#13#10);
    AssertEquals('README.md', S.RowText(-2));
    AssertTrue(S.LostWrapped);
    { The row lost next ended its line. }
    S.Write('z'#13#10);
    AssertEquals('x', S.RowText(-2));
    AssertFalse(S.LostWrapped);
    S.Write('0123456789abc'#13#10'w'#13#10'v'#13#10);
    AssertEquals('abc', S.RowText(-2));
    AssertTrue(S.LostWrapped);
    S.Write(Esc + '[3J');
    AssertFalse(S.LostWrapped);
    { ED 3 takes the history whose newest row goes on into the screen's
      first: that row goes on from a lost one now. }
    S.Write(#13#10#13#10'aaaaaaaaaabbbbbbbbbbcc');
    AssertEquals('aaaaaaaaaa', S.RowText(-1));
    AssertEquals('bbbbbbbbbb', S.RowText(0));
    S.Write(Esc + '[3J');
    AssertEquals(0, S.HistoryCount);
    AssertTrue(S.LostWrapped);
    { Until that row is erased. }
    S.Write(Esc + '[2J');
    AssertFalse(S.LostWrapped);
    { clear: ED 2 and then ED 3, the first row erased before. }
    S.Write(#13#10#13#10'aaaaaaaaaabbbbbbbbbbcc');
    AssertEquals('bbbbbbbbbb', S.RowText(0));
    S.Write(Esc + '[H' + Esc + '[2J' + Esc + '[3J');
    AssertFalse(S.LostWrapped);
  finally
    S.Free;
  end;
  { EL that takes the first row's first cell: the history's last row
    no longer goes on into it, so a copy does not join them; one that
    leaves its start keeps the wrap. }
  S := TGittanTermScreen.Create(8, 1, 4);
  try
    S.Write('xxxxxxxxf.c:1');
    AssertTrue(S[-1]^.Wrapped);
    S.Write(Esc + '[3G' + Esc + '[K');
    AssertTrue('EL 0 after its start', S[-1]^.Wrapped);
    S.Write(#13 + Esc + '[2Ka.c:1');
    AssertFalse('EL 2', S[-1]^.Wrapped);
    AssertEquals('xxxxxxxx' + LineEnding + 'a.c:1', S.TextRange(-1, 0, 0, 8));
    S.Write(#13#10'yyyyyyyyb.c:1');
    AssertTrue(S[-1]^.Wrapped);
    S.Write(#13 + Esc + '[K');
    AssertFalse('EL 0 from the start', S[-1]^.Wrapped);
    S.Write(#13#10'zzzzzzzzc.c:1' + Esc + '[1K');
    AssertFalse('EL 1', S[-1]^.Wrapped);
    { An EL mode there is none of erases nothing: the wrap stays. }
    S.Write(#13#10'wwwwwwwwd.c:1' + #13 + Esc + '[9K');
    AssertTrue('EL 9', S[-1]^.Wrapped);
  finally
    S.Free;
  end;
  { ED 3 with no history: the marker stays until the first row is
    replaced or its first cells erased, by ECH, ICH, DCH, IL, DL, RI
    or SD; one farther right leaves it. }
  S := TGittanTermScreen.Create(10, 2, 2);
  try
    S.Write('aaaaaaaaaabbbbbbbbbbcc');
    AssertEquals('bbbbbbbbbb', S.RowText(0));
    S.Write(Esc + '[3J');
    AssertEquals(0, S.HistoryCount);
    AssertTrue(S.LostWrapped);
    S.Write(Esc + '[1;3H' + Esc + '[3X' + Esc + '[1;3H' + Esc + '[P' + Esc + '[1;3H' +
      Esc + '[@');
    AssertTrue('right of the start', S.LostWrapped);
    S.Write(Esc + '[2;1H' + Esc + '[X');
    AssertTrue('another row', S.LostWrapped);
    S.Write(Esc + '[1;1H' + Esc + '[10X');
    AssertFalse('ECH', S.LostWrapped);
  finally
    S.Free;
  end;
  { Insert mode: the character a line wraps with is put in by moving
    the row right, which is no ICH: the row above still goes on into
    it, and a copy gives the path whole. ICH there ends it. }
  S := TGittanTermScreen.Create(10, 1, 4);
  try
    S.Write(Esc + '[4h/abc/defghb.c:1');
    AssertEquals('/abc/defgh', S.RowText(-1));
    AssertEquals('b.c:1', S.RowText(0));
    AssertTrue('insert mode', S[-1]^.Wrapped);
    AssertEquals('/abc/defghb.c:1', S.TextRange(-1, 0, 0, 10));
    S.Write(#13'x');
    AssertEquals('xb.c:1', S.RowText(0));
    AssertTrue('printed at the start', S[-1]^.Wrapped);
    S.Write(#13 + Esc + '[@');
    AssertFalse('ICH', S[-1]^.Wrapped);
  finally
    S.Free;
  end;
  S := TGittanTermScreen.Create(10, 2, 2);
  try
    S.Write('aaaaaaaaaabbbbbbbbbbcc' + Esc + '[3J' + Esc + '[1;1H');
    AssertTrue(S.LostWrapped);
    S.Write(Esc + '[4hx');
    AssertEquals('xbbbbbbbbb', S.RowText(0));
    AssertTrue('insert mode, no history', S.LostWrapped);
  finally
    S.Free;
  end;
  Ops := TStringArray.Create('[@', '[P', '[L', '[M', 'M', '[T');
  for i := 0 to High(Ops) do
  begin
    S := TGittanTermScreen.Create(10, 2, 2);
    try
      S.Write('aaaaaaaaaabbbbbbbbbbcc' + Esc + '[3J' + Esc + '[1;1H');
      AssertTrue(S.LostWrapped);
      S.Write(Esc + Ops[i]);
      AssertFalse(IntToStr(i), S.LostWrapped);
    finally
      S.Free;
    end;
  end;
end;

procedure TTermScreenTest.TestScrollEndsWrap;
const
  A = 'aaaaaaaaaa';
  B = 'bbbbbbbbbb';
  C = 'cccccccccc';
var
  S: TGittanTermScreen;
begin
  { A scroll that takes the whole region into the history: its last row
    went on into the row under the region, and has a blank row under it
    now, so a copy gives what is written there a line of its own. }
  S := TGittanTermScreen.Create(10, 3, 10);
  try
    S.Write(A + B + 'k' + Esc + '[1;2r' + Esc + '[2S' + 'https://x');
    AssertEquals(2, S.HistoryCount);
    AssertTrue('still one line in the history', S[-2]^.Wrapped);
    AssertFalse('the region''s last row', S[-1]^.Wrapped);
    AssertEquals(A + B + LineEnding + 'https://x',
      S.TextRange(-2, 0, 0, -1));
    CheckEquals('k', S.RowText(2));
  finally
    S.Free;
  end;
  { One row of the two: the row left has a blank row under it too, and
    the history's row still goes on into it. }
  S := TGittanTermScreen.Create(10, 3, 10);
  try
    S.Write(A + B + 'k' + Esc + '[1;2r' + Esc + '[S');
    AssertTrue(S[-1]^.Wrapped);
    AssertEquals(B, S.RowText(0));
    AssertFalse(S[0]^.Wrapped);
    { A line feed at the region's last row scrolls the same way. }
    S.Write(Esc + '[r' + Esc + '[2J' + Esc + '[1;1H' + A + B + 'k' +
      Esc + '[1;2r' + Esc + '[2;1H'#10);
    AssertEquals(B, S.RowText(0));
    AssertFalse('line feed', S[0]^.Wrapped);
  finally
    S.Free;
  end;
  { The scroll a character makes as it wraps keeps the line whole, in
    a region too. }
  S := TGittanTermScreen.Create(10, 3, 10);
  try
    S.Write(Esc + '[1;2r' + A + B + C + 'dd');
    AssertEquals(2, S.HistoryCount);
    AssertTrue(S[-2]^.Wrapped);
    AssertTrue(S[-1]^.Wrapped);
    AssertTrue(S[0]^.Wrapped);
    AssertEquals(A + B + C + 'dd', S.TextRange(-2, 0, 1, -1));
  finally
    S.Free;
  end;
  { So does the one a wide character makes that finds the last column
    of the last row free, with no wrap waiting, and no room in it. }
  S := TGittanTermScreen.Create(10, 3, 10);
  try
    S.Write(Esc + '[3;1H' + '012345678' + '字');
    AssertEquals('scrolled', 1, S.HistoryCount);
    AssertEquals('012345678', S.RowText(1));
    AssertTrue('goes on into the new row', S[1]^.Wrapped);
    AssertEquals('字', S.RowText(2));
    AssertEquals(2, S.CursorX);
    AssertEquals(2, S.CursorY);
    AssertEquals('012345678字', S.TextRange(1, 0, 2, -1));
  finally
    S.Free;
  end;
  { On the last row under the region the cursor stays where it is and
    the text goes on over the same row: no line that goes on, so a row
    added under it is another line. }
  S := TGittanTermScreen.Create(10, 3, 10);
  try
    S.Write(Esc + '[1;2r' + Esc + '[3;1H' + A + 'bb');
    AssertEquals('bb' + Copy(A, 3, 8), S.RowText(2));
    AssertEquals(0, S.HistoryCount);
    AssertFalse('under the region', S[2]^.Wrapped);
    S.Resize(10, 4);
    S.Write(Esc + '[4;1Hnew');
    AssertEquals('bb' + Copy(A, 3, 8) + LineEnding + 'new', S.TextRange(2, 0, 3, -1));
  finally
    S.Free;
  end;
  { A region under the first row: the row over it gets another row
    under it, scrolled up or down. }
  FScreen.Write(A + B + C + 'dd' + Esc + '[2;3r' + Esc + '[S');
  CheckRows([A, C, '', 'dd']);
  AssertFalse('over the region, up', FScreen[0]^.Wrapped);
  AssertFalse('the region''s last row, up', FScreen[1]^.Wrapped);
  FScreen.Restart;
  FScreen.Write(A + B + C + 'dd' + Esc + '[2;3r' + Esc + '[T');
  CheckRows([A, '', B, 'dd']);
  AssertFalse('over the region, down', FScreen[0]^.Wrapped);
  AssertFalse('the region''s last row, down', FScreen[2]^.Wrapped);
  { Lines inserted: the row over them ends its line, the last row loses
    the one it went on into, and a row moved with the next one keeps
    its mark. }
  FScreen.Restart;
  FScreen.Write(A + B + C + 'dd' + Esc + '[2;1H' + Esc + '[L');
  CheckRows([A, '', B, C]);
  AssertFalse('over the inserted line', FScreen[0]^.Wrapped);
  AssertTrue('moved with the next', FScreen[2]^.Wrapped);
  AssertFalse('the last row', FScreen[3]^.Wrapped);
  { Lines deleted. }
  FScreen.Restart;
  FScreen.Write(A + B + C + 'dd' + Esc + '[2;1H' + Esc + '[M');
  CheckRows([A, C, 'dd', '']);
  AssertFalse('over the deleted line', FScreen[0]^.Wrapped);
  AssertTrue('moved with the next', FScreen[1]^.Wrapped);
  FScreen.Restart;
  FScreen.Write(A + B + C + 'dd' + Esc + '[1;3r' + Esc + '[2;1H' +
    Esc + '[M');
  CheckRows([A, C, '', 'dd']);
  AssertFalse('a blank row under it', FScreen[1]^.Wrapped);
  { The alternate screen's scrolls do the same to its rows and leave
    the history's last line as it is. }
  FScreen.Restart;
  FScreen.Write(A + B + C + A + B + Esc + '[?1049h');
  AssertTrue('into the first row', FScreen[-1]^.Wrapped);
  FScreen.Write(Esc + '[1;1H' + A + B + 'k' + Esc + '[1;2r' + Esc + '[S');
  CheckRows([B, '', 'k', '']);
  AssertFalse('alternate screen', FScreen[0]^.Wrapped);
  FScreen.Write(Esc + '[T' + Esc + '[1;1H' + Esc + '[L' + Esc + '[M');
  FScreen.Write(Esc + '[?1049l');
  AssertTrue('the history''s line stays', FScreen[-1]^.Wrapped);
end;

procedure TTermScreenTest.TestResizeEndsWrap;
const
  Digits = '0123456789';
var
  S: TGittanTermScreen;
begin
  { Fewer rows with the cursor high up: the rows under it are cut off,
    and the last one left went on into the first of them. Rows that
    stay next to each other keep their wrap. }
  S := TGittanTermScreen.Create(10, 3, 10);
  try
    S.Write(Digits + Digits + 'old' + Esc + '[H');
    AssertTrue(S[1]^.Wrapped);
    S.Resize(10, 2);
    AssertTrue('still next to each other', S[0]^.Wrapped);
    AssertFalse('its next row was cut off', S[1]^.Wrapped);
    S.Resize(10, 3);
    S.Write(Esc + '[3;1Hnew');
    AssertEquals(Digits + Digits + LineEnding + 'new', S.TextRange(0, 0, 2, -1));
  finally
    S.Free;
  end;
  { The cursor at the bottom: the rows go into the history, none is cut
    off, and the line is whole across it. }
  S := TGittanTermScreen.Create(10, 3, 10);
  try
    S.Write(Digits + Digits + 'old');
    S.Resize(10, 2);
    AssertEquals(1, S.HistoryCount);
    AssertTrue('into the history', S[-1]^.Wrapped);
    AssertTrue(S[0]^.Wrapped);
    AssertEquals(Digits + Digits + 'old', S.TextRange(-1, 0, 1, -1));
  finally
    S.Free;
  end;
  { The alternate screen is cut at the bottom. }
  S := TGittanTermScreen.Create(10, 3, 10);
  try
    S.Write(Esc + '[?1049h' + Esc + '[H' + Digits + Digits + 'old' + Esc + '[H');
    S.Resize(10, 2);
    AssertTrue('alternate, still next to each other', S[0]^.Wrapped);
    AssertFalse('alternate, cut off', S[1]^.Wrapped);
  finally
    S.Free;
  end;
  { The main screen behind the alternate one, and the alternate one
    behind the main. }
  S := TGittanTermScreen.Create(10, 3, 10);
  try
    S.Write(Digits + Digits + 'old' + Esc + '[H' + Esc + '[?47h');
    S.Resize(10, 2);
    S.Write(Esc + '[?47l');
    AssertTrue('main behind', S[0]^.Wrapped);
    AssertFalse('main behind, cut off', S[1]^.Wrapped);
  finally
    S.Free;
  end;
  S := TGittanTermScreen.Create(10, 3, 10);
  try
    S.Write(Esc + '[?47h' + Esc + '[H' + Digits + Digits + 'old' + Esc + '[?47l' +
      Esc + '[H');
    S.Resize(10, 2);
    S.Write(Esc + '[?47h');
    AssertTrue('alternate behind', S[0]^.Wrapped);
    AssertFalse('alternate behind, cut off', S[1]^.Wrapped);
  finally
    S.Free;
  end;
end;

procedure TTermScreenTest.TestEraseEndsWrap;
const
  A = 'AAAAAAAAAA';
begin
  { ECH through the last column takes the row's end, as EL 0 does: the
    line goes on into no other row. Short of it the end stays. }
  FScreen.Write(A + 'bb' + Esc + '[1;6H' + Esc + '[2X');
  AssertTrue('ECH short of the end', FScreen[0]^.Wrapped);
  FScreen.Write(Esc + '[5X');
  AssertFalse('ECH through the end', FScreen[0]^.Wrapped);
  AssertEquals('AAAAA' + LineEnding + 'bb', FScreen.TextRange(0, 0, 1, -1));
  { An erase at the start of a row under the first leaves the row over
    it alone: a line editor that draws a wrapped line's second row anew
    erases it from its start and writes it again, and the line is still
    one. }
  FScreen.Write(Esc + '[2J' + Esc + '[H' + A + 'bb' + Esc + '[2;1H' + Esc + '[K');
  AssertTrue('EL 0', FScreen[0]^.Wrapped);
  FScreen.Write('cc' + Esc + '[2;1H' + Esc + '[2X');
  AssertTrue('ECH', FScreen[0]^.Wrapped);
  FScreen.Write('dd' + Esc + '[2;1H' + Esc + '[P' + Esc + '[@' + Esc + '[2K' +
    Esc + '[J' + 'ee');
  AssertTrue('DCH, ICH, EL 2, ED 0', FScreen[0]^.Wrapped);
  AssertEquals(A + 'ee', FScreen.TextRange(0, 0, 1, -1));
end;

procedure TTermScreenTest.TestScrollRegion;
var
  First, Last: int64;
begin
  FScreen.Write('a'#13#10'b'#13#10'c'#13#10'd');
  { Rows 2 and 3 scroll; a line leaving the region is not history. }
  FScreen.Write(Esc + '[2;3r');
  CheckCursor(0, 0);
  FScreen.Write(Esc + '[3;1H'#10'x');
  CheckRows(['a', 'c', 'x', 'd']);
  AssertEquals(0, FScreen.HistoryCount);
  FScreen.Write(Esc + '[2;1H' + Esc + 'M');
  CheckRows(['a', '', 'c', 'd']);
  FScreen.Write(Esc + '[L');
  CheckRows(['a', '', '', 'd']);
  FScreen.Write(Esc + '[3;1Hy' + Esc + '[2;1H' + Esc + '[M');
  CheckRows(['a', 'y', '', 'd']);
  FScreen.Write(Esc + '[S');
  CheckRows(['a', '', '', 'd']);
  { Origin mode counts from the region's top. }
  FScreen.Write(Esc + '[?6h' + Esc + '[1;1Hq');
  CheckRows(['a', 'q', '', 'd']);
  FScreen.Write(Esc + '[6n');
  AssertEquals(Esc + '[1;2R', FScreen.TakeResponse);
  FScreen.Write(Esc + '[?6l' + Esc + '[r');
  CheckCursor(0, 0);
  { A whole screen that scrolls keeps every line's number: nothing to
    let go of. }
  AssertTrue(FScreen.TakeUnmoved = High(int64));
  FScreen.Write(Esc + '[4;1H'#10#10);
  AssertEquals(2, FScreen.LinesPushed);
  AssertTrue(FScreen.TakeUnmoved = High(int64));
  { A region from the top with a row under it: its lines go to the
    history while row 4 stays, which is line 2 + 3 before and no line
    it was after. }
  FScreen.Write(Esc + '[1;3r' + Esc + '[3;1H'#10);
  AssertEquals(3, FScreen.LinesPushed);
  AssertTrue(FScreen.TakeUnmoved = 5);
  AssertTrue('asked once', FScreen.TakeUnmoved = High(int64));
  FScreen.TakeMoved(First, Last);
  { A region inside the screen moves text between rows whose numbers
    stay: rows 2 and 3, lines 3 + 1 and 3 + 2. }
  FScreen.Write(Esc + '[r' + Esc + '[2;3r' + Esc + '[3;1H'#10);
  AssertEquals(3, FScreen.LinesPushed);
  AssertTrue(FScreen.TakeMoved(First, Last));
  AssertEquals(4, First);
  AssertEquals(5, Last);
  AssertFalse('asked once', FScreen.TakeMoved(First, Last));
  { Lines inserted move the rows from the cursor to the region's end,
    deleted ones too. }
  FScreen.Write(Esc + '[r' + Esc + '[2;1H' + Esc + '[L');
  AssertTrue(FScreen.TakeMoved(First, Last));
  AssertEquals(4, First);
  AssertEquals(6, Last);
  FScreen.Write(Esc + '[3;1H' + Esc + '[2M');
  AssertTrue(FScreen.TakeMoved(First, Last));
  AssertEquals(5, First);
  AssertEquals(6, Last);
  { The whole main screen scrolls into the history: the lines keep
    their numbers. }
  FScreen.Write(Esc + '[4;1H'#10);
  AssertEquals(4, FScreen.LinesPushed);
  AssertFalse(FScreen.TakeMoved(First, Last));
  { The alternate screen keeps no history: its scroll moves them all. }
  FScreen.Write(Esc + '[?1049h' + Esc + '[4;1H'#10);
  AssertTrue(FScreen.TakeMoved(First, Last));
  AssertEquals(4, First);
  AssertEquals(7, Last);
  FScreen.Write(Esc + '[?1049l');
  { A reset blanks the main screen's rows under the same numbers: they
    count as moved, the history's lines do not. }
  FScreen.Write('x'#13#10'y'#13#10'z'#13#10'w'#13#10);
  FScreen.TakeMoved(First, Last);
  FScreen.Write(Esc + 'c');
  AssertTrue('reset', FScreen.TakeMoved(First, Last));
  AssertEquals(FScreen.LinesPushed, First);
  AssertEquals(FScreen.LinesPushed + FScreen.Rows - 1, Last);
end;

procedure TTermScreenTest.TestAltScreen;
begin
  FScreen.Write('shell$ vim');
  FScreen.Write(Esc + '[?1049h');
  AssertTrue(FScreen.AltScreen);
  CheckRows(['', '', '', '']);
  FScreen.Write(Esc + '[H~'#13#10'~'#13#10'~'#13#10'~'#13#10'~');
  AssertEquals('the alternate screen has no history', 0, FScreen.HistoryCount);
  FScreen.Write(Esc + '[?1049l');
  AssertFalse(FScreen.AltScreen);
  AssertEquals(2, FScreen.AltSwitches);
  { A reset there is a switch too. }
  FScreen.Write(Esc + '[?1049h' + Esc + 'c');
  AssertFalse(FScreen.AltScreen);
  AssertEquals(4, FScreen.AltSwitches);
  FScreen.Write('shell$ vim');
  CheckRows(['shell$ vim', '', '', '']);
  { The wrap still due after the tenth character comes back too. }
  CheckCursor(9, 0);
  FScreen.Write('x');
  CheckRows(['shell$ vim', 'x']);
  { 1049 again while there clears the alternate screen and keeps the
    main one's cursor, as xterm. }
  FScreen.Reset;
  FScreen.Write('main' + Esc + '[?1049h' + 'x' + Esc + '[?1049h');
  AssertTrue(FScreen.AltScreen);
  CheckRows(['', '', '', '']);
  FScreen.Write(Esc + '[?1049l');
  AssertFalse(FScreen.AltScreen);
  CheckRows(['main', '', '', '']);
  CheckCursor(4, 0);
  { A wrap waiting at the last column does not cross into the cleared
    alternate screen, and waits again back on the main one, as xterm. }
  FScreen.Reset;
  FScreen.Write('0123456789' + Esc + '[?1049h' + 'X');
  CheckRows(['         X', '', '', '']);
  CheckCursor(9, 0);
  FScreen.Write(Esc + '[?1049l' + 'Y');
  CheckRows(['0123456789', 'Y', '', '']);
end;

procedure TTermScreenTest.TestWideAndCombining;
begin
  FScreen.Write('日本');
  CheckCursor(4, 0);
  AssertEquals('日本', FScreen.RowText(0));
  AssertEquals(TermWideTail, FScreen[0]^.Cells[1].Ch);
  { NFD, as macOS names files: one cell. }
  FScreen.Write('a'#$CC#$8A'b');
  CheckCursor(6, 0);
  AssertEquals('日本a'#$CC#$8A'b', FScreen.RowText(0));
  AssertEquals('a'#$CC#$8A, FScreen.CellText(FScreen[0]^.Cells[4]));
  { Overwriting half of a wide character blanks the other half. }
  FScreen.Write(Esc + '[1;2Hx');
  AssertEquals(' x本a'#$CC#$8A'b', FScreen.RowText(0));
  { A wide character does not fit in the last column: it wraps. }
  FScreen.Write(Esc + '[2;10H字');
  AssertEquals('', FScreen.RowText(1));
  AssertTrue(FScreen[1]^.Wrapped);
  AssertEquals('字', FScreen.RowText(2));
  { An emoji joined by ZWJ stays in the first one's cells. }
  FScreen.Write(Esc + '[4;1H👩‍💻.');
  AssertEquals('👩‍💻.', FScreen.RowText(3));
  CheckCursor(3, 3);
  { A joiner does not wait past a move of the cursor. }
  FScreen.Write(Esc + '[2J' + Esc + '[H' + 'A' + #$E2#$80#$8D + #13#10'B');
  AssertEquals('B', FScreen.RowText(1));
  { Nor does one with no character before it take the next. }
  FScreen.Write(Esc + '[2J' + Esc + '[H' + #$E2#$80#$8D + 'A');
  AssertEquals('A', FScreen.RowText(0));
end;

procedure TTermScreenTest.TestStyles;
var
  C: TGittanTermCell;
begin
  FScreen.Write(Esc + '[1;31mA' + Esc + '[38;5;208;48;2;1;2;3mB' + Esc + '[0mC');
  C := FScreen[0]^.Cells[0];
  AssertEquals(1, C.Style.Fore);
  AssertTrue(taBold in C.Style.Attrs);
  C := FScreen[0]^.Cells[1];
  AssertEquals(208, C.Style.Fore);
  AssertEquals(TermRGB or $010203, C.Style.Back);
  AssertTrue(SameTermStyle(DefaultTermStyle, FScreen[0]^.Cells[2].Style));
end;

procedure TTermScreenTest.TestResponses;
begin
  FScreen.Write('ab' + Esc + '[6n');
  AssertEquals(Esc + '[1;3R', FScreen.TakeResponse);
  AssertEquals('', FScreen.TakeResponse);
  FScreen.Write(Esc + '[5n' + Esc + '[c');
  AssertEquals(Esc + '[0n' + Esc + '[?62;22c', FScreen.TakeResponse);
  FScreen.Write(Esc + '[>c');
  AssertEquals(Esc + '[>0;10;1c', FScreen.TakeResponse);
  FScreen.Write(Esc + '[18t');
  AssertEquals(Esc + '[8;4;10t', FScreen.TakeResponse);
  AssertEquals('nothing printed', 'ab', FScreen.RowText(0));
end;

procedure TTermScreenTest.TestResize;
begin
  FScreen.Write('1'#13#10'2'#13#10'3'#13#10'4');
  { Smaller: the cursor's line stays, the ones over it go to history. }
  FScreen.Resize(10, 2);
  AssertEquals(2, FScreen.Rows);
  CheckRows(['3', '4']);
  CheckCursor(1, 1);
  AssertEquals(2, FScreen.HistoryCount);
  { Larger: they come back. }
  FScreen.Resize(10, 5);
  CheckRows(['1', '2', '3', '4', '']);
  CheckCursor(1, 3);
  AssertEquals(0, FScreen.HistoryCount);
  { The cursor high up: blank lines under it go instead. }
  FScreen.Write(Esc + '[H');
  FScreen.Resize(10, 3);
  CheckRows(['1', '2', '3']);
  { Narrower and wider: lines are cut and padded, a cut wide character
    goes. }
  FScreen.Write(Esc + '[H' + 'abcd字');
  FScreen.Resize(5, 3);
  AssertEquals('abcd', FScreen.RowText(0));
  FScreen.Resize(8, 3);
  AssertEquals(8, Length(FScreen[0]^.Cells));
  FScreen.Write(Esc + '[1;8Hz');
  AssertEquals('abcd   z', FScreen.RowText(0));
end;

procedure TTermScreenTest.TestResizeWrapPending;
begin
  { A wrap waiting at the right edge of a screen made wider: the next
    character goes in the first new column. }
  FScreen.Write('0123456789');
  FScreen.Resize(12, 4);
  FScreen.Write('X');
  AssertEquals('0123456789X', FScreen.RowText(0));
  CheckCursor(11, 0);
end;

procedure TTermScreenTest.TestResizeHeightWrapPending;
begin
  { Only the height changed: the wrap waiting at the right edge still
    waits, and the next character starts the next row. }
  FScreen.Write('0123456789');
  FScreen.Resize(10, 6);
  FScreen.Write('X');
  AssertEquals('0123456789', FScreen.RowText(0));
  AssertEquals('X', FScreen.RowText(1));
  CheckCursor(1, 1);
  FScreen.Write(Esc + '[2J' + Esc + '[H0123456789');
  FScreen.Resize(10, 2);
  FScreen.Write('X');
  AssertEquals('0123456789', FScreen.RowText(0));
  AssertEquals('X', FScreen.RowText(1));
  CheckCursor(1, 1);
end;

procedure TTermScreenTest.TestResizeAltScreen;
var
  Mode: string;
begin
  FScreen.Write('1'#13#10'2'#13#10'3'#13#10'4');
  FScreen.Write(Esc + '[?1049h');
  { Smaller while vim is up: the main screen keeps its cursor's line,
    the lines over it go to the history, as without vim. }
  FScreen.Resize(10, 2);
  FScreen.Write(Esc + '[?1049l');
  CheckRows(['3', '4']);
  CheckCursor(1, 1);
  AssertEquals(2, FScreen.HistoryCount);
  { Larger again: they come back. }
  FScreen.Write(Esc + '[?1049h');
  FScreen.Resize(10, 4);
  FScreen.Write(Esc + '[?1049l');
  CheckRows(['1', '2', '3', '4']);
  CheckCursor(1, 3);
  AssertEquals(0, FScreen.HistoryCount);
  { 47 and 1047 save no cursor: the main screen's row is still known,
    wherever the program's own cursor is. }
  for Mode in TStringArray.Create('47', '1047') do
  begin
    FScreen.Resize(10, 4);
    FScreen.Write(Esc + '[H' + Esc + '7' + Esc + '[4;2H' + Esc + '[?' + Mode + 'h' + Esc + '[H');
    FScreen.Resize(10, 2);
    FScreen.Write(Esc + '[?' + Mode + 'l');
    CheckRows(['3', '4']);
  end;
end;

procedure TTermScreenTest.TestEraseWide;
begin
  { The cursor on a wide character's tail: erasing to the end takes the
    head too. }
  FScreen.Write('a日b' + Esc + '[3G' + Esc + '[K');
  AssertEquals('a', FScreen.RowText(0));
  { ECH over the tail of one and the head of another: both go whole. }
  FScreen.Write(Esc + '[2;1Ha日本b' + Esc + '[2;3H' + Esc + '[2X');
  AssertEquals('a    b', FScreen.RowText(1));
end;

procedure TTermScreenTest.TestWideEdits;
begin
  { Inserting at a wide character's head moves it whole. }
  FScreen.Write('日a' + Esc + '[1G' + Esc + '[@');
  AssertEquals(' 日a', FScreen.RowText(0));
  { A wide character that wraps over the tail of another in the last
    column takes that one's head too. }
  FScreen.Write(Esc + '[2;1H12345678日' + Esc + '[2;10H字');
  AssertEquals('12345678', FScreen.RowText(1));
  AssertEquals('字', FScreen.RowText(2));
  { VS16 widening a character onto the head of a wide one clears that
    one's tail too. }
  FScreen.Write(Esc + '[4;1H' + Esc + '[2K♥日' + Esc + '[4;2H'#$EF#$B8#$8F);
  AssertEquals(2, FScreen.CursorX);
  AssertTrue('no tail left', FScreen[3]^.Cells[2].Ch <> TermWideTail);
end;

procedure TTermScreenTest.TestTabsAtTheEdge;
begin
  { A tab with a wrap due keeps it: X starts the next line. }
  FScreen.Write('0123456789'#9'X');
  AssertEquals('0123456789', FScreen.RowText(0));
  AssertEquals('X', FScreen.RowText(1));
  FScreen.Write(Esc + '[H0123456789' + Esc + '[IY');
  AssertEquals('Y', FScreen.RowText(1));
  { A huge count stops at the edge (Param cuts it at 65535, so the
    count bounds the work without a clock to measure it). }
  FScreen.Write(Esc + '[999999999I');
  CheckCursor(9, 1);
  FScreen.Write(Esc + '[999999999Z');
  CheckCursor(0, 1);
  { A wrap due that was saved is not due on a wider screen since: the
    next character goes on the row, not under it. }
  FScreen.Write(Esc + '[2J' + Esc + '[H0123456789' + Esc + '7');
  FScreen.Resize(20, 4);
  FScreen.Write(Esc + '8Z');
  AssertEquals('', FScreen.RowText(1));
  AssertEquals('012345678Z', FScreen.RowText(0));
  FScreen.Resize(10, 4);
  FScreen.Write(Esc + '[2J');
end;

procedure TTermScreenTest.TestRestoreInRegion;
begin
  { Saved at the top in origin mode, restored after the region moved
    down: inside the region, as in xterm. }
  FScreen.Write(Esc + '[?6h' + Esc + '7' + Esc + '[2;4r' + Esc + '8');
  CheckCursor(0, 1);
  FScreen.Write(Esc + '[6n');
  AssertEquals(Esc + '[1;1R', FScreen.TakeResponse);
  { A joiner written before a restore does not glue the next character
    onto the cell before the restored place. }
  FScreen.Write(Esc + '[?6l' + Esc + '[r' + Esc + '[2J' + Esc + '[3;3H' + Esc + '7' +
    Esc + '[H' + 'A' + #$E2#$80#$8D + Esc + '8' + 'B');
  AssertEquals('  B', FScreen.RowText(2));
  CheckCursor(3, 2);
  { The wrap saved at the right edge still comes back. }
  FScreen.Write(Esc + '[2J' + Esc + '[H' + '0123456789' + Esc + '7' + Esc + '[H' + Esc + '8' + 'x');
  AssertEquals('x', FScreen.RowText(1));
end;

procedure TTermScreenTest.TestWriteSome;
var
  Whole: TGittanTermScreen;
  S, Rest: string;
  i, N, Calls: integer;
begin
  { Short commands that each write the whole screen: WriteSome stops
    once it wrote its cells and says how far it read, and the rest read
    later gives what one Write gives, also when it stops in the middle
    of a sequence. }
  S := '';
  for i := 1 to 50 do
    S := S + Esc + '#8' + Esc + '[2J' + Esc + '[H' + 'row' + IntToStr(i) + #13#10 +
      Esc + '[31m' + 'å' + Esc + '[0m';
  Whole := TGittanTermScreen.Create(FScreen.Cols, FScreen.Rows);
  try
    Whole.Write(S);
    Rest := S;
    Calls := 0;
    while Rest <> '' do
    begin
      N := FScreen.WriteSome(Rest, FScreen.Cols * FScreen.Rows);
      AssertTrue('reads a byte at least', N >= 1);
      AssertTrue('no more than there is', N <= Length(Rest));
      Delete(Rest, 1, N);
      Inc(Calls);
    end;
    { A screen's cells a call, and a hundred commands that each write
      them: about a call for each. }
    AssertTrue('stops by the cells written: ' + IntToStr(Calls), Calls >= 50);
    for i := 0 to FScreen.Rows - 1 do
      AssertEquals('row ' + IntToStr(i), Whole.RowText(i), FScreen.RowText(i));
    AssertEquals(Whole.CursorX, FScreen.CursorX);
    AssertEquals(Whole.CursorY, FScreen.CursorY);
  finally
    Whole.Free;
  end;
  { No cells to write, and it still reads a byte each call; with some,
    the command that writes more is read to its end, and plain text,
    which costs nothing, whole. }
  FScreen.Reset;
  AssertEquals(1, FScreen.WriteSome(Esc + '[2J', 0));
  AssertEquals(3, FScreen.WriteSome('[2J' + Esc + '[2J', 1));
  AssertEquals(4, FScreen.WriteSome(Esc + '[2J', 1));
  AssertEquals(5, FScreen.WriteSome('hello', 1));
  AssertEquals('hello', FScreen.RowText(0));
end;

procedure TTermScreenTest.TestLimits;
const
  { 500 when RIS filled the credit again, every REP its screen. }
  RisPushed = 429;
var
  S: string;
  i: integer;
  Pushed: int64;
begin
  { Thousands of accents on one character: a few kept, quickly. }
  S := 'a';
  for i := 1 to 10000 do
    S := S + #$CC#$81;
  FScreen.Write(S);
  AssertTrue(Length(FScreen.CellText(FScreen[0]^.Cells[0])) <= 64);
  AssertEquals('a'#$CC#$81, Copy(FScreen.CellText(FScreen[0]^.Cells[0]), 1, 3));
  { A title of multibyte characters is cut at the limit too. }
  S := '';
  for i := 1 to 5000 do
    S := S + 'å';
  FScreen.Write(Esc + ']0;' + S + #7);
  AssertTrue(Length(FScreen.Title) <= 4096);
  { A sequence of a megabyte of parameters keeps at most a few hundred
    of them, and ends at its final byte as any does. }
  FScreen.Reset;
  FScreen.Write(Esc + '[' + StringOfChar('1', 1000000) + ';' +
    StringOfChar(' ', 1000000) + 'm' + 'ok');
  CheckRows(['ok', '', '', '']);
  { The highest count there is: the cursor stops at the edge and does
    not come around to a place before the row. }
  FScreen.Reset;
  FScreen.Write('ab' + Esc + '[2147483647C');
  CheckCursor(9, 0);
  FScreen.Write(Esc + '[2K' + Esc + '[1;2H' + Esc + '[2147483647B');
  CheckCursor(1, 3);
  FScreen.Write(Esc + '[1;2H' + Esc + '[2147483647E');
  CheckCursor(0, 3);
  FScreen.Write(Esc + '[1;2H' + Esc + '[2147483647a' + Esc + '[2147483647e');
  CheckCursor(9, 3);
  FScreen.Write(Esc + '[1;2Hxyz' + Esc + '[1;2H' + Esc + '[2147483647X');
  CheckRows(['', '', '', '']);
  FScreen.Write(Esc + '[1;2H' + Esc + '[2147483647@' + Esc + '[2147483647P' +
    Esc + '[2147483647L' + Esc + '[2147483647M' + Esc + '[2147483647S' +
    Esc + '[2147483647T' + Esc + '[2147483647;2147483647H');
  CheckCursor(9, 3);
  FScreen.Write(Esc + '[2;3r' + Esc + '[?6h' + Esc + '[2147483647;1H');
  CheckCursor(0, 2);
  { Many REPs in one write end soon and fill the screen; without
    autowrap one row's worth is all they write. Restart, not Reset:
    RIS leaves what REP may write as it was. }
  FScreen.Restart;
  FScreen.Write('a' + Esc + '[65535b' + Esc + '[65535b');
  CheckRows(['aaaaaaaaaa', 'aaaaaaaaaa', 'aaaaaaaaaa', 'a']);
  { Four screens to start with and four characters a byte after that:
    3329 characters, 329 lines up, not the 4001 the counts ask for. }
  FScreen.Restart;
  Pushed := FScreen.LinesPushed;
  S := 'a';
  for i := 1 to 100 do
    S := S + Esc + '[65535b';
  FScreen.Write(S);
  AssertEquals(329, FScreen.LinesPushed - Pushed);
  { The same bytes a byte at a time: the same, however the reads cut
    them. }
  FScreen.Restart;
  Pushed := FScreen.LinesPushed;
  for i := 1 to Length(S) do
    FScreen.Write(S[i]);
  AssertEquals(329, FScreen.LinesPushed - Pushed);
  { RIS between the REPs fills nothing again: the credit spent stays
    spent, so RIS and REP in turn write what the bytes allow, not four
    screens each time. }
  FScreen.Restart;
  Pushed := FScreen.LinesPushed;
  S := '';
  for i := 1 to 100 do
    S := S + Esc + 'c' + 'a' + Esc + '[65535b' + Esc + '[65535b';
  FScreen.Write(S);
  AssertEquals(RisPushed, FScreen.LinesPushed - Pushed);
  FScreen.Restart;
  FScreen.Write(Esc + '[?7la' + Esc + '[50b');
  CheckRows(['aaaaaaaaaa', '', '', '']);
  CheckCursor(9, 0);
end;

procedure TTermScreenTest.TestVersion;
var
  V: QWord;
begin
  { A cursor move alone is drawn. }
  V := FScreen.Version;
  FScreen.Write(Esc + '[2;1H');
  AssertTrue('CSI', FScreen.Version <> V);
  V := FScreen.Version;
  FScreen.Write(Esc + 'M');
  AssertTrue('ESC', FScreen.Version <> V);
  { So are the cursor's shape (DECSCUSR) and a soft reset (DECSTR),
    which may show the cursor again. }
  V := FScreen.Version;
  FScreen.Write(Esc + '[5 q');
  AssertTrue('DECSCUSR', FScreen.Version <> V);
  V := FScreen.Version;
  FScreen.Write(Esc + '[!p');
  AssertTrue('DECSTR', FScreen.Version <> V);
end;

procedure TTermScreenTest.TestLineDrawing;
begin
  FScreen.Write(Esc + '(0lqk' + Esc + '(Bq');
  AssertEquals('┌─┐q', FScreen.RowText(0));
  { SO and SI switch to G1 and back. }
  FScreen.Write(Esc + ')0'#14'x'#15'x');
  AssertEquals('┌─┐q│x', FScreen.RowText(0));
end;

procedure TTermScreenTest.TestSplitInput;
begin
  FScreen.Write(Esc);
  FScreen.Write('[3');
  FScreen.Write('1mr');
  AssertEquals(1, FScreen[0]^.Cells[0].Style.Fore);
  FScreen.Write(#$E6);
  FScreen.Write(#$97);
  FScreen.Write(#$A5'!');
  AssertEquals('r日!', FScreen.RowText(0));
  { A broken character is shown as U+FFFD. }
  FScreen.Write(#$E6'x');
  AssertEquals('r日!'#$EF#$BF#$BD'x', FScreen.RowText(0));
  { So is half of a surrogate pair, a character spelled longer than
    it need be and one past the last there is. }
  FScreen.Write(#13 + Esc + '[2K' + #$ED#$A0#$80 + #$E0#$80#$AF + #$F4#$90#$80#$80 + '.');
  AssertEquals(#$EF#$BF#$BD#$EF#$BF#$BD#$EF#$BF#$BD'.', FScreen.RowText(0));
end;

procedure TTermScreenTest.TestOsc;
var
  Host: string;
begin
  FScreen.Write(Esc + ']0;my title'#7'a');
  AssertEquals('my title', FScreen.Title);
  FScreen.Write(Esc + ']2;åäö' + Esc + '\b');
  AssertEquals('åäö', FScreen.Title);
  { The shell names this machine; a folder on another is none here. }
  Host := TermLocalHost;
  TermLocalHost := 'host';
  try
    FScreen.Write(Esc + ']7;file://host/Users/me/my%20repo' + Esc + '\');
    AssertEquals('/Users/me/my repo', FScreen.WorkDir);
    AssertFalse(FScreen.WorkRemote);
    { A shell over ssh says it is on another host: no folder here. }
    FScreen.Write(Esc + ']7;file://other/tmp' + Esc + '\');
    AssertEquals('', FScreen.WorkDir);
    AssertTrue(FScreen.WorkRemote);
    FScreen.Write(Esc + ']7;file://host/tmp' + Esc + '\');
    AssertEquals('/tmp', FScreen.WorkDir);
    AssertFalse(FScreen.WorkRemote);
    { The scheme in capitals is the same address. }
    FScreen.Write(Esc + ']7;FILE://other/tmp' + Esc + '\');
    AssertEquals('', FScreen.WorkDir);
    AssertTrue(FScreen.WorkRemote);
    FScreen.Write(Esc + ']7;File://host/Tmp' + Esc + '\');
    AssertEquals('/Tmp', FScreen.WorkDir);
    AssertFalse(FScreen.WorkRemote);
    FScreen.Write(Esc + ']7;file://host/tmp' + Esc + '\');
    { RIS (ESC c, what reset and tput reset send) leaves the shell
      where it was. }
    FScreen.Write(Esc + ']7;file://other/tmp' + Esc + '\');
    FScreen.Write(Esc + 'c');
    AssertTrue(FScreen.WorkRemote);
    FScreen.Write(Esc + ']7;file://host/tmp' + Esc + '\');
    FScreen.Reset;
    AssertEquals('/tmp', FScreen.WorkDir);
    { Another shell on the same screen has not said where it is. }
    FScreen.Write(Esc + ']7;file://other/tmp' + Esc + '\');
    FScreen.ForgetWorkDir;
    AssertFalse(FScreen.WorkRemote);
    FScreen.Write(Esc + ']7;file://host/tmp' + Esc + '\');
    FScreen.ForgetWorkDir;
    AssertEquals('', FScreen.WorkDir);
  finally
    TermLocalHost := Host;
  end;
  FScreen.Reset;
  AssertEquals('', FScreen.Title);
  FScreen.Write('ab');
  { Hyperlinks and DCS strings show nothing. }
  FScreen.Write(Esc + ']8;;http://x' + Esc + '\c' + Esc + ']8;;' + Esc + '\');
  FScreen.Write(Esc + 'P1$r0m' + Esc + '\d');
  AssertEquals('abcd', FScreen.RowText(0));
  { CAN and SUB end a string unread: the text after it shows, and an
    OSC cut off so does nothing. }
  FScreen.Write(Esc + ']0;before' + #7);
  FScreen.Write(#13 + Esc + '[2K' + Esc + 'Pq'#24'x');
  AssertEquals('x', FScreen.RowText(0));
  FScreen.Write(Esc + ']0;t'#24'y');
  AssertEquals('xy', FScreen.RowText(0));
  AssertEquals('before', FScreen.Title);
  FScreen.Write(Esc + ']0;t'#26'z' + Esc + 'Pq'#26'w');
  AssertEquals('xyzw', FScreen.RowText(0));
  AssertEquals('before', FScreen.Title);
end;

procedure TTermScreenTest.TestHyperlinks;
var
  R: PGittanTermRow;
  Host: string;
begin
  { The cells written between OSC 8 with an address and one without
    are the link's, a wide character's tail too. }
  FScreen.Write('a' + Esc + ']8;id=1;http://x/a;b' + Esc + '\b日' + Esc + ']8;;' + #7 + 'c');
  R := FScreen[0];
  AssertEquals('', FScreen.LinkText(R^.Cells[0].Link));
  AssertEquals('http://x/a;b', FScreen.LinkText(R^.Cells[1].Link));
  AssertEquals('http://x/a;b', FScreen.LinkText(R^.Cells[2].Link));
  AssertEquals('http://x/a;b', FScreen.LinkText(R^.Cells[3].Link));
  AssertEquals('', FScreen.LinkText(R^.Cells[4].Link));
  { An address too long to keep is no link, not a link to its start. }
  FScreen.Write(Esc + ']8;;http://x/' + StringOfChar('p', 5000) + #7 + 'e' + Esc + ']8;;' + #7);
  AssertTrue(FScreen[0]^.Cells[5].Link = 0);
  FScreen.Write(#8' '#8);
  { The same address again is the same link, and erasing takes it
    away. }
  FScreen.Write(Esc + ']8;;http://x/a;b' + #7 + 'd' + Esc + ']8;;' + #7);
  R := FScreen[0];
  AssertTrue(R^.Cells[5].Link = R^.Cells[1].Link);
  FScreen.Write(Esc + '[2K');
  AssertTrue(FScreen[0]^.Cells[1].Link = 0);
  { A reset ends a link left open. }
  FScreen.Write(Esc + ']8;;http://y' + #7 + Esc + 'c' + 'e');
  AssertTrue(FScreen[0]^.Cells[0].Link = 0);
  { The screen filled for lining up (DECALN) holds no link. }
  FScreen.Write(Esc + '[H' + Esc + ']8;;http://z' + #7 + 'f' + Esc + ']8;;' + #7);
  AssertTrue(FScreen[0]^.Cells[0].Link <> 0);
  FScreen.Write(Esc + '#8');
  AssertEquals('EEEEEEEEEE', FScreen.RowText(0));
  AssertTrue(FScreen[0]^.Cells[0].Link = 0);
  { A linked wide character cut by a narrower screen leaves a blank
    cell that is no link's. }
  FScreen.Write(Esc + '[2J' + Esc + '[1;9H' + Esc + ']8;;http://w' + #7 + '字' + Esc + ']8;;' + #7);
  AssertTrue(FScreen[0]^.Cells[8].Link <> 0);
  FScreen.Resize(9, 4);
  AssertEquals('', FScreen.RowText(0));
  AssertTrue(FScreen[0]^.Cells[8].Link = 0);
  FScreen.Resize(10, 4);
  AssertEquals('', FScreen.LinkText(99));
  { A reset keeps the links the history may still name; a new shell
    (Restart) starts with none, so the first address is the first
    link again. }
  FScreen.Write(Esc + ']8;;http://v' + #7 + 'g' + Esc + ']8;;' + #7 + Esc + 'c');
  AssertEquals('http://w', FScreen.LinkText(4));
  FScreen.Restart;
  AssertEquals('', FScreen.LinkText(4));
  FScreen.Write(Esc + ']8;;http://u' + #7 + 'h' + Esc + ']8;;' + #7);
  AssertEquals(1, integer(FScreen[0]^.Cells[0].Link));
  AssertEquals('http://u', FScreen.LinkText(1));
  AssertEquals('/tmp/a b', DecodeFileUrl('file:///tmp/a%20b'));
  AssertEquals('', DecodeFileUrl('http://x'));
  { The scheme in any case; the path kept as it is. }
  AssertEquals('/tmp/A b', DecodeFileUrl('FILE:///tmp/A%20b'));
  { Only this machine's paths: no host, localhost or its name, in any
    case and with or without a domain. }
  Host := TermLocalHost;
  TermLocalHost := 'mac';
  try
    AssertEquals('/tmp/x', DecodeFileUrl('file:///tmp/x'));
    AssertEquals('/tmp/x', DecodeFileUrl('file://localhost/tmp/x'));
    AssertEquals('/tmp/x', DecodeFileUrl('file://MAC/tmp/x'));
    AssertEquals('/tmp/x', DecodeFileUrl('file://mac.local/tmp/x'));
    AssertEquals('', DecodeFileUrl('file://other/tmp/x'));
    { Two names with a domain are compared whole, else by the first
      part; .local is no domain. }
    TermLocalHost := 'host.b.com';
    AssertEquals('', DecodeFileUrl('file://host.a.com/x'));
    AssertEquals('/x', DecodeFileUrl('file://host/x'));
    AssertEquals('/x', DecodeFileUrl('file://HOST.b.com/x'));
    AssertEquals('/x', DecodeFileUrl('file://host.local/x'));
    TermLocalHost := 'mac.lan';
    AssertEquals('/x', DecodeFileUrl('file://mac.local/x'));
    AssertEquals('/x', DecodeFileUrl('file://mac/x'));
    AssertEquals('', DecodeFileUrl('file://mac.other.lan/x'));
  finally
    TermLocalHost := Host;
  end;
end;

procedure TTermScreenTest.TestInsertDelete;
begin
  FScreen.Write('abcdef' + Esc + '[1;3H' + Esc + '[2@');
  AssertEquals('ab  cdef', FScreen.RowText(0));
  FScreen.Write(Esc + '[3P');
  AssertEquals('abdef', FScreen.RowText(0));
  FScreen.Write(Esc + '[4hXY' + Esc + '[4l');
  AssertEquals('abXYdef', FScreen.RowText(0));
  FScreen.Write('Z');
  AssertEquals('abXYZef', FScreen.RowText(0));
  { Pushed past the edge: lost. }
  FScreen.Write(Esc + '[1;1H' + Esc + '[5@');
  AssertEquals('     abXYZ', FScreen.RowText(0));
  { REP repeats the last character. }
  FScreen.Write(Esc + '[2;1H-' + Esc + '[4b');
  AssertEquals('-----', FScreen.RowText(1));
end;

procedure TTermScreenTest.TestTabs;
begin
  FScreen.Write('a'#9'b');
  CheckCursor(9, 0);
  AssertEquals('a       b', FScreen.RowText(0));
  FScreen.Write(Esc + '[2;1H' + Esc + '[3g' + Esc + '[1;4H' + Esc + 'H' +
    Esc + '[2;1H'#9'x');
  AssertEquals('   x', FScreen.RowText(1));
  FScreen.Write(Esc + '[Z');
  CheckCursor(3, 1);
end;

procedure TTermScreenTest.TestJoinerThenTab;
begin
  { A tab that moves the cursor ends what a joiner waited for: the
    next character goes at the tab stop. }
  FScreen.Write('a'#$E2#$80#$8D#9'b');
  AssertEquals('b', FScreen.CellText(FScreen[0]^.Cells[8]));
  CheckCursor(9, 0);
  FScreen.Write(Esc + '[2;1Ha'#$E2#$80#$8D + Esc + '[Ib');
  AssertEquals('b', FScreen.CellText(FScreen[1]^.Cells[8]));
  CheckCursor(9, 1);
  { At the last column the tab does not move it: the next character
    still joins. }
  FScreen.Write(Esc + '[3;1H0123456789'#$E2#$80#$8D#9'b');
  AssertEquals('9'#$E2#$80#$8D'b', FScreen.CellText(FScreen[2]^.Cells[9]));
  AssertEquals('', FScreen.RowText(3));
end;

procedure TTermScreenTest.TestJoinerThenScroll;
const
  Zwj = #$E2#$80#$8D;
begin
  { SU takes the joiner's row from under the cursor: the next character
    is one of its own, not lost on the blank cell. }
  FScreen.Write('A' + Zwj + Esc + '[S' + 'B');
  AssertEquals('A' + Zwj, FScreen.RowText(-1));
  AssertEquals(' B', FScreen.RowText(0));
  CheckCursor(2, 0);
  { SD puts another row there, whose character it does not join. }
  FScreen.Write(Esc + '[2J' + Esc + '[H' + 'X'#13#10'A' + Zwj + Esc + '[T' + 'B');
  CheckRows(['', 'XB', 'A' + Zwj]);
  AssertEquals('X', FScreen.CellText(FScreen[1]^.Cells[0]));
  AssertEquals('B', FScreen.CellText(FScreen[1]^.Cells[1]));
  { A wrap that was due there is over too: the row holds other text. }
  FScreen.Write(Esc + '[2J' + Esc + '[H' + '0123456789' + Esc + '[S' + 'X');
  AssertEquals('0123456789', FScreen.RowText(-1));
  AssertEquals('         X', FScreen.RowText(0));
  AssertFalse(FScreen[0]^.Wrapped);
  { A cursor outside the region is on the row it was on: the joiner
    still waits, either way. }
  FScreen.Write(Esc + '[2J' + Esc + '[2;4r' + 'A' + Zwj + Esc + '[S' + 'B');
  AssertEquals('A' + Zwj + 'B', FScreen.CellText(FScreen[0]^.Cells[0]));
  FScreen.Write(Esc + '[H' + Esc + '[K' + 'A' + Zwj + Esc + '[T' + 'B');
  AssertEquals('A' + Zwj + 'B', FScreen.CellText(FScreen[0]^.Cells[0]));
  { Another screen under the cursor (47, 1047) ends it as well. }
  FScreen.Write(Esc + '[r' + Esc + '[2J' + Esc + '[H' + 'A' + Zwj + Esc + '[?47h' + 'B');
  AssertEquals(' B', FScreen.RowText(0));
  FScreen.Write(Esc + '[?47l');
  AssertEquals('A' + Zwj, FScreen.RowText(0));
end;

procedure TTermScreenTest.TestModes;
begin
  AssertTrue(FScreen.CursorVisible);
  FScreen.Write(Esc + '[?25l' + Esc + '[?1h' + Esc + '[?2004h' + Esc + '[?1002h' +
    Esc + '[?1006h' + Esc + '=' + Esc + '[5 q');
  AssertFalse(FScreen.CursorVisible);
  AssertTrue(FScreen.AppCursorKeys);
  AssertTrue(FScreen.BracketedPaste);
  AssertTrue(FScreen.Mouse = tmDrag);
  AssertTrue(FScreen.MouseSgr);
  AssertTrue(FScreen.AppKeypad);
  AssertEquals(5, FScreen.CursorShape);
  FScreen.Write(Esc + 'c');
  AssertTrue(FScreen.CursorVisible);
  AssertFalse(FScreen.AppCursorKeys);
  AssertTrue(FScreen.Mouse = tmNone);
  { Mode 9 asks for the presses alone. }
  FScreen.Write(Esc + '[?9h');
  AssertTrue(FScreen.Mouse = tmX10);
  FScreen.Write(Esc + '[?9l');
  AssertTrue(FScreen.Mouse = tmNone);
  { A wrap due when autowrap is turned off does not come: the next
    character goes over the last column. }
  FScreen.Write(StringOfChar('a', 10) + Esc + '[?7l' + 'b');
  CheckRows(['aaaaaaaaab', '', '', '']);
  CheckCursor(9, 0);
  FScreen.Write(Esc + '[?7h' + Esc + '[H' + Esc + '[2K');
  { Without autowrap the last column is written over. }
  FScreen.Write(Esc + '[?7l0123456789ab');
  AssertEquals('012345678b', FScreen.RowText(0));
  CheckCursor(9, 0);
  { The cursor is on the cell written last then, which a combining
    character goes into; after a move it is the one before again. }
  FScreen.Write(#$CC#$8A);
  AssertEquals('b'#$CC#$8A, FScreen.CellText(FScreen[0]^.Cells[9]));
  AssertEquals('8', FScreen.CellText(FScreen[0]^.Cells[8]));
  FScreen.Write(Esc + '[1;10H'#$CC#$8A);
  AssertEquals('8'#$CC#$8A, FScreen.CellText(FScreen[0]^.Cells[8]));
  FScreen.Write(Esc + '[?7h');
  { The bell rings, and shows nothing. }
  FScreen.Write(#7);
  AssertEquals(1, FScreen.Bells);
end;

procedure TTermScreenTest.TestCharWidth;
begin
  AssertEquals(1, TermCharWidth(Ord('a')));
  AssertEquals(1, TermCharWidth($E5));
  AssertEquals(0, TermCharWidth($0301));
  AssertEquals(2, TermCharWidth($65E5));
  AssertEquals(2, TermCharWidth($AC00));
  AssertEquals(2, TermCharWidth($1F600));
  AssertEquals(0, TermCharWidth($FE0F));
  AssertEquals(1, TermCharWidth($2500));
  { Hebrew points are marks, its punctuation among them is not. }
  AssertEquals(0, TermCharWidth($05BF));
  AssertEquals(1, TermCharWidth($05C0));
  AssertEquals(0, TermCharWidth($05C1));
  AssertEquals(0, TermCharWidth($05C2));
  AssertEquals(1, TermCharWidth($05C3));
  AssertEquals(0, TermCharWidth($05C4));
  AssertEquals(0, TermCharWidth($05C5));
  AssertEquals(1, TermCharWidth($05C6));
  AssertEquals(0, TermCharWidth($05C7));
  { The Quran's marks, without the signs and letters among them. }
  AssertEquals(0, TermCharWidth($06D6));
  AssertEquals(0, TermCharWidth($06DC));
  AssertEquals(1, TermCharWidth($06DD));
  AssertEquals(1, TermCharWidth($06DE));
  AssertEquals(0, TermCharWidth($06DF));
  AssertEquals(0, TermCharWidth($06E4));
  AssertEquals(1, TermCharWidth($06E5));
  AssertEquals(1, TermCharWidth($06E6));
  AssertEquals(0, TermCharWidth($06E7));
  AssertEquals(0, TermCharWidth($06E8));
  AssertEquals(1, TermCharWidth($06E9));
  AssertEquals(0, TermCharWidth($06EA));
  AssertEquals(0, TermCharWidth($06ED));
  { Devanagari's avagraha is a letter between its signs. }
  AssertEquals(0, TermCharWidth($093C));
  AssertEquals(1, TermCharWidth($093D));
  AssertEquals(0, TermCharWidth($093E));
  AssertEquals(0, TermCharWidth($094F));
  AssertEquals('日', TermUtf8($65E5));
  AssertEquals('😀', TermUtf8($1F600));
end;

procedure TTermScreenTest.TestResizeSavedWrap;
begin
  { A cursor saved with a wrap due at a column the screen loses: back,
    it stands on the new last column with no wrap, so the next
    character goes there. }
  FScreen.Write('0123456789' + Esc + '7');
  FScreen.Resize(8, 4);
  FScreen.Write(Esc + '8X');
  AssertEquals('0123456X', FScreen.RowText(0));
  AssertEquals('', FScreen.RowText(1));
  CheckCursor(7, 0);
  { Saved with a wrap due on a row the resize moves into the history:
    back on the top row, the next character goes to its last column,
    not to the row under it. }
  FScreen.Free;
  FScreen := TGittanTermScreen.Create(10, 4, 100);
  FScreen.Write('0123456789' + Esc + '7' + Esc + '[4;1H');
  FScreen.Resize(10, 2);
  FScreen.Write(Esc + '8X');
  AssertEquals('X', FScreen.CellText(FScreen[0]^.Cells[9]));
  AssertEquals('', FScreen.RowText(1));
  CheckCursor(9, 0);
end;

procedure TTermScreenTest.TestResizeCutCursorRow;
begin
  { The alternate screen cut under the cursor, at the same width: the
    wrap due on the row cut off, and its last character, are gone. }
  FScreen.Write(Esc + '[?1049h' + Esc + '[2;1Hrow1abcdeZ' + Esc + '[4;1H0123456789');
  FScreen.Resize(10, 2);
  CheckCursor(9, 1);
  FScreen.Write(#$CC#$81);
  AssertEquals('Z', FScreen.CellText(FScreen[1]^.Cells[9]));
  FScreen.Write('Q');
  AssertEquals('', FScreen.RowText(0));
  AssertEquals('Q', FScreen.CellText(FScreen[1]^.Cells[9]));
  CheckCursor(9, 1);
end;

procedure TTermScreenTest.TestOscCut;
var
  Host: string;
begin
  Host := TermLocalHost;
  TermLocalHost := 'host';
  try
    FScreen.Write(Esc + ']7;file://host/tmp' + Esc + '\');
    AssertEquals('/tmp', FScreen.WorkDir);
    AssertFalse(FScreen.WorkUnknown);
    { A folder too long to keep: the shell has left /tmp for one not
      known. }
    FScreen.Write(Esc + ']7;file://host/' + StringOfChar('a', 5000) + Esc + '\');
    AssertEquals('', FScreen.WorkDir);
    AssertFalse(FScreen.WorkRemote);
    AssertTrue(FScreen.WorkUnknown);
    { RIS keeps it, a folder named again ends it. }
    FScreen.Write(Esc + 'c');
    AssertTrue(FScreen.WorkUnknown);
    FScreen.Write(Esc + ']7;file://host/tmp' + Esc + '\');
    AssertEquals('/tmp', FScreen.WorkDir);
    AssertFalse(FScreen.WorkUnknown);
    { So do another host and the next shell. }
    FScreen.Write(Esc + ']7;file://host/' + StringOfChar('a', 5000) + Esc + '\');
    FScreen.Write(Esc + ']7;file://other/tmp' + Esc + '\');
    AssertTrue(FScreen.WorkRemote);
    AssertFalse(FScreen.WorkUnknown);
    FScreen.Write(Esc + ']7;file://host/' + StringOfChar('a', 5000) + Esc + '\');
    FScreen.ForgetWorkDir;
    AssertFalse(FScreen.WorkUnknown);
    AssertEquals('', FScreen.WorkDir);
  finally
    TermLocalHost := Host;
  end;
end;

procedure TTermScreenTest.TestStringEnds;
begin
  { BEL ends an OSC string only: an APC or a DCS goes on to ST, CAN or
    SUB, its text after the BEL unshown. }
  FScreen.Write(Esc + '_a'#7'b' + Esc + '\c');
  AssertEquals('c', FScreen.RowText(0));
  FScreen.Write(#13 + Esc + '[2K' + Esc + 'Px'#7'y'#24'z');
  AssertEquals('z', FScreen.RowText(0));
  FScreen.Write(#13 + Esc + '[2K' + Esc + '^x'#7'y'#26'w' + Esc + 'Xx'#7'y' + Esc + '\v');
  AssertEquals('wv', FScreen.RowText(0));
  { An ESC right before the ST: the second one starts it. }
  FScreen.Write(#13 + Esc + '[2K' + Esc + 'Px' + Esc + Esc + '\u');
  AssertEquals('u', FScreen.RowText(0));
end;

procedure TTermScreenTest.TestEraseMoved;
var
  First, Last: int64;
begin
  { ED 2 (clear) blanks the rows under the same numbers: they hold
    other text, as after a reset. }
  FScreen.Write('x'#13#10'y'#13#10'z'#13#10'w'#13#10);
  FScreen.TakeMoved(First, Last);
  FScreen.Write(Esc + '[2J');
  AssertTrue('clear', FScreen.TakeMoved(First, Last));
  AssertEquals(FScreen.LinesPushed, First);
  AssertEquals(FScreen.LinesPushed + FScreen.Rows - 1, Last);
  AssertFalse('asked once', FScreen.TakeMoved(First, Last));
  { DECALN fills every row with E's. }
  FScreen.Write(Esc + '#8');
  AssertTrue('decaln', FScreen.TakeMoved(First, Last));
  AssertEquals(FScreen.LinesPushed, First);
  AssertEquals(FScreen.LinesPushed + FScreen.Rows - 1, Last);
  { A row that wrapped before is a line of its own after it. }
  FScreen.Reset;
  FScreen.Write('0123456789ab');
  AssertTrue('wrapped', FScreen[0]^.Wrapped);
  FScreen.Write(Esc + '#8');
  AssertFalse('decaln ends the row', FScreen[0]^.Wrapped);
  AssertEquals('EEEEEEEEEE' + LineEnding + 'EEEEEEEEEE', FScreen.TextRange(0, 0, 1, 10));
  { Nor does the history's last line go on into the first row. }
  FScreen.Reset;
  FScreen.Write('0123456789ab'#13#10'c'#13#10'd'#13#10'e');
  AssertTrue('in the history, wrapped', FScreen[-1]^.Wrapped);
  FScreen.Write(Esc + '#8');
  AssertFalse('decaln ends the history''s line', FScreen[-1]^.Wrapped);
  AssertEquals('0123456789' + LineEnding + 'EEEEEEEEEE', FScreen.TextRange(-1, 0, 0, 10));
end;

initialization
  RegisterTest(TTermScreenTest);
end.
