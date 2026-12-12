unit gittan.mainbutton;

{** The main button of a section: a pill in the accent with its caption
  in white, as the status bar's Push is, drawn by the program since a
  native button takes no color on Cocoa. Made for Commit in the Commit
  section, which fills its row and says what it would commit ("Commit 2
  Files").

  While there is nothing to do it is not disabled but not Ready: dim,
  and still under the mouse, so its hint can say what is missing and a
  click can lead there (the owner's OnClick looks at Ready itself). A
  caption that does not fit gives way to ShortCaption. It takes the
  focus, with a ring around it, and Space or Return clicks it.

  A Quiet one stands beside the main button for the section's second
  action (Compose beside Commit): the same pill in a tint of the accent
  with its caption in the accent, so the two are told apart by color
  and only one of them calls.

  A screen reader is told it is a button, with the caption as its name
  (the whole caption, never ShortCaption) and the hint as its help, and
  a press clicks it (gittan.access). One not Ready is not told as
  dimmed, as a click still leads somewhere. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, LCLType, LCLIntf, gittan.access;

type

  { TGittanMainButton }

  TGittanMainButton = class(TCustomControl, IGittanAccessible)
  private
    FCaption, FShortCaption: string;
    FReady, FHot, FDown, FQuiet: boolean;
    FBack, FAccent, FText, FDim: TColor;
    procedure SetCaption(const AValue: string);
    procedure SetShortCaption(const AValue: string);
    procedure SetReady(AValue: boolean);
    procedure SetQuiet(AValue: boolean);
    procedure SetHot(AValue: boolean);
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
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
      override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
      override;
    procedure KeyDown(var Key: word; Shift: TShiftState); override;
    procedure DoEnter; override;
    procedure DoExit; override;
    procedure DoAutoAdjustLayout(const AMode: TLayoutAdjustmentPolicy;
      const AXProportion, AYProportion: double); override;
  public
    constructor Create(AOwner: TComponent); override;
    {** What the button stands on, its fill while Ready, and the text
      and the dim text of the form, which the fill and the caption of
      one not Ready are mixed from. }
    procedure SetColors(ABack, AAccent, AText, ADim: TColor);
    property Caption: string read FCaption write SetCaption;
    {** Shown in place of Caption while that does not fit; empty for
      none. }
    property ShortCaption: string read FShortCaption write SetShortCaption;
    {** Whether a click would do something: the accent, else dim. }
    property Ready: boolean read FReady write SetReady;
    {** A tint of the accent in place of the accent, for a second
      button beside the main one. }
    property Quiet: boolean read FQuiet write SetQuiet;
    property OnClick;
  end;

implementation

uses
  gittan.theme, gittan.smooth, gittan.textfit;

const
  ButtonHeight = 26;
  PadX = 12;

{ TGittanMainButton }

constructor TGittanMainButton.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle - [csSetCaption];
  FReady := True;
  TabStop := True;
  Height := Px(ButtonHeight);
  SetColors(clBtnFace, clHighlight, clBtnText, clGrayText);
end;

{ The form scales every control by its DPI after FormCreate, this one's
  height too, which is already the screen's: set it again. }
procedure TGittanMainButton.DoAutoAdjustLayout(const AMode: TLayoutAdjustmentPolicy;
  const AXProportion, AYProportion: double);
begin
  inherited DoAutoAdjustLayout(AMode, AXProportion, AYProportion);
  if AMode = lapAutoAdjustForDPI then
    Height := Px(ButtonHeight);
end;

procedure TGittanMainButton.SetColors(ABack, AAccent, AText, ADim: TColor);
begin
  FBack := ABack;
  FAccent := AAccent;
  FText := AText;
  FDim := ADim;
  Invalidate;
end;

procedure TGittanMainButton.SetCaption(const AValue: string);
begin
  if FCaption = AValue then
    Exit;
  FCaption := AValue;
  InvalidatePreferredSize;
  Invalidate;
  AccessChanged(Self);
end;

procedure TGittanMainButton.CreateWnd;
begin
  inherited CreateWnd;
  AccessAttach(Self);
end;

function TGittanMainButton.AccessCount: integer;
begin
  Result := 1;
end;

function TGittanMainButton.AccessItem(AIndex: integer): TGittanAccessItem;
begin
  Result := Default(TGittanAccessItem);
  Result.Role := garButton;
  Result.Name := FCaption;
  Result.Help := Hint;
  Result.Enabled := Enabled;
end;

function TGittanMainButton.AccessPress(AIndex: integer): boolean;
begin
  Result := Enabled and Visible;
  if Result then
    Click;
end;

procedure TGittanMainButton.SetShortCaption(const AValue: string);
begin
  if FShortCaption = AValue then
    Exit;
  FShortCaption := AValue;
  Invalidate;
end;

procedure TGittanMainButton.SetReady(AValue: boolean);
begin
  if FReady = AValue then
    Exit;
  FReady := AValue;
  Invalidate;
end;

procedure TGittanMainButton.SetQuiet(AValue: boolean);
begin
  if FQuiet = AValue then
    Exit;
  FQuiet := AValue;
  Invalidate;
end;

procedure TGittanMainButton.SetHot(AValue: boolean);
begin
  if FHot = AValue then
    Exit;
  FHot := AValue;
  Invalidate;
end;

procedure TGittanMainButton.CalculatePreferredSize(var PreferredWidth,
  PreferredHeight: integer; WithThemeSpace: boolean);
var
  C: TCanvas;
begin
  C := MeasureCanvas(Font);
  C.Font.Style := [fsBold];
  PreferredWidth := C.TextWidth(FCaption) + 2 * Px(PadX);
  PreferredHeight := Px(ButtonHeight);
end;

procedure TGittanMainButton.Paint;
var
  R: TRect;
  Fill, Ink: TColor;
  Shown: string;
  Room: integer;
begin
  Canvas.Brush.Color := FBack;
  Canvas.FillRect(ClientRect);
  R := ClientRect;
  if FReady and FQuiet then
  begin
    if FDown then
      Fill := MixColor(FBack, FAccent, 0.42)
    else if FHot then
      Fill := MixColor(FBack, FAccent, 0.34)
    else
      Fill := MixColor(FBack, FAccent, 0.24);
    { The accent alone is faint on its own tint. }
    Ink := MixColor(FAccent, FText, 0.35);
  end
  else if FReady then
  begin
    Fill := FAccent;
    if FDown then
      Fill := MixColor(Fill, clBlack, 0.15)
    else if FHot then
      Fill := MixColor(Fill, FText, 0.12);
    Ink := clWhite;
  end
  else
  begin
    Fill := MixColor(FBack, FText, 0.09);
    Ink := MixColor(FBack, FDim, 0.75);
  end;
  { The ring of the focus: the accent around a gap in the back color. }
  if Focused then
  begin
    SmoothRoundRect(Canvas, R, R.Height, MixColor(FBack, FAccent, 0.6), GetCanvasScaleFactor);
    InflateRect(R, -Px(2), -Px(2));
    SmoothRoundRect(Canvas, R, R.Height, FBack, GetCanvasScaleFactor);
    InflateRect(R, -1, -1);
  end;
  SmoothRoundRect(Canvas, R, R.Height, Fill, GetCanvasScaleFactor);
  Canvas.Brush.Style := bsClear;
  Canvas.Font.Assign(Font);
  Canvas.Font.Style := [fsBold];
  Canvas.Font.Color := Ink;
  Room := ClientWidth - Px(PadX);
  Shown := FCaption;
  if (FShortCaption <> '') and (Canvas.TextWidth(Shown) > Room) then
    Shown := FShortCaption;
  Shown := FitTextRight(Canvas, Shown, Room);
  Canvas.TextOut((ClientWidth - Canvas.TextWidth(Shown)) div 2,
    (ClientHeight - Canvas.TextHeight('Ag')) div 2, Shown);
  Canvas.Brush.Style := bsSolid;
end;

procedure TGittanMainButton.MouseEnter;
begin
  inherited MouseEnter;
  SetHot(True);
end;

procedure TGittanMainButton.MouseLeave;
begin
  inherited MouseLeave;
  FDown := False;
  SetHot(False);
end;

procedure TGittanMainButton.MouseDown(Button: TMouseButton; Shift: TShiftState;
  X, Y: integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button = mbLeft then
  begin
    FDown := True;
    Invalidate;
  end;
end;

procedure TGittanMainButton.MouseUp(Button: TMouseButton; Shift: TShiftState;
  X, Y: integer);
begin
  { Click comes from the LCL, for a release inside the control. }
  if FDown then
  begin
    FDown := False;
    Invalidate;
  end;
  inherited MouseUp(Button, Shift, X, Y);
end;

procedure TGittanMainButton.KeyDown(var Key: word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  if ((Key = VK_SPACE) or (Key = VK_RETURN)) and (Shift = []) then
  begin
    Key := 0;
    Click;
  end;
end;

procedure TGittanMainButton.DoEnter;
begin
  inherited DoEnter;
  Invalidate;
end;

procedure TGittanMainButton.DoExit;
begin
  inherited DoExit;
  Invalidate;
end;

end.
