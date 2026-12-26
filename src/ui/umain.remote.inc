{ ---------------------------------------------------------------------------
  Fetch, pull and push
  ---------------------------------------------------------------------------
  Repository > Fetch, Pull and Push, and the same in a list that drops up from
  the status bar's "2 ahead, 5 behind origin/main", with the commit graph last. Each runs in a
  thread (gittan.remotejob), one at a time and not while a commit runs;
  the status bar says what is going on meanwhile, and a notice in the
  middle of the form (gittan.notice) shows what git and the hooks write
  as they run: at once for a push with a pre-push hook, which may run
  the tests, else after NoticeDelay, so a quick fetch shows none. A pull
  that finds the branch diverged asks whether to merge or rebase (a
  branch rewritten here is asked about before, MenuPullClick), a
  push the remote rejects offers to pull first, or, when the upstream
  has commits the branch lacks (as after a rebase of pushed commits), to
  force the push with --force-with-lease; a forced push that finds the
  remote moved since the last fetch offers to fetch. Any other failure
  shows git's reason. The same job also pushes a branch to a remote it
  then tracks, pushes tags, deletes a branch or a tag on a remote,
  clones (umain.clone.inc), and updates and adds submodules
  (umain.submodules.inc). }
const
  saPull = 0;
  saPush = 1;
  saFetch = 2;
  saGraph = 3;
  saForcePush = 4;

procedure TRepoFrame.UpdateRemoteItems;
var
  Can: boolean;
