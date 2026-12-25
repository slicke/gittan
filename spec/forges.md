# Adding a forge

Read this before adding a service that hosts repositories (GitLab, Bitbucket, Gitea, Forgejo) beside GitHub. github.md describes how GitHub is done, and what the pull request features do with a forge; this file is the contract a new one fills in.

## What a forge is to Gittan

- A forge is a unit of its own in `src/core/` (`gittan.gitlab.pp`, say), with no LCL, beside `gittan.github.pp`. It inherits `TGittanForge` (`gittan.forge.pp`), makes its own kinds of the three jobs, and turns the service's words into `gittan.forge`'s kinds (`TGittanPullState`, `TGittanReviewDecision`, `TGittanReviewVerdict`, `TGittanChecksState`) before they leave the unit. Nothing outside the unit names its class or runs its tool.
- It reaches the service through the service's command line tool (`glab`, say), run with `RunCli` in `gittan.git` (GitHub's `RunGh` is the model: its prompts and update notice off). The tool keeps the user's login; Gittan stores no token.
- Its unit registers it as it loads, and `Gittan.lpr` lists the unit so it is linked:

  ```pascal
  initialization
    RegisterForge(TGittanGitLabForge);
  ```

  From then on everything else follows: a repository whose remote is on the forge gets it (`ForgeClassFor` asks `HostsRemote`), the settings keep its tool's path in an object named after it, the settings dialog's Hosting page has a block for it (its name and its tool's field, under the one switch for every forge), and About lists its tool's version. No unit in `src/ui` needs to change.

## The class

Every method below is abstract in `TGittanForge`; each comment in `gittan.forge.pp` is the authority.

1. `class function Name: string` – how the interface names it ("GitLab"): menus, links, the sidebar, the settings section and the Hosting page's block. Keep it short and stable, since it is the forge's key in settings.json (`hosting.forges.<Name>`).
2. `class function CliName: string` – the tool as found on the search path ("glab"). `FindTool` looks for it.
3. `class function HostsRemote(const AHost: string): boolean` – whether a remote on `AHost` (lower case, no user, no port, from `RemoteHost`) is on this forge: its public host (gitlab.com), and the self-hosted ones its tool is logged in to, read from the tool's own config file the way GitHub's reads gh's `hosts.yml` (`GhHosts`, `GhConfigDir`; read again only when the file changed, `GhLoggedHosts`, since `ForgeClassFor` asks for every remote of every repository). It is called from the snapshot's consumer whenever the remotes change, so it should read a file at most, never run the tool or touch the network.
4. `function Version(out AVersion: string): boolean` – the tool's own `--version`, as "glab 1.45.0".
5. `function PullJob(const ARoot, ABranch, ALogin: string): TGittanPullRequestJob` – the open repository's pull requests (merge requests, on GitLab), see below. Not started.
6. `function ReviewJob(const ARoot, ARepo: string; ANumber: integer): TGittanReviewJob` – one pull request's review threads and conversation. Not started.
7. `function AccountJob(const ARoot: string): TGittanForgeJob` – the user's pull requests across every repository, for the forge view. Not started.
8. `function WebUrl(const ARoot: string; const ATarget: TGittanWebTarget; out AUrl, AError: string): boolean` – the web address of a file at a line in a commit or on a branch, a commit, an issue, or the page that opens a new pull request from a branch (`wtNewPull`: `Branch` as named on its remote, `HeadRepo` the path of the repository it is pushed to, a fork when it is not the forge's own), for the repository at `ARoot`; false with the reason when its remote is not on the forge.
9. `function FileOfWebUrl(const AUrl: string; out ARepo, APath: string; out ALine: integer): boolean` – the reverse, for links in comments: the repository, file and line of an address of a file on the forge; false for any other address.
10. `function PullRef(ANumber: integer): string` – the ref a remote serves the pull request's head at, which `git fetch` fetches to compare with it ("refs/merge-requests/12/head" on GitLab).

Three more have an answer in the base, for a forge whose tool keeps no list of accounts (none, no note, no switch), and a forge overrides them when its tool can be logged in to several:

- `class function Accounts: TGittanForgeAccounts` – the accounts the tool is logged in to, a host and a login each, the active one per host marked, read from the tool's own files without running it, since the window asks on every activation and every minute (`CheckAccounts`). GitHub reads gh's `hosts.yml` (`GhAccounts`), again only when the file changed. Keep it cheap and main-thread. The forge view restores the user's picture kept from the last start only for an active account listed here, with no `AccountsNote`, so a forge that lists none shows the user once its first job has answered.
- `class function AccountsNote: string` – why the tool would not use the account picked, when something outside its login decides (gh with `GH_TOKEN` in the environment); empty otherwise. The Hosting page shows it in place of its own note.
- `function SwitchAccount(const AHost, ALogin: string; out AError: string): boolean` – makes ALogin the tool's active account on AHost, for the tool everywhere (`gh auth switch --hostname --user`). It runs the tool and waits.

One more has the base's answer (none) for a tool that needs nothing:

- `class function CliAllows(const AArgs: array of string; out AReason: string): boolean` – whether an extension may run the tool with these arguments (`Gittan.forge.cli`, `forgeRun`): the commands that read and change what is on the forge with the user's account, never what runs another program, reads or writes a local file or works in a local clone. The base allows nothing, so a new forge's tool is closed to extensions until its class lists what is safe. GitHub's (tested in `tests/testgithub.pp`) allows api, pr, issue, repo, run, workflow, release, search, label, status and cache, without pr checkout/create (create may push the branch), repo clone/create/sync/set-default/deploy-key/rename (rename rewrites the clone's remote), run download and release create/upload/download, the subcommand being the first argument that is no flag, past `--repo`/`-R` and its value (any other flag before it is refused, so `pr -R o/r checkout` is a checkout), and refuses `--input`, `--body-file`, `--notes-file`, `--output`, `--dir`, `--clobber`, `--clone`, `--remote`, `--checkout`, `--web`, `--editor`, `--template-file`, `--env-file`, `--show-token`, `--exec`, `--attach` and `--worktree`, `-F` outside api and workflow (where a `key=@file` field is refused, after `-F`, `--field` or `-F` in a run of short flags: `-iFkey=@file`), `-O`, `-D`, `-e` and `-w` (but in run list, where it is `--workflow`), alone or anywhere in a run of short flags of any length (up to a flag that takes a value in every command, `-q`, `-t`, `-X` and the like, or an `=`, the rest being its value), and in one subcommand alone `-d`/`--delete-branch` of pr merge and pr close (it deletes the local branch; `-d` is `--draft` elsewhere), `-c`/`--checkout` of issue develop and `-o`/`--output` of repo read-file; any command not listed (alias, extension, config, auth, browse, gist, or a name gh would take for the user's alias or extension) is refused.
- `ForgeTool(AForge, AHosting, APath)` (a function of the unit, not of the class) – the tool the forge's features run, the one rule `App.ForgeCli` and the extensions share: '' for no forge or while hosting is off, else the settings' path ('' when no file is there, rather than another tool in its place; a bare name is looked up with `FindTool`), else `FindTool` of `CliName`.
- `class function CliEnv: TStringArray` – the tool's environment when it runs for the forge's own jobs and for an extension (`Gittan.forge.cli`, `Gittan.forges.<CliName>.run`), "NAME=value" each: its prompts and its update notice off (GitHub's `GH_PROMPT_DISABLED=1`, `GH_NO_UPDATE_NOTIFIER=1`, which `RunGh` takes too).

A registered forge reaches the extensions with no more code: `Gittan.forges.<CliName>` (`Gittan.forges.glab`), `@forges <name>` in a manifest, and `Gittan.forge` resolving it from a repository's remotes (spec/extensions.md). Its tool's output is its own, so an extension reads `Gittan.forge.info().name` before it parses it.

Two more have the base's answer and a forge overrides them to shape the forge view's filters:

- `class function Filters: TGittanForgeFilterDefs` – the filters the view offers on its two lists, each a key (kept in the settings, lower case, no comma), a caption, a group (the chip whose menu lists it: `fgReview`, `fgChecks` or `fgMore`, or one of the forge's own; '' for a chip of its own), the sections it is for and a `Passes` test over a `TGittanForgePull` and a `TGittanFilterContext` (the time, the attention reasons, the ignored checks). The base's `StandardFilters` fit every forge; a forge with a notion of its own (a pipeline, an approval rule) adds a def with a test of its own, in a standard group or one of its own, or leaves out one that means nothing on it. The view keeps the filters on by key under the forge's section, so a key must stay stable.
- `class function Presets: TGittanForgePresets` – named sets of those filters, a section each (`StandardPresets` in the base); the user's own are kept beside them in the settings.

Two more are for acting on a pull request, which the base cannot (no menu items then), and a forge overrides them when its tool can:

- `class function HasPullActions: boolean` – whether `ActionJob` gives a job; the menus offer the actions only then.
- `function ActionJob(const ARoot, ARepo: string; ANumber: integer; AAction: TGittanPullAction; const AText: string): TGittanPullActionJob` – a job that does one `TGittanPullAction` (approve, request changes, comment, merge with a merge commit, squash, rebase, mark ready for review) to pull request ANumber of ARepo ("owner/name"), with AText as a review's words; fill in `Ask` (false with the tool's words in AError). GitHub's is `gh pr review` with `--approve`, `--request-changes` or `--comment` and `--body`, `gh pr merge` with `--merge`, `--squash` or `--rebase`, and `gh pr ready`, always with `--repo` (`GitHubPullActionArgs`, tested). `PullActionDone`, `PullActionIsReview` and `PullActionMerges` describe an action for the views.

Four more are for opening a pull request in Gittan; without them (the base) Create Pull Request opens the `wtNewPull` page:

- `class function CanOpenPulls: boolean` – whether `NewPullJob` gives a job.
- `class function PullTemplates: TStringArray` – where a repository keeps the text a new pull request starts with, paths from its root in the order they are looked for, case ignored.
- `function PullRepoUrl(const ARoot: string; out AUrl, AError: string): boolean` – the address of the repository a pull request from the clone goes to, the parent of a fork when the tool says so.
- `function NewPullJob(const ARoot: string; const ANew: TGittanNewPull): TGittanNewPullJob` – a job that opens it; fill in `Ask` (the number and the address, or false with the tool's words).

Three more are for the checks that fail; without them (the base) the panel has no Checks tab and the menus no Show Failing Checks:

- `class function HasCheckLogs: boolean` – whether `ChecksJob` and `RerunJob` give jobs.
- `function ChecksJob(const ARoot, ARepo: string; ANumber: integer): TGittanChecksJob` – a job that reads the failing checks of a pull request with their logs; fill in `Ask`. A check whose log cannot be read has the reason in its own `Error`; the job's is for the checks themselves. Pass each log through `CleanCheckLog` (`gittan.checklogs`), and leave `Run` empty for a check the forge cannot run again.
- `function RerunJob(const ARoot, ARepo: string; const ARuns: TStringArray): TGittanRerunJob` – a job that runs the failed jobs of these runs again; fill in `Ask`.

In `ChecksJob`, `RerunJob` and `ActionJob`, and in `ReviewedJob` below, `ARepo` may have the host in front (`HostedRepo`: "host/owner/name"), since a pull request need not be on the host the clone's tool would pick. `ChecksJob`'s `Ask` also gives the head the checks ran on, asked for together with them.

Two more are for Show Changes Since My Review, which is not offered without them:

- `class function KnowsReviewed: boolean` – whether `ReviewedJob` gives a job.
- `function ReviewedJob(const ARoot, ARepo: string; ANumber: integer): TGittanReviewedJob` – a job for the commit the pull request was at when the user last reviewed it, and its head now; fill in `Ask`, which also calls `SetBaseMoved` when the base branch was changed or rewritten after the review. The remote must serve that commit by its id, since a force push leaves no ref to it.

A job takes what it needs from the forge (the tool's path, the name) when it is made, never the forge itself: the settings may change, and the forge be freed, while it runs.

## The jobs

Each is a thread (`TGittanJob`); the base class runs the steps, filters and reports, and the forge fills in only what talks to the service. Read the base's comments before writing one.

- `TGittanPullRequestJob` – fill in `AskBranchPull` (the pull request of the checked-out branch; false for none, which is no failure), `AskOpenPulls` (the repository's open ones; false with the message, such as not logged in), `AskReviewPulls` (the open ones whose review is asked of the user or a team of theirs) and `AskLogin`. The base filters out what the user has reviewed (`WithoutReviewed`) and finds the branches gone from the remote.
- `TGittanReviewJob` (`gittan.reviews`) – fill in `Ask`: the threads (`TGittanReviewThreads`, with their file, line, side, resolved and outdated), the conversation (`TGittanPullNotes`) and the head commit. A forge without threads on lines gives the comments as notes.
- `TGittanForgeJob` – fill in `Ask`: the login (and `AvatarUrl`, the address of the user's picture when the forge gives one, which the base fetches over HTTP without the tool's token; a forge whose pictures need it leaves it empty and the view shows the initial), the user's open pull requests and the ones asked of them, as `TGittanForgePull`s, each with its `Repo` (the forge's path of it, "group/sub/project" on GitLab; `RemoteUrlsHold` matches it against a clone's remotes), the review decision, the checks as one word (`Checks`) and, when the service names them, by name (`CheckList`, so the user can ignore one), the latest review of each reviewer (`Reviews`), the names a review is asked of now (`RequestedOf`), the user's own verdict (`MyReview`: an approval or a request for changes that still stands, not a comment after it), whether they are asked in person (`Requested`) and whether someone else has answered (`Feedback`). The base drops what is no longer open (`OpenPulls`) and what the user has reviewed (`StillToReview`), and finds local clones.

Fields a service does not have stay at their defaults (`rdNone`, `chkNone`, `False`); the views leave out what is not there.

## Tests

Write the parsing as plain functions of the tool's output (JSON, mostly) and test them in `tests/test<forge>.pp`, as `tests/testgithub.pp` does with canned answers: the pull requests, the review threads, the account query, errors, `HostsRemote` and the parsing of the tool's hosts file, `WebUrl`'s arguments and `FileOfWebUrl`. Add the unit to `tests/gittantests.lpr`. No test runs the tool or goes to the network. `tests/testforge.pp` registers a stand-in forge on example.org to test how a repository's remotes pick a forge; a test that needs another forge can do the same.

## Still to do when a second forge arrives

- The forge view shows one forge, the first registered that is on and whose tool is found; its filters, presets and ignored checks are already kept in each forge's own object (`ForgeValue`), the attention reasons and the orders in `hosting`, for every forge. With two forges on, it needs a way to show the other's pull requests, a switch in its head or tabs of its own.

- `ForgeClassFor` takes the first forge that hosts one of the remotes, the remotes in git's order. A repository with remotes on two forges gets the first; a setting per repository may be wanted then.
- The texts of the pull request features name the forge through `Name`; check that none of them says something only true of GitHub ("gh", "GitHub Actions") for the new one.
