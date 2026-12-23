unit gittan.searchview;

{** The Search view of the panel under the editor: a field for a text
  to look for in every file of the repository, three switches beside it
  (match the case, whole words, regular expression), what was found in
  words, and under them the hits, each file's under a row with its name
  and how many it has, a hit as its row's number and text with the
  match marked.

  The view searches nothing itself. It raises OnSearch a moment after
  the text or a switch changed, and at once on Return; the frame runs
  the search (gittan.reposearch) for Options and answers with SetResults.
  A text of one character waits for Return, since it is on most rows.

  The field's sparkle (its box's ShowAction, which the frame sets while
  an agent is set up) and Cmd+Return (Ctrl+Return elsewhere) raise
  OnAsk instead: the frame asks the agent which files hold what the
  field says, shows that it does with SetAsking, and lists the files it
  named with SetAnswers, each a file's row with one under it that has
  the agent's reason in place of a hit, its line's number when it named
  one.

  A click on a hit raises OnOpen and keeps the focus, a double click or
  Return raises it asking the editor to take the focus. A click on a
  file's row folds its hits away. The arrows move through the rows (up
  from the first goes to the field, down from the field to the rows),
  Left and Right fold and unfold, Escape goes from the rows to the field
  and from the field raises OnLeave. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, ExtCtrls, Menus, Forms, LCLType, LMessages,
  gittan.reposearch, gittan.searchbox;

