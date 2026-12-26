{ ---------------------------------------------------------------------------
  The Pull Requests page
  ---------------------------------------------------------------------------
  The open pull requests of the repository as the forge lists them
  (gittan.pullpage), in the box, from the sidebar's Pull Requests row,
  View > Pull Requests (Cmd+6) and All Pull Requests in the list the
  status bar's pull request chip drops; the row and the item show only
  while there is a forge (UpdateForgeItems). The page shows what the pull request job
  (umain.actions.inc) last read, the branch's own pull request first,
  and is asked for again each time it is shown; a card compares with
  its pull request as Compare With > Pull Requests does, the one
  compared against leads back to the working tree, and Refresh asks the
  forge again. The summary's row counting the open pull requests the job
  found waiting for the user's review drops a list of them
  (SummaryReviewClick): a pick compares the same way, and All Pull
  Requests opens the page. See spec/github.md. }

procedure TRepoFrame.SetupPullPage;
begin
  FPullPage := TGittanPullPage.Create(Self);
  FPullPage.Parent := FSummaryBox;
  FPullPage.Visible := False;
  FPullPage.OnCompare := @PullPageCompare;
  FPullPage.OnContext := @PullPageContext;
  FPullPage.OnWorkingTree := @PullPageWorkingTree;
  FPullPage.OnRefresh := @PullPageRefresh;
  FPullPage.OnOpenUrl := @SummaryOpenUrl;
  FPullPage.SetForge(ForgeName);
end;

procedure TRepoFrame.MenuPullsClick(Sender: TObject);
begin
  if (FRepo.Root <> '') and Assigned(FForge) then
    ShowPulls;
end;

{ The page takes the summary's place in the box, as the Repository page
  does, and gh is asked again, keeping what it had meanwhile. }
procedure TRepoFrame.ShowPulls;
begin
  if (FRepo.Root = '') or not Assigned(FForge) then
    Exit;
  if FGraph.Visible then
    FGraph.Close;
  LeaveEditorViews;
  FView := gvPulls;
  HideBoxPages;
  UpdatePullPage;
  FPullPage.Visible := True;
  FPullPage.FitHeight(FSummaryBox.ClientHeight);
  FSummaryBox.Visible := True;
  FSummaryBox.VertScrollBar.Position := 0;
  FStatus.SetPosition('');
  { A file picked again after the page must fire the selection event. }
  FileTree.Selected := nil;
  FRepoTree.Selected := nil;
  FSubTree.Selected := nil;
  SetNavRow(navPulls);
  StartPullJob(True, True);
  UpdateStatus;
end;

{ The open pull requests the job last read, counted on the sidebar's row;
  no count while there are none or they are not known. }
procedure TRepoFrame.UpdatePullCount;
begin
  if FSideNav <> nil then
    FSideNav.SetRowCount(navPulls, Length(FPulls));
end;

{ What the job knows, to the page: the open pull requests, gh's message
  when it failed, whether it is being asked, the branch's own pull
  request and the one compared against. }
procedure TRepoFrame.UpdatePullPage;
begin
  UpdatePullCount;
  if FPullPage = nil then
    Exit;
  FPullPage.SetRepository(ExtractFileName(FRepo.Root), FRepo.Root);
  FPullPage.SetPulls(FPulls, FPullError, FPullJob <> nil);
  FPullPage.SetBranchPull(FPull, FHasPull);
  FPullPage.SetReviewPulls(FReviewPulls);
  if (FPullRange <> '') and (FRepo.Base = FPullRange) and FRepo.IsRange then
    FPullPage.SetComparing(FPullNumber)
  else
    FPullPage.SetComparing(0);
  if FPullPage.Visible then
    FPullPage.FitHeight(FSummaryBox.ClientHeight);
end;

procedure TRepoFrame.PullPageCompare(Sender: TObject; const APull: TGittanPullRequest);
begin
  ComparePull(APull);
end;

{ The list the summary's "N pull requests need your review" drops: a
  row per pull request, its number and title with who opened it and
  when dimmed, the one compared against checked, then All Pull
  Requests. }
procedure TRepoFrame.SummaryReviewClick(Sender: TObject; const AScreenRect: TRect);
var
  i: integer;
begin
  if (FRepo.Root = '') or (Length(FReviewPulls) = 0) then
    Exit;
  FReviewPopup.Clear;
  FReviewPopup.AddHeader(rsNeedsReviewHeader);
  for i := 0 to High(FReviewPulls) do
    FReviewPopup.Add(Format(rsPullHintTitle, [FReviewPulls[i].Number, FReviewPulls[i].Title]),
      ReviewPullLine(FReviewPulls[i]), (FPullRange <> '') and (FRepo.Base = FPullRange) and
      FRepo.IsRange and (FPullNumber = FReviewPulls[i].Number), i + 1);
  FReviewPopup.Add(rsAllPulls, '', False, 0);
  FReviewPopup.Popup(AScreenRect);
end;

