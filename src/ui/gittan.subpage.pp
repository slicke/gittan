unit gittan.subpage;

{** The page of a submodule: what Gittan knows about one submodule,
  painted in the editor's palette like the summary and the Repository
  page, in the same TScrollBox.

  Under the submodule's name it shows where it comes from (the URL, a
  web address being a link, and the branch it follows), then a card
  with what the remote holds against the recorded commit, its color
  telling the state (green up to date, blue new commits, amber not
  checked out or past the remote, red when the remote could not be
  asked), and for a submodule that moved a second card with how. Then
  the recorded, checked out and remote commits in rows, and the lists of
  commits (the ones it moved on to, the ones it no longer has and the
  new ones on the remote) on a line with a dot per commit, as the
  summary lists its recent commits. A click on a commit hands its id to
  OnCopyCommit. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, gittan.submodules, gittan.summary;

type
  {** A commit id clicked on the page. }
  TGittanCopyCommitEvent = procedure(Sender: TObject; const AHash: string) of object;

  {** How a card or a dot is colored. }
  TGittanSubTone = (stnNone, stnGood, stnInfo, stnWarn, stnBad);

  {** The kinds of rows the page lists under its cards. }
  TGittanSubRowKind = (srHeading, srCommit, srLabeled, srMore);

  TGittanSubRow = record
    Kind: TGittanSubRowKind;
    { The label of a labeled row, the title of a heading, the text of a
      "more" row or of a labeled row without a commit. }
    Caption, Text: string;
    Commit: TGittanSubmoduleCommit;
    Tone: TGittanSubTone;
    { Set on the commit rows of one list, which a line joins. }
    First, Last: boolean;
  end;

  { TGittanSubPage }

  TGittanSubPage = class(TCustomControl)
  private
    FPath, FName, FUrl, FWeb, FBranchText: string;
    FCards: array of record
      Title, Detail: string;
      Tone: TGittanSubTone;
    end;
    FRows: array of TGittanSubRow;
    FRowTops: array of integer;
    FBack, FText, FDim, FHover, FLine, FCard, FLink, FGood, FWarn, FBad: TColor;
    FUrlRect: TRect;
    FHot: integer;
    FUrlHot: boolean;
    FContentHeight: integer;
    { The canvas the content is painted on: the control's in Paint, a
      measuring one in Layout. }
    FC: TCanvas;
    FOnOpenUrl: TGittanOpenUrlEvent;
    FOnCopyCommit: TGittanCopyCommitEvent;
    procedure AddCard(const ATitle, ADetail: string; ATone: TGittanSubTone);
    procedure AddRow(AKind: TGittanSubRowKind; const ACaption, AText: string;
      ATone: TGittanSubTone);
    procedure AddCommit(const ACaption: string; const ACommit: TGittanSubmoduleCommit;
      ATone: TGittanSubTone);
    procedure AddList(const ATitle: string; const ACommits: TGittanSubmoduleCommits;
      ATotal: integer; ATone: TGittanSubTone);
    function ToneColor(ATone: TGittanSubTone): TColor;
    function FitRight(const AText: string; AMaxWidth: integer): string;
    function LabelWidth: integer;
    function IdWidth: integer;
    function RowAt(Y: integer): integer;
    procedure SetHot(AValue: integer);
    procedure SetUrlHot(AValue: boolean);
    procedure PaintCard(var Y: integer; AIndex: integer);
    procedure PaintRow(AIndex, ATop, ALabelWidth: integer);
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
    {** Shows ASub with what its job found (AInfo; AChecking while a job
      asks the remote and nothing is known yet) and how it moved
      (AChange, the same commit on both sides when it did not).
      ASuperBranch names the repository's own branch, for a submodule
      that follows it. }
    procedure SetSubmodule(const ASub: TGittanSubmodule; const AInfo: TGittanSubmoduleInfo;
      const AChange: TGittanSubmoduleChange; AChecking: boolean; const ASuperBranch: string);
    {** The palette: the background, the text, the dim text, the fill under
      the mouse, the dividers and the line of a commit list, the fill of
      the cards, the links and the blue of new commits, then the green,
      amber and red of the states. }
    procedure SetColors(ABack, AText, ADim, AHover, ALine, ACard, ALink, AGood, AWarn,
      ABad: TColor);
    {** Makes the control at least AMin high, as the summary does. }
    procedure FitHeight(AMin: integer);
    {** The path of the submodule shown. }
    property Path: string read FPath;
    {** A click on the URL when it is a web address. }
    property OnOpenUrl: TGittanOpenUrlEvent read FOnOpenUrl write FOnOpenUrl;
    {** A click on a commit: its full id. }
    property OnCopyCommit: TGittanCopyCommitEvent read FOnCopyCommit write FOnCopyCommit;
  end;

