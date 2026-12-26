// The window at the top of the front page: Code History for the lines the reader picks. The lines, the
// commit behind each and their earlier versions are in the page already; this only opens and folds them.
(function () {
  var gw = document.getElementById('gw');
  if (!gw || !(window.CSS && CSS.supports && CSS.supports('width', '1cqw'))) return;
  var code = gw.querySelector('.gw-code'), keys = code.querySelector('.keys'), lines = code.querySelector('.lines');
  var path = gw.querySelector('.path'), crumbs = path.innerHTML;
  var rows = Array.prototype.slice.call(lines.children), keyRows = Array.prototype.slice.call(keys.children);
  var last = 0;
  rows.forEach(function (li) { if (li.classList.contains('ln')) last = +li.dataset.n; });
  var picked = [0, 0];   // first and last line shown with their history, 0 for none
  var caret = 0;         // the line the arrow keys are on
  function all(s) { return Array.prototype.slice.call(document.querySelectorAll(s)); }

  function show(a, b) {
    if (a > b) { var t = a; a = b; b = t; }
    picked = [a, b];
    var used = {};
    rows.forEach(function (li) {
      var n = +li.dataset.n, on = a > 0 && n >= a && n <= b && !li.classList.contains('del') && !li.classList.contains('fold');
      li.classList.toggle('on', on);
      if (on) used[li.dataset.c] = 1;
    });
    keyRows.forEach(function (li) { li.classList.toggle('on', !!used[li.dataset.c]); });
    gw.dataset.mode = a ? 'history' : 'diff';
    if (a) gw.classList.add('used');
    if (!a) path.innerHTML = crumbs;
    else path.textContent = 'History of ' + (a === 1 && b === 18 ? 'script' : a === b ? 'line ' + a : 'lines ' + a + '–' + b) + ' in TrailCard.vue';
    all('[data-gw="back"]').forEach(function (x) { x.hidden = !a; });
    if (a) code.scrollTop = 0;
  }
  function lineOf(node) {
    while (node && node !== lines && !(node.nodeType === 1 && node.dataset.n)) node = node.parentNode;
    return node && node !== lines ? +node.dataset.n : 0;
  }
  function moveTo(n) {
    caret = Math.max(1, Math.min(last, n));
    rows.forEach(function (li) { li.classList.toggle('at', li.classList.contains('ln') && +li.dataset.n === caret); });
  }

  // As in the app: select some lines, or put the caret in one.
  lines.addEventListener('click', function (e) {
    var sel = window.getSelection && window.getSelection(), a = 0, b = 0;
    if (sel && !sel.isCollapsed && lines.contains(sel.anchorNode) && lines.contains(sel.focusNode)) {
      a = lineOf(sel.anchorNode); b = lineOf(sel.focusNode);
    }
    if (!a || !b) a = b = lineOf(e.target);
    if (!a) return;
    if (e.shiftKey && picked[0]) { a = Math.min(a, picked[0]); b = Math.max(b, picked[1]); }
    else if (a === b && picked[0] === a && picked[1] === a) a = b = 0;
    moveTo(b || caret || 1);
    show(a, b);
  });
  // With the keyboard: the arrows move a caret, Shift takes more lines, Enter asks, Escape closes.
  code.tabIndex = 0;
  code.addEventListener('keydown', function (e) {
    var step = e.key === 'ArrowDown' ? 1 : e.key === 'ArrowUp' ? -1 : 0;
    if (step) {
      var from = caret || 1;
      moveTo(caret ? caret + step : 1);
      if (e.shiftKey) show(Math.min(picked[0] || from, caret), Math.max(picked[1] || from, caret));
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
    rows.concat(keyRows).forEach(function (x) { x.classList.toggle('lit', !!li && (x.dataset.c === li.dataset.c || x.classList.contains('key'))); });
  });
  keys.addEventListener('mouseleave', function () { code.classList.remove('lit'); });
  document.addEventListener('keydown', function (e) { if (e.key === 'Escape' && picked[0]) show(0, 0); });
  all('[data-gw="script"]').forEach(function (x) { x.addEventListener('click', function () { show(1, 18); }); });
  all('[data-gw="back"]').forEach(function (x) { x.addEventListener('click', function () { show(0, 0); }); });
  all('.try').forEach(function (x) { x.hidden = false; });
  gw.classList.add('live');
})();
