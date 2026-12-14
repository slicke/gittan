# Gittan. A thin wrapper around lazbuild.

LAZBUILD ?= lazbuild
LPI ?= Gittan.lpi

# Unix: the macOS installer leaves lazbuild in /Applications/lazarus and
# fpcupdeluxe keeps it under ~/fpcupdeluxe, neither on PATH. Try those, as
# Trndi's Makefile does, when LAZBUILD was not set and PATH has none. The
# shell tests the paths, since wildcard and firstword split at spaces (a
# home folder with one in its name); the recipes quote $(LAZBUILD).
ifneq ($(OS),Windows_NT)
  ifeq ($(origin LAZBUILD),file)
    ifeq ($(shell command -v lazbuild 2>/dev/null),)
      LAZBUILD_FOUND := $(shell for f in /Applications/lazarus/lazbuild \
        "$(HOME)/fpcupdeluxe/lazarus/lazbuild"; do \
        if [ -x "$$f" ]; then echo "$$f"; break; fi; done)
      ifneq ($(LAZBUILD_FOUND),)
        LAZBUILD := $(LAZBUILD_FOUND)
      endif
    endif
  endif
endif

ifeq ($(OS),Windows_NT)
  WIDGETSET ?= win32
else ifeq ($(shell uname -s),Darwin)
  WIDGETSET ?= cocoa
else ifeq ($(shell uname -s),Haiku)
  # qt6, through HaikuPorts' libqt6pas (pkgman install libqt6pas): a gtk3
  # Gittan links there but does not start, as Haiku's GTK 3 lacks symbols
  # the LCL's gtk3 binding imports.
  WIDGETSET ?= qt6
else
  # gtk3: GTK draws its own window decoration under Wayland, so a form can
  # take the title bar (gtk_window_set_titlebar) and keep the shadow and
  # the rounded corners; Qt 6 would need a frameless window without them.
  WIDGETSET ?= gtk3
endif

ifeq ($(shell uname -s),Darwin)
  # FPC 3.2.x's DWARF 3 writer stops with an internal error on Objective-C
  # classes; DWARF 2 works and LLDB reads it.
  DEBUG_FLAGS := --opt=-g --opt=-gw2 --opt=-gl
else
  DEBUG_FLAGS := --opt=-g --opt=-gl
endif

# The target CPU, for a cross build: `make CPU=x86_64` on Apple Silicon
# builds the Intel macOS Gittan (FPC's macOS installer has ppcx64 and its
# units). Empty builds for the machine's own. The units go in
# lib/<cpu>-<os>-release, apart from the native build's, and the tests in
# tests/lib/<cpu>, but the executable is the same Gittan, so a cross build
# replaces the native one.
CPU ?=

LAZFLAGS = --widgetset=$(WIDGETSET) $(if $(CPU),--cpu=$(CPU))

# The version, Major.Minor from Gittan.lpi's version info and the build
# number CI passes as GITTAN_BUILD (0 in a local build): 0.9.123. Lazarus
# leaves a number that is 0 out of the .lpi, so a missing one is 0.
# `make version` prints it, for CI. Not named GITTAN_VERSION, which CI sets
# for gittan.update: make would export its own value in place of it, also
# where CI leaves it empty.
lpi_version_nr = $(or $(shell sed -n -E 's/.*<$(1)VersionNr Value="([0-9]+)".*/\1/p' $(LPI)),0)
APP_VERSION := $(call lpi_version_nr,Major).$(call lpi_version_nr,Minor).$(or $(GITTAN_BUILD),0)

# Gittan.lpi has two build modes: Release (-O2, no debug info, smart linked
# and stripped, its units in lib/<cpu>-<os>-release) for build, rebuild and
# run, which CI ships, and Default (debug info, line info) for debug.
# lazbuild's --opt can add flags but never take -g away, so a mode it is.
RELEASE_MODE := --bm=Release
DEBUG_MODE := --bm=Default