begin
  { Nor between two of Commit All's commits: one waiting for the
    background fetch goes from ComposeEnd, as from a commit's end. }
  Can := (FRepo <> nil) and (FRepo.Root <> '') and (FRemoteJob = nil) and
    (FCommitJob = nil) and not FComposing;
  HoldWatcher;
  { The status bar's buttons are dimmed while a job runs, from its start,
    which also moves what it says into their row. }
  UpdateStatusTransport;
  if FFetchItem = nil then
    Exit;
  FFetchItem.Enabled := Can;
  FPullItem.Enabled := Can;
  FPushItem.Enabled := Can;
  FForcePushItem.Enabled := Can and FHasUpstream;
  FPushNoVerifyItem.Enabled := Can;
  FStopPushItem.Enabled := (FRemoteJob <> nil) and FRemoteJob.Stoppable and
    not FRemoteJob.Stopped;
  FRemotesItem.Enabled := Can;
  FIssueTrackerItem.Enabled := Can;
  FCloneItem.Enabled := (FRemoteJob = nil) and (FCommitJob = nil);
  FInitItem.Enabled := FCloneItem.Enabled;
  UpdateSubmoduleItems;
  UpdateBranchItems;
  UpdateStashItems;
end;

procedure TRepoFrame.StartRemote(AKind: TGittanRemoteKind; AMode: TGittanPullMode;
  const AArg, ARemote: string; ANoVerify: boolean; const APending: string);
var
  Remote, Ref: string;
begin
  if (FRepo.Root = '') or (FRemoteJob <> nil) or (FCommitJob <> nil) or FComposing then
    Exit;
  { Two fetches or a fetch and a pull would fight over the same refs:
    this one waits for the background fetch, which is quick. }
  if FAutoFetchJob <> nil then
  begin
    { One waits; a second is refused rather than put in its place. }
    if FPendingRemote then
    begin
      FStatus.ShowBusy(rsAlreadyWaiting, HintFetch);
      Exit;
    end;
    FPendingRemote := True;
    FPendingKind := AKind;
    FPendingMode := AMode;
    FPendingArg := AArg;
    FPendingRemoteName := ARemote;
    FPendingNoVerify := ANoVerify;
    FPendingSubmodules := APending;
    FPendingHead := CheckoutId;
    FStatus.ShowBusy(rsWaitingForFetch, HintFetch);
    Exit;
  end;
  { An extension may stop a push or a pull (push.before, pull.before). }
  if (AKind in [rkPush, rkForcePush, rkPushBranch, rkPushTag]) and
    ExtListens('push.before') then
  begin
    Remote := ARemote;
    Ref := AArg;
    { A plain push goes to the upstream, else to the remote it is set to. }
    if (AKind in [rkPush, rkForcePush]) and (Remote = '') then
      if not FRepo.SplitRemoteRef(FRepo.Upstream(FBranch), Remote, Ref) then
      begin
        Remote := FRepo.RemoteFor('');
        Ref := FBranch;
      end;
    if not ExtFire('push.before', TJSONObject.Create(['branch', FBranch, 'remote', Remote,
      'ref', Ref, 'kind', ExtRemoteKind(AKind)])) then
      Exit;
  end;
  if (AKind = rkPull) and not ExtFire('pull.before', TJSONObject.Create(['branch', FBranch,
      'mode', ExtPullMode(AMode)])) then
    Exit;
  FRemoteAhead := FAhead;
  { What a pull brings in is counted from here when it is done. }
  if AKind = rkPull then
    FRemoteHead := FRepo.CommitId('HEAD')
  else
    FRemoteHead := '';
  { Deleting on a remote is a push too, and runs the hook, unless it is
    skipped. }
  FNoticeHook := (AKind in [rkPush, rkForcePush, rkPushBranch, rkPushTag, rkDeleteRemote,
    rkDeleteRemoteTag]) and not ANoVerify and FRepo.HasHook('pre-push');
  FRemoteJob := TGittanRemoteJob.Create(FRepo.Root, AKind, AMode, AArg, ARemote);
  FRemoteJob.NoVerify := ANoVerify;
  FRemoteJob.Pending := APending;
  { Of a pull, to tell what came after it (LeftRemoteJobDone). }
  if (AKind = rkPull) or (AKind = rkSubmoduleUpdate) and (APending = '') then
    FRemoteJob.Planned := FPullSubPending;
  if (AKind = rkSubmoduleUpdate) and (APending = '') then
    FRemoteJob.Recorded := FSubRecorded;
  { What the user asks to pull, which the job checks is still there. }
  if AKind = rkPull then
    FRemoteJob.Checkout := CheckoutName;
  FRemoteJob.OnDone := @RemoteJobDone;
  FRemoteJob.OnOutput := @RemoteJobOutput;
  if AKind = rkLfsFetch then
    FRemoteJob.Refs := FLfsRefs;
  FPushSilent := False;
  FPushStop := False;
  HoldWatcher;
  FRemoteJob.Start;
  FPushTimer.Enabled := FRemoteJob.Stoppable;
  if FRemoteJob.Stoppable then
    ShowPushBusy
  else
    case AKind of
      rkFetch: FStatus.ShowBusy(rsFetching, HintFetch);
      rkPull: FStatus.ShowBusy(rsPulling, HintDown);
      rkSubmoduleUpdate:
        if AArg = '' then
          FStatus.ShowBusy(rsSubUpdatingAll)
        else
          FStatus.ShowBusy(Format(rsSubUpdating, [SubUpdateNames(AArg)]));
      rkLfsFetch:
        FStatus.ShowBusy(Format(rsLfsDownloading, [ExtractFileName(AArg)]),
          HintDown);
      rkLfsPull: FStatus.ShowBusy(rsLfsPulling, HintDown);
      rkLfsInstall: FStatus.ShowBusy(rsLfsInstalling);
      rkLfsLock: FStatus.ShowBusy(Format(rsLfsLocking, [AArg]));
      rkLfsUnlock, rkLfsForceUnlock: FStatus.ShowBusy(Format(rsLfsUnlocking, [AArg]));
    end;
  if FNoticeHook then
    ShowRemoteNotice
  else
    FNoticeTimer.Enabled := True;
  UpdateRemoteItems;
  UpdateCommitState;
end;

{ What the status bar says of the push or the deletion under way. }
procedure TRepoFrame.ShowPushBusy;
begin
  if FNoticeHook then
  begin
    FStatus.ShowBusy(rsRunningHook);
    Exit;
  end;
  case FRemoteJob.Kind of
    rkPush: FStatus.ShowBusy(rsPushing, HintUp);
    rkForcePush: FStatus.ShowBusy(rsForcePushing, HintUp);
    rkPushBranch:
      FStatus.ShowBusy(Format(rsPushingTo, [FRemoteJob.Arg, FRemoteJob.Remote]), HintUp);
    rkPushTag:
      if FRemoteJob.Arg = '' then
        FStatus.ShowBusy(Format(rsPushingTags, [FRemoteJob.Remote]), HintUp)
      else
        FStatus.ShowBusy(Format(rsPushingTo, [FRemoteJob.Arg, FRemoteJob.Remote]), HintUp);
    rkDeleteRemote, rkDeleteRemoteTag:
      FStatus.ShowBusy(Format(rsDeletingRemote, [FRemoteJob.Arg]), HintUp);
  end;
end;

{ A push has no time limit, as a server running its hooks may be as
  silent as one that is gone: the silence is shown, and after a minute
  the user may stop it. Nothing more is said until git writes again. }
procedure TRepoFrame.PushTimerTimer(Sender: TObject);
var
  Ms: QWord;
  Told: string;
begin
  if (FRemoteJob = nil) or not FRemoteJob.Stoppable or FRemoteJob.Stopped then
  begin
    FPushTimer.Enabled := False;
    Exit;
  end;
  Ms := FRemoteJob.SilentMs;
  if Ms < PushSilentFrom then
  begin
    if not FPushSilent then
      Exit;
    FPushSilent := False;
    ShowPushBusy;
    if FNotice.Visible and FNotice.Busy then
      FNotice.Title := RemoteNoticeTitle;
    if FPushStop then
    begin
      FPushStop := False;
      if FNotice.Visible and FNotice.Busy then
        FNotice.SetButtons([]);
    end;
    Exit;
  end;
  FPushSilent := True;
  Told := RemoteNoticeTitle;
  if FNoticeHook then
    FStatus.ShowBusy(Told)
  else
    FStatus.ShowBusy(Told, HintUp);
  { The notice comes back when it can stop the push, if it was closed. }
  if not FPushStop and (Ms >= PushStopFrom) then
  begin
    FPushStop := True;
    ShowRemoteNotice;
  end
  else if FNotice.Visible and FNotice.Busy then
    FNotice.Title := Told;
end;

procedure TRepoFrame.StopPush;
begin
  if (FRemoteJob = nil) or not FRemoteJob.Stoppable then
    Exit;
  FRemoteJob.StopPush;
  FPushTimer.Enabled := False;
  FNoticeTimer.Enabled := False;
  FNotice.Close;
  FStatus.ShowBusy(rsStoppingPush, HintUp);
  UpdateRemoteItems;
end;

procedure TRepoFrame.MenuStopPushClick(Sender: TObject);
begin
  StopPush;
end;

function TRepoFrame.RemoteNoticeTitle: string;
var
  Seconds: QWord;
begin
  Result := '';
  if FRemoteJob = nil then
    Exit;
  if FPushSilent then
  begin
    Seconds := FRemoteJob.SilentMs div 1000;
    Result := Format('%d:%.2d', [Seconds div 60, Seconds mod 60]);
    if FNoticeHook then
      Exit(Format(rsPushHookSilent, [Result]))
    else
      Exit(Format(rsPushSilent, [Result]));
  end;
  if FNoticeHook then
    Exit(rsNoticeHook);
  case FRemoteJob.Kind of
    rkFetch: Result := rsNoticeFetching;
    rkPull: Result := rsNoticePulling;
    rkPush: Result := rsNoticePushing;
    rkForcePush: Result := rsNoticeForcePushing;
    rkPushBranch: Result := Format(rsNoticePushingTo, [FRemoteJob.Arg, FRemoteJob.Remote]);
    rkPushTag:
      if FRemoteJob.Arg = '' then
        Result := Format(rsNoticePushingTo, [rsTheTags, FRemoteJob.Remote])
      else
        Result := Format(rsNoticePushingTo, [FRemoteJob.Arg, FRemoteJob.Remote]);
    rkDeleteRemote: Result := Format(rsNoticeDeleting, [FRemoteJob.Arg]);
    rkDeleteRemoteTag: Result := Format(rsNoticeDeletingOn, [FRemoteJob.Arg,
        FRemoteJob.Remote]);
    rkClone: Result := Format(rsNoticeCloning, [CloneFolderName(FRemoteJob.Arg)]);
    rkSubmoduleUpdate:
      if FRemoteJob.Arg = '' then
        Result := rsNoticeSubUpdatingAll
      else
        Result := Format(rsNoticeSubUpdating, [SubUpdateNames(FRemoteJob.Arg)]);
    rkSubmoduleAdd: Result := Format(rsNoticeSubAdding, [FRemoteJob.Path]);
    rkFetchPull: Result := Format(rsNoticeFetchingPull, [StrToIntDef(FRemoteJob.Arg, 0)]);
    rkLfsFetch: Result := Format(rsNoticeLfsDownloading, [ExtractFileName(FRemoteJob.Arg)]);
    rkLfsPull: Result := rsNoticeLfsPulling;
    rkLfsInstall: Result := rsNoticeLfsInstalling;
    rkLfsLock: Result := Format(rsNoticeLfsLocking, [FRemoteJob.Arg]);
    rkLfsUnlock, rkLfsForceUnlock: Result := Format(rsNoticeLfsUnlocking, [FRemoteJob.Arg]);
  end;
end;

{ The notice shows the output in the editor's font, as a terminal
  would. }
procedure TRepoFrame.ShowRemoteNotice;
begin
  FNoticeTimer.Enabled := False;
  if FRemoteJob = nil then
    Exit;
  FNotice.DetailFont.Assign(Edit.Font);
  FNotice.Popup(RemoteNoticeTitle, FRemoteJob.Progress, True);
  if not FNoticeHook then
    FNotice.Progress := TransferProgress(FRemoteJob.Progress);
  { From the notice on, a job is in the Dock too, also once the notice
    is closed. }
  FDockJob := True;
  ShowDockProgress;
  { The system may ask now whether Gittan may tell when it is done. }
  OsNotifyPrepare;
  if FPushStop then
    FNotice.SetButtons([rsStopAction]);
end;

procedure TRepoFrame.NoticeTimerTimer(Sender: TObject);
begin
  ShowRemoteNotice;
end;

{ Once git itself reports the push, the hook has had its say. }
procedure TRepoFrame.RemoteJobOutput(Sender: TObject);
var
  Job: TGittanRemoteJob;
begin
  Job := TGittanRemoteJob(Sender);
  if Job <> FRemoteJob then
    Exit;
  if FNoticeHook and PushTransferStarted(Job.Progress) then
  begin
    FNoticeHook := False;
    { git has just written, so the count of a silent hook ends too. }
    FPushSilent := False;
    ShowPushBusy;
    FNotice.Title := RemoteNoticeTitle;
    if FPushStop then
    begin
      FPushStop := False;
      FNotice.SetButtons([]);
    end;
  end;
  if FNotice.Visible then
  begin
    FNotice.Detail := Job.Progress;
    { A hook's own output says nothing of the push. }
    if not FNoticeHook then
      FNotice.Progress := TransferProgress(Job.Progress);
  end;
  ShowDockProgress;
end;

{ How far the remote job has come, in the Dock: not known while its
  pre-push hook runs. }
procedure TRepoFrame.ShowDockProgress;
begin
  if not FDockJob or (FRemoteJob = nil) then
    Exit;
  if FNoticeHook then
    DockProgressSet(Self, -1)
  else
    DockProgressSet(Self, TransferProgress(FRemoteJob.Progress));
end;

procedure TRepoFrame.EndDockProgress(AOk: boolean);
begin
  if not FDockJob then
    Exit;
  FDockJob := False;
  DockProgressDone(Self, AOk);
end;

{ What a pull could not do with the submodules after it, and no more: an
  update of those submodules with all in them (UpdateSubmodulesAsk) would
  take one inside them off the user's commit, which the pull left. It
  moves none the user did, so nothing is asked. }
procedure TRepoFrame.PullSubmodulesAgainClick(Sender: TObject);
begin
  if FPullSubPending = '' then
    Exit;
  if CanSubmoduleAction then
    StartRemote(rkSubmoduleUpdate, pmAuto, PendingSubmodules(FPullSubPending), '', False,
      FPullSubPending);
  if ((FRemoteJob <> nil) and (FRemoteJob.Pending = FPullSubPending)) or
    (FPendingRemote and (FPendingSubmodules = FPullSubPending)) then
    Exit;
  { Something else runs, or waits (which StartRemote said): the click
    closed the banner, and nothing else offers what is left. }
  if not FPendingRemote then
    StatusNote(rsSubBusy, True);
  OfferPullSubmodules;
end;

{ What the last pull left, kept for the repository open now as another
  opens in its place. }
procedure TRepoFrame.KeepPullSubPending;
begin
  if FRepo.Root <> '' then
    SavePullSubPending(FRepo.Root, FPullSubPending, FPullSubTitle, FPullSubDetail);
end;

{ APending, with the banner's title and detail, in place of what is kept
  for the repository ARoot; '' keeps nothing for it. }
procedure TRepoFrame.SavePullSubPending(const ARoot, APending, ATitle, ADetail: string);
var
  i: integer;
begin
  i := FPullSubRoots.IndexOf(ARoot);
  if i >= 0 then
    ForgetPullSubPending(i);
  if APending = '' then
    Exit;
  FPullSubRoots.Add(ARoot);
  FPullSubSaved.Add(APending);
  FPullSubTitles.Add(ATitle);
  FPullSubDetails.Add(ADetail);
end;

{ A pull, or an update of the submodules, that went on after another
  repository opened in its place: what it left of the submodules is kept
  for its own, or offered at once when that is open again. Nothing else
  is told of it. }
procedure TRepoFrame.LeftRemoteJobDone(Sender: TObject);
var
  Job: TGittanRemoteJob;
  Was, Rest, Title, Detail: string;
  i: integer;
  Open: boolean;
begin
  Job := TGittanRemoteJob(Sender);
  FLeftRemoteJobs.Remove(Job);
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  Open := FRepo.Root = Job.Root;
  i := FPullSubRoots.IndexOf(Job.Root);
  Was := '';
  Title := '';
  Detail := '';
  if Open then
  begin
    Was := FPullSubPending;
    Title := FPullSubTitle;
    Detail := FPullSubDetail;
  end
  else if i >= 0 then
  begin
    Was := FPullSubSaved[i];
    Title := FPullSubTitles[i];
    Detail := FPullSubDetails[i];
  end;
  Rest := Was;
  if Job.Kind = rkPull then
  begin
    if Job.SubmodulePending = '' then
      Exit;
    { A newer pull may have ended before it: what that left goes first,
      and its words stay. }
    Rest := MergeLatePending(Job.SubmodulePending, Job.Planned, Was);
    if (Was = '') or (Was = Job.Planned) then
    begin
      Title := Format(rsPulledSubmodulesFailed, [rsPulled]);
      Detail := Job.SubmoduleError;
    end;
  end
  { An update did some of what it was of; what another pull has added since
    stays. }
  else if (Was <> '') and (Job.Pending <> '') then
  begin
    if Job.Ok then
      Rest := MergeDonePending(Job.Pending, '', Was)
    else
      Rest := MergeDonePending(Job.Pending, Job.SubmodulePending, Was);
  end
  else if (Was <> '') and (Job.Planned <> '') then
    Rest := MergeDonePending(Job.Planned, Job.SubmodulePending, Was);
  if Rest = Was then
    Exit;
  if not Open then
  begin
    SavePullSubPending(Job.Root, Rest, Title, Detail);
    Exit;
  end;
  FPullSubPending := Rest;
  FPullSubTitle := Title;
  FPullSubDetail := Detail;
  { The tab may be in the background. }
  if Rest <> '' then
    MarkNews;
  OfferPullSubmodules;
end;

procedure TRepoFrame.ForgetPullSubPending(AIndex: integer);
begin
  FPullSubRoots.Delete(AIndex);
  FPullSubSaved.Delete(AIndex);
  FPullSubTitles.Delete(AIndex);
  FPullSubDetails.Delete(AIndex);
end;

{ And its own again once it is open again, for OfferPullSubmodules. }
procedure TRepoFrame.TakeBackPullSubPending;
var
  i: integer;
begin
  i := FPullSubRoots.IndexOf(FRepo.Root);
  if i < 0 then
    Exit;
  FPullSubPending := FPullSubSaved[i];
  FPullSubTitle := FPullSubTitles[i];
  FPullSubDetail := FPullSubDetails[i];
  ForgetPullSubPending(i);
end;

{ The banner of what the last pull could not do with the submodules. }
procedure TRepoFrame.OfferPullSubmodules;
begin
  FBanner.CloseAction(@PullSubmodulesAgainClick);
  if FPullSubPending = '' then
    Exit;
  FBanner.DetailFont.Assign(Edit.Font);
  FBanner.AddAction(FPullSubTitle, FPullSubDetail, bkError, 0, rsSubUpdateAction,
    @PullSubmodulesAgainClick);
end;

{ What waited for the background fetch is not run; when it was a
  banner's update of the submodules, that is offered again. }
procedure TRepoFrame.DropPendingRemote;
begin
  FPendingRemote := False;
  if FPendingKind <> rkSubmoduleUpdate then
    Exit;
  if FPendingSubmodules = '' then
    OfferCatchUpAgain
  else if FPendingSubmodules = FPullSubPending then
    OfferPullSubmodules;
end;

{ What an update of submodules that went well did, and whether it did all
  it was asked to: what is left is left as it should be, but the user is
  not told it was updated. }
function TRepoFrame.SubmodulesDoneText(AJob: TGittanRemoteJob; out AAll: boolean): string;
begin
  AAll := (AJob.SubmodulesSkipped = '') and (AJob.SubmodulesStale = '') and
    (AJob.SubmodulesNotRedone = '');
  Result := '';
  if AJob.SubmodulesStale <> '' then
    Result := Format(rsSubStale, [SubUpdateNames(AJob.SubmodulesStale)]);
  if AJob.SubmodulesSkipped <> '' then
  begin
    if Result <> '' then
      Result := Result + '. ';
    Result := Result + Format(rsSubSkipped, [SubUpdateNames(AJob.SubmodulesSkipped)]);
  end;
  if AJob.SubmodulesNotRedone <> '' then
  begin
    if Result <> '' then
      Result := Result + '. ';
    Result := Result + Format(rsSubNotRedone, [SubUpdateNames(AJob.SubmodulesNotRedone)]);
  end;
  if not AAll then
    Exit;
  if AJob.Arg = '' then
    Result := rsSubUpdatedAll
  else
    Result := Format(rsSubUpdated, [SubUpdateNames(AJob.Arg)]);
end;

{ What a remote job that went well did, as the banner and the status
  bar say it, for a notice of the system: without the counts the refresh
  after it finds. }
function TRepoFrame.RemoteDoneText(AJob: TGittanRemoteJob): string;
var
  All: boolean;
begin
  case AJob.Kind of
    rkFetch: Result := rsFetched;
    rkPull: Result := rsPulled;
    rkPush: Result := Format(rsPushedBranch, [AJob.Branch]);
    rkForcePush: Result := Format(rsForcePushed, [AJob.Branch]);
    rkPushBranch: Result := Format(rsPushedBranchTo, [AJob.Arg, AJob.Remote + '/' + AJob.Arg]);
    rkPushTag:
      if AJob.Arg = '' then
        Result := Format(rsPushedTags, [AJob.Remote])
      else
        Result := Format(rsPushedTag, [AJob.Arg, AJob.Remote]);
    rkDeleteRemote: Result := Format(rsDeletedRemote, [AJob.Arg]);
    rkDeleteRemoteTag: Result := Format(rsDeletedRemoteTag, [AJob.Arg, AJob.Remote]);
    rkClone: Result := Format(rsCloned, [ExtractFileName(ExcludeTrailingPathDelimiter(AJob.Root))]);
    rkSubmoduleUpdate:
      Result := SubmodulesDoneText(AJob, All);
    rkSubmoduleAdd: Result := Format(rsSubAddedOk, [AJob.Path]);
    rkFetchPull: Result := Format(rsFetchedPull, [StrToIntDef(AJob.Arg, 0)]);
    rkLfsFetch: Result := Format(rsLfsDownloaded, [ExtractFileName(AJob.Arg)]);
    rkLfsPull: Result := rsLfsPulled;
    rkLfsInstall: Result := rsLfsInstalled;
    rkLfsLock: Result := Format(rsLfsLocked, [AJob.Arg]);
    rkLfsUnlock, rkLfsForceUnlock: Result := Format(rsLfsUnlocked, [AJob.Arg]);
    else
      Result := '';
  end;
end;

{ A notice of the system for a job of the Dock's that ended while Gittan
  was in the background, so the user need not keep looking: what the
  banner or the failure's notice says of it, with the first line of the
  reason. None for one the user stopped. }
procedure TRepoFrame.NotifyRemoteDone(AJob: TGittanRemoteJob; AHookFailed: boolean);
var
  Title, Body, Error: string;
  i: integer;
begin
  if not FDockJob or (AJob.Stopped and not AJob.Ok) or not AppInBackground then
    Exit;
  { A clone is of no repository open here, also when one is. }
  if (AJob.Kind <> rkClone) and (FRepo.Root <> '') then
    Title := TabTitle
  else
    Title := 'Gittan';
  { A pull whose submodules could not follow is not done: the banner says
    so, and so does the notice. }
  if AJob.Ok and (AJob.SubmoduleError <> '') then
    Body := Format(rsPulledSubmodulesFailed, [RemoteDoneText(AJob)])
  { One it left as it was, as the banner says too. }
  else if AJob.Ok and (AJob.Kind = rkPull) and (AJob.SubmodulesStale <> '') then
    Body := RemoteDoneText(AJob) + LineEnding +
      Format(rsSubStale, [SubUpdateNames(AJob.SubmodulesStale)])
  else if AJob.Ok then
    Body := RemoteDoneText(AJob)
  else
  begin
    Body := RemoteFailedTitle(AJob, AHookFailed);
    { A hook's output keeps its colours in the notice panel. }
    Error := Trim(TerminalPlainText(AJob.Error));
    i := Pos(#10, Error);
    if i > 0 then
      Error := TrimRight(Copy(Error, 1, i - 1));
    if Error <> '' then
      Body := Format(rsOsNotifyFailedWith, [Body, Error]);
  end;
  if Body <> '' then
    OsNotify(Title, Body);
end;

{ The paths of AList, NUL between them, as an array. }
function NulListJson(const AList: string): TJSONArray;
var
  Path: string;
begin
  Result := TJSONArray.Create;
  for Path in AList.Split([#0], TStringSplitOptions.ExcludeEmpty) do
    Result.Add(Path);
end;

{ The tree, the counts and the graph follow at once; then what came of
  it, or the choice git left to the user. }
procedure TRepoFrame.RemoteJobDone(Sender: TObject);
begin
  if Sender <> FRemoteJob then
    Exit;
  RemoteJobEnded(Sender);
  if (FSinceReviewed <> '') and (FRemoteJob = nil) then
    Application.QueueAsyncCall(@StartSinceAsync, 0);
  { An update of submodules that waited for this job (RunPendingSubmodules)
    runs once nothing else does, which may be a job started above. }
  if FPendingRemote and (FAutoFetchJob = nil) and (FRemoteJob = nil) and
    (FCommitJob = nil) and not FComposing then
    RunPendingRemote;
end;

{ The banner of a pull, told of by AMsg, whose submodules are left to
  do. The next Pull would not take them again: one not checked out is no
  longer new, so Update tries those ones. The banner of a pull before
  would try them too: it goes. }
procedure TRepoFrame.NotePullSubmodules(AJob: TGittanRemoteJob; const AMsg: string);
begin
  FPullSubPending := MergePending(AJob.SubmodulePending, FPullSubPending);
  FPullSubTitle := Format(rsPulledSubmodulesFailed, [AMsg]);
  FPullSubDetail := AJob.SubmoduleError;
  MarkNews;
  FBanner.DetailFont.Assign(Edit.Font);
  OfferPullSubmodules;
  if FPullSubPending = '' then
    FBanner.Add(FPullSubTitle, FPullSubDetail, bkError);
end;

{ Whether a pull that was of the checkout AWas (CheckoutName) is to be of
  what is checked out now: asked when that is another, by the name git
  gives now, as the frame's is of the last status; and again when it
  changed while that was asked. }
function TRepoFrame.AskPullOther(const AWas: string): boolean;
var
  Was, Now, Shown: string;
begin
  Was := AWas;
  Now := CheckoutName;
  while Was <> Now do
  begin
    Shown := StringReplace(Now, #1, '', []);
    if AskDlg(rsPullOtherTitle, Format(rsPullOther, [StringReplace(AWas, #1, '', []),
      Shown, Shown]), mtConfirmation, [mrYes, Format(rsPullOtherAction, [Shown]), mrCancel,
      rsCancelButton, 'IsCancel', 'IsDefault'], 0) <> mrYes then
      Exit(False);
    Was := Now;
    Now := CheckoutName;
  end;
  Result := True;
end;

{ The job goes to the finished ones when all is told: a question asked
  on the way runs the queue, and FreeBlameJobsAsync, also one queued for
  another job, would free it while it is still read. }
procedure TRepoFrame.RemoteJobEnded(Sender: TObject);
var
  Job: TGittanRemoteJob;
begin
  Job := TGittanRemoteJob(Sender);
  if Job <> FRemoteJob then
    Exit;
  FRemoteJob := nil;
  try
    TellRemoteJob(Job);
  finally
    FBlameZombies.Add(Job);
    Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  end;
end;

{ What RemoteJobEnded does with the job Job, which is no longer
  FRemoteJob. }
procedure TRepoFrame.TellRemoteJob(Job: TGittanRemoteJob);
var
  HookFailed, Always, Stopped: boolean;
  Count: integer;
  Msg: string;
  Choice: TModalResult;
begin
  MarkNews;
  { The push stopped before git reported anything of its own: the
    pre-push hook said no. }
  HookFailed := FNoticeHook and not PushTransferStarted(Job.Progress);
  FNoticeHook := False;
  FPushTimer.Enabled := False;
  FPushSilent := False;
  FPushStop := False;
  FNoticeTimer.Enabled := False;
  NotifyRemoteDone(Job, HookFailed);
  EndDockProgress(Job.Ok and (Job.SubmoduleError = ''));
  if Job.Ok and (Job.SubmoduleError = '') then
    FNotice.Finish
  else
    FNotice.Close;
  FStatus.ShowMessage('', stNormal, 0);
  { Create Pull Request waits only for the push it started, so any
    other job, those that end below too, drops it. }
  if not (Job.Ok and (Job.Kind in [rkPush, rkPushBranch])) then
    FPullAfterPush := '';
  { A clone is of no open repository. }
  if Job.Kind = rkClone then
  begin
    UpdateRemoteItems;
    UpdateCommitState;
    CloneDone(Job);
    Exit;
  end;
  RefreshRepository;
  if Job.Ok and (Job.Kind in [rkPush, rkForcePush, rkPull]) then
    FSyncedAt := Now;
  UpdateSyncLabel;
  UpdateRemoteItems;
  UpdateCommitState;
  { git was ended, and gives no reason; one that failed on its own as it
    was stopped does, and is told below. }
  Stopped := Job.Stopped and not Job.Ok and (Job.Error = '');
  if Job.Kind in [rkPush, rkForcePush, rkPushBranch, rkPushTag] then
    ExtEmit('push.after', TJSONObject.Create(['ok', Job.Ok, 'error',
      BoolToStr(Stopped, rsPushStopped, Job.Error), 'kind', ExtRemoteKind(Job.Kind)]))
  else if Job.Kind = rkPull then
    { One left as it was, as it moved since, is not updated either; one
      git is told to leave alone is as it should be. }
    ExtEmit('pull.after', TJSONObject.Create(['ok', Job.Ok, 'error', Job.Error,
      'submodulesOk', (Job.SubmoduleError = '') and (Job.SubmodulesStale = ''),
      'submoduleError', Job.SubmoduleError, 'submodulesStale',
      NulListJson(Job.SubmodulesStale)]));
  if Stopped then
  begin
    FAfterFetchRef := '';
    FStatus.ShowMessage('', stNormal, 0);
    { A hook still at work has let nothing through to the server. }
    if HookFailed then
      StatusNote(rsPushStopped)
    else
      FBanner.AddAction(rsPushStopped, rsPushStoppedDetail, bkInfo, 0, rsFetchItem,
        @MenuFetchClick);
    Exit;
  end;
  if Job.Kind = rkFetchPull then
  begin
    PullFetchDone(Job);
    Exit;
  end;
  if Job.Kind in [rkLfsLock, rkLfsUnlock, rkLfsForceUnlock] then
  begin
    LfsLockJobDone(Job);
    Exit;
  end;
  { The file is shown again, as the version downloaded into the store
    left the work tree as it was when it was of a commit. }
  if Job.Kind in [rkLfsFetch, rkLfsPull, rkLfsInstall] then
  begin
    if not Job.Ok then
      ShowRemoteFailure(Job, False)
    else
    begin
      case Job.Kind of
        rkLfsFetch: StatusNote(Format(rsLfsDownloaded, [ExtractFileName(Job.Arg)]));
        rkLfsPull: BannerSuccess(rsLfsPulled);
        rkLfsInstall: BannerSuccess(rsLfsInstalled);
      end;
      if (FView in [gvImage, gvBinary]) and (FCurrentPath <> '') then
        ShowChanges(FCurrentPath);
    end;
    { The work tree may hold files in place of pointers now. }
    FLfsChecked := '';
    CheckLfs;
    Exit;
  end;
  if Job.Kind in [rkSubmoduleUpdate, rkSubmoduleAdd] then
  begin
    SubmoduleRemoteDone(Job);
    if not Job.Ok then
      ShowRemoteFailure(Job, False);
    Exit;
  end;
  { A rebase or merge waits only for the fetch it started. }
  if not (Job.Ok and (Job.Kind = rkFetch)) then
    FAfterFetchRef := '';
  if Job.Ok then
  begin
    Count := 1;
    if Job.Kind = rkFetch then
      StartLfsLocks;
    case Job.Kind of
      rkFetch:
        if FAfterFetchRef <> '' then
          AfterFetch
        else if FHasUpstream and (FBehind = 1) then
          StatusNote(rsFetchedBehindOne)
        else if FHasUpstream and (FBehind > 1) then
          StatusNote(Format(rsFetchedBehind, [FBehind]))
        else
          StatusNote(rsFetched);
      rkPull:
        begin
          { The upstream's commits the old HEAD lacked: what came in,
            also when a rebase gave the local commits new ids. }
          Count := FRepo.CountCommits(FRemoteHead, '@{upstream}');
          if Count = 0 then
            Msg := Format(rsPulledNothing, [FBranch])
          else if Count = 1 then
            Msg := Format(rsPulledOne, [FBranch])
          else if Count > 1 then
            Msg := Format(rsPulledCount, [Count, FBranch])
          else
            Msg := rsPulled;
          { With commits of its own to push and none to pull now, as after
            a commit made behind the upstream, the push is next. }
          { The pull is done; the submodules it moved are not, and a
            commit now would record them as they were. }
          if Job.SubmoduleError <> '' then
            NotePullSubmodules(Job, Msg)
          else if Job.SubmodulesStale <> '' then
          begin
            { Not updated, so not to be pushed as it is either. }
            MarkNews;
            FBanner.Add(Msg, Format(rsSubStale, [SubUpdateNames(Job.SubmodulesStale)]), bkInfo);
          end
          else if FHasUpstream and (FAhead > 0) and (FBehind = 0) then
          begin
            MarkNews;
            FBanner.DetailFont.Assign(Edit.Font);
            if FAhead = 1 then
              OfferRemote(Msg, rsPulledPushOne, rsPushAction, @CommitPushClick)
            else
              OfferRemote(Msg, Format(rsPulledPush, [FAhead]), rsPushAction,
                @CommitPushClick);
          end
          else
            BannerSuccess(Msg);
        end;
      rkDeleteRemote:
        StatusNote(Format(rsDeletedRemote, [Job.Arg]));
      rkDeleteRemoteTag:
        StatusNote(Format(rsDeletedRemoteTag, [Job.Arg, Job.Remote]));
      rkForcePush:
        BannerSuccess(Format(rsForcePushed, [FBranch]));
      rkPushBranch:
        PushedBanner(Format(rsPushedBranchTo, [Job.Arg, Job.Remote + '/' + Job.Arg]),
          Job.Arg);
      rkPushTag:
        if Job.Arg = '' then
          BannerSuccess(Format(rsPushedTags, [Job.Remote]))
        else
          BannerSuccess(Format(rsPushedTag, [Job.Arg, Job.Remote]));
      rkPush:
        if FRemoteAhead = 1 then
          PushedBanner(Format(rsPushedOne, [FBranch]), FBranch)
        else if FRemoteAhead > 1 then
          PushedBanner(Format(rsPushed, [FRemoteAhead, FBranch]), FBranch)
        else
          PushedBanner(Format(rsPushedBranch, [FBranch]), FBranch);
    end;
    { The user's push or pull brought the two level; a pull that had
      nothing to bring did not. }
    if (Job.Kind in [rkPush, rkForcePush, rkPull]) and (Count <> 0) and FHasUpstream and
      (FAhead = 0) and (FBehind = 0) then
      FStatus.Celebrate;
    Exit;
  end;
  { The pull went through, but what it stashed came back in conflict: the
    submodules wait for that, and no later pull would take them. }
  if (Job.Kind = rkPull) and (Job.SubmodulePending <> '') then
    NotePullSubmodules(Job, rsPulled);
  { A question names no repository: a frame in the background shows its
    tab before it asks. }
  if Job.Diverged or Job.Rejected or Job.Unseen or Job.Stale then
    FWindow.ShowFrame(Self);
  if Job.Diverged then
  begin
    { Always is kept in the repository's config (pull.rebase), which a
      pull reads, so the question does not come again. }
    Always := False;
    Choice := AskDlgCheck(rsPullDivergedTitle, rsPullDiverged, mtConfirmation,
      [mrYes, rsMergeAction, 'IsDefault', mrNo, rsRebaseAction, mrCancel,
      rsCancelButton, 'IsCancel'], rsPullAlways, Always);
    { The answer was to the branch the pull was of: another checked out
      since, outside Gittan while it asked, is merged or rebased only
      when the user says so for it, and Always kept only then, as it is
      written for the branch checked out too. }
    if (Choice in [mrYes, mrNo]) and not AskPullOther(Job.Checkout) then
      Choice := mrCancel;
    if Always and (Choice in [mrYes, mrNo]) and not FRepo.SetPullMode(Choice = mrNo) then
      StatusNote(FRepo.Error, True);
    case Choice of
      mrYes: StartRemote(rkPull, pmMerge);
      mrNo: StartRemote(rkPull, pmRebase);
    end;
  end
  else if Job.Rejected and FHasUpstream and (FBehind > 0) then
  begin
    { The upstream's commits the branch lacks are known here: they are
      to be pulled in, or, after a rewrite, replaced. }
    if FBehind = 1 then
      Msg := Format(rsPushRejectedDivergedOne, [FRepo.Upstream(FBranch)])
    else
      Msg := Format(rsPushRejectedDiverged, [FRepo.Upstream(FBranch), FBehind]);
    { Force Push first for a branch rewritten here, whose upstream holds
      only what it replaced. }
    if FRewritten then
      Choice := AskDlg(rsPushRejectedTitle, Msg + LineEnding + LineEnding +
        rsPushRejectedForce, mtConfirmation, [mrNo, rsForcePushAction, 'IsDefault', mrYes,
        rsPullAction, mrCancel, rsCancelButton, 'IsCancel'], 0)
    else
      Choice := AskDlg(rsPushRejectedTitle, Msg + LineEnding + LineEnding +
        rsPushRejectedForce, mtConfirmation, [mrYes, rsPullAction, 'IsDefault', mrNo,
        rsForcePushAction, mrCancel, rsCancelButton, 'IsCancel'], 0);
    case Choice of
      mrYes: StartRemote(rkPull, pmAuto);
      mrNo: StartRemote(rkForcePush);
    end;
  end
  else if Job.Rejected then
  begin
    if AskDlg(rsPushRejectedTitle, rsPushRejected, mtConfirmation,
      [mrYes, rsPullAction, 'IsDefault', mrCancel, rsCancelButton, 'IsCancel'], 0) = mrYes then
      StartRemote(rkPull, pmAuto);
  end
  else if Job.Unseen then
  begin
    if AskDlg(rsForceUnseenTitle, Format(rsForceUnseen, [FRepo.Upstream(FBranch)]),
      mtWarning, [mrYes, rsPullAction, 'IsDefault', mrCancel, rsCancelButton, 'IsCancel'],
      0) = mrYes then
      StartRemote(rkPull, pmAuto);
  end
  else if Job.Stale then
  begin
    if AskDlg(rsForceStaleTitle, Format(rsForceStale, [FRepo.Upstream(FBranch)]),
      mtWarning, [mrYes, rsFetchItem, 'IsDefault', mrCancel, rsCancelButton, 'IsCancel'],
      0) = mrYes then
      StartRemote(rkFetch);
  end
  else
    ShowRemoteFailure(Job, HookFailed);
end;

{ A failure is told in the notice, which stays: git's reason, a hook's
  output with it, in the editor's font with the end in view and the rest
  a scroll away, under a red title, with the same again and a copy of
  the output as its buttons. The status bar says it too, for a while. }
{ What the notice says of a remote job that failed: AHookFailed when
  the pre-push hook said no before git reported anything. }
function TRepoFrame.RemoteFailedTitle(AJob: TGittanRemoteJob; AHookFailed: boolean): string;
begin
  case AJob.Kind of
    rkFetch: Result := rsFetchFailed;
    rkPull: Result := rsGitPullFailed;
    rkPush, rkForcePush, rkPushBranch, rkPushTag:
      if AHookFailed then
        Result := rsHookFailed
      else
        Result := rsPushFailed;
    rkClone: Result := rsCloneFailed;
    rkSubmoduleUpdate: Result := rsSubUpdateFailed;
    rkSubmoduleAdd: Result := rsSubAddFailed;
    rkFetchPull: Result := Format(rsPullFailed, [StrToIntDef(AJob.Arg, 0)]);
    rkLfsFetch, rkLfsPull: Result := rsLfsDownloadFailed;
    rkLfsInstall: Result := rsLfsInstallFailed;
    rkLfsLock: Result := Format(rsLfsLockFailed, [AJob.Arg]);
    rkLfsUnlock, rkLfsForceUnlock: Result := Format(rsLfsUnlockFailed, [AJob.Arg]);
    else
      if AHookFailed then
        Result := rsHookFailed
      else
        Result := Format(rsDeleteRemoteFailed, [AJob.Arg]);
  end;
end;

procedure TRepoFrame.ShowRemoteFailure(AJob: TGittanRemoteJob; AHookFailed: boolean);
var
  Title, Again: string;
begin
  Title := RemoteFailedTitle(AJob, AHookFailed);
  case AJob.Kind of
    rkFetch: Again := rsFetchAgain;
    rkPull: Again := rsPullAgain;
    rkPush, rkForcePush, rkPushBranch, rkPushTag: Again := rsPushAgain;
    rkClone: Again := rsCloneAgain;
    rkSubmoduleUpdate: Again := rsSubUpdateAgain;
    else
      Again := rsTryAgain;
  end;
  FRetryKind := AJob.Kind;
  FRetryMode := AJob.Mode;
  FRetryArg := AJob.Arg;
  FRetryRemote := AJob.Remote;
  FRetryRoot := AJob.Root;
  { The checkout the job was of, not what is checked out by now. }
  FRetryCheckout := AJob.Checkout;
  FRetrySubmodules := AJob.Submodules;
  FRetryPath := AJob.Path;
  FRetryBranch := AJob.Branch;
  FRetryRefs := AJob.Refs;
  FRetryNoVerify := AJob.NoVerify;
  { A pull's are the banner's to try (NotePullSubmodules). An update the
    user asked for, not one of what was left, is tried again as it was
    asked for: what it left may be less than that. }
  FRetryPending := '';
  if (AJob.Kind = rkSubmoduleUpdate) and (AJob.Pending <> '') then
    FRetryPending := AJob.SubmodulePending;
  FRetryNone := (AJob.Kind = rkSubmoduleUpdate) and (AJob.Pending <> '') and
    (AJob.SubmodulePending = '');
  FNoticeCommit := False;
  FStatus.ShowMessage(Title, stBad, StatusErrorSeconds);
  FNotice.DetailFont.Assign(Edit.Font);
  FNotice.Popup(Title, AJob.Error, False, nkBad);
  MarkNews;
  { The hook said no: the same push again without it. }
  if AHookFailed then
    FNotice.SetButtons([Again, rsCopyOutput, rsPushNoVerifyAction])
  else if FRetryNone then
  begin
    FNotice.SetButtons([rsCopyOutput]);
    StatusNote(rsSubNothingSafe);
  end
  else
    FNotice.SetButtons([Again, rsCopyOutput]);
end;

procedure TRepoFrame.NoticeButton(Sender: TObject; AIndex: integer);
begin
  { The notice of a push under way has Stop alone. }
  if FNotice.Busy then
  begin
    StopPush;
    Exit;
  end;
  { Without Again. }
  if FRetryNone and (AIndex >= 0) then
    Inc(AIndex);
  case AIndex of
    0:
      begin
        FNotice.Close;
        { The message and the files chosen stay after a failed commit;
          a notice of one is closed when another repository opens. }
        if FNoticeCommit then
        begin
          { A commit of Commit All's is made again with the options it
            was made with (StartCommit takes them from FRetrySkipHooks
            and FRetryCoAuthors), not those of the More menu now. }
          FRetryPlanned := FNoticePlanned;
          StartCommit;
          Exit;
        end;
        { The failure was of the repository that was open then; a clone
          is of none. }
        if (FRetryKind <> rkClone) and (FRetryRoot <> FRepo.Root) then
          Exit;
        if FRetryKind = rkClone then
          StartClone(FRetryArg, FRetryRoot, FRetrySubmodules)
        { The dialog again, as the URL or path may be what was wrong. }
        else if FRetryKind = rkSubmoduleAdd then
          AddSubmoduleAsk(FRetryArg, FRetryPath, FRetryBranch)
        else if FRetryKind = rkFetchPull then
          StartPullFetch(FRetryPull, FRetryReviewed, FRetryBaseMoved)
        { An update of them with all in them, which looks first whether it
          would take the user from a commit: one may have been made since
          it failed. The rest of a pull's is looked at as it is done. }
        else if (FRetryKind = rkSubmoduleUpdate) and (FRetryPending = '') then
          UpdateSubmodulesAsk(FRetryArg)
        else if FRetryKind = rkLfsFetch then
          StartLfsDownload(FRetryArg, FRetryRefs)
        { Another branch checked out since: what was left of the pull
          is of the one before, and a pull of this one, with what it
          does to its submodules, is the user's to say. }
        else if (FRetryKind = rkPull) and (FRetryCheckout <> CheckoutName) then
        begin
          if AskPullOther(FRetryCheckout) then
            StartRemote(rkPull, FRetryMode, '', FRetryRemote, FRetryNoVerify, '');
        end
        else
        begin
          { What was done before it failed is not done again. }
          if FRetryPending <> '' then
            FRetryArg := PendingSubmodules(FRetryPending);
          StartRemote(FRetryKind, FRetryMode, FRetryArg, FRetryRemote, FRetryNoVerify,
            FRetryPending);
        end;
      end;
    1:
      begin
        Clipboard.AsText := FNotice.PlainDetail;
        StatusNote(rsOutputCopied);
      end;
    { Shown only after a pre-push hook refused a push of this frame's. }
    2:
      begin
        FNotice.Close;
        if (FRetryRoot = FRepo.Root) and NoVerifyAsk then
          StartRemote(FRetryKind, FRetryMode, FRetryArg, FRetryRemote, True);
      end;
  end;
end;

{ A fetch (the background one, or one the user started) is given up,
  its git ended, as nothing is lost with it; any other job goes on
  without a handler when the repository changes, but for what a pull or
  an update leaves of the submodules (LeftRemoteJobDone), and quitting
  waits for it, as a pull stopped halfway would leave a mess; a push is waited for
  until it has been silent for a minute (TGittanRemoteJob.Leave). }
procedure TRepoFrame.StopRemoteJob(AWait: boolean);
var
  Job: TGittanRemoteJob;
  i: integer;
begin
  { The frame goes: nothing keeps what those left before leave. }
  if AWait then
    for i := FLeftRemoteJobs.Count - 1 downto 0 do
    begin
      Job := TGittanRemoteJob(FLeftRemoteJobs[i]);
      Job.OnDone := nil;
      FBlameZombies.Add(Job);
      FLeftRemoteJobs.Delete(i);
    end;
  FPendingRemote := False;
  FPendingSubQueued := False;
  StopLfsLocks;
  { The Git LFS check reads only, and is dropped rather than waited for. }
  if FLfsCheckJob <> nil then
  begin
    FLfsCheckJob.Stop(False);
    FBlameZombies.Add(FLfsCheckJob);
    FLfsCheckJob := nil;
  end;
  if FAutoFetchJob <> nil then
  begin
    FAutoFetchJob.Abort;
    FBlameZombies.Add(FAutoFetchJob);
    FAutoFetchJob := nil;
  end;
  if FRemoteJob = nil then
    Exit;
  FNoticeTimer.Enabled := False;
  FPushTimer.Enabled := False;
  FPushSilent := False;
  FPushStop := False;
  FNotice.Close;
  EndDockProgress(False);
  FAfterFetchRef := '';
  if FRemoteJob.Abortable then
  begin
    FRemoteJob.Abort;
    FBlameZombies.Add(FRemoteJob);
  end
  else
  begin
    { The job is let go of before the wait below, whose CheckSynchronize
      would otherwise run its RemoteJobDone. }
    Job := FRemoteJob;
    FRemoteJob := nil;
    Job.Leave(AWait, FNoticeHook);
    Job.OnDone := nil;
    Job.OnOutput := nil;
    if not AWait and (Job.Kind in [rkPull, rkSubmoduleUpdate]) then
    begin
      Job.OnDone := @LeftRemoteJobDone;
      FLeftRemoteJobs.Add(Job);
      Exit;
    end;
    { git may wait for a password nobody can give while this waits: the
      questions are given up until it ends. }
    if AWait then
      while not Job.Finished do
      begin
        CancelAskpassQuestions;
        CheckSynchronize(50);
      end;
    Job.Stop(AWait);
    if AWait then
      Job.Free
    else
      FBlameZombies.Add(Job);
  end;
  FRemoteJob := nil;
end;

{ ---------------------------------------------------------------------------
  Git LFS in the banner
  ---------------------------------------------------------------------------
  Once per commit checked out (the root and HEAD, FLfsChecked), after
  every snapshot that changed something, a job reads where the
  repository stands with Git LFS (TGittanRepo.LfsState). A repository
  with files in Git LFS gets a banner while something is wrong, the
  worst first: git-lfs not installed (a link to its site) or not set up
  (Set Up runs git lfs install), both red, as a commit would put the
  files' content in git; else, when files of the work tree are their
  pointers, a note with Download All (git lfs pull). A banner closed
  is not shown again until what it says changes (FLfsShown). }
procedure TRepoFrame.CheckLfs;
var
  Key: string;
begin
  if FRepo.Root = '' then
    Exit;
  Key := FRepo.Root + #0 + FSnapHead;
  { A check under way for another commit: LfsCheckDone sees the key
    changed and reads again. }
  if FLfsCheckJob <> nil then
  begin
    if Key <> FLfsChecked then
      FLfsChecked := '';
    Exit;
  end;
  if Key = FLfsChecked then
    Exit;
  FLfsChecked := Key;
  FLfsCheckJob := TGittanLfsCheckJob.Create(FRepo.Root, Key);
  FLfsCheckJob.OnDone := @LfsCheckDone;
  FLfsCheckJob.Start;
end;

procedure TRepoFrame.LfsCheckDone(Sender: TObject);
var
  Job: TGittanLfsCheckJob;
  State: TGittanLfsState;
  Title, Detail, ActionText, Key: string;
  Kind: TGittanBannerKind;
  Handler: TNotifyEvent;
begin
  Job := TGittanLfsCheckJob(Sender);
  if Job <> FLfsCheckJob then
    Exit;
  FLfsCheckJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  { Another repository, or a commit checked out meanwhile: read again. }
  if Job.Root <> FRepo.Root then
    Exit;
  if Job.Head <> FLfsChecked then
  begin
    CheckLfs;
    Exit;
  end;
  { Read again with the next snapshot. }
  if not Job.Ok then
  begin
    FLfsChecked := '';
    Exit;
  end;
  State := Job.State;
  FLfsLockable.Clear;
  FLfsLockable.AddStrings(State.Lockable);
  FLfsInstalled := State.Installed;
  if FLfsInstalled then
    StartLfsLocks
  else
    FLfsLocks := nil;
  { The note and the pills follow: locks gone with git-lfs, a file that
    may be locked now or no longer. }
  LockNote;
  if FView = gvBlob then
    BlobActions;
  Key := '';
  Kind := bkError;
  Handler := nil;
  if State.Files = 0 then
  else if not State.Installed then
  begin
    Title := rsLfsMissingTitle;
    Detail := Format(rsLfsMissingDetail, [State.Files]);
    ActionText := rsLfsGetAction;
    Handler := @LfsGetClick;
    Key := 'missing';
  end
  else if not State.SetUp then
  begin
    Title := rsLfsNotSetUpTitle;
    Detail := Format(rsLfsNotSetUpDetail, [State.Files]);
    ActionText := rsLfsSetUpAction;
    Handler := @LfsInstallClick;
    Key := 'setup';
  end
  else if State.Pointers > 0 then
  begin
    if State.Pointers = 1 then
      Title := rsLfsPointersOne
    else
      Title := Format(rsLfsPointers, [State.Pointers]);
    Detail := rsLfsPointersDetail;
    ActionText := rsLfsPullAction;
    Handler := @LfsPullClick;
    Kind := bkInfo;
    Key := 'pointers' + IntToStr(State.Pointers);
  end;
  if Key = FLfsShown then
    Exit;
  FLfsShown := Key;
  if Key <> '' then
    FBanner.AddAction(Title, Detail, Kind, 0, ActionText, Handler);
end;

procedure TRepoFrame.LfsGetClick(Sender: TObject);
begin
  OpenURL('https://git-lfs.com');
end;

procedure TRepoFrame.LfsInstallClick(Sender: TObject);
begin
  StartRemote(rkLfsInstall);
end;

procedure TRepoFrame.LfsPullClick(Sender: TObject);
begin
  StartRemote(rkLfsPull);
end;

{ ---------------------------------------------------------------------------
  The background fetch
  ---------------------------------------------------------------------------
  Once AutoFetchMinutes have passed since the repository was last
  fetched (FETCH_HEAD, so a fetch from the menu or a terminal counts
  too), a plain fetch runs in a job of its own, with no notice and no
  message, and only a repository with a remote is fetched. When it is
  done the counts follow; a failure (offline, a key that needs its
  passphrase) is left unsaid, as the next one may well work. A fetch,
  pull or push asked for meanwhile waits for it (see StartRemote).

  A failure leaves FETCH_HEAD as it was, so the try itself is kept
  (FAutoFetchTried): the next waits AutoFetchMinutes, twice that after
  two failures in a row and so on, up to AutoFetchBackoffMax times; a
  repository without a remote waits as after a failure. Nothing runs
  git before the wait is over.

  View > Refresh asks for one at once (AForce): whatever the setting,
  the wait and the time since the last fetch, as the user asked to see
  how things are now. It is as silent as the timer's. }
procedure TRepoFrame.AutoFetchTimerTimer(Sender: TObject);
begin
  UpdateSyncLabel;
  StartAutoFetch(False);
end;

procedure TRepoFrame.StartAutoFetch(AForce: boolean);
const
  AutoFetchBackoffMax = 8;
var
  Last: TDateTime;
  Wait: integer;
begin
  { Not between two commits of Commit All either, as no fetch of the
    user's starts then: the timer tries again after it. Nor before an
    update of submodules that waited for the last one has run: what is
    asked for during this one would take its place. }
  if (FRepo.Root = '') or (FAutoFetchJob <> nil) or (FRemoteJob <> nil) or FComposing or
    FPendingSubQueued then
    Exit;
  if not AForce then
  begin
    if not App.Settings.AutoFetch then
      Exit;
    if FAutoFetchFails > 0 then
    begin
      Wait := App.Settings.AutoFetchMinutes * Min(AutoFetchBackoffMax,
        1 shl Min(FAutoFetchFails - 1, 3));
      if (Now - FAutoFetchTried) * MinsPerDay < Wait then
        Exit;
    end;
    Last := FRepo.LastFetch;
    if (Last > 0) and ((Now - Last) * MinsPerDay < App.Settings.AutoFetchMinutes) then
      Exit;
  end;
  FAutoFetchTried := Now;
  if FRepo.RemoteFor('') = '' then
  begin
    FAutoFetchFails := 1;
    Exit;
  end;
  FAutoFetchJob := TGittanRemoteJob.Create(FRepo.Root, rkFetch);
  { Nobody asked for it, so nothing is asked either. }
  FAutoFetchJob.Ask := False;
  FAutoFetchJob.OnDone := @AutoFetchDone;
  FAutoFetchJob.Start;
end;

procedure TRepoFrame.AutoFetchDone(Sender: TObject);
var
  Job: TGittanRemoteJob;
begin
  Job := TGittanRemoteJob(Sender);
  if Job <> FAutoFetchJob then
    Exit;
  FAutoFetchJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  if Job.Root = FRepo.Root then
    if Job.Ok then
      FAutoFetchFails := 0
    else
      Inc(FAutoFetchFails);
  if Job.Ok and (Job.Root = FRepo.Root) then
  begin
    RefreshRepository;
    UpdateSyncLabel;
    StartLfsLocks;
  end;
  { A commit started while the action waited: it waits for that too,
    and CommitJobDone runs it, where StartRemote refused it unsaid;
    Commit All between two commits runs it from ComposeEnd. }
  if FPendingRemote and (FCommitJob = nil) and not FComposing then
    RunPendingRemote;
end;

{ What is checked out, asked of git now: the repository's root, #0 and
  the branch; for a detached HEAD #1 and its short id in place of the
  branch, so a branch named as that id is another checkout. }
function TRepoFrame.CheckoutId: string;
begin
  Result := FRepo.Root + #0 + CheckoutName;
end;

{ The branch checked out, or #1 and the commit's short id for none, as
  TGittanRemoteJob.Checkout has it. }
function TRepoFrame.CheckoutName: string;
var
  Detached: boolean;
begin
  Result := FRepo.Branch(Detached);
  if Detached then
    Result := #1 + Result;
end;

{ The fetch, pull or push asked for while the background fetch ran. }
procedure TRepoFrame.RunPendingRemote;
begin
  FPendingRemote := False;
  FStatus.ShowMessage('', stNormal, 0);
  { A plain push or pull takes the branch checked out when it runs: one
    asked on another branch, or on no branch (a branch named as the
    detached HEAD's short id is no match for it), is dropped rather than
    publish or move a branch the user did not pick. }
  if (FPendingKind in [rkPush, rkForcePush, rkPull]) and
    (CheckoutId <> FPendingHead) then
  begin
    StatusNote(rsBranchWaitingDropped, True);
    Exit;
  end;
  if FPendingKind = rkFetchPull then
  begin
    { Something else was picked to compare with meanwhile. }
    if FPendingCompare = CompareKey then
      StartPullFetch(FPendingPull, FPendingReviewed, FPendingBaseMoved);
  end
  { Its question may have to be asked again, which cannot be done from
    the end of a job's thread. }
  else if (FPendingKind = rkSubmoduleUpdate) and (FPendingSubmodules = '') then
  begin
    FPendingSubQueued := True;
    Application.QueueAsyncCall(@RunPendingSubmodules, 0);
  end
  else
    StartRemote(FPendingKind, FPendingMode, FPendingArg, FPendingRemoteName,
      FPendingNoVerify, FPendingSubmodules);
end;

{ The update of submodules that waited. The user may have committed in
  one of them since the question, or since there was nothing to ask, so
  what it would leave is looked at again. }
procedure TRepoFrame.RunPendingSubmodules(Data: PtrInt);
begin
  if not FPendingSubQueued then
    Exit;
  FPendingSubQueued := False;
  if FPendingRemote or (FRepo.Root = '') or
    (Copy(FPendingHead, 1, Length(FRepo.Root) + 1) <> FRepo.Root + #0) then
    Exit;
  { A job started before it got here: it waits for that one's end, which
    runs it as the fetch's end would have (RemoteJobDone, CommitJobDone,
    ComposeEnd). }
  if not CanSubmoduleAction then
  begin
    FPendingRemote := True;
    Exit;
  end;
  UpdateSubmodulesAsk(FPendingArg, FSubAsked);
  if not SubmoduleUpdateTaken(FPendingArg) then
    OfferCatchUpAgain;
end;

{ The file's versions ARefs (an empty one for the work tree) from Git
  LFS, for the header's Download. }
procedure TRepoFrame.StartLfsDownload(const APath: string; const ARefs: TStringArray);
begin
  FLfsRefs := ARefs;
  StartRemote(rkLfsFetch, pmAuto, APath);
end;

procedure TRepoFrame.MenuFetchClick(Sender: TObject);
begin
  StartRemote(rkFetch);
end;

{ A branch rewritten here since it was pushed has its old commits in the
  upstream: a pull, merged or rebased, brings them back, so the question
  comes before git runs, with Force Push first. }
procedure TRepoFrame.MenuPullClick(Sender: TObject);
var
  Up, Msg: string;
begin
  if FRewritten and FHasUpstream and (FAhead > 0) and (FBehind > 0) and
    (FRepo.Root <> '') and (FRemoteJob = nil) and (FCommitJob = nil) then
  begin
    Up := FRepo.Upstream(FBranch);
    if FBehind = 1 then
      Msg := Format(rsPullRewrittenOne, [FBranch, Up])
    else
      Msg := Format(rsPullRewritten, [FBranch, FBehind, Up]);
    case AskDlg(rsPullRewrittenTitle, Msg, mtConfirmation, [mrNo, rsForcePushAction,
        'IsDefault', mrYes, rsPullAnywayAction, mrCancel, rsCancelButton, 'IsCancel'], 0) of
      mrNo: StartRemote(rkForcePush);
      mrYes: StartRemote(rkPull);
    end;
    Exit;
  end;
  StartRemote(rkPull);
end;

procedure TRepoFrame.MenuPushClick(Sender: TObject);
begin
  StartRemote(rkPush);
end;

{ Asks first, naming what the upstream loses: its commits the branch
  lacks, as the last fetch saw them. With none a plain push does. }
procedure TRepoFrame.ForcePushAsk;
var
  Up, Msg: string;
begin
  if (FRepo.Root = '') or (FRemoteJob <> nil) or (FCommitJob <> nil) then
    Exit;
  if not FHasUpstream then
  begin
    StatusNote(Format(rsForceNoUpstream, [FBranch]), True);
    Exit;
  end;
  if FBehind = 0 then
  begin
    StartRemote(rkPush);
    Exit;
  end;
  Up := FRepo.Upstream(FBranch);
  if FBehind = 1 then
    Msg := Format(rsForceAskOne, [FBranch, Up, Up])
  else
    Msg := Format(rsForceAsk, [FBranch, Up, FBehind, Up]);
  if AskDlg(rsForcePushTitle, Msg, mtWarning, [mrYes, rsForcePushAction, mrCancel,
    rsCancelButton, 'IsCancel', 'IsDefault'], 0) = mrYes then
    StartRemote(rkForcePush);
end;

procedure TRepoFrame.MenuForcePushClick(Sender: TObject);
begin
  ForcePushAsk;
end;

{ Whether to push without the pre-push hook: asked only when the hook is
  Git LFS's (git lfs install writes "git lfs pre-push" into it, husky's
  or another's may call it too), since skipping it leaves the LFS files
  behind; any other hook is the user's to skip. }
function TRepoFrame.NoVerifyAsk: boolean;
var
  Path, Hook: string;
begin
  Result := True;
  Path := FRepo.HookPath('pre-push');
  if (Path = '') or not FileExists(Path) then
    Exit;
  try
    Hook := ReadFileBytes(Path);
  except
    Exit;
  end;
  if (Pos('git lfs', Hook) = 0) and (Pos('git-lfs', Hook) = 0) then
    Exit;
  Result := AskDlg(rsNoVerifyLfsTitle, rsNoVerifyLfs, mtWarning, [mrYes,
    rsPushNoVerifyAction, mrCancel, rsCancelButton, 'IsCancel', 'IsDefault'], 0) = mrYes;
end;

{ Repository > Push Without Hooks: a plain push with --no-verify. }
procedure TRepoFrame.MenuPushNoVerifyClick(Sender: TObject);
begin
  if (FRepo.Root = '') or (FRemoteJob <> nil) or (FCommitJob <> nil) then
    Exit;
  if NoVerifyAsk then
    StartRemote(rkPush, pmAuto, '', '', True);
end;

{ The status bar's "2 ahead, 5 behind origin/main": pull and push with their counts, fetch,
  and the commit graph, which a click opened before. Fetch says when the
  remote was last asked, and comes first when the branch is level with
  its upstream, as there is nothing known to pull or push then. }
procedure TRepoFrame.SyncClick(const AScreenRect: TRect);

  procedure AddAction(AAction: integer; const ACaption, ADetail: string);
  begin
    FSyncPopup.Add(ACaption, ADetail, False, AAction);
  end;

  procedure AddFetch;
  var
    Age: string;
  begin
    Age := RelativeAge(Max(FRepo.LastFetch, FSyncedAt), Now);
    if Age <> '' then
      Age := Format(rsFetchCheckedDetail, [Age]);
    AddAction(saFetch, rsFetchItem, Age);
  end;

var
  Detail: string;
  Level: boolean;
begin
  if FRepo.Root = '' then
    Exit;
  FSyncPopup.Clear;
  { Only what can start, as UpdateRemoteItems has the menu: not while a
    job or a commit runs, nor between Commit All's commits. }
  if (FRemoteJob = nil) and (FCommitJob = nil) and not FComposing then
  begin
    Level := FHasUpstream and (FAhead = 0) and (FBehind = 0);
    if Level then
      AddFetch;
    Detail := '';
    if FHasUpstream and (FBehind > 0) then
      Detail := '↓' + IntToStr(FBehind);
    AddAction(saPull, rsGitPullItem, Detail);
    Detail := '';
    if not FHasUpstream then
      Detail := rsPushNewBranch
    else if FAhead > 0 then
      Detail := '↑' + IntToStr(FAhead);
    AddAction(saPush, rsPushItem, Detail);
    { Diverged, as after a rebase of pushed commits. }
    if FHasUpstream and (FAhead > 0) and (FBehind > 0) then
      AddAction(saForcePush, rsForcePushItem, Format(rsForcePushDetail, [FBehind]));
    if not Level then
      AddFetch;
  end;
  AddAction(saGraph, rsCommitGraphItem, '');
  FSyncPopup.Popup(AScreenRect);
end;

{ The summary's sync line ("↑ 3 not pushed") drops the same list. }
procedure TRepoFrame.SummarySyncClick(Sender: TObject; const AScreenRect: TRect);
begin
  SyncClick(AScreenRect);
end;

procedure TRepoFrame.SyncPopupPick(Sender: TObject; AIndex: integer);
begin
  case FSyncPopup.TagOf(AIndex) of
    saPull: MenuPullClick(nil);
    saPush: StartRemote(rkPush);
    saForcePush: ForcePushAsk;
    saFetch: StartRemote(rkFetch);
    saGraph: ShowCommitGraph;
  end;
end;
