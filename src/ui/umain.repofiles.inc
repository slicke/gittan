{ ---------------------------------------------------------------------------
  The Config section
  ---------------------------------------------------------------------------
  Under the tree of changed files sits a section with the repository's
  own files (gittan.repofiles): .gitignore and its kin at the root and
  everything under .github, changed or not, so they are at hand when a
  file shows up that should not. It is a header that folds, remembered
  in the settings, over a second tree like the first, in a panel at the
  bottom of the tree panel; the panel is as high as the rows, up to half
  the panel, and hidden while there is nothing to list. The exclude file
  of the git directory, .git/info/exclude, is listed after them when it
  exists, and the personal commands file, .git/gittan/commands.toml,
  last. A click shows the file through ShowRepoFile, so a changed one
  is selected in the tree above with its diff, and only one of the trees
  keeps a selection. The files listed here are the ones the editor lets
  the user change; see "Editing the repository's files" below. }
procedure TRepoFrame.SetupRepoFiles;
begin
  FRepoPanel := TPanel.Create(Self);
  FRepoPanel.BevelOuter := bvNone;
  FRepoPanel.Caption := '';
  FRepoPanel.Align := alBottom;
  FRepoPanel.Visible := False;
  FRepoPanel.Parent := FTreePanel;
  FRepoHeader := TGittanSectionHeader.Create(Self);
  FRepoHeader.Title := rsRepoFiles;
  FRepoHeader.Align := alTop;
  FRepoHeader.OnToggle := @RepoHeaderToggle;
  FRepoHeader.Parent := FRepoPanel;
  FRepoTree := TTreeView.Create(Self);
  FRepoTree.BorderStyle := bsNone;
  FRepoTree.Images := TreeImages;
  FRepoTree.ReadOnly := True;
  FRepoTree.Options := FileTree.Options;
  FRepoTree.ScrollBars := FileTree.ScrollBars;
  FRepoTree.OnSelectionChanged := @RepoTreeSelectionChanged;
  FRepoTree.Align := alClient;
  FRepoTree.Parent := FRepoPanel;
  FTreePanel.OnResize := @TreePanelResize;
  ColorRepoHeader;
  LayoutRepoFiles;
end;

{ The header takes the file header's palette, the gutter's shade. }
procedure TRepoFrame.ColorRepoHeader;
var
  P: TGittanPalette;
begin
  P := Palette;
  FRepoHeader.SetColors(P.Shade, P.Text, P.Dim, P.Raised, P.Line);
  if FSubHeader <> nil then
    FSubHeader.SetColors(P.Shade, P.Text, P.Dim, P.Raised, P.Line);
end;

{ Fills the section's tree from ListRepoFiles: the root files in their
  fixed order, then .github as a folder, every folder open, then the
  exclude file as one row (Data 2, where the others have 1), since it
  is not under the root, and the personal commands file as another
  (Data 3). }
procedure TRepoFrame.FillRepoFiles;
var
  Files: TStringList;
  Path, Part: string;
  DirNode, Node: TTreeNode;
  i, Start, Sep, Count: integer;
begin
  Files := TStringList.Create;
  FRepoTree.BeginUpdate;
  try
    FRepoTree.Items.Clear;
    ListRepoFiles(FRepo.Root, Files);
    Count := Files.Count;
    for i := 0 to Count - 1 do
    begin
      Path := Files[i];
      DirNode := nil;
      Start := 1;
      repeat
        Sep := Pos('/', Path, Start);
        if Sep = 0 then
          Break;
        Part := Copy(Path, Start, Sep - Start);
        Start := Sep + 1;
        if DirNode = nil then
          Node := FRepoTree.Items.GetFirstNode
        else
          Node := DirNode.GetFirstChild;
        while (Node <> nil) and (Node.Text <> Part) do
          Node := Node.GetNextSibling;
        if Node = nil then
        begin
          Node := FRepoTree.Items.AddChild(DirNode, Part);
          Node.ImageIndex := iconFolder;
          Node.SelectedIndex := iconFolder;
        end;
        DirNode := Node;
      until False;
      Node := FRepoTree.Items.AddChild(DirNode, Copy(Path, Start, MaxInt));
      Node.Data := Pointer(1);
      Node.ImageIndex := iconFile;
      Node.SelectedIndex := iconFile;
    end;
    if (FExcludePath <> '') and FileExists(FExcludePath) then
    begin
      Node := FRepoTree.Items.AddChild(nil, ExcludeShown);
      Node.Data := Pointer(2);
      Node.ImageIndex := iconFile;
      Node.SelectedIndex := iconFile;
      Inc(Count);
    end;
    if (FPersonalPath <> '') and FileExists(FPersonalPath) then
    begin
      Node := FRepoTree.Items.AddChild(nil, PersonalCommandsShown);
      Node.Data := Pointer(3);
      Node.ImageIndex := iconFile;
      Node.SelectedIndex := iconFile;
      Inc(Count);
    end;
    FRepoTree.FullExpand;
  finally
    FRepoTree.EndUpdate;
    Files.Free;
  end;
  if Count > 0 then
    FRepoHeader.Detail := IntToStr(Count)
  else
    FRepoHeader.Detail := '';
  FRepoPanel.Visible := Count > 0;
  LayoutRepoFiles;
