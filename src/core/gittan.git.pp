unit gittan.git;

{** Git access for Gittan.

  Runs the git command line tool against a repository and returns its output.
  Nothing is parsed here beyond trimming; the caller decides how to show it. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Process, gittan.graph, gittan.rebase, gittan.undo, gittan.issuelinks,
  gittan.askpass;

const
  {** Bits added to the kind in the Objects of ChangedPaths: the index
    holds a change, the work tree differs from the index. }
  flagStaged = 16;
  flagUnstaged = 32;
  {** How long ssh may take to connect, in seconds (RemoteEnvironmentIn). }
  RemoteConnectTimeout = 30;
  {** ssh asks a silent server every RemoteAliveInterval seconds whether
    it is still there, and gives up after RemoteAliveCount unanswered. }
  RemoteAliveInterval = 15;
  RemoteAliveCount = 4;
  {** A transfer over HTTP below RemoteLowSpeedLimit bytes a second for
    RemoteLowSpeedTime seconds is given up: one that has stalled. Not a
    push, where a server may be as silent while it runs its hooks. }
  RemoteLowSpeedLimit = 1;
  RemoteLowSpeedTime = 60;
  {** The largest side of a file TGittanRepo.DecodedChanges decodes. }
  MaxDecodedBytes = 16 * 1024 * 1024;

type
  {** A piece of what a git process wrote, on stdout or stderr, as it
    is read, for a caller that shows the progress of a long command (a
    pre-push hook's output, say). Called in the thread the command runs
    in. }
  TGittanOutputEvent = procedure(const AText: string) of object;
  {** Asked while a tool runs, in the thread it runs in: True ends the
    tool (a job that was told to stop). }
  TGittanCancelEvent = function: boolean of object;

  {** A cancel for a tool that must not run long: Passed is True once
    ASeconds have gone since Create. }
  TGittanDeadline = class
  private
    FEnd: QWord;
  public
    constructor Create(ASeconds: integer);
    function Passed: boolean;
  end;
type
  {** What happened to a changed file, condensed from the two status columns
    of `git status --porcelain`. }
  TGittanChangeKind = (ckModified, ckAdded, ckDeleted, ckRenamed, ckUntracked,
    ckConflict);

  {** One changed file with its line counts. A binary file has no counts.
    Staged is set when the index holds a change to the file, Unstaged when
    the work tree differs from the index; an untracked file has neither.
    Both are false while a Base other than HEAD is compared against. }
  TGittanFileStat = record
    Path: string;
    Kind: TGittanChangeKind;
    Added, Deleted: integer;
    Binary: boolean;
    Staged, Unstaged: boolean;
  end;
  TGittanFileStats = array of TGittanFileStat;

  {** A commit as SyncCommits and RecentCommits list it: its id, the
    short id git abbreviates it to, and the first line of its message.
    RecentCommits also gives the author, the commit time (UTC, 0 when
    unknown) and whether the commit is on HEAD but not on its upstream
    (not pushed yet). }
  TGittanCommitLine = record
    Hash, Short, Subject, Author: string;
    Date: TDateTime;
    Unpushed: boolean;
    {** The commit's note (git notes), trimmed; '' without one. Read by
      CommitDetails alone. }
    Note: string;
  end;
  TGittanCommitLines = array of TGittanCommitLine;

  {** Everything the views read about a repository at one moment, gathered
    in one pass so it can be computed off the main thread and handed over
    whole. Ok is false when git failed, with the message in Error. }
  {** A stash: the commit it is (Id), its place in the list (Index, the
    n of the stash@ n git names it by, which shifts as stashes come and
    go, so the id names it here), the commit it was made on (Base, its
    first parent), the branch it was made on, its message (the user's, or for one made without
    the short id and subject of the commit it was made on), when it was
    made in Unix seconds, and whether it holds untracked files. }
  TGittanStash = record
    Id, Base: string;
    Index: integer;
    Branch, Message: string;
    Time: int64;
    Untracked: boolean;
  end;
  TGittanStashes = array of TGittanStash;

  {** A tag: its name (without refs/tags/), the commit it points at,
    whether it is annotated (a tag object, with a message and a tagger),
    when it was made in Unix seconds (the tagger's date of an annotated
    tag, the commit's of a lightweight one) and the subject of its
    message, or of the commit's for a lightweight one. }
  TGittanTag = record
    Name, Commit: string;
    Annotated: boolean;
    Time: int64;
    Subject: string;
  end;
  TGittanTags = array of TGittanTag;

  {** A line of HEAD's reflog: the commit HEAD was on after the move,
    when HEAD moved there in Unix seconds, what git wrote of the move
    ("commit: subject", "reset: moving to HEAD~1", "checkout: moving
    from main to topic") and whether the commit is reachable from no
    ref, so that only the reflog keeps it. }
  TGittanReflogEntry = record
    Commit: string;
    Time: int64;
    Subject: string;
    Lost: boolean;
  end;
  TGittanReflog = array of TGittanReflogEntry;

  {** Where a bisect stands, from the refs git keeps under refs/bisect:
    the commit marked bad, those marked good and those skipped. Once a
    bad and a good commit are known, Left is how many commits are left
    to test (those the bad one has and no good one has, less the bad one
    and the skipped ones), else -1. When none is left, Found is the
    first bad commit with its Subject, or, when skipped commits stand in
    the way, Suspects are the commits it could be, the bad one among
    them. }
  TGittanBisect = record
    Bad, Found, Subject: string;
    Good, Skipped, Suspects: TStringArray;
    Left: integer;
  end;

  {** What a commit is marked as in a bisect: good (from before the
    bug), bad (with it), or skipped (it cannot be tested). }
  TGittanBisectMark = (bmGood, bmBad, bmSkip);

  {** Where a repository stands with Git LFS (TGittanRepo.LfsState):
    whether it has files in Git LFS (Files, those with filter=lfs),
    whether git-lfs is on the tool path (Installed) and set up in git's
    config (SetUp: `git lfs install` gives filter.lfs.process or
    .smudge), how many of the files are pointers in the work tree,
    not downloaded or never checked out (Pointers), and the files that
    may be locked (Lockable: those in Git LFS and those with the
    attribute lockable, sorted). }
  TGittanLfsState = record
    Files, Pointers: integer;
    Installed, SetUp: boolean;
    Lockable: TStringArray;
  end;

  TGittanRepoSnapshot = record
    Ok: boolean;
    Error: string;
    Stats: TGittanFileStats;
    Branch, DefaultBranch, MergeBase, Operation, RebaseBranch: string;
    {** A squash merge is staged and not yet committed (SquashPending). }
    SquashPending: boolean;
    {** HEAD is on no branch: Branch is then the short commit id. }
    Detached: boolean;
    {** The id of the commit HEAD is on; empty before the first commit. }
    Head: string;
    HasUpstream: boolean;
    {** The upstream's short name (origin/main) while HasUpstream and
      HEAD is on a branch, '' otherwise or when git cannot tell. }
    UpstreamName: string;
    {** Where Push and ForcePush send the branch, as PushName gives it
      (origin/topic for a topic that tracks origin/main), while
      HasUpstream and HEAD is on a branch; '' otherwise. }
    PushName: string;
    Ahead, Behind: integer;
    {** How many commits of DefaultBranch the branch lacks, from
      BehindDefault; 0 on a detached HEAD. }
    BehindDefault: integer;
    {** While BehindDefault is above 0: how many files a merge of
      DefaultBranch into HEAD would leave conflicted, from
      MergeConflicts (0 when it merges cleanly), with their paths in
      DefaultConflictPaths; -1 when nothing was asked or git cannot
      tell (older than 2.38, GitHasMergeTree). }
    DefaultConflicts: integer;
    DefaultConflictPaths: TStringArray;
    {** While BehindDefault is above 0: the commits of DefaultBranch the
      branch lacks change nothing since the two parted (DefaultBranch
      against their merge base), as when all there is is the merge of
      the branch itself. }
    DefaultNoChanges: boolean;
    {** For a branch without an upstream in a repository with a remote,
      how many of its commits no remote-tracking branch has, from
      NotOnRemotes (0 when all are there); -1 with an upstream, without
      a remote or on a detached HEAD. }
    NotOnRemote: integer;
    {** The branch and its upstream have both moved on, and the
      upstream's tip is one the branch had (UpstreamInReflog): the
      branch was rewritten since it was pushed, by a rebase or an amend,
      and a force push, not a pull, is the next step. }
    Rewritten: boolean;
    {** The stashes, newest first, from Stashes. }
    Stashes: TGittanStashes;
    {** The newest commits of HEAD, from RecentCommits; read only when
      the work tree is clean, since only the summary of a clean tree
      shows them. }
    Recent: TGittanCommitLines;
    {** Where the bisect stands, from BisectState, read only while
      Operation is "bisecting". }
    Bisect: TGittanBisect;
    {** The branches and tags, from Refs: what Base can be set to. }
    Refs: TStringArray;
    {** The remotes' URLs as git reaches them, from ResolvedRemoteUrlsIn:
      which forge the repository is on (gittan.forge's ForgeClassFor). }
    RemoteUrls: string;
    {** The issue tracker the config names (IssueTrackerIn), for the
      links in commit messages. }
    IssueTracker: TGittanIssueTracker;
    {** The git flow keys of the config, as `git config --get-regexp
      ^gitflow\.` prints them (gittan.gitflow's ParseFlowConfig reads
      them), so the Branch menu is filled without running git. }
    FlowConfig: string;
    {** Where the branches are, from ReadRefState, for Undo. }
    RefState: TGittanRefState;
  end;
  PGittanRepoSnapshot = ^TGittanRepoSnapshot;

  {** How Pull joins the upstream's commits to the branch: pmAuto as the
    user's config says (pull.rebase, pull.ff, branch.<name>.rebase), or,
    when it says nothing, only by a fast-forward, so a branch that has
    diverged is not merged or rebased without asking; pmMerge with a
    merge commit, pmRebase by rebasing the branch's own commits on top. }
  TGittanPullMode = (pmAuto, pmMerge, pmRebase);

  {** A side of a conflict: the user's own work, or what came in. In a
    merge, a cherry-pick, a revert or a stash git calls them ours and
    theirs; a rebase replays the user's commits onto the upstream, so
    there mine is git's theirs. }
  TGittanConflictSide = (csMine, csTheirs);

  {** What Reset keeps: the index and the work tree (rmSoft, the reset
    commits' changes staged), the work tree (rmMixed, unstaged), or
    nothing (rmHard, every change in tracked files lost). }
  TGittanResetMode = (rmSoft, rmMixed, rmHard);
  {** How a merge is made: as git chooses (a fast-forward when the
    branch has no commits of its own, else a merge commit), a
    fast-forward only (refused when it cannot), always a merge commit
    (`--no-ff`), or squashed (`--squash`: the changes are staged with no
    commit, for one commit of the user's own). }
  TGittanMergeWay = (mwMerge, mwFastForward, mwMergeCommit, mwSquash);

  {** What Clean removes: the files git neither tracks nor ignores
    (cnUntracked, `git clean`), the ignored ones alone (cnIgnored, `-X`)
    or both (cnAll, `-x`). }
  TGittanCleanKind = (cnUntracked, cnIgnored, cnAll);

  {** What an entry of a commit's tree is: a folder, a file, a symbolic
    link (its blob holds the target) or a submodule (its commit). }
  TGittanTreeKind = (tkFolder, tkFile, tkLink, tkSubmodule);

  {** An entry of a folder of a commit's tree (TGittanRepo.TreeEntries):
    its name in the folder, its path from the root, what it is, its
    object id, its size in bytes (-1 for a folder or a submodule) and
    whether it is executable. }
  TGittanTreeEntry = record
    Name: string;
    Path: string;
    Kind: TGittanTreeKind;
    Id: string;
    Size: int64;
    Executable: boolean;
  end;
  TGittanTreeEntries = array of TGittanTreeEntry;

  {** A commit a patch series takes (TGittanRepo.PatchCommits): its id,
    its short id and its subject. }
  TGittanPatchCommit = record
    Hash: string;
    Short: string;
    Subject: string;
  end;
  TGittanPatchCommits = array of TGittanPatchCommit;

  {** A file committed with other content than the work tree's: Text is
    what goes in for Path, the work tree's with some of its changes left
    out (see gittan.leaveout and TGittanRepo.Commit). }
  TGittanCommitPart = record
    Path: string;
    Text: RawByteString;
  end;
  TGittanCommitParts = array of TGittanCommitPart;

  {** A file of a commit to make and its FileFingerprint as the caller
    looked at it: the commit is not made when the file is another once
    it has been read for it (TGittanRepo.Commit's ASeen). }
  TGittanSeenFile = record
    Path, Stamp: string;
    {** The path git had the file renamed or copied from then, '' for
      none; a Stamp of '' is a file not held to its fingerprint. }
    Source: string;
    {** The kinds of the file's entries in git status then, a bit for
      each TGittanChangeKind (as ChangedPaths tells them: a file taken
      out of the index and kept on disk is deleted, not untracked too);
      0 for a file not held to them. }
    Kinds: integer;
  end;
  TGittanSeenFiles = array of TGittanSeenFile;

  {** How a commit is made besides its message and files: with a
    Signed-off-by line of the committer (`--signoff`), without the
    pre-commit and commit-msg hooks (`--no-verify`), and not at all
    while a merge or another operation is in progress (coNoOperation):
    for a commit laid out as its files alone, which a merge begun
    meanwhile would turn into a commit of the whole index. }
  TGittanCommitOption = (coSignOff, coNoVerify, coNoOperation);
  TGittanCommitOptions = set of TGittanCommitOption;

  {** What TGittanRepo.PullSince found: a range that holds what is new;
    one that holds what the base branch brought too, which this git
    cannot leave out; nothing new; or git could not tell. }
  TGittanPullSince = (psFailed, psNothing, psRange, psWithBase);

  {** One opened repository. Open finds the work tree root for a folder, and
    the other calls run inside that root. }
  TGittanRepo = class
  private
    FRoot: string;
    { The git directory, found by Open with the root. }
    FGitDir: string;
    { Git LFS's store folder (LfsObjectFile) and FETCH_HEAD's path
      (LastFetch), '' until they are asked for. }
    FLfsStore, FFetchHead: string;
    FError, FCommitNote: string;
    { Why the submodules a pull moved could not be updated after it, and
      what is left to do (AddPending). }
    { The branch a pull is of while it runs, '' for none. }
    FPullOf: string;
    FSubmoduleError, FSubmodulePending, FSubmodulesSkipped, FSubmodulesStale,
      FSubmodulesNotRedone: string;
    FPushedBranch: string;
    { The index.lock LockIndex holds (FIndexLocked), the index file it
      is the lock of (FIndexTarget, what a link at the index's path
      leads to), and the copy of the index git makes the new one in
      meanwhile. FLockLeft is a lock UnlockIndex could not remove, and
      FIndexWritten whether it put the new index in place. }
    FIndexLocked: boolean;
    FIndexLock: THandle;
    FLockedIndex, FIndexTarget, FLockLeft: string;
    FIndexWritten: boolean;
    FBase: string;
    FWholeTree: boolean;
    FTempIndex: string;
    { Inside a ChangeStats (FIndexPass > 0) the temporary index is
      brought up to date once (FIndexAdded), not by every diff of it. }
    FIndexPass: integer;
    FIndexAdded: boolean;
    FIgnoreWhitespace: boolean;
    FNoVerify, FAsk: boolean;
    { Fingerprint's content hashes: the paths, sorted, with the index in
      FHashValues ("time<TAB>size<TAB>hash") as their object, so a file
      is hashed while its time is fresh, not on every poll. }
    FHashKeys: TStringList;
    FHashValues: TStringArray;
    FOnOutput: TGittanOutputEvent;
    FCancel: TGittanCancelEvent;
    { The last MergeConflicts of Snapshot: the two commits merged (HEAD's
      and the default branch's, '' for none), the count and the paths.
      The merge depends on the two commits alone, so a snapshot while
      neither moved takes them from here instead of merging again. }
    FConflictsOf: string;
    FConflicts: integer;
    FConflictPaths: TStringArray;
    { DefaultNoChanges of the same two commits. }
    FNoChanges: boolean;
    { Fingerprint's config files, those git reads beyond the repository's
      and the global one (an include.path's, the system's), listed again
      only when FConfigFilesOf, the fingerprint up to them, changes. }
    FConfigFilesOf: string;
    FConfigFiles: TStringArray;
    function ConfigFiles: TStringArray;
    function RunGit(const ADir: string; const AArgs: array of string;
      out AOutput: string; const AIndexFile: string = ''): boolean;
    function ResetToWorkTree(const ATarget: string): boolean;
    function RunRemote(const AArgs: array of string; ACancellable: boolean = True;
      const AIndexFile: string = ''; const AConfigDir: string = '';
      const AEnvironment: TStringArray = nil): boolean;
    function StoredSize(const APath, ARef: string; out ASize: int64): boolean;
    function LfsPointerAt(const APath, ARef: string; AStoredSize: int64; out AOid: string;
      out ASize: int64): boolean;
    function LfsStore: string;
    function LfsInstalled: boolean;
    function IndexPath: string;
    function IndexTarget(out ATarget: string): boolean;
    function CopyIndex(const ATarget: string): boolean;
    { RunGit that Cancel ends. }
    function RunAsked(const AArgs: array of string; out AOutput: string): boolean;
    { ACancellable: Cancel ends it. }
    function CommitTree(const ATree, AParent, AMessage: string; out AId: string;
      ACancellable: boolean = False): boolean;
    { Merges ATheirs into AOurs in memory: how many files conflict, their
      paths in APaths and the merged tree in ATree; -1 when git cannot,
      with its reason in AError, none for a git too old. ACancel ends it. }
    function MergeTree(const AOurs, ATheirs: string; out ATree: string;
      out APaths: TStringArray; out AError: string;
      ACancel: TGittanCancelEvent = nil): integer;
    function WholeTreeActive: boolean;
    function RebaseFilesFolder: string;
    procedure CleanRebaseFiles;
    function PatchRange(const AOlder, ANewer: string; out ARevs: TStringArray;
      out ARoot: boolean): boolean;
    function CompareIndex: string;
    procedure DropTempIndex;
    procedure SetWholeTree(AValue: boolean);
    function DiffBase: string;
    function EmptyTree: string;
    procedure SplitRange(out ALeft, ARight: string);
    function RunDiff(const AArgs: array of string; out AOutput: string): boolean;
    function StashClashed: boolean;
    function FullPath(const APath: string): string;
    function RefGroups(const AGroups: array of string; const ALists: array of TStrings;
      AFullName: boolean): boolean;
    procedure AddPending(AKind: char; const ARel, APath, AHash, ATarget: string);
    { Whether another branch is checked out than the one being pulled. }
    function SwitchedSince: boolean;
    procedure AddPendingAs(AKind: char; const ARel, APath, AHash, ATarget,
      AIdentity: string);
    function NoteSkipped(const ARel: string; AOnly: TStrings; ADepth: integer;
      const ATarget: string = ''): boolean;
    function IsAbsent(const APath: string): boolean;
    function TreeMode(const APath, ARef: string; out AMode: string): boolean;
    function HeadUnborn: boolean;
    { The folder of the submodule ARel, the root for ''. }
    function SubmoduleDir(const ARel: string): string;
    function FetchTarget(const ASub, ATarget: string; const AFrom: string = ''): boolean;
    function PendingDone(const ARel, APath, ATarget, AIdentity: string): boolean;
    function UpdateMoved(const ARel, APath, AHash, ATarget: string; ADepth: integer): boolean;
    function PinGitlink(const ADir, APath, ATarget: string; out AIndex: string): boolean;
    function UpdateAdded(const ARel, APath, ATarget: string; ADepth: integer): boolean;
    function FinishAdded(const ARel: string; AOnly: TStrings; const ATarget: string;
      ADepth: integer): boolean;
    function NoteUnfinished(const ARel: string; AOnly: TStrings; const ATarget: string;
      ADepth: integer): boolean;
    procedure NoteBroken(const ARel, APath, ATarget: string; ADepth: integer);
  public
    {** Opens the repository that contains ADir. Returns false, with the git
      message in Error, when ADir is not inside a work tree. }
    destructor Destroy; override;
    function Open(const ADir: string): boolean;
    {** Takes the repository another TGittanRepo opened (a thread's, see
      TGittanOpenJob), with the root and git directory it found, without
      running git. }
    procedure OpenAt(const ARoot, AGitDir: string);
    {** Forgets the repository. }
    procedure Close;
    {** Unified diff of the work tree against Base (HEAD by default), or
      against the empty tree in a repository without commits, where every
      staged file is new. Empty when there are no changes. }
    function Diff: string;
    {** The branches and tags of the repository, local branches first,
      each most recently committed first: what Base can be set to. }
    function Refs(AList: TStrings): boolean;
    {** The branches of the repository, each group most recently
      committed first: the local ones in ALocal, the remote-tracking ones
      (origin/main) in ARemote, the symbolic origin/HEAD left out. }
    function Branches(ALocal, ARemote: TStrings): boolean;
    {** The local branches whose upstream is gone (`[gone]` in
      `git branch -vv`): the branch it tracks was deleted on the remote
      and a fetch with --prune, or the push that deleted it, removed the
      remote-tracking ref. A branch that tracks a local branch
      (branch.<name>.remote = .) is left out, as is the refname's
      heads/ that a tag of the same name would give. }
    function GoneBranches(AList: TStrings): boolean;
    {** Switches the work tree to the branch ABranch (`git switch`): a
      local branch, or the name of a remote-tracking one without the
      remote, which makes a local branch tracking it. False, with git's
      reason in Error, when git refuses: a change in the work tree the
      switch would overwrite, an operation in progress, or a name it
      does not know. With AMerge the local changes come along even to
      files the branch changes, merged into its version (`--merge`);
      where they clash the files are left in conflict. With ADetach
      ABranch may be any commit, a tag say, and HEAD is left on it
      without a branch (`--detach`). With ATrack, a remote-tracking
      branch such as upstream/feature, the local branch ABranch is made
      from it and tracks it (`git switch -c ABranch --track
      refs/remotes/ATrack`, by the full name so a tag of the same name
      is not taken), so the remote picked is the one used even when another has a
      branch of the same name. }
    function Switch(const ABranch: string; AMerge: boolean = False;
      ADetach: boolean = False; const ATrack: string = ''): boolean;
    {** Puts the files APaths (relative to Root) back as HEAD has them,
      in the index and the work tree (`git restore --source=HEAD
      --staged --worktree`); one HEAD lacks, added or untracked, is taken
      out of the index and deleted, and a rename goes back along with
      its old path. Before anything changes, the content of every file
      on disk is written into the repository as a blob (`git
      hash-object -w`), so RestoreReverted can put it back: ASaved gets
      one line per file, the path, a NUL and the blob's id, which is
      empty for a file that was not there; on Unix a space and the
      file's permissions in octal follow the id, so an executable comes
      back executable. A symbolic link is saved as
      itself, not as the file it leads to: the path, two NULs and the
      link's target. A submodule is left alone. }
    function RevertFiles(APaths, ASaved: TStrings): boolean;
    {** Writes back what RevertFiles saved in ASaved: each file as it
      was on disk, a link as a link, and a file that was not there is
      deleted again. Nothing is written through a link the revert put
      there. What the index held is not brought back. }
    function RestoreReverted(ASaved: TStrings): boolean;
    {** Whether the index holds APath (relative to Root) as a file
      (`git ls-files`), so git mv and git rm take it. }
    function IsTracked(const APath: string): boolean;
    {** Renames or moves the tracked file AOld to ANew, both relative to
      Root (`git mv`), making ANew's folder first, since git mv makes
      none. The rename is staged, so git shows it as one. git refuses an
      untracked file or a target that exists. }
    function MovePath(const AOld, ANew: string): boolean;
    {** Takes the tracked files APaths (relative to Root) out of the
      repository (`git rm`): with AKeep only out of the index
      (`--cached`), the files staying on disk as untracked ones, else
      deleted too. Either is staged, to go in with the next commit. git
      refuses to delete a file with changes not committed. }
    function RemovePaths(APaths: TStrings; AKeep: boolean): boolean;
    {** Stashes the local changes, untracked files included, with the
      message AMessage (`git stash push -u`; without one git names the
      stash after HEAD), leaving the work tree as HEAD has them: every
      change, or with APaths only the files named (relative to Root),
      the others left as they are. True with nothing to stash too, when
      git makes no stash. }
    function Stash(const AMessage: string; APaths: TStrings = nil): boolean;
    {** The stashes, newest first (`git stash list`), each with its
      place in the list. Returns false when git failed. }
    function Stashes(out AList: TGittanStashes): boolean;
    {** The place of the stash AId (its commit) in the list now, the n
      git names it stash@ n by; -1 when it is gone. }
    function StashIndex(const AId: string): integer;
    {** Puts the changes of the stash AId back into the work tree (`git
      stash apply`), and with APop drops it once that went through
      (`git stash pop`). False, with git's reason, when it did not:
      AConflicts is then set when the changes clashed with the work tree
      and the files are left in conflict, to resolve as after a merge;
      the stash is kept then. }
    function StashApply(const AId: string; APop: boolean; out AConflicts: boolean): boolean;
    {** Drops the stash AId (`git stash drop`). }
    function StashDrop(const AId: string): boolean;
    {** Makes the branch AName at the commit the stash AId was made on,
      switches to it, puts the stash's changes back and drops it (`git
      stash branch`): what to do with a stash the branch has since moved
      past. False, with git's reason, when the name is taken or wrong or
      local changes stand in the way; the stash is kept then. }
    function StashBranch(const AName, AId: string): boolean;
    {** A Base that shows what the stash AId holds, in ARange: the range
      from the commit it was made on to the stash. The untracked files
      a stash holds are in a commit of their own, its third parent: for
      a stash with any, a commit no branch points at is made whose tree
      is the stash's with them added (through a temporary index, as a
      snapshot is), and the range runs to that one, so the view shows
      the whole stash. False when the stash is unknown; ARange then
      still names the plain range. }
    function StashRange(const AId: string; out ARange: string): boolean;
    {** Commits the files APaths (relative to Root, as ChangedPaths gives
      them) as they are in the work tree, with the message AMessage as it
      is, whatever the index holds for them: the other changed files stay
      out of the commit, and their staged changes stay staged. An
      untracked file among APaths is added first, and taken out of the
      index again when the commit fails; the old path of a rename is
      committed with its new one. With AAmend HEAD is replaced instead,
      and with no paths only its message changes. During a merge, a
      cherry-pick or a revert git allows no commit of some files only:
      APaths are then added to the index and the whole index committed.
      git runs the repository's hooks and signs as configured. False,
      with the reason in Error (a hook's output, say), when nothing was
      committed: also while any file is in conflict, or with no paths and
      no AAmend outside those operations. AId is the new commit.
      AParts are files among APaths that go in with the text they give
      in place of the work tree's (with the work tree's mode, through
      git's filters as git add would): the commit is then made from a
      temporary index, HEAD's tree with APaths added and AParts written
      over them, and the real index takes the committed paths as the new
      HEAD has them, so what was left out shows as not staged; during a
      merge, a cherry-pick or a revert AParts go into the real index.
      Outside those operations a commit with coNoOperation, AHead or
      ABranch is made that way with whole files alone too, as git
      commit --only holds to none of them.
      AOptions add a sign-off or skip the hooks. AHead, when given, is
      the commit HEAD was agreed to be at (#0 for an unborn branch, as
      HeadCommit in gittan.commitjob gives it): a commit made through
      the temporary index reads its tree from that commit and takes it
      as the parent it is to have, and with HEAD elsewhere then nothing
      is committed. ABranch, when given, is the branch agreed to (as
      Branch names it, #0 for a detached HEAD): such a commit is made
      only while HEAD names it, asked again once index.lock is held.
      The lock keeps a checkout out until git has written, not a
      rename of the branch or another move of HEAD that takes no index
      lock: git writes to what HEAD names then, so HEAD is read again
      afterwards, and a commit that went elsewhere is said as not made
      as agreed to (False, AId the commit written, '?' when it is not
      found, the index left as it was).

      With ASeen the commit goes through an index of its own too, and
      each of its files is looked at once that index has read the work
      tree: one whose FileFingerprint is not the one given commits
      nothing. The caller's look, the index's read and this look come in
      that order, so a file the same at the first and the last was read
      as the caller saw it, and an edit after the last is not in the
      index; only an edit undone again between the two, to the byte,
      would go in unseen. The renames are held to ASeen too, in the
      status the commit itself reads its paths from: a file git has
      renamed or copied from another path than its Source, or from one
      when it had none, or from none when it had one, commits nothing,
      since the old path goes into the commit with the new one. So are
      the kinds (Kinds): a file taken out of the index and kept on disk
      since holds the same bytes, and would be committed as deleted.
      Not for a commit that takes the whole index, a merge's or the
      like without coNoOperation, which reads no file for itself: that
      is refused with ASeen. }
    function Commit(const AMessage: string; APaths: TStrings; AAmend: boolean;
      out AId: string; const AParts: TGittanCommitParts = nil;
      AOptions: TGittanCommitOptions = []; const AHead: string = '';
      const ABranch: string = ''; const ASeen: TGittanSeenFiles = nil): boolean;
    {** The whole message of HEAD, without its trailing line ends; false
      before the first commit. }
    function HeadMessage(out AMessage: string): boolean;
    {** The paths HEAD changes against its first parent (every path of a
      first commit), a rename as its two paths, in AList, which an amend
      keeps in the commit beside those it adds; false before the first
      commit. }
    function HeadPaths(AList: TStrings): boolean;
    {** The paths that differ between the commits AFrom and ATo, a rename
      as its two paths and a gitlink that moved whatever .gitmodules'
      ignore says, in AList; false when git cannot tell. }
    function PathsBetween(const AFrom, ATo: string; AList: TStrings): boolean;
    {** Whether ARef names a commit in the repository. }
    function HasCommit(const ARef: string): boolean;
    {** Whether ARef can be compared with: a commit, or a range a..b or
      a...b whose sides are commits (one may be empty, git's HEAD).
      A side that starts with a dash is refused, since git would take
      it for an option (--output=file..x writes to file). }
    function IsCompareRef(const ARef: string): boolean;
    {** How long the conflict markers in APath (relative to Root) are:
      its conflict-marker-size attribute (`git check-attr`), 7 when it
      has none or git cannot say. }
    function ConflictMarkerSize(const APath: string): integer;
    {** Whether ARef, a full name such as refs/tags/v1, is a ref of the
      repository, whatever it points at. }
    function HasRef(const ARef: string): boolean;
    {** The full id of the commit ARef names, empty when it names none. }
    function CommitId(const ARef: string): string;
    {** How many commits AFrom..ATo holds (those ATo reaches and AFrom
      does not), -1 when git cannot tell. }
    function CountCommits(const AFrom, ATo: string): integer;
    {** CountCommits without those ABesides reaches either ('' for none):
      what a branch has of its own since AFrom, when the default branch
      has been merged into it or it was started anew from there. }
    function CountCommitsBesides(const AFrom, ATo, ABesides: string): integer;
    {** The name the repository commits under (`git config user.name`,
      the repository's own setting before the global one), empty when
      none is set. }
    function UserName: string;
    {** Fetches every remote, dropping the remote-tracking branches
      whose branch is gone from it (`git fetch --all --prune`). }
    function Fetch: boolean;
    {** When the repository was last fetched, from anywhere: the time
      FETCH_HEAD was written (`rev-parse --git-path`, so a linked
      worktree's own, asked once per open). 0 when it never was. }
    function LastFetch: TDateTime;
    {** Pulls the branch's upstream into it, the way AMode says. False,
      with git's reason in Error, when nothing was pulled; ADiverged is
      then set when the branch and its upstream both have commits the
      other lacks, so a fast-forward alone could not do it and the user
      must choose pmMerge or pmRebase. A merge takes git's message as it
      is, without an editor; a rebase stashes the local changes for the
      time it runs (--autostash). A conflict leaves git merging or
      rebasing, as on the command line. A pull leaves the submodules
      where they are, so afterwards each one that was at its recorded
      commit before and is still checked out there, the pull having
      recorded another, is updated to it, and one the pull added is
      checked out with the submodules in it (`git submodule update
      --init --recursive -- <paths>`); one the user moved, before or
      during the pull, or did not initialize, stays as it was. The ones
      in an updated submodule are taken the same way, level by level
      (FollowSubmodules). When that update fails the pull is still done:
      SubmoduleError says why, and SubmodulePending what is left. So
      they do, with False, for a pull that went through and whose
      autostash came back in conflict: none is updated then. With
      ACheckout (CheckedOut) nothing is pulled when another branch or
      commit is checked out by the time git pull is to run. }
    function Pull(AMode: TGittanPullMode; out ADiverged: boolean;
      const ACheckout: string = ''): boolean;
    {** The pull itself, without the submodules. False with AClashed when
      it went through and what it stashed came back in conflict. }
    function PullOnly(AMode: TGittanPullMode; out ADiverged, AClashed: boolean): boolean;
    {** Updates the submodules of ARel (a submodule's path from the root,
      '' for the repository itself) that were at their recorded commits
      before (AAtRecorded, with the commits in AHashes) and are checked
      out there still, now that another is recorded, and checks out the
      ones not among AKnown, the gitlinks before, with the submodules in
      them; then the same in each one it updated, from what that one held
      before its update. False with FError when an update failed, what
      was not done then in SubmodulePending; ANoteOnly puts all of it
      there. }
    function FollowSubmodules(const ARel: string; AAtRecorded, AHashes, AKnown: TStrings;
      ADepth: integer; ANoteOnly: boolean = False): boolean;
    {** Does what a pull or an earlier ResumeSubmodules left undone
      (APending, its SubmodulePending), with the same care: a submodule
      the user moved meanwhile stays, as does one that another commit is
      recorded for now than the pull's (SubmodulesStale), and so does one
      in it that was not to be updated. False with Error when an update failed, with what is
      left in SubmodulePending. }
    function ResumeSubmodules(const APending: string): boolean;
    {** What is still to do of APending (a SubmodulePending) after an
      UpdateSubmodules(APaths) that went well: the entries of submodules
      that are none of APaths and in none of them, and of its own those
      whose update failed at the commit ('C'), which it did not do again,
      those that are not at the pull's commit, as git was told to leave them
      alone, or that are of another checkout than the one there now. }
    function PendingAfterUpdate(const APending, APaths: string): string;
    {** Why the last Pull could not update the submodules it moved, ''
      when it did or had none to. }
    property SubmoduleError: string read FSubmoduleError;
    {** What the last Pull or ResumeSubmodules was to do and could not,
      for ResumeSubmodules; '' otherwise. PendingSubmodules has the
      paths. }
    property SubmodulePending: string read FSubmodulePending;
    {** The submodules that Pull, ResumeSubmodules or UpdateSubmodules
      came to and git left as they were, since the configuration says so
      (submodule.<name>.update is none, or it is not active): neither
      updated nor failed. Their paths from the root, #0 between them. }
    property SubmodulesSkipped: string read FSubmodulesSkipped;
    {** The ones Pull or ResumeSubmodules did nothing with, as another
      commit than the pull's is recorded for them by now or the user
      checked them out or moved them. }
    property SubmodulesStale: string read FSubmodulesStale;
    {** The ones ResumeSubmodules found checked out at their commit after
      their update had failed there before, as by a hook: what failed is
      not run again, and is the user's to look at. }
    property SubmodulesNotRedone: string read FSubmodulesNotRedone;
    {** Pushes the branch to its upstream (`git push <remote>
      refs/heads/<name>:<branch>`), to its pushRemote or remote.pushDefault when one
      is set, and under its own name when the upstream's differs (unless
      push.default is upstream), or, without an upstream, to a
      branch of the same name on the remote RemoteFor gives, which then
      becomes its upstream (-u). False, with git's reason in Error, when
      nothing was pushed: ARejected is then set when the remote has
      commits the branch lacks, which a pull would bring first. }
    function Push(out ARejected: boolean): boolean;
    {** Pushes the branch over its upstream even when that loses the
      upstream's commits the branch lacks, as after a rebase of pushed
      commits, but only while the upstream is where the last fetch saw
      it (`--force-with-lease`), so commits someone pushed since are not
      lost unseen, and only while the branch once held the upstream's
      tip (`--force-if-includes`), so commits a fetch brought in but
      nothing took in are not lost either. False without an upstream,
      and when git refused: AStale is then set when the remote has moved
      since the last fetch, AUnseen when the upstream has commits that
      were fetched but never in the branch. }
    function ForcePush(out AStale, AUnseen: boolean): boolean;
    {** The branch the last Push or ForcePush was of, the one checked out
      as it began; '' when there was none. }
    property PushedBranch: string read FPushedBranch;
    {** Pushes the local branch ABranch to a branch of the same name on
      ARemote and makes that its upstream (`git push -u`). }
    function PushBranch(const ABranch, ARemote: string): boolean;
    {** Makes the remote-tracking branch AUpstream (origin/main, say)
      the upstream of the local branch ABranch, without pushing (`git
      branch --set-upstream-to`); with AUpstream empty the branch tracks
      nothing any more (`--unset-upstream`). }
    function SetUpstream(const ABranch, AUpstream: string): boolean;
    {** The remotes of the repository (`git remote`), sorted as git
      lists them. }
    function Remotes(AList: TStrings): boolean;
    {** Adds the remote AName with the URL AUrl (`git remote add`),
      fetching nothing. False, with git's reason, when the name is taken
      or no remote's name. }
    function AddRemote(const AName, AUrl: string): boolean;
    {** Renames the remote AOld to ANew (`git remote rename`), its
      remote-tracking branches and the upstreams that name them going
      with it. }
    function RenameRemote(const AOld, ANew: string): boolean;
    {** Removes the remote AName (`git remote remove`), its
      remote-tracking branches with it; the branches that tracked them
      track nothing then. The remote itself is not touched. }
    function RemoveRemote(const AName: string): boolean;
    {** Sets the URL the remote AName fetches from to AUrl and the one it
      pushes to to APushUrl (`git remote set-url`, with --push); with
      APushUrl empty or AUrl it pushes to AUrl, any push URL unset. }
    function SetRemoteUrls(const AName, AUrl, APushUrl: string): boolean;
    {** The remote a push of the current branch goes to: its pushRemote,
      else remote.pushDefault, else its upstream's remote, else the one
      RemoteFor gives; empty when there is none. }
    function PushRemote: string;
    {** Whether the repository has the hook AName (pre-push, say): a file
      of that name in its hooks folder, `core.hooksPath` (husky's
      .husky/_) or .git/hooks. }
    function HasHook(const AName: string): boolean;
    {** Where the hook AName would be: its hooks folder (`git rev-parse
      --git-path hooks`) and the name; empty without a repository. }
    function HookPath(const AName: string): string;
    {** The variables a fetch, pull or push runs with besides Gittan's
      own: ssh in batch mode (`ssh -o BatchMode=yes`), so a key that
      needs its passphrase, or a host not yet known, fails at once with
      ssh's reason instead of waiting for an answer at a terminal nobody
      sees, with a time to connect (RemoteConnectTimeout) and keepalives
      that give up on a server silent for RemoteAliveInterval times
      RemoteAliveCount seconds; no ssh command when the user runs ssh
      their own way (GIT_SSH_COMMAND, GIT_SSH or core.sshCommand). A key
      in the agent still works. Over HTTP, a transfer slower than
      RemoteLowSpeedLimit bytes a second for RemoteLowSpeedTime seconds
      is given up (GIT_HTTP_LOW_SPEED_LIMIT and _TIME), unless the
      environment or the config (http.lowSpeedLimit or lowSpeedTime,
      for any URL) sets either; not for a push (APush), whose server may
      be silent for long and which the user stops instead. }
    function RemoteEnvironment(APush: boolean = False): TStringArray;
    {** Whether AName may name a branch (`git check-ref-format --branch`). }
    function IsBranchName(const AName: string): boolean;
    {** Whether AName may name a tag (`git check-ref-format refs/tags/<name>`). }
    function IsTagName(const AName: string): boolean;
    {** Makes the branch AName at the commit AAt, and switches to it with
      ASwitch (`git switch -c`). False, with git's reason, when the name
      is taken or wrong, or the switch would overwrite local changes;
      the branch is then not made either. }
    function CreateBranch(const AName, AAt: string; ASwitch: boolean): boolean;
    {** Takes the changes of APaths out of the current branch into a new
      one: makes the branch AName at HEAD, commits APaths there with
      AMessage as Commit does (AParts, AOptions, the hooks) and switches
      back to the branch it came from, or the commit of a detached HEAD;
      the other changes of the work tree and the index stay as they
      were, since no file of theirs differs between the two commits.
      AId is the new commit. False, with the reason in Error, when the
      branch could not be made, nothing was committed, or a file of
      ARest is not in the commit to go back to (a new file, a rename),
      which is refused before anything is done; the branch is then gone
      again and HEAD where it was. A commit that failed but was written
      all the same (AId set: it could not be checked, or a merge begun
      meanwhile went into it) stays, with HEAD on AName and Error
      saying so. ARest holds, for each file
      of AParts, the work tree's text without what went into the commit
      (LeaveOutText with AOthers), written to the file once HEAD is
      back. ABack tells whether HEAD is back; when it is not (the switch
      was refused, or a file of ARest could not be read), the commit is made, HEAD is on AName with the work
      tree as it was and Error says why. Not while git is in the middle
      of something, nor before the first commit. }
    function MoveToBranch(const AName, AMessage: string; APaths: TStrings;
      out AId: string; out ABack: boolean; const AParts: TGittanCommitParts = nil;
      const ARest: TGittanCommitParts = nil; AOptions: TGittanCommitOptions = []): boolean;
    {** Renames the local branch AOld to ANew (`git branch -m`), its
      upstream and reflog going with it. }
    function RenameBranch(const AOld, ANew: string): boolean;
    {** Deletes the local branch AName (`git branch -d`), or with AForce
      even when its commits are in no other branch or its upstream
      (`-D`). False, with git's reason, when nothing was deleted;
      ANotMerged is then set when only that stood in the way. }
    function DeleteBranch(const AName: string; AForce: boolean;
      out ANotMerged: boolean): boolean;
    {** The remote-tracking branch the local branch AName tracks, such as
      origin/main; empty when it tracks none. }
    function Upstream(const AName: string): string;
    {** Where Push and ForcePush send the branch AName that has an
      upstream: ARemote, the remote (branch.<name>.pushRemote,
      remote.pushDefault or the upstream's, PushTarget), and ADest, the
      branch there (refs/heads/...). False when the branch has no
      upstream; ARemote is then '', and also when the branch tracks a
      local one and the repository has no remote. }
    function PushDestination(const AName: string; out ARemote, ADest: string): boolean;
    {** PushDestination's remote and branch as one short name, such as
      origin/topic; '' without one. }
    function PushName(const AName: string): string;
    {** Where the branch AName is on a server, as the head of a pull
      request: the branch of ARemote a push of it goes to, else its
      upstream when that has its name. A branch made from origin/main is
      not main. False when it has not been pushed; the two are then where
      a push would put it, ARemote '' when that is not known. }
    function PublishedAs(const AName: string; out ARemote, ABranch: string): boolean;
    {** Splits a remote-tracking branch such as origin/feature/x into the
      remote (origin) and the branch on it (feature/x), by the remotes
      the repository has, so a remote whose name has a slash is found
      too; false when no remote matches. }
    function SplitRemoteRef(const ARef: string; out ARemote, ABranch: string): boolean;
    {** Deletes the branch the remote-tracking branch ARef stands for on
      its remote (`git push <remote> --delete <branch>`), and so the
      remote-tracking branch. Goes to the network. }
    function DeleteRemoteBranch(const ARef: string): boolean;
    {** Tags the commit AAt as AName: an annotated tag with the message
      AMessage, or a lightweight one when it is empty. }
    function CreateTag(const AName, AAt, AMessage: string): boolean;
    {** The tags, newest first (`git for-each-ref refs/tags`, by
      creatordate, those of one second by version, the highest first),
      read by ParseTags. }
    function Tags(out AList: TGittanTags): boolean;
    {** Deletes the tag AName here (`git tag -d`); the remotes keep it. }
    function DeleteTag(const AName: string): boolean;
    {** Pushes the tag AName to ARemote, or every tag with AName empty
      (`git push --tags`). Goes to the network. }
    function PushTag(const ARemote, AName: string): boolean;
    {** Deletes the tag AName on ARemote (`git push <remote> --delete
      refs/tags/<name>`), leaving the local one. Goes to the network. }
    function DeleteRemoteTag(const ARemote, AName: string): boolean;
    {** Initializes and checks out the submodules at the commits the
      repository records, theirs too (`git submodule update --init
      --recursive`), or the one at APath alone (several with #0 between
      them); what a submodule lacks is fetched. Goes to the network.
      With ARecorded (RecordedGitlinks) none is updated once the index
      records others than when that was read: the question before it was
      of those. }
    function UpdateSubmodules(const APath: string; const ARecorded: string = ''): boolean;
    {** The commits the index records for the submodules, as a text to
      compare; '' when it cannot be read or has none. }
    function RecordedGitlinks: string;
    {** Copies the URLs .gitmodules gives into the config and into the
      submodules' own remotes (`git submodule sync --recursive`), for
      every submodule or the one at APath alone. }
    function SyncSubmodules(const APath: string): boolean;
    {** Clones AUrl into APath (relative to the root, "/" separators) as
      a new submodule following the branch ABranch (the remote's
      default with ABranch empty), and stages it with .gitmodules (`git
      submodule add`). False, with git's reason, when the path is taken
      or the clone failed; git then leaves nothing behind. Goes to the
      network. }
    function AddSubmodule(const AUrl, APath, ABranch: string): boolean;
    {** The newest ALimit lines of HEAD's reflog, newest first (`git log
      -g`, read by ParseReflog), those whose commit no ref and not HEAD
      reaches marked Lost (`git rev-list <commits> --not --all`). An
      unborn HEAD has none. }
    function Reflog(out AList: TGittanReflog; ALimit: integer = 1000): boolean;
    {** Where the bisect in progress stands: the marks from `git
      for-each-ref refs/bisect` (read by ParseBisectRefs), the commits
      left from `git rev-list <bad> --not <good>...`. False when git
      failed. }
    function BisectState(out AState: TGittanBisect): boolean;
    {** Starts a bisect (`git bisect start`), with ABad marked bad and
      AGood good when they are given; with both git checks out the
      first commit to test. }
    function BisectStart(const ABad, AGood: string): boolean;
    {** Marks the commit ACommit (HEAD, the one checked out to test, or
      another) as AMark (`git bisect good|bad|skip`); git then checks
      out the next commit to test, or names the first bad one. The mark
      counts as made when only skipped commits are left to test, which
      git ends with 2. }
    function BisectMark(const ACommit: string; AMark: TGittanBisectMark): boolean;
    {** Ends the bisect (`git bisect reset`): HEAD goes back to the
      branch or commit it was on when the bisect started. }
    function BisectEnd: boolean;
    {** Whether the commit AAncestor is in the history of ADescendant. }
    function IsAncestor(const AAncestor, ADescendant: string): boolean;
    {** Merges ARef (a branch, tag or commit) into the branch HEAD is on,
      with git's message (`git merge --no-edit`), the way AWay says.
      False when nothing was merged; AConflicts is then set when git
      stopped merging with conflicts to resolve, which the Commit
      section carries on. A squash leaves the changes staged and the
      message in SQUASH_MSG (SquashPending, MergeMessage). }
    function MergeRef(const ARef: string; out AConflicts: boolean;
      AWay: TGittanMergeWay = mwMerge): boolean;
    {** What merging ARef into HEAD would bring: ACount commits HEAD
      lacks (0 when it has them all), and AFastForward when HEAD has no
      commits of its own since they parted, so the branch can move
      forward to ARef with no merge commit. }
    function CommitsToMerge(const ARef: string; out ACount: integer;
      out AFastForward: boolean): boolean;
    {** Moves the branch HEAD is on forward to ARef with no merge commit
      (`git merge --ff-only --autostash`, so local changes are stashed and
      put back). False when git refused, as it does when the branch has
      commits ARef lacks; AConflicts is then set when the changes could
      not be put back cleanly. }
    function FastForward(const ARef: string; out AConflicts: boolean): boolean;
    {** Replays the commits the branch HEAD is on made since it left AOnto
      (a branch, tag or commit) on top of AOnto (`git rebase --autostash`,
      so local changes are stashed and put back). False when git refused;
      AConflicts is then set when the rebase stopped with conflicts to
      resolve, which the Commit section carries on. }
    function RebaseOnto(const AOnto: string; out AConflicts: boolean): boolean;
    {** The commits a rebase onto AOnto would replay, oldest first as
      git applies them, as steps for RebaseInteractive, each a pick with
      its own message, Pushed set for those on the branch's upstream.
      AMerges is set when one of them is a merge commit, which a rebase
      of this kind flattens. False when AOnto is unknown. }
    function RebaseSteps(const AOnto: string; out ASteps: TGittanRebaseSteps;
      out AMerges: boolean): boolean;
    {** Replays ASteps onto AOnto as `git rebase -i` does, the todo list
      BuildRebaseTodo makes handed over through GIT_SEQUENCE_EDITOR (a
      cp of a file in RebaseFilesFolder, inside the git directory), with
      the message files beside it, local changes stashed and put back
      (--autostash) and a commit that comes out empty kept (--empty=keep),
      so an exec line amends the commit it was written for. True when
      the rebase went through. False when it stopped: AConflicts with
      conflicts to resolve, AStopped at an edit, or at an exec line
      that failed, with git's words in Error and the commit in
      RebaseStoppedAt; the Commit section carries both on. False with
      neither when git refused. }
    function RebaseInteractive(const AOnto: string; const ASteps: TGittanRebaseSteps;
      out AConflicts, AStopped: boolean): boolean;
    {** The id of the commit an interactive rebase stopped at to edit,
      empty when it stopped for another reason (conflicts, a failed
      exec line) or there is no rebase. }
    function RebaseStoppedAt: string;
    {** What a rebase onto AOnto would replay: ACount commits, of which
      APushed are already on the branch's upstream, so the next push
      after rewriting them must be forced. False when AOnto is unknown. }
    function CommitsToRebase(const AOnto: string; out ACount, APushed: integer): boolean;
    {** Applies the changes of the commit AHash on top of HEAD as a new
      commit (`git cherry-pick`); AConflicts as for MergeRef. }
    function CherryPick(const AHash: string; out AConflicts: boolean): boolean;
    {** Makes a commit that undoes AHash (`git revert --no-edit`);
      AConflicts as for MergeRef. }
    function RevertCommit(const AHash: string; out AConflicts: boolean): boolean;
    {** Moves the branch HEAD is on (or HEAD itself when detached) to the
      commit AHash, keeping what AMode says (`git reset`). }
    function Reset(const AHash: string; AMode: TGittanResetMode): boolean;
    {** What Clean with AKind would remove, as `git clean -n -d` lists it
      (read by ParseCleanPreview): paths from the root, a folder whose
      every file goes as one path ending in a slash. A repository nested
      in the work tree is never listed. }
    function CleanPreview(AKind: TGittanCleanKind; APaths: TStrings): boolean;
    {** Deletes APaths, a choice from CleanPreview with the same AKind,
      from disk (`git clean -f -d`, folders with what they hold). Only
      what that preview would list goes, so a file that became tracked
      meanwhile stays. Nothing is kept to bring them back. }
    function Clean(AKind: TGittanCleanKind; APaths: TStrings): boolean;
    {** What the folder AFolder (a path from the root, '' for the root)
      holds in the commit ACommit (`git ls-tree -l -z`, read by
      ParseTreeEntries): folders first, then the rest, each by name. }
    function TreeEntries(const ACommit, AFolder: string;
      out AList: TGittanTreeEntries): boolean;
    {** The commits a patch series from AOlder to ANewer takes, oldest
      first (`git log --no-merges --reverse`): ANewer alone when AOlder
      is empty, else every commit from AOlder, which must be in ANewer's
      history, to ANewer, both included. git leaves merge commits out of
      a series, so they are not listed. }
    function PatchCommits(const AOlder, ANewer: string;
      out ACommits: TGittanPatchCommits): boolean;
    {** Writes the series PatchCommits lists into the folder AFolder, a
      file per commit numbered from 0001 (`git format-patch`), a file of
      the same name there overwritten; with ACoverLetter first a
      0000-cover-letter.patch to fill in. AFiles gets the files written,
      with their full paths, in order. }
    function FormatPatches(const AOlder, ANewer, AFolder: string; ACoverLetter: boolean;
      AFiles: TStrings): boolean;
    {** Applies the patch files AFiles in their order. With ACommit each
      becomes a commit with the author, date and message it carries (`git
      am --3way`, so every file must be a mail as format-patch writes
      them): one that does not apply stops the am, which the Commit
      section then carries on (Operation 'applying patches'), with
      AConflicts set when it stopped with conflicts. Without, the changes
      go into the work tree alone (`git apply`, a file at a time, each
      whole or not at all), with a three-way merge that leaves conflicts
      (AConflicts) when one does not apply as it is; the first that fails
      stops the rest. AApplied counts the patches that went in. }
    function ApplyPatches(AFiles: TStrings; ACommit: boolean; out AConflicts: boolean;
      out AApplied: integer): boolean;
    {** Resolves the conflict in APath by taking one side whole, as
      `git checkout --ours` or `--theirs` and `git add` do; when that
      side deleted the file it goes (`git rm`). }
    function ResolveConflict(const APath: string; ASide: TGittanConflictSide): boolean;
    {** Marks APath resolved as it is in the work tree (`git add`), or
      deleted when it is gone from there (`git rm`). }
    function MarkResolved(const APath: string): boolean;
    {** Puts APath back in conflict after MarkResolved or `git add`: the
      base, ours and theirs return to the index from what git kept of
      them when it was resolved (`git update-index --unresolve`), the
      work tree as it is. False when git kept nothing to bring back. }
    function Unresolve(const APath: string): boolean;
    {** Goes on with what git is in the middle of (Operation), once the
      conflicts are resolved: the tracked files' changes are staged
      first (`git add -u`), since they are what the stopped commit
      takes, then `git <merge|rebase|cherry-pick|revert|am> --continue`
      runs without an editor, keeping git's message. Refused while a
      file is still in conflict. A rebase may stop
      again at a later commit, which leaves it rebasing with new
      conflicts and is no failure. }
    function ContinueOperation: boolean;
    {** The tracked files changed in the work tree besides the conflicts
      resolved at this stop (the paths git keeps resolve-undo stages
      for), which ContinueOperation's `add -u` would take into the
      commit too, sorted. None at a stop without conflicts, such as an
      edit stop of an interactive rebase, where the changes are what
      the commit is stopped for. }
    function ContinueExtras: TStringArray;
    {** Leaves out the commit a rebase, cherry-pick, revert or am
      stopped at (`--skip`) and goes on with the rest. }
    function SkipOperation: boolean;
    {** Gives up what git is in the middle of (`--abort`): the branch and
      the work tree go back to how they were before it started. A
      squash merge not yet committed (SquashPending), stopped on
      conflicts or not, is given up too (`reset --merge`). }
    function AbortOperation: boolean;
    {** Forgets what git is in the middle of (`--quit`): HEAD, the index
      and the work tree stay as they are, git just stops rebasing (or
      cherry-picking, reverting, applying patches). For a rebase left
      behind by a checkout to another branch, where --abort would check
      the rebased branch out again. Not for a merge. }
    function QuitOperation: boolean;
    {** The message git prepared for the merge, cherry-pick or revert in
      progress (MERGE_MSG in the git directory), or for a squash merge
      staged and not yet committed (SQUASH_MSG), its comment lines left
      out; empty when there is none. }
    function MergeMessage: string;
    {** Whether a squash merge is staged and not yet committed: git
      left SQUASH_MSG in the git directory, which the next commit
      takes away, git is in the middle of nothing else, and the index
      holds something to commit. The file alone does not say so: it
      stays when the staged changes are stashed or discarded one by
      one, and is not gone by from then on, so that changes staged
      later are not taken for the squash. Runs git when the file is there. }
    function SquashPending: boolean;
    {** The e-mail the repository commits under (`git config
      user.email`), empty when none is set. }
    function UserEmail: string;
    {** The authors of the last AMax commits as "Name <e-mail>", each
      once, the latest first; for the co-authors to pick from. }
    function RecentAuthors(AMax: integer = 500): TStringArray;
    {** Sets the name and e-mail commits are made under: in the user's
      global git config with AGlobal, else in the repository's own. With
      AGlobal the repository's own are unset, since they would go
      before the global ones. }
    function SetIdentity(const AName, AEmail: string; AGlobal: boolean): boolean;
    {** Whether the repository sets a name or an e-mail of its own
      (`git config --local`), which go before the global ones. }
    function HasLocalIdentity: boolean;
    {** Whether commits in the repository are signed off, as Gittan keeps
      it in the repository's own config (`gittan.signOff`), so it holds
      for that repository and its worktrees alone; ADefault (what
      .gittan/repo.toml says) while the key is not set. }
    function SignOff(ADefault: boolean = False): boolean;
    {** Keeps ASignOff for SignOff: the key is unset when it is ADefault,
      else set to true or false. }
    function SetSignOff(ASignOff: boolean; ADefault: boolean = False): boolean;
    {** The message commit.template names (a path from the root when
      relative, ~ expanded), or AFallback (a path from the root, what
      .gittan/repo.toml names) when git config names none, without its
      comment lines, which git takes out only when it opens an editor,
      and without the blank lines at its end; '' without one or when it
      cannot be read. }
    function CommitTemplate(const AFallback: string = ''): string;
    {** Tells git how the repository pulls a branch that has diverged, in
      its own config, so Pull(pmAuto) asks no more: ARebase sets
      pull.rebase true, else pull.rebase false with pull.ff true (a
      global pull.ff=only would refuse the merge). }
    function SetPullMode(ARebase: boolean): boolean;
    {** The remote whose URL holds ARepoPath ("owner/repo", compared
      without regard to case), else origin, else the first remote, else
      empty. }
    function RemoteFor(const ARepoPath: string): string;
    {** Whether a remote's URL holds ARepoPath ("owner/repo", compared
      without regard to case) as its path: followed by nothing, ".git"
      or a slash. }
    function HasRemoteFor(const ARepoPath: string): boolean;
    {** Fetches pull request ANumber of ARemote, which serves its head at
      APullRef (the forge's PullRef: refs/pull/N/head on GitHub), into
      refs/gittan/pr/N, the name given in AHeadRef, and its base, the
      branch ABase, along with it. ABaseRef is what to compare with: the
      base's remote-tracking branch, which is current then, or
      refs/gittan/pr/N-base where the remote's branches are not all
      followed, as in a clone of a single branch.
      Nothing in the work tree or the branches changes. With no ARemote
      or APullRef nothing runs and Error says which was missing. }
    function FetchPullRequest(const ARemote: string; ANumber: integer;
      const APullRef, ABase: string; out AHeadRef, ABaseRef: string): boolean;
    {** Fetches AOid, the commit the user reviewed of pull request
      ANumber, from ARemote when it is not here, and keeps it at
      refs/gittan/pr/N-reviewed: after a force push no other ref leads to
      it. False when the remote no longer has it. }
    function FetchReviewed(const ARemote: string; ANumber: integer;
      const AOid: string): boolean;
    {** What a pull request into ABaseRef gained from AReviewed, the
      commit reviewed, to AHead, in ARange (a..b), without what only came
      from the base branch. While the branch still leaves the base where
      it did, that is the one commit against the other, rewritten or not.
      After a rebase or a merge of the base, the reviewed changes are
      first merged in memory with the base the head stands on
      (`merge-tree --write-tree`), and that is what the head is compared
      with; the files where the two did not fit are in AConflicts, with
      the conflict's markers on the old side. ARange names both commits
      by their ids, so it stands when AHead, a ref, moves. Cancel ends
      it, as it does a fetch; psFailed then, and when git failed, with
      its reason in Error. A base that was rewritten is known by the
      reflog of ABaseRef; ABaseMoved says that the forge tells of one
      changed or rewritten since the review, and then the answer is
      psWithBase where the reflog does not have the base of before. }
    function PullSince(const ABaseRef, AHead, AReviewed: string; out ARange: string;
      out AConflicts: TStringArray; ABaseMoved: boolean = False): TGittanPullSince;
    {** Records the work tree as it is now, untracked files included, in
      a commit of its own (parent HEAD when there is one, no branch points
      at it), and returns its id: a Base to compare against later, with
      WholeTree set, to see what changed since. The repository's own
      index is left alone: the tree is built through a temporary copy.
      The commit is reachable from nothing, so git prunes it with the
      other loose objects two weeks or more after it was made. }
    function TakeSnapshot(out AId: string): boolean;
    {** Changed files as "XY path" entries in the shape of `git status
      --porcelain`, untracked files included, one per file: a rename is
      listed under its new path alone. Paths are plain UTF-8 with "/"
      separators, never quoted. Returns false when git failed.
      ASources, when given, gets the old path of each rename or copy git
      status lists, as "<new path>"#0"<old path>". }
    function ChangedFiles(AList: TStrings; ASources: TStrings = nil): boolean;
    {** Paths of the changed files from ChangedFiles, relative to Root.
      Each Objects entry holds the file's TGittanChangeKind as
      TObject(PtrUInt(Ord(Kind))), with flagStaged and flagUnstaged added
      from the two status columns. Returns false when git failed.
      ASources as ChangedFiles gives it. }
    function ChangedPaths(AList: TStrings; ASources: TStrings = nil): boolean;
    {** The changed files of ChangedPaths with their added and deleted line
      counts from `git diff --numstat`. A file git does not know yet has
      every line counted as added. Returns false when git failed. }
    function ChangeStats(out AStats: TGittanFileStats): boolean;
    {** Everything the views read about the repository, gathered in one
      pass: the changed files, the branch, the default branch, the merge
      base with it, the ahead/behind counts, and the operation in progress
      with the branch a rebase rebases. Runs only git, no LCL, so it can
      be called from a watcher thread and the result handed to the main
      thread. ASnap.Ok is false, with ASnap.Error set, when the changed
      files could not be read; the rest is filled in as far as git
      answered. Returns ASnap.Ok. }
    function Snapshot(out ASnap: TGittanRepoSnapshot): boolean;
    {** Where the branches are, for Undo (gittan.undo): HEAD's branch and
      commit, every local branch's tip and the newest entry of HEAD's
      reflog. False when the branches could not be read. }
    function ReadRefState(out AState: TGittanRefState): boolean;
    {** Runs ASteps (from PlanRefChange) in turn, stopping at the first
      that fails, whose message Error then holds. }
    function RunSteps(const ASteps: TGittanGitSteps): boolean;
    {** The current branch, the short commit id when HEAD is detached, or
      empty when nothing is open. }
    function Branch: string;
    {** The same, with ADetached true when HEAD is on no branch. }
    function Branch(out ADetached: boolean): string;
    {** What is checked out, as TGittanRemoteJob.Checkout has it: the
      branch, or #1 and the commit for none. }
    function CheckedOut: string;
    {** The remote-tracking branch the repository was cloned from, such as
      origin/main: what the remote's HEAD points at, else main or master
      on the remote RemoteFor gives, else empty. }
    function DefaultBranch: string;
    {** How many commits of ADefault (DefaultBranch, as of the last
      fetch) HEAD lacks, for the branch ABranch HEAD is on: what a
      rebase onto it or a merge of it would bring in. 0 when ADefault
      is ABranch's upstream or ABranch's own name on the remote (the
      sync line counts that, and a pull brings it in), or when git
      cannot tell. }
    function BehindDefault(const ABranch, ADefault: string): integer;
    {** How many files a merge of ARef into AHead (HEAD unless given)
      would leave conflicted, their paths in APaths, by a merge in memory
      that touches neither the work tree nor the index (`merge-tree
      --write-tree`): 0 when it merges cleanly, -1 when git cannot tell,
      as before 2.38 (GitHasMergeTree). Only commits count, not the
      changes in the work tree. }
    function MergeConflicts(const ARef: string; out APaths: TStringArray;
      const AHead: string = 'HEAD'): integer;
    {** Whether the tip of the local branch ABranch's upstream is reached
      from one of the branch's newest reflog entries, as push
      --force-if-includes asks: the upstream holds nothing the branch
      never had, so a branch that has moved away from it was rewritten
      here, and no one else pushed to it since the last fetch. False
      without an upstream or a reflog. }
    function UpstreamInReflog(const ABranch: string): boolean;
    {** How many commits HEAD reaches that no remote-tracking branch
      does (as of the last fetch): what a push of a branch new on the
      remote would bring there. -1 when git cannot tell. }
    function NotOnRemotes: integer;
    {** The merge base of ARef and HEAD, the commit the branch left ARef
      at; false when either is unknown or they share no history. }
    function MergeBase(const ARef: string; out AHash: string): boolean;
    {** How many commits the branch is ahead of and behind its upstream;
      false when it has none. }
    function AheadBehind(out AAhead, ABehind: integer): boolean;
    {** The commits the branch is ahead of its upstream (not pushed yet)
      with AAhead, else those it is behind (not pulled yet), newest
      first, at most AMax of them; false when it has no upstream. }
    function SyncCommits(AAhead: boolean; out ACommits: TGittanCommitLines;
      AMax: integer = 100): boolean;
    {** The newest AMax commits of HEAD, newest first, those not pushed
      to the upstream marked; false before the first commit. }
    function RecentCommits(out ACommits: TGittanCommitLines;
      AMax: integer = 10): boolean;
    {** The newest AMax commits of every local and remote branch (but
      those GraphHidden names, or GraphOnly's alone), every tag and HEAD,
      in topological order, newest first, with their
      parents and refs, those not pushed and not pulled marked, laid out
      with LayoutGraph; false before the first commit. }
    function GraphCommits(out ACommits: TGittanGraphCommits;
      AMax: integer = 500; AFirstParent: boolean = False;
      ANoMerges: boolean = False): boolean;
    {** The branches the graph leaves out, by full ref name (refs/heads/
      or refs/remotes/), kept in the repository's own config, one
      gittan.graphHide value each. GraphCommits leaves them out but for
      the branch HEAD is on, and their chips with them. }
    function GraphHidden: TStringArray;
    {** The one branch the graph shows alone (gittan.graphOnly), by full
      ref name; '' for every branch. GraphCommits shows them all when it
      is gone. }
    function GraphOnly: string;
    {** Sets the branches GraphHidden gives; an empty list removes the
      key. }
    function SetGraphHidden(const ARefs: TStringArray): boolean;
    {** Sets the branch GraphOnly gives; '' removes the key. }
    function SetGraphOnly(const ARef: string): boolean;
    {** Writes the files of ARef as an archive at AFile, in the format
      the file's extension names (.zip, .tar, .tar.gz, .tgz), every path
      under the folder APrefix when it is given ("name/"). }
    function Archive(const ARef, AFile, APrefix: string): boolean;
    {** Sets the note of commit AHash to AText (git notes), replacing
      any; an empty text removes it. }
    function SetNote(const AHash, AText: string): boolean;
    {** Writes the issue tracker into the repository's config (bugtraq.url
      and bugtraq.logregex, see gittan.issuelinks); an empty value
      removes its key, and sets it empty when the global config still
      has it (SetEmptyConfigKey). }
    function SetIssueTracker(const ATracker: TGittanIssueTracker): boolean;
    {** The commit ARef names as GraphCommits gives it (no lanes): for the
      commit menu of a commit shown outside the graph. False when git
      knows no such commit. }
    function GraphCommit(const ARef: string; out ACommit: TGittanGraphCommit): boolean;
    {** The ids of the commits of every local and remote branch, every
      tag and HEAD that touched APath, a file or a folder relative to
      Root, newest first, at most AMax; a file is followed through its
      renames. False when git failed, as before the first commit. }
    function PathCommits(const APath: string; AHashes: TStrings;
      AMax: integer = 50000): boolean;
    {** The git directory of the work tree (a linked work tree has one of
      its own), empty when nothing is open. }
    function GitDir: string;
    function StoppedAt(const ACommand: string): string;
    {** The folder a linked worktree's git directory shares with the
      main one (its commondir file), else the git directory itself;
      empty when nothing is open. }
    function CommonDir: string;
    {** What git is in the middle of: "merging", "rebasing",
      "cherry-picking", "reverting" or "bisecting", from the files it
      leaves in the git directory meanwhile; empty when nothing. }
    function Operation: string;
    {** Takes the repository's index.lock, as every git that writes the
      index does, again for a second or two while another git holds it:
      until UnlockIndex no other git writes the index, so none checks
      out another branch or begins a merge, cherry-pick, revert or
      rebase, each of which writes it first. An index that is a
      symbolic link is locked where git locks it, beside the file the
      link leads to. The index is copied to LockedIndex, where
      RunLocked has git make the new one. False, with Error, when it
      could not be taken. }
    function LockIndex: boolean;
    {** Runs git with LockedIndex for its index, while LockIndex holds
      the real one's lock. }
    function RunLocked(const AArgs: array of string; out AOutput: string): boolean;
    {** Gives index.lock back: with AWrite LockedIndex becomes the
      index, put in its place in one rename, else the index stays as it
      was. False, with Error, when the new one could not be put there
      (the old one is left then), and when index.lock could not be
      removed, which LockLeft then names: no git writes the index
      until that file is deleted. IndexWritten tells the two apart.
      Nothing when no lock is held. }
    function UnlockIndex(AWrite: boolean): boolean;
    {** The index.lock the last UnlockIndex could not remove; '' when it
      removed it, which it takes as done only once the system says no
      file is at that path. }
    property LockLeft: string read FLockLeft;
    {** Whether the last UnlockIndex that gave a lock back put the new
      index in place (AWrite, and the write went through), also when it
      could not remove the lock afterwards. }
    property IndexWritten: boolean read FIndexWritten;
    {** The copy of the index git works on while LockIndex holds the
      lock; '' when none is held. }
    property LockedIndex: string read FLockedIndex;
    {** The branch a rebase in progress is rebasing, which HEAD, detached
      meanwhile, no longer names; empty when there is no rebase. }
    function RebaseBranch: string;
    {** How far a rebase in progress has come: APos of ATotal commits
      replayed so far, from the counters git keeps beside its todo list
      (msgnum and end for rebase-merge, next and last for rebase-apply).
      False, with both 0, when there is no rebase or git has not
      written them yet. }
    function OperationProgress(out APos, ATotal: integer): boolean;
    {** Whether Base is a range "A..B" or "A...B": the right side of
      every diff is then the commit B instead of the work tree. }
    function IsRange: boolean;
    {** Every file of the work tree git knows or would add: the tracked
      files and the untracked ones that are not ignored, as paths
      relative to Root with "/" separators. Returns false when git
      failed. }
    function Files(AList: TStrings): boolean;
    {** The files git tracks, as paths relative to Root with "/",
      sorted (the list is a TStringList, set sorted and case
      sensitive, so Find works on it). Returns false when git failed. }
    function TrackedFiles(AList: TStringList): boolean;
    {** The newest tag reachable from HEAD (git describe --tags
      --abbrev=0); false with '' when there is none. }
    function NearestTag(out AName: string): boolean;
    {** Runs `git grep` for the words AWords, whole words only, over the
      files Files lists (the untracked ones too), binary files left out,
      ignoring case when AIgnoreCase. AOutput is what `-z -n` prints: the
      path, the row and the text of every matching row, NUL separated,
      one row per line (see ParseGrep in gittan.callers). No match is not
      a failure: the output is empty then. Returns false when git
      failed. }
    function Grep(AWords: TStrings; AIgnoreCase: boolean; out AOutput: string): boolean;
    {** The change kind of a "XY" status from `git status --porcelain`. }
    class function ChangeKind(const AStatus: string): TGittanChangeKind;
    {** flagStaged and flagUnstaged for a "XY" status: X is the index
      column, Y the work tree column; an untracked or ignored file has
      neither flag, and neither has an unmerged one, whose columns name
      the two sides of the conflict, not the index and the work tree. }
    class function StageFlags(const AStatus: string): integer;
    {** One changed file as the lines of a unified diff against HEAD with the
      whole file as context: every line starts with ' ', '+' or '-'. A file
      git does not know yet is returned as all added lines; a binary file
      gives no lines. The last line of a side that ends without a newline
      has NoNewlineMark as its object. Returns false when git failed. }
    function FileChanges(const APath: string; ALines: TStrings): boolean;
    {** A file git calls binary as the lines of a diff, as FileChanges
      gives them, when its sides are text after all: UTF-16 or UTF-32
      (DecodeWideText), shown as UTF-8, with a side that has no NUL in
      it taken as UTF-8 (a file converted from UTF-16), or with APlain
      every side as UTF-8 whatever it holds (text with stray NULs). The
      control characters are shown as their pictures (ControlPictures),
      so no NUL reaches the editor. AEncoding names the encoding, "A →
      B" when the sides differ in it, and is "UTF-8" with APlain. False
      when a side is no such text, is larger than MaxDecodedBytes or a
      symbolic link, or is in Git LFS and not downloaded, or git failed. }
    function DecodedChanges(const APath: string; APlain: boolean; ALines: TStrings;
      out AEncoding: string): boolean;
    {** The two commits a diff of a file is between: ALeft is Base (HEAD
      by default), ARight the right commit of a range, or empty for the
      work tree. For a three-dot range A...B ALeft is the merge base of
      A and B, which is what git diffs B against (A itself when git
      finds none). }
    procedure DiffSides(out ALeft, ARight: string);
    {** The bytes of APath as it is in the commit ARef (`git cat-file
      blob`, no filter applied), or in the work tree when ARef is empty.
      A Git LFS pointer gives the file it stands for when the local
      store has it (LfsObjectFile), else the pointer itself; one of
      more than AMaxBytes there is not read. Returns false for that, and
      when the version has no such file. }
    function FileBlob(const APath, ARef: string; out AData: RawByteString;
      AMaxBytes: int64 = High(int64)): boolean;
    {** The size in bytes of APath in the commit ARef (`git cat-file -s`),
      or in the work tree when ARef is empty, without reading it; for a
      Git LFS pointer the size it gives. Returns false when the version
      has no such file. }
    function FileSize(const APath, ARef: string; out ASize: int64): boolean; overload;
    {** FileSize, and in ALfsMissing whether the version is a Git LFS
      pointer whose object the local store lacks (LfsMissing), from one
      read of the pointer. }
    function FileSize(const APath, ARef: string; out ASize: int64;
      out ALfsMissing: boolean): boolean; overload;
    {** Where Git LFS keeps the object AOid (an oid of ParseLfsPointer):
      lfs/objects/<2>/<2>/<oid> in the common git directory, which a
      linked worktree names in its commondir file, or under lfs.storage
      when that is set; the folder is found once per open. The file need
      not exist. }
    function LfsObjectFile(const AOid: string): string;
    {** Whether APath in the commit ARef, or in the work tree when ARef is
      empty, is a Git LFS pointer whose object the local store lacks. }
    function LfsMissing(const APath, ARef: string): boolean;
    {** Downloads the Git LFS object of APath as it is in each of ARefs
      (commits; an empty one for the work tree, whose pointer is then
      replaced by the file) from the remote a push goes to, through
      `git lfs fetch` and `git lfs checkout`. False, with the reason in
      Error, when git-lfs is not installed, there is no remote or it
      failed. }
    function LfsDownload(const APath: string; const ARefs: array of string): boolean;
    {** Where the repository stands with Git LFS. False when git failed. }
    function LfsState(out AState: TGittanLfsState): boolean;
    {** Downloads every Git LFS file of HEAD and puts them in place of
      their pointers in the work tree (`git lfs pull`), from the default
      remote. False, with the reason in Error, as for LfsDownload. }
    function LfsPull: boolean;
    {** Sets Git LFS up for the user (`git lfs install`: the filter in
      the global config, the hooks in this repository) and puts the
      files of the work tree in place of their pointers from what the
      store has. }
    function LfsInstall: boolean;
    {** Locks APath on the LFS server for the user (`git lfs lock`), so
      no one else pushes a change to it. False, with the reason in
      Error, when git-lfs is not installed or the server said no (held
      by someone else, say). }
    function LfsLock(const APath: string): boolean;
    {** Gives up the lock on APath (`git lfs unlock`); AForce also takes
      another user's lock away, and one on a file with changes not
      committed. False, with the reason in Error. }
    function LfsUnlock(const APath: string; AForce: boolean): boolean;
    {** The output of `git blame --porcelain` for APath as it is in the
      commit ARef, or in the work tree when ARef is empty, with
      IgnoreWhitespace passed on as -w. Returns false when git failed: a
      file it does not know, or one ARef lacks. }
    function Blame(const APath, ARef: string; out AOutput: string): boolean;
    {** The output of `git log` for the commits that changed the lines
      AFrom..ATo of APath, as they are in the commit ARef (HEAD when
      empty), newest first and at most AMax of them, each with its diff
      of those lines (`git log -L`). With AFrom 0 the whole file is
      followed instead (`git log -p`). Every commit starts with a line
      of #1, the hash, the author, the author time and the summary
      separated by #31 (see TGittanHistory.Parse). IgnoreWhitespace is
      passed on as -w. Returns false when git failed: a file it does not
      know, or a range past the end of the file in ARef. }
    function LineHistory(const APath, ARef: string; AFrom, ATo, AMax: integer;
      out AOutput: string): boolean;
    {** The history of APath up to ARef (HEAD when empty) for the
      time-lapse: in ALog every commit along the first parents that
      changed it, newest first, followed through renames, each with its
      diff without context lines and formatted as LineHistory's (see
      TGittanHistory.Parse); a merge counts with its diff from the first
      parent; the newest AMax of them. AText is the file as ARef has it,
      as stored. Returns false when git failed, as for a file ARef does
      not have. }
    function FileTimeline(const APath, ARef: string; AMax: integer;
      out ALog, AText: string): boolean;
    {** A Base that shows what the commit AHash changed: the range from
      its parent, or from the empty tree for a commit without one. }
    function CommitRange(const AHash: string): string;
    {** The commit AHash as a line (its id, short id, author, commit time
      and subject; Unpushed is not set) and ABody, the rest of its
      message without the blank line after the subject, trimmed; false
      when git does not know it. }
    function CommitDetails(const AHash: string; out ACommit: TGittanCommitLine;
      out ABody: string): boolean;
    {** Brings the index's record of the files' times and sizes up to
      date (`git status` with optional locks), so a status after it need
      not read files touched but not changed again; every other git
      Gittan runs takes no optional lock and never does it. index.lock
      is held for the write alone. False with nothing run while it is
      there, another git at work. }
    function RefreshIndex: boolean;
    {** A text that changes whenever the branch, the set of changed files
      or the content of a changed file changes: the branch, the commit ids
      of HEAD and Base, the status of every changed file, the size and
      modification time of the repository's config, and the size,
      modification time and content hash of every changed file on disk.
      Empty when nothing is open or git failed. Meant for polling: two
      equal fingerprints mean there is nothing new to show. A file is
      hashed only while its time is within FreshSeconds of now (git's
      racy window: a write in the same second as the last one leaves time
      and size alike) and it is under HashMax bytes; an older one keeps
      the hash it had at that time and size, or has none, since a write
      after it gives a newer time. A 512 MB file not tracked made every
      poll take 1.7 s. }
    function Fingerprint: string;
    {** Work tree root, empty when nothing is open. }
    property Root: string read FRoot;
    {** Message from the last git call that failed. A call that succeeds
      leaves it as it was (a call may fail on the way to its answer and
      still give one), so it says why only right after a call that
      returned false. }
    property Error: string read FError;
    {** After a Commit that returned true: why the index could not be
      brought up to the new commit (index.lock held by another git), so
      the files committed show as changed, or was left as it was since
      another branch or commit was checked out meanwhile; '' when it
      was brought up. }
    property CommitNote: string read FCommitNote;
    {** The commit the work tree is compared against: a branch, tag or
      commit id, or empty for HEAD. A range "A..B" compares the commits A
      and B instead, "A...B" the commit B against its merge base with A
      (the changes of a branch since it left A), as git diff reads them;
      an end left out is HEAD. }
    property Base: string read FBase write FBase;
    {** Compare every file of the work tree against Base, the untracked
      ones too: a diff only lists the files of the index, so one is run
      through a temporary index with every file added. An untracked file
      Base holds unchanged is then not a change, one it lacks is added,
      not untracked; the stage flags are off as against any base. Made
      for a snapshot from TakeSnapshot, which holds the untracked files;
      no effect against HEAD or in a range. }
    property WholeTree: boolean read FWholeTree write SetWholeTree;
    {** Leave out changes in whitespace: every diff is run with -w, so a
      line that only changed its spacing counts as unchanged, and a file
      with no other change has no changes. }
    property IgnoreWhitespace: boolean read FIgnoreWhitespace write FIgnoreWhitespace;
    {** Gets what a fetch, pull or push writes as it runs: git's progress
      and the output of the hooks it runs. Called in the caller's
      thread. }
    property OnOutput: TGittanOutputEvent read FOnOutput write FOnOutput;
    {** Asked as a fetch runs (Fetch, FetchPullRequest, the download of
      LfsDownload) or a push; True ends its git, which then fails with no
      reason. Called in the caller's thread. A pull or a checkout is
      never ended halfway, so only a job that fetches or pushes sets it. }
    property Cancel: TGittanCancelEvent read FCancel write FCancel;
    {** Pushes, the deletions on a remote among them, without the
      pre-push hook (`git push --no-verify`). }
    property NoVerify: boolean read FNoVerify write FNoVerify;
    {** Whether git and ssh may ask in the window for a password, a
      passphrase or whether to trust a host during a fetch, pull or push
      (see RemoteEnvironmentIn): only in a thread, since the main thread
      answers. Off by default. }
    property Ask: boolean read FAsk write FAsk;
  end;

{** The PATH Gittan looks for its tools on and runs git and gh with,
  so the hooks git runs get it too: Gittan's own PATH, then the folders
  of it that are missing where package managers and version managers
  put commands (Homebrew, /usr/local/bin, ~/.local/bin, Cargo, Volta,
  asdf, mise, Nix, Linuxbrew, snap), those that exist. An app started
  from the macOS Finder gets a PATH of /usr/bin:/bin:/usr/sbin:/sbin
  alone, without which neither gh nor the node of a hook would be
  found. Windows keeps its PATH as it is. }
function ToolSearchPath: string;

{** The value of the environment variable AName as UTF-8, empty when it
  is not set. SysUtils.GetEnvironmentVariable is wrong on Windows (FPC
  3.2.4): it reads the ANSI environment and labels the bytes as the OEM
  code page, so "C:\Users\Björn" (ö is F6 in Windows-1252) comes out as
  "C:\Users\Bj÷rn" (F6 in code page 850); this reads the Unicode
  environment instead. Every unit asks the environment through this. }
function EnvironmentVariable(const AName: string): string;

{** Every variable of Gittan's environment as "NAME=value" in UTF-8;
  SysUtils.GetEnvironmentString has the fault EnvironmentVariable
  describes, and a git given a USERPROFILE of Bj÷rn could not write
  ~/.gitconfig. }
function EnvironmentStrings: TStringArray;

{** Takes the variables that tie a git to one repository (GIT_DIR,
  GIT_WORK_TREE and their like, what a git alias or hook exports to what
  it starts, and the -c settings of that git) out of Gittan's own
  environment, so neither its git, its terminals nor the commands it
  runs inherit them: every tab would work in that one repository.
  GIT_CONFIG_COUNT stays, as git does not set it: it is the user's.
  Called once, as Gittan starts. }
procedure ClearGitEnvironment;

{** Full path of the command AName (without .exe; Windows adds it) on
  ToolSearchPath, or empty when it is not installed. node is found this
  way too, wherever nvm, fnm, Volta or Homebrew put it. }
function FindTool(const AName: string): string;

{** Makes git run by the path APath, or, with APath empty, by the one
  FindTool gives (plain git when it finds none, so the error names it).
  Called at start with the setting and again when the setting changes:
  a git started after that runs by the new path. }
procedure SetGitExe(const APath: string);

{** The path git runs by. }
function GitExe: string;

{** The git that is started: GitExe, or on macOS, when that is Apple's
  /usr/bin/git, the git of the active developer folder it stands in
  for. }
function GitRunExe: string;

const
  {** The oldest git Gittan supports: 2.30, the first with
    `push --force-if-includes`. }
  LfsMissingMessage = 'Git LFS is not installed. Install it from https://git-lfs.com, ' +
    'then run "git lfs install" once.';
  MinGitMajor = 2;
  MinGitMinor = 30;
  {** Why a rebase or pull that went through is reported as failed:
    --autostash could not put the work tree's changes back cleanly. }
  StashClashMessage = 'Done, but putting back the changes the work tree had ' +
    'gave conflicts; git keeps them in the stash too.';

{** The other comparison of a range's two ends: `a...b` (what b did
  since it left a, through their merge base) as `a..b` (everything
  between a and b) and the other way round; anything else as it is. }
function ToggleRangeDots(const ARange: string): string;

{** Reads what `git --version` prints ("git version 2.39.5 (Apple
  Git-154)", "git version 2.30.1.windows.1") into AVersion (2.39.5),
  AMajor and AMinor; false when it names no version. }
function ParseGitVersion(const AText: string; out AVersion: string;
  out AMajor, AMinor: integer): boolean;

{** The version of the git GitExe runs, as ParseGitVersion reads it;
  false when git cannot be run or names no version. }
function GitVersion(out AVersion: string; out AMajor, AMinor: integer): boolean;

{** As GitVersion, for the git at AExe (a path, or a name on PATH): the
  settings ask about the one in their field before it is saved. }
function GitVersionOf(const AExe: string; out AVersion: string;
  out AMajor, AMinor: integer): boolean;

{** Whether git AMajor.AMinor is MinGitMajor.MinGitMinor or later. }
function GitVersionSupported(AMajor, AMinor: integer): boolean;

{** Whether AError, git's words when a commit was fetched by its id, says
  that the remote does not have it or does not give it out. }
function RemoteLacksCommit(const AError: string): boolean;

{** Whether the git GitExe runs has `merge-tree --write-tree`, 2.38 or
  later; asked once per git, SetGitExe forgets the answer. }
function GitHasMergeTree: boolean;

{** AMessage with a "Co-authored-by: Name <e-mail>" trailer for each of
  ACoAuthors not already in it: in the last paragraph when that is a
  block of trailers ("Key: value" lines), else in a new one, so git's
  --signoff adds its line to the same block. }
function WithCoAuthors(const AMessage: string; const ACoAuthors: array of string): string;

{** The arguments that make git write the merge base into a conflict's
  markers (merge.conflictStyle zdiff3, or diff3 before git 2.35), so
  the merge editor can show it: ['-c', 'merge.conflictStyle=zdiff3'],
  or none when the config of the repository at ARoot sets a style of
  its own, which is kept. They go before the command. Whether the
  repository sets one is remembered per root for as long as its config
  file (RepoConfigPath) keeps its time and size, so a merge costs no
  git config call of its own; a style set in the global config
  afterwards is seen at the next start or SetGitExe. }
function ConflictStyleArgs(const ARoot: string): TStringArray;

{** The config file of the repository whose work tree is at ARoot:
  .git/config, or through a worktree's .git file and its commondir; ''
  when it cannot be told without git. }
function RepoConfigPath(const ARoot: string): string;

{** AArgs, a git command that may stop with conflicts, with
  ConflictStyleArgs before it. }
function WithConflictStyle(const ARoot: string; const AArgs: array of string): TStringArray;

{** What a git call answers when git could not be started: that none
  was found, when AExe is the plain "git" SetGitExe falls back to, else
  that the one at AExe could not be run; both say where to set another. }
function GitNotRunMessage(const AExe: string): string;

{** Whether AError, what a failed git wrote, is macOS saying the
  developer tools are not installed: /usr/bin/git only stands in for the
  git of the Command Line Tools, and says so (and asks to install them)
  when they are missing or the path xcode-select has is gone. }
function IsMissingDeveloperTools(const AError: string): boolean;

const
  {** What a git call answers in place of that. }
  MissingDeveloperToolsMessage = 'git on macOS comes with the Command Line Tools, which ' +
    'are not installed. Install them (run xcode-select --install in Terminal, or accept ' +
    'the dialog macOS shows), or set the path of another git under Tools in the settings.';

{** The bin folder of the node that nvm in ANvmDir (~/.nvm, or NVM_DIR)
  runs by default: the version its alias "default" names, followed
  through the alias files (default → lts/* → lts/krypton → v24.21.0), a
  bare number ("20", "20.11") taken as the newest version that starts
  with it, else (no alias, or one naming a version not installed) the
  newest version installed. Empty when none is. }
function NvmNodeBin(const ANvmDir: string): string;

{** The bin folder of the node that fnm in AFnmDir (FNM_DIR, or its
  default folder) runs by default: its alias "default", else the newest
  version installed. Empty when none is. }
function FnmNodeBin(const AFnmDir: string): string;

{** Runs AExe in ADir with AArgs, the environment without ASkip's prefixes
  ("NAME=") and with AEnv, and answers whether it started, with its
  output, its error and its exit code in AStatus (see the implementation).
  An argument with a NUL, and on Unix an empty one, is refused: nothing
  runs and AError says why (see the implementation). }
function RunTool(const AExe, ADir: string; const AArgs, ASkip, AEnv: array of string;
  out AOutput, AError: string; out AStatus: integer;
  AOnOutput: TGittanOutputEvent; const AInput: string = '';
  ACancel: TGittanCancelEvent = nil): boolean;

{** Starts AProcess (its Execute, which raises as that does) so that no
  other process Gittan starts inherits its pipes: on Unix under the lock
  RunTool takes, with AProcess's own ends of its pipes closed on exec
  before the next start. Everything that starts a process goes through
  it; a long-lived one started without it (a command's dev server, an
  editor) kept the input of a git fed on another thread open, and that
  git waited for its end as long as the command lived. }
procedure SpawnProcess(AProcess: TProcess);

{** Takes (AHold) and gives back the lock SpawnProcess starts a process
  under, for a descriptor made elsewhere that no process Gittan starts
  may inherit (gittan.pty's terminal and its report pipe): made and set
  close-on-exec while it is held, no fork comes in between. Nothing on
  Windows, where a handle is made not inheritable. }
procedure HoldSpawn(AHold: boolean);

{** Runs a command line tool (AExe: a forge's, gh) in ADir with AArgs and
  AEnv ("NAME=value") added to the environment, and answers whether it
  exited with 0, with its standard output in AOutput and, on failure,
  its message in AError (what it printed on both, as git's failures).
  AInput goes to its standard input. ACancel is asked as it runs; when it
  answers True the tool is ended and the result is False. }
function RunCli(const AExe, ADir: string; const AArgs, AEnv: array of string;
  out AOutput, AError: string; const AInput: string = '';
  ACancel: TGittanCancelEvent = nil): boolean;

{** Runs an AI agent's command line tool (AExe: claude, copilot) in ADir
  with AArgs and AInput on its standard input, and answers whether it
  exited with 0, with its standard output in AOutput, kept on failure
  too (claude -p --output-format json says why there), and its standard
  error in AError. ACancel is asked as it runs; when it
  answers True claude is ended and the result is False. The variables
  ASkip's prefixes name are left out of its environment. }
function RunAgentCli(const AExe, ADir: string; const AArgs: array of string;
  const AInput: string; ACancel: TGittanCancelEvent; out AOutput, AError: string;
  const ASkip: array of string): boolean;

{** The files a refused switch or checkout names in AError, git's
  message, as those it "would overwrite" (local changes, or untracked
  files the branch has), each on a line of its own after a tab; false
  when the message names none, a refusal for another reason. }
function SwitchBlockedFiles(const AError: string; AFiles: TStrings): boolean;

{** The branch on its remote that the remote-tracking branch ARef
  (origin/feature/x) stands for (feature/x), by the remotes ARemotes:
  the longest that is a prefix, for remotes "a" and "a/b". With
  ARemote that remote; both empty when none matches. }
function RemoteRefBranch(const ARef: string; ARemotes: TStrings;
  out ARemote: string): string;

{** The branch and the message of a stash from its reflog subject, as
  `git stash list` prints it: "On main: message" for one made with a
  message, "WIP on main: 1234abc subject" for one made without (the
  message is then the short id and subject of the commit it was made
  on), and "(no branch)" for a detached HEAD, which gives no branch. }
procedure ParseStashSubject(const ASubject: string; out ABranch, AMessage: string);

{** The tags in AOutput, what `git for-each-ref` prints with TagFormat:
  per tag a line of the name, the object, the commit an annotated tag
  peels to (empty for a lightweight one), the date in Unix seconds and
  the subject, separated by #31. Lines that do not hold five fields are
  skipped. }
function ParseTags(const AOutput: string): TGittanTags;

{** The lines of HEAD's reflog in AOutput, what `git log -g --date=unix`
  prints with ReflogFormat: per line the commit, the selector with the
  time (HEAD@ and the unix time in braces) and the subject, separated by
  #31. Lines
  that do not hold three fields are skipped. }
function ParseReflog(const AOutput: string): TGittanReflog;

{** The marks of a bisect in AOutput, what `git for-each-ref` prints
  with BisectFormat: per line the commit and the ref, refs/bisect/bad
  or refs/bisect/good-<id> or refs/bisect/skip-<id>, separated by a
  space; into ABad, AGood and ASkipped. Other lines are skipped. }
procedure ParseBisectRefs(const AOutput: string; out ABad: string;
  out AGood, ASkipped: TStringArray);

const
  BisectFormat = '%(objectname) %(refname)';
  ReflogFormat = '%H%x1f%gd%x1f%gs';
  TagFormat = '%(refname:strip=2)%1f%(objectname)%1f%(*objectname)%1f' +
    '%(creatordate:unix)%1f%(contents:subject)';

{** The paths in what `git clean -n` prints, a line "Would remove
  <path>" each, a path quoted C-style unquoted (UnquoteCPath); other
  lines ("Would skip repository <path>") are left out. }
procedure ParseCleanPreview(const AOutput: string; APaths: TStrings);

{** The entries in what `git ls-tree -l -z` prints for the folder
  AFolder ('' for the root), each "<mode> <type> <id> <size>\t<name>"
  ended by a NUL, the size padded and "-" for a folder or a submodule;
  folders first, then the rest, each by name as git sorts them (bytes).
  Entries of another shape are skipped. }
function ParseTreeEntries(const AOutput, AFolder: string): TGittanTreeEntries;

{** Whether AText, the start of a patch file, is a mail that `git am`
  takes: an mbox "From " line first (what format-patch writes), or a
  header with From: and Subject: before the first empty line. A plain
  diff is not. Empty lines before it are skipped. }
function IsMailPatch(const AText: string): boolean;

{** IsMailPatch for the first 8 KB of the file AFileName; False for a
  file that cannot be read. }
function IsMailPatchFile(const AFileName: string): boolean;

{** APath as git meant it: when it is in double quotes, the quotes
  dropped and the escapes (\", \\, \t, \n, three octal digits for a
  byte...) turned back into what they stand for; else as it is. }
function UnquoteCPath(const APath: string): string;

{** Whether the file AFileName is binary by git's own rule: a NUL byte
  in its first 8000 bytes. False for a file that cannot be read. }
function IsBinaryFile(const AFileName: string): boolean;

{** FindFirst for the file AFileName itself, which FindFirst reads as a
  pattern: on Unix a *, ? or [...] in a name also matches its
  neighbours, and FindFirst gives whichever it finds first (a deleted
  a*b.txt gave aXb.txt's size and time). Only the file of that very name
  counts; AInfo is closed when there is none, else the caller closes
  it. }
function StatExact(const AFileName: string; out AInfo: TSearchRec): boolean;

const
  {** A Git LFS pointer is shorter than this, in bytes (Git LFS's spec). }
  LfsPointerMax = 1024;

{** Whether AData is a Git LFS pointer, the text git holds in place of a
  file kept in Git LFS's store: under LfsPointerMax bytes, lines ending in a line
  feed, the version line first, an oid of sha256 and a size. AOid is the
  oid's 64 hex digits, ASize the size of the file it stands for. }
function ParseLfsPointer(const AData: RawByteString; out AOid: string;
  out ASize: int64): boolean;

{** Runs git in ADir as TGittanRepo does (see Running git) and answers
  whether it succeeded, with its standard output in AOutput and, on
  failure, its message in AError: what it wrote on stdout, then on
  stderr, since a pre-push hook's output goes to the one and git's own
  reason to the other. For work outside an open repository's
  root, such as a submodule, and for threads, which keep no repository. }
function RunGitIn(const ADir: string; const AArgs: array of string;
  out AOutput, AError: string; const AIndexFile: string = ''): boolean;

{** The fields of output from a command run with -z, into AFields: a
  trailing NUL ends the last field and adds none. }
procedure SplitNul(const AOutput: string; AFields: TStrings);

type
  {** One line of `git submodule status`: its mark (" " at the recorded
    commit, "+" at another, "-" not initialized, "U" in conflict), the
    commit and the path. }
  TSubmoduleStatus = record
    Mark: char;
    Hash, Path: string;
  end;
  TSubmoduleStatuses = array of TSubmoduleStatus;

{** Reads `git submodule status`, whose paths are among AKnown, the
  gitlinks of the index: git prints a path as it is, with any line break
  in it, and " (<describe>)" after it when it can name the commit. So "a
  (heads/main)" is the submodule a on main, or one of that name: git
  lists them in the order of the index, where a comes first, and each
  once, so a line is the shortest one of AKnown that fits and has had
  none. AKnown holds those asked about and no other, then. What is none
  of them is left out. }
function ParseSubmoduleStatus(const AOutput: string; AKnown: TStrings): TSubmoduleStatuses;

{** The paths in ASubmodulePending (TGittanRepo.SubmodulePending), from
  the root, with #0 between them. }
function PendingSubmodules(const ASubmodulePending: string): string;

{** What two pulls left to do (SubmodulePending) as one: ANew, then each
  entry of AOld of a submodule ANew has none of. An entry the commit
  checked out no longer goes with is told of as out of date when it is
  tried (ResumeSubmodules), so an old one does no harm. }
function MergePending(const ANew, AOld: string): string;

{** MergePending of what is left now, ANow, and what an update that was
  begun when AThen was left ends with, AJobs: what has come to ANow since
  is newer than AJobs' and goes before it, the rest is older. }
function MergeLatePending(const AJobs, AThen, ANow: string): string;

{** What is left now, ANow, once an update of what AWas has is done, which
  left ALeft of that: an entry that has come since, or taken the place of
  one of AWas, stays, and goes first. }
function MergeDonePending(const AWas, ALeft, ANow: string): string;

{** The branch HEAD is on in ADir, by its full ref with refs/heads/ taken
  off: symbolic-ref --short gives heads/main when a tag main exists too,
  which git switch and branch.<name> config do not take. False when HEAD
  is detached. }
function HeadBranchIn(const ADir: string; out AName: string): boolean;

{** Whether git leaves the submodule APath of the repository at ADir alone
  in an update: its submodule.<name>.update is none, in the config or
  else in .gitmodules, or (with AInactive) its submodule.<name>.active is
  false. Then there is nothing to fetch for it, and nothing in it moves.
  An update with --init and its path makes an inactive one active again,
  so a look ahead of such an update leaves AInactive off. }
function UpdateLeftOff(const ADir, APath: string; AInactive: boolean = True): boolean;

{** UpdateLeftOff, with AInactive off as for --init, of the submodule
  APath as it is once the repository at ADir has checked out ATarget
  ('' for no checkout): the .gitmodules git reads then is ATarget's (the
  work tree's when it is the same as HEAD's), and a setting of the
  config goes before it. False, with ALeftOff off, when it cannot be
  told: ATarget changes .gitmodules and the work tree's or the index's
  has changes of its own, which the checkout keeps or stops at, or a
  file cannot be read. }
function UpdateLeftOffAt(const ADir, APath, ATarget: string; out ALeftOff: boolean): boolean;

{** The update setting (checkout, merge, rebase, none or a !command; ''
  for none set) of the submodule APath as UpdateLeftOffAt reads it, none
  for one the commit ATarget names no submodule there; False, with
  AMode '', when it cannot be told. }
function UpdateModeAt(const ADir, APath, ATarget: string; out AMode: string): boolean;

{** The URL of a submodule whose URL AUrl is relative ("./" or "../"),
  taken from ASuperUrl, the URL of the repository's own remote or, without
  one, its folder, as git does: each "../" drops one part of it, "./"
  none; '' when it has no part left to drop. Any other URL is answered as
  it is. }
function ResolveSubmoduleUrl(const ASuperUrl, AUrl: string): string;

{** Who the submodule APath of the repository at ADir is, as its
  .gitmodules says: its name and its URL, a tab between them; '' when it
  names none at APath. }
function SubmoduleIdentity(const ADir, APath: string): string;

{** RunGitIn with the variables AEnv ("NAME=value") set besides those
  Gittan always sets, and AOnOutput told of each piece git writes as it
  runs, on either stream. ACancel, when given, is asked as git runs, and
  True ends it: false then, with no reason in AError. AInput goes to
  git's standard input (git commit -F -, git apply). }
function RunGitEnv(const ADir: string; const AArgs, AEnv: array of string;
  out AOutput, AError: string; const AIndexFile: string = '';
  AOnOutput: TGittanOutputEvent = nil; ACancel: TGittanCancelEvent = nil;
  const AInput: string = ''): boolean;

{** The variables a command that goes to the network runs with in ADir
  besides Gittan's own: ssh in batch mode with AConnectTimeout seconds
  to connect and keepalives, unless the environment or the config read
  in ADir (the repository's, else the user's) says how to run ssh, and
  a lowest speed over HTTP, unless they set one or it is for a push
  (APush) (see TGittanRepo.RemoteEnvironment). With AAsk, for a command
  the user started in a thread, git and ssh ask for what they need in
  Gittan's window (gittan.askpass) while the app has an askpass: ssh then
  runs without batch mode, and GIT_ASKPASS and SSH_ASKPASS are set
  unless the user has their own (the environment's, or core.askPass). }
function RemoteEnvironmentIn(const ADir: string; AConnectTimeout: integer = 0;
  APush: boolean = False; AAsk: boolean = False): TStringArray;

{** Clones the repository at AUrl into the folder ATarget (`git clone
  --progress`, with --recurse-submodules when ASubmodules is set), which
  must not exist or be empty; ATarget's parent must exist. Goes to the
  network: AOnOutput is told of what git writes as it runs. False, with
  git's reason in AError, when git failed; git then removes what it
  made of ATarget. }
function CloneRepository(const AUrl, ATarget: string; ASubmodules: boolean;
  out AError: string; AOnOutput: TGittanOutputEvent = nil): boolean;

{** Makes the existing folder ADir a new repository (`git init`), the
  first branch named as the config says (init.defaultBranch). }
function InitRepository(const ADir: string; out AError: string): boolean;

{** The folder git clone would make for AUrl: the last part of the URL
  or path, without a trailing slash, ".git" or "/.git" (a host alone
  stands for itself, without its port or user); '' when nothing is left. }
function CloneFolderName(const AUrl: string): string;

{** Whether AText looks like a URL to clone from: https, http, ssh, git
  or file URL, or the scp-like user@host:path, on one line without
  spaces. For prefilling a field from the clipboard. }
function LooksLikeCloneUrl(const AText: string): boolean;

{** Whether AUrl is one to hand the system's browser or mail program:
  http, https or mailto. A link a repository or a comment holds may name
  any scheme, and the system opens an application for one it knows. }
function IsWebUrl(const AUrl: string): boolean;

{** AText with the carriage returns of a terminal's progress lines
  ("Writing objects:  33%" written over and over) resolved: of what a
  line held before each return only the part after the last one stays,
  so the text reads as the terminal last showed it. }
function ResolveReturns(const AText: string): string;

{** Puts in AList the local branches of the repository in ADir that track
  a branch no longer on its remote: git ls-remote asks each remote once,
  since the remote-tracking ref stays until a fetch with --prune. A
  remote that cannot be reached counts none of its branches as gone, and
  a branch that follows something else there (a pull request's
  refs/pull/7/head) is not asked about.
  For threads: it goes to the network. }
procedure GoneUpstreamsIn(const ADir: string; AList: TStrings);

{** The URLs of the remotes of the repository in ADir, a line each as
  `git config --get-regexp ^remote\..*\.url$` prints them ("remote.<name>.url
  <url>"); empty when it has none or ADir is no repository. For threads. }
function RemoteUrlsIn(const ADir: string): string;

{** The URLs of the remotes of the repository in ADir as git reaches
  them: as RemoteUrlsIn gives them, each rewritten by the
  url.<base>.insteadOf rules of the config (ApplyInsteadOf), read with
  them in one git config. For threads. }
function ResolvedRemoteUrlsIn(const ADir: string): string;

{** The issue tracker the config of the repository in ADir names with
  the bugtraq keys (ParseIssueTrackerConfig); empty without one. For
  threads. }
function IssueTrackerIn(const ADir: string): TGittanIssueTracker;

{** Sets AKey ("section.name" or "section.subsection.name") to an empty
  value in the local config of the repository in ARoot, which a key
  set in the global config is then read as. False with the reason in
  AError. }
function SetEmptyConfigKey(const ARoot, AKey: string; out AError: string): boolean;

{** AConfig's remote URLs (the lines `git config --get-regexp` prints for
  ^remote\..*\.url$ and ^url\..*\.insteadof$ together) each rewritten as
  git does: the longest insteadOf value the URL starts with is replaced
  by its base. Gives the remote lines alone, "remote.<name>.url <url>". }
function ApplyInsteadOf(const AConfig: string): string;

{** Whether one of AUrls (as RemoteUrlsIn gives them) holds ARepoPath
  ("owner/repo", compared without regard to case) as its path: followed
  by nothing, ".git" or a slash. }
function RemoteUrlsHold(const AUrls, ARepoPath: string): boolean;

{** The bytes of the file at AFull itself, never those of a file it is
  a link to: False for a symbolic link (on Windows a junction too),
  also one put in the file's place between a look at it and this read,
  for what is not a plain file (a FIFO, a device; on Unix), for one of
  more than AMaxBytes and for a file that cannot be read. }
function ReadOwnBytes(const AFull: string; out ABytes: RawByteString;
  AMaxBytes: int64 = High(int64)): boolean;

{** What tells whether the file at AFull is still what it was, for a
  file of a commit to make: its mode and what it holds (a fast hash of
  it, not a secret one; past FingerprintMax, 1 GB, its size, its
  modification and change times to the nanosecond and its inode), a
  symbolic link's target, "d" and the commit checked out for a
  submodule's folder, "s" and the mode for a FIFO, socket or device,
  never opened, "-" for no file. Two edits within a second that
  keep the size differ by it, and so does a change of the mode alone. }
function FileFingerprint(const AFull: string): string;

{** FileFingerprint, with AOk False when the file could not be read
  (or a submodule's commit not asked, or a folder on the way to it not
  searched, which does not make it gone), which no other look should take
  for the file as it was: its fingerprint then ends in "?". }
function FileFingerprint(const AFull: string; out AOk: boolean): string;

{** What stat tells of the file at AFull itself, not following a
  symbolic link: its size, its modification and change times to the
  nanosecond, its inode and its mode (on Windows the size, the write
  and change times, the file's id and its attributes); '' when there is
  no such file or it cannot be looked at. Cheap, for a file too large
  or too opaque to compare by what it holds: the change time moves
  with every write. }
function FileStatStamp(const AFull: string): string;

{** A symbolic link's target as Windows keeps it in the link's reparse
  data, with git's slashes: "\??\C:\x" is "C:/x" and "\??\UNC\srv\sh"
  the share "//srv/sh"; a relative one stays relative. }
function KernelLinkTarget(const AName: string): string;

{** S quoted as the C runtime of Windows splits a command line: in double
  quotes, with a quote inside escaped and the backslashes before it or
  before the closing quote doubled; S as it is when it holds no space, tab
  or quote and is not empty. }
function WindowsArg(const S: string): string;

{** S as an item of TProcess.Parameters. On Windows TProcess joins them
  into one command line and quotes an item only when it holds a space and
  no quote, so an item with a quote (a commit message, a pull request's
  title) or an empty one would not come through; there it is WindowsArg,
  which TProcess passes as it is. Elsewhere S. }
function ProcessArg(const S: string): string;

implementation

uses
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}BaseUnix,{$ENDIF}
  Pipes, md5, StrUtils, DateUtils, gittan.textfile, gittan.cmdlog;

constructor TGittanDeadline.Create(ASeconds: integer);
begin
  inherited Create;
  FEnd := GetTickCount64 + QWord(ASeconds) * 1000;
end;

function TGittanDeadline.Passed: boolean;
begin
  Result := GetTickCount64 >= FEnd;
end;

{ ---------------------------------------------------------------------------
  The environment
  --------------------------------------------------------------------------- }

{$ifdef windows}
{ Declared here rather than taken from the Windows unit, whose DeleteFile,
  Sleep and GetEnvironmentVariable would shadow those of SysUtils. }
function GetEnvironmentStringsW: PWideChar; stdcall;
  external 'kernel32' name 'GetEnvironmentStringsW';
function FreeEnvironmentStringsW(ABlock: PWideChar): LongBool; stdcall;
  external 'kernel32' name 'FreeEnvironmentStringsW';
function CreateFileW(AName: PWideChar; AAccess, AShare: cardinal; ASecurity: Pointer;
  ACreation, AFlags: cardinal; ATemplate: THandle): THandle; stdcall;
  external 'kernel32' name 'CreateFileW';
function DeviceIoControl(AHandle: THandle; ACode: cardinal; AIn: Pointer; AInSize: cardinal;
  AOut: Pointer; AOutSize: cardinal; out AGot: cardinal; AOverlapped: Pointer): LongBool; stdcall;
  external 'kernel32' name 'DeviceIoControl';
function CloseHandle(AHandle: THandle): LongBool; stdcall;
  external 'kernel32' name 'CloseHandle';
type
  { BY_HANDLE_FILE_INFORMATION. }
  TByHandleInfo = record
    Attributes: cardinal;
    Times: array[0..5] of cardinal;
    Volume, SizeHigh, SizeLow, Links, IndexHigh, IndexLow: cardinal;
  end;
function GetFileInformationByHandle(AHandle: THandle; out AInfo: TByHandleInfo): LongBool;
  stdcall; external 'kernel32' name 'GetFileInformationByHandle';
type
  { FILE_BASIC_INFO, the class FileBasicInfo (0) of
    GetFileInformationByHandleEx. }
  TFileBasicInfo = record
    Created, Accessed, Written, Changed: int64;
    Attributes: cardinal;
  end;
function GetFileInformationByHandleEx(AHandle: THandle; AClass: integer; AInfo: Pointer;
  ASize: cardinal): LongBool; stdcall; external 'kernel32' name 'GetFileInformationByHandleEx';
function GetFileAttributesW(AName: PWideChar): cardinal; stdcall;
  external 'kernel32' name 'GetFileAttributesW';
{$endif}

function EnvironmentVariable(const AName: string): string;
begin
  {$ifdef windows}
  Result := UTF8Encode(SysUtils.GetEnvironmentVariable(UnicodeString(AName)));
  {$else}
  Result := SysUtils.GetEnvironmentVariable(AName);
  {$endif}
end;

function EnvironmentStrings: TStringArray;
{$ifdef windows}
var
  Block, P: PWideChar;
  Entry: UnicodeString;
begin
  Result := nil;
  Block := GetEnvironmentStringsW;
  if Block = nil then
    Exit;
  try
    P := Block;
    while P^ <> #0 do
    begin
      Entry := P;
      Inc(P, Length(Entry) + 1);
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := UTF8Encode(Entry);
    end;
  finally
    FreeEnvironmentStringsW(Block);
  end;
end;
{$else}
var
  i: integer;
begin
  { envp itself, not GetEnvironmentString: GetEnvironmentVariableCount
    counts once and keeps the number, so a variable set since is missed. }
  Result := nil;
  i := 0;
  while envp[i] <> nil do
  begin
    SetLength(Result, i + 1);
    Result[i] := envp[i];
    Inc(i);
  end;
end;
{$endif}

{$ifdef windows}
{ SysUtils.GetTempDir on Windows, through OnGetTempDir: FPC's own reads
  TEMP with the GetEnvironmentVariable EnvironmentVariable describes, so
  for a user named Björn it named a folder that is not there and every
  temporary file (the commit's index, a stash's paths) failed. TEMP,
  then TMP, as FPC's. }
function UnicodeTempDir(AGlobal: boolean): string;
begin
  Result := EnvironmentVariable('TEMP');
  if Result = '' then
    Result := EnvironmentVariable('TMP');
end;
{$endif}

type
  { The executable git is started by and what its environment gets
    besides (NAME=value). }
  TGitRun = class
    Exe: string;
    Env: TStringArray;
  end;

var
  GToolPath: string;
  GGitExe: string;
  { The paths git ran by before, once each: kept, so that a thread
    starting git while the main thread changes the path copies a string
    that is not freed. }
  GOldGitExes: TStringList;
  { What git is started by, for GGitExe (TGitRun); the earlier ones are
    kept in GGitRuns as the paths are, so a thread starting git reads
    one that is never freed under it. }
  GGitRun: TGitRun;
  GGitRuns: TList;
  { GitHasMergeTree's answer for GGitExe: -1 not asked yet, else 0 or 1.
    An integer, so a watcher thread asking while the main thread sets
    another git at most asks twice. }
  GMergeTree: integer = -1;
  { The conflict style ConflictStyleArgs asks for, found once: 0 not
    asked yet, 1 zdiff3, 2 diff3 (an integer, as GMergeTree, since a
    job's thread may ask too). }
  GConflictStyle: integer = 0;
  { Per root, whether its config sets merge.conflictStyle, with the
    time and size of the config file it was read from; under
    GConflictLock, since the jobs' threads run merges too. }
  GConflictOwn: array of record
    Root, ConfigPath: string;
    Age: longint;
    Size: int64;
    Own: boolean;
    Asked: QWord;
  end;
  GConflictLock: TRTLCriticalSection;

function ToolSearchPath: string;
begin
  Result := GToolPath;
end;

function ToggleRangeDots(const ARange: string): string;
var
  p: integer;
begin
  Result := ARange;
  p := Pos('..', ARange);
  if p = 0 then
    Exit;
  if Copy(ARange, p + 2, 1) = '.' then
    Delete(Result, p + 2, 1)
  else
    Insert('.', Result, p + 2);
end;

function ParseGitVersion(const AText: string; out AVersion: string;
  out AMajor, AMinor: integer): boolean;
const
  Prefix = 'git version ';
var
  Text: string;
  Parts: TStringArray;
  i: integer;
begin
  AVersion := '';
  AMajor := 0;
  AMinor := 0;
  Text := Trim(AText);
  if Pos(Prefix, Text) <> 1 then
    Exit(False);
  Text := Copy(Text, Length(Prefix) + 1, MaxInt);
  i := 1;
  while (i <= Length(Text)) and (Text[i] in ['0'..'9', '.']) do
    Inc(i);
  AVersion := Copy(Text, 1, i - 1);
  { 2.30.1.windows.1 stops at the dot before windows. }
  while (AVersion <> '') and (AVersion[Length(AVersion)] = '.') do
    SetLength(AVersion, Length(AVersion) - 1);
  Parts := AVersion.Split(['.']);
  Result := (Length(Parts) >= 2) and TryStrToInt(Parts[0], AMajor) and
    TryStrToInt(Parts[1], AMinor);
end;

function GitVersion(out AVersion: string; out AMajor, AMinor: integer): boolean;
begin
  Result := GitVersionOf(GGitExe, AVersion, AMajor, AMinor);
end;

function GitVersionSupported(AMajor, AMinor: integer): boolean;
begin
  Result := (AMajor > MinGitMajor) or ((AMajor = MinGitMajor) and (AMinor >= MinGitMinor));
end;

function GitHasMergeTree: boolean;
var
  Version: string;
  Major, Minor: integer;
begin
  if GMergeTree < 0 then
    if GitVersion(Version, Major, Minor) and ((Major > 2) or ((Major = 2) and (Minor >= 38))) then
      GMergeTree := 1
    else
      GMergeTree := 0;
  Result := GMergeTree = 1;
end;

function WithConflictStyle(const ARoot: string; const AArgs: array of string): TStringArray;
var
  i, n: integer;
begin
  Result := ConflictStyleArgs(ARoot);
  n := Length(Result);
  SetLength(Result, n + Length(AArgs));
  for i := 0 to High(AArgs) do
    Result[n + i] := AArgs[i];
end;

function GitNotRunMessage(const AExe: string): string;
begin
  if (AExe = '') or (AExe = 'git') then
    Result := 'git was not found. Install git, or set the path of one under Tools in ' +
      'the settings.'
  else
    Result := Format('Could not run git at %s. Install git, or set the path of one under ' +
      'Tools in the settings.', [AExe]);
end;

{ "No developer tools were found" with none installed, "invalid active
  developer path" when xcode-select points at a folder that is gone. }
function IsMissingDeveloperTools(const AError: string): boolean;
begin
  Result := (Pos('No developer tools were found', AError) > 0) or
    (Pos('invalid active developer path', AError) > 0);
end;

{ What starts the git at AExe. Apple's /usr/bin/git is no git: it finds
  the git of the active developer folder (Xcode's or the Command Line
  Tools') and starts that, every time, which took 6 ms a call where the
  git it found took 2.5, and Gittan makes tens of calls to show a
  repository and several at every poll. So that git is found once, as
  xcrun finds it, and started itself, with the variables xcrun gives
  what it starts (SDKROOT and the like, which a hook that compiles may
  count on). With no developer tools xcrun finds none and /usr/bin/git
  stays, whose message says so (IsMissingDeveloperTools). }
function MakeGitRun(const AExe: string): TGitRun;
{$ifdef darwin}
const
  Shim = '/usr/bin/git';
  Xcrun = '/usr/bin/xcrun';
var
  Found, Output, Err, Entry, Name: string;
  Status, p: integer;
  Ran: boolean;
{$endif}
begin
  Result := TGitRun.Create;
  Result.Exe := AExe;
  {$ifdef darwin}
  if (AExe <> Shim) or not RunTool(Xcrun, GetTempDir, ['--find', 'git'], [], [],
    Found, Err, Status, nil) or (Status <> 0) then
    Exit;
  Found := Trim(Found);
  if (Found = '') or (Found = Shim) or not FileExists(Found) then
    Exit;
  { The environment is not for the Git Log. }
  CmdLogSecret(True);
  try
    Ran := RunTool(Xcrun, GetTempDir, ['/usr/bin/env', '-0'], [], [], Output, Err,
      Status, nil);
  finally
    CmdLogSecret(False);
  end;
  if not Ran or (Status <> 0) then
    Exit;
  for Entry in Output.Split([#0]) do
  begin
    p := Pos('=', Entry);
    if p < 2 then
      Continue;
    Name := Copy(Entry, 1, p - 1);
    { PATH is RunTool's own, _ the shell's name of the command. }
    if (Name <> 'PATH') and (Name <> '_') and
      (EnvironmentVariable(Name) <> Copy(Entry, p + 1, MaxInt)) then
      Result.Env := Concat(Result.Env, [Entry]);
  end;
  Result.Exe := Found;
  {$endif}
end;

procedure SetGitExe(const APath: string);
var
  Exe: string;
  i: integer;
  Run: TGitRun;
begin
  Exe := APath;
  if Exe = '' then
    Exe := FindTool('git');
  if Exe = '' then
    Exe := 'git';
  Run := nil;
  if Exe = GGitExe then
  begin
    { The same path may start another git by now: the developer folder
      /usr/bin/git stands in for was switched (xcode-select), or the
      tools were installed since. Asked again, and nothing more done
      when the answer is the same. }
    {$ifdef darwin}
    Run := MakeGitRun(Exe);
    if (Run.Exe = GGitRun.Exe) and (string.Join(#0, Run.Env) = string.Join(#0, GGitRun.Env)) then
    begin
      Run.Free;
      Exit;
    end;
    {$else}
    Exit;
    {$endif}
  end;
  GMergeTree := -1;
  GConflictStyle := 0;
  EnterCriticalSection(GConflictLock);
  try
    GConflictOwn := nil;
  finally
    LeaveCriticalSection(GConflictLock);
  end;
  { One string per path git ran by, not one per call: the settings set
    it again on every save. A path set again is the kept string itself,
    so the one in use is always kept or new, never a copy freed later. }
  if (GGitExe <> '') and (GOldGitExes.IndexOf(GGitExe) < 0) then
    GOldGitExes.Add(GGitExe);
  i := GOldGitExes.IndexOf(Exe);
  if i >= 0 then
    GGitExe := GOldGitExes[i]
  else
    GGitExe := Exe;
  if Run = nil then
    Run := MakeGitRun(Exe);
  GGitRuns.Add(Run);
  GGitRun := Run;
  { So the Git Log knows this git for one whatever its file is called. }
  SetCmdLogGitExes(GGitExe, Run.Exe);
end;

function GitExe: string;
begin
  Result := GGitExe;
end;

function GitRunExe: string;
begin
  Result := GGitRun.Exe;
end;

procedure FreeGitRuns;
var
  i: integer;
begin
  for i := 0 to GGitRuns.Count - 1 do
    TObject(GGitRuns[i]).Free;
  GGitRuns.Free;
end;

{ Whether the folder name A ("v24.21.0") is a newer node version than
  B, by number; a name that is no version counts as the oldest. }
function NodeVersionNewer(const A, B: string): boolean;

  function Parts(const S: string; out N: array of integer): boolean;
  var
    Fields: TStringArray;
    i: integer;
  begin
    for i := 0 to High(N) do
      N[i] := -1;
    Fields := S.TrimLeft(['v']).Split(['.']);
    Result := (Length(Fields) > 0) and (Length(Fields) <= Length(N));
    for i := 0 to High(Fields) do
      if not (Result and TryStrToInt(Fields[i], N[i])) then
        Exit(False);
  end;

var
  NA, NB: array[0..2] of integer;
  i: integer;
begin
  if not Parts(A, NA) then
    Exit(False);
  if not Parts(B, NB) then
    Exit(True);
  for i := 0 to 2 do
    if NA[i] <> NB[i] then
      Exit(NA[i] > NB[i]);
  Result := False;
end;

{ The newest version folder under AVersionsDir whose name starts with
  APrefix (every one when it is empty), or empty. }
function NewestNodeVersion(const AVersionsDir, APrefix: string): string;
var
  Info: TSearchRec;
begin
  Result := '';
  if FindFirst(IncludeTrailingPathDelimiter(AVersionsDir) + '*', faDirectory, Info) = 0 then
  begin
    repeat
      if ((Info.Attr and faDirectory) <> 0) and (Info.Name <> '.') and (Info.Name <> '..') and
        ((APrefix = '') or (Pos(APrefix, Info.Name) = 1)) and
        ((Result = '') or NodeVersionNewer(Info.Name, Result)) then
        Result := Info.Name;
    until FindNext(Info) <> 0;
    FindClose(Info);
  end;
end;

function NvmNodeBin(const ANvmDir: string): string;
var
  Versions, Name, Line: string;
  Hops: integer;
  Lines: TStringList;
begin
  Result := '';
  Versions := IncludeTrailingPathDelimiter(ANvmDir) + 'versions' + PathDelim + 'node';
  if not DirectoryExists(Versions) then
    Exit;
  Name := 'default';
  Hops := 0;
  Lines := TStringList.Create;
  try
    { An alias file holds a version or another alias (lts/* → lts/krypton). }
    while (Hops < 8) and FileExists(IncludeTrailingPathDelimiter(ANvmDir) + 'alias' +
        PathDelim + Name) do
    begin
      Lines.LoadFromFile(IncludeTrailingPathDelimiter(ANvmDir) + 'alias' + PathDelim + Name);
      Line := '';
      if Lines.Count > 0 then
        Line := Trim(Lines[0]);
      if Line = '' then
        Break;
      Name := Line;
      Inc(Hops);
    end;
  finally
    Lines.Free;
  end;
  if (Name <> '') and (Name[1] in ['0'..'9']) then
    Name := 'v' + Name;
  if (Name <> '') and (Name[1] = 'v') then
  begin
    if DirectoryExists(IncludeTrailingPathDelimiter(Versions) + Name) then
      Result := Name
    else
      Result := NewestNodeVersion(Versions, Name + '.');
  end;
  if Result = '' then
    Result := NewestNodeVersion(Versions, '');
  if Result <> '' then
    Result := IncludeTrailingPathDelimiter(Versions) + Result + PathDelim + 'bin';
end;

function FnmNodeBin(const AFnmDir: string): string;
var
  Versions: string;
begin
  Result := IncludeTrailingPathDelimiter(AFnmDir) + 'aliases' + PathDelim + 'default' +
    PathDelim + 'bin';
  if DirectoryExists(Result) then
    Exit;
  Result := '';
  Versions := IncludeTrailingPathDelimiter(AFnmDir) + 'node-versions';
  if NewestNodeVersion(Versions, '') <> '' then
    Result := IncludeTrailingPathDelimiter(Versions) + NewestNodeVersion(Versions, '') +
      PathDelim + 'installation' + PathDelim + 'bin';
end;

{ Gittan's PATH with the folders of Extra that exist and are not in it
  yet, after it, so a tool the user put first on PATH still comes
  first. The node of nvm and fnm lives in a folder named after its
  version, found through their default alias; pnpm's home is PNPM_HOME
  or its platform's default. }
function MakeToolPath: string;
{$ifndef windows}
const
  Extra: array[0..19] of string = ('/opt/homebrew/bin', '/opt/homebrew/sbin',
    '/usr/local/bin', '/usr/bin', '/bin', '~/.local/bin', '~/bin', '~/.cargo/bin',
    '~/.volta/bin', '~/.asdf/shims', '~/.local/share/mise/shims',
    '~/.nix-profile/bin', '/nix/var/nix/profiles/default/bin',
    '/home/linuxbrew/.linuxbrew/bin', '/snap/bin',
    '~/.bun/bin', '~/.deno/bin', '~/.yarn/bin', '~/.npm-global/bin',
    '~/.config/yarn/global/node_modules/.bin');
var
  Dirs: TStringList;
  Home, Dir, Full, NvmDir, FnmDir, Pnpm: string;
  More: TStringArray;

  procedure AddDir(const AFull: string);
  begin
    if (AFull = '') or (Dirs.IndexOf(AFull) >= 0) or not DirectoryExists(AFull) then
      Exit;
    if Result <> '' then
      Result := Result + PathSeparator;
    Result := Result + AFull;
    Dirs.Add(AFull);
  end;

{$endif}
begin
  Result := EnvironmentVariable('PATH');
  {$ifndef windows}
  Home := ExcludeTrailingPathDelimiter(GetUserDir);
  Dirs := TStringList.Create;
  try
    for Dir in Result.Split([PathSeparator]) do
      if Dir <> '' then
        Dirs.Add(Dir);
    for Dir in Extra do
    begin
      if (Dir[1] = '~') and (Home = '') then
        Continue;
      AddDir(StringReplace(Dir, '~', Home, []));
    end;
    NvmDir := EnvironmentVariable('NVM_DIR');
    if (NvmDir = '') and (Home <> '') then
      NvmDir := Home + '/.nvm';
    FnmDir := EnvironmentVariable('FNM_DIR');
    Pnpm := EnvironmentVariable('PNPM_HOME');
    if Home <> '' then
    begin
      if FnmDir = '' then
      begin
        {$ifdef darwin}
        More := [Home + '/Library/Application Support/fnm', Home + '/.fnm'];
        {$else}
        More := [EnvironmentVariable('XDG_DATA_HOME') + '/fnm',
          Home + '/.local/share/fnm', Home + '/.fnm'];
        {$endif}
        for Full in More do
          if (FnmDir = '') and (Full[1] = '/') and DirectoryExists(Full) then
            FnmDir := Full;
      end;
      if Pnpm = '' then
        {$ifdef darwin}
        Pnpm := Home + '/Library/pnpm';
        {$else}
        Pnpm := Home + '/.local/share/pnpm';
        {$endif}
    end;
    if NvmDir <> '' then
      AddDir(NvmNodeBin(NvmDir));
    if FnmDir <> '' then
      AddDir(FnmNodeBin(FnmDir));
    AddDir(Pnpm);
  finally
    Dirs.Free;
  end;
  {$endif}
end;

function FindTool(const AName: string): string;
begin
  {$ifdef windows}
  Result := ExeSearch(AName + '.exe', GToolPath);
  {$else}
  Result := ExeSearch(AName, GToolPath);
  {$endif}
end;

{ Gives P the environment of Gittan (EnvironmentStrings, in UTF-8, which
  TProcess turns into the Unicode environment the process gets) without
  the variables whose names (with the equals sign) are in ASkip, so the
  caller can set those, and with ToolSearchPath as its PATH outside
  Windows (whose variable is "Path", and whose PATH is kept as it is).
  Windows takes a name in any case, so there ASkip is matched so too:
  Copilot_Allow_All is the COPILOT_ALLOW_ALL it would read. }
{$ifdef windows}
function SetEnvironmentVariableW(AName, AValue: PWideChar): LongBool; stdcall;
  external 'kernel32' name 'SetEnvironmentVariableW';
{$else}
function libc_unsetenv(AName: PChar): cint; cdecl; external 'c' name 'unsetenv';
{$endif}

procedure ClearGitEnvironment;
const
  Names: array[0..9] of string = ('GIT_DIR', 'GIT_WORK_TREE', 'GIT_COMMON_DIR',
    'GIT_INDEX_FILE', 'GIT_OBJECT_DIRECTORY', 'GIT_ALTERNATE_OBJECT_DIRECTORIES',
    'GIT_NAMESPACE', 'GIT_PREFIX', 'GIT_IMPLICIT_WORK_TREE', 'GIT_CONFIG_PARAMETERS');
var
  Name: string;
  {$ifndef windows}
  i, j: integer;
  {$endif}
begin
  for Name in Names do
  begin
    {$ifdef windows}
    SetEnvironmentVariableW(PWideChar(UnicodeString(Name)), nil);
    {$else}
    { libc's environment and the RTL's envp: one block at the start, but
      libc moves its own once it adds to it. }
    libc_unsetenv(PChar(Name));
    i := 0;
    while (envp <> nil) and (envp[i] <> nil) do
      if StrLComp(envp[i], PChar(Name + '='), Length(Name) + 1) = 0 then
      begin
        j := i;
        repeat
          envp[j] := envp[j + 1];
          Inc(j);
        until envp[j - 1] = nil;
      end
      else
        Inc(i);
    {$endif}
  end;
end;

procedure CopyEnvironment(P: TProcess; const ASkip: array of string);
var
  Env, Prefix: string;
  Keep: boolean;
begin
  for Env in EnvironmentStrings do
  begin
    Keep := True;
    for Prefix in ASkip do
      {$ifdef windows}
      if SameText(Copy(Env, 1, Length(Prefix)), Prefix) then
      {$else}
      if Pos(Prefix, Env) = 1 then
      {$endif}
        Keep := False;
    {$ifndef windows}
    if Pos('PATH=', Env) = 1 then
      Keep := False;
    {$endif}
    if Keep then
      P.Environment.Add(Env);
  end;
  {$ifndef windows}
  P.Environment.Add('PATH=' + GToolPath);
  {$endif}
end;

function WindowsArg(const S: string): string;
var
  i, Slashes: integer;
begin
  if (S <> '') and (LastDelimiter(' '#9'"', S) = 0) then
    Exit(S);
  Result := '"';
  Slashes := 0;
  for i := 1 to Length(S) do
  begin
    if S[i] = '\' then
      Inc(Slashes)
    else
    begin
      if S[i] = '"' then
        Result := Result + StringOfChar('\', Slashes + 1);
      Slashes := 0;
    end;
    Result := Result + S[i];
  end;
  Result := Result + StringOfChar('\', Slashes) + '"';
end;

function ProcessArg(const S: string): string;
begin
  {$ifdef MSWINDOWS}
  Result := WindowsArg(S);
  {$else}
  Result := S;
  {$endif}
end;

{ ---------------------------------------------------------------------------
  Running git
  ---------------------------------------------------------------------------
  git is found on PATH. stderr is read apart from stdout: git warns there
  about things that are not failures (with core.autocrlf on, every diff
  of a file with LF line endings says they will be replaced), and a
  warning must not be taken for output. On failure the error message is
  kept in FError: what came on stderr, or on stdout when stderr had
  nothing. git gets
  the environment of Gittan with LC_ALL set to C, so its messages come in
  English whatever the user's locale and the few that are matched on can
  be relied upon, and with prompts turned off, since nobody could answer
  one. Path names come back as plain UTF-8 instead of octal escapes. }
function RunGitIn(const ADir: string; const AArgs: array of string;
  out AOutput, AError: string; const AIndexFile: string): boolean;
begin
  Result := RunGitEnv(ADir, AArgs, [], AOutput, AError, AIndexFile);
end;

function ResolveReturns(const AText: string): string;
var
  Lines: TStringArray;
  i, p: integer;
begin
  if Pos(#13, AText) = 0 then
    Exit(AText);
  Lines := AText.Split([#10]);
  for i := 0 to High(Lines) do
  begin
    { A return at the end of a line (before its newline) is no overwrite. }
    while (Lines[i] <> '') and (Lines[i][Length(Lines[i])] = #13) do
      SetLength(Lines[i], Length(Lines[i]) - 1);
    p := LastDelimiter(#13, Lines[i]);
    if p > 0 then
      Lines[i] := Copy(Lines[i], p + 1, MaxInt);
  end;
  Result := string.Join(#10, Lines);
end;

{ Reads what the pipe holds, onto the first ALen bytes of ADest and to
  AOnOutput; false when it held nothing. ADest is a buffer that doubles
  as it fills, ALen what of it is used, so a large output is not copied
  whole for every piece (ADest := ADest + Chunk took ten seconds for
  git diff's 130 MB); the caller cuts it to ALen at the end. }
function ReadPipe(APipe: TInputPipeStream; var ADest: string; var ALen: SizeInt;
  AOnOutput: TGittanOutputEvent): boolean;
var
  N: longint;
begin
  N := APipe.NumBytesAvailable;
  Result := N > 0;
  if not Result then
    Exit;
  if ALen + N > Length(ADest) then
    if 2 * Length(ADest) > ALen + N then
      SetLength(ADest, 2 * Length(ADest))
    else
      SetLength(ADest, ALen + N);
  N := APipe.Read(ADest[ALen + 1], N);
  if N <= 0 then
    Exit(False);
  if Assigned(AOnOutput) then
    AOnOutput(Copy(ADest, ALen + 1, N));
  Inc(ALen, N);
end;

{ Waits until git writes or ends, so RunGitEnv does not sleep past the
  end of a git call that takes a few milliseconds. On Unix git's pipes
  are watched, for a tenth of a second at most: its exit closes them,
  which wakes the wait too. A pipe at its end stays readable with nothing
  to read, so it is left out from then on (AOutOpen, AErrOpen); with
  both ended only git's exit is left to wait for. On Windows a pipe
  cannot be waited on, the process is: the wait ends when git does, and
  what git writes meanwhile waits in the pipe, so the wait is as short
  as the sleep it replaces, or git would stand still on a full pipe. }
{$ifdef windows}
{ Declared here rather than taken from the Windows unit, whose DeleteFile
  and others would hide SysUtils' own. }
function WaitForSingleObject(AHandle: THandle; AMilliseconds: DWord): DWord;
  stdcall; external 'kernel32' name 'WaitForSingleObject';
{$endif}

procedure WaitForGit(P: TProcess; var AOutOpen, AErrOpen: boolean);
{$ifdef unix}
const
  Timeout = 100;
var
  Fds: TFDSet;
  Tv: TTimeVal;
  Top: cint;
begin
  if not AOutOpen and not AErrOpen then
  begin
    { With a timeout: WaitOnExit() keeps the exit code where Running and
      this keep the raw wait status, so ExitStatus would be one or the
      other as the tool ended (and RunTool's callers decode the raw). A
      short one, so RunTool asks its cancel again while a tool that
      closed its output goes on running. }
    P.WaitOnExit(Timeout);
    Exit;
  end;
  fpFD_ZERO(Fds);
  Top := 0;
  if AOutOpen then
  begin
    fpFD_SET(P.Output.Handle, Fds);
    Top := P.Output.Handle;
  end;
  if AErrOpen then
  begin
    fpFD_SET(P.Stderr.Handle, Fds);
    if P.Stderr.Handle > Top then
      Top := P.Stderr.Handle;
  end;
  Tv.tv_sec := 0;
  Tv.tv_usec := Timeout * 1000;
  if fpSelect(Top + 1, @Fds, nil, nil, @Tv) <= 0 then
    Exit;
  { Readable with nothing in it: the end of the pipe. }
  if AOutOpen and (fpFD_ISSET(P.Output.Handle, Fds) = 1) and
    (P.Output.NumBytesAvailable = 0) then
    AOutOpen := False;
  if AErrOpen and (fpFD_ISSET(P.Stderr.Handle, Fds) = 1) and
    (P.Stderr.NumBytesAvailable = 0) then
    AErrOpen := False;
end;
{$else}
const
  Timeout = 10;
begin
  WaitForSingleObject(P.ProcessHandle, Timeout);
end;
{$endif}

type
  { Writes a tool's input on a thread of its own while RunTool reads its
    output, then closes the input: written first, a tool that writes as
    it reads (cat, git apply) filled its output pipe while Gittan was
    still writing, and both waited for ever. A tool that ends before
    reading it all breaks the pipe, which is no failure of the run; the
    signal that would end Gittan then (SIGPIPE) is blocked on this
    thread alone, so the tools Gittan starts keep theirs. }
  TToolInputWriter = class(TThread)
  private
    FProcess: TProcess;
    FInput: string;
  protected
    procedure Execute; override;
  public
    constructor Create(AProcess: TProcess; const AInput: string);
  end;

constructor TToolInputWriter.Create(AProcess: TProcess; const AInput: string);
begin
  FProcess := AProcess;
  FInput := AInput;
  inherited Create(False);
end;

procedure TToolInputWriter.Execute;
{$ifdef unix}
const
  F_SETNOSIGPIPE = 73;
var
  Mask: TSigSet;
  Fds: TFDSet;
  Tv: TTimeVal;
  H: THandle;
  Done, Wrote: SizeInt;
begin
  FpSigEmptySet(Mask);
  FpSigAddSet(Mask, SIGPIPE);
  FpSigProcMask(SIG_BLOCK, @Mask, nil);
  H := FProcess.Input.Handle;
  {$ifdef darwin}
  FpFcntl(H, F_SETNOSIGPIPE, 1);
  {$endif}
  { Without blocking, a piece at a time while the pipe has room, so a
    stop (Terminate) is seen within 50 ms even when no one reads. }
  FpFcntl(H, F_SETFL, FpFcntl(H, F_GETFL) or O_NONBLOCK);
  Done := 0;
  while (Done < Length(FInput)) and not Terminated do
  begin
    Wrote := FpWrite(H, FInput[Done + 1], Length(FInput) - Done);
    if Wrote > 0 then
      Inc(Done, Wrote)
    else if (Wrote < 0) and ((FpGetErrno = ESysEAGAIN) or (FpGetErrno = ESysEINTR)) then
    begin
      fpFD_ZERO(Fds);
      fpFD_SET(H, Fds);
      Tv.tv_sec := 0;
      Tv.tv_usec := 50000;
      fpSelect(H + 1, nil, @Fds, nil, @Tv);
    end
    else
      Break;
  end;
  FProcess.CloseInput;
end;
{$else}
const
  Piece = 65536;
var
  Done, Size: SizeInt;
begin
  { In pieces, so a stop between them is seen; one blocked in WriteFile
    is ended by RunTool (CancelSynchronousIo). }
  Done := 0;
  try
    while (Done < Length(FInput)) and not Terminated do
    begin
      Size := Length(FInput) - Done;
      if Size > Piece then
        Size := Piece;
      FProcess.Input.WriteBuffer(FInput[Done + 1], Size);
      Inc(Done, Size);
    end;
  except
  end;
  FProcess.CloseInput;
end;
{$endif}

{$ifdef windows}
function CancelSynchronousIo(AThread: THandle): LongBool; stdcall;
  external 'kernel32' name 'CancelSynchronousIo';
{$endif}

{ Stops AWriter and waits for it: the tool has ended, but what it left
  behind (a hook's job in the background) may hold its input open and
  read none of it, and the writer would wait as long. }
procedure StopInputWriter(AWriter: TToolInputWriter);
begin
  AWriter.Terminate;
  {$ifdef windows}
  while not AWriter.Finished do
  begin
    CancelSynchronousIo(AWriter.Handle);
    Sleep(10);
  end;
  {$endif}
  AWriter.WaitFor;
end;

{ Runs AExe in ADir with AArgs, in the environment with ASkip (prefixes
  like "NAME=") and the names of AEnv left out and AEnv added; false,
  with nothing read, when AExe cannot be started. Both pipes are read
  as the tool writes, so a long command's progress can be shown and
  neither pipe fills up and blocks it; what is left once it has ended
  is read after it. AStatus is its exit code. AInput is written to the
  tool's input as it runs (TToolInputWriter), of any length, and the
  input closed after it. ACancel, when given, is asked on every pass of
  the reading loop, and True ends the tool. }
{$ifdef unix}
var
  { Held by RunTool from its fork until its own pipe ends are closed on
    exec (KeepPipesFromChildren). }
  GSpawnLock: TRTLCriticalSection;

{ A fork copies every descriptor the process has, and TProcess neither
  closes them in the child nor marks its pipes close-on-exec, so a tool
  started on another thread kept the end of this tool's input it
  inherited: with git hash-object --stdin and git cat-file
  --batch-check started at once, each held the other's input open and
  both waited for an end that never came. Gittan's own ends are closed
  on exec from here on, and set under GSpawnLock, so no other RunTool
  forks before it. }
procedure KeepPipesFromChildren(P: TProcess);
const
  { POSIX's value everywhere; BaseUnix names it on Darwin, not on Linux. }
  CloseOnExec = 1;
begin
  if P.Input <> nil then
    FpFcntl(P.Input.Handle, F_SETFD, CloseOnExec);
  if P.Output <> nil then
    FpFcntl(P.Output.Handle, F_SETFD, CloseOnExec);
  if P.Stderr <> nil then
    FpFcntl(P.Stderr.Handle, F_SETFD, CloseOnExec);
end;
{$endif}

procedure HoldSpawn(AHold: boolean);
begin
  {$ifdef unix}
  if AHold then
    EnterCriticalSection(GSpawnLock)
  else
    LeaveCriticalSection(GSpawnLock);
  {$endif}
end;

procedure SpawnProcess(AProcess: TProcess);
begin
  {$ifdef unix}
  EnterCriticalSection(GSpawnLock);
  try
    AProcess.Execute;
    if poUsePipes in AProcess.Options then
      KeepPipesFromChildren(AProcess);
  finally
    LeaveCriticalSection(GSpawnLock);
  end;
  {$else}
  AProcess.Execute;
  {$endif}
end;

{ The exit code the log shows for RunTool's status, which on Unix is the
  raw wait status (1 is 256 there): the code, 128 + the signal, or -1
  for a tool that did not run to its end. }
function LogStatus(ARan: boolean; AStatus: integer): integer;
begin
  Result := AStatus;
  if not ARan then
    Exit(-1);
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  if wifexited(AStatus) then
    Result := wexitstatus(AStatus)
  else if wifsignaled(AStatus) then
    Result := 128 + wtermsig(AStatus);
  {$ENDIF}
end;

function RunTool(const AExe, ADir: string; const AArgs, ASkip, AEnv: array of string;
  out AOutput, AError: string; out AStatus: integer;
  AOnOutput: TGittanOutputEvent; const AInput: string = '';
  ACancel: TGittanCancelEvent = nil): boolean;
var
  P: TProcess;
  Writer: TToolInputWriter;
  Skip: array of string;
  i: integer;
  Got, OutOpen, ErrOpen, Spawned, IsGit: boolean;
  OutLen, ErrLen: SizeInt;
  Began: QWord;
begin
  AOutput := '';
  AError := '';
  OutLen := 0;
  ErrLen := 0;
  AStatus := -1;
  Result := False;
  Spawned := False;
  Began := GetTickCount64;
  { Whether the Git Log takes the tool for git is asked as it starts:
    SetGitExe may give git another path while it runs, and git's
    credential command run by the old one must still keep no output. }
  IsGit := (CmdLog <> nil) and CmdLog.IsGitExe(AExe);
  { An argument is passed as a C string (Windows: in the command line),
    which a NUL ends: the tool would get less than the caller checked
    or meant. }
  for i := 0 to High(AArgs) do
    if Pos(#0, AArgs[i]) > 0 then
    begin
      AError := Format('An argument with a NUL character cannot be passed to %s; ' +
        'nothing was run.', [ExtractFileName(AExe)]);
      Exit(False);
    end;
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  { TProcess makes each argument a C string with StrNew, which gives nil
    for an empty one, and nil ends the argument list: the empty argument
    and every one after it would be lost and the tool run with what is
    left (git config <key> "" reads the key instead of setting it). The
    call fails instead, so the mistake shows. Windows quotes an empty
    argument as "" (WindowsArg) and passes it. }
  for i := 0 to High(AArgs) do
    if AArgs[i] = '' then
    begin
      if i = 0 then
        AError := Format('An empty argument cannot be passed to %s here, as the first; ' +
          'nothing was run.', [ExtractFileName(AExe)])
      else
        AError := Format('An empty argument cannot be passed to %s here, after "%s"; ' +
          'nothing was run.', [ExtractFileName(AExe), AArgs[i - 1]]);
      Exit(False);
    end;
  {$ENDIF}
  Writer := nil;
  P := TProcess.Create(nil);
  try
    P.Executable := AExe;
    P.CurrentDirectory := ADir;
    for i := 0 to High(AArgs) do
      P.Parameters.Add(ProcessArg(AArgs[i]));
    SetLength(Skip, Length(ASkip) + Length(AEnv));
    for i := 0 to High(ASkip) do
      Skip[i] := ASkip[i];
    for i := 0 to High(AEnv) do
      Skip[Length(ASkip) + i] := Copy(AEnv[i], 1, Pos('=', AEnv[i]));
    CopyEnvironment(P, Skip);
    for i := 0 to High(AEnv) do
      P.Environment.Add(AEnv[i]);
    P.Options := [poNoConsole, poUsePipes];
    { Windows makes the pipes this size (TProcess's 1 KB otherwise), and
      as WaitForGit waits on the process, not the pipe, a tool writing
      a megabyte (git cat-file --batch-check) went a kilobyte for every
      wait, ten seconds in all; Unix leaves its own. }
    P.PipeBufferSize := 64 * 1024;
    try
      SpawnProcess(P);
    except
      Exit(False);
    end;
    Spawned := True;
    { The input ends once AInput is written (at once without one): a
      hook or an alias that reads it would otherwise wait for ever, and
      the app with it. }
    if AInput <> '' then
      Writer := TToolInputWriter.Create(P, AInput)
    else
      P.CloseInput;
    OutOpen := True;
    ErrOpen := True;
    repeat
      if Assigned(ACancel) and ACancel() then
      begin
        P.Terminate(1);
        AStatus := -1;
        Exit(False);
      end;
      Got := ReadPipe(P.Output, AOutput, OutLen, AOnOutput);
      if ReadPipe(P.Stderr, AError, ErrLen, AOnOutput) then
        Got := True;
      if not Got then
        if P.Running then
          WaitForGit(P, OutOpen, ErrOpen)
        else
          Break;
    until False;
    { What the tool left in the pipes, until they are empty; the cancel
      is asked here too, as the guard counts this output. }
    while ReadPipe(P.Output, AOutput, OutLen, AOnOutput) do
      if Assigned(ACancel) and ACancel() then
        Exit(False);
    while ReadPipe(P.Stderr, AError, ErrLen, AOnOutput) do
      if Assigned(ACancel) and ACancel() then
        Exit(False);
    AStatus := P.ExitStatus;
    Result := True;
  finally
    { The buffers to what was read, on every way out. }
    SetLength(AOutput, OutLen);
    SetLength(AError, ErrLen);
    { The Git Log panel's line (gittan.cmdlog); the log is gone while
      the program ends. A log that cannot take the line (no memory)
      must not keep the tool from being cleaned up below, nor turn a
      command that worked into one that raised. }
    try
      if CmdLog <> nil then
        CmdLog.Add(AExe, ADir, AArgs, IsGit, integer(GetTickCount64 - Began), Spawned,
          LogStatus(Result, AStatus), AOutput, AError);
    except
    end;
    { The tool has ended (or was ended); the writer is told to stop, as
      the pipe may still be held by what the tool left behind. }
    if Writer <> nil then
    begin
      StopInputWriter(Writer);
      Writer.Free;
    end;
    P.Free;
  end;
end;

{ A failed tool's reason is what it wrote, on both streams in their
  order: a pre-push hook's output (husky's "pre-push script failed", the
  tests it ran) is on stdout, git's own "failed to push some refs" on
  stderr, and either alone says little. Progress is read as the terminal
  last showed it. Blank space is trimmed but not an escape sequence (a
  hook's color) at the start, which Trim would cut the ESC of. AOutput
  is emptied. }
procedure JoinFailure(var AOutput, AError: string);
const
  Blank: array[0..3] of char = (' ', #9, #10, #13);
begin
  AError := ResolveReturns(AError).Trim(Blank);
  AOutput := ResolveReturns(AOutput).Trim(Blank);
  if AOutput <> '' then
    if AError = '' then
      AError := AOutput
    else
      AError := AOutput + LineEnding + AError;
  AOutput := '';
end;

{ Whether AEnv sets the variable AName ("NAME=..."). }
function HasEnvName(const AEnv: array of string; const AName: string): boolean;
var
  i: integer;
begin
  for i := 0 to High(AEnv) do
    if Copy(AEnv[i], 1, Length(AName) + 1) = AName + '=' then
      Exit(True);
  Result := False;
end;

{ RunGitEnv without the exit status looked at: true when git ran, with
  its status in AStatus as RunTool gives it (LogStatus decodes it), for
  a command whose exit code 1 is no failure. }
function RunGitStatus(const ADir: string; const AArgs, AEnv: array of string;
  out AOutput, AError: string; const AIndexFile: string;
  AOnOutput: TGittanOutputEvent; ACancel: TGittanCancelEvent;
  const AInput: string; out AStatus: integer): boolean;
var
  Args, Env: array of string;
  i: integer;
  Run: TGitRun;
  Entry: string;
begin
  Run := GGitRun;
  SetLength(Args, 6 + Length(AArgs));
  Args[0] := '-c';
  { The three settings here are the ones the Git Log leaves out of its
    short line (EveryCallSetting in gittan.cmdlog). }
  Args[1] := 'core.quotepath=false';
  { With it git writes a blank context line as an empty line, not a
    space, and the readers of a hunk would lose the line. }
  Args[2] := '-c';
  Args[3] := 'diff.suppressBlankEmpty=false';
  { With it git log writes gpg's or ssh-keygen's text before each
    commit, whatever --format says, and the readers would lose the
    records. }
  Args[4] := '-c';
  Args[5] := 'log.showSignature=false';
  for i := 0 to High(AArgs) do
    Args[6 + i] := AArgs[i];
  SetLength(Env, Length(AEnv) + 4);
  for i := 0 to High(AEnv) do
    Env[i] := AEnv[i];
  i := Length(AEnv);
  { A caller's own LC_ALL stands (the search's UTF-8 one, so -i folds
    the case of more than ASCII). }
  if HasEnvName(AEnv, 'LC_ALL') then
    Env[i] := 'GIT_TERMINAL_PROMPT=0'
  else
    Env[i] := 'LC_ALL=C';
  Env[i + 1] := 'GIT_TERMINAL_PROMPT=0';
  { git status refreshes the index when it may, under index.lock; the
    watcher's poll would then make a commit started meanwhile fail. A
    caller that wants just that (RefreshIndex) passes its own. }
  if HasEnvName(AEnv, 'GIT_OPTIONAL_LOCKS') then
    Env[i + 2] := 'GIT_TERMINAL_PROMPT=0'
  else
    Env[i + 2] := 'GIT_OPTIONAL_LOCKS=0';
  if AIndexFile <> '' then
    Env[i + 3] := 'GIT_INDEX_FILE=' + AIndexFile
  else
    SetLength(Env, i + 3);
  { No editor: nobody could use it (started from the Dock git says
    "Terminal is dumb", with core.editor "code --wait" the main thread
    waits for a tab to close), so a command that wants one, a signed tag
    without a message or a pull that rebases interactively, gets an
    empty text or the todo as it is. A caller's own editor (a rebase's
    todo) stands. }
  if not HasEnvName(AEnv, 'GIT_EDITOR') then
    Env := Concat(Env, ['GIT_EDITOR=:']);
  if not HasEnvName(AEnv, 'GIT_SEQUENCE_EDITOR') then
    Env := Concat(Env, ['GIT_SEQUENCE_EDITOR=:']);
  for Entry in Run.Env do
    if not HasEnvName(AEnv, Copy(Entry, 1, Pos('=', Entry) - 1)) then
      Env := Concat(Env, [Entry]);
  { The user's own GIT_INDEX_FILE goes even when none is given. }
  Result := RunTool(Run.Exe, ADir, Args, ['GIT_INDEX_FILE='], Env, AOutput, AError,
    AStatus, AOnOutput, AInput, ACancel);
  if not Result then
    if Assigned(ACancel) and ACancel() then
      AError := ''
    else if AError = '' then
      AError := GitNotRunMessage(GGitExe);
end;

function RunGitEnv(const ADir: string; const AArgs, AEnv: array of string;
  out AOutput, AError: string; const AIndexFile: string;
  AOnOutput: TGittanOutputEvent; ACancel: TGittanCancelEvent;
  const AInput: string): boolean;
var
  Status: integer;
begin
  if not RunGitStatus(ADir, AArgs, AEnv, AOutput, AError, AIndexFile, AOnOutput, ACancel,
    AInput, Status) then
    Exit(False);
  Result := Status = 0;
  if not Result then
  begin
    JoinFailure(AOutput, AError);
    if IsMissingDeveloperTools(AError) then
      AError := MissingDeveloperToolsMessage;
  end;
end;

function RemoteUrlsIn(const ADir: string): string;
var
  Err: string;
begin
  if not RunGitIn(ADir, ['config', '--get-regexp', '^remote\..*\.url$'], Result, Err) then
    Result := '';
end;

function ResolvedRemoteUrlsIn(const ADir: string): string;
var
  Output, Err: string;
begin
  if not RunGitIn(ADir, ['config', '--get-regexp',
    '^(remote\..*\.url|url\..*\.insteadof)$'], Output, Err) then
    Exit('');
  Result := ApplyInsteadOf(Output);
end;

{ -z, since bugtraq.logregex may hold two lines. git exits with 1 when
  no key matches, which is no tracker. }
function IssueTrackerIn(const ADir: string): TGittanIssueTracker;
var
  Output, Err: string;
begin
  if RunGitIn(ADir, ['config', '-z', '--get-regexp', '^bugtraq\.'], Output, Err) then
    Result := ParseIssueTrackerConfig(Output)
  else
    Result := ParseIssueTrackerConfig('');
end;

{ The config file of the repository at ADir, a linked work tree's too. }
function ConfigFileOf(const ADir: string; out AFile, AError: string): boolean;
begin
  Result := RunGitIn(ADir, ['rev-parse', '--git-path', 'config'], AFile, AError);
  if not Result then
    Exit;
  AFile := SetDirSeparators(Trim(AFile));
  if (AFile = '') or not ((AFile[1] in ['/', '\']) or
    ((Length(AFile) > 1) and (AFile[2] = ':'))) then
    AFile := IncludeTrailingPathDelimiter(ADir) + AFile;
end;

{ Makes ALock as git makes its lock files, only when there is none
  (O_EXCL, CREATE_NEW), so it is held by one process at a time; tried for
  a second and a half. The caller closes AHandle and deletes it. }
function MakeLockFile(const ALock: string; out AHandle: THandle): boolean;
const
  GenericWrite = $40000000;
  CreateNew = 1;
var
  Tries: integer;
begin
  Tries := 0;
  repeat
    {$IFDEF WINDOWS}
    AHandle := CreateFileW(PWideChar(UTF8Decode(ALock)), GenericWrite, 0, nil, CreateNew, 0, 0);
    {$ELSE}
    AHandle := THandle(FpOpen(ALock, O_WRONLY or O_CREAT or O_EXCL, &666));
    {$ENDIF}
    Result := AHandle <> THandle(-1);
    if Result then
      Exit;
    Inc(Tries);
    if Tries < 10 then
      Sleep(150);
  until Tries = 10;
end;

{ An empty value cannot go to git config as an argument: RunTool
  refuses an empty one on Unix, where TProcess would end the argument
  list there and git config would read the key instead. The key is
  unset and written into the repository's config file, in a section of
  its own (git takes a section more than once), as "key =", which git
  reads as empty. A file that does not end with a line break gets one
  first, and the section's header is left out when --unset-all left it
  as the file's last line, so a value written again does not pile
  headers up. }
function SetEmptyConfigKey(const ARoot, AKey: string; out AError: string): boolean;
var
  Output, Path, Header, Text, Name: string;
  F: TFileStream;
  Line: string;
  First, Last: integer;
begin
  First := Pos('.', AKey);
  Last := LastDelimiter('.', AKey);
  if (First < 2) or (Last = Length(AKey)) then
  begin
    AError := Format('%s is no config key.', [AKey]);
    Exit(False);
  end;
  Name := Copy(AKey, Last + 1, MaxInt);
  if Last = First then
    Header := '[' + Copy(AKey, 1, First - 1) + ']'
  else
    Header := '[' + Copy(AKey, 1, First - 1) + ' "' + Copy(AKey, First + 1, Last - First - 1) + '"]';
  { --unset-all exits with 5 when the key is not there. }
  RunGitIn(ARoot, ['config', '--local', '--unset-all', AKey], Output, AError);
  AError := '';
  Result := ConfigFileOf(ARoot, Path, AError);
  if not Result then
    Exit;
  try
    F := TFileStream.Create(Path, fmOpenReadWrite or fmShareDenyWrite);
    try
      SetLength(Text, F.Size);
      if F.Size > 0 then
        F.ReadBuffer(Text[1], F.Size);
      Line := '';
      if (Text <> '') and not (Text[Length(Text)] in [#10, #13]) then
        Line := #10;
      Text := TrimRight(Text);
      if not Text.EndsWith(Header) then
        Line := Line + Header + #10;
      Line := Line + #9 + Name + ' ='#10;
      F.Seek(0, soEnd);
      F.WriteBuffer(Line[1], Length(Line));
    finally
      F.Free;
    end;
  except
    on E: Exception do
    begin
      AError := E.Message;
      Result := False;
    end;
  end;
end;

function ApplyInsteadOf(const AConfig: string): string;
const
  UrlKey = 'url.';
  InsteadKey = '.insteadof';
var
  Lines: TStringArray;
  Bases, Prefixes: array of string;
  Line, Key, Value, Best: string;
  p, i, BestLen: integer;
begin
  Result := '';
  Lines := AConfig.Split([#10]);
  Bases := nil;
  Prefixes := nil;
  for Line in Lines do
  begin
    p := Pos(' ', Line);
    if p = 0 then
      Continue;
    Key := Copy(Line, 1, p - 1);
    if (Copy(LowerCase(Key), 1, Length(UrlKey)) = UrlKey) and
      (LowerCase(Copy(Key, Length(Key) - Length(InsteadKey) + 1, MaxInt)) = InsteadKey) then
    begin
      SetLength(Bases, Length(Bases) + 1);
      SetLength(Prefixes, Length(Prefixes) + 1);
      Bases[High(Bases)] := Copy(Key, Length(UrlKey) + 1,
        Length(Key) - Length(UrlKey) - Length(InsteadKey));
      Prefixes[High(Prefixes)] := TrimRight(Copy(Line, p + 1, MaxInt));
    end;
  end;
  for Line in Lines do
  begin
    p := Pos(' ', Line);
    if (p = 0) or (Copy(LowerCase(Line), 1, Length('remote.')) <> 'remote.') then
      Continue;
    Key := Copy(Line, 1, p - 1);
    Value := TrimRight(Copy(Line, p + 1, MaxInt));
    Best := '';
    BestLen := 0;
    for i := 0 to High(Prefixes) do
      if (Length(Prefixes[i]) > BestLen) and (Copy(Value, 1, Length(Prefixes[i])) = Prefixes[i]) then
      begin
        BestLen := Length(Prefixes[i]);
        Best := Bases[i];
      end;
    if BestLen > 0 then
      Value := Best + Copy(Value, BestLen + 1, MaxInt);
    Result := Result + Key + ' ' + Value + #10;
  end;
end;

function RemoteUrlsHold(const AUrls, ARepoPath: string): boolean;
var
  Line, Lower, Path, Rest: string;
  p, Url: integer;
begin
  Result := False;
  if ARepoPath = '' then
    Exit;
  Path := LowerCase(ARepoPath);
  for Line in AUrls.Split([#10]) do
  begin
    Lower := LowerCase(TrimRight(Line));
    Url := Pos(' ', Lower);
    if Url = 0 then
      Continue;
    { The path starts after a slash, or the colon of user@host:owner/repo,
      so another owner whose name ends with this one is not it. }
    p := PosEx(Path, Lower, Url + 1);
    while p > 0 do
    begin
      if Lower[p - 1] in ['/', ':'] then
      begin
        Rest := Copy(Lower, p + Length(Path), MaxInt);
        if (Rest = '') or (Rest = '.git') or (Rest[1] = '/') then
          Exit(True);
      end;
      p := PosEx(Path, Lower, p + 1);
    end;
  end;
end;

{ Whether a line of AFetch (remote.<name>.fetch) other than one for
  branches writes ATracking: refs/pull/*/head:refs/remotes/origin/pr/*
  writes refs/remotes/origin/pr/7. }
function FetchedFromElsewhere(AFetch: TStrings; const ATracking: string): boolean;
var
  i, p: integer;
  Spec, Dest, Tail: string;
begin
  for i := 0 to AFetch.Count - 1 do
  begin
    Spec := Trim(AFetch[i]);
    if (Spec <> '') and (Spec[1] = '+') then
      Delete(Spec, 1, 1);
    p := Pos(':', Spec);
    if (p = 0) or (Copy(Spec, 1, Length('refs/heads/')) = 'refs/heads/') then
      Continue;
    Dest := Copy(Spec, p + 1, MaxInt);
    p := Pos('*', Dest);
    if p = 0 then
    begin
      if Dest = ATracking then
        Exit(True);
      Continue;
    end;
    Tail := Copy(Dest, p + 1, MaxInt);
    if (Length(ATracking) >= Length(Dest)) and
      (Copy(ATracking, 1, p - 1) = Copy(Dest, 1, p - 1)) and
      (Copy(ATracking, Length(ATracking) - Length(Tail) + 1, MaxInt) = Tail) then
      Exit(True);
  end;
  Result := False;
end;

{ Each line of for-each-ref is "branch<TAB>remote<TAB>refs/heads/x<TAB>
  refs/remotes/origin/x", the last three empty without an upstream; a
  branch that follows another kind of ref (refs/pull/7/head), or whose
  remote-tracking ref is fetched from one, is left to git's own [gone],
  as ls-remote is asked for the branches alone; each of ls-remote's is
  "<id><TAB>refs/heads/x". Split at tabs alone: DelimitedText reads a
  quote, which a branch name may hold. }
procedure GoneUpstreamsIn(const ADir: string; AList: TStrings);
var
  Output, Err, Line, Remote: string;
  Fields: TStringArray;
  Tracks, Heads, Asked, Fetch: TStringList;
  i: integer;
begin
  AList.Clear;
  if not RunGitIn(ADir, ['for-each-ref',
    '--format=%(refname:lstrip=2)%09%(upstream:remotename)%09%(upstream:remoteref)' +
    '%09%(upstream)', 'refs/heads'], Output, Err) then
    Exit;
  Tracks := TStringList.Create;
  Heads := TStringList.Create;
  Asked := TStringList.Create;
  Fetch := TStringList.Create;
  try
    Tracks.Text := Output;
    { Branch and remote names are case-sensitive: Feature gone while
      feature is still there is gone. }
    Heads.CaseSensitive := True;
    Asked.CaseSensitive := True;
    Heads.Sorted := True;
    for i := 0 to Tracks.Count - 1 do
    begin
      Fields := Tracks[i].Split([#9]);
      if (Length(Fields) < 4) or (Fields[1] = '') or
        (Copy(Fields[2], 1, Length('refs/heads/')) <> 'refs/heads/') then
        Continue;
      Remote := Fields[1];
      if Asked.IndexOf(Remote) < 0 then
      begin
        Asked.Add(Remote);
        if RunGitEnv(ADir, ['ls-remote', '--heads', Remote], RemoteEnvironmentIn(ADir),
          Output, Err) then
        begin
          for Line in Output.Split([#10]) do
            if Pos(#9, Line) > 0 then
              Heads.Add(Remote + #9 + Copy(Line, Pos(#9, Line) + 1, MaxInt));
        end
        else
          { Not reached: one ref stands for it, which no branch matches. }
          Heads.Add(Remote + #9#9);
      end;
      if (Heads.IndexOf(Remote + #9#9) < 0) and
        (Heads.IndexOf(Remote + #9 + Fields[2]) < 0) then
      begin
        Fetch.Clear;
        if RunGitIn(ADir, ['config', '--get-all', 'remote.' + Remote + '.fetch'],
          Output, Err) then
          Fetch.Text := Output;
        if not FetchedFromElsewhere(Fetch, Fields[3]) then
          AList.Add(Fields[0]);
      end;
    end;
  finally
    Tracks.Free;
    Heads.Free;
    Asked.Free;
    Fetch.Free;
  end;
end;

function TGittanRepo.RunGit(const ADir: string; const AArgs: array of string;
  out AOutput: string; const AIndexFile: string): boolean;
var
  Err: string;
begin
  Result := RunGitIn(ADir, AArgs, AOutput, Err, AIndexFile);
  if not Result then
    FError := Err;
end;

function TGittanRepo.RunAsked(const AArgs: array of string; out AOutput: string): boolean;
var
  Err: string;
begin
  Result := RunGitEnv(FRoot, AArgs, [], AOutput, Err, '', nil, FCancel);
  if not Result then
    FError := Err;
end;

function GitVersionOf(const AExe: string; out AVersion: string;
  out AMajor, AMinor: integer): boolean;
var
  Output, Err: string;
  Status: integer;
begin
  AVersion := '';
  AMajor := 0;
  AMinor := 0;
  Result := (AExe <> '') and RunTool(AExe, GetTempDir, ['--version'], [], ['LC_ALL=C'],
    Output, Err, Status, nil) and (Status = 0) and
    ParseGitVersion(Output, AVersion, AMajor, AMinor);
end;

function RunCli(const AExe, ADir: string; const AArgs, AEnv: array of string;
  out AOutput, AError: string; const AInput: string;
  ACancel: TGittanCancelEvent): boolean;
var
  Status: integer;
begin
  if not RunTool(AExe, ADir, AArgs, [], AEnv, AOutput, AError, Status, nil, AInput,
    ACancel) then
  begin
    if (AError = '') and not (Assigned(ACancel) and ACancel()) then
      AError := 'Could not run ' + AExe;
    Exit(False);
  end;
  Result := Status = 0;
  if not Result then
    JoinFailure(AOutput, AError);
end;

function RunAgentCli(const AExe, ADir: string; const AArgs: array of string;
  const AInput: string; ACancel: TGittanCancelEvent; out AOutput, AError: string;
  const ASkip: array of string): boolean;
var
  Status: integer;
begin
  if not RunTool(AExe, ADir, AArgs, ASkip, [], AOutput, AError, Status, nil, AInput,
    ACancel) then
  begin
    if (AError = '') and not (Assigned(ACancel) and ACancel()) then
      AError := 'Could not run ' + AExe;
    Exit(False);
  end;
  Result := Status = 0;
  AError := Trim(ResolveReturns(AError));
end;

{ The NUL-separated fields of the output of a git command run with -z; a
  trailing NUL ends the last field and adds none. }
procedure SplitNul(const AOutput: string; AFields: TStrings);
var
  Start, i: integer;
begin
  AFields.Clear;
  Start := 1;
  for i := 1 to Length(AOutput) do
    if AOutput[i] = #0 then
    begin
      AFields.Add(Copy(AOutput, Start, i - Start));
      Start := i + 1;
    end;
  if Start <= Length(AOutput) then
    AFields.Add(Copy(AOutput, Start, MaxInt));
end;

{ Writes AText to AFileName byte for byte. }
{ AList as git reads a --pathspec-from-file with --pathspec-file-nul:
  each entry ended by a NUL. }
function NulList(AList: TStrings): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to AList.Count - 1 do
    Result := Result + AList[i] + #0;
end;

procedure AddArg(var AArgs: TStringArray; const S: string);
begin
  SetLength(AArgs, Length(AArgs) + 1);
  AArgs[High(AArgs)] := S;
end;

procedure WriteBytes(const AFileName, AText: string);
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(AFileName, fmCreate);
  try
    if AText <> '' then
      Stream.WriteBuffer(AText[1], Length(AText));
  finally
    Stream.Free;
  end;
end;

{ ALine without the CR a Windows line end leaves before its LF. }
function LineWithoutCr(const ALine: string): string;
begin
  Result := ALine;
  if (Result <> '') and (Result[Length(Result)] = #13) then
    SetLength(Result, Length(Result) - 1);
end;

{ TGittanRepo }

destructor TGittanRepo.Destroy;
begin
  UnlockIndex(False);
  FHashKeys.Free;
  DropTempIndex;
  inherited Destroy;
end;

function TGittanRepo.Open(const ADir: string): boolean;
var
  Top: string;
  Lines: TStringArray;
begin
  Close;
  if not DirectoryExists(ADir) then
  begin
    FError := Format('Folder not found: %s', [ADir]);
    Exit(False);
  end;
  Result := RunGit(ADir, ['rev-parse', '--show-toplevel', '--absolute-git-dir'], Top);
  if Result then
  begin
    { Only the line ends go: a folder may end in a space. }
    Lines := Top.Split([#10]);
    if Length(Lines) > 0 then
      FRoot := LineWithoutCr(Lines[0]);
    if Length(Lines) > 1 then
      FGitDir := LineWithoutCr(Lines[1]);
  end
  { git's message is in English (RunGit sets LC_ALL=C), so the common
    case gets a shorter one; any other failure keeps git's own. }
  else if Pos('not a git repository', FError) > 0 then
    FError := Format('Not a git repository: %s', [ADir]);
end;

procedure TGittanRepo.OpenAt(const ARoot, AGitDir: string);
begin
  Close;
  FRoot := ARoot;
  FGitDir := AGitDir;
end;

procedure TGittanRepo.Close;
begin
  DropTempIndex;
  FRoot := '';
  FGitDir := '';
  FLfsStore := '';
  FFetchHead := '';
  FError := '';
  FBase := '';
  FWholeTree := False;
end;

function TGittanRepo.DiffBase: string;
begin
  if FBase = '' then
    Result := 'HEAD'
  else
    Result := FBase;
end;

function TGittanRepo.IsRange: boolean;
begin
  Result := Pos('..', FBase) > 0;
end;

{ The two ends of a range Base, HEAD for one left out. }
procedure TGittanRepo.SplitRange(out ALeft, ARight: string);
var
  p: integer;
begin
  p := Pos('..', FBase);
  ALeft := Copy(FBase, 1, p - 1);
  ARight := Copy(FBase, p + 2, MaxInt);
  if Copy(ARight, 1, 1) = '.' then
    Delete(ARight, 1, 1);
  if ALeft = '' then
    ALeft := 'HEAD';
  if ARight = '' then
    ARight := 'HEAD';
end;

function TGittanRepo.FullPath(const APath: string): string;
begin
  Result := IncludeTrailingPathDelimiter(FRoot) + SetDirSeparators(APath);
end;

{ The id of the empty tree, which depends on the repository's hash
  function: the base of a diff before the first commit. }
function TGittanRepo.EmptyTree: string;
var
  Format: string;
begin
  if RunGit(FRoot, ['rev-parse', '--show-object-format'], Format) and
    (Trim(Format) = 'sha256') then
    Result := '6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321'
  else
    Result := '4b825dc642cb6eb9a060e54bf8d69288fbee4904';
end;

{ ---------------------------------------------------------------------------
  The whole tree through a temporary index
  ---------------------------------------------------------------------------
  `git diff <commit>` compares the commit with the work tree, but only for
  the paths the index knows: an untracked file is never in it, and a path
  the commit has but the index lacks reads as deleted. So a snapshot that
  holds the untracked files is compared through an index of its own: a
  copy of the repository's, with every file of the work tree added in
  intent (-N: the entry without its content, so no object is written) and
  the deleted ones dropped (-A) before each diff. The copy is made once
  per TGittanRepo and refreshed, since git then re-stats only what moved;
  the repository's own index is never written. The snapshot is built the
  same way, with the contents added (write-tree needs them). }

{ The repository's index file: in the git dir of the work tree (a linked
  work tree has one of its own). }
{ git status, not update-index --refresh, which holds index.lock for the
  whole refresh (428 of 429 ms with 20 000 touched files): status takes
  it for the write alone (12 to 17 ms) and leaves the index as it was
  when another git holds it. }
function TGittanRepo.RefreshIndex: boolean;
var
  Output, Target: string;
begin
  Result := False;
  if (FRoot = '') or not IndexTarget(Target) or FileExists(Target + '.lock') then
    Exit;
  Result := RunGitEnv(FRoot, ['status', '--porcelain', '-uno', '--no-renames',
    '--ignore-submodules=all'], ['GIT_OPTIONAL_LOCKS=1'], Output, FError) and
    not FileExists(Target + '.lock');
end;

function TGittanRepo.IndexPath: string;
var
  Dir: string;
begin
  Result := '';
  Dir := GitDir;
  if Dir <> '' then
    Result := IncludeTrailingPathDelimiter(Dir) + 'index';
end;

{ The target of the symbolic link AName, '' for what is no link. }
function LinkTarget(const AName: string): string;
{$IF NOT (DEFINED(UNIX) OR DEFINED(HAIKU))}
var
  Name, Target: RawByteString;
{$ENDIF}
begin
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  Result := fpReadLink(AName);
  {$ELSE}
  Result := '';
  Name := AName;
  Target := '';
  { It raises for a name that is not there. }
  try
    if FileGetSymLinkTarget(Name, Target) then
      Result := Target;
  except
    Result := '';
  end;
  {$ENDIF}
end;

function PathAbsent(const AFull: string): boolean; forward;

{ Whether the target ALink of a symbolic link is absolute as git takes
  it (is_absolute_path): from the root, and on Windows from a drive
  too. Elsewhere a colon or a backslash is a character of a name like
  any other, and "a:index" a file beside the link. }
function AbsoluteLink(const ALink: string): boolean;
begin
  {$IFDEF WINDOWS}
  Result := (ALink <> '') and ((ALink[1] in ['/', '\']) or ((Length(ALink) > 1) and
    (ALink[1] in ['A'..'Z', 'a'..'z']) and (ALink[2] = ':')));
  {$ELSE}
  Result := (ALink <> '') and (ALink[1] = '/');
  {$ENDIF}
end;

{ APath up to its last separator, that one included: what a relative
  link target is put after. Not ExtractFilePath, which cuts at a
  backslash and a colon on every system. }
function LinkFolder(const APath: string): string;
var
  i: integer;
begin
  i := Length(APath);
  while (i > 0) and (APath[i] <> '/') {$IFDEF WINDOWS} and (APath[i] <> '\'){$ENDIF} do
    Dec(i);
  Result := Copy(APath, 1, i);
end;

{ The file git locks and writes for the index: the index's path, or
  what a symbolic link there leads to, followed as git's lockfile does
  it (resolve_symlink): through five links at most, an absolute target
  (AbsoluteLink) taken as it is and a relative one put in the place of
  the link's name, the path not tidied, so the system reads it as it
  does git's.
  False, with Error, when nothing is open or the fifth link leads to
  one more: git locks beside that link then and would write its index
  over it, which is not followed here. }
function TGittanRepo.IndexTarget(out ATarget: string): boolean;
const
  GitLinkDepth = 5;
var
  Link: string;
  n: integer;
begin
  ATarget := IndexPath;
  if ATarget = '' then
  begin
    FError := 'No repository is open.';
    Exit(False);
  end;
  for n := 1 to GitLinkDepth + 1 do
  begin
    Link := LinkTarget(ATarget);
    if Link = '' then
      Exit(True);
    if n > GitLinkDepth then
      Break;
    if AbsoluteLink(Link) then
      ATarget := Link
    else
      ATarget := LinkFolder(ATarget) + Link;
  end;
  FError := 'The index is a symbolic link through too many others: ''' + IndexPath + '''.';
  Result := False;
end;

function TGittanRepo.GitDir: string;
begin
  Result := FGitDir;
end;

{ A rebase keeps its state in rebase-merge (the default backend) or
  rebase-apply, which git am also uses (with an "applying" file). A
  cherry-pick or revert of several commits also leaves a sequencer
  directory, but its _HEAD file is there while it stops. }
function TGittanRepo.Operation: string;
var
  Dir: string;
begin
  Result := '';
  Dir := GitDir;
  if Dir = '' then
    Exit;
  Dir := IncludeTrailingPathDelimiter(Dir);
  if DirectoryExists(Dir + 'rebase-merge') or
    (DirectoryExists(Dir + 'rebase-apply') and not FileExists(Dir + 'rebase-apply' +
    PathDelim + 'applying')) then
    Result := 'rebasing'
  else if DirectoryExists(Dir + 'rebase-apply') then
    Result := 'applying patches'
  else if FileExists(Dir + 'MERGE_HEAD') then
    Result := 'merging'
  else if FileExists(Dir + 'CHERRY_PICK_HEAD') then
    Result := 'cherry-picking'
  else if FileExists(Dir + 'REVERT_HEAD') then
    Result := 'reverting'
  else if FileExists(Dir + 'BISECT_LOG') then
    Result := 'bisecting';
end;

{ index.lock is made as git makes it, only when there is none (O_EXCL,
  CREATE_NEW), so it is held by one process at a time, and where git
  makes it: beside the file a linked index leads to (IndexTarget), not
  beside the link, where no git would look for it. The new index goes
  in through WriteFileReplacing, a rename over the old one as git does
  it, before the lock is taken away; the target found as the lock was
  taken is the one read and written, whatever the link says later. }
function TGittanRepo.LockIndex: boolean;
var
  Lock: string;
begin
  Result := False;
  if FIndexLocked then
  begin
    FError := 'The index is locked already.';
    Exit;
  end;
  if not IndexTarget(FIndexTarget) then
    Exit;
  FLockLeft := '';
  Lock := FIndexTarget + '.lock';
  FIndexLocked := MakeLockFile(Lock, FIndexLock);
  if not FIndexLocked then
  begin
    FError := 'Unable to create ''' + Lock + ''': another git process seems to be running ' +
      'in this repository.';
    Exit;
  end;
  FLockedIndex := TempFileName('gittan-locked-index-');
  try
    { No index yet is an empty one to git, as a missing file is. }
    if FileExists(FIndexTarget) then
      WriteBytes(FLockedIndex, ReadFileBytes(FIndexTarget));
    Result := True;
  except
    on E: Exception do
    begin
      FError := 'The index could not be read: ' + E.Message;
      UnlockIndex(False);
    end;
  end;
end;

function TGittanRepo.RunLocked(const AArgs: array of string; out AOutput: string): boolean;
begin
  AOutput := '';
  if not FIndexLocked then
  begin
    FError := 'The index is not locked.';
    Exit(False);
  end;
  Result := RunGit(FRoot, AArgs, AOutput, FLockedIndex);
end;

{ A lock that cannot be removed (the git directory read-only since,
  say) stays in every git's way: said with its path, after the error of
  a write that failed too, and kept in LockLeft. Removed it is only
  when the system says nothing is at its path (PathAbsent): with the
  folder closed to searching the removal fails and so does every look
  for the file, which is still there when the folder opens again.
  IndexWritten keeps the two apart for a caller: the new index in
  place, whatever became of the lock. }
function TGittanRepo.UnlockIndex(AWrite: boolean): boolean;
var
  Lock, Left: string;
begin
  Result := True;
  if not FIndexLocked then
    Exit;
  FLockLeft := '';
  FIndexWritten := False;
  Lock := FIndexTarget + '.lock';
  if AWrite then
    try
      Result := FileExists(FLockedIndex) and
        WriteFileReplacing(FIndexTarget, ReadFileBytes(FLockedIndex), &666);
      FIndexWritten := Result;
      if not Result then
        FError := 'The new index could not be written.';
    except
      on E: Exception do
      begin
        FError := 'The new index could not be written: ' + E.Message;
        Result := False;
      end;
    end;
  FileClose(FIndexLock);
  if not DeleteFile(Lock) and not PathAbsent(Lock) then
  begin
    FLockLeft := Lock;
    Left := 'The lock on the index could not be removed: delete ''' + Lock +
      ''', or git cannot write the index.';
    if Result then
      FError := Left
    else
      FError := FError + LineEnding + Left;
    Result := False;
  end;
  FIndexLocked := False;
  DeleteFile(FLockedIndex);
  DeleteFile(FLockedIndex + '.lock');
  FLockedIndex := '';
  FIndexTarget := '';
end;

function TGittanRepo.RebaseBranch: string;
const
  { A typed array, not an array constructor: FPC 3.2.2 gets a for-in
    over a constructor of strings wrong. }
  RebaseDirs: array[0..1] of string = ('rebase-merge', 'rebase-apply');
var
  Dir, Sub: string;
  Lines: TStringList;
begin
  Result := '';
  Dir := GitDir;
  if Dir = '' then
    Exit;
  for Sub in RebaseDirs do
    if FileExists(IncludeTrailingPathDelimiter(Dir) + Sub + PathDelim + 'head-name') then
    begin
      Lines := TStringList.Create;
      try
        Lines.LoadFromFile(IncludeTrailingPathDelimiter(Dir) + Sub + PathDelim + 'head-name');
        if Lines.Count > 0 then
          Result := Trim(Lines[0]);
      finally
        Lines.Free;
      end;
      if Pos('refs/heads/', Result) = 1 then
        Delete(Result, 1, Length('refs/heads/'));
      { A rebase of a detached HEAD writes "detached HEAD". }
      if Pos(' ', Result) > 0 then
        Result := '';
      Exit;
    end;
end;

function TGittanRepo.OperationProgress(out APos, ATotal: integer): boolean;

  function Counter(const AFile: string): integer;
  var
    Lines: TStringList;
  begin
    Result := 0;
    if not FileExists(AFile) then
      Exit;
    Lines := TStringList.Create;
    try
      Lines.LoadFromFile(AFile);
      if Lines.Count > 0 then
        Result := StrToIntDef(Trim(Lines[0]), 0);
    finally
      Lines.Free;
    end;
  end;

var
  Dir: string;
begin
  APos := 0;
  ATotal := 0;
  Result := False;
  Dir := GitDir;
  if Dir = '' then
    Exit;
  Dir := IncludeTrailingPathDelimiter(Dir);
  if DirectoryExists(Dir + 'rebase-merge') then
  begin
    APos := Counter(Dir + 'rebase-merge' + PathDelim + 'msgnum');
    ATotal := Counter(Dir + 'rebase-merge' + PathDelim + 'end');
  end
  else if DirectoryExists(Dir + 'rebase-apply') then
  begin
    APos := Counter(Dir + 'rebase-apply' + PathDelim + 'next');
    ATotal := Counter(Dir + 'rebase-apply' + PathDelim + 'last');
  end;
  Result := ATotal > 0;
  if not Result then
    APos := 0;
end;

{ Copies the repository's index to ATarget; no index (nothing staged
  since init) leaves ATarget absent, which git takes as empty: a file
  there, even an empty one, git refuses ("index file smaller than
  expected"), so it is deleted. }
function TGittanRepo.CopyIndex(const ATarget: string): boolean;
var
  Source: string;
  Stream: TMemoryStream;
begin
  Result := True;
  Source := IndexPath;
  if (Source = '') or not FileExists(Source) then
  begin
    if FileExists(ATarget) then
      Result := DeleteFile(ATarget);
    Exit;
  end;
  Stream := TMemoryStream.Create;
  try
    try
      Stream.LoadFromFile(Source);
      Stream.SaveToFile(ATarget);
    except
      Result := False;
    end;
  finally
    Stream.Free;
  end;
end;

{ A commit Gittan makes for itself (a snapshot, a stash with its
  untracked files), reachable from nothing and never shared: it gets an
  identity of its own, since commit-tree refuses to run without a name
  and an e-mail, which a fresh machine (or a CI runner) does not have.
  commit-tree signs only with -S, whatever commit.gpgSign says. AParent
  may be empty. }
function TGittanRepo.CommitTree(const ATree, AParent, AMessage: string;
  out AId: string; ACancellable: boolean): boolean;
var
  Args: array of string;
begin
  Args := ['-c', 'user.name=Gittan', '-c', 'user.email=gittan@localhost', 'commit-tree',
    ATree, '-m', AMessage];
  if AParent <> '' then
    Args := Concat(Args, ['-p', AParent]);
  if ACancellable then
    Result := RunAsked(Args, AId)
  else
    Result := RunGit(FRoot, Args, AId);
  AId := Trim(AId);
end;

function TGittanRepo.WholeTreeActive: boolean;
begin
  Result := FWholeTree and (FBase <> '') and not IsRange;
end;

{ The temporary index for the whole tree comparison, brought up to date
  with the work tree; empty when the comparison does not apply, or the
  index could not be made (the diff then runs with the repository's). }
function TGittanRepo.CompareIndex: string;
var
  Output: string;
begin
  Result := '';
  if not WholeTreeActive then
    Exit;
  if FTempIndex = '' then
  begin
    FTempIndex := TempFileName('gittan-index-');
    if not CopyIndex(FTempIndex) then
    begin
      DropTempIndex;
      Exit;
    end;
  end;
  if (FIndexPass = 0) or not FIndexAdded then
  begin
    RunGit(FRoot, ['add', '-A', '-N'], Output, FTempIndex);
    FIndexAdded := FIndexPass > 0;
  end;
  Result := FTempIndex;
end;

procedure TGittanRepo.SetWholeTree(AValue: boolean);
begin
  FWholeTree := AValue;
  if not AValue then
    DropTempIndex;
end;

procedure TGittanRepo.DropTempIndex;
begin
  if FTempIndex <> '' then
  begin
    DeleteFile(FTempIndex);
    DeleteFile(FTempIndex + '.lock');
    FTempIndex := '';
  end;
end;

function TGittanRepo.HasCommit(const ARef: string): boolean;
var
  Id: string;
begin
  Result := (FRoot <> '') and (ARef <> '') and
    RunGit(FRoot, ['rev-parse', '--verify', '-q', ARef + '^{commit}'], Id);
end;

function TGittanRepo.IsCompareRef(const ARef: string): boolean;
var
  Sides: TStringArray;
  Side: string;
  Any: boolean;
begin
  if Pos('...', ARef) > 0 then
    Sides := ARef.Split(['...'])
  else
    Sides := ARef.Split(['..']);
  if Length(Sides) = 0 then
    Exit(False);
  if Length(Sides) = 1 then
    SetLength(Sides, 2);
  if Length(Sides) > 2 then
    Exit(False);
  Any := False;
  for Side in Sides do
    if Side <> '' then
    begin
      if (Side[1] = '-') or not HasCommit(Side) then
        Exit(False);
      Any := True;
    end;
  Result := Any;
end;

function TGittanRepo.ConflictMarkerSize(const APath: string): integer;
var
  Output, Value: string;
begin
  Result := 7;
  if (FRoot = '') or (APath = '') or not RunGit(FRoot, ['check-attr', '-z',
    'conflict-marker-size', '--', APath], Output) then
    Exit;
  { -z: path NUL attribute NUL value NUL. }
  Value := Output;
  if (Value <> '') and (Value[Length(Value)] = #0) then
    SetLength(Value, Length(Value) - 1);
  if LastDelimiter(#0, Value) > 0 then
    Value := Copy(Value, LastDelimiter(#0, Value) + 1, MaxInt);
  Result := StrToIntDef(Value, 7);
  if (Result < 1) or (Result > 1000) then
    Result := 7;
end;

function TGittanRepo.HasRef(const ARef: string): boolean;
var
  Id: string;
begin
  Result := (FRoot <> '') and (ARef <> '') and
    RunGit(FRoot, ['rev-parse', '--verify', '-q', ARef], Id);
end;

function TGittanRepo.CommitId(const ARef: string): string;
begin
  if (FRoot = '') or (ARef = '') or
    not RunGit(FRoot, ['rev-parse', '--verify', '-q', ARef + '^{commit}'], Result) then
    Exit('');
  Result := Trim(Result);
end;

function TGittanRepo.CountCommits(const AFrom, ATo: string): integer;
var
  Output: string;
begin
  if (FRoot = '') or (AFrom = '') or (ATo = '') or
    not RunGit(FRoot, ['rev-list', '--count', AFrom + '..' + ATo], Output) or
    not TryStrToInt(Trim(Output), Result) then
    Result := -1;
end;

function TGittanRepo.CountCommitsBesides(const AFrom, ATo, ABesides: string): integer;
var
  Output: string;
  Args: array of string;
begin
  if (FRoot = '') or (AFrom = '') or (ATo = '') then
    Exit(-1);
  Args := ['rev-list', '--count', ATo, '^' + AFrom];
  if ABesides <> '' then
    Args := Concat(Args, ['^' + ABesides]);
  if not RunGit(FRoot, Args, Output) or not TryStrToInt(Trim(Output), Result) then
    Result := -1;
end;

function TGittanRepo.UserName: string;
begin
  if (FRoot = '') or not RunGit(FRoot, ['config', 'user.name'], Result) then
    Exit('');
  Result := Trim(Result);
end;

function TGittanRepo.UserEmail: string;
begin
  if (FRoot = '') or not RunGit(FRoot, ['config', 'user.email'], Result) then
    Exit('');
  Result := Trim(Result);
end;

function TGittanRepo.RecentAuthors(AMax: integer): TStringArray;
var
  Output: string;
  Lines, Seen: TStringList;
  i: integer;
begin
  Result := nil;
  if (FRoot = '') or not RunGit(FRoot, ['log', '-n', IntToStr(AMax),
    '--format=%an <%ae>'], Output) then
    Exit;
  Lines := TStringList.Create;
  Seen := TStringList.Create;
  try
    Seen.CaseSensitive := True;
    Seen.Sorted := True;
    Lines.Text := Output;
    for i := 0 to Lines.Count - 1 do
      if (Trim(Lines[i]) <> '') and (Seen.IndexOf(Trim(Lines[i])) < 0) then
      begin
        Seen.Add(Trim(Lines[i]));
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := Trim(Lines[i]);
      end;
  finally
    Seen.Free;
    Lines.Free;
  end;
end;

{ A key with several values (a config edited by hand) is set with
  --replace-all and taken out with --unset-all, where a plain set or
  --unset refuses it, and the local ones would then go before the
  global ones just saved. The identity read back is the one git would
  commit under; one that differs (a worktree or an included config
  still overrides it) is a failure with its reason, not a silent one. }
function TGittanRepo.SetIdentity(const AName, AEmail: string; AGlobal: boolean): boolean;
var
  Output, Scope: string;
begin
  if AGlobal then
    Scope := '--global'
  else
    Scope := '--local';
  Result := (FRoot <> '') and
    RunGit(FRoot, ['config', Scope, '--replace-all', 'user.name', AName], Output) and
    RunGit(FRoot, ['config', Scope, '--replace-all', 'user.email', AEmail], Output);
  if not Result then
    Exit;
  { git exits with 5 when there is nothing to unset. }
  if AGlobal then
  begin
    RunGit(FRoot, ['config', '--local', '--unset-all', 'user.name'], Output);
    RunGit(FRoot, ['config', '--local', '--unset-all', 'user.email'], Output);
  end;
  Result := (UserName = Trim(AName)) and (UserEmail = Trim(AEmail));
  if not Result then
    FError := 'The name and e-mail were saved, but another git config overrides them.';
end;

function TGittanRepo.HasLocalIdentity: boolean;
var
  Output: string;
begin
  Result := (FRoot <> '') and (RunGit(FRoot, ['config', '--local', 'user.name'], Output) or
    RunGit(FRoot, ['config', '--local', 'user.email'], Output));
end;

function TGittanRepo.SignOff(ADefault: boolean): boolean;
var
  Output: string;
begin
  if FRoot = '' then
    Exit(False);
  { git config exits with 1 for a key that is not set. }
  if RunGit(FRoot, ['config', '--local', '--bool', 'gittan.signOff'], Output) then
    Result := Trim(Output) = 'true'
  else
    Result := ADefault;
end;

{ Whether AFileName, expanded, is a file under ARoot reached through
  no link: neither the file nor a folder between the root and it is a
  symbolic link (or on Windows a reparse point), and nothing is in .git,
  so a path a cloned file names cannot read what lies outside the
  checkout or git's own files. }
function IsGitDirName(const APart: string): boolean;
var
  Name: string;
  i: integer;
begin
  Name := APart;
  { A stream of it (.git::$INDEX_ALLOCATION) is the folder itself. }
  i := Pos(':', Name);
  if i > 0 then
    SetLength(Name, i - 1);
  while (Name <> '') and (Name[Length(Name)] in ['.', ' ']) do
    SetLength(Name, Length(Name) - 1);
  if SameText(Name, '.git') then
    Exit(True);
  if not SameText(Copy(Name, 1, 4), 'git~') or (Length(Name) = 4) then
    Exit(False);
  for i := 5 to Length(Name) do
    if not (Name[i] in ['0'..'9']) then
      Exit(False);
  Result := True;
end;

function FileInCheckout(const ARoot, AFileName: string): boolean;

  function IsLink(const APath: string): boolean;
  var
    Link: TRawbyteSymLinkRec;
    Info: TSearchRec;
  begin
    Result := FileGetSymLinkTarget(APath, Link);
    if not Result and (FindFirst(APath, faAnyFile or faSymLink, Info) = 0) then
    begin
      Result := (Info.Attr and faSymLink) <> 0;
      FindClose(Info);
    end;
  end;

var
  Root, Rest, Path: string;
  Parts: TStringArray;
  i: integer;
begin
  Result := False;
  Root := IncludeTrailingPathDelimiter(ExpandFileName(ARoot));
  { The two are expanded from the same root, so its case is the same;
    on a case-sensitive Mac volume /x/repo beside /x/Repo is another
    folder. Windows may give a drive letter in another case. }
  {$IFDEF WINDOWS}
  if not SameText(Copy(AFileName, 1, Length(Root)), Root) then
  {$ELSE}
  if Copy(AFileName, 1, Length(Root)) <> Root then
  {$ENDIF}
    Exit;
  Rest := Copy(AFileName, Length(Root) + 1, MaxInt);
  if Rest = '' then
    Exit;
  Parts := Rest.Split([PathDelim]);
  Path := ExcludeTrailingPathDelimiter(Root);
  for i := 0 to High(Parts) do
  begin
    if Parts[i] = '' then
      Continue;
    { Nothing of git's own: .git/config may hold a remote's token. }
    if IsGitDirName(Parts[i]) then
      Exit;
    Path := Path + PathDelim + Parts[i];
    if IsLink(Path) then
      Exit;
  end;
  Result := FileExists(AFileName);
end;

function TGittanRepo.CommitTemplate(const AFallback: string): string;
var
  Output, FileName, Comment: string;
  Lines: TStringList;
  i: integer;
begin
  Result := '';
  if FRoot = '' then
    Exit;
  if not RunGit(FRoot, ['config', '--path', 'commit.template'], Output) then
    Output := '';
  FileName := Trim(Output);
  if FileName = '' then
  begin
    { The repository's own, a path from the root that a clone brings:
      a file in the checkout, never one beside it (../) or through a
      link, whose text would go into a message to be pushed. }
    if Trim(AFallback) = '' then
      Exit;
    FileName := ExpandFileName(IncludeTrailingPathDelimiter(FRoot) +
      SetDirSeparators(Trim(AFallback)));
    if not FileInCheckout(FRoot, FileName) then
      Exit;
  end
  else
  begin
    FileName := ExpandFileName(IncludeTrailingPathDelimiter(FRoot) + SetDirSeparators(FileName));
    if not FileExists(FileName) then
      FileName := ExpandFileName(SetDirSeparators(Trim(Output)));
  end;
  if not FileExists(FileName) then
    Exit;
  { The comment lines start as git's own do: core.commentString (or
    core.commentChar), '#' when none is set or git picks one (auto). }
  Comment := '';
  if RunGit(FRoot, ['config', 'core.commentString'], Output) or
    RunGit(FRoot, ['config', 'core.commentChar'], Output) then
    Comment := Trim(Output);
  if (Comment = '') or (Comment = 'auto') then
    Comment := '#';
  Lines := TStringList.Create;
  try
    try
      Lines.LoadFromFile(FileName);
    except
      Exit;
    end;
    for i := Lines.Count - 1 downto 0 do
      if Copy(Lines[i], 1, Length(Comment)) = Comment then
        Lines.Delete(i);
    while (Lines.Count > 0) and (Trim(Lines[Lines.Count - 1]) = '') do
      Lines.Delete(Lines.Count - 1);
    for i := 0 to Lines.Count - 1 do
      if i = 0 then
        Result := Lines[i]
      else
        Result := Result + LineEnding + Lines[i];
  finally
    Lines.Free;
  end;
end;

{ The branch's own branch.<name>.rebase comes before pull.rebase, so
  one that is set is set to the choice too. }
function TGittanRepo.SetPullMode(ARebase: boolean): boolean;
const
  Value: array[boolean] of string = ('false', 'true');
var
  Output, Name: string;
begin
  if FRoot = '' then
    Exit(False);
  Name := Branch;
  if (Name <> '') and RunGit(FRoot, ['config', 'branch.' + Name + '.rebase'], Output) and
    not RunGit(FRoot, ['config', '--local', 'branch.' + Name + '.rebase', Value[ARebase]],
    Output) then
    Exit(False);
  if ARebase then
    Exit(RunGit(FRoot, ['config', '--local', 'pull.rebase', 'true'], Output));
  Result := RunGit(FRoot, ['config', '--local', 'pull.rebase', 'false'], Output) and
    RunGit(FRoot, ['config', '--local', 'pull.ff', 'true'], Output);
end;

{ --unset fails (5) when the key is not there, which is what off is. }
function TGittanRepo.SetSignOff(ASignOff: boolean; ADefault: boolean): boolean;
var
  Output, Err: string;
begin
  if FRoot = '' then
    Exit(False);
  { Against the default the key says so; with it the key goes, so a
    change of the default reaches the repository. }
  if ASignOff <> ADefault then
    Exit(RunGit(FRoot, ['config', '--local', '--replace-all', 'gittan.signOff',
      BoolToStr(ASignOff, 'true', 'false')], Output) and (SignOff(ADefault) = ASignOff));
  { --unset-all fails when the key is not there, which is no failure. }
  RunGitIn(FRoot, ['config', '--local', '--unset-all', 'gittan.signOff'], Output, Err);
  Result := SignOff(ADefault) = ASignOff;
  if Result then
    Exit;
  Err := Trim(Err);
  if Err <> '' then
    FError := Err
  else
    FError := 'Sign-off did not change: another git config sets gittan.signOff.';
end;

function TGittanRepo.RemoteFor(const ARepoPath: string): string;
var
  Output, Line, Name: string;
  Raw: TStringList;
  p: integer;
  HasOrigin: boolean;
begin
  Result := '';
  HasOrigin := False;
  if (FRoot = '') or not RunGit(FRoot, ['config', '--get-regexp', '^remote\..*\.url$'],
    Output) then
    Exit;
  Raw := TStringList.Create;
  try
    Raw.Text := Output;
    for Line in Raw do
    begin
      { remote.<name>.url <url> }
      p := Pos(' ', Line);
      if (p = 0) or (Pos('remote.', Line) <> 1) then
        Continue;
      Name := Copy(Line, 8, p - 8);
      if Copy(Name, Length(Name) - 3, 4) <> '.url' then
        Continue;
      Name := Copy(Name, 1, Length(Name) - 4);
      if Result = '' then
        Result := Name;
      HasOrigin := HasOrigin or (Name = 'origin');
      if RemoteUrlsHold(Line, ARepoPath) then
        Exit(Name);
    end;
  finally
    Raw.Free;
  end;
  if HasOrigin then
    Result := 'origin';
end;

function TGittanRepo.HasRemoteFor(const ARepoPath: string): boolean;
var
  Output: string;
begin
  Result := (FRoot <> '') and (ARepoPath <> '') and RunGit(FRoot, ['config', '--get-regexp',
    '^remote\..*\.url$'], Output) and RemoteUrlsHold(Output, ARepoPath);
end;

function TGittanRepo.FetchPullRequest(const ARemote: string; ANumber: integer;
  const APullRef, ABase: string; out AHeadRef, ABaseRef: string): boolean;
var
  Tracked, Fetched: string;
begin
  AHeadRef := 'refs/gittan/pr/' + IntToStr(ANumber);
  ABaseRef := AHeadRef + '-base';
  if ARemote = '' then
  begin
    FError := 'No remote to fetch the pull request from';
    Exit(False);
  end;
  if APullRef = '' then
  begin
    FError := 'The forge gave no ref for the pull request';
    Exit(False);
  end;
  Result := (FRoot <> '') and RunRemote(['fetch', '--no-tags', '-q', ARemote,
    '+refs/heads/' + ABase + ':' + ABaseRef, '+' + APullRef + ':' + AHeadRef]);
  if not Result then
    Exit;
  { git moves the tracking branch along when the remote's refspec has it;
    one it does not have may be there still, and old. Its log knows what
    the base was before a rewrite, so it goes first. }
  if RunGit(FRoot, ['rev-parse', '--verify', '-q', 'refs/remotes/' + ARemote + '/' + ABase],
    Tracked) and RunGit(FRoot, ['rev-parse', '--verify', '-q', ABaseRef], Fetched) and
    (Trim(Tracked) = Trim(Fetched)) then
    ABaseRef := ARemote + '/' + ABase;
  FError := '';
end;

function RemoteLacksCommit(const AError: string): boolean;
begin
  Result := (Pos('not our ref', AError) > 0) or (Pos('unadvertised object', AError) > 0);
end;

function TGittanRepo.FetchReviewed(const ARemote: string; ANumber: integer;
  const AOid: string): boolean;
var
  Ref, Output: string;
begin
  Ref := 'refs/gittan/pr/' + IntToStr(ANumber) + '-reviewed';
  if (FRoot = '') or (AOid = '') or (AOid[1] = '-') then
    Exit(False);
  if HasCommit(AOid) then
    Exit(RunGit(FRoot, ['update-ref', Ref, AOid], Output));
  Result := (ARemote <> '') and RunRemote(['fetch', '--no-tags', '-q', ARemote,
    '+' + AOid + ':' + Ref]);
end;

function TGittanRepo.PullSince(const ABaseRef, AHead, AReviewed: string;
  out ARange: string; out AConflicts: TStringArray; ABaseMoved: boolean): TGittanPullSince;
var
  Output, Err, Head, OldFork, NewFork, Shared, Ours, Theirs, Tree, Replayed: string;
  Status: integer;
  Known, NewKnown: boolean;

  { Where ACommit left the base: at a commit the base had once
    (AFromLog), when it was rewritten since, else where the two meet. }
  function ForkOf(const ACommit: string; out AFork: string; out AFromLog: boolean): boolean;
  var
    Point, Ignored: string;
  begin
    AFromLog := False;
    Result := RunAsked(['merge-base', ABaseRef, ACommit], AFork);
    AFork := Trim(AFork);
    if not Result then
      Exit;
    if RunAsked(['merge-base', '--fork-point', ABaseRef, ACommit], Point) then
    begin
      Point := Trim(Point);
      if (Point <> '') and (Point <> AFork) and
        RunAsked(['merge-base', '--is-ancestor', AFork, Point], Ignored) then
      begin
        AFork := Point;
        AFromLog := True;
      end;
    end;
    { No is an answer here, not a failure. }
    FError := '';
  end;

begin
  ARange := '';
  AConflicts := nil;
  FError := '';
  Result := psFailed;
  { The ref may move while this runs, or later: another Gittan fetches
    the same pull request. }
  if (FRoot = '') or (AHead = '') or not HasCommit(AReviewed) or
    not RunAsked(['rev-parse', '--verify', '-q', AHead + '^{commit}'], Head) then
    Exit;
  Head := Trim(Head);
  Replayed := AReviewed;
  if not ForkOf(AReviewed, OldFork, Known) or not ForkOf(Head, NewFork, NewKnown) then
    Exit;
  Result := psRange;
  if OldFork <> NewFork then
  begin
    if not GitHasMergeTree then
      { git before 2.38: what the base brought shows among the rest. }
      Result := psWithBase
    else
    begin
      Ours := NewFork;
      Theirs := AReviewed;
      if not RunAsked(['merge-base', NewFork, AReviewed], Shared) then
        Exit(psFailed);
      { git would merge from where the two meet, and so bring back what
        only the old base had: both are given the old base as parent. }
      if (Trim(Shared) <> OldFork) and
        (not CommitTree(NewFork + '^{tree}', OldFork, 'Base', Ours, True) or
        not CommitTree(AReviewed + '^{tree}', OldFork, 'Reviewed', Theirs, True)) then
        Exit(psFailed);
      if MergeTree(Ours, Theirs, Tree, AConflicts, Err, FCancel) < 0 then
      begin
        FError := Err;
        Exit(psFailed);
      end;
      if not CommitTree(Tree, NewFork, 'Pull request as reviewed', Replayed, True) then
        Exit(psFailed);
      if ABaseMoved and not Known then
        Result := psWithBase;
    end;
  end;
  { 1 for a difference; anything else is git's failure. }
  if not RunGitStatus(FRoot, ['diff', '--quiet', '--no-ext-diff', '--no-textconv',
    '--ignore-submodules=none', Replayed, Head, '--'], [], Output, Err,
    '', nil, FCancel, '', Status) or not (LogStatus(True, Status) in [0, 1]) then
  begin
    FError := Trim(Err);
    Exit(psFailed);
  end;
  if Status = 0 then
    Exit(psNothing);
  ARange := Replayed + '..' + Head;
end;

function TGittanRepo.TakeSnapshot(out AId: string): boolean;
var
  Index, Tree, Head: string;
begin
  AId := '';
  if FRoot = '' then
    Exit(False);
  Index := TempFileName('gittan-snapshot-');
  try
    Result := CopyIndex(Index) and
      RunGit(FRoot, ['add', '-A'], Tree, Index) and
      RunGit(FRoot, ['write-tree'], Tree, Index);
    if not Result then
      Exit;
    if not RunGit(FRoot, ['rev-parse', '--verify', '-q', 'HEAD'], Head) then
      Head := '';
    Result := CommitTree(Trim(Tree), Trim(Head), 'Gittan snapshot', AId);
  finally
    DeleteFile(Index);
    DeleteFile(Index + '.lock');
  end;
end;

{ Runs `git diff AArgs <base>`, with the base before the "--" of a path
  list when AArgs has one. HEAD does not exist before the first commit;
  the empty tree stands in then, so everything staged shows as added.
  Another base that does not resolve is an error. }
function TGittanRepo.RunDiff(const AArgs: array of string; out AOutput: string): boolean;
var
  Args: array of string;
  FirstError: string;
  Sep, i: integer;

  { "diff", -w when whitespace is ignored, then AArgs with ABase put
    before its "--" (or last, without one). A path after "--" is a file
    name, not a pattern: [ab].txt is that file alone. A file in Git LFS (its
    attribute diff=lfs) is binary, as what it holds is, not the pointer
    text git would compare. }
  procedure Build(const ABase: string);
  var
    i, n: integer;
  begin
    SetLength(Args, Length(AArgs) + 6);
    n := 0;
    Args[n] := '--literal-pathspecs';
    Args[n + 1] := '-c';
    Args[n + 2] := 'diff.lfs.binary=true';
    Args[n + 3] := 'diff';
    Inc(n, 4);
    if FIgnoreWhitespace then
    begin
      Args[n] := '-w';
      Inc(n);
    end;
    for i := 0 to High(AArgs) do
    begin
      if i = Sep then
      begin
        Args[n] := ABase;
        Inc(n);
      end;
      Args[n] := AArgs[i];
      Inc(n);
    end;
    if Sep = Length(AArgs) then
    begin
      Args[n] := ABase;
      Inc(n);
    end;
    SetLength(Args, n);
  end;

begin
  Sep := Length(AArgs);
  for i := 0 to High(AArgs) do
    if AArgs[i] = '--' then
    begin
      Sep := i;
      Break;
    end;
  Build(DiffBase);
  Result := RunGit(FRoot, Args, AOutput, CompareIndex);
  if not Result and (FBase = '') then
  begin
    { Without HEAD: the same call against the empty tree. When that fails
      too, HEAD was not the problem and the first message is the one to
      show. }
    FirstError := FError;
    Build(EmptyTree);
    Result := RunGit(FRoot, Args, AOutput);
    if not Result then
      FError := FirstError;
  end;
end;

function TGittanRepo.Diff: string;
begin
  Result := '';
  if FRoot = '' then
    Exit;
  RunDiff(['--no-color', '--no-ext-diff'], Result);
end;

{ Appends the refs under each of AGroups (refs/heads, refs/remotes or
  refs/tags) to the list of ALists at its place, newest first: by
  creatordate, the commit's date for a branch or a lightweight tag and
  the tagger's for an annotated one, which has no committerdate and
  sorted last. A symbolic ref such as origin/HEAD (short name "origin")
  is skipped: it only points at another one in the list. One
  for-each-ref for all the groups, which sorts them as one list; each
  group takes its own refs out of it in that order. }
{ refname:short gives heads/foo for a branch foo beside a tag foo, which
  git switch does not take, so AFullName gives the name under the group
  whole (lstrip=2: foo, origin/foo). }
function TGittanRepo.RefGroups(const AGroups: array of string;
  const ALists: array of TStrings; AFullName: boolean): boolean;
var
  Output, Line, Name, Prefix: string;
  Args: array of string;
  Fields: TStringArray;
  Raw, Seen: TStringList;
  g: integer;
begin
  SetLength(Args, 3 + Length(AGroups));
  Args[0] := 'for-each-ref';
  if AFullName then
    Args[1] := '--format=%(refname)%09%(refname:lstrip=2)%09%(symref)'
  else
    Args[1] := '--format=%(refname)%09%(refname:short)%09%(symref)';
  Args[2] := '--sort=-creatordate';
  for g := 0 to High(AGroups) do
    Args[3 + g] := AGroups[g];
  Result := RunGit(FRoot, Args, Output);
  if not Result then
    Exit;
  Raw := TStringList.Create;
  Seen := TStringList.Create;
  try
    { Fix and fix are two branches (on a file system that tells them
      apart): the names are compared as they are, whatever the list
      does. }
    Seen.CaseSensitive := True;
    Seen.Sorted := True;
    Raw.Text := Output;
    for g := 0 to High(AGroups) do
    begin
      Prefix := AGroups[g] + '/';
      Seen.Clear;
      Seen.AddStrings(ALists[g]);
      for Line in Raw do
      begin
        if Copy(Line, 1, Length(Prefix)) <> Prefix then
          Continue;
        Fields := Line.Split([#9]);
        if (Length(Fields) <> 3) or (Fields[2] <> '') then
          Continue;
        Name := Fields[1];
        if (Name <> '') and (Seen.IndexOf(Name) < 0) then
        begin
          Seen.Add(Name);
          ALists[g].Add(Name);
        end;
      end;
    end;
  finally
    Seen.Free;
    Raw.Free;
  end;
end;

function TGittanRepo.Refs(AList: TStrings): boolean;
begin
  AList.Clear;
  if FRoot = '' then
    Exit(False);
  { Local branches, remote branches, tags. }
  Result := RefGroups(['refs/heads', 'refs/remotes', 'refs/tags'], [AList, AList, AList], False);
end;

function TGittanRepo.Branches(ALocal, ARemote: TStrings): boolean;
begin
  ALocal.Clear;
  ARemote.Clear;
  if FRoot = '' then
    Exit(False);
  Result := RefGroups(['refs/heads', 'refs/remotes'], [ALocal, ARemote], True);
end;

function TGittanRepo.GoneBranches(AList: TStrings): boolean;
var
  Output, Line: string;
  Raw: TStringList;
  Fields: TStringArray;
begin
  AList.Clear;
  if FRoot = '' then
    Exit(False);
  { lstrip=2, not short: short gives heads/foo when a tag foo exists. }
  Result := RunGit(FRoot, ['for-each-ref',
    '--format=%(refname:lstrip=2)%09%(upstream)%09%(upstream:track)', 'refs/heads'], Output);
  if not Result then
    Exit;
  Raw := TStringList.Create;
  try
    Raw.Text := Output;
    for Line in Raw do
    begin
      Fields := Line.Split([#9]);
      if (Length(Fields) = 3) and (Fields[0] <> '') and (Fields[2] = '[gone]') and
        (Copy(Fields[1], 1, Length('refs/remotes/')) = 'refs/remotes/') then
        AList.Add(Fields[0]);
    end;
  finally
    Raw.Free;
  end;
end;

function TGittanRepo.Switch(const ABranch: string; AMerge, ADetach: boolean;
  const ATrack: string): boolean;
var
  Output: string;
  Args: array of string;
begin
  if (FRoot = '') or (ABranch = '') then
    Exit(False);
  Args := ['switch'];
  if AMerge then
    Args := Concat(Args, ['--merge']);
  if ADetach then
    Args := Concat(Args, ['--detach']);
  { By its full name: a tag origin/feature would come before the
    remote-tracking branch, and git refuses to track a tag. }
  if (ATrack <> '') and (Copy(ATrack, 1, 5) <> 'refs/') then
    Args := Concat(Args, ['-c', ABranch, '--track', 'refs/remotes/' + ATrack])
  else if ATrack <> '' then
    Args := Concat(Args, ['-c', ABranch, '--track', ATrack])
  else
    Args := Concat(Args, [ABranch]);
  Result := RunGit(FRoot, Args, Output);
end;

{ Whether AFull is a symbolic link, with ATarget what it leads to. A
  link to a folder or to nothing counts, so a revert saves and restores
  it as the link it is rather than through it. Windows keeps links as
  files in git by default and is left as it was. }
function ReadLinkAt(const AFull: string; out ATarget: string): boolean;
{$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
var
  Info: Stat;
begin
  ATarget := '';
  Result := (fpLstat(AFull, Info) = 0) and fpS_ISLNK(Info.st_mode);
  if Result then
  begin
    ATarget := fpReadLink(AFull);
    Result := ATarget <> '';
  end;
end;
{$else}
begin
  ATarget := '';
  Result := False;
end;
{$endif}

function IsLinkAt(const AFull: string): boolean;
var
  Target: string;
begin
  Result := ReadLinkAt(AFull, Target);
end;

function KernelLinkTarget(const AName: string): string;
begin
  { A whole path is kept as the kernel's: \??\C:\there, and a share's
    as \??\UNC\server\share. }
  if Copy(AName, 1, 8) = '\??\UNC\' then
    Result := '\\' + Copy(AName, 9, MaxInt)
  else if Copy(AName, 1, 4) = '\??\' then
    Result := Copy(AName, 5, MaxInt)
  else
    Result := AName;
  Result := StringReplace(Result, '\', '/', [rfReplaceAll]);
end;

{ ReadLinkAt for what reads a file's text to show it: on Windows too,
  where a symbolic link made in the work tree would be read as the
  file it leads to, with the slashes git keeps a target with. The
  target is read from the link itself (its reparse data), as it was
  written: FPC's FileGetSymLinkTarget makes a relative one whole from
  the link's folder, and has none for a link to nothing. A junction is
  a folder to git and no link here. }
function LinkTargetAt(const AFull: string; out ATarget: string): boolean;
{$IFDEF WINDOWS}
const
  GetReparsePoint = $000900A8;
  TagSymlink = $A000000C;
  OpenReparsePoint = $00200000;
  BackupSemantics = $02000000;
  ShareAll = 7;
  OpenExisting = 3;
  { The most reparse data a file has. }
  MaxData = 16384;
type
  { REPARSE_DATA_BUFFER as a symbolic link has it; the names follow,
    at their offsets from Names. }
  TLinkData = packed record
    Tag: cardinal;
    DataLength, Reserved: word;
    SubstituteOffset, SubstituteLength, PrintOffset, PrintLength: word;
    Flags: cardinal;
    Names: array[0..MaxData div 2 - 1] of WideChar;
  end;
var
  Handle: THandle;
  Data: TLinkData;
  Got: cardinal;
  Name: UnicodeString;
begin
  ATarget := '';
  Result := False;
  Handle := CreateFileW(PWideChar(UTF8Decode(AFull)), 0, ShareAll, nil, OpenExisting,
    OpenReparsePoint or BackupSemantics, 0);
  if Handle = THandle(-1) then
    Exit;
  try
    Got := 0;
    if not DeviceIoControl(Handle, GetReparsePoint, nil, 0, @Data, MaxData, Got, nil) then
      Exit;
    if (Got < 20) or (Data.Tag <> TagSymlink) or
      (20 + cardinal(Data.SubstituteOffset) + Data.SubstituteLength > Got) then
      Exit;
    SetString(Name, PWideChar(@Data.Names[Data.SubstituteOffset div 2]),
      Data.SubstituteLength div 2);
    ATarget := KernelLinkTarget(UTF8Encode(Name));
    Result := ATarget <> '';
  finally
    CloseHandle(Handle);
  end;
end;
{$ELSE}
begin
  Result := ReadLinkAt(AFull, ATarget);
end;
{$ENDIF}

{ The file opened is held against what the name is now, so a link
  there when it was opened or after is told either way. On Windows the
  name itself is opened, not what a link leads to, and read through
  that handle; a reparse point that is no link (a file of a cloud
  folder) is opened again the usual way, and read when that is the
  same file. }
function ReadOwnBytes(const AFull: string; out ABytes: RawByteString;
  AMaxBytes: int64): boolean;
{$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
var
  Fd: cint;
  Opened, Named: Stat;
begin
  ABytes := '';
  Result := False;
  { Without waiting: a FIFO put there would block the open until a
    writer came, and is refused below with what is not a plain file. }
  repeat
    Fd := FpOpen(AFull, O_RDONLY or O_NONBLOCK);
  until (Fd >= 0) or (fpgeterrno <> ESysEINTR);
  if Fd < 0 then
    Exit;
  try
    if (FpFStat(Fd, Opened) <> 0) or not FpS_ISREG(Opened.st_mode) or
      (FpLStat(AFull, Named) <> 0) or
      FpS_ISLNK(Named.st_mode) or (Named.st_ino <> Opened.st_ino) or
      (Named.st_dev <> Opened.st_dev) then
      Exit;
    { One too large for the memory raises: not read, as any other. }
    try
      Result := ReadPlainHandleBytes(Fd, AMaxBytes, ABytes);
    except
      on Exception do
      begin
        ABytes := '';
        Result := False;
      end;
    end;
  finally
    FpClose(Fd);
  end;
end;
{$ELSEIF DEFINED(WINDOWS)}
const
  GenericRead = $80000000;
  ShareAll = 7;
  OpenExisting = 3;
  OpenReparsePoint = $00200000;
  AttrDirectory = $10;
  AttrReparsePoint = $400;
  GetReparsePoint = $000900A8;
  TagSymlink = $A000000C;
  TagMountPoint = $A0000003;
var
  Name: UnicodeString;
  Own, Through: THandle;
  OwnInfo, ThroughInfo: TByHandleInfo;
  Data: array of byte;
  Got: cardinal;

  { The size asked once: a file that grows meanwhile is read up to it,
    one that shrinks as far as it goes, never past AMaxBytes. }
  function ReadFrom(AHandle: THandle): boolean;
  var
    Stream: THandleStream;
    Size: Int64;
    Done, n: integer;
  begin
    Result := False;
    Stream := THandleStream.Create(AHandle);
    try
      try
        Size := Stream.Size;
        if (Size < 0) or (Size > AMaxBytes) then
          Exit;
        SetLength(ABytes, Size);
        Done := 0;
        while Done < Size do
        begin
          n := Stream.Read(ABytes[Done + 1], Size - Done);
          { An error of the system reads as -1: no part of the file passes
            for all of it. A file cut short meanwhile ends at 0. }
          if n < 0 then
          begin
            ABytes := '';
            Exit;
          end;
          if n = 0 then
            Break;
          Inc(Done, n);
        end;
        SetLength(ABytes, Done);
        Result := True;
      except
        on Exception do
          ABytes := '';
      end;
    finally
      Stream.Free;
    end;
  end;

begin
  ABytes := '';
  Result := False;
  Name := UTF8Decode(AFull);
  Own := CreateFileW(PWideChar(Name), GenericRead, ShareAll, nil, OpenExisting,
    OpenReparsePoint, 0);
  if Own = THandle(-1) then
    Exit;
  try
    if not GetFileInformationByHandle(Own, OwnInfo) or
      (OwnInfo.Attributes and AttrDirectory <> 0) then
      Exit;
    if OwnInfo.Attributes and AttrReparsePoint = 0 then
      Exit(ReadFrom(Own));
    Data := nil;
    SetLength(Data, 16384);
    Got := 0;
    if not DeviceIoControl(Own, GetReparsePoint, nil, 0, @Data[0], Length(Data), Got, nil) or
      (Got < 4) or (PCardinal(@Data[0])^ = TagSymlink) or
      (PCardinal(@Data[0])^ = TagMountPoint) then
      Exit;
    Through := CreateFileW(PWideChar(Name), GenericRead, ShareAll, nil, OpenExisting, 0, 0);
    if Through = THandle(-1) then
      Exit;
    try
      if GetFileInformationByHandle(Through, ThroughInfo) and
        (ThroughInfo.Volume = OwnInfo.Volume) and
        (ThroughInfo.IndexHigh = OwnInfo.IndexHigh) and
        (ThroughInfo.IndexLow = OwnInfo.IndexLow) then
        Result := ReadFrom(Through);
    finally
      CloseHandle(Through);
    end;
  finally
    CloseHandle(Own);
  end;
end;
{$ELSE}
begin
  ABytes := '';
  try
    ABytes := ReadFileBytes(AFull);
    Result := True;
  except
    on Exception do
      Result := False;
  end;
end;
{$ENDIF}

type
  { What FileHash raises for a file larger than it may read. }
  EFileTooLarge = class(Exception);

{ A hash of the file at AFull for telling an edit, not a secret: four
  lanes of 64-bit words multiplied in turn, the last words filled with
  zeros (the size is told apart). 256 MB took 30 ms where MD5 took
  850. A file of more than AMax bytes, as it opens or grown past that
  while it is read, raises EFileTooLarge; one that cannot be read to
  its end raises too. }
{$PUSH}{$Q-}{$R-}
function FileHash(const AFull: string; AMax: int64): string;
const
  P1 = QWord($9E3779B185EBCA87);
  P2 = QWord($C2B2AE3D27D4EB4F);
  BufSize = 1 shl 20;
var
  Buf: array of QWord;
  L: array[0..3] of QWord;
  Got, Part, Words, i: SizeInt;
  Total: int64;
  H: QWord;
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  Fd: cint;
  St: Stat;
  {$ELSE}
  Fd: THandle;
  {$IFDEF WINDOWS}
  ById: TByHandleInfo;
  {$ENDIF}
  {$ENDIF}
begin
  L[0] := QWord($60EA27EEADC0B5D6); // P1 + P2
  L[1] := P2;
  L[2] := 0;
  L[3] := QWord($61C8864E7A143579); // -P1
  Buf := nil;
  SetLength(Buf, BufSize div 8);
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  { Opened without waiting and read only when a regular file: a FIFO
    put in the file's place would hold the window up for a writer. }
  repeat
    Fd := FpOpen(AFull, O_RDONLY or O_NONBLOCK);
  until (Fd >= 0) or (fpgeterrno <> ESysEINTR);
  if Fd < 0 then
    raise EFOpenError.CreateFmt('Cannot open %s', [AFull]);
  if (FpFStat(Fd, St) <> 0) or not FpS_ISREG(St.st_mode) then
  begin
    FpClose(Fd);
    raise EFOpenError.CreateFmt('Not a regular file: %s', [AFull]);
  end;
  if St.st_size > AMax then
  begin
    FpClose(Fd);
    raise EFileTooLarge.CreateFmt('Too large: %s', [AFull]);
  end;
  {$ELSE}
  Fd := FileOpen(AFull, fmOpenRead or fmShareDenyNone);
  if Fd = feInvalidHandle then
    raise EFOpenError.CreateFmt('Cannot open %s', [AFull]);
  {$IFDEF WINDOWS}
  if GetFileInformationByHandle(Fd, ById) and
    (int64(ById.SizeHigh) shl 32 + ById.SizeLow > AMax) then
  begin
    FileClose(Fd);
    raise EFileTooLarge.CreateFmt('Too large: %s', [AFull]);
  end;
  {$ENDIF}
  {$ENDIF}
  Total := 0;
  try
    repeat
      { The buffer filled whole but at the end, so the words fall the
        same whatever pieces a read gives. A read that fails raises:
        a part of the file hashed would tell an edit as no edit. }
      Got := 0;
      repeat
        {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
        repeat
          Part := FpRead(Fd, PByte(@Buf[0])[Got], BufSize - Got);
        until (Part >= 0) or (fpgeterrno <> ESysEINTR);
        {$ELSE}
        Part := FileRead(Fd, PByte(@Buf[0])[Got], BufSize - Got);
        {$ENDIF}
        if Part < 0 then
          raise EReadError.CreateFmt('Cannot read %s', [AFull]);
        Inc(Got, Part);
      until (Part = 0) or (Got = BufSize);
      if Got = 0 then
        Break;
      { Grown past the most since it was opened. }
      Inc(Total, Got);
      if Total > AMax then
        raise EFileTooLarge.CreateFmt('Too large: %s', [AFull]);
      Words := (Got + 31) div 32 * 4;
      FillChar(PByte(@Buf[0])[Got], Words * 8 - Got, 0);
      i := 0;
      while i < Words do
      begin
        L[0] := RolQWord(L[0] + Buf[i] * P2, 31) * P1;
        L[1] := RolQWord(L[1] + Buf[i + 1] * P2, 31) * P1;
        L[2] := RolQWord(L[2] + Buf[i + 2] * P2, 31) * P1;
        L[3] := RolQWord(L[3] + Buf[i + 3] * P2, 31) * P1;
        Inc(i, 4);
      end;
    until Got < BufSize;
  finally
    {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
    FpClose(Fd);
    {$ELSE}
    FileClose(Fd);
    {$ENDIF}
  end;
  H := RolQWord(L[0], 1) + RolQWord(L[1], 7) + RolQWord(L[2], 12) + RolQWord(L[3], 18);
  H := (H xor (H shr 33)) * P2;
  H := (H xor (H shr 29)) * P1;
  Result := IntToHex(H xor (H shr 32), 16);
end;
{$POP}

function FileStatStamp(const AFull: string): string;
var
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  St: Stat;
  {$ELSEIF DEFINED(WINDOWS)}
  Handle: THandle;
  Basic: TFileBasicInfo;
  ById: TByHandleInfo;
  {$ELSE}
  Info: TSearchRec;
  {$ENDIF}
begin
  Result := '';
  { The change time moves with every write and cannot be set back as
    the modification time can. }
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  if FpLStat(AFull, St) = 0 then
    Result := IntToStr(St.st_size) + '@' + IntToStr(St.st_mtime) + '.' +
      {$IFDEF LINUX}IntToStr(St.st_mtime_nsec){$ELSE}IntToStr(St.st_mtimensec){$ENDIF} +
      '/' + IntToStr(St.st_ctime) + '.' +
      {$IFDEF LINUX}IntToStr(St.st_ctime_nsec){$ELSE}IntToStr(St.st_ctimensec){$ENDIF} +
      '/' + IntToStr(St.st_ino) + '/' + OctStr(St.st_mode, 6);
  {$ELSEIF DEFINED(WINDOWS)}
  { Backup semantics for a folder, and the link itself, not where it
    leads. }
  Handle := CreateFileW(PWideChar(UTF8Decode(AFull)), 0, 7, nil, 3, $02200000, 0);
  if Handle <> THandle(-1) then
    try
      if GetFileInformationByHandleEx(Handle, 0, @Basic, SizeOf(Basic)) and
        GetFileInformationByHandle(Handle, ById) then
        Result := IntToStr(int64(ById.SizeHigh) shl 32 + ById.SizeLow) + '@' +
          IntToStr(Basic.Written) + '/' + IntToStr(Basic.Changed) + '/' +
          IntToHex(ById.Volume, 8) + IntToHex(ById.IndexHigh, 8) +
          IntToHex(ById.IndexLow, 8) + '/' + IntToHex(Basic.Attributes, 8);
    finally
      CloseHandle(Handle);
    end;
  {$ELSE}
  if StatExact(AFull, Info) then
  begin
    Result := IntToStr(Info.Size) + '@' + FloatToStr(Info.TimeStamp) + '/' +
      IntToStr(Info.Attr);
    FindClose(Info);
  end;
  {$ENDIF}
end;

{ True only when the path is surely not there: the look itself says so,
  not a folder on the way that cannot be searched. }
function PathAbsent(const AFull: string): boolean;
{$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
var
  St: Stat;
begin
  Result := (FpLStat(AFull, St) <> 0) and
    ((fpgeterrno = ESysENOENT) or (fpgeterrno = ESysENOTDIR));
end;
{$ELSEIF DEFINED(WINDOWS)}
const
  InvalidAttributes = cardinal($FFFFFFFF);
  ErrorFileNotFound = 2;
  ErrorPathNotFound = 3;
var
  Err: integer;
begin
  Result := GetFileAttributesW(PWideChar(UTF8Decode(AFull))) = InvalidAttributes;
  if Result then
  begin
    Err := GetLastOSError;
    Result := (Err = ErrorFileNotFound) or (Err = ErrorPathNotFound);
  end;
end;
{$ELSE}
begin
  Result := True;
end;
{$ENDIF}

{ Whether the folder of AFull lists its name as written, byte for byte:
  a name of its own, not another spelling of one there. }
function NameListed(const AFull: string): boolean;
var
  Rec: TSearchRec;
  Name: string;
begin
  Result := False;
  Name := ExtractFileName(AFull);
  if FindFirst(ExtractFilePath(AFull) + AllFilesMask, faAnyFile, Rec) = 0 then
    try
      repeat
        if Rec.Name = Name then
          Exit(True);
      until FindNext(Rec) <> 0;
    finally
      FindClose(Rec);
    end;
end;

function SameDiskEntry(const A, B: string): boolean; forward;

{ Whether A, a file with more than one link that is the same file as B,
  is B's own name under another spelling, not a hard link of its own:
  their folders are one, and the name is the same or not listed as A
  writes it (a volume that ignores case lists the name it keeps). }
function SpellingOf(const A, B: string): boolean;
begin
  Result := SameDiskEntry(ExcludeTrailingPathDelimiter(ExtractFilePath(A)),
    ExcludeTrailingPathDelimiter(ExtractFilePath(B))) and
    ((ExtractFileName(A) = ExtractFileName(B)) or not NameListed(A));
end;

{ True when both paths are the same entry on disk: one file under two
  spellings on a volume that ignores case (or composes names), its
  device and inode, or volume and file index, the same. A file with
  more than one link is so only when A is no name its folder lists
  (SpellingOf): two hard links are two names of their own, and the old
  one is a file on disk again. }
function SameDiskEntry(const A, B: string): boolean;
{$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
var
  StA, StB: Stat;
begin
  Result := (FpLStat(A, StA) = 0) and (FpLStat(B, StB) = 0) and
    (StA.st_dev = StB.st_dev) and (StA.st_ino = StB.st_ino) and
    (fpS_ISDIR(StA.st_mode) or (StA.st_nlink = 1) or SpellingOf(A, B));
end;
{$ELSEIF DEFINED(WINDOWS)}
  function Identity(const AName: string; out AInfo: TByHandleInfo): boolean;
  var
    Handle: THandle;
  begin
    { Backup semantics for a folder, and the link itself. }
    Handle := CreateFileW(PWideChar(UTF8Decode(AName)), 0, 7, nil, 3, $02200000, 0);
    Result := Handle <> THandle(-1);
    if Result then
      try
        Result := GetFileInformationByHandle(Handle, AInfo);
      finally
        CloseHandle(Handle);
      end;
  end;
var
  InfoA, InfoB: TByHandleInfo;
begin
  Result := Identity(A, InfoA) and Identity(B, InfoB) and
    (InfoA.Volume = InfoB.Volume) and (InfoA.IndexHigh = InfoB.IndexHigh) and
    (InfoA.IndexLow = InfoB.IndexLow) and
    { FILE_ATTRIBUTE_DIRECTORY }
    ((InfoA.Attributes and $10 <> 0) or (InfoA.Links = 1) or SpellingOf(A, B));
end;
{$ELSE}
begin
  Result := False;
end;
{$ENDIF}

function FileFingerprint(const AFull: string): string;
var
  Ok: boolean;
begin
  Result := FileFingerprint(AFull, Ok);
end;

function FileFingerprint(const AFull: string; out AOk: boolean): string;
const
  { A larger file is told by its size, its times to the nanosecond and
    its inode (FileStatStamp): reading it all would hold the window
    up. }
  FingerprintMax = 1024 * 1024 * 1024;
var
  Target, Output, Error, Stamp: string;
  Info: TSearchRec;
  Hashed: boolean;
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  St: Stat;
  {$ENDIF}
begin
  AOk := True;
  if LinkTargetAt(AFull, Target) then
    Exit('l' + Target);
  { Gone only when the look says so: a folder on the way that cannot be
    searched hides the file without its being gone. }
  if not StatExact(AFull, Info) then
  begin
    AOk := PathAbsent(AFull);
    if AOk then
      Exit('-');
    Exit('-?');
  end;
  { A submodule: the commit checked out in it, which a checkout there
    moves while the folder's size and mode stay. }
  if (Info.Attr and faDirectory) <> 0 then
  begin
    FindClose(Info);
    { One not checked out has no .git of its own, and git would answer
      with the HEAD of the repository around it. }
    Target := IncludeTrailingPathDelimiter(AFull) + '.git';
    if not FileExists(Target) and not DirectoryExists(Target) then
      Exit('d-');
    if RunGitIn(AFull, ['rev-parse', '--verify', '--quiet', 'HEAD'], Output, Error) then
      Exit('d' + Trim(Output));
    AOk := False;
    Exit('d?');
  end;
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  { A FIFO, socket or device is told by its mode alone, never opened:
    a FIFO would wait for a writer. }
  if (FpLStat(AFull, St) = 0) and not FpS_ISREG(St.st_mode) then
  begin
    FindClose(Info);
    Exit('s' + OctStr(St.st_mode, 6));
  end;
  {$ENDIF}
  Result := IntToStr(Info.Size);
  FindClose(Info);
  Hashed := False;
  if Info.Size <= FingerprintMax then
    try
      Result := Result + '/' + FileHash(AFull, FingerprintMax);
      Hashed := True;
    except
      { Grown past the most since: told as a larger file is. }
      on EFileTooLarge do ;
      on Exception do
      begin
        AOk := False;
        Exit(Result + '?');
      end;
    end;
  if not Hashed then
  begin
    { The change time is not taken for a file hashed, as a mere
      attribute set on it moves it too. }
    Stamp := FileStatStamp(AFull);
    if Stamp = '' then
    begin
      AOk := False;
      Exit(Result + '?');
    end;
    Result := Result + '@' + Stamp;
  end;
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  if FpStat(AFull, St) = 0 then
    Result := Result + '/' + OctStr(St.st_mode, 6);
  {$ENDIF}
end;

function TGittanRepo.RevertFiles(APaths, ASaved: TStrings): boolean;
var
  Output, Entry, Path, Id, ListFile, Target: string;
  Fields, Chosen, Paths, InHead, Restore, Remove: TStringList;
  i: integer;
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  Info: Stat;
  {$endif}

begin
  ASaved.Clear;
  if (FRoot = '') or (APaths.Count = 0) then
    Exit(False);
  if not RunGit(FRoot, ['status', '--porcelain', '-z', '--untracked-files=all'], Output) then
    Exit(False);
  Fields := TStringList.Create;
  Chosen := TStringList.Create;
  Paths := TStringList.Create;
  InHead := TStringList.Create;
  Restore := TStringList.Create;
  Remove := TStringList.Create;
  ListFile := TempFileName('gittan-revert-');
  try
    Chosen.CaseSensitive := True;
    Chosen.Sorted := True;
    Chosen.Duplicates := dupIgnore;
    Chosen.AddStrings(APaths);
    Paths.CaseSensitive := True;
    Paths.Sorted := True;
    Paths.Duplicates := dupIgnore;
    for Path in APaths do
      if IsLinkAt(FullPath(Path)) or not DirectoryExists(FullPath(Path)) then
        Paths.Add(Path);
    { A rename's old path comes with its new one. }
    SplitNul(Output, Fields);
    i := 0;
    while i < Fields.Count do
    begin
      Entry := Fields[i];
      Inc(i);
      if Length(Entry) < 4 then
        Continue;
      if (Entry[1] in ['R', 'C']) or (Entry[2] in ['R', 'C']) then
      begin
        if (i < Fields.Count) and (Pos('R', Copy(Entry, 1, 2)) > 0) and
          (Chosen.IndexOf(Copy(Entry, 4, MaxInt)) >= 0) then
          Paths.Add(Fields[i]);
        Inc(i);
      end;
    end;
    InHead.CaseSensitive := True;
    InHead.Sorted := True;
    if RunGit(FRoot, ['rev-parse', '--verify', '-q', 'HEAD'], Output) then
    begin
      if not RunGit(FRoot, ['ls-tree', '-r', '-z', '--name-only', 'HEAD'], Output) then
        Exit(False);
      SplitNul(Output, InHead);
    end;
    { Every file on disk is saved before anything changes. }
    for Path in Paths do
    begin
      Id := '';
      { hash-object would save the file a link leads to. }
      if ReadLinkAt(FullPath(Path), Target) then
      begin
        ASaved.Add(Path + #0 + #0 + Target);
        if InHead.IndexOf(Path) >= 0 then
          Restore.Add(Path)
        else
          Remove.Add(Path);
        Continue;
      end;
      if FileExists(FullPath(Path)) then
      begin
        if not RunGit(FRoot, ['hash-object', '-w', '--no-filters', '--', Path], Id) then
          Exit(False);
        Id := Trim(Id);
        {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
        { The mode too: a new script, or a change that was a chmod +x
          alone, would come back without it. }
        if fpStat(FullPath(Path), Info) = 0 then
          Id := Id + ' ' + OctStr(Info.st_mode and &7777, 4);
        {$endif}
      end;
      ASaved.Add(Path + #0 + Id);
      if InHead.IndexOf(Path) >= 0 then
        Restore.Add(Path)
      else
        Remove.Add(Path);
    end;
    Result := True;
    if Restore.Count > 0 then
    begin
      WriteBytes(ListFile, NulList(Restore));
      Result := RunGit(FRoot, ['--literal-pathspecs', 'restore', '--source=HEAD', '--staged',
        '--worktree', '--pathspec-from-file=' + ListFile, '--pathspec-file-nul'], Output);
    end;
    if Result and (Remove.Count > 0) then
    begin
      WriteBytes(ListFile, NulList(Remove));
      Result := RunGit(FRoot, ['--literal-pathspecs', 'rm', '--cached', '-q',
        '--ignore-unmatch', '--pathspec-from-file=' + ListFile, '--pathspec-file-nul'], Output);
      for Path in Remove do
        if FileExists(FullPath(Path)) or IsLinkAt(FullPath(Path)) then
          DeleteFile(FullPath(Path));
    end;
  finally
    Fields.Free;
    Chosen.Free;
    Paths.Free;
    InHead.Free;
    Restore.Free;
    Remove.Free;
    DeleteFile(ListFile);
  end;
end;

function TGittanRepo.RestoreReverted(ASaved: TStrings): boolean;
var
  i, Mode: integer;
  Path, Id, Data, Target: string;
begin
  Result := FRoot <> '';
  for i := 0 to ASaved.Count - 1 do
  begin
    if Pos(#0, ASaved[i]) < 2 then
      Continue;
    Path := Copy(ASaved[i], 1, Pos(#0, ASaved[i]) - 1);
    Id := Copy(ASaved[i], Pos(#0, ASaved[i]) + 1, MaxInt);
    Target := '';
    if Pos(#0, Id) > 0 then
    begin
      Target := Copy(Id, Pos(#0, Id) + 1, MaxInt);
      Id := Copy(Id, 1, Pos(#0, Id) - 1);
    end;
    if Target <> '' then
    begin
      {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
      if FileExists(FullPath(Path)) or IsLinkAt(FullPath(Path)) then
        DeleteFile(FullPath(Path));
      ForceDirectories(ExtractFileDir(FullPath(Path)));
      if fpSymlink(PChar(Target), PChar(FullPath(Path))) <> 0 then
      begin
        FError := Format('Could not make the link %s.', [Path]);
        Result := False;
      end;
      {$endif}
      Continue;
    end;
    if Id = '' then
    begin
      if FileExists(FullPath(Path)) or IsLinkAt(FullPath(Path)) then
        DeleteFile(FullPath(Path));
      Continue;
    end;
    Mode := -1;
    if Pos(' ', Id) > 0 then
    begin
      Mode := StrToIntDef('&' + Copy(Id, Pos(' ', Id) + 1, MaxInt), -1);
      Id := Copy(Id, 1, Pos(' ', Id) - 1);
    end;
    if not RunGit(FRoot, ['cat-file', 'blob', Id], Data) then
    begin
      Result := False;
      Continue;
    end;
    try
      { A link the revert put there goes, rather than the file it leads
        to being written; one that will not go stops this file. }
      if IsLinkAt(FullPath(Path)) and not DeleteFile(FullPath(Path)) then
        raise EInOutError.CreateFmt('Could not remove the link %s.', [Path]);
      ForceDirectories(ExtractFileDir(FullPath(Path)));
      WriteBytes(FullPath(Path), Data);
      {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
      if (Mode >= 0) and (fpChmod(FullPath(Path), Mode) <> 0) then
        raise EInOutError.CreateFmt('Could not set the permissions of %s.', [Path]);
      {$endif}
    except
      on E: Exception do
      begin
        FError := E.Message;
        Result := False;
      end;
    end;
  end;
end;

function TGittanRepo.IsTracked(const APath: string): boolean;
var
  Output: string;
begin
  Result := (FRoot <> '') and (APath <> '') and RunGit(FRoot, ['--literal-pathspecs',
    'ls-files', '-z', '--', APath], Output) and (Output = APath + #0);
end;

function TGittanRepo.MovePath(const AOld, ANew: string): boolean;
var
  Output: string;
begin
  if (FRoot = '') or (AOld = '') or (ANew = '') then
    Exit(False);
  if ExtractFileDir(ANew) <> '' then
    ForceDirectories(FullPath(ExtractFileDir(ANew)));
  Result := RunGit(FRoot, ['mv', '--', AOld, ANew], Output);
end;

{ The paths go in a file, as a commit's do (see Commit), so a folder
  with thousands of tracked files does not grow the command line past
  what the system takes. }
function TGittanRepo.RemovePaths(APaths: TStrings; AKeep: boolean): boolean;
var
  Output, SpecFile: string;
  Args: array of string;
begin
  if (FRoot = '') or (APaths.Count = 0) then
    Exit(False);
  SpecFile := TempFileName('gittan-rm-');
  try
    WriteBytes(SpecFile, NulList(APaths));
    Args := ['--literal-pathspecs', 'rm', '-q'];
    if AKeep then
      Args := Concat(Args, ['--cached']);
    Result := RunGit(FRoot, Concat(Args, ['--pathspec-from-file=' + SpecFile,
      '--pathspec-file-nul']), Output);
  finally
    DeleteFile(SpecFile);
  end;
end;

{ The paths go in a file, as a commit's do (see Commit), and are read
  literally only then: --literal-pathspecs without paths keeps the
  untracked files out of the stash, since git gathers them with a
  pathspec of its own that needs its magic. }
function TGittanRepo.Stash(const AMessage: string; APaths: TStrings): boolean;
var
  Output, SpecFile, Nul: string;
  Args: TStringArray;
  i: integer;

begin
  if FRoot = '' then
    Exit(False);
  Args := nil;
  if (APaths <> nil) and (APaths.Count > 0) then
    AddArg(Args, '--literal-pathspecs');
  AddArg(Args, 'stash');
  AddArg(Args, 'push');
  AddArg(Args, '-u');
  if AMessage <> '' then
  begin
    AddArg(Args, '-m');
    AddArg(Args, AMessage);
  end;
  SpecFile := '';
  try
    if (APaths <> nil) and (APaths.Count > 0) then
    begin
      Nul := '';
      for i := 0 to APaths.Count - 1 do
        Nul := Nul + APaths[i] + #0;
      SpecFile := TempFileName('gittan-stash-');
      WriteBytes(SpecFile, Nul);
      AddArg(Args, '--pathspec-from-file=' + SpecFile);
      AddArg(Args, '--pathspec-file-nul');
    end;
    Result := RunGit(FRoot, Args, Output);
  finally
    if SpecFile <> '' then
      DeleteFile(SpecFile);
  end;
end;

{ The reflog subject of a stash is "On <branch>: <message>" for one made
  with a message and "WIP on <branch>: <short id> <subject>" for one
  made without; a stash made with HEAD detached says "(no branch)". }
procedure ParseStashSubject(const ASubject: string; out ABranch, AMessage: string);
var
  Rest: string;
  Colon: integer;
begin
  ABranch := '';
  AMessage := ASubject;
  if Pos('WIP on ', ASubject) = 1 then
    Rest := Copy(ASubject, Length('WIP on ') + 1, MaxInt)
  else if Pos('On ', ASubject) = 1 then
    Rest := Copy(ASubject, Length('On ') + 1, MaxInt)
  else
    Exit;
  Colon := Pos(': ', Rest);
  if Colon = 0 then
    Exit;
  ABranch := Copy(Rest, 1, Colon - 1);
  AMessage := Copy(Rest, Colon + 2, MaxInt);
  if ABranch = '(no branch)' then
    ABranch := '';
end;

{ One line per stash: the id, the parents, the time and the reflog
  subject. A stash made with -u has a third parent, the commit of the
  untracked files, also when there were none: its tree is the empty
  tree then, so the trees of those commits are read in one more call
  (git log --no-walk, one line per commit) and compared with it. }
function TGittanRepo.Stashes(out AList: TGittanStashes): boolean;
var
  Output, Line, Empty: string;
  Lines, Trees: TStringList;
  Args: array of string;
  Fields: array[0..3] of string;
  i, n, j, Sep: integer;
begin
  AList := nil;
  if FRoot = '' then
    Exit(False);
  Result := RunGit(FRoot, ['stash', 'list', '--format=%H%x1f%P%x1f%at%x1f%gs'], Output);
  if not Result then
    Exit;
  Lines := TStringList.Create;
  Trees := TStringList.Create;
  try
    Lines.Text := Output;
    n := 0;
    SetLength(AList, Lines.Count);
    Args := nil;
    for i := 0 to Lines.Count - 1 do
    begin
      Line := Lines[i];
      for j := 0 to 2 do
      begin
        Sep := Pos(#31, Line);
        if Sep = 0 then
          Break;
        Fields[j] := Copy(Line, 1, Sep - 1);
        Delete(Line, 1, Sep);
      end;
      if Sep = 0 then
        Continue;
      Fields[3] := Line;
      AList[n].Id := Fields[0];
      AList[n].Base := ExtractWord(1, Fields[1], [' ']);
      AList[n].Index := n;
      AList[n].Time := StrToInt64Def(Fields[2], 0);
      ParseStashSubject(Fields[3], AList[n].Branch, AList[n].Message);
      if WordCount(Fields[1], [' ']) >= 3 then
      begin
        { The third parent, looked up below. }
        Trees.AddObject(ExtractWord(3, Fields[1], [' ']), TObject(PtrUInt(n)));
        SetLength(Args, Length(Args) + 1);
        Args[High(Args)] := Trees[Trees.Count - 1];
      end;
      Inc(n);
    end;
    SetLength(AList, n);
    if Trees.Count > 0 then
    begin
      Empty := EmptyTree;
      if RunGit(FRoot, Concat(['log', '--no-walk=unsorted', '--format=%H %T'], Args),
        Output) then
      begin
        Lines.Text := Output;
        for i := 0 to Lines.Count - 1 do
        begin
          Line := Lines[i];
          Sep := Pos(' ', Line);
          j := Trees.IndexOf(Copy(Line, 1, Sep - 1));
          if (Sep > 0) and (j >= 0) then
            AList[PtrUInt(Trees.Objects[j])].Untracked :=
              Trim(Copy(Line, Sep + 1, MaxInt)) <> Empty;
        end;
      end;
    end;
  finally
    Lines.Free;
    Trees.Free;
  end;
end;

function TGittanRepo.StashIndex(const AId: string): integer;
var
  Output: string;
  Lines: TStringList;
begin
  Result := -1;
  if (FRoot = '') or (AId = '') or
    not RunGit(FRoot, ['stash', 'list', '--format=%H'], Output) then
    Exit;
  Lines := TStringList.Create;
  try
    Lines.Text := Output;
    Result := Lines.IndexOf(AId);
  finally
    Lines.Free;
  end;
end;

{ git names a stash to drop or pop by its place in the list only, so
  the id is looked up first; apply takes a commit, but goes the same way
  so a stash that is gone is refused alike. git keeps a stash whose
  changes clashed, and leaves the clashing files in conflict (ls-files
  -u lists them), with no operation in progress. }
function TGittanRepo.StashApply(const AId: string; APop: boolean;
  out AConflicts: boolean): boolean;
var
  Output, Ignored, Ref: string;
  Index: integer;
begin
  AConflicts := False;
  Index := StashIndex(AId);
  if Index < 0 then
  begin
    FError := 'The stash is gone.';
    Exit(False);
  end;
  Ref := 'stash@{' + IntToStr(Index) + '}';
  if APop then
    Result := RunGit(FRoot, WithConflictStyle(FRoot, ['stash', 'pop', Ref]), Output)
  else
    Result := RunGit(FRoot, WithConflictStyle(FRoot, ['stash', 'apply', Ref]), Output);
  if not Result then
    AConflicts := RunGitIn(FRoot, ['ls-files', '-u'], Output, Ignored) and
      (Trim(Output) <> '');
end;

function TGittanRepo.StashDrop(const AId: string): boolean;
var
  Output: string;
  Index: integer;
begin
  Index := StashIndex(AId);
  if Index < 0 then
  begin
    FError := 'The stash is gone.';
    Exit(False);
  end;
  Result := RunGit(FRoot, ['stash', 'drop', 'stash@{' + IntToStr(Index) + '}'], Output);
end;

function TGittanRepo.StashBranch(const AName, AId: string): boolean;
var
  Output: string;
  Index: integer;
begin
  if not IsBranchName(AName) then
  begin
    FError := Format('"%s" is not a valid branch name.', [AName]);
    Exit(False);
  end;
  Index := StashIndex(AId);
  if Index < 0 then
  begin
    FError := 'The stash is gone.';
    Exit(False);
  end;
  Result := RunGit(FRoot, ['stash', 'branch', AName, 'stash@{' + IntToStr(Index) + '}'],
    Output);
end;

{ The two trees never overlap (an untracked file is one the stash's
  tree lacks), so a three-way read-tree from the empty tree takes both
  without a conflict; -i leaves the work tree out of it. The commit is
  reachable from nothing, so git prunes it as it does a snapshot. }
function TGittanRepo.StashRange(const AId: string; out ARange: string): boolean;
var
  Output, Tree, Third, Empty, Index: string;
begin
  ARange := AId + '^..' + AId;
  Result := (FRoot <> '') and (AId <> '') and HasCommit(AId);
  if not Result then
    Exit;
  if not RunGit(FRoot, ['rev-parse', '--verify', '-q', AId + '^3^{tree}'], Third) then
    Exit;
  Empty := EmptyTree;
  if Trim(Third) = Empty then
    Exit;
  Index := TempFileName('gittan-stash-index-');
  try
    DeleteFile(Index);
    if RunGit(FRoot, ['read-tree', '-i', '-m', Empty, AId, AId + '^3'], Output, Index) and
      RunGit(FRoot, ['write-tree'], Tree, Index) and
      CommitTree(Trim(Tree), AId + '^', 'Gittan: the stash ' + AId +
      ' with its untracked files', Output) then
      ARange := AId + '^..' + Output;
  finally
    DeleteFile(Index);
  end;
end;

function RemoteRefBranch(const ARef: string; ARemotes: TStrings;
  out ARemote: string): string;
var
  i: integer;
begin
  ARemote := '';
  for i := 0 to ARemotes.Count - 1 do
    if (Trim(ARemotes[i]) <> '') and (Pos(Trim(ARemotes[i]) + '/', ARef) = 1) and
      (Length(Trim(ARemotes[i])) > Length(ARemote)) then
      ARemote := Trim(ARemotes[i]);
  if ARemote = '' then
    Result := ''
  else
    Result := Copy(ARef, Length(ARemote) + 2, MaxInt);
end;

function SwitchBlockedFiles(const AError: string; AFiles: TStrings): boolean;
var
  Line: string;
  Listing: boolean;
begin
  AFiles.Clear;
  Listing := False;
  for Line in AError.Split([#10]) do
    if Pos('would be overwritten by', Line) > 0 then
      Listing := True
    else if Listing and (Line <> '') and (Line[1] = #9) then
      AFiles.Add(Trim(Line))
    else if Listing then
      Listing := False;
  Result := AFiles.Count > 0;
end;

{ The paths go to git in files (--pathspec-from-file, NUL separated), so
  no command line grows with them, and are read literally: a name with
  a "*" or a ":" is that name, not a pattern. git commit --only commits
  the work tree's version of the paths through an index of its own and
  leaves the real index as it was for the others; it knows only tracked
  paths, so the untracked ones are added before. A path whose deletion
  is staged is in neither the index nor the work tree, and git add
  would not match it: during an operation, where the chosen paths are
  added, such a path is left to the index, which already says it is
  gone. }
function TGittanRepo.Commit(const AMessage: string; APaths: TStrings;
  AAmend: boolean; out AId: string; const AParts: TGittanCommitParts;
  AOptions: TGittanCommitOptions; const AHead: string; const ABranch: string;
  const ASeen: TGittanSeenFiles): boolean;
var
  Output, Entry, Path, XY, Op, Err, SpecFile, AddFile, MsgFile, PartFile, Index,
    Source: string;
  Fields, Chosen, Spec, Added, Untrack, Aliased, AliasedTo, Gone: TStringList;
  Args: TStringArray;
  Whole, Same, EmptyOld: boolean;
  i, SeenFound: integer;
  SeenAt: TStringList;
  SeenMet, SeenRemoved: array of boolean;
  SeenKinds: array of integer;

  { Whether ADir holds nothing at all, no hidden file either. }
  function EmptyFolder(const ADir: string): boolean;
  var
    Found: TSearchRec;
  begin
    Result := True;
    if FindFirst(IncludeTrailingPathDelimiter(ADir) + AllFilesMask, faAnyFile, Found) = 0 then
      try
        repeat
          if (Found.Name <> '.') and (Found.Name <> '..') then
            Exit(False);
        until FindNext(Found) <> 0;
      finally
        FindClose(Found);
      end;
  end;

  { Runs git on the real index, again for a second or two while another
    git holds index.lock. }
  function RunUnlocked(const ACommand: array of string): boolean;
  var
    Tries: integer;
  begin
    Tries := 0;
    repeat
      Result := RunGit(FRoot, ACommand, Output);
      if Result or (Pos('index.lock', FError) = 0) then
        Exit;
      Inc(Tries);
      if Tries < 10 then
        Sleep(150);
    until Tries = 10;
  end;

  { -F with the message, then --amend, --signoff and --no-verify as
    asked. Quiet (-q) but for a commit whose id is read from what git
    says it made (CommitThroughIndex). }
  procedure AddCommitArgs(AQuiet: boolean);
  begin
    AddArg(Args, 'commit');
    if AQuiet then
      AddArg(Args, '-q');
    AddArg(Args, '-F');
    AddArg(Args, MsgFile);
    if AAmend then
      AddArg(Args, '--amend');
    if coSignOff in AOptions then
      AddArg(Args, '--signoff');
    if coNoVerify in AOptions then
      AddArg(Args, '--no-verify');
  end;

  { Whether a commit that is not to be made during a merge or the like
    (coNoOperation) finds one in progress now; FError says so then. }
  { Whether AOp, what the repository is in the middle of as last asked,
    stops a commit that is to take its files alone. }
  function StoppedByOperation(const AOp: string): boolean;
  begin
    Result := (coNoOperation in AOptions) and (AOp <> '');
    if Result then
      FError := 'Not committed: the repository is ' + AOp + ' now.';
  end;

  { Writes AParts over their paths in the index AIndex ('' for the
    repository's): each text goes in as a blob, through the filters of
    its path, with the mode the index has for the path, which git add
    gave it from the work tree, or HEAD's for a file deleted there. }
  function WriteParts(const AIndex: string): boolean;
  var
    j: integer;
    Blob, Mode: string;
  begin
    Result := True;
    for j := 0 to High(AParts) do
    begin
      WriteBytes(PartFile, AParts[j].Text);
      if not RunGit(FRoot, ['hash-object', '-w', '--path=' + AParts[j].Path, PartFile],
        Blob, AIndex) or not RunGit(FRoot, ['--literal-pathspecs', 'ls-files', '-s',
        '--', AParts[j].Path], Mode, AIndex) then
        Exit(False);
      Blob := Trim(Blob);
      Mode := Copy(Mode, 1, Pos(' ', Mode) - 1);
      { A deleted file is gone from the index after add -A: the mode
        HEAD has, so a script keeps its executable bit. }
      if (Mode = '') and RunGit(FRoot, ['--literal-pathspecs', 'ls-tree', 'HEAD', '--',
        AParts[j].Path], Mode) then
        Mode := Copy(Mode, 1, Pos(' ', Mode) - 1);
      if Mode = '' then
        Mode := '100644';
      if not RunGit(FRoot, ['update-index', '--add', '--cacheinfo',
        Mode + ',' + Blob + ',' + AParts[j].Path], Output, AIndex) then
        Exit(False);
    end;
  end;

  { The commit of AParts with the rest of APaths: from a temporary index
    of HEAD's tree with the paths added and the parts written over them,
    so the hooks and signing run as for any commit and nothing else the
    real index holds goes in; a file git rm --cached took out of the
    index (Untrack) is taken out of this one too, since git commit
    --only would commit it as the work tree has it. The real index then
    takes the committed paths as the new HEAD has them, as git commit
    --only leaves them. A chosen deletion with a folder at its path now
    (Gone) is taken out by its name alone: add -A would take in the
    files under it, which are changes of their own. HEAD is read once,
    for the tree and for the parent the new commit is to have: another
    commit made on the branch in the meantime would be its parent, and
    the commit would undo it with the old tree's files. So HEAD is
    read again right before git commit, under index.lock when the
    commit holds it, and nothing is committed when it is at another
    commit; one that gets in after that look is said, with the commit
    made. With AHead, HEAD read anywhere else commits nothing. }
  function CommitThroughIndex: boolean;
  var
    HeadId, HeadRef, Tip, Expected, Now, Left, Written: string;
    Parents: TStringArray;
    Raced, Parted, Readable: boolean;
    j, k: integer;

    { The branch HEAD names, '' for a detached HEAD. }
    function HeadBranch: string;
    begin
      if RunGit(FRoot, ['symbolic-ref', '-q', 'HEAD'], Result) then
        Result := Trim(Result)
      else
        Result := '';
    end;

    { Whether HEAD is still the checkout the commit was made in: the
      branch it named then (or still detached), at the commit itself.
      A commit made on top of it since has its own index entries for
      the paths, which a reset to this one would stage the reversal
      of. }
    function SameCheckout: boolean;
    var
      Now: string;
    begin
      Result := (HeadBranch = HeadRef) and
        RunGit(FRoot, ['rev-parse', '--verify', '-q', 'HEAD^{commit}'], Now) and
        (Trim(Now) = AId);
    end;

    { Whether HEAD names the branch agreed to (ABranch, #0 for a
      detached HEAD), any when none was given; FError says so when
      not. }
    function OnAgreedBranch(const ARef: string): boolean;
    begin
      Result := (ABranch = '') or ((ABranch = #0) and (ARef = '')) or
        ((ABranch <> #0) and (ARef = 'refs/heads/' + ABranch));
      if not Result then
        FError := 'Not committed: another branch is checked out now.';
    end;

    { ARef, a branch's ref or '' for a detached HEAD, as it is said. }
    function RefSaid(const ARef: string): string;
    begin
      if ARef = '' then
        Result := 'a detached HEAD'
      else if Pos('refs/heads/', ARef) = 1 then
        Result := 'the branch ' + Copy(ARef, Length('refs/heads/') + 1, MaxInt)
      else
        Result := ARef;
    end;

    { The id of the commit git says it made, in what it printed
      (ASaid): the line "[<branch> <id>] <subject>" it ends a commit
      with unless told to be quiet, the last such line, with the id as
      short as git gave it read out in full, as the id of an object
      and not as a name. '' when git said none, or one that names no
      commit, or more than one. The id is the first
      word of hexadecimal digits before a "]", since a branch's name
      can hold a "]" but no space, and the subject comes after it. }
    function SaidCommit(const ASaid: string): string;
    var
      Lines, Ids: TStringArray;
      Line, Token, Full, Kind: string;
      n, p, q: integer;
      Hex: boolean;
    begin
      Result := '';
      Lines := ASaid.Split([#10]);
      for n := High(Lines) downto 0 do
      begin
        Line := TrimRight(Lines[n]);
        if (Line = '') or (Line[1] <> '[') then
          Continue;
        for p := 2 to Length(Line) do
        begin
          if (Line[p] <> ']') or ((p < Length(Line)) and (Line[p + 1] <> ' ')) then
            Continue;
          q := p - 1;
          while (q > 1) and (Line[q] <> ' ') do
            Dec(q);
          if Line[q] <> ' ' then
            Continue;
          Token := Copy(Line, q + 1, p - q - 1);
          Hex := Length(Token) >= 4;
          for q := 1 to Length(Token) do
            if not (Token[q] in ['0'..'9', 'a'..'f']) then
              Hex := False;
          if not Hex then
            Continue;
          { As an object's id and never a name: a tag or a branch
            called what git printed would be taken before the object by
            a plain rev-parse, and is some other commit. Every object
            the digits begin is listed, and the commit among them is
            the one, when there is one alone. }
          if not RunGit(FRoot, ['rev-parse', '--disambiguate=' + Token], Full) then
            Exit;
          Ids := Trim(Full).Split([#10]);
          for q := 0 to High(Ids) do
          begin
            Full := Trim(Ids[q]);
            if (Full = '') or not RunGit(FRoot, ['cat-file', '-t', Full], Kind) or
              (Trim(Kind) <> 'commit') then
              Continue;
            if Result <> '' then
              Exit('');
            Result := Full;
          end;
          Exit;
        end;
      end;
    end;

    { Whether git wrote the commit somewhere else than the branch the
      temporary index was made on (HeadRef), with FError saying where.
      git commit writes to what HEAD names at the moment it writes, and
      nothing binds it to a name: index.lock keeps a checkout out, but
      a branch renamed (git branch -m) or a HEAD pointed elsewhere
      (git symbolic-ref) takes no index lock, and a commit that does
      not hold the lock can meet a checkout too. So HEAD is read again
      once git has written: while it names the same branch nothing
      moved. Naming another, the commit is looked for by its id, the
      one git said it made (Written), and by nothing else: a commit
      with the same tree, on the same parent even, can be another's.
      First on the branch it was meant for (a checkout after git wrote
      it: the commit is where it belongs, and the caller goes on), then
      at HEAD: there, it went to the other branch, or to the branch
      under its new name, and AId is that commit. At neither it is made
      and unchecked, with its id all the same; with no id from git it
      is unchecked too, and AId '?'. Either way the commit is not as
      agreed to, and the real index is left as it was. }
    function WrittenElsewhere: boolean;
    var
      After, Seen: string;

      { Whether ARev is the commit written. }
      function IsWritten(const ARev: string): boolean;
      begin
        Result := (Written <> '') and
          RunGit(FRoot, ['rev-parse', '--verify', '-q', ARev + '^{commit}'], Seen) and
          (Trim(Seen) = Written);
      end;

    begin
      Result := False;
      After := HeadBranch;
      if After = HeadRef then
        Exit;
      if (HeadRef <> '') and IsWritten(HeadRef) then
        Exit;
      Result := True;
      if IsWritten('HEAD') then
      begin
        AId := Written;
        FError := 'The commit was made on ' + RefSaid(After) + ', not on ' + RefSaid(HeadRef) +
          ': HEAD was moved there, by a checkout or by a rename of the branch, while the ' +
          'commit was made.';
      end
      else
      begin
        if Written <> '' then
          AId := Written
        else
          AId := '?';
        FError := 'The commit was made but could not be checked: HEAD was moved from ' +
          RefSaid(HeadRef) + ' to ' + RefSaid(After) + ' while it was made.';
      end;
      FError := FError + LineEnding +
        'The index was left as it was, so the committed files may show as staged.';
    end;

    { Whether git made the commit ACommit the end of an operation that
      began meanwhile, as its entry in the reflog of Tip (the branch, or
      HEAD) says ("commit (cherry-pick): ..."), with the operation's
      name in AWhat. }
    function TookOperation(const ACommit: string; out AWhat: string): boolean;
    var
      Log, Line, Entry: string;
      Lines: TStringArray;
    begin
      Result := False;
      AWhat := '';
      if not RunGit(FRoot, ['log', '-g', '-n', '20', '--format=%H%x09%gs', Tip], Log) then
        Exit;
      Lines := Log.Split([#10]);
      for Line in Lines do
        if Pos(ACommit + #9, Line) = 1 then
        begin
          Entry := Copy(Line, Length(ACommit) + 2, MaxInt);
          if Pos('commit (cherry-pick)', Entry) = 1 then
            AWhat := 'cherry-pick'
          else if Pos('commit (rebase)', Entry) = 1 then
            AWhat := 'rebase'
          else if Pos('commit (merge)', Entry) = 1 then
            AWhat := 'merge';
          Exit(AWhat <> '');
        end;
    end;

    { update-index --force-remove of the Gone paths, in AIndex ('' for
      the repository's): that name alone, not what is under it. The
      names go on its standard input, NUL separated, so many of them do
      not grow the command line past what Windows takes; the real
      index again for a second or two while another git holds
      index.lock, as RunUnlocked does. }
    function RemoveGone(const AIndex: string): boolean;
    var
      Tries: integer;
      Why: string;
    begin
      Tries := 0;
      repeat
        Result := RunGitEnv(FRoot, ['update-index', '--force-remove', '-z', '--stdin'], [],
          Output, Why, AIndex, nil, nil, NulList(Gone));
        if Result then
          Exit;
        FError := Why;
        if (AIndex <> '') or (Pos('index.lock', Why) = 0) then
          Exit;
        Inc(Tries);
        if Tries < 10 then
          Sleep(150);
      until Tries = 10;
    end;

    { The new name of a rename in case alone keeps the mode the real
      index has for it (git mv's, the old name's), else HEAD's for the
      old name: with core.filemode false git add gives a name new to
      this index 100644, and a script would lose its executable bit. }
    function KeepAliasModes: boolean;
    var
      j: integer;
      Mode, Now, Blob: string;
    begin
      Result := True;
      if not RunGit(FRoot, ['config', '--type=bool', 'core.filemode'], Mode) or
        (Trim(Mode) <> 'false') then
        Exit;
      for j := 0 to Aliased.Count - 1 do
      begin
        if not RunGit(FRoot, ['--literal-pathspecs', 'ls-files', '-s', '--', AliasedTo[j]],
          Now, Index) then
          Exit(False);
        { "<mode> <blob> <stage>\t<path>" }
        Blob := Copy(Now, Pos(' ', Now) + 1, MaxInt);
        Blob := Copy(Blob, 1, Pos(' ', Blob) - 1);
        Now := Copy(Now, 1, Pos(' ', Now) - 1);
        if (Now <> '100644') and (Now <> '100755') then
          Continue;
        Mode := '';
        if RunGit(FRoot, ['--literal-pathspecs', 'ls-files', '-s', '--', AliasedTo[j]], Mode) then
          Mode := Copy(Mode, 1, Pos(' ', Mode) - 1);
        if (Mode = '') and RunGit(FRoot, ['--literal-pathspecs', 'ls-tree', 'HEAD', '--',
          Aliased[j]], Mode) then
          Mode := Copy(Mode, 1, Pos(' ', Mode) - 1);
        if ((Mode = '100644') or (Mode = '100755')) and (Mode <> Now) and
          not RunGit(FRoot, ['update-index', '--cacheinfo', Mode + ',' + Blob + ',' +
          AliasedTo[j]], Output, Index) then
          Exit(False);
      end;
    end;

  begin
    Result := False;
    Gone.CaseSensitive := True;
    for j := Spec.Count - 1 downto 0 do
      if Gone.IndexOf(Spec[j]) >= 0 then
        Spec.Delete(j);
    Index := TempFileName('gittan-commit-index-');
    DeleteFile(Index);
    HeadId := '';
    Expected := '';
    HeadRef := HeadBranch;
    if not OnAgreedBranch(HeadRef) then
      Exit;
    if RunGit(FRoot, ['rev-parse', '--verify', '-q', 'HEAD^{commit}'], HeadId) then
    begin
      HeadId := Trim(HeadId);
      { The commit agreed to, not another made on the branch since,
        which the tree would be read from and the commit made on. }
      if (AHead <> '') and (HeadId <> AHead) then
      begin
        FError := 'Not committed: HEAD has moved to another commit since.';
        Exit;
      end;
      { The new commit's first parent: HEAD, or for an amend HEAD's
        own, none for a root commit. }
      if AAmend then
      begin
        if not RunGit(FRoot, ['rev-list', '--parents', '-n', '1', HeadId], Expected) then
          Exit;
        Parents := Trim(Expected).Split([' ']);
        Expected := '';
        if Length(Parents) > 1 then
          Expected := Parents[1];
      end
      else
        Expected := HeadId;
      Result := RunGit(FRoot, ['read-tree', HeadId], Output, Index);
    end
    else if HeadUnborn then
    begin
      if (AHead <> '') and (AHead <> #0) then
      begin
        FError := 'Not committed: HEAD has moved to another commit since.';
        Exit;
      end;
      Result := RunGit(FRoot, ['read-tree', '--empty'], Output, Index);
    end
    else
    begin
      FError := 'Not committed: HEAD could not be read.';
      Exit;
    end;
    if not Result then
      Exit;
    { The old name of a rename in case alone goes first: git adds no
      file under a name the index holds in another case. }
    if Aliased.Count > 0 then
    begin
      WriteBytes(AddFile, NulList(Aliased));
      Result := RunGit(FRoot, ['--literal-pathspecs', 'rm', '--cached', '-q',
        '--ignore-unmatch', '--pathspec-from-file=' + AddFile, '--pathspec-file-nul'],
        Output, Index);
      if not Result then
        Exit;
    end;
    if (Gone.Count > 0) and not RemoveGone(Index) then
      Exit(False);
    { No pathspec at all would be the whole tree to add -A. }
    WriteBytes(SpecFile, NulList(Spec));
    Result := ((Spec.Count = 0) or RunGit(FRoot, ['--literal-pathspecs', 'add', '-A',
      '--pathspec-from-file=' + SpecFile, '--pathspec-file-nul'], Output, Index)) and
      KeepAliasModes and WriteParts(Index);
    if Result and (Untrack.Count > 0) then
    begin
      WriteBytes(AddFile, NulList(Untrack));
      Result := RunGit(FRoot, ['--literal-pathspecs', 'rm', '--cached', '-q',
        '--pathspec-from-file=' + AddFile, '--pathspec-file-nul'], Output, Index);
    end;
    if not Result then
      Exit;
    { The files as the caller looked at them (ASeen), now that the index
      has read them: one edited between that look and the read is
      another now, and one edited from here on is not in the index. }
    for j := 0 to High(ASeen) do
      if (ASeen[j].Stamp <> '') and
        ((FileFingerprint(FullPath(ASeen[j].Path), Readable) <> ASeen[j].Stamp) or
        not Readable) then
      begin
        FError := 'Not committed: ' + ASeen[j].Path + ' was edited while the commit was ' +
          'prepared.';
        Exit(False);
      end;
    WriteBytes(MsgFile, AMessage);
    Args := nil;
    AddCommitArgs(False);
    { A commit that is not to be made during an operation holds
      index.lock from here until the real index is set below: a merge,
      cherry-pick, revert or rebase writes the index before it writes
      the file that says it is in progress, and fails at the lock now,
      so none can begin while the commit is made, and git cannot make
      the commit that operation's own; nor can a checkout come between
      the commit and the index set to it. Hooks get the temporary index
      from git (GIT_INDEX_FILE) and need not the real one's lock. }
    if (coNoOperation in AOptions) and not LockIndex then
      Exit(False);
    try
      { Asked again, the lock held: what was in progress before it is
        seen here. }
      if StoppedByOperation(Operation) then
        Exit(False);
      { And the branch: one checked out while the temporary index was
        made (at the same commit, or the look at HEAD above would not
        have passed for long) would get the commit, and under the lock
        no checkout comes after this look. Held against the branch
        agreed to, and against the one the index was made on, which
        the commit is looked at on afterwards. What takes no index
        lock, a rename of the branch say, can still come between this
        look and git's write: WrittenElsewhere finds that afterwards. }
      Now := HeadBranch;
      if not OnAgreedBranch(Now) then
        Exit(False);
      if Now <> HeadRef then
      begin
        FError := 'Not committed: another branch was checked out while the commit was ' +
          'prepared.';
        Exit(False);
      end;
      { And the commit HEAD is at, the one the tree was read from (the
        one agreed to, AHead, when one was): git commit takes HEAD as
        it finds it for the parent, and a commit made on the branch
        while the temporary index was made would have its changes
        undone by the old tree's files. Nothing is written then. With
        the lock held no commit that takes it comes after this look;
        what takes none (git update-ref, a commit-tree) still can, and
        so can any commit when the lock is not held: that is found
        afterwards (Raced), with the commit made. }
      { A look that fails says nothing: the branch is without a commit
        only when git says so now (HeadUnborn), asked again here, as
        the first commit may have been made on it since the temporary
        index was begun empty; taken for unborn, that index would be
        committed on top of it. }
      if not RunGit(FRoot, ['rev-parse', '--verify', '-q', 'HEAD^{commit}'], Now) then
      begin
        if not HeadUnborn then
        begin
          FError := 'Not committed: HEAD could not be read.';
          Exit(False);
        end;
        Now := '';
      end;
      if Trim(Now) <> HeadId then
      begin
        FError := 'Not committed: HEAD moved to another commit while the commit was ' +
          'prepared.';
        Exit(False);
      end;
      { Files in conflict are an operation's whose index was written
        just before the lock was taken, and its file not yet. }
      if coNoOperation in AOptions then
      begin
        if not RunLocked(['ls-files', '-u'], Output) then
          Exit(False);
        if Trim(Output) <> '' then
        begin
          FError := 'Not committed: the index has files in conflict now.';
          Exit(False);
        end;
      end;
      Result := RunGit(FRoot, Args, Output, Index);
      if not Result then
        Exit;
      Written := SaidCommit(Output);
      { On the branch it was made for, or said with the id of the
        commit git wrote, wherever that is. }
      if WrittenElsewhere then
        Exit(False);
      { And should a merge have begun all the same (in the moment
        between its index and its MERGE_HEAD, or with the lock
        stale-removed by hand), the commit is its merge commit: said,
        so that nothing goes on from it, with its id, which tells a
        commit made from one that was refused. The index is the
        merge's to finish now, and left alone. A look that fails is no
        answer either: the commit is made, unchecked, and said so, and
        the real index is left as it was, since what HEAD is now is
        not known to reset it against: the files committed may show
        as staged still, which is said too. All of it looked at on the
        branch the commit was made on, not HEAD, which a checkout may
        have taken elsewhere since. }
      if HeadRef = '' then
        Tip := 'HEAD'
      else
        Tip := HeadRef;
      if not RunGit(FRoot, ['rev-list', '--parents', '-n', '1', Tip], Output) then
      begin
        Err := FError;
        if RunGit(FRoot, ['rev-parse', Tip], Output) then
          AId := Trim(Output);
        if AId = '' then
          AId := '?';
        FError := 'The commit was made but could not be checked: ' + Err + LineEnding +
          'The index was left as it was, so the committed files may show as staged.';
        Exit(False);
      end;
      Parents := Trim(Output).Split([' ']);
      if (coNoOperation in AOptions) and (Length(Parents) > 2) then
      begin
        AId := Parents[0];
        FError := 'A merge begun while the commit was made went into it: the last commit ' +
          'is that merge''s, with these files alone.';
        Exit(False);
      end;
      { The commit just made, as the look found it: HEAD read again after
        the reset below could be another's by then. }
      if Parents[0] <> '' then
        AId := Parents[0];
      { A cherry-pick has no parent of its own to tell it by: git took
        it in when its reflog says so, and has ended it. The same as for
        a merge, said with the id, and the index, with what the
        cherry-pick staged, left alone. }
      if (coNoOperation in AOptions) and TookOperation(AId, Output) then
      begin
        FError := 'A ' + Output + ' begun while the commit was made went into it: the ' +
          'last commit is in its place, with these files alone, and git has ended the ' +
          Output + '; what it staged is still in the index.';
        Exit(False);
      end;
      { Made on another commit than the tree was read from: the real
        index is still set right below, and then it is said. }
      if Length(Parents) > 1 then
        Raced := Parents[1] <> Expected
      else
        Raced := Expected <> '';
      Err := FError;
      { A path deleted with a folder in its place whose lines were partly
        taken (AParts): the commit has the file, which the real index
        gets from it as the others do, not a removal. }
      Parted := False;
      for j := Gone.Count - 1 downto 0 do
        for k := 0 to High(AParts) do
          if AParts[k].Path = Gone[j] then
          begin
            Spec.Add(Gone[j]);
            Gone.Delete(j);
            Parted := True;
            Break;
          end;
      if Aliased.Count > 0 then
        Spec.AddStrings(Aliased);
      if (Aliased.Count > 0) or Parted then
        WriteBytes(SpecFile, NulList(Spec));
      { The real index set against the commit just made, under
        index.lock (taken now for a commit that did not hold it, again
        for a second or two while another git has it), and only while
        HEAD is still the checkout the commit was made in: another
        branch or commit checked out meanwhile has an index of its own,
        which the commit's files are not to be staged into. }
      if (Spec.Count > 0) or (Gone.Count > 0) then
      begin
        if not FIndexLocked and not LockIndex then
          FCommitNote := FError
        else if not SameCheckout then
          FCommitNote := 'Another branch or commit was checked out, or another commit ' +
            'made, while the commit was made: the index was left as it was.'
        else
        begin
          if (Spec.Count > 0) and not RunLocked(['--literal-pathspecs', 'reset', '-q', AId,
            '--pathspec-from-file=' + SpecFile, '--pathspec-file-nul'], Output) then
            FCommitNote := FError
          else if (Gone.Count > 0) and not RemoveGone(FLockedIndex) then
            FCommitNote := FError
          else if not UnlockIndex(True) then
            FCommitNote := FError;
        end;
      end;
      FError := Err;
      if (AId = '') and RunGit(FRoot, ['rev-parse', Tip], Output) then
        AId := Trim(Output);
      if Raced then
      begin
        FError := 'Another commit was made on the branch while this one was prepared: ' +
          'the last commit is on top of it, and may undo its changes to other files.';
        { Nor could the index be set to it: the files committed may
          show as staged still. }
        if FCommitNote <> '' then
          FError := FError + LineEnding + 'The index could not be updated, so the ' +
            'committed files may still show as staged: ' + FCommitNote;
        Exit(False);
      end;
    finally
      { A lock that could not be removed is said beside what the
        commit itself has to say, not in its place: after its error,
        or as the note of a commit made. }
      Err := FError;
      if not UnlockIndex(False) then
      begin
        Left := FError;
        FError := Err;
        if not Result then
          FError := FError + LineEnding + Left
        else if FCommitNote = '' then
          FCommitNote := Left
        else if Pos(Left, FCommitNote) = 0 then
          FCommitNote := FCommitNote + LineEnding + Left;
      end;
    end;
  end;

begin
  AId := '';
  FCommitNote := '';
  if FRoot = '' then
    Exit(False);
  { Asked once for both: a merge quit between two looks would let the
    commit through and still take the whole index. }
  Op := Operation;
  if StoppedByOperation(Op) then
    Exit(False);
  Whole := not (coNoOperation in AOptions) and
    ((Op = 'merging') or (Op = 'cherry-picking') or (Op = 'reverting'));
  if (APaths.Count = 0) and not AAmend and not Whole then
  begin
    FError := 'No files chosen to commit.';
    Exit(False);
  end;
  { The whole index is committed as it is, no file read for it: files
    held to what they were looked at as cannot be. }
  if Whole and (Length(ASeen) > 0) then
  begin
    FError := 'Not committed: the repository is ' + Op + ' now, and the commit would take ' +
      'the whole index.';
    Exit(False);
  end;
  if not RunGit(FRoot, ['status', '--porcelain', '-z', '--untracked-files=all'], Output) then
    Exit(False);
  Fields := TStringList.Create;
  Chosen := TStringList.Create;
  Spec := TStringList.Create;
  Added := TStringList.Create;
  Untrack := TStringList.Create;
  Aliased := TStringList.Create;
  AliasedTo := TStringList.Create;
  Gone := TStringList.Create;
  SpecFile := TempFileName('gittan-paths-');
  AddFile := TempFileName('gittan-add-');
  MsgFile := TempFileName('gittan-message-');
  PartFile := TempFileName('gittan-part-');
  Index := '';
  EmptyOld := False;
  SeenAt := TStringList.Create;
  try
    SeenAt.UseLocale := False;
    SeenAt.CaseSensitive := True;
    SeenAt.Sorted := True;
    SeenAt.Duplicates := dupIgnore;
    for i := 0 to High(ASeen) do
      if not SeenAt.Find(ASeen[i].Path, SeenFound) then
        SeenAt.AddObject(ASeen[i].Path, TObject(PtrInt(i)));
    SeenMet := nil;
    SetLength(SeenMet, Length(ASeen));
    SeenRemoved := nil;
    SetLength(SeenRemoved, Length(ASeen));
    SeenKinds := nil;
    SetLength(SeenKinds, Length(ASeen));
    Chosen.CaseSensitive := True;
    Chosen.Sorted := True;
    Chosen.Duplicates := dupIgnore;
    Chosen.AddStrings(APaths);
    Spec.AddStrings(APaths);
    SplitNul(Output, Fields);
    i := 0;
    while i < Fields.Count do
    begin
      Entry := Fields[i];
      Inc(i);
      if Length(Entry) < 4 then
        Continue;
      XY := Copy(Entry, 1, 2);
      Path := Copy(Entry, 4, MaxInt);
      if (XY = 'DD') or (XY = 'AA') or (Pos('U', XY) > 0) then
      begin
        FError := 'Resolve the conflict in ' + Path + ' first.';
        Exit(False);
      end;
      { The kinds of a file looked at (ASeen), as ChangedFiles tells
        them: one taken out of the index and kept on disk is listed as
        deleted and again as untracked, which is not counted. }
      if (Length(ASeen) > 0) and SeenAt.Find(Path, SeenFound) then
      begin
        SeenFound := PtrInt(SeenAt.Objects[SeenFound]);
        if Entry[1] = 'D' then
          SeenRemoved[SeenFound] := True;
        if (XY <> '??') or not SeenRemoved[SeenFound] then
          SeenKinds[SeenFound] := SeenKinds[SeenFound] or (1 shl Ord(ChangeKind(XY)));
      end;
      if (Entry[1] in ['R', 'C']) or (Entry[2] in ['R', 'C']) then
      begin
        { The source as the caller saw it (ASeen), in the status the
          paths below are taken from. }
        if (i < Fields.Count) and (Length(ASeen) > 0) and (Chosen.IndexOf(Path) >= 0) then
        begin
          if SeenAt.Find(Path, SeenFound) then
          begin
            SeenFound := PtrInt(SeenAt.Objects[SeenFound]);
            SeenMet[SeenFound] := True;
          end
          else
            SeenFound := -1;
          if (SeenFound < 0) or (ASeen[SeenFound].Source <> Fields[i]) then
          begin
            FError := Format('Not committed: git now has %s as renamed from %s, which is ' +
              'not what was looked at.', [Path, Fields[i]]);
            Exit(False);
          end;
        end;
        if (i < Fields.Count) and (Pos('R', XY) > 0) and (Chosen.IndexOf(Path) >= 0) then
        begin
          { A rename in case alone on a volume that ignores case finds
            the new file under the old name too: the same entry, which
            is no source back. git commit --only refuses both names
            ("will not add file alias"), so the commit goes through an
            index of its own, the old name taken out of it first. }
          Same := SameDiskEntry(FullPath(Fields[i]), FullPath(Path));
          { A planned commit takes the rename as it was laid out: with
            its source on disk again, the source's path would commit
            that file back, and the rename would be a copy. }
          if (coNoOperation in AOptions) and not Same and
            (FileExists(FullPath(Fields[i])) or LinkTargetAt(FullPath(Fields[i]), Source) or
            (DirectoryExists(FullPath(Fields[i])) and not EmptyFolder(FullPath(Fields[i])))) then
          begin
            FError := Format('Not committed: %s, renamed to %s, is on disk again.',
              [Fields[i], Path]);
            Exit(False);
          end;
          { An empty folder there holds no file to commit back, but git
            commit --only cannot index the path ("does not have a commit
            checked out"); an index of its own takes the old path out by
            its name alone (Gone), so a file that turns up under the
            folder meanwhile is not added with it. }
          if not Same and DirectoryExists(FullPath(Fields[i])) and
            not LinkTargetAt(FullPath(Fields[i]), Source) and
            EmptyFolder(FullPath(Fields[i])) then
          begin
            EmptyOld := True;
            Gone.Add(Fields[i]);
          end
          else if Same then
          begin
            Aliased.Add(Fields[i]);
            AliasedTo.Add(Path);
          end
          { A planned commit takes the old path out by its name alone
            too: it is not on disk now (asked above), and one put there
            again before add -A reads the work tree would be added with
            the commit's files, unseen. }
          else if coNoOperation in AOptions then
            Gone.Add(Fields[i])
          else
            Spec.Add(Fields[i]);
        end;
        Inc(i);
      end;
      if Chosen.IndexOf(Path) < 0 then
        Continue;
      if XY = '??' then
        Added.Add(Path)
      else if Whole and (XY[1] <> 'D') then
        Added.Add(Path)
      else if (XY[1] = 'D') and FileExists(FullPath(Path)) then
        Untrack.Add(Path)
      { A deleted file with a folder in its place: the folder's files
        are changes of their own (??), not chosen with it. }
      else if not Whole and (Pos('D', XY) > 0) and DirectoryExists(FullPath(Path)) and
        not LinkTargetAt(FullPath(Path), Source) then
        Gone.Add(Path);
    end;
    for i := 0 to High(ASeen) do
    begin
      if (ASeen[i].Source <> '') and not SeenMet[i] then
      begin
        FError := Format('Not committed: git no longer has %s as renamed from %s.',
          [ASeen[i].Path, ASeen[i].Source]);
        Exit(False);
      end;
      if (ASeen[i].Kinds <> 0) and (SeenKinds[i] <> ASeen[i].Kinds) then
      begin
        FError := Format('Not committed: %s is another kind of change in git status than ' +
          'when it was looked at.', [ASeen[i].Path]);
        Exit(False);
      end;
    end;
    { A file taken out of the index but kept (git rm --cached) is
      untracked too, and is not to go back in. }
    Added.CaseSensitive := True;
    for Path in Untrack do
      if Added.IndexOf(Path) >= 0 then
        Added.Delete(Added.IndexOf(Path));

    { A commit held to something, to no operation (coNoOperation), a
      branch (ABranch) or a commit (AHead), goes through the index of
      its own with whole files alone too: git commit --only asks about
      none of them, and a branch checked out at the same commit since
      the caller looked would get the commit. }
    if ((Length(AParts) > 0) or (Untrack.Count > 0) or (Aliased.Count > 0) or EmptyOld or
      (Gone.Count > 0) or (coNoOperation in AOptions) or (AHead <> '') or (ABranch <> '') or
      (Length(ASeen) > 0)) and not Whole then
      Exit(CommitThroughIndex);
    if Added.Count > 0 then
    begin
      WriteBytes(AddFile, NulList(Added));
      if not RunGit(FRoot, ['--literal-pathspecs', 'add', '-A',
        '--pathspec-from-file=' + AddFile, '--pathspec-file-nul'], Output) then
        Exit(False);
    end;
    if Whole and not WriteParts('') then
      Exit(False);
    WriteBytes(MsgFile, AMessage);
    Args := nil;
    AddArg(Args, '--literal-pathspecs');
    AddCommitArgs(True);
    if not Whole then
    begin
      AddArg(Args, '--only');
      if Spec.Count > 0 then
      begin
        WriteBytes(SpecFile, NulList(Spec));
        AddArg(Args, '--pathspec-from-file=' + SpecFile);
        AddArg(Args, '--pathspec-file-nul');
      end;
    end;
    Result := RunGit(FRoot, Args, Output);
    if not Result then
    begin
      { Put the untracked files back as they were; what git said about
        the commit is the error to show. }
      if not Whole and (Added.Count > 0) then
      begin
        Err := FError;
        if not RunUnlocked(['--literal-pathspecs', 'rm', '--cached', '-q',
          '--pathspec-from-file=' + AddFile, '--pathspec-file-nul']) then
          Err := Err + LineEnding + 'The new files are still added to the index: ' + FError;
        FError := Err;
      end;
      Exit;
    end;
    if RunGit(FRoot, ['rev-parse', 'HEAD'], Output) then
      AId := Trim(Output);
  finally
    SeenAt.Free;
    Fields.Free;
    Chosen.Free;
    Spec.Free;
    Added.Free;
    Untrack.Free;
    Aliased.Free;
    AliasedTo.Free;
    Gone.Free;
    DeleteFile(SpecFile);
    DeleteFile(AddFile);
    DeleteFile(MsgFile);
    DeleteFile(PartFile);
    if Index <> '' then
    begin
      DeleteFile(Index);
      DeleteFile(Index + '.lock');
    end;
  end;
end;

{ ---------------------------------------------------------------------------
  Remotes
  ---------------------------------------------------------------------------
  Fetch, pull and push go to the network: they run with
  RemoteEnvironment, and their output on stderr (progress, "To ...") is
  no failure. }
function RemoteEnvironmentIn(const ADir: string; AConnectTimeout: integer;
  APush: boolean; AAsk: boolean): TStringArray;
var
  Output, Err, Line, Key, Batch: string;
  OwnSsh, OwnSpeed, OwnAskpass: boolean;
  Lines, Ask: TStringArray;
  Sp, i: integer;
begin
  Result := nil;
  if AConnectTimeout <= 0 then
    AConnectTimeout := RemoteConnectTimeout;
  Ask := nil;
  if AAsk then
    Ask := AskpassEnvironment;
  OwnAskpass := EnvironmentVariable('GIT_ASKPASS') <> '';
  OwnSsh := (EnvironmentVariable('GIT_SSH_COMMAND') <> '') or
    (EnvironmentVariable('GIT_SSH') <> '');
  OwnSpeed := APush or (EnvironmentVariable('GIT_HTTP_LOW_SPEED_LIMIT') <> '') or
    (EnvironmentVariable('GIT_HTTP_LOW_SPEED_TIME') <> '');
  { One git for both: the keys come lowercased but for a URL's part. }
  if (ADir <> '') and not (OwnSsh and OwnSpeed and (OwnAskpass or (Length(Ask) = 0))) and
    RunGitIn(ADir, ['config', '--get-regexp',
    '^(core\.sshcommand|core\.askpass|http\..*lowspeed(limit|time))$'], Output, Err) then
  begin
    Lines := Output.Split([#10]);
    for Line in Lines do
    begin
      Sp := Pos(' ', Line);
      if Sp = 0 then
        Key := Trim(Line)
      else
        Key := Copy(Line, 1, Sp - 1);
      if Key = 'core.sshcommand' then
      begin
        if (Sp > 0) and (Trim(Copy(Line, Sp + 1, MaxInt)) <> '') then
          OwnSsh := True;
      end
      else if Key = 'core.askpass' then
      begin
        if (Sp > 0) and (Trim(Copy(Line, Sp + 1, MaxInt)) <> '') then
          OwnAskpass := True;
      end
      else if Key <> '' then
        OwnSpeed := True;
    end;
  end;
  { What ssh would ask goes to the window; without one it fails at once
    rather than wait at a terminal nobody sees. }
  Batch := '-o BatchMode=yes ';
  if Length(Ask) > 0 then
  begin
    Batch := '';
    for i := 0 to High(Ask) do
      if OwnAskpass and (Pos('GIT_ASKPASS=', Ask[i]) = 1) then
        Continue
      else if (EnvironmentVariable('SSH_ASKPASS') <> '') and (Pos('SSH_ASKPASS=', Ask[i]) = 1) then
        { The desktop's own (ksshaskpass, say), still forced, since
          there may be no display; unless the user says otherwise. }
        Continue
      else if (EnvironmentVariable('SSH_ASKPASS_REQUIRE') <> '') and
        (Pos('SSH_ASKPASS_REQUIRE=', Ask[i]) = 1) then
        Continue
      else
        Result := Concat(Result, [Ask[i]]);
  end;
  if not OwnSsh then
    Result := Concat(Result, ['GIT_SSH_COMMAND=ssh ' + Batch + '-o ConnectTimeout=' +
      IntToStr(AConnectTimeout) + ' -o ServerAliveInterval=' +
      IntToStr(RemoteAliveInterval) + ' -o ServerAliveCountMax=' +
      IntToStr(RemoteAliveCount)]);
  if not OwnSpeed then
    Result := Concat(Result, ['GIT_HTTP_LOW_SPEED_LIMIT=' + IntToStr(RemoteLowSpeedLimit),
      'GIT_HTTP_LOW_SPEED_TIME=' + IntToStr(RemoteLowSpeedTime)]);
end;

function TGittanRepo.RemoteEnvironment(APush: boolean): TStringArray;
begin
  Result := RemoteEnvironmentIn(FRoot, 0, APush, FAsk);
end;

{ git clone runs in the parent, so a relative URL means what it says
  there, and the config read for ssh is the user's. It runs in a thread
  the user started, so git and ssh may ask in the window. }
function CloneRepository(const AUrl, ATarget: string; ASubmodules: boolean;
  out AError: string; AOnOutput: TGittanOutputEvent): boolean;
var
  Parent, Output: string;
begin
  Parent := ExtractFileDir(ExcludeTrailingPathDelimiter(ATarget));
  if (AUrl = '') or (Parent = '') or not DirectoryExists(Parent) then
  begin
    AError := Format('The folder %s does not exist.', [Parent]);
    Exit(False);
  end;
  if ASubmodules then
    Result := RunGitEnv(Parent, ['clone', '--progress', '--recurse-submodules', '--', AUrl,
      ATarget], RemoteEnvironmentIn(Parent, 0, False, True), Output, AError, '', AOnOutput)
  else
    Result := RunGitEnv(Parent, ['clone', '--progress', '--', AUrl, ATarget],
      RemoteEnvironmentIn(Parent, 0, False, True), Output, AError, '', AOnOutput);
  if not Result then
    AError := AskpassError(AError);
end;

function InitRepository(const ADir: string; out AError: string): boolean;
var
  Output: string;
begin
  if not DirectoryExists(ADir) then
  begin
    AError := Format('The folder %s does not exist.', [ADir]);
    Exit(False);
  end;
  Result := RunGitIn(ADir, ['init'], Output, AError);
end;

{ As git's guess_dir_name: the end of the URL, a ".git" bundle or bare
  suffix dropped, and of a URL with nothing after the host, the host. }
function CloneFolderName(const AUrl: string): string;
var
  S: string;
  i, Cut: integer;
begin
  S := Trim(AUrl);
  while (S <> '') and (S[Length(S)] in ['/', '\']) do
    SetLength(S, Length(S) - 1);
  if LowerCase(Copy(S, Length(S) - 4, 5)) = '/.git' then
    SetLength(S, Length(S) - 5)
  else if LowerCase(Copy(S, Length(S) - 3, 4)) = '.git' then
    SetLength(S, Length(S) - 4);
  if LowerCase(Copy(S, Length(S) - 6, 7)) = '.bundle' then
    SetLength(S, Length(S) - 7);
  while (S <> '') and (S[Length(S)] in ['/', '\']) do
    SetLength(S, Length(S) - 1);
  Cut := 0;
  for i := Length(S) downto 1 do
    if S[i] in ['/', '\', ':'] then
    begin
      Cut := i;
      Break;
    end;
  { https://host:8080 or user@host:22: the part after the colon is a
    port, and the host is the name. }
  if (Cut > 0) and (S[Cut] = ':') and (StrToIntDef(Copy(S, Cut + 1, MaxInt), -1) >= 0) then
  begin
    SetLength(S, Cut - 1);
    Cut := 0;
    for i := Length(S) downto 1 do
      if S[i] in ['/', '\', ':'] then
      begin
        Cut := i;
        Break;
      end;
  end;
  Result := Copy(S, Cut + 1, MaxInt);
  i := Pos('@', Result);
  if i > 0 then
    Result := Copy(Result, i + 1, MaxInt);
end;

function IsWebUrl(const AUrl: string): boolean;
var
  Lower: string;
begin
  Lower := LowerCase(Trim(AUrl));
  Result := (Copy(Lower, 1, 8) = 'https://') or (Copy(Lower, 1, 7) = 'http://') or
    (Copy(Lower, 1, 7) = 'mailto:');
end;

function LooksLikeCloneUrl(const AText: string): boolean;
const
  Schemes: array[0..5] of string = ('https://', 'http://', 'ssh://', 'git://', 'file://',
    'git+ssh://');
var
  S, Scheme: string;
  At, Colon: integer;
begin
  S := Trim(AText);
  if (S = '') or (Pos(' ', S) > 0) or (Pos(#10, S) > 0) or (Pos(#9, S) > 0) then
    Exit(False);
  for Scheme in Schemes do
    if (Pos(Scheme, LowerCase(S)) = 1) and (Length(S) > Length(Scheme)) then
      Exit(True);
  { user@host:path, the user and the host without a slash. }
  At := Pos('@', S);
  Colon := Pos(':', S);
  Result := (At > 1) and (Colon > At + 1) and (Colon < Length(S)) and
    (Pos('/', Copy(S, 1, Colon)) = 0);
end;

{ With NoVerify a push gets --no-verify right after the command. AConfigDir
  is the repository whose config says how ssh is run, '' for this one.
  AEnvironment goes along with what that gives. }
function TGittanRepo.RunRemote(const AArgs: array of string; ACancellable: boolean;
  const AIndexFile, AConfigDir: string; const AEnvironment: TStringArray): boolean;
var
  Asked: TGittanCancelEvent;
  Output, Err: string;
  Args, Environment: TStringArray;
  i: integer;
  IsPush: boolean;
begin
  Args := nil;
  SetLength(Args, Length(AArgs));
  for i := 0 to High(AArgs) do
    Args[i] := AArgs[i];
  IsPush := (Length(Args) > 0) and (Args[0] = 'push');
  if FNoVerify and IsPush then
    Insert('--no-verify', Args, 1);
  Asked := nil;
  if ACancellable then
    Asked := FCancel;
  if AConfigDir = '' then
    Environment := RemoteEnvironment(IsPush)
  else
    Environment := RemoteEnvironmentIn(AConfigDir, 0, IsPush, FAsk);
  Environment := Concat(Environment, AEnvironment);
  Result := (FRoot <> '') and RunGitEnv(FRoot, Args, Environment, Output, Err,
    AIndexFile, FOnOutput, Asked);
  if not Result then
    FError := AskpassError(Err);
end;

{ --progress: git reports its progress ("Writing objects: 33%") only at
  a terminal unless asked, and OnOutput shows it. }
function TGittanRepo.Fetch: boolean;
begin
  Result := RunRemote(['fetch', '--all', '--prune', '--progress']);
end;

{ A path git or git-lfs takes as it is: from the root on Unix, from a
  drive or a share on Windows. }
function IsAbsolutePath(const APath: string): boolean;
begin
  {$ifdef windows}
  Result := (Length(APath) >= 3) and (APath[2] = ':') and (APath[3] in ['\', '/']) or
    (Length(APath) >= 2) and (APath[1] in ['\', '/']) and (APath[2] in ['\', '/']);
  {$else}
  Result := (APath <> '') and (APath[1] = '/');
  {$endif}
end;

function RepoConfigPath(const ARoot: string): string;
var
  Dir, Line: string;
begin
  Result := '';
  if ARoot = '' then
    Exit;
  Dir := IncludeTrailingPathDelimiter(ARoot) + '.git';
  if FileExists(Dir) and not DirectoryExists(Dir) then
  begin
    { A worktree's .git file: "gitdir: <path>". }
    Line := Trim(ReadFileBytes(Dir));
    if Pos('gitdir:', Line) <> 1 then
      Exit;
    Dir := Trim(Copy(Line, 8, MaxInt));
    if not IsAbsolutePath(Dir) then
      Dir := ExpandFileName(IncludeTrailingPathDelimiter(ARoot) + Dir);
    if FileExists(IncludeTrailingPathDelimiter(Dir) + 'commondir') then
    begin
      Line := Trim(ReadFileBytes(IncludeTrailingPathDelimiter(Dir) + 'commondir'));
      if Line <> '' then
        if IsAbsolutePath(Line) then
          Dir := Line
        else
          Dir := ExpandFileName(IncludeTrailingPathDelimiter(Dir) + Line);
    end;
  end;
  if DirectoryExists(Dir) then
    Result := IncludeTrailingPathDelimiter(Dir) + 'config';
end;

{ The time and size of the file, -1 and -1 when it is not there. }
procedure FileStamp(const APath: string; out AAge: longint; out ASize: int64);
var
  Info: TSearchRec;
begin
  AAge := -1;
  ASize := -1;
  if (APath <> '') and (FindFirst(APath, faAnyFile, Info) = 0) then
  begin
    AAge := Info.Time;
    ASize := Info.Size;
    FindClose(Info);
  end;
end;

{ The SQUASH_MSG files found with nothing staged, by the git directory,
  for every TGittanRepo of the process: the watcher has its own. One
  written anew has another time or size, or was asked for here
  (ForgetSquashStale). }
type
  TSquashStale = record
    Dir: string;
    Age: longint;
    Size: int64;
  end;

var
  GSquashLock: TRTLCriticalSection;
  GSquashStale: array of TSquashStale;

function SquashStale(const ADir: string): boolean;
var
  Age: longint;
  Size: int64;
  i: integer;
begin
  FileStamp(IncludeTrailingPathDelimiter(ADir) + 'SQUASH_MSG', Age, Size);
  Result := False;
  EnterCriticalSection(GSquashLock);
  try
    for i := 0 to High(GSquashStale) do
      if (GSquashStale[i].Dir = ADir) and (GSquashStale[i].Age = Age) and
        (GSquashStale[i].Size = Size) then
        Exit(True);
  finally
    LeaveCriticalSection(GSquashLock);
  end;
end;

procedure ForgetSquashStale(const ADir: string);
var
  i: integer;
begin
  EnterCriticalSection(GSquashLock);
  try
    for i := High(GSquashStale) downto 0 do
      if GSquashStale[i].Dir = ADir then
        Delete(GSquashStale, i, 1);
  finally
    LeaveCriticalSection(GSquashLock);
  end;
end;

procedure SetSquashStale(const ADir: string);
var
  New: TSquashStale;
begin
  New.Dir := ADir;
  FileStamp(IncludeTrailingPathDelimiter(ADir) + 'SQUASH_MSG', New.Age, New.Size);
  EnterCriticalSection(GSquashLock);
  try
    ForgetSquashStale(ADir);
    Insert(New, GSquashStale, 0);
  finally
    LeaveCriticalSection(GSquashLock);
  end;
end;

const
  { How long an answer is kept, as it may come from the user's config or
    a file either includes, which have no stamp here. }
  ConflictStyleKeepMs = 30000;

{ Whether merge.conflictStyle is set for the repository at ARoot, in any
  config, from what is remembered while its own config file is unchanged
  and for a while, else asked of git and remembered. }
function OwnConflictStyle(const ARoot: string): boolean;
var
  Output, Err, Path: string;
  Age: longint;
  Size: int64;
  i, At: integer;
begin
  Path := RepoConfigPath(ARoot);
  FileStamp(Path, Age, Size);
  if Path <> '' then
  begin
    EnterCriticalSection(GConflictLock);
    try
      for i := 0 to High(GConflictOwn) do
        if (GConflictOwn[i].Root = ARoot) and (GConflictOwn[i].ConfigPath = Path) and
          (GConflictOwn[i].Age = Age) and (GConflictOwn[i].Size = Size) and
          (GetTickCount64 - GConflictOwn[i].Asked < ConflictStyleKeepMs) then
          Exit(GConflictOwn[i].Own);
    finally
      LeaveCriticalSection(GConflictLock);
    end;
  end;
  Result := RunGitIn(ARoot, ['config', '--get', 'merge.conflictStyle'], Output, Err) and
    (Trim(Output) <> '');
  if Path = '' then
    Exit;
  EnterCriticalSection(GConflictLock);
  try
    At := -1;
    for i := 0 to High(GConflictOwn) do
      if GConflictOwn[i].Root = ARoot then
        At := i;
    if At < 0 then
    begin
      At := Length(GConflictOwn);
      SetLength(GConflictOwn, At + 1);
    end;
    GConflictOwn[At].Root := ARoot;
    GConflictOwn[At].ConfigPath := Path;
    GConflictOwn[At].Age := Age;
    GConflictOwn[At].Size := Size;
    GConflictOwn[At].Own := Result;
    GConflictOwn[At].Asked := GetTickCount64;
  finally
    LeaveCriticalSection(GConflictLock);
  end;
end;

function ConflictStyleArgs(const ARoot: string): TStringArray;
var
  Version: string;
  Major, Minor: integer;
begin
  Result := nil;
  if (ARoot <> '') and OwnConflictStyle(ARoot) then
    Exit;
  if GConflictStyle = 0 then
    if GitVersion(Version, Major, Minor) and ((Major > 2) or ((Major = 2) and (Minor >= 35))) then
      GConflictStyle := 1
    else
      GConflictStyle := 2;
  if GConflictStyle = 1 then
    Result := ['-c', 'merge.conflictStyle=zdiff3']
  else
    Result := ['-c', 'merge.conflictStyle=diff3'];
end;

function TGittanRepo.LastFetch: TDateTime;
var
  Name: string;
begin
  Result := 0;
  if FRoot = '' then
    Exit;
  if FFetchHead = '' then
  begin
    if not RunGit(FRoot, ['rev-parse', '--git-path', 'FETCH_HEAD'], Name) then
      Exit;
    Name := Trim(Name);
    if (Name <> '') and not IsAbsolutePath(Name) then
      Name := IncludeTrailingPathDelimiter(FRoot) + Name;
    FFetchHead := Name;
  end;
  Name := FFetchHead;
  if (Name = '') or not FileAge(Name, Result) then
    Result := 0;
end;

{ Whether the config says how to pull: then pmAuto leaves it to git. }
function PullConfigured(const ARoot, ABranch: string): boolean;
var
  Output, Err: string;
begin
  Result := RunGitIn(ARoot, ['config', 'pull.rebase'], Output, Err) or
    RunGitIn(ARoot, ['config', 'pull.ff'], Output, Err) or
    ((ABranch <> '') and RunGitIn(ARoot, ['config', 'branch.' + ABranch + '.rebase'],
    Output, Err));
end;

{ Whether the config makes a pull rebase: branch.<name>.rebase, else
  pull.rebase, anything but false (merges, interactive). }
function PullRebases(const ARoot, ABranch: string): boolean;
var
  Output, Err: string;
begin
  if not (((ABranch <> '') and RunGitIn(ARoot, ['config', 'branch.' + ABranch + '.rebase'],
    Output, Err)) or RunGitIn(ARoot, ['config', 'pull.rebase'], Output, Err)) then
    Exit(False);
  Output := LowerCase(Trim(Output));
  Result := (Output <> '') and (Output <> 'false') and (Output <> 'no') and
    (Output <> 'off') and (Output <> '0');
end;

function ParseSubmoduleStatus(const AOutput: string; AKnown: TStrings): TSubmoduleStatuses;
var
  At, Space, After, Best, i: integer;
  Path: string;
  Fits: boolean;
  Taken: array of boolean;
  Item: TSubmoduleStatus;

  { The start of the line after At. }
  function NextLine(AFrom: integer): integer;
  begin
    Result := PosEx(#10, AOutput, AFrom);
    if Result = 0 then
      Result := Length(AOutput) + 1
    else
      Inc(Result);
  end;

begin
  Result := nil;
  Taken := nil;
  SetLength(Taken, AKnown.Count);
  At := 1;
  while At <= Length(AOutput) do
  begin
    { After the commit: the mark itself may be a space. }
    Space := PosEx(' ', AOutput, At + 1);
    if Space = 0 then
      Break;
    Best := -1;
    for i := 0 to AKnown.Count - 1 do
    begin
      Path := AKnown[i];
      if (Path = '') or Taken[i] or
        ((Best >= 0) and (Length(Path) >= Length(AKnown[Best]))) or
        (Copy(AOutput, Space + 1, Length(Path)) <> Path) then
        Continue;
      After := Space + 1 + Length(Path);
      Fits := (After > Length(AOutput)) or (AOutput[After] = #10) or
        (Copy(AOutput, After, 2) = #13#10) or (Copy(AOutput, After, 2) = ' (');
      if Fits then
        Best := i;
    end;
    if Best < 0 then
    begin
      At := NextLine(At);
      Continue;
    end;
    Taken[Best] := True;
    Item.Mark := AOutput[At];
    Item.Hash := Copy(AOutput, At + 1, Space - At - 1);
    Item.Path := AKnown[Best];
    Result := Concat(Result, [Item]);
    { The description, a ref's name, has no line break. }
    At := NextLine(Space + 1 + Length(Item.Path));
  end;
end;

{ The gitlinks of the index of ARoot (mode 160000), each once, with the
  commits they record in AHashes, when given, at the same index: '' for
  one in conflict, which records more than one. APath alone, unless it is
  empty. }
function IndexGitlinks(const ARoot: string; AKnown: TStrings; AHashes: TStrings = nil;
  const APath: string = ''): boolean;
var
  Staged, Err, Field, Path, Hash: string;
  Fields: TStringList;
  Args: TStringArray;
begin
  AKnown.Clear;
  if AHashes <> nil then
    AHashes.Clear;
  Args := ['--literal-pathspecs', 'ls-files', '--stage', '-z'];
  if APath <> '' then
    Args := Concat(Args, ['--', APath]);
  Result := RunGitIn(ARoot, Args, Staged, Err);
  if not Result then
    Exit;
  Fields := TStringList.Create;
  try
    SplitNul(Staged, Fields);
    for Field in Fields do
      if (Copy(Field, 1, 7) = '160000 ') and (Pos(#9, Field) > 0) then
      begin
        { "160000 <commit> <stage>\t<path>" }
        Path := Copy(Field, Pos(#9, Field) + 1, MaxInt);
        Hash := Copy(Field, 8, PosEx(' ', Field, 8) - 8);
        { A conflict has one for each stage, one after the other. }
        if (AKnown.Count = 0) or (AKnown[AKnown.Count - 1] <> Path) then
        begin
          AKnown.Add(Path);
          if Copy(Field, Pos(#9, Field) - 1, 1) <> '0' then
            Hash := '';
          if AHashes <> nil then
            AHashes.Add(Hash);
        end;
      end;
  finally
    Fields.Free;
  end;
end;

{ The submodules in the commit checked out in ARoot, with the commits it
  has for them, whatever the index has been given since. False when they
  could not be read. }
function HeadGitlinks(const ARoot: string; AKnown, AHashes: TStrings): boolean;
const
  Link = '160000 commit ';
var
  Output, Err, Field: string;
  Fields: TStringList;
  Tab: integer;
begin
  AKnown.Clear;
  AHashes.Clear;
  Result := RunGitIn(ARoot, ['ls-tree', '-r', '-z', 'HEAD'], Output, Err);
  if not Result then
    Exit;
  Fields := TStringList.Create;
  try
    SplitNul(Output, Fields);
    for Field in Fields do
    begin
      Tab := Pos(#9, Field);
      if (Copy(Field, 1, Length(Link)) <> Link) or (Tab = 0) then
        Continue;
      AKnown.Add(Copy(Field, Tab + 1, MaxInt));
      AHashes.Add(Copy(Field, Length(Link) + 1, Tab - Length(Link) - 1));
    end;
  finally
    Fields.Free;
  end;
end;

{ The commit the index of ARoot records for the submodule APath, '' when
  it has none or is in conflict. False when the index could not be
  read. }
function ReadRecorded(const ARoot, APath: string; out AHash: string): boolean;
var
  Known, Hashes: TStringList;
  i: integer;
begin
  AHash := '';
  Known := TStringList.Create;
  Hashes := TStringList.Create;
  try
    Result := IndexGitlinks(ARoot, Known, Hashes, APath);
    for i := 0 to Known.Count - 1 do
      if Known[i] = APath then
      begin
        AHash := Hashes[i];
        Break;
      end;
  finally
    Hashes.Free;
    Known.Free;
  end;
end;

const
  SubmodulesUnread = 'git could not read the submodules.';
  SubmodulesOther = 'The submodules were not updated, as another branch was checked out while ' +
    'the pull ran.';
  SubmodulesRestaged = 'The submodules were not updated, as another commit has been staged for ' +
    'one of them since you asked. Update again to go by that.';
  SubmoduleRemapped = 'The submodule %s was not checked out: .gitmodules says something else ' +
    'about it in the work tree than in the commit checked out. Put it back as in the commit, ' +
    'or update the submodule on its own to go by the change.';
  SubmoduleNoUrl = 'The submodule %s was not checked out: the .gitmodules of the commit gives it ' +
    'no name, or no URL that can be used.';
  SubmoduleHeadUnknown = 'The submodule %s was not updated, as git could not read what is ' +
    'checked out in it.';
  SubmoduleHeadUnread = 'The submodule %s was updated, but git could not read what is checked ' +
    'out in it, so the ones in it were not looked at.';
  SubmodulesWait = 'The submodules were left as they were, as the changes put back after the ' +
    'pull are in conflict. Resolve that first, then update them.';

{ What `git submodule status` says of the submodules of ARoot: "+"
  checked out at another commit than the recorded one, "-" not
  initialized, " " at it. AKnown gets every gitlink of the index, also
  when the status cannot be read and they can. False, with AError, when
  either cannot. With AOnly git is asked of those alone, as one that
  .gitmodules does not name fails the status of them all; those of AOnly
  the index has none of are in no list. Without it, one the index has and
  the commit checked out has not, as a hook may stage it, is left out
  when they cannot be read with it, and is "?" then. }
function ReadSubmodules(const ARoot: string; out AItems: TSubmoduleStatuses;
  AKnown: TStrings; out AError: string; AOnly: TStrings = nil): boolean;
var
  Output: string;
  Listed: boolean;
  InHead, HeadHashes, Committed: TStringList;
  Item: TSubmoduleStatus;
  i: integer;

  { The status of the ones of APaths, which are those asked about and no
    other (ParseSubmoduleStatus). }
  function Ask(APaths: TStrings; out AReason: string): boolean;
  var
    Args: TStringArray;
    k: integer;
  begin
    AReason := '';
    { None named would be all of them. }
    if APaths.Count = 0 then
      Exit(True);
    Args := ['--literal-pathspecs', 'submodule', 'status', '--'];
    for k := 0 to APaths.Count - 1 do
      Args := Concat(Args, [APaths[k]]);
    Result := RunGitIn(ARoot, Args, Output, AReason);
    if Result then
      AItems := ParseSubmoduleStatus(Output, APaths);
  end;

begin
  AItems := nil;
  AError := '';
  Listed := IndexGitlinks(ARoot, AKnown);
  if AOnly <> nil then
  begin
    for i := AKnown.Count - 1 downto 0 do
      if AOnly.IndexOf(AKnown[i]) < 0 then
        AKnown.Delete(i);
    Result := Listed and Ask(AKnown, AError);
  end
  else
  begin
    Result := RunGitIn(ARoot, ['submodule', 'status'], Output, AError) and Listed;
    if Result then
      AItems := ParseSubmoduleStatus(Output, AKnown)
    else if Listed then
    begin
      InHead := TStringList.Create;
      HeadHashes := TStringList.Create;
      Committed := TStringList.Create;
      try
        InHead.CaseSensitive := True;
        if HeadGitlinks(ARoot, InHead, HeadHashes) then
        begin
          for i := 0 to AKnown.Count - 1 do
            if InHead.IndexOf(AKnown[i]) >= 0 then
              Committed.Add(AKnown[i]);
          if Committed.Count < AKnown.Count then
            Result := Ask(Committed, AError);
        end;
        if Result then
          for i := 0 to AKnown.Count - 1 do
            if InHead.IndexOf(AKnown[i]) < 0 then
            begin
              Item := Default(TSubmoduleStatus);
              Item.Mark := '?';
              Item.Path := AKnown[i];
              AItems := Concat(AItems, [Item]);
            end;
      finally
        Committed.Free;
        HeadHashes.Free;
        InHead.Free;
      end;
    end;
  end;
  AError := Trim(AError);
  if not Result and (AError = '') then
    AError := SubmodulesUnread;
end;

{ The ones of AItems at their recorded commits, into APaths, with the
  commits in AHashes at the same index. }
procedure TakeAtRecorded(const AItems: TSubmoduleStatuses; APaths, AHashes: TStrings);
var
  Item: TSubmoduleStatus;
begin
  APaths.Clear;
  AHashes.Clear;
  for Item in AItems do
    if Item.Mark = ' ' then
    begin
      APaths.Add(Item.Path);
      AHashes.Add(Item.Hash);
    end;
end;

{ The commit checked out in ADir, '' for none, or when it cannot be read. }
function HeadIn(const ADir: string): string;
var
  Err: string;
begin
  if RunGitIn(ADir, ['rev-parse', '--verify', '-q', 'HEAD'], Result, Err) then
    Result := Trim(Result)
  else
    Result := '';
end;

{ Whether the submodule at ADir has not got ATarget, the commit recorded
  for it, in ALeft, after an update that went well: git was told to leave it alone
  (submodule.<name>.update is none, or it is not active). One whose
  update merges or rebases has the commit among its own. False when what
  is checked out there cannot be read. }
function LeftAlone(const ADir, ATarget: string; out ALeft: boolean): boolean;
var
  Output, Err, Head: string;
begin
  Head := HeadIn(ADir);
  ALeft := (ATarget <> '') and (Head <> ATarget) and ((Head = '') or
    not RunGitIn(ADir, ['merge-base', '--is-ancestor', ATarget, Head], Output, Err));
  { A branch with no commit yet is a HEAD all the same. }
  Result := (ATarget = '') or (Head <> '') or
    RunGitIn(ADir, ['symbolic-ref', '-q', 'HEAD'], Output, Err);
end;

{ The .gitmodules git goes by in ADir, in ABlob: the work tree's ('') or,
  when it has none, as when the user deleted it, the index's or else
  HEAD's. False when there is none at all. }
function ModulesNow(const ADir: string; out ABlob: string): boolean;
var
  Output, Err: string;
begin
  ABlob := '';
  if FileExists(IncludeTrailingPathDelimiter(ADir) + '.gitmodules') then
    Exit(True);
  Result := RunGitIn(ADir, ['rev-parse', '--verify', '-q', ':.gitmodules'], Output, Err) or
    RunGitIn(ADir, ['rev-parse', '--verify', '-q', 'HEAD:.gitmodules'], Output, Err);
  if Result then
    ABlob := Trim(Output);
end;

{ Whether git has a .gitmodules to go by in ADir (ModulesNow). }
function HasModules(const ADir: string): boolean;
var
  Blob: string;
begin
  Result := ModulesNow(ADir, Blob);
end;

{ The name .gitmodules of ADir (ModulesNow), or ABlob, gives the
  submodule at APath ('' for none) and its URL; False when .gitmodules is there and cannot be read,
  not the same as naming none. Read whole, as git config with a pattern
  ends with 1 both for none found and for a file it cannot read. }
function ReadModule(const ADir, APath: string; out AName, AUrl: string;
  const ABlob: string = ''): boolean;
var
  Output, Err, Entry, Key, Blob: string;
  Nl: integer;
  Entries: TStringArray;
begin
  AName := '';
  AUrl := '';
  Blob := ABlob;
  if (Blob = '') and not ModulesNow(ADir, Blob) then
    Exit(True);
  if Blob <> '' then
    Result := RunGitIn(ADir, ['config', '-z', '--blob', Blob, '--list'], Output, Err)
  else
    Result := RunGitIn(ADir, ['config', '-z', '-f', '.gitmodules', '--list'], Output, Err);
  if not Result then
    Exit;
  Entries := Output.Split([#0]);
  for Entry in Entries do
  begin
    Nl := Pos(#10, Entry);
    Key := Copy(Entry, 1, Nl - 1);
    if (Nl > 0) and (Copy(Key, 1, Length('submodule.')) = 'submodule.') and
      (Copy(Key, Length(Key) - Length('.path') + 1, MaxInt) = '.path') and
      (Copy(Entry, Nl + 1, MaxInt) = APath) then
    begin
      AName := Copy(Key, Length('submodule.') + 1, Length(Key) - Length('submodule.') -
        Length('.path'));
      Break;
    end;
  end;
  if AName = '' then
    Exit;
  for Entry in Entries do
    if Copy(Entry, 1, Length('submodule.' + AName + '.url' + #10)) =
      'submodule.' + AName + '.url' + #10 then
      AUrl := Trim(Copy(Entry, Length('submodule.' + AName + '.url' + #10) + 1, MaxInt));
end;

{ All that the .gitmodules of ADir (ModulesNow), or ABlob, says of the submodule at
  APath: the settings of each name that has the path; '' for none. False
  when it cannot be read. }
function ReadMapping(const ADir, APath, ABlob: string; out AMapping: string): boolean;
var
  Output, Err, Entry, Key, Name, Blob: string;
  Entries, Names: TStringArray;
begin
  AMapping := '';
  Blob := ABlob;
  if (Blob = '') and not ModulesNow(ADir, Blob) then
    Exit(True);
  if Blob <> '' then
    Result := RunGitIn(ADir, ['config', '-z', '--blob', Blob, '--list'], Output, Err)
  else
    Result := RunGitIn(ADir, ['config', '-z', '-f', '.gitmodules', '--list'], Output, Err);
  if not Result then
    Exit;
  Names := nil;
  Entries := Output.Split([#0]);
  for Entry in Entries do
  begin
    Key := Copy(Entry, 1, Pos(#10, Entry) - 1);
    if (Copy(Key, 1, Length('submodule.')) = 'submodule.') and
      (Copy(Key, Length(Key) - Length('.path') + 1, MaxInt) = '.path') and
      (Copy(Entry, Length(Key) + 2, MaxInt) = APath) then
      Names := Concat(Names, [Copy(Key, 1, Length(Key) - Length('path'))]);
  end;
  for Entry in Entries do
    for Name in Names do
      if Copy(Entry, 1, Length(Name)) = Name then
      begin
        AMapping := AMapping + Entry + #0;
        Break;
      end;
end;

{ Whether the work tree's .gitmodules, which git goes by for a submodule
  not set up yet, says of the one at APath what that of the commit
  checked out in ADir does; False with AError. An edit since, or one the
  pull put back, may name another server, which no pull was asked to
  go to. }
function MappingOfCommit(const ADir, APath: string; out AError: string): boolean;
var
  Output, Err, Blob, Committed, Now: string;
begin
  AError := '';
  Committed := '';
  if RunGitIn(ADir, ['rev-parse', '--verify', '-q', 'HEAD:.gitmodules'], Output, Err) then
    Blob := Trim(Output)
  else
    Blob := '';
  if (Blob <> '') and not ReadMapping(ADir, APath, Blob, Committed) or
    not ReadMapping(ADir, APath, '', Now) then
    AError := SubmodulesUnread
  else if Now <> Committed then
    AError := Format(SubmoduleRemapped, [APath]);
  Result := AError = '';
end;

{ The name the .gitmodules git goes by now gives the submodule at APath,
  '' for none, and that file in ABlob (ModulesNow). False when it cannot
  be read. }
function ModuleNow(const ADir, APath: string; out AName, ABlob: string): boolean;
var
  Url: string;
begin
  AName := '';
  Result := not ModulesNow(ADir, ABlob) or ReadModule(ADir, APath, AName, Url, ABlob);
end;

{ The update setting of the submodule AName as the config has it, else
  the .gitmodules ABlob ('' for the work tree's); '' for none. }
function UpdateSetting(const ADir, AName, ABlob: string): string;
var
  Output, Err, Key: string;
begin
  Result := '';
  Key := 'submodule.' + AName + '.update';
  if RunGitIn(ADir, ['config', '--get', Key], Output, Err) or
    (ABlob = '') and RunGitIn(ADir, ['config', '-f', '.gitmodules', '--get', Key], Output, Err) or
    (ABlob <> '') and RunGitIn(ADir, ['config', '--blob', ABlob, '--get', Key], Output, Err) then
    Result := Trim(Output);
end;

{ SubmoduleIdentity, False when .gitmodules cannot be read. }
function ReadIdentity(const ADir, APath: string; out AIdentity: string): boolean;
var
  Name, Url: string;
begin
  Result := ReadModule(ADir, APath, Name, Url);
  if Result and (Name <> '') then
    AIdentity := Name + #9 + Url
  else
    AIdentity := '';
end;

{ Who the submodule APath is in the .gitmodules of the commit checked out
  in ADir, '' for none. }
function CommittedIdentity(const ADir, APath: string): string;
var
  Name, Url: string;
begin
  Result := '';
  if ReadModule(ADir, APath, Name, Url, 'HEAD:.gitmodules') and (Name <> '') then
    Result := Name + #9 + Url;
end;

function SubmoduleIdentity(const ADir, APath: string): string;
begin
  ReadIdentity(ADir, APath, Result);
end;

{ Whether git takes the submodule APath, named AName, of the repository
  at ADir for active: its submodule.<name>.active, else whether a pattern
  of submodule.active takes its path in, else active (git asks whether
  it has a URL then, which a submodule not yet initialized lacks, and
  --init gives it one). }
function IsActive(const ADir, APath, AName: string): boolean;
var
  Output, Err, Field: string;
  Patterns, Args: TStringArray;
  Fields: TStringList;
begin
  if RunGitIn(ADir, ['config', '--type=bool', '--get', 'submodule.' + AName + '.active'],
    Output, Err) then
    Exit(Trim(Output) <> 'false');
  if not RunGitIn(ADir, ['config', '-z', '--get-all', 'submodule.active'], Output, Err) then
    Exit(True);
  Patterns := Output.Split([#0], TStringSplitOptions.ExcludeEmpty);
  if Length(Patterns) = 0 then
    Exit(True);
  { The patterns are pathspecs, which ls-files matches as git does. }
  Args := ['ls-files', '-z', '--'];
  if not RunGitIn(ADir, Concat(Args, Patterns), Output, Err) then
    Exit(True);
  Result := False;
  Fields := TStringList.Create;
  try
    SplitNul(Output, Fields);
    for Field in Fields do
      if Field = APath then
        Exit(True);
  finally
    Fields.Free;
  end;
end;

function UpdateLeftOff(const ADir, APath: string; AInactive: boolean): boolean;
var
  Name, Blob: string;
begin
  Result := ModuleNow(ADir, APath, Name, Blob) and (Name <> '') and
    (AInactive and not IsActive(ADir, APath, Name) or
    (UpdateSetting(ADir, Name, Blob) = 'none'));
end;

function UpdateLeftOffAt(const ADir, APath, ATarget: string; out ALeftOff: boolean): boolean;
var
  Mode: string;
begin
  Result := UpdateModeAt(ADir, APath, ATarget, Mode);
  ALeftOff := Mode = 'none';
end;

{ UpdateModeAt with no checkout to come. }
function UpdateModeNow(const ADir, APath: string; out AMode: string): boolean;
var
  Name, Blob: string;
begin
  AMode := '';
  Result := ModuleNow(ADir, APath, Name, Blob);
  if Result and (Name <> '') then
    AMode := UpdateSetting(ADir, Name, Blob);
end;

function UpdateModeAt(const ADir, APath, ATarget: string; out AMode: string): boolean;
var
  Output, Err, Head, Target, Name, Url: string;
begin
  AMode := '';
  if ATarget = '' then
    Exit(UpdateModeNow(ADir, APath, AMode));
  { The .gitmodules of each, '' for none. }
  if RunGitIn(ADir, ['rev-parse', '--verify', '-q', 'HEAD:.gitmodules'], Output, Err) then
    Head := Trim(Output)
  else
    Head := '';
  if RunGitIn(ADir, ['rev-parse', '--verify', '-q', ATarget + ':.gitmodules'], Output, Err) then
    Target := Trim(Output)
  else
    Target := '';
  if Head = Target then
    Exit(UpdateModeNow(ADir, APath, AMode));
  { Changes of the work tree's or the index's own stop the checkout or
    are kept by it: which is not told here. }
  if not RunGitIn(ADir, ['diff-index', '--quiet', 'HEAD', '--', '.gitmodules'], Output, Err) then
    Exit(False);
  { Without a .gitmodules the commit names no submodule, and git moves
    no gitlink without a name: it stops at it. }
  if Target = '' then
  begin
    AMode := 'none';
    Exit(True);
  end;
  if not ReadModule(ADir, APath, Name, Url, Target) then
    Exit(False);
  if Name = '' then
  begin
    AMode := 'none';
    Exit(True);
  end;
  AMode := UpdateSetting(ADir, Name, Target);
  Result := True;
end;

{ Only a submodule that another commit is recorded for after the pull, or
  that it added, is to be updated, so with the same gitlinks before and
  after there is nothing to do, nor to read. }
procedure AddPath(var AList: string; const APath: string); forward;

function TGittanRepo.Pull(AMode: TGittanPullMode; out ADiverged: boolean;
  const ACheckout: string): boolean;
var
  AtRecorded, Hashes, Known, Recorded, KnownAfter, RecordedAfter, InHead, HeadHashes: TStringList;
  Items: TSubmoduleStatuses;
  HadModules, HasSubmodules, LinksRead, HeadRead, Clashed: boolean;
  Err, Why, Was: string;

  { Those the pull recorded another commit for, checked out where they were
    before it, which another program has put back in the index since: that
    is left as it is, and told of. The index is as before the pull there,
    so nothing else shows it. }
  procedure NotePutBack;
  var
    Now, NowHashes: TStringList;
    i, h, n, k: integer;
  begin
    Now := TStringList.Create;
    NowHashes := TStringList.Create;
    try
      Now.CaseSensitive := True;
      if not HeadRead or not HeadGitlinks(FRoot, Now, NowHashes) then
        Exit;
      for i := 0 to AtRecorded.Count - 1 do
      begin
        h := InHead.IndexOf(AtRecorded[i]);
        n := Now.IndexOf(AtRecorded[i]);
        k := KnownAfter.IndexOf(AtRecorded[i]);
        if (h >= 0) and (n >= 0) and (k >= 0) and (NowHashes[n] <> HeadHashes[h]) and
          (RecordedAfter[k] = Hashes[i]) and (NowHashes[n] <> Hashes[i]) and
          (Pos(#0 + AtRecorded[i] + #0, #0 + FSubmodulesStale + #0) = 0) then
          AddPath(FSubmodulesStale, AtRecorded[i]);
      end;
    finally
      NowHashes.Free;
      Now.Free;
    end;
  end;

begin
  ADiverged := False;
  FSubmoduleError := '';
  FSubmodulePending := '';
  FSubmodulesSkipped := '';
  FSubmodulesStale := '';
  FSubmodulesNotRedone := '';
  Err := '';
  AtRecorded := TStringList.Create;
  Hashes := TStringList.Create;
  Known := TStringList.Create;
  Recorded := TStringList.Create;
  KnownAfter := TStringList.Create;
  RecordedAfter := TStringList.Create;
  InHead := TStringList.Create;
  HeadHashes := TStringList.Create;
  try
    AtRecorded.CaseSensitive := True;
    Known.CaseSensitive := True;
    KnownAfter.CaseSensitive := True;
    InHead.CaseSensitive := True;
    { Also with the file deleted in the work tree alone: git goes by the
      index's then, and the pull moves the submodules all the same. }
    HadModules := HasModules(FRoot);
    LinksRead := HadModules and IndexGitlinks(FRoot, Known, Recorded);
    HasSubmodules := HadModules and ReadSubmodules(FRoot, Items, Known, Err);
    if HasSubmodules then
      TakeAtRecorded(Items, AtRecorded, Hashes);
    HeadRead := HasSubmodules and HeadGitlinks(FRoot, InHead, HeadHashes);
    { Right before it: what was read above may have taken long. }
    Was := CheckedOut;
    if (ACheckout <> '') and (Was <> ACheckout) then
    begin
      FError := 'Not pulled: another branch is checked out than the one the pull was asked for.';
      Exit(False);
    end;
    { With no branch the commit is told, which a pull changes. }
    if Copy(Was, 1, 1) <> #1 then
      FPullOf := Was;
    Result := PullOnly(AMode, ADiverged, Clashed);
    if (Result or Clashed) and (HadModules or HasModules(FRoot)) and SwitchedSince then
    begin
      FSubmoduleError := SubmodulesOther;
      Exit;
    end;
    if not (Result or Clashed) or not HasModules(FRoot) then
      Exit;
    if LinksRead and IndexGitlinks(FRoot, KnownAfter, RecordedAfter) and
      KnownAfter.Equals(Known) and RecordedAfter.Equals(Recorded) then
    begin
      NotePutBack;
      Exit;
    end;
    { Without the state before, every submodule not initialized would
      pass for one the pull added, and one the user moved for one it
      moved: none is touched, and the user told. }
    if HadModules and not HasSubmodules then
    begin
      FSubmoduleError := 'The submodules were not updated, as what was checked out before ' +
        'the pull is not known: ' + Err;
      Exit;
    end;
    { The commits are in, and the work tree is the user's to put right
      first: what is to be done is only noted, as the next pull finds
      nothing new. }
    if Clashed then
    begin
      Why := FError;
      FollowSubmodules('', AtRecorded, Hashes, Known, 0, True);
      FError := Why;
      if FSubmodulePending <> '' then
        FSubmoduleError := SubmodulesWait;
      Exit;
    end;
    if not FollowSubmodules('', AtRecorded, Hashes, Known, 0) then
    begin
      Err := FError;
      if Err = '' then
        Err := 'git submodule update failed.';
      FSubmoduleError := Err;
    end;
    NotePutBack;
  finally
    FPullOf := '';
    HeadHashes.Free;
    InHead.Free;
    RecordedAfter.Free;
    KnownAfter.Free;
    Recorded.Free;
    Known.Free;
    Hashes.Free;
    AtRecorded.Free;
  end;
end;

const
  { As deep as anyone nests them, and an end should one ever hold itself. }
  MaxSubmoduleDepth = 16;

{ A submodule still checked out at the commit it was at before (the
  same hash: not moved by the user meanwhile) and marked "+" now, so
  another is recorded, is updated alone, without --recursive, which
  would check the ones in it out at their recorded commits too, a local
  commit in one of them or one left uninitialized: what each of those
  held before its parent moved is read first, and they are taken as the
  parent was. One the pull added comes with all of its own, unless the
  user checked it out meanwhile (UpdateAdded). --literal-pathspecs: a path "a*" is no
  pattern that takes "abc" along. With ANoteOnly nothing is updated and
  what would have been is noted to be done. }
function JoinRel(const ARel, APath: string): string; forward;
function FormerHead(const ADir, AName: string; out AHead: string; out ALive: boolean): boolean;
  forward;

function TGittanRepo.FollowSubmodules(const ARel: string; AAtRecorded, AHashes,
  AKnown: TStrings; ADepth: integer; ANoteOnly: boolean): boolean;
var
  Moved, MovedHashes, Targets, Added, AddedHashes, KnownAfter: TStringList;
  Items: TSubmoduleStatuses;
  Item: TSubmoduleStatus;
  Dir, Recorded, Err, Name, Url, Former: string;
  Live: boolean;
  i, k: integer;
  InHead, HeadHashes: TStringList;
  HeadRead, AllRead: boolean;

  function HeadTarget(const APath: string): string;
  var
    n: integer;
  begin
    Result := '';
    n := InHead.IndexOf(APath);
    if HeadRead and (n >= 0) then
      Result := HeadHashes[n];
  end;

begin
  Result := True;
  if ADepth > MaxSubmoduleDepth then
    Exit;
  Dir := SubmoduleDir(ARel);
  Moved := TStringList.Create;
  MovedHashes := TStringList.Create;
  Targets := TStringList.Create;
  Added := TStringList.Create;
  AddedHashes := TStringList.Create;
  KnownAfter := TStringList.Create;
  InHead := TStringList.Create;
  HeadHashes := TStringList.Create;
  try
    InHead.CaseSensitive := True;
    HeadRead := HeadGitlinks(Dir, InHead, HeadHashes);
    AllRead := ReadSubmodules(Dir, Items, KnownAfter, Err) and HeadRead;
    { What was read is another branch's when one was checked out by now:
      none of it is the pull's. }
    if (ARel = '') and SwitchedSince then
    begin
      FError := SubmodulesOther;
      Exit(False);
    end;
    if not AllRead then
    begin
      if Err = '' then
        Err := SubmodulesUnread;
      { Not the same as none to update. What is to be done is known from
        the gitlinks, if they could be read, and whether it still is, is
        asked when it is tried again. The commit each is to go to is the
        one the commit checked out records, as when the status is read:
        the index may have another by now, which no pull brought. Without
        those nothing is noted, as nothing is known to be the pull's. }
      FError := Err;
      for i := 0 to KnownAfter.Count - 1 do
      begin
        k := AAtRecorded.IndexOf(KnownAfter[i]);
        Recorded := HeadTarget(KnownAfter[i]);
        if Recorded = '' then
          Continue;
        if AKnown.IndexOf(KnownAfter[i]) < 0 then
          AddPending('A', ARel, KnownAfter[i], '', Recorded)
        else if (k >= 0) and (AHashes[k] <> Recorded) then
          AddPending('M', ARel, KnownAfter[i], AHashes[k], Recorded);
      end;
      Exit(False);
    end;
    for Item in Items do
      { One the pull added: not a gitlink before it. Whatever its mark:
        another program may have checked it out meanwhile, and
        UpdateAdded finishes it, or tells of it when it is elsewhere. One
        the commit has none of, staged by a hook, is not the pull's. }
      if (AKnown.IndexOf(Item.Path) < 0) and (Item.Mark <> 'U') and
        (HeadTarget(Item.Path) = '') then
        AddPath(FSubmodulesStale, JoinRel(ARel, Item.Path))
      else if (AKnown.IndexOf(Item.Path) < 0) and (Item.Mark <> 'U') then
      begin
        Added.Add(Item.Path);
        { What the commit checked out records, as for one moved: not the
          index's, which another may have changed before the status. }
        AddedHashes.Add(HeadTarget(Item.Path));
      end
      else if Item.Mark = '+' then
      begin
        k := AAtRecorded.IndexOf(Item.Path);
        if (k >= 0) and (Item.Hash = AHashes[k]) and (HeadTarget(Item.Path) <> '') then
        begin
          Moved.Add(Item.Path);
          MovedHashes.Add(Item.Hash);
          { What the commit checked out records, read before the status:
            not what the index has, which another may have given another
            since, before or while the ones before it are updated. }
          Targets.Add(HeadTarget(Item.Path));
        end
        { At what was recorded before the pull, and the pull recorded
          another, but the user moved it meanwhile: left as it is, and
          told of, as UpdateMoved tells of one moved after this. }
        else if (k >= 0) and (HeadTarget(Item.Path) <> AHashes[k]) then
          AddPath(FSubmodulesStale, JoinRel(ARel, Item.Path));
      end;
    { One the pull gave another path, moved by the user at the old one, where
      it is still checked out: left as it is there. }
    for i := Added.Count - 1 downto 0 do
      if not FileExists(IncludeTrailingPathDelimiter(SubmoduleDir(JoinRel(ARel, Added[i]))) +
        '.git') and ReadModule(Dir, Added[i], Name, Url, 'HEAD:.gitmodules') and
        FormerHead(Dir, Name, Former, Live) and Live and (Former <> '') and
        (Former <> AddedHashes[i]) and (AHashes.IndexOf(Former) < 0) then
      begin
        AddPath(FSubmodulesStale, JoinRel(ARel, Added[i]));
        Added.Delete(i);
        AddedHashes.Delete(i);
      end;
    Result := not ANoteOnly;
    { After a failure the rest is only noted. }
    for i := 0 to Added.Count - 1 do
      if Result then
        Result := UpdateAdded(ARel, Added[i], AddedHashes[i], ADepth)
      else
        AddPending('A', ARel, Added[i], '', AddedHashes[i]);
    for i := 0 to Moved.Count - 1 do
      if Result then
        Result := UpdateMoved(ARel, Moved[i], MovedHashes[i], Targets[i], ADepth)
      else
        AddPending('M', ARel, Moved[i], MovedHashes[i], Targets[i]);
  finally
    HeadHashes.Free;
    InHead.Free;
    KnownAfter.Free;
    AddedHashes.Free;
    Added.Free;
    Targets.Free;
    MovedHashes.Free;
    Moved.Free;
  end;
end;

const
  { The fields of one entry of SubmodulePending. }
  PendingFields = 6;

{ One thing left to do, in the submodule ARel ('' for the repository):
  kind, ARel, path, commit, the commit recorded and who the submodule is
  (SubmoduleIdentity, as ARel's .gitmodules has it now; as the commit
  checked out there has it for 'A', which is the pull's to add and not an
  edit's, and where the file cannot be read, as in conflict), each ended by
  #0, which no path has. 'A' is one the pull added, to be checked out with
  all in it, 'M' one it moved, still to be taken from AHash to ATarget,
  'C' one checked out at ATarget whose update failed after that, as by a
  hook, which a new try does not run again and tells of:
  once another commit is recorded (the user switched branch) the entry is
  of a checkout that is gone (ResumeSubmodules). }
procedure TGittanRepo.AddPending(AKind: char; const ARel, APath, AHash, ATarget: string);
var
  Identity: string;
begin
  if (AKind = 'A') or not ReadIdentity(SubmoduleDir(ARel), APath, Identity) then
    Identity := CommittedIdentity(SubmoduleDir(ARel), APath);
  AddPendingAs(AKind, ARel, APath, AHash, ATarget, Identity);
end;

{ AddPending with who the submodule was when it was first noted. }
procedure TGittanRepo.AddPendingAs(AKind: char; const ARel, APath, AHash, ATarget,
  AIdentity: string);
begin
  FSubmodulePending := FSubmodulePending + AKind + #0 + ARel + #0 + APath + #0 + AHash + #0 +
    ATarget + #0 + AIdentity + #0;
end;

{ APath of the submodule ARel, from the root. }
function JoinRel(const ARel, APath: string): string;
begin
  if ARel = '' then
    Result := APath
  else
    Result := ARel + '/' + APath;
end;

function PendingSubmodules(const ASubmodulePending: string): string;
var
  Fields: TStringList;
  i: integer;
begin
  Result := '';
  Fields := TStringList.Create;
  try
    SplitNul(ASubmodulePending, Fields);
    i := 0;
    while i + PendingFields <= Fields.Count do
    begin
      if Result <> '' then
        Result := Result + #0;
      Result := Result + JoinRel(Fields[i + 1], Fields[i + 2]);
      Inc(i, PendingFields);
    end;
  finally
    Fields.Free;
  end;
end;

{ The commit the commit checked out in ADir records for APath, '' for
  none; False when that cannot be read. }
function ReadCheckoutLink(const ADir, APath: string; out AHash: string): boolean;
var
  InHead, HeadHashes: TStringList;
  k: integer;
begin
  AHash := '';
  InHead := TStringList.Create;
  HeadHashes := TStringList.Create;
  try
    InHead.CaseSensitive := True;
    Result := HeadGitlinks(ADir, InHead, HeadHashes);
    if Result then
    begin
      k := InHead.IndexOf(APath);
      if k >= 0 then
        AHash := HeadHashes[k];
    end;
  finally
    HeadHashes.Free;
    InHead.Free;
  end;
end;

{ Whether the submodule APath of ARel, which a pull was to take to
  ATarget, has that commit now, and is still the one the pull was of: the
  same commit recorded, in the index and in the commit checked out, for
  the same submodule. What cannot be read is not done. }
function TGittanRepo.PendingDone(const ARel, APath, ATarget, AIdentity: string): boolean;
var
  Dir, Recorded, InHead, Identity: string;
  Left: boolean;
begin
  Dir := SubmoduleDir(ARel);
  Result := (ATarget <> '') and ReadRecorded(Dir, APath, Recorded) and (Recorded = ATarget) and
    ReadCheckoutLink(Dir, APath, InHead) and (InHead = ATarget) and
    ReadIdentity(Dir, APath, Identity) and (Identity = AIdentity) and
    LeftAlone(SubmoduleDir(JoinRel(ARel, APath)), ATarget, Left) and not Left;
end;

function TGittanRepo.PendingAfterUpdate(const APending, APaths: string): string;
var
  Fields: TStringList;
  Paths: TStringArray;
  Path, Done: string;
  i, k: integer;
  Inside: boolean;
begin
  Result := '';
  Paths := APaths.Split([#0], TStringSplitOptions.ExcludeEmpty);
  Fields := TStringList.Create;
  try
    SplitNul(APending, Fields);
    i := 0;
    while i + PendingFields <= Fields.Count do
    begin
      Path := JoinRel(Fields[i + 1], Fields[i + 2]);
      Inside := APaths = '';
      for Done in Paths do
        if (Path = Done) or (Copy(Path, 1, Length(Done) + 1) = Done + '/') then
          Inside := True;
      { That a hook failed is told of once Update is asked for what the pull
        left: an update of the user's does not run it again either. }
      if not Inside or (Fields[i] = 'C') or
        not PendingDone(Fields[i + 1], Fields[i + 2], Fields[i + 4], Fields[i + 5]) then
        for k := i to i + PendingFields - 1 do
          Result := Result + Fields[k] + #0;
      Inc(i, PendingFields);
    end;
  finally
    Fields.Free;
  end;
end;

function MergePending(const ANew, AOld: string): string;
var
  Fields, Seen: TStringList;
  Field: string;
  i, k: integer;
begin
  Result := ANew;
  if AOld = '' then
    Exit;
  Fields := TStringList.Create;
  Seen := TStringList.Create;
  try
    Seen.CaseSensitive := True;
    for Field in PendingSubmodules(ANew).Split([#0]) do
      Seen.Add(Field);
    SplitNul(AOld, Fields);
    i := 0;
    while i + PendingFields <= Fields.Count do
    begin
      if Seen.IndexOf(JoinRel(Fields[i + 1], Fields[i + 2])) < 0 then
        for k := i to i + PendingFields - 1 do
          Result := Result + Fields[k] + #0;
      Inc(i, PendingFields);
    end;
  finally
    Seen.Free;
    Fields.Free;
  end;
end;

function MergeLatePending(const AJobs, AThen, ANow: string): string;
var
  Fields, Old: TStringList;
  Since, Entry: string;
  i, k: integer;

  function EntryAt(AFields: TStringList; AAt: integer): string;
  var
    n: integer;
  begin
    Result := '';
    for n := AAt to AAt + PendingFields - 1 do
      Result := Result + AFields[n] + #0;
  end;

begin
  Since := '';
  Fields := TStringList.Create;
  Old := TStringList.Create;
  try
    SplitNul(ANow, Fields);
    SplitNul(AThen, Old);
    i := 0;
    while i + PendingFields <= Fields.Count do
    begin
      Entry := EntryAt(Fields, i);
      k := 0;
      while (k + PendingFields <= Old.Count) and (EntryAt(Old, k) <> Entry) do
        Inc(k, PendingFields);
      if k + PendingFields > Old.Count then
        Since := Since + Entry;
      Inc(i, PendingFields);
    end;
  finally
    Old.Free;
    Fields.Free;
  end;
  Result := MergePending(Since, MergePending(AJobs, ANow));
end;

function MergeDonePending(const AWas, ALeft, ANow: string): string;
var
  Was, Now, Left, Kept: string;
  Entry: string;

  { Takes the first entry off AList. }
  function Next(var AList: string; out AEntry: string): boolean;
  var
    i, n: integer;
  begin
    n := 0;
    i := 0;
    while (i < Length(AList)) and (n < PendingFields) do
    begin
      Inc(i);
      if AList[i] = #0 then
        Inc(n);
    end;
    Result := n = PendingFields;
    AEntry := Copy(AList, 1, i);
    Delete(AList, 1, i);
  end;

  function Has(AList: string; const AEntry: string): boolean;
  var
    E: string;
  begin
    while Next(AList, E) do
      if E = AEntry then
        Exit(True);
    Result := False;
  end;

begin
  Kept := '';
  Now := ANow;
  while Next(Now, Entry) do
    if not Has(AWas, Entry) then
      Kept := Kept + Entry;
  { One it was of that is there no more has been done since. }
  Was := '';
  Left := ALeft;
  while Next(Left, Entry) do
    if Has(ANow, Entry) or not Has(AWas, Entry) then
      Was := Was + Entry;
  Result := MergePending(Kept, Was);
end;

function TGittanRepo.SubmoduleDir(const ARel: string): string;
begin
  if ARel = '' then
    Result := FRoot
  else
    Result := FullPath(ARel);
end;

{ Adds APath, from the root, to AList, which has #0 between its paths. }
procedure AddPath(var AList: string; const APath: string);
begin
  if AList <> '' then
    AList := AList + #0;
  AList := AList + APath;
end;

{ After an update of the submodules AOnly of ARel (every one for nil)
  that went well: the ones git left alone as it is told to (LeftAlone),
  at any depth, into SubmodulesSkipped. They are no failure, as trying
  again would do the same, and they are not updated. ATarget is the
  commit AOnly's were to be taken to, '' for the one recorded now. False
  with FError when they, or what is checked out in one, cannot be read:
  whether one was left alone is not known then. }
function TGittanRepo.NoteSkipped(const ARel: string; AOnly: TStrings; ADepth: integer;
  const ATarget: string): boolean;
var
  Items: TSubmoduleStatuses;
  Item: TSubmoduleStatus;
  Known: TStringList;
  Dir, Rel, Target, Err: string;
  Left: boolean;
begin
  Result := True;
  Dir := SubmoduleDir(ARel);
  if (ADepth > MaxSubmoduleDepth) or
    not HasModules(Dir) then
    Exit;
  Known := TStringList.Create;
  try
    Known.CaseSensitive := True;
    if not ReadSubmodules(Dir, Items, Known, Err, AOnly) then
    begin
      FError := Err;
      Exit(False);
    end;
    for Item in Items do
    begin
      if (AOnly <> nil) and (AOnly.IndexOf(Item.Path) < 0) then
        Continue;
      Rel := JoinRel(ARel, Item.Path);
      Target := ATarget;
      if (Target = '') and (Item.Mark = '+') then
        if not ReadRecorded(Dir, Item.Path, Target) then
        begin
          FError := SubmodulesUnread;
          Result := False;
          Continue;
        end;
      Left := Item.Mark = '-';
      if (Item.Mark = '+') and not LeftAlone(SubmoduleDir(Rel), Target, Left) then
      begin
        FError := Format(SubmoduleHeadUnread, [Rel]);
        Result := False;
      end
      else if Left then
        AddPath(FSubmodulesSkipped, Rel)
      else if not (Item.Mark in ['U', '?']) and not NoteSkipped(Rel, nil, ADepth + 1) then
        Result := False;
    end;
  finally
    Known.Free;
  end;
end;

{ Makes AIndex, a temporary index with the gitlink of APath at ATarget
  and nothing else. An update run with it takes the submodule there,
  whatever the index of ADir is given after the look at it: git gets a
  path and reads the commit itself. False with FError. }
function TGittanRepo.PinGitlink(const ADir, APath, ATarget: string;
  out AIndex: string): boolean;
var
  Output, Err: string;
begin
  AIndex := TempFileName('gittan-gitlink-');
  Result := RunGitIn(ADir, ['update-index', '--add', '--cacheinfo', '160000,' + ATarget + ',' +
    APath], Output, Err, AIndex);
  if Result then
    Exit;
  SysUtils.DeleteFile(AIndex);
  FError := Trim(Err);
  if FError = '' then
    FError := SubmodulesUnread;
end;

{ The remote git takes for that of ADir: the one its branch has, else the
  only one, else origin. }
function DefaultRemote(const ADir: string): string;
var
  Output, Err, Named: string;
begin
  Result := '';
  if HeadBranchIn(ADir, Named) and RunGitIn(ADir, ['config', 'branch.' + Trim(Named) +
    '.remote'], Output, Err) then
    Result := Trim(Output);
  if (Result = '') and RunGitIn(ADir, ['remote'], Output, Err) and
    (Pos(#10, Trim(Output)) = 0) then
    Result := Trim(Output);
  if Result = '' then
    Result := 'origin';
end;

function ResolveSubmoduleUrl(const ASuperUrl, AUrl: string): string;
var
  Base, Rel, Sep: string;
  Local: boolean;
  Cut: integer;

  function IsSlash(C: char): boolean;
  begin
    Result := (C = '/') {$IFDEF WINDOWS}or (C = '\'){$ENDIF};
  end;

begin
  if (Copy(AUrl, 1, 2) <> './') and (Copy(AUrl, 1, 3) <> '../') then
    Exit(AUrl);
  Base := ASuperUrl;
  { One, as git does: of two the other ends an empty part. }
  if (Base <> '') and IsSlash(Base[Length(Base)]) then
    Delete(Base, Length(Base), 1);
  { A folder named from here: a colon before any slash is a host's. }
  Cut := Pos('/', Base);
  Local := not IsAbsolutePath(Base) and ((Pos(':', Base) = 0) or
    (Cut > 0) and (Cut < Pos(':', Base)));
  if Local and (Copy(Base, 1, 2) <> './') and (Copy(Base, 1, 3) <> '../') then
    Base := './' + Base;
  Rel := AUrl;
  Sep := '/';
  repeat
    if Copy(Rel, 1, 2) = './' then
      Delete(Rel, 1, 2)
    else if Copy(Rel, 1, 3) = '../' then
    begin
      Delete(Rel, 1, 3);
      { The last part goes, after a slash or, with none left, after the
        colon of an scp-like address (host:repo). }
      Cut := Length(Base);
      while (Cut > 0) and not IsSlash(Base[Cut]) do
        Dec(Cut);
      if Cut = 0 then
      begin
        Cut := RPos(':', Base);
        if Cut = 0 then
          Exit('');
        Sep := ':';
      end;
      SetLength(Base, Cut - 1);
    end
    else
      Break;
  until False;
  Result := Base + Sep + Rel;
  if IsSlash(Result[Length(Result)]) then
    SetLength(Result, Length(Result) - 1);
  if Copy(Result, 1, 2) = './' then
    Delete(Result, 1, 2);
end;

{ The URL git takes the submodule AName of ADir from: the config's, else
  AUrl, .gitmodules' one, a relative one from the remote of ADir. '' for
  one that cannot be used. ASet is whether it is the config's. }
function SubmoduleUrl(const ADir, AName, AUrl: string; out ASet: boolean): string;
var
  Output, Err, Base: string;
  C: char;
begin
  ASet := RunGitIn(ADir, ['config', '--get', 'submodule.' + AName + '.url'], Output, Err);
  if ASet then
    Exit(Trim(Output));
  Result := AUrl;
  if (Copy(Result, 1, 2) = './') or (Copy(Result, 1, 3) = '../') then
  begin
    if RunGitIn(ADir, ['config', '--get', 'remote.' + DefaultRemote(ADir) + '.url'],
      Output, Err) then
      Base := Trim(Output)
    else
      Base := ExcludeTrailingPathDelimiter(ADir);
    Result := ResolveSubmoduleUrl(Base, Result);
  end;
  { One that starts with a dash would be an option to git. }
  if (Result <> '') and (Result[1] = '-') then
    Exit('');
  for C in Result do
    if C < ' ' then
      Exit('');
end;

{ AUrl as git clone writes it down for the remote of a clone it makes in
  ADir: a folder in full, any other as it is. }
function RemoteOfClone(const ADir, AUrl: string): string;
var
  Colon, Slash: integer;
begin
  Result := AUrl;
  Colon := Pos(':', AUrl);
  Slash := Pos('/', AUrl);
  if not IsAbsolutePath(AUrl) then
  begin
    if (AUrl = '') or (Colon > 0) and ((Slash = 0) or (Colon < Slash)) then
      Exit;
    Result := IncludeTrailingPathDelimiter(ADir) + AUrl;
  end;
  Result := StringReplace(ExcludeTrailingPathDelimiter(ExpandFileName(Result)), PathDelim,
    '/', [rfReplaceAll]);
end;

{ What `git submodule init` would put in the config of ADir for the
  submodule AName, but from the .gitmodules ABlob, which gives it AUrl,
  and not the work tree's, which may be edited between a look at it and
  git's own: its update setting and its URL, name and value in turn; none
  when a URL is there already, the user's. False when AUrl cannot be
  used. }
function SetUpSettings(const ADir, AName, AUrl, ABlob: string;
  out ASettings: TStringArray): boolean;
var
  Output, Err, Key, Url, Mode: string;
  IsSet: boolean;
begin
  ASettings := nil;
  Key := 'submodule.' + AName;
  Url := SubmoduleUrl(ADir, AName, AUrl, IsSet);
  if IsSet then
    Exit(True);
  if Url = '' then
    Exit(False);
  { A !command of a .gitmodules git runs for nobody. }
  Mode := UpdateSetting(ADir, AName, ABlob);
  if ((Mode = 'checkout') or (Mode = 'merge') or (Mode = 'rebase') or (Mode = 'none')) and
    not RunGitIn(ADir, ['config', '--get', Key + '.update'], Output, Err) then
    ASettings := [Key + '.update', Mode];
  ASettings := Concat(ASettings, [Key + '.url', Url]);
  Result := True;
end;

{ Puts AChanges, key and value in turn, into the config file of ADir as
  long as AGuard is AWas, '' for not set, in all of the config or with
  ALocal in that file. Another value is the user's, set since, and all
  stays as it is, which is no failure. Of the other keys one that is set
  stays too. All goes in at once or none does. What is to be written is
  made ready first; under the lock git's own writers take, the file is
  only compared with what that was made from, and made over when it has
  changed, so none comes in between, and the lock is the new file, put in
  the old one's place as git does it: it is there for a moment, and
  nothing is left to take away. False, with the reason in AError, when it
  cannot be written. }
function ChangeConfig(const ADir: string; const AChanges: TStringArray;
  const AGuard, AWas: string; ALocal: boolean; out AError: string): boolean;
var
  Output, Target, Lock, Temp: string;
  Text, Changed: RawByteString;
  Scope: TStringArray;
  Held: THandle;
  Mode, Tries, i: integer;
  Found: boolean;
  {$IFNDEF WINDOWS}
  Info: Stat;
  {$ENDIF}
begin
  AError := '';
  Result := ConfigFileOf(ADir, Target, AError);
  if not Result then
    Exit;
  Scope := ['config'];
  if ALocal then
    Scope := ['config', '--local'];
  { Beside the file a link leads to, as git has it. }
  Target := ThroughLinks(Target);
  Lock := Target + '.lock';
  Temp := TempFileName('gittan-config-');
  try
    try
      for Tries := 1 to 10 do
      begin
        Text := ReadFileBytes(Target);
        if not WriteFileReplacing(Temp, Text, &600) then
        begin
          AError := 'Cannot write ' + Temp + '.';
          Exit(False);
        end;
        i := 0;
        while i < High(AChanges) do
        begin
          if (AChanges[i] = AGuard) or
            not RunGitIn(ADir, Concat(Scope, ['--get', AChanges[i]]), Output, AError) then
            if not RunGitIn(ADir, ['config', '-f', Temp, AChanges[i], AChanges[i + 1]], Output,
              AError) then
              Exit(False);
          Inc(i, 2);
        end;
        Changed := ReadFileBytes(Temp);
        { Last: it may be set in a file the config includes, which the lock
          is not for and the look under it does not see. }
        Found := RunGitIn(ADir, Concat(Scope, ['--get', AGuard]), Output, AError);
        AError := '';
        if (Found <> (AWas <> '')) or Found and (Trim(Output) <> AWas) then
          Exit(True);
        if not MakeLockFile(Lock, Held) then
        begin
          AError := 'Unable to create ''' + Lock + ''': another git process seems to be writing ' +
            'the config of this repository.';
          Exit(False);
        end;
        try
          Result := ReadFileBytes(Target) = Text;
          if Result then
          begin
            Mode := &644;
            {$IFNDEF WINDOWS}
            if FpStat(Target, Info) = 0 then
              Mode := Info.st_mode and &777;
            FpChmod(Lock, Mode);
            {$ENDIF}
            Result := (FileWrite(Held, Changed[1], Length(Changed)) = Length(Changed)) and
              FileFlush(Held);
            FileClose(Held);
            Held := THandle(-1);
            Result := Result and MoveReplacing(Lock, Target);
            if not Result then
            begin
              AError := 'Cannot write ' + Target + '.';
              SysUtils.DeleteFile(Lock);
            end;
            Exit;
          end;
        finally
          if Held <> THandle(-1) then
          begin
            FileClose(Held);
            SysUtils.DeleteFile(Lock);
          end;
        end;
      end;
      AError := Target + ' is being changed all the time.';
      Result := False;
    except
      on E: Exception do
      begin
        AError := E.Message;
        Result := False;
      end;
    end;
  finally
    SysUtils.DeleteFile(Temp);
  end;
end;

{ Puts ASettings of SetUpSettings into the config of ADir: a URL that has
  come there since is the user's, and all stays as it is, so does an
  update setting. False, with the reason in AError, when it cannot be
  written. }
function WriteSetUp(const ADir: string; const ASettings: TStringArray;
  out AError: string): boolean;
begin
  AError := '';
  { The URL is the last. }
  Result := (ASettings = nil) or
    ChangeConfig(ADir, ASettings, ASettings[High(ASettings) - 1], '', False, AError);
end;

{ Whether the submodule at ASub has the commit ATarget, fetched when it
  has not, as git submodule update fetches it: from its remote, and then
  the commit itself, by the submodule's own config (core.sshCommand).
  From the URL AFrom instead, unless it is empty, with no word of it in
  the config. False with FError. }
function TGittanRepo.FetchTarget(const ASub, ATarget: string; const AFrom: string): boolean;
var
  Output, Err, From: string;

  function Has: boolean;
  begin
    Result := RunGitIn(ASub, ['cat-file', '-e', ATarget + '^{commit}'], Output, Err);
  end;

begin
  if Has then
    Exit(True);
  From := AFrom;
  if From = '' then
  begin
    From := DefaultRemote(ASub);
    RunRemote(['-C', ASub, 'fetch', '--progress'], True, '', ASub);
  end
  else
    RunRemote(['-C', ASub, 'fetch', '--progress', '--', From, '+refs/heads/*:refs/remotes/' +
      DefaultRemote(ASub) + '/*'], True, '', ASub);
  if Has then
    Exit(True);
  RunRemote(['-C', ASub, 'fetch', '--progress', '--', From, ATarget], True, '', ASub);
  Result := Has;
  if not Result and (FError = '') then
    FError := 'The commit ' + ATarget + ' could not be fetched into ' + ASub + '.';
end;

{ Takes the submodule APath of ARel, checked out at AHash, to the
  commit recorded now (ATarget alone, unless it is empty), and the ones
  in it as FollowSubmodules does. }
function TGittanRepo.UpdateMoved(const ARel, APath, AHash, ATarget: string;
  ADepth: integer): boolean;
var
  NestAt, NestHashes, NestKnown, NestRecorded, After, AfterRecorded: TStringList;
  Items: TSubmoduleStatuses;
  Dir, Sub, Target, Head, Before, Err, Why, Index, Name, Url: string;
  Args: TStringArray;
  Read, Listed, Left, IsSet: boolean;

  { It could not be told whether the user has moved it, for AError: tried
    again by Update. }
  function NotKnown(const AError: string): boolean;
  begin
    FError := AError;
    AddPending('M', ARel, APath, AHash, Target);
    Result := False;
  end;

begin
  NestAt := TStringList.Create;
  NestHashes := TStringList.Create;
  NestKnown := TStringList.Create;
  NestRecorded := TStringList.Create;
  After := TStringList.Create;
  AfterRecorded := TStringList.Create;
  try
    NestAt.CaseSensitive := True;
    NestKnown.CaseSensitive := True;
    Err := '';
    Dir := SubmoduleDir(ARel);
    Sub := SubmoduleDir(JoinRel(ARel, APath));
    Listed := IndexGitlinks(Sub, NestKnown, NestRecorded);
    { Without a .gitmodules it had none to keep at a commit, which is
      known, and not a state that could not be read: the first one it
      gets is new. }
    Read := Listed;
    if HasModules(Sub) then
    begin
      Read := ReadSubmodules(Sub, Items, NestKnown, Err);
      TakeAtRecorded(Items, NestAt, NestHashes);
    end;
    { Asked last: the ones before it may have taken long to fetch, and the
      user committed in this one, or recorded another commit, meanwhile. }
    if not ReadRecorded(Dir, APath, Target) and (ATarget <> '') then
    begin
      Target := ATarget;
      Exit(NotKnown(SubmodulesUnread));
    end;
    if (Target = '') or ((ATarget <> '') and (Target <> ATarget)) then
    begin
      AddPath(FSubmodulesStale, JoinRel(ARel, APath));
      Exit(True);
    end;
    if not PinGitlink(Dir, APath, Target, Index) then
    begin
      AddPending('M', ARel, APath, AHash, Target);
      Exit(False);
    end;
    try
      Head := HeadIn(Sub);
      if Head = '' then
        Exit(NotKnown(Format(SubmoduleHeadUnknown, [JoinRel(ARel, APath)])));
      if Head <> AHash then
      begin
        AddPath(FSubmodulesStale, JoinRel(ARel, APath));
        Exit(True);
      end;
      { The commit fetched first, on its own: a fetch may take long, and a
        commit the user made in it meanwhile is looked for once more
        right before the checkout, which then fetches nothing. }
      if UpdateLeftOff(Dir, APath) then
      begin
        AddPath(FSubmodulesSkipped, JoinRel(ARel, APath));
        Exit(True);
      end;
      if not FetchTarget(Sub, Target) then
      begin
        AddPending('M', ARel, APath, AHash, Target);
        Exit(False);
      end;
      { Another commit may be recorded for it by now, too. }
      Head := HeadIn(Sub);
      if Head = '' then
        Exit(NotKnown(Format(SubmoduleHeadUnknown, [JoinRel(ARel, APath)])));
      if not ReadRecorded(Dir, APath, Before) then
        Exit(NotKnown(SubmodulesUnread));
      if (Head <> AHash) or (Before <> Target) then
      begin
        AddPath(FSubmodulesStale, JoinRel(ARel, APath));
        Exit(True);
      end;
      { And the user may have told git to leave it alone, which --init
        would undo. }
      if UpdateLeftOff(Dir, APath) then
      begin
        AddPath(FSubmodulesSkipped, JoinRel(ARel, APath));
        Exit(True);
      end;
      { One set up already needs no --init, which would make it active again
        were that said after it was looked at. }
      Args := ['-C', Dir, '--literal-pathspecs', 'submodule', 'update'];
      IsSet := False;
      if ReadModule(Dir, APath, Name, Url) and (Name <> '') then
        SubmoduleUrl(Dir, Name, Url, IsSet);
      if not IsSet then
        Args := Concat(Args, ['--init']);
      Result := RunRemote(Concat(Args, ['--no-fetch', '--progress', '--', APath]), True, Index);
    finally
      SysUtils.DeleteFile(Index);
    end;
    if not Result then
    begin
      { A hook that fails after the checkout leaves it at the commit, where
        a new try finds nothing to do: that it is checked out and what
        failed is not done again is noted ('C'), and the ones in it are
        what is left. }
      Why := FError;
      if RunGitIn(Sub, ['rev-parse', '--verify', '-q', 'HEAD'], Head, Err) and
        (Trim(Head) = Target) then
      begin
        AddPending('C', ARel, APath, AHash, Target);
        if Read and HasModules(Sub) then
          FollowSubmodules(JoinRel(ARel, APath), NestAt, NestHashes, NestKnown, ADepth + 1,
            True);
      end
      else
        AddPending('M', ARel, APath, AHash, Target);
      FError := Why;
    end
    else if not LeftAlone(Sub, Target, Left) then
    begin
      { git says it went well, and a new try would find it moved. }
      FError := Format(SubmoduleHeadUnread, [JoinRel(ARel, APath)]);
      AddPending('C', ARel, APath, AHash, Target);
      Result := False;
    end
    else if Left then
      { Nothing in it moved either. }
      AddPath(FSubmodulesSkipped, JoinRel(ARel, APath))
    else if HasModules(Sub) then
      if Read then
        Result := FollowSubmodules(JoinRel(ARel, APath), NestAt, NestHashes, NestKnown,
          ADepth + 1)
      else if not (Listed and IndexGitlinks(Sub, After, AfterRecorded) and
        After.Equals(NestKnown) and AfterRecorded.Equals(NestRecorded)) then
      begin
        { Which of them were the user's elsewhere is not known: none is
          touched, now or later. }
        FError := 'The submodules in ' + JoinRel(ARel, APath) + ' were not updated, as what ' +
          'was checked out there before is not known: ' + Err;
        Result := False;
      end;
  finally
    AfterRecorded.Free;
    After.Free;
    NestRecorded.Free;
    NestKnown.Free;
    NestHashes.Free;
    NestAt.Free;
  end;
end;

{ The commit checked out in the repository that git keeps for the
  submodule AName of ADir, which one of that name at another path, or one
  there before, left: a clone at a new path takes it up as it is, HEAD and
  all. '' for none, or for one never checked out. ALive is whether it still
  has a work tree. False when it cannot be read. }
function FormerHead(const ADir, AName: string; out AHead: string; out ALive: boolean): boolean;
var
  Git, Tree, Err: string;
begin
  AHead := '';
  ALive := False;
  Result := AName <> '';
  if not Result then
    Exit(True);
  if not RunGitIn(ADir, ['rev-parse', '--git-path', 'modules/' + AName], Git, Err) then
    Exit(False);
  Git := TrimRight(Git);
  if not IsAbsolutePath(Git) then
    Git := IncludeTrailingPathDelimiter(ADir) + Git;
  if not FileExists(IncludeTrailingPathDelimiter(Git) + 'index') then
    Exit(True);
  { The work tree it is set to may be gone, and git then goes nowhere. }
  Result := RunGitIn(ADir, ['--git-dir=' + Git, '--work-tree=.', 'rev-parse', '--verify', '-q',
    'HEAD'], AHead, Err);
  AHead := Trim(AHead);
  if Result and RunGitIn(ADir, ['config', '--file', IncludeTrailingPathDelimiter(Git) + 'config',
    '--get', 'core.worktree'], Tree, Err) then
  begin
    Tree := TrimRight(Tree);
    if not IsAbsolutePath(Tree) then
      Tree := IncludeTrailingPathDelimiter(Git) + Tree;
    ALive := FileExists(IncludeTrailingPathDelimiter(ExpandFileName(Tree)) + '.git');
  end;
end;

{ Whether a commit in the history of the one checked out in ADir records
  AHash for a submodule: one it does not is the user's own. }
function EverRecorded(const ADir, AHash: string): boolean;
var
  Output, Err: string;
begin
  Result := RunGitIn(ADir, ['log', '-1', '--format=%H', '--find-object=' + AHash, 'HEAD'],
    Output, Err) and (Trim(Output) <> '');
end;

{ Whether the submodule at ADir was cloned and then not checked out, as
  when its remote lacks the recorded commit: it has no index. git says
  it is at another commit than the recorded one, its remote's. }
function NeverCheckedOut(const ADir: string): boolean;
var
  Output, Err: string;
begin
  Result := FileExists(IncludeTrailingPathDelimiter(ADir) + '.git') and
    RunGitIn(ADir, ['rev-parse', '--git-path', 'index'], Output, Err);
  if not Result then
    Exit;
  Output := Trim(Output);
  if not IsAbsolutePath(Output) then
    Output := IncludeTrailingPathDelimiter(ADir) + Output;
  Result := not FileExists(Output);
end;

{ Notes what is not checked out yet of the submodules AOnly of ARel
  (every one for nil), at any depth, each with the commit that the commit
  ARel is checked out at records for it: one whose checkout broke off
  below it is not looked through again when it is gone on with, where
  another may be recorded by then. One whose index has another commit
  for it, as a hook may have staged, is not the pull's and is only told
  of (SubmodulesStale). AOnly's with ATarget, which they were to be taken
  to. False when they cannot be read. }
function TGittanRepo.NoteUnfinished(const ARel: string; AOnly: TStrings;
  const ATarget: string; ADepth: integer): boolean;
var
  Known, InHead, HeadHashes: TStringList;
  Items: TSubmoduleStatuses;
  Item: TSubmoduleStatus;
  Dir, Rel, Err, Target, Recorded: string;
  k: integer;
begin
  Dir := SubmoduleDir(ARel);
  if (ADepth > MaxSubmoduleDepth) or
    not HasModules(Dir) then
    Exit(True);
  Known := TStringList.Create;
  InHead := TStringList.Create;
  HeadHashes := TStringList.Create;
  try
    InHead.CaseSensitive := True;
    Result := ReadSubmodules(Dir, Items, Known, Err, AOnly) and
      ((AOnly <> nil) or HeadGitlinks(Dir, InHead, HeadHashes));
    if not Result then
      Exit;
    for Item in Items do
    begin
      if (AOnly <> nil) and (AOnly.IndexOf(Item.Path) < 0) then
        Continue;
      Rel := JoinRel(ARel, Item.Path);
      if AOnly <> nil then
        Target := ATarget
      else
      begin
        k := InHead.IndexOf(Item.Path);
        if k >= 0 then
          Target := HeadHashes[k]
        else
          Target := '';
        { Not read is not another: the caller keeps the one they are in. }
        if not ReadRecorded(Dir, Item.Path, Recorded) then
          Exit(False);
        if (Target = '') or (Recorded <> Target) then
        begin
          AddPath(FSubmodulesStale, Rel);
          Continue;
        end;
      end;
      if (Item.Mark = '-') or ((Item.Mark = '+') and NeverCheckedOut(SubmoduleDir(Rel))) then
        AddPending('A', ARel, Item.Path, '', Target)
      else if (Item.Mark = ' ') and not NoteUnfinished(Rel, nil, '', ADepth + 1) then
        AddPending('A', ARel, Item.Path, '', Target);
    end;
  finally
    HeadHashes.Free;
    InHead.Free;
    Known.Free;
  end;
end;

{ After an update of the submodule APath of ARel, which a pull added, to
  ATarget that failed: what is left of it, or all of it when that is not
  known. One checked out all the same, as when a hook failed after, is
  noted for that too, as UpdateMoved notes it, whatever is left in it. }
procedure TGittanRepo.NoteBroken(const ARel, APath, ATarget: string; ADepth: integer);
var
  Before, Sub: string;
  Only: TStringList;
begin
  Sub := SubmoduleDir(JoinRel(ARel, APath));
  Before := FSubmodulePending;
  Only := TStringList.Create;
  try
    { lib and Lib are two. }
    Only.CaseSensitive := True;
    Only.Add(APath);
    if not NeverCheckedOut(Sub) and (HeadIn(Sub) = ATarget) then
      AddPending('C', ARel, APath, '', ATarget);
    if not NoteUnfinished(ARel, Only, ATarget, ADepth) then
      AddPending('A', ARel, APath, '', ATarget)
    else if FSubmodulePending = Before then
      AddPending('A', ARel, APath, '', ATarget);
  finally
    Only.Free;
  end;
end;

{ The system's config file, '' for none, or when git is told to leave it
  out. }
function SystemConfigFile(const ADir: string): string;
var
  Output, Err: string;
begin
  Result := '';
  case LowerCase(EnvironmentVariable('GIT_CONFIG_NOSYSTEM')) of
    '', '0', 'false', 'no', 'off': ;
  else
    Exit;
  end;
  if RunGitIn(ADir, ['config', '--system', '--list', '--show-origin', '-z'], Output, Err) and
    (Copy(Output, 1, Length('file:')) = 'file:') then
    Result := Copy(Output, Length('file:') + 1, Pos(#0, Output) - Length('file:') - 1);
end;

{ Writes two configs that have a git run take the submodule AName, at
  APath in ADir, alone for active, whatever the config of ADir says of the
  others. AFile, for the command line (include.path), goes before the
  config, and takes what -c does not: a name with a "=", and as many as
  there are, where a command line has its limit on Windows. ALow, for
  AEnvironment, stands in for the system's, which it takes in, and has
  AName active with ASettings (SetUpSettings): the config goes before that,
  so what the user has said there by the time git reads it holds, as that
  it is not active. A git before 2.32 knows no such file, and has those in
  AFile. False when the config cannot be read or a file not written. }
function ActiveAlone(const ADir, AName, APath: string; const ASettings: TStringArray;
  const AFile, ALow: string; out AEnvironment: TStringArray): boolean;
const
  Prefix = 'submodule.';
  Suffix = '.active';
var
  Output, Err, Key, Name, Text, Own, System: string;
  Status, i: integer;

  function Quoted(const AText: string): string;
  begin
    Result := StringReplace(AText, '\', '\\', [rfReplaceAll]);
    Result := '"' + StringReplace(Result, '"', '\"', [rfReplaceAll]) + '"';
  end;

  { A line break has its escape in a value; a name has none. }
  function Line(const AKey, AValue: string): string;
  begin
    Result := #9 + AKey + ' = ' + StringReplace(Quoted(AValue), #10, '\n',
      [rfReplaceAll]) + #10;
  end;

begin
  AEnvironment := nil;
  { 1 for none set. }
  Result := RunGitStatus(ADir, ['config', '-z', '--name-only', '--get-regexp',
    '^submodule\..*\.active$'], [], Output, Err, '', nil, nil, '', Status) and
    (LogStatus(True, Status) in [0, 1]);
  if not Result then
    Exit;
  Text := '[submodule]'#10 + Line('active', ':(exclude,literal)' + APath);
  for Key in Output.Split([#0], TStringSplitOptions.ExcludeEmpty) do
  begin
    Name := Copy(Key, Length(Prefix) + 1, Length(Key) - Length(Prefix) - Length(Suffix));
    if Name = AName then
      Continue;
    Text := Text + '[submodule ' + Quoted(Name) + ']'#10 + Line('active', 'false');
  end;
  Own := '[submodule ' + Quoted(AName) + ']'#10 + Line('active', 'true');
  i := 0;
  while i < High(ASettings) do
  begin
    Own := Own + Line(Copy(ASettings[i], LastDelimiter('.', ASettings[i]) + 1, MaxInt),
      ASettings[i + 1]);
    Inc(i, 2);
  end;
  System := SystemConfigFile(ADir);
  if System <> '' then
    System := '[include]'#10 + Line('path', System);
  if not WriteFileReplacing(ALow, System + '[gittan]'#10 + Line('low', 'true') + Own, &600) then
    Exit(False);
  AEnvironment := ['GIT_CONFIG_SYSTEM=' + ALow, 'GIT_CONFIG_NOSYSTEM=0'];
  if not RunGitEnv(ADir, ['config', '--get', 'gittan.low'], AEnvironment, Output, Err) or
    (Trim(Output) <> 'true') then
  begin
    AEnvironment := nil;
    Text := Text + Own;
  end;
  Result := WriteFileReplacing(AFile, Text, &600);
end;

{ Checks out the submodule APath of ARel, which a pull added, at ATarget
  with all in it. Looked at right before: the ones before it may have
  taken long to clone, and the user checked this one out, or recorded
  another commit, meanwhile. One checked out at ATarget is looked into
  for what is missing there, one elsewhere is the user's and stays, which
  SubmodulesStale says. }
function TGittanRepo.UpdateAdded(const ARel, APath, ATarget: string; ADepth: integer): boolean;
var
  Dir, Rel, Sub, Git, Index, Before, Err, Name, Url, From, Was, Key, Config, Low: string;
  Args, Settings, Environment: TStringArray;
  Cloned, Missing, IsSet, Live: boolean;

  { It is not checked out, for AError: tried again by Update. }
  function Left(const AError: string): boolean;
  begin
    FError := AError;
    AddPending('A', ARel, APath, '', ATarget);
    Result := False;
  end;

  { Whether git leaves it alone, by the config and the commit's
    .gitmodules: an edit of the work tree's is no word of the pull's, and
    is told of below. }
  function LeftOff: boolean;
  begin
    Result := (Name <> '') and (not IsActive(Dir, APath, Name) or
      (UpdateSetting(Dir, Name, 'HEAD:.gitmodules') = 'none'));
    if Result then
      AddPath(FSubmodulesSkipped, Rel);
  end;

  { It is checked out now: at ATarget it is looked into, elsewhere it
    is the user's. One at ATarget may have been checked out by an update
    that ended before it was set up in the config. }
  function TakenUp: boolean;
  begin
    Before := HeadIn(Sub);
    if Before = '' then
      Exit(Left(Format(SubmoduleHeadUnknown, [Rel])));
    if Before <> ATarget then
    begin
      AddPath(FSubmodulesStale, Rel);
      Exit(True);
    end;
    if Name <> '' then
    begin
      { No URL to set up is not one that is set already. }
      if not SetUpSettings(Dir, Name, Url, 'HEAD:.gitmodules', Settings) then
        Exit(Left(Format(SubmoduleNoUrl, [APath])));
      if not WriteSetUp(Dir, Settings, Err) then
        Exit(Left(Trim(Err)));
    end;
    Before := FSubmodulePending;
    Result := FinishAdded(Rel, nil, '', ADepth + 1);
    if not Result and (FSubmodulePending = Before) then
      AddPending('A', ARel, APath, '', ATarget);
  end;

begin
  Dir := SubmoduleDir(ARel);
  Rel := JoinRel(ARel, APath);
  Sub := SubmoduleDir(Rel);
  Git := IncludeTrailingPathDelimiter(Sub) + '.git';
  if not PinGitlink(Dir, APath, ATarget, Index) then
  begin
    AddPending('A', ARel, APath, '', ATarget);
    Exit(False);
  end;
  try
    if not ReadRecorded(Dir, APath, Before) then
      Exit(Left(SubmodulesUnread));
    if Before <> ATarget then
    begin
      AddPath(FSubmodulesStale, Rel);
      Exit(True);
    end;
    { As for one moved: neither checked out nor looked into. }
    if not ReadModule(Dir, APath, Name, Url, 'HEAD:.gitmodules') then
      Name := '';
    if LeftOff then
      Exit(True);
    Cloned := FileExists(Git) or DirectoryExists(Git);
    if Cloned and not NeverCheckedOut(Sub) then
      Exit(TakenUp);
    { Another path had it before, as when the pull renamed it: a commit of
      the user's checked out there would be taken away. }
    if not Cloned then
    begin
      if not FormerHead(Dir, Name, Before, Live) then
        Exit(Left(Format(SubmoduleHeadUnknown, [Rel])));
      if (Before <> '') and (Before <> ATarget) and not EverRecorded(Dir, Before) then
      begin
        AddPath(FSubmodulesStale, Rel);
        Exit(True);
      end;
    end;
    { One not cloned yet is from where .gitmodules says, and that is to
      be the pull's word, not an edit's. }
    if not Cloned and not MappingOfCommit(Dir, APath, Err) then
      Exit(Left(Err));
    if Name = '' then
      Exit(Left(Format(SubmoduleNoUrl, [APath])));
    { One cloned before and never checked out: the commit fetched first,
      on its own, as for one moved, since the user may check it out and
      commit in it while that takes long; looked at once more right
      before the checkout, which then fetches nothing. }
    if Cloned then
    begin
      { It may be of an earlier pull that had it from elsewhere: git
        fetches from the remote it was cloned with, and the user would
        too, so that follows, as git submodule sync has it. Nothing was
        ever checked out there. It is set once the commit is had: a fetch
        may take long, and one the user sets meanwhile stays. }
      From := SubmoduleUrl(Dir, Name, Url, IsSet);
      if From = '' then
        Exit(Left(Format(SubmoduleNoUrl, [APath])));
      Key := 'remote.' + DefaultRemote(Sub) + '.url';
      if not RunGitIn(Sub, ['config', '--local', '--get', Key], Was, Err) then
        Was := '';
      Was := Trim(Was);
      From := RemoteOfClone(Dir, From);
      if RemoteOfClone(Dir, Was) = From then
        From := '';
      if not FetchTarget(Sub, ATarget, From) then
      begin
        AddPending('A', ARel, APath, '', ATarget);
        Exit(False);
      end;
      if not ReadRecorded(Dir, APath, Before) then
        Exit(Left(SubmodulesUnread));
      if Before <> ATarget then
      begin
        AddPath(FSubmodulesStale, Rel);
        Exit(True);
      end;
      if not NeverCheckedOut(Sub) then
        Exit(TakenUp);
      { Or told git to leave it alone meanwhile. }
      if LeftOff then
        Exit(True);
      if (From <> '') and not ChangeConfig(Sub, [Key, From], Key, Was, True, Err) then
        Exit(Left(Trim(Err)));
    end;
    if not SetUpSettings(Dir, Name, Url, 'HEAD:.gitmodules', Settings) then
      Exit(Left(Format(SubmoduleNoUrl, [APath])));
    { Without --init, which goes by the work tree's .gitmodules, that may
      have been edited since it was looked at: the commit's name alone is
      active in this run, and any other the file gives the path by now
      has git do nothing, one set up for another path too (ActiveAlone).
      It alone: --recursive would check out the ones in it that git is
      told to leave alone too, and make an inactive one active. Those are
      done one at a time after it, as UpdateAdded sees to each. }
    Config := TempFileName('gittan-submodule-');
    Low := TempFileName('gittan-submodule-low-');
    try
      if not ActiveAlone(Dir, Name, APath, Settings, Config, Low, Environment) then
        Exit(Left(SubmodulesUnread));
      Args := ['-C', Dir, '-c', 'include.path=' + Config, 'submodule', 'update', '--progress'];
      if Cloned then
        Args := Concat(Args, ['--no-fetch']);
      Result := RunRemote(Concat(Args, ['--', ':(literal)' + APath]), True, Index, '',
        Environment);
    finally
      SysUtils.DeleteFile(Low);
      SysUtils.DeleteFile(Config);
    end;
    Missing := not (FileExists(Git) or DirectoryExists(Git)) or NeverCheckedOut(Sub);
    { It is set up in the config once it is checked out: were Gittan to end
      before that, what is there would be taken for the user's own by a
      later pull that brings another URL. }
    if not Missing and not WriteSetUp(Dir, Settings, Err) then
    begin
      { Both are told of, and that what failed after the checkout is not
        done again, as NoteBroken notes it: the next try finds it checked
        out. }
      if not Result then
      begin
        if HeadIn(Sub) = ATarget then
          AddPending('C', ARel, APath, '', ATarget);
        Err := Trim(FError) + LineEnding + Trim(Err);
      end;
      Exit(Left(Trim(Err)));
    end;
    { git went by it and says nothing of a submodule it passes over, as one
      the user has told it to leave alone just now. }
    if Result and Missing then
      if LeftOff then
        Exit(True)
      else
        Exit(Left(Format(SubmoduleRemapped, [APath])));
    { Nor is one done that a hook left so that git cannot read it: with
      nothing seen in it, there would be nothing more to do. One it left at
      another commit is not looked into, as in TakenUp. }
    if Result then
    begin
      Before := HeadIn(Sub);
      if Before = '' then
        Exit(Left(Format(SubmoduleHeadUnknown, [Rel])));
      if Before <> ATarget then
      begin
        AddPath(FSubmodulesStale, Rel);
        Exit(True);
      end;
    end;
  finally
    SysUtils.DeleteFile(Index);
  end;
  if not Result then
  begin
    NoteBroken(ARel, APath, ATarget, ADepth);
    Exit;
  end;
  { Those git leaves alone in it FinishAdded's UpdateAdded tells of. }
  Before := FSubmodulePending;
  Result := FinishAdded(Rel, nil, '', ADepth + 1);
  if not Result and (FSubmodulePending = Before) then
    AddPending('A', ARel, APath, '', ATarget);
end;

{ Goes on with the submodules AOnly of ARel (every one for nil), which a
  pull added and whose checkout broke off: the ones not checked out are,
  with all in them, and the ones that are, at the recorded commit, are
  looked into. One at another commit is the user's by now, which
  SubmodulesStale says. Those in one that is looked into are the ones of
  the commit it is at: one its index has another commit for, or has
  alone, was recorded since and is left as well. ATarget is the commit
  the pull recorded for AOnly's. }
function TGittanRepo.FinishAdded(const ARel: string; AOnly: TStrings; const ATarget: string;
  ADepth: integer): boolean;
var
  Known, Hashes, InHead, HeadHashes: TStringList;
  Items: TSubmoduleStatuses;
  Err, Rel, Sub, Target: string;
  Item: TSubmoduleStatus;
  i, k: integer;
begin
  Result := True;
  if ADepth > MaxSubmoduleDepth then
    Exit;
  Hashes := TStringList.Create;
  InHead := TStringList.Create;
  HeadHashes := TStringList.Create;
  Known := TStringList.Create;
  try
    Known.CaseSensitive := True;
    InHead.CaseSensitive := True;
    Sub := SubmoduleDir(ARel);
    if not HasModules(Sub) then
      Exit;
    if not ReadSubmodules(Sub, Items, Known, Err, AOnly) then
    begin
      { Not known to be done; without AOnly the caller notes the one they
        are in. }
      FError := Err;
      if AOnly <> nil then
        for Rel in AOnly do
          AddPending('A', ARel, Rel, '', ATarget);
      Exit(False);
    end;
    if (AOnly = nil) and not (IndexGitlinks(Sub, Known, Hashes) and
      HeadGitlinks(Sub, InHead, HeadHashes)) then
    begin
      FError := SubmodulesUnread;
      Exit(False);
    end;
    for Item in Items do
    begin
      if (AOnly <> nil) and (AOnly.IndexOf(Item.Path) < 0) then
        Continue;
      Rel := JoinRel(ARel, Item.Path);
      Target := ATarget;
      if AOnly = nil then
      begin
        i := Known.IndexOf(Item.Path);
        k := InHead.IndexOf(Item.Path);
        if (i < 0) or (k < 0) or (Hashes[i] <> HeadHashes[k]) then
        begin
          AddPath(FSubmodulesStale, Rel);
          Continue;
        end;
        Target := HeadHashes[k];
      end;
      if not Result then
        AddPending('A', ARel, Item.Path, '', Target)
      else if Item.Mark = 'U' then
        AddPath(FSubmodulesStale, Rel)
      else
        Result := UpdateAdded(ARel, Item.Path, Target, ADepth);
    end;
  finally
    Known.Free;
    HeadHashes.Free;
    InHead.Free;
    Hashes.Free;
  end;
end;

function TGittanRepo.ResumeSubmodules(const APending: string): boolean;
var
  Fields, Only, Known: TStringList;
  Items: TSubmoduleStatuses;
  Item, Found: TSubmoduleStatus;
  Rel, Path, Recorded, Err, InHead, Identity, Told: string;
  i, k: integer;
begin
  Result := True;
  Fields := TStringList.Create;
  Only := TStringList.Create;
  Known := TStringList.Create;
  try
    Only.CaseSensitive := True;
    { Read first: APending may be SubmodulePending itself. }
    SplitNul(APending, Fields);
    FError := '';
    FSubmodulePending := '';
    FSubmodulesSkipped := '';
    FSubmodulesStale := '';
    FSubmodulesNotRedone := '';
    Told := '';
    i := 0;
    while i + PendingFields <= Fields.Count do
    begin
      Rel := Fields[i + 1];
      Path := Fields[i + 2];
      Only.Clear;
      Only.Add(Path);
      if not Result then
        AddPendingAs(Fields[i][1], Rel, Path, Fields[i + 3], Fields[i + 4], Fields[i + 5])
      else if not ReadSubmodules(SubmoduleDir(Rel), Items, Known, Err, Only) and
        HasModules(SubmoduleDir(Rel)) then
      begin
        FError := Err;
        AddPendingAs(Fields[i][1], Rel, Path, Fields[i + 3], Fields[i + 4], Fields[i + 5]);
        Result := False;
      end
      else if not ReadRecorded(SubmoduleDir(Rel), Path, Recorded) and
        HasModules(SubmoduleDir(Rel)) then
      begin
        FError := SubmodulesUnread;
        AddPendingAs(Fields[i][1], Rel, Path, Fields[i + 3], Fields[i + 4], Fields[i + 5]);
        Result := False;
      end
      { The submodule it is in may be gone, and what the pull recorded
        may be no more: on another branch, after another pull, what is
        recorded now is not what was to be checked out. }
      else if (Fields[i + 4] = '') or (Recorded <> Fields[i + 4]) then
        AddPath(FSubmodulesStale, JoinRel(Rel, Path))
      { What is checked out around it and who it is, which a failure to
        read leaves to the next try. }
      else if not ReadCheckoutLink(SubmoduleDir(Rel), Path, InHead) or
        not ReadIdentity(SubmoduleDir(Rel), Path, Identity) then
      begin
        FError := SubmodulesUnread;
        AddPendingAs(Fields[i][1], Rel, Path, Fields[i + 3], Fields[i + 4], Fields[i + 5]);
        Result := False;
      end
      else if (InHead <> Fields[i + 4]) or (Identity <> Fields[i + 5]) then
        { Nor is it when the commit checked out where it is records
          another, as the index may (staged since), or when it is another
          submodule by now, by name or URL: the same commit at the same
          path, as on another branch, is not what the user was asked
          about. }
        AddPath(FSubmodulesStale, JoinRel(Rel, Path))
      else if Fields[i] = 'C' then
      begin
        InHead := HeadIn(SubmoduleDir(JoinRel(Rel, Path)));
        if InHead = '' then
        begin
          FError := Format(SubmoduleHeadUnknown, [JoinRel(Rel, Path)]);
          AddPendingAs('C', Rel, Path, Fields[i + 3], Fields[i + 4], Fields[i + 5]);
          Result := False;
        end
        else if InHead = Recorded then
        begin
          AddPath(FSubmodulesNotRedone, JoinRel(Rel, Path));
          for k := i to i + PendingFields - 1 do
            Told := Told + Fields[k] + #0;
        end
        else
          AddPath(FSubmodulesStale, JoinRel(Rel, Path));
      end
      else if Fields[i] = 'A' then
        Result := FinishAdded(Rel, Only, Recorded, 0)
      else
      begin
        Found := Default(TSubmoduleStatus);
        for Item in Items do
          if Item.Path = Path then
            Found := Item;
        if (Found.Mark = '+') and (Found.Hash = Fields[i + 3]) then
          Result := UpdateMoved(Rel, Path, Found.Hash, Recorded, 0)
        else if Found.Mark <> ' ' then
          { The user's elsewhere by now. }
          AddPath(FSubmodulesStale, JoinRel(Rel, Path));
      end;
      Inc(i, PendingFields);
    end;
    { A failure is told of alone: what was not done again is told of by the
      try that goes well. }
    if not Result then
      FSubmodulePending := Told + FSubmodulePending;
  finally
    Known.Free;
    Only.Free;
    Fields.Free;
  end;
end;

{ git says "Not possible to fast-forward" for --ff-only and pull.ff=only,
  and "divergent branches" when it is told nothing. A rebase the config
  asks for stashes local changes as Pull Rebase does. With
  submodule.recurse set git would check the submodules out itself, one
  the user keeps at another commit too: that is FollowSubmodules' to do,
  and only the fetch goes into them, as the config has it. Before 2.37
  pull gives its fetch submodule.recurse on the command line, over
  fetch.recurseSubmodules: the fetch that goes into them is then made
  after it, on its own, and not at all when fetch.recurseSubmodules is
  off: a pull that went well stays done when that
  fetch fails, as the update fetches what it needs. }
function TGittanRepo.PullOnly(AMode: TGittanPullMode; out ADiverged, AClashed: boolean): boolean;
var
  Alone: TStringArray;
  Value, Err, Version: string;
  Major, Minor: integer;
  OldGit: boolean;
begin
  ADiverged := False;
  AClashed := False;
  Alone := nil;
  OldGit := False;
  if RunGitIn(FRoot, ['config', '--type=bool', 'submodule.recurse'], Value, Err) and
    (Trim(Value) = 'true') then
  begin
    { submodule.recurse is fetch.recurseSubmodules' value too, unless that
      has its own; the last of the two given counts. }
    if not RunGitIn(FRoot, ['config', 'fetch.recurseSubmodules'], Value, Err) or
      (Trim(Value) = '') then
      Value := 'true';
    Alone := ['-c', 'submodule.recurse=false', '-c', 'fetch.recurseSubmodules=' + Trim(Value)];
    { The fetch after it only when one into the submodules is to be
      made: with fetch.recurseSubmodules off there is none to make up. }
    OldGit := not MatchStr(LowerCase(Trim(Value)), ['false', 'no', 'off', '0']) and
      GitVersion(Version, Major, Minor) and (Major = 2) and (Minor < 37);
  end;
  case AMode of
    pmMerge:
      Result := RunRemote(Concat(Alone, WithConflictStyle(FRoot, ['pull', '--progress',
        '--no-rebase', '--ff', '--no-edit'])));
    pmRebase:
      Result := RunRemote(Concat(Alone, WithConflictStyle(FRoot, ['pull', '--progress',
        '--rebase', '--autostash'])));
    else
      if PullRebases(FRoot, Branch) then
        Result := RunRemote(Concat(Alone, WithConflictStyle(FRoot, ['pull', '--progress',
          '--autostash', '--no-edit'])))
      else if PullConfigured(FRoot, Branch) then
        Result := RunRemote(Concat(Alone, WithConflictStyle(FRoot, ['pull', '--progress',
          '--no-edit'])))
      else
        Result := RunRemote(Concat(Alone, TStringArray(['pull', '--progress', '--ff-only'])));
  end;
  if Result and OldGit then
  begin
    Err := FError;
    RunRemote(Concat(Alone, TStringArray(['fetch', '--progress'])));
    FError := Err;
  end;
  if not Result then
    ADiverged := (Pos('Not possible to fast-forward', FError) > 0) or
      (Pos('divergent branches', FError) > 0)
  { A merge has an autostash too, with merge.autostash set. }
  else if StashClashed then
  begin
    AClashed := True;
    Result := False;
  end;
end;

{ A config value of ARoot, trimmed; '' when it is not set. }
function ConfigIn(const ARoot, AKey: string): string;
var
  Err: string;
begin
  if not RunGitIn(ARoot, ['config', AKey], Result, Err) then
    Result := '';
  Result := Trim(Result);
end;

{ The remote branch AName is set to be pushed to
  (branch.<name>.pushRemote, else remote.pushDefault), '' for none. }
function PushRemoteSet(const ARoot, AName: string): string;
begin
  Result := ConfigIn(ARoot, 'branch.' + AName + '.pushRemote');
  if Result = '' then
    Result := ConfigIn(ARoot, 'remote.pushDefault');
end;

{ The remote a push of branch AName goes to, as git picks it:
  branch.<name>.pushRemote, else remote.pushDefault, else AUpRemote (the
  upstream's remote). ADest is the branch there: the upstream's (AMerge)
  only when the push goes to the upstream's remote and the upstream has
  the branch's own name, or push.default is upstream; else the branch's
  own name. So a branch made from origin/main is never pushed onto main,
  which git's own push (push.default simple) refuses as well. }
function PushTarget(const ARoot, AName, AUpRemote, AMerge: string;
  out ADest: string): string;
var
  Mode: string;
begin
  Result := PushRemoteSet(ARoot, AName);
  if Result = '' then
    Result := AUpRemote;
  ADest := 'refs/heads/' + AName;
  if (Result = AUpRemote) and (AMerge <> '') then
  begin
    Mode := LowerCase(ConfigIn(ARoot, 'push.default'));
    if (AMerge = ADest) or (Mode = 'upstream') or (Mode = 'tracking') then
      ADest := AMerge;
  end;
end;

function TGittanRepo.PushDestination(const AName: string; out ARemote, ADest: string): boolean;
var
  Remote, Merge: string;
begin
  ARemote := '';
  ADest := '';
  Remote := ConfigIn(FRoot, 'branch.' + AName + '.remote');
  Merge := ConfigIn(FRoot, 'branch.' + AName + '.merge');
  Result := (FRoot <> '') and (AName <> '') and
    ((Remote = '.') or ((Remote <> '') and (Merge <> '')));
  if not Result then
    Exit;
  { "." is the repository itself (a branch tracking a local one): a push
    there would move the local branch, not reach a server. The branch
    goes to the remote under its own name, its upstream kept. }
  if Remote = '.' then
  begin
    Remote := RemoteFor('');
    Merge := '';
  end;
  if Remote <> '' then
    ARemote := PushTarget(FRoot, AName, Remote, Merge, ADest);
end;

function TGittanRepo.PublishedAs(const AName: string; out ARemote, ABranch: string): boolean;
var
  Remote, Tracked: string;
begin
  if PushDestination(AName, ARemote, ABranch) and (ARemote <> '') then
  begin
    if Copy(ABranch, 1, 11) = 'refs/heads/' then
      Delete(ABranch, 1, 11);
  end
  else
  begin
    { No upstream: where Push would put it. }
    ARemote := '';
    if (FRoot <> '') and (AName <> '') then
      ARemote := PushRemoteSet(FRoot, AName);
    if ARemote = '.' then
      ARemote := '';
    ABranch := AName;
  end;
  Result := (ARemote <> '') and HasCommit('refs/remotes/' + ARemote + '/' + ABranch);
  { Pushed to its upstream, and since then set to be pushed elsewhere. The
    upstream stays set when its branch is deleted on the server. }
  if not Result and SplitRemoteRef(Upstream(AName), Remote, Tracked) and (Tracked = AName) and
    HasCommit('refs/remotes/' + Remote + '/' + Tracked) then
  begin
    ARemote := Remote;
    ABranch := Tracked;
    Result := True;
  end;
end;

function TGittanRepo.PushName(const AName: string): string;
var
  Remote, Dest: string;
begin
  if not PushDestination(AName, Remote, Dest) or (Remote = '') then
    Exit('');
  if Copy(Dest, 1, 11) = 'refs/heads/' then
    Delete(Dest, 1, 11);
  Result := Remote + '/' + Dest;
end;

function TGittanRepo.Push(out ARejected: boolean): boolean;
var
  Name, Remote, Dest: string;
begin
  ARejected := False;
  FPushedBranch := '';
  Result := False;
  if FRoot = '' then
    Exit;
  if not HeadBranchIn(FRoot, Name) then
  begin
    FError := 'HEAD is not on a branch.';
    Exit;
  end;
  { Pushed by its name: HEAD may be on another by the time git reads it. }
  Name := Trim(Name);
  FPushedBranch := Name;
  if PushDestination(Name, Remote, Dest) then
  begin
    if Remote = '' then
    begin
      FError := 'The repository has no remote to push to.';
      Exit;
    end;
    Result := RunRemote(['push', '--progress', Remote, 'refs/heads/' + Name + ':' + Dest]);
  end
  else
  begin
    { No upstream yet: where git would push it (branch.<name>.pushRemote,
      remote.pushDefault), else the one remote or origin. }
    Remote := PushRemoteSet(FRoot, Name);
    if (Remote = '') or (Remote = '.') then
      Remote := RemoteFor('');
    if Remote = '' then
    begin
      FError := 'The repository has no remote to push to.';
      Exit;
    end;
    { To its own name, said: alone, the name would go where
      remote.<name>.push maps it. }
    Result := RunRemote(['push', '--progress', '-u', Remote, 'refs/heads/' + Name +
      ':refs/heads/' + Name]);
  end;
  if not Result then
    ARejected := (Pos('[rejected]', FError) > 0) or (Pos('fetch first', FError) > 0) or
      (Pos('non-fast-forward', FError) > 0);
end;

{ The lease is the remote-tracking branch of the upstream: git refuses
  with "stale info" when the remote's branch is not there. }
function TGittanRepo.ForcePush(out AStale, AUnseen: boolean): boolean;
var
  Name, Remote, Merge, Dest: string;
begin
  AStale := False;
  AUnseen := False;
  FPushedBranch := '';
  Result := False;
  if FRoot = '' then
    Exit;
  if not HeadBranchIn(FRoot, Name) then
  begin
    FError := 'HEAD is not on a branch.';
    Exit;
  end;
  Name := Trim(Name);
  FPushedBranch := Name;
  if not (RunGit(FRoot, ['config', 'branch.' + Name + '.remote'], Remote) and
    RunGit(FRoot, ['config', 'branch.' + Name + '.merge'], Merge) and
    (Trim(Remote) <> '') and (Trim(Merge) <> '')) then
  begin
    FError := Format('%s has no upstream to push over.', [Name]);
    Exit;
  end;
  { "." is the repository itself (a branch tracking a local one): the
    force goes to the remote's branch of the same name, never to the
    local branch tracked (PushDestination). }
  PushDestination(Name, Remote, Dest);
  if Remote = '' then
  begin
    FError := 'The repository has no remote to push to.';
    Exit;
  end;
  Result := RunRemote(['push', '--progress', '--force-with-lease', '--force-if-includes',
    Remote, 'refs/heads/' + Name + ':' + Dest]);
  if not Result then
  begin
    AStale := Pos('stale info', FError) > 0;
    AUnseen := Pos('remote ref updated since checkout', FError) > 0;
  end;
end;

function TGittanRepo.PushBranch(const ABranch, ARemote: string): boolean;
begin
  if (FRoot = '') or (ABranch = '') or (ARemote = '') then
    Exit(False);
  Result := RunRemote(['push', '--progress', '-u', ARemote, 'refs/heads/' + ABranch +
    ':refs/heads/' + ABranch]);
end;

function TGittanRepo.SetUpstream(const ABranch, AUpstream: string): boolean;
var
  Output: string;
begin
  if (FRoot = '') or (ABranch = '') then
    Exit(False);
  if AUpstream = '' then
    Result := RunGit(FRoot, ['branch', '--unset-upstream', ABranch], Output)
  else
    Result := RunGit(FRoot, ['branch', '--set-upstream-to=' + AUpstream, ABranch], Output);
end;

function TGittanRepo.Remotes(AList: TStrings): boolean;
var
  Output, Line: string;
begin
  AList.Clear;
  Result := (FRoot <> '') and RunGit(FRoot, ['remote'], Output);
  if Result then
    for Line in Output.Split([#10]) do
      if Trim(Line) <> '' then
        AList.Add(Trim(Line));
end;

{ `--` keeps a name or a URL that starts with a dash from being read as
  an option. }
function TGittanRepo.AddRemote(const AName, AUrl: string): boolean;
var
  Output: string;
begin
  Result := (FRoot <> '') and RunGit(FRoot, ['remote', 'add', '--', AName, AUrl], Output);
end;

{ No "--": before git parsed options for remote rename and remove, it
  counted the arguments and took "--" for a name, and the supported git
  goes back to 2.30. }
function TGittanRepo.RenameRemote(const AOld, ANew: string): boolean;
var
  Output: string;
begin
  Result := (FRoot <> '') and RunGit(FRoot, ['remote', 'rename', AOld, ANew], Output);
end;

function TGittanRepo.RemoveRemote(const AName: string): boolean;
var
  Output: string;
begin
  Result := (FRoot <> '') and RunGit(FRoot, ['remote', 'remove', AName], Output);
end;

{ git config exits with 5 when there is no push URL to unset. }
function TGittanRepo.SetRemoteUrls(const AName, AUrl, APushUrl: string): boolean;
var
  Output, Err, Key: string;
  Urls: TStringList;
  i: integer;
begin
  Result := (FRoot <> '') and RunGit(FRoot, ['remote', 'set-url', '--', AName, AUrl], Output);
  if not Result then
    Exit;
  Key := 'remote.' + AName + '.pushurl';
  Urls := TStringList.Create;
  try
    if RunGitIn(FRoot, ['config', '-z', '--get-all', Key], Output, Err) then
      SplitNul(Output, Urls);
    { A remote may push to several URLs; the first is the one edited. }
    if (Urls.Count > 0) and (Urls[0] = APushUrl) then
      Exit;
    if Urls.Count > 0 then
      Result := RunGit(FRoot, ['config', '--unset-all', Key], Output);
    if Result and (Urls.Count > 1) then
    begin
      { Cleared, it pushes to the URL; the others stay. }
      Urls[0] := APushUrl;
      if APushUrl = '' then
        Urls[0] := AUrl;
      for i := 0 to Urls.Count - 1 do
        Result := RunGit(FRoot, ['config', '--add', Key, Urls[i]], Output) and Result;
      Exit;
    end;
  finally
    Urls.Free;
  end;
  if Result and (APushUrl <> '') and (APushUrl <> AUrl) then
    Result := RunGit(FRoot, ['remote', 'set-url', '--push', '--', AName, APushUrl], Output);
end;

function TGittanRepo.PushRemote: string;
var
  Name: string;
begin
  Result := '';
  if FRoot = '' then
    Exit;
  if HeadBranchIn(FRoot, Name) then
  begin
    Name := Trim(Name);
    Result := ConfigIn(FRoot, 'branch.' + Name + '.pushRemote');
    if Result = '' then
      Result := ConfigIn(FRoot, 'remote.pushDefault');
    if Result = '' then
      Result := ConfigIn(FRoot, 'branch.' + Name + '.remote');
  end;
  { "." is the repository itself, for a branch tracking a local one. }
  if (Result = '') or (Result = '.') then
    Result := RemoteFor('');
end;

{ rev-parse --git-path gives the hooks folder with core.hooksPath
  honoured, relative to the root when it is inside the work tree. }
function TGittanRepo.HookPath(const AName: string): string;
var
  Dir: string;
begin
  Result := '';
  if (FRoot = '') or (AName = '') or not RunGit(FRoot, ['rev-parse', '--git-path', 'hooks'], Dir) then
    Exit;
  Dir := Trim(Dir);
  if Dir = '' then
    Exit;
  if not ((Dir[1] in ['/', '\']) or ((Length(Dir) > 1) and (Dir[2] = ':'))) then
    Dir := IncludeTrailingPathDelimiter(FRoot) + Dir;
  Result := IncludeTrailingPathDelimiter(SetDirSeparators(Dir)) + AName;
end;

function TGittanRepo.HasHook(const AName: string): boolean;
var
  Path: string;
begin
  Path := HookPath(AName);
  Result := (Path <> '') and FileExists(Path);
end;

{ ---------------------------------------------------------------------------
  Commit actions
  ---------------------------------------------------------------------------
  What the commit graph's menu does to a commit. Merge, cherry-pick and
  revert make commits: they run with GIT_EDITOR=: so no editor waits,
  and when they stop with conflicts git is left in the middle of them,
  which is no state to report as a plain failure. }
function TGittanRepo.IsBranchName(const AName: string): boolean;
var
  Output: string;
begin
  Result := (FRoot <> '') and (AName <> '') and
    RunGit(FRoot, ['check-ref-format', '--branch', AName], Output);
end;

function TGittanRepo.IsTagName(const AName: string): boolean;
var
  Output: string;
begin
  Result := (FRoot <> '') and (AName <> '') and (AName[1] <> '-') and
    RunGit(FRoot, ['check-ref-format', 'refs/tags/' + AName], Output);
end;

function TGittanRepo.CreateBranch(const AName, AAt: string; ASwitch: boolean): boolean;
var
  Output: string;
begin
  if not IsBranchName(AName) then
  begin
    FError := Format('"%s" is not a valid branch name.', [AName]);
    Exit(False);
  end;
  if ASwitch then
    Result := RunGit(FRoot, ['switch', '-c', AName, AAt], Output)
  else
    Result := RunGit(FRoot, ['branch', AName, AAt], Output);
end;

{ The files of ARest differ from the commit made, so git would refuse
  the switch back: they are saved, checked out as committed, and after
  the switch written as ARest has them. A failure on the way writes
  them back as they were; one that cannot be written after the switch
  has its text kept in the git directory (gittan-left-out). }
function TGittanRepo.MoveToBranch(const AName, AMessage: string; APaths: TStrings;
  out AId: string; out ABack: boolean; const AParts: TGittanCommitParts;
  const ARest: TGittanCommitParts; AOptions: TGittanCommitOptions): boolean;
var
  Output, From, Err: string;
  Detached, NotMerged: boolean;
  Saved: array of RawByteString;
  Was: array of boolean;
  Args: TStringArray;
  i: integer;
  Untracked: TStringList;
  Path: string;

  { Whether the commit takes APath: it or a folder above it is chosen. }
  function Chosen(const APath: string): boolean;
  var
    P: string;
  begin
    for P in APaths do
      if (APath = P) or (Copy(APath, 1, Length(P) + 1) = P + '/') then
        Exit(True);
    Result := False;
  end;

  function FileOf(AIndex: integer): string;
  begin
    Result := IncludeTrailingPathDelimiter(FRoot) + SetDirSeparators(ARest[AIndex].Path);
  end;

  { The text of a file that could not be written, kept in the git
    directory so the changes left out are not lost with it; what to
    say of it. }
  function KeepUnwritten(AIndex: integer; const AWhy: string): string;
  var
    Folder, Kept, Stem: string;
    n: integer;
  begin
    Folder := IncludeTrailingPathDelimiter(GitDir) + 'gittan-left-out';
    { Named by the commit and the time, and never over a file kept by an
      earlier move, whose changes would be lost with it. }
    Stem := IncludeTrailingPathDelimiter(Folder) + Copy(AId, 1, 7) + '-' +
      FormatDateTime('yyyymmdd-hhnnss', Now) + '-' + ExtractFileName(FileOf(AIndex));
    Kept := Stem;
    n := 1;
    while FileExists(Kept) do
    begin
      Inc(n);
      Kept := Stem + '.' + IntToStr(n);
    end;
    try
      ForceDirectories(Folder);
      WriteBytes(Kept, ARest[AIndex].Text);
      Result := Format('%s could not be written with its changes left out (%s); ' +
        'its text is kept in %s.', [ARest[AIndex].Path, AWhy, Kept]);
    except
      on E: Exception do
        Result := Format('%s could not be written with its changes left out (%s), ' +
          'and they could not be kept (%s).', [ARest[AIndex].Path, AWhy, E.Message]);
    end;
  end;

  { A file that cannot be written does not stop the others; what went
    wrong is added to Err, which the caller makes the error. }
  procedure PutBack;
  var
    j: integer;
  begin
    for j := 0 to High(Saved) do
      try
        if Was[j] then
          WriteBytes(FileOf(j), Saved[j])
        else
          DeleteFile(FileOf(j));
      except
        on E: Exception do
          Err := Err + LineEnding + Format('%s could not be written back (%s).',
            [ARest[j].Path, E.Message]);
      end;
  end;

begin
  AId := '';
  ABack := False;
  if FRoot = '' then
    Exit(False);
  if Operation <> '' then
  begin
    FError := 'Not while git is in the middle of something.';
    Exit(False);
  end;
  if not HasCommit('HEAD') then
  begin
    FError := 'There is no commit to go back to yet.';
    Exit(False);
  end;
  Detached := not HeadBranchIn(FRoot, From);
  if Detached and not RunGit(FRoot, ['rev-parse', 'HEAD'], From) then
    Exit(False);
  From := Trim(From);
  { Asked before anything is done: the file would be gone after the
    switch back, and git refuses a switch back by hand over it. }
  for i := 0 to High(ARest) do
    if not RunGit(FRoot, ['cat-file', '-e', From + ':' + ARest[i].Path], Output) then
    begin
      FError := Format('%s has changes left out and is not in %s; ' +
        'include all of it or leave the file out.', [ARest[i].Path, From]);
      Exit(False);
    end;
  { A file taken out of the index (git rm --cached) and kept on disk is
    left untracked by the commit, and git then refuses the switch back,
    since the branch there tracks it: asked before anything is done. }
  if RunGit(FRoot, ['diff', '--cached', '--name-only', '-z', '--no-renames',
    '--diff-filter=D', 'HEAD'], Output) then
  begin
    Untracked := TStringList.Create;
    try
      SplitNul(Output, Untracked);
      for Path in Untracked do
        if FileExists(FullPath(Path)) and Chosen(Path) then
        begin
          FError := Format('%s is no longer tracked but still on disk, and the ' +
            'switch back would refuse it; commit it here, or move the file away ' +
            'first.', [Path]);
          Exit(False);
        end;
    finally
      Untracked.Free;
    end;
  end;
  if not CreateBranch(AName, 'HEAD', True) then
    Exit(False);
  if not Commit(AMessage, APaths, False, AId, AParts, AOptions) then
  begin
    Err := FError;
    { A commit written all the same (one that could not be checked, or
      that a merge begun meanwhile took) is kept: HEAD stays on the new
      branch with it, which a switch back and a forced delete would
      leave reachable from nothing. }
    if AId <> '' then
    begin
      FError := Err + LineEnding + Format('The commit is kept on %s, which you are on now.',
        [AName]);
      Exit(False);
    end;
    if Switch(From, False, Detached) then
      DeleteBranch(AName, True, NotMerged)
    else
      { Said, since HEAD is then on the new branch with nothing on it. }
      Err := Err + LineEnding + Format('Gittan could not go back to %s (%s), so ' +
        'you are on %s, which has nothing new on it.', [From, Trim(FError), AName]);
    FError := Err;
    Exit(False);
  end;
  Result := True;
  Saved := nil;
  Was := nil;
  SetLength(Saved, Length(ARest));
  SetLength(Was, Length(ARest));
  { Nothing is changed yet: a file that cannot be read leaves HEAD on
    the new branch with the work tree as it was. }
  for i := 0 to High(ARest) do
    try
      Was[i] := FileExists(FileOf(i));
      if Was[i] then
        Saved[i] := ReadFileBytes(FileOf(i));
    except
      on E: Exception do
      begin
        FError := Format('%s has changes left out and could not be read (%s).',
          [ARest[i].Path, E.Message]);
        Exit;
      end;
    end;
  if Length(ARest) > 0 then
  begin
    Args := nil;
    AddArg(Args, '--literal-pathspecs');
    AddArg(Args, 'checkout');
    AddArg(Args, 'HEAD');
    AddArg(Args, '--');
    for i := 0 to High(ARest) do
      AddArg(Args, ARest[i].Path);
    if not RunGit(FRoot, Args, Output) then
    begin
      Err := FError;
      PutBack;
      FError := Err;
      Exit;
    end;
  end;
  if not Switch(From, False, Detached) then
  begin
    Err := FError;
    PutBack;
    FError := Err;
    Exit;
  end;
  { Back where it was, whatever the writes do: a file that cannot be
    written (locked, read only, a full disk) leaves FError saying so
    and does not stop the others. }
  ABack := True;
  FError := '';
  for i := 0 to High(ARest) do
    try
      WriteBytes(FileOf(i), ARest[i].Text);
    except
      on E: Exception do
      begin
        if FError <> '' then
          FError := FError + LineEnding;
        FError := FError + KeepUnwritten(i, E.Message);
      end;
    end;
end;

function TGittanRepo.RenameBranch(const AOld, ANew: string): boolean;
var
  Output: string;
begin
  if not IsBranchName(ANew) then
  begin
    FError := Format('"%s" is not a valid branch name.', [ANew]);
    Exit(False);
  end;
  Result := RunGit(FRoot, ['branch', '-m', AOld, ANew], Output);
end;

{ git -d says the branch "is not fully merged" when that is all that
  keeps it. }
function TGittanRepo.DeleteBranch(const AName: string; AForce: boolean;
  out ANotMerged: boolean): boolean;
var
  Output: string;
begin
  ANotMerged := False;
  if (FRoot = '') or (AName = '') then
    Exit(False);
  if AForce then
    Result := RunGit(FRoot, ['branch', '-D', AName], Output)
  else
    Result := RunGit(FRoot, ['branch', '-d', AName], Output);
  if not Result then
    ANotMerged := Pos('not fully merged', FError) > 0;
end;

function TGittanRepo.Upstream(const AName: string): string;
begin
  if (FRoot = '') or (AName = '') or not RunGit(FRoot, ['for-each-ref',
    '--format=%(upstream:short)', 'refs/heads/' + AName], Result) then
    Exit('');
  Result := Trim(Result);
end;

function TGittanRepo.SplitRemoteRef(const ARef: string; out ARemote, ABranch: string): boolean;
var
  Output: string;
  Names: TStringList;
begin
  ARemote := '';
  ABranch := '';
  if (FRoot = '') or not RunGit(FRoot, ['remote'], Output) then
    Exit(False);
  Names := TStringList.Create;
  try
    Names.Text := Output;
    ABranch := RemoteRefBranch(ARef, Names, ARemote);
  finally
    Names.Free;
  end;
  Result := ARemote <> '';
end;

function TGittanRepo.DeleteRemoteBranch(const ARef: string): boolean;
var
  Remote, OnRemote: string;
begin
  if not SplitRemoteRef(ARef, Remote, OnRemote) or (OnRemote = '') then
  begin
    FError := Format('%s is not a branch of a remote.', [ARef]);
    Exit(False);
  end;
  { Qualified, as DeleteRemoteTag's is: a tag of the same name on the
    remote makes the bare name ambiguous, and git refuses it. }
  Result := RunRemote(['push', Remote, '--delete', 'refs/heads/' + OnRemote]);
end;

function TGittanRepo.CreateTag(const AName, AAt, AMessage: string): boolean;
var
  Output: string;
begin
  if (FRoot = '') or (AName = '') then
    Exit(False);
  { Without a message the tag is a lightweight one, which is never
    signed: tag.gpgSign (which Gittan's own signing sets) would make git
    want a message and start an editor for it. }
  if AMessage <> '' then
    Result := RunGit(FRoot, ['tag', '-a', '-m', AMessage, AName, AAt], Output)
  else
    Result := RunGit(FRoot, ['-c', 'tag.gpgSign=false', 'tag', AName, AAt], Output);
end;

function ParseTags(const AOutput: string): TGittanTags;
var
  Lines: TStringList;
  Fields: TStringArray;
  i, n: integer;
begin
  Result := nil;
  Lines := TStringList.Create;
  try
    Lines.Text := AOutput;
    SetLength(Result, Lines.Count);
    n := 0;
    for i := 0 to Lines.Count - 1 do
    begin
      Fields := Lines[i].Split([#31], 5);
      if (Length(Fields) < 5) or (Fields[0] = '') then
        Continue;
      Result[n].Name := Fields[0];
      Result[n].Annotated := Fields[2] <> '';
      if Result[n].Annotated then
        Result[n].Commit := Fields[2]
      else
        Result[n].Commit := Fields[1];
      Result[n].Time := StrToInt64Def(Fields[3], 0);
      Result[n].Subject := Fields[4];
      Inc(n);
    end;
    SetLength(Result, n);
  finally
    Lines.Free;
  end;
end;

function TGittanRepo.Tags(out AList: TGittanTags): boolean;
var
  Output: string;
begin
  AList := nil;
  { The last --sort is the first key. }
  Result := (FRoot <> '') and RunGit(FRoot, ['for-each-ref', '--sort=-v:refname',
    '--sort=-creatordate', '--format=' + TagFormat, 'refs/tags'], Output);
  if Result then
    AList := ParseTags(Output);
end;

function ParseReflog(const AOutput: string): TGittanReflog;
var
  Lines: TStringList;
  Fields: TStringArray;
  i, n, Open: integer;
begin
  Result := nil;
  Lines := TStringList.Create;
  try
    Lines.Text := AOutput;
    SetLength(Result, Lines.Count);
    n := 0;
    for i := 0 to Lines.Count - 1 do
    begin
      Fields := Lines[i].Split([#31], 3);
      if (Length(Fields) < 3) or (Fields[0] = '') then
        Continue;
      Result[n].Commit := Fields[0];
      Open := Pos('@{', Fields[1]);
      if Open > 0 then
        Result[n].Time := StrToInt64Def(Copy(Fields[1], Open + 2,
          Length(Fields[1]) - Open - 2), 0)
      else
        Result[n].Time := 0;
      Result[n].Subject := Fields[2];
      Result[n].Lost := False;
      Inc(n);
    end;
    SetLength(Result, n);
  finally
    Lines.Free;
  end;
end;

{ The commits go to rev-list a hundred at a time: the newest thousand
  ids on one command line passed the length Windows allows, the call
  failed and none was marked. What a batch reaches is reached, so the
  batches together give what all of them at once would. }
function TGittanRepo.Reflog(out AList: TGittanReflog; ALimit: integer): boolean;
const
  Batch = 100;
var
  Output: string;
  Args: array of string;
  Ids, Lost: TStringList;
  i, j, n: integer;
begin
  AList := nil;
  if FRoot = '' then
    Exit(False);
  if CommitId('HEAD') = '' then
    Exit(True);
  Result := RunGit(FRoot, ['log', '-g', '--date=unix', '--format=' + ReflogFormat,
    '-n', IntToStr(ALimit), 'HEAD'], Output);
  if not Result then
    Exit;
  AList := ParseReflog(Output);
  if Length(AList) = 0 then
    Exit;
  { What the commits reach and no ref does; a commit of the reflog in it
    is kept by the reflog alone. A failure only leaves none marked. }
  Ids := TStringList.Create;
  Lost := TStringList.Create;
  try
    Ids.Sorted := True;
    Ids.Duplicates := dupIgnore;
    for i := 0 to High(AList) do
      Ids.Add(AList[i].Commit);
    Lost.Sorted := True;
    Lost.Duplicates := dupIgnore;
    i := 0;
    while i < Ids.Count do
    begin
      n := Ids.Count - i;
      if n > Batch then
        n := Batch;
      SetLength(Args, n + 3);
      Args[0] := 'rev-list';
      for j := 0 to n - 1 do
        Args[1 + j] := Ids[i + j];
      Args[n + 1] := '--not';
      Args[n + 2] := '--all';
      if RunGit(FRoot, Args, Output) then
        Lost.AddText(Output);
      Inc(i, n);
    end;
    for i := 0 to High(AList) do
      AList[i].Lost := Lost.IndexOf(AList[i].Commit) >= 0;
  finally
    Ids.Free;
    Lost.Free;
  end;
end;

procedure ParseBisectRefs(const AOutput: string; out ABad: string;
  out AGood, ASkipped: TStringArray);
var
  Lines: TStringList;
  Line, Id, Ref: string;
  Space: integer;
begin
  ABad := '';
  AGood := nil;
  ASkipped := nil;
  Lines := TStringList.Create;
  try
    Lines.Text := AOutput;
    for Line in Lines do
    begin
      Space := Pos(' ', Line);
      if Space = 0 then
        Continue;
      Id := Copy(Line, 1, Space - 1);
      Ref := Trim(Copy(Line, Space + 1, MaxInt));
      if Ref = 'refs/bisect/bad' then
        ABad := Id
      else if AnsiStartsStr('refs/bisect/good-', Ref) then
      begin
        SetLength(AGood, Length(AGood) + 1);
        AGood[High(AGood)] := Id;
      end
      else if AnsiStartsStr('refs/bisect/skip-', Ref) then
      begin
        SetLength(ASkipped, Length(ASkipped) + 1);
        ASkipped[High(ASkipped)] := Id;
      end;
    end;
  finally
    Lines.Free;
  end;
end;

function TGittanRepo.BisectState(out AState: TGittanBisect): boolean;
var
  Output, Id: string;
  Args: array of string;
  Commits: TStringList;
  i: integer;
begin
  AState := Default(TGittanBisect);
  AState.Left := -1;
  Result := (FRoot <> '') and RunGit(FRoot, ['for-each-ref', '--format=' + BisectFormat,
    'refs/bisect'], Output);
  if not Result then
    Exit;
  ParseBisectRefs(Output, AState.Bad, AState.Good, AState.Skipped);
  if (AState.Bad = '') or (Length(AState.Good) = 0) then
    Exit;
  Args := ['rev-list', AState.Bad, '--not'];
  for Id in AState.Good do
  begin
    SetLength(Args, Length(Args) + 1);
    Args[High(Args)] := Id;
  end;
  if not RunGit(FRoot, Args, Output) then
    Exit(False);
  Commits := TStringList.Create;
  try
    Commits.Text := Output;
    { The bad commit and the skipped ones are not to test; what is left
      when none is, are the commits the first bad one could be. }
    AState.Left := 0;
    for i := 0 to Commits.Count - 1 do
      if Commits[i] = AState.Bad then
        Continue
      else if AnsiIndexStr(Commits[i], AState.Skipped) >= 0 then
      begin
        SetLength(AState.Suspects, Length(AState.Suspects) + 1);
        AState.Suspects[High(AState.Suspects)] := Commits[i];
      end
      else
        Inc(AState.Left);
  finally
    Commits.Free;
  end;
  if AState.Left > 0 then
    AState.Suspects := nil
  else if Length(AState.Suspects) > 0 then
  begin
    SetLength(AState.Suspects, Length(AState.Suspects) + 1);
    AState.Suspects[High(AState.Suspects)] := AState.Bad;
  end
  else
  begin
    AState.Found := AState.Bad;
    if RunGit(FRoot, ['log', '-1', '--format=%s', AState.Found], Output) then
      AState.Subject := Trim(Output);
  end;
end;

function TGittanRepo.BisectStart(const ABad, AGood: string): boolean;
var
  Output: string;
begin
  if FRoot = '' then
    Exit(False);
  if ABad = '' then
    Result := RunGit(FRoot, ['bisect', 'start'], Output)
  else if AGood = '' then
    Result := RunGit(FRoot, ['bisect', 'start', ABad], Output)
  else
    Result := RunGit(FRoot, ['bisect', 'start', ABad, AGood], Output);
end;

{ The commit by its id: git takes HEAD~1 and the like from the commit
  being tested, not from where the bisect started. }
function TGittanRepo.BisectMark(const ACommit: string; AMark: TGittanBisectMark): boolean;
const
  Words: array[TGittanBisectMark] of string = ('good', 'bad', 'skip');
var
  Hash, Output: string;
begin
  if FRoot = '' then
    Exit(False);
  Hash := CommitId(ACommit);
  if Hash = '' then
  begin
    FError := 'No commit ' + ACommit + '.';
    Exit(False);
  end;
  Result := RunGit(FRoot, ['bisect', Words[AMark], Hash], Output);
  if not Result and (Pos('only ''skip''ped commits left', FError) > 0) then
    Result := True;
end;

function TGittanRepo.BisectEnd: boolean;
var
  Output: string;
begin
  Result := (FRoot <> '') and RunGit(FRoot, ['bisect', 'reset'], Output);
end;

function TGittanRepo.DeleteTag(const AName: string): boolean;
var
  Output: string;
begin
  Result := (FRoot <> '') and (AName <> '') and RunGit(FRoot, ['tag', '-d', AName], Output);
end;

function TGittanRepo.PushTag(const ARemote, AName: string): boolean;
begin
  if (FRoot = '') or (ARemote = '') then
    Exit(False);
  if AName = '' then
    Result := RunRemote(['push', '--progress', ARemote, '--tags'])
  else
    Result := RunRemote(['push', '--progress', ARemote, 'refs/tags/' + AName]);
end;

function TGittanRepo.DeleteRemoteTag(const ARemote, AName: string): boolean;
begin
  if (FRoot = '') or (ARemote = '') or (AName = '') then
    Exit(False);
  Result := RunRemote(['push', ARemote, '--delete', 'refs/tags/' + AName]);
end;

{ ---------------------------------------------------------------------------
  Submodules
  ---------------------------------------------------------------------------
  An update and an add clone and fetch, so they run as a fetch does,
  with RemoteEnvironment; a sync only writes the config. }
function TGittanRepo.RecordedGitlinks: string;
var
  Known, Hashes: TStringList;
  i: integer;
begin
  Result := '';
  Known := TStringList.Create;
  Hashes := TStringList.Create;
  try
    if IndexGitlinks(FRoot, Known, Hashes) then
      for i := 0 to Known.Count - 1 do
        Result := Result + Known[i] + #0 + Hashes[i] + #0;
  finally
    Hashes.Free;
    Known.Free;
  end;
end;

function TGittanRepo.UpdateSubmodules(const APath: string; const ARecorded: string): boolean;
var
  Args: TStringArray;
  Only: TStringList;
begin
  FSubmodulesSkipped := '';
  FSubmodulesStale := '';
  FSubmodulesNotRedone := '';
  if (ARecorded <> '') and (RecordedGitlinks <> ARecorded) then
  begin
    FError := SubmodulesRestaged;
    Exit(False);
  end;
  { Several paths, with #0 between them, which no path has (a line
    break it may): the ones left behind, and not the ones never
    checked out, which every submodule would clone. Taken as they are:
    "a*" is no pattern. }
  Args := ['--literal-pathspecs', 'submodule', 'update', '--init', '--recursive', '--progress'];
  if APath <> '' then
    Args := Concat(Args, ['--'], APath.Split([#0], TStringSplitOptions.ExcludeEmpty));
  Result := RunRemote(Args);
  if not Result then
    Exit;
  if APath = '' then
  begin
    Exit(NoteSkipped('', nil, 0));
  end;
  Only := TStringList.Create;
  try
    Only.CaseSensitive := True;
    Only.AddStrings(APath.Split([#0], TStringSplitOptions.ExcludeEmpty));
    Result := NoteSkipped('', Only, 0);
  finally
    Only.Free;
  end;
end;

function TGittanRepo.SyncSubmodules(const APath: string): boolean;
var
  Output: string;
begin
  if FRoot = '' then
    Exit(False);
  if APath = '' then
    Result := RunGit(FRoot, ['submodule', 'sync', '--recursive'], Output)
  else
    Result := RunGit(FRoot, ['--literal-pathspecs', 'submodule', 'sync', '--recursive', '--',
      APath], Output);
end;

{ No --progress: git 2.30 takes it for an update only. }
function TGittanRepo.AddSubmodule(const AUrl, APath, ABranch: string): boolean;
begin
  if (AUrl = '') or (APath = '') then
    Exit(False);
  if ABranch = '' then
    Result := RunRemote(['submodule', 'add', '--', AUrl, APath])
  else
    Result := RunRemote(['submodule', 'add', '-b', ABranch, '--', AUrl, APath]);
end;

function TGittanRepo.IsAncestor(const AAncestor, ADescendant: string): boolean;
var
  Output: string;
begin
  Result := (FRoot <> '') and
    RunGit(FRoot, ['merge-base', '--is-ancestor', AAncestor, ADescendant], Output);
end;

{ A trailer line is a token of letters and dashes, a colon and a space. }
function IsTrailerLine(const ALine: string): boolean;
var
  i: integer;
begin
  i := Pos(': ', ALine);
  Result := i > 1;
  if Result then
    for i := 1 to i - 1 do
      if not (ALine[i] in ['A'..'Z', 'a'..'z', '-']) then
        Exit(False);
end;

function WithCoAuthors(const AMessage: string; const ACoAuthors: array of string): string;
var
  Lines: TStringList;
  i, k, Last, Start: integer;
  Block, Known: boolean;
  Line: string;
begin
  Result := TrimRight(AMessage);
  if Length(ACoAuthors) = 0 then
    Exit;
  { A memo on Windows gives CRLF, and with a LineBreak of its own a
    list splits at that alone: the CRs would stay on the lines, and a
    trailer already there would not be found. }
  Result := StringReplace(Result, #13#10, #10, [rfReplaceAll]);
  Lines := TStringList.Create;
  try
    { LF on Windows too, as git writes a message. }
    Lines.LineBreak := #10;
    Lines.Text := Result;
    { Whether the last paragraph is trailers alone. }
    Last := Lines.Count - 1;
    Block := Last >= 0;
    i := Last;
    while (i >= 0) and (Trim(Lines[i]) <> '') do
    begin
      if not IsTrailerLine(Lines[i]) then
        Block := False;
      Dec(i);
    end;
    { The first paragraph is the subject, never a trailer block. }
    if i < 0 then
      Block := False;
    Start := i + 1;
    for i := 0 to High(ACoAuthors) do
    begin
      Line := 'Co-authored-by: ' + Trim(ACoAuthors[i]);
      { Already credited only in the trailers: the same line in the
        body, a paragraph above, is no trailer git reads. }
      Known := False;
      if Block then
        for k := Start to Lines.Count - 1 do
          if Lines[k] = Line then
            Known := True;
      if Known then
        Continue;
      if not Block then
      begin
        if Lines.Count > 0 then
          Lines.Add('');
        Block := True;
        Start := Lines.Count;
      end;
      Lines.Add(Line);
    end;
    Result := TrimRight(Lines.Text);
  finally
    Lines.Free;
  end;
end;

{ Runs a command that makes a commit, as the comment above says. AError
  keeps git's reason; AConflicts is set when it stopped with conflicts. }
function RunCommitting(ARepo: TGittanRepo; const ARoot: string;
  const AArgs: array of string; out AConflicts: boolean; out AError: string): boolean;
var
  Output, Ignored: string;
begin
  AConflicts := False;
  Result := RunGitEnv(ARoot, WithConflictStyle(ARoot, AArgs), ['GIT_EDITOR=:'], Output, AError);
  if Result then
    Exit;
  AConflicts := (ARepo.Operation <> '') and
    RunGitIn(ARoot, ['ls-files', '-u'], Output, Ignored) and (Trim(Output) <> '');
end;

function TGittanRepo.MergeRef(const ARef: string; out AConflicts: boolean;
  AWay: TGittanMergeWay): boolean;
var
  Err, Output, Ignored: string;
begin
  AConflicts := False;
  if FRoot = '' then
    Exit(False);
  case AWay of
    mwFastForward:
      Result := RunCommitting(Self, FRoot, ['merge', '--ff-only', ARef], AConflicts, Err);
    mwMergeCommit:
      Result := RunCommitting(Self, FRoot, ['merge', '--no-ff', '--no-edit', ARef], AConflicts, Err);
    mwSquash:
    begin
      ForgetSquashStale(GitDir);
      { A squash writes no MERGE_HEAD, so git is in the middle of
        nothing when it stops; the unmerged entries say it did. }
      Result := RunCommitting(Self, FRoot, ['merge', '--squash', ARef], AConflicts, Err);
      if not Result then
        AConflicts := RunGitIn(FRoot, ['ls-files', '-u'], Output, Ignored) and
          (Trim(Output) <> '');
    end;
    else
      Result := RunCommitting(Self, FRoot, ['merge', '--no-edit', ARef], AConflicts, Err);
  end;
  if not Result then
    FError := Err;
end;

{ rev-list counts the commits on ARef but not on HEAD; HEAD among ARef's
  ancestors means the branch has none of its own since they parted. }
function TGittanRepo.CommitsToMerge(const ARef: string; out ACount: integer;
  out AFastForward: boolean): boolean;
var
  Output: string;
begin
  ACount := 0;
  AFastForward := False;
  { A failed git keeps its own message in FError. }
  Result := (FRoot <> '') and RunGit(FRoot, ['rev-list', '--count', 'HEAD..' + ARef], Output);
  if not Result then
    Exit;
  Result := TryStrToInt(Trim(Output), ACount);
  if not Result then
    FError := 'git rev-list gave no count: ' + Trim(Output)
  else if ACount > 0 then
    AFastForward := IsAncestor('HEAD', ARef);
end;

{ --autostash puts the work tree's changes back after the rebase or pull,
  and a clash there leaves files in conflict with git's exit code still 0
  and git in the middle of nothing. }
function TGittanRepo.StashClashed: boolean;
var
  Output, Ignored: string;
begin
  Result := (Operation = '') and RunGitIn(FRoot, ['ls-files', '-u'], Output, Ignored) and
    (Trim(Output) <> '');
  if Result then
    FError := StashClashMessage;
end;

function TGittanRepo.FastForward(const ARef: string; out AConflicts: boolean): boolean;
var
  Err: string;
begin
  AConflicts := False;
  if FRoot = '' then
    Exit(False);
  Result := RunCommitting(Self, FRoot, ['merge', '--ff-only', '--autostash', ARef],
    AConflicts, Err);
  if not Result then
    FError := Err
  else if StashClashed then
  begin
    AConflicts := True;
    Result := False;
  end;
end;

function TGittanRepo.RebaseOnto(const AOnto: string; out AConflicts: boolean): boolean;
var
  Err: string;
begin
  AConflicts := False;
  if FRoot = '' then
    Exit(False);
  Result := RunCommitting(Self, FRoot, ['rebase', '--autostash', AOnto], AConflicts, Err);
  if not Result then
    FError := Err
  else if StashClashed then
  begin
    AConflicts := True;
    Result := False;
  end;
end;

{ ---------------------------------------------------------------------------
  Interactive rebase
  ---------------------------------------------------------------------------
  The todo list and the message files go in gittan-rebase in the git
  directory, where git keeps no files of its own and which stays where
  it is until the rebase is over, since an exec line reads a message
  file when its turn comes, maybe after a stop. The folder goes when a
  rebase ends: here, or in ContinueOperation, SkipOperation and
  AbortOperation. }
function TGittanRepo.RebaseFilesFolder: string;
begin
  Result := GitDir;
  if Result <> '' then
    Result := IncludeTrailingPathDelimiter(Result) + 'gittan-rebase';
end;

procedure TGittanRepo.CleanRebaseFiles;
var
  Folder: string;
  Info: TSearchRec;
begin
  Folder := RebaseFilesFolder;
  if (Folder = '') or not DirectoryExists(Folder) then
    Exit;
  Folder := IncludeTrailingPathDelimiter(Folder);
  if FindFirst(Folder + '*', faAnyFile, Info) = 0 then
  try
    repeat
      if (Info.Attr and faDirectory) = 0 then
        DeleteFile(Folder + Info.Name);
    until FindNext(Info) <> 0;
  finally
    FindClose(Info);
  end;
  RemoveDir(ExcludeTrailingPathDelimiter(Folder));
end;

{ The log is read as GraphCommits reads it, the body last since it may
  hold line breaks; the commits not on the upstream are the ones not
  pushed, so without an upstream none is. }
function TGittanRepo.RebaseSteps(const AOnto: string; out ASteps: TGittanRebaseSteps;
  out AMerges: boolean): boolean;
var
  Output, NotPushed: string;
  Records, Fields: TStringArray;
  i: integer;
  Seconds: int64;
  HasUpstream: boolean;
begin
  ASteps := nil;
  AMerges := False;
  Result := (FRoot <> '') and RunGit(FRoot, ['log', '--no-color', '--reverse', '-z',
    '--format=%H%x1f%P%x1f%h%x1f%an%x1f%ct%x1f%s%x1f%b', AOnto + '..HEAD'], Output);
  if not Result then
    Exit;
  HasUpstream := RunGit(FRoot, ['rev-list', AOnto + '..HEAD', '^@{upstream}'], NotPushed);
  Records := Output.Split([#0]);
  for i := 0 to High(Records) do
  begin
    Fields := Records[i].Split([#31]);
    if Length(Fields) < 7 then
      Continue;
    SetLength(ASteps, Length(ASteps) + 1);
    with ASteps[High(ASteps)] do
    begin
      Hash := Fields[0];
      if Pos(' ', Trim(Fields[1])) > 0 then
        AMerges := True;
      Short := Fields[2];
      Author := Fields[3];
      if TryStrToInt64(Fields[4], Seconds) then
        Date := UnixToDateTime(Seconds)
      else
        Date := 0;
      Subject := Fields[5];
      Body := TrimRight(Fields[6]);
      Pushed := HasUpstream and (Pos(Hash, NotPushed) = 0);
      Action := raPick;
      Message := OriginalMessage(ASteps[High(ASteps)]);
    end;
  end;
end;

{ Writes AText as it is to AFileName; false, rather than an exception,
  when it cannot. }
function WriteRebaseFile(const AFileName, AText: string): boolean;
begin
  try
    WriteBytes(AFileName, AText);
    Result := True;
  except
    Result := False;
  end;
end;

{ git runs the sequence editor through sh with the todo's path after
  it, so "cp <file>" writes the prepared list over it; cp is there on
  every platform git runs on, Git for Windows' sh included. A stop at
  an edit ends with exit code 0, so what git is in the middle of is
  read afterwards instead. }
function TGittanRepo.RebaseInteractive(const AOnto: string; const ASteps: TGittanRebaseSteps;
  out AConflicts, AStopped: boolean): boolean;
var
  Folder, Todo, Output, Err, Ignored: string;
  MsgFiles: TGittanRebaseFiles;
  i: integer;
begin
  AConflicts := False;
  AStopped := False;
  if FRoot = '' then
    Exit(False);
  if not CheckRebaseSteps(ASteps, FError) then
    Exit(False);
  Folder := RebaseFilesFolder;
  if Folder = '' then
    Exit(False);
  CleanRebaseFiles;
  Folder := IncludeTrailingPathDelimiter(Folder);
  Todo := BuildRebaseTodo(ASteps, Folder, MsgFiles);
  if not ForceDirectories(Folder) or not WriteRebaseFile(Folder + 'todo', Todo) then
  begin
    FError := Format('Could not write the rebase files in %s.', [Folder]);
    Exit(False);
  end;
  for i := 0 to High(MsgFiles) do
    if not WriteRebaseFile(Folder + MsgFiles[i].Name, MsgFiles[i].Text) then
    begin
      FError := Format('Could not write the rebase files in %s.', [Folder]);
      Exit(False);
    end;
  { missingCommitsCheck: the todo names every commit, a dropped one
    with drop, so one missing is one the list did not know of (a commit
    made after it was read), which git then refuses to lose. }
  Result := RunGitEnv(FRoot, WithConflictStyle(FRoot, ['-c', 'rebase.missingCommitsCheck=error',
    'rebase', '-i', '--autostash', '--empty=keep', AOnto]),
    ['GIT_SEQUENCE_EDITOR=cp ' + ShellQuote(Folder + 'todo'), 'GIT_EDITOR=:'], Output, Err);
  { The check stops before any commit with the rebase begun, waiting
    for --edit-todo: given up at once, the branch and the autostash as
    they were. }
  if not Result and (Pos('dropped accidentally', Err) > 0) and (Operation = 'rebasing') then
  begin
    RunGitIn(FRoot, ['rebase', '--abort'], Output, Ignored);
    CleanRebaseFiles;
    FError := 'The branch has commits the list did not have, made after it was read; ' +
      'nothing was rebased.';
    Exit(False);
  end;
  if Operation = 'rebasing' then
  begin
    AConflicts := RunGitIn(FRoot, ['ls-files', '-u'], Output, Ignored) and (Trim(Output) <> '');
    AStopped := not AConflicts;
    FError := ResolveReturns(Trim(Err));
    Exit(False);
  end;
  CleanRebaseFiles;
  if not Result then
    FError := Err
  else if StashClashed then
  begin
    AConflicts := True;
    Result := False;
  end;
end;

{ git appends each todo line it has done to "done" in the rebase's
  state, so the rebase stands at an edit when the last line is one;
  stopped-sha and amend are written for a conflicted fixup too. }
function TGittanRepo.RebaseStoppedAt: string;
var
  FileName, Line: string;
  Lines: TStringList;
  i: integer;
begin
  Result := '';
  if GitDir = '' then
    Exit;
  FileName := IncludeTrailingPathDelimiter(GitDir) + 'rebase-merge' + PathDelim + 'done';
  if not FileExists(FileName) then
    Exit;
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(FileName);
    for i := Lines.Count - 1 downto 0 do
    begin
      Line := Trim(Lines[i]);
      if Line = '' then
        Continue;
      if (Pos('edit ', Line) = 1) or (Pos('e ', Line) = 1) then
      begin
        Delete(Line, 1, Pos(' ', Line));
        Result := Trim(Copy(Line, 1, Pos(' ', Line + ' ') - 1));
      end;
      Exit;
    end;
  finally
    Lines.Free;
  end;
end;

{ rev-list counts the commits on HEAD but not on AOnto; those also on the
  upstream are the ones pushed. A branch without an upstream has pushed
  none. }
function TGittanRepo.CommitsToRebase(const AOnto: string; out ACount, APushed: integer): boolean;
var
  Output: string;
  NotPushed: integer;
begin
  ACount := 0;
  APushed := 0;
  Result := (FRoot <> '') and
    RunGit(FRoot, ['rev-list', '--count', AOnto + '..HEAD'], Output) and
    TryStrToInt(Trim(Output), ACount);
  if not Result or (ACount = 0) then
    Exit;
  if RunGit(FRoot, ['rev-list', '--count', AOnto + '..HEAD', '^@{upstream}'], Output) and
    TryStrToInt(Trim(Output), NotPushed) then
    APushed := ACount - NotPushed;
end;

function TGittanRepo.CherryPick(const AHash: string; out AConflicts: boolean): boolean;
var
  Err: string;
begin
  AConflicts := False;
  if FRoot = '' then
    Exit(False);
  Result := RunCommitting(Self, FRoot, ['cherry-pick', AHash], AConflicts, Err);
  if not Result then
    FError := Err;
end;

function TGittanRepo.RevertCommit(const AHash: string; out AConflicts: boolean): boolean;
var
  Err: string;
begin
  AConflicts := False;
  if FRoot = '' then
    Exit(False);
  Result := RunCommitting(Self, FRoot, ['revert', '--no-edit', AHash], AConflicts, Err);
  if not Result then
    FError := Err;
end;

function TGittanRepo.Reset(const AHash: string; AMode: TGittanResetMode): boolean;
const
  Flags: array[TGittanResetMode] of string = ('--soft', '--mixed', '--hard');
var
  Output: string;
begin
  Result := (FRoot <> '') and (AHash <> '') and
    RunGit(FRoot, ['reset', '-q', Flags[AMode], AHash], Output);
end;

{ ---------------------------------------------------------------------------
  Clean
  --------------------------------------------------------------------------- }

function UnquoteCPath(const APath: string): string;
var
  i, n: integer;
  C: char;
begin
  n := Length(APath);
  if (n < 2) or (APath[1] <> '"') or (APath[n] <> '"') then
    Exit(APath);
  Result := '';
  i := 2;
  while i < n do
  begin
    C := APath[i];
    if (C = '\') and (i + 1 < n) then
    begin
      Inc(i);
      C := APath[i];
      case C of
        'a': Result := Result + #7;
        'b': Result := Result + #8;
        't': Result := Result + #9;
        'n': Result := Result + #10;
        'v': Result := Result + #11;
        'f': Result := Result + #12;
        'r': Result := Result + #13;
        '0'..'3':
          if (i + 2 < n) and (APath[i + 1] in ['0'..'7']) and (APath[i + 2] in ['0'..'7']) then
          begin
            Result := Result + Chr((Ord(C) - 48) * 64 + (Ord(APath[i + 1]) - 48) * 8 +
              Ord(APath[i + 2]) - 48);
            Inc(i, 2);
          end
          else
            Result := Result + C;
        else
          Result := Result + C;
      end;
    end
    else
      Result := Result + C;
    Inc(i);
  end;
end;

procedure ParseCleanPreview(const AOutput: string; APaths: TStrings);
const
  Prefix = 'Would remove ';
var
  Lines: TStringList;
  i: integer;
begin
  APaths.Clear;
  Lines := TStringList.Create;
  try
    Lines.Text := AOutput;
    for i := 0 to Lines.Count - 1 do
      if (Copy(Lines[i], 1, Length(Prefix)) = Prefix) and (Length(Lines[i]) > Length(Prefix)) then
        APaths.Add(UnquoteCPath(Copy(Lines[i], Length(Prefix) + 1, MaxInt)));
  finally
    Lines.Free;
  end;
end;

function ParseTreeEntries(const AOutput, AFolder: string): TGittanTreeEntries;
var
  Fields: TStringList;
  Head: TStringArray;
  i, j, n, Tab: integer;
  E: TGittanTreeEntry;

  function Before(const A, B: TGittanTreeEntry): boolean;
  begin
    if (A.Kind = tkFolder) <> (B.Kind = tkFolder) then
      Result := A.Kind = tkFolder
    else
      Result := A.Name < B.Name;
  end;

begin
  Result := nil;
  Fields := TStringList.Create;
  try
    SplitNul(AOutput, Fields);
    SetLength(Result, Fields.Count);
    n := 0;
    for i := 0 to Fields.Count - 1 do
    begin
      Tab := Pos(#9, Fields[i]);
      if Tab = 0 then
        Continue;
      Head := Copy(Fields[i], 1, Tab - 1).Split([' '], TStringSplitOptions.ExcludeEmpty);
      if Length(Head) < 4 then
        Continue;
      E.Name := Copy(Fields[i], Tab + 1, MaxInt);
      if E.Name = '' then
        Continue;
      if AFolder = '' then
        E.Path := E.Name
      else
        E.Path := AFolder + '/' + E.Name;
      if Head[1] = 'tree' then
        E.Kind := tkFolder
      else if Head[1] = 'commit' then
        E.Kind := tkSubmodule
      else if Head[0] = '120000' then
        E.Kind := tkLink
      else if Head[1] = 'blob' then
        E.Kind := tkFile
      else
        Continue;
      E.Id := Head[2];
      E.Size := StrToInt64Def(Head[3], -1);
      E.Executable := Head[0] = '100755';
      { An insertion sort: git gives each folder's entries sorted
        already, so this only moves the folders up. }
      j := n;
      while (j > 0) and Before(E, Result[j - 1]) do
      begin
        Result[j] := Result[j - 1];
        Dec(j);
      end;
      Result[j] := E;
      Inc(n);
    end;
    SetLength(Result, n);
  finally
    Fields.Free;
  end;
end;

{ The tree is named as <commit>:<folder>, which with an empty folder is
  the commit's root tree, so the names come relative to the folder. }
function TGittanRepo.TreeEntries(const ACommit, AFolder: string;
  out AList: TGittanTreeEntries): boolean;
var
  Output: string;
begin
  AList := nil;
  if (FRoot = '') or (ACommit = '') then
    Exit(False);
  Result := RunGit(FRoot, ['ls-tree', '-l', '-z', ACommit + ':' + AFolder], Output);
  if Result then
    AList := ParseTreeEntries(Output, AFolder);
end;

const
  CleanFlags: array[TGittanCleanKind] of string = ('-d', '-dX', '-dx');

function TGittanRepo.CleanPreview(AKind: TGittanCleanKind; APaths: TStrings): boolean;
var
  Output: string;
begin
  APaths.Clear;
  Result := (FRoot <> '') and RunGit(FRoot, ['clean', '-n', CleanFlags[AKind]], Output);
  if Result then
    ParseCleanPreview(Output, APaths);
end;

{ git clean reads no pathspec file, so the paths go on the command line,
  a hundred at a time to stay under the length Windows allows. }
function TGittanRepo.Clean(AKind: TGittanCleanKind; APaths: TStrings): boolean;
const
  Batch = 100;
var
  Output: string;
  Args: array of string;
  i, n: integer;
begin
  if FRoot = '' then
    Exit(False);
  Result := True;
  i := 0;
  while Result and (i < APaths.Count) do
  begin
    n := APaths.Count - i;
    if n > Batch then
      n := Batch;
    SetLength(Args, 5 + n);
    Args[0] := '--literal-pathspecs';
    Args[1] := 'clean';
    Args[2] := '-f';
    Args[3] := CleanFlags[AKind];
    Args[4] := '--';
    n := 5;
    while (n < Length(Args)) and (i < APaths.Count) do
    begin
      Args[n] := APaths[i];
      Inc(n);
      Inc(i);
    end;
    Result := RunGit(FRoot, Args, Output);
  end;
end;

{ ---------------------------------------------------------------------------
  Patches
  ---------------------------------------------------------------------------
  A series from AOlder to ANewer is ANewer without AOlder's parents
  (rev-parse <commit>^@ lists them), so AOlder is in it. A root commit
  has none, and format-patch reads a lone commit as "since it", so
  ARoot asks it for everything from the start instead; log reads the
  lone commit as its whole history, the same commits. }
function TGittanRepo.PatchRange(const AOlder, ANewer: string; out ARevs: TStringArray;
  out ARoot: boolean): boolean;
var
  Output: string;
  Parents: TStringList;
  i: integer;
begin
  ARevs := nil;
  ARoot := False;
  if AOlder = '' then
  begin
    ARevs := ['-1', ANewer];
    Exit(True);
  end;
  Result := RunGit(FRoot, ['rev-parse', AOlder + '^@'], Output);
  if not Result then
    Exit;
  Parents := TStringList.Create;
  try
    Parents.Text := Trim(Output);
    SetLength(ARevs, 1 + Parents.Count);
    ARevs[0] := ANewer;
    for i := 0 to Parents.Count - 1 do
      ARevs[1 + i] := '^' + Trim(Parents[i]);
    ARoot := Parents.Count = 0;
  finally
    Parents.Free;
  end;
end;

function TGittanRepo.PatchCommits(const AOlder, ANewer: string;
  out ACommits: TGittanPatchCommits): boolean;
var
  Output: string;
  Revs, Args: TStringArray;
  FromStart: boolean;
  Lines: TStringList;
  Fields: TStringArray;
  i, n: integer;
begin
  ACommits := nil;
  if (FRoot = '') or (ANewer = '') or not PatchRange(AOlder, ANewer, Revs, FromStart) then
    Exit(False);
  Args := Concat(['log', '--no-merges', '--reverse', '--format=%H%x1f%h%x1f%s'], Revs);
  Result := RunGit(FRoot, Args, Output);
  if not Result then
    Exit;
  Lines := TStringList.Create;
  try
    Lines.Text := Output;
    SetLength(ACommits, Lines.Count);
    n := 0;
    for i := 0 to Lines.Count - 1 do
    begin
      Fields := Lines[i].Split([#31]);
      if Length(Fields) < 3 then
        Continue;
      ACommits[n].Hash := Fields[0];
      ACommits[n].Short := Fields[1];
      ACommits[n].Subject := Fields[2];
      Inc(n);
    end;
    SetLength(ACommits, n);
  finally
    Lines.Free;
  end;
end;

{ format-patch prints the name of every file it writes, a line each,
  relative to where git runs when the folder is: the folder is made
  absolute against the root first, so the names are too, whatever this
  process's current folder is. }
function TGittanRepo.FormatPatches(const AOlder, ANewer, AFolder: string;
  ACoverLetter: boolean; AFiles: TStrings): boolean;
var
  Output, Folder: string;
  Revs, Args: TStringArray;
  FromStart: boolean;
  Lines: TStringList;
  i: integer;
begin
  AFiles.Clear;
  if (FRoot = '') or (ANewer = '') or (AFolder = '') or
    not PatchRange(AOlder, ANewer, Revs, FromStart) then
    Exit(False);
  Folder := AFolder;
  if (ExtractFileDrive(Folder) = '') and not (Folder[1] in AllowDirectorySeparators) then
    Folder := IncludeTrailingPathDelimiter(FRoot) + Folder;
  Args := ['format-patch', '-o', Folder];
  if ACoverLetter then
    Args := Concat(Args, ['--cover-letter']);
  if FromStart then
    Args := Concat(Args, ['--root']);
  Result := RunGit(FRoot, Concat(Args, Revs), Output);
  if not Result then
    Exit;
  Lines := TStringList.Create;
  try
    Lines.Text := Output;
    for i := 0 to Lines.Count - 1 do
      if Trim(Lines[i]) <> '' then
        AFiles.Add(ExpandFileName(Trim(Lines[i])));
  finally
    Lines.Free;
  end;
end;

{ am applies the files one after the other and stops at the first that
  fails, so what went in is counted as the commits HEAD gained. apply is
  tried as it is first, since --3way implies --index and so refuses a
  file whose work tree differs from the index, as one changed but not
  staged does; the three-way merge is for a patch that does not fit. }
function TGittanRepo.ApplyPatches(AFiles: TStrings; ACommit: boolean;
  out AConflicts: boolean; out AApplied: integer): boolean;
var
  Output, Err, Before: string;
  Args: TStringArray;
  i: integer;
begin
  AConflicts := False;
  AApplied := 0;
  if (FRoot = '') or (AFiles.Count = 0) then
    Exit(False);
  if ACommit then
  begin
    if RunGit(FRoot, ['rev-parse', '--verify', '-q', 'HEAD'], Output) then
      Before := Trim(Output)
    else
      Before := '';
    Args := ['am', '--3way'];
    for i := 0 to AFiles.Count - 1 do
      Args := Concat(Args, [AFiles[i]]);
    Result := RunCommitting(Self, FRoot, Args, AConflicts, Err);
    if not Result then
      FError := Err;
    if Before = '' then
      Args := ['rev-list', '--count', 'HEAD']
    else
      Args := ['rev-list', '--count', Before + '..HEAD'];
    if RunGitIn(FRoot, Args, Output, Err) then
      AApplied := StrToIntDef(Trim(Output), 0);
    Exit;
  end;
  Result := True;
  for i := 0 to AFiles.Count - 1 do
  begin
    if not RunGitIn(FRoot, ['apply', AFiles[i]], Output, Err) then
    begin
      FError := Err;
      Result := False;
      { Applied with conflicts leaves them in the index, and fails. }
      if not RunGitIn(FRoot, ['apply', '--3way', AFiles[i]], Output, Err) then
      begin
        AConflicts := RunGitIn(FRoot, ['ls-files', '-u'], Output, Err) and
          (Trim(Output) <> '');
        if AConflicts then
          Inc(AApplied);
        Exit;
      end;
      Result := True;
    end;
    Inc(AApplied);
  end;
end;

function IsMailPatch(const AText: string): boolean;
var
  Lines: TStringList;
  i, Colon: integer;
  From, Subject: boolean;
  Line: string;
begin
  Result := False;
  Lines := TStringList.Create;
  try
    Lines.Text := AText;
    i := 0;
    while (i < Lines.Count) and (Trim(Lines[i]) = '') do
      Inc(i);
    if i >= Lines.Count then
      Exit;
    if Copy(Lines[i], 1, 5) = 'From ' then
      Exit(True);
    From := False;
    Subject := False;
    while (i < Lines.Count) and (Lines[i] <> '') do
    begin
      Line := LowerCase(Lines[i]);
      if Copy(Line, 1, 5) = 'from:' then
        From := True
      else if Copy(Line, 1, 8) = 'subject:' then
        Subject := True
      { A header line is a name, a colon and the value, or the value
        going on after white space; anything else ends the header. }
      else if not (Line[1] in [' ', #9]) then
      begin
        Colon := Pos(':', Line);
        if (Colon < 2) or (Pos(' ', Copy(Line, 1, Colon - 1)) > 0) then
          Break;
      end;
      Inc(i);
    end;
    Result := From and Subject;
  finally
    Lines.Free;
  end;
end;

function IsMailPatchFile(const AFileName: string): boolean;
const
  Probe = 8192;
var
  Stream: TFileStream;
  Text: string;
  n: integer;
begin
  Result := False;
  try
    Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
    try
      SetLength(Text, Probe);
      n := Stream.Read(Text[1], Probe);
      SetLength(Text, n);
    finally
      Stream.Free;
    end;
  except
    Exit;
  end;
  Result := IsMailPatch(Text);
end;

{ ---------------------------------------------------------------------------
  Conflicts
  --------------------------------------------------------------------------- }

{ The stages the index holds for APath while it is in conflict: 1 the
  base, 2 ours, 3 theirs; a side that deleted the file has none. }
function ConflictStages(const ARoot, APath: string): string;
var
  Output, Err, Entry: string;
  Fields: TStringList;
  Tab: integer;
begin
  Result := '';
  if not RunGitIn(ARoot, ['--literal-pathspecs', 'ls-files', '-u', '-z', '--', APath],
    Output, Err) then
    Exit;
  Fields := TStringList.Create;
  try
    SplitNul(Output, Fields);
    for Entry in Fields do
    begin
      { "<mode> <id> <stage>\t<path>" }
      Tab := Pos(#9, Entry);
      if Tab > 1 then
        Result := Result + Entry[Tab - 1];
    end;
  finally
    Fields.Free;
  end;
end;

function TGittanRepo.ResolveConflict(const APath: string; ASide: TGittanConflictSide): boolean;
var
  Output, Stages: string;
  Ours: boolean;
begin
  if FRoot = '' then
    Exit(False);
  Ours := ASide = csMine;
  if Operation = 'rebasing' then
    Ours := not Ours;
  Stages := ConflictStages(FRoot, APath);
  if (Ours and (Pos('2', Stages) = 0)) or (not Ours and (Pos('3', Stages) = 0)) then
    Exit(RunGit(FRoot, ['--literal-pathspecs', 'rm', '-q', '--', APath], Output));
  if Ours then
    Result := RunGit(FRoot, ['--literal-pathspecs', 'checkout', '--ours', '--', APath], Output)
  else
    Result := RunGit(FRoot, ['--literal-pathspecs', 'checkout', '--theirs', '--', APath], Output);
  Result := Result and RunGit(FRoot, ['--literal-pathspecs', 'add', '--', APath], Output);
end;

function TGittanRepo.MarkResolved(const APath: string): boolean;
var
  Output: string;
begin
  if FRoot = '' then
    Exit(False);
  if FileExists(FullPath(APath)) or DirectoryExists(FullPath(APath)) then
    Result := RunGit(FRoot, ['--literal-pathspecs', 'add', '--', APath], Output)
  else
    Result := RunGit(FRoot, ['--literal-pathspecs', 'rm', '-q', '--', APath], Output);
end;

function TGittanRepo.Unresolve(const APath: string): boolean;
var
  Output, Path, Version: string;
  Major, Minor: integer;
begin
  if FRoot = '' then
    Exit(False);
  { --unresolve takes every argument after it as a path, "--" too in
    older git (Apple's on macOS 14: "--: not in our branch"), so a path
    that looks like an option goes after "./" instead. }
  Path := APath;
  if Copy(Path, 1, 1) = '-' then
    Path := './' + Path;
  if not RunGit(FRoot, ['update-index', '--unresolve', Path], Output) then
  begin
    { Before 2.42 git brought back only a path the index still has, not
      one resolved as deleted. }
    if not FileExists(IncludeTrailingPathDelimiter(FRoot) + SetDirSeparators(APath)) and
      GitVersion(Version, Major, Minor) and ((Major < 2) or ((Major = 2) and (Minor < 42))) then
      FError := Format('git %s cannot bring back the conflict of a file resolved as deleted; ' +
        'git 2.42 and later can', [Version]);
    Exit(False);
  end;
  { git says nothing when it has no stages kept for the path. }
  Result := ConflictStages(FRoot, APath) <> '';
  if not Result then
    FError := 'git kept no conflict to bring back';
end;

{ The command of the operation in progress, '' for none (or bisect,
  which has no --continue). }
function OperationCommand(const AOperation: string): string;
begin
  if AOperation = 'merging' then
    Result := 'merge'
  else if AOperation = 'rebasing' then
    Result := 'rebase'
  else if AOperation = 'applying patches' then
    Result := 'am'
  else if AOperation = 'cherry-picking' then
    Result := 'cherry-pick'
  else if AOperation = 'reverting' then
    Result := 'revert'
  else
    Result := '';
end;

{ git runs the editor through the shell; ":" does nothing there and
  leaves the message git prepared, on every platform. }
function TGittanRepo.ContinueOperation: boolean;
var
  Command, Output, Err: string;
begin
  Command := OperationCommand(Operation);
  if (FRoot = '') or (Command = '') then
  begin
    FError := 'Git is not in the middle of anything to continue.';
    Exit(False);
  end;
  { git add -u would take a file still in conflict, markers and all, as
    resolved. }
  if not RunGit(FRoot, ['ls-files', '-u'], Output) then
    Exit(False);
  if Trim(Output) <> '' then
  begin
    FError := 'Resolve the conflicts first.';
    Exit(False);
  end;
  if not RunGit(FRoot, ['add', '-u'], Output) then
    Exit(False);
  Result := RunGitEnv(FRoot, WithConflictStyle(FRoot, [Command, '--continue']), ['GIT_EDITOR=:'],
    Output, Err);
  if Result then
  begin
    if Operation = '' then
      CleanRebaseFiles;
    Exit;
  end;
  FError := Err;
  { Stopped at a later commit with conflicts of its own: going on worked. }
  Result := (Operation <> '') and RunGit(FRoot, ['ls-files', '-u'], Output) and
    (Trim(Output) <> '');
end;

function TGittanRepo.ContinueExtras: TStringArray;
var
  Output, Err, Entry: string;
  Fields, Resolved: TStringList;
  Tab: integer;
begin
  Result := nil;
  if FRoot = '' then
    Exit;
  Fields := TStringList.Create;
  Resolved := TStringList.Create;
  try
    Resolved.Sorted := True;
    Resolved.Duplicates := dupIgnore;
    Resolved.CaseSensitive := True;
    if not RunGitIn(FRoot, ['ls-files', '--resolve-undo', '-z'], Output, Err) then
      Exit;
    SplitNul(Output, Fields);
    for Entry in Fields do
    begin
      { "<mode> <id> <stage>\t<path>", one line for each stage kept }
      Tab := Pos(#9, Entry);
      if Tab > 0 then
        Resolved.Add(Copy(Entry, Tab + 1, MaxInt));
    end;
    if Resolved.Count = 0 then
      Exit;
    if not RunGitIn(FRoot, ['diff', '--name-only', '-z'], Output, Err) then
      Exit;
    Fields.Clear;
    SplitNul(Output, Fields);
    Fields.Sort;
    for Entry in Fields do
      if Resolved.IndexOf(Entry) < 0 then
      begin
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := Entry;
      end;
  finally
    Resolved.Free;
    Fields.Free;
  end;
end;

{ What the operation ACommand is stopped at: the commit of a rebase,
  cherry-pick or revert (git's pseudo ref), the number of the patch of
  an am; '' when it cannot be told. }
function TGittanRepo.StoppedAt(const ACommand: string): string;
var
  Ref, Output, Err, FileName: string;
  Lines: TStringList;
begin
  Result := '';
  if ACommand = 'rebase' then
    Ref := 'REBASE_HEAD'
  else if ACommand = 'cherry-pick' then
    Ref := 'CHERRY_PICK_HEAD'
  else if ACommand = 'revert' then
    Ref := 'REVERT_HEAD'
  else
    Ref := '';
  if Ref <> '' then
  begin
    if RunGitIn(FRoot, ['rev-parse', '-q', '--verify', Ref], Output, Err) then
      Result := Trim(Output);
    Exit;
  end;
  FileName := IncludeTrailingPathDelimiter(GitDir) + 'rebase-apply' + PathDelim + 'next';
  if (ACommand <> 'am') or not FileExists(FileName) then
    Exit;
  Lines := TStringList.Create;
  try
    try
      Lines.LoadFromFile(FileName);
      Result := Trim(Lines.Text);
    except
      Result := '';
    end;
  finally
    Lines.Free;
  end;
end;

function TGittanRepo.SkipOperation: boolean;
var
  Command, Output, Err, Was, Stopped: string;
begin
  Command := OperationCommand(Operation);
  if (FRoot = '') or (Command = '') or (Command = 'merge') then
  begin
    FError := 'There is no commit to skip.';
    Exit(False);
  end;
  Was := StoppedAt(Command);
  Result := RunGitEnv(FRoot, WithConflictStyle(FRoot, [Command, '--skip']), ['GIT_EDITOR=:'],
    Output, Err);
  if Result then
  begin
    if Operation = '' then
      CleanRebaseFiles;
    Exit;
  end;
  { Stopped at a later commit with conflicts of its own: skipping
    worked. A skip git refused (a lock, a hook) is still at the commit
    it was at, with that one's conflicts. }
  if Operation <> '' then
  begin
    Stopped := StoppedAt(Command);
    Result := (Stopped <> '') and (Stopped <> Was) and RunGit(FRoot, ['ls-files', '-u'], Output) and
      (Trim(Output) <> '');
  end;
  FError := Err;
end;

function TGittanRepo.AbortOperation: boolean;
var
  Command, Output: string;
begin
  Command := OperationCommand(Operation);
  { A squash merge has no MERGE_HEAD, so merge --abort refuses it;
    reset --merge takes back what it staged, its conflicts too, keeps
    the changes that were there before it and removes git's message. }
  if (FRoot <> '') and (Command = '') and SquashPending then
    Exit(RunGit(FRoot, ['reset', '--merge'], Output));
  if (FRoot = '') or (Command = '') then
  begin
    FError := 'Git is not in the middle of anything to abort.';
    Exit(False);
  end;
  Result := RunGit(FRoot, [Command, '--abort'], Output);
  if Result then
    CleanRebaseFiles;
end;

function TGittanRepo.QuitOperation: boolean;
var
  Command, Output: string;
begin
  Command := OperationCommand(Operation);
  if (FRoot = '') or (Command = '') or (Command = 'merge') then
  begin
    FError := 'Git is not in the middle of anything to forget.';
    Exit(False);
  end;
  Result := RunGit(FRoot, [Command, '--quit'], Output);
  if Result then
    CleanRebaseFiles;
end;

{ The comment lines git wrote start with core.commentString or
  core.commentChar, # when neither is set. "auto" has git pick a
  character the message does not start a line with, which cannot be
  told afterwards; # stands in then. }
function TGittanRepo.MergeMessage: string;
var
  Dir, FileName, Line, Comment: string;
  Lines: TStringList;
begin
  Result := '';
  Dir := GitDir;
  if Dir = '' then
    Exit;
  FileName := IncludeTrailingPathDelimiter(Dir) + 'MERGE_MSG';
  if not FileExists(FileName) then
  begin
    FileName := IncludeTrailingPathDelimiter(Dir) + 'SQUASH_MSG';
    if SquashStale(Dir) then
      Exit;
  end;
  if not FileExists(FileName) then
    Exit;
  if not RunGit(FRoot, ['config', '--get', 'core.commentString'], Comment) and
    not RunGit(FRoot, ['config', '--get', 'core.commentChar'], Comment) then
    Comment := '';
  Comment := TrimRight(Comment);
  if (Comment = '') or (Comment = 'auto') then
    Comment := '#';
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(FileName);
    for Line in Lines do
      if not Line.StartsWith(Comment) then
        Result := Result + Line + #10;
  finally
    Lines.Free;
  end;
  Result := Trim(Result);
end;

function TGittanRepo.SquashPending: boolean;
var
  Dir, Output, Err: string;
begin
  Dir := GitDir;
  if (Dir = '') or not FileExists(IncludeTrailingPathDelimiter(Dir) + 'SQUASH_MSG') or
    (Operation <> '') or SquashStale(Dir) then
    Exit(False);
  { diff --quiet fails with a staged change, an unmerged file too. }
  Result := not RunGitIn(FRoot, ['diff', '--cached', '--quiet'], Output, Err);
  { Nothing staged: the squash's changes were stashed or discarded and
    git left its file. It is no longer gone by, or work staged later
    would pass for the squash, with its message and an Abort that resets
    it. The file stays for git, as this is asked at every poll. }
  if not Result then
    SetSquashStale(Dir);
end;

function TGittanRepo.HeadMessage(out AMessage: string): boolean;
begin
  AMessage := '';
  Result := (FRoot <> '') and RunGit(FRoot, ['log', '-1', '--format=%B', 'HEAD'], AMessage);
  if Result then
    AMessage := TrimRight(AMessage)
  else
    AMessage := '';
end;

function TGittanRepo.HeadPaths(AList: TStrings): boolean;
var
  Output: string;
begin
  AList.Clear;
  Result := FRoot <> '';
  if not Result then
    Exit;
  { Against the first parent by name: --diff-merges=first-parent needs
    git 2.31, and -m lists a merge against each parent. }
  if RunGit(FRoot, ['rev-parse', '--verify', '--quiet', 'HEAD^'], Output) then
    Result := RunGit(FRoot, ['diff-tree', '-r', '-z', '--name-only', '--no-renames',
      'HEAD^', 'HEAD'], Output)
  else
    Result := RunGit(FRoot, ['diff-tree', '-r', '-z', '--name-only', '--no-renames',
      '--no-commit-id', '--root', 'HEAD'], Output);
  if Result then
    SplitNul(Output, AList);
end;

function TGittanRepo.PathsBetween(const AFrom, ATo: string; AList: TStrings): boolean;
var
  Output: string;
begin
  AList.Clear;
  Result := (FRoot <> '') and (AFrom <> '') and (ATo <> '') and
    { A gitlink that moved is listed whatever .gitmodules' ignore says:
      that is how it is shown, not whether the commits differ there. }
    RunGit(FRoot, ['diff-tree', '-r', '-z', '--name-only', '--no-renames',
      '--ignore-submodules=none', AFrom, ATo], Output);
  if Result then
    SplitNul(Output, AList);
end;

{ Against HEAD the list is git status itself. Against another base it is
  `git diff --name-status` turned into the same "XY path" shape, with the
  letter in the work tree column, plus the untracked files from git
  status, which no diff lists (unless WholeTree is set). Untracked files are asked for one by one
  (--untracked-files=all): by default git folds a directory of them into
  a single "dir/" entry, which no diff or numstat can say anything
  about. Both are read with -z: a path with a space,
  a quote or a control character is quoted C-style in the line form, but
  comes as it is between NULs. A status entry is "XY path"; a rename or
  copy (R or C in either column) is followed by the old path as a field
  of its own, which is dropped. A name-status entry is two fields, the
  letter and the path (renames are off, so there is no third). }
function TGittanRepo.Files(AList: TStrings): boolean;
var
  Output: string;
begin
  AList.Clear;
  if FRoot = '' then
    Exit(False);
  Result := RunGit(FRoot, ['ls-files', '-z', '--cached', '--others',
    '--exclude-standard'], Output);
  if Result then
    SplitNul(Output, AList);
end;

function TGittanRepo.TrackedFiles(AList: TStringList): boolean;
var
  Output: string;
begin
  AList.Clear;
  AList.Sorted := False;
  AList.CaseSensitive := True;
  if FRoot = '' then
    Exit(False);
  Result := RunGit(FRoot, ['ls-files', '-z', '--cached'], Output);
  if Result then
    SplitNul(Output, AList);
  AList.Sorted := True;
end;

function TGittanRepo.NearestTag(out AName: string): boolean;
var
  Output: string;
begin
  AName := '';
  Result := (FRoot <> '') and RunGit(FRoot, ['describe', '--tags', '--abbrev=0'], Output);
  if Result then
    AName := Trim(Output);
  Result := AName <> '';
end;

{ git grep exits with 1 and says nothing when no row matched, which
  RunGit reports as a failure without a message. }
function TGittanRepo.Grep(AWords: TStrings; AIgnoreCase: boolean; out AOutput: string): boolean;
var
  Args: array of string;
  i, n: integer;
begin
  AOutput := '';
  if (FRoot = '') or (AWords.Count = 0) then
    Exit(False);
  SetLength(Args, 11 + 2 * AWords.Count);
  Args[0] := 'grep';
  Args[1] := '-z';
  Args[2] := '-n';
  Args[3] := '-w';
  Args[4] := '-F';
  Args[5] := '-I';
  Args[6] := '--untracked';
  { color.ui or color.grep set to always would color the matches. }
  Args[7] := '--no-color';
  n := 8;
  if AIgnoreCase then
  begin
    Args[n] := '-i';
    Inc(n);
  end;
  for i := 0 to AWords.Count - 1 do
  begin
    Args[n] := '-e';
    Args[n + 1] := AWords[i];
    Inc(n, 2);
  end;
  Args[n] := '--';
  Args[n + 1] := '.';
  SetLength(Args, n + 2);
  Result := RunGit(FRoot, Args, AOutput);
  if not Result and (FError = '') then
    Result := True;
end;

function TGittanRepo.ChangedFiles(AList: TStrings; ASources: TStrings): boolean;
var
  Output, Entry: string;
  Fields, Removed: TStringList;
  i: integer;
begin
  AList.Clear;
  if ASources <> nil then
    ASources.Clear;
  if FRoot = '' then
    Exit(False);
  Fields := TStringList.Create;
  Removed := TStringList.Create;
  try
    Removed.CaseSensitive := True;
    Removed.Sorted := True;
    { Between two commits the work tree has no say, so git status is
      not asked; nor for the whole tree, where the diff lists the
      untracked files itself. }
    if not IsRange and not WholeTreeActive then
    begin
      Result := RunGit(FRoot, ['status', '--porcelain', '-z',
        '--untracked-files=all'], Output);
      if not Result then
        Exit;
      SplitNul(Output, Fields);
      i := 0;
      while i < Fields.Count do
      begin
        Entry := Fields[i];
        Inc(i);
        if Length(Entry) < 4 then
          Continue;
        if (Entry[1] in ['R', 'C']) or (Entry[2] in ['R', 'C']) then
        begin
          if (ASources <> nil) and (i < Fields.Count) then
            ASources.Add(Copy(Entry, 4, MaxInt) + #0 + Fields[i]);
          Inc(i);
        end;
        { A file git rm --cached took out of the index is listed once,
          as the deletion to commit, not also as untracked (those come
          last). }
        if Entry[1] = 'D' then
          Removed.Add(Copy(Entry, 4, MaxInt))
        else if (Copy(Entry, 1, 2) = '??') and (Removed.IndexOf(Copy(Entry, 4, MaxInt)) >= 0) then
          Continue;
        if (FBase = '') or (Copy(Entry, 1, 2) = '??') then
          AList.Add(Entry);
      end;
      if FBase = '' then
        Exit;
    end;
    Result := RunDiff(['--name-status', '--no-renames', '-z'], Output);
    if not Result then
      Exit;
    SplitNul(Output, Fields);
    i := 0;
    while i + 1 < Fields.Count do
    begin
      if Fields[i] <> '' then
        AList.Add(' ' + Fields[i][1] + ' ' + Fields[i + 1]);
      Inc(i, 2);
    end;
  finally
    Fields.Free;
    Removed.Free;
  end;
end;

class function TGittanRepo.StageFlags(const AStatus: string): integer;
begin
  Result := 0;
  if ((Length(AStatus) >= 1) and (AStatus[1] in ['?', '!'])) or
    (ChangeKind(AStatus) = ckConflict) then
    Exit;
  if (Length(AStatus) >= 1) and (AStatus[1] <> ' ') then
    Result := Result or flagStaged;
  if (Length(AStatus) >= 2) and (AStatus[2] <> ' ') then
    Result := Result or flagUnstaged;
end;

function TGittanRepo.ChangedPaths(AList: TStrings; ASources: TStrings): boolean;
var
  i: integer;
begin
  Result := ChangedFiles(AList, ASources);
  if not Result then
    Exit;
  for i := 0 to AList.Count - 1 do
  begin
    AList.Objects[i] := TObject(PtrUInt(Ord(ChangeKind(Copy(AList[i], 1, 2))) +
      StageFlags(Copy(AList[i], 1, 2))));
    AList[i] := Copy(AList[i], 4, MaxInt);
  end;
end;

{ Git's own heuristic: a NUL byte in the first 8000 bytes makes a file
  binary. A text file has one line per line feed, plus an unterminated last
  line. A file gone or unreadable since git listed it counts nothing. }
procedure CountNewFile(const AFileName: string; var AStat: TGittanFileStat);
const
  Probe = 8000;
var
  Stream: TFileStream;
  Buffer: array[0..4095] of byte;
  Got, i, Seen: integer;
  LastByte: byte;
begin
  AStat.Added := 0;
  AStat.Deleted := 0;
  AStat.Binary := False;
  try
    Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
    try
      Seen := 0;
      LastByte := 10;
      repeat
        Got := Stream.Read(Buffer, SizeOf(Buffer));
        for i := 0 to Got - 1 do
        begin
          if (Buffer[i] = 0) and (Seen + i < Probe) then
          begin
            AStat.Binary := True;
            AStat.Added := 0;
            Exit;
          end;
          if Buffer[i] = 10 then
            Inc(AStat.Added);
        end;
        if Got > 0 then
          LastByte := Buffer[Got - 1];
        Inc(Seen, Got);
      until Got = 0;
      if (Seen > 0) and (LastByte <> 10) then
        Inc(AStat.Added);
    finally
      Stream.Free;
    end;
  except
    AStat.Added := 0;
    AStat.Binary := False;
  end;
end;

function IsBinaryFile(const AFileName: string): boolean;
const
  Probe = 8000;
var
  Stream: TFileStream;
  Buffer: array[0..Probe - 1] of byte;
  Got, i: integer;
begin
  Result := False;
  try
    Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
    try
      Got := Stream.Read(Buffer, SizeOf(Buffer));
      for i := 0 to Got - 1 do
        if Buffer[i] = 0 then
          Exit(True);
    finally
      Stream.Free;
    end;
  except
    Result := False;
  end;
end;

{ A numstat entry is "added<tab>deleted<tab>path", with "-" for both counts
  of a binary file. Renames are turned off so the new path of a rename gets
  its counts; the old path is not in the list and is skipped. The counts
  are against HEAD, so staged and unstaged changes are both in. }
function TGittanRepo.ChangeStats(out AStats: TGittanFileStats): boolean;
var
  Paths, Num, ByPath: TStringList;
  Output, Entry, Path, Counts, FileName: string;
  i, Tab1, Tab2, Idx: integer;
begin
  AStats := nil;
  Paths := TStringList.Create;
  Num := TStringList.Create;
  { The paths sorted, each with its index in AStats, so the counts of
    thousands of changed files are not each looked for from the top. }
  ByPath := TStringList.Create;
  Inc(FIndexPass);
  try
    Paths.CaseSensitive := True;
    Result := ChangedPaths(Paths);
    if not Result then
      Exit;
    ByPath.CaseSensitive := True;
    ByPath.Duplicates := dupIgnore;
    ByPath.Sorted := True;
    SetLength(AStats, Paths.Count);
    for i := 0 to Paths.Count - 1 do
    begin
      ByPath.AddObject(Paths[i], TObject(PtrInt(i)));
      AStats[i] := Default(TGittanFileStat);
      AStats[i].Path := Paths[i];
      AStats[i].Kind := TGittanChangeKind(PtrUInt(Paths.Objects[i]) and 15);
      AStats[i].Staged := PtrUInt(Paths.Objects[i]) and flagStaged <> 0;
      AStats[i].Unstaged := PtrUInt(Paths.Objects[i]) and flagUnstaged <> 0;
    end;
    RunDiff(['--numstat', '--no-renames', '-z'], Output);
    SplitNul(Output, Num);
    for Entry in Num do
    begin
      Tab1 := Pos(#9, Entry);
      if Tab1 = 0 then
        Continue;
      Tab2 := Pos(#9, Entry, Tab1 + 1);
      if Tab2 = 0 then
        Continue;
      Path := Copy(Entry, Tab2 + 1, MaxInt);
      if not ByPath.Find(Path, Idx) then
        Continue;
      Idx := PtrInt(ByPath.Objects[Idx]);
      Counts := Copy(Entry, 1, Tab1 - 1);
      if Counts = '-' then
        AStats[Idx].Binary := True
      else
      begin
        AStats[Idx].Added := StrToIntDef(Counts, 0);
        AStats[Idx].Deleted := StrToIntDef(Copy(Entry, Tab1 + 1, Tab2 - Tab1 - 1), 0);
      end;
    end;
    for i := 0 to High(AStats) do
      if AStats[i].Kind = ckUntracked then
      begin
        FileName := FullPath(AStats[i].Path);
        if FileExists(FileName) and not DirectoryExists(FileName) then
          CountNewFile(FileName, AStats[i]);
      end;
  finally
    Dec(FIndexPass);
    if FIndexPass = 0 then
      FIndexAdded := False;
    ByPath.Free;
    Num.Free;
    Paths.Free;
  end;
end;

{ One pass over git for everything the views read, so a watcher thread can
  gather it and hand the record to the main thread, which then only draws.
  The changed files decide Ok; branch and the rest are read regardless and
  filled in as far as git answered, as LoadRepository used to do call by
  call. }
function TGittanRepo.Snapshot(out ASnap: TGittanRepoSnapshot): boolean;
var
  List: TStringList;
  Pair, DefaultId, Output: string;
begin
  ASnap := Default(TGittanRepoSnapshot);
  ASnap.Ok := ChangeStats(ASnap.Stats);
  if not ASnap.Ok then
    ASnap.Error := FError;
  ASnap.Branch := Branch(ASnap.Detached);
  ASnap.Head := CommitId('HEAD');
  ASnap.DefaultBranch := DefaultBranch;
  if not MergeBase(ASnap.DefaultBranch, ASnap.MergeBase) then
    ASnap.MergeBase := '';
  ASnap.HasUpstream := AheadBehind(ASnap.Ahead, ASnap.Behind);
  if ASnap.HasUpstream and not ASnap.Detached then
  begin
    ASnap.UpstreamName := Upstream(ASnap.Branch);
    ASnap.PushName := PushName(ASnap.Branch);
  end;
  ASnap.DefaultConflicts := -1;
  if not ASnap.Detached then
    ASnap.BehindDefault := BehindDefault(ASnap.Branch, ASnap.DefaultBranch);
  if ASnap.BehindDefault > 0 then
  begin
    { The two commits are merged by id, so what is cached is what was
      merged though HEAD or the branch moves meanwhile. }
    DefaultId := CommitId(ASnap.DefaultBranch);
    if (ASnap.Head = '') or (DefaultId = '') then
      Pair := ''
    else
      Pair := ASnap.Head + ' ' + DefaultId;
    if (Pair <> '') and (Pair = FConflictsOf) then
    begin
      ASnap.DefaultConflicts := FConflicts;
      ASnap.DefaultConflictPaths := Copy(FConflictPaths);
      ASnap.DefaultNoChanges := FNoChanges;
    end
    else
    begin
      ASnap.DefaultConflicts := MergeConflicts(DefaultId, ASnap.DefaultConflictPaths, ASnap.Head);
      { --quiet exits with 1 when there are changes; a failure counts as
        changes too. }
      ASnap.DefaultNoChanges := (Pair <> '') and RunGit(FRoot, ['diff', '--quiet',
        '--no-ext-diff', ASnap.Head + '...' + DefaultId], Output);
      FNoChanges := ASnap.DefaultNoChanges;
      { A failure (-1) may be git's of the moment, so it is asked again. }
      if ASnap.DefaultConflicts >= 0 then
        FConflictsOf := Pair
      else
        FConflictsOf := '';
      FConflicts := ASnap.DefaultConflicts;
      FConflictPaths := Copy(ASnap.DefaultConflictPaths);
    end;
  end;
  if ASnap.HasUpstream or ASnap.Detached or (RemoteFor('') = '') then
    ASnap.NotOnRemote := -1
  else
    ASnap.NotOnRemote := NotOnRemotes;
  ASnap.Rewritten := ASnap.HasUpstream and not ASnap.Detached and (ASnap.Ahead > 0) and
    (ASnap.Behind > 0) and UpstreamInReflog(ASnap.Branch);
  ASnap.Operation := Operation;
  ASnap.SquashPending := SquashPending;
  if ASnap.Operation = 'rebasing' then
    ASnap.RebaseBranch := RebaseBranch;
  if ASnap.Operation = 'bisecting' then
    BisectState(ASnap.Bisect)
  else
    ASnap.Bisect.Left := -1;
  Stashes(ASnap.Stashes);
  if ASnap.Ok and (Length(ASnap.Stats) = 0) then
    RecentCommits(ASnap.Recent);
  List := TStringList.Create;
  try
    Refs(List);
    ASnap.Refs := List.ToStringArray;
  finally
    List.Free;
  end;
  ASnap.RemoteUrls := ResolvedRemoteUrlsIn(FRoot);
  ASnap.IssueTracker := IssueTrackerIn(FRoot);
  { No key is a failure of git config, and no git flow. }
  if not RunGit(FRoot, ['config', '--get-regexp', '^gitflow\.'], ASnap.FlowConfig) then
    ASnap.FlowConfig := '';
  ReadRefState(ASnap.RefState);
  Result := ASnap.Ok;
end;

{ for-each-ref marks the branch HEAD is on (%(HEAD)), whose tip is
  HEAD's commit; symbolic-ref and rev-parse are asked only when none is
  marked, HEAD detached or before the first commit. symbolic-ref fails
  while HEAD is detached, and the reflog before the first commit;
  neither makes the state unreadable. }
function TGittanRepo.ReadRefState(out AState: TGittanRefState): boolean;
var
  Output: string;
  Lines: TStringList;
  i, Count, n: integer;
  Line: string;
begin
  AState := Default(TGittanRefState);
  if FRoot = '' then
    Exit(False);
  if not RunGit(FRoot, ['for-each-ref', '--format=%(objectname) %(refname) %(HEAD)',
    'refs/heads'], Output) then
    Exit(False);
  Lines := TStringList.Create;
  try
    Lines.Text := Output;
    for i := 0 to Lines.Count - 1 do
    begin
      Line := TrimRight(Lines[i]);
      if (Length(Line) > 2) and (Copy(Line, Length(Line) - 1, 2) = ' *') then
      begin
        SetLength(Line, Length(Line) - 2);
        AState.Head := Copy(Line, 1, Pos(' ', Line) - 1);
        AState.Branch := Copy(Line, Pos(' ', Line) + 1, MaxInt);
      end;
      Lines[i] := Line;
    end;
    AState.Tips := ParseBranchTips(Lines.Text);
  finally
    Lines.Free;
  end;
  if Pos('refs/heads/', AState.Branch) = 1 then
    Delete(AState.Branch, 1, Length('refs/heads/'))
  else
  begin
    AState.Branch := '';
    AState.Head := '';
    if RunGit(FRoot, ['symbolic-ref', '-q', 'HEAD'], Output) then
    begin
      AState.Branch := Trim(Output);
      if Pos('refs/heads/', AState.Branch) = 1 then
        Delete(AState.Branch, 1, Length('refs/heads/'));
    end;
    AState.Head := CommitId('HEAD');
  end;
  { Enough entries to look past the resets of a few stashes; when every
    one read is such a reset, the move is further back and more are
    read. }
  Count := 20;
  while RunGit(FRoot, ['reflog', '-n', IntToStr(Count), '--format=%H %gs', 'HEAD'], Output) do
  begin
    AState.Move := ParseHeadMove(Output, AState.Head);
    n := 0;
    for i := 1 to Length(Output) do
      if Output[i] = #10 then
        Inc(n);
    if not AnsiStartsStr('reset:', AState.Move) or (Count >= 2000) or (n < Count) then
      Break;
    Count := Count * 10;
  end;
  AState.Valid := True;
  Result := True;
end;

{ What reset --keep to ATarget, which git refused, would have done,
  when the work tree already holds ATarget's content in every file HEAD
  and ATarget differ in: as a soft or mixed reset from ATarget leaves it,
  whose files git counts as local changes ("not uptodate", "untracked
  file would be overwritten"). HEAD moves to ATarget and those files'
  index entries with it; the rest of the index and the work tree stay.
  False, with git's refusal kept in Error, when a file differs. }
function TGittanRepo.ResetToWorkTree(const ATarget: string): boolean;
var
  Refusal, Output, Index, ListFile, Head, Target: string;
  Fields, Paths, Gone, Changed, Staged: TStringList;
  i: integer;
begin
  Result := False;
  Refusal := FError;
  Fields := TStringList.Create;
  Paths := TStringList.Create;
  Gone := TStringList.Create;
  Changed := TStringList.Create;
  Staged := TStringList.Create;
  { Git's paths: Foo is not foo. }
  Changed.CaseSensitive := True;
  Staged.CaseSensitive := True;
  Index := TempFileName('gittan-undo-index');
  ListFile := TempFileName('gittan-undo-paths');
  try
    if not RunGit(FRoot, ['diff', '--name-status', '-z', '--no-renames', 'HEAD', ATarget],
      Output) then
      Exit;
    SplitNul(Output, Fields);
    i := 0;
    while i + 1 < Fields.Count do
    begin
      Paths.Add(Fields[i + 1]);
      { Not in ATarget: the work tree must not have it either. }
      if Fields[i] = 'D' then
        Gone.Add(Fields[i + 1]);
      Inc(i, 2);
    end;
    if Paths.Count = 0 then
      Exit;
    for i := 0 to Gone.Count - 1 do
      if FileExists(FullPath(Gone[i])) or IsLinkAt(FullPath(Gone[i])) then
        Exit;
    { The work tree against ATarget through an index of its own: the
      files that differ from it, of those ATarget has. The refresh
      fails when some do, which the list then says. }
    if not RunGit(FRoot, ['read-tree', ATarget], Output, Index) then
      Exit;
    RunGit(FRoot, ['update-index', '-q', '--refresh'], Output, Index);
    if not RunGit(FRoot, ['diff-files', '--name-only', '-z'], Output, Index) then
      Exit;
    SplitNul(Output, Changed);
    Changed.Sorted := True;
    for i := 0 to Paths.Count - 1 do
      if Changed.IndexOf(Paths[i]) >= 0 then
        Exit;
    { The real index: an entry staged since that is neither HEAD's nor
      ATarget's is a change of its own, which the reset of the paths
      would replace with ATarget's. }
    if not RunGit(FRoot, ['diff', '--cached', '--name-only', '-z', '--no-renames', 'HEAD'],
      Output) then
      Exit;
    Staged.Clear;
    SplitNul(Output, Staged);
    Staged.Sorted := True;
    if not RunGit(FRoot, ['diff', '--cached', '--name-only', '-z', '--no-renames', ATarget],
      Output) then
      Exit;
    Changed.Sorted := False;
    Changed.Clear;
    SplitNul(Output, Changed);
    Changed.Sorted := True;
    for i := 0 to Paths.Count - 1 do
      if (Staged.IndexOf(Paths[i]) >= 0) and (Changed.IndexOf(Paths[i]) >= 0) then
        Exit;
    { The soft reset takes no lock on the index, so with another git at
      work it would move HEAD and the reset of the paths fail; HEAD goes
      back then, but only from where the soft reset put it, so a commit
      the other git made meanwhile is not dropped. }
    if not RunGit(FRoot, ['rev-parse', '--verify', '-q', 'HEAD'], Head) then
      Exit;
    Head := Trim(Head);
    if not RunGit(FRoot, ['rev-parse', '--verify', '-q', ATarget + '^{commit}'], Target) then
      Exit;
    Target := Trim(Target);
    WriteBytes(ListFile, NulList(Paths));
    if not RunGit(FRoot, ['reset', '--soft', ATarget], Output) then
    begin
      Refusal := FError;
      Exit;
    end;
    Result := RunGit(FRoot, ['--literal-pathspecs', 'reset', '-q', ATarget,
      '--pathspec-from-file=' + ListFile, '--pathspec-file-nul'], Output);
    Refusal := FError;
    if not Result and not RunGit(FRoot, ['update-ref', '-m', 'reset: moving to ' + Head,
      'HEAD', Head, Target], Output) then
      Refusal := Refusal + LineEnding +
        'HEAD was not moved back to ' + Head + ': it has moved since the reset.';
  finally
    if not Result then
      FError := Refusal;
    DeleteFile(Index);
    DeleteFile(ListFile);
    Staged.Free;
    Changed.Free;
    Gone.Free;
    Paths.Free;
    Fields.Free;
  end;
end;

function TGittanRepo.RunSteps(const ASteps: TGittanGitSteps): boolean;
var
  i: integer;
  Output: string;
begin
  Result := FRoot <> '';
  for i := 0 to High(ASteps) do
    if not RunGit(FRoot, ASteps[i], Output) then
    begin
      { Undo of a soft or mixed reset: its files are local changes to
        --keep, though they are what the target holds. }
      if (Length(ASteps[i]) = 3) and (ASteps[i][0] = 'reset') and
        (ASteps[i][1] = '--keep') and ResetToWorkTree(ASteps[i][2]) then
        Continue;
      Exit(False);
    end;
end;

{ symbolic-ref names the branch even before its first commit; it fails
  when HEAD is detached, and the commit id stands in then. }
function TGittanRepo.DefaultBranch: string;
const
  { A typed array, not an array constructor: FPC 3.2.2 gets a for-in
    over a constructor of strings wrong. }
  DefaultNames: array[0..1] of string = ('main', 'master');
var
  Remote, Name: string;
begin
  Result := '';
  if FRoot = '' then
    Exit;
  Remote := RemoteFor('');
  if Remote = '' then
    Exit;
  if RunGit(FRoot, ['symbolic-ref', '--short', '-q', 'refs/remotes/' + Remote + '/HEAD'],
    Result) then
    Exit(Trim(Result));
  for Name in DefaultNames do
    if HasCommit(Remote + '/' + Name) then
      Exit(Remote + '/' + Name);
  Result := '';
end;

function TGittanRepo.BehindDefault(const ABranch, ADefault: string): integer;
var
  Remote, Name: string;
begin
  Result := 0;
  if (FRoot = '') or (ABranch = '') or (ADefault = '') or (Upstream(ABranch) = ADefault) or
    (SplitRemoteRef(ADefault, Remote, Name) and (Name = ABranch)) then
    Exit;
  Result := CountCommits('HEAD', ADefault);
  if Result < 0 then
    Result := 0;
end;

{ merge-tree exits with 1 on conflicts, which RunGitIn takes for a
  failure and hands what git wrote on stdout over in AError: with -z the
  merged tree's id, a NUL, then each conflicted path and a NUL
  (--name-only names a path once, --no-messages leaves out the
  messages). A real failure starts with git's message, never with an id
  and a NUL. What a merge driver of the user's prints comes before the
  id. }
function TGittanRepo.MergeTree(const AOurs, ATheirs: string; out ATree: string;
  out APaths: TStringArray; out AError: string; ACancel: TGittanCancelEvent): integer;

  { The id AText ends with, '' for none. }
  function IdAtEnd(const AText: string): string;
  var
    Count: integer;
  begin
    Count := 0;
    while (Count < Length(AText)) and (AText[Length(AText) - Count] in ['0'..'9', 'a'..'f']) do
      Inc(Count);
    if Count >= 64 then
      Count := 64
    else if Count >= 40 then
      Count := 40
    else
      Exit('');
    Result := Copy(AText, Length(AText) - Count + 1, Count);
  end;

var
  Output, Err: string;
  Fields: TStringArray;
  i: integer;
begin
  APaths := nil;
  ATree := '';
  AError := '';
  if (FRoot = '') or (AOurs = '') or (ATheirs = '') or not GitHasMergeTree then
    Exit(-1);
  if RunGitEnv(FRoot, ['merge-tree', '--write-tree', '--name-only', '--no-messages', '-z',
    AOurs, ATheirs], [], Output, Err, '', nil, ACancel) then
  begin
    ATree := IdAtEnd(Output.TrimRight([#0, #10, #13]));
    if ATree <> '' then
      Exit(0);
    AError := 'git merge-tree gave no tree.';
    Exit(-1);
  end;
  Fields := Err.Split([#0]);
  AError := Trim(Err);
  if (Length(Fields) < 2) or (IdAtEnd(Fields[0]) = '') then
    Exit(-1);
  AError := '';
  { Each entry ends with a NUL, so what follows the last one is not a
    path: nothing, or a line break and what git wrote on stderr, which
    RunGitEnv joins to the output of a failed call. }
  for i := 1 to High(Fields) - 1 do
    if Fields[i] <> '' then
    begin
      SetLength(APaths, Length(APaths) + 1);
      APaths[High(APaths)] := Fields[i];
    end;
  ATree := IdAtEnd(Fields[0]);
  Result := Length(APaths);
  if Result = 0 then
    Result := -1;
end;

function TGittanRepo.MergeConflicts(const ARef: string; out APaths: TStringArray;
  const AHead: string): integer;
var
  Tree, Err: string;
begin
  Result := MergeTree(AHead, ARef, Tree, APaths, Err);
end;

function TGittanRepo.NotOnRemotes: integer;
var
  Output: string;
begin
  if (FRoot = '') or not RunGit(FRoot, ['rev-list', '--count', 'HEAD', '--not', '--remotes'],
    Output) or not TryStrToInt(Trim(Output), Result) then
    Result := -1;
end;

{ The upstream's commits none of the entries reach are counted: none
  means one of them reaches the tip. The newest entries are enough, and
  keep the command line short. }
function TGittanRepo.UpstreamInReflog(const ABranch: string): boolean;
const
  MaxEntries = 100;
var
  Up, Output: string;
  Args: array of string;
  Hash: string;
begin
  Result := False;
  if (FRoot = '') or (ABranch = '') or
    not RunGit(FRoot, ['rev-parse', '--verify', '-q', ABranch + '@{upstream}'], Up) then
    Exit;
  Up := Trim(Up);
  if (Up = '') or not RunGit(FRoot, ['reflog', 'show', '-n', IntToStr(MaxEntries),
    '--format=%H', 'refs/heads/' + ABranch, '--'], Output) then
    Exit;
  Args := ['rev-list', '--count', Up, '--not'];
  for Hash in Output.Split([#10]) do
    if Trim(Hash) <> '' then
      Insert(Trim(Hash), Args, Length(Args));
  if Length(Args) = 4 then
    Exit;
  Result := RunGit(FRoot, Args, Output) and (Trim(Output) = '0');
end;

function TGittanRepo.MergeBase(const ARef: string; out AHash: string): boolean;
begin
  AHash := '';
  Result := (FRoot <> '') and (ARef <> '') and
    RunGit(FRoot, ['merge-base', ARef, 'HEAD'], AHash);
  AHash := Trim(AHash);
  Result := Result and (AHash <> '');
end;

function TGittanRepo.AheadBehind(out AAhead, ABehind: integer): boolean;
var
  Output: string;
  Tab: integer;
begin
  AAhead := 0;
  ABehind := 0;
  { left-right counts the commits only on the upstream (behind) and only
    on HEAD (ahead), tab-separated. }
  Result := (FRoot <> '') and
    RunGit(FRoot, ['rev-list', '--left-right', '--count', '@{upstream}...HEAD'], Output);
  if not Result then
    Exit;
  Output := Trim(Output);
  Tab := Pos(#9, Output);
  Result := (Tab > 0) and TryStrToInt(Copy(Output, 1, Tab - 1), ABehind) and
    TryStrToInt(Copy(Output, Tab + 1, MaxInt), AAhead);
end;

function TGittanRepo.SyncCommits(AAhead: boolean; out ACommits: TGittanCommitLines;
  AMax: integer): boolean;
var
  Output, Range, Line: string;
  Lines: TStringList;
  i, A, B: integer;
begin
  ACommits := nil;
  if AAhead then
    Range := '@{upstream}..HEAD'
  else
    Range := 'HEAD..@{upstream}';
  Result := (FRoot <> '') and RunGit(FRoot, ['log', '--no-color', '-n', IntToStr(AMax),
    '--format=%H%x1f%h%x1f%s', Range], Output);
  if not Result then
    Exit;
  Lines := TStringList.Create;
  try
    Lines.Text := Output;
    for i := 0 to Lines.Count - 1 do
    begin
      Line := Lines[i];
      A := Pos(#31, Line);
      B := PosEx(#31, Line, A + 1);
      if (A = 0) or (B = 0) then
        Continue;
      SetLength(ACommits, Length(ACommits) + 1);
      ACommits[High(ACommits)].Hash := Copy(Line, 1, A - 1);
      ACommits[High(ACommits)].Short := Copy(Line, A + 1, B - A - 1);
      ACommits[High(ACommits)].Subject := Copy(Line, B + 1, MaxInt);
    end;
  finally
    Lines.Free;
  end;
end;

{ The fields are split at unit separators, the subject last since it
  may hold anything. The commits not pushed are the newest of those on
  HEAD and not on the upstream: at most AMax of them, in the same order
  as the log, so every one of them in the log's first AMax is found.
  Without an upstream they are those on no remote, when there is one. }
function TGittanRepo.RecentCommits(out ACommits: TGittanCommitLines;
  AMax: integer): boolean;
var
  Output, Ahead: string;
  Lines: TStringList;
  Fields: TStringArray;
  i: integer;
  Seconds: int64;
begin
  ACommits := nil;
  Result := (FRoot <> '') and RunGit(FRoot, ['log', '--no-color', '-n', IntToStr(AMax),
    '--format=%H%x1f%h%x1f%an%x1f%ct%x1f%s', 'HEAD'], Output);
  if not Result then
    Exit;
  if not RunGit(FRoot, ['rev-list', '-n', IntToStr(AMax), '@{upstream}..HEAD'], Ahead) then
    if (RemoteFor('') = '') or not RunGit(FRoot, ['rev-list', '-n', IntToStr(AMax), 'HEAD',
      '--not', '--remotes'], Ahead) then
      Ahead := '';
  Lines := TStringList.Create;
  try
    Lines.Text := Output;
    for i := 0 to Lines.Count - 1 do
    begin
      Fields := SplitString(Lines[i], #31);
      if Length(Fields) < 5 then
        Continue;
      SetLength(ACommits, Length(ACommits) + 1);
      with ACommits[High(ACommits)] do
      begin
        Hash := Fields[0];
        Short := Fields[1];
        Author := Fields[2];
        if TryStrToInt64(Fields[3], Seconds) then
          Date := UnixToDateTime(Seconds)
        else
          Date := 0;
        Subject := Fields[4];
        Unpushed := Pos(Hash, Ahead) > 0;
      end;
    end;
  finally
    Lines.Free;
  end;
end;

{ The fields are split at unit separators and the commits at NULs (-z),
  since the body may hold anything, line breaks too: it is the last
  field before the note, which follows a record separator, so a unit
  separator in the body stays in it. The commits
  not pushed (or not pulled) are read with the same cut, so every one in
  the log is marked. }
const
  { git leaves a bisect's refs out of the decorations unless asked. }
  GraphLogArgs: array[0..9] of string = ('log', '--no-color', '--decorate=full',
    '--decorate-refs=HEAD', '--decorate-refs=refs/heads/', '--decorate-refs=refs/remotes/',
    '--decorate-refs=refs/tags/', '--decorate-refs=refs/bisect/', '-z',
    '--format=%H%x1f%P%x1f%h%x1f%an%x1f%ae%x1f%ct%x1f%D%x1f%s%x1f%b%x1e%N');

{ S cut at its first ACount - 1 unit separators, the last field the
  rest with any separators in it: SysUtils' Split with a count drops
  the rest instead. }
function SplitFields(const S: string; ACount: integer): TStringArray;
var
  Start, i: integer;
begin
  Result := nil;
  Start := 1;
  for i := 1 to Length(S) do
    if (S[i] = #31) and (Length(Result) < ACount - 1) then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := Copy(S, Start, i - Start);
      Start := i + 1;
    end;
  SetLength(Result, Length(Result) + 1);
  Result[High(Result)] := Copy(S, Start, MaxInt);
end;

{ The commits of a log in GraphLogArgs' format, those whose ids are in
  AAhead or ABehind (rev-list output) marked not pushed or not pulled. }
function ParseGraphLog(const AOutput, AAhead, ABehind: string): TGittanGraphCommits;
var
  Records, Fields: TStringArray;
  i, Cut: integer;
  Seconds: int64;
begin
  Result := nil;
  Records := AOutput.Split([#0]);
  for i := 0 to High(Records) do
  begin
    Cut := LastDelimiter(#30, Records[i]);
    if Cut = 0 then
      Cut := Length(Records[i]) + 1;
    Fields := SplitFields(Copy(Records[i], 1, Cut - 1), 9);
    if Length(Fields) < 9 then
      Continue;
    SetLength(Result, Length(Result) + 1);
    with Result[High(Result)] do
    begin
      Hash := Fields[0];
      if Fields[1] = '' then
        Parents := nil
      else
        Parents := Fields[1].Split([' ']);
      Short := Fields[2];
      Author := Fields[3];
      AuthorEmail := Fields[4];
      if TryStrToInt64(Fields[5], Seconds) then
        Date := UnixToDateTime(Seconds)
      else
        Date := 0;
      Refs := ParseGraphRefs(Fields[6]);
      Subject := Fields[7];
      Body := TrimRight(Fields[8]);
      Note := Trim(AdjustLineBreaks(Copy(Records[i], Cut + 1, MaxInt), tlbsLF));
      Unpushed := Pos(Hash, AAhead) > 0;
      Unpulled := Pos(Hash, ABehind) > 0;
    end;
  end;
end;

{ With AFirstParent git follows only the first parent of a merge, so a
  merged branch's commits are left out; the other parents are cut from
  each commit too, since LayoutGraph would keep a lane open for them to
  the end. With ANoMerges the merges are left out, and their children
  name parents the list lacks; the graph shows such a list flat, and
  those parents are cut for the layout (DropMissingParents), then put
  back, since a fixup takes its commit's first parent: every merged
  branch's lane stayed open to the end, rows times lanes, 44 s and
  900 MB for 20,000 commits. }
function TGittanRepo.GraphCommits(out ACommits: TGittanGraphCommits;
  AMax: integer; AFirstParent: boolean; ANoMerges: boolean): boolean;
var
  Output, Ahead, Behind, Only, Current, Symrefs: string;
  Args, Hidden, Heads, RemoteRefs: array of string;
  Lines: TStringArray;
  Kept: array of TStringArray;
  i, Tab: integer;
  Born: boolean;
begin
  ACommits := nil;
  Kept := nil;
  SetLength(Args, Length(GraphLogArgs));
  for i := 0 to High(GraphLogArgs) do
    Args[i] := GraphLogArgs[i];
  Args := Concat(Args, ['--topo-order', '-n', IntToStr(AMax)]);
  if AFirstParent then
    Args := Concat(Args, ['--first-parent']);
  if ANoMerges then
    Args := Concat(Args, ['--no-merges']);
  Born := CommitId('HEAD') <> '';
  { One branch alone while it is there; else every branch but the hidden
    ones, git's --exclude naming them without refs/heads/ or
    refs/remotes/ before the option it holds for. }
  Only := GraphOnly;
  if (Only <> '') and (CommitId(Only) <> '') then
    Args := Concat(Args, ['--end-of-options', Only])
  else
  begin
    Hidden := GraphHidden;
    Current := 'refs/heads/' + Branch;
    Heads := nil;
    RemoteRefs := nil;
    for i := 0 to High(Hidden) do
      if Hidden[i] <> Current then
        if StartsStr('refs/heads/', Hidden[i]) then
        begin
          Heads := Concat(Heads, ['--exclude=' + Copy(Hidden[i], Length('refs/heads/') + 1, MaxInt)]);
          Args := Concat(Args, ['--decorate-refs-exclude=' + Hidden[i]]);
        end
        else if StartsStr('refs/remotes/', Hidden[i]) then
        begin
          RemoteRefs := Concat(RemoteRefs, ['--exclude=' + Copy(Hidden[i], Length('refs/remotes/') + 1,
            MaxInt)]);
          Args := Concat(Args, ['--decorate-refs-exclude=' + Hidden[i]]);
        end;
    { A remote's HEAD (origin/HEAD) is a symbolic ref that --remotes takes
      too: hidden with the branch it points at, or that branch's commits
      stay. }
    if (RemoteRefs <> nil) and RunGit(FRoot, ['for-each-ref', '--format=%(refname)%09%(symref)',
      'refs/remotes'], Symrefs) then
    begin
      Lines := Symrefs.Split([#10]);
      for i := 0 to High(Lines) do
      begin
        Tab := Pos(#9, Lines[i]);
        if (Tab > 0) and (IndexStr(Trim(Copy(Lines[i], Tab + 1, MaxInt)), Hidden) >= 0) then
        begin
          RemoteRefs := Concat(RemoteRefs, ['--exclude=' + Copy(Lines[i],
            Length('refs/remotes/') + 1, Tab - Length('refs/remotes/') - 1)]);
          Args := Concat(Args, ['--decorate-refs-exclude=' + Copy(Lines[i], 1, Tab - 1)]);
        end;
      end;
    end;
    Args := Concat(Args, Heads, ['--branches'], RemoteRefs, ['--remotes', '--tags']);
    { An unborn HEAD (an orphan branch beside others) is no revision; with
      no other branch either there is no history, as git log says. }
    if Born then
      Args := Concat(Args, ['HEAD']);
  end;
  Result := (FRoot <> '') and RunGit(FRoot, Args, Output) and (Born or (Output <> ''));
  if not Result then
    Exit;
  if not RunGit(FRoot, ['rev-list', '-n', IntToStr(AMax), '@{upstream}..HEAD'], Ahead) then
    Ahead := '';
  if not RunGit(FRoot, ['rev-list', '-n', IntToStr(AMax), 'HEAD..@{upstream}'], Behind) then
    Behind := '';
  ACommits := ParseGraphLog(Output, Ahead, Behind);
  if AFirstParent then
    for i := 0 to High(ACommits) do
      if Length(ACommits[i].Parents) > 1 then
        SetLength(ACommits[i].Parents, 1);
  if ANoMerges then
  begin
    SetLength(Kept, Length(ACommits));
    for i := 0 to High(ACommits) do
      { A copy: DropMissingParents writes into the array itself. }
      Kept[i] := Copy(ACommits[i].Parents);
    DropMissingParents(ACommits);
  end;
  LayoutGraph(ACommits);
  if ANoMerges then
    for i := 0 to High(ACommits) do
      ACommits[i].Parents := Kept[i];
end;

{ git config exits with 1 for a key that is not set. }
function TGittanRepo.GraphHidden: TStringArray;
var
  Output: string;
  Lines: TStringArray;
  i: integer;
begin
  Result := nil;
  if (FRoot = '') or not RunGit(FRoot, ['config', '--local', '--get-all', 'gittan.graphHide'],
    Output) then
    Exit;
  Lines := AdjustLineBreaks(Output, tlbsLF).Split([#10]);
  for i := 0 to High(Lines) do
    if Trim(Lines[i]) <> '' then
      Result := Concat(Result, [Trim(Lines[i])]);
end;

function TGittanRepo.GraphOnly: string;
begin
  if (FRoot = '') or not RunGit(FRoot, ['config', '--local', '--get', 'gittan.graphOnly'], Result) then
    Result := '';
  Result := Trim(Result);
end;

{ --unset-all fails when the key is not there, which is no failure, so
  it runs only when there is one to remove. }
function TGittanRepo.SetGraphHidden(const ARefs: TStringArray): boolean;
var
  Output: string;
  i: integer;
begin
  if FRoot = '' then
    Exit(False);
  Result := True;
  if Length(GraphHidden) > 0 then
    Result := RunGit(FRoot, ['config', '--local', '--unset-all', 'gittan.graphHide'], Output);
  for i := 0 to High(ARefs) do
    if ARefs[i] <> '' then
      Result := RunGit(FRoot, ['config', '--local', '--add', '--end-of-options',
        'gittan.graphHide', ARefs[i]], Output) and Result;
end;

function TGittanRepo.SetGraphOnly(const ARef: string): boolean;
var
  Output, Err: string;
begin
  if FRoot = '' then
    Exit(False);
  if ARef <> '' then
    Exit(RunGit(FRoot, ['config', '--local', '--replace-all', '--end-of-options',
      'gittan.graphOnly', ARef], Output));
  RunGitIn(FRoot, ['config', '--local', '--unset-all', 'gittan.graphOnly'], Output, Err);
  Result := GraphOnly = '';
end;

{ git names the format after the extension of -o's file. }
function TGittanRepo.Archive(const ARef, AFile, APrefix: string): boolean;
var
  Output: string;
  Args: TStringArray;
begin
  if (FRoot = '') or (ARef = '') or (AFile = '') then
    Exit(False);
  Args := ['archive', '-o', AFile];
  if APrefix <> '' then
    Args := Concat(Args, ['--prefix=' + APrefix]);
  Result := RunGit(FRoot, Concat(Args, ['--end-of-options', ARef]), Output);
end;

function TGittanRepo.SetNote(const AHash, AText: string): boolean;
var
  Output: string;
begin
  if (FRoot = '') or (AHash = '') then
    Exit(False);
  if Trim(AText) = '' then
    Result := RunGit(FRoot, ['notes', 'remove', '--ignore-missing', AHash], Output)
  else
    Result := RunGit(FRoot, ['notes', 'add', '-f', '-m', AText, AHash], Output);
end;

{ RunTool refuses an empty argument, so an empty value unsets the key;
  unsetting a key that is not there fails with 5, which is no failure. }
function TGittanRepo.SetIssueTracker(const ATracker: TGittanIssueTracker): boolean;

  function SetKey(const AKey, AValue: string): boolean;
  var
    Output, Err: string;
  begin
    if Trim(AValue) = '' then
    begin
      Result := RunGit(FRoot, ['config', '--local', '--unset-all', AKey], Output);
      { Unsetting a key that is not there fails, and is what was asked. }
      if not Result then
        Result := not RunGit(FRoot, ['config', '--local', '--get-all', AKey], Output);
      { A value from the global config would still count: an empty one
        here, read after it, hides it. }
      if Result and RunGit(FRoot, ['config', '--get', AKey], Output) and (Trim(Output) <> '') then
      begin
        Result := SetEmptyConfigKey(FRoot, AKey, Err);
        if not Result then
          FError := Err;
      end;
    end
    else
      { A value that starts with a dash (an expression may) is no option. }
      Result := RunGit(FRoot, ['config', '--local', '--end-of-options', AKey, Trim(AValue)], Output);
  end;

begin
  if FRoot = '' then
    Exit(False);
  Result := SetKey('bugtraq.url', ATracker.Url) and
    SetKey('bugtraq.logregex', Trim(AdjustLineBreaks(ATracker.LogRegex, tlbsLF)));
end;

{ --end-of-options, so a ref that starts with a dash is no option. }
function TGittanRepo.GraphCommit(const ARef: string; out ACommit: TGittanGraphCommit): boolean;
var
  Output: string;
  Args: array of string;
  Commits: TGittanGraphCommits;
  i: integer;
begin
  ACommit := Default(TGittanGraphCommit);
  SetLength(Args, Length(GraphLogArgs));
  for i := 0 to High(GraphLogArgs) do
    Args[i] := GraphLogArgs[i];
  Args := Concat(Args, ['-n', '1', '--end-of-options', ARef]);
  Result := (FRoot <> '') and (ARef <> '') and RunGit(FRoot, Args, Output);
  if not Result then
    Exit;
  Commits := ParseGraphLog(Output, '', '');
  Result := Length(Commits) = 1;
  if Result then
    ACommit := Commits[0];
end;

{ --literal-pathspecs, so a path with a glob character is the path. A
  folder is not followed: --follow wants one file. }
function TGittanRepo.PathCommits(const APath: string; AHashes: TStrings;
  AMax: integer): boolean;
var
  Output, RefList: string;
  Args: array of string;
  n: integer;
  Born: boolean;
begin
  AHashes.Clear;
  if (FRoot = '') or (APath = '') then
    Exit(False);
  SetLength(Args, 12);
  Args[0] := '--literal-pathspecs';
  Args[1] := 'log';
  Args[2] := '--format=%H';
  Args[3] := '-n';
  Args[4] := IntToStr(AMax);
  n := 5;
  if not DirectoryExists(FullPath(APath)) then
  begin
    Args[n] := '--follow';
    Inc(n);
  end;
  Args[n] := '--branches';
  Args[n + 1] := '--remotes';
  Args[n + 2] := '--tags';
  Inc(n, 3);
  { An unborn HEAD (an orphan branch beside others) is no revision; with
    no other branch either there is no history, as git log says. }
  Born := CommitId('HEAD') <> '';
  if Born then
  begin
    Args[n] := 'HEAD';
    Inc(n);
  end;
  Args[n] := '--';
  Args[n + 1] := APath;
  SetLength(Args, n + 2);
  Result := RunGit(FRoot, Args, Output) and (Born or
    (RunGit(FRoot, ['for-each-ref', '--count=1'], RefList) and (Trim(RefList) <> '')));
  if Result then
    AHashes.Text := Output;
end;

function HeadBranchIn(const ADir: string; out AName: string): boolean;
var
  Output, Err: string;
begin
  AName := '';
  Result := RunGitIn(ADir, ['symbolic-ref', '-q', 'HEAD'], Output, Err) and
    (Copy(Trim(Output), 1, Length('refs/heads/')) = 'refs/heads/');
  if Result then
    AName := Copy(Trim(Output), Length('refs/heads/') + 1, MaxInt);
  Result := AName <> '';
end;

function TGittanRepo.Branch: string;
var
  Detached: boolean;
begin
  Result := Branch(Detached);
end;

function TGittanRepo.Branch(out ADetached: boolean): string;
begin
  Result := '';
  ADetached := False;
  if FRoot = '' then
    Exit;
  if not HeadBranchIn(FRoot, Result) then
  begin
    ADetached := True;
    if RunGit(FRoot, ['rev-parse', '--short', 'HEAD'], Result) then
      Result := Trim(Result)
    else
      Result := '';
  end;
end;

function TGittanRepo.SwitchedSince: boolean;
begin
  Result := (FPullOf <> '') and (CheckedOut <> FPullOf);
end;

function TGittanRepo.CheckedOut: string;
var
  Detached: boolean;
begin
  Result := Branch(Detached);
  if Detached then
    Result := #1 + Result;
end;

{ X is the index column, Y the work tree. A "U" in either (or both sides
  added or deleted) is an unmerged file; a deletion on either side wins over
  the rest since the file is gone; a rename or copy keeps its new path. "T"
  (type change) and anything unknown count as modified. }
class function TGittanRepo.ChangeKind(const AStatus: string): TGittanChangeKind;
var
  X, Y: char;
begin
  X := ' ';
  Y := ' ';
  if Length(AStatus) >= 1 then
    X := AStatus[1];
  if Length(AStatus) >= 2 then
    Y := AStatus[2];
  if (X = '?') or (Y = '?') then
    Result := ckUntracked
  else if (X = 'U') or (Y = 'U') or ((X = 'A') and (Y = 'A')) or
    ((X = 'D') and (Y = 'D')) then
    Result := ckConflict
  else if (X = 'D') or (Y = 'D') then
    Result := ckDeleted
  else if X in ['R', 'C'] then
    Result := ckRenamed
  else if (X = 'A') or (Y = 'A') then
    Result := ckAdded
  else
    Result := ckModified;
end;

{ The commit ids of HEAD and the base catch a commit, an amend or a moved
  branch that leaves the status alone; the status catches staging and the
  set of files; the hash of each changed file catches an edit, also one
  that keeps the line count, which the stat alone would miss when it
  falls within the resolution of the modification time. No diff is run:
  hashing the changed files is what one costs in reading, without the
  process and the diff on top. A deleted file is not on disk and adds
  nothing; a directory (a submodule) adds its stat alone. }
{ The neighbours a pattern matches come in the folder's order, so the
  file itself may come after them. A name without a pattern character
  matches itself alone, and its match is taken as it comes: the folder
  may spell it otherwise than git does (in another case, or decomposed
  on macOS), which a comparison would take for a file gone. }
function StatExact(const AFileName: string; out AInfo: TSearchRec): boolean;
var
  Name: string;
begin
  Name := ExtractFileName(AFileName);
  if FindFirst(AFileName, faAnyFile, AInfo) <> 0 then
    Exit(False);
  if LastDelimiter('*?[', Name) = 0 then
    Exit(True);
  repeat
    if AInfo.Name = Name then
      Exit(True);
  until FindNext(AInfo) <> 0;
  FindClose(AInfo);
  Result := False;
end;

{ The pointer's form as Git LFS's spec gives it: "key value" lines, the
  version first, keys it does not know (an ext-0-... of an extension)
  passed over. The version of the first releases, hawser's, counts too. }
function ParseLfsPointer(const AData: RawByteString; out AOid: string;
  out ASize: int64): boolean;
const
  OidPrefix = 'sha256:';
var
  Lines: TStringArray;
  Key, Value, Oid: string;
  Size: int64;
  i, j, Space: integer;
begin
  AOid := '';
  ASize := 0;
  Result := False;
  if (Length(AData) >= LfsPointerMax) or (AData = '') or (AData[Length(AData)] <> #10) then
    Exit;
  Lines := string(Copy(AData, 1, Length(AData) - 1)).Split([#10]);
  if (Lines[0] <> 'version https://git-lfs.github.com/spec/v1') and
    (Lines[0] <> 'version https://hawser.github.com/spec/v1') then
    Exit;
  Oid := '';
  Size := -1;
  for i := 1 to High(Lines) do
  begin
    Space := Pos(' ', Lines[i]);
    if Space < 2 then
      Exit;
    Key := Copy(Lines[i], 1, Space - 1);
    Value := Copy(Lines[i], Space + 1, MaxInt);
    if Key = 'oid' then
    begin
      if (Pos(OidPrefix, Value) <> 1) or (Length(Value) <> Length(OidPrefix) + 64) then
        Exit;
      Oid := Copy(Value, Length(OidPrefix) + 1, 64);
      for j := 1 to Length(Oid) do
        if not (Oid[j] in ['0'..'9', 'a'..'f']) then
          Exit;
    end
    else if (Key = 'size') and not (TryStrToInt64(Value, Size) and (Size >= 0)) then
      Exit;
  end;
  Result := (Oid <> '') and (Size >= 0);
  if Result then
  begin
    AOid := Oid;
    ASize := Size;
  end;
end;

{ Git LFS's store folder, found once per open: a commondir file and
  lfs.storage (a git config) are read the first time only. }
function TGittanRepo.CommonDir: string;
begin
  Result := FGitDir;
  if (FGitDir = '') or not FileExists(IncludeTrailingPathDelimiter(FGitDir) + 'commondir') then
    Exit;
  try
    Result := Trim(ReadFileBytes(IncludeTrailingPathDelimiter(FGitDir) + 'commondir'));
    if (Result <> '') and not IsAbsolutePath(Result) then
      Result := ExpandFileName(IncludeTrailingPathDelimiter(FGitDir) + Result);
    if Result = '' then
      Result := FGitDir;
  except
    Result := FGitDir;
  end;
end;

function TGittanRepo.LfsStore: string;
var
  Common, Storage, Err: string;
begin
  Result := FLfsStore;
  if (Result <> '') or (FGitDir = '') then
    Exit;
  Common := CommonDir;
  { lfs.storage replaces the lfs folder, relative to the common folder. }
  if RunGitIn(FRoot, ['config', '--get', 'lfs.storage'], Storage, Err) and (Trim(Storage) <> '') then
  begin
    Storage := Trim(Storage);
    if not IsAbsolutePath(Storage) then
      Storage := ExpandFileName(IncludeTrailingPathDelimiter(Common) + Storage);
  end
  else
    Storage := IncludeTrailingPathDelimiter(Common) + 'lfs';
  { In the system's separators whichever way it came: git names the git
    directory with / on Windows too. }
  FLfsStore := ExpandFileName(Storage);
  Result := FLfsStore;
end;

function TGittanRepo.LfsObjectFile(const AOid: string): string;
begin
  Result := '';
  if (Length(AOid) < 4) or (LfsStore = '') then
    Exit;
  Result := IncludeTrailingPathDelimiter(LfsStore) + 'objects' + PathDelim +
    Copy(AOid, 1, 2) + PathDelim + Copy(AOid, 3, 2) + PathDelim + AOid;
end;

var
  { Git LFS was found once: it stays (a removal while Gittan runs is
    told by git lfs itself). A miss is asked again, after an install. }
  LfsFound: boolean;

{ Git LFS as git finds it: git-lfs on the PATH, or in git's own exec
  path, where Git for Windows keeps it (mingw64\bin, not on the PATH). }
function TGittanRepo.LfsInstalled: boolean;
var
  Output, Err: string;
begin
  { RunGitIn, so a miss leaves FError alone. }
  if not LfsFound then
    LfsFound := (FindTool('git-lfs') <> '') or RunGitIn(FRoot, ['lfs', 'version'], Output, Err);
  Result := LfsFound;
end;

{ AData read in its place when it is a Git LFS pointer whose object the
  local store has. False, with AData empty, when that has more than
  AMaxBytes, whatever size the pointer gives: it is not read. }
function ResolveLfsPointer(ARepo: TGittanRepo; var AData: RawByteString;
  AMaxBytes: int64 = High(int64)): boolean;
var
  Oid: string;
  Size: int64;
  Name: string;
begin
  Result := True;
  if not ParseLfsPointer(AData, Oid, Size) then
    Exit;
  Name := ARepo.LfsObjectFile(Oid);
  if (Name = '') or not FileExists(Name) then
    Exit;
  if AMaxBytes < High(int64) then
    Result := ReadPlainFileBytes(Name, AMaxBytes, AData)
  else
    try
      AData := ReadFileBytes(Name);
    except
    end;
end;

{ The global config files git reads: GIT_CONFIG_GLOBAL in their place
  when set (as the tests set it), else ~/.gitconfig and the XDG one. }
function GlobalConfigFiles: TStringArray;
var
  Xdg: string;
begin
  Result := nil;
  if EnvironmentVariable('GIT_CONFIG_GLOBAL') <> '' then
    Exit([EnvironmentVariable('GIT_CONFIG_GLOBAL')]);
  Xdg := EnvironmentVariable('XDG_CONFIG_HOME');
  if Xdg = '' then
    Xdg := IncludeTrailingPathDelimiter(GetUserDir) + '.config';
  Result := [IncludeTrailingPathDelimiter(GetUserDir) + '.gitconfig',
    IncludeTrailingPathDelimiter(Xdg) + 'git' + PathDelim + 'config'];
end;

{ Every file git reads config from here, by `config --list
  --show-origin -z` (an origin, a NUL, the key and value, a NUL), as
  absolute paths, each once. }
function TGittanRepo.ConfigFiles: TStringArray;
var
  Output, Name: string;
  Parts: TStringArray;
  Seen: TStringList;
  i: integer;
begin
  Result := nil;
  if (FRoot = '') or not RunGit(FRoot, ['config', '--list', '--show-origin', '-z'], Output) then
    Exit;
  Parts := Output.Split([#0]);
  Seen := TStringList.Create;
  try
    Seen.Sorted := True;
    Seen.Duplicates := dupIgnore;
    i := 0;
    while i < Length(Parts) do
    begin
      if Copy(Parts[i], 1, 5) = 'file:' then
      begin
        { The repository's own come relative to the work tree, as
          .git/config. }
        Name := SetDirSeparators(Copy(Parts[i], 6, MaxInt));
        if (Name <> '') and (ExtractFileDrive(Name) = '') and (Name[1] <> PathDelim) then
          Name := IncludeTrailingPathDelimiter(FRoot) + Name;
        if Name <> '' then
          Seen.Add(ExpandFileName(Name));
      end;
      Inc(i, 2);
    end;
    Result := Seen.ToStringArray;
  finally
    Seen.Free;
  end;
end;

function TGittanRepo.Fingerprint: string;
const
  FreshSeconds = 3;
  HashMax = 64 * 1024 * 1024;
var
  Paths, Keys: TStringList;
  Values: TStringArray;
  Info: TSearchRec;
  FileName, Id, Left, Right, Stamp, Hash, Cached, Mark, RefText, SubErr: string;
  i, k: integer;
  Settled: boolean;

  { The name, time and size of each file in ADir, none when it is not
    there. }
  procedure AddStats(const ADir: string);
  var
    F: TSearchRec;
  begin
    if FindFirst(IncludeTrailingPathDelimiter(ADir) + AllFilesMask, faAnyFile, F) <> 0 then
      Exit;
    try
      repeat
        if F.Attr and faDirectory = 0 then
          Result := Result + 'setting ' + F.Name + ' ' +
            FormatDateTime('yyyymmddhhnnsszzz', F.TimeStamp) + ' ' + IntToStr(F.Size) + #10;
      until FindNext(F) <> 0;
    finally
      FindClose(F);
    end;
  end;

begin
  Result := '';
  if FRoot = '' then
    Exit;
  Paths := TStringList.Create;
  try
    if not ChangedPaths(Paths) then
      Exit;
    { Every ref in one call: the branches, where a branch made, deleted
      or moved without touching HEAD shows alone, and Undo follows; the
      tags and the remote branches, which the snapshot lists as well and
      a tag made or a fetch run in a terminal changes alone; the stash's
      tip. The branch HEAD is on is marked (%(HEAD)) and its tip is
      HEAD's commit, so symbolic-ref and rev-parse are asked only when
      none is, HEAD detached or before the first commit (as
      ReadRefState). The upstream is named on the branch's line and its
      commit is on its own, so a fetch that moves it alone shows, and
      the ahead and behind counts follow. Each call starts a git, and
      the poll made six of them for this every other second. }
    if not RunGit(FRoot, ['for-each-ref',
      '--format=%(objectname) %(refname) %(HEAD) %(upstream)', 'refs/heads', 'refs/tags',
      'refs/remotes', 'refs/stash'], RefText) then
      RefText := '';
    { No ref name has a space or an asterisk in it. }
    k := Pos(' * ', RefText);
    if k > 0 then
    begin
      i := k;
      while (i > 1) and (RefText[i - 1] <> #10) do
        Dec(i);
      Id := Copy(RefText, i, k - i);
      Result := Copy(Id, Pos(' ', Id) + 1 + Length('refs/heads/'), MaxInt) + #10 +
        Copy(Id, 1, Pos(' ', Id) - 1);
    end
    else
    begin
      Result := Branch + #10;
      if RunGit(FRoot, ['rev-parse', '--verify', '-q', 'HEAD'], Id) then
        Result := Result + Trim(Id);
    end;
    if IsRange then
    begin
      SplitRange(Left, Right);
      if RunGit(FRoot, ['rev-parse', '--verify', '-q', Left + '^{commit}'], Id) then
        Result := Result + ' ' + Trim(Id);
      if RunGit(FRoot, ['rev-parse', '--verify', '-q', Right + '^{commit}'], Id) then
        Result := Result + ' ' + Trim(Id);
    end
    else if (FBase <> '') and RunGit(FRoot, ['rev-parse', '--verify', '-q',
      FBase + '^{commit}'], Id) then
      Result := Result + ' ' + Trim(Id);
    Result := Result + #10;
    { What git is in the middle of, which a bisect started on a clean
      tree changes alone. }
    Result := Result + 'operation ' + Operation + #10;
    { A hash, as a repository may have thousands of refs. }
    Result := Result + 'refs ' + MD5Print(MD5String(RefText)) + #10;
    { The stashes, which the status bar counts and lists: with none there
      is no refs/stash. One dropped from under the top leaves the tip as
      it was, but not the stash's reflog, a file whose size and time say
      it; where the refs are kept without one (reftable) git lists
      them. }
    if Pos(' refs/stash ', RefText) > 0 then
      if (FGitDir <> '') and StatExact(IncludeTrailingPathDelimiter(CommonDir) + 'logs' +
        PathDelim + 'refs' + PathDelim + 'stash', Info) then
      begin
        Result := Result + 'stash ' + FormatDateTime('yyyymmddhhnnsszzz', Info.TimeStamp) +
          ' ' + IntToStr(Info.Size) + #10;
        FindClose(Info);
      end
      else if RunGit(FRoot, ['stash', 'list', '--format=%H'], Id) then
        Result := Result + 'stash ' + StringReplace(Trim(Id), #10, ' ', [rfReplaceAll]) + #10;
    { The repository's config, where `git remote add` and `set-url` write
      the remotes the forge is found by. }
    if (FGitDir <> '') and StatExact(IncludeTrailingPathDelimiter(CommonDir) + 'config', Info) then
    begin
      Result := Result + 'config ' + FormatDateTime('yyyymmddhhnnsszzz', Info.TimeStamp) +
        ' ' + IntToStr(Info.Size) + #10;
      FindClose(Info);
    end;
    { The global config, where the bugtraq and gitflow keys the snapshot
      reads may be set too. }
    for FileName in GlobalConfigFiles do
      if StatExact(FileName, Info) then
      begin
        Result := Result + 'global ' + FormatDateTime('yyyymmddhhnnsszzz', Info.TimeStamp) +
          ' ' + IntToStr(Info.Size) + #10;
        FindClose(Info);
      end;
    { The files those include (include.path, includeIf, which may go by
      the branch) and the system's: a pushRemote or a remote set in one
      changes what the snapshot reads with no file above changed. Which
      files they are is asked of git only when something above moved,
      not on every poll. }
    if Result <> FConfigFilesOf then
    begin
      FConfigFilesOf := Result;
      FConfigFiles := ConfigFiles;
    end;
    for FileName in FConfigFiles do
      if StatExact(FileName, Info) then
      begin
        Result := Result + 'config file ' + FileName + ' ' +
          FormatDateTime('yyyymmddhhnnsszzz', Info.TimeStamp) + ' ' + IntToStr(Info.Size) + #10;
        FindClose(Info);
      end;
    for i := 0 to Paths.Count - 1 do
      Result := Result + IntToStr(PtrUInt(Paths.Objects[i])) + ' ' + Paths[i] + #10;
    { What Gittan reads of the repository's own settings, on disk
      whatever is compared: the .gittan folder (repo.toml, the commands
      files, gittan.repoconfig and gittan.repocommands) and the personal
      commands file in the git directory, which no status lists and
      another worktree may change. }
    AddStats(IncludeTrailingPathDelimiter(FRoot) + '.gittan');
    AddStats(IncludeTrailingPathDelimiter(FRoot) + '.gittan' + PathDelim + 'commands');
    if (FGitDir <> '') and StatExact(IncludeTrailingPathDelimiter(CommonDir) + 'gittan' +
      PathDelim + 'commands.toml', Info) then
    begin
      Result := Result + 'personal ' + FormatDateTime('yyyymmddhhnnsszzz', Info.TimeStamp) +
        ' ' + IntToStr(Info.Size) + #10;
      FindClose(Info);
    end;
    { Between two commits the files on disk do not matter. }
    if IsRange then
      Exit;
    { The hashes of the files changed now, the next cache, so it does
      not grow. }
    Keys := TStringList.Create;
    Keys.CaseSensitive := True;
    Keys.UseLocale := False;
    Values := nil;
    for i := 0 to Paths.Count - 1 do
    begin
      FileName := FullPath(Paths[i]);
      if not StatExact(FileName, Info) then
        Continue;
      Stamp := FormatDateTime('yyyymmddhhnnsszzz', Info.TimeStamp) + #9 + IntToStr(Info.Size);
      Result := Result + Paths[i] + #9 + Stamp;
      { A changed submodule: a commit in it leaves its folder's time as
        it was, and makes it left behind or not (CompareSubmodule). }
      if (Info.Attr and faDirectory <> 0) and
        (FileExists(IncludeTrailingPathDelimiter(FileName) + '.git') or
        DirectoryExists(IncludeTrailingPathDelimiter(FileName) + '.git')) and
        { FError stays the user's: one without a commit yet fails. }
        RunGitIn(FileName, ['rev-parse', '--verify', '-q', 'HEAD'], Id, SubErr) then
        Result := Result + #9 + Trim(Id);
      if Info.Attr and faDirectory = 0 then
      begin
        Hash := '';
        Cached := '';
        if (FHashKeys <> nil) and FHashKeys.Find(Paths[i], k) then
          Cached := FHashValues[PtrInt(FHashKeys.Objects[k])];
        { A hash taken while the file was fresh is marked so: a write of
          the same size within the stamp's resolution after it would
          keep it, so it is taken once more when the file has settled,
          and only then kept as it is. }
        Mark := '';
        Settled := False;
        if Copy(Cached, 1, Length(Stamp) + 1) = Stamp + #9 then
        begin
          Hash := Copy(Cached, Length(Stamp) + 2, MaxInt);
          Settled := Pos(#9, Hash) = 0;
          if not Settled then
            Hash := Copy(Hash, 1, Pos(#9, Hash) - 1);
        end;
        if Abs(Now - Info.TimeStamp) * SecsPerDay < FreshSeconds then
        begin
          Mark := #9'fresh';
          Settled := False;
        end;
        if not Settled and (Info.Size <= HashMax) and ((Mark <> '') or (Hash <> '')) then
        begin
          Hash := '';
          try
            Hash := MD5Print(MD5File(FileName));
          except
            { Gone or unreadable between the stat and the read; the stat
              says what it can. }
          end;
        end;
        if Hash <> '' then
        begin
          Result := Result + #9 + Hash;
          Keys.AddObject(Paths[i], TObject(PtrInt(Length(Values))));
          SetLength(Values, Length(Values) + 1);
          Values[High(Values)] := Stamp + #9 + Hash + Mark;
        end;
      end;
      Result := Result + #10;
      FindClose(Info);
    end;
    Keys.Sorted := True;
    FHashKeys.Free;
    FHashKeys := Keys;
    FHashValues := Values;
  finally
    Paths.Free;
  end;
end;

{ The lines of the hunks of AOutput, a diff with the whole file as
  context, into ALines: see FileChanges. }
procedure AddHunkLines(const AOutput: string; ALines: TStrings);
var
  Raw: TStringList;
  Line: string;
  InHunk: boolean;
begin
  Raw := TStringList.Create;
  try
    { At LF alone: TStrings.Text also breaks at a lone CR, and a line
      with one in it became two rows, so the lines after it were counted
      one too far down and Discard put a deleted block back one line
      low. The CR of a CRLF line goes, as it did. }
    SplitLf(AOutput, Raw);
    InHunk := False;
    for Line in Raw do
      if not InHunk then
        InHunk := Copy(Line, 1, 2) = '@@'
      else if (Line <> '') and (Line[1] in [' ', '+', '-']) then
      begin
        { Leave Out puts HEAD's line back with the CR it had (CrMark). }
        if BareLine(Line) <> Line then
          ALines.AddObject(BareLine(Line), CrMark)
        else
          ALines.Add(Line);
      end
      else if (Line <> '') and (Line[1] = '\') and (ALines.Count > 0) then
        { "\ No newline at end of file": the line before ends its side
          without one, which Discard and Leave Out keep (NoNewlineMark);
          a CR it ended in is its own then, no CRLF's, and Leave Out puts
          it back too (NoNewlineCrMark). }
        if HasCr(ALines, ALines.Count - 1) then
          ALines.Objects[ALines.Count - 1] := NoNewlineCrMark
        else
          ALines.Objects[ALines.Count - 1] := NoNewlineMark
      else
        { Any other line ends the hunk: a file whose type changed (a
          file made a link) has a second diff after the first, whose
          header (--- /dev/null, +++ b/x) is no line of either side. }
        InHunk := False;
  finally
    Raw.Free;
  end;
end;

{ The hunk header "@@" starts the lines; "\ No newline at end of file"
  notes are dropped. Renames are turned off so a renamed file is a plain new
  file under its new path, which is how the file tree lists it. }
function TGittanRepo.FileChanges(const APath: string; ALines: TStrings): boolean;
var
  Output, Line, FileName, Tracked, Target: string;
  Bytes: RawByteString;
  Raw: TStringList;
  IsLink: boolean;
  Marker: char;
begin
  ALines.Clear;
  if FRoot = '' then
    Exit(False);
  Result := RunDiff(['--no-color', '--no-ext-diff', '--no-renames',
    '-U99999999', '--', APath], Output);
  if not Result then
    Exit;
  Raw := TStringList.Create;
  try
    if Output = '' then
    begin
      { Not in HEAD or the index: an untracked file, all of it new. A
        tracked file without a diff (its changes are in whitespace only
        while IgnoreWhitespace is set, or its mode changed) is shown as
        it is, every line unchanged; between two commits as it is in the
        right one. }
      if IsRange then
      begin
        SplitRange(FileName, Tracked);
        if RunGit(FRoot, ['show', Tracked + ':' + APath], Output) then
        begin
          SplitLf(Output, Raw);
          for Line in Raw do
            ALines.Add(' ' + BareLine(Line));
        end;
        Exit;
      end;
      FileName := FullPath(APath);
      IsLink := LinkTargetAt(FileName, Target);
      if IsLink or FileExists(FileName) then
      begin
        if RunGit(FRoot, ['--literal-pathspecs', 'ls-files', '--', APath], Tracked,
          CompareIndex) and
          (Tracked <> '') then
          Marker := ' '
        else
          Marker := '+';
        { A symbolic link is where it leads, which is what git keeps of
          it and diffs, never the text of the file there: that file may
          lie outside the repository, and these lines are shown, and
          sent to an agent that plans commits. }
        { A link's line has no line end, as git shows it; nor has a
          file's last when its bytes end without one. }
        if IsLink then
          ALines.AddObject(Marker + Target, NoNewlineMark)
        else
        begin
          { Not through a link put in the file's place since it was
            looked at: that is its target's line too, and what cannot
            be read as either is no diff. }
          if ReadOwnBytes(FileName, Bytes) then
          begin
            SplitLf(Bytes, Raw);
            for Line in Raw do
              ALines.Add(Marker + BareLine(Line));
            if (ALines.Count > 0) and (Bytes <> '') and (Bytes[Length(Bytes)] <> #10) then
              ALines.Objects[ALines.Count - 1] := NoNewlineMark;
          end
          else if LinkTargetAt(FileName, Target) then
            ALines.AddObject(Marker + Target, NoNewlineMark)
          else
          begin
            FError := 'Cannot read ' + APath + '.';
            Exit(False);
          end;
        end;
      end;
      Exit;
    end;
    AddHunkLines(Output, ALines);
  finally
    Raw.Free;
  end;
end;

{ HEAD is a branch with no commit yet: its name read and no ref of
  that name there (git lists those under it too, feature/a for feature). A HEAD that could not be read is not, or a
  rev-parse that failed for a moment would commit every other file
  as deleted. }
function TGittanRepo.HeadUnborn: boolean;
var
  Ref, Listed: string;
begin
  Result := RunGit(FRoot, ['symbolic-ref', '-q', 'HEAD'], Ref);
  Ref := Trim(Ref);
  Result := Result and (Ref <> '') and
    RunGit(FRoot, ['for-each-ref', '--format=%(refname)', Ref], Listed) and
    (Pos(#10 + Ref + #10, #10 + Listed + #10) = 0);
end;

{ The mode git has for APath in the tree of ARef, '' for none there.
  False when it cannot tell. }
function TGittanRepo.TreeMode(const APath, ARef: string; out AMode: string): boolean;
begin
  AMode := '';
  Result := (ARef <> '') and (ARef[1] <> '-') and RunGit(FRoot, ['--literal-pathspecs',
    'ls-tree', '-z', ARef, '--', APath], AMode);
  { "<mode> <type> <id>\t<path>" }
  AMode := Copy(AMode, 1, Pos(' ', AMode) - 1);
end;

{ Whether the folder APath is in says there is no APath in the work tree:
  False also when that cannot be told. }
function TGittanRepo.IsAbsent(const APath: string): boolean;
var
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  Info: Stat;
  {$ELSE}
  Info: TSearchRec;
  Code: longint;
  {$ENDIF}
begin
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  Result := (FpLStat(FullPath(APath), Info) <> 0) and
    ((fpgeterrno = ESysENOENT) or (fpgeterrno = ESysENOTDIR));
  {$ELSE}
  Code := FindFirst(FullPath(APath), faAnyFile, Info);
  if Code = 0 then
    FindClose(Info);
  { ERROR_FILE_NOT_FOUND, ERROR_PATH_NOT_FOUND }
  Result := (Code = 2) or (Code = 3);
  {$ENDIF}
end;

function TGittanRepo.DecodedChanges(const APath: string; APlain: boolean;
  ALines: TStrings; out AEncoding: string): boolean;
var
  Sides: array[0..1] of string;
  Texts: array[0..1] of RawByteString;
  Names: array[0..1] of string;
  Encodings: array[0..1] of string;
  Data: RawByteString;
  Output, Err, Target, Mode, Line, Oid: string;
  Size: int64;
  Missing, Wide, HadLeft: boolean;
  Raw: TStringList;
  Args: array of string;
  Status, i: integer;

  { Once the lines are told apart: a control character made its picture
    and that picture itself are not the same line. }
  procedure ShowControls;
  var
    j: integer;
    Shown: string;
  begin
    for j := 0 to ALines.Count - 1 do
    begin
      Shown := ControlPictures(ALines[j]);
      if Shown <> ALines[j] then
        ALines[j] := Shown;
    end;
  end;

begin
  ALines.Clear;
  AEncoding := '';
  if FRoot = '' then
    Exit(False);
  DiffSides(Sides[0], Sides[1]);
  { Each side's tree, once: a HEAD that moves between the look at the
    size and the read would give another file than the one measured. One
    that cannot be read (an unborn HEAD) is asked by its name below. }
  for i := 0 to 1 do
    if (Sides[i] <> '') and (Sides[i][1] <> '-') and
      RunGit(FRoot, ['rev-parse', '--verify', '-q', Sides[i] + '^{tree}'], Output) and
      (Trim(Output) <> '') then
      Sides[i] := Trim(Output);
  Wide := False;
  HadLeft := False;
  for i := 0 to 1 do
  begin
    Texts[i] := '';
    Encodings[i] := '';
    { Not on this side, added or deleted, is empty; a side that could not
      be read is not. A link is where it leads, never the text of a file
      there. }
    if Sides[i] <> '' then
    begin
      if not TreeMode(APath, Sides[i], Mode) then
        { Before the first commit there is no HEAD, and nothing in it. }
        if (Sides[i] = 'HEAD') and HeadUnborn then
          Continue
        else
          Exit(False);
      if Mode = '' then
        Continue;
      if Mode = '120000' then
        Exit(False);
      HadLeft := i = 0;
    end
    else if IsAbsent(APath) then
      Continue
    { Taken out of the index and left on the disk: git has it deleted. One
      the left side does not have either is untracked, and new. }
    else if HadLeft and not RunGit(FRoot, ['--literal-pathspecs', 'ls-files', '-z', '--',
      APath], Output, CompareIndex) then
      Exit(False)
    else if HadLeft and (Output = '') then
      Continue
    else if LinkTargetAt(FullPath(APath), Target) then
      Exit(False);
    if not FileSize(APath, Sides[i], Size, Missing) or Missing or (Size > MaxDecodedBytes) then
      Exit(False);
    if Sides[i] <> '' then
    begin
      if not FileBlob(APath, Sides[i], Data, MaxDecodedBytes) then
        Exit(False);
    end
    { No more than that of it, though it grew since it was asked, nor of
      what a link put there since leads to. }
    else if not ReadOwnBytes(FullPath(APath), Data, MaxDecodedBytes) or
      not ResolveLfsPointer(Self, Data, MaxDecodedBytes) then
      Exit(False);
    { Still the pointer: the object has gone since its size was asked. }
    if ParseLfsPointer(Data, Oid, Size) then
      Exit(False);
    if Length(Data) > MaxDecodedBytes then
      Exit(False);
    if Data = '' then
      Continue;
    if APlain then
    begin
      Texts[i] := Utf8Clean(Data);
      Encodings[i] := 'UTF-8';
    end
    else if DecodeWideText(Data, Texts[i], Encodings[i]) then
      Wide := True
    { UTF-8 it has to be: another encoding made to fit could look the same
      as the other side where it is not. }
    else if (Pos(#0, Data) = 0) and (Utf8Clean(Data) = Data) then
    begin
      Texts[i] := Utf8Clean(Data);
      Encodings[i] := 'UTF-8';
    end
    else
      Exit(False);
  end;
  { Two UTF-8 sides were binary to git for a reason of its own (an
    attribute, -diff), which stands. }
  if not APlain and not Wide then
    Exit(False);
  if (Encodings[0] <> '') and (Encodings[1] <> '') and (Encodings[0] <> Encodings[1]) then
    AEncoding := Encodings[0] + ' → ' + Encodings[1]
  else if Encodings[1] <> '' then
    AEncoding := Encodings[1]
  else
    AEncoding := Encodings[0];
  if AEncoding = '' then
    AEncoding := 'UTF-8';
  Names[0] := TempFileName('gittan-old-');
  Names[1] := TempFileName('gittan-new-');
  try
    for i := 0 to 1 do
      if not WriteFileReplacing(Names[i], Texts[i], &600) then
      begin
        FError := 'Cannot write ' + Names[i] + '.';
        Exit(False);
      end;
    { Outside the repository, so none of its attributes or diff drivers
      apply to the two files; the user's own (core.attributesFile) still
      do, and may call them binary (*.tmp -diff), hence --text. The exit
      code is 1 when they differ. }
    Args := ['diff', '--no-index', '--no-color', '--no-ext-diff', '--no-textconv',
      '--text', '-U99999999'];
    if FIgnoreWhitespace then
      Args := Concat(Args, ['-w']);
    Args := Concat(Args, ['--', Names[0], Names[1]]);
    if not RunGitStatus(GetTempDir, Args, [], Output, Err, '', nil, nil, '', Status) or
      (LogStatus(True, Status) < 0) or (LogStatus(True, Status) > 1) then
    begin
      FError := Trim(Err);
      Exit(False);
    end;
    { 1 is also what it gives for a file it cannot open, with no diff;
      and, before git 2.42, for a difference -w leaves out. }
    if (Output = '') and (LogStatus(True, Status) = 1) and
      ((Trim(Err) <> '') or not FIgnoreWhitespace) then
    begin
      FError := Trim(Err);
      Exit(False);
    end;
  finally
    DeleteFile(Names[0]);
    DeleteFile(Names[1]);
  end;
  Result := True;
  if Output <> '' then
  begin
    AddHunkLines(Output, ALines);
    ShowControls;
    Exit;
  end;
  { The same text on both sides (or the same but for whitespace while
    it is ignored): the right one, every line unchanged. }
  if Texts[1] <> '' then
    Data := Texts[1]
  else
    Data := Texts[0];
  Raw := TStringList.Create;
  try
    SplitLf(Data, Raw);
    for Line in Raw do
      ALines.Add(' ' + BareLine(Line));
    if (ALines.Count > 0) and (Data[Length(Data)] <> #10) then
      ALines.Objects[ALines.Count - 1] := NoNewlineMark;
  finally
    Raw.Free;
  end;
  ShowControls;
end;

{ cat-file -s, or the work tree file's size: what is stored, a Git LFS
  pointer's own size for a file in Git LFS. }
function TGittanRepo.StoredSize(const APath, ARef: string; out ASize: int64): boolean;
var
  Output: string;
  Info: TSearchRec;
begin
  ASize := 0;
  if (FRoot = '') or (APath = '') then
    Exit(False);
  if ARef <> '' then
    Exit(RunGit(FRoot, ['cat-file', '-s', ARef + ':' + APath], Output) and
      TryStrToInt64(Trim(Output), ASize));
  Result := StatExact(FullPath(APath), Info);
  if Result then
  begin
    ASize := Info.Size;
    FindClose(Info);
  end;
end;

{ Only a file under 1024 bytes can be a Git LFS pointer, so the others,
  of AStoredSize bytes, are not read; nor past that is a file grown since
  its size was asked, nor is one that is no plain file of its own. }
function TGittanRepo.LfsPointerAt(const APath, ARef: string; AStoredSize: int64;
  out AOid: string; out ASize: int64): boolean;
var
  Output: string;
  Data: RawByteString;
begin
  AOid := '';
  ASize := 0;
  Result := False;
  if AStoredSize >= LfsPointerMax then
    Exit;
  if ARef <> '' then
    Result := RunGit(FRoot, ['cat-file', 'blob', ARef + ':' + APath], Output) and
      ParseLfsPointer(Output, AOid, ASize)
  else
    Result := ReadOwnBytes(FullPath(APath), Data, LfsPointerMax - 1) and
      ParseLfsPointer(Data, AOid, ASize);
end;

function TGittanRepo.FileSize(const APath, ARef: string; out ASize: int64): boolean;
var
  Missing: boolean;
begin
  Result := FileSize(APath, ARef, ASize, Missing);
end;

function TGittanRepo.FileSize(const APath, ARef: string; out ASize: int64;
  out ALfsMissing: boolean): boolean;
var
  Oid: string;
  Size: int64;
begin
  ALfsMissing := False;
  Result := StoredSize(APath, ARef, ASize);
  if Result and LfsPointerAt(APath, ARef, ASize, Oid, Size) then
  begin
    ASize := Size;
    ALfsMissing := not FileExists(LfsObjectFile(Oid));
  end;
end;

function TGittanRepo.LfsMissing(const APath, ARef: string): boolean;
var
  Oid: string;
  Stored, Size: int64;
begin
  Result := StoredSize(APath, ARef, Stored) and LfsPointerAt(APath, ARef, Stored, Oid, Size) and
    not FileExists(LfsObjectFile(Oid));
end;

{ git lfs fetch takes refs only after a remote, the one a push goes to.
  The work tree's pointer is HEAD's as a rule, and git lfs checkout then
  puts the file in its place, which it does for a pointer alone. }
{ The files with filter=lfs as git's attributes give them (the attr
  pathspec), each read only when it is small enough to be a pointer. }
function TGittanRepo.LfsState(out AState: TGittanLfsState): boolean;
var
  Output, Path, Oid: string;
  Paths, Lockable: TStringList;
  Info: TSearchRec;
  Size: int64;
begin
  AState := Default(TGittanLfsState);
  if FRoot = '' then
    Exit(False);
  Result := RunGit(FRoot, ['ls-files', '-z', '--', ':(attr:filter=lfs)'], Output);
  if not Result then
    Exit;
  Paths := TStringList.Create;
  try
    SplitNul(Output, Paths);
    AState.Files := Paths.Count;
    for Path in Paths do
      if StatExact(FullPath(Path), Info) then
      begin
        Size := Info.Size;
        FindClose(Info);
        { A file that cannot be read now (locked on Windows) counts as
          neither, rather than end the whole check. }
        if Size < LfsPointerMax then
          try
            if ParseLfsPointer(ReadFileBytes(FullPath(Path)), Oid, Size) then
              Inc(AState.Pointers);
          except
          end;
      end;
    { The files with lockable besides, which git-lfs makes read-only
      until they are locked. }
    Lockable := TStringList.Create;
    try
      Lockable.Sorted := True;
      Lockable.Duplicates := dupIgnore;
      Lockable.AddStrings(Paths);
      if RunGit(FRoot, ['ls-files', '-z', '--', ':(attr:lockable)'], Output) then
      begin
        SplitNul(Output, Paths);
        Lockable.AddStrings(Paths);
      end;
      if Lockable.Count > 0 then
        AState.Lockable := Lockable.ToStringArray(0, Lockable.Count - 1);
    finally
      Lockable.Free;
    end;
  finally
    Paths.Free;
  end;
  if (AState.Files = 0) and (AState.Lockable = nil) then
    Exit;
  AState.Installed := LfsInstalled;
  AState.SetUp := (RunGit(FRoot, ['config', 'filter.lfs.process'], Output) and
    (Trim(Output) <> '')) or (RunGit(FRoot, ['config', 'filter.lfs.smudge'], Output) and
    (Trim(Output) <> ''));
end;

function TGittanRepo.LfsPull: boolean;
begin
  if (FRoot = '') then
    Exit(False);
  if not LfsInstalled then
  begin
    FError := LfsMissingMessage;
    Exit(False);
  end;
  Result := RunRemote(['lfs', 'pull']);
end;

function TGittanRepo.LfsInstall: boolean;
begin
  if (FRoot = '') then
    Exit(False);
  if not LfsInstalled then
  begin
    FError := LfsMissingMessage;
    Exit(False);
  end;
  Result := RunRemote(['lfs', 'install']) and RunRemote(['lfs', 'checkout']);
end;

function TGittanRepo.LfsLock(const APath: string): boolean;
begin
  if (FRoot = '') or (APath = '') then
    Exit(False);
  if not LfsInstalled then
  begin
    FError := LfsMissingMessage;
    Exit(False);
  end;
  { -- so a path that starts with - is not taken for an option. }
  Result := RunRemote(['lfs', 'lock', '--', APath]);
end;

function TGittanRepo.LfsUnlock(const APath: string; AForce: boolean): boolean;
begin
  if (FRoot = '') or (APath = '') then
    Exit(False);
  if not LfsInstalled then
  begin
    FError := LfsMissingMessage;
    Exit(False);
  end;
  if AForce then
    Result := RunRemote(['lfs', 'unlock', '--force', '--', APath])
  else
    Result := RunRemote(['lfs', 'unlock', '--', APath]);
end;

{ APath as a pattern of git-lfs, which takes --include as patterns
  between commas and checkout's paths as patterns too: a comma or a
  wildcard becomes ?, which matches it (and at most a file whose name
  differs there, downloaded along with it). git-lfs has no escape for a
  comma, and a backslash is a path separator to it on Windows. }
function LfsPattern(const APath: string): string;
var
  i: integer;
begin
  Result := APath;
  for i := 1 to Length(Result) do
    if Result[i] in [',', '*', '?', '[', ']', '\', '!', '{', '}'] then
      Result[i] := '?';
end;

function TGittanRepo.LfsDownload(const APath: string; const ARefs: array of string): boolean;
var
  Args, Wanted: array of string;
  Ref, Name, Remote, Pattern: string;
  WorkTree: boolean;
begin
  Result := False;
  if (FRoot = '') or (APath = '') then
    Exit;
  if not LfsInstalled then
  begin
    FError := LfsMissingMessage;
    Exit;
  end;
  Remote := PushRemote;
  if Remote = '' then
  begin
    FError := 'The repository has no remote to download from.';
    Exit;
  end;
  Wanted := nil;
  WorkTree := False;
  for Ref in ARefs do
  begin
    Name := Ref;
    if Name = '' then
    begin
      WorkTree := True;
      Name := 'HEAD';
    end;
    if AnsiIndexStr(Name, Wanted) < 0 then
      Wanted := Concat(Wanted, [Name]);
  end;
  if Wanted = nil then
    Wanted := ['HEAD'];
  Pattern := LfsPattern(APath);
  Args := Concat(['lfs', 'fetch', '--include=' + Pattern, Remote], Wanted);
  { The checkout writes the work tree, so it is not ended halfway. }
  Result := RunRemote(Args) and (not WorkTree or
    RunRemote(['lfs', 'checkout', '--', Pattern], False));
end;

{ ---------------------------------------------------------------------------
  Blame
  --------------------------------------------------------------------------- }
procedure TGittanRepo.DiffSides(out ALeft, ARight: string);
var
  Output: string;
begin
  if IsRange then
  begin
    SplitRange(ALeft, ARight);
    if (Pos('...', FBase) > 0) and RunGit(FRoot, ['merge-base', ALeft, ARight], Output) and
      (Trim(Output) <> '') then
      ALeft := Trim(Output);
  end
  else
  begin
    ALeft := DiffBase;
    ARight := '';
  end;
end;

function TGittanRepo.FileBlob(const APath, ARef: string; out AData: RawByteString;
  AMaxBytes: int64): boolean;
var
  Output: string;
begin
  AData := '';
  if (FRoot = '') or (APath = '') then
    Exit(False);
  if ARef <> '' then
  begin
    if ARef[1] = '-' then
      Exit(False);
    Result := RunGit(FRoot, ['cat-file', 'blob', ARef + ':' + APath], Output);
    if Result then
    begin
      AData := Output;
      Result := ResolveLfsPointer(Self, AData, AMaxBytes);
    end;
    Exit;
  end;
  Result := FileExists(FullPath(APath));
  if not Result then
    Exit;
  try
    AData := ReadFileBytes(FullPath(APath));
    Result := ResolveLfsPointer(Self, AData, AMaxBytes);
  except
    AData := '';
    Result := False;
  end;
end;

function TGittanRepo.CommitRange(const AHash: string): string;
begin
  if HasCommit(AHash + '^') then
    Result := AHash + '^..' + AHash
  else
    Result := EmptyTree + '..' + AHash;
end;

{ One call with the fields split at unit separators; the body, the last
  of them, may hold anything, line breaks too, and the note follows a
  NUL, which a commit message cannot hold. }
function TGittanRepo.CommitDetails(const AHash: string; out ACommit: TGittanCommitLine;
  out ABody: string): boolean;
var
  Output: string;
  Fields: TStringArray;
  Cut: integer;
  Seconds: int64;
begin
  ACommit := Default(TGittanCommitLine);
  ABody := '';
  { A hash that starts with "-" would be an option to git log (--output=
    writes a file), and an extension may pass any text. }
  Result := (FRoot <> '') and (AHash <> '') and (AHash[1] <> '-') and
    RunGit(FRoot, ['log', '-1', '--no-color',
    '--format=%H%x1f%h%x1f%an%x1f%ct%x1f%s%x1f%b%x00%N', AHash, '--'], Output);
  if not Result then
    Exit;
  Cut := Pos(#0, Output);
  if Cut = 0 then
    Cut := Length(Output) + 1;
  Fields := SplitFields(Copy(Output, 1, Cut - 1), 6);
  if Length(Fields) < 6 then
    Exit(False);
  ACommit.Note := Trim(AdjustLineBreaks(Copy(Output, Cut + 1, MaxInt), tlbsLF));
  ACommit.Hash := Fields[0];
  ACommit.Short := Fields[1];
  ACommit.Author := Fields[2];
  if TryStrToInt64(Fields[3], Seconds) then
    ACommit.Date := UnixToDateTime(Seconds);
  ACommit.Subject := Fields[4];
  ABody := Trim(AdjustLineBreaks(Fields[5], tlbsLF));
end;

function TGittanRepo.Blame(const APath, ARef: string; out AOutput: string): boolean;
var
  Args: array of string;
  n: integer;
begin
  AOutput := '';
  if FRoot = '' then
    Exit(False);
  SetLength(Args, 6);
  Args[0] := 'blame';
  Args[1] := '--porcelain';
  n := 2;
  if FIgnoreWhitespace then
  begin
    Args[n] := '-w';
    Inc(n);
  end;
  if ARef <> '' then
  begin
    { A ref that starts with "-" would be an option (--contents= reads
      any file), and an extension may pass any text. }
    if ARef[1] = '-' then
      Exit(False);
    Args[n] := ARef;
    Inc(n);
  end;
  Args[n] := '--';
  Args[n + 1] := APath;
  SetLength(Args, n + 2);
  Result := RunGit(FRoot, Args, AOutput);
end;

function TGittanRepo.LineHistory(const APath, ARef: string; AFrom, ATo, AMax: integer;
  out AOutput: string): boolean;
var
  Args: TStringArray;

begin
  AOutput := '';
  if FRoot = '' then
    Exit(False);
  Args := nil;
  AddArg(Args, '--literal-pathspecs');
  AddArg(Args, 'log');
  AddArg(Args, '--no-color');
  AddArg(Args, '--no-ext-diff');
  AddArg(Args, '-n');
  AddArg(Args, IntToStr(AMax));
  AddArg(Args, '--format=%x01%H%x1f%an%x1f%at%x1f%s');
  if FIgnoreWhitespace then
    AddArg(Args, '-w');
  if AFrom > 0 then
  begin
    { -L takes no path list: the file is part of the range. }
    AddArg(Args, '-L');
    AddArg(Args, Format('%d,%d:%s', [AFrom, ATo, APath]));
    if ARef <> '' then
      AddArg(Args, ARef);
  end
  else
  begin
    AddArg(Args, '-p');
    AddArg(Args, '--no-renames');
    if ARef <> '' then
      AddArg(Args, ARef);
    AddArg(Args, '--');
    AddArg(Args, APath);
  end;
  Result := RunGit(FRoot, Args, AOutput);
end;

function TGittanRepo.FileTimeline(const APath, ARef: string; AMax: integer;
  out ALog, AText: string): boolean;
var
  Ref: string;
begin
  ALog := '';
  AText := '';
  if FRoot = '' then
    Exit(False);
  Ref := ARef;
  if Ref = '' then
    Ref := 'HEAD';
  { The text as stored: a Git LFS pointer is what the diffs are of. }
  Result := RunGit(FRoot, ['cat-file', 'blob', Ref + ':' + APath], AText) and
    RunGit(FRoot, ['--literal-pathspecs', 'log', '--no-color', '--no-ext-diff', '--no-textconv',
    '--first-parent', '-m', '--follow', '-p', '-U0', '-n', IntToStr(AMax),
    '--format=%x01%H%x1f%an%x1f%at%x1f%s', Ref, '--', APath], ALog);
end;

initialization
  {$ifdef windows}
  OnGetTempDir := @UnicodeTempDir;
  {$endif}
  {$ifdef unix}
  InitCriticalSection(GSpawnLock);
  {$endif}
  InitCriticalSection(GConflictLock);
  InitCriticalSection(GSquashLock);
  GToolPath := MakeToolPath;
  GOldGitExes := TStringList.Create;
  GGitRuns := TList.Create;
  SetGitExe('');

finalization
  FreeGitRuns;
  GOldGitExes.Free;
  DoneCriticalSection(GConflictLock);
  DoneCriticalSection(GSquashLock);
  {$ifdef unix}
  DoneCriticalSection(GSpawnLock);
  {$endif}
end.
