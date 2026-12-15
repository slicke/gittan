unit gittan.popuplist;

{** A popup list: a panel that drops down from whatever was clicked and
  offers a choice from a list. Made for the branch under the repository
  name in the summary; any other choice from a list can use it.

  The items are added in order, with headers between groups; one of
  them may be Checked, the current choice, shown with a check mark.
  Popup shows the panel under a rectangle given in screen coordinates
  (above it when there is more room there), focused, with a filter
  field on top when the list is long; PopupCentered shows it wider,
  across the middle of the parent near its top, always with the field,
  as a command palette. The filter keeps the items whose caption has
  every word of it, in any order. Up and Down move in it, Enter or
  a click picks: OnPick comes with the index Add gave the item. A right
  click or the Menu key on an item raises OnContext instead, with the
  item and where to show a menu for it; the list stays open. Escape,
  a click outside the panel or the application going to the background
  closes it; OnClose comes whenever it hides, after OnPick.

  The panel is a child of the form it pops up in, placed over whatever
  the form shows, instead of a window of its own, which the widgetsets
  place and focus differently. It paints itself in the editor's colors;
  the filter field is a native TEdit so typing works as the desktop
  expects, and the rows sit in a TScrollBox for native scrolling. A
  click outside is seen through the application's user input hook,
  which every widgetset calls before a mouse press is delivered. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, StdCtrls, Forms, LCLType,
  gittan.popuphook;

type
  TGittanPopupPickEvent = procedure(Sender: TObject; AIndex: integer) of object;
  TGittanPopupContextEvent = procedure(Sender: TObject; AIndex: integer;
    const AScreenPos: TPoint) of object;

  TGittanPopupItem = record
    Caption, Detail: string;
    { What SetExtra gave: a line about the item, and words it is found
      by. }
    Note, Keywords: string;
    Header, Checked: boolean;
    Tag: PtrInt;
  end;

  TGittanPopupList = class;

  { TGittanPopupRows }

  {** The rows of the list, inside the scroll box: painting and the
    mouse are the list's, it only forwards them. }
  TGittanPopupRows = class(TCustomControl)
  private
    FList: TGittanPopupList;
  protected
    procedure Paint; override;
    procedure MouseMove(Shift: TShiftState; X, Y: integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
      override;
    procedure KeyDown(var Key: word; Shift: TShiftState); override;
  end;

  { TGittanPopupList }

  TGittanPopupList = class(TCustomControl)
  private
    FEdit: TEdit;
    FBox: TScrollBox;
    FRows: TGittanPopupRows;
    FItems: array of TGittanPopupItem;
    { The index in FItems of every row shown: the items that match the
      filter, every one of them while there is none. }
    FShown: TIntegerDynArray;
    { The row (an index into FShown) that is highlighted and that Enter
      picks; -1 for none. }
    FCurrent: integer;
    FAnchor: TRect;
    FAbove, FFilterVisible, FCentered: boolean;
    FHook: TGittanPopupHook;
    FBack, FText, FDim, FHover, FLine, FAccent: TColor;
    FFilterHint: string;
    FOnPick: TGittanPopupPickEvent;
    FOnContext: TGittanPopupContextEvent;
    FOnClose: TNotifyEvent;
    procedure Context(const AScreenPos: TPoint);
    function Pickable: integer;
    function ContentWidth: integer;
    procedure Fill;
    procedure Present;
    procedure Layout;
    procedure Arrange;
    function RowAt(Y: integer): integer;
    procedure SetCurrent(AValue: integer);
    procedure Step(ADelta: integer);
    procedure ScrollIntoView;
    procedure PaintRows(ACanvas: TCanvas);
    procedure Dismiss;
    procedure Pick;
    procedure EditChange(Sender: TObject);
    procedure EditKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    procedure KeyInput(var Key: word);
  protected
    procedure Paint; override;
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    {** Forgets the items. }
    procedure Clear;
    {** Adds an item and returns its index, the one OnPick reports.
      ADetail is shown dimmed on the right; AChecked marks it as the
      current choice; ATag is the caller's, for TagOf. }
    function Add(const ACaption: string; const ADetail: string = '';
      AChecked: boolean = False; ATag: PtrInt = 0): integer;
    {** Gives the item at AIndex a note, a few words about it shown
      dimmed after its caption where the row has room, and keywords,
      which are not shown. The filter looks in both as it does in the
      caption, so an item is found by a word its caption lacks. }
    procedure SetExtra(AIndex: integer; const ANote, AKeywords: string);
    {** The tag the item at AIndex was added with, -1 for a header or an
      index out of range. }
    function TagOf(AIndex: integer): PtrInt;
    {** Adds a header, the dimmed name of the group of items that
      follow. It cannot be picked. An empty caption is a divider line. }
    procedure AddHeader(const ACaption: string);
    {** Shows the list under AAnchor, a rectangle in screen coordinates
      (the control or the text that was clicked), aligned with its left
      edge, kept within the parent; above it when there is more room
      there. An anchor of no width is a point the list is centered
      under (a list a menu item drops, from the top of the parent). The
      focus goes to the filter field, or to the rows. }
    procedure Popup(const AAnchor: TRect);
    {** Shows the list centered in the parent, ATop pixels from its
      top, CenteredWidth wide (less in a narrow parent), with the
      filter field focused however few items it has. }
    procedure PopupCentered(ATop: integer);
    {** Hides the list without a pick. }
    procedure Close;
    {** A control beside the list whose presses leave it open. }
    procedure AddKeeper(AControl: TControl);
    {** The colors: the background, the text, the dim text (headers,
      details), the highlighted row, the border and the divider, and the
      check mark of the current choice. }
    procedure SetColors(ABack, AText, ADim, AHover, ALine, AAccent: TColor);
    {** The hint of the filter field, which is shown when the list has
      more than a few items. }
    property FilterHint: string read FFilterHint write FFilterHint;
    property OnPick: TGittanPopupPickEvent read FOnPick write FOnPick;
    property OnContext: TGittanPopupContextEvent read FOnContext write FOnContext;
    property OnClose: TNotifyEvent read FOnClose write FOnClose;
  end;

implementation

uses
  Math, LCLIntf, gittan.textfit, gittan.theme;

resourcestring
  rsNoMatches = 'No matches';
  rsFilterHint = 'Filter';

const
  RowHeight = 26;
  { The most rows shown at once; the rest scroll. }
  MaxVisibleRows = 12;
  { The list gets a filter field when it has more pickable items than
    this. }
  FilterOver = 8;
  Pad = 12;
  Gap = 10;
  { The distance from the anchor. }
  Offset = 4;
  Border = 1;
  CheckWidth = 20;
  { The share of a row, in percent, a caption keeps when it and its
    detail do not both fit: the detail is cut first, down to the rest. }
  CaptionShare = 55;
  MinWidth = 220;
  MaxWidth = 440;
  { The least room after a caption that its note is shown in. }
  MinNoteWidth = 80;
  { The width of a list PopupCentered shows. }
  CenteredWidth = 600;
  { Room left of the text for the scroll bar, which overlays on macOS
    and takes space elsewhere. }
  ScrollRoom = 16;

{ TGittanPopupRows }

procedure TGittanPopupRows.Paint;
begin
  FList.PaintRows(Canvas);
end;

procedure TGittanPopupRows.MouseMove(Shift: TShiftState; X, Y: integer);
var
  Row: integer;
begin
  inherited MouseMove(Shift, X, Y);
  Row := FList.RowAt(Y);
  if Row >= 0 then
    FList.SetCurrent(Row);
end;

procedure TGittanPopupRows.MouseUp(Button: TMouseButton; Shift: TShiftState;
  X, Y: integer);
var
  Row: integer;
begin
  inherited MouseUp(Button, Shift, X, Y);
  Row := FList.RowAt(Y);
  if (Button = mbLeft) and (Row >= 0) then
  begin
    FList.SetCurrent(Row);
    FList.Pick;
  end
  else if (Button = mbRight) and (Row >= 0) then
  begin
    FList.SetCurrent(Row);
    FList.Context(ClientToScreen(Point(X, Y)));
  end;
end;

procedure TGittanPopupRows.KeyDown(var Key: word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  FList.KeyInput(Key);
end;

{ TGittanPopupList }

constructor TGittanPopupList.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FHook := TGittanPopupHook.Create(Self, @Close, True);
  ControlStyle := ControlStyle + [csOpaque];
  Visible := False;
  FCurrent := -1;
  FFilterHint := rsFilterHint;
  FEdit := TEdit.Create(Self);
  FEdit.Parent := Self;
  FEdit.OnChange := @EditChange;
  FEdit.OnKeyDown := @EditKeyDown;
  FBox := TScrollBox.Create(Self);
  FBox.Parent := Self;
  FBox.BorderStyle := bsNone;
  FBox.HorzScrollBar.Visible := False;
  FRows := TGittanPopupRows.Create(Self);
  FRows.FList := Self;
  FRows.Parent := FBox;
  FRows.Align := alTop;
  FRows.ControlStyle := FRows.ControlStyle + [csOpaque];
  FRows.TabStop := True;
  SetColors(clWindow, clWindowText, clGrayText, clBtnFace, clBtnShadow, clHighlight);
end;

destructor TGittanPopupList.Destroy;
begin
  FHook.Hook(False);
  inherited Destroy;
end;

procedure TGittanPopupList.Clear;
begin
  FItems := nil;
  FShown := nil;
  FCurrent := -1;
end;

function TGittanPopupList.Add(const ACaption: string; const ADetail: string;
  AChecked: boolean; ATag: PtrInt): integer;
begin
  Result := Length(FItems);
  SetLength(FItems, Result + 1);
  FItems[Result].Caption := ACaption;
  FItems[Result].Detail := ADetail;
  FItems[Result].Note := '';
  FItems[Result].Keywords := '';
  FItems[Result].Header := False;
  FItems[Result].Checked := AChecked;
  FItems[Result].Tag := ATag;
end;

procedure TGittanPopupList.SetExtra(AIndex: integer; const ANote, AKeywords: string);
begin
  if (AIndex < 0) or (AIndex > High(FItems)) or FItems[AIndex].Header then
    Exit;
  FItems[AIndex].Note := ANote;
  FItems[AIndex].Keywords := AKeywords;
end;

function TGittanPopupList.TagOf(AIndex: integer): PtrInt;
begin
  if (AIndex < 0) or (AIndex > High(FItems)) or FItems[AIndex].Header then
    Result := -1
  else
    Result := FItems[AIndex].Tag;
end;

procedure TGittanPopupList.AddHeader(const ACaption: string);
begin
  Add(ACaption);
  FItems[High(FItems)].Header := True;
end;

procedure TGittanPopupList.SetColors(ABack, AText, ADim, AHover, ALine,
  AAccent: TColor);
begin
  FBack := ABack;
  FText := AText;
  FDim := ADim;
  FHover := AHover;
  FLine := ALine;
  FAccent := AAccent;
  Color := ABack;
  FBox.Color := ABack;
  FRows.Color := ABack;
  Invalidate;
  FRows.Invalidate;
end;

function TGittanPopupList.Pickable: integer;
var
  i: integer;
begin
  Result := 0;
  for i := 0 to High(FItems) do
    if not FItems[i].Header then
      Inc(Result);
end;

{ The width the widest item needs, within MinWidth..MaxWidth and the
  parent. Measured on a bitmap: the panel may have no handle yet. }
function TGittanPopupList.ContentWidth: integer;
var
  C: TCanvas;
  i, W: integer;
begin
  Result := Px(MinWidth);
  C := MeasureCanvas(Font);
  for i := 0 to High(FItems) do
  begin
    W := 2 * (Border + Px(Pad)) + Px(CheckWidth) + Px(ScrollRoom) + C.TextWidth(FItems[i].Caption);
    if FItems[i].Detail <> '' then
      Inc(W, Px(Gap) + C.TextWidth(FItems[i].Detail));
    Result := Max(Result, W);
  end;
  if FCentered then
    Result := Px(CenteredWidth)
  else
    Result := Min(Result, Px(MaxWidth));
  if Parent <> nil then
    Result := Min(Result, Parent.ClientWidth - 2 * Px(Pad));
end;

{ Whether ACaption has every word of AFilter (in lower case) somewhere
  in it, ignoring case. }
function MatchesWords(const ACaption, AFilter: string): boolean;
var
  Words: TStringArray;
  Text, W: string;
begin
  Text := LowerCase(ACaption);
  Words := AFilter.Split([' ', #9], TStringSplitOptions.ExcludeEmpty);
  for W in Words do
    if Pos(W, Text) = 0 then
      Exit(False);
  Result := True;
end;

{ The rows that match the filter (every word of it in the caption, the
  note or the keywords, ignoring case); the headers are left out while
  there is a filter, since their groups are broken up. The current row
  is the checked item when it is shown, else the first pickable one; in
  a list PopupCentered shows, where several may be checked, always the
  first. }
procedure TGittanPopupList.Fill;
var
  Filter: string;
  i, Count: integer;
begin
  if FFilterVisible then
    Filter := LowerCase(Trim(FEdit.Text))
  else
    Filter := '';
  SetLength(FShown, Length(FItems));
  Count := 0;
  FCurrent := -1;
  for i := 0 to High(FItems) do
  begin
    if Filter <> '' then
    begin
      if FItems[i].Header or not MatchesWords(FItems[i].Caption + ' ' +
        FItems[i].Note + ' ' + FItems[i].Keywords, Filter) then
        Continue;
    end;
    FShown[Count] := i;
    if not FItems[i].Header then
      if (FCurrent < 0) or (FItems[i].Checked and not FCentered) then
        FCurrent := Count;
    Inc(Count);
  end;
  SetLength(FShown, Count);
  Layout;
  FRows.Invalidate;
  ScrollIntoView;
end;

{ The panel's size from its rows (at most MaxVisibleRows of them), and
  its place against the anchor. }
procedure TGittanPopupList.Layout;
var
  Rows, ListTop, H: integer;
begin
  Rows := Max(1, Min(Length(FShown), MaxVisibleRows));
  if FFilterVisible then
    ListTop := Border + Px(Pad) div 2 + FEdit.Height + Px(Pad) div 2 + 1
  else
    ListTop := Border + Px(Pad) div 2;
  H := ListTop + Rows * Px(RowHeight) + Px(Pad) div 2 + Border;
  if Parent <> nil then
  begin
    if FAbove then
      Top := Max(0, FAnchor.Top - Px(Offset) - H)
    else
      Top := Min(FAnchor.Bottom + Px(Offset), Max(0, Parent.ClientHeight - H));
  end;
  Height := H;
  Arrange;
end;

{ The field across the top when it is shown, the scroll box under it
  with the rows at their full height inside. }
procedure TGittanPopupList.Arrange;
var
  ListTop: integer;
begin
  if (FEdit = nil) or (FBox = nil) or (FRows = nil) then
    Exit;
  FEdit.Visible := FFilterVisible;
  if FFilterVisible then
  begin
    FEdit.SetBounds(Border + Px(Pad), Border + Px(Pad) div 2, Width - 2 * (Border + Px(Pad)),
      FEdit.Height);
    ListTop := FEdit.Top + FEdit.Height + Px(Pad) div 2 + 1;
  end
  else
    ListTop := Border + Px(Pad) div 2;
  FBox.SetBounds(Border, ListTop, Width - 2 * Border,
    Max(Px(RowHeight), Height - ListTop - Px(Pad) div 2 - Border));
  FRows.Height := Max(1, Length(FShown)) * Px(RowHeight);
end;

procedure TGittanPopupList.Resize;
begin
  inherited Resize;
  Arrange;
end;

procedure TGittanPopupList.Popup(const AAnchor: TRect);
var
  W, RoomBelow, RoomAbove: integer;
begin
  if Parent = nil then
    Exit;
  Dismiss;
  FCentered := False;
  FAnchor.TopLeft := Parent.ScreenToClient(AAnchor.TopLeft);
  FAnchor.BottomRight := Parent.ScreenToClient(AAnchor.BottomRight);
  FFilterVisible := Pickable > FilterOver;
  FEdit.Text := '';
  FEdit.TextHint := FFilterHint;
  W := ContentWidth;
  Width := W;
  if FAnchor.Right = FAnchor.Left then
    Left := Max(0, Min(FAnchor.Left - W div 2, Parent.ClientWidth - W))
  else
    Left := Max(0, Min(FAnchor.Left, Parent.ClientWidth - W));
  RoomBelow := Parent.ClientHeight - FAnchor.Bottom - Px(Offset);
  RoomAbove := FAnchor.Top - Px(Offset);
  FAbove := False;
  Fill;
  FAbove := (Height > RoomBelow) and (RoomAbove > RoomBelow);
  if FAbove then
    Layout;
  Present;
end;

procedure TGittanPopupList.AddKeeper(AControl: TControl);
begin
  FHook.AddKeeper(AControl);
end;

procedure TGittanPopupList.PopupCentered(ATop: integer);
var
  W: integer;
begin
  if Parent = nil then
    Exit;
  Dismiss;
  FCentered := True;
  FFilterVisible := True;
  FEdit.Text := '';
  FEdit.TextHint := FFilterHint;
  W := ContentWidth;
  Width := W;
  Left := Max(0, (Parent.ClientWidth - W) div 2);
  FAnchor := Rect(Left, ATop - Px(Offset), Left + W, ATop - Px(Offset));
  FAbove := False;
  Fill;
  Present;
end;

{ Shows the panel placed by Fill, focused, and starts watching for a
  click outside it. }
procedure TGittanPopupList.Present;
begin
  FHook.SaveFocus;
  Visible := True;
  BringToFront;
  if FFilterVisible then
  begin
    if FEdit.CanFocus then
      FEdit.SetFocus;
  end
  else if FRows.CanFocus then
    FRows.SetFocus;
  FHook.Hook(True);
end;

procedure TGittanPopupList.Dismiss;
begin
  if not Visible then
    Exit;
  FHook.Hook(False);
  Visible := False;
  FHook.RestoreFocus;
end;

procedure TGittanPopupList.Close;
begin
  if not Visible then
    Exit;
  Dismiss;
  if Assigned(FOnClose) then
    FOnClose(Self);
end;

procedure TGittanPopupList.Context(const AScreenPos: TPoint);
begin
  if (FCurrent < 0) or (FCurrent > High(FShown)) or FItems[FShown[FCurrent]].Header then
    Exit;
  if Assigned(FOnContext) then
    FOnContext(Self, FShown[FCurrent], AScreenPos);
end;

procedure TGittanPopupList.Pick;
var
  Index: integer;
begin
  if (FCurrent < 0) or (FCurrent > High(FShown)) then
    Exit;
  Index := FShown[FCurrent];
  if FItems[Index].Header then
    Exit;
  Dismiss;
  if Assigned(FOnPick) then
    FOnPick(Self, Index);
  if Assigned(FOnClose) then
    FOnClose(Self);
end;

function TGittanPopupList.RowAt(Y: integer): integer;
begin
  Result := -1;
  if Y < 0 then
    Exit;
  Result := Y div Px(RowHeight);
  if (Result > High(FShown)) or FItems[FShown[Result]].Header then
    Result := -1;
end;

procedure TGittanPopupList.SetCurrent(AValue: integer);
begin
  if FCurrent = AValue then
    Exit;
  FCurrent := AValue;
  FRows.Invalidate;
end;

{ Moves the current row ADelta rows, skipping headers, within the list. }
procedure TGittanPopupList.Step(ADelta: integer);
var
  Row: integer;
begin
  Row := FCurrent;
  repeat
    Inc(Row, ADelta);
    if (Row < 0) or (Row > High(FShown)) then
      Exit;
  until not FItems[FShown[Row]].Header;
  SetCurrent(Row);
  ScrollIntoView;
end;

procedure TGittanPopupList.ScrollIntoView;
var
  RowTop, Pos: integer;
begin
  if FCurrent < 0 then
    Exit;
  RowTop := FCurrent * Px(RowHeight);
  Pos := FBox.VertScrollBar.Position;
  if RowTop < Pos then
    FBox.VertScrollBar.Position := RowTop
  else if RowTop + Px(RowHeight) > Pos + FBox.ClientHeight then
    FBox.VertScrollBar.Position := RowTop + Px(RowHeight) - FBox.ClientHeight;
end;

procedure TGittanPopupList.EditChange(Sender: TObject);
begin
  if Visible then
    Fill;
end;

procedure TGittanPopupList.EditKeyDown(Sender: TObject; var Key: word;
  Shift: TShiftState);
begin
  KeyInput(Key);
end;

{ Up and Down move, Enter picks, Escape closes, Tab stays put: the
  handled keys are cleared so the field does not act on them. }
procedure TGittanPopupList.KeyInput(var Key: word);
begin
  case Key of
    VK_UP: Step(-1);
    VK_DOWN: Step(1);
    VK_RETURN: Pick;
    VK_ESCAPE: Close;
    VK_APPS:
      if FCurrent >= 0 then
        Context(FRows.ClientToScreen(Point(FRows.ClientWidth div 3,
          (FCurrent + 1) * Px(RowHeight))));
    VK_TAB: ;
    else
      Exit;
  end;
  Key := 0;
end;

{ The border around the panel and the divider under the field. }
procedure TGittanPopupList.Paint;
begin
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := FBack;
  Canvas.FillRect(ClientRect);
  Canvas.Pen.Color := FLine;
  Canvas.Brush.Style := bsClear;
  Canvas.Rectangle(0, 0, Width, Height);
  if FFilterVisible then
    Canvas.Line(Border, FBox.Top - 1, Width - Border, FBox.Top - 1);
end;

{ Each row: the highlight behind the current one, the check mark of
  the checked item, the caption (dim for a header, which sits at the
  left margin where the check marks go) and the detail dimmed on the
  right. When the two do not fit, the detail is cut first, until the
  caption has CaptionShare of the row (a tag's name before its commit's
  subject); then both lose their end. The note comes dimmed after a
  caption shown whole, cut to the room left before the detail, and is
  left out when that room is less than MinNoteWidth. }
procedure TGittanPopupList.PaintRows(ACanvas: TCanvas);
var
  i, X, Y, TextY, LineHeight, Room, Avail, CaptionWidth, DetailWidth, CenterY,
    NoteRoom: integer;
  Item: TGittanPopupItem;
  Shown, Detail: string;
begin
  ACanvas.Brush.Style := bsSolid;
  ACanvas.Brush.Color := FBack;
  ACanvas.FillRect(FRows.ClientRect);
  ACanvas.Font := Font;
  LineHeight := ACanvas.TextHeight('Xg');
  ACanvas.Brush.Style := bsClear;
  if Length(FShown) = 0 then
  begin
    ACanvas.Font.Color := FDim;
    ACanvas.TextOut(Px(Pad) + Px(CheckWidth), (Px(RowHeight) - LineHeight) div 2, rsNoMatches);
    Exit;
  end;
  for i := 0 to High(FShown) do
  begin
    Item := FItems[FShown[i]];
    Y := i * Px(RowHeight);
    TextY := Y + (Px(RowHeight) - LineHeight) div 2;
    CenterY := Y + Px(RowHeight) div 2;
    if (i = FCurrent) and not Item.Header then
    begin
      ACanvas.Pen.Style := psClear;
      ACanvas.Brush.Style := bsSolid;
      ACanvas.Brush.Color := FHover;
      ACanvas.RoundRect(Px(Pad) div 2, Y + 1, FRows.Width - Px(Pad) div 2, Y + Px(RowHeight) - 1, Px(8), Px(8));
      ACanvas.Pen.Style := psSolid;
      ACanvas.Brush.Style := bsClear;
    end;
    if Item.Checked and not Item.Header then
    begin
      ACanvas.Pen.Color := FAccent;
      ACanvas.Pen.Width := Px(2);
      X := Px(Pad) + Px(2);
      ACanvas.Polyline([Point(X, CenterY), Point(X + Px(4), CenterY + Px(4)),
        Point(X + Px(11), CenterY - Px(4))]);
      ACanvas.Pen.Width := 1;
    end;
    if Item.Header and (Item.Caption = '') then
    begin
      ACanvas.Pen.Color := FLine;
      ACanvas.Line(Px(Pad), CenterY, FRows.Width - Px(Pad), CenterY);
      Continue;
    end;
    if Item.Header then
    begin
      X := Px(Pad);
      ACanvas.Font.Color := FDim;
    end
    else
    begin
      X := Px(Pad) + Px(CheckWidth);
      ACanvas.Font.Color := FText;
    end;
    Avail := FRows.Width - Px(Pad) - X;
    Room := Avail;
    Detail := '';
    if Item.Detail <> '' then
    begin
      CaptionWidth := ACanvas.TextWidth(Item.Caption);
      DetailWidth := ACanvas.TextWidth(Item.Detail) + Px(Gap);
      if CaptionWidth + DetailWidth <= Avail then
        Room := Avail - DetailWidth
      else
        Room := Max(Avail - DetailWidth, Min(CaptionWidth, Avail * CaptionShare div 100));
      Detail := FitTextRight(ACanvas, Item.Detail, Max(0, Avail - Room - Px(Gap)));
    end;
    Shown := FitTextRight(ACanvas, Item.Caption, Room);
    ACanvas.TextOut(X, TextY, Shown);
    if (Item.Note <> '') and not Item.Header and (Shown = Item.Caption) then
    begin
      NoteRoom := Room - ACanvas.TextWidth(Shown) - Px(Gap);
      if NoteRoom >= Px(MinNoteWidth) then
      begin
        ACanvas.Font.Color := FDim;
        ACanvas.TextOut(X + ACanvas.TextWidth(Shown) + Px(Gap), TextY,
          FitTextRight(ACanvas, Item.Note, NoteRoom));
      end;
    end;
    if Detail <> '' then
    begin
      ACanvas.Font.Color := FDim;
      ACanvas.TextOut(FRows.Width - Px(Pad) - ACanvas.TextWidth(Detail), TextY, Detail);
    end;
  end;
end;

end.
