{%MainUnit umain.pp}

{ The terminal (spec/terminal.md): the user's shell in the repository's
  root, in a panel under the editor with a splitter over it. View >
  Terminal (Cmd+J on macOS, Ctrl+J elsewhere, as VS Code's panel) shows
  it, gives it the focus when it is shown already and hides it when it
  has the focus. It is made the first time it is shown and keeps its
  shell while hidden; a shell that ends (exit) hides it, and the next
  show starts another.

  The panel has three more views: the Git Log (gittan.cmdlogview), the
  commands Gittan ran in this repository, Search
  (gittan.searchview), a text looked for in every file of it, and Checks
  (gittan.checksview, umain.checks.inc), the logs of a pull request's
  failing checks. A strip
  of tabs over them (gittan.paneltabs) picks one; View > Git Log shows
  the panel with that one, as View > Terminal does with the terminal,
  and Edit > Find in Repository with the search. }

const
  BottomTerminal = 0;
  BottomCmdLog = 1;
  BottomSearch = 2;
  { Last, as it goes with the forge. }
  BottomChecks = 3;
  { The hits a search lists. }
  SearchLimit = 2000;
  { The longest selection taken as the text to search for. }
  SearchSelection = 200;


function TRepoFrame.BottomShown(ATab: integer): boolean;
begin
  Result := (FBottomPanel <> nil) and FBottomPanel.Visible and (FBottomTab = ATab);
end;

procedure TRepoFrame.MenuTerminalClick(Sender: TObject);
begin
  if BottomShown(BottomTerminal) then
  begin
    if FTermView.Focused then
      ShowBottom(False)
    else if FTermView.CanFocus then
      FTermView.SetFocus;
  end
  else
    ShowBottom(True, BottomTerminal);
end;

procedure TRepoFrame.MenuCmdLogClick(Sender: TObject);
begin
  if BottomShown(BottomCmdLog) then
  begin
    if FCmdLogView.Focused then
      ShowBottom(False)
    else if FCmdLogView.CanFocus then
      FCmdLogView.SetFocus;
  end
  else
    ShowBottom(True, BottomCmdLog);
end;

{ Edit > Find in Repository: the panel with the Search view and the
  focus in its field, whatever had it; a word or a piece of a row
  selected in the editor is searched for at once. With the focus in the
  Search view already it hides the panel, as the tab's close button
  does, as View > Terminal and View > Git Log hide theirs. }
procedure TRepoFrame.MenuSearchClick(Sender: TObject);
var
  Sel: string;
  From: TATSynEdit;
begin
  if BottomShown(BottomSearch) and FSearchView.HasFocus then
  begin
    BottomTabClose(FBottomTabs);
    Exit;
  end;
  Sel := '';
  { The old side of Side by Side has a selection of its own. }
  From := nil;
  if Edit.Visible and Edit.Focused then
    From := Edit
  else if (FEditOld <> nil) and FEditOld.Visible and FEditOld.Focused then
    From := FEditOld;
  if From <> nil then
  begin
    Sel := Trim(UTF8Encode(From.TextSelected));
    if (Length(Sel) > SearchSelection) or (Pos(#10, Sel) > 0) or (Pos(#13, Sel) > 0) then
      Sel := '';
  end;
  ShowBottom(True, BottomSearch);
  FSearchView.Activate(Sel);
end;

{ The status bar's button shows or hides the panel, whatever has the
  focus: a click that only moved the focus would look like nothing. It
  comes back with the view it had. }
procedure TRepoFrame.PanelButtonClick;
begin
  ShowBottom((FBottomPanel = nil) or not FBottomPanel.Visible);
end;

{ The list beside it: the panel's views, each shown by a pick. }
procedure TRepoFrame.PanelMenuClick(const AScreenRect: TRect);
begin
  FPanelPopup.Clear;
  FPanelPopup.Add(rsBottomTerminal, ShortcutLabel(ShortCut(VK_J, [ssModifier])),
    BottomShown(BottomTerminal), BottomTerminal);
  FPanelPopup.Add(rsBottomCmdLog, '', BottomShown(BottomCmdLog), BottomCmdLog);
  FPanelPopup.Add(rsBottomSearch, ShortcutLabel(ShortCut(VK_F, [ssModifier, ssAlt, ssShift])),
    BottomShown(BottomSearch), BottomSearch);
  if HasChecks then
    FPanelPopup.Add(rsBottomChecks, '', BottomShown(BottomChecks), BottomChecks);
  FPanelPopup.Popup(AScreenRect);
end;

procedure TRepoFrame.PanelPopupPick(Sender: TObject; AIndex: integer);
begin
  ShowBottom(True, FPanelPopup.TagOf(AIndex));
end;

function TRepoFrame.TermFocused: boolean;
begin
  Result := BottomShown(BottomTerminal) and FTermView.Focused;
end;

{ The panel's keys are its own while one of its views has the focus. }
function TRepoFrame.BottomFocused: boolean;
begin
  Result := TermFocused or (BottomShown(BottomCmdLog) and FCmdLogView.Focused) or
    (BottomShown(BottomSearch) and FSearchView.HasFocus) or
    (BottomShown(BottomChecks) and FChecksView.HasFocus);
end;

procedure TRepoFrame.BottomTabPick(Sender: TObject);
begin
  if FBottomTabs.Index = BottomChecks then
    OwnChecks;
  ShowBottom(True, FBottomTabs.Index);
end;

procedure TRepoFrame.BottomTabClose(Sender: TObject);
begin
  ShowBottom(False);
end;

procedure TRepoFrame.ShowTerminal(AShow: boolean);
begin
  if AShow then
    ShowBottom(True, BottomTerminal)
  else
    ShowBottom(False);
end;

{ Shows the panel with the view ATab (the one it had for -1), or hides
  it. }
{ The Git Log and Search are the repository's open now: as the panel is
  shown, and as a repository is closed or opened while it stays so. }
procedure TRepoFrame.BottomFollowRepo;
begin
  if FBottomPanel = nil then
    Exit;
  FCmdLogView.Root := FRepo.Root;
  { Another repository's hits are not this one's. }
  if FSearchRoot <> FRepo.Root then
  begin
    AbandonSearchJob;
    FSearchRoot := FRepo.Root;
    FSearchView.Clear;
  end;
end;

procedure TRepoFrame.ShowBottom(AShow: boolean; ATab: integer);
var
  Dir: string;
  HadFocus: boolean;
begin
  if not AShow then
  begin
    if FBottomPanel = nil then
      Exit;
    { The editor takes the focus only from the panel: a shell that
      ends while the user types elsewhere leaves them there. }
    HadFocus := FTermView.Focused or FCmdLogView.Focused or FSearchView.HasFocus or
      FChecksView.HasFocus;
    FBottomPanel.Visible := False;
    FTermSplitter.Visible := False;
    FStatus.SetPanel(False);
    if HadFocus and Edit.Visible and Edit.CanFocus then
      Edit.SetFocus;
    Exit;
  end;
  if FBottomPanel = nil then
  begin
    FBottomPanel := TPanel.Create(Self);
    FBottomPanel.Visible := False;
    FBottomPanel.BevelOuter := bvNone;
    FBottomPanel.Caption := '';
    FBottomPanel.Parent := EditorPanel;
    FBottomPanel.Align := alBottom;
    FBottomPanel.Height := Max(Px(160), EditorPanel.ClientHeight div 3);
    FBottomTabs := TGittanPanelTabs.Create(Self);
    FBottomTabs.Parent := FBottomPanel;
    FBottomTabs.Align := alTop;
    UpdateBottomTabs;
    FBottomTabs.OnPick := @BottomTabPick;
    FBottomTabs.OnClose := @BottomTabClose;
    FTermView := TGittanTermView.Create(Self);
    FTermView.Visible := False;
    FTermView.Parent := FBottomPanel;
    FTermView.Align := alClient;
    FTermView.OnExit := @TermExit;
    FTermView.OnLinkCheck := @TermLinkCheck;
    FTermView.OnLink := @TermLinkClick;
    FTermView.Font.Assign(Edit.Font);
    FTermView.Font.Size := EditorFontSize(Edit);
    FCmdLogView := TGittanCmdLogView.Create(Self);
    FCmdLogView.Visible := False;
    FCmdLogView.Parent := FBottomPanel;
    FCmdLogView.Align := alClient;
    FCmdLogView.Font.Assign(Edit.Font);
    FCmdLogView.Font.Size := EditorFontSize(Edit);
    FSearchView := TGittanSearchView.Create(Self);
    FSearchView.Visible := False;
    FSearchView.Parent := FBottomPanel;
    FSearchView.Align := alClient;
    FSearchView.OnSearch := @SearchAsk;
    FSearchView.OnEdited := @SearchEdited;
    FSearchView.OnOpen := @SearchOpen;
    FSearchView.OnLeave := @SearchLeave;
    FSearchView.OnAsk := @SearchAskAgent;
    FSearchView.Font.Assign(Edit.Font);
    FSearchView.Font.Size := EditorFontSize(Edit);
    FChecksView := TGittanChecksView.Create(Self);
    FChecksView.Visible := False;
    FChecksView.Parent := FBottomPanel;
    FChecksView.Align := alClient;
    FChecksView.OnRerun := @ChecksRerun;
    FChecksView.OnOpenUrl := @ChecksOpenUrl;
    FChecksView.OnLeave := @SearchLeave;
    FChecksView.OnLink := @CheckLinkClick;
    FChecksView.OnLinkCheck := @CheckLinkCheck;
    FChecksView.Font.Assign(Edit.Font);
    FChecksView.Font.Size := EditorFontSize(Edit);
    FTermSplitter := TSplitter.Create(Self);
    FTermSplitter.Visible := False;
    FTermSplitter.Parent := EditorPanel;
    FTermSplitter.Align := alBottom;
    FTermSplitter.ResizeStyle := rsUpdate;
    FTermSplitter.MinSize := Px(60);
    ApplyTermTheme;
    UpdateFindAction;
  end;
  if ATab >= 0 then
    FBottomTab := ATab;
  FBottomTabs.Index := FBottomTab;
  BottomFollowRepo;
  FTermView.Visible := FBottomTab = BottomTerminal;
  FCmdLogView.Visible := FBottomTab = BottomCmdLog;
  FSearchView.Visible := FBottomTab = BottomSearch;
  FChecksView.Visible := FBottomTab = BottomChecks;
  if not FBottomPanel.Visible then
  begin
    { Under everything else at the bottom, the timelapse bar included:
      alBottom orders by the bottom edge. Not MaxInt div 2, as the Commit
      panel has: a control with a handle cannot be moved past 32767. }
    EditorPanel.DisableAlign;
    try
      FBottomPanel.Top := EditorPanel.ClientHeight + 2;
      FTermSplitter.Top := EditorPanel.ClientHeight;
      FTermSplitter.Visible := True;
      FBottomPanel.Visible := True;
    finally
      EditorPanel.EnableAlign;
    end;
  end;
  FStatus.SetPanel(True);
  if FBottomTab = BottomCmdLog then
  begin
    FCmdLogView.Refresh;
    if FCmdLogView.CanFocus then
      FCmdLogView.SetFocus;
    Exit;
  end;
  if FBottomTab = BottomSearch then
  begin
    FSearchView.Activate;
    Exit;
  end;
  if FBottomTab = BottomChecks then
  begin
    ReadChecks(True);
    FChecksView.Activate;
    Exit;
  end;
  if not FTermView.Running then
  begin
    Dir := FRepo.Root;
    if (Dir = '') or not DirectoryExists(Dir) then
      Dir := GetUserDir;
    FTermView.Start(Dir);
  end;
  if FTermView.CanFocus then
    FTermView.SetFocus;
end;

{ The shell ended: the panel goes, as in VS Code, unless it shows the
  Git Log; the terminal's tab then starts another. }
procedure TRepoFrame.TermExit(Sender: TObject);
begin
  if FBottomTab = BottomTerminal then
    ShowBottom(False);
end;

{ The agent still looking for the text before is given up as a search
  of it is: its answer would be listed over the hits of this text. }
procedure TRepoFrame.AbandonFindForText;
begin
  if FFindJob = nil then
    Exit;
  AbandonFindJob;
  UpdateFindAction;
end;

{ The Search view wants its text looked for (gittan.reposearch): on a
  thread, the search before given up, git ended with it. An empty text
  only ends one. }
procedure TRepoFrame.SearchAsk(Sender: TObject);
var
  Options: TGittanSearchOptions;
begin
  AbandonSearchJob;
  AbandonFindForText;
  Options := FSearchView.Options;
  if Options.Text = '' then
    Exit;
  if FRepo.Root = '' then
  begin
    FSearchView.SetResults(nil, False, False, '');
    Exit;
  end;
  FSearchRoot := FRepo.Root;
  FSearchJob := TGittanSearchJob.Create(FRepo.Root, Options, SearchLimit);
  FSearchJob.OnDone := @SearchJobDone;
  FSearchJob.Start;
end;

{ The field's text changed: the search that runs is for the one before. }
procedure TRepoFrame.SearchEdited(Sender: TObject);
begin
  AbandonSearchJob;
  AbandonFindForText;
end;

procedure TRepoFrame.SearchJobDone(Sender: TObject);
var
  Job: TGittanSearchJob;
begin
  Job := TGittanSearchJob(Sender);
  if Job <> FSearchJob then
    Exit;
  FSearchJob := nil;
  if FSearchView <> nil then
    FSearchView.SetResults(Job.Hits, Job.More, Job.Halted, Job.Error, Job.Warning);
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
end;

procedure TRepoFrame.AbandonSearchJob;
begin
  if FSearchJob = nil then
    Exit;
  FSearchJob.Stop(False);
  FBlameZombies.Add(FSearchJob);
  FSearchJob := nil;
  { Every change of the text gives one up: those that have ended since
    go now, so that typing leaves no more than the last behind. }
  FBlameZombies.FreeFinished(False);
end;

{ The work tree's APath shown for a line of it that git grep or the
  terminal named, unless what shows that path numbers its lines as the
  work tree does (the file, its changes against the work tree, the
  Merge Editor, which ShowFileLine sees to). With two commits compared,
  the file the tree shows is the right commit's, where the line may be
  another or not there at all; Code History and a file of a commit show
  the path with lines of their own, and the translation view its
  entries: the file is opened as text then, even with View >
  Translations on. Another path is ShowFileLine's to show. False when
  the file could not be opened (gone, or not readable), and the summary
  shows instead. The file shown already is read again when it changed
  on disk since it was (FFileStamp, ShownFileStamp: the change time and
  the inode too, as a tool may keep the modification time), as the line
  named is the disk's;
  not while it has edits not saved, which the header says changed
  behind them (RefreshRepository). Its changes are read again so too,
  before the watcher does: a line a tool just wrote has no row in them
  yet, or another line has its number. }
function TRepoFrame.ShowWorkFile(const APath: string): boolean;
var
  Shown: boolean;
  FullName: string;
begin
  Result := True;
  Shown := ShownRelPath = APath;
  FullName := IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(APath);
  if (FRepo.IsRange and not ((FView = gvFile) and Shown)) or
    (Shown and not (FView in [gvFile, gvChanges, gvMerge])) then
  begin
    FileTree.Selected := nil;
    OpenFile(FullName, True);
    Result := (FView <> gvSummary) and (ShownRelPath = APath);
  end
  else if Shown and (FView = gvFile) and not ((FEditPath <> '') and Edit.Modified) and
    (ShownFileStamp(FullName) <> FFileStamp) then
  begin
    OpenFile(FullName, True);
    Result := (FView <> gvSummary) and (ShownRelPath = APath);
  end
  else if Shown and (FView = gvChanges) and (ShownFileStamp(FullName) <> FFileStamp) then
  begin
    ShowChanges(APath);
    Result := (FView <> gvSummary) and (ShownRelPath = APath);
  end;
end;

{ A hit picked: its file at its row. A click keeps the focus in the
  list, so the arrows go on to the next hit; Return and a double click
  leave it in the editor. }
procedure TRepoFrame.SearchOpen(Sender: TObject; const APath: string; ARow, ACol: integer;
  AFocus: boolean);
var
  Y: integer;
  Row: string;
  Ansi: boolean;
begin
  { A file that cannot be opened (the summary instead, the banner says
    why) leaves the focus as a shown one would. }
  try
    { git grep looks in the work tree. }
    if not ShowWorkFile(APath) then
      Exit;
    { The search read the file as it is saved: with changes in the editor
      that are not, the row may be another by now, which is said. }
    if (FEditPath <> '') and Edit.Modified and (ShownRelPath = APath) then
      StatusNote(rsSearchUnsaved, True);
    ShowFileLine(APath, ARow);
    { An agent's answer without a line is the whole file, and one may
      name a line the file does not have: ShowFileLine leaves the focus
      where it was for those. }
    if AFocus and not Edit.Focused and Edit.Visible and (ShownRelPath = APath) and
      Edit.CanFocus then
      Edit.SetFocus;
    { The caret at the match: git counts bytes, the editor UTF-16 units. }
    if (ACol > 1) and Edit.Visible and (ShownRelPath = APath) and (Edit.Carets.Count > 0) then
    begin
      Y := Edit.Carets[0].PosY;
      if Edit.Strings.IsIndexValid(Y) and (FileLineOfRow(Y) = ARow) then
      begin
        Row := UTF8Encode(Edit.Strings.Lines[Y]);
        { git counts the bytes of the file as it is saved: a file the
          editor read in a code page (an XML file that declares
          windows-1252, say) has other bytes than the UTF-8 shown. }
        Ansi := (FView = gvFile) and (Edit.Strings.Encoding = TATFileEncoding.ANSI);
        if Ansi then
          Row := EncConvertFromUTF8(Row, Edit.Strings.EncodingCodepage);
        { git counts the UTF-8 BOM in the first line's bytes; the editor
          takes it off as it loads the file (and keeps it to save with).
          Only the file loaded (gvFile): the change view's text is set,
          which keeps a BOM in the line and leaves the flags as the file
          loaded before had them. }
        { A match that starts inside the BOM (a regular expression's
          "." takes its last byte) starts at the line's start. }
        if (ARow = 1) and (FView = gvFile) and
          (Edit.Strings.Encoding = TATFileEncoding.UTF8) and
          Edit.Strings.SaveSignUtf8 then
          ACol := Max(1, ACol - 3);
        { A match at the line's end ($) is past its CR for git, which the
          editor keeps out of the line. }
        if (ACol = Length(Row) + 2) and
          (Edit.Strings.LinesEnds[Y] = TATLineEnds.Windows) then
          ACol := Length(Row) + 1;
        if ACol <= Length(Row) + 1 then
        begin
          Row := Copy(Row, 1, ACol - 1);
          if Ansi then
            Row := EncConvertToUTF8(Row, Edit.Strings.EncodingCodepage);
          Edit.DoCaretSingle(Length(UTF8Decode(Row)), Y);
          Edit.Update;
          EditChangeCaretPos(Edit);
        end;
      end;
    end;
  finally
    if not AFocus and BottomShown(BottomSearch) and FSearchView.CanFocus then
      FSearchView.SetFocus;
  end;
end;

{ Escape in the search's field: back to the editor, the hits left. }
procedure TRepoFrame.SearchLeave(Sender: TObject);
begin
  if Edit.Visible and Edit.CanFocus then
    Edit.SetFocus;
end;

{ APath as the file system finds it, '' when a folder on the way is
  missing: on Unix the links resolved before a '..' is taken away, so
  link/../a.pp is the a.pp beside the link's target, the file the
  shell opens, not the one beside the link; Windows takes '..' away by
  the letters too. }
function TermPhysicalPath(const APath: string): string;
begin
  {$IFDEF WINDOWS}
  Result := ExpandFileName(APath);
  {$ELSE}
  Result := GetPhysicalFilename(APath, pfeEmpty);
  if Result <> '' then
    Result := ExpandFileName(Result);
  {$ENDIF}
end;

{ The file a name in the terminal stands for: an absolute path, one
  under the home folder (~/), or one in the folder the shell is in (what
  it last said with OSC 7, else where it was started), then in the
  repository's root, there also without the a/ or b/ a diff writes
  before it. None while the shell is on another host (WorkRemote). }
function TRepoFrame.TermLinkFile(const AName: string; out AFull: string): boolean;

  function IsFile(const APath: string): boolean;
  var
    Physical: string;
  begin
    Physical := TermPhysicalPath(APath);
    Result := (Physical <> '') and FileExists(Physical) and not DirectoryExists(Physical);
    if Result then
      AFull := Physical;
  end;

var
  Path, Dir: string;
begin
  Result := False;
  AFull := '';
  Path := SetDirSeparators(AName);
  if (Path = '') or (FTermView = nil) then
    Exit;
  { The shell is on another host (OSC 7 named one, ssh): the names it
    prints are that machine's, absolute ones and ~/ too, so none is
    looked for here, where one of the same name would be another file. }
  if FTermView.Screen.WorkRemote then
    Exit;
  if Copy(Path, 1, 2) = '~' + PathDelim then
    Exit(IsFile(IncludeTrailingPathDelimiter(GetUserDir) + Copy(Path, 3, MaxInt)));
  if Path[1] = PathDelim then
    Exit(IsFile(Path));
  {$IFDEF WINDOWS}
  if (Length(Path) > 2) and (Path[2] = ':') then
    Exit(IsFile(Path));
  {$ENDIF}
  { The folder the shell is in, where it started while OSC 7 has named
    none. Not when OSC 7 named one too long to keep, nor one that is
    gone (removed or renamed since): the shell has left the one named
    before, or is in one no longer under that name, and where it
    started is not where it is. }
  Dir := FTermView.Screen.WorkDir;
  if Dir = '' then
    Dir := FTermView.Dir
  else if not DirectoryExists(Dir) then
    Dir := '';
  if not FTermView.Screen.WorkUnknown and (Dir <> '') and
    IsFile(IncludeTrailingPathDelimiter(Dir) + Path) then
    Exit(True);
  if FRepo.Root = '' then
    Exit;
  Dir := IncludeTrailingPathDelimiter(FRepo.Root);
  Result := IsFile(Dir + Path) or
    ((Length(Path) > 2) and (Path[1] in ['a', 'b']) and (Path[2] = PathDelim) and
    IsFile(Dir + Copy(Path, 3, MaxInt)));
end;

{ The commit an id in the terminal names, '' when the repository has
  none; the answers are kept (FTermLinks), since the mouse asks at every
  cell. }
function TRepoFrame.TermLinkCommit(const AId: string): string;
const
  { How long an id that named no commit is taken to name none. }
  MissMs = 5000;
var
  i, At: integer;
begin
  { None without a repository: what was kept is of the one closed for
    another that then did not open. }
  if FRepo.Root = '' then
    Exit('');
  At := -1;
  for i := 0 to High(FTermLinks) do
    if FTermLinks[i].Id = AId then
    begin
      if (FTermLinks[i].Commit <> '') or (GetTickCount64 - FTermLinks[i].Asked < MissMs) then
        Exit(FTermLinks[i].Commit);
      { The id of "git ls-remote", fetched since: asked for again, in
        the place it has. }
      At := i;
      Break;
    end;
  Result := FRepo.CommitId(AId);
  if At < 0 then
  begin
    At := FTermLinkNext;
    FTermLinkNext := (FTermLinkNext + 1) mod Length(FTermLinks);
  end;
  FTermLinks[At].Id := AId;
  FTermLinks[At].Commit := Result;
  FTermLinks[At].Asked := GetTickCount64;
end;

function TRepoFrame.TermLinkCheck(Sender: TObject; const ALink: TGittanTermLink): boolean;
var
  Full: string;
begin
  case ALink.Kind of
    tlFile: Result := TermLinkFile(ALink.Target, Full);
    tlCommit: Result := TermLinkCommit(ALink.Target) <> '';
    else
      Result := IsWebUrl(ALink.Target) or (DecodeFileUrl(ALink.Target) <> '');
  end;
end;

{ A click with Cmd (Ctrl elsewhere) on a link in the terminal: a file
  of the repository is shown at its line, another file goes to the
  editor of the settings or the desktop's application, a commit is
  shown against its parent, and an address is opened as a comment's
  link is (a forge's address of a file of the repository shows the
  file). }
procedure TRepoFrame.TermLinkClick(Sender: TObject; const ALink: TGittanTermLink);
var
  Full, Root, Id, Rel: string;
begin
  case ALink.Kind of
    tlCommit:
      begin
        Id := TermLinkCommit(ALink.Target);
        if Id <> '' then
          ShowBlameCommit(Id);
      end;
    tlFile, tlUrl:
      begin
        if ALink.Kind = tlFile then
        begin
          if not TermLinkFile(ALink.Target, Full) then
            Exit;
        end
        else
        begin
          Full := DecodeFileUrl(ALink.Target);
          if Full = '' then
          begin
            OpenCommentLink(ALink.Target);
            Exit;
          end;
          { Looked for and opened as the same file: the one the links
            on the way lead to. }
          Full := TermPhysicalPath(Full);
          if (Full = '') or (not FileExists(Full) and not DirectoryExists(Full)) then
            Exit;
        end;
        { Resolved as the file was, so a root reached through a link
          still starts it. }
        Root := '';
        if FRepo.Root <> '' then
          Root := TermPhysicalPath(FRepo.Root);
        if Root <> '' then
          Root := IncludeTrailingPathDelimiter(Root);
        { The case of the root's letters may differ where file names
          ignore it (Windows): the root's own spelling is kept, which
          ShownRelPath compares with. }
        if (Root <> '') and SameFileName(Copy(Full, 1, Length(Root)), Root) and
          not DirectoryExists(Full) then
        begin
          Full := Root + Copy(Full, Length(Root) + 1, MaxInt);
          Rel := StringReplace(Copy(Full, Length(Root) + 1, MaxInt), PathDelim, '/',
            [rfReplaceAll]);
          { The terminal names the work tree's file, a compiler's line in
            it, as the search does (SearchOpen). }
          if ShowWorkFile(Rel) then
            ShowFileLine(Rel, ALink.Line);
        end
        else if (Trim(App.Settings.EditorCommand) = '') or DirectoryExists(Full) then
          OpenDocument(Full)
        else
          RunCommandWith(App.Settings.EditorCommand, [Full]);
      end;
  end;
end;

procedure TRepoFrame.ApplyTermTheme;
var
  P: TGittanPalette;
begin
  if FBottomPanel = nil then
    Exit;
  P := Palette;
  FBottomPanel.Color := Edit.Colors.TextBG;
  FTermView.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont, P.Line, Edit.Colors.TextSelBG);
  FCmdLogView.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont, P.Dim, P.Hover, P.Deleted,
    P.Line);
  FChecksView.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont, P.Dim, P.Hover, P.Deleted,
    P.Line, Edit.Colors.TextSelBG, P.Accent);
  FSearchView.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont, P.Dim, P.Hover,
    MixColor(Edit.Colors.TextBG, P.Warning, 0.45), P.Deleted, P.Line, P.Line, P.Accent);
  if FDark then
    FSearchView.Box.SetColors(RGBToColor(48, 48, 49), RGBToColor(66, 66, 67),
      Edit.Colors.TextFont, RGBToColor(140, 140, 140), RGBToColor(220, 220, 220))
  else
    FSearchView.Box.SetColors(clWhite, RGBToColor(212, 212, 212), RGBToColor(30, 30, 30),
      RGBToColor(130, 130, 130), RGBToColor(40, 40, 40));
  FBottomTabs.SetColors(Edit.Colors.TextBG, P.Text, P.Dim, P.Accent, P.Line);
  FTermSplitter.Color := P.Line;
end;
