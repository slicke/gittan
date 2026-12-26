{ ---------------------------------------------------------------------------
  Settings
  ---------------------------------------------------------------------------
  Included by umain.pp. The settings are read as App is made (gittan.app)
  and applied here before the menu is built, so its check marks match;
  they are written when the window closes. The window's place and size
  are the window's (uwindow). }

{ Starts AExe with AArgs, in ADir when given, and does not wait for it. }
procedure RunDetached(const AExe: string; const AArgs: array of string;
  const ADir: string = '');
var
  P: TProcess;
  S: string;
begin
  P := TProcess.Create(nil);
  try
    P.Executable := AExe;
    P.CurrentDirectory := ADir;
    for S in AArgs do
      P.Parameters.Add(S);
    P.Options := [poNoConsole];
    try
      SpawnProcess(P);
    except
      { The command is missing; nothing else to do. }
    end;
  finally
    P.Free;
  end;
end;

procedure TRepoFrame.ApplySettings;
var
  i: integer;
begin
  FOnlyChanges := App.Settings.OnlyChanges;
  FSideBySide := App.Settings.SideBySide;
  FMdPreviewOn := App.Settings.MarkdownPreview;
  FWordWrap := App.Settings.WordWrap;
  FIgnoreWhitespace := App.Settings.IgnoreWhitespace;
  FBlameOn := App.Settings.Blame;
  FShowComments := App.Settings.ReviewComments;
  FTranslations := App.Settings.Translations;
  FImageDiff.Mode := ImageModeOf(App.Settings.ImageMode);
  FMergeView.ShowBase := App.Settings.MergeBase;
  FSyntaxTheme := FindSyntaxTheme(App.Settings.SyntaxTheme);
  if FSyntaxTheme < 0 then
    FSyntaxTheme := DefaultSyntaxTheme;
  if FSyntaxTheme <> DefaultSyntaxTheme then
    App.Lexers.ApplyTheme(FDark, FSyntaxTheme);
  FRepo.IgnoreWhitespace := FIgnoreWhitespace;
  FContextLines := ContextChoices[1];
  for i := 0 to High(ContextChoices) do
    if ContextChoices[i] = App.Settings.ContextLines then
      FContextLines := ContextChoices[i];
  { The editor font as picked, else the platform's, its size from the
    height of the screen the window is on. }
  FDefaultFontSize := DefaultFontSize(MulDiv(Screen.MonitorFromRect(FWindow.BoundsRect)
    .BoundsRect.Height, 96, Screen.PixelsPerInch));
  if App.Settings.FontName <> '' then
    Edit.Font.Name := App.Settings.FontName
  else
    Edit.Font.Name := DefaultFontName;
  if App.Settings.FontSize > 0 then
    Edit.Font.Size := App.Settings.FontSize
  else
    Edit.Font.Size := FDefaultFontSize;
  FEditOld.Font.Assign(Edit.Font);
  if App.Settings.Zoom > 0 then
  begin
    Edit.OptScaleFont := App.Settings.Zoom;
    FEditOld.OptScaleFont := App.Settings.Zoom;
  end;
  ShowZoomStatus;
  if App.Settings.TreeWidth > 80 then
    FTreePanel.Width := App.Settings.TreeWidth;
  FSideNav.Collapsed := not App.Settings.NavOpen;
  FRepoHeader.Expanded := App.Settings.RepoFilesOpen;
  FSubHeader.Expanded := App.Settings.SubmodulesOpen;
  FCommitHeader.Expanded := App.Settings.CommitOpen;
  FCommitBox.Visible := FCommitHeader.Expanded;
  LayoutRepoFiles;
end;

procedure TRepoFrame.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  App.Settings.TreeWidth := MulDiv(FTreePanel.Width, 96, Screen.PixelsPerInch);
  App.Settings.NavOpen := not FSideNav.Collapsed;
  App.Settings.RepoFilesOpen := FRepoHeader.Expanded;
  App.Settings.SubmodulesOpen := FSubHeader.Expanded;
  { As the user left it, not as the idle fold did. }
  App.Settings.CommitOpen := FCommitHeader.Expanded or FCommitAutoFolded;
  StopCommitJob(True);
  StopRemoteJob(True);
  AbandonCommandJob(True);
  SaveCommitDraft;
  { The defaults are not written, so they follow the screen and a later
    Gittan's choice. }
  App.Settings.FontName := Edit.Font.Name;
  if SameText(App.Settings.FontName, DefaultFontName) then
    App.Settings.FontName := '';
  App.Settings.FontSize := Edit.Font.Size;
  if App.Settings.FontSize = FDefaultFontSize then
    App.Settings.FontSize := 0;
  App.Settings.Zoom := Edit.OptScaleFont;
  App.Settings.TabSize := FTabSize;
  if FTabSize = DefaultTabSize then
    App.Settings.TabSize := 0;
  App.Settings.WordWrap := FWordWrap;
  App.Settings.OnlyChanges := FOnlyChanges;
  App.Settings.ContextLines := FContextLines;
  App.Settings.SideBySide := FSideBySide;
  App.Settings.MarkdownPreview := FMdPreviewOn;
  App.Settings.IgnoreWhitespace := FIgnoreWhitespace;
  App.Settings.Blame := FBlameOn;
  App.Settings.ReviewComments := FShowComments;
  App.Settings.Translations := FTranslations;
  App.Settings.ImageMode := ImageModeName(FImageDiff.Mode);
  App.Settings.MergeBase := FMergeView.ShowBase;
  App.Settings.SyntaxTheme := SyntaxThemes[FSyntaxTheme].Name;
  App.Settings.Save;
  SaveIndex;
end;

{ ---------------------------------------------------------------------------
  Recent repositories
  --------------------------------------------------------------------------- }
procedure TRepoFrame.RebuildRecentMenu;
var
  Item: TMenuItem;
  i: integer;
begin
  FRecentMenu.Clear;
  for i := 0 to App.Settings.Recent.Count - 1 do
  begin
    Item := TMenuItem.Create(FRecentMenu);
    Item.Caption := ShortPath(App.Settings.Recent[i]);
    Item.Hint := App.Settings.Recent[i];
    Item.OnClick := @MenuRecentClick;
    FRecentMenu.Add(Item);
  end;
  if App.Settings.Recent.Count > 0 then
    FRecentMenu.Add(NewLine);
  Item := TMenuItem.Create(FRecentMenu);
  Item.Caption := rsClearMenu;
  Item.Enabled := App.Settings.Recent.Count > 0;
  Item.OnClick := @MenuClearRecentClick;
  FRecentMenu.Add(Item);
  FWelcome.SetRecent(App.Settings.Recent);
end;

procedure TRepoFrame.MenuRecentClick(Sender: TObject);
begin
  FWindow.OpenRepository(TMenuItem(Sender).Hint);
end;

procedure TRepoFrame.MenuClearRecentClick(Sender: TObject);
begin
  App.Settings.Recent.Clear;
  RecentChanged;
end;

{ The recent list lost a repository or all: written at once, so they
  stay gone after a run that does not close normally, and every frame's
  Open Recent and welcome view follow. }
procedure TRepoFrame.RecentChanged;
var
  i: integer;
begin
  App.Settings.SaveRecent;
  for i := 0 to FWindow.FrameCount - 1 do
    FWindow.FrameAt(i).RebuildRecentMenu;
end;

{ ---------------------------------------------------------------------------
  Find
  ---------------------------------------------------------------------------
  The bar searches the editor's text, case-insensitively, by plain
  substring. The matches are listed afresh on every search, which is
  quick enough for the files a diff shows; the one to show is the first
  after (or before) the caret, or the selection start while a match is
  selected, so retyping extends the current match in place. }
procedure TRepoFrame.MenuFindClick(Sender: TObject);
begin
  if not Edit.Visible then
    Exit;
  FFindBar.Activate;
end;

procedure TRepoFrame.MenuFindNextClick(Sender: TObject);
begin
  if FFindBar.SearchText = '' then
    MenuFindClick(Sender)
  else
    FindText(FFindBar.SearchText, True, False);
end;

procedure TRepoFrame.MenuFindPrevClick(Sender: TObject);
begin
  if FFindBar.SearchText = '' then
    MenuFindClick(Sender)
  else
    FindText(FFindBar.SearchText, False, False);
end;

procedure TRepoFrame.FindBarSearch(Sender: TObject; const AText: string;
  ANext, AFromStart: boolean);
begin
  FindText(AText, ANext, AFromStart);
end;

procedure TRepoFrame.FindBarClose(Sender: TObject);
begin
  FFindBar.Visible := False;
  if Edit.Visible and Edit.CanFocus then
    Edit.SetFocus;
end;

procedure TRepoFrame.FindText(const AText: string; ANext, AFromStart: boolean);
type
  { A match: X and Y in the editor, Old when it is in the old side's
    text. The two sides of Side by Side have the same rows, so the
    matches are ordered by row, the old side first, then by column. }
  TMatch = record
    X, Y: integer;
    Old: boolean;
  end;
var
  Needle: UnicodeString;
  Matches: array of TMatch;
  Count, i, Idx: integer;
  Start: TMatch;
  Ed: TATSynEdit;
  Caret: TATCaretItem;

  function Compare(const A, B: TMatch): integer;
  begin
    Result := A.Y - B.Y;
    if Result = 0 then
      Result := Ord(B.Old) - Ord(A.Old);
    if Result = 0 then
      Result := A.X - B.X;
  end;

  procedure Search(AEd: TATSynEdit; ARow: integer; AOld: boolean);
  var
    S: UnicodeString;
    p: integer;
  begin
    S := UnicodeLowerCase(AEd.Strings.Lines[ARow]);
    p := Pos(Needle, S);
    while (p > 0) and (Count < MaxMatches) do
    begin
      if Count = Length(Matches) then
        SetLength(Matches, Count * 2);
      Matches[Count].X := p - 1;
      Matches[Count].Y := ARow;
      Matches[Count].Old := AOld;
      Inc(Count);
      p := Pos(Needle, S, p + 1);
    end;
  end;

  { The deleted lines of Side by Side are only in the old side's text;
    its other lines are the new side's too and are found there. }
  function DeletedRow(ARow: integer): boolean;
  begin
    Result := FEditOld.Visible and (ARow <= High(FRowsOld)) and
      (ARow < FEditOld.Strings.Count) and (FRowsOld[ARow].Line >= 0) and
      (FChangeLines[FRowsOld[ARow].Line][1] = '-');
  end;

begin
  if not Edit.Visible then
    Exit;
  Needle := UnicodeLowerCase(UTF8Decode(AText));
  if Needle = '' then
  begin
    FFindBar.SetMatches(0, 0);
    Exit;
  end;
  Count := 0;
  SetLength(Matches, 64);
  for i := 0 to Edit.Strings.Count - 1 do
  begin
    if DeletedRow(i) then
      Search(FEditOld, i, True);
    { A hidden line of the change view cannot be shown; a folded one is
      unfolded when the match is in it. }
    if FoldingShown or not Edit.IsLineFolded(i) then
      Search(Edit, i, False);
    if Count >= MaxMatches then
      Break;
  end;
  if Count = 0 then
  begin
    FFindBar.SetMatches(0, 0);
    Exit;
  end;
  { The search goes on from the side the user is in, or else the side of
    the last match. }
  if FEditOld.Visible and (FEditOld.Focused or (FFindInOld and not Edit.Focused)) then
    Ed := FEditOld
  else
    Ed := Edit;
  Caret := Ed.Carets[0];
  Start.X := Caret.PosX;
  Start.Y := Caret.PosY;
  Start.Old := Ed = FEditOld;
  if (Caret.EndY >= 0) and ((Caret.EndY < Start.Y) or
    ((Caret.EndY = Start.Y) and (Caret.EndX < Start.X))) then
  begin
    Start.X := Caret.EndX;
    Start.Y := Caret.EndY;
  end;
  { A caret, not a selection, at the start of a new side's row has not
    passed the old side's line beside it, where the view puts it on a
    new file. }
  if FEditOld.Visible and not Start.Old and (Start.X = 0) and (Caret.EndY < 0) then
  begin
    Start.Old := True;
    Start.X := -1;
  end;
  Idx := -1;
  if ANext then
  begin
    for i := 0 to Count - 1 do
      if (Compare(Matches[i], Start) > 0) or
        (AFromStart and (Compare(Matches[i], Start) = 0)) then
      begin
        Idx := i;
        Break;
      end;
    if Idx < 0 then
      Idx := 0;
  end
  else
  begin
    for i := Count - 1 downto 0 do
      if Compare(Matches[i], Start) < 0 then
      begin
        Idx := i;
        Break;
      end;
    if Idx < 0 then
      Idx := Count - 1;
  end;
  FFindInOld := Matches[Idx].Old;
  if FFindInOld then
    Ed := FEditOld
  else
    Ed := Edit;
  { The caret lands after the match, the selection covers it. }
  Ed.DoGotoPos(Point(Matches[Idx].X + Length(Needle), Matches[Idx].Y),
    Point(Matches[Idx].X, Matches[Idx].Y), 10, 5, True, FoldAction);
  { The old side follows the new one (SyncOldSide), so a match in the
    old side scrolls the new side there first. }
  if FFindInOld then
  begin
    Edit.LineTop := FEditOld.LineTop;
    Edit.ColumnLeft := FEditOld.ColumnLeft;
    Edit.Update;
  end;
  SyncOldSide;
  FFindBar.SetMatches(Idx + 1, Count);
end;

{ ---------------------------------------------------------------------------
  View options
  --------------------------------------------------------------------------- }
{ DoScaleFontDelta fires no OnChangeZoom (only the wheel and the
  editor's own keys do), so the menu's zoom calls the handler itself. }
procedure TRepoFrame.MenuZoomInClick(Sender: TObject);
begin
  if ListZooms then
  begin
    SetListZoom(ListZoom + 10);
    Exit;
  end;
  Edit.DoScaleFontDelta(True, True);
  EditChangeZoom(Edit);
end;

procedure TRepoFrame.MenuZoomOutClick(Sender: TObject);
begin
  if ListZooms then
  begin
    SetListZoom(ListZoom - 10);
    Exit;
  end;
  Edit.DoScaleFontDelta(False, True);
  EditChangeZoom(Edit);
end;

{ The zoom follows the pinch from where it began, in the steps of
  Zoom In and Out (a tenth), no smaller than DoScaleFontDelta goes.
  Over the Files page it sizes the lists in the same way. False when
  the pinch is over neither; the window then passes ABegan
  on to the next call, so a pinch begun elsewhere starts afresh in the
  editor it reaches. One that moves to the other editor starts afresh
  there too. }
function TRepoFrame.PinchZoom(AOver: TControl; AMagnification: double; ABegan: boolean): boolean;
var
  Ed: TATSynEdit;
  Scale: integer;
begin
  if ListZooms and (AOver = FFilesPage) then
  begin
    if ABegan or (FPinchBase = 0) or (FPinchEdit <> nil) then
    begin
      FPinchEdit := nil;
      FPinchBase := ListZoom;
      FPinchScale := 1;
    end;
    FPinchScale := EnsureRange(FPinchScale * (1 + AMagnification),
      MinListZoom / FPinchBase, MaxListZoom / FPinchBase);
    Scale := Round(FPinchBase * FPinchScale / 10) * 10;
    if Scale <> ListZoom then
      SetListZoom(Scale);
    Exit(True);
  end;
  while (AOver <> nil) and not (AOver is TATSynEdit) do
    AOver := AOver.Parent;
  if (AOver = nil) or ((AOver <> Edit) and (AOver <> FEditOld)) then
    Exit(False);
  Result := True;
  Ed := TATSynEdit(AOver);
  if ABegan or (FPinchBase = 0) or (Ed <> FPinchEdit) then
  begin
    FPinchEdit := Ed;
    FPinchBase := Ed.OptScaleFont;
    if FPinchBase = 0 then
      FPinchBase := ATEditorScaleFontPercents;
    if FPinchBase = 0 then
      FPinchBase := ATEditorScalePercents;
    FPinchScale := 1;
  end;
  { Held within the limits, so a pinch back from beyond one turns at
    once. }
  FPinchScale := EnsureRange(FPinchScale * (1 + AMagnification),
    MinEditZoom / FPinchBase, MaxEditZoom / FPinchBase);
  Scale := EnsureRange(Round(FPinchBase * FPinchScale / 10) * 10, MinEditZoom, MaxEditZoom);
  if Scale = Ed.OptScaleFont then
    Exit;
  Ed.OptScaleFont := Scale;
  Ed.Update;
  EditChangeZoom(Ed);
end;

procedure TRepoFrame.MenuZoomResetClick(Sender: TObject);
begin
  if ListZooms then
  begin
    SetListZoom(100);
    Exit;
  end;
  Edit.OptScaleFont := 0;
  EditChangeZoom(Edit);
end;

{ Whether the zoom is the lists' and not the editors': on the Files
  page. }
function TRepoFrame.ListZooms: boolean;
begin
  Result := FView = gvFiles;
end;

{ The lists' size in percent, one for every tab and apart from the
  editors' zoom. }
function TRepoFrame.ListZoom: integer;
begin
  Result := App.Settings.ListZoom;
  if Result = 0 then
    Result := 100;
  Result := EnsureRange(Result, MinListZoom, MaxListZoom);
end;

procedure TRepoFrame.SetListZoom(APercent: integer);
var
  i: integer;
begin
  APercent := EnsureRange(APercent, MinListZoom, MaxListZoom);
  if APercent = 100 then
    App.Settings.ListZoom := 0
  else
    App.Settings.ListZoom := APercent;
  for i := 0 to FWindow.FrameCount - 1 do
    FWindow.FrameAt(i).TakeListZoom;
end;

procedure TRepoFrame.TakeListZoom;
begin
  FFilesPage.Zoom := ListZoom;
  ShowZoomStatus;
end;

{ The slider over the status bar's percentage, for what is shown. }
procedure TRepoFrame.ShowZoomBox(const AAnchor: TRect);
begin
  if ListZooms then
    FZoomBox.Popup(AAnchor, MinListZoom, MaxListZoom, ListZoom)
  else
    FZoomBox.Popup(AAnchor, MinEditZoom, MaxEditZoom, EditZoom);
end;

procedure TRepoFrame.ZoomBoxChange(Sender: TObject; APercent: integer);
begin
  if ListZooms then
  begin
    SetListZoom(APercent);
    Exit;
  end;
  { 0 is the editor's own scale, as Actual Size sets it. }
  if APercent = 100 then
    APercent := 0;
  Edit.OptScaleFont := APercent;
  Edit.Update;
  EditChangeZoom(Edit);
end;

procedure TRepoFrame.MenuFontClick(Sender: TObject);
var
  Dlg: TFontDialog;
begin
  Dlg := TFontDialog.Create(nil);
  try
    Dlg.Font.Assign(Edit.Font);
    if Dlg.Execute then
      ApplyEditorFont(Dlg.Font);
  finally
    Dlg.Free;
  end;
end;

procedure TRepoFrame.ApplyEditorFont(AFont: TFont);
var
  Zoomed: TFont;
begin
  Edit.Font.Assign(AFont);
  FEditOld.Font.Assign(AFont);
  if FCommandPage <> nil then
    FCommandPage.Console.Font.Assign(AFont);
  if FTermView <> nil then
  begin
    { At the editor's zoom at once, so EditorMetricsChanged changes
      nothing: the font at 100% first would fit the terminal to it, and
      a zoom under 100% would lose the rows that do not fit. }
    Zoomed := TFont.Create;
    try
      Zoomed.Assign(AFont);
      Zoomed.Size := EditorFontSize(Edit);
      FTermView.Font.Assign(Zoomed);
      FCmdLogView.Font.Assign(Zoomed);
      FSearchView.Font.Assign(Zoomed);
      FChecksView.Font.Assign(Zoomed);
    finally
      Zoomed.Free;
    end;
  end;
  Edit.Update(True);
  FEditOld.Update(True);
  EditorMetricsChanged;
end;

{ A git older than MinGitMajor.MinGitMinor is said in the banner, at
  start and when the settings name another git. One that cannot be run,
  or names no version, is left to the errors of the git calls. }
procedure TRepoFrame.CheckSettingsReset;
begin
  { A file that did not parse: its text is kept, and said where. }
  if App.Settings.DamagedFiles <> '' then
  begin
    MarkNews;
    FBanner.DetailFont.Assign(Edit.Font);
    FBanner.Add(rsSettingsDamaged, Format(rsSettingsDamagedDetail,
      [App.Settings.DamagedFiles, DamagedSuffix, App.Settings.Dir]), bkInfo);
  end;
  if not App.Settings.OldIniFound then
    Exit;
  MarkNews;
  FBanner.DetailFont.Assign(Edit.Font);
  FBanner.Add(rsSettingsReset, Format(rsSettingsResetDetail, [App.Settings.Dir]), bkInfo);
end;

procedure TRepoFrame.CheckGitVersion;
var
  Version: string;
  Major, Minor: integer;
begin
  if GitVersion(Version, Major, Minor) and not GitVersionSupported(Major, Minor) then
    BannerError(Format(rsGitTooOld, [Version, MinGitMajor, MinGitMinor]),
      Format(rsGitTooOldDetail, [MinGitMajor, MinGitMinor, GitExe]));
end;

{ Makes the accounts marked active in APicked the active ones of
  AForge's tool, where they are not already; a switch that fails says
  why. }
procedure SwitchForgeAccounts(AForge: TGittanForgeClass; const APicked: TGittanForgeAccounts);
var
  Current: TGittanForgeAccounts;
  Forge: TGittanForge;
  Cli, Err: string;
  i, j: integer;
  Already: boolean;
begin
  Current := AForge.Accounts;
  for i := 0 to High(APicked) do
  begin
    if not APicked[i].Active then
      Continue;
    Already := False;
    for j := 0 to High(Current) do
      Already := Already or (Current[j].Active and (Current[j].Host = APicked[i].Host) and
        (Current[j].Login = APicked[i].Login));
    if Already then
      Continue;
    { The tool as the settings name it, whether the hosting features
      are on or not. }
    Cli := App.Settings.ForgeCliPath(AForge.Name);
    if Cli = '' then
      Cli := FindTool(AForge.CliName);
    Forge := AForge.Create(Cli);
    try
      if not Forge.SwitchAccount(APicked[i].Host, APicked[i].Login, Err) then
        TellDlg('', Err, mtError);
    finally
      Forge.Free;
    end;
  end;
end;

{ The settings dialog previews the font, the theme and the tab width in
  the editor and puts back the old ones when it is cancelled; the commands
  are saved with the rest when the window closes. A new git or gh runs
  from here on: the repository is read again with it, and the GitHub
  features follow whether gh is there now. APage is the page it opens
  on. }
procedure TRepoFrame.OpenSettings(APage: TSettingsPage);
const
  Margin = 24;
var
  OldFont, F: TFont;
  OldTheme, OldTabSize: integer;
  V: TSettingsValues;
  Corner: TPoint;
  Tools, ExtChanged, Readme: boolean;
  Forges: TGittanForgeClasses;
  i, j: integer;
  Info: TGittanExtInfo;
  Keys: TStringList;
  Eng: TGittanExtEngine;
  Id, Key: string;
begin
  OldFont := TFont.Create;
  F := TFont.Create;
  try
    OldFont.Assign(Edit.Font);
    F.Assign(Edit.Font);
    OldTheme := FSyntaxTheme;
    OldTabSize := FTabSize;
    V.Theme := FSyntaxTheme;
    V.TabSize := FTabSize;
    V.EditorCommand := App.Settings.EditorCommand;
    V.TerminalCommand := App.Settings.TerminalCommand;
    V.GitPath := App.Settings.GitPath;
    V.AutoFetch := App.Settings.AutoFetch;
    V.AutoFetchMinutes := App.Settings.AutoFetchMinutes;
    V.AuthorPictures := App.Settings.AuthorPictures;
    V.HomeReadme := App.Settings.HomeReadme;
    V.ColorBlind := App.Settings.ColorBlind;
    Forges := RegisteredForges;
    SetLength(V.ForgePaths, Length(Forges));
    for i := 0 to High(Forges) do
      V.ForgePaths[i] := App.Settings.ForgeCliPath(Forges[i].Name);
    V.HostingEnabled := App.Settings.HostingEnabled;
    V.CloneSiblings := App.Settings.CloneSiblings;
    V.ChangesNeedAttention := App.Settings.ChangesNeedAttention;
    V.ChecksNeedAttention := App.Settings.ChecksNeedAttention;
    V.AIEnabled := App.Settings.AIEnabled;
    V.Agent := AgentOfKey(App.Settings.AIAgent);
    V.AgentPaths[gaClaude] := App.Settings.ClaudePath;
    V.AgentModels[gaClaude] := App.Settings.ClaudeModel;
    V.AgentPaths[gaCopilot] := App.Settings.CopilotPath;
    V.AgentModels[gaCopilot] := App.Settings.CopilotModel;
    V.AgentPaths[gaOpenAI] := App.Settings.OpenAIUrl;
    V.AgentModels[gaOpenAI] := App.Settings.OpenAIModel;
    V.ApiKey := App.Settings.OpenAIKey;
    { The extensions as found, their declared settings and values. }
    V.ExtDir := App.Extensions.Dir;
    SetLength(V.ExtInfos, App.Extensions.Count);
    V.ExtDefs := nil;
    V.ExtValues := NewExtValueList;
    V.ExtDisabled := TStringList.Create;
    V.ExtResetPerms := TStringList.Create;
    V.ExtReload := @ExtReloadForSettings;
    Eng := TGittanExtEngine.Existing;
    Keys := TStringList.Create;
    try
      for i := 0 to App.Extensions.Count - 1 do
      begin
        Info := App.Extensions.Info(i);
        V.ExtInfos[i] := Info;
        if Eng <> nil then
          V.ExtDefs := Concat(V.ExtDefs, Eng.Registry.SettingsOf(Info.Id));
        Keys.Clear;
        App.Settings.ExtValueKeys(Info.Id, Keys);
        for Key in Keys do
          V.ExtValues.Values[Info.Id + #9 + Key] := App.Settings.ExtValue(Info.Id, Key);
      end;
    finally
      Keys.Free;
    end;
    Corner := EditorPanel.ClientToScreen(Point(EditorPanel.ClientWidth -
      Scale96ToForm(Margin), EditorPanel.ClientHeight - Scale96ToForm(Margin)));
    if EditSettings(F, V, @PreviewSettings, App.Lexers, Edit, Corner, APage) then
    begin
      { Once for all: what the settings keep. }
      App.Settings.EditorCommand := V.EditorCommand;
      App.Settings.TerminalCommand := V.TerminalCommand;
      App.Settings.CloneSiblings := V.CloneSiblings;
      App.Settings.ChangesNeedAttention := V.ChangesNeedAttention;
      App.Settings.ChecksNeedAttention := V.ChecksNeedAttention;
      App.Settings.AutoFetch := V.AutoFetch;
      App.Settings.AutoFetchMinutes := V.AutoFetchMinutes;
      App.Settings.AuthorPictures := V.AuthorPictures;
      App.Settings.HomeReadme := V.HomeReadme;
      App.Settings.ColorBlind := V.ColorBlind;
      ColorBlindTones := V.ColorBlind;
      App.Settings.AIEnabled := V.AIEnabled;
      App.Settings.AIAgent := AgentCommands[V.Agent];
      App.Settings.ClaudePath := V.AgentPaths[gaClaude];
      App.Settings.ClaudeModel := V.AgentModels[gaClaude];
      App.Settings.CopilotPath := V.AgentPaths[gaCopilot];
      App.Settings.CopilotModel := V.AgentModels[gaCopilot];
      App.Settings.OpenAIUrl := V.AgentPaths[gaOpenAI];
      App.Settings.OpenAIModel := V.AgentModels[gaOpenAI];
      App.Settings.OpenAIKey := V.ApiKey;
      Tools := (V.GitPath <> App.Settings.GitPath) or
        (V.HostingEnabled <> App.Settings.HostingEnabled);
      for i := 0 to High(Forges) do
        Tools := Tools or (V.ForgePaths[i] <> App.Settings.ForgeCliPath(Forges[i].Name));
      if Tools then
      begin
        App.Settings.GitPath := V.GitPath;
        App.Settings.HostingEnabled := V.HostingEnabled;
        for i := 0 to High(Forges) do
          App.Settings.SetForgeCliPath(Forges[i].Name, V.ForgePaths[i]);
        SetGitExe(App.Settings.GitPath);
      end;
      { Then every tab, this one with them. }
      FWindow.SettingsChanged(F, V.Theme, V.TabSize, Tools);
      { The accounts picked, switched where they are not the tools'; the
        tabs follow through CheckAccounts. }
      for i := 0 to High(Forges) do
        if i <= High(V.Accounts) then
          SwitchForgeAccounts(Forges[i], V.Accounts[i]);
      FWindow.CheckAccounts;
      { The extensions: their values are kept as they are, an emptied one
        ("name=" in the list) dropped; one turned on or off, or one whose
        permissions were reset, needs a reload. }
      ExtChanged := False;
      for i := 0 to V.ExtValues.Count - 1 do
      begin
        Id := V.ExtValues.Names[i];
        Key := Copy(Id, Pos(#9, Id) + 1, MaxInt);
        Id := Copy(Id, 1, Pos(#9, Id) - 1);
        App.Settings.SetExtValue(Id, Key, V.ExtValues.ValueFromIndex[i]);
      end;
      for i := 0 to High(V.ExtInfos) do
      begin
        j := V.ExtDisabled.IndexOf(V.ExtInfos[i].Id);
        if (j >= 0) = V.ExtInfos[i].Enabled then
        begin
          App.Settings.SetExtEnabled(V.ExtInfos[i].Id, j < 0);
          ExtChanged := True;
        end;
      end;
      for i := 0 to V.ExtResetPerms.Count - 1 do
      begin
        App.Settings.ClearExtPerm(V.ExtResetPerms[i]);
        ExtChanged := True;
      end;
      { To disk at once, not at the window's close: an extension turned
        off or its permissions taken back holds for a Gittan started
        meanwhile, and Save merges with what another one wrote. }
      Readme := App.Settings.HomeReadme;
      App.Settings.Save;
      { The merge may have taken another Gittan's switch for color
        blindness, which the tabs and the forge view were not drawn with,
        or its README on Home. }
      if (ColorBlindTones <> App.Settings.ColorBlind) or
        (Readme <> App.Settings.HomeReadme) then
      begin
        ColorBlindTones := App.Settings.ColorBlind;
        FWindow.SettingsChanged(F, V.Theme, V.TabSize, False);
      end;
      if ExtChanged then
        App.Extensions.Reload;
    end
    else
      PreviewSettings(OldFont, OldTheme, OldTabSize);
  finally
    V.ExtValues.Free;
    V.ExtDisabled.Free;
    V.ExtResetPerms.Free;
    F.Free;
    OldFont.Free;
  end;
end;

{ A tab takes what the settings dialog changed, whichever tab opened it:
  the editors' font, theme and tab size, the agent, and when git, gh or
  the GitHub switch changed, the forge, with what a forge that is gone
  had found, and the repository read again. }
procedure TRepoFrame.SettingsChanged(AFont: TFont; ATheme, ATabSize: integer;
  ATools: boolean);
begin
  PreviewSettings(AFont, ATheme, ATabSize);
  { Blue and orange for the diff, or green and red again. }
  if FColorBlind <> ColorBlindTones then
    ApplyTheme;
  { In every tab, so none asks for a picture once that is turned off. }
  FGraph.AuthorPictures := App.Settings.AuthorPictures;
  UpdateHomeReadme;
  FindAI;
  if not AIAvailable then
  begin
    AbandonMessageJob;
    AbandonAIReview;
    AbandonFindJob;
    AbandonConflictJob;
    AbandonSplitJob;
    AbandonFixJob;
    AbandonWhyJob;
    AbandonSummaryJob;
    FAINotice.Close;
    { The plan stays: Compose Commits makes one by hand without an
      agent, and an agent's is as good with the agent gone. }
  end;
  UpdateFindAction;
  UpdateCommitState;
  if not ATools then
    Exit;
  ReFindForge;
  MenuRefreshClick(nil);
  CheckGitVersion;
end;

procedure TRepoFrame.MenuSettingsClick(Sender: TObject);
begin
  OpenSettings(pgEditor);
end;

procedure TRepoFrame.ShowHostingSettings;
begin
  OpenSettings(pgHosting);
end;

{ About Gittan is the settings' last page. }
procedure TRepoFrame.MenuAboutClick(Sender: TObject);
begin
  OpenSettings(pgAbout);
end;

procedure TRepoFrame.PreviewSettings(AFont: TFont; ATheme, ATabSize: integer);
begin
  if not Edit.Font.IsEqual(AFont) then
    ApplyEditorFont(AFont);
  if (ATheme >= 0) and (ATheme <> FSyntaxTheme) then
    SetSyntaxTheme(ATheme);
  ApplyTabSize(ATabSize);
end;

{ A tab ASize characters wide in both editors; the wrap follows, since
  the width of a line changes with it. }
procedure TRepoFrame.ApplyTabSize(ASize: integer);
begin
  if ASize = FTabSize then
    Exit;
  FTabSize := ASize;
  Edit.OptTabSize := ASize;
  FEditOld.OptTabSize := ASize;
  Edit.Update(True);
  FEditOld.Update(True);
end;

{ The forge of the repository's remotes (ForgeClassFor), its tool by
  the path the settings give, else as found on ToolSearchPath; none
  without a remote on a known forge or while its features are turned
  off, which hides them as a missing tool does. A forge already made of
  the same class with the same tool is kept; true when it is not. }
function TRepoFrame.FindForge: boolean;
var
  Forge: TGittanForgeClass;
  Cli: string;
begin
  Forge := nil;
  if (FRepo <> nil) and (FRepo.Root <> '') then
    Forge := ForgeClassFor(FRemoteUrls);
  Cli := '';
  if Forge <> nil then
    Cli := App.ForgeCli(Forge);
  Result := KeepForge(FForge, Forge, Cli);
end;

{ The forge found again, the remotes or the settings having changed:
  the items that need it follow, and what a forge that is gone or
  replaced had found goes with it. }
procedure TRepoFrame.ReFindForge;
begin
  if FindForge then
  begin
    { A push asked to go on to a pull request, on a forge that is no longer it. }
    FPullAfterPush := '';
    ForgetForgeAnswers;
  end;
  UpdateForgeItems;
end;

{ What the forge answered, for a forge or an account of before. }
procedure TRepoFrame.ForgetForgeAnswers;
begin
  AbandonPullJob;
  { Not a pull request being opened: the forge may still do it, and only
    its answer says so. }
  AbandonPullAction;
  ForgetChecks;
  AbandonReviewedJob;
  { A pull request's fetch goes on, or waits: no comparison is '', so its
    end compares with nothing. }
  FFetchCompare := '';
  FPendingCompare := '';
  FPullKey := '';
  FHasPull := False;
  FPulls := nil;
  UpdatePullCount;
  FPullError := '';
  FReviewPulls := nil;
  FSummary.SetReviewPulls(nil);
  FPullLogin := '';
  ClearReviews;
end;

procedure TRepoFrame.AccountChanged;
begin
  if not Assigned(FForge) then
    Exit;
  ForgetForgeAnswers;
  UpdateForgeItems;
  StartPullJob(True);
end;

{ The forge's name, empty without one (when what is named after it is
  hidden). }
function TRepoFrame.ForgeName: string;
begin
  if Assigned(FForge) then
    Result := FForge.Name
  else
    Result := '';
end;

{ Shows the menu items that need the forge when there is one, named
  after it, and hides them otherwise. The Compare With menu and a
  commit's menu are built when they open and look themselves. }
procedure TRepoFrame.UpdateForgeItems;
var
  i: integer;
begin
  for i := 0 to High(FForgeItems) do
  begin
    FForgeItems[i].Visible := Assigned(FForge);
    if FForgeCaptions[i] <> '' then
      FForgeItems[i].Caption := Format(FForgeCaptions[i], [ForgeName]);
  end;
  if FReviewItem <> nil then
    FReviewItem.Enabled := Assigned(FForge);
  { The Pull Requests page needs the forge too: its row, its menu item,
    the name it shows, and the page itself when the forge goes while it
    shows. }
  if FPullsItem <> nil then
    FPullsItem.Visible := Assigned(FForge);
  UpdateBottomTabs;
  if FNewPullItem <> nil then
    FNewPullItem.Visible := Assigned(FForge);
  if FSideNav <> nil then
    FSideNav.SetRowVisible(navPulls, Assigned(FForge));
  if FPullPage <> nil then
    FPullPage.SetForge(ForgeName);
  if FSummary <> nil then
    FSummary.ForgeName := ForgeName;
  if not Assigned(FForge) and (FView = gvPulls) then
    ShowSummary;
end;

procedure TRepoFrame.MenuWrapClick(Sender: TObject);
begin
  FWordWrap := not FWordWrap;
  FWrapItem.Checked := FWordWrap;
  ApplyWrap;
end;

{ View > Folding: the command in the item's Tag, on the ranges of the
  lexer where FoldingShown. The shortcuts reach here in the other views
  too. }
procedure TRepoFrame.MenuFoldClick(Sender: TObject);
begin
  if not FoldingShown or not Edit.Visible then
    Exit;
  Edit.DoCommand(TMenuItem(Sender).Tag, TATCommandInvoke.MenuMain);
  Edit.Update;
end;

{ AShortCut as the menus show it: the macOS symbols (⌃⌥⇧⌘ before the
  key) on macOS, ShortCutToText elsewhere; '' for none. }
function ShortcutLabel(AShortCut: TShortCut): string;
{$IFDEF DARWIN}
var
  Key: word;
  Shift: TShiftState;
{$ENDIF}
begin
  if AShortCut = 0 then
    Exit('');
  {$IFDEF DARWIN}
  ShortCutToKey(AShortCut, Key, Shift);
  Result := '';
  if ssCtrl in Shift then
    Result := Result + '⌃';
  if ssAlt in Shift then
    Result := Result + '⌥';
  if ssShift in Shift then
    Result := Result + '⇧';
  if ssMeta in Shift then
    Result := Result + '⌘';
  Result := Result + ShortCutToText(ShortCut(Key, []));
  {$ELSE}
  Result := ShortCutToText(AShortCut);
  {$ENDIF}
end;

{ The file header's View chip drops the view's modes, checked as in the
  View menu, and the file's histories from the Go menu, each with its
  shortcut, so the chip also teaches them; only the items the menus
  enable now. A pick clicks the menu item. }
procedure TRepoFrame.HeaderMenu(Sender: TObject; const AScreenRect: TRect);
var
  n: integer;
  m: TGittanImageMode;

  procedure AddRow(AItem: TMenuItem);
  begin
    if (AItem = nil) or not AItem.Enabled or not AItem.Visible then
      Exit;
    SetLength(FViewItems, n + 1);
    SetLength(FViewRows, n + 1);
    FViewItems[n] := AItem;
    FViewRows[n] := FViewPopup.Add(StringReplace(AItem.Caption, '&', '', [rfReplaceAll]),
      ShortcutLabel(AItem.ShortCut), AItem.Checked);
    Inc(n);
  end;

begin
  ViewMenuClick(nil);
  FViewPopup.Clear;
  FViewItems := nil;
  FViewRows := nil;
  n := 0;
  FViewPopup.AddHeader(rsViewHeader);
  AddRow(FOnlyChangesItem);
  AddRow(FSideItem);
  AddRow(FWrapItem);
  AddRow(FIgnoreSpaceItem);
  AddRow(FBlameItem);
  AddRow(FTranslationsItem);
  AddRow(FReviewItem);
  if FImageMenu.Enabled then
  begin
    FViewPopup.AddHeader(rsImageHeader);
    for m := Low(TGittanImageMode) to High(TGittanImageMode) do
      AddRow(FImageModeItems[m]);
  end;
  FViewPopup.AddHeader(rsHistoryHeader);
  AddRow(FCodeHistoryItem);
  AddRow(FTimelapseItem);
  AddRow(FGoFileHistoryItem);
  FViewPopup.Popup(AScreenRect);
end;

procedure TRepoFrame.ViewPopupPick(Sender: TObject; AIndex: integer);
var
  i: integer;
begin
  for i := 0 to High(FViewRows) do
    if FViewRows[i] = AIndex then
    begin
      FViewItems[i].Click;
      Exit;
    end;
end;

procedure TRepoFrame.ViewMenuClick(Sender: TObject);
begin
  FFoldMenu.Enabled := FoldingShown and Edit.Visible;
  FImageMenu.Enabled := FImageDiff.Visible and FImageDiff.Overlays;
  if FMenuBarItem <> nil then
    FMenuBarItem.Checked := App.Settings.MenuBar;
end;

{ The menu bar over the title bar kept, or back to coming with Alt; one
  setting for the window, kept at once. }
procedure TRepoFrame.MenuMenuBarClick(Sender: TObject);
begin
  App.Settings.MenuBar := not App.Settings.MenuBar;
  FMenuBarItem.Checked := App.Settings.MenuBar;
  App.Settings.Save;
  {$IFDEF OWNBAR}
  if OwnBar <> nil then
    OwnBar.PinnedMenu := App.Settings.MenuBar;
  {$ENDIF}
end;

procedure TRepoFrame.MenuOnlyChangesClick(Sender: TObject);
begin
  FOnlyChanges := not FOnlyChanges;
  FOnlyChangesItem.Checked := FOnlyChanges;
  FExpanded := nil;
  RebuildIfChanges;
end;

procedure TRepoFrame.MenuContextLinesClick(Sender: TObject);
var
  i: integer;
begin
  FContextLines := TMenuItem(Sender).Tag;
  for i := 0 to High(FContextItems) do
    FContextItems[i].Checked := FContextItems[i].Tag = FContextLines;
  if FOnlyChanges then
    RebuildIfChanges;
end;

{ The lexer formats carry the colors, so the editors only need a repaint,
  which ApplyTheme does with the rest of the palette. }
procedure TRepoFrame.MenuSyntaxThemeClick(Sender: TObject);
begin
  SetSyntaxTheme(TMenuItem(Sender).Tag);
end;

procedure TRepoFrame.SetSyntaxTheme(ATheme: integer);
var
  i: integer;
begin
  FSyntaxTheme := ATheme;
  for i := 0 to High(FThemeItems) do
    FThemeItems[i].Checked := i = FSyntaxTheme;
  ApplyTheme;
end;

{ View > Image: the mode of a changed image; the control's pills set it
  too, and ImageModeChange keeps the items in step. }
procedure TRepoFrame.MenuImageModeClick(Sender: TObject);
begin
  FImageDiff.Mode := TGittanImageMode((Sender as TMenuItem).Tag);
end;

procedure TRepoFrame.ImageModeChange(Sender: TObject);
var
  m: TGittanImageMode;
begin
  if FImageModeItems[imSideBySide] = nil then
    Exit;
  { The mode shown, as the pills: side by side where the one chosen
    does not apply to these two images. }
  for m := Low(TGittanImageMode) to High(TGittanImageMode) do
  begin
    FImageModeItems[m].Checked := m = FImageDiff.ShownMode;
    FImageModeItems[m].Enabled := FImageDiff.ModeEnabled(m);
  end;
end;

procedure TRepoFrame.MenuSideBySideClick(Sender: TObject);
begin
  FSideBySide := not FSideBySide;
  FSideItem.Checked := FSideBySide;
  RebuildIfChanges;
  ApplyLayout;
  NoteNewFile;
end;

{ Whitespace changes are left out by git itself (-w on every diff), so
  the counts, the tree and the views all follow: the repository is
  loaded again and the view restored, as on a refresh. }
procedure TRepoFrame.MenuIgnoreSpaceClick(Sender: TObject);
begin
  FIgnoreWhitespace := not FIgnoreWhitespace;
  FIgnoreSpaceItem.Checked := FIgnoreWhitespace;
  FRepo.IgnoreWhitespace := FIgnoreWhitespace;
  FExpanded := nil;
  RefreshRepository;
end;

{ ---------------------------------------------------------------------------
  Stepping through the files
  --------------------------------------------------------------------------- }
{ The caret goes to the file's first change, as selecting the file in
  the tree does, or going back, to its last; a file without any, such as
  an image or a binary file, is left as it is. }
procedure TRepoFrame.MenuNextFileClick(Sender: TObject);
begin
  StepFile(True);
end;

procedure TRepoFrame.MenuPrevFileClick(Sender: TObject);
var
  Blocks: TIntegerDynArray;
begin
  if not StepFile(False) then
    Exit;
  Blocks := ChangeBlocks;
  if Length(Blocks) > 0 then
    ShowChangeAt(Blocks[High(Blocks)]);
end;

{ Selects the next (or previous) file in the tree, wrapping around, which
  shows its changes. Returns false when there is no other file. }
function TRepoFrame.StepFile(ANext: boolean): boolean;
var
  Node: TTreeNode;
begin
  Node := NeighbourFile(ANext);
  Result := Node <> nil;
  if not Result then
    Exit;
  FileTree.Selected := Node;
  Node.MakeVisible;
end;

{ The file node after (or before) the selected one in the tree, wrapping
  around; nil when there is no other file. }
function TRepoFrame.NeighbourFile(ANext: boolean): TTreeNode;
var
  Files: TList;
  Node: TTreeNode;
  Idx: integer;
begin
  Result := nil;
  if FRepo.Root = '' then
    Exit;
  Files := TList.Create;
  try
    Node := FileTree.Items.GetFirstNode;
    while Node <> nil do
    begin
      if Node.Data <> nil then
        Files.Add(Node);
      Node := Node.GetNext;
    end;
    if Files.Count = 0 then
      Exit;
    Idx := Files.IndexOf(FileTree.Selected);
    if ANext then
    begin
      Inc(Idx);
      if Idx >= Files.Count then
        Idx := 0;
    end
    else
    begin
      Dec(Idx);
      if Idx < 0 then
        Idx := Files.Count - 1;
    end;
    Node := TTreeNode(Files[Idx]);
    if Node <> FileTree.Selected then
      Result := Node;
  finally
    Files.Free;
  end;
end;

{ Scrolling on past the bottom of a file pulls in the next one, and past
  the top the previous one. The event fires before the editor scrolls, so
  a wheel step that is already at the edge counts toward the pull; one
  that scrolls, or goes the other way, starts over. FOverscroll is the
  delta pulled so far, positive downwards. A pill at the edge of the text
  comes in with the pull (see EditDrawEditor), and when the pull is
  complete the next file is shown from its top, or the previous one from
  its bottom. The gesture's momentum runs on after the jump, so the pull
  is disarmed until the wheel has paused, and meanwhile the handler takes
  every plain wheel step (Handled), so the editor does not scroll the file just
  pulled in away from its edge; so does the step that completes a pull. }
procedure TRepoFrame.EditMouseWheel(Sender: TObject; Shift: TShiftState;
  WheelDelta: integer; MousePos: TPoint; var Handled: boolean);
var
  Now: QWord;
  Down, AtEdge: boolean;
begin
  Now := GetTickCount64;
  if not FOverscrollArmed then
    FOverscrollArmed := Now - FOverscrollTick >= OverscrollPause;
  FOverscrollTick := Now;
  if not FOverscrollArmed then
  begin
    { Only a plain step: Cmd (Ctrl) with the wheel zooms and Shift
      scrolls sideways. }
    if Shift - [ssLeft] = [] then
      Handled := True;
    Exit;
  end;
  if (FView <> gvChanges) or
    (Shift - [ssLeft] <> []) then
    Exit;
  Down := WheelDelta < 0;
  if Down then
    AtEdge := Edit.ScrollVert.SmoothPos >= Edit.ScrollVert.SmoothPosLast
  else
    AtEdge := Edit.ScrollVert.SmoothPos <= 0;
  if (WheelDelta = 0) or not AtEdge or (NeighbourFile(Down) = nil) then
  begin
    SetOverscroll(0);
    Exit;
  end;
  { A file that fits in the window is at both edges: a pull the other
    way starts over. }
  if (FOverscroll <> 0) and ((FOverscroll > 0) <> Down) then
    SetOverscroll(0);
  SetOverscroll(FOverscroll - WheelDelta);
  if Abs(FOverscroll) < OverscrollNeeded then
    Exit;
  FOverscrollArmed := False;
  Handled := True;
  SetOverscroll(0);
  if StepFile(Down) and not Down then
    ShowFileEnd;
end;

procedure TRepoFrame.SetOverscroll(AValue: integer);
begin
  if AValue = FOverscroll then
    Exit;
  FOverscroll := AValue;
  { Restarted on every change: the pull is forgotten after a quiet
    spell. }
  FOverscrollTimer.Enabled := False;
  FOverscrollTimer.Enabled := AValue <> 0;
  Edit.Invalidate;
end;

{ Shows the end of the file just pulled in: the caret on its last line
  and the last page in view, so scrolling on upwards reads the file
  backwards and Previous Change finds its last change. The editor keeps
  the line top within the last page, so the last line's puts that page
  in view. }
procedure TRepoFrame.ShowFileEnd;
var
  Last: integer;
begin
  Last := Edit.Strings.Count - 1;
  { The editor's trailing empty line is no line of the file. }
  if Edit.Strings.IsLastLineFake then
    Dec(Last);
  if Last < 0 then
    Exit;
  Edit.DoCaretSingle(0, Last);
  Edit.LineTop := Last;
  Edit.Update;
  SyncOldSide;
  UpdateChangeNav;
end;

procedure TRepoFrame.OverscrollTimerTimer(Sender: TObject);
begin
  SetOverscroll(0);
end;

{ The pill that shows the pull: it comes in from the edge of the text the
  pull is at, rising from the bottom for the next file or descending from
  the top for the previous, as the pull grows, and fills from the left,
  until the file is pulled in. The canvas is clipped to the text
  rectangle so the pill comes in from under its edge. }
procedure TRepoFrame.EditDrawEditor(Sender: TObject; C: TCanvas; const ARect: TRect);
var
  Node: TTreeNode;
  Pill: string;
  W, H, Pad, Y: integer;
  Part: double;
  Down: boolean;
  R: TRect;
begin
  DrawBlame(TATSynEdit(Sender), C);
  DrawInitials(TATSynEdit(Sender), C);
  DrawDiscard(TATSynEdit(Sender), C);
  DrawBlockFrame(TATSynEdit(Sender), C);
  if (Sender <> Edit) or (FOverscroll = 0) or (FView <> gvChanges) then
    Exit;
  Down := FOverscroll > 0;
  Node := NeighbourFile(Down);
  if Node = nil then
    Exit;
  if Down then
    Pill := Format(rsPullNext, [ExtractFileName(Node.GetTextPath)])
  else
    Pill := Format(rsPullPrev, [ExtractFileName(Node.GetTextPath)]);
  Part := Min(1.0, Abs(FOverscroll) / OverscrollNeeded);
  C.Font.Assign(FHeader.Font);
  C.Font.Color := FPullText;
  H := C.TextHeight(Pill) + 10;
  Pad := H div 2 + 4;
  W := C.TextWidth(Pill) + 2 * Pad;
  R := Rect(0, 0, W, H);
  if Down then
    Y := ARect.Bottom - Round(Part * (H + 12))
  else
    Y := ARect.Top - H + Round(Part * (H + 12));
  R.Offset((ARect.Left + ARect.Right - W) div 2, Y);
  C.Clipping := True;
  C.ClipRect := ARect;
  try
    C.Pen.Width := 1;
    C.Pen.Color := FPullBorder;
    C.Brush.Style := bsSolid;
    C.Brush.Color := FPullFill;
    C.RoundRect(R.Left, R.Top, R.Right, R.Bottom, H, H);
    { The fill from the left: the same pill in the bar color, clipped to
      the part pulled so far. }
    C.ClipRect := Rect(R.Left, Max(R.Top, ARect.Top),
      R.Left + Round(Part * W), Min(R.Bottom, ARect.Bottom));
    C.Brush.Color := FPullBar;
    C.Pen.Color := FPullBar;
    C.RoundRect(R.Left, R.Top, R.Right, R.Bottom, H, H);
    C.ClipRect := ARect;
    C.Pen.Color := FPullBorder;
    C.Brush.Style := bsClear;
    C.RoundRect(R.Left, R.Top, R.Right, R.Bottom, H, H);
    C.TextOut(R.Left + Pad, R.Top + 5, Pill);
  finally
    C.Clipping := False;
  end;
end;

{ ---------------------------------------------------------------------------
  Context menus
  ---------------------------------------------------------------------------
  The file menu pops up over the tree (its right click selects the node),
  the summary's rows and the header; FContextPath names the file it is
  about. The status bar has a menu of its own. }
procedure TRepoFrame.BuildPopups;
var
  Item: TMenuItem;

  function AddItem(APopup: TPopupMenu; const ACaption: string;
    AClick: TNotifyEvent): TMenuItem;
  begin
    Result := TMenuItem.Create(APopup);
    Result.Caption := ACaption;
    Result.OnClick := AClick;
    APopup.Items.Add(Result);
  end;

  function AddSubItem(AParent: TMenuItem; const ACaption: string): TMenuItem;
  begin
    Result := TMenuItem.Create(AParent);
    Result.Caption := ACaption;
    AParent.Add(Result);
  end;

  { An item (a separator with no caption) shown only while there is a
    forge, its caption AFormat with the forge's name in place of %s. }
  function AddForgeItem(APopup: TPopupMenu; const AFormat: string;
    AClick: TNotifyEvent): TMenuItem;
  begin
    if AFormat = '' then
      Result := AddItem(APopup, '-', nil)
    else
      Result := AddItem(APopup, Format(AFormat, [ForgeName]), AClick);
    SetLength(FForgeItems, Length(FForgeItems) + 1);
    FForgeItems[High(FForgeItems)] := Result;
    SetLength(FForgeCaptions, Length(FForgeCaptions) + 1);
    FForgeCaptions[High(FForgeCaptions)] := AFormat;
  end;

begin
  FFilePopup := TPopupMenu.Create(Self);
  FFilePopup.OnPopup := @FilePopupPopup;
  AddItem(FFilePopup, rsCopyPath, @MenuCopyPathClick);
  AddItem(FFilePopup, rsCopyRelativePath, @MenuCopyRelativePathClick);
  Item := TMenuItem.Create(FFilePopup);
  Item.Caption := '-';
  FFilePopup.Items.Add(Item);
  FRevealItem := AddItem(FFilePopup, rsReveal, @MenuRevealClick);
  FOpenItem := AddItem(FFilePopup, rsOpenInEditor, @MenuOpenInEditorClick);
  FFileHistoryItem := AddItem(FFilePopup, rsFileHistoryItem, @MenuFileHistoryClick);
  AddForgeItem(FFilePopup, rsOpenOnForge, @MenuOpenOnForgeClick);
  AddForgeItem(FFilePopup, rsCopyForgeUrl, @MenuCopyForgeUrlClick);
  Item := TMenuItem.Create(FFilePopup);
  Item.Caption := '-';
  FFilePopup.Items.Add(Item);
  FRevertItem := AddItem(FFilePopup, rsRevertChangesItem, @MenuRevertChangesClick);
  FMoveChangesItem := AddItem(FFilePopup, rsToBranchMoveChangesItem, @MenuMoveChangesClick);
  FMoveItem := AddItem(FFilePopup, rsMoveItem, @MenuMoveFileClick);
  FRemoveItem := AddItem(FFilePopup, rsRemoveItem, @MenuRemoveFileClick);
  FResolveMineItem := AddItem(FFilePopup, rsResolveMineItem, @MenuResolveMineClick);
  FResolveTheirsItem := AddItem(FFilePopup, rsResolveTheirsItem, @MenuResolveTheirsClick);
  FMarkResolvedItem := AddItem(FFilePopup, rsMarkResolvedItem, @MenuMarkResolvedClick);
  Item := TMenuItem.Create(FFilePopup);
  Item.Caption := '-';
  FFilePopup.Items.Add(Item);
  { Filled with the patterns for the file when the menu pops up; what is
    seldom wanted waits under More. }
  FIgnoreMenu := AddItem(FFilePopup, rsAddToIgnore, nil);
  FFileMoreMenu := AddItem(FFilePopup, rsFileMoreMenu, nil);
  FExcludeMenu := AddSubItem(FFileMoreMenu, rsAddToExclude);
  FLfsTrackMenu := AddSubItem(FFileMoreMenu, rsLfsTrackMenu);
  FLfsUntrackMenu := AddSubItem(FFileMoreMenu, rsLfsUntrackMenu);
  { Shown for a file that may be locked or is (UpdateLockItems). }
  FLfsLockSepItem := AddItem(FFilePopup, '-', nil);
  FLfsLockItem := AddItem(FFilePopup, rsLfsLockItem, @MenuLfsLockClick);
  FLfsUnlockItem := AddItem(FFilePopup, rsLfsUnlockItem, @MenuLfsUnlockClick);
  { Over the tree while it chooses what to commit (FilePopupPopup). }
  FTickSepItem := TMenuItem.Create(FFilePopup);
  FTickSepItem.Caption := '-';
  FFilePopup.Items.Add(FTickSepItem);
  FTickAllItem := AddItem(FFilePopup, rsTickAllItem, @MenuTickAllClick);
  FUntickAllItem := AddItem(FFilePopup, rsUntickAllItem, @MenuUntickAllClick);
  FileTree.PopupMenu := FFilePopup;
  FRepoTree.PopupMenu := FFilePopup;
  FHeader.PopupMenu := FFilePopup;

  { The editors' menu replaces ATSynEdit's own, whose cut, paste, delete,
    undo and redo a read-only viewer never enables. }
  FEditPopup := TPopupMenu.Create(Self);
  FEditPopup.OnPopup := @EditPopupPopup;
  { Over a change: what its pills offer, Discard apart (EditPopupPopup
    shows them and sets the captions). }
  FBlockKeepItem := AddItem(FEditPopup, rsKeepPill, @MenuBlockKeepClick);
  FBlockLeaveOutItem := AddItem(FEditPopup, rsLeaveOutPill, @MenuBlockLeaveOutClick);
  FBlockLinesItem := AddItem(FEditPopup, rsLeaveOutLinesItem, @MenuBlockLinesClick);
  FBlockSepItem := AddItem(FEditPopup, '-', nil);
  FBlockDiscardItem := AddItem(FEditPopup, rsBlockDiscardItem, @MenuBlockDiscardClick);
  FBlockEndItem := AddItem(FEditPopup, '-', nil);
  AddItem(FEditPopup, rsEditCopy, @MenuEditCopyClick);
  AddItem(FEditPopup, rsEditSelectAll, @MenuEditSelectAllClick);
  Item := TMenuItem.Create(FEditPopup);
  Item.Caption := '-';
  FEditPopup.Items.Add(Item);
  { Shown for a conflicted file only. }
  FResolveEditItem := AddItem(FEditPopup, rsResolveHere, @MenuResolveEditClick);
  FShowCommitItem := AddItem(FEditPopup, rsShowCommit, @MenuShowCommitClick);
  FCopyHashItem := AddItem(FEditPopup, rsCopyHash, @MenuCopyHashClick);
  FWhyEditItem := AddItem(FEditPopup, rsWhyMenu, @MenuWhyEditClick);
  { What the Go menu does at the caret, here for the place the menu
    opened on (EditPopupPopup shows them over a file's code). }
  FEditCodeSepItem := AddItem(FEditPopup, '-', nil);
  FEditDefItem := AddItem(FEditPopup, rsGoToDefinition, @MenuEditDefClick);
  FEditHistoryItem := AddItem(FEditPopup, rsEditHistory, @MenuEditHistoryClick);
  FEditTimelapseItem := AddItem(FEditPopup, rsTimelapse, @MenuTimelapseClick);
  FEditFileHistoryItem := AddItem(FEditPopup, rsGoFileHistory, @MenuGoFileHistoryClick);
  AddForgeItem(FEditPopup, '', nil);
  FForgeEditItem := AddForgeItem(FEditPopup, rsOpenOnForge, @MenuOpenLineOnForgeClick);
  AddForgeItem(FEditPopup, rsCopyForgeUrl, @MenuCopyLineForgeUrlClick);
  FForgeCommitItem := AddForgeItem(FEditPopup, rsOpenCommitOnForge,
    @MenuOpenCommitOnForgeClick);
  { Shown for a commit whose summary names an issue (EditPopupPopup). }
  FForgeIssueItem := AddItem(FEditPopup, Format(rsOpenIssueOnForge, [0, ForgeName]),
    @MenuOpenIssueOnForgeClick);
  Edit.PopupText := FEditPopup;
  FEditOld.PopupText := FEditPopup;

  FStatusPopup := TPopupMenu.Create(Self);
  FStatusPopup.OnPopup := @StatusPopupPopup;
  AddItem(FStatusPopup, rsCopyBranch, @MenuCopyBranchClick);
  AddItem(FStatusPopup, rsCopyRepoPath, @MenuCopyRepoPathClick);
  Item := TMenuItem.Create(FStatusPopup);
  Item.Caption := '-';
  FStatusPopup.Items.Add(Item);
  AddItem(FStatusPopup, rsOpenTerminal, @MenuOpenTerminalClick);
  AddForgeItem(FStatusPopup, '', nil);
  FOpenPullItem := AddForgeItem(FStatusPopup, rsOpenPull, @MenuOpenPullClick);
  FCopyPullItem := AddForgeItem(FStatusPopup, rsCopyPullUrl, @MenuCopyPullUrlClick);
  FNewPullPopItem := AddForgeItem(FStatusPopup, rsNewPullItem, @MenuNewPullClick);
  FStatus.PopupMenu := FStatusPopup;
  UpdateForgeItems;
end;

procedure TRepoFrame.FilePopupPopup(Sender: TObject);
var
  i: integer;
  Exists: boolean;
  Targets: TStringList;
begin
  if FContextFromSummary then
    FContextFromSummary := False
  else if FFilePopup.PopupComponent = FHeader then
    FContextPath := FCurrentPath
  else if FFilePopup.PopupComponent = FRepoTree then
  begin
    FContextPath := '';
    if (FRepoTree.Selected <> nil) and (FRepoTree.Selected.Data <> nil) then
      FContextPath := FRepoTree.Selected.GetTextPath;
  end
  else
    FContextPath := SelectedPath;
  { A folder of the tree: only Revert Changes acts on it. }
  FContextFolder := '';
  if (FFilePopup.PopupComponent = FileTree) and (FContextPath = '') and
    (FileTree.Selected <> nil) and (FileTree.Selected.Count > 0) then
    FContextFolder := FileTree.Selected.GetTextPath;
  Exists := (FContextPath <> '') and FileExists(ContextFullPath);
  for i := 0 to FFilePopup.Items.Count - 1 do
    FFilePopup.Items[i].Enabled := FContextPath <> '';
  FRevealItem.Enabled := Exists;
  FOpenItem.Enabled := Exists;
  FFileHistoryItem.Enabled := (FContextPath <> '') or (FContextFolder <> '');
  Targets := TStringList.Create;
  try
    RevertTargets(Targets);
    FRevertItem.Enabled := CanRevert and (Targets.Count > 0);
    FMoveChangesItem.Enabled := CanMoveToBranch and (Targets.Count > 0);
  finally
    Targets.Free;
  end;
  FRemoveItem.Enabled := CanMoveFiles;
  FMoveItem.Enabled := FRemoveItem.Enabled and Exists;
  { Shown only for a file in conflict. }
  FResolveMineItem.Visible := IsConflictPath(FContextPath);
  FResolveTheirsItem.Visible := FResolveMineItem.Visible;
  FMarkResolvedItem.Visible := FResolveMineItem.Visible;
  FillIgnoreMenus(FContextPath);
  FillLfsMenus(FContextPath);
  FFileMoreMenu.Enabled := FExcludeMenu.Enabled or FLfsTrackMenu.Enabled or
    FLfsUntrackMenu.Enabled;
  UpdateLockItems;
  FTickSepItem.Visible := (FFilePopup.PopupComponent = FileTree) and CommitChoosing and
    (FChoosableCount > 0);
  FTickAllItem.Visible := FTickSepItem.Visible;
  FUntickAllItem.Visible := FTickSepItem.Visible;
  FTickAllItem.Enabled := (FChosenCount < FChoosableCount) and (FCommitJob = nil);
  FUntickAllItem.Enabled := (FChosenCount > 0) and (FCommitJob = nil);
end;

procedure TRepoFrame.SummaryContextFile(Sender: TObject; const APath: string;
  const AScreenPos: TPoint);
begin
  FContextPath := APath;
  FContextFromSummary := True;
  FFilePopup.PopUp(AScreenPos.X, AScreenPos.Y);
end;

function TRepoFrame.ContextFullPath: string;
begin
  Result := IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(FContextPath);
end;

{ ---------------------------------------------------------------------------
  What the change is made of
  ---------------------------------------------------------------------------
  A click on the summary's totals drops the changed files and their
  lines, all of them, then per category (code, tests, documentation,
  FileCategory in gittan.repoinfo), a category without a changed file
  left out. A pick shows the first file of its row. }

const
  { The tag of All files in FCompositionPopup; a category's is its
    ordinal. }
  CompositionAll = 100;

procedure TRepoFrame.SummaryTotalsClick(Sender: TObject; const AScreenRect: TRect);
var
  Files: array[TGittanFileCategory] of integer;
  Added, Deleted: array[TGittanFileCategory] of int64;
  AllFiles: integer;
  AllAdded, AllDeleted: int64;
  Cat: TGittanFileCategory;
  i: integer;

  function Detail(AAdded, ADeleted: int64; AFiles: integer): string;
  begin
    Result := '+' + IntToStr(AAdded) + ' −' + IntToStr(ADeleted) + ' · ';
    if AFiles = 1 then
      Result := Result + rsCompOneFile
    else
      Result := Result + Format(rsCompFiles, [AFiles]);
  end;

begin
  if Length(FStats) = 0 then
    Exit;
  for Cat := Low(Cat) to High(Cat) do
  begin
    Files[Cat] := 0;
    Added[Cat] := 0;
    Deleted[Cat] := 0;
  end;
  { As the header counts them: without the submodules a pull left
    behind, which are no change of the user's. }
  for i := 0 to High(FStats) do
    if not SubmoduleLeftBehind(FStats[i].Path) then
    begin
      Cat := FileCategory(FStats[i].Path);
      Inc(Files[Cat]);
      Inc(Added[Cat], FStats[i].Added);
      Inc(Deleted[Cat], FStats[i].Deleted);
    end;
  AllFiles := 0;
  AllAdded := 0;
  AllDeleted := 0;
  for Cat := Low(Cat) to High(Cat) do
  begin
    Inc(AllFiles, Files[Cat]);
    Inc(AllAdded, Added[Cat]);
    Inc(AllDeleted, Deleted[Cat]);
  end;
  FCompositionPopup.Clear;
  FCompositionPopup.Add(rsCompAllFiles, Detail(AllAdded, AllDeleted, AllFiles), False,
    CompositionAll);
  FCompositionPopup.AddHeader('');
  for Cat := Low(Cat) to High(Cat) do
    if Files[Cat] > 0 then
      FCompositionPopup.Add(CategoryName(Cat), Detail(Added[Cat], Deleted[Cat], Files[Cat]),
        False, Ord(Cat));
  FCompositionKey := CompositionKey;
  FCompositionPopup.Popup(AScreenRect);
end;

{ The files SummaryTotalsClick counts, with their lines. }
function TRepoFrame.CompositionKey: string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(FStats) do
    if not SubmoduleLeftBehind(FStats[i].Path) then
      Result := Result + FStats[i].Path + #0 + IntToStr(FStats[i].Added) + ' ' +
        IntToStr(FStats[i].Deleted) + #0;
end;

procedure TRepoFrame.CompositionPopupPick(Sender: TObject; AIndex: integer);
var
  Picked: PtrInt;
  i: integer;
begin
  Picked := FCompositionPopup.TagOf(AIndex);
  if Picked < 0 then
    Exit;
  for i := 0 to High(FStats) do
    if ((Picked = CompositionAll) or (Ord(FileCategory(FStats[i].Path)) = Picked)) and
      not SubmoduleLeftBehind(FStats[i].Path) then
    begin
      SummarySelectFile(Self, FStats[i].Path);
      { The tree's filter may have left it out, though it is counted. }
      if (SubmoduleAt(FStats[i].Path) < 0) and ((FileTree.Selected = nil) or
        (FileTree.Selected.GetTextPath <> FStats[i].Path)) then
      begin
        FileTree.Selected := nil;
        FRepoTree.Selected := nil;
        FSubTree.Selected := nil;
        if ShowChanges(FStats[i].Path) then
          GoToFirstChange;
      end;
      Exit;
    end;
end;

{ ---------------------------------------------------------------------------
  Switching branch
  ---------------------------------------------------------------------------
  A click on the branch in the summary drops the branch list down from
  it: the local branches with the current one checked (one whose
  upstream is gone says "deleted on remote"), then the
  remote-tracking ones that have no local branch yet (shown with their
  remote, switched to by their name alone, which makes the local branch).
  Picking one runs git switch; what git refuses (a local change it would
  overwrite, an operation in progress) is told in the summary's notice.
  The list starts with its actions (umain.branches.inc); FBranchRefs
  holds, per row, the remote-tracking branch of a remote row, '' for
  the others. The Branch menu drops the same list for its other verbs
  (AMode, kept in FBranchListMode for the pick): then the header says
  what the pick does, the current branch and the actions are left out,
  and nothing is checked. }
procedure TRepoFrame.SummaryBranchClick(Sender: TObject; const AScreenRect: TRect);
begin
  ShowBranchList(blSwitch, AScreenRect);
end;

procedure TRepoFrame.ShowBranchList(AMode: TGittanBranchListMode; const AScreenRect: TRect);
var
  Local, Remote, Gone, Remotes: TStringList;
  Trees: TGittanWorktrees;
  i: integer;
  Short, Detail, RemoteName, TreesError: string;
  HasRemoteHeader: boolean;
begin
  if FRepo.Root = '' then
    Exit;
  FBranchListMode := AMode;
  HasRemoteHeader := False;
  Local := TStringList.Create;
  Remote := TStringList.Create;
  Gone := TStringList.Create;
  Remotes := TStringList.Create;
  try
    if not FRepo.Branches(Local, Remote) then
    begin
      FSummary.Notice := FRepo.Error;
      Exit;
    end;
    FRepo.GoneBranches(Gone);
    FRepo.Remotes(Remotes);
    { What the remotes said, which a stale remote-tracking ref hides
      from git. }
    for i := 0 to FGoneBranches.Count - 1 do
      if Gone.IndexOf(FGoneBranches[i]) < 0 then
        Gone.Add(FGoneBranches[i]);
    FBranchPopup.Clear;
    FBranchNames.Clear;
    FBranchRefs.Clear;
    FGoneToDelete.Clear;
    { Nor one checked out in another worktree, which git will not
      delete; its row still says its upstream is gone. }
    if not ListWorktrees(FRepo.Root, Trees, TreesError) then
      Trees := nil;
    for i := 0 to Local.Count - 1 do
      if (Gone.IndexOf(Local[i]) >= 0) and (Local[i] <> FBranch) and
        not BranchInWorktree(Trees, Local[i]) then
        FGoneToDelete.Add(Local[i]);
    if (AMode = blSwitch) and (FOperation = '') then
    begin
      FBranchPopup.Add(rsBmNew);
      FBranchNames.Add(BranchNew);
      FBranchRefs.Add('');
    end;
    if (AMode = blSwitch) and (FGoneToDelete.Count > 0) then
    begin
      FBranchPopup.Add(rsBmGone, IntToStr(FGoneToDelete.Count));
      FBranchNames.Add(BranchGone);
      FBranchRefs.Add('');
    end;
    case AMode of
      blMerge: FBranchPopup.AddHeader(Format(rsBmMergeHeader, [FBranch]));
      blRebase: FBranchPopup.AddHeader(Format(rsBmRebaseHeader, [FBranch]));
      blBranchSince: FBranchPopup.AddHeader(Format(rsBmCompareHeader, [FBranch]));
      blCurrentSince: FBranchPopup.AddHeader(Format(rsBmCompareBackHeader, [FBranch]));
      else
        FBranchPopup.AddHeader(rsBranches);
    end;
    FBranchNames.Add('');
    FBranchRefs.Add('');
    for i := 0 to Local.Count - 1 do
    begin
      if (AMode <> blSwitch) and (Local[i] = FBranch) then
        Continue;
      if Gone.IndexOf(Local[i]) >= 0 then
        Detail := rsBranchGone
      else
        Detail := '';
      FBranchPopup.Add(Local[i], Detail, (AMode = blSwitch) and (Local[i] = FBranch));
      FBranchNames.Add(Local[i]);
      FBranchRefs.Add('');
    end;
    for i := 0 to Remote.Count - 1 do
    begin
      { By the remotes, so one with a slash in its name gives the right
        branch name. }
      Short := RemoteRefBranch(Remote[i], Remotes, RemoteName);
      if (Short = '') or (Local.IndexOf(Short) >= 0) then
        Continue;
      if not HasRemoteHeader then
      begin
        FBranchPopup.AddHeader(rsRemoteBranches);
        FBranchNames.Add('');
        FBranchRefs.Add('');
        HasRemoteHeader := True;
      end;
      FBranchPopup.Add(Remote[i]);
      FBranchNames.Add(Short);
      FBranchRefs.Add(Remote[i]);
    end;
  finally
    Local.Free;
    Remote.Free;
    Gone.Free;
    Remotes.Free;
  end;
  FBranchPopup.Popup(AScreenRect);
end;

{ A remote row goes by its remote-tracking ref for anything but a
  switch, which makes the local branch from it and tracks that very
  ref, whichever other remote has a branch of the same name. }
procedure TRepoFrame.BranchPopupPick(Sender: TObject; AIndex: integer);
var
  Ref: string;
begin
  if (AIndex < 0) or (AIndex >= FBranchNames.Count) then
    Exit;
  if BranchAction(FBranchNames[AIndex]) then
    Exit;
  if (FBranchNames[AIndex] = '') or (FBranchNames[AIndex] = FBranch) then
    Exit;
  Ref := FBranchRefs[AIndex];
  if Ref = '' then
    Ref := FBranchNames[AIndex];
  case FBranchListMode of
    blMerge: MergeIntoCurrent(Ref);
    blRebase: RebaseOntoAsk(Ref);
    blBranchSince: CompareSince(Ref);
    blCurrentSince: CompareCurrentSince(Ref);
    else
      SwitchBranch(FBranchNames[AIndex], False, FBranchRefs[AIndex]);
  end;
end;

{ The watcher is stopped meanwhile, as for a new base, and the views
  are refreshed from the new branch. When local changes block the
  switch, a dialog names the files git listed and offers to stash
  them and switch, or to bring them along merged
  into the branch's version (`git switch --merge`, which may leave
  conflicts); any other refusal is shown with git's whole message.
  With ADetach ABranch is a tag (or any commit) and HEAD is left on it
  without a branch; with ATrack, a remote-tracking branch, ABranch is
  made from it. }
procedure TRepoFrame.SwitchBranch(const ABranch: string; ADetach: boolean;
  const ATrack: string);
var
  Files: TStringList;
  Shown, Switch: string;
  i: integer;

  procedure Switched(const ANote: string);
  begin
    FLoadError := '';
    FSummary.Notice := '';
    RefreshRepository;
    StatusNote(ANote);
  end;

begin
  if FRepo.Root = '' then
    Exit;
  if ADetach then
    Switch := rsCheckedOutDetached
  else
    Switch := rsSwitched;
  StopWatcher;
  try
    Files := TStringList.Create;
    try
      if FRepo.Switch(ABranch, False, ADetach, ATrack) then
        Switched(Format(Switch, [ABranch]))
      else if SwitchBlockedFiles(FRepo.Error, Files) then
      begin
        Shown := '';
        for i := 0 to Min(Files.Count, 10) - 1 do
          Shown := Shown + LineEnding + '  ' + Files[i];
        if Files.Count > 10 then
          Shown := Shown + LineEnding + '  ' + Format(rsSwitchMore, [Files.Count - 10]);
        case AskDlg(rsSwitchBlockedTitle, Format(rsSwitchBlocked, [ABranch]) + LineEnding +
            Shown, mtWarning, [mrYes, rsStashAndSwitch, 'IsDefault', mrNo, rsBringChanges,
            mrCancel, rsCancelButton, 'IsCancel'], 0) of
          mrYes:
            if not FRepo.Stash(Format(rsStashMessage, [ABranch])) then
              BannerError(rsStashFailed, FRepo.Error)
            else if FRepo.Switch(ABranch, False, ADetach, ATrack) then
              Switched(Format(rsStashedSwitched, [ABranch]))
            else
            begin
              RefreshRepository;
              BannerError(Format(rsSwitchFailed, [ABranch]), FRepo.Error + LineEnding +
                LineEnding + rsStashKept);
            end;
          mrNo:
            if FRepo.Switch(ABranch, True, ADetach, ATrack) then
              Switched(Format(rsSwitchedAlong, [ABranch]))
            else
              BannerError(Format(rsSwitchFailed, [ABranch]), FRepo.Error);
        end;
      end
      else
        BannerError(Format(rsSwitchFailed, [ABranch]), FRepo.Error);
    finally
      Files.Free;
    end;
  finally
    StartWatcher;
  end;
end;

procedure TRepoFrame.MenuCopyPathClick(Sender: TObject);
begin
  if FContextPath <> '' then
    Clipboard.AsText := ContextFullPath;
end;

procedure TRepoFrame.MenuCopyRelativePathClick(Sender: TObject);
begin
  if FContextPath <> '' then
    Clipboard.AsText := FContextPath;
end;

procedure TRepoFrame.MenuRevealClick(Sender: TObject);
begin
  if FContextPath = '' then
    Exit;
  RevealFile(ContextFullPath);
end;

{ ---------------------------------------------------------------------------
  The editor menu, and GitHub
  ---------------------------------------------------------------------------
  ATSynEdit pops the menu up itself, so the editor under the mouse and
  the row there are found here, before the items are enabled. }
procedure TRepoFrame.EditPopupPopup(Sender: TObject);
var
  P: TPoint;
  Details: TATEditorPosDetails;
  Info: TGittanBlameCommit;
  Key: integer;
  Src: TObject;
  LinePairs: TGittanKeepArray;
  Including: boolean;
begin
  { Where the menu opens: at the mouse, or at the caret for the
    keyboard's menu key, which ATSynEdit opens there. }
  FPopupEd := Edit;
  if (FEditOld <> nil) and FEditOld.Visible and
    PtInRect(FEditOld.ClientRect, FEditOld.ScreenToClient(FEditPopup.PopupPoint)) then
    FPopupEd := FEditOld;
  P := FPopupEd.ScreenToClient(FEditPopup.PopupPoint);
  P := FPopupEd.ClientPosToCaretPos(ATPoint(P.X, P.Y), Details);
  FPopupRow := P.Y;
  FPopupCol := Max(0, P.X);
  if (P.Y < 0) or Details.BelowAllText then
    FPopupRow := -1;
  FPopupHash := '';
  FPopupKey := -1;
  FPopupIssue := 0;
  if (FPopupRow >= 0) and CommitOfRow(FPopupEd, FPopupRow, Info, Key, Src) and
    not Info.Uncommitted then
  begin
    FPopupHash := Info.Hash;
    if FView = gvHistory then
      FPopupKey := Key;
    FPopupIssue := IssueNumber(Info.Summary);
  end;
  FShowCommitItem.Enabled := FPopupHash <> '';
  FCopyHashItem.Enabled := FPopupHash <> '';
  FForgeEditItem.Enabled := (FRepo.Root <> '') and (FCurrentPath <> '');
  FForgeCommitItem.Enabled := FPopupHash <> '';
  FForgeIssueItem.Visible := Assigned(FForge) and (FPopupIssue > 0);
  FForgeIssueItem.Caption := Format(rsOpenIssueOnForge, [FPopupIssue, ForgeName]);
  FResolveEditItem.Visible := CanResolveBlocks;
  FResolveEditItem.Enabled := (FPopupEd = Edit) and (ConflictAtRow(FPopupRow) >= 0);
  FWhyEditItem.Visible := AIAvailable and (FView = gvChanges);
  if FWhyJob <> nil then
    FWhyEditItem.Caption := rsWhyStopMenu
  else
    FWhyEditItem.Caption := rsWhyMenu;
  FWhyEditItem.Enabled := (FWhyJob <> nil) or ((FPopupEd = Edit) and (FPopupRow >= 0) and
    (FEditPath = ''));
  { Over the code of a file of the repository: the definition of the
    word, the history of the lines, and the file's. }
  FEditDefItem.Visible := (FView in [gvChanges, gvFile]) and (FPopupRow >= 0);
  FEditHistoryItem.Visible := FEditDefItem.Visible and (FRepo.Root <> '') and
    (ShownRelPath <> '');
  FEditTimelapseItem.Visible := FEditHistoryItem.Visible;
  FEditFileHistoryItem.Visible := FEditHistoryItem.Visible and (FCurrentPath <> '');
  FEditCodeSepItem.Visible := FEditDefItem.Visible;
  { The change under the mouse, as DiscardAt finds it for the pills. }
  FPopupBlock := -1;
  FPopupKeep := -1;
  if (FPopupEd = Edit) and (FPopupRow >= 0) and (FView = gvChanges) and CanDiscard and
    not CanResolveBlocks then
  begin
    FPopupBlock := BlockAtRow(FPopupRow);
    if FPopupBlock < 0 then
    begin
      Key := LineAtRow(FPopupRow);
      if (Key >= 0) and (Key <= High(FKeptOf)) then
        FPopupKeep := FKeptOf[Key];
    end;
  end;
  { A selection over changed lines: those lines out of the commit, or in. }
  FBlockLinesItem.Visible := (FView = gvChanges) and CanLeaveOut and
    SelectedPairs(LinePairs, Including);
  if Including then
    FBlockLinesItem.Caption := rsIncludeLinesItem
  else
    FBlockLinesItem.Caption := rsLeaveOutLinesItem;
  FBlockKeepItem.Visible := (FPopupBlock >= 0) or (FPopupKeep >= 0);
  if FPopupKeep >= 0 then
    FBlockKeepItem.Caption := rsUnkeepPill
  else
    FBlockKeepItem.Caption := rsKeepPill;
  FBlockLeaveOutItem.Visible := (FPopupBlock >= 0) and CanLeaveOut;
  if FBlockLeaveOutItem.Visible then
    FBlockLeaveOutItem.Caption := LeaveOutCaption(FPopupBlock);
  FBlockSepItem.Visible := FPopupBlock >= 0;
  FBlockDiscardItem.Visible := FPopupBlock >= 0;
  FBlockEndItem.Visible := FBlockKeepItem.Visible or FBlockLinesItem.Visible;
end;

procedure TRepoFrame.MenuBlockLinesClick(Sender: TObject);
begin
  SetHotDiscard(Edit, -1, -1, -1);
  ToggleLeaveOutSelection;
end;

procedure TRepoFrame.MenuBlockKeepClick(Sender: TObject);
begin
  SetHotDiscard(Edit, -1, -1, -1);
  if FPopupKeep >= 0 then
    UnkeepAt(FPopupKeep)
  else if FPopupBlock >= 0 then
    KeepBlockAt(FPopupBlock);
end;

procedure TRepoFrame.MenuBlockLeaveOutClick(Sender: TObject);
begin
  SetHotDiscard(Edit, -1, -1, -1);
  if FPopupBlock >= 0 then
    ToggleLeaveOutAt(FPopupBlock);
end;

procedure TRepoFrame.MenuBlockDiscardClick(Sender: TObject);
begin
  SetHotDiscard(Edit, -1, -1, -1);
  if FPopupBlock >= 0 then
    DiscardBlockAt(FPopupBlock);
end;

{ Puts the caret of the editor the menu opened over where it opened,
  since a right click leaves the caret alone and Go to Definition and
  Code History go by it. With AKeepSelection a selection of several rows
  that holds the row stays, as the piece Code History follows. The
  rows are those ChunkRows takes: not the last when the selection ends
  at its start, so a click there follows the row clicked. }
procedure TRepoFrame.PopupCaret(AKeepSelection: boolean);
var
  X1, Y1, X2, Y2: integer;
  Sel: boolean;
begin
  if (FPopupEd = nil) or (FPopupRow < 0) or (FPopupEd.Carets.Count = 0) then
    Exit;
  if AKeepSelection then
  begin
    FPopupEd.Carets[0].GetRange(X1, Y1, X2, Y2, Sel);
    if Sel and (X2 = 0) then
      Dec(Y2);
    if Sel and (Y2 > Y1) and (FPopupRow >= Y1) and (FPopupRow <= Y2) then
      Exit;
  end;
  FPopupEd.DoCaretSingle(FPopupCol, FPopupRow);
  FPopupEd.Update;
end;

{ Go to Definition for the word the menu opened on. }
procedure TRepoFrame.MenuEditDefClick(Sender: TObject);
begin
  if (FPopupEd = nil) or (FPopupRow < 0) then
    Exit;
  PopupCaret(False);
  GoToDefinition(FPopupEd);
end;

{ Code History for the selected rows when the menu opened on them, else
  for the function the menu opened in. The history follows the new
  side's rows, so over the old side's editor it goes by the caret, as
  Go > Code History does. }
procedure TRepoFrame.MenuEditHistoryClick(Sender: TObject);
begin
  if FPopupEd = Edit then
    PopupCaret(True);
  MenuHistoryClick(Sender);
end;

{ The commit the row's blame or history gives, shown against its
  parent, as a click on the blame band does. }
procedure TRepoFrame.MenuShowCommitClick(Sender: TObject);
begin
  if FPopupHash = '' then
    Exit;
  if (FView = gvHistory) and (FPopupKey >= 0) then
    ShowHistoryCommit(FPopupKey)
  else
    ShowBlameCommit(FPopupHash);
end;

procedure TRepoFrame.MenuCopyHashClick(Sender: TObject);
begin
  if FPopupHash <> '' then
    Clipboard.AsText := FPopupHash;
end;

procedure TRepoFrame.MenuEditCopyClick(Sender: TObject);
begin
  FPopupEd.DoCommand(cCommand_ClipboardCopy, TATCommandInvoke.MenuContext);
end;

procedure TRepoFrame.MenuEditSelectAllClick(Sender: TObject);
begin
  FPopupEd.DoCommand(cCommand_SelectAll, TATCommandInvoke.MenuContext);
end;

{ The address of ATarget's page on the forge: the forge's tool only
  prints it. A failure (no remote on the forge, say) is told in the
  status bar instead of going unseen. }
function TRepoFrame.ForgeUrl(const ATarget: TGittanWebTarget; out AUrl: string): boolean;
var
  Err: string;
begin
  AUrl := '';
  Result := False;
  if not Assigned(FForge) or (FRepo.Root = '') then
    Exit;
  Result := FForge.WebUrl(FRepo.Root, ATarget, AUrl, Err);
  if not Result then
  begin
    Err := Trim(Err);
    if Pos(LineEnding, Err) > 0 then
      Err := Copy(Err, 1, Pos(LineEnding, Err) - 1);
    StatusNote(Format(rsForgeFailed, [FForge.CliName, Err]), True);
  end;
end;

procedure TRepoFrame.OpenOnForge(const ATarget: TGittanWebTarget);
var
  Url: string;
begin
  if ForgeUrl(ATarget, Url) then
    OpenURL(Url);
end;

{ A file at ALine when it is above 0, in the version the view shows:
  the right commit of a range (what a blame click or Compare With >
  Other set), else the branch, since the work tree has no page. }
function TRepoFrame.FileWebTarget(const APath: string; ALine: integer): TGittanWebTarget;
var
  OldRef, NewRef: string;
begin
  FRepo.DiffSides(OldRef, NewRef);
  Result := FileTarget(APath, ALine, NewRef, FBranch);
end;

{ The line of the shown file that row ARow of AEd holds, 0 when the row
  is not one of the new side (a gap, a filler, a deleted line, the old
  side, or a history row, whose lines are of several versions). }
function TRepoFrame.FileLineOfRow(AEd: TATSynEdit; ARow: integer): integer;
begin
  if AEd = Edit then
    Result := FileLineOfRow(ARow)
  else
    Result := 0;
end;

procedure TRepoFrame.MenuOpenOnForgeClick(Sender: TObject);
begin
  if FContextPath <> '' then
    OpenOnForge(FileWebTarget(FContextPath, 0));
end;

procedure TRepoFrame.MenuCopyForgeUrlClick(Sender: TObject);
var
  Url: string;
begin
  if (FContextPath <> '') and ForgeUrl(FileWebTarget(FContextPath, 0), Url) then
    Clipboard.AsText := Url;
end;

procedure TRepoFrame.MenuOpenLineOnForgeClick(Sender: TObject);
begin
  if FCurrentPath <> '' then
    OpenOnForge(FileWebTarget(FCurrentPath, FileLineOfRow(FPopupEd, FPopupRow)));
end;

procedure TRepoFrame.MenuCopyLineForgeUrlClick(Sender: TObject);
var
  Url: string;
begin
  if (FCurrentPath <> '') and
    ForgeUrl(FileWebTarget(FCurrentPath, FileLineOfRow(FPopupEd, FPopupRow)), Url) then
    Clipboard.AsText := Url;
end;

procedure TRepoFrame.MenuOpenCommitOnForgeClick(Sender: TObject);
begin
  if FPopupHash <> '' then
    OpenOnForge(CommitTarget(FPopupHash));
end;

{ A number opens the issue or the pull request. }
procedure TRepoFrame.MenuOpenIssueOnForgeClick(Sender: TObject);
begin
  if FPopupIssue > 0 then
    OpenOnForge(IssueTarget(FPopupIssue));
end;

{ Runs ACommand, words separated by spaces, with AArgs appended. }
procedure RunCommandWith(const ACommand: string; const AArgs: array of string);
var
  Words: TStringList;
  Args: array of string;
  i: integer;
begin
  Words := TStringList.Create;
  try
    Words.Delimiter := ' ';
    Words.StrictDelimiter := False;
    Words.DelimitedText := Trim(ACommand);
    if Words.Count = 0 then
      Exit;
    SetLength(Args, Words.Count - 1 + Length(AArgs));
    for i := 1 to Words.Count - 1 do
      Args[i - 1] := Words[i];
    for i := 0 to High(AArgs) do
      Args[Words.Count - 1 + i] := AArgs[i];
    RunDetached(Words[0], Args);
  finally
    Words.Free;
  end;
end;

{ The editor command from the settings, with the path appended; the
  desktop's default application when none is set. }
procedure TRepoFrame.MenuOpenInEditorClick(Sender: TObject);
begin
  if FContextPath = '' then
    Exit;
  if Trim(App.Settings.EditorCommand) = '' then
    OpenDocument(ContextFullPath)
  else
    RunCommandWith(App.Settings.EditorCommand, [ContextFullPath]);
end;

{ The commit graph: the newest GraphLimit commits of every branch, in
  the middle of the form. A click on the status bar's ahead/behind
  counts opens it, as View > Commit Graph does; picking a commit shows
  it against its parent, as a click on a blame band does. With a filter
  (Show History in a file's menu, Go > File History) the graph gets up
  to GraphSearchLimit commits at once, since a filter looks through the
  whole history; it asks for the same (GraphMore) when a filter is typed
  into a graph that was cut, or the last row is clicked. The commits
  that touched a path come from TGittanRepo.PathCommits, those making a
  change (change:) from a TGittanChangeJob, since git log -S reads every
  diff and takes seconds on a large repository. }
const
  GraphLimit = 500;
  GraphSearchLimit = 50000;

procedure TRepoFrame.ShowCommitGraph(const AFilter, AKeep: string);
var
  Commits: TGittanGraphCommits;
  Limit, i: integer;
  Filter, Keep: string;
  Found: boolean;
begin
  if FRepo.Root = '' then
    Exit;
  if FGraph.Visible and (AFilter = '') and (AKeep = '') then
  begin
    FGraph.Close;
    Exit;
  end;
  { Opened again while a commit picked from it is shown: with the search
    it was picked under, on that commit. }
  Filter := AFilter;
  Keep := AKeep;
  if (AFilter = '') and (AKeep = '') and BlameShown and (TrailIndex(FGraphTrail, FBlameCommit.Hash) >= 0) then
  begin
    Filter := FGraphTrailFilter;
    Keep := FBlameCommit.Hash;
  end;
  if Filter = '' then
    Limit := GraphLimit
  else
    Limit := GraphSearchLimit;
  Screen.Cursor := crHourGlass;
  try
    LoadGraphCommits(Limit, Commits);
    { A commit to stay on past the newest ones (picked after More, then
      Back): the history up to the search's limit. }
    if (Keep <> '') and (Limit < GraphSearchLimit) and (Length(Commits) >= Limit) then
    begin
      Found := False;
      for i := 0 to High(Commits) do
        if Commits[i].Hash = Keep then
        begin
          Found := True;
          Break;
        end;
      if not Found then
      begin
        Limit := GraphSearchLimit;
        LoadGraphCommits(Limit, Commits);
      end;
    end;
  finally
    Screen.Cursor := crDefault;
  end;
  FGraph.Marked := FMarkHash;
  FGraph.FirstParent := App.Settings.GraphFirstParent;
  FGraph.NoMerges := App.Settings.GraphNoMerges;
  { How to merge from here, until Don't Show Again; a detached HEAD has
    no branch to merge into. }
  if App.Settings.GraphTipHidden or (FBranch = '') then
    FGraph.Tip := ''
  else
    FGraph.Tip := Format(rsGraphDragTip, [FBranch]);
  { Read to the search's limit already, which GraphMore would read
    again. }
  FGraph.Popup(Commits, Length(Commits) >= Limit, FBranch, FAhead, FBehind,
    FHasUpstream, Filter, Keep, Limit >= GraphSearchLimit);
  if FGraph.Visible then
  begin
    FSideNav.Selected := navGraph;
    VerifyGraphSignatures;
  end;
end;

procedure TRepoFrame.GraphTipDismiss(Sender: TObject);
begin
  App.Settings.GraphTipHidden := True;
  App.Settings.Save;
  FGraph.Tip := '';
end;

{ The log as the graph's toggles (the settings') ask for it: only the
  first parent of a merge followed, the merges left out. The limit is
  kept for a reload. A failure is told in a banner, with git's reason,
  but for the one before the first commit, when there is no log. }
function TRepoFrame.LoadGraphCommits(ALimit: integer; out ACommits: TGittanGraphCommits): boolean;
var
  Hidden, Kept: TStringArray;
  Output, Err: string;
  Refs: TStringList;
  i: integer;
begin
  FGraphLoadLimit := ALimit;
  SetGraphPending;
  SetGraphStashes;
  { A branch to show alone that is gone shows them all, and says so. }
  if (FRepo.GraphOnly <> '') and (FRepo.CommitId(FRepo.GraphOnly) = '') then
    FRepo.SetGraphOnly('');
  { A hidden branch that is gone (merged and deleted, renamed) is no
    longer counted as hidden, nor hidden again when one of its name comes
    back. }
  Hidden := FRepo.GraphHidden;
  if (Hidden <> nil) and RunGitIn(FRepo.Root, ['for-each-ref', '--format=%(refname)',
    'refs/heads', 'refs/remotes'], Output, Err) then
  begin
    Refs := TStringList.Create;
    try
      Refs.Text := Output;
      Refs.Sorted := True;
      Refs.CaseSensitive := True;
      Kept := nil;
      for i := 0 to High(Hidden) do
        if Refs.IndexOf(Hidden[i]) >= 0 then
          Kept := Concat(Kept, [Hidden[i]]);
    finally
      Refs.Free;
    end;
    if Length(Kept) < Length(Hidden) then
      FRepo.SetGraphHidden(Kept);
  end;
  FGraph.BranchFilter := GraphBranchFilterText;
  FGraph.AuthorPictures := App.Settings.AuthorPictures;
  Refs := TStringList.Create;
  try
    FRepo.Remotes(Refs);
    FGraph.RemoteNames := Refs.ToStringArray;
  finally
    Refs.Free;
  end;
  Result := FRepo.GraphCommits(ACommits, ALimit, App.Settings.GraphFirstParent,
    App.Settings.GraphNoMerges);
  if not Result and (FRepo.CommitId('HEAD') <> '') then
    BannerError(rsGraphLoadFailed, FRepo.Error);
end;

{ How many files are changed and, while files are picked for the commit,
  how many go into it. With something else than HEAD compared with the
  files listed are not the uncommitted ones, so git counts those. }
procedure TRepoFrame.SetGraphPending;
var
  Output, Err: string;
  i, Files, Included: integer;
begin
  Files := 0;
  Included := -1;
  if FRepo.Base = '' then
  begin
    Files := Length(FStats);
    if CommitChoosing then
    begin
      Included := 0;
      for i := 0 to High(FStats) do
        if (FStats[i].Kind <> ckConflict) and CommitChosen(i) then
          Inc(Included);
    end;
  end
  else if RunGitIn(FRepo.Root, ['status', '--porcelain', '-z', '--no-renames'], Output, Err) then
    for i := 1 to Length(Output) do
      if Output[i] = #0 then
        Inc(Files);
  FGraph.SetPending(Files, Included);
end;

procedure TRepoFrame.GraphMore(Sender: TObject);
var
  Commits: TGittanGraphCommits;
  Ok: boolean;
begin
  if FRepo.Root = '' then
    Exit;
  Screen.Cursor := crHourGlass;
  try
    Ok := LoadGraphCommits(GraphSearchLimit, Commits);
  finally
    Screen.Cursor := crDefault;
  end;
  { What is shown stays when the log cannot be read. }
  if Ok then
  begin
    FGraph.Replace(Commits, Length(Commits) >= GraphSearchLimit);
    VerifyGraphSignatures;
  end;
end;

{ A toggle of the graph's header was clicked, or a note changed: the
  log is read again with as many commits as before, and the toggles are
  kept in the settings. }
{ The chip's caption: the branch shown alone, or how many are hidden;
  '' while every branch is shown. }
function TRepoFrame.GraphBranchFilterText: string;
var
  Only: string;
  Hidden: TStringArray;
  Count, i: integer;
begin
  Result := '';
  if (FRepo = nil) or (FRepo.Root = '') then
    Exit;
  Only := FRepo.GraphOnly;
  if Only <> '' then
  begin
    if AnsiStartsStr('refs/heads/', Only) then
      Delete(Only, 1, Length('refs/heads/'))
    else if AnsiStartsStr('refs/remotes/', Only) then
      Delete(Only, 1, Length('refs/remotes/'));
    Exit(Format(rsGraphOnlyChip, [Only]));
  end;
  { A local branch and its remote ones, hidden together, count once. }
  Hidden := FRepo.GraphHidden;
  Count := 0;
  for i := 0 to High(Hidden) do
    if AnsiStartsStr('refs/heads/', Hidden[i]) or not (AnsiStartsStr('refs/remotes/', Hidden[i]) and
      AnsiMatchStr('refs/heads/' + Copy(Hidden[i], PosEx('/', Hidden[i], Length('refs/remotes/') + 1) + 1,
      MaxInt), Hidden)) then
      Inc(Count);
  if Count > 0 then
    Result := Format(rsGraphHiddenChip, [Count]);
end;

{ The hidden branches without doubles; the graph read again when open. }
procedure TRepoFrame.SetGraphBranchFilter(const AHidden: TStringArray; const AOnly: string);
var
  Kept: TStringList;
  Hidden: TStringArray;
  i: integer;
begin
  Kept := TStringList.Create;
  try
    Kept.Sorted := True;
    Kept.Duplicates := dupIgnore;
    Kept.CaseSensitive := True;
    for i := 0 to High(AHidden) do
      if AHidden[i] <> '' then
        Kept.Add(AHidden[i]);
    Hidden := Kept.ToStringArray;
  finally
    Kept.Free;
  end;
  if not (FRepo.SetGraphHidden(Hidden) and FRepo.SetGraphOnly(AOnly)) then
    BannerError(rsGraphFilterFailed, FRepo.Error);
  if FGraph.Visible then
    GraphReload(FGraph)
  else
    FGraph.BranchFilter := GraphBranchFilterText;
end;

procedure TRepoFrame.GraphBranchFilterClear(Sender: TObject);
begin
  SetGraphBranchFilter(nil, '');
end;

procedure TRepoFrame.GraphReload(Sender: TObject);
var
  Commits: TGittanGraphCommits;
  Limit: integer;
  Ok: boolean;
begin
  if FRepo.Root = '' then
    Exit;
  if (App.Settings.GraphFirstParent <> FGraph.FirstParent) or
    (App.Settings.GraphNoMerges <> FGraph.NoMerges) then
  begin
    App.Settings.GraphFirstParent := FGraph.FirstParent;
    App.Settings.GraphNoMerges := FGraph.NoMerges;
    App.Settings.Save;
  end;
  Limit := FGraphLoadLimit;
  if Limit <= 0 then
    Limit := GraphLimit;
  Screen.Cursor := crHourGlass;
  try
    Ok := LoadGraphCommits(Limit, Commits);
  finally
    Screen.Cursor := crDefault;
  end;
  if Ok then
  begin
    FGraph.Replace(Commits, Length(Commits) >= Limit);
    VerifyGraphSignatures;
  end;
end;

procedure TRepoFrame.GraphPathCommits(Sender: TObject; const APath: string;
  AHashes: TStrings);
begin
  if FRepo.Root <> '' then
    FRepo.PathCommits(APath, AHashes, GraphSearchLimit);
end;

{ A search still running for what was typed before is given up: its git
  is ended. No changes only ends it. }
procedure TRepoFrame.GraphChangeCommits(Sender: TObject; const AChanges: TStringArray);
begin
  AbandonChangeJob;
  if Length(AChanges) = 0 then
    Exit;
  if FRepo.Root = '' then
  begin
    FGraph.SetChangeCommits(AChanges, nil, '');
    Exit;
  end;
  FChangeJob := TGittanChangeJob.Create(FRepo.Root, AChanges, GraphSearchLimit);
  FChangeJob.OnDone := @ChangeJobDone;
  FChangeJob.Start;
end;

{ The job queues this from inside Execute, so it is freed from the
  message loop with the blame jobs. }
procedure TRepoFrame.ChangeJobDone(Sender: TObject);
var
  Job: TGittanChangeJob;
begin
  Job := TGittanChangeJob(Sender);
  if Job <> FChangeJob then
    Exit;
  FChangeJob := nil;
  FGraph.SetChangeCommits(Job.Changes, Job.Hashes, Job.Error);
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
end;

procedure TRepoFrame.AbandonChangeJob;
begin
  if FChangeJob = nil then
    Exit;
  FChangeJob.Stop(False);
  FBlameZombies.Add(FChangeJob);
  FChangeJob := nil;
end;

{ The graph's rows get the signatures known already, and the rest are
  read on a thread, newest first as the rows are; a job for the rows
  before is given up. }
procedure TRepoFrame.VerifyGraphSignatures;
var
  Hashes, Unknown: TStringArray;
  Known: TGittanSignedCommits;
  i, n: integer;
begin
  AbandonSignJob;
  if FRepo.Root = '' then
    Exit;
  Hashes := FGraph.CommitHashes;
  SetLength(Known, Length(Hashes));
  n := 0;
  for i := 0 to High(Hashes) do
    if FSignCache.Find(Hashes[i], Known[n].Signature) then
    begin
      Known[n].Hash := Hashes[i];
      Inc(n);
    end;
  if n > 0 then
    FGraph.SetSignatures(Known, n);
  Unknown := FSignCache.Unknown(Hashes);
  if Length(Unknown) = 0 then
    Exit;
  FSignJob := TGittanSignJob.Create(FRepo.Root, Unknown, App.Settings.TrustedKeyList);
  FSignApplied := 0;
  FSignJob.OnProgress := @SignJobProgress;
  FSignJob.OnDone := @SignJobDone;
  FSignJob.Start;
end;

procedure TRepoFrame.SignJobProgress(Sender: TObject);
var
  Job: TGittanSignJob;
begin
  Job := TGittanSignJob(Sender);
  if Job <> FSignJob then
    Exit;
  { Only the chunk new since the last call: a graph of 50000 commits
    would otherwise go over the first ones again at every chunk. }
  FSignCache.PutAll(Job.Results, Job.Finished, FSignApplied);
  FGraph.SetSignatures(Job.Results, Job.Finished, FSignApplied);
  FSignApplied := Max(FSignApplied, Job.Finished);
end;

{ The job queues this from inside Execute, so it is freed from the
  message loop with the blame jobs. }
procedure TRepoFrame.SignJobDone(Sender: TObject);
var
  Job: TGittanSignJob;
begin
  Job := TGittanSignJob(Sender);
  if Job <> FSignJob then
    Exit;
  FSignJob := nil;
  FSignCache.PutAll(Job.Results, Job.Finished, FSignApplied);
  FGraph.SetSignatures(Job.Results, Job.Finished, FSignApplied);
  { A chunk git could not read is left out of the cache (its results
    have no hash), so the next look asks again; the reason is said. }
  if Job.Error <> '' then
    StatusNote(Job.Error, True);
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
end;

procedure TRepoFrame.AbandonSignJob;
begin
  if FSignJob = nil then
    Exit;
  FSignJob.Stop(False);
  FBlameZombies.Add(FSignJob);
  FSignJob := nil;
end;

{ The host of the first remote the forge hosts, with the owner and
  the repository there ("slicke/gittan"); '' without a forge. An ssh
  remote's host may be an alias of ~/.ssh/config (github-work), as
  FindForge takes it: the host it names is the one asked. }
function TRepoFrame.TrustHost(out AOwner, ARepo: string): string;
var
  Line, Url, Path, Host, SshConfig: string;
  SshRead: boolean;
  p: integer;
begin
  Result := '';
  AOwner := '';
  ARepo := '';
  if FForge = nil then
    Exit;
  SshConfig := '';
  SshRead := False;
  for Line in FRemoteUrls.Split([#10]) do
  begin
    p := Pos(' ', Line);
    if p = 0 then
      Continue;
    Url := Trim(Copy(Line, p + 1, MaxInt));
    Host := RemoteHost(Url);
    if Host = '' then
      Continue;
    if not TGittanForgeClass(FForge.ClassType).HostsRemote(Host) then
    begin
      if SameText(Copy(Url, 1, 7), 'http://') or SameText(Copy(Url, 1, 8), 'https://') then
        Continue;
      if not SshRead then
      begin
        SshConfig := UserSshConfig;
        SshRead := True;
      end;
      Host := LowerCase(SshHostName(Host, SshConfig));
      if not TGittanForgeClass(FForge.ClassType).HostsRemote(Host) then
        Continue;
    end;
    Path := RemoteRepoPath(Url);
    p := Pos('/', Path);
    if p = 0 then
      Continue;
    AOwner := Copy(Path, 1, p - 1);
    ARepo := Copy(Path, p + 1, MaxInt);
    Exit(Host);
  end;
end;

{ Takes the forge's word for the keys of the commit's author and
  committer (see gittan.trustkeys): the gpg git uses gets the GPG keys
  and the allowed signers file the SSH keys, the one set anywhere, else
  the default one set up globally, as saving an SSH key does. }
procedure TRepoFrame.TrustForgeKeys(const AHash: string);
var
  Host, RepoOwner, RepoName, Allowed, Output, Err: string;
begin
  if (FRepo.Root = '') or (AHash = '') then
    Exit;
  if FTrustJob <> nil then
  begin
    StatusNote(rsTrustBusy);
    Exit;
  end;
  Host := TrustHost(RepoOwner, RepoName);
  if Host = '' then
    Exit;
  Allowed := ReadSigningSetup(FRepo.Root).AllowedSigners;
  if Allowed = '' then
  begin
    Allowed := DefaultAllowedSignersFile;
    RunGitIn(FRepo.Root, ['config', '--global', '--replace-all', 'gpg.ssh.allowedSignersFile',
      Allowed], Output, Err);
  end
  else
    Allowed := AllowedSignersPath(FRepo.Root, Allowed);
  StatusNote(Format(rsTrustAsking, [Host]));
  FTrustJob := TGittanTrustJob.Create(FRepo.Root, Host, RepoOwner, RepoName, AHash,
    GpgProgramFor(FRepo.Root), Allowed, FForge.Cli);
  FTrustJob.OnDone := @TrustJobDone;
  FTrustJob.Start;
end;

procedure TRepoFrame.SignaturesTrusted;
begin
  FSignCache.Clear;
  if FRepo.Root = '' then
    Exit;
  if FGraph.Visible then
    VerifyGraphSignatures;
  if BlameShown then
  begin
    FBlameSignature := CommitSignatureOf(FBlameCommit.Hash);
    FSummary.SetCommit(FBlameCommit, FBlameBody, FBlameSignature);
  end;
end;

{ The keys taken go into the settings, what was found of the signatures
  is forgotten and the rows and the card are checked again. }
procedure TRepoFrame.TrustJobDone(Sender: TObject);
var
  Job: TGittanTrustJob;
  Entry, Users: string;
  i: integer;
begin
  Job := TGittanTrustJob(Sender);
  if Job <> FTrustJob then
    Exit;
  FTrustJob := nil;
  for Entry in Job.Trusted do
    App.Settings.AddTrustedKey(Entry);
  if Length(Job.Trusted) > 0 then
    App.Settings.Save;
  Users := '';
  for i := 0 to High(Job.Users) do
  begin
    if Users <> '' then
      Users := Users + ', ';
    Users := Users + Job.Users[i];
  end;
  if (Length(Job.Trusted) = 0) and (Job.SshAdded = 0) then
  begin
    if Job.Error <> '' then
      StatusNote(Job.Error, True)
    else
      StatusNote(Format(rsTrustNothing, [Job.Host, Users]));
  end
  else
  begin
    { Taken in part: what failed is said with what was taken. }
    if Job.Error <> '' then
      StatusNote(Format(rsTrustDone, [Job.Host, Users, Length(Job.Trusted), Job.SshAdded]) +
        ' ' + Job.Error, True)
    else
      StatusNote(Format(rsTrustDone, [Job.Host, Users, Length(Job.Trusted), Job.SshAdded]));
    { The keys and the allowed signers file are everyone's: every tab
      checks its commits again. }
    for i := 0 to FWindow.FrameCount - 1 do
      FWindow.FrameAt(i).SignaturesTrusted;
  end;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
end;

procedure TRepoFrame.SummaryTrustClick(Sender: TObject);
begin
  if BlameShown then
    TrustForgeKeys(FBlameCommit.Hash);
end;

{ The signature of one commit, for the card: as known, else read now,
  which costs a gpg or ssh-keygen run for a signed commit. }
function TRepoFrame.CommitSignatureOf(const AHash: string): TGittanSignature;
var
  Found: TGittanSignedCommits;
  Error: string;
begin
  Result := Default(TGittanSignature);
  if (AHash = '') or (FRepo.Root = '') or FSignCache.Find(AHash, Result) then
    Exit;
  if CommitSignatures(FRepo.Root, [AHash], nil, Found, Error, App.Settings.TrustedKeyList) and
    (Length(Found) = 1) then
  begin
    Result := Found[0].Signature;
    FSignCache.Put(AHash, Result);
  end;
end;

{ The filter that keeps the commits touching APath: quoted when the path
  has a space, as ParseGraphFilter reads it. }
function PathFilter(const APath: string): string;
begin
  if Pos(' ', APath) > 0 then
    Result := 'path:"' + APath + '"'
  else
    Result := 'path:' + APath;
end;

{ Show History in the file menu: the graph with the commits that touched
  the file, or the folder of the tree. }
procedure TRepoFrame.MenuFileHistoryClick(Sender: TObject);
begin
  if FContextPath <> '' then
    ShowCommitGraph(PathFilter(FContextPath))
  else if FContextFolder <> '' then
    ShowCommitGraph(PathFilter(FContextFolder));
end;

{ Go > File History: the same for the shown file. }
procedure TRepoFrame.MenuGoFileHistoryClick(Sender: TObject);
begin
  if FCurrentPath <> '' then
    ShowCommitGraph(PathFilter(FCurrentPath));
end;

procedure TRepoFrame.MenuCommitGraphClick(Sender: TObject);
begin
  ShowCommitGraph;
end;

{ The summary shows the commit, from any page: its card names it and
  leads back to the working tree. }
procedure TRepoFrame.GraphPick(Sender: TObject; const AHash: string);
begin
  FGraphTrail := FGraph.ShownHashes;
  FGraphTrailFilter := FGraph.FilterText;
  NavGraphPick(FGraphTrailFilter, AHash);
  ShowBlameCommit(AHash);
  ShowSummary;
end;

{ The row of the uncommitted changes: the working tree's summary. }
procedure TRepoFrame.GraphPickChanges(Sender: TObject);
begin
  if FRepo.Base <> '' then
    SetBase('');
  MenuSummaryClick(Sender);
end;

{ Where a list a menu item (or the palette, or its shortcut) drops opens:
  centered at the top of the frame under the title bar, as the command
  palette does, rather than from a part of the status bar far from the
  menu. A point, which TGittanPopupList.Popup centers the list under. }
function TRepoFrame.MenuListAnchor: TRect;
var
  P: TPoint;
begin
  P := ClientToScreen(Point(ClientWidth div 2, FTitleBarHeight + Px(4)));
  Result := Rect(P.X, P.Y, P.X, P.Y);
end;

{ Where Older or Newer leads from the commit shown against its parent:
  the next row of the graph's last pick, older or newer, while the
  commit is one of them; off them (a commit picked from the blame band,
  or the end of the rows) Older goes to the first parent, while there
  is one, and Newer nowhere. Empty for nowhere. }
function TRepoFrame.CommitStepHash(AOlder: boolean): string;
var
  i: integer;
begin
  Result := '';
  if not BlameShown then
    Exit;
  i := TrailIndex(FGraphTrail, FBlameCommit.Hash);
  if (i >= 0) and AOlder and (i < High(FGraphTrail)) then
    Exit(FGraphTrail[i + 1]);
  if (i > 0) and not AOlder then
    Exit(FGraphTrail[i - 1]);
  { CommitRange names the parent unless it is the first commit. }
  if AOlder and ((i < 0) or (i = High(FGraphTrail))) and (Pos('^..', FBlameRange) > 0) then
    Result := FBlameCommit.Hash + '^';
end;

procedure TRepoFrame.GoToCommitStep(AOlder: boolean);
var
  Hash: string;
begin
  Hash := CommitStepHash(AOlder);
  if Hash = '' then
    Exit;
  ShowBlameCommit(Hash);
  ShowSummary;
end;

{ The card's links and the Go menu's items, after every snapshot (the
  base changes through one). }
procedure TRepoFrame.UpdateCommitSteps;
var
  Newer, Older: boolean;
begin
  Newer := CommitStepHash(False) <> '';
  Older := CommitStepHash(True) <> '';
  FSummary.SetCommitSteps(Newer, Older);
  FNewerCommitItem.Enabled := Newer;
  FOlderCommitItem.Enabled := Older;
end;

procedure TRepoFrame.SummaryCommitStep(Sender: TObject; AOlder: boolean);
begin
  GoToCommitStep(AOlder);
end;

procedure TRepoFrame.MenuOlderCommitClick(Sender: TObject);
begin
  GoToCommitStep(True);
end;

procedure TRepoFrame.MenuNewerCommitClick(Sender: TObject);
begin
  GoToCommitStep(False);
end;

{ A click on a commit in the summary of a clean tree shows it against its
  parent, as a pick from the commit graph does. }
procedure TRepoFrame.SummarySelectCommit(Sender: TObject; const AHash: string);
begin
  ShowBlameCommit(AHash);
end;

{ The status bar's parts: the branch drops the branch list up from it,
  as in the summary; the track with the ahead/behind counts drops up
  pull, push, fetch and the commit graph; the transport buttons take
  their step (UpdateStatusTransport); the cross after the base ends the
  comparison; the pull request drops its list;
  the name and the file count go back to the summary; the zoom drops
  its slider; the terminal's
  button shows or hides its panel. }
procedure TRepoFrame.StatusPartClick(Sender: TObject; APart: TGittanStatusPart;
  const AScreenRect: TRect);
begin
  case APart of
    spRepo, spFiles:
      MenuSummaryClick(Sender);
    spBranch:
      SummaryBranchClick(Sender, AScreenRect);
    spBase:
      BaseClick(AScreenRect);
    spBaseClose:
      SetBase('');
    spSync:
      SyncClick(AScreenRect);
    spStash:
      ShowStashList(AScreenRect);
    spNewPull:
      { Not while a push or a commit runs: the old one's list then. }
      if CanCreatePull(FBranch) then
        CreatePull(FBranch)
      else
        PullChipClick(AScreenRect);
    spPull:
      PullChipClick(AScreenRect);
    spUpdate:
      UpdateDialog;
    spZoom:
      ShowZoomBox(AScreenRect);
    spPanel:
      PanelButtonClick;
    spPanelMenu:
      PanelMenuClick(AScreenRect);
    spLeft, spPrimary, spRight:
      StatusStepClick(FStatusSteps[APart], AScreenRect);
  end;
end;

{ Resolve drops down the conflicted files, as the conflict badge did;
  the rest run the menu items and the Commit section's buttons. }
procedure TRepoFrame.StatusStepClick(AStep: TStatusStep; const AScreenRect: TRect);
begin
  case AStep of
    stepFetch: MenuFetchClick(nil);
    stepPull: MenuPullClick(nil);
    stepPush: MenuPushClick(nil);
    stepForcePush: ForcePushAsk;
    stepContinue: ContinueOperationClick;
    stepCommit: CommitButtonClick(nil);
    stepAbort: AbortOperationClick(nil);
    stepSkip: SkipOperationClick(nil);
    stepResolve: ConflictBadgeClick(AScreenRect);
  end;
end;

procedure TRepoFrame.MenuCopyBranchClick(Sender: TObject);
begin
  if FBranch <> '' then
    Clipboard.AsText := FBranch;
end;

procedure TRepoFrame.MenuCopyRepoPathClick(Sender: TObject);
begin
  if FRepo.Root <> '' then
    Clipboard.AsText := FRepo.Root;
end;

procedure TRepoFrame.MenuOpenTerminalClick(Sender: TObject);
begin
  OpenTerminal('');
end;

{ The shell line that runs ACommand in ARoot and keeps the terminal
  open after it, for a terminal's -e. }
function ShellLineIn(const ARoot, ACommand: string): string;
begin
  Result := 'cd ' + gittan.cli.ShellQuote(ARoot) + ' && ' + ACommand + '; exec ${SHELL:-sh}';
end;

{ A terminal in ARoot (the repository's root for OpenTerminal), running
  ACommand there when it is not empty (a command of the repository marked for the terminal, see
  umain.commands.inc). The terminal command from the settings file gets
  the root appended, and the command after it; the platform's terminal
  when none is set. On macOS Terminal is told through osascript to
  cd into the root and run the command; on Windows Windows Terminal
  or cmd.exe runs it with /K, so the window stays; on Linux the first
  terminal found on PATH is started in the root, since every terminal
  starts in its working directory but each names the option
  differently, and given sh -c and the line as arguments of their own:
  after -- for gnome-terminal, whose -e takes one string, -x for
  xfce4-terminal, and -e for the rest (x-terminal-emulator takes -e as
  xterm does, whichever terminal it is). }
procedure TRepoFrame.OpenTerminalIn(const ARoot, ACommand: string);
{$IFDEF HAIKU}
const
  HaikuTerminal = '/boot/system/apps/Terminal';
{$ENDIF}
{$IF not defined(DARWIN) and not defined(WINDOWS) and not defined(HAIKU)}
const
  Terminals: array[0..4] of string = ('x-terminal-emulator', 'gnome-terminal',
    'konsole', 'xfce4-terminal', 'xterm');
var
  T: string;
{$ENDIF}
{$IFDEF DARWIN}
var
  Script: string;
{$ENDIF}
begin
  if ARoot = '' then
    Exit;
  if Trim(App.Settings.TerminalCommand) <> '' then
  begin
    if ACommand = '' then
      RunCommandWith(App.Settings.TerminalCommand, [ARoot])
    else
      RunCommandWith(App.Settings.TerminalCommand, [ARoot, ACommand]);
    Exit;
  end;
  {$IFDEF DARWIN}
  if ACommand = '' then
    RunDetached('open', ['-a', 'Terminal', ARoot])
  else
  begin
    { The line goes into an AppleScript string: its backslashes and
      quotes escaped. }
    Script := 'cd ' + gittan.cli.ShellQuote(ARoot) + ' && ' + ACommand;
    Script := StringReplace(Script, '\', '\\', [rfReplaceAll]);
    Script := StringReplace(Script, '"', '\"', [rfReplaceAll]);
    RunDetached('osascript', ['-e', 'tell application "Terminal" to do script "' +
      Script + '"', '-e', 'tell application "Terminal" to activate']);
  end;
  {$ELSE}
  {$IFDEF WINDOWS}
  if FindDefaultExecutablePath('wt.exe') <> '' then
  begin
    if ACommand = '' then
      RunDetached('wt.exe', ['-d', ARoot])
    else
      { wt starts another tab at a ;, inside quotes too, but for \;. }
      RunDetached('wt.exe', ['-d', ARoot, 'cmd.exe', '/K',
        StringReplace(ACommand, ';', '\;', [rfReplaceAll])]);
  end
  else if ACommand = '' then
    RunDetached('cmd.exe', ['/C', 'start', 'cmd.exe'], ARoot)
  else
    RunDetached('cmd.exe', ['/C', 'start', 'cmd.exe', '/K', ACommand], ARoot);
  {$ELSE}
  {$IFDEF HAIKU}
  { Haiku's own Terminal, which is not on PATH and takes the folder with
    -w and the command after it. }
  if ACommand = '' then
    RunDetached(HaikuTerminal, ['-w', ARoot], ARoot)
  else
    RunDetached(HaikuTerminal, ['-w', ARoot, 'sh', '-c', ShellLineIn(ARoot, ACommand)], ARoot);
  {$ELSE}
  for T in Terminals do
    if FindDefaultExecutablePath(T) <> '' then
    begin
      if ACommand = '' then
        RunDetached(T, [], ARoot)
      else if T = 'gnome-terminal' then
        RunDetached(T, ['--', 'sh', '-c', ShellLineIn(ARoot, ACommand)],
          ARoot)
      else if T = 'xfce4-terminal' then
        RunDetached(T, ['-x', 'sh', '-c', ShellLineIn(ARoot, ACommand)],
          ARoot)
      else
        RunDetached(T, ['-e', 'sh', '-c', ShellLineIn(ARoot, ACommand)],
          ARoot);
      Exit;
    end;
  {$ENDIF}
  {$ENDIF}
  {$ENDIF}
end;

procedure TRepoFrame.OpenTerminal(const ACommand: string);
begin
  OpenTerminalIn(FRepo.Root, ACommand);
end;

{ Tools > Install CLI Command: a gittan command for the terminal that
  starts this executable (see gittan.cli). }
procedure TRepoFrame.MenuInstallCliClick(Sender: TObject);
var
  Msg: string;
begin
  if InstallCli(Application.ExeName, Msg) then
    TellDlg('', Msg, mtInformation)
  else
    TellDlg('', Msg, mtError);
end;

procedure TRepoFrame.MenuUninstallCliClick(Sender: TObject);
var
  Msg: string;
begin
  if UninstallCli(Msg) then
    TellDlg('', Msg, mtInformation)
  else
    TellDlg('', Msg, mtError);
end;

{ Uninstall is offered only while Gittan's own script is installed; the
  menu's OnClick runs as it opens. }
procedure TRepoFrame.ToolsMenuClick(Sender: TObject);
begin
  FUninstallCliItem.Enabled := CliInstalled;
end;

{ ---------------------------------------------------------------------------
  Comparing against another commit
  ---------------------------------------------------------------------------
  View > Compare With lists the branches and tags, then the snapshots of
  the repository; the chosen one becomes the repository's Base, and every
  diff, count and the watcher follow it. The list is rebuilt with the
  repository, from the refs its snapshot read off the main thread. A
  snapshot item carries Tag 1: the base is then compared with WholeTree,
  since the snapshot holds the untracked files. }
procedure TRepoFrame.RebuildCompareMenu;
var
  Refs: TStringList;
  Item: TMenuItem;
  i: integer;

  function AddRef(const ACaption, ARef: string; ASnapshot: boolean): TMenuItem;
  begin
    Result := TMenuItem.Create(FCompareMenu);
    Result.Caption := ACaption;
    Result.Hint := ARef;
    Result.Tag := Ord(ASnapshot);
    Result.RadioItem := True;
    Result.Checked := (ARef = FRepo.Base) and (ASnapshot = FRepo.WholeTree);
    Result.OnClick := @MenuCompareClick;
    FCompareMenu.Add(Result);
  end;

begin
  if FCompareMenu = nil then
    Exit;
  FCompareMenu.Clear;
  AddRef(rsWorkingTree, '', False);
  if FMergeBase <> '' then
    AddRef(Format(rsMergeBase, [FDefaultBranch]), FMergeBase, False);
  Refs := TStringList.Create;
  try
    if FRepo.Root <> '' then
      Refs.AddStrings(FRefs);
    if (FRepo.Base <> '') and not FRepo.WholeTree and (FRepo.Base <> FPullRange) and
      (FRepo.Base <> FStashRange) and (FRepo.Base <> FMergeBase) and
      (Refs.IndexOf(FRepo.Base) < 0) then
      Refs.Insert(0, FRepo.Base);
    if Refs.Count > 0 then
      FCompareMenu.Add(NewLine);
    for i := 0 to Min(Refs.Count, 40) - 1 do
      AddRef(Refs[i], Refs[i], False);
  finally
    Refs.Free;
  end;
  { A range compared through the merge base (a...b) or from end to end
    (a..b), one click to the other. }
  if FRepo.IsRange and not FRepo.WholeTree and (FRepo.Base <> FStashRange) then
  begin
    FCompareMenu.Add(NewLine);
    Item := TMenuItem.Create(FCompareMenu);
    Item.Caption := rsCompareSinceParted;
    Item.Checked := Pos('...', FRepo.Base) > 0;
    Item.OnClick := @MenuCompareDotsClick;
    FCompareMenu.Add(Item);
  end;
  if FSnapshots.Count > 0 then
    FCompareMenu.Add(NewLine);
  for i := 0 to FSnapshots.Count - 1 do
    AddRef(Format(rsSnapshot, [TGittanSnapshots.Caption(FSnapshots[i].Time, Now)]),
      FSnapshots[i].Id, True);
  FCompareMenu.Add(NewLine);
  Item := TMenuItem.Create(FCompareMenu);
  Item.Caption := rsTakeSnapshot;
  Item.ShortCut := ShortCut(VK_N, [ssModifier, ssShift]);
  Item.OnClick := @MenuTakeSnapshotClick;
  FCompareMenu.Add(Item);
  FPullMenu := nil;
  if Assigned(FForge) then
  begin
    FPullMenu := TMenuItem.Create(FCompareMenu);
    FPullMenu.Caption := rsPullRequests;
    FCompareMenu.Add(FPullMenu);
    RebuildPullMenu;
  end;
  Item := TMenuItem.Create(FCompareMenu);
  Item.Caption := rsOtherRef;
  Item.OnClick := @MenuCompareOtherClick;
  FCompareMenu.Add(Item);
  FCompareMenu.Enabled := FRepo.Root <> '';
end;

procedure TRepoFrame.MenuCompareClick(Sender: TObject);
begin
  SetBase(TMenuItem(Sender).Hint, TMenuItem(Sender).Tag = 1);
end;

procedure TRepoFrame.MenuCompareDotsClick(Sender: TObject);
begin
  if FRepo.IsRange then
    SetBase(ToggleRangeDots(FRepo.Base));
end;

{ A commit git can find, or a range (a..b, a...b) of them; nothing
  that starts with a dash, which git would take for an option. }
function TRepoFrame.CheckCompareRef(const AValues: array of string): string;
var
  Ref: string;
begin
  Result := '';
  Ref := Trim(AValues[0]);
  if not FRepo.IsCompareRef(Ref) then
    Result := Format(rsAskNoSuchRef, [Ref]);
end;

procedure TRepoFrame.MenuCompareOtherClick(Sender: TObject);
var
  Ref: string;
begin
  if FRepo.Root = '' then
    Exit;
  Ref := FRepo.Base;
  if not AskText(StringReplace(rsCompareWith, '&', '', []), rsRefPrompt, Ref, @CheckCompareRef,
    rsCompareAction) then
    Exit;
  SetBase(Trim(Ref));
end;

{ ---------------------------------------------------------------------------
  Pull requests
  ---------------------------------------------------------------------------
  The forge is on the network, so the job runs in a thread: once per
  repository and branch, and again on View > Refresh (AForce). A job
  still running for something else is abandoned like a blame job. }
procedure TRepoFrame.StartPullJob(AForce: boolean; AKeep: boolean);
var
  Key: string;
begin
  if not Assigned(FForge) then
    Exit;
  Key := FRepo.Root + #0 + FBranch;
  if (FRepo.Root = '') or (not AForce and (Key = FPullKey)) then
    Exit;
  AbandonPullJob;
  FPullKey := Key;
  if not AKeep then
  begin
    FHasPull := False;
    FPulls := nil;
    FPullError := '';
    FGoneBranches.Clear;
    FSummary.SetUpstreamGone(False);
    FReviewPulls := nil;
    FSummary.SetReviewPulls(nil);
  end;
  FPullJob := FForge.PullJob(FRepo.Root, FBranch, FPullLogin);
  FPullJob.OnDone := @PullJobDone;
  FPullJob.Start;
  if not AKeep then
    RebuildPullMenu;
  UpdatePullPage;
end;

{ A poll waits for a job still running; that job's end sets the timer
  again. }
procedure TRepoFrame.PullTimerTimer(Sender: TObject);
begin
  FPullTimer.Enabled := False;
  if (FRepo.Root = '') or (FPullJob <> nil) then
    Exit;
  StartPullJob(True, True);
end;

procedure TRepoFrame.AbandonPullJob;
begin
  { No job, no poll: the next finished job starts the timer again. }
  FPullTimer.Enabled := False;
  if FPullJob = nil then
    Exit;
  FPullJob.Stop(False);
  FBlameZombies.Add(FPullJob);
  FPullJob := nil;
end;

procedure TRepoFrame.PullJobDone(Sender: TObject);
var
  Job: TGittanPullRequestJob;
begin
  Job := TGittanPullRequestJob(Sender);
  if Job <> FPullJob then
    Exit;
  FPullJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  FHasPull := Job.HasPull;
  FPull := Job.Pull;
  FPulls := Job.Pulls;
  FPullError := Job.Error;
  FGoneBranches.Assign(Job.GoneBranches);
  FSummary.SetUpstreamGone(FGoneBranches.IndexOf(FBranch) >= 0);
  FReviewPulls := Job.ReviewPulls;
  FPullLogin := Job.Login;
  FSummary.SetReviewPulls(FReviewPulls);
  UpdateStatus;
  RebuildPullMenu;
  UpdatePullPage;
  FollowChecks;
  { The review comments follow at the same pace. }
  StartReviewJob(True);
  { Ask again later, more often while checks run; not when gh failed
    (no GitHub remote, not logged in), which a refresh retries. }
  if FPullError = '' then
  begin
    if FHasPull and (FPull.ChecksPending > 0) then
      FPullTimer.Interval := PullPollPending
    else
      FPullTimer.Interval := PullPollIdle;
    FPullTimer.Enabled := True;
  end;
end;

{ Compare With > Pull Requests: one radio item per open pull request,
  the one compared against checked; a note while the job runs, when
  there are none, or when gh failed. }
procedure TRepoFrame.RebuildPullMenu;
var
  Item: TMenuItem;
  i: integer;
  Note: string;
begin
  if FPullMenu = nil then
    Exit;
  FPullMenu.Clear;
  if FPullJob <> nil then
    Note := rsPullLoading
  else if FPullError <> '' then
    Note := FPullError
  else if Length(FPulls) = 0 then
    Note := rsNoPulls
  else
    Note := '';
  if Note <> '' then
  begin
    Item := TMenuItem.Create(FPullMenu);
    Item.Caption := Note;
    Item.Enabled := False;
    FPullMenu.Add(Item);
    Exit;
  end;
  for i := 0 to High(FPulls) do
  begin
    Item := TMenuItem.Create(FPullMenu);
    if FPulls[i].IsDraft then
      Item.Caption := Format(rsPullDraftItem, [FPulls[i].Number, FPulls[i].Title])
    else
      Item.Caption := Format(rsPullItem, [FPulls[i].Number, FPulls[i].Title]);
    Item.Hint := FPulls[i].Url;
    Item.Tag := i;
    Item.RadioItem := True;
    Item.Checked := (FPullRange <> '') and (FRepo.Base = FPullRange) and
      (FPulls[i].Number = FPullNumber);
    Item.OnClick := @MenuComparePullClick;
    FPullMenu.Add(Item);
  end;
end;

{ Fetches the pull request's head into a ref of Gittan's own, and its
  base branch, and compares the two with the three-dot range, as GitHub
  shows a pull request: what the branch adds since it left the base. }
procedure TRepoFrame.MenuComparePullClick(Sender: TObject);
var
  i: integer;
begin
  i := TMenuItem(Sender).Tag;
  if (FRepo.Root = '') or (i < 0) or (i > High(FPulls)) then
    Exit;
  ComparePull(FPulls[i]);
end;

{ Fetches APull and compares with it: the range from where it left its
  base to its head, what GitHub shows as its changes. The fetch is a
  remote job (umain.remote.inc), so the window goes on while it runs;
  PullFetchDone compares. Not while another remote job or a commit
  runs. }
procedure TRepoFrame.ComparePull(const APull: TGittanPullRequest);
begin
  if FRepo.Root = '' then
    Exit;
  AbandonReviewedJob;
  StartPullFetch(APull, '');
end;

{ AReviewed is the commit to tell what is new since, '' for the whole
  pull request; ABaseMoved that its base branch is another since. }
procedure TRepoFrame.StartPullFetch(const APull: TGittanPullRequest; const AReviewed: string;
  ABaseMoved: boolean);
begin
  if (FRepo.Root = '') or not Assigned(FForge) or (FRemoteJob <> nil) or
    (FCommitJob <> nil) or FComposing then
    Exit;
  { It would fight the background fetch over the remote's refs too. }
  if FAutoFetchJob <> nil then
  begin
    if FPendingRemote then
    begin
      FStatus.ShowBusy(rsAlreadyWaiting, HintFetch);
      Exit;
    end;
    FPendingRemote := True;
    FPendingKind := rkFetchPull;
    FPendingPull := APull;
    FPendingReviewed := AReviewed;
    FPendingBaseMoved := ABaseMoved;
    FPendingCompare := CompareKey;
    FStatus.ShowBusy(rsWaitingForFetch, HintFetch);
    Exit;
  end;
  FNoticeHook := False;
  FRemoteHead := '';
  FRemoteAhead := FAhead;
  FComparedPull := APull;
  FFetchCompare := CompareKey;
  FRemoteJob := TGittanRemoteJob.Create(FRepo.Root, rkFetchPull, pmAuto,
    IntToStr(APull.Number), FRepo.RemoteFor(APull.Repo));
  FRemoteJob.Branch := APull.BaseRef;
  FRemoteJob.PullRef := FForge.PullRef(APull.Number);
  FRemoteJob.Reviewed := AReviewed;
  FRemoteJob.BaseMoved := ABaseMoved;
  FRemoteJob.OnDone := @RemoteJobDone;
  FRemoteJob.OnOutput := @RemoteJobOutput;
  HoldWatcher;
  FRemoteJob.Start;
  FStatus.ShowBusy(Format(rsFetchingPull, [APull.Number]), HintFetch);
  FNoticeTimer.Enabled := True;
  UpdateRemoteItems;
  UpdateCommitState;
end;

procedure TRepoFrame.PullFetchDone(AJob: TGittanRemoteJob);
var
  Asked: boolean;
begin
  if not AJob.Ok then
  begin
    FRetryPull := FComparedPull;
    FRetryReviewed := AJob.Reviewed;
    FRetryBaseMoved := AJob.BaseMoved;
    ShowRemoteFailure(AJob, False);
    Exit;
  end;
  { Something else was picked to compare with while it ran. }
  if FFetchCompare <> CompareKey then
    Exit;
  if (AJob.Reviewed <> '') and (AJob.Since = psNothing) then
  begin
    BannerInfo(Format(rsSinceNothing, [StrToIntDef(AJob.Arg, 0)]), rsSinceNothingDetail);
    Exit;
  end;
  FPullNumber := StrToIntDef(AJob.Arg, 0);
  FPullSince := AJob.Since in [psRange, psWithBase];
  if FPullSince then
    FPullRange := AJob.SinceRange
  else
    FPullRange := AJob.BaseRef + '...' + AJob.HeadRef;
  { A lookup asked for since this fetch began is newer than it. }
  Asked := ((FReviewedJob <> nil) and not FReviewedQuiet or (FSinceReviewed <> '')) and
    (FReviewedBase = CompareKey);
  SetBase(FPullRange);
  if Asked then
    FReviewedBase := CompareKey
  else if AJob.Reviewed = '' then
    OfferSince
  else if (AJob.Since = psFailed) and (AJob.SinceError <> '') then
    BannerError(rsSinceFailed, rsSinceGoneDetail + LineEnding + AJob.SinceError)
  else if AJob.Since = psFailed then
    BannerInfo(Format(rsSinceGone, [ForgeName]), rsSinceGoneDetail)
  else if (AJob.Since = psWithBase) and AJob.BaseMoved and GitHasMergeTree then
    BannerInfo(rsSinceBaseMoved, rsSinceBaseMovedDetail)
  else if AJob.Since = psWithBase then
    BannerInfo(rsSinceWithBase, rsSinceWithBaseDetail);
  { Beside what is said of the base. }
  if not Asked and (Length(AJob.SinceConflicts) > 0) then
    BannerInfo(rsSinceConflicts, string.Join(LineEnding, AJob.SinceConflicts));
end;

{ The rows of the list a click on the status bar's pull request drops
  down. }
const
  paCompare = 1;
  paWorkingTree = 2;
  paOpen = 3;
  paCopy = 4;
  paList = 5;
  paSince = 6;
  paChecks = 7;
  { The actions on the forge, paAct + Ord(TGittanPullAction). }
  paAct = 10;

{ A click on the status bar's pull request: compare with it, which
  shows its changes as GitHub does and its review comments where they
  were made (with how many are open), back to the working tree, or open
  it on GitHub. }
procedure TRepoFrame.PullChipClick(const AScreenRect: TRect);
var
  Comparing: boolean;
  Detail: string;
  Open: integer;

  procedure AddAction(AAction: integer; const ACaption, ADetail: string;
    AChecked: boolean = False);
  begin
    FPullPopup.Add(ACaption, ADetail, AChecked, AAction);
  end;

begin
  if not FHasPull or (FRepo.Root = '') then
    Exit;
  Comparing := (FPullRange <> '') and (FRepo.Base = FPullRange) and FRepo.IsRange and
    (FPullNumber = FPull.Number);
  Detail := '';
  if FShowComments and (FThreadsNumber = FPull.Number) then
  begin
    Open := OpenThreads(FThreads);
    if Open = 1 then
      Detail := rsReviewOpenOne
    else if Open > 1 then
      Detail := Format(rsReviewOpen, [Open]);
  end;
  FPullPopup.Clear;
  FPullPopup.AddHeader(Format(rsPullHintTitle, [FPull.Number, FPull.Title]));
  AddAction(paCompare, rsComparePull, Detail, Comparing and not FPullSince);
  if pfSince in PullOffers(FPull) then
    AddAction(paSince, rsComparePullSince, '', Comparing and FPullSince);
  AddAction(paWorkingTree, rsCompareWorkingTree, '', (FRepo.Base = '') and
    not FRepo.WholeTree);
  if pfChecks in PullOffers(FPull) then
    AddAction(paChecks, rsShowChecks, '');
  if FPull.Url <> '' then
  begin
    AddAction(paOpen, Format(rsOpenPullOnForge, [ForgeName]), '');
    AddAction(paCopy, rsCopyPullLink, '');
  end;
  AddAction(paList, rsAllPulls, '');
  { Review it, merge it, while it is open and the forge acts. }
  if CanPullAction(FPull, plComment) then
  begin
    FPullPopup.AddHeader(rsPullReviewHeader);
    { One's own has Comment alone. }
    if CanPullAction(FPull, plApprove) then
      AddAction(paAct + Ord(plApprove), rsPullApprove, '');
    if CanPullAction(FPull, plRequestChanges) then
      AddAction(paAct + Ord(plRequestChanges), rsPullRequestChanges, '');
    AddAction(paAct + Ord(plComment), rsPullComment, '');
  end;
  if CanPullAction(FPull, plMerge) then
  begin
    FPullPopup.AddHeader(rsPullMergeHeader);
    AddAction(paAct + Ord(plMerge), rsPullMerge, '');
    AddAction(paAct + Ord(plSquash), rsPullSquash, '');
    AddAction(paAct + Ord(plRebaseMerge), rsPullRebaseMerge, '');
  end
  else if CanPullAction(FPull, plReady) then
  begin
    FPullPopup.AddHeader('');
    AddAction(paAct + Ord(plReady), rsPullReady, '');
  end;
  FPullPopup.Popup(AScreenRect);
end;

procedure TRepoFrame.PullPopupPick(Sender: TObject; AIndex: integer);
var
  Picked: PtrInt;
begin
  Picked := FPullPopup.TagOf(AIndex);
  if (Picked < 0) or not FHasPull then
    Exit;
  case Picked of
    paCompare:
      if not ((FPullRange <> '') and (FRepo.Base = FPullRange) and
        (FPullNumber = FPull.Number) and not FPullSince) then
        ComparePull(FPull);
    paSince: ComparePullSince(FPull);
    paChecks: ShowChecks(FPull);
    paWorkingTree: SetBase('');
    paOpen: MenuOpenPullClick(Sender);
    paCopy: MenuCopyPullUrlClick(Sender);
    paList: ShowPulls;
    else
      if (Picked >= paAct) and (Picked <= paAct + Ord(High(TGittanPullAction))) then
        StartPullAction(FPull, TGittanPullAction(Picked - paAct));
  end;
end;

procedure TRepoFrame.StatusPopupPopup(Sender: TObject);
begin
  FOpenPullItem.Enabled := FHasPull and (FPull.Url <> '');
  FCopyPullItem.Enabled := FHasPull and (FPull.Url <> '');
  FNewPullPopItem.Enabled := CanCreatePull(FBranch);
end;

procedure TRepoFrame.MenuOpenPullClick(Sender: TObject);
begin
  if FHasPull and (FPull.Url <> '') then
    OpenURL(FPull.Url);
end;

function TRepoFrame.PullChecks(const APull: TGittanPullRequest; out ACount: integer): TGittanStatusTone;
begin
  ACount := 0;
  if APull.ChecksFailed > 0 then
  begin
    ACount := APull.ChecksFailed;
    Result := stBad;
  end
  else if APull.ChecksPending > 0 then
  begin
    ACount := APull.ChecksPending;
    Result := stWarn;
  end
  else if APull.ChecksPassed > 0 then
    Result := stGood
  else
    Result := stNormal;
end;

{ One line per outcome of the checks, as gh counts them for the status
  line (a skipped one passed), worst first, each with its icon. }
function TRepoFrame.PullHint(const APull: TGittanPullRequest): string;

  procedure AddChecks(ACount: integer; const AIcon, AOne, AMany: string);
  begin
    if ACount = 1 then
      Result := Result + LineEnding + AIcon + ' ' + AOne
    else if ACount > 1 then
      Result := Result + LineEnding + AIcon + ' ' + Format(AMany, [ACount]);
  end;

begin
  Result := Format(rsPullHintTitle, [APull.Number, APull.Title]);
  AddChecks(APull.ChecksFailed, HintFailed, rsPullHintFailedOne, rsPullHintFailed);
  AddChecks(APull.ChecksPending, HintPending, rsPullHintPendingOne, rsPullHintPending);
  AddChecks(APull.ChecksPassed, HintPassed, rsPullHintPassedOne, rsPullHintPassed);
  Result := Result + ReviewHint(APull.Number);
  Result := Result + LineEnding + HintLink + ' ' + Format(rsPullHintOpen, [ForgeName]);
end;

procedure TRepoFrame.MenuCopyPullUrlClick(Sender: TObject);
begin
  if FHasPull and (FPull.Url <> '') then
    Clipboard.AsText := FPull.Url;
end;

{ ---------------------------------------------------------------------------
  Snapshots
  ---------------------------------------------------------------------------
  Compare With > Take Snapshot (Cmd+Shift+N) records the work tree as it
  is, untracked files included, as a commit no branch points at
  (TGittanRepo.TakeSnapshot) and compares against it, so the views show
  only what changes from here on: what one wants while someone or
  something else is editing the tree. The snapshots of a repository are
  kept in a file in the cache folder, named by a hash of the root like
  the symbol index, newest first; LoadSnapshots drops the ones git has
  pruned since. A failed snapshot is noted in the summary. }
procedure TRepoFrame.MenuTakeSnapshotClick(Sender: TObject);
var
  Id: string;
begin
  if FRepo.Root = '' then
    Exit;
  if not FRepo.TakeSnapshot(Id) then
  begin
    FSummary.Notice := Format(rsSnapshotFailed, [FRepo.Error]);
    ShowSummary;
    Exit;
  end;
  FSnapshots.Add(Id, Now);
  SaveSnapshots;
  SetBase(Id, True);
end;

function TRepoFrame.SnapshotsFileName: string;
begin
  Result := IndexCacheDir + MD5Print(MD5String(FRepo.Root)) + '.snapshots';
end;

procedure TRepoFrame.LoadSnapshots;
var
  i, Count: integer;
begin
  FSnapshots.Load(SnapshotsFileName);
  Count := FSnapshots.Count;
  for i := FSnapshots.Count - 1 downto 0 do
    if not FRepo.HasCommit(FSnapshots[i].Id) then
      FSnapshots.Delete(i);
  if FSnapshots.Count <> Count then
    SaveSnapshots;
end;

procedure TRepoFrame.SaveSnapshots;
begin
  try
    FSnapshots.Save(SnapshotsFileName);
  except
    { The cache folder cannot be written; the list lives for the session. }
  end;
end;

{ What the work tree is compared against, for the summary, the status
  bar and the repository diff: "vs base", or the range itself, which
  says both sides; '' against HEAD. }
function TRepoFrame.BaseLabel: string;
var
  i: integer;
begin
  if FRepo.Base = '' then
    Result := ''
  else if (FRepo.Base = FBlameRange) and FRepo.IsRange then
    Result := Format(rsVsBase, [Format(rsCommit,
      [Copy(FRepo.Base, Pos('..', FRepo.Base) + 2, 7)])])
  else if (FRepo.Base = FPullRange) and FRepo.IsRange and FPullSince then
    Result := Format(rsVsPullSince, [FPullNumber])
  else if (FRepo.Base = FPullRange) and FRepo.IsRange then
    Result := Format(rsVsBase, [Format(rsVsPull, [FPullNumber])])
  else if (FRepo.Base = FStashRange) and (StashOfBase >= 0) then
    Result := Format(rsVsBase, [Format(rsVsStash, [StashLabel(FStashes[StashOfBase])])])
  else if (FRepo.Base = FStashRange) and FRepo.IsRange then
    Result := Format(rsVsBase, [Format(rsVsStash, [Copy(FStashRangeId, 1, 7)])])
  else if FRepo.IsRange and (Pos('...', FRepo.Base) > 0) then
    { "main...feature" reads as what feature changed since main. }
    Result := Format(rsVsSince, [Copy(FRepo.Base, Pos('...', FRepo.Base) + 3, MaxInt),
      Copy(FRepo.Base, 1, Pos('...', FRepo.Base) - 1)])
  else if FRepo.IsRange then
    Result := FRepo.Base
  else if FRepo.WholeTree then
  begin
    i := FSnapshots.IndexOf(FRepo.Base);
    if i >= 0 then
      Result := Format(rsVsBase, [Format(rsVsSnapshot,
        [TGittanSnapshots.Caption(FSnapshots[i].Time, Now)])])
    else
      Result := Format(rsVsBase, [Copy(FRepo.Base, 1, 7)]);
  end
  else if FRepo.Base = FMergeBase then
    Result := Format(rsVsBase, [Format(rsVsMergeBase, [FDefaultBranch])])
  else
    Result := Format(rsVsBase, [FRepo.Base]);
end;

{ A base git cannot resolve is reported in the summary and the previous
  one is kept. ASnapshot compares the whole tree, see TakeSnapshot. }
procedure TRepoFrame.SetBase(const ARef: string; ASnapshot: boolean);
var
  Prev: string;
  PrevSnapshot: boolean;
  OldCards: TGittanReviewThreads;
begin
  if (FRepo.Root = '') or ((ARef = FRepo.Base) and (ASnapshot = FRepo.WholeTree)) then
    Exit;
  Prev := FRepo.Base;
  PrevSnapshot := FRepo.WholeTree;
  { Before the refresh, so a card a repo.changed listener adds in it for
    the new Base stays. }
  OldCards := ExtDropOldSideCards;
  StopWatcher;
  try
    if ARef <> FBlameRange then
      FBlameRange := '';
    FRepo.Base := ARef;
    FRepo.WholeTree := ASnapshot;
    FLoadError := '';
    RefreshRepository;
    if FLoadError <> '' then
    begin
      FRepo.Base := Prev;
      FRepo.WholeTree := PrevSnapshot;
      FBlameRange := '';
      RefreshRepository;
      ExtRestoreCards(OldCards);
      FSummary.Notice := FLoadError;
      ShowSummary;
    end;
  finally
    StartWatcher;
  end;
  { Comparing with a pull request shows its comments. }
  StartReviewJob(False);
end;
