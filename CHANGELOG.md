# Changelog

## Unreleased

### Added

- Branch > Create Pull Request... asks for the title, the description, the branch to go into and whether it is a draft, and creates the pull request on GitHub without leaving Gittan. A branch with one commit starts with that commit's message, and the repository's pull request template is filled in. The description is Markdown, and Preview (Cmd+Shift+V on macOS, Ctrl+Shift+V elsewhere) shows it drawn. If GitHub refuses it, what you wrote is still there when you try again. Continue on GitHub in the dialog opens the web page as before.
- Home shows the repository's README under "Working tree clean" while there are no changes to list: the Markdown README at the root, else in `.github` or `docs`. Links to files in the repository open in Gittan. Settings > Tools > Show the README on Home turns it off.
- The Markdown and HTML preview and the README on Home show images from the web once you allow it for the repository. A banner asks the first time a page has any, and names the servers; Repository > Allow Web Content changes the answer. The images are fetched over https in the background each time the page is opened, and drawn as they come. A `<picture>` shows its image for the dark or the light appearance, and an image is as wide as its `width` says. The preview of a pull request's description and of a review shows them too, unless you said no for the repository.
- An image in a pull request's conversation or in a review comment is a link that opens it in the browser, where it was only its description.
- View > Failing Checks, and Show Failing Checks in a pull request's menu, show the logs of the checks that fail in the panel under the editor, one check at a time and ending at the error. Cmd-click (Ctrl-click elsewhere) a file and line in the log to open the file there. Re-run Failed has GitHub run the failed jobs again, and Open Log opens the check's page in the browser.
- Show Changes Since My Review in a pull request's menu shows only what is new since you last reviewed it, also after a rebase or a force push, without what came from the branch it goes into. When you compare with a pull request that has changed since your review, a banner offers the same. After a rebase this needs git 2.38 or later; an older git shows the base branch's changes too, and says so.

### Changed

- Approve, Request Changes and Comment on a pull request ask for the text in a field of several lines with a Markdown preview, instead of a single line. Cmd+Return (Ctrl+Return elsewhere) sends it. If it cannot be sent, or you cancel, the text is there the next time you do the same on that pull request.
- The output of a commit or push hook, and of a command on the Commands page, can be selected and copied: drag, double click a word or a path, triple click a line, then Cmd+C (Ctrl+C elsewhere), or right click for Copy, Copy All and Select All, also while it runs. A line too long for the panel goes on in the next row, where it was cut.

### Fixed

- A triple click in the terminal selects the line.
- An OpenRaster or LazPaint image that says it is small but holds a huge picture is no longer opened, which could take all of the memory.

## 2.0 (build-150, 2026-12-23)

### Added

- The Repository page shows the activity: a bar for each week of the last half year with the commits made in it, or since the first commit in a younger repository. The week under the mouse is named with its commits, and a click on it opens the commit graph with that week's commits.
- A picture at `.gittan/icon.png` (or `icon.jpg`) takes the place of the repository's initial in the status bar's tile. It is a PNG or JPEG of at most 64 KB; see the `.gittan` folder's documentation.
- A commit that leaves nothing to commit gets a short check mark after "no changes" in the Commit section's header, drawn in and faded out. With Reduce motion on (Animation effects off on Windows, animations off on GTK) it shows still for a moment instead.
- A terminal under the editor on macOS, Linux and Windows (PowerShell): View > Terminal (Cmd+J on macOS, Ctrl+J elsewhere) opens your shell in the repository's folder, with colors, full-screen programs such as vim and less, scrollback, selection and copy and paste. The button in the corner of the status bar shows and hides it.
- In the terminal, a file's name, a commit's id and a web address are underlined under the mouse, and a click with Cmd (Ctrl on Linux and Windows) opens them: the file in Gittan at the line a compiler, grep or a stack trace wrote after it (`src/a.pp:12:5`, `a.pp(12,5)`), the commit against its parent, the address in the browser. Hyperlinks a program makes itself (`ls --hyperlink`, `gh`) work the same way.
- View > Git Log lists every git and gh command Gittan runs in the repository, in a tab beside the terminal: when it ran, how long it took and the command as you would type it, with a red dot when it did not end with 0. A click on a row shows where it ran, its exit code and what it wrote; Copy copies the command, with every setting Gittan gave it, to run it yourself. A password in an address is hidden.
- Edit > Find in Repository... (Cmd+Alt+Shift+F on macOS, Ctrl+Alt+Shift+F elsewhere) searches every file of the repository for a text, in a Search tab beside the terminal: the hits are listed under their files as you type, with the match marked, and a click shows the file at that line. Switches beside the field match the case, whole words only or a regular expression. Untracked files are searched too; ignored and binary files are not. A text selected in the editor is searched for at once.
- The color themes of VS Code, VS Code Insiders, VSCodium and Cursor, those that come with the program and those you installed, are listed under View > Syntax Theme and in the settings beside Gittan's own. A theme colors the code in the appearance it is made for, a dark one in dark mode, and Gittan's default theme colors it in the other; the menu greys out the themes that do not fit the current appearance.

- Commit > Compose Commits... lays the changes out as the commits they will become before any is made: a list of commits with their messages, and for each the changes it takes. A changed file is listed block by block, so a fix and a refactoring in the same file can go into different commits; move a change to another commit, or to a new one, with Move To or by dragging it onto the commit. The dialog first asks how to start (split by hand, one commit per file, or let the agent suggest), and its commits are steps: one is checked off once it has a message, Next goes to the next one that lacks its message, and the last step sums up what will be made. Commit All makes the commits from the top, and Show in Commit Section puts one of them in the Commit section to look at in the change view first. The Commit section has Compose... for it beside Amend.
- VoiceOver on macOS reads the Commit and Compose buttons as buttons, with their caption and what their tooltip says, and presses them. Before, they and the rest of the window were hidden from it below the window itself.
- A syntax theme of Gittan's own under View > Syntax Theme and in the settings: Gittan, in the colors of the new icon, with red and green left to the diff.

- On macOS the Dock shows how far a fetch, pull, push or clone has come, with a bar along the bottom of Gittan's icon, while it runs, also with Gittan in the background or its notice closed. When several repositories transfer at once it shows the one that has come least far. On Windows the taskbar button shows the same.
- When a fetch, pull, push or clone that showed its notice ends while Gittan is in the background, the system says so in a notification, with the reason when it failed. macOS asks once whether Gittan may; on Windows the taskbar button flashes as well.
- Extensions can read and write files outside the repositories with the new `fs` permission and `Gittan.fs`, but only in the files and folders their `@paths` names; a path marked `(read)` may only be read, and what is in a `.git` folder is written only when a path names it. Gittan lists those paths when it asks you for the permission, follows symbolic links before it checks a path, and shows the paths on the Extensions page of the settings. `Gittan.fs` is not available on Haiku and FreeBSD.
- A message from an extension in the banner has the extension's puzzle piece in place of the round icon, so it does not pass for one of Gittan's own, and a note from `Gittan.ui.notify` starts with the extension's name.
- The count of older messages in the banner, "+2", is a button: it lists them under the message in view, where a click shows one, its cross closes it, and Close All closes them all.
- A file in UTF-16 or UTF-32, which git calls binary, is shown as a text diff in the change view, with its encoding in the header. For any other binary file the header has Show as Text, which shows it as UTF-8 text with stray NULs and other control characters drawn as symbols (␀); Show as Binary goes back. Such a file cannot be edited or discarded block by block from there.
- When an extension uses something its permissions do not cover, such as `Gittan.fs` without `fs`, Gittan says so as it loads it and on the Extensions page, and the error when such a call fails says which permission is missing. An unhandled error in an extension's promise names the extension, and an extension's errors at the start are no longer lost when the repository opens.

### Changed

