{ ---------------------------------------------------------------------------
  The Commit section
  ---------------------------------------------------------------------------
  Every changed file in the tree has a check box (its state image), and
  at the bottom of the tree panel sits a section with the message,
  whose box grows with it, Amend and the Commit button, which fills its
  row in the accent and says how many files it takes. What is committed is what the views show against HEAD: the
  chosen files as they are in the work tree (TGittanRepo.Commit), so
  the index needs no thought. A file is chosen from the start unless
  git does not track it yet; a click on a box (TTreeView.OnStateClick,
  which leaves the selection alone) or Space on the selected row flips
  it, and a folder's box flips every file under it. Only the flips are
  kept (and for a submodule, whose default changes with what is checked
  out in it, what the user last set) (FCommitOn, FCommitOff), by path, so they outlive the watcher's
  refreshes, and are dropped after a commit. The boxes show only while
  the work tree is compared with HEAD: against another base the tree
  is not what would be committed. The commit runs in a thread
  (gittan.commitjob), since hooks take their time. The message is kept
  in the settings until it is committed, for the repository it was
  written in. }
procedure TRepoFrame.SetupCommit;
begin
  FCommitOn := TStringList.Create;
  FCommitOn.CaseSensitive := True;
  FCommitOn.Sorted := True;
  FCommitOn.Duplicates := dupIgnore;
  FCommitOff := TStringList.Create;
  FCommitOff.CaseSensitive := True;
  FCommitOff.Sorted := True;
  FCommitOff.Duplicates := dupIgnore;
  FCheckImages := TImageList.Create(Self);
  FillCheckIcons(FCheckImages);
  FileTree.StateImages := FCheckImages;
  FileTree.OnStateClick := @FileTreeStateClick;
  FileTree.OnKeyDown := @FileTreeKeyDown;

  FCommitPanel := TPanel.Create(Self);
  FCommitPanel.BevelOuter := bvNone;
  FCommitPanel.Caption := '';
  FCommitPanel.Align := alBottom;
  FCommitPanel.AutoSize := True;
  FCommitPanel.Visible := False;
  { Last in the tree panel, under the Repository and Submodules
    sections, whichever of them show: alBottom orders by the bottom
    edge, and a section shown later would otherwise be put under it. }
  FCommitPanel.Top := MaxInt div 2;
  FCommitPanel.Parent := FTreePanel;
  { A note in it makes it taller, which the sections above give back. }
  FCommitPanel.OnResize := @TreePanelResize;
  FCommitHeader := TGittanSectionHeader.Create(Self);
  FCommitHeader.Title := rsCommitSection;
  FCommitHeader.Align := alTop;
  FCommitHeader.Expanded := True;
  FCommitHeader.OnToggle := @CommitHeaderToggle;
  FCommitHeader.CheckImages := FCheckImages;
  FCommitHeader.OnCheck := @CommitHeaderCheck;
  { AI at the header's right end while the AI features are on
    (umain.ai.inc). }
  FCommitHeader.OnAction := @MessageActionClick;
  { Before it the person, the name and e-mail commits are made under. }
  FCommitHeader.PersonShown := True;
  FCommitHeader.OnPerson := @IdentityClick;
  FCommitHeader.OnMouseEnter := @CommitHeaderEnter;
  FCommitHeader.Parent := FCommitPanel;
  FCommitBox := TPanel.Create(Self);
  FCommitBox.BevelOuter := bvNone;
  FCommitBox.Caption := '';
  FCommitBox.Align := alTop;
  FCommitBox.AutoSize := True;
  FCommitBox.Top := FCommitHeader.Height + 1;
  FCommitBox.ChildSizing.LeftRightSpacing := 8;
  FCommitBox.ChildSizing.TopBottomSpacing := 6;
  FCommitBox.Parent := FCommitPanel;
  SetupBisect;
  FCommitMemo := TCommitMemo.Create(Self);
  FCommitMemo.Align := alTop;
  FCommitMemo.Top := 500;
  FCommitMemo.Height := Px(CommitMemoHeight);
  FCommitMemo.WordWrap := True;
  FCommitMemo.ScrollBars := ssAutoVertical;
  FCommitMemo.WantReturns := True;
  FCommitMemo.TextHint := rsCommitMessageHint;
  FCommitMemo.OnChange := @CommitMemoChange;
  FCommitMemo.OnKeyDown := @CommitMemoKeyDown;
  FCommitMemo.Parent := FCommitBox;
  FCommitRow := TPanel.Create(Self);
  FCommitRow.BevelOuter := bvNone;
  FCommitRow.Caption := '';
  FCommitRow.Align := alTop;
  FCommitRow.AutoSize := True;
  FCommitRow.Top := 1000;
  FCommitRow.BorderSpacing.Top := 6;
  FCommitRow.Parent := FCommitBox;
  { A row of its own over the Commit button's, what the commit is
    made with: Amend at the left, More and its menu at the right, the
    subject's length before it. The button has its row to itself, so
    "Commit 12 Files" fits. }
  FCommitTopRow := TPanel.Create(Self);
  FCommitTopRow.BevelOuter := bvNone;
  FCommitTopRow.Caption := '';
  FCommitTopRow.Align := alTop;
  FCommitTopRow.AutoSize := True;
  FCommitTopRow.Top := 900;
  FCommitTopRow.BorderSpacing.Top := 6;
  FCommitTopRow.Parent := FCommitBox;
  FCommitAmend := TCheckBox.Create(Self);
  FCommitAmend.Caption := rsCommitAmend;
  FCommitAmend.Align := alLeft;
  FCommitAmend.OnClick := @CommitAmendClick;
  FCommitAmend.Parent := FCommitTopRow;
  { A label in the dim color: Commit is the section's one button. }
  FCommitOptions := TLabel.Create(Self);
  FCommitOptions.Align := alRight;
  FCommitOptions.Left := 3000;
  FCommitOptions.Layout := tlCenter;
  FCommitOptions.Cursor := crHandPoint;
  FCommitOptions.ShowHint := True;
  FCommitOptions.Hint := rsCommitOptionsHint;
  FCommitOptions.OnClick := @CommitOptionsClick;
  FCommitOptions.Parent := FCommitTopRow;
  FCommitOptionsMenu := TPopupMenu.Create(Self);
  FSignOffItem := TMenuItem.Create(FCommitOptionsMenu);
  FSignOffItem.Caption := rsSignOffItem;
  FSignOffItem.OnClick := @SignOffItemClick;
  FCommitOptionsMenu.Items.Add(FSignOffItem);
  FSkipHooksItem := TMenuItem.Create(FCommitOptionsMenu);
  FSkipHooksItem.Caption := rsSkipHooksItem;
  FSkipHooksItem.OnClick := @SkipHooksItemClick;
  FCommitOptionsMenu.Items.Add(FSkipHooksItem);
  FCoAuthorsItem := TMenuItem.Create(FCommitOptionsMenu);
  FCoAuthorsItem.Caption := rsCoAuthorsItem;
  FCoAuthorsItem.OnClick := @CoAuthorsItemClick;
  FCommitOptionsMenu.Items.Add(FCoAuthorsItem);
  FAbortButton := TButton.Create(Self);
  FAbortButton.Caption := rsAbortButton;
  FAbortButton.Align := alLeft;
  FAbortButton.AutoSize := True;
  FAbortButton.Left := 1000;
  FAbortButton.Visible := False;
  FAbortButton.OnClick := @AbortOperationClick;
  FAbortButton.Parent := FCommitRow;
  FSkipButton := TButton.Create(Self);
  FSkipButton.Caption := rsSkipButton;
  FSkipButton.Align := alLeft;
  FSkipButton.AutoSize := True;
  FSkipButton.Left := 2000;
  FSkipButton.BorderSpacing.Left := 4;
  FSkipButton.Visible := False;
  FSkipButton.OnClick := @SkipOperationClick;
  FSkipButton.Parent := FCommitRow;
  { The section's main button (gittan.mainbutton) takes what the row
    has left of Compose, or of Abort and Skip. It is clicked while no commit can
    be made too, and its hint says why not (UpdateCommitState). }
  { Compose at the row's right end, a quiet button of the same kind
    in a tint of the accent: the Compose Commits dialog (umain.ai.inc),
    which is Gittan's own and would not be found in a menu. Created
    before Commit, which takes what is left. Not Ready while there is
    nothing to compose (UpdateCommitState). }
  FComposeButton := TGittanMainButton.Create(Self);
  FComposeButton.Caption := rsComposeButton;
  FComposeButton.Quiet := True;
  FComposeButton.Align := alRight;
  FComposeButton.Left := 5000;
  FComposeButton.AutoSize := True;
  FComposeButton.BorderSpacing.Left := 6;
  FComposeButton.ShowHint := True;
  FComposeButton.Hint := rsComposeButtonHint;
  FComposeButton.Ready := False;
  FComposeButton.OnClick := @MenuComposeClick;
  FComposeButton.Parent := FCommitRow;
  FCommitButton := TGittanMainButton.Create(Self);
  FCommitButton.Caption := rsCommitButton;
  FCommitButton.Align := alClient;
  FCommitButton.ShowHint := True;
  FCommitButton.OnClick := @CommitButtonClick;
  FCommitButton.Parent := FCommitRow;
  { The subject's length where the field cannot show it itself, which
    is everywhere but Cocoa (UpdateSubjectCount): in Amend's row, before
    More. Of two alRight controls the one with
    the smaller Left is the left one, and this one is shown later, when
    More has its place, so it starts from 0. }
  FSubjectCount := TLabel.Create(Self);
  FSubjectCount.Align := alRight;
  FSubjectCount.Left := 0;
  FSubjectCount.Layout := tlCenter;
  FSubjectCount.BorderSpacing.Right := 10;
  FSubjectCount.ShowHint := True;
  FSubjectCount.Hint := Format(rsSubjectCountHint, [DefaultSubjectHard]);
  FSubjectCount.Visible := False;
  FSubjectCount.Parent := FCommitTopRow;
  FCommitNote := TGittanHintBox.Create(Self);
  FCommitNote.Align := alTop;
  FCommitNote.Top := 2000;
  FCommitNote.BorderSpacing.Top := 8;
  FCommitNote.Visible := False;
  FCommitNote.OnLink := @CommitNoteLink;
  FCommitNote.Parent := FCommitBox;
  ColorCommit;
  { Cocoa makes the first text view of a new window its first
    responder, which would be the message field: the tree takes the
    keys once the window is up. }
  Application.QueueAsyncCall(@FocusTreeAsync, 0);
end;

procedure TRepoFrame.FocusTreeAsync(Data: PtrInt);
begin
  { CanFocus leaves the form out, and SetFocus raises while it is not
    shown. Something that pumps messages in FormCreate runs this before
    the window is up; it is tried again when the window is activated. }
  FFocusTreePending := not (FWindow.Visible and FWindow.Enabled and FileTree.CanFocus);
  if not FFocusTreePending then
    FileTree.SetFocus;
end;

{ The window became active: the tree takes the focus FocusTreeAsync
  could not give it, from the message loop, once Cocoa has made its
  first responder. }
procedure TRepoFrame.FormActivate(Sender: TObject);
begin
  if not FFocusTreePending then
    Exit;
  FFocusTreePending := False;
  Application.QueueAsyncCall(@FocusTreeAsync, 0);
end;

{ The first line's length shows once it is past the soft limit, the
  usual 50, in the warning color past the hard one, 72, where git log
  --oneline and GitHub cut it; .gittan/repo.toml may set both
  (FRepoConfig). }
procedure TRepoFrame.UpdateSubjectCount;
var
  Len: integer;
  Shown: boolean;
  Over, Ink: TColor;
begin
  if FSubjectCount = nil then
    Exit;
  Len := 0;
  if FCommitMemo.Lines.Count > 0 then
    Len := UTF8Length(TrimRight(FCommitMemo.Lines[0]));
  Shown := Len > FRepoConfig.SubjectSoft;
  if FDark then
    Over := RGBToColor(232, 170, 70)
  else
    Over := RGBToColor(178, 106, 0);
  if Len > FRepoConfig.SubjectHard then
    Ink := Over
  else if FDark then
    Ink := RGBToColor(150, 150, 150)
  else
    Ink := RGBToColor(110, 110, 110);
  {$IFDEF LCLCocoa}
  { On Cocoa the field itself shows the message's form
    (gittan.memohint): the subject in bold, what is past the hard limit
    in the warning color, and the length in the box's corner, where the
    message is, in place of the label in Amend's row. }
  FSubjectCount.Visible := False;
  if not FCommitMemo.HandleAllocated then
    Exit;
  StyleMemoSubject(FCommitMemo.Handle, FRepoConfig.SubjectHard, Red(Over), Green(Over),
    Blue(Over));
  if Shown then
    SetMemoCorner(FCommitMemo.Handle, Format(rsSubjectCount, [Len,
      FRepoConfig.SubjectHard]), Red(Ink), Green(Ink), Blue(Ink), FSubjectCount.Hint)
  else
    SetMemoCorner(FCommitMemo.Handle, '', 0, 0, 0);
  {$ELSE}
  {$IFDEF LCLGtk3}
  { On GTK 3 the field shows the subject in bold and what is past the
    hard limit in the warning color too (gittan.gtkmemo); the length
    stays in Amend's row. }
  StyleMemoSubject(FCommitMemo, FRepoConfig.SubjectHard, Over);
  {$ENDIF}
  FSubjectCount.Visible := Shown;
  if not Shown then
    Exit;
  FSubjectCount.Caption := Format(rsSubjectCount, [Len, FRepoConfig.SubjectHard]);
  FSubjectCount.Font.Color := Ink;
  {$ENDIF}
end;

{ After the commit AId with the subject ASubject (not an amend), a branch
  that can be pushed as it is (it has an upstream and is not behind it,
  so an amended pushed commit is left to Force Push) is offered the push
  in a banner, one behind it the pull; False when neither is offered. }
function TRepoFrame.OfferCommitRemote(const AId, ASubject: string): boolean;
var
  Subject: string;
begin
  Result := False;
  if FHasUpstream and (FAhead > 0) and (FBehind = 0) and FPushItem.Enabled then
  begin
    FStatus.ShowMessage('', stNormal, 0);
    OfferRemote(Format(rsCommittedTitle, [Copy(AId, 1, 7)]), ASubject, rsPushAction,
      @CommitPushClick);
    Result := True;
  end
  { Behind the upstream a push would be refused: the banner offers the
    pull first, through Repository > Pull, which asks how to bring the
    commits in (and about a rewritten branch). }
  else if FHasUpstream and (FBehind > 0) and FPullItem.Enabled then
  begin
    FStatus.ShowMessage('', stNormal, 0);
    if FBehind = 1 then
      Subject := Format(rsCommittedBehindOne, [ASubject, FRepo.Upstream(FBranch)])
    else
      Subject := Format(rsCommittedBehind, [ASubject, FBehind, FRepo.Upstream(FBranch)]);
    OfferRemote(Format(rsCommittedTitle, [Copy(AId, 1, 7)]), Subject, rsPullAction,
      @CommitPullClick);
    Result := True;
  end;
end;

{ The banner that offers a push or pull (AHandler, CommitPushClick or
  CommitPullClick) for what is checked out now, which FOfferHead keeps
  for OfferHeld. The banner keeps its older messages under the newest,
  and FOfferHead is one: an offer made before, for another checkout
  perhaps, would be judged by this one's once this one is closed, so
  the older offers are closed first. }
procedure TRepoFrame.OfferRemote(const ATitle, ADetail, AAction: string;
  AHandler: TNotifyEvent);
begin
  FBanner.CloseAction(@CommitPushClick);
  FBanner.CloseAction(@CommitPullClick);
  FOfferHead := CheckoutId;
  FBanner.AddAction(ATitle, ADetail, bkSuccess, BannerActionSeconds, AAction, AHandler);
end;

{ Whether what is checked out is still what the banner's push or pull
  was offered for (FOfferHead): Push and Pull take the branch checked
  out when they run, and one checked out since the banner came would
  be published or moved in its place. Said when not. }
function TRepoFrame.OfferHeld: boolean;
begin
  Result := CheckoutId = FOfferHead;
  if not Result then
    StatusNote(rsOfferBranchChanged, True);
end;

{ The Push the banner after a commit offers: as Repository > Push, while
  nothing else runs, on the checkout it was offered for. }
procedure TRepoFrame.CommitPushClick(Sender: TObject);
begin
  if FPushItem.Enabled and OfferHeld then
    StartRemote(rkPush);
end;

{ The Pull the banner after a commit offers: as Repository > Pull, on
  the checkout it was offered for. }
procedure TRepoFrame.CommitPullClick(Sender: TObject);
begin
  if OfferHeld then
    MenuPullClick(Sender);
end;

{ The header in the other sections' palette, the note in a box tinted
  with the accent of the tree's boxes, or red for conflicts; the native
  controls keep the desktop's look. }
procedure TRepoFrame.ColorCommit;
var
  P: TGittanPalette;
begin
  if FCommitHeader = nil then
    Exit;
  P := Palette;
  FCommitHeader.SetColors(P.Shade, P.Text, P.Dim, P.Raised, P.Line);
  FCommitHeader.ActionColor := P.Accent;
  FCommitHeader.ConfirmColor := P.Added;
  FCommitButton.SetColors(P.Shade, P.Accent, P.Text, P.Dim);
  if FDark then
    FCommitNote.Font.Color := RGBToColor(200, 200, 200)
  else
    FCommitNote.Font.Color := RGBToColor(60, 60, 60);
  FCommitNote.LinkColor := P.Accent;
  FCommitNote.SetColors(P.NoteInfo, P.NoteInfoLine, P.NoteError, P.NoteErrorLine);
  FCommitNote.GlyphColor := P.Dim;
  FComposeButton.SetColors(P.Shade, P.Accent, P.Text, P.Dim);
  UpdateCommitOptions;
  FBisectNote.Font.Color := FCommitNote.Font.Color;
  FBisectNote.SetColors(P.NoteInfo, P.NoteInfoLine, P.NoteError, P.NoteErrorLine);
  UpdateSubjectCount;
end;

{ The header's box ticks every file that can be chosen, or none when
  all of them were, as a folder's box does for the files under it. }
procedure TRepoFrame.CommitHeaderCheck(Sender: TObject);
begin
  SetAllChosen(FCommitHeader.CheckIndex <> checkOn);
end;

{ Chooses every changed file (AValue) or none, the filter's hidden ones
  too, as the header's count counts them; the changes left out of the
  files go, as with a folder's box. }
procedure TRepoFrame.SetAllChosen(AValue: boolean);
var
  i: integer;
begin
  if not CommitChoosing or (FCommitJob <> nil) then
    Exit;
  for i := 0 to High(FStats) do
    if FStats[i].Kind <> ckConflict then
    begin
      SetCommitChosen(i, AValue);
      DropLeftOut(FStats[i].Path);
    end;
  ApplyCommitChecks;
  UpdateCommitState;
end;

procedure TRepoFrame.MenuTickAllClick(Sender: TObject);
begin
  SetAllChosen(True);
end;

procedure TRepoFrame.MenuUntickAllClick(Sender: TObject);
begin
  SetAllChosen(False);
end;

{ A fold or unfold by the user (or for something to do: a conflict, a
  merge) stands, so the section does not fold itself again while idle. }
procedure TRepoFrame.CommitHeaderToggle(Sender: TObject);
begin
  FCommitAutoFolded := False;
  ShowCommitBox;
end;

procedure TRepoFrame.ShowCommitBox;
begin
  FCommitBox.Visible := FCommitHeader.Expanded;
  LayoutRepoFiles;
end;

{ Whether the tree's boxes choose what to commit: the work tree is
  compared with HEAD, so the tree is what a commit would take. }
function TRepoFrame.CommitChoosing: boolean;
begin
  Result := (FRepo.Root <> '') and (FRepo.Base = '') and not ContinueMode;
end;

{ Whether FStats[AIndex] is chosen when the user has not flipped it:
  unless git does not track it yet, or it is a submodule a pull left
  behind, whose commit would move it back to the commit before. }
function TRepoFrame.CommitChosenByDefault(AIndex: integer): boolean;
begin
  Result := (FStats[AIndex].Kind <> ckUntracked) and
    not SubmoduleLeftBehind(FStats[AIndex].Path);
end;

{ Whether FStats[AIndex] is chosen: as flipped, else by default. }
function TRepoFrame.CommitChosen(AIndex: integer): boolean;
var
  Path: string;
begin
  Path := FStats[AIndex].Path;
  if FCommitOn.IndexOf(Path) >= 0 then
    Exit(True);
  if FCommitOff.IndexOf(Path) >= 0 then
    Exit(False);
  Result := CommitChosenByDefault(AIndex);
end;

procedure TRepoFrame.SetCommitChosen(AIndex: integer; AValue: boolean);
var
  Path: string;
  i: integer;
  Touched: boolean;
begin
  Path := FStats[AIndex].Path;
  { A submodule left behind is not chosen by default, until the user
    commits in it: unticked by hand, with all the others at once too, it
    stays so then. }
  Touched := not AValue or not CommitChosen(AIndex);
  i := FCommitOn.IndexOf(Path);
  if i >= 0 then
  begin
    FCommitOn.Delete(i);
    Touched := True;
  end;
  i := FCommitOff.IndexOf(Path);
  if i >= 0 then
  begin
    FCommitOff.Delete(i);
    Touched := True;
  end;
  if (AValue = CommitChosenByDefault(AIndex)) and not (Touched and (SubmoduleAt(Path) >= 0)) then
    Exit;
  if AValue then
    FCommitOn.Add(Path)
  else
    FCommitOff.Add(Path);
end;

{ The index in FStats of the file at ANode, -1 for a folder or a file
  that cannot be chosen: a conflict, which a commit refuses until it is
  resolved. A submodule's node is a leaf with a stat of its own. }
function TRepoFrame.CommitStatOf(ANode: TTreeNode): integer;
var
  i: integer;
begin
  Result := -1;
  if ANode.Count > 0 then
    Exit;
  i := StatIndexOf(ANode.GetTextPath);
  if (i >= 0) and (FStats[i].Kind <> ckConflict) then
    Result := i;
end;

{ Sets every node's box: a file's from CommitChosen, mixed when changes
  of it are left out (see umain.leaveout.inc), a folder's from the
  files under it, none for a conflict or while not choosing. }
procedure TRepoFrame.ApplyCommitChecks;
var
  Node: TTreeNode;
  Choosing: boolean;

  function Mark(ANode: TTreeNode): integer;
  var
    Child: TTreeNode;
    AllOn, AllOff: boolean;
    State, i: integer;
  begin
    Result := -1;
    if ANode.Count > 0 then
    begin
      AllOn := True;
      AllOff := True;
      Child := ANode.GetFirstChild;
      while Child <> nil do
      begin
        State := Mark(Child);
        if State >= 0 then
        begin
          if Result < 0 then
            Result := checkOn;
          AllOn := AllOn and (State = checkOn);
          AllOff := AllOff and (State = checkOff);
        end;
        Child := Child.GetNextSibling;
      end;
      if Result >= 0 then
        if AllOn then
          Result := checkOn
        else if AllOff then
          Result := checkOff
        else
          Result := checkMixed;
    end
    else if Choosing then
    begin
      i := CommitStatOf(ANode);
      if i >= 0 then
        if not CommitChosen(i) then
          Result := checkOff
        else if FLeftOut.Count(FStats[i].Path) > 0 then
          Result := checkMixed
        else
          Result := checkOn;
    end;
    ANode.StateIndex := Result;
  end;

begin
  Choosing := CommitChoosing;
  FileTree.BeginUpdate;
  try
    Node := FileTree.Items.GetFirstNode;
    while Node <> nil do
    begin
      Mark(Node);
      Node := Node.GetNextSibling;
    end;
  finally
    FileTree.EndUpdate;
  end;
end;

{ A file's box flips it, a mixed one takes it whole; a folder's chooses
  every file under it, or none when all of them were. Either way the
  changes left out of the files go. }
procedure TRepoFrame.FlipCommitNode(ANode: TTreeNode);
var
  Value: boolean;

  procedure SetAll(ANode: TTreeNode);
  var
    Child: TTreeNode;
    i: integer;
  begin
    if ANode.Count = 0 then
    begin
      i := CommitStatOf(ANode);
      if i >= 0 then
      begin
        SetCommitChosen(i, Value);
        DropLeftOut(FStats[i].Path);
      end;
      Exit;
    end;
    Child := ANode.GetFirstChild;
    while Child <> nil do
    begin
      SetAll(Child);
      Child := Child.GetNextSibling;
    end;
  end;

begin
  if (ANode = nil) or (ANode.StateIndex < 0) or (FCommitJob <> nil) then
    Exit;
  Value := ANode.StateIndex <> checkOn;
  SetAll(ANode);
  ApplyCommitChecks;
  UpdateCommitState;
end;

procedure TRepoFrame.FileTreeStateClick(Sender: TObject; Node: TTreeNode);
begin
  FlipCommitNode(Node);
end;

procedure TRepoFrame.FileTreeKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
begin
  if (Key = VK_SPACE) and (Shift = []) and (FileTree.Selected <> nil) then
  begin
    FlipCommitNode(FileTree.Selected);
    Key := 0;
  end;
end;

{ The chosen files, from every changed file, not only those the
  filter leaves in the tree; the header's count says how many. }
procedure TRepoFrame.ChosenCommitPaths(AList: TStrings);
var
  i: integer;
begin
  AList.Clear;
  for i := 0 to High(FStats) do
    if (FStats[i].Kind <> ckConflict) and CommitChosen(i) then
      AList.Add(FStats[i].Path);
end;

{ The header's count, the button and the note follow the choice, the
  message, Amend and what the repository is in the middle of. The note
  says why the button is off, when that is not plain to see. }
procedure TRepoFrame.UpdateCommitState;
var
  Chosen, Total, i: integer;
  Whole, Continuing, Busy, Can, Idle, NoWork: boolean;
  Note, Why: string;
begin
  if FCommitPanel = nil then
    Exit;
  FCommitPanel.Visible := FRepo.Root <> '';
  if FRepo.Root = '' then
    Exit;
  Chosen := 0;
  Total := 0;
  for i := 0 to High(FStats) do
    if FStats[i].Kind <> ckConflict then
    begin
      Inc(Total);
      if CommitChosen(i) then
        Inc(Chosen);
    end;
  Whole := (FOperation = 'merging') or (FOperation = 'cherry-picking') or
    (FOperation = 'reverting');
  Continuing := ContinueMode;
  Busy := (FCommitJob <> nil) or (FRemoteJob <> nil);
  { A merge is committed with git's message, filled into an empty field
    once; it goes when the merge does. A squash merge has one too, with
    no operation under way. }
  if (FOperation = 'merging') or FSquashPending then
  begin
    if (FMergeMessage = '') and MessageBlank then
    begin
      FMergeMessage := FRepo.MergeMessage;
      if FMergeMessage <> '' then
        FCommitMemo.Text := FMergeMessage;
    end;
  end
  else if FMergeMessage <> '' then
  begin
    if FCommitMemo.Text = FMergeMessage then
      FCommitMemo.Text := FCommitTemplate;
    FMergeMessage := '';
  end;
  Note := '';
  { Why no commit can be made, for the button's hint. }
  Why := '';
  Can := not Busy;
  if FCommitJob <> nil then
    Why := rsCommitRuns
  else if Busy then
    Why := rsCommitWaits;
  if FRepo.Base <> '' then
  begin
    Note := rsCommitNotHead;
    Why := Note;
    Can := False;
  end
  else if FConflictFiles > 0 then
  begin
    if FConflictFiles = 1 then
      Note := rsCommitConflictOne
    else
      Note := Format(rsCommitConflicts, [FConflictFiles]);
    Why := Note;
    Can := False;
  end
  else if Continuing then
  begin
    { An interactive rebase stopped at a commit to edit says which. }
    Note := '';
    if FOperation = 'rebasing' then
      Note := FRepo.RebaseStoppedAt;
    if Note <> '' then
      Note := Format(rsRebaseEditNote, [Copy(Note, 1, 7)])
    else
      Note := Format(rsContinueNote, [OperationNoun(FOperation)]);
  end
  else if Whole then
    Note := Format(rsCommitWhole, [FOperation])
  else if (Chosen = 0) and not FCommitAmend.Checked then
  begin
    if Total > 0 then
      Note := rsCommitNothing;
    if Total > 0 then
      Why := rsCommitNothing
    else
      Why := rsCommitNothingToDo;
    Can := False;
  end;
  { A rebase left behind by a checkout: a commit on this branch is fine,
    the note says what the Abort button does instead. }
  if (Note = '') and StrayRebase then
    Note := Format(rsStrayRebaseNote, [FRebaseBranch, FBranch]);
  { What .gittan/repo.toml asks of the commit: not on a protected
    branch, a subject of its types. Commit stays on; it is the team's
    rule, not git's. }
  if (Note = '') and not Whole and not Continuing and (FOperation = '') and
    ((Total > 0) or FCommitAmend.Checked or not MessageBlank) then
    Note := CommitConfigNote;
  { What a tick means, while files are ticked, until Don't Show Again. }
  if (Note = '') and not Whole and CommitChoosing and (Chosen > 0) and
    not App.Settings.TickHintHidden then
    Note := rsCommitTickHint;
  if not Continuing and MessageBlank then
  begin
    Can := False;
    if Why = '' then
      Why := rsCommitNeedsMessage;
  end;
  { Nothing to commit and nothing under way: the section folds to its
    header, "Commit · no changes", and unfolds again as changes come,
    unless the user folded or unfolded it meanwhile (CommitHeaderToggle).
    It folds as the changes go, never as the message is emptied: a
    message typed and deleted again in a section the user unfolded
    leaves it open under the caret. }
  NoWork := CommitChoosing and (Total = 0) and (FConflictFiles = 0) and (FOperation = '') and
    (FCommitJob = nil) and not FCommitAmend.Checked and (Note = '');
  Idle := NoWork and MessageBlank;
  if NoWork <> FCommitIdle then
  begin
    FCommitIdle := NoWork;
    { Nor is it folded with the caret in it, to hide what is typed. }
    if Idle and FCommitHeader.Expanded and not FCommitMemo.Focused then
    begin
      FCommitAutoFolded := True;
      FCommitHeader.Expanded := False;
      ShowCommitBox;
    end
    else if not NoWork and FCommitAutoFolded then
    begin
      FCommitAutoFolded := False;
      FCommitHeader.Expanded := True;
      ShowCommitBox;
    end;
  end;
  if CommitChoosing and (Total > 0) then
  begin
    FCommitHeader.Detail := Format(rsCommitCount, [Chosen, Total]);
    if Chosen = 0 then
      FCommitHeader.CheckIndex := checkOff
    else if Chosen = Total then
      FCommitHeader.CheckIndex := checkOn
    else
      FCommitHeader.CheckIndex := checkMixed;
  end
  else
  begin
    if Idle then
      FCommitHeader.Detail := rsCommitNoChanges
    else
      FCommitHeader.Detail := '';
    FCommitHeader.CheckIndex := -1;
  end;
  FChosenCount := Chosen;
  FChoosableCount := Total;
  if FCommitJob <> nil then
    FCommitButton.Caption := rsCommitting
  else if Continuing then
    FCommitButton.Caption := rsContinueButton
  else if FOperation = 'merging' then
    FCommitButton.Caption := rsCommitMergeButton
  else if FCommitAmend.Checked then
    FCommitButton.Caption := rsCommitAmendButton
  else if CommitChoosing and not Whole and (Chosen = 1) then
    FCommitButton.Caption := rsCommitOneFile
  else if CommitChoosing and not Whole and (Chosen > 1) then
    FCommitButton.Caption := Format(rsCommitFiles, [Chosen])
  else
    FCommitButton.Caption := rsCommitButton;
  { "Commit" alone where "Commit 12 Files" has no room. }
  if (FCommitButton.Caption = rsCommitOneFile) or
    (FCommitButton.Caption = Format(rsCommitFiles, [Chosen])) then
    FCommitButton.ShortCaption := rsCommitButton
  else
    FCommitButton.ShortCaption := '';
  FCanCommit := Can;
  FCommitButton.Ready := Can;
  if Can then
    FCommitButton.Hint := ''
  else
    FCommitButton.Hint := Why;
  { git keeps the message of a commit it carries on with. A fetch, pull
    or push leaves the message alone, so it can be written meanwhile;
    Amend waits, since a pull may move HEAD, whose message it reads. }
  FCommitMemo.ReadOnly := (FCommitJob <> nil) or Continuing;
  FCommitMemo.Enabled := not Continuing;
  FCommitAmend.Visible := FOperation = '';
  FCommitAmend.Enabled := not Busy;
  FComposeButton.Visible := FOperation = '';
  FComposeButton.Ready := CanCompose and (FChoosableCount > 0) and not FComposing and
    ((FSplitJob = nil) or FComposeOpen);
  { A merge's commit takes them too, but there the chevron shows only
    with an option on; carrying on with a rebase or a cherry-pick does
    not commit through Commit. }
  FCommitOptions.Visible := not Continuing and ((FOperation = '') or FHasCommitOption);
  FCommitOptions.Enabled := not Busy;
  { Amend's row goes with all that is in it. }
  FCommitTopRow.Visible := FCommitAmend.Visible or FCommitOptions.Visible or
    FSubjectCount.Visible;
  { A squash merge is no operation of git's, and is given up all the
    same: its conflicts leave no other way back. }
  FAbortButton.Visible := ((FOperation <> '') and (FOperation <> 'bisecting')) or
    FSquashPending;
  FAbortButton.Enabled := not Busy;
  FSkipButton.Visible := Continuing;
  FSkipButton.Enabled := not Busy;
  { A gap before the button only with something at its left. }
  if FAbortButton.Visible or FSkipButton.Visible then
    FCommitButton.BorderSpacing.Left := 8
  else
    FCommitButton.BorderSpacing.Left := 0;
  UpdateMessageAction;
  FCommitNote.Text := Note;
  { The conflicts lead on to the first of them. }
  if (FRepo.Base = '') and (FConflictFiles > 0) then
    FCommitNote.Link := Format(rsNextConflictLink, [ShortCutToText(ShortCut(VK_F6, []))])
  else if Note = rsCommitTickHint then
    FCommitNote.Link := rsDontShowAgain
  else
    FCommitNote.Link := '';
  { "Include the files" beside a ticked box and the conflicts beside their
    badge, as the tree draws them, the base beside a branch. }
  FCommitNote.Warn := (FRepo.Base = '') and (FConflictFiles > 0);
  if (Note = rsCommitNotHead) or (Note = Format(rsProtectedBranchNote, [FBranch])) then
    FCommitNote.Glyph := HintBranch
  else
    FCommitNote.Glyph := '';
  if (Note = rsCommitNothing) or (Note = rsCommitTickHint) then
  begin
    FCommitNote.Images := FCheckImages;
    FCommitNote.Icon := checkOn;
  end
  else if FCommitNote.Warn then
  begin
    FCommitNote.Images := TreeImages;
    FCommitNote.Icon := ChangeIcon(ckConflict);
  end
  else
    FCommitNote.Icon := -1;
  FCommitNote.Visible := (Note <> '') and
    not (FTipNoRoom and (Note = rsCommitTickHint));
  UpdateBisectState;
  if FCommitItem <> nil then
    FCommitItem.Enabled := FRepo.Root <> '';
  if FIdentityItem <> nil then
    FIdentityItem.Enabled := FRepo.Root <> '';
end;

{ What repo.toml says of this commit, '' for nothing: the branch is a
  protected one, else the subject is not of the types or scopes it
  lists. }
function TRepoFrame.CommitConfigNote: string;
var
  Subject, Detail: string;
begin
  Result := '';
  if not FHeadDetached and BranchProtected(FRepoConfig, FBranch) then
    Exit(Format(rsProtectedBranchNote, [FBranch]));
  if MessageBlank or (FCommitMemo.Lines.Count = 0) then
    Exit;
  Subject := FCommitMemo.Lines[0];
  case CheckSubject(FRepoConfig, Subject, Detail) of
    scNoType:
      Result := Format(rsSubjectNoType, [FRepoConfig.Types[0],
        string.Join(', ', FRepoConfig.Types)]);
    scUnknownType:
      Result := Format(rsSubjectUnknownType, [Detail, string.Join(', ', FRepoConfig.Types)]);
    scUnknownScope:
      Result := Format(rsSubjectUnknownScope, [Detail, string.Join(', ', FRepoConfig.Scopes)]);
  end;
end;

{ A repo.toml that is no TOML, or cannot be read, leaves its settings
  out: the banner says why, once for each error (AOld the one said
  last), rather than the settings going without a word. }
procedure TRepoFrame.NoteRepoConfigError(const AOld: string);
begin
  if (FRepoConfig.Error <> '') and (FRepoConfig.Error <> AOld) then
    BannerError(rsRepoConfigNotRead, FRepoConfig.Error);
end;

{ Reads .gittan/repo.toml and the picture again, from ApplySnapshot, and
  passes on what changed: the subject's limits, sign-off's default and the template,
  which an untouched field takes. The issue tracker and the protected
  branches are read where they are used. }
procedure TRepoFrame.LoadRepoConfig;
var
  Old: TGittanRepoConfig;
  Blank: boolean;
begin
  Old := FRepoConfig;
  if FRepo.Root = '' then
    FRepoConfig := EmptyRepoConfig
  else
    FRepoConfig := ReadRepoConfig(FRepo.Root);
  { The picture in the status bar's tile, .gittan/icon.png: the same
    bytes decode nothing again. }
  FStatus.SetTileIcon(ReadRepoIcon(FRepo.Root));
  if FRepo.Root = '' then
    Exit;
  NoteRepoConfigError(Old.Error);
  if FRepoConfig.SignOff <> Old.SignOff then
  begin
    FSignOff := FRepo.SignOff(FRepoConfig.SignOff);
    UpdateCommitOptions;
  end;
  if FRepoConfig.Template <> Old.Template then
  begin
    Blank := MessageBlank and (FOperation = '') and not FCommitAmend.Checked and
      (FCommitJob = nil);
    FCommitTemplate := FRepo.CommitTemplate(FRepoConfig.Template);
    if Blank then
      FCommitMemo.Text := FCommitTemplate;
  end;
  if FRepoConfig.SubjectHard = DefaultSubjectHard then
    FSubjectCount.Hint := Format(rsSubjectCountHint, [DefaultSubjectHard])
  else
    FSubjectCount.Hint := Format(rsSubjectCountHintRepo, [FRepoConfig.SubjectHard]);
  UpdateSubjectCount;
end;

procedure TRepoFrame.CommitNoteLink(Sender: TObject);
begin
  if FCommitNote.Text = rsCommitTickHint then
  begin
    App.Settings.TickHintHidden := True;
    App.Settings.Save;
    UpdateCommitState;
  end
  else
    GoToConflict(True);
end;

procedure TRepoFrame.CommitMemoChange(Sender: TObject);
begin
  UpdateSubjectCount;
  UpdateCommitState;
  {$IFDEF LCLCocoa}
  if FCommitMemo.HandleAllocated then
    ShowMemoPlaceholder(FCommitMemo.Handle, FCommitMemo.Lines.Text = '');
  {$ENDIF}
  { The box follows the message's height (FitCommitPanel). }
  if FCommitPanel.Visible and (CommitMemoWanted <> FMemoWanted) then
    LayoutRepoFiles;
end;

procedure TRepoFrame.CommitMemoKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
begin
  if (Key = VK_RETURN) and (ssModifier in Shift) then
  begin
    Key := 0;
    if FCanCommit then
      CommitButtonClick(Sender);
  end;
end;

{ "⌄" alone, or the option that is on ("2 options" for both) before it
  in the accent, so a commit that would be signed off or skip the hooks
  says so in Amend's row. Without Amend in the row (a merge) a bare
  chevron would have a row to itself and say nothing: it shows only
  while an option is on (UpdateCommitState). }
procedure TRepoFrame.UpdateCommitOptions;
var
  Shown: string;
  Count: integer;
begin
  if FCommitOptions = nil then
    Exit;
  Shown := '';
  Count := 0;
  if FSignOff then
  begin
    Shown := rsSignOffShort;
    Inc(Count);
  end;
  if FSkipHooks then
  begin
    Shown := rsSkipHooksShort;
    Inc(Count);
  end;
  { One co-author by first name, "+Ada", while that fits beside
    Amend; more, or a long name, as their count, "+2". }
  if Length(FCoAuthors) = 1 then
  begin
    Shown := Trim(Copy(FCoAuthors[0], 1, Pos(' ', FCoAuthors[0] + ' ') - 1));
    if (Shown = '') or (UTF8Length(Shown) > 8) then
      Shown := Format(rsCoAuthorsShort, [1])
    else
      Shown := Format(rsCoAuthorShort, [Shown]);
    Inc(Count);
  end
  else if Length(FCoAuthors) > 1 then
  begin
    Shown := Format(rsCoAuthorsShort, [Length(FCoAuthors)]);
    Inc(Count);
  end;
  { Two would not fit beside Amend; the menu says which. }
  if Count > 1 then
    Shown := Format(rsCommitOptionsCount, [Count]);
  FHasCommitOption := Shown <> '';
  if Shown = '' then
    FCommitOptions.Caption := rsCommitMore + ' ⌄'
  else
    FCommitOptions.Caption := Shown + ' ⌄';
  if Shown = '' then
    FCommitOptions.Font.Color := Palette.Dim
  else
    FCommitOptions.Font.Color := Palette.Accent;
  UpdateOptionItems;
end;

{ The menu under the label, its items ticked as they are; Sign Off is
  read again, as git config may have changed it from outside. }
procedure TRepoFrame.CommitOptionsClick(Sender: TObject);
var
  At: TPoint;
begin
  if (FRepo.Root = '') or not FCommitOptions.Enabled then
    Exit;
  FSignOff := FRepo.SignOff(FRepoConfig.SignOff);
  FSignOffItem.Checked := FSignOff;
  FSkipHooksItem.Checked := FSkipHooks;
  FCoAuthorsItem.Checked := Length(FCoAuthors) > 0;
  UpdateCommitOptions;
  At := FCommitOptions.ClientToScreen(Point(0, FCommitOptions.Height));
  FCommitOptionsMenu.PopUp(At.X, At.Y);
end;

{ Whether the message field holds nothing of the user's: it is empty,
  or holds commit.template as it was put there, which git too refuses
  to commit unchanged. }
function TRepoFrame.MessageBlank: boolean;
begin
  Result := (Trim(FCommitMemo.Text) = '') or ((FCommitTemplate <> '') and
    (Trim(AdjustLineBreaks(FCommitMemo.Text)) = Trim(AdjustLineBreaks(FCommitTemplate))));
end;

{ Commit > Sign Off and Skip Hooks, ticked as the options are. }
procedure TRepoFrame.UpdateOptionItems;
begin
  if FSignOffMenuItem = nil then
    Exit;
  FSignOffMenuItem.Checked := FSignOff;
  FSkipHooksMenuItem.Checked := FSkipHooks;
  FCoAuthorsMenuItem.Checked := Length(FCoAuthors) > 0;
  FSignOffMenuItem.Enabled := (FRepo <> nil) and (FRepo.Root <> '');
  FSkipHooksMenuItem.Enabled := FSignOffMenuItem.Enabled;
  FCoAuthorsMenuItem.Enabled := FSignOffMenuItem.Enabled;
end;

procedure TRepoFrame.SignOffItemClick(Sender: TObject);
begin
  if not FRepo.SetSignOff(not FSignOff, FRepoConfig.SignOff) then
    StatusNote(FRepo.Error, True);
  FSignOff := FRepo.SignOff(FRepoConfig.SignOff);
  UpdateCommitOptions;
end;

procedure TRepoFrame.SkipHooksItemClick(Sender: TObject);
begin
  FSkipHooks := not FSkipHooks;
  FSkipHooksSet := True;
  UpdateCommitOptions;
end;

{ The co-authors dialog, with the people credited before and the
  repository's recent authors to tick, the user's own identity left
  out; the people ticked are remembered for the next time. }
procedure TRepoFrame.CoAuthorsItemClick(Sender: TObject);
var
  Known, Recent: TStringArray;
  Me, S: string;
  i: integer;
begin
  if (FRepo = nil) or (FRepo.Root = '') then
    Exit;
  Me := FRepo.UserName + ' <' + FRepo.UserEmail + '>';
  Known := nil;
  for S in App.Settings.CoAuthors do
    if S <> Me then
    begin
      SetLength(Known, Length(Known) + 1);
      Known[High(Known)] := S;
    end;
  Recent := FRepo.RecentAuthors;
  for i := 0 to High(Recent) do
    if Recent[i] <> Me then
    begin
      SetLength(Known, Length(Known) + 1);
      Known[High(Known)] := Recent[i];
    end;
  if not ChooseCoAuthors(FCoAuthors, Known) then
    Exit;
  FCoAuthorsSet := True;
  for i := High(FCoAuthors) downto 0 do
    App.Settings.AddCoAuthor(FCoAuthors[i]);
  UpdateCommitOptions;
end;

{ Amend takes HEAD's message into an empty field, and gives it back
  when it is turned off unchanged. }
procedure TRepoFrame.CommitAmendClick(Sender: TObject);
var
  Message: string;
begin
  if FCommitAmend.Checked then
  begin
    if MessageBlank and FRepo.HeadMessage(Message) then
    begin
      FCommitMemo.Text := Message;
      FAmendMessage := FCommitMemo.Text;
    end;
  end
  else if (FAmendMessage <> '') and (FCommitMemo.Text = FAmendMessage) then
    FCommitMemo.Text := FCommitTemplate;
  if not FCommitAmend.Checked then
    FAmendMessage := '';
  UpdateCommitState;
end;

{ The button is clicked while no commit can be made too: its hint says
  why, and without a message the click goes to the message field. }
procedure TRepoFrame.CommitButtonClick(Sender: TObject);
begin
  if not FCanCommit then
  begin
    if MessageBlank and FCommitMemo.CanFocus then
      FCommitMemo.SetFocus;
    Exit;
  end;
  if ContinueMode then
    ContinueOperationClick
  else
    StartCommit;
end;

{ Commit > Commit: the section unfolded and the message field focused. }
procedure TRepoFrame.MenuCommitClick(Sender: TObject);
begin
  if FRepo.Root = '' then
    Exit;
  if not FCommitHeader.Expanded then
  begin
    FCommitHeader.Expanded := True;
    CommitHeaderToggle(nil);
  end;
  if FCommitMemo.CanFocus then
  begin
    FCommitMemo.SetFocus;
    FCommitMemo.SelStart := Length(FCommitMemo.Text);
  end;
end;

{ The signing goes with the identity, at the same scope; what was found
  of the commits' signatures is forgotten, since an allowed signers
  file set up now may verify what could not be checked before. }
function TRepoFrame.EditIdentity: boolean;
var
  Who, Mail, WasMail, Error: string;
  Local, SigningChanged: boolean;
  Signing, WasSigning: TGittanSigningSetup;
begin
  Who := FRepo.UserName;
  Mail := FRepo.UserEmail;
  Local := FRepo.HasLocalIdentity;
  Signing := ReadSigningSetup(FRepo.Root);
  WasSigning := Signing;
  WasMail := Mail;
  Result := ChooseIdentity(Who, Mail, Local, Signing, FRepo.Root, SigningChanged);
  if not Result then
    Exit;
  Result := FRepo.SetIdentity(Who, Mail, not Local);
  if not Result then
  begin
    StatusNote(FRepo.Error, True);
    Exit;
  end;
  { Signing left as it was is not written, at a change of scope either:
    git may sign with a key it picks by the e-mail, or sign commits and
    not tags, which the dialog's setup would replace, and off here alone
    would become off everywhere. }
  if SigningChanged then
  begin
    Result := WriteSigningSetup(FRepo.Root, Signing, Mail, Local, Error);
    if not Result then
      StatusNote(Error, True);
  end
  { The SSH key set, not one the dialog picked for an empty field, goes
    under the e-mail in the allowed signers file, or commits made under
    it would not verify; the dialog's Test says that Save does so. }
  else if WasSigning.Sign and (WasSigning.Format = sfSsh) and (WasSigning.Key <> '') and
    not EnsureAllowedSigner(FRepo.Root, Mail, WasSigning.Key, Error) then
  begin
    { The identity was saved; only a new e-mail needs the line. }
    Result := Mail = WasMail;
    StatusNote(Error, True);
  end;
  FSignCache.Clear;
  CommitHeaderEnter(nil);
end;

{ git refuses to commit without a name and an e-mail; a fresh machine
  has neither, so they are asked for once, kept in the global config as
  git itself would tell one to unless the repository is to have its
  own. }
function TRepoFrame.EnsureIdentity: boolean;
begin
  if (FRepo.UserName <> '') and (FRepo.UserEmail <> '') then
    Exit(True);
  Result := EditIdentity;
end;

procedure TRepoFrame.IdentityClick(Sender: TObject);
begin
  if FRepo.Root <> '' then
    EditIdentity;
end;

{ The hint over the person says who commits; read as the mouse comes
  in, so a change made with git outside is seen too, in one git call
  (ReadCommitterSetup), since the mouse comes in often. }
procedure TRepoFrame.CommitHeaderEnter(Sender: TObject);
var
  Where: string;
  Committer: TGittanCommitter;
begin
  Committer := ReadCommitterSetup(FRepo.Root);
  if (Committer.Name = '') or (Committer.Email = '') then
    FCommitHeader.PersonHint := rsIdentityNone
  else
  begin
    Where := '';
    if Committer.Local then
      Where := rsIdentityHintLocal;
    if Committer.Sign then
      Where := Where + Format(rsIdentityHintSigns, [SignFormatName(Committer.Format)]);
    FCommitHeader.PersonHint := Format(rsIdentityHint, [Committer.Name, Committer.Email, Where]);
  end;
end;

function TRepoFrame.CommitterLine: string;
var
  Where: string;
  Committer: TGittanCommitter;
begin
  Committer := ReadCommitterSetup(FRepo.Root);
  if (Committer.Name = '') or (Committer.Email = '') then
    Exit(rsCommitterNone);
  Where := '';
  if Committer.Local then
    Where := rsIdentityHintLocal;
  if Committer.Sign then
    Where := Where + Format(rsIdentityHintSigns, [SignFormatName(Committer.Format)]);
  Result := Format(rsCommitterLine, [Committer.Name, Committer.Email, Where]);
end;

function TRepoFrame.ComposeWho: string;
begin
  EditIdentity;
  Result := CommitterLine;
end;

procedure TRepoFrame.StartCommit;
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Options: TGittanCommitOptions;
  Err, Msg, Stale: string;
  Planned, Skip, Sign, Retried: boolean;
  Co: TStringArray;
  Held: TStringList;
begin
  { Commit Again of a planned commit that failed is held to the plan
    as the commit was: Commit All itself is over by then. It is made
    with the Skip Hooks and co-authors it was made with, which the end
    of Commit All took off the More menu; those there are left as they
    are, also when it does not start. }
  Planned := FComposing or FRetryPlanned;
  if FRetryPlanned and not FComposing then
  begin
    Skip := FRetrySkipHooks;
    Co := Copy(FRetryCoAuthors);
  end
  else if FComposing then
  begin
    { One of Commit All's: as they were when it was pressed. }
    Skip := FComposeSkipHooks;
    Co := Copy(FComposeCoAuthors);
  end
  else
  begin
    Skip := FSkipHooks;
    Co := Copy(FCoAuthors);
  end;
  { Sign Off as the plan was approved with, for its commits and for
    Commit Again of one that failed; the menu's for any other. }
  Sign := FSignOff;
  if FComposing then
    Sign := FComposeSignOff
  else if FRetryPlanned then
    Sign := FRetrySignOff;
  Retried := FRetryPlanned and not FComposing;
  FRetryPlanned := False;
  if (FCommitJob <> nil) or (FRemoteJob <> nil) or not FCanCommit or
    not EnsureIdentity then
    Exit;
  { The message is read once, before the questions below: a Write Commit
    Message that ends while one is open would put another in the memo,
    and the commit would go with a text the user did not see. }
  Msg := FCommitMemo.Text;
  Held := nil;
  Paths := TStringList.Create;
  try
    { A.txt is not a.txt to what looks a path up in the list. }
    Paths.UseLocale := False;
    Paths.CaseSensitive := True;
    ChosenCommitPaths(Paths);
    if not LockedCommitAsk(Paths, FCommitAmend.Checked) then
      Exit;
    { One of Commit All's: not if its files changed since it was laid
      out, or another branch was checked out, while the question above
      was open. ComposeNext stops then. }
    if Planned and not ComposeAsSeen(Paths) then
    begin
      if not FComposing then
        StatusNote(rsRetryStale, True);
      Exit;
    end;
    { The files with changes left out go in as their text without them
      (see umain.leaveout.inc). Those Show in Commit Section left out
      are all still there, or the commit is not made: one edited since
      would go in with its file under the plan's message. Said once, so
      Commit again takes the file as the change view now shows it. A
      refresh that dropped one from FLeftOut stops it the same way. }
    Stale := '';
    if not Planned then
      Held := ShownHeld(Paths, Stale);
    if Stale <> '' then
    begin
      DropShown(Stale);
      Exit;
    end;
    if not CommitParts(Paths, Parts, Err, False, Held, @Stale) then
    begin
      if Stale <> '' then
        DropShown(Stale)
      else
        BannerError(rsCommitFailed, Err);
      Exit;
    end;
    { An extension may stop the commit (commit.before). }
    if ExtListens('commit.before') then
    begin
      if not ExtFire('commit.before',
        TJSONObject.Create(['message', WithCoAuthors(Msg, Co),
        'paths', ListJson(Paths), 'amend', FCommitAmend.Checked])) then
        Exit;
      { A listener may have shown an alert, which leaves the same time
        for an edit as the question did: a file without changes left
        out goes in as it is on disk. }
      if Planned and not ComposeAsSeen(Paths) then
      begin
        if not FComposing then
          StatusNote(rsRetryStale, True);
        Exit;
      end;
      { So does one with changes left out: its text is read again, as
        the check above found it, not as it was before the alert, and
        what a refresh meanwhile dropped from FLeftOut is looked at
        again. }
      if not Planned then
      begin
        Held.Free;
        Held := ShownHeld(Paths, Stale);
        if Stale <> '' then
        begin
          DropShown(Stale);
          Exit;
        end;
      end;
      if not CommitParts(Paths, Parts, Err, False, Held, @Stale) then
      begin
        if Stale <> '' then
          DropShown(Stale)
        else
          BannerError(rsCommitFailed, Err);
        Exit;
      end;
    end;
    Options := [];
    if Sign then
      Include(Options, coSignOff);
    if Skip then
      Include(Options, coNoVerify);
    { One of Commit All's takes its files alone: a merge begun since
      it was laid out would make it a commit of the whole index. }
    if Planned then
      Include(Options, coNoOperation);
    FCommitWhole := FRepo.Operation <> '';
    FCommitJob := TGittanCommitJob.Create(FRepo.Root, WithCoAuthors(Msg, Co),
      Paths, FCommitAmend.Checked, Parts, Options);
    FCommitJob.Draft := Msg;
    { Set with the job it is for, so a commit that did not start leaves
      no Commit Again behind for the next job's end. }
    FCommitRetried := Retried;
    if Planned then
      FPlannedCoAuthors := Copy(Co)
    else
      FPlannedCoAuthors := nil;
    { And on the branch the plan was agreed to for, which the job asks
      about itself as it starts. }
    if Planned then
    begin
      FCommitJob.OnBranch := FComposeBranch;
      FCommitJob.OnHead := FComposeHead;
      { And with its files as ComposeAsSeen just found them, which the
        job looks at again once it has read them. }
      FCommitJob.Seen := Copy(FComposeChecked);
    end;
  finally
    Held.Free;
    Paths.Free;
  end;
  FCommitJob.OnDone := @CommitJobDone;
  { What an agent writes is for the files as they were before it. }
  AbandonMessageJob;
  HoldWatcher;
  FCommitJob.Start;
  FStatus.ShowBusy(rsCommitting);
  UpdateCommitState;
  UpdateRemoteItems;
end;

{ The ticked files committed as a fixup of ACommit, as StartCommit
  commits them, with "fixup! <subject>" as the message, which git's
  autosquash and the interactive rebase's dialog read (AutosquashSteps
  in gittan.rebase). The message being written stays in the memo. Not
  while Amend is ticked, which the next commit would then amend the
  fixup with, nor while a file is still in conflict. }
procedure TRepoFrame.StartFixupCommit(const ACommit: TGittanGraphCommit);
var
  Paths: TStringList;
  Parts: TGittanCommitParts;
  Options: TGittanCommitOptions;
  Err: string;
begin
  if (FCommitJob <> nil) or (FRemoteJob <> nil) or RepoBusy or not CommitChoosing or
    (FChosenCount = 0) or FCommitAmend.Checked or (FConflictFiles > 0) or
    not EnsureIdentity then
    Exit;
  Paths := TStringList.Create;
  try
    ChosenCommitPaths(Paths);
    if (Paths.Count = 0) or not LockedCommitAsk(Paths, False) then
      Exit;
    if not CommitParts(Paths, Parts, Err) then
    begin
      BannerError(rsCommitFailed, Err);
      Exit;
    end;
    { An extension may stop a fixup commit as it may any other. }
    if ExtListens('commit.before') and not ExtFire('commit.before',
      TJSONObject.Create(['message', 'fixup! ' + ACommit.Subject, 'paths', ListJson(Paths),
      'amend', False])) then
      Exit;
    Options := [];
    if FSignOff then
      Include(Options, coSignOff);
    if FSkipHooks then
      Include(Options, coNoVerify);
    FCommitJob := TGittanCommitJob.Create(FRepo.Root, 'fixup! ' + ACommit.Subject, Paths,
      False, Parts, Options);
  finally
    Paths.Free;
  end;
  FFixupJob := FCommitJob;
  FFixupHash := ACommit.Hash;
  FFixupShort := ACommit.Short;
  if Length(ACommit.Parents) > 0 then
    FFixupParent := ACommit.Parents[0]
  else
    FFixupParent := '';
  FCommitJob.OnDone := @CommitJobDone;
  { What an agent writes is for the files as they were before it. }
  AbandonMessageJob;
  HoldWatcher;
  FCommitJob.Start;
  FStatus.ShowBusy(rsCommitting);
  UpdateCommitState;
  UpdateRemoteItems;
end;

{ Fold It In in the banner of a fixup commit: the interactive rebase
  from the parent of the commit fixed up, which puts the fixup after
  it; only while HEAD still has the fixup (a branch switched to since
  may have the commit fixed up without it). }
procedure TRepoFrame.FixupFoldClick(Sender: TObject);
begin
  if (FFixupParent <> '') and (FFixupId <> '') and FRepo.IsAncestor(FFixupId, 'HEAD') then
    RebaseInteractiveAsk(FFixupParent, Copy(FFixupParent, 1, 7), False);
end;

{ Done: on success the message, Amend and the flips go, and the tree
  shows what is left; on failure all stay, and git's reason (a hook's
  output, say) is shown in full. The job is freed from the message loop,
  since its notification comes from inside Execute. A fixup commit
  leaves the message, Amend and the options alone, and offers the
  rebase that folds it in. }
procedure TRepoFrame.CommitJobDone(Sender: TObject);
var
  Job: TGittanCommitJob;
  Subject: string;
  Amended, Fixup, Moved, Merges, HistoryChanged, Retried: boolean;
  Steps: TGittanRebaseSteps;
  i, k: integer;
begin
  Job := TGittanCommitJob(Sender);
  if Job <> FCommitJob then
    Exit;
  FCommitJob := nil;
  { For this job alone: a fixup or a move to a branch that ends later
    is no Commit Again. }
  Retried := FCommitRetried;
  FCommitRetried := False;
  Fixup := Job = FFixupJob;
  FFixupJob := nil;
  MarkNews;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  { Changes moved to a new branch (umain.tobranch.inc) leave the
    message alone unless it was theirs, and the ticks of the other
    files. }
  Moved := Job.Branch <> '';
  Amended := FCommitAmend.Checked and not Moved;
  { Not after a merge's commit, which wrote every file of the index:
    one not chosen may be another in the new HEAD. }
  if Job.Ok and not Moved and not Amended and not FCommitWhole then
    CarryComposeMemos(Job.Id, Job.Parent);
  { A failure's notice still open tells of a commit before this one:
    its Commit Again would be made as that one was, planned or not.
    So does one written but not as asked (Job.Id set, Job.Ok false, as
    when the check after it fails): only a refusal that made no commit
    keeps the notice. }
  if (Job.Ok or (Job.Id <> '')) and FNoticeCommit then
  begin
    if FNotice.Visible and not FNotice.Busy then
      FNotice.Close;
    FNoticeCommit := False;
  end;
  if Job.Ok then
  begin
    { The job's: the field may have been changed since. }
    Subject := Trim(Job.Message);
    if Pos(#10, Subject) > 0 then
      Subject := TrimRight(Copy(Subject, 1, Pos(#10, Subject) - 1));
    if not Fixup and (not Moved or FMoveUsedMemo) then
    begin
      { commit.template may have changed since the repository opened. }
      FCommitTemplate := FRepo.CommitTemplate(FRepoConfig.Template);
      { Not a message Write Commit Message put in while a question of
        StartCommit was open, after the commit had read its own. }
      if (Job.Draft = '') or (FCommitMemo.Text = Job.Draft) then
        FCommitMemo.Text := FCommitTemplate;
      FCommitAmend.Checked := False;
      FAmendMessage := '';
      FMergeMessage := '';
      { Skip Hooks and the co-authors are for one commit, or for every
        commit of the plan that Commit All makes. Commit Again of a
        planned commit was made with its own (FRetrySkipHooks,
        FRetryCoAuthors): those of the More menu are left, but for the
        plan's, which the failure of its first commit left on. }
      if FComposing then
      begin
        if FComposeLeft = 0 then
          ComposeOptionsBack;
      end
      else if Retried then
        ComposeOptionsBack
      else
      begin
        FSkipHooks := False;
        FCoAuthors := nil;
      end;
      UpdateCommitOptions;
    end;
    if Moved then
      for i := 0 to Job.Paths.Count - 1 do
      begin
        k := FCommitOn.IndexOf(Job.Paths[i]);
        if k >= 0 then
          FCommitOn.Delete(k);
        k := FCommitOff.IndexOf(Job.Paths[i]);
        if k >= 0 then
          FCommitOff.Delete(k);
        FLeftOut.Clear(Job.Paths[i]);
        ShownTouched(Job.Paths[i]);
      end
    else
    begin
      FCommitOn.Clear;
      FCommitOff.Clear;
      FLeftOut.ClearAll;
      FShownPaths := nil;
      FShownKept := nil;
    end;
  end
  else
    FStatus.ShowMessage('', stNormal, 0);
  if ExtListens('commit.after') then
  begin
    if Job.Ok then
      ExtEmit('commit.after', TJSONObject.Create(['ok', True, 'error', '',
        'id', Job.Id, 'amend', Amended]))
    { One written but not as asked keeps its id; '?' is one git could
      not name, said as none. }
    else if Job.Id <> '?' then
      ExtEmit('commit.after', TJSONObject.Create(['ok', False, 'error', Job.Error,
        'id', Job.Id, 'amend', Amended]))
    else
      ExtEmit('commit.after', TJSONObject.Create(['ok', False, 'error', Job.Error, 'id', '',
        'amend', Amended]));
  end;
  { The history or time-lapse of a file the commit took is done with:
    the summary comes instead, as for the change view of one. }
  HistoryChanged := (FView = gvHistory) and (FHistoryPath <> '') and
    IsChangedPath(FHistoryPath);
  RefreshRepository;
  if Job.Ok and HistoryChanged and (FView = gvHistory) and not IsChangedPath(FHistoryPath) then
    ShowSummary;
  UpdateCommitState;
  { A commit of the user's that left nothing to commit gets a check
    mark after "no changes" for a moment; a tree made clean another way
    (a refresh, a checkout, a stash) gets none, and neither does one
    whose status could not be read after it (FStatsOk), whose "no
    changes" only says that nothing was read. }
  if Job.Ok and not Moved and not Fixup and FStatsOk and
    (FCommitHeader.Detail = rsCommitNoChanges) then
    FCommitHeader.Confirm;
  UpdateRemoteItems;
  { Commit Again in the notice would commit here, not move. }
  if not Job.Ok and Moved then
    BannerError(rsToBranchMoveFailed, Job.Error)
  { A commit made but not as asked (a merge begun meanwhile went into
    it): nothing to commit again. }
  else if not Job.Ok and (Job.Id <> '') then
    BannerError(rsCommitFailed, Job.Error)
  else if not Job.Ok then
    ShowCommitFailure(Job.Error, coNoOperation in Job.Options)
  else if Moved then
    MoveToBranchDone(Job)
  else if Fixup then
  begin
    FStatus.ShowMessage('', stNormal, 0);
    FFixupId := Job.Id;
    { Folded in by the interactive rebase, which takes no merges. }
    if (FFixupParent <> '') and (not FRepo.RebaseSteps(FFixupParent, Steps, Merges) or
      Merges) then
      FFixupParent := '';
    if FFixupParent <> '' then
      FBanner.AddAction(Format(rsFixupCommitted, [FFixupShort]), Job.Message, bkSuccess,
        BannerActionSeconds, rsFixupFold, @FixupFoldClick)
    else
      StatusNote(Format(rsCommitted, [Copy(Job.Id, 1, 7), Job.Message]));
  end
  { One of those Commit All makes: the status bar says it, and once
    the plan is made ComposeEnd offers the push or pull for the last
    one, as Push and Pull are dimmed while Commit All runs. }
  else if FComposing then
    StatusNote(Format(rsCommitted, [Copy(Job.Id, 1, 7), Subject]))
  { Otherwise the banner offers the push or pull (OfferCommitRemote), or
    the status bar says it. }
  else if Amended or not OfferCommitRemote(Job.Id, Subject) then
    StatusNote(Format(rsCommitted, [Copy(Job.Id, 1, 7), Subject]));
  if Job.Ok and (Job.Note <> '') then
    BannerError(rsCommitIndexStale, Job.Note);
  { A fetch, pull or push that waited for the background fetch and then
    for this commit; last, so its busy note is not written over. One
    that waits goes with a commit that failed, also when the background
    fetch still runs: a push would go without the commit, and its end
    close the notice that says why. One of Commit All's, the last one
    too, leaves it waiting for ComposeEnd: that runs it once the plan is
    made, or drops it when the plan stops short, which it may still do
    after its last commit (a status not read). }
  if FPendingRemote and not Job.Ok then
  begin
    DropPendingRemote;
    StatusNote(rsWaitingDropped, True);
  end
  else if FPendingRemote and (FAutoFetchJob = nil) and not FComposing then
    RunPendingRemote;
  { Commit All goes on with the plan's next commit, once this one's
    events are done with. }
  if FComposing then
    if Job.Ok and not Moved and not Fixup then
    begin
      Inc(FComposeMade);
      { HEAD moved with the plan's own commit, not from outside. }
      FComposeHead := Job.Id;
      FComposeSubject := Subject;
      Application.QueueAsyncCall(@ComposeNextAsync, 0);
    end
    else
    begin
      { A commit that failed ends Commit All, with the options that were
        kept for the commits after it. Commit Again makes it with those
        it was made with (FRetrySkipHooks, FRetryCoAuthors): those
        StartCommit gave it, not the More menu's, which stays enabled
        while it runs. }
      FComposing := False;
      FComposeAgreed := nil;
      { No ComposeEnd follows to run it: the plan stopped short. }
      if FPendingRemote then
      begin
        DropPendingRemote;
        StatusNote(rsComposeWaitingDropped, True);
      end;
      FRetrySkipHooks := coNoVerify in Job.Options;
      FRetrySignOff := coSignOff in Job.Options;
      FRetryCoAuthors := Copy(FPlannedCoAuthors);
      if FComposeMade > 0 then
      begin
        ComposeOptionsBack;
        UpdateCommitOptions;
      end;
      { Compose... and the menu items were dimmed for Commit All, and
        UpdateCommitState ran above while FComposing still held; so
        were Fetch, Pull and Push. }
      UpdateSplitItem;
      UpdateRemoteItems;
    end;
end;

procedure TRepoFrame.ShowCommitFailure(const AError: string; APlanned: boolean);
begin
  FNoticeCommit := True;
  FNoticePlanned := APlanned;
  FStatus.ShowMessage(rsCommitFailed, stBad, StatusErrorSeconds);
  FNotice.DetailFont.Assign(Edit.Font);
  FNotice.Popup(rsCommitFailed, AError, False, nkBad);
  MarkNews;
  FNotice.SetButtons([rsCommitAgain, rsCopyOutput]);
end;

{ A commit is never broken off: one still running when the repository
  changes goes on in FDroppedCommits, and quitting waits for it and for
  those. The message of one that was made is no draft any more. }
procedure TRepoFrame.StopCommitJob(AWait: boolean);
var
  Job: TGittanCommitJob;
  i: integer;
begin
  if AWait then
  begin
    { Stop's wait lets queued calls through: another dropped job's
      DroppedCommitDone would take it out of the list being walked, and
      FCommitJob's CommitDone refresh the repository being closed. }
    for i := 0 to FDroppedCommits.Count - 1 do
      TGittanCommitJob(FDroppedCommits[i]).OnDone := nil;
    if FCommitJob <> nil then
      FCommitJob.OnDone := nil;
    for i := 0 to FDroppedCommits.Count - 1 do
    begin
      Job := TGittanCommitJob(FDroppedCommits[i]);
      Job.Stop(True);
      ForgetCommitted(Job);
      Job.Free;
    end;
    FDroppedCommits.Clear;
  end;
  if FCommitJob = nil then
    Exit;
  FCommitJob.Stop(AWait);
  if AWait then
  begin
    ForgetCommitted(FCommitJob);
    FCommitJob.Free;
  end
  else
  begin
    FCommitJob.OnDone := @DroppedCommitDone;
    FDroppedCommits.Add(FCommitJob);
  end;
  { Freed now or later: a job made at its address is no fixup, and the
    next job is no Commit Again. }
  if FFixupJob = FCommitJob then
    FFixupJob := nil;
  FCommitRetried := False;
  FCommitJob := nil;
end;

{ A commit that ends after its repository was left: its message was
  saved as the draft when it was left, and may be in the field again
  when the repository was opened again since. Kept out of FBlameZombies
  until now, since freeing a finished job drops its notification. }
procedure TRepoFrame.DroppedCommitDone(Sender: TObject);
var
  Job: TGittanCommitJob;
begin
  Job := TGittanCommitJob(Sender);
  FDroppedCommits.Remove(Job);
  ForgetCommitted(Job);
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
end;

{ Clears the draft slot and the field where they still hold the message
  AJob committed, the field back to the template. The field's text is
  compared, without the Co-authored-by lines the commit added. }
procedure TRepoFrame.ForgetCommitted(AJob: TGittanCommitJob);

  function Same(const AText: string): boolean;
  var
    Committed: string;
  begin
    Committed := AJob.Draft;
    if Committed = '' then
      Committed := AJob.Message;
    Result := Trim(AdjustLineBreaks(AText)) = Trim(AdjustLineBreaks(Committed));
  end;

begin
  if not AJob.Ok then
    Exit;
  if Same(App.Settings.CommitDraftFor(AJob.Root)) then
    App.Settings.SetCommitDraft(AJob.Root, '');
  if (FCommitMemo <> nil) and (FCommitDraftFor = AJob.Root) and
    Same(FCommitMemo.Text) then
    FCommitMemo.Text := FCommitTemplate;
end;

{ The message is kept as the draft of the repository it was written in,
  one per repository, so every tab's outlasts a quit; an empty field
  drops that repository's alone. }
procedure TRepoFrame.SaveCommitDraft;
begin
  if (FCommitMemo = nil) or (FCommitDraftFor = '') then
    Exit;
  if not MessageBlank then
    App.Settings.SetCommitDraft(FCommitDraftFor, FCommitMemo.Text)
  else
    App.Settings.SetCommitDraft(FCommitDraftFor, '');
end;

{ After a repository is opened: its draft, if the slot holds one, and
  nothing chosen by hand. }
procedure TRepoFrame.LoadCommitDraft;
begin
  FCommitOn.Clear;
  FCommitOff.Clear;
  FCommitAmend.Checked := False;
  FAmendMessage := '';
  FMergeMessage := '';
  FCommitDraftFor := FRepo.Root;
  FSignOff := FRepo.SignOff(FRepoConfig.SignOff);
  FSkipHooks := False;
  FCoAuthors := nil;
  UpdateCommitOptions;
  { commit.template (or repo.toml's) fills a field with no draft, as
    git's editor would. }
  FCommitTemplate := FRepo.CommitTemplate(FRepoConfig.Template);
  if (FRepo.Root <> '') and (App.Settings.CommitDraftFor(FRepo.Root) <> '') then
    FCommitMemo.Text := App.Settings.CommitDraftFor(FRepo.Root)
  else
    FCommitMemo.Text := FCommitTemplate;
  UpdateCommitState;
end;
