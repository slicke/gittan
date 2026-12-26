unit gittan.remotejob;

{** Fetch, pull, push, clone, the submodules' update and add and a Git
  LFS download run in a thread: they go to the network, which can take
  its time, and the window must not hang meanwhile. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, gittan.git, gittan.job;

type
  {** What a TGittanRemoteJob does. }
  TGittanRemoteKind = (rkFetch, rkPull, rkPush, rkDeleteRemote, rkForcePush, rkPushBranch,
    rkPushTag, rkDeleteRemoteTag, rkClone, rkSubmoduleUpdate, rkSubmoduleAdd, rkFetchPull, rkLfsFetch, rkLfsPull,
    rkLfsInstall, rkLfsLock, rkLfsUnlock, rkLfsForceUnlock);

  {** Runs a fetch, a pull (the way Mode says), a push, a push with
    --force-with-lease, or the deletion of the remote branch Arg stands
    for (a remote-tracking branch such as origin/feature); or with
    Remote, the push of the local branch Arg to it as its upstream, the
    push of the tag Arg (every tag with Arg empty) and the deletion of
    the tag Arg on it; of the repository at ARoot through TGittanRepo,
    on a repository of its own. A clone makes the repository at ARoot
    from the URL Arg, with its submodules when Submodules is set. A
    submodule update updates the submodule at the path Arg, or every one
    with Arg empty; a submodule add clones the URL Arg into Path,
    following Branch. A pull request fetch fetches the pull request
    numbered Arg from Remote, its head at PullRef (the forge's), with its
    base branch Branch, and gives the ref its head is fetched to in
    HeadRef. A push or a force push only keeps the branch it pushes in
    Branch, for what is said of it when it is done. A Git LFS download fetches the object of the path Arg as
    it is in each of Refs (see TGittanRepo.LfsDownload); a pull of Git
    LFS downloads every file of HEAD (LfsPull), an install sets Git
    LFS up (LfsInstall), and a lock or an unlock locks the file Arg on
    the LFS server or gives its lock up (LfsLock, LfsUnlock), a forced
    unlock also another user's.
    OnDone is called in the main thread when it is done, unless the job
    has been stopped. A job is not broken off by Stop, as a pull stopped
    halfway would leave a merge behind: Stop only drops the handler, and
    the thread is not terminated for it (a thread terminated before it
    starts never runs Execute). A fetch alone (Abortable) may be given
    up: Abort also ends its git, which leaves the refs as they were.
    A push (Stoppable) is ended when the user says so (StopPush), and is
    told like any other; it changes nothing here, but the server may have
    taken it. One left (Leave) is ended once it has been silent for long. }
  TGittanRemoteJob = class(TGittanJob)
  private
    FRoot, FArg, FRemote, FPath, FBranch, FPullRef, FPending, FPlanned, FCheckout,
      FRecorded: string;
    FKind: TGittanRemoteKind;
    FMode: TGittanPullMode;
    FSubmoduleError, FSubmodulePending, FSubmodulesSkipped, FSubmodulesStale,
      FSubmodulesNotRedone: string;
    FOk, FDiverged, FRejected, FStale, FUnseen, FSubmodules, FNoVerify, FAsk: boolean;
    FHeadRef, FBaseRef: string;
    FReviewed, FSinceRange, FSinceError: string;
    FBaseMoved: boolean;
    FSince: TGittanPullSince;
    FSinceConflicts: TStringArray;
    FRefs: TStringArray;
    FOnOutput: TNotifyEvent;
    FLock: TRTLCriticalSection;
    FProgress: string;
    FReturn, FOutputPending: boolean;
    FAborted, FStopped: boolean;
    { When git last wrote something, and how long a silence ends a push
      nobody follows any more; 0 for none. }
    FLastOutput: QWord;
    FLeaveMs: integer;
    FLeaveHook: boolean;
    function GetProgress: string;
    function Aborted: boolean;
    procedure Output(const AText: string);
    procedure NotifyOutput;
  protected
    procedure Execute; override;
    procedure Detach; override;
  public
    constructor Create(const ARoot: string; AKind: TGittanRemoteKind;
      AMode: TGittanPullMode = pmAuto; const AArg: string = '';
      const ARemote: string = '');
    destructor Destroy; override;
    {** Whether Abort ends the job's git: a fetch (rkFetch, rkFetchPull,
      rkLfsFetch, whose checkout of the work tree is let finish). }
    function Abortable: boolean;
    {** Stops the job, as Stop(False), and ends a git that only fetches
      (Abortable) at once, so the thread is soon done; a job that is not
      Abortable goes on to its end. }
    procedure Abort;
    {** Whether StopPush ends the job's git: a push, or a deletion on a
      remote. }
    function Stoppable: boolean;
    {** Ends the git of a Stoppable job; OnDone comes as ever. }
    procedure StopPush;
    {** A Stoppable job nobody follows any more, before Stop: its git is
      ended when it has written nothing for LeaveSilence milliseconds,
      or for QuitSilence when it is waited for (AWait) and no pre-push
      hook (AHook: one had not ended) is at work, so a server that never answers does not hold Gittan. }
    procedure Leave(AWait, AHook: boolean);
    {** For how many milliseconds git and its hooks have written nothing. }
    function SilentMs: QWord;
    {** Whether StopPush was called. }
    property Stopped: boolean read FStopped;
    property Root: string read FRoot;
    property Kind: TGittanRemoteKind read FKind;
    property Mode: TGittanPullMode read FMode;
    property Arg: string read FArg;
    property Remote: string read FRemote;
    {** Whether a push, or a deletion on a remote, skips the pre-push
      hook (`--no-verify`); set before Start. }
    property NoVerify: boolean read FNoVerify write FNoVerify;
    {** Whether git and ssh may ask in the window for what they need
      (TGittanRepo.Ask); on unless the job runs unasked, as the
      background fetch does. }
    property Ask: boolean read FAsk write FAsk;
    {** Whether a clone brings the submodules too; set before Start. }
    property Submodules: boolean read FSubmodules write FSubmodules;
    {** Where a submodule add puts the submodule, relative to the root;
      set before Start. }
    property Path: string read FPath write FPath;
    {** The branch a submodule add follows, empty for the remote's
      default; set before Start. }
    property Branch: string read FBranch write FBranch;
    {** For a submodule update that goes on with what a pull left undone,
      that (TGittanRepo.ResumeSubmodules), Arg the paths it has; set
      before Start. }
    property Pending: string read FPending write FPending;
    {** For any other submodule update, what a pull before it left undone:
      SubmodulePending is what is left of that after it
      (TGittanRepo.PendingAfterUpdate). For a pull the same, and only
      kept, to tell what has come since (MergeLatePending). Set before
      Start. }
    property Planned: string read FPlanned write FPlanned;
    {** For a submodule update the user asked for, what the index recorded
      when it was looked at for the question
      (TGittanRepo.RecordedGitlinks); set before Start. }
    property Recorded: string read FRecorded write FRecorded;
    {** For a pull, what it is of: the branch checked out, or #1 and the
      commit's short id for a detached HEAD, as the user saw it when the
      pull was asked for; set before Start. With another checked out by
      the time it runs, nothing is pulled. '' for no check. }
    property Checkout: string read FCheckout write FCheckout;
    {** For a pull request fetch, the ref the remote serves its head at. }
    property PullRef: string read FPullRef write FPullRef;
    {** For a Git LFS download, the commits whose version of Arg is
      wanted, an empty one for the work tree; set before Start. }
    property Refs: TStringArray read FRefs write FRefs;
    {** Whether git did it. }
    property Ok: boolean read FOk;
    {** A pull that failed since the branch has diverged from its
      upstream: a merge or a rebase would do it. }
    property Diverged: boolean read FDiverged;
    {** A push that failed since the remote has commits the branch
      lacks: a pull would bring them first. }
    property Rejected: boolean read FRejected;
    {** A forced push that failed since the remote's branch has moved
      since the last fetch: a fetch would show what the push would lose. }
    property Stale: boolean read FStale;
    {** A forced push that failed since the upstream has commits a fetch
      brought in that were never in the branch: a pull would take them
      in first. }
    property Unseen: boolean read FUnseen;
    {** Where a pull request fetch put the pull request's head. }
    property HeadRef: string read FHeadRef;
    {** And what its base is to be compared as (FetchPullRequest). }
    property BaseRef: string read FBaseRef;
    {** The commit of the pull request the user reviewed, for a pull
      request fetch that is to tell what is new since then; set before
      Start, empty for none. It is fetched too, and Since, SinceRange and
      SinceConflicts are what TGittanRepo.PullSince found. psFailed with
      no SinceError: the remote no longer has the commit; with one, git's
      reason. }
    property Reviewed: string read FReviewed write FReviewed;
    {** Whether the forge tells of a base branch changed or rewritten
      since that review (PullSince's ABaseMoved). }
    property BaseMoved: boolean read FBaseMoved write FBaseMoved;
    property Since: TGittanPullSince read FSince;
    property SinceRange: string read FSinceRange;
    property SinceError: string read FSinceError;
    property SinceConflicts: TStringArray read FSinceConflicts;
    {** git's reason, when not Ok. }
    property Error: string read FError;
    {** For a pull that was done: why the submodules it moved could not be
      updated after it, '' when they were (TGittanRepo.SubmoduleError). }
    property SubmoduleError: string read FSubmoduleError;
    {** Then what is left to do, and what is after a submodule update with
      Pending that failed (TGittanRepo.SubmodulePending), or one with
      Planned. }
    property SubmodulePending: string read FSubmodulePending;
    {** For a submodule update that was done, and the one after a pull,
      the ones it left: those git is told not to update, and those what
      was to be done is out of date for (TGittanRepo.SubmodulesSkipped,
      SubmodulesStale). }
    property SubmodulesSkipped: string read FSubmodulesSkipped;
    property SubmodulesStale: string read FSubmodulesStale;
    {** TGittanRepo.SubmodulesNotRedone. }
    property SubmodulesNotRedone: string read FSubmodulesNotRedone;
    {** What git and the hooks it runs have written so far, as a
      terminal would show it (a progress line written over keeps its
      last state), the newest ProgressKeep bytes of it. }
    property Progress: string read GetProgress;
    {** Progress has grown; in the main thread, at most once per piece
      read and never after Stop. }
    property OnOutput: TNotifyEvent read FOnOutput write FOnOutput;
  end;

const
  ProgressKeep = 16000;
  LeaveSilence = 600000;
  QuitSilence = 60000;

{** Appends AChunk, a piece of what a process wrote, to AText as a
  terminal would show it: a carriage return starts the line over, so
  the text written after it replaces the line so far (git's "Writing
  objects: 33%" ... "66%" on one line), while one followed by a newline
  is that newline. AReturn carries a return at the end of one chunk to
  the next. }
procedure AppendTerminalText(var AText: string; var AReturn: boolean; const AChunk: string);

{** Whether AProgress, what a push has written so far, shows git itself
  pushing (its object counts, the remote's answer, "Everything
  up-to-date", the "To <remote>" line a deletion begins with, or a
  deletion's refusal of a ref the remote lacks), which comes after the
  pre-push hook has had its say. }
function PushTransferStarted(const AProgress: string): boolean;

{** How far git has come by AProgress, what a push, fetch, pull or clone
  has written so far (Progress), from 0 to 1: the percentage of the
  furthest of its steps, each with its share of the whole, the transfer
  the largest. -1 while no step with a percentage has shown. }
function TransferProgress(const AProgress: string): single;

implementation

uses
  Math;

procedure AppendTerminalText(var AText: string; var AReturn: boolean; const AChunk: string);
var
  i, LineStart: integer;
  C: char;
begin
  for i := 1 to Length(AChunk) do
  begin
    C := AChunk[i];
    if C = #13 then
    begin
      AReturn := True;
      Continue;
    end;
    if AReturn then
    begin
      AReturn := False;
      if C <> #10 then
      begin
        LineStart := LastDelimiter(#10, AText);
        SetLength(AText, LineStart);
      end;
    end;
    AText := AText + C;
  end;
end;

function PushTransferStarted(const AProgress: string): boolean;
const
  Marks: array[0..7] of string = ('Enumerating objects:', 'Counting objects:',
    'Compressing objects:', 'Writing objects:', 'Everything up-to-date', 'remote: ', 'To ',
    'error: unable to delete ');
var
  Mark: string;
begin
  Result := False;
  for Mark in Marks do
    if (Pos(Mark, AProgress) = 1) or (Pos(#10 + Mark, AProgress) > 0) then
      Exit(True);
end;

function TransferProgress(const AProgress: string): single;
type
  TStep = record
    Mark: string;
    Start, Share: single;
  end;
const
  { A push counts, compresses and writes here, and the remote resolves; a
    fetch has the remote count and compress, then receives and resolves
    here, and a checkout may follow. }
  Steps: array[0..8] of TStep = (
    (Mark: 'Counting objects:'; Start: 0; Share: 0.05),
    (Mark: 'Compressing objects:'; Start: 0.05; Share: 0.1),
    (Mark: 'Writing objects:'; Start: 0.15; Share: 0.75),
    (Mark: 'remote: Resolving deltas:'; Start: 0.9; Share: 0.1),
    (Mark: 'remote: Counting objects:'; Start: 0; Share: 0.05),
    (Mark: 'remote: Compressing objects:'; Start: 0.05; Share: 0.1),
    (Mark: 'Receiving objects:'; Start: 0.15; Share: 0.65),
    (Mark: 'Resolving deltas:'; Start: 0.8; Share: 0.1),
    (Mark: 'Updating files:'; Start: 0.9; Share: 0.1));
var
  i, LineStart, P, Percent: integer;
  Digits: boolean;
begin
  Result := -1;
  LineStart := 1;
  while LineStart <= Length(AProgress) do
  begin
    for i := 0 to High(Steps) do
      if CompareByte(AProgress[LineStart], Steps[i].Mark[1],
        Min(Length(Steps[i].Mark), Length(AProgress) - LineStart + 1)) = 0 then
      begin
        P := LineStart + Length(Steps[i].Mark);
        while (P <= Length(AProgress)) and (AProgress[P] = ' ') do
          Inc(P);
        Percent := 0;
        Digits := False;
        while (P <= Length(AProgress)) and (AProgress[P] in ['0'..'9']) and (Percent <= 100) do
        begin
          Percent := Percent * 10 + Ord(AProgress[P]) - Ord('0');
          Digits := True;
          Inc(P);
        end;
        { "Counting objects: 12, done." has a count, not a percentage. }
        if Digits and (Percent <= 100) and (P <= Length(AProgress)) and
          (AProgress[P] = '%') then
          Result := Max(Result, Steps[i].Start + Steps[i].Share * Percent / 100);
        Break;
      end;
    while (LineStart <= Length(AProgress)) and (AProgress[LineStart] <> #10) do
      Inc(LineStart);
    Inc(LineStart);
  end;
end;

constructor TGittanRemoteJob.Create(const ARoot: string; AKind: TGittanRemoteKind;
  AMode: TGittanPullMode; const AArg, ARemote: string);
begin
  { Never broken off: Stop leaves its git running. }
  inherited Create(False);
  InitCriticalSection(FLock);
  FRoot := ARoot;
  FArg := AArg;
  FRemote := ARemote;
  FKind := AKind;
  FMode := AMode;
  FAsk := True;
  FLastOutput := GetTickCount64;
end;

destructor TGittanRemoteJob.Destroy;
begin
  inherited Destroy;
  DoneCriticalSection(FLock);
end;

function TGittanRemoteJob.Abortable: boolean;
begin
  Result := FKind in [rkFetch, rkFetchPull, rkLfsFetch];
end;

{ Asked in the job's thread. }
function TGittanRemoteJob.Aborted: boolean;
begin
  Result := FAborted or FStopped or (FLeaveMs > 0) and (SilentMs > FLeaveMs) and
    (not FLeaveHook or (SilentMs > LeaveSilence) or PushTransferStarted(Progress));
end;

function TGittanRemoteJob.Stoppable: boolean;
begin
  Result := FKind in [rkPush, rkForcePush, rkPushBranch, rkPushTag, rkDeleteRemote,
    rkDeleteRemoteTag];
end;

procedure TGittanRemoteJob.StopPush;
begin
  if Stoppable then
    FStopped := True;
end;

procedure TGittanRemoteJob.Leave(AWait, AHook: boolean);
begin
  if not Stoppable then
    Exit;
  FLeaveHook := AHook;
  if AWait then
    FLeaveMs := QuitSilence
  else
    FLeaveMs := LeaveSilence;
end;

function TGittanRemoteJob.SilentMs: QWord;
begin
  EnterCriticalSection(FLock);
  try
    Result := GetTickCount64 - FLastOutput;
  finally
    LeaveCriticalSection(FLock);
  end;
end;

procedure TGittanRemoteJob.Abort;
begin
  if Abortable then
    FAborted := True;
  Stop(False);
end;

function TGittanRemoteJob.GetProgress: string;
begin
  EnterCriticalSection(FLock);
  try
    Result := FProgress;
  finally
    LeaveCriticalSection(FLock);
  end;
end;

{ In the job's thread. One notification waits at a time: the handler
  reads Progress, which holds everything so far. }
procedure TGittanRemoteJob.Output(const AText: string);
var
  Cut: integer;
  Tell: boolean;
begin
  EnterCriticalSection(FLock);
  try
    FLastOutput := GetTickCount64;
    AppendTerminalText(FProgress, FReturn, AText);
    if Length(FProgress) > ProgressKeep then
    begin
      Cut := Length(FProgress) - ProgressKeep div 2;
      while (Cut < Length(FProgress)) and (FProgress[Cut] <> #10) do
        Inc(Cut);
      Delete(FProgress, 1, Cut);
    end;
    Tell := not FOutputPending;
    FOutputPending := True;
  finally
    LeaveCriticalSection(FLock);
  end;
  if Tell then
    Queue(@NotifyOutput);
end;

{ OnOutput goes with OnDone: no output is told after Stop. }
procedure TGittanRemoteJob.Detach;
begin
  inherited Detach;
  FOnOutput := nil;
end;

procedure TGittanRemoteJob.NotifyOutput;
begin
  EnterCriticalSection(FLock);
  FOutputPending := False;
  LeaveCriticalSection(FLock);
  if Assigned(FOnOutput) then
    FOnOutput(Self);
end;

procedure TGittanRemoteJob.Execute;
var
  Repo: TGittanRepo;
begin
  if FKind = rkClone then
  begin
    FOk := CloneRepository(FArg, FRoot, FSubmodules, FError, @Output);
    Done;
    Exit;
  end;
  { All of it is left should the repository not open, or the update
    fail. }
  FSubmodulePending := FPending;
  if (FPending = '') and (FKind = rkSubmoduleUpdate) then
    FSubmodulePending := FPlanned;
  Repo := TGittanRepo.Create;
  try
    Repo.OnOutput := @Output;
    Repo.NoVerify := FNoVerify;
    Repo.Ask := FAsk;
    if Abortable or Stoppable then
      Repo.Cancel := @Aborted;
    if Repo.Open(FRoot) then
      case FKind of
        rkFetch: FOk := Repo.Fetch;
        rkPull:
          begin
            FOk := Repo.Pull(FMode, FDiverged, FCheckout);
            FSubmoduleError := Repo.SubmoduleError;
            FSubmodulePending := Repo.SubmodulePending;
            FSubmodulesSkipped := Repo.SubmodulesSkipped;
            FSubmodulesStale := Repo.SubmodulesStale;
            FSubmodulesNotRedone := Repo.SubmodulesNotRedone;
          end;
        rkPush:
          begin
            FOk := Repo.Push(FRejected);
            FBranch := Repo.PushedBranch;
          end;
        rkDeleteRemote: FOk := Repo.DeleteRemoteBranch(FArg);
        rkForcePush:
          begin
            FOk := Repo.ForcePush(FStale, FUnseen);
            FBranch := Repo.PushedBranch;
          end;
        rkPushBranch: FOk := Repo.PushBranch(FArg, FRemote);
        rkPushTag: FOk := Repo.PushTag(FRemote, FArg);
        rkDeleteRemoteTag: FOk := Repo.DeleteRemoteTag(FRemote, FArg);
        rkSubmoduleUpdate:
          begin
            if FPending <> '' then
            begin
              FOk := Repo.ResumeSubmodules(FPending);
              FSubmodulePending := Repo.SubmodulePending;
            end
            else
            begin
              FOk := Repo.UpdateSubmodules(FArg, FRecorded);
              if FOk and (FPlanned <> '') then
                FSubmodulePending := Repo.PendingAfterUpdate(FPlanned, FArg);
            end;
            FSubmodulesSkipped := Repo.SubmodulesSkipped;
            FSubmodulesStale := Repo.SubmodulesStale;
            FSubmodulesNotRedone := Repo.SubmodulesNotRedone;
          end;
        rkSubmoduleAdd: FOk := Repo.AddSubmodule(FArg, FPath, FBranch);
        rkFetchPull:
          begin
            FOk := Repo.FetchPullRequest(FRemote, StrToIntDef(FArg, 0), FPullRef,
              FBranch, FHeadRef, FBaseRef);
            if FOk and (FReviewed <> '') then
              if Repo.FetchReviewed(FRemote, StrToIntDef(FArg, 0), FReviewed) then
              begin
                FSince := Repo.PullSince(FBaseRef, FHeadRef, FReviewed,
                  FSinceRange, FSinceConflicts, FBaseMoved);
                if FSince = psFailed then
                begin
                  FSinceError := Repo.Error;
                  if FSinceError = '' then
                    FSinceError := 'git could not compare the two commits.';
                end;
              end
              { No error for a commit the remote does not have; the network
                or a login may have failed too. }
              else if not RemoteLacksCommit(Repo.Error) then
                FSinceError := Repo.Error;
          end;
        rkLfsFetch: FOk := Repo.LfsDownload(FArg, FRefs);
        rkLfsPull: FOk := Repo.LfsPull;
        rkLfsInstall: FOk := Repo.LfsInstall;
        rkLfsLock: FOk := Repo.LfsLock(FArg);
        rkLfsUnlock: FOk := Repo.LfsUnlock(FArg, False);
        rkLfsForceUnlock: FOk := Repo.LfsUnlock(FArg, True);
        rkClone: ;
      end;
    if not FOk then
      FError := Repo.Error;
  finally
    Repo.Free;
  end;
  Done;
end;

end.