# Unit tests. tests/gittantests.lpr is a console program over the non-visual
# units in src/core (a tests/test<name>.pp each), built with fpc alone: no
# LCL, no lazbuild.
FPC ?= fpc
TESTBIN := tests/gittantests
TESTLIB := tests/lib$(if $(CPU),/$(CPU))
# make test runs each test as a process of its own, TEST_JOBS at a time
# (tests/parallel.sh; empty is one per processor). TEST_JOBS=1 runs them
# all in one process, as CI does unless told (CI is set on GitHub's
# runners, whose Linux and macOS legs pass TEST_JOBS= for parallel ones;
# the FreeBSD leg passes TEST_JOBS=1, its VM has no CI): the other legs
# read the runner's own output and trace. TEST_ARGS (a --suite, say) and
# GITTAN_TEST_TRACE (Haiku's leg, whose VM has no CI either) run in one
# process whatever TEST_JOBS says, since the parallel run passes neither on.
TEST_JOBS ?= $(if $(CI),1,)
TEST_SERIAL := $(if $(filter 1,$(TEST_JOBS))$(TEST_ARGS)$(GITTAN_TEST_TRACE),1,)

# The extension engine (gittan.ext.quickjs) links quickjs-ng and its ABI
# shim, prebuilt per target in externals/quickjs/prebuilt/<cpu>-<os>, the
# folder Gittan.lpi's library path names ($(TargetCPU)-$(TargetOS); FPC says
# aarch64 where uname says arm64). An executable finds them beside itself
# (an rpath of @loader_path on macOS, $ORIGIN on Linux; Windows looks there
# anyway), so the build copies them there: into the bundle's Contents/MacOS,
# beside Gittan on Linux and Windows, and beside the test binary. The Linux
# engine ships as libqjs.so.<version> alone; the SONAME links -lqjs resolves
# through are not in git (a checkout onto NTFS flattens them), so qjs-links
# makes them before a link and stage_qjs after a copy.
ifeq ($(OS),Windows_NT)
  QJS_OS := win64
  QJS_HOST_CPU := x86_64
  QJS_LIBS := libqjs.dll tqshim.dll
  QJS_RPATH :=
else ifeq ($(shell uname -s),Darwin)
  QJS_OS := darwin
  QJS_HOST_CPU := $(shell uname -m | sed s/arm64/aarch64/)
  QJS_LIBS := libqjs.dylib libtqshim.dylib
  QJS_RPATH := -k-rpath -k@loader_path
else ifeq ($(shell uname -s),FreeBSD)
  # FPC names the target x86_64-freebsd where uname -m says amd64.
  QJS_OS := freebsd
  QJS_HOST_CPU := $(shell uname -m | sed -e s/amd64/x86_64/ -e s/arm64/aarch64/)
  QJS_LIBS := libqjs.so.[0-9]*.[0-9]*.[0-9]* libtqshim.so
  # FPC links on the BSDs and Haiku through a shell, with the -k options
  # as they are, so the shell would take $ORIGIN for a variable and leave
  # the rpath empty: fpc gets \$ORIGIN, as Gittan.lpi gives it.
  QJS_RPATH := -k-rpath=\\\$$ORIGIN
else ifeq ($(shell uname -s),Haiku)
  # Haiku says BePC for 32-bit x86 and arm64 where FPC says i386 and aarch64.
  QJS_OS := haiku
  QJS_HOST_CPU := $(shell uname -m | sed -e s/BePC/i386/ -e s/arm64/aarch64/)
  QJS_LIBS := libqjs.so.[0-9]*.[0-9]*.[0-9]* libtqshim.so
  # Through a shell, as on FreeBSD.
  QJS_RPATH := -k-rpath=\\\$$ORIGIN
else
  QJS_OS := linux
  QJS_HOST_CPU := $(shell uname -m)
  QJS_LIBS := libqjs.so.[0-9]*.[0-9]*.[0-9]* libtqshim.so
  QJS_RPATH := -k-rpath=\$$ORIGIN
endif
QJS_CPU := $(or $(CPU),$(QJS_HOST_CPU))
QJS_DIR := externals/quickjs/prebuilt/$(QJS_CPU)-$(QJS_OS)

# Where the executable finds the libraries: beside it in the project root,
# and in the bundle's Contents/MacOS on macOS, whose Gittan is a link to
# the root's but is loaded by its own path. The root's copies go in before
# the link too: ld takes a library from the current folder before the
# library path, so a stale copy there is what the executable would be
# linked against.
define stage_qjs_app
	$(call stage_qjs,.)
	@if [ -d "$(BUNDLE)/Contents/MacOS" ]; then :; else exit 0; fi
	$(if $(filter darwin,$(QJS_OS)),$(call stage_qjs,$(BUNDLE)/Contents/MacOS))
endef

