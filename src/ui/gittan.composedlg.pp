unit gittan.composedlg;

{** The dialog of Commit > Compose Commits...: the plan of commits
  (gittan.compose) to look over and change before any is made, in
  three columns with splitters between them. The first has the commits
  in the order they will be made, drawn as a line with a numbered dot
  per commit (TComposeRail), each with its subject and its counts, and
  under them New Commit, which moves the selected changes to a commit
  of their own, and the arrows that move a commit up and down. The
  second has the selected commit's message, to edit, and the changes
  it takes, counted in their heading (a file, or a block of one at its
  line, with its line counts). The third, the widest, shows the lines
  of the change the list's focus is on under its name, in an editor of
  its own (ATSynEdit, read-only): the lines without their markers, an
  added one on the change view's green and a deleted one on its red,
  numbered as the new file numbers them, an empty row between two
  blocks of a file taken whole, and colored by the file's lexer.
  Changes are also moved with Move To, to another commit or a new one,
  or by dragging them onto a commit of the list (below the last one
  for a new commit). Start Over puts everything in one commit again.
  Above the buttons a note says what Commit All will do or which
  commit lacks a message, and at its right who the commits are made
  as, name, e-mail and signing, as the Commit section's person says
  it; a click on it, or Space or Return once Tab has brought the focus
  to it (TComposeWho), opens the identity dialog (through the frame,
  AOnWho). The dialog only changes the plan: Commit All, Show in
  Commit Section and the agent's Plan are what it answers with, done
  by the frame. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Forms, Controls, Graphics, StdCtrls, ExtCtrls, ComCtrls, Menus, ATSynEdit,
  gittan.lexers, gittan.compose, gittan.access;

type
  {** What the dialog was closed with: nothing more to do, every commit
    to be made, the selected commit to be shown in the Commit section,
    or the agent to be asked for a plan. }
  TGittanComposeAction = (cdClose, cdCommitAll, cdShow);

  {** How the lines of a change are shown: as Template shows its text
    (its colors, font, zoom and tab size; nil for the editor's own), an
    added line on Added, a deleted one on Deleted and the row before a
    block on Header, colored by the lexer Lexers has for the file in
    the repository at Root (nil for no highlighting). }
  TGittanComposeLook = record
    Template: TATSynEdit;
    Added, Deleted, Header: TColor;
    {** The commits' list: its background, a subject, the dim text
      under it, the line the commits sit on, the selected row, a
      commit's dot, and the counts of added and deleted lines. }
    ListBack, ListText, ListDim, ListLine, ListSelected, ListDot: TColor;
    ListAdded, ListDeleted: TColor;
    Lexers: TGittanLexers;
    Root: string;
  end;

  {** Lets the user change who commits, and gives the line that says
    who it is afterwards. }
  TGittanComposeWho = function: string of object;

  {** Takes the agent's plan, or why there is none: AError says it,
    and with neither the agent was stopped. }
  TGittanComposePlanned = procedure(const APlan: TGittanComposePlan;
    const AError: string) of object;
  {** Asks the agent for a plan, which ADone is called with, at once
    with why when it cannot be asked; False when it could not be asked
    and ADone was not called, which the dialog shows as a failure with
    no reason. }
  TGittanComposeAsk = function(ADone: TGittanComposePlanned): boolean of object;
  TGittanComposeStop = procedure of object;

  {** What the dialog is told beside the plan: Agent names the agent
    that can plan ('' for none, and nothing offers it), OnPlan asks it
    while the dialog stays open and OnStopPlan stops it; Who says who
    the commits are made as, and OnWho is asked when it is clicked;
    Options says which commit options are on, '' for none; Fresh is
    set for a plan just made of everything, which the dialog first
    asks how to start with. }
  TGittanComposeSetup = record
    Agent, Who, Options: string;
    {** The repository's commit template ('' for none): a message that
      is the template alone counts as none, as it does for Commit. }
    Template: string;
    OnWho: TGittanComposeWho;
    OnPlan: TGittanComposeAsk;
    OnStopPlan: TGittanComposeStop;
    Fresh: boolean;
    {** The branch has no commit yet: Branch > Undo cannot take back
      the first commit the plan makes. }
    Unborn: boolean;
  end;

{** Shows APlan and lets the user change it; APlan is as it was left,
  whatever the dialog was closed with. AIndex is the commit selected,
  -1 while the last step, the summary, is. }
function ComposeCommits(var APlan: TGittanComposePlan; const ASetup: TGittanComposeSetup;
  const ALook: TGittanComposeLook; out AIndex: integer): TGittanComposeAction;

implementation

uses
  Math, LCLType, LazUTF8, gittan.theme, gittan.textfit, gittan.textfile, ec_SyntAnal, ATSynEdit_Adapter_EControl, ATSynEdit_Globals, ATSynEdit_Bookmarks,
  ATStringProc;

const
  { The preview's line backgrounds, as bookmark kinds. }
  bmAdded = 1;
  bmDeleted = 2;
  bmHeader = 3;

resourcestring
  rsComposeTitle = 'Compose Commits';
  rsComposeHint = 'Choose which changes go into which commit. The commits are made ' +
    'from the top down.';
  rsComposePlanning = '✦ %s is splitting the changes into commits...';
  rsComposePlanFailed = '%s could not split the changes.';
  rsComposePlanNotAsked = 'It could not be asked.';
  rsComposeStop = 'Stop';
  rsComposeBack = 'Back';
  rsComposeNext = 'Next';
  rsComposeNextHint = 'Goes to the next commit without a message.';
  rsComposeFinishReady = 'Ready';
  rsComposeFinishOne = '1 commit needs a message';
  rsComposeFinishN = '%d commits need a message';
  rsComposeSummaryOne = 'One commit will be made:';
  rsComposeSummaryN = '%d commits will be made, in this order:';
  rsComposeSummaryRow = '%d.  %s   (%s, +%d −%d)';
  rsComposeSummaryOptions = 'Commit options: %s. They are set under More in the Commit section.';
  rsComposeSummaryBlank = 'Commit %d has no message yet: Next goes there.';
  rsComposeStartTitle = 'How do you want to start?';
  rsComposeStartHand = 'Split by Hand';
  rsComposeStartHandNote = 'Everything starts in one commit. Select the changes that ' +
    'belong elsewhere and move them out.';
  rsComposeStartFiles = 'One Commit per File';
  rsComposeStartFilesNote = 'Each changed file starts as a commit of its own (%d of ' +
    'them). Move changes between them and write the messages.';
  rsComposeStartAgent = '✦ Let %s Suggest';
  rsComposeStartAgentNote = 'The agent groups the changes into commits and writes ' +
    'their messages, for you to adjust.';
  rsComposeRailOne = '1 change';
  rsComposeRailCount = '%d changes';
  rsComposeNewButton = '+ New Commit';
  rsComposeNewHint = 'Moves the selected changes to a new commit.';
  rsComposeCommits = 'Commits';
  rsComposeMessage = 'Message';
  rsComposeWhoHint = 'Change the name, the e-mail and the signing the commits are made with.';
  rsComposeChanges = 'Changes';
  rsComposeUp = 'Move Up';
  rsComposeDown = 'Move Down';
  rsComposeMove = 'Move To';
  rsComposeNew = 'New Commit';
  rsComposeNoMessage = '(no message)';
  rsComposeRow = '%d. %s';
  rsComposeChangesN = 'Changes (%d)';
  rsComposeAtLine = '%s:%d';
  rsComposeCounts = '+%d −%d';
  rsComposeNoPreview = 'No lines to show for this change.';
  rsComposeNeedsMessage = 'Commit %d has no message yet.';
  rsComposeOrderOne = 'Commit makes it as the Commit section would.';
  rsComposeOrder = 'Commit All makes the %d commits from the top; Branch > Undo takes ' +
    'them back one at a time.';
  rsComposeOrderUnborn = 'Commit All makes the %d commits from the top; Branch > Undo ' +
    'takes back all but the first, one at a time.';
  rsComposeAll = 'Commit All';
  rsComposeAllN = 'Commit All (%d)';
  rsComposeOne = 'Commit';
  rsComposeShow = 'Show in Commit Section';
  rsComposeShowHint = 'Closes the dialog with this commit''s changes included in the ' +
    'Commit section and its message in the field, to look at in the change view and ' +
    'commit there.';
  rsComposePlan = '✦ Plan with %s';
  rsComposeReset = 'Start Over';
  rsComposeResetHint = 'Puts every change in one commit again.';
  rsClose = 'Close';

const
  DialogWidth = 1120;
  DialogHeight = 660;
  Margin = 12;
  SideWidth = 230;
  MiddleWidth = 320;
  ColumnMinWidth = 170;
  { The least the preview keeps beside the two columns: they are made
    narrower, or not wider, to leave it (FitColumns). }
  PreviewMinWidth = 300;
  StartWidth = 440;

var
  { The dialog's size and its columns' widths as it was left, for the
    next time it is shown while Gittan runs; 0 before the first. }
  LastWidth, LastHeight, LastSide, LastMiddle: integer;

type
  TComposeForm = class;

  { TComposeRail }

  {** The commits of the plan as they will lie in the history, first
    at the top: a line down the left with a numbered dot per commit,
    filled once the commit has a message and hollow while it has none,
    and beside it the subject and, dimmed, how many changes the commit
    takes with their added and deleted lines. A click or the arrow
    keys select a commit (OnSelect); the wheel scrolls when the rows
    do not fit. }
  TComposeRail = class(TCustomControl)
  private
    FForm: TComposeForm;
    FItemIndex, FScroll: integer;
    FOnSelect: TNotifyEvent;
    function RowHeight: integer;
    procedure SetItemIndex(AValue: integer);
    procedure ClampScroll;
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer); override;
    procedure KeyDown(var Key: word; Shift: TShiftState); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: integer;
      MousePos: TPoint): boolean; override;
    procedure DoEnter; override;
    procedure DoExit; override;
  public
    constructor Create(AOwner: TComponent); override;
    {** The commit whose row is at Y, -1 under the last. }
    function IndexAt(Y: integer): integer;
    property ItemIndex: integer read FItemIndex write SetItemIndex;
    property OnSelect: TNotifyEvent read FOnSelect write FOnSelect;
  end;

  {** Who the commits are made as, in the dim text of a note, as a link:
    underlined under the mouse and while it has the focus, which it
    takes from Tab with a ring around it, and Space or Return clicks
    it as a click does. A screen reader is told it is a button named
    by its caption (gittan.access). }
  TComposeWho = class(TCustomControl, IGittanAccessible)
  private
    FCaption: string;
    FHot: boolean;
    procedure SetCaption(const AValue: string);
    function AccessCount: integer;
    function AccessItem(AIndex: integer): TGittanAccessItem;
    function AccessPress(AIndex: integer): boolean;
  protected
    procedure CreateWnd; override;
    procedure CalculatePreferredSize(var PreferredWidth, PreferredHeight: integer;
      WithThemeSpace: boolean); override;
    procedure Paint; override;
    procedure MouseEnter; override;
    procedure MouseLeave; override;
    procedure KeyDown(var Key: word; Shift: TShiftState); override;
    procedure DoEnter; override;
    procedure DoExit; override;
  public
    constructor Create(AOwner: TComponent); override;
    property Caption: string read FCaption write SetCaption;
    property OnClick;
  end;

  { TComposeForm }

  TComposeForm = class(TForm)
  private
    FPlan: TGittanComposePlan;
    FAction: TGittanComposeAction;
    FCommits: TComposeRail;
    FChanges: TListBox;
    FMessage: TMemo;
    FPreview: TATSynEdit;
    FAdapter: TATAdapterEControl;
    FLook: TGittanComposeLook;
    { The preview's rows: the number each shows ('' for none) and its
      background's kind (0 for none). }
    FRowNumbers: array of string;
    FRowKinds: array of integer;
    FUp, FDown, FNew, FMove, FAll, FShow, FPlanButton, FReset: TButton;
    FNote, FChangesLabel, FPreviewTitle: TLabel;
    FWho: TComposeWho;
    FOnWho: TGittanComposeWho;
    FMoveMenu: TPopupMenu;
    FSide, FMiddle, FBody, FDetail, FSummary, FStart, FBottom: TPanel;
    FSummaryText, FIntro, FBusyText: TLabel;
    { The summary scrolls in this: a plan of many commits is longer than
      the dialog is high. }
    FSummaryScroll: TScrollBox;
    FBusy: TPanel;
    FBusyBar: TProgressBar;
    FBusyStop: TButton;
    { The agent is asked and has not answered; the page it was asked
      from, to go back to. }
    FPlanning, FBusyFromStart: boolean;
    FStartHand, FStartFiles, FStartAgent: TButton;
    FStartFilesNote: TLabel;
    FSetup: TGittanComposeSetup;
    { What the button that commits says, which the last step is named
      by too. }
    FAllCaption: string;
    FFilling: boolean;
    function Current: integer;
    function CommitRow(AIndex: integer): string;
    function ChangeRow(const AChange: TGittanChange): string;
    procedure FillCommits(ASelect: integer);
    procedure FillChanges;
    procedure UpdateState;
    function NoMessage(AIndex: integer): boolean;
    function SubjectOf(AIndex: integer): string;
    function FirstBlank(AAfter: integer): integer;
    procedure ShowSummary(AKeepScroll: boolean = False);
    procedure ShowStart(AShown: boolean);
    procedure StartClick(Sender: TObject);
    procedure AskPlan;
    procedure Planned(const APlan: TGittanComposePlan; const AError: string);
    procedure BusyStopClick(Sender: TObject);
    procedure ShowBusy(AShown: boolean);
    procedure FormKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    function ColumnsRoom: integer;
    procedure FitColumns;
    procedure FormResize(Sender: TObject);
    procedure ColumnCanResize(Sender: TObject; var NewSize: integer; var Accept: boolean);
    procedure StylePreview;
    procedure ShowPreview(const AChange: TGittanChange);
    procedure UpdatePreviewNumbers;
    procedure PreviewZoom(Sender: TObject);
    procedure PreviewLineNumber(Sender: TObject; ALine: integer; var AText: string;
      var AColor: TColor);
    procedure PreviewBookmarkColor(Sender: TObject; ABookmarkKind: integer;
      var AColor: TColor);
    procedure MoveSelected(ATo: integer);
    procedure CommitsClick(Sender: TObject);
    procedure ChangesClick(Sender: TObject);
    procedure MessageChange(Sender: TObject);
    procedure UpDownClick(Sender: TObject);
    procedure MoveClick(Sender: TObject);
    procedure NewClick(Sender: TObject);
    procedure MoveItemClick(Sender: TObject);
    procedure ResetClick(Sender: TObject);
    procedure ActionClick(Sender: TObject);
    procedure WhoClick(Sender: TObject);
    procedure CommitsDragOver(Sender, Source: TObject; X, Y: integer; State: TDragState;
      var Accept: boolean);
    procedure CommitsDragDrop(Sender, Source: TObject; X, Y: integer);
    function NewButton(AParent: TWinControl; const ACaption: string; AAlign: TAlign;
      ALeft: integer; AOnClick: TNotifyEvent): TButton;
    function NewHeading(AParent: TWinControl; const ACaption: string; ATop: integer): TLabel;
  protected
    procedure DoShow; override;
  public
    constructor Create(AOwner: TComponent); override;
  end;

{ TComposeWho }

constructor TComposeWho.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle - [csSetCaption];
  ParentColor := True;
  TabStop := True;
  Cursor := crHandPoint;
  AutoSize := True;
end;

procedure TComposeWho.SetCaption(const AValue: string);
begin
  if FCaption = AValue then
    Exit;
  FCaption := AValue;
  InvalidatePreferredSize;
  AdjustSize;
  Invalidate;
  AccessChanged(Self);
end;

procedure TComposeWho.CreateWnd;
begin
  inherited CreateWnd;
  AccessAttach(Self);
end;

function TComposeWho.AccessCount: integer;
begin
  Result := 1;
end;

function TComposeWho.AccessItem(AIndex: integer): TGittanAccessItem;
begin
  Result := Default(TGittanAccessItem);
  Result.Role := garButton;
  Result.Name := FCaption;
  Result.Help := Hint;
  Result.Enabled := Enabled;
end;

function TComposeWho.AccessPress(AIndex: integer): boolean;
begin
  Result := Enabled and Visible;
  if Result then
    Click;
end;

{ The caption with room for the ring around it. }
procedure TComposeWho.CalculatePreferredSize(var PreferredWidth,
  PreferredHeight: integer; WithThemeSpace: boolean);
var
  C: TCanvas;
begin
  C := MeasureCanvas(Font);
  PreferredWidth := C.TextWidth(FCaption) + 2 * Px(4);
  PreferredHeight := C.TextHeight('Ag') + 2 * Px(2);
end;

{ No background of its own: the row's shows through, as a label's. }
procedure TComposeWho.Paint;
begin
  Canvas.Font.Assign(Font);
  Canvas.Font.Color := clGrayText;
  if FHot or Focused then
    Canvas.Font.Style := [fsUnderline];
  Canvas.Brush.Style := bsClear;
  Canvas.TextOut(Px(4), (ClientHeight - Canvas.TextHeight('Ag')) div 2,
    FitTextRight(Canvas, FCaption, ClientWidth - 2 * Px(4)));
  if Focused then
  begin
    Canvas.Pen.Color := clHighlight;
    Canvas.Pen.Width := Px(2);
    Canvas.RoundRect(1, 1, ClientWidth - 1, ClientHeight - 1, Px(6), Px(6));
    Canvas.Pen.Width := 1;
  end;
  Canvas.Brush.Style := bsSolid;
end;

procedure TComposeWho.MouseEnter;
begin
  inherited MouseEnter;
  FHot := True;
  Invalidate;
end;

procedure TComposeWho.MouseLeave;
begin
  inherited MouseLeave;
  FHot := False;
  Invalidate;
end;

procedure TComposeWho.KeyDown(var Key: word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  if ((Key = VK_SPACE) or (Key = VK_RETURN)) and (Shift = []) then
  begin
    Key := 0;
    Click;
  end;
end;

procedure TComposeWho.DoEnter;
begin
  inherited DoEnter;
  Invalidate;
end;

procedure TComposeWho.DoExit;
begin
  inherited DoExit;
  Invalidate;
end;

{ TComposeRail }

const
  RailRow = 46;
  RailDotX = 22;
  RailDot = 10;
  RailTextX = 42;

constructor TComposeRail.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  TabStop := True;
  FItemIndex := -1;
end;

function TComposeRail.RowHeight: integer;
begin
  Result := Px(RailRow);
end;

function TComposeRail.IndexAt(Y: integer): integer;
begin
  Result := (Y + FScroll) div RowHeight;
  if (Y + FScroll < 0) or (Result > Length(FForm.FPlan)) then
    Result := -1;
end;

{ The rows scrolled no further than their end, and the selected one in
  view. }
procedure TComposeRail.ClampScroll;
begin
  if (FItemIndex >= 0) and (FItemIndex * RowHeight < FScroll) then
    FScroll := FItemIndex * RowHeight
  else if (FItemIndex >= 0) and ((FItemIndex + 1) * RowHeight > FScroll + ClientHeight) then
    FScroll := (FItemIndex + 1) * RowHeight - ClientHeight;
  FScroll := Max(0, Min(FScroll, (Length(FForm.FPlan) + 1) * RowHeight - ClientHeight));
end;

procedure TComposeRail.SetItemIndex(AValue: integer);
begin
  FItemIndex := AValue;
  ClampScroll;
  Invalidate;
end;

procedure TComposeRail.Resize;
begin
  inherited Resize;
  ClampScroll;
  Invalidate;
end;

procedure TComposeRail.DoEnter;
begin
  inherited DoEnter;
  Invalidate;
end;

procedure TComposeRail.DoExit;
begin
  inherited DoExit;
  Invalidate;
end;

procedure TComposeRail.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  i: integer;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if CanFocus then
    SetFocus;
  i := IndexAt(Y);
  if (i < 0) or (i = FItemIndex) then
    Exit;
  ItemIndex := i;
  if Assigned(FOnSelect) then
    FOnSelect(Self);
end;

procedure TComposeRail.KeyDown(var Key: word; Shift: TShiftState);
var
  i: integer;
begin
  inherited KeyDown(Key, Shift);
  i := FItemIndex;
  case Key of
    VK_UP: Dec(i);
    VK_DOWN: Inc(i);
    VK_HOME: i := 0;
    VK_END: i := Length(FForm.FPlan);
  else
    Exit;
  end;
  Key := 0;
  i := EnsureRange(i, 0, Length(FForm.FPlan));
  if (i = FItemIndex) or (FForm.FPlan = nil) then
    Exit;
  ItemIndex := i;
  if Assigned(FOnSelect) then
    FOnSelect(Self);
end;

function TComposeRail.DoMouseWheel(Shift: TShiftState; WheelDelta: integer;
  MousePos: TPoint): boolean;
var
  Kept: integer;
begin
  Result := True;
  { The wheel moves the rows, not the selection. }
  Kept := FItemIndex;
  FItemIndex := -1;
  Dec(FScroll, WheelDelta * RowHeight div 120);
  ClampScroll;
  FItemIndex := Kept;
  Invalidate;
end;

procedure TComposeRail.Paint;
var
  C: TCanvas;
  L: TGittanComposeLook;
  i, j, Y, Mid, X, W, Added, Deleted, LineH, Blank, Count: integer;
  Subject, Number, Counted: string;
  Has, Last: boolean;

  { AText cut with an ellipsis to fit AWidth: by halves, as a subject
    pasted on one line may be any length. }
  function Fit(const AText: string; AWidth: integer): string;
  begin
    Result := FitTextRight(C, AText, AWidth);
  end;

begin
  C := Canvas;
  L := FForm.FLook;
  C.Brush.Style := bsSolid;
  C.Brush.Color := L.ListBack;
  C.FillRect(ClientRect);
  C.Font.Assign(Font);
  LineH := C.TextHeight('Ag');
  X := Px(RailDotX);
  Count := Length(FForm.FPlan);
  Blank := 0;
  for i := 0 to Count - 1 do
    if FForm.NoMessage(i) then
      Inc(Blank);
  { A row per commit and one more, the last step, where they are made. }
  for i := 0 to Count do
  begin
    Y := i * RowHeight - FScroll;
    if (Y + RowHeight < 0) or (Y > ClientHeight) then
      Continue;
    Last := i = Count;
    Mid := Y + RowHeight div 2;
    if i = FItemIndex then
    begin
      C.Brush.Color := L.ListSelected;
      C.Pen.Color := L.ListSelected;
      C.RoundRect(Px(4), Y + Px(2), ClientWidth - Px(4), Y + RowHeight - Px(2), Px(8), Px(8));
      { With the keys, a ring in the dots' color, so Tab into the rail
        shows that Up and Down move here. }
      if Focused then
      begin
        C.Brush.Style := bsClear;
        C.Pen.Color := L.ListDot;
        C.Pen.Width := Px(2);
        C.RoundRect(Px(4) + 1, Y + Px(2) + 1, ClientWidth - Px(4) - 1,
          Y + RowHeight - Px(2) - 1, Px(8), Px(8));
        C.Brush.Style := bsSolid;
        C.Pen.Width := Px(1);
      end;
    end;
    { The line the steps sit on: from the first dot to the last. }
    C.Pen.Color := L.ListLine;
    C.Pen.Width := Px(2);
    if i > 0 then
      C.Line(X, Y, X, Mid);
    if not Last then
      C.Line(X, Mid, X, Y + RowHeight);
    if Last then
    begin
      Subject := FForm.FAllCaption;
      Has := (Blank = 0) and (Count > 0);
    end
    else
    begin
      Subject := FForm.SubjectOf(i);
      Has := Subject <> '';
    end;
    { A step that is done has a filled dot with a check, one that is
      not a hollow one with its number; the last a ring. }
    if Has and not Last then
    begin
      C.Brush.Color := L.ListDot;
      C.Pen.Color := L.ListDot;
    end
    else
    begin
      if i = FItemIndex then
        C.Brush.Color := L.ListSelected
      else
        C.Brush.Color := L.ListBack;
      if Has then
        C.Pen.Color := L.ListDot
      else
        C.Pen.Color := L.ListDim;
    end;
    C.Pen.Width := Px(1);
    if Last then
      C.Pen.Width := Px(2);
    C.Ellipse(X - Px(RailDot), Mid - Px(RailDot), X + Px(RailDot) + 1, Mid + Px(RailDot) + 1);
    if Last then
    begin
      C.Brush.Color := C.Pen.Color;
      C.Ellipse(X - Px(4), Mid - Px(4), X + Px(4) + 1, Mid + Px(4) + 1);
    end
    else if Has then
    begin
      C.Pen.Color := clWhite;
      C.Pen.Width := Px(2);
      C.Polyline([Point(X - Px(4), Mid), Point(X - Px(1), Mid + Px(3)),
        Point(X + Px(4), Mid - Px(3))]);
    end;
    C.Brush.Style := bsClear;
    C.Font.Style := [fsBold];
    if not Has and not Last then
    begin
      Number := IntToStr(i + 1);
      C.Font.Color := L.ListDim;
      C.TextOut(X - C.TextWidth(Number) div 2, Mid - LineH div 2, Number);
    end;
    { The subject over the counts. }
    W := ClientWidth - Px(RailTextX) - Px(10);
    if Has or Last then
      C.Font.Color := L.ListText
    else
    begin
      Subject := rsComposeNoMessage;
      C.Font.Style := [];
      C.Font.Color := L.ListDim;
    end;
    C.TextOut(Px(RailTextX), Mid - LineH - Px(1), Fit(Subject, W));
    C.Font.Style := [];
    C.Font.Color := L.ListDim;
    j := Px(RailTextX);
    if Last then
    begin
      if Blank = 0 then
        Counted := rsComposeFinishReady
      else if Blank = 1 then
        Counted := rsComposeFinishOne
      else
        Counted := Format(rsComposeFinishN, [Blank]);
      C.TextOut(j, Mid + Px(1), Fit(Counted, W));
    end
    else
    begin
      Added := 0;
      Deleted := 0;
      for W := 0 to High(FForm.FPlan[i].Changes) do
      begin
        Inc(Added, FForm.FPlan[i].Changes[W].Added);
        Inc(Deleted, FForm.FPlan[i].Changes[W].Deleted);
      end;
      if Length(FForm.FPlan[i].Changes) = 1 then
        Counted := rsComposeRailOne
      else
        Counted := Format(rsComposeRailCount, [Length(FForm.FPlan[i].Changes)]);
      C.TextOut(j, Mid + Px(1), Counted);
      Inc(j, C.TextWidth(Counted) + Px(8));
      C.Font.Color := L.ListAdded;
      C.TextOut(j, Mid + Px(1), '+' + IntToStr(Added));
      Inc(j, C.TextWidth('+' + IntToStr(Added)) + Px(6));
      C.Font.Color := L.ListDeleted;
      C.TextOut(j, Mid + Px(1), '−' + IntToStr(Deleted));
    end;
    C.Brush.Style := bsSolid;
  end;
end;

function TComposeForm.NewButton(AParent: TWinControl; const ACaption: string; AAlign: TAlign;
  ALeft: integer; AOnClick: TNotifyEvent): TButton;
begin
  Result := TButton.Create(Self);
  Result.Caption := ACaption;
  Result.AutoSize := True;
  Result.Align := AAlign;
  Result.Left := ALeft;
  if AAlign = alRight then
    Result.BorderSpacing.Left := Scale96ToForm(8)
  else
    Result.BorderSpacing.Right := Scale96ToForm(8);
  Result.OnClick := AOnClick;
  Result.Parent := AParent;
end;

function TComposeForm.NewHeading(AParent: TWinControl; const ACaption: string;
  ATop: integer): TLabel;
begin
  Result := TLabel.Create(Self);
  Result.Caption := ACaption;
  Result.Align := alTop;
  Result.Top := ATop;
  Result.Font.Style := [fsBold];
  Result.BorderSpacing.Bottom := Scale96ToForm(4);
  Result.Parent := AParent;
end;

constructor TComposeForm.Create(AOwner: TComponent);
var
  Row, Side, Middle, Main, Box: TPanel;
  CloseButton: TButton;
  i, k: integer;

  function NewPanel(AParent: TWinControl; AAlign: TAlign): TPanel;
  begin
    Result := TPanel.Create(Self);
    Result.BevelOuter := bvNone;
    Result.Align := AAlign;
    Result.Parent := AParent;
  end;

  { A column that a splitter at its right edge makes wider or narrower. }
  function NewColumn(AParent: TWinControl; AWidth: integer): TPanel;
  var
    Splitter: TSplitter;
  begin
    Result := NewPanel(AParent, alLeft);
    Result.Left := 0;
    Result.Width := Scale96ToForm(AWidth);
    Result.Constraints.MinWidth := Scale96ToForm(ColumnMinWidth);
    Splitter := TSplitter.Create(Self);
    Splitter.Align := alLeft;
    Splitter.Left := Result.Width + 1;
    Splitter.Width := Scale96ToForm(Margin);
    Splitter.ResizeStyle := rsUpdate;
    Splitter.Tag := PtrInt(Result);
    Splitter.OnCanResize := @ColumnCanResize;
    Splitter.Parent := AParent;
  end;

  { A way to start, on the start page: a button and what it does. }
  function NewStart(const ACaption, ANote: string; ATop: integer;
    out ANoteLabel: TLabel): TButton;
  begin
    Result := TButton.Create(Self);
    Result.Caption := ACaption;
    Result.Align := alTop;
    Result.Top := ATop;
    Result.AutoSize := True;
    Result.BorderSpacing.Top := Scale96ToForm(18);
    Result.OnClick := @StartClick;
    Result.Parent := Box;
    ANoteLabel := TLabel.Create(Self);
    ANoteLabel.Caption := ANote;
    ANoteLabel.WordWrap := True;
    ANoteLabel.Align := alTop;
    ANoteLabel.Top := ATop + 100;
    ANoteLabel.Font.Color := clGrayText;
    ANoteLabel.BorderSpacing.Top := Scale96ToForm(4);
    ANoteLabel.Parent := Box;
  end;

var
  Note: TLabel;
begin
  inherited CreateNew(AOwner);
  Caption := rsComposeTitle;
  BorderStyle := bsSizeable;
  Position := poMainFormCenter;
  Width := Scale96ToForm(DialogWidth);
  Height := Scale96ToForm(DialogHeight);
  { Both columns at their least with their splitters and margins, and
    the preview's least, fit in this. }
  Constraints.MinWidth := Scale96ToForm(Max(760, 4 * Margin + 2 * ColumnMinWidth +
    PreviewMinWidth));
  Constraints.MinHeight := Scale96ToForm(460);
  { Escape closes from the start page too, where Close is not shown. }
  KeyPreview := True;
  OnKeyDown := @FormKeyDown;
  OnResize := @FormResize;

  FIntro := TLabel.Create(Self);
  FIntro.Caption := rsComposeHint;
  FIntro.WordWrap := True;
  FIntro.Align := alTop;
  FIntro.BorderSpacing.Around := Scale96ToForm(Margin);
  FIntro.Parent := Self;

  { Under everything: the note with who commits at its right, then the
    buttons. }
  FBottom := NewPanel(Self, alBottom);
  FBottom.AutoSize := True;
  FBottom.BorderSpacing.Around := Scale96ToForm(Margin);
  Row := NewPanel(FBottom, alTop);
  Row.AutoSize := True;
  Row.Top := 0;
  FWho := TComposeWho.Create(Self);
  FWho.Align := alRight;
  FWho.Hint := rsComposeWhoHint;
  FWho.ShowHint := True;
  FWho.BorderSpacing.Left := Scale96ToForm(Margin);
  FWho.OnClick := @WhoClick;
  FWho.Parent := Row;
  FNote := TLabel.Create(Self);
  FNote.Align := alClient;
  FNote.Parent := Row;
  Row := NewPanel(FBottom, alTop);
  Row.AutoSize := True;
  Row.Top := 1000;
  Row.BorderSpacing.Top := Scale96ToForm(12);
  FPlanButton := NewButton(Row, '', alLeft, 0, @ActionClick);
  FReset := NewButton(Row, rsComposeReset, alLeft, 500, @ResetClick);
  FReset.Hint := rsComposeResetHint;
  FReset.ShowHint := True;
  { The one that goes on, Next and then the commit, on the right on
    macOS, Close on the right elsewhere. Neither is the default button:
    Enter belongs to the message. }
  {$IFDEF DARWIN}
  CloseButton := NewButton(Row, rsClose, alRight, 0, nil);
  FShow := NewButton(Row, rsComposeShow, alRight, 500, @ActionClick);
  FAll := NewButton(Row, rsComposeAll, alRight, 1000, @ActionClick);
  {$ELSE}
  FAll := NewButton(Row, rsComposeAll, alRight, 0, @ActionClick);
  FShow := NewButton(Row, rsComposeShow, alRight, 500, @ActionClick);
  CloseButton := NewButton(Row, rsClose, alRight, 1000, nil);
  {$ENDIF}
  CloseButton.ModalResult := mrCancel;
  CloseButton.Cancel := True;
  FAll.Constraints.MinWidth := Scale96ToForm(110);
  FAll.ShowHint := True;
  FShow.Hint := rsComposeShowHint;
  FShow.ShowHint := True;

  { The start page, in place of the columns while a fresh plan asks
    how to begin: the ways to start in a column in the middle. }
  FStart := NewPanel(Self, alClient);
  FStart.Visible := False;
  Box := TPanel.Create(Self);
  Box.BevelOuter := bvNone;
  Box.Width := Scale96ToForm(StartWidth);
  Box.AutoSize := True;
  Box.Constraints.MinWidth := Box.Width;
  Box.Constraints.MaxWidth := Box.Width;
  Box.AnchorHorizontalCenterTo(FStart);
  Box.AnchorVerticalCenterTo(FStart);
  Box.Parent := FStart;
  with NewHeading(Box, rsComposeStartTitle, 0) do
    Font.Size := 16;
  FStartHand := NewStart(rsComposeStartHand, rsComposeStartHandNote, 1000, Note);
  FStartFiles := NewStart(rsComposeStartFiles, '', 2000, FStartFilesNote);
  FStartAgent := NewStart('', rsComposeStartAgentNote, 3000, Note);
  FStartAgent.Tag := 1;
  Note.Tag := 1;

  { The page that waits for the agent, in place of everything too. }
  FBusy := NewPanel(Self, alClient);
  FBusy.Visible := False;
  Box := TPanel.Create(Self);
  Box.BevelOuter := bvNone;
  Box.Width := Scale96ToForm(StartWidth);
  Box.AutoSize := True;
  Box.Constraints.MinWidth := Box.Width;
  Box.Constraints.MaxWidth := Box.Width;
  Box.AnchorHorizontalCenterTo(FBusy);
  Box.AnchorVerticalCenterTo(FBusy);
  Box.Parent := FBusy;
  FBusyText := TLabel.Create(Self);
  FBusyText.WordWrap := True;
  FBusyText.Alignment := taCenter;
  FBusyText.Align := alTop;
  FBusyText.Top := 0;
  FBusyText.Parent := Box;
  FBusyBar := TProgressBar.Create(Self);
  FBusyBar.Style := pbstMarquee;
  FBusyBar.Align := alTop;
  FBusyBar.Top := 1000;
  FBusyBar.BorderSpacing.Top := Scale96ToForm(14);
  FBusyBar.Parent := Box;
  Row := NewPanel(Box, alTop);
  Row.Top := 2000;
  Row.AutoSize := True;
  Row.BorderSpacing.Top := Scale96ToForm(14);
  FBusyStop := TButton.Create(Self);
  FBusyStop.AutoSize := True;
  FBusyStop.Constraints.MinWidth := Scale96ToForm(90);
  FBusyStop.Caption := rsComposeStop;
  FBusyStop.OnClick := @BusyStopClick;
  FBusyStop.AnchorHorizontalCenterTo(Row);
  FBusyStop.Parent := Row;

  FBody := NewPanel(Self, alClient);

  { The first column: the steps, a commit each and the last where they
    are made, and under them New Commit, which takes the selected
    changes, and the two that move a commit. }
  Side := NewColumn(FBody, SideWidth);
  FSide := Side;
  Side.BorderSpacing.Left := Scale96ToForm(Margin);
  NewHeading(Side, rsComposeCommits, 0);
  Row := NewPanel(Side, alBottom);
  Row.AutoSize := True;
  Row.BorderSpacing.Top := Scale96ToForm(8);
  FNew := NewButton(Row, rsComposeNewButton, alLeft, 0, @NewClick);
  FNew.Hint := rsComposeNewHint;
  FNew.ShowHint := True;
  FDown := NewButton(Row, '↓', alRight, 1000, @UpDownClick);
  FDown.Tag := 1;
  FDown.Hint := rsComposeDown;
  FDown.ShowHint := True;
  FUp := NewButton(Row, '↑', alRight, 500, @UpDownClick);
  FUp.Tag := -1;
  FUp.Hint := rsComposeUp;
  FUp.ShowHint := True;
  FCommits := TComposeRail.Create(Self);
  FCommits.FForm := Self;
  FCommits.Align := alClient;
  FCommits.OnSelect := @CommitsClick;
  FCommits.OnDragOver := @CommitsDragOver;
  FCommits.OnDragDrop := @CommitsDragDrop;
  FCommits.Parent := Side;

  { Beside the steps the last step's summary, in place of a commit's
    two columns while it is selected. }
  FSummary := NewPanel(FBody, alClient);
  FSummary.Visible := False;
  FSummary.BorderSpacing.Right := Scale96ToForm(Margin);
  FSummaryScroll := TScrollBox.Create(Self);
  FSummaryScroll.Align := alClient;
  FSummaryScroll.BorderStyle := bsNone;
  FSummaryScroll.HorzScrollBar.Visible := False;
  FSummaryScroll.VertScrollBar.Tracking := True;
  FSummaryScroll.Parent := FSummary;
  FSummaryText := TLabel.Create(Self);
  FSummaryText.WordWrap := True;
  FSummaryText.Align := alTop;
  FSummaryText.BorderSpacing.Top := Scale96ToForm(22);
  FSummaryText.BorderSpacing.Bottom := Scale96ToForm(Margin);
  FSummaryText.Parent := FSummaryScroll;

  FDetail := NewPanel(FBody, alClient);

  { A commit's first column: its message and its changes. }
  Middle := NewColumn(FDetail, MiddleWidth);
  FMiddle := Middle;
  NewHeading(Middle, rsComposeMessage, 0);
  FMessage := TMemo.Create(Self);
  FMessage.Align := alTop;
  FMessage.Top := 1000;
  FMessage.Height := Scale96ToForm(110);
  FMessage.ScrollBars := ssAutoVertical;
  FMessage.OnChange := @MessageChange;
  FMessage.Parent := Middle;
  Row := NewPanel(Middle, alTop);
  Row.AutoSize := True;
  Row.Top := 2000;
  Row.BorderSpacing.Top := Scale96ToForm(10);
  Row.BorderSpacing.Bottom := Scale96ToForm(4);
  FMove := NewButton(Row, rsComposeMove, alRight, 1000, @MoveClick);
  FChangesLabel := TLabel.Create(Self);
  FChangesLabel.Caption := rsComposeChanges;
  FChangesLabel.Align := alLeft;
  FChangesLabel.Layout := tlCenter;
  FChangesLabel.Font.Style := [fsBold];
  FChangesLabel.Parent := Row;
  FChanges := TListBox.Create(Self);
  FChanges.Align := alClient;
  FChanges.MultiSelect := True;
  FChanges.ExtendedSelect := True;
  FChanges.DragMode := dmAutomatic;
  FChanges.OnClick := @ChangesClick;
  FChanges.Parent := Middle;

  { Its second, which takes the width that is left: the lines of the
    change the list's focus is on, under its name. }
  Main := NewPanel(FDetail, alClient);
  Main.BorderSpacing.Right := Scale96ToForm(Margin);
  FPreviewTitle := NewHeading(Main, ' ', 0);
  FPreview := TATSynEdit.Create(Self);
  FPreview.Align := alClient;
  FPreview.ModeReadOnly := True;
  FPreview.OptCaretVirtual := False;
  FPreview.OptRulerVisible := False;
  FPreview.OptMinimapVisible := False;
  FPreview.OptMicromapVisible := False;
  FPreview.OptUnprintedVisible := False;
  FPreview.OptShowCurLine := False;
  FPreview.OptScrollbarsNew := True;
  FPreview.OptGutterShowFoldAlways := False;
  FPreview.OptNumbersStyle := TATEditorNumbersStyle.All;
  { The band is sized from the numbers shown (UpdatePreviewNumbers), not
    from the count of rows. }
  FPreview.OptNumbersAutosize := False;
  FPreview.OnCalcLineNumber := @PreviewLineNumber;
  FPreview.OnChangeZoom := @PreviewZoom;
  FPreview.OnCalcBookmarkColor := @PreviewBookmarkColor;
  for i in [ATEditorOptions.GutterTagFolding, ATEditorOptions.GutterTagLineStates,
    ATEditorOptions.GutterTagBookmarks] do
  begin
    k := FPreview.Gutter.FindIndexByTag(i);
    if k >= 0 then
      FPreview.Gutter[k].Visible := False;
  end;
  FPreview.TabStop := False;
  FPreview.Parent := Main;
  FAdapter := TATAdapterEControl.Create(Self);
  FAdapter.AddEditor(FPreview);

  FMoveMenu := TPopupMenu.Create(Self);
end;

procedure TComposeForm.DoShow;
begin
  inherited DoShow;
  if FStart.Visible then
    ActiveControl := FStartHand
  else
    ActiveControl := FCommits;
end;

function TComposeForm.Current: integer;
begin
  Result := FCommits.ItemIndex;
  if Result > High(FPlan) then
    Result := -1;
end;

function TComposeForm.CommitRow(AIndex: integer): string;
var
  Subject: string;
begin
  Subject := SubjectOf(AIndex);
  if Subject = '' then
    Subject := rsComposeNoMessage;
  Result := Format(rsComposeRow, [AIndex + 1, Subject]);
end;

function TComposeForm.ChangeRow(const AChange: TGittanChange): string;
begin
  if AChange.Block = 0 then
    Result := AChange.Path
  else
    Result := Format(rsComposeAtLine, [AChange.Path, AChange.Line]);
  if (AChange.Added > 0) or (AChange.Deleted > 0) then
    Result := Result + '   ' + Format(rsComposeCounts, [AChange.Added, AChange.Deleted]);
end;

procedure TComposeForm.FillCommits(ASelect: integer);
begin
  FSummary.Visible := False;
  FDetail.Visible := True;
  FFilling := True;
  try
    FCommits.ItemIndex := EnsureRange(ASelect, -1, High(FPlan));
    FCommits.Invalidate;
    if Current >= 0 then
      FMessage.Text := FPlan[Current].Message
    else
      FMessage.Text := '';
  finally
    FFilling := False;
  end;
  FillChanges;
end;

procedure TComposeForm.FillChanges;
var
  i: integer;
begin
  FFilling := True;
  try
    FChanges.Items.BeginUpdate;
    try
      FChanges.Items.Clear;
      if Current >= 0 then
        for i := 0 to High(FPlan[Current].Changes) do
          FChanges.Items.Add(ChangeRow(FPlan[Current].Changes[i]));
    finally
      FChanges.Items.EndUpdate;
    end;
    if Current >= 0 then
      FChangesLabel.Caption := Format(rsComposeChangesN, [FChanges.Items.Count])
    else
      FChangesLabel.Caption := rsComposeChanges;
    if FChanges.Items.Count > 0 then
    begin
      FChanges.ItemIndex := 0;
      FChanges.Selected[0] := True;
    end;
  finally
    FFilling := False;
  end;
  ChangesClick(nil);
end;

{ The buttons and the note follow the plan and what is selected. }
{ The first commit without a message after AAfter, around to the top;
  -1 when each has one. }
{ Whether the plan's commit AIndex has no message: none at all, or the
  commit template as it came, which the Commit section does not commit
  with either (its MessageBlank), so Commit All would stop at it. }
function TComposeForm.NoMessage(AIndex: integer): boolean;
begin
  Result := (Trim(FPlan[AIndex].Message) = '') or ((Trim(FSetup.Template) <> '') and
    (Trim(AdjustLineBreaks(FPlan[AIndex].Message)) = Trim(AdjustLineBreaks(FSetup.Template))));
end;

{ The subject of the commit AIndex, '' while it has no message. }
function TComposeForm.SubjectOf(AIndex: integer): string;
begin
  if NoMessage(AIndex) then
    Result := ''
  else
    Result := MessageSubject(TrimLeft(FPlan[AIndex].Message));
end;

function TComposeForm.FirstBlank(AAfter: integer): integer;
var
  i, k: integer;
begin
  Result := -1;
  for k := 1 to Length(FPlan) do
  begin
    i := (Max(AAfter, -1) + k) mod Length(FPlan);
    if NoMessage(i) then
      Exit(i);
  end;
end;

{ The buttons and the note follow the plan and what is selected. The
  button that goes on is Next while a commit lacks its message, and
  the commit once each has one. }
procedure TComposeForm.UpdateState;
var
  Blank: integer;
begin
  Blank := FirstBlank(-1);
  FUp.Enabled := Current > 0;
  FDown.Enabled := (Current >= 0) and (Current < High(FPlan));
  FMessage.Enabled := Current >= 0;
  FNew.Enabled := (Current >= 0) and (FChanges.SelCount > 0) and
    (FChanges.SelCount < FChanges.Items.Count);
  FMove.Enabled := (Current >= 0) and (FChanges.SelCount > 0) and
    ((Length(FPlan) > 1) or (FChanges.SelCount < FChanges.Items.Count));
  FReset.Enabled := Length(FPlan) > 1;
  FShow.Enabled := Current >= 0;
  if Length(FPlan) > 1 then
    FAllCaption := Format(rsComposeAllN, [Length(FPlan)])
  else
    FAllCaption := rsComposeOne;
  FAll.Enabled := FPlan <> nil;
  if Blank >= 0 then
  begin
    FAll.Caption := rsComposeNext;
    FAll.Hint := rsComposeNextHint;
  end
  else
  begin
    FAll.Caption := FAllCaption;
    FAll.Hint := '';
  end;
  if Blank >= 0 then
    FNote.Caption := Format(rsComposeNeedsMessage, [Blank + 1])
  else if (Length(FPlan) > 1) and FSetup.Unborn then
    FNote.Caption := Format(rsComposeOrderUnborn, [Length(FPlan)])
  else if Length(FPlan) > 1 then
    FNote.Caption := Format(rsComposeOrder, [Length(FPlan)])
  else
    FNote.Caption := rsComposeOrderOne;
  FCommits.Invalidate;
end;

{ The last step: what will be made, as whom and with which options,
  and what still stands in the way. }
procedure TComposeForm.ShowSummary(AKeepScroll: boolean);
var
  Shown: TStringBuilder;
  i, j, Added, Deleted, Blank: integer;
  Subject, Counted: string;
begin
  FDetail.Visible := False;
  FSummary.Visible := True;
  Shown := TStringBuilder.Create;
  try
    if Length(FPlan) = 1 then
      Shown.Append(rsComposeSummaryOne)
    else
      Shown.Append(Format(rsComposeSummaryN, [Length(FPlan)]));
    Shown.Append(LineEnding).Append(LineEnding);
    for i := 0 to High(FPlan) do
    begin
      Added := 0;
      Deleted := 0;
      for j := 0 to High(FPlan[i].Changes) do
      begin
        Inc(Added, FPlan[i].Changes[j].Added);
        Inc(Deleted, FPlan[i].Changes[j].Deleted);
      end;
      Subject := SubjectOf(i);
      if Subject = '' then
        Subject := rsComposeNoMessage;
      if Length(FPlan[i].Changes) = 1 then
        Counted := rsComposeRailOne
      else
        Counted := Format(rsComposeRailCount, [Length(FPlan[i].Changes)]);
      Shown.Append(Format(rsComposeSummaryRow, [i + 1, Subject, Counted, Added, Deleted]));
      Shown.Append(LineEnding);
    end;
    Shown.Append(LineEnding).Append(FWho.Caption).Append(LineEnding);
    if FSetup.Options <> '' then
      Shown.Append(Format(rsComposeSummaryOptions, [FSetup.Options])).Append(LineEnding);
    Blank := FirstBlank(-1);
    if Blank >= 0 then
      Shown.Append(LineEnding).Append(Format(rsComposeSummaryBlank, [Blank + 1]));
    FSummaryText.Caption := Shown.ToString;
    if not AKeepScroll then
      FSummaryScroll.VertScrollBar.Position := 0;
  finally
    Shown.Free;
  end;
  UpdateState;
end;

{ The start page in place of the columns and the buttons, or these. }
procedure TComposeForm.ShowStart(AShown: boolean);
begin
  FStart.Visible := AShown;
  FBody.Visible := not AShown;
  FBottom.Visible := not AShown;
  FIntro.Visible := not AShown;
  if not AShown and Visible and FCommits.CanFocus then
    FCommits.SetFocus;
end;

{ By hand the plan is shown as it is, one commit of everything; per
  file it is made anew; the agent is asked by the frame. }
procedure TComposeForm.StartClick(Sender: TObject);
var
  All: TGittanChanges;
  i, j: integer;
begin
  if Sender = FStartAgent then
  begin
    AskPlan;
    Exit;
  end;
  if Sender = FStartFiles then
  begin
    All := nil;
    for i := 0 to High(FPlan) do
      for j := 0 to High(FPlan[i].Changes) do
        Insert(FPlan[i].Changes[j], All, Length(All));
    FPlan := OnePerFilePlan(All);
  end;
  ShowStart(False);
  FillCommits(0);
end;

{ The page that waits, or the one the agent was asked from. }
procedure TComposeForm.ShowBusy(AShown: boolean);
begin
  FBusy.Visible := AShown;
  if AShown then
  begin
    FStart.Visible := False;
    FBody.Visible := False;
    FBottom.Visible := False;
    FIntro.Visible := False;
    if Visible and FBusyStop.CanFocus then
      FBusyStop.SetFocus;
  end
  else
    ShowStart(FBusyFromStart);
end;

{ The agent plans while the dialog stays open, the waiting page shown
  in place of the plan it will replace. }
procedure TComposeForm.AskPlan;
begin
  if FPlanning or not Assigned(FSetup.OnPlan) then
    Exit;
  FBusyFromStart := FStart.Visible;
  FPlanning := True;
  { Not asked, with no reason given: the page says so, with Back. }
  if not FSetup.OnPlan(@Planned) then
    Planned(nil, rsComposePlanNotAsked);
  { Answered at once with why it cannot be asked (Planned), which the
    page shows with Back. }
  if FPlanning then
  begin
    FBusyText.Caption := Format(rsComposePlanning, [FSetup.Agent]);
    FBusyBar.Visible := True;
    FBusyStop.Caption := rsComposeStop;
  end;
  ShowBusy(True);
end;

{ The agent's plan takes the place of the one shown; why there is
  none stays on the page until Back. }
procedure TComposeForm.Planned(const APlan: TGittanComposePlan; const AError: string);
var
  i: integer;
begin
  if not FPlanning then
    Exit;
  FPlanning := False;
  if APlan <> nil then
  begin
    FPlan := Copy(APlan);
    for i := 0 to High(FPlan) do
      FPlan[i].Changes := Copy(APlan[i].Changes);
    FBusyFromStart := False;
    ShowBusy(False);
    FillCommits(0);
    Exit;
  end;
  FBusyText.Caption := Trim(Format(rsComposePlanFailed, [FSetup.Agent]) + LineEnding +
    LineEnding + AError);
  FBusyBar.Visible := False;
  FBusyStop.Caption := rsComposeBack;
end;

{ Stop while the agent plans, Back from why it gave nothing. }
procedure TComposeForm.BusyStopClick(Sender: TObject);
begin
  if FPlanning then
  begin
    FPlanning := False;
    if Assigned(FSetup.OnStopPlan) then
      FSetup.OnStopPlan();
  end;
  ShowBusy(False);
end;

{ The width the two columns may take together: what the form has but
  for its margins, the splitters and the preview's least. }
function TComposeForm.ColumnsRoom: integer;
begin
  Result := ClientWidth - Scale96ToForm(4 * Margin + PreviewMinWidth);
end;

{ The columns made narrower, the message's first, when the form is,
  so the preview keeps its width; never under their least. }
procedure TComposeForm.FitColumns;
var
  Room: integer;
begin
  if (FSide = nil) or (FMiddle = nil) then
    Exit;
  Room := ColumnsRoom;
  if FSide.Width + FMiddle.Width <= Room then
    Exit;
  FMiddle.Width := Max(Scale96ToForm(ColumnMinWidth), Room - FSide.Width);
  if FSide.Width + FMiddle.Width > Room then
    FSide.Width := Max(Scale96ToForm(ColumnMinWidth), Room - FMiddle.Width);
end;

procedure TComposeForm.FormResize(Sender: TObject);
begin
  FitColumns;
end;

{ A column is not dragged wider than leaves the preview its least. }
procedure TComposeForm.ColumnCanResize(Sender: TObject; var NewSize: integer;
  var Accept: boolean);
var
  Other: TPanel;
begin
  if TComponent(Sender).Tag = PtrInt(FSide) then
    Other := FMiddle
  else
    Other := FSide;
  if Other = nil then
    Exit;
  NewSize := Max(Scale96ToForm(ColumnMinWidth), Min(NewSize, ColumnsRoom - Other.Width));
end;

procedure TComposeForm.FormKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
begin
  if (Key = VK_ESCAPE) and FBusy.Visible then
  begin
    Key := 0;
    BusyStopClick(nil);
  end
  else if (Key = VK_ESCAPE) and FStart.Visible then
  begin
    Key := 0;
    ModalResult := mrCancel;
  end
  { The summary by the keys too, a page at a time: the arrows, Home
    and End are the steps'. }
  else if (Key in [VK_PRIOR, VK_NEXT]) and (Shift = []) and FSummary.Visible and
    not FStart.Visible and not FBusy.Visible then
  begin
    with FSummaryScroll.VertScrollBar do
      if Key = VK_NEXT then
        Position := Position + Max(FSummaryScroll.ClientHeight - Scale96ToForm(40), 1)
      else
        Position := Position - Max(FSummaryScroll.ClientHeight - Scale96ToForm(40), 1);
    Key := 0;
  end;
end;

procedure TComposeForm.CommitsClick(Sender: TObject);
begin
  if FFilling then
    Exit;
  { The last step is the summary; a commit has its two columns. }
  if FCommits.ItemIndex = Length(FPlan) then
  begin
    ShowSummary;
    Exit;
  end;
  FSummary.Visible := False;
  FDetail.Visible := True;
  FFilling := True;
  try
    if Current >= 0 then
      FMessage.Text := FPlan[Current].Message
    else
      FMessage.Text := '';
  finally
    FFilling := False;
  end;
  FillChanges;
end;

{ The lines of the change the list's focus is on. }
procedure TComposeForm.ChangesClick(Sender: TObject);
var
  i: integer;
begin
  if FFilling then
    Exit;
  i := FChanges.ItemIndex;
  if (Current >= 0) and (i >= 0) and (i <= High(FPlan[Current].Changes)) then
  begin
    FPreviewTitle.Caption := ChangeRow(FPlan[Current].Changes[i]);
    ShowPreview(FPlan[Current].Changes[i]);
  end
  else
  begin
    FPreviewTitle.Caption := ' ';
    ShowPreview(Default(TGittanChange));
  end;
  UpdateState;
end;

{ The preview as the change view shows its text. }
procedure TComposeForm.StylePreview;
begin
  if FLook.Template = nil then
    Exit;
  FPreview.Colors := FLook.Template.Colors;
  FPreview.Font.Assign(FLook.Template.Font);
  FPreview.OptScaleFont := FLook.Template.OptScaleFont;
  FPreview.OptTabSize := FLook.Template.OptTabSize;
  UpdatePreviewNumbers;
end;

{ The number band: room for the widest number shown (two digits at
  least) and the editor's indent on both sides, as the change view sizes
  its own (UpdateNumberWidth in umain.pp); the editor sizes it from the
  count of rows, which says nothing of the numbers. }
procedure TComposeForm.UpdatePreviewNumbers;
var
  C: TCanvas;
  Widest, CharW, i: integer;
begin
  Widest := 2;
  for i := 0 to High(FRowNumbers) do
    Widest := Max(Widest, UTF8Length(FRowNumbers[i]));
  C := MeasureCanvas(FPreview.Font);
  if FPreview.OptScaleFont > 0 then
    C.Font.Size := FPreview.Font.Size * FPreview.OptScaleFont div 100
  else
    C.Font.Size := ATEditorScaleFont(FPreview.Font.Size);
  CharW := Max(1, C.TextWidth(ATEditorOptions.SampleChar));
  FPreview.OptGutterWidthNumbers := Widest * CharW +
    2 * (CharW * FPreview.OptNumbersIndentPercents div 100);
end;

{ Zoomed with the wheel: the digits are wider or narrower. }
procedure TComposeForm.PreviewZoom(Sender: TObject);
begin
  UpdatePreviewNumbers;
end;

{ AChange's lines in the preview: each without its marker and with its
  kind as the background, and the numbers the new file gives them,
  counted back from the N of the "@@ line N @@" line to the block's
  first unchanged line; a deleted line has none. That line itself is
  an empty row between two blocks and no row before the first. }
procedure TComposeForm.ShowPreview(const AChange: TGittanChange);
var
  Lines: TStringList;
  Shown: TStringBuilder;
  Lexer: TecSyntAnalyzer;
  i, k, Number, Rows: integer;
  Line: string;
begin
  Lines := TStringList.Create;
  Shown := TStringBuilder.Create;
  try
    { At LF only, as the lines were cut: a lone CR is inside its line. }
    SplitLf(AChange.Text, Lines);
    if (Lines.Count = 0) and (AChange.Path <> '') then
      Lines.Add(rsComposeNoPreview);
    FRowNumbers := nil;
    FRowKinds := nil;
    SetLength(FRowNumbers, Lines.Count);
    SetLength(FRowKinds, Lines.Count);
    Number := 0;
    Rows := 0;
    for i := 0 to Lines.Count - 1 do
    begin
      Line := Lines[i];
      if (Copy(Line, 1, 8) = '@@ line ') and (Copy(Line, Length(Line) - 2, 3) = ' @@') then
      begin
        Line := Copy(Line, 9, Length(Line) - 11);
        Number := StrToIntDef(Line, 1);
        k := i + 1;
        while (k < Lines.Count) and (Copy(Lines[k], 1, 1) = ' ') do
        begin
          Dec(Number);
          Inc(k);
        end;
        { The numbers say where the first block is; between two blocks
          an empty row stands for the lines left out. }
        if i = 0 then
          Continue;
        FRowKinds[Rows] := bmHeader;
        Line := '';
      end
      else if (Line <> '') and (Line[1] in [' ', '+', '-']) and (Number > 0) then
      begin
        case Line[1] of
          '+': FRowKinds[Rows] := bmAdded;
          '-': FRowKinds[Rows] := bmDeleted;
        end;
        if Line[1] <> '-' then
        begin
          FRowNumbers[Rows] := IntToStr(Number);
          Inc(Number);
        end;
        Delete(Line, 1, 1);
      end;
      if Rows > 0 then
        Shown.Append(#10);
      { The editor breaks a line at a lone CR too, which would put the
        rows after it out of step with their numbers and colors: it is
        shown as the symbol for it. }
      Shown.Append(StringReplace(Line, #13, '␍', [rfReplaceAll]));
      Inc(Rows);
    end;
    SetLength(FRowNumbers, Rows);
    SetLength(FRowKinds, Rows);
    UpdatePreviewNumbers;
    Lexer := nil;
    if (FLook.Lexers <> nil) and (AChange.Path <> '') and (AChange.Text <> '') then
      Lexer := FLook.Lexers.ForFile(AChange.Path, FLook.Root);
    FAdapter.Lexer := nil;
    FPreview.ModeReadOnly := False;
    FPreview.Text := UTF8Decode(Shown.ToString);
    FPreview.ModeReadOnly := True;
    { The new text emptied both bookmark lists, so no row stays colored
      from the block before. }
    for i := 0 to High(FRowKinds) do
      if (FRowKinds[i] <> 0) and (i < FPreview.Strings.Count) then
        FPreview.BookmarkSetForLine_2(i, FRowKinds[i], '', TATBookmarkAutoDelete.DontDelete,
          False, 0);
    FPreview.DoCaretSingle(0, 0);
    FPreview.LineTop := 0;
    FAdapter.Lexer := Lexer;
    if Lexer <> nil then
      FPreview.DoEventChange(0);
    FPreview.Update(True);
  finally
    Shown.Free;
    Lines.Free;
  end;
end;

procedure TComposeForm.PreviewLineNumber(Sender: TObject; ALine: integer; var AText: string;
  var AColor: TColor);
begin
  if (ALine >= 0) and (ALine <= High(FRowNumbers)) then
    AText := FRowNumbers[ALine]
  else
    AText := '';
end;

procedure TComposeForm.PreviewBookmarkColor(Sender: TObject; ABookmarkKind: integer;
  var AColor: TColor);
begin
  case ABookmarkKind of
    bmAdded: AColor := FLook.Added;
    bmDeleted: AColor := FLook.Deleted;
    bmHeader: AColor := FLook.Header;
  end;
end;

{ The message is the plan's as it is typed, and its first line the
  commit's row. }
procedure TComposeForm.MessageChange(Sender: TObject);
var
  i: integer;
begin
  i := Current;
  if FFilling or (i < 0) then
    Exit;
  FPlan[i].Message := FMessage.Text;
  FCommits.Invalidate;
  UpdateState;
end;

procedure TComposeForm.UpDownClick(Sender: TObject);
begin
  if Current >= 0 then
    FillCommits(MoveCommit(FPlan, Current, (Sender as TButton).Tag));
end;

{ The selected changes of the shown commit to the commit ATo, one past
  the last for a new one. The commit they leave stays selected, the one
  they went to when it is gone. }
procedure TComposeForm.MoveSelected(ATo: integer);
var
  From, i, Went: integer;
  Goes: boolean;
begin
  From := Current;
  if (From < 0) or (ATo = From) or (ATo < 0) or (ATo > Length(FPlan)) or
    (FChanges.SelCount = 0) then
    Exit;
  Goes := FChanges.SelCount = Length(FPlan[From].Changes);
  { Every change of a commit into a new one is the same commit. }
  if Goes and (ATo = Length(FPlan)) then
    Exit;
  for i := FChanges.Items.Count - 1 downto 0 do
    if FChanges.Selected[i] then
    begin
      Went := MoveChange(FPlan, From, i, ATo);
      if Went >= 0 then
        ATo := Went;
    end;
  if Goes then
    FillCommits(ATo)
  else
    FillCommits(From);
end;

{ The commits to move to, under the button: the others, then a new
  one. }
procedure TComposeForm.MoveClick(Sender: TObject);
var
  Item: TMenuItem;
  i: integer;
  P: TPoint;
begin
  FMoveMenu.Items.Clear;
  for i := 0 to High(FPlan) do
    if i <> Current then
    begin
      Item := TMenuItem.Create(FMoveMenu);
      Item.Caption := StringReplace(CommitRow(i), '&', '&&', [rfReplaceAll]);
      Item.Tag := i;
      Item.OnClick := @MoveItemClick;
      FMoveMenu.Items.Add(Item);
    end;
  if FChanges.SelCount < FChanges.Items.Count then
  begin
    if FMoveMenu.Items.Count > 0 then
    begin
      Item := TMenuItem.Create(FMoveMenu);
      Item.Caption := '-';
      FMoveMenu.Items.Add(Item);
    end;
    Item := TMenuItem.Create(FMoveMenu);
    Item.Caption := rsComposeNew;
    Item.Tag := Length(FPlan);
    Item.OnClick := @MoveItemClick;
    FMoveMenu.Items.Add(Item);
  end;
  P := FMove.ClientToScreen(Point(0, FMove.Height));
  FMoveMenu.PopUp(P.X, P.Y);
end;

{ The selected changes into a commit of their own, which is shown
  next, its message to be written. }
procedure TComposeForm.NewClick(Sender: TObject);
var
  Before: integer;
begin
  Before := Length(FPlan);
  MoveSelected(Before);
  if Length(FPlan) > Before then
  begin
    FillCommits(High(FPlan));
    if FMessage.CanFocus then
      FMessage.SetFocus;
  end;
end;

procedure TComposeForm.MoveItemClick(Sender: TObject);
begin
  MoveSelected((Sender as TMenuItem).Tag);
end;

procedure TComposeForm.ResetClick(Sender: TObject);
var
  All: TGittanChanges;
  i, j: integer;
  Kept: string;
begin
  if FPlan = nil then
    Exit;
  All := nil;
  for i := 0 to High(FPlan) do
    for j := 0 to High(FPlan[i].Changes) do
      Insert(FPlan[i].Changes[j], All, Length(All));
  Kept := FPlan[0].Message;
  FPlan := OneCommitPlan(All, Kept);
  FillCommits(0);
end;

procedure TComposeForm.ActionClick(Sender: TObject);
begin
  { Next, while a commit lacks its message: to the first one after
    the commit shown, its message to be written. }
  if (Sender = FAll) and (FirstBlank(-1) >= 0) then
  begin
    FillCommits(FirstBlank(Current));
    if FMessage.CanFocus then
      FMessage.SetFocus;
    Exit;
  end;
  if Sender = FPlanButton then
  begin
    AskPlan;
    Exit;
  end;
  if Sender = FAll then
    FAction := cdCommitAll
  else
    FAction := cdShow;
  ModalResult := mrOK;
end;

{ Who commits is changed in the identity dialog, over this one. }
procedure TComposeForm.WhoClick(Sender: TObject);
begin
  if Assigned(FOnWho) then
    FWho.Caption := FOnWho();
  { The summary names who commits. }
  if FSummary.Visible then
    ShowSummary(True);
end;

procedure TComposeForm.CommitsDragOver(Sender, Source: TObject; X, Y: integer;
  State: TDragState; var Accept: boolean);
begin
  Accept := (Source = FChanges) and (Current >= 0) and (FChanges.SelCount > 0);
end;

{ On a commit's row the changes go to it, below the last row to a new
  commit. }
procedure TComposeForm.CommitsDragDrop(Sender, Source: TObject; X, Y: integer);
var
  i: integer;
begin
  if Source <> FChanges then
    Exit;
  i := FCommits.IndexAt(Y);
  if i < 0 then
    i := Length(FPlan);
  MoveSelected(i);
end;

function ComposeCommits(var APlan: TGittanComposePlan; const ASetup: TGittanComposeSetup;
  const ALook: TGittanComposeLook; out AIndex: integer): TGittanComposeAction;
var
  F: TComposeForm;
  Files: TStringArray;
  i, Changes: integer;
begin
  F := TComposeForm.Create(Screen.ActiveForm);
  try
    F.FPlan := Copy(APlan);
    Changes := 0;
    for i := 0 to High(F.FPlan) do
    begin
      F.FPlan[i].Changes := Copy(APlan[i].Changes);
      Inc(Changes, Length(APlan[i].Changes));
    end;
    F.FSetup := ASetup;
    F.FPlanButton.Visible := ASetup.Agent <> '';
    F.FPlanButton.Caption := Format(rsComposePlan, [ASetup.Agent]);
    F.FWho.Caption := ASetup.Who;
    F.FOnWho := ASetup.OnWho;
    F.FLook := ALook;
    F.StylePreview;
    { A fresh plan of several changes first asks how to start: per
      file when there are files to tell apart, the agent when there
      is one. }
    if ASetup.Fresh and (Length(F.FPlan) = 1) and (Changes > 1) then
    begin
      Files := PlanPaths(F.FPlan, 0);
      F.FStartFiles.Visible := Length(Files) > 1;
      F.FStartFilesNote.Visible := Length(Files) > 1;
      F.FStartFilesNote.Caption := Format(rsComposeStartFilesNote, [Length(Files)]);
      F.FStartAgent.Caption := Format(rsComposeStartAgent, [ASetup.Agent]);
      for i := 0 to F.ComponentCount - 1 do
        if (F.Components[i] is TControl) and (F.Components[i].Tag = 1) and
          (TControl(F.Components[i]).Parent = F.FStartHand.Parent) then
          TControl(F.Components[i]).Visible := ASetup.Agent <> '';
      F.ShowStart(True);
    end;
    F.FAction := cdClose;
    if LastWidth > 0 then
    begin
      F.SetBounds(F.Left, F.Top, LastWidth, LastHeight);
      F.FSide.Width := LastSide;
      F.FMiddle.Width := LastMiddle;
      F.FitColumns;
    end;
    F.FillCommits(0);
    if F.ShowModal <> mrOK then
      F.FAction := cdClose;
    { Closed while the agent plans: it is stopped, and the page it
      was asked from is the one the dialog was closed on. }
    if F.FPlanning then
    begin
      F.FPlanning := False;
      if Assigned(ASetup.OnStopPlan) then
        ASetup.OnStopPlan();
    end;
    if F.FBusy.Visible then
      F.FStart.Visible := F.FBusyFromStart;
    LastWidth := F.Width;
    LastHeight := F.Height;
    LastSide := F.FSide.Width;
    LastMiddle := F.FMiddle.Width;
    Result := F.FAction;
    AIndex := F.Current;
    APlan := F.FPlan;
    { Closed at the start page nothing was begun, and the next time
      asks again. }
    if F.FStart.Visible and (Result = cdClose) then
      APlan := nil;
    { A message's blank lines around it are not the commit's. }
    for i := 0 to High(APlan) do
      APlan[i].Message := Trim(StringReplace(APlan[i].Message, #13#10, #10, [rfReplaceAll]));
  finally
    F.Free;
  end;
end;

end.
