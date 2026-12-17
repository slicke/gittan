unit gittan.filespage;

{** The Files page: the tree of a commit as it was, one folder at a
  time, as a code host's file list. Under the repository's name and the
  commit (its branch or short id with its subject) a row of crumbs
  names the folder shown, each crumb before the last leading back up,
  over a divider; then a row per entry, folders first as git lists
  them: its icon from the tree's image list, its name, a submodule's
  commit or a link's kind dimmed after it, the subject of the last
  commit that changed it, and at the right that commit's age and the
  entry's size. A narrow page leaves out the subjects, then the ages.
  A row fills under the mouse; a click on a folder opens it here, and
  OnOpen reports a click on anything else (a file, a link, a
  submodule) for the owner to show. OnContext reports a right click.

  With the focus, the arrows, Page Up and Down, Home and End move a
  selection over the rows, Return opens it and Backspace leads up a
  folder. One row is marked at a time: the mouse's or the keys',
  whichever moved last.

  The last commits take a walk through the history, so the page asks
  for a folder's through OnWantLast and shows them when the owner hands
  them over (SetLast). SetChanges marks the entries changed in the work
  tree with a dot on their icon.

  Zoom makes the page larger or smaller, its text, icons and distances
  alike: every length goes through Zp in place of Px, and the text is
  in FFont, the control's font at the zoom.

  The folders are read as they are opened through OnRead, which the
  owner answers with TGittanRepo.TreeEntries, and kept per commit, so
  going back up reads nothing again. SetCommit shows another commit:
  the folder shown is kept when that commit has it, else the root.
  With no commit (a repository before its first) the page says so.

  It paints itself in the editor's palette, like the Repository page,
  and sizes its height to its content so it can sit in the same
  TScrollBox: Layout paints the content on a measuring canvas to know
  the height before the control is shown, since a height that changes
  in the first paint leaves the box scrolled wrong on Cocoa. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, ImgList, LMessages, gittan.git,
  gittan.icons, gittan.lastcommits;

type
  {** Asks for the entries of AFolder ('' for the root) in the commit
    shown; false with AError when git could not list it. }
  TGittanTreeReadEvent = function(Sender: TObject; const AFolder: string;
    out AList: TGittanTreeEntries; out AError: string): boolean of object;
  {** A click on an entry that is not a folder. }
  TGittanTreeEntryEvent = procedure(Sender: TObject; const AEntry: TGittanTreeEntry) of object;
  {** A right click on an entry, at APos on the screen. }
  TGittanTreeContextEvent = procedure(Sender: TObject; const AEntry: TGittanTreeEntry;
    const APos: TPoint) of object;

  { TGittanFilesPage }

  TGittanFilesPage = class(TCustomControl)
  private
    FName, FRoot: string;
    FCommit, FCommitName, FSubject: string;
    FHasCommit: boolean;
    FFolder: string;
    FEntries: TGittanTreeEntries;
    FError: string;
    FCachePaths: array of string;
    FCacheLists: array of TGittanTreeEntries;
    { The last commits of the folders in FCachePaths, an item for each
      entry; empty before SetLast. FLast is the shown folder's. }
    FCacheLast: array of TGittanLastCommits;
    { Whether all were found that can be; a folder left before is asked
      for again. }
    FCacheDone: array of boolean;
    FLast: TGittanLastCommits;
    { What changed in the work tree, and the icon of each entry: in
      FFileIcons. }
    FFileIcons: TGittanFileIcons;
    FChanges: TGittanFileStats;
    FIcons: array of integer;
    { The row the keys or the mouse reached last, -1 for none, and
      whether it was the keys, which marks it. }
    FSel: integer;
    FKeyed: boolean;
    { Where the mouse was: a row scrolled under a still mouse does not
      take the mark from the keys. }
    FMousePos: TPoint;
    { The rows as they were laid out: the first one's top, their height,
      how many are drawn, and the width of the widest name (0: not
      measured yet). }
    FRowsTop, FRowH, FShownRows, FNameCol: integer;
    FZoom: integer;
    FFont: TFont;
    FBack, FText, FDim, FHover, FLine, FLink, FErrorColor: TColor;
    FLinkRects: array of TRect;
    FLinkUrls: array of string;
    FHot: integer;
    FContentHeight: integer;
    { The canvas the content is painted on: the control's in Paint, a
      measuring one in Layout. }
    FC: TCanvas;
    FOnRead: TGittanTreeReadEvent;
    FOnOpen: TGittanTreeEntryEvent;
    FOnFolderChange, FOnWantLast: TNotifyEvent;
    FOnContext: TGittanTreeContextEvent;
    procedure WMGetDlgCode(var Message: TLMNoParams); message LM_GETDLGCODE;
    {** The icon of each entry of the folder shown. }
    procedure FindIcons;
    {** The entry of the row at Y, -1 for none. }
    function RowAt(Y: integer): integer;
    {** Scrolls the box the page sits in so the selected row shows. }
    procedure RevealSelected;
    {** Marks row AIndex, within the rows drawn, for the keys. }
    procedure SelectRow(AIndex: integer);
    {** The text after an entry's name: a submodule's commit, a link. }
    {** Px at the page's zoom. }
    function Zp(AValue: integer): integer;
    procedure UpdateFont;
    procedure SetZoom(AValue: integer);
    function DetailOf(const AEntry: TGittanTreeEntry): string;
    function LinkAt(X, Y: integer): integer;
    procedure SetHot(AValue: integer);
    {** The link under the mouse as the content was laid out anew: its
      index, the cursor and the hint. }
    procedure UpdateHot;
    procedure AddLink(const ARect: TRect; const AUrl: string);
    function Cached(const AFolder: string; out AList: TGittanTreeEntries): boolean;
    procedure LoadFolder(const AFolder: string);
    procedure PaintCrumbs(var Y: integer);
    procedure PaintNote(var Y: integer; const AText: string; AColor: TColor);
    procedure PaintRows(var Y: integer);
    procedure PaintContent;
    procedure Layout;
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure FontChanged(Sender: TObject); override;
    procedure KeyDown(var Key: word; Shift: TShiftState); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
      override;
    procedure MouseMove(Shift: TShiftState; X, Y: integer); override;
    procedure MouseLeave; override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
      override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    {** The repository shown: its name over its root. Another root
      drops the commit and the folders read. }
    procedure SetRepository(const AName, ARoot: string);
    {** Shows the commit AHash, named ACommitName (its branch, tag or
      short id) with ASubject after it. Another id drops the folders
      read and reads the folder shown again, or the root when the
      commit lacks it; the same id changes nothing. }
    procedure SetCommit(const AHash, ACommitName, ASubject: string);
    {** No commit to show: the page says the repository has none yet. }
    procedure ClearCommit;
    {** The files that differ from the commit shown in the work tree:
      their rows and those of the folders they are in get a dot in the
      change's color on their icon. Empty for a commit that is not HEAD. }
    procedure SetChanges(const AChanges: TGittanFileStats);
    {** The last commits of the entries of AFolder in the commit ACommit,
      an item for each name EntryNames gave; those without a Hash are
      not known, and AComplete says that they will not be: until then the
      folder is asked for again when it is opened. Dropped when the page shows another commit; kept for a
      folder that is not shown any more. }
    procedure SetLast(const ACommit, AFolder: string; const ALast: TGittanLastCommits;
      AComplete: boolean);
    {** The names of the entries of the folder shown, in their order. }
    function EntryNames: TStringArray;
    {** Opens AFolder; the folder left is selected when AFolder holds it. }
    procedure OpenFolder(const AFolder: string);
    {** Marks the row opened last and scrolls to it, as the page is shown
      again. }
    procedure ShowSelected;
    {** The palette: the background, the text, the dim text, the fill
      under the mouse, the dividers, the links and the error text. }
    procedure SetColors(ABack, AText, ADim, AHover, ALine, ALink, AError: TColor);
    {** Makes the control at least AMin high (the height of the box it
      sits in, so its background covers the box), and no higher than its
      content needs beyond that. }
    procedure FitHeight(AMin: integer);
    {** The page's size in percent, 100 at first. What is at the top of
      the box stays there as it changes. }
    property Zoom: integer read FZoom write SetZoom;
    {** The full id of the commit shown, empty without one. }
    property Commit: string read FCommit;
    {** What the commit is called on the page. }
    property CommitName: string read FCommitName;
    {** The folder shown, a path from the root, '' for the root. }
    property Folder: string read FFolder;
    {** The root the page is for. }
    property Root: string read FRoot;
    property OnRead: TGittanTreeReadEvent read FOnRead write FOnRead;
    property OnOpen: TGittanTreeEntryEvent read FOnOpen write FOnOpen;
    {** Another folder is shown, by a crumb or a row. }
    property OnFolderChange: TNotifyEvent read FOnFolderChange write FOnFolderChange;
    {** The folder shown was read and its last commits are not known: the
      owner finds them for Commit, Folder and EntryNames, and hands them
      to SetLast. }
    property OnWantLast: TNotifyEvent read FOnWantLast write FOnWantLast;
    property OnContext: TGittanTreeContextEvent read FOnContext write FOnContext;
  end;

implementation

uses
  Math, StrUtils, DateUtils, LCLIntf, LCLType, Forms, gittan.imagediff, gittan.reviews,
  gittan.statusbar, gittan.textfit, gittan.theme;

resourcestring
  rsPageTitle = 'Files';
  rsNoCommit = 'No commits yet. The files of a commit are listed here once there is one.';
  rsEmptyFolder = 'Nothing in this folder.';
  rsSubmoduleAt = '@ %s';
  rsLinkKind = 'link';
  rsMoreEntries = '%d more are not shown: the page cannot be taller.';

const
  { The tallest the page gets: the LCL sends a size in 16 bits, so a
    control over 32767 px fails (on GTK the rows past it cannot be
    scrolled to), as for the summary (MaxSummaryHeight). }
  MaxPageHeight = 32000;
  FolderLink = 'gittan:folder:';
  EntryLink = 'gittan:entry:';
  Pad = 24;
  Gap = 12;
  TitleFontSize = 20;
  { The rows: their padding over and under the text, the corner radius
    of the fill under the mouse, and the icon. }
  RowPadY = 6;
  RowRadius = 6;
  IconSize = 16;
  CrumbSep = ' › ';
  { The columns: the least width worth giving the subjects, the least a
    name keeps before the ages go, and the widest texts of the ages and
    the sizes. }
  MinSubject = 140;
  MinName = 160;
  WidestAge = '59 minutes ago';
  WidestSize = '1023.9 KB';

{ TGittanFilesPage }

constructor TGittanFilesPage.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  FHot := -1;
  FFileIcons := TGittanFileIcons.Create;
  FFont := TFont.Create;
  FZoom := 100;
  FSel := -1;
  TabStop := True;
  Align := alTop;
  SetColors(clWindow, clWindowText, clGrayText, clBtnFace, clBtnShadow, clHighlight, clRed);
end;

destructor TGittanFilesPage.Destroy;
begin
  FreeAndNil(FFont);
  FFileIcons.Free;
  inherited Destroy;
end;

procedure TGittanFilesPage.SetRepository(const AName, ARoot: string);
begin
  if FRoot <> ARoot then
  begin
    FCommit := '';
    FCommitName := '';
    FSubject := '';
    FHasCommit := False;
    FFolder := '';
    FEntries := nil;
    FError := '';
    FCachePaths := nil;
    FCacheLists := nil;
    FCacheLast := nil;
    FCacheDone := nil;
    FLast := nil;
    FChanges := nil;
    FIcons := nil;
    FSel := -1;
    FKeyed := False;
  end;
  FName := AName;
  FRoot := ARoot;
  Layout;
  Invalidate;
end;

procedure TGittanFilesPage.SetCommit(const AHash, ACommitName, ASubject: string);
var
  Shown, Selected: string;
  Keyed: boolean;
  i: integer;
begin
  FCommitName := ACommitName;
  FSubject := ASubject;
  if FHasCommit and (FCommit = AHash) then
  begin
    Layout;
    Invalidate;
    Exit;
  end;
  FCommit := AHash;
  FHasCommit := True;
  FCachePaths := nil;
  FCacheLists := nil;
  FCacheLast := nil;
  FCacheDone := nil;
  { The folder shown, when the commit has it, with its selected row. }
  Shown := FFolder;
  Selected := '';
  if (FSel >= 0) and (FSel <= High(FEntries)) then
    Selected := FEntries[FSel].Path;
  Keyed := FKeyed;
  FFolder := '';
  LoadFolder(Shown);
  if (FError <> '') and (Shown <> '') then
    LoadFolder('');
  if Selected <> '' then
    for i := 0 to High(FEntries) do
      if FEntries[i].Path = Selected then
      begin
        FSel := i;
        FKeyed := Keyed;
        Break;
      end;
end;

procedure TGittanFilesPage.ClearCommit;
begin
  FCommit := '';
  FCommitName := '';
  FSubject := '';
  FHasCommit := False;
  FFolder := '';
  FEntries := nil;
  FError := '';
  FCachePaths := nil;
  FCacheLists := nil;
  FCacheLast := nil;
  FCacheDone := nil;
  FLast := nil;
  FIcons := nil;
  FSel := -1;
  FKeyed := False;
  FHot := -1;
  Layout;
  Invalidate;
end;

function TGittanFilesPage.Zp(AValue: integer): integer;
begin
  Result := MulDiv(Px(AValue), FZoom, 100);
end;

{ The control's font may have no size of its own (0, the system's), so
  its real height is asked for. }
procedure TGittanFilesPage.UpdateFont;
begin
  FFont.Assign(Font);
  if FZoom <> 100 then
    FFont.Height := MulDiv(GetFontData(Font.Reference.Handle).Height, FZoom, 100);
  FNameCol := 0;
end;

procedure TGittanFilesPage.SetZoom(AValue: integer);
var
  Bar: TControlScrollBar;
  Top_: integer;
begin
  if (AValue = FZoom) or (AValue <= 0) then
    Exit;
  Top_ := 0;
  if Parent is TScrollBox then
    Top_ := MulDiv(TScrollBox(Parent).VertScrollBar.Position, AValue, FZoom);
  FZoom := AValue;
  FFileIcons.Size := MulDiv(IconSize, FZoom, 100);
  UpdateFont;
  Layout;
  if Visible and (Parent is TScrollBox) then
  begin
    Bar := TScrollBox(Parent).VertScrollBar;
    Bar.Position := Top_;
    if FKeyed then
      RevealSelected;
  end;
end;

procedure TGittanFilesPage.SetChanges(const AChanges: TGittanFileStats);
begin
  FChanges := AChanges;
  FindIcons;
  Invalidate;
end;

{ A changed file has the dot of its change and a folder that of the worst
  change inside it, so the letter on an icon is always the language's. A changed file this commit
  lacks (a new one) marks only its folder. }
procedure TGittanFilesPage.FindIcons;
var
  Names: TStringList;
  Prefix, Entry: string;
  Kind: TGittanChangeKind;
  { The worst change in each folder so far, -1 for none. }
  Kinds: array of integer;
  i, n, Slash: integer;
begin
  Kinds := nil;
  SetLength(FIcons, Length(FEntries));
  SetLength(Kinds, Length(FEntries));
  for i := 0 to High(Kinds) do
    Kinds[i] := -1;
  for i := 0 to High(FEntries) do
    if FEntries[i].Kind in [tkFolder, tkSubmodule] then
      FIcons[i] := FFileIcons.Folder
    else
      FIcons[i] := FFileIcons.Icon(FEntries[i].Path);
  if (Length(FChanges) = 0) or (Length(FEntries) = 0) then
    Exit;
  Prefix := '';
  if FFolder <> '' then
    Prefix := FFolder + '/';
  Names := TStringList.Create;
  try
    Names.CaseSensitive := True;
    Names.UseLocale := False;
    for i := 0 to High(FEntries) do
      Names.AddObject(FEntries[i].Name, TObject(PtrInt(i)));
    Names.Sorted := True;
    for i := 0 to High(FChanges) do
    begin
      Entry := FChanges[i].Path;
      if Copy(Entry, 1, Length(Prefix)) <> Prefix then
        Continue;
      Delete(Entry, 1, Length(Prefix));
      Slash := Pos('/', Entry);
      if Slash > 0 then
        SetLength(Entry, Slash - 1);
      if not Names.Find(Entry, n) then
        Continue;
      n := PtrInt(Names.Objects[n]);
      Kind := FChanges[i].Kind;
      if FEntries[n].Kind in [tkFolder, tkSubmodule] then
      begin
        if Kinds[n] >= 0 then
          Kind := WorseKind(Kind, TGittanChangeKind(Kinds[n]));
        Kinds[n] := Ord(Kind);
        FIcons[n] := FFileIcons.ChangedFolder(Kind);
      end
      else if Slash = 0 then
        FIcons[n] := FFileIcons.ChangedIcon(FEntries[n].Path, Kind);
    end;
  finally
    Names.Free;
  end;
end;

procedure TGittanFilesPage.SetLast(const ACommit, AFolder: string;
  const ALast: TGittanLastCommits; AComplete: boolean);
var
  i: integer;
begin
  if not FHasCommit or (ACommit <> FCommit) then
    Exit;
  for i := 0 to High(FCachePaths) do
    if FCachePaths[i] = AFolder then
    begin
      FCacheLast[i] := ALast;
      FCacheDone[i] := AComplete;
    end;
  if AFolder = FFolder then
  begin
    FLast := ALast;
    Invalidate;
  end;
end;

function TGittanFilesPage.EntryNames: TStringArray;
var
  i: integer;
begin
  Result := nil;
  SetLength(Result, Length(FEntries));
  for i := 0 to High(FEntries) do
    Result[i] := FEntries[i].Name;
end;

procedure TGittanFilesPage.OpenFolder(const AFolder: string);
var
  Before, Child: string;
  i, Slash: integer;
begin
  Before := FFolder;
  LoadFolder(AFolder);
  { Up, to the folder just left or one above it. }
  if (AFolder = '') or (Copy(Before, 1, Length(AFolder) + 1) = AFolder + '/') then
  begin
    Child := Before;
    if AFolder <> '' then
      Delete(Child, 1, Length(AFolder) + 1);
    Slash := Pos('/', Child);
    if Slash > 0 then
      SetLength(Child, Slash - 1);
    if Child <> '' then
      for i := 0 to High(FEntries) do
        if FEntries[i].Name = Child then
        begin
          FSel := i;
          Break;
        end;
  end;
  if Assigned(FOnFolderChange) then
    FOnFolderChange(Self);
  ShowSelected;
end;

procedure TGittanFilesPage.ShowSelected;
begin
  if FSel >= 0 then
    SelectRow(FSel);
end;

procedure TGittanFilesPage.SelectRow(AIndex: integer);
begin
  if FShownRows = 0 then
    Exit;
  FSel := EnsureRange(AIndex, 0, FShownRows - 1);
  FKeyed := True;
  FMousePos := Mouse.CursorPos;
  RevealSelected;
  Invalidate;
end;

procedure TGittanFilesPage.RevealSelected;
var
  Bar: TControlScrollBar;
  RowTop, Room: integer;
begin
  if not (Parent is TScrollBox) or (FSel < 0) or (FRowH = 0) then
    Exit;
  Bar := TScrollBox(Parent).VertScrollBar;
  Room := Parent.ClientHeight;
  RowTop := FRowsTop + FSel * FRowH;
  { The first row brings the page's head with it. }
  if FSel = 0 then
    Bar.Position := 0
  else if RowTop < Bar.Position then
    Bar.Position := Max(0, RowTop - Zp(RowPadY))
  else if RowTop + FRowH > Bar.Position + Room then
    Bar.Position := RowTop + FRowH - Room + Zp(RowPadY);
end;

function TGittanFilesPage.RowAt(Y: integer): integer;
begin
  Result := -1;
  if (FRowH > 0) and (Y >= FRowsTop) then
    Result := (Y - FRowsTop) div FRowH;
  if Result >= FShownRows then
    Result := -1;
end;

{ The arrows are for the page, not for a step to the next control. }
procedure TGittanFilesPage.WMGetDlgCode(var Message: TLMNoParams);
begin
  Message.Result := DLGC_WANTARROWS;
end;

procedure TGittanFilesPage.FontChanged(Sender: TObject);
begin
  inherited FontChanged(Sender);
  { The inherited constructor sets the font before there is FFont. }
  if FFont <> nil then
    UpdateFont;
end;

procedure TGittanFilesPage.KeyDown(var Key: word; Shift: TShiftState);
var
  PageRows, Slash: integer;
begin
  inherited KeyDown(Key, Shift);
  if Shift * [ssShift, ssCtrl, ssAlt, ssMeta] <> [] then
    Exit;
  PageRows := 1;
  if (Parent <> nil) and (FRowH > 0) then
    PageRows := Max(1, Parent.ClientHeight div FRowH - 1);
  case Key of
    VK_UP:
      if FSel < 0 then
        SelectRow(0)
      else
        SelectRow(FSel - 1);
    VK_DOWN: SelectRow(FSel + 1);
    VK_PRIOR: SelectRow(FSel - PageRows);
    VK_NEXT: SelectRow(FSel + PageRows);
    VK_HOME: SelectRow(0);
    VK_END: SelectRow(FShownRows - 1);
    VK_RETURN:
      if (FSel >= 0) and (FSel <= High(FEntries)) then
      begin
        if FEntries[FSel].Kind = tkFolder then
        begin
          OpenFolder(FEntries[FSel].Path);
          SelectRow(0);
        end
        else if Assigned(FOnOpen) then
          FOnOpen(Self, FEntries[FSel]);
      end;
    VK_BACK:
      if FFolder <> '' then
      begin
        Slash := RPos('/', FFolder);
        OpenFolder(Copy(FFolder, 1, Max(0, Slash - 1)));
      end;
    VK_APPS:
      if (FSel >= 0) and (FSel <= High(FEntries)) and Assigned(FOnContext) then
        FOnContext(Self, FEntries[FSel],
          ClientToScreen(Point(Zp(Pad + Gap), FRowsTop + (FSel + 1) * FRowH)));
    else
      Exit;
  end;
  Key := 0;
end;

function TGittanFilesPage.DetailOf(const AEntry: TGittanTreeEntry): string;
begin
  case AEntry.Kind of
    tkSubmodule: Result := Format(rsSubmoduleAt, [Copy(AEntry.Id, 1, 7)]);
    tkLink: Result := rsLinkKind;
    else
      Result := '';
  end;
end;

procedure TGittanFilesPage.SetColors(ABack, AText, ADim, AHover, ALine, ALink, AError: TColor);
begin
  FBack := ABack;
  FText := AText;
  FDim := ADim;
  FHover := AHover;
  FLine := ALine;
  FLink := ALink;
  FErrorColor := AError;
  Color := ABack;
  Invalidate;
end;

procedure TGittanFilesPage.FitHeight(AMin: integer);
begin
  Constraints.MinHeight := AMin;
  Layout;
end;

{ The content painted on the measuring canvas, for its height; the
  height is set here, never in Paint. }
procedure TGittanFilesPage.Layout;
var
  H: integer;
begin
  if (Parent = nil) or (Width <= 0) then
    Exit;
  FC := MeasureCanvas(FFont);
  PaintContent;
  H := Max(FContentHeight, Constraints.MinHeight);
  if Height <> H then
    Height := H;
  UpdateHot;
  Invalidate;
end;

procedure TGittanFilesPage.Resize;
begin
  inherited Resize;
  Layout;
end;

function TGittanFilesPage.Cached(const AFolder: string; out AList: TGittanTreeEntries): boolean;
var
  i: integer;
begin
  for i := 0 to High(FCachePaths) do
    if FCachePaths[i] = AFolder then
    begin
      AList := FCacheLists[i];
      Exit(True);
    end;
  AList := nil;
  Result := False;
end;

{ Shows AFolder: from what was read before, else through OnRead, whose
  failure the page shows in the folder's place. }
procedure TGittanFilesPage.LoadFolder(const AFolder: string);
var
  List: TGittanTreeEntries;
  Error: string;
  i: integer;
  Done: boolean;
begin
  Done := False;
  FFolder := AFolder;
  FError := '';
  FHot := -1;
  FSel := -1;
  FKeyed := False;
  FNameCol := 0;
  FLast := nil;
  if not FHasCommit then
    FEntries := nil
  else if Cached(AFolder, List) then
    FEntries := List
  else if not Assigned(FOnRead) then
    FEntries := nil
  else if FOnRead(Self, AFolder, List, Error) then
  begin
    FEntries := List;
    SetLength(FCachePaths, Length(FCachePaths) + 1);
    SetLength(FCacheLists, Length(FCacheLists) + 1);
    FCachePaths[High(FCachePaths)] := AFolder;
    FCacheLists[High(FCacheLists)] := List;
    SetLength(FCacheLast, Length(FCacheLists));
    SetLength(FCacheDone, Length(FCacheLists));
    FCacheDone[High(FCacheDone)] := False;
  end
  else
  begin
    FEntries := nil;
    FError := Error;
  end;
  for i := 0 to High(FCachePaths) do
    if FCachePaths[i] = AFolder then
    begin
      FLast := FCacheLast[i];
      Done := FCacheDone[i];
    end;
  FindIcons;
  Layout;
  Invalidate;
  if (Length(FEntries) > 0) and not Done and Assigned(FOnWantLast) then
    FOnWantLast(Self);
end;

function TGittanFilesPage.LinkAt(X, Y: integer): integer;
var
  i: integer;
begin
  for i := 0 to High(FLinkRects) do
    if PtInRect(FLinkRects[i], Point(X, Y)) then
      Exit(i);
  Result := -1;
end;

procedure TGittanFilesPage.UpdateHot;
var
  P: TPoint;
begin
  { Nothing was hovered, also when FHot was cleared without SetHot. }
  if (FHot < 0) and (Cursor = crDefault) then
    Exit;
  P := ScreenToClient(Mouse.CursorPos);
  FHot := -2;
  SetHot(LinkAt(P.X, P.Y));
end;

procedure TGittanFilesPage.SetHot(AValue: integer);
begin
  if FHot = AValue then
    Exit;
  { The rows the hover leaves and reaches alone: a folder of a thousand
    entries was drawn whole on every move. }
  if (FHot >= 0) and (FHot <= High(FLinkRects)) and HandleAllocated then
    InvalidateRect(Handle, @FLinkRects[FHot], False);
  FHot := AValue;
  if AValue < 0 then
    Cursor := crDefault
  else
    Cursor := crHandPoint;
  if (FHot >= 0) and (FHot <= High(FLinkRects)) and HandleAllocated then
    InvalidateRect(Handle, @FLinkRects[FHot], False)
  else if FHot >= 0 then
    Invalidate;
end;

procedure TGittanFilesPage.AddLink(const ARect: TRect; const AUrl: string);
begin
  SetLength(FLinkRects, Length(FLinkRects) + 1);
  SetLength(FLinkUrls, Length(FLinkUrls) + 1);
  FLinkRects[High(FLinkRects)] := ARect;
  FLinkUrls[High(FLinkUrls)] := AUrl;
end;

{ The crumbs of the folder shown, the repository's name first: every
  one before the last is a link back up; the last stands in bold, as
  a heading's title. A divider under them. }
procedure TGittanFilesPage.PaintCrumbs(var Y: integer);
var
  Parts: TStringArray;
  i, X, TextH, Right, First, Room, Need: integer;
  Path, Crumb: string;
  R: TRect;
begin
  Inc(Y, Zp(Pad));
  FC.Font := FFont;
  FC.Brush.Style := bsClear;
  TextH := FC.TextHeight('Xg');
  Right := Width - Zp(Pad);
  if FFolder = '' then
    Parts := nil
  else
    Parts := FFolder.Split(['/']);
  X := Zp(Pad);
  Path := '';
  { The folders on the way that do not fit are left out, after the first
    crumb, and the folder shown always is. }
  FC.Font.Style := [fsBold];
  First := 0;
  if Length(Parts) > 1 then
  begin
    Room := Right - X - FC.TextWidth(FName) - FC.TextWidth(CrumbSep) -
      Min(FC.TextWidth(Parts[High(Parts)]), (Right - X) div 2);
    Need := 0;
    for i := 0 to High(Parts) - 1 do
      Inc(Need, FC.TextWidth(Parts[i]) + FC.TextWidth(CrumbSep));
    if Need > Room then
    begin
      Dec(Room, FC.TextWidth('…') + FC.TextWidth(CrumbSep));
      while (First < High(Parts)) and (Need > Room) do
      begin
        Dec(Need, FC.TextWidth(Parts[First]) + FC.TextWidth(CrumbSep));
        Inc(First);
      end;
    end;
  end;
  { At the root the crumb would only say the page's title again: the
    divider alone. }
  if Parts = nil then
    Dec(Y, Zp(Pad) div 2)
  else
  for i := -1 to High(Parts) do
  begin
    if (i >= 0) and (i < First) then
    begin
      if Path = '' then
        Path := Parts[i]
      else
        Path := Path + '/' + Parts[i];
      if i < First - 1 then
        Continue;
      { A click on the dots leads to the nearest folder left out. }
      Crumb := '…';
    end
    else if i < 0 then
      Crumb := FName
    else
    begin
      Crumb := Parts[i];
      if Path = '' then
        Path := Crumb
      else
        Path := Path + '/' + Crumb;
    end;
    FC.Font.Style := [fsBold];
    if i = High(Parts) then
    begin
      FC.Font.Color := FDim;
      FC.TextOut(X, Y, FitTextRight(FC, Crumb, Max(0, Right - X)));
      Break;
    end;
    R := Rect(X, Y, X + FC.TextWidth(Crumb), Y + TextH);
    AddLink(R, FolderLink + Path);
    FC.Font.Color := FLink;
    if FHot = High(FLinkRects) then
      FC.Font.Style := [fsBold, fsUnderline];
    FC.TextOut(X, Y, Crumb);
    X := R.Right;
    FC.Font.Style := [];
    FC.Font.Color := FDim;
    FC.TextOut(X, Y, CrumbSep);
    Inc(X, FC.TextWidth(CrumbSep));
  end;
  FC.Font.Style := [];
  if Parts <> nil then
    Inc(Y, TextH + Zp(Gap) div 2);
  FC.Pen.Style := psSolid;
  FC.Pen.Color := FLine;
  FC.Line(Zp(Pad), Y, Width - Zp(Pad), Y);
  Inc(Y, Zp(Gap) div 2);
end;

{ A paragraph in AColor, wrapped to the width. }
procedure TGittanFilesPage.PaintNote(var Y: integer; const AText: string; AColor: TColor);
var
  R: TRect;
  Style: TTextStyle;
begin
  Inc(Y, Zp(Gap) div 2);
  FC.Font := FFont;
  FC.Font.Color := AColor;
  FC.Brush.Style := bsClear;
  R := Rect(Zp(Pad), Y, Width - Zp(Pad), Y);
  Style := FC.TextStyle;
  Style.Wordbreak := True;
  Style.SingleLine := False;
  Style.Alignment := taLeftJustify;
  Style.Layout := tlTop;
  DrawText(FC.Handle, PChar(AText), Length(AText), R, DT_CALCRECT or DT_WORDBREAK or DT_NOPREFIX);
  R.Right := Width - Zp(Pad);
  FC.TextRect(R, R.Left, R.Top, AText, Style);
  Y := R.Bottom;
end;

{ A row per entry: the icon, the name, a submodule's commit or a link's
  kind dimmed after it, the last commit's subject, and at the right its
  age and the size. The subjects start where the widest name ends, or
  halfway when it is wider; they are left out when little room is left
  for them, and the ages when the names need theirs. }
procedure TGittanFilesPage.PaintRows(var Y: integer);
var
  i, TextH, X, NameX, Right, NameW, TextY, NameEnd: integer;
  SizeRight, AgeRight, SubjectX, SubjectEnd: integer;
  R, Clip: TRect;
  Detail, Line: string;
  Now_: TDateTime;
  HasLast, Marked: boolean;
  E: TGittanTreeEntry;
begin
  FC.Font := FFont;
  FC.Brush.Style := bsClear;
  TextH := FC.TextHeight('Xg');
  FRowH := Max(TextH, Zp(IconSize)) + 2 * Zp(RowPadY);
  FRowsTop := Y;
  { The rows that fit under MaxPageHeight, room kept for the line that
    tells how many more there are. }
  FShownRows := Length(FEntries);
  if Y + FShownRows * FRowH + Zp(Pad) > MaxPageHeight then
    FShownRows := Max(0, (MaxPageHeight - Y - 3 * Zp(Pad)) div FRowH - 1);
  if FNameCol = 0 then
    for i := 0 to FShownRows - 1 do
    begin
      NameW := FC.TextWidth(FEntries[i].Name);
      Detail := DetailOf(FEntries[i]);
      if Detail <> '' then
        Inc(NameW, Zp(Gap) div 2 + FC.TextWidth(Detail));
      FNameCol := Max(FNameCol, NameW);
    end;
  { The columns, the same for every row. }
  NameX := Zp(Pad) + Zp(Gap) + Zp(IconSize) + 2;
  SizeRight := Width - Zp(Pad) - Zp(Gap) div 2;
  AgeRight := SizeRight - FC.TextWidth(WidestSize) - Zp(Gap);
  NameEnd := AgeRight - FC.TextWidth(WidestAge) - Zp(Gap);
  if NameEnd - NameX < Min(FNameCol, Zp(MinName)) then
  begin
    AgeRight := 0;
    NameEnd := SizeRight - FC.TextWidth(WidestSize) - Zp(Gap);
  end;
  SubjectEnd := NameEnd - Zp(Gap);
  SubjectX := NameX + Min(FNameCol, (NameEnd - NameX) div 2) + 2 * Zp(Gap);
  if (AgeRight = 0) or (SubjectEnd - SubjectX < Zp(MinSubject)) then
    SubjectX := 0
  else
    NameEnd := SubjectX - Zp(Gap);
  Now_ := LocalTimeToUniversal(Now);
  { Only the rows the paint asks for are drawn; every one is a link. }
  if FC = Canvas then
    Clip := Canvas.ClipRect
  else
    Clip := Rect(0, 0, Width, MaxInt);
  for i := 0 to FShownRows - 1 do
  begin
    E := FEntries[i];
    R := Rect(Zp(Pad), Y, Width - Zp(Pad), Y + FRowH);
    if E.Kind = tkFolder then
      AddLink(R, FolderLink + E.Path)
    else
      AddLink(R, EntryLink + IntToStr(i));
    Inc(Y, FRowH);
    if (FC <> Canvas) or (R.Bottom < Clip.Top) or (R.Top > Clip.Bottom) then
      Continue;
    if FKeyed then
      Marked := FSel = i
    else
      Marked := FHot = High(FLinkRects);
    if Marked then
      FillHover(FC, R, Zp(RowRadius), FHover);
    if i <= High(FIcons) then
      FFileIcons.Images.DrawForPPI(FC, R.Left + Zp(Gap) div 2, R.Top + (FRowH - Zp(IconSize)) div 2,
        FIcons[i], FFileIcons.Size, Screen.PixelsPerInch, GetCanvasScaleFactor);
    X := NameX;
    Right := NameEnd;
    TextY := R.Top + (FRowH - TextH) div 2;
    FC.Font.Color := FDim;
    { None for a folder or a submodule. }
    if E.Size >= 0 then
    begin
      Line := ByteSize(E.Size);
      FC.TextOut(SizeRight - FC.TextWidth(Line), TextY, Line);
    end;
    HasLast := (i <= High(FLast)) and (FLast[i].Hash <> '');
    if HasLast and (AgeRight > 0) then
    begin
      Line := RelativeAge(UnixToDateTime(FLast[i].Time), Now_);
      FC.TextOut(AgeRight - FC.TextWidth(Line), TextY, Line);
    end;
    if HasLast and (SubjectX > 0) then
      FC.TextOut(SubjectX, TextY, FitTextRight(FC, FLast[i].Subject, SubjectEnd - SubjectX));
    FC.Font.Color := FText;
    NameW := Min(FC.TextWidth(E.Name), Max(0, Right - X));
    FC.TextOut(X, TextY, FitTextRight(FC, E.Name, Max(0, Right - X)));
    Detail := DetailOf(E);
    if (Detail <> '') and (X + NameW + Zp(Gap) div 2 < Right) then
    begin
      FC.Font.Color := FDim;
      FC.TextOut(X + NameW + Zp(Gap) div 2, TextY,
        FitTextRight(FC, Detail, Right - X - NameW - Zp(Gap) div 2));
    end;
  end;
  if FShownRows < Length(FEntries) then
  begin
    Inc(Y, Zp(Gap));
    PaintNote(Y, Format(rsMoreEntries, [Length(FEntries) - FShownRows]), FDim);
  end;
end;

procedure TGittanFilesPage.Paint;
begin
  FC := Canvas;
  PaintContent;
end;

procedure TGittanFilesPage.PaintContent;
var
  Y, TextH, TitleH, X: integer;
  Line: string;
begin
  FC.Brush.Style := bsSolid;
  FC.Brush.Color := FBack;
  FC.FillRect(Rect(0, 0, Width, Height));
  FLinkRects := nil;
  FLinkUrls := nil;
  FShownRows := 0;
  FC.Font := FFont;
  FC.Brush.Style := bsClear;
  TextH := FC.TextHeight('Xg');
  Y := Zp(Pad);

  { The name with the page's title after it, the commit under them:
    the branch icon, its name and its subject. }
  FC.Font.Size := MulDiv(TitleFontSize, FZoom, 100);
  FC.Font.Style := [fsBold];
  FC.Font.Color := FText;
  TitleH := FC.TextHeight('Xg');
  FC.TextOut(Zp(Pad), Y, FName);
  X := Zp(Pad) + FC.TextWidth(FName) + Zp(Gap);
  FC.Font := FFont;
  FC.Brush.Style := bsClear;
  FC.Font.Color := FDim;
  FC.TextOut(X, Y + TitleH - TextH - 3, rsPageTitle);
  Inc(Y, TitleH + 2);
  if FHasCommit then
  begin
    X := Zp(Pad);
    DrawStatusIcon(FC, HintBranch, X, Y, TextH, FDim);
    Inc(X, TextH + Zp(Gap) div 2);
    Line := FCommitName;
    if FSubject <> '' then
      Line := Line + ' · ' + FSubject;
    FC.Font.Color := FDim;
    FC.TextOut(X, Y, FitTextRight(FC, Line, Max(0, Width - Zp(Pad) - X)));
  end
  else
    FC.TextOut(Zp(Pad), Y, FitTextLeft(FC, FRoot, Width - 2 * Zp(Pad)));
  Inc(Y, TextH);

  if not FHasCommit then
  begin
    Inc(Y, Zp(Pad));
    PaintNote(Y, rsNoCommit, FDim);
  end
  else
  begin
    PaintCrumbs(Y);
    if FError <> '' then
      PaintNote(Y, FError, FErrorColor)
    else if Length(FEntries) = 0 then
      PaintNote(Y, rsEmptyFolder, FDim)
    else
      PaintRows(Y);
  end;

  { Layout sets the height from this. }
  FContentHeight := Y + Zp(Pad);
end;

procedure TGittanFilesPage.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  { The keys go on from the row clicked. }
  if CanFocus then
    SetFocus;
end;

procedure TGittanFilesPage.MouseMove(Shift: TShiftState; X, Y: integer);
var
  P: TPoint;
begin
  inherited MouseMove(Shift, X, Y);
  if FKeyed then
  begin
    P := ClientToScreen(Point(X, Y));
    if P = FMousePos then
      Exit;
    FKeyed := False;
    Invalidate;
  end;
  SetHot(LinkAt(X, Y));
end;

procedure TGittanFilesPage.MouseLeave;
begin
  inherited MouseLeave;
  SetHot(-1);
end;

procedure TGittanFilesPage.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  i, n: integer;
  Url: string;
begin
  inherited MouseUp(Button, Shift, X, Y);
  n := RowAt(Y);
  if n >= 0 then
    FSel := n;
  if (Button = mbRight) and (n >= 0) and Assigned(FOnContext) then
    FOnContext(Self, FEntries[n], ClientToScreen(Point(X, Y)));
  if Button <> mbLeft then
    Exit;
  i := LinkAt(X, Y);
  if i < 0 then
    Exit;
  Url := FLinkUrls[i];
  if Copy(Url, 1, Length(FolderLink)) = FolderLink then
    OpenFolder(Copy(Url, Length(FolderLink) + 1, MaxInt))
  else if Copy(Url, 1, Length(EntryLink)) = EntryLink then
  begin
    n := StrToIntDef(Copy(Url, Length(EntryLink) + 1, MaxInt), -1);
    if Assigned(FOnOpen) and (n >= 0) and (n <= High(FEntries)) then
      FOnOpen(Self, FEntries[n]);
  end;
end;

end.
