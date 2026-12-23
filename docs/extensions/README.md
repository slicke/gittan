# Writing a Gittan extension

An extension is one JavaScript file in Gittan's extensions folder: `~/.config/Gittan/extensions` on macOS and Linux, `%LOCALAPPDATA%\Gittan\extensions` on Windows (Extensions > Open Extensions Folder opens it). Gittan loads every `.js` file there when it starts, and Extensions > Reload Extensions loads them again after an edit. The Extensions page of the settings lists them, turns one off, and shows the fields an extension declares.

The file starts with a manifest in a comment:

```js
/*
@name Commit Lint
@copyright (c) Your Name
@version 1.0
@description Keeps commit subjects short.
@perms data
*/
```

`@perms` names what the extension needs beyond what every extension may do: `data` to read the repositories (`Gittan.repo`, the files and their content, and the full payload of an event), `net` for `Gittan.net.fetch`, `exec` for `Gittan.git.run` and `Gittan.exec.run`, `forge` for the forge's tool with your account (`Gittan.forge`, `Gittan.forges.gh`), `fs` for files outside the repositories (`Gittan.fs`, in the paths of `@paths`, below), `settings` for `Gittan.app.setting`. Gittan asks you once per file, and again when the file changes or a module in a subfolder does (a module runs with the permissions of the file that imports it), or when a link on the way to a path of `@paths` leads elsewhere than it did (until then `Gittan.fs` refuses every call). A no is not kept: the file is skipped and asked about again at the next load. Dialogs, cards, commands, timers and the extension's own storage and settings page need no permission.

A namespace whose permission is not granted is not there: without `fs`, `Gittan.fs` is `undefined`, and `Gittan.fs.readText(...)` throws a TypeError. When the file uses one that its `@perms` leaves out, Gittan says so as it loads the extension ("Journal uses what it does not ask for", with `Gittan.fs needs fs`), shows it on the Extensions page, and adds it to the error when such a call then fails. Code that uses a namespace only when it is there, after `typeof Gittan.net`, `Gittan.net?.` or `Gittan.permissions.has("net")`, is left alone. The check reads the file's text, so a mention in a comment counts too.

`@repos` keeps an extension to some repositories; without it, it runs for every one. It takes patterns separated by commas, on one line or several. A pattern that starts with `/`, `~`, a drive or `\\` is the root of a repository (`~/work/*`, `C:\src\app`); any other is compared with the repositories' remotes, written as host and path (`github.com/you/*`, `gitlab.example.org/team/app`; a URL such as `git@github.com:you/app.git` works too). `*` and `?` are wildcards. A repository is in when its root or one of its remotes matches. Out of it, the extension's listeners are not called and its commands are not in its menus or the command palette:

```js
/*
@name Ticket Ids
@perms data
@repos github.com/acme/*, ~/work/legacy-app
*/
```

`@forges` keeps it to the repositories on some forges, by name (`@forges github`): a repository whose remotes are on another forge, or on none, is out of it, and in the GitHub view its tabs and commands show only when the view is GitHub's. An extension that runs `gh` says `@forges github`, so it never runs gh for a repository on GitLab. An unknown name keeps the file from loading.

`@repos` and `@forges` pick where the extension acts; they are not permissions. A timer or a command's own code can still read the repository shown, as far as `@perms` lets it.

The scripts run in quickjs-ng (ES2023, with `fetch`-like networking, timers, `console`, `import` of modules from subfolders of the extensions folder, and top-level `await`). A module may also `import Gittan from "gittan"`, or its parts by name (`import { git, ui, forges } from "gittan"`); it is the same object as the global `Gittan`. `gittan.d.ts` beside this file describes the `Gittan` object for an editor's completion.

## Commands

```js
Gittan.commands.register({
  id: "shortlog",
  title: "Who Wrote What",
  where: ["menu", "file"],      // the Extensions menu (and the command palette), the file tree's popup, "editor" for the editor's
  run: function (ctx) {         // ctx: {repo, path, line, selection}, see below
    Gittan.git.run(["shortlog", "-sn", "HEAD"]).then(function (r) { Gittan.ui.alert(r.stdout); });
  }
});
```

`ctx.path`, `ctx.line` and `ctx.selection` need the `data` permission; without it they are not there.

In the GitHub view's own Extensions menu, `where: "forge"`; such a command gets `{forge, login}`: the forge's name and, with the `forge` permission, your login on it.

## Events

```js
Gittan.on("commit.before", function (p) {       // {repo, message, paths, amend}
  var subject = p.message.split("\n")[0];
  if (subject.length > 72) return "The subject is " + subject.length + " characters; keep it under 72.";
});
Gittan.on("push.after", function (p) {          // {repo, ok, error, kind}
  if (p.ok) Gittan.ui.setStatus("Pushed", 5);
});
```

