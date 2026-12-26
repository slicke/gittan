unit gittan.banner;

{** A banner: a strip at the top of the space right of the tree, over
  the file header or the summary, that tells what went wrong (or, for a
  moment, what went well) without stopping the user as a dialog does.

  It shows one message at a time, the newest: an icon in its tone, the
  title in bold and the first line of the detail dimmed after it. When
  the detail has more lines than that, or is cut, Details unfolds it in
  the detail font under the title. Copy puts the title and the detail
  on the clipboard (not offered for a note or a success without one),
  and the close button takes the message away, which brings back the
  one before it; the pill "+2" before the button counts those, and a
  click on it unfolds them as a list under the row, the newest first:
  a click on one shows it in place of the one in view, its cross closes
  it, and Close All closes every message. The list and Details do not
  unfold at once. A message from an extension (AddExtension) has the
  puzzle piece in its tone in place of the disc, as what extensions add
  is marked elsewhere. A message can
  carry an action, a link by the close button that runs its handler and
  closes the message (Push after a commit, say), and a second one beside
  it when it asks for a yes or a no (AddChoice). An error stays
  until it is closed; a message given seconds closes itself after them,
  later while the mouse is over the banner.

  It paints itself in colors the form sets, like the file header, and
  raises OnChange when it is shown, hidden or resized, so the form can
  move the space under the title bar onto it. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, ExtCtrls;

type
  {** The tone of a message: an error in red, a note in the accent, a
    success in green. }
  TGittanBannerKind = (bkError, bkInfo, bkSuccess);

  { TGittanBanner }

  TGittanBanner = class(TCustomControl)
  private
    type
    TItem = record
      Title, Detail: string;
      Kind: TGittanBannerKind;
      Seconds: integer;
      Action: string;
      OnAction: TNotifyEvent;
      { What the action is of (ActionData). }
      Data: string;
      { The other answer, right of the action; '' for none. }
      Other: string;
      OnOther: TNotifyEvent;
      { From an extension: the puzzle piece in place of the disc. }
      Extension: boolean;
    end;

    TPart = (bpNone, bpAction, bpOther, bpDetails, bpCopy, bpClose, bpMore, bpRow, bpRowClose,
      bpCloseAll);
  private
    FItems: array of TItem;
    FLines: TStringArray;
    { What unfolds: the detail, after the title when the row cut it. }
    FTitleCut: boolean;
    FExpanded: boolean;
    { The older messages are unfolded as a list (the pill was clicked). }
    FListed: boolean;
    FHotPart: TPart;
    { The row of the list under the mouse, 0 for the newest older one. }
    FHotRow: integer;
    { The first row of the list in view, when there are more than room. }
    FListTop: integer;
    FActionRect, FOtherRect, FDetailsRect, FCopyRect, FCloseRect, FMoreRect, FCloseAllRect: TRect;
    FDetailFont: TFont;
    FTimer: TTimer;
    FBack, FText, FDim, FHover, FLine, FAccent, FBad, FGood: TColor;
    FOnChange: TNotifyEvent;
    FActionData: string;
    function Current: TItem;
    procedure SetHotPart(AValue: TPart; ARow: integer = -1);
    procedure TimerTimer(Sender: TObject);
    procedure ShowCurrent(AKeepList: boolean = False);
    function ToneOf(AKind: TGittanBannerKind): TColor;
    function ListCount: integer;
    function ShownRows: integer;
    procedure ClampListTop;
    function RowItem(ARow: integer): integer;
    function RowRect(ARow: integer): TRect;
    function RowCloseRect(ARow: integer): TRect;
    function Unfolded: TStringArray;
    procedure UpdateHeight;
    function LineHeight(AFont: TFont): integer;
    function Unfoldable: boolean;
    function PartAt(X, Y: integer; out ARow: integer): TPart;
    procedure DrawIcon(X, Y: integer; AColor: TColor; AKind: TGittanBannerKind);
    procedure DrawMark(X, Y: integer; AColor: TColor; const AItem: TItem);
    procedure AddItem(const ATitle, ADetail: string; AKind: TGittanBannerKind;
      ASeconds: integer; const AAction: string; AOnAction: TNotifyEvent; AExtension: boolean;
      const AOther: string = ''; AOnOther: TNotifyEvent = nil; const AData: string = '');
    procedure Changed;
  protected
    procedure DoAutoAdjustLayout(const AMode: TLayoutAdjustmentPolicy;
      const AXProportion, AYProportion: double); override;
    procedure Paint; override;
    procedure Resize; override;
    procedure MouseMove(Shift: TShiftState; X, Y: integer); override;
    procedure MouseLeave; override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
      override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: integer;
      MousePos: TPoint): boolean; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    {** The palette: the background, the title, the dimmed detail and
      links, the fill under the mouse, the line along the bottom, the
      tone of a note, of an error and of a success, which also tint the
      background. }
    procedure SetColors(ABack, AText, ADim, AHover, ALine, AAccent, ABad,
      AGood: TColor);
    {** Shows a message over the one in view. ADetail may run over
      several lines; ASeconds closes it after that many seconds, 0 never.
      The same message as the one in view is not added again. }
    procedure Add(const ATitle, ADetail: string; AKind: TGittanBannerKind;
      ASeconds: integer = 0);
    {** Shows a message as Add does, with AAction as a link by the close
      button that closes the message and calls AOnAction. AData is in
      ActionData then: older messages may still be picked, so what one
      acts on is kept with it. }
    procedure AddAction(const ATitle, ADetail: string; AKind: TGittanBannerKind;
      ASeconds: integer; const AAction: string; AOnAction: TNotifyEvent;
      const AData: string = '');
    {** Shows a question as a note that stays: AYes and ANo are links that
      close it and call their handler; its cross answers nothing. }
    procedure AddChoice(const ATitle, ADetail, AYes: string; AOnYes: TNotifyEvent;
      const ANo: string; AOnNo: TNotifyEvent);
    {** Shows a message of an extension as Add does, marked with the
      puzzle piece. }
    procedure AddExtension(const ATitle, ADetail: string; AKind: TGittanBannerKind;
      ASeconds: integer = 0);
    {** Gives the message in view its whole time again, as the frame it is
      in is shown: one that came while it was not has not been seen. }
    procedure RestartTime;
    {** Closes every message whose action calls AOnAction (an offer that
      a newer one replaces), showing what is left. }
    procedure CloseAction(AOnAction: TNotifyEvent);
    {** Closes the message in view, showing the one before it. }
    procedure CloseCurrent;
    {** Closes every message. }
    procedure Clear;
    {** Measures the height again for the room the parent has: the list
      of older messages takes at most two thirds of it. }
    procedure Refit;
    {** Closes every message but those of extensions (AddExtension). }
    procedure ClearAllButExtensions;
    {** The detail's font when unfolded: the editor's, so git's output
      lines up. }
    property DetailFont: TFont read FDetailFont;
    {** What AddAction got as AData for the message whose action was
      clicked last. }
    property ActionData: string read FActionData;
    {** After it was shown, hidden or resized. }
    property OnChange: TNotifyEvent read FOnChange write FOnChange;
  end;

