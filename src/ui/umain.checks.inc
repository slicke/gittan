{%MainUnit umain.pp}

{ ---------------------------------------------------------------------------
  Failing checks
  ---------------------------------------------------------------------------
  The Checks view of the panel under the editor (gittan.checksview): the
  failing checks of a pull request with their logs, read in a thread
  (TGittanChecksJob, from the forge's ChecksJob). Show Failing Checks in
  the status bar's pull request list and in a card's menu picks the pull
  request; View > Failing Checks and the panel's tab show the current
  branch's. The view follows the pull request job: when the head, the
  number of failing checks or the run of one is another (ChecksKey), it is
  read again.
  Re-run Failed has the forge run the failed jobs again
  (TGittanRerunJob). The tab is there only while the forge gives logs
  (HasCheckLogs, UpdateBottomTabs). See spec/github.md. }

resourcestring
  rsChecksTitle = 'PR #%d';
  rsChecksReading = 'Reading the failing checks from %s…';
  rsChecksNoPull = 'The current branch has no pull request.';
  rsChecksNone = 'No checks are failing.';
  rsChecksNonePending = 'No checks are failing; %d still running.';
  rsChecksFailed = 'Could not read the checks from %s:';
  rsChecksRerunning = 'Asking %s to run the failed jobs again…';
  rsChecksRerun = 'The failed jobs of #%d run again';
  rsChecksRerunFailed = 'Could not run the failed jobs of #%d again';
  rsChecksOtherCommit = 'The checks ran on another commit than the one checked out: the line may have moved';

function TRepoFrame.HasChecks: boolean;
begin
  Result := Assigned(FForge) and FForge.HasCheckLogs;
end;

{ The panel's tabs, Checks among them while the forge has logs; the view
  shown gives way to the terminal's when it goes. }
procedure TRepoFrame.UpdateBottomTabs;
begin
  if FChecksItem <> nil then
    FChecksItem.Visible := HasChecks;
  if FBottomTabs = nil then
    Exit;
  if HasChecks then
    FBottomTabs.SetTabs([rsBottomTerminal, rsBottomCmdLog, rsBottomSearch, rsBottomChecks])
  else
  begin
    if FBottomTab = BottomChecks then
    begin
      ShowBottom(False);
      FBottomTab := BottomTerminal;
    end;
    FBottomTabs.SetTabs([rsBottomTerminal, rsBottomCmdLog, rsBottomSearch]);
  end;
end;

procedure TRepoFrame.MenuChecksClick(Sender: TObject);
begin
  if not HasChecks then
    Exit;
  if BottomShown(BottomChecks) and FChecksView.HasFocus then
    ShowBottom(False)
  else
  begin
    OwnChecks;
    ShowBottom(True, BottomChecks);
  end;
end;

{ Back to the current branch's pull request, from the one picked in a
  menu; ReadChecks finds it. }
procedure TRepoFrame.OwnChecks;
begin
  if FChecksOwn or (FChecksPull.Number = 0) then
    Exit;
  AbandonChecksJob;
  FChecksPull := Default(TGittanPullRequest);
end;

procedure TRepoFrame.ShowChecks(const APull: TGittanPullRequest);
begin
  if not HasChecks or (FRepo.Root = '') then
    Exit;
  if (APull.Repo <> FChecksPull.Repo) or (APull.Number <> FChecksPull.Number) then
    AbandonChecksJob;
  FChecksPull := APull;
  FChecksOwn := FHasPull and (APull.Number = FPull.Number) and (APull.Repo = FPull.Repo);
  ShowBottom(True, BottomChecks);
end;

{ What the logs shown are of; another one, and they are read again. }
function TRepoFrame.ChecksKey: string;
begin
  Result := FChecksPull.Repo + '#' + IntToStr(FChecksPull.Number) + #0 + FChecksPull.HeadOid +
    #0 + IntToStr(FChecksPull.ChecksFailed) + #0 + IntToStr(FChecksPull.ChecksPending) +
    #0 + FChecksPull.FailedRuns;
end;

{ Reads the checks of FChecksPull, the branch's own pull request when
  none was picked, unless the view has them already. AAsked is for the
  user's own wish to see them, which also tries the logs again that could
  not be fetched. }
procedure TRepoFrame.ReadChecks(AAsked: boolean);
var
  Title: string;
begin
  if (FChecksView = nil) or (FRepo.Root = '') or not HasChecks or (FChecksJob <> nil) then
    Exit;
  if (FChecksPull.Number = 0) and FHasPull then
  begin
    FChecksPull := FPull;
    FChecksOwn := True;
  end;
  if FChecksPull.Number = 0 then
  begin
    FChecksKey := '';
    FChecksView.SetNote('', rsChecksNoPull);
    Exit;
  end;
  if (ChecksKey = FChecksKey) and not (AAsked and FChecksMissing) then
    Exit;
  FChecksMissing := False;
  Title := Format(rsChecksTitle, [FChecksPull.Number]);
  FChecksKey := ChecksKey;
  if FChecksPull.ChecksFailed = 0 then
  begin
    if FChecksPull.ChecksPending > 0 then
      FChecksView.SetNote(Title, Format(rsChecksNonePending, [FChecksPull.ChecksPending]))
    else
      FChecksView.SetNote(Title, rsChecksNone);
    Exit;
  end;
  { The logs shown stay while those of the same pull request are read
    again. }
  if (Length(FChecksView.Logs) = 0) or (FChecksShown <> FChecksPull.Number) then
    FChecksView.SetNote(Title, Format(rsChecksReading, [ForgeName]));
  FChecksJob := FForge.ChecksJob(FRepo.Root, HostedRepo(FChecksPull.Repo, FChecksPull.Url),
    FChecksPull.Number);
  if FChecksJob = nil then
    Exit;
  FChecksJob.OnDone := @ChecksJobDone;
  FChecksJob.Start;
  UpdateRerun;
end;

{ View > Refresh. }
procedure TRepoFrame.RefreshChecks;
begin
  if BottomShown(BottomChecks) then
    ReadChecks(True);
end;

procedure TRepoFrame.ChecksJobDone(Sender: TObject);
var
  Job: TGittanChecksJob;
  Title: string;
  Newer: boolean;
  i: integer;
begin
  Job := TGittanChecksJob(Sender);
  if Job <> FChecksJob then
    Exit;
  FChecksJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  if FChecksView = nil then
    Exit;
  { The checks may have moved on while the logs were read: with none left
    that fails there is nothing of these to show, else they stand until
    the new ones are here. }
  Newer := (Job.Error = '') and (ChecksKey <> FChecksKey) and BottomShown(BottomChecks);
  if Newer and (FChecksPull.ChecksFailed = 0) then
  begin
    ReadChecks;
    Exit;
  end;
  Title := Format(rsChecksTitle, [Job.Number]);
  FCheckFiles.Clear;
  FCheckPaths.Clear;
  FChecksShown := Job.Number;
  FChecksHead := Job.Head;
  FChecksMissing := False;
  for i := 0 to High(Job.Logs) do
    if (Job.Logs[i].Error <> '') and not Job.Logs[i].LeftOut then
      FChecksMissing := True;
  if Job.Error <> '' then
  begin
    { The tab, or the item, asks again. }
    FChecksKey := '';
    FChecksView.SetNote(Title, Format(rsChecksFailed, [ForgeName]) + #10 + Job.Error);
  end
  else if Length(Job.Logs) = 0 then
    FChecksView.SetNote(Title, rsChecksNone)
  else
    FChecksView.SetLogs(Title, Job.Logs);
  if Newer then
    ReadChecks;
  UpdateRerun;
end;

{ The pull request job has answered: what is shown follows. A gh that
  failed says nothing of them. }
procedure TRepoFrame.FollowChecks;
var
  i: integer;
begin
  if (FChecksPull.Number = 0) and not BottomShown(BottomChecks) or (FPullError <> '') then
    Exit;
  if FChecksOwn then
  begin
    if FHasPull then
    begin
      if (FPull.Number <> FChecksPull.Number) or (FPull.HeadOid <> FChecksPull.HeadOid) then
        AbandonChecksJob;
      FChecksPull := FPull;
    end
    else
    begin
      AbandonChecksJob;
      FChecksPull := Default(TGittanPullRequest);
    end;
  end
  else
    for i := 0 to High(FPulls) do
      if (FPulls[i].Number = FChecksPull.Number) and (FPulls[i].Repo = FChecksPull.Repo) then
        FChecksPull := FPulls[i];
  if BottomShown(BottomChecks) then
    ReadChecks;
  UpdateRerun;
end;

procedure TRepoFrame.AbandonChecksJob;
begin
  if FChecksJob = nil then
    Exit;
  FChecksJob.Stop(False);
  FBlameZombies.Add(FChecksJob);
  FChecksJob := nil;
  FChecksKey := '';
  UpdateRerun;
end;

{ Another repository, or another forge or account: nothing of the one
  before stays. }
procedure TRepoFrame.ForgetChecks;
begin
  AbandonChecksJob;
  if FRerunJob <> nil then
  begin
    FRerunJob.Stop(False);
    FBlameZombies.Add(FRerunJob);
    FRerunJob := nil;
    FStatus.ShowMessage('', stNormal, 0);
  end;
  FChecksPull := Default(TGittanPullRequest);
  FChecksOwn := False;
  FChecksKey := '';
  FChecksShown := 0;
  FChecksHead := '';
  FChecksMissing := False;
  FCheckFiles.Clear;
  FCheckPaths.Clear;
  if FChecksView <> nil then
    FChecksView.SetNote('', '');
  UpdateRerun;
end;

{ Re-run Failed runs the checks whose logs are shown: not while those of
  another head or pull request are on their way. }
procedure TRepoFrame.UpdateRerun;
begin
  { The job asks for the head itself, which may be newer than the one the
    pull requests listed have. }
  if FChecksView <> nil then
    FChecksView.CanRerun := (FRerunJob = nil) and (FChecksJob = nil) and
      (FChecksKey <> '') and (ChecksKey = FChecksKey) and
      ((FChecksPull.HeadOid = '') or (FChecksHead = FChecksPull.HeadOid));
end;

procedure TRepoFrame.ChecksRerun(Sender: TObject);
begin
  UpdateRerun;
  if not FChecksView.CanRerun or not HasChecks or (FRepo.Root = '') then
    Exit;
  FRerunJob := FForge.RerunJob(FRepo.Root, HostedRepo(FChecksPull.Repo, FChecksPull.Url),
    CheckRuns(FChecksView.Logs));
  if FRerunJob = nil then
    Exit;
  UpdateRerun;
  FRerunNumber := FChecksPull.Number;
  FRerunJob.OnDone := @ChecksRerunDone;
  FRerunJob.Start;
  FStatus.ShowBusy(Format(rsChecksRerunning, [ForgeName]));
end;

procedure TRepoFrame.ChecksRerunDone(Sender: TObject);
var
  Job: TGittanRerunJob;
begin
  Job := TGittanRerunJob(Sender);
  if Job <> FRerunJob then
    Exit;
  FRerunJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  FStatus.ShowMessage('', stNormal, 0);
  UpdateRerun;
  if Job.Ok then
    BannerSuccess(Format(rsChecksRerun, [FRerunNumber]))
  else
    BannerError(Format(rsChecksRerunFailed, [FRerunNumber]), Job.Error);
  { The checks are pending now, which the chip and the view follow. }
  if FRepo.Root <> '' then
    StartPullJob(True, True);
end;

procedure TRepoFrame.ChecksOpenUrl(Sender: TObject; const AUrl: string);
begin
  if IsWebUrl(AUrl) then
    OpenURL(AUrl);
end;

{ The tracked file a name in a log stands for, its path from the root,
  '' for none: the path itself, without the runner's folder, else the
  one file whose path ends in it, since a compiler run in a folder names
  its files from there, and FPC the file alone. Kept, as the mouse asks
  at every character. }
function TRepoFrame.CheckLinkFile(const AName: string): string;
var
  Path, Output, Err: string;
  Found: TStringArray;
  i: integer;
begin
  Result := '';
  Path := CheckLogPath(AName, Copy(FChecksPull.Repo, Pos('/', FChecksPull.Repo) + 1, MaxInt));
  if (Path = '') or (FRepo.Root = '') then
    Exit;
  i := FCheckFiles.IndexOf(Path);
  if i >= 0 then
    Exit(FCheckPaths[i]);
  if FileExists(IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(Path)) then
    Result := Path
  else if (LastDelimiter('*?[\', Path) = 0) and RunGitIn(FRepo.Root, ['ls-files', '-z', '--',
    ':(glob)**/' + Path], Output, Err) then
  begin
    Found := Output.Split([#0], TStringSplitOptions.ExcludeEmpty);
    if (Length(Found) = 1) and
      FileExists(IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(Found[0])) then
      Result := Found[0];
  end;
  if FCheckFiles.Count >= 500 then
  begin
    FCheckFiles.Clear;
    FCheckPaths.Clear;
  end;
  FCheckFiles.Add(Path);
  FCheckPaths.Add(Result);
end;

function TRepoFrame.CheckLinkCheck(Sender: TObject; const ALink: TGittanTermLink): boolean;
begin
  case ALink.Kind of
    tlFile: Result := CheckLinkFile(ALink.Target) <> '';
    tlCommit: Result := TermLinkCommit(ALink.Target) <> '';
    else
      Result := IsWebUrl(ALink.Target);
  end;
end;

{ As a link in the terminal opens, the work tree's file at its line; a
  log of another commit may name a line that has moved, which is said. }
procedure TRepoFrame.CheckLinkClick(Sender: TObject; const ALink: TGittanTermLink);
var
  Path: string;
begin
  case ALink.Kind of
    tlFile:
      begin
        Path := CheckLinkFile(ALink.Target);
        if (Path = '') or not ShowWorkFile(Path) then
          Exit;
        ShowFileLine(Path, ALink.Line);
        if (ALink.Line > 0) and (FChecksHead <> FSnapHead) then
          StatusNote(rsChecksOtherCommit);
      end;
    tlCommit:
      begin
        Path := TermLinkCommit(ALink.Target);
        if Path <> '' then
          ShowBlameCommit(Path);
      end;
    tlUrl: OpenCommentLink(ALink.Target);
  end;
end;
