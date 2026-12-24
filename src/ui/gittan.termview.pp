unit gittan.termview;

{** A terminal: the user's shell on a pty (gittan.pty) in a control that
  draws its screen (gittan.termscreen) in the editor's font and sends
  it what is typed.

  Start runs the shell in a folder; a timer takes what the shell wrote
  from the pty's reader thread, gives it to the screen, writes the
  screen's answers back and repaints when the screen changed (not while
  the program asked to finish drawing first, mode 2026, for at most a
  few ticks). When the shell ends, OnExit is raised.

  The cells are FCellW wide, a fraction of a pixel included, so a run of
  text drawn at once ends where the grid says; a character that is not
  plain ASCII (a wide one, a cluster, a line drawing) is drawn alone at
  its cell. The 16 colors are gittan.console's for the background.

  Keys go to the shell as xterm sends them (the cursor keys in either
  mode, with the modifiers as 1;5 and the like; the function keys;
  Ctrl and a letter as its control character; Alt and a key as ESC and
  the key, except on macOS, where Option types characters and Option
  with an arrow moves by words). Text comes through UTF8KeyPress, so
  dead keys and input methods work. Cmd stays with the menus on macOS;
  elsewhere Ctrl+Shift+C and Ctrl+Shift+V copy and paste, and Ctrl+C
  copies while something is selected. A paste goes in bracketed when
  the program asked for it, its line ends as returns.

  The mouse selects (double click a word, triple a line; Shift to
  select while a program takes the mouse), reported in lines that hold
  on to their text as it scrolls up into the history. A program that
  asked for the mouse (1000, 1002, 1003, with 1006's encoding or the
  old one) gets the clicks and the wheel; on the alternate screen the
  wheel is the arrow keys, as in other terminals, else it scrolls the
  history, which a key brings back to the bottom.

  An address, a file's name (with its line, as a compiler writes it) or
  a commit's id under the mouse is underlined when OnLinkCheck says it
  is one (an id it turns down is asked again as a file's name), and a click with Cmd (Ctrl elsewhere) hands it to OnLink; so
  is a hyperlink the program made (OSC 8). gittan.termlinks finds them
  in the line's text, the rows it wrapped over joined. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, ExtCtrls, LCLType, LMessages,
  gittan.pty, gittan.terminal, gittan.termscreen, gittan.termlinks, gittan.access;

type
  TGittanTermLinkEvent = procedure(Sender: TObject; const ALink: TGittanTermLink) of object;
  {** Whether ALink is something to open: a file that is there, a
    commit of the repository. }
  TGittanTermLinkCheck = function(Sender: TObject; const ALink: TGittanTermLink): boolean of object;

  { TGittanTermView }

  TGittanTermView = class(TCustomControl, IGittanAccessible)
  private
    type
    TSelPoint = record
      Line: int64;
      Col: integer;
    end;
  private
    FPty: TGittanPty;
    FReader: TGittanPtyReader;
    FScreen: TGittanTermScreen;
    FTimer: TTimer;
    FDir, FTitle: string;
    FRunning: boolean;
    FExitCode: integer;
    FCellW: double;
    { The font gives every ASCII letter one width, so a run of them drawn
      at once ends on the grid; a proportional one is drawn a cell at a
      time. }
    FFixed: boolean;
    FCellH, FAscent: integer;
    FBack, FFore, FBar, FSel: TColor;
    FPalette: array[0..15] of TColor;
    FScroll: integer;
    FPainted: QWord;
    FSyncTicks: integer;
    FSelA, FSelB: TSelPoint;
    FHasSel, FSelecting: boolean;
    { The selection's ends as Paint resolved them (a word's or a line's
      reach), once a paint rather than once a cell. }
    FPaintSel: boolean;
    FPaintA, FPaintB: TSelPoint;
    { The screen a selection was made on: one from the other screen is
      dropped when they switch. }
    FAltSwitches: integer;
    { The input left unread at the last tick, to tell a program that
      reads it, however slowly, from one that reads none. }
    FUnreadWas: integer;
    { What a tick took from the reader and the screen has not read yet:
      it stops at WorkCells, and the next tick goes on from here. }
    FRest: string;
    FSelWords, FSelLines: boolean;
    { Whether a tick saw the shell gone, and when it first did: a child
      left in the background that holds the terminal keeps the reader
      from its end, and the view finishes a moment after all the same. }
    FGone: boolean;
    FGoneAt: QWord;
    { A shell was started here before, so the next starts on a clean
      screen. }
    FUsed: boolean;
    { The buttons a program that takes the mouse heard go down and not
      up yet (0 left, 1 middle, 2 right). }
    FMouseHeld: set of 0..2;
    { The cell the program last heard the mouse at, so a move inside a
      cell sends nothing. }
    FMouseCol, FMouseRow: integer;
    { The link under the mouse, from FHoverA to FHoverB, found for
      the cell FHoverCol, FHoverRow of the screen at FHoverVersion. }
    FHover, FLinkDown: boolean;
    FHoverLink: TGittanTermLink;
    FHoverA, FHoverB: TSelPoint;
    { The link the button went down on, as it was read then, and where
      it is. }
    FDownLink: TGittanTermLink;
    FDownA, FDownB: TSelPoint;
    { Where the shell said it was at the press (WorkPlace): a file's
      name is looked for there, so one said in between names another
      file. }
    FDownPlace: string;
    FHoverCol, FHoverRow: integer;
    FHoverVersion: QWord;
    { What the wheel turned that did not make a whole step yet: a trackpad
      sends many small deltas. }
    FWheelRest: integer;
    FOnExit, FOnTitle: TNotifyEvent;
    FOnLink: TGittanTermLinkEvent;
    FOnLinkCheck: TGittanTermLinkCheck;
    procedure Tick(Sender: TObject);
    procedure Finish;
    procedure Measure;
    procedure FitScreen;
    function ColX(ACol: integer): integer;
    function GridCols: integer;
    function GridRows: integer;
    function ColorOf(AColor: longint; ADefault: TColor): TColor;
    function CellAt(X, Y: integer; out ACol, ARow: integer): boolean;
    {** Where a file's name in the output is looked for from: the folder
      the shell named last (or that it is remote, or not known) and the
      one it started in. }
    function WorkPlace: string;
    function SelPoint(ACol, ARow: integer): TSelPoint;
    function SelOrdered(out A, B: TSelPoint): boolean;
    function InSel(ARow, ACol: integer): boolean;
    procedure ExtendSel(var A, B: TSelPoint);
    procedure Send(const AData: string);
    procedure SendReport(const AData: string);
    function SendMouse(AButton, ACol, ARow: integer; APress: boolean;
      AShift: TShiftState): boolean;
    function MouseTaken(AShift: TShiftState): boolean;
    procedure ScrollLines(ADelta: integer);
    function LinkAt(ACol, ARow: integer; out ALink: TGittanTermLink;
      out A, B: TSelPoint): boolean;
    procedure UpdateHover(ACol, ARow: integer; AShift: TShiftState);
    procedure ClearHover(AInvalidate: boolean = True);
    procedure WMGetDlgCode(var Message: TLMNoParams); message LM_GETDLGCODE;
    procedure CMWantSpecialKey(var Message: TLMessage); message CM_WANTSPECIALKEY;
    { IGittanAccessible: the view is one text, its value the screen's
      rows as they are now. }
    function AccessCount: integer;
    function AccessItem(AIndex: integer): TGittanAccessItem;
    function AccessPress(AIndex: integer): boolean;
  protected
    procedure CreateWnd; override;
    procedure Paint; override;
    procedure Resize; override;
    procedure FontChanged(Sender: TObject); override;
    procedure KeyDown(var Key: word; Shift: TShiftState); override;
    procedure UTF8KeyPress(var UTF8Key: TUTF8Char); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer); override;
    procedure MouseLeave; override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: integer;
      MousePos: TPoint): boolean; override;
    procedure DoEnter; override;
    procedure DoExit; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    {** Starts the user's shell in ADir; false, with the reason shown in
      the terminal, when it could not. }
    function Start(const ADir: string): boolean;
    {** Hangs up on the shell. }
    procedure Stop;
    {** The background, the default text, the scroll bar and the
      selection; the background picks the light or the dark 16 colors. }
    procedure SetColors(ABack, AText, ABar, ASelection: TColor);
    procedure CopySelection;
    {** Types AText as pasted. }
    procedure Paste(const AText: string);
    procedure PasteClipboard;
    procedure SelectAll;
    function SelectedText: string;
    {** Writes AText to the shell as if typed, e.g. a command and #13. }
    procedure SendText(const AText: string);
    property Screen: TGittanTermScreen read FScreen;
    property Running: boolean read FRunning;
    property ExitCode: integer read FExitCode;
    property Dir: string read FDir;
    {** The title the shell gave its window (OSC 0 or 2). }
    property Title: string read FTitle;
    property OnExit: TNotifyEvent read FOnExit write FOnExit;
    property OnTitle: TNotifyEvent read FOnTitle write FOnTitle;
    {** A click with Cmd (Ctrl elsewhere) on a link. }
    property OnLink: TGittanTermLinkEvent read FOnLink write FOnLink;
    {** Asked before a link is underlined or opened; with none, every
      link counts. }
    property OnLinkCheck: TGittanTermLinkCheck read FOnLinkCheck write FOnLinkCheck;
    property Font;
  end;

implementation

uses
  Math, StrUtils, Clipbrd, gittan.console, gittan.theme;

resourcestring
  rsTermAccessName = 'Terminal';

const
  ScrollBarWidth = 4;
  { Of the 15 ms between ticks, at most this long goes to reading what
    came, in pieces of ChunkSize, so a program that writes fast leaves
    the window time to answer; the rest waits in the reader. A piece is
    small, since a short command may change a whole screen: 16 KB of
    scrolls by 40 rows were 16 million cells before the clock was
    looked at. }
  ReadMs = 8;
  ChunkSize = 2048;
  { The cells the screen may erase, fill or scroll in before the clock
    is asked again: about a millisecond's worth. }
  WorkCells = 250000;
  { Ticks of the timer a program may hold its drawing back (mode 2026). }
  MaxSyncTicks = 12;
  { The most input the program may leave unread while the screen's own
    answers are still added to it. }
  MaxUnreadReplies = 65536;
  { The most it may leave unread while it reads some of it, past which
    the answers are dropped all the same: one that reads a byte a tick
    and asks for more answers than that would grow the queue still. }
  MaxReadingReplies = 16 * MaxUnreadReplies;
  WheelLines = 3;
  { The rows of one wrapped line read on either side of the mouse's
    row for a link. }
  LinkRows = 8;
  LinkModifier = {$ifdef darwin}ssMeta{$else}ssCtrl{$endif};

{ TGittanTermView }

constructor TGittanTermView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque, csTripleClicks];
  TabStop := True;
  FScreen := TGittanTermScreen.Create(80, 24);
  FTimer := TTimer.Create(Self);
  FTimer.Enabled := False;
  FTimer.Interval := 15;
  FTimer.OnTimer := @Tick;
  FCellW := 8;
  FCellH := 16;
  FMouseHeld := [];
  FMouseCol := -1;
  FMouseRow := -1;
  FFixed := True;
  FHoverCol := -1;
  FHoverRow := -1;
  SetColors(clWindow, clWindowText, clBtnShadow, clHighlight);
end;

destructor TGittanTermView.Destroy;
begin
  FTimer.Enabled := False;
  Stop;
  { The reader looks at Terminated every 100 ms; the pty after it. }
  FreeAndNil(FReader);
  FreeAndNil(FPty);
  { The screen after the control: taking the focus away on the way out
    runs DoExit, which reads it. }
  inherited Destroy;
  FScreen.Free;
end;

procedure TGittanTermView.SetColors(ABack, AText, ABar, ASelection: TColor);
var
  i: integer;
begin
  FBack := ABack;
  FFore := AText;
  FBar := ABar;
  FSel := ASelection;
  Color := ABack;
  for i := 0 to 15 do
    FPalette[i] := TermPaletteColor(i, IsDarkBack(ABack));
  Invalidate;
end;

function TGittanTermView.ColorOf(AColor: longint; ADefault: TColor): TColor;
begin
  if AColor = TermDefault then
    Result := ADefault
  else if AColor and TermRGB <> 0 then
    Result := RGBToColor((AColor shr 16) and $FF, (AColor shr 8) and $FF, AColor and $FF)
  else if AColor < 16 then
    Result := FPalette[AColor]
  else
  begin
    AColor := TermPaletteRGB(AColor);
    Result := RGBToColor((AColor shr 16) and $FF, (AColor shr 8) and $FF, AColor and $FF);
  end;
end;

function TGittanTermView.Start(const ADir: string): boolean;
var
  Env: TStringList;
begin
  Stop;
  { A shell started again starts on a clean screen. }
  if FUsed then
  begin
    FScreen.Restart;
    FAltSwitches := FScreen.AltSwitches;
    FScroll := 0;
    FHasSel := False;
  end;
  { No session until the new one is up: a start that fails (the folder
    is gone) must not leave the old one's timer and state behind. }
  FTimer.Enabled := False;
  FRunning := False;
  { A button held as the last shell ended had its release go nowhere
    (the panel hid): the next shell's program never saw it pressed. }
  FMouseHeld := [];
  { Nor did a selection being dragged or a link pressed end: the next
    move of the mouse would go on with it. }
  FSelecting := False;
  FLinkDown := False;
  FUnreadWas := 0;
  ClearHover(False);
  FreeAndNil(FReader);
  FreeAndNil(FPty);
  FRest := '';
  FDir := ADir;
  FitScreen;
  FUsed := True;
  FPty := TGittanPty.Create;
  Env := TStringList.Create;
  try
    TermEnvironment(Env);
    Result := FPty.Start(DefaultTermShell, DefaultTermArgs, ADir, Env,
      FScreen.Cols, FScreen.Rows);
  finally
    Env.Free;
  end;
  if not Result then
  begin
    FScreen.Write(#27'[31m' + FPty.Error + #27'[0m'#13#10);
    Invalidate;
    Exit;
  end;
  FGone := False;
  FGoneAt := 0;
  { Running only once the reader is up: a reader that cannot start
    leaves the view not running, so the next ShowBottom starts again;
    its shell goes now, not with the next start. }
  try
    FReader := TGittanPtyReader.Create(FPty);
  except
    on E: Exception do
    begin
      FreeAndNil(FPty);
      FScreen.Write(#27'[31m' + E.Message + #27'[0m'#13#10);
      Invalidate;
      Exit(False);
    end;
  end;
  FRunning := True;
  FTimer.Enabled := True;
end;

procedure TGittanTermView.Stop;
begin
  if FPty <> nil then
    FPty.Terminate;
end;

procedure TGittanTermView.Tick(Sender: TObject);
const
  { How long after the shell went the view finishes though the output
    has not ended, in milliseconds: on Windows past the reader's 2 s. }
  GoneWait = {$ifdef windows}3000{$else}300{$endif};
var
  R: string;
  Before, Unmoved, MovedFirst, MovedLast: int64;
  Began: QWord;
  Took, WasEnded, Reads: boolean;
  Unread: integer;
begin
  { Both go together (Finish, Start); a start that failed has a pty but
    no reader. }
  if (FReader = nil) or (FPty = nil) then
    Exit;
  { What the shell could not take yet of a paste or the keys. }
  if FPty.HasPending then
    FPty.Flush;
  Unread := FPty.PendingSize;
  Reads := Unread < FUnreadWas;
  FUnreadWas := Unread;
  Took := False;
  { Asked before the reading: the reader sets it after its last piece,
    so with it set and nothing to take, nothing is left to show. }
  WasEnded := FReader.Ended;
  Before := FScreen.LinesPushed;
  Began := GetTickCount64;
  repeat
    if FRest = '' then
      FRest := FReader.Take(ChunkSize);
    if FRest = '' then
      Break;
    Took := True;
    { The clock is asked after WorkCells at most, not after a chunk:
      a chunk of short commands that each fill the screen (DECALN, ED 2)
      took 25 ms on 200 by 60 cells and 100 ms on 400 by 120. }
    Delete(FRest, 1, FScreen.WriteSome(FRest, WorkCells));
  until GetTickCount64 - Began >= ReadMs;
  if Took then
  begin
    { The link under the mouse may be other text now. Not painted while
      the program holds the screen for a synchronized update: the paint
      that ends it leaves the underline out. }
    ClearHover(not FScreen.SyncUpdate);
    { The screen's answers to what the program asked, unless it reads
      nothing: one that asks for the cursor's place over and over
      without taking the answers would have them kept without end.
      Past the limit they still go to one that took some of what waits
      since the last tick (a long paste it works through), which may
      wait for the answer, up to a higher limit, as one that reads a
      little and asks a lot would grow the queue as well. What the user
      typed is kept all the same. }
    R := FScreen.TakeResponse;
    if (R <> '') and ((FPty.PendingSize < MaxUnreadReplies) or
      (Reads and (FPty.PendingSize < MaxReadingReplies))) then
    begin
      FPty.Write(R);
      FUnreadWas := FPty.PendingSize;
    end;
    { A selection does not carry over to the other screen: its lines
      would name other text there. }
    if FScreen.AltSwitches <> FAltSwitches then
    begin
      FAltSwitches := FScreen.AltSwitches;
      FHasSel := False;
      FSelecting := False;
      { The alternate screen has no history: scrolled back, the view
        would show the main screen's over it until a key came. }
      if FScreen.AltScreen then
        FScroll := 0;
    end;
    { A region that ends over the last row scrolled: the rows under it
      stayed while the lines' numbers moved on, so a selection that
      reaches them would name other text. So would a drag whose press
      is there and has not moved yet (FSelecting without FHasSel): its
      anchor is in FSelA and FSelB all the same. }
    Unmoved := FScreen.TakeUnmoved;
    if (FHasSel or FSelecting) and (Max(FSelA.Line, FSelB.Line) >= Unmoved) then
    begin
      FHasSel := False;
      FSelecting := False;
    end;
    { A region that scrolled inside the screen, or lines inserted or
      deleted, put other text under the numbers of the rows they moved. }
    if FScreen.TakeMoved(MovedFirst, MovedLast) and (FHasSel or FSelecting) and
      (Max(FSelA.Line, FSelB.Line) >= MovedFirst) and
      (Min(FSelA.Line, FSelB.Line) <= MovedLast) then
    begin
      FHasSel := False;
      FSelecting := False;
    end;
    { Scrolled back, the view stays on the lines it shows. }
    if FScroll > 0 then
      FScroll := Min(FScroll + integer(FScreen.LinesPushed - Before), FScreen.HistoryCount);
    if FScreen.Title <> FTitle then
    begin
      FTitle := FScreen.Title;
      if Assigned(FOnTitle) then
        FOnTitle(Self);
    end;
  end;
  if FScreen.Version <> FPainted then
  begin
    if FScreen.SyncUpdate and (FSyncTicks < MaxSyncTicks) then
      Inc(FSyncTicks)
    else
    begin
      FSyncTicks := 0;
      Invalidate;
    end;
  end;
  { The shell is gone and the terminal closed, or a moment has passed
    since it went (a child it left in the background may hold the
    terminal open); a shell that only closed its terminal still runs.
    On Windows the reader closes the console itself, once its pipe was
    quiet for a while after the exit or at most 2 s after it (TGittanPty
    .WaitReadable), and that ends the output: finishing before it would
    close the pipe under conhost's last frame. The moment there is
    longer than that, only for a close that never ends the reader. }
  if FPty.Running then
    FGone := False
  else
  begin
    if not FGone then
    begin
      FGone := True;
      FGoneAt := GetTickCount64;
    end;
    { Finish frees the reader and the pty: nothing may follow it here. }
    if not Took and (WasEnded or (GetTickCount64 >= FGoneAt + GoneWait)) then
      Finish;
  end;
end;

procedure TGittanTermView.Finish;
var
  i: integer;
begin
  FTimer.Enabled := False;
  FRunning := False;
  { The terminal closed as the shell ended; its status is there now or
    a moment later. }
  for i := 1 to 50 do
  begin
    if not FPty.Running then
      Break;
    Sleep(2);
  end;
  FExitCode := FPty.ExitCode;
  { The shell is reaped; the reader stops within 100 ms, the pty after
    it, as in Destroy. A tick (none comes, the timer is off) and every
    other use look for them first. }
  FreeAndNil(FReader);
  FreeAndNil(FPty);
  Invalidate;
  if Assigned(FOnExit) then
    FOnExit(Self);
end;

procedure TGittanTermView.Measure;
var
  M: string;
begin
  if not HandleAllocated then
    Exit;
  Canvas.Font := Font;
  Canvas.Font.Style := [];
  M := StringOfChar('M', 100);
  FCellW := Max(1.0, Canvas.TextWidth(M) / 100);
  FFixed := (Canvas.TextWidth('i') = Canvas.TextWidth('M')) and
    (Canvas.TextWidth('W') = Canvas.TextWidth('M'));
  FAscent := 0;
  FCellH := Max(1, Canvas.TextHeight('Xg|'));
end;

function TGittanTermView.ColX(ACol: integer): integer;
begin
  Result := Px(6) + Round(ACol * FCellW);
end;

function TGittanTermView.GridCols: integer;
begin
  Result := Max(2, Trunc((ClientWidth - 2 * Px(6) - Px(ScrollBarWidth)) / FCellW));
end;

function TGittanTermView.GridRows: integer;
begin
  Result := Max(1, (ClientHeight - 2 * Px(4)) div FCellH);
end;

procedure TGittanTermView.FitScreen;
var
  Before: int64;
  OldCols: integer;
begin
  Measure;
  if (ClientWidth <= 0) or (ClientHeight <= 0) then
    Exit;
  Before := FScreen.LinesPushed;
  OldCols := FScreen.Cols;
  FScreen.Resize(GridCols, GridRows);
  if FPty <> nil then
    FPty.Resize(FScreen.Cols, FScreen.Rows);
  { Scrolled back, the view stays on its lines when rows go to the
    history or come back from it. }
  if FScroll > 0 then
    FScroll := Max(0, FScroll + integer(FScreen.LinesPushed - Before));
  FScroll := Min(FScroll, FScreen.HistoryCount);
  { The alternate screen's rows stay where they are while the hidden
    main one's go to the history or come back: a selection on them
    keeps its rows, as does a press that has not moved yet. }
  if (FHasSel or FSelecting) and FScreen.AltScreen then
  begin
    Inc(FSelA.Line, FScreen.LinesPushed - Before);
    Inc(FSelB.Line, FScreen.LinesPushed - Before);
  end;
  { A selection that reaches rows the screen no longer has would name
    what is written there once it grows again. Rows that went into the
    history are still theirs. }
  if (FHasSel or FSelecting) and
    (Max(FSelA.Line, FSelB.Line) >= FScreen.LinesPushed + FScreen.Rows) then
  begin
    FHasSel := False;
    FSelecting := False;
  end;
  { Narrower, the rows on the screen lost the cells past the new edge
    (a program redraws them for the new width), so a selection that
    reaches them would name other text; one wholly in the history keeps
    the cells it had. }
  if (FHasSel or FSelecting) and (FScreen.Cols < OldCols) and
    (Max(FSelA.Line, FSelB.Line) >= FScreen.LinesPushed) then
  begin
    FHasSel := False;
    FSelecting := False;
  end;
  Invalidate;
end;

procedure TGittanTermView.Resize;
begin
  inherited Resize;
  FitScreen;
end;

procedure TGittanTermView.FontChanged(Sender: TObject);
begin
  inherited FontChanged(Sender);
  FitScreen;
end;

{ ---- painting ---- }

procedure TGittanTermView.CreateWnd;
begin
  inherited CreateWnd;
  AccessAttach(Self);
end;

function TGittanTermView.AccessCount: integer;
begin
  Result := 1;
end;

function TGittanTermView.AccessItem(AIndex: integer): TGittanAccessItem;
var
  i, Last: integer;
begin
  Result := Default(TGittanAccessItem);
  Result.Role := garText;
  Result.Name := rsTermAccessName;
  Result.Help := FTitle;
  Result.Enabled := True;
  { The rows of the screen, without the blank ones under the last
    written: the history is not read out with them. }
  Last := FScreen.Rows - 1;
  while (Last >= 0) and (FScreen.RowText(Last) = '') do
    Dec(Last);
  for i := 0 to Last do
  begin
    if i > 0 then
      Result.Value := Result.Value + LineEnding;
    Result.Value := Result.Value + FScreen.RowText(i);
  end;
end;

function TGittanTermView.AccessPress(AIndex: integer): boolean;
begin
  Result := CanSetFocus;
  if Result then
    SetFocus;
end;

procedure TGittanTermView.Paint;
var
  Rows, Cols, V, Index, C, Last, RunStart, Y, X0, X1, BarH, BarTop, Total: integer;
  R: PGittanTermRow;
  Cell: TGittanTermCell;
  Fore, Back, Swap, RunFore: TColor;
  RunStyles, Styles: TFontStyles;
  Run, S: string;
  Simple: boolean;

  procedure CellColors(const ACell: TGittanTermCell; ASelected: boolean;
    out AFore, ABack: TColor; out AStyles: TFontStyles);
  begin
    AFore := ColorOf(ACell.Style.Fore, FFore);
    ABack := ColorOf(ACell.Style.Back, FBack);
    if taInverse in ACell.Style.Attrs then
    begin
      Swap := AFore;
      AFore := ABack;
      ABack := Swap;
    end;
    if taDim in ACell.Style.Attrs then
      AFore := MixColor(AFore, ABack, 0.5);
    { Hidden after the selection's background, so a hidden cell stays
      hidden selected too. }
    if ASelected then
      ABack := FSel;
    if taHidden in ACell.Style.Attrs then
      AFore := ABack;
    AStyles := [];
    if taBold in ACell.Style.Attrs then
      Include(AStyles, fsBold);
    if taItalic in ACell.Style.Attrs then
      Include(AStyles, fsItalic);
    if taUnderline in ACell.Style.Attrs then
      Include(AStyles, fsUnderline);
    if taStrike in ACell.Style.Attrs then
      Include(AStyles, fsStrikeOut);
  end;

  procedure FlushRun;
  begin
    if Run = '' then
      Exit;
    Canvas.Font.Style := RunStyles;
    Canvas.Font.Color := RunFore;
    Canvas.TextOut(ColX(RunStart), Y, Run);
    Run := '';
  end;

begin
  FPainted := FScreen.Version;
  FPaintSel := SelOrdered(FPaintA, FPaintB);
  Canvas.Font := Font;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := FBack;
  Canvas.FillRect(ClientRect);
  Rows := FScreen.Rows;
  Cols := FScreen.Cols;
  for V := 0 to Rows - 1 do
  begin
    Index := V - FScroll;
    if Index < -FScreen.HistoryCount then
      Continue;
    R := FScreen[Index];
    Y := Px(4) + V * FCellH;
    Last := Min(Cols, Length(R^.Cells)) - 1;
    { The backgrounds first, in runs. }
    C := 0;
    while C <= Last do
    begin
      CellColors(R^.Cells[C], InSel(Index, C), Fore, Back, Styles);
      RunStart := C;
      while (C + 1 <= Last) do
      begin
        CellColors(R^.Cells[C + 1], InSel(Index, C + 1), Fore, Swap, Styles);
        if Swap <> Back then
          Break;
        Inc(C);
      end;
      if Back <> FBack then
      begin
        Canvas.Brush.Style := bsSolid;
        Canvas.Brush.Color := Back;
        Canvas.FillRect(Rect(ColX(RunStart), Y, ColX(C + 1), Y + FCellH));
      end;
      Inc(C);
    end;
    { Then the text: runs of plain ASCII in one style at once, any other
      character alone at its cell, every one with a proportional font. }
    Canvas.Brush.Style := bsClear;
    Run := '';
    RunStart := 0;
    RunFore := FFore;
    RunStyles := [];
    for C := 0 to Last do
    begin
      Cell := R^.Cells[C];
      if Cell.Ch = TermWideTail then
        Continue;
      CellColors(Cell, InSel(Index, C), Fore, Back, Styles);
      Simple := (Cell.Ch < $7F);
      if Simple and FFixed and (Run <> '') and (Fore = RunFore) and (Styles = RunStyles) and
        (RunStart + Length(Run) = C) then
      begin
        if Cell.Ch = 0 then
          Run := Run + ' '
        else
          Run := Run + Chr(Cell.Ch);
        Continue;
      end;
      FlushRun;
      if Simple then
      begin
        RunStart := C;
        RunFore := Fore;
        RunStyles := Styles;
        if Cell.Ch = 0 then
          Run := ' '
        else
          Run := Chr(Cell.Ch);
      end
      else
      begin
        S := FScreen.CellText(Cell);
        Canvas.Font.Style := Styles;
        Canvas.Font.Color := Fore;
        Canvas.TextOut(ColX(C), Y, S);
      end;
    end;
    FlushRun;
    { The link under the mouse. }
    if FHover and (FScreen.LinesPushed + Index >= FHoverA.Line) and
      (FScreen.LinesPushed + Index <= FHoverB.Line) and (Last >= 0) then
    begin
      X0 := 0;
      X1 := Last;
      if FScreen.LinesPushed + Index = FHoverA.Line then
        X0 := Min(FHoverA.Col, Last);
      if FScreen.LinesPushed + Index = FHoverB.Line then
        X1 := Min(FHoverB.Col, Last);
      if (X1 < Last) and (R^.Cells[X1 + 1].Ch = TermWideTail) then
        Inc(X1);
      Canvas.Brush.Style := bsSolid;
      Canvas.Brush.Color := FFore;
      Canvas.FillRect(Rect(ColX(X0), Y + FCellH - Max(1, Px(1)) - 1, ColX(X1 + 1),
        Y + FCellH - 1));
    end;
    { Overlines, which the font has no style for; none on hidden text. }
    for C := 0 to Last do
      if (taOverline in R^.Cells[C].Style.Attrs) and
        not (taHidden in R^.Cells[C].Style.Attrs) then
      begin
        CellColors(R^.Cells[C], False, Fore, Back, Styles);
        Canvas.Brush.Style := bsSolid;
        Canvas.Brush.Color := Fore;
        Canvas.FillRect(Rect(ColX(C), Y, ColX(C + 1), Y + Max(1, Px(1))));
      end;
  end;

  { The cursor: filled while the terminal has the focus, an outline
    otherwise; the shape the program asked for. }
  if FRunning and FScreen.CursorVisible and (FScreen.CursorY + FScroll < Rows) then
  begin
    V := FScreen.CursorY + FScroll;
    Y := Px(4) + V * FCellH;
    C := FScreen.CursorX;
    X0 := ColX(C);
    X1 := ColX(C + 1);
    R := FScreen[FScreen.CursorY];
    if (C + 1 < Length(R^.Cells)) and (R^.Cells[C + 1].Ch = TermWideTail) then
      X1 := ColX(C + 2);
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := FFore;
    if not Focused then
    begin
      Canvas.Brush.Style := bsClear;
      Canvas.Pen.Color := FFore;
      Canvas.Rectangle(X0, Y, X1, Y + FCellH);
    end
    else
      case FScreen.CursorShape of
        3, 4: Canvas.FillRect(Rect(X0, Y + FCellH - Max(2, Px(2)), X1, Y + FCellH));
        5, 6: Canvas.FillRect(Rect(X0, Y, X0 + Max(2, Px(2)), Y + FCellH));
        else
        begin
          Canvas.FillRect(Rect(X0, Y, X1, Y + FCellH));
          Cell := R^.Cells[C];
          if (Cell.Ch <> 0) and (Cell.Ch <> TermWideTail) and
            not (taHidden in Cell.Style.Attrs) then
          begin
            Canvas.Brush.Style := bsClear;
            Canvas.Font.Style := [];
            Canvas.Font.Color := FBack;
            Canvas.TextOut(X0, Y, FScreen.CellText(Cell));
          end;
        end;
      end;
  end;

  { Where the lines in view are, while scrolled back. }
  Total := FScreen.HistoryCount + Rows;
  if FScroll > 0 then
  begin
    BarH := Max(Px(12), ClientHeight * Rows div Total);
    BarTop := (ClientHeight - BarH) * (FScreen.HistoryCount - FScroll) div
      Max(1, FScreen.HistoryCount);
    Canvas.Pen.Style := psClear;
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := FBar;
    Canvas.RoundRect(ClientWidth - Px(ScrollBarWidth) - 1, BarTop, ClientWidth - 1,
      BarTop + BarH, Px(ScrollBarWidth), Px(ScrollBarWidth));
    Canvas.Pen.Style := psSolid;
  end;
end;

{ ---- keys ---- }

procedure TGittanTermView.WMGetDlgCode(var Message: TLMNoParams);
begin
  Message.Result := DLGC_WANTALLKEYS or DLGC_WANTARROWS or DLGC_WANTTAB or
    DLGC_WANTCHARS;
end;

procedure TGittanTermView.CMWantSpecialKey(var Message: TLMessage);
begin
  { Tab, the arrows, Return and Escape are the shell's, not the form's. }
  Message.Result := 1;
end;

procedure TGittanTermView.Send(const AData: string);
begin
  if (AData = '') or (FPty = nil) or not FRunning then
    Exit;
  { Back to the bottom as a scroll does, the link under the mouse
    forgotten with the rows it was on. }
  ScrollLines(-FScroll);
  FPty.Write(AData);
end;

{ A report the user did not type (focus in or out): the view stays
  where it was scrolled. }
procedure TGittanTermView.SendReport(const AData: string);
begin
  if (FPty <> nil) and FRunning then
    FPty.Write(AData);
end;

procedure TGittanTermView.SendText(const AText: string);
begin
  Send(AText);
end;

procedure TGittanTermView.KeyDown(var Key: word; Shift: TShiftState);
var
  Mods: integer;
  App: boolean;
  S: string;
  Mac, Ctrl, Alt, Copied: boolean;

  function Cursor(AFinal: char): string;
  begin
    if Mods > 1 then
      Result := #27'[1;' + IntToStr(Mods) + AFinal
    else if App then
      Result := #27'O' + AFinal
    else
      Result := #27'[' + AFinal;
  end;

  function Tilde(ACode: integer): string;
  begin
    if Mods > 1 then
      Result := #27'[' + IntToStr(ACode) + ';' + IntToStr(Mods) + '~'
    else
      Result := #27'[' + IntToStr(ACode) + '~';
  end;

  function SS3(AFinal: char): string;
  begin
    if Mods > 1 then
      Result := #27'[1;' + IntToStr(Mods) + AFinal
    else
      Result := #27'O' + AFinal;
  end;

begin
  {$IFDEF DARWIN}
  Mac := True;
  { Cmd belongs to the menus. }
  if ssMeta in Shift then
    Exit;
  {$ELSE}
  Mac := False;
  {$ENDIF}
  Ctrl := ssCtrl in Shift;
  Alt := ssAlt in Shift;
  { Ctrl+Tab is the window's (the tabs), and so is Ctrl+J off macOS
    (hiding the terminal; the shell reads it as Return anyway). }
  if Ctrl and not Alt and not (ssShift in Shift) and
    ((Key = VK_TAB) or (not Mac and (Key = VK_J))) then
    Exit;
  {$IFDEF WINDOWS}
  { Alt+F4 closes the window and Alt+Space opens its menu, as in
    Windows Terminal. }
  if Alt and not Ctrl and (Key in [VK_F4, VK_SPACE]) then
    Exit;
  {$ENDIF}
  if not Mac and Ctrl and (ssShift in Shift) and not Alt then
  begin
    if Key = VK_C then
    begin
      CopySelection;
      Key := 0;
      Exit;
    end;
    if Key = VK_V then
    begin
      PasteClipboard;
      Key := 0;
      Exit;
    end;
    { Other Ctrl+Shift letters go on to the menus. }
    if Key in [VK_A..VK_Z] then
      Exit;
  end;
  if not Mac and (Key = VK_INSERT) and (Shift = [ssShift]) then
  begin
    PasteClipboard;
    Key := 0;
    Exit;
  end;
  { Shift with Page Up and Down scrolls back, as in other terminals. }
  if (Shift = [ssShift]) and (Key in [VK_PRIOR, VK_NEXT]) and not FScreen.AltScreen then
  begin
    if Key = VK_PRIOR then
      ScrollLines(FScreen.Rows - 1)
    else
      ScrollLines(-(FScreen.Rows - 1));
    Key := 0;
    Exit;
  end;
  Mods := 1;
  if ssShift in Shift then
    Inc(Mods, 1);
  if Alt then
    Inc(Mods, 2);
  if Ctrl then
    Inc(Mods, 4);
  App := FScreen.AppCursorKeys;
  S := '';
  case Key of
    VK_UP: S := Cursor('A');
    VK_DOWN: S := Cursor('B');
    VK_RIGHT:
      if Mac and Alt and not Ctrl then
        S := #27'f'
      else
        S := Cursor('C');
    VK_LEFT:
      if Mac and Alt and not Ctrl then
        S := #27'b'
      else
        S := Cursor('D');
    VK_HOME: S := Cursor('H');
    VK_END: S := Cursor('F');
    VK_PRIOR: S := Tilde(5);
    VK_NEXT: S := Tilde(6);
    VK_INSERT: S := Tilde(2);
    VK_DELETE: S := Tilde(3);
    VK_F1: S := SS3('P');
    VK_F2: S := SS3('Q');
    VK_F3: S := SS3('R');
    VK_F4: S := SS3('S');
    VK_F5: S := Tilde(15);
    VK_F6: S := Tilde(17);
    VK_F7: S := Tilde(18);
    VK_F8: S := Tilde(19);
    VK_F9: S := Tilde(20);
    VK_F10: S := Tilde(21);
    VK_F11: S := Tilde(23);
    VK_F12: S := Tilde(24);
    VK_RETURN:
      if Alt and not Mac then
        S := #27#13
      else
        S := #13;
    VK_BACK:
      if Ctrl and not Alt then
        S := #8
      else if Alt then
        S := #27#127
      else
        S := #127;
    VK_TAB:
      if ssShift in Shift then
        S := #27'[Z'
      else
        S := #9;
    VK_ESCAPE: S := #27;
    VK_SPACE:
      if Ctrl and not Alt then
        S := #0;
    VK_A..VK_Z:
      if Ctrl and not Alt then
      begin
        { Ctrl+C copies what is selected, as Windows Terminal does. A
          selection of lines the history has lost is no text: the key
          is the shell's then. }
        if not Mac and (Key = VK_C) and FHasSel and not (ssShift in Shift) then
        begin
          Copied := SelectedText <> '';
          if Copied then
            CopySelection;
          FHasSel := False;
          Invalidate;
          if Copied then
          begin
            Key := 0;
            Exit;
          end;
        end;
        S := Chr(Key - VK_A + 1);
      end
      else if Alt and not Ctrl and not Mac then
      begin
        if ssShift in Shift then
          S := #27 + Chr(Key)
        else
          S := #27 + Chr(Key - VK_A + Ord('a'));
      end;
    VK_0..VK_9:
      if Alt and not Ctrl and not Mac and not (ssShift in Shift) then
        S := #27 + Chr(Key)
      else if Ctrl and not Alt then
        case Key of
          VK_2: S := #0;
          VK_6: S := #30;
        end;
    { In application keypad mode (DECKPAM) the keypad's digits send
      ESC O p to ESC O y, as xterm; otherwise they type the digit. }
    VK_NUMPAD0..VK_NUMPAD9:
      if FScreen.AppKeypad and not Ctrl and not Alt then
        S := #27'O' + Chr(Ord('p') + Key - VK_NUMPAD0);
    { Not with Alt: Windows reports AltGr as Ctrl+Alt, and AltGr on these
      keys types \, [, ] and the like on many layouts. }
    VK_OEM_4: if Ctrl and not Alt then S := #27;
    VK_OEM_5: if Ctrl and not Alt then S := #28;
    VK_OEM_6: if Ctrl and not Alt then S := #29;
    VK_OEM_MINUS: if Ctrl and not Alt then S := #31;
  end;
  if S <> '' then
  begin
    if FHasSel then
    begin
      FHasSel := False;
      Invalidate;
    end;
    Send(S);
    Key := 0;
  end;
end;

procedure TGittanTermView.UTF8KeyPress(var UTF8Key: TUTF8Char);
begin
  { Control characters came through KeyDown. }
  if (UTF8Key = '') or (UTF8Key[1] < ' ') or (UTF8Key = #127) then
  begin
    UTF8Key := '';
    Exit;
  end;
  if FHasSel then
  begin
    FHasSel := False;
    Invalidate;
  end;
  Send(UTF8Key);
  UTF8Key := '';
end;

{ ---- selection and clipboard ---- }

function TGittanTermView.WorkPlace: string;
begin
  Result := FScreen.WorkDir + #0 + BoolToStr(FScreen.WorkRemote, '1', '0') +
    BoolToStr(FScreen.WorkUnknown, '1', '0') + #0 + FDir;
end;

function TGittanTermView.CellAt(X, Y: integer; out ACol, ARow: integer): boolean;
begin
  ACol := EnsureRange(Trunc((X - Px(6)) / FCellW), 0, FScreen.Cols - 1);
  { Paint starts column ACol at ColX(ACol), rounded: the column that
    holds X by the same edges. }
  while (ACol > 0) and (X < ColX(ACol)) do
    Dec(ACol);
  while (ACol < FScreen.Cols - 1) and (X >= ColX(ACol + 1)) do
    Inc(ACol);
  ARow := EnsureRange((Y - Px(4)) div FCellH, 0, FScreen.Rows - 1);
  Result := (X >= 0) and (Y >= 0) and (X < ClientWidth) and (Y < ClientHeight);
end;

{ The cell at view row ARow, as a line that keeps to its text. }
function TGittanTermView.SelPoint(ACol, ARow: integer): TSelPoint;
begin
  Result.Line := FScreen.LinesPushed + ARow - FScroll;
  Result.Col := ACol;
end;

function TGittanTermView.SelOrdered(out A, B: TSelPoint): boolean;

  { The code point of the cell at line ALine, column ACol; 0 for none. }
  function CellCh(ALine: int64; ACol: integer): cardinal;
  var
    Index: integer;
    R: PGittanTermRow;
  begin
    Result := 0;
    Index := integer(ALine - FScreen.LinesPushed);
    if (Index < -FScreen.HistoryCount) or (Index >= FScreen.Rows) or (ACol < 0) then
      Exit;
    R := FScreen[Index];
    if ACol < Length(R^.Cells) then
      Result := R^.Cells[ACol].Ch;
  end;

begin
  Result := FHasSel;
  if (FSelA.Line < FSelB.Line) or ((FSelA.Line = FSelB.Line) and (FSelA.Col <= FSelB.Col)) then
  begin
    A := FSelA;
    B := FSelB;
  end
  else
  begin
    A := FSelB;
    B := FSelA;
  end;
  if FSelWords or FSelLines then
    ExtendSel(A, B);
  { A wide character is selected whole: an end on its tail takes its
    head, an end on its head its tail. }
  if CellCh(A.Line, A.Col) = TermWideTail then
    Dec(A.Col);
  if CellCh(B.Line, B.Col + 1) = TermWideTail then
    Inc(B.Col);
end;

{ A word's or a line's selection reaches to the ends of the words or
  lines at its ends. }
procedure TGittanTermView.ExtendSel(var A, B: TSelPoint);
const
  Breaks = [' ', #9, '(', ')', '[', ']', '{', '}', '<', '>', '"', '''', '`', ',',
    ';', '|', '&', '='];

  function CharAt(ALine: int64; ACol: integer): string;
  var
    Index: integer;
    R: PGittanTermRow;
  begin
    Result := ' ';
    Index := integer(ALine - FScreen.LinesPushed);
    if (Index < -FScreen.HistoryCount) or (Index >= FScreen.Rows) then
      Exit;
    R := FScreen[Index];
    if (ACol < 0) or (ACol >= Length(R^.Cells)) then
      Exit;
    Result := FScreen.CellText(R^.Cells[ACol]);
    if Result = '' then
      Result := 'x';
  end;

  function IsBreak(const S: string): boolean;
  begin
    Result := (Length(S) = 1) and (S[1] in Breaks);
  end;

  function RowCells(ALine: int64): integer;
  var
    Index: integer;
  begin
    Result := 0;
    Index := integer(ALine - FScreen.LinesPushed);
    if (Index >= -FScreen.HistoryCount) and (Index < FScreen.Rows) then
      Result := Length(FScreen[Index]^.Cells);
  end;

begin
  if FSelLines then
  begin
    A.Col := 0;
    { All of the row's cells: one in the history keeps those it had on
      a wider screen, which a copy takes too (Paint clips to the view). }
    B.Col := Max(FScreen.Cols, RowCells(B.Line)) - 1;
    Exit;
  end;
  if not IsBreak(CharAt(A.Line, A.Col)) then
    while (A.Col > 0) and not IsBreak(CharAt(A.Line, A.Col - 1)) do
      Dec(A.Col);
  if not IsBreak(CharAt(B.Line, B.Col)) then
    { To the row's last cell, as a line's: one of the history may be
      wider than the screen. }
    while (B.Col < Max(FScreen.Cols, RowCells(B.Line)) - 1) and
      not IsBreak(CharAt(B.Line, B.Col + 1)) do
      Inc(B.Col);
end;

{ Against the ends Paint resolved. }
function TGittanTermView.InSel(ARow, ACol: integer): boolean;
var
  Line: int64;
begin
  if not FPaintSel then
    Exit(False);
  Line := FScreen.LinesPushed + ARow;
  Result := ((Line > FPaintA.Line) or ((Line = FPaintA.Line) and (ACol >= FPaintA.Col))) and
    ((Line < FPaintB.Line) or ((Line = FPaintB.Line) and (ACol <= FPaintB.Col)));
end;

function TGittanTermView.SelectedText: string;
var
  A, B: TSelPoint;
  R1, R2: int64;
begin
  Result := '';
  if not SelOrdered(A, B) then
    Exit;
  R1 := A.Line - FScreen.LinesPushed;
  R2 := B.Line - FScreen.LinesPushed;
  if R1 < -FScreen.HistoryCount then
  begin
    R1 := -FScreen.HistoryCount;
    A.Col := 0;
  end;
  if R2 >= FScreen.Rows then
    R2 := FScreen.Rows - 1;
  if R1 > R2 then
    Exit;
  Result := FScreen.TextRange(integer(R1), A.Col, integer(R2), B.Col + 1);
end;

procedure TGittanTermView.CopySelection;
var
  S: string;
begin
  S := SelectedText;
  if S <> '' then
    Clipboard.AsText := S;
end;

procedure TGittanTermView.SelectAll;
begin
  { The alternate screen has no history: the main screen's is not what
    it shows. }
  if FScreen.AltScreen then
    FSelA.Line := FScreen.LinesPushed
  else
    FSelA.Line := FScreen.LinesPushed - FScreen.HistoryCount;
  FSelA.Col := 0;
  FSelB.Line := FScreen.LinesPushed + FScreen.Rows - 1;
  FSelB.Col := FScreen.Cols - 1;
  FSelWords := False;
  FSelLines := False;
  FHasSel := True;
  Invalidate;
end;

procedure TGittanTermView.Paste(const AText: string);
var
  S: string;
begin
  { Line ends as Return types them. }
  S := StringReplace(AText, #13#10, #13, [rfReplaceAll]);
  S := StringReplace(S, #10, #13, [rfReplaceAll]);
  if FScreen.BracketedPaste then
  begin
    { No escape at all: an end marker inside would end the paste early
      and run the rest as typed, and taking out only the marker can join
      the text around it into a new one. }
    S := StringReplace(S, #27, '', [rfReplaceAll]);
    S := #27'[200~' + S + #27'[201~';
  end;
  Send(S);
end;

procedure TGittanTermView.PasteClipboard;
begin
  if Clipboard.HasFormat(CF_TEXT) then
    Paste(Clipboard.AsText);
end;

{ ---- mouse ---- }

{ Not while the history is in view: the rows under the mouse are not
  the program's, so a click selects and the wheel scrolls back down,
  as with Shift held. }
function TGittanTermView.MouseTaken(AShift: TShiftState): boolean;
begin
  Result := FRunning and (FScreen.Mouse <> tmNone) and not (ssShift in AShift) and
    (FScroll = 0);
end;

{ Whether the report went out: the old encoding cannot tell a press
  past column or row 223. }
function TGittanTermView.SendMouse(AButton, ACol, ARow: integer; APress: boolean;
  AShift: TShiftState): boolean;
var
  B: integer;
begin
  Result := False;
  B := AButton;
  { X10's reports (mode 9) are presses alone, with no modifiers and no
    moves. }
  if FScreen.Mouse = tmX10 then
  begin
    if not APress or (B and 32 <> 0) then
      Exit;
    AShift := [];
  end;
  if ssShift in AShift then
    Inc(B, 4);
  if ssAlt in AShift then
    Inc(B, 8);
  if ssCtrl in AShift then
    Inc(B, 16);
  if FScreen.MouseSgr then
  begin
    if APress then
      Send(Format(#27'[<%d;%d;%dM', [B, ACol + 1, ARow + 1]))
    else
      Send(Format(#27'[<%d;%d;%dm', [B, ACol + 1, ARow + 1]));
    Result := True;
  end
  else
  begin
    { The old encoding has no release of a button, only 3. A release
      always goes out, at the last cell it can name, so a program that
      heard the press is not left with the button down. }
    if not APress then
    begin
      B := 3 + (B and not 3);
      ACol := Min(ACol, 222);
      ARow := Min(ARow, 222);
    end;
    if (ACol < 223) and (ARow < 223) then
    begin
      Send(#27'[M' + Chr(32 + B) + Chr(33 + ACol) + Chr(33 + ARow));
      Result := True;
    end;
  end;
end;

procedure TGittanTermView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  Col, Row, B: integer;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if CanFocus then
    SetFocus;
  CellAt(X, Y, Col, Row);
  { A link first, also from a program that takes the mouse. }
  if (Button = mbLeft) and (LinkModifier in Shift) then
  begin
    { Asked anew, as what the link names may have come to be since the
      mouse stopped on it (a file made since); the link read here is
      kept, and the release opens it only when the same link, as
      read then, is still there. }
    FHoverCol := -1;
    UpdateHover(Col, Row, Shift);
    if FHover then
    begin
      FLinkDown := True;
      FDownLink := FHoverLink;
      FDownA := FHoverA;
      FDownB := FHoverB;
      FDownPlace := WorkPlace;
      Exit;
    end;
  end;
  if MouseTaken(Shift) then
  begin
    case Button of
      mbLeft: B := 0;
      mbMiddle: B := 1;
      mbRight: B := 2;
      else
        Exit;
    end;
    { Held only when the program heard the press, or a release it
      never had a press for would follow. }
    if SendMouse(B, Col, Row, True, Shift) then
      Include(FMouseHeld, B);
    FMouseCol := Col;
    FMouseRow := Row;
    Exit;
  end;
  if Button <> mbLeft then
    Exit;
  FSelWords := ssDouble in Shift;
  FSelLines := ssTriple in Shift;
  FSelA := SelPoint(Col, Row);
  FSelB := FSelA;
  FHasSel := FSelWords or FSelLines;
  FSelecting := True;
  Invalidate;
end;

procedure TGittanTermView.MouseMove(Shift: TShiftState; X, Y: integer);
var
  Col, Row, B: integer;
  P: TSelPoint;
begin
  inherited MouseMove(Shift, X, Y);
  CellAt(X, Y, Col, Row);
  if FSelecting or (FMouseHeld <> []) then
    ClearHover
  else
    UpdateHover(Col, Row, Shift);
  if MouseTaken(Shift) then
  begin
    if (Col = FMouseCol) and (Row = FMouseRow) then
      Exit;
    FMouseCol := Col;
    FMouseRow := Row;
    if (FMouseHeld <> []) and (FScreen.Mouse in [tmDrag, tmMotion]) then
    begin
      { A drag reports one button: the lowest held, as xterm. }
      B := 0;
      while not (B in FMouseHeld) do
        Inc(B);
      SendMouse(B + 32, Col, Row, True, Shift);
    end
    else if (FMouseHeld = []) and (FScreen.Mouse = tmMotion) then
      SendMouse(35, Col, Row, True, Shift);
    Exit;
  end;
  if not FSelecting then
    Exit;
  { Dragged past the top or the bottom: the history scrolls along, on
    the main screen alone. }
  if not FScreen.AltScreen then
  begin
    if (Y < 0) and (FScroll < FScreen.HistoryCount) then
      ScrollLines(1)
    else if (Y > ClientHeight) and (FScroll > 0) then
      ScrollLines(-1);
  end;
  P := SelPoint(Col, Row);
  if (P.Line <> FSelB.Line) or (P.Col <> FSelB.Col) then
  begin
    FSelB := P;
    FHasSel := True;
    Invalidate;
  end;
end;

procedure TGittanTermView.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  Col, Row, B: integer;
begin
  inherited MouseUp(Button, Shift, X, Y);
  { The left button pressed on a link: another button's release goes
    its own way. }
  if FLinkDown and (Button = mbLeft) then
  begin
    { Released on the link it was pressed on: the one kept from the
      press, as the mouse moving over another link in between made that
      one the link under the mouse. }
    FLinkDown := False;
    { Released outside the view: nothing, though the cell is the
      nearest one at its edge. }
    if not CellAt(X, Y, Col, Row) then
    begin
      ClearHover;
      Exit;
    end;
    UpdateHover(Col, Row, Shift);
    { The same link as at the press: a line rewritten in place (a
      compiler's diagnostic) may have another kind or place at the same
      cells and target. }
    if FHover and (FHoverLink.Target = FDownLink.Target) and
      (FHoverLink.Kind = FDownLink.Kind) and (FHoverLink.Line = FDownLink.Line) and
      (FHoverLink.Col = FDownLink.Col) and
      (FHoverA.Line = FDownA.Line) and (FHoverA.Col = FDownA.Col) and
      (FHoverB.Line = FDownB.Line) and (FHoverB.Col = FDownB.Col) and
      ((FDownLink.Kind <> tlFile) or (WorkPlace = FDownPlace)) and Assigned(FOnLink) then
      FOnLink(Self, FDownLink);
    Exit;
  end;
  if FMouseHeld <> [] then
  begin
    { The release of the button that went up, while others may stay
      held. }
    case Button of
      mbLeft: B := 0;
      mbMiddle: B := 1;
      mbRight: B := 2;
      else
        B := -1;
    end;
    if (B >= 0) and (B in FMouseHeld) then
    begin
      CellAt(X, Y, Col, Row);
      if FRunning and (FScreen.Mouse <> tmNone) then
        SendMouse(B, Col, Row, False, Shift);
      Exclude(FMouseHeld, B);
      Exit;
    end;
  end;
  { Another button's release, one the program never heard go down,
    ends a selection as when none is held. }
  FSelecting := False;
end;

procedure TGittanTermView.ScrollLines(ADelta: integer);
var
  Was: integer;
begin
  Was := FScroll;
  { The alternate screen has no history: the main screen's is not
    behind it. }
  if FScreen.AltScreen then
    FScroll := 0
  else
    FScroll := EnsureRange(FScroll + ADelta, 0, FScreen.HistoryCount);
  if FScroll <> Was then
  begin
    ClearHover;
    Invalidate;
  end;
end;

procedure TGittanTermView.MouseLeave;
begin
  inherited MouseLeave;
  ClearHover;
end;

{ ---- links ---- }

{ Whether the text has a space or a tab. }
function HasBlank(const AText: string): boolean;
var
  i: integer;
begin
  for i := 1 to Length(AText) do
    if AText[i] in [' ', #9] then
      Exit(True);
  Result := False;
end;

{ The link at view row ARow, column ACol, and the cells it reaches
  over: the program's own hyperlink, else what gittan.termlinks finds in
  the line, the rows it wrapped over joined. }
function TGittanTermView.LinkAt(ACol, ARow: integer; out ALink: TGittanTermLink;
  out A, B: TSelPoint): boolean;
var
  Index, First, Last, Lowest, Row, C, Count, At, i, Used: integer;
  R, Other: PGittanTermRow;
  Line, S: string;
  Map: array of TSelPoint;
  Id: cardinal;

  { The cells of a row the view shows. }
  function Width(ARowP: PGittanTermRow): integer;
  begin
    Result := Min(FScreen.Cols, Length(ARowP^.Cells));
  end;

  { The last cell of AUpper that link AId can go on from into ALower,
    which AUpper wrapped into: its last, or the one before when a wide
    character of the link did not fit there, so the last was left blank
    and unlinked and the character starts ALower; -1 when neither. }
  function WrapEnd(AUpper, ALower: PGittanTermRow; AId: cardinal): integer;
  begin
    Result := Width(AUpper) - 1;
    if Result < 0 then
      Exit;
    if (AUpper^.Cells[Result].Link = 0) and (AUpper^.Cells[Result].Ch = 0) and
      (Result > 0) and (Width(ALower) > 1) and (ALower^.Cells[0].Link = AId) and
      (ALower^.Cells[1].Ch = TermWideTail) then
      Dec(Result);
    if AUpper^.Cells[Result].Link <> AId then
      Result := -1;
  end;

begin
  Result := False;
  ALink := Default(TGittanTermLink);
  A := SelPoint(ACol, ARow);
  B := A;
  Index := ARow - FScroll;
  { The rows above the screen are the main screen's history, which the
    alternate screen has none of. }
  if FScreen.AltScreen then
    Lowest := 0
  else
    Lowest := -FScreen.HistoryCount;
  if (Index < Lowest) or (Index >= FScreen.Rows) then
    Exit;
  R := FScreen[Index];
  Count := Width(R);
  if ACol >= Count then
    Exit;
  Id := R^.Cells[ACol].Link;
  if Id <> 0 then
  begin
    while (A.Col > 0) and (R^.Cells[A.Col - 1].Link = Id) do
      Dec(A.Col);
    while (B.Col < Count - 1) and (R^.Cells[B.Col + 1].Link = Id) do
      Inc(B.Col);
    { An OSC 8 link the line wrapped goes on in the row above or below,
      as far as a text link is read. }
    First := Index;
    while (A.Col = 0) and (First > Lowest) and (Index - First < LinkRows) do
    begin
      Other := FScreen[First - 1];
      if not Other^.Wrapped then
        Break;
      C := WrapEnd(Other, FScreen[First], Id);
      if C < 0 then
        Break;
      Dec(First);
      A.Line := A.Line - 1;
      A.Col := C;
      while (A.Col > 0) and (Other^.Cells[A.Col - 1].Link = Id) do
        Dec(A.Col);
    end;
    Last := Index;
    R := FScreen[Last];
    while R^.Wrapped and (Last < FScreen.Rows - 1) and (Last - Index < LinkRows) do
    begin
      Other := FScreen[Last + 1];
      C := Width(Other);
      if (C = 0) or (Other^.Cells[0].Link <> Id) or (B.Col <> WrapEnd(R, Other, Id)) then
        Break;
      Inc(Last);
      R := Other;
      B.Line := B.Line + 1;
      B.Col := 0;
      while (B.Col < C - 1) and (Other^.Cells[B.Col + 1].Link = Id) do
        Inc(B.Col);
    end;
    ALink.Kind := tlUrl;
    ALink.Target := FScreen.LinkText(Id);
  end
  else
  begin
    First := Index;
    while (First > Lowest) and (Index - First < LinkRows) and
      FScreen[First - 1]^.Wrapped do
      Dec(First);
    Last := Index;
    while (Last < FScreen.Rows - 1) and (Last - Index < LinkRows) and FScreen[Last]^.Wrapped do
      Inc(Last);
    Line := '';
    Map := nil;
    { Line and Map grow by doubling, Used of them filled: a cell at a
      time would copy the text so far for every cell of wide rows. }
    Used := 0;
    At := 0;
    { A row of the history keeps the width it was written at, wider
      than the screen after it narrowed: all of it is read, as a name
      cut at the screen's edge would be another file's. }
    for Row := First to Last do
    begin
      R := FScreen[Row];
      for C := 0 to High(R^.Cells) do
      begin
        if (Row = Index) and (C = ACol) then
          { A wide character's tail has no text: its head's place. }
          At := Used + Ord(R^.Cells[C].Ch <> TermWideTail);
        S := FScreen.CellText(R^.Cells[C]);
        if S = '' then
          Continue;
        { The last cell of a row that goes on, never written: left
          empty for a wide character that did not fit, and no blank in
          the address it is in the middle of, nor a place on the link
          after it. }
        if (R^.Cells[C].Ch = 0) and R^.Wrapped and (Row < Last) and (C = High(R^.Cells)) then
        begin
          if (Row = Index) and (C = ACol) then
            At := 0;
          Continue;
        end;
        if Used + Length(S) > Length(Line) then
        begin
          SetLength(Line, Max(2 * Length(Line), Used + Length(S) + 256));
          SetLength(Map, Length(Line));
        end;
        Move(S[1], Line[Used + 1], Length(S));
        for i := Used to Used + Length(S) - 1 do
        begin
          Map[i].Line := FScreen.LinesPushed + Row;
          Map[i].Col := C;
        end;
        Inc(Used, Length(S));
      end;
    end;
    SetLength(Line, Used);
    SetLength(Map, Used);
    if (At < 1) or not TermLinkAt(Line, At, ALink) then
      Exit;
    { The line goes on past the rows read, or came from a row the
      history lost (LostWrapped): a link with no blank between it and
      such an edge may be the end or the start of a longer one, another
      file or address than the text shows. }
    if (((First > Lowest) and FScreen[First - 1]^.Wrapped) or
      ((First = Lowest) and not FScreen.AltScreen and FScreen.LostWrapped)) and
      not HasBlank(Copy(Line, 1, ALink.Start - 1)) then
      Exit;
    if (Last < FScreen.Rows - 1) and FScreen[Last]^.Wrapped and
      not HasBlank(Copy(Line, ALink.Start + ALink.Len, MaxInt)) then
      Exit;
    A := Map[ALink.Start - 1];
    B := Map[ALink.Start + ALink.Len - 2];
  end;
  if ALink.Target = '' then
    Exit;
  Result := not Assigned(FOnLinkCheck) or FOnLinkCheck(Self, ALink);
  { An id that names no commit may be a file's name (a build's output
    named by a hash). }
  if not Result and (ALink.Fallback = tlFile) then
  begin
    ALink.Kind := tlFile;
    ALink.Fallback := tlNone;
    Result := FOnLinkCheck(Self, ALink);
  end;
end;

{ Underlines the link at the cell, found anew only for another cell or
  another screen, and shows the hand while the click would open it. }
procedure TGittanTermView.UpdateHover(ACol, ARow: integer; AShift: TShiftState);
var
  Link: TGittanTermLink;
  A, B: TSelPoint;
  Was: boolean;
begin
  if (ACol <> FHoverCol) or (ARow <> FHoverRow) or (FHoverVersion <> FScreen.Version) then
  begin
    Was := FHover;
    FHoverCol := ACol;
    FHoverRow := ARow;
    FHoverVersion := FScreen.Version;
    FHover := LinkAt(ACol, ARow, Link, A, B);
    if FHover then
    begin
      if (not Was) or (A.Line <> FHoverA.Line) or (A.Col <> FHoverA.Col) or
        (B.Line <> FHoverB.Line) or (B.Col <> FHoverB.Col) then
        Invalidate;
      FHoverLink := Link;
      FHoverA := A;
      FHoverB := B;
    end
    else if Was then
      Invalidate;
  end;
  if FHover and (LinkModifier in AShift) then
    Cursor := crHandPoint
  else
    Cursor := crDefault;
end;

{ AInvalidate false leaves the paint to come to take the underline
  away. }
procedure TGittanTermView.ClearHover(AInvalidate: boolean);
begin
  FHoverCol := -1;
  FHoverRow := -1;
  Cursor := crDefault;
  if FHover then
  begin
    FHover := False;
    if AInvalidate then
      Invalidate;
  end;
end;

function TGittanTermView.DoMouseWheel(Shift: TShiftState; WheelDelta: integer;
  MousePos: TPoint): boolean;
var
  Col, Row, i, Steps, Unit_: integer;
begin
  Result := True;
  { A step is a line (a notch of 120 is WheelLines of them), a report to
    the program a notch; what is left over waits for the next turn, and a
    turn the other way drops it. }
  if (FWheelRest <> 0) and ((FWheelRest > 0) <> (WheelDelta > 0)) then
    FWheelRest := 0;
  Inc(FWheelRest, WheelDelta);
  if MouseTaken(Shift) then
    Unit_ := 120
  else
    Unit_ := 120 div WheelLines;
  Steps := Abs(FWheelRest) div Unit_;
  FWheelRest := FWheelRest mod Unit_;
  if Steps = 0 then
    Exit;
  if MouseTaken(Shift) then
  begin
    CellAt(MousePos.X, MousePos.Y, Col, Row);
    for i := 1 to Steps do
      if WheelDelta > 0 then
        SendMouse(64, Col, Row, True, Shift)
      else
        SendMouse(65, Col, Row, True, Shift);
    Exit;
  end;
  if FScreen.AltScreen then
  begin
    { less, vim and the like scroll with the arrows. }
    for i := 1 to Steps do
      if WheelDelta > 0 then
        Send(IfThen(FScreen.AppCursorKeys, #27'OA', #27'[A'))
      else
        Send(IfThen(FScreen.AppCursorKeys, #27'OB', #27'[B'));
    Exit;
  end;
  if WheelDelta > 0 then
    ScrollLines(Steps)
  else
    ScrollLines(-Steps);
end;

procedure TGittanTermView.DoEnter;
begin
  inherited DoEnter;
  if FScreen.FocusEvents then
    SendReport(#27'[I');
  Invalidate;
end;

procedure TGittanTermView.DoExit;
begin
  inherited DoExit;
  if FScreen.FocusEvents then
    SendReport(#27'[O');
  Invalidate;
end;

end.
