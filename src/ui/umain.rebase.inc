{ ---------------------------------------------------------------------------
  Interactive rebase
  ---------------------------------------------------------------------------
  The commits of the current
  branch since AOnto in a dialog (gittan.rebasedlg), each to be picked,
  reworded, edited, squashed or fixed up into the one below it, or
  dropped, in any order, then replayed onto AOnto by
  TGittanRepo.RebaseInteractive (gittan.rebase builds git's todo list).
  Rebase Interactively from Here... in the commit menu lists the
  commits after that commit (AFromGraph, which opens the graph again
  with the result), and Choose Commits... in the question a rebase of
  the branch onto another asks lists those the rebase would replay. A
  rebase that stops with conflicts, or at a commit to edit, is left to
  the Commit section, whose Continue goes on with it; the stop at an
  edit is said in the status bar and under the Commit button. The
  watcher is stopped meanwhile, as for a switch.

  Reword Message... and Drop Commit... in the commit menu
  (RewriteCommitAsk) are the same rebase onto the commit's parent with
  that one commit changed, asked without the list. }
procedure TRepoFrame.RebaseInteractiveAsk(const AOnto, AName: string; AFromGraph: boolean);
var
  Steps: TGittanRebaseSteps;
  Merges: boolean;
  Pushed, i: integer;
  Title, Note, Head, Branch: string;
begin
  if not RepoReady or (FBranch = '') then
    Exit;
  { The list replaces git's: a commit that comes to the branch while
    the dialog is open would be in neither and lost. }
  Head := FRepo.CommitId('HEAD');
  Branch := FRepo.Branch;
  if not FRepo.RebaseSteps(AOnto, Steps, Merges) then
  begin
    BannerError(rsCaFailed, FRepo.Error);
    Exit;
  end;
  if Length(Steps) = 0 then
  begin
    StatusNote(Format(rsRiNothing, [FBranch, AName]));
    Exit;
  end;
  if Merges then
  begin
    BannerError(rsBmRebaseTitle, Format(rsRiMerges, [FBranch, AName]));
    Exit;
  end;
  { The fixup! and squash! commits after the ones they name, as git's
    --autosquash puts them; the dialog shows the result to change. }
  AutosquashSteps(Steps);
  Pushed := 0;
  for i := 0 to High(Steps) do
    if Steps[i].Pushed then
      Inc(Pushed);
  if Pushed = 1 then
    Note := rsRiPushedOne
  else if Pushed > 1 then
    Note := Format(rsRiPushed, [Pushed])
  else
    Note := '';
  if AFromGraph then
    Title := Format(rsRiTitleFrom, [FBranch, AName])
  else
    Title := Format(rsBmRebase, [FBranch, AName]);
  if not EditRebase(Steps, Title, Note) or MovedWhileAsked(Head, Branch, rsRiMoved) then
    Exit;
  RunRebaseSteps(AOnto, Steps, AFromGraph);
end;

{ The rebase the list or the commit menu asked for, and what came of it. }
procedure TRepoFrame.RunRebaseSteps(const AOnto: string; const ASteps: TGittanRebaseSteps;
  AFromGraph: boolean);
var
  Ok, Conflicts, Stopped: boolean;
  StoppedAt, Err: string;
begin
  StopWatcher;
  try
    Screen.Cursor := crHourGlass;
    try
      Ok := FRepo.RebaseInteractive(AOnto, ASteps, Conflicts, Stopped);
    finally
      Screen.Cursor := crDefault;
    end;
    { The refresh's git commands may leave their own error. }
    Err := FRepo.Error;
    FLoadError := '';
    FSummary.Notice := '';
    RefreshRepository;
  finally
    StartWatcher;
  end;
  if Ok then
  begin
    StatusNote(Format(rsRiDone, [FBranch]));
    BannerSuccess(Format(rsRiDone, [FBranch]));
    if AFromGraph then
      ShowCommitGraph;
  end
  else if Conflicts and (Err = StashClashMessage) then
    BannerError(Format(rsRiDone, [FBranch]), Err)
  else if Conflicts then
    StatusNote(rsCaConflicts, True)
  else if Stopped then
  begin
    StoppedAt := FRepo.RebaseStoppedAt;
    if StoppedAt <> '' then
      StatusNote(Format(rsRebaseStoppedAt, [Copy(StoppedAt, 1, 7)]))
    else
      BannerError(rsRiStopped, Err);
  end
  else
    BannerError(rsCaFailed, Err);
end;

{ The commit is one of the branch's with a parent and not a merge (the
  menu sees to that); the rebase replays the commits after it as they
  are. A merge among those would be flattened, so it is refused as the
  list refuses it. }
procedure TRepoFrame.RewriteCommitAsk(const ACommit: TGittanGraphCommit; AAction: TGittanRebaseAction);
var
  Steps: TGittanRebaseSteps;
  Merges: boolean;
  Onto, Head, Branch, Msg, Ask: string;
  i, Index: integer;
begin
  if not RepoReady or (FBranch = '') or (Length(ACommit.Parents) <> 1) then
    Exit;
  Head := FRepo.CommitId('HEAD');
  Branch := FRepo.Branch;
  Onto := ACommit.Parents[0];
  if not FRepo.RebaseSteps(Onto, Steps, Merges) then
  begin
    BannerError(rsCaFailed, FRepo.Error);
    Exit;
  end;
  if Merges then
  begin
    BannerError(rsBmRebaseTitle, Format(rsRiMerges, [FBranch, ACommit.Short]));
    Exit;
  end;
  Index := -1;
  for i := 0 to High(Steps) do
    if Steps[i].Hash = ACommit.Hash then
      Index := i;
  if Index < 0 then
  begin
    StatusNote(Format(rsRiNothing, [FBranch, ACommit.Short]));
    Exit;
  end;
  if AAction = raReword then
  begin
    Msg := OriginalMessage(Steps[Index]);
    if Steps[Index].Pushed then
      Ask := Format(rsRwHint, [FBranch]) + ' ' + rsRwPushed
    else
      Ask := Format(rsRwHint, [FBranch]);
    if not EditCommitMessage(ACommit.Short, Ask, Msg) or
      (Msg = Trim(AdjustLineBreaks(OriginalMessage(Steps[Index]), tlbsLF))) then
      Exit;
    Steps[Index].Message := Msg;
  end
  else
  begin
    if Index = High(Steps) then
      Ask := Format(rsDcAskLast, [ACommit.Short, ACommit.Subject, FBranch])
    else
      Ask := Format(rsDcAsk, [ACommit.Short, ACommit.Subject, FBranch]);
    if Steps[Index].Pushed then
      Ask := Ask + LineEnding + LineEnding + rsRwPushed;
    if AskDlg(rsDcTitle, Ask, mtWarning, [mrYes, rsDcAction, mrCancel,
      rsCancelButton, 'IsCancel', 'IsDefault']) <> mrYes then
      Exit;
  end;
  Steps[Index].Action := AAction;
  if MovedWhileAsked(Head, Branch, rsRiMoved) then
    Exit;
  RunRebaseSteps(Onto, Steps, True);
end;