end;

{ A section's panel is the header alone while folded, else the header
  and the rows in view, within half the tree panel, or a third of it
  each while both the Repository and the Submodules sections show. The
  tree of changed files gives way last: it keeps room for its rows as
  long as the open sections keep MinSectionRows each, or the rows they
  have when fewer (SectionKeep). }
{ The Commit section gives up room before it runs over the headers and
  the tree of changed files above it, which a high DPI in a low window
  did (the page rows, the filter field and a tall tip left the tree
  nothing and hid the Changes and Commit headings): first the tick tip
  goes, it can be read again with more room, then the message box
  shrinks down to CommitMemoMin, also so that the open sections keep
  their rows (SectionKeep). The tip goes sooner than that: as soon
  as it would hide a row of the tree, since nine changed files in a
  window 900 high had the last one out of sight under it. A note that
  says something of this commit stays. The message box asks for the
  height of its text
  (CommitMemoWanted), so a message of many lines is read without
  scrolling while there is room. }
const
  { The rows an open section keeps before the tree of changed files
    gives up any of its own (LayoutRepoFiles, FitCommitPanel). }
  MinSectionRows = 2;

{ What an open section keeps before the tree of changed files gives up
  any of its own: MinSectionRows of its rows, or the rows it has when
  fewer, so a section of one submodule leaves the tree the room of the
  row it does not have. Nothing for one folded or not shown. }
function SectionKeep(APanel: TPanel; AHeader: TGittanSectionHeader; ATree: TTreeView): integer;
var
  Rows: integer;
  Node: TTreeNode;
begin
  Result := 0;
  if (APanel = nil) or (ATree = nil) or not APanel.Visible or not AHeader.Expanded then
    Exit;
  Rows := 0;
  Node := ATree.Items.GetFirstVisibleNode;
  while (Node <> nil) and (Rows < MinSectionRows) do
  begin
    Inc(Rows);
    Node := Node.GetNextVisible;
  end;
  Result := Rows * Max(ATree.DefaultItemHeight, 8) + 4;
end;

procedure TRepoFrame.FitCommitPanel;
var
  Avail, Full, Over, MemoFull, MemoLeast, TreeRows, Keep, TreeFloor: integer;
  TipWanted, TipShown, NoRoom: boolean;
  Node: TTreeNode;
