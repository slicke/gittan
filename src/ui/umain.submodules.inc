{ ---------------------------------------------------------------------------
  The Submodules section
  ---------------------------------------------------------------------------
  Under the Config section sits one for the submodules .gitmodules
  names (gittan.submodules), built like it: a header that folds,
  remembered in the settings, over a tree, hidden while there is nothing
  to list. A row is the submodule's path, less the folder they all are
  in, with the folder icon (dotted when git status reports it changed,
  its checkout moved off the recorded commit) and, once its job is done,
  a pill at the right end with what its remote holds against the
  recorded commit: "↓3" for three commits the recorded one lacks, "↓"
  for commits not fetched yet, "↑2" for a recorded commit past the
  remote, "!" when the remote could not be asked. One TGittanSubmoduleJob
  per submodule asks the remote with ls-remote, so nothing is fetched;
  the jobs run when the list or the recorded commits change, on
  View > Refresh, and SubmodulePoll after the last job of a round
  (FSubTimer), keeping the rows meanwhile. A click shows the submodule's
  page (gittan.subpage, in the summary's box under the file header)
  through ShowSubmodule: its URL and branch, a card with what the remote
  holds, the recorded, checked out and remote commits, and the remote's
  new commits when the submodule has them. A submodule git status
  reports changed is shown the same way from its row in the summary or
  its node in the file tree, the page then with a card for how it moved
  (CompareSubmodule) and the commits it moved by. Repository > Submodules and the section's menu update, sync and add
  submodules (at the end of this file). }
procedure TRepoFrame.SetupSubmodules;

  function AddItem(const ACaption: string; AClick: TNotifyEvent): TMenuItem;
  begin
    Result := TMenuItem.Create(FSubPopup);
    Result.Caption := ACaption;
    Result.OnClick := AClick;
    FSubPopup.Items.Add(Result);
  end;

begin
  FSubUpdatePill := -1;
  FSubJobs := TList.Create;
  FSubTimer := TTimer.Create(Self);
  FSubTimer.Enabled := False;
  FSubTimer.Interval := SubmodulePoll;
  FSubTimer.OnTimer := @SubTimerTimer;
  FSubPanel := TPanel.Create(Self);
  FSubPanel.BevelOuter := bvNone;
  FSubPanel.Caption := '';
  FSubPanel.Align := alBottom;
  FSubPanel.Visible := False;
  { Below the Config section: alBottom puts the lower Top lower. }
  FSubPanel.Top := FRepoPanel.Top + FRepoPanel.Height + 1;
  FSubPanel.Parent := FTreePanel;
  FSubHeader := TGittanSectionHeader.Create(Self);
  FSubHeader.Title := rsSubmodules;
  FSubHeader.Align := alTop;
  FSubHeader.Expanded := True;
  FSubHeader.OnToggle := @RepoHeaderToggle;
  FSubHeader.Parent := FSubPanel;
  FSubTree := TTreeView.Create(Self);
  FSubTree.BorderStyle := bsNone;
  FSubTree.Images := TreeImages;
  FSubTree.ReadOnly := True;
  { A flat list: no row has a fold arrow to keep room for. }
  FSubTree.Options := FileTree.Options - [tvoShowRoot, tvoAutoItemHeight];
  { The pills stand at the right edge, so the rows do not scroll sideways. }
  FSubTree.ScrollBars := ssAutoVertical;
  FSubTree.OnAdvancedCustomDrawItem := @SubTreeAdvancedCustomDrawItem;
  FSubTree.OnSelectionChanged := @SubTreeSelectionChanged;
  FSubTree.ShowHint := True;
  FSubTree.OnMouseMove := @SubTreeMouseMove;
  FSubTree.OnMouseLeave := @FileTreeMouseLeave;
  FSubTree.Align := alClient;
  { The icons under the header's chevron, the names under its title. }
  FSubTree.BorderSpacing.Left := 4;
  FSubTree.Parent := FSubPanel;
  { A right click selects the row, so the menu acts on the one shown. }
  FSubPopup := TPopupMenu.Create(Self);
  FSubPopup.OnPopup := @SubPopupPopup;
  FSubUpdateItem := AddItem(rsSubUpdateItem, @MenuSubUpdateClick);
  FSubSyncItem := AddItem(rsSubSyncItem, @MenuSubSyncClick);
  AddItem('-', nil);
  FSubOpenItem := AddItem(rsSubOpenItem, @MenuSubOpenClick);
  AddItem(rsCopyPath, @MenuSubCopyPathClick);
  FSubTree.PopupMenu := FSubPopup;
  { The Config section was colored before this header existed. }
  ColorRepoHeader;
end;

{ What the jobs depend on: the submodules with their recorded commits
  and branches, and whether git status reports each one changed, which
  it does when its checkout moved. }
function TRepoFrame.SubmoduleKey: string;
var
  i, j: integer;
begin
  Result := FRepo.Root;
  for i := 0 to High(FSubmodules) do
  begin
    Result := Result + #0 + FSubmodules[i].Path + #1 + FSubmodules[i].Recorded +
      #1 + FSubmodules[i].Branch + #1 + FSubmodules[i].Url;
    j := StatIndexOf(FSubmodules[i].Path);
    if j >= 0 then
      Result := Result + #1 + IntToStr(Ord(FStats[j].Kind));
  end;
end;

{ Lists the submodules again (from ApplySnapshot, so the watcher keeps
  them current) and starts the jobs when what they depend on changed. }
procedure TRepoFrame.FillSubmodules;
var
  List: TGittanSubmodules;
  Err, FromSide, ToSide: string;
  i, j: integer;
  Behind, WasBehind: boolean;
begin
  if not ListSubmodules(FRepo.Root, List, Err) then
    List := nil;
  WasBehind := False;
  for i := 0 to High(FSubChanges) do
    WasBehind := WasBehind or FSubChanges[i].LeftBehind;
  FSubmodules := List;
  Behind := False;
  { Only the changed ones are compared; that reads the submodule alone. }
  FRepo.DiffSides(FromSide, ToSide);
  SetLength(FSubChanges, Length(FSubmodules));
  for i := 0 to High(FSubmodules) do
  begin
    if IsChangedPath(FSubmodules[i].Path) then
      FSubChanges[i] := CompareSubmodule(FRepo.Root, FSubmodules[i], FromSide, ToSide)
    else
      FSubChanges[i] := Default(TGittanSubmoduleChange);
    Behind := Behind or FSubChanges[i].LeftBehind;
  end;
  { The tree's boxes were set before the submodules were compared: one
    left behind is not chosen to commit (CommitChosenByDefault), and one
    that no longer is (the user committed in it, or added it) is chosen
    again. }
  if Behind or WasBehind then
  begin
    ApplyCommitChecks;
    UpdateCommitState;
  end;
  if SubmoduleKey <> FSubKey then
    StartSubmoduleJobs;
  FillSubmoduleTree;
  ShowCatchUpAll;
end;

function TRepoFrame.SubmoduleAt(const APath: string): integer;
var
  i: integer;
begin
  for i := 0 to High(FSubmodules) do
    if FSubmodules[i].Path = APath then
      Exit(i);
  Result := -1;
end;

function TRepoFrame.SubmoduleMoveText(AIndex: integer): string;

  function Short(const AHash: string): string;
  begin
    if AHash = '' then
      Result := rsSubNone
    else
      Result := Copy(AHash, 1, 7);
  end;

begin
  Result := '';
  if (AIndex < 0) or (AIndex > High(FSubChanges)) then
    Exit;
  with FSubChanges[AIndex] do
    if LeftBehind then
    begin
      if Removed = 1 then
        Result := rsSubLeftBehindOne
      else if Removed > 1 then
        Result := Format(rsSubLeftBehindCount, [Removed])
      else
        Result := rsSubLeftBehind;
    end
    else if FromHash <> ToHash then
      Result := Short(FromHash) + ' → ' + Short(ToHash);
end;

function TRepoFrame.SubmoduleLeftBehind(const APath: string): boolean;
var
  i: integer;
begin
  i := SubmoduleAt(APath);
  Result := (i >= 0) and (i <= High(FSubChanges)) and FSubChanges[i].LeftBehind;
end;

{ Left behind with nothing of its own: every commit it has the recorded
  one has too, so an update loses nothing. One whose recorded commit is
  not in it yet cannot be told from one the user committed in. }
function TRepoFrame.SubmoduleOnlyBehind(const APath: string): boolean;
var
  i: integer;
begin
  i := SubmoduleAt(APath);
  Result := (i >= 0) and (i <= High(FSubChanges)) and FSubChanges[i].LeftBehind and
    (FSubChanges[i].Added = 0) and (FSubChanges[i].Removed > 0);
end;

function TRepoFrame.SubmoduleMoveHint(AIndex: integer): string;
begin
  Result := SubmoduleMoveText(AIndex);
  if Result = '' then
    Exit;
  if (AIndex <= High(FSubChanges)) and FSubChanges[AIndex].LeftBehind then
    Result := Format(rsHintSubLeftBehind, [Result])
  else
    Result := Format(rsHintSubmodule, [Result]);
end;

procedure TRepoFrame.ShowCatchUpAll;
var
  Key: string;
  Count, i: integer;
begin
  Key := '';
  Count := 0;
  for i := 0 to Min(High(FSubmodules), High(FSubChanges)) do
    if FSubChanges[i].LeftBehind then
    begin
      Inc(Count);
      Key := Key + FSubmodules[i].Path + ' ' + FSubChanges[i].FromHash + LineEnding;
    end;
  if Count < 2 then
    Key := '';
  if Key = FCatchUpShown then
    Exit;
  FCatchUpShown := Key;
  FBanner.CloseAction(@CatchUpAllClick);
  if Key <> '' then
    FBanner.AddAction(Format(rsSubCatchUpTitle, [Count]), rsSubCatchUpDetail, bkInfo, 0,
      rsSubCatchUpAll, @CatchUpAllClick);
end;

{ The ones left behind, with #0 between them (a path may have a line
  break), and no other: an update of every
  submodule would clone the ones never checked out too. They go forward
  without a question, but one the user may have committed in, which is
  asked about first (UpdateSubmodulesAsk). }
procedure TRepoFrame.CatchUpAllClick(Sender: TObject);
var
  Paths: string;
  i: integer;
begin
  Paths := '';
  for i := 0 to Min(High(FSubmodules), High(FSubChanges)) do
    if FSubChanges[i].LeftBehind then
    begin
      if Paths <> '' then
        Paths := Paths + #0;
      Paths := Paths + FSubmodules[i].Path;
    end;
  if Paths = '' then
    Exit;
  UpdateSubmodulesAsk(Paths);
  { The click closed the banner, and nothing was done. }
  if not SubmoduleUpdateTaken(Paths) then
    OfferCatchUpAgain;
end;

{ Whether an update of APath runs, or waits for the background fetch. }
function TRepoFrame.SubmoduleUpdateTaken(const APath: string): boolean;
begin
  Result := ((FRemoteJob <> nil) and (FRemoteJob.Kind = rkSubmoduleUpdate) and
    (FRemoteJob.Arg = APath)) or
    (FPendingRemote and (FPendingKind = rkSubmoduleUpdate) and (FPendingArg = APath));
end;

{ The banner of the ones left behind again, if there still are any. }
procedure TRepoFrame.OfferCatchUpAgain;
begin
  FCatchUpShown := '';
  ShowCatchUpAll;
end;

{ The paths of an update's job as a text shows them: one, or several
  (Catch Up All) with commas between. }
function SubUpdateNames(const AArg: string): string;
begin
  Result := StringReplace(AArg, #0, ', ', [rfReplaceAll]);
end;

{ The shown submodule's node stays selected in the tree it was picked
  in; after a refresh, which empties both, it is selected in the file
  tree when it is changed, else in the Submodules section: one selection
  among the trees. }
procedure TRepoFrame.SelectShownSubmodule;
var
  Node, InFiles, InSubs: TTreeNode;
  FileHandler, SubHandler: TNotifyEvent;
begin
  if FView <> gvSubmodule then
    Exit;
  InFiles := nil;
  Node := FileTree.Items.GetFirstNode;
  while (Node <> nil) and (InFiles = nil) do
  begin
    if (Node.Data = nil) and (Node.GetTextPath = FSubShown) then
      InFiles := Node;
    Node := Node.GetNext;
  end;
  InSubs := FSubTree.Items.GetFirstNode;
  while (InSubs <> nil) and (SubmoduleAt(FSubShown) + 1 <> integer(PtrUInt(InSubs.Data))) do
    InSubs := InSubs.GetNextSibling;
  if (InSubs <> nil) and (FSubTree.Selected = InSubs) then
    InFiles := nil
  else if InFiles <> nil then
    InSubs := nil;
  FileHandler := FileTree.OnSelectionChanged;
  SubHandler := FSubTree.OnSelectionChanged;
  FileTree.OnSelectionChanged := nil;
  FSubTree.OnSelectionChanged := nil;
  try
    FileTree.Selected := InFiles;
    FSubTree.Selected := InSubs;
    FRepoTree.Selected := nil;
  finally
    FileTree.OnSelectionChanged := FileHandler;
    FSubTree.OnSelectionChanged := SubHandler;
  end;
end;

{ The row of submodule AIndex: its path, less the folder every submodule
  is in (vendor/), which would be the same on each row. The row's hint
  has the whole path. }
function TRepoFrame.SubmoduleRowText(AIndex: integer): string;
begin
  Result := FSubmodules[AIndex].Path;
  Delete(Result, 1, Length(SubmoduleFolder(FSubmodules)));
end;

{ What the remote holds, for the pill at the right end of the row; ''
  for nothing to tell, or not known yet. }
function TRepoFrame.SubmoduleMark(AIndex: integer): string;
var
  Info: TGittanSubmoduleInfo;
begin
  Result := '';
  if (AIndex < 0) or (AIndex > High(FSubInfos)) then
    Exit;
  Info := FSubInfos[AIndex];
  case Info.State of
    smBehind: Result := '↓' + IntToStr(Info.Behind);
    smAhead: Result := '↑' + IntToStr(Info.Ahead);
    smDiverged: Result := '↓' + IntToStr(Info.Behind) + ' ↑' + IntToStr(Info.Ahead);
    smNotFetched: Result := '↓';
    smFailed: Result := '!';
  end;
end;

{ The pill: blue for new commits on the remote, amber when it could not
  be asked, gray for a recorded commit past it. A name that reaches
  under it is cut there. }
procedure TRepoFrame.SubTreeAdvancedCustomDrawItem(Sender: TCustomTreeView;
  Node: TTreeNode; State: TCustomDrawState; Stage: TCustomDrawStage;
  var PaintImages, DefaultDraw: boolean);
var
  C: TCanvas;
  R, Pill: TRect;
  Mark: string;
  Tint: TColor;
  i, TextH, TextW: integer;
begin
  DefaultDraw := True;
  if (Stage <> cdPostPaint) or (Node.Data = nil) then
    Exit;
  i := integer(PtrUInt(Node.Data)) - 1;
  Mark := SubmoduleMark(i);
  if Mark = '' then
    Exit;
  case FSubInfos[i].State of
    smFailed: Tint := Palette.Warning;
    smAhead: Tint := Palette.Dim;
  else
    Tint := FLinkColor;
  end;
  C := Sender.Canvas;
  C.Font := Sender.Font;
  R := Node.DisplayRect(False);
  TextH := C.TextHeight('Xg');
  TextW := C.TextWidth(Mark);
  Pill.Top := R.Top + (R.Height - TextH) div 2 - 1;
  Pill.Bottom := Pill.Top + TextH + 2;
  Pill.Right := Sender.ClientWidth - Px(10);
  Pill.Left := Pill.Right - Max(Pill.Height, TextW + 2 * Px(6));
  if Node.DisplayTextRight > Pill.Left - Px(4) then
  begin
    C.Brush.Style := bsSolid;
    C.Brush.Color := Sender.BackgroundColor;
    C.FillRect(Pill.Left - Px(4), R.Top, Sender.ClientWidth, R.Bottom);
  end;
  SmoothRoundRect(C, Pill, Pill.Height, MixColor(Sender.BackgroundColor, Tint, 0.2),
    Sender.GetCanvasScaleFactor);
  C.Brush.Style := bsClear;
  C.Font.Color := Tint;
  C.TextOut(Pill.Left + (Pill.Width - TextW) div 2, Pill.Top + 1, Mark);
  C.Brush.Style := bsSolid;
end;

function CommitCount(ACount: integer): string;
begin
  if ACount = 1 then
    Result := rsOneCommit
  else
    Result := Format(rsCommitsCount, [ACount]);
end;

{ What the arrow after a submodule's row says, in words, and how it
  moved in the work tree when it did. }
function TRepoFrame.SubmoduleHint(AIndex: integer): string;
var
  Info: TGittanSubmoduleInfo;
  Branch, Err: string;
  i: integer;
begin
  Result := '';
  if (AIndex < 0) or (AIndex > High(FSubmodules)) then
    Exit;
  Branch := FSubmodules[AIndex].Branch;
  { branch = . follows the superproject's branch. }
  if Branch = '.' then
    Branch := FBranch;
  if Branch = '' then
    Branch := rsSubHintDefaultBranch;
  if AIndex <= High(FSubInfos) then
  begin
    Info := FSubInfos[AIndex];
    case Info.State of
      smUpToDate: Result := Format(rsSubHintUpToDate, [Branch]);
      smBehind: Result := Format(rsSubHintBehind, [Branch, CommitCount(Info.Behind)]) +
          ' ' + rsSubHintUpdate;
      smAhead: Result := Format(rsSubHintAhead, [CommitCount(Info.Ahead), Branch]);
      smDiverged: Result := Format(rsSubHintDiverged,
          [Branch, CommitCount(Info.Behind), CommitCount(Info.Ahead)]);
      smNotFetched: Result := Format(rsSubHintNotFetched, [Branch]) + ' ' + rsSubHintUpdate;
      smFailed:
      begin
        Err := Trim(Info.Error);
        i := Pos(#10, Err);
        if i > 0 then
          Err := TrimRight(Copy(Err, 1, i - 1));
        Result := Format(rsSubHintFailed, [Err]);
      end;
    end;
  end;
  if SubmoduleMoveHint(AIndex) <> '' then
  begin
    if Result <> '' then
      Result := Result + LineEnding;
    Result := Result + SubmoduleMoveHint(AIndex);
  end;
end;

procedure TRepoFrame.SubTreeMouseMove(Sender: TObject; Shift: TShiftState; X, Y: integer);
var
  Node: TTreeNode;
  Tip: string;
  i: integer;
begin
  Tip := '';
  Node := FSubTree.GetNodeAt(X, Y);
  if (Node <> nil) and (Node.Data <> nil) then
  begin
    i := integer(PtrUInt(Node.Data)) - 1;
    if (i >= 0) and (i <= High(FSubmodules)) then
      Tip := TrimRight(FSubmodules[i].Path + LineEnding + SubmoduleHint(i));
  end;
  SetTreeHint(FSubTree, Node, Tip);
end;

{ One row per submodule, Data its index + 1; the shown one stays
  selected. The header counts them, and the ones the remote is ahead of. }
procedure TRepoFrame.FillSubmoduleTree;
var
  Node: TTreeNode;
  RowIcon, Newer, i, j: integer;
begin
  FSubTree.OnSelectionChanged := nil;
  FSubTree.BeginUpdate;
  try
    FSubTree.Items.Clear;
    { Taller than the file tree's, which keep to the font. Set here and
      not once, as that height follows the screen's DPI. }
    FSubTree.DefaultItemHeight := Max(Px(22), FileTree.DefaultItemHeight + Px(2));
    Newer := 0;
    for i := 0 to High(FSubmodules) do
    begin
      Node := FSubTree.Items.AddChild(nil, SubmoduleRowText(i));
      Node.Data := Pointer(PtrInt(i + 1));
      j := StatIndexOf(FSubmodules[i].Path);
      { One left behind is no change of the user's: no dot. }
      if (j >= 0) and not ((i <= High(FSubChanges)) and FSubChanges[i].LeftBehind) then
        RowIcon := FolderIcon(FStats[j].Kind)
      else
        RowIcon := iconFolder;
      Node.ImageIndex := RowIcon;
      Node.SelectedIndex := RowIcon;
      if (i <= High(FSubInfos)) and (FSubInfos[i].State in [smBehind, smDiverged, smNotFetched]) then
        Inc(Newer);
    end;
  finally
    FSubTree.EndUpdate;
    FSubTree.OnSelectionChanged := @SubTreeSelectionChanged;
  end;
  SelectShownSubmodule;
  FRepoPage.SetSubmodulesBehind(Newer);
  if Newer > 0 then
    FSubHeader.Detail := Format(rsSubmodulesNewer, [Length(FSubmodules), Newer])
  else if Length(FSubmodules) > 0 then
    FSubHeader.Detail := IntToStr(Length(FSubmodules))
  else
    FSubHeader.Detail := '';
  FSubPanel.Visible := Length(FSubmodules) > 0;
  LayoutRepoFiles;
  UpdateSubmoduleItems;
end;

{ One job per submodule, so a slow remote holds up only its own row.
  The rows keep nothing of the previous jobs unless AKeep. }
procedure TRepoFrame.StartSubmoduleJobs(AKeep: boolean);
var
  Job: TGittanSubmoduleJob;
  i: integer;
begin
  AbandonSubmoduleJobs;
  FSubKey := SubmoduleKey;
  if Length(FSubInfos) <> Length(FSubmodules) then
    AKeep := False;
  SetLength(FSubInfos, Length(FSubmodules));
  for i := 0 to High(FSubmodules) do
  begin
    if not AKeep or (FSubInfos[i].Path <> FSubmodules[i].Path) then
    begin
      FSubInfos[i] := Default(TGittanSubmoduleInfo);
      FSubInfos[i].Path := FSubmodules[i].Path;
    end;
    Job := TGittanSubmoduleJob.Create(FRepo.Root, FSubmodules[i], FBranch);
    Job.OnDone := @SubmoduleJobDone;
    FSubJobs.Add(Job);
    Job.Start;
  end;
end;

{ A poll waits for jobs still running; their end sets the timer again. }
procedure TRepoFrame.SubTimerTimer(Sender: TObject);
begin
  FSubTimer.Enabled := False;
  if (FRepo.Root = '') or (FSubJobs.Count > 0) or (Length(FSubmodules) = 0) then
    Exit;
  StartSubmoduleJobs(True);
end;

procedure TRepoFrame.AbandonSubmoduleJobs;
var
  i: integer;
begin
  { No jobs, no poll: the next round's end starts the timer again. }
  if FSubTimer <> nil then
    FSubTimer.Enabled := False;
  if FSubJobs = nil then
    Exit;
  for i := 0 to FSubJobs.Count - 1 do
  begin
    TGittanSubmoduleJob(FSubJobs[i]).Stop(False);
    FBlameZombies.Add(TGittanSubmoduleJob(FSubJobs[i]));
  end;
  FSubJobs.Clear;
end;

{ The job's result goes to its row, and to the view when it shows the
  submodule and the result differs (a poll that finds the same leaves
  the caret alone). The job is freed from the message loop, as a blame
  job. The last job of a round sets the poll. }
{ What the view shows of a job's result, to tell whether a poll changed
  it. }
function SubmoduleInfoKey(const AInfo: TGittanSubmoduleInfo): string;
begin
  Result := IntToStr(Ord(AInfo.State)) + #0 + AInfo.CheckedOut + #0 + AInfo.Tip +
    #0 + IntToStr(AInfo.Behind) + #0 + IntToStr(AInfo.Ahead) + #0 + AInfo.Error +
    #0 + BoolToStr(AInfo.Initialized, True);
end;

function TRepoFrame.SubmoduleInfosKey: string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(FSubInfos) do
    Result := Result + FSubInfos[i].Path + #0 + SubmoduleInfoKey(FSubInfos[i]) + #1;
end;

procedure TRepoFrame.SubmoduleJobDone(Sender: TObject);
var
  Job: TGittanSubmoduleJob;
  i: integer;
  Same, Arrived: boolean;
begin
  Job := TGittanSubmoduleJob(Sender);
  Arrived := False;
  if FSubJobs.IndexOf(Job) < 0 then
    Exit;
  FSubJobs.Remove(Job);
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  for i := 0 to High(FSubmodules) do
    if (FSubmodules[i].Path = Job.Info.Path) and (i <= High(FSubInfos)) then
    begin
      Same := SubmoduleInfoKey(FSubInfos[i]) = SubmoduleInfoKey(Job.Info);
      Arrived := (i <= High(FSubChanges)) and FSubChanges[i].LeftBehind and
        (FSubChanges[i].FromCommit.Hash = '') and (Job.Info.Recorded.Hash <> '');
      FSubInfos[i] := Job.Info;
      FSubTree.Invalidate;
      if (FView = gvSubmodule) and (FSubShown = FSubmodules[i].Path) and not Same then
        ShowSubmodule(i, FSubSince);
      Break;
    end;
  { The count of newer ones in the header. }
  if FSubJobs.Count = 0 then
  begin
    FillSubmoduleTree;
    ProjectRemotesDone;
    FSubTimer.Enabled := True;
  end;
  { One whose recorded commit was not in it passed for left behind. Now
    that the commit is there they are compared again, with the boxes and
    the summary's rows: the user's commits in it may be what it lacks. }
  if Arrived then
    RefreshRepository;
end;

procedure TRepoFrame.SubTreeSelectionChanged(Sender: TObject);
var
  Node: TTreeNode;
begin
  Node := FSubTree.Selected;
  if (Node = nil) or (Node.Data = nil) or (FRepo.Root = '') then
    Exit;
  { One selection among the trees. }
  FileTree.Selected := nil;
  FRepoTree.Selected := nil;
  ShowSubmodule(integer(PtrUInt(Node.Data)) - 1);
end;

{ A commit as a line of the view: short id, date, author, summary. }
{ Shows submodule AIndex on its page in the summary's box, under the
  file header, which names it, with an Open pill that opens it as a
  repository of its own when it is checked out and an Update pill while
  it is not checked out at the recorded commit. With ASince, a commit of
  the submodule (the one at the last tag, from the Project page), the
  page tells how the recorded commit differs from that one instead of
  how the submodule moved in the changes shown. The page keeps its
  scroll position while it shows the same submodule. }
procedure TRepoFrame.ShowSubmodule(AIndex: integer; const ASince: string);
var
  Sub: TGittanSubmodule;
  Info: TGittanSubmoduleInfo;
  Change: TGittanSubmoduleChange;
  Checking, Same: boolean;
  Actions: TStringArray;
  i: integer;
begin
  if (AIndex < 0) or (AIndex > High(FSubmodules)) then
    Exit;
  Sub := FSubmodules[AIndex];
  Info := Default(TGittanSubmoduleInfo);
  if AIndex <= High(FSubInfos) then
    Info := FSubInfos[AIndex];
  { A poll keeps the previous result shown while it runs. }
  Checking := False;
  if Info.State = smUnknown then
    for i := 0 to FSubJobs.Count - 1 do
      if TGittanSubmoduleJob(FSubJobs[i]).Sub.Path = Sub.Path then
        Checking := True;
  Change := Default(TGittanSubmoduleChange);
  if AIndex <= High(FSubChanges) then
    Change := FSubChanges[AIndex];
  if ASince <> '' then
    Change := CompareSubmoduleCommits(FRepo.Root, Sub, ASince, Sub.Recorded);
  Same := (FView = gvSubmodule) and FSubPage.Visible and (FSubPage.Path = Sub.Path) and
    (FSubSince = ASince);
  FSubSince := ASince;
  LeaveEditorViews;
  FSummary.Notice := '';
  FCurrentPath := '';
  FManualLexer := False;
  FView := gvSubmodule;
  FSubShown := Sub.Path;
  HideBoxPages;
  FSubPage.SetSubmodule(Sub, Info, Change, Checking, FBranch);
  FSubPage.Visible := True;
  FSubPage.FitHeight(FSummaryBox.ClientHeight);
  FSummaryBox.Visible := True;
  if not Same then
    FSummaryBox.VertScrollBar.Position := 0;
  SetNavRow(-1);
  FStatus.SetPosition('');
  FHeader.SetFile(Sub.Path, iconFolder);
  { Update while it is not checked out, or checked out elsewhere than
    the recorded commit. }
  Actions := nil;
  FSubUpdatePill := -1;
  if (Sub.Recorded <> '') and not Sub.Conflict and not Checking and
    (not Info.Initialized or (Info.CheckedOut <> Sub.Recorded)) then
  begin
    FSubUpdatePill := 0;
    SetLength(Actions, 1);
    Actions[0] := rsSubUpdateAction;
  end;
  if Info.Initialized then
  begin
    SetLength(Actions, Length(Actions) + 1);
    Actions[High(Actions)] := rsSubOpen;
  end;
  if Length(Actions) > 0 then
    FHeader.SetActions(Actions);
  { The header first: Cocoa does not hide the navigator of a file shown
    before when it is hidden while the header is. }
  FHeader.Visible := True;
  FHeader.SetChanges(0, 0);
  FHeader.SetConflicts(0, 0);
  PlaceUnderTitleBar;
  SelectShownSubmodule;
  FSummary.Selected := Sub.Path;
  UpdateStatus;
end;

{ A click on a commit of the submodule's page copies its id. }
procedure TRepoFrame.SubPageCopyCommit(Sender: TObject; const AHash: string);
begin
  Clipboard.AsText := AHash;
  StatusNote(Format(rsSubCopied, [Copy(AHash, 1, 7)]), False);
end;

{ The Open pill: the submodule as a repository of its own. }
procedure TRepoFrame.OpenShownSubmodule;
begin
  if (FRepo.Root = '') or (FSubShown = '') then
    Exit;
  FWindow.OpenRepository(IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(FSubShown));
end;

{ After a refresh: the shown submodule again, or the summary when it is
  gone. }
procedure TRepoFrame.RestoreSubmodule;
var
  i: integer;
begin
  for i := 0 to High(FSubmodules) do
    if FSubmodules[i].Path = FSubShown then
    begin
      ShowSubmodule(i, FSubSince);
      Exit;
    end;
  ShowSummary;
end;

{ ---------------------------------------------------------------------------
  Updating, syncing and adding submodules
  ---------------------------------------------------------------------------
  Repository > Submodules updates them all (git submodule update --init
  --recursive), syncs their URLs from .gitmodules and adds one; the
  section's menu updates or syncs the row it was opened on, and a
  submodule shown while it is not checked out, or checked out elsewhere
  than the recorded commit, has an Update pill. An update and an add go
  to the network, so they run in the remote job with its notice
  (umain.remote.inc hands them back to SubmoduleRemoteDone); an update
  that would move a submodule back to the recorded commit asks first.
  A sync only writes the config. Then the remotes are asked again. }

function TRepoFrame.CanSubmoduleAction: boolean;
begin
  { Nor between two of Commit All's commits, as StartRemote has it. }
  Result := (FRepo <> nil) and (FRepo.Root <> '') and (FRemoteJob = nil) and
    (FCommitJob = nil) and not FComposing;
end;

procedure TRepoFrame.UpdateSubmoduleItems;
var
  Can: boolean;
begin
  if FSubAddItem = nil then
    Exit;
  Can := CanSubmoduleAction;
  FSubUpdateAllItem.Enabled := Can and (Length(FSubmodules) > 0);
  FSubSyncAllItem.Enabled := FSubUpdateAllItem.Enabled;
  FSubAddItem.Enabled := Can;
end;

{ What changed in the submodules is asked of their remotes again, and
  the shown one is shown again, as View > Refresh does. }
procedure TRepoFrame.RecheckSubmodules;
begin
  if FRepo.Root = '' then
    Exit;
  StartSubmoduleJobs;
  FillSubmoduleTree;
  if FView = gvSubmodule then
    RestoreSubmodule;
end;

{ Every submodule with APath empty, several with #0 between them. One checked out at another commit
  than the recorded one is moved back by the update, which may be what
  was not wanted: the user moved it to record the new commit. AAsked is
  what the user said yes to already (FSubAsked), before the update had to
  wait: it is not asked again while it is the same. }
procedure TRepoFrame.UpdateSubmodulesAsk(const APath, AAsked: string);
var
  Moved, Nested: TStringList;
  List, Path, Hash, Recorded: string;
  i, Index: integer;
  Seen: boolean;
begin
  if not CanSubmoduleAction then
  begin
    { Catch Up stays in the summary meanwhile. }
    StatusNote(rsSubBusy, True);
    Exit;
  end;
  List := '';
  { Before the look: what is staged after it is not what is asked about. }
  Recorded := FRepo.RecordedGitlinks;
  Moved := TStringList.Create;
  Nested := TStringList.Create;
  try
    { The update is of the ones inside them too (--recursive): one of
      those with a commit of its own is told as well, also when the one it
      is in only goes forward. When some could not be looked at, nothing
      is left out of the question, which says so. }
    Seen := NestedMovedSubmodules(FRepo.Root, APath, Nested);
    if not MovedSubmodules(FRepo.Root, APath, Moved) then
      Seen := False;
    if (Moved.Count > 0) or (Nested.Count > 0) or not Seen then
    begin
      { One left behind by a pull goes forward to what is recorded,
        which is no loss when the recorded commit has all of its
        commits; one that could not be counted is asked about. Counted
        again here, from the commit checked out now: a commit made in it
        since the comparison left its folder's time as it was. }
      for i := Moved.Count - 1 downto 0 do
      begin
        SplitMoved(Moved[i], Path, Hash);
        if Seen and SubmoduleOnlyBehind(Path) and
          SubmoduleBehindRecorded(FRepo.Root, Path, Hash) then
          Moved.Delete(i);
      end;
      Moved.AddStrings(Nested);
      for i := 0 to Moved.Count - 1 do
      begin
        SplitMoved(Moved[i], Path, Hash);
        List := List + LineEnding + Path + '  ' + Copy(Hash, 1, 7);
        Index := SubmoduleAt(Path);
        if Index >= 0 then
          List := List + ' → ' + Copy(FSubmodules[Index].Recorded, 1, 7);
      end;
      if List <> '' then
        List := rsSubUpdateMoved + LineEnding + List + LineEnding + LineEnding +
          rsSubUpdateMovedKeep;
      if not Seen then
      begin
        if List <> '' then
          List := List + LineEnding + LineEnding;
        List := List + rsSubUpdateUnread;
      end;
      if (List <> '') and (List <> AAsked) and (AskDlg(rsSubUpdateTitle, List, mtWarning, [mrYes, rsSubUpdateAction, mrCancel,
        rsCancelButton, 'IsCancel', 'IsDefault'], 0) <> mrYes) then
        Exit;
    end;
  finally
    Nested.Free;
    Moved.Free;
  end;
  { Unless another waits already, which StartRemote then refuses this for. }
  if not FPendingRemote then
    FSubAsked := List;
  FSubRecorded := Recorded;
  StartRemote(rkSubmoduleUpdate, pmAuto, APath);
end;

procedure TRepoFrame.SyncSubmodulesNow(const APath: string);
var
  Ok: boolean;
begin
  if not CanSubmoduleAction then
    Exit;
  Screen.Cursor := crHourGlass;
  try
    Ok := FRepo.SyncSubmodules(APath);
  finally
    Screen.Cursor := crDefault;
  end;
  if not Ok then
    BannerError(rsSubSyncFailed, FRepo.Error)
  else if APath = '' then
    StatusNote(rsSubSyncedAll)
  else
    StatusNote(Format(rsSubSynced, [APath]));
  RecheckSubmodules;
end;

{ The dialog starts with AUrl, APath and ABranch: empty from the menu,
  what failed for Try Again. The add runs as a clone does, its notice
  shown at once. }
procedure TRepoFrame.AddSubmoduleAsk(const AUrl, APath, ABranch: string);
var
  Url, Path, Branch: string;
  Taken: TStringArray;
  i: integer;
begin
  if not CanSubmoduleAction then
    Exit;
  Url := AUrl;
  Path := APath;
  Branch := ABranch;
  SetLength(Taken, Length(FSubmodules));
  for i := 0 to High(FSubmodules) do
    Taken[i] := FSubmodules[i].Path;
  if not ChooseSubmodule(FRepo.Root, SubmoduleFolder(FSubmodules), Taken, Url, Path,
    Branch) then
    Exit;
  if not CanSubmoduleAction then
    Exit;
  FNoticeHook := False;
  FRemoteHead := '';
  FRemoteAhead := FAhead;
  FRemoteJob := TGittanRemoteJob.Create(FRepo.Root, rkSubmoduleAdd, pmAuto, Url);
  FRemoteJob.Path := Path;
  FRemoteJob.Branch := Branch;
  FRemoteJob.OnDone := @RemoteJobDone;
  FRemoteJob.OnOutput := @RemoteJobOutput;
  HoldWatcher;
  FRemoteJob.Start;
  FStatus.ShowBusy(Format(rsSubAdding, [Path]));
  ShowRemoteNotice;
  UpdateRemoteItems;
  UpdateCommitState;
end;

{ From RemoteJobDone after the refresh, for an update or an add that
  went through: the submodules are asked again, and a new one is shown. }
procedure TRepoFrame.SubmoduleRemoteDone(AJob: TGittanRemoteJob);
var
  Index: integer;
  Msg: string;
  All: boolean;
begin
  RecheckSubmodules;
  if not AJob.Ok then
  begin
    { Less is left of the pull's than was; nothing that can be tried
      again, and its banner goes: the failure's notice says so. }
    if (AJob.Pending <> '') and (AJob.Pending = FPullSubPending) then
    begin
      FPullSubPending := AJob.SubmodulePending;
      if FPullSubPending = '' then
        FBanner.CloseAction(@PullSubmodulesAgainClick);
    end;
    Exit;
  end;
  if AJob.Kind = rkSubmoduleAdd then
  begin
    Index := SubmoduleAt(AJob.Path);
    if Index >= 0 then
      ShowSubmodule(Index);
    BannerSuccess(Format(rsSubAddedOk, [AJob.Path]));
  end
  else
  begin
    if AJob.Pending = FPullSubPending then
    begin
      { Started from an update's notice (Update Again), it leaves the
        banner of the pull open. }
      FPullSubPending := '';
      FBanner.CloseAction(@PullSubmodulesAgainClick);
    end
    { An update of the user's (Update All, a row's) did what the pull
      left in the ones it took to the pull's commits, as the job looked
      at after it: the rest is offered still. }
    else if (AJob.Pending = '') and (FPullSubPending <> '') and
      (AJob.Planned = FPullSubPending) then
    begin
      FPullSubPending := AJob.SubmodulePending;
      if FPullSubPending = '' then
        FBanner.CloseAction(@PullSubmodulesAgainClick);
    end;
    Msg := SubmodulesDoneText(AJob, All);
    if All then
      BannerSuccess(Msg)
    else
      BannerInfo(Msg);
  end;
end;

{ The submodule of the section's selected row, -1 for none. }
function TRepoFrame.PopupSubmodule: integer;
begin
  Result := -1;
  if (FSubTree.Selected <> nil) and (FSubTree.Selected.Data <> nil) then
    Result := integer(PtrUInt(FSubTree.Selected.Data)) - 1;
  if Result > High(FSubmodules) then
    Result := -1;
end;

{ The path of the section's selected submodule, '' for none. }
function TRepoFrame.PopupSubmodulePath: string;
var
  Index: integer;
begin
  Index := PopupSubmodule;
  if Index >= 0 then
    Result := FSubmodules[Index].Path
  else
    Result := '';
end;

procedure TRepoFrame.SubPopupPopup(Sender: TObject);
var
  Index: integer;
  Can: boolean;
begin
  Index := PopupSubmodule;
  Can := (Index >= 0) and CanSubmoduleAction;
  FSubUpdateItem.Enabled := Can and (FSubmodules[Index].Recorded <> '');
  FSubSyncItem.Enabled := Can;
  FSubOpenItem.Enabled := (Index >= 0) and (Index <= High(FSubInfos)) and
    FSubInfos[Index].Initialized;
end;

procedure TRepoFrame.MenuSubUpdateAllClick(Sender: TObject);
begin
  UpdateSubmodulesAsk('');
end;

procedure TRepoFrame.MenuSubSyncAllClick(Sender: TObject);
begin
  SyncSubmodulesNow('');
end;

procedure TRepoFrame.MenuSubAddClick(Sender: TObject);
begin
  AddSubmoduleAsk('', '', '');
end;

procedure TRepoFrame.MenuSubUpdateClick(Sender: TObject);
var
  Path: string;
begin
  Path := PopupSubmodulePath;
  if Path <> '' then
    UpdateSubmodulesAsk(Path);
end;

procedure TRepoFrame.MenuSubSyncClick(Sender: TObject);
var
  Path: string;
begin
  Path := PopupSubmodulePath;
  if Path <> '' then
    SyncSubmodulesNow(Path);
end;

procedure TRepoFrame.MenuSubOpenClick(Sender: TObject);
var
  Path: string;
begin
  Path := PopupSubmodulePath;
  if Path <> '' then
    FWindow.OpenRepository(IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(Path));
end;

procedure TRepoFrame.MenuSubCopyPathClick(Sender: TObject);
var
  Path: string;
begin
  Path := PopupSubmodulePath;
  if Path <> '' then
    Clipboard.AsText := IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(Path);
end;