- A pull updates the submodules it moves, those that were at the commit the repository recorded for them, and checks out those it adds, so they no longer show as changed after it. A submodule you moved yourself stays where it is.
- A submodule that a pull or checkout in a terminal left at an older commit than the one recorded shows with a plain folder icon as "3 commits behind the recorded commit" with a Catch Up button (Catch Up All in a banner when there are several). The summary's header counts it as behind rather than changed, and it is not ticked to commit, since committing it would move it back.
- Asking the agent which files hold something moved from the filter field over the file tree to the Search tab of the panel under the editor: the sparkle is in its field, Cmd+Return (Ctrl+Return elsewhere) asks too, and AI > Ask Which Files... opens it. The files it names are listed there with its reason for each, and stay until you search again, where before they dropped from the filter field and closed at the first click outside. The filter field only filters the files now.
- The Project page of a Lazarus project says which packages are behind their remote, and how many commits each one moved since the last tag; a click on a move lists those commits on the submodule's page. The title, version and units are on one line, a column with nothing in it is not shown, and the changes and buttons, for every kind of project, stand beside their row rather than at the window's right edge.
- The Project page of a Lazarus project says when the program was last built and how large it is, and lists the packages in the repository that the required ones need in turn.
- Back from a submodule's page returns to the page it was opened from.
- The Submodules section in the sidebar is easier to read: the folder all submodules are in is left out of the rows, and what the remote has that you lack stands in a pill at the right edge. The tooltip has the whole path.
- The cards of a pull request's conversation on Home are easier to read: each starts with its author's tile, a quote or a note has one bar in its color beside it, and what a review bot folds away shows how severe it is in color. Only an approval or a request for changes has a colored edge.
- Fetch in the list under the status bar's "Up to date" says when the remote was last checked, and comes first when there is nothing to pull or push.
- The tiles on the Repository page say what is going on: the commits of the last week, how many branches are merged into the default branch, the newest tag's age, the lines in all files, and, in amber, how many submodules are behind their remote. A tile that can be clicked has a chevron in its corner. The date of the first commit and the size of the objects moved up beside the path, and a repository with one author no longer shows a bar of 100 % for them.
- The composition on the Repository page is one bar split between code, tests, documentation and configuration, with their files, lines and shares close together under it. In a wide window the remotes and the contributors are beside it instead of under it.
- A click on "1 commit behind origin/main" under the repository's name shows what those commits change, so you can read it before you press Rebase or Merge. When they change nothing, as when the only one is the merge of your own branch, the row is not shown. The cross beside the comparison in the status bar goes back to your own changes.
- The panel shown while a push, fetch, pull or clone runs draws the edge of Gittan's icon, a little further around as git reports its progress, and fills it when done. While git or a pre-push hook gives no percentage, a light runs around the edge instead. With Reduce motion on, nothing glides or runs.
- The middle of the status bar says how the branch stands in words, "7 ahead of origin/main", in place of the line with a count at each end, and a click on it still lists pull, push, fetch and the commit graph. With nothing to push or pull it says when the remote was last checked, "origin/main · checked 3 minutes ago", and a push or pull that brings the two level is marked by two dots that meet and become a check mark (not with Reduce motion on). Push and Pull have the number of commits on the button ("Push 7"), and the round buttons beside them have a faint fill, so they look like buttons.
- The branch in the status bar hangs under the repository's name by a small elbow, and is a little dimmer than the name until the mouse is over it.
- The right corner of the status bar is a button of its own, a shade darker than the bar, for the panel with the terminal, the Git Log and Search: a click shows or hides it with the view it had, and the arrow beside it, or a right click, lists the three.
- What can be clicked in the status bar gets a dark pill under the mouse, in the shape of the Push button, and its text and icon light up. Before, it was a faint gray square.
- The right end of the status bar shows the pull request's title, with its state, checks and review comments on a row under it. When the branch has new commits since its pull request was merged or closed, it offers a new one instead: a click on "New pull request" does what Branch > Create Pull Request does. One merged or closed without such commits is dimmed and no longer shows its checks, the changed files are a count after a file icon, left out while there are none, and a thin line parts them from the zoom.
- The marks for changed files are signs instead of letters: a plus for a new file (green when added, gray when untracked), a minus for a deleted one, a dot for a modified, an arrow for a renamed and an exclamation mark for a conflict. They are sharp on a screen at 100 %, and the dots on folders and on the Files page have them too, so a deletion and an addition are no longer told apart by color alone.
- The Files page can be made larger or smaller: Zoom In, Zoom Out, Actual Size and a pinch on the trackpad change it while it is shown, between 80 and 200 %, and leave the code's size alone.
- A click on the percentage in the status bar opens a slider for the zoom, with Actual Size beside it. Before, it set the zoom back at once. The percentage has a magnifying glass before it and is shown on every page, at 100 % too, and its tooltip says whether it is the code's zoom or the lists'.
- The Files page shows the last commit that changed each file and folder, with its subject and age, and marks what you have changed since with a dot on its icon, in the color the file tree gives the change. A file's icon has the color and a letter or two of its language (P for Pascal, C+ for C++, JS, Py); configuration, images and text have icons of their own.
- The Files page can be used from the keyboard: the arrows move over the rows, Return opens one and Backspace goes up a folder. A right click on a row has Open, Show History, Save As..., Copy Path, Reveal in Finder and Open in Editor, and going back from a file returns to its row.
- The sidebar's Pull Requests row shows how many pull requests are open in the repository, and the tooltip of the globe at the top right says that it lists yours in every repository.
- The command palette finds an action by the words git and other clients use for it: "stage" finds Leave Out of Commit and Compose Commits, "fixup" or "absorb" Put Change into Its Commit, "annotate" Blame, "log" the commit graph, and "history" Time-lapse too. The actions whose names do not say what they do have a few words about them after the name, and the recent repositories come last in the list, after the actions.
- A right click on a line of code has Go to Definition, Code History, Time-lapse and File History, for the word, the function or the selected lines under the mouse. Before, they were only in the Go menu and behind View in the file's header.
- The status bar's Push and Pull buttons say where the commits go or come from, with the upstream in bold: "Click to push them to **origin/main**". One commit is "1 commit", no longer "1 commits".
- AI > Split into Commits... shows its plan in the Compose Commits dialog instead of a list to pick from, and the agent may now put the blocks of one file in different commits. The plan can be changed before it is used, and Commit All makes every commit of it.
- In the Commit section, Amend has a row of its own with Compose..., and the menu with Sign Off, Skip Hooks and Co-authors is named More, at the left of the Commit button.
- The Commit button is the Commit section's main button: it fills its row in the accent color, as Push does in the status bar, and says how many files it commits ("Commit 2 Files"). While nothing can be committed it is dimmed, its tooltip says what is missing, and a click on it without a message puts the caret in the message field.
- The message field of the Commit section grows with the message, so a message of several lines is read without scrolling, and is small again after the commit.
- A review comment in the change view is easier to read: each author has a colored tile with their letter, the name stands apart from the dimmed age, the text is indented under the name, an app's name has a "bot" label in place of "[bot]", and a code block or a suggested change is a box of its own, the suggestion in green. Resolved and Outdated are labels, and an outdated comment at the top of the file says which line it was on.
- The line numbers of the change view have the same margins as the file view's. The editor draws them itself now, through an event that Gittan added to ATSynEdit (`OnCalcLineNumber`). ATSynEdit also has Gittan's fix for a text that showed cut off after another one, and two options of Gittan's that keep a line's strip and number, and the lines down a block of code, off the review comments under it, so Gittan no longer works around any of them (ATSynEdit updated).
- View > Refresh (Cmd+R on macOS, Ctrl+R elsewhere) also fetches from the remote in the background, so the counts of commits to pull and push are right at once. Before, it showed only what the last fetch knew, up to ten minutes old.
- A new icon and wordmark: a reindeer whose antlers are git's branch sign, in place of the window with a red and a green line. The dialogs and the welcome view show it too. On macOS its amber tile has a gradient, lighter at the top.
- In a Dockerfile the shell code after `RUN`, `CMD` and `ENTRYPOINT` is colored as shell, `HEALTHCHECK`, `SHELL` and `STOPSIGNAL` as instructions, and a comment needs no space after its `#`.

### Fixed

- A submodule's page is no longer shown scrolled past its title on macOS after a longer one.
- Two review comments at the top of a file, or two on one line from a pull request and an AI review, no longer paint over each other.
- A new symbolic link that git does not track yet shows as the one line git keeps of it, where it leads. It showed the text of the file it leads to, which may lie outside the repository.
- The editor's zoom is kept for the next start. A zoom applies to every tab, so a tab left at another zoom no longer puts that one back when Gittan closes.
- The output of a hook shows hidden text, double underline and overline as a terminal does, and a color for the underline no longer turns the text after it dim, italic or underlined.
- In the Markdown preview a long word breaks inside a table cell where it would run out of it, and a highlighted row no longer covers text that reaches into the next cell. Bold or italic text with code inside it shows as written in the rich editor, not as Markdown source (LazInk updated).
- The Markdown preview shows GIFs it could not read before, those with a full code table or colors past their palette, and a big moving one no longer holds up the window.

## 1.1 (build-149, 2026-12-01)

### Added

- The commit graph starts with a row for the uncommitted changes, joined to the commit you are on by a dashed line, which says how many files are included in the commit and how many are left out. A click on it shows them.
- The commit graph shows every author's initials in a colored disc.
- The commit graph shows an author's picture in place of their initials: from GitHub for a GitHub noreply address, else from Gravatar. Pictures are kept a week. Settings > Tools turns this off.
- The commit graph shows each stash as a row with a box right above the commit it was made on. A click shows what it holds, and a right click applies, pops, drops it or makes a branch from it.
- On macOS, Linux and the BSDs, a fetch, pull, push or clone that needs a password, a user name, a key's passphrase or a yes to an unknown host asks for it in a dialog. Before, it failed at once. The background fetch still asks nothing.
- A double click on a branch's label in the commit graph switches to it. On a remote branch it makes a local branch that tracks it, or switches to the one there is and moves it forward to the remote one, with your uncommitted changes stashed and put back. When the two have gone apart it asks whether to rebase or merge.
- A commit's menu in the commit graph has Show What … Adds to origin/main, which shows only what the branch changed since it left the default branch, as a pull request would. View > Compare With > Only What Changed Since They Parted switches a range between that and the full comparison of its two ends.
- A commit's menu in the commit graph can hide a branch from the graph or show it alone, under Branches in the Graph. The choice is kept per repository, and a chip in the graph's header says what is left out; a click on it shows every branch again.
- A commit's menu has Reword Message... and Drop Commit..., which rewrite that one commit of your branch without the interactive rebase's list. Uncommitted changes are put aside and back.
- In the commit graph, the hint over an author's picture or initials gives their name and e-mail, over ↑ or ↓ says not pushed or not pulled, over the shield what the signature is, and over the short id the whole one.

### Changed

- The lines of the commit graph turn in rounded corners where a branch leaves or joins another, instead of slanting.
- Branches and tags in the commit graph have a column of their own left of the lines, in the color of their line. A branch and its remote branch on the same commit share one label, with a laptop and a cloud; labels that do not fit become a +N, where they were left out without a word, and the hint over them lists them all. The graph is wider to make room.

### Fixed

- The Markdown preview scrolls smoothly with a touchpad or the mouse wheel on Linux (GTK 3); it was slow.

## 1.0 (build-148, 2026-11-25)

### Changed

- The Project page's dependency table shows a locked version as a badge when the lock file has moved past the version the manifest asks for, with a hint that names both; before, it looked like one still at the version asked for.

- A Paint.NET (`.pdn`) or `.xwd` file is no longer shown as an image: the size of a Paint.NET image is not known before it is decoded, so nothing could keep a huge one from freezing Gittan.
- An extension gets your login on the forge only with the `forge` permission, and a repository's name only with `data`, `exec` or `forge`.
- A push no longer gives up when a server over HTTP is silent for a minute, as one running its hooks may be. The status bar counts the silence instead, and after a minute the notice has a Stop button; Repository > Stop Push stops a push at any time. A push that stays silent while you quit is ended after a minute.

- A plan of one commit (Split into Commits) is shown to pick as the others are, instead of replacing the message and the ticks at once.
- Clearing the push address of a remote with several makes the first one the remote's own address; the others stay.
- In the title bar on Windows and Linux, tabs that do not fit are behind a "+N" button, and the active tab is always shown.

### Fixed

