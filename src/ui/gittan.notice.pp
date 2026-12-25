unit gittan.notice;

{** A notice: a panel in the middle of the form that says what is going
  on, with Gittan's dialog icon (DialogIcon) above a title and the last lines of a
  detail text under it, such as what a pre-push hook writes while it
  runs, or why a push or a commit failed, drawn by a TGittanConsole
  with the colors the hook asks for. Like the popup list and the commit graph
  it is a child of the form, placed over whatever the form shows; unlike
  them it takes no focus until its text is clicked, to select in it, so a
  commit message being typed goes on, and
  it stays when the application goes to the background, so a long hook
  is still in view on coming back.

  A busy notice animates the dots after its title and follows the end
  of its detail. Its icon stands larger and faint, and its edge is drawn
  from the muzzle clockwise around it as far as Progress says; while
  that is unknown, or has stood still for a while, a light runs around
  the edge instead. Finish closes the edge, fills the icon and closes
  the notice. One that is not busy (a report, nkBad for a failure
  with its title in red) shows more lines, which the wheel scrolls, and
  buttons at the bottom right (SetButtons, OnButton with the index; the
  first is the default, filled). Its close button or a click outside
  it closes it.

  The same panel shows what an AI agent answers (PopupMarkdown): Mark
  nmSparkle draws the agent's sparkle in place of Gittan's icon, and the
  answer, Markdown, is drawn under the title by a LazInk page (headings,
  lists, code, links to the browser, any other link to OnLink) as high as its text up to what the
  form has room for, scrolling the rest; its text can be selected and
  copied. A Sticky notice stays until its close button, so a click
  elsewhere does not lose an answer that took a while. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, Forms, ExtCtrls, LCLType,
  InkPage, BGRABitmap, gittan.console, gittan.popuphook;

type
  {** How the notice's title is colored. }
  TGittanNoticeKind = (nkNormal, nkBad);

  {** What stands above the title: Gittan's dialog icon (when SetIcon
    gave one), or the sparkle of the AI features in MarkColor. }
  TGittanNoticeMark = (nmGittan, nmSparkle);

  {** A click on the button at AIndex in SetButtons' list. }
  TGittanNoticeButtonEvent = procedure(Sender: TObject; AIndex: integer) of object;

  {** A click on a link in an answer that is not to the web. }
  TGittanNoticeLinkEvent = procedure(Sender: TObject; const AURL: string) of object;

  { TGittanNotice }

  TGittanNotice = class(TCustomControl)
  private
    FTitle, FDetail, FPlain: string;
    FKind: TGittanNoticeKind;
    FBusy, FCloseHot: boolean;
    FDots: integer;
    FIcon: TIcon;
    FConsole: TGittanConsole;
    FPage: TInkPage;
    FMark: TGittanNoticeMark;
    FMarkColor: TColor;
    FMarkdown, FSticky: boolean;
    FBack, FText, FDim, FHover, FLine, FAccent, FBad: TColor;
    FCloseRect: TRect;
    FTimer: TTimer;
    { The busy icon: where Progress is, how much of the edge is drawn on
      its way there, and the frames that move it, none with less motion asked. }
    FProgress, FLevel: single;
    FFrameTimer: TTimer;
    FLastFrame, FMovedAt, FFinishAt: QWord;
    FFinishing, FStill: boolean;
    FFinishFrom: single;
    FIconRect: TRect;
    { The icon at the size drawn, which each frame is made from, the
      length of its edge, and for each of its pixels how far along the
      edge (0 to 1) it is and how much it belongs to the edge. }
    FMarkSource: TBGRABitmap;
    FEdgeLength: single;
    FAlong, FEdge: array of single;
    { How many detail lines fit. }
    FShown: integer;
    FButtons: TStringArray;
    FButtonRects: array of TRect;
    FHotButton: integer;
    FOnButton: TGittanNoticeButtonEvent;
    FOnLink: TGittanNoticeLinkEvent;
    FHook: TGittanPopupHook;
    { The text had the focus when Close hid the notice, and the user did
      not close it. }
    FTextFocus: boolean;
    procedure SetCloseHot(AValue: boolean);
    procedure SetHotButton(AValue: integer);
    procedure SetTitle(const AValue: string);
    procedure SetDetail(const AValue: string);
    procedure SetBusy(AValue: boolean);
    procedure TimerTimer(Sender: TObject);
    procedure SetProgress(AValue: single);
    procedure FrameTimer(Sender: TObject);
    procedure InvalidateIcon;
    procedure PrepareMark(ASize: integer);
    procedure DrawBusyMark;
    function MarkSize: integer;
    function MaxShown: integer;
    function ButtonAt(X, Y: integer): integer;
    function GetDetailFont: TFont;
    function GetPlainDetail: string;
    function HasMark: boolean;
    procedure SetMark(AValue: TGittanNoticeMark);
    procedure SetMarkColor(AValue: TColor);
    procedure StylePage;
    procedure PageLinkActivate(Sender: TObject; const Link: TInkLinkInfo;
      var Handled: boolean);
    procedure PageResource(Sender: TObject; const URL: string;
      Destination: TStream; var Handled: boolean);
    procedure Outside;
    procedure Reveal;
    procedure Place;
  protected
    procedure Paint; override;
    procedure MouseMove(Shift: TShiftState; X, Y: integer); override;
    procedure MouseLeave; override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
      override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: integer;
      MousePos: TPoint): boolean; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    {** Whether the dialog icon (DialogIcon, the mark) is drawn
      above the title: any icon does, nil draws none. The icon itself is
      not drawn and stays the caller's. }
    procedure SetIcon(AIcon: TIcon);
    {** The palette: AAccent fills the default button, ABad colors the
      title of an nkBad notice. }
    procedure SetColors(ABack, AText, ADim, AHover, ALine, AAccent, ABad: TColor);
    {** Shows the notice with ATitle over ADetail's last lines, in the
      middle of the parent, busy (with the dots moving) when ABusy, and
      without buttons until SetButtons gives some. }
    procedure Popup(const ATitle, ADetail: string; ABusy: boolean;
      AKind: TGittanNoticeKind = nkNormal);
    {** Shows the notice with ATitle over AMarkdown drawn as Markdown, an
      agent's answer: not busy, as high as the text up to the room there
      is, without buttons until SetButtons gives some. Detail is then
      AMarkdown; PlainDetail, for the clipboard, is APlain, or AMarkdown
      when that is empty: the answer as written when AMarkdown has links
      added. }
    procedure PopupMarkdown(const ATitle, AMarkdown: string; const APlain: string = '');
    {** The buttons at the bottom right, the first the default. }
    procedure SetButtons(const ACaptions: array of string);
    procedure Close;
    {** Closes a busy notice whose work went well: the icon's edge closes
      and it stands filled for a moment first, unless the desktop asks for less
      motion. Popup in between starts a new notice. }
    procedure Finish;
    {** Keeps it in the middle when the parent is resized. }
    procedure Recenter;
    property Title: string read FTitle write SetTitle;
    {** The text whose last lines are shown, as a terminal shows it,
      with its colors. }
    property Detail: string read FDetail write SetDetail;
    {** Detail without its escape sequences, for the clipboard. }
    property PlainDetail: string read GetPlainDetail;
    property Busy: boolean read FBusy write SetBusy;
    property Kind: TGittanNoticeKind read FKind;
    {** How far a busy notice's work has come, 0 to 1, which draws
      the icon's edge; below 0 (as Popup leaves it) while nobody knows. It never
      goes back while the notice is up. }
    property Progress: single read FProgress write SetProgress;
    {** What stands above the title; the sparkle needs no SetIcon. }
    property Mark: TGittanNoticeMark read FMark write SetMark;
    {** The sparkle's color. }
    property MarkColor: TColor read FMarkColor write SetMarkColor;
    {** Whether only the close button (and Close) closes it, not a click
      outside it. Set it before the notice shows. }
    property Sticky: boolean read FSticky write FSticky;
    {** The detail's font: the editor's, so a hook's output lines up. }
    property DetailFont: TFont read GetDetailFont;
    property OnButton: TGittanNoticeButtonEvent read FOnButton write FOnButton;
    property OnLink: TGittanNoticeLinkEvent read FOnLink write FOnLink;
  end;

implementation

uses
  Math, LCLIntf, BGRABitmapTypes, gittan.theme, gittan.dialogicon, gittan.motion,
  gittan.reviews;

type
  { The page of an answer, which the notice measures before it shows. }
  TNoticePage = class(TInkPage)
  public
    { The height of the text at the page's width now. }
    function Measure: integer;
  end;

function TNoticePage.Measure: integer;
begin
  InvalidateLayout(0);
  Layout;
  Result := ContentHeight;
end;

const
  Pad = 24;
  Gap = 12;
  Margin = 40;
  BusyWidth = 560;
  ReportWidth = 760;
  IconSize = 48;
  CloseSize = 24;
  BusyLines = 8;
  ReportLines = 18;
  { The most of an answer shown at once; the page scrolls the rest. }
  PageMaxHeight = 640;
  Border = 1;
  DotPause = 400;
  ButtonPadX = 14;
  ButtonPadY = 6;
  ButtonGap = 8;
  { The icon of a busy notice, whose edge needs the room. }
  BusyIconSize = 72;
  { In milliseconds: a frame, how fast the edge nears Progress, how long
    it stands still before the light runs around it, one round of the
    light, and what Finish takes. }
  FrameTime = 33;
  EdgeEase = 180;
  StillAfter = 1500;
  LightTime = 1800;
  FinishEdge = 200;
  FinishFill = 120;
  FinishHold = 250;
  { How much of the icon shows under the edge, the edge's width, and the
    light's tail as a part of the round. }
  FaintAlpha = 0.22;
  EdgeWidth = 1.9;
  LightTail = 0.22;

{ TGittanNotice }

constructor TGittanNotice.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  { Unlike the lists, the notice stays up when Gittan goes to the
    background. }
  FHook := TGittanPopupHook.Create(Self, @Outside, False);
  ControlStyle := ControlStyle + [csOpaque];
  Visible := False;
  FConsole := TGittanConsole.Create(Self);
  FConsole.Parent := Self;
  FConsole.Visible := False;
  FPage := TNoticePage.Create(Self);
  FPage.KeepHistory := False;
  FPage.Parent := Self;
  FPage.Visible := False;
  FPage.BorderStyle := bsNone;
  FPage.TabStop := False;
  FPage.OnLinkActivate := @PageLinkActivate;
  FPage.OnResource := @PageResource;
  FMarkColor := clHighlight;
  FTimer := TTimer.Create(Self);
  FTimer.Enabled := False;
  FTimer.Interval := DotPause;
  FTimer.OnTimer := @TimerTimer;
  FFrameTimer := TTimer.Create(Self);
  FFrameTimer.Enabled := False;
  FFrameTimer.Interval := FrameTime;
  FFrameTimer.OnTimer := @FrameTimer;
  FProgress := -1;
  FDots := 3;
  FHotButton := -1;
  SetColors(clWindow, clWindowText, clGrayText, clBtnFace, clBtnShadow, clHighlight, clRed);
end;

destructor TGittanNotice.Destroy;
begin
  FHook.Hook(False);
  FMarkSource.Free;
  inherited Destroy;
end;

procedure TGittanNotice.SetIcon(AIcon: TIcon);
begin
  FIcon := AIcon;
  Invalidate;
end;

procedure TGittanNotice.SetColors(ABack, AText, ADim, AHover, ALine, AAccent, ABad: TColor);
begin
  FBack := ABack;
  FText := AText;
  FDim := ADim;
  FHover := AHover;
  FLine := ALine;
  FAccent := AAccent;
  FBad := ABad;
  Color := ABack;
  FConsole.SetColors(ABack, AText, ALine, MixColor(AAccent, ABack, 0.65));
  StylePage;
  Invalidate;
end;

{ The page in the notice's colors, its text flush with the title's
  padding; code is shaded toward the text, as in the Markdown preview. }
procedure TGittanNotice.StylePage;

  function Css(AColor: TColor): string;
  var
    c: longint;
  begin
    c := ColorToRGB(AColor);
    Result := Format('#%.2x%.2x%.2x', [Red(c), Green(c), Blue(c)]);
  end;

begin
  if ColorLuminance(FBack) < 0.5 then
    FPage.ColorScheme := icsDark
  else
    FPage.ColorScheme := icsLight;
  FPage.Color := FBack;
  FPage.Font.Color := FText;
  FPage.StyleSheet.Text :=
    'html, body { background: ' + Css(FBack) + '; }' +
    'body { color: ' + Css(FText) + '; font-family: sans-serif; line-height: 1.45; ' +
    'margin: 0 20px 0 0; padding: 0; }' +
    'h1, h2, h3 { margin-top: 0.8em; margin-bottom: 0.3em; }' +
    'h1 { font-size: 1.3em; } h2 { font-size: 1.15em; } h3 { font-size: 1em; }' +
    'p, ul, ol { margin-top: 0; margin-bottom: 0.6em; }' +
    'a { color: ' + Css(FAccent) + '; }' +
    'pre, code { background: ' + Css(MixColor(FBack, FText, 0.08)) + '; }' +
    'code { padding: 0.1em 0; }' +
    'pre code { background: transparent; padding: 0; }';
end;

{ An agent's answer shows no files: it may repeat a path a repository
  planted, and LazInk opens any it names. }
procedure TGittanNotice.PageResource(Sender: TObject; const URL: string;
  Destination: TStream; var Handled: boolean);
begin
  Handled := True;
end;

{ An answer's links to the web go to the browser, any other to OnLink;
  the page itself never leaves the answer. }
procedure TGittanNotice.PageLinkActivate(Sender: TObject; const Link: TInkLinkInfo;
  var Handled: boolean);
begin
  Handled := True;
  if (Pos('https://', LowerCase(Link.URL)) = 1) or (Pos('http://', LowerCase(Link.URL)) = 1) then
    OpenURL(Link.URL)
  else if Assigned(FOnLink) then
    FOnLink(Self, Link.URL);
end;

function TGittanNotice.HasMark: boolean;
begin
  Result := (FMark = nmSparkle) or ((FIcon <> nil) and not FIcon.Empty);
end;

procedure TGittanNotice.SetMark(AValue: TGittanNoticeMark);
begin
  if FMark = AValue then
    Exit;
  FMark := AValue;
  if Visible then
    Place;
  Invalidate;
end;

procedure TGittanNotice.SetMarkColor(AValue: TColor);
begin
  if FMarkColor = AValue then
    Exit;
  FMarkColor := AValue;
  Invalidate;
end;

procedure TGittanNotice.Outside;
begin
  if FSticky then
    Exit;
  Close;
  FTextFocus := False;
end;

function TGittanNotice.GetDetailFont: TFont;
begin
  Result := FConsole.Font;
end;

function TGittanNotice.GetPlainDetail: string;
begin
  if FMarkdown then
    Result := FPlain
  else
    Result := FConsole.PlainText;
end;

procedure TGittanNotice.SetTitle(const AValue: string);
begin
  if FTitle = AValue then
    Exit;
  FTitle := AValue;
  Invalidate;
end;

procedure TGittanNotice.SetDetail(const AValue: string);
begin
  if FDetail = AValue then
    Exit;
  FDetail := AValue;
  if FMarkdown then
  begin
    FPage.LoadMarkdown(TameMarkdown(AValue));
  end
  else
    FConsole.Text := AValue;
  if Visible then
    Place;
  Invalidate;
end;

procedure TGittanNotice.SetBusy(AValue: boolean);
begin
  if FBusy = AValue then
    Exit;
  FBusy := AValue;
  FConsole.FollowEnd := AValue;
  FTimer.Enabled := AValue and Visible;
  FFrameTimer.Enabled := AValue and Visible and not FStill and (FMark = nmGittan) and HasMark;
  if Visible then
    Place;
  Invalidate;
end;

procedure TGittanNotice.TimerTimer(Sender: TObject);
begin
  FDots := FDots mod 3 + 1;
  Invalidate;
end;

procedure TGittanNotice.SetProgress(AValue: single);
begin
  AValue := Min(AValue, 1);
  if AValue <= FProgress then
    Exit;
  FProgress := AValue;
  FMovedAt := GetTickCount64;
  if FStill then
  begin
    FLevel := FProgress;
    InvalidateIcon;
  end;
end;

{ Moves the edge toward Progress, or all around once finishing, whose
  time starts at its first frame: the main thread may be busy before. }
procedure TGittanNotice.FrameTimer(Sender: TObject);
var
  Time: QWord;
begin
  Time := GetTickCount64;
  if FFinishing then
  begin
    if FFinishAt = 0 then
      FFinishAt := Time;
    if (FLevel >= 1) and (Time - FFinishAt >= FinishEdge + FinishFill + FinishHold) then
    begin
      Close;
      Exit;
    end;
    FLevel := FFinishFrom + (1 - FFinishFrom) * Min(1, (Time - FFinishAt) / FinishEdge);
  end
  else if FProgress > FLevel then
    FLevel := FProgress - (FProgress - FLevel) * Exp(-(Time - FLastFrame) / EdgeEase);
  FLastFrame := Time;
  InvalidateIcon;
end;

procedure TGittanNotice.InvalidateIcon;
begin
  if HandleAllocated and not IsRectEmpty(FIconRect) then
    InvalidateRect(Handle, @FIconRect, False);
end;

procedure TGittanNotice.Finish;
begin
  if not Visible or not FBusy or FStill or (FMark <> nmGittan) or not HasMark then
  begin
    Close;
    { The work went well, so no report of it follows (Popup). }
    FBusy := False;
    Exit;
  end;
  if FFinishing then
    Exit;
  FFinishing := True;
  FFinishAt := 0;
  FFinishFrom := FLevel;
  FFrameTimer.Enabled := True;
end;

{ The size the mark is drawn at. }
function TGittanNotice.MarkSize: integer;
begin
  if FBusy and (FMark = nmGittan) then
    Result := Px(BusyIconSize)
  else
    Result := Px(IconSize);
end;

{ The icon at ASize pixels, and its outer edge followed clockwise from
  the middle of its lowest row, pixel by pixel (Moore's neighbors): each
  pixel of the icon takes its place along the edge from the nearest
  pixel of it. A thin stroke, as the antlers', is so drawn along one
  side on the way out and the other on the way back. }
procedure TGittanNotice.PrepareMark(ASize: integer);
const
  { Clockwise from the right, as the screen has it. }
  DX: array[0..7] of integer = (1, 1, 0, -1, -1, -1, 0, 1);
  DY: array[0..7] of integer = (0, 1, 1, 1, 0, -1, -1, -1);
var
  Png: TBGRABitmap;
  Path: array of TPoint;
  Along: array of single;
  Count, X, Y, i, D, First, From, Best, Dist, Nearest: integer;
  Start, At: TPoint;
  Wide: single;

  function Inside(AX, AY: integer): boolean;
  begin
    Result := (AX >= 0) and (AY >= 0) and (AX < ASize) and (AY < ASize) and
      (FMarkSource.GetPixel(AX, AY).alpha >= 128);
  end;

begin
  if (FMarkSource <> nil) and (FMarkSource.Width = ASize) then
    Exit;
  FreeAndNil(FMarkSource);
  Png := TBGRABitmap.Create;
  try
    Png.Assign(DialogIcon(ASize));
    FMarkSource := Png.Resample(ASize, ASize, rmFineResample) as TBGRABitmap;
  finally
    Png.Free;
  end;
  FEdgeLength := 0;
  FAlong := nil;
  FEdge := nil;
  SetLength(FAlong, ASize * ASize);
  SetLength(FEdge, ASize * ASize);

  Start := Point(-1, -1);
  for Y := ASize - 1 downto 0 do
  begin
    First := -1;
    for X := 0 to ASize - 1 do
      if Inside(X, Y) then
      begin
        if First < 0 then
          First := X;
        Start := Point((First + X) div 2, Y);
      end;
    if First >= 0 then
      Break;
  end;
  if (Start.X < 0) or not Inside(Start.X, Start.Y) then
    Exit;

  Path := nil;
  Along := nil;
  SetLength(Path, 4 * ASize * ASize);
  SetLength(Along, Length(Path));
  Count := 0;
  At := Start;
  First := -1;
  { Below the lowest row is outside: the search goes on from there. }
  From := 3;
  while Count < Length(Path) do
  begin
    D := -1;
    for i := 0 to 7 do
      if Inside(At.X + DX[(From + i) and 7], At.Y + DY[(From + i) and 7]) then
      begin
        D := (From + i) and 7;
        Break;
      end;
    { A single pixel, or around and off the same way again. }
    if (D < 0) or (Count > 0) and (At.X = Start.X) and (At.Y = Start.Y) and (D = First) then
      Break;
    if First < 0 then
      First := D;
    Path[Count] := At;
    Along[Count] := FEdgeLength;
    Inc(Count);
    FEdgeLength := FEdgeLength + Sqrt(Sqr(DX[D]) + Sqr(DY[D]));
    At := Point(At.X + DX[D], At.Y + DY[D]);
    From := (D + 7 - (D and 1)) and 7;
  end;
  if (Count = 0) or (FEdgeLength <= 0) then
    Exit;

  Wide := Px(1) * EdgeWidth * GetCanvasScaleFactor;
  for Y := 0 to ASize - 1 do
    for X := 0 to ASize - 1 do
    begin
      if FMarkSource.GetPixel(X, Y).alpha = 0 then
        Continue;
      Best := MaxInt;
      Nearest := 0;
      for i := 0 to Count - 1 do
      begin
        Dist := Sqr(Path[i].X - X) + Sqr(Path[i].Y - Y);
        if Dist < Best then
        begin
          Best := Dist;
          Nearest := i;
        end;
      end;
      FAlong[Y * ASize + X] := Along[Nearest] / FEdgeLength;
      FEdge[Y * ASize + X] := EnsureRange(Wide - Sqrt(Best), 0, 1);
    end;
end;

{ The icon faint, its edge as it is as far around as FLevel, and all of
  it once Finish has closed the edge; the light is a tail running around
  the edge, which shows the faint part and whitens the drawn one. }
procedure TGittanNotice.DrawBusyMark;
var
  Frame: TBGRABitmap;
  Size, X, Y, i: integer;
  Lit: boolean;
  Light, Glow, Drawn, Fill, White, Behind: single;
  P: PBGRAPixel;
  Still: int64;
begin
  Size := Max(1, Round((FIconRect.Right - FIconRect.Left) * GetCanvasScaleFactor));
  PrepareMark(Size);
  Still := GetTickCount64 - FMovedAt;
  if FProgress >= 0 then
    Dec(Still, StillAfter);
  Lit := not FStill and not FFinishing and (Still >= 0);
  Light := 0;
  if Lit then
    Light := (Still mod LightTime) / LightTime;
  Fill := 0;
  if FFinishing and (FFinishAt > 0) then
    Fill := EnsureRange((int64(GetTickCount64 - FFinishAt) - FinishEdge) / FinishFill, 0, 1);
  Frame := FMarkSource.Duplicate as TBGRABitmap;
  try
    for Y := 0 to Size - 1 do
    begin
      P := Frame.ScanLine[Y];
      for X := 0 to Size - 1 do
      begin
        i := Y * Size + X;
        if P^.alpha > 0 then
        begin
          if FLevel >= 1 then
            Drawn := FEdge[i]
          else if FLevel <= 0 then
            Drawn := 0
          else
            Drawn := FEdge[i] * EnsureRange((FLevel - FAlong[i]) * FEdgeLength, 0, 1);
          Drawn := Drawn + (1 - Drawn) * Fill;
          Glow := 0;
          if Lit then
          begin
            Behind := Light - FAlong[i];
            if Behind < 0 then
              Behind := Behind + 1;
            if Behind < LightTail then
              Glow := FEdge[i] * Sqr(1 - Behind / LightTail);
          end;
          White := 0.6 * Glow * Drawn;
          P^.red := Round(P^.red + (255 - P^.red) * White);
          P^.green := Round(P^.green + (255 - P^.green) * White);
          P^.blue := Round(P^.blue + (255 - P^.blue) * White);
          P^.alpha := Round(P^.alpha * (Drawn + (1 - Drawn) *
            (FaintAlpha + (1 - FaintAlpha) * Glow)));
        end;
        Inc(P);
      end;
    end;
    Frame.InvalidateBitmap;
    Frame.Draw(Canvas, FIconRect, False);
  finally
    Frame.Free;
  end;
end;

function TGittanNotice.MaxShown: integer;
begin
  if FBusy then
    Result := BusyLines
  else
    Result := ReportLines;
end;

procedure TGittanNotice.Popup(const ATitle, ADetail: string; ABusy: boolean;
  AKind: TGittanNoticeKind);
var
  GoesOn: boolean;
begin
  { The report of the work a busy notice was up for, which is closed as
    the work ends: what the user selected in its text stays selected, and
    with the focus. In any other notice nothing is. }
  GoesOn := FBusy and not ABusy and not FMarkdown;
  if not Visible and not GoesOn then
    FConsole.ClearSelection;
  GoesOn := GoesOn and FTextFocus;
  { One already up for the same work keeps its edge. }
  if not (Visible and FBusy and ABusy) or FFinishing then
  begin
    FProgress := -1;
    FLevel := 0;
    FMovedAt := GetTickCount64;
  end;
  FTitle := ATitle;
  FDetail := ADetail;
  FBusy := ABusy;
  FKind := AKind;
  FMarkdown := False;
  { The view is at the end, where a failure says what went wrong. }
  FConsole.Text := ADetail;
  FConsole.FollowEnd := ABusy;
  Reveal;
  if GoesOn and (FConsole.SelectedText <> '') and FConsole.CanFocus then
    FConsole.SetFocus;
end;

procedure TGittanNotice.PopupMarkdown(const ATitle, AMarkdown, APlain: string);
begin
  FTitle := ATitle;
  FDetail := AMarkdown;
  FPlain := APlain;
  if FPlain = '' then
    FPlain := AMarkdown;
  FBusy := False;
  FKind := nkNormal;
  FMarkdown := True;
  FPage.Font.Size := Font.Size;
  FPage.LoadMarkdown(TameMarkdown(AMarkdown));
  FPage.ScrollTo(0);
  Reveal;
end;

{ What Popup and PopupMarkdown share once the text is set. }
procedure TGittanNotice.Reveal;
begin
  { For Close, when a click in the text has taken the focus by then. }
  if not FHook.Owns(Screen.ActiveControl) then
    FHook.SaveFocus;
  FButtons := nil;
  FHotButton := -1;
  FCloseHot := False;
  Place;
  Visible := True;
  BringToFront;
  FTimer.Enabled := FBusy;
  FFinishing := False;
  FStill := ReduceMotion;
  FLastFrame := GetTickCount64;
  FFrameTimer.Enabled := FBusy and not FStill and (FMark = nmGittan) and HasMark;
  Invalidate;
  FHook.Hook(not FSticky);
end;

procedure TGittanNotice.SetButtons(const ACaptions: array of string);
var
  i: integer;
begin
  SetLength(FButtons, Length(ACaptions));
  for i := 0 to High(ACaptions) do
    FButtons[i] := ACaptions[i];
  FHotButton := -1;
  if Visible then
    Place;
  Invalidate;
end;

procedure TGittanNotice.Close;
begin
  if not Visible then
    Exit;
  FHook.Hook(False);
  FTextFocus := Screen.ActiveControl = FConsole;
  if FHook.Owns(Screen.ActiveControl) then
    FHook.RestoreFocus;
  FTimer.Enabled := False;
  FFrameTimer.Enabled := False;
  { After Finish no report of the work follows (Popup). }
  if FFinishing then
    FBusy := False;
  FFinishing := False;
  Visible := False;
end;

procedure TGittanNotice.Recenter;
begin
  if Visible then
    Place;
end;

{ In the middle of the parent, as wide as it allows up to BusyWidth or
  ReportWidth, as high as the icon, the title, the rows of the detail and the
  buttons need; the console under the title scrolls those that do
  not fit. }
procedure TGittanNotice.Place;
var
  W, H, TitleHeight, LineHeight, ButtonHeight, Room, X, i, DetailTop, PageHeight: integer;
begin
  if Parent = nil then
    Exit;
  if FBusy then
    W := Px(BusyWidth)
  else
    W := Px(ReportWidth);
  W := Max(240, Min(W, Parent.ClientWidth - 2 * Px(Margin)));
  Canvas.Font := Font;
  ButtonHeight := Canvas.TextHeight('Xg') + 2 * Px(ButtonPadY);
  Canvas.Font.Style := [fsBold];
  Canvas.Font.Size := Max(Font.Size, 13) + 1;
  TitleHeight := Canvas.TextHeight('Xg');
  LineHeight := FConsole.LineHeight;
  H := 2 * Px(Pad) + TitleHeight;
  if HasMark then
    Inc(H, MarkSize + Px(Gap));
  DetailTop := H - Px(Pad) + Px(Gap);
  if Length(FButtons) > 0 then
    Inc(H, Px(Gap) + ButtonHeight);
  Room := Parent.ClientHeight - 2 * Px(Margin) - H - Px(Gap);
  PageHeight := 0;
  if FMarkdown then
  begin
    { The page is measured at the width it gets, before it shows. }
    FShown := 0;
    FPage.Width := W - Px(Pad) - Px(Pad) div 2;
    if FDetail <> '' then
      PageHeight := Max(LineHeight, Min(Min(TNoticePage(FPage).Measure, Px(PageMaxHeight)),
        Room));
    if PageHeight > 0 then
      Inc(H, Px(Gap) + PageHeight);
  end
  else
  begin
    { At the width it gets, which says how many rows a long line takes. }
    FConsole.Width := W - Px(Pad) - Px(Pad) div 2;
    FShown := Max(0, Min(Min(FConsole.RowCount, MaxShown), Room div LineHeight));
    if FShown > 0 then
      Inc(H, Px(Gap) + FShown * LineHeight);
  end;
  SetBounds((Parent.ClientWidth - W) div 2, (Parent.ClientHeight - H) div 2, W, H);
  { The bar goes in the right padding, as far in as the close button. }
  FConsole.SetBounds(Px(Pad), DetailTop, W - Px(Pad) - Px(Pad) div 2, FShown * LineHeight);
  FConsole.Visible := FShown > 0;
  FPage.SetBounds(Px(Pad), DetailTop, W - Px(Pad) - Px(Pad) div 2, PageHeight);
  FPage.Visible := PageHeight > 0;
  FCloseRect := Rect(W - Px(Pad) - Px(CloseSize) + 10, Px(Pad) - Px(CloseSize) div 2 - 2,
    W - Px(Pad) + 10, Px(Pad) + Px(CloseSize) div 2 - 2);
  { The buttons from the right: the first, the default, at the right
    end, as macOS places it. }
  SetLength(FButtonRects, Length(FButtons));
  Canvas.Font := Font;
  X := W - Px(Pad);
  for i := 0 to High(FButtons) do
  begin
    FButtonRects[i] := Rect(X - Canvas.TextWidth(FButtons[i]) - 2 * Px(ButtonPadX),
      H - Px(Pad) - ButtonHeight, X, H - Px(Pad));
    X := FButtonRects[i].Left - Px(ButtonGap);
  end;
end;

function TGittanNotice.ButtonAt(X, Y: integer): integer;
var
  i: integer;
begin
  for i := 0 to High(FButtonRects) do
    if PtInRect(FButtonRects[i], Point(X, Y)) then
      Exit(i);
  Result := -1;
end;

procedure TGittanNotice.SetCloseHot(AValue: boolean);
begin
  if FCloseHot = AValue then
    Exit;
  FCloseHot := AValue;
  Invalidate;
end;

procedure TGittanNotice.SetHotButton(AValue: integer);
begin
  if FHotButton = AValue then
    Exit;
  FHotButton := AValue;
  if AValue >= 0 then
    Cursor := crHandPoint
  else
    Cursor := crDefault;
  Invalidate;
end;

procedure TGittanNotice.MouseMove(Shift: TShiftState; X, Y: integer);
begin
  inherited MouseMove(Shift, X, Y);
  SetCloseHot(PtInRect(FCloseRect, Point(X, Y)));
  SetHotButton(ButtonAt(X, Y));
end;

procedure TGittanNotice.MouseLeave;
begin
  inherited MouseLeave;
  SetCloseHot(False);
  SetHotButton(-1);
end;

procedure TGittanNotice.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  Index: integer;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button <> mbLeft then
    Exit;
  if PtInRect(FCloseRect, Point(X, Y)) then
  begin
    Close;
    FTextFocus := False;
  end
  else
  begin
    Index := ButtonAt(X, Y);
    if (Index >= 0) and Assigned(FOnButton) then
      FOnButton(Self, Index);
  end;
end;

function TGittanNotice.DoMouseWheel(Shift: TShiftState; WheelDelta: integer;
  MousePos: TPoint): boolean;
begin
  { Over the title or the buttons: the console scrolls; an answer's
    page scrolls under the mouse alone. }
  Result := True;
  if not FMarkdown then
    FConsole.Wheel(WheelDelta);
end;

{ The sparkle of the AI features in R: a star of four points, its sides
  drawn in to the middle, and a small one at its top right, as the
  settings' AI page has it, smooth at this size. }
procedure DrawSparkle(ACanvas: TCanvas; const R: TRect; AColor: TColor; AScale: double);
var
  Bmp: TBGRABitmap;
  S: single;

  procedure Star(CX, CY, ALong, AShort: single);
  begin
    Bmp.FillPolyAntialias([PointF(CX, CY - ALong), PointF(CX + AShort, CY - AShort),
      PointF(CX + ALong, CY), PointF(CX + AShort, CY + AShort), PointF(CX, CY + ALong),
      PointF(CX - AShort, CY + AShort), PointF(CX - ALong, CY),
      PointF(CX - AShort, CY - AShort)], ColorToBGRA(ColorToRGB(AColor)));
  end;

begin
  S := Max(1, Round((R.Right - R.Left) * AScale));
  Bmp := TBGRABitmap.Create(Round(S), Round(S));
  try
    Star(S * 0.43, S * 0.57, S * 0.42, S * 0.11);
    Star(S * 0.84, S * 0.16, S * 0.15, S * 0.04);
    Bmp.Draw(ACanvas, R, False);
  finally
    Bmp.Free;
  end;
end;

procedure TGittanNotice.Paint;
var
  X, Y, i: integer;
begin
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := FBack;
  Canvas.FillRect(ClientRect);
  Canvas.Pen.Color := FLine;
  Canvas.Brush.Style := bsClear;
  Canvas.Rectangle(0, 0, Width, Height);
  Y := Px(Pad);

  if HasMark then
  begin
    { The dialogs' mark, not the application icon's tile: for
      the size in device pixels. }
    FIconRect := Bounds((Width - MarkSize) div 2, Y, MarkSize, MarkSize);
    if FMark = nmSparkle then
      DrawSparkle(Canvas, FIconRect, FMarkColor, GetCanvasScaleFactor)
    else if FBusy then
      DrawBusyMark
    else
      Canvas.StretchDraw(FIconRect, DialogIcon(Round(Px(IconSize) * GetCanvasScaleFactor)));
    Inc(Y, MarkSize + Px(Gap));
  end;

  { The dots follow the title without moving it. }
  Canvas.Font := Font;
  Canvas.Font.Style := [fsBold];
  Canvas.Font.Size := Max(Font.Size, 13) + 1;
  if FKind = nkBad then
    Canvas.Font.Color := FBad
  else
    Canvas.Font.Color := FText;
  X := (Width - Canvas.TextWidth(FTitle)) div 2;
  Canvas.TextOut(X, Y, FTitle);
  if FBusy then
    Canvas.TextOut(X + Canvas.TextWidth(FTitle), Y, StringOfChar('.', FDots));

  Canvas.Font := Font;
  for i := 0 to High(FButtons) do
  begin
    with FButtonRects[i] do
    begin
      Canvas.Brush.Style := bsSolid;
      if i = 0 then
      begin
        Canvas.Brush.Color := FAccent;
        Canvas.Pen.Color := FAccent;
        Canvas.Font.Color := clWhite;
      end
      else
      begin
        if i = FHotButton then
          Canvas.Brush.Color := FHover
        else
          Canvas.Brush.Color := FBack;
        Canvas.Pen.Color := FLine;
        Canvas.Font.Color := FText;
      end;
      Canvas.RoundRect(Left, Top, Right, Bottom, Px(8), Px(8));
      Canvas.Brush.Style := bsClear;
      Canvas.TextOut(Left + Px(ButtonPadX), Top + Px(ButtonPadY), FButtons[i]);
    end;
  end;

  if FCloseHot then
  begin
    Canvas.Pen.Style := psClear;
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := FHover;
    Canvas.RoundRect(FCloseRect, Px(6), Px(6));
    Canvas.Pen.Style := psSolid;
    Canvas.Brush.Style := bsClear;
  end;
  Canvas.Pen.Color := FDim;
  Canvas.Pen.Width := Px(2);
  with FCloseRect do
  begin
    Canvas.Line(Left + Px(8), Top + Px(8), Right - Px(8), Bottom - Px(8));
    Canvas.Line(Right - Px(8), Top + Px(8), Left + Px(8), Bottom - Px(8));
  end;
  Canvas.Pen.Width := 1;
end;

end.
