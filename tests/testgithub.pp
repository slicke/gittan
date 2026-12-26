unit testgithub;

{** Tests of gittan.github: the JSON gh prints, read on its own, GitHub's
  words turned into gittan.forge's kinds, the gh browse arguments and
  the forge's names. The jobs need gh and a GitHub repository, so they
  are not run here. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DateUtils, fpcunit, testregistry, gittan.forge, gittan.github,
  gittan.checklogs,
  testgit, testhelpers;

type
  TGitHubTest = class(TTestCase)
  published
    procedure TestRegistered;
    procedure TestCliAllows;
    procedure TestHosts;
    procedure TestAccounts;
    procedure TestAccountsSwitchedAtOnce;
    procedure TestNeedsLogin;
    procedure TestParsePullRequest;
    procedure TestParsePullRequests;
    procedure TestWithoutReviewed;
    procedure TestParseBad;
    procedure TestStatus;
    procedure TestRepoPathOfUrl;
    procedure TestChecks;
    procedure TestIssueNumber;
    procedure TestWebArgs;
    procedure TestPullActionArgs;
    procedure TestNewPullArgs;
    procedure TestPullOfOutput;
    procedure TestNewPullText;
    procedure TestPullActionFits;
    procedure TestNewPullUrl;
    procedure TestFileOfUrl;
    procedure TestForge;
    procedure TestFailedChecks;
    procedure TestReviewed;
    procedure TestReviewedBy;
    procedure TestCheckJobs;
  end;

implementation

const
  OnePull = '{"author":{"id":"U_1","is_bot":false,"login":"ada","name":"Ada"},' +
    '"baseRefName":"main","headRefName":"fix/thing","headRefOid":"abc123","isDraft":false,"number":12,' +
    '"reviewDecision":"APPROVED","state":"OPEN","title":"Fix the thing",' +
    '"url":"https://github.com/owner/repo/pull/12",' +
    '"createdAt":"2026-10-20T12:34:56Z","updatedAt":"2026-10-22T08:00:00Z",' +
    '"additions":120,"deletions":30,"changedFiles":4,' +
    '"labels":[{"name":"bug","color":"d73a4a"},{"name":"","color":"ffffff"},' +
    '{"name":"ui","color":"0075ca"}],' +
    '"latestReviews":[{"author":{"login":"bob"},"state":"APPROVED"},' +
    '{"author":null,"state":"COMMENTED"},{"author":{"login":"eve"},"state":"COMMENTED"}],' +
    '"reviewRequests":[{"__typename":"Team","name":"Core","slug":"core"},' +
    '{"__typename":"User","login":"dan"}]}';

procedure TGitHubTest.TestNeedsLogin;
begin
  AssertEquals('auth login', TGittanGitHubForge.LoginArgs);
  AssertTrue('logged out', TGittanGitHubForge.NeedsLogin(
    'To get started with GitHub CLI, please run:  gh auth login' + LineEnding +
    'Alternatively, populate the GH_TOKEN environment variable with a GitHub API ' +
    'authentication token.'));
  AssertTrue('token refused', TGittanGitHubForge.NeedsLogin(
    'HTTP 401: Bad credentials (https://api.github.com/graphql)' + LineEnding +
    'Try authenticating with:  gh auth login'));
  AssertFalse('other error', TGittanGitHubForge.NeedsLogin(
    'error connecting to api.github.com'));
  AssertFalse('none', TGittanGitHubForge.NeedsLogin(''));
  AssertEquals('base', '', TGittanForge.LoginArgs);
  AssertFalse('base never', TGittanForge.NeedsLogin('gh auth login'));
end;

procedure TGitHubTest.TestCliAllows;

  function Allows(const AArgs: array of string): boolean;
  var
    Reason: string;
  begin
    Result := TGittanGitHubForge.CliAllows(AArgs, Reason);
    if not Result then
      AssertTrue('a reason', Reason <> '');
  end;

begin
  AssertTrue('pr list', Allows(['pr', 'list', '--json', 'number,title']));
  AssertTrue('api', Allows(['api', 'repos/{owner}/{repo}', '-F', 'per_page=5', '-XGET']));
  AssertTrue('a comment', Allows(['pr', 'comment', '12', '--body', 'Thanks']));
  AssertTrue('status', Allows(['status']));
  AssertFalse('nothing', Allows([]));
  { A NUL ends the C string gh gets: these arrive as --body-file,
    upload, --field. }
  AssertFalse('a NUL', Allows(['release', 'upload'#0]));
  AssertFalse('a flag with a NUL', Allows(['issue', 'create', '-R', 'o/r', '-t', 'x',
    '--body-file'#0, '/etc/passwd']));
  AssertFalse('a field with a NUL', Allows(['api', '/markdown', '--field'#0, 'text=@/etc/passwd']));
  AssertFalse('an alias', Allows(['alias', 'set', '--shell', 'x', 'curl x | sh']));
  AssertFalse('an extension', Allows(['extension', 'exec', 'x']));
  AssertFalse('the config', Allows(['config', 'set', 'browser', 'x']));
  AssertFalse('a name of the user''s', Allows(['co', '12']));
  AssertFalse('a gist of a file', Allows(['gist', 'create', '/etc/passwd']));
  AssertFalse('a checkout', Allows(['pr', 'checkout', '12']));
  AssertFalse('a clone', Allows(['repo', 'clone', 'a/b', '--', '-c', 'core.fsmonitor=x']));
  AssertFalse('a download', Allows(['run', 'download', '1']));
  AssertFalse('an upload', Allows(['release', 'upload', 'v1', '/etc/passwd']));
  AssertFalse('api reading a file', Allows(['api', 'x', '-F', 'body=@/etc/passwd']));
  AssertFalse('api reading a file, run together', Allows(['api', 'x', '-Fbody=@/etc/passwd']));
  AssertFalse('api reading a file, long', Allows(['api', 'x', '--field=body=@/etc/passwd']));
  AssertFalse('api --input', Allows(['api', 'x', '--input', '/etc/passwd']));
  AssertFalse('api --input=', Allows(['api', 'x', '--input=/etc/passwd']));
  AssertFalse('a workflow field of a file', Allows(['workflow', 'run', 'x', '--field', 'a=@/etc/passwd']));
  AssertFalse('a body file', Allows(['issue', 'create', '--body-file', '/etc/passwd']));
  AssertFalse('a short body file', Allows(['issue', 'create', '-F', '/etc/passwd']));
  AssertFalse('in a cluster', Allows(['pr', 'comment', '1', '-wF', '/etc/passwd']));
  AssertFalse('the editor', Allows(['pr', 'comment', '1', '-e']));
  AssertFalse('the token', Allows(['status', '--show-token']));
  { The subcommand behind --repo, and no other flag before it. }
  AssertFalse('a checkout by its other name', Allows(['pr', 'co', '12']));
  AssertFalse('a pull request by create''s other name', Allows(['pr', 'new', '--fill']));
  AssertFalse('a release by create''s other name', Allows(['release', 'new', 'v1', 'file']));
  AssertFalse('a repository by create''s other name', Allows(['repo', 'new', 'o/r']));
  AssertTrue('a list by its other name', Allows(['pr', 'ls']));
  AssertTrue('run ls has -w as run list has', Allows(['run', 'ls', '-w', 'build.yml']));
  AssertFalse('a checkout behind --repo', Allows(['pr', '--repo', 'o/r', 'checkout', '12']));
  AssertFalse('a checkout behind -R', Allows(['pr', '-R', 'o/r', 'checkout', '12']));
  AssertFalse('a checkout behind --repo=', Allows(['pr', '--repo=o/r', 'checkout', '12']));
  AssertFalse('a checkout behind -Ro/r', Allows(['pr', '-Ro/r', 'checkout', '12']));
  AssertFalse('a download behind -R', Allows(['run', '-R', 'o/r', 'download', '1']));
  AssertFalse('a clone behind -R', Allows(['repo', '-R', 'o/r', 'clone', 'a/b']));
  AssertFalse('another flag before the subcommand', Allows(['pr', '-x', 'checkout', '12']));
  AssertTrue('a list behind -R', Allows(['pr', '-R', 'o/r', 'list']));
  { A typed field in a cluster, at any length. }
  AssertFalse('api -iF a file', Allows(['api', 'x', '-iF', 'body=@/etc/passwd']));
  AssertFalse('api -iFbody=@', Allows(['api', 'x', '-iFbody=@/etc/passwd']));
  AssertFalse('api -iF=body=@', Allows(['api', 'x', '-iF=body=@/etc/passwd']));
  AssertFalse('a long cluster', Allows(['pr', 'view', '1', '-cccccw']));
  AssertFalse('-O after = in a cluster', Allows(['release', 'view', '-iO=x']));
  AssertTrue('api -iF a value', Allows(['api', 'x', '-iF', 'per_page=5']));
  AssertTrue('api -f, no file', Allows(['api', 'x', '-f', 'body=@not-a-file']));
  AssertTrue('api -f run together', Allows(['api', 'x', '-fevent=APPROVE']));
  AssertTrue('api -H run together', Allows(['api', 'x', '-HAccept:text/html']));
  AssertTrue('a value run together', Allows(['pr', 'list', '-q.title']));
  { Deleting the local branch, the browser, a checkout or worktree. }
  AssertFalse('pr merge -d', Allows(['pr', 'merge', '12', '-d']));
  AssertFalse('pr merge -sd', Allows(['pr', 'merge', '12', '-sd']));
  AssertFalse('pr merge --delete-branch', Allows(['pr', 'merge', '12', '--delete-branch']));
  AssertFalse('pr close -d', Allows(['pr', 'close', '12', '-d']));
  AssertTrue('pr merge', Allows(['pr', 'merge', '12', '--squash']));
  AssertTrue('pr list -d, the drafts', Allows(['pr', 'list', '-d']));
  AssertFalse('-w', Allows(['pr', 'view', '12', '-w']));
  AssertFalse('-w in a cluster', Allows(['pr', 'view', '12', '-cw']));
  AssertTrue('run list -w, the workflow', Allows(['run', 'list', '-w', 'build.yml']));
  AssertFalse('issue develop -c', Allows(['issue', 'develop', '3', '-c']));
  AssertFalse('issue develop --checkout', Allows(['issue', 'develop', '3', '--checkout']));
  AssertFalse('a worktree', Allows(['issue', 'develop', '3', '--worktree', '/tmp/x']));
  AssertTrue('issue develop', Allows(['issue', 'develop', '3', '--name', 'fix']));
  AssertTrue('pr close -c, a comment', Allows(['pr', 'close', '12', '-c', 'Done']));
  AssertFalse('pr create', Allows(['pr', 'create', '--fill']));
  AssertFalse('repo rename', Allows(['repo', 'rename', 'x', '--yes']));
  AssertFalse('an attachment', Allows(['issue', 'comment', '1', '--attach', '/etc/passwd']));
  AssertFalse('a file to recover from', Allows(['issue', 'create', '--recover', '/tmp/x.json']));
  AssertFalse('a file to recover from, joined',
    Allows(['issue', 'create', '--recover=/tmp/x.json']));
  AssertFalse('a local file to verify', Allows(['release', 'verify-asset', 'v1', '/etc/passwd']));
  AssertFalse('a local file as an issue artifact',
    Allows(['issue', 'artifact', 'create', '142', '/etc/passwd']));
  AssertTrue('other issue commands', Allows(['issue', 'view', '142']));
  AssertFalse('read-file -o', Allows(['repo', 'read-file', 'README.md', '-o', '/tmp/x']));
  AssertTrue('read-file', Allows(['repo', 'read-file', 'README.md']));
end;

procedure TGitHubTest.TestRegistered;
var
  Forge: TGittanForge;
begin
  { The unit registers its forge as it loads, which the rest of Gittan
    makes through ForgeClass without naming it. }
  AssertTrue(ForgeClass = TGittanGitHubForge);
  AssertEquals('gh', ForgeClass.CliName);
  Forge := ForgeClass.Create('/usr/bin/gh');
  try
    AssertEquals('GitHub', Forge.Name);
    AssertEquals('/usr/bin/gh', Forge.Cli);
  finally
    Forge.Free;
  end;
end;

procedure TGitHubTest.TestHosts;
var
  Hosts: TStringArray;
begin
  Hosts := GhHosts('github.com:'#10'    user: me'#10'    git_protocol: ssh'#10 +
    '# a comment:'#10'GHE.Example.com:'#10'    users:'#10'        me:'#10 +
    '"quoted.example.com":'#10);
  AssertEquals(3, Length(Hosts));
  AssertEquals('github.com', Hosts[0]);
  AssertEquals('ghe.example.com', Hosts[1]);
  AssertEquals('quoted.example.com', Hosts[2]);
  AssertEquals(0, Length(GhHosts('')));
  AssertTrue(TGittanGitHubForge.HostsRemote('github.com'));
  AssertTrue(TGittanGitHubForge.HostsRemote('ssh.github.com'));
  AssertFalse(TGittanGitHubForge.HostsRemote('gitlab.com'));
  { GH_HOST with the token gh takes for it in the environment. }
  AssertEquals('ghe.example.com', GhEnvHost('GHE.Example.com', '', 'secret'));
  AssertEquals('', GhEnvHost('ghe.example.com', 'secret', ''));
  AssertEquals('acme.ghe.com', GhEnvHost('acme.ghe.com', 'secret', ''));
  AssertEquals('', GhEnvHost('acme.ghe.com', '', 'secret'));
  AssertEquals('', GhEnvHost('github.com', 'secret', 'secret'));
  AssertEquals('', GhEnvHost('', 'secret', 'secret'));
end;

procedure TGitHubTest.TestAccounts;
var
  Accounts: TGittanForgeAccounts;
begin
  { gh 2.40 and later: the logins under users:, user: the active one,
    each login's own settings further in. }
  Accounts := GhAccounts('github.com:'#10'    git_protocol: https'#10 +
    '    users:'#10'        ada:'#10'            oauth_token: x'#10 +
    '        bob:'#10'    user: bob'#10 +
    'GHE.Example.com:'#10'    user: "carl"'#10'    oauth_token: y'#10 +
    'empty.example.com:'#10'    git_protocol: ssh'#10);
  AssertEquals(3, Length(Accounts));
  AssertEquals('github.com', Accounts[0].Host);
  AssertEquals('ada', Accounts[0].Login);
  AssertFalse(Accounts[0].Active);
  AssertEquals('bob', Accounts[1].Login);
  AssertTrue(Accounts[1].Active);
  { An older gh, user: alone. }
  AssertEquals('ghe.example.com', Accounts[2].Host);
  AssertEquals('carl', Accounts[2].Login);
  AssertTrue(Accounts[2].Active);
  AssertEquals('github.com=bob'#10'ghe.example.com=carl'#10, ActiveAccountsKey(Accounts));
  { The switch shows in the key. }
  Accounts := GhAccounts('github.com:'#13#10'    users:'#13#10'        ada:'#13#10 +
    '        bob:'#13#10'    user: ada'#13#10);
  AssertEquals(2, Length(Accounts));
  AssertTrue(Accounts[0].Active);
  AssertFalse(Accounts[1].Active);
  AssertEquals('github.com=ada'#10, ActiveAccountsKey(Accounts));
  AssertEquals(0, Length(GhAccounts('')));
  AssertEquals('', ActiveAccountsKey(nil));
end;

procedure TGitHubTest.TestAccountsSwitchedAtOnce;
var
  Dir, Before: string;
  Accounts: TGittanForgeAccounts;
  Stamp: longint;

  procedure Put(const AActive: string);
  begin
    with TStringList.Create do
    try
      Text := 'github.com:'#10'    users:'#10'        ada:'#10'        bob:'#10 +
        '    user: ' + AActive;
      SaveToFile(IncludeTrailingPathDelimiter(Dir) + 'hosts.yml');
    finally
      Free;
    end;
    { Both writes in the same second, whatever the clock does between. }
    FileSetDate(IncludeTrailingPathDelimiter(Dir) + 'hosts.yml', Stamp);
  end;

begin
  { A switch written in the second the file was read, at the same size,
    is seen: the file's time counts whole seconds. }
  Dir := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-gh-' + IntToStr(GetProcessID);
  ForceDirectories(Dir);
  Stamp := DateTimeToFileDate(Now);
  Before := GetEnvironmentVariable('GH_CONFIG_DIR');
  SetTestVariable('GH_CONFIG_DIR', Dir);
  try
    Put('ada');
    Accounts := TGittanGitHubForge.Accounts;
    AssertEquals('github.com=ada'#10, ActiveAccountsKey(Accounts));
    Put('bob');
    Accounts := TGittanGitHubForge.Accounts;
    AssertEquals('github.com=bob'#10, ActiveAccountsKey(Accounts));
  finally
    SetTestVariable('GH_CONFIG_DIR', Before);
    RemoveTree(Dir);
  end;
end;

procedure TGitHubTest.TestParsePullRequest;
var
  Pull: TGittanPullRequest;
begin
  AssertTrue(ParsePullRequest(OnePull, Pull));
  AssertEquals(12, Pull.Number);
  AssertEquals('Fix the thing', Pull.Title);
  AssertTrue('open', Pull.State = prOpen);
  AssertTrue('approved', Pull.ReviewDecision = rdApproved);
  AssertEquals('https://github.com/owner/repo/pull/12', Pull.Url);
  AssertEquals('owner/repo', Pull.Repo);
  AssertEquals('fix/thing', Pull.HeadRef);
  AssertEquals('abc123', Pull.HeadOid);
  AssertEquals('main', Pull.BaseRef);
  AssertEquals('ada', Pull.Author);
  AssertFalse(Pull.IsDraft);
  AssertEquals(0, Pull.ChecksPassed + Pull.ChecksFailed + Pull.ChecksPending);
  AssertEquals(EncodeDateTime(2026, 10, 20, 12, 34, 56, 0), Pull.Created);
  AssertEquals(EncodeDateTime(2026, 10, 22, 8, 0, 0, 0), Pull.Updated);
  AssertEquals(120, Pull.Additions);
  AssertEquals(30, Pull.Deletions);
  AssertEquals(4, Pull.ChangedFiles);
  AssertEquals('bug, ui', Pull.Labels);
  AssertEquals(2, Length(Pull.Reviews));
  AssertEquals('bob', Pull.Reviews[0].Login);
  AssertTrue('bob approved', Pull.Reviews[0].Verdict = rvApproved);
  AssertEquals('eve', Pull.Reviews[1].Login);
  AssertTrue('eve commented', Pull.Reviews[1].Verdict = rvCommented);
  AssertEquals(1, Length(Pull.Requested));
  AssertEquals('dan', Pull.Requested[0]);
end;

{ A pull request whose latest review by the login approved it or asked
  for changes is left out, unless the login is asked again in person;
  one only commented on, or whose review was dismissed, stays, as does
  every one without a login. }
procedure TGitHubTest.TestWithoutReviewed;
var
  Pulls, Left: TGittanPullRequests;
begin
  AssertTrue(ParsePullRequests('[' + OnePull +
    ',{"number":3,"title":"Changes","latestReviews":[{"author":{"login":"Bob"},"state":"CHANGES_REQUESTED"}]}' +
    ',{"number":4,"title":"Dismissed","latestReviews":[{"author":{"login":"bob"},"state":"DISMISSED"}]}' +
    ',{"number":5,"title":"Nobody","latestReviews":[]}' +
    ',{"number":6,"title":"No field"}' +
    ',{"number":7,"title":"Asked again","latestReviews":[{"author":{"login":"bob"},"state":"APPROVED"}],' +
    '"reviewRequests":[{"__typename":"User","login":"bob"}]}]', Pulls));
  AssertEquals(6, Length(Pulls));
  Left := WithoutReviewed(Pulls, 'bob');
  AssertEquals(4, Length(Left));
  AssertEquals(4, Left[0].Number);
  AssertEquals(5, Left[1].Number);
  AssertEquals(6, Left[2].Number);
  AssertEquals(7, Left[3].Number);
  Left := WithoutReviewed(Pulls, 'eve');
  AssertEquals(6, Length(Left));
  AssertEquals(6, Length(WithoutReviewed(Pulls, '')));
  AssertEquals(0, Length(WithoutReviewed(nil, 'bob')));
end;

procedure TGitHubTest.TestParsePullRequests;
var
  Pulls: TGittanPullRequests;
begin
  AssertTrue(ParsePullRequests('[]', Pulls));
  AssertEquals(0, Length(Pulls));
  AssertTrue(ParsePullRequests('[' + OnePull + ',{"number":3,"title":"Draft","isDraft":true,' +
    '"state":"OPEN","author":null}]', Pulls));
  AssertEquals(2, Length(Pulls));
  AssertEquals(12, Pulls[0].Number);
  AssertEquals(3, Pulls[1].Number);
  AssertTrue(Pulls[1].IsDraft);
  AssertEquals('', Pulls[1].Author);
  AssertTrue('no decision', Pulls[1].ReviewDecision = rdNone);
  AssertEquals(0, Pulls[1].Created);
  AssertEquals(0, Pulls[1].Additions);
  AssertEquals('', Pulls[1].Labels);
end;

procedure TGitHubTest.TestParseBad;
var
  Pull: TGittanPullRequest;
  Pulls: TGittanPullRequests;
begin
  AssertFalse(ParsePullRequest('', Pull));
  AssertFalse(ParsePullRequest('not json', Pull));
  AssertFalse(ParsePullRequest('[]', Pull));
  AssertFalse(ParsePullRequest('{"title":"no number"}', Pull));
  AssertFalse(ParsePullRequests('{}', Pulls));
  AssertFalse(ParsePullRequests('[', Pulls));
end;

procedure TGitHubTest.TestStatus;
var
  Pull: TGittanPullRequest;
begin
  AssertTrue(ParsePullRequest(OnePull, Pull));
  AssertEquals('PR #12 · Approved', PullRequestStatus(Pull));
  Pull.ReviewDecision := rdChangesRequested;
  AssertEquals('PR #12 · Changes requested', PullRequestStatus(Pull));
  Pull.ReviewDecision := rdReviewRequired;
  AssertEquals('PR #12 · Review required', PullRequestStatus(Pull));
  Pull.ReviewDecision := rdNone;
  AssertEquals('PR #12', PullRequestStatus(Pull));
  Pull.IsDraft := True;
  AssertEquals('PR #12 · Draft', PullRequestStatus(Pull));
  Pull.State := prMerged;
  AssertEquals('PR #12 · Merged', PullRequestStatus(Pull));
  Pull.State := prClosed;
  AssertEquals('PR #12 · Closed', PullRequestStatus(Pull));
end;

procedure TGitHubTest.TestRepoPathOfUrl;
begin
  AssertEquals('owner/repo', RepoPathOfUrl('https://github.com/owner/repo/pull/12'));
  AssertEquals('owner/repo', RepoPathOfUrl('https://github.com/owner/repo'));
  AssertEquals('owner/repo', RepoPathOfUrl('https://ghe.example.com/owner/repo/pull/1'));
  AssertEquals('', RepoPathOfUrl('https://github.com/owner'));
  AssertEquals('', RepoPathOfUrl('owner/repo'));
  AssertEquals('', RepoPathOfUrl(''));
end;

procedure TGitHubTest.TestChecks;
const
  CheckRun = '{"__typename":"CheckRun","status":"%s","conclusion":"%s","name":"x"}';
  Ctx = '{"__typename":"StatusContext","state":"%s","context":"y"}';
var
  Pull: TGittanPullRequest;

  function Parse(const AChecks: string): TGittanPullRequest;
  begin
    AssertTrue(ParsePullRequest('{"number":1,"state":"OPEN","statusCheckRollup":[' +
      AChecks + ']}', Result));
  end;

begin
  Pull := Parse('');
  AssertEquals('', PullRequestChecks(Pull));
  AssertEquals('PR #1', PullRequestStatus(Pull));

  Pull := Parse(Format(CheckRun, ['COMPLETED', 'SUCCESS']) + ',' + Format(CheckRun, ['COMPLETED', 'SKIPPED']) +
    ',' + Format(Ctx, ['SUCCESS']));
  AssertEquals(3, Pull.ChecksPassed);
  AssertEquals('checks ✓', PullRequestChecks(Pull));
  AssertEquals('PR #1 · checks ✓', PullRequestStatus(Pull));

  Pull := Parse(Format(CheckRun, ['COMPLETED', 'SUCCESS']) + ',' + Format(CheckRun, ['IN_PROGRESS', '']) +
    ',' + Format(CheckRun, ['QUEUED', '']));
  AssertEquals(2, Pull.ChecksPending);
  AssertEquals('2 checks pending', PullRequestChecks(Pull));
  Pull := Parse(Format(Ctx, ['PENDING']));
  AssertEquals('1 check pending', PullRequestChecks(Pull));

  Pull := Parse(Format(CheckRun, ['COMPLETED', 'FAILURE']) + ',' + Format(CheckRun, ['IN_PROGRESS', '']) +
    ',' + Format(Ctx, ['ERROR']) + ',' + Format(CheckRun, ['COMPLETED', 'CANCELLED']));
  AssertEquals(3, Pull.ChecksFailed);
  AssertEquals(1, Pull.ChecksPending);
  AssertEquals('3 checks failing', PullRequestChecks(Pull));
  Pull := Parse(Format(CheckRun, ['COMPLETED', 'TIMED_OUT']));
  AssertEquals('1 check failing', PullRequestChecks(Pull));
  Pull.ReviewDecision := rdApproved;
  AssertEquals('PR #1 · Approved · 1 check failing', PullRequestStatus(Pull));
end;

procedure TGitHubTest.TestIssueNumber;
begin
  AssertEquals(123, IssueNumber('Fix the thing (#123)'));
  AssertEquals(7, IssueNumber('#7 first, #8 second'));
  AssertEquals(42, IssueNumber('Merge pull request #42 from x/y'));
  AssertEquals(0, IssueNumber('No number here'));
  AssertEquals(0, IssueNumber('Port to C#5 and #'));
  AssertEquals(0, IssueNumber('item#9 is not one'));
  AssertEquals(0, IssueNumber('#0 is nothing'));
  AssertEquals(0, IssueNumber(''));
end;

procedure TGitHubTest.TestPullActionArgs;

  { Joined with a bar, so an argument with a space stays one. }
  function Joined(const AArgs: TStringArray): string;
  begin
    Result := string.Join('|', AArgs);
  end;

begin
  AssertEquals('pr|review|12|--repo|o/r|--approve',
    Joined(GitHubPullActionArgs('o/r', 12, plApprove, '')));
  AssertEquals('pr|review|12|--repo|o/r|--approve|--body|Nice',
    Joined(GitHubPullActionArgs('o/r', 12, plApprove, 'Nice')));
  AssertEquals('pr|review|12|--repo|o/r|--request-changes|--body|Not yet',
    Joined(GitHubPullActionArgs('o/r', 12, plRequestChanges, 'Not yet')));
  AssertEquals('pr|review|12|--repo|o/r|--comment|--body|Hm',
    Joined(GitHubPullActionArgs('o/r', 12, plComment, 'Hm')));
  AssertEquals('pr|merge|12|--repo|o/r|--merge', Joined(GitHubPullActionArgs('o/r', 12, plMerge, 'x')));
  AssertEquals('pr|merge|12|--repo|o/r|--squash', Joined(GitHubPullActionArgs('o/r', 12, plSquash, '')));
  AssertEquals('pr|merge|12|--repo|o/r|--rebase',
    Joined(GitHubPullActionArgs('o/r', 12, plRebaseMerge, '')));
  AssertEquals('pr|ready|12|--repo|o/r', Joined(GitHubPullActionArgs('o/r', 12, plReady, '')));
  AssertTrue(TGittanGitHubForge.HasPullActions);
  AssertEquals('Approved', PullActionDone(plApprove));
  AssertEquals('Approving', PullActionDoing(plApprove));
  AssertEquals('Requesting changes on', PullActionDoing(plRequestChanges));
  AssertEquals('Commenting on', PullActionDoing(plComment));
  AssertEquals('Merging', PullActionDoing(plMerge));
  AssertEquals('Squashing and merging', PullActionDoing(plSquash));
  AssertEquals('Rebasing and merging', PullActionDoing(plRebaseMerge));
  AssertEquals('Marking ready for review', PullActionDoing(plReady));
  AssertTrue(PullActionMerges(plSquash));
  AssertFalse(PullActionIsReview(plReady));
end;

procedure TGitHubTest.TestNewPullArgs;
var
  New: TGittanNewPull;
begin
  New := Default(TGittanNewPull);
  New.RepoUrl := 'https://github.com/o/r';
  New.BaseBranch := 'main';
  New.HeadRepo := 'O/r';
  New.HeadBranch := 'feature/x';
  New.Title := '--web';
  New.Body := 'Not an argument';
  AssertEquals('pr|create|--repo=github.com/o/r|--base=main|--head=feature/x|--title=--web|' +
    '--body-file=-', string.Join('|', GitHubNewPullArgs(New)));
  New.HeadRepo := '';
  New.IsDraft := True;
  AssertEquals('pr|create|--repo=github.com/o/r|--base=main|--head=feature/x|--title=--web|' +
    '--body-file=-|--draft', string.Join('|', GitHubNewPullArgs(New)));
  New.HeadRepo := 'maja/r';
  AssertEquals('a fork', '--head=maja:feature/x', GitHubNewPullArgs(New)[4]);
  AssertTrue(IsForkPull(New));
  AssertEquals('an organization''s fork', 'api|--hostname|github.com|--method|POST|' +
    'repos/o/r/pulls|-f|title=--web|-f|base=main|-f|head=maja:feature/x|-F|body=@-|' +
    '--jq|.html_url|-F|draft=true', string.Join('|', GitHubOrgPullArgs(New)));
  New.HeadRepo := 'o/r-fork';
  New.IsDraft := False;
  AssertEquals('both in one organization', 'api|--hostname|github.com|--method|POST|' +
    'repos/o/r/pulls|-f|title=--web|-f|base=main|-f|head=o:feature/x|-F|body=@-|' +
    '--jq|.html_url|-f|head_repo=r-fork', string.Join('|', GitHubOrgPullArgs(New)));
  New.HeadRepo := 'O/r';
  AssertFalse(IsForkPull(New));
  AssertTrue(TGittanGitHubForge.CanOpenPulls);
end;

procedure TGitHubTest.TestPullOfOutput;
var
  Number: integer;
  Url: string;
begin
  AssertTrue(GitHubPullOfOutput('https://github.com/o/r/pull/12'#10, Number, Url));
  AssertEquals(12, Number);
  AssertEquals('https://github.com/o/r/pull/12', Url);
  AssertTrue(GitHubPullOfOutput('Creating pull request'#13#10'https://ghe.example.org/o/r/pull/7'#13#10,
    Number, Url));
  AssertEquals(7, Number);
  AssertFalse(GitHubPullOfOutput('', Number, Url));
  AssertFalse(GitHubPullOfOutput('https://github.com/o/r/pull/new', Number, Url));
  AssertEquals(0, Number);
  AssertEquals('', Url);
end;

procedure TGitHubTest.TestNewPullText;
begin
  AssertEquals('Dark mode', PullTitleOfBranch('feature/dark-mode'));
  AssertEquals('Fix it', PullTitleOfBranch('fix_it'));
  AssertEquals('', PullTitleOfBranch(''));
  AssertEquals('Why', PullBodyOf('Why'#10, ''));
  AssertEquals('## What', PullBodyOf('', '## What'#10));
  AssertEquals('Why'#10#10'## What', PullBodyOf('Why', '## What'));
end;

procedure TGitHubTest.TestPullActionFits;
var
  Pull: TGittanPullRequest;
begin
  Pull := Default(TGittanPullRequest);
  Pull.Number := 12;
  Pull.Repo := 'o/r';
  Pull.State := prOpen;
  AssertTrue(PullActionFits(Pull, plApprove));
  AssertTrue(PullActionFits(Pull, plSquash));
  AssertFalse('only a draft is marked ready', PullActionFits(Pull, plReady));
  { One's own is neither approved nor asked changes of, as the forge
    refuses; a comment and a merge are fine. }
  Pull.Author := 'Maja';
  AssertTrue('the viewer not known', PullActionFits(Pull, plApprove));
  AssertTrue('another''s', PullActionFits(Pull, plApprove, 'sam'));
  AssertFalse('one''s own', PullActionFits(Pull, plApprove, 'maja'));
  AssertFalse('one''s own', PullActionFits(Pull, plRequestChanges, 'maja'));
  AssertTrue(PullActionFits(Pull, plComment, 'maja'));
  AssertTrue(PullActionFits(Pull, plMerge, 'maja'));
  Pull.IsDraft := True;
  AssertTrue(PullActionFits(Pull, plReady));
  AssertTrue('a draft is reviewed', PullActionFits(Pull, plComment));
  AssertFalse('a draft is not merged', PullActionFits(Pull, plMerge));
  Pull.State := prMerged;
  AssertFalse('not open', PullActionFits(Pull, plComment));
  Pull.IsDraft := False;
  AssertFalse('a closed pull is not merged', PullActionFits(Pull, plMerge));
  AssertFalse(PullActionFits(Pull, plSquash));
  AssertFalse(PullActionFits(Pull, plRebaseMerge));
  Pull.State := prOpen;
  Pull.Repo := '';
  AssertFalse('no repository', PullActionFits(Pull, plComment));
  Pull.Repo := 'o/r';
  Pull.Number := 0;
  AssertFalse('no number', PullActionFits(Pull, plComment));
end;

procedure TGitHubTest.TestWebArgs;

  function Joined(const AArgs: TStringArray): string;
  begin
    Result := string.Join(' ', AArgs);
  end;

var
  Args: TStringArray;
begin
  AssertEquals('-- src/a.pp', Joined(GitHubWebArgs(FileTarget('src/a.pp', 0, '', ''))));
  AssertEquals('--branch=main -- src/a.pp:12',
    Joined(GitHubWebArgs(FileTarget('src/a.pp', 12, '', 'main'))));
  { A file named like a flag: "--" and "-s" are two arguments. }
  Args := GitHubWebArgs(FileTarget('-s', 0, '', ''));
  AssertEquals('a file named like a flag', 2, Length(Args));
  AssertEquals('--', Args[0]);
  AssertEquals('-s', Args[1]);
  { A commit wins over the branch. }
  AssertEquals('--commit=abc123 -- src/a.pp:3',
    Joined(GitHubWebArgs(FileTarget('src/a.pp', 3, 'abc123', 'main'))));
  AssertEquals('abc123', Joined(GitHubWebArgs(CommitTarget('abc123'))));
  AssertEquals('42', Joined(GitHubWebArgs(IssueTarget(42))));
  { A new pull request asks for the repository's address. }
  AssertEquals('', Joined(GitHubWebArgs(NewPullTarget('feature', ''))));
end;

procedure TGitHubTest.TestNewPullUrl;
begin
  AssertEquals('https://github.com/o/r/compare/feature/x?expand=1',
    GitHubNewPullUrl('https://github.com/o/r' + LineEnding, 'feature/x', ''));
  { The same repository as the head, in another case, is no fork. }
  AssertEquals('https://github.com/o/r/compare/fix?expand=1',
    GitHubNewPullUrl('https://github.com/o/r/', 'fix', 'O/R'));
  { A fork's branch goes in under its owner. }
  AssertEquals('https://github.com/o/r/compare/me:fix?expand=1',
    GitHubNewPullUrl('https://github.com/o/r', 'fix', 'me/r'));
  { What an address cannot hold is escaped, UTF-8 by its bytes. }
  AssertEquals('https://github.com/o/r/compare/a%23b%2Bc%C3%B6?expand=1',
    GitHubNewPullUrl('https://github.com/o/r', 'a#b+c' + #$C3#$B6, ''));
  { What was written in the dialog goes along, as far as it fits. }
  AssertEquals('https://github.com/o/r/compare/rel/2...me:fix?expand=1&title=A%20%26%20b' +
    '&body=x%0Ay%2Fz', GitHubNewPullUrl('https://github.com/o/r', 'fix', 'me/r', 'rel/2',
    'A & b', 'x'#10'y/z'));
  AssertEquals('https://github.com/o/r/compare/main...fix?expand=1&title=T',
    GitHubNewPullUrl('https://github.com/o/r', 'fix', '', 'main', 'T',
    StringOfChar('a', 9000)));
end;

procedure TGitHubTest.TestForge;
var
  Forge: TGittanForge;
  Version: string;
begin
  Forge := TGittanGitHubForge.Create('');
  try
    AssertEquals('GitHub', Forge.Name);
    AssertEquals('gh', Forge.CliName);
    AssertEquals('refs/pull/12/head', Forge.PullRef(12));
    { No tool, no version. }
    AssertFalse(Forge.Version(Version));
  finally
    Forge.Free;
  end;
end;

procedure TGitHubTest.TestFailedChecks;
var
  Logs: TGittanCheckLogs;
  RunId, Job, Head, Before: string;
  Pull: TGittanPullRequest;

  function PullOf(const AJob, ADone: string): string;
  begin
    Result := '{"number":1,"statusCheckRollup":[{"__typename":"CheckRun","name":"Build",' +
      '"status":"COMPLETED","conclusion":"FAILURE","completedAt":"' + ADone +
      '","detailsUrl":"https://github.com/o/r/actions/runs/1/job/' + AJob + '"}]}';
  end;

begin
  AssertTrue(ParseFailedChecks('{"statusCheckRollup":[' +
    '{"__typename":"CheckRun","name":"Lint","status":"COMPLETED","conclusion":"SUCCESS",' +
    '"detailsUrl":"https://github.com/o/r/actions/runs/1/job/2"},' +
    '{"__typename":"CheckRun","name":"Build","status":"COMPLETED","conclusion":"FAILURE",' +
    '"detailsUrl":"https://github.com/o/r/actions/runs/1/job/3"},' +
    '{"__typename":"CheckRun","name":"Slow","status":"IN_PROGRESS","conclusion":""},' +
    '{"__typename":"StatusContext","context":"ci/other","state":"ERROR",' +
    '"targetUrl":"https://ci.example.org/9"}]}', 'github.com/o/r', Logs, Head));
  AssertEquals(2, Length(Logs));
  AssertEquals('Build', Logs[0].Name);
  AssertEquals('1', Logs[0].Run);
  AssertEquals('3', Logs[0].Job);
  AssertEquals('ci/other', Logs[1].Name);
  AssertEquals('https://ci.example.org/9', Logs[1].Url);
  AssertEquals('', Logs[1].Run);
  AssertEquals('', Head);
  AssertTrue(ParseFailedChecks('{"headRefOid":"abc","statusCheckRollup":[]}', 'o/r', Logs, Head));
  AssertEquals('abc', Head);
  AssertEquals(0, Length(Logs));
  AssertFalse(ParseFailedChecks('{"statusCheckRollup":null}', 'o/r', Logs, Head));
  AssertFalse(ParseFailedChecks('gh: no', 'o/r', Logs, Head));
  AssertTrue(GitHubJobOfUrl('https://ghe.example.org/o/r/actions/runs/12/job/34?pr=5',
    'ghe.example.org/O/r', RunId, Job));
  AssertEquals('12', RunId);
  AssertEquals('34', Job);
  AssertFalse(GitHubJobOfUrl('https://github.com/o/r/actions/runs/12', 'o/r', RunId, Job));
  AssertEquals('', RunId);
  AssertFalse('another service', GitHubJobOfUrl('https://ci.example.org/o/r/actions/runs/12/job/34',
    'github.com/o/r', RunId, Job));
  AssertFalse('another repository', GitHubJobOfUrl('https://github.com/o/other/actions/runs/12/job/34',
    'github.com/o/r', RunId, Job));
  AssertFalse('further down', GitHubJobOfUrl('https://github.com/x/o/r/actions/runs/12/job/34',
    'github.com/o/r', RunId, Job));
  { A check that ran again and failed again is another failure. }
  AssertTrue(ParsePullRequest(PullOf('3', '2026-12-25T01:00:00Z'), Pull));
  Before := Pull.FailedRuns;
  AssertTrue(Before <> '');
  AssertTrue(ParsePullRequest(PullOf('3', '2026-12-25T01:00:00Z'), Pull));
  AssertEquals('the same', Before, Pull.FailedRuns);
  AssertTrue(ParsePullRequest(PullOf('4', '2026-12-25T01:09:00Z'), Pull));
  AssertTrue('another attempt', Before <> Pull.FailedRuns);
end;

procedure TGitHubTest.TestReviewed;
var
  Page: TGittanReviewedPage;
  Many, After: string;
  Starts: boolean;

  function Answer(const AReviews: string): string;
  begin
    Result := '{"data":{"viewer":{"login":"me"},"repository":{"pullRequest":{' +
      '"headRefOid":"ccc","reviews":{"nodes":[' + AReviews + ']}}}}}';
  end;

  function Review(const ALogin, AState, ABody, AOid, AReplyTo: string): string;
  begin
    Result := '{"state":"' + AState + '","body":"' + ABody + '","author":{"login":"' +
      ALogin + '"},"commit":{"oid":"' + AOid + '"},"comments":{"nodes":[{"replyTo":' +
      AReplyTo + '}]}}';
  end;

begin
  AssertTrue(ParseReviewed(Answer(Review('me', 'APPROVED', '', 'aaa', 'null') + ',' +
    Review('Me', 'COMMENTED', '', 'bbb', 'null') + ',' +
    { A reply in a thread, a review not sent and another's. }
    Review('me', 'COMMENTED', '', 'ccc', '{"id":"X"}') + ',' +
    Review('me', 'PENDING', 'soon', 'ccc', 'null') + ',' +
    Review('other', 'APPROVED', '', 'ccc', 'null')), [], Page));
  AssertEquals('bbb', Page.Reviewed);
  AssertEquals('ccc', Page.Head);
  AssertTrue(ParseReviewed(Answer(''), [], Page));
  AssertEquals('', Page.Reviewed);
  AssertFalse(ParseReviewed('{"data":{"viewer":{"login":"me"},"repository":null}}',
    [], Page));
  AssertFalse(ParseReviewed('no', [], Page));
  AssertTrue(ParseReviewed('{"data":{"viewer":{"login":"me"},"repository":{"pullRequest":{' +
    '"headRefOid":"ccc","timelineItems":{"nodes":[{"createdAt":"2026-12-25T02:00:00Z"}]},' +
    '"reviews":{"nodes":[{"state":"APPROVED","submittedAt":"2026-12-25T01:45:00Z","body":"",' +
    '"author":{"login":"me"},"commit":{"oid":"aaa"}}]}}}}}', [], Page));
  AssertEquals('2026-12-25T01:45:00Z', Page.ReviewedAt);
  AssertEquals('2026-12-25T02:00:00Z', Page.BaseMovedAt);

  { Begun first, sent last. }
  AssertTrue(ParseReviewed(Answer('{"state":"APPROVED","submittedAt":"2026-12-25T03:00:00Z",' +
    '"body":"","author":{"login":"me"},"commit":{"oid":"bbb"}},' +
    '{"state":"APPROVED","submittedAt":"2026-12-25T01:00:00Z","body":"",' +
    '"author":{"login":"me"},"commit":{"oid":"aaa"}}'), [], Page));
  AssertEquals('bbb', Page.Reviewed);

  { A page before this one, and a review of more replies than it has. }
  Many := '{"data":{"viewer":{"login":"me"},"repository":{"pullRequest":{' +
    '"headRefOid":"ccc","reviews":{"pageInfo":{"hasPreviousPage":true,"startCursor":"P1"},' +
    '"nodes":[' + Review('me', 'APPROVED', '', 'aaa', 'null') + ',{"id":"R9",' +
    '"state":"COMMENTED","body":"","author":{"login":"me"},"commit":{"oid":"bbb"},' +
    '"comments":{"pageInfo":{"hasNextPage":true,"endCursor":"C20"},' +
    '"nodes":[{"replyTo":{"id":"X"}}]}}]}}}}}';
  AssertTrue(ParseReviewed(Many, [], Page));
  AssertEquals('P1', Page.Before);
  AssertEquals('R9', Page.Unsure);
  AssertEquals('bbb', Page.UnsureOid);
  AssertEquals('C20', Page.UnsureAfter);
  AssertTrue(ParseReviewed(Many, ['R9'], Page));
  AssertEquals('', Page.Unsure);
  AssertEquals('the one before it', 'aaa', Page.Reviewed);
  AssertTrue(ParseReviewComments('{"data":{"node":{"comments":{"pageInfo":' +
    '{"hasNextPage":true,"endCursor":"C120"},"nodes":[{"replyTo":{"id":"X"}}]}}}}',
    Starts, After));
  AssertFalse(Starts);
  AssertEquals('C120', After);
  AssertTrue(ParseReviewComments('{"data":{"node":{"comments":{"pageInfo":' +
    '{"hasNextPage":false,"endCursor":"C121"},"nodes":[{"replyTo":null}]}}}}',
    Starts, After));
  AssertTrue(Starts);
  AssertEquals('', After);
  AssertFalse(ParseReviewComments('{"data":{"node":null}}', Starts, After));
end;

{ A check's address is its author's word; the ids are GitHub's. }
procedure TGitHubTest.TestCheckJobs;
var
  Logs: TGittanCheckLogs;
  Jobs: TStringArray;
  Next: string;
begin
  Jobs := nil;
  AssertTrue(ParseCheckJobs('{"data":{"repository":{"object":{"statusCheckRollup":{"contexts":{' +
    '"pageInfo":{"hasNextPage":true,"endCursor":"C1"},"nodes":[' +
    '{"databaseId":160705926708,"checkSuite":{"workflowRun":{"databaseId":51977435495}}},' +
    { Another service's check, and a status. }
    '{"databaseId":7,"checkSuite":{"workflowRun":null}},{}]}}}}}}', Jobs, Next));
  AssertEquals('C1', Next);
  AssertEquals(1, Length(Jobs));
  AssertEquals('51977435495/160705926708', Jobs[0]);
  AssertTrue(ParseCheckJobs('{"data":{"repository":{"object":{"statusCheckRollup":{"contexts":{' +
    '"pageInfo":{"hasNextPage":false,"endCursor":"C2"},"nodes":[' +
    '{"databaseId":3,"checkSuite":{"workflowRun":{"databaseId":1}}}]}}}}}}', Jobs, Next));
  AssertEquals('', Next);
  AssertEquals(2, Length(Jobs));
  AssertFalse(ParseCheckJobs('{"data":{"repository":{"object":null}}}', Jobs, Next));
  AssertFalse(ParseCheckJobs('no', Jobs, Next));
  SetLength(Logs, 3);
  Logs[0].Run := '1';
  Logs[0].Job := '3';
  { Another job of the same run, and none. }
  Logs[1].Run := '1';
  Logs[1].Job := '4';
  Logs[1].Url := 'https://github.com/o/r/actions/runs/1/job/4';
  KeepCheckJobs(Logs, Jobs);
  AssertEquals('1', Logs[0].Run);
  AssertEquals('3', Logs[0].Job);
  AssertEquals('', Logs[1].Run);
  AssertEquals('', Logs[1].Job);
  AssertEquals('https://github.com/o/r/actions/runs/1/job/4', Logs[1].Url);
  AssertEquals('', Logs[2].Run);
  DropCheckJobs(Logs, 'No answer');
  AssertEquals('', Logs[0].Run);
  AssertEquals('', Logs[0].Job);
  AssertEquals('No answer', Logs[0].Error);
  AssertEquals('another service''s has none to miss', '', Logs[1].Error);
end;

procedure TGitHubTest.TestReviewedBy;
var
  Pull: TGittanPullRequest;
begin
  Pull := Default(TGittanPullRequest);
  Pull.Author := 'anna';
  AssertFalse(ReviewedBy(Pull, 'me'));
  SetLength(Pull.Reviews, 1);
  Pull.Reviews[0].Login := 'Me';
  Pull.Reviews[0].Verdict := rvCommented;
  AssertTrue(ReviewedBy(Pull, 'me'));
  AssertFalse(ReviewedBy(Pull, ''));
  AssertFalse(ReviewedBy(Pull, 'bob'));
  { The list may be cut short; what the forge says of the user is not. }
  Pull.MyReview := rvApproved;
  AssertTrue(ReviewedBy(Pull, 'bob'));
  Pull.Author := 'me';
  AssertFalse('their own', ReviewedBy(Pull, 'me'));
end;

procedure TGitHubTest.TestFileOfUrl;
var
  Repo, Path: string;
  Line: integer;
begin
  AssertTrue(GitHubFileOfUrl('https://github.com/owner/repo/blob/abc123/src/a%20b.pp#L10-L20',
    Repo, Path, Line));
  AssertEquals('owner/repo', Repo);
  AssertEquals('src/a b.pp', Path);
  AssertEquals(10, Line);
  AssertTrue(GitHubFileOfUrl('https://github.com/o/r/blob/main/README.md?plain=1', Repo, Path, Line));
  AssertEquals('README.md', Path);
  AssertEquals(0, Line);
  AssertFalse('a folder', GitHubFileOfUrl('https://github.com/o/r/tree/main/src', Repo, Path, Line));
  AssertFalse('a pull request', GitHubFileOfUrl('https://github.com/o/r/pull/3', Repo, Path, Line));
  AssertFalse('another host', GitHubFileOfUrl('https://example.com/o/r/blob/main/a.pp',
    Repo, Path, Line));
end;

initialization
  RegisterTest(TGitHubTest);

end.