# Copies the two libraries into the folder $(1), making the Linux links.
define stage_qjs
	@if [ -d "$(QJS_DIR)" ]; then \
	  mkdir -p "$(1)"; \
	  cp -L $(addprefix $(QJS_DIR)/,$(QJS_LIBS)) "$(1)/" || exit 1; \
	  real=$$(cd "$(1)" && ls libqjs.so.[0-9]*.[0-9]*.[0-9]* 2>/dev/null | head -1); \
	  if [ -n "$$real" ]; then \
	    (cd "$(1)" && ln -sf "$$real" libqjs.so.0 && ln -sf libqjs.so.0 libqjs.so); \
	  fi; \
	else \
	  echo "warning: $(QJS_DIR) is missing; the extensions will not start" >&2; \
	fi
endef

# Syntax highlighting. vendor/CudaText-lexers keeps each EControl lexer in a
# subfolder of its own, but TecLexerList loads *.lcf from one flat folder, so
# copy them all into $(LEXLIB) beside the executable. Rebuilt on every build;
# it is a few hundred small files. GITTAN_LEXLIB points the app elsewhere.
# lexers/ holds Gittan's own lexers in the same layout.
LEXERS_SRC := vendor/CudaText-lexers
LEXERS_OWN := lexers
LEXLIB := lexlib

# Vendored packages, in dependency order: the list is VENDOR_PACKAGES in
# .github/workflows/build.yml, and a new package goes in both and in make.ps1. `make deps`
# registers each with --add-package-link and compiles it, after a fresh clone
# or a submodule move; `make ide` installs ATFlatControls and ATSynEdit in the
# Lazarus IDE (IDE_PACKAGES) and rebuilds it, so it is built with ATSynEdit,
# ATFlatControls, EncConv and BGRABitmap, with the IDE's own build profile (its
# widgetset too).
VENDOR_PACKAGES := \
  vendor/ATFlatControls/atflatcontrols/atflatcontrols_package.lpk \
  vendor/EncConv/encconv/encconv_package.lpk \
  vendor/BGRABitmap/bgrabitmap/bgrabitmappack.lpk \
  vendor/ATSynEdit/atsynedit/atsynedit_package.lpk \
  vendor/EControl/econtrol/econtrol_package.lpk \
  vendor/ATSynEdit_Ex/atsynedit_ex/atsynedit_ex_package.lpk \
  vendor/metadarkstyle/metadarkstyle.lpk \
  vendor/lazink/lazink.lpk

# Before every build vendor-check warns, without stopping the build, when a
# submodule is not checked out at the commit Gittan records (after a pull with
# no `git submodule update`; a move not yet added is warned of too), and when a
# package the IDE is built with has moved since the last `make ide`, which
# writes their commits into IDE_STAMP (no file, no warning). Outside a git
# checkout it says nothing. `make outdated` fetches every submodule's remote
# and lists the commits upstream has that the checkout lacks; it is the only
# one that needs the network, so no build runs it.
IDE_VENDOR := vendor/ATFlatControls vendor/EncConv vendor/BGRABitmap vendor/ATSynEdit
# The packages `make ide` installs in the IDE (--add-package) before it
# rebuilds it, so the form designer knows the controls of Gittan's forms
# (TATSynEdit, the ATFlatControls); EncConv and BGRABitmap come with
# ATSynEdit, which requires them.
IDE_PACKAGES := \
  vendor/ATFlatControls/atflatcontrols/atflatcontrols_package.lpk \
  vendor/ATSynEdit/atsynedit/atsynedit_package.lpk
IDE_STAMP := .ide-vendor

