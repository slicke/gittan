{ Filled shapes with smooth edges.

  Cocoa smooths what a TCanvas fills, GDI on Windows and the LCL's GTK 3
  canvas do not: a pill or a disc drawn with RoundRect or Ellipse there
  has stepped edges, which shows on the status bar's main button and the
  large check of a clean tree. These draw the shape with BGRABitmap's
  antialiasing into a transparent bitmap at the canvas's scale factor
  (2 on a Retina screen) and lay that over the canvas, as the notice's
  sparkle and the avatars are drawn. }
unit gittan.smooth;

{$mode objfpc}{$H+}

interface

uses
  { First, as it has names of Types and Graphics too. }
  {$IFDEF LCLCocoa}MacOSAll,{$ENDIF}
  Types, Graphics;

{** Fills R in AColor with corners rounded as RoundRect's with
  ADiameter: R's height gives a pill. }
procedure SmoothRoundRect(ACanvas: TCanvas; const R: TRect; ADiameter: integer;
  AColor: TColor; AScale: double);

{** Fills the ellipse in R in AColor. }
procedure SmoothEllipse(ACanvas: TCanvas; const R: TRect; AColor: TColor;
  AScale: double);

const
  {** The colors of the authors' tiles (AuthorColorIndex), which a white
    letter reads on in either theme: blue, green, violet, orange, pink,
    teal, red, slate. }
  AuthorTileColors: array[0..7] of TColor = ($D67735, $528C2D, $DF5082, $1668C9,
    $8939BF, $8C8716, $3E45CF, $7B6E63);

{** The tile of an author, ASize across at X, Y: a disc in AColor with
  AGlyph in white, bold in the canvas's font. }
procedure SmoothTile(ACanvas: TCanvas; X, Y, ASize: integer; const AGlyph: string;
  AColor: TColor; AScale: double);

{** A disc ASize across at X, Y in AFill with a check in AInk, its line
  APenWidth wide, as a clean tree shows it. }
procedure SmoothCheckDisc(ACanvas: TCanvas; X, Y, ASize: integer;
  AFill, AInk: TColor; APenWidth: single; AScale: double);

{** A line AWidth wide that leaves AX, AY upright, turns in a quarter
  circle of at most ARadius and reaches BX, BY level. }
procedure SmoothBend(ACanvas: TCanvas; AX, AY, BX, BY, ARadius, AWidth: integer;
  AColor: TColor; AScale: double);

{** Two dots in R that slide together along a line between them, AJoin
  of the way (0 apart at R's ends, 1 met in its middle), then a check
  that takes the place of the met dots, ACheck of it drawn; all in AColor
  (the line in ALine) and faded to AAlpha. }
procedure SmoothMeet(ACanvas: TCanvas; const R: TRect; AJoin, ACheck, AAlpha: single;
  AColor, ALine: TColor; AScale: double);

{** A ring of dashes around X, Y. }
procedure SmoothDashRing(ACanvas: TCanvas; X, Y, ARadius: integer; AWidth: single;
  AColor: TColor; AScale: double);

{** Lays AColor over R, from none of it at the top to all of it at the
  bottom: the end of a text that goes on. }
procedure SmoothFade(ACanvas: TCanvas; const R: TRect; AColor: TColor; AScale: double);

implementation

uses
  {$IFDEF LCLCocoa}CocoaGDIObjects,{$ENDIF}
  Math, BGRABitmap, BGRABitmapTypes;

procedure SmoothTile(ACanvas: TCanvas; X, Y, ASize: integer; const AGlyph: string;
  AColor: TColor; AScale: double);
begin
  SmoothEllipse(ACanvas, Rect(X, Y, X + ASize, Y + ASize), AColor, AScale);
  ACanvas.Font.Style := [fsBold];
  ACanvas.Font.Color := clWhite;
  ACanvas.Brush.Style := bsClear;
  ACanvas.TextOut(X + (ASize - ACanvas.TextWidth(AGlyph)) div 2,
    Y + (ASize - ACanvas.TextHeight(AGlyph)) div 2, AGlyph);
end;

function NewLayer(const R: TRect; AScale: double; out S: single): TBGRABitmap;
begin
  S := Max(AScale, 1);
  Result := TBGRABitmap.Create(Max(1, Round((R.Right - R.Left) * S)),
    Max(1, Round((R.Bottom - R.Top) * S)), BGRAPixelTransparent);
end;

function Pixel(AColor: TColor): TBGRAPixel;
begin
  Result := ColorToBGRA(ColorToRGB(AColor));
end;

procedure SmoothFade(ACanvas: TCanvas; const R: TRect; AColor: TColor; AScale: double);
{$IFDEF LCLCocoa}
{ Filled by the canvas, a row at a time: a bitmap's colors are taken to
  the screen in another color space, and its end would show on what the
  canvas filled in the same color. }
var
  Context: CGContextRef;
  y: integer;
begin
  if (R.Right <= R.Left) or (R.Bottom <= R.Top) then
    Exit;
  Context := TCocoaContext(ACanvas.Handle).CGContext;
  ACanvas.Brush.Style := bsSolid;
  ACanvas.Brush.Color := AColor;
  CGContextSaveGState(Context);
  try
    for y := R.Top to R.Bottom - 1 do
    begin
      CGContextSetAlpha(Context, (y + 1 - R.Top) / (R.Bottom - R.Top));
      ACanvas.FillRect(R.Left, y, R.Right, y + 1);
    end;
  finally
    CGContextRestoreGState(Context);
  end;
end;
{$ELSE}
var
  Bmp: TBGRABitmap;
  S: single;
  P: TBGRAPixel;
  y: integer;
begin
  if (R.Right <= R.Left) or (R.Bottom <= R.Top) then
    Exit;
  Bmp := NewLayer(R, AScale, S);
  try
    P := Pixel(AColor);
    for y := 0 to Bmp.Height - 1 do
    begin
      P.alpha := Round(255 * (y + 1) / Bmp.Height);
      Bmp.SetHorizLine(0, y, Bmp.Width - 1, P);
    end;
    Bmp.Draw(ACanvas, R, False);
  finally
    Bmp.Free;
  end;
end;
{$ENDIF}

procedure SmoothRoundRect(ACanvas: TCanvas; const R: TRect; ADiameter: integer;
  AColor: TColor; AScale: double);
var
  Bmp: TBGRABitmap;
  S, Radius: single;
begin
  if (R.Right <= R.Left) or (R.Bottom <= R.Top) then
    Exit;
  Bmp := NewLayer(R, AScale, S);
  try
    Radius := Min(ADiameter * S / 2, Min(Bmp.Width, Bmp.Height) / 2);
    Bmp.FillRoundRectAntialias(-0.5, -0.5, Bmp.Width - 0.5, Bmp.Height - 0.5,
      Radius, Radius, Pixel(AColor));
    Bmp.Draw(ACanvas, R, False);
  finally
    Bmp.Free;
  end;
end;

procedure SmoothEllipse(ACanvas: TCanvas; const R: TRect; AColor: TColor;
  AScale: double);
var
  Bmp: TBGRABitmap;
  S: single;
begin
  if (R.Right <= R.Left) or (R.Bottom <= R.Top) then
    Exit;
  Bmp := NewLayer(R, AScale, S);
  try
    Bmp.FillEllipseAntialias((Bmp.Width - 1) / 2, (Bmp.Height - 1) / 2,
      Bmp.Width / 2, Bmp.Height / 2, Pixel(AColor));
    Bmp.Draw(ACanvas, R, False);
  finally
    Bmp.Free;
  end;
end;

procedure SmoothCheckDisc(ACanvas: TCanvas; X, Y, ASize: integer;
  AFill, AInk: TColor; APenWidth: single; AScale: double);
var
  Bmp: TBGRABitmap;
  R: TRect;
  S, D, C: single;
begin
  if ASize <= 0 then
    Exit;
  R := Rect(X, Y, X + ASize, Y + ASize);
  Bmp := NewLayer(R, AScale, S);
  try
    D := Bmp.Width;
    C := (D - 1) / 2;
    Bmp.FillEllipseAntialias(C, C, D / 2, D / 2, Pixel(AFill));
    Bmp.LineCap := pecRound;
    Bmp.JoinStyle := pjsRound;
    Bmp.DrawPolyLineAntialias([PointF(D * 0.27, D * 0.5),
      PointF(D * 0.44, D * 0.67), PointF(D * 0.74, D * 0.33)],
      Pixel(AInk), APenWidth * S);
    Bmp.Draw(ACanvas, R, False);
  finally
    Bmp.Free;
  end;
end;

procedure SmoothBend(ACanvas: TCanvas; AX, AY, BX, BY, ARadius, AWidth: integer;
  AColor: TColor; AScale: double);
const
  Steps = 12;
var
  Bmp: TBGRABitmap;
  R: TRect;
  S, Turn, DX, DY, A: single;
  Points: array[0..Steps + 2] of TPointF;
  i: integer;

  { A point of the canvas in the bitmap, whose pixels have their middle
    at whole numbers. }
  function At(X, Y: single): TPointF;
  begin
    Result := PointF((X - R.Left) * S - 0.5, (Y - R.Top) * S - 0.5);
  end;

begin
  { Not past AY, where the next piece of the line begins. }
  R := Rect(Min(AX, BX) - AWidth, Min(AY, BY - AWidth), Max(AX, BX) + AWidth,
    Max(AY, BY + AWidth));
  DX := Sign(BX - AX);
  DY := Sign(BY - AY);
  Turn := Min(ARadius, Min(Abs(BX - AX), Abs(BY - AY)));
  Bmp := NewLayer(R, AScale, S);
  try
    Points[0] := At(AX, AY);
    for i := 0 to Steps do
    begin
      A := Pi / 2 * i / Steps;
      Points[i + 1] := At(AX + DX * Turn * (1 - Cos(A)), BY - DY * Turn * (1 - Sin(A)));
    end;
    Points[Steps + 2] := At(BX, BY);
    Bmp.LineCap := pecFlat;
    Bmp.JoinStyle := pjsRound;
    Bmp.DrawPolyLineAntialias(Points, Pixel(AColor), AWidth * S);
    Bmp.Draw(ACanvas, R, False);
  finally
    Bmp.Free;
  end;
end;

procedure SmoothMeet(ACanvas: TCanvas; const R: TRect; AJoin, ACheck, AAlpha: single;
  AColor, ALine: TColor; AScale: double);
var
  Bmp: TBGRABitmap;
  S, W, H, Dot, Half, CX, CY, Z, L1, L2, D, F: single;
  Ink, Track: TBGRAPixel;
  A, B, C: TPointF;
begin
  if R.IsEmpty then
    Exit;
  Bmp := NewLayer(R, AScale, S);
  try
    W := Bmp.Width;
    H := Bmp.Height;
    CX := (W - 1) / 2;
    CY := (H - 1) / 2;
    Ink := Pixel(AColor);
    Track := Pixel(ALine);
    Ink.alpha := Round(255 * EnsureRange(AAlpha, 0, 1));
    Track.alpha := Ink.alpha;
    Bmp.LineCap := pecRound;
    Bmp.JoinStyle := pjsRound;
    if ACheck <= 0 then
    begin
      Dot := H * 0.2;
      Half := (CX - Dot) * (1 - EnsureRange(AJoin, 0, 1));
      if Half > Dot then
        Bmp.DrawLineAntialias(CX - Half, CY, CX + Half, CY, Track, 1.5 * S);
      Bmp.FillEllipseAntialias(CX - Half, CY, Dot, Dot, Ink);
      Bmp.FillEllipseAntialias(CX + Half, CY, Dot, Dot, Ink);
    end
    else
    begin
      { The check in a square three quarters of the height, its first
        ACheck of the way from the short stroke's top. }
      Z := H * 0.75;
      A := PointF(CX - Z * 0.38, CY + Z * 0.04);
      B := PointF(CX - Z * 0.10, CY + Z * 0.32);
      C := PointF(CX + Z * 0.40, CY - Z * 0.28);
      L1 := Sqrt(Sqr(B.x - A.x) + Sqr(B.y - A.y));
      L2 := Sqrt(Sqr(C.x - B.x) + Sqr(C.y - B.y));
      D := (L1 + L2) * EnsureRange(ACheck, 0, 1);
      if D <= L1 then
      begin
        F := D / L1;
        Bmp.DrawLineAntialias(A.x, A.y, A.x + (B.x - A.x) * F, A.y + (B.y - A.y) * F,
          Ink, 2 * S);
      end
      else
      begin
        F := (D - L1) / L2;
        Bmp.DrawPolyLineAntialias([A, B, PointF(B.x + (C.x - B.x) * F,
          B.y + (C.y - B.y) * F)], Ink, 2 * S);
      end;
    end;
    Bmp.Draw(ACanvas, R, False);
  finally
    Bmp.Free;
  end;
end;

procedure SmoothDashRing(ACanvas: TCanvas; X, Y, ARadius: integer; AWidth: single;
  AColor: TColor; AScale: double);
const
  Dashes = 6;
  Steps = 4;
var
  Bmp: TBGRABitmap;
  R: TRect;
  S, C, A: single;
  Points: array[0..Steps] of TPointF;
  i, k: integer;
begin
  R := Rect(X - ARadius - 1, Y - ARadius - 1, X + ARadius + 1, Y + ARadius + 1);
  Bmp := NewLayer(R, AScale, S);
  try
    C := (Bmp.Width - 1) / 2;
    Bmp.LineCap := pecFlat;
    Bmp.JoinStyle := pjsRound;
    for i := 0 to Dashes - 1 do
    begin
      for k := 0 to Steps do
      begin
        A := 2 * Pi * (i + 0.6 * k / Steps) / Dashes;
        Points[k] := PointF(C + Cos(A) * (ARadius - AWidth / 2) * S,
          C + Sin(A) * (ARadius - AWidth / 2) * S);
      end;
      Bmp.DrawPolyLineAntialias(Points, Pixel(AColor), AWidth * S);
    end;
    Bmp.Draw(ACanvas, R, False);
  finally
    Bmp.Free;
  end;
end;

end.