- The list of recent repositories and the rest of `state.json` are kept when the file is missing or cannot be read as Gittan starts; they could be overwritten with a nearly empty file.
- A fetch, pull or push waiting for a commit is dropped when the commit fails, instead of running anyway.
- Opening a file that is gone no longer leaves the text of the file shown before it under its name, where it could be edited and saved.
- Names from a repository (scripts, programs, commands) that start with a dash or hold characters a shell reads are no longer put on a command line by the Project and Commands pages, and Run and Install use the same package manager.
- A `replace` in a `go.mod` with a network path no longer makes Gittan contact the server, and `.git` under the other names Windows has for it is refused as a file of the repository.
- A squash is recognised whatever your diff settings are, and the message of a squash merge is left for git instead of being deleted by the watching.
- The Project page no longer shows every dependency as changed when the last tag has no lock file, and Add to .gitignore works on a `.pyc` file outside `__pycache__`.
- Leave Out puts a line back with its CRLF line ending.
- Changing only whether the identity is for this repository, or only the e-mail, no longer rewrites the signing key and settings, and a name can be changed when no key is found.
- Editing a remote keeps all its push addresses; those after the first were removed.
- An extension's failure no longer reaches the calls of other extensions, its prompts and choices say which extension asks, its time in a dialog over the pull request view does not count as running, and a module extension that is a symbolic link loads.
- An extension's module runs only as it was when its permissions were checked; one changed or added since then needs a reload. `Gittan.forge.cli` takes a value joined to `-f` or `-H` of `gh api` and `gh workflow`.
- The pull request view no longer says more are on GitHub when all of them are shown.
- On Linux with Qt the summary shows the changed files again when a pull request's conversation is above them, and the link at the right of its heading no longer covers the branch in a narrow window.
- The hand cursor, the highlight and the tooltip follow the mouse when a page changes under it, and a tab's tooltip is its own after the tab before it is closed.
- The Markdown and HTML preview reads images only from the repository and the file's own folder, so a page can no longer make Gittan contact a server through a network path.
- An SVG whose `<use>` elements or masks multiply is no longer drawn; a file of a kilobyte could freeze Gittan.
- A `.gittan` file over 64 KB is not read, and the page or banner says so; a large one could freeze Gittan.
- A branch that follows a pull request (`refs/pull/7/head`) is no longer shown as deleted on the remote and offered for deletion.
- A command's tooltip shows the whole line it runs; everything from the first `|` was left out.
- The commit box no longer folds while the message field has the caret.
- The watching holds git's index for a few milliseconds instead of for as long as the files take to read, and not while Gittan commits, fetches or pushes, so a git command started meanwhile no longer finds it locked. A commit that met a lock after it was made says so instead of looking failed.
- Started from a git hook or alias, Gittan no longer takes over the repository that hook was for.
- A commit made while an agent writes the message stops the agent; its message could end up in the field for the next commit, or be shown as the one committed.
- What an agent found for a question in the filter field waits until the tab and Gittan are in front, and the status bar keeps showing what still runs when one of several jobs ends.
- A large SVG no longer shows as an empty page on a Retina screen.
- A long title in the red banner is cut before its links, and Details shows it whole.
- The Files page always shows the folder it is in, also deep down in a narrow window.
- A pull request with a very long conversation shows its newest comments and the changed files; a Batch page with very many repositories or branches ends in a line saying how many more there are.
- The Batch tab no longer stands still while a network volume does not answer.
- An extension that fails or never answers no longer stops a batch run, which has a Stop button, and extensions can be reloaded from the settings without a crash when a page is open.
- The Project page no longer calls Lazarus packages missing when it could not search every folder, and the Batch tab leaves alone branches that a worktree, a rebase or a bisect has in use.
- Run Again runs the line that was run, also when two commands of a project have the same name; a script whose name begins with `=` runs under zsh.
- A `.gittan` file that cannot be read gives a short message, and Markdown with one enormous word no longer freezes Gittan.
- A connection over port 443 to `ssh.github.com` is recognised as GitHub's when its key is asked about, your own `merge.conflictStyle` is kept, commands are quoted as Windows' `cmd` reads them, and the Project page's Run works for Python.
- On Linux with GTK the rest of the summary is no longer painted outside its box after a comment, and a menu the system would not show no longer keeps the others from opening.
- On Windows, removing Gittan while it runs asks to close it first, instead of leaving files behind.

## 0.22 (build-147, 2026-11-19)

### Fixed