# Application icon. The artwork comes finished: icons/gittan-mac.png is the
# macOS icon at 1024 pixels and icons/png/gittan-<n>.png the Windows and Linux
# one at each size; `make icons` packs them with tools/makeicons.swift (macOS
# only) into icons/Gittan.icns and Gittan.ico. Lazarus
# compiles Gittan.ico into the executable for Windows and Linux, but writes no
# icon into the macOS bundle it creates, so every Darwin build copies the .icns
# into Gittan.app and names it in Info.plist. A fresh bundle's Info.plist has
# the project title as CFBundleName with its "&" unescaped, which no plist
# reader accepts; escape it and name the bundle Gittan before adding the icon.
# Its versions (0.1 and 1 from lazbuild) become APP_VERSION.
# macOS 26 and later take the icon from icons/Assets.car instead (named by
# CFBundleIconName), which `make icons` compiles from the Icon Composer document
# icons/Gittan.icon with Xcode's actool; without it they put the .icns on a
# grey tile of their own.
ICON_MAC_SRC ?= icons/gittan-mac.png
ICON_PNG_DIR ?= icons/png
ACTOOL ?= $(or $(wildcard /Applications/Xcode.app/Contents/Developer/usr/bin/actool),$(shell xcrun --find actool 2>/dev/null),actool)
BUNDLE := Gittan.app
ifeq ($(shell uname -s),Darwin)
define bundle_icon
	@set -e; plist="$(BUNDLE)/Contents/Info.plist"; \
	if [ -d "$(BUNDLE)/Contents" ]; then \
	  mkdir -p "$(BUNDLE)/Contents/Resources"; \
	  cp icons/Gittan.icns "$(BUNDLE)/Contents/Resources/Gittan.icns"; \
	  cp icons/Assets.car "$(BUNDLE)/Contents/Resources/Assets.car"; \
	  sed -i '' -E 's/&([^a-zA-Z#]|$$)/\&amp;\1/g' "$$plist"; \
	  /usr/libexec/PlistBuddy -c 'Set :CFBundleName Gittan' "$$plist"; \
	  /usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString $(APP_VERSION)' "$$plist"; \
	  /usr/libexec/PlistBuddy -c 'Set :CFBundleVersion $(APP_VERSION)' "$$plist"; \
	  /usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$$plist" >/dev/null 2>&1 || \
	    /usr/libexec/PlistBuddy -c 'Add :CFBundleIconFile string Gittan.icns' "$$plist"; \
	  /usr/libexec/PlistBuddy -c 'Print :CFBundleIconName' "$$plist" >/dev/null 2>&1 || \
	    /usr/libexec/PlistBuddy -c 'Add :CFBundleIconName string Gittan' "$$plist"; \
	  plutil -lint "$$plist" >/dev/null; \
	  touch "$(BUNDLE)"; \
	fi
endef
else
define bundle_icon
endef
endif

.PHONY: all build debug rebuild run clean help lexlib icons wordmark dialogicon test deps ide vendor-check outdated desktop packages app version

all: build

help:
	@echo "Targets:"
	@echo "  build     Build $(LPI) optimized, without debug info (default)"
	@echo "  debug     Build with debug info (DWARF 2 on macOS)"
	@echo "  rebuild   Build with every unit recompiled (-B)"
	@echo "  run       Build, then start Gittan (RUN_ARGS forwards arguments)"
	@echo "  test      Build and run the unit tests in tests/, in parallel (TEST_JOBS=1 runs them in one process, TEST_ARGS forwards options)"
	@echo "  lexlib    Copy the lexers from $(LEXERS_SRC) and $(LEXERS_OWN) into $(LEXLIB)/ (part of every build)"
	@echo "  deps      Register the vendored packages with lazbuild and compile them"
	@echo "  ide       Install ATSynEdit and ATFlatControls in the Lazarus IDE and rebuild it (also after ATSynEdit, ATFlatControls, EncConv or BGRABitmap moves)"
	@echo "  outdated  Fetch the vendored packages' remotes and list the commits upstream is ahead"
	@echo "  wordmark  Write src/ui/gittan.wordmark.inc from icons/wordmark/gittan-wordmark-<theme>.png"
	@echo "  dialogicon Write src/ui/gittan.dialogicon.inc from icons/dialog/gittan-dialog-<n>.png"
	@echo "  desktop   Install app.gittan.Gittan.desktop and the icons for ./Gittan in ~/.local/share (Linux)"
	@echo "  version   Print the version, $(APP_VERSION) (Major.Minor from $(LPI), GITTAN_BUILD)"
	@echo "  packages  Build the Linux .deb and .rpm into pkg/ (needs fpm and rpmbuild)"
	@echo "  app       Build $(APP), the macOS app as it ships: binary, lexers and libraries inside, signed ad hoc"
	@echo "  icons     Pack Gittan.icns and Gittan.ico from ICON_MAC_SRC=$(ICON_MAC_SRC) and ICON_PNG_DIR=$(ICON_PNG_DIR) (macOS only)"
	@echo "  clean     Remove lib/, $(LEXLIB)/, the test build and the binary"
	@echo "Current: WIDGETSET=$(WIDGETSET) CPU=$(or $(CPU),native) LAZBUILD=$(LAZBUILD)"

