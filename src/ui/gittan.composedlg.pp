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
  it; a click on it opens the identity dialog (through the frame,
  AOnWho). The dialog only changes the plan: Commit All, Show in
  Commit Section and the agent's Plan are what it answers with, done
  by the frame. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Forms, Controls, Graphics, StdCtrls, ExtCtrls, Menus, ATSynEdit,
  gittan.lexers, gittan.compose;

type
  {** What the dialog was closed with: nothing more to do, every commit
    to be made, the selected commit to be shown in the Commit section,
    or the agent to be asked for a plan. }
  TGittanComposeAction = (cdClose, cdCommitAll, cdShow, cdPlan);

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

{** Shows APlan and lets the user change it; APlan is as it was left,
  whatever the dialog was closed with. AIndex is the commit selected.
  AAgent names the agent that can plan ('' for none, and no button).
  AWho says who the commits are made as, and AOnWho is asked when it
  is clicked. }
function ComposeCommits(var APlan: TGittanComposePlan; const AAgent, AWho: string;
  AOnWho: TGittanComposeWho; const ALook: TGittanComposeLook;
  out AIndex: integer): TGittanComposeAction;

implementation

uses
  Math, LCLType, LazUTF8, gittan.theme, ec_SyntAnal, ATSynEdit_Adapter_EControl, ATSynEdit_Globals, ATSynEdit_Bookmarks,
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
    FNote, FChangesLabel, FWho, FPreviewTitle: TLabel;
    FOnWho: TGittanComposeWho;
    FMoveMenu: TPopupMenu;
    FSide, FMiddle: TPanel;
    FFilling: boolean;
    function Current: integer;
    function CommitRow(AIndex: integer): string;
    function ChangeRow(const AChange: TGittanChange): string;
    procedure FillCommits(ASelect: integer);
    procedure FillChanges;
    procedure UpdateState;
    procedure StylePreview;
    procedure ShowPreview(const AChange: TGittanChange);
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
    procedure WhoEnter(Sender: TObject);
    procedure WhoLeave(Sender: TObject);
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
  if (Y + FScroll < 0) or (Result > High(FForm.FPlan)) then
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
  FScroll := Max(0, Min(FScroll, Length(FForm.FPlan) * RowHeight - ClientHeight));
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
    VK_END: i := High(FForm.FPlan);
  else
    Exit;
  end;
  Key := 0;
  i := EnsureRange(i, 0, High(FForm.FPlan));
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
  i, j, Y, Mid, X, W, Added, Deleted, LineH: integer;
  Subject, Number, Counted: string;
  Has: boolean;

  { AText cut with an ellipsis to fit AWidth. }
  function Fit(const AText: string; AWidth: integer): string;
  var
    n: integer;
  begin
    Result := AText;
    n := UTF8Length(AText);
    while (n > 1) and (C.TextWidth(Result) > AWidth) do
    begin
      Dec(n);
      Result := UTF8Copy(AText, 1, n) + '…';
    end;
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
  for i := 0 to High(FForm.FPlan) do
  begin
    Y := i * RowHeight - FScroll;
    if (Y + RowHeight < 0) or (Y > ClientHeight) then
      Continue;
    Mid := Y + RowHeight div 2;
    if i = FItemIndex then
    begin
      C.Brush.Color := L.ListSelected;
      C.Pen.Color := L.ListSelected;
      C.RoundRect(Px(4), Y + Px(2), ClientWidth - Px(4), Y + RowHeight - Px(2), Px(8), Px(8));
    end;
    { The line the commits sit on: from the first dot to the last. }
    C.Pen.Color := L.ListLine;
    C.Pen.Width := Px(2);
    if i > 0 then
      C.Line(X, Y, X, Mid);
    if i < High(FForm.FPlan) then
      C.Line(X, Mid, X, Y + RowHeight);
    Subject := MessageSubject(TrimLeft(FForm.FPlan[i].Message));
    Has := Subject <> '';
    if Has then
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
      C.Pen.Color := L.ListDim;
    end;
    C.Pen.Width := Px(1);
    C.Ellipse(X - Px(RailDot), Mid - Px(RailDot), X + Px(RailDot) + 1, Mid + Px(RailDot) + 1);
    C.Brush.Style := bsClear;
    Number := IntToStr(i + 1);
    C.Font.Style := [fsBold];
    if Has then
      C.Font.Color := clWhite
    else
      C.Font.Color := L.ListDim;
    C.TextOut(X - C.TextWidth(Number) div 2, Mid - LineH div 2, Number);
    { The subject over the counts. }
    W := ClientWidth - Px(RailTextX) - Px(10);
    if Has then
      C.Font.Color := L.ListText
    else
    begin
      Subject := rsComposeNoMessage;
      C.Font.Style := [];
      C.Font.Color := L.ListDim;
    end;
    C.TextOut(Px(RailTextX), Mid - LineH - Px(1), Fit(Subject, W));
    C.Font.Style := [];
    Added := 0;
    Deleted := 0;
    for j := 0 to High(FForm.FPlan[i].Changes) do
    begin
      Inc(Added, FForm.FPlan[i].Changes[j].Added);
      Inc(Deleted, FForm.FPlan[i].Changes[j].Deleted);
    end;
    if Length(FForm.FPlan[i].Changes) = 1 then
      Counted := rsComposeRailOne
    else
      Counted := Format(rsComposeRailCount, [Length(FForm.FPlan[i].Changes)]);
    j := Px(RailTextX);
    C.Font.Color := L.ListDim;
    C.TextOut(j, Mid + Px(1), Counted);
    Inc(j, C.TextWidth(Counted) + Px(8));
    C.Font.Color := L.ListAdded;
    C.TextOut(j, Mid + Px(1), '+' + IntToStr(Added));
    Inc(j, C.TextWidth('+' + IntToStr(Added)) + Px(6));
    C.Font.Color := L.ListDeleted;
    C.TextOut(j, Mid + Px(1), '−' + IntToStr(Deleted));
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
  Intro: TLabel;
  Bottom, Row, Side, Middle, Main: TPanel;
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
  function NewColumn(AWidth, ALeft: integer): TPanel;
  var
    Splitter: TSplitter;
  begin
    Result := NewPanel(Self, alLeft);
    Result.Left := ALeft;
    Result.Width := Scale96ToForm(AWidth);
    Result.Constraints.MinWidth := Scale96ToForm(ColumnMinWidth);
    Splitter := TSplitter.Create(Self);
    Splitter.Align := alLeft;
    Splitter.Left := ALeft + Result.Width + 1;
    Splitter.Width := Scale96ToForm(Margin);
    Splitter.ResizeStyle := rsUpdate;
    Splitter.Parent := Self;
  end;