Without `data` a listener gets only `ok`, `kind`, `mode`, `amend` and `submodulesOk`, so a lint that reads the message needs it. `pull.after` has `submodulesOk` false, with the reason in `submoduleError`, when the pull went well (`ok`) and the submodules it moved could not be updated, and also when it left some as they were since they moved meanwhile, whose paths are in `submodulesStale`. The events are `repo.opened`, `repo.changed`, `commit.before`, `commit.after`, `push.before`, `push.after`, `pull.before`, `pull.after` and `unload`. A `before` listener stops the action by returning `false`, a string with the reason, or `{cancel: true, message: "..."}`; Gittan shows the reason in a banner. A listener that throws stops nothing, and a returned promise is not waited for. `unload` comes before a reload and as Gittan quits, when the window is already gone: it may save to `Gittan.storage`, but a dialog or a notice shows nothing then.

## The repository

```js
var s = Gittan.repo.snapshot();     // branch, head, ahead, behind, files, stashes, recent commits, refs
var files = Gittan.repo.files();    // [{path, kind, added, deleted, binary, staged, unstaged}]
var text = Gittan.repo.fileText("README.md", "HEAD");   // the work tree's version without a ref
var diff = Gittan.repo.diff("src/main.pp");
Gittan.repo.recent(5).forEach(function (c) { console.log(c.short, c.subject); });
```

These need `data`. Every call takes the repository shown; pass `{repo: "/path/to/other"}` as the last argument for another tab's.

The calls wait for git, and Gittan's window waits with them. For a file that may be long, `diffAsync`, `blameAsync` and `fileTextAsync` take the same arguments and give a promise, with git run in a thread of its own:

```js
Gittan.repo.blameAsync("src/big.pp").then(function (text) { if (text !== undefined) { /* porcelain blame */ } });
```

## The window

```js
Gittan.ui.notify("Title", "a note for a few seconds");
Gittan.ui.error("Title", "stays until closed");
Gittan.ui.setStatus("in the status bar", 10);
Gittan.ui.openFile("src/main.pp", 120);
Gittan.ui.addCard({path: "src/main.pp", line: 120, title: "Note", text: "Markdown **body**", severity: "note"});
Gittan.ui.clearCards();
```

The dialogs wait for an answer, and the script with them:

```js
Gittan.ui.alert("a message with OK");
if (Gittan.ui.confirm("Yes or no?")) { /* ... */ }
var name = Gittan.ui.prompt("Branch", "Name of the branch:", "feature/");   // "" when cancelled
var pick = Gittan.ui.select("Remote", "Push to:", ["origin", "upstream"]);  // the index, -1 when cancelled
var i = Gittan.ui.message({
  title: "Push to main?",
  text: "main is protected in this repository.",
  kind: "warn",                       // "info" (the default), "warn", "error" or "question"
  buttons: ["Push Anyway", "Open Pull Request", "Cancel"],
  default: 1,                         // Return presses it; the first button when left out
  cancel: 2                           // Escape and the close box press it
});
```

`message` gives the index of the button pressed, or -1 when the dialog was closed without one (no `cancel`). Without `buttons` it has OK alone, and `Gittan.ui.message("text")` is the same as `{text: "text"}`. It takes up to six buttons, each with a label; a shape it cannot show (an unknown kind, an empty label, an index that is no button's) throws instead of opening the dialog. `title` heads the text (the extension's name when there is none), and a dim line beside the buttons, with a puzzle piece, says which extension it is from. The buttons are placed the way the system places them, so the default one may not be where it is in the list.

A card sits under the line in the change view, like the AI review's, while the work tree is what is compared. It goes to the shown repository; a command that answers later gives `repo: ctx.repo` to `addCard` and `clearCards`, so the card lands in the repository it ran in even after another tab was picked. `clearCards()` without one clears every repository's.

## Storage and settings

```js
Gittan.settings.define([
  {key: "url", type: "string", label: "Webhook URL", default: "", note: "Posted on every push."},
  {key: "loud", type: "bool", label: "Say it loud", default: "1"},
  {key: "mode", type: "choice", label: "Mode", options: ["quiet", "normal"], default: "normal"},
  {key: "max", type: "number", label: "Max lines", default: "20"}
]);
var url = Gittan.settings.get("url");             // what the settings page holds, else the default
Gittan.storage.setJSON("seen", {at: Date.now()}); // the extension's own values, kept in settings.json
```

A value may hold anything, line ends included. A key tells case, as a JavaScript object's does (`Token` and `token` are two keys), and is not empty and has no line end, tab or other control character; `get`, `set` and `define` throw on another.

## Programs and the network