build: vendor-check lexlib qjs-links
	$(call stage_qjs,.)
	"$(LAZBUILD)" $(LAZFLAGS) $(RELEASE_MODE) $(LPI)
	$(bundle_icon)
	$(stage_qjs_app)

debug: vendor-check lexlib qjs-links
	$(call stage_qjs,.)
	"$(LAZBUILD)" $(LAZFLAGS) $(DEBUG_MODE) $(DEBUG_FLAGS) $(LPI)
	$(bundle_icon)
	$(stage_qjs_app)

rebuild: vendor-check lexlib qjs-links
	$(call stage_qjs,.)
	"$(LAZBUILD)" -B $(LAZFLAGS) $(RELEASE_MODE) $(LPI)
	$(bundle_icon)
	$(stage_qjs_app)

deps:
	@set -e; for lpk in $(VENDOR_PACKAGES); do \
	  if [ ! -f "$$lpk" ]; then \
	    echo "$$lpk is missing; run: git submodule update --init"; exit 1; fi; \
	  "$(LAZBUILD)" --add-package-link "$$lpk"; \
	  "$(LAZBUILD)" $(LAZFLAGS) "$$lpk"; \
	done

ide:
	@set -e; for lpk in $(IDE_PACKAGES); do \
	  if [ ! -f "$$lpk" ]; then \
	    echo "$$lpk is missing; run: git submodule update --init"; exit 1; fi; \
	  "$(LAZBUILD)" --add-package "$$lpk"; \
	done
	"$(LAZBUILD)" --build-ide=
	@if git rev-parse --git-dir >/dev/null 2>&1; then \
	  for d in $(IDE_VENDOR); do \
	    if [ -e "$$d/.git" ]; then echo "$$(git -C $$d rev-parse HEAD) $$d"; fi; \
	  done > $(IDE_STAMP); fi

vendor-check:
	@if git rev-parse --git-dir >/dev/null 2>&1; then \
	  git submodule status 2>/dev/null | while IFS= read -r line; do \
	    st=$$(printf '%s' "$$line" | cut -c1); rest=$${line#?}; \
	    sha=$${rest%% *}; p=$${rest#* }; p=$${p% \(*\)}; \
	    case "$$st" in \
	      -) echo "warning: $$p is not checked out; run: git submodule update --init" >&2 ;; \
	      +) rec=$$(git ls-files -s -- "$$p" | cut -d' ' -f2 | cut -c1-7); \
	         echo "warning: $$p is at $$(echo $$sha | cut -c1-7), Gittan records $$rec; run: git submodule update $$p (or git add $$p for a move you mean)" >&2 ;; \
	      U) echo "warning: $$p has a merge conflict" >&2 ;; \
	    esac; \
	  done; \
	  if [ -f $(IDE_STAMP) ]; then \
	    moved=""; for d in $(IDE_VENDOR); do \
	      [ -e "$$d/.git" ] || continue; \
	      grep -qx "$$(git -C $$d rev-parse HEAD 2>/dev/null) $$d" $(IDE_STAMP) || moved="$$moved $$d"; \
	    done; \
	    [ -z "$$moved" ] || echo "warning: the Lazarus IDE was built with older$$moved; run: make ide" >&2; \
	  fi; \
	fi

outdated:
	@git config -f .gitmodules --get-regexp '\.path$$' | while read -r key d; do \
	  if [ ! -e "$$d/.git" ]; then echo "$$d: not checked out"; continue; fi; \
	  if ! git -C "$$d" fetch -q origin 2>/dev/null; then echo "$$d: could not fetch origin"; continue; fi; \
	  git -C "$$d" remote set-head origin -a >/dev/null 2>&1; \
	  up=$$(git -C "$$d" symbolic-ref -q --short refs/remotes/origin/HEAD); \
	  if [ -z "$$up" ]; then echo "$$d: origin has no default branch"; continue; fi; \
	  n=$$(git -C "$$d" rev-list --count "HEAD..$$up"); \
	  if [ "$$n" = 0 ]; then echo "$$d: up to date with $$up"; \
	  else echo "$$d: $$n commit(s) behind $$up"; git -C "$$d" log --oneline -10 "HEAD..$$up" | sed 's/^/    /'; fi; \
	done