begin
  inherited CreateNew(AOwner);
  Caption := rsComposeTitle;
  BorderStyle := bsSizeable;
  Position := poMainFormCenter;
  Width := Scale96ToForm(DialogWidth);
  Height := Scale96ToForm(DialogHeight);
  Constraints.MinWidth := Scale96ToForm(760);
  Constraints.MinHeight := Scale96ToForm(460);

  Intro := TLabel.Create(Self);
  Intro.Caption := rsComposeHint;
  Intro.WordWrap := True;
  Intro.Align := alTop;
  Intro.BorderSpacing.Around := Scale96ToForm(Margin);
  Intro.Parent := Self;

  { Under everything: the note with who commits at its right, then the
    buttons. }
  Bottom := NewPanel(Self, alBottom);
  Bottom.AutoSize := True;
  Bottom.BorderSpacing.Around := Scale96ToForm(Margin);
  Row := NewPanel(Bottom, alTop);
  Row.AutoSize := True;
  Row.Top := 0;
  FWho := TLabel.Create(Self);
  FWho.Align := alRight;
  FWho.Font.Color := clGrayText;
  FWho.Cursor := crHandPoint;
  FWho.Hint := rsComposeWhoHint;
  FWho.ShowHint := True;
  FWho.BorderSpacing.Left := Scale96ToForm(Margin);
  FWho.OnClick := @WhoClick;
  FWho.OnMouseEnter := @WhoEnter;
  FWho.OnMouseLeave := @WhoLeave;
  FWho.Parent := Row;
  FNote := TLabel.Create(Self);
  FNote.Align := alClient;
  FNote.Parent := Row;
  Row := NewPanel(Bottom, alTop);
  Row.AutoSize := True;
  Row.Top := 1000;
  Row.BorderSpacing.Top := Scale96ToForm(12);
  FPlanButton := NewButton(Row, '', alLeft, 0, @ActionClick);
  FReset := NewButton(Row, rsComposeReset, alLeft, 500, @ResetClick);
  FReset.Hint := rsComposeResetHint;
  FReset.ShowHint := True;
  { The one that commits on the right on macOS, Close on the right
    elsewhere. Neither is the default button: Enter belongs to the
    message. }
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
  FShow.Hint := rsComposeShowHint;
  FShow.ShowHint := True;

  { The first column: the commits, and under them New Commit, which
    takes the selected changes, and the two that move a commit. }
  Side := NewColumn(SideWidth, 0);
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

  { The second: the selected commit's message and its changes. }
  Middle := NewColumn(MiddleWidth, 2000);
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

  { The third, which takes the width that is left: the lines of the
    change the list's focus is on, under its name. }
  Main := NewPanel(Self, alClient);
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
  FPreview.OnCalcLineNumber := @PreviewLineNumber;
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
  Subject := MessageSubject(TrimLeft(FPlan[AIndex].Message));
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
procedure TComposeForm.UpdateState;
var
  i, Blank: integer;
begin
  Blank := -1;
  for i := High(FPlan) downto 0 do
    if Trim(FPlan[i].Message) = '' then
      Blank := i;
  FUp.Enabled := Current > 0;
  FDown.Enabled := (Current >= 0) and (Current < High(FPlan));
  FMessage.Enabled := Current >= 0;
  FNew.Enabled := (Current >= 0) and (FChanges.SelCount > 0) and
    (FChanges.SelCount < FChanges.Items.Count);
  FMove.Enabled := (Current >= 0) and (FChanges.SelCount > 0) and
    ((Length(FPlan) > 1) or (FChanges.SelCount < FChanges.Items.Count));
  FReset.Enabled := Length(FPlan) > 1;
  FShow.Enabled := Current >= 0;
  FAll.Enabled := (FPlan <> nil) and (Blank < 0);
  if Length(FPlan) > 1 then
    FAll.Caption := Format(rsComposeAllN, [Length(FPlan)])
  else
    FAll.Caption := rsComposeOne;
  if Blank >= 0 then
    FNote.Caption := Format(rsComposeNeedsMessage, [Blank + 1])
  else if Length(FPlan) > 1 then
    FNote.Caption := Format(rsComposeOrder, [Length(FPlan)])
  else
    FNote.Caption := rsComposeOrderOne;
end;

procedure TComposeForm.CommitsClick(Sender: TObject);
begin
  if FFilling then
    Exit;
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
    Lines.Text := AChange.Text;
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
      Shown.Append(Line);
      Inc(Rows);
    end;
    SetLength(FRowNumbers, Rows);
    SetLength(FRowKinds, Rows);
    Lexer := nil;
    if (FLook.Lexers <> nil) and (AChange.Path <> '') and (AChange.Text <> '') then
      Lexer := FLook.Lexers.ForFile(AChange.Path, FLook.Root);
    FAdapter.Lexer := nil;
    FPreview.ModeReadOnly := False;
    FPreview.Text := UTF8Decode(Shown.ToString);
    FPreview.ModeReadOnly := True;
    FPreview.BookmarkDeleteAll;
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
  if Sender = FAll then
    FAction := cdCommitAll
  else if Sender = FShow then
    FAction := cdShow
  else
    FAction := cdPlan;
  ModalResult := mrOK;
end;

{ Who commits is changed in the identity dialog, over this one. }
procedure TComposeForm.WhoClick(Sender: TObject);
begin
  if Assigned(FOnWho) then
    FWho.Caption := FOnWho();
end;

procedure TComposeForm.WhoEnter(Sender: TObject);
begin
  FWho.Font.Style := [fsUnderline];
end;

procedure TComposeForm.WhoLeave(Sender: TObject);
begin
  FWho.Font.Style := [];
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

function ComposeCommits(var APlan: TGittanComposePlan; const AAgent, AWho: string;
  AOnWho: TGittanComposeWho; const ALook: TGittanComposeLook;
  out AIndex: integer): TGittanComposeAction;
var
  F: TComposeForm;
  i: integer;
begin
  F := TComposeForm.Create(Screen.ActiveForm);
  try
    F.FPlan := Copy(APlan);
    for i := 0 to High(F.FPlan) do
      F.FPlan[i].Changes := Copy(APlan[i].Changes);
    F.FPlanButton.Visible := AAgent <> '';
    F.FPlanButton.Caption := Format(rsComposePlan, [AAgent]);
    F.FWho.Caption := AWho;
    F.FOnWho := AOnWho;
    F.FLook := ALook;
    F.StylePreview;
    F.FAction := cdClose;
    if LastWidth > 0 then
    begin
      F.SetBounds(F.Left, F.Top, LastWidth, LastHeight);
      F.FSide.Width := LastSide;
      F.FMiddle.Width := LastMiddle;
    end;
    F.FillCommits(0);
    if F.ShowModal <> mrOK then
      F.FAction := cdClose;
    LastWidth := F.Width;
    LastHeight := F.Height;
    LastSide := F.FSide.Width;
    LastMiddle := F.FMiddle.Width;
    Result := F.FAction;
    AIndex := F.Current;
    APlan := F.FPlan;
    { A message's blank lines around it are not the commit's. }
    for i := 0 to High(APlan) do
      APlan[i].Message := Trim(StringReplace(APlan[i].Message, #13#10, #10, [rfReplaceAll]));
  finally
    F.Free;
  end;
end;

end.
