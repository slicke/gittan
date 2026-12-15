unit gittan.repopage;

{** The Repository page: what Gittan shows about the repository itself,
  beside the summary of its changes. Under the name and the path it
  The name comes with the branch after it, as the summary's header has
  it, and what the branch tracks; the path under them, with the date of
  the first commit and the size of the objects. Then the facts
  gittan.repoinfo gathers: tiles, each a count large with its name over
  it and a detail under it (the commits with those of the last week, the
  local branches with how many are merged, the tags with the newest and
  its age, the tracked files with their lines, the submodules with how
  many are behind their remote, in the warning's color), the
  composition of the tracked files (all of them and their lines in the
  heading, one bar split between code, tests, documentation and
  configuration, then a row for each), the
  remotes with a globe for a web address, which is a link, and Edit
  Remotes... at the right of the heading, and the authors with the most
  commits, each with a disc of their initials and a bar in a color of
  the commit graph's lanes that compares their counts. A lone author has
  the disc and the name alone: there is nobody to compare with.

  Between the tiles and those is the activity: a bar per week for the
  last half year, less for a younger repository, with the months under
  them. The heading tells the sum, or the week under the mouse, and a
  click on a week opens the commit graph filtered to it.

  On a wide page the composition is at the left and the remotes and the
  authors at the right of it; on a narrow one they follow each other.

  The tiles and the authors lead on (OnOpenTarget, a fill under the
  mouse, and a chevron in the corner of such a tile): the commits to the commit graph, the branches and the tags to
  their lists, the files to the tree of HEAD, the submodules to their
  pages, an author to the commit graph filtered to them.

  It paints itself in the editor's palette, like the summary, and sizes
  its height to its content so it can sit in the same TScrollBox. While
  the facts are being read it says so under the name, keeping the facts
  read before, so a refresh does not blank the page. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, gittan.repoinfo, gittan.summary;

type
  {** What a tile or an author's row leads to. }
  TGittanRepoTarget = (rtCommits, rtBranches, rtTags, rtFiles, rtSubmodules, rtAuthor,
    rtWeek);
  {** A click on a tile or an author's row: the target, the author's name
    for rtAuthor or the commit graph's filter for rtWeek, and the tile or row in screen coordinates, for a list
    to drop down from. }
  TGittanRepoTargetEvent = procedure(Sender: TObject; ATarget: TGittanRepoTarget;
    const AName: string; const AScreenRect: TRect) of object;

  { TGittanRepoPage }

  TGittanRepoPage = class(TCustomControl)
  private
    FName, FRoot: string;
    FInfo: TGittanRepoInfo;
    FHasInfo, FLoading: boolean;
    FBack, FText, FDim, FHover, FLine, FLink, FBar, FErrorColor, FCard, FWarning: TColor;
    FLaneColors: array of TColor;
    FLinkRects: array of TRect;
    FLinkUrls: array of string;
    FHot: integer;
    FSubmodulesBehind: integer;
    { What the content is painted on: the control's canvas, or the
      measuring one while Layout reads its height. }
    FC: TCanvas;
    FContentHeight: integer;
    { The edges of the column the sections are painted in. }
    FColLeft, FColRight: integer;
    FOnOpenUrl: TGittanOpenUrlEvent;
    FOnEditRemotes: TNotifyEvent;
    FOnOpenTarget: TGittanRepoTargetEvent;
    function LinkAt(X, Y: integer): integer;
    procedure SetHot(AValue: integer);
    function FitLeft(const AText: string; AMaxWidth: integer): string;
    function FitRight(const AText: string; AMaxWidth: integer): string;
    procedure AddLink(const ARect: TRect; const AUrl: string);
    procedure PaintHeading(var Y: integer; const ATitle, ADetail: string);
    procedure PaintAction(ATop: integer; const ACaption, ALink: string);
    procedure PaintRemote(var Y: integer; const ARemote: TGittanRemote; ANameWidth: integer);
    procedure PaintRemotes(var Y: integer);
    procedure PaintAuthors(var Y: integer);
    procedure PaintTiles(var Y: integer);
    function WeekOf(ALink: integer): integer;
    procedure PaintActivity(var Y: integer);
    procedure PaintContributors(var Y: integer);
    procedure PaintComposition(var Y: integer; AAllLines: int64);
    function LaneColor(AIndex: integer): TColor;
    procedure PaintContent;
    procedure Layout;
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure MouseMove(Shift: TShiftState; X, Y: integer); override;
    procedure MouseLeave; override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
      override;
  public
    constructor Create(AOwner: TComponent); override;
    {** The repository shown: its name over its root. Another root
      drops the facts of the one before. }
    procedure SetRepository(const AName, ARoot: string);
    {** The facts, once read. }
    procedure SetInfo(const AInfo: TGittanRepoInfo);
    {** Whether the facts are being read: a note under the name. }
    procedure SetLoading(AValue: boolean);
    {** The palette: the background, the text, the dim text, the fill
      under the mouse, the dividers, the links, the bars of the
      contributors and the error text. }
    procedure SetColors(ABack, AText, ADim, AHover, ALine, ALink, ABar, AError: TColor);
    {** The fill of the tiles. }
    procedure SetCardColor(ACard: TColor);
    {** The color of a tile's detail that asks for something: submodules
      behind their remote. }
    procedure SetWarningColor(AColor: TColor);
    {** How many submodules have newer commits on their remote, as the
      sidebar counts them; 0 when none has or it is not known yet. }
    procedure SetSubmodulesBehind(ACount: integer);
    {** The colors of the contributors, in order: the commit graph's lane
      colors. Without them every bar takes the bar color. }
    procedure SetLaneColors(const AColors: array of TColor);
    {** Makes the control at least AMin high (the height of the box it
      sits in, so its background covers the box), and no higher than its
      content needs beyond that. }
    procedure FitHeight(AMin: integer);
    {** Whether facts are shown. }
    property HasInfo: boolean read FHasInfo;
    {** The root the facts are for. }
    property Root: string read FRoot;
    {** A click on a remote's web address. }
    property OnOpenUrl: TGittanOpenUrlEvent read FOnOpenUrl write FOnOpenUrl;
    {** A click on Edit Remotes... at the right of the remotes' heading. }
    property OnEditRemotes: TNotifyEvent read FOnEditRemotes write FOnEditRemotes;
    {** A click on a tile that leads on or on an author's row; while it
      is set they take a fill under the mouse. }
    property OnOpenTarget: TGittanRepoTargetEvent read FOnOpenTarget write FOnOpenTarget;
  end;

implementation

uses
  Math, DateUtils, LazUTF8, gittan.reviews, gittan.statusbar, gittan.textfit, gittan.theme, gittan.refmark;

resourcestring
  rsRemotes = 'Remotes';
  rsContributors = 'Contributors';
  rsComposition = 'Composition';
  rsActivity = 'Activity';
  rsActivitySum = '%s in %d weeks';
  rsWeekOf = 'week of %s · %s';
  rsOneCommit = '1 commit';
  rsCommitsCount = '%s commits';
  rsOneFileCount = '1 file';
  rsFilesCount = '%s files';
  rsOneLine = '1 line';
  rsLinesCount = '%s lines';
  rsCommitsLabel = 'Commits';
  rsBranchesLabel = 'Branches';
  rsTagsLabel = 'Tags';
  rsFilesLabel = 'Files';
  rsSubmodulesLabel = 'Submodules';
  rsUpstreamOf = 'tracks %s';
  rsNoUpstream = 'no upstream';
  rsSince = 'since %s';
  rsWeekCommits = '%s in the last week';
  rsMergedBranches = '%s merged';
  rsSubmodulesBehind = '%s behind';
  rsLastCommit = 'last commit %s';
  rsLocal = 'local';
  rsRemoteBranches = '%s remote';
  rsNoTags = 'none yet';
  rsObjects = '%s of objects';
  rsCheckedIn = 'in .gitmodules';
  rsPushUrl = 'pushes to %s';
  rsNoRemotes = 'No remotes';
  rsEditRemotes = 'Edit Remotes…';
  rsAuthors = '%s authors';
  rsLoading = 'Reading the repository…';
  rsNone = 'none';
  rsDetached = 'detached';

const
  { The link of Edit Remotes..., told apart from a web address, and the
    links of the tiles (the target's ordinal after it) and the authors
    (the name after it). }
  EditRemotesLink = 'gittan:remotes';
  TileLink = 'gittan:tile:';
  AuthorLink = 'gittan:author:';
  WeekLink = 'gittan:week:';
  Pad = 24;
  Gap = 12;
  RowHeight = 26;
  TitleFontSize = 20;
  BarHeight = 6;
  BarWidth = 360;
  MaxNameWidth = 240;
  { The tiles: their least width, the gap between them, the padding in
    them, the corner radius and the size of the count. }
  TileMinWidth = 150;
  TileGap = 10;
  TilePadX = 14;
  TilePadY = 10;
  TileRadius = 12;
  TileValueSize = 18;
  { The disc of a contributor's initials, and the rows of the lists. }
  AvatarSize = 24;
  ContributorRow = 34;
  RemoteRow = 30;
  DotSize = 8;
  { The bar of the composition, and the sections' columns: side by side
    when each gets at least ColumnMinWidth, ColumnGap apart. }
  StackHeight = 10;
  { The tallest bar of the activity. }
  ActivityHeight = 56;
  ColumnMinWidth = 400;
  ColumnGap = 32;

{ TGittanRepoPage }

constructor TGittanRepoPage.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  FHot := -1;
  Align := alTop;
  SetColors(clWindow, clWindowText, clGrayText, clBtnFace, clBtnShadow, clHighlight,
    clHighlight, clRed);
  FCard := clBtnFace;
  FWarning := clWindowText;
end;

procedure TGittanRepoPage.SetWarningColor(AColor: TColor);
begin
  FWarning := AColor;
  Invalidate;
end;

procedure TGittanRepoPage.SetSubmodulesBehind(ACount: integer);
begin
  if FSubmodulesBehind = ACount then
    Exit;
  FSubmodulesBehind := ACount;
  Invalidate;
end;

procedure TGittanRepoPage.SetCardColor(ACard: TColor);
begin
  FCard := ACard;
  Invalidate;
end;

procedure TGittanRepoPage.SetLaneColors(const AColors: array of TColor);
var
  i: integer;
begin
  SetLength(FLaneColors, Length(AColors));
  for i := 0 to High(AColors) do
    FLaneColors[i] := AColors[i];
  Invalidate;
end;

function TGittanRepoPage.LaneColor(AIndex: integer): TColor;
begin
  if Length(FLaneColors) = 0 then
    Result := FBar
  else
    Result := FLaneColors[AIndex mod Length(FLaneColors)];
end;

procedure TGittanRepoPage.SetRepository(const AName, ARoot: string);
begin
  if FRoot <> ARoot then
  begin
    FHasInfo := False;
    FInfo := Default(TGittanRepoInfo);
  end;
  FName := AName;
  FRoot := ARoot;
  Layout;
end;

procedure TGittanRepoPage.SetInfo(const AInfo: TGittanRepoInfo);
begin
  FInfo := AInfo;
  FHasInfo := True;
  FLoading := False;
  FHot := -1;
  Layout;
end;

procedure TGittanRepoPage.SetLoading(AValue: boolean);
begin
  if FLoading = AValue then
    Exit;
  FLoading := AValue;
  Layout;
end;

procedure TGittanRepoPage.SetColors(ABack, AText, ADim, AHover, ALine, ALink, ABar,
  AError: TColor);
begin
  FBack := ABack;
  FText := AText;
  FDim := ADim;
  FHover := AHover;
  FLine := ALine;
  FLink := ALink;
  FBar := ABar;
  FErrorColor := AError;
  Color := ABack;
  Invalidate;
end;

procedure TGittanRepoPage.FitHeight(AMin: integer);
begin
  Constraints.MinHeight := AMin;
  Layout;
end;

{ The content painted on the measuring canvas, for its height: the height
  is set here, never in Paint, where a change leaves Cocoa's scroll box
  scrolled wrong. }
procedure TGittanRepoPage.Layout;
var
  H: integer;
begin
  if (Parent = nil) or (Width <= 0) then
    Exit;
  FC := MeasureCanvas(Font);
  PaintContent;
  H := Max(FContentHeight, Constraints.MinHeight);
  if Height <> H then
    Height := H;
  Invalidate;
end;

procedure TGittanRepoPage.Resize;
begin
  inherited Resize;
  Layout;
end;

function TGittanRepoPage.LinkAt(X, Y: integer): integer;
var
  i: integer;
begin
  for i := 0 to High(FLinkRects) do
    if PtInRect(FLinkRects[i], Point(X, Y)) then
      Exit(i);
  Result := -1;
end;

procedure TGittanRepoPage.SetHot(AValue: integer);
begin
  if FHot = AValue then
    Exit;
  FHot := AValue;
  { A week without commits tells so, but leads nowhere. }
  if (AValue < 0) or ((WeekOf(AValue) >= 0) and (FInfo.Weeks[WeekOf(AValue)] = 0)) then
    Cursor := crDefault
  else
    Cursor := crHandPoint;
  Invalidate;
end;

{ AText cut from the left with an ellipsis until it fits AMaxWidth, so a
  long path keeps its end, which is the part that tells. }
function TGittanRepoPage.FitLeft(const AText: string; AMaxWidth: integer): string;
begin
  Result := FitTextLeft(FC, AText, AMaxWidth);
end;

{ AText cut at the end with an ellipsis until it fits AMaxWidth. }
function TGittanRepoPage.FitRight(const AText: string; AMaxWidth: integer): string;
begin
  Result := FitTextRight(FC, AText, AMaxWidth);
end;

procedure TGittanRepoPage.AddLink(const ARect: TRect; const AUrl: string);
begin
  SetLength(FLinkRects, Length(FLinkRects) + 1);
  SetLength(FLinkUrls, Length(FLinkUrls) + 1);
  FLinkRects[High(FLinkRects)] := ARect;
  FLinkUrls[High(FLinkUrls)] := AUrl;
end;

function FilesText(ACount: integer): string;
begin
  if ACount = 1 then
    Result := rsOneFileCount
  else
    Result := Format(rsFilesCount, [GroupDigits(ACount)]);
end;

function LinesText(ACount: int64): string;
begin
  if ACount = 1 then
    Result := rsOneLine
  else
    Result := Format(rsLinesCount, [GroupDigits(ACount)]);
end;

{ A dim title with a dim detail after it, over a divider. }
procedure TGittanRepoPage.PaintHeading(var Y: integer; const ATitle, ADetail: string);
var
  TextH, X: integer;
begin
  Inc(Y, Px(Pad));
  FC.Font := Font;
  FC.Font.Style := [fsBold];
  FC.Font.Color := FDim;
  FC.Brush.Style := bsClear;
  TextH := FC.TextHeight('Xg');
  FC.TextOut(FColLeft, Y, ATitle);
  X := FColLeft + FC.TextWidth(ATitle);
  FC.Font.Style := [];
  if ADetail <> '' then
    FC.TextOut(X + Px(Gap) div 2, Y, ADetail);
  Inc(Y, TextH + Px(Gap) div 2);
  FC.Pen.Style := psSolid;
  FC.Pen.Color := FLine;
  FC.Line(FColLeft, Y, FColRight, Y);
  Inc(Y, Px(Gap) div 2);
end;

{ ACaption as a link at the right edge, on the line of a heading whose
  text starts at ATop. }
procedure TGittanRepoPage.PaintAction(ATop: integer; const ACaption, ALink: string);
var
  R: TRect;
begin
  FC.Font := Font;
  FC.Brush.Style := bsClear;
  R := Rect(FColRight - FC.TextWidth(ACaption), ATop, FColRight,
    ATop + FC.TextHeight('Xg'));
  AddLink(R, ALink);
  FC.Font.Color := FLink;
  if FHot = High(FLinkRects) then
    FC.Font.Style := [fsUnderline];
  FC.TextOut(R.Left, R.Top, ACaption);
  FC.Font.Style := [];
end;

{ A remote: a globe for a web address, else a folder, the name in bold
  in a column ANameWidth wide, then the URL, a link when it is a web
  address; a push URL of its own goes dimmed on a line under it. }
procedure TGittanRepoPage.PaintRemote(var Y: integer; const ARemote: TGittanRemote;
  ANameWidth: integer);
var
  TextH, TextY, X, IconW: integer;
  Shown: string;
  R: TRect;
begin
  FC.Font := Font;
  FC.Brush.Style := bsClear;
  TextH := FC.TextHeight('Xg');
  TextY := Y + (Px(RemoteRow) - TextH) div 2;
  IconW := TextH - 4 + 6;
  if ARemote.Web <> '' then
    DrawStatusIcon(FC, HintLink, FColLeft, TextY, TextH, FDim)
  else
    DrawStatusIcon(FC, HintFolder, FColLeft, TextY, TextH, FDim);
  FC.Pen.Width := 1;
  FC.Brush.Style := bsClear;
  X := FColLeft + IconW;
  FC.Font.Style := [fsBold];
  FC.Font.Color := FText;
  FC.TextOut(X, TextY, FitRight(ARemote.Name, ANameWidth - Px(Gap)));
  FC.Font.Style := [];
  Inc(X, ANameWidth);
  Shown := FitRight(ARemote.Url, FColRight - X);
  if ARemote.Web <> '' then
  begin
    R := Rect(X, TextY, X + FC.TextWidth(Shown), TextY + TextH);
    AddLink(R, ARemote.Web);
    FC.Font.Color := FLink;
    if FHot = High(FLinkRects) then
      FC.Font.Style := [fsUnderline];
  end
  else
    FC.Font.Color := FText;
  FC.TextOut(X, TextY, Shown);
  FC.Font.Style := [];
  Inc(Y, Px(RemoteRow));
  if (ARemote.PushUrl <> '') and (ARemote.PushUrl <> ARemote.Url) then
  begin
    FC.Font.Color := FDim;
    FC.TextOut(X, Y - 4, FitRight(Format(rsPushUrl, [ARemote.PushUrl]), FColRight - X));
    Inc(Y, TextH + 2);
  end;
end;

{ The tiles: as many in a row as fit at TileMinWidth, the rows as even
  as they can be. Each has its name dimmed, the count large and a
  detail dimmed under it, and a chevron at the right of the name when it
  leads on. }
procedure TGittanRepoPage.PaintTiles(var Y: integer);
var
  Labels, Values, Details: array of string;
  Targets: array of integer;
  n, MaxCols, Rows, Cols, TileW, TileH, BodyH, ValueH, i, X, TileY, Inner,
    LabelW, CX, CY, Arm, WarnTile: integer;
  Detail: string;
  AllLines: int64;
  Cat: TGittanFileCategory;
  Leads: boolean;
  R: TRect;

  { ATarget -1 for a tile that leads nowhere. }
  procedure Add(const ALabel, AValue, ADetail: string; ATarget: integer);
  begin
    SetLength(Labels, Length(Labels) + 1);
    SetLength(Values, Length(Values) + 1);
    SetLength(Details, Length(Details) + 1);
    SetLength(Targets, Length(Targets) + 1);
    Labels[High(Labels)] := ALabel;
    Values[High(Values)] := AValue;
    Details[High(Details)] := ADetail;
    Targets[High(Targets)] := ATarget;
  end;

  { Leads on only when the repository has a commit. }
  function WithCommits(ATarget: TGittanRepoTarget): integer;
  begin
    if FInfo.Commits > 0 then
      Result := Ord(ATarget)
    else
      Result := -1;
  end;

begin
  Labels := nil;
  Values := nil;
  Details := nil;
  Targets := nil;
  WarnTile := -1;
  if FInfo.WeekCommits > 0 then
    Detail := Format(rsWeekCommits, [GroupDigits(FInfo.WeekCommits)])
  else if FInfo.LastCommit > 0 then
    Detail := Format(rsLastCommit, [RelativeAge(FInfo.LastCommit, LocalTimeToUniversal(Now))])
  else
    Detail := '';
  Add(rsCommitsLabel, GroupDigits(FInfo.Commits), Detail, WithCommits(rtCommits));
  if FInfo.MergedBranches > 0 then
    Detail := Format(rsMergedBranches, [GroupDigits(FInfo.MergedBranches)])
  else
    Detail := rsLocal;
  Add(rsBranchesLabel, GroupDigits(FInfo.LocalBranches), Detail + ' · ' +
    Format(rsRemoteBranches, [GroupDigits(FInfo.RemoteBranches)]), Ord(rtBranches));
  if Length(FInfo.NewestTags) = 0 then
    Detail := rsNoTags
  else
  begin
    Detail := FInfo.NewestTags[0].Name;
    if FInfo.NewestTags[0].Date > 0 then
      Detail := Detail + ' · ' + RelativeAge(FInfo.NewestTags[0].Date, LocalTimeToUniversal(Now));
  end;
  Add(rsTagsLabel, GroupDigits(FInfo.Tags), Detail, WithCommits(rtTags));
  AllLines := 0;
  for Cat := Low(Cat) to High(Cat) do
    Inc(AllLines, FInfo.Composition[Cat].Lines);
  Add(rsFilesLabel, GroupDigits(FInfo.Files), LinesText(AllLines), WithCommits(rtFiles));
  if FInfo.Submodules > 0 then
  begin
    Detail := rsCheckedIn;
    if FSubmodulesBehind > 0 then
    begin
      Detail := Format(rsSubmodulesBehind, [GroupDigits(FSubmodulesBehind)]);
      WarnTile := Length(Labels);
    end;
    Add(rsSubmodulesLabel, GroupDigits(FInfo.Submodules), Detail, Ord(rtSubmodules));
  end;

  n := Length(Labels);
  MaxCols := Max(1, (Width - 2 * Px(Pad) + Px(TileGap)) div (Px(TileMinWidth) + Px(TileGap)));
  Rows := (n + MaxCols - 1) div MaxCols;
  Cols := (n + Rows - 1) div Rows;
  TileW := (Width - 2 * Px(Pad) - (Cols - 1) * Px(TileGap)) div Cols;
  FC.Font := Font;
  BodyH := FC.TextHeight('Xg');
  FC.Font.Size := TileValueSize;
  FC.Font.Style := [fsBold];
  ValueH := FC.TextHeight('Xg');
  TileH := 2 * Px(TilePadY) + 2 * BodyH + ValueH + 2;
  for i := 0 to n - 1 do
  begin
    X := Px(Pad) + (i mod Cols) * (TileW + Px(TileGap));
    TileY := Y + (i div Cols) * (TileH + Px(TileGap));
    R := Rect(X, TileY, X + TileW, TileY + TileH);
    FC.Pen.Style := psClear;
    FC.Brush.Style := bsSolid;
    FC.Brush.Color := FCard;
    Leads := (Targets[i] >= 0) and Assigned(FOnOpenTarget);
    if Leads then
    begin
      if FHot = Length(FLinkRects) then
        FC.Brush.Color := FHover;
      AddLink(R, TileLink + IntToStr(Targets[i]));
    end;
    FC.RoundRect(R, Px(TileRadius), Px(TileRadius));
    FC.Pen.Style := psSolid;
    FC.Brush.Style := bsClear;
    Inner := TileW - 2 * Px(TilePadX);
    FC.Font := Font;
    FC.Font.Color := FDim;
    LabelW := Inner;
    if Leads then
    begin
      Arm := Px(3);
      CX := X + TileW - Px(TilePadX);
      CY := TileY + Px(TilePadY) + BodyH div 2;
      FC.Pen.Color := FDim;
      FC.Pen.Width := 1;
      FC.Polyline([Point(CX - Arm, CY - Arm), Point(CX, CY), Point(CX - Arm, CY + Arm)]);
      Dec(LabelW, Arm + Px(Gap) div 2);
    end;
    FC.TextOut(X + Px(TilePadX), TileY + Px(TilePadY), FitRight(Labels[i], LabelW));
    FC.Font.Size := TileValueSize;
    FC.Font.Style := [fsBold];
    FC.Font.Color := FText;
    FC.TextOut(X + Px(TilePadX), TileY + Px(TilePadY) + BodyH, FitRight(Values[i], Inner));
    FC.Font := Font;
    if i = WarnTile then
      FC.Font.Color := FWarning
    else
      FC.Font.Color := FDim;
    if Details[i] <> '' then
      FC.TextOut(X + Px(TilePadX), TileY + Px(TilePadY) + BodyH + ValueH + 2,
        FitRight(Details[i], Inner));
  end;
  Inc(Y, Rows * TileH + (Rows - 1) * Px(TileGap));
end;

{ The week of the link ALink, -1 when it is none of a week. }
function TGittanRepoPage.WeekOf(ALink: integer): integer;
begin
  Result := -1;
  if (ALink >= 0) and (ALink <= High(FLinkUrls)) and
    (Copy(FLinkUrls[ALink], 1, Length(WeekLink)) = WeekLink) then
    Result := StrToIntDef(Copy(FLinkUrls[ALink], Length(WeekLink) + 1, MaxInt), -1);
  if Result > High(FInfo.Weeks) then
    Result := -1;
end;

{ The heading, with the sum or the week under the mouse, then a bar per
  week as high as its commits against the busiest week's, a stub for a
  week without any, and each month's name under its first week. }
procedure TGittanRepoPage.PaintActivity(var Y: integer);
var
  n, i, Sum, Most, Hot, X0, X1, BarH, Base, LabelRight, TextH: integer;
  Detail, Month: string;
  R: TRect;

  function CommitsText(ACount: integer): string;
  begin
    if ACount = 1 then
      Result := rsOneCommit
    else
      Result := Format(rsCommitsCount, [GroupDigits(ACount)]);
  end;

  function EdgeOf(AWeek: integer): integer;
  begin
    Result := FColLeft + (FColRight - FColLeft) * AWeek div n;
  end;

begin
  n := Length(FInfo.Weeks);
  Sum := 0;
  Most := 0;
  for i := 0 to n - 1 do
  begin
    Inc(Sum, FInfo.Weeks[i]);
    Most := Max(Most, FInfo.Weeks[i]);
  end;
  { The weeks' links come right after those painted before. }
  Hot := FHot - Length(FLinkRects);
  if (Hot < 0) or (Hot >= n) then
    Hot := -1;
  if Hot >= 0 then
    Detail := Format(rsWeekOf, [FormatDateTime('d mmm yyyy', FInfo.FirstWeek + 7 * Hot),
      CommitsText(FInfo.Weeks[Hot])])
  else
    Detail := Format(rsActivitySum, [CommitsText(Sum), n]);
  PaintHeading(Y, rsActivity, Detail);
  Inc(Y, Px(Gap) div 2);
  FC.Font := Font;
  TextH := FC.TextHeight('Xg');
  Base := Y + Px(ActivityHeight);
  LabelRight := FColLeft;
  for i := 0 to n - 1 do
  begin
    X0 := EdgeOf(i);
    X1 := EdgeOf(i + 1);
    R := Rect(X0, Y, X1, Base);
    AddLink(R, WeekLink + IntToStr(i));
    FC.Pen.Style := psClear;
    FC.Brush.Style := bsSolid;
    if i = Hot then
    begin
      FC.Brush.Color := FHover;
      FC.FillRect(R);
    end;
    R := Rect(X0 + Px(2), Base - Px(2), X1 - Px(2), Base);
    if FInfo.Weeks[i] = 0 then
    begin
      FC.Brush.Color := FLine;
      FC.FillRect(R);
    end
    else
    begin
      BarH := Max(Px(4), Round(Px(ActivityHeight) * FInfo.Weeks[i] / Most));
      R.Top := Base - BarH;
      FC.Brush.Color := FBar;
      FC.RoundRect(R, Px(4), Px(4));
    end;
    FC.Pen.Style := psSolid;
    FC.Brush.Style := bsClear;
    { The first week has its month too, unless the next one's name
      would run into it. }
    if (i = 0) or (MonthOf(FInfo.FirstWeek + 7 * i) <> MonthOf(FInfo.FirstWeek + 7 * (i - 1))) then
    begin
      Month := FormatDateTime('mmm', FInfo.FirstWeek + 7 * i);
      if (X0 >= LabelRight) and (X0 + FC.TextWidth(Month) <= FColRight) then
      begin
        FC.Font.Color := FDim;
        FC.TextOut(X0 + Px(2), Base + Px(4), Month);
        LabelRight := X0 + FC.TextWidth(Month) + Px(Gap);
      end;
    end;
  end;
  Y := Base + Px(4) + TextH;
end;

{ A row per author: a disc with their initials in their color, the name,
  a bar in the same color against the most commits of any of them, and
  the count at the right edge with the share of all commits dimmed. }
procedure TGittanRepoPage.PaintContributors(var Y: integer);
var
  i, Most, TextH, TextY, NameCol, X, BarX, BarRight, BarW, ShareW, CountW,
    CenterY, InitialsH: integer;
  Count, Share, Mark: string;
  R: TRect;
begin
  FC.Font := Font;
  TextH := FC.TextHeight('Xg');
  Most := 0;
  NameCol := 0;
  for i := 0 to High(FInfo.Contributors) do
  begin
    Most := Max(Most, FInfo.Contributors[i].Commits);
    NameCol := Max(NameCol, FC.TextWidth(FInfo.Contributors[i].Name));
  end;
  NameCol := Min(NameCol, Px(MaxNameWidth)) + 2 * Px(Gap);
  ShareW := FC.TextWidth('100%');
  for i := 0 to High(FInfo.Contributors) do
  begin
    CenterY := Y + Px(ContributorRow) div 2;
    TextY := CenterY - TextH div 2;
    { The row leads to the author's commits, filled under the mouse. }
    if Assigned(FOnOpenTarget) then
    begin
      R := Rect(FColLeft - 6, Y + 1, FColRight + 6, Y + Px(ContributorRow) - 1);
      if FHot = Length(FLinkRects) then
      begin
        FC.Pen.Style := psClear;
        FC.Brush.Style := bsSolid;
        FC.Brush.Color := FHover;
        FC.RoundRect(R, 8, 8);
        FC.Pen.Style := psSolid;
        FC.Brush.Style := bsClear;
      end;
      AddLink(R, AuthorLink + FInfo.Contributors[i].Name);
    end;
    { The disc and the initials, in the background color so they read
      on the lighter hues of a dark theme and the deeper of a light one. }
    FC.Pen.Style := psClear;
    FC.Brush.Style := bsSolid;
    FC.Brush.Color := LaneColor(i);
    FC.Ellipse(FColLeft, CenterY - Px(AvatarSize) div 2, FColLeft + Px(AvatarSize),
      CenterY + Px(AvatarSize) div 2);
    FC.Pen.Style := psSolid;
    FC.Brush.Style := bsClear;
    Mark := Initials(FInfo.Contributors[i].Name);
    FC.Font.Size := Max(8, Font.Size - 3);
    if Font.Size <= 0 then
      FC.Font.Size := 9;
    FC.Font.Style := [fsBold];
    FC.Font.Color := FBack;
    InitialsH := FC.TextHeight(Mark);
    FC.TextOut(FColLeft + (Px(AvatarSize) - FC.TextWidth(Mark)) div 2,
      CenterY - InitialsH div 2, Mark);
    FC.Font := Font;
    FC.Brush.Style := bsClear;

    X := FColLeft + Px(AvatarSize) + Px(Gap);
    FC.Font.Color := FText;
    FC.TextOut(X, TextY, FitRight(FInfo.Contributors[i].Name, NameCol - Px(Gap)));
    if FInfo.Authors = 1 then
    begin
      Inc(Y, Px(ContributorRow));
      Continue;
    end;

    { The bar, left out when there is no room for it, then the count and
      the share right after it, in columns of their own. }
    BarX := X + NameCol;
    BarRight := FColRight - ShareW - 2 * Px(Gap) - FC.TextWidth('00 000');
    BarW := Min(Px(BarWidth), BarRight - BarX);
    if BarW < 40 then
      BarW := 0;
    if FInfo.Commits > 0 then
      Share := IntToStr(Round(FInfo.Contributors[i].Commits * 100 / FInfo.Commits)) + '%'
    else
      Share := '';
    Count := GroupDigits(FInfo.Contributors[i].Commits);
    CountW := FC.TextWidth(Count);
    X := BarX + BarW + Px(Gap) + FC.TextWidth('00 000');
    FC.Font.Color := FText;
    FC.TextOut(X - CountW, TextY, Count);
    FC.Font.Color := FDim;
    FC.TextOut(X + Px(Gap) + ShareW - FC.TextWidth(Share), TextY, Share);

    if BarW > 0 then
    begin
      R := Rect(BarX, CenterY - Px(BarHeight) div 2, BarX + BarW, CenterY + Px(BarHeight) div 2);
      FC.Pen.Style := psClear;
      FC.Brush.Style := bsSolid;
      FC.Brush.Color := FHover;
      FC.RoundRect(R, Px(BarHeight), Px(BarHeight));
      if Most > 0 then
      begin
        R.Right := BarX + Max(Px(BarHeight), BarW * FInfo.Contributors[i].Commits div Most);
        FC.Brush.Color := LaneColor(i);
        FC.RoundRect(R, Px(BarHeight), Px(BarHeight));
      end;
      FC.Pen.Style := psSolid;
      FC.Brush.Style := bsClear;
    end;
    Inc(Y, Px(ContributorRow));
  end;
end;

{ The tracked files' lines: one bar over the column, split between the
  categories in their colors, then a row per category with a dot in its
  color, the files dimmed, the lines and the share. The columns stand
  close together, so a row is read without a line to follow. }
procedure TGittanRepoPage.PaintComposition(var Y: integer; AAllLines: int64);
const
  SegmentGap = 2;
var
  Cat, Largest: TGittanFileCategory;
  SegW: array[TGittanFileCategory] of integer;
  TextH, NameX, NameCol, FilesCol, LinesW, LinesRight, ShareW, Room, Used, X, H,
    CenterY, TextY, Percent: integer;
  Share, Lines: string;
begin
  FC.Font := Font;
  TextH := FC.TextHeight('Xg');
  if AAllLines > 0 then
  begin
    { Each part at least as wide as the bar is high, so a small one can
      be seen; the largest gives up what that takes. }
    H := Px(StackHeight);
    Room := FColRight - FColLeft + Px(SegmentGap);
    for Cat := Low(Cat) to High(Cat) do
      if FInfo.Composition[Cat].Lines > 0 then
        Dec(Room, Px(SegmentGap));
    Used := 0;
    Largest := Low(Cat);
    for Cat := Low(Cat) to High(Cat) do
    begin
      SegW[Cat] := 0;
      if FInfo.Composition[Cat].Lines > 0 then
        SegW[Cat] := Max(H, Round(Room * FInfo.Composition[Cat].Lines / AAllLines));
      Inc(Used, SegW[Cat]);
      if FInfo.Composition[Cat].Lines > FInfo.Composition[Largest].Lines then
        Largest := Cat;
    end;
    SegW[Largest] := Max(H, SegW[Largest] + Room - Used);
    Inc(Y, Px(Gap) div 2);
    X := FColLeft;
    FC.Pen.Style := psClear;
    FC.Brush.Style := bsSolid;
    for Cat := Low(Cat) to High(Cat) do
      if SegW[Cat] > 0 then
      begin
        FC.Brush.Color := LaneColor(Ord(Cat));
        FC.RoundRect(Rect(X, Y, X + SegW[Cat], Y + H), Px(4), Px(4));
        Inc(X, SegW[Cat] + Px(SegmentGap));
      end;
    FC.Pen.Style := psSolid;
    FC.Brush.Style := bsClear;
    Inc(Y, H + Px(Gap) div 2);
  end;

  NameX := FColLeft + Px(DotSize) + Px(Gap) div 2;
  NameCol := 0;
  FilesCol := 0;
  LinesW := 0;
  for Cat := Low(Cat) to High(Cat) do
  begin
    NameCol := Max(NameCol, FC.TextWidth(CategoryName(Cat)));
    FilesCol := Max(FilesCol, FC.TextWidth(FilesText(FInfo.Composition[Cat].Files)));
    LinesW := Max(LinesW, FC.TextWidth(LinesText(FInfo.Composition[Cat].Lines)));
  end;
  Inc(NameCol, 2 * Px(Gap));
  Inc(FilesCol, 2 * Px(Gap));
  ShareW := FC.TextWidth('100%');
  { Too narrow for all of it: the files go. }
  if NameX + NameCol + FilesCol + LinesW + Px(Gap) + ShareW > FColRight then
    FilesCol := 0;
  LinesRight := NameX + NameCol + FilesCol + LinesW;
  for Cat := Low(Cat) to High(Cat) do
  begin
    CenterY := Y + Px(RowHeight) div 2;
    TextY := CenterY - TextH div 2;
    FC.Pen.Style := psClear;
    FC.Brush.Style := bsSolid;
    FC.Brush.Color := LaneColor(Ord(Cat));
    FC.Ellipse(FColLeft, CenterY - Px(DotSize) div 2, FColLeft + Px(DotSize),
      CenterY + Px(DotSize) div 2);
    FC.Pen.Style := psSolid;
    FC.Brush.Style := bsClear;
    Lines := LinesText(FInfo.Composition[Cat].Lines);
    FC.Font.Color := FText;
    FC.TextOut(NameX, TextY, CategoryName(Cat));
    FC.TextOut(LinesRight - FC.TextWidth(Lines), TextY, Lines);
    FC.Font.Color := FDim;
    if FilesCol > 0 then
      FC.TextOut(NameX + NameCol, TextY, FilesText(FInfo.Composition[Cat].Files));
    if AAllLines > 0 then
    begin
      Percent := Round(FInfo.Composition[Cat].Lines * 100 / AAllLines);
      Share := IntToStr(Percent) + '%';
      if (Percent = 0) and (FInfo.Composition[Cat].Lines > 0) then
        Share := '<1%';
      FC.TextOut(LinesRight + Px(Gap) + ShareW - FC.TextWidth(Share), TextY, Share);
    end;
    Inc(Y, Px(RowHeight));
  end;
end;

{ The remotes under their heading, with Edit Remotes... on its line. }
procedure TGittanRepoPage.PaintRemotes(var Y: integer);
var
  HeadingTop, NameW, TextH, i: integer;
begin
  FC.Font := Font;
  TextH := FC.TextHeight('Xg');
  HeadingTop := Y;
  PaintHeading(Y, rsRemotes, '');
  if Assigned(FOnEditRemotes) then
    PaintAction(HeadingTop + Px(Pad), rsEditRemotes, EditRemotesLink);
  FC.Font := Font;
  FC.Font.Style := [fsBold];
  NameW := 0;
  for i := 0 to High(FInfo.Remotes) do
    NameW := Max(NameW, FC.TextWidth(FInfo.Remotes[i].Name));
  NameW := Min(NameW, Px(MaxNameWidth)) + 2 * Px(Gap);
  if Length(FInfo.Remotes) = 0 then
  begin
    FC.Font := Font;
    FC.Font.Color := FDim;
    FC.TextOut(FColLeft, Y + (Px(RemoteRow) - TextH) div 2, rsNoRemotes);
    Inc(Y, Px(RemoteRow));
  end
  else
    for i := 0 to High(FInfo.Remotes) do
      PaintRemote(Y, FInfo.Remotes[i], NameW);
end;

{ The contributors under their heading. }
procedure TGittanRepoPage.PaintAuthors(var Y: integer);
var
  TextH: integer;
  Detail: string;
begin
  FC.Font := Font;
  TextH := FC.TextHeight('Xg');
  if FInfo.Authors = 1 then
    Detail := ''
  else
    Detail := Format(rsAuthors, [GroupDigits(FInfo.Authors)]);
  PaintHeading(Y, rsContributors, Detail);
  if Length(FInfo.Contributors) = 0 then
  begin
    FC.Font := Font;
    FC.Font.Color := FDim;
    FC.TextOut(FColLeft, Y + (Px(RowHeight) - TextH) div 2, rsNone);
    Inc(Y, Px(RowHeight));
  end
  else
    PaintContributors(Y);
end;

procedure TGittanRepoPage.PaintContent;
var
  Y, TextH, TitleH, X, TextY, ColW, SectionTop, Bottom: integer;
  Detail: string;
  Cat: TGittanFileCategory;
  AllLines: int64;
  TwoColumns: boolean;
begin
  FC.Brush.Style := bsSolid;
  FC.Brush.Color := FBack;
  FC.FillRect(Rect(0, 0, Width, Height));
  FLinkRects := nil;
  FLinkUrls := nil;
  FC.Font := Font;
  FC.Brush.Style := bsClear;
  TextH := FC.TextHeight('Xg');
  Y := Px(Pad);

  { The name with the branch after it, as the summary's header has it,
    and what the branch tracks; the path under them. }
  FC.Font.Size := TitleFontSize;
  FC.Font.Style := [fsBold];
  FC.Font.Color := FText;
  TitleH := FC.TextHeight('Xg');
  FC.TextOut(Px(Pad), Y, FName);
  X := Px(Pad) + FC.TextWidth(FName) + Px(Gap);
  FC.Font := Font;
  FC.Brush.Style := bsClear;
  if FHasInfo then
  begin
    TextY := Y + TitleH - TextH - 3;
    if FInfo.Branch <> '' then
    begin
      DrawStatusIcon(FC, HintBranch, X, TextY, TextH, FDim);
      FC.Pen.Width := 1;
      FC.Brush.Style := bsClear;
      Inc(X, TextH - 4 + 5);
      FC.Font.Color := FText;
      FC.TextOut(X, TextY, FInfo.Branch);
      Inc(X, FC.TextWidth(FInfo.Branch) + Px(Gap));
      if FInfo.Upstream <> '' then
        Detail := Format(rsUpstreamOf, [FInfo.Upstream])
      else
        Detail := rsNoUpstream;
    end
    else
      Detail := rsDetached;
    if FInfo.LastCommit > 0 then
      Detail := Detail + ' · ' + Format(rsLastCommit,
        [ReviewAge(FInfo.LastCommit, LocalTimeToUniversal(Now))]);
    FC.Font.Color := FDim;
    FC.TextOut(X, TextY, FitRight(Detail, Max(0, Width - Px(Pad) - X)));
  end;
  Inc(Y, TitleH + 2);
  FC.Font.Color := FDim;
  { The first commit and the size after the path, left out when they
    would take more than half the line from it. }
  Detail := '';
  if FHasInfo then
  begin
    if FInfo.FirstCommit > 0 then
      Detail := ' · ' + Format(rsSince, [FormatDateTime('d mmm yyyy',
        UniversalTimeToLocal(FInfo.FirstCommit))]);
    Detail := Detail + ' · ' + Format(rsObjects, [FormatKiB(FInfo.SizeKiB)]);
    if FC.TextWidth(Detail) > (Width - 2 * Px(Pad)) div 2 then
      Detail := '';
  end;
  FC.TextOut(Px(Pad), Y, FitLeft(FRoot, Width - 2 * Px(Pad) -
    FC.TextWidth(Detail)) + Detail);
  Inc(Y, TextH);
  if FLoading or (FHasInfo and not FInfo.Ok) then
  begin
    Inc(Y, Px(Gap) div 2);
    if FLoading then
    begin
      FC.Font.Color := FDim;
      FC.TextOut(Px(Pad), Y, rsLoading);
    end
    else
    begin
      FC.Font.Color := FErrorColor;
      FC.TextOut(Px(Pad), Y, FitRight(Trim(FInfo.Error), Width - 2 * Px(Pad)));
    end;
    Inc(Y, TextH);
  end;

  if FHasInfo then
  begin
    Inc(Y, Px(Pad));
    PaintTiles(Y);
    FColLeft := Px(Pad);
    FColRight := Width - Px(Pad);
    if Length(FInfo.Weeks) > 0 then
      PaintActivity(Y);

    AllLines := 0;
    for Cat := Low(Cat) to High(Cat) do
      Inc(AllLines, FInfo.Composition[Cat].Lines);
    { The composition at the left and the remotes and the authors at the
      right when both get room, else one after the other. }
    ColW := (Width - 2 * Px(Pad) - Px(ColumnGap)) div 2;
    TwoColumns := ColW >= Px(ColumnMinWidth);
    if TwoColumns then
      FColRight := FColLeft + ColW;
    SectionTop := Y;
    PaintHeading(Y, rsComposition, FilesText(FInfo.Files) + ' · ' + LinesText(AllLines));
    PaintComposition(Y, AllLines);
    Bottom := Y;
    if TwoColumns then
    begin
      FColLeft := Width - Px(Pad) - ColW;
      FColRight := Width - Px(Pad);
      Y := SectionTop;
    end;
    PaintRemotes(Y);
    PaintAuthors(Y);
    Y := Max(Y, Bottom);
  end;

  FContentHeight := Y + Px(Pad);
end;

procedure TGittanRepoPage.Paint;
begin
  FC := Canvas;
  PaintContent;
end;

procedure TGittanRepoPage.MouseMove(Shift: TShiftState; X, Y: integer);
begin
  inherited MouseMove(Shift, X, Y);
  SetHot(LinkAt(X, Y));
end;

procedure TGittanRepoPage.MouseLeave;
begin
  inherited MouseLeave;
  SetHot(-1);
end;

procedure TGittanRepoPage.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  i, n: integer;
  R: TRect;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button <> mbLeft then
    Exit;
  i := LinkAt(X, Y);
  if i < 0 then
    Exit;
  R := Rect(ClientToScreen(FLinkRects[i].TopLeft).X, ClientToScreen(FLinkRects[i].TopLeft).Y,
    ClientToScreen(FLinkRects[i].BottomRight).X, ClientToScreen(FLinkRects[i].BottomRight).Y);
  if Copy(FLinkUrls[i], 1, Length(TileLink)) = TileLink then
  begin
    n := StrToIntDef(Copy(FLinkUrls[i], Length(TileLink) + 1, MaxInt), -1);
    if Assigned(FOnOpenTarget) and (n >= Ord(Low(TGittanRepoTarget))) and
      (n <= Ord(High(TGittanRepoTarget))) then
      FOnOpenTarget(Self, TGittanRepoTarget(n), '', R);
  end
  else if Copy(FLinkUrls[i], 1, Length(AuthorLink)) = AuthorLink then
  begin
    if Assigned(FOnOpenTarget) then
      FOnOpenTarget(Self, rtAuthor, Copy(FLinkUrls[i], Length(AuthorLink) + 1, MaxInt), R);
  end
  else if WeekOf(i) >= 0 then
  begin
    { The graph's until takes in its day. }
    n := WeekOf(i);
    if Assigned(FOnOpenTarget) and (FInfo.Weeks[n] > 0) then
      FOnOpenTarget(Self, rtWeek, 'since:' + FormatDateTime('yyyy-mm-dd',
        FInfo.FirstWeek + 7 * n) + ' until:' + FormatDateTime('yyyy-mm-dd',
        FInfo.FirstWeek + 7 * n + 6), R);
  end
  else if FLinkUrls[i] = EditRemotesLink then
  begin
    if Assigned(FOnEditRemotes) then
      FOnEditRemotes(Self);
  end
  else if Assigned(FOnOpenUrl) then
    FOnOpenUrl(Self, FLinkUrls[i]);
end;

end.