implementation

uses
  Math, LazUTF8, gittan.repoinfo, gittan.statusbar, gittan.textfit, gittan.theme;

resourcestring
  rsSubPageDefaultBranch = 'the remote''s default branch';
  rsSubPageSameBranch = 'the repository''s own branch (%s)';
  rsSubPageBranch = 'follows %s';
  rsSubPageChecking = 'Looking up the branch on the remote…';
  rsSubPageCheckingDetail = 'ls-remote looks up its branch; nothing is fetched.';
  rsSubPageNotAsked = 'The remote has not been asked yet';
  rsSubPageConflict = 'In conflict';
  rsSubPageConflictDetail = 'The index holds more than one commit for it.';
  rsSubPageNoRecorded = 'No commit recorded';
  rsSubPageNoRecordedDetail = 'The index records no commit for it.';
  rsSubPageNotInit = 'Not checked out';
  rsSubPageNotInitDetail = 'Update checks out the recorded commit.';
  rsSubPageUpToDate = 'Up to date';
  rsSubPageUpToDateDetail = 'The remote''s branch is at the recorded commit.';
  rsSubPageOneBehind = '1 new commit on the remote';
  rsSubPageBehind = '%d new commits on the remote';
  rsSubPageBehindDetail = 'The remote''s branch has commits the recorded one lacks.';
  rsSubPageOneAhead = 'The recorded commit is 1 commit past the remote''s %s';
  rsSubPageAhead = 'The recorded commit is %d commits past the remote''s %s';
  rsSubPageAheadDetail = 'They may not be pushed in the submodule yet, or be on another branch.';
  rsSubPageHolding = 'They are on %s: set its branch in .gitmodules to follow it.';
  rsSubPageHoldingMany = 'They are on %s: set one as its branch in .gitmodules to follow it.';
  rsSubPageDiverged = '%d new on the remote, %d only in the recorded commit';
  rsSubPageDivergedDetail = 'The remote''s branch and the recorded commit went apart.';
  rsSubPageDivergedHolding = 'The recorded commit is on %s.';
  rsSubPageDefaultName = 'default branch';
  rsSubPageBranchName = 'branch %s';
  rsSubPageOutgoing = 'Not on the remote''s branch';
  rsSubPageNotFetched = 'New commits on the remote';
  rsSubPageNotFetchedDetail = 'Fetch in the submodule to list them.';
  rsSubPageFailed = 'Could not ask the remote';
  rsSubPageMoved = 'Changed %s → %s';
  rsSubPageForward = '%d new commits';
  rsSubPageOneForward = '1 new commit';
  rsSubPageBack = 'back by %d commits';
  rsSubPageBoth = '%d new commits, %d dropped';
  rsSubPageUncounted = 'The submodule lacks one of them; fetch in it to list the commits.';
  rsSubPageNone = 'none';
  rsSubPageCommits = 'Commits';
  rsSubPageRecorded = 'Recorded';
  rsSubPageCheckedOut = 'Checked out';
  rsSubPageRemote = 'Remote';
  rsSubPageSameAsRecorded = 'the recorded commit';
  rsSubPageNothing = 'nothing';
  rsSubPageAsking = 'asking…';
  rsSubPageAdded = 'Commits it moved on to';
  rsSubPageDropped = 'Commits it no longer has';
  rsSubPageIncoming = 'New on the remote';
  rsSubPageMore = '… and %d more';