icons:
	swift tools/makeicons.swift "$(ICON_MAC_SRC)" "$(ICON_PNG_DIR)" icons Gittan.ico
	@set -e; out=$$(mktemp -d); \
	"$(ACTOOL)" "$(CURDIR)/icons/Gittan.icon" --compile "$$out" --platform macosx \
	  --minimum-deployment-target 11.0 --app-icon Gittan \
	  --output-partial-info-plist "$$out/partial.plist" >/dev/null; \
	cp "$$out/Assets.car" icons/Assets.car; rm -rf "$$out"; \
	echo "wrote icons/Assets.car"

# A PNG as a Pascal byte array, for the rules below: $$f the file, $$len its
# size, $$name the constant; appended to $$out. A file missing or empty
# stops the rule, which writes to $$out.new and moves it in place at the
# end, so the include is never left with an empty array.
define png_bytes
test -s $$f || { echo "$$f is missing or empty" >&2; rm -f $$out; exit 1; }; \
echo "  $$name: array[0..$$((len - 1))] of byte = (" >> $$out; \
od -An -v -tu1 $$f | awk -v total=$$len '{ for (i = 1; i <= NF; i++) { k++; \
  printf "%s%s", (c == 0 ? "    " : ""), $$i (k < total ? "," : ""); \
  if (++c == 20) { print ""; c = 0 } } } END { if (c) print "" }' >> $$out; \
echo "  );" >> $$out
endef

# The welcome view's wordmark, icons/wordmark/gittan-wordmark-<theme>.png
# (dark and light, rendered from icons/gittan-wordmark-<theme>.svg with
# Chrome headless; see spec/icon.md), as Pascal byte arrays
# (src/ui/gittan.wordmark.inc, kept in git, so a build needs neither this
# rule nor od and awk).
wordmark:
	@set -e; dest=src/ui/gittan.wordmark.inc; out=$$dest.new; \
	echo "{ Made from icons/wordmark/gittan-wordmark-<theme>.png by make wordmark. }" > $$out; \
	echo "const" >> $$out; \
	for t in Dark Light; do \
	  f=icons/wordmark/gittan-wordmark-$$(echo $$t | tr A-Z a-z).png; len=$$(wc -c < $$f | tr -d ' '); \
	  name=Wordmark$$t; $(png_bytes); \
	done; \
	mv $$out $$dest; echo "wrote $$dest"

# The dialogs' icon, icons/dialog/gittan-dialog-<n>.png (48, 96 and 144
# pixels, rendered from icons/gittan-dialog.svg with Chrome headless; see
# spec/icon.md), as Pascal byte arrays (src/ui/gittan.dialogicon.inc, kept
# in git, so a build needs neither this rule nor od and awk).
DIALOG_ICON_SIZES = 48 96 144
dialogicon:
	@set -e; dest=src/ui/gittan.dialogicon.inc; out=$$dest.new; \
	echo "{ Made from icons/dialog/gittan-dialog-<n>.png by make dialogicon. }" > $$out; \
	echo "const" >> $$out; \
	for n in $(DIALOG_ICON_SIZES); do \
	  f=icons/dialog/gittan-dialog-$$n.png; len=$$(wc -c < $$f | tr -d ' '); \
	  name=DialogIcon$$n; $(png_bytes); \
	done; \
	mv $$out $$dest; echo "wrote $$dest"

lexlib:
	@if [ ! -d "$(LEXERS_SRC)/Pascal" ]; then \
	  echo "$(LEXERS_SRC) is empty; run: git submodule update --init"; exit 1; fi
	@rm -rf "$(LEXLIB)" && mkdir -p "$(LEXLIB)"
	@find "$(LEXERS_SRC)" "$(LEXERS_OWN)" -mindepth 2 -maxdepth 2 \( -name '*.lcf' -o -name '*.cuda-lexmap' \) -exec cp -p {} "$(LEXLIB)/" \;
	@echo "Copied $$(ls "$(LEXLIB)"/*.lcf | wc -l | tr -d ' ') lexers to $(LEXLIB)/"

# macOS: started as ./Gittan, Gittan gets neither a Dock icon nor a menu bar;
# through the bundle's link it is the app, and still prints to the terminal.
ifeq ($(shell uname -s),Darwin)
  RUN_EXE := ./$(BUNDLE)/Contents/MacOS/Gittan
else
  RUN_EXE := ./Gittan
endif