procedure TRepoFrame.ReviewPopupPick(Sender: TObject; AIndex: integer);
var
  Pick: PtrInt;
begin
  Pick := FReviewPopup.TagOf(AIndex);
  if Pick = 0 then
    ShowPulls
  else if (Pick > 0) and (Pick <= Length(FReviewPulls)) then
    ComparePull(FReviewPulls[Pick - 1]);
end;

{ ---------------------------------------------------------------------------
  Acting on a pull request
  ---------------------------------------------------------------------------
  A right click on a card (or the Menu key) shows what can be done
  with the pull request: compare with it, open it on the forge, copy
  its link, and on the forge itself, while it is open: approve it,
  request changes or comment (a review, with words asked for first),
  merge it (with a merge commit, squashed or rebased, asked first) or,
  for a draft, mark it ready for review. The status bar's pull request
  list offers the same for the branch's own (PullChipClick). The forge
  does it in a thread (TGittanPullActionJob, from the forge's
  ActionJob); when it is done a banner says so, or shows the tool's
  words, and the forge is asked for the pull requests again, so the
  page and the chip follow. One action runs at a time. The forge view's
  cards have the same menu (FillPullCardMenu, PullCardAction). }
procedure FillPullCardMenu(AMenu: TPopupMenu; const APull: TGittanPullRequest;
  const AForgeName, AViewer: string; AActs: boolean; AOnClick: TNotifyEvent;
  AOffers: TPullOffers);

  procedure Add(const ACaption: string; ATag: integer);
  begin
    AddMenuItem(AMenu.Items, ACaption, ATag, True, AOnClick);
  end;

  function Fits(AAction: TGittanPullAction): boolean;
  begin
    Result := AActs and PullActionFits(APull, AAction, AViewer);
  end;

