unit gittan.paneltabs;

{** The strip of tabs over the panel under the editor: a caption per
  view (Terminal, Git Log), the one shown in the text color with a line
  in the accent under it, the others dim, and a cross at the right end
  that hides the panel. A click on a tab raises OnPick with Index set,
  one on the cross OnClose. It paints itself in the colors the frame
  sets, as the other chrome. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics;

type

  { TGittanPanelTabs }

  TGittanPanelTabs = class(TCustomControl)
  private
    FTabs: array of string;
    { Each tab as last painted, and the cross. }
    FRects: array of TRect;
    FCloseRect: TRect;
    FIndex, FHot: integer;
    { What the left button went down on (TabAt). }
    FPressed: integer;
    FBack, FText, FDim, FAccent, FLine: TColor;
    FOnPick, FOnClose: TNotifyEvent;
    procedure SetIndex(AValue: integer);
    function TabAt(X, Y: integer): integer;
    procedure SetHot(AValue: integer);
  protected
    procedure Paint; override;
    procedure MouseMove(Shift: TShiftState; X, Y: integer); override;
    procedure MouseLeave; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetTabs(const ACaptions: array of string);
    {** The background, the shown tab's text, the others', the line
      under the shown tab and the line along the top. }
    procedure SetColors(ABack, AText, ADim, AAccent, ALine: TColor);
    {** The tab shown; setting it does not raise OnPick. }
    property Index: integer read FIndex write SetIndex;
    property OnPick: TNotifyEvent read FOnPick write FOnPick;
    property OnClose: TNotifyEvent read FOnClose write FOnClose;
  end;

implementation

uses
  Math, gittan.theme;

const
  StripHeight = 26;
  Pad = 12;
  CloseSize = 8;
  { FHot for the cross. }
  HotClose = -2;

{ TGittanPanelTabs }

constructor TGittanPanelTabs.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  Height := Px(StripHeight);
  FHot := -1;
  { No tab pressed: 0 is the first one, which a release with no press
    before it would pick. }
  FPressed := -1;
  SetColors(clBtnFace, clWindowText, clGrayText, clHighlight, clBtnShadow);
end;

procedure TGittanPanelTabs.SetTabs(const ACaptions: array of string);
var
  i: integer;
begin
  SetLength(FTabs, Length(ACaptions));
  for i := 0 to High(ACaptions) do
    FTabs[i] := ACaptions[i];
  SetLength(FRects, Length(FTabs));
  FIndex := EnsureRange(FIndex, 0, Max(0, High(FTabs)));
  Invalidate;
end;

procedure TGittanPanelTabs.SetColors(ABack, AText, ADim, AAccent, ALine: TColor);
begin
  FBack := ABack;
  FText := AText;
  FDim := ADim;
  FAccent := AAccent;
  FLine := ALine;
  Invalidate;
end;

procedure TGittanPanelTabs.SetIndex(AValue: integer);
begin
  if FIndex = AValue then
    Exit;
  FIndex := AValue;
  Invalidate;
end;

procedure TGittanPanelTabs.SetHot(AValue: integer);
begin
  if FHot = AValue then
    Exit;
  FHot := AValue;
  if FHot = -1 then
    Cursor := crDefault
  else
    Cursor := crHandPoint;
  Invalidate;
end;

function TGittanPanelTabs.TabAt(X, Y: integer): integer;
var
  i: integer;
begin
  if PtInRect(FCloseRect, Point(X, Y)) then
    Exit(HotClose);
  for i := 0 to High(FRects) do
    if PtInRect(FRects[i], Point(X, Y)) then
      Exit(i);
  Result := -1;
end;

procedure TGittanPanelTabs.Paint;
var
  i, X, W, TextH, C, H: integer;
begin
  Canvas.Font := Font;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := FBack;
  Canvas.FillRect(ClientRect);
  TextH := Canvas.TextHeight('Tg');
  { The cross's place first: in a narrow panel the tabs stop short of
    it, cut, so that a click on one never closes the panel. }
  H := Px(CloseSize);
  C := ClientWidth - Px(Pad) - H;
  FCloseRect := Rect(C - Px(6), 0, ClientWidth, ClientHeight);
  X := Px(Pad) div 2;
  Canvas.Brush.Style := bsClear;
  for i := 0 to High(FTabs) do
  begin
    W := Canvas.TextWidth(FTabs[i]) + 2 * Px(Pad);
    FRects[i] := Rect(Min(X, FCloseRect.Left), 0, Min(X + W, FCloseRect.Left), ClientHeight);
    if (i = FIndex) or (i = FHot) then
      Canvas.Font.Color := FText
    else
      Canvas.Font.Color := FDim;
    if not IsRectEmpty(FRects[i]) then
      Canvas.TextRect(FRects[i], X + Px(Pad), (ClientHeight - TextH) div 2, FTabs[i]);
    if (i = FIndex) and (X + Px(Pad) < FRects[i].Right - Px(Pad)) then
    begin
      Canvas.Brush.Style := bsSolid;
      Canvas.Brush.Color := FAccent;
      Canvas.FillRect(Rect(X + Px(Pad), ClientHeight - Max(2, Px(2)), FRects[i].Right - Px(Pad),
        ClientHeight));
      Canvas.Brush.Style := bsClear;
    end;
    Inc(X, W);
  end;
  { The cross. }
  if FHot = HotClose then
    Canvas.Pen.Color := FText
  else
    Canvas.Pen.Color := FDim;
  Canvas.Pen.Width := Max(1, Px(1));
  Canvas.Line(C, (ClientHeight - H) div 2, C + H + 1, (ClientHeight - H) div 2 + H + 1);
  Canvas.Line(C + H, (ClientHeight - H) div 2, C - 1, (ClientHeight - H) div 2 + H + 1);
  Canvas.Pen.Width := 1;
  { The line along the top. }
  Canvas.Pen.Color := FLine;
  Canvas.Line(0, 0, ClientWidth, 0);
end;

procedure TGittanPanelTabs.MouseMove(Shift: TShiftState; X, Y: integer);
begin
  inherited MouseMove(Shift, X, Y);
  SetHot(TabAt(X, Y));
end;

procedure TGittanPanelTabs.MouseLeave;
begin
  inherited MouseLeave;
  SetHot(-1);
end;

procedure TGittanPanelTabs.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button = mbLeft then
    FPressed := TabAt(X, Y);
end;

procedure TGittanPanelTabs.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  At: integer;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button <> mbLeft then
    Exit;
  At := TabAt(X, Y);
  { A click is a press and a release on the same part: a tab dragged
    to the cross does not close the panel. }
  if At <> FPressed then
    At := -1;
  FPressed := -1;
  if At = HotClose then
  begin
    if Assigned(FOnClose) then
      FOnClose(Self);
  end
  else if At >= 0 then
  begin
    SetIndex(At);
    if Assigned(FOnPick) then
      FOnPick(Self);
  end;
end;

end.