- Gittan is quicker on a Mac that uses Apple's git (`/usr/bin/git`): each of the many git calls behind opening a repository and watching it for changes took 6 ms and now takes 2.5, and the watching itself makes two calls every other second where it made seven.
- Reload Extensions clicked again while extensions are still being loaded or unloaded is ignored, instead of unloading them a second time while the first reload is under way.
- An extension can have at most 64 calls such as `git.run` or `fetch` under way at once; more are rejected. Before, thousands at once could use up the threads, after which every reload waited a second and quitting two seconds for tasks that did not exist.
- An extension file removed or changed while Gittan loads it no longer stops the extensions after it from loading with an error dialog, and the code that runs is the code whose permissions you approved, not the file read again.
- A program an extension runs (`git.run`, `exec.run`, the forge's tool) is stopped when the extensions are reloaded, after ten minutes, or once it has written 32 MB, instead of keeping a thread for the whole session and making every reload and quit wait for it.
- An extension can no longer register a Batch operation or a forge tab around `Gittan.batch` and `Gittan.forgeTabs`, which left a run on "Running on 1 of N…" or a tab on Loading for good.
- An extension whose promise continuation was stopped, or whose promise was rejected with a value that cannot be shown, no longer makes the next call of another extension fail with that error, which could let a commit go ahead past the other extension's `commit.before` check.
- An error thrown by an extension's command, event listener (such as a `commit.before` check), timer or unload hook is now shown in a banner under the extension's name; it went nowhere. `Gittan.log` now writes to the extension console, where it went nowhere either and slowed down the more was logged.
- Reloading extensions while one of them waits on git, a program, the forge or a fetch no longer keeps that extension's memory; after a few such reloads every extension failed with "out of memory" until Gittan was restarted.
- An extension stuck in a loop that splits a long text or parses JSON over and over is stopped after 10 seconds, instead of freezing Gittan for good (at every start, when the loop runs as the extension loads); a dialog the extension shows does not count toward the 10 seconds.
- Quitting or leaving a repository no longer waits for a background fetch, or a fetch you started, from a server that does not answer; the fetch is given up. Fetch, pull and push over ssh give up a server that stays silent for a minute or takes over 30 seconds to connect, and over HTTP a transfer that has stalled for a minute, unless your own ssh command or `http.lowSpeedLimit`/`lowSpeedTime` settings say otherwise. A pull request fetch now uses the same ssh settings as the other fetches.
- The commit graph with No Merges no longer takes seconds and hundreds of megabytes on a long history (20,000 commits took 44 s); it lays out at once.
- A large changed or untracked file no longer slows down every poll of the repository and every commit, stash or switch: its content is hashed only while it is being written (a 512 MB file cost 1.7 s a poll, now 40 ms), and those commands no longer wait for a poll under way.
- Showing a large diff or file no longer slows down with its size: git's output is read without copying all of it for every piece (a 130 MB diff took 7.5 s, now a fraction of a second).
- The Project page of a Lazarus repository no longer follows symbolic links when it looks for packages; a few committed links to the repository itself made it hang for minutes.
- Showing a file with many changed blocks no longer takes time that grows with the square of its length (a 50,000-line diff took 2.4 s on every show and refresh, now a few milliseconds).
- Two Gittan windows started as separate processes no longer undo each other's settings when they save: an extension turned off or its permissions reset, a trusted key or commands file and other changes made in one are kept when the other saves, and the settings dialog saves as it closes.
- A signed commit shows as verified only when the key stands for the committer's e-mail; a commit signed with someone's trusted key but made out to another committer now says "Signed by X, not by the committer Y" with an outlined shield. A key trusted from GitHub before this asks to be trusted again, so its verified e-mails are kept, and the card names the GitHub user rather than the key's own user id.
- A `.gittan/repo.toml` or commands file with a dotted key or table header tens of thousands of parts long is refused instead of ending Gittan when the repository opens.
- A Lazarus `.lpi` or `.lpk` nested thousands of levels deep is not read, instead of ending Gittan when the repository opens.
- JSON an extension passes nested thousands of levels deep is refused instead of ending Gittan.
- The issue expression of a cloned `.gittan/repo.toml` links issues only after you choose Use It in the banner that offers it, since an expression such as `(a+)+b` could make Gittan hang on a commit's message.
- Add to .gitignore, Track with Git LFS and the editor no longer write through a `.gitignore`, `.gitattributes` or other repository file that is a committed symbolic link, which could point at `.git/config` or outside the clone; the Config section leaves such links out.
- The Project page opens only web links, so a Cargo.toml whose repository is a `file:`, `smb:` or similar URL can no longer start a program with a click.
- An interactive rebase, a rebase onto another branch or a reset no longer goes ahead when the branch moved or was switched while you were asked, where a commit made meanwhile was dropped; a tag made at HEAD goes on the commit the question named.
- Undo of a mixed reset (Reset to Here › Mixed, or `git reset HEAD~1`) works, where git always refused it as "not uptodate" or over an untracked file. It refuses a file you have staged since with other content, rather than replace what you staged.
- A tag without a message is made when signing is on, instead of failing with "Terminal is dumb" or waiting for an editor, and no git command Gittan runs starts an editor any more.
- On Windows and Linux above 100 % scaling, the dialogs (Settings, Interactive Rebase, Remotes, Patches, Identity, Clone, Clean and the others) have their intended size instead of growing by the scale twice, and the merge view's headers and splitters are no longer twice as large.
- A tab closed while it loads a large file or waits for a parse closes once that is done, instead of going on in freed memory.
- Typing in the file filter or a refresh while a hover or Go to Symbol in Repository reads the changed files no longer reaches a file row the tree has let go of.
- Quitting with several tabs open no longer lets a tab still closing read the names of tabs already gone, and a tab closed during a save question at quit is passed over rather than skipping another.
- Closing a tab or quitting while a pull request lookup, a blame or a fetch is under way no longer lets that finish on the tab being closed.
- An argument with a NUL character is refused, so an extension can no longer slip a flag or command past the checks on what it may run with the forge's tool, git or a program.
- Switching to a remote branch from the branch list makes the local branch from the remote you picked, even when another remote has a branch of the same name or `checkout.defaultRemote` names another. Before, git refused, or quietly tracked the other remote's commit. A remote with a slash in its name now gives the right branch name.
- Batch's maintenance task that points a remote's HEAD at its new default branch now works when that branch was force-pushed since the last fetch. Before, git rejected the fetch and the HEAD was never set.
- A repository in a folder whose name ends in a space opens. Before, Gittan dropped the space from its path and git's calls failed or ran in the wrong folder.
- A Bun project with only `bun.lockb`, Bun's binary lock file before 1.2, no longer gets the "No lock file" warning on its project page.
- A BMP whose header gives a negative (top-down) height is held to the same size limit as any other image in the image comparison, so a small crafted file can no longer make Gittan allocate gigabytes on the main thread.
- Add to .gitignore on a file whose name holds a carriage return, such as macOS's folder icon file `Icon\r`, writes a pattern that hides it, and a name with a line break no longer splits into two patterns.
- Compare With > Other refuses a range one of whose sides is not a commit or starts with a dash. Before, a range went to git unchecked, so `--output=<file>..x` made `git diff` write to that file.
- Fetching a pull request with no remote to fetch it from, or with no ref from the forge, says so, instead of failing with an empty message.
- Trusting a signing key adds its line at the end of the allowed signers file instead of rewriting the file, so a full disk or a crash meanwhile can no longer leave it empty, and what was there keeps its line ends.
- A settings.json or state.json that begins with a UTF-8 byte order mark, as Notepad and PowerShell 5 write it, is read instead of reset to the defaults, and one that cannot be read (no permission, or locked by another program) is no longer written over with the defaults on the next save.
- Show History and other filtered views of the commit graph read the log once instead of twice, which halves the wait on a large repository.
- Moving the mouse from one link to the next on the commands page or the project page shows the new link's tooltip instead of keeping the last one's.
- A file that cannot be read when it is opened (no permission, locked by another program on Windows, or gone since it was listed) is said in a banner, and the view is no longer left editable with no syntax colors.
- On Haiku, Reveal opens the folder in Tracker and Open in Terminal opens Haiku's Terminal; before, both did nothing.
- Delete Gone Branches leaves out a branch checked out in another worktree, which git will not delete, and a branch it could not delete for another reason is named in a banner with git's reason. Before, the status bar told only of the ones deleted, with no word of the rest, and the row kept coming back.
- A file whose `.gitattributes` sets `conflict-marker-size` has its conflicts found: the change view's pick buttons, the merge editor's blocks and Mark Resolved's check for markers left all go by that size. Before, none were found, and Mark Resolved staged the file with its markers in it.
- A file replaced with a symbolic link shows its old lines deleted and the link added, instead of the second diff's header (`--- /dev/null`, `+++ b/x`) as changed lines; the line history reads such a commit the same way.
- Undo Revert brings a file back with the permissions it had, so a new executable script, or a change that only made a file executable, is executable again.
- A settings save whose write failed no longer counts what it took in from another Gittan as its own change, which the next save would write over a newer one.
- Undo of a mixed reset is no longer refused because a file whose name differs only in case, such as foo beside Foo, has staged changes; and when it has to move HEAD back after a failed step, it no longer drops a commit another git made in the meantime.
- Switching to a remote branch works when a tag has the same name as it, such as a tag origin/feature; git took the tag and refused to track it.
- Saving a repository file such as .gitignore checks again that it is not a link, so a pull that made it one after it was opened no longer has the save write where the link points.
- A git command or extension program given input no longer waits for a process it left running in the background that holds the input open without reading it, such as a hook's job; it returns when the command ends.
- Undo Discard after a discard that brought a deleted file back deletes the file again; before, it left an empty file, which a commit would take.
- A click on an author in the commit graph's statistics or on the repository page shows that author's commits alone: before, a click on Ann listed Anna's and Joanne's too, and on Linux and Windows an author whose name git kept in two forms of the same letters was split again.
- Absorb folds its fixups into their commits when a prepare-commit-msg hook changes their subjects, such as by putting a ticket number first; before, they stayed as commits of their own while Absorb said the changes were absorbed.
- A repository command that keeps running, such as a dev server, or an editor Gittan starts, no longer makes a background job that feeds git its input (checking signatures, Absorb, the batch actions) hang for as long as it runs.
- An image or binary file in Git LFS that is in conflict and not downloaded keeps Use Mine, Use Theirs and Mark Resolved beside Download; before, Download took their place, and a click on it asked whether to resolve with Mine.
- A clone that finishes while another tab is in front opens in the tab it was started in, which stays behind; before, it opened a new tab that took the front, and the clone's tab stayed empty.
- Keep and Unkeep in the change view leave the caret, the scroll and the hidden lines you opened where they were; before, they moved by as many lines as the keep took out or put back.
- A repository whose files were touched without being changed (by a code generator, unzip, rsync or a sync client) no longer keeps Gittan's background check slow: once two checks in a row are slow, Gittan refreshes git's index, so later checks no longer read every such file again.
- On macOS, tabs that no longer fit in the window no longer slide under the GitHub globe: the strip shows as many as fit, always with the shown one among them, and "+N" after them, which brings in the next hidden tab when clicked.
- Changing the syntax while resolving a conflict in the merge editor no longer marks the result as edited by hand, which dimmed the panes, stopped the picks and asked to save on leaving.
- A long subject or body line that wraps in the summary or a review thread keeps its quotes: Revert "Add the feature" lost them, and a line with a lone quote, such as 12" screen, had the rest of its paragraph broken letter by letter.
- The welcome view no longer hangs Gittan when it shows why a repository did not open in a pane narrower than its padding.
- Editing a remote's URL in the Remotes dialog no longer saves the old push address as a push URL of its own when git's pushInsteadOf rewrites it, which kept pushes going to the old repository.
- The Name and Email dialog keeps the key it picked when none is set, so Save is no longer off for a name change with signing on and no key; and turning SSH signing on offers the key set in git, not the first one in ~/.ssh.
- Every tab's unfinished commit message is kept when Gittan quits; before, only the shown tab's came back.
- The Files page of a folder with thousands of entries no longer grows past the height a control can have, and the mouse moving over it repaints only the rows it leaves and reaches.
- On Windows and Linux, a command picked in the menu button's menu or the Alt menu bar while a refresh rebuilt Compare With, Open Recent or Pull no longer clicks a freed menu item.
- The welcome view no longer hangs when its error is wrapped in a box narrower than its padding.
- A middle click on the tab bar's "+N" on macOS no longer closes a tab that is not shown.
- A remote with several URLs shows the first one in Remotes, the one fetch uses, so changing only its push URL no longer replaces the first URL with the last.
- A commit message draft from a build before drafts were kept per repository no longer comes back after it was committed or cleared.
- A branch switch or a commit right after the watcher of a slow repository began refreshing the index no longer fails because index.lock is taken.
- Marking a block Reviewed no longer moves the caret to the end of the diff when it was on one of the last lines.
- An extension's console.log dialog left open for a while no longer gets the script stopped by the 10-second limit once it is closed.
- A module extension whose loading was queued behind other extensions' work runs the text that was granted, not its file read again.
- A remote URL with a line break in it (a local path) is read whole in Remotes.
- A repository removed from Recent and then opened again in the same session stays in Recent.
- An extension whose promise reactions queue each other without end is stopped after the script time limit, also when it has many timers running, and unhandled rejections of other extensions are reported again.

## 0.21 (build-146, 2026-11-17)

### Fixed

- A branch's first push goes to the remote `branch.<name>.pushRemote` or `remote.pushDefault` names, as git would, where it went to the first remote.
- On Windows, an extension's commands get the repository's environment when PATH and the like are spelled in another case.
- An extension allowed to run commands or reach the forge is given the repository in its commands' context.
- Outside Windows, temporary files go into a folder of Gittan's that only you can read.
- An extension's console cuts a very long line and counts each line of a logged text toward its limit.
- An AI fix is read as numbered lines only when its numbers run in order, so a line of the file that starts with a number keeps it.
- Discard of a change at the end of a file says the file changed instead of putting back a last newline removed meanwhile; Leave Out of a file with CRLF line ends no longer adds a carriage return to a last line without a newline, and Keep holds which lines had none.
- A Code History or Time-lapse still loading is dropped when the base or range changes, and Code History from a file changed on disk since it was opened says there is no history yet rather than count the wrong lines.
- The uncommitted changes at the top of a Code History of lines inside a replaced block show the new lines in their places, not the block's first ones.
- The project page reads npm's `^1.2.x` as `^1.2`, orders SemVer's `beta10` below `beta2`, takes Python's `>=1.0rc1` to mean `1.1rc1` too, `==1.0alpha1` to mean `1.0a1`, and reads Yarn lock entries in single quotes.
- A pull request's notice that not all review comments were read comes when more come past the limit, too.
- The Commit section's tip, hidden for room, is measured at the sidebar's width when it comes back.
- A failed rebase, interactive rebase or merge reports git's reason, not that of a command run as the view refreshed.
- Apply Patches on Linux takes two patches whose names differ only in case.
- The Commands page reads a Makefile's targets after a recipe line with `define` in it, or a variable named `define`.
- On Windows and Linux, the status bar's buttons and the check of a clean working tree have smooth edges.
- On Windows, the commit message field shows its scroll bar only while the message is longer than the field.
- At 125 % on Windows and Linux, the change badges, folders and check boxes are as large as the text around them, and sharp at 150 %.
- On Windows, the file trees in the sidebar show their scroll bars only when there is something to scroll.
- On Linux with GTK3, the empty band over the title bar (black on KDE's Wayland) is gone.
- At a high DPI in a low window, the Changes and Commit headings and the tree of changed files no longer disappear under the Commit section: its tip goes and its message box shrinks first.
- On Linux with GTK3, Gittan no longer stops at startup with "Division by zero" when no AI agent is installed.
- A pull request with more review comments than Gittan reads (over 100 replies in a thread, or 2000 threads) says so, where the rest were left out unsaid.
- At a display scale above 100 % on Windows and Linux, the rounded corners, check marks, close crosses and lines of the summary, banners, notices, popup lists and image view scale with the rest.
- The Pull Requests page lists up to 200 open pull requests, where it stopped at 50 and could offer a second pull request for a branch that had one past them.
- Approve and Request Changes are left off your own pull request when it is the only one, where they were offered until another came.
- The project page reads npm's and Cargo's `<=1.2` as every 1.2.x and `>1.2` as from 1.3.0, as they mean it.
- The summary of more changed files than fit in it (about a thousand) ends with how many more there are, where on Linux the rows past them could not be scrolled to.
- Quitting with Don't Save in one tab and Cancel in another keeps the first tab's edits marked as unsaved.
- A deleted file with a folder of its name in its place shows in the file tree as the file, so it can be shown and reverted.
- A submodule whose path ends in parentheses, `lib (fork)`, is found when it is checked out at another commit.
- Apply Patches no longer applies a patch picked twice twice.
- A Code History or Time-lapse still loading is no longer dropped when a file saved meanwhile refreshes the view.
- Code History from a file being edited counts its lines in the version compared against, where lines added in the work tree shifted the range.
- The summary with thousands of changed files no longer lags on every move of the mouse.
- A clone keeps running in its tab when another repository is opened, which now gets a tab of its own, where the clone never opened and a failure went unreported.
- Rename or Move takes a change of case alone (`README.MD` to `README.md`) on macOS and Windows, where it said the name was taken.
- A fetch, pull or push that waits for the background fetch runs after a commit started meanwhile, where it was dropped.
- A tag made or a fetch run in a terminal shows in Gittan at once, where it waited for something else to change.
- Branches whose names differ only in case are told apart in the branch lists and in the check for gone upstreams.
- A font size, zoom or tab width edited by hand in settings.json past what the settings allow falls back to the default.
- Discard and Leave Out of a change at the end of a file keep the file's last newline as the version compared against has it, where a discarded line added without a newline left the line before it without one, and the commit got a newline change nobody chose.
- An image or SVG that claims more than 64 megapixels (a 100-byte SVG can claim 40000 × 40000) is not drawn, where Gittan froze or ran out of memory.
- The project page reads a package.json or requirements.txt that starts with a byte order mark, and lists a requirement given as `name @ https://…`.
- The project page matches `1.2.*` and `1.2.x` as 1.2.x and `!=1.4.*` as leaving 1.4.x out, leaves a pre-release such as 2.0.0-rc.1 out of `<2` and `^1` unless the range names one, and puts Python's `.devN` below the release it comes before.
- Two tabs committing at the same moment no longer share temporary files, where one could commit the other's text.
- An extension's review card shows its age right, where it was off by the time zone.
- Push sends a branch made from another one's upstream (`git switch -c fix origin/main`) to a branch of its own name, where it pushed the commits onto main; it also honours `pushRemote` and `remote.pushDefault`, so in a fork setup the push goes to the fork.
- An extension's `alert`, `Gittan.confirm` and `Gittan.log` with an object whose text changes each time it is read no longer overwrite Gittan's memory.
- Saving a file in the editor that fails (a locked or read-only file) before going to another file asks again, where the edits were dropped.
- Next Conflict in the merge editor with the last row at the top no longer reads before the start of the rows.
- Quitting or closing a tab while a command from `.gittan` runs no longer reads the command after it was freed.
- An extension's command no longer gets the file's path or the selected code without the data permission, nor the repository's folder unless it may also run programs.
- Git Flow's Finish merges the branch when a tag has the same name, where git merged the tag's older commit and Finish then deleted the branch with the commits after it.
- Discard is no longer offered on a renamed file, where it emptied the file, nor on a file taken out of the index with `git rm --cached` but still on disk, where it wrote the file's content in front of itself.
- A file whose name holds `[`, `*` or `?` shows its own changes, where `[ab].txt` also showed those of `a.txt`, and Leave Out and Put into Its Commit wrote them into it.
- Undo Discard, and a discard of deleted lines, refuse a file that changed around the block since, where they put the lines back at the old line number.
- A rebase or pull whose local changes could not be put back cleanly says so, where it said it was done and left the files in conflict.
- `Gittan.ui.openFile` opens only files inside the repository, where an extension without the data permission could show any file on disk.
- Reload Extensions no longer keeps the memory of every extension it unloads, which after a few hundred reloads kept extensions from loading at all.
- An extension that failed to load or was turned off can no longer register commands, forge tabs or Batch operations, or start git, exec or fetch, from a promise it left queued.
- A branch with a tag of the same name is listed and switched to by its name, where the branch menu showed `heads/foo` and switching to it failed.
- The check for branches whose upstream is gone reads a branch whose name holds a quote, and one with a tag of the same name, by its name.
- On an orphan branch with no commit yet the commit graph, a file's history and the `change:` search show the other branches' history, where the graph was empty.
- A commit that leaves out some lines of a deleted script keeps its executable bit.
- Quitting with an unsaved file in another tab opens the tab that was shown at the next start.
- A pull request comment or review sent after the repository's remote changed while it was being written no longer crashes Gittan.
- Open on GitHub opens a file whose name starts with "-", where `-s` opened the repository's settings.
- An AI fix whose answer numbered the lines it replaces no longer writes the numbers into the file.
- The project page reads more of what lock and manifest files hold: Python packages whose names a lock spells otherwise (PyYAML as pyyaml, typing_extensions as typing-extensions), Cargo's dotted keys (`tokio.workspace = true`, which showed as a dependency named tokio.workspace) and renamed dependencies (`package = "bar"`), yarn berry's keys with several ranges, pnpm lockfile 5's peers, a pnpm-lock.yaml with Windows line ends (where a line of blanks also crashed Gittan), pip-compile's continued lines with hashes, a Lazarus package's minimum version with a release number or a 0 left out, and a go.mod `module` or `go` line with a comment after it.
- Add to .gitignore on a file whose name holds `[`, `*` or `?` ignores that file, where `pages/[id].tsx` ignored `pages/d.tsx` instead.
- A Makefile's `::=` assignments and the text of a `define` are no longer listed as commands.
- Blame, Code History, review threads and AI Why on the old side of the change view find the right lines after a reviewed (kept) line that was only added or only deleted, where every old line after it was one off.
- A reviewed deleted line in the middle of a block no longer splits the block, where Leave Out and the line selection then went to the wrong rows.
- Code History shows the uncommitted lines added at the end of the range, such as the new text of a changed last line or lines added at the end of the file.
- An SSH key a forge gives for a commit's author is added to the allowed signers only when it is one, and never read as a file of that name on this computer.
- Settings an extension no longer defines leave its settings page after Reload Extensions.
- Put into Its Commit with whitespace ignored no longer takes a change of blanks alone into the old commit with the change it puts there; it stays in the work tree.
- Undo Discard after a conflict was resolved with a side that had no lines refuses a file that changed round it, where it put the conflict back at the old line.
- The AI features run GitHub Copilot without `COPILOT_ALLOW_ALL` and the `GITHUB_COPILOT_PROMPT_MODE_` variables, which would let a cloned repository's hooks, MCP servers and extensions run when you asked for a commit message, review or summary.
- The project page shows the right locked version of a Python package with a local label or a post-release: `==2.1.0` is met by 2.1.0+cu118 again, and 1.4.post1 is above 1.4, so `<=1.4` leaves it out and `!=1.4` takes it. Two pre-releases of one version are told apart (2.0.0-beta.2 is past 2.0.0-beta.1 and below 2.0.0-rc.1, Python's 1.4b2 below 1.4rc1, beta.10 past beta.2), `=2.0.0-beta.1` is that pre-release alone, and 2.0.0 meets `>2.0.0-beta.1`.

## 0.20 (build-145, 2026-11-12)

### Fixed
- Opening a repository whose .github or .gittan folder holds a link to a folder no longer hangs Gittan: a link such as `.github/a -> .` was walked into for ever. Linked folders are left out of the Config section's files.
- A repository can no longer crash Gittan or run it out of memory on open with a .lpi or .lpk whose DOCTYPE expands entities to gigabytes, a package.json, lock file, commands.toml or repo.toml nested many thousand levels deep, or a .po file with a plural index such as `msgstr[-1]`. A commands.toml or repo.toml nested too deep says so on the Commands page.
- A package.json script whose name holds a line break is no longer listed, where running it ran the rest of its name as a second command, and a script name with spaces or other characters the shell reads is quoted. A Makefile target that starts with "-" is no longer listed, where `make -C..` would have run another folder's Makefile.
- On Windows a build mode or file name with a quote or a % in it no longer breaks out of its quotes in the command Gittan runs.
- Push and Force Push on a branch that tracks a local branch (`git switch -c feat --track main`) push it to the remote under its own name, where they moved the local branch it tracks and said it was pushed.
- An extension with only the data permission can no longer read or write files outside the repository through `Gittan.repo.commit`, `blame` or `diff`, or by replacing JavaScript's own functions.
- Undo Revert puts a symbolic link back as the link it was. It wrote the content of the file the link led to into the file the reverted link leads to, and left the link as HEAD had it; a link to a folder or to nothing is reverted and put back too, where it was left out or deleted.
- Discard on a file with a carriage return inside a line (not a Windows line end) puts a deleted line back where it was, not one line further down.
- The AI features run Claude Code with your own settings alone: a repository's .claude/settings.json, whose hooks ran when you asked for a commit message, review or summary in a repository you had cloned, is no longer read, and no MCP server is started.
- An extension whose script throws as it loads no longer keeps running what it set up before the throw (listeners that could stop a commit, commands, timers) while the Extensions page says it did not load; and one whose last line happens to be a string that starts with "Error:" is no longer taken for one that failed.
- Extension timers no longer start a thread each, and an extension can have at most 1000 at once; a timer that fired just as it was cleared, or as the extensions were reloaded, can no longer run on freed memory. Timers now fire on the engine's 50 ms tick.
- Move to a New Branch, Push, Force Push and git-flow work on a branch that has a tag of the same name, where the move left you on the new branch and Push named the branch `heads/<name>`. When a move cannot go back to the branch it started on, it says so.
- Move to a New Branch refuses a file that `git rm --cached` took out of the index but left on disk, which git would not let it switch back over, and a copy of left-out changes it could not write back is no longer replaced by a later one with the same name.
- A background task that fails unexpectedly (an AI request, a forge or update check, a signing key lookup) no longer leaves Gittan waiting for it for good: it ends with its error shown. The blame band of a repository that could not be opened is no longer left waiting either.
- The AI features through an OpenAI-compatible API work on changes to a file that is not UTF-8 (a Windows-1252 file with an é in it), where the server refused the request.
- The check for branches gone from their remote and the submodule check run ssh in batch mode, as fetch and push do, so a key with a passphrase can no longer leave them waiting on a prompt in the terminal Gittan was started from.
- Batch's Set Remote HEAD refuses a branch name from the remote that git would not take for one, where a name such as `x:refs/heads/main` made the fetch write the local main branch.
- On Windows a server that sends its answer a byte now and then can no longer keep the update check or another web request going for good: the whole request gets its time limit, as on macOS and Linux.
- A submodule's commit list shows a subject or author that starts with a quote whole, where `"Quoted" thing here` showed as `Quoted`.
- The account menu checks the active login of every host, where with gh logged in to github.com and a GitHub Enterprise host only the last host's showed a check.
- On Windows the kept menu bar (View > Menu Bar) still moves the window from its empty part and keeps its caption buttons working after the window moves to a screen with another scale.
- A link in a pull request comment or a Markdown preview opens only when it is a web or mail address, where a link of another scheme could start whatever application the system has for it.
- An AI command line tool that does not answer `--version` no longer keeps Gittan from quitting after the settings were open; it is given ten seconds.
- A Cargo.toml whose description is a multi-line string no longer has its lines read as keys and tables, where a line such as `[badge]` in it hid the version after it.
- The files Gittan replaces in one step (settings, state) are on the disk before the old one goes, and the symbol index is replaced in one step too, where a crash while saving it left a cut file that took the last files for indexed with no symbols.
- The project page shows the right locked version when a lock file has several of one package: Python's `==1.4` is 1.4 alone, not 1.4.5, an npm range such as `1.0 - 1.4` is read, and a pre-release such as 2.0.0-beta.1 counts below 2.0.0.
- An extension with the data permission can no longer read a file outside the repository with a path such as `link/../secret` through a link in the work tree, and an extension's array that holds itself twice no longer runs Gittan out of memory.
- An AI review whose answer could not be read says so, where it reported the review done with nothing found.
- A promise of an extension that ends after Reload Extensions (a slow fetch or command) is no longer settled in the extension's freed context.
- An extension can no longer exhaust Gittan's memory or stack by passing an argument that claims a huge length or contains itself, and an exception raised while Gittan reads an argument is thrown where the extension made the call, instead of breaking its next call.
- An extension with the forge permission can no longer have gh read a local file through `--recover` or `release verify-asset`.

## 0.19 (build-144, 2026-11-10)

### Added
- With the AI features on, a right click on a branch in the branch list has ✦ Summarize What (your branch) Changed Since (that branch): Gittan shows what your branch did since it left that one, as a pull request to it would, and the agent summarizes it. Any branch will do, not only the default one. A right click on a commit in the graph has ✦ Summarize Changes Since This Commit, or between it and the commit you marked for comparison.
- A right click on the globe at the top right of the window lists the accounts gh is logged in to, the one in use marked, and a pick switches to it, as the Hosting page of the settings does; the GitHub view has the same list in its new Account menu, and behind your login at the top of the page when gh is logged in to more than one account. The switch is gh's own, so the terminal's gh changes with it.
- Branch > Move Included Files to New Branch..., and Move Changes to New Branch... on a file or a folder of the tree: the changes are committed on a new branch, after a name and a message, and taken out of the branch you are on, where your other changes stay. The banner that says so offers the switch to the new branch. Changes left out of the commit stay behind too.

### Fixed
- Summarizing or reviewing the changes against an older commit no longer fails with "pathspec did not match any files" when a commit since removed a file.
- A squash merge whose changes were stashed or discarded is over for good: changes staged later are no longer taken for it, with its old message in the commit field and an Abort that would have thrown them away.
- Saving the Name and Email dialog with the signing left as it was no longer writes the signing settings: a key git picked by your e-mail is not replaced by the first one listed, and tags are not set to be signed.
- Skip in a rebase, cherry-pick or revert that git refuses (a lock on the index, a hook) shows git's reason rather than saying the commit was skipped.
- Put into Its Commit no longer takes a file that was emptied for a deleted one, or one that was empty before for a new one: an emptied file's lines go to the commit that wrote them, when there is one on the branch.

## 0.18 (build-143, 2026-11-09)

### Added
- An AI menu, shown while the AI features are on, holds all of them in one place: Write Commit Message and Split into Commits from Commit, Review Changes and Clear Review from View, Explain Line History from Go, and Summarize Changes. The shortcuts are the same.
- AI > Summarize Changes, or ✦ Summarize at the top right of the summary (with the AI features on): the agent says what the changes shown amount to, the commits since what you compare with and the diff, or what is not yet committed when you compare with HEAD. The answer comes in a panel over the window, drawn as Markdown, with Copy to take it along as text and each commit it names a link that shows that commit; the panel stays until you close it, and Stop there or in the menu ends the agent while it works.
- Pushing without the pre-push hook: Repository > Push Without Hooks, and Push Without Hooks in the notice when the hook refused a push, push with --no-verify for that push alone. When the hook is Git LFS's, Gittan warns first that the LFS files would not be uploaded.
- A Haiku package, Gittan-haiku-x86_64.hpkg: `pkgman install Gittan-haiku-x86_64.hpkg` brings Qt 6 and git with it, and Gittan is then in the Deskbar menu under Applications. The tarball is still there. Like the tarball, a release does not wait for it.
- On Windows and Linux (GTK 3), Alt or F10 shows a menu bar at the top of the window, as in Firefox: the menus' names in a row, Left and Right moving between them, also while one is open, and Alt with a letter opens that menu at once. It goes again once a command is chosen, on Escape, or when you click elsewhere. The menu button in the title bar still drops the whole menu. View > Menu Bar keeps the menu bar shown for good, with the minimize, maximize and close buttons at its right end and the menu button gone; its empty part moves the window like the title bar.
- A FreeBSD build (amd64, GTK 3), Gittan-freebsd-amd64.tar.gz, for FreeBSD 15.1 or later with GTK 3 and git (`pkg install gtk3 git`). Like the Haiku and Windows on Arm builds, a release does not wait for it.

### Fixed
- A settings.json or state.json that cannot be read as JSON, after an edit by hand that left a comma too many, is no longer overwritten with the defaults without a trace: its text is kept beside it as settings.json.damaged or state.json.damaged, and a banner says so at start.
- A settings file or repository list that is a symbolic link, into a folder of dotfiles, stays a link when Gittan saves: the file it leads to is written.
- The Batch tab deletes a gone branch only while it is still at the commit the scan found it at, so a branch that got commits while the tab stood open is kept, with the reason beside it.
- Trusting a forge's signing keys refuses an e-mail the allowed signers file would read as a pattern or as more than one name, such as one with a `*` or a comma in it, rather than writing it there.
- An extension with the forge permission alone can no longer reach `gh pr create`, `gh pr checkout`, `gh repo create` and `gh release create` through gh's other names for them (new, co).
- A squash merge can be given up: Abort is in the Commit section while its changes are staged, also when it stopped on conflicts, where there was no way back in Gittan.
- The message of a squash merge whose changes were discarded no longer comes back in the commit field for later, unrelated work.
- Putting a change into a commit that is itself a fixup of a commit not on the branch folds it into that fixup, rather than leaving a "fixup! fixup!" commit behind and saying it went in.
- On Windows a co-author already in the message's trailers is no longer added a second time.

## 0.17 (build-142, 2026-11-08)

### Added
- Signed commits show a shield in the commit graph and a line on the commit's card: filled with a check when git vouches for the signature, red for a bad or revoked one, outlined for a key not known here or a signature git could not check, which the card explains (an SSH signature wants an allowed signers file, an OpenPGP one gpg), rather than passing such a commit off as unsigned, as git's own letter does.
- Signing your own commits is set up in the Name and Email dialog: sign with an SSH key (ssh-keygen comes with macOS, Linux and Windows, and GitHub, GitLab and the others verify it) or a GPG key, pick the key from those found in ~/.ssh, the ssh agent or gpg, and Test signs a throwaway commit to show the chain works before anything is saved. Saving writes commit.gpgsign, tag.gpgSign, gpg.format and user.signingkey at the identity's scope, and for an SSH key sets up the allowed signers file, so your commits show as verified in Gittan too. When gpg is missing the dialog says where to get it.
- A commit signed with a key not known here can be trusted on GitHub's word: "Trust github.com's keys" on the commit's card, or Trust Signing Keys from github.com in its menu, asks GitHub who made the commit, fetches their GPG and SSH signing keys (a merge made on the web is GitHub's own key), puts the GPG keys into your gpg and the SSH keys into the allowed signers file, and shows those commits as verified, marked trusted through github.com. gpg's own trust settings are left alone; the fingerprints you trusted are kept in settings.json.
- Co-authors: the chevron beside Amend, and Commit > Co-authors..., open a list of the people you have credited before and the repository's recent authors to tick, or someone new as Name <e-mail>; each gets a Co-authored-by line in the commit's message. The label beside Amend shows who, and the choice lasts for one commit.
- Merging a branch asks how: a branch with no commits of its own since they parted offers Fast-forward, Merge Commit and Squash, one with commits of its own Merge and Squash, and the question says how many commits come in. A squash stages the changes with git's message in the Commit section, for one commit of yours.
- The merge editor can show the merge base, what both sides started from, as a pane between Mine and Theirs: Show Base in the header, when the conflict markers hold it. The merges, rebases, cherry-picks, reverts, pulls and stash applies Gittan runs now ask git to write the base into the markers (merge.conflictStyle zdiff3), unless the repository sets a style of its own.
- A changed image can be shown in more ways than side by side: Swipe lays the old and the new version over each other with a divider to drag, Onion Skin draws the new one over the old with an opacity to set, and Difference shows where two images of the same size differ. The pills under the captions choose, as does View > Image, and the choice is kept.
- An extension can ask with buttons of its own: `Gittan.ui.message({title, text, kind, buttons, default, cancel})` shows a message with an info, warning, error or question icon and up to six buttons, and gives the index of the one pressed. The extensions guide now describes the dialogs.
- The globe counts the pull requests waiting for your review, and GitHub is asked again every five minutes, so the count follows without opening the GitHub view.
- A card in the GitHub view has its next step as a button: Review on one waiting for your review (Review on GitHub when there is no clone to compare in), Merge with the three ways to merge on one of yours that is approved with its checks passing. Three dots open the card's menu, so what a right click offers is in sight, and the card's tooltip says where a click goes: compare in the open repository, open its clone, or open it on GitHub.
- The GitHub view has a search field (View > Find..., Cmd+F) that keeps the pull requests whose number, title, repository, author or branch hold the words typed, and works from the keyboard: Up and Down move from card to card, Return opens the one picked, the menu key opens its menu, Escape empties the search.
- The Batch tab works without GitHub: the globe is always there, and without a hosting service it opens Batch alone, with a note and a link to the Hosting settings.
- Commands of your own for a repository go in `.git/gittan/commands.toml`, which is never committed and needs no trust. The Commands page lists them under Personal, with Create… until the file exists, and the Config section lists the file. Its keys come before those of the committed files, and a table naming a script, target or tool command gives it your own key. A worktree shares the file with the main checkout.
- `.gittan/repo.toml` says what a repository wants, for everyone who clones it, and needs no trust as nothing in it runs. It can name the kinds of project (`project =`, before the line of the same name in commands.toml), give the issue tracker for the links in commit messages (`[issues]`, when git config names none), set the subject's lengths, a message template and sign-off by default, ask for Conventional Commits subjects with `types` and `scopes`, and list protected branches. The Commit section says when a subject is not of the listed types or a protected branch is checked out, without stopping the commit. The whole `.gittan` folder is described in docs/gittan-folder/README.md.

### Changed
- A dialog from an extension is headed by its own title, or the extension's name for `alert` and `confirm`, rather than by Extension "name"; a dim line with a puzzle piece beside the buttons says which extension it is from. What an extension logs with `console.log` shows the same way.
- The cards of the GitHub view are easier to scan: the pull request glyph is red while changes are asked for or checks fail and yellow while checks run, "Waiting for you" stands out in yellow, "Asked again" takes its place rather than standing beside it, the reviewers line no longer repeats who the chip names, and the link to a local clone is a dim line rather than a blue one.
- The filters of the GitHub view take one row: the presets, each with how many pull requests it leaves, then one Filter menu with the filters under their groups, then the order. The Filter chip names the filters on only while no preset does, so what is on is said once. Whether changes requested and failing checks need attention is set on the Hosting page of the settings rather than in the filter menus.
- On the Batch tab the buttons that do something (Check, Scan, Delete, Run) are filled, so they no longer look like the picked operation, and repositories with the same folder name are told apart by their parent folders ("clean/trailhead", "conflict/trailhead"), in the list and on the cards.
- In a narrow window a card's chips in the GitHub view go on a line of their own rather than cut the title to a few words.
- What an action on a pull request in the GitHub view did shows in a banner over the page ("Merged #12"), and a failure shows GitHub's words there rather than in a dialog.
- Syntax highlighting is worked out faster, by about a third on large Markdown and HTML files (EControl, ATSynEdit_Ex and ATSynEdit updated).

### Fixed
- The Batch tab's scan for gone branches no longer leaves a loose commit object in each repository for every branch that was not merged: the squash check compares patch ids instead of making a commit, so Maintenance no longer finds objects to pack that the scan itself left.
- On macOS the shown tab is filled all through, so the line where the sidebar's shade meets the editor's no longer shows across it.
- The GitHub view says when GitHub has more pull requests than the fifty last changed it lists, rather than leaving the rest out without a word.
- Your own pull requests no longer offer Approve and Request Changes, which GitHub refuses for the author; Comment is still there.
- Go to Symbol, Go to Symbol in Repository and Changed Symbols open their list under the file header, or under the title bar over the summary, instead of over the tabs.
- Go to Symbol, Changed Symbols and Callers of Changed Symbols say in the status bar that a file has to be shown first, rather than doing nothing.
- Go > Time-lapse plays the file of the Code History shown, rather than asking for a file.
- After a time-lapse, a file without changes no longer shows the time-lapse's counter in its header over the Revert and Save buttons.
- Escape closes the Code History and the time-lapse and goes back to what was shown before.
- Blame and Side by Side on a new file say in the status bar that it has no committed lines, rather than showing empty panes. A file added in a commit you compare still has its blame.
- File > New Tab and Repository List go to the empty tab when there is one, rather than opening another.
- The Settings window keeps its height on About instead of growing by a line.
- While two commits are compared, an edit of `.gittan/commands.toml` is picked up without a refresh.
- Back and Forward pass over the Pull Requests page when the hosting service has been turned off since, rather than stopping there with nothing shown.
- The GitHub view says you're not logged in when gh has no account, with Log In in Terminal (runs `gh auth login`) and Hosting Settings, rather than showing gh's message in red.

## 0.16 (build-141, 2026-11-06)

### Added
- Extensions can add to the GitHub view: a tab of their own after Batch, with rows that open a link or a repository and buttons that act on them; an operation on the Batch tab that runs once for each picked repository and says what it found, a card per repository; and commands in the view's own Extensions menu. A new permission, `forge`, lets an extension run the forge's tool with your account (`Gittan.forge.cli`, and `Gittan.forges.gh.run` for gh, which runs only where the forge is GitHub) without the `exec` permission: only gh's commands that read and change what is on GitHub (api, pr, issue, repo, run, workflow, release, search, label, status, cache), never an alias, a gh extension, its config or login, or anything that reads or writes a local file or starts another program, and `@forges github` in its manifest keeps it to repositories on GitHub and to GitHub's view. What an extension added is marked with a puzzle piece and says which extension it is from. The sample `forge-overview.js` shows a tab of your pull requests that have waited, the open pull requests and issues of each repository, and who you are logged in as.
- The GitHub view has a third tab, Batch, for work in several repositories at once. Pick repositories from the repository list and the recent ones (a folder's box picks all in it; the choice is kept), then Scan: each is fetched with --prune and its local branches whose branch on the remote was deleted are listed, each marked merged, squash-merged or not merged into the default branch. The merged ones are picked; Delete removes the picked branches after asking, and shows the commit each was at.
- The Batch tab shows one operation at a time, picked with a row of pills (Overview, Gone branches) and kept between starts, and the list of repositories folds to one line naming the picked ones once something is picked; a click on its heading, with a chevron as the welcome view's folders have, unfolds it.
- The Batch tab has an Overview of what is left undone in the picked repositories, read each time the tab is shown and with Check: a card per repository with changed and untracked files, stashes, commits not pushed and branches with commits on no remote (with their counts), a merge or rebase in progress, a detached HEAD or no remote at all. Nothing is fetched or changed, and a click on a card's head opens that repository.
- The Batch tab has an Identity check: who each picked repository commits as (name and e-mail, and whether it is set in the repository itself) and whether it signs its commits, grouped by identity. A repository is marked when the others of the same owner on the forge commit under another e-mail, such as a work repository committed to with a private address. A click on a repository opens it.
- The Batch tab has Maintenance: Scan finds, in each picked repository, a remote's HEAD left on the old default branch after it was renamed on the forge, worktrees whose folder is gone, and loose objects or packs enough to pack; Run follows the remote's new default branch locally (refs/remotes/origin/HEAD; the remote is not touched), forgets those worktrees and packs, for the tasks picked, and shows what each did.

### Changed
- `Gittan.gh.run` is now `Gittan.forges.gh.run`, which needs the `forge` permission instead of `exec` and runs only where the forge is GitHub; an extension that used it adds `forge` to `@perms`. `Gittan.exec.run("gh", ...)` still runs gh with `exec`.
- A new icon and logo: a flat window on a dark tile, a red line with a minus over a green line with a plus. The application icon, the dialogs' icon and the welcome view's wordmark follow. On Windows and Linux the icon is the window alone, without the tile, with a light rim so it shows on light and dark task bars, and the .ico has 20 and 40 pixel sizes for 125 % scaling.

### Fixed
- Removing a great many files from the repository at once no longer fails on a command line too long for the system.
- Putting changes into their commits no longer leaves the fixup commits on the branch when git refuses to start the rebase (a pre-rebase hook, an autostash that fails); they are taken back, and if that fails too, it says so. Taking them back no longer fails on a command line too long for the system when many files were picked.
- Deleting the branches whose branch on the remote was deleted no longer lists a branch that follows a local branch, and finds a branch that has the name of a tag.
- A gh path set in the settings that no longer exists counts as no gh, rather than failing each time gh runs.
- `make ide` (and `make.ps1 ide`) installs ATSynEdit and ATFlatControls in the IDE before rebuilding it, so a fresh Lazarus can open the forms in the designer.

## 0.15 (build-140, 2026-11-04)

### Added
- A Project page, the sidebar's Project row and View > Project (Cmd+Option+7, Ctrl+Shift+7 elsewhere), shows what the repository is as a project, each kind in a section of its own with what only that kind has. A Lazarus project shows its build modes, each with what it builds (the output, the platform and widgetset, the optimization, the debug info) and a Build button, and its packages with where each comes from: a package file in the repository, a submodule at a tag or commit, Lazarus itself, or nowhere, which a clone then has to install, and which submodules moved since the last tag. A Rust crate shows its edition, workspace, features and binaries (with a Run button), a Go module its Go version, toolchain and replace lines, a Node package its package manager (with an Install button), engines and workspaces, a Python project the Python it requires, its build backend and the programs it installs (with a Run button). The kinds are found from the files, or picked with the button at the top right of the page when the files do not tell it, kept per repository; the Commands page follows the pick. For every kind, the file that told it, the project's version, and its dependencies with what the manifest asks for and what the lock file resolved it to (Cargo.lock, package-lock.json, yarn.lock, pnpm-lock.yaml, uv.lock, poetry.lock, pdm.lock), the development, build and other groups under their own headings, each name a link to the package on its registry. The dependencies are compared with those at the tag nearest HEAD (the one `git describe` names): the heading says how many changed since it, and each row says added, removed or the old version → the new, so a release's dependency changes are read without opening a lock file's diff. Under them the checks worth a warning, with Add to .gitignore where that settles it, which also takes the files out of the index: a Lazarus session file (.lps), lib/ or backup/ committed; node_modules/, target/, a virtual environment or compiled bytecode committed; no lock file for a package.json, no go.sum, a binary crate's Cargo.lock not committed.
- The Commands page lists the commands of the project's own tools, told by the files at the root: cargo build, run, test, check, clippy, fmt and doc for a Cargo.toml, go build, run, test, vet and fmt for a go.mod, install, test, lint, fmt and typecheck for a pyproject.toml, setup.py or requirements.txt (through uv, poetry or pdm when their lock file is there, pytest, ruff, mypy, tox and nox when the project names them), and lazbuild for each build mode of a Lazarus .lpi (fpc for a bare .lpr), each kind under its name beside the scripts and the Makefile targets (a package.json is a kind too, Node, with no commands of its own beyond its scripts). A table of `.gittan/commands.toml` named as one of them gives it a shortcut, and `project = ["rust", "go"]` before the tables keeps the kinds to those named, `project = "none"` to none.
- A change can be put into the commit it belongs to, what the git absorb command does: the pill Put into Its Commit over a change in the change view (or Changes > Put Change into Its Commit...) finds the commit of this branch that last changed those lines, asks, and folds the change into it, and Commit > Put Changes into Their Commits... lists every change of the ticked files with its commit, or why it cannot be placed, and puts the ticked ones in at once. Each goes in as a fixup commit that a rebase folds in; what cannot be placed, a line older than the branch or a new file, stays in the work tree. Commits already pushed to the upstream, or on the default branch, are never rewritten, and Branch > Undo takes the rebase back.
- The globe at the right end of the tab bar shows your GitHub picture once GitHub has answered, with your login in its tooltip, "octocat on GitHub", and keeps it between starts. GitHub is asked when Gittan starts, so the picture and the GitHub view's lists are there before the view is first opened.
- A command in `.gittan/commands.toml` can say more about itself. `description = "..."` is shown in its tooltip above what it runs. `confirm = true`, or a question of its own (`confirm = "Remove the build folder?"`), asks before it runs, from a click, its shortcut, the terminal button, Run Again or a Project page button that runs the same line. `hidden = true` leaves it off the page, and in a table named as a script, a Makefile target or a project's command it hides that one, for targets that are only steps of others. `run` can hold a line per system, `run = { windows = "...", unix = "..." }`, with `macos`, `linux` and `default` too; a command with no line for the system it is on shows dimmed and says so. A table that names a script or target gives it its description and question as well as its key.

### Changed
- A repository's own commands are written in TOML, in `.gittan/commands.toml`, instead of `.gittan/commands.ini`, which is no longer read: rename it and write each section as a table under `commands`, `[commands.test]` with `key = "T"`, and `command =` as `run = "..."`. A shell line can now hold quotes and run over several lines (`'...'` keeps a line as written, `"""` spans lines), and a name with a colon is quoted, `[commands."build:run"]`. More files go in `.gittan/commands/`: each `.toml` there is a section of its own on the Commands page, named after the file, and trusting the commands covers them all, so adding or changing one asks again. A file Gittan cannot read says why under its heading, with the line and column.
- The sidebar has no Recent row: it opened another repository rather than a page of this one. A new tab (Cmd+T) lists the recent repositories, as File > Open Recent does.
- The settings are kept in two JSON files, settings.json for the options you pick and state.json for what Gittan remembers (the window, the tabs, the recent repositories, what you trusted), instead of gittan.ini. The settings of an earlier build are not carried over: Gittan says so once, and you pick your options again. Each file is written through a temporary file, so a crash while saving leaves the previous one, and keys Gittan does not know are kept. An extension's storage keys now tell case, as a JavaScript object's do, and may hold `=`, `;` and `[`.
- The Commands page groups the commands that share a name: build:run and build:test, as npm scripts are named, are listed under a heading build (with build itself first when there is one), and a Makefile's build-linux and build-win under build; the rest come first, as before. Each tile is one line, the name with its shortcut and the terminal button, and what it runs shows as its tooltip instead of under the name.
- The row that stands for the hidden lines of a diff is drawn as a row of its own instead of as text the syntax highlighting colored: a fold mark, "116 unchanged lines", the buttons ↓ 20, ↑ 20 and Show all (or Show for a short run), each lit under the mouse with a tooltip saying what it opens, and the name of the function the next change is in at the right end. The names no longer rebuild the view when they are found.
- Moving on from a large file whose syntax highlighting is still being worked out no longer waits for it to finish: the highlighting is cancelled (EControl and ATSynEdit_Ex updated).

## 0.14 (build-139, 2026-11-04)

### Changed
- A release is titled with its version alone, such as 0.14, and its notes list the changes from this changelog rather than the commits. The status bar's badge for a newer Gittan names that version, "0.14 available", not its build number.
- The File menu is split in four. File keeps the tabs, Open Repository, Open Recent, Clone, Init, the repository list and a file's Open and Save. Repository has Pull, Push, Force Push, Fetch, Remotes, Submodules, Issue Tracker, Clean, Apply Patches, Git LFS Locks and Open in Terminal. Commit has Commit, Write Commit Message, Split Changes into Commits, Sign Off, Skip Hooks, Name and Email, and the menu of the commit shown, which was in the Branch menu. Changes has Discard Change, Undo Discard, Leave Out of Commit, Resolve Conflict, Open in Merge Editor, Revert File and Undo Revert. The command palette names them by their new menus.
- One pair of words for what goes into a commit: a change or a file is included or left out. The pill over a change says Leave Out of Commit (it said Skip in Commit), the editor's menu Leave Selected Lines Out of Commit, the tree's menu Include All Files and Leave Out All Files (they said Tick All Files and Untick All Files), and Stash Included Files... and Fixup with the Included Files follow.
- An extension's alert, confirm and console.log dialogs are titled with the extension's name, Extension "name", not a bare "Extension" or a sentence about console.log.
- With nothing to commit, the Commit section folds to its header, "Commit · no changes", and unfolds again as changes come. Folding or unfolding it yourself still stands, and Commit > Commit... unfolds it, for an amend.

### Added
- Haiku (64-bit), Gittan-haiku-x86_64.tar.gz, with Qt 6 from HaikuPorts (`pkgman install libqt6pas`). Its tabs are in a row under the menu bar. Like the Windows on Arm build, a release does not wait for it.
- A native build for Windows on Arm, Gittan-windows-arm64.zip, built with a development version of Free Pascal (3.3.1). A release does not wait for it: it is added to the release when its build makes it. The x64 build still runs there, emulated.
- An extension can name the repositories it runs for with `@repos` in its manifest: roots such as `~/work/*` or remotes such as `github.com/you/*`. In other repositories its events are not raised and its commands are not in the menus or the command palette.
- The tab bar says that Cmd+P (Ctrl+P on Windows and Linux) opens the command palette, dimmed at its right end, until tabs fill that space.
- While a repository takes a moment to open, a busy line moves under "Opening ..." in the welcome view, as in the status bar during a fetch.

## 0.13 (build-138, 2026-11-03)

### Added
- The commit graph has First Parent and No Merges toggles beside Statistics: the first follows only the main line through each merge, the second leaves the merges out. Both are remembered.
- Export Files as Archive... in a commit's menu and a tag's menu writes the files of that commit as a zip or a tar.gz, every path under a folder named as the file.
- Notes on commits (git notes): Add Note... or Edit Note... in a commit's menu, the note shown under the message in the commit's card and searched by the graph's search field.
- References to issues in a commit's message are links in its card. File > Issue Tracker... sets the address of an issue and how a message refers to one, kept in the repository's config as the bugtraq keys other git clients read too; on GitHub, #123 links to the issue without any setup.
- A repository list in the welcome view, in folders of your own: drag a recent repository into it, or add one with + or a right-click, add every repository in a folder at once, and drag rows to order them or move them between folders. File > Repository List shows it, File > Add to Repository List adds the repository open. A right-click on a recent repository removes it from Recent, or clears Recent.
- Git flow: Branch > Git Flow sets it up, then starts and finishes feature, release and hotfix branches. Finishing merges the branch where it belongs, tags a release or hotfix and deletes the branch; after a conflict, finish again once the merge is committed. The setup is the git-flow command's own, so the two work on the same repository, and the command need not be installed.
- The row saying a branch is behind main also says whether merging main would go through cleanly, or which files would conflict, before you press Merge or Rebase. Needs git 2.38 or later.

### Changed
- The Pull requests page's filters sit in three menu chips, Review, Checks and More, under the presets instead of nine chips of their own; a chip with filters on names them ("Approved · Changes requested").
- Syntax highlighting of large files and diffs is faster: the parser (EControl) matches its rules in about two thirds of the time. Markdown emphasis right beside a code span is now marked, and in Pascal `of` is a keyword.

## 0.12 (build-137, 2026-11-02)

### Added
- Linux on arm64, such as Raspberry Pi OS (64-bit): a .deb, an .rpm and a .tar.gz beside the amd64 ones.

### Fixed
- The macOS disk image holds only Gittan and the Applications link; it also had a linux and a windows folder.
- Every package carries Gittan's license (GPLv3) as LICENSE.gittan, beside the JavaScript engine's; only the Windows installer had it. A NOTICE file beside them says what each license covers and credits the code built into Gittan.

## 0.11 (build-136, 2026-11-02)

### Added
- Extensions: JavaScript files in Gittan's extensions folder (Extensions > Open Extensions Folder) add commands to the Extensions menu, the command palette and the file and editor menus, watch what happens (a repository opened or changed, a commit, a push or a pull, which they can stop with a reason), read the repository, run git and other programs, make requests, and put cards under the lines of the change view, with a settings page of their own. Each file says what it needs, and Gittan asks before it loads one that wants to read the repositories, the network, programs or the settings. The engine is quickjs-ng, brought over from Trndi.

### Fixed
- Gittan no longer quits at once when Claude Code or Copilot ends before it has read the whole prompt Gittan gives it.
- On Windows, a user whose name has a letter outside ASCII (Björn) can commit, stash and revert again: Gittan's temporary files went to a folder that does not exist.
- On Windows, git's long outputs are read at speed; a megabyte took over ten seconds.

## 0.10 (build-135, 2026-10-31)

### Added
- A merge editor: a conflicted file in three panes, mine and theirs side by side above and the result under them, each conflict's lines picked one by one or typed by hand. It opens from the file header's Merge Editor, File > Open in Merge Editor (Cmd+Shift+E, Ctrl+Shift+E elsewhere) or a conflict's list, and stays on for the conflicted files shown after it until Close.
- Lines can be left out of a commit one by one: select them and choose Skip Selected Lines in Commit from the editor's menu, or File > Leave Change Out of Commit.
- The editor's menu over a change offers what the buttons over it do: Reviewed, Skip in Commit or Include in Commit, and Discard Change...
- Branch > Commit holds the commit menu of the commit shown (cherry-pick, revert, reset, interactive rebase, fixup, bisect), so those are in the menu bar and the command palette, not only behind a right click in the commit graph.
- An Edit menu with Undo, Redo, Cut, Copy, Paste and Select All, and Find, Find Next and Find Previous, moved there from Go.
- A Window menu on macOS (Minimize, Zoom, Next and Previous Tab, Bring All to Front) and a Help menu with the website, the release notes and a link to report an issue.
- Alt alone and F10 open the menu on Windows and Linux, as a menu bar does there.
- commit.template fills the message field, and Sign Off and Skip Hooks are in the File menu.
- When a pull finds the branch diverged, the question says what Merge and Rebase do to the history, and Always do this in this repository keeps the choice.
- A commit made behind the upstream gets a banner that offers Pull, and a pull that leaves commits to push offers Push.
- Go > Back from a commit picked in the commit graph opens the graph again, with its search and on that commit.
- The GitHub view has filters (with feedback, needs attention, waiting for a reviewer, approved, changes requested, checks failing or passing, no drafts, stale, asked of me, new to me) and presets of them, built in and saved by you. Each card shows where the review stands and how the checks do, and a check that fails for reasons of its own can be ignored by name.
- The Commit section says that ticked files go into the commit and that a click or Space leaves one out, and the commit graph says that a commit can be dragged onto the branch to merge it; both can be put away for good.
- Linux packages: a .deb and an .rpm, which install Gittan with its icon and desktop file, and make desktop for a checkout.
- A Windows installer, beside the zip.
- An Intel macOS build, Gittan-macos-intel.dmg.

### Changed
- A new application icon and logo: a diff window with red lines joined to green ones, a minus and a plus under them.
- Hide Unchanged Lines is on at first, so a large file opens on its changes. If you turned it off, it stays off.
- Gittan no longer says "staged": a commit takes each ticked file whole, as shown. A file that git add took only part of says "partly added with git add". File > Who Commits... is now Name and Email...
- A pull of a branch rewritten here since it was pushed asks first, with Force Push as the default, and the summary says the upstream's commits were replaced.
- Tabs of folders with the same name show their parent folders, such as Projects/trailhead and conflict/trailhead, and so does the window's title.
- Syntax is a submenu of View, beside Syntax Theme, and the language's name in the file header opens the same choices as a list with a filter.
- The file menu is shorter: the conflict items show only for a file in conflict, and the .git/info/exclude and Git LFS items are under More.
- The status bar's Abort button says Abort, rather than showing a bare cross.
- The list of changed files keeps its rows in the sidebar while Config and Submodules give way.
- The indexing shows its progress for every file, with a hint that says how far it has come.
- Refreshes and the Repository page do less work, which shows in large repositories.

### Fixed
- Switching between light and dark could crash Gittan.
- The GitHub view's Waiting for your review showed pull requests you had approved, or that were merged a moment before.
- Undo took a commit's changes out of the files when git stash or a plain git reset ran after it outside Gittan, also after many such resets.
- Undo Discard of a conflict's pick did not bring the conflict back with the git of macOS 14. With git older than 2.42 it still cannot bring back a conflict resolved as a deletion, and now says so.
- The Repository page counted no lines for a file that was binary in the last commit and is text now, and kept the last commit's count for a file marked assume-unchanged or skip-worktree.
- Hide Unchanged Lines, the context lines and Side by Side moved the caret off the line it was on, so the change navigator lost its count.
- After a commit from the time-lapse or history of a file the commit took, the old time-lapse stayed.
- A submodule's page showed the change navigator of the file shown before it.
- On macOS the application menu said "Hide Git Tree Analyzer  Navigator" rather than Hide Gittan.
- During a merge the Commit section showed a lone options chevron beside Abort.
- Under Wayland on KDE Gittan's window had a generic icon.