```js
Gittan.git.run(["log", "--oneline", "-n", "5"]).then(function (r) { /* r.ok, r.status (the exit code), r.stdout, r.stderr */ });
Gittan.exec.run("make", ["-n", "all"]).then(function (r) { ... });
Gittan.net.fetch("https://example.com/hook", {method: "POST", body: JSON.stringify(p), headers: {"Content-Type": "application/json"}})
  .then(function (res) { return res.text(); });
```

A program that runs longer than ten minutes, or writes more than 32 MB, is stopped, and so is one still running when the extensions are reloaded: the result then has `ok` false, `status` -1 and the reason in `stderr`.

These run off the main thread and come back as promises. A script that runs for 10 seconds without returning is stopped; waiting for a promise does not count.

## Files

With `fs`, an extension reads and writes files outside the repositories, but only in the files and folders its `@paths` names. Gittan lists them when it asks for the permission, so you see where it may write before you say yes.

On Haiku and FreeBSD every call of `Gittan.fs` is rejected. There Gittan cannot hold a folder open while it works in it, so another program could put a link in place of a folder between the check of a path and the write, and the write would land outside `@paths`.

```js
/* @name Daily notes
   @perms fs
   @paths ~/notes */
Gittan.fs.mkdir("~/notes")           // nothing when it is there already
  .then(function () { return Gittan.fs.appendText("~/notes/log.md", "- started\n"); })
  .then(function () { return Gittan.fs.readText("~/notes/log.md"); })
  .then(function (text) { Gittan.ui.setStatus(text.length + " characters of notes"); })
  .then(function () { return Gittan.fs.list("~/notes"); })  // once the folder is there
  .then(function (entries) { /* [{name, dir, link, size, modified}], by name */ });
Gittan.fs.stat("~/notes/x.md");      // {dir, file, link, size, modified}, null when nothing is there
Gittan.fs.exists("~/notes/x.md");    // true or false
Gittan.fs.mkdir("~/notes/2026/12");  // the folders on the way too
Gittan.fs.remove("~/notes/old.md")   // a file, a link or an empty folder
  .catch(function (e) { /* rejected when nothing is there */ });
```

`@paths` takes patterns separated by commas. For more lines, start each with `@paths` of its own: a line without it is not read as more of them.

```js
/* @perms fs
   @paths ~/notes
   @paths ~/journal, ~/drafts */
```