begin
  if FFittingCommit or (FCommitPanel = nil) or not FCommitPanel.Visible then
    Exit;
  Avail := FTreePanel.ClientHeight - Px(MinFileTree);
  if FSideNav <> nil then
    Dec(Avail, FSideNav.Top + FSideNav.Height);
  if FRepoPanel.Visible then
    Dec(Avail, FRepoHeader.Height);
  if (FSubPanel <> nil) and FSubPanel.Visible then
    Dec(Avail, FSubHeader.Height);
  TipWanted := FCommitBox.Visible and (FCommitNote.Text = rsCommitTickHint);
  TipShown := TipWanted and FCommitNote.Visible;
  { The tip hidden is measured at the width it would have now: the
    sidebar may have been made narrower since it was shown. }
  if TipShown then
    FTipHeight := FCommitNote.Height + FCommitNote.BorderSpacing.Top
  else if TipWanted then
    FTipHeight := FCommitNote.HeightFor(FCommitNote.Parent.ClientWidth -
      FCommitNote.BorderSpacing.Left - FCommitNote.BorderSpacing.Right -
      2 * FCommitNote.BorderSpacing.Around) + FCommitNote.BorderSpacing.Top;
  MemoFull := CommitMemoWanted;
  FMemoWanted := MemoFull;
  MemoLeast := Px(CommitMemoMin);
  { The panel's height with the whole message box and the tip. }
  Full := FCommitPanel.Height;
  if FCommitBox.Visible then
    Inc(Full, MemoFull - FCommitMemo.Height);
  if TipWanted and not TipShown then
    Inc(Full, FTipHeight);
  Over := Full - Avail;
  TreeRows := 0;
  Node := FileTree.Items.GetFirstVisibleNode;
  while Node <> nil do
  begin
    Inc(TreeRows);
    Node := Node.GetNextVisible;
  end;
  { What the open sections keep below the tree (LayoutRepoFiles), and
    the least the tree keeps there: MinFileTree, or its rows when they
    take less. }
  Keep := SectionKeep(FRepoPanel, FRepoHeader, FRepoTree) +
    SectionKeep(FSubPanel, FSubHeader, FSubTree);
  TreeFloor := Px(MinFileTree);
  if TreeRows > 0 then
    TreeFloor := Min(TreeFloor, TreeRows * Max(FileTree.DefaultItemHeight, 8) + 4);
  NoRoom := TipWanted and (Over > 0);
  { What the tree's rows take past MinFileTree, which Avail left it, and
    the sections' rows. }
  if TipWanted and not NoRoom then
    NoRoom := Over + TreeRows * Max(FileTree.DefaultItemHeight, 8) + 4 - Px(MinFileTree) +
      Keep > 0;
  { The message box gives way to the sections' rows too, once the tip
    has: the tree would else keep its own and leave them none. It keeps
    TreeFloor and no more, as LayoutRepoFiles has it, so the box may
    have what a short tree leaves of MinFileTree; an empty tree keeps
    MinFileTree for its placeholder. }
  Over := Over + Keep - (Px(MinFileTree) - TreeFloor);
  if NoRoom then
    Dec(Over, FTipHeight);
  FFittingCommit := True;
  try
    FTipNoRoom := NoRoom;
    if TipWanted then
      FCommitNote.Visible := not NoRoom;
    FCommitMemo.Height := MemoFull - EnsureRange(Over, 0, MemoFull - MemoLeast);
  finally
    FFittingCommit := False;
  end;
end;

{ The height the message box would take: CommitMemoHeight, or what its
  text needs once that is more, up to CommitMemoMax and a third of the
  tree panel. The widgetset says what the text needs where it can
  (Cocoa's layout, the lines of a Windows edit control); elsewhere the
  text is measured as wrapped at the box's width, which may be a line
  off. }
function TRepoFrame.CommitMemoWanted: integer;
var
  Need, Most: integer;
  {$IF not (defined(LCLCocoa) or defined(LCLWin32))}
  C: TCanvas;
  R: TRect;
  S: string;
  {$ENDIF}
begin
  Result := Px(CommitMemoHeight);
  if not FCommitMemo.HandleAllocated then
    Exit;
  {$IF defined(LCLCocoa)}
  Need := MemoFullHeight(FCommitMemo.Handle);
  {$ELSEIF defined(LCLWin32)}
  Need := MemoFullHeight(FCommitMemo);
  {$ELSE}
  S := FCommitMemo.Text;
  { A line break at the end is a line to write on. }
  if (S = '') or (S[Length(S)] in [#10, #13]) then
    S := S + 'X';
  C := MeasureCanvas(FCommitMemo.Font);
  R := Rect(0, 0, Max(FCommitMemo.ClientWidth - Px(12), Px(40)), 0);
  DrawText(C.Handle, PChar(S), Length(S), R,
    DT_CALCRECT or DT_WORDBREAK or DT_NOPREFIX or DT_EDITCONTROL);
  Need := R.Bottom + FCommitMemo.Height - FCommitMemo.ClientHeight + Px(10);
  {$ENDIF}
  Most := Max(Result, Min(Px(CommitMemoMax), FTreePanel.ClientHeight div 3));
  Result := EnsureRange(Need, Result, Most);
end;

procedure TRepoFrame.LayoutRepoFiles;
var
  Limit, Room, Open, TreeKeep, TreeFloor, TreeRows: integer;
  Node: TTreeNode;

  { A panel at the bottom grows or shrinks at its top edge: alBottom
    orders the panels by their bottom edges, and one that kept its top
    could end up above the one it stood under. }
  procedure SetHeight(APanel: TPanel; AHeight: integer);
  begin
    APanel.SetBounds(APanel.Left, APanel.Top + APanel.Height - AHeight, APanel.Width, AHeight);
  end;

  function Opened(APanel: TPanel; AHeader: TGittanSectionHeader): boolean;
  begin
    Result := (APanel <> nil) and APanel.Visible and AHeader.Expanded;
  end;

  function RowHeightOf(ATree: TTreeView): integer;
  begin
    Result := ATree.DefaultItemHeight;
    if Result < 8 then
      Result := 20;
  end;

  { What a list's rows take, all of them shown. }
  function RowsHeight(ATree: TTreeView): integer;
  var
    Rows: integer;
    Node: TTreeNode;
  begin
    Rows := 0;
    Node := ATree.Items.GetFirstVisibleNode;
    while Node <> nil do
    begin
      Inc(Rows);
      Node := Node.GetNextVisible;
    end;
    Result := Rows * RowHeightOf(ATree) + 4;
  end;

  function SectionHeight(AHeader: TGittanSectionHeader; ATree: TTreeView): integer;
  begin
    Result := AHeader.Height;
    { A list with no room for a row is not shown at all: a tree view
      laid out 0 px high never draws its rows on Cocoa, even once it
      has room. }
    ATree.Visible := AHeader.Expanded and (Limit >= RowHeightOf(ATree));
    if not ATree.Visible then
      Exit;
    Result := Result + Min(RowsHeight(ATree), Limit);
  end;

  { Both sections open: the one whose rows take less is laid out first
    with half the room, and the other gets what it left, so a short
    list does not cut a long one to half. }
  procedure SplitSections(AFirstPanel, ASecondPanel: TPanel;
    AFirstHeader, ASecondHeader: TGittanSectionHeader; AFirstTree, ASecondTree: TTreeView;
    ABase: integer);
  var
    H: integer;
  begin
    Limit := Min(ABase, Room div 2);
    H := SectionHeight(AFirstHeader, AFirstTree);
    SetHeight(AFirstPanel, H);
    Limit := Min(ABase, Room - (H - AFirstHeader.Height));
    SetHeight(ASecondPanel, SectionHeight(ASecondHeader, ASecondTree));
  end;

begin
  FitCommitPanel;
  Limit := FTreePanel.ClientHeight div 2;
  if (FSubPanel <> nil) and FSubPanel.Visible and FRepoPanel.Visible then
    Limit := FTreePanel.ClientHeight div 3;
  { The lists share what the page rows, the headers and the Commit
    section leave, less the tree of changed files' share, which got
    nothing when the window was low (nine submodules and the Commit
    section took it all, and the tree never drew again). }
  Room := FTreePanel.ClientHeight;
  if FSideNav <> nil then
    Dec(Room, FSideNav.Top + FSideNav.Height);
  if (FCommitPanel <> nil) and FCommitPanel.Visible then
    Dec(Room, FCommitPanel.Height);
  if FRepoPanel.Visible then
    Dec(Room, FRepoHeader.Height);
  if (FSubPanel <> nil) and FSubPanel.Visible then
    Dec(Room, FSubHeader.Height);
  Open := Ord(Opened(FRepoPanel, FRepoHeader)) + Ord(Opened(FSubPanel, FSubHeader));
  { What the tree of changed files keeps: its rows, less what the open
    sections need to keep their least, but never less than its floor.
    The floor is MinFileTree while it has no rows, which the placeholder
    fits in, and the height of its rows when they take less: a floor
    above them left the space under two changed files empty while an
    open section in a low window got no row and hid its list. }
  TreeRows := 0;
  Node := FileTree.Items.GetFirstVisibleNode;
  while Node <> nil do
  begin
    Inc(TreeRows);
    Node := Node.GetNextVisible;
  end;
  TreeKeep := TreeRows * Max(FileTree.DefaultItemHeight, 8) + 4;
  TreeFloor := Px(MinFileTree);
  if TreeRows > 0 then
    TreeFloor := Min(TreeFloor, TreeKeep);
  TreeKeep := Max(TreeFloor, Min(Max(TreeFloor, TreeKeep),
    Room - SectionKeep(FRepoPanel, FRepoHeader, FRepoTree) -
    SectionKeep(FSubPanel, FSubHeader, FSubTree)));
  Dec(Room, TreeKeep);
  Room := Max(0, Room);
  if Open = 2 then
  begin
    if RowsHeight(FRepoTree) <= RowsHeight(FSubTree) then
      SplitSections(FRepoPanel, FSubPanel, FRepoHeader, FSubHeader, FRepoTree, FSubTree, Limit)
    else
      SplitSections(FSubPanel, FRepoPanel, FSubHeader, FRepoHeader, FSubTree, FRepoTree, Limit);
    Exit;
  end;
  if Open > 0 then
    Limit := Min(Limit, Room div Open);
  SetHeight(FRepoPanel, SectionHeight(FRepoHeader, FRepoTree));
  if FSubPanel <> nil then
    SetHeight(FSubPanel, SectionHeight(FSubHeader, FSubTree));
end;

procedure TRepoFrame.RepoHeaderToggle(Sender: TObject);
begin
  LayoutRepoFiles;
end;

procedure TRepoFrame.FileTreeFolded(Sender: TObject; Node: TTreeNode);
begin
  if not FTreeFolding then
    LayoutRepoFiles;
end;

procedure TRepoFrame.TreePanelResize(Sender: TObject);
begin
  LayoutRepoFiles;
  {$IFDEF OWNBAR}
  { The title bar's shade follows the sidebar's width. }
  if OwnBar <> nil then
    OwnBar.Invalidate;
  {$ENDIF}
end;

procedure TRepoFrame.RepoTreeSelectionChanged(Sender: TObject);
var
  Node: TTreeNode;
begin
  Node := FRepoTree.Selected;
  if (Node = nil) or (Node.Data = nil) or (FRepo.Root = '') then
    Exit;
  FSubTree.Selected := nil;
  if Node.Data = Pointer(2) then
  begin
    { The exclude file is never in the tree above: it is not tracked. }
    FileTree.Selected := nil;
    OpenFile(FExcludePath);
    Exit;
  end;
  if Node.Data = Pointer(3) then
  begin
    FileTree.Selected := nil;
    OpenFile(FPersonalPath);
    Exit;
  end;
  ShowRepoFile(Node.GetTextPath);
end;

{ Selects the row of APath in the section without showing the file, or
  clears the selection for '', as after a refresh rebuilt the rows. }
procedure TRepoFrame.SelectRepoNode(const APath: string);
var
  Node: TTreeNode;
begin
  FRepoTree.OnSelectionChanged := nil;
  try
    FRepoTree.Selected := nil;
    if APath = '' then
      Exit;
    Node := FRepoTree.Items.GetFirstNode;
    while Node <> nil do
    begin
      if (Node.Data <> nil) and (Node.GetTextPath = APath) then
      begin
        FRepoTree.Selected := Node;
        Exit;
      end;
      Node := Node.GetNext;
    end;
  finally
    FRepoTree.OnSelectionChanged := @RepoTreeSelectionChanged;
  end;
end;

{ ---------------------------------------------------------------------------
  Add to .gitignore
  ---------------------------------------------------------------------------
  The file menu offers to hide an untracked file: the patterns that would
  (IgnorePatterns: the file itself, its extension, its folder) as the
  items of two submenus, one for .gitignore at the root, one for
  .git/info/exclude, which is not committed. A tracked file cannot be
  ignored, so the menus are disabled for anything else. The pattern is
  kept in the item's Hint, since the caption doubles ampersands. }
procedure TRepoFrame.FillIgnoreMenus(const APath: string);
var
  Patterns: TStringArray;
  Untracked: boolean;
  i: integer;

  procedure AddTo(AMenu: TMenuItem; const APattern: string);
  var
    Item: TMenuItem;
  begin
    Item := TMenuItem.Create(AMenu);
    Item.Caption := StringReplace(APattern, '&', '&&', [rfReplaceAll]);
    Item.Hint := APattern;
    Item.OnClick := @MenuIgnoreClick;
    AMenu.Add(Item);
  end;

begin
  FIgnoreMenu.Clear;
  FExcludeMenu.Clear;
  i := StatIndexOf(APath);
  Untracked := (i >= 0) and (FStats[i].Kind = ckUntracked);
  Patterns := IgnorePatterns(APath);
  for i := 0 to High(Patterns) do
  begin
    AddTo(FIgnoreMenu, Patterns[i]);
    AddTo(FExcludeMenu, Patterns[i]);
  end;
  FIgnoreMenu.Enabled := Untracked and (Length(Patterns) > 0);
  FExcludeMenu.Enabled := FIgnoreMenu.Enabled;
end;

{ Writes the pattern and reloads: the file leaves the tree, and a
  .gitignore joins it as changed. }
procedure TRepoFrame.MenuIgnoreClick(Sender: TObject);
var
  Item: TMenuItem;
  FileName, Shown: string;
begin
  Item := Sender as TMenuItem;
  if FRepo.Root = '' then
    Exit;
  if Item.Parent = FExcludeMenu then
  begin
    FileName := FExcludePath;
    Shown := ExcludeShown;
    { The info folder is the git directory's, and a link there would
      take the write elsewhere, as a link at the file itself would. }
    if (FileName <> '') and not ReachedWithoutLink(FRepo.GitDir, ExcludeFile) then
      FileName := '';
  end
  else
  begin
    Shown := RepoRootFiles[0];
    FileName := IncludeTrailingPathDelimiter(FRepo.Root) + Shown;
  end;
  if (FileName <> '') and AddIgnorePattern(FileName, Item.Hint) then
  begin
    StatusNote(Format(rsIgnoreAdded, [Item.Hint, Shown]));
    RefreshRepository;
  end
  else
    StatusNote(Format(rsIgnoreFailed, [Shown]), True);
end;

{ ---------------------------------------------------------------------------
  Git LFS in .gitattributes
  ---------------------------------------------------------------------------
  Track with Git LFS offers the file's patterns (LfsTrackPatterns: its
  extension, the file itself) that the root .gitattributes does not
  track yet, for a file in the work tree; Stop Tracking those of its
  patterns it tracks (LfsPatternsOf). They write the file as git lfs
  track and untrack do, without git-lfs; files already committed are
  left as they are, and move when they are committed next. The pattern
  is kept in the item's Hint, as for the ignore menus; the caption
  shows a [[:space:]] as the space it stands for. }
procedure TRepoFrame.FillLfsMenus(const APath: string);
var
  Attrs, Pattern: string;
  Tracked: TStringArray;

  procedure AddTo(AMenu: TMenuItem; const APattern: string; AClick: TNotifyEvent);
  var
    Item: TMenuItem;
  begin
    Item := TMenuItem.Create(AMenu);
    Item.Caption := StringReplace(StringReplace(APattern, '[[:space:]]', ' ', [rfReplaceAll]),
      '&', '&&', [rfReplaceAll]);
    Item.Hint := APattern;
    Item.OnClick := AClick;
    AMenu.Add(Item);
  end;

begin
  FLfsTrackMenu.Clear;
  FLfsUntrackMenu.Clear;
  Attrs := '';
  if (FRepo.Root <> '') and (APath <> '') then
    try
      if FileExists(IncludeTrailingPathDelimiter(FRepo.Root) + RepoRootFiles[1]) then
        Attrs := ReadFileBytes(IncludeTrailingPathDelimiter(FRepo.Root) + RepoRootFiles[1]);
    except
      Attrs := '';
    end;
  Tracked := LfsTrackedPatterns(Attrs);
  if (APath <> '') and FileExists(ContextFullPath) then
    for Pattern in LfsTrackPatterns(APath) do
      if AnsiIndexStr(Pattern, Tracked) < 0 then
        AddTo(FLfsTrackMenu, Pattern, @MenuLfsTrackClick);
  if APath <> '' then
    for Pattern in LfsPatternsOf(Attrs, APath) do
      AddTo(FLfsUntrackMenu, Pattern, @MenuLfsUntrackClick);
  FLfsTrackMenu.Enabled := FLfsTrackMenu.Count > 0;
  FLfsUntrackMenu.Enabled := FLfsUntrackMenu.Count > 0;
end;

{ The banner reads the state again: the repository may have files in
  Git LFS now, or none. }
procedure TRepoFrame.MenuLfsTrackClick(Sender: TObject);
var
  Item: TMenuItem;
begin
  Item := Sender as TMenuItem;
  if FRepo.Root = '' then
    Exit;
  if AddLfsTrack(IncludeTrailingPathDelimiter(FRepo.Root) + RepoRootFiles[1], Item.Hint) then
  begin
    StatusNote(Format(rsLfsTracked, [Item.Hint]));
    FLfsChecked := '';
    RefreshRepository;
  end
  else
    StatusNote(Format(rsIgnoreFailed, [RepoRootFiles[1]]), True);
end;

procedure TRepoFrame.MenuLfsUntrackClick(Sender: TObject);
var
  Item: TMenuItem;
begin
  Item := Sender as TMenuItem;
  if FRepo.Root = '' then
    Exit;
  if RemoveLfsTrack(IncludeTrailingPathDelimiter(FRepo.Root) + RepoRootFiles[1], Item.Hint) then
  begin
    StatusNote(Format(rsLfsUntracked, [Item.Hint]));
    FLfsChecked := '';
    RefreshRepository;
  end
  else
    StatusNote(Format(rsIgnoreFailed, [RepoRootFiles[1]]), True);
end;

{ ---------------------------------------------------------------------------
  Editing the repository's files
  ---------------------------------------------------------------------------
  The editor is a viewer, except for the files the Config section
  lists: a .gitignore or a workflow is what one wants to touch while
  looking at a change, so the file view of one of them is open to edits.
  OpenFile asks RepoFileName and calls BeginEdit, which lifts read-only
  mode and puts Revert and Save pills in the header (Cmd+Z and Shift+Cmd+Z
  undo and redo through the editor's own keymap); the diff view of such a
  file offers an Edit pill that opens the file view. A dot after the
  file name, the pills and File > Save (Cmd+S) follow Edit.Modified
  through UpdateEditState. Whatever replaces the editor's text (OpenFile,
  ShowText, ShowSummary, OpenRepository) first runs FlushEdit, which
  offers to save unsaved changes, then LeaveEdit; closing the window
  asks through FormCloseQuery, with a Cancel. A save writes the file
  with the encoding and line ends it was read with, notes it in the
  status bar and refreshes the repository, so the tree shows the result
  at once; the watcher otherwise leaves an edit alone (RefreshRepository)
  and the header says when the file changed on disk behind it. }

{ Whether AFileName, a full name, is one of the repository's own files:
  the exclude file or the personal commands file in the git directory,
  neither a link nor in a folder that is one, or a file under the root
  that IsRepoFile accepts and that is reached through no link. }
function TRepoFrame.RepoFileName(const AFileName: string): boolean;
var
  Root, Rel: string;
begin
  if (AFileName <> '') and ((AFileName = FExcludePath) or (AFileName = FPersonalPath)) then
    Exit(not IsLinkPath(AFileName) and not IsLinkPath(ExtractFileDir(AFileName)));
  if FRepo.Root = '' then
    Exit(False);
  Root := IncludeTrailingPathDelimiter(FRepo.Root);
  if Copy(AFileName, 1, Length(Root)) <> Root then
    Exit(False);
  Rel := StringReplace(Copy(AFileName, Length(Root) + 1, MaxInt), PathDelim, '/', [rfReplaceAll]);
  { A committed link (.gitignore -> .git/config) is not edited: a save
    would write where it points. }
  Result := IsRepoFile(Rel) and ReachedWithoutLink(FRepo.Root, Rel);
end;

{ Opens the loaded file AFileName to edits. }
procedure TRepoFrame.BeginEdit(const AFileName: string);
begin
  FEditPath := AFileName;
  FEditStamp := FileAge(AFileName);
  Edit.ModeReadOnly := False;
  FHeader.SetActions([rsRevertAction, rsSaveAction]);
  UpdateEditState;
end;

{ Offers to save unsaved changes before the editor's text is replaced.
  Declining drops them; there is no way to stay, since the caller is
  already on its way elsewhere, so Escape and the close box do nothing
  rather than drop them unasked. }
procedure TRepoFrame.FlushEdit;
begin
  if (FEditPath = '') or not Edit.Modified then
    Exit;
  HoldRefresh;
  try
    if AskDlg(rsAppName, Format(rsSaveAsk, [ExtractFileName(FEditPath)]),
      mtConfirmation, [mrYes, rsSaveAction, 'IsDefault', mrNo, rsDontSave,
      'NoCancel'], 0) = mrYes then
    begin
      { A failed save (a locked or read-only file) asks again: the caller
        replaces the text next, so giving up has to be the user's word. }
      while not SaveEdit(False) do
        if AskDlg(rsAppName, Format(rsSaveFailedAsk, [ExtractFileName(FEditPath)]),
          mtWarning, [mrYes, rsSaveAgain, 'IsDefault', mrNo, rsDontSave,
          'NoCancel'], 0) <> mrYes then
        begin
          Edit.Modified := False;
          Break;
        end;
    end
    else
      Edit.Modified := False;
  finally
    ReleaseRefresh;
  end;
end;

{ Ends the edit: the editor is read-only again. The pills go with the
  next title the header gets. }
procedure TRepoFrame.LeaveEdit;
begin
  if FEditPath = '' then
    Exit;
  FEditPath := '';
  Edit.ModeReadOnly := True;
  Edit.Modified := False;
  UpdateEditState;
end;

{ The dot, the pills and File > Save follow whether there is anything to
  save. The pills are left alone outside an edit: the diff view has one
  of its own. }
procedure TRepoFrame.UpdateEditState;
var
  Dirty: boolean;
begin
  Dirty := (FEditPath <> '') and Edit.Modified;
  FHeader.SetModified(Dirty);
  if FEditPath <> '' then
  begin
    FHeader.SetActionEnabled(0, Dirty);
    FHeader.SetActionEnabled(1, Dirty);
  end;
  if FSaveItem <> nil then
    FSaveItem.Enabled := Dirty;
end;

{ Writes the edited file; ARefresh reloads the repository so the tree
  shows the result at once. False when the write failed, which the
  status bar says. }
function TRepoFrame.SaveEdit(ARefresh: boolean): boolean;
var
  Shown, Stamp: string;
  Age: LongInt;
  Written: TMemoryStream;
  OnDisk: RawByteString;
  Ours: boolean;
begin
  Result := False;
  if FEditPath = '' then
    Exit;
  Shown := ExtractFileName(FEditPath);
  { Checked again: a pull may have made the file a link since it was
    opened, and the save would write where it points. }
  if not RepoFileName(FEditPath) then
  begin
    StatusNote(Format(rsSaveFailed, [Shown, rsSaveNotRepoFile]), True);
    Exit;
  end;
  try
    Edit.SaveToFile(FEditPath);
  except
    on E: Exception do
    begin
      StatusNote(Format(rsSaveFailed, [Shown, E.Message]), True);
      Exit;
    end;
  end;
  { The stamps are of what the editor wrote only when the file holds
    just that, read between two looks that tell the same: another tool
    may have written the file right after the save, and its stamp kept
    as the editor's would have the editor show the old text as the
    disk's, and save over the other's later. Then no stamp is kept, and
    the next look reads the file again. }
  Stamp := ShownFileStamp(FEditPath);
  Age := FileAge(FEditPath);
  Ours := False;
  Written := TMemoryStream.Create;
  try
    try
      OnDisk := ReadFileBytes(FEditPath);
      Edit.Strings.SaveToStream(Written, Edit.Strings.Encoding,
        Edit.Strings.IsSavingWithSignature);
      Ours := (Written.Size = Length(OnDisk)) and
        ((Written.Size = 0) or CompareMem(Written.Memory, Pointer(OnDisk), Written.Size)) and
        (ShownFileStamp(FEditPath) = Stamp);
    except
      Ours := False;
    end;
  finally
    Written.Free;
  end;
  if Ours then
  begin
    FEditStamp := Age;
    FFileStamp := Stamp;
  end
  else
  begin
    FEditStamp := Low(LongInt);
    FFileStamp := '';
  end;
  FHeader.SetNote('');
  { A .gitattributes may make files lockable or put them in Git LFS,
    which the check reads again, as after Track with Git LFS. }
  if SameText(Shown, RepoRootFiles[1]) then
    FLfsChecked := '';
  StatusNote(Format(rsSaved, [Shown]));
  Result := True;
  if ARefresh then
    RefreshRepository;
end;

{ Drops the changes and loads the file from disk again, at the same
  place, after asking: the undo history goes with them. }
procedure TRepoFrame.RevertEdit;
var
  TopLine: integer;
begin
  if (FEditPath = '') or not Edit.Modified then
    Exit;
  if AskDlg(rsAppName, Format(rsRevertAsk, [ExtractFileName(FEditPath)]),
    mtConfirmation, [mrYes, rsRevertAction, mrCancel, rsCancelButton, 'IsCancel'], 0) <> mrYes then
    Exit;
  TopLine := Edit.LineTop;
  Edit.Modified := False;
  { The file view is the file's text: a .po file stays raw. }
  OpenFile(FEditPath, True);
  Edit.LineTop := Min(TopLine, Max(Edit.Strings.Count - 1, 0));
end;

{ A pill in the header: Revert or Save during an edit, else Edit on the
  diff view of a repository file, which opens its file view; the file
  stays selected in the section, not in the tree above, so a click there
  brings the diff back. }
procedure TRepoFrame.HeaderAction(Sender: TObject; AIndex: integer);
var
  Path: string;
begin
  if FEditPath <> '' then
  begin
    if AIndex = 0 then
      RevertEdit
    else
      SaveEdit(True);
    Exit;
  end;
  { Open and Save As... on a file of the Files page (umain.files.inc). }
  if FView = gvBlob then
  begin
    if AIndex = 0 then
      OpenBlobOutside
    else if AIndex = 1 then
      SaveBlobAs
    else
      BlobLockAction;
    Exit;
  end;
  if FView = gvMerge then
  begin
    MergeHeaderAction(AIndex);
    Exit;
  end;
  { Download, of an image or binary file in Git LFS: its own pill, after
    the conflict's when the file is in conflict. }
  if (FView in [gvImage, gvBinary]) and (FLfsSides <> nil) and (AIndex = FLfsPill) then
  begin
    StartLfsDownload(FCurrentPath, FLfsSides);
    Exit;
  end;
  { Show as Text of a binary file, and Show as Binary of one shown so. }
  if ((FView = gvBinary) or (FView = gvChanges) and (FDecoded <> '')) and
    (FCurrentPath <> '') and (FAsTextPill >= 0) and (AIndex = FAsTextPill) then
  begin
    Path := FCurrentPath;
    if FView = gvBinary then
    begin
      FPlainPath := Path;
      FBinaryPath := '';
    end
    else
    begin
      FPlainPath := '';
      FBinaryPath := Path;
    end;
    ShowChanges(Path);
    if (FPlainPath = Path) and (FView = gvBinary) then
    begin
      FPlainPath := '';
      StatusNote(rsCannotShowAsText, True);
    end;
    Exit;
  end;
  if ConflictHeaderAction(AIndex) then
    Exit;
  if FView = gvSubmodule then
  begin
    if AIndex = FSubUpdatePill then
      UpdateSubmodulesAsk(FSubShown)
    else
      OpenShownSubmodule;
    Exit;
  end;
  if (FView <> gvChanges) or (FCurrentPath = '') or (FRepo.Root = '') or
    (FDecoded <> '') then
    Exit;
  { Unkeep shows the file's kept changes again (see umain.discard.inc). }
  if (FHeaderUnkeep >= 0) and (AIndex = FHeaderUnkeep) then
  begin
    UnkeepFile;
    Exit;
  end;
  { Include All takes the file's changes left out back into the commit
    (see umain.leaveout.inc). }
  if (FHeaderInclude >= 0) and (AIndex = FHeaderInclude) then
  begin
    IncludeFile;
    Exit;
  end;
  Path := FCurrentPath;
  FileTree.Selected := nil;
  OpenFile(IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(Path));
  SelectRepoNode(Path);
end;

procedure TRepoFrame.EditChangeModified(Sender: TObject);
begin
  UpdateEditState;
end;

procedure TRepoFrame.MenuSaveClick(Sender: TObject);
begin
  if FEditPath <> '' then
    SaveEdit(True);
end;

{ Unsaved changes hold the window open until they are saved or dropped,
  the merge editor's ticks and edits too. }
procedure TRepoFrame.FormCloseQuery(Sender: TObject; var CanClose: boolean);
begin
  CanClose := True;
  if (FEditPath <> '') and Edit.Modified then
    case AskDlg(rsAppName, Format(rsSaveAsk, [ExtractFileName(FEditPath)]),
        mtConfirmation, [mrYes, rsSaveAction, 'IsDefault', mrNo, rsDontSave,
        mrCancel, rsCancelButton, 'IsCancel'], 0) of
      mrYes: CanClose := SaveEdit(False);
      { Don't Save leaves the edits marked: another tab may still cancel
        the quit, and they must be asked for again then. Nothing reads
        the mark once the window closes. }
      mrNo: ;
      else
        CanClose := False;
    end;
  if CanClose then
    CanClose := FlushMerge(True);
end;
