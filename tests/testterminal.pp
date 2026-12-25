unit testterminal;

{** Tests of gittan.terminal: what a hook writes for a terminal, read
  into lines and styles. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.terminal;

type
  TTerminalTest = class(TTestCase)
  private
    FTerminal: TGittanTerminal;
    procedure CheckSpan(ALine, AIndex: integer; const AText: string; AFore: longint;
      AAttrs: TGittanTermAttrs = []);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestPlain;
    procedure TestColors;
    procedure TestExtendedColors;
    procedure TestIncompleteColors;
    procedure TestAttributes;
    procedure TestSplitSequence;
    procedure TestOtherSequences;
    procedure TestReturnTabBackspace;
    procedure TestPaletteRGB;
    procedure TestTextRange;
    procedure TestCharacters;
    procedure TestWrapAt;
    procedure TestWordAt;
  end;

implementation

procedure TTerminalTest.SetUp;
begin
  FTerminal := TGittanTerminal.Create;
end;

procedure TTerminalTest.TearDown;
begin
  FTerminal.Free;
end;

procedure TTerminalTest.CheckSpan(ALine, AIndex: integer; const AText: string;
  AFore: longint; AAttrs: TGittanTermAttrs);
var
  Line: TGittanTermLine;
begin
  Line := FTerminal[ALine];
  AssertTrue('span ' + IntToStr(AIndex), AIndex < Length(Line.Spans));
  with Line.Spans[AIndex] do
  begin
    AssertEquals('text', AText, Copy(Line.Text, Start, Len));
    AssertEquals('fore', AFore, Style.Fore);
    AssertTrue('attrs', Style.Attrs = AAttrs);
  end;
end;

procedure TTerminalTest.TestPlain;
begin
  FTerminal.Append('one'#10'two'#10);
  AssertEquals(3, FTerminal.Count);
  AssertEquals('one', FTerminal[0].Text);
  AssertEquals('', FTerminal[2].Text);
  AssertEquals('one'#10'two'#10, FTerminal.PlainText);
  CheckSpan(0, 0, 'one', TermDefault);
  AssertEquals('ok', TerminalPlainText(#27'[32mok'#27'[0m'));
end;

procedure TTerminalTest.TestColors;
begin
  { husky and lint-staged: a red cross, then plain text; the style goes
    on over the line end. }
  FTerminal.Append(#27'[31m✖'#27'[39m eslint'#10#27'[1;93mwarn'#10'still'#27'[m.');
  CheckSpan(0, 0, '✖', 1);
  CheckSpan(0, 1, ' eslint', TermDefault);
  CheckSpan(1, 0, 'warn', 11, [taBold]);
  CheckSpan(2, 0, 'still', 11, [taBold]);
  CheckSpan(2, 1, '.', TermDefault);
  FTerminal.Clear;
  FTerminal.Append(#27'[44;97mx'#27'[49my');
  AssertEquals(4, FTerminal[0].Spans[0].Style.Back);
  CheckSpan(0, 0, 'x', 15);
  AssertEquals(TermDefault, FTerminal[0].Spans[1].Style.Back);
end;

procedure TTerminalTest.TestExtendedColors;
begin
  FTerminal.Append(#27'[38;5;208ma'#27'[38;2;10;20;30mb'#27'[38:2::1:2:3mc' +
    #27'[38:5:42md'#27'[48;2;255;0;0;1me');
  CheckSpan(0, 0, 'a', 208);
  CheckSpan(0, 1, 'b', TermRGB or $0A141E);
  CheckSpan(0, 2, 'c', TermRGB or $010203);
  CheckSpan(0, 3, 'd', 42);
  CheckSpan(0, 4, 'e', 42, [taBold]);
  AssertEquals(TermRGB or $FF0000, FTerminal[0].Spans[4].Style.Back);
end;

procedure TTerminalTest.TestIncompleteColors;
var
  Style: TGittanTermStyle;
  Group: string;

  function From31(const AParams: string): TGittanTermStyle;
  begin
    Result := DefaultTermStyle;
    ApplyTermSgr(Result, '31');
    ApplyTermSgr(Result, AParams);
  end;

begin
  { A color cut short keeps the one before, and its numbers are not read
    as codes (2 would be dim). }
  Style := From31('38;2;10;20');
  AssertEquals(1, Style.Fore);
  AssertTrue(Style.Attrs = []);
  AssertEquals(1, From31('38;5').Fore);
  AssertEquals(1, From31('38').Fore);
  AssertEquals(1, From31('38:5').Fore);
  AssertEquals(1, From31('38:2:10:20').Fore);
  { A background cut short keeps the one set before it. }
  for Group in TStringArray.Create('48;2;1', '48;5', '48:2:10:20') do
  begin
    Style := From31('44');
    ApplyTermSgr(Style, Group);
    AssertEquals(Group, 1, Style.Fore);
    AssertEquals(Group, 4, Style.Back);
    AssertTrue(Group, Style.Attrs = []);
  end;
  { Whole ones still count, and what follows them too. }
  Style := From31('38;5;208;1');
  AssertEquals(208, Style.Fore);
  AssertTrue(Style.Attrs = [taBold]);
  AssertEquals(TermRGB or $0A141E, From31('38;2;10;20;30').Fore);
  AssertEquals(42, From31('38:5:42').Fore);
  Style := From31('58;2;1;2;3;1');
  AssertEquals(1, Style.Fore);
  AssertTrue(Style.Attrs = [taBold]);  { An empty index or channel is no 0: the color stays, and what follows
    is still read. }
  AssertEquals(1, From31('38;5;').Fore);
  AssertEquals(1, From31('38;2;1;;3').Fore);
  AssertEquals(1, From31('38:5:').Fore);
  AssertEquals(1, From31('38:2:1::3').Fore);
  Style := From31('38;5;;1');
  AssertEquals(1, Style.Fore);
  AssertTrue(Style.Attrs = [taBold]);
  AssertEquals(0, From31('38;5;0').Fore);
  { An empty color space is fine. }
  AssertEquals(TermRGB or $010203, From31('38:2::1:2:3').Fore);
end;

procedure TTerminalTest.TestAttributes;
begin
  FTerminal.Append(#27'[1;2;3;4;7;9ma'#27'[22;23mb'#27'[24;27;29mc');
  CheckSpan(0, 0, 'a', TermDefault, [taBold, taDim, taItalic, taUnderline, taInverse,
    taStrike]);
  CheckSpan(0, 1, 'b', TermDefault, [taUnderline, taInverse, taStrike]);
  CheckSpan(0, 2, 'c', TermDefault);
  { Hidden, double underline and overline, and their ends. }
  FTerminal.Clear;
  FTerminal.Append(#27'[8;21;53ma'#27'[28;55mb'#27'[24mc');
  CheckSpan(0, 0, 'a', TermDefault, [taHidden, taUnderline, taOverline]);
  CheckSpan(0, 1, 'b', TermDefault, [taUnderline]);
  CheckSpan(0, 2, 'c', TermDefault);
  { The underline's color, with ";", is read past whole: its numbers
    are not dim (2), italic (3) or underline (4). }
  FTerminal.Clear;
  FTerminal.Append(#27'[58;2;255;2;3;1ma'#27'[58;5;4;59mb'#27'[58:2::1:3:4mc');
  AssertEquals(1, Length(FTerminal[0].Spans));
  CheckSpan(0, 0, 'abc', TermDefault, [taBold]);
end;

procedure TTerminalTest.TestSplitSequence;
begin
  FTerminal.Append('a'#27);
  FTerminal.Append('[3');
  FTerminal.Append('2mb'#27']8;;https://x');
  FTerminal.Append('.invalid'#27'\c'#27']8;;'#7);
  AssertEquals('abc', FTerminal[0].Text);
  CheckSpan(0, 0, 'a', TermDefault);
  CheckSpan(0, 1, 'bc', 2);
end;

procedure TTerminalTest.TestOtherSequences;
begin
  { Erasing, the cursor hidden and shown, a private SGR, a charset and
    a bell: none of them shows. }
  FTerminal.Append(#27'[2K'#27'[1G'#27'[?25lok'#27'[?25h'#27'[>4;2m'#27'(B!'#7);
  AssertEquals('ok!', FTerminal.PlainText);
  CheckSpan(0, 0, 'ok!', TermDefault);
  { BEL ends an OSC only; a DCS runs on to ST, and CAN or SUB end any
    string. }
  AssertEquals('ab', TerminalPlainText('a'#27'Pq'#7'x'#27'\b'));
  AssertEquals('ok', TerminalPlainText(#27']0;t'#7'ok'));
  AssertEquals('ab', TerminalPlainText('a'#27'Px'#24'b'));
  AssertEquals('ab', TerminalPlainText('a'#27'_x'#26'b'));
  { Another ESC pair inside a DCS does not end it; in an OSC it does. }
  AssertEquals('ab', TerminalPlainText('a'#27'Pq'#27'Zx'#27'\b'));
  AssertEquals('ab', TerminalPlainText('a'#27'Pq'#27#24'b'));
  AssertEquals('ab', TerminalPlainText('a'#27']0;t'#27'Zb'));
  { An ESC right before the ST: the second one starts it. }
  AssertEquals('ab', TerminalPlainText('a'#27'Pq'#27#27'\b'));
  { ST split over two chunks. }
  FTerminal.Clear;
  FTerminal.Append('a'#27'Pq'#7'x'#27);
  FTerminal.Append('\b');
  AssertEquals('ab', FTerminal.PlainText);
  FTerminal.Clear;
  FTerminal.Append('a'#27'Pq'#27);
  FTerminal.Append('Zx'#27);
  FTerminal.Append('\b');
  AssertEquals('ab', FTerminal.PlainText);
end;

procedure TTerminalTest.TestReturnTabBackspace;
begin
  FTerminal.Append('Writing objects:  33%'#13'Writing');
  FTerminal.Append(' objects: 100%'#13#10'a'#9'b'#10'ab'#9'c'#10'xö'#8'y');
  AssertEquals('Writing objects: 100%'#10'a       b'#10'ab      c'#10'xy',
    FTerminal.PlainText);
  { A spinner redrawn in color: the old frame's span goes with it. }
  FTerminal.Clear;
  FTerminal.Append(#27'[36m-'#27'[0m'#13#27'[36m\'#27'[0m'#13'done');
  AssertEquals('done', FTerminal.PlainText);
  AssertEquals(1, Length(FTerminal[0].Spans));
  CheckSpan(0, 0, 'done', TermDefault);
end;

procedure TTerminalTest.TestPaletteRGB;
begin
  AssertEquals(0, TermPaletteRGB(16));
  AssertEquals($FFFFFF, TermPaletteRGB(231));
  AssertEquals($FF8700, TermPaletteRGB(208));
  AssertEquals($080808, TermPaletteRGB(232));
  AssertEquals($EEEEEE, TermPaletteRGB(255));
end;

procedure TTerminalTest.TestTextRange;
begin
  FTerminal.Append(#27'[31mone'#27'[0m two'#10'three'#10'four');
  AssertEquals('ne tw', FTerminal.TextRange(0, 2, 0, 7));
  AssertEquals('two'#10'three'#10'fo', FTerminal.TextRange(0, 5, 2, 3));
  AssertEquals(FTerminal.PlainText, FTerminal.TextRange(0, 1, 2, 5));
  AssertEquals('', FTerminal.TextRange(0, 3, 0, 3));
  AssertEquals('', FTerminal.TextRange(1, 1, 3, 1));
end;

procedure TTerminalTest.TestCharacters;
const
  { An accent of its own, a warning sign with its variation selector
    and a family of two joined. }
  Accent = 'e'#$CC#$81;
  Warning = #$E2#$9A#$A0#$EF#$B8#$8F;
  Family = #$F0#$9F#$91#$A9#$E2#$80#$8D#$F0#$9F#$91#$A7;
begin
  AssertEquals(4, TermCharNext(Accent + 'x', 1));
  AssertEquals(1, TermCharStart(Accent + 'x', 3));
  AssertEquals(7, TermCharNext(Warning + 'x', 1));
  AssertEquals(12, TermCharNext(Family + 'x', 1));
  AssertEquals(1, TermCharStart(Family + 'x', 9));
  AssertEquals(12, TermCharStart(Family + 'x', 12));
  AssertEquals(2, TermCharNext('a', 1));
  AssertEquals(2, TermCharNext('a', 2));
  AssertEquals(2, TermCharStart('a', 9));
  AssertEquals(1, TermCharStart('', 1));
end;

procedure TTerminalTest.TestWrapAt;
begin
  { Room for all of it. }
  AssertEquals(8, TermWrapAt('one two', 1, 8));
  { In a word: before it; at a space: after the spaces. }
  AssertEquals(5, TermWrapAt('one two', 1, 7));
  AssertEquals(6, TermWrapAt('one  two', 1, 4));
  { A word longer than the row is broken, under an indent too. }
  AssertEquals(5, TermWrapAt('abcdefgh', 1, 5));
  AssertEquals(6, TermWrapAt('  abcdefgh', 1, 6));
  AssertEquals(9, TermWrapAt('one abcdefgh', 5, 9));
  { An accent on the space goes with it. }
  AssertEquals(5, TermWrapAt('a '#$CC#$81'bbbb', 1, 7));
  AssertEquals(5, TermWrapAt('a '#$CC#$81'bbbb', 1, 2));
end;

procedure TTerminalTest.TestWordAt;
var
  A, B: integer;
begin
  TermWordAt('in (src/ö.ts:12:3) x', 8, A, B);
  AssertEquals('src/ö.ts:12:3', Copy('in (src/ö.ts:12:3) x', A, B - A));
  TermWordAt('in (a)', 4, A, B);
  AssertEquals('(', Copy('in (a)', A, B - A));
  TermWordAt('a '#$CC#$81'bbbb', 6, A, B);
  AssertEquals(5, A);
  AssertEquals(9, B);
  TermWordAt('ab', 3, A, B);
  AssertEquals('at the end', 0, B - A);
end;

initialization
  RegisterTest(TTerminalTest);
end.
