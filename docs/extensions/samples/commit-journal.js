/*
@name Commit Journal
@copyright (c) Gittan samples
@version 1.0
@description Writes every commit to a journal in ~/notes/commits, a file a month, and shows the newest from the Extensions menu.
@perms fs, data
@paths ~/notes, ~/.gitconfig (read)
*/
var DIR = "~/notes/commits";

// The last name of a path. A backslash is a separator on Windows only: a path that starts with "/"
// may have one in a name.
function folderName(path) { return path.split(path.charAt(0) === "/" ? "/" : /[\\/]/).pop(); }

function pad(n) { return (n < 10 ? "0" : "") + n; }

// Your name as git has it in ~/.gitconfig, which this extension may read but not change. The
// promise is kept, not the name: a second commit while the file is read waits for the same read.
var author = null;
function authorName() {
  if (author === null) author = readAuthor();
  return author;
}

// A value as git reads it: the quotes go, \" \\ \n \t \b escaped, and a # or ; outside
// quotes the start of a comment. Blanks at the end, outside quotes, go.
function configValue(raw) {
  var out = "", quoted = false, keep = 0;
  for (var i = 0; i < raw.length; i++) {
    var c = raw.charAt(i);
    if (c === "\\" && i + 1 < raw.length) {
      var e = raw.charAt(++i);
      out += e === "n" ? "\n" : e === "t" ? "\t" : e === "b" ? "\b" : e;
      keep = out.length;
    } else if (c === "\"") {
      // An empty pair counts as well: the blanks before it are the value's.
      quoted = !quoted;
      keep = out.length;
    } else if (!quoted && (c === "#" || c === ";")) {
      break;
    } else if (quoted || !/[ \t\r\n]/.test(c)) {
      out += c;
      keep = out.length;
    } else if (out !== "") {
      out += c;
    }
  }
  return out.substring(0, keep);
}

// Whether a line, with what it goes on from, ends in a backslash that continues it: not an
// escaped one (\\), nor one in a comment (# or ; outside quotes).
function continues(line) {
  var quoted = false;
  for (var i = 0; i < line.length; i++) {
    var c = line.charAt(i);
    if (c === "\\") {
      if (i === line.length - 1) return true;
      i++;
    } else if (c === "\"") quoted = !quoted;
    else if (!quoted && (c === "#" || c === ";")) return false;
  }
  return false;
}

// The lines of a config file as git reads them: one that ends in such a backslash goes on with
// the next.
function configLines(text) {
  var lines = [], cur = "";
  text.replace(/\r\n/g, "\n").split("\n").forEach(function (line) {
    if (continues(cur + line)) cur += line.substring(0, line.length - 1);
    else {
      lines.push(cur + line);
      cur = "";
    }
  });
  if (cur !== "") lines.push(cur);
  return lines;
}

async function readAuthor() {
  var name = "";
  try {
    var text = await Gittan.fs.readText("~/.gitconfig");
    var inUser = false;
    // An editor may have put a byte order mark first, which git passes over.
    configLines(text.replace(/^\uFEFF/, "")).forEach(function (line) {
      // The blanks git takes: a no-break space is a part of the name.
      var t = line.replace(/^[ \t\r]+|[ \t\r]+$/g, "");
      // A section's header may have a setting after it on the same line: [user] name = Alice.
      var head = /^\[([^\]]*)\][ \t]*(.*)$/.exec(t);
      if (head) {
        inUser = /^user$/i.test(head[1]);
        t = head[2];
      }
      if (inUser && /^name[ \t]*=/i.test(t)) name = configValue(t.replace(/^name[ \t]*=[ \t]*/i, ""));
    });
  } catch (e) {
    // No ~/.gitconfig (git may keep it in ~/.config/git/config): the lines go without a name.
  }
  return name;
}

// A journal kept on a best-effort basis, not a record of every commit: one made while the
// extensions reload (a change of their settings) may come before the line is written, and the
// reload drops it; git has the commit all the same.
Gittan.on("commit.after", async function (p) {
  // A commit git wrote but not as asked comes with ok false and its id: it is written too.
  if (!p.id) return;
  var commit = Gittan.repo.commit(p.id, {repo: p.repo});
  var now = new Date();
  var file = DIR + "/" + now.getFullYear() + "-" + pad(now.getMonth() + 1) + ".md";
  var name = await authorName();
  var line = "- " + now.getFullYear() + "-" + pad(now.getMonth() + 1) + "-" + pad(now.getDate()) +
    " " + pad(now.getHours()) + ":" + pad(now.getMinutes()) +
    " **" + folderName(p.repo) + "** `" + p.id.substring(0, 7) + "` " +
    (commit ? commit.subject : "") + (p.amend ? " (amended)" : "") + (name ? " · " + name : "") + "\n";
  try {
    await Gittan.fs.mkdir(DIR);
    await Gittan.fs.appendText(file, line);
  } catch (e) {
    Gittan.ui.error("Commit Journal", e.message);
  }
});

Gittan.commands.register({
  id: "show",
  title: "Show Commit Journal",
  run: async function () {
    if (!(await Gittan.fs.exists(DIR))) {
      Gittan.ui.alert("No commit has been written to " + DIR + " yet.");
      return;
    }
    var months = (await Gittan.fs.list(DIR)).filter(function (e) { return !e.dir && /^\d{4}-\d{2}\.md$/.test(e.name); });
    if (!months.length) {
      Gittan.ui.alert("No commit has been written to " + DIR + " yet.");
      return;
    }
    // The names are years and months, so the last one by name is the newest.
    var newest = months[months.length - 1];
    var text = await Gittan.fs.readText(DIR + "/" + newest.name);
    Gittan.ui.message({title: newest.name.replace(/\.md$/, ""), text: text.replace(/\n$/, "").split("\n").slice(-20).join("\n")});
  }
});
