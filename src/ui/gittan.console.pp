unit gittan.console;

{** A console: a control that draws what a program wrote for a terminal,
  such as a git hook's output, in its font (the editor's, given by the
  owner) with the colors, bold, underline and the like of its escape
  sequences (read by gittan.terminal), so a hook's red cross is red
  and no "[31m" shows.

  The 16 colors are those of a terminal theme for the background it is
  given, a light or a dark one, so they read on either; the 256 colors
  and 24-bit ones are drawn as they are. A line too long for it goes on
  in the next row, broken at a space where it has one (TermWrapAt). It
  shows the rows from TopRow, trailing blank lines left out; the wheel
  scrolls them, and a thin bar at the right says where they are. With FollowEnd (while the program runs) it keeps
  the end in view and does not scroll. Text sets the text, Append adds
  to it as the program writes, and PlainText is the text without its
  sequences, for the clipboard.

  The mouse selects: a drag the characters, a double click words, a
  triple click lines, Shift and a click up to it. The selection is of the
  text, not of the rows, so a line that goes on over rows is copied as one, and it
  stays on its text while more is written, and when Text is set to one
  that has the same there. Copying is the owner's Edit menu's
  (CopySelection, SelectAll) and the menu's of a right click, which
  works also while the program runs. It takes the focus when it is
  clicked, not before.

  With OnLink set, a file's name, a commit's id and an address in the
  text (gittan.termlinks) are underlined under the mouse when
  OnLinkCheck says they lead somewhere, and a click with Cmd (Ctrl
  elsewhere) hands them to OnLink, as in the terminal. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, Menus, gittan.terminal, gittan.termlinks;

type
  { TGittanConsole }

  TGittanConsole = class(TCustomControl)
  private
    type
    { A place in the text: before byte Pos (1-based) of line Line. }
    TTextPoint = record
      Line, Pos: integer;
    end;
    { Len bytes from Start of line Line, drawn on one row. }
    TRow = record
      Line, Start, Len: integer;
    end;
  private
    FTerminal: TGittanTerminal;
    FText: string;
    FBack, FFore, FBar, FSelection: TColor;
    FPalette: array[0..15] of TColor;
    FTop: integer;
    FFollowEnd: boolean;
    { The rows of the lines before FWrapped, at FWrapWidth. }
    FRows: array of TRow;
    FRowCount, FWrapped, FWrapWidth: integer;
    { Where the selection was started and where the mouse took it, in
      either order, by whole words or lines or not. }
    FSelA, FSelB: TTextPoint;
    FHasSel, FSelecting, FSelWords, FSelLines: boolean;
    FMenu: TPopupMenu;
    FCopyItem: TMenuItem;
    { The link under the mouse, on line FHoverLine, the place in the text
      it was last looked for at, and whether the button went down on it. }
    FHoverLink: TGittanTermLink;
    FHoverLine: integer;
    FHoverAt: TTextPoint;
    FLinkDown: boolean;
    { The link pressed, and its line. }
    FDownLink: TGittanTermLink;
    FDownLine: integer;
    FOnLink: TGittanTermLinkEvent;
    FOnLinkCheck: TGittanTermLinkCheck;
    procedure UpdateHover(X, Y: integer; AShift: TShiftState);
    procedure ClearHover;
    procedure MenuPopup(Sender: TObject);
    procedure MenuCopyClick(Sender: TObject);
    procedure MenuCopyAllClick(Sender: TObject);
    procedure MenuSelectAllClick(Sender: TObject);
    procedure WrapRows;
    procedure Unwrap(ALine: integer);
    function TextRight: integer;
    function CurrentTop: integer;
    { The width of ALine's text from AStart up to APos. }
    function WidthTo(ACanvas: TCanvas; const ALine: TGittanTermLine;
      AStart, APos: integer): integer;
    { The last place from AStart, up to ALast, no further right than AX. }
    function LastWithin(ACanvas: TCanvas; const ALine: TGittanTermLine;
      AStart, ALast, AX: integer): integer;
    function PointAt(X, Y: integer; ANearest: boolean): TTextPoint;
    { The selection's ends in order, out to its words or lines; false
      when nothing is selected. }
    function Selected(out A, B: TTextPoint): boolean;
    procedure SetText(const AValue: string);
    procedure SetFollowEnd(AValue: boolean);
    function Shown: integer;
    function ColorOf(AColor: longint; ADefault: TColor): TColor;
    function StylesOf(const AStyle: TGittanTermStyle): TFontStyles;
  protected
    procedure Paint; override;
    procedure FontChanged(Sender: TObject); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer); override;
    procedure MouseLeave; override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: integer;
      MousePos: TPoint): boolean; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    {** The background, the text in the default color, the scroll bar
      and the background of what is selected; the background chooses the light or the dark 16 colors. }
    procedure SetColors(ABack, AText, ABar, ASelection: TColor);
    {** Adds what the program wrote next; the end stays in view when it
      was in view or FollowEnd is on. }
    procedure Append(const AChunk: string);
    {** The lines without the trailing blank ones. }
    function LineCount: integer;
    {** The rows those lines take at the width it has. }
    function RowCount: integer;
    {** The height of a line in the font. }
    function LineHeight: integer;
    procedure ScrollTo(ATop: integer);
    {** Scrolls as the wheel turned by AWheelDelta over it would, unless
      FollowEnd is on; true when the lines moved. }
    function Wheel(AWheelDelta: integer): boolean;
    {** The text as the program wrote it; setting it shows its end. }
    property Text: string read FText write SetText;
    function PlainText: string;
    function SelectedText: string;
    {** Puts what is selected on the clipboard; with nothing selected the
      clipboard keeps what it has. }
    procedure CopySelection;
    procedure SelectAll;
    procedure ClearSelection;
    property TopRow: integer read CurrentTop;
    property FollowEnd: boolean read FFollowEnd write SetFollowEnd;
    {** A click with Cmd (Ctrl elsewhere) on a link; without it no link is
      looked for. }
    property OnLink: TGittanTermLinkEvent read FOnLink write FOnLink;
    {** Asked before a link is underlined; with none, every link counts. }
    property OnLinkCheck: TGittanTermLinkCheck read FOnLinkCheck write FOnLinkCheck;
    property Font;
  end;

