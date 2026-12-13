{ A vertical scroll bar on a Windows memo only while its text overflows.

  The LCL gives a memo WS_VSCROLL for ssAutoVertical as for ssVertical,
  and a multiline EDIT control with that style keeps the bar shown,
  disabled, however short its text: the empty commit message box had
  one. FitMemoScrollBar hides it while every line fits in the control's
  formatting rectangle and shows it again once one does not. The lines
  are counted at the width the control has now, so it settles: lines
  that overflowed without the bar overflow beside it too, and lines that
  fit beside it fit without it.

  The unit uses Windows; umain keeps it behind LCLWin32, so the other
  widgetsets never see it. }
unit gittan.memoscroll;

{$mode objfpc}{$H+}

interface

uses
  StdCtrls;

{** Shows AMemo's vertical scroll bar while its lines do not all fit,
  hides it while they do. }
procedure FitMemoScrollBar(AMemo: TCustomMemo);
{** The height AMemo needs to show all of its lines at the width it
  has, its border with it; 0 when it cannot be told. }
function MemoFullHeight(AMemo: TCustomMemo): integer;

implementation

uses
  Windows, Messages;

procedure FitMemoScrollBar(AMemo: TCustomMemo);
var
  Wnd: HWND;
  DC: HDC;
  OldFont: HGDIOBJ;
  Metrics: TTextMetric;
  Rect: TRect;
  Lines, Fits: integer;
begin
  if not AMemo.HandleAllocated then
    Exit;
  Wnd := AMemo.Handle;
  Lines := SendMessage(Wnd, EM_GETLINECOUNT, 0, 0);
  FillChar(Metrics, SizeOf(Metrics), 0);
  DC := GetDC(Wnd);
  if DC = 0 then
    Exit;
  OldFont := 0;
  try
    OldFont := SelectObject(DC, HGDIOBJ(SendMessage(Wnd, WM_GETFONT, 0, 0)));
    { A failed call leaves no height, which the check below takes for
      one that cannot be told. }
    if not GetTextMetrics(DC, Metrics) then
      Metrics.tmHeight := 0;
  finally
    if OldFont <> 0 then
      SelectObject(DC, OldFont);
    ReleaseDC(Wnd, DC);
  end;
  SendMessage(Wnd, EM_GETRECT, 0, LPARAM(@Rect));
  if Metrics.tmHeight <= 0 then
    Exit;
  Fits := (Rect.Bottom - Rect.Top) div Metrics.tmHeight;
  ShowScrollBar(Wnd, SB_VERT, Lines > Fits);
end;

{ The lines as the control has wrapped them, each as high as the font,
  and what the control keeps around its formatting rectangle. }
function MemoFullHeight(AMemo: TCustomMemo): integer;
var
  Wnd: HWND;
  DC: HDC;
  OldFont: HGDIOBJ;
  Metrics: TTextMetric;
  Rect: TRect;
  Lines: integer;
begin
  Result := 0;
  if not AMemo.HandleAllocated then
    Exit;
  Wnd := AMemo.Handle;
  Lines := SendMessage(Wnd, EM_GETLINECOUNT, 0, 0);
  FillChar(Metrics, SizeOf(Metrics), 0);
  DC := GetDC(Wnd);
  if DC = 0 then
    Exit;
  OldFont := 0;
  try
    OldFont := SelectObject(DC, HGDIOBJ(SendMessage(Wnd, WM_GETFONT, 0, 0)));
    { A failed call leaves no height, which the check below takes for
      one that cannot be told. }
    if not GetTextMetrics(DC, Metrics) then
      Metrics.tmHeight := 0;
  finally
    if OldFont <> 0 then
      SelectObject(DC, OldFont);
    ReleaseDC(Wnd, DC);
  end;
  SendMessage(Wnd, EM_GETRECT, 0, LPARAM(@Rect));
  if (Metrics.tmHeight <= 0) or (Lines <= 0) then
    Exit;
  Result := Lines * Metrics.tmHeight + AMemo.Height - (Rect.Bottom - Rect.Top);
end;

end.