begin
  AMenu.Items.Clear;
  Add(rsComparePull, pcCompare);
  if pfSince in AOffers then
    Add(rsComparePullSince, pcSince);
  if pfChecks in AOffers then
    Add(rsShowChecks, pcChecks);
  if APull.Url <> '' then
  begin
    Add(Format(rsOpenPullOnForge, [AForgeName]), pcOpen);
    Add(rsCopyPullLink, pcCopy);
  end;
  { One's own has Comment alone. }
  if Fits(plComment) then
  begin
    AMenu.Items.Add(NewLine);
    if Fits(plApprove) then
      Add(rsPullApprove, pcAct + Ord(plApprove));
    if Fits(plRequestChanges) then
      Add(rsPullRequestChanges, pcAct + Ord(plRequestChanges));
    Add(rsPullComment, pcAct + Ord(plComment));
  end;
  if Fits(plMerge) then
  begin
    AMenu.Items.Add(NewLine);
    Add(rsPullMerge, pcAct + Ord(plMerge));
    Add(rsPullSquash, pcAct + Ord(plSquash));
    Add(rsPullRebaseMerge, pcAct + Ord(plRebaseMerge));
  end
  else if Fits(plReady) then
  begin
    AMenu.Items.Add(NewLine);
    Add(rsPullReady, pcAct + Ord(plReady));
  end;
end;

procedure FillPullMergeMenu(AMenu: TPopupMenu; const APull: TGittanPullRequest;
  AActs: boolean; AOnClick: TNotifyEvent);
begin
  AMenu.Items.Clear;
  if not (AActs and PullActionFits(APull, plMerge)) then
    Exit;
  AddMenuItem(AMenu.Items, rsPullMerge, pcAct + Ord(plMerge), True, AOnClick);
  AddMenuItem(AMenu.Items, rsPullSquash, pcAct + Ord(plSquash), True, AOnClick);
  AddMenuItem(AMenu.Items, rsPullRebaseMerge, pcAct + Ord(plRebaseMerge), True, AOnClick);
end;

function PullCardAction(ATag: integer; out AAction: TGittanPullAction): boolean;
begin
  Result := (ATag >= pcAct) and (ATag <= pcAct + Ord(High(TGittanPullAction)));
  if Result then
    AAction := TGittanPullAction(ATag - pcAct)
  else
    AAction := Low(TGittanPullAction);
end;

procedure TRepoFrame.PullPageContext(Sender: TObject; const APull: TGittanPullRequest;
  const AScreenPos: TPoint);
begin
  if FRepo.Root = '' then
    Exit;
  FActionPull := APull;
  FillPullCardMenu(FPullCardPopup, APull, ForgeName, FPullLogin, PullActsNow,
    @PullCardMenuClick, PullOffers(APull));
  FPullCardPopup.PopUp(AScreenPos.X, AScreenPos.Y);
end;

procedure TRepoFrame.PullCardMenuClick(Sender: TObject);
var
  Picked: TGittanPullAction;
begin
  case (Sender as TMenuItem).Tag of
    pcCompare: ComparePull(FActionPull);
    pcSince: ComparePullSince(FActionPull);
    pcChecks: ShowChecks(FActionPull);
    pcOpen: if FActionPull.Url <> '' then
        OpenURL(FActionPull.Url);
    pcCopy: Clipboard.AsText := FActionPull.Url;
    else
      if PullCardAction((Sender as TMenuItem).Tag, Picked) then
        StartPullAction(FActionPull, Picked);
  end;
end;

function TRepoFrame.PullOffers(const APull: TGittanPullRequest): TPullOffers;
begin
  Result := [];
  if not Assigned(FForge) then
    Exit;
  if FForge.KnowsReviewed and ReviewedBy(APull, FPullLogin) then
    Include(Result, pfSince);
  if HasChecks and (APull.ChecksFailed > 0) then
    Include(Result, pfChecks);
end;

{ ---------------------------------------------------------------------------
  What changed since my review
  ---------------------------------------------------------------------------
  Show Changes Since My Review compares a pull request with what it was
  when the user last reviewed it. The forge says which commit that was
  (TGittanReviewedJob, from its ReviewedJob); the fetch of the pull
  request then fetches it too (the remote job's Reviewed) and
  finds what is new since, without what a rebase or a merge brought from
  the base branch (TGittanRepo.PullSince), and PullFetchDone compares
  with that: FPullRange, with FPullSince set. A pull request compared as
  a whole that the user has reviewed asks the forge too, quietly, and a
  banner offers the comparison when the head is another (OfferSince). }
procedure TRepoFrame.ComparePullSince(const APull: TGittanPullRequest);
begin
  if (FRepo.Root = '') or not Assigned(FForge) then
    Exit;
  AskReviewed(APull, False);
  if FReviewedJob <> nil then
    FStatus.ShowBusy(Format(rsSinceAsking, [ForgeName]));
end;

procedure TRepoFrame.AskReviewed(const APull: TGittanPullRequest; AQuiet: boolean);
begin
  AbandonReviewedJob;
  FReviewedPull := APull;
  FReviewedQuiet := AQuiet;
  FReviewedBase := CompareKey;
  FReviewedJob := FForge.ReviewedJob(FRepo.Root, HostedRepo(APull.Repo, APull.Url),
    APull.Number);
  if FReviewedJob = nil then
    Exit;
  FReviewedJob.OnDone := @ReviewedJobDone;
  FReviewedJob.Start;
end;

{ What is compared with now. }
function TRepoFrame.CompareKey: string;
begin
  Result := FRepo.Base + #0 + BoolToStr(FRepo.WholeTree, '1', '0');
end;

procedure TRepoFrame.OfferSince;
begin
  if Assigned(FForge) and FForge.KnowsReviewed and (FComparedPull.Number = FPullNumber) and
    ReviewedBy(FComparedPull, FPullLogin) then
    AskReviewed(FComparedPull, True);
end;

procedure TRepoFrame.ReviewedJobDone(Sender: TObject);
var
  Job: TGittanReviewedJob;
begin
  Job := TGittanReviewedJob(Sender);
  if Job <> FReviewedJob then
    Exit;
  FReviewedJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  if FReviewedQuiet then
  begin
    if (Job.Error <> '') or (Job.Reviewed = '') or (Job.Reviewed = Job.Head) or
      (FRepo.Base <> FPullRange) or FPullSince or (FPullNumber <> Job.Number) then
      Exit;
    FSinceOffer := Job.Reviewed;
    FSinceBaseMoved := Job.BaseMoved;
    MarkNews;
    FBanner.AddAction(Format(rsSinceOffer, [Job.Number]), '', bkInfo, BannerActionSeconds,
      rsSinceShow, @SinceOfferClick);
    Exit;
  end;
  FStatus.ShowMessage('', stNormal, 0);
  { Something else was picked to compare with meanwhile. }
  if FReviewedBase <> CompareKey then
    Exit;
  if Job.Error <> '' then
    BannerError(Format(rsPullActionFailed, [ForgeName]), Job.Error)
  else if Job.Reviewed = '' then
    BannerInfo(Format(rsSinceNotReviewed, [Job.Number]))
  else if Job.Reviewed = Job.Head then
    BannerInfo(Format(rsSinceNothing, [Job.Number]))
  else
  begin
    FSinceReviewed := Job.Reviewed;
    FSinceBaseMoved := Job.BaseMoved;
    { Another fetch or push is under way: after it (RemoteJobDone). }
    if FRemoteJob <> nil then
      FStatus.ShowBusy(Format(rsSinceAsking, [ForgeName]))
    else
      StartSinceAsync(0);
  end;
end;

{ The comparison ReviewedJobDone found the commit for. }
procedure TRepoFrame.StartSinceAsync(Data: PtrInt);
var
  Reviewed: string;
begin
  Reviewed := FSinceReviewed;
  FSinceReviewed := '';
  if (Reviewed = '') or (FReviewedBase <> CompareKey) then
    Exit;
  if (FRemoteJob <> nil) or (FCommitJob <> nil) or FComposing then
    StatusNote(rsSinceBusy, True)
  else
    StartPullFetch(FReviewedPull, Reviewed, FSinceBaseMoved);
end;

{ The banner may still stand when another pull request is compared. }
procedure TRepoFrame.SinceOfferClick(Sender: TObject);
begin
  if (FSinceOffer <> '') and (FRepo.Base = FPullRange) and FRepo.IsRange and
    (FComparedPull.Number = FPullNumber) then
    StartPullFetch(FComparedPull, FSinceOffer, FSinceBaseMoved);
end;

procedure TRepoFrame.AbandonReviewedJob;
begin
  FSinceOffer := '';
  FSinceReviewed := '';
  { An older offer would show the pull request compared now. }
  FBanner.CloseAction(@SinceOfferClick);
  if FReviewedJob = nil then
    Exit;
  FReviewedJob.Stop(False);
  FBlameZombies.Add(FReviewedJob);
  FReviewedJob := nil;
end;

function TRepoFrame.PullActsNow: boolean;
begin
  Result := Assigned(FForge) and FForge.HasPullActions and (FRepo.Root <> '') and
    (FPullActionJob = nil);
end;

function TRepoFrame.CanPullAction(const APull: TGittanPullRequest;
  AAction: TGittanPullAction): boolean;
begin
  Result := PullActsNow and PullActionFits(APull, AAction, FPullLogin);
end;

procedure TRepoFrame.StartPullAction(const APull: TGittanPullRequest;
  AAction: TGittanPullAction);
var
  Words: string;
begin
  if not CanPullAction(APull, AAction) or not AskPullAction(APull, AAction, FRepo.Root, Words) then
    Exit;
  { The watcher runs in the dialog's loop, and a remote changed meanwhile
    takes the forge away (ReFindForge). }
  if not PullActsNow then
    Exit;
  FPullActionJob := FForge.ActionJob(FRepo.Root, HostedRepo(APull.Repo, APull.Url),
    APull.Number, AAction, Words);
  if FPullActionJob = nil then
    Exit;
  FPullActionJob.OnDone := @PullActionDone;
  FPullActionJob.Start;
  FStatus.ShowBusy(Format(rsPullActing, [gittan.forge.PullActionDoing(AAction), APull.Number, ForgeName]));
end;

procedure TRepoFrame.PullActionDone(Sender: TObject);
var
  Job: TGittanPullActionJob;
begin
  Job := TGittanPullActionJob(Sender);
  if Job <> FPullActionJob then
    Exit;
  FPullActionJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  FStatus.ShowMessage('', stNormal, 0);
  MarkNews;
  if Job.Ok then
  begin
    PullActionSent(Job.Repo, Job.Number, Job.Action, Job.Text);
    BannerSuccess(Format(rsPullActionDone, [gittan.forge.PullActionDone(Job.Action), Job.Number]));
  end
  else
    BannerError(Format(rsPullActionFailed, [ForgeName]), Job.Error);
  { The pull request as it is now: the page, the chip and the summary
    follow the job; a merge may have deleted the branch on the remote,
    which the job sees after the next fetch. A poll running may have
    read it from before the action, so it gives way. }
  if FRepo.Root <> '' then
    StartPullJob(True, True);
end;

{ As the frame goes; another forge or account leaves it to end. }
procedure TRepoFrame.AbandonNewPull;
begin
  if FNewPullJob = nil then
    Exit;
  FNewPullJob.Stop(False);
  FBlameZombies.Add(FNewPullJob);
  FNewPullJob := nil;
end;

procedure TRepoFrame.AbandonPullAction;
begin
  if FPullActionJob = nil then
    Exit;
  FPullActionJob.Stop(False);
  FBlameZombies.Add(FPullActionJob);
  FPullActionJob := nil;
end;

procedure TRepoFrame.PullPageWorkingTree(Sender: TObject);
begin
  SetBase('');
end;

procedure TRepoFrame.PullPageRefresh(Sender: TObject);
begin
  if (FRepo.Root = '') or (FPullJob <> nil) then
    Exit;
  StartPullJob(True, True);
end;

{ ---------------------------------------------------------------------------
  A new pull request
  ---------------------------------------------------------------------------
  Branch > Create Pull Request... and the status bar's item ask for the
  title, the description and the branch to go into (gittan.newpulldlg)
  and have the forge open the pull request in a thread
  (TGittanNewPullJob, from its NewPullJob). The dialog's Continue on
  GitHub, and a forge that cannot open one (CanOpenPulls), open the
  forge's page for it instead (a wtNewPull target): GitHub's compare
  page, the form unfolded. A branch not on a remote yet is offered the push first (push -u to the remote
  RemoteFor gives), and a branch with commits not pushed the same (Push
  and Open, Open Anyway); the dialog opens when the push worked. A push
  that worked otherwise offers it in its banner, for a branch
  other than the default one that has no pull request. }

{ Not for the default branch, a branch with an open pull request (one
  merged or closed may be followed by another; another branch's among
  the open ones the forge listed, FPulls, by its name on its remote),
  the current branch before its first commit, during a merge or rebase,
  or while a push, a commit or another new pull request runs. }
function TRepoFrame.CanCreatePull(const ABranch: string): boolean;
var
  Remote, Default, RemoteBranch: string;
  i: integer;
begin
  Result := Assigned(FForge) and (FRepo.Root <> '') and (ABranch <> '') and
    (FOperation = '') and (FRemoteJob = nil) and (FCommitJob = nil) and
    (FNewPullJob = nil) and
    not ((ABranch = FBranch) and FHasPull and (FPull.State = prOpen)) and
    not ((ABranch = FBranch) and (FSnapHead = ''));
  if Result and (FDefaultBranch <> '') and
    FRepo.SplitRemoteRef(FDefaultBranch, Remote, Default) then
    Result := ABranch <> Default;
  if Result and (ABranch <> FBranch) then
  begin
    FRepo.PublishedAs(ABranch, Remote, RemoteBranch);
    for i := 0 to High(FPulls) do
      if (FPulls[i].State = prOpen) and (FPulls[i].HeadRef = RemoteBranch) then
        Exit(False);
  end;
end;

{ The commits of the current branch that its merged or closed pull
  request did not have and the default branch lacks, for the status bar;
  0 also when that cannot be told (the pull request's head is not here)
  or the branch is the default one. git is asked once for each HEAD and
  each fetch, as UpdateStatus runs often: a fetch may bring the pull
  request's head, or move the default branch over the commits. }
function TRepoFrame.CommitsSincePull: integer;
var
  Key, Remote, Default: string;
begin
  Result := 0;
  if not FHasPull or (FPull.State = prOpen) or (FPull.HeadOid = '') or (FSnapHead = '') or
    (FOperation <> '') then
    Exit;
  if (FDefaultBranch <> '') and FRepo.SplitRemoteRef(FDefaultBranch, Remote, Default) and
    (FBranch = Default) then
    Exit;
  Key := FRepo.Root + #0 + FSnapHead + #0 + FPull.HeadOid + #0 + FDefaultBranch + #0 +
    FloatToStr(FRepo.LastFetch);
  if Key <> FSincePullKey then
  begin
    FSincePullKey := Key;
    FSincePull := FRepo.CountCommitsBesides(FPull.HeadOid, FSnapHead, FDefaultBranch);
  end;
  Result := Max(0, FSincePull);
end;

{ Whether ARemote is pushed to in another repository than it is fetched
  from (its pushurl, a fork's say): the branches fetched from it then say
  nothing of what is there. }
function TRepoFrame.PushesElsewhere(const ARemote: string): boolean;
var
  Fetch, Push, Err: string;
begin
  Result := RunGitIn(FRepo.Root, ['remote', 'get-url', ARemote], Fetch, Err) and
    RunGitIn(FRepo.Root, ['remote', 'get-url', '--push', ARemote], Push, Err) and
    not SameText(RemoteRepoPath(Trim(Fetch)), RemoteRepoPath(Trim(Push)));
end;

{ ABranch is no const here and below: that would be FBranch itself, which
  a refresh behind a dialog may replace. }
procedure TRepoFrame.CreatePull(ABranch: string);
var
  Remote, RemoteBranch: string;
  Ahead: integer;
  Tracks: boolean;
begin
  if not CanCreatePull(ABranch) then
  begin
    if Assigned(FForge) and (ABranch = FBranch) and FHasPull and (FPull.State = prOpen) then
      StatusNote(Format(rsNewPullHasOne, [ABranch, FPull.Number]));
    Exit;
  end;
  if not FRepo.HasCommit('refs/heads/' + ABranch) then
  begin
    StatusNote(rsUpstreamDetached, True);
    Exit;
  end;
  if not FRepo.PublishedAs(ABranch, Remote, RemoteBranch) or PushesElsewhere(Remote) then
  begin
    { A push of the current branch leaves the upstream it has, as
      origin/main. }
    Tracks := (Remote <> '') and (ABranch = FBranch);
    if Remote = '' then
      Remote := FRepo.RemoteFor('');
    if Remote = '' then
    begin
      StatusNote(Format(rsNewPullNoRemote, [ABranch]), True);
      Exit;
    end;
    if AskDlg(rsNewPullTitle, Format(rsNewPullPush, [ABranch, Remote, ForgeName]),
      mtConfirmation, [mrYes, rsPushAndOpen, 'IsDefault', mrCancel, rsCancelButton,
      'IsCancel'], 0) <> mrYes then
      Exit;
    FPullAfterPush := ABranch;
    if Tracks then
      StartRemote(rkPush)
    else
      StartRemote(rkPushBranch, pmAuto, ABranch, Remote);
    Exit;
  end;
  { Counted against the branch it was pushed to; another than the current
    one (the one a push banner offered) only when that has its own name,
    as rkPushBranch pushes. }
  Ahead := 0;
  if (ABranch = FBranch) or (RemoteBranch = ABranch) then
    Ahead := FRepo.CountCommits('refs/remotes/' + Remote + '/' + RemoteBranch,
      'refs/heads/' + ABranch);
  if Ahead > 0 then
    case AskDlg(rsNewPullTitle, Format(rsNewPullAhead, [Ahead, ABranch]),
        mtConfirmation, [mrYes, rsPushAndOpen, 'IsDefault', mrNo, rsOpenAnyway,
        mrCancel, rsCancelButton, 'IsCancel'], 0) of
      mrYes:
      begin
        FPullAfterPush := ABranch;
        if ABranch = FBranch then
          StartRemote(rkPush)
        else
          StartRemote(rkPushBranch, pmAuto, ABranch, Remote);
        Exit;
      end;
      mrNo: ;
      else
        Exit;
    end;
  OpenNewPull(ABranch);
end;

{ The branch as it is named on the remote it is pushed to, in the repository
  the remote's push URL holds, which is a fork when it is not the
  forge's own. A remote pushed to on no host of the forge's (the forge
  found by another remote) gives no dialog, but a note. }
procedure TRepoFrame.OpenNewPull(ABranch: string);
var
  Remote, RemoteBranch, Url, Err: string;
begin
  { The forge may have gone while the push ran (hosting turned off). }
  if not Assigned(FForge) then
    Exit;
  FRepo.PublishedAs(ABranch, Remote, RemoteBranch);
  Url := '';
  if (Remote <> '') and RunGitIn(FRepo.Root, ['remote', 'get-url', '--push', Remote],
    Url, Err) then
  begin
    Url := Trim(Url);
    if ForgeClassFor('remote.' + Remote + '.pushurl ' + Url) <> FForge.ClassType then
    begin
      StatusNote(Format(rsNewPullOtherHost, [Remote, ForgeName]), True);
      Exit;
    end;
    Url := RemoteRepoPath(Url);
  end
  else
    Url := '';
  if FForge.CanOpenPulls then
    AskNewPull(ABranch, RemoteBranch, Url)
  else
    OpenOnForge(NewPullTarget(RemoteBranch, Url));
end;

{ The dialog a push was asked for, once RemoteJobDone has ended. }
procedure TRepoFrame.OpenPushedPull(Data: PtrInt);
begin
  if CanCreatePull(FPushedBranch) then
    OpenNewPull(FPushedBranch);
end;

{ The text a pull request starts with, from the tree of ACommit, the
  branch it goes into, as the forge reads it. }
function TRepoFrame.PullTemplateAt(const ACommit: string): string;
const
  MaxTemplate = 65536;
var
  Path, Folder, Listed, Output, Err: string;
  Entries: TGittanTreeEntries;
  i: integer;
begin
  Result := '';
  Listed := #0;
  Entries := nil;
  for Path in FForge.PullTemplates do
  begin
    Folder := Copy(Path, 1, Path.LastIndexOf('/'));
    if Folder <> Listed then
    begin
      Listed := Folder;
      FRepo.TreeEntries(ACommit, Folder, Entries);
    end;
    for i := 0 to High(Entries) do
      if (Entries[i].Kind = tkFile) and (Entries[i].Size <= MaxTemplate) and
        SameText(Entries[i].Name, Copy(Path, Path.LastIndexOf('/') + 2, MaxInt)) and
        RunGitIn(FRepo.Root, ['cat-file', 'blob', Entries[i].Id], Output, Err) then
        Exit(AdjustLineBreaks(Output, tlbsLF));
  end;
end;

{ What the dialog starts with: the branches of the remote that holds the
  forge's repository in ABases, its default one to go into, and the
  words of the branch's commit when it adds only one, else its name; the
  template under them. The answer is whether there are words in the text
  the user may not have written: the template's or the commit's. }
function TRepoFrame.FillNewPull(var ANew: TGittanNewPull; const ABranch: string;
  ABases: TStrings): boolean;
var
  Names, Locals, Tracked: TStringList;
  Item, Remote, Branch, Url, Output, Err, BaseRef, Body, Template: string;
  Commit: TGittanCommitLine;
begin
  Remote := '';
  Names := TStringList.Create;
  Locals := TStringList.Create;
  Tracked := TStringList.Create;
  try
    FRepo.Remotes(Names);
    { The same name on the same host; without one the first of the name,
      whose host may be an alias of ssh's. }
    for Item in Names do
      if RunGitIn(FRepo.Root, ['remote', 'get-url', Item], Url, Err) and
        SameText(RemoteRepoPath(Trim(Url)), RemoteRepoPath(ANew.RepoUrl)) then
      begin
        if SameText(RemoteHost(Trim(Url)), RemoteHost(ANew.RepoUrl)) then
        begin
          Remote := Item;
          Break;
        end;
        if Remote = '' then
          Remote := Item;
      end;
    if (Remote <> '') and FRepo.Branches(Locals, Tracked) then
      for Item in Tracked do
        if Item.StartsWith(Remote + '/') then
          ABases.Add(Copy(Item, Length(Remote) + 2, MaxInt));
  finally
    Names.Free;
    Locals.Free;
    Tracked.Free;
  end;
  if SameText(ANew.HeadRepo, RemoteRepoPath(ANew.RepoUrl)) and
    (ABases.IndexOf(ANew.HeadBranch) >= 0) then
    ABases.Delete(ABases.IndexOf(ANew.HeadBranch));
  if (Remote <> '') and RunGitIn(FRepo.Root, ['symbolic-ref', '--quiet',
    'refs/remotes/' + Remote + '/HEAD'], Output, Err) then
    ANew.BaseBranch := Copy(Trim(Output), Length('refs/remotes/' + Remote + '/') + 1, MaxInt)
  else if (FDefaultBranch <> '') and FRepo.SplitRemoteRef(FDefaultBranch, Item, Branch) then
    ANew.BaseBranch := Branch;
  BaseRef := '';
  if (Remote <> '') and (ANew.BaseBranch <> '') then
    BaseRef := 'refs/remotes/' + Remote + '/' + ANew.BaseBranch;
  if (BaseRef = '') or not FRepo.HasCommit(BaseRef) then
    BaseRef := FDefaultBranch;
  Body := '';
  if (BaseRef <> '') and (FRepo.CountCommits(BaseRef, 'refs/heads/' + ABranch) = 1) and
    FRepo.CommitDetails('refs/heads/' + ABranch, Commit, Body) then
    ANew.Title := Commit.Subject
  else
    ANew.Title := PullTitleOfBranch(ABranch);
  Template := PullTemplateAt(BaseRef);
  ANew.Body := PullBodyOf(Body, Template);
  Result := (Trim(Template) <> '') or (Trim(Body) <> '');
end;

{ The place of what was written for AKey, the root, the branch and the
  repository it goes to with #0 between them; -1 for nothing. }
function TRepoFrame.KeptPullOf(const AKey: string): integer;
begin
  Result := High(KeptPulls);
  while (Result >= 0) and (KeptPulls[Result].Key <> AKey) do
    Dec(Result);
end;

procedure TRepoFrame.DropKeptPull(const AKey: string);
var
  i: integer;
begin
  i := KeptPullOf(AKey);
  if i >= 0 then
    Delete(KeptPulls, i, 1);
end;

{ The dialog, and what was picked in it. What was written is kept until
  the pull request is open, unless nothing was changed. }
procedure TRepoFrame.AskNewPull(ABranch, ARemoteBranch, AHeadRepo: string);
var
  New, Start: TGittanNewPull;
  Bases: TStringList;
  Url, Err, Key, Root: string;
  Target: TGittanWebTarget;
  Choice: TGittanNewPullChoice;
  Web: TGittanWebAnswer;
  Kept: integer;
  Foreign: boolean;
begin
  Root := FRepo.Root;
  if not FForge.PullRepoUrl(Root, Url, Err) then
  begin
    Err := Trim(Err);
    if Pos(LineEnding, Err) > 0 then
      Err := Copy(Err, 1, Pos(LineEnding, Err) - 1);
    StatusNote(Format(rsForgeFailed, [FForge.CliName, Err]), True);
    Exit;
  end;
  New := Default(TGittanNewPull);
  New.RepoUrl := Url;
  New.HeadRepo := AHeadRepo;
  New.HeadBranch := ARemoteBranch;
  Key := Root + #0 + ABranch + #0 + Url;
  Bases := TStringList.Create;
  try
    Foreign := FillNewPull(New, ABranch, Bases);
    Kept := KeptPullOf(Key);
    if Kept >= 0 then
    begin
      New.Title := KeptPulls[Kept].Pull.Title;
      New.Body := KeptPulls[Kept].Pull.Body;
      New.BaseBranch := KeptPulls[Kept].Pull.BaseBranch;
      New.IsDraft := KeptPulls[Kept].Pull.IsDraft;
      { The words kept may be those of a template or a commit that is gone. }
      Foreign := Foreign or KeptPulls[Kept].Foreign;
    end;
    Start := New;
    { A template or a commit's message is not the user's own text: its
      images need the yes a page of the repository does. }
    Web := App.Settings.WebContentOf(Root);
    Choice := EditNewPull(New, Bases, ForgeName, Root,
      (Web = waAllowed) or (Web = waNone) and not Foreign);
  finally
    Bases.Free;
  end;
  if (Choice = npCreate) or (New.Title <> Start.Title) or (New.Body <> Start.Body) or
    (New.BaseBranch <> Start.BaseBranch) or (New.IsDraft <> Start.IsDraft) then
  begin
    DropKeptPull(Key);
    SetLength(KeptPulls, Length(KeptPulls) + 1);
    KeptPulls[High(KeptPulls)].Key := Key;
    KeptPulls[High(KeptPulls)].Pull := New;
    KeptPulls[High(KeptPulls)].Foreign := Foreign;
  end;
  { The watcher runs in the dialog's loop: the repository, the forge or
    the branch's state may be another by now. }
  if (Choice = npCancel) or (FRepo.Root <> Root) or not CanCreatePull(ABranch) then
    Exit;
  if Choice = npWeb then
  begin
    Target := NewPullTarget(ARemoteBranch, AHeadRepo);
    Target.Base := New.BaseBranch;
    Target.Title := New.Title;
    Target.Body := New.Body;
    if not ForgeUrl(Target, Url) then
      Exit;
    OpenURL(Url);
    if (New.Body <> '') and (Pos('&body=', Url) = 0) then
      StatusNote(Format(rsNewPullLongBody, [ForgeName]), True);
  end
  else
    StartNewPull(New, ABranch);
end;

procedure TRepoFrame.StartNewPull(const ANew: TGittanNewPull; const ABranch: string);
begin
  FNewPullJob := FForge.NewPullJob(FRepo.Root, ANew);
  if FNewPullJob = nil then
    Exit;
  FNewPullRoot := FRepo.Root;
  FNewPullBranch := ABranch;
  FNewPullJob.OnDone := @NewPullDone;
  FNewPullJob.Start;
  FStatus.ShowBusy(Format(rsNewPullOpening, [ForgeName]));
end;

procedure TRepoFrame.NewPullDone(Sender: TObject);
var
  Job: TGittanNewPullJob;
  Title: string;
  Here: boolean;
begin
  Job := TGittanNewPullJob(Sender);
  if Job <> FNewPullJob then
    Exit;
  FNewPullJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  { Another repository may have been opened in the frame since. }
  Here := FRepo.Root = FNewPullRoot;
  FStatus.ShowMessage('', stNormal, 0);
  MarkNews;
  FBanner.DetailFont.Assign(Edit.Font);
  if Job.Ok then
  begin
    DropKeptPull(FNewPullRoot + #0 + FNewPullBranch + #0 + Job.New.RepoUrl);
    if Job.Number > 0 then
      Title := Format(rsNewPullCreated, [Job.Number])
    else
      Title := rsNewPullCreatedPlain;
    if Job.Url <> '' then
      FBanner.AddAction(Title, Job.New.Title, bkSuccess, BannerActionSeconds,
        Format(rsNewPullView, [ForgeName]), @NewPullOpenClick, Job.Url)
    else
      BannerSuccess(Title, Job.New.Title);
  end
  else if Here then
    FBanner.AddAction(Format(rsNewPullFailed, [ForgeName]), Job.Error, bkError, 0,
      rsNewPullRetry, @NewPullRetryClick, FNewPullRoot + #0 + FNewPullBranch)
  else
    BannerError(Format(rsNewPullFailed, [ForgeName]), RemoteRepoPath(Job.New.RepoUrl) + ', ' +
      FNewPullBranch + LineEnding + Job.Error);
  if Here and (FRepo.Root <> '') then
    StartPullJob(True, True);
end;

procedure TRepoFrame.NewPullRetryClick(Sender: TObject);
var
  Branch: string;
begin
  { The banner's own, not those of the one tried last. }
  if not FBanner.ActionData.StartsWith(FRepo.Root + #0) then
    Exit;
  Branch := Copy(FBanner.ActionData, Length(FRepo.Root) + 2, MaxInt);
  if Branch <> '' then
    CreatePull(Branch);
end;

procedure TRepoFrame.NewPullOpenClick(Sender: TObject);
begin
  if FBanner.ActionData <> '' then
    OpenURL(FBanner.ActionData);
end;

{ A push's success, with Create Pull Request by it when ABranch could
  have one; the dialog itself when the push was asked for to open it,
  unless another tab has come in front of the frame meanwhile. The
  dialog waits for RemoteJobDone to end, which is the caller. }
procedure TRepoFrame.PushedBanner(const ATitle, ABranch: string);
begin
  if (FPullAfterPush <> '') and (FPullAfterPush = ABranch) then
  begin
    FPullAfterPush := '';
    if (FWindow = nil) or FWindow.IsActive(Self) then
    begin
      BannerSuccess(ATitle);
      FPushedBranch := ABranch;
      Application.QueueAsyncCall(@OpenPushedPull, 0);
      Exit;
    end;
  end;
  FPullAfterPush := '';
  if not CanCreatePull(ABranch) then
  begin
    BannerSuccess(ATitle);
    Exit;
  end;
  MarkNews;
  FPushedBranch := ABranch;
  FBanner.AddAction(ATitle, '', bkSuccess, BannerActionSeconds, rsNewPullAction,
    @NewPullBannerClick);
end;

procedure TRepoFrame.MenuNewPullClick(Sender: TObject);
begin
  CreatePull(FBranch);
end;

procedure TRepoFrame.NewPullBannerClick(Sender: TObject);
begin
  if FPushedBranch <> '' then
    CreatePull(FPushedBranch);
end;
