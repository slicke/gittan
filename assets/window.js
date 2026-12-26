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

  // The terminal. It answers eight commands from the same data, and a commit id or a file:line in its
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
      var graph = false, one = false, max = 1e9, res = [], by = {}, i;
      for (i = 0; i < args.length; i++) {
        var a = args[i], m = /^-n?(\d+)$/.exec(a);
        if (a === '--graph') graph = true;
        else if (a === '--oneline') one = true;
        else if (m) max = +m[1];
        else if (a === '-n' || a === '--max-count') max = +args[++i] || max;
        else if (a.charAt(0) !== '-') return [dim('# The demo has the log of main as a whole, not of one file or branch.')];
      }
      if (!one) res.push(dim('# The demo keeps to --oneline.'));
      data.log.forEach(function (c) { by[c[0]] = c; });
      (graph ? data.graph : data.log.map(function (c) { return ['', c[0]]; })).forEach(function (g) {
        if (g[1] ? max-- <= 0 : max <= 0) return;
        res.push(esc(g[0]) + (g[1] ? id(g[1]) + deco(by[g[1]][2]) + ' ' + esc(by[g[1]][1]) : ''));
      });
      return res;
    };
    var blame = function (args) {
      args = args.filter(function (a) { return a.charAt(0) !== '-'; });
      if (!args.length) return [esc('usage: git blame file')];
      var p = clean(args[0]), b = data.blame[p];
      if (!data.files[p]) return [esc("fatal: no such path '" + args[0] + "' in HEAD")];
      if (!b) return [dim('# The demo has the blame of ' + Object.keys(data.blame)[0] + ' only.')];
      var today = new Date().toISOString().slice(0, 10);
      return text(p).map(function (t, i) {
        var who = data.by[b[i]] || ['Not Committed Yet', today];
        return (b[i] ? id(b[i]) : '<span class="y">0000000</span>') + esc(' (' + (who[0] + '                 ').slice(0, 17) + ' ' + who[1] + ' ' + ('  ' + (i + 1)).slice(-2) + ') ' + t);
      });
    };
    var commands = {
      help: function () {
        return ['The demo answers for trailhead, the repository in the window:', '',
          '  git status            what is changed', '  git log --oneline     the commits on main, --graph draws the branches',
          '  git blame FILE        who wrote each line of TrailCard.vue', '  grep -n WORD [PATH]   the lines that hold a word',
          '  ls [DIR]              the files', '  cat FILE              a file, -n numbers its lines', '  clear', '',
          'An underlined commit id or file:line opens in the window above.'].map(esc);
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
        return [esc(sub ? "git: '" + sub + "' is not a git command the demo has: it answers status, log and blame." : 'usage: git status | log | blame')];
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
        var res = commands.hasOwnProperty(name) ? commands[name](argv) : [esc('zsh: command not found: ' + name), dim('# A demo: help lists what it answers.')];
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
        say('<span class="note"># A demo over the repository in the window. Try ' + ['git log --oneline', 'grep -n formatDuration src', 'git blame ' + CARD, 'git status', 'help'].map(function (c) {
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