implementation

uses
  Math, Clipbrd, gittan.textfit, gittan.terminal, gittan.theme, gittan.puzzle;

resourcestring
  rsBannerCopy = 'Copy';
  rsBannerDetails = 'Details';
  rsBannerHide = 'Hide';
  rsBannerMore = '… %d more lines (Copy has them all)';
  rsBannerCloseAll = 'Close All';
  rsBannerOneMore = '1 more message';
  rsBannerMoreMessages = '%d more messages';
  rsBannerListShown = '%d to %d of %d, scroll for the rest';

const
  RowHeight = 36;
  Pad = 12;
  IconSize = 16;
  Gap = 8;
  CloseSize = 22;
  MaxLines = 14;
  MaxItems = 10;
  ListRow = 28;
  PillHeight = 20;
  TintPercent = 14;

{ TGittanBanner }

constructor TGittanBanner.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  Height := Px(RowHeight);
  FDetailFont := TFont.Create;
  FDetailFont.Assign(Font);
  FTimer := TTimer.Create(Self);
  FTimer.Enabled := False;
  FTimer.OnTimer := @TimerTimer;
  SetColors(clBtnFace, clWindowText, clGrayText, clBtnShadow, clBtnShadow,
    clHighlight, clRed, clGreen);
end;

destructor TGittanBanner.Destroy;
begin
  FDetailFont.Free;
  inherited Destroy;
end;

procedure TGittanBanner.SetColors(ABack, AText, ADim, AHover, ALine, AAccent,
  ABad, AGood: TColor);
begin
  FBack := ABack;
  FText := AText;
  FDim := ADim;
  FHover := AHover;
  FLine := ALine;
  FAccent := AAccent;
  FBad := ABad;
  FGood := AGood;
  Invalidate;
end;

function TGittanBanner.Current: TItem;
begin
  Result := FItems[High(FItems)];
end;

procedure TGittanBanner.Add(const ATitle, ADetail: string; AKind: TGittanBannerKind;
  ASeconds: integer);
begin
  AddAction(ATitle, ADetail, AKind, ASeconds, '', nil);
end;

procedure TGittanBanner.AddAction(const ATitle, ADetail: string;
  AKind: TGittanBannerKind; ASeconds: integer; const AAction: string;
  AOnAction: TNotifyEvent; const AData: string);