Each pattern is absolute or starts with `~`, the home folder. A pattern names a file or a folder and everything in it, and `*` and `?` are wildcards (`*` also matches across folders: `~/notes/*.md` takes the `.md` files in subfolders too). A pattern cannot hold `*/`, which ends the comment the manifest is in (`~/a/*/b`): such a file does not load. `~/a/*b` takes those files, and `~/a/xb` as well. `fs` needs `@paths`. An extension that should reach the home folder and everything in it says `@paths ~`; one that should reach every file says `@paths /` (on Windows a drive, such as `@paths C:\`), and the question names that. `@paths` names at most 16 patterns, so the question fits on the screen; for more, name a folder they share.

A pattern followed by `(read)` may only be read: `readText`, `list`, `stat` and `exists` work there, while `writeText`, `appendText`, `mkdir` and `remove` are rejected with "may only be read". The question marks such a path as read only.

```js
/* @perms fs
   @paths ~/notes, ~/.config/someapp (read) */
```

A folder without the mark inside a read-only one may still be written. `samples/commit-journal.js` writes each commit to `~/notes` and reads your name from `~/.gitconfig`, which it may only read.

A path given to `Gittan.fs` is absolute or starts with `~`. Before it is checked, Gittan follows every symbolic link on the way and takes `..` back over the real folder, so a link inside `~/notes` that leads elsewhere cannot be used to get out. `remove` takes a link itself, not what it leads to, a path with a separator after it (`~/notes/old/`) only when it is a folder, and `stat` says `link: true` for a link whose own name is in `@paths`, wherever it leads (so does `exists`, though `read` of one that leads out of `@paths` is refused); a pattern that names a link covers the link and where it leads. On Windows `\` and `/` both separate folders; elsewhere `\` is part of a name. A network path (`\\server\share\...`) is refused unless a pattern is on that share. `appendText` makes the file when it is not there, and two appends at once both land. Text is read and written as UTF-8, and `readText` reads at most 32 MB. Every call comes back as a promise and is rejected with an `Error` that says what is wrong: outside `@paths`, nothing there, a folder where a file was expected, a FIFO or a device where a plain file was expected, a file that has a hard link elsewhere, which is neither read nor written (that name may be outside `@paths`), a folder that cannot be read. `stat` and `exists` take the name as it is: `*` and `?` in it are no wildcards. A reload, or a permission taken back on the Extensions page, waits for a file operation that has begun however long it takes (after 30 seconds it looks again every second), also one that is still following the links of its path, and one not yet begun is rejected, so nothing an old load wrote lands afterwards.

What is in a `.git` folder can be read like any other file, but written, made or removed only when the pattern itself names `.git` (`~/kod/app/.git/hooks`), as git runs the hooks and the programs its config names. The same goes for a git directory under another name, such as a bare repository or one made with `git init --separate-git-dir`: the pattern has to name that folder. The question for the permission says so when a pattern does, or when one takes in git's config or a shell's startup file in the home folder.

Gittan's own folder, the one with settings.json, state.json and the extensions folder, cannot be reached at all, not even read, whatever `@paths` says. The permissions you granted are kept there, and so is the git Gittan runs.

`fs` does not make the other permissions smaller. An extension with `exec` can run any program, and so reach any file, whatever its `@paths` says. Ask for `fs` instead of `exec` when files are all an extension needs.

## The forge

With `forge`, an extension runs the forge's own tool (gh for GitHub), logged in as you, without `exec`:

```js
Gittan.forge.info();          // {name: "GitHub", cli: "gh", ready, reason, accounts: [{host, login, active}]}, null on no forge
Gittan.forge.cli(["pr", "list", "--json", "number,title"]).then(function (r) { /* as git.run's */ });
Gittan.forges.gh.run(["api", "user"]);      // gh, and only where the forge is GitHub
```

The forge is the one of the repository named (`{repo: ctx.repo}`), else the GitHub view's while it is shown, else the shown repository's; `{forge: "GitHub"}` names one. It is looked up at each call, so code that awaits between calls names its forge or repository (`{forge: ctx.forge}` in a tab, `{repo: ctx.repo}` in an operation) and does not change course when the user closes the view meanwhile. The tool runs in that repository, or your home folder for the view. `Gittan.forge.cli` runs whichever forge's tool that is, so code that reads its output should look at `info().name`; `Gittan.forges.gh.run` refuses (the promise is rejected) where the forge is not GitHub, with the reason, as it does when GitHub is turned off in the settings or gh is not found. The tool can do whatever your account may on the forge, which is why `forge` is asked for, but nothing on your computer: for gh only `api`, `pr`, `issue`, `repo`, `run`, `workflow`, `release`, `search`, `label`, `status` and `cache`, without what works in a local clone or with local files (`pr checkout`, `pr create`, `repo clone`, `repo rename`, `run download`, `release upload`, `pr merge --delete-branch`, `issue develop --checkout`, `--worktree`, `--body-file`, `--attach`, `--input`, `api -F key=@file`...) and without `--web` (`-w`) or `--editor`; the subcommand comes first, after `--repo` alone (`["pr", "--repo", "o/r", "list"]`); anything else (an alias, a gh extension, `config`, `auth`, `gist`) is rejected with the reason. For more, ask for `exec` and run `Gittan.exec.run("gh", ...)`.

## The GitHub view

An extension can add a tab to the GitHub view, after Batch:

```js
Gittan.forgeTabs.register({
  id: "waiting",
  title: "Waiting",
  description: "Your pull requests with no update in two weeks.",
  render: async function (ctx) {               // ctx: {forge, login (with forge)}; as the tab is shown, on Refresh and for another account
    return {
      text: "",                                // a paragraph over the rows
      rows: [{title: "acme/app#12 Fix", detail: "Updated 2026-09-01", tag: "draft", severity: "warn",
              url: "https://github.com/acme/app/pull/12", actions: [{id: "nudge", title: "Nudge"}]}],
      empty: "Nothing waits."                  // when there are no rows
    };
  },
  action: async function (id, row, ctx) { }   // a row's pill; return a model ({text: ""} clears the tab), or nothing to render again
});
```

A row opens its `url` in the browser (http and https only; another link is dropped), or its `repo` (a root) in Gittan. `severity` is `info`, `ok`, `warn` or `error`. A throw or a rejected promise shows its message on the tab.

And an operation to the Batch tab, which runs once for each repository picked there, in turn:

```js
Gittan.batch.register({
  id: "open",
  title: "Open on GitHub",
  description: "How many pull requests are open in each.",
  run: async function (ctx) {                  // ctx: {repo, name, forge, login}; repo and name with data, exec or forge, login with forge
    var r = await Gittan.forges.gh.run(["pr", "list", "--json", "number"], {repo: ctx.repo});
    if (!r.ok) return {text: r.stderr, severity: "error"};
    var n = JSON.parse(r.stdout).length;
    return n ? n + " open" : null;             // a string, {text, severity, url}, or null (false, 0, "") for nothing to say
  }
});
```

A repository the extension does not run for (`@repos`, `@forges`) is left out and named as such. `samples/forge-overview.js` has a tab, an operation and a command of the view.
