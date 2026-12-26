{ ---------------------------------------------------------------------------
  Review comments
  ---------------------------------------------------------------------------
  Included by umain.pp. View > Review Comments shows the review threads
  of a pull request on GitHub in the change view, each in a card under
  the line it is on, as GitHub shows them. The pull request is the one
  compared against (Compare With > Pull Requests), whose diff is the one
  the comments were made on, else the branch's own, whose head is mapped
  onto the work tree (MapLine over `git diff -U0 <head> -- path`), so a
  comment follows its line through the changes made since. A comment on
  a removed line is placed when the old side is the pull request's base
  (its own diff, or the merge base with the default branch); one that
  cannot be placed (outdated, on the whole file, on a removed line that
  is not shown) goes to the top of the file.

  The cards are gaps of the editor (TATGaps): room under a line that the
  editor leaves to OnDrawGap, outside the text, so the lexer, the line
  numbers and the rows are untouched. A gap's Tag is the index of its
  thread in FShown; in the side-by-side view the other side gets an
  empty gap of the same height (Tag -1), so the rows stay in step. A
  resolved or outdated thread starts folded to one line; a click on a
  card folds or unfolds it, a click on "GitHub ↗" opens it in the
  browser. A comment has its author's tile and name over what it says,
  which is indented to the name; a fence is a box, a suggestion's green.

  The view shows FShown: the pull request's threads while they apply
  (PullThreadsShown) and the findings of an AI review (umain.ai.inc)
  while the comparison is the one they were made for. A finding is on
  the view's own lines, so it is placed as it is, without the mapping;
  its card has the agent's color and no link. }

const
  { The kinds of the lines of a card, in the Objects of its layout. }
  rlNote = 1;
  rlHeader = 2;
  rlBody = 3;
  rlCode = 4;
  rlRule = 5;
  rlFolded = 6;
  { Markdown, as LazInk's inline markup, wrapped as it is drawn. }
  rlMarkup = 7;
  { The summary of a <details> block, as markup, after "▸" or "▾". }
  rlDetails = 8;
  { The room over and under the lines of a fence, which with them is one
    box; the row's block (RowDetail) is 0 for a suggestion's, as its
    rlCode lines' is. }
  rlCodeTop = 9;
  rlCodeEnd = 10;
  { What a fence is, over it: "Suggested change:". }
  rlLabel = 11;
  { The kinds under a comment's header, indented to its name. }
  ReviewBodyKinds = [rlMarkup, rlDetails, rlCode, rlCodeTop, rlCodeEnd, rlLabel];
  { These lengths, ReviewPadX and ReviewRuleHeight are at 96 DPI and go
    through Px, as the text comes in the scaled font. The room a fence's box has over and under
    its lines, of which
    ReviewCodeMargin is outside the box; how far its lines are in it. }
  ReviewCodePad = 9;
  ReviewCodeMargin = 3;
  ReviewCodeInset = 8;
  { Between an author's tile and the name, between the parts of a
    header, and inside a label's ends. }
  ReviewAvatarGap = 8;
  ReviewPartGap = 7;
  ReviewPillPad = 6;
  { Room around a card, inside it, and the most it widens to. }
  ReviewMargin = 6;
  ReviewPadX = 12;
  ReviewPadY = 7;
  ReviewMaxWidth = 860;
  ReviewRuleHeight = 11;
  { How far the text in a <details> block is indented, per level. }
  ReviewIndent = 14;
  { FThreadRows: a thread of another file, one at the top of this one. }
  threadElsewhere = -2;
  threadOnTop = -1;

{ Everything a card shows, so a poll that finds the same changes
  nothing. }
function ThreadsKey(const AThreads: TGittanReviewThreads; const AHead: string): string;
var
  S: string;
  t, c: integer;
begin
  S := AHead;
  for t := 0 to High(AThreads) do
  begin
    S := S + #1 + AThreads[t].Path + #0 + IntToStr(AThreads[t].Line) + #0 +
      IntToStr(AThreads[t].StartLine) + #0 + BoolToStr(AThreads[t].LeftSide, True) +
      BoolToStr(AThreads[t].Resolved, True) + BoolToStr(AThreads[t].Outdated, True);
    for c := 0 to High(AThreads[t].Comments) do
      S := S + #2 + AThreads[t].Comments[c].Url + #0 + AThreads[t].Comments[c].Body;
  end;
  Result := MD5Print(MD5String(S));
end;

{ The link of a note in the summary's conversation. }
procedure TRepoFrame.SummaryOpenUrl(Sender: TObject; const AUrl: string);
begin
  OpenCommentLink(AUrl);
end;

{ Whether APath (with /) is a file of the work tree, for LinkFilePaths
  and the links of a comment, which anyone can write: a path that ..
  takes out of the root is none (an absolute one is read under it). }
function TRepoFrame.RepoFileExists(const APath: string): boolean;
var
  Root, Full: string;
begin
  if (FRepo.Root = '') or (APath = '') then
    Exit(False);
  Root := IncludeTrailingPathDelimiter(ExpandFileName(FRepo.Root));
  Full := ExpandFileName(Root + SetDirSeparators(APath));
  Result := (Copy(Full, 1, Length(Root)) = Root) and FileExists(Full) and
    not DirectoryExists(Full);
end;

{ A link in a comment: a file of the repository (LinkFilePaths, or the
  forge's address of one of a repository a remote holds) is shown at its
  line, anything else goes to the browser. }
procedure TRepoFrame.OpenCommentLink(const AUrl: string);
var
  Repo, Path: string;
  Line: integer;
begin
  { Gittan's own link, which LinkFilePaths gives a file that is there,
    or one a comment wrote in its place: a file of the work tree only,
    and never the browser. }
  if FileOfLink(AUrl, Path, Line) then
  begin
    if RepoFileExists(Path) then
      ShowFileLine(Path, Line);
  end
  else if Assigned(FForge) and FForge.FileOfWebUrl(AUrl, Repo, Path, Line) and
    FRepo.HasRemoteFor(Repo) and RepoFileExists(Path) then
    ShowFileLine(Path, Line)
  else if IsWebUrl(AUrl) then
    OpenURL(AUrl);
end;

{ Shows the file APath of the repository (ShowRepoFile) with the caret
  on line ALine (0 for none) of it, in the middle of the view: in the
  change view the row of the new
  side that holds it, the gap that hides it opened. }
procedure TRepoFrame.ShowFileLine(const APath: string; ALine: integer);

  function RowOf(ALine: integer): integer;
  var
    i: integer;
  begin
    for i := 0 to Edit.Strings.Count - 1 do
      if FileLineOfRow(i) = ALine then
        Exit(i);
    Result := -1;
  end;

var
  Row, i: integer;
begin
  if APath <> ShownRelPath then
    ShowRepoFile(APath);
  { The Merge Editor shows the file's sides, not its lines as they are
    numbered in the work tree: the file itself is shown for one of
    those, as a click on it among the files would (which asks about
    choices not saved). }
  if (ALine > 0) and (FView = gvMerge) and (ShownRelPath = APath) then
  begin
    { Asked before the file is read: a save of the choices writes it,
      and the text shown would be the one from before. }
    if not FlushMerge then
    begin
      { A save that failed keeps the editor open, and the next leave
        asks again (CloseMergeEditor). }
      FMergeAsked := False;
      Exit;
    end;
    { A file picked in the tree later must fire the selection event. }
    FileTree.Selected := nil;
    OpenFile(IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(APath));
  end;
  { The translation view shows a .po file's entries, not its lines, and
    the image comparison a text image's pictures (an XPM, an SVG): the
    file is opened as text for one of those, View > Translations left
    on, as a pick among the files still shows them. }
  if (ALine > 0) and (FView in [gvTranslation, gvImage]) and (ShownRelPath = APath) then
  begin
    { A file picked in the tree later must fire the selection event. }
    FileTree.Selected := nil;
    OpenFile(IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(APath), True);
  end;
  if (ALine <= 0) or not Edit.Visible or (ShownRelPath <> APath) then
    Exit;
  Row := RowOf(ALine);
  if Row < 0 then
    Exit;
  if (FView = gvChanges) and Edit.IsLineFolded(Row) and (Row <= High(FRows)) then
    for i := 0 to High(FRows) do
      if (FRows[i].Line = rowGap) and (FRows[i].GapFrom <= FRows[Row].Line) and
        (FRows[Row].Line <= FRows[i].GapTo) then
      begin
        ExpandGap(FRows[i].GapFrom, FRows[i].GapTo);
        Row := RowOf(ALine);
        if Row < 0 then
          Exit;
        Break;
      end;
  { A text just loaded has no wrap info (the load empties it and the
    next paint builds it), and without it DoGotoPos finds no row to
    scroll to once the editor is not in its virtual mode (folds, or
    wrapping on). The editor centers a row only when it is out of sight
    (an indent of 100 or more, negative to count from the top either
    way), so the view starts at the top: a row in the first screen
    stays where it is. }
  Edit.UpdateWrapInfo(True);
  Edit.LineTop := 0;
  Edit.DoGotoPos(Point(0, Row), Point(-1, -1), 10, -100, True, FoldAction);
  { An editor not painted since it was shown (no bottom line yet) only
    takes the caret from DoGotoPos, neither scrolled nor told of the
    move: the top is set from its height, and the caret's position
    passed on to the header and the status bar. }
  if Edit.LineBottom <= 0 then
  begin
    Edit.LineTop := Max(0, Row - Edit.GetVisibleLines div 2);
    EditChangeCaretPos(Edit);
  end;
  if Edit.CanFocus then
    Edit.SetFocus;
end;

procedure TRepoFrame.MenuReviewCommentsClick(Sender: TObject);
begin
  FShowComments := not FShowComments;
  FReviewItem.Checked := FShowComments;
  if FShowComments then
    StartReviewJob(False)
  else
  begin
    AbandonReviewJob;
    ClearReviews;
    UpdateStatus;
  end;
  RebuildIfChanges;
end;

{ The pull request whose comments the change view shows: the one
  compared against, else the branch's own while it is open and the view's
  new side is the work tree (a merged or closed one's review is over, and
  a long-lived branch such as develop always has one behind it). }
function TRepoFrame.ReviewTarget(out ANumber: integer; out ARepoPath: string): boolean;
var
  i: integer;
begin
  ANumber := 0;
  ARepoPath := '';
  if not FShowComments or not Assigned(FForge) or (FRepo.Root = '') then
    Exit(False);
  if (FPullRange <> '') and (FRepo.Base = FPullRange) and FRepo.IsRange then
  begin
    ANumber := FPullNumber;
    for i := 0 to High(FPulls) do
      if FPulls[i].Number = FPullNumber then
        ARepoPath := FPulls[i].Repo;
    if (ARepoPath = '') and FHasPull and (FPull.Number = FPullNumber) then
      ARepoPath := FPull.Repo;
  end
  else if FHasPull and (FPull.State = prOpen) and not FRepo.IsRange then
  begin
    ANumber := FPull.Number;
    ARepoPath := FPull.Repo;
  end;
  Result := (ANumber > 0) and (ARepoPath <> '');
end;

{ Whether the view is the pull request's own diff, where its lines are
  the view's lines. }
function TRepoFrame.ReviewExact: boolean;
begin
  Result := (FPullRange <> '') and (FRepo.Base = FPullRange) and FRepo.IsRange and
    (FThreadsNumber = FPullNumber);
end;

procedure TRepoFrame.ClearReviews;
begin
  FThreads := nil;
  FThreadRows := nil;
  FThreadsNumber := 0;
  FThreadsRepo := '';
  FThreadsHead := '';
  FThreadsKey := '';
  FThreadsCut := False;
  FReviewError := '';
  FMapDiffKey := '';
  FReviewSegments.Clear;
  FSummary.SetNotes('', nil);
  UpdateHomeReadme;
  CollectShownThreads;
  FileTree.Invalidate;
end;

{ Fetches the threads of the pull request ReviewTarget names when they
  are not the ones held, or again with AForce (a poll). Threads of
  another pull request are dropped at once. }
procedure TRepoFrame.StartReviewJob(AForce: boolean);
var
  Number: integer;
  RepoPath: string;
begin
  if not ReviewTarget(Number, RepoPath) then
  begin
    AbandonReviewJob;
    if FThreadsNumber <> 0 then
    begin
      ClearReviews;
      RebuildIfChanges;
    end;
    Exit;
  end;
  if (Number <> FThreadsNumber) or (RepoPath <> FThreadsRepo) then
  begin
    if FThreadsNumber <> 0 then
    begin
      ClearReviews;
      RebuildIfChanges;
    end;
  end
  else if not AForce then
    Exit;
  if (FReviewJob <> nil) and (FReviewJob.Number = Number) and
    (FReviewJob.RepoPath = RepoPath) then
    Exit;
  AbandonReviewJob;
  FReviewJob := FForge.ReviewJob(FRepo.Root, RepoPath, Number);
  FReviewJob.OnDone := @ReviewJobDone;
  FReviewJob.Start;
end;

procedure TRepoFrame.AbandonReviewJob;
begin
  if FReviewJob = nil then
    Exit;
  FReviewJob.Stop;
  FBlameZombies.Add(FReviewJob);
  FReviewJob := nil;
end;

procedure TRepoFrame.ReviewJobDone(Sender: TObject);
var
  Job: TGittanReviewJob;
  Key: string;
begin
  Job := TGittanReviewJob(Sender);
  if Job <> FReviewJob then
    Exit;
  FReviewJob := nil;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  FReviewError := Job.Error;
  if Job.Error <> '' then
  begin
    UpdateStatus;
    Exit;
  end;
  Key := ThreadsKey(Job.Threads, Job.HeadOid);
  FThreads := Job.Threads;
  FThreadsNumber := Job.Number;
  FThreadsRepo := Job.RepoPath;
  if FThreadsHead <> Job.HeadOid then
    FMapDiffKey := '';
  FThreadsHead := Job.HeadOid;
  FSummary.SetNotes(Format(rsConversation, [Job.Number]), Job.Notes);
  UpdateHomeReadme;
  UpdateStatus;
  { Said once for what was read, not at every poll: when the threads
    change, or when the read is cut short with the ones shown the same,
    as when more come past the limit. }
  if Job.Cut and ((Key <> FThreadsKey) or not FThreadsCut) then
    StatusNote(Format(rsReviewsCut, [Job.Number]));
  FThreadsCut := Job.Cut;
  if Key = FThreadsKey then
    Exit;
  FThreadsKey := Key;
  { The bodies of the threads gone are dropped with the rest. }
  FReviewSegments.Clear;
  CollectShownThreads;
  FileTree.Invalidate;
  RebuildIfChanges;
end;

{ Finds the diff line of every thread of the shown file in FThreadRows
  (threadOnTop for one that cannot be placed, threadElsewhere for one of
  another file). Called by BuildChangeView once the lines are numbered. }
procedure TRepoFrame.PlaceThreads;
var
  ByNew, ByOld: TIntegerDynArray;
  i, t, Line: integer;
  Exact, LeftOk, Any, AnyPull, Moved: boolean;
  Err, Right: string;
  Args: TStringArray;
begin
  CollectShownThreads;
  SetLength(FThreadRows, Length(FShown));
  for t := 0 to High(FThreadRows) do
    FThreadRows[t] := threadElsewhere;
  if (FView <> gvChanges) or (FCurrentPath = '') then
    Exit;
  Exact := ReviewExact;
  { What changed since a review ends at a commit of its own, while the
    threads follow the pull request. }
  Right := '';
  if Exact and FPullSince then
    Right := Copy(FPullRange, Pos('..', FPullRange) + 2, MaxInt);
  Moved := (Right <> '') and (Right <> FThreadsHead);
  if not Moved then
    Right := '';
  Any := False;
  AnyPull := False;
  for t := 0 to High(FShown) do
    if FShown[t].Path = FCurrentPath then
    begin
      FThreadRows[t] := threadOnTop;
      Any := True;
      if FShown[t].Agent = '' then
        AnyPull := True;
    end;
  if not Any then
    Exit;
  if AnyPull and (Moved or not Exact) and
    (FMapDiffKey <> FThreadsHead + #0 + Right + #0 + FCurrentPath) then
  begin
    FMapDiffKey := FThreadsHead + #0 + Right + #0 + FCurrentPath;
    Args := ['--literal-pathspecs', 'diff', '--no-color', '--no-ext-diff', '-U0',
      FThreadsHead];
    if Moved then
      Args := Concat(Args, [Right]);
    { The head may not be here (not fetched): the lines are taken as they
      are then, but in a comparison that ends elsewhere they are unknown,
      as those of a binary file. }
    if (FThreadsHead = '') or not RunGitIn(FRepo.Root, Concat(Args, ['--', FCurrentPath]),
      FMapDiff, Err) then
      if Moved then
        FMapDiff := 'Binary files '
      else
        FMapDiff := '';
  end;
  SetLength(ByNew, Length(FNewNum) + 2);
  SetLength(ByOld, Length(FOldNum) + 2);
  for i := 0 to High(ByNew) do
    ByNew[i] := -1;
  for i := 0 to High(ByOld) do
    ByOld[i] := -1;
  for i := 0 to High(FNewNum) do
    if (FNewNum[i] > 0) and (FNewNum[i] <= High(ByNew)) then
      ByNew[FNewNum[i]] := i;
  for i := 0 to High(FOldNum) do
    if (FOldNum[i] > 0) and (FOldNum[i] <= High(ByOld)) then
      ByOld[FOldNum[i]] := i;
  { The old side of what changed since a review is not the pull
    request's own. }
  LeftOk := (Exact and not FPullSince) or ((FMergeBase <> '') and (FRepo.Base = FMergeBase) and
    not FRepo.WholeTree);
  for t := 0 to High(FShown) do
  begin
    if (FThreadRows[t] <> threadOnTop) or (FShown[t].Line <= 0) then
      Continue;
    Line := FShown[t].Line;
    if FShown[t].LeftSide then
    begin
      { A finding's old side is the view's own. }
      if (LeftOk or (FShown[t].Agent <> '')) and (Line <= High(ByOld)) then
        FThreadRows[t] := ByOld[Line];
    end
    else
    begin
      if (Moved or not Exact) and (FShown[t].Agent = '') then
        Line := MapLine(FMapDiff, Line);
      if (Line > 0) and (Line <= High(ByNew)) then
        FThreadRows[t] := ByNew[Line];
    end;
  end;
end;

{ Whether the pull request's threads apply to what the view shows: the
  comments are on, and the new side is the work tree or the pull
  request's own head. }
function TRepoFrame.PullThreadsShown: boolean;
begin
  Result := FShowComments and (FThreadsNumber <> 0) and (ReviewExact or
    not FRepo.IsRange);
end;

{ FShown: the pull request's threads while they apply, then the AI
  review's findings while the comparison is the one they were made for. }
procedure TRepoFrame.CollectShownThreads;
begin
  FShown := nil;
  if PullThreadsShown then
    FShown := Copy(FThreads);
  if (Length(FAIThreads) > 0) and (FAIThreadsKey = AIReviewKey) then
    FShown := Concat(FShown, FAIThreads);
  { The extensions' cards are on the work tree's lines. }
  if (Length(FExtThreads) > 0) and not FRepo.IsRange then
    FShown := Concat(FShown, FExtThreads);
end;

{ The link at the right end of a card's first row: the thread on the
  forge, or for an AI finding that is open, while the work tree is what
  is compared, Fix (Stop Fixing while the agent fixes it); '' for none. }
function TRepoFrame.CardLink(AThread: integer): string;
begin
  Result := '';
  with FShown[AThread] do
    if Extension <> '' then
      Exit
    else if Comments[0].Url <> '' then
      Result := Format(rsReviewLink, [ForgeName])
    else if (Agent <> '') and (Severity <> WhySeverity) and not Resolved and AIAvailable and
      not FRepo.IsRange then
      if (FFixJob <> nil) and (FFixKey = FindingKey(FShown[AThread])) then
        Result := rsFixStopLink
      else
        Result := rsFixLink;
end;

{ What keeps a thread's fold apart from its default: the address of its
  first comment. }
function TRepoFrame.ThreadId(AThread: integer): string;
begin
  with FShown[AThread] do
    if Comments[0].Url <> '' then
      Result := Comments[0].Url
    else
      Result := Path + #0 + IntToStr(OriginalLine) + #0 + Comments[0].Body;
end;

function TRepoFrame.ThreadOpen(AThread: integer): boolean;
begin
  Result := not FShown[AThread].Resolved and not FShown[AThread].Outdated;
  if FThreadFlips.IndexOf(ThreadId(AThread)) >= 0 then
    Result := not Result;
end;

{ How much a finding weighs, as its card says it; empty for a thread of
  GitHub's, which has none, and a word the agent made up is shown as it
  came. }
function SeverityLabel(const ASeverity: string): string;
begin
  if ASeverity = 'bug' then
    Result := rsSeverityBug
  else if ASeverity = 'risk' then
    Result := rsSeverityRisk
  else if ASeverity = 'question' then
    Result := rsSeverityQuestion
  else if ASeverity = WhySeverity then
    Result := rsSeverityHistory
  else
    Result := ASeverity;
end;

{ Who wrote comment AComment of AThread as its folded card names them:
  an AI agent with a sparkle before its name, an app without its
  "[bot]". }
function TRepoFrame.ThreadAuthor(AThread, AComment: integer): string;
var
  Bot: boolean;
begin
  Result := AuthorName(FShown[AThread].Comments[AComment].Author, Bot);
  if FShown[AThread].Extension <> '' then
    Result := '⚙ ' + Result
  else if FShown[AThread].Agent <> '' then
    Result := '✦ ' + Result;
end;

{ The stripe of an open finding's card, apart from GitHub's link color:
  a violet that reads on either background. }
function TRepoFrame.AgentColor: TColor;
begin
  if FDark then
    Result := RGBToColor(163, 113, 247)
  else
    Result := RGBToColor(130, 80, 223);
end;

{ The fonts of a card: the interface font, scaled with the editor's
  zoom, for the text, and the editor's for code. }
procedure TRepoFrame.ReviewFont(C: TCanvas; AKind: integer);
begin
  if AKind = rlCode then
  begin
    C.Font.Name := Edit.Font.Name;
    C.Font.Size := EditorFontSize(Edit);
    C.Font.Style := [];
  end
  else
  begin
    C.Font.Assign(FHeader.Font);
    if Edit.OptScaleFont > 0 then
      C.Font.Size := Max(6, FHeader.Font.Size * Edit.OptScaleFont div 100);
    if AKind = rlHeader then
      C.Font.Style := [fsBold]
    else
      C.Font.Style := [];
  end;
end;

function TRepoFrame.ReviewLineHeight(AKind: integer): integer;
begin
  if AKind = rlRule then
    Exit(Px(ReviewRuleHeight));
  if AKind in [rlCodeTop, rlCodeEnd] then
    Exit(Px(ReviewCodePad));
  { A header has the author's tile, and air around it. }
  if AKind = rlHeader then
    Exit(ReviewAvatarSize + 6);
  ReviewFont(FReviewMeasure.Canvas, AKind);
  Result := FReviewMeasure.Canvas.TextHeight('Ag') + 4;
end;

{ How large the tile of an author is, in a comment's header. }
function TRepoFrame.ReviewAvatarSize: integer;
var
  Was: TFont;
begin
  { The measuring canvas gets its font back: a row's indent is asked for
    (ReviewRowIndent) while its text is measured in the body's font, and
    the header's bold left there made the text wrap, and a link in it
    take clicks, elsewhere than where it is painted. }
  Was := TFont.Create;
  try
    Was.Assign(FReviewMeasure.Canvas.Font);
    ReviewFont(FReviewMeasure.Canvas, rlHeader);
    Result := FReviewMeasure.Canvas.TextHeight('Ag') + 4;
    FReviewMeasure.Canvas.Font.Assign(Was);
  finally
    Was.Free;
  end;
end;

{ AText cut to AWidth with an ellipsis, in C's font. }
function FitText(C: TCanvas; const AText: string; AWidth: integer): string;
var
  n: integer;
begin
  Result := AText;
  if C.TextWidth(Result) <= AWidth then
    Exit;
  n := UTF8Length(AText);
  while (n > 0) and (C.TextWidth(UTF8Copy(AText, 1, n) + '…') > AWidth) do
    Dec(n);
  Result := UTF8Copy(AText, 1, n) + '…';
end;

{ The width of a card in a gap AWidth wide. }
function ReviewCardWidth(AWidth: integer): integer;
begin
  Result := Max(120, Min(AWidth - 2 * ReviewMargin, ReviewMaxWidth));
end;

{ What a line of a card's layout has in its Objects: its kind, how
  deep in <details> blocks it is, the block it is the summary of (its
  part in CommentParts, -1 for none) and the comment it is in. }
function ReviewRow(AKind, ADepth, ADetail, AComment: integer): TObject;
begin
  Result := TObject(PtrInt(AKind or (Min(ADepth, 15) shl 4) or ((ADetail + 1) shl 8) or
    (AComment shl 20)));
end;

function RowKind(AObject: TObject): integer;
begin
  Result := PtrUInt(AObject) and $F;
end;

function RowDepth(AObject: TObject): integer;
begin
  Result := (PtrUInt(AObject) shr 4) and $F;
end;

function RowDetail(AObject: TObject): integer;
begin
  Result := ((PtrUInt(AObject) shr 8) and $FFF) - 1;
end;

function RowComment(AObject: TObject): integer;
begin
  Result := (PtrUInt(AObject) shr 20) and $FFF;
end;

{ How far in a line of a card starts: what a comment says is under its
  author's name, past the tile, and a <details> block's lines are in
  ReviewIndent per level. }
function TRepoFrame.ReviewRowIndent(AObject: TObject): integer;
begin
  Result := RowDepth(AObject) * ReviewIndent;
  if RowKind(AObject) in ReviewBodyKinds then
    Inc(Result, ReviewAvatarSize + Px(ReviewAvatarGap));
end;

{ The key in FThreadFlips of <details> block ADetail of comment AComment
  of AThread: there when the block is open. }
function TRepoFrame.DetailsKey(AThread, AComment, ADetail: integer): string;
begin
  Result := ThreadId(AThread) + '#' + IntToStr(AComment) + '#' + IntToStr(ADetail);
end;

{ The parts of a comment's body as its card shows them, kept by the body
  (FReviewSegments, emptied when the threads or the work tree change,
  since the paths it links are the files there), since a card is laid
  out at every paint, with their
  depth in <details> blocks in the Objects (ReviewRow, comment 0): the
  summary of a block as rlDetails, the text between fences as one
  rlMarkup each (CommentParts, then LazInk's inline markup, with only
  the inline HTML it trusts), a fence's lines as rlCode between an
  rlCodeTop and an rlCodeEnd (their block 0 for a suggestion's), and
  the label of a suggestion as rlLabel before its code. }
function TRepoFrame.ReviewSegments(const ABody: string): TStrings;
var
  Parts: TGittanCommentParts;
  Lines: TStringList;
  Prose: string;
  k, i, Depth, Sug: integer;
  InCode: boolean;

  procedure FlushProse;
  begin
    if Trim(Prose) <> '' then
      Result.AddObject(MarkdownToInk(LinkFilePaths(TameMarkdown(Prose), @RepoFileExists), [imoInlineHTML, imoNoFootnotes]),
        ReviewRow(rlMarkup, Depth, -1, 0));
    Prose := '';
  end;

begin
  Result := TStrings(FReviewSegments.Items[ABody]);
  if Result <> nil then
    Exit;
  Result := TStringList.Create;
  FReviewSegments.Add(ABody, Result);
  Parts := CommentParts(ABody);
  Lines := TStringList.Create;
  try
    for k := 0 to High(Parts) do
    begin
      Depth := Parts[k].Depth;
      if Parts[k].Kind = cpDetails then
      begin
        Result.AddObject(MarkdownToInk(TameMarkdown(Parts[k].Text), [imoInlineHTML, imoNoFootnotes]),
          ReviewRow(rlDetails, Depth, k, 0));
        Continue;
      end;
      Lines.Text := Parts[k].Text;
      Prose := '';
      InCode := False;
      for i := 0 to Lines.Count - 1 do
      begin
        if Copy(TrimLeft(Lines[i]), 1, 3) = '```' then
        begin
          InCode := not InCode;
          if InCode then
          begin
            FlushProse;
            Sug := -1;
            if Pos('suggestion', TrimLeft(Lines[i])) = 4 then
            begin
              Sug := 0;
              Result.AddObject(rsReviewSuggestion, ReviewRow(rlLabel, Depth, -1, 0));
            end;
            Result.AddObject('', ReviewRow(rlCodeTop, Depth, Sug, 0));
          end
          else
            Result.AddObject('', ReviewRow(rlCodeEnd, Depth, Sug, 0));
          Continue;
        end;
        if InCode then
          Result.AddObject(StringReplace(Lines[i], #9, '    ', [rfReplaceAll]),
            ReviewRow(rlCode, Depth, Sug, 0))
        else
          Prose := Prose + Lines[i] + LineEnding;
      end;
      { A fence the comment never closed. }
      if InCode then
        Result.AddObject('', ReviewRow(rlCodeEnd, Depth, Sug, 0));
      FlushProse;
    end;
  finally
    Lines.Free;
  end;
end;

{ How LazInk draws the text of a card: links in the link color. }
function TRepoFrame.ReviewInkOptions: THTMLOptions;
begin
  Result := DefaultHTMLOptions;
  Result.LinkColor := FLinkColor;
end;

{ The height of line I of a card laid out AInner wide: a kind's line
  height, or the height Markdown takes wrapped at that width less its
  indent. }
function TRepoFrame.ReviewRowHeight(ALines: TStrings; I, AInner: integer): integer;
var
  C: TCanvas;
begin
  if not (RowKind(ALines.Objects[I]) in [rlMarkup, rlDetails]) then
    Exit(ReviewLineHeight(RowKind(ALines.Objects[I])));
  C := FReviewMeasure.Canvas;
  ReviewFont(C, rlBody);
  Result := HTMLTextExtentOpt(C, Rect(0, 0, Max(1, AInner - ReviewRowIndent(ALines.Objects[I])),
    100000), [], ALines[I], ReviewInkOptions, FReviewInk).cy + 4;
end;

{ The lines of the card of AThread, AInner wide: the text in Strings,
  the kind and the rest in Objects (ReviewRow). A line drawn in parts
  has them with a tab between: a note its state (Resolved, Outdated, a
  label) and where it is, a header the author, the age and "bot" for an
  app, a folded card its state, where one at the top of the file was
  made, who wrote it and the first line. The Markdown of a comment is one rlMarkup that
  LazInk wraps; code (between ``` fences) is not wrapped. A <details>
  block is its summary after "▸", and with "▾" the lines in it too
  when it is open (DetailsKey in FThreadFlips). }
procedure TRepoFrame.ReviewLayout(AThread, AInner: integer; ALines: TStrings);
var
  C: TCanvas;
  Note, S, Head, State: string;
  Bot: boolean;
  Parts: TStringList;
  Segs: TStrings;
  i, k, Depth, HideBelow: integer;

  procedure Add(const AText: string; AKind: integer);
  begin
    ALines.AddObject(AText, ReviewRow(AKind, 0, -1, 0));
  end;

  { Breaks AText into lines no wider than AInner, at spaces, or inside a
    word longer than a line. }
  procedure Wrap(const AText: string; AKind: integer);
  var
    Words: TStringList;
    Line, Word, Part: string;
    w, n: integer;
  begin
    ReviewFont(C, AKind);
    if C.TextWidth(AText) <= AInner then
    begin
      Add(AText, AKind);
      Exit;
    end;
    Words := TStringList.Create;
    try
      { Split, not DelimitedText, which takes a " as a quote: it dropped
        those of Revert "..." and swallowed the rest after a lone one. }
      Words.AddStrings(AText.Split([' ']));
      Line := '';
      for w := 0 to Words.Count - 1 do
      begin
        Word := Words[w];
        if Line = '' then
          Part := Word
        else
          Part := Line + ' ' + Word;
        if C.TextWidth(Part) <= AInner then
        begin
          Line := Part;
          Continue;
        end;
        if Line <> '' then
          Add(Line, AKind);
        Line := Word;
        while (C.TextWidth(Line) > AInner) and (UTF8Length(Line) > 1) do
        begin
          n := UTF8Length(Line);
          while (n > 1) and (C.TextWidth(UTF8Copy(Line, 1, n)) > AInner) do
            Dec(n);
          Add(UTF8Copy(Line, 1, n), AKind);
          Line := UTF8Copy(Line, n + 1, MaxInt);
        end;
      end;
      if Line <> '' then
        Add(Line, AKind);
    finally
      Words.Free;
    end;
  end;

  { Where a thread that is on no line of the view was made. }
  function Place: string;
  var
    n: integer;
  begin
    Result := '';
    with FShown[AThread] do
    begin
      if Line > 0 then
        n := Line
      else
        n := OriginalLine;
      if OnFile then
        Result := rsReviewOnFile
      else if n <= 0 then
        Exit
      else if Outdated and LeftSide then
        Result := Format(rsReviewWasRemovedLine, [n])
      else if Outdated then
        Result := Format(rsReviewWasLine, [n])
      else if LeftSide then
        Result := Format(rsReviewRemovedLine, [n])
      else
        Result := Format(rsReviewLine, [n]);
    end;
  end;

  function OneLine(const AText: string): string;
  begin
    Result := StringReplace(AText, #9, ' ', [rfReplaceAll]);
  end;

begin
  ALines.Clear;
  C := FReviewMeasure.Canvas;
  with FShown[AThread] do
  begin
    State := '';
    if Resolved then
      State := rsReviewResolved;
    if Outdated then
      State := State + IfThen(State <> '', ' · ', '') + rsReviewOutdated;
    if not ThreadOpen(AThread) then
    begin
      { An outdated thread is at the top of the file, away from its
        line: the folded card says which that was. }
      Note := '';
      if FThreadRows[AThread] = threadOnTop then
        Note := Place;
      { The first line of text of the first comment, without its
        markup. }
      S := '';
      Parts := TStringList.Create;
      try
        Parts.Text := CommentMarkdown(Comments[0].Body);
        for i := 0 to Parts.Count - 1 do
          if (Trim(Parts[i]) <> '') and (Copy(Trim(Parts[i]), 1, 3) <> '```') then
          begin
            S := Trim(HTMLPlainText(MarkdownToInk(TameMarkdown(Parts[i]), [imoInlineHTML, imoNoFootnotes])));
            Break;
          end;
      finally
        Parts.Free;
      end;
      Head := ThreadAuthor(AThread, 0);
      if Length(Comments) > 1 then
        Head := Head + Format(rsReviewReplies, [Length(Comments) - 1]);
      Add(State + #9 + Note + #9 + OneLine(Head) + #9 + OneLine(S), rlFolded);
      Exit;
    end;
    { What the place of the thread says, when there is something to say:
      for a finding, first how much it weighs. }
    Note := '';
    if not Resolved then
      Note := SeverityLabel(Severity);
    if OnFile or (FThreadRows[AThread] = threadOnTop) then
      Note := Note + IfThen((Note <> '') and (Place <> ''), ' · ', '') + Place
    else if (StartLine > 0) and (StartLine < Line) then
      Note := Note + IfThen(Note <> '', ' · ', '') + Format(rsReviewLines, [StartLine, Line]);
    if (State <> '') or (Note <> '') then
      Add(State + #9 + OneLine(Note), rlNote);
    for k := 0 to High(Comments) do
    begin
      if k > 0 then
        Add('', rlRule);
      Head := OneLine(AuthorName(Comments[k].Author, Bot)) + #9 +
        ReviewAge(Comments[k].Created, LocalTimeToUniversal(Now)) + #9;
      if Bot then
        Head := Head + rsReviewBot;
      Add(Head, rlHeader);
      Segs := ReviewSegments(Comments[k].Body);
      { The lines deeper than a closed block are left out. }
      HideBelow := MaxInt;
      for i := 0 to Segs.Count - 1 do
      begin
        Depth := RowDepth(Segs.Objects[i]);
        if Depth > HideBelow then
          Continue;
        HideBelow := MaxInt;
        S := Segs[i];
        if RowKind(Segs.Objects[i]) = rlDetails then
        begin
          if FThreadFlips.IndexOf(DetailsKey(AThread, k, RowDetail(Segs.Objects[i]))) >= 0 then
            S := '▾ ' + S
          else
          begin
            S := '▸ ' + S;
            HideBelow := Depth;
          end;
        end;
        ALines.AddObject(S, ReviewRow(RowKind(Segs.Objects[i]), Depth,
          RowDetail(Segs.Objects[i]), k));
      end;
    end;
  end;
end;

function TRepoFrame.ReviewCardHeight(AThread, AWidth: integer): integer;
var
  Lines: TStringList;
  i: integer;
begin
  Lines := TStringList.Create;
  try
    ReviewLayout(AThread, ReviewCardWidth(AWidth) - 2 * Px(ReviewPadX), Lines);
    Result := 2 * ReviewMargin + 2 * ReviewPadY;
    for i := 0 to Lines.Count - 1 do
      Inc(Result, ReviewRowHeight(Lines, i, ReviewCardWidth(AWidth) - 2 * Px(ReviewPadX)));
  finally
    Lines.Free;
  end;
end;

{ The width a gap of AEd has: the one its last paint had, else the text
  area as the editor last laid it out. }
function TRepoFrame.ReviewGapWidth(AEd: TATSynEdit): integer;
begin
  Result := FReviewWidths[Ord(AEd = FEditOld)];
  if Result <= 0 then
    Result := AEd.RectMain.Width;
  if Result <= 0 then
    Result := AEd.ClientWidth - 80;
end;

{ Puts a card under the row of every thread of the shown file. }
procedure TRepoFrame.ApplyReviewGaps;
var
  t, r, Row, H: integer;
  Ed, Other: TATSynEdit;
  Side: boolean;

  function FindRow(const ARows: TGittanRows; ALine: integer): integer;
  var
    i: integer;
  begin
    Result := -1;
    if ALine >= 0 then
      for i := 0 to High(ARows) do
        if (ARows[i].Line = ALine) and not ARows[i].Hidden then
          Exit(i);
  end;

begin
  Edit.Gaps.Clear;
  FEditOld.Gaps.Clear;
  if (FView = gvChanges) and (Length(FThreadRows) = Length(FShown)) then
  begin
    Side := Length(FRowsOld) > 0;
    for t := 0 to High(FShown) do
    begin
      if FThreadRows[t] = threadElsewhere then
        Continue;
      Ed := Edit;
      if Side and FShown[t].LeftSide and (FThreadRows[t] >= 0) then
      begin
        Ed := FEditOld;
        Row := FindRow(FRowsOld, FThreadRows[t]);
      end
      else
        Row := FindRow(FRows, FThreadRows[t]);
      H := ReviewCardHeight(t, ReviewGapWidth(Ed));
      Ed.Gaps.Add(Row, H, nil, nil, t);
      if Side then
      begin
        if Ed = Edit then
          Other := FEditOld
        else
          Other := Edit;
        Other.Gaps.Add(Row, H, nil, nil, -1);
      end;
    end;
  end;
  for r := 0 to 1 do
  begin
    if r = 0 then
      Ed := Edit
    else
      Ed := FEditOld;
    Ed.Update;
  end;
  Application.QueueAsyncCall(@RevealTopGapAsync, 0);
end;

{ The cards at the top of the file are a gap before the first line,
  which the editor shows only while it is scrolled up past that line
  (the position -1); putting the top line at 0, as every build does,
  leaves it out. A view at its top is moved up onto it, once the build's
  own scrolling is done. }
procedure TRepoFrame.RevealTopGapAsync(Data: PtrInt);
var
  Info: TATEditorScrollInfo;
  Ed: TATSynEdit;
  r: integer;
begin
  if FView <> gvChanges then
    Exit;
  for r := 0 to 1 do
  begin
    if r = 0 then
      Ed := Edit
    else
      Ed := FEditOld;
    if not Ed.Visible or (Ed.Gaps.Find(-1, 0) < 0) then
      Continue;
    Info := Ed.ScrollVert;
    if (Info.NPos <> 0) or (Info.NPixelOffset <> 0) then
      Continue;
    Info.NPos := -1;
    Ed.ScrollVert := Info;
    Ed.Update;
  end;
  SyncOldSide;
end;

procedure TRepoFrame.ReviewRelayoutAsync(Data: PtrInt);
begin
  if FView <> gvChanges then
    Exit;
  ApplyReviewGaps;
  SyncOldSide;
end;

procedure TRepoFrame.EditDrawGap(Sender: TObject; C: TCanvas; const ARect: TRect;
  AGap: TATGapItem);
var
  Ed: TATSynEdit;
  Lines: TStringList;
  Card: TRect;
  Fill, Border, Dim, Accent, CodeFill, SugFill, SugBorder: TColor;
  i, j, y, x, H, Kind, W, Side, Right, Indent, k, BoxH: integer;
  First, HasLink, OnLink: boolean;
  Link: string;
  Parts: TStringArray;

  { Part N of a line drawn in parts (see ReviewLayout). }
  function Part(N: integer): string;
  begin
    if N <= High(Parts) then
      Result := Parts[N]
    else
      Result := '';
  end;

  { How wide the label S is, and the label itself at X in a row at Y
    that is AH high: dimmed text in an outline with round ends. }
  function PillWidth(const S: string): integer;
  begin
    ReviewFont(C, rlNote);
    Result := C.TextWidth(S) + 2 * Px(ReviewPillPad);
  end;

  procedure DrawPill(X, Y, AH: integer; const S: string);
  var
    TH, Top: integer;
  begin
    ReviewFont(C, rlNote);
    TH := C.TextHeight('Ag');
    Top := Y + (AH - TH) div 2;
    C.Pen.Color := Border;
    C.Brush.Style := bsSolid;
    C.Brush.Color := Fill;
    C.RoundRect(X, Top - 1, X + C.TextWidth(S) + 2 * Px(ReviewPillPad), Top + TH + 1, TH + 2, TH + 2);
    C.Brush.Style := bsClear;
    C.Font.Color := Dim;
    C.TextOut(X + Px(ReviewPillPad), Top, S);
  end;

  { The tile of the author AName, D across: a disc in the author's
    color with their letter, the agent's color and a sparkle for an AI
    finding, a cog for an extension's card. }
  procedure DrawAvatar(X, Y, D: integer; const AName: string);
  var
    Glyph: string;
    Color: TColor;
  begin
    if FShown[AGap.Tag].Extension <> '' then
    begin
      Glyph := '⚙';
      Color := AuthorTileColors[High(AuthorTileColors)];
    end
    else if FShown[AGap.Tag].Agent <> '' then
    begin
      Glyph := '✦';
      Color := AgentColor;
    end
    else
    begin
      Glyph := AuthorInitial(AName);
      Color := AuthorTileColors[AuthorColorIndex(AName, Length(AuthorTileColors))];
    end;
    ReviewFont(C, rlNote);
    SmoothTile(C, X, Y, D, Glyph, Color, Ed.GetCanvasScaleFactor);
  end;

  { Text in the font of AKind and AColor at X in the row, cut to what
    is left of it; X moves past it. }
  procedure DrawPart(const AText: string; AKind: integer; AColor: TColor);
  var
    T: string;
  begin
    ReviewFont(C, AKind);
    if (AText = '') or (Right - x < C.TextWidth('…')) then
      Exit;
    T := FitText(C, AText, Right - x);
    C.Font.Color := AColor;
    C.Brush.Style := bsClear;
    C.TextOut(x, y + (H - C.TextHeight('Ag')) div 2, T);
    Inc(x, C.TextWidth(T) + Px(ReviewPartGap));
  end;

  procedure DrawState(const AState: string);
  begin
    if (AState = '') or (x + PillWidth(AState) > Right) then
      Exit;
    DrawPill(x, y, H, AState);
    Inc(x, PillWidth(AState) + Px(ReviewPartGap));
  end;

begin
  Ed := TATSynEdit(Sender);
  C.Brush.Style := bsSolid;
  C.Brush.Color := Ed.Colors.TextBG;
  C.FillRect(ARect);
  if (AGap.Tag < 0) or (AGap.Tag > High(FShown)) then
    Exit;
  { The card was laid out for another width: lay out again once the
    paint is done. }
  Side := Ord(Ed = FEditOld);
  if FReviewWidths[Side] <> ARect.Width then
  begin
    FReviewWidths[Side] := ARect.Width;
    Application.QueueAsyncCall(@ReviewRelayoutAsync, 0);
  end;
  if FDark then
  begin
    Fill := RGBToColor(37, 37, 38);
    Border := RGBToColor(62, 62, 62);
    Dim := RGBToColor(150, 150, 150);
    CodeFill := RGBToColor(27, 27, 28);
    SugFill := RGBToColor(27, 46, 33);
    SugBorder := RGBToColor(46, 90, 58);
  end
  else
  begin
    Fill := RGBToColor(246, 248, 250);
    Border := RGBToColor(208, 215, 222);
    Dim := RGBToColor(110, 110, 110);
    CodeFill := RGBToColor(255, 255, 255);
    SugFill := RGBToColor(230, 255, 236);
    SugBorder := RGBToColor(165, 215, 180);
  end;
  Link := CardLink(AGap.Tag);
  HasLink := Link <> '';
  if not ThreadOpen(AGap.Tag) or FShown[AGap.Tag].Resolved or
    FShown[AGap.Tag].Outdated then
    Accent := Border
  else if FShown[AGap.Tag].Agent <> '' then
    Accent := AgentColor
  else
    Accent := FLinkColor;
  W := ReviewCardWidth(ARect.Width);
  Card := Rect(ARect.Left + ReviewMargin, ARect.Top + ReviewMargin,
    ARect.Left + ReviewMargin + W, ARect.Bottom - ReviewMargin);
  Lines := TStringList.Create;
  C.Clipping := True;
  C.ClipRect := ARect;
  try
    C.Pen.Width := 1;
    C.Pen.Color := Border;
    C.Brush.Color := Fill;
    C.RoundRect(Card.Left, Card.Top, Card.Right, Card.Bottom, 10, 10);
    C.Brush.Color := Accent;
    C.FillRect(Rect(Card.Left + 1, Card.Top + 4, Card.Left + 4, Card.Bottom - 4));
    ReviewLayout(AGap.Tag, W - 2 * Px(ReviewPadX), Lines);
    y := Card.Top + ReviewPadY;
    First := True;
    for i := 0 to Lines.Count - 1 do
    begin
      Kind := RowKind(Lines.Objects[i]);
      H := ReviewRowHeight(Lines, i, W - 2 * Px(ReviewPadX));
      { A line in a <details> block is indented, a rule down the left of
        each level. }
      Indent := ReviewRowIndent(Lines.Objects[i]);
      k := RowDepth(Lines.Objects[i]);
      C.Pen.Color := Border;
      while k > 0 do
      begin
        x := Card.Left + Px(ReviewPadX) + Indent - (RowDepth(Lines.Objects[i]) - k + 1) * ReviewIndent + 4;
        C.Line(x, y, x, y + H);
        Dec(k);
      end;
      x := Card.Left + Px(ReviewPadX) + Indent;
      Right := Card.Right - Px(ReviewPadX);
      { The link takes the right end of the first header. }
      OnLink := First and HasLink and (Kind in [rlHeader, rlFolded]);
      if OnLink then
      begin
        First := False;
        ReviewFont(C, rlNote);
        if FShown[AGap.Tag].Agent <> '' then
          C.Font.Color := AgentColor
        else
          C.Font.Color := FLinkColor;
        C.Brush.Style := bsClear;
        Right := Right - C.TextWidth(Link);
        C.TextOut(Right, y + (H - C.TextHeight('Ag')) div 2, Link);
        Dec(Right, Px(ReviewPadX));
      end;
      Parts := Lines[i].Split([#9]);
      case Kind of
        rlMarkup, rlDetails:
          begin
            ReviewFont(C, rlBody);
            if Kind = rlDetails then
              C.Font.Color := Dim
            else
              C.Font.Color := Ed.Colors.TextFont;
            C.Brush.Style := bsClear;
            HTMLDrawOpt(C, Rect(x, y + 2, Right, y + H), [], Lines[i], ReviewInkOptions, FReviewInk);
          end;
        rlRule:
          begin
            C.Pen.Color := Border;
            C.Line(Card.Left + Px(ReviewPadX), y + H div 2, Right, y + H div 2);
          end;
        rlNote:
          begin
            DrawState(Part(0));
            DrawPart(Part(1), rlNote, Dim);
          end;
        rlFolded:
          begin
            DrawPart('▸', rlFolded, Dim);
            DrawState(Part(0));
            DrawPart(Part(1), rlFolded, Dim);
            DrawPart(Part(2), rlFolded, Ed.Colors.TextFont);
            DrawPart(Part(3), rlFolded, Dim);
          end;
        rlHeader:
          begin
            k := ReviewAvatarSize;
            DrawAvatar(x, y + (H - k) div 2, k, Part(0));
            Inc(x, k + Px(ReviewAvatarGap));
            DrawPart(Part(0), rlHeader, Ed.Colors.TextFont);
            DrawState(Part(2));
            DrawPart(Part(1), rlNote, Dim);
          end;
        rlCodeTop:
          begin
            { The box of the fence, down to the room under its lines. }
            BoxH := H - Px(ReviewCodeMargin);
            j := i + 1;
            while (j < Lines.Count) and (RowKind(Lines.Objects[j]) = rlCode) do
            begin
              Inc(BoxH, ReviewRowHeight(Lines, j, W - 2 * Px(ReviewPadX)));
              Inc(j);
            end;
            Inc(BoxH, Px(ReviewCodePad) - Px(ReviewCodeMargin));
            C.Brush.Style := bsSolid;
            if RowDetail(Lines.Objects[i]) = 0 then
            begin
              C.Pen.Color := SugBorder;
              C.Brush.Color := SugFill;
            end
            else
            begin
              C.Pen.Color := Border;
              C.Brush.Color := CodeFill;
            end;
            C.RoundRect(x, y + Px(ReviewCodeMargin), Right, y + Px(ReviewCodeMargin) + BoxH, 8, 8);
          end;
        rlCode:
          begin
            Inc(x, Px(ReviewCodeInset));
            Dec(Right, Px(ReviewCodeInset));
            DrawPart(Lines[i], rlCode, Ed.Colors.TextFont);
          end;
        rlCodeEnd: ;
      else
        DrawPart(Lines[i], Kind, Dim);
      end;
      Inc(y, H);
    end;
  finally
    C.Clipping := False;
    C.Brush.Style := bsSolid;
    Lines.Free;
  end;
end;

{ A click on "GitHub ↗" opens the thread on GitHub, one on a finding's
  "✦ Fix" has the agent fix it (FixFindingClick), one on a link in a
  comment opens the link, one on the summary of a <details> block opens
  or closes the block; anywhere else on the card it folds or unfolds.
  APos is in the gap. }
procedure TRepoFrame.EditClickGap(Sender: TObject; AGapItem: TATGapItem; APos: TPoint);
var
  Ed: TATSynEdit;
  Lines: TStringList;
  W, y, i, Kind, H, LinkLeft: integer;
  LinkDone: boolean;
  Hit: THTMLHitInfo;
  Link: string;
begin
  if (AGapItem = nil) or (AGapItem.Tag < 0) or (AGapItem.Tag > High(FShown)) then
    Exit;
  Ed := TATSynEdit(Sender);
  W := ReviewCardWidth(ReviewGapWidth(Ed));
  Lines := TStringList.Create;
  try
    ReviewLayout(AGapItem.Tag, W - 2 * Px(ReviewPadX), Lines);
    y := ReviewMargin + ReviewPadY;
    LinkDone := False;
    for i := 0 to Lines.Count - 1 do
    begin
      Kind := RowKind(Lines.Objects[i]);
      H := ReviewRowHeight(Lines, i, W - 2 * Px(ReviewPadX));
      { The summary of a <details> block opens or closes it, when the
        button is up, as a card folds. }
      if (Kind = rlDetails) and (APos.Y >= y) and (APos.Y < y + H) and
        (APos.X <= ReviewMargin + W) then
      begin
        FGapToggle := DetailsKey(AGapItem.Tag, RowComment(Lines.Objects[i]),
          RowDetail(Lines.Objects[i]));
        Exit;
      end;
      if not LinkDone and (Kind in [rlHeader, rlFolded]) then
      begin
        LinkDone := True;
        Link := CardLink(AGapItem.Tag);
        if Link <> '' then
        begin
          ReviewFont(FReviewMeasure.Canvas, rlNote);
          LinkLeft := ReviewMargin + W - Px(ReviewPadX) -
            FReviewMeasure.Canvas.TextWidth(Link);
          if (APos.Y >= y) and (APos.Y < y + H) and (APos.X >= LinkLeft) and
            (APos.X <= ReviewMargin + W - Px(ReviewPadX)) then
          begin
            if FShown[AGapItem.Tag].Comments[0].Url <> '' then
              OpenURL(FShown[AGapItem.Tag].Comments[0].Url)
            else
              FixFindingClick(AGapItem.Tag);
            Exit;
          end;
        end;
      end;
      { A link in the text opens, when it goes to the web or to a file. }
      if (Kind = rlMarkup) and (APos.Y >= y) and (APos.Y < y + H) then
      begin
        ReviewFont(FReviewMeasure.Canvas, rlBody);
        Hit := HTMLHitTest(FReviewMeasure.Canvas, Rect(ReviewMargin + Px(ReviewPadX) +
          ReviewRowIndent(Lines.Objects[i]), y + 2,
          ReviewMargin + W - Px(ReviewPadX), y + H), Lines[i], ReviewInkOptions,
          APos.X, APos.Y, FReviewInk);
        if Hit.OnLink and (AnsiStartsText('https://', Hit.LinkName) or
          AnsiStartsText('http://', Hit.LinkName) or AnsiStartsText('mailto:', Hit.LinkName) or
          AnsiStartsText(FileLinkScheme, Hit.LinkName)) then
        begin
          FGapLink := Hit.LinkName;
          Exit;
        end;
      end;
      Inc(y, H);
    end;
  finally
    Lines.Free;
  end;
  if APos.X > ReviewMargin + W then
    Exit;
  { Folded when the button is up (see EditMouseUp): a card that changed
    height under a button still down would have the editor select text
    from where the button went down to where it came up. }
  FGapToggle := ThreadId(AGapItem.Tag);
end;

{ The link a click on a card asked for (FGapLink), once the button is
  up and the editor done with it: a file shown in its place would get
  the caret where the button came up. }
procedure TRepoFrame.OpenGapLinkAsync(Data: PtrInt);
var
  Link: string;
begin
  Link := FGapLink;
  FGapLink := '';
  if Link <> '' then
    OpenCommentLink(Link);
end;

{ The fold asked for by a click on a card or on a <details> block in
  it (DetailsKey), when the button came up. }
procedure TRepoFrame.ToggleThreadNow;
var
  i: integer;
begin
  i := FThreadFlips.IndexOf(FGapToggle);
  if i >= 0 then
    FThreadFlips.Delete(i)
  else
    FThreadFlips.Add(FGapToggle);
  FGapToggle := '';
  Application.QueueAsyncCall(@ReviewRelayoutAsync, 0);
end;

{ The threads of APath the tree marks it with: AOpen neither resolved
  nor outdated, AAll every one, of those the change view shows
  (FShown). An explanation of lines is no thread to review. }
procedure TRepoFrame.FileThreads(const APath: string; out AOpen, AAll: integer);
var
  t: integer;
begin
  AOpen := 0;
  AAll := 0;
  for t := 0 to High(FShown) do
    if (FShown[t].Path = APath) and (FShown[t].Severity <> WhySeverity) then
    begin
      Inc(AAll);
      if not FShown[t].Resolved and not FShown[t].Outdated then
        Inc(AOpen);
    end;
end;

{ What the tree's hint of APath adds about its threads. }
function TRepoFrame.FileThreadsHint(const APath: string): string;
var
  Open, All: integer;
begin
  FileThreads(APath, Open, All);
  if Open = 1 then
    Result := rsTreeThreadOpen
  else if Open > 1 then
    Result := Format(rsTreeThreadsOpen, [Open])
  else if All > 0 then
    Result := rsTreeThreadsDone
  else
    Result := '';
end;

{ A file's row ends with its line counts, "+12 −3" in the header's green
  and red, a side without lines left out and a binary file without
  either; they are left out too where the name reaches that far. A file
  with review comments gets a speech bubble left of them, with the
  number of open threads, gray when every thread is
  resolved or outdated; after the name when that reaches further. The
  theme (tvoThemedDraw) marks a selected row behind its name alone, so
  the bubble keeps its colors there and nothing is filled under it. }
procedure TRepoFrame.FileTreeAdvancedCustomDrawItem(Sender: TCustomTreeView;
  Node: TTreeNode; State: TCustomDrawState; Stage: TCustomDrawStage;
  var PaintImages, DefaultDraw: boolean);
var
  R: TRect;
  C: TCanvas;
  Open, All, W, X, Right, Stat, Y, Mark: integer;
  Num, Path, Plus, Minus: string;
  Tint: TColor;
  P: TGittanPalette;
begin
  DefaultDraw := True;
  if (Stage <> cdPostPaint) or (Node.Data = nil) then
    Exit;
  Path := Node.GetTextPath;
  R := Node.DisplayRect(False);
  C := Sender.Canvas;
  Right := R.Right - 8;
  { The comments' mark first: it has the room before the counts, which
    are left out when the row holds only one of the two, rather than
    drawn under the mark. }
  FileThreads(Path, Open, All);
  Num := '';
  if Open > 0 then
    Num := IntToStr(Open);
  Mark := 0;
  if All > 0 then
  begin
    Mark := R.Height - 4 + 8;
    if Num <> '' then
      Inc(Mark, 3 + C.TextWidth(Num));
  end;
  Stat := StatIndexOf(Path);
  if (Stat >= 0) and not FStats[Stat].Binary then
  begin
    Plus := '';
    Minus := '';
    if FStats[Stat].Added > 0 then
      Plus := '+' + IntToStr(FStats[Stat].Added);
    if FStats[Stat].Deleted > 0 then
      Minus := '−' + IntToStr(FStats[Stat].Deleted);
    W := C.TextWidth(Plus) + C.TextWidth(Minus);
    if (Plus <> '') and (Minus <> '') then
      Inc(W, 5);
    if (W > 0) and (Right - W - Mark >= Node.DisplayTextRight + 8) then
    begin
      P := Palette;
      Y := R.Top + (R.Height - C.TextHeight('0')) div 2;
      C.Brush.Style := bsClear;
      C.Font.Color := P.Deleted;
      C.TextOut(Right - C.TextWidth(Minus), Y, Minus);
      C.Font.Color := P.Added;
      C.TextOut(Right - W, Y, Plus);
      C.Brush.Style := bsSolid;
      Right := Right - W - 8;
    end;
  end;
  if All = 0 then
    Exit;
  if Open > 0 then
    Tint := FLinkColor
  else if FDark then
    Tint := RGBToColor(150, 150, 150)
  else
    Tint := RGBToColor(110, 110, 110);
  { The icon takes a square 4 px smaller than the row (see DrawStatusIcon). }
  W := R.Height - 4;
  if Num <> '' then
    Inc(W, 3 + C.TextWidth(Num));
  X := Max(Right - W, Node.DisplayTextRight + 8);
  DrawStatusIcon(C, HintComment, X, R.Top, R.Height, Tint);
  if Num <> '' then
  begin
    C.Brush.Style := bsClear;
    C.Font.Color := Tint;
    C.TextOut(X + R.Height - 1, R.Top + (R.Height - C.TextHeight(Num)) div 2, Num);
    C.Brush.Style := bsSolid;
  end;
end;

{ The line the status bar's pull request hint adds: how many threads of
  it are open. }
function TRepoFrame.ReviewHint(ANumber: integer): string;
var
  Open: integer;
begin
  Result := '';
  if not FShowComments then
    Exit;
  if FReviewError <> '' then
    Exit(LineEnding + rsReviewFailed);
  if FThreadsNumber <> ANumber then
    Exit;
  Open := OpenThreads(FThreads);
  if Open = 1 then
    Result := LineEnding + HintComment + ' ' + rsReviewOpenOne
  else if Open > 1 then
    Result := LineEnding + HintComment + ' ' + Format(rsReviewOpen, [Open]);
end;