begin
  AddItem(ATitle, ADetail, AKind, ASeconds, AAction, AOnAction, False, '', nil, AData);
end;

procedure TGittanBanner.AddChoice(const ATitle, ADetail, AYes: string;
  AOnYes: TNotifyEvent; const ANo: string; AOnNo: TNotifyEvent);
begin
  AddItem(ATitle, ADetail, bkInfo, 0, AYes, AOnYes, False, ANo, AOnNo);
end;

procedure TGittanBanner.AddExtension(const ATitle, ADetail: string;
  AKind: TGittanBannerKind; ASeconds: integer);
begin
  AddItem(ATitle, ADetail, AKind, ASeconds, '', nil, True);
end;

procedure TGittanBanner.AddItem(const ATitle, ADetail: string; AKind: TGittanBannerKind;
  ASeconds: integer; const AAction: string; AOnAction: TNotifyEvent; AExtension: boolean;
  const AOther: string; AOnOther: TNotifyEvent; const AData: string);
var
  Item: TItem;
  Detail: string;
begin
  { Output a program wrote in color loses its escape sequences; the
    notice is where it shows in color. }
  Detail := ADetail;
  if Pos(#27, Detail) > 0 then
    Detail := TerminalPlainText(Detail);
  if (Length(FItems) > 0) and (Current.Title = ATitle) and
    (Current.Detail = Detail) and (Current.Kind = AKind) and
    (Current.Action = AAction) and (Current.Data = AData) and
    (Current.Extension = AExtension) then
  begin
    ShowCurrent;
    Exit;
  end;
  if Length(FItems) >= MaxItems then
    Delete(FItems, 0, 1);
  Item.Title := ATitle;
  Item.Detail := Detail;
  Item.Kind := AKind;
  Item.Seconds := ASeconds;
  Item.Action := AAction;
  Item.OnAction := AOnAction;
  Item.Data := AData;
  Item.Other := AOther;
  Item.OnOther := AOnOther;
  Item.Extension := AExtension;
  Insert(Item, FItems, Length(FItems));
  ShowCurrent;
end;

procedure TGittanBanner.CloseAction(AOnAction: TNotifyEvent);
var
  i: integer;
  Closed: boolean;
begin
  Closed := False;
  for i := High(FItems) downto 0 do
    if (TMethod(FItems[i].OnAction).Code = TMethod(AOnAction).Code) and
      (TMethod(FItems[i].OnAction).Data = TMethod(AOnAction).Data) then
    begin
      Delete(FItems, i, 1);
      Closed := True;
    end;
  if Closed then
    ShowCurrent;
end;

procedure TGittanBanner.CloseCurrent;
begin
  if Length(FItems) = 0 then
    Exit;
  SetLength(FItems, Length(FItems) - 1);
  ShowCurrent(True);
end;

procedure TGittanBanner.Clear;
begin
  if Length(FItems) = 0 then
    Exit;
  FItems := nil;
  ShowCurrent;
end;

procedure TGittanBanner.ClearAllButExtensions;
var
  i: integer;
  Closed: boolean;
begin
  Closed := False;
  for i := High(FItems) downto 0 do
    if not FItems[i].Extension then
    begin
      Delete(FItems, i, 1);
      Closed := True;
    end;
  if Closed then
    ShowCurrent;
end;

{ Shows the newest message folded, starts its timer, or hides the
  banner when none is left; AKeepList keeps the list unfolded while it
  has a message. }
procedure TGittanBanner.ShowCurrent(AKeepList: boolean);
begin
  FListed := AKeepList and FListed and (Length(FItems) > 1);
  if not FListed then
    FListTop := 0;
  FExpanded := False;
  FTitleCut := False;
  SetHotPart(bpNone);
  FTimer.Enabled := False;
  if Length(FItems) = 0 then
  begin
    FLines := nil;
    if Visible then
    begin
      Visible := False;
      Changed;
    end;
    Exit;
  end;
  FLines := Trim(Current.Detail).Split([LineEnding, #10]);
  if Current.Seconds > 0 then
  begin
    FTimer.Interval := Current.Seconds * 1000;
    FTimer.Enabled := True;
  end;
  UpdateHeight;
  if not Visible then
  begin
    Visible := True;
    Changed;
  end;
  Invalidate;
end;

procedure TGittanBanner.TimerTimer(Sender: TObject);
begin
  { Not while the user is reading it with the mouse on it, nor before it
    has been seen: the frame's tab may be in the background. }
  if MouseInClient or not IsVisible then
    Exit;
  CloseCurrent;
end;

procedure TGittanBanner.RestartTime;
begin
  if not FTimer.Enabled then
    Exit;
  FTimer.Enabled := False;
  FTimer.Enabled := True;
end;

function TGittanBanner.LineHeight(AFont: TFont): integer;
begin
  if HandleAllocated then
  begin
    Canvas.Font := AFont;
    Result := Canvas.TextHeight('Xg') + 2;
  end
  else
    Result := 16;
end;

{ The lines Details shows. }
function TGittanBanner.Unfolded: TStringArray;
begin
  Result := Copy(FLines);
  if FTitleCut then
    Insert(Current.Title, Result, 0);
end;

procedure TGittanBanner.UpdateHeight;
var
  H: integer;
begin
  H := Px(RowHeight);
  if FExpanded then
    H := H + Min(Length(Unfolded), MaxLines + 1) * LineHeight(FDetailFont) + Px(Pad)
  { Where not even Close All has room the list waits for a higher window. }
  else if FListed and ((Parent = nil) or (Parent.ClientHeight - BorderSpacing.Top >=
    H + Px(ListRow) + Px(Gap) div 2)) then
  begin
    ClampListTop;
    H := H + (ShownRows + 1) * Px(ListRow) + Px(Gap) div 2;
  end;
  if H <> Height then
  begin
    Height := H;
    Changed;
  end;
end;

{ More lines than the first, or the first cut where the row ends: the
  latter is known from the last paint, through FDetailsRect. }
function TGittanBanner.Unfoldable: boolean;
begin
  Result := (Length(FItems) > 0) and not FDetailsRect.IsEmpty;
end;

function TGittanBanner.ToneOf(AKind: TGittanBannerKind): TColor;
begin
  case AKind of
    bkError: Result := FBad;
    bkSuccess: Result := FGood;
    else
      Result := FAccent;
  end;
end;

{ The older messages, which the list shows. }
function TGittanBanner.ListCount: integer;
begin
  Result := Max(0, Length(FItems) - 1);
end;

{ How many rows of the list there is room for, above Close All: at most
  two thirds of the parent's height, so the window keeps room for what
  the banner is over, and Close All stays in view. One at least where the
  whole height has room for it, and none in a parent lower than that. }
function TGittanBanner.ShownRows: integer;
var
  Room, Rest, Whole: integer;
begin
  Result := ListCount;
  if (Parent = nil) or (Parent.ClientHeight <= 0) then
    Exit;
  Rest := Px(RowHeight) + Px(ListRow) + Px(Gap) div 2;
  Whole := Parent.ClientHeight - BorderSpacing.Top;
  Room := Max(0, Whole * 2 div 3 - Rest) div Px(ListRow);
  if (Room = 0) and (Whole >= Rest + Px(ListRow)) then
    Room := 1;
  Result := Min(Result, Room);
end;

procedure TGittanBanner.ClampListTop;
begin
  FListTop := Max(0, Min(FListTop, ListCount - ShownRows));
end;

procedure TGittanBanner.Refit;
begin
  if Visible then
  begin
    UpdateHeight;
    Invalidate;
  end;
end;

{ The index in FItems of the list's row ARow: the newest older one
  first. }
function TGittanBanner.RowItem(ARow: integer): integer;
begin
  Result := High(FItems) - 1 - ARow;
end;

function TGittanBanner.RowRect(ARow: integer): TRect;
begin
  Result := Rect(0, Px(RowHeight) + (ARow - FListTop) * Px(ListRow), Width,
    Px(RowHeight) + (ARow - FListTop + 1) * Px(ListRow));
end;

{ A row's cross, under the banner's own. }
function TGittanBanner.RowCloseRect(ARow: integer): TRect;
var
  R: TRect;
begin
  R := RowRect(ARow);
  Result := Rect(FCloseRect.Left, R.Top + (Px(ListRow) - Px(CloseSize)) div 2,
    FCloseRect.Right, R.Top + (Px(ListRow) + Px(CloseSize)) div 2);
end;

procedure TGittanBanner.Changed;
begin
  if Assigned(FOnChange) then
    FOnChange(Self);
end;

procedure TGittanBanner.Resize;
begin
  inherited Resize;
  Invalidate;
end;

{ A disc in the tone with a white mark: "!" for an error, "i" for a
  note, a check for a success. }
procedure TGittanBanner.DrawIcon(X, Y: integer; AColor: TColor;
  AKind: TGittanBannerKind);
var
  CX: integer;
begin
  Canvas.Pen.Style := psClear;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := AColor;
  Canvas.Ellipse(X, Y, X + Px(IconSize), Y + Px(IconSize));
  Canvas.Pen.Style := psSolid;
  Canvas.Pen.Color := clWhite;
  Canvas.Pen.Width := Max(2, Px(2));
  CX := X + Px(IconSize) div 2;
  case AKind of
    bkError:
      begin
        Canvas.Line(CX, Y + Px(4), CX, Y + Px(9));
        Canvas.Line(CX, Y + Px(11), CX, Y + Px(13));
      end;
    bkInfo:
      begin
        Canvas.Line(CX, Y + Px(4), CX, Y + Px(6));
        Canvas.Line(CX, Y + Px(8), CX, Y + Px(13));
      end;
    bkSuccess:
      begin
        Canvas.Line(X + Px(4), Y + Px(8), X + Px(7), Y + Px(11));
        Canvas.Line(X + Px(7), Y + Px(11), X + Px(12), Y + Px(5));
      end;
  end;
  Canvas.Pen.Width := 1;
end;

{ The disc, or for an extension's message the puzzle piece, in the
  tone. }
procedure TGittanBanner.DrawMark(X, Y: integer; AColor: TColor; const AItem: TItem);
begin
  if AItem.Extension then
    PaintPuzzle(Canvas, X, Y, Px(IconSize), AColor)
  else
    DrawIcon(X, Y, AColor, AItem.Kind);
end;

procedure TGittanBanner.Paint;
var
  Item: TItem;
  Tone, Back: TColor;
  X, Y, TextY, Right, LH, i, Room: integer;
  Title, First, S: string;
  Lines: TStringArray;
  Cut: boolean;

  { The older messages under the row, each with its icon, title, first
    line and cross, then Close All. }
  procedure PaintList;
  var
    Row, Idx, RY, RX, RRight, Room: integer;
    R, CR: TRect;
    RowTone: TColor;
    RowFirst, RowTitle: string;
    RowLines: TStringArray;
  begin
    Canvas.Pen.Color := MixColor(Back, FText, 0.12);
    Canvas.Line(Px(Pad), Px(RowHeight) - 1, Width - Px(Pad), Px(RowHeight) - 1);
    for Row := FListTop to FListTop + ShownRows - 1 do
    begin
      Idx := RowItem(Row);
      R := RowRect(Row);
      if (FHotRow = Row) and (FHotPart in [bpRow, bpRowClose]) then
      begin
        Canvas.Pen.Style := psClear;
        Canvas.Brush.Style := bsSolid;
        Canvas.Brush.Color := MixColor(Back, FText, 0.07);
        Canvas.Rectangle(R);
        Canvas.Pen.Style := psSolid;
      end;
      RowTone := ToneOf(FItems[Idx].Kind);
      DrawMark(Px(Pad), R.Top + (Px(ListRow) - Px(IconSize)) div 2, RowTone, FItems[Idx]);
      CR := RowCloseRect(Row);
      if (FHotRow = Row) and (FHotPart = bpRowClose) then
      begin
        Canvas.Pen.Style := psClear;
        Canvas.Brush.Style := bsSolid;
        Canvas.Brush.Color := FHover;
        Canvas.RoundRect(CR, Px(6), Px(6));
        Canvas.Pen.Style := psSolid;
      end;
      Canvas.Pen.Color := FDim;
      Canvas.Pen.Width := Px(2);
      Canvas.Line(CR.Left + Px(8), CR.Top + Px(8), CR.Right - Px(8), CR.Bottom - Px(8));
      Canvas.Line(CR.Right - Px(8), CR.Top + Px(8), CR.Left + Px(8), CR.Bottom - Px(8));
      Canvas.Pen.Width := 1;
      Canvas.Brush.Style := bsClear;
      RY := R.Top + (Px(ListRow) - Canvas.TextHeight('Xg')) div 2;
      RX := Px(Pad) + Px(IconSize) + Px(Gap);
      RRight := CR.Left - Px(Gap);
      Canvas.Font.Style := [fsBold];
      Canvas.Font.Color := FText;
      RowTitle := FitTextRight(Canvas, FItems[Idx].Title, Max(0, RRight - RX));
      Canvas.TextOut(RX, RY, RowTitle);
      Inc(RX, Canvas.TextWidth(RowTitle) + Px(Gap));
      Canvas.Font.Style := [];
      RowLines := Trim(FItems[Idx].Detail).Split([LineEnding, #10]);
      if Length(RowLines) > 0 then
      begin
        Room := RRight - RX;
        RowFirst := FitTextRight(Canvas, Trim(RowLines[0]), Room);
        if Room > 0 then
        begin
          Canvas.Font.Color := FDim;
          Canvas.TextRect(Rect(RX, R.Top, RX + Room, R.Bottom), RX, RY, RowFirst);
        end;
      end;
    end;
    { Close All at the right, under the crosses, and which of them are in
      view at the left when not all are. }
    R := RowRect(FListTop + ShownRows);
    Canvas.Font.Style := [];
    if (ShownRows > 0) and (ShownRows < ListCount) then
    begin
      Canvas.Brush.Style := bsClear;
      Canvas.Font.Color := FDim;
      Canvas.TextOut(Px(Pad), R.Top + (Px(ListRow) - Canvas.TextHeight('Xg')) div 2,
        Format(rsBannerListShown, [FListTop + 1, FListTop + ShownRows, ListCount]));
    end;
    S := rsBannerCloseAll;
    FCloseAllRect := Rect(FCloseRect.Right - Canvas.TextWidth(S) - 6,
      R.Top + (Px(ListRow) - Px(CloseSize)) div 2, FCloseRect.Right,
      R.Top + (Px(ListRow) + Px(CloseSize)) div 2);
    if FHotPart = bpCloseAll then
    begin
      Canvas.Pen.Style := psClear;
      Canvas.Brush.Style := bsSolid;
      Canvas.Brush.Color := FHover;
      Canvas.RoundRect(FCloseAllRect, Px(6), Px(6));
      Canvas.Pen.Style := psSolid;
    end;
    Canvas.Brush.Style := bsClear;
    Canvas.Font.Color := Tone;
    Canvas.TextOut(FCloseAllRect.Left + 3, R.Top + (Px(ListRow) - Canvas.TextHeight('Xg')) div 2, S);
  end;

  { A link at the right end of the row, from Right leftward. }
  function PlaceLink(const ACaption: string; APart: TPart): TRect;
  var
    W: integer;
  begin
    W := Canvas.TextWidth(ACaption);
    Result := Rect(Right - W - 6, (Px(RowHeight) - Px(CloseSize)) div 2, Right,
      (Px(RowHeight) + Px(CloseSize)) div 2);
    if FHotPart = APart then
    begin
      Canvas.Pen.Style := psClear;
      Canvas.Brush.Style := bsSolid;
      Canvas.Brush.Color := FHover;
      Canvas.RoundRect(Result, Px(6), Px(6));
      Canvas.Pen.Style := psSolid;
    end;
    Canvas.Brush.Style := bsClear;
    Canvas.Font.Color := Tone;
    Canvas.TextOut(Result.Left + 3, TextY, ACaption);
    Right := Result.Left - Px(Gap) div 2;
  end;

begin
  if Length(FItems) = 0 then
  begin
    Canvas.Brush.Color := FBack;
    Canvas.FillRect(ClientRect);
    Exit;
  end;
  Item := Current;
  Tone := ToneOf(Item.Kind);
  Back := MixColor(FBack, Tone, TintPercent / 100);
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := Back;
  Canvas.FillRect(ClientRect);
  Canvas.Pen.Color := FLine;
  Canvas.Line(0, Height - 1, Width, Height - 1);

  Canvas.Font := Font;
  TextY := (Px(RowHeight) - Canvas.TextHeight('Xg')) div 2;
  FCloseAllRect := Rect(0, 0, 0, 0);
  DrawMark(Px(Pad), (Px(RowHeight) - Px(IconSize)) div 2, Tone, Item);

  { The close button at the right end, then the count, the action, Copy
    and Details leftward. }
  FCloseRect := Rect(Width - Px(Pad) - Px(CloseSize) + 4, (Px(RowHeight) - Px(CloseSize)) div 2,
    Width - Px(Pad) + 4, (Px(RowHeight) + Px(CloseSize)) div 2);
  if FHotPart = bpClose then
  begin
    Canvas.Pen.Style := psClear;
    Canvas.Brush.Color := FHover;
    Canvas.RoundRect(FCloseRect, Px(6), Px(6));
    Canvas.Pen.Style := psSolid;
  end;
  Canvas.Pen.Color := FDim;
  Canvas.Pen.Width := Px(2);
  with FCloseRect do
  begin
    Canvas.Line(Left + Px(7), Top + Px(7), Right - Px(7), Bottom - Px(7));
    Canvas.Line(Right - Px(7), Top + Px(7), Left + Px(7), Bottom - Px(7));
  end;
  Canvas.Pen.Width := 1;
  Right := FCloseRect.Left - Px(Gap);
  Canvas.Brush.Style := bsClear;
  FMoreRect := Rect(0, 0, 0, 0);
  if Length(FItems) > 1 then
  begin
    { A pill: it unfolds the list. }
    S := '+' + IntToStr(Length(FItems) - 1);
    Canvas.Font.Style := [fsBold];
    FMoreRect := Rect(Right - Canvas.TextWidth(S) - Px(16), (Px(RowHeight) - Px(PillHeight)) div 2,
      Right, (Px(RowHeight) + Px(PillHeight)) div 2);
    Canvas.Pen.Style := psClear;
    Canvas.Brush.Style := bsSolid;
    if (FHotPart = bpMore) or FListed then
      Canvas.Brush.Color := FHover
    else
      Canvas.Brush.Color := MixColor(Back, FText, 0.12);
    Canvas.RoundRect(FMoreRect, Px(PillHeight), Px(PillHeight));
    Canvas.Pen.Style := psSolid;
    Canvas.Brush.Style := bsClear;
    Canvas.Font.Color := FText;
    Canvas.TextOut(FMoreRect.Left + Px(8), TextY, S);
    Canvas.Font.Style := [];
    Right := FMoreRect.Left - Px(Gap);
  end;
  FOtherRect := Rect(0, 0, 0, 0);
  if (Item.Other <> '') and Assigned(Item.OnOther) then
    FOtherRect := PlaceLink(Item.Other, bpOther);
  if (Item.Action <> '') and Assigned(Item.OnAction) then
  begin
    Canvas.Font.Style := [fsBold];
    FActionRect := PlaceLink(Item.Action, bpAction);
    Canvas.Font.Style := [];
  end
  else
    FActionRect := Rect(0, 0, 0, 0);
  { A note or a success that is its title alone has nothing to copy,
    nor one that offers an action, which is the point of it. }
  if (Item.Kind = bkError) or ((Trim(Item.Detail) <> '') and (Item.Action = '')) then
    FCopyRect := PlaceLink(rsBannerCopy, bpCopy)
  else
    FCopyRect := Rect(0, 0, 0, 0);

  { The title, then the first detail line in what is left; Details goes
    in when there is more to see. }
  X := Px(Pad) + Px(IconSize) + Px(Gap);
  Canvas.Font.Style := [fsBold];
  Canvas.Font.Color := FText;
  Title := Item.Title;
  { One too long leaves room for Details, which shows it whole. }
  Cut := X + Canvas.TextWidth(Title) > Right - Px(Gap);
  { Unfolded, what is shown stays as it was when it unfolded, which is
    what the height is for. }
  if not FExpanded then
    FTitleCut := Cut;
  if Cut then
  begin
    Canvas.Font.Style := [];
    Room := Max(Canvas.TextWidth(rsBannerHide), Canvas.TextWidth(rsBannerDetails));
    Canvas.Font.Style := [fsBold];
    Title := FitTextRight(Canvas, Title, Max(0, Right - 2 * Px(Gap) - Room - X));
  end;
  Canvas.TextOut(X, TextY, Title);
  Inc(X, Canvas.TextWidth(Title) + Px(Gap));
  Canvas.Font.Style := [];
  if Length(FLines) > 0 then
    First := Trim(FLines[0])
  else
    First := '';
  FDetailsRect := Rect(0, 0, 0, 0);
  if (Length(FLines) > 1) or (X + Canvas.TextWidth(First) > Right - Px(Gap)) or
    Cut or FExpanded then
  begin
    if FExpanded then
      S := rsBannerHide
    else
      S := rsBannerDetails;
    FDetailsRect := PlaceLink(S, bpDetails);
  end;
  if not FExpanded and (First <> '') then
  begin
    Room := Right - Px(Gap) - X;
    First := FitTextRight(Canvas, First, Room);
    if Room > 0 then
    begin
      Canvas.Font.Color := FDim;
      Canvas.TextRect(Rect(X, 0, X + Room, Px(RowHeight)), X, TextY, First);
    end;
  end;

  if FExpanded then
  begin
    LH := LineHeight(FDetailFont);
    Canvas.Font := FDetailFont;
    Canvas.Font.Color := FText;
    Canvas.Brush.Style := bsClear;
    X := Px(Pad) + Px(IconSize) + Px(Gap);
    Y := Px(RowHeight);
    Lines := Unfolded;
    for i := 0 to Min(High(Lines), MaxLines - 1) do
    begin
      Canvas.TextRect(Rect(X, Y, Width - Px(Pad), Y + LH), X, Y, Lines[i]);
      Inc(Y, LH);
    end;
    if Length(Lines) > MaxLines then
    begin
      Canvas.Font.Color := FDim;
      Canvas.TextOut(X, Y, Format(rsBannerMore, [Length(Lines) - MaxLines]));
    end;
  end
  else if FListed then
    PaintList;
end;

{ The part at X, Y, and in ARow the row of the list it is in, -1 for
  none; FHotRow is left for SetHotPart to compare with. }
function TGittanBanner.PartAt(X, Y: integer; out ARow: integer): TPart;
var
  P: TPoint;
  Row: integer;
begin
  P := Point(X, Y);
  ARow := -1;
  if FListed and (Y >= Px(RowHeight)) then
  begin
    if PtInRect(FCloseAllRect, P) then
      Exit(bpCloseAll);
    Row := FListTop + (Y - Px(RowHeight)) div Px(ListRow);
    if (Row >= FListTop) and (Row < FListTop + ShownRows) then
    begin
      ARow := Row;
      if PtInRect(RowCloseRect(Row), P) then
        Exit(bpRowClose);
      Exit(bpRow);
    end;
    Exit(bpNone);
  end;
  if PtInRect(FMoreRect, P) then
    Result := bpMore
  else if PtInRect(FCloseRect, P) then
    Result := bpClose
  else if PtInRect(FActionRect, P) then
    Result := bpAction
  else if PtInRect(FOtherRect, P) then
    Result := bpOther
  else if PtInRect(FCopyRect, P) then
    Result := bpCopy
  else if Unfoldable and PtInRect(FDetailsRect, P) then
    Result := bpDetails
  else
    Result := bpNone;
end;

procedure TGittanBanner.SetHotPart(AValue: TPart; ARow: integer);
begin
  if (FHotPart = AValue) and (FHotRow = ARow) then
    Exit;
  FHotPart := AValue;
  FHotRow := ARow;
  if AValue = bpNone then
    Cursor := crDefault
  else
    Cursor := crHandPoint;
  { The pill says what it counts. }
  ShowHint := AValue = bpMore;
  if Length(FItems) = 2 then
    Hint := rsBannerOneMore
  else
    Hint := Format(rsBannerMoreMessages, [ListCount]);
  Invalidate;
end;

procedure TGittanBanner.MouseMove(Shift: TShiftState; X, Y: integer);
var
  P: TPart;
  Row: integer;
begin
  inherited MouseMove(Shift, X, Y);
  P := PartAt(X, Y, Row);
  SetHotPart(P, Row);
end;

procedure TGittanBanner.MouseLeave;
begin
  inherited MouseLeave;
  SetHotPart(bpNone);
end;

{ The wheel goes through the list when not all of it is in view. }
function TGittanBanner.DoMouseWheel(Shift: TShiftState; WheelDelta: integer;
  MousePos: TPoint): boolean;
begin
  if FListed and (ShownRows < ListCount) then
  begin
    if WheelDelta > 0 then
      Dec(FListTop)
    else if WheelDelta < 0 then
      Inc(FListTop);
    ClampListTop;
    SetHotPart(bpNone);
    Invalidate;
    Exit(True);
  end;
  Result := inherited DoMouseWheel(Shift, WheelDelta, MousePos);
end;

procedure TGittanBanner.MouseUp(Button: TMouseButton; Shift: TShiftState;
  X, Y: integer);
var
  S: string;
  OnAction: TNotifyEvent;
  Part: TPart;
  Row: integer;
  Item: TItem;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if (Button <> mbLeft) or (Length(FItems) = 0) then
    Exit;
  Part := PartAt(X, Y, Row);
  case Part of
    bpMore:
      begin
        FListed := not FListed;
        FListTop := 0;
        FExpanded := False;
        UpdateHeight;
        Invalidate;
      end;
    bpRow:
      begin
        { The one clicked comes to the top, the list folds. }
        Item := FItems[RowItem(Row)];
        Delete(FItems, RowItem(Row), 1);
        Insert(Item, FItems, Length(FItems));
        ShowCurrent;
      end;
    bpRowClose:
      begin
        Delete(FItems, RowItem(Row), 1);
        { The one in view stays, so its timer is not started again. }
        FListed := Length(FItems) > 1;
        SetHotPart(bpNone);
        UpdateHeight;
        Invalidate;
      end;
    bpCloseAll:
      Clear;
    bpClose:
      CloseCurrent;
    bpAction, bpOther:
      begin
        OnAction := Current.OnAction;
        if Part = bpOther then
          OnAction := Current.OnOther;
        FActionData := Current.Data;
        CloseCurrent;
        if Assigned(OnAction) then
          OnAction(Self);
      end;
    bpCopy:
      begin
        S := Current.Title;
        if Trim(Current.Detail) <> '' then
          S := S + LineEnding + Trim(Current.Detail);
        Clipboard.AsText := S;
      end;
    bpDetails:
      begin
        FExpanded := not FExpanded;
        FListed := False;
        UpdateHeight;
        Invalidate;
      end;
  end;
end;

{ The form scales every control by its DPI after FormCreate, this one's
  height too, which is already the screen's: set it again. }
procedure TGittanBanner.DoAutoAdjustLayout(const AMode: TLayoutAdjustmentPolicy;
  const AXProportion, AYProportion: double);
begin
  inherited DoAutoAdjustLayout(AMode, AXProportion, AYProportion);
  if AMode = lapAutoAdjustForDPI then
    UpdateHeight;
end;

end.
