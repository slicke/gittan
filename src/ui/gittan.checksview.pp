unit gittan.checksview;

{** The Checks view of the panel under the editor: the failing checks of
  a pull request, a chip each in a strip at the top, and the log of the
  one picked in a console under it (gittan.console), from its end, where
  the error is.

  A chip picks a check with a click; with the focus in the log, Left and
  Right do, the arrows, Page Up, Page Down, Home and End scroll, and
  Escape raises OnLeave. A file's name, a commit's id and an address in
  the log are underlined under the mouse, and a click with Cmd (Ctrl
  elsewhere) hands them to OnLink, as in the terminal. Re-run Failed
  raises OnRerun, Open Log the page of the check shown (OnOpenUrl).

  The frame gives it the checks (SetLogs) or a line instead of them
  (SetNote): that they are being read, that none fails, or why they
  could not be read. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, LCLType, gittan.checklogs, gittan.console,
  gittan.mainbutton, gittan.termlinks;

type
  TGittanChecksUrlEvent = procedure(Sender: TObject; const AUrl: string) of object;

  { TGittanChecksView }

  TGittanChecksView = class(TCustomControl)
  private
    FConsole: TGittanConsole;
    FRerunButton, FOpenButton: TGittanMainButton;
    FTitle: string;
    FLogs: TGittanCheckLogs;
    FIndex, FHot: integer;
    { Each chip, laid out by Arrange, and the strip's height. }
    FChips: array of TRect;
    FTitleRect: TRect;
    FStrip: integer;
    FCanRerun: boolean;
    FBack, FText, FDim, FHover, FBad, FLine: TColor;
    FOnRerun, FOnLeave: TNotifyEvent;
    FOnOpenUrl: TGittanChecksUrlEvent;
    procedure Arrange;
    procedure ShowPicked;
    procedure UpdateButtons;
    function ChipAt(X, Y: integer): integer;
    procedure SetHot(AValue: integer);
    procedure SetIndex(AValue: integer);
    procedure SetCanRerun(AValue: boolean);
    procedure RerunClick(Sender: TObject);
    procedure OpenClick(Sender: TObject);
    procedure ConsoleKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    function GetOnLink: TGittanTermLinkEvent;
    procedure SetOnLink(AValue: TGittanTermLinkEvent);
    function GetOnLinkCheck: TGittanTermLinkCheck;
    procedure SetOnLinkCheck(AValue: TGittanTermLinkCheck);
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure FontChanged(Sender: TObject); override;
    procedure MouseMove(Shift: TShiftState; X, Y: integer); override;
    procedure MouseLeave; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    {** The background, the text, the dim text, the fill of the chip
      shown or under the mouse, the red of a failure, the line under
      the strip and the scroll bar, the selection and the accent. }
    procedure SetColors(ABack, AText, ADim, AHover, ABad, ALine, ASelection,
      AAccent: TColor);
    {** Shows ALogs under ATitle ("PR #12"); the check shown before stays
      picked when it is among them. }
    procedure SetLogs(const ATitle: string; const ALogs: TGittanCheckLogs);
    {** Shows ANote in place of the checks. }
    procedure SetNote(const ATitle, ANote: string);
    function HasFocus: boolean;
    {** Gives the log the focus. }
    procedure Activate;
    property Logs: TGittanCheckLogs read FLogs;
    {** The check shown, -1 for none. }
    property Index: integer read FIndex write SetIndex;
    {** Whether Re-run Failed may be pressed: not while it is asked. }
    property CanRerun: boolean read FCanRerun write SetCanRerun;
    property OnRerun: TNotifyEvent read FOnRerun write FOnRerun;
    property OnOpenUrl: TGittanChecksUrlEvent read FOnOpenUrl write FOnOpenUrl;
    property OnLeave: TNotifyEvent read FOnLeave write FOnLeave;
    property OnLink: TGittanTermLinkEvent read GetOnLink write SetOnLink;
    property OnLinkCheck: TGittanTermLinkCheck read GetOnLinkCheck write SetOnLinkCheck;
    property Font;
  end;

implementation

uses
  Math, gittan.theme, gittan.textfit;

resourcestring
  rsChecksRerun = 'Re-run Failed';
  rsChecksRerunHint = 'Runs the failed jobs again';
  rsChecksOpen = 'Open Log';
  rsChecksOpenHint = 'Opens the check''s own page, with the whole log';
  rsChecksElsewhere = 'This check runs elsewhere; its log is at %s';
  rsChecksNoPage = 'This check runs elsewhere and gave no address for its log.';
  rsChecksNoLog = 'The log could not be read:';

const
  Pad = 10;
  ChipHeight = 22;
  ChipPad = 9;
  ChipGap = 6;
  RowGap = 5;
  ButtonHeight = 24;

{ TGittanChecksView }

constructor TGittanChecksView.Create(AOwner: TComponent);

  function Button(const ACaption, AHint: string; AOnClick: TNotifyEvent): TGittanMainButton;
  begin
    Result := TGittanMainButton.Create(Self);
    Result.Parent := Self;
    Result.Caption := ACaption;
    Result.Hint := AHint;
    Result.ShowHint := True;
    Result.Quiet := True;
    Result.Visible := False;
    Result.OnClick := AOnClick;
  end;

begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  FIndex := -1;
  FHot := -1;
  FCanRerun := True;
  FConsole := TGittanConsole.Create(Self);
  FConsole.Parent := Self;
  FConsole.OnKeyDown := @ConsoleKeyDown;
  FRerunButton := Button(rsChecksRerun, rsChecksRerunHint, @RerunClick);
  FOpenButton := Button(rsChecksOpen, rsChecksOpenHint, @OpenClick);
  SetColors(clWindow, clWindowText, clGrayText, clBtnFace, clRed, clBtnShadow, clHighlight,
    clHighlight);
end;

procedure TGittanChecksView.SetColors(ABack, AText, ADim, AHover, ABad, ALine, ASelection,
  AAccent: TColor);
begin
  FBack := ABack;
  FText := AText;
  FDim := ADim;
  FHover := AHover;
  FBad := ABad;
  FLine := ALine;
  Color := ABack;
  FConsole.SetColors(ABack, AText, ALine, ASelection);
  FRerunButton.SetColors(ABack, AAccent, AText, ADim);
  FOpenButton.SetColors(ABack, AAccent, AText, ADim);
  Invalidate;
end;

procedure TGittanChecksView.SetLogs(const ATitle: string; const ALogs: TGittanCheckLogs);
var
  Was: string;
  i, Pick: integer;
begin
  Was := '';
  if FIndex >= 0 then
    Was := FLogs[FIndex].Name;
  FTitle := ATitle;
  FLogs := Copy(ALogs);
  FIndex := -1;
  FHot := -1;
  Pick := 0;
  for i := High(FLogs) downto 0 do
    if (Was <> '') and (FLogs[i].Name = Was) then
      Pick := i;
  Arrange;
  if Length(FLogs) > 0 then
    FIndex := Pick;
  ShowPicked;
end;

procedure TGittanChecksView.SetNote(const ATitle, ANote: string);
begin
  FTitle := ATitle;
  FLogs := nil;
  FIndex := -1;
  FHot := -1;
  FConsole.Text := ANote;
  UpdateButtons;
  Arrange;
  Invalidate;
end;

{ The log of the check picked, from its end, or why there is none. }
procedure TGittanChecksView.ShowPicked;
begin
  if FIndex < 0 then
    FConsole.Text := ''
  else
    with FLogs[FIndex] do
      if Log <> '' then
        FConsole.Text := Log
      else if Error <> '' then
        FConsole.Text := rsChecksNoLog + #10 + Error
      else if Url <> '' then
        FConsole.Text := Format(rsChecksElsewhere, [Url])
      else
        FConsole.Text := rsChecksNoPage;
  UpdateButtons;
  Arrange;
  Invalidate;
end;

procedure TGittanChecksView.UpdateButtons;
begin
  FRerunButton.Visible := (Length(CheckRuns(FLogs)) > 0) and Assigned(FOnRerun);
  FRerunButton.Ready := FCanRerun;
  FOpenButton.Visible := (FIndex >= 0) and (FLogs[FIndex].Url <> '');
end;

{ The title, then the chips, on as many rows as they need beside the
  buttons; the log takes the rest. }
procedure TGittanChecksView.Arrange;
var
  C: TCanvas;
  Right, X, Y, W, i: integer;

  procedure Place(AButton: TGittanMainButton);
  var
    BW, BH: integer;
  begin
    if not AButton.Visible then
      Exit;
    { The interface's font, as the chips; the view's own is the log's. }
    AButton.Font.Assign(Parent.Font);
    AButton.GetPreferredSize(BW, BH);
    AButton.SetBounds(Right - BW, Px(RowGap), BW, Px(ButtonHeight));
    Dec(Right, BW + Px(ChipGap));
  end;

begin
  Right := ClientWidth - Px(Pad);
  Place(FRerunButton);
  Place(FOpenButton);
  C := MeasureCanvas(Parent.Font);
  C.Font.Style := [];
  X := Px(Pad);
  Y := Px(RowGap) + (Px(ButtonHeight) - Px(ChipHeight)) div 2;
  W := C.TextWidth(FTitle);
  FTitleRect := Rect(X, Y, X + W, Y + Px(ChipHeight));
  if W > 0 then
    Inc(X, W + Px(Pad));
  SetLength(FChips, Length(FLogs));
  for i := 0 to High(FLogs) do
  begin
    W := Min(C.TextWidth('✕ ' + FLogs[i].Name) + 2 * Px(ChipPad),
      Max(Px(60), Right - Px(Pad)));
    if (X > Px(Pad)) and (X + W > Right) then
    begin
      X := Px(Pad);
      Inc(Y, Px(ChipHeight) + Px(RowGap));
    end;
    FChips[i] := Rect(X, Y, X + W, Y + Px(ChipHeight));
    Inc(X, W + Px(ChipGap));
  end;
  FStrip := Y + Px(ChipHeight) + Px(RowGap) + 1;
  FConsole.SetBounds(Px(Pad), FStrip + Px(4), Max(0, ClientWidth - Px(Pad) - Px(2)),
    Max(0, ClientHeight - FStrip - Px(4)));
end;

procedure TGittanChecksView.Resize;
begin
  inherited Resize;
  if Parent <> nil then
    Arrange;
  Invalidate;
end;

{ Font is the log's, the editor's; the strip is in the interface's. }
procedure TGittanChecksView.FontChanged(Sender: TObject);
begin
  inherited FontChanged(Sender);
  if FConsole <> nil then
    FConsole.Font.Assign(Font);
end;

procedure TGittanChecksView.Paint;
var
  i: integer;
  R: TRect;
  Mark: integer;

  procedure Write(const AText: string; ALeft: integer; AColor: TColor);
  var
    S: string;
  begin
    S := FitTextRight(Canvas, AText, R.Right - ALeft);
    Canvas.Brush.Style := bsClear;
    Canvas.Font.Color := AColor;
    Canvas.TextOut(ALeft, R.Top + (R.Height - Canvas.TextHeight('Xg')) div 2, S);
  end;

begin
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := FBack;
  Canvas.FillRect(ClientRect);
  Canvas.Font := Parent.Font;
  R := FTitleRect;
  Write(FTitle, R.Left, FDim);
  for i := 0 to High(FChips) do
  begin
    R := FChips[i];
    if (i = FIndex) or (i = FHot) then
    begin
      Canvas.Pen.Style := psClear;
      Canvas.Brush.Style := bsSolid;
      if i = FIndex then
        Canvas.Brush.Color := MixColor(FBack, FBad, 0.22)
      else
        Canvas.Brush.Color := FHover;
      Canvas.RoundRect(R.Left, R.Top, R.Right + 1, R.Bottom + 1, Px(8), Px(8));
      Canvas.Pen.Style := psSolid;
    end;
    Dec(R.Right, Px(ChipPad));
    Mark := Canvas.TextWidth('✕ ');
    Write('✕', R.Left + Px(ChipPad), FBad);
    if i = FIndex then
      Write(FLogs[i].Name, R.Left + Px(ChipPad) + Mark, FText)
    else
      Write(FLogs[i].Name, R.Left + Px(ChipPad) + Mark, FDim);
  end;
  Canvas.Pen.Color := FLine;
  Canvas.Line(0, FStrip, ClientWidth, FStrip);
end;

function TGittanChecksView.ChipAt(X, Y: integer): integer;
begin
  for Result := 0 to High(FChips) do
    if PtInRect(FChips[Result], Point(X, Y)) then
      Exit;
  Result := -1;
end;

procedure TGittanChecksView.SetHot(AValue: integer);
begin
  if FHot = AValue then
    Exit;
  FHot := AValue;
  if FHot >= 0 then
    Cursor := crHandPoint
  else
    Cursor := crDefault;
  Invalidate;
end;

procedure TGittanChecksView.SetIndex(AValue: integer);
begin
  AValue := EnsureRange(AValue, -1, High(FLogs));
  if AValue = FIndex then
    Exit;
  FIndex := AValue;
  ShowPicked;
end;

procedure TGittanChecksView.SetCanRerun(AValue: boolean);
begin
  FCanRerun := AValue;
  FRerunButton.Ready := AValue;
end;

procedure TGittanChecksView.MouseMove(Shift: TShiftState; X, Y: integer);
begin
  inherited MouseMove(Shift, X, Y);
  SetHot(ChipAt(X, Y));
end;

procedure TGittanChecksView.MouseLeave;
begin
  inherited MouseLeave;
  SetHot(-1);
end;

procedure TGittanChecksView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  Hit: integer;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button <> mbLeft then
    Exit;
  Hit := ChipAt(X, Y);
  if Hit >= 0 then
    Index := Hit;
  Activate;
end;

procedure TGittanChecksView.RerunClick(Sender: TObject);
begin
  if FCanRerun and Assigned(FOnRerun) then
    FOnRerun(Self);
end;

procedure TGittanChecksView.OpenClick(Sender: TObject);
begin
  if (FIndex >= 0) and (FLogs[FIndex].Url <> '') and Assigned(FOnOpenUrl) then
    FOnOpenUrl(Self, FLogs[FIndex].Url);
end;

procedure TGittanChecksView.ConsoleKeyDown(Sender: TObject; var Key: word;
  Shift: TShiftState);
var
  Page: integer;
begin
  if Shift * [ssCtrl, ssMeta, ssAlt] <> [] then
    Exit;
  Page := Max(1, FConsole.ClientHeight div FConsole.LineHeight - 1);
  case Key of
    VK_LEFT: if FIndex > 0 then
        Index := FIndex - 1;
    VK_RIGHT: if FIndex >= 0 then
        Index := FIndex + 1;
    VK_UP: FConsole.ScrollTo(FConsole.TopRow - 1);
    VK_DOWN: FConsole.ScrollTo(FConsole.TopRow + 1);
    VK_PRIOR: FConsole.ScrollTo(FConsole.TopRow - Page);
    VK_NEXT: FConsole.ScrollTo(FConsole.TopRow + Page);
    VK_HOME: FConsole.ScrollTo(0);
    VK_END: FConsole.ScrollTo(FConsole.RowCount);
    VK_ESCAPE: if Assigned(FOnLeave) then
        FOnLeave(Self);
    else
      Exit;
  end;
  Key := 0;
end;

function TGittanChecksView.HasFocus: boolean;
begin
  Result := Focused or FConsole.Focused or FRerunButton.Focused or FOpenButton.Focused;
end;

procedure TGittanChecksView.Activate;
begin
  if FConsole.CanFocus then
    FConsole.SetFocus;
end;

function TGittanChecksView.GetOnLink: TGittanTermLinkEvent;
begin
  Result := FConsole.OnLink;
end;

procedure TGittanChecksView.SetOnLink(AValue: TGittanTermLinkEvent);
begin
  FConsole.OnLink := AValue;
end;

function TGittanChecksView.GetOnLinkCheck: TGittanTermLinkCheck;
begin
  Result := FConsole.OnLinkCheck;
end;

procedure TGittanChecksView.SetOnLinkCheck(AValue: TGittanTermLinkCheck);
begin
  FConsole.OnLinkCheck := AValue;
end;

end.
