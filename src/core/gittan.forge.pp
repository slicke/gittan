unit gittan.forge;

{** The service that hosts a repository, a forge (GitHub, GitLab,
  Bitbucket), as Gittan sees it: what a pull request is (TGittanPullRequest
  for the open repository's, TGittanForgePull for the user's across every
  repository), the background jobs that read them (their forge-specific
  part a virtual Ask), and TGittanForge, the class a forge inherits:
  its name, the tool it runs, the jobs it makes, the address of a file,
  a commit or an issue, and where a remote serves a pull request's head.
  Nothing here names a forge; GitHub is TGittanGitHubForge in
  gittan.github, and another forge is a unit of its own beside it,
  which registers its class as it loads (RegisterForge), so the rest of
  Gittan makes one through ForgeClass without naming it. Nothing here
  needs the LCL. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, gittan.job, gittan.reviews, gittan.checklogs;

const
  {** A pull request unchanged this many days is stale (IsStale). }
  StaleDays = 30;
  {** The widest and tallest picture of the user taken (PictureFits); a
    forge's are a few hundred pixels. }
  MaxPictureSide = 4096;

type
  {** Where a pull request stands. }
  TGittanPullState = (prOpen, prClosed, prMerged);

  {** What the reviews of a pull request add up to, as the forge decides
    it from its rules: none asked for, a review still required, approved,
    or changes requested. }
  TGittanReviewDecision = (rdNone, rdReviewRequired, rdApproved, rdChangesRequested);

  {** What one reviewer's review said. }
  TGittanReviewVerdict = (rvNone, rvCommented, rvApproved, rvChangesRequested, rvDismissed);

  {** The checks of a commit taken together: none, all passed, some still
    running, or one failed. }
  TGittanChecksState = (chkNone, chkPassed, chkPending, chkFailed);

  {** The latest review a reviewer gave a pull request. }
  TGittanLatestReview = record
    Login: string;
    Verdict: TGittanReviewVerdict;
  end;
  TGittanLatestReviews = array of TGittanLatestReview;

  {** One check of a pull request's head commit, by name: passed
    (skipped and neutral count), failed (cancelled, timed out and
    needing action count) or still pending. }
  TGittanForgeCheck = record
    Name: string;
    State: TGittanChecksState;
  end;
  TGittanForgeChecks = array of TGittanForgeCheck;

  {** One pull request of the open repository. Repo is its repository as
    "owner/name" (the path the forge serves it at). }
  TGittanPullRequest = record
    Number: integer;
    Repo, Title, Url, HeadRef, BaseRef, Author: string;
    { The commit at its head, '' when the forge gave none; for a merged
      one the last it was merged with. }
    HeadOid: string;
    State: TGittanPullState;
    ReviewDecision: TGittanReviewDecision;
    IsDraft: boolean;
    { The checks of the head commit: how many passed (or were skipped or
      neutral), failed (or were cancelled, timed out, or need action)
      and are still running or queued. }
    ChecksPassed, ChecksFailed, ChecksPending: integer;
    { Which runs of its checks failed, in a text that is another once one
      has run again, whatever came of it; '' when none failed. }
    FailedRuns: string;
    { When it was opened and last changed, in UTC (0 when the forge gave
      none), what it changes, and the names of its labels joined with
      ", ". }
    Created, Updated: TDateTime;
    Additions, Deletions, ChangedFiles: integer;
    Labels: string;
    { The latest review of each reviewer, and the logins of the users a
      review is asked of now (teams left out). }
    Reviews: array of TGittanLatestReview;
    { What the user's own latest review said, where the forge told it
      apart; Reviews may be cut short. }
    MyReview: TGittanReviewVerdict;
    Requested: array of string;
  end;
  TGittanPullRequests = array of TGittanPullRequest;

  {** One pull request of the user's, as the forge lists them across
    every repository. Repo is "owner/name"; Checks the head commit's
    checks as the forge sums them up, and CheckList each of them by
    name when the forge gives them (ChecksState sums them up again
    without the ones the user ignores; empty leaves Checks to stand),
    ChecksMore when the forge has more than the list holds;
    Reviews the latest review of each reviewer (bots included) and
    RequestedOf the names of those a review is asked of now (users'
    logins and teams' names); MyReview what the user's latest review
    of it said, a comment after an approval or a request for changes
    leaving that in force; Requested whether the user is asked for a
    review now, in person (a request a review clears, and a new one
    brings back); Feedback whether someone other than its author, and
    not a bot, has commented on it or reviewed it (among its last thirty
    comments and last thirty reviews); Clone the root of a local clone
    of its repository, from the folders the job was given (FindClones),
    else empty. }
  TGittanForgePull = record
    Repo: string;
    Number: integer;
    Title, Url, Author, HeadRef, BaseRef: string;
    State: TGittanPullState;
    ReviewDecision: TGittanReviewDecision;
    Checks: TGittanChecksState;
    CheckList: TGittanForgeChecks;
    ChecksMore: boolean;
    Reviews: TGittanLatestReviews;
    RequestedOf: array of string;
    MyReview: TGittanReviewVerdict;
    IsDraft, Requested, Feedback: boolean;
    Created, Updated: TDateTime;
    Clone: string;
  end;
  TGittanForgePulls = array of TGittanForgePull;

  {** The two lists of the forge view: the user's own open pull
    requests, and the ones waiting for their review. }
  TGittanForgeSection = (fsMine, fsReview);
  TGittanForgeSections = set of TGittanForgeSection;

  {** What makes a pull request need its author (NeedsAttention): changes
    asked for, its checks failing. }
  TGittanAttentionReason = (arChangesRequested, arChecksFailing);
  TGittanAttentionReasons = set of TGittanAttentionReason;

  {** The order of a list of pull requests (SortPulls): the last changed
    first, the newest first, the ones that need attention first. }
  TGittanPullOrder = (poUpdated, poNewest, poAttentionFirst);

  {** What a filter judges a pull request against besides itself: the
    time (UTC), the reasons that count as needing attention, and the
    checks the user ignores by name (nil for none). }
  TGittanFilterContext = record
    Now: TDateTime;
    Reasons: TGittanAttentionReasons;
    Ignored: TStrings;
  end;

  {** A filter's test: whether APull passes it. }
  TGittanPullTest = function(const APull: TGittanForgePull;
    const ACtx: TGittanFilterContext): boolean;

  {** A filter a forge offers on its lists (TGittanForge.Filters): Key
    names it in the settings (lower case letters, no comma), Caption is
    its item, Group the chip whose menu holds it (the standard ones
    are fgReview, fgChecks and fgMore; '' for a chip of its own, on or
    off with a click), Sections says which lists it is for, and Passes
    judges a pull request. The base's are StandardFilters; a forge
    adds its own or leaves some out. }
  TGittanForgeFilterDef = record
    Key, Caption, Group: string;
    Sections: TGittanForgeSections;
    Passes: TGittanPullTest;
  end;
  TGittanForgeFilterDefs = array of TGittanForgeFilterDef;

  {** A named set of filters of one section: Keys the filters' keys
    joined with commas (FilterKeys), Own whether the user made it (one
    the forge offers, StandardPresets, is not). }
  TGittanForgePreset = record
    Name: string;
    Section: TGittanForgeSection;
    Keys: string;
    Own: boolean;
  end;
  TGittanForgePresets = array of TGittanForgePreset;

const
  {** Every reason a pull request can need attention for, what counts
    unless the user leaves one out. }
  AllAttentionReasons = [arChangesRequested, arChecksFailing];

  {** The keys of the standard filters (StandardFilters). }
  fkFeedback = 'feedback';
  fkAttention = 'attention';
  fkWaiting = 'waiting';
  fkApproved = 'approved';
  fkChanges = 'changes';
  fkChecksFailing = 'checksfailing';
  fkChecksOk = 'checksok';
  fkNoDrafts = 'nodrafts';
  fkStale = 'stale';
  fkAskedOfMe = 'askedofme';
  fkNew = 'new';

  {** The groups of the standard filters, each a chip with a menu:
    the review's state, the checks, and the rest. }
  fgReview = 'Review';
  fgChecks = 'Checks';
  fgMore = 'More';

type

  {** What a web address is asked for: a file (Path, at Line when above
    0, in Commit, else on Branch, else the default branch), a commit
    (Commit), an issue or pull request (Number), or the page that opens
    a new pull request from Branch (in HeadRepo, "owner/repo", when it
    is pushed to another repository than the forge's, a fork). }
  TGittanWebKind = (wtFile, wtCommit, wtIssue, wtNewPull);
  TGittanWebTarget = record
    Kind: TGittanWebKind;
    Path, Commit, Branch, HeadRepo: string;
    { What a new pull request's page starts with; '' for the forge's own. }
    Base, Title, Body: string;
    Line, Number: integer;
  end;

{** A file's TGittanWebTarget. }
function FileTarget(const APath: string; ALine: integer;
  const ACommit, ABranch: string): TGittanWebTarget;
{** A commit's TGittanWebTarget. }
function CommitTarget(const ACommit: string): TGittanWebTarget;
{** An issue's or a pull request's TGittanWebTarget. }
function IssueTarget(ANumber: integer): TGittanWebTarget;
{** The TGittanWebTarget of a new pull request from ABranch, pushed to
  AHeadRepo ("owner/repo"; empty when not known). }
function NewPullTarget(const ABranch, AHeadRepo: string): TGittanWebTarget;

{** APulls without the ones ALogin has already approved or requested
  changes on (their latest review): a forge's search for the reviews
  asked of the user keeps a pull request asked of a team they are on
  after their review, which only a personal request loses. A review
  that only commented, or was dismissed, leaves the pull request in,
  and so does a request made of ALogin in person after their review
  (Requested). An empty ALogin leaves all in. }
function WithoutReviewed(const APulls: TGittanPullRequests;
  const ALogin: string): TGittanPullRequests;
{** The short line of the status bar: "PR #12 · Approved", "PR #12 · Draft",
  "PR #12 · Merged", with the review decision in words, and the checks
  after it when there are any: "checks ✓", "2 checks failing" or
  "3 checks pending". }
function PullRequestStatus(const APull: TGittanPullRequest): string;
{** The checks part of PullRequestStatus alone, empty without checks. }
function PullRequestChecks(const APull: TGittanPullRequest): string;
{** The state part of PullRequestStatus alone: Merged, Closed, Draft,
  Approved, Changes requested or Review required, else empty. }
function PullRequestNote(const APull: TGittanPullRequest): string;
{** The review decision in words: Approved, Changes requested, Review
  required, empty for none. }
function ReviewDecisionNote(ADecision: TGittanReviewDecision): string;
{** The first issue or pull request number a commit summary names, as
  "#123" (a digit must follow the sign, and the sign must not follow a
  word, so "C#5" is not one); 0 when it names none. }
function IssueNumber(const ASummary: string): integer;

{** Fills in the Clone of each of APulls with the first of ARoots (the
  roots of repositories, the likeliest first) one of whose remotes holds
  its repository; a root that is gone or no repository is passed over.
  Runs git once per root, in the caller's thread. }
procedure FindClones(var APulls: TGittanForgePulls; ARoots: TStrings);
{** Adds to ARoots, after them, the repositories beside them: the
  folders in each of their parent folders that hold a .git (a folder,
  or a file as a worktree or a submodule has), in name order, each once
  and none already in ARoots. }
procedure AddSiblingRepositories(ARoots: TStrings);

{** Whether a pull request listed as waiting for the user's review
  still is: an open one the user is asked for in person now, whatever
  they said before (a request made again after their review), or one
  whose latest review by the user neither approved it nor asked for
  changes. A forge keeps a request made of a team the user is on after
  their review, which only a personal request loses, and its search
  may still list one merged or closed a moment ago. }
function NeedsMyReview(const APull: TGittanForgePull): boolean;
{** AReview without the pull requests the user has reviewed, and the
  ones no longer open, by NeedsMyReview. }
function StillToReview(const AReview: TGittanForgePulls): TGittanForgePulls;
{** APulls without the ones that are no longer open: a forge's search
  for open pull requests may still list one merged or closed a moment
  ago, while the pull request itself says what it is. }
function OpenPulls(const APulls: TGittanForgePulls): TGittanForgePulls;
{** APulls without the ones nobody but their author has answered (no
  Feedback). }
function WithFeedback(const APulls: TGittanForgePulls): TGittanForgePulls;

{** The names of the checks ignored by the user, as one settings value
  (joined with bars, a bar or a backslash in a name after a backslash)
  and back; a name is trimmed, an empty one dropped. }
procedure SplitCheckNames(const AText: string; AInto: TStrings);
function JoinCheckNames(AList: TStrings): string;
{** Whether AName is one of AIgnored (nil for none; the case does not
  matter). }
function IsIgnoredCheck(const AName: string; AIgnored: TStrings): boolean;
{** The checks of APull summed up without the ones in AIgnored: failed
  when one fails, else pending when one is, else passed when any is
  left, else none; the forge's own sum (Checks) when it gave no
  list, or when it is worse and the list is not all of them
  (ChecksMore), since one not in the list may fail. }
function ChecksState(const APull: TGittanForgePull; AIgnored: TStrings = nil): TGittanChecksState;
{** The names of APull's checks in AState, the ignored ones left out,
  joined with ", ". }
function CheckNames(const APull: TGittanForgePull; AState: TGittanChecksState;
  AIgnored: TStrings = nil): string;
{** The names of APull's checks that are ignored, joined with ", ". }
function IgnoredCheckNames(const APull: TGittanForgePull; AIgnored: TStrings): string;
{** The checks chip of a card: "✓ checks" or "✓ 5 checks", "checks
  failing", "2 of 5 checks failing" or "1 check failing", the same
  for pending; empty without checks (AIgnored left out). }
function PullChecksNote(const APull: TGittanForgePull; AIgnored: TStrings = nil): string;
{** The checks line of a card: "Failing: npm audit, build" (or
  "Pending: …" when none fails) and "Ignored: codeql" for the checks
  ignored, joined with " · "; empty when there is nothing to say. }
function PullChecksDetail(const APull: TGittanForgePull; AIgnored: TStrings = nil): string;
{** The review chip of a card: Approved, Changes requested, "Waiting
  for anna" (one asked; "Waiting for you" when it is ALogin, the
  user), "Waiting for 2 reviewers", Review required (the forge asks
  for one and nobody is asked), else empty. }
function PullReviewNote(const APull: TGittanForgePull; const ALogin: string = ''): string;
{** The reviewers line of a card: each latest review as "anna
  approved", "bob requested changes" or "coderabbit commented", then
  "waiting for chef, team" (ALogin, the user, as "you", first), joined
  with " · "; a dismissed review is left out, and so is who is asked
  when PullReviewNote names them already (ReviewNoteNamesAsked). Empty
  when nobody has reviewed and nobody else is to be named. }
function PullReviewers(const APull: TGittanForgePull; const ALogin: string = ''): string;
{** Whether PullReviewNote names the one reviewer asked ("Waiting for
  anna"): one is asked and no review decided it. }
function ReviewNoteNamesAsked(const APull: TGittanForgePull): boolean;
{** Whether APull waits for someone else's review: a review is asked
  of someone and no changes are requested. }
function WaitsForReview(const APull: TGittanForgePull): boolean;
{** Whether APull needs its author to act for one of AReasons: changes
  were asked for, its checks fail (ChecksState without AIgnored). }
function NeedsAttention(const APull: TGittanForgePull;
  AReasons: TGittanAttentionReasons = AllAttentionReasons;
  AIgnored: TStrings = nil): boolean;
{** Whether APull has not changed for StaleDays at ANow (UTC): its
  last change, or its opening when it has none, that long ago. }
function IsStale(const APull: TGittanForgePull; ANow: TDateTime): boolean;

{** A filter context of ANow (UTC), AReasons and AIgnored. }
function FilterContext(ANow: TDateTime;
  AReasons: TGittanAttentionReasons = AllAttentionReasons;
  AIgnored: TStrings = nil): TGittanFilterContext;
{** The filters every forge has, in groups: of the user's own, with
  feedback, waiting for a reviewer, approved and changes requested
  (Review), checks failing and checks passing (Checks), needing
  attention, no drafts and stale (More); of the ones waiting for
  review, asked of me, new to me (no review of mine) and approved
  (Review), checks failing and checks passing (Checks), no drafts and
  stale (More). }
function StandardFilters: TGittanForgeFilterDefs;
{** The presets every forge has: of the user's own, Needs me
  (attention), Waiting on others (waiting, no drafts) and Ready to
  merge (approved, checks passing, no drafts); of the ones waiting
  for review, Asked of me (asked of me, no drafts), Ready for me
  (checks passing, no drafts) and New to me (new). }
function StandardPresets: TGittanForgePresets;
{** The index of the filter with AKey in ADefs, -1 for none. }
function FindFilter(const ADefs: TGittanForgeFilterDefs; const AKey: string): integer;
{** The filters of ADefs that are for ASection, in their order. }
function SectionFilters(const ADefs: TGittanForgeFilterDefs;
  ASection: TGittanForgeSection): TGittanForgeFilterDefs;
{** The groups of the filters of ADefs that are for ASection, each
  once, in the order they first come, '' (a chip of its own) left
  out. }
function FilterGroups(const ADefs: TGittanForgeFilterDefs;
  ASection: TGittanForgeSection): TStringArray;
{** Keys joined with commas: whether AKeys holds AKey; AKeys with AKey
  taken out when it is in, else added; whether A and B hold the same
  keys in any order; AKeys with only the keys ADefs has for ASection,
  in ADefs' order (what a settings value is taken through). }
function HasKey(const AKeys, AKey: string): boolean;
function ToggleKey(const AKeys, AKey: string): string;
function SameKeys(const A, B: string): boolean;
function KnownKeys(const AKeys: string; const ADefs: TGittanForgeFilterDefs;
  ASection: TGittanForgeSection): string;
{** APulls without the ones that fail any of the filters of ADefs
  named in AKeys (a key ADefs lacks is passed over), in their order. }
function FilterPulls(const APulls: TGittanForgePulls; const ADefs: TGittanForgeFilterDefs;
  const AKeys: string; const ACtx: TGittanFilterContext): TGittanForgePulls;
{** APulls in AOrder, poAttentionFirst counting AReasons without
  AIgnored; those the order does not tell apart keep the order they
  had (last changed first among the ones that need attention and
  among the rest). }
function SortPulls(const APulls: TGittanForgePulls; AOrder: TGittanPullOrder;
  AReasons: TGittanAttentionReasons = AllAttentionReasons;
  AIgnored: TStrings = nil): TGittanForgePulls;
{** The user's presets as one settings value and back: each as
  "mine|Name|key,key" or "review|…", joined with semicolons; a name
  loses those two signs (PresetName), and one without a name is
  dropped. ParsePresets marks them Own. }
function ParsePresets(const AText: string): TGittanForgePresets;
function JoinPresets(const APresets: TGittanForgePresets): string;
{** AName fit for a preset: trimmed, without bars and semicolons. }
function PresetName(const AName: string): string;
{** The index of the preset of ASection in APresets whose keys are
  AKeys (SameKeys), -1 for none. }
function FindPreset(const APresets: TGittanForgePresets; ASection: TGittanForgeSection;
  const AKeys: string): integer;
{** APull as a TGittanPullRequest, for what works on the repository's
  own pull requests (a comparison): the fields both have, the rest
  empty. }
function PullRequestOf(const APull: TGittanForgePull): TGittanPullRequest;


type
  {** Reads, in a thread since it goes to the network, the pull request
    of the branch checked out in a repository (ABranch only says which;
    empty skips it), the open pull requests of the repository, and the
    open ones waiting for the user's review (ReviewPulls), less the ones
    the user has reviewed (WithoutReviewed, by the login ALogin, which
    the job asks the forge for when none is given: Login after the job
    for the next one). A branch with no pull request is not a failure:
    HasPull is false and Error empty. The job also asks the remotes which
    local branches track a branch that is gone from them (GoneBranches),
    as a forge deletes a merged one. A forge fills in the Ask methods. }
  TGittanPullRequestJob = class(TGittanJob)
  private
    FRoot, FBranch, FLogin: string;
    FPull: TGittanPullRequest;
    FHasPull: boolean;
    FGone: TStringList;
    FPulls, FReviewPulls: TGittanPullRequests;
  protected
    {** The pull request of the branch checked out in Root; false when it
      has none or the forge could not say. }
    function AskBranchPull(out APull: TGittanPullRequest): boolean; virtual; abstract;
    {** The open pull requests of the repository at Root; false with the
      reason in AError when they could not be read. }
    function AskOpenPulls(out APulls: TGittanPullRequests; out AError: string): boolean;
      virtual; abstract;
    {** The open pull requests whose review is asked of the user, or of a
      team they are on; false when they could not be read. }
    function AskReviewPulls(out APulls: TGittanPullRequests): boolean; virtual; abstract;
    {** The login the forge knows the user by; false when it could not
      say. }
    function AskLogin(out ALogin: string): boolean; virtual; abstract;
    procedure Execute; override;
    property Root: string read FRoot;
  public
    constructor Create(const ARoot, ABranch, ALogin: string);
    destructor Destroy; override;
    property Branch: string read FBranch;
    {** The login the forge knows the user by, as given or as the forge
      answered; empty when it could not say. }
    property Login: string read FLogin;
    property Pull: TGittanPullRequest read FPull;
    property HasPull: boolean read FHasPull;
    {** The local branches whose upstream is deleted on its remote. }
    property GoneBranches: TStringList read FGone;
    property Pulls: TGittanPullRequests read FPulls;
    {** The open pull requests whose review is asked of the user, or of a
      team they are on, without the ones they have reviewed; empty when
      the forge could not list them. }
    property ReviewPulls: TGittanPullRequests read FReviewPulls;
    {** The forge's or its tool's message when the list could not be read
      (no remote on the forge, not logged in), else empty. }
    property Error: string read FError;
  end;

  {** Asks a forge, in a thread, for the user's pull requests across
    every repository. Login, Mine and Review hold the answer, Review
    already without the ones the user has reviewed (StillToReview); Error
    the forge's or its tool's message when it failed. ForgeName names the
    forge in a message. A forge fills in Ask. }
  TGittanForgeJob = class(TGittanJob)
  private
    FForgeName, FRoot, FLogin: string;
    FAvatarUrl, FKnownAvatarUrl, FAvatar: string;
    FMine, FReview: TGittanForgePulls;
    FMineLeft, FReviewLeft: integer;
    FClones: TStringList;
    FSiblings: boolean;
    function Cancelled: boolean;
    procedure FetchAvatar;
  protected
    {** The login and the two lists, the review list as the forge gives
      it; false with the reason in AError when they could not be read. }
    function Ask(out ALogin: string; out AMine, AReview: TGittanForgePulls;
      out AError: string): boolean; virtual; abstract;
    procedure Execute; override;
    property Root: string read FRoot;
    {** The address of the user's picture, which Ask sets when the forge
      gives one; Execute fetches it (Avatar). }
    property AvatarUrl: string read FAvatarUrl write FAvatarUrl;
    {** Ask says how many more of each list the forge has than it gave,
      when the forge gives a list a page at a time (MineLeft). }
    procedure SetLeft(AMine, AReview: integer);
  public
    constructor Create(const AForgeName, ARoot: string);
    destructor Destroy; override;
    {** The roots of the repositories to look for clones in, the likeliest
      first (FindClones), set before the job starts; empty looks for none. }
    property Clones: TStringList read FClones;
    {** Whether the repositories beside Clones are looked in too, after
      them (AddSiblingRepositories). }
    property Siblings: boolean read FSiblings write FSiblings;
    property ForgeName: string read FForgeName;
    property Login: string read FLogin;
    {** The address of the picture already held, set before the job
      starts: a picture at the same address is not fetched again, and
      Avatar stays empty. }
    property KnownAvatarUrl: string read FKnownAvatarUrl write FKnownAvatarUrl;
    {** The address of the user's picture as the forge gave it, '' for
      none, and the picture's bytes (PNG or JPEG) when it was fetched;
      empty when it was not (known already, no answer, too large). }
    property PictureUrl: string read FAvatarUrl;
    property Avatar: string read FAvatar;
    property Mine: TGittanForgePulls read FMine;
    property Review: TGittanForgePulls read FReview;
    {** How many more of each list the forge has than it gave (0 when it
      gave them all, or does not say). }
    property MineLeft: integer read FMineLeft;
    property ReviewLeft: integer read FReviewLeft;
    property Error: string read FError;
  end;

  {** What can be done to a pull request on the forge: a review that
    approves it, asks for changes or only comments; merging it with a
    merge commit, squashed or rebased; marking a draft ready for
    review. }
  TGittanPullAction = (plApprove, plRequestChanges, plComment, plMerge, plSquash,
    plRebaseMerge, plReady);

  {** Does one thing to a pull request on the forge, in a thread since
    it goes to the network: Action on pull request Number of Repo
    ("owner/name"), with Text as the review's words (what a request
    for changes needs, what a comment is, what an approval may carry).
    Ok says whether it went through, Error the forge's or its tool's
    words when it did not. A forge fills in Ask. }
  TGittanPullActionJob = class(TGittanJob)
  private
    FRoot, FRepo, FText: string;
    FNumber: integer;
    FAction: TGittanPullAction;
    FOk: boolean;
  protected
    {** Does the action; false with the reason in AError. }
    function Ask(out AError: string): boolean; virtual; abstract;
    procedure Execute; override;
    property Root: string read FRoot;
  public
    constructor Create(const ARoot, ARepo: string; ANumber: integer;
      AAction: TGittanPullAction; const AText: string);
    property Repo: string read FRepo;
    property Number: integer read FNumber;
    property Action: TGittanPullAction read FAction;
    property Text: string read FText;
    property Ok: boolean read FOk;
    property Error: string read FError;
  end;

  {** A pull request to open: from HeadBranch, as its remote names it, in
    HeadRepo ("owner/name", a fork when it is not the base's; empty when
    not known), into BaseBranch of the repository at RepoUrl (its
    address, from the forge's PullRepoUrl), with Title and Body, as a
    draft when IsDraft. }
  TGittanNewPull = record
    RepoUrl, BaseBranch, HeadRepo, HeadBranch, Title, Body: string;
    IsDraft: boolean;
  end;

  {** Opens the pull request New on the forge, in a thread since it goes
    to the network. Ok says whether it went through, Number and Url
    which it became (0 and '' when the forge's answer does not say),
    Error the forge's or its tool's words when it did not. A forge
    fills in Ask. }
  TGittanNewPullJob = class(TGittanJob)
  private
    FRoot, FUrl: string;
    FNew: TGittanNewPull;
    FNumber: integer;
    FOk: boolean;
  protected
    {** Opens it; false with the reason in AError. }
    function Ask(out ANumber: integer; out AUrl, AError: string): boolean; virtual; abstract;
    procedure Execute; override;
    property Root: string read FRoot;
  public
    constructor Create(const ARoot: string; const ANew: TGittanNewPull);
    property New: TGittanNewPull read FNew;
    property Ok: boolean read FOk;
    property Number: integer read FNumber;
    property Url: string read FUrl;
    property Error: string read FError;
  end;

  {** Reads the failing checks of pull request Number of Repo
    ("owner/name", or "host/owner/name" as HostedRepo gives it) with
    their logs, in a thread since it goes to the network. Head is the
    commit they ran on. Logs holds them, a check whose log could not be read with
    the reason in its own Error; Error says why the checks themselves
    could not. A forge fills in Ask. }
  TGittanChecksJob = class(TGittanJob)
  private
    FRoot, FRepo: string;
    FNumber: integer;
    FLogs: TGittanCheckLogs;
    FHead: string;
  protected
    {** The failing checks and the commit at the head they are of; false
      with the reason in AError. It gives up early once the job is
      Terminated. }
    function Ask(out ALogs: TGittanCheckLogs; out AHead, AError: string): boolean;
      virtual; abstract;
    procedure Execute; override;
    property Root: string read FRoot;
  public
    constructor Create(const ARoot, ARepo: string; ANumber: integer);
    property Repo: string read FRepo;
    property Number: integer read FNumber;
    property Logs: TGittanCheckLogs read FLogs;
    property Head: string read FHead;
    property Error: string read FError;
  end;

  {** Has the forge run the failed jobs of Runs (CheckRuns) of Repo (as
    TGittanChecksJob has it) again, in a thread since it goes to the network. Ok says whether it
    took every one, Error the forge's or its tool's words when it did
    not. A forge fills in Ask. }
  TGittanRerunJob = class(TGittanJob)
  private
    FRoot, FRepo: string;
    FRuns: TStringArray;
    FOk: boolean;
  protected
    {** Runs them again; false with the reason in AError. }
    function Ask(out AError: string): boolean; virtual; abstract;
    procedure Execute; override;
    property Root: string read FRoot;
  public
    constructor Create(const ARoot, ARepo: string; const ARuns: TStringArray);
    property Repo: string read FRepo;
    property Runs: TStringArray read FRuns;
    property Ok: boolean read FOk;
    property Error: string read FError;
  end;

  {** Asks the forge, in a thread since it goes to the network, which
    commit pull request Number of Repo (as TGittanChecksJob has it) was at when the
    user last reviewed it: Reviewed, '' when they have not, and Head,
    where it is now. Error says why it could not be told. A forge fills
    in Ask. }
  TGittanReviewedJob = class(TGittanJob)
  private
    FRoot, FRepo, FReviewed, FHead: string;
    FNumber: integer;
    FBaseMoved: boolean;
  protected
    {** The two commits; false with the reason in AError. }
    function Ask(out AReviewed, AHead, AError: string): boolean; virtual; abstract;
    procedure Execute; override;
    {** For Ask: the base branch was changed or rewritten since. }
    procedure SetBaseMoved(AValue: boolean);
    property Root: string read FRoot;
  public
    constructor Create(const ARoot, ARepo: string; ANumber: integer);
    property Repo: string read FRepo;
    property Number: integer read FNumber;
    property Reviewed: string read FReviewed;
    {** Whether the pull request got another base branch, or that branch
      another history, after the review; False where the forge does not
      tell. }
    property BaseMoved: boolean read FBaseMoved;
    property Head: string read FHead;
    property Error: string read FError;
  end;

  {** An account the forge's tool is logged in to: Login on Host
    ("github.com"), Active for the one the tool uses on that host. }
  TGittanForgeAccount = record
    Host, Login: string;
    Active: boolean;
  end;
  TGittanForgeAccounts = array of TGittanForgeAccount;
  {** Accounts by forge, one entry per registered forge in their order. }
  TGittanForgeAccountsList = array of TGittanForgeAccounts;

  {** A forge, reached through its command line tool (Cli, a path to it).
    A forge inherits it and fills in the abstract methods; the jobs it
    makes are its own kinds of the jobs above and of TGittanReviewJob,
    which take what they need from it when they are made, so a job may
    outlive the forge (the settings change while it runs). }
  TGittanForge = class
  private
    FCli: string;
  public
    constructor Create(const ACli: string); virtual;
    {** The forge's name, as the interface shows it and the settings
      keep its section under: "GitHub". }
    class function Name: string; virtual; abstract;
    {** The name of its tool, as found on the search path: "gh". }
    class function CliName: string; virtual; abstract;
    {** Whether a remote on AHost (as RemoteHost gives it, "github.com")
      is on this forge, so a repository with it gets this forge
      (ForgeClassFor). }
    class function HostsRemote(const AHost: string): boolean; virtual; abstract;
    {** The accounts the tool is logged in to, each host's in the tool's
      order, read from the tool's own files without running it (cheap,
      main thread only, as a poll asks). None for a forge that keeps no
      such list, the base's answer. }
    class function Accounts: TGittanForgeAccounts; virtual;
    {** Why the account on a host is not the tool's active one, when
      something outside the tool's login decides it (a token in the
      environment); empty otherwise, the base's answer. }
    class function AccountsNote: string; virtual;
    {** The tool's arguments that log it in, after its name ("auth login"):
      it asks its questions, so it runs in a terminal. Empty when the
      forge cannot say, the base's answer. }
    class function LoginArgs: string; virtual;
    {** Whether AError, a job's, says the tool is logged out or its login
      no longer holds, so the user is to log in rather than read it. The
      base never says so. }
    class function NeedsLogin(const AError: string): boolean; virtual;
    {** What the tool's environment gets when it runs for an extension
      (Gittan.forge.cli), "NAME=value" each: its prompts and its update
      notice off, since nobody could answer the one and the other would
      land in stderr. None, the base's answer. }
    class function CliEnv: TStringArray; virtual;
    {** Whether an extension may run the tool with AArgs
      (Gittan.forge.cli): what reads the forge with the user's account
      or changes what is on it, never what runs another program, reads
      or writes a local file or works in a local clone; the reason
      otherwise. The base allows nothing, so a forge opens its tool to
      extensions only by saying what of it is safe. }
    class function CliAllows(const AArgs: array of string; out AReason: string): boolean;
      virtual;
    {** The filters the forge view offers on this forge's lists, and
      the presets of them it names: the base's are StandardFilters and
      StandardPresets; a forge with its own notions (a pipeline, an
      approval rule) adds to them or leaves some out. The user's own
      presets are kept in the settings beside them. }
    class function Filters: TGittanForgeFilterDefs; virtual;
    class function Presets: TGittanForgePresets; virtual;
    property Cli: string read FCli;
    {** Makes ALogin the tool's active account on AHost, for the tool
      everywhere (a terminal too); false with the reason in AError. The
      base cannot. Runs the tool and waits for it. }
    function SwitchAccount(const AHost, ALogin: string; out AError: string): boolean;
      virtual;
    {** The tool's version, from its own --version, as "gh 2.62.0"; false
      when it could not be run. }
    function Version(out AVersion: string): boolean; virtual; abstract;
    {** A job for the open repository at ARoot's pull requests, see
      TGittanPullRequestJob. Not started. }
    function PullJob(const ARoot, ABranch, ALogin: string): TGittanPullRequestJob;
      virtual; abstract;
    {** A job for the review threads and the conversation of pull request
      ANumber of ARepo ("owner/name"), see TGittanReviewJob. Not started. }
    function ReviewJob(const ARoot, ARepo: string; ANumber: integer): TGittanReviewJob;
      virtual; abstract;
    {** A job for the user's pull requests across every repository, see
      TGittanForgeJob; ARoot is a folder to run in. Not started. }
    function AccountJob(const ARoot: string): TGittanForgeJob; virtual; abstract;
    {** The web address of ATarget for the repository at ARoot; false with
      the reason in AError when there is none (no remote on the forge). }
    function WebUrl(const ARoot: string; const ATarget: TGittanWebTarget;
      out AUrl, AError: string): boolean; virtual; abstract;
    {** The repository ("owner/name"), the file and the line (0 for none)
      of the web address of a file on the forge in some commit or on some
      branch, as a comment links to it; false for any other address. }
    function FileOfWebUrl(const AUrl: string; out ARepo, APath: string;
      out ALine: integer): boolean; virtual; abstract;
    {** The ref a remote of the forge serves pull request ANumber's head
      at, for git fetch: "refs/pull/12/head". }
    function PullRef(ANumber: integer): string; virtual; abstract;
    {** Whether the forge can act on a pull request (ActionJob gives a
      job); the base cannot. }
    class function HasPullActions: boolean; virtual;
    {** A job that does AAction to pull request ANumber of ARepo
      ("owner/name") with AText, see TGittanPullActionJob; ARoot is a
      folder to run in. Not started; nil from a forge without actions
      (the base). }
    function ActionJob(const ARoot, ARepo: string; ANumber: integer;
      AAction: TGittanPullAction; const AText: string): TGittanPullActionJob; virtual;
    {** Whether the forge can open a pull request (NewPullJob gives a
      job); without it Gittan opens the forge's page for one
      (wtNewPull). }
    class function CanOpenPulls: boolean; virtual;
    {** Where a repository keeps the text a new pull request starts
      with, paths from its root in the order they are looked for, their
      case ignored; none in the base. }
    class function PullTemplates: TStringArray; virtual;
    {** The address of the repository a pull request from the clone at
      ARoot goes to (the parent of a fork, when the tool says so); false
      with the reason. False in the base. }
    function PullRepoUrl(const ARoot: string; out AUrl, AError: string): boolean; virtual;
    {** A job that opens ANew, see TGittanNewPullJob; ARoot is a folder
      to run in. Not started; nil from a forge that cannot (the base). }
    function NewPullJob(const ARoot: string; const ANew: TGittanNewPull): TGittanNewPullJob;
      virtual;
    {** Whether the forge gives the logs of the checks that fail
      (ChecksJob gives a job) and runs them again (RerunJob); the base
      does not. }
    class function HasCheckLogs: boolean; virtual;
    {** A job for the failing checks of pull request ANumber of ARepo
      ("owner/name", with the host in front as HostedRepo gives it), see TGittanChecksJob; ARoot is a folder to run in.
      Not started; nil from a forge without (the base). }
    function ChecksJob(const ARoot, ARepo: string; ANumber: integer): TGittanChecksJob;
      virtual;
    {** A job that runs the failed jobs of ARuns again, ARepo as in
      ChecksJob, see TGittanRerunJob. Not started; nil from a forge without. }
    function RerunJob(const ARoot, ARepo: string; const ARuns: TStringArray): TGittanRerunJob;
      virtual;
    {** Whether the forge knows the commit a review was made of
      (ReviewedJob gives a job); the base does not. }
    class function KnowsReviewed: boolean; virtual;
    {** A job for the commit the user last reviewed of pull request
      ANumber of ARepo (as in ChecksJob), see TGittanReviewedJob. Not started; nil from a
      forge that does not know (the base). }
    function ReviewedJob(const ARoot, ARepo: string; ANumber: integer): TGittanReviewedJob;
      virtual;
  end;
  TGittanForgeClass = class of TGittanForge;
  TGittanForgeClasses = array of TGittanForgeClass;

{** A title for a pull request from ABranch when no commit gives one: the
  name after its last slash, its dashes and underscores as spaces and
  its first letter a capital, "feature/dark-mode" as "Dark mode". }
function PullTitleOfBranch(const ABranch: string): string;

{** The text a new pull request starts with: the body of its commit, when
  it has only one, over the repository's template; either may be empty. }
function PullBodyOf(const ACommitBody, ATemplate: string): string;

{** What AAction did, in a message: "Approved", "Requested changes on",
  "Commented on", "Merged", "Squashed and merged", "Rebased and merged",
  "Marked ready for review", followed by the pull request's number by
  the caller. }
function PullActionDone(AAction: TGittanPullAction): string;

{** What AAction does while it runs, for a status: "Approving",
  "Requesting changes on", "Commenting on", "Merging", "Squashing and
  merging", "Rebasing and merging", "Marking ready for review",
  followed by the pull request's number by the caller. }
function PullActionDoing(AAction: TGittanPullAction): string;

{** Whether AAction is a review: it may carry words (Text), which a
  request for changes and a comment must. }
function PullActionIsReview(AAction: TGittanPullAction): boolean;

{** Whether AAction merges the pull request. }
function PullActionMerges(AAction: TGittanPullAction): boolean;

{** Whether AAction fits APull as it is: an open pull request the
  forge knows (a number and its repository); a draft can be marked
  ready but not merged, and only a draft marked ready; and AViewer, the
  login the forge knows the user as ('' when not known), neither
  approves a pull request of their own nor requests changes on it,
  which a forge refuses, though they may comment. Whether the forge
  acts at all is the caller's to know. }
function PullActionFits(const APull: TGittanPullRequest; AAction: TGittanPullAction;
  const AViewer: string = ''): boolean;

type
  {** What comes next for a pull request of the forge view, the step a
    card offers as a button: nothing, the user's review of it, or
    merging it. }
  TGittanPullNext = (pnNone, pnReview, pnMerge);

{** The pull requests of APulls that AText finds, in their order: each
  of its words, without regard to case, in the number ("#12" or "12"),
  the title, the repository, the author or the head branch; all of
  them for an empty AText. }
function SearchPulls(const APulls: TGittanForgePulls; const AText: string): TGittanForgePulls;

{** The next step for APull in ASection: one waiting for the user's
  review is reviewed; one of their own is merged once nothing Gittan
  knows of stands in its way: it is open and no draft, its checks (the
  ones in AIgnored left out) neither fail nor run, and it is approved,
  or needs no review and none is asked of anyone. }
function PullNext(const APull: TGittanForgePull; ASection: TGittanForgeSection;
  AIgnored: TStrings = nil): TGittanPullNext;

{** Whether ALogin, the login the forge knows the user as ('' when not
  known), has reviewed APull, so what changed since can be asked for;
  never for a pull request of their own. }
function ReviewedBy(const APull: TGittanPullRequest; const ALogin: string): boolean;

{** Adds AClass to the forges Gittan knows; a forge's unit calls it in
  its initialization. }
procedure RegisterForge(AClass: TGittanForgeClass);
{** The forge Gittan uses where no repository decides, as for the
  user's pull requests across every repository: the first registered
  (GitHub, the one forge so far); nil while none is. }
function ForgeClass: TGittanForgeClass;
{** Every forge registered, in the order they were. }
function RegisteredForges: TGittanForgeClasses;
{** The forge of a repository whose remotes are AUrls (as
  ResolvedRemoteUrlsIn gives them, a "remote.<name>.url <url>" line
  each): the first registered that hosts one of them, the remotes taken
  in order; a host of an ssh URL no forge takes is looked up in ASshConfig
  (SshHostName; the text of ~/.ssh/config, UserSshConfig) and asked
  again, so github-work aliasing github.com is GitHub. Nil when none
  does (no remote, or none on a known forge). }
function ForgeClassFor(const AUrls: string; const ASshConfig: string): TGittanForgeClass;
  overload;
{** As above with the user's ~/.ssh/config, read only when the hosts as
  they are give no forge and one of them is an ssh remote's, and then
  only the aliases looked up. }
function ForgeClassFor(const AUrls: string): TGittanForgeClass; overload;
{** The tool AForge's features run, the one rule for the forge view
  (TGittanApp.ForgeCli), the extensions (Gittan.forge, Gittan.app
  .setting) and the rest: '' for no forge or while hosting is off
  (AHosting false), else APath, the settings' path for it
  (TGittanSettings.ForgeCliPath), '' when no file is there (a bare name
  is looked up with FindTool), else the one FindTool finds ('' for
  none). }
function ForgeTool(AForge: TGittanForgeClass; AHosting: boolean; const APath: string): string;
{** The active accounts of AAccounts as one string, "host=login" a line
  each, for telling whether the user switched: equal keys, the same
  accounts in use. }
function ActiveAccountsKey(const AAccounts: TGittanForgeAccounts): string;
{** Writes the user's picture to AFile for the next start, so the chrome
  has it before the forge has answered: the forge's name, the login and
  the picture's address, a line each, then the bytes; through a
  temporary file (WriteFileReplacing), so a cut write leaves the old
  one. False, raising nothing, when it could not be written. }
function SaveForgePicture(const AFile, AForgeName, ALogin, AUrl, ABytes: string): boolean;
{** Reads a picture written by SaveForgePicture; false, and everything
  empty, when there is no such file, it is not one, it is larger than
  a picture taken could make it (read no further then) or its bytes are
  no picture PictureFits takes. }
function LoadForgePicture(const AFile: string; out AForgeName, ALogin, AUrl,
  ABytes: string): boolean;
{** The width and height ABytes declare, from a PNG's IHDR or a JPEG's
  start of frame, without decoding them; false for anything else. }
function PictureSize(const ABytes: string; out AWidth, AHeight: integer): boolean;
{** Whether ABytes is a PNG or JPEG of at most MaxPictureSide pixels a
  side, so decoding it takes little memory. }
function PictureFits(const ABytes: string): boolean;
{** Keeps AForge as the forge of AClass with the tool ACli: left as it
  is when it already is, else freed and made again, or left nil without
  a class or a tool. True when it changed, so what the old one found can
  be dropped. }
function KeepForge(var AForge: TGittanForge; AClass: TGittanForgeClass;
  const ACli: string): boolean;
{** The host name ssh connects to for AHost by AConfig (an ssh_config's
  text): the HostName of the first Host block whose patterns match it
  (* and ? wildcards, ! to exclude, case ignored; %h is AHost; the
  value may be in double quotes), the lines before the first Host applying to all; AHost itself when none
  sets one. Match blocks and Include are not followed. }
function SshHostName(const AHost, AConfig: string): string;
{** The text of the user's ~/.ssh/config, empty when there is none. }
function UserSshConfig: string;
{** The host of a remote's URL in lower case, without the user and the
  port: "github.com" of https://github.com/o/r.git, git@github.com:o/r.git
  and ssh://git@github.com:22/o/r; empty for a local path or a file://
  URL. }
function RemoteHost(const AUrl: string): string;
{** The repository's path on its host of a remote's URL, without ".git"
  and the slashes around it: "o/r" of https://github.com/o/r.git,
  git@github.com:o/r and ssh://git@github.com:22/o/r/; empty where
  RemoteHost is. }
function RemoteRepoPath(const AUrl: string): string;
{** ARepo ("owner/name") with the host of AUrl, an address on its forge,
  in front: "ghe.example.org/owner/name", so a tool logged in to several
  hosts asks the right one; ARepo alone when AUrl names no host. }
function HostedRepo(const ARepo, AUrl: string): string;

implementation

uses
  gittan.git, gittan.http, gittan.textfile;

const
  { The largest picture taken, in bytes; a forge's are a few KB. }
  MaxAvatarBytes = 1024 * 1024;

var
  Forges: array of TGittanForgeClass;

procedure RegisterForge(AClass: TGittanForgeClass);
begin
  SetLength(Forges, Length(Forges) + 1);
  Forges[High(Forges)] := AClass;
end;

function ForgeClass: TGittanForgeClass;
begin
  if Length(Forges) = 0 then
    Exit(nil);
  Result := Forges[0];
end;

function RegisteredForges: TGittanForgeClasses;
begin
  Result := Copy(Forges);
end;

{ The registered forge that hosts AHost, nil for none. }
function ForgeOfHost(const AHost: string): TGittanForgeClass;
var
  i: integer;
begin
  for i := 0 to High(Forges) do
    if Forges[i].HostsRemote(AHost) then
      Exit(Forges[i]);
  Result := nil;
end;

{ Whether AUrl goes over ssh: user@host:path, or an ssh:// URL. }
function IsSshUrl(const AUrl: string): boolean;
var
  p: integer;
begin
  p := Pos('://', AUrl);
  if p = 0 then
    Result := RemoteHost(AUrl) <> ''
  else
    Result := Pos('ssh', LowerCase(Copy(AUrl, 1, p - 1))) > 0;
end;

{ The remotes in order, each host asked of the forges as it is, unless
  AAliasesOnly (a pass that did so already), then an ssh remote's host
  as ASshConfig resolves it when that differs. }
function ForgeClassIn(const AUrls, ASshConfig: string; AAliasesOnly: boolean): TGittanForgeClass;
var
  Line, Url, Host, Alias: string;
  p: integer;
begin
  for Line in AUrls.Split([#10]) do
  begin
    p := Pos(' ', Line);
    if p = 0 then
      Continue;
    Url := Trim(Copy(Line, p + 1, MaxInt));
    Host := RemoteHost(Url);
    if Host = '' then
      Continue;
    if not AAliasesOnly then
    begin
      Result := ForgeOfHost(Host);
      if Result <> nil then
        Exit;
    end;
    if IsSshUrl(Url) and (ASshConfig <> '') then
    begin
      Alias := LowerCase(SshHostName(Host, ASshConfig));
      if Alias <> Host then
      begin
        Result := ForgeOfHost(Alias);
        if Result <> nil then
          Exit;
      end;
    end;
  end;
  Result := nil;
end;

{ Whether one of AUrls is an ssh remote's, whose host may be an alias. }
function HasSshUrl(const AUrls: string): boolean;
var
  Line: string;
  p: integer;
begin
  for Line in AUrls.Split([#10]) do
  begin
    p := Pos(' ', Line);
    if (p > 0) and IsSshUrl(Trim(Copy(Line, p + 1, MaxInt))) then
      Exit(True);
  end;
  Result := False;
end;

function ForgeClassFor(const AUrls: string; const ASshConfig: string): TGittanForgeClass;
begin
  Result := ForgeClassIn(AUrls, ASshConfig, False);
end;

function ForgeTool(AForge: TGittanForgeClass; AHosting: boolean; const APath: string): string;
begin
  if (AForge = nil) or not AHosting then
    Result := ''
  else if APath = '' then
    Result := FindTool(AForge.CliName)
  else if ExtractFilePath(APath) = '' then
    { A bare name, as the settings may hold: looked up as one. }
    Result := FindTool(APath)
  else if FileExists(APath) then
    Result := APath
  else
    { A path that is gone is no tool: not another gh found in its
      place, which the user did not pick. }
    Result := '';
end;

function ForgeClassFor(const AUrls: string): TGittanForgeClass;
begin
  { The config only when a host is not known as it is, and only the
    aliases then: the hosts were asked already. }
  Result := ForgeClassIn(AUrls, '', False);
  if (Result = nil) and HasSshUrl(AUrls) then
    Result := ForgeClassIn(AUrls, UserSshConfig, True);
end;

function SaveForgePicture(const AFile, AForgeName, ALogin, AUrl, ABytes: string): boolean;
begin
  try
    Result := WriteFileReplacing(AFile, AForgeName + #10 + ALogin + #10 + AUrl + #10 +
      ABytes);
  except
    Result := False;
  end;
end;

function LoadForgePicture(const AFile: string; out AForgeName, ALogin, AUrl,
  ABytes: string): boolean;
var
  Stream: TFileStream;
  All: string;
  Lines: array[0..2] of string;
  i, p, q: integer;
begin
  Result := False;
  AForgeName := '';
  ALogin := '';
  AUrl := '';
  ABytes := '';
  if not FileExists(AFile) then
    Exit;
  try
    Stream := TFileStream.Create(AFile, fmOpenRead or fmShareDenyWrite);
    try
      { The largest picture taken and room for the three lines. }
      if Stream.Size > MaxAvatarBytes + 64 * 1024 then
        Exit;
      SetLength(All, Stream.Size);
      if All <> '' then
        Stream.ReadBuffer(All[1], Length(All));
    finally
      Stream.Free;
    end;
  except
    Exit;
  end;
  { The three lines, then the bytes. }
  p := 1;
  for i := 0 to 2 do
  begin
    q := p;
    while (q <= Length(All)) and (All[q] <> #10) do
      Inc(q);
    if q > Length(All) then
      Exit;
    Lines[i] := Copy(All, p, q - p);
    p := q + 1;
  end;
  ABytes := Copy(All, p, Length(All));
  if (Lines[0] = '') or (Lines[1] = '') or not PictureFits(ABytes) then
  begin
    ABytes := '';
    Exit;
  end;
  AForgeName := Lines[0];
  ALogin := Lines[1];
  AUrl := Lines[2];
  Result := True;
end;

function PictureSize(const ABytes: string; out AWidth, AHeight: integer): boolean;

  function Byte_(i: integer): integer;
  begin
    Result := Ord(ABytes[i]);
  end;

  function Word16(i: integer): integer;
  begin
    Result := Byte_(i) shl 8 or Byte_(i + 1);
  end;

  function Word32(i: integer): int64;
  begin
    Result := int64(Word16(i)) shl 16 or Word16(i + 2);
  end;

var
  p, Marker: integer;
  W, H: int64;
begin
  Result := False;
  AWidth := 0;
  AHeight := 0;
  { PNG: the signature, then IHDR first with the width and height. }
  if (Length(ABytes) >= 24) and (Copy(ABytes, 1, 8) = #137'PNG'#13#10#26#10) and
    (Copy(ABytes, 13, 4) = 'IHDR') then
  begin
    W := Word32(17);
    H := Word32(21);
    if (W > MaxInt) or (H > MaxInt) then
      Exit;
    AWidth := W;
    AHeight := H;
    Exit(True);
  end;
  { JPEG: the segments after SOI up to a start of frame (C0 to CF but
    DHT C4, JPG C8 and DAC CC), whose height and width follow the
    precision. }
  if (Length(ABytes) < 4) or (Byte_(1) <> $FF) or (Byte_(2) <> $D8) then
    Exit;
  p := 3;
  while p + 1 <= Length(ABytes) do
  begin
    if Byte_(p) <> $FF then
      Exit;
    Marker := Byte_(p + 1);
    if Marker = $FF then
    begin
      { A fill byte. }
      Inc(p);
      Continue;
    end;
    Inc(p, 2);
    { Markers with no length: TEM and RST0 to RST7. }
    if (Marker = $01) or (Marker in [$D0..$D7]) then
      Continue;
    if (Marker = $D9) or (Marker = $DA) or (p + 1 > Length(ABytes)) then
      Exit;
    if (Marker in [$C0..$CF]) and not (Marker in [$C4, $C8, $CC]) then
    begin
      if p + 6 > Length(ABytes) then
        Exit;
      AHeight := Word16(p + 3);
      AWidth := Word16(p + 5);
      Exit(True);
    end;
    if Word16(p) < 2 then
      Exit;
    Inc(p, Word16(p));
  end;
end;

function PictureFits(const ABytes: string): boolean;
var
  W, H: integer;
begin
  Result := PictureSize(ABytes, W, H) and (W > 0) and (H > 0) and (W <= MaxPictureSide) and
    (H <= MaxPictureSide);
end;

function KeepForge(var AForge: TGittanForge; AClass: TGittanForgeClass;
  const ACli: string): boolean;
begin
  if Assigned(AForge) then
    Result := (AForge.ClassType <> AClass) or (AForge.Cli <> ACli)
  else
    Result := (AClass <> nil) and (ACli <> '');
  if not Result then
    Exit;
  FreeAndNil(AForge);
  if (AClass <> nil) and (ACli <> '') then
    AForge := AClass.Create(ACli);
end;

{ Whether AText matches APattern, * any run and ? any one character,
  case ignored. }
function GlobMatch(const AText, APattern: string): boolean;

  function Match(t, p: integer): boolean;
  begin
    while p <= Length(APattern) do
    begin
      case APattern[p] of
        '*':
          begin
            while (p <= Length(APattern)) and (APattern[p] = '*') do
              Inc(p);
            if p > Length(APattern) then
              Exit(True);
            while t <= Length(AText) do
            begin
              if Match(t, p) then
                Exit(True);
              Inc(t);
            end;
            Exit(False);
          end;
        '?':
          if t > Length(AText) then
            Exit(False);
      else
        if (t > Length(AText)) or (LowerCase(AText[t]) <> LowerCase(APattern[p])) then
          Exit(False);
      end;
      Inc(t);
      Inc(p);
    end;
    Result := t > Length(AText);
  end;

begin
  Result := Match(1, 1);
end;

function SshHostName(const AHost, AConfig: string): string;
var
  Line, Keyword, Args, Pattern: string;
  Applies, Any, Excluded: boolean;
  p: integer;
begin
  Applies := True;
  for Line in AConfig.Split([#10]) do
  begin
    Args := Trim(Line);
    p := Pos('#', Args);
    if p > 0 then
      Args := Trim(Copy(Args, 1, p - 1));
    if Args = '' then
      Continue;
    { "Keyword value" or "Keyword=value". }
    p := 1;
    while (p <= Length(Args)) and not (Args[p] in [' ', #9, '=']) do
      Inc(p);
    Keyword := LowerCase(Copy(Args, 1, p - 1));
    Args := Trim(Copy(Args, p, MaxInt));
    if (Args <> '') and (Args[1] = '=') then
      Args := Trim(Copy(Args, 2, MaxInt));
    if Keyword = 'host' then
    begin
      Any := False;
      Excluded := False;
      for Pattern in Args.Split([' ', #9], TStringSplitOptions.ExcludeEmpty) do
        if (Pattern[1] = '!') and GlobMatch(AHost, Copy(Pattern, 2, MaxInt)) then
          Excluded := True
        else if (Pattern[1] <> '!') and GlobMatch(AHost, Pattern) then
          Any := True;
      Applies := Any and not Excluded;
    end
    else if Keyword = 'match' then
      Applies := False
    else if Applies and (Keyword = 'hostname') and (Args <> '') then
    begin
      { ssh takes a value in double quotes as well. }
      if (Length(Args) >= 2) and (Args[1] = '"') and (Args[Length(Args)] = '"') then
        Args := Trim(Copy(Args, 2, Length(Args) - 2));
      if Args <> '' then
        Exit(StringReplace(Args, '%h', AHost, [rfReplaceAll]));
    end;
  end;
  Result := AHost;
end;

function UserSshConfig: string;
var
  Lines: TStringList;
begin
  Result := '';
  Lines := TStringList.Create;
  try
    try
      Lines.LoadFromFile(IncludeTrailingPathDelimiter(GetUserDir) + '.ssh' +
        PathDelim + 'config');
      Result := Lines.Text;
    except
      Result := '';
    end;
  finally
    Lines.Free;
  end;
end;

function RemoteHost(const AUrl: string): string;
var
  S: string;
  p, Colon, Slash: integer;
begin
  S := Trim(AUrl);
  p := Pos('://', S);
  if p > 0 then
  begin
    if SameText(Copy(S, 1, p - 1), 'file') then
      Exit('');
    S := Copy(S, p + 3, MaxInt);
    Slash := Pos('/', S);
    if Slash > 0 then
      S := Copy(S, 1, Slash - 1);
  end
  else
  begin
    { user@host:path; a colon after a slash, or a drive letter's, is a
      local path's. }
    Colon := Pos(':', S);
    Slash := Pos('/', S);
    if (Colon <= 2) or ((Slash > 0) and (Slash < Colon)) then
      Exit('');
  end;
  p := LastDelimiter('@', S);
  if p > 0 then
    S := Copy(S, p + 1, MaxInt);
  Colon := Pos(':', S);
  if Colon > 0 then
    S := Copy(S, 1, Colon - 1);
  Result := LowerCase(S);
end;

function HostedRepo(const ARepo, AUrl: string): string;
begin
  Result := RemoteHost(AUrl);
  if (Result = '') or (ARepo = '') then
    Result := ARepo
  else
    Result := Result + '/' + ARepo;
end;

function RemoteRepoPath(const AUrl: string): string;
var
  S: string;
  p: integer;
begin
  Result := '';
  if RemoteHost(AUrl) = '' then
    Exit;
  S := Trim(AUrl);
  p := Pos('://', S);
  if p > 0 then
  begin
    S := Copy(S, p + 3, MaxInt);
    p := Pos('/', S);
    if p = 0 then
      Exit;
    S := Copy(S, p + 1, MaxInt);
  end
  else
    S := Copy(S, Pos(':', S) + 1, MaxInt);
  while (S <> '') and (S[Length(S)] = '/') do
    SetLength(S, Length(S) - 1);
  while (S <> '') and (S[1] = '/') do
    Delete(S, 1, 1);
  if SameText(Copy(S, Length(S) - 3, 4), '.git') then
    SetLength(S, Length(S) - 4);
  Result := S;
end;

function FileTarget(const APath: string; ALine: integer;
  const ACommit, ABranch: string): TGittanWebTarget;
begin
  Result := Default(TGittanWebTarget);
  Result.Kind := wtFile;
  Result.Path := APath;
  Result.Line := ALine;
  Result.Commit := ACommit;
  Result.Branch := ABranch;
end;

function CommitTarget(const ACommit: string): TGittanWebTarget;
begin
  Result := Default(TGittanWebTarget);
  Result.Kind := wtCommit;
  Result.Commit := ACommit;
end;

function IssueTarget(ANumber: integer): TGittanWebTarget;
begin
  Result := Default(TGittanWebTarget);
  Result.Kind := wtIssue;
  Result.Number := ANumber;
end;

function NewPullTarget(const ABranch, AHeadRepo: string): TGittanWebTarget;
begin
  Result := Default(TGittanWebTarget);
  Result.Kind := wtNewPull;
  Result.Branch := ABranch;
  Result.HeadRepo := AHeadRepo;
end;

function WithoutReviewed(const APulls: TGittanPullRequests;
  const ALogin: string): TGittanPullRequests;
var
  i, j, n: integer;
  Reviewed: boolean;
begin
  Result := nil;
  if ALogin = '' then
    Exit(Copy(APulls));
  n := 0;
  SetLength(Result, Length(APulls));
  for i := 0 to High(APulls) do
  begin
    Reviewed := False;
    for j := 0 to High(APulls[i].Reviews) do
      if SameText(APulls[i].Reviews[j].Login, ALogin) and
        (APulls[i].Reviews[j].Verdict in [rvApproved, rvChangesRequested]) then
        Reviewed := True;
    { Asked again, in person, after the review. }
    for j := 0 to High(APulls[i].Requested) do
      if SameText(APulls[i].Requested[j], ALogin) then
        Reviewed := False;
    if Reviewed then
      Continue;
    Result[n] := APulls[i];
    Inc(n);
  end;
  SetLength(Result, n);
end;

function ReviewDecisionNote(ADecision: TGittanReviewDecision): string;
begin
  case ADecision of
    rdApproved: Result := 'Approved';
    rdChangesRequested: Result := 'Changes requested';
    rdReviewRequired: Result := 'Review required';
    else
      Result := '';
  end;
end;

function PullRequestNote(const APull: TGittanPullRequest): string;
begin
  if APull.State = prMerged then
    Result := 'Merged'
  else if APull.State = prClosed then
    Result := 'Closed'
  else if APull.IsDraft then
    Result := 'Draft'
  else
    Result := ReviewDecisionNote(APull.ReviewDecision);
end;

function PullRequestStatus(const APull: TGittanPullRequest): string;
var
  Note: string;
begin
  Note := PullRequestNote(APull);
  Result := 'PR #' + IntToStr(APull.Number);
  if Note <> '' then
    Result := Result + ' · ' + Note;
  Note := PullRequestChecks(APull);
  if Note <> '' then
    Result := Result + ' · ' + Note;
end;

function PullRequestChecks(const APull: TGittanPullRequest): string;
begin
  if APull.ChecksFailed > 0 then
    Result := IntToStr(APull.ChecksFailed) + ' checks failing'
  else if APull.ChecksPending > 0 then
    Result := IntToStr(APull.ChecksPending) + ' checks pending'
  else if APull.ChecksPassed > 0 then
    Result := 'checks ✓'
  else
    Result := '';
  if (APull.ChecksFailed = 1) or ((APull.ChecksFailed = 0) and (APull.ChecksPending = 1)) then
    Result := StringReplace(Result, 'checks', 'check', []);
end;

function IssueNumber(const ASummary: string): integer;
var
  i, j: integer;
begin
  Result := 0;
  i := 1;
  while i < Length(ASummary) do
  begin
    if (ASummary[i] = '#') and (ASummary[i + 1] in ['0'..'9']) and
      ((i = 1) or not (ASummary[i - 1] in ['0'..'9', 'a'..'z', 'A'..'Z', '_'])) then
    begin
      j := i + 1;
      while (j <= Length(ASummary)) and (ASummary[j] in ['0'..'9']) do
        Inc(j);
      Result := StrToIntDef(Copy(ASummary, i + 1, j - i - 1), 0);
      if Result > 0 then
        Exit;
    end;
    Inc(i);
  end;
end;

procedure AddSiblingRepositories(ARoots: TStrings);
var
  Parents, Found: TStringList;
  Info: TSearchRec;
  Parent, Dir: string;
  i, j: integer;
begin
  Parents := TStringList.Create;
  Found := TStringList.Create;
  try
    for i := 0 to ARoots.Count - 1 do
    begin
      Parent := ExtractFileDir(ExcludeTrailingPathDelimiter(ARoots[i]));
      if (Parent = '') or (Parents.IndexOf(Parent) >= 0) then
        Continue;
      Parents.Add(Parent);
      Found.Clear;
      if FindFirst(IncludeTrailingPathDelimiter(Parent) + '*', faDirectory, Info) = 0 then
      try
        repeat
          if (Info.Attr and faDirectory = 0) or (Info.Name = '.') or (Info.Name = '..') then
            Continue;
          Dir := IncludeTrailingPathDelimiter(Parent) + Info.Name;
          if FileExists(Dir + PathDelim + '.git') or DirectoryExists(Dir + PathDelim + '.git') then
            Found.Add(Dir);
        until FindNext(Info) <> 0;
      finally
        FindClose(Info);
      end;
      Found.Sort;
      for j := 0 to Found.Count - 1 do
        if ARoots.IndexOf(Found[j]) < 0 then
          ARoots.Add(Found[j]);
    end;
  finally
    Parents.Free;
    Found.Free;
  end;
end;

procedure FindClones(var APulls: TGittanForgePulls; ARoots: TStrings);
var
  Urls: string;
  i, j: integer;
begin
  for j := 0 to High(APulls) do
    APulls[j].Clone := '';
  for i := 0 to ARoots.Count - 1 do
  begin
    if not DirectoryExists(ARoots[i]) then
      Continue;
    Urls := RemoteUrlsIn(ARoots[i]);
    if Urls = '' then
      Continue;
    for j := 0 to High(APulls) do
      if (APulls[j].Clone = '') and RemoteUrlsHold(Urls, APulls[j].Repo) then
        APulls[j].Clone := ARoots[i];
  end;
end;

function NeedsMyReview(const APull: TGittanForgePull): boolean;
begin
  Result := (APull.State = prOpen) and
    (APull.Requested or not (APull.MyReview in [rvApproved, rvChangesRequested]));
end;

function StillToReview(const AReview: TGittanForgePulls): TGittanForgePulls;
var
  i, n: integer;
begin
  Result := nil;
  SetLength(Result, Length(AReview));
  n := 0;
  for i := 0 to High(AReview) do
    if NeedsMyReview(AReview[i]) then
    begin
      Result[n] := AReview[i];
      Inc(n);
    end;
  SetLength(Result, n);
end;

function OpenPulls(const APulls: TGittanForgePulls): TGittanForgePulls;
var
  i, n: integer;
begin
  Result := nil;
  SetLength(Result, Length(APulls));
  n := 0;
  for i := 0 to High(APulls) do
    if APulls[i].State = prOpen then
    begin
      Result[n] := APulls[i];
      Inc(n);
    end;
  SetLength(Result, n);
end;

function WithFeedback(const APulls: TGittanForgePulls): TGittanForgePulls;
var
  i, n: integer;
begin
  Result := nil;
  SetLength(Result, Length(APulls));
  n := 0;
  for i := 0 to High(APulls) do
    if APulls[i].Feedback then
    begin
      Result[n] := APulls[i];
      Inc(n);
    end;
  SetLength(Result, n);
end;

{ ---------------------------------------------------------------------------
  The checks and the reviewers of a pull request
  --------------------------------------------------------------------------- }

procedure SplitCheckNames(const AText: string; AInto: TStrings);
var
  Part: string;
  i: integer;
begin
  AInto.Clear;
  Part := '';
  i := 1;
  while i <= Length(AText) do
  begin
    if (AText[i] = '\') and (i < Length(AText)) and (AText[i + 1] in ['|', '\']) then
    begin
      Part := Part + AText[i + 1];
      Inc(i);
    end
    else if AText[i] = '|' then
    begin
      if Trim(Part) <> '' then
        AInto.Add(Trim(Part));
      Part := '';
    end
    else
      Part := Part + AText[i];
    Inc(i);
  end;
  if Trim(Part) <> '' then
    AInto.Add(Trim(Part));
end;

function JoinCheckNames(AList: TStrings): string;
var
  i: integer;
begin
  Result := '';
  if AList = nil then
    Exit;
  for i := 0 to AList.Count - 1 do
  begin
    if Trim(AList[i]) = '' then
      Continue;
    if Result <> '' then
      Result := Result + '|';
    Result := Result + StringReplace(StringReplace(Trim(AList[i]), '\', '\\',
      [rfReplaceAll]), '|', '\|', [rfReplaceAll]);
  end;
end;

function IsIgnoredCheck(const AName: string; AIgnored: TStrings): boolean;
var
  i: integer;
begin
  Result := False;
  if (AIgnored = nil) or (AName = '') then
    Exit;
  for i := 0 to AIgnored.Count - 1 do
    if SameText(AIgnored[i], AName) then
      Exit(True);
end;

function ChecksState(const APull: TGittanForgePull; AIgnored: TStrings): TGittanChecksState;
var
  i: integer;
begin
  if Length(APull.CheckList) = 0 then
    Exit(APull.Checks);
  Result := chkNone;
  for i := 0 to High(APull.CheckList) do
  begin
    if IsIgnoredCheck(APull.CheckList[i].Name, AIgnored) then
      Continue;
    case APull.CheckList[i].State of
      chkFailed: Exit(chkFailed);
      chkPending: Result := chkPending;
      chkPassed: if Result = chkNone then
          Result := chkPassed;
    end;
  end;
  { The states go from none to failed. }
  if APull.ChecksMore and (APull.Checks > Result) then
    Result := APull.Checks;
end;

function CheckNames(const APull: TGittanForgePull; AState: TGittanChecksState;
  AIgnored: TStrings): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(APull.CheckList) do
    if (APull.CheckList[i].State = AState) and
      not IsIgnoredCheck(APull.CheckList[i].Name, AIgnored) then
    begin
      if Result <> '' then
        Result := Result + ', ';
      Result := Result + APull.CheckList[i].Name;
    end;
end;

function IgnoredCheckNames(const APull: TGittanForgePull; AIgnored: TStrings): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(APull.CheckList) do
    if IsIgnoredCheck(APull.CheckList[i].Name, AIgnored) then
    begin
      if Result <> '' then
        Result := Result + ', ';
      Result := Result + APull.CheckList[i].Name;
    end;
end;

{ How many of APull's checks are not ignored, and how many of those
  are in AState. }
procedure CountChecks(const APull: TGittanForgePull; AState: TGittanChecksState;
  AIgnored: TStrings; out ATotal, AInState: integer);
var
  i: integer;
begin
  ATotal := 0;
  AInState := 0;
  for i := 0 to High(APull.CheckList) do
  begin
    if IsIgnoredCheck(APull.CheckList[i].Name, AIgnored) then
      Continue;
    Inc(ATotal);
    if APull.CheckList[i].State = AState then
      Inc(AInState);
  end;
end;

function PullChecksNote(const APull: TGittanForgePull; AIgnored: TStrings): string;
var
  State: TGittanChecksState;
  Total, n: integer;
  Word: string;
begin
  State := ChecksState(APull, AIgnored);
  case State of
    chkPassed: Word := 'passing';
    chkFailed: Word := 'failing';
    chkPending: Word := 'pending';
  else
    Exit('');
  end;
  CountChecks(APull, State, AIgnored, Total, n);
  { Past the list the count is not known: the forge's sum, or a
    count with a "+". }
  if APull.ChecksMore then
  begin
    if n = 0 then
      Exit('checks ' + Word);
    if State = chkPassed then
      Exit(Format('✓ %d+ checks', [Total]));
    Exit(Format('%d of %d+ checks %s', [n, Total, Word]));
  end;
  if Total = 0 then
  begin
    if State = chkPassed then
      Exit('✓ checks');
    Exit('checks ' + Word);
  end;
  if State = chkPassed then
  begin
    if Total = 1 then
      Exit('✓ 1 check');
    Exit(Format('✓ %d checks', [Total]));
  end;
  if n = Total then
  begin
    if n = 1 then
      Exit('1 check ' + Word);
    Exit(Format('%d checks %s', [n, Word]));
  end;
  Result := Format('%d of %d checks %s', [n, Total, Word]);
end;

function PullChecksDetail(const APull: TGittanForgePull; AIgnored: TStrings): string;
var
  Names: string;

  procedure Add(const ALabel, ANames: string);
  begin
    if ANames = '' then
      Exit;
    if Result <> '' then
      Result := Result + ' · ';
    Result := Result + ALabel + ': ' + ANames;
  end;

begin
  Result := '';
  Names := CheckNames(APull, chkFailed, AIgnored);
  Add('Failing', Names);
  if Names = '' then
    Add('Pending', CheckNames(APull, chkPending, AIgnored));
  Add('Ignored', IgnoredCheckNames(APull, AIgnored));
end;

{ The names a review is asked of, joined with ", ", ALogin as "you"
  and first. }
function RequestedNames(const APull: TGittanForgePull; const ALogin: string): string;
var
  i: integer;
  IsMe: boolean;
begin
  Result := '';
  for i := 0 to High(APull.RequestedOf) do
  begin
    IsMe := (ALogin <> '') and SameText(APull.RequestedOf[i], ALogin);
    if IsMe then
    begin
      if Result = '' then
        Result := 'you'
      else
        Result := 'you, ' + Result;
    end
    else
    begin
      if Result <> '' then
        Result := Result + ', ';
      Result := Result + APull.RequestedOf[i];
    end;
  end;
end;

function PullReviewNote(const APull: TGittanForgePull; const ALogin: string): string;
begin
  case APull.ReviewDecision of
    rdApproved: Exit('Approved');
    rdChangesRequested: Exit('Changes requested');
  end;
  case Length(APull.RequestedOf) of
    0: Result := ReviewDecisionNote(APull.ReviewDecision);
    1: Result := 'Waiting for ' + RequestedNames(APull, ALogin);
  else
    Result := Format('Waiting for %d reviewers', [Length(APull.RequestedOf)]);
  end;
end;

function PullReviewers(const APull: TGittanForgePull; const ALogin: string): string;
var
  i: integer;
  Names: string;

  procedure Add(const APart: string);
  begin
    if Result <> '' then
      Result := Result + ' · ';
    Result := Result + APart;
  end;

begin
  Result := '';
  for i := 0 to High(APull.Reviews) do
    if APull.Reviews[i].Login <> '' then
      case APull.Reviews[i].Verdict of
        rvApproved: Add(APull.Reviews[i].Login + ' approved');
        rvChangesRequested: Add(APull.Reviews[i].Login + ' requested changes');
        rvCommented: Add(APull.Reviews[i].Login + ' commented');
      end;
  Names := RequestedNames(APull, ALogin);
  if (Names <> '') and not ReviewNoteNamesAsked(APull) then
    Add('waiting for ' + Names);
end;

function ReviewNoteNamesAsked(const APull: TGittanForgePull): boolean;
begin
  { A draft's chip says Draft, not who was asked. }
  Result := (Length(APull.RequestedOf) = 1) and not APull.IsDraft and
    not (APull.ReviewDecision in [rdApproved, rdChangesRequested]);
end;


function WaitsForReview(const APull: TGittanForgePull): boolean;
begin
  Result := (Length(APull.RequestedOf) > 0) and
    (APull.ReviewDecision <> rdChangesRequested);
end;

function NeedsAttention(const APull: TGittanForgePull;
  AReasons: TGittanAttentionReasons; AIgnored: TStrings): boolean;
begin
  Result := ((arChangesRequested in AReasons) and
    (APull.ReviewDecision = rdChangesRequested)) or
    ((arChecksFailing in AReasons) and (ChecksState(APull, AIgnored) = chkFailed));
end;

function IsStale(const APull: TGittanForgePull; ANow: TDateTime): boolean;
var
  Changed: TDateTime;
begin
  Changed := APull.Updated;
  if Changed <= 0 then
    Changed := APull.Created;
  Result := (Changed > 0) and (ANow - Changed >= StaleDays);
end;

{ ---------------------------------------------------------------------------
  The filters, the presets and the order
  --------------------------------------------------------------------------- }

function FilterContext(ANow: TDateTime; AReasons: TGittanAttentionReasons;
  AIgnored: TStrings): TGittanFilterContext;
begin
  Result.Now := ANow;
  Result.Reasons := AReasons;
  Result.Ignored := AIgnored;
end;

{ The standard filters' tests. }
function TestFeedback(const APull: TGittanForgePull; const ACtx: TGittanFilterContext): boolean;
begin
  Result := APull.Feedback;
end;

function TestAttention(const APull: TGittanForgePull; const ACtx: TGittanFilterContext): boolean;
begin
  Result := NeedsAttention(APull, ACtx.Reasons, ACtx.Ignored);
end;

function TestWaiting(const APull: TGittanForgePull; const ACtx: TGittanFilterContext): boolean;
begin
  Result := WaitsForReview(APull);
end;

function TestApproved(const APull: TGittanForgePull; const ACtx: TGittanFilterContext): boolean;
begin
  Result := APull.ReviewDecision = rdApproved;
end;

function TestChanges(const APull: TGittanForgePull; const ACtx: TGittanFilterContext): boolean;
begin
  Result := APull.ReviewDecision = rdChangesRequested;
end;

function TestChecksFailing(const APull: TGittanForgePull;
  const ACtx: TGittanFilterContext): boolean;
begin
  Result := ChecksState(APull, ACtx.Ignored) = chkFailed;
end;

function TestChecksOk(const APull: TGittanForgePull; const ACtx: TGittanFilterContext): boolean;
begin
  Result := ChecksState(APull, ACtx.Ignored) in [chkPassed, chkNone];
end;

function TestNoDrafts(const APull: TGittanForgePull; const ACtx: TGittanFilterContext): boolean;
begin
  Result := not APull.IsDraft;
end;

function TestStale(const APull: TGittanForgePull; const ACtx: TGittanFilterContext): boolean;
begin
  Result := IsStale(APull, ACtx.Now);
end;

function TestAskedOfMe(const APull: TGittanForgePull; const ACtx: TGittanFilterContext): boolean;
begin
  Result := APull.Requested;
end;

function TestNew(const APull: TGittanForgePull; const ACtx: TGittanFilterContext): boolean;
begin
  Result := APull.MyReview = rvNone;
end;

function FilterDef(const AKey, ACaption, AGroup: string; ASections: TGittanForgeSections;
  APasses: TGittanPullTest): TGittanForgeFilterDef;
begin
  Result.Key := AKey;
  Result.Caption := ACaption;
  Result.Group := AGroup;
  Result.Sections := ASections;
  Result.Passes := APasses;
end;

function StandardFilters: TGittanForgeFilterDefs;
begin
  Result := nil;
  SetLength(Result, 11);
  Result[0] := FilterDef(fkFeedback, 'With feedback', fgReview, [fsMine], @TestFeedback);
  Result[1] := FilterDef(fkWaiting, 'Waiting for reviewer', fgReview, [fsMine], @TestWaiting);
  Result[2] := FilterDef(fkAskedOfMe, 'Asked of me', fgReview, [fsReview], @TestAskedOfMe);
  Result[3] := FilterDef(fkNew, 'New to me', fgReview, [fsReview], @TestNew);
  Result[4] := FilterDef(fkApproved, 'Approved', fgReview, [fsMine, fsReview], @TestApproved);
  Result[5] := FilterDef(fkChanges, 'Changes requested', fgReview, [fsMine], @TestChanges);
  Result[6] := FilterDef(fkChecksFailing, 'Checks failing', fgChecks, [fsMine, fsReview],
    @TestChecksFailing);
  Result[7] := FilterDef(fkChecksOk, 'Checks passing', fgChecks, [fsMine, fsReview],
    @TestChecksOk);
  Result[8] := FilterDef(fkAttention, 'Needs attention', fgMore, [fsMine], @TestAttention);
  Result[9] := FilterDef(fkNoDrafts, 'No drafts', fgMore, [fsMine, fsReview], @TestNoDrafts);
  Result[10] := FilterDef(fkStale, 'Stale', fgMore, [fsMine, fsReview], @TestStale);
end;

function Preset(const AName: string; ASection: TGittanForgeSection;
  const AKeys: string; AOwn: boolean): TGittanForgePreset;
begin
  Result.Name := AName;
  Result.Section := ASection;
  Result.Keys := AKeys;
  Result.Own := AOwn;
end;

function StandardPresets: TGittanForgePresets;
begin
  Result := nil;
  SetLength(Result, 6);
  Result[0] := Preset('Needs me', fsMine, fkAttention, False);
  Result[1] := Preset('Waiting on others', fsMine, fkWaiting + ',' + fkNoDrafts, False);
  Result[2] := Preset('Ready to merge', fsMine, fkApproved + ',' + fkChecksOk + ',' +
    fkNoDrafts, False);
  Result[3] := Preset('Asked of me', fsReview, fkAskedOfMe + ',' + fkNoDrafts, False);
  Result[4] := Preset('Ready for me', fsReview, fkChecksOk + ',' + fkNoDrafts, False);
  Result[5] := Preset('New to me', fsReview, fkNew, False);
end;

function FindFilter(const ADefs: TGittanForgeFilterDefs; const AKey: string): integer;
var
  i: integer;
begin
  Result := -1;
  for i := 0 to High(ADefs) do
    if ADefs[i].Key = AKey then
      Exit(i);
end;

function SectionFilters(const ADefs: TGittanForgeFilterDefs;
  ASection: TGittanForgeSection): TGittanForgeFilterDefs;
var
  i, n: integer;
begin
  Result := nil;
  SetLength(Result, Length(ADefs));
  n := 0;
  for i := 0 to High(ADefs) do
    if ASection in ADefs[i].Sections then
    begin
      Result[n] := ADefs[i];
      Inc(n);
    end;
  SetLength(Result, n);
end;

function FilterGroups(const ADefs: TGittanForgeFilterDefs;
  ASection: TGittanForgeSection): TStringArray;
var
  i, j, n: integer;
  Found: boolean;
begin
  Result := nil;
  SetLength(Result, Length(ADefs));
  n := 0;
  for i := 0 to High(ADefs) do
    if (ASection in ADefs[i].Sections) and (ADefs[i].Group <> '') then
    begin
      Found := False;
      for j := 0 to n - 1 do
        if Result[j] = ADefs[i].Group then
          Found := True;
      if not Found then
      begin
        Result[n] := ADefs[i].Group;
        Inc(n);
      end;
    end;
  SetLength(Result, n);
end;

{ The keys of AKeys, trimmed, the empty ones dropped. }
function SplitKeys(const AKeys: string): TStringArray;
var
  Parts: TStringArray;
  i, n: integer;
begin
  Result := nil;
  Parts := AKeys.Split([',']);
  SetLength(Result, Length(Parts));
  n := 0;
  for i := 0 to High(Parts) do
    if Trim(Parts[i]) <> '' then
    begin
      Result[n] := Trim(Parts[i]);
      Inc(n);
    end;
  SetLength(Result, n);
end;

function JoinKeys(const AKeys: TStringArray): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(AKeys) do
  begin
    if Result <> '' then
      Result := Result + ',';
    Result := Result + AKeys[i];
  end;
end;

function HasKey(const AKeys, AKey: string): boolean;
var
  Key: string;
begin
  Result := False;
  if AKey = '' then
    Exit;
  for Key in SplitKeys(AKeys) do
    if Key = AKey then
      Exit(True);
end;

function ToggleKey(const AKeys, AKey: string): string;
var
  Keys: TStringArray;
  i, n: integer;
begin
  Keys := SplitKeys(AKeys);
  if HasKey(AKeys, AKey) then
  begin
    n := 0;
    for i := 0 to High(Keys) do
      if Keys[i] <> AKey then
      begin
        Keys[n] := Keys[i];
        Inc(n);
      end;
    SetLength(Keys, n);
  end
  else if AKey <> '' then
  begin
    SetLength(Keys, Length(Keys) + 1);
    Keys[High(Keys)] := AKey;
  end;
  Result := JoinKeys(Keys);
end;

function SameKeys(const A, B: string): boolean;
var
  Key: string;
  KeysA, KeysB: TStringArray;
begin
  KeysA := SplitKeys(A);
  KeysB := SplitKeys(B);
  Result := False;
  for Key in KeysA do
    if not HasKey(B, Key) then
      Exit;
  for Key in KeysB do
    if not HasKey(A, Key) then
      Exit;
  Result := True;
end;

function KnownKeys(const AKeys: string; const ADefs: TGittanForgeFilterDefs;
  ASection: TGittanForgeSection): string;
var
  i: integer;
  Keys: TStringArray;
begin
  Keys := nil;
  for i := 0 to High(ADefs) do
    if (ASection in ADefs[i].Sections) and HasKey(AKeys, ADefs[i].Key) then
    begin
      SetLength(Keys, Length(Keys) + 1);
      Keys[High(Keys)] := ADefs[i].Key;
    end;
  Result := JoinKeys(Keys);
end;

function FilterPulls(const APulls: TGittanForgePulls; const ADefs: TGittanForgeFilterDefs;
  const AKeys: string; const ACtx: TGittanFilterContext): TGittanForgePulls;
var
  i, j, n: integer;
  Keys: TStringArray;
  Tests: array of TGittanPullTest;
  Keep: boolean;
begin
  Keys := SplitKeys(AKeys);
  Tests := nil;
  for i := 0 to High(Keys) do
  begin
    j := FindFilter(ADefs, Keys[i]);
    if (j >= 0) and Assigned(ADefs[j].Passes) then
    begin
      SetLength(Tests, Length(Tests) + 1);
      Tests[High(Tests)] := ADefs[j].Passes;
    end;
  end;
  Result := nil;
  SetLength(Result, Length(APulls));
  n := 0;
  for i := 0 to High(APulls) do
  begin
    Keep := True;
    for j := 0 to High(Tests) do
      Keep := Keep and Tests[j](APulls[i], ACtx);
    if Keep then
    begin
      Result[n] := APulls[i];
      Inc(n);
    end;
  end;
  SetLength(Result, n);
end;

{ Whether A goes before B in AOrder: the later change, else opening,
  for poUpdated; the later opening for poNewest; one that needs
  attention before one that does not for poAttentionFirst. }
function PullBefore(const A, B: TGittanForgePull; AOrder: TGittanPullOrder;
  AReasons: TGittanAttentionReasons; AIgnored: TStrings): boolean;

  function Changed(const APull: TGittanForgePull): TDateTime;
  begin
    Result := APull.Updated;
    if Result <= 0 then
      Result := APull.Created;
  end;

begin
  case AOrder of
    poUpdated: Result := Changed(A) > Changed(B);
    poNewest: Result := A.Created > B.Created;
    poAttentionFirst: Result := NeedsAttention(A, AReasons, AIgnored) and
        not NeedsAttention(B, AReasons, AIgnored);
  else
    Result := False;
  end;
end;

function SortPulls(const APulls: TGittanForgePulls; AOrder: TGittanPullOrder;
  AReasons: TGittanAttentionReasons; AIgnored: TStrings): TGittanForgePulls;
var
  i, j: integer;
  Pull: TGittanForgePull;
begin
  { An insertion sort, which keeps the order of those it does not tell
    apart; the lists are at most the forge's fifty. }
  Result := Copy(APulls);
  for i := 1 to High(Result) do
  begin
    Pull := Result[i];
    j := i - 1;
    while (j >= 0) and PullBefore(Pull, Result[j], AOrder, AReasons, AIgnored) do
    begin
      Result[j + 1] := Result[j];
      Dec(j);
    end;
    Result[j + 1] := Pull;
  end;
end;

function PresetName(const AName: string): string;
begin
  Result := Trim(StringReplace(StringReplace(AName, '|', '', [rfReplaceAll]), ';', '',
    [rfReplaceAll]));
end;

function ParsePresets(const AText: string): TGittanForgePresets;
var
  Items, Fields: TStringArray;
  Item: string;
  P: TGittanForgePreset;
begin
  Result := nil;
  Items := AText.Split([';']);
  for Item in Items do
  begin
    Fields := Item.Split(['|']);
    if Length(Fields) < 2 then
      Continue;
    if Fields[0] = 'review' then
      P.Section := fsReview
    else if Fields[0] = 'mine' then
      P.Section := fsMine
    else
      Continue;
    P.Name := PresetName(Fields[1]);
    if P.Name = '' then
      Continue;
    P.Keys := '';
    if Length(Fields) > 2 then
      P.Keys := JoinKeys(SplitKeys(Fields[2]));
    P.Own := True;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := P;
  end;
end;

function JoinPresets(const APresets: TGittanForgePresets): string;
var
  i: integer;
  Section: string;
begin
  Result := '';
  for i := 0 to High(APresets) do
  begin
    if not APresets[i].Own or (PresetName(APresets[i].Name) = '') then
      Continue;
    if APresets[i].Section = fsReview then
      Section := 'review'
    else
      Section := 'mine';
    if Result <> '' then
      Result := Result + ';';
    Result := Result + Section + '|' + PresetName(APresets[i].Name) + '|' +
      JoinKeys(SplitKeys(APresets[i].Keys));
  end;
end;

function FindPreset(const APresets: TGittanForgePresets; ASection: TGittanForgeSection;
  const AKeys: string): integer;
var
  i: integer;
begin
  Result := -1;
  for i := 0 to High(APresets) do
    if (APresets[i].Section = ASection) and SameKeys(APresets[i].Keys, AKeys) then
      Exit(i);
end;

function PullRequestOf(const APull: TGittanForgePull): TGittanPullRequest;
var
  i: integer;
begin
  Result := Default(TGittanPullRequest);
  Result.Number := APull.Number;
  Result.Repo := APull.Repo;
  Result.Title := APull.Title;
  Result.Url := APull.Url;
  Result.HeadRef := APull.HeadRef;
  Result.BaseRef := APull.BaseRef;
  Result.Author := APull.Author;
  Result.State := APull.State;
  Result.ReviewDecision := APull.ReviewDecision;
  Result.IsDraft := APull.IsDraft;
  Result.Created := APull.Created;
  Result.Updated := APull.Updated;
  Result.Reviews := Copy(APull.Reviews);
  Result.Requested := Copy(APull.RequestedOf);
  Result.MyReview := APull.MyReview;
  for i := 0 to High(APull.CheckList) do
    case APull.CheckList[i].State of
      chkPassed: Inc(Result.ChecksPassed);
      chkFailed: Inc(Result.ChecksFailed);
      chkPending: Inc(Result.ChecksPending);
    end;
end;

{ ---------------------------------------------------------------------------
  The jobs
  --------------------------------------------------------------------------- }

constructor TGittanPullRequestJob.Create(const ARoot, ABranch, ALogin: string);
begin
  inherited Create(True);
  FRoot := ARoot;
  FBranch := ABranch;
  FLogin := ALogin;
  FGone := TStringList.Create;
end;

destructor TGittanPullRequestJob.Destroy;
begin
  inherited Destroy;
  FGone.Free;
end;

procedure TGittanPullRequestJob.Execute;
var
  Asked: string;
begin
  if FBranch <> '' then
    FHasPull := AskBranchPull(FPull);
  if Terminated then
    Exit;
  if not AskOpenPulls(FPulls, FError) then
    FPulls := nil;
  if Terminated then
    Exit;
  { A review given clears a personal request but not a team's, so the
    ones the user has reviewed are taken out by their login, asked of
    the forge once. }
  if (FError = '') and not AskReviewPulls(FReviewPulls) then
    FReviewPulls := nil;
  if Terminated then
    Exit;
  { Also with no requests: the menu leaves Approve and Request Changes
    off the user's own pull requests by it (PullActionFits). }
  if (FLogin = '') and ((Length(FReviewPulls) > 0) or (Length(FPulls) > 0) or FHasPull) and
    AskLogin(Asked) then
    FLogin := Asked;
  FReviewPulls := WithoutReviewed(FReviewPulls, FLogin);
  if not Terminated then
    GoneUpstreamsIn(FRoot, FGone);
  Done;
end;

constructor TGittanPullActionJob.Create(const ARoot, ARepo: string; ANumber: integer;
  AAction: TGittanPullAction; const AText: string);
begin
  inherited Create(True);
  FRoot := ARoot;
  FRepo := ARepo;
  FNumber := ANumber;
  FAction := AAction;
  FText := AText;
end;

procedure TGittanPullActionJob.Execute;
begin
  FOk := Ask(FError);
  Done;
end;

constructor TGittanNewPullJob.Create(const ARoot: string; const ANew: TGittanNewPull);
begin
  inherited Create(True);
  FRoot := ARoot;
  FNew := ANew;
end;

procedure TGittanNewPullJob.Execute;
begin
  FOk := Ask(FNumber, FUrl, FError);
  Done;
end;

constructor TGittanChecksJob.Create(const ARoot, ARepo: string; ANumber: integer);
begin
  inherited Create(True);
  FRoot := ARoot;
  FRepo := ARepo;
  FNumber := ANumber;
end;

procedure TGittanChecksJob.Execute;
begin
  Ask(FLogs, FHead, FError);
  Done;
end;

constructor TGittanRerunJob.Create(const ARoot, ARepo: string; const ARuns: TStringArray);
begin
  inherited Create(True);
  FRoot := ARoot;
  FRepo := ARepo;
  FRuns := Copy(ARuns);
end;

procedure TGittanRerunJob.Execute;
begin
  FOk := Ask(FError);
  Done;
end;

constructor TGittanReviewedJob.Create(const ARoot, ARepo: string; ANumber: integer);
begin
  inherited Create(True);
  FRoot := ARoot;
  FRepo := ARepo;
  FNumber := ANumber;
end;

procedure TGittanReviewedJob.SetBaseMoved(AValue: boolean);
begin
  FBaseMoved := AValue;
end;

procedure TGittanReviewedJob.Execute;
begin
  Ask(FReviewed, FHead, FError);
  Done;
end;

function PullTitleOfBranch(const ABranch: string): string;
begin
  Result := Copy(ABranch, ABranch.LastIndexOf('/') + 2, MaxInt);
  Result := Trim(Result.Replace('-', ' ').Replace('_', ' '));
  if Result <> '' then
    Result[1] := UpCase(Result[1]);
end;

function PullBodyOf(const ACommitBody, ATemplate: string): string;
begin
  Result := Trim(ACommitBody);
  if (Result <> '') and (Trim(ATemplate) <> '') then
    Result := Result + #10#10;
  Result := Result + Trim(ATemplate);
end;

function PullActionDone(AAction: TGittanPullAction): string;
begin
  case AAction of
    plApprove: Result := 'Approved';
    plRequestChanges: Result := 'Requested changes on';
    plComment: Result := 'Commented on';
    plMerge: Result := 'Merged';
    plSquash: Result := 'Squashed and merged';
    plRebaseMerge: Result := 'Rebased and merged';
    else
      Result := 'Marked ready for review';
  end;
end;

function PullActionDoing(AAction: TGittanPullAction): string;
begin
  case AAction of
    plApprove: Result := 'Approving';
    plRequestChanges: Result := 'Requesting changes on';
    plComment: Result := 'Commenting on';
    plMerge: Result := 'Merging';
    plSquash: Result := 'Squashing and merging';
    plRebaseMerge: Result := 'Rebasing and merging';
    else
      Result := 'Marking ready for review';
  end;
end;

function PullActionIsReview(AAction: TGittanPullAction): boolean;
begin
  Result := AAction in [plApprove, plRequestChanges, plComment];
end;

function PullActionMerges(AAction: TGittanPullAction): boolean;
begin
  Result := AAction in [plMerge, plSquash, plRebaseMerge];
end;

function PullActionFits(const APull: TGittanPullRequest; AAction: TGittanPullAction;
  const AViewer: string): boolean;
begin
  Result := (APull.Number > 0) and (APull.Repo <> '') and (APull.State = prOpen);
  if Result then
    if AAction = plReady then
      Result := APull.IsDraft
    else if PullActionMerges(AAction) then
      Result := not APull.IsDraft
    else if AAction in [plApprove, plRequestChanges] then
      Result := (AViewer = '') or not SameText(APull.Author, AViewer);
end;

function SearchPulls(const APulls: TGittanForgePulls; const AText: string): TGittanForgePulls;
var
  Words: TStringArray;
  Hay, W: string;
  i, n: integer;
  Found: boolean;
begin
  Words := LowerCase(Trim(AText)).Split([' ', #9], TStringSplitOptions.ExcludeEmpty);
  if Length(Words) = 0 then
    Exit(Copy(APulls));
  Result := nil;
  SetLength(Result, Length(APulls));
  n := 0;
  for i := 0 to High(APulls) do
  begin
    Hay := LowerCase('#' + IntToStr(APulls[i].Number) + #10 + APulls[i].Title + #10 +
      APulls[i].Repo + #10 + APulls[i].Author + #10 + APulls[i].HeadRef);
    Found := True;
    for W in Words do
      if Pos(W, Hay) = 0 then
      begin
        Found := False;
        Break;
      end;
    if Found then
    begin
      Result[n] := APulls[i];
      Inc(n);
    end;
  end;
  SetLength(Result, n);
end;

function PullNext(const APull: TGittanForgePull; ASection: TGittanForgeSection;
  AIgnored: TStrings): TGittanPullNext;
begin
  Result := pnNone;
  if APull.State <> prOpen then
    Exit;
  if ASection = fsReview then
    Exit(pnReview);
  if APull.IsDraft or not (ChecksState(APull, AIgnored) in [chkNone, chkPassed]) then
    Exit;
  if (APull.ReviewDecision = rdApproved) or ((APull.ReviewDecision = rdNone) and
    (Length(APull.RequestedOf) = 0)) then
    Result := pnMerge;
end;

constructor TGittanForgeJob.Create(const AForgeName, ARoot: string);
begin
  inherited Create(True);
  FForgeName := AForgeName;
  FRoot := ARoot;
  FClones := TStringList.Create;
end;

destructor TGittanForgeJob.Destroy;
begin
  inherited Destroy;
  FClones.Free;
end;

procedure TGittanForgeJob.Execute;
begin
  if not Ask(FLogin, FMine, FReview, FError) then
  begin
    if FError = '' then
      FError := 'Could not read the answer of ' + FForgeName + '.';
  end
  else
  begin
    FMine := OpenPulls(FMine);
    FReview := StillToReview(FReview);

    if FSiblings then
      AddSiblingRepositories(FClones);
    FindClones(FMine, FClones);
    FindClones(FReview, FClones);
  end;
  FetchAvatar;
  if Terminated then
    Exit;
  if (FError = '') and (Length(FMine) = 0) and (Length(FReview) = 0) and (FLogin = '') then
    FError := 'The answer of ' + FForgeName + ' had no login in it.';
  Done;
end;

procedure TGittanForgeJob.SetLeft(AMine, AReview: integer);
begin
  FMineLeft := AMine;
  FReviewLeft := AReview;
end;

function TGittanForgeJob.Cancelled: boolean;
begin
  Result := Terminated;
end;

{ The user's picture, unless it is the one held; a failure, or bytes
  that are no PNG or JPEG PictureFits takes, leave it empty, and the
  page keeps the initial. }
procedure TGittanForgeJob.FetchAvatar;
var
  Response: TGittanHttpResponse;
begin
  if (FAvatarUrl = '') or (FAvatarUrl = FKnownAvatarUrl) or Terminated then
    Exit;
  Response := HttpGet(FAvatarUrl, [], 15, @Cancelled);
  if HttpOk(Response) and (Length(Response.Body) <= MaxAvatarBytes) and
    PictureFits(Response.Body) then
    FAvatar := Response.Body;
end;

constructor TGittanForge.Create(const ACli: string);
begin
  inherited Create;
  FCli := ACli;
end;

class function TGittanForge.Accounts: TGittanForgeAccounts;
begin
  Result := nil;
end;

class function TGittanForge.Filters: TGittanForgeFilterDefs;
begin
  Result := StandardFilters;
end;

class function TGittanForge.Presets: TGittanForgePresets;
begin
  Result := StandardPresets;
end;

class function TGittanForge.AccountsNote: string;

begin
  Result := '';
end;

class function TGittanForge.LoginArgs: string;
begin
  Result := '';
end;

class function TGittanForge.NeedsLogin(const AError: string): boolean;
begin
  Result := False;
end;

class function TGittanForge.CliEnv: TStringArray;
begin
  Result := nil;
end;

class function TGittanForge.CliAllows(const AArgs: array of string;
  out AReason: string): boolean;
begin
  AReason := Name + '''s tool is not open to extensions';
  Result := False;
end;

function TGittanForge.SwitchAccount(const AHost, ALogin: string;
  out AError: string): boolean;
begin
  AError := Name + ' cannot switch accounts.';
  Result := False;
end;

class function TGittanForge.HasPullActions: boolean;
begin
  Result := False;
end;

function TGittanForge.ActionJob(const ARoot, ARepo: string; ANumber: integer;
  AAction: TGittanPullAction; const AText: string): TGittanPullActionJob;
begin
  Result := nil;
end;

class function TGittanForge.CanOpenPulls: boolean;
begin
  Result := False;
end;

class function TGittanForge.PullTemplates: TStringArray;
begin
  Result := nil;
end;

function TGittanForge.PullRepoUrl(const ARoot: string; out AUrl, AError: string): boolean;
begin
  AUrl := '';
  AError := '';
  Result := False;
end;

function TGittanForge.NewPullJob(const ARoot: string;
  const ANew: TGittanNewPull): TGittanNewPullJob;
begin
  Result := nil;
end;

class function TGittanForge.HasCheckLogs: boolean;
begin
  Result := False;
end;

function TGittanForge.ChecksJob(const ARoot, ARepo: string; ANumber: integer): TGittanChecksJob;
begin
  Result := nil;
end;

function TGittanForge.RerunJob(const ARoot, ARepo: string;
  const ARuns: TStringArray): TGittanRerunJob;
begin
  Result := nil;
end;

class function TGittanForge.KnowsReviewed: boolean;
begin
  Result := False;
end;

function TGittanForge.ReviewedJob(const ARoot, ARepo: string;
  ANumber: integer): TGittanReviewedJob;
begin
  Result := nil;
end;

function ReviewedBy(const APull: TGittanPullRequest; const ALogin: string): boolean;
var
  i: integer;
begin
  Result := False;
  if (ALogin = '') or SameText(APull.Author, ALogin) then
    Exit;
  if APull.MyReview <> rvNone then
    Exit(True);
  for i := 0 to High(APull.Reviews) do
    if SameText(APull.Reviews[i].Login, ALogin) and (APull.Reviews[i].Verdict <> rvNone) then
      Exit(True);
end;

function ActiveAccountsKey(const AAccounts: TGittanForgeAccounts): string;
var
  Account: TGittanForgeAccount;
begin
  Result := '';
  for Account in AAccounts do
    if Account.Active then
      Result := Result + Account.Host + '=' + Account.Login + #10;
end;

end.
