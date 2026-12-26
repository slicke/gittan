{ ---------------------------------------------------------------------------
  Markdown preview
  ---------------------------------------------------------------------------
  Included by umain.pp. With View > Preview on, a Markdown, HTML or SVG
  file in the change view or opened by itself gets FMdPreview right of
  the editor, behind FMdSplitter, at FMdRatio of the panel's width. The
  change view previews the new side (the diff lines that are not
  deleted ones), an SVG both sides, before over after, a page with its
  changes from the old side marked; a file opened to edits its text as
  it is typed, a pause of MdPreviewPause after the last key. ShowEditor
  brings the preview up to date; the views that hide the editor hide it
  too.

  The file header's Preview toggle switches the same setting for these
  files, and View > Translations for a .po file, the other way of
  showing a file the app has. }

{ The full path of the file the editor shows that the preview draws, ''
  when it shows none. }
function TRepoFrame.MarkdownPreviewPath: string;
begin
  Result := '';
  case FView of
    gvChanges:
      if FCurrentPath <> '' then
        Result := IncludeTrailingPathDelimiter(FRepo.Root) +
          SetDirSeparators(FCurrentPath);
    gvFile:
      Result := Edit.FileName;
  end;
  if not IsPreviewPath(Result) then
    Result := '';
end;

procedure TRepoFrame.UpdateMarkdownPreview;
var
  Path, Md, Old: string;
  i: integer;
