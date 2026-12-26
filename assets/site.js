(function () {
  var root = document.documentElement;
  var dark = window.matchMedia('(prefers-color-scheme: dark)');
  function all(s, r) { return Array.prototype.slice.call((r || document).querySelectorAll(s)); }

  // The theme button overrides the system, and the screenshots follow it.
  function sync() {
    var t = root.getAttribute('data-theme');
    var m = t === 'dark' ? 'all' : t === 'light' ? 'not all' : '(prefers-color-scheme: dark)';
    all('source[data-dark]').forEach(function (s) { s.media = m; });
    var to = (t || (dark.matches ? 'dark' : 'light')) === 'dark' ? 'light' : 'dark';
    all('.theme').forEach(function (b) { b.setAttribute('aria-label', 'Switch to the ' + to + ' theme'); b.title = b.getAttribute('aria-label'); });
  }
  all('.theme').forEach(function (b) {
    b.addEventListener('click', function () {
      var now = root.getAttribute('data-theme') || (dark.matches ? 'dark' : 'light');
      var next = now === 'dark' ? 'light' : 'dark';
      if ((next === 'dark') === dark.matches) {
        root.removeAttribute('data-theme');
        try { localStorage.removeItem('theme'); } catch (e) {}
      } else {
        root.setAttribute('data-theme', next);
        try { localStorage.setItem('theme', next); } catch (e) {}
      }
      sync();
    });
  });
  sync();
  // With no choice made the page follows the system, and so does the button's name.
  if (dark.addEventListener) dark.addEventListener('change', sync);

  // The reader's system: its row is marked and the button at the top gives its file.
  // Haiku's browser calls itself a Macintosh and FreeBSD says X11, so those two are asked first.
  var ua = navigator.userAgent;
  var plat = (navigator.userAgentData && navigator.userAgentData.platform) || navigator.platform || '';
  var mobile = /Android|iPhone|iPad|iPod/i.test(ua) || (/Mac/i.test(plat) && navigator.maxTouchPoints > 1);
  var os = mobile ? null : /Haiku/i.test(ua + plat) ? 'haiku' : /FreeBSD/i.test(ua + plat) ? 'freebsd'
    : /Mac/i.test(plat) ? 'mac' : /Win/i.test(plat) ? 'win' : /Linux|X11/i.test(plat + ua) ? 'linux' : null;
  if (os && os !== 'mac') all('kbd').forEach(function (k) {
    k.textContent = k.textContent.replace('⌘', 'Ctrl+').replace('⌥', 'Alt+').replace('⇧', 'Shift+');
  });
  // Which Gittan the downloads give is asked of GitHub, as trndi.app does, so no release has to touch
  // the site. The line stays hidden when the answer does not come.
  var rel = document.getElementById('release');
  if (rel && window.fetch) fetch('https://api.github.com/repos/slicke/gittan/releases/latest')
    .then(function (r) { return r.ok ? r.json() : Promise.reject(); })
    .then(function (d) {
      var build = /^build-(\d+)$/.exec(d.tag_name || '');
      var day = new Date(d.published_at).toLocaleDateString('en-GB', { day: 'numeric', month: 'long', year: 'numeric' });
      if (!d.name || day === 'Invalid Date') return;
      rel.querySelector('b').textContent = 'Gittan ' + d.name + (build ? ', build ' + build[1] : '') + ', ' + day;
      rel.hidden = false;
    })
    .catch(function () {});

  // The headline's first line says once what else the window is for, then comes back to where it began.
  // It stays as written for a reader who asked for less motion and where a longer line would not fit.
  var turn = document.querySelector('.hero h1 span');
  if (turn && turn.querySelector('mark') && window.matchMedia && !matchMedia('(prefers-reduced-motion: reduce)').matches) {
    var h1 = turn.parentNode, lines = [['Navigate', 'code'], ['Browse', 'repo'], ['Know', 'code'], ['Read', 'change']], at = 0;
    var write = function (el, l) { el.innerHTML = l[0] + ' the <mark data-w="' + l[1] + '">' + l[1] + '</mark>.'; };
    var probe = turn.cloneNode(true), fits = true;
    probe.style.cssText = 'position:absolute;visibility:hidden;white-space:nowrap;display:inline-block';
    h1.appendChild(probe);
    lines.forEach(function (l) { write(probe, l); if (probe.offsetWidth > h1.clientWidth) fits = false; });
    h1.removeChild(probe);
    // Like a counter: the new line rolls up from below while the old one rolls out at the top.
    var next = function () {
      var old = turn.firstChild, line = document.createElement('i');
      write(line, lines[at]);
      line.className = 'new down';
      turn.appendChild(line);
      void line.offsetWidth;
      old.classList.add('up');
      line.classList.remove('down');
      setTimeout(function () { if (old.parentNode) turn.removeChild(old); }, 500);
      // The window under the headline shows what the line says: window.js listens.
      if (window.CustomEvent) document.dispatchEvent(new CustomEvent('headline', { detail: lines[at][0] }));
      if (++at < lines.length) setTimeout(next, 3200);
    };
    if (fits) {
      h1.setAttribute('aria-label', h1.textContent.replace(/\s+/g, ' ').trim());
      var first = document.createElement('i');
      while (turn.firstChild) first.appendChild(turn.firstChild);
      turn.appendChild(first);
      turn.classList.add('roll');
      setTimeout(next, 4200);
    }
  }

  var row = os && document.querySelector('.systems [data-os="' + os + '"]');
  var get = document.getElementById('get');
  if (!row || !get) return;
  row.classList.add('mine');
  var main = row.querySelector('.button');
  // A Mac's user agent says Intel either way, so only Linux is told apart here.
  var arm = os === 'linux' && /aarch64|arm64|armv8/i.test(ua + ' ' + plat) && row.querySelector('[data-arm]');
  get.href = (arm || main).href;
  get.textContent = 'Download for ' + { mac: 'macOS', win: 'Windows', linux: 'Linux', haiku: 'Haiku', freebsd: 'FreeBSD' }[os];
  document.getElementById('get-sub').innerHTML = (arm ? 'arm64 .deb' : main.dataset.label) + '. <a href="#download">Other files and systems</a>';
})();