{** Color AIndex of the 16 a terminal theme has for a dark or a light
  background. }
function TermPaletteColor(AIndex: integer; ADark: boolean): TColor;

{** True for a background the dark 16 colors suit. }
function IsDarkBack(AColor: TColor): boolean;

implementation

uses
  Math, Clipbrd, gittan.theme, gittan.textfit;

resourcestring
  rsConsoleCopy = 'Copy';
  rsConsoleCopyAll = 'Copy All';
  rsConsoleSelectAll = 'Select All';

const
  ScrollBarWidth = 4;
  BarGap = 8;
  LinkModifier = {$ifdef darwin}ssMeta{$else}ssCtrl{$endif};

  { The 16 colors of VS Code's terminal, $RRGGBB. }
  DarkPalette: array[0..15] of longint = ($000000, $CD3131, $0DBC79, $E5E510,
    $2472C8, $BC3FBC, $11A8CD, $E5E5E5, $666666, $F14C4C, $23D18B, $F5F543,
    $3B8EEA, $D670D6, $29B8DB, $E5E5E5);
  LightPalette: array[0..15] of longint = ($000000, $CD3131, $00BC00, $949800,
    $0451A5, $BC05BC, $0598BC, $555555, $666666, $CD3131, $14CE14, $B5BA00,
    $0451A5, $BC05BC, $0598BC, $A5A5A5);

function RGBColor(ARGB: longint): TColor;
begin
  Result := RGBToColor((ARGB shr 16) and $FF, (ARGB shr 8) and $FF, ARGB and $FF);
end;

function TermPaletteColor(AIndex: integer; ADark: boolean): TColor;
begin
  if ADark then
    Result := RGBColor(DarkPalette[AIndex and 15])
  else
    Result := RGBColor(LightPalette[AIndex and 15]);
end;

function IsDarkBack(AColor: TColor): boolean;
var
  C: TColor;
begin
  C := ColorToRGB(AColor);
  Result := Red(C) * 299 + Green(C) * 587 + Blue(C) * 114 < 128000;
end;

{ TGittanConsole }

constructor TGittanConsole.Create(AOwner: TComponent);

  function Item(const ACaption: string; AOnClick: TNotifyEvent): TMenuItem;
  begin
    Result := TMenuItem.Create(FMenu);
    Result.Caption := ACaption;
    Result.OnClick := AOnClick;
    FMenu.Items.Add(Result);
  end;

begin
  inherited Create(AOwner);
  { Without csTripleClicks the third click counts as a first. }
  ControlStyle := ControlStyle + [csOpaque, csTripleClicks];
  FTerminal := TGittanTerminal.Create;
  FMenu := TPopupMenu.Create(Self);
  FMenu.OnPopup := @MenuPopup;
  FCopyItem := Item(rsConsoleCopy, @MenuCopyClick);
  Item(rsConsoleCopyAll, @MenuCopyAllClick);
  Item('-', nil);
  Item(rsConsoleSelectAll, @MenuSelectAllClick);
  PopupMenu := FMenu;
  Cursor := crIBeam;
  FHoverLine := -1;
  SetColors(clWindow, clWindowText, clBtnShadow, clHighlight);
end;

destructor TGittanConsole.Destroy;
begin
  FTerminal.Free;
  inherited Destroy;
end;

procedure TGittanConsole.SetColors(ABack, AText, ABar, ASelection: TColor);
var
  i: integer;
begin
  FBack := ABack;
  FFore := AText;
  FBar := ABar;
  FSelection := ASelection;
  Color := ABack;
  for i := 0 to 15 do
    FPalette[i] := TermPaletteColor(i, IsDarkBack(ABack));
  Invalidate;
end;

function TGittanConsole.ColorOf(AColor: longint; ADefault: TColor): TColor;
begin
  if AColor = TermDefault then
    Result := ADefault
  else if AColor and TermRGB <> 0 then
    Result := RGBColor(AColor and $FFFFFF)
  else if AColor < 16 then
    Result := FPalette[AColor]
  else
    Result := RGBColor(TermPaletteRGB(AColor));
end;

procedure TGittanConsole.SetText(const AValue: string);
var
  Was: string;
  Last: TTextPoint;
begin
  Was := SelectedText;
  ClearHover;
  FText := AValue;
  FTerminal.Clear;
  FTerminal.Append(AValue);
  Unwrap(0);
  { The notice sets all of a push's output anew as more comes: what is
    selected stays when it is still there. }
  Last := FSelA;
  if FSelB.Line > Last.Line then
    Last := FSelB;
  if (FHasSel or FSelecting) and ((Last.Line >= FTerminal.Count) or (SelectedText <> Was)) then
    ClearSelection;
  if not FSelecting then
    FTop := MaxInt;
  Invalidate;
end;

procedure TGittanConsole.Append(const AChunk: string);
var
  AtEnd: boolean;
  Was: string;
begin
  if AChunk = '' then
    Exit;
  AtEnd := not FSelecting and (FFollowEnd or (FTop >= RowCount - Shown));
  FText := FText + AChunk;
  { The line written on may change; those before it do not. }
  Unwrap(FTerminal.Count - 1);
  Was := SelectedText;
  FTerminal.Append(AChunk);
  { A line started over with a carriage return. }
  if FHasSel and (SelectedText <> Was) then
    ClearSelection;
  if AtEnd then
    FTop := MaxInt;
  Invalidate;
end;

procedure TGittanConsole.SetFollowEnd(AValue: boolean);
begin
  FFollowEnd := AValue;
  { Not from under a selection being made; Paint goes there after it. }
  if AValue and not FSelecting then
    FTop := MaxInt;
  Invalidate;
end;

function TGittanConsole.PlainText: string;
begin
  Result := FTerminal.PlainText;
end;

function TGittanConsole.LineCount: integer;
begin
  Result := FTerminal.Count;
  while (Result > 0) and (Trim(FTerminal[Result - 1].Text) = '') do
    Dec(Result);
end;

function TGittanConsole.RowCount: integer;
var
  Lines: integer;
begin
  WrapRows;
  Lines := LineCount;
  Result := FRowCount;
  while (Result > 0) and (FRows[Result - 1].Line >= Lines) do
    Dec(Result);
end;

function TGittanConsole.LineHeight: integer;
begin
  Result := Max(1, MeasureCanvas(Font).TextHeight('Xg'));
end;

{ The room for the bar is left also when there is none, so the lines do
  not break anew as it comes. }
function TGittanConsole.TextRight: integer;
begin
  Result := Max(1, ClientWidth - ScrollBarWidth - BarGap);
end;

{ The first row in view: FTop, MaxInt for the end, within the rows. }
function TGittanConsole.CurrentTop: integer;
begin
  Result := Max(0, Min(FTop, RowCount - Shown));
end;

function TGittanConsole.StylesOf(const AStyle: TGittanTermStyle): TFontStyles;
begin
  Result := [];
  if taBold in AStyle.Attrs then
    Include(Result, fsBold);
  if taItalic in AStyle.Attrs then
    Include(Result, fsItalic);
  if taUnderline in AStyle.Attrs then
    Include(Result, fsUnderline);
  if taStrike in AStyle.Attrs then
    Include(Result, fsStrikeOut);
end;

procedure TGittanConsole.FontChanged(Sender: TObject);
begin
  inherited FontChanged(Sender);
  Unwrap(0);
end;

{ Drops the rows of the lines from ALine on, to be broken again. }
procedure TGittanConsole.Unwrap(ALine: integer);
begin
  FWrapped := Max(0, Min(FWrapped, ALine));
  while (FRowCount > 0) and (FRows[FRowCount - 1].Line >= FWrapped) do
    Dec(FRowCount);
end;

{ The first span of ALine that goes on past APos: they cover the text in
  order, and a long line may have as many as characters. }
function SpanFrom(const ALine: TGittanTermLine; APos: integer): integer;
var
  Last, Mid: integer;
begin
  Result := 0;
  Last := Length(ALine.Spans);
  while Result < Last do
  begin
    Mid := (Result + Last) div 2;
    if ALine.Spans[Mid].Start + ALine.Spans[Mid].Len <= APos then
      Result := Mid + 1
    else
      Last := Mid;
  end;
end;

function TGittanConsole.WidthTo(ACanvas: TCanvas; const ALine: TGittanTermLine;
  AStart, APos: integer): integer;
var
  i, First, Last: integer;
begin
  Result := 0;
  for i := SpanFrom(ALine, AStart) to High(ALine.Spans) do
    with ALine.Spans[i] do
    begin
      if Start >= APos then
        Break;
      First := Max(Start, AStart);
      Last := Min(Start + Len, APos);
      if Last <= First then
        Continue;
      ACanvas.Font.Style := StylesOf(Style);
      Inc(Result, ACanvas.TextWidth(Copy(ALine.Text, First, Last - First)));
    end;
end;

function TGittanConsole.LastWithin(ACanvas: TCanvas; const ALine: TGittanTermLine;
  AStart, ALast, AX: integer): integer;
var
  Step, Past, Mid: integer;
begin
  Result := AStart;
  { Out in growing steps first, so a very long line is not measured
    whole for each of its rows. }
  Step := 64;
  Past := ALast + 1;
  while Result < ALast do
  begin
    Mid := Min(ALast, TermCharStart(ALine.Text, AStart + Step));
    if Mid <= Result then
      Mid := TermCharNext(ALine.Text, Result);
    if WidthTo(ACanvas, ALine, AStart, Mid) > AX then
    begin
      Past := Mid;
      Break;
    end;
    Result := Mid;
    Step := Step * 2;
  end;
  while Result < ALast do
  begin
    Mid := TermCharStart(ALine.Text, (Result + Past) div 2);
    if Mid <= Result then
      Mid := TermCharNext(ALine.Text, Result);
    if Mid >= Past then
      Break;
    if WidthTo(ACanvas, ALine, AStart, Mid) <= AX then
      Result := Mid
    else
      Past := Mid;
  end;
end;

{ Breaks the lines not yet broken into rows. A line of ASCII that fits
  even if all of it were the widest letter is not measured, which with
  the usual monospaced font is every line that fits. }
procedure TGittanConsole.WrapRows;
var
  C: TCanvas;
  Room, Sure, i, Start, Next: integer;
  Line: TGittanTermLine;

  function Ascii(const S: string; AFrom, ATo: integer): boolean;
  var
    j: integer;
  begin
    for j := AFrom to ATo do
      if S[j] >= #$80 then
        Exit(False);
    Result := True;
  end;

  procedure AddRow(ALine, AStart, ALen: integer);
  begin
    if FRowCount = Length(FRows) then
      SetLength(FRows, Max(64, FRowCount * 2));
    FRows[FRowCount].Line := ALine;
    FRows[FRowCount].Start := AStart;
    FRows[FRowCount].Len := ALen;
    Inc(FRowCount);
  end;

begin
  Room := TextRight;
  if Room <> FWrapWidth then
  begin
    Unwrap(0);
    FWrapWidth := Room;
  end;
  if FWrapped >= FTerminal.Count then
    Exit;
  C := MeasureCanvas(Font);
  C.Font.Style := [fsBold];
  Sure := Max(C.TextWidth(StringOfChar('W', 100)), C.TextWidth(StringOfChar('@', 100)));
  C.Font.Style := [];
  Sure := Max(Sure, Max(C.TextWidth(StringOfChar('W', 100)),
    C.TextWidth(StringOfChar('@', 100))));
  Sure := Room * 100 div Max(1, Sure);
  for i := FWrapped to FTerminal.Count - 1 do
  begin
    Line := FTerminal[i];
    Start := 1;
    repeat
      if (Length(Line.Text) - Start < Sure) and Ascii(Line.Text, Start, Length(Line.Text)) then
        Next := Length(Line.Text) + 1
      else
      begin
        Next := LastWithin(C, Line, Start, Length(Line.Text) + 1, Room);
        { One character at least, however narrow the view. }
        if Next = Start then
          Next := TermCharNext(Line.Text, Start);
        Next := TermWrapAt(Line.Text, Start, Next);
      end;
      AddRow(i, Start, Next - Start);
      Start := Next;
    until Start > Length(Line.Text);
  end;
  FWrapped := FTerminal.Count;
end;

function TGittanConsole.Shown: integer;
begin
  Result := Max(1, ClientHeight div LineHeight);
end;

procedure TGittanConsole.ScrollTo(ATop: integer);
begin
  ATop := Max(0, Min(ATop, RowCount - Shown));
  if ATop = FTop then
    Exit;
  FTop := ATop;
  { Another line is under the mouse now. }
  if not FSelecting then
    ClearHover;
  Invalidate;
end;

{ True when the lines moved; at an end, or with nothing to scroll, the
  wheel goes on to the scroll box the console stands in. }
function TGittanConsole.Wheel(AWheelDelta: integer): boolean;
var
  Was: integer;
begin
  Result := False;
  if FFollowEnd or (RowCount <= Shown) then
    Exit;
  FTop := CurrentTop;
  Was := FTop;
  ScrollTo(FTop - Sign(AWheelDelta) * Max(1, Abs(AWheelDelta) div 40));
  Result := FTop <> Was;
end;

function TGittanConsole.DoMouseWheel(Shift: TShiftState; WheelDelta: integer;
  MousePos: TPoint): boolean;
begin
  Result := Wheel(WheelDelta);
end;

{ The place in the text at X, Y, in the first or last row in view for
  one above or below: between the characters nearest to it, or before the
  character it is on. }
function TGittanConsole.PointAt(X, Y: integer; ANearest: boolean): TTextPoint;
var
  C: TCanvas;
  Index, Count, First, Last, Next: integer;
  Line: TGittanTermLine;
begin
  Result.Line := 0;
  Result.Pos := 1;
  Count := RowCount;
  if Count = 0 then
    Exit;
  First := CurrentTop;
  Index := First;
  if Y > 0 then
    Index := Min(Min(First + Y div LineHeight, First + Shown - 1), Count - 1);
  Line := FTerminal[FRows[Index].Line];
  Last := FRows[Index].Start + FRows[Index].Len;
  C := MeasureCanvas(Font);
  Result.Line := FRows[Index].Line;
  Result.Pos := LastWithin(C, Line, FRows[Index].Start, Last, Max(0, X));
  if ANearest and (Result.Pos < Last) then
  begin
    Next := TermCharNext(Line.Text, Result.Pos);
    if X * 2 > WidthTo(C, Line, FRows[Index].Start, Result.Pos) +
      WidthTo(C, Line, FRows[Index].Start, Next) then
      Result.Pos := Next;
  end;
end;

function TGittanConsole.Selected(out A, B: TTextPoint): boolean;
var
  From, Past: integer;
begin
  A := FSelA;
  B := FSelB;
  if (B.Line < A.Line) or ((B.Line = A.Line) and (B.Pos < A.Pos)) then
  begin
    A := FSelB;
    B := FSelA;
  end;
  Result := FHasSel and (B.Line < FTerminal.Count);
  if not Result then
    Exit;
  if FSelLines then
  begin
    A.Pos := 1;
    B.Pos := Length(FTerminal[B.Line].Text) + 1;
  end
  else if FSelWords then
  begin
    TermWordAt(FTerminal[A.Line].Text, A.Pos, From, Past);
    A.Pos := From;
    TermWordAt(FTerminal[B.Line].Text, B.Pos, From, Past);
    B.Pos := Past;
  end;
  Result := (A.Line < B.Line) or (A.Pos < B.Pos);
end;

function TGittanConsole.SelectedText: string;
var
  A, B: TTextPoint;
begin
  Result := '';
  if Selected(A, B) then
    Result := FTerminal.TextRange(A.Line, A.Pos, B.Line, B.Pos);
end;

procedure TGittanConsole.CopySelection;
var
  S: string;
begin
  S := SelectedText;
  if S <> '' then
    Clipboard.AsText := S;
end;

procedure TGittanConsole.SelectAll;
begin
  FSelecting := False;
  FSelWords := False;
  FSelLines := False;
  FSelA.Line := 0;
  FSelA.Pos := 1;
  FSelB.Line := Max(0, LineCount - 1);
  FSelB.Pos := Length(FTerminal[FSelB.Line].Text) + 1;
  FHasSel := True;
  Invalidate;
end;

procedure TGittanConsole.ClearSelection;
begin
  FHasSel := False;
  FSelecting := False;
  Invalidate;
end;

procedure TGittanConsole.MenuPopup(Sender: TObject);
begin
  FCopyItem.Enabled := SelectedText <> '';
end;

procedure TGittanConsole.MenuCopyClick(Sender: TObject);
begin
  CopySelection;
end;

procedure TGittanConsole.MenuCopyAllClick(Sender: TObject);
begin
  Clipboard.AsText := PlainText;
end;

procedure TGittanConsole.MenuSelectAllClick(Sender: TObject);
begin
  SelectAll;
end;

{ Underlines the link at X, Y, looked for anew only at another place in
  the text, and shows the hand while a click would open it. }
procedure TGittanConsole.UpdateHover(X, Y: integer; AShift: TShiftState);
var
  P: TTextPoint;
  Link: TGittanTermLink;
  Found: boolean;
  Row, Line: integer;
begin
  if not Assigned(FOnLink) then
    Exit;
  Row := CurrentTop + Y div LineHeight;
  { Not in the strip under the last whole row, which shows none. }
  Found := (X >= 0) and (Y >= 0) and (X < TextRight) and
    (Row < Min(RowCount, CurrentTop + Shown));
  if Found then
  begin
    P := PointAt(X, Y, False);
    { Past the row's end, no character is under the mouse. }
    Found := P.Pos < FRows[Row].Start + FRows[Row].Len;
  end;
  if not Found then
  begin
    ClearHover;
    Exit;
  end;
  if (P.Line <> FHoverAt.Line) or (P.Pos <> FHoverAt.Pos) then
  begin
    FHoverAt := P;
    Found := TermLinkAt(FTerminal[P.Line].Text, P.Pos, Link);
    if Found and Assigned(FOnLinkCheck) then
    begin
      Found := FOnLinkCheck(Self, Link);
      if not Found and (Link.Fallback = tlFile) then
      begin
        Link.Kind := tlFile;
        Link.Fallback := tlNone;
        Found := FOnLinkCheck(Self, Link);
      end;
    end;
    Line := -1;
    if Found then
      Line := P.Line;
    if (Line <> FHoverLine) or (Found and (Link.Start <> FHoverLink.Start)) then
      Invalidate;
    FHoverLine := Line;
    if Found then
      FHoverLink := Link;
  end;
  if (FHoverLine >= 0) and (LinkModifier in AShift) then
    Cursor := crHandPoint
  else
    Cursor := crIBeam;
end;

procedure TGittanConsole.ClearHover;
begin
  FHoverAt.Line := -1;
  FLinkDown := False;
  if Cursor <> crIBeam then
    Cursor := crIBeam;
  if FHoverLine < 0 then
    Exit;
  FHoverLine := -1;
  Invalidate;
end;

procedure TGittanConsole.MouseLeave;
begin
  inherited MouseLeave;
  ClearHover;
end;

procedure TGittanConsole.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  Extend: boolean;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button <> mbLeft then
    Exit;
  if CanFocus then
    SetFocus;
  if LinkModifier in Shift then
  begin
    UpdateHover(X, Y, Shift);
    FLinkDown := FHoverLine >= 0;
    if FLinkDown then
    begin
      FDownLink := FHoverLink;
      FDownLine := FHoverLine;
      Exit;
    end;
  end;
  { The rows stand still while the mouse selects, also when more is
    written. }
  FTop := CurrentTop;
  Extend := (ssShift in Shift) and FHasSel;
  if not Extend then
  begin
    FSelWords := ssDouble in Shift;
    FSelLines := ssTriple in Shift;
  end;
  FSelB := PointAt(X, Y, not (FSelWords or FSelLines));
  if not Extend then
    FSelA := FSelB;
  FHasSel := Extend or FSelWords or FSelLines;
  FSelecting := True;
  Invalidate;
end;

procedure TGittanConsole.MouseMove(Shift: TShiftState; X, Y: integer);
var
  P: TTextPoint;
begin
  inherited MouseMove(Shift, X, Y);
  if not FSelecting then
  begin
    UpdateHover(X, Y, Shift);
    Exit;
  end;
  { Dragged past the top or the bottom: the rows scroll along. }
  if Y < 0 then
    ScrollTo(FTop - 1)
  else if Y > ClientHeight then
    ScrollTo(FTop + 1);
  P := PointAt(X, Y, not (FSelWords or FSelLines));
  if (P.Line = FSelB.Line) and (P.Pos = FSelB.Pos) then
    Exit;
  FSelB := P;
  FHasSel := True;
  Invalidate;
end;

procedure TGittanConsole.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  A, B: TTextPoint;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if (Button = mbLeft) and FLinkDown then
  begin
    UpdateHover(X, Y, Shift);
    { Still on it as the button comes up, not on another. }
    if FLinkDown and (FHoverLine >= 0) and (FHoverLine = FDownLine) and
      (FHoverLink.Start = FDownLink.Start) and (FHoverLink.Len = FDownLink.Len) and
      (FHoverLink.Kind = FDownLink.Kind) and (FHoverLink.Target = FDownLink.Target) and
      (FHoverLink.Line = FDownLink.Line) and (FHoverLink.Col = FDownLink.Col) then
    begin
      FLinkDown := False;
      FOnLink(Self, FDownLink);
    end;
    FLinkDown := False;
    Exit;
  end;
  if (Button <> mbLeft) or not FSelecting then
    Exit;
  FSelecting := False;
  { The words or lines as they are now: one that more is written on
    would grow. }
  if (FSelWords or FSelLines) and Selected(A, B) then
  begin
    FSelA := A;
    FSelB := B;
  end;
  FSelWords := False;
  FSelLines := False;
  if SelectedText = '' then
    FHasSel := False;
  Invalidate;
end;

procedure TGittanConsole.Paint;
var
  LH, Count, InView, Right, X, Y, i, j, W, First, Last, BarTop, BarHeight, Pass: integer;
  Row: TRow;
  Line: TGittanTermLine;
  Span: TGittanTermSpan;
  Fore, Back, Swap: TColor;
  S: string;
  HasSel: boolean;
  A, B: TTextPoint;

  { The part of the row that is selected, and a space's width for a line
    end that is. }
  procedure PaintSelection;
  var
    X1, X2: integer;
    C: TCanvas;
  begin
    if not HasSel or (Row.Line < A.Line) or (Row.Line > B.Line) then
      Exit;
    First := Row.Start;
    if Row.Line = A.Line then
      First := Max(First, A.Pos);
    Last := Row.Start + Row.Len;
    if Row.Line = B.Line then
      Last := Min(Last, B.Pos);
    if First > Last then
      Exit;
    C := MeasureCanvas(Font);
    X1 := WidthTo(C, Line, Row.Start, First);
    X2 := WidthTo(C, Line, Row.Start, Last);
    if (Row.Line < B.Line) and (Last > Length(Line.Text)) then
      Inc(X2, C.TextWidth(' '));
    if X2 <= X1 then
      Exit;
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := FSelection;
    Canvas.FillRect(Rect(X1, Y, Min(X2, Right), Y + LH));
  end;

begin
  Canvas.Font := Font;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := FBack;
  Canvas.FillRect(ClientRect);
  LH := LineHeight;
  Count := RowCount;
  InView := Shown;
  { MaxInt, from Text or Append, is the end. }
  if FFollowEnd and not FSelecting then
    FTop := MaxInt;
  FTop := CurrentTop;
  Right := TextRight;
  HasSel := Selected(A, B);

  for i := FTop to Min(Count - 1, FTop + InView - 1) do
  begin
    Row := FRows[i];
    Line := FTerminal[Row.Line];
    Y := (i - FTop) * LH;
    { The backgrounds, the selection over them, then the text over both. }
    for Pass := 0 to 1 do
    begin
      X := 0;
      for j := SpanFrom(Line, Row.Start) to High(Line.Spans) do
      begin
        Span := Line.Spans[j];
        if Span.Start >= Row.Start + Row.Len then
          Break;
        First := Max(Span.Start, Row.Start);
        Last := Min(Span.Start + Span.Len, Row.Start + Row.Len);
        if (Last <= First) or (X >= Right) then
          Continue;
        S := Copy(Line.Text, First, Last - First);
        Fore := ColorOf(Span.Style.Fore, FFore);
        Back := ColorOf(Span.Style.Back, FBack);
        if taInverse in Span.Style.Attrs then
        begin
          Swap := Fore;
          Fore := Back;
          Back := Swap;
        end;
        if taDim in Span.Style.Attrs then
          Fore := MixColor(Fore, Back, 0.5);
        { Hidden text is there to select and copy, as in a terminal. }
        if taHidden in Span.Style.Attrs then
          Fore := Back;
        Canvas.Font.Style := StylesOf(Span.Style);
        Canvas.Font.Color := Fore;
        W := Canvas.TextWidth(S);
        if Pass = 0 then
        begin
          if Back <> FBack then
          begin
            Canvas.Brush.Style := bsSolid;
            Canvas.Brush.Color := Back;
            Canvas.FillRect(Rect(X, Y, Min(X + W, Right), Y + LH));
          end;
        end
        { Drawn in the background's color it would show on the selection. }
        else if not (taHidden in Span.Style.Attrs) then
        begin
          Canvas.Brush.Style := bsClear;
          Canvas.TextRect(Rect(X, Y, Right, Y + LH), X, Y, S);
          if taOverline in Span.Style.Attrs then
          begin
            Canvas.Pen.Style := psSolid;
            Canvas.Pen.Color := Fore;
            Canvas.Line(X, Y, Min(X + W, Right), Y);
          end;
        end;
        Inc(X, W);
      end;
      if Pass = 0 then
        PaintSelection;
    end;
    if (FHoverLine >= 0) and (Row.Line = FHoverLine) then
    begin
      First := Max(FHoverLink.Start, Row.Start);
      Last := Min(FHoverLink.Start + FHoverLink.Len, Row.Start + Row.Len);
      if Last > First then
      begin
        Canvas.Pen.Style := psSolid;
        Canvas.Pen.Color := FFore;
        W := WidthTo(MeasureCanvas(Font), Line, Row.Start, First);
        Canvas.Line(W, Y + LH - 1, WidthTo(MeasureCanvas(Font), Line, Row.Start, Last),
          Y + LH - 1);
      end;
    end;
  end;

  { A thin bar at the right says where the lines in view are. }
  if Count > InView then
  begin
    BarHeight := Max(12, InView * LH * InView div Count);
    BarTop := (InView * LH - BarHeight) * FTop div Max(1, Count - InView);
    Canvas.Pen.Style := psClear;
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := FBar;
    Canvas.RoundRect(ClientWidth - ScrollBarWidth, BarTop, ClientWidth,
      BarTop + BarHeight, ScrollBarWidth, ScrollBarWidth);
    Canvas.Pen.Style := psSolid;
  end;
end;

end.
