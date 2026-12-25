unit gittan.terminal;

{** Terminal text: what a program writes for a terminal, such as a git
  hook run with FORCE_COLOR, turned into lines of text with the colors
  and the bold, underline and the like its escape sequences ask for, as
  a terminal shows them, for a control to draw (TGittanConsole) or to
  copy without the sequences (PlainText).

  A carriage return starts the line over, as AppendTerminalText does,
  a tab goes to the next column that is a multiple of 8 and a backspace
  takes the character before it away. SGR sequences (ESC [ ... m) set
  the style: the 16 colors, the 256 of xterm, 24-bit ones (with ";" or
  ":" between the numbers), bold, dim, italic, underline (double, 21,
  as single), inverse, hidden, strike and overline; the underline's
  color (58) is read past and left out, as are blink, fonts and
  frames. Every other CSI sequence (cursor moves, erasing), OSC strings
  (titles, hyperlinks), the other ESC sequences and control characters
  are left out. Text comes in pieces with Append, and a sequence cut
  between two pieces is read on in the next. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

const
  {** The color of the view the text is drawn in, its text or its
    background. }
  TermDefault = -1;
  {** A color with this bit holds $RRGGBB in its low 24 bits; one
    without it from 0 to 255 is the xterm palette's: 0 to 7 the
    colors, 8 to 15 their bright ones, then the 6x6x6 cube and the 24
    grays. }
  TermRGB = $1000000;

type
  TGittanTermAttr = (taBold, taDim, taItalic, taUnderline, taInverse, taStrike,
    taHidden, taOverline);
  TGittanTermAttrs = set of TGittanTermAttr;

  TGittanTermStyle = record
    Fore, Back: longint;
    Attrs: TGittanTermAttrs;
  end;

  {** Len bytes of a line's Text from Start (1-based) in one style. }
  TGittanTermSpan = record
    Start, Len: integer;
    Style: TGittanTermStyle;
  end;

  {** A line, without its line end, and its spans, which cover Text in
    order. }
  TGittanTermLine = record
    Text: string;
    Spans: array of TGittanTermSpan;
  end;

  { TGittanTerminal }

  TGittanTerminal = class
  private
    type
    TState = (tsText, tsEsc, tsCsi, tsString, tsStringEsc, tsCharset);
  private
    FLines: array of TGittanTermLine;
    FCount: integer;
    FStyle: TGittanTermStyle;
    FState: TState;
    FParams: string;
    FIntermediate, FReturn: boolean;
    { The string read (tsString) is an OSC, which BEL ends too. }
    FOsc: boolean;
    { The characters (not bytes) in the last line, for tabs. }
    FColumn: integer;
    function GetLine(AIndex: integer): TGittanTermLine;
    procedure NewLine;
    procedure ClearLine;
    procedure AddText(const AText: string);
    procedure DeleteLastChar;
    procedure ApplySgr(const AParams: string);
  public
    constructor Create;
    procedure Clear;
    {** Reads AChunk on from where the text so far ended. }
    procedure Append(const AChunk: string);
    {** The lines; there is always one, the last perhaps empty. }
    property Count: integer read FCount;
    property Lines[AIndex: integer]: TGittanTermLine read GetLine; default;
    {** The lines' text with #10 between them, no sequences. }
    function PlainText: string;
    {** The text from byte AFrom of line ALine up to, not with, byte ATo
      of line ALast, the lines between them whole, #10 between them;
      '' when that is not in the text. }
    function TextRange(ALine, AFrom, ALast, ATo: integer): string;
  end;

{** The style of text no sequence has touched. }
function DefaultTermStyle: TGittanTermStyle;

function SameTermStyle(const A, B: TGittanTermStyle): boolean;

{** Changes AStyle as an SGR sequence (ESC [ AParams m) asks. }
procedure ApplyTermSgr(var AStyle: TGittanTermStyle; const AParams: string);

{** AText as a terminal shows it, without its escape sequences. }
function TerminalPlainText(const AText: string): string;

{** Where the character that byte APos of AText is in starts. A
  combining mark, a variation selector, a skin tone and what a
  zero-width joiner joins belong to the character before them. }
function TermCharStart(const AText: string; APos: integer): integer;

{** Where the character after the one at APos starts; past the end after
  the last. }
function TermCharNext(const AText: string; APos: integer): integer;

{** Where the next row starts when the row from AStart has room up to,
  not with, byte AEnd: after the last space, so a word stays whole, or at
  AEnd in a word longer than the row. The spaces at the break stay on
  the row they end. }
function TermWrapAt(const AText: string; AStart, AEnd: integer): integer;

{** The word around byte APos, from AFrom up to, not with, ATo, as a
  double click takes it: a path is one word. On what is no part of a
  word, that character alone. }
procedure TermWordAt(const AText: string; APos: integer; out AFrom, ATo: integer);

{** The $RRGGBB of xterm palette color AIndex from 16 to 255, the cube
  and the grays; the first 16 are the view's to choose. }
function TermPaletteRGB(AIndex: integer): longint;

implementation

uses
  Math;

const
  TabSize = 8;

function DefaultTermStyle: TGittanTermStyle;
begin
  Result.Fore := TermDefault;
  Result.Back := TermDefault;
  Result.Attrs := [];
end;

function SameTermStyle(const A, B: TGittanTermStyle): boolean;
begin
  Result := (A.Fore = B.Fore) and (A.Back = B.Back) and (A.Attrs = B.Attrs);
end;

function TerminalPlainText(const AText: string): string;
var
  Terminal: TGittanTerminal;
begin
  Terminal := TGittanTerminal.Create;
  try
    Terminal.Append(AText);
    Result := Terminal.PlainText;
  finally
    Terminal.Free;
  end;
end;

function TermPaletteRGB(AIndex: integer): longint;

  function Level(V: integer): integer;
  begin
    if V = 0 then
      Result := 0
    else
      Result := 55 + 40 * V;
  end;

var
  N, G: integer;
begin
  if AIndex >= 232 then
  begin
    G := 8 + 10 * (Min(AIndex, 255) - 232);
    Exit((G shl 16) or (G shl 8) or G);
  end;
  N := Max(AIndex, 16) - 16;
  Result := (Level(N div 36) shl 16) or (Level(N div 6 mod 6) shl 8) or Level(N mod 6);
end;

{ TGittanTerminal }

constructor TGittanTerminal.Create;
begin
  inherited Create;
  Clear;
end;

procedure TGittanTerminal.Clear;
begin
  FLines := nil;
  FCount := 0;
  FStyle := DefaultTermStyle;
  FState := tsText;
  FParams := '';
  FReturn := False;
  NewLine;
end;

function TGittanTerminal.GetLine(AIndex: integer): TGittanTermLine;
begin
  Result := FLines[AIndex];
end;

procedure TGittanTerminal.NewLine;
begin
  if FCount = Length(FLines) then
    SetLength(FLines, Max(16, 2 * FCount));
  FLines[FCount].Text := '';
  FLines[FCount].Spans := nil;
  Inc(FCount);
  FColumn := 0;
end;

procedure TGittanTerminal.ClearLine;
begin
  FLines[FCount - 1].Text := '';
  FLines[FCount - 1].Spans := nil;
  FColumn := 0;
end;

{ To the last line in the current style, the last span made longer when
  it has the style already. }
procedure TGittanTerminal.AddText(const AText: string);
var
  i, N: integer;
begin
  if AText = '' then
    Exit;
  with FLines[FCount - 1] do
  begin
    N := Length(Spans);
    if (N > 0) and SameTermStyle(Spans[N - 1].Style, FStyle) then
      Inc(Spans[N - 1].Len, Length(AText))
    else
    begin
      SetLength(Spans, N + 1);
      Spans[N].Start := Length(Text) + 1;
      Spans[N].Len := Length(AText);
      Spans[N].Style := FStyle;
    end;
    Text := Text + AText;
  end;
  for i := 1 to Length(AText) do
    if (Ord(AText[i]) and $C0) <> $80 then
      Inc(FColumn);
end;

{ The last character with its UTF-8 continuation bytes, out of the text
  and its last span. }
procedure TGittanTerminal.DeleteLastChar;
var
  Cut, N: integer;
begin
  with FLines[FCount - 1] do
  begin
    Cut := Length(Text);
    if Cut = 0 then
      Exit;
    while (Cut > 1) and ((Ord(Text[Cut]) and $C0) = $80) do
      Dec(Cut);
    N := Length(Text) - Cut + 1;
    SetLength(Text, Cut - 1);
    while N > 0 do
    begin
      if Spans[High(Spans)].Len <= N then
      begin
        Dec(N, Spans[High(Spans)].Len);
        SetLength(Spans, Length(Spans) - 1);
      end
      else
      begin
        Dec(Spans[High(Spans)].Len, N);
        N := 0;
      end;
    end;
  end;
  Dec(FColumn);
end;

procedure ApplyTermSgr(var AStyle: TGittanTermStyle; const AParams: string);
var
  Parts, Subs: TStringArray;
  i: integer;

  function Num(const S: string): integer;
  begin
    Result := StrToIntDef(S, 0);
  end;

  function Channel(const S: string): longint;
  begin
    Result := EnsureRange(Num(S), 0, 255);
  end;

  { An index or channels all given: an empty one is no 0, and the color
    then stays, as in xterm. }
  function Given(const A: array of string): boolean;
  var
    k: integer;
  begin
    for k := 0 to High(A) do
      if A[k] = '' then
        Exit(False);
    Result := True;
  end;

  { 38 and 48 with ";" between the numbers: 5;n or 2;r;g;b after them,
    which i is moved past; with one of them empty the color stays. Without
    them (cut short, or another kind) the color stays and the rest of the
    parameters are passed over, as in xterm, rather than read as codes of
    their own. }
  procedure Extended(var AColor: longint);
  begin
    if i + 1 <= High(Parts) then
      case Num(Parts[i + 1]) of
        5:
          if i + 2 <= High(Parts) then
          begin
            if Given([Parts[i + 2]]) then
              AColor := Channel(Parts[i + 2]);
            Inc(i, 2);
            Exit;
          end;
        2:
          if i + 4 <= High(Parts) then
          begin
            if Given([Parts[i + 2], Parts[i + 3], Parts[i + 4]]) then
              AColor := TermRGB or (Channel(Parts[i + 2]) shl 16) or
                (Channel(Parts[i + 3]) shl 8) or Channel(Parts[i + 4]);
            Inc(i, 4);
            Exit;
          end;
      end;
    i := High(Parts);
  end;

  { The same with ":": 38:5:n, 38:2:r:g:b or 38:2:<color space>:r:g:b;
    the color stays without them or with one of them empty (an empty
    color space is fine). }
  procedure ExtendedSubs(var AColor: longint);
  var
    First: integer;
  begin
    if Length(Subs) < 3 then
      Exit;
    case Num(Subs[1]) of
      5:
        if Given([Subs[2]]) then
          AColor := Channel(Subs[2]);
      2:
        begin
          if Length(Subs) >= 6 then
            First := 3
          else
            First := 2;
          if (First + 2 <= High(Subs)) and
            Given([Subs[First], Subs[First + 1], Subs[First + 2]]) then
            AColor := TermRGB or (Channel(Subs[First]) shl 16) or
              (Channel(Subs[First + 1]) shl 8) or Channel(Subs[First + 2]);
        end;
    end;
  end;

var
  Code: integer;
  Underline: longint;
begin
  Parts := AParams.Split([';']);
  if Length(Parts) = 0 then
  begin
    AStyle := DefaultTermStyle;
    Exit;
  end;
  { The underline's color is read past, not kept. }
  Underline := TermDefault;
  i := 0;
  while i <= High(Parts) do
  begin
    if Pos(':', Parts[i]) > 0 then
    begin
      Subs := Parts[i].Split([':']);
      case Num(Subs[0]) of
        38: ExtendedSubs(AStyle.Fore);
        48: ExtendedSubs(AStyle.Back);
        4: if (Length(Subs) > 1) and (Num(Subs[1]) = 0) then
            Exclude(AStyle.Attrs, taUnderline)
          else
            Include(AStyle.Attrs, taUnderline);
      end;
      Inc(i);
      Continue;
    end;
    Code := Num(Parts[i]);
    case Code of
      0: AStyle := DefaultTermStyle;
      1: Include(AStyle.Attrs, taBold);
      2: Include(AStyle.Attrs, taDim);
      3: Include(AStyle.Attrs, taItalic);
      4: Include(AStyle.Attrs, taUnderline);
      7: Include(AStyle.Attrs, taInverse);
      8: Include(AStyle.Attrs, taHidden);
      9: Include(AStyle.Attrs, taStrike);
      21: Include(AStyle.Attrs, taUnderline);
      22: AStyle.Attrs := AStyle.Attrs - [taBold, taDim];
      23: Exclude(AStyle.Attrs, taItalic);
      24: Exclude(AStyle.Attrs, taUnderline);
      27: Exclude(AStyle.Attrs, taInverse);
      28: Exclude(AStyle.Attrs, taHidden);
      29: Exclude(AStyle.Attrs, taStrike);
      30..37: AStyle.Fore := Code - 30;
      38: Extended(AStyle.Fore);
      39: AStyle.Fore := TermDefault;
      40..47: AStyle.Back := Code - 40;
      48: Extended(AStyle.Back);
      49: AStyle.Back := TermDefault;
      53: Include(AStyle.Attrs, taOverline);
      55: Exclude(AStyle.Attrs, taOverline);
      { The underline's color: its numbers must not be read as codes. }
      58: Extended(Underline);
      90..97: AStyle.Fore := Code - 90 + 8;
      100..107: AStyle.Back := Code - 100 + 8;
    end;
    Inc(i);
  end;
end;

procedure TGittanTerminal.ApplySgr(const AParams: string);
begin
  ApplyTermSgr(FStyle, AParams);
end;

procedure TGittanTerminal.Append(const AChunk: string);
var
  i, RunStart: integer;
  C: char;
begin
  i := 1;
  while i <= Length(AChunk) do
  begin
    C := AChunk[i];
    case FState of
      tsText:
        begin
          if FReturn and (C <> #10) and (C <> #13) then
          begin
            FReturn := False;
            ClearLine;
          end;
          case C of
            #10:
              begin
                FReturn := False;
                NewLine;
              end;
            #13: FReturn := True;
            #9: AddText(StringOfChar(' ', TabSize - FColumn mod TabSize));
            #8: if FColumn > 0 then
                DeleteLastChar;
            #27: FState := tsEsc;
            #0..#7, #11, #12, #14..#26, #28..#31, #127: ;
            else
            begin
              { The printable run at once. }
              RunStart := i;
              while (i < Length(AChunk)) and (AChunk[i + 1] >= ' ') and
                (AChunk[i + 1] <> #127) do
                Inc(i);
              AddText(Copy(AChunk, RunStart, i - RunStart + 1));
            end;
          end;
        end;
      tsEsc:
        case C of
          '[':
            begin
              FState := tsCsi;
              FParams := '';
              FIntermediate := False;
            end;
          ']', 'P', 'X', '^', '_':
            begin
              FState := tsString;
              FOsc := C = ']';
            end;
          '(', ')', '*', '+', '-', '.', '/', '#', '%': FState := tsCharset;
          else
            FState := tsText;
        end;
      tsCsi:
        case C of
          '0'..'?': FParams := FParams + C;
          ' '..'/': FIntermediate := True;
          '@'..'~':
            begin
              FState := tsText;
              if (C = 'm') and not FIntermediate and
                ((FParams = '') or not (FParams[1] in ['<', '=', '>', '?'])) then
                ApplySgr(FParams);
            end;
          #27: FState := tsEsc;
          else
            FState := tsText;
        end;
      { An OSC, DCS and the like end at ESC \, an OSC also at BEL (a DCS,
        SOS, PM or APC runs on past it, as in xterm), and any of them at
        CAN or SUB. }
      tsString:
        case C of
          #7: if FOsc then
              FState := tsText;
          #24, #26: FState := tsText;
          #27: FState := tsStringEsc;
        end;
      { A DCS, SOS, PM or APC is not ended by another ESC pair: what
        follows the ESC stays in the string, as on the terminal screen;
        another ESC may start the ST. }
      tsStringEsc:
        if C in ['\', #24, #26] then
          FState := tsText
        else if not FOsc and (C = #27) then
          FState := tsStringEsc
        else if not FOsc then
          FState := tsString
        else if C = '[' then
        begin
          FState := tsCsi;
          FParams := '';
          FIntermediate := False;
        end
        else
          FState := tsText;
      tsCharset: FState := tsText;
    end;
    Inc(i);
  end;
end;

function TGittanTerminal.PlainText: string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to FCount - 1 do
  begin
    if i > 0 then
      Result := Result + #10;
    Result := Result + FLines[i].Text;
  end;
end;

function TGittanTerminal.TextRange(ALine, AFrom, ALast, ATo: integer): string;
var
  i: integer;
begin
  Result := '';
  if (ALine < 0) or (ALast >= FCount) or (ALine > ALast) then
    Exit;
  if ALine = ALast then
    Exit(Copy(FLines[ALine].Text, AFrom, ATo - AFrom));
  Result := Copy(FLines[ALine].Text, AFrom, MaxInt);
  for i := ALine + 1 to ALast - 1 do
    Result := Result + #10 + FLines[i].Text;
  Result := Result + #10 + Copy(FLines[ALast].Text, 1, ATo - 1);
end;

{ Byte APos is no start of a character: inside a code point, or the
  start of one that belongs to the one before. }
function InsideChar(const AText: string; APos: integer): boolean;

  function At(AIndex: integer; const ABytes: string): boolean;
  begin
    Result := (AIndex > 0) and (AIndex + Length(ABytes) - 1 <= Length(AText)) and
      (CompareByte(AText[AIndex], ABytes[1], Length(ABytes)) = 0);
  end;

  function Next(AOffset: integer): char;
  begin
    Result := #0;
    if APos + AOffset <= Length(AText) then
      Result := AText[APos + AOffset];
  end;

begin
  case AText[APos] of
    #$80..#$BF: Result := True;
    { U+0300 to U+036F. }
    #$CC: Result := True;
    #$CD: Result := Next(1) <= #$AF;
    { U+FE00 to U+FE0F. }
    #$EF: Result := (Next(1) = #$B8) and (Next(2) <= #$8F);
    { The joiner, U+200D. }
    #$E2: Result := At(APos, #$E2#$80#$8D);
    { U+1F3FB to U+1F3FF. }
    #$F0: Result := (Next(1) = #$9F) and (Next(2) = #$8F) and (Next(3) >= #$BB);
    else
      Result := False;
  end;
  if not Result and (AText[APos] >= #$C0) then
    Result := At(APos - 3, #$E2#$80#$8D);
end;

function TermCharStart(const AText: string; APos: integer): integer;
begin
  if APos > Length(AText) then
    Exit(Length(AText) + 1);
  Result := Max(1, APos);
  while (Result > 1) and InsideChar(AText, Result) do
    Dec(Result);
end;

function TermCharNext(const AText: string; APos: integer): integer;
begin
  Result := Min(APos, Length(AText)) + 1;
  while (Result <= Length(AText)) and InsideChar(AText, Result) do
    Inc(Result);
end;

function TermWrapAt(const AText: string; AStart, AEnd: integer): integer;
var
  i, First: integer;
begin
  if AEnd > Length(AText) then
    Exit(Length(AText) + 1);
  Result := AEnd;
  if AText[AEnd] <> ' ' then
  begin
    { Not at the indent, which would leave a row of nothing. }
    First := AStart;
    while (First < AEnd) and (AText[First] = ' ') do
      First := TermCharNext(AText, First);
    i := AEnd - 1;
    while (i > First) and (AText[i] <> ' ') do
      Dec(i);
    { A mark on the space stays on its row. }
    if i > First then
      Result := TermCharNext(AText, i);
    Exit;
  end;
  while (Result <= Length(AText)) and (AText[Result] = ' ') do
    Result := TermCharNext(AText, Result);
end;

procedure TermWordAt(const AText: string; APos: integer; out AFrom, ATo: integer);
const
  Breaks = [' ', #9, '(', ')', '[', ']', '{', '}', '<', '>', '"', '''', '`', ',',
    ';', '|', '&', '='];
begin
  AFrom := TermCharStart(AText, APos);
  ATo := AFrom;
  if AFrom > Length(AText) then
    Exit;
  if AText[AFrom] in Breaks then
  begin
    ATo := TermCharNext(AText, AFrom);
    Exit;
  end;
  while (AFrom > 1) and not (AText[AFrom - 1] in Breaks) do
    Dec(AFrom);
  { The marks on what is before the word are not of it. }
  while (AFrom > 1) and (AFrom <= Length(AText)) and InsideChar(AText, AFrom) do
    Inc(AFrom);
  while (ATo <= Length(AText)) and not (AText[ATo] in Breaks) do
    Inc(ATo);
end;

end.