const
  Pad = 24;
  Gap = 12;
  RowHeight = 30;
  TitleFontSize = 20;
  CardTitleSize = 14;
  CardPadX = 16;
  CardPadY = 12;
  CardRadius = 12;
  DiscSize = 12;
  DotSize = 8;
  IconSize = 16;
  HeadingTopGap = 18;
  { The least room for a commit's subject before its author is dropped. }
  SubjectRoom = 220;

function Short(const AHash: string): string;
begin
  if AHash = '' then
    Result := rsSubPageNone
  else
    Result := Copy(AHash, 1, 7);
end;

{ TGittanSubPage }

constructor TGittanSubPage.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  Align := alTop;
  FHot := -1;
  SetColors(clWhite, clBlack, clGray, clSilver, clSilver, clWhite, clBlue, clGreen,
    clOlive, clRed);
end;

procedure TGittanSubPage.SetColors(ABack, AText, ADim, AHover, ALine, ACard, ALink,
  AGood, AWarn, ABad: TColor);
begin
  FBack := ABack;
  FText := AText;
  FDim := ADim;
  FHover := AHover;
  FLine := ALine;
  FCard := ACard;
  FLink := ALink;
  FGood := AGood;
  FWarn := AWarn;
  FBad := ABad;
  Color := ABack;
  Invalidate;
end;

procedure TGittanSubPage.FitHeight(AMin: integer);
begin
  Constraints.MinHeight := AMin;
  Layout;
end;

{ Measures the content and sets the height before it is painted: a
  change of it in Paint leaves the scroll box shifted on Cocoa. }
procedure TGittanSubPage.Layout;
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

procedure TGittanSubPage.Resize;
begin
  inherited Resize;
  Layout;
end;

procedure TGittanSubPage.AddCard(const ATitle, ADetail: string; ATone: TGittanSubTone);
begin
  SetLength(FCards, Length(FCards) + 1);
  FCards[High(FCards)].Title := ATitle;
  FCards[High(FCards)].Detail := ADetail;
  FCards[High(FCards)].Tone := ATone;
end;

procedure TGittanSubPage.AddRow(AKind: TGittanSubRowKind; const ACaption, AText: string;
  ATone: TGittanSubTone);
var
  Row: TGittanSubRow;
begin
  Row := Default(TGittanSubRow);
  Row.Kind := AKind;
  Row.Caption := ACaption;
  Row.Text := AText;
  Row.Tone := ATone;
  SetLength(FRows, Length(FRows) + 1);
  FRows[High(FRows)] := Row;
end;

{ A labeled row: the commit when the submodule has it, else its short id
  as the text. }
procedure TGittanSubPage.AddCommit(const ACaption: string;
  const ACommit: TGittanSubmoduleCommit; ATone: TGittanSubTone);
begin
  AddRow(srLabeled, ACaption, '', ATone);
  FRows[High(FRows)].Commit := ACommit;
end;

{ A heading and the commits under it on a line, with "… and n more"
  when ATotal is more than are listed. }
procedure TGittanSubPage.AddList(const ATitle: string; const ACommits: TGittanSubmoduleCommits;
  ATotal: integer; ATone: TGittanSubTone);
var
  i: integer;
begin
  if Length(ACommits) = 0 then
    Exit;
  AddRow(srHeading, ATitle, '', stnNone);
  for i := 0 to High(ACommits) do
  begin
    AddRow(srCommit, '', '', ATone);
    FRows[High(FRows)].Commit := ACommits[i];
    FRows[High(FRows)].First := i = 0;
    FRows[High(FRows)].Last := i = High(ACommits);
  end;
  if ATotal > Length(ACommits) then
    AddRow(srMore, '', Format(rsSubPageMore, [ATotal - Length(ACommits)]), stnNone);
end;

procedure TGittanSubPage.SetSubmodule(const ASub: TGittanSubmodule;
  const AInfo: TGittanSubmoduleInfo; const AChange: TGittanSubmoduleChange;
  AChecking: boolean; const ASuperBranch: string);
var
  Detail: string;
  Tip: TGittanSubmoduleCommit;
  RefName, Holding: string;
  RemoteTone: TGittanSubTone;
  i: integer;
begin
  if FPath <> ASub.Path then
    FHot := -1;
  FPath := ASub.Path;
  FName := ExtractFileName(StringReplace(ASub.Path, '/', PathDelim, [rfReplaceAll]));
  if FName = '' then
    FName := ASub.Path;
  FUrl := ASub.Url;
  FWeb := RemoteWebUrl(ASub.Url);
  if ASub.Branch = '' then
    FBranchText := Format(rsSubPageBranch, [rsSubPageDefaultBranch])
  else if ASub.Branch = '.' then
    FBranchText := Format(rsSubPageBranch, [Format(rsSubPageSameBranch, [ASuperBranch])])
  else
    FBranchText := Format(rsSubPageBranch, [ASub.Branch]);

  { The remote's branch as the cards name it, and the branches that have
    the recorded commit when it lacks it. }
  if Copy(AInfo.RemoteRef, 1, Length('refs/heads/')) = 'refs/heads/' then
    RefName := Format(rsSubPageBranchName, [Copy(AInfo.RemoteRef, Length('refs/heads/') + 1,
      MaxInt)])
  else
    RefName := rsSubPageDefaultName;
  Holding := '';
  for i := 0 to High(AInfo.Holding) do
  begin
    if Holding <> '' then
      Holding := Holding + ', ';
    Holding := Holding + AInfo.Holding[i];
  end;

  { The cards: the state first, then how it moved. }
  FCards := nil;
  if ASub.Conflict then
    AddCard(rsSubPageConflict, rsSubPageConflictDetail, stnBad)
  else if ASub.Recorded = '' then
    AddCard(rsSubPageNoRecorded, rsSubPageNoRecordedDetail, stnWarn);
  if AChecking then
    AddCard(rsSubPageChecking, rsSubPageCheckingDetail, stnNone)
  else
    case AInfo.State of
      smUpToDate: AddCard(rsSubPageUpToDate, rsSubPageUpToDateDetail, stnGood);
      smBehind:
        if AInfo.Behind = 1 then
          AddCard(rsSubPageOneBehind, rsSubPageBehindDetail, stnInfo)
        else
          AddCard(Format(rsSubPageBehind, [AInfo.Behind]), rsSubPageBehindDetail, stnInfo);
      smAhead:
        begin
          if Length(AInfo.Holding) > 1 then
            Detail := Format(rsSubPageHoldingMany, [Holding])
          else if Holding <> '' then
            Detail := Format(rsSubPageHolding, [Holding])
          else
            Detail := rsSubPageAheadDetail;
          if AInfo.Ahead = 1 then
            AddCard(Format(rsSubPageOneAhead, [RefName]), Detail, stnWarn)
          else
            AddCard(Format(rsSubPageAhead, [AInfo.Ahead, RefName]), Detail, stnWarn);
        end;
      smDiverged:
        begin
          if Holding <> '' then
            Detail := Format(rsSubPageDivergedHolding, [Holding])
          else
            Detail := rsSubPageDivergedDetail;
          AddCard(Format(rsSubPageDiverged, [AInfo.Behind, AInfo.Ahead]), Detail, stnWarn);
        end;
      smNotFetched: AddCard(rsSubPageNotFetched, rsSubPageNotFetchedDetail, stnInfo);
      smFailed: AddCard(rsSubPageFailed, Trim(AInfo.Error), stnBad);
      else
        AddCard(rsSubPageNotAsked, '', stnNone);
    end;
  if not AChecking and (AInfo.State <> smUnknown) and not AInfo.Initialized and
    (ASub.Recorded <> '') and not ASub.Conflict then
    AddCard(rsSubPageNotInit, rsSubPageNotInitDetail, stnWarn);
  if AChange.FromHash <> AChange.ToHash then
  begin
    if (AChange.Added > 0) and (AChange.Removed > 0) then
      Detail := Format(rsSubPageBoth, [AChange.Added, AChange.Removed])
    else if AChange.Added = 1 then
      Detail := rsSubPageOneForward
    else if AChange.Added > 0 then
      Detail := Format(rsSubPageForward, [AChange.Added])
    else if AChange.Removed > 0 then
      Detail := Format(rsSubPageBack, [AChange.Removed])
    else if (AChange.FromHash <> '') and (AChange.ToHash <> '') then
      Detail := rsSubPageUncounted
    else
      Detail := '';
    AddCard(Format(rsSubPageMoved, [Short(AChange.FromHash), Short(AChange.ToHash)]),
      Detail, stnInfo);
  end;

  { The commits in rows. }
  FRows := nil;
  AddRow(srHeading, rsSubPageCommits, '', stnNone);
  if ASub.Recorded = '' then
    AddRow(srLabeled, rsSubPageRecorded, rsSubPageNone, stnNone)
  else if AInfo.Recorded.Hash <> '' then
    AddCommit(rsSubPageRecorded, AInfo.Recorded, stnNone)
  else
    AddRow(srLabeled, rsSubPageRecorded, Short(ASub.Recorded), stnNone);
  if AChecking then
    AddRow(srLabeled, rsSubPageCheckedOut, rsSubPageAsking, stnNone)
  else if not AInfo.Initialized then
    AddRow(srLabeled, rsSubPageCheckedOut, rsSubPageNothing, stnWarn)
  else if AInfo.CheckedOut = ASub.Recorded then
    AddRow(srLabeled, rsSubPageCheckedOut, rsSubPageSameAsRecorded, stnNone)
  else if AInfo.Current.Hash <> '' then
    AddCommit(rsSubPageCheckedOut, AInfo.Current, stnInfo)
  else
    AddRow(srLabeled, rsSubPageCheckedOut, Short(AInfo.CheckedOut), stnInfo);
  if AChecking then
    AddRow(srLabeled, rsSubPageRemote, rsSubPageAsking, stnNone)
  else if AInfo.Tip <> '' then
  begin
    { The remote's commit is described when the submodule has it; blue
      only when it is new. }
    Tip := AInfo.TipCommit;
    if AInfo.Behind > 0 then
      RemoteTone := stnInfo
    else
      RemoteTone := stnNone;
    if AInfo.Tip = ASub.Recorded then
      AddRow(srLabeled, rsSubPageRemote, rsSubPageSameAsRecorded, stnGood)
    else if Tip.Hash <> '' then
      AddCommit(rsSubPageRemote, Tip, RemoteTone)
    else
      AddRow(srLabeled, rsSubPageRemote, Short(AInfo.Tip), stnInfo);
  end
  else
    AddRow(srLabeled, rsSubPageRemote, rsSubPageNone, stnNone);

  if AChange.FromHash <> AChange.ToHash then
  begin
    AddList(rsSubPageAdded, AChange.Commits, AChange.Added, stnInfo);
    AddList(rsSubPageDropped, AChange.Dropped, AChange.Removed, stnWarn);
  end;
  { Moved to the remote's commit, the list above has the same ones. }
  if AChange.ToHash <> AInfo.Tip then
    AddList(rsSubPageIncoming, AInfo.Incoming, AInfo.Behind, stnInfo);
  AddList(rsSubPageOutgoing, AInfo.Outgoing, AInfo.Ahead, stnWarn);
  if FHot > High(FRows) then
    FHot := -1;
  Layout;
  Invalidate;
end;

function TGittanSubPage.ToneColor(ATone: TGittanSubTone): TColor;
begin
  case ATone of
    stnGood: Result := FGood;
    stnInfo: Result := FLink;
    stnWarn: Result := FWarn;
    stnBad: Result := FBad;
    else
      Result := FDim;
  end;
end;

{ AText cut at the end with an ellipsis until it fits AMaxWidth. }
function TGittanSubPage.FitRight(const AText: string; AMaxWidth: integer): string;
var
  n: integer;
begin
  Result := AText;
  if FC.TextWidth(Result) <= AMaxWidth then
    Exit;
  n := UTF8Length(AText);
  while (n > 0) and (FC.TextWidth(UTF8Copy(AText, 1, n) + '…') > AMaxWidth) do
    Dec(n);
  Result := TrimRight(UTF8Copy(AText, 1, n)) + '…';
end;

{ The column of the labels of the labeled rows. }
function TGittanSubPage.LabelWidth: integer;
var
  i: integer;
begin
  FC.Font := Font;
  Result := 0;
  for i := 0 to High(FRows) do
    if FRows[i].Kind = srLabeled then
      Result := Max(Result, FC.TextWidth(FRows[i].Caption));
  Inc(Result, Px(IconSize) + Px(Gap) div 2 + 2 + Px(Gap) * 2);
end;

{ The column of the short ids, as wide as the longest (seven characters
  at least; its length follows core.abbrev and the repository's size). }
function TGittanSubPage.IdWidth: integer;
var
  i, n: integer;
begin
  n := 7;
  for i := 0 to High(FRows) do
    n := Max(n, Length(FRows[i].Commit.Short));
  Result := FC.TextWidth(StringOfChar('0', n));
end;

function TGittanSubPage.RowAt(Y: integer): integer;
var
  i: integer;
begin
  for i := 0 to Min(High(FRows), High(FRowTops)) do
    if (FRows[i].Kind in [srCommit, srLabeled]) and (FRows[i].Commit.Hash <> '') and
      (Y >= FRowTops[i]) and (Y < FRowTops[i] + Px(RowHeight)) then
      Exit(i);
  Result := -1;
end;

procedure TGittanSubPage.SetHot(AValue: integer);
begin
  if FHot = AValue then
    Exit;
  FHot := AValue;
  Invalidate;
end;

procedure TGittanSubPage.SetUrlHot(AValue: boolean);
begin
  if FUrlHot = AValue then
    Exit;
  FUrlHot := AValue;
  Invalidate;
end;

{ A rounded card in the card fill with a disc in the tone's color, the
  title larger and the detail dimmed under it. }
procedure TGittanSubPage.PaintCard(var Y: integer; AIndex: integer);
var
  TitleH, BodyH, CardH, TextX, DiscY: integer;
  R: TRect;
begin
  FC.Font := Font;
  BodyH := FC.TextHeight('Xg');
  FC.Font.Size := CardTitleSize;
  FC.Font.Style := [fsBold];
  TitleH := FC.TextHeight('Xg');
  CardH := Px(CardPadY) * 2 + TitleH;
  if FCards[AIndex].Detail <> '' then
    Inc(CardH, BodyH + 2);
  R := Rect(Px(Pad), Y, Width - Px(Pad), Y + CardH);
  FC.Pen.Style := psClear;
  FC.Brush.Style := bsSolid;
  FC.Brush.Color := FCard;
  FC.RoundRect(R, Px(CardRadius), Px(CardRadius));
  { The disc, ringed in a lighter shade of the tone while asking. }
  DiscY := Y + Px(CardPadY) + (TitleH - Px(DiscSize)) div 2;
  FC.Brush.Color := ToneColor(FCards[AIndex].Tone);
  FC.Ellipse(R.Left + Px(CardPadX), DiscY, R.Left + Px(CardPadX) + Px(DiscSize), DiscY + Px(DiscSize));
  FC.Pen.Style := psSolid;
  FC.Brush.Style := bsClear;
  TextX := R.Left + Px(CardPadX) + Px(DiscSize) + Px(Gap);
  FC.Font.Color := FText;
  FC.TextOut(TextX, Y + Px(CardPadY), FitRight(FCards[AIndex].Title, R.Right - Px(CardPadX) - TextX));
  if FCards[AIndex].Detail <> '' then
  begin
    FC.Font := Font;
    FC.Font.Color := FDim;
    FC.TextOut(TextX, Y + Px(CardPadY) + TitleH + 2,
      FitRight(FCards[AIndex].Detail, R.Right - Px(CardPadX) - TextX));
  end;
  Inc(Y, CardH);
end;

{ A row of the list under the cards. A heading is a dim bold title over
  a divider; a commit of a list a dot on the list's line, the subject,
  the author and date dimmed and the short id at the right; a labeled
  row the label in its column, then the commit the same way or a text. }
procedure TGittanSubPage.PaintRow(AIndex, ATop, ALabelWidth: integer);
var
  Row: TGittanSubRow;
  TextH, TextY, X, Right, CenterX, CenterY, MetaW: integer;
  Meta: string;
begin
  Row := FRows[AIndex];
  FC.Font := Font;
  FC.Brush.Style := bsClear;
  TextH := FC.TextHeight('Xg');
  TextY := ATop + (Px(RowHeight) - TextH) div 2;
  CenterX := Px(Pad) + Px(IconSize) div 2;
  CenterY := ATop + Px(RowHeight) div 2;
  case Row.Kind of
    srHeading:
      begin
        FC.Font.Style := [fsBold];
        FC.Font.Color := FDim;
        TextY := ATop + Px(RowHeight) - TextH - 6;
        FC.TextOut(Px(Pad), TextY, Row.Caption);
        FC.Pen.Color := FLine;
        FC.Line(Px(Pad), ATop + Px(RowHeight) - 1, Width - Px(Pad), ATop + Px(RowHeight) - 1);
        Exit;
      end;
    srMore:
      begin
        FC.Font.Color := FDim;
        FC.TextOut(Px(Pad) + Px(IconSize) + Px(Gap) div 2 + 2, TextY, Row.Text);
        Exit;
      end;
  end;
  if AIndex = FHot then
  begin
    FC.Pen.Style := psClear;
    FC.Brush.Style := bsSolid;
    FC.Brush.Color := FHover;
    FC.RoundRect(Px(Pad) div 2, ATop, Width - Px(Pad) div 2, ATop + Px(RowHeight), 8, 8);
    FC.Pen.Style := psSolid;
    FC.Brush.Style := bsClear;
  end;
  { The dot: filled in the tone's color, a ring when the tone is none. }
  if Row.Kind = srCommit then
  begin
    FC.Pen.Width := 2;
    FC.Pen.Color := FLine;
    if not Row.First then
      FC.Line(CenterX, ATop, CenterX, CenterY);
    if not Row.Last then
      FC.Line(CenterX, CenterY, CenterX, ATop + Px(RowHeight));
  end;
  FC.Pen.Width := 2;
  FC.Brush.Style := bsSolid;
  if Row.Tone = stnNone then
  begin
    FC.Pen.Color := FDim;
    if AIndex = FHot then
      FC.Brush.Color := FHover
    else
      FC.Brush.Color := FBack;
  end
  else
  begin
    FC.Pen.Color := ToneColor(Row.Tone);
    FC.Brush.Color := ToneColor(Row.Tone);
  end;
  FC.Ellipse(CenterX - Px(DotSize) div 2 - 1, CenterY - Px(DotSize) div 2 - 1,
    CenterX + Px(DotSize) div 2 + 1, CenterY + Px(DotSize) div 2 + 1);
  FC.Pen.Width := 1;
  FC.Brush.Style := bsClear;

  X := Px(Pad) + Px(IconSize) + Px(Gap) div 2 + 2;
  if Row.Kind = srLabeled then
  begin
    FC.Font.Color := FDim;
    FC.TextOut(X, TextY, Row.Caption);
    X := Px(Pad) + ALabelWidth;
  end;
  Right := Width - Px(Pad);
  if Row.Commit.Hash = '' then
  begin
    FC.Font.Color := FDim;
    FC.TextOut(X, TextY, FitRight(Row.Text, Right - X));
    Exit;
  end;
  { The short id at the right, in the link color under the mouse, since
    a click copies it. }
  if AIndex = FHot then
    FC.Font.Color := FLink
  else
    FC.Font.Color := FDim;
  FC.TextOut(Right - FC.TextWidth(Row.Commit.Short), TextY, Row.Commit.Short);
  Dec(Right, IdWidth + Px(Gap) + Px(Gap) div 2);
  Meta := Row.Commit.Author;
  if Row.Commit.Date <> '' then
  begin
    if Meta <> '' then
      Meta := Meta + ' · ';
    Meta := Meta + Row.Commit.Date;
  end;
  { The subject keeps room for a few words: the author goes first, then
    the date. }
  if Right - FC.TextWidth(Meta) - Px(Gap) - X < Px(SubjectRoom) then
    Meta := Row.Commit.Date;
  if Right - FC.TextWidth(Meta) - Px(Gap) - X < Px(SubjectRoom) div 2 then
    Meta := '';
  if Meta <> '' then
  begin
    MetaW := FC.TextWidth(Meta);
    FC.Font.Color := FDim;
    FC.TextOut(Right - MetaW, TextY, Meta);
    Dec(Right, MetaW + Px(Gap) + Px(Gap) div 2);
  end;
  FC.Font.Color := FText;
  FC.TextOut(X, TextY, FitRight(Row.Commit.Subject, Right - X));
end;

procedure TGittanSubPage.Paint;
begin
  FC := Canvas;
  PaintContent;
end;

procedure TGittanSubPage.PaintContent;
var
  Y, X, TextH, TitleH, IconW, i, LabelW: integer;
  Shown: string;
begin
  FC.Brush.Style := bsSolid;
  FC.Brush.Color := FBack;
  FC.FillRect(ClientRect);
  FC.Font := Font;
  FC.Brush.Style := bsClear;
  TextH := FC.TextHeight('Xg');
  Y := Px(Pad);

  { The name, then where it comes from: the URL with a globe when it is
    a web address, else a folder, and the branch it follows. }
  FC.Font.Size := TitleFontSize;
  FC.Font.Style := [fsBold];
  FC.Font.Color := FText;
  TitleH := FC.TextHeight('Xg');
  FC.TextOut(Px(Pad), Y, FName);
  Inc(Y, TitleH + 4);
  FC.Font := Font;
  FC.Brush.Style := bsClear;
  IconW := TextH - 4 + 5;
  X := Px(Pad);
  FUrlRect := Rect(0, 0, 0, 0);
  if FUrl <> '' then
  begin
    if FWeb <> '' then
      DrawStatusIcon(FC, HintLink, X, Y, TextH, FDim)
    else
      DrawStatusIcon(FC, HintFolder, X, Y, TextH, FDim);
    FC.Pen.Width := 1;
    FC.Brush.Style := bsClear;
    Inc(X, IconW);
    Shown := FitRight(FUrl, Max(80, (Width - 2 * Px(Pad)) * 2 div 3));
    if FWeb <> '' then
    begin
      FUrlRect := Rect(X, Y, X + FC.TextWidth(Shown), Y + TextH);
      FC.Font.Color := FLink;
      if FUrlHot then
        FC.Font.Style := [fsUnderline];
    end
    else
      FC.Font.Color := FText;
    FC.TextOut(X, Y, Shown);
    FC.Font.Style := [];
    Inc(X, FC.TextWidth(Shown) + Px(Gap) * 2);
  end;
  if X + IconW + FC.TextWidth(FBranchText) > Width - Px(Pad) then
  begin
    Inc(Y, TextH + 6);
    X := Px(Pad);
  end;
  DrawStatusIcon(FC, HintBranch, X, Y, TextH, FDim);
  FC.Pen.Width := 1;
  FC.Brush.Style := bsClear;
  FC.Font.Color := FDim;
  FC.TextOut(X + IconW, Y, FitRight(FBranchText, Width - Px(Pad) - X - IconW));
  Inc(Y, TextH + Px(Pad));

  for i := 0 to High(FCards) do
  begin
    PaintCard(Y, i);
    Inc(Y, Px(Gap) div 2 + 2);
  end;
  Inc(Y, Px(HeadingTopGap) - Px(Gap) div 2 - 2);

  LabelW := LabelWidth;
  SetLength(FRowTops, Length(FRows));
  for i := 0 to High(FRows) do
  begin
    if (FRows[i].Kind = srHeading) and (i > 0) then
      Inc(Y, Px(HeadingTopGap));
    FRowTops[i] := Y;
    PaintRow(i, Y, LabelW);
    Inc(Y, Px(RowHeight));
    if FRows[i].Kind = srHeading then
      Inc(Y, 4);
  end;

  FContentHeight := Y + Px(Pad);
end;

procedure TGittanSubPage.MouseMove(Shift: TShiftState; X, Y: integer);
begin
  inherited MouseMove(Shift, X, Y);
  SetUrlHot(PtInRect(FUrlRect, Point(X, Y)));
  SetHot(RowAt(Y));
  if FUrlHot or (FHot >= 0) then
    Cursor := crHandPoint
  else
    Cursor := crDefault;
end;

procedure TGittanSubPage.MouseLeave;
begin
  inherited MouseLeave;
  SetUrlHot(False);
  SetHot(-1);
  Cursor := crDefault;
end;

procedure TGittanSubPage.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  i: integer;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button <> mbLeft then
    Exit;
  if PtInRect(FUrlRect, Point(X, Y)) then
  begin
    if Assigned(FOnOpenUrl) then
      FOnOpenUrl(Self, FWeb);
    Exit;
  end;
  i := RowAt(Y);
  if (i >= 0) and Assigned(FOnCopyCommit) then
    FOnCopyCommit(Self, FRows[i].Commit.Hash);
end;

end.
