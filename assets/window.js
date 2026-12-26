// The window at the top of the front page: Code History for the lines the reader picks, the changed files
// from the tree, and a terminal that answers for the demo repository. The open file's lines, the commit
// behind each and their earlier versions are in the page already; the rest comes from trailhead.json when
// the terminal or another file is asked for.
(function () {
  var gw = document.getElementById('gw');
  if (!gw || !(window.CSS && CSS.supports && CSS.supports('width', '1cqw'))) return;
  var CARD = 'src/components/TrailCard.vue';
  var code = gw.querySelector('.gw-code'), keys = code.querySelector('.keys'), lines = code.querySelector('.lines');
  var head = gw.querySelector('.gw-head'), path = head.querySelector('.path'), crumbs = path.innerHTML;
  var count = head.querySelector('.count'), counted = count.innerHTML, lang = head.querySelector('.lang'), dot = head.querySelector('.kind');
  var rows = Array.prototype.slice.call(lines.children), keyRows = Array.prototype.slice.call(keys.children);
  var tree = Array.prototype.slice.call(gw.querySelectorAll('.tree li[data-file]'));
  var other = document.createElement('ol');   // a file that is not in the page, built when it is opened
  other.className = 'lines file';
  other.hidden = true;
  lines.parentNode.insertBefore(other, lines.nextSibling);
  var current = CARD;
  var picked = [0, 0];   // first and last line shown with their history, 0 for none, -1 for a commit's lines
  var caret = 0;         // the line the arrow keys are on
  var keyOf = {};        // a commit's id to its color in the key
  keyRows.forEach(function (li) {
    var id = li.querySelector('code') ? li.querySelector('code').textContent.split(/\s+/)[0] : '';
    if (/^[0-9a-f]{7}$/.test(id)) keyOf[id] = li.dataset.c;
  });
  function all(s) { return Array.prototype.slice.call(document.querySelectorAll(s)); }
  function is(li, c) { return li.classList.contains(c); }
  function last() {
    var n = 0;
    rows.forEach(function (li) { if (is(li, 'ln') && (!is(li, 'more') || is(gw, 'all'))) n = +li.dataset.n; });
    return n;
  }

  function history(on, title) {
    gw.dataset.mode = on ? 'history' : 'diff';
    if (on) gw.classList.add('used');
    if (on) path.textContent = title; else path.innerHTML = crumbs;
    all('[data-gw="back"]').forEach(function (x) { x.hidden = !on; });
    if (on) code.scrollTop = 0;
  }
  function show(a, b) {
    if (a > b) { var t = a; a = b; b = t; }
    picked = [a, b];
    var used = {};
    rows.forEach(function (li) {
      var n = +li.dataset.n, on = a > 0 && n >= a && n <= b && !is(li, 'del') && !is(li, 'fold') && !is(li, 'more');
      li.classList.toggle('on', on);
      if (on) used[li.dataset.c] = 1;
    });
    keyRows.forEach(function (li) { li.classList.toggle('on', !!used[li.dataset.c]); });
    history(a > 0, 'History of ' + (a === 1 && b === 18 ? 'script' : a === b ? 'line ' + a : 'lines ' + a + '–' + b) + ' in TrailCard.vue');
  }
  // What one commit wrote in the file, also where a later commit wrote over it.
  function showCommit(id) {
    var c = keyOf[id];
    if (!c) return;
    if (current !== CARD) openFile(CARD, 0);
    picked = [-1, -1];
    rows.forEach(function (li) { li.classList.toggle('on', li.dataset.c === c && !is(li, 'del')); });
    keyRows.forEach(function (li) { li.classList.toggle('on', li.dataset.c === c); });
    history(true, 'Lines from ' + id + ' in TrailCard.vue');
  }
  function lineOf(node) {
    while (node && node !== lines && !(node.nodeType === 1 && node.dataset.n)) node = node.parentNode;
    return node && node !== lines && !is(node, 'more') ? +node.dataset.n : 0;
  }
  function moveTo(n) {
    caret = Math.max(1, Math.min(last(), n));
    rows.forEach(function (li) { li.classList.toggle('at', is(li, 'ln') && +li.dataset.n === caret); });
  }

  // As in the app: select some lines, or put the caret in one.
  lines.addEventListener('click', function (e) {
    if (e.target.closest && e.target.closest('[data-gw="more"]')) { gw.classList.add('all'); return; }
    var sel = window.getSelection && window.getSelection(), a = 0, b = 0;
    if (sel && !sel.isCollapsed && lines.contains(sel.anchorNode) && lines.contains(sel.focusNode)) {
      a = lineOf(sel.anchorNode); b = lineOf(sel.focusNode);
    }
    if (!a || !b) a = b = lineOf(e.target);
    if (!a) return;
    if (e.shiftKey && picked[0] > 0) { a = Math.min(a, picked[0]); b = Math.max(b, picked[1]); }
    else if (a === b && picked[0] === a && picked[1] === a) a = b = 0;
    moveTo(b || caret || 1);
    show(a, b);
  });
  // With the keyboard: the arrows move a caret, Shift takes more lines, Enter asks, Escape closes.
  code.tabIndex = 0;
  code.addEventListener('keydown', function (e) {
    if (current !== CARD) return;
    var step = e.key === 'ArrowDown' ? 1 : e.key === 'ArrowUp' ? -1 : 0;
    if (step) {
      var from = caret || 1;
      moveTo(caret ? caret + step : 1);
      if (e.shiftKey) show(Math.min(picked[0] > 0 ? picked[0] : from, caret), Math.max(picked[1] > 0 ? picked[1] : from, caret));
      var at = lines.querySelector('.at');
      if (at && at.scrollIntoView) at.scrollIntoView({ block: 'nearest' });
    } else if (e.key === 'Enter' || e.key === ' ') {
      if (!caret) moveTo(1);
      show(picked[0] === caret && picked[1] === caret ? 0 : caret, picked[0] === caret && picked[1] === caret ? 0 : caret);
    } else return;
    e.preventDefault();
  });
  code.addEventListener('blur', function () { rows.forEach(function (li) { li.classList.remove('at'); }); });
  code.addEventListener('focus', function () { if (caret) moveTo(caret); });
  // Over a commit in the key, its lines stand out.
  keys.addEventListener('mouseover', function (e) {
    var li = e.target.closest ? e.target.closest('.key') : null;
    code.classList.toggle('lit', !!li);
    rows.concat(keyRows).forEach(function (x) { x.classList.toggle('lit', !!li && (x.dataset.c === li.dataset.c || is(x, 'key'))); });
  });
  keys.addEventListener('mouseleave', function () { code.classList.remove('lit'); });
  document.addEventListener('keydown', function (e) { if (e.key === 'Escape' && gw.dataset.mode === 'history') show(0, 0); });
  all('[data-gw="script"]').forEach(function (x) { x.addEventListener('click', function () { if (current !== CARD) openFile(CARD, 0); show(1, 18); }); });
  all('[data-gw="back"]').forEach(function (x) { x.addEventListener('click', function () { show(0, 0); }); });

  // The demo repository: the log, the files with what the working tree did to each line, and the blame.
  var data = null, asked = null;
  function load() {
    if (!asked) asked = fetch('assets/trailhead.json').then(function (r) { return r.ok ? r.json() : Promise.reject(); }).then(function (d) { data = d; });
    return asked;
  }
  function esc(s) { return String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;'); }
  function text(file) { return data.files[file].filter(function (r) { return r.charAt(0) !== '-'; }).map(function (r) { return r.slice(1); }); }
  var TS = /(\/\*.*?\*\/|\/\/.*)|('[^']*'|`[^`]*`)|\b(import|from|export|const|let|function|return|type|interface|if|else|for|try|finally|async|await|new|as)\b|\b(\d+)\b/g;
  function paint(t, file) {
    if (!/\.ts$/.test(file)) return esc(t);
    var out = '', at = 0, m;
    TS.lastIndex = 0;
    while ((m = TS.exec(t))) {
      out += esc(t.slice(at, m.index)) + '<span class="' + (m[1] ? 'com' : m[2] ? 'str' : m[3] ? 'kw' : 'num') + '">' + esc(m[0]) + '</span>';
      at = TS.lastIndex;
    }
    return out + esc(t.slice(at));
  }

  // Another file in the editor, as the tree or a file:line in the terminal asks for it.
  function place(file, n) {
    if (!data.files[file]) return;
    if (gw.dataset.mode === 'history') show(0, 0);
    var card = file === CARD, add = 0, del = 0, no = 0;
    if (!card) {
      other.innerHTML = data.files[file].map(function (r) {
        var k = r.charAt(0);
        if (k === '-') del++; else no++;
        if (k === '+') add++;
        return '<li class="' + (k === '-' ? 'del' : k === '+' ? 'ln add' : 'ln') + '" data-n="' + (k === '-' ? no + 1 : no) + '"><span class="no">' + (k === '-' ? '' : no) +
          '</span><span class="who"></span><code>' + paint(r.slice(1), file) + '</code></li>';
      }).join('');
      var cut = file.lastIndexOf('/') + 1;
      path.innerHTML = esc(file.slice(0, cut)) + '<b>' + esc(file.slice(cut)) + '</b>';
      count.innerHTML = (add ? '<i>+' + add + '</i>' : '') + (del ? ' <u>−' + del + '</u>' : '');
      lang.textContent = /\.ts$/.test(file) ? 'TypeScript' : /\.md$/.test(file) ? 'Markdown' : '';
      dot.className = 'kind ' + (data.new.indexOf(file) >= 0 ? 'new' : add || del ? 'mod' : 'same');
    } else {
      path.innerHTML = crumbs; count.innerHTML = counted; lang.textContent = 'Vue'; dot.className = 'kind mod';
    }
    lines.hidden = !card; other.hidden = card;
    gw.classList.toggle('away', !card);
    gw.classList.add('used');
    current = file;
    tree.forEach(function (li) { li.classList.toggle('cur', li.dataset.file === file); });
    code.scrollTop = 0;
    if (!n) return;
    var row = (card ? lines : other).querySelector('.ln[data-n="' + n + '"]');
    if (!row) return;
    var seek = function () { code.scrollTop = Math.max(0, row.offsetTop - code.clientHeight / 2); };
    if (is(row, 'more') && !is(gw, 'all')) { gw.classList.add('all'); setTimeout(seek, 320); }   // once the lines have unfolded
    seek();
    row.classList.remove('hit');
    void row.offsetWidth;
    row.classList.add('hit');
  }
  function openFile(file, n) {
    if (data) place(file, n); else load().then(function () { place(file, n); }, function () {});
  }
  var files = gw.querySelector('.tree');
  if (files) files.addEventListener('click', function (e) {
    var li = e.target.closest ? e.target.closest('li[data-file]') : null;
    if (li) openFile(li.dataset.file, 0);
  });

  // The terminal. It answers a handful of commands from the same data, and a commit id or a file:line in its
  // output opens above, as ⌘click does in the app.
  var term = gw.querySelector('.gw-term');
  var shown = null;   // the terminal's part in what the headline shows
  if (term) {
    var scr = term.querySelector('.scr'), out = term.querySelector('.out'), form = term.querySelector('form'), input = form.querySelector('input');
    var prompt = form.querySelector('label').innerHTML, past = [], pastAt = 0, greeted = false;
    var say = function (html) {
      var el = document.createElement('div');
      el.innerHTML = html;
      out.appendChild(el);
      scr.scrollTop = scr.scrollHeight;
    };
    var id = function (x) { return keyOf[x] ? '<button type="button" class="y" data-id="' + x + '">' + x + '</button>' : '<span class="y">' + x + '</span>'; };
    var at = function (file, n, label) { return '<button type="button" data-at="' + esc(file) + ':' + n + '">' + esc(label) + '</button>'; };
    var dim = function (s) { return '<span class="dim">' + esc(s) + '</span>'; };
    var names = function () { return Object.keys(data.files); };
    var clean = function (p) { return p.replace(/^(\.\/)+/, '').replace(/\/+$/, '') || '.'; };
    var under = function (p) {   // the files an argument names: a file, a folder or a pattern with *
      p = clean(p);
      var rx = new RegExp('^' + p.replace(/[.+^${}()|[\]\\]/g, '\\$&').replace(/\*/g, '[^/]*').replace(/\?/g, '[^/]') + '$');
      return names().filter(function (f) { return p === '.' || f === p || f.indexOf(p + '/') === 0 || rx.test(f); });
    };
    var deco = function (d) {
      if (!d) return '';
      var m = /^HEAD -> (.*)$/.exec(d);
      return ' <span class="y">(</span>' + (m ? '<b class="c">HEAD -&gt;</b> <b class="g">' + esc(m[1]) + '</b>' : /^tag: /.test(d) ? '<b class="y">' + esc(d) + '</b>' : '<b class="r">' + esc(d) + '</b>') + '<span class="y">)</span>';
    };
    var changed = function () { return names().filter(function (f) { return data.new.indexOf(f) < 0 && data.files[f].some(function (r) { return r.charAt(0) !== ' '; }); }); };
    var fresh = function () {   // git names a folder that is all new by the folder
      var dirs = [];
      data.new.forEach(function (f) { var d = f.slice(0, f.lastIndexOf('/') + 1); if (dirs.indexOf(d) < 0) dirs.push(d); });
      return dirs.map(function (d) { return [d, data.new.filter(function (f) { return f.indexOf(d) === 0; })[0]]; });
    };
    var ahead = function () { var n = 0; while (n < data.log.length && data.log[n][2] !== 'origin/main') n++; return n; };

    var status = function (args) {
      var short = args.some(function (a) { return /^(-s|-sb|-bs|--short)$/.test(a); });
      if (short) return (args.some(function (a) { return /^-\w*b/.test(a); }) ? ['## <b class="g">main</b>...<b class="r">origin/main</b> [ahead <b class="g">' + ahead() + '</b>]'] : [])
        .concat(changed().map(function (f) { return ' <b class="r">M</b> ' + at(f, 0, f); }), fresh().map(function (d) { return '<b class="r">??</b> ' + at(d[1], 0, d[0]); }));
      return ['On branch main', "Your branch is ahead of 'origin/main' by " + ahead() + ' commits.', '  (use "git push" to publish your local commits)', '',
        'Changes not staged for commit:', '  (use "git add <file>..." to update what will be committed)', '  (use "git restore <file>..." to discard changes in working directory)'].map(esc)
        .concat(changed().map(function (f) { return '\t<span class="r">modified:   </span>' + at(f, 0, f); }), ['', 'Untracked files:', '  (use "git add <file>..." to include in what will be committed)'].map(esc),
          fresh().map(function (d) { return '\t' + at(d[1], 0, d[0]); }), ['', 'no changes added to commit (use "git add" and/or "git commit -a")'].map(esc));
    };
    var log = function (args) {
      var graph = false, one = false, max = 1e9, res = [], by = {}, i, paths = null, pick = null, side = null;
      for (i = 0; i < args.length; i++) {
        var a = args[i], m = /^-n?(\d+)$/.exec(a);
        if (a === '--graph') graph = true;
        else if (a === '--oneline') one = true;
        else if (m) max = +m[1];
        else if (a === '-n' || a === '--max-count') max = +args[++i] || max;
        else if (a === '-S' || a === '-G') pick = args[++i];
        else if (/^-[SG]./.test(a)) pick = a.slice(2);
        else if (a === '--') continue;
        else if (a.charAt(0) === '-') continue;
        else if (a === 'main' || a === 'HEAD' || a === 'origin/main') continue;
        else if (branch(a)) side = branch(a);
        else if (under(a).length) paths = (paths || []).concat(under(a));
        else return [esc("fatal: ambiguous argument '" + a + "': unknown revision or path not in the working tree.")];
      }
      var list = data.log;
      if (side) list = data.side.concat(data.log.slice(data.log.map(function (c) { return c[0]; }).indexOf(side[3])));
      if (paths || pick !== null) {
        // Only the card's history is known: which commits wrote it, and what each did to it.
        if (paths && paths.some(function (f) { return f !== CARD; }) || side) return [dim('# The demo knows which commits changed ' + CARD + ', not the other files.')];
        if (pick === undefined || pick === '') return [esc('error: switch `S\' requires a value')];
        list = list.filter(function (c) {
          var d = data.show[c[0]];
          if (!d) return false;
          if (pick === null) return true;
          var n = 0;
          d.forEach(function (r) { if (/^[+-](?![+-])/.test(r)) n += (r.split(pick).length - 1) * (r.charAt(0) === '+' ? 1 : -1); });
          return n !== 0;
        });
        if (pick !== null) res.push(dim('# Searched in what the commits did to ' + CARD + ', the file the demo has the history of.'));
        graph = false;
      }
      if (!one) res.push(dim('# The demo keeps to --oneline.'));
      list.forEach(function (c) { by[c[0]] = c; });
      (graph && !side ? data.graph : list.map(function (c) { return ['', c[0]]; })).forEach(function (g) {
        if (g[1] ? max-- <= 0 : max <= 0) return;
        res.push(esc(g[0]) + (g[1] ? id(g[1]) + deco(g[1] === (side || [])[1] ? 'HEAD -> ' + side[0] : side && by[g[1]][2] === 'HEAD -> main' ? 'main' : by[g[1]][2]) + ' ' + esc(by[g[1]][1]) : ''));
      });
      return res;
    };
    var branch = function (name) {   // [name, tip, remote, where it left main]
      var b = data.branches.filter(function (x) { return x[0] === name || x[2] === name; })[0];
      return b && b[3] ? b : null;
    };
    var commitOf = function (x) {   // an id or its start, HEAD, a branch or a tag
      var all = data.log.concat(data.side), hit;
      if (!x || x === 'HEAD' || x === 'main') return all[0];
      data.branches.forEach(function (b) { if (b[0] === x || b[2] === x) hit = b[1]; });
      if (x === 'origin/main') hit = data.log[ahead()][0];
      all.forEach(function (c) { if (c[2] === 'tag: ' + x) hit = c[0]; });
      return all.filter(function (c) { return hit ? c[0] === hit : x.length >= 4 && c[0].indexOf(x) === 0; })[0];
    };
    var patch = function (rows) {   // a unified diff's lines in git's colors, its hunks opening above
      var file = '';
      return rows.map(function (r) {
        var m = /^\+\+\+ b\/(.*)$/.exec(r), h = /^@@ -\d+(?:,\d+)? \+(\d+)/.exec(r);
        if (m) file = m[1];
        if (h) return '<span class="c">' + (data.files[file] ? at(file, +h[1], r) : esc(r)) + '</span>';
        if (/^(diff |--- |\+\+\+ |new file|index )/.test(r)) return '<b>' + esc(r) + '</b>';
        return r.charAt(0) === '+' ? '<span class="g">' + esc(r) + '</span>' : r.charAt(0) === '-' ? '<span class="r">' + esc(r) + '</span>' : esc(r);
      });
    };
    var hunks = function (file) {   // the changes not committed yet, three lines around each
      var rows = data.files[file], keep = [], res = [], a = 0, b = 0, i, j;
      rows.forEach(function (r, n) { if (r.charAt(0) !== ' ') for (j = Math.max(0, n - 3); j <= Math.min(rows.length - 1, n + 3); j++) keep[j] = true; });
      for (i = 0; i < rows.length; i++) {
        if (keep[i] && !keep[i - 1]) {
          var na = 0, nb = 0;
          for (j = i; keep[j]; j++) { if (rows[j].charAt(0) !== '+') na++; if (rows[j].charAt(0) !== '-') nb++; }
          res.push('@@ -' + (a + 1) + ',' + na + ' +' + (b + 1) + ',' + nb + ' @@');
        }
        if (keep[i]) res.push(rows[i]);
        if (rows[i].charAt(0) !== '+') a++;
        if (rows[i].charAt(0) !== '-') b++;
      }
      return res;
    };
    var changes = function (args) {
      var stat = args.indexOf('--stat') >= 0, names_ = args.indexOf('--name-only') >= 0, res = [], n = [0, 0], which = [];
      var rest = args.filter(function (a) { return a.charAt(0) !== '-'; });
      if (rest.some(function (a) { return !under(a).length; })) return [dim('# The demo has the changes not committed yet: git diff, or git diff FILE. git show ID has a commit.')];
      changed().forEach(function (f) { if (!rest.length || rest.some(function (a) { return under(a).indexOf(f) >= 0; })) which.push(f); });
      if (names_) return which.map(function (f) { return at(f, 0, f); });
      var wide = Math.max.apply(null, which.map(function (f) { return f.length; }).concat([0]));
      which.forEach(function (f) {
        var plus = data.files[f].filter(function (r) { return r.charAt(0) === '+'; }).length, minus = data.files[f].filter(function (r) { return r.charAt(0) === '-'; }).length;
        n[0] += plus; n[1] += minus;
        if (stat) res.push(' ' + at(f, 0, f) + new Array(wide - f.length + 1).join(' ') + ' | ' + ('  ' + (plus + minus)).slice(-2) + ' <span class="g">' + new Array(plus + 1).join('+') + '</span><span class="r">' + new Array(minus + 1).join('-') + '</span>');
        else res = res.concat(patch(['diff --git a/' + f + ' b/' + f, '--- a/' + f, '+++ b/' + f].concat(hunks(f))));
      });
      if (stat && which.length) res.push(esc(' ' + which.length + ' file' + (which.length > 1 ? 's' : '') + ' changed, ' + n[0] + ' insertion' + (n[0] === 1 ? '' : 's') + '(+), ' + n[1] + ' deletion' + (n[1] === 1 ? '' : 's') + '(-)'));
      return res;
    };
    var print = function (args) {   // git show; show itself is the history above
      var rest = args.filter(function (a) { return a.charAt(0) !== '-'; }), c = commitOf(rest[0]);
      if (!c) return [esc("fatal: ambiguous argument '" + rest[0] + "': unknown revision or path not in the working tree.")];
      var who = data.by[c[0]] || ['', ''], two = data.merges[c[0]], d = data.show[c[0]];
      var res = ['<span class="y">commit ' + id(c[0]) + '</span>' + deco(c[2])];
      if (two) res.push(esc('Merge: ' + two.join(' ')));
      if (who[0]) res.push(esc('Author: ' + who[0] + ' <' + data.mail[who[0]] + '>'));
      if (who[1]) res.push(esc('Date:   ' + who[1]));
      res.push('', esc('    ' + c[1]), '');
      if (two) return res;
      if (d) return res.concat(patch(d), ['', dim('# The demo has what this commit did to ' + CARD + '. Whether it changed more files is not in it.')]);
      return res.concat([dim('# The demo does not have what this commit changed.')]);
    };
    var branches = function (args) {
      var flags = args.join(' '), all = /(^| )(-a|--all|-[a-z]*a)/.test(flags), remote = /(^| )(-r|--remotes)/.test(flags), wordy = /(^| )-[a-z]*v/.test(flags);
      if (args.some(function (a) { return a.charAt(0) !== '-'; }) || /(^| )-[dDmMcC]/.test(flags)) return readOnly();
      var res = [], subject = function (x) { return (commitOf(x) || [])[1]; };
      if (!remote) data.branches.forEach(function (b) {
        var cur = b[0] === 'main';
        res.push((cur ? '* <span class="g">' + b[0] + '</span>' : '  ' + b[0]) + (wordy ? new Array(14 - b[0].length).join(' ') + id(b[1]) + (cur ? ' [ahead ' + ahead() + ']' : '') + ' ' + esc(subject(b[1])) : ''));
      });
      if (all || remote) data.branches.forEach(function (b) {
        var tip = commitOf(b[2])[0], name = (all ? 'remotes/' : '') + b[2];
        res.push('  <span class="r">' + name + '</span>' + (wordy ? ' ' + id(tip) + ' ' + esc(subject(tip)) : ''));
      });
      return res;
    };
    var readOnly = function () { return [dim('# The demo only reads: nothing here changes the repository.')]; };
    var writes = ['add', 'am', 'apply', 'bisect', 'checkout', 'cherry-pick', 'clean', 'clone', 'commit', 'fetch', 'gc', 'init', 'merge', 'mv', 'pull', 'push', 'rebase', 'reset', 'restore', 'revert', 'rm', 'stash', 'switch', 'tag', 'worktree'];
    var subs = ['status', 'log', 'diff', 'show', 'blame', 'branch'];
    var near = function (word, list) {   // the closest of a list, when it is close: one slip in a short word, two in a long
      var best = null, least = word.length < 5 ? 2 : 3, letters = function (x) { return x.split('').sort().join(''); };
      list.forEach(function (w) {
        var row = [], i, j;
        if (!best && letters(w) === letters(word)) { best = w; least = 1; return; }   // the same letters in another order
        for (j = 0; j <= w.length; j++) row[j] = j;
        for (i = 1; i <= word.length; i++) {
          var prev = row[0];
          row[0] = i;
          for (j = 1; j <= w.length; j++) {
            var was = row[j];
            row[j] = Math.min(row[j] + 1, row[j - 1] + 1, prev + (word.charAt(i - 1) === w.charAt(j - 1) ? 0 : 1));
            prev = was;
          }
        }
        if (row[w.length] < least) { least = row[w.length]; best = w; }
      });
      return best;
    };
    var blame = function (args) {
      args = args.filter(function (a) { return a.charAt(0) !== '-'; });
      if (!args.length) return [esc('usage: git blame file')];
      var p = clean(args[0]), b = data.blame[p];
      if (!data.files[p]) return [esc("fatal: no such path '" + args[0] + "' in HEAD")];
      if (!b) return [dim('# The demo has the blame of ' + Object.keys(data.blame)[0] + ' only.')];
      var today = new Date().toISOString().slice(0, 10);
      return text(p).map(function (t, i) {
        var who = b[i] ? data.by[b[i]] : ['Not Committed Yet', today];
        return (b[i] ? id(b[i]) : '<span class="y">0000000</span>') + esc(' (' + (who[0] + '                 ').slice(0, 17) + ' ' + who[1] + ' ' + ('  ' + (i + 1)).slice(-2) + ') ' + t);
      });
    };
    var commands = {
      help: function () {
        return ['The demo answers for trailhead, the repository in the window:', '',
          '  git status            what is changed', '  git diff [FILE]       the changes not committed yet, --stat counts them',
          '  git log --oneline     the commits on main, --graph draws the branches',
          '  git log -S WORD       the commits that added or removed a word in TrailCard.vue',
          '  git show ID           a commit', '  git blame FILE        who wrote each line of TrailCard.vue',
          '  git branch -a         the branches', '  grep -n WORD [PATH]   the lines that hold a word',
          '  ls [DIR]              the files', '  cat FILE              a file, -n numbers its lines', '  clear', '',
          'Tab completes a command or a path. An underlined commit id or file:line opens in the window above.'].map(esc);
      },
      ls: function (args) {
        var res = [];
        args = args.filter(function (a) { return a.charAt(0) !== '-'; });
        (args.length ? args : ['.']).forEach(function (a) {
          var p = clean(a), seen = {}, row = [];
          if (names().indexOf(p) >= 0) { res.push(at(p, 0, a)); return; }
          names().forEach(function (f) {
            if (p !== '.' && f.indexOf(p + '/') !== 0) return;
            var rest = p === '.' ? f : f.slice(p.length + 1), name = rest.split('/')[0];
            if (seen[name]) return;
            seen[name] = 1;
            row.push(rest === name ? at(f, 0, name) : '<b class="b">' + esc(name) + '</b>');
          });
          res.push(row.length ? row.join('  ') : esc('ls: ' + a + ': No such file or directory'));
        });
        return res;
      },
      cat: function (args) {
        var res = [], number = args.indexOf('-n') >= 0;
        args = args.filter(function (a) { return a.charAt(0) !== '-'; });
        if (!args.length) return [esc('usage: cat [-n] file ...')];
        args.forEach(function (a) {
          var p = clean(a);
          if (!data.files[p]) { res.push(esc('cat: ' + a + (under(p).length ? ': Is a directory' : ': No such file or directory'))); return; }
          text(p).forEach(function (t, i) { res.push(esc(number ? ('     ' + (i + 1)).slice(-6) + '  ' + t : t)); });
        });
        return res;
      },
      grep: function (args) {
        var flags = '', rest = [], res = [], rx;
        args.forEach(function (a) { if (/^-[a-zA-Z]+$/.test(a) && !rest.length) flags += a.slice(1); else rest.push(a); });
        if (!rest.length) return [esc('usage: grep [-in] pattern [file ...]')];
        try { rx = new RegExp(rest[0], flags.indexOf('i') >= 0 ? 'gi' : 'g'); }
        catch (e) { rx = new RegExp(rest[0].replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'g'); }
        var where = [];
        (rest.length > 1 ? rest.slice(1) : ['.']).forEach(function (a) {
          var hit = under(a);
          if (!hit.length) res.push(esc('grep: ' + a + ': No such file or directory'));
          hit.forEach(function (f) { if (where.indexOf(f) < 0) where.push(f); });
        });
        var named = where.length > 1, numbered = flags.indexOf('n') >= 0;
        where.forEach(function (f) {
          text(f).forEach(function (t, i) {
            var line = '', pos = 0, m;
            rx.lastIndex = 0;
            while ((m = rx.exec(t)) && m[0]) { line += esc(t.slice(pos, m.index)) + '<b class="r">' + esc(m[0]) + '</b>'; pos = rx.lastIndex; }
            if (!pos) return;
            var label = (named ? f : '') + (named && numbered ? ':' : '') + (numbered ? i + 1 : '');
            res.push((label ? at(f, i + 1, label) + ':' : '') + line + esc(t.slice(pos)));
          });
        });
        return res;
      },
      git: function (args) {
        var sub = args.shift();
        if (sub === 'status') return status(args);
        if (sub === 'log') return log(args);
        if (sub === 'blame') return blame(args);
        if (sub === 'diff') return changes(args);
        if (sub === 'show') return print(args);
        if (sub === 'branch') return branches(args);
        if (!sub || sub === 'help' || sub === '--help') return [esc('usage: git ' + subs.join(' | '))];
        if (writes.indexOf(sub) >= 0) return readOnly();
        var like = near(sub, subs.concat(writes));
        return [esc("git: '" + sub + "' is not a git command. See 'git --help'.")].concat(like ? ['', esc('The most similar command is'), esc('\t' + like)] : [dim('# The demo answers ' + subs.join(', ') + '.')]);
      }
    };

    var run = function (line) {
      line = line.trim();
      say('<span class="ps">' + prompt + '</span> ' + esc(line));
      if (!line) return;
      if (past[past.length - 1] !== line) past.push(line);
      pastAt = past.length;
      var argv = (line.match(/"[^"]*"|'[^']*'|\S+/g) || []).map(function (a) { return /^(["']).*\1$/.test(a) ? a.slice(1, -1) : a; });
      var name = argv.shift();
      if (name === 'clear') { out.innerHTML = ''; return; }
      var answer = function () {
        var like = near(name, Object.keys(commands).concat(['clear']));
        var res = commands.hasOwnProperty(name) ? commands[name](argv) : [esc('zsh: command not found: ' + name), dim(like ? '# Did you mean ' + like + '? help lists what the demo answers.' : '# A demo: help lists what it answers.')];
        if (res.length) say(res.join('\n'));
      };
      if (data) answer(); else load().then(answer, function () { asked = null; say(dim('# The demo could not fetch its repository. Try again in a moment.')); });
    };
    var openTerm = function (on, focus) {
      gw.classList.toggle('term', on);
      if (on) gw.classList.add('used');
      all('[data-gw="term"]').forEach(function (x) {
        x.setAttribute('aria-expanded', on ? 'true' : 'false');
        if (x.dataset.open) x.textContent = on ? x.dataset.close : x.dataset.open;
      });
      if (!on) return;
      if (!greeted) {
        greeted = true;
        say('<span class="note"># A demo over the repository in the window. Try ' + ['git log --oneline', 'git diff --stat', 'git show 6ff9407', 'grep -n formatDuration src', 'help'].map(function (c) {
          return '<button type="button" data-run="' + c + '">' + c + '</button>';
        }).join(', ') + '</span>');
      }
      load().catch(function () { asked = null; });
      // A phone zooms in on a small field that takes the focus, so there the reader taps it.
      if (focus && window.matchMedia && matchMedia('(hover: hover)').matches) input.focus({ preventScroll: true });
    };
    form.addEventListener('submit', function (e) { e.preventDefault(); var v = input.value; input.value = ''; run(v); });
    input.addEventListener('keydown', function (e) {
      if (e.key === 'ArrowUp' || e.key === 'ArrowDown') {
        pastAt = Math.max(0, Math.min(past.length, pastAt + (e.key === 'ArrowUp' ? -1 : 1)));
        input.value = past[pastAt] || '';
        e.preventDefault();
      } else if (e.key === 'l' && e.ctrlKey) { out.innerHTML = ''; e.preventDefault(); }
      else if (e.key === 'Tab' && !e.shiftKey && !e.altKey && !e.ctrlKey && !e.metaKey && input.value.trim() && data) {
        // Tab completes while there is something to complete; in an empty field it moves on as usual.
        var v = input.value.slice(0, input.selectionStart), words = v.split(/\s+/), word = words[words.length - 1], first = words.length === 1, list;
        if (first) list = Object.keys(commands).concat(['clear']).map(function (c) { return c + ' '; });
        else if (words[0] === 'git' && words.length === 2) list = subs.map(function (c) { return c + ' '; });
        else if (words[0] === 'git' && words[1] === 'show') list = data.log.concat(data.side).map(function (c) { return c[0] + ' '; });
        else {
          var dir = word.slice(0, word.lastIndexOf('/') + 1), seen = {};
          list = [];
          names().forEach(function (f) {
            if (f.indexOf(dir) !== 0) return;
            var rest = f.slice(dir.length), name = rest.split('/')[0], full = dir + name + (rest === name ? ' ' : '/');
            if (!seen[full]) { seen[full] = 1; list.push(full); }
          });
        }
        list = list.filter(function (c) { return c.indexOf(word) === 0; });
        e.preventDefault();
        if (!list.length) return;
        var common = list[0];
        list.forEach(function (c) { while (c.indexOf(common) !== 0) common = common.slice(0, -1); });
        if (common.length > word.length) {
          input.value = v.slice(0, v.length - word.length) + common + input.value.slice(input.selectionStart);
          input.selectionStart = input.selectionEnd = v.length - word.length + common.length;
        } else if (list.length > 1) {
          say('<span class="ps">' + prompt + '</span> ' + esc(input.value));
          say(esc(list.map(function (c) { return c.trim().replace(/^.*\/(?=.)/, ''); }).join('  ')));
        }
      }
    });
    scr.addEventListener('click', function (e) {
      var b = e.target.closest ? e.target.closest('button') : null, sel = window.getSelection && window.getSelection();
      if (!b) { if (!sel || sel.isCollapsed) input.focus({ preventScroll: true }); return; }
      if (b.dataset.run) run(b.dataset.run);
      else if (b.dataset.id) showCommit(b.dataset.id);
      else if (b.dataset.at) openFile(b.dataset.at.slice(0, b.dataset.at.lastIndexOf(':')), +b.dataset.at.slice(b.dataset.at.lastIndexOf(':') + 1));
    });
    all('[data-gw="term"]').forEach(function (x) { x.hidden = false; x.addEventListener('click', function () { openTerm(!is(gw, 'term'), true); }); });
    term.hidden = false;
    shown = {
      run: function (line) { openTerm(true, false); run(line); },
      close: function () { openTerm(false, false); out.innerHTML = ''; greeted = false; }
    };
  }

  // While the headline turns its first line, the window shows what the line says: a line's history for
  // Navigate, the log in the terminal for Browse, the whole script's history for Know, and the changes
  // again for Read. It stops for good at the reader's first click or key in the window.
  var touched = false;
  [gw].concat(all('.try')).forEach(function (el) {
    ['pointerdown', 'keydown'].forEach(function (ev) { el.addEventListener(ev, function (e) { if (e.isTrusted) touched = true; }, true); });
  });
  document.addEventListener('headline', function (e) {
    if (touched || current !== CARD) return;
    if (shown) shown.close();
    if (e.detail === 'Navigate') show(5, 5);
    else if (e.detail === 'Know') show(1, 18);
    else show(0, 0);
    if (e.detail === 'Browse' && shown) shown.run('git log --oneline --graph -8');
    gw.classList.remove('used');   // the reader has not tried it yet, so the tip comes back with the changes
  });

  all('.try').forEach(function (x) { x.hidden = false; });
  gw.classList.add('live');
})();
