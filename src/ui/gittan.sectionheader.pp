unit gittan.sectionheader;

{** A section header: a row with a disclosure chevron, a dim bold
  title as the Files heading over the tree, and a dimmed detail, which
  folds and unfolds what sits under it. Made for the Config section
  under the tree of changed files.

  It paints itself in colors the form sets, like the file header, since
  a native header would keep the desktop's look on a themed panel. A
  click flips Expanded and raises OnToggle; whoever owns the section
  shows or hides the content and sizes it. It can show a check box
  between the title and the detail (CheckIndex, an image of
  CheckImages, as the rows under it draw theirs), whose click raises
  OnCheck instead: the Commit section ticks every file with it. It can
  also show an action at the right end (Action), a link in ActionColor
  underlined under the mouse, whose click raises OnAction instead: the
  Commit section's AI. Before the action it can show a person
  (PersonShown), dim and in the text color under the mouse, whose click
  raises OnPerson: the Commit section's name and e-mail. After the
  detail it can show a check mark for a moment (Confirm), drawn in
  stroke by stroke and faded out again: the Commit section's after a
  commit that left nothing to commit. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, ImgList, ExtCtrls;

type

  { TGittanSectionHeader }

  TGittanSectionHeader = class(TCustomControl)
  private
    FTitle, FDetail: string;
    FExpanded, FHot: boolean;
    FBack, FText, FDim, FHover, FLine: TColor;
    FOnToggle: TNotifyEvent;
    FCheckImages: TCustomImageList;
    FCheckIndex: integer;
    { The check box as last painted, empty without one. }
    FCheckRect: TRect;
    FOnCheck: TNotifyEvent;
    FAction, FActionHint: string;
    FActionEnabled, FActionHot: boolean;
    FActionColor: TColor;
    { The action as last painted, empty without one. }
    FActionRect: TRect;
    FOnAction: TNotifyEvent;
    FPersonShown, FPersonHot: boolean;
    FPersonHint: string;
    { The person as last painted, empty without one. }
    FPersonRect: TRect;
    FOnPerson: TNotifyEvent;
    { Confirm's check mark: the timer that moves it, when it began, and
      whether it stands still (ReduceMotion); none while the timer is
      nil or off. }
    FConfirmTimer: TTimer;
    FConfirmStart: QWord;
    FConfirmStill: boolean;
    FConfirmColor: TColor;
    procedure ConfirmTick(Sender: TObject);
    procedure StopConfirm;
    function Confirming: boolean;
    procedure DrawConfirm(const ARect: TRect; AStroke, AAlpha: single);
    procedure SetPersonShown(AValue: boolean);
    function OverPerson(X, Y: integer): boolean;
    procedure DrawPerson(const ARect: TRect);
    procedure SetCheckIndex(AValue: integer);
    procedure SetAction(const AValue: string);
    procedure SetActionEnabled(AValue: boolean);
    procedure SetActionColor(AValue: TColor);
    function OverAction(X, Y: integer): boolean;
    procedure SetTitle(const AValue: string);
    procedure SetDetail(const AValue: string);
    procedure SetExpanded(AValue: boolean);
  protected
    procedure DoAutoAdjustLayout(const AMode: TLayoutAdjustmentPolicy;
      const AXProportion, AYProportion: double); override;
    procedure Paint; override;
    procedure MouseEnter; override;
    procedure MouseLeave; override;
    procedure MouseMove(Shift: TShiftState; X, Y: integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
      override;
  public
    constructor Create(AOwner: TComponent); override;
    {** The palette: the background, the text (kept for the rows that
      set it), the dim chevron, title and detail, the fill under the
      mouse and the line along the top. }
    procedure SetColors(ABack, AText, ADim, AHover, ALine: TColor);
    {** The name of the section. }
    property Title: string read FTitle write SetTitle;
    {** Shown dimmed after the title: a count, say. }
    property Detail: string read FDetail write SetDetail;
    {** Whether the section is unfolded; the chevron points down then.
      Setting it does not raise OnToggle. }
    property Expanded: boolean read FExpanded write SetExpanded;
    {** After a click flipped Expanded. }
    property OnToggle: TNotifyEvent read FOnToggle write FOnToggle;
    {** Where the check box's image comes from. }
    property CheckImages: TCustomImageList read FCheckImages write FCheckImages;
    {** The check box's image in CheckImages, -1 (the default) for none. }
    property CheckIndex: integer read FCheckIndex write SetCheckIndex;
    {** A click on the check box, which leaves Expanded alone. }
    property OnCheck: TNotifyEvent read FOnCheck write FOnCheck;
    {** The action's text at the right end, '' (the default) for none. }
    property Action: string read FAction write SetAction;
    {** The hint shown over the action, and only there. }
    property ActionHint: string read FActionHint write FActionHint;
    {** Whether a click on the action raises OnAction; a disabled one is
      dimmed and its click does nothing, not even fold. }
    property ActionEnabled: boolean read FActionEnabled write SetActionEnabled;
    {** The action's color while it is enabled: the link color. }
    property ActionColor: TColor read FActionColor write SetActionColor;
    {** A click on the action, which leaves Expanded alone. }
    property OnAction: TNotifyEvent read FOnAction write FOnAction;
    {** Whether the person shows before the action. }
    property PersonShown: boolean read FPersonShown write SetPersonShown;
    {** The hint shown over the person, and only there. }
    property PersonHint: string read FPersonHint write FPersonHint;
    {** A click on the person, which leaves Expanded alone. }
    property OnPerson: TNotifyEvent read FOnPerson write FOnPerson;
    {** Shows a check mark after the detail for a moment: drawn in and
      faded out, or still and then gone while the desktop asks for less
      motion (ReduceMotion). A new detail takes it away. }
    procedure Confirm;
    {** The check mark's color. }
    property ConfirmColor: TColor read FConfirmColor write FConfirmColor;
    {** As the mouse comes in, before any hint shows: time to set
      PersonHint. }
    property OnMouseEnter;
  end;

implementation


uses
  Math, BGRABitmap, BGRABitmapTypes, gittan.theme, gittan.motion;
const
  HeaderHeight = 26;
  Pad = 10;
  ChevronSize = 4;
  Gap = 8;
  PersonSize = 14;
  ConfirmSize = 12;
  { Confirm's times in ms: the stroke drawn in, the mark held, faded
    out; a still mark stays ConfirmStill. }
  ConfirmDraw = 260;
  ConfirmHold = 1500;
  ConfirmFade = 450;
  ConfirmStill = 2000;
  ConfirmFrame = 16;

{ TGittanSectionHeader }

constructor TGittanSectionHeader.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  Height := Px(HeaderHeight);
  Cursor := crHandPoint;
  FCheckIndex := -1;
  FActionEnabled := True;
  FActionColor := clHighlight;
  FConfirmColor := clHighlight;
  ShowHint := True;
  SetColors(clBtnFace, clWindowText, clGrayText, clBtnFace, clBtnShadow);
end;

procedure TGittanSectionHeader.SetColors(ABack, AText, ADim, AHover, ALine: TColor);
begin
  FBack := ABack;
  FText := AText;
  FDim := ADim;
  FHover := AHover;
  FLine := ALine;
  Invalidate;
end;

procedure TGittanSectionHeader.SetCheckIndex(AValue: integer);
begin
  if FCheckIndex = AValue then
    Exit;
  FCheckIndex := AValue;
  Invalidate;
end;

procedure TGittanSectionHeader.SetAction(const AValue: string);
begin
  if FAction = AValue then
    Exit;
  FAction := AValue;
  if FAction = '' then
  begin
    FActionHot := False;
    Hint := '';
  end;
  Invalidate;
end;

procedure TGittanSectionHeader.SetActionEnabled(AValue: boolean);
begin
  if FActionEnabled = AValue then
    Exit;
  FActionEnabled := AValue;
  Invalidate;
end;

procedure TGittanSectionHeader.SetActionColor(AValue: TColor);
begin
  if FActionColor = AValue then
    Exit;
  FActionColor := AValue;
  Invalidate;
end;

{ The action takes the header's height and a few pixels either side,
  being short. }
function TGittanSectionHeader.OverAction(X, Y: integer): boolean;
begin
  Result := not FActionRect.IsEmpty and PtInRect(Rect(FActionRect.Left - 4, 0,
    FActionRect.Right + 4, Height), Point(X, Y));
end;

procedure TGittanSectionHeader.SetPersonShown(AValue: boolean);
begin
  if FPersonShown = AValue then
    Exit;
  FPersonShown := AValue;
  if not FPersonShown then
  begin
    FPersonHot := False;
    Hint := '';
  end;
  Invalidate;
end;

function TGittanSectionHeader.OverPerson(X, Y: integer): boolean;
begin
  Result := not FPersonRect.IsEmpty and PtInRect(Rect(FPersonRect.Left - 4, 0,
    FPersonRect.Right + 4, Height), Point(X, Y));
end;

{ A head over the shoulders, filled in the pen's color: the shoulders
  are the top half of an ellipse, as a polygon. Drawn antialiased on a
  bitmap at the screen's pixels, since GDI on Windows smooths no shape
  and a figure this small came out jagged there. }
procedure TGittanSectionHeader.DrawPerson(const ARect: TRect);
const
  Steps = 24;
var
  Bmp: TBGRABitmap;
  Pts: array[0..Steps] of TPointF;
  Fill: TBGRAPixel;
  S, Head, Body, Rx, Ry, A: single;
  i: integer;
begin
  S := Max(1, Round(ARect.Width * GetCanvasScaleFactor));
  Bmp := TBGRABitmap.Create(Round(S), Round(S));
  try
    Fill := ColorToBGRA(ColorToRGB(Canvas.Pen.Color));
    Head := S * 3 / 7;
    Bmp.FillEllipseAntialias(S / 2, Head / 2, Head / 2, Head / 2, Fill);
    Body := Head + Max(1, S / 12);
    Rx := S / 2;
    Ry := S - Body;
    for i := 0 to Steps do
    begin
      A := Pi * i / Steps;
      Pts[i] := PointF(S / 2 + Rx * Cos(A), S - Ry * Sin(A));
    end;
    Bmp.FillPolyAntialias(Pts, Fill);
    Bmp.Draw(Canvas, ARect, False);
  finally
    Bmp.Free;
  end;
end;

procedure TGittanSectionHeader.Confirm;
begin
  if FConfirmTimer = nil then
  begin
    FConfirmTimer := TTimer.Create(Self);
    FConfirmTimer.OnTimer := @ConfirmTick;
  end;
  FConfirmStill := ReduceMotion;
  FConfirmStart := GetTickCount64;
  if FConfirmStill then
    FConfirmTimer.Interval := ConfirmStill
  else
    FConfirmTimer.Interval := ConfirmFrame;
  FConfirmTimer.Enabled := False;
  FConfirmTimer.Enabled := True;
  Invalidate;
end;

function TGittanSectionHeader.Confirming: boolean;
begin
  Result := (FConfirmTimer <> nil) and FConfirmTimer.Enabled;
end;

procedure TGittanSectionHeader.StopConfirm;
begin
  if not Confirming then
    Exit;
  FConfirmTimer.Enabled := False;
  Invalidate;
end;

procedure TGittanSectionHeader.ConfirmTick(Sender: TObject);
begin
  if FConfirmStill or (GetTickCount64 - FConfirmStart >=
    ConfirmDraw + ConfirmHold + ConfirmFade) then
    StopConfirm
  else
    Invalidate;
end;

{ The check mark, its first AStroke (0 to 1) of the way from the short
  stroke's top to the long one's, at AAlpha; antialiased on a bitmap at
  the screen's pixels, as the person. }
procedure TGittanSectionHeader.DrawConfirm(const ARect: TRect; AStroke, AAlpha: single);
var
  Bmp: TBGRABitmap;
  Pen: TBGRAPixel;
  S, L1, L2, D, F: single;
  A, B, C: TPointF;
begin
  S := Max(1, Round(ARect.Width * GetCanvasScaleFactor));
  Bmp := TBGRABitmap.Create(Round(S), Round(S));
  try
    Pen := ColorToBGRA(ColorToRGB(FConfirmColor));
    Pen.alpha := Round(255 * EnsureRange(AAlpha, 0, 1));
    A := PointF(S * 0.14, S * 0.54);
    B := PointF(S * 0.40, S * 0.80);
    C := PointF(S * 0.88, S * 0.24);
    L1 := Sqrt(Sqr(B.x - A.x) + Sqr(B.y - A.y));
    L2 := Sqrt(Sqr(C.x - B.x) + Sqr(C.y - B.y));
    D := (L1 + L2) * EnsureRange(AStroke, 0, 1);
    Bmp.LineCap := pecRound;
    Bmp.JoinStyle := pjsRound;
    if D <= L1 then
    begin
      F := D / L1;
      Bmp.DrawPolyLineAntialias([A, PointF(A.x + (B.x - A.x) * F, A.y + (B.y - A.y) * F)],
        Pen, S / 7);
    end
    else
    begin
      F := (D - L1) / L2;
      Bmp.DrawPolyLineAntialias([A, B, PointF(B.x + (C.x - B.x) * F,
        B.y + (C.y - B.y) * F)], Pen, S / 7);
    end;
    Bmp.Draw(Canvas, ARect, False);
  finally
    Bmp.Free;
  end;
end;

procedure TGittanSectionHeader.SetTitle(const AValue: string);
begin
  if FTitle = AValue then
    Exit;
  FTitle := AValue;
  Invalidate;
end;

procedure TGittanSectionHeader.SetDetail(const AValue: string);
begin
  if FDetail = AValue then
    Exit;
  FDetail := AValue;
  StopConfirm;
  Invalidate;
end;

procedure TGittanSectionHeader.SetExpanded(AValue: boolean);
begin
  if FExpanded = AValue then
    Exit;
  FExpanded := AValue;
  Invalidate;
end;

procedure TGittanSectionHeader.Paint;
var
  X, Y, TextY: integer;
  T, Stroke, Alpha: single;
begin
  Canvas.Brush.Style := bsSolid;
  if FHot then
    Canvas.Brush.Color := FHover
  else
    Canvas.Brush.Color := FBack;
  Canvas.FillRect(ClientRect);
  Canvas.Pen.Color := FLine;
  Canvas.Pen.Width := 1;
  Canvas.Line(0, 0, Width, 0);
  { The chevron: to the right while folded, down while unfolded. }
  X := Px(Pad) + Px(ChevronSize);
  Y := Height div 2;
  Canvas.Pen.Color := FDim;
  Canvas.Pen.Width := 2;
  if FExpanded then
  begin
    Canvas.Line(X - Px(ChevronSize), Y - Px(ChevronSize) div 2, X, Y + Px(ChevronSize) div 2);
    Canvas.Line(X, Y + Px(ChevronSize) div 2, X + Px(ChevronSize) + 1, Y - Px(ChevronSize) div 2 - 1);
  end
  else
  begin
    Canvas.Line(X - Px(ChevronSize) div 2, Y - Px(ChevronSize), X + Px(ChevronSize) div 2, Y);
    Canvas.Line(X + Px(ChevronSize) div 2, Y, X - Px(ChevronSize) div 2 - 1, Y + Px(ChevronSize) + 1);
  end;
  Canvas.Pen.Width := 1;
  Canvas.Font := Font;
  Canvas.Brush.Style := bsClear;
  TextY := (Height - Canvas.TextHeight('Xg')) div 2;
  X := Px(Pad) + 2 * Px(ChevronSize) + Px(Gap);
  { The title is dim and bold, as the Files heading over the tree. }
  Canvas.Font.Style := [fsBold];
  Canvas.Font.Color := FDim;
  Canvas.TextOut(X, TextY, FTitle);
  Inc(X, Canvas.TextWidth(FTitle) + Px(Gap));
  Canvas.Font.Style := [];
  FCheckRect := Rect(0, 0, 0, 0);
  if (FCheckIndex >= 0) and (FCheckImages <> nil) and
    (FCheckIndex < FCheckImages.Count) then
  begin
    FCheckRect := Bounds(X, (Height - FCheckImages.Height) div 2, FCheckImages.Width,
      FCheckImages.Height);
    FCheckImages.Draw(Canvas, FCheckRect.Left, FCheckRect.Top, FCheckIndex);
    Inc(X, FCheckImages.Width + Px(Gap) div 2);
  end;
  if FDetail <> '' then
  begin
    Canvas.TextOut(X, TextY, FDetail);
    Inc(X, Canvas.TextWidth(FDetail) + Px(Gap) div 2);
  end;
  { Confirm's mark: the stroke eased in, held, then faded. }
  if Confirming then
  begin
    Stroke := 1;
    Alpha := 1;
    if not FConfirmStill then
    begin
      T := GetTickCount64 - FConfirmStart;
      if T < ConfirmDraw then
        Stroke := 1 - Sqr(1 - T / ConfirmDraw)
      else if T > ConfirmDraw + ConfirmHold then
        Alpha := 1 - (T - ConfirmDraw - ConfirmHold) / ConfirmFade;
    end;
    DrawConfirm(Bounds(X, (Height - Px(ConfirmSize)) div 2, Px(ConfirmSize),
      Px(ConfirmSize)), Stroke, Alpha);
  end;
  { The action at the right end, as a link. }
  FActionRect := Rect(0, 0, 0, 0);
  if FAction <> '' then
  begin
    if FActionEnabled then
      Canvas.Font.Color := FActionColor
    else
      Canvas.Font.Color := FDim;
    if FActionHot and FActionEnabled then
      Canvas.Font.Style := [fsUnderline];
    X := Width - Px(Pad) - Canvas.TextWidth(FAction);
    FActionRect := Bounds(X, TextY, Canvas.TextWidth(FAction), Canvas.TextHeight(FAction));
    Canvas.TextOut(X, TextY, FAction);
    Canvas.Font.Style := [];
  end;
  { The person before the action, or at the right end without one. }
  FPersonRect := Rect(0, 0, 0, 0);
  if FPersonShown then
  begin
    if FActionRect.IsEmpty then
      X := Width - Px(Pad) - Px(PersonSize)
    else
      X := FActionRect.Left - Px(Gap) - Px(PersonSize);
    FPersonRect := Bounds(X, (Height - Px(PersonSize)) div 2, Px(PersonSize), Px(PersonSize));
    if FPersonHot then
      Canvas.Pen.Color := FText
    else
      Canvas.Pen.Color := FDim;
    DrawPerson(FPersonRect);
  end;
end;

procedure TGittanSectionHeader.MouseEnter;
begin
  inherited MouseEnter;
  FHot := True;
  Invalidate;
end;

procedure TGittanSectionHeader.MouseLeave;
begin
  inherited MouseLeave;
  FHot := False;
  FActionHot := False;
  FPersonHot := False;
  Invalidate;
end;

{ The action is underlined under the mouse and the person lit, and the
  hint is theirs there and none elsewhere. }
procedure TGittanSectionHeader.MouseMove(Shift: TShiftState; X, Y: integer);
var
  Over, OverP: boolean;
begin
  inherited MouseMove(Shift, X, Y);
  Over := OverAction(X, Y);
  OverP := not Over and OverPerson(X, Y);
  if (Over = FActionHot) and (OverP = FPersonHot) then
    Exit;
  FActionHot := Over;
  FPersonHot := OverP;
  if Over then
    Hint := FActionHint
  else if OverP then
    Hint := FPersonHint
  else
    Hint := '';
  Invalidate;
end;

procedure TGittanSectionHeader.MouseUp(Button: TMouseButton; Shift: TShiftState;
  X, Y: integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  { The box takes a few pixels around it too, being small. }
  if (Button = mbLeft) and not FCheckRect.IsEmpty and Assigned(FOnCheck) and
    PtInRect(Rect(FCheckRect.Left - 3, 0, FCheckRect.Right + 3, Height), Point(X, Y)) then
  begin
    FOnCheck(Self);
    Exit;
  end;
  if (Button = mbLeft) and OverAction(X, Y) then
  begin
    if FActionEnabled and Assigned(FOnAction) then
      FOnAction(Self);
    Exit;
  end;
  if (Button = mbLeft) and OverPerson(X, Y) then
  begin
    if Assigned(FOnPerson) then
      FOnPerson(Self);
    Exit;
  end;
  if (Button = mbLeft) and PtInRect(ClientRect, Point(X, Y)) then
  begin
    FExpanded := not FExpanded;
    Invalidate;
    if Assigned(FOnToggle) then
      FOnToggle(Self);
  end;
end;

{ The form scales every control by its DPI after FormCreate, this one's
  height too, which is already the screen's: set it again. }
procedure TGittanSectionHeader.DoAutoAdjustLayout(const AMode: TLayoutAdjustmentPolicy;
  const AXProportion, AYProportion: double);
begin
  inherited DoAutoAdjustLayout(AMode, AXProportion, AYProportion);
  if AMode = lapAutoAdjustForDPI then
    Height := Px(HeaderHeight);
end;

end.
