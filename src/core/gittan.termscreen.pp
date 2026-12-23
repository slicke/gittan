unit gittan.termscreen;

{** A terminal's screen: what a program on a pty (gittan.pty) writes,
  read as xterm reads it, into a grid of cells with the cursor among
  them, for the terminal control to draw and the user to copy from.

  Write takes the bytes in pieces of any size (UTF-8 and escape
  sequences cut between two are read on in the next). Text goes in at
  the cursor in the current style and wraps at the right edge
  (DECAWM); a wide character (CJK, most emoji) takes two cells, the
  second marked TermWideTail, and a combining one (an accent of NFD
  text, as macOS file names have, a variation selector, a joiner) goes
  into the cell before it, which then holds a cluster. What the screen
  understands is the part of xterm that shells, line editors
  (PSReadLine, zle, readline), pagers, editors and ConPTY use: the
  cursor moves, erasing, inserting and deleting characters and lines,
  scroll regions, tab stops, origin mode, insert mode, the DEC line
  drawing set, saving the cursor, the alternate screen (47, 1047, 1049),
  SGR through gittan.terminal's ApplyTermSgr, and the modes the control
  reads: cursor keys, keypad, bracketed paste, the mouse reports, the
  cursor's shape and visibility, synchronized output. A question the
  program asks (the cursor's place, the device's attributes, the size)
  is answered in Response, which the control writes back to the pty.
  OSC 0 and 2 set Title, OSC 7 WorkDir, and OSC 8 makes what is written
  after it a hyperlink (LinkText of a cell's Link); other strings are
  read past.

  Lines scrolled off the top of the main screen go to the history, at
  most Scrollback of them; Row(i) reads one for i from -HistoryCount to
  Rows - 1. Resize keeps the cursor's line in view, moving lines into
  the history and back, and cuts or pads the lines; it does not wrap
  them anew. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, gittan.terminal;

const
  {** The cell to the right of a wide character. }
  TermWideTail = $FFFFFFFF;
  {** A cell whose Ch has this bit holds a cluster: CellText reads it. }
  TermClusterBit = $80000000;

type
  TGittanTermCell = record
    {** The code point, 0 for a cell never written (drawn as a space). }
    Ch: cardinal;
    Style: TGittanTermStyle;
    {** The hyperlink the cell is part of (OSC 8), which LinkText
      reads; 0 for none. }
    Link: cardinal;
  end;

  TGittanTermCells = array of TGittanTermCell;

  TGittanTermRow = record
    Cells: TGittanTermCells;
    {** The line goes on in the next row: the text wrapped at the right
      edge, and copying joins the two. }
    Wrapped: boolean;
  end;
  PGittanTermRow = ^TGittanTermRow;

  {** The mouse a program asked for: tmX10 the presses alone (mode 9),
    tmClick presses and releases (1000), tmDrag with moves while a button
    is held (1002), tmMotion with every move (1003). }
  TGittanTermMouse = (tmNone, tmX10, tmClick, tmDrag, tmMotion);

  { TGittanTermScreen }

  TGittanTermScreen = class
  private
    type
    TRows = array of TGittanTermRow;
    TParseState = (psGround, psEsc, psEscInter, psCsi, psOsc, psOscEsc,
      psDcs, psDcsEsc);
    TSaved = record
      X, Y: integer;
      Style: TGittanTermStyle;
      Origin, WrapNext: boolean;
      Charsets: array[0..1] of char;
      Shift: integer;
    end;
  private
    FCols, FRows: integer;
    FLines, FOther: TRows;
    FAlt: boolean;
    FAltSwitches: integer;
    FHistory: array of TGittanTermRow;
    FHistStart, FHistCount, FScrollback: integer;
    FLostWrapped: boolean;
    FPushed: int64;
    FUnmoved: int64;
    { The lines whose text moved to other rows under the same numbers
      since TakeMoved, FMovedFirst over FMovedLast when none did. }
    FMovedFirst, FMovedLast: int64;
    FClusters: TStringList;
    FClusterText: array of string;
    { The addresses of the hyperlinks, a cell's Link less one, and the
      one text written now is part of. }
    FLinks: TStringList;
    FLinkText: array of string;
    FLink: cardinal;
    FX, FY: integer;
    FWrapNext: boolean;
    { The cursor is on the cell written last though no wrap waits: the
      last column with autowrap off. }
    FOnLast: boolean;
    FStyle: TGittanTermStyle;
    FTop, FBottom: integer;
    FTabs: array of boolean;
    FCharsets: array[0..1] of char;
    FShift: integer;
    FSaved: array[boolean] of TSaved;
    { The main screen's cursor row while the alternate screen is shown,
      kept for every way there (47 and 1047 save no cursor), for Resize. }
    FMainY: integer;
    FLastChar: cardinal;
    FJoinNext: boolean;
    { Modes. }
    FAutoWrap, FOrigin, FInsert, FNewLine: boolean;
    FAppCursor, FAppKeypad, FBracketedPaste, FCursorVisible: boolean;
    FMouse: TGittanTermMouse;
    FMouseSgr, FSyncUpdate, FFocusEvents: boolean;
    FCursorShape: integer;
    { The parser. }
    FState: TParseState;
    FParams, FInter: string;
    FPrivate: char;
    FString: string;
    { The string was longer than MaxString: FString is its start only. }
    FStringCut: boolean;
    FUtf8Code: cardinal;
    FUtf8Need: integer;
    { The least code its lead byte's length may spell. }
    FUtf8Min: cardinal;
    FResponse: string;
    FTitle, FWorkDir: string;
    FWorkRemote, FWorkUnknown: boolean;
    { The characters REP may still write: RepPerByte more for each byte
      read, up to four screens' worth (RepCredit). }
    FRepLeft: integer;
    { The cells written by more than a character of the program's each:
      erased, filled or made as a row. WriteSome stops by it. }
    FWork: int64;
    FBells: integer;
    FVersion: QWord;
    function BlankCell: TGittanTermCell; inline;
    function NewRow(ACols: integer): TGittanTermRow;
    procedure ClearRow(var ARow: TGittanTermRow; AFrom, ATo: integer);
    procedure PushHistory(const ARow: TGittanTermRow);
    { Rows ATop to ABottom hold other text under the same numbers. }
    procedure Moved(ATop, ABottom: integer);
    procedure ScrollUp(ATop, ABottom, ACount: integer; AWrapped: boolean = False);
    procedure ScrollDown(ATop, ABottom, ACount: integer);
    procedure LineFeed(AWrapped: boolean = False);
    procedure WrapLine;
    procedure ScrollRegion(ACount: integer; ADown: boolean);
    procedure EndWrap(ARow: integer);
    procedure ReverseIndex;
    procedure CarriageReturn;
    procedure LeaveLast;
    procedure MoveTo(AX, AY: integer);
    procedure Print(ACode: cardinal);
    procedure Attach(ACode: cardinal);
    procedure FixWide(AY, AX: integer);
    procedure EraseDisplay(AMode: integer);
    procedure TopReplaced;
    { The most FRepLeft holds. }
    function RepCredit: integer;
    procedure EraseLine(AMode: integer);
    procedure InsertChars(ACount: integer; APrinted: boolean = False);
    procedure DeleteChars(ACount: integer);
    procedure InsertLines(ACount: integer);
    procedure DeleteLines(ACount: integer);
    procedure SaveCursor;
    procedure RestoreCursor;
    procedure SetAlt(AOn, AClear: boolean);
    procedure SetMode(const AParams: string; APrivate: boolean; AOn: boolean);
    procedure ResetTabs;
    procedure SoftReset;
    procedure Csi(AFinal: char);
    procedure Osc;
    procedure EscFinal(AFinal: char);
    procedure Control(C: char);
    function Param(AIndex, ADefault: integer): integer;
    function ClusterIndex(const AText: string): cardinal;
    function LinkIndex(const AUrl: string): cardinal;
    function GetRow(AIndex: integer): PGittanTermRow;
  public
    constructor Create(ACols, ARows: integer; AScrollback: integer = 5000);
    destructor Destroy; override;
    {** Reads what the program wrote next. }
    procedure Write(const AData: string);
    {** Reads AData until it has written AMaxCells cells by erasing,
      filling and scrolling (a short command may write a whole screen),
      and says how many bytes it read, one at least: the caller gives
      the rest again later. What a sequence cut there holds is kept, as
      between two calls of Write. }
    function WriteSome(const AData: string; AMaxCells: int64): integer;
    {** Makes the screen ACols by ARows (at least 2 by 1). }
    procedure Resize(ACols, ARows: integer);
    {** Back to the state a new screen has, the history kept (RIS).
      The folder OSC 7 named stays: the shell is still in it, and so
      does what REP may still write, which only the bytes read fill. }
    procedure Reset;
    {** Forgets the folder OSC 7 named (WorkDir, WorkRemote,
      WorkUnknown), for the next shell, which has not said where it is
      yet. }
    procedure ForgetWorkDir;
    {** Forgets the history. }
    procedure ClearHistory;
    {** A clean screen for the next shell: Reset, ForgetWorkDir and
      ClearHistory, and the hyperlinks and clusters forgotten too, which
      no cell names any more. }
    procedure Restart;
    {** What the terminal answers the program (to write to the pty)
      since the last call. }
    function TakeResponse: string;
    {** The row at AIndex, from -HistoryCount (the oldest in the
      history) to Rows - 1; valid until the next Write or Resize. A row
      of the history may be shorter or longer than Cols. }
    property Row[AIndex: integer]: PGittanTermRow read GetRow; default;
    {** The text of a cell, a space for an empty one, '' for a wide
      character's tail. }
    function CellText(const ACell: TGittanTermCell): string;
    {** The address of the hyperlink ALink (a cell's Link), '' for 0. }
    function LinkText(ALink: cardinal): string;
    {** The text of row AIndex from column AFrom to before ATo (to the
      end when ATo < 0), trailing blanks left out. }
    function RowText(AIndex: integer; AFrom: integer = 0; ATo: integer = -1): string;
    {** The text from (ARow1, ACol1) to before (ARow2, ACol2): rows that
      wrapped are joined, the others end with a line end. }
    function TextRange(ARow1, ACol1, ARow2, ACol2: integer): string;
    property Cols: integer read FCols;
    property Rows: integer read FRows;
    property HistoryCount: integer read FHistCount;
    property Scrollback: integer read FScrollback;
    {** The line the history lost last (or with no history kept, the
      last that went up) went on into the oldest row kept, Row[-
      HistoryCount]: text at that row's start may be the end of a
      longer word whose start is gone. }
    property LostWrapped: boolean read FLostWrapped;
    {** Every line that went up into the history, the ones it lost since
      included: row i is line LinesPushed + i for as long as it lasts,
      which a selection holds on to. }
    property LinesPushed: int64 read FPushed;
    {** The first line that lost its number since the last call, High
      when none did: a region from the top that ends over the last row
      scrolled, which pushes lines up while the rows under it stay. What
      holds on to a line from this one on (a selection) lets go. }
    function TakeUnmoved: int64;
    {** The lines, AFirst to ALast, whose text moved since the last call
      while their numbers stayed: a region that scrolled inside the
      screen (or any scroll of the alternate screen) and lines inserted
      or deleted move text between rows, and a line's number is its
      row's. False when none did. What holds on to such a line (a
      selection) lets go; lines that went up into the history whole
      keep their numbers and are not among them. }
    function TakeMoved(out AFirst, ALast: int64): boolean;
    property CursorX: integer read FX;
    property CursorY: integer read FY;
    property CursorVisible: boolean read FCursorVisible;
    {** DECSCUSR: 0 or 1 a blinking block, 2 a block, 3 and 4 an
      underline, 5 and 6 a bar. }
    property CursorShape: integer read FCursorShape;
    property AltScreen: boolean read FAlt;
    {** How many times the screen went to or from the alternate one:
      two in one write leave AltScreen as it was. }
    property AltSwitches: integer read FAltSwitches;
    property AppCursorKeys: boolean read FAppCursor;
    property AppKeypad: boolean read FAppKeypad;
    property BracketedPaste: boolean read FBracketedPaste;
    property Mouse: TGittanTermMouse read FMouse;
    property MouseSgr: boolean read FMouseSgr;
    property FocusEvents: boolean read FFocusEvents;
    {** The program is drawing (mode 2026): wait with showing it. }
    property SyncUpdate: boolean read FSyncUpdate;
    property Title: string read FTitle;
    {** The folder OSC 7 last named, a path. }
    property WorkDir: string read FWorkDir;
    {** OSC 7 last named a folder on another host: WorkDir is empty and
      the shell's folder is none of this machine's. }
    property WorkRemote: boolean read FWorkRemote;
    {** OSC 7 last named a folder too long to keep: WorkDir is empty and
      the shell's folder is not known. }
    property WorkUnknown: boolean read FWorkUnknown;
    {** How many times the program rang the bell. }
    property Bells: integer read FBells;
    {** Goes up with every change of what the screen shows. }
    property Version: QWord read FVersion;
  end;

{** The cells a code point takes: 0 for a combining one, 2 for a wide
  one, else 1. }
function TermCharWidth(ACode: cardinal): integer;

{** ACode in UTF-8. }
function TermUtf8(ACode: cardinal): string;

{** The path of a file:// address, its %XX decoded; '' for any other,
  and for one on another host than this machine (TermLocalHost). }
function DecodeFileUrl(const AUrl: string): string;

var
  {** This machine's host name, which a file:// address may name (as a
    shell's OSC 7 does); set when the unit starts. }
  TermLocalHost: string;

implementation

uses
  Math{$IFDEF UNIX}, BaseUnix{$ENDIF};

const
  MaxCols = 2000;
  { The characters REP may write for each byte read, past RepCredit's
    start: a long run of REPs costs at most this many a byte. }
  RepPerByte = 4;
  MaxRows = 1000;
  { The highest number a sequence gives, as in xterm. }
  MaxParam = 65535;
  { The longest OSC or DCS string kept, in bytes. }
  MaxString = 4096;
  { A sequence's parameters and intermediates: a stream of digits with no
    final byte (a binary cat) would grow them without end. Past it the
    bytes are dropped; the sequence still ends at its final byte. }
  MaxSeqParams = 256;
  { The hyperlinks kept apart: text of a link past them is plain. }
  MaxLinks = 20000;
  { The most clusters a screen keeps (ClusterIndex). }
  MaxClusters = 65536;
  { The longest cluster, in bytes: a family emoji with skin tones and a
    flag of a region fit; more marks on one character are dropped, so a
    base with thousands of accents cannot fill memory with its prefixes. }
  MaxCluster = 64;

  { The DEC Special Graphics set for $60 to $7E. }
  DecGraphics: array[$60..$7E] of word = ($25C6, $2592, $2409, $240C, $240D,
    $240A, $00B0, $00B1, $2424, $240B, $2518, $2510, $250C, $2514, $253C,
    $23BA, $23BB, $2500, $23BC, $23BD, $251C, $2524, $2534, $252C, $2502,
    $2264, $2265, $03C0, $2260, $00A3, $00B7);

  { First and last of each range, in order. }
  ZeroWidth: array[0..67] of cardinal = (
    $0300, $036F, $0483, $0489, $0591, $05BD, $05BF, $05BF, $05C1, $05C2,
    $05C4, $05C5, $05C7, $05C7, $0610, $061A, $064B, $065F, $0670, $0670,
    $06D6, $06DC, $06DF, $06E4, $06E7, $06E8, $06EA, $06ED, $0900, $0903,
    $093A, $093C, $093E, $094F,
    $0E31, $0E31, $0E34, $0E3A, $0E47, $0E4E, $1AB0, $1AFF, $1DC0, $1DFF,
    $200B, $200F, $2060, $2064, $20D0, $20FF, $302A, $302F, $3099, $309A,
    $FE00, $FE0F, $FE20, $FE2F, $FEFF, $FEFF, $1F3FB, $1F3FF, $E0001,
    $E0001, $E0020, $E007F, $E0100, $E01EF);

  { First and last of each range, in order. }
  Wide: array[0..97] of cardinal = (
    $1100, $115F, $231A, $231B, $2329, $232A, $23E9, $23EC, $23F0, $23F0,
    $23F3, $23F3, $25FD, $25FE, $2614, $2615, $2648, $2653, $267F, $267F,
    $2693, $2693, $26A1, $26A1, $26AA, $26AB, $26BD, $26BE, $26C4, $26C5,
    $26CE, $26CE, $26D4, $26D4, $26EA, $26EA, $26F2, $26F3, $26F5, $26F5,
    $26FA, $26FA, $26FD, $26FD, $2705, $2705, $270A, $270B, $2728, $2728,
    $274C, $274C, $274E, $274E, $2753, $2755, $2757, $2757, $2795, $2797,
    $27B0, $27B0, $27BF, $27BF, $2B1B, $2B1C, $2B50, $2B50, $2B55, $2B55,
    $2E80, $303E, $3041, $33FF, $3400, $4DBF, $4E00, $A4CF, $A960, $A97F,
    $AC00, $D7A3, $F900, $FAFF, $FE10, $FE19, $FE30, $FE6F, $FF00, $FF60,
    $FFE0, $FFE6, $1F000, $1FAFF, $20000, $2FFFD, $30000, $3FFFD);

function InRanges(ACode: cardinal; const ARanges: array of cardinal): boolean;
var
  Lo, Hi, Mid: integer;
begin
  { ARanges is pairs, first and last, in order. }
  Lo := 0;
  Hi := Length(ARanges) div 2 - 1;
  while Lo <= Hi do
  begin
    Mid := (Lo + Hi) div 2;
    if ACode < ARanges[2 * Mid] then
      Hi := Mid - 1
    else if ACode > ARanges[2 * Mid + 1] then
      Lo := Mid + 1
    else
      Exit(True);
  end;
  Result := False;
end;

function TermCharWidth(ACode: cardinal): integer;
begin
  if ACode < $300 then
    Exit(1);
  if InRanges(ACode, ZeroWidth) then
    Exit(0);
  { $1F000 to $1FAFF holds narrow symbols too, the enclosed letters and
    the like before $1F300, but a program that draws them wide is the
    rarer one. }
  if InRanges(ACode, Wide) then
    Exit(2);
  Result := 1;
end;

function TermUtf8(ACode: cardinal): string;
begin
  case ACode of
    0..$7F: Result := Chr(ACode);
    $80..$7FF: Result := Chr($C0 or (ACode shr 6)) + Chr($80 or (ACode and $3F));
    $800..$FFFF: Result := Chr($E0 or (ACode shr 12)) +
        Chr($80 or ((ACode shr 6) and $3F)) + Chr($80 or (ACode and $3F));
    else
      Result := Chr($F0 or ((ACode shr 18) and $07)) +
        Chr($80 or ((ACode shr 12) and $3F)) +
        Chr($80 or ((ACode shr 6) and $3F)) + Chr($80 or (ACode and $3F));
  end;
end;

{ TGittanTermScreen }

constructor TGittanTermScreen.Create(ACols, ARows: integer; AScrollback: integer);
begin
  inherited Create;
  FClusters := TStringList.Create;
  FClusters.Sorted := True;
  FClusters.CaseSensitive := True;
  { By bytes: the locale's order takes different clusters (skin tones,
    variation selectors) and different addresses for the same. }
  FClusters.UseLocale := False;
  FClusters.Duplicates := dupIgnore;
  FLinks := TStringList.Create;
  FLinks.Sorted := True;
  FLinks.CaseSensitive := True;
  FLinks.UseLocale := False;
  FLinks.Duplicates := dupIgnore;
  FScrollback := Max(0, AScrollback);
  SetLength(FHistory, FScrollback);
  FUnmoved := High(int64);
  FCols := EnsureRange(ACols, 2, MaxCols);
  FRows := EnsureRange(ARows, 1, MaxRows);
  Reset;
  FRepLeft := RepCredit;
  { A new screen has moved nothing, though Reset marks its rows. }
  FMovedFirst := High(int64);
  FMovedLast := Low(int64);
end;

destructor TGittanTermScreen.Destroy;
begin
  FClusters.Free;
  FLinks.Free;
  inherited Destroy;
end;

function TGittanTermScreen.BlankCell: TGittanTermCell;
begin
  { Erased cells take the background in use (xterm's bce). }
  Result.Ch := 0;
  Result.Style := DefaultTermStyle;
  Result.Style.Back := FStyle.Back;
  Result.Link := 0;
end;

function TGittanTermScreen.NewRow(ACols: integer): TGittanTermRow;
var
  i: integer;
  B: TGittanTermCell;
begin
  Result.Cells := nil;
  SetLength(Result.Cells, ACols);
  B := BlankCell;
  for i := 0 to ACols - 1 do
    Result.Cells[i] := B;
  Result.Wrapped := False;
  Inc(FWork, ACols);
end;

procedure TGittanTermScreen.ClearRow(var ARow: TGittanTermRow; AFrom, ATo: integer);
var
  i: integer;
  B: TGittanTermCell;
begin
  B := BlankCell;
  for i := Max(0, AFrom) to Min(ATo, High(ARow.Cells)) do
    ARow.Cells[i] := B;
  Inc(FWork, Max(0, Min(ATo, High(ARow.Cells)) - Max(0, AFrom) + 1));
end;

procedure TGittanTermScreen.Reset;
var
  i: integer;
begin
  FStyle := DefaultTermStyle;
  FLink := 0;
  SetLength(FLines, FRows);
  SetLength(FOther, FRows);
  for i := 0 to FRows - 1 do
  begin
    FLines[i] := NewRow(FCols);
    FOther[i] := NewRow(FCols);
  end;
  { A reset on the alternate screen leaves it, as a switch does. }
  if FAlt then
    Inc(FAltSwitches);
  FAlt := False;
  TopReplaced;
  { The rows are blank now under the same lines' numbers: a selection
    on them would name text that is gone. The history keeps its own. }
  Moved(0, FRows - 1);
  FX := 0;
  FY := 0;
  LeaveLast;
  FTop := 0;
  FBottom := FRows - 1;
  FCharsets[0] := 'B';
  FCharsets[1] := 'B';
  FShift := 0;
  FLastChar := 0;
  { FRepLeft stays: RIS in the bytes read must not fill it again, or
    RIS and REP in turn would write without end. A new screen and the
    next shell get it whole (Create, Restart). }
  FJoinNext := False;
  FAutoWrap := True;
  FOrigin := False;
  FInsert := False;
  FNewLine := False;
  FAppCursor := False;
  FAppKeypad := False;
  FBracketedPaste := False;
  FCursorVisible := True;
  FMouse := tmNone;
  FMouseSgr := False;
  FSyncUpdate := False;
  FFocusEvents := False;
  FCursorShape := 0;
  FState := psGround;
  FUtf8Need := 0;
  FTitle := '';
  ResetTabs;
  SaveCursor;
  FSaved[True] := FSaved[False];
  Inc(FVersion);
end;

procedure TGittanTermScreen.ForgetWorkDir;
begin
  FWorkDir := '';
  FWorkRemote := False;
  FWorkUnknown := False;
  Inc(FVersion);
end;

procedure TGittanTermScreen.SoftReset;
begin
  FStyle := DefaultTermStyle;
  FLink := 0;
  FTop := 0;
  FBottom := FRows - 1;
  FAutoWrap := True;
  FOrigin := False;
  FInsert := False;
  FAppCursor := False;
  FAppKeypad := False;
  FCursorVisible := True;
  FCharsets[0] := 'B';
  FCharsets[1] := 'B';
  FShift := 0;
  LeaveLast;
  SaveCursor;
end;

procedure TGittanTermScreen.ResetTabs;
var
  i: integer;
begin
  SetLength(FTabs, FCols);
  for i := 0 to FCols - 1 do
    FTabs[i] := (i > 0) and (i mod 8 = 0);
end;

procedure TGittanTermScreen.ClearHistory;
var
  i: integer;
begin
  { The oldest row kept is the screen's first now, which goes on from
    the newest row of the history when that one went on into it (and
    with no history from what it went on from before). }
  if FHistCount > 0 then
    FLostWrapped := GetRow(-1)^.Wrapped;
  for i := 0 to High(FHistory) do
    FHistory[i].Cells := nil;
  FHistStart := 0;
  FHistCount := 0;
  Inc(FVersion);
end;

procedure TGittanTermScreen.Restart;
begin
  Reset;
  FRepLeft := RepCredit;
  ForgetWorkDir;
  ClearHistory;
  FClusters.Clear;
  FClusterText := nil;
  FLinks.Clear;
  FLinkText := nil;
end;

function TGittanTermScreen.TakeUnmoved: int64;
begin
  Result := FUnmoved;
  FUnmoved := High(int64);
end;

function TGittanTermScreen.TakeMoved(out AFirst, ALast: int64): boolean;
begin
  AFirst := FMovedFirst;
  ALast := FMovedLast;
  Result := FMovedFirst <= FMovedLast;
  FMovedFirst := High(int64);
  FMovedLast := Low(int64);
end;

procedure TGittanTermScreen.Moved(ATop, ABottom: integer);
begin
  FMovedFirst := Min(FMovedFirst, FPushed + ATop);
  FMovedLast := Max(FMovedLast, FPushed + ABottom);
end;

function TGittanTermScreen.TakeResponse: string;
begin
  Result := FResponse;
  FResponse := '';
end;

function TGittanTermScreen.GetRow(AIndex: integer): PGittanTermRow;
begin
  if AIndex >= 0 then
    Result := @FLines[AIndex]
  else
    Result := @FHistory[(FHistStart + FHistCount + AIndex) mod FScrollback];
end;

procedure TGittanTermScreen.PushHistory(const ARow: TGittanTermRow);
begin
  Inc(FPushed);
  if FScrollback = 0 then
  begin
    FLostWrapped := ARow.Wrapped;
    Exit;
  end;
  if FHistCount < FScrollback then
  begin
    FHistory[(FHistStart + FHistCount) mod FScrollback] := ARow;
    Inc(FHistCount);
  end
  else
  begin
    FLostWrapped := FHistory[FHistStart].Wrapped;
    FHistory[FHistStart] := ARow;
    FHistStart := (FHistStart + 1) mod FScrollback;
  end;
end;

{ The row gets another row under it than the one its line went on
  into (lines scrolled, inserted or deleted): the line ends there, so a
  copy does not join it to what comes under it. The row over the main
  screen's first is the history's newest. }
procedure TGittanTermScreen.EndWrap(ARow: integer);
begin
  if ARow < 0 then
    TopReplaced
  else
    FLines[ARow].Wrapped := False;
end;

{ AWrapped: the scroll a character makes that wraps at the region's last
  row, whose line goes on in the new row. }
procedure TGittanTermScreen.ScrollUp(ATop, ABottom, ACount: integer;
  AWrapped: boolean);
var
  i: integer;
begin
  ACount := Min(ACount, ABottom - ATop + 1);
  if ACount <= 0 then
    Exit;
  { The region's last row gets a blank row under it, wherever it goes
    (up, or into the history when the whole region leaves), and the row
    over the region another one. From the main screen's top the lines go
    to the history in their order, the history's newest row still going
    on into the first of them. }
  if not AWrapped then
    EndWrap(ABottom);
  if ATop > 0 then
    EndWrap(ATop - 1);
  for i := 0 to ACount - 1 do
  begin
    { Lines leaving the top of the main screen are kept. }
    if (ATop = 0) and not FAlt then
      PushHistory(FLines[i]);
  end;
  { The rows under the region stay where they are while the count of
    lines pushed goes up: they are other lines from now on. }
  if (ATop = 0) and not FAlt and (ABottom < FRows - 1) then
    FUnmoved := Min(FUnmoved, FPushed - ACount + ABottom + 1);
  { Elsewhere nothing went to the history and the numbers stayed: the
    region's rows hold other text. }
  if (ATop > 0) or FAlt then
    Moved(ATop, ABottom);
  for i := ATop to ABottom - ACount do
    FLines[i] := FLines[i + ACount];
  { Fresh rows: the ones moved up still hold the old references. }
  for i := ABottom - ACount + 1 to ABottom do
    FLines[i] := NewRow(FCols);
  Inc(FVersion);
end;

procedure TGittanTermScreen.ScrollDown(ATop, ABottom, ACount: integer);
var
  i: integer;
begin
  ACount := Min(ACount, ABottom - ATop + 1);
  if ACount <= 0 then
    Exit;
  { A blank row at the region's top now (IL, RI, SD): the row over it,
    the history's last line at the screen's top, goes on into none. }
  EndWrap(ATop - 1);
  Moved(ATop, ABottom);
  for i := ABottom downto ATop + ACount do
    FLines[i] := FLines[i - ACount];
  for i := ATop to ATop + ACount - 1 do
    FLines[i] := NewRow(FCols);
  { The row its line went on into left at the bottom. }
  EndWrap(ABottom);
  Inc(FVersion);
end;

procedure TGittanTermScreen.LineFeed(AWrapped: boolean);
begin
  if FY = FBottom then
    ScrollUp(FTop, FBottom, 1, AWrapped)
  else if FY < FRows - 1 then
    Inc(FY);
  LeaveLast;
end;

{ The line goes on in the next row: a character wraps at the right
  edge. On the last row under the scroll region the cursor stays where
  it is and the text goes on over the same row, which goes on into no
  other: no mark there, or rows added under it (Resize) would be joined
  to it. }
procedure TGittanTermScreen.WrapLine;
begin
  FLines[FY].Wrapped := (FY = FBottom) or (FY < FRows - 1);
  CarriageReturn;
  LineFeed(True);
end;

{ SU and SD. The cursor stays, and with it in the region the row under
  it holds other text: what waited for the cell written last there (a
  wrap, a joiner, the mark for the last column) is over, as after an
  erase. A cursor outside the region is on the row it was on. }
procedure TGittanTermScreen.ScrollRegion(ACount: integer; ADown: boolean);
begin
  if ADown then
    ScrollDown(FTop, FBottom, ACount)
  else
    ScrollUp(FTop, FBottom, ACount);
  if (FY >= FTop) and (FY <= FBottom) then
    LeaveLast;
end;

procedure TGittanTermScreen.ReverseIndex;
begin
  if FY = FTop then
    ScrollDown(FTop, FBottom, 1)
  else if FY > 0 then
    Dec(FY);
  LeaveLast;
end;

{ The cursor moved, or what is under it went: no wrap waits, and the
  cell written last is the one before the cursor again. }
procedure TGittanTermScreen.LeaveLast;
begin
  FWrapNext := False;
  FOnLast := False;
  { A joiner waits for the character after it, not for one written
    elsewhere. }
  FJoinNext := False;
end;

procedure TGittanTermScreen.CarriageReturn;
begin
  FX := 0;
  LeaveLast;
end;

procedure TGittanTermScreen.MoveTo(AX, AY: integer);
begin
  FX := EnsureRange(AX, 0, FCols - 1);
  if FOrigin then
    FY := EnsureRange(AY, FTop, FBottom)
  else
    FY := EnsureRange(AY, 0, FRows - 1);
  LeaveLast;
end;

{ A wide character cut in two by what was written at (AY, AX): its
  other half becomes blank. }
procedure TGittanTermScreen.FixWide(AY, AX: integer);
begin
  with FLines[AY] do
  begin
    if (AX > 0) and (Cells[AX].Ch = TermWideTail) then
      Cells[AX - 1] := BlankCell;
    if (AX < FCols - 1) and (Cells[AX + 1].Ch = TermWideTail) then
      Cells[AX + 1] := BlankCell;
  end;
end;

function TGittanTermScreen.ClusterIndex(const AText: string): cardinal;
var
  i: integer;
begin
  i := FClusters.IndexOf(AText);
  if i < 0 then
  begin
    { Kept for as long as the terminal: no more than MaxClusters, far
      over what text has, so output made to fill it stops here. }
    if Length(FClusterText) >= MaxClusters then
      Exit(0);
    SetLength(FClusterText, Length(FClusterText) + 1);
    FClusterText[High(FClusterText)] := AText;
    FClusters.AddObject(AText, TObject(PtrInt(High(FClusterText))));
    Exit(TermClusterBit or cardinal(High(FClusterText)));
  end;
  Result := TermClusterBit or cardinal(PtrInt(FClusters.Objects[i]));
end;

function TGittanTermScreen.LinkIndex(const AUrl: string): cardinal;
var
  i: integer;
begin
  if AUrl = '' then
    Exit(0);
  i := FLinks.IndexOf(AUrl);
  if i >= 0 then
    Exit(cardinal(PtrInt(FLinks.Objects[i])));
  if Length(FLinkText) >= MaxLinks then
    Exit(0);
  SetLength(FLinkText, Length(FLinkText) + 1);
  FLinkText[High(FLinkText)] := AUrl;
  Result := cardinal(Length(FLinkText));
  FLinks.AddObject(AUrl, TObject(PtrInt(Result)));
end;

function TGittanTermScreen.LinkText(ALink: cardinal): string;
begin
  if (ALink = 0) or (ALink > cardinal(Length(FLinkText))) then
    Result := ''
  else
    Result := FLinkText[ALink - 1];
end;

function TGittanTermScreen.CellText(const ACell: TGittanTermCell): string;
begin
  if ACell.Ch = 0 then
    Result := ' '
  else if ACell.Ch = TermWideTail then
    Result := ''
  else if ACell.Ch and TermClusterBit <> 0 then
    Result := FClusterText[ACell.Ch and not TermClusterBit]
  else
    Result := TermUtf8(ACell.Ch);
end;

{ A combining character: into the cell written last, which the cursor
  is still on at the right edge, with a wrap waiting or with autowrap
  off (FOnLast), and has passed elsewhere. }
procedure TGittanTermScreen.Attach(ACode: cardinal);
var
  X: integer;
  Index: cardinal;
  S: string;
begin
  FJoinNext := False;
  if FWrapNext or FOnLast then
    X := FX
  else
    X := FX - 1;
  if X < 0 then
    Exit;
  with FLines[FY] do
  begin
    if (Cells[X].Ch = TermWideTail) and (X > 0) then
      Dec(X);
    if Cells[X].Ch = 0 then
      Exit;
    S := CellText(Cells[X]) + TermUtf8(ACode);
    if Length(S) > MaxCluster then
      Exit;
    Index := ClusterIndex(S);
    { No room for another: the cell stays as it was. }
    if Index = 0 then
      Exit;
    Cells[X].Ch := Index;
    { A joiner that found its character takes the next one too; one
      that found none joins nothing. }
    FJoinNext := ACode = $200D;
    { A variation selector 16 asks for the emoji, two cells wide. }
    if (ACode = $FE0F) and (X < FCols - 1) and (Cells[X + 1].Ch <> TermWideTail) and
      not FWrapNext and (X = FX - 1) then
    begin
      { The cell it takes may hold the head of a wide character: its
        tail goes too. }
      if (X + 2 < FCols) and (Cells[X + 2].Ch = TermWideTail) then
        Cells[X + 2] := BlankCell;
      Cells[X + 1].Ch := TermWideTail;
      Cells[X + 1].Style := Cells[X].Style;
      Cells[X + 1].Link := Cells[X].Link;
      Inc(FX);
      if FX >= FCols then
      begin
        FX := FCols - 1;
        FWrapNext := FAutoWrap;
      end;
    end;
  end;
  Inc(FVersion);
end;

procedure TGittanTermScreen.Print(ACode: cardinal);
var
  W, i: integer;
  Charset: char;
begin
  Charset := FCharsets[FShift];
  if (Charset = '0') and (ACode >= $60) and (ACode <= $7E) then
    ACode := DecGraphics[ACode];
  W := TermCharWidth(ACode);
  if (W = 0) or FJoinNext then
  begin
    Attach(ACode);
    { A joined emoji takes the cells of the first. }
    if W > 0 then
      FJoinNext := False;
    Exit;
  end;
  if FWrapNext then
    if FAutoWrap then
      WrapLine
    else
      { Autowrap turned off since: the character goes over the last
        column, as in xterm. }
      FWrapNext := False;
  if (W = 2) and (FX = FCols - 1) then
  begin
    if not FAutoWrap then
      Exit;
    { The last cell may be the tail of a wide character: its head goes
      too. }
    FixWide(FY, FX);
    FLines[FY].Cells[FX] := BlankCell;
    WrapLine;
  end;
  if FInsert then
    InsertChars(W, True);
  with FLines[FY] do
  begin
    FixWide(FY, FX);
    Cells[FX].Ch := ACode;
    Cells[FX].Style := FStyle;
    Cells[FX].Link := FLink;
    if W = 2 then
    begin
      if (FX + 2 < FCols) and (Cells[FX + 2].Ch = TermWideTail) then
        Cells[FX + 2] := BlankCell;
      Cells[FX + 1].Ch := TermWideTail;
      Cells[FX + 1].Style := FStyle;
      Cells[FX + 1].Link := FLink;
    end;
  end;
  FLastChar := ACode;
  i := FX + W;
  if i >= FCols then
  begin
    FX := FCols - 1;
    FWrapNext := FAutoWrap;
    FOnLast := not FAutoWrap;
  end
  else
  begin
    FX := i;
    FOnLast := False;
  end;
  Inc(FVersion);
end;

procedure TGittanTermScreen.EraseLine(AMode: integer);
begin
  { Before clearing: a cursor on a wide character's tail must still see
    it to blank the head. }
  if AMode in [0, 1] then
    FixWide(FY, FX);
  { The first row's first cell erased: what is written there next is
    not the end of the history's last line. }
  if (FY = 0) and ((AMode in [1, 2]) or ((AMode = 0) and (FX = 0))) then
    TopReplaced;
  case AMode of
    0: ClearRow(FLines[FY], FX, FCols - 1);
    1: ClearRow(FLines[FY], 0, FX);
    2: ClearRow(FLines[FY], 0, FCols - 1);
  end;
  if AMode in [0, 2] then
    FLines[FY].Wrapped := False;
  LeaveLast;
  Inc(FVersion);
end;

{ The main screen's first row holds other text now: the line above it
  (the history's newest row, or the one it lost) no longer goes on into
  it. clear sends ED 2 before ED 3, so the text that follows is no
  longer taken for the end of a longer word. }
procedure TGittanTermScreen.TopReplaced;
begin
  if FAlt then
    Exit;
  if FHistCount > 0 then
    GetRow(-1)^.Wrapped := False
  else
    FLostWrapped := False;
end;

procedure TGittanTermScreen.EraseDisplay(AMode: integer);
var
  i: integer;
begin
  { Each erase that takes the first row's first cell. }
  if (AMode in [1, 2]) or ((AMode = 0) and (FY = 0) and (FX = 0)) then
    TopReplaced;
  case AMode of
    0:
      begin
        EraseLine(0);
        for i := FY + 1 to FRows - 1 do
          FLines[i] := NewRow(FCols);
      end;
    1:
      begin
        EraseLine(1);
        for i := 0 to FY - 1 do
          FLines[i] := NewRow(FCols);
      end;
    2:
      begin
        for i := 0 to FRows - 1 do
          FLines[i] := NewRow(FCols);
        { Every row holds other text now, as after Reset. }
        Moved(0, FRows - 1);
      end;
    3: ClearHistory;
  end;
  LeaveLast;
  Inc(FVersion);
end;

{ ACount blank cells at the cursor, the rest of the row moved right:
  ICH, or with APrinted the room insert mode makes for the character
  Print writes there next. }
procedure TGittanTermScreen.InsertChars(ACount: integer; APrinted: boolean);
var
  i: integer;
  Cut: boolean;
begin
  ACount := Min(ACount, FCols - FX);
  { Blanks before the first row's text: it is no end of a word above.
    A character printed there is text like any other, which may be
    the one a line wrapped with, so the row above still goes on into
    it, as when it is written over the cell. }
  if (FY = 0) and (FX = 0) and (ACount > 0) and not APrinted then
    TopReplaced;
  with FLines[FY] do
  begin
    { Inserting inside a wide character splits it: both halves go.
      Inserting at its head moves it whole. }
    if (FX > 0) and (Cells[FX].Ch = TermWideTail) then
    begin
      Cells[FX - 1] := BlankCell;
      Cells[FX] := BlankCell;
    end;
    { A wide character whose tail goes past the edge goes with it. }
    Cut := Cells[FCols - ACount].Ch = TermWideTail;
    for i := FCols - 1 downto FX + ACount do
      Cells[i] := Cells[i - ACount];
    for i := FX to FX + ACount - 1 do
      Cells[i] := BlankCell;
    if Cut then
      Cells[FCols - 1] := BlankCell;
  end;
  LeaveLast;
  Inc(FVersion);
end;

procedure TGittanTermScreen.DeleteChars(ACount: integer);
var
  i: integer;
begin
  ACount := Min(ACount, FCols - FX);
  { The first row's first characters gone: what follows them is no end
    of a word above. }
  if (FY = 0) and (FX = 0) and (ACount > 0) then
    TopReplaced;
  with FLines[FY] do
  begin
    if Cells[FX].Ch = TermWideTail then
      FixWide(FY, FX);
    for i := FX to FCols - 1 - ACount do
      Cells[i] := Cells[i + ACount];
    for i := FCols - ACount to FCols - 1 do
      Cells[i] := BlankCell;
    if Cells[FX].Ch = TermWideTail then
      Cells[FX] := BlankCell;
  end;
  LeaveLast;
  Inc(FVersion);
end;

procedure TGittanTermScreen.InsertLines(ACount: integer);
begin
  if (FY < FTop) or (FY > FBottom) then
    Exit;
  ScrollDown(FY, FBottom, ACount);
  CarriageReturn;
end;

procedure TGittanTermScreen.DeleteLines(ACount: integer);
var
  i: integer;
begin
  if (FY < FTop) or (FY > FBottom) then
    Exit;
  { Not ScrollUp: deleted lines never go to the history. }
  ACount := Min(ACount, FBottom - FY + 1);
  if ACount > 0 then
    Moved(FY, FBottom);
  { Another row is under the one over the cursor's now (at the first
    row the history's last line), which that one did not go on into,
    and a blank one under the region's last. }
  if ACount > 0 then
  begin
    EndWrap(FY - 1);
    EndWrap(FBottom);
  end;
  for i := FY to FBottom - ACount do
    FLines[i] := FLines[i + ACount];
  for i := FBottom - ACount + 1 to FBottom do
    FLines[i] := NewRow(FCols);
  CarriageReturn;
  Inc(FVersion);
end;

procedure TGittanTermScreen.SaveCursor;
begin
  with FSaved[FAlt] do
  begin
    X := FX;
    Y := FY;
    Style := FStyle;
    Origin := FOrigin;
    WrapNext := FWrapNext;
    Charsets[0] := FCharsets[0];
    Charsets[1] := FCharsets[1];
    Shift := FShift;
  end;
end;

procedure TGittanTermScreen.RestoreCursor;
begin
  with FSaved[FAlt] do
  begin
    { The saved origin mode first: with it the row is kept inside the
      scroll region as it is now, as xterm does. }
    FOrigin := Origin;
    FX := Min(X, FCols - 1);
    if FOrigin then
      FY := EnsureRange(Y, FTop, FBottom)
    else
      FY := Min(Y, FRows - 1);
    FStyle := Style;
    { A wrap waiting at the right edge, which a wider screen since has
      moved away from the column. }
    FWrapNext := WrapNext and (FX = FCols - 1);
    FOnLast := False;
    { A joiner waits for the character after it where it was written,
      not for one written at the restored place. }
    FJoinNext := False;
    FCharsets[0] := Charsets[0];
    FCharsets[1] := Charsets[1];
    FShift := Shift;
  end;
  Inc(FVersion);
end;

procedure TGittanTermScreen.SetAlt(AOn, AClear: boolean);
var
  T: TRows;
  i: integer;
begin
  if AOn = FAlt then
    Exit;
  if AOn then
    FMainY := FY;
  T := FLines;
  FLines := FOther;
  FOther := T;
  FAlt := AOn;
  Inc(FAltSwitches);
  { The cursor is on another screen's cell: what waited for the one
    written last on the screen left (a wrap, a joiner, the mark for the
    last column) is over. 1049 back restores the saved cursor's wrap
    after this. }
  LeaveLast;
  if AOn and AClear then
    for i := 0 to FRows - 1 do
      FLines[i] := NewRow(FCols);
  Inc(FVersion);
end;

procedure TGittanTermScreen.SetMode(const AParams: string; APrivate: boolean; AOn: boolean);
var
  Parts: TStringArray;
  P: string;
  i, j: integer;
begin
  Parts := AParams.Split([';']);
  for i := 0 to High(Parts) do
  begin
    P := Parts[i];
    if not APrivate then
      case StrToIntDef(P, -1) of
        4: FInsert := AOn;
        20: FNewLine := AOn;
      end
    else
      case StrToIntDef(P, -1) of
        1: FAppCursor := AOn;
        6:
          begin
            FOrigin := AOn;
            MoveTo(0, IfThen(AOn, FTop, 0));
          end;
        7: FAutoWrap := AOn;
        9: if AOn then FMouse := tmX10 else FMouse := tmNone;
        25: FCursorVisible := AOn;
        47: SetAlt(AOn, False);
        66: FAppKeypad := AOn;
        1000: if AOn then FMouse := tmClick else FMouse := tmNone;
        1002: if AOn then FMouse := tmDrag else FMouse := tmNone;
        1003: if AOn then FMouse := tmMotion else FMouse := tmNone;
        1004: FFocusEvents := AOn;
        1006: FMouseSgr := AOn;
        1047:
          begin
            if not AOn and FAlt then
              for j := 0 to FRows - 1 do
                FLines[j] := NewRow(FCols);
            SetAlt(AOn, False);
          end;
        1048: if AOn then SaveCursor else RestoreCursor;
        1049:
          if AOn and FAlt then
            { Already there: xterm clears the alternate screen and keeps
              the main one's saved cursor. }
            EraseDisplay(2)
          else if AOn then
          begin
            SaveCursor;
            SetAlt(True, True);
            { The alternate screen starts from the main one's cursor, but
              cleared, with no wrap waiting at its last column (the main
              one's saved cursor keeps its own for the way back). }
            LeaveLast;
            FSaved[True] := FSaved[False];
            FSaved[True].WrapNext := False;
          end
          else
          begin
            SetAlt(False, False);
            RestoreCursor;
          end;
        2004: FBracketedPaste := AOn;
        2026: FSyncUpdate := AOn;
      end;
  end;
  Inc(FVersion);
end;

function TGittanTermScreen.Param(AIndex, ADefault: integer): integer;
var
  Parts: TStringArray;
  S: string;
begin
  Parts := FParams.Split([';']);
  if AIndex > High(Parts) then
    Exit(ADefault);
  S := Parts[AIndex];
  { A sub-parameter (4:3) counts as its first number. }
  if Pos(':', S) > 0 then
    S := Copy(S, 1, Pos(':', S) - 1);
  { No number of a sequence is over a few thousand (a row, a column, a
    mode): cut as xterm cuts it, so a count of 2147483647 added to the
    cursor's place cannot wrap around to a place before the row. }
  Result := EnsureRange(StrToIntDef(S, ADefault), 0, MaxParam);
end;

procedure TGittanTermScreen.Csi(AFinal: char);
var
  N, i, Top, Bottom, Was: integer;
begin
  { One number of 0 means 1 for the moves. }
  N := Max(1, Param(0, 1));
  if FPrivate = '?' then
  begin
    case AFinal of
      'h': SetMode(FParams, True, True);
      'l': SetMode(FParams, True, False);
      'J': EraseDisplay(Param(0, 0));
      'K': EraseLine(Param(0, 0));
      { Kitty's keyboard question: none of it here, so no answer; the
        DA that comes with it says enough. }
      'u': ;
    end;
    Exit;
  end;
  if FPrivate = '>' then
  begin
    case AFinal of
      'c': FResponse := FResponse + #27'[>0;10;1c';
    end;
    Exit;
  end;
  if FPrivate <> #0 then
    Exit;
  if FInter = ' ' then
  begin
    if AFinal = 'q' then
    begin
      FCursorShape := Param(0, 0);
      Inc(FVersion);
    end;
    Exit;
  end;
  if FInter = '!' then
  begin
    if AFinal = 'p' then
    begin
      SoftReset;
      Inc(FVersion);
    end;
    Exit;
  end;
  if FInter <> '' then
    Exit;
  case AFinal of
    '@': InsertChars(N);
    'A':
      if FY >= FTop then
        FY := Max(FY - N, FTop)
      else
        FY := Max(FY - N, 0);
    'B', 'e':
      if FY <= FBottom then
        FY := Min(FY + N, FBottom)
      else
        FY := Min(FY + N, FRows - 1);
    'C', 'a': FX := Min(FX + N, FCols - 1);
    'D': FX := Max(FX - N, 0);
    'E':
      begin
        if FY <= FBottom then
          FY := Min(FY + N, FBottom)
        else
          FY := Min(FY + N, FRows - 1);
        FX := 0;
      end;
    'F':
      begin
        if FY >= FTop then
          FY := Max(FY - N, FTop)
        else
          FY := Max(FY - N, 0);
        FX := 0;
      end;
    'G', '`': FX := EnsureRange(N - 1, 0, FCols - 1);
    'H', 'f':
      MoveTo(Max(1, Param(1, 1)) - 1, Max(1, Param(0, 1)) - 1 +
        IfThen(FOrigin, FTop, 0));
    { As xterm: stops once a step no longer moves the cursor, so a huge
      count costs nothing. }
    'I':
      for i := 1 to N do
      begin
        Was := FX;
        repeat
          Inc(FX);
        until (FX >= FCols - 1) or FTabs[FX];
        FX := Min(FX, FCols - 1);
        if FX = Was then
          Break;
        { A joiner waits for a character written where it was, not
          for one at the tab stop. }
        FJoinNext := False;
      end;
    'J': EraseDisplay(Param(0, 0));
    'K': EraseLine(Param(0, 0));
    'L': InsertLines(N);
    'M': DeleteLines(N);
    'P': DeleteChars(N);
    'S': ScrollRegion(N, False);
    'T': ScrollRegion(N, True);
    'X':
      begin
        { A wide character half in the range goes whole: its head left of
          it is seen before the clearing, its tail right of it after. }
        FixWide(FY, FX);
        { The first row's first cell erased, as EL does it. }
        if (FY = 0) and (FX = 0) then
          TopReplaced;
        ClearRow(FLines[FY], FX, FX + N - 1);
        FixWide(FY, Min(FX + N, FCols) - 1);
        { Through the last column the row's end went, as with EL 0: the
          line goes on into no other row. }
        if FX + N >= FCols then
          FLines[FY].Wrapped := False;
        { What is under the cursor went: no wrap waits, as in xterm. }
        LeaveLast;
        Inc(FVersion);
      end;
    'Z':
      for i := 1 to N do
      begin
        Was := FX;
        repeat
          Dec(FX);
        until (FX <= 0) or FTabs[FX];
        FX := Max(FX, 0);
        if FX = Was then
          Break;
      end;
    'b':
      if FLastChar <> 0 then
      begin
        { A screen's worth at most, and FRepLeft for all of them, which
          the bytes read fill again, so many REPs in a row cannot hold
          up the window, and the same bytes write the same however the
          reads cut them; with autowrap off the rest of the row is all
          that changes. }
        N := Min(N, Min(FCols * FRows, FRepLeft));
        if not FAutoWrap then
          N := Min(N, FCols - FX);
        Dec(FRepLeft, N);
        Inc(FWork, N);
        for i := 1 to N do
          Print(FLastChar);
      end;
    'c':
      if Param(0, 0) = 0 then
        FResponse := FResponse + #27'[?62;22c';
    'd': MoveTo(FX, N - 1 + IfThen(FOrigin, FTop, 0));
    'g':
      case Param(0, 0) of
        0: FTabs[FX] := False;
        3:
          for i := 0 to FCols - 1 do
            FTabs[i] := False;
      end;
    'h': SetMode(FParams, False, True);
    'l': SetMode(FParams, False, False);
    'm': ApplyTermSgr(FStyle, FParams);
    'n':
      case Param(0, 0) of
        5: FResponse := FResponse + #27'[0n';
        6: FResponse := FResponse + Format(#27'[%d;%dR',
            [FY + 1 - IfThen(FOrigin, FTop, 0), FX + 1]);
      end;
    'r':
      begin
        Top := Max(1, Param(0, 1)) - 1;
        Bottom := Param(1, FRows);
        if Bottom <= 0 then
          Bottom := FRows;
        Bottom := Min(Bottom, FRows) - 1;
        if Top < Bottom then
        begin
          FTop := Top;
          FBottom := Bottom;
          MoveTo(0, IfThen(FOrigin, FTop, 0));
        end;
      end;
    's': SaveCursor;
    't':
      case Param(0, 0) of
        18: FResponse := FResponse + Format(#27'[8;%d;%dt', [FRows, FCols]);
      end;
    'u': RestoreCursor;
  end;
  { A tab forward keeps a wrap that is due, as in xterm: the cursor stays
    in the last column and the next character still starts a new line. }
  if AFinal in ['A'..'G', '`', 'a', 'd', 'e', 'Z'] then
    LeaveLast;
  { The cursor may have moved with nothing else changed: it is drawn
    anew. }
  Inc(FVersion);
end;

{ The host of a file:// address is this machine: none, localhost, or
  its name, in any case and with or without a domain (macOS's zsh sends
  the name, now and then with .local). With .local taken off, two names
  that both have a domain are compared whole, so host.a.com is not
  host.b.com; else by the part before the first dot. }
function IsLocalHost(const AHost: string): boolean;

  function NoLocal(const S: string): string;
  begin
    Result := S;
    if (Length(Result) > 6) and
      SameText(Copy(Result, Length(Result) - 5, 6), '.local') then
      SetLength(Result, Length(Result) - 6);
  end;

  function Short(const S: string): string;
  var
    Dot: integer;
  begin
    Dot := Pos('.', S);
    if Dot > 0 then
      Result := Copy(S, 1, Dot - 1)
    else
      Result := S;
  end;

var
  Host, Local: string;
begin
  Result := (AHost = '') or SameText(AHost, 'localhost');
  if Result or (TermLocalHost = '') then
    Exit;
  Host := NoLocal(AHost);
  Local := NoLocal(TermLocalHost);
  if (Pos('.', Host) > 0) and (Pos('.', Local) > 0) then
    Result := SameText(Host, Local)
  else
    Result := (Short(Host) <> '') and SameText(Short(Host), Short(Local));
end;

function DecodeFileUrl(const AUrl: string): string;
var
  i, Slash: integer;
begin
  Result := '';
  { The scheme in either case (RFC 3986); the path as it is. }
  if not SameText(Copy(AUrl, 1, 7), 'file://') then
    Exit;
  { file://host/path: a path on another host is none here. }
  Slash := Pos('/', Copy(AUrl, 8, MaxInt));
  if Slash = 0 then
    Exit;
  if not IsLocalHost(Copy(AUrl, 8, Slash - 1)) then
    Exit;
  i := 7 + Slash;
  while i <= Length(AUrl) do
  begin
    if (AUrl[i] = '%') and (i + 2 <= Length(AUrl)) and
      (StrToIntDef('$' + Copy(AUrl, i + 1, 2), -1) >= 0) then
    begin
      Result := Result + Chr(StrToInt('$' + Copy(AUrl, i + 1, 2)));
      Inc(i, 3);
    end
    else
    begin
      Result := Result + AUrl[i];
      Inc(i);
    end;
  end;
  {$ifdef windows}
  { file:///C:/x is /C:/x. }
  if (Length(Result) >= 3) and (Result[1] = '/') and (Result[3] = ':') then
    Delete(Result, 1, 1);
  {$endif}
end;

procedure TGittanTermScreen.Osc;
var
  Semi, Code: integer;
  Text: string;
begin
  Semi := Pos(';', FString);
  if Semi = 0 then
    Exit;
  Code := StrToIntDef(Copy(FString, 1, Semi - 1), -1);
  Text := Copy(FString, Semi + 1, MaxInt);
  case Code of
    0, 2: FTitle := Text;
    7:
      begin
        { A folder on another host (ssh): the shell is in none of this
          machine's. }
        Semi := Pos('/', Copy(Text, 8, MaxInt));
        if SameText(Copy(Text, 1, 7), 'file://') and (Semi > 0) and
          not IsLocalHost(Copy(Text, 8, Semi - 1)) then
        begin
          FWorkDir := '';
          FWorkRemote := True;
          FWorkUnknown := False;
        end
        else if FStringCut then
        begin
          { The start of a longer path is another folder, and the
            folder named before is left: where the shell is is not
            known. }
          FWorkDir := '';
          FWorkRemote := False;
          FWorkUnknown := True;
        end
        else
        begin
          Text := DecodeFileUrl(Text);
          if Text <> '' then
          begin
            FWorkDir := Text;
            FWorkRemote := False;
            FWorkUnknown := False;
          end;
        end;
      end;
    8:
      begin
        { `8;params;address`: an empty address ends the link. The
          start of a longer address is another page: no link then. }
        Semi := Pos(';', Text);
        if FStringCut then
          FLink := 0
        else if Semi > 0 then
          FLink := LinkIndex(Copy(Text, Semi + 1, MaxInt));
      end;
  end;
  Inc(FVersion);
end;

procedure TGittanTermScreen.EscFinal(AFinal: char);
var
  i, j: integer;
begin
  if FInter <> '' then
  begin
    case FInter[1] of
      '(': FCharsets[0] := AFinal;
      ')': FCharsets[1] := AFinal;
      '#':
        if AFinal = '8' then
        begin
          { DECALN: the screen full of E, for lining it up, each row a
            line of its own. }
          for i := 0 to FRows - 1 do
          begin
            for j := 0 to FCols - 1 do
            begin
              FLines[i].Cells[j].Ch := Ord('E');
              FLines[i].Cells[j].Style := DefaultTermStyle;
              FLines[i].Cells[j].Link := 0;
            end;
            FLines[i].Wrapped := False;
          end;
          Inc(FWork, int64(FRows) * FCols);
          { Every row holds other text under its number now, the first
            too, so the history's last line does not go on into it. }
          TopReplaced;
          Moved(0, FRows - 1);
          FTop := 0;
          FBottom := FRows - 1;
          MoveTo(0, 0);
        end;
    end;
    Inc(FVersion);
    Exit;
  end;
  case AFinal of
    '7': SaveCursor;
    '8': RestoreCursor;
    'D': LineFeed;
    'E':
      begin
        CarriageReturn;
        LineFeed;
      end;
    'H': FTabs[FX] := True;
    'M': ReverseIndex;
    'c': Reset;
    '=': FAppKeypad := True;
    '>': FAppKeypad := False;
  end;
  Inc(FVersion);
end;

procedure TGittanTermScreen.Control(C: char);
begin
  case C of
    #7: Inc(FBells);
    { Back one column even with a wrap due, as xterm without reverse
      wrap. }
    #8:
      begin
        LeaveLast;
        if FX > 0 then
          Dec(FX);
      end;
    { To the next tab stop; at the last column a wrap that is due stays
      due, as in xterm. }
    #9:
      if FX < FCols - 1 then
      begin
        repeat
          Inc(FX);
        until (FX >= FCols - 1) or FTabs[FX];
        FX := Min(FX, FCols - 1);
        { A joiner waits for a character written where it was, not
          for one at the tab stop. }
        FJoinNext := False;
      end;
    #10, #11, #12:
      begin
        if FNewLine then
          CarriageReturn;
        LineFeed;
      end;
    #13: CarriageReturn;
    #14: FShift := 1;
    #15: FShift := 0;
  end;
  Inc(FVersion);
end;

function TGittanTermScreen.RepCredit: integer;
begin
  Result := 4 * FCols * FRows;
end;

procedure TGittanTermScreen.Write(const AData: string);
begin
  WriteSome(AData, High(int64));
end;

function TGittanTermScreen.WriteSome(const AData: string; AMaxCells: int64): integer;
var
  i, Cap: integer;
  B: byte;
  C: char;
  U: string;
  Stop: int64;
begin
  Cap := RepCredit;
  Result := Length(AData);
  if AMaxCells > High(int64) - FWork then
    Stop := High(int64)
  else
    Stop := FWork + AMaxCells;
  for i := 1 to Length(AData) do
  begin
    { Asked before a byte, so one is always read: the parser's state is
      the screen's, and the rest is read from it as from another call. }
    if (FWork >= Stop) and (i > 1) then
      Exit(i - 1);
    if FRepLeft < Cap then
      FRepLeft := Min(FRepLeft + RepPerByte, Cap);
    C := AData[i];
    B := Ord(C);
    { The rest of a UTF-8 character. }
    if FUtf8Need > 0 then
    begin
      if B and $C0 = $80 then
      begin
        FUtf8Code := (FUtf8Code shl 6) or (B and $3F);
        Dec(FUtf8Need);
        if FUtf8Need = 0 then
        begin
          { No character: half of a surrogate pair, one spelled longer
            than it need be, or one past the last. }
          if ((FUtf8Code >= $D800) and (FUtf8Code <= $DFFF)) or (FUtf8Code < FUtf8Min) or
            (FUtf8Code > $10FFFF) then
            FUtf8Code := $FFFD;
          if FState in [psOsc, psDcs] then
          begin
            U := TermUtf8(FUtf8Code);
            if Length(FString) + Length(U) <= MaxString then
              FString := FString + U
            else
              FStringCut := True;
          end
          else if FState = psGround then
            Print(FUtf8Code);
        end;
        Continue;
      end;
      FUtf8Need := 0;
      if FState = psGround then
        Print($FFFD);
    end;
    case FState of
      psGround:
        case B of
          $1B: FState := psEsc;
          $00..$1A, $1C..$1F: Control(C);
          $7F: ;
          $20..$7E: Print(B);
          $C2..$DF:
            begin
              FUtf8Code := B and $1F;
              FUtf8Need := 1;
              FUtf8Min := $80;
            end;
          $E0..$EF:
            begin
              FUtf8Code := B and $0F;
              FUtf8Need := 2;
              FUtf8Min := $800;
            end;
          $F0..$F4:
            begin
              FUtf8Code := B and $07;
              FUtf8Need := 3;
              FUtf8Min := $10000;
            end;
          else
            Print($FFFD);
        end;
      psEsc:
        begin
          FInter := '';
          case C of
            '[':
              begin
                FState := psCsi;
                FParams := '';
                FPrivate := #0;
              end;
            ']':
              begin
                FState := psOsc;
                FString := '';
                FStringCut := False;
              end;
            'P', 'X', '^', '_':
              begin
                FState := psDcs;
                FString := '';
                FStringCut := False;
              end;
            ' '..'/':
              begin
                FInter := C;
                FState := psEscInter;
              end;
            #24, #26: FState := psGround;
            #27: ;
            else
            begin
              FState := psGround;
              EscFinal(C);
            end;
          end;
        end;
      psEscInter:
        case C of
          ' '..'/':
            if Length(FInter) < MaxSeqParams then
              FInter := FInter + C;
          #27: FState := psEsc;
          else
          begin
            FState := psGround;
            EscFinal(C);
          end;
        end;
      psCsi:
        case C of
          '0'..'9', ';', ':':
            if Length(FParams) < MaxSeqParams then
              FParams := FParams + C;
          '<', '=', '>', '?':
            if (FParams = '') and (FPrivate = #0) and (FInter = '') then
              FPrivate := C;
          ' '..'/':
            if Length(FInter) < MaxSeqParams then
              FInter := FInter + C;
          '@'..'~':
            begin
              FState := psGround;
              Csi(C);
            end;
          #27: FState := psEsc;
          #24, #26: FState := psGround;
          { Controls inside a sequence act at once, as in xterm. }
          #0..#23, #25, #28..#31: Control(C);
        end;
      psOsc:
        case B of
          7:
            begin
              FState := psGround;
              Osc;
            end;
          $1B: FState := psOscEsc;
          { CAN and SUB end the string unread, as in xterm. }
          $18, $1A: FState := psGround;
          $C2..$DF:
            begin
              FUtf8Code := B and $1F;
              FUtf8Need := 1;
              FUtf8Min := $80;
            end;
          $E0..$EF:
            begin
              FUtf8Code := B and $0F;
              FUtf8Need := 2;
              FUtf8Min := $800;
            end;
          $F0..$F4:
            begin
              FUtf8Code := B and $07;
              FUtf8Need := 3;
              FUtf8Min := $10000;
            end;
          else
            if Length(FString) < MaxString then
              FString := FString + C
            else
              FStringCut := True;
        end;
      psOscEsc:
        begin
          FState := psGround;
          if C = '\' then
            Osc
          else if C = '[' then
          begin
            FState := psCsi;
            FParams := '';
            FPrivate := #0;
            FInter := '';
          end;
        end;
      psDcs:
        { Only OSC ends on BEL: a DCS, SOS, PM or APC runs to ST, CAN
          or SUB. }
        case B of
          $18, $1A: FState := psGround;
          $1B: FState := psDcsEsc;
        end;
      psDcsEsc:
        { Another ESC may start the ST that ends the string. }
        if C in ['\', #24, #26] then
          FState := psGround
        else if C <> #27 then
          FState := psDcs;
    end;
  end;
end;

procedure TGittanTermScreen.Resize(ACols, ARows: integer);
var
  i, j, D: integer;
  SameWidth: boolean;

  procedure FitRow(var ARow: TGittanTermRow);
  var
    k, Old: integer;
  begin
    Old := Length(ARow.Cells);
    if Old = ACols then
      Exit;
    { A wide character cut at the edge: its head is blank, and no
      link's, or the empty cell would still be one to click. }
    if (ACols < Old) and (ARow.Cells[ACols].Ch = TermWideTail) then
    begin
      ARow.Cells[ACols - 1].Ch := 0;
      ARow.Cells[ACols - 1].Link := 0;
    end;
    SetLength(ARow.Cells, ACols);
    for k := Old to ACols - 1 do
    begin
      ARow.Cells[k].Ch := 0;
      ARow.Cells[k].Style := DefaultTermStyle;
    end;
  end;

  procedure FitScreen(var ALines: TRows);
  var
    k: integer;
  begin
    for k := 0 to High(ALines) do
      FitRow(ALines[k]);
  end;

  { The alternate screen: cut or padded at the bottom, since its program
    draws it anew. }
  procedure FitAlt(var ALines: TRows);
  var
    k, Old: integer;
  begin
    Old := Length(ALines);
    SetLength(ALines, ARows);
    for k := Old to ARows - 1 do
      ALines[k] := NewRow(FCols);
    { The row the last one left went on into is cut off. }
    if ARows < Old then
      ALines[ARows - 1].Wrapped := False;
  end;

  { The main screen, with its cursor on line AY: shrunk, the lines over
    the cursor's go to the history so it stays in view (blank lines
    under it go first); grown, lines come back from the history. How far
    the lines moved down. Rows that stay next to each other, in the
    history too, keep their wraps; the last row left ends its line when
    the rows under it were cut off. }
  function FitMain(var ALines: TRows; AY: integer): integer;
  var
    k, Lost, Back: integer;
    Fresh: TRows;
  begin
    Result := 0;
    Fresh := nil;
    if ARows < FRows then
    begin
      Lost := Max(0, AY + 1 - ARows);
      for k := 0 to Lost - 1 do
        PushHistory(ALines[k]);
      SetLength(Fresh, ARows);
      for k := 0 to ARows - 1 do
        Fresh[k] := ALines[k + Lost];
      if Lost + ARows < FRows then
        Fresh[ARows - 1].Wrapped := False;
      ALines := Fresh;
      Result := -Lost;
    end
    else if ARows > FRows then
    begin
      Back := Min(FHistCount, ARows - FRows);
      SetLength(Fresh, ARows);
      for k := 0 to Back - 1 do
        Fresh[k] := Row[-Back + k]^;
      for k := 0 to FRows - 1 do
        Fresh[Back + k] := ALines[k];
      for k := Back + FRows to ARows - 1 do
        Fresh[k] := NewRow(FCols);
      for k := 0 to Back - 1 do
        Row[-Back + k]^.Cells := nil;
      Dec(FHistCount, Back);
      Dec(FPushed, Back);
      ALines := Fresh;
      Result := Back;
    end;
  end;

begin
  ACols := EnsureRange(ACols, 2, MaxCols);
  ARows := EnsureRange(ARows, 1, MaxRows);
  if (ACols = FCols) and (ARows = FRows) then
    Exit;
  { The rows first, at the old width. While the alternate screen is
    shown the main one is FOther, its cursor where it was left. }
  if ARows <> FRows then
    if FAlt then
    begin
      D := FitMain(FOther, FMainY);
      FMainY := EnsureRange(FMainY + D, 0, ARows - 1);
      Inc(FSaved[False].Y, D);
      FitAlt(FLines);
    end
    else
    begin
      D := FitMain(FLines, FY);
      Inc(FY, D);
      Inc(FSaved[False].Y, D);
      FitAlt(FOther);
    end;
  FitScreen(FLines);
  FitScreen(FOther);
  { A wrap waiting at the right edge goes on in the first new column. }
  if FWrapNext and (ACols > FCols) then
    Inc(FX);
  { Only the rows changed: the cursor stays on its cell, and a wrap
    waiting there still waits. }
  SameWidth := ACols = FCols;
  FCols := ACols;
  FRows := ARows;
  FTop := 0;
  FBottom := FRows - 1;
  FX := Min(FX, FCols - 1);
  { The cursor's row cut off (the alternate screen's bottom): a wrap
    waiting, or a mark for the last character, was for a cell no longer
    there. }
  if not SameWidth or (FY > FRows - 1) then
    LeaveLast;
  FY := EnsureRange(FY, 0, FRows - 1);
  for i := 0 to 1 do
    with FSaved[i = 1] do
    begin
      { A wrap waiting at a column or on a row cut off, or on a row gone
        into the history, is not one at the cell the cursor comes back
        to. }
      if (X > FCols - 1) or (Y < 0) or (Y > FRows - 1) then
        WrapNext := False;
      X := Min(X, FCols - 1);
      Y := EnsureRange(Y, 0, FRows - 1);
    end;
  j := Length(FTabs);
  SetLength(FTabs, FCols);
  for i := j to FCols - 1 do
    FTabs[i] := (i > 0) and (i mod 8 = 0);
  Inc(FVersion);
end;

function TGittanTermScreen.RowText(AIndex: integer; AFrom: integer; ATo: integer): string;
var
  R: PGittanTermRow;
  i, Last: integer;
begin
  Result := '';
  if (AIndex < -FHistCount) or (AIndex >= FRows) then
    Exit;
  R := Row[AIndex];
  if (ATo < 0) or (ATo > Length(R^.Cells)) then
    ATo := Length(R^.Cells);
  { Trailing blanks are no text. }
  Last := ATo - 1;
  while (Last >= AFrom) and (R^.Cells[Last].Ch = 0) do
    Dec(Last);
  for i := Max(0, AFrom) to Last do
    Result := Result + CellText(R^.Cells[i]);
end;

function TGittanTermScreen.TextRange(ARow1, ACol1, ARow2, ACol2: integer): string;
var
  i, From, Upto: integer;
begin
  Result := '';
  for i := ARow1 to ARow2 do
  begin
    if i = ARow1 then
      From := ACol1
    else
      From := 0;
    if i = ARow2 then
      Upto := ACol2
    else
      Upto := -1;
    Result := Result + RowText(i, From, Upto);
    if (i < ARow2) and not Row[i]^.Wrapped then
      Result := Result + LineEnding;
  end;
end;

function FindLocalHost: string;
{$IFDEF UNIX}
var
  U: UtsName;
{$ENDIF}
begin
  Result := '';
  {$IFDEF UNIX}
  if fpUname(U) = 0 then
    Result := StrPas(PChar(@U.Nodename[0]));
  {$ENDIF}
  {$IFDEF WINDOWS}
  Result := GetEnvironmentVariable('COMPUTERNAME');
  {$ENDIF}
end;

initialization
  TermLocalHost := FindLocalHost;
end.
