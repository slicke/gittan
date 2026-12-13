{ ---------------------------------------------------------------------------
  The AI features
  ---------------------------------------------------------------------------
  An agent (gittan.ai): a command line tool, Claude Code's claude or
  GitHub Copilot's copilot, run in the repository, or a model at an
  OpenAI-compatible API. Nothing of it shows until the settings turn
  the features on (AI page, off by default, since the changes go to the
  agent's provider) and the agent they pick can be asked (its command
  found; for the API a model named). The menu items are in the AI menu.
  The first feature is AI at the right end of the Commit header, and
  Write Commit Message (Shift+Cmd+K): the agent
  writes the message for the ticked files, which goes into the field
  when the field is as it was when it was asked. Either again while it
  writes stops it.

  The second is Review Changes (Alt+Cmd+R): the agent
  reviews what the change view compares, and its findings are cards in
  the change view among a pull request's threads (see umain.reviews.inc),
  kept for that comparison until the next review or Clear Review.

  The third is the sparkle in the filter field (where something is), the
  fourth Resolve with the agent in a conflict's list (umain.conflicts.inc):
  the agent writes the lines that take the conflict's place, which are
  written as a pick of the list is, so Undo Discard puts it back. The
  fifth is Split into Commits: the agent groups the
  changes, a file's blocks apart, into commits with their messages, a
  plan shown in the Compose Commits dialog, which is there without an
  agent too (Commit > Compose Commits...). The sixth is
  Fix on a finding's card: the agent changes the file as the finding
  asks, written as a discard is, so Undo Discard takes it back. The
  seventh is Explain Line History (and the editor menu's):
  the agent reads the history of the lines (git log -L) and explains
  how they came to be, a card under them among the review's. The
  eighth is Summarize Changes: the agent says what the
  commits and the diff the change view compares changed, shown in the
  AI notice (ShowAIAnswer), which any answer in Markdown can use. }

{ The agent the settings pick, made from its fields there: its command
  by the path they give, else where it is found (or the API's server),
  the key and the model. The jobs take their own copies of it, so a
  job that runs on keeps the agent it started with. }
procedure TRepoFrame.FindAI;
var
  Agent: TGittanAgent;
  AIClass: TGittanAIClass;
  Path, Key, Model: string;
begin
  FreeAndNil(FAI);
  Agent := AgentOfKey(App.Settings.AIAgent);
  AIClass := AIClassOf(Agent);
  if AIClass = nil then
    Exit;
  Key := '';
  case Agent of
    gaCopilot:
    begin
      Path := App.Settings.CopilotPath;
      Model := App.Settings.CopilotModel;
    end;
    gaOpenAI:
    begin
      Path := App.Settings.OpenAIUrl;
      Key := App.Settings.OpenAIKey;
      Model := App.Settings.OpenAIModel;
    end;
    else
    begin
      Path := App.Settings.ClaudePath;
      Model := App.Settings.ClaudeModel;
    end;
  end;
  FAI := AIClass.Create(AIClass.Find(Trim(Path)), Trim(Key), Trim(Model));
end;

function TRepoFrame.AIAvailable: boolean;
begin
  Result := App.Settings.AIEnabled and (FAI <> nil) and FAI.Available;
end;

function TRepoFrame.AgentName: string;
begin
  if FAI = nil then
    Result := ''
  else
    Result := FAI.Title;
end;

{ Shown with the features on and nothing for git to carry on with (a
  merge or a rebase has its message); while it writes it stops it,
  otherwise it needs files ticked (or Amend, which describes HEAD) and
  no commit running. The menu item stays in the menu while the features
  are on, disabled when the header has no AI. }
procedure TRepoFrame.UpdateMessageAction;
var
  Shown, Can: boolean;
begin
  if (FCommitHeader = nil) or (FMessageItem = nil) then
    Exit;
  Shown := AIAvailable and (FOperation = '') and CommitChoosing;
  if FMessageJob <> nil then
  begin
    FCommitHeader.Action := rsWritingMessage;
    FCommitHeader.ActionHint := Format(rsWritingMessageHint, [AgentName]);
    FMessageItem.Caption := rsStopMessageMenu;
    Can := True;
  end
  else
  begin
    FCommitHeader.Action := rsWriteMessage;
    FCommitHeader.ActionHint := Format(rsWriteMessageHint, [AgentName]);
    FMessageItem.Caption := rsWriteMessageMenu;
    Can := (FCommitJob = nil) and ((FChosenCount > 0) or FCommitAmend.Checked);
  end;
  if not Shown then
    FCommitHeader.Action := '';
  FCommitHeader.ActionEnabled := Can;
  FMessageItem.Visible := AIAvailable;
  FMessageItem.Enabled := Shown and Can;
  UpdateSplitItem;
  UpdateAIReviewItems;
end;

{ From the header or the menu: the section unfolds, so the message is
  seen when it comes. }
procedure TRepoFrame.MessageActionClick(Sender: TObject);
begin
  if FMessageJob <> nil then
  begin
    AbandonMessageJob;
    UpdateCommitState;
  end
  else
  begin
    if not FCommitHeader.Expanded then
    begin
      FCommitHeader.Expanded := True;
      CommitHeaderToggle(nil);
    end;
    StartMessageJob;
  end;
end;

procedure TRepoFrame.StartMessageJob;
var
  Paths: TStringList;
begin
  if (FMessageJob <> nil) or not AIAvailable or (FRepo.Root = '') then
    Exit;
  Paths := TStringList.Create;
  try
    ChosenCommitPaths(Paths);
    FMessageJob := TGittanMessageJob.Create(FRepo.Root, FAI, Paths, FCommitAmend.Checked);
  finally
    Paths.Free;
  end;
  FMessageFrom := FCommitMemo.Text;
  FMessageJob.OnDone := @MessageJobDone;
  FMessageJob.Start;
  FStatus.ShowBusyFor(FMessageJob, Format(rsWritingStatus, [AgentName]), HintSparkle);
  UpdateCommitState;
end;

{ The message goes into the field unless the field was changed while
  the agent wrote; a failure says the agent's reason in a banner. The
  job is freed from the message loop, since its notification comes from
  inside Execute. }
procedure TRepoFrame.MessageJobDone(Sender: TObject);
var
  Job: TGittanMessageJob;
begin
  Job := TGittanMessageJob(Sender);
  if Job <> FMessageJob then
    Exit;
  FMessageJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  FStatus.EndBusy(Job);
  if not Job.Ok then
    BannerError(Format(rsMessageFailed, [Job.AgentName]), Job.Error)
  else if FCommitMemo.Text <> FMessageFrom then
    StatusNote(Format(rsMessageChanged, [Job.AgentName]))
  else
  begin
    FCommitMemo.Text := Job.Message;
    FCommitMemo.SelStart := 0;
  end;
  UpdateCommitState;
end;

procedure TRepoFrame.AbandonMessageJob;
begin
  if FMessageJob = nil then
    Exit;
  FMessageJob.Stop(False);
  FStatus.EndBusy(FMessageJob);
  FBlameZombies.Add(FMessageJob);
  FMessageJob := nil;
end;

function TRepoFrame.AIReviewKey: string;
begin
  Result := FRepo.Root + #0 + FRepo.Base + #0 + BoolToStr(FRepo.WholeTree, True);
end;

{ The review's items show while the features are on; Clear while there
  are findings for what is compared. }
procedure TRepoFrame.UpdateAIReviewItems;
begin
  if FAIReviewItem = nil then
    Exit;
  FAIMenu.Visible := AIAvailable;
  FAIReviewItem.Visible := AIAvailable;
  FAIClearItem.Visible := AIAvailable;
  if FWhyItem <> nil then
  begin
    FWhyItem.Visible := AIAvailable;
    if FWhyJob <> nil then
      FWhyItem.Caption := rsWhyStopMenu
    else
      FWhyItem.Caption := rsWhyAIMenu;
  end;
  if FSummarizeItem <> nil then
  begin
    FSummarizeItem.Visible := AIAvailable;
    FSummarizeItem.Enabled := FRepo.Root <> '';
    if FSummaryJob <> nil then
      FSummarizeItem.Caption := rsSummarizeStopMenu
    else
      FSummarizeItem.Caption := rsSummarizeMenu;
  end;
  { The same in the summary's header, at the right of its title. }
  if not AIAvailable or (FRepo.Root = '') then
    FSummary.Action := ''
  else if FSummaryJob <> nil then
    FSummary.Action := rsSummarizeStopLink
  else
    FSummary.Action := rsSummarizeLink;
  FSummary.ActionHint := Format(rsSummarizeHint, [AgentName]);
  if FAIReviewJob <> nil then
    FAIReviewItem.Caption := rsAIReviewStopMenu
  else
    FAIReviewItem.Caption := rsAIReviewMenu;
  FAIReviewItem.Enabled := FRepo.Root <> '';
  FAIClearItem.Enabled := (Length(FAIThreads) > 0) and (FAIThreadsKey = AIReviewKey);
end;

procedure TRepoFrame.MenuAIReviewClick(Sender: TObject);
begin
  if FAIReviewJob <> nil then
  begin
    AbandonAIReview;
    UpdateAIReviewItems;
  end
  else
    StartAIReview;
end;

procedure TRepoFrame.MenuAIClearClick(Sender: TObject);
begin
  FAIThreads := nil;
  FAIThreadsKey := '';
  CollectShownThreads;
  FileTree.Invalidate;
  RebuildIfChanges;
  UpdateAIReviewItems;
end;

{ Reviews what the change view compares: a range as it is, else the
  work tree's changed files against the base. }
procedure TRepoFrame.StartAIReview;
var
  Paths: TStringList;
  i: integer;
begin
  if (FAIReviewJob <> nil) or not AIAvailable or (FRepo.Root = '') then
    Exit;
  Paths := TStringList.Create;
  try
    for i := 0 to High(FStats) do
      Paths.Add(FStats[i].Path);
    FAIReviewJob := TGittanAIReviewJob.Create(FRepo.Root, FAI, FRepo.Base, FRepo.IsRange,
      Paths, AIReviewKey);
  finally
    Paths.Free;
  end;
  FAIReviewJob.OnDone := @AIReviewDone;
  FAIReviewJob.Start;
  FStatus.ShowBusyFor(FAIReviewJob, Format(rsAIReviewing, [AgentName]), HintSparkle);
  UpdateAIReviewItems;
end;

{ The findings replace those held, and show while their comparison is
  the one shown; the status bar says how many there are. }
procedure TRepoFrame.AIReviewDone(Sender: TObject);
var
  Job: TGittanAIReviewJob;
  Agent: string;
begin
  Job := TGittanAIReviewJob(Sender);
  if Job <> FAIReviewJob then
    Exit;
  FAIReviewJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  FStatus.EndBusy(Job);
  Agent := Job.AgentName;
  if not Job.Ok then
  begin
    BannerError(Format(rsAIReviewFailed, [Agent]), Job.Error);
    UpdateAIReviewItems;
    Exit;
  end;
  FAIThreads := Job.Threads;
  FAIThreadsKey := Job.Key;
  if Length(FAIThreads) = 0 then
    StatusNote(Format(rsAIReviewNone, [Agent]))
  else if Length(FAIThreads) = 1 then
    StatusNote(Format(rsAIReviewOne, [Agent]))
  else
    StatusNote(Format(rsAIReviewMany, [Agent, Length(FAIThreads)]));
  CollectShownThreads;
  FileTree.Invalidate;
  RebuildIfChanges;
  UpdateAIReviewItems;
end;

procedure TRepoFrame.AbandonAIReview;
begin
  if FAIReviewJob = nil then
    Exit;
  FAIReviewJob.Stop(False);
  FStatus.EndBusy(FAIReviewJob);
  FBlameZombies.Add(FAIReviewJob);
  FAIReviewJob := nil;
end;

{ The third is the sparkle in the filter field: the agent is asked
  which files hold what the field says, and they drop from the field to
  be picked. }
procedure TRepoFrame.UpdateFindAction;
begin
  if FSearchBox = nil then
    Exit;
  FSearchBox.ShowAction := AIAvailable;
  FSearchBox.ActionBusy := FFindJob <> nil;
  if FFindJob <> nil then
    FSearchBox.ActionHint := Format(rsFindStopHint, [AgentName])
  else
    FSearchBox.ActionHint := Format(rsFindHint, [AgentName]);
end;

{ The sparkle or Cmd+Enter: asks about the field's text, or stops the
  agent while it looks. }
procedure TRepoFrame.SearchBoxAction(Sender: TObject);
var
  Question: string;
begin
  if FFindJob <> nil then
  begin
    AbandonFindJob;
    UpdateFindAction;
    Exit;
  end;
  Question := Trim(FTreeFilter.Text);
  if Question = '' then
  begin
    StatusNote(Format(rsFindEmpty, [AgentName]));
    if FTreeFilter.CanFocus then
      FTreeFilter.SetFocus;
    Exit;
  end;
  StartFindJob(Question);
end;

procedure TRepoFrame.StartFindJob(const AQuestion: string);
begin
  if (FFindJob <> nil) or not AIAvailable or (FRepo.Root = '') then
    Exit;
  FFindJob := TGittanFindJob.Create(FRepo.Root, FAI, AQuestion);
  FFindJob.OnDone := @FindJobDone;
  FFindJob.Start;
  FStatus.ShowBusyFor(FFindJob, Format(rsFindLooking, [AgentName, AQuestion]),
    HintSparkle);
  UpdateFindAction;
end;

{ The files the agent named that are in the work tree, under the field;
  none is a status note, a failure a banner. The list cuts a caption at
  its end and gives the detail its whole width, so the why is cut to a
  part of the list's width here, and the path at its start, keeping the
  file's name. }
procedure TRepoFrame.FindJobDone(Sender: TObject);
var
  Job: TGittanFindJob;
  Agent: string;
  i: integer;
begin
  Job := TGittanFindJob(Sender);
  if Job <> FFindJob then
    Exit;
  FFindJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  FStatus.EndBusy(Job);
  UpdateFindAction;
  Agent := Job.AgentName;
  if not Job.Ok then
  begin
    BannerError(Format(rsFindFailed, [Agent]), Job.Error);
    Exit;
  end;
  FFoundFiles := nil;
  for i := 0 to High(Job.Files) do
    if RepoFileExists(Job.Files[i].Path) then
      Insert(Job.Files[i], FFoundFiles, Length(FFoundFiles));
  if Length(FFoundFiles) = 0 then
  begin
    StatusNote(Format(rsFindNone, [Agent, Job.Question]));
    Exit;
  end;
  FFindQuestion := Job.Question;
  FFindWaiting := True;
  MarkNews;
  ShowAnswers;
end;

{ The answers an agent gave while the tab or the application was in the
  background: a list closes at the first click outside it, so it waits
  until it can be seen. Only one list at a time is of use. }
procedure TRepoFrame.ShowAnswers;
begin
  if not Application.Active or not FWindow.IsActive(Self) or not (FFindWaiting or
    FPlanWaiting) then
    Exit;
  if FFindWaiting then
  begin
    FFindWaiting := False;
    ShowFound;
  end
  else
  begin
    FPlanWaiting := False;
    ShowPlan;
  end;
end;

procedure TRepoFrame.ShowAnswersAsync(Data: PtrInt);
begin
  ShowAnswers;
end;

procedure TRepoFrame.ShowFound;
const
  { What the list gives the caption and the detail, at its widest. }
  FindRoom = 360;
  WhyRoom = 170;
var
  Item, Why: string;
  i: integer;
  P: TPoint;
  C: TCanvas;
begin
  FFindPopup.Clear;
  FFindPopup.AddHeader(Format(rsFindHeader, [FFindQuestion]));
  C := MeasureCanvas(Font);
  for i := 0 to High(FFoundFiles) do
  begin
    Why := FitTextRight(C, FFoundFiles[i].Why, Px(WhyRoom));
    Item := FFoundFiles[i].Path;
    if FFoundFiles[i].Line > 0 then
      Item := Item + ':' + IntToStr(FFoundFiles[i].Line);
    Item := FitTextLeft(C, Item, Px(FindRoom) - C.TextWidth(Why) - Px(10));
    FFindPopup.Add(Item, Why, False, i);
  end;
  P := FSearchBox.ClientToScreen(Point(0, 0));
  FFindPopup.Popup(Rect(P.X, P.Y, P.X + FSearchBox.Width, P.Y + FSearchBox.Height));
end;

procedure TRepoFrame.FindPopupPick(Sender: TObject; AIndex: integer);
var
  i: PtrInt;
begin
  i := FFindPopup.TagOf(AIndex);
  if (i < 0) or (i > High(FFoundFiles)) then
    Exit;
  { The question was the agent's, not a filter of the tree. }
  FTreeFilter.Text := '';
  { The file picked, kept now: another find may be done before the
    call and put other files in FFoundFiles. }
  FFoundPick := FFoundFiles[i];
  Application.QueueAsyncCall(@ShowFoundAsync, 0);
end;

{ After the list has closed and given the focus back to the field, so
  the editor keeps the focus ShowFileLine gives it. }
procedure TRepoFrame.ShowFoundAsync(Data: PtrInt);
begin
  ShowFileLine(FFoundPick.Path, FFoundPick.Line);
end;

procedure TRepoFrame.AbandonFindJob;
begin
  FFindWaiting := False;
  if FFindJob = nil then
    Exit;
  FFindJob.Stop(False);
  FStatus.EndBusy(FFindJob);
  FBlameZombies.Add(FFindJob);
  FFindJob := nil;
end;

{ The conflict as the view has it now, markers and all, goes to the
  agent; its lines are written over it when they come, as long as the
  file still holds it then (DiscardBlock checks). }
procedure TRepoFrame.StartConflictJob(AIndex: integer);
var
  B: TGittanDiscard;
begin
  if (FConflictJob <> nil) or not AIAvailable or not CanResolveBlocks or (AIndex < 0) or
    (AIndex > High(FConflictStarts)) then
    Exit;
  B := ResolveBlock(FChangeLines, FConflictRoles, FConflictStarts[AIndex], cpOurs,
    IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(FCurrentPath));
  B.OldLines := nil;
  FConflictJob := TGittanConflictJob.Create(FRepo.Root, FAI, FCurrentPath, FOperation,
    FOperation = 'rebasing', B);
  FConflictJob.OnDone := @ConflictJobDone;
  FConflictJob.Start;
  FStatus.ShowBusyFor(FConflictJob, Format(rsResolvingAI, [AgentName, B.Line, FCurrentPath]), HintSparkle);
end;

{ Whether ARelPath, a path in the repository, is the file open to
  edits; FEditPath is a full name. }
function TRepoFrame.EditingRepoPath(const ARelPath: string): boolean;
begin
  Result := (FEditPath <> '') and SameFileName(FEditPath,
    IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(ARelPath));
end;

{ The lines go over the conflict unless the file is being edited; the
  view moves on to the next conflicted file only when this one is shown. }
procedure TRepoFrame.ConflictJobDone(Sender: TObject);
var
  Job: TGittanConflictJob;
begin
  Job := TGittanConflictJob(Sender);
  if Job <> FConflictJob then
    Exit;
  FConflictJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  FStatus.EndBusy(Job);
  if not Job.Ok then
    BannerError(Format(rsResolveAIFailed, [Job.AgentName]), Job.Error)
  else if EditingRepoPath(Job.Path) then
    StatusNote(Format(rsResolveAIEditing, [Job.AgentName, Job.Path]), True)
  else
    WriteConflictBlock(Job.Block, Job.Path, (Job.Path = FCurrentPath) and
      (FView = gvChanges), Job.AgentName, Job.Why);
end;

procedure TRepoFrame.AbandonConflictJob;
begin
  if FConflictJob = nil then
    Exit;
  FConflictJob.Stop(False);
  FStatus.EndBusy(FConflictJob);
  FBlameZombies.Add(FConflictJob);
  FConflictJob := nil;
end;

{ ---------------------------------------------------------------------------
  Splitting the changes into commits
  --------------------------------------------------------------------------- }

function TRepoFrame.CanCompose: boolean;
begin
  Result := CommitChoosing and (FOperation = '') and (FCommitJob = nil) and RepoReady and
    not FCommitAmend.Checked;
end;

{ What a file's changes are made of: its line in FStats, what it is
  compared with (the HEAD apart, in the memo's Head), and what stat
  tells of it (FileStatStamp: its size, its times to the nanosecond,
  its inode and its mode), with a submodule's checked out commit
  (FileFingerprint), as checking out inside it leaves its folder's stat
  as it was; '' for a file written in the last seconds, which is diffed
  every time, as a file system that keeps seconds alone may keep its
  times through another edit. }
function TRepoFrame.ComposeKey(const AStat: TGittanFileStat; ADiff: boolean): string;
const
  Racy = 2;
var
  Size, Time: int64;
  Full, Stamp: string;
  Ok: boolean;
begin
  Result := '';
  Full := IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(AStat.Path);
  if FileStamp(Full, Size, Time) and (Time >= Round(Now * SecsPerDay) - Racy) then
    Exit;
  Stamp := FileStatStamp(Full);
  if SubmoduleAt(AStat.Path) >= 0 then
  begin
    Stamp := Stamp + '#' + FileFingerprint(Full, Ok);
    { Its commit not asked: nothing kept of it holds. }
    if not Ok then
      Exit;
  end;
  Result := AStat.Path + #0 + IntToStr(Ord(AStat.Kind)) + #0 + IntToStr(AStat.Added) + #0 +
    IntToStr(AStat.Deleted) + #0 + BoolToStr(AStat.Binary, '1', '0') + #0 +
    BoolToStr(ADiff, '1', '0') + #0 + Stamp + #0 +
    FRepo.Base + #0 + BoolToStr(FRepo.IgnoreWhitespace, '1', '0');
end;

{ A commit made here moved HEAD to AId: the files it did not change are
  in HEAD as they were, so what was read of them holds against the new
  one. Without this every commit of Commit All had the files left
  diffed again, a hundred files five thousand times. Another move of
  HEAD (a checkout, a pull) carries nothing over, nor does a commit that
  does not follow the HEAD the memos were read against (AParent): one
  made from outside came between. What the commit changed is asked of
  git, not taken from the files it was given: a pre-commit hook may have
  put another file in. When git cannot tell, nothing is carried. }
procedure TRepoFrame.CarryComposeMemos(const AId, AParent: string);
var
  Moved: TStringList;
  i: integer;
begin
  if (AId = '') or (FSnapHead = '') or (AParent <> FSnapHead) then
    Exit;
  Moved := TStringList.Create;
  try
    Moved.UseLocale := False;
    Moved.CaseSensitive := True;
    if not FRepo.PathsBetween(AParent, AId, Moved) then
      Exit;
    Moved.Sorted := True;
    for i := 0 to High(FComposeMemos) do
      if (FComposeMemos[i].Head = FSnapHead) and
        (Moved.IndexOf(FComposeMemos[i].Path) < 0) then
        FComposeMemos[i].Head := AId;
  finally
    Moved.Free;
  end;
end;

{ The branch checked out, asked of git now; one name for every detached
  HEAD, whose own moves with each commit. }
function TRepoFrame.ComposeBranch: string;
var
  Detached: boolean;
begin
  Result := FRepo.Branch(Detached);
  if Detached then
    Result := #0;
end;

{ The commit HEAD is at, asked of git now; #0 on a branch without
  commits, as TGittanCommitJob.OnHead takes it (HeadCommit), and #1
  when git cannot tell, which no HEAD the job reads matches. }
function TRepoFrame.ComposeHead: string;
begin
  Result := HeadCommit(FRepo);
  if Result = '' then
    Result := #1;
end;

{ What tells an edit of a file taken whole (a binary, a file past the
  limit of those diffed), which has no lines to compare: what it holds
  and its mode (FileFingerprint), '-' when it is not there. AOk is
  False when the file could not be read, which tells nothing. }
function TRepoFrame.ComposeStamp(const APath: string; out AOk: boolean): string;
begin
  Result := FileFingerprint(IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(APath),
    AOk);
end;

{ Whether the changes of APaths are still what ComposeNext laid its
  commit out from (FComposeSeen), on the branch the plan was agreed to
  for and with no merge or the like begun. A question StartCommit asks
  (a locked file), or an extension's in commit.before, leaves time for
  an edit, a checkout or a merge from outside, and a block that came
  meanwhile is in no list of what the commit leaves out, so it would go
  in with it. The files asked about are diffed anew, not taken from
  what was kept of them (FComposeMemos), which goes by what stat tells: a
  file whose changes the commit takes all of goes in as it is on disk,
  whatever was read of it before. Each file is told by what it holds
  and its mode too (FComposeStamps): a file taken whole has no lines to
  compare, and the pairs of a block tell neither its mode nor the
  newline at its end. }
{ The files the plan's commit takes and what it leaves out of them, as
  ApplyPlannedCommit chose them, for ComposeAsSeen. }
procedure TRepoFrame.SaveComposeChoice;
var
  Paths: TStringList;
  i: integer;
begin
  Paths := TStringList.Create;
  try
    Paths.UseLocale := False;
    Paths.CaseSensitive := True;
    ChosenCommitPaths(Paths);
    FComposePaths := Paths.ToStringArray;
    FComposeKept := nil;
    SetLength(FComposeKept, Length(FComposePaths));
    for i := 0 to High(FComposePaths) do
      FComposeKept[i] := FLeftOut.Items(FComposePaths[i]);
  finally
    Paths.Free;
  end;
end;

{ The files Show in Commit Section ticked with changes left out, and
  those changes, as ApplyPlannedCommit chose them (FShownPaths). }
procedure TRepoFrame.SaveShownChoice;
var
  Paths: TStringList;
  i: integer;
begin
  FShownPaths := nil;
  FShownKept := nil;
  Paths := TStringList.Create;
  try
    Paths.UseLocale := False;
    Paths.CaseSensitive := True;
    ChosenCommitPaths(Paths);
    for i := 0 to Paths.Count - 1 do
      if FLeftOut.Count(Paths[i]) > 0 then
      begin
        Insert(Paths[i], FShownPaths, Length(FShownPaths));
        SetLength(FShownKept, Length(FShownKept) + 1);
        FShownKept[High(FShownKept)] := FLeftOut.Items(Paths[i]);
      end;
  finally
    Paths.Free;
  end;
end;

{ Of APaths, those Show in Commit Section left changes out of
  (FShownPaths): the commit leaves out all of them or is not made. A
  file whose changes left out the user changed since in the change view
  is the user's own choice and was taken off the list then
  (ShownTouched); one whose changes left out are not those saved any
  more lost some to a refresh that found them gone from the diff
  (ApplyLeftOut), so the commit stops for it, with the first such file
  in AStale. Sorted; the caller frees it. }
function TRepoFrame.ShownHeld(APaths: TStrings; out AStale: string): TStringList;
var
  Kept: TGittanKeepArray;
  i, k: integer;
  Same: boolean;
begin
  AStale := '';
  Result := TStringList.Create;
  Result.UseLocale := False;
  Result.CaseSensitive := True;
  Result.Sorted := True;
  Result.Duplicates := dupIgnore;
  for i := 0 to High(FShownPaths) do
  begin
    if APaths.IndexOf(FShownPaths[i]) < 0 then
      Continue;
    Result.Add(FShownPaths[i]);
    Kept := FLeftOut.Items(FShownPaths[i]);
    Same := Length(Kept) = Length(FShownKept[i]);
    k := 0;
    while Same and (k <= High(Kept)) do
    begin
      Same := SameKeep(Kept[k], FShownKept[i][k]) and (Kept[k].Line = FShownKept[i][k].Line);
      Inc(k);
    end;
    if not Same and (AStale = '') then
      AStale := FShownPaths[i];
  end;
end;

{ The user changed what is left out of APath in the change view: that
  is the user's own choice now, and the file is no longer held to what
  Show in Commit Section left out of it. }
procedure TRepoFrame.ShownTouched(const APath: string);
var
  i: integer;
begin
  for i := High(FShownPaths) downto 0 do
    if FShownPaths[i] = APath then
    begin
      Delete(FShownPaths, i, 1);
      Delete(FShownKept, i, 1);
    end;
end;

{ A commit not made since a change Show in Commit Section left out of
  APath is not as it was: said, and the file is no longer held to the
  plan, so the next Commit takes it as the change view shows it. }
procedure TRepoFrame.DropShown(const APath: string);
var
  i: integer;
begin
  for i := High(FShownPaths) downto 0 do
    if FShownPaths[i] = APath then
    begin
      Delete(FShownPaths, i, 1);
      Delete(FShownKept, i, 1);
    end;
  if (FView = gvChanges) and (FCurrentPath = APath) then
    RebuildKeeps;
  StatusNote(Format(rsShownStale, [APath]), True);
end;

function TRepoFrame.ComposeAsSeen(APaths: TStrings): boolean;
var
  Now: TGittanChanges;
  Kept: TGittanKeepArray;
  Taken: TStringList;
  i, j, At: integer;
  Stamp: string;
  Readable: boolean;
  Fresh, Sources, Checked: TStringList;
  Kinds, Renames: TStringArray;

  function IsTaken(const APath: string): boolean;
  begin
    Result := Taken.Find(APath, At);
  end;

  { Where APath is in FComposeChecked, added when it is not there: by a
    sorted list of the paths, made at the first call, so thousands of
    files are not gone through for each of them. }
  function CheckedAt(const APath: string): integer;
  var
    n, Found: integer;
  begin
    if Checked = nil then
    begin
      Checked := TStringList.Create;
      Checked.UseLocale := False;
      Checked.CaseSensitive := True;
      Checked.Sorted := True;
      Checked.Duplicates := dupIgnore;
      for n := 0 to High(FComposeChecked) do
        if not Checked.Find(FComposeChecked[n].Path, Found) then
          Checked.AddObject(FComposeChecked[n].Path, TObject(PtrInt(n)));
    end;
    if Checked.Find(APath, Found) then
      Exit(PtrInt(Checked.Objects[Found]));
    Result := Length(FComposeChecked);
    SetLength(FComposeChecked, Result + 1);
    FComposeChecked[Result].Path := APath;
    Checked.AddObject(APath, TObject(PtrInt(Result)));
  end;

begin
  Checked := nil;
  FComposeChecked := nil;
  { A plan's commit adds one; Amend, ticked meanwhile from the keyboard
    while a failure's notice stayed, would replace HEAD with it. }
  if (ComposeBranch <> FComposeBranch) or (FRepo.Operation <> '') or
    FCommitAmend.Checked then
    Exit(False);
  { The files and the changes left out the plan's commit was laid out
    with: a retry after a tick taken off, or a block put back in through
    the change view, would commit something else under its message. }
  if APaths.Count <> Length(FComposePaths) then
    Exit(False);
  for i := 0 to High(FComposePaths) do
  begin
    if APaths[i] <> FComposePaths[i] then
      Exit(False);
    Kept := FLeftOut.Items(FComposePaths[i]);
    if Length(Kept) <> Length(FComposeKept[i]) then
      Exit(False);
    for j := 0 to High(Kept) do
      if not SameKeep(Kept[j], FComposeKept[i][j]) or
        (Kept[j].Line <> FComposeKept[i][j].Line) then
        Exit(False);
  end;
  { APaths is in the order of the selection, compared above; a sorted
    copy answers which files it takes without a scan of it per change,
    here and in ComposeChanges, which reads them anew. }
  Taken := TStringList.Create;
  try
    Taken.UseLocale := False;
    Taken.CaseSensitive := True;
    Taken.Sorted := True;
    Taken.Duplicates := dupIgnore;
    Taken.AddStrings(APaths);
    Now := ComposeChanges(Taken);
    if FComposeUnread <> '' then
      Exit(False);
    j := 0;
    for i := 0 to High(Now) do
    begin
      if not IsTaken(Now[i].Path) then
        Continue;
      while (j <= High(FComposeSeen)) and not IsTaken(FComposeSeen[j].Path) do
        Inc(j);
      if (j > High(FComposeSeen)) or not SameChange(Now[i], FComposeSeen[j]) or
        (Now[i].Block <> FComposeSeen[j].Block) or (Now[i].Line <> FComposeSeen[j].Line) then
        Exit(False);
      { A file not read, then or now, is not taken for the same. }
      if (i = 0) or (Now[i - 1].Path <> Now[i].Path) then
      begin
        Stamp := ComposeStamp(Now[i].Path, Readable);
        if not Readable or (Stamp <> FComposeStamps[j]) then
          Exit(False);
        SetLength(FComposeChecked, Length(FComposeChecked) + 1);
        FComposeChecked[High(FComposeChecked)].Path := Now[i].Path;
        FComposeChecked[High(FComposeChecked)].Stamp := Stamp;
      end;
      Inc(j);
    end;
    while (j <= High(FComposeSeen)) and not IsTaken(FComposeSeen[j].Path) do
      Inc(j);
    if j <= High(FComposeSeen) then
      Exit(False);
    { The status the changes above were read from may be older than the
      index, so git is asked again: each file must be of the kind it was
      laid out as. One taken out of the index but kept on disk (git rm
      --cached) holds the same bytes, but is deleted now, not modified.
      A staged edit keeps its kind and goes in as the work tree has it. }
    { And a rename's old path, which the commit takes with the new one:
      one from another file of the same bytes leaves the new path as it
      was. }
    Fresh := TStringList.Create;
    Sources := TStringList.Create;
    try
      Fresh.CaseSensitive := True;
      if not FRepo.ChangedPaths(Fresh, Sources) then
        Exit(False);
      Kinds := ComposeKindsOf(Taken, Fresh);
      Renames := ComposeSourcesOf(Taken, Sources);
    finally
      Sources.Free;
      Fresh.Free;
    end;
    if (Length(Kinds) <> Length(FComposeKinds)) or
      (Length(Renames) <> Length(FComposeSources)) then
      Exit(False);
    for i := 0 to High(Kinds) do
      if Kinds[i] <> FComposeKinds[i] then
        Exit(False);
    for i := 0 to High(Renames) do
      if Renames[i] <> FComposeSources[i] then
        Exit(False);
    { The kinds as they were found the same, a bit each, with their
      files for the job: it holds the status it stages from to them. }
    for i := 0 to High(Kinds) do
    begin
      j := CheckedAt(Copy(Kinds[i], 1, Pos(#0, Kinds[i]) - 1));
      FComposeChecked[j].Kinds := FComposeChecked[j].Kinds or
        (1 shl StrToIntDef(Copy(Kinds[i], Pos(#0, Kinds[i]) + 1, MaxInt), 0));
    end;
    { Each with its file for the job, which holds the status it stages
      from to them: a file with no change of its own is added, without
      a stamp. }
    for i := 0 to High(Renames) do
    begin
      j := CheckedAt(Copy(Renames[i], 1, Pos(#0, Renames[i]) - 1));
      FComposeChecked[j].Source := Copy(Renames[i], Pos(#0, Renames[i]) + 1, MaxInt);
    end;
    Result := True;
  finally
    Checked.Free;
    Taken.Free;
  end;
end;

{ Of each file of APaths, a sorted list, its path, #0 and its kind for
  each of its entries in git status: AStatus as ChangedPaths gives it,
  or FStats when nil. }
function TRepoFrame.ComposeKindsOf(APaths: TStringList; AStatus: TStrings): TStringArray;
var
  List: TStringList;
  i, At: integer;
begin
  List := TStringList.Create;
  try
    List.UseLocale := False;
    List.CaseSensitive := True;
    if AStatus = nil then
    begin
      for i := 0 to High(FStats) do
        if APaths.Find(FStats[i].Path, At) then
          List.Add(FStats[i].Path + #0 + IntToStr(Ord(FStats[i].Kind)));
    end
    else
      for i := 0 to AStatus.Count - 1 do
        if APaths.Find(AStatus[i], At) then
          List.Add(AStatus[i] + #0 + IntToStr(PtrUInt(AStatus.Objects[i]) and 15));
    List.Sort;
    Result := List.ToStringArray;
  finally
    List.Free;
  end;
end;

{ Of each file of APaths, a sorted list, that git has as a rename's new
  path in ASources (ChangedPaths), the entry as it gives it: the new
  path, #0 and the old one; sorted. }
function TRepoFrame.ComposeSourcesOf(APaths: TStringList; ASources: TStrings): TStringArray;
var
  List: TStringList;
  i, At: integer;
begin
  List := TStringList.Create;
  try
    List.UseLocale := False;
    List.CaseSensitive := True;
    for i := 0 to ASources.Count - 1 do
      if APaths.Find(Copy(ASources[i], 1, Pos(#0, ASources[i]) - 1), At) then
        List.Add(ASources[i]);
    List.Sort;
    Result := List.ToStringArray;
  finally
    List.Free;
  end;
end;

{ Every rename's new path, #0 and its old one, as git gives them now,
  sorted; #0 alone when it could not tell. ComposeReviewedSources picks
  a plan's files from it. }
function TRepoFrame.ComposeAllSources: TStringArray;
var
  Fresh, Sources: TStringList;
begin
  Fresh := TStringList.Create;
  Sources := TStringList.Create;
  try
    Sources.UseLocale := False;
    Sources.CaseSensitive := True;
    if FRepo.ChangedPaths(Fresh, Sources) then
    begin
      Sources.Sort;
      Result := Sources.ToStringArray;
    end
    else
      Result := TStringArray.Create(#0);
  finally
    Sources.Free;
    Fresh.Free;
  end;
end;

{ ComposeSourcesOf APaths with git asked now; #0 alone when it could
  not tell. }
function TRepoFrame.ComposeLiveSources(APaths: TStringList): TStringArray;
var
  Fresh, Sources: TStringList;
begin
  Fresh := TStringList.Create;
  Sources := TStringList.Create;
  try
    if FRepo.ChangedPaths(Fresh, Sources) then
      Result := ComposeSourcesOf(APaths, Sources)
    else
      Result := TStringArray.Create(#0);
  finally
    Sources.Free;
    Fresh.Free;
  end;
end;

{ Of APaths, the rename sources the dialog was shown with
  (FComposeReviewed), as ComposeSourcesOf gives them; #0 alone when git
  could not tell then. }
function TRepoFrame.ComposeReviewedSources(APaths: TStringList): TStringArray;
var
  List: TStringList;
begin
  if (Length(FComposeReviewed) = 1) and (FComposeReviewed[0] = #0) then
    Exit(TStringArray.Create(#0));
  List := TStringList.Create;
  try
    List.AddStrings(FComposeReviewed);
    Result := ComposeSourcesOf(APaths, List);
  finally
    List.Free;
  end;
end;

{ '' when A and B, ComposeSourcesOf lists, are the same; else the new
  path of the first rename that differs, #0 when either could not be
  told. }
function TRepoFrame.SameSources(const A, B: TStringArray): string;
var
  i: integer;
begin
  Result := '';
  if ((Length(A) = 1) and (A[0] = #0)) or ((Length(B) = 1) and (B[0] = #0)) then
    Exit(#0);
  for i := 0 to Max(High(A), High(B)) do
    if (i > High(A)) or (i > High(B)) or (A[i] <> B[i]) then
    begin
      if (i <= High(A)) and ((i > High(B)) or (A[i] < B[i])) then
        Result := A[i]
      else
        Result := B[i];
      Exit(Copy(Result, 1, Pos(#0, Result) - 1));
    end;
end;

{ Whether each file of AChanges is of the kinds in git status now that
  FStats has for it: what the plan was read against (WholeStampChanged
  takes them from FStats) is not older than the index. A file taken out
  of the index but kept on disk (git rm --cached) holds the same bytes,
  but is deleted now, not modified. }
function TRepoFrame.KindsLive(const AChanges: TGittanChanges): boolean;
var
  Paths, Fresh: TStringList;
  Seen, Now: TStringArray;
  i: integer;
begin
  Result := False;
  Paths := TStringList.Create;
  Fresh := TStringList.Create;
  try
    Paths.UseLocale := False;
    Paths.CaseSensitive := True;
    Paths.Sorted := True;
    Paths.Duplicates := dupIgnore;
    for i := 0 to High(AChanges) do
      Paths.Add(AChanges[i].Path);
    Fresh.CaseSensitive := True;
    if not FRepo.ChangedPaths(Fresh) then
      Exit;
    Seen := ComposeKindsOf(Paths, nil);
    Now := ComposeKindsOf(Paths, Fresh);
  finally
    Fresh.Free;
    Paths.Free;
  end;
  if Length(Seen) <> Length(Now) then
    Exit;
  for i := 0 to High(Seen) do
    if Seen[i] <> Now[i] then
      Exit;
  Result := True;
end;

{ A diff per file, as the commit takes it (FileChanges): at most
  ComposeMaxDiffs of them, the files past that whole and without lines
  to show, so a tree with thousands of changed files still opens. A file
  the plan has in blocks is diffed past that too: whole, it would be no
  commit's any more (SyncPlan), and the commits that had only its blocks
  would go with their messages, once a file changed before it took its
  place among those diffed. Such a file whose diff cannot be read (git
  failed) would lose its place the same way, so it is named in
  FComposeUnread, and what asked leaves the plan as it is. A file whose
  key (ComposeKey) is what it was the last time is taken from then
  (FComposeMemos), unless it is one of AFresh, the files to read anew
  whatever was kept: a sorted list, so IndexOf finds a file without a
  scan of it per changed file. }
function TRepoFrame.ComposeChanges(AFresh: TStrings): TGittanChanges;
const
  ComposeMaxDiffs = 400;
var
  Lines, Kept, Split: TStringList;
  Part: TGittanChanges;
  Memos: TComposeMemos;
  Key: string;
  i, j, Diffs: integer;
  Got, Diff, Found: boolean;

  function PlannedInBlocks(const APath: string): boolean;
  var
    At: integer;
  begin
    Result := Split.Find(APath, At);
  end;

begin
  Result := nil;
  Memos := nil;
  Diffs := 0;
  FComposeUnread := '';
  Lines := nil;
  { Where each file's memo is, and the files the plan has in blocks:
    one look per file, not one at every memo or change of the plan,
    which was 200 million comparisons for 20,000 files. }
  Split := nil;
  Kept := TStringList.Create;
  try
    Kept.UseLocale := False;
    Kept.CaseSensitive := True;
    Kept.Sorted := True;
    Kept.Duplicates := dupIgnore;
    for i := 0 to High(FComposeMemos) do
      Kept.AddObject(FComposeMemos[i].Path, TObject(PtrInt(i)));
    Split := TStringList.Create;
    Split.UseLocale := False;
    Split.CaseSensitive := True;
    Split.Sorted := True;
    Split.Duplicates := dupIgnore;
    for i := 0 to High(FCommitPlan) do
      for j := 0 to High(FCommitPlan[i].Changes) do
        if FCommitPlan[i].Changes[j].Block <> 0 then
          Split.Add(FCommitPlan[i].Changes[j].Path);
    for i := 0 to High(FStats) do
    begin
      if FStats[i].Kind = ckConflict then
        Continue;
      { A submodule with changes inside it alone, its commit the one
        recorded: nothing a commit here takes. One moved to another
        commit (1 added, 1 deleted) stays. }
      if (FStats[i].Kind = ckModified) and (FStats[i].Added = 0) and
        (FStats[i].Deleted = 0) and not FStats[i].Binary and
        (SubmoduleAt(FStats[i].Path) >= 0) then
        Continue;
      Diff := not FStats[i].Binary and ((Diffs < ComposeMaxDiffs) or
        PlannedInBlocks(FStats[i].Path));
      if Diff then
        Inc(Diffs);
      Key := ComposeKey(FStats[i], Diff);
      Found := False;
      if (Key <> '') and ((AFresh = nil) or (AFresh.IndexOf(FStats[i].Path) < 0)) and
        Kept.Find(FStats[i].Path, j) then
      begin
        j := PtrInt(Kept.Objects[j]);
        if (FComposeMemos[j].Key = Key) and (FComposeMemos[j].Head = FSnapHead) then
        begin
          Part := FComposeMemos[j].Part;
          Found := True;
        end;
      end;
      if not Found then
      begin
        Got := False;
        if Diff then
        begin
          if Lines = nil then
          begin
            Lines := TStringList.Create;
            Screen.BeginWaitCursor;
          end;
          Got := FRepo.FileChanges(FStats[i].Path, Lines);
          if not Got and (FComposeUnread = '') and PlannedInBlocks(FStats[i].Path) then
            FComposeUnread := FStats[i].Path;
        end;
        { Only a modified file is split: a new, deleted or renamed one is
          one block, the whole of it. }
        if Got then
          Part := FileChangesOf(FStats[i].Path, Lines, FStats[i].Kind = ckModified,
            FStats[i].Added, FStats[i].Deleted)
        else
          Part := FileChangesOf(FStats[i].Path, nil, False, FStats[i].Added, FStats[i].Deleted);
        { A diff that failed is not kept: the next time tries again. }
        if not Diff or Got then
          Found := Key <> '';
      end;
      if Found then
      begin
        SetLength(Memos, Length(Memos) + 1);
        Memos[High(Memos)].Key := Key;
        Memos[High(Memos)].Path := FStats[i].Path;
        Memos[High(Memos)].Head := FSnapHead;
        Memos[High(Memos)].Part := Part;
      end;
      for j := 0 to High(Part) do
        Insert(Part[j], Result, Length(Result));
    end;
  finally
    Split.Free;
    Kept.Free;
    if Lines <> nil then
    begin
      Screen.EndWaitCursor;
      Lines.Free;
    end;
  end;
  { What is not changed any more is dropped. }
  FComposeMemos := Memos;
end;

procedure TRepoFrame.UpdateSplitItem;
var
  i: integer;
  Any: boolean;
begin
  if FSplitItem = nil then
    Exit;
  Any := False;
  for i := 0 to High(FStats) do
    if FStats[i].Kind <> ckConflict then
      Any := True;
  { Not while the agent plans from the menu: its plan would open a
    second dialog over this one's. }
  FComposeItem.Enabled := CanCompose and Any and not FComposing and
    ((FSplitJob = nil) or FComposeOpen);
  { The Commit section's button with it, as the job starts and ends
    without the section being gone through (UpdateCommitState). }
  if FComposeButton <> nil then
    FComposeButton.Ready := CanCompose and (FChoosableCount > 0) and not FComposing and
      ((FSplitJob = nil) or FComposeOpen);
  FSplitItem.Visible := AIAvailable;
  if FSplitJob <> nil then
  begin
    FSplitItem.Caption := rsSplitStopMenu;
    FSplitItem.Enabled := True;
    Exit;
  end;
  FSplitItem.Caption := rsSplitMenu;
  FSplitItem.Enabled := AIAvailable and FComposeItem.Enabled;
end;

{ Stops the agent while it plans; shows the plan it gave, when one is
  held; else asks for one. }
procedure TRepoFrame.MenuSplitClick(Sender: TObject);
begin
  if FSplitJob <> nil then
  begin
    AbandonSplitJob;
    UpdateSplitItem;
    Exit;
  end;
  if (FCommitPlan <> nil) and (FPlanAgent <> '') then
    ShowPlan
  else
    StartSplitJob;
end;

procedure TRepoFrame.MenuComposeClick(Sender: TObject);
begin
  { The Commit section's button takes a click while it is dim too. }
  if (Sender = FComposeButton) and not FComposeButton.Ready then
    Exit;
  ShowPlan;
end;

procedure TRepoFrame.StartSplitJob;
var
  Changes: TGittanChanges;
begin
  if (FSplitJob <> nil) or not AIAvailable or not CanCompose then
    Exit;
  { Before the changes are read, so an edit while they are is seen. }
  FSplitStamps := TakeWholeStamps;
  FAskedSources := ComposeAllSources;
  Changes := ComposeChanges;
  if Changes = nil then
    Exit;
  { Without the diff of a file the plan has in blocks, the agent would
    see it whole and plan it so. }
  if FComposeUnread <> '' then
  begin
    StatusNote(Format(rsPlanUnread, [FComposeUnread]), True);
    Exit;
  end;
  { The plan held, one the user made by hand too, stays until the agent
    has given another (SplitJobDone): a failed or stopped job loses
    nothing. }
  FSplitBranch := ComposeBranch;
  FSplitJob := TGittanSplitJob.Create(FRepo.Root, FAI, Changes);
  FSplitJob.OnDone := @SplitJobDone;
  FSplitJob.Start;
  FStatus.ShowBusyFor(FSplitJob, Format(rsSplitting, [AgentName]), HintSparkle);
  UpdateSplitItem;
end;

{ The plan is shown in the dialog, one commit too: what the user has
  ticked and written stays until the dialog is answered. }
procedure TRepoFrame.SplitJobDone(Sender: TObject);
var
  Job: TGittanSplitJob;
  Done: TGittanComposePlanned;
begin
  Job := TGittanSplitJob(Sender);
  if Job <> FSplitJob then
    Exit;
  FSplitJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  FStatus.EndBusy(Job);
  { Asked from the Compose dialog, which is still open: it takes the
    plan, or why there is none. }
  if Assigned(FPlanDone) then
  begin
    Done := FPlanDone;
    FPlanDone := nil;
    { A plan for the branch the dialog was opened on, which a checkout
      while the agent planned would have the dialog keep for another. }
    if Job.Ok and (ComposeBranch <> FComposeBranch) then
      Done(nil, rsPlanAnswerBranch)
    else if Job.Ok then
    begin
      FPlanAgent := Job.AgentName;
      { The dialog shows the changes the agent planned from now, and
        the renames as they were when they were read for it. }
      FPlanStamps := FSplitStamps;
      FComposeReviewed := FAskedSources;
      Done(Job.Plan, '');
    end
    else
      Done(nil, Job.Error);
  end
  else if not Job.Ok then
    BannerError(Format(rsSplitFailed, [Job.AgentName]), Job.Error)
  { Another branch's changes are what the dialog would show it with, and
    Commit All would commit it there: the plan held stays. }
  else if (Job.Plan <> nil) and (ComposeBranch <> FSplitBranch) then
    StatusNote(rsPlanAnswerBranch, True)
  else if Job.Plan <> nil then
  begin
    FCommitPlan := Job.Plan;
    FPlanAgent := Job.AgentName;
    { An edit while the agent planned is no part of what it wrote its
      messages for: ShowPlan stamps its files as they were asked. Taken
      from this job now, so that asking again before the plan is shown,
      without an answer, leaves the stamps of the plan held. }
    FAskedStamps := FSplitStamps;
    FPlanAsked := True;
    if Length(FCommitPlan) = 1 then
      StatusNote(Format(rsPlanOne, [Job.AgentName]));
    FPlanWaiting := True;
    ShowAnswers;
  end;
  UpdateSplitItem;
end;

{ The Compose dialog asks the agent and stays open for the answer. }
function TRepoFrame.ComposePlan(ADone: TGittanComposePlanned): boolean;
begin
  FComposeUnread := '';
  { Not another branch's changes for the plan of the one the dialog was
    opened on, which Close keeps. }
  if ComposeBranch <> FComposeBranch then
  begin
    ADone(nil, rsPlanAskBranch);
    Exit(True);
  end;
  StartSplitJob;
  Result := FSplitJob <> nil;
  if Result then
  begin
    FPlanDone := ADone;
    Exit;
  end;
  { The dialog shows why, as an answer that failed: the changes may have
    gone, or the repository changed, while it was open. }
  if FComposeUnread <> '' then
    ADone(nil, Format(rsPlanUnread, [FComposeUnread]))
  else if not AIAvailable or not CanCompose then
    ADone(nil, rsPlanNotNow)
  else if not FStatsOk then
    ADone(nil, rsPlanStatusUnread)
  else
    ADone(nil, rsComposeNothing);
  Result := True;
end;

procedure TRepoFrame.ComposeStopPlan;
begin
  FPlanDone := nil;
  AbandonSplitJob;
  UpdateSplitItem;
end;

procedure TRepoFrame.AbandonSplitJob;
begin
  FPlanWaiting := False;
  FPlanDone := nil;
  if FSplitJob = nil then
    Exit;
  FSplitJob.Stop(False);
  FStatus.EndBusy(FSplitJob);
  FBlameZombies.Add(FSplitJob);
  FSplitJob := nil;
end;

{ Whether git pairs a file of the plan's commit AIndex with another
  rename source now than when the dialog read the plan
  (FComposeReviewed), or cannot tell. }
function TRepoFrame.ShownRenamed(AIndex: integer): boolean;
var
  Paths: TStringList;
  i: integer;
begin
  Paths := TStringList.Create;
  try
    Paths.UseLocale := False;
    Paths.CaseSensitive := True;
    Paths.Sorted := True;
    Paths.Duplicates := dupIgnore;
    for i := 0 to High(FCommitPlan[AIndex].Changes) do
      Paths.Add(FCommitPlan[AIndex].Changes[i].Path);
    Result := SameSources(ComposeReviewedSources(Paths), ComposeLiveSources(Paths)) <> '';
  finally
    Paths.Free;
  end;
end;

procedure TRepoFrame.ShowPlan;
var
  Changes: TGittanChanges;
  Setup: TGittanComposeSetup;
  Look: TGittanComposeLook;
  Answer: TGittanComposeAction;
  Merged, Unsure: TStringArray;
  Shown: TGittanChanges;
  Index, Had, i, k: integer;
  Reviewed: TStringList;
begin
  { One dialog at a time, and none while the agent plans for the menu:
    its answer shows the dialog (SplitJobDone), and the plan of a dialog
    opened meanwhile would be written back over the agent's. }
  if not CanCompose or FComposing or FComposeOpen or (FSplitJob <> nil) then
    Exit;
  Setup := Default(TGittanComposeSetup);
  { What stat tells of each file before its changes are read for the
    dialog: an edit from then on is seen, by Show in Commit Section and
    by Commit All, of a file planned whole (WholeStampChanged). }
  FPlanStamps := TakeWholeStamps;
  { The agent's plan from the menu, shown the first time: a file it was
    given keeps the stamp it had then, so Commit All stops at one edited
    since (WholeStampChanged), and the dialog is looked at again. }
  if FPlanAsked then
    KeepAskedStamps(FPlanStamps);
  { No changes read is not no changes: a status git failed to give would
    drop the plan as if all of it were committed. }
  if not FStatsOk then
  begin
    StatusNote(rsPlanStatusUnread, True);
    Exit;
  end;
  Changes := ComposeChanges;
  if Changes = nil then
  begin
    FCommitPlan := nil;
    FPlanAsked := False;
    StatusNote(rsComposeNothing);
    Exit;
  end;
  { Synced with a file whole that the plan has in blocks, the plan
    would lose those blocks from their commits. }
  if FComposeUnread <> '' then
  begin
    StatusNote(Format(rsPlanUnread, [FComposeUnread]), True);
    Exit;
  end;
  { Without a plan, one commit of everything with the message written
    so far, for the user to take apart. }
  if FCommitPlan = nil then
  begin
    FPlanAgent := '';
    FCommitPlan := OneCommitPlan(Changes, Trim(FCommitMemo.Text));
    Setup.Fresh := True;
  end
  else
    SyncPlan(FCommitPlan, Changes);
  if AIAvailable and (FSplitJob = nil) then
    Setup.Agent := AgentName;
  Setup.Who := CommitterLine;
  Setup.Template := FCommitTemplate;
  Setup.OnWho := @ComposeWho;
  Setup.OnPlan := @ComposePlan;
  Setup.OnStopPlan := @ComposeStopPlan;
  Setup.Unborn := FSnapHead = '';
  { The options of the Commit section's More menu, which every commit
    of Commit All is made with. Sign Off is read again, as git config
    may have changed it from outside, so the commits are made as the
    dialog says. }
  FSignOff := FRepo.SignOff(FRepoConfig.SignOff);
  UpdateCommitOptions;
  { Kept as the dialog is told them, for the commits of Commit All: a
    refresh while the dialog is open may read Sign Off anew (the
    repository's config edited from outside), and the commits would
    then be made otherwise than it says. }
  FComposeSignOff := FSignOff;
  FComposeSkipHooks := FSkipHooks;
  FComposeCoAuthors := Copy(FCoAuthors);
  if FComposeSignOff then
    Setup.Options := rsSignOffItem;
  if FComposeSkipHooks then
    Setup.Options := Setup.Options + ', ' + rsSkipHooksItem;
  for i := 0 to High(FComposeCoAuthors) do
    Setup.Options := Setup.Options + ', ' + Format(rsComposeCoAuthor, [FComposeCoAuthors[i]]);
  if Copy(Setup.Options, 1, 2) = ', ' then
    Delete(Setup.Options, 1, 2);
  { The lines of a change as the change view shows them. }
  Look := Default(TGittanComposeLook);
  Look.Template := Edit;
  EditCalcBookmarkColor(Edit, bmAdded, Look.Added);
  EditCalcBookmarkColor(Edit, bmDeleted, Look.Deleted);
  EditCalcBookmarkColor(Edit, bmGap, Look.Header);
  if App.Lexers.Loaded then
    Look.Lexers := App.Lexers;
  Look.Root := FRepo.Root;
  Look.ListBack := Palette.Popup;
  Look.ListText := Palette.Text;
  Look.ListDim := Palette.Dim;
  Look.ListLine := Palette.Border;
  Look.ListSelected := Palette.Hover;
  Look.ListDot := Palette.Accent;
  Look.ListAdded := Palette.Added;
  Look.ListDeleted := Palette.Deleted;
  { Commit Again of a planned commit that failed is held to the plan and
    branch Commit All had then (FRetryPlanned), which this dialog takes
    the place of. }
  if FNoticeCommit and FNoticePlanned and FNotice.Visible and not FNotice.Busy then
  begin
    FNotice.Close;
    FNoticeCommit := False;
  end;
  FPlanAsked := False;
  FComposeOpen := True;
  FComposeBranch := ComposeBranch;
  FComposeHead := ComposeHead;
  { The renames as the dialog shows them: what git pairs each new path
    with is held to this until it is committed. }
  Reviewed := TStringList.Create;
  try
    Reviewed.UseLocale := False;
    Reviewed.CaseSensitive := True;
    Reviewed.Sorted := True;
    Reviewed.Duplicates := dupIgnore;
    for i := 0 to High(FCommitPlan) do
      for k := 0 to High(FCommitPlan[i].Changes) do
        Reviewed.Add(FCommitPlan[i].Changes[k].Path);
    FComposeReviewed := ComposeLiveSources(Reviewed);
  finally
    Reviewed.Free;
  end;
  try
    Answer := ComposeCommits(FCommitPlan, Setup, Look, Index);
  finally
    FComposeOpen := False;
  end;
  case Answer of
    cdCommitAll:
    begin
      FShownPaths := nil;
      FShownKept := nil;
      KeepComposeShown;
      { With the options as the dialog told of them (FComposeSignOff
        and the others, taken as it opened): the More menu stays
        enabled while the commits are made, and a change there is for
        a later commit by hand, not for the rest of the plan. }
      FComposeOptionsBack := False;
      FComposing := True;
      FComposeLeft := Length(FCommitPlan);
      FComposeMade := 0;
      ComposeNext;
    end;
    cdShow:
      if (Index >= 0) and (Index <= High(FCommitPlan)) and CanCompose then
      begin
        { The files may have been edited while the dialog was open: the
          plan is read against the changes once more, as before every
          commit of Commit All. A block that came since is then some
          other commit's and left out of this one; a commit that lost a
          change or got one is looked at again before it is included. }
        Had := Length(FCommitPlan[Index].Changes);
        { A file taken whole is the same change however it is edited
          (SameChange): held against how it was shown, as Commit All
          does. A copy, since SyncPlan writes into the plan. }
        Shown := Copy(FCommitPlan[Index].Changes);
        { Not read against another branch's changes, which would empty
          the plan, as Commit All does not (ComposeNext). }
        if ComposeBranch <> FComposeBranch then
          StatusNote(rsPlanBranch, True)
        { Nor against a status git failed to give, which has no changes. }
        else if not FStatsOk then
          StatusNote(rsPlanStatusUnread, True)
        else
        begin
          Changes := ComposeChanges;
          if FComposeUnread <> '' then
            StatusNote(Format(rsPlanUnread, [FComposeUnread]), True)
          else
          begin
            SyncPlan(FCommitPlan, Changes, Index, Merged, Unsure);
            { A file whose blocks are one whole change now went to one
              commit with the count unchanged: looked at again too. So is
              a file shown whole that stat tells was edited since, and a
              block edited into one that took its place, the count the same;
              and a file with the same edit in several commits, of which
              it cannot be told any more which is which. }
            if (Index < 0) or (Length(FCommitPlan[Index].Changes) <> Had) or
              (Merged <> nil) or (Unsure <> nil) or ShownRenamed(Index) or (ChangeLost(Shown, FCommitPlan[Index].Changes) <> '') or (WholeNotShown(Shown, FCommitPlan[Index].Changes) <> '') or
              (WholeStampChanged(Shown, PlanStampsOf(Shown), FCommitPlan[Index].Changes) <> '') or
              { The kinds stat and the stamps were read with may be
                older than the index: git is asked again. }
              not KindsLive(FCommitPlan[Index].Changes) then
              StatusNote(rsPlanStale, True)
            else
            begin
              ApplyPlannedCommit(Index);
              SaveShownChoice;
              if Length(FCommitPlan) > 1 then
                StatusNote(Format(rsPlanTicked, [Index + 1, Length(FCommitPlan)]));
            end;
          end;
        end;
      end;
  end;
  UpdateSplitItem;
end;

{ The files of the plan's commit AIndex are ticked and the others
  not. A ticked file's changes left out are those the plan's other
  commits take of it; the files not ticked keep theirs. Its message
  goes in the field; one without empties the field when it holds
  another commit's of the plan, and leaves what the user typed. }
procedure TRepoFrame.ApplyPlannedCommit(AIndex: integer; AFocus: boolean);
var
  Files: TStringList;
  Paths: TStringArray;
  Others: TGittanKeepArray;
  i, k: integer;
  Chosen: boolean;
begin
  if not CommitChoosing or (FCommitJob <> nil) or (AIndex < 0) or
    (AIndex > High(FCommitPlan)) then
    Exit;
  Files := TStringList.Create;
  try
    Paths := PlanPaths(FCommitPlan, AIndex);
    for i := 0 to High(Paths) do
      Files.Add(Paths[i]);
    Files.CaseSensitive := True;
    Files.Sorted := True;
    for i := 0 to High(FStats) do
      if FStats[i].Kind <> ckConflict then
      begin
        Chosen := Files.IndexOf(FStats[i].Path) >= 0;
        SetCommitChosen(i, Chosen);
        if Chosen then
        begin
          FLeftOut.Clear(FStats[i].Path);
          Others := PlanLeftOut(FCommitPlan, AIndex, FStats[i].Path);
          for k := 0 to High(Others) do
            FLeftOut.Add(FStats[i].Path, Others[k]);
        end;
      end;
  finally
    Files.Free;
  end;
  ApplyCommitChecks;
  if (FView = gvChanges) and (FCurrentPath <> '') then
    RebuildKeeps;
  if FCommitPlan[AIndex].Message <> '' then
    FCommitMemo.Text := FCommitPlan[AIndex].Message
  else
    for i := 0 to High(FCommitPlan) do
      if (FCommitPlan[i].Message <> '') and
        (Trim(FCommitMemo.Text) = Trim(FCommitPlan[i].Message)) then
      begin
        FCommitMemo.Text := '';
        Break;
      end;
  if AFocus then
  begin
    MenuCommitClick(nil);
    FCommitMemo.SelStart := 0;
  end;
  UpdateCommitState;
end;

{ The plan's first commit, as the Commit button would make it, on the
  branch the dialog was opened on (FComposeBranch): a checkout from
  outside meanwhile, or between two of the commits, stops it. The
  plan is read against the changes again first: the commit made before
  is gone from it then, and so is what the user changed meanwhile. It
  stops at a commit without a message (changes that came since the
  plan was made), when the commit cannot start, and after as many
  commits as the plan had, should one leave its changes behind. }
{ Skip Hooks and the co-authors put back after Commit All, as after a
  single commit: each only when it is still as the plan was made with
  it. One changed in the More menu meanwhile was set for the next commit
  by hand, and stays. }
procedure TRepoFrame.ComposeOptionsBack;
var
  i: integer;
  Same: boolean;
begin
  { Once for a run of Commit All, at its last commit or where it ends:
    what the user sets after that is not held against what the plan
    was made with a second time. }
  if FComposeOptionsBack then
    Exit;
  FComposeOptionsBack := True;
  if FSkipHooks = FComposeSkipHooks then
    FSkipHooks := False;
  Same := Length(FCoAuthors) = Length(FComposeCoAuthors);
  for i := 0 to High(FCoAuthors) do
    Same := Same and (FCoAuthors[i] = FComposeCoAuthors[i]);
  if Same then
    FCoAuthors := nil;
end;

procedure TRepoFrame.ComposeNext;
var
  i, At, Follow: integer;
  Next: TStringList;
  Merged, Unsure: TStringArray;
  Edited: string;
  Remaining: TGittanChanges;
  Readable: boolean;
begin
  if not FComposing then
    Exit;
  { The plan was agreed to for the branch it was shown on, and is not
    read against another one's changes: after a stash and a checkout
    there are none, and the plan would be emptied for good. }
  if ComposeBranch <> FComposeBranch then
  begin
    ComposeEnd(rsComposeBranch);
    Exit;
  end;
  { Nor for another commit of it, or of a detached HEAD, which has no
    name to tell: a reset or checkout from outside would have the rest
    made on a history the user did not look at, and a push waiting for
    the plan send the branch with part of it. Each commit Commit All
    made moved FComposeHead along (CommitJobDone). }
  if ComposeHead <> FComposeHead then
  begin
    ComposeEnd(rsComposeMoved);
    Exit;
  end;
  { A status git failed to give has no changes, and the plan would be
    read as all committed: it stays as it is for another try. }
  if not FStatsOk then
  begin
    ComposeEnd(rsComposeStatusUnread);
    Exit;
  end;
  FComposeSeen := ComposeChanges;
  { The plan is not read against a file it has in blocks that came
    whole, its diff not read: it stays as it is for another try. }
  if FComposeUnread <> '' then
  begin
    ComposeEnd(rsComposeUnread);
    Exit;
  end;
  Follow := -1;
  SyncPlan(FCommitPlan, FComposeSeen, Follow, Merged, Unsure);
  { The same edit in several commits, fewer of it now and one not where
    it was: the commit to make may have been given another's, which is
    the same lines and passes for its own (ChangeLost). }
  if Unsure <> nil then
  begin
    ComposeEnd(StringReplace(Format(rsComposeUnsure, [FComposeMade, Unsure[0]]),
      '%', '%%', [rfReplaceAll]));
    Exit;
  end;
  { Blocks git drew anew went into one commit: what that one takes is
    not what the user agreed to, so they look at it first. }
  if Merged <> nil then
  begin
    { ComposeEnd formats its note once more, so any % the path put in
      is doubled. }
    ComposeEnd(StringReplace(Format(rsComposeMerged, [FComposeMade, Merged[0]]),
      '%', '%%', [rfReplaceAll]));
    Exit;
  end;
  { A block edited or undone since the plan was agreed to is gone from
    its commit, which is not made without it under the message written
    for it. The commits made are gone from the plan, so the first left
    is the agreed one FComposeMade on. A plan emptied while agreed
    commits are left lost theirs too, and does not end as if done. }
  if FComposeMade <= High(FComposeAgreed) then
  begin
    if FCommitPlan <> nil then
      Remaining := FCommitPlan[0].Changes
    else
      Remaining := nil;
    Edited := ChangeLost(FComposeAgreed[FComposeMade].Changes, Remaining);
    if Edited <> '' then
    begin
      ComposeEnd(StringReplace(Format(rsComposeLost, [FComposeMade, Edited]),
        '%', '%%', [rfReplaceAll]));
      Exit;
    end;
  end;
  { A file taken whole is the same change however it was edited
    (SameChange): one that is not what the user reviewed is not
    committed under the message written for it. }
  if FCommitPlan <> nil then
  begin
    Edited := WholeNotShown(FComposeShown, FCommitPlan[0].Changes);
    { Nor can its text and counts tell an edit of a binary, of a file
      past those diffed or past the lines its text holds, nor of one
      that comes in blocks now (SyncPlan): what stat told of it before
      the dialog read it does. }
    if Edited = '' then
      Edited := WholeStampChanged(FComposeShown, FComposeWholeStamps, FCommitPlan[0].Changes);
    if Edited <> '' then
    begin
      ComposeEnd(StringReplace(Format(rsComposeWholeChanged, [FComposeMade, Edited]),
        '%', '%%', [rfReplaceAll]));
      Exit;
    end;
  end;
  { The files of the commit to make, as they are now, at the first
    change of each: each is read for it, so not those of the commits
    after. }
  FComposeStamps := nil;
  FComposeKinds := nil;
  FComposeSources := nil;
  SetLength(FComposeStamps, Length(FComposeSeen));
  if FCommitPlan <> nil then
  begin
    Next := TStringList.Create;
    try
      Next.UseLocale := False;
      Next.CaseSensitive := True;
      Next.Sorted := True;
      Next.Duplicates := dupIgnore;
      for i := 0 to High(FCommitPlan[0].Changes) do
        Next.Add(FCommitPlan[0].Changes[i].Path);
      { #0, which no fingerprint is, for a file that could not be
        read: ComposeAsSeen says no to it. }
      for i := 0 to High(FComposeSeen) do
        if ((i = 0) or (FComposeSeen[i - 1].Path <> FComposeSeen[i].Path)) and
          Next.Find(FComposeSeen[i].Path, At) then
        begin
          FComposeStamps[i] := ComposeStamp(FComposeSeen[i].Path, Readable);
          if not Readable then
            FComposeStamps[i] := #0;
        end;
      FComposeKinds := ComposeKindsOf(Next, nil);
      { The renames as they were reviewed, not as git pairs them now:
        a deletion staged meanwhile of another file of the same bytes
        has git take that for the source, and the commit would delete
        it under this message. One that is still so goes on as it is. }
      FComposeSources := ComposeReviewedSources(Next);
      Edited := SameSources(FComposeSources, ComposeLiveSources(Next));
    finally
      Next.Free;
    end;
    if Edited = #0 then
    begin
      ComposeEnd(rsComposeStatusUnread);
      Exit;
    end
    else if Edited <> '' then
    begin
      ComposeEnd(StringReplace(Format(rsComposeRenamed, [FComposeMade, Edited]),
        '%', '%%', [rfReplaceAll]));
      Exit;
    end;
  end;
  if FCommitPlan = nil then
    ComposeEnd('')
  else if (FComposeLeft <= 0) or not CanCompose then
    ComposeEnd(rsComposeStopped)
  { The template alone is no message either (MessageBlank): StartCommit
    would start nothing. }
  else if (Trim(FCommitPlan[0].Message) = '') or ((Trim(FCommitTemplate) <> '') and
    (Trim(AdjustLineBreaks(FCommitPlan[0].Message)) = Trim(AdjustLineBreaks(FCommitTemplate)))) then
    ComposeEnd(rsComposeChanged)
  else
  begin
    Dec(FComposeLeft);
    ApplyPlannedCommit(0, False);
    SaveComposeChoice;
    StartCommit;
    if FCommitJob = nil then
    begin
      Inc(FComposeLeft);
      { StartCommit asks again after its questions. }
      if ComposeBranch <> FComposeBranch then
        ComposeEnd(rsComposeBranch)
      else if ComposeHead <> FComposeHead then
        ComposeEnd(rsComposeMoved)
      else
        ComposeEnd(rsComposeStopped);
    end;
  end;
end;

{ The plan's files taken whole as the dialog showed them, which Commit
  All was agreed to with (WholeNotShown), and the plan itself, each
  commit's changes a copy, since SyncPlan writes into them (ChangeLost).
  Of each file taken whole, what stat told (FileStatStamp, cheap for
  thousands of files) before the dialog read its changes (FPlanStamps),
  in FComposeWholeStamps. }
procedure TRepoFrame.KeepComposeShown;
var
  i, j: integer;
begin
  FComposeShown := nil;
  for i := 0 to High(FCommitPlan) do
    for j := 0 to High(FCommitPlan[i].Changes) do
      if FCommitPlan[i].Changes[j].Block = 0 then
        Insert(FCommitPlan[i].Changes[j], FComposeShown, Length(FComposeShown));
  FComposeWholeStamps := PlanStampsOf(FComposeShown);
  FComposeAgreed := Copy(FCommitPlan);
  for i := 0 to High(FComposeAgreed) do
    FComposeAgreed[i].Changes := Copy(FCommitPlan[i].Changes);
end;

{ What stat tells of the file APath of the work tree (FileStatStamp)
  after an "x", so a file not there has one too: '' is none taken.
  Before it the file's kinds in git status (AKinds, StatKinds): a file
  taken out of the index but kept on disk (git rm --cached) holds the
  same bytes and stat, but would be committed as deleted. A
  submodule's folder keeps its stat through a checkout inside it: after
  a "#" its checked out commit (FileFingerprint), and a #0 that no
  later look matches (WholeStampChanged) when that could not be
  asked: no path holds one, while a link's target, which a link to a
  folder has there, may end in any other character. }
function TRepoFrame.WholeStamp(const APath: string; AKinds: TStringList): string;
var
  Full: string;
  Ok: boolean;
  At: integer;
begin
  Full := IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(APath);
  Result := 'x' + FileStatStamp(Full);
  if AKinds.Find(APath, At) then
    Result := IntToStr(PtrInt(AKinds.Objects[At])) + Result;
  if (SubmoduleAt(APath) >= 0) or DirectoryExists(Full) then
  begin
    Result := Result + '#' + FileFingerprint(Full, Ok);
    if not Ok then
      Result := Result + #0;
  end;
end;

{ Each changed file of FStats, sorted for WholeStamp, with the kinds of
  its entries as a set's bits in its object; the caller frees it. }
function TRepoFrame.StatKinds: TStringList;
var
  i, At: integer;
begin
  Result := TStringList.Create;
  Result.UseLocale := False;
  Result.CaseSensitive := True;
  Result.Sorted := True;
  for i := 0 to High(FStats) do
  begin
    if not Result.Find(FStats[i].Path, At) then
      At := Result.AddObject(FStats[i].Path, nil);
    Result.Objects[At] := TObject(PtrInt(Result.Objects[At]) or (PtrInt(1) shl Ord(FStats[i].Kind)));
  end;
end;

{ The mode in a stamp of WholeStamp: its last field, the submodule's
  commit after it left out. }
function StampMode(const AStamp: string): string;
var
  i: integer;
begin
  Result := AStamp;
  i := Pos('#', Result);
  if i > 0 then
    SetLength(Result, i - 1);
  i := Length(Result);
  while (i > 0) and (Result[i] <> '/') do
    Dec(i);
  Delete(Result, 1, i);
end;

{ The kinds in a stamp of WholeStamp, as a set's bits: the digits
  before its "x", 0 for none. }
function StampKinds(const AStamp: string): PtrInt;
begin
  Result := StrToInt64Def(Copy(AStamp, 1, Pos('x', AStamp) - 1), 0);
end;

{ The path of a change of AChanges, whole or a block, of a file AShown
  has whole with a stamp (AStamps, beside AShown's changes) that is
  another now; '' for none. A block is held to it too: a file planned
  whole that comes in blocks now (SyncPlan puts them in its place, a
  deletion restored but a line, a file come under those diffed) is
  not committed under the message written for it, unless stat tells
  the same of it. A block of a file AShown does not have whole is held
  to its mode alone in FPlanStamps, as the dialog read it: its lines
  are compared anew (ComposeAsSeen), but they do not tell a chmod. Nor
  do they tell a file taken out of the index and kept on disk (git rm
  --cached) since, whose blocks are the same and which the commit
  would delete: such a block is held to the file's kinds in git status
  as the dialog read them too, and a kind it did not have then stops
  it. Modified alone may come, as a rename or a new file is once an
  earlier commit of the plan took some of its blocks. A
  stamp that ends in #0 (WholeStamp, a look that failed) matches
  nothing. }
function TRepoFrame.WholeStampChanged(const AShown: TGittanChanges;
  const AStamps: TStringArray; const AChanges: TGittanChanges): string;
var
  Stamped, Planned, Kinds: TStringList;
  i, At: integer;
  Stamp, Fresh: string;
begin
  Result := '';
  Stamped := TStringList.Create;
  Planned := TStringList.Create;
  Kinds := StatKinds;
  try
    Stamped.UseLocale := False;
    Stamped.CaseSensitive := True;
    Stamped.Sorted := True;
    Stamped.Duplicates := dupIgnore;
    Planned.UseLocale := False;
    Planned.CaseSensitive := True;
    Planned.Sorted := True;
    Planned.Duplicates := dupIgnore;
    for i := 0 to High(AShown) do
      if (i <= High(AStamps)) and (AStamps[i] <> '') then
        Stamped.AddObject(AShown[i].Path, TObject(PtrInt(i)));
    for i := 0 to High(FPlanStamps.Paths) do
      Planned.AddObject(FPlanStamps.Paths[i], TObject(PtrInt(i)));
    for i := 0 to High(AChanges) do
    begin
      { A file's blocks are side by side: its stat is taken once. }
      if (i > 0) and (AChanges[i - 1].Path = AChanges[i].Path) then
        Continue;
      if Stamped.Find(AChanges[i].Path, At) then
      begin
        Stamp := AStamps[PtrInt(Stamped.Objects[At])];
        if (Stamp[Length(Stamp)] = #0) or (WholeStamp(AChanges[i].Path, Kinds) <> Stamp) then
          Exit(AChanges[i].Path);
      end
      else if (AChanges[i].Block <> 0) and Planned.Find(AChanges[i].Path, At) then
      begin
        Stamp := FPlanStamps.Stamps[PtrInt(Planned.Objects[At])];
        Fresh := WholeStamp(AChanges[i].Path, Kinds);
        if (StampMode(Fresh) <> StampMode(Stamp)) or
          (StampKinds(Fresh) and not StampKinds(Stamp) and
          not (PtrInt(1) shl Ord(ckModified)) <> 0) then
          Exit(AChanges[i].Path);
      end;
    end;
  finally
    Kinds.Free;
    Planned.Free;
    Stamped.Free;
  end;
end;

{ What stat tells of each changed file but a conflict (WholeStamp), as
  ComposeChanges goes through them: taken before it reads them. }
function TRepoFrame.TakeWholeStamps: TComposeWholeStamps;
var
  i, n: integer;
  Kinds: TStringList;
begin
  Result := Default(TComposeWholeStamps);
  SetLength(Result.Paths, Length(FStats));
  SetLength(Result.Stamps, Length(FStats));
  n := 0;
  Kinds := StatKinds;
  try
    for i := 0 to High(FStats) do
      if FStats[i].Kind <> ckConflict then
      begin
        Result.Paths[n] := FStats[i].Path;
        Result.Stamps[n] := WholeStamp(FStats[i].Path, Kinds);
        Inc(n);
      end;
  finally
    Kinds.Free;
  end;
  SetLength(Result.Paths, n);
  SetLength(Result.Stamps, n);
end;

{ The stamp of each file of AStamps that FAskedStamps has, in place of
  the one in AStamps: the agent's plan was written for the files as
  they were then. }
procedure TRepoFrame.KeepAskedStamps(var AStamps: TComposeWholeStamps);
var
  Asked: TStringList;
  i, At: integer;
begin
  Asked := TStringList.Create;
  try
    Asked.UseLocale := False;
    Asked.CaseSensitive := True;
    Asked.Sorted := True;
    Asked.Duplicates := dupIgnore;
    for i := 0 to High(FAskedStamps.Paths) do
      Asked.AddObject(FAskedStamps.Paths[i], TObject(PtrInt(i)));
    for i := 0 to High(AStamps.Paths) do
      if Asked.Find(AStamps.Paths[i], At) then
        AStamps.Stamps[i] := FAskedStamps.Stamps[PtrInt(Asked.Objects[At])];
  finally
    Asked.Free;
  end;
end;

{ Beside each change of AChanges taken whole, its file's stamp in
  FPlanStamps; '' for a block and a file not stamped. }
function TRepoFrame.PlanStampsOf(const AChanges: TGittanChanges): TStringArray;
var
  Paths: TStringList;
  i, At: integer;
begin
  Result := nil;
  SetLength(Result, Length(AChanges));
  Paths := TStringList.Create;
  try
    Paths.UseLocale := False;
    Paths.CaseSensitive := True;
    Paths.Sorted := True;
    Paths.Duplicates := dupIgnore;
    for i := 0 to High(FPlanStamps.Paths) do
      Paths.AddObject(FPlanStamps.Paths[i], TObject(PtrInt(i)));
    for i := 0 to High(AChanges) do
      if (AChanges[i].Block = 0) and Paths.Find(AChanges[i].Path, At) then
        Result[i] := FPlanStamps.Stamps[PtrInt(Paths.Objects[At])];
  finally
    Paths.Free;
  end;
end;

procedure TRepoFrame.ComposeNextAsync(Data: PtrInt);
begin
  ComposeNext;
end;

{ Commit All is over: with ANote when it stopped short, else how many
  commits it made, unless the last commit's banner says it. }
procedure TRepoFrame.ComposeEnd(const ANote: string);
var
  Offer: boolean;
begin
  FComposing := False;
  FComposeShown := nil;
  FComposeWholeStamps := nil;
  FComposeAgreed := nil;
  { Skip Hooks and the co-authors were kept for the plan's next commit,
    which is not made: they are not the next commit by hand's. }
  if FComposeMade > 0 then
  begin
    ComposeOptionsBack;
    UpdateCommitOptions;
  end;
  UpdateSplitItem;
  UpdateRemoteItems;
  { The last commit's banner offers the push or the pull, as a single
    commit's does (CommitJobDone, which left it to here, Push being
    dimmed while Commit All ran): not when the plan stopped short, nor
    when a fetch, pull or push waits to go, which goes below. }
  Offer := (ANote = '') and (FComposeMade > 0) and not FPendingRemote and
    OfferCommitRemote(FComposeHead, FComposeSubject);
  if ANote <> '' then
    StatusNote(Format(ANote, [FComposeMade]), True)
  else if not Offer and (FComposeMade = 1) then
    StatusNote(rsComposeDoneOne)
  else if not Offer and (FComposeMade > 1) then
    StatusNote(Format(rsComposeDone, [FComposeMade]));
  { A fetch, pull or push asked for while the plan's commits were made
    waited for all of them (CommitJobDone): it goes once they are made,
    or with the background fetch's end when that still runs; a plan
    stopped short is no branch to push, and it is dropped. Last, so its
    busy note is not written over. }
  if FPendingRemote then
    if ANote <> '' then
    begin
      FPendingRemote := False;
      StatusNote(rsComposeWaitingDropped, True);
    end
    else if (FAutoFetchJob = nil) and (FCommitJob = nil) then
      RunPendingRemote;
end;

{ ---------------------------------------------------------------------------
  Fixing a finding
  --------------------------------------------------------------------------- }

{ What tells a finding apart, among the review's and the shown: its
  path, its line as the agent gave it and its text. }
function FindingKey(const AThread: TGittanReviewThread): string;
begin
  Result := AThread.Path + #0 + IntToStr(AThread.OriginalLine) + #0 +
    AThread.Comments[0].Body;
end;

procedure TRepoFrame.FixFindingClick(AThread: integer);
var
  Finding: TGittanReviewThread;
begin
  if (AThread < 0) or (AThread > High(FShown)) then
    Exit;
  Finding := FShown[AThread];
  if FFixJob <> nil then
  begin
    if FFixKey = FindingKey(Finding) then
    begin
      AbandonFixJob;
      Edit.Invalidate;
      FEditOld.Invalidate;
    end
    else
      StatusNote(Format(rsFixBusy, [AgentName]));
    Exit;
  end;
  if not AIAvailable or FRepo.IsRange or (Finding.Agent = '') then
    Exit;
  FFixKey := FindingKey(Finding);
  FFixJob := TGittanFixJob.Create(FRepo.Root, FAI, FRepo.Base, Finding);
  FFixJob.OnDone := @FixJobDone;
  FFixJob.Start;
  FStatus.ShowBusyFor(FFixJob, Format(rsFixing, [AgentName, Finding.Line, Finding.Path]), HintSparkle);
  Edit.Invalidate;
  FEditOld.Invalidate;
end;

{ The fix is written as a discard (refused when the file changed since
  it was read, or while it is being edited), so Undo Discard takes it
  back; its finding is marked resolved, which folds its card. }
procedure TRepoFrame.FixJobDone(Sender: TObject);
var
  Job: TGittanFixJob;
  Agent, Err, Why, Key: string;
  i: integer;
begin
  Job := TGittanFixJob(Sender);
  if Job <> FFixJob then
    Exit;
  FFixJob := nil;
  FFixKey := '';
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  FStatus.EndBusy(Job);
  Agent := Job.AgentName;
  Why := Job.Why;
  if not Job.Ok then
    BannerError(Format(rsFixFailed, [Agent]), Job.Error)
  else if not Job.Changed then
    StatusNote(Format(rsFixNone, [Agent, Why]))
  else if EditingRepoPath(Job.Finding.Path) then
    StatusNote(Format(rsFixEditing, [Agent, Job.Finding.Path]), True)
  else if not DiscardBlock(Job.Block, Err) then
    StatusNote(Format(rsFixWriteFailed, [Err]), True)
  else
  begin
    NoteDiscard(Job.Block);
    Key := FindingKey(Job.Finding);
    for i := 0 to High(FAIThreads) do
      if FindingKey(FAIThreads[i]) = Key then
        FAIThreads[i].Resolved := True;
    if Why = '' then
      Why := rsResolvedAIUndo;
    CollectShownThreads;
    RefreshRepository;
    UpdateDiscardItems;
    RebuildIfChanges;
    StatusNote(Format(rsFixed, [Agent, Job.Finding.Path, Why]));
    Exit;
  end;
  Edit.Invalidate;
  FEditOld.Invalidate;
end;

procedure TRepoFrame.AbandonFixJob;
begin
  if FFixJob = nil then
    Exit;
  FFixJob.Stop(False);
  FStatus.EndBusy(FFixJob);
  FBlameZombies.Add(FFixJob);
  FFixJob := nil;
  FFixKey := '';
end;

{ ---------------------------------------------------------------------------
  Explaining lines
  --------------------------------------------------------------------------- }

{ The rows the selection spans when it spans more than one and holds
  ARow (ARow -1 for the caret's), else ARow's alone. A selection that
  ends at the start of a row does not take that row. }
procedure WhyRows(AEd: TATSynEdit; ARow: integer; out AFrom, ATo: integer);
var
  X1, Y1, X2, Y2: integer;
  Sel: boolean;
begin
  if ARow < 0 then
    ARow := AEd.Carets[0].PosY;
  AFrom := ARow;
  ATo := ARow;
  AEd.Carets[0].GetRange(X1, Y1, X2, Y2, Sel);
  if Sel and (X2 = 0) and (Y2 > Y1) then
    Dec(Y2);
  if Sel and (Y2 > Y1) and (ARow >= Y1) and (ARow <= Y2) then
  begin
    AFrom := Y1;
    ATo := Y2;
  end;
end;

procedure TRepoFrame.MenuWhyClick(Sender: TObject);
var
  FromRow, ToRow: integer;
begin
  if FWhyJob <> nil then
  begin
    StartWhyJob(-1, -1);
    Exit;
  end;
  WhyRows(Edit, -1, FromRow, ToRow);
  StartWhyJob(FromRow, ToRow);
end;

procedure TRepoFrame.MenuWhyEditClick(Sender: TObject);
var
  FromRow, ToRow: integer;
begin
  if FWhyJob <> nil then
  begin
    StartWhyJob(-1, -1);
    Exit;
  end;
  if (FPopupEd <> Edit) or (FPopupRow < 0) then
    Exit;
  WhyRows(Edit, FPopupRow, FromRow, ToRow);
  StartWhyJob(FromRow, ToRow);
end;

{ The lines in the commit the history starts from (ChunkLines,
  HistoryRef), as Code History takes them; the card goes under the last
  row that has a line, on the new side, or the old for a removed one. }
procedure TRepoFrame.StartWhyJob(AFromRow, AToRow: integer);
var
  FromLine, ToLine, r, Line: integer;
begin
  if FWhyJob <> nil then
  begin
    AbandonWhyJob;
    UpdateAIReviewItems;
    Exit;
  end;
  if not AIAvailable or (FRepo.Root = '') then
    Exit;
  if (FView <> gvChanges) or (FCurrentPath = '') or (FEditPath <> '') then
  begin
    StatusNote(rsWhyNeedsChanges);
    Exit;
  end;
  if not ChunkLines(AFromRow, AToRow, FromLine, ToLine) then
  begin
    StatusNote(rsNoHistoryYet);
    Exit;
  end;
  FWhyThread := Default(TGittanReviewThread);
  FWhyThread.Path := FCurrentPath;
  for r := Min(AToRow, High(FRows)) downto AFromRow do
  begin
    Line := FRows[r].Line;
    if (Line < 0) then
      Continue;
    if (Line <= High(FNewNum)) and (FNewNum[Line] > 0) then
      FWhyThread.Line := FNewNum[Line]
    else if (Line <= High(FOldNum)) and (FOldNum[Line] > 0) then
    begin
      FWhyThread.Line := FOldNum[Line];
      FWhyThread.LeftSide := True;
    end
    else
      Continue;
    Break;
  end;
  FWhyThread.OriginalLine := FWhyThread.Line;
  FWhyKey := AIReviewKey;
  FWhyJob := TGittanWhyJob.Create(FRepo.Root, FAI, FCurrentPath, HistoryRef, FromLine,
    ToLine);
  FWhyJob.OnDone := @WhyJobDone;
  FWhyJob.Start;
  FStatus.ShowBusyFor(FWhyJob, Format(rsWhyLooking, [AgentName, FromLine, ToLine, FCurrentPath]),
    HintSparkle);
  UpdateAIReviewItems;
end;

{ The explanation is a card among the review's findings for the
  comparison it was asked in, in place of one for the same line; it
  goes with them on Clear AI Review. One asked in another comparison
  than the findings held, while theirs is the one shown, is dropped
  rather than drop them. }
procedure TRepoFrame.WhyJobDone(Sender: TObject);
var
  Job: TGittanWhyJob;
  T: TGittanReviewThread;
  i: integer;
begin
  Job := TGittanWhyJob(Sender);
  if Job <> FWhyJob then
    Exit;
  FWhyJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  FStatus.EndBusy(Job);
  if not Job.Ok then
  begin
    BannerError(Format(rsWhyFailed, [Job.AgentName]), Job.Error);
    UpdateAIReviewItems;
    Exit;
  end;
  if (FAIThreadsKey <> FWhyKey) and (Length(FAIThreads) > 0) and
    (FAIThreadsKey = AIReviewKey) then
  begin
    UpdateAIReviewItems;
    Exit;
  end;
  T := FWhyThread;
  T.Agent := Job.AgentName;
  T.Severity := WhySeverity;
  SetLength(T.Comments, 1);
  T.Comments[0].Author := Job.AgentName;
  T.Comments[0].Body := Job.Text;
  T.Comments[0].Created := LocalTimeToUniversal(Now);
  if FAIThreadsKey <> FWhyKey then
  begin
    FAIThreads := nil;
    FAIThreadsKey := FWhyKey;
  end;
  for i := High(FAIThreads) downto 0 do
    if (FAIThreads[i].Severity = WhySeverity) and (FAIThreads[i].Path = T.Path) and
      (FAIThreads[i].Line = T.Line) and (FAIThreads[i].LeftSide = T.LeftSide) then
      Delete(FAIThreads, i, 1);
  Insert(T, FAIThreads, Length(FAIThreads));
  StatusNote(Format(rsWhyDone, [Job.AgentName, Job.FromLine, Job.ToLine, Job.Path]));
  CollectShownThreads;
  FileTree.Invalidate;
  RebuildIfChanges;
  UpdateAIReviewItems;
end;

procedure TRepoFrame.AbandonWhyJob;
begin
  if FWhyJob = nil then
    Exit;
  FWhyJob.Stop(False);
  FStatus.EndBusy(FWhyJob);
  FBlameZombies.Add(FWhyJob);
  FWhyJob := nil;
end;

{ ---------------------------------------------------------------------------
  The AI notice, and summarizing the changes
  --------------------------------------------------------------------------- }

{ The notice with the sparkle, its dots moving: what an agent is doing
  when the answer is to be read there. It takes no focus and stays
  until it is closed; the job goes on without it, and its answer shows
  it again. }
procedure TRepoFrame.ShowAIBusy(const ATitle: string; AStop: TNotifyEvent);
begin
  FAINotice.MarkColor := AgentColor;
  FAINotice.Popup(ATitle, '', True);
  FAIStop := AStop;
  if Assigned(AStop) then
    FAINotice.SetButtons([rsAIStop]);
end;

procedure TRepoFrame.ShowAIAnswer(const ATitle, AMarkdown, APlain: string);
begin
  FAIStop := nil;
  FAINotice.MarkColor := AgentColor;
  FAINotice.PopupMarkdown(ATitle, AMarkdown, APlain);
  FAINotice.SetButtons([rsAICopy]);
end;

{ Busy, its one button stops the agent; over an answer it copies it. }
procedure TRepoFrame.AINoticeButton(Sender: TObject; AIndex: integer);
begin
  if FAINotice.Busy then
  begin
    if Assigned(FAIStop) then
      FAIStop(Self);
  end
  else
  begin
    Clipboard.AsText := FAINotice.PlainDetail;
    StatusNote(rsAICopied);
  end;
end;

{ A commit the answer names (LinkCommits) is shown as a click on one in
  the summary shows it; the answer stays beside it. }
procedure TRepoFrame.AINoticeLink(Sender: TObject; const AURL: string);
begin
  if (Pos(CommitLinkScheme, AURL) = 1) and (FRepo.Root <> '') then
    ShowBlameCommit(Copy(AURL, Length(CommitLinkScheme) + 1, MaxInt));
end;

procedure TRepoFrame.MenuSummarizeClick(Sender: TObject);
begin
  if FSummaryJob <> nil then
  begin
    AbandonSummaryJob;
    FAINotice.Close;
    UpdateAIReviewItems;
  end
  else
    StartSummaryJob;
end;

{ Summarizes what the change view compares, as a review reviews it: the
  commits since the base, or a range's, and the diff. }
procedure TRepoFrame.StartSummaryJob;
var
  Paths: TStringList;
  i: integer;
begin
  if (FSummaryJob <> nil) or not AIAvailable or (FRepo.Root = '') then
    Exit;
  Paths := TStringList.Create;
  try
    for i := 0 to High(FStats) do
      Paths.Add(FStats[i].Path);
    FSummaryJob := TGittanSummaryJob.Create(FRepo.Root, FAI, FRepo.Base, FRepo.IsRange,
      Paths);
  finally
    Paths.Free;
  end;
  FSummaryJob.OnDone := @SummaryJobDone;
  FSummaryJob.Start;
  FStatus.ShowBusyFor(FSummaryJob, Format(rsSummarizing, [AgentName]), HintSparkle);
  ShowAIBusy(Format(rsSummarizingTitle, [AgentName]), @MenuSummarizeClick);
  UpdateAIReviewItems;
end;

procedure TRepoFrame.SummaryJobDone(Sender: TObject);
var
  Job: TGittanSummaryJob;
begin
  Job := TGittanSummaryJob(Sender);
  if Job <> FSummaryJob then
    Exit;
  FSummaryJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  FStatus.EndBusy(Job);
  if Job.Ok then
    ShowAIAnswer(Format(rsSummaryTitle, [Job.AgentName]), Job.Markdown, Job.Text)
  else
  begin
    FAINotice.Close;
    BannerError(Format(rsSummaryFailed, [Job.AgentName]), Job.Error);
  end;
  UpdateAIReviewItems;
end;

procedure TRepoFrame.AbandonSummaryJob;
begin
  if FSummaryJob = nil then
    Exit;
  FSummaryJob.Stop(False);
  FStatus.EndBusy(FSummaryJob);
  FBlameZombies.Add(FSummaryJob);
  FSummaryJob := nil;
end;