begin
  Path := '';
  if FMdPreviewOn and Edit.Visible then
    Path := MarkdownPreviewPath;
  if Path = '' then
  begin
    HideMarkdownPreview;
    Exit;
  end;
  Old := '';
  if FView = gvChanges then
  begin
    Md := '';
    for i := 0 to FChangeLines.Count - 1 do
      if FChangeLines[i] <> '' then
      begin
        if FChangeLines[i][1] <> '-' then
          Md := Md + Copy(FChangeLines[i], 2, MaxInt) + LineEnding;
        if FChangeLines[i][1] <> '+' then
          Old := Old + Copy(FChangeLines[i], 2, MaxInt) + LineEnding;
      end;
  end
  else
    Md := UTF8Encode(Edit.Text);
  FMdPreview.SetFontSize(EditorFontSize(Edit));
  if not FMdPreview.Visible then
  begin
    FMdPreview.Width := Round(EditorPanel.ClientWidth * FMdRatio);
    FMdPreview.Visible := True;
    FMdSplitter.Visible := True;
    { Left of the page, where alRight places the later of the two. }
    FMdSplitter.Left := FMdPreview.Left - 1;
    { The old side's share is of what is left. }
    ApplyLayout;
  end;
  BeforeWebPage(FMdPreview, Path);
  FMdPreview.Root := FRepo.Root;
  if FView = gvChanges then
    FMdPreview.ShowChange(Path, Old, Md)
  else
    FMdPreview.ShowFile(Path, Md);
  AfterWebPage(FMdPreview, Path);
end;

procedure TRepoFrame.HideMarkdownPreview;
begin
  FMdTimer.Enabled := False;
  if not FMdPreview.Visible then
    Exit;
  FMdPreview.Visible := False;
  FMdSplitter.Visible := False;
  FMdPreview.Clear;
  if Edit.Visible then
    ApplyLayout;
end;

procedure TRepoFrame.MenuMarkdownPreviewClick(Sender: TObject);
begin
  FMdPreviewOn := not FMdPreviewOn;
  FMdPreviewItem.Checked := FMdPreviewOn;
  UpdateMarkdownPreview;
  UpdatePreviewToggle;
end;

{ The file the header's toggle is for: a .po file in the change view
  without conflicts or in the translation view, or a file the preview
  draws; '' for none. }
function TRepoFrame.PreviewTogglePath: string;
begin
  Result := '';
  case FView of
    gvChanges, gvFile:
      begin
        if FView = gvChanges then
          Result := FCurrentPath
        else
          Result := Edit.FileName;
        if IsPoPath(Result) and (FConflictRoles = nil) then
          Exit;
      end;
    gvTranslation:
      if FCurrentPath <> '' then
        Exit(FCurrentPath)
      else
        Exit(FTranslationFile);
  end;
  if not IsPreviewPath(Result) then
    Result := '';
end;

procedure TRepoFrame.UpdatePreviewToggle;
var
  Path: string;
begin
  Path := PreviewTogglePath;
  if Path = '' then
    FHeader.SetToggle('', '', False)
  else if IsPoPath(Path) then
    FHeader.SetToggle(rsPreviewToggle, Format(rsTranslationsHint,
      [ShortCutToText(FTranslationsItem.ShortCut)]), FTranslations)
  else
    FHeader.SetToggle(rsPreviewToggle, Format(rsPreviewHint,
      [ShortCutToText(FMdPreviewItem.ShortCut)]), FMdPreviewOn);
end;

{ The header's toggle does what its menu item does. }
procedure TRepoFrame.HeaderToggle(Sender: TObject);
begin
  if IsPoPath(PreviewTogglePath) then
    MenuTranslationsClick(Sender)
  else
    MenuMarkdownPreviewClick(Sender);
end;

procedure TRepoFrame.MdSplitterMoved(Sender: TObject);
begin
  if EditorPanel.ClientWidth > 0 then
    FMdRatio := FMdPreview.Width / EditorPanel.ClientWidth;
  if FEditOld.Visible then
    FEditOld.Width := Round(SidesWidth * FSideRatio);
end;

{ An edit of the file shown is previewed once typing pauses. }
procedure TRepoFrame.EditChange(Sender: TObject);
begin
  if FMdPreview.Visible and (FView = gvFile) then
  begin
    FMdTimer.Enabled := False;
    FMdTimer.Enabled := True;
  end;
end;

procedure TRepoFrame.MdTimerTimer(Sender: TObject);
begin
  FMdTimer.Enabled := False;
  UpdateMarkdownPreview;
end;

{ A link in the preview to a file of the repository shows it as the tree
  would; any other local file is opened by itself. }
procedure TRepoFrame.MdPreviewOpenFile(Sender: TObject; const AFileName: string);
var
  Root: string;
begin
  Root := IncludeTrailingPathDelimiter(FRepo.Root);
  if (FRepo.Root <> '') and (Copy(AFileName, 1, Length(Root)) = Root) then
    ShowRepoFile(StringReplace(Copy(AFileName, Length(Root) + 1, MaxInt),
      PathDelim, '/', [rfReplaceAll]))
  else
    OpenFile(AFileName);
end;

{ ---------------------------------------------------------------------------
  The README on Home
  ---------------------------------------------------------------------------
  While the summary has nothing to tell but that the tree is clean, the
  repository's README stands under it (FReadme), scrolled by itself in
  what the box has left, so the box does not have to. The page stays
  loaded while it is hidden and keeps where it was scrolled to. }

{ Shows the README, or takes it away: the summary has something to list,
  another page has the box, the setting is off or there is none. Only
  Home reads the file; ShowSummary calls this again. }
procedure TRepoFrame.UpdateHomeReadme;
const
  { Laid out on the main thread. }
  MaxReadme = 512 * 1024;
  Bom = #$EF#$BB#$BF;
var
  Path: string;
  Bytes: RawByteString;
begin
  if (FView <> gvSummary) and not FReadme.Visible then
    Exit;
  Path := '';
  if (FView = gvSummary) and FSummary.Visible and App.Settings.HomeReadme and
    FSummary.RoomForReadme then
    Path := FindReadme(FRepo.Root);
  if Path <> '' then
  begin
    Path := IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(Path);
    if not ReadPlainFileBytes(Path, MaxReadme, Bytes) then
      Bytes := '';
    if Copy(Bytes, 1, Length(Bom)) = Bom then
      Delete(Bytes, 1, Length(Bom));
    { Neither an empty one nor UTF-16. }
    if (Trim(Bytes) = '') or (Pos(#0, Bytes) > 0) then
      Path := '';
  end;
  if Path <> '' then
  begin
    BeforeWebPage(FReadme, Path);
    FReadme.Root := FRepo.Root;
    FReadme.SetFontSize(EditorFontSize(Edit));
    FReadme.ShowFile(Path, Bytes);
    AfterWebPage(FReadme, Path);
  end;
  FReadme.Visible := Path <> '';
  FSummary.MakeRoom := FReadme.Visible;
  LayoutHome;
end;

{ The summary fills the box, or is as high as its content with the README
  in the rest, which is never too low to read: the box scrolls then. }
procedure TRepoFrame.LayoutHome;
const
  MinReadme = 240;
begin
  if not FReadme.Visible then
  begin
    FSummary.FitHeight(FSummaryBox.ClientHeight);
    Exit;
  end;
  FSummary.FitHeight(0);
  FReadme.Top := FSummary.Top + FSummary.Height;
  FReadme.Height := Max(Scale96ToForm(MinReadme), FSummaryBox.ClientHeight - FSummary.Height);
end;

{ The summary's height follows its content, as a row that comes or goes. }
procedure TRepoFrame.SummaryResize(Sender: TObject);
begin
  if FReadme.Visible then
    LayoutHome;
end;

{ ---------------------------------------------------------------------------
  Images from the web
  ---------------------------------------------------------------------------
  A page of a repository names servers its author picked, which learn the
  user's address and that the page was opened. So nothing is fetched
  until the user has said yes for the repository, once: a banner asks as
  a page with such images shows, and Repository > Allow Web Content
  changes the answer (App.Settings.WebContentOf, in state.json). }

{ What the answer for the file APath is kept for: the repository it is
  in, else its folder, as a file opened by itself. }
function TRepoFrame.WebScope(const APath: string): string;
begin
  if LiesInFolder(FRepo.Root, APath) then
    Result := FRepo.Root
  else
    Result := ExtractFileDir(APath);
end;

{ Before APage loads the file APath: another file than the one it shows
  starts without the web, since the answer for it may be another, and
  the page shown is not to be read again under it. }
procedure TRepoFrame.BeforeWebPage(APage: TGittanMarkdownPreview; const APath: string);
begin
  if APage.FileName <> APath then
    APage.FetchImages := False;
end;

{ After it: with a yes the images are fetched, without an answer the
  banner asks, once per opened repository. An earlier question goes, as
  its Allow would answer this one. }
procedure TRepoFrame.AfterWebPage(APage: TGittanMarkdownPreview; const APath: string);
const
  MaxNamed = 3;
var
  Scope, Names, Title: string;
  Hosts: TStringArray;
  Answer: TGittanWebAnswer;
begin
  Scope := WebScope(APath);
  Answer := App.Settings.WebContentOf(Scope);
  APage.FetchImages := Answer = waAllowed;
  if (Answer <> waNone) or (FWebOffered.IndexOf(Scope) >= 0) then
    Exit;
  Hosts := APage.WebHosts;
  if Length(Hosts) = 0 then
    Exit;
  Names := string.Join(', ', Copy(Hosts, 0, MaxNamed));
  if Length(Hosts) > MaxNamed then
    Names := Format(rsWebAskMore, [Names, Length(Hosts) - MaxNamed]);
  Title := rsWebAsk;
  if Scope <> FRepo.Root then
    Title := rsWebAskFile;
  FWebOffered.Add(Scope);
  FBanner.CloseAction(@WebAllowClick);
  FWebAsked := Scope;
  FBanner.AddChoice(Title, Names, rsWebAllow, @WebAllowClick, rsWebDeny, @WebDenyClick);
end;

{ Keeps the answer, which is every tab's: another may show a file of the
  same folder. AScope is no const, as FWebAsked, which it may be, is
  emptied on the way. }
procedure TRepoFrame.AnswerWeb(AScope: string; AAnswer: TGittanWebAnswer);
var
  i: integer;
begin
  if AScope = '' then
    Exit;
  App.Settings.SetWebContent(AScope, AAnswer);
  App.Settings.Save;
  for i := 0 to FWindow.FrameCount - 1 do
    FWindow.FrameAt(i).WebAnswered(AScope);
end;

{ Draws the pages the answer for AScope is about with the images or
  without, also hidden ones, which would go on fetching. }
procedure TRepoFrame.WebAnswered(const AScope: string);
begin
  if AScope = FWebAsked then
  begin
    FBanner.CloseAction(@WebAllowClick);
    FWebAsked := '';
  end;
  if (FReadme.FileName <> '') and (WebScope(FReadme.FileName) = AScope) then
    AfterWebPage(FReadme, FReadme.FileName);
  if (FMdPreview.FileName <> '') and (WebScope(FMdPreview.FileName) = AScope) then
    AfterWebPage(FMdPreview, FMdPreview.FileName);
  UpdateWebItem;
end;

procedure TRepoFrame.WebAllowClick(Sender: TObject);
begin
  AnswerWeb(FWebAsked, waAllowed);
end;

procedure TRepoFrame.WebDenyClick(Sender: TObject);
begin
  AnswerWeb(FWebAsked, waDenied);
end;

procedure TRepoFrame.MenuWebContentClick(Sender: TObject);
begin
  if App.Settings.WebContentOf(FRepo.Root) = waAllowed then
    AnswerWeb(FRepo.Root, waDenied)
  else
    AnswerWeb(FRepo.Root, waAllowed);
end;

procedure TRepoFrame.UpdateWebItem;
begin
  FWebItem.Enabled := FRepo.Root <> '';
  FWebItem.Checked := App.Settings.WebContentOf(FRepo.Root) = waAllowed;
end;