type
  TGittanSearchOpenEvent = procedure(Sender: TObject; const APath: string;
    ARow, ACol: integer; AFocus: boolean) of object;

  TGittanSearchSwitch = (swCase, swWord, swRegex);

  { TGittanSearchView }

  TGittanSearchView = class(TCustomControl)
  private
    type
      TFileRow = record
        Path: string;
        First, Count: integer;
        Folded: boolean;
      end;
      TRow = record
        { The file in FFiles and the hit in FHits, -1 on a file's own row. }
        FileIndex, Hit: integer;
      end;
    var
    FBox: TGittanSearchBox;
    FTimer: TTimer;
    FMenu: TPopupMenu;
    FHits: TGittanSearchHits;
    FFiles: array of TFileRow;
    FRows: array of TRow;
    { The largest line number among the hits. }
    FMaxRow: integer;
    FSel, FTop: integer;
    FOn: array[TGittanSearchSwitch] of boolean;
    FHot: integer;
    { The switch the keys go to, -1 while they go to the rows. }
    FKeySwitch: integer;
    FBusy, FMore, FHalted, FSearched: boolean;
    { Why the search failed; what git said of files it could not read
      beside the hits. }
    FError, FWarning: string;
    FRowH, FNumW: integer;
    FBack, FText, FDim, FSelBack, FMark, FErrorColor, FBar, FLine, FAccent: TColor;
    { What SetAnswers put in place of what was found, '' for a search's
      hits; what SetAsking says while the agent looks. }
    FAnswered, FAsking: string;
    FOnSearch, FOnLeave, FOnEdited, FOnAsk: TNotifyEvent;
    FOnOpen: TGittanSearchOpenEvent;
    procedure BoxAction(Sender: TObject);
    procedure BoxChange(Sender: TObject);
    procedure BoxKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    procedure Tick(Sender: TObject);
    procedure Ask;
    procedure ClearReason;
    procedure BuildRows;
    procedure Measure;
    procedure PlaceBox;
    function BarHeight: integer;
    function Narrow: boolean;
    function Stacked: boolean;
    function SecondRowTop: integer;
    function HeadHeight: integer;
    function SwitchRect(ASwitch: TGittanSearchSwitch): TRect;
    function SummaryRect: TRect;
    function SwitchAt(X, Y: integer): integer;
    procedure SetHot(AValue: integer);
    procedure SetKeySwitch(AValue: integer);
    function SwitchKeyDown(var Key: word; Shift: TShiftState): boolean;
    procedure Toggle(ASwitch: TGittanSearchSwitch);
    function ListHeight: integer;
    function MaxTop: integer;
    function RowAt(Y: integer): integer;
    procedure SetTop(AValue: integer);
    procedure Pick(AIndex: integer);
    procedure Fold(AFile: integer; AFolded: boolean);
    procedure Open(AFocus: boolean);
    function Summary: string;
    procedure MenuPopup(Sender: TObject);
    procedure MenuCopyClick(Sender: TObject);
    procedure MenuCopyPathClick(Sender: TObject);
    procedure WMGetDlgCode(var Message: TLMNoParams); message LM_GETDLGCODE;
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure FontChanged(Sender: TObject); override;
    procedure KeyDown(var Key: word; Shift: TShiftState); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: integer); override;
    procedure MouseLeave; override;
    procedure DblClick; override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: integer;
      MousePos: TPoint): boolean; override;
    procedure DoEnter; override;
    procedure DoExit; override;
  public
    constructor Create(AOwner: TComponent); override;
    {** The background, the text, the dim numbers and folders, the picked
      row's background, the match's background, an error's text, the
      scroll bar, the line under the field and a switch that is on. }
    procedure SetColors(ABack, AText, ADim, ASelection, AMark, AError, ABar, ALine,
      AAccent: TColor);
    {** Gives the field the focus with its text selected; with AText,
      puts that in the field and searches for it at once. }
    procedure Activate(const AText: string = '');
    {** What to search for: the field's text and the switches. }
    function Options: TGittanSearchOptions;
    {** The answer to OnSearch: the hits, whether there were more,
      whether the search stopped where more may have followed, why it
      failed, and what git said of files it could not read beside the
      hits. }
    procedure SetResults(const AHits: TGittanSearchHits; AMore, AHalted: boolean;
      const AError: string; const AWarning: string = '');
    {** Forgets the hits (another repository) and a search that waits
      for the pause after typing; the text stays for Return. }
    procedure Clear;
    {** The hits gone and ASummary in place of what was found, while the
      agent looks; '' ends that. }
    procedure SetAsking(const ASummary: string);
    {** The files an agent named, as hits whose Line is its reason and
      Row the line it named or 0, with ASummary in place of the count of
      what was found. }
    procedure SetAnswers(const AHits: TGittanSearchHits; const ASummary: string);
    {** Whether the field or the rows have the focus. }
    function HasFocus: boolean;
    {** Whether the field has it: its keys and its clipboard are its own. }
    function FieldFocused: boolean;
    {** The picked hit as "path:row: text", or the file's path, to the
      clipboard. }
    procedure CopySelection;
    {** The field, for its colors. }
    property Box: TGittanSearchBox read FBox;
    {** A search is wanted for Options; an empty text ends one. }
    property OnSearch: TNotifyEvent read FOnSearch write FOnSearch;
    {** The text changed: a search still running is for another text,
      and its answer is not to be given (SetResults). OnSearch follows
      once the text has been left alone a moment. }
    property OnEdited: TNotifyEvent read FOnEdited write FOnEdited;
    property OnOpen: TGittanSearchOpenEvent read FOnOpen write FOnOpen;
    {** Escape in the field. }
    property OnLeave: TNotifyEvent read FOnLeave write FOnLeave;
    {** The sparkle, or Cmd+Return in the field while it shows. }
    property OnAsk: TNotifyEvent read FOnAsk write FOnAsk;
    property Font;
  end;

resourcestring
  rsSearchHint = 'Search the repository';
  rsSearchAskHint = 'Search the repository, or ask %s';
  rsSearchCase = 'Match case';
  rsSearchWord = 'Whole words';
  rsSearchRegex = 'Regular expression';
  rsSearching = 'Searching...';
  rsSearchWarned = '%s; %s';
  rsSearchCopy = 'Copy';
  rsSearchCopyPath = 'Copy Path';

implementation

uses
  Math, Clipbrd, LazUTF8, gittan.theme;

const
  Pad = 8;
  ScrollBarWidth = 4;
  FieldWidth = 320;
  SwitchWidth = 28;
  SwitchHeight = 22;
  { The text is searched for this long after the last key. }
  TypingPause = 300;
  { A shorter text waits for Return. }
  MinTyped = 2;
  { The least width of the field beside the switches. }
  FieldMin = 120;
  { The least width for what was found beside the switches. }
  SummaryMin = 120;
  { FHot over what was found: git's reason is its hint. }
  SummaryHot = -2;
  SwitchText: array[TGittanSearchSwitch] of string = ('Aa', 'ab', '.*');

{ TGittanSearchView }

constructor TGittanSearchView.Create(AOwner: TComponent);

  procedure Item(const ACaption: string; AOnClick: TNotifyEvent);
  var
    M: TMenuItem;
  begin
    M := TMenuItem.Create(FMenu);
    M.Caption := ACaption;
    M.OnClick := AOnClick;
    FMenu.Items.Add(M);
  end;

begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  TabStop := True;
  ShowHint := True;
  FSel := -1;
  FHot := -1;
  FKeySwitch := -1;
  FRowH := 18;
  FBox := TGittanSearchBox.Create(Self);
  FBox.Parent := Self;
  FBox.Edit.TextHint := rsSearchHint;
  FBox.OnChange := @BoxChange;
  FBox.OnAction := @BoxAction;
  FBox.ShowHint := True;
  FBox.Edit.OnKeyDown := @BoxKeyDown;
  FTimer := TTimer.Create(Self);
  FTimer.Enabled := False;
  FTimer.Interval := TypingPause;
  FTimer.OnTimer := @Tick;
  FMenu := TPopupMenu.Create(Self);
  FMenu.OnPopup := @MenuPopup;
  Item(rsSearchCopy, @MenuCopyClick);
  Item(rsSearchCopyPath, @MenuCopyPathClick);
  PopupMenu := FMenu;
  SetColors(clWindow, clWindowText, clGrayText, clHighlight, clYellow, clRed, clBtnShadow,
    clBtnShadow, clHighlight);
  PlaceBox;
end;

procedure TGittanSearchView.SetColors(ABack, AText, ADim, ASelection, AMark, AError, ABar,
  ALine, AAccent: TColor);
begin
  FBack := ABack;
  FText := AText;
  FDim := ADim;
  FSelBack := ASelection;
  FMark := AMark;
  FErrorColor := AError;
  FBar := ABar;
  FLine := ALine;
  FAccent := AAccent;
  Color := ABack;
  Invalidate;
end;

procedure TGittanSearchView.WMGetDlgCode(var Message: TLMNoParams);
begin
  Message.Result := DLGC_WANTARROWS;
end;

function TGittanSearchView.HasFocus: boolean;
begin
  Result := Focused or FBox.Edit.Focused;
end;

function TGittanSearchView.FieldFocused: boolean;
begin
  Result := FBox.Edit.Focused;
end;

function TGittanSearchView.Options: TGittanSearchOptions;
begin
  Result.Text := FBox.Edit.Text;
  Result.MatchCase := FOn[swCase];
  Result.WholeWord := FOn[swWord];
  Result.Regex := FOn[swRegex];
end;

procedure TGittanSearchView.Activate(const AText: string);
begin
  if AText <> '' then
  begin
    FBox.Edit.Text := AText;
    Ask;
  end;
  if FBox.Edit.CanFocus then
    FBox.Edit.SetFocus;
  FBox.Edit.SelectAll;
end;

{ ---- asking for a search ---- }

procedure TGittanSearchView.BoxChange(Sender: TObject);
begin
  FTimer.Enabled := False;
  { A search still running is for the text before: its answer would be
    shown as this one's when no other search follows (a text cut to one
    character waits for Return). }
  if FBusy then
  begin
    FBusy := False;
    Invalidate;
  end;
  if Assigned(FOnEdited) then
    FOnEdited(Self);
  if FBox.Edit.Text = '' then
    Ask
  else if UTF8Length(FBox.Edit.Text) >= MinTyped then
    FTimer.Enabled := True
  else
    { Waiting for Return: the hits listed are another text's, and a
      pick among them would look like this one's. }
    Clear;
end;

procedure TGittanSearchView.BoxAction(Sender: TObject);
begin
  if Assigned(FOnAsk) then
    FOnAsk(Self);
end;

procedure TGittanSearchView.SetAsking(const ASummary: string);
begin
  { Ending the asking leaves the rest: a search that takes its place
    (Return in the field) is busy already. }
  if ASummary <> '' then
    Clear;
  FAsking := ASummary;
  Invalidate;
end;

procedure TGittanSearchView.SetAnswers(const AHits: TGittanSearchHits;
  const ASummary: string);
begin
  SetResults(AHits, False, False, '');
  FAnswered := ASummary;
  Invalidate;
end;

procedure TGittanSearchView.Tick(Sender: TObject);
begin
  Ask;
end;

{ The reason shown goes, and its hint with it, which a pointer resting
  on the summary would keep otherwise. }
procedure TGittanSearchView.ClearReason;
begin
  FError := '';
  FWarning := '';
  if FHot = SummaryHot then
    SetHot(-1);
end;

procedure TGittanSearchView.Ask;
begin
  FTimer.Enabled := False;
  ClearReason;
  if FBox.Edit.Text = '' then
  begin
    FBusy := False;
    Clear;
  end
  else
    FBusy := True;
  Invalidate;
  if Assigned(FOnSearch) then
    FOnSearch(Self);
end;

procedure TGittanSearchView.SetKeySwitch(AValue: integer);
begin
  if FKeySwitch = AValue then
    Exit;
  FKeySwitch := AValue;
  Invalidate;
end;

{ The keys while a switch has them (Tab from the field): the arrows go
  between the three, Space and Return turn one on or off, Tab goes on
  to the rows and Shift+Tab or Escape back to the field. False for a
  key that is not theirs. }
function TGittanSearchView.SwitchKeyDown(var Key: word; Shift: TShiftState): boolean;
begin
  Result := True;
  case Key of
    VK_LEFT: SetKeySwitch(Max(FKeySwitch - 1, Ord(Low(TGittanSearchSwitch))));
    VK_RIGHT: SetKeySwitch(Min(FKeySwitch + 1, Ord(High(TGittanSearchSwitch))));
    VK_SPACE, VK_RETURN: Toggle(TGittanSearchSwitch(FKeySwitch));
    VK_TAB:
      if ssShift in Shift then
      begin
        SetKeySwitch(-1);
        if FBox.Edit.CanFocus then
          FBox.Edit.SetFocus;
      end
      else
      begin
        { No rows to go to: the next control's, as Tab is elsewhere. }
        SetKeySwitch(-1);
        if Length(FRows) = 0 then
          Exit(False);
        if FSel < 0 then
          Pick(0);
      end;
    VK_DOWN:
      begin
        SetKeySwitch(-1);
        if (FSel < 0) and (Length(FRows) > 0) then
          Pick(0);
      end;
    VK_ESCAPE:
      begin
        SetKeySwitch(-1);
        if FBox.Edit.CanFocus then
          FBox.Edit.SetFocus;
      end;
    else
      Exit(False);
  end;
  Key := 0;
end;

procedure TGittanSearchView.Toggle(ASwitch: TGittanSearchSwitch);
begin
  FOn[ASwitch] := not FOn[ASwitch];
  Invalidate;
  if FBox.Edit.Text <> '' then
    Ask;
end;

procedure TGittanSearchView.SetResults(const AHits: TGittanSearchHits; AMore,
  AHalted: boolean; const AError, AWarning: string);
var
  i, n: integer;
begin
  FBusy := False;
  FSearched := True;
  FAnswered := '';
  FAsking := '';
  FHits := Copy(AHits, 0, Length(AHits));
  FMore := AMore;
  FHalted := AHalted;
  { The hint of an earlier reason goes with it. }
  ClearReason;
  FError := AError;
  FWarning := AWarning;
  FFiles := nil;
  SetLength(FFiles, SearchFileCount(FHits));
  n := -1;
  for i := 0 to High(FHits) do
  begin
    if (i = 0) or (FHits[i].Path <> FHits[i - 1].Path) then
    begin
      Inc(n);
      FFiles[n].Path := FHits[i].Path;
      FFiles[n].First := i;
      FFiles[n].Count := 0;
      FFiles[n].Folded := False;
    end;
    Inc(FFiles[n].Count);
  end;
  FSel := -1;
  FTop := 0;
  BuildRows;
end;

procedure TGittanSearchView.Clear;
begin
  { A search the pause would still ask for is for the hits before (the
    repository before); Return asks for it here. }
  FTimer.Enabled := False;
  FHits := nil;
  FFiles := nil;
  FRows := nil;
  FMore := False;
  FHalted := False;
  FSearched := False;
  FAnswered := '';
  FAsking := '';
  ClearReason;
  { Emptied while a search ran (another repository): no answer comes. }
  FBusy := False;
  FSel := -1;
  FTop := 0;
  Invalidate;
end;

procedure TGittanSearchView.BuildRows;
var
  i, j, n: integer;
begin
  SetLength(FRows, Length(FFiles) + Length(FHits));
  n := 0;
  for i := 0 to High(FFiles) do
  begin
    FRows[n].FileIndex := i;
    FRows[n].Hit := -1;
    Inc(n);
    if FFiles[i].Folded then
      Continue;
    for j := FFiles[i].First to FFiles[i].First + FFiles[i].Count - 1 do
    begin
      FRows[n].FileIndex := i;
      FRows[n].Hit := j;
      Inc(n);
    end;
  end;
  SetLength(FRows, n);
  FMaxRow := 0;
  for i := 0 to High(FHits) do
    FMaxRow := Max(FMaxRow, FHits[i].Row);
  if HandleAllocated then
  begin
    Canvas.Font := Font;
    FNumW := Canvas.TextWidth(IntToStr(Max(FMaxRow, 100)));
  end;
  if FSel > High(FRows) then
    FSel := High(FRows);
  FTop := EnsureRange(FTop, 0, MaxTop);
  Invalidate;
end;

function TGittanSearchView.Summary: string;
begin
  if FBusy then
    Result := rsSearching
  else if FAsking <> '' then
    Result := FAsking
  else if FError <> '' then
    Result := FError
  else if FAnswered <> '' then
    Result := FAnswered
  else if FSearched then
  begin
    Result := SearchSummary(Length(FHits), Length(FFiles), FMore, FHalted);
    { Its first line; the hint has all of it. }
    if FWarning <> '' then
      Result := Format(rsSearchWarned, [Result, Copy(FWarning, 1,
        Pos(#10, FWarning + #10) - 1)]);
  end
  else
    Result := '';
end;

{ ---- layout ---- }

procedure TGittanSearchView.Measure;
begin
  if not HandleAllocated then
    Exit;
  Canvas.Font := Font;
  FRowH := Canvas.TextHeight('Mg') + Px(4);
  { Room for the largest line number listed, three digits at least. }
  FNumW := Canvas.TextWidth(IntToStr(Max(FMaxRow, 100)));
end;

{ The field's and the switches' row. }
function TGittanSearchView.BarHeight: integer;
begin
  Result := FBox.Height + Px(12);
end;

{ Too little room beside the switches for what was found (or git's
  word on an expression it cannot read): that has a row under them. }
function TGittanSearchView.Narrow: boolean;
begin
  Result := Stacked or (SwitchRect(High(TGittanSearchSwitch)).Right + Px(Pad) + Px(4) +
    Px(SummaryMin) > ClientWidth - Px(Pad) - Px(ScrollBarWidth));
end;

{ Too little room beside the field for the switches: they start the row
  under it, what was found after them, and the field has the width. }
function TGittanSearchView.Stacked: boolean;
begin
  Result := ClientWidth - 3 * (Px(SwitchWidth) + Px(4)) - 3 * Px(Pad) < Px(FieldMin);
end;

{ The top of the row under the field (Narrow). }
function TGittanSearchView.SecondRowTop: integer;
begin
  if Stacked then
    Result := BarHeight - Px(2)
  else
    Result := BarHeight - Px(4);
end;

function TGittanSearchView.HeadHeight: integer;
begin
  Result := BarHeight;
  if Stacked then
    Result := SecondRowTop + Max(FRowH, Px(SwitchHeight)) + Px(6)
  else if Narrow then
    Inc(Result, FRowH);
end;

procedure TGittanSearchView.PlaceBox;
begin
  if Stacked then
    FBox.SetBounds(Px(Pad), Px(6), Max(Px(SwitchWidth), ClientWidth - 2 * Px(Pad)),
      FBox.Height)
  else
    FBox.SetBounds(Px(Pad), Px(6), Min(Px(FieldWidth), ClientWidth - 3 * (Px(SwitchWidth) +
      Px(4)) - 3 * Px(Pad)), FBox.Height);
end;

{ Where what was found is written: beside the switches, or on its own
  row under them (Narrow). }
function TGittanSearchView.SummaryRect: TRect;
var
  Right: integer;
begin
  Right := ClientWidth - Px(Pad) - Px(ScrollBarWidth);
  if Stacked then
    Result := Rect(SwitchRect(High(TGittanSearchSwitch)).Right + Px(Pad) + Px(4),
      SecondRowTop, Right, HeadHeight - 1)
  else if Narrow then
    Result := Rect(Px(Pad), SecondRowTop, Right, HeadHeight - 1)
  else
    Result := Rect(SwitchRect(High(TGittanSearchSwitch)).Right + Px(Pad) + Px(4), 0, Right,
      HeadHeight - 1);
end;

function TGittanSearchView.SwitchRect(ASwitch: TGittanSearchSwitch): TRect;
var
  X, Y: integer;
begin
  if Stacked then
  begin
    X := Px(Pad) + Ord(ASwitch) * (Px(SwitchWidth) + Px(4));
    Y := SecondRowTop + (HeadHeight - SecondRowTop - Px(SwitchHeight)) div 2;
  end
  else
  begin
    X := FBox.Left + FBox.Width + Px(Pad) + Ord(ASwitch) * (Px(SwitchWidth) + Px(4));
    Y := (BarHeight - Px(SwitchHeight)) div 2;
  end;
  Result := Rect(X, Y, X + Px(SwitchWidth), Y + Px(SwitchHeight));
end;

function TGittanSearchView.SwitchAt(X, Y: integer): integer;
var
  S: TGittanSearchSwitch;
begin
  for S := Low(S) to High(S) do
    if PtInRect(SwitchRect(S), Point(X, Y)) then
      Exit(Ord(S));
  Result := -1;
end;

procedure TGittanSearchView.SetHot(AValue: integer);
begin
  if FHot = AValue then
    Exit;
  FHot := AValue;
  Application.CancelHint;
  case FHot of
    Ord(swCase): Hint := rsSearchCase;
    Ord(swWord): Hint := rsSearchWord;
    Ord(swRegex): Hint := rsSearchRegex;
    SummaryHot:
      if FError <> '' then
        Hint := FError
      else
        Hint := FWarning;
    else
      Hint := '';
  end;
  Invalidate;
end;

function TGittanSearchView.ListHeight: integer;
begin
  Result := Max(0, ClientHeight - HeadHeight);
end;

function TGittanSearchView.MaxTop: integer;
begin
  Result := Max(0, Length(FRows) * FRowH + Px(4) - ListHeight);
end;

function TGittanSearchView.RowAt(Y: integer): integer;
begin
  if Y < HeadHeight then
    Exit(-1);
  Result := (Y - HeadHeight + FTop) div FRowH;
  if Result > High(FRows) then
    Result := -1;
end;

procedure TGittanSearchView.SetTop(AValue: integer);
begin
  AValue := EnsureRange(AValue, 0, MaxTop);
  if AValue = FTop then
    Exit;
  FTop := AValue;
  Invalidate;
end;

procedure TGittanSearchView.Resize;
begin
  inherited Resize;
  PlaceBox;
  FTop := EnsureRange(FTop, 0, MaxTop);
  Invalidate;
end;

procedure TGittanSearchView.FontChanged(Sender: TObject);
begin
  inherited FontChanged(Sender);
  Measure;
  FTop := EnsureRange(FTop, 0, MaxTop);
  Invalidate;
end;

{ ---- the rows ---- }

procedure TGittanSearchView.Pick(AIndex: integer);
var
  Y: integer;
begin
  AIndex := EnsureRange(AIndex, -1, High(FRows));
  FSel := AIndex;
  if FSel >= 0 then
  begin
    Y := FSel * FRowH;
    if Y + FRowH > FTop + ListHeight then
      FTop := Y + FRowH - ListHeight;
    if Y < FTop then
      FTop := Y;
    FTop := EnsureRange(FTop, 0, MaxTop);
  end;
  Invalidate;
end;

procedure TGittanSearchView.Fold(AFile: integer; AFolded: boolean);
var
  i: integer;
begin
  if (AFile < 0) or (AFile > High(FFiles)) or (FFiles[AFile].Folded = AFolded) then
    Exit;
  FFiles[AFile].Folded := AFolded;
  BuildRows;
  { The file's own row stays the picked one. }
  for i := 0 to High(FRows) do
    if (FRows[i].FileIndex = AFile) and (FRows[i].Hit < 0) then
    begin
      Pick(i);
      Break;
    end;
end;

procedure TGittanSearchView.Open(AFocus: boolean);
var
  H: TGittanSearchHit;
begin
  if (FSel < 0) or (FSel > High(FRows)) then
    Exit;
  if FRows[FSel].Hit < 0 then
  begin
    Fold(FRows[FSel].FileIndex, not FFiles[FRows[FSel].FileIndex].Folded);
    Exit;
  end;
  { A search waiting or running is for another text than the hits
    listed: one opened now would look like that text's. }
  if FTimer.Enabled or FBusy then
    Exit;
  H := FHits[FRows[FSel].Hit];
  if Assigned(FOnOpen) then
    FOnOpen(Self, H.Path, H.Row, H.Col, AFocus);
end;

procedure TGittanSearchView.CopySelection;
var
  H: TGittanSearchHit;
begin
  { As Open: the rows are of another text than the one waiting or
    being looked for. }
  if (FSel < 0) or (FSel > High(FRows)) or FTimer.Enabled or FBusy then
    Exit;
  if FRows[FSel].Hit < 0 then
    Clipboard.AsText := FFiles[FRows[FSel].FileIndex].Path
  else
  begin
    H := FHits[FRows[FSel].Hit];
    Clipboard.AsText := Format('%s:%d: %s', [H.Path, H.Row, H.Line]);
  end;
end;

procedure TGittanSearchView.MenuPopup(Sender: TObject);
var
  Can: boolean;
begin
  { Nothing to copy while a search waits or runs, as for Open. }
  Can := (FSel >= 0) and not FTimer.Enabled and not FBusy;
  FMenu.Items[0].Enabled := Can;
  FMenu.Items[1].Enabled := Can;
end;

procedure TGittanSearchView.MenuCopyClick(Sender: TObject);
begin
  CopySelection;
end;

procedure TGittanSearchView.MenuCopyPathClick(Sender: TObject);
begin
  if (FSel >= 0) and (FSel <= High(FRows)) and not FTimer.Enabled and not FBusy then
    Clipboard.AsText := FFiles[FRows[FSel].FileIndex].Path;
end;

{ ---- painting ---- }

procedure TGittanSearchView.Paint;
var
  S: TGittanSearchSwitch;
  R: TRect;
  i, X, Y, W, Right, Head, TextH, BarH, BarTop, A, Total: integer;
  H: TGittanSearchHit;
  F: TFileRow;
  Part, Folder: string;
begin
  Canvas.Font := Font;
  if FNumW = 0 then
    Measure;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := FBack;
  Canvas.FillRect(ClientRect);
  Head := HeadHeight;
  Right := ClientWidth - Px(Pad) - Px(ScrollBarWidth);
  TextH := Canvas.TextHeight('Mg');

  { The rows first, so the head covers one scrolled half under it. }
  for i := Max(0, FTop div FRowH) to High(FRows) do
  begin
    Y := Head + i * FRowH - FTop;
    if Y >= ClientHeight then
      Break;
    if i = FSel then
    begin
      Canvas.Brush.Style := bsSolid;
      Canvas.Brush.Color := FSelBack;
      Canvas.FillRect(Rect(0, Y, ClientWidth, Y + FRowH));
    end;
    Canvas.Brush.Style := bsClear;
    F := FFiles[FRows[i].FileIndex];
    if FRows[i].Hit < 0 then
    begin
      { The arrow, down while the hits show. }
      X := Px(Pad);
      A := Px(4);
      Canvas.Pen.Style := psClear;
      Canvas.Brush.Style := bsSolid;
      Canvas.Brush.Color := FDim;
      if F.Folded then
        Canvas.Polygon([Point(X + 1, Y + FRowH div 2 - A), Point(X + 1 + A, Y + FRowH div 2),
          Point(X + 1, Y + FRowH div 2 + A)])
      else
        Canvas.Polygon([Point(X, Y + FRowH div 2 - A div 2), Point(X + 2 * A, Y + FRowH div 2 - A div 2),
          Point(X + A, Y + FRowH div 2 + A div 2 + 1)]);
      Canvas.Pen.Style := psSolid;
      Canvas.Brush.Style := bsClear;
      Inc(X, 2 * A + Px(6));
      Part := ExtractFileName(StringReplace(F.Path, '/', PathDelim, [rfReplaceAll]));
      Folder := Copy(F.Path, 1, Length(F.Path) - Length(Part));
      Canvas.Font.Color := FText;
      Canvas.TextRect(Rect(X, Y, Right, Y + FRowH), X, Y + Px(2), Part);
      Inc(X, Canvas.TextWidth(Part) + Px(Pad));
      Canvas.Font.Color := FDim;
      if (Folder <> '') and (X < Right) then
      begin
        Folder := Copy(Folder, 1, Length(Folder) - 1);
        Canvas.TextRect(Rect(X, Y, Right, Y + FRowH), X, Y + Px(2), Folder);
        Inc(X, Canvas.TextWidth(Folder) + Px(Pad));
      end;
      { The agent names a file once: no count. }
      if (X < Right) and (FAnswered = '') then
        Canvas.TextRect(Rect(X, Y, Right, Y + FRowH), X, Y + Px(2), IntToStr(F.Count));
      Continue;
    end;
    H := FHits[FRows[i].Hit];
    X := Px(Pad) + Px(14);
    Canvas.Font.Color := FDim;
    { An answer without a line has no number. }
    if H.Row > 0 then
      Part := IntToStr(H.Row)
    else
      Part := '';
    Canvas.TextOut(X + FNumW - Canvas.TextWidth(Part), Y + Px(2), Part);
    Inc(X, FNumW + Px(Pad) + Px(4));
    Canvas.Font.Color := FText;
    if (H.Start > 0) and (H.Len > 0) then
    begin
      Part := Copy(H.Line, 1, H.Start - 1);
      Canvas.TextRect(Rect(X, Y, Right, Y + FRowH), X, Y + Px(2), Part);
      Inc(X, Canvas.TextWidth(Part));
      Part := Copy(H.Line, H.Start, H.Len);
      W := Canvas.TextWidth(Part);
      if X < Right then
      begin
        Canvas.Brush.Style := bsSolid;
        Canvas.Brush.Color := FMark;
        Canvas.FillRect(Rect(X, Y + 1, Min(X + W, Right), Y + FRowH - 1));
        Canvas.Brush.Style := bsClear;
        Canvas.TextRect(Rect(X, Y, Right, Y + FRowH), X, Y + Px(2), Part);
      end;
      Inc(X, W);
      if X < Right then
        Canvas.TextRect(Rect(X, Y, Right, Y + FRowH), X, Y + Px(2),
          Copy(H.Line, H.Start + H.Len, MaxInt));
    end
    else
      Canvas.TextRect(Rect(X, Y, Right, Y + FRowH), X, Y + Px(2), H.Line);
  end;

  Total := Length(FRows) * FRowH + Px(4);
  if (MaxTop > 0) and (ListHeight > 0) then
  begin
    BarH := Max(Px(12), Int64(ListHeight) * ListHeight div Total);
    BarTop := Head + Int64(ListHeight - BarH) * FTop div MaxTop;
    Canvas.Pen.Style := psClear;
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := FBar;
    Canvas.RoundRect(ClientWidth - Px(ScrollBarWidth) - 1, BarTop, ClientWidth - 1,
      BarTop + BarH, Px(ScrollBarWidth), Px(ScrollBarWidth));
    Canvas.Pen.Style := psSolid;
  end;

  { The head: the field is a control of its own; the switches and what
    was found are drawn. }
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := FBack;
  Canvas.FillRect(Rect(0, 0, ClientWidth, Head));
  Canvas.Pen.Color := FLine;
  Canvas.Pen.Width := 1;
  Canvas.Line(0, Head - 1, ClientWidth, Head - 1);
  for S := Low(S) to High(S) do
  begin
    R := SwitchRect(S);
    if FOn[S] then
    begin
      Canvas.Brush.Style := bsSolid;
      Canvas.Brush.Color := MixColor(FBack, FAccent, 0.3);
      Canvas.Pen.Color := FAccent;
      Canvas.RoundRect(R.Left, R.Top, R.Right, R.Bottom, Px(6), Px(6));
    end
    else if FHot = Ord(S) then
    begin
      Canvas.Brush.Style := bsSolid;
      Canvas.Brush.Color := FSelBack;
      Canvas.Pen.Color := FSelBack;
      Canvas.RoundRect(R.Left, R.Top, R.Right, R.Bottom, Px(6), Px(6));
    end;
    Canvas.Brush.Style := bsClear;
    if FOn[S] or (FHot = Ord(S)) then
      Canvas.Font.Color := FText
    else
      Canvas.Font.Color := FDim;
    W := Canvas.TextWidth(SwitchText[S]);
    X := (R.Left + R.Right - W) div 2;
    Y := (R.Top + R.Bottom - TextH) div 2;
    Canvas.TextOut(X, Y, SwitchText[S]);
    { A line under "ab": the whole word. }
    if S = swWord then
    begin
      Canvas.Pen.Color := Canvas.Font.Color;
      Canvas.Line(X - 1, Y + TextH, X + W + 1, Y + TextH);
    end;
    { The one the keys go to, in a frame. }
    if (FKeySwitch = Ord(S)) and Focused then
    begin
      Canvas.Brush.Style := bsClear;
      Canvas.Pen.Color := FText;
      Canvas.RoundRect(R.Left - Px(2), R.Top - Px(2), R.Right + Px(2), R.Bottom + Px(2),
        Px(8), Px(8));
    end;
  end;
  if ((FError <> '') or (FWarning <> '')) and not FBusy then
    Canvas.Font.Color := FErrorColor
  else
    Canvas.Font.Color := FDim;
  Canvas.Brush.Style := bsClear;
  R := SummaryRect;
  if Stacked then
    Canvas.TextRect(R, R.Left, (R.Top + R.Bottom - TextH) div 2, Summary)
  else if Narrow then
    Canvas.TextRect(R, R.Left, Head - 1 - FRowH + (FRowH - TextH) div 2, Summary)
  else if R.Left < R.Right then
    Canvas.TextRect(R, R.Left, (Head - TextH) div 2, Summary);
end;

{ ---- keys and mouse ---- }

procedure TGittanSearchView.BoxKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
begin
  case Key of
    VK_RETURN:
      if (ssModifier in Shift) and FBox.ShowAction then
        BoxAction(Self)
      else if FBox.Edit.Text <> '' then
        Ask;
    VK_DOWN:
      if Length(FRows) > 0 then
      begin
        if FSel < 0 then
          Pick(Min(1, High(FRows)));
        if CanFocus then
          SetFocus;
      end;
    VK_ESCAPE:
      if Assigned(FOnLeave) then
        FOnLeave(Self);
    VK_TAB:
      { On to the switches, which only the mouse reached before. }
      if (ssShift in Shift) or not CanFocus then
        Exit
      else
      begin
        SetKeySwitch(Ord(Low(TGittanSearchSwitch)));
        SetFocus;
      end;
    else
      Exit;
  end;
  Key := 0;
end;

procedure TGittanSearchView.KeyDown(var Key: word; Shift: TShiftState);
var
  Page: integer;
begin
  inherited KeyDown(Key, Shift);
  if FKeySwitch >= 0 then
  begin
    SwitchKeyDown(Key, Shift);
    Exit;
  end;
  Page := Max(1, ListHeight div FRowH - 1);
  case Key of
    VK_TAB:
      { Back from the rows to the last switch. }
      if ssShift in Shift then
        SetKeySwitch(Ord(High(TGittanSearchSwitch)))
      else
        Exit;
    VK_UP:
      if FSel <= 0 then
      begin
        if FBox.Edit.CanFocus then
          FBox.Edit.SetFocus;
      end
      else
        Pick(FSel - 1);
    VK_DOWN: Pick(Min(FSel + 1, High(FRows)));
    VK_HOME: Pick(Min(0, High(FRows)));
    VK_END: Pick(High(FRows));
    VK_PRIOR: Pick(Max(Min(0, High(FRows)), FSel - Page));
    VK_NEXT: Pick(Min(FSel + Page, High(FRows)));
    VK_LEFT:
      if FSel >= 0 then
        Fold(FRows[FSel].FileIndex, True);
    VK_RIGHT:
      if FSel >= 0 then
        Fold(FRows[FSel].FileIndex, False);
    VK_RETURN: Open(True);
    VK_ESCAPE:
      if FBox.Edit.CanFocus then
        FBox.Edit.SetFocus;
    else
      Exit;
  end;
  Key := 0;
end;

procedure TGittanSearchView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  Row, At: integer;
begin
  inherited MouseDown(Button, Shift, X, Y);
  At := SwitchAt(X, Y);
  FKeySwitch := -1;
  if At >= 0 then
  begin
    if Button = mbLeft then
      Toggle(TGittanSearchSwitch(At));
    Exit;
  end;
  if Y < HeadHeight then
    Exit;
  if CanFocus then
    SetFocus;
  Row := RowAt(Y);
  if Row < 0 then
    Exit;
  Pick(Row);
  { The second click of a double click opens with the focus (DblClick). }
  if (Button = mbLeft) and not (ssDouble in Shift) then
    Open(False);
end;

procedure TGittanSearchView.DblClick;
begin
  inherited DblClick;
  if (FSel >= 0) and (FSel <= High(FRows)) and (FRows[FSel].Hit >= 0) and
    (RowAt(ScreenToClient(Mouse.CursorPos).Y) = FSel) then
    Open(True);
end;

procedure TGittanSearchView.MouseMove(Shift: TShiftState; X, Y: integer);
var
  Hot: integer;
begin
  inherited MouseMove(Shift, X, Y);
  Hot := SwitchAt(X, Y);
  { git's reason may come after the whole expression, which the row
    cuts: the hint has all of it. }
  if (Hot < 0) and ((FError <> '') or (FWarning <> '')) and not FBusy and
    PtInRect(SummaryRect, Point(X, Y)) then
    Hot := SummaryHot;
  SetHot(Hot);
end;

procedure TGittanSearchView.MouseLeave;
begin
  inherited MouseLeave;
  SetHot(-1);
end;

function TGittanSearchView.DoMouseWheel(Shift: TShiftState; WheelDelta: integer;
  MousePos: TPoint): boolean;
begin
  Result := True;
  SetTop(FTop - WheelDelta * 3 * FRowH div 120);
end;

procedure TGittanSearchView.DoEnter;
begin
  inherited DoEnter;
  Invalidate;
end;

procedure TGittanSearchView.DoExit;
begin
  inherited DoExit;
  FKeySwitch := -1;
  Invalidate;
end;

end.
