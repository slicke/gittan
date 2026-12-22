{ ---------------------------------------------------------------------------
  The Files page
  ---------------------------------------------------------------------------
  The tree of a commit as it was (gittan.filespage), one folder at a
  time, in the box: the sidebar's Files row and View > Files (Cmd+5)
  show HEAD's, and follow HEAD as commits are made; Browse Files... in
  the commit menu, the tag menu and the reflog's menu (BrowseCommit)
  shows that commit's, which stays until the row is picked again. The
  folders are read with TGittanRepo.TreeEntries as they are opened. A
  click on a file (or a link) shows it read-only in the editor under
  its lexer, an image in the image view, a binary file in the binary
  view (ShowBlob; the view gvBlob, the Files row still marked), the
  header naming the commit at its right, with Open, which writes it
  to a folder of the temporary directory named after the commit and
  opens it in the desktop's application for it, and Save As... as its
  pills. A submodule's row shows the submodule's page when it is one
  of the work tree's. See spec/files-page.md. }

procedure TRepoFrame.SetupFilesPage;
begin
  FFilesPage := TGittanFilesPage.Create(Self);
  FFilesPage.Parent := FSummaryBox;
  FFilesPage.Visible := False;
  FFilesPage.Zoom := ListZoom;
  FFilesPage.OnRead := @FilesPageRead;
  FFilesPage.OnOpen := @FilesPageOpen;
  FFilesPage.OnFolderChange := @FilesPageFolderChange;
  FFilesPage.OnWantLast := @FilesPageWantLast;
  FFilesPage.OnContext := @FilesPageContext;
  FFilesPopup := TPopupMenu.Create(Self);
  FFilesPopup.Items.Add(NewFilesItem(rsFilesOpen, @MenuFilesOpenClick));
  FFilesPopup.Items.Add(NewFilesItem(rsFileHistoryItem, @MenuFileHistoryClick));
  FFilesSaveItem := NewFilesItem(rsFilesSaveAs, @MenuFilesSaveClick);
  FFilesPopup.Items.Add(FFilesSaveItem);
  FFilesPopup.Items.Add(NewFilesItem('-', nil));
  FFilesPopup.Items.Add(NewFilesItem(rsCopyPath, @MenuCopyPathClick));
  FFilesPopup.Items.Add(NewFilesItem(rsCopyRelativePath, @MenuCopyRelativePathClick));
  FFilesPopup.Items.Add(NewFilesItem('-', nil));
  FFilesRevealItem := NewFilesItem(rsReveal, @MenuRevealClick);
  FFilesPopup.Items.Add(FFilesRevealItem);
  FFilesEditorItem := NewFilesItem(rsOpenInEditor, @MenuOpenInEditorClick);
  FFilesPopup.Items.Add(FFilesEditorItem);
end;

function TRepoFrame.NewFilesItem(const ACaption: string; AClick: TNotifyEvent): TMenuItem;
begin
  Result := TMenuItem.Create(FFilesPopup);
  Result.Caption := ACaption;
  Result.OnClick := AClick;
end;

{ The menu of a row. Reveal and Open in Editor are about the file in the
  work tree, so they are off when it has none of that name. }
procedure TRepoFrame.FilesPageContext(Sender: TObject; const AEntry: TGittanTreeEntry;
  const APos: TPoint);
begin
  FFilesEntry := AEntry;
  FContextPath := AEntry.Path;
  FContextFolder := '';
  FFilesSaveItem.Enabled := AEntry.Kind in [tkFile, tkLink];
  FFilesEditorItem.Enabled := (AEntry.Kind in [tkFile, tkLink]) and FileExists(ContextFullPath);
  FFilesRevealItem.Enabled := FileExists(ContextFullPath) or DirectoryExists(ContextFullPath);
  FFilesPopup.PopUp(APos.X, APos.Y);
end;

procedure TRepoFrame.MenuFilesOpenClick(Sender: TObject);
begin
  if FView <> gvFiles then
    Exit;
  if FFilesEntry.Kind = tkFolder then
    FFilesPage.OpenFolder(FFilesEntry.Path)
  else
    FilesPageOpen(FFilesPage, FFilesEntry);
end;

procedure TRepoFrame.MenuFilesSaveClick(Sender: TObject);
begin
  if (FView = gvFiles) and (FFilesPage.Commit <> '') then
    SaveCommitFile(FFilesEntry.Path, FFilesPage.Commit);
end;

{ The last commits of the folder the page just read, a batch of the
  history at a time on a thread (gittan.lastcommits): what one batch
  found is shown while the next runs. Another folder or commit gives
  the one before up. }
procedure TRepoFrame.FilesPageWantLast(Sender: TObject);
begin
  FFilesLast := nil;
  StartLastCommits(0, FFilesPage.Commit, FFilesPage.Folder, FFilesPage.EntryNames);
end;

procedure TRepoFrame.StartLastCommits(ABatch: integer; const ACommit, AFolder: string;
  const ANames: TStringArray);
begin
  AbandonLastCommits;
  FLastCommitsJob := TGittanLastCommitsJob.Create(FRepo.Root, ACommit, AFolder, ANames,
    ABatch);
  FLastCommitsJob.OnDone := @LastCommitsDone;
  FLastCommitsJob.Start;
end;

procedure TRepoFrame.LastCommitsDone(Sender: TObject);
var
  Job: TGittanLastCommitsJob;
  i: integer;
  More: boolean;
begin
  Job := TGittanLastCommitsJob(Sender);
  if Job <> FLastCommitsJob then
    Exit;
  FLastCommitsJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  { git failed: the rows do without. }
  if Job.Error <> '' then
    Exit;
  if Job.Batch = 0 then
    FFilesLast := Job.Found
  else
  begin
    { A copy: the page has the array of the batch before. }
    FFilesLast := Copy(FFilesLast, 0, Length(FFilesLast));
    for i := 0 to Min(High(FFilesLast), High(Job.Found)) do
      if FFilesLast[i].Hash = '' then
        FFilesLast[i] := Job.Found[i];
  end;
  More := False;
  if Job.More then
    for i := 0 to High(FFilesLast) do
      More := More or (FFilesLast[i].Hash = '');
  if Job.Root = FFilesPage.Root then
    FFilesPage.SetLast(Job.Commit, Job.Folder, FFilesLast, not More);
  if More then
    StartLastCommits(Job.Batch + 1, Job.Commit, Job.Folder, Job.Names);
end;

procedure TRepoFrame.AbandonLastCommits;
begin
  if FLastCommitsJob = nil then
    Exit;
  FLastCommitsJob.Stop(False);
  FBlameZombies.Add(FLastCommitsJob);
  FLastCommitsJob := nil;
end;

{ The work tree's changes on the page: those against HEAD, while it
  shows HEAD. With another base the stats are another comparison's. }
procedure TRepoFrame.MarkFilesPage;
begin
  if FFilesHead and (FRepo.Base = '') then
    FFilesPage.SetChanges(FStats)
  else
    FFilesPage.SetChanges(nil);
end;

procedure TRepoFrame.MenuFilesClick(Sender: TObject);
begin
  if FRepo.Root <> '' then
    ShowFiles;
end;

{ HEAD's files, named by the branch, or the short id on a detached
  HEAD; before the first commit the page says there is none. }
procedure TRepoFrame.ShowFiles;
var
  Head: TGittanCommitLine;
  Body: string;
begin
  if FRepo.Root = '' then
    Exit;
  FFilesHead := True;
  if not FRepo.CommitDetails('HEAD', Head, Body) then
    ShowFilesAt('', '', '')
  else if FBranch <> '' then
    ShowFilesAt(Head.Hash, FBranch, Head.Subject)
  else
    ShowFilesAt(Head.Hash, Head.Short, Head.Subject);
end;

{ Browse Files... on a commit: its files, under its name. }
procedure TRepoFrame.BrowseCommit(const AHash, AName, ASubject: string);
begin
  if (FRepo.Root = '') or (AHash = '') then
    Exit;
  FFilesHead := False;
  ShowFilesAt(AHash, AName, ASubject);
end;

{ The page takes the summary's place in the box, as the Repository page
  does; an empty AHash is a repository with no commit yet. }
procedure TRepoFrame.ShowFilesAt(const AHash, AName, ASubject: string);
begin
  if FRepo.Root = '' then
    Exit;
  if FGraph.Visible then
    FGraph.Close;
  LeaveEditorViews;
  FView := gvFiles;
  HideBoxPages;
  FFilesPage.SetRepository(ExtractFileName(FRepo.Root), FRepo.Root);
  if AHash = '' then
    FFilesPage.ClearCommit
  else
    FFilesPage.SetCommit(AHash, AName, ASubject);
  MarkFilesPage;
  FFilesPage.Visible := True;
  FFilesPage.FitHeight(FSummaryBox.ClientHeight);
  FSummaryBox.Visible := True;
  FSummaryBox.VertScrollBar.Position := 0;
  { Back from a file, at its row; the keys are the page's. }
  FFilesPage.ShowSelected;
  if FWindow.IsActive(Self) and FFilesPage.CanFocus then
    FFilesPage.SetFocus;
  FStatus.SetPosition('');
  { A file picked again after the page must fire the selection event. }
  FileTree.Selected := nil;
  FRepoTree.Selected := nil;
  FSubTree.Selected := nil;
  SetNavRow(navFiles);
  UpdateStatus;
end;

{ After a snapshot while the page shows HEAD: the new HEAD, when a
  commit moved it; the page keeps its folder. }
procedure TRepoFrame.RefreshFilesPage;
var
  Head: TGittanCommitLine;
  Body: string;
begin
  if FRepo.Root = '' then
    Exit;
  MarkFilesPage;
  if not FFilesHead then
    Exit;
  FFilesPage.SetRepository(ExtractFileName(FRepo.Root), FRepo.Root);
  if not FRepo.CommitDetails('HEAD', Head, Body) then
    FFilesPage.ClearCommit
  else if FBranch <> '' then
    FFilesPage.SetCommit(Head.Hash, FBranch, Head.Subject)
  else
    FFilesPage.SetCommit(Head.Hash, Head.Short, Head.Subject);
end;

function TRepoFrame.FilesPageRead(Sender: TObject; const AFolder: string;
  out AList: TGittanTreeEntries; out AError: string): boolean;
begin
  AError := '';
  Screen.Cursor := crHourGlass;
  try
    Result := FRepo.TreeEntries(FFilesPage.Commit, AFolder, AList);
  finally
    Screen.Cursor := crDefault;
  end;
  if not Result then
    AError := FRepo.Error;
end;

{ Another folder: from its top. }
procedure TRepoFrame.FilesPageFolderChange(Sender: TObject);
begin
  FSummaryBox.VertScrollBar.Position := 0;
end;

procedure TRepoFrame.FilesPageOpen(Sender: TObject; const AEntry: TGittanTreeEntry);
var
  i: integer;
  HadFocus: boolean;
begin
  if FRepo.Root = '' then
    Exit;
  HadFocus := FFilesPage.Focused;
  if AEntry.Kind = tkSubmodule then
  begin
    for i := 0 to High(FSubmodules) do
      if FSubmodules[i].Path = AEntry.Path then
      begin
        ShowSubmodule(i);
        Exit;
      end;
    StatusNote(Format(rsFilesSubmoduleUnknown, [AEntry.Path]), True);
    Exit;
  end;
  ShowBlob(AEntry.Path);
  { The page is hidden: the keys go on in the file. }
  if HadFocus and (FView = gvBlob) and Edit.Visible and Edit.CanFocus then
    Edit.SetFocus;
end;

{ APath as it is in the page's commit: text in the editor under the
  file's lexer (not valid UTF-8 read as Windows-1252), an image in the
  image view as a new image, anything else binary in the binary view,
  with its size. }
procedure TRepoFrame.ShowBlob(const APath: string);
var
  Data: RawByteString;
  Shown, Oid: string;
  Size: int64;
begin
  if (FRepo.Root = '') or (FFilesPage.Commit = '') then
    Exit;
  if not FRepo.FileBlob(APath, FFilesPage.Commit, Data) then
  begin
    StatusNote(Format(rsBlobReadFailed, [APath, FRepo.Error]), True);
    Exit;
  end;
  FlushEdit;
  LeaveEdit;
  AbandonHistoryJob;
  FBlobPath := APath;
  FBlobCommit := FFilesPage.Commit;
  FBlobName := FFilesPage.CommitName;
  { Another file shown ends Show as Text and Show as Binary, as in
    OpenFile. }
  if APath <> FPlainPath then
    FPlainPath := '';
  if APath <> FBinaryPath then
    FBinaryPath := '';
  FSummary.Notice := '';
  FCurrentPath := '';
  FManualLexer := False;
  FView := gvBlob;
  HideMergeView;
  FHeader.SetFile(APath, iconFile);
  FHeader.SetDetail(Format(rsAtCommit, [FBlobName]));
  BlobActions;
  LockNote;
  FHeader.SetChanges(0, 0);
  FHeader.SetConflicts(0, 0);
  FSummaryBox.Visible := False;
  FSymbolBar.Visible := False;
  FFindBar.Visible := False;
  if IsImagePath(APath) then
  begin
    FImageDiff.SetImages('', Data, False, True);
    Edit.Visible := False;
    HideMarkdownPreview;
    FBinaryView.Visible := False;
    FHeader.Visible := True;
    ApplyLayout;
    FImageDiff.Visible := True;
  end
  { git's own rule for a binary file: a NUL in the first 8000 bytes; a
    file in Git LFS not downloaded is one too, of the size its pointer
    gives. }
  else if ParseLfsPointer(Data, Oid, Size) or (Pos(#0, Copy(Data, 1, 8000)) > 0) then
  begin
    if Oid <> '' then
    begin
      FBinaryView.SetFile(APath, Size);
      FBinaryView.SetNote(rsLfsNotDownloaded);
    end
    else
      FBinaryView.SetFile(APath, Length(Data));
    Edit.Visible := False;
    HideMarkdownPreview;
    FImageDiff.Visible := False;
    FHeader.Visible := True;
    ApplyLayout;
    FBinaryView.Visible := True;
  end
  else
  begin
    Shown := Data;
    if FindInvalidUTF8Codepoint(PChar(Shown), Length(Shown)) >= 0 then
      Shown := CP1252ToUTF8(Shown);
    ShowText(Edit, Shown, App.Lexers.ForFile(APath, FRepo.Root));
    UpdateChangeNav;
    ShowEditor;
  end;
  { The Files row stays the view's. }
  SetNavRow(navFiles);
  FSummary.Selected := '';
  FileTree.Selected := nil;
  FStatus.SetPosition('');
  UpdateStatus;
end;

{ The shown file's bytes again, for Open and Save As... }
function TRepoFrame.BlobData(out AData: RawByteString): boolean;
begin
  Result := (FView = gvBlob) and ReadCommitFile(FBlobPath, FBlobCommit, AData);
end;

{ APath as it is in ACommit; a failure is a status note. }
function TRepoFrame.ReadCommitFile(const APath, ACommit: string;
  out AData: RawByteString): boolean;
begin
  Result := (FRepo.Root <> '') and (ACommit <> '');
  if not Result then
    Exit;
  Screen.Cursor := crHourGlass;
  try
    Result := FRepo.FileBlob(APath, ACommit, AData);
  finally
    Screen.Cursor := crDefault;
  end;
  if not Result then
    StatusNote(Format(rsBlobReadFailed, [APath, FRepo.Error]), True);
end;

{ Into gittan-<short id> in the temporary directory, under its path,
  so the application names it as it was named and two commits do not
  share a copy. }
procedure TRepoFrame.OpenBlobOutside;
var
  Data: RawByteString;
  FileName: string;
  Stream: TFileStream;
begin
  if not BlobData(Data) then
    Exit;
  FileName := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-' + Copy(FBlobCommit, 1, 7) +
    PathDelim + SetDirSeparators(FBlobPath);
  try
    ForceDirectories(ExtractFileDir(FileName));
    Stream := TFileStream.Create(FileName, fmCreate);
    try
      if Length(Data) > 0 then
        Stream.WriteBuffer(Data[1], Length(Data));
    finally
      Stream.Free;
    end;
  except
    on E: Exception do
    begin
      StatusNote(Format(rsBlobWriteFailed, [FileName, E.Message]), True);
      Exit;
    end;
  end;
  OpenDocument(FileName);
end;

procedure TRepoFrame.SaveBlobAs;
begin
  if FView = gvBlob then
    SaveCommitFile(FBlobPath, FBlobCommit);
end;

procedure TRepoFrame.SaveCommitFile(const APath, ACommit: string);
var
  Dlg: TSaveDialog;
  Data: RawByteString;
  Stream: TFileStream;
begin
  Dlg := TSaveDialog.Create(nil);
  try
    Dlg.Options := Dlg.Options + [ofOverwritePrompt];
    Dlg.FileName := ExtractFileName(APath);
    if not Dlg.Execute or not ReadCommitFile(APath, ACommit, Data) then
      Exit;
    try
      Stream := TFileStream.Create(Dlg.FileName, fmCreate);
      try
        if Length(Data) > 0 then
          Stream.WriteBuffer(Data[1], Length(Data));
      finally
        Stream.Free;
      end;
    except
      on E: Exception do
        StatusNote(Format(rsBlobWriteFailed, [Dlg.FileName, E.Message]), True);
    end;
  finally
    Dlg.Free;
  end;
end;
