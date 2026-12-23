unit gittan.zoombox;

{** The zoom's slider: a small panel over the status bar's percentage
  with a track to drag a knob along, the zoom in percent beside it and
  Actual Size, which puts it back to 100 %. A notch on the track marks
  100 %. The zoom goes in tenths and OnChange comes for each one the
  knob passes, so the view follows the drag.

  The track is even in how many times larger the view gets, not in
  percent: from 100 to 200 % is as far as from 200 to 400, so the sizes
  near 100 % are not crowded together at its left end.

  It opens focused: Left and Right (and Up and Down) step, 0 is Actual
  Size, Escape and Return close it, as a click outside does
  (gittan.popuphook). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, Forms, LCLType, LMessages,
  gittan.popuphook;

type
  TGittanZoomEvent = procedure(Sender: TObject; APercent: integer) of object;

  { TGittanZoomBox }

  TGittanZoomBox = class(TCustomControl)
  private
    FMin, FMax, FZoom: integer;
    FDragging, FResetHot: boolean;
    FHook: TGittanPopupHook;
    FClosedAt: QWord;
    FBack, FText, FDim, FLine, FAccent: TColor;
    FOnChange: TGittanZoomEvent;
    procedure WMGetDlgCode(var Message: TLMNoParams); message LM_GETDLGCODE;
    {** The track's ends and its height in the panel. }
    function TrackRect: TRect;
    function ResetRect: TRect;
    function XOf(APercent: integer): integer;
    function PercentAt(X: integer): integer;
    procedure Pick(APercent: integer);
    procedure Outside;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
      override;
    procedure MouseMove(Shift: TShiftState; X, Y: integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
      override;
    procedure MouseLeave; override;
    procedure KeyDown(var Key: word; Shift: TShiftState); override;
  public
    constructor Create(AOwner: TComponent); override;
    {** The palette, as a popup list's: the background, the text, the
      dim text, the border and the track, and the accent. }
    procedure SetColors(ABack, AText, ADim, ALine, AAccent: TColor);
    {** Shows the panel over AAnchor, a rectangle in screen coordinates,
      at AZoom percent on a track from AMin to AMax. A panel the same
      click just closed stays closed, so a click on the percentage
      closes it too. }
    procedure Popup(const AAnchor: TRect; AMin, AMax, AZoom: integer);
    procedure Close;
    {** The zoom changed in another way (a key, a pinch). }
    procedure SetZoom(AZoom: integer);
    {** The range and the zoom of what is shown now, for a box left open
      while the view changed (the lists zoom less far than the code). }
    procedure SetRange(AMin, AMax, AZoom: integer);
    property OnChange: TGittanZoomEvent read FOnChange write FOnChange;
  end;

implementation

uses
  Math, gittan.textfit, gittan.theme;

resourcestring
  rsPercent = '%d %%';
  rsActualSize = 'Actual Size';

const
  Pad = 14;
  TrackWidth = 180;
  TrackHeight = 4;
  KnobSize = 14;
  BoxHeight = 42;
  Offset = 6;
  { The press that closes the panel reaches what was clicked when it is
    released. }
  ReopenPause = 400;

constructor TGittanZoomBox.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  FMin := 60;
  FMax := 400;
  FZoom := 100;
  Visible := False;
  TabStop := True;
  FHook := TGittanPopupHook.Create(Self, @Outside, True);
  SetColors(clWindow, clWindowText, clGrayText, clBtnShadow, clHighlight);
end;

procedure TGittanZoomBox.SetColors(ABack, AText, ADim, ALine, AAccent: TColor);
begin
  FBack := ABack;
  FText := AText;
  FDim := ADim;
  FLine := ALine;
  FAccent := AAccent;
  Color := ABack;
  Invalidate;
end;

procedure TGittanZoomBox.Popup(const AAnchor: TRect; AMin, AMax, AZoom: integer);
var
  C: TCanvas;
  P: TPoint;
  W: integer;
begin
  if (Parent = nil) or (GetTickCount64 - FClosedAt < ReopenPause) then
    Exit;
  FMin := AMin;
  FMax := AMax;
  FZoom := EnsureRange(AZoom, AMin, AMax);
  FDragging := False;
  FResetHot := False;
  Cursor := crDefault;
  C := MeasureCanvas(Font);
  W := 5 * Px(Pad) + Px(TrackWidth) + C.TextWidth(Format(rsPercent, [888])) +
    C.TextWidth(rsActualSize);
  P := Parent.ScreenToClient(Point((AAnchor.Left + AAnchor.Right) div 2, AAnchor.Top));
  SetBounds(EnsureRange(P.X - W div 2, 0, Max(0, Parent.ClientWidth - W - Px(Offset))),
    Max(0, P.Y - Px(BoxHeight) - Px(Offset)), W, Px(BoxHeight));
  if not Visible then
  begin
    FHook.SaveFocus;
    Visible := True;
    FHook.Hook(True);
  end;
  BringToFront;
  if CanFocus then
    SetFocus;
  Invalidate;
end;

procedure TGittanZoomBox.Close;
begin
  if not Visible then
    Exit;
  FHook.Hook(False);
  FDragging := False;
  Visible := False;
  FHook.RestoreFocus;
end;

procedure TGittanZoomBox.Outside;
begin
  FClosedAt := GetTickCount64;
  Close;
end;

procedure TGittanZoomBox.SetRange(AMin, AMax, AZoom: integer);
begin
  AZoom := EnsureRange(AZoom, AMin, AMax);
  if (AMin = FMin) and (AMax = FMax) and (AZoom = FZoom) then
    Exit;
  FMin := AMin;
  FMax := AMax;
  FZoom := AZoom;
  FDragging := False;
  Invalidate;
end;

procedure TGittanZoomBox.SetZoom(AZoom: integer);
begin
  AZoom := EnsureRange(AZoom, FMin, FMax);
  if AZoom = FZoom then
    Exit;
  FZoom := AZoom;
  Invalidate;
end;

procedure TGittanZoomBox.Pick(APercent: integer);
begin
  APercent := EnsureRange(APercent, FMin, FMax);
  if APercent = FZoom then
    Exit;
  FZoom := APercent;
  Invalidate;
  Update;
  if Assigned(FOnChange) then
    FOnChange(Self, FZoom);
end;

function TGittanZoomBox.TrackRect: TRect;
begin
  Result := Bounds(Px(Pad), (Height - Px(TrackHeight)) div 2, Px(TrackWidth), Px(TrackHeight));
end;

function TGittanZoomBox.ResetRect: TRect;
var
  W: integer;
begin
  W := MeasureCanvas(Font).TextWidth(rsActualSize);
  Result := Rect(Width - Px(Pad) - W, 0, Width, Height);
end;

function TGittanZoomBox.XOf(APercent: integer): integer;
var
  R: TRect;
begin
  R := TrackRect;
  Result := R.Left + Round(R.Width * Ln(APercent / FMin) / Ln(FMax / FMin));
end;

{ In tenths of 100 %. }
function TGittanZoomBox.PercentAt(X: integer): integer;
var
  R: TRect;
  Part: double;
begin
  R := TrackRect;
  Part := EnsureRange((X - R.Left) / R.Width, 0.0, 1.0);
  Result := Round(FMin * Exp(Part * Ln(FMax / FMin)) / 10) * 10;
end;

procedure TGittanZoomBox.Paint;
var
  R: TRect;
  X, Y, TextY, Knob: integer;
begin
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := FBack;
  Canvas.FillRect(ClientRect);
  Canvas.Pen.Style := psSolid;
  Canvas.Pen.Color := FLine;
  Canvas.Brush.Style := bsClear;
  Canvas.Rectangle(0, 0, Width, Height);
  R := TrackRect;
  Y := Height div 2;
  { The notch of 100 %, then the track, in the accent up to the knob. }
  X := XOf(100);
  Canvas.Pen.Color := FDim;
  Canvas.Line(X, Y - Px(KnobSize) div 2, X, Y + Px(KnobSize) div 2 + 1);
  Canvas.Pen.Style := psClear;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := FLine;
  Canvas.RoundRect(R.Left, R.Top, R.Right, R.Bottom, R.Height, R.Height);
  X := XOf(FZoom);
  Canvas.Brush.Color := FAccent;
  Canvas.RoundRect(R.Left, R.Top, X, R.Bottom, R.Height, R.Height);
  Canvas.Pen.Style := psSolid;
  Canvas.Pen.Color := FBack;
  Knob := Px(KnobSize);
  Canvas.Ellipse(X - Knob div 2, Y - Knob div 2, X - Knob div 2 + Knob,
    Y - Knob div 2 + Knob);
  Canvas.Font := Font;
  Canvas.Brush.Style := bsClear;
  TextY := (Height - Canvas.TextHeight('0')) div 2;
  Canvas.Font.Color := FText;
  Canvas.TextOut(R.Right + Px(Pad), TextY, Format(rsPercent, [FZoom]));
  if FZoom = 100 then
    Canvas.Font.Color := FDim
  else
    Canvas.Font.Color := FAccent;
  if FResetHot and (FZoom <> 100) then
    Canvas.Font.Style := [fsUnderline];
  Canvas.TextOut(ResetRect.Left, TextY, rsActualSize);
end;

procedure TGittanZoomBox.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if (Button = mbLeft) and (X < TrackRect.Right + Px(Pad) div 2) then
  begin
    FDragging := True;
    Pick(PercentAt(X));
  end;
end;

procedure TGittanZoomBox.MouseMove(Shift: TShiftState; X, Y: integer);
var
  Hot: boolean;
begin
  inherited MouseMove(Shift, X, Y);
  if FDragging then
  begin
    Pick(PercentAt(X));
    Exit;
  end;
  Hot := PtInRect(ResetRect, Point(X, Y));
  if Hot = FResetHot then
    Exit;
  FResetHot := Hot;
  if Hot then
    Cursor := crHandPoint
  else
    Cursor := crDefault;
  Invalidate;
end;

procedure TGittanZoomBox.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button <> mbLeft then
    Exit;
  if FDragging then
    FDragging := False
  else if PtInRect(ResetRect, Point(X, Y)) then
    Pick(100);
end;

procedure TGittanZoomBox.MouseLeave;
begin
  inherited MouseLeave;
  if not FResetHot then
    Exit;
  FResetHot := False;
  { The hand goes with the link's hover: MouseMove sets it only when
    the hover changes. }
  Cursor := crDefault;
  Invalidate;
end;

procedure TGittanZoomBox.WMGetDlgCode(var Message: TLMNoParams);
begin
  Message.Result := DLGC_WANTARROWS;
end;

procedure TGittanZoomBox.KeyDown(var Key: word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  if Shift * [ssCtrl, ssAlt, ssMeta] <> [] then
    Exit;
  case Key of
    VK_LEFT, VK_DOWN: Pick(FZoom - 10);
    VK_RIGHT, VK_UP: Pick(FZoom + 10);
    VK_0, VK_NUMPAD0: Pick(100);
    VK_HOME: Pick(FMin);
    VK_END: Pick(FMax);
    VK_ESCAPE, VK_RETURN: Close;
    else
      Exit;
  end;
  Key := 0;
end;

end.
