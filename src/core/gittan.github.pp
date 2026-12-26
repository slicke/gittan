unit gittan.github;

{** GitHub as a forge (gittan.forge), through gh, GitHub's command line
  tool: TGittanGitHubForge, its jobs, and the JSON they read. gh pr view
  and gh pr list --json give the open repository's pull requests
  (ParsePullRequest, ParsePullRequests); gh api graphql with ForgeQuery
  the user's across every repository (ParseForgeAnswer), and with
  ReviewThreadsQuery a pull request's review threads and conversation
  (ParseReviewThreads, ParsePullNotes); gh browse --no-browser the
  address of a file, a commit or an issue (GitHubWebArgs). GitHub's words
  (OPEN, APPROVED, SUCCESS) are turned into gittan.forge's kinds here
  and go no further. Every gh runs through RunGh, with its prompts and
  its update notice off. The unit registers the forge as it loads
  (RegisterForge), so nothing outside it names TGittanGitHubForge.
  Nothing here needs the LCL. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, gittan.forge, gittan.reviews, gittan.textfile, gittan.checklogs;

const
  {** The fields asked of gh pr view and gh pr list, the ones
    TGittanPullRequest holds. }
  PullRequestFields = 'number,title,state,reviewDecision,url,headRefName,headRefOid,baseRefName,' +
    'author,isDraft,statusCheckRollup,createdAt,updatedAt,additions,deletions,changedFiles,' +
    'labels,latestReviews,reviewRequests';

  {** The GraphQL query for the user's pull requests across every
    repository: the login, the open pull requests the user wrote and the
    open ones a review is asked of them for (in person or through a
    team), fifty of each, newest first, each with who is asked for a
    review now (users, teams), the latest review of each reviewer, who
    wrote its last thirty comments and what its last thirty reviews
    said, and the head commit's checks by name. }
  ForgeQuery =
    'query { viewer { login avatarUrl(size: 128) } ' +
    'mine: search(query: "is:pr is:open author:@me archived:false sort:updated-desc", ' +
    'type: ISSUE, first: 50) { issueCount nodes { ...pull } } ' +
    'review: search(query: "is:pr is:open review-requested:@me archived:false ' +
    'sort:updated-desc", type: ISSUE, first: 50) { issueCount nodes { ...pull } } } ' +
    'fragment pull on PullRequest { number title url isDraft state reviewDecision ' +
    'createdAt updatedAt author { login } repository { nameWithOwner } ' +
    'headRefName baseRefName viewerLatestReview { state } ' +
    'reviewRequests(first: 100) { nodes { requestedReviewer { __typename ' +
    '... on User { login } ... on Team { name } ... on Bot { login } ' +
    '... on Mannequin { login } } } } ' +
    'latestReviews(first: 20) { nodes { state author { __typename login } } } ' +
    'comments(last: 30) { nodes { author { __typename login } } } ' +
    'reviews(last: 30) { nodes { state author { __typename login } } } ' +
    'commits(last: 1) { nodes { commit { statusCheckRollup { state ' +
    'contexts(first: 60) { pageInfo { hasNextPage } nodes { __typename ' +
    '... on CheckRun { name status conclusion } ' +
    '... on StatusContext { context state } } } } } } } }';

  {** The GraphQL query for one page of the threads of a pull request;
    $after is the cursor of the page before, left out for the first. }
  ReviewThreadsQuery =
    'query($owner:String!,$name:String!,$number:Int!,$after:String){' +
    'repository(owner:$owner,name:$name){pullRequest(number:$number){' +
    'headRefOid reviews(last:100){nodes{state body author{login} submittedAt url}} ' +
    'comments(last:100){nodes{author{login} body createdAt url}} ' +
    'reviewThreads(first:100,after:$after){' +
    'pageInfo{hasNextPage endCursor} nodes{' +
    'isResolved isOutdated path line startLine originalLine diffSide subjectType ' +
    'comments(first:100){totalCount nodes{author{login} body createdAt url}}}}}}}';

  {** The GraphQL query for one page of the reviews of a pull request, the
    latest first, with the commits they were made of (ParseReviewed);
    $before is the cursor of the page after, left out for the first. }
  ReviewedQuery =
    'query($owner:String!,$name:String!,$number:Int!,$before:String){viewer{login} ' +
    'repository(owner:$owner,name:$name){pullRequest(number:$number){' +
    'headRefOid timelineItems(last:1,itemTypes:[BASE_REF_CHANGED_EVENT,' +
    'BASE_REF_FORCE_PUSHED_EVENT]){nodes{... on BaseRefChangedEvent{createdAt} ' +
    '... on BaseRefForcePushedEvent{createdAt}}} reviews(last:100,before:$before){pageInfo{hasPreviousPage startCursor} ' +
    'nodes{id state body submittedAt author{login} commit{oid} ' +
    'comments(first:20){pageInfo{hasNextPage endCursor} nodes{replyTo{id}}}}}}}}';
  {** The one for the comments of the review $id after $after
    (ParseReviewComments). }
  ReviewCommentsQuery =
    'query($id:ID!,$after:String){node(id:$id){... on PullRequestReview{' +
    'comments(first:100,after:$after){pageInfo{hasNextPage endCursor} ' +
    'nodes{replyTo{id}}}}}}';

  {** The failing checks whose logs are read, the first ones. }
  MaxCheckLogs = 10;

  {** The one for the jobs and the runs behind the checks of a commit, by
    GitHub's own ids (ParseCheckJobs): a check's address is what whoever
    made the check wrote. }
  CheckJobsQuery =
    'query($owner:String!,$name:String!,$oid:GitObjectID!,$after:String){' +
    'repository(owner:$owner,name:$name){object(oid:$oid){... on Commit{' +
    'statusCheckRollup{contexts(first:100,after:$after){pageInfo{hasNextPage endCursor} ' +
    'nodes{... on CheckRun{databaseId checkSuite{workflowRun{databaseId}}}}}}}}}}';

type
  {** One page of the answer to ReviewedQuery: Head the commit at the head
    of the pull request, Reviewed that of the viewer's latest review on
    the page, '' for none. Before is the cursor of the page before while
    there is one. While Unsure is not '', it is the id of a later review
    of theirs that is replies as far as the page has its comments, which
    go on after UnsureAfter, and UnsureOid the commit it was made of.
    ReviewedAt and UnsureAt are when the two were sent, and BaseMovedAt
    when the base branch was last changed or rewritten, as GitHub writes
    a time (2026-12-25T01:45:00Z). }
  TGittanReviewedPage = record
    Reviewed, Head, Before, Unsure, UnsureOid, UnsureAfter: string;
    ReviewedAt, UnsureAt, BaseMovedAt: string;
  end;

{** Reads the failing checks of what gh pr view --json statusCheckRollup
  prints, with their pages, and the run and the job of those GitHub
  Actions ran for ARepo (GitHubJobOfUrl); AHead is its headRefOid. }
function ParseFailedChecks(const AJson, ARepo: string; out ALogs: TGittanCheckLogs;
  out AHead: string): boolean;
{** The run and the job of the page of a GitHub Actions job of ARepo
  ("owner/name", or with the host in front),
  https://github.com/o/r/actions/runs/1/job/2; false for any other
  address, as another service may have one that looks the same. }
function GitHubJobOfUrl(const AUrl, ARepo: string; out ARun, AJob: string): boolean;
{** Adds the jobs in a page of the answer to CheckJobsQuery to AJobs, each
  as "run/job"; AAfter is the cursor of the next page, '' at the end. }
function ParseCheckJobs(const AJson: string; var AJobs: TStringArray;
  out AAfter: string): boolean;
{** Takes the run and the job off those of ALogs that are not of AJobs. }
procedure KeepCheckJobs(var ALogs: TGittanCheckLogs; const AJobs: TStringArray);
{** Takes them off all of ALogs, as GitHub could not be asked which jobs
  there are; AWhy is then why such a check has no log. }
procedure DropCheckJobs(var ALogs: TGittanCheckLogs; const AWhy: string);
{** Reads a page of the answer to ReviewedQuery. A review not sent yet is
  none, and neither is a reply in a thread, which GitHub keeps as a
  review with no words whose every comment answers another: it says
  nothing of how much its author has read. ASkip are the ids of those
  found to be only replies (Unsure). }
function ParseReviewed(const AJson: string; const ASkip: array of string;
  out APage: TGittanReviewedPage): boolean;
{** Reads the answer to ReviewCommentsQuery: whether a comment starts a
  thread (AStarts), and the cursor its comments go on after, '' at the
  end. }
function ParseReviewComments(const AJson: string; out AStarts: boolean;
  out AAfter: string): boolean;

{** Reads the object gh pr view --json prints. }
function ParsePullRequest(const AJson: string; out APull: TGittanPullRequest): boolean;
{** Reads the array gh pr list --json prints. }
function ParsePullRequests(const AJson: string; out APulls: TGittanPullRequests): boolean;

{** How many pull requests each search of ForgeQuery's answer found
  beyond the first fifty it gives: its issueCount less its nodes, also
  those no pull request could be read from; false when the answer has
  no such counts. }
function ParseForgeLeft(const AJson: string; out AMine, AReview: integer): boolean;

{** Reads the answer to ForgeQuery: the login, the pull requests the
  user wrote (AMine) and those asked of them (AReview, as GitHub lists
  them, see NeedsMyReview). False when AJson is not the answer, with the
  query's first error message in AError when it carries one. }
function ParseForgeAnswer(const AJson: string; out ALogin: string;
  out AMine, AReview: TGittanForgePulls; out AError: string): boolean; overload;
{** As above, with the address of the user's picture (viewer's
  avatarUrl) in AAvatarUrl, '' when the answer has none. }
function ParseForgeAnswer(const AJson: string; out ALogin, AAvatarUrl: string;
  out AMine, AReview: TGittanForgePulls; out AError: string): boolean; overload;

{** Reads one page of the answer to ReviewThreadsQuery and adds its
  threads to AThreads. AHeadOid is the commit at the head of the pull
  request; ACursor the cursor of the next page when AHasNext. False when
  the text is not such an answer. }
function ParseReviewThreads(const AJson: string; var AThreads: TGittanReviewThreads;
  out AHeadOid: string; out AHasNext: boolean; out ACursor: string): boolean;
{** As above, ACut set when a thread has more comments than the page
  carries (100). }
function ParseReviewThreads(const AJson: string; var AThreads: TGittanReviewThreads;
  out AHeadOid: string; out AHasNext: boolean; out ACursor: string;
  var ACut: boolean): boolean;

{** Reads the conversation of the pull request from an answer to
  ReviewThreadsQuery into ANotes, oldest first: its comments, and its
  reviews that were submitted with text or that approved, requested
  changes or were dismissed; a review that only commented on lines has
  nothing to show here, and a pending one is not submitted yet. False
  when the text is not such an answer. }
function ParsePullNotes(const AJson: string; out ANotes: TGittanPullNotes): boolean;

{** "owner/repo" of a GitHub address such as https://github.com/owner/repo/pull/12,
  empty when the address is not one. }
function RepoPathOfUrl(const AUrl: string): string;

{** The arguments of gh browse --no-browser for ATarget: "path:line"
  with --commit=<id> or --branch <name> for a file, the id for a commit,
  the number for an issue or pull request, none for a new pull request
  (the repository's address, which GitHubNewPullUrl goes on from). }
function GitHubWebArgs(const ATarget: TGittanWebTarget): TStringArray;

{** The page that opens a new pull request from ABranch in the
  repository at ARepoUrl (https://github.com/owner/repo): its compare
  page with the form unfolded, the branch escaped. A branch pushed to
  another repository (AHeadRepo, "owner/repo", a fork) goes in as
  "owner:branch", as GitHub takes it. ABase is the branch it goes into,
  '' for the default one, and ATitle and ABody what the form starts with.
  A body that makes the address longer than GitHub takes is left out. }
function GitHubNewPullUrl(const ARepoUrl, ABranch, AHeadRepo: string;
  const ABase: string = ''; const ATitle: string = ''; const ABody: string = ''): string;

{** The arguments of gh that do AAction to pull request ANumber of
  ARepo with AText: gh pr review with --approve, --request-changes or
  --comment and the text as --body (left out when empty; a request for
  changes and a comment need one, which gh refuses otherwise), gh pr
  merge with --merge, --squash or --rebase, or gh pr ready; --repo
  names the repository, so the folder it runs in does not matter. }
function GitHubPullActionArgs(const ARepo: string; ANumber: integer;
  AAction: TGittanPullAction; const AText: string): TStringArray;

{** The arguments of gh that open ANew: gh pr create with --repo as
  "host/owner/name", --base, --head and --title, and --draft for one.
  The head of a fork is "owner:branch"; --head also keeps gh from
  pushing or forking. The text comes on the standard input (--body-file
  -), so it may be empty and of any length. A value goes in one argument
  with its flag, so one that starts with a dash is no flag. }
function GitHubNewPullArgs(const ANew: TGittanNewPull): TStringArray;

{** Whether ANew comes from another repository than it goes into. }
function IsForkPull(const ANew: TGittanNewPull): boolean;

{** The arguments of gh api that open ANew from a fork an organization
  owns, which gh pr create cannot (it takes no organization in
  --head); the text comes on the standard input here too. They print the
  pull request's address. }
function GitHubOrgPullArgs(const ANew: TGittanNewPull): TStringArray;

{** The pull request's address in what gh pr create printed, the last
  line that is one, and its number; false when there is none. }
function GitHubPullOfOutput(const AOutput: string; out ANumber: integer;
  out AUrl: string): boolean;

{** The repository ("owner/name"), the file and the line (0 for none)
  of a GitHub address of a file in a commit or on a branch:
  "https://github.com/owner/name/blob/<ref>/src/a.pp#L10-L20" gives
  owner/name, src/a.pp and 10. The ref is taken as one part of the
  address, so a branch with a / in its name gives a wrong path. }
function GitHubFileOfUrl(const AUrl: string; out ARepo, APath: string;
  out ALine: integer): boolean;

type
  {** GitHub through gh (Cli, a path to it). }
  TGittanGitHubForge = class(TGittanForge)
  public
    class function Name: string; override;
    class function CliName: string; override;
    {** github.com, the GitHub Enterprise hosts gh is logged in to
      (GhHosts of the hosts.yml in GhConfigDir), and the one GH_HOST
      names when gh's environment gives a token for it (GhEnvHost). }
    class function HostsRemote(const AHost: string): boolean; override;
    {** The accounts of hosts.yml (GhAccounts), read again only when the
      file changed. }
    class function Accounts: TGittanForgeAccounts; override;
    {** A note when GH_TOKEN or GITHUB_TOKEN is set, which gh takes over
      the active account on github.com and ghe.com. }
    class function AccountsNote: string; override;
    class function LoginArgs: string; override;
    {** gh logged out ("To get started with GitHub CLI, please run:  gh
      auth login") or its token refused ("HTTP 401: Bad credentials ...
      Try authenticating with:  gh auth login"): both point at gh auth
      login. }
    class function NeedsLogin(const AError: string): boolean; override;
    class function CliEnv: TStringArray; override;
    {** The commands of gh that read and change what is on GitHub (api,
      pr, issue, repo, run, workflow, release, search, label, status,
      cache), without those that work in a local clone or with local
      files (pr checkout, repo clone, run download, release upload...)
      and without the flags that read or write a file or start an
      editor or the browser; never alias, extension, config, auth,
      browse or gist, nor a name gh would take for an alias or an
      extension of the user's. }
    class function CliAllows(const AArgs: array of string; out AReason: string): boolean;
      override;
    {** gh auth switch with the host and the user. }
    function SwitchAccount(const AHost, ALogin: string; out AError: string): boolean;
      override;
    function Version(out AVersion: string): boolean; override;
    function PullJob(const ARoot, ABranch, ALogin: string): TGittanPullRequestJob; override;
    function ReviewJob(const ARoot, ARepo: string; ANumber: integer): TGittanReviewJob;
      override;
    function AccountJob(const ARoot: string): TGittanForgeJob; override;
    function WebUrl(const ARoot: string; const ATarget: TGittanWebTarget;
      out AUrl, AError: string): boolean; override;
    function FileOfWebUrl(const AUrl: string; out ARepo, APath: string;
      out ALine: integer): boolean; override;
    function PullRef(ANumber: integer): string; override;
    class function HasPullActions: boolean; override;
    function ActionJob(const ARoot, ARepo: string; ANumber: integer;
      AAction: TGittanPullAction; const AText: string): TGittanPullActionJob; override;
    class function CanOpenPulls: boolean; override;
    {** pull_request_template with .md, .txt or no extension, in .github,
      the root and docs. }
    class function PullTemplates: TStringArray; override;
    {** gh browse --no-browser with no target: gh's default repository. }
    function PullRepoUrl(const ARoot: string; out AUrl, AError: string): boolean; override;
    function NewPullJob(const ARoot: string; const ANew: TGittanNewPull): TGittanNewPullJob;
      override;
    class function HasCheckLogs: boolean; override;
    function ChecksJob(const ARoot, ARepo: string; ANumber: integer): TGittanChecksJob;
      override;
    function RerunJob(const ARoot, ARepo: string; const ARuns: TStringArray): TGittanRerunJob;
      override;
    class function KnowsReviewed: boolean; override;
    function ReviewedJob(const ARoot, ARepo: string; ANumber: integer): TGittanReviewedJob;
      override;
  end;

{** gh's configuration folder: GH_CONFIG_DIR, else "GitHub CLI" in
  AppData on Windows, else gh in XDG_CONFIG_HOME or ~/.config. }
function GhConfigDir: string;

{** The hosts gh is logged in to, the top-level keys of its hosts.yml
  (AText), in lower case. }
function GhHosts(const AText: string): TStringArray;

{** The accounts of gh's hosts.yml (AText): under each host's key the
  logins under "users:" (gh 2.40 and later), the one "user:" names
  active; a host with "user:" alone (an older gh) has that one. Hosts
  and logins in the order of the file, hosts in lower case. }
function GhAccounts(const AText: string): TGittanForgeAccounts;

{** The host gh reaches through the environment with no login in
  hosts.yml: AHost (GH_HOST) in lower case when the token gh takes for
  it is given, AEnterpriseToken (GH_ENTERPRISE_TOKEN or
  GITHUB_ENTERPRISE_TOKEN) for a GitHub Enterprise Server, AToken
  (GH_TOKEN or GITHUB_TOKEN) for one under ghe.com; empty otherwise. }
function GhEnvHost(const AHost, AToken, AEnterpriseToken: string): string;

implementation

uses
  Math, DateUtils, fpjson, jsonparser, gittan.git;

function GhConfigDir: string;
begin
  Result := EnvironmentVariable('GH_CONFIG_DIR');
  if Result <> '' then
    Exit;
  {$ifdef windows}
  Result := EnvironmentVariable('AppData');
  if Result <> '' then
    Result := IncludeTrailingPathDelimiter(Result) + 'GitHub CLI';
  {$else}
  Result := EnvironmentVariable('XDG_CONFIG_HOME');
  if Result = '' then
    Result := IncludeTrailingPathDelimiter(GetUserDir) + '.config';
  Result := IncludeTrailingPathDelimiter(Result) + 'gh';
  {$endif}
end;

function GhHosts(const AText: string): TStringArray;
var
  Line, Host: string;
begin
  Result := nil;
  for Line in AText.Split([#10]) do
  begin
    { A key at the start of a line, "host:"; the settings under it are
      indented. }
    if (Line = '') or (Line[1] in [' ', #9, '#', '-']) then
      Continue;
    Host := Trim(Line);
    if (Host = '') or (Host[Length(Host)] <> ':') then
      Continue;
    Host := LowerCase(Trim(Copy(Host, 1, Length(Host) - 1)));
    if (Length(Host) >= 2) and (Host[1] in ['"', '''']) then
      Host := Copy(Host, 2, Length(Host) - 2);
    if Host <> '' then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := Host;
    end;
  end;
end;

{ AText without the quotes YAML may put around a key or a value. }
function Unquoted(const AText: string): string;
begin
  Result := Trim(AText);
  if (Length(Result) >= 2) and (Result[1] in ['"', '''']) and
    (Result[Length(Result)] = Result[1]) then
    Result := Copy(Result, 2, Length(Result) - 2);
end;

function GhAccounts(const AText: string): TGittanForgeAccounts;
var
  Line, Host, Key, Value, Active: string;
  Indent, HostIndent, UserIndent, Colon, First, i: integer;
  InUsers, Found: boolean;

  { The host read so far, its active login marked or added. }
  procedure EndHost;
  var
    j: integer;
  begin
    if (Host = '') or (Active = '') then
      Exit;
    Found := False;
    for j := First to High(Result) do
      if SameText(Result[j].Login, Active) then
      begin
        Result[j].Active := True;
        Found := True;
      end;
    if not Found then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)].Host := Host;
      Result[High(Result)].Login := Active;
      Result[High(Result)].Active := True;
    end;
  end;

begin
  Result := nil;
  Host := '';
  Active := '';
  First := 0;
  HostIndent := -1;
  UserIndent := -1;
  InUsers := False;
  for Line in AText.Split([#10]) do
  begin
    if (Trim(Line) = '') or (TrimLeft(Line)[1] in ['#', '-']) then
      Continue;
    Indent := 0;
    while (Indent < Length(Line)) and (Line[Indent + 1] in [' ', #9]) do
      Inc(Indent);
    Colon := Pos(':', Line);
    if Colon = 0 then
      Continue;
    Key := Unquoted(Copy(Line, Indent + 1, Colon - Indent - 1));
    Value := Unquoted(Copy(Line, Colon + 1, MaxInt));
    if Indent = 0 then
    begin
      { A new host, a key with nothing after the colon. }
      EndHost;
      Host := '';
      Active := '';
      if (Key <> '') and (Value = '') then
        Host := LowerCase(Key);
      First := Length(Result);
      HostIndent := -1;
      UserIndent := -1;
      InUsers := False;
      Continue;
    end;
    if Host = '' then
      Continue;
    if HostIndent < 0 then
      HostIndent := Indent;
    if Indent <= HostIndent then
    begin
      InUsers := Key = 'users';
      UserIndent := -1;
      if Key = 'user' then
        Active := Value;
    end
    else if InUsers and (Key <> '') then
    begin
      { A login is a key one level in; its settings are further in. }
      if UserIndent < 0 then
        UserIndent := Indent;
      if Indent = UserIndent then
      begin
        Found := False;
        for i := First to High(Result) do
          Found := Found or SameText(Result[i].Login, Key);
        if not Found then
        begin
          SetLength(Result, Length(Result) + 1);
          Result[High(Result)].Host := Host;
          Result[High(Result)].Login := Key;
          Result[High(Result)].Active := False;
        end;
      end;
    end;
  end;
  EndHost;
end;

function GhEnvHost(const AHost, AToken, AEnterpriseToken: string): string;
begin
  Result := LowerCase(Trim(AHost));
  if (Result = '') or (Result = 'github.com') then
    Exit('');
  if (Result = 'ghe.com') or Result.EndsWith('.ghe.com') then
  begin
    if AToken = '' then
      Result := '';
  end
  else if AEnterpriseToken = '' then
    Result := '';
end;

{ ---------------------------------------------------------------------------
  gh
  --------------------------------------------------------------------------- }

{ Runs gh (AExe) in ADir: true when it succeeded, with its standard
  output in AOutput and, on failure, its message in AError. Its prompts
  and its update notice are off, since nobody could answer the one and
  the other would land in stderr. }
function RunGh(const AExe, ADir: string; const AArgs: array of string;
  out AOutput, AError: string; ACancel: TGittanCancelEvent = nil): boolean;
begin
  Result := RunCli(AExe, ADir, AArgs, TGittanGitHubForge.CliEnv, AOutput, AError, '', ACancel);
end;

{ Splits "host/owner/name" (HostedRepo) into the host and "owner/name";
  AHost is '' for one without. }
procedure SplitHosted(const ARepo: string; out AHost, APath: string);
var
  p: integer;
begin
  AHost := '';
  APath := ARepo;
  p := Pos('/', ARepo);
  if Pos('/', ARepo, p + 1) = 0 then
    Exit;
  AHost := Copy(ARepo, 1, p - 1);
  APath := Copy(ARepo, p + 1, MaxInt);
end;

{ The arguments of gh api on AHost, gh's own choice for ''. }
function ApiArgs(const AHost: string; const AArgs: TStringArray): TStringArray;
begin
  Result := ['api'];
  if AHost <> '' then
    Result := Concat(Result, ['--hostname', AHost]);
  Result := Concat(Result, AArgs);
end;

{ ---------------------------------------------------------------------------
  Reading JSON
  --------------------------------------------------------------------------- }

{ A path through nested objects, nil when a step is missing or not an
  object. }
function Dig(AData: TJSONData; const ANames: array of string): TJSONData;
var
  i: integer;
begin
  Result := AData;
  for i := 0 to High(ANames) do
  begin
    if (Result = nil) or (Result.JSONType <> jtObject) then
      Exit(nil);
    Result := TJSONObject(Result).Find(ANames[i]);
  end;
end;

{ An integer field that may be null. }
function IntOf(AObject: TJSONObject; const AName: string): integer;
var
  Data: TJSONData;
begin
  Data := AObject.Find(AName);
  if (Data <> nil) and (Data.JSONType = jtNumber) then
    Result := Data.AsInteger
  else
    Result := 0;
end;

{ A string field, empty when it is missing, null or not a string. }
function StrOf(AObject: TJSONObject; const AName: string): string;
var
  Data: TJSONData;
begin
  Data := AObject.Find(AName);
  if (Data <> nil) and (Data.JSONType = jtString) then
    Result := Data.AsString
  else
    Result := '';
end;

{ The string at AName of the object at AField, empty when either is
  missing or null. }
function NestedString(AObject: TJSONObject; const AField, AName: string): string;
var
  Inner: TJSONData;
begin
  Result := '';
  Inner := AObject.Find(AField);
  if (Inner <> nil) and (Inner.JSONType = jtObject) then
    Result := StrOf(TJSONObject(Inner), AName);
end;

{ A time as GitHub gives it, "2026-10-20T12:34:56Z", in UTC; 0 when the
  field is missing or not a time. }
function TimeOf(AObject: TJSONObject; const AName: string): TDateTime;
begin
  if not TryISO8601ToDate(StrOf(AObject, AName), Result, True) then
    Result := 0;
end;

{ GitHub's words, as gittan.forge's kinds. }

function StateOf(const S: string): TGittanPullState;
begin
  case S of
    'MERGED': Result := prMerged;
    'CLOSED': Result := prClosed;
    else
      Result := prOpen;
  end;
end;

function DecisionOf(const S: string): TGittanReviewDecision;
begin
  case S of
    'APPROVED': Result := rdApproved;
    'CHANGES_REQUESTED': Result := rdChangesRequested;
    'REVIEW_REQUIRED': Result := rdReviewRequired;
    else
      Result := rdNone;
  end;
end;

function VerdictOf(const S: string): TGittanReviewVerdict;
begin
  case S of
    'APPROVED': Result := rvApproved;
    'CHANGES_REQUESTED': Result := rvChangesRequested;
    'COMMENTED': Result := rvCommented;
    'DISMISSED': Result := rvDismissed;
    else
      Result := rvNone;
  end;
end;

{ The state of a commit's statusCheckRollup. }
function RollupOf(const S: string): TGittanChecksState;
begin
  case S of
    'SUCCESS': Result := chkPassed;
    'FAILURE', 'ERROR': Result := chkFailed;
    'PENDING', 'EXPECTED': Result := chkPending;
    else
      Result := chkNone;
  end;
end;

{ ---------------------------------------------------------------------------
  The open repository's pull requests
  --------------------------------------------------------------------------- }

{ A CheckRun has a status (COMPLETED, IN_PROGRESS, QUEUED, ...) and, once
  completed, a conclusion; a StatusContext (the older commit status API)
  has a state. }
function CheckStateOf(ACheck: TJSONObject): TGittanChecksState;
var
  Verdict: string;
begin
  if StrOf(ACheck, '__typename') = 'StatusContext' then
    Verdict := StrOf(ACheck, 'state')
  else if StrOf(ACheck, 'status') = 'COMPLETED' then
    Verdict := StrOf(ACheck, 'conclusion')
  else
    Verdict := 'PENDING';
  case Verdict of
    'SUCCESS', 'SKIPPED', 'NEUTRAL':
      Result := chkPassed;
    'FAILURE', 'ERROR', 'CANCELLED', 'TIMED_OUT', 'ACTION_REQUIRED', 'STARTUP_FAILURE':
      Result := chkFailed;
    else
      Result := chkPending;
  end;
end;

{ A check's name: a CheckRun's name, a StatusContext's context. }
function CheckNameOf(ACheck: TJSONObject): string;
begin
  Result := StrOf(ACheck, 'name');
  if Result = '' then
    Result := StrOf(ACheck, 'context');
end;

procedure CountCheck(ACheck: TJSONObject; var APull: TGittanPullRequest);
begin
  case CheckStateOf(ACheck) of
    chkPassed: Inc(APull.ChecksPassed);
    chkFailed: Inc(APull.ChecksFailed);
    else
      Inc(APull.ChecksPending);
  end;
end;

{ Which of AChecks, a statusCheckRollup, failed and when, sorted, as gh
  promises no order. Each attempt has a job, so an address, of its own. }
function FailedRunsOf(AChecks: TJSONData): string;
var
  Runs: TStringList;
  Check: TJSONObject;
  i: integer;
begin
  Runs := TStringList.Create;
  try
    for i := 0 to AChecks.Count - 1 do
      if AChecks.Items[i].JSONType = jtObject then
      begin
        Check := TJSONObject(AChecks.Items[i]);
        if CheckStateOf(Check) = chkFailed then
          Runs.Add(CheckNameOf(Check) + #9 + StrOf(Check, 'detailsUrl') +
            StrOf(Check, 'targetUrl') + #9 + StrOf(Check, 'startedAt') + #9 +
            StrOf(Check, 'completedAt'));
      end;
    Runs.Sort;
    Result := string.Join(#10, Runs.ToStringArray);
  finally
    Runs.Free;
  end;
end;

function ReadPull(AObject: TJSONObject; out APull: TGittanPullRequest): boolean;
var
  Checks, Labels, Reviews, Reviewer, Requests: TJSONData;
  i, n: integer;
  Name: string;
begin
  APull := Default(TGittanPullRequest);
  Result := AObject.IndexOfName('number') >= 0;
  if not Result then
    Exit;
  APull.Number := IntOf(AObject, 'number');
  APull.Title := StrOf(AObject, 'title');
  APull.State := StateOf(StrOf(AObject, 'state'));
  APull.ReviewDecision := DecisionOf(StrOf(AObject, 'reviewDecision'));
  APull.Url := StrOf(AObject, 'url');
  APull.Repo := RepoPathOfUrl(APull.Url);
  APull.HeadRef := StrOf(AObject, 'headRefName');
  APull.HeadOid := StrOf(AObject, 'headRefOid');
  APull.BaseRef := StrOf(AObject, 'baseRefName');
  APull.IsDraft := AObject.Get('isDraft', False);
  APull.Author := NestedString(AObject, 'author', 'login');
  Checks := AObject.Find('statusCheckRollup');
  if (Checks <> nil) and (Checks.JSONType = jtArray) then
  begin
    for i := 0 to Checks.Count - 1 do
      if Checks.Items[i].JSONType = jtObject then
        CountCheck(TJSONObject(Checks.Items[i]), APull);
    APull.FailedRuns := FailedRunsOf(Checks);
  end;
  APull.Created := TimeOf(AObject, 'createdAt');
  APull.Updated := TimeOf(AObject, 'updatedAt');
  APull.Additions := IntOf(AObject, 'additions');
  APull.Deletions := IntOf(AObject, 'deletions');
  APull.ChangedFiles := IntOf(AObject, 'changedFiles');
  Labels := AObject.Find('labels');
  if (Labels <> nil) and (Labels.JSONType = jtArray) then
    for i := 0 to Labels.Count - 1 do
      if Labels.Items[i].JSONType = jtObject then
      begin
        Name := StrOf(TJSONObject(Labels.Items[i]), 'name');
        if Name = '' then
          Continue;
        if APull.Labels <> '' then
          APull.Labels := APull.Labels + ', ';
        APull.Labels := APull.Labels + Name;
      end;
  Reviews := AObject.Find('latestReviews');
  if (Reviews <> nil) and (Reviews.JSONType = jtArray) then
    for i := 0 to Reviews.Count - 1 do
      if Reviews.Items[i].JSONType = jtObject then
      begin
        Reviewer := TJSONObject(Reviews.Items[i]).Find('author');
        if (Reviewer = nil) or (Reviewer.JSONType <> jtObject) then
          Continue;
        n := Length(APull.Reviews);
        SetLength(APull.Reviews, n + 1);
        APull.Reviews[n].Login := StrOf(TJSONObject(Reviewer), 'login');
        APull.Reviews[n].Verdict := VerdictOf(StrOf(TJSONObject(Reviews.Items[i]), 'state'));
      end;
  Requests := AObject.Find('reviewRequests');
  if (Requests <> nil) and (Requests.JSONType = jtArray) then
    for i := 0 to Requests.Count - 1 do
      if Requests.Items[i].JSONType = jtObject then
      begin
        Name := StrOf(TJSONObject(Requests.Items[i]), 'login');
        if Name = '' then
          Continue;
        n := Length(APull.Requested);
        SetLength(APull.Requested, n + 1);
        APull.Requested[n] := Name;
      end;
end;

function ParsePullRequest(const AJson: string; out APull: TGittanPullRequest): boolean;
var
  Data: TJSONData;
begin
  APull := Default(TGittanPullRequest);
  Result := False;
  try
    Data := GetJSON(AJson);
  except
    Exit;
  end;
  try
    if (Data <> nil) and (Data.JSONType = jtObject) then
      Result := ReadPull(TJSONObject(Data), APull);
  finally
    Data.Free;
  end;
end;

function ParsePullRequests(const AJson: string; out APulls: TGittanPullRequests): boolean;
var
  Data: TJSONData;
  i, n: integer;
begin
  APulls := nil;
  Result := False;
  try
    Data := GetJSON(AJson);
  except
    Exit;
  end;
  try
    if (Data = nil) or (Data.JSONType <> jtArray) then
      Exit;
    SetLength(APulls, Data.Count);
    n := 0;
    for i := 0 to Data.Count - 1 do
      if (Data.Items[i].JSONType = jtObject) and ReadPull(TJSONObject(Data.Items[i]),
        APulls[n]) then
        Inc(n);
    SetLength(APulls, n);
    Result := True;
  finally
    Data.Free;
  end;
end;

{ ---------------------------------------------------------------------------
  The user's pull requests across every repository
  --------------------------------------------------------------------------- }

{ Whether a node of AField's nodes has an author who is not AAuthor
  and not a bot (a deleted user's author is null and counts too, as
  someone else). }
function OthersIn(AObject: TJSONObject; const AField, AAuthor: string): boolean;
var
  Nodes, Author: TJSONData;
  i: integer;
begin
  Result := False;
  Nodes := Dig(AObject, [AField, 'nodes']);
  if (Nodes = nil) or (Nodes.JSONType <> jtArray) then
    Exit;
  for i := 0 to Nodes.Count - 1 do
  begin
    if Nodes.Items[i].JSONType <> jtObject then
      Continue;
    Author := TJSONObject(Nodes.Items[i]).Find('author');
    if (Author = nil) or (Author.JSONType <> jtObject) then
      Exit(True);
    if (StrOf(TJSONObject(Author), '__typename') <> 'Bot') and
      not SameText(StrOf(TJSONObject(Author), 'login'), AAuthor) then
      Exit(True);
  end;
end;

{ The viewer's verdict from their reviews (the last thirty, oldest
  first): the latest that approved or asked for changes, a dismissal
  after it undoing it, a comment or a pending review leaving it be;
  rvNone when none of theirs said anything. }
function ViewerVerdictIn(AObject: TJSONObject; const ALogin: string): TGittanReviewVerdict;
var
  Nodes, Author: TJSONData;
  i: integer;
  Verdict: TGittanReviewVerdict;
begin
  Result := rvNone;
  if ALogin = '' then
    Exit;
  Nodes := Dig(AObject, ['reviews', 'nodes']);
  if (Nodes = nil) or (Nodes.JSONType <> jtArray) then
    Exit;
  for i := 0 to Nodes.Count - 1 do
  begin
    if Nodes.Items[i].JSONType <> jtObject then
      Continue;
    Author := TJSONObject(Nodes.Items[i]).Find('author');
    if (Author = nil) or (Author.JSONType <> jtObject) or
      not SameText(StrOf(TJSONObject(Author), 'login'), ALogin) then
      Continue;
    Verdict := VerdictOf(StrOf(TJSONObject(Nodes.Items[i]), 'state'));
    if Verdict in [rvApproved, rvChangesRequested, rvDismissed] then
      Result := Verdict;
  end;
end;

{ The reviewers asked now: the names in RequestedOf, and whether ALogin
  is among them in person. }
procedure ReadRequests(AObject: TJSONObject; const ALogin: string; var APull: TGittanForgePull);
var
  Nodes, Who: TJSONData;
  i, n: integer;
  Name: string;
begin
  Nodes := Dig(AObject, ['reviewRequests', 'nodes']);
  if (Nodes = nil) or (Nodes.JSONType <> jtArray) then
    Exit;
  for i := 0 to Nodes.Count - 1 do
  begin
    if Nodes.Items[i].JSONType <> jtObject then
      Continue;
    Who := TJSONObject(Nodes.Items[i]).Find('requestedReviewer');
    if (Who = nil) or (Who.JSONType <> jtObject) then
      Continue;
    Name := StrOf(TJSONObject(Who), 'login');
    if Name = '' then
      Name := StrOf(TJSONObject(Who), 'name');
    if Name = '' then
      Continue;
    if (StrOf(TJSONObject(Who), '__typename') <> 'Team') and (ALogin <> '') and
      SameText(Name, ALogin) then
      APull.Requested := True;
    n := Length(APull.RequestedOf);
    SetLength(APull.RequestedOf, n + 1);
    APull.RequestedOf[n] := Name;
  end;
end;

{ The latest review of each reviewer, from latestReviews. }
procedure ReadLatestReviews(AObject: TJSONObject; var APull: TGittanForgePull);
var
  Nodes, Author: TJSONData;
  i, n: integer;
begin
  Nodes := Dig(AObject, ['latestReviews', 'nodes']);
  if (Nodes = nil) or (Nodes.JSONType <> jtArray) then
    Exit;
  for i := 0 to Nodes.Count - 1 do
  begin
    if Nodes.Items[i].JSONType <> jtObject then
      Continue;
    Author := TJSONObject(Nodes.Items[i]).Find('author');
    if (Author = nil) or (Author.JSONType <> jtObject) then
      Continue;
    n := Length(APull.Reviews);
    SetLength(APull.Reviews, n + 1);
    APull.Reviews[n].Login := StrOf(TJSONObject(Author), 'login');
    APull.Reviews[n].Verdict := VerdictOf(StrOf(TJSONObject(Nodes.Items[i]), 'state'));
  end;
end;

{ The head commit's checks: the rollup's state as the forge's sum, and
  each of its contexts by name, with whether there are more. }
procedure ReadChecks(AObject: TJSONObject; var APull: TGittanForgePull);
var
  Nodes, Rollup, Contexts: TJSONData;
  i, n: integer;
begin
  { commits.nodes[0].commit.statusCheckRollup }
  Nodes := Dig(AObject, ['commits', 'nodes']);
  if (Nodes = nil) or (Nodes.JSONType <> jtArray) or (Nodes.Count = 0) then
    Exit;
  Rollup := Dig(Nodes.Items[0], ['commit', 'statusCheckRollup']);
  if (Rollup = nil) or (Rollup.JSONType <> jtObject) then
    Exit;
  APull.Checks := RollupOf(StrOf(TJSONObject(Rollup), 'state'));
  Contexts := Dig(Rollup, ['contexts', 'pageInfo']);
  if (Contexts <> nil) and (Contexts.JSONType = jtObject) then
    APull.ChecksMore := TJSONObject(Contexts).Get('hasNextPage', False);
  Contexts := Dig(Rollup, ['contexts', 'nodes']);
  if (Contexts = nil) or (Contexts.JSONType <> jtArray) then
    Exit;
  for i := 0 to Contexts.Count - 1 do
  begin
    if Contexts.Items[i].JSONType <> jtObject then
      Continue;
    if CheckNameOf(TJSONObject(Contexts.Items[i])) = '' then
      Continue;
    n := Length(APull.CheckList);
    SetLength(APull.CheckList, n + 1);
    APull.CheckList[n].Name := CheckNameOf(TJSONObject(Contexts.Items[i]));
    APull.CheckList[n].State := CheckStateOf(TJSONObject(Contexts.Items[i]));
  end;
end;

function ReadForgePull(AObject: TJSONObject; const ALogin: string;
  out APull: TGittanForgePull): boolean;
var
  Verdict: TGittanReviewVerdict;
begin
  APull := Default(TGittanForgePull);
  Result := AObject.IndexOfName('number') >= 0;
  if not Result then
    Exit;
  APull.Number := IntOf(AObject, 'number');
  APull.Title := StrOf(AObject, 'title');
  APull.Url := StrOf(AObject, 'url');
  APull.IsDraft := AObject.Get('isDraft', False);
  APull.State := StateOf(StrOf(AObject, 'state'));
  APull.ReviewDecision := DecisionOf(StrOf(AObject, 'reviewDecision'));
  APull.Created := TimeOf(AObject, 'createdAt');
  APull.Updated := TimeOf(AObject, 'updatedAt');
  APull.Author := NestedString(AObject, 'author', 'login');
  APull.Repo := NestedString(AObject, 'repository', 'nameWithOwner');
  APull.HeadRef := StrOf(AObject, 'headRefName');
  APull.BaseRef := StrOf(AObject, 'baseRefName');
  { The viewer's latest review as GitHub names it, unless their reviews
    say an earlier approval or request for changes still stands, which
    a comment after it does not undo. }
  APull.MyReview := VerdictOf(NestedString(AObject, 'viewerLatestReview', 'state'));
  Verdict := ViewerVerdictIn(AObject, ALogin);
  if Verdict <> rvNone then
    APull.MyReview := Verdict;
  ReadRequests(AObject, ALogin, APull);
  ReadLatestReviews(AObject, APull);
  APull.Feedback := OthersIn(AObject, 'comments', APull.Author) or
    OthersIn(AObject, 'reviews', APull.Author);
  ReadChecks(AObject, APull);
end;

{ The pull requests of a search's nodes; nodes that are not pull
  requests are skipped. ALogin is the viewer's. }
procedure ReadSearch(AData: TJSONObject; const AName, ALogin: string;
  out APulls: TGittanForgePulls);
var
  Nodes: TJSONData;
  i, n: integer;
  Pull: TGittanForgePull;
begin
  APulls := nil;
  Nodes := Dig(AData, [AName, 'nodes']);
  if (Nodes = nil) or (Nodes.JSONType <> jtArray) then
    Exit;
  SetLength(APulls, Nodes.Count);
  n := 0;
  for i := 0 to Nodes.Count - 1 do
    if (Nodes.Items[i].JSONType = jtObject) and
      ReadForgePull(TJSONObject(Nodes.Items[i]), ALogin, Pull) then
    begin
      APulls[n] := Pull;
      Inc(n);
    end;
  SetLength(APulls, n);
end;

function ParseForgeLeft(const AJson: string; out AMine, AReview: integer): boolean;

  function Left(AData: TJSONData; const AName: string; out ALeft: integer): boolean;
  var
    Count, Nodes: TJSONData;
  begin
    ALeft := 0;
    Count := Dig(AData, [AName, 'issueCount']);
    Result := (Count <> nil) and (Count.JSONType = jtNumber);
    if not Result then
      Exit;
    ALeft := Count.AsInteger;
    Nodes := Dig(AData, [AName, 'nodes']);
    if (Nodes <> nil) and (Nodes.JSONType = jtArray) then
      ALeft := Max(0, ALeft - Nodes.Count);
  end;

var
  Root, Data: TJSONData;
begin
  AMine := 0;
  AReview := 0;
  Result := False;
  try
    Root := GetJSON(AJson);
  except
    Exit;
  end;
  try
    if (Root = nil) or (Root.JSONType <> jtObject) then
      Exit;
    Data := TJSONObject(Root).Find('data');
    if (Data = nil) or (Data.JSONType <> jtObject) then
      Exit;
    Result := Left(Data, 'mine', AMine) and Left(Data, 'review', AReview);
  finally
    Root.Free;
  end;
end;

function ParseForgeAnswer(const AJson: string; out ALogin: string;
  out AMine, AReview: TGittanForgePulls; out AError: string): boolean;
var
  AvatarUrl: string;
begin
  Result := ParseForgeAnswer(AJson, ALogin, AvatarUrl, AMine, AReview, AError);
end;

function ParseForgeAnswer(const AJson: string; out ALogin, AAvatarUrl: string;
  out AMine, AReview: TGittanForgePulls; out AError: string): boolean;
var
  Root, Data, Errors: TJSONData;
begin
  ALogin := '';
  AAvatarUrl := '';
  AMine := nil;
  AReview := nil;
  AError := '';
  Result := False;
  try
    Root := GetJSON(AJson);
  except
    Exit;
  end;
  try
    if (Root = nil) or (Root.JSONType <> jtObject) then
      Exit;
    Errors := TJSONObject(Root).Find('errors');
    if (Errors <> nil) and (Errors.JSONType = jtArray) and (Errors.Count > 0) and
      (Errors.Items[0].JSONType = jtObject) then
      AError := StrOf(TJSONObject(Errors.Items[0]), 'message');
    Data := TJSONObject(Root).Find('data');
    if (Data = nil) or (Data.JSONType <> jtObject) then
      Exit;
    ALogin := NestedString(TJSONObject(Data), 'viewer', 'login');
    AAvatarUrl := NestedString(TJSONObject(Data), 'viewer', 'avatarUrl');
    ReadSearch(TJSONObject(Data), 'mine', ALogin, AMine);
    ReadSearch(TJSONObject(Data), 'review', ALogin, AReview);

    Result := True;
  finally
    Root.Free;
  end;
end;

{ ---------------------------------------------------------------------------
  Review threads and the conversation
  --------------------------------------------------------------------------- }

{ The login of a comment's author; a deleted account has none. }
function AuthorOf(AObject: TJSONObject): string;
begin
  Result := NestedString(AObject, 'author', 'login');
  if Result = '' then
    Result := 'ghost';
end;

function BodyOf(AObject: TJSONObject): string;
begin
  Result := StringReplace(StrOf(AObject, 'body'), #13#10, #10, [rfReplaceAll]);
end;

function ReadComment(AObject: TJSONObject): TGittanReviewComment;
begin
  Result := Default(TGittanReviewComment);
  Result.Author := AuthorOf(AObject);
  Result.Body := BodyOf(AObject);
  Result.Url := StrOf(AObject, 'url');
  Result.Created := TimeOf(AObject, 'createdAt');
end;

function ReadThread(AObject: TJSONObject; out AThread: TGittanReviewThread): boolean;
var
  Nodes: TJSONData;
  i, n: integer;
begin
  AThread := Default(TGittanReviewThread);
  AThread.Path := StrOf(AObject, 'path');
  Result := AThread.Path <> '';
  if not Result then
    Exit;
  AThread.Line := IntOf(AObject, 'line');
  AThread.StartLine := IntOf(AObject, 'startLine');
  AThread.OriginalLine := IntOf(AObject, 'originalLine');
  AThread.LeftSide := StrOf(AObject, 'diffSide') = 'LEFT';
  AThread.Resolved := AObject.Get('isResolved', False);
  AThread.Outdated := AObject.Get('isOutdated', False);
  AThread.OnFile := StrOf(AObject, 'subjectType') = 'FILE';
  if AThread.OnFile then
    AThread.Line := 0;
  Nodes := Dig(AObject, ['comments', 'nodes']);
  if (Nodes = nil) or (Nodes.JSONType <> jtArray) then
    Exit;
  SetLength(AThread.Comments, Nodes.Count);
  n := 0;
  for i := 0 to Nodes.Count - 1 do
    if Nodes.Items[i].JSONType = jtObject then
    begin
      AThread.Comments[n] := ReadComment(TJSONObject(Nodes.Items[i]));
      Inc(n);
    end;
  SetLength(AThread.Comments, n);
end;

function ParseReviewThreads(const AJson: string; var AThreads: TGittanReviewThreads;
  out AHeadOid: string; out AHasNext: boolean; out ACursor: string): boolean;
var
  Cut: boolean;
begin
  Cut := False;
  Result := ParseReviewThreads(AJson, AThreads, AHeadOid, AHasNext, ACursor, Cut);
end;

function ParseReviewThreads(const AJson: string; var AThreads: TGittanReviewThreads;
  out AHeadOid: string; out AHasNext: boolean; out ACursor: string;
  var ACut: boolean): boolean;
var
  Data, Pull, Threads, Info, Nodes, Comments, Total: TJSONData;
  Thread: TGittanReviewThread;
  i: integer;
begin
  AHeadOid := '';
  AHasNext := False;
  ACursor := '';
  Result := False;
  try
    Data := GetJSON(AJson);
  except
    Exit;
  end;
  try
    Pull := Dig(Data, ['data', 'repository', 'pullRequest']);
    if (Pull = nil) or (Pull.JSONType <> jtObject) then
      Exit;
    AHeadOid := StrOf(TJSONObject(Pull), 'headRefOid');
    Threads := Dig(Pull, ['reviewThreads']);
    if (Threads = nil) or (Threads.JSONType <> jtObject) then
      Exit;
    Info := Dig(Threads, ['pageInfo']);
    if (Info <> nil) and (Info.JSONType = jtObject) then
    begin
      AHasNext := TJSONObject(Info).Get('hasNextPage', False);
      ACursor := StrOf(TJSONObject(Info), 'endCursor');
      AHasNext := AHasNext and (ACursor <> '');
    end;
    Nodes := Dig(Threads, ['nodes']);
    if (Nodes <> nil) and (Nodes.JSONType = jtArray) then
      for i := 0 to Nodes.Count - 1 do
      begin
        if (Nodes.Items[i].JSONType = jtObject) and
          ReadThread(TJSONObject(Nodes.Items[i]), Thread) and (Length(Thread.Comments) > 0) then
        begin
          SetLength(AThreads, Length(AThreads) + 1);
          AThreads[High(AThreads)] := Thread;
        end;
        { More replies than the page carries: the rest are not read. }
        Total := Dig(Nodes.Items[i], ['comments', 'totalCount']);
        Comments := Dig(Nodes.Items[i], ['comments', 'nodes']);
        if (Total <> nil) and (Total.JSONType = jtNumber) and (Comments <> nil) and
          (Comments.JSONType = jtArray) and (Total.AsInt64 > Comments.Count) then
          ACut := True;
      end;
    Result := True;
  finally
    Data.Free;
  end;
end;

function ParsePullNotes(const AJson: string; out ANotes: TGittanPullNotes): boolean;
var
  Data, Pull, Nodes: TJSONData;
  Node: TJSONObject;
  Note: TGittanPullNote;
  i, j: integer;

  procedure Add;
  begin
    SetLength(ANotes, Length(ANotes) + 1);
    ANotes[High(ANotes)] := Note;
  end;

begin
  ANotes := nil;
  Result := False;
  try
    Data := GetJSON(AJson);
  except
    Exit;
  end;
  try
    Pull := Dig(Data, ['data', 'repository', 'pullRequest']);
    if (Pull = nil) or (Pull.JSONType <> jtObject) then
      Exit;
    Nodes := Dig(Pull, ['comments', 'nodes']);
    if (Nodes <> nil) and (Nodes.JSONType = jtArray) then
      for i := 0 to Nodes.Count - 1 do
        if Nodes.Items[i].JSONType = jtObject then
        begin
          Node := TJSONObject(Nodes.Items[i]);
          Note := Default(TGittanPullNote);
          Note.Kind := pnComment;
          Note.Author := AuthorOf(Node);
          Note.Body := Trim(BodyOf(Node));
          Note.Url := StrOf(Node, 'url');
          Note.Created := TimeOf(Node, 'createdAt');
          if Note.Body <> '' then
            Add;
        end;
    Nodes := Dig(Pull, ['reviews', 'nodes']);
    if (Nodes <> nil) and (Nodes.JSONType = jtArray) then
      for i := 0 to Nodes.Count - 1 do
        if Nodes.Items[i].JSONType = jtObject then
        begin
          Node := TJSONObject(Nodes.Items[i]);
          Note := Default(TGittanPullNote);
          case VerdictOf(StrOf(Node, 'state')) of
            rvApproved: Note.Kind := pnApproved;
            rvChangesRequested: Note.Kind := pnChangesRequested;
            rvDismissed: Note.Kind := pnDismissed;
            rvCommented: Note.Kind := pnCommented;
            else
              Continue;
          end;
          Note.Author := AuthorOf(Node);
          Note.Body := Trim(BodyOf(Node));
          Note.Url := StrOf(Node, 'url');
          Note.Created := TimeOf(Node, 'submittedAt');
          if (Note.Body <> '') or (Note.Kind <> pnCommented) then
            Add;
        end;
    { Comments and reviews each come in order; together they are sorted
      by time, keeping that order among equal times. }
    for i := 1 to High(ANotes) do
    begin
      Note := ANotes[i];
      j := i - 1;
      while (j >= 0) and (ANotes[j].Created > Note.Created) do
      begin
        ANotes[j + 1] := ANotes[j];
        Dec(j);
      end;
      ANotes[j + 1] := Note;
    end;
    Result := True;
  finally
    Data.Free;
  end;
end;

{ ---------------------------------------------------------------------------
  Addresses
  --------------------------------------------------------------------------- }

function RepoPathOfUrl(const AUrl: string): string;
var
  Rest: string;
  p, Slashes, i: integer;
begin
  Result := '';
  p := Pos('://', AUrl);
  if p = 0 then
    Exit;
  Rest := Copy(AUrl, p + 3, MaxInt);
  p := Pos('/', Rest);
  if p = 0 then
    Exit;
  Rest := Copy(Rest, p + 1, MaxInt);
  { owner/repo: up to the second slash, or the end. }
  Slashes := 0;
  for i := 1 to Length(Rest) do
  begin
    if Rest[i] = '/' then
    begin
      Inc(Slashes);
      if Slashes = 2 then
      begin
        Rest := Copy(Rest, 1, i - 1);
        Break;
      end;
    end;
  end;
  if Pos('/', Rest) > 0 then
    Result := Rest;
end;

function GitHubWebArgs(const ATarget: TGittanWebTarget): TStringArray;
var
  Target: string;
begin
  case ATarget.Kind of
    wtFile:
    begin
      Target := ATarget.Path;
      if ATarget.Line > 0 then
        Target := Target + ':' + IntToStr(ATarget.Line);
      { The path after "--", so one that starts with "-" (-s, the
        settings) is not taken for a flag. }
      if ATarget.Commit <> '' then
        Result := ['--commit=' + ATarget.Commit, '--', Target]
      else if ATarget.Branch <> '' then
        Result := ['--branch=' + ATarget.Branch, '--', Target]
      else
        Result := ['--', Target];
    end;
    wtCommit:
      Result := [ATarget.Commit];
    wtIssue:
      Result := [IntToStr(ATarget.Number)];
    else
      Result := nil;
  end;
end;

function GitHubNewPullUrl(const ARepoUrl, ABranch, AHeadRepo: string;
  const ABase: string; const ATitle: string; const ABody: string): string;
const
  { The longest GitHub takes; gh stops there too. }
  MaxUrl = 8192;
var
  Url, Head, Base, Body: string;

  function Escaped(const AText: string; ASlash: boolean): string;
  var
    c: char;
  begin
    Result := '';
    for c in AText do
      if (c in ['A'..'Z', 'a'..'z', '0'..'9', '-', '.', '_', '~']) or ASlash and (c = '/') then
        Result := Result + c
      else
        Result := Result + '%' + IntToHex(Ord(c), 2);
  end;

begin
  Url := Trim(ARepoUrl);
  while (Url <> '') and (Url[Length(Url)] = '/') do
    SetLength(Url, Length(Url) - 1);
  Head := Escaped(ABranch, True);
  Base := RepoPathOfUrl(Url);
  if (AHeadRepo <> '') and (Pos('/', AHeadRepo) > 1) and not SameText(AHeadRepo, Base) then
    Head := Copy(AHeadRepo, 1, Pos('/', AHeadRepo) - 1) + ':' + Head;
  if ABase <> '' then
    Head := Escaped(ABase, True) + '...' + Head;
  Result := Url + '/compare/' + Head + '?expand=1';
  if ATitle <> '' then
    Result := Result + '&title=' + Escaped(ATitle, False);
  if ABody = '' then
    Exit;
  Body := '&body=' + Escaped(ABody, False);
  if Length(Result) + Length(Body) <= MaxUrl then
    Result := Result + Body;
end;

{ ---------------------------------------------------------------------------
  The jobs
  --------------------------------------------------------------------------- }

type
  { gh pr view, gh pr list, gh pr list --search review-requested:@me and
    gh api user. }
  TGitHubPullJob = class(TGittanPullRequestJob)
  private
    FExe: string;
  protected
    function AskBranchPull(out APull: TGittanPullRequest): boolean; override;
    function AskOpenPulls(out APulls: TGittanPullRequests; out AError: string): boolean;
      override;
    function AskReviewPulls(out APulls: TGittanPullRequests): boolean; override;
    function AskLogin(out ALogin: string): boolean; override;
  public
    constructor Create(const AExe, ARoot, ABranch, ALogin: string);
  end;

  { gh pr review, gh pr merge or gh pr ready (GitHubPullActionArgs). }
  TGitHubPullActionJob = class(TGittanPullActionJob)
  private
    FExe: string;
  protected
    function Ask(out AError: string): boolean; override;
  public
    constructor Create(const AExe, ARoot, ARepo: string; ANumber: integer;
      AAction: TGittanPullAction; const AText: string);
  end;

  { gh pr create (GitHubNewPullArgs). }
  TGitHubNewPullJob = class(TGittanNewPullJob)
  private
    FExe: string;
  protected
    function Ask(out ANumber: integer; out AUrl, AError: string): boolean; override;
  public
    constructor Create(const AExe, ARoot: string; const ANew: TGittanNewPull);
  end;

  { gh pr view for the checks, then gh run view --log-failed for each
    failing one. }
  TGitHubChecksJob = class(TGittanChecksJob)
  private
    FExe: string;
    procedure ReadLog(var ACheck: TGittanCheckLog);
    function CheckJobs(const AHead: string; out AJobs: TStringArray;
      out AError: string): boolean;
  protected
    function Ask(out ALogs: TGittanCheckLogs; out AHead, AError: string): boolean; override;
  public
    constructor Create(const AExe, ARoot, ARepo: string; ANumber: integer);
  end;

  { gh run rerun --failed for each run. }
  TGitHubRerunJob = class(TGittanRerunJob)
  private
    FExe: string;
  protected
    function Ask(out AError: string): boolean; override;
  public
    constructor Create(const AExe, ARoot, ARepo: string; const ARuns: TStringArray);
  end;

  { gh api graphql with ReviewedQuery. }
  TGitHubReviewedJob = class(TGittanReviewedJob)
  private
    FExe: string;
    function OnlyReplies(const AId, AAfter: string; out AOnly: boolean;
      out AError: string): boolean;
  protected
    function Ask(out AReviewed, AHead, AError: string): boolean; override;
  public
    constructor Create(const AExe, ARoot, ARepo: string; ANumber: integer);
  end;

  { gh api graphql with ReviewThreadsQuery, a page of 100 threads at a
    time, at most twenty pages. }
  TGitHubReviewJob = class(TGittanReviewJob)
  private
    FExe: string;
  protected
    function Ask(out AError: string): boolean; override;
  public
    constructor Create(const AExe, ARoot, ARepoPath: string; ANumber: integer);
  end;

  { gh api graphql with ForgeQuery. }
  TGitHubAccountJob = class(TGittanForgeJob)
  private
    FExe: string;
  protected
    function Ask(out ALogin: string; out AMine, AReview: TGittanForgePulls;
      out AError: string): boolean; override;
  public
    constructor Create(const AExe, AForgeName, ARoot: string);
  end;

constructor TGitHubPullJob.Create(const AExe, ARoot, ABranch, ALogin: string);
begin
  inherited Create(ARoot, ABranch, ALogin);
  FExe := AExe;
end;

function TGitHubPullJob.AskBranchPull(out APull: TGittanPullRequest): boolean;
var
  Output, Err: string;
begin
  APull := Default(TGittanPullRequest);
  { No selector: gh takes the branch checked out in Root and knows where
    it is pushed, which a name alone would not say for a fork. }
  Result := RunGh(FExe, Root, ['pr', 'view', '--json', PullRequestFields], Output, Err, @Cancelled) and
    ParsePullRequest(Output, APull);
end;

function TGitHubPullJob.AskOpenPulls(out APulls: TGittanPullRequests;
  out AError: string): boolean;
var
  Output: string;
begin
  APulls := nil;
  { 200, gh asking a page at a time: with 50 a busy repository's list
    lost the rest unsaid, and a branch with a pull request past them was
    offered a second one. }
  Result := RunGh(FExe, Root, ['pr', 'list', '--state', 'open', '--limit', '200', '--json',
    PullRequestFields], Output, AError, @Cancelled);
  if not Result then
    Exit;
  AError := '';
  Result := ParsePullRequests(Output, APulls);
  if not Result then
    AError := 'Could not read the pull requests gh listed.';
end;

{ GitHub's own search knows who gh is logged in as and the teams they
  are on. }
function TGitHubPullJob.AskReviewPulls(out APulls: TGittanPullRequests): boolean;
var
  Output, Err: string;
begin
  APulls := nil;
  Result := RunGh(FExe, Root, ['pr', 'list', '--state', 'open', '--limit', '50', '--search',
    'review-requested:@me', '--json', PullRequestFields], Output, Err, @Cancelled) and
    ParsePullRequests(Output, APulls);
end;

function TGitHubPullJob.AskLogin(out ALogin: string): boolean;
var
  Output, Err: string;
begin
  Result := RunGh(FExe, Root, ['api', 'user', '--jq', '.login'], Output, Err, @Cancelled);
  ALogin := '';
  if Result then
    ALogin := Trim(Output);
  Result := ALogin <> '';
end;

constructor TGitHubReviewJob.Create(const AExe, ARoot, ARepoPath: string; ANumber: integer);
begin
  inherited Create(ARoot, ARepoPath, ANumber);
  FExe := AExe;
end;

function TGitHubReviewJob.Ask(out AError: string): boolean;
var
  Owner, RepoName, Output, Cursor, Head: string;
  HasNext: boolean;
  Pages, p: integer;
begin
  AError := '';
  Result := True;
  p := Pos('/', RepoPath);
  Owner := Copy(RepoPath, 1, p - 1);
  RepoName := Copy(RepoPath, p + 1, MaxInt);
  Cursor := '';
  Pages := 0;
  repeat
    { -f passes the names as strings even when they look like numbers;
      -F types the number. }
    if Cursor = '' then
      HasNext := RunGh(FExe, Root, ['api', 'graphql', '-f', 'owner=' + Owner,
        '-f', 'name=' + RepoName, '-F', 'number=' + IntToStr(Number),
        '-f', 'query=' + ReviewThreadsQuery], Output, AError, @Cancelled)
    else
      HasNext := RunGh(FExe, Root, ['api', 'graphql', '-f', 'owner=' + Owner,
        '-f', 'name=' + RepoName, '-F', 'number=' + IntToStr(Number),
        '-f', 'after=' + Cursor, '-f', 'query=' + ReviewThreadsQuery], Output, AError, @Cancelled);
    if Terminated then
      Exit;
    if not HasNext then
      Exit(False);
    if not ParseReviewThreads(Output, FThreads, Head, HasNext, Cursor, FCut) then
    begin
      AError := 'Could not read the review comments gh fetched.';
      Exit(False);
    end;
    if Pages = 0 then
    begin
      FHeadOid := Head;
      ParsePullNotes(Output, FNotes);
    end;
    Inc(Pages);
  until not HasNext or (Pages >= 20);
  { 2000 threads read and more there. }
  if HasNext then
    FCut := True;
end;

constructor TGitHubAccountJob.Create(const AExe, AForgeName, ARoot: string);
begin
  inherited Create(AForgeName, ARoot);
  FExe := AExe;
end;

function TGitHubAccountJob.Ask(out ALogin: string; out AMine, AReview: TGittanForgePulls;
  out AError: string): boolean;
var
  Output, Url: string;
  MineMore, ReviewMore: integer;
begin
  ALogin := '';
  AMine := nil;
  AReview := nil;
  { Any folder does; gh needs none in particular for it. }
  Result := RunGh(FExe, Root, ['api', 'graphql', '-f', 'query=' + ForgeQuery], Output, AError, @Cancelled)
    and ParseForgeAnswer(Output, ALogin, Url, AMine, AReview, AError);
  AvatarUrl := Url;
  if Result and ParseForgeLeft(Output, MineMore, ReviewMore) then
    SetLeft(MineMore, ReviewMore);
end;

{ ---------------------------------------------------------------------------
  The forge
  --------------------------------------------------------------------------- }

var
  { The hosts of gh's hosts.yml as last read, with the file's path and
    text then, so it is parsed again only when it has changed:
    ForgeClassFor asks for every remote of every repository. The file
    is read only when its size or time changed, or when it was written
    in the second it was last read, as its time counts whole seconds
    and an account switched then would be missed; the text read is
    compared, so an unchanged file is not parsed again. Main thread
    only. }
  LoggedHosts: TStringArray;
  LoggedAccounts: TGittanForgeAccounts;
  LoggedHostsPath: string;
  LoggedHostsText: RawByteString;
  LoggedHostsRead: boolean;
  LoggedHostsStamp: TDateTime;
  LoggedHostsSize: int64;
  LoggedHostsAt: TDateTime;

{ The hosts gh is logged in to, the file parsed again when it changed
  (none when it is not there, and none logged in). }
function GhLoggedHosts: TStringArray;
var
  Path: string;
  Text: RawByteString;
  Info: TSearchRec;
  Stamp: TDateTime;
  Size: int64;
begin
  Path := IncludeTrailingPathDelimiter(GhConfigDir) + 'hosts.yml';
  Stamp := 0;
  Size := -1;
  if StatExact(Path, Info) then
  begin
    Stamp := Info.TimeStamp;
    Size := Info.Size;
    FindClose(Info);
  end;
  { Unchanged, and read in a later second than it was written. }
  if LoggedHostsRead and (Path = LoggedHostsPath) and (Stamp = LoggedHostsStamp) and
    (Size = LoggedHostsSize) and (LoggedHostsAt >= Stamp + 2 / SecsPerDay) then
    Exit(LoggedHosts);
  Text := '';
  if Size >= 0 then
    try
      Text := ReadFileBytes(Path);
    except
      { Read again on the next call; what was read last stands. }
      Exit(LoggedHosts);
    end;
  LoggedHostsStamp := Stamp;
  LoggedHostsSize := Size;
  LoggedHostsAt := Now;
  if not LoggedHostsRead or (Text <> LoggedHostsText) or (Path <> LoggedHostsPath) then
  begin
    LoggedHostsRead := True;
    LoggedHostsText := Text;
    LoggedHostsPath := Path;
    LoggedHosts := GhHosts(Text);
    LoggedAccounts := GhAccounts(Text);
  end;
  Result := LoggedHosts;
end;

class function TGittanGitHubForge.HostsRemote(const AHost: string): boolean;
var
  Host, Token, Enterprise: string;
begin
  Result := (AHost = 'github.com') or (AHost = 'www.github.com') or
    (AHost = 'ssh.github.com');
  if Result then
    Exit;
  for Host in GhLoggedHosts do
    if Host = AHost then
      Exit(True);
  { An Enterprise host gh is given a token for in its environment. }
  Token := EnvironmentVariable('GH_TOKEN');
  if Token = '' then
    Token := EnvironmentVariable('GITHUB_TOKEN');
  Enterprise := EnvironmentVariable('GH_ENTERPRISE_TOKEN');
  if Enterprise = '' then
    Enterprise := EnvironmentVariable('GITHUB_ENTERPRISE_TOKEN');
  Host := GhEnvHost(EnvironmentVariable('GH_HOST'), Token, Enterprise);
  Result := (Host <> '') and (Host = AHost);
end;

class function TGittanGitHubForge.Accounts: TGittanForgeAccounts;
begin
  GhLoggedHosts;
  Result := Copy(LoggedAccounts);
end;

class function TGittanGitHubForge.CliEnv: TStringArray;
begin
  Result := ['GH_PROMPT_DISABLED=1', 'GH_NO_UPDATE_NOTIFIER=1'];
end;

class function TGittanGitHubForge.CliAllows(const AArgs: array of string;
  out AReason: string): boolean;
const
  { The commands an extension may run, each with the subcommands it may
    not ('' for none); a command not listed is refused. pr create may
    push the local branch and repo rename rewrites the clone's remote;
    release verify-asset and issue artifact create read a local file
    they are given (the artifact group is refused whole). }
  Allowed: array[0..10, 0..1] of string = (
    ('api', ''),
    ('pr', ' checkout create '),
    ('issue', ' artifact '),
    ('repo', ' clone create sync set-default deploy-key rename '),
    ('run', ' download '),
    ('workflow', ''),
    ('release', ' create upload download verify-asset '),
    ('search', ''),
    ('label', ''),
    ('status', ''),
    ('cache', ''));
  { Flags that read or write a local file, work in a local clone or
    start another program, in any command (issue and pr create's
    --recover reads the file it names). }
  Refused: array[0..17] of string = ('--input', '--body-file', '--notes-file',
    '--output', '--dir', '--clobber', '--clone', '--remote', '--checkout', '--web',
    '--editor', '--template-file', '--env-file', '--show-token', '--exec',
    '--attach', '--worktree', '--recover');
  { Flags refused in one subcommand alone, short and long: pr merge's and
    pr close's -d delete the local branch too (-d is --draft elsewhere),
    issue develop's -c checks the branch out, repo read-file's -o writes
    a file. }
  SubRefused: array[0..3, 0..3] of string = (
    ('pr', 'merge', 'd', '--delete-branch'),
    ('pr', 'close', 'd', '--delete-branch'),
    ('issue', 'develop', 'c', '--checkout'),
    ('repo', 'read-file', 'o', '--output'));
  { Short flags that take a value in every command that has one, so the
    rest of a run of short flags after one is its value (-q.name,
    -tDeploy) and no flag; api's and workflow run's -f and -H do too. }
  ValueLetters = ['A', 'B', 'D', 'L', 'O', 'R', 'S', 'T', 'X', 'b', 'g', 'j',
    'k', 'o', 'q', 't'];

var
  Cmd, Sub, A, Flag, Value: string;
  i, c, k: integer;
  Known, Typed, HasSubs: boolean;

  function SubRefuses(const AFlag: string; AShort: boolean): boolean;
  var
    n: integer;
  begin
    Result := False;
    for n := 0 to High(SubRefused) do
      if (SubRefused[n, 0] = Cmd) and (SubRefused[n, 1] = Sub) and
        (AShort and (SubRefused[n, 2] = AFlag) or
        not AShort and (SubRefused[n, 3] = AFlag)) then
        Exit(True);
  end;

  { A typed field (api's and workflow run's -F, --field) whose
    "key=@file" reads a file. }
  function ReadsFile(const AValue: string): boolean;
  begin
    Result := Pos('=@', AValue) > 0;
    if Result then
      AReason := 'gh ' + Cmd + ' reads no file for an extension';
  end;

begin
  Result := False;
  AReason := '';
  if Length(AArgs) = 0 then
  begin
    AReason := 'gh needs a command';
    Exit;
  end;
  { A NUL ends the C string the argument is passed as, so gh would get
    less than what is checked here: "--body-file"#0 passes as a flag
    of no meaning and arrives as --body-file. }
  for A in AArgs do
    if Pos(#0, A) > 0 then
    begin
      AReason := 'gh takes no argument with a NUL character';
      Exit;
    end;
  Cmd := AArgs[0];
  Known := False;
  for c := 0 to High(Allowed) do
    if Allowed[c, 0] = Cmd then
    begin
      Known := True;
      Break;
    end;
  if not Known then
  begin
    AReason := 'gh ' + Cmd + ' is not open to extensions';
    Exit;
  end;
  { The subcommand is the first argument that is no flag: gh takes
    --repo (-R) before it too, so pr --repo o/r checkout 12 is a
    checkout. Any other flag there is refused rather than guessed at,
    since gh would take the word after it for its value. }
  Sub := '';
  HasSubs := (Cmd <> 'api') and (Cmd <> 'status');
  if HasSubs then
  begin
    i := 1;
    while i <= High(AArgs) do
    begin
      A := AArgs[i];
      if (A = '-R') or (A = '--repo') then
        Inc(i, 2)
      else if (Pos('--repo=', A) = 1) or (Pos('-R', A) = 1) then
        Inc(i)
      else if (A <> '') and (A[1] = '-') then
      begin
        AReason := 'gh ' + Cmd + ' takes no ' + A +
          ' before its subcommand from an extension';
        Exit;
      end
      else
      begin
        Sub := A;
        Break;
      end;
    end;
    { gh's other names for a subcommand (pr new, pr co, release new,
      run ls) are that subcommand here. }
    if Sub = 'new' then
      Sub := 'create'
    else if Sub = 'co' then
      Sub := 'checkout'
    else if Sub = 'ls' then
      Sub := 'list';
    if (Sub <> '') and (Pos(' ' + Sub + ' ', Allowed[c, 1]) > 0) then
    begin
      AReason := 'gh ' + Cmd + ' ' + Sub + ' is not open to extensions';
      Exit;
    end;
  end;
  { -F is api's and workflow run's typed field and the short --body-file
    elsewhere. }
  Typed := (Cmd = 'api') or (Cmd = 'workflow');
  for i := 1 to High(AArgs) do
  begin
    A := AArgs[i];
    if A = '--' then
      Break;
    if (Length(A) < 2) or (A[1] <> '-') then
      Continue;
    if A[2] = '-' then
    begin
      Flag := A;
      Value := '';
      if Pos('=', Flag) > 0 then
      begin
        Value := Copy(Flag, Pos('=', Flag) + 1, MaxInt);
        Flag := Copy(Flag, 1, Pos('=', Flag) - 1);
      end
      else if i < High(AArgs) then
        Value := AArgs[i + 1];
      for c := 0 to High(Refused) do
        if Flag = Refused[c] then
        begin
          AReason := 'gh ' + Flag + ' is not open to extensions';
          Exit;
        end;
      if SubRefuses(Flag, False) then
      begin
        AReason := 'gh ' + Cmd + ' ' + Sub + ' ' + Flag +
          ' is not open to extensions';
        Exit;
      end;
      if Typed and (Flag = '--field') and ReadsFile(Value) then
        Exit;
      Continue;
    end;
    { One short flag or several run together (-iF, -wF), any of which may
      be one refused: -O, -D, -e and -w are --output, --dir, --editor and
      --web (-w is --workflow in run list), -F --body-file outside api and
      workflow. The value of the last one may follow it, after an = or
      not (-Fkey=@file, -iO=file). }
    k := 2;
    while k <= Length(A) do
    begin
      if (A[k] in ['O', 'D', 'e']) or (A[k] = 'F') and not Typed or
        (A[k] = 'w') and not ((Cmd = 'run') and (Sub = 'list')) or
        SubRefuses(A[k], True) then
      begin
        AReason := 'gh -' + A[k] + ' is not open to extensions';
        Exit;
      end;
      if A[k] = 'F' then
      begin
        Value := Copy(A, k + 1, MaxInt);
        if Value = '' then
        begin
          if i < High(AArgs) then
            Value := AArgs[i + 1];
        end
        else if Value[1] = '=' then
          Delete(Value, 1, 1);
        if ReadsFile(Value) then
          Exit;
        Break;
      end;
      if (A[k] in ValueLetters) or Typed and (A[k] in ['f', 'H']) or (k < Length(A)) and (A[k + 1] = '=') then
        Break;
      Inc(k);
    end;
  end;
  Result := True;
end;

class function TGittanGitHubForge.LoginArgs: string;
begin
  Result := 'auth login';
end;

class function TGittanGitHubForge.NeedsLogin(const AError: string): boolean;
begin
  Result := Pos('gh auth login', AError) > 0;
end;

class function TGittanGitHubForge.AccountsNote: string;

  function FirstSet(const AA, AB: string): string;
  begin
    if EnvironmentVariable(AA) <> '' then
      Result := AA
    else if EnvironmentVariable(AB) <> '' then
      Result := AB
    else
      Result := '';
  end;

var
  Token, Enterprise: string;
begin
  Result := '';
  Token := FirstSet('GH_TOKEN', 'GITHUB_TOKEN');
  Enterprise := FirstSet('GH_ENTERPRISE_TOKEN', 'GITHUB_ENTERPRISE_TOKEN');
  if Token <> '' then
    Result := Token + ' is set in Gittan''s environment, so gh uses that token ' +
      'on github.com and ghe.com whichever account is picked here.';
  if Enterprise <> '' then
  begin
    if Result <> '' then
      Result := Result + ' ';
    Result := Result + Enterprise + ' is set in Gittan''s environment, so gh uses ' +
      'that token on Enterprise Server hosts whichever account is picked here.';
  end;
end;

function TGittanGitHubForge.SwitchAccount(const AHost, ALogin: string;
  out AError: string): boolean;
var
  Output: string;
begin
  AError := '';
  Result := (Cli <> '') and RunGh(Cli, GetUserDir,
    ['auth', 'switch', '--hostname', AHost, '--user', ALogin], Output, AError);
  { gh marks its failure with an X, a cross on a terminal. }
  AError := Trim(AError);
  if AError.StartsWith('X ') then
    AError := Trim(Copy(AError, 3, MaxInt));
  if not Result and (AError = '') then
    AError := 'gh could not switch to ' + ALogin + ' on ' + AHost + '.';
end;

class function TGittanGitHubForge.Name: string;
begin
  Result := 'GitHub';
end;

class function TGittanGitHubForge.CliName: string;
begin
  Result := 'gh';
end;

{ gh --version prints "gh version 2.62.0 (2024-11-14)" and a link. }
function TGittanGitHubForge.Version(out AVersion: string): boolean;
var
  Output, Err: string;
  i: integer;
begin
  AVersion := '';
  Result := (Cli <> '') and RunGh(Cli, GetUserDir, ['--version'], Output, Err);
  if not Result then
    Exit;
  AVersion := Trim(Output);
  i := Pos(#10, AVersion);
  if i > 0 then
    AVersion := Trim(Copy(AVersion, 1, i - 1));
  if Pos('gh version ', AVersion) = 1 then
    Delete(AVersion, 1, Length('gh version '));
  i := Pos(' ', AVersion);
  if i > 0 then
    AVersion := Copy(AVersion, 1, i - 1);
end;

function GitHubPullActionArgs(const ARepo: string; ANumber: integer;
  AAction: TGittanPullAction; const AText: string): TStringArray;
begin
  case AAction of
    plApprove: Result := ['pr', 'review', IntToStr(ANumber), '--repo', ARepo, '--approve'];
    plRequestChanges: Result := ['pr', 'review', IntToStr(ANumber), '--repo', ARepo,
      '--request-changes'];
    plComment: Result := ['pr', 'review', IntToStr(ANumber), '--repo', ARepo, '--comment'];
    plMerge: Result := ['pr', 'merge', IntToStr(ANumber), '--repo', ARepo, '--merge'];
    plSquash: Result := ['pr', 'merge', IntToStr(ANumber), '--repo', ARepo, '--squash'];
    plRebaseMerge: Result := ['pr', 'merge', IntToStr(ANumber), '--repo', ARepo, '--rebase'];
    else
      Result := ['pr', 'ready', IntToStr(ANumber), '--repo', ARepo];
  end;
  if PullActionIsReview(AAction) and (Trim(AText) <> '') then
    Result := Concat(Result, ['--body', AText]);
end;

constructor TGitHubPullActionJob.Create(const AExe, ARoot, ARepo: string; ANumber: integer;
  AAction: TGittanPullAction; const AText: string);
begin
  inherited Create(ARoot, ARepo, ANumber, AAction, AText);
  FExe := AExe;
end;

function TGitHubPullActionJob.Ask(out AError: string): boolean;
var
  Output: string;
begin
  AError := '';
  Result := RunGh(FExe, Root, GitHubPullActionArgs(Repo, Number, Action, Text), Output, AError);
  AError := Trim(AError);
  if AError.StartsWith('X ') then
    AError := Trim(Copy(AError, 3, MaxInt));
  if not Result and (AError = '') then
    AError := 'gh could not do it.';
end;

class function TGittanGitHubForge.HasPullActions: boolean;
begin
  Result := True;
end;

function TGittanGitHubForge.ActionJob(const ARoot, ARepo: string; ANumber: integer;
  AAction: TGittanPullAction; const AText: string): TGittanPullActionJob;
begin
  Result := TGitHubPullActionJob.Create(Cli, ARoot, ARepo, ANumber, AAction, AText);
end;

function IsForkPull(const ANew: TGittanNewPull): boolean;
begin
  Result := (Pos('/', ANew.HeadRepo) > 1) and
    not SameText(ANew.HeadRepo, RemoteRepoPath(ANew.RepoUrl));
end;

{ "owner" of "owner/name". }
function RepoOwner(const ARepo: string): string;
begin
  Result := Copy(ARepo, 1, Pos('/', ARepo) - 1);
end;

function GitHubOrgPullArgs(const ANew: TGittanNewPull): TStringArray;
var
  Base: string;
begin
  Base := RemoteRepoPath(ANew.RepoUrl);
  Result := ApiArgs(RemoteHost(ANew.RepoUrl), ['--method', 'POST', 'repos/' + Base + '/pulls',
    '-f', 'title=' + ANew.Title, '-f', 'base=' + ANew.BaseBranch,
    '-f', 'head=' + RepoOwner(ANew.HeadRepo) + ':' + ANew.HeadBranch, '-F', 'body=@-',
    '--jq', '.html_url']);
  { With both in one organization the owner does not tell them apart. }
  if SameText(RepoOwner(ANew.HeadRepo), RepoOwner(Base)) then
    Result := Concat(Result, ['-f', 'head_repo=' +
      Copy(ANew.HeadRepo, Pos('/', ANew.HeadRepo) + 1, MaxInt)]);
  if ANew.IsDraft then
    Result := Concat(Result, ['-F', 'draft=true']);
end;

function GitHubNewPullArgs(const ANew: TGittanNewPull): TStringArray;
var
  Base, Head: string;
begin
  Base := RemoteRepoPath(ANew.RepoUrl);
  Head := ANew.HeadBranch;
  if IsForkPull(ANew) then
    Head := RepoOwner(ANew.HeadRepo) + ':' + Head;
  Result := ['pr', 'create', '--repo=' + RemoteHost(ANew.RepoUrl) + '/' + Base,
    '--base=' + ANew.BaseBranch, '--head=' + Head, '--title=' + ANew.Title,
    '--body-file=-'];
  if ANew.IsDraft then
    Result := Concat(Result, ['--draft']);
end;

function GitHubPullOfOutput(const AOutput: string; out ANumber: integer;
  out AUrl: string): boolean;
var
  Line, Text: string;
  p: integer;
begin
  ANumber := 0;
  AUrl := '';
  for Line in AOutput.Split([#10]) do
  begin
    Text := Trim(Line);
    p := Text.LastIndexOf('/pull/');
    if (p > 0) and Text.StartsWith('http') and
      (StrToIntDef(Copy(Text, p + 7, MaxInt), 0) > 0) then
    begin
      ANumber := StrToInt(Copy(Text, p + 7, MaxInt));
      AUrl := Text;
    end;
  end;
  Result := ANumber > 0;
end;

constructor TGitHubNewPullJob.Create(const AExe, ARoot: string; const ANew: TGittanNewPull);
begin
  inherited Create(ARoot, ANew);
  FExe := AExe;
end;

function TGitHubNewPullJob.Ask(out ANumber: integer; out AUrl, AError: string): boolean;
var
  Output: string;
  Args: TStringArray;
begin
  Args := GitHubNewPullArgs(New);
  { Without an answer it is gh's to say no to an organization. }
  if IsForkPull(New) and RunGh(FExe, Root, ApiArgs(RemoteHost(New.RepoUrl),
    ['users/' + RepoOwner(New.HeadRepo), '--jq', '.type']), Output, AError) and
    (Trim(Output) = 'Organization') then
    Args := GitHubOrgPullArgs(New);
  Result := RunCli(FExe, Root, Args, TGittanGitHubForge.CliEnv, Output, AError, New.Body);
  GitHubPullOfOutput(Output, ANumber, AUrl);
  AError := Trim(AError);
  if not Result and (AError = '') then
    AError := 'gh could not do it.';
end;

class function TGittanGitHubForge.CanOpenPulls: boolean;
begin
  Result := True;
end;

class function TGittanGitHubForge.PullTemplates: TStringArray;
begin
  Result := ['.github/pull_request_template.md', '.github/pull_request_template.txt',
    '.github/pull_request_template', 'pull_request_template.md',
    'pull_request_template.txt', 'pull_request_template', 'docs/pull_request_template.md',
    'docs/pull_request_template.txt', 'docs/pull_request_template'];
end;

function TGittanGitHubForge.PullRepoUrl(const ARoot: string; out AUrl, AError: string): boolean;
begin
  Result := RunGh(Cli, ARoot, ['browse', '--no-browser'], AUrl, AError);
  AUrl := Trim(AUrl);
  Result := Result and (RemoteRepoPath(AUrl) <> '');
end;

function TGittanGitHubForge.NewPullJob(const ARoot: string;
  const ANew: TGittanNewPull): TGittanNewPullJob;
begin
  Result := TGitHubNewPullJob.Create(Cli, ARoot, ANew);
end;

{ ---------------------------------------------------------------------------
  The checks that fail, and what was reviewed
  --------------------------------------------------------------------------- }

function GitHubJobOfUrl(const AUrl, ARepo: string; out ARun, AJob: string): boolean;
var
  Host, Path, Rest: string;

  { The number after AMark, which Rest begins with; both are taken off
    it. }
  function NumberAfter(const AMark: string): string;
  var
    p: integer;
  begin
    if not SameText(Copy(Rest, 1, Length(AMark)), AMark) then
      Exit('');
    p := Length(AMark) + 1;
    while (p <= Length(Rest)) and (Rest[p] in ['0'..'9']) do
      Inc(p);
    Result := Copy(Rest, Length(AMark) + 1, p - Length(AMark) - 1);
    Delete(Rest, 1, p - 1);
  end;

begin
  ARun := '';
  AJob := '';
  SplitHosted(ARepo, Host, Path);
  if (Path = '') or (Host <> '') and not SameText(RemoteHost(AUrl), Host) then
    Exit(False);
  Rest := RemoteRepoPath(AUrl);
  ARun := NumberAfter(Path + '/actions/runs/');
  if ARun <> '' then
    AJob := NumberAfter('/job/');
  Result := AJob <> '';
  if not Result then
    ARun := '';
end;

function ParseFailedChecks(const AJson, ARepo: string; out ALogs: TGittanCheckLogs;
  out AHead: string): boolean;
var
  Data, Checks: TJSONData;
  Check: TJSONObject;
  i, n: integer;
begin
  ALogs := nil;
  AHead := '';
  Result := False;
  Data := nil;
  try
    try
      Data := GetJSON(AJson);
    except
      on E: Exception do
        Exit;
    end;
    Checks := Dig(Data, ['statusCheckRollup']);
    if (Checks = nil) or (Checks.JSONType <> jtArray) then
      Exit;
    Result := True;
    AHead := StrOf(TJSONObject(Data), 'headRefOid');
    for i := 0 to Checks.Count - 1 do
    begin
      if Checks.Items[i].JSONType <> jtObject then
        Continue;
      Check := TJSONObject(Checks.Items[i]);
      if CheckStateOf(Check) <> chkFailed then
        Continue;
      n := Length(ALogs);
      SetLength(ALogs, n + 1);
      ALogs[n] := Default(TGittanCheckLog);
      ALogs[n].Name := CheckNameOf(Check);
      ALogs[n].Url := StrOf(Check, 'detailsUrl');
      if ALogs[n].Url = '' then
        ALogs[n].Url := StrOf(Check, 'targetUrl');
      GitHubJobOfUrl(ALogs[n].Url, ARepo, ALogs[n].Run, ALogs[n].Job);
    end;
  finally
    Data.Free;
  end;
end;

procedure KeepCheckJobs(var ALogs: TGittanCheckLogs; const AJobs: TStringArray);
var
  i, k: integer;
  Known: boolean;
begin
  for i := 0 to High(ALogs) do
  begin
    Known := False;
    for k := 0 to High(AJobs) do
      Known := Known or (AJobs[k] = ALogs[i].Run + '/' + ALogs[i].Job);
    if not Known then
    begin
      ALogs[i].Run := '';
      ALogs[i].Job := '';
    end;
  end;
end;

procedure DropCheckJobs(var ALogs: TGittanCheckLogs; const AWhy: string);
var
  i: integer;
begin
  for i := 0 to High(ALogs) do
    if ALogs[i].Job <> '' then
    begin
      ALogs[i].Run := '';
      ALogs[i].Job := '';
      ALogs[i].Error := AWhy;
    end;
end;

{ Whether one of ANodes, the comments of a review, starts a thread. }
function StartsThread(ANodes: TJSONData): boolean;
var
  i: integer;
begin
  Result := False;
  if (ANodes <> nil) and (ANodes.JSONType = jtArray) then
    for i := 0 to ANodes.Count - 1 do
      if (ANodes.Items[i].JSONType = jtObject) and
        (NestedString(TJSONObject(ANodes.Items[i]), 'replyTo', 'id') = '') then
        Exit(True);
end;

{ The cursor at ACursor of AConnection's pageInfo, '' unless AMore is true
  there. }
function PageCursor(AConnection: TJSONData; const AMore, ACursor: string): string;
var
  Info: TJSONData;
begin
  Result := '';
  Info := Dig(AConnection, ['pageInfo']);
  if (Info <> nil) and (Info.JSONType = jtObject) and
    TJSONObject(Info).Get(AMore, False) then
    Result := StrOf(TJSONObject(Info), ACursor);
end;

function ParseCheckJobs(const AJson: string; var AJobs: TStringArray;
  out AAfter: string): boolean;
var
  Data, Contexts, Nodes, Job, Run: TJSONData;
  i: integer;
begin
  AAfter := '';
  Result := False;
  Data := nil;
  try
    try
      Data := GetJSON(AJson);
    except
      on E: Exception do
        Exit;
    end;
    Contexts := Dig(Data, ['data', 'repository', 'object', 'statusCheckRollup', 'contexts']);
    Nodes := Dig(Contexts, ['nodes']);
    if (Nodes = nil) or (Nodes.JSONType <> jtArray) then
      Exit;
    Result := True;
    for i := 0 to Nodes.Count - 1 do
    begin
      Job := Dig(Nodes.Items[i], ['databaseId']);
      Run := Dig(Nodes.Items[i], ['checkSuite', 'workflowRun', 'databaseId']);
      if (Job <> nil) and (Run <> nil) and (Job.JSONType = jtNumber) and
        (Run.JSONType = jtNumber) then
        AJobs := Concat(AJobs, [Run.AsString + '/' + Job.AsString]);
    end;
    AAfter := PageCursor(Contexts, 'hasNextPage', 'endCursor');
  finally
    Data.Free;
  end;
end;

function ParseReviewed(const AJson: string; const ASkip: array of string;
  out APage: TGittanReviewedPage): boolean;
var
  Data, Pull, Nodes, Comments: TJSONData;
  Review: TJSONObject;
  Login, After: string;
  Order: array of integer;
  i, k, n: integer;
  Is_: boolean;

  function Skipped(const AId: string): boolean;
  var
    Id: string;
  begin
    for Id in ASkip do
      if (Id <> '') and (Id = AId) then
        Exit(True);
    Result := False;
  end;

begin
  APage := Default(TGittanReviewedPage);
  Result := False;
  Data := nil;
  try
    try
      Data := GetJSON(AJson);
    except
      on E: Exception do
        Exit;
    end;
    Pull := Dig(Data, ['data', 'viewer']);
    if (Pull = nil) or (Pull.JSONType <> jtObject) then
      Exit;
    Login := StrOf(TJSONObject(Pull), 'login');
    Pull := Dig(Data, ['data', 'repository', 'pullRequest']);
    if (Pull = nil) or (Pull.JSONType <> jtObject) then
      Exit;
    APage.Head := StrOf(TJSONObject(Pull), 'headRefOid');
    Result := (Login <> '') and (APage.Head <> '');
    Nodes := Dig(Pull, ['timelineItems', 'nodes']);
    if (Nodes <> nil) and (Nodes.JSONType = jtArray) and (Nodes.Count > 0) and
      (Nodes.Items[Nodes.Count - 1].JSONType = jtObject) then
      APage.BaseMovedAt := StrOf(TJSONObject(Nodes.Items[Nodes.Count - 1]), 'createdAt');
    Nodes := Dig(Pull, ['reviews', 'nodes']);
    if not Result or (Nodes = nil) or (Nodes.JSONType <> jtArray) then
      Exit;
    APage.Before := PageCursor(Dig(Pull, ['reviews']), 'hasPreviousPage', 'startCursor');
    { The one sent last first: GitHub does not say what order it gives
      them in, and one begun before another may be sent after it. }
    Order := nil;
    for i := Nodes.Count - 1 downto 0 do
      if Nodes.Items[i].JSONType = jtObject then
      begin
        k := Length(Order);
        while (k > 0) and (StrOf(TJSONObject(Nodes.Items[Order[k - 1]]), 'submittedAt') <
          StrOf(TJSONObject(Nodes.Items[i]), 'submittedAt')) do
          Dec(k);
        Insert(i, Order, k);
      end;
    for n := 0 to High(Order) do
    begin
      Review := TJSONObject(Nodes.Items[Order[n]]);
      if not SameText(NestedString(Review, 'author', 'login'), Login) or
        (StrOf(Review, 'state') = 'PENDING') or
        (NestedString(Review, 'commit', 'oid') = '') or Skipped(StrOf(Review, 'id')) then
        Continue;
      { Words, a verdict or a comment that starts a thread. }
      Is_ := (StrOf(Review, 'state') <> 'COMMENTED') or (Trim(StrOf(Review, 'body')) <> '');
      if not Is_ then
      begin
        Comments := Dig(Review, ['comments', 'nodes']);
        Is_ := (Comments = nil) or (Comments.JSONType <> jtArray) or (Comments.Count = 0) or
          StartsThread(Comments);
      end;
      if Is_ then
      begin
        APage.Reviewed := NestedString(Review, 'commit', 'oid');
        APage.ReviewedAt := StrOf(Review, 'submittedAt');
        Exit;
      end;
      After := PageCursor(Dig(Review, ['comments']), 'hasNextPage', 'endCursor');
      if (After <> '') and (APage.Unsure = '') then
      begin
        APage.Unsure := StrOf(Review, 'id');
        APage.UnsureOid := NestedString(Review, 'commit', 'oid');
        APage.UnsureAt := StrOf(Review, 'submittedAt');
        APage.UnsureAfter := After;
      end;
    end;
  finally
    Data.Free;
  end;
end;

function ParseReviewComments(const AJson: string; out AStarts: boolean;
  out AAfter: string): boolean;
var
  Data, Comments: TJSONData;
begin
  AStarts := False;
  AAfter := '';
  Result := False;
  Data := nil;
  try
    try
      Data := GetJSON(AJson);
    except
      on E: Exception do
        Exit;
    end;
    Comments := Dig(Data, ['data', 'node', 'comments']);
    Result := (Comments <> nil) and (Comments.JSONType = jtObject);
    if not Result then
      Exit;
    AStarts := StartsThread(Dig(Comments, ['nodes']));
    AAfter := PageCursor(Comments, 'hasNextPage', 'endCursor');
  finally
    Data.Free;
  end;
end;

constructor TGitHubChecksJob.Create(const AExe, ARoot, ARepo: string; ANumber: integer);
begin
  inherited Create(ARoot, ARepo, ANumber);
  FExe := AExe;
end;

{ gh reads a failed step's log once the whole run has ended; a job that
  has failed while others of its run still go has its log at the API,
  where a newer gh wants to be told that escape sequences are fine. }
procedure TGitHubChecksJob.ReadLog(var ACheck: TGittanCheckLog);
var
  Output, Err, Host, Path: string;
  Got: boolean;
begin
  Got := RunGh(FExe, Root, ['run', 'view', '--repo', Repo, '--job', ACheck.Job,
    '--log-failed'], Output, Err, @Cancelled) and (Trim(Output) <> '');
  if not Got and not Terminated then
  begin
    SplitHosted(Repo, Host, Path);
    Path := 'repos/' + Path + '/actions/jobs/' + ACheck.Job + '/logs';
    Got := RunGh(FExe, Root, ApiArgs(Host, [Path, '--allow-escape-sequences']), Output, Err, @Cancelled);
    if not Got and (Pos('unknown flag', Err) > 0) and not Terminated then
      Got := RunGh(FExe, Root, ApiArgs(Host, [Path]), Output, Err, @Cancelled);
    Got := Got and (Trim(Output) <> '');
  end;
  if Got then
    ACheck.Log := CleanCheckLog(Output)
  else
  begin
    ACheck.Error := Trim(Err);
    if ACheck.Error = '' then
      ACheck.Error := 'gh gave no log for it.';
  end;
end;

{ The jobs that ran for the commit AHead, as GitHub knows them. }
function TGitHubChecksJob.CheckJobs(const AHead: string; out AJobs: TStringArray;
  out AError: string): boolean;
var
  Host, Path, Output, After, Next: string;
  Args: TStringArray;
  p: integer;
begin
  AJobs := nil;
  AError := '';
  SplitHosted(Repo, Host, Path);
  p := Pos('/', Path);
  After := '';
  repeat
    Args := ApiArgs(Host, ['graphql', '-f', 'owner=' + Copy(Path, 1, p - 1),
      '-f', 'name=' + Copy(Path, p + 1, MaxInt), '-f', 'oid=' + AHead,
      '-f', 'query=' + CheckJobsQuery]);
    if After <> '' then
      Args := Concat(Args, ['-f', 'after=' + After]);
    Result := RunGh(FExe, Root, Args, Output, AError, @Cancelled) and
      ParseCheckJobs(Output, AJobs, Next);
    { A cursor that stands still would go on for good. }
    if not Result or (Next = After) then
      Break;
    After := Next;
  until (After = '') or Terminated;
  AError := Trim(AError);
  if Result then
    AError := ''
  else if AError = '' then
    AError := 'gh could not say which jobs the checks are of.';
end;

function TGitHubChecksJob.Ask(out ALogs: TGittanCheckLogs; out AHead, AError: string): boolean;
var
  Output, Why: string;
  Jobs: TStringArray;
  i, Read: integer;
begin
  ALogs := nil;
  AHead := '';
  AError := '';
  Result := RunGh(FExe, Root, ['pr', 'view', IntToStr(Number), '--repo', Repo, '--json',
    'statusCheckRollup,headRefOid'], Output, AError, @Cancelled);
  if not Result then
  begin
    AError := Trim(AError);
    if AError = '' then
      AError := 'gh could not list the checks.';
    Exit;
  end;
  AError := '';
  Result := ParseFailedChecks(Output, Repo, ALogs, AHead);
  if not Result then
    AError := 'Could not read the checks gh listed.';
  if Result and (Length(CheckRuns(ALogs)) > 0) and not Terminated then
  begin
    if CheckJobs(AHead, Jobs, Why) then
      KeepCheckJobs(ALogs, Jobs)
    else if Terminated then
      Exit
    else
      { The names and the pages of the checks are here all the same. }
      DropCheckJobs(ALogs, Why);
  end;
  Read := 0;
  for i := 0 to High(ALogs) do
  begin
    if Terminated then
      Exit;
    if ALogs[i].Job = '' then
      Continue;
    Inc(Read);
    if Read > MaxCheckLogs then
    begin
      ALogs[i].Error := 'Only the logs of the first ' + IntToStr(MaxCheckLogs) +
        ' failing checks are read.';
      ALogs[i].LeftOut := True;
    end
    else
      ReadLog(ALogs[i]);
  end;
end;

constructor TGitHubRerunJob.Create(const AExe, ARoot, ARepo: string;
  const ARuns: TStringArray);
begin
  inherited Create(ARoot, ARepo, ARuns);
  FExe := AExe;
end;

function TGitHubRerunJob.Ask(out AError: string): boolean;
var
  Run, Output, Err: string;
begin
  AError := '';
  for Run in Runs do
  begin
    if Terminated then
      Break;
    if not RunGh(FExe, Root, ['run', 'rerun', Run, '--failed', '--repo', Repo], Output, Err) then
    begin
      Err := Trim(Err);
      if Err = '' then
        Err := 'gh could not do it.';
      if AError <> '' then
        AError := AError + LineEnding;
      { The others were accepted. }
      if Length(Runs) > 1 then
        Err := 'Run ' + Run + ': ' + Err;
      AError := AError + Err;
    end;
  end;
  Result := (AError = '') and (Length(Runs) > 0);
end;

constructor TGitHubReviewedJob.Create(const AExe, ARoot, ARepo: string; ANumber: integer);
begin
  inherited Create(ARoot, ARepo, ANumber);
  FExe := AExe;
end;

{ Whether every comment of the review AId after AAfter answers another. }
function TGitHubReviewedJob.OnlyReplies(const AId, AAfter: string; out AOnly: boolean;
  out AError: string): boolean;
var
  Host, Path, Output, After: string;
  Starts: boolean;
begin
  AOnly := True;
  After := AAfter;
  SplitHosted(Repo, Host, Path);
  repeat
    Result := RunGh(FExe, Root, ApiArgs(Host, ['graphql', '-f', 'id=' + AId,
      '-f', 'after=' + After, '-f', 'query=' + ReviewCommentsQuery]), Output, AError, @Cancelled) and
      ParseReviewComments(Output, Starts, After);
    if Result then
      AOnly := not Starts;
  until not Result or not AOnly or (After = '') or Terminated;
end;

{ Page by page from the latest review, until one is the user's. }
function TGitHubReviewedJob.Ask(out AReviewed, AHead, AError: string): boolean;
var
  Output, Host, Path, Before: string;
  Args, Skip: TStringArray;
  Page: TGittanReviewedPage;
  Only: boolean;
  p: integer;
begin
  AReviewed := '';
  AHead := '';
  Before := '';
  SplitHosted(Repo, Host, Path);
  p := Pos('/', Path);
  repeat
    Args := ApiArgs(Host, ['graphql', '-f', 'owner=' + Copy(Path, 1, p - 1),
      '-f', 'name=' + Copy(Path, p + 1, MaxInt), '-F', 'number=' + IntToStr(Number),
      '-f', 'query=' + ReviewedQuery]);
    if Before <> '' then
      Args := Concat(Args, ['-f', 'before=' + Before]);
    Skip := nil;
    Result := RunGh(FExe, Root, Args, Output, AError, @Cancelled) and ParseReviewed(Output, Skip, Page);
    while Result and (Page.Unsure <> '') and not Terminated do
    begin
      Result := OnlyReplies(Page.Unsure, Page.UnsureAfter, Only, AError);
      if not Result then
        Break;
      if not Only then
      begin
        { It came after the page's Reviewed. }
        Page.Reviewed := Page.UnsureOid;
        Page.ReviewedAt := Page.UnsureAt;
        Break;
      end;
      Skip := Concat(Skip, [Page.Unsure]);
      Result := ParseReviewed(Output, Skip, Page);
    end;
    if not Result then
      Break;
    if AHead = '' then
      AHead := Page.Head;
    AReviewed := Page.Reviewed;
    { Times written so sort as text. }
    SetBaseMoved((Page.ReviewedAt <> '') and (Page.BaseMovedAt > Page.ReviewedAt));
    { A cursor that stands still would go on for good. }
    if Page.Before = Before then
      Break;
    Before := Page.Before;
  until (AReviewed <> '') or (Before = '') or Terminated;
  AError := Trim(AError);
  if Result then
    AError := ''
  else if AError = '' then
    AError := 'Could not read the reviews gh fetched.';
end;

class function TGittanGitHubForge.HasCheckLogs: boolean;
begin
  Result := True;
end;

function TGittanGitHubForge.ChecksJob(const ARoot, ARepo: string;
  ANumber: integer): TGittanChecksJob;
begin
  Result := TGitHubChecksJob.Create(Cli, ARoot, ARepo, ANumber);
end;

function TGittanGitHubForge.RerunJob(const ARoot, ARepo: string;
  const ARuns: TStringArray): TGittanRerunJob;
begin
  Result := TGitHubRerunJob.Create(Cli, ARoot, ARepo, ARuns);
end;

class function TGittanGitHubForge.KnowsReviewed: boolean;
begin
  Result := True;
end;

function TGittanGitHubForge.ReviewedJob(const ARoot, ARepo: string;
  ANumber: integer): TGittanReviewedJob;
begin
  Result := TGitHubReviewedJob.Create(Cli, ARoot, ARepo, ANumber);
end;

function TGittanGitHubForge.PullJob(const ARoot, ABranch, ALogin: string): TGittanPullRequestJob;
begin
  Result := TGitHubPullJob.Create(Cli, ARoot, ABranch, ALogin);
end;

function TGittanGitHubForge.ReviewJob(const ARoot, ARepo: string;
  ANumber: integer): TGittanReviewJob;
begin
  Result := TGitHubReviewJob.Create(Cli, ARoot, ARepo, ANumber);
end;

function TGittanGitHubForge.AccountJob(const ARoot: string): TGittanForgeJob;
begin
  Result := TGitHubAccountJob.Create(Cli, Name, ARoot);
end;

{ gh browse with --no-browser only prints the address. }
function TGittanGitHubForge.WebUrl(const ARoot: string; const ATarget: TGittanWebTarget;
  out AUrl, AError: string): boolean;
var
  Args, Target: TStringArray;
  i: integer;
begin
  AUrl := '';
  Target := GitHubWebArgs(ATarget);
  Args := nil;
  SetLength(Args, Length(Target) + 2);
  Args[0] := 'browse';
  Args[1] := '--no-browser';
  for i := 0 to High(Target) do
    Args[i + 2] := Target[i];
  Result := RunGh(Cli, ARoot, Args, AUrl, AError);
  AUrl := Trim(AUrl);
  Result := Result and (AUrl <> '');
  if Result and (ATarget.Kind = wtNewPull) then
    AUrl := GitHubNewPullUrl(AUrl, ATarget.Branch, ATarget.HeadRepo, ATarget.Base,
      ATarget.Title, ATarget.Body);
end;

function GitHubFileOfUrl(const AUrl: string; out ARepo, APath: string;
  out ALine: integer): boolean;
var
  Rest, Fragment: string;
  Parts: TStringArray;
  p, i: integer;
begin
  Result := False;
  ARepo := '';
  APath := '';
  ALine := 0;
  p := Pos('://', AUrl);
  if (p = 0) or not SameText(Copy(AUrl, 1, p - 1), 'https') and
    not SameText(Copy(AUrl, 1, p - 1), 'http') then
    Exit;
  Rest := Copy(AUrl, p + 3, MaxInt);
  Fragment := '';
  p := Pos('#', Rest);
  if p > 0 then
  begin
    Fragment := Copy(Rest, p + 1, MaxInt);
    SetLength(Rest, p - 1);
  end;
  p := Pos('?', Rest);
  if p > 0 then
    SetLength(Rest, p - 1);
  Parts := Rest.Split('/');
  { github.com, owner, name, blob, the ref, then the path. }
  if (Length(Parts) < 6) or not (SameText(Parts[0], 'github.com') or
    SameText(Parts[0], 'www.github.com')) or (Parts[1] = '') or (Parts[2] = '') or
    (Parts[3] <> 'blob') or (Parts[4] = '') then
    Exit;
  ARepo := Parts[1] + '/' + Parts[2];
  for i := 5 to High(Parts) do
  begin
    if Parts[i] = '' then
      Exit;
    if APath <> '' then
      APath := APath + '/';
    APath := APath + Parts[i];
  end;
  { A space and the like come escaped. }
  p := Pos('%', APath);
  while (p > 0) and (p + 2 <= Length(APath)) do
  begin
    i := StrToIntDef('$' + Copy(APath, p + 1, 2), -1);
    if i >= 0 then
      APath := Copy(APath, 1, p - 1) + Chr(i) + Copy(APath, p + 3, MaxInt);
    p := Pos('%', APath, p + 1);
  end;
  if (Fragment <> '') and (Fragment[1] = 'L') then
  begin
    p := 2;
    while (p <= Length(Fragment)) and (Fragment[p] in ['0'..'9']) do
      Inc(p);
    ALine := StrToIntDef(Copy(Fragment, 2, p - 2), 0);
  end;
  Result := True;
end;

function TGittanGitHubForge.FileOfWebUrl(const AUrl: string; out ARepo, APath: string;
  out ALine: integer): boolean;
begin
  Result := GitHubFileOfUrl(AUrl, ARepo, APath, ALine);
end;

function TGittanGitHubForge.PullRef(ANumber: integer): string;
begin
  Result := 'refs/pull/' + IntToStr(ANumber) + '/head';
end;

initialization
  RegisterForge(TGittanGitHubForge);

end.
