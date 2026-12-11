unit gittan.cmdlogview;

{** The Git Log panel: the commands Gittan ran (gittan.cmdlog), a row
  each with the time it ended, how long it took and the command as a
  shell would take it, with a dot in the error color before one that
  did not end with 0 (which is also how git answers "no" to many a
  question). The newest is at the bottom and the list follows it while
  it is scrolled to the end.

  A click picks a row, and the picked row shows under it where the
  command ran, how it ended and the start of what it wrote. Copy copies
  the picked command as the log recorded it, every argument Gittan gave
  it with its secrets starred: to see what ran, not to run it again;
  the menu also copies what it wrote and empties the list. With Root
  set, only the commands run in that folder or under it are listed, so
  a tab shows its own repository's.

  A timer asks the log for what came since the last row twice a second
  while the control shows; the commands themselves end on any thread. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, ExtCtrls, Menus, LCLType, LMessages,
  gittan.cmdlog;

type

  { TGittanCmdLogView }

  TGittanCmdLogView = class(TCustomControl)
  private
    FEntries: TGittanCmdEntries;
    FCount: integer;
    FLast, FSelSeq: QWord;
    { The log's number of its last emptying this view has seen. }
    FCleared: QWord;
    FSel: integer;
    { The lines under the picked row, the first FDetailDim of them dim. }
    FDetail: TStringList;
    FDetailDim: integer;
    FRoot: string;
    FTimer: TTimer;
    FMenu: TPopupMenu;
    FTop: integer;
    { Scrolled to the end: new rows and a new height keep it there. }
    FFollow: boolean;
    FRowH, FTimeW, FTookW: integer;
    FBack, FText, FDim, FSelBack, FError, FBar: TColor;
    procedure Tick(Sender: TObject);
    procedure Take(const ANew: TGittanCmdEntries);
    procedure Forget;
    function Shown(const AEntry: TGittanCmdEntry): boolean;
    procedure SetRoot(const AValue: string);
    procedure Measure;
    function DetailHeight: integer;
    function TotalHeight: integer;
    function MaxTop: integer;
    procedure Reclamp;
    function RowTop(AIndex: integer): integer;
    function RowAt(Y: integer): integer;
    procedure SetTop(AValue: integer);
    procedure Pick(AIndex: integer);
    procedure BuildDetail;
    procedure MenuPopup(Sender: TObject);
    procedure MenuCopyClick(Sender: TObject);
    procedure MenuCopyOutputClick(Sender: TObject);
    procedure MenuClearClick(Sender: TObject);
    procedure WMGetDlgCode(var Message: TLMNoParams); message LM_GETDLGCODE;
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure FontChanged(Sender: TObject); override;
    procedure KeyDown(var Key: word; Shift: TShiftState); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: integer;
      MousePos: TPoint): boolean; override;
    procedure DoEnter; override;
    procedure DoExit; override;
    procedure VisibleChanged; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    {** The background, the text, the dim time and detail, the picked
      row's background, a failed command's dot and the scroll bar. }
    procedure SetColors(ABack, AText, ADim, ASelection, AError, ABar: TColor);
    {** Reads what the log got since the last row. }
    procedure Refresh;
    {** The picked command, as Gittan ran it, to the clipboard. }
    procedure CopySelection;
    {** What the picked command wrote, as far as it was kept. }
    procedure CopyOutput;
    {** Empties the list (and the log, for every tab). }
    procedure Clear;
    {** The folder whose commands are listed, '' for all. }
    property Root: string read FRoot write SetRoot;
    property Font;
  end;

resourcestring
  rsCmdLogCopy = 'Copy Command';
  rsCmdLogCopyOutput = 'Copy Output';
  rsCmdLogClear = 'Clear';
  rsCmdLogEmpty = 'No commands yet';
  rsCmdLogIn = 'in %s';
  rsCmdLogExit = 'exit code %d';
  rsCmdLogStopped = 'stopped';
  rsCmdLogNotStarted = 'could not be started';
  rsCmdLogMore = '... %d bytes in all';
  rsCmdLogWrote = 'wrote %d bytes';

implementation

uses
  Math, Clipbrd, gittan.terminal, gittan.theme;

const
  MaxRows = 1000;
  { The lines of each stream shown under the picked row. }
  DetailLines = 12;
  Pad = 8;
  ScrollBarWidth = 4;

{ TGittanCmdLogView }

constructor TGittanCmdLogView.Create(AOwner: TComponent);

  function Item(const ACaption: string; AOnClick: TNotifyEvent): TMenuItem;
  begin
    Result := TMenuItem.Create(FMenu);
    Result.Caption := ACaption;
    Result.OnClick := AOnClick;
    FMenu.Items.Add(Result);
  end;

begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  TabStop := True;
  FSel := -1;
  FFollow := True;
  FRowH := 18;
  FDetail := TStringList.Create;
  FTimer := TTimer.Create(Self);
  FTimer.Enabled := False;
  FTimer.Interval := 500;
  FTimer.OnTimer := @Tick;
  FMenu := TPopupMenu.Create(Self);
  FMenu.OnPopup := @MenuPopup;
  Item(rsCmdLogCopy, @MenuCopyClick);
  Item(rsCmdLogCopyOutput, @MenuCopyOutputClick);
  Item('-', nil);
  Item(rsCmdLogClear, @MenuClearClick);
  PopupMenu := FMenu;
  SetColors(clWindow, clWindowText, clGrayText, clHighlight, clRed, clBtnShadow);
end;

destructor TGittanCmdLogView.Destroy;
begin
  FTimer.Enabled := False;
  FDetail.Free;
  inherited Destroy;
end;

procedure TGittanCmdLogView.SetColors(ABack, AText, ADim, ASelection, AError, ABar: TColor);
begin
  FBack := ABack;
  FText := AText;
  FDim := ADim;
  FSelBack := ASelection;
  FError := AError;
  FBar := ABar;
  Color := ABack;
  Invalidate;
end;

procedure TGittanCmdLogView.WMGetDlgCode(var Message: TLMNoParams);
begin
  Message.Result := DLGC_WANTARROWS;
end;

procedure TGittanCmdLogView.VisibleChanged;
begin
  inherited VisibleChanged;
  FTimer.Enabled := Visible;
  if Visible then
    Refresh;
end;

procedure TGittanCmdLogView.Tick(Sender: TObject);
begin
  if IsVisible then
    Refresh;
end;

function TGittanCmdLogView.Shown(const AEntry: TGittanCmdEntry): boolean;
var
  Dir: string;
begin
  if (FRoot = '') or (AEntry.Dir = '') then
    Exit(True);
  { As the file system compares names: an extension may name the
    repository with another case or with backslashes on Windows. }
  Dir := IncludeTrailingPathDelimiter(ExpandFileName(AEntry.Dir));
  Result := SameFileName(Copy(Dir, 1, Length(FRoot)), FRoot);
end;

procedure TGittanCmdLogView.SetRoot(const AValue: string);
var
  Value: string;
begin
  Value := AValue;
  if Value <> '' then
    Value := IncludeTrailingPathDelimiter(ExpandFileName(Value));
  if Value = FRoot then
    Exit;
  FRoot := Value;
  { From the log's start again, under the new folder; the rows of the
    old one let go of first, what they wrote with them. }
  Forget;
  FLast := 0;
  FSel := -1;
  FSelSeq := 0;
  FTop := 0;
  FFollow := True;
  FDetail.Clear;
  if IsVisible then
    Refresh
  else
    Invalidate;
end;

procedure TGittanCmdLogView.Refresh;
var
  Fresh: TGittanCmdEntries;
  Cleared: QWord;
begin
  if CmdLog = nil then
    Exit;
  if CmdLog.Last < FLast then
    FLast := 0;
  Fresh := CmdLog.Since(FLast, Cleared);
  { Emptied since, from this view or another tab's: the rows kept here
    go too. Read with the new ones under one lock, so a command added
    right after the emptying is among them. }
  if Cleared <> FCleared then
  begin
    FCleared := Cleared;
    Forget;
  end;
  Take(Fresh);
end;

procedure TGittanCmdLogView.Take(const ANew: TGittanCmdEntries);
var
  i, Drop: integer;
begin
  if Length(ANew) = 0 then
    Exit;
  FLast := ANew[High(ANew)].Seq;
  for i := 0 to High(ANew) do
  begin
    if not Shown(ANew[i]) then
      Continue;
    if FCount = Length(FEntries) then
      SetLength(FEntries, Max(64, FCount * 2));
    FEntries[FCount] := ANew[i];
    Inc(FCount);
  end;
  { The oldest go once there are too many; the view stays on its rows. }
  Drop := FCount - MaxRows;
  if Drop > 0 then
  begin
    for i := Drop to FCount - 1 do
      FEntries[i - Drop] := FEntries[i];
    for i := FCount - Drop to FCount - 1 do
      FEntries[i] := Default(TGittanCmdEntry);
    Dec(FCount, Drop);
    if FSel >= 0 then
    begin
      { The open row goes with its detail: what of that was over the
        view's top goes from FTop as the rows do. }
      if (FSel < Drop) and not FFollow then
        Dec(FTop, EnsureRange(FTop - (FSel + 1) * FRowH, 0, DetailHeight));
      Dec(FSel, Drop);
      if FSel < 0 then
      begin
        FSel := -1;
        FSelSeq := 0;
        FDetail.Clear;
      end;
    end;
    if not FFollow then
      FTop := Max(0, FTop - Drop * FRowH);
  end;
  Reclamp;
  Invalidate;
end;

procedure TGittanCmdLogView.Clear;
begin
  { The log's own number of where it was emptied, not Last read
    afterwards: a command another thread added in between would be
    passed over. }
  if CmdLog <> nil then
  begin
    FCleared := CmdLog.Clear;
    FLast := Max(FLast, FCleared);
  end;
  Forget;
end;

procedure TGittanCmdLogView.Forget;
var
  i: integer;
begin
  for i := 0 to FCount - 1 do
    FEntries[i] := Default(TGittanCmdEntry);
  FCount := 0;
  FSel := -1;
  FSelSeq := 0;
  FTop := 0;
  FFollow := True;
  FDetail.Clear;
  Invalidate;
end;

{ ---- layout ---- }

procedure TGittanCmdLogView.Measure;
begin
  if not HandleAllocated then
    Exit;
  Canvas.Font := Font;
  FRowH := Canvas.TextHeight('Mg') + Px(4);
  FTimeW := Canvas.TextWidth('00:00:00');
  FTookW := Canvas.TextWidth('00 min 00 s');
end;

function TGittanCmdLogView.DetailHeight: integer;
begin
  if (FSel < 0) or (FDetail.Count = 0) then
    Result := 0
  else
    Result := FDetail.Count * FRowH + Px(6);
end;

function TGittanCmdLogView.TotalHeight: integer;
begin
  Result := FCount * FRowH + DetailHeight + Px(4);
end;

function TGittanCmdLogView.MaxTop: integer;
begin
  Result := Max(0, TotalHeight - ClientHeight);
end;

{ FTop for the rows' height as it is now: at the end while following,
  else kept within the rows. }
procedure TGittanCmdLogView.Reclamp;
begin
  if FFollow then
    FTop := MaxTop
  else
    FTop := EnsureRange(FTop, 0, MaxTop);
end;

{ Where row AIndex starts, before scrolling. }
function TGittanCmdLogView.RowTop(AIndex: integer): integer;
begin
  Result := Px(2) + AIndex * FRowH;
  if (FSel >= 0) and (AIndex > FSel) then
    Inc(Result, DetailHeight);
end;

function TGittanCmdLogView.RowAt(Y: integer): integer;
var
  At: integer;
begin
  At := Y + FTop - Px(2);
  if At < 0 then
    Exit(-1);
  if (FSel >= 0) and (At >= (FSel + 1) * FRowH) then
  begin
    if At < (FSel + 1) * FRowH + DetailHeight then
      Exit(-1);
    Dec(At, DetailHeight);
  end;
  Result := At div FRowH;
  if Result >= FCount then
    Result := -1;
end;

procedure TGittanCmdLogView.SetTop(AValue: integer);
begin
  AValue := EnsureRange(AValue, 0, MaxTop);
  FFollow := AValue >= MaxTop;
  if AValue = FTop then
    Exit;
  FTop := AValue;
  Invalidate;
end;

procedure TGittanCmdLogView.Resize;
begin
  inherited Resize;
  Reclamp;
  Invalidate;
end;

{ The rows have another height: the top row is one of them still, as
  after a resize (a smaller font left the rows above the view). }
procedure TGittanCmdLogView.FontChanged(Sender: TObject);
begin
  inherited FontChanged(Sender);
  Measure;
  Reclamp;
  Invalidate;
end;

{ ---- the picked row ---- }

procedure TGittanCmdLogView.BuildDetail;

  procedure AddText(const AText: string; ASize: SizeInt);
  var
    Lines: TStringList;
    S: string;
    i, j: integer;
  begin
    if AText = '' then
      Exit;
    Lines := TStringList.Create;
    try
      S := TerminalPlainText(AText);
      { What is no text (a blob's bytes) as dots. }
      for j := 1 to Length(S) do
        if (S[j] < ' ') and not (S[j] in [#9, #10, #13]) then
          S[j] := '.';
      Lines.Text := S;
      while (Lines.Count > 0) and (Trim(Lines[Lines.Count - 1]) = '') do
        Lines.Delete(Lines.Count - 1);
      for i := 0 to Min(Lines.Count, DetailLines) - 1 do
        FDetail.Add(StringReplace(Lines[i], #9, '    ', [rfReplaceAll]));
      if (Lines.Count > DetailLines) or (ASize > Length(AText)) then
        FDetail.Add(Format(rsCmdLogMore, [ASize]));
    finally
      Lines.Free;
    end;
  end;

var
  E: TGittanCmdEntry;
  S: string;
begin
  FDetail.Clear;
  FDetailDim := 0;
  if (FSel < 0) or (FSel >= FCount) then
    Exit;
  E := FEntries[FSel];
  if not E.Started then
    S := rsCmdLogNotStarted
  else if E.Status < 0 then
    S := rsCmdLogStopped
  else
    S := Format(rsCmdLogExit, [E.Status]);
  if E.Dir <> '' then
    S := S + ', ' + Format(rsCmdLogIn, [E.Dir]);
  if (E.OutputSize > 0) and (E.Error <> '') then
    S := S + ', ' + Format(rsCmdLogWrote, [E.OutputSize]);
  FDetail.Add(S);
  FDetailDim := 1;
  { What says why first: the error, else what it printed. }
  if E.Error <> '' then
    AddText(E.Error, E.ErrorSize)
  else
    AddText(E.Output, E.OutputSize);
end;

procedure TGittanCmdLogView.Pick(AIndex: integer);
var
  Y: integer;
begin
  if AIndex >= FCount then
    AIndex := FCount - 1;
  if AIndex < 0 then
    AIndex := -1;
  FSel := AIndex;
  if FSel >= 0 then
    FSelSeq := FEntries[FSel].Seq
  else
    FSelSeq := 0;
  BuildDetail;
  { The row and what is under it in view. }
  if FSel >= 0 then
  begin
    Y := RowTop(FSel);
    if Y + FRowH + DetailHeight > FTop + ClientHeight then
      FTop := Y + FRowH + DetailHeight - ClientHeight;
    if Y < FTop then
      FTop := Y - Px(2);
  end;
  FTop := EnsureRange(FTop, 0, MaxTop);
  FFollow := (FSel < 0) and (FTop >= MaxTop);
  Invalidate;
end;

procedure TGittanCmdLogView.CopySelection;
begin
  if (FSel >= 0) and (FSel < FCount) then
    Clipboard.AsText := CmdLogLine(FEntries[FSel], True);
end;

procedure TGittanCmdLogView.CopyOutput;
var
  S: string;
begin
  if (FSel < 0) or (FSel >= FCount) then
    Exit;
  { Each stream made plain on its own: an escape sequence or a carriage
    return the output ends in must not reach into the error stream. }
  S := TerminalPlainText(FEntries[FSel].Output);
  if FEntries[FSel].Error <> '' then
  begin
    if S <> '' then
      S := S + LineEnding;
    S := S + TerminalPlainText(FEntries[FSel].Error);
  end;
  Clipboard.AsText := S;
end;

procedure TGittanCmdLogView.MenuPopup(Sender: TObject);
begin
  FMenu.Items[0].Enabled := FSel >= 0;
  FMenu.Items[1].Enabled := (FSel >= 0) and
    ((FEntries[FSel].Output <> '') or (FEntries[FSel].Error <> ''));
  { Clear empties the log every tab shares, whatever of it is listed
    here. }
  FMenu.Items[3].Enabled := True;
end;

procedure TGittanCmdLogView.MenuCopyClick(Sender: TObject);
begin
  CopySelection;
end;

procedure TGittanCmdLogView.MenuCopyOutputClick(Sender: TObject);
begin
  CopyOutput;
end;

procedure TGittanCmdLogView.MenuClearClick(Sender: TObject);
begin
  Clear;
end;

{ ---- painting ---- }

procedure TGittanCmdLogView.Paint;
var
  i, j, Y, X, First, BarH, BarTop, Right: integer;
  E: TGittanCmdEntry;
  Failed: boolean;
  S: string;
begin
  Canvas.Font := Font;
  if FTimeW = 0 then
  begin
    { The rows had no height before the handle was there: a FTop set
      then is set again for the measured rows. }
    Measure;
    Reclamp;
  end;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := FBack;
  Canvas.FillRect(ClientRect);
  if FCount = 0 then
  begin
    Canvas.Font.Color := FDim;
    Canvas.Brush.Style := bsClear;
    Canvas.TextOut(Px(Pad), Px(Pad), rsCmdLogEmpty);
    Exit;
  end;
  Right := ClientWidth - Px(Pad) - Px(ScrollBarWidth);
  { From the row at the top; the picked one when the top is inside
    what shows under it, never the rows between it and the view. }
  First := RowAt(0);
  if First < 0 then
    if (FSel >= 0) and (FTop > RowTop(FSel)) then
      First := FSel
    else
      First := 0;
  for i := First to FCount - 1 do
  begin
    Y := RowTop(i) - FTop;
    if Y >= ClientHeight then
      Break;
    E := FEntries[i];
    Failed := (not E.Started) or (E.Status <> 0);
    if i = FSel then
    begin
      Canvas.Brush.Style := bsSolid;
      Canvas.Brush.Color := FSelBack;
      Canvas.FillRect(Rect(0, Y, ClientWidth, Y + FRowH));
    end;
    Canvas.Brush.Style := bsClear;
    X := Px(Pad);
    Canvas.Font.Color := FDim;
    Canvas.TextOut(X, Y + Px(2), FormatDateTime('hh:nn:ss', E.Time));
    Inc(X, FTimeW + Px(Pad));
    S := CmdLogDuration(E.Ms);
    Canvas.TextOut(X + FTookW - Canvas.TextWidth(S), Y + Px(2), S);
    Inc(X, FTookW + Px(Pad));
    if Failed then
    begin
      Canvas.Brush.Style := bsSolid;
      Canvas.Brush.Color := FError;
      Canvas.Pen.Style := psClear;
      Canvas.Ellipse(X, Y + (FRowH - Px(6)) div 2, X + Px(6) + 1, Y + (FRowH + Px(6)) div 2 + 1);
      Canvas.Pen.Style := psSolid;
      Canvas.Brush.Style := bsClear;
    end;
    Inc(X, Px(6) + Px(Pad));
    Canvas.Font.Color := FText;
    Canvas.TextRect(Rect(X, Y, Right, Y + FRowH), X, Y + Px(2), CmdLogLine(E));
    if (i = FSel) and (FDetail.Count > 0) then
    begin
      Inc(Y, FRowH + Px(2));
      for j := 0 to FDetail.Count - 1 do
      begin
        if j < FDetailDim then
          Canvas.Font.Color := FDim
        else
          Canvas.Font.Color := FText;
        Canvas.TextRect(Rect(X, Y, Right, Y + FRowH), X, Y + Px(2), FDetail[j]);
        Inc(Y, FRowH);
      end;
    end;
  end;
  if MaxTop > 0 then
  begin
    BarH := Max(Px(12), Int64(ClientHeight) * ClientHeight div TotalHeight);
    BarTop := Int64(ClientHeight - BarH) * FTop div MaxTop;
    Canvas.Pen.Style := psClear;
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := FBar;
    Canvas.RoundRect(ClientWidth - Px(ScrollBarWidth) - 1, BarTop, ClientWidth - 1,
      BarTop + BarH, Px(ScrollBarWidth), Px(ScrollBarWidth));
    Canvas.Pen.Style := psSolid;
  end;
end;

{ ---- keys and mouse ---- }

procedure TGittanCmdLogView.KeyDown(var Key: word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  case Key of
    VK_UP:
      if FSel < 0 then
        Pick(FCount - 1)
      else
        Pick(Max(0, FSel - 1));
    VK_DOWN:
      if FSel < 0 then
        Pick(FCount - 1)
      else
        Pick(FSel + 1);
    VK_HOME: Pick(0);
    VK_END:
      begin
        Pick(-1);
        SetTop(MaxTop);
      end;
    VK_PRIOR: SetTop(FTop - ClientHeight + FRowH);
    VK_NEXT: SetTop(FTop + ClientHeight - FRowH);
    VK_ESCAPE:
      if FSel >= 0 then
        Pick(-1)
      else
        Exit;
    else
      Exit;
  end;
  Key := 0;
end;

procedure TGittanCmdLogView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  Row: integer;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if CanFocus then
    SetFocus;
  Row := RowAt(Y);
  if Row < 0 then
    Exit;
  { A click on the picked row folds it again; the menu's click keeps it. }
  if (Button = mbLeft) and (Row = FSel) then
    Pick(-1)
  else if (Button = mbLeft) or (Row <> FSel) then
    Pick(Row);
end;

function TGittanCmdLogView.DoMouseWheel(Shift: TShiftState; WheelDelta: integer;
  MousePos: TPoint): boolean;
begin
  Result := True;
  SetTop(FTop - WheelDelta * 3 * FRowH div 120);
end;

procedure TGittanCmdLogView.DoEnter;
begin
  inherited DoEnter;
  Invalidate;
end;

procedure TGittanCmdLogView.DoExit;
begin
  inherited DoExit;
  Invalidate;
end;

end.