# Linux: under Wayland the compositor takes a window's icon from the
# .desktop file named after its app_id (app.gittan.Gittan, which Gittan.lpr
# sets with g_set_prgname), never from the executable, and shows a generic
# one without it. The packages install dist/linux's desktop file and the
# icons system wide; `make desktop` installs them for this checkout's Gittan
# in the user's ~/.local/share, its Exec pointing here.
DESKTOP_ID := app.gittan.Gittan
XDG_DATA_HOME ?= $(HOME)/.local/share

# Copies icons/png/gittan-<n>.png into the hicolor theme under $(1).
define install_icons
	for f in $(ICON_PNG_DIR)/gittan-*.png; do \
	  n=$$(basename "$$f" .png); n=$${n#gittan-}; \
	  d="$(1)/icons/hicolor/$${n}x$${n}/apps"; mkdir -p "$$d"; \
	  cp "$$f" "$$d/$(DESKTOP_ID).png"; \
	done
endef

# The Exec line takes the folder from the shell, not from $(CURDIR) in the
# script, so a quote in its path cannot end the script: escaped as a quoted
# argument of the desktop file ("`$\ after a backslash), then its backslashes
# and percent signs doubled, then for sed's replacement.
desktop:
	@set -e; $(call install_icons,$(XDG_DATA_HOME)); \
	d="$(XDG_DATA_HOME)/applications"; mkdir -p "$$d"; \
	exe=$$(printf '%s' "$$(pwd)/Gittan" | sed -e 's/[\\"`$$]/\\&/g' -e 's/\\/\\\\/g' \
	  -e 's/%/%%/g' -e 's/[\\|&]/\\&/g'); \
	sed "s|^Exec=.*|Exec=\"$$exe\" %f|" dist/linux/$(DESKTOP_ID).desktop \
	  > "$$d/$(DESKTOP_ID).desktop"; \
	touch "$(XDG_DATA_HOME)/icons/hicolor"; \
	command -v update-desktop-database >/dev/null && update-desktop-database "$$d" || true; \
	echo "wrote $$d/$(DESKTOP_ID).desktop"

# Linux packages: a .deb and an .rpm made by fpm (gem install fpm; rpmbuild
# for the .rpm) from the release build, staged under $(PKG_ROOT) as they
# install: /usr/bin/gittan, the lexers in /usr/share/gittan/lexlib (which
# gittan.lexers finds from the executable), the desktop file, the AppStream
# metainfo and the icons. The .rpm owns /usr/share/gittan, so removing it
# takes the folder too (dpkg removes an emptied folder itself). The packages
# carry APP_VERSION.
PKG_ROOT := pkg/root
PKG_ARCH ?= native
FPM ?= fpm
FPM_FLAGS = -s dir -n gittan -v $(APP_VERSION) --license GPL-3.0-only \
  --url https://gittan.app --maintainer "Björn Lindh" \
  --description "Git Tree Analyzer & Navigator: a native git client built around the diff" \
  -C $(PKG_ROOT) -p pkg/ -f

packages: build
	@set -e; rm -rf $(PKG_ROOT); \
	mkdir -p $(PKG_ROOT)/usr/bin $(PKG_ROOT)/usr/share/gittan \
	  $(PKG_ROOT)/usr/share/applications $(PKG_ROOT)/usr/share/metainfo; \
	install -m 755 Gittan $(PKG_ROOT)/usr/bin/gittan; \
	cp -r $(LEXLIB) $(PKG_ROOT)/usr/share/gittan/lexlib; \
	mkdir -p $(PKG_ROOT)/usr/lib/gittan $(PKG_ROOT)/usr/share/doc/gittan; \
	install -m 644 $(QJS_DIR)/libqjs.so.[0-9]*.[0-9]*.[0-9]* $(PKG_ROOT)/usr/lib/gittan/libqjs.so.0; \
	install -m 644 $(QJS_DIR)/libtqshim.so $(PKG_ROOT)/usr/lib/gittan/; \
	install -m 644 externals/quickjs/LICENSE.quickjs-ng $(PKG_ROOT)/usr/share/doc/gittan/; \
	install -m 644 LICENSE $(PKG_ROOT)/usr/share/doc/gittan/LICENSE.gittan; \
	install -m 644 NOTICE $(PKG_ROOT)/usr/share/doc/gittan/; \
	install -m 644 dist/linux/$(DESKTOP_ID).desktop $(PKG_ROOT)/usr/share/applications/; \
	install -m 644 dist/linux/$(DESKTOP_ID).metainfo.xml $(PKG_ROOT)/usr/share/metainfo/; \
	$(call install_icons,$(PKG_ROOT)/usr/share)
	$(FPM) $(FPM_FLAGS) -t deb -a $(PKG_ARCH) \
	  --depends 'git >= 1:2.30' --depends 'libgtk-3-0t64 | libgtk-3-0' .
	$(FPM) $(FPM_FLAGS) -t rpm -a $(PKG_ARCH) --directories /usr/share/gittan \
	  --depends 'git >= 2.30' --depends 'libgtk-3.so.0()(64bit)' .

# The macOS app as it ships: Lazarus's bundle links Contents/MacOS/Gittan to
# ../../../Gittan and has no lexers, so it runs only where it was built.
# `make app` copies it to $(APP_DIR) with the binary in the link's place,
# stripped (FPC's -Xs leaves the symbols in on macOS: 27 MB to 12 MB with
# the smart linking of the Release mode), lexlib in Contents/Resources, where
# gittan.lexers looks for it, the extensions' engine and its shim beside the
# binary, whose rpath is @loader_path, and the licenses. Apple Silicon
# refuses unsigned code, so it is signed ad hoc: the dylibs each first, since
# --deep leaves loose dylibs in Contents/MacOS alone. $(APP_DIR) is a folder
# of its own because the workflow packs it into the .dmg, and dist/ holds the
# Linux and Windows files.
APP_DIR := dist/macos
APP := $(APP_DIR)/$(BUNDLE)

app: build
	@set -e; \
	if [ "$$(uname -s)" != Darwin ]; then echo "make app is for macOS" >&2; exit 1; fi; \
	rm -rf "$(APP)"; mkdir -p "$(APP_DIR)"; \
	cp -R "$(BUNDLE)" "$(APP_DIR)/"; \
	rm -f "$(APP)/Contents/MacOS/Gittan"; \
	cp Gittan "$(APP)/Contents/MacOS/Gittan"; \
	strip "$(APP)/Contents/MacOS/Gittan"; \
	cp -R $(LEXLIB) "$(APP)/Contents/Resources/"; \
	cp $(addprefix $(QJS_DIR)/,$(QJS_LIBS)) "$(APP)/Contents/MacOS/"; \
	cp externals/quickjs/LICENSE.quickjs-ng "$(APP)/Contents/Resources/"; \
	cp LICENSE "$(APP)/Contents/Resources/LICENSE.gittan"; \
	cp NOTICE "$(APP)/Contents/Resources/"; \
	codesign --force --sign - "$(APP)"/Contents/MacOS/*.dylib; \
	codesign --force --deep --sign - "$(APP)"; \
	codesign --verify --deep --strict "$(APP)"; \
	echo "wrote $(APP)"

version:
	@echo $(APP_VERSION)

run: build
	"$(RUN_EXE)" $(RUN_ARGS)

test: qjs-links
	@mkdir -p $(TESTLIB)
	$(FPC) $(if $(CPU),-P$(CPU)) -Mobjfpc -Sh -O1 -Fusrc/core -Fusrc/proj -Fuvendor/toml-fp/src -FU$(TESTLIB) -FEtests -Fl$(QJS_DIR) $(QJS_RPATH) tests/gittantests.lpr
	$(call stage_qjs,tests)
	@if [ -n "$(TEST_SERIAL)" ]; then \
	  echo "$(TESTBIN) --all --format=plain $(TEST_ARGS)"; \
	  $(TESTBIN) --all --format=plain $(TEST_ARGS); \
	else \
	  sh tests/parallel.sh $(TESTBIN) $(TEST_JOBS); \
	fi

.PHONY: qjs-links
qjs-links:
	@real=$$(cd "$(QJS_DIR)" 2>/dev/null && ls libqjs.so.[0-9]*.[0-9]*.[0-9]* 2>/dev/null | head -1); \
	if [ -n "$$real" ]; then \
	  (cd "$(QJS_DIR)" && ln -sf "$$real" libqjs.so.0 && ln -sf libqjs.so.0 libqjs.so); \
	fi

clean:
	rm -rf lib $(LEXLIB) pkg $(APP_DIR) Gittan Gittan.app Gittan.exe tests/lib $(TESTBIN) $(TESTBIN).exe \
	  libqjs.* libtqshim.* tqshim.dll tests/libqjs.* tests/libtqshim.* tests/tqshim.dll \
	  $(wildcard externals/quickjs/prebuilt/*/libqjs.so externals/quickjs/prebuilt/*/libqjs.so.0)
