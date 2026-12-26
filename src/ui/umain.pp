unit umain;

{$mode objfpc}{$H+}

{ The form draws its own title bar on Windows and GTK 3, and a row of tabs
  under the menu bar on Qt (gittan.owntitlebar). }
{$IF DEFINED(LCLWin32) OR DEFINED(LCLGtk3) OR DEFINED(LCLQt5) OR DEFINED(LCLQt6)}{$DEFINE OWNBAR}{$ENDIF}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, Menus, ComCtrls,
  ExtCtrls, StdCtrls, LCLType, LazLoggerBase, Math, Types, contnrs, InkDraw,
  ATSynEdit, ATScrollBar, ATSynEdit_Adapter_EControl, ATSynEdit_Bookmarks, ATSynEdit_Commands,
  ATSynEdit_Carets, ATSynEdit_Globals, ATStringProc,
  ATStringProc_WordJump, ATStringProc_Arrays,
  ATSynEdit_Markers, ATSynEdit_LineParts, ATSynEdit_Ranges, ATSynEdit_WrapInfo,
  ec_SyntAnal,
  gittan.lexers, gittan.git, gittan.conflicts, gittan.icons, gittan.theme, gittan.changenav,
  gittan.summary, gittan.welcome, gittan.fileheader, gittan.watch, gittan.settings,
  gittan.sidenav, gittan.repoinfo, gittan.repopage, gittan.subpage,
  gittan.repocommands, gittan.repoconfig, gittan.project, gittan.commandpage, gittan.projectpage, gittan.job,
  gittan.termview, gittan.termscreen, gittan.termlinks, gittan.cmdlogview, gittan.paneltabs,
  gittan.searchview, gittan.reposearch, gittan.checklogs, gittan.checksview,
  gittan.settingsdlg, gittan.findbar, gittan.worddiff, gittan.symbols, gittan.symbolbar,
  {$IFDEF LCLCocoa}gittan.memohint,{$ENDIF}
  {$IFDEF OWNBAR}gittan.owntitlebar,{$ENDIF}
  {$IFDEF LCLWin32}gittan.wintitlebar, gittan.memoscroll,{$ENDIF}
  {$IFDEF LCLGtk3}gittan.gtktitlebar, gittan.gtkmemo,{$ENDIF}
  gittan.symbolindex, gittan.snapshots, gittan.blame, gittan.history, gittan.timelapse, gittan.timelapsebar, gittan.pickaxe, gittan.lastcommits, gittan.signing, gittan.trustkeys, gittan.navhistory, gittan.undo, gittan.paletteside,
  gittan.syntaxthemes, gittan.cli, gittan.update, gittan.symbolchanges, gittan.callers,
  gittan.popuplist, gittan.zoombox, gittan.statusbar, gittan.repofiles, gittan.textfile, gittan.sectionheader, gittan.hintbox, gittan.mainbutton,
  gittan.forge, gittan.lfslocks, gittan.askdlg,
  gittan.discard, gittan.keep, gittan.leaveout, gittan.compose, gittan.composedlg, gittan.absorb, gittan.hoverpills, gittan.submodules, gittan.reviews, gittan.imagediff, gittan.graph,
  fpjson, gittan.ext.engine, gittan.ext.registry, gittan.ext.api, gittan.ext.loader,
  gittan.app, gittan.smooth, gittan.searchbox, gittan.commitgraph, gittan.notice, gittan.console, gittan.dockprogress, gittan.osnotify, gittan.banner, gittan.pofile, gittan.binaryview, gittan.commitjob, gittan.ai, gittan.remotejob, gittan.askpass, gittan.mdpreview,
  gittan.rebase, gittan.worktrees, gittan.gitflow, gittan.repolist, gittan.rebasedlg, gittan.cleandlg, gittan.absorbdlg, gittan.patchdlg, gittan.filespage, gittan.pullpage, gittan.clonedlg,
  gittan.remotesdlg, gittan.submoduledlg, gittan.identitydlg, gittan.coauthorsdlg, gittan.merge, gittan.mergeview,
  gittan.notedlg, gittan.newpulldlg, gittan.reviewdlg, gittan.issuelinks,
  ATSynEdit_Gaps, md5;

type
  {** What the space right of the tree shows: the summary, one changed
    file, the raw repository diff, a plain file from File > Open, the
    history of a piece of code (Go > Code History), a submodule, a
    changed image, side by side (gittan.imagediff), a translation file
    with its originals beside its translations (umain.translations.inc),
    a binary file, changed or opened (gittan.binaryview), the Commands
    page, the Files page (gittan.filespage, umain.files.inc), a file of
    the commit it lists, read-only in the editor (or in the image or the
    binary view), or the Pull Requests page (gittan.pullpage,
    umain.pulls.inc). }
  TGittanView = (gvSummary, gvRepoInfo, gvChanges, gvRepoDiff, gvFile, gvHistory, gvSubmodule,
    gvImage, gvTranslation, gvBinary, gvCommands, gvFiles, gvBlob, gvPulls, gvMerge,
    gvProject);

  {** The three strengths of a commit's color in the history view: the
    faint tint of its rows, the shade of the words it changed, and the
    swatch of its legend row, which is text and must read on the
    background. }
  THistoryTone = (htRow, htWord, htSwatch);

  {** What picking a branch from the branch list does: switch to it,
    merge it into the current branch, rebase the current branch onto it,
    show what it changed since it left the current branch, or what the
    current branch changed since it left it (umain.branches.inc). }
  TGittanBranchListMode = (blSwitch, blMerge, blRebase, blBranchSince, blCurrentSince);

  {** A bisect command RunBisect runs (umain.bisect.inc). }
  TBisectStep = (bsStart, bsMark, bsEnd);

  {** What a transport button of the status bar does: UpdateStatusTransport
    puts the steps there, StatusStepClick runs them. }
  {** What Edit > Undo, Redo, Cut, Copy, Paste and Select All ask of the
    focused control (EditAction). }
  TEditAction = (eaUndo, eaRedo, eaCut, eaCopy, eaPaste, eaSelectAll);

  TStatusStep = (stepNone, stepFetch, stepPull, stepPush, stepForcePush, stepContinue,
    stepCommit, stepAbort, stepSkip, stepResolve);

  {** One row of the change view. Line is the index of its diff line in
    the file's diff, rowGap for a row that stands for the unchanged lines
    GapFrom..GapTo hidden by View > Hide Unchanged Lines, rowFiller for
    the blank row the side-by-side view puts opposite a line the other
    side has, or, in the history view, rowCommit for the header of the
    commit GapFrom and rowMore for the row that fetches older commits. A
    hidden row is in the text, so the lexer sees the whole file, but not
    on screen. }
  TGittanRow = record
    Line: integer;
    GapFrom, GapTo: integer;
    Hidden: boolean;
  end;
  TGittanRows = array of TGittanRow;

  {** The chips of a painted gap row (TRepoFrame.EditDrawLine): the
    first GapStep hidden lines, the last ones, the whole run. }
  TGapChip = (gcDown, gcUp, gcAll);

  {** Where the parts of a gap row are painted (TRepoFrame.GapRowLayout):
    the fold glyph, the description, the chips and the name of the
    symbol the changes after the gap are in, an empty rect or string for
    a part the row has not. }
  TGapRowLayout = record
    Icon: TRect;
    Text, Heading: string;
    TextX, TextY, HeadingX, ChipHeight: integer;
    Chips: array[TGapChip] of TRect;
    ChipText: array[TGapChip] of string;
  end;

  {** The tree views of the form, the one from umain.lfm included, with a
    click on a node's check box (its state image) told apart: it goes to
    OnStateClick instead of selecting the row, so choosing files to
    commit does not show each one. }
  TTreeView = class(ComCtrls.TTreeView)
  private
    FOnStateClick: TTVExpandedEvent;
  protected
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
      override;
  public
    property OnStateClick: TTVExpandedEvent read FOnStateClick write FOnStateClick;
  end;

  {** The commit message field. Cocoa draws no TextHint in a memo, so the
    placeholder of gittan.memohint goes in whenever the field gets its
    text view (InitializeWnd): the frame is made hidden and its window
    shown later, so Init is too early. }
  TCommitMemo = class(TMemo)
  protected
    procedure InitializeWnd; override;
    {$IFDEF LCLCocoa}
    { The subject's length stays in the corner (gittan.memohint). }
    procedure Resize; override;
    {$ENDIF}
    {$IFDEF LCLWin32}
    { The scroll bar only while the text overflows (gittan.memoscroll). }
    procedure Change; override;
    procedure Resize; override;
    {$ENDIF}
  end;

  {** The colors the self-painted controls share in one appearance
    (TRepoFrame.Palette): the gutter's shade the bars and headers sit on,
    the text and its dim kind, the divider lines, the popup lists'
    background, hovered row and border, a raised part of a bar, the
    accent, the added, deleted and warning tones, the pills, and the
    note boxes of the Commit section (info, error, each with its border). }
  TGittanPalette = record
    Shade, Text, Dim, Line: TColor;
    Popup, Hover, Border, Raised: TColor;
    Accent, Added, Deleted, Warning: TColor;
    Pill, PillText: TColor;
    NoteInfo, NoteInfoLine, NoteError, NoteErrorLine: TColor;
  end;

  {** What a pull request's menu offers besides: what changed since the
    user's review, the logs of its failing checks. }
  TPullOffer = (pfSince, pfChecks);
  TPullOffers = set of TPullOffer;

  TRepoFrame = class;

  {** What to call once a repository has opened, in the order asked. }
  TOpenedEvents = array of TNotifyEvent;

  { TRepoWindow }

  {** The window the frames are in (uwindow's TGittanWindow), as a frame
    sees it: the frames leave the window's chrome, the opening of a
    repository and the choice of the frame shown to it. }
  TRepoWindow = class(TForm)
  public
    {** Opens the repository at ADir: shows the frame that has it open,
      else opens it in the frame shown while that one is empty, else in
      a new frame. AOnOpened as TRepoFrame.OpenRepository, called with
      the frame that has it as Sender, also when it was open already.
      AInto, when it is empty, is the frame used, and is not brought to
      the front when another frame is (a clone done behind it). }
    procedure OpenRepository(const ADir: string; AOnOpened: TNotifyEvent = nil;
      AInto: TRepoFrame = nil); virtual; abstract;
    {** Whether a frame has the repository at ARoot open, or is opening
      it. }
    function HasOpen(const ARoot: string): boolean; virtual; abstract;
    {** Whether AFrame is the frame shown, the one whose menu, caption
      and title bar the window has. }
    function IsActive(AFrame: TRepoFrame): boolean; virtual; abstract;
    {** The height of the strip the title bar covers on macOS, where the
      content reaches under it; 0 elsewhere. }
    function TitleBarHeight: integer; virtual; abstract;
    {** AFrame's name in its tab and the caption: TabTitle, with the
      parent folders in front while another tab has the same name. }
    function FrameName(AFrame: TRepoFrame): string; virtual; abstract;
    {$IFDEF OWNBAR}
    {** The window's own title bar on Windows and GTK 3. }
    function OwnBar: TGittanOwnTitleBar; virtual; abstract;
    {$ENDIF}
    {** AFrame's name or path changed (TabTitle, TabHint): its tab and,
      while it is shown, the window's caption follow. }
    procedure FrameChanged(AFrame: TRepoFrame); virtual; abstract;
    {** Where AFrame can go back and forward to changed (CanGoBack,
      CanGoForward): the title bar's chevrons follow while it is shown. }
    procedure NavChanged(AFrame: TRepoFrame); virtual; abstract;
    {** File > New Tab: a new, empty frame, shown. }
    procedure NewTab; virtual; abstract;
    {** File > Close Tab: closes AFrame, from the message loop, after
      asking about unsaved changes. }
    procedure CloseFrame(AFrame: TRepoFrame); virtual; abstract;
    {** Go > Next Tab and Previous Tab: the frame ADelta tabs on, round
      the ends. }
    procedure StepTab(ADelta: integer); virtual; abstract;
    {** Shows AFrame's tab: a frame in the background that has to ask
      the user something comes forward first. }
    procedure ShowFrame(AFrame: TRepoFrame); virtual; abstract;
    {** The settings dialog was closed with OK: every frame takes the
      editor's font, the syntax theme and the tab size, the agent and,
      when ATools, git, gh and the forge (TRepoFrame.SettingsChanged). }
    procedure SettingsChanged(AFont: TFont; ATheme, ATabSize: integer; ATools: boolean);
      virtual; abstract;
    {** Looks whether the active account of a forge's tool changed since
      the last look (a switch in the settings or in a terminal), and if
      so has every frame and the forge view drop what the account of
      before was shown (TRepoFrame.AccountChanged). }
    procedure CheckAccounts; virtual; abstract;
    {** What the forge view (uforge) asks of the window, which runs it
      in the frame shown under the view: the folder dialog of File >
      Open Repository..., the settings dialog, and About (the settings'
      last page). }
    procedure AskOpenRepository; virtual; abstract;
    procedure ShowSettings; virtual; abstract;
    procedure ShowAbout; virtual; abstract;
    {** The settings dialog at its Hosting page. }
    procedure ShowHostingSettings; virtual; abstract;
    {** A terminal in the user's home folder running ACommand (the forge
      tool's login), through the frame's terminal (OpenTerminalIn). }
    procedure RunInTerminal(const ACommand: string); virtual; abstract;
    {** Whether a frame has a remote for the repository ARepo
      ("owner/name"), so ComparePullRequest compares in it rather than
      opening a clone; by the frames' last snapshots (HoldsRepo), so it
      can be asked often. }
    function HasFrameFor(const ARepo: string): boolean; virtual; abstract;
    {** A pull request picked in the forge view: compares with it in the
      frame that has a remote for its repository, showing that frame,
      else opens AClone (its local clone, '' for none) and compares
      there once it is open; ASince compares only what is new since the
      user's review. False when it can do neither. }
    function ComparePullRequest(const APull: TGittanPullRequest;
      const AClone: string; ASince: boolean = False): boolean; virtual; abstract;
    {** Hides the forge view, giving the frame under it the window back. }
    procedure HideForgeView; virtual; abstract;
    {** The frame that has the repository at ARoot open, nil for none
      (the extensions act on a repository by its root). }
    function FrameForRoot(const ARoot: string): TRepoFrame; virtual; abstract;
    {** The frame shown. }
    function ShownFrame: TRepoFrame; virtual; abstract;
    {** Every frame, for what reaches them all. }
    function FrameCount: integer; virtual; abstract;
    function FrameAt(AIndex: integer): TRepoFrame; virtual; abstract;
    {** The commands the extensions registered changed: every frame
      builds its Extensions menu and popups again (QueueRebuildExtMenu). }
    procedure ExtensionsChanged; virtual; abstract;
    {** The forge view's forge ("GitHub") while the view is shown, ''
      while it is not (gittan.ext.host's ForgeViewForge). }
    function ForgeViewForge: string; virtual; abstract;
    {** What an extension's tab or Batch operation answered, for the
      forge view (gittan.ext.host's Deliver). }
    procedure ExtDeliver(ASeq: integer; const AExtId, AJson: string); virtual; abstract;
    {** The repository list (App.RepoList) changed and was saved: every
      frame's welcome view shows it again (TRepoFrame.RepoListChanged). }
    procedure RepoListChanged; virtual; abstract;
    {** File > Repository List: shows the welcome view, which has the
      list: the frame shown when it has no repository, else another
      that has none, else a new one. }
    procedure ShowRepoList; virtual; abstract;
  end;

  { TRepoFrame }

  {** One repository in the window: the sidebar, the editor and the views
    beside it, the status bar, the popups and notices over them, and the
    jobs, timers and state behind them. The window (uwindow) creates it,
    places it over its client area and calls Init, and passes its own
    events on (FormClose, FormCloseQuery, FormKeyDown, FormActivate,
    FormDropFiles). Several can be open; the window shows one at a time
    (Activated) and the others go on in the background. The one shown
    gives the window its menu and caption, the shade and band of its
    title bar; a repository to open goes to the window, which picks the
    frame (TRepoWindow.OpenRepository). }
  {** A file's changes as ComposeChanges made them, and what they were
    made of (ComposeKey). }
  TComposeMemo = record
    Key: string;
    {** The file, and the HEAD its changes were read against. }
    Path, Head: string;
    Part: TGittanChanges;
  end;
  TComposeMemos = array of TComposeMemo;
  {** What stat told of each changed file (WholeStamp) before its changes
    were read for a plan: Paths and Stamps go together. }
  TComposeWholeStamps = record
    Paths, Stamps: TStringArray;
  end;

  TRepoFrame = class(TFrame)
    Edit: TATSynEdit;
    EditorPanel: TPanel;
    DirDialog: TSelectDirectoryDialog;
    ThemeTimer: TTimer;
    FileTree: TTreeView;
    TreeImages: TImageList;
    TreeSplitter: TSplitter;
    procedure EditCalcBookmarkColor(Sender: TObject; ABookmarkKind: integer;
      var AColor: TColor);
    procedure EditCalcLineNumber(Sender: TObject; ALine: integer; var AText: string;
      var AColor: TColor);
    procedure EditChangeZoom(Sender: TObject);
    procedure EditChangeCaretPos(Sender: TObject);
    procedure UpdateChangeNavAsync(Data: PtrInt);
    procedure ThemeTimerTimer(Sender: TObject);
    procedure FileTreeSelectionChanged(Sender: TObject);
    procedure FileTreeMouseMove(Sender: TObject; Shift: TShiftState; X, Y: integer);
    procedure FileTreeMouseLeave(Sender: TObject);
    procedure SetTreeHint(ATree: TTreeView; ANode: TTreeNode; const ATip: string);
    procedure SubTreeMouseMove(Sender: TObject; Shift: TShiftState; X, Y: integer);
    function SubmoduleHint(AIndex: integer): string;
    procedure TreeHintTimerTimer(Sender: TObject);
  private
    { The window the frame is in, from Init. }
    FWindow: TRepoWindow;
    { The folder an open job is opening, for the tab while it runs, and
      the root git names for it, which the window gave (OpenRepository). }
    FOpeningDir, FOpeningRoot: string;
    { Something happened while the frame was in the background (MarkNews):
      its tab has a dot until it is shown. }
    FHasNews: boolean;
    { The menu bar's menu and, on macOS, the items the application menu
      starts with; the window shows this frame's while it is active. }
    FMainMenu: TMainMenu;
    FAppMenuItem: TMenuItem;
    FAdapter, FAdapterOld: TATAdapterEControl;
    FRepo: TGittanRepo;
    { The editor's font size when none was picked (DefaultFontSize for
      the screen the window opened on). }
    FDefaultFontSize: integer;
    { The forge the repository is on (gittan.forge; GitHub through gh,
      the only one so far), the first registered that hosts one of its
      remotes (ForgeClassFor of FRemoteUrls, the snapshot's), made by
      FindForge with the tool's path the settings give, else the one
      FindTool gives (run it by that, PATH may not reach it); nil
      without a repository, while none of its remotes is on a known
      forge, while the tool is missing or the features are turned off.
      ReFindForge looks again when the remotes or the settings change. The features that need the forge are
      offered only when it is there: the menu items in FForgeItems are
      shown then, hidden otherwise, and named after it from the formats
      in FForgeCaptions (UpdateForgeItems). }
    FForge: TGittanForge;
    FRemoteUrls: string;
    { The issue tracker the repository's config names (the snapshot's),
      whose references in commit messages the summary's card links
      (umain.issues.inc); Repository > Issue Tracker... sets it. }
    FIssueTracker: TGittanIssueTracker;
    { The root and the repo.toml expression OfferRepoIssues last asked
      about, so a snapshot does not ask again. }
    FIssuesOffered: string;
    FIssueTrackerItem: TMenuItem;
    { Repository > Allow Web Content; the folders the banner asked about
      since the repository opened, and the one it asks about now. }
    FWebItem: TMenuItem;
    FWebOffered: TStringList;
    FWebAsked: string;
    FForgeItems: array of TMenuItem;
    FForgeCaptions: array of string;
    { The AI features (umain.ai.inc, gittan.ai), shown only once the
      settings turn them on and the agent's command is found: the agent
      the settings pick as it is set up (FindAI), Commit > Write Commit
      Message (the Commit header's AI does the same), the job writing
      it, and the field's text when it started, which the message
      replaces only while it is unchanged. }
    FAI: TGittanAI;
    FMessageItem: TMenuItem;
    FMessageJob: TGittanMessageJob;
    FMessageFrom: string;
    { The AI review (umain.ai.inc): View > Review Changes with AI and
      Clear AI Review, the job while it runs, and its findings with the
      comparison they were made for (AIReviewKey), which the change view
      shows among the threads (FShown) while that comparison is shown. }
    FAIReviewItem, FAIClearItem: TMenuItem;
    FAIReviewJob: TGittanAIReviewJob;
    FAIThreads: TGittanReviewThreads;
    FAIThreadsKey: string;
    { The cards the extensions put in the change view (Gittan.ui.addCard),
      shown while the work tree is compared. }
    FExtThreads: TGittanReviewThreads;
    { Where something is (umain.ai.inc): the sparkle in the Search
      view's field asks the agent, and the files it names are listed
      there. }
    FFindJob: TGittanFindJob;
    { AI > Ask Which Files... }
    FAskFilesItem: TMenuItem;
    { Whether the plan waits for the tab to be shown. }
    FPlanWaiting: boolean;
    { A conflict resolved by the agent (umain.ai.inc): the job while it
      runs, and the item of the conflict list that starts or stops it
      (-1 while the list has none). }
    FConflictJob: TGittanConflictJob;
    FConflictAIItem, FConflictMergeItem: integer;
    { Composing commits (umain.ai.inc): Commit > Compose Commits... and
      AI > Split into Commits..., the agent's job while it runs, and the
      plan (gittan.compose), the user's or the agent's (FPlanAgent names
      it, '' for the user's), kept in step with the changes whenever it
      is shown or a commit of it is made. While FComposing, Commit All
      makes the plan's commits one after the other, FComposeLeft still
      to start and FComposeMade made. }
    FSplitItem, FComposeItem: TMenuItem;
    FComposing: boolean;
    { The Compose dialog is open: no second one over it. }
    FComposeOpen: boolean;
    FComposeLeft, FComposeMade: integer;
    { Sign Off, Skip Hooks and the co-authors as they were when Commit
      All was pressed, which the dialog told of: every commit of the
      plan is made with these, whatever the More menu is set to while
      they are made. }
    FComposeSignOff, FComposeSkipHooks: boolean;
    { ComposeOptionsBack put Skip Hooks and the co-authors back for
      this run of Commit All already. }
    FComposeOptionsBack: boolean;
    { The user has set Skip Hooks or the co-authors since then: also to
      what the plan was made with, they are for a commit by hand. }
    FSkipHooksSet, FCoAuthorsSet: boolean;
    FComposeCoAuthors: TStringArray;
    {** The branch Commit All commits on (ComposeBranch), and the changes
      its commit being started was laid out from (ComposeAsSeen). }
    FComposeBranch: string;
    { The commit HEAD is at for Commit All (ComposeHead): the one the
      dialog was opened on, then each commit Commit All made. A checkout
      or reset from outside stops it, a detached HEAD's too, which
      ComposeBranch cannot tell from another. Of the last commit it
      made, the subject, for the banner ComposeEnd offers the push in. }
    FComposeHead, FComposeSubject: string;
    FComposeSeen: TGittanChanges;
    { For the first of FComposeSeen of each file in the commit being
      started, what the file held and its mode then (ComposeStamp,
      FileFingerprint): a file taken whole has no lines to tell an edit
      by, and a block's pairs tell neither a mode nor the newline at the
      file's end. #0 for a file that could not be read. }
    FComposeStamps: array of string;
    { The files ComposeAsSeen last found as they were laid out, each
      with the stamp it had: the commit's job holds them to it once it
      has read them (TGittanCommitJob.Seen), so an edit between the
      look and the job's read is not committed. }
    FComposeChecked: TGittanSeenFiles;
    { Of the files of the commit being started, path, #0 and its kind
      (TGittanChangeKind) for each of its entries in git status as the
      commit was laid out, sorted: a file taken out of the index meanwhile
      (git rm --cached) holds the same bytes, but would be committed as
      deleted (ComposeAsSeen). }
    FComposeKinds: TStringArray;
    { Of the files of the commit being started that git has as a rename's
      new path, that path, #0 and the old one, as git status gave them as
      the commit was laid out, sorted: a rename from another file with
      the same content leaves the new path's diff and kind as they were,
      and its old path would be committed in its place (ComposeAsSeen).
      #0 alone when git could not tell, which matches no look after. }
    FComposeSources: TStringArray;
    { Of every file of the plan that git had as a rename's new path when
      the dialog read the plan, that path, #0 and the old one, sorted
      (ComposeReviewedSources); #0 alone when git could not tell. Each
      commit of Commit All, and Show in Commit Section, holds its files
      to these: a rename git pairs with another source since would
      commit that file's deletion under the message written for the
      one reviewed. A plan the agent gives from the dialog brings its
      own (FAskedSources). }
    FComposeReviewed: TStringArray;
    { Every rename git had (ComposeAllSources) as the changes the agent
      is asked to plan from the dialog were read (StartSplitJob): the
      FComposeReviewed of its plan when that takes the place of the one
      shown, as FAskedStamps become FPlanStamps. }
    FAskedSources: TStringArray;
    { The files the commit being started takes, in order, and of each
      what it leaves out, as the plan laid them out (SaveComposeChoice):
      Commit Again of it takes those or nothing. }
    FComposePaths: TStringArray;
    FComposeKept: array of TGittanKeepArray;
    { The files Show in Commit Section ticked with changes left out, and
      of each those changes, as the plan laid them out (SaveShownChoice):
      a commit leaves out every one of them or is not made (ShownHeld,
      CommitParts), since one edited on disk since would otherwise go in
      with the file, also when a refresh dropped it from FLeftOut. A
      change the user makes to them in the change view takes the file
      off (ShownTouched). }
    FShownPaths: TStringArray;
    FShownKept: array of TGittanKeepArray;
    { A file the plan has in blocks whose diff ComposeChanges could not
      read the last time, '' for none: the plan is left as it is then. }
    FComposeUnread: string;
    { The plan's files taken whole as the dialog showed them when Commit
      All was answered: an edit since is no other change (SameChange),
      and is not committed under the message written for it. }
    FComposeShown: TGittanChanges;
    { Of each of FComposeShown, what stat told of it before its changes
      were read for the plan the dialog showed (FPlanStamps): its text
      and counts cannot tell an edit of a binary, of a file past those
      diffed or past the lines its text holds, nor of a file planned
      whole that comes in blocks now. '' for one not stamped. }
    FComposeWholeStamps: TStringArray;
    { What stat told of each changed file before the changes of the plan
      in the dialog were read (ShowPlan), and before those the agent was
      asked to plan from the dialog (StartSplitJob), which become
      FPlanStamps when its plan takes the place of the one shown. }
    FPlanStamps, FAskedStamps: TComposeWholeStamps;
    { As FAskedStamps, of the job that plans now: FAskedStamps (the
      menu's answer) or FPlanStamps (the dialog's) once it gives a plan.
      Those of a plan held and not shown yet stay when the agent is
      asked once more and gives none. }
    FSplitStamps: TComposeWholeStamps;
    { FCommitPlan is the agent's answer to AI > Split into Commits, not
      shown yet: the dialog that shows it holds the files the agent was
      given to FAskedStamps, as they were when it was asked. }
    FPlanAsked: boolean;
    { The plan as Commit All was answered with, each commit's changes a
      copy: a block edited or undone since is dropped from FCommitPlan
      by SyncPlan, and its commit is not made without it (ChangeLost). }
    FComposeAgreed: TGittanComposePlan;
    { Commit > Put Changes into Their Commits... (umain.absorb.inc). }
    FAbsorbItem: TMenuItem;
    FSplitJob: TGittanSplitJob;
    { The branch FSplitJob was asked on (ComposeBranch): an answer that
      comes on another one is not that branch's plan. }
    FSplitBranch: string;
    FPlanDone: TGittanComposePlanned;
    FCommitPlan: TGittanComposePlan;
    { Each file's changes as ComposeChanges last made them, so a file
      that did not change is not diffed again: Commit All asks before
      every commit. }
    FComposeMemos: TComposeMemos;
    FPlanAgent: string;
    { Fixing an AI finding (umain.ai.inc): the job while it runs and the
      finding it fixes (FindingKey). }
    FFixJob: TGittanFixJob;
    FFixKey: string;
    { Explaining lines (umain.ai.inc): Go > Explain Line History with AI
      and the editor menu's, the job while it runs, the comparison it
      was asked in (AIReviewKey) and the card it is to be, placed. }
    FWhyItem, FWhyEditItem: TMenuItem;
    { The AI menu, shown while the features are on. }
    FAIMenu: TMenuItem;
    FWhyJob: TGittanWhyJob;
    FWhyKey: string;
    FWhyThread: TGittanReviewThread;
    { What an agent answers in Markdown (umain.ai.inc): a notice with
      the sparkle, ShowAIBusy while it works and ShowAIAnswer for the
      answer. View > Summarize Changes with AI is its first use, the
      job while it runs. }
    FAINotice: TGittanNotice;
    FAIStop: TNotifyEvent;
    FSummarizeItem: TMenuItem;
    FSummaryJob: TGittanSummaryJob;
    { The width of a tab in the editors, in characters. }
    FTabSize: integer;
    FSyntaxMenu, FAutoLexerItem, FPlainTextItem: TMenuItem;
    FRecentMenu, FCompareMenu, FTerminalItem, FUninstallCliItem: TMenuItem;
    FSnapshots: TGittanSnapshots;
    FWrapItem, FOnlyChangesItem, FSideItem, FIgnoreSpaceItem, FMdPreviewItem: TMenuItem;
    { View > Menu Bar: the menu bar over the title bar kept (Windows and
      GTK 3, where the title bar is the window's own). }
    FMenuBarItem: TMenuItem;
    { View > Image: how a changed image is shown, one item per mode. }
    FImageMenu: TMenuItem;
    FImageModeItems: array[TGittanImageMode] of TMenuItem;
    {** View > Folding, enabled where FoldingShown (see ViewMenuClick). }
    FFoldMenu: TMenuItem;
    {** The file lines the folded ranges started on before a rebuild of
      the text of FKeptFoldsPath (see KeepFolds). }
    FKeptFolds: TIntegerDynArray;
    FKeptFoldsPath: string;
    FContextItems: array of TMenuItem;
    {** The View > Syntax Theme items, in SyntaxThemes order. }
    FThemeItems: array of TMenuItem;
    {** The chosen syntax theme, an index into SyntaxThemes. }
    FSyntaxTheme: integer;
    FFilePopup, FStatusPopup, FEditPopup: TPopupMenu;
    { The Extensions menu, built from the registry (umain.ext.inc), and
      whether the snapshot applied is the one an open gives, whose
      events OpenJobDone raises itself. }
    FExtMenu: TMenuItem;
    { A rebuild of the Extensions menu is queued (QueueRebuildExtMenu). }
    FExtMenuQueued: boolean;
    { The extensions' cards changed and the view is to show it
      (QueueExtCards). }
    FExtCardsQueued: boolean;
    FExtOpening: boolean;
    { An extension reported something before a repository was open (as
      they load at the start): OpenRepository keeps the extensions'
      messages then, which are not the repository's, and only those the
      user has not closed. }
    FExtEarly: boolean;
    FStatus: TGittanStatusBar;
    {** What the status bar's transport buttons do now. }
    FStatusSteps: array[spLeft..spRight] of TStatusStep;
    FRevealItem, FOpenItem: TMenuItem;
    { The file menu's conflict items (umain.conflicts.inc). }
    FResolveMineItem, FResolveTheirsItem, FMarkResolvedItem: TMenuItem;
    FContextPath: string;
    { Reverting (umain.revert.inc): the folder of the tree the file menu
      was opened on, '' for a file; the menu items; and per revert, its
      label with what RevertFiles saved (a TStringList), latest last. }
    FContextFolder: string;
    FRevertItem, FRevertFileItem, FUndoRevertItem: TMenuItem;
    FFileHistoryItem: TMenuItem;
    FRevertUndo: TStringList;
    { Rename or Move and Remove from Git in the file menu
      (umain.movefiles.inc). }
    FMoveItem, FRemoveItem: TMenuItem;
    { Clean (umain.clean.inc): the File menu's item and what the dialog
      deleted last (untracked, ignored or both), offered first again. }
    FCleanItem: TMenuItem;
    FCloneItem, FInitItem, FRemotesItem: TMenuItem;
    { Where the last clone went, and whether it brought the submodules:
      what the clone dialog starts with. }
    FCloneParent: string;
    FCloneSubmodules: boolean;
    FCleanKind: TGittanCleanKind;
    { Patches (umain.patches.inc): the File menu's Apply Patches...,
      where the last series went and whether it had a cover letter,
      where the last patch applied was picked from and whether patches
      were committed or went into the work tree alone. }
    FApplyPatchesItem: TMenuItem;
    FPatchFolder, FApplyFolder: string;
    FPatchCover, FApplyCommit: boolean;
    { The GitHub items of the editor menu, made only when gh is installed
      (the file menu's is enabled with the rest of its items); the editor the editor menu popped up over and the
      row under the mouse then (-1 below the text), and the commit of
      that row, for Open Commit on GitHub. }
    FForgeEditItem, FForgeCommitItem, FForgeIssueItem: TMenuItem;
    FShowCommitItem, FCopyHashItem: TMenuItem;
    { The editor menu's items for the code under the mouse: Go to
      Definition, Code History, Time-lapse and File History, after a
      separator of their own. }
    FEditCodeSepItem, FEditDefItem, FEditHistoryItem, FEditTimelapseItem,
    FEditFileHistoryItem: TMenuItem;
    FPopupEd: TATSynEdit;
    FPopupRow, FPopupCol: integer;
    FPopupHash: string;
    { The row's commit as the history view keys it, -1 elsewhere, and
      the first "#123" of the commit's summary, 0 when it has none. }
    FPopupKey, FPopupIssue: integer;
    { The change under the mouse when the editor menu popped up, as the
      pills offer it: its block, or the reviewed change the row shows as
      code; -1 for none. The items for it come first. }
    FPopupBlock, FPopupKeep: integer;
    FBlockKeepItem, FBlockLeaveOutItem, FBlockLinesItem, FBlockSepItem, FBlockDiscardItem,
      FBlockEndItem: TMenuItem;
    { GitHub's view of the repository, read by a TGittanPullRequestJob
      when the repository or its branch changes (FPullKey names the pair
      the data is for) and on View > Refresh: the pull request of the
      branch, if any, and the open pull requests, or gh's message. A
      finished job goes to FBlameZombies, which frees it later. The
      Compare With > Pull Requests submenu lists FPulls; a chosen one is
      fetched and compared as the range FPullRange, numbered
      FPullNumber, which BaseLabel names "PR #12". }
    FPullJob: TGittanPullRequestJob;
    { Asks gh again after PullPollPending ms while checks run, after
      PullPollIdle ms otherwise, so the status bar follows the checks and
      the review; off while no repository is open or gh failed. }
    FPullTimer: TTimer;
    FPull: TGittanPullRequest;
    FHasPull: boolean;
    { The local branches the job found tracking a branch deleted on
      the remote, which the branch list marks and the summary says for
      the current one. }
    FGoneBranches: TStringList;
    FPulls: TGittanPullRequests;
    { The open pull requests waiting for the user's review, which the
      summary counts in a row that drops FReviewPopup (a row per pull
      request tagged with its index plus one, All Pull Requests tagged
      0) and the Pull Requests page marks; FPullLogin the login the
      forge knows the user by, as the last pull request job answered,
      for the next one. }
    FReviewPulls: TGittanPullRequests;
    FReviewPopup: TGittanPopupList;
    FPullLogin: string;
    FPullError, FPullKey: string;
    FPullMenu, FOpenPullItem, FCopyPullItem: TMenuItem;
    { Branch > Create Pull Request... and the status bar's item for it
      (umain.pulls.inc). FPullAfterPush names the branch whose push was
      asked for first, which goes on to the dialog when it worked;
      FPushedBranch the branch the banner after a push offers it for. }
    FNewPullItem, FNewPullPopItem: TMenuItem;
    FPullAfterPush, FPushedBranch: string;
    { The job opening a pull request on the forge (what is written for it
      is in KeptPulls), and the repository and the branch it is of. }
    FNewPullJob: TGittanNewPullJob;
    FNewPullRoot, FNewPullBranch: string;
    FPullRange: string;
    { FPullRange holds what the pull request gained since the user's
      review of it (umain.pulls.inc): the job that asks the forge for the
      commit reviewed, unasked for when FReviewedQuiet, the pull request
      it is of and what was compared with as it was asked (CompareKey);
      the pull request fetched last, which the comparison is of; and the
      commit the banner offers. }
    FPullSince: boolean;
    FReviewedJob: TGittanReviewedJob;
    FReviewedQuiet: boolean;
    FReviewedPull, FComparedPull: TGittanPullRequest;
    FReviewedBase, FSinceOffer: string;
    { The commit of a comparison asked for that waits for FRemoteJob
      (StartSinceAsync); and, of it or of FSinceOffer, whether the base
      branch is another since that review. }
    FSinceReviewed: string;
    FSinceBaseMoved: boolean;
    { The Checks view of the panel (umain.checks.inc), the pull request
      whose checks it shows (FChecksOwn: the current branch's, whichever
      that is), what they were read for (ChecksKey), the number of the
      one whose logs it holds and the commit those are of, the jobs, and the files the names in a
      log were found to stand for ('' for none), two lists side by
      side. }
    FChecksView: TGittanChecksView;
    FChecksItem: TMenuItem;
    FChecksPull: TGittanPullRequest;
    FChecksOwn: boolean;
    FChecksKey, FChecksHead: string;
    { A log could not be fetched: asked for again when the user does. }
    FChecksMissing: boolean;
    FChecksShown, FRerunNumber: integer;
    FChecksJob: TGittanChecksJob;
    FRerunJob: TGittanRerunJob;
    FCheckFiles, FCheckPaths: TStringList;
    { What the last pull could not do with the submodules after it
      (TGittanRepo.SubmodulePending), for the banner's Update, and what
      an update of that left, for the notice's Update Again. }
    FPullSubPending, FRetryPending: string;
    { That banner's message, to show it again when its Update could not
      start. }
    FPullSubTitle, FPullSubDetail: string;
    { What a pull left of each repository opened in this tab before, at
      one index in each: its root, the plan, the banner's title and its
      detail; offered again when it opens again, as a pull there now may
      not take those submodules up again. }
    FPullSubRoots, FPullSubSaved, FPullSubTitles, FPullSubDetails: TStringList;
    { The pulls and updates still running in repositories left since
      (LeftRemoteJobDone); each goes to FBlameZombies when it is done. }
    FLeftRemoteJobs: TFPList;
    FPullNumber: integer;
    { The tree sits in a panel under a filter field (Go > Filter Files):
      FillFileTree keeps only the files whose path holds FTreeFilterText,
      the field's text in lower case. }
    FTreePanel: TPanel;
    { The search box over the tree and the edit inside it. }
    FSearchBox: TGittanSearchBox;
    FTreeFilter: TEdit;
    FTreeFilterText: string;
    { Whether git reported no change, for the check FileTreeAdvancedCustomDraw
      paints in the empty tree; a filter that hides every file does not
      count. }
    FTreeClean: boolean;
    { Set while the tree of changed files is filled or its folders folded
      in bulk: FileTreeFolded leaves the layout to the one after it. }
    FTreeFolding: boolean;
    { The height of the strip the title bar covers on macOS, where the
      content reaches under it (TRepoWindow.TitleBarHeight); 0 elsewhere. }
    FTitleBarHeight: integer;
    { The track and the fill of the indexing's band over the title bar
      (ShowTitleBand, or the own title bar's SetBand on Windows and GTK 3, from UpdateIndexBand), set by ApplyTheme. }
    FBandTrack, FBandFill: TColor;
    { The Config section at the bottom of the tree panel
      (umain.repofiles.inc): the repository's own files from
      gittan.repofiles in a second tree under a header that folds it,
      and the "Add to .gitignore" and "Add to .git/info/exclude" submenus
      of the file menu, filled with the patterns for the file on popup. }
    FRepoPanel: TPanel;
    FRepoHeader: TGittanSectionHeader;
    FRepoTree: TTreeView;
    FIgnoreMenu, FExcludeMenu: TMenuItem;
    { Track with Git LFS and Stop Tracking with Git LFS, filled with the
      file's patterns as the menu pops up (FillLfsMenus). }
    FLfsTrackMenu, FLfsUntrackMenu: TMenuItem;
    { The file menu's More: .git/info/exclude and Git LFS. }
    FFileMoreMenu: TMenuItem;
    { The Submodules section under it (umain.submodules.inc): the
      submodules from gittan.submodules, what their jobs found out
      (FSubInfos, one per submodule, smUnknown while its job runs), the
      jobs still running, what they were started for (SubmoduleKey) and
      the path of the submodule the view shows. FSubChanges holds, one
      per submodule, how a changed one moved between the sides compared
      (FromHash empty and ToHash empty for one git status leaves out). }
    { The Commit section under the tree (umain.commit.inc): the check
      boxes of the tree (FCheckImages), the files flipped from what is
      chosen by default, the section's controls, the commit job while it
      runs, the repository the message was written in, and the message
      Amend took from HEAD. }
    FCheckImages: TImageList;
    FCommitOn, FCommitOff: TStringList;
    FCommitPanel, FCommitBox, FCommitRow, FCommitTopRow: TPanel;
    FComposeButton: TGittanMainButton;
    FCommitHeader: TGittanSectionHeader;
    { Whether there is nothing to commit, and whether the section folded
      itself for that (umain.commit.inc, UpdateCommitState). }
    { FCommitIdle: nothing to commit and nothing under way, as the
      Commit section last saw it, which folds it as it turns true. }
    FCommitIdle, FCommitAutoFolded: boolean;
    FCommitMemo: TMemo;
    FCommitAmend: TCheckBox;
    { After Amend: "⌄", or the option that is on ("Sign-off ⌄") in the
      accent, whose click drops the menu of Sign Off (kept in the
      repository's config, FSignOff) and Skip Hooks (this commit only,
      FSkipHooks). }
    FCommitOptions: TLabel;
    FCommitOptionsMenu: TPopupMenu;
    FSignOffItem, FSkipHooksItem, FCoAuthorsItem: TMenuItem;
    FSignOffMenuItem, FSkipHooksMenuItem, FCoAuthorsMenuItem: TMenuItem;
    { The people credited in the next commit with a Co-authored-by line
      each (Co-authors...), "Name <e-mail>"; dropped once it is made. }
    FCoAuthors: TStringArray;
    { What commit.template holds, put in an empty message field. }
    FCommitTemplate: string;
    FSignOff, FSkipHooks: boolean;
    { Sign Off or Skip Hooks is on, as UpdateCommitOptions shows it. }
    FHasCommitOption: boolean;
    { Commit, the section's main button, which fills its row, and
      whether a commit can be made now, as UpdateCommitState last saw
      it: the button stays under the mouse while not, to say why. }
    FCommitButton: TGittanMainButton;
    FCanCommit: boolean;
    { The length of the message's first line, by the Commit button, once
      it is past the soft limit; in the warning color past the hard one
      (FRepoConfig's SubjectSoft and SubjectHard). }
    FSubjectCount: TLabel;
    { How many changed files are chosen and how many could be (not the
      conflicts), as UpdateCommitState last counted them. }
    FChosenCount, FChoosableCount: integer;
    { Include All Files and Leave Out All Files in the file menu, over the
      tree while it chooses what to commit. }
    FTickSepItem, FTickAllItem, FUntickAllItem: TMenuItem;
    FCommitNote: TGittanHintBox;
    { The tick tip is left out while the panel has no room for it
      (FitCommitPanel), FTipHeight what it took when it last showed;
      FFittingCommit keeps the panel's own resize out meanwhile. }
    FTipNoRoom, FFittingCommit: boolean;
    FTipHeight: integer;
    { The height the message box asks for, as FitCommitPanel last read
      it (CommitMemoWanted): it grows with the message. }
    FMemoWanted: integer;
    FCommitItem, FIdentityItem: TMenuItem;
    FCommitJob: TGittanCommitJob;
    { A commit running as a fixup of a commit from the graph's menu
      (StartFixupCommit): the job, and the commit it fixes up, its
      short id and its first parent, the rebase to fold it in starts
      from (FixupFoldClick), and the fixup commit once it is made. }
    FFixupJob: TGittanCommitJob;
    FFixupHash, FFixupShort, FFixupParent, FFixupId: string;
    { Changes moved to a new branch (umain.tobranch.inc): the branch of
      the latest move, which its banner switches to, and whether the
      running one commits with the Commit section's message. }
    FMoveBranch: string;
    FMoveUsedMemo: boolean;
    FMoveIncludedItem, FMoveChangesItem: TMenuItem;
    { The commits still running in a repository no longer open, for
      their draft (DroppedCommitDone). }
    FDroppedCommits: TList;
    FCommitDraftFor, FAmendMessage: string;
    { FocusTreeAsync ran before the window was shown; FormActivate tries
      again. }
    FFocusTreePending: boolean;
    { The branch Rename Branch asks a new name for, which its check
      takes as no change rather than as a name taken. }
    FRenamingBranch: string;
    { Abort and Skip for what git is in the middle of, and the merge
      message filled into the field (umain.conflicts.inc). }
    FAbortButton, FSkipButton: TButton;
    { Where the bisect stands, and its box over the message
      (umain.bisect.inc). }
    FBisect: TGittanBisect;
    FBisectBox, FBisectRow, FBisectEndRow: TPanel;
    FBisectNote: TGittanHintBox;
    FBisectGood, FBisectBad, FBisectSkip, FBisectShow, FBisectEnd: TButton;
    { The commit graph's menu (umain.commitactions.inc), built for the
      commit it is shown for, with that commit and the name it goes by. }
    FCommitPopup: TPopupMenu;
    FActionCommit: TGittanGraphCommit;
    FActionName: string;
    { The commit marked in the commit graph for a comparison, and the
      name it goes by (see umain.commitactions.inc). }
    FMarkHash, FMarkName: string;
    FMarkDate: TDateTime;
    FMergeMessage: string;
    { A squash merge is staged and not yet committed, as of the last
      refresh (TGittanRepo.SquashPending). }
    FSquashPending: boolean;
    { Fetch, pull and push (umain.remote.inc): the job while it runs,
      the commits ahead and HEAD when it started, the menu items, and
      the list the status bar's counts drop up. }
    FRemoteJob: TGittanRemoteJob;
    FRemoteAhead: integer;
    FRemoteHead: string;
    FFetchItem, FPullItem, FPushItem, FForcePushItem, FPushNoVerifyItem,
      FStopPushItem: TMenuItem;
    { Commit > Commit abc1234: the commit menu of the commit shown, and in
      its place Pick a Commit in the Graph... while none is. }
    FBranchCommitMenu, FPickCommitItem: TMenuItem;
    { The commit FillBranchCommitMenu read last, so the command palette,
      which opens the Branch menu as it lists the actions, runs no git
      log for it again; forgotten with every snapshot. }
    FBranchCommit: TGittanGraphCommit;
    FSyncPopup: TGittanPopupList;
    { The views of the panel at the bottom, from the status bar's corner. }
    FPanelPopup: TGittanPopupList;
    { The header's lexer name drops the lexers, Automatic and Plain
      text first (FSyntaxPopupNames: the lexer of each item after them). }
    FSyntaxPopup: TGittanPopupList;
    FSyntaxPopupNames: TStringList;
    { What the change is made of, dropped from the summary's totals. }
    FCompositionPopup: TGittanPopupList;
    { What it counts (CompositionKey). }
    FCompositionKey: string;
    { The actions of a base that is a branch compared through the merge
      base with the current one (umain.branches.inc): the list dropped
      from the base label in the summary and the status bar, and the
      branch it is for. }
    FBasePopup: TGittanPopupList;
    FBaseActionRef: string;
    FBaseMergeIndex, FBaseRebaseIndex: integer;
    { The base popup's items while a commit is shown (see BlameShown):
      back to the working tree and copy its id; -1 otherwise. }
    FBaseBackIndex, FBaseCopyIndex: integer;
    FSubPanel: TPanel;
    FSubHeader: TGittanSectionHeader;
    FSubTree: TTreeView;
    FSubmodules: TGittanSubmodules;
    FSubInfos: TGittanSubmoduleInfos;
    FSubChanges: array of TGittanSubmoduleChange;
    FSubJobs: TList;
    FSubKey, FSubShown: string;
    { The commit the shown submodule is compared from, '' for how it
      moved in the changes shown. }
    FSubSince: string;
    { Asks the remotes again SubmodulePoll ms after the last job of a
      round finished; off while no repository is open. }
    FSubTimer: TTimer;
    { The submodules' actions: Repository > Submodules, the section's menu with
      the items it enables, and the index of the shown submodule's
      Update pill in the header (-1 when it has none). }
    FSubUpdateAllItem, FSubSyncAllItem, FSubAddItem: TMenuItem;
    FSubPopup: TPopupMenu;
    FSubUpdateItem, FSubSyncItem, FSubOpenItem: TMenuItem;
    FSubUpdatePill: integer;
    { Editing the repository's own files (umain.repofiles.inc): the full
      name of the file the editor holds open to edits, '' while it shows
      something else; the file's time stamp when it was loaded or saved,
      so a change on disk behind an edit is noticed; the exclude file of
      the open repository, found once when it is opened; and File > Save. }
    FEditPath, FExcludePath: string;
    { The personal commands file (.git/gittan/commands.toml in the git
      directory the worktrees share), found with FExcludePath. }
    FPersonalPath: string;
    { What .gittan/repo.toml says (gittan.repoconfig): read at open and
      on every snapshot, LoadRepoConfig. }
    FRepoConfig: TGittanRepoConfig;
    FEditStamp: LongInt;
    { The stat of the file OpenFile showed (ShownFileStamp), as it was
      before it was read or after it was last saved, or of the work
      tree's file whose changes ShowChanges showed, before they were
      read: a jump to a line of it (ShowWorkFile) reads it again when it
      changed since, edited or not, its modification time kept or not. }
    FFileStamp: string;
    FSaveItem: TMenuItem;
    { Discarding a block of changes (umain.discard.inc): the block the
      mouse is on and the row it is on (-1 for none; for a conflicted
      file the conflict whose button it is on), the timer that shows the
      pills at the row's end after a pause and the pills; the blocks
      discarded, latest last, which Changes > Undo Discard puts back; and
      the two menu items. }
    FHotDiscard, FHotRow: integer;
    { The gap row under the mouse and the part of it (gapPartRow, gapPartHeading
      or Ord of a TGapChip), see SetHotGap. }
    FHotGapEd: TATSynEdit;
    FHotGapRow, FHotGapChip: integer;
    FPillTimer: TTimer;
    FDiscardPills: TGittanHoverPills;
    { Keeping changes as code for the session (gittan.keep): the keeps
      of every file, the diff as git gave it for the shown file (the
      keeps are applied to a copy, FChangeLines), for each of its lines
      the keep it comes from or -1, the keep the mouse is on (-1 for
      none), and the index of the header's Unkeep pill (-1 for none). }
    FKeeps: TGittanKeeps;
    FRawChangeLines: TStringList;
    FKeptOf: TIntegerDynArray;
    { The old file's line of each line of FChangeLines once the keeps
      are applied (0 for none), which counting the rewritten diff would
      get wrong after a kept added or deleted line. }
    FKeptOldNum: TIntegerDynArray;
    FHotKeep: integer;
    FHeaderUnkeep: integer;
    { Leaving changes out of the commit (umain.leaveout.inc): the
      changes left out of every file, for each line of FChangeLines the
      one it is or -1, the index of the header's Include All pill (-1
      for none), and whether the pills shown have Leave Out or Include. }
    FLeftOut: TGittanKeeps;
    FLeftOutOf: TIntegerDynArray;
    FHeaderInclude: integer;
    FPillChoose: boolean;
    { The pills have Put into Its Commit too (umain.absorb.inc). }
    FPillAbsorb: boolean;
    FDiscards: array of TGittanDiscard;
    FDiscardItem, FUndoDiscardItem, FLeaveOutItem: TMenuItem;
    { Changes > Put Change into Its Commit... (umain.absorb.inc). }
    FAbsorbChangeItem: TMenuItem;
    { Resolving one conflict at a time (umain.conflicts.inc): the diff
      line of each conflict's "<<<<<<<" (set by ShowChanges with the
      roles) and its row in the view (found with the block rows), which
      take the discard band's buttons for a conflicted file; the list
      the button drops down (the sides to take) or the conflict badge
      drops down (the conflicted files), what it holds, and the conflict
      a pick resolves; and the File and editor menu items. }
    FConflictStarts, FConflictEnds, FConflictRows, FConflictEndRows: TIntegerDynArray;
    FConflictPopup: TGittanPopupList;
    FConflictPopupFiles: boolean;
    FConflictPaths: TStringArray;
    FConflictPicks: array of TGittanConflictPick;
    FResolveIndex: integer;
    FResolveItem, FResolveEditItem: TMenuItem;
    { The default branch of the remote (origin/main) and the merge base
      of the branch with it, Compare With's "origin/main (Merge Base)";
      and the branch's lead on and lag behind its upstream, for the
      status bar. All read by LoadRepository. }
    FDefaultBranch, FMergeBase: string;
    FHasUpstream: boolean;
    { The upstream's short name (origin/main) the push and pull hints
      name, '' when git could not tell. }
    FUpstreamName: string;
    { Where a push goes (the snapshot's PushName), for the push hints. }
    FPushName: string;
    FAhead, FBehind: integer;
    { When a push or pull of this session last left the branch known to be
      as on the remote, which a push does not write to FETCH_HEAD; 0 for
      none. }
    FSyncedAt: TDateTime;
    { What CommitsSincePull last counted, and what for. }
    FSincePull: integer;
    FSincePullKey: string;
    { The branch was rewritten since it was pushed (the snapshot's
      Rewritten): Force Push is the next step, not Pull. }
    FRewritten: boolean;
    { A branch without an upstream: its commits on no remote, -1 without
      a remote (the snapshot's NotOnRemote). }
    FNotOnRemote: integer;
    { Rebase or Merge in the summary's row of a branch behind the default
      branch fetches first: the ref to rebase onto (FAfterFetchRebase) or
      merge once the fetch is done, and the branch it is for; '' while
      none waits. }
    FAfterFetchRef, FAfterFetchBranch: string;
    FAfterFetchRebase: boolean;
    { What git is in the middle of ("merging", "rebasing", ...) and how
      many files have conflicts, read by LoadRepository; and the role of
      each line of FChangeLines in a conflict (see gittan.conflicts),
      set by ShowChanges for a conflicted file, nil otherwise. }
    FOperation: string;
    {** The branch the rebase in progress is of (head-name), '' for none
      or a rebase of a detached HEAD. }
    FRebaseBranch: string;
    FConflictFiles: integer;
    FConflictRoles: TIntegerDynArray;
    FContextFromSummary: boolean;
    FHeader: TGittanFileHeader;
    FNav: TGittanChangeNav;
    FNavUpdateQueued: boolean;
    FFindBar: TGittanFindBar;
    { The last match Find selected is in the old side of Side by Side. }
    FFindInOld: boolean;
    { The symbol bar and the symbols it lists; the symbol index of the
      repository with the state of its building (see umain.index.inc:
      the files git lists, the next of them, how many there are, the one
      being parsed, the hidden editor and adapter that parse, the timer
      that gives up on a parse, and whether the index has changed since
      it was written); and the word under the mouse, the editor and row
      it is in, whether it is underlined as a link, and the timer that
      shows its definition. }
    FSymbolBar: TGittanSymbolBar;
    FSymbols: TGittanSymbols;
    { The file of each of FSymbols, relative to the root, when the bar
      lists the repository; nil when it lists the shown file. }
    FSymbolFiles: TStringList;
    { Whether each of FSymbols is in the old side's text (Go > Changed
      Symbols in the side-by-side view), nil when none is. }
    FSymbolOnOld: array of boolean;
    { Whether the rows of FSymbols in other files are places to go to as
      they are (the uses Go > Callers of Changed Symbols lists), not
      definitions to look up in the file's text. }
    FSymbolPlaces: boolean;
    FIndex: TGittanSymbolIndex;
    FIndexQueue: TStringList;
    FIndexPos, FIndexTotal: integer;
    FIndexCurrent: string;
    FIndexEdit: TATSynEdit;
    FIndexAdapter: TATAdapterEControl;
    FIndexTimer: TTimer;
    FIndexing, FIndexSaveNeeded: boolean;
    { A file is being loaded into FIndexEdit, which pumps messages for a
      large one (IndexNext). }
    FIndexLoading: boolean;
    FHoverTimer: TTimer;
    { The hint of the row under the mouse in the tree of changed files
      or of submodules (FTreeHintTree) and the timer that shows it, see
      FileTreeMouseMove and SubTreeMouseMove. }
    FTreeHint: string;
    FTreeHintNode: TTreeNode;
    FTreeHintTree: TTreeView;
    FTreeHintTimer: TTimer;
    FHoverEd: TATSynEdit;
    FHoverWord: string;
    { The hint of the blame cell under the mouse, see umain.blame.inc. }
    FHoverBlame: string;
    FHoverRow: integer;
    FHoverLinked: boolean;
    FLinkColor: TColor;
    FSummaryBox: TScrollBox;
    FSummary: TGittanSummary;
    { The README under a clean summary, see umain.mdpreview.inc. }
    FReadme: TGittanMarkdownPreview;
    FWelcome: TGittanWelcome;
    { The rows at the top of the sidebar, the page about the repository
      and the job that reads its facts; see umain.repopage.inc. }
    FSideNav: TGittanSideNav;
    { The sidebar row of the view shown, which the Graph row stands in
      for while the commit graph is open. }
    FNavViewRow: integer;
    FRepoPage: TGittanRepoPage;
    { The Commands page, in the box too, the repository's commands
      shown on it, the hash of its commands file and the command
      running (umain.commands.inc). }
    FCommandPage: TGittanCommandPage;
    { The Project page, in the box too (umain.project.inc), whether
      a snapshot came since its reports were built, and whether their
      reload is queued (ReloadProjectAsync). }
    FProjectPage: TGittanProjectPage;
    { The terminal under the editor (umain.terminal.inc), made the first
      time it is shown, and the splitter over it. }
    FTermView: TGittanTermView;
    FTermSplitter: TSplitter;
    { The panel the terminal is in, the strip of tabs over it, the Git
      Log beside the terminal and which of the two shows (BottomTerminal,
      BottomCmdLog). }
    FBottomPanel: TPanel;
    FBottomTabs: TGittanPanelTabs;
    FCmdLogView: TGittanCmdLogView;
    FBottomTab: integer;
    { The Search view of the panel, the search it waits for, and the
      repository its hits are of. }
    FSearchView: TGittanSearchView;
    FSearchJob: TGittanSearchJob;
    FSearchRoot: string;
    { The ids last asked of git for a link in the terminal, each with the
      commit it names ('' for none), the oldest written over first
      (FTermLinkNext): the mouse asks again and again, along a log's
      column of ids too, and each asking is a git process and a row of
      the Git Log. An id that named none is asked for again after a few
      seconds (Asked, a tick count): a fetch may have brought it. }
    FTermLinks: array[0..63] of record
      Id, Commit: string;
      Asked: QWord;
    end;
    FTermLinkNext: integer;
    FProjectStale, FProjectReloadQueued: boolean;
    { What the remotes held when the sections were built
      (SubmoduleInfosKey). }
    FProjectRemotes: string;
    { When the sections were built (GetTickCount64): they tell how long
      ago the project was built, and a build outside Gittan brings no
      snapshot. }
    FProjectLoaded: QWord;
    { The list of the kinds of project to pick from, under the page's
      chip. }
    FKindsPopup: TGittanPopupList;
    FRepoCommands: TGittanRepoCommands;
    FRepoProjects: TGittanProjects;
    { The commands files read with FRepoCommands, a section each on the
      page. }
    FCommandsFiles: TGittanCommandsFiles;
    FCommandsHash: string;
    FCommandJob: TGittanCommandJob;
    FCommandName, FCommandProject, FCommandLine: string;
    FCommandSource: TGittanCommandSource;
    FCommandRead: integer;
    { The Files page, in the box too (umain.files.inc): whether it
      follows HEAD (else it shows the commit Browse Files... picked),
      and the file of its commit shown in the editor: its path, its
      commit and what the page calls it. }
    FFilesPage: TGittanFilesPage;
    FFilesHead: boolean;
    { The last commits of its rows being read, and those found so far. }
    FLastCommitsJob: TGittanLastCommitsJob;
    FFilesLast: TGittanLastCommits;
    { The menu of a row, and the entry it is about. }
    FFilesPopup: TPopupMenu;
    FFilesSaveItem, FFilesRevealItem, FFilesEditorItem: TMenuItem;
    FFilesEntry: TGittanTreeEntry;
    FBlobPath, FBlobCommit, FBlobName: string;
    { The Pull Requests page, in the box too, and its View menu item,
      both there only with gh (umain.pulls.inc). }
    FPullPage: TGittanPullPage;
    FPullsItem: TMenuItem;
    { The page of a submodule, in the box too (umain.submodules.inc). }
    FSubPage: TGittanSubPage;
    FRepoInfoJob: TGittanRepoInfoJob;
    FRepoInfoAgain: boolean;
    { The list that drops down from the branch in the summary, with the
      branch to switch to for each of its items ('' for a header). }
    FBranchPopup: TGittanPopupList;
    FBranchNames: TStringList;
    { Branch management (umain.branches.inc): per row of the branch list
      the remote-tracking branch of a remote row, the branches Delete
      Gone Branches deletes, the menu of a branch and the branch it is
      for (its name, its ref, and the remote branch it deletes). }
    FBranchRefs, FGoneToDelete: TStringList;
    FBranchMenu: TPopupMenu;
    FMenuBranch, FMenuBranchRef, FMenuBranchUpstream: string;
    { What the branch list drops down for, and the Branch menu's items,
      whose captions name the current branch. }
    FBranchListMode: TGittanBranchListMode;
    FSwitchItem, FNewBranchItem, FMergeItem, FRebaseItem, FCompareBranchItem,
      FCompareBackItem, FUpstreamItem: TMenuItem;
    { The upstream list (umain.branches.inc), the branch it is for, and
      per row what a pick does: '' nothing, '+' and a remote to push
      there, '-' to stop tracking, '=' and a remote-tracking branch to
      track it. }
    FUpstreamPopup: TGittanPopupList;
    FUpstreamRows: TStringList;
    FUpstreamBranch: string;
    { Tags (umain.tags.inc): what the list read when it opened, the list
      with, as each row's tag, the index in FTags of its tag (TagRowNew
      for the New row), the menu of a tag and the one it is
      for, the remote pushes and deletions go to, and the Branch menu's
      items. }
    FTags: TGittanTags;
    FTagPopup: TGittanPopupList;
    { The file header's View chip drops this: the view's modes and the
      history of the file, as the menu items they stand for
      (FViewItems), each at its row (FViewRows). }
    FViewPopup: TGittanPopupList;
    FViewItems: array of TMenuItem;
    FViewRows: array of integer;
    FCodeHistoryItem, FGoFileHistoryItem, FTimelapseItem: TMenuItem;
    FOlderCommitItem, FNewerCommitItem: TMenuItem;
    { The submodules, dropped from the Repository page's tile when there
      is more than one; a pick shows that one's page. }
    FSubListPopup: TGittanPopupList;
    { The popup's index of each submodule's row, in FSubmodules' order. }
    FSubListRows: array of integer;
    FTagMenu: TPopupMenu;
    FMenuTag: TGittanTag;
    FTagRemote: string;
    FTagsItem, FNewTagItem, FPushTagsItem: TMenuItem;
    { The reflog (umain.reflog.inc): HEAD's reflog as the list read it
      when it opened, the list with, as each row's tag, the index in
      FReflog of its line, the menu of a line and
      the line it is for, and the Branch menu's item. }
    FReflog: TGittanReflog;
    FReflogPopup: TGittanPopupList;
    FReflogMenu: TPopupMenu;
    FMenuReflog: TGittanReflogEntry;
    FReflogItem: TMenuItem;
    { Undo and Redo of what moved the branches (umain.undo.inc): the
      steps, and the Branch menu's items. }
    FUndoHistory: TGittanUndoHistory;
    FUndoItem, FRedoItem: TMenuItem;
    { Worktrees (umain.worktrees.inc): Branch > Worktrees..., the list,
      the worktrees it shows, the menu of one and the one it is for. }
    FWorktreesItem: TMenuItem;
    FWorktreePopup: TGittanPopupList;
    { Git flow (umain.gitflow.inc): Branch > Git Flow, the setup and the
      branches it was last filled with (a Finish item's tag indexes
      them), the kind a start asks a name for, and the branch of git
      flow the branch list's menu is for. }
    FFlowMenu: TMenuItem;
    FFlow: TGittanFlow;
    FFlowBranches: TGittanFlowBranches;
    { The git flow and its branches as of the last snapshot, which the
      Branch menu and the branch list's menu read, so opening them runs
      no git. }
    FSnapFlow: TGittanFlow;
    FSnapFlowBranches: TGittanFlowBranches;
    FFlowAskKind: TGittanFlowKind;
    FMenuFlowBranch: TGittanFlowBranch;
    { The repository list (umain.repolist.inc): File > Add to Repository
      List, the menu of a right-click in the welcome view and the entry
      or recent repository it is for. }
    FAddListItem: TMenuItem;
    FListPopup: TPopupMenu;
    FListEntry: TGittanRepoEntry;
    FListRoot: string;
    { The command palette (umain.palette.inc): its item in the Go menu,
      the list and the action of each of its rows, by name. }
    FPaletteItem: TMenuItem;
    FPalettePopup: TGittanPopupList;
    FPaletteNames: TStringList;
    { What the palette knows about some actions beside their names
      (InitPaletteHelp): the handler an action is known by, its note
      and its keywords. }
    FPaletteHelpCode: array of CodePointer;
    FPaletteHelpNote, FPaletteHelpKeys: array of string;
    { The buttons left and right of the palette while it is open. }
    FPaletteLeft, FPaletteRight: TGittanPaletteSide;
    { Back and Forward (umain.nav.inc): the places left, the place shown
      as last noted (FNavValid once there is one), set while a place is
      being shown again, and the Go menu's items. }
    FNavHistory: TGittanNavHistory;
    FNavPlace: TGittanPlace;
    FNavValid, FNavBusy: boolean;
    FBackItem, FForwardItem: TMenuItem;
    FWorktreeMenu: TPopupMenu;
    FListedWorktrees: TGittanWorktrees;
    FMenuWorktree: TGittanWorktree;
    { Stashes (umain.stash.inc): what the last snapshot listed, the list
      that drops from the status bar's stash chip with the stashes it
      shows (FListedStashes, a copy, since a snapshot replaces FStashes
      while the list is up) and, as each row's tag, the index in them of
      its stash (StashRowNew for the New row), the menu of a stash and the one it is for, the range
      a compared stash is the base as and the stash it is of, the stash
      the base chip's list is for with its rows, and the Stash menu's
      items. }
    FStashes: TGittanStashes;
    FStashPopup: TGittanPopupList;
    FListedStashes: TGittanStashes;
    FStashMenu: TPopupMenu;
    FMenuStash: TGittanStash;
    FStashRange, FStashRangeId, FBaseStashId: string;
    FBaseApplyIndex, FBasePopIndex, FBaseDropIndex: integer;
    FStashAllItem, FStashChosenItem, FPopStashItem, FApplyStashItem,
      FStashListItem: TMenuItem;
    { The commit graph, in the middle of the form, from the status bar's
      ahead/behind counts or View > Commit Graph. }
    FGraph: TGittanCommitGraph;
    { How many commits the graph was last read with, for a reload with
      other toggles (GraphReload). }
    FGraphLoadLimit: integer;
    { The notice over the form while a fetch, pull or push runs: at once
      when a pre-push hook has to run first, else after NoticeDelay; and
      what a failed one or a failed commit said. }
    FNotice: TGittanNotice;
    FNoticeTimer: TTimer;
    FNoticeHook: boolean;
    { The remote job is in the Dock (gittan.dockprogress), from its
      notice on. }
    FDockJob: boolean;
    { Looks each second whether a push has gone silent: past
      PushSilentFrom the status bar and the notice count the seconds,
      past PushStopFrom the notice has a Stop button. }
    FPushTimer: TTimer;
    FPushSilent, FPushStop: boolean;
    { The notice tells of a failed commit: its first button commits
      again. }
    FNoticeCommit: boolean;
    { That commit was one of Commit All's: made again from the notice it
      is still held to its plan (FRetryPlanned, for the StartCommit the
      notice calls). }
    FNoticePlanned, FRetryPlanned: boolean;
    { Skip Hooks and the co-authors the failed planned commit was made
      with, which ComposeEnd put back: Commit Again uses them again. }
    FRetrySkipHooks, FRetrySignOff: boolean;
    FRetryCoAuthors: TStringArray;
    { The co-authors the planned commit under way was made with, which
      the More menu may change while it runs: FRetryCoAuthors when it
      fails. }
    FPlannedCoAuthors: TStringArray;
    { The commit under way is Commit Again of a planned commit, made with
      FRetrySkipHooks and FRetryCoAuthors: the More menu's own are left
      as they are when it is made. }
    FCommitRetried: boolean;
    { The commit under way is of the whole index (a merge's): it wrote
      more files than those chosen. }
    FCommitWhole: boolean;
    { The banner over the file header and the summary: what failed, until
      it is closed (BannerError). }
    FBanner: TGittanBanner;
    { What a failure notice's first button runs again. }
    FRetryKind: TGittanRemoteKind;
    { For rkFetchPull, the pull request and the commit reviewed. }
    FRetryPull: TGittanPullRequest;
    FRetryReviewed: string;
    FRetryBaseMoved: boolean;
    FRetryMode: TGittanPullMode;
    FRetryArg, FRetryRemote: string;
    { A clone's folder and submodules, for Clone Again; a submodule's
      path and branch, for Try Again after an add. }
    FRetryRoot, FRetryPath, FRetryBranch: string;
    { What the pull that failed was of (its job's Checkout), which Pull
      Again is of. }
    FRetryCheckout: string;
    FRetrySubmodules: boolean;
    { The failed push skipped the pre-push hook, and Push Again does too. }
    FRetryNoVerify: boolean;
    { The job failed was a resumed update with nothing left to do again
      safely, which an ordinary update would not keep to. }
    FRetryNone: boolean;
    { A Git LFS download's commits, an empty one for the work tree: the
      one StartRemote hands its job (FLfsRefs), the failed one's for Try
      Again (FRetryRefs), and the sides of the image or binary file shown
      that are not downloaded (FLfsSides), for the header's Download. }
    FLfsRefs, FRetryRefs, FLfsSides: TStringArray;
    { The header pill of that Download: after the conflict's pills for
      a file in conflict, which stay. }
    FLfsPill: integer;
    { A file git calls binary shown as text (TGittanRepo.DecodedChanges):
      its encoding while the change view shows one, '' otherwise; the
      path the user asked to see as plain text (Show as Text), '' for
      none; and the header pill that asks it, or shows the file as
      binary again, -1 for none. }
    FDecoded, FPlainPath: string;
    { The file Show as Binary was asked of, which is not read as text
      again until another is shown. }
    FBinaryPath: string;
    FAsTextPill: integer;
    { The background fetch (umain.remote.inc): its job, apart from
      FRemoteJob so the rest of the form is never busy for it, the timer
      that looks once a minute whether one is due, and what StartRemote
      was asked meanwhile, run once it is done (FPendingRemote; for a
      pull request's fetch, rkFetchPull, that one in FPendingPull and the
      commit reviewed in FPendingReviewed; for a push or a pull, the checkout it
      was asked on in FPendingHead, as CheckoutId gives it). }
    FAutoFetchJob: TGittanRemoteJob;
    { Where the repository stands with Git LFS: the job reading it, the
      root and HEAD it last read it for (FLfsChecked, so a snapshot of
      the same commit does not read it again) and the banner shown for
      it (FLfsShown), not shown again once closed until it changes. }
    FLfsCheckJob: TGittanLfsCheckJob;
    FLfsChecked, FLfsShown: string;
    { The left-behind submodules the Catch Up All banner was shown for
      (ShowCatchUpAll). }
    FCatchUpShown: string;
    { What UpdateSubmodulesAsk told of last, '' for nothing: the question
      the user said yes to, when its update waits for the background
      fetch; and what the index recorded for the submodules as it looked. }
    FSubAsked, FSubRecorded: string;
    { Git LFS locks (umain.lfslocks.inc): whether git-lfs is installed,
      as the check found, the files that may be locked, as it read
      them (sorted), the locks the job last read,
      the job and whether to read again when it is done, the header's
      note of a lock and the note it took the place of, the file menu's
      items, Repository > Git LFS Locks...,
      its list, the locks it shows and the one its menu is for. }
    FLfsInstalled: boolean;
    FLfsLockable: TStringList;
    FLfsLocks, FListedLocks: TGittanLfsLocks;
    FLfsLocksJob: TGittanLfsLocksJob;
    FLfsLocksAgain: boolean;
    FLockNote, FLockNoteWas, FMenuLock: string;
    FLfsLockSepItem, FLfsLockItem, FLfsUnlockItem, FLfsLocksItem: TMenuItem;
    FLfsLocksPopup: TGittanPopupList;
    FLfsLocksMenu: TPopupMenu;
    { The commit HEAD was on in the last snapshot, the key's half that
      CheckLfs reads without running git on this thread. }
    FSnapHead: string;
    FAutoFetchTimer: TTimer;
    FPendingRemote: boolean;
    { The update of submodules RunPendingRemote queued, until it runs:
      StopRemoteJob drops it as it does FPendingRemote. }
    FPendingSubQueued: boolean;
    { The background fetch's last try and how many in a row failed (or
      found no remote): the next waits AutoFetchMinutes, doubled for
      each failure up to AutoFetchBackoffMax times. }
    FAutoFetchTried: TDateTime;
    FAutoFetchFails: integer;
    FPendingKind: TGittanRemoteKind;
    FPendingMode: TGittanPullMode;
    FPendingBaseMoved: boolean;
    FPendingArg, FPendingRemoteName, FPendingReviewed, FPendingHead: string;
    { What was compared with as a pull request's fetch was asked for, and
      as the one that runs was started. }
    FPendingCompare, FFetchCompare: string;
    FPendingPull: TGittanPullRequest;
    FPendingNoVerify: boolean;
    FPendingSubmodules: string;
    { The checkout (CheckoutId) the push or pull a banner offers after a
      commit or a pull is for (OfferCommitRemote): one checked out
      since is not pushed or pulled from it. }
    FOfferHead: string;
    { The list a click on the status bar's pull request drops down; each
      row's tag is what it does (the pa* constants). }
    FPullPopup: TGittanPopupList;
    { An action on a pull request on the forge (umain.pulls.inc): the
      job running it, the pull request the card's menu was opened for
      and that menu. }
    FPullActionJob: TGittanPullActionJob;
    FActionPull: TGittanPullRequest;
    FPullCardPopup: TPopupMenu;
    FEditOld: TATSynEdit;
    { A pinch on the trackpad (PinchZoom): the editors' zoom when it
      began, in percent, and how much larger it has made them since. }
    FPinchBase: integer;
    FPinchScale: double;
    FPinchEdit: TATSynEdit;
    FZoomBox: TGittanZoomBox;
    { The hidden editor that parses another changed file for Go to
      Definition, with its adapter; made on the first lookup. }
    FScratch: TATSynEdit;
    { A lookup runs in the scratch editor, or the hover's lookup runs:
      both wait for parses with the message loop running, and must not
      start again inside themselves. }
    FScratchBusy, FHoverBusy: boolean;
    FScratchAdapter: TATAdapterEControl;
    FSideSplitter: TSplitter;
    FSideRatio: double;
    FSyncingScroll: boolean;
    FBranch: string;
    { HEAD is on no branch: FBranch is a commit's id, which no protected
      branch's pattern of repo.toml is for. }
    FHeadDetached: boolean;
    FFileCount: integer;
    FStats: TGittanFileStats;
    { The last snapshot read the status; FStats is empty, not clean,
      when it did not. }
    FStatsOk: boolean;
    FLoadError: string;
    FDark: boolean;
    { The ColorBlindTones the colors were last applied with. }
    FColorBlind: boolean;
    { The change view's own line numbers, per editor ([AEd = FEditOld]):
      the text of each row, empty for a row without a number, and the
      bookmark kind that colors it (see SetRowNumbers). }
    FOwnNumbers: array[boolean] of boolean;
    FRowNumbers: array[boolean] of TStringArray;
    FRowKinds: array[boolean] of TIntegerDynArray;
    FWatcher: TGittanWatcher;
    { The repository being opened, and what to do once it is. }
    FOpenJob: TGittanOpenJob;
    FOnOpened: TOpenedEvents;
    { The branches and tags of the last snapshot, for Compare With. }
    FRefs: TStringArray;
    { How many callers are inside a stretch the watcher's refresh must
      not run under (a modal question, a wait that pumps messages, a
      refresh), and whether one came meanwhile (HoldRefresh). }
    FRefreshHold: integer;
    FRefreshPending, FRefreshQueued: boolean;
    FView: TGittanView;
    FManualLexer: boolean;
    { The change view: the diff lines of the shown file with their
      markers, the path they belong to, the gaps the user opened (pairs of
      first and last line index) and the rows the editor shows. }
    FChangeLines: TStringList;
    FCurrentPath: string;
    FExpanded: TIntegerDynArray;
    { While RebuildKeeps rebuilds (FKeepCaret): the caret's diff line,
      taken before the diff was replaced and moved to its place after
      (KeepLineMap), so the caret stays on its line. }
    FKeepCaret: boolean;
    FKeepCaretLine: integer;
    FRows: TGittanRows;
    { The rows of the old side, and the number of each diff line in the
      old and the new file (see NumberLines). }
    FRowsOld: TGittanRows;
    FOldNum, FNewNum: TIntegerDynArray;
    FOnlyChanges, FSideBySide, FWordWrap, FIgnoreWhitespace: boolean;
    FContextLines: integer;
    { The spans of the changed lines that differ word by word, one entry
      per line of FChangeLines; see gittan.worddiff. }
    FWordSpans: TGittanLineSpans;
    { The symbols of the change view (see UpdateSymbolHeadings): the first
      diff line of every block of changed lines, the name of the code tree
      range each block is in (a gap row names the block after it), the
      code tree of each side's text (valid, FRangesValid, from the end of
      a parse to the next build), and how often new headings rewrote the
      gap rows' text since the last build. }
    FBlockStarts: TIntegerDynArray;
    FHeadings: array of string;
    FCodeRanges, FOldRanges: TGittanCodeRanges;
    FRangesValid, FBuildingView: boolean;
    FGapTextRounds: integer;
    { The gap rows' text is to be written from the message loop
      (GapTextsAsync). }
    FGapTextQueued: boolean;
    { Scrolling on past the bottom of a file, or the top: the wheel
      delta pulled so far (positive downwards, towards the next file,
      negative upwards, towards the previous), the time of the last wheel
      event, whether a pull counts (not while the momentum of the gesture
      that just jumped runs on), the timer that forgets a pull left half
      way, and the colors of the pill that shows the pull. }
    FOverscroll: integer;
    FOverscrollTick: QWord;
    FOverscrollArmed: boolean;
    FOverscrollTimer: TTimer;
    FPullFill, FPullBorder, FPullText, FPullBar: TColor;
    { The block framed while its pills are up (see umain.discard.inc),
      or -1, and the frame's color. }
    FFramedBlock: integer;
    FBlockFrame: TColor;
    { View > Blame (see umain.blame.inc): whether it is on, its menu item,
      the blames of the two sides of the shown file, the job that blames
      a file, the cache of the results (TGittanBlame per side and path,
      nil for a side git could not blame), the jobs given up on, the
      width of the author column in characters, and the time the ages
      are counted from. }
    FBlameOn: boolean;
    FBlameItem: TMenuItem;
    FBlameOld, FBlameNew: TGittanBlame;
    FBlameJob: TGittanBlameJob;
    FBlameCache: TStringList;
    FBlameZombies: TGittanJobReaper;
    FBlameCols: integer;
    FBlameNow: int64;
    { The Base a click on the band set, so the summary can name the
      commit instead of the range. }
    FBlameRange: string;
    { The commit FBlameRange shows and the rest of its message, for the
      summary's card (see ShowBlameCommit). }
    FBlameCommit: TGittanCommitLine;
    FBlameBody: string;
    { The rows the commit graph showed at its last pick, newest first,
      and what its search field held: Older and Newer step through them
      (CommitStepHash), and the graph opens on them again while one of
      them is shown (ShowCommitGraph). }
    FGraphTrail: TStringArray;
    FGraphTrailFilter: string;
    { Go > Code History (see umain.history.inc): the commits shown, the
      job that fetches them, the file, the commit the lines are counted
      in (empty for HEAD), the lines (From 0 for the whole file), what
      the header calls the piece, how many commits are asked for, whether
      git had more, and the scroll position to restore when the job is
      done. }
    FHistory: TGittanHistory;
    FHistoryJob: TGittanHistoryJob;
    { The search for the commits making the changes of the graph's
      filter (change:), given up when the filter or the graph goes. }
    FChangeJob: TGittanChangeJob;
    { The commits' signatures, as read for the graph's rows and the
      card: kept per commit while the repository is open (FSignCache),
      read on a thread for the graph's commits not known yet
      (FSignJob, given up when the graph closes or is reloaded). }
    FSignCache: TGittanSignatureCache;
    FSignJob: TGittanSignJob;
    { How many of FSignJob's results the cache and the graph have. }
    FSignApplied: integer;
    FBlameSignature: TGittanSignature;
    { Taking the forge's word for a commit's signing keys (gittan.trustkeys),
      one at a time; never broken off, since it writes keys. }
    FTrustJob: TGittanTrustJob;
    FHistoryPath, FHistoryRef, FHistoryName: string;
    FHistoryFrom, FHistoryTo, FHistoryMax: integer;
    FHistoryMore: boolean;
    FHistoryTopLine, FHistoryCaretY: integer;
    { The layered rows of the history, see TGittanHistory.Layers. }
    FHistoryRows: TGittanHistoryRows;
    { The name the changes not committed yet are made under, for their
      initial (see DrawInitials). }
    FHistoryUser: string;
    { Go > Time-lapse (see umain.timelapse.inc): the versions of the file
      (their commits are in FHistory), the job that reads them, the bar
      under the editor, the timer that plays them, the commit whose
      version is shown, whether the lines it takes away are shown
      leaving first, and whether a version is being filled in. }
    FTimelapse: TGittanTimelapse;
    FTimelapseJob: TGittanTimelapseJob;
    FTimelapseBar: TGittanTimelapseBar;
    FTimelapseTimer: TTimer;
    FTimelapseCommit: integer;
    FTimelapseLeaving, FTimelapseFilling: boolean;
    { The change view of an image, in the editor's place (see
      ShowImageChanges). }
    FImageDiff: TGittanImageDiff;
    { A binary file, in the editor's place (see ShowBinaryChanges). }
    FBinaryView: TGittanBinaryView;
    { The merge editor (umain.merge.inc): a conflicted file in three
      panes, in the editor's place; whether conflicted files open in it,
      the file it shows and the item of the File menu. FMergeKeep is the
      file as it is on disk when it changed outside Gittan and the user
      kept the ticks, which Save writes over; FMergeAsked that leaving
      the view asked already. }
    FMergeView: TGittanMergeView;
    FMergeMode: boolean;
    { What each pill of the merge editor's header does (the ma constants
      in umain.merge.inc), in the pills' order. }
    FMergeActionIds: array of integer;
    FMergePath: string;
    FMergeKeep: TStringArray;
    FMergeAsked: boolean;
    FMergeEditorItem: TMenuItem;
    { View > Markdown Preview (see umain.mdpreview.inc): whether it is on,
      the page right of the editor, its splitter, its share of the width
      and the pause after an edit before the page follows. }
    FMdPreviewOn: boolean;
    FMdPreview: TGittanMarkdownPreview;
    FMdSplitter: TSplitter;
    FMdRatio: double;
    FMdTimer: TTimer;
    { View > Translations (see umain.translations.inc): whether it is on,
      its menu item, the file shown from disk ('' for a changed file) and
      the counts the header shows. }
    FTranslations: boolean;
    FTranslationsItem: TMenuItem;
    FTranslationFile, FPoStats: string;
    { The first row of each entry the navigator steps through. }
    FPoBlocks: TIntegerDynArray;
    { View > Review Comments (see umain.reviews.inc): whether it is on,
      its menu item, the job that fetches the threads, the threads of the
      pull request FThreadsNumber of FThreadsRepo with its head commit,
      what they hold (FThreadsKey), whether the last read was cut short
      (FThreadsCut) and gh's message when the last fetch failed; the diff line of each thread in the shown file
      (FThreadRows), the diff from the head to the work tree the lines
      are mapped through (for FMapDiffKey, head and path), the threads
      folded or unfolded against their default, the width the cards of
      each editor were laid out for and a canvas to measure text on. }
    FShowComments: boolean;
    FReviewItem: TMenuItem;
    FReviewJob: TGittanReviewJob;
    FThreads: TGittanReviewThreads;
    { The threads the change view shows: the pull request's while they
      apply, then the AI review's (CollectShownThreads). FThreadRows and
      the gaps' Tags index it. }
    FShown: TGittanReviewThreads;
    FThreadsNumber: integer;
    FThreadsCut: boolean;
    FThreadsRepo, FThreadsHead, FThreadsKey, FReviewError: string;
    FThreadRows: TIntegerDynArray;
    FMapDiff, FMapDiffKey: string;
    FThreadFlips: TStringList;
    FReviewWidths: array[0..1] of integer;
    FReviewMeasure: TBitmap;
    { The parts of a comment's body by the body (ReviewSegments), and the
      layouts LazInk made of their Markdown. }
    FReviewSegments: TFPObjectHashTable;
    FReviewInk: THTMLLayoutCache;
    { The thread a click on its card folds when the button comes up. }
    FGapToggle: string;
    { The link in a card a click opens when the button comes up. }
    FGapLink: string;
    { The editors' scroll bars' look, this frame's own since its colors
      follow its syntax theme. }
    FScrollbarTheme: TATScrollbarTheme;
    function Palette: TGittanPalette;
    procedure ApplyTheme;
    procedure ApplyEditorColors(AEd: TATSynEdit);
    procedure ApplyScrollbarTheme(const P: TGittanPalette);
    procedure SetupEditor(AEd: TATSynEdit);
    function AdapterOf(AEd: TATSynEdit): TATAdapterEControl;
    procedure MenuRefreshClick(Sender: TObject);
    procedure WatcherChange(Sender: TObject);
    procedure HoldRefresh;
    procedure ReleaseRefresh;
    procedure RefreshPendingAsync(Data: PtrInt);
    function OpeningText(const ADir: string): string;
    procedure OpenJobDone(Sender: TObject);
    procedure AbandonOpenJob;
    procedure ClearRepositoryViews(const AError: string);
    procedure ShowSidebar(AShown: boolean);
    procedure StartWatcher;
    procedure StopWatcher;
    procedure HoldWatcher;
    function WatchPace: integer;
    procedure AppActivate(Sender: TObject);
    procedure AppDeactivate(Sender: TObject);
    function LoadRepository: boolean;
    procedure ApplySnapshot(const ASnap: TGittanRepoSnapshot);
    procedure RefreshRepository(ASnap: PGittanRepoSnapshot = nil);
    procedure RefreshRepositoryHeld(ASnap: PGittanRepoSnapshot);
    procedure ShowError(const AMessage: string);
    procedure ShowWelcome(const AError: string);
    procedure WelcomeOpen(Sender: TObject);
    procedure WelcomeOpenRecent(Sender: TObject; const ARoot: string);
    procedure WelcomeClone(Sender: TObject);
    procedure WelcomeInit(Sender: TObject);
    procedure WelcomeListMenu(Sender: TObject; AEntry: TGittanRepoEntry;
      const ARoot: string; const APos: TPoint);
    procedure WelcomeListChanged(Sender: TObject);
    function SelectedPath: string;
    function StatIcon(const AStat: TGittanFileStat): integer;
    function StatHint(const AStat: TGittanFileStat): string;
    procedure UpdateStatus;
    procedure UpdateStatusTransport;
    procedure UpdateSyncLabel;
    function CommitsSincePull: integer;
    {** The checks of a pull request for the status bar: red with the
      failing ones counted, amber with the pending ones, green when all
      passed, or stNormal without checks. }
    function PullChecks(const APull: TGittanPullRequest; out ACount: integer): TGittanStatusTone;
    {** The status bar's hint for a pull request: its number and title,
      the checks by outcome, and what a click does. }
    function PullHint(const APull: TGittanPullRequest): string;
    procedure UpdateSyntaxChecks;
    procedure MarkNews;
    procedure MenuNewTabClick(Sender: TObject);
    procedure MenuCloseTabClick(Sender: TObject);
    procedure MenuNextTabClick(Sender: TObject);
    procedure EditAction(AAction: TEditAction);
    procedure MenuEditActionClick(Sender: TObject);
    procedure MenuMinimizeClick(Sender: TObject);
    procedure MenuZoomWindowClick(Sender: TObject);
    procedure MenuBringAllToFrontClick(Sender: TObject);
    procedure MenuHelpWebsiteClick(Sender: TObject);
    procedure MenuHelpReleasesClick(Sender: TObject);
    procedure MenuHelpIssueClick(Sender: TObject);
    procedure MenuPrevTabClick(Sender: TObject);
    {$IFDEF OWNBAR}
    function OwnBar: TGittanOwnTitleBar;
    {$ENDIF}
    procedure BuildMenu;
    procedure BuildSyntaxMenu;
    procedure AddLexerItems;
    procedure MenuOpenClick(Sender: TObject);
    procedure MenuSyntaxClick(Sender: TObject);
    procedure MenuAutoLexerClick(Sender: TObject);
    procedure MenuSummaryClick(Sender: TObject);
    procedure MenuRepoDiffClick(Sender: TObject);
    procedure SummaryBoxResize(Sender: TObject);
    procedure SummarySelectFile(Sender: TObject; const APath: string);
    procedure ShowSummary;
    procedure LeaveEditorViews;
    procedure SetupSideNav;
    procedure SideNavPick(Sender: TObject; AIndex: integer);
    procedure SetNavRow(ARow: integer);
    procedure GraphClosed(Sender: TObject);
    procedure MenuRepoInfoClick(Sender: TObject);
    procedure RepoPageOpenTarget(Sender: TObject; ATarget: TGittanRepoTarget;
      const AName: string; const AScreenRect: TRect);
    procedure SubListPopupPick(Sender: TObject; AIndex: integer);
    procedure ShowRepoInfo;
    procedure StartRepoInfoJob;
    procedure AbandonRepoInfoJob;
    procedure RepoInfoJobDone(Sender: TObject);
    procedure HideBoxPages;
    procedure SetupPullPage;
    procedure MenuPullsClick(Sender: TObject);
    procedure ShowPulls;
    function CanCreatePull(const ABranch: string): boolean;
    procedure CreatePull(ABranch: string);
    procedure OpenNewPull(ABranch: string);
    function PushesElsewhere(const ARemote: string): boolean;
    procedure OpenPushedPull(Data: PtrInt);
    procedure AskNewPull(ABranch, ARemoteBranch, AHeadRepo: string);
    function FillNewPull(var ANew: TGittanNewPull; const ABranch: string; ABases: TStrings): boolean;
    function PullTemplateAt(const ACommit: string): string;
    procedure StartNewPull(const ANew: TGittanNewPull; const ABranch: string);
    procedure NewPullDone(Sender: TObject);
    procedure NewPullRetryClick(Sender: TObject);
    procedure NewPullOpenClick(Sender: TObject);
    procedure PushedBanner(const ATitle, ABranch: string);
    procedure MenuNewPullClick(Sender: TObject);
    procedure NewPullBannerClick(Sender: TObject);
    procedure UpdatePullPage;
    procedure UpdatePullCount;
    procedure PullPageCompare(Sender: TObject; const APull: TGittanPullRequest);
    procedure PullPageContext(Sender: TObject; const APull: TGittanPullRequest;
      const AScreenPos: TPoint);
    procedure PullCardMenuClick(Sender: TObject);
    {** Whether an action can be done to a pull request now, as far as
      the frame goes: the forge acts, a repository is open and no action
      runs. }
    function PullActsNow: boolean;
    function PullOffers(const APull: TGittanPullRequest): TPullOffers;
    procedure AskReviewed(const APull: TGittanPullRequest; AQuiet: boolean);
    procedure OfferSince;
    procedure StartSinceAsync(Data: PtrInt);
    procedure ReviewedJobDone(Sender: TObject);
    function CompareKey: string;
    function KeptPullOf(const AKey: string): integer;
    procedure DropKeptPull(const AKey: string);
    procedure SinceOfferClick(Sender: TObject);
    procedure AbandonReviewedJob;
    function HasChecks: boolean;
    procedure UpdateBottomTabs;
    procedure MenuChecksClick(Sender: TObject);
    procedure ShowChecks(const APull: TGittanPullRequest);
    function ChecksKey: string;
    procedure ReadChecks(AAsked: boolean = False);
    procedure OwnChecks;
    procedure RefreshChecks;
    procedure ChecksJobDone(Sender: TObject);
    procedure FollowChecks;
    procedure AbandonChecksJob;
    procedure ForgetChecks;
    procedure UpdateRerun;
    procedure ChecksRerun(Sender: TObject);
    procedure ChecksRerunDone(Sender: TObject);
    procedure ChecksOpenUrl(Sender: TObject; const AUrl: string);
    function CheckLinkFile(const AName: string): string;
    function CheckLinkCheck(Sender: TObject; const ALink: TGittanTermLink): boolean;
    procedure CheckLinkClick(Sender: TObject; const ALink: TGittanTermLink);
    {** Whether AAction can be done to APull now: PullActsNow, and the
      pull request fits it (PullActionFits). }
    function CanPullAction(const APull: TGittanPullRequest; AAction: TGittanPullAction): boolean;
    {** Does AAction to APull on the forge: asks the words of a review
      (a request for changes and a comment need some) or whether to
      merge, then runs the job; its end says so in a banner and asks
      the forge for the pull requests again. }
    procedure StartPullAction(const APull: TGittanPullRequest; AAction: TGittanPullAction);
    procedure PullActionDone(Sender: TObject);
    procedure AbandonPullAction;
    procedure AbandonNewPull;
    procedure SummaryReviewClick(Sender: TObject; const AScreenRect: TRect);
    procedure ReviewPopupPick(Sender: TObject; AIndex: integer);
    procedure PullPageWorkingTree(Sender: TObject);
    procedure PullPageRefresh(Sender: TObject);
    procedure SetupFilesPage;
    procedure MenuFilesClick(Sender: TObject);
    procedure ShowFiles;
    procedure ShowFilesAt(const AHash, AName, ASubject: string);
    procedure RefreshFilesPage;
    function FilesPageRead(Sender: TObject; const AFolder: string;
      out AList: TGittanTreeEntries; out AError: string): boolean;
    procedure FilesPageOpen(Sender: TObject; const AEntry: TGittanTreeEntry);
    procedure FilesPageFolderChange(Sender: TObject);
    function NewFilesItem(const ACaption: string; AClick: TNotifyEvent): TMenuItem;
    procedure FilesPageContext(Sender: TObject; const AEntry: TGittanTreeEntry;
      const APos: TPoint);
    procedure MenuFilesOpenClick(Sender: TObject);
    procedure MenuFilesSaveClick(Sender: TObject);
    procedure FilesPageWantLast(Sender: TObject);
    procedure StartLastCommits(ABatch: integer; const ACommit, AFolder: string;
      const ANames: TStringArray);
    procedure LastCommitsDone(Sender: TObject);
    procedure AbandonLastCommits;
    procedure MarkFilesPage;
    function ReadCommitFile(const APath, ACommit: string; out AData: RawByteString): boolean;
    procedure SaveCommitFile(const APath, ACommit: string);
    procedure ShowBlob(const APath: string);
    function BlobData(out AData: RawByteString): boolean;
    procedure OpenBlobOutside;
    procedure SaveBlobAs;
    procedure SetupProjectPage;
    procedure LoadProject;
    procedure ReloadProjectAsync(Data: PtrInt);
    procedure MenuProjectClick(Sender: TObject);
    procedure MenuTerminalClick(Sender: TObject);
    procedure PanelButtonClick;
    procedure PanelMenuClick(const AScreenRect: TRect);
    procedure PanelPopupPick(Sender: TObject; AIndex: integer);
    procedure ShowTerminal(AShow: boolean);
    procedure MenuCmdLogClick(Sender: TObject);
    procedure MenuSearchClick(Sender: TObject);
    procedure SearchAsk(Sender: TObject);
    procedure SearchEdited(Sender: TObject);
    procedure AbandonFindForText;
    procedure SearchJobDone(Sender: TObject);
    procedure AbandonSearchJob;
    procedure SearchOpen(Sender: TObject; const APath: string; ARow, ACol: integer;
      AFocus: boolean);
    function ShowWorkFile(const APath: string): boolean;
    procedure SearchLeave(Sender: TObject);
    procedure ShowBottom(AShow: boolean; ATab: integer = -1);
    procedure BottomFollowRepo;
    function BottomShown(ATab: integer): boolean;
    function BottomFocused: boolean;
    procedure BottomTabPick(Sender: TObject);
    procedure BottomTabClose(Sender: TObject);
    procedure TermExit(Sender: TObject);
    function TermLinkFile(const AName: string; out AFull: string): boolean;
    function TermLinkCommit(const AId: string): string;
    function TermLinkCheck(Sender: TObject; const ALink: TGittanTermLink): boolean;
    procedure TermLinkClick(Sender: TObject; const ALink: TGittanTermLink);
    procedure ApplyTermTheme;
    function TermFocused: boolean;
    procedure ShowProject;
    procedure ProjectPageOpenUrl(Sender: TObject; const AText: string);
    procedure ProjectPageIgnore(Sender: TObject; const ACheck: TGittanProjectCheck);
    procedure ProjectPageRun(Sender: TObject; const AProject, AName, ACommand: string);
    procedure ProjectPageShowSubmodule(Sender: TObject; const APath, ASince: string);
    procedure ProjectRemotesDone;
    procedure ProjectPagePickKinds(Sender: TObject; const AScreenRect: TRect);
    procedure KindsPopupPick(Sender: TObject; AIndex: integer);
    function ProjectKindNames: string;
    procedure RunCommandRecord(const ACmd: TGittanRepoCommand; AInTerminal: boolean);
    procedure SetupCommandPage;
    function CommandsTrusted: boolean;
    procedure LoadRepoCommands;
    procedure MenuCommandsClick(Sender: TObject);
    procedure ShowCommands;
    procedure CommandPageRun(Sender: TObject; AIndex: integer);
    procedure CommandPageRunInTerminal(Sender: TObject; AIndex: integer);
    procedure RunRepoCommand(AIndex: integer; AByKey: boolean;
      AInTerminal: boolean = False);
    procedure CommandJobOutput(Sender: TObject);
    procedure CommandJobDone(Sender: TObject);
    procedure AbandonCommandJob(AWait: boolean);
    procedure CommandPageStop(Sender: TObject);
    procedure CommandPageTrust(Sender: TObject);
    procedure CommandPageEditFile(Sender: TObject);
    procedure CommandPageEditPersonal(Sender: TObject);
    procedure LoadRepoConfig;
    procedure NoteRepoConfigError(const AOld: string);
    function CommitConfigNote: string;
    function EffectiveIssueTracker: TGittanIssueTracker;
    procedure OfferRepoIssues;
    procedure RepoIssuesTrustClick(Sender: TObject);
    procedure EditCommandsFile(const AFileName, AShown, ATemplate: string);
    procedure CommandPageCopyOutput(Sender: TObject);
    function CommandKey(AKey: word; AShift: TShiftState): boolean;
    procedure OpenTerminal(const ACommand: string);
    procedure ShowEditor;
    procedure ShowImageChanges(const APath: string);
    procedure ShowBinaryChanges(const APath: string);
    procedure ShowLfsDownload(const APath: string);
    procedure StartLfsDownload(const APath: string; const ARefs: TStringArray);
    procedure CheckLfs;
    procedure LfsCheckDone(Sender: TObject);
    procedure StartLfsLocks;
    procedure LfsLocksDone(Sender: TObject);
    procedure StopLfsLocks;
    function LockOf(const APath: string): integer;
    function ShownLockPath: string;
    procedure LockNote;
    procedure UpdateLockItems;
    procedure MenuLfsLockClick(Sender: TObject);
    procedure MenuLfsUnlockClick(Sender: TObject);
    procedure UnlockAsk(const APath: string);
    procedure LfsLockJobDone(AJob: TGittanRemoteJob);
    procedure MenuLfsLocksClick(Sender: TObject);
    procedure ShowLfsLocks(const AScreenRect: TRect);
    procedure LfsLocksPopupPick(Sender: TObject; AIndex: integer);
    procedure LfsLocksContext(Sender: TObject; AIndex: integer; const AScreenPos: TPoint);
    procedure LfsLocksMenuClick(Sender: TObject);
    procedure BlobActions;
    function LockedCommitAsk(APaths: TStrings; AAmend: boolean): boolean;
    procedure BlobLockAction;
    procedure LfsGetClick(Sender: TObject);
    procedure LfsInstallClick(Sender: TObject);
    procedure LfsPullClick(Sender: TObject);
    procedure AutoFetchTimerTimer(Sender: TObject);
    procedure StartAutoFetch(AForce: boolean);
    procedure AutoFetchDone(Sender: TObject);
    procedure RunPendingRemote;
    procedure RunPendingSubmodules(Data: PtrInt);
    function CheckoutId: string;
    function CheckoutName: string;
    procedure ShowBinaryFile(const AFileName: string);
    function SidesShown: boolean;
    function ShowsChangedFile: boolean;
    procedure ShowTranslation(const AText, AOld: string; ACompare: boolean);
    procedure ShowTranslationChanges(const APath: string);
    procedure ShowTranslationFile(const AFileName: string);
    procedure MenuTranslationsClick(Sender: TObject);
    procedure ShowRepoDiff;
    procedure MenuPrevChangeClick(Sender: TObject);
    procedure MenuNextChangeClick(Sender: TObject);
    function AutoLexer: TecSyntAnalyzer;
    function ShownLexer: TecSyntAnalyzer;
    procedure SetLexer(ALexer: TecSyntAnalyzer);
    procedure SetEditorLexer(AEd: TATSynEdit; ALexer: TecSyntAnalyzer);
    procedure ShowText(AEd: TATSynEdit; const AText: string; ALexer: TecSyntAnalyzer);
    procedure MarkLine(AEd: TATSynEdit; ALine: integer; AChange: char);
    procedure MarkRow(AEd: TATSynEdit; ARow, AKind: integer);
    procedure MarkWords(AEd: TATSynEdit; ARow: integer; const ASpans: TGittanSpans;
      AChange: char; AOffset: integer);
    function WordColor(ATag: integer): TColor;
    function HistoryColor(AIndex: integer; ATone: THistoryTone): TColor;
    procedure MarkHeader(AEd: TATSynEdit; ARow: integer);
    procedure RecolorWords(AEd: TATSynEdit);
    procedure SetLineStatesBand(AEd: TATSynEdit; AVisible: boolean);
    procedure SetRowNumbers(AEd: TATSynEdit; const ANumbers, AKinds: TIntegerDynArray);
    function LineNumberColor(AKind: integer): TColor;
    procedure ResetLineNumbers(AEd: TATSynEdit);
    procedure UpdateNumberWidth(AEd: TATSynEdit);
    function ChangeBlocks: TIntegerDynArray;
    procedure UpdateChangeNav;
    procedure GoToChange(ANext: boolean);
    procedure ShowChangeAt(ARow: integer);
    procedure GoToFirstChange;
    function ShowChanges(const APath: string): boolean;
    procedure FillFileTree(const AStats: TGittanFileStats);
    function CompareTreeNodes(Node1, Node2: TTreeNode): integer;
    { umain.diffview.inc }
    procedure BuildChangeView;
    procedure FillChangeEditor(AEd: TATSynEdit; const ARows: TGittanRows;
      AOldSide: boolean; const AOldNum, ANewNum: TIntegerDynArray;
      ALexer: TecSyntAnalyzer);
    function VisibleRow(ARow: integer): integer;
    function RowOfLine(ALine, AFallback: integer): integer;
    function GapRowText(ACount: integer; const AHeading: string): string;
    procedure SetGapRowTexts(AEd: TATSynEdit; const ARows: TGittanRows);
    procedure GapTextsAsync(Data: PtrInt);
    function GapHeading(AGapTo: integer): string;
    function GapRowLayout(AEd: TATSynEdit; C: TCanvas; ARow, ATop: integer;
      out ALayout: TGapRowLayout): boolean;
    function GapPartAt(AEd: TATSynEdit; X, Y: integer; out ARow: integer): integer;
    function GapPartHint(ARow, APart: integer): string;
    procedure SetHotGap(AEd: TATSynEdit; ARow, APart: integer);
    procedure EditDrawLine(Sender: TObject; C: TCanvas; ALineIndex, AX, AY: integer;
      const AStr: atString; const ACharSize: TATEditorCharSize;
      constref AExtent: TATIntFixedArray);
    function RowMarkers(const ARows: TGittanRows; AOldSide: boolean): string;
    function RowTexts(AEd: TATSynEdit): TStringList;
    procedure UpdateSymbolHeadings;
    procedure UpdateSymbolCrumb;
    procedure ExpandGap(AFrom, ATo: integer);

    procedure EditMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState;
      X, Y: integer);
    procedure EditorScroll(Sender: TObject);
    procedure SyncOldSide;
    procedure SyncOldSideAsync(Data: PtrInt);
    procedure EditorPanelResize(Sender: TObject);
    procedure SideSplitterMoved(Sender: TObject);
    function SidesWidth: integer;
    procedure ApplyLayout;
    procedure ApplyWrap;
    procedure RebuildIfChanges;
    function CaretDiffLine: integer;
    { umain.blame.inc }
    procedure MenuBlameClick(Sender: TObject);
    procedure StartBlame;
    function ShownIsNewFile: boolean;
    function NewFileUncommitted: boolean;
    procedure NoteNewFile;
    procedure AbandonBlameJob;
    procedure FreeBlameJobsAsync(Data: PtrInt);
    procedure CacheBlame(const ARef, APath: string; ABlame: TGittanBlame);
    procedure BlameJobDone(Sender: TObject);
    procedure ClearBlameCache;
    procedure AbandonBlameJobs;
    procedure StopBlame;
    procedure ApplyBlame;
    procedure SetBlameBand(AEd: TATSynEdit);
    function BlameOfRow(AEd: TATSynEdit; ARow: integer; out ABlame: TGittanBlame): integer;
    function CommitOfRow(AEd: TATSynEdit; ARow: integer; out AInfo: TGittanBlameCommit;
      out AKey: integer; out ASource: TObject): boolean;
    function BlameHintText(const ACommit: TGittanBlameCommit): string;
    function BlameHintAt(AEd: TATSynEdit; X, Y: integer): string;
    procedure DrawBlame(AEd: TATSynEdit; C: TCanvas);
    procedure EditClickGutter(Sender: TObject; ABand, ALine: integer; var AHandled: boolean);
    procedure ShowBlameCommit(const AHash: string);
    { umain.discard.inc }
    function CanDiscard: boolean;
    function LineAtRow(ARow: integer): integer;
    function BlockAtRow(ARow: integer): integer;
    function DiscardAt(AEd: TATSynEdit; X, Y: integer; out ARow: integer;
      out AKeep: integer): integer;
    procedure SetDiscardBand(AEd: TATSynEdit);
    procedure DrawDiscard(AEd: TATSynEdit; C: TCanvas);
    procedure SetHotDiscard(AEd: TATSynEdit; ABlock, AKeep, ARow: integer);
    procedure KeepBlockAt(ABlock: integer);
    procedure UnkeepAt(AKeep: integer);
    procedure UnkeepFile;
    procedure RebuildKeeps;
    procedure SetChangeActions;
    procedure PillTimerTimer(Sender: TObject);
    function PillRow: integer;
    procedure ShowDiscardPills;
    procedure SetFramedBlock(ABlock: integer);
    procedure DrawBlockFrame(AEd: TATSynEdit; C: TCanvas);
    procedure PillsScrolled;
    function MouseOnDiscardPills: boolean;
    function MouseOnDiscardRows: boolean;
    procedure DiscardPillsPick(Sender: TObject; AIndex: integer);
    procedure DiscardPillsLeave(Sender: TObject);
    procedure DiscardThis(const ABlock: TGittanDiscard);
    { umain.leaveout.inc }
    function CanLeaveOut: boolean;
    function StatIndexOf(const APath: string): integer;
    function ShownFileChosen: boolean;
    procedure ApplyLeftOut;
    function LineLeftOut(ALine: integer): boolean;
    function BlockLeftOut(ABlock: integer): boolean;
    function LeaveOutCaption(ABlock: integer): string;
    function LeaveOutHint(ABlock: integer): string;
    procedure ToggleLeaveOutAt(ABlock: integer);
    function SelectedPairs(out APairs: TGittanKeepArray; out AIncluding: boolean): boolean;
    procedure ToggleLeaveOutSelection;
    procedure MenuBlockLinesClick(Sender: TObject);
    procedure LeaveOutBlockAt(ABlock: integer);
    procedure IncludeBlockAt(ABlock: integer);
    procedure IncludeFile;
    procedure IncludeKept(const APairs: TGittanKeepArray);
    procedure LeftOutChanged;
    procedure DropLeftOut(const APath: string);
    function CommitParts(APaths: TStrings; out AParts: TGittanCommitParts;
      out AError: string; AOthers: boolean = False; AHeld: TStrings = nil;
      AStale: PString = nil): boolean;
    procedure MenuLeaveOutClick(Sender: TObject);
    procedure UpdateLeaveOutItem;
    { umain.absorb.inc }
    function CanAbsorb: boolean;
    function AbsorbPlanFor(APaths: TStrings): TGittanAbsorbPlan;
    function AbsorbPushedNote(APlan: TGittanAbsorbPlan): string;
    procedure AbsorbBlockAt(ABlock: integer);
    procedure MenuAbsorbClick(Sender: TObject);
    procedure MenuAbsorbChangeClick(Sender: TObject);
    procedure RunAbsorb(APlan: TGittanAbsorbPlan; const AChosen: TBooleanDynArray);
    procedure UpdateAbsorbItems;
    procedure DiscardBlockAt(ABlock: integer);
    procedure UpdateDiscardItems;
    procedure NoteDiscard(const ABlock: TGittanDiscard);
    procedure FileMenuClick(Sender: TObject);
    procedure RepoMenuOpen(Sender: TObject);
    procedure CommitMenuOpen(Sender: TObject);
    procedure ChangesMenuOpen(Sender: TObject);
    procedure MenuDiscardClick(Sender: TObject);
    procedure MenuUndoDiscardClick(Sender: TObject);
    function DiscardBackText(const ABlock: TGittanDiscard): string;
    function DiscardBaseName: string;
    { umain.reviews.inc }
    procedure MenuReviewCommentsClick(Sender: TObject);
    function ReviewTarget(out ANumber: integer; out ARepoPath: string): boolean;
    function ReviewExact: boolean;
    procedure ClearReviews;
    procedure StartReviewJob(AForce: boolean);
    procedure AbandonReviewJob;
    procedure ReviewJobDone(Sender: TObject);
    procedure PlaceThreads;
    function PullThreadsShown: boolean;
    procedure CollectShownThreads;
    function ThreadAuthor(AThread, AComment: integer): string;
    function AgentColor: TColor;
    function ThreadId(AThread: integer): string;
    function ThreadOpen(AThread: integer): boolean;
    procedure ReviewFont(C: TCanvas; AKind: integer);
    function ReviewLineHeight(AKind: integer): integer;
    function ReviewAvatarSize: integer;
    function ReviewRowIndent(AObject: TObject): integer;
    function DetailsKey(AThread, AComment, ADetail: integer): string;
    function ReviewSegments(const ABody: string): TStrings;
    function ReviewInkOptions: THTMLOptions;
    function ReviewRowHeight(ALines: TStrings; I, AInner: integer): integer;
    procedure ReviewLayout(AThread, AInner: integer; ALines: TStrings);
    function ReviewCardHeight(AThread, AWidth: integer): integer;
    function ReviewGapWidth(AEd: TATSynEdit): integer;
    procedure ApplyReviewGaps;
    procedure ReviewRelayoutAsync(Data: PtrInt);
    procedure RevealTopGapAsync(Data: PtrInt);
    procedure MatchScrollPixels(ASrc, ADst: TATSynEdit);
    procedure EditDrawGap(Sender: TObject; C: TCanvas; const ARect: TRect;
      AGap: TATGapItem);
    procedure EditClickGap(Sender: TObject; AGapItem: TATGapItem; APos: TPoint);
    procedure ToggleThreadNow;
    procedure OpenGapLinkAsync(Data: PtrInt);
    function ReviewHint(ANumber: integer): string;
    procedure FileThreads(const APath: string; out AOpen, AAll: integer);
    function FileThreadsHint(const APath: string): string;
    procedure FileTreeAdvancedCustomDrawItem(Sender: TCustomTreeView;
      Node: TTreeNode; State: TCustomDrawState; Stage: TCustomDrawStage;
      var PaintImages, DefaultDraw: boolean);
    procedure FileTreeAdvancedCustomDraw(Sender: TCustomTreeView;
      const ARect: TRect; Stage: TCustomDrawStage; var DefaultDraw: boolean);
    { umain.history.inc }
    procedure MenuHistoryClick(Sender: TObject);
    procedure MenuGoFileHistoryClick(Sender: TObject);
    function ChunkRows(out AFrom, ATo: integer; out AName: string): boolean;
    function EnclosingRange(AAdapter: TATAdapterEControl; ARow: integer;
      out AFrom, ATo: integer; out AName: string): boolean;
    function ChunkLines(AFromRow, AToRow: integer; out AFrom, ATo: integer): boolean;
    function HistoryRef: string;
    procedure StartHistory;
    procedure AbandonHistoryJob;
    procedure HistoryJobDone(Sender: TObject);
    procedure AddUncommittedHistory;
    procedure ShowHistory;
    procedure BuildHistoryView;
    procedure MarkHistoryWords(AEd: TATSynEdit; ARow: integer;
      const ASpans: TGittanSpans; ACommit: integer);
    procedure MarkSwatch(AEd: TATSynEdit; ARow, ACommit: integer);
    procedure SetInitialBand(AEd: TATSynEdit);
    procedure DrawInitials(AEd: TATSynEdit; C: TCanvas);
    procedure HistoryCounts(AIndex: integer; out AAdded, ADeleted: integer);
    function HistoryHeaderText(AIndex: integer): string;
    procedure HistoryClick(ARow: integer);
    procedure ShowHistoryCommit(AIndex: integer);
    { umain.timelapse.inc }
    procedure MenuTimelapseClick(Sender: TObject);
    procedure AbandonTimelapseJob;
    procedure TimelapseJobDone(Sender: TObject);
    procedure EndTimelapse;
    procedure ShowTimelapseVersion(ACommit: integer; ALeaving: boolean);
    procedure FillTimelapseVersion(ACommit: integer; ALeaving: boolean);
    function TimelapseTakesAway(ACommit: integer): boolean;
    function TimelapseStepTime: integer;
    procedure SetTimelapsePlaying(APlaying: boolean);
    procedure TimelapseTimerTimer(Sender: TObject);
    procedure TimelapsePlay(Sender: TObject);
    procedure TimelapseSeek(Sender: TObject);
    procedure TimelapseStep(ADelta: integer);
    function TimelapseDotColor(AIndex: integer): TColor;
    function TimelapseKey(Key: word; Shift: TShiftState): boolean;
    function HistoryEscape(Key: word; Shift: TShiftState): boolean;
    { umain.actions.inc }
    procedure ApplySettings;
    procedure RebuildRecentMenu;
    procedure RecentChanged;
    procedure MenuRecentClick(Sender: TObject);
    procedure MenuClearRecentClick(Sender: TObject);
    procedure MenuFindClick(Sender: TObject);
    procedure MenuFindNextClick(Sender: TObject);
    procedure MenuFindPrevClick(Sender: TObject);
    procedure FindBarSearch(Sender: TObject; const AText: string; ANext, AFromStart: boolean);
    procedure FindBarClose(Sender: TObject);
    procedure FindText(const AText: string; ANext, AFromStart: boolean);
    procedure MenuZoomInClick(Sender: TObject);
    procedure MenuZoomOutClick(Sender: TObject);
    procedure MenuZoomResetClick(Sender: TObject);
    procedure MenuFontClick(Sender: TObject);
    procedure MenuMenuBarClick(Sender: TObject);
    procedure OpenSettings(APage: TSettingsPage);
    procedure PreviewSettings(AFont: TFont; ATheme, ATabSize: integer);
    procedure ApplyEditorFont(AFont: TFont);
    procedure EditorMetricsChanged;
    {** The zoom in the status bar, while it is not 100 %. }
    procedure ShowZoomStatus;
    function EditZoom: integer;
    function ListZooms: boolean;
    function ListZoom: integer;
    procedure SetListZoom(APercent: integer);
    procedure ShowZoomBox(const AAnchor: TRect);
    procedure ZoomBoxChange(Sender: TObject; APercent: integer);
    procedure ApplyTabSize(ASize: integer);
    function FindForge: boolean;
    procedure ReFindForge;
    procedure ForgetForgeAnswers;
    function ForgeName: string;
    procedure UpdateForgeItems;
    procedure FindAI;
    {** Whether the AI features are on and the agent can be asked
      (TGittanAI.Available). }
    function AIAvailable: boolean;
    {** The agent's name for the hints and messages (TGittanAI.Title). }
    function AgentName: string;
    {** Shows AI in the Commit header and Commit > Write Commit Message
      when AIAvailable, enabled as the commit section allows; from
      UpdateCommitState. }
    procedure UpdateMessageAction;
    procedure MessageActionClick(Sender: TObject);
    procedure StartMessageJob;
    procedure MessageJobDone(Sender: TObject);
    {** Stops a message being written: the agent is ended and its answer
      thrown away. }
    procedure AbandonMessageJob;
    {** What the change view compares, for the AI review's findings: the
      repository, the base and whether the whole tree is compared. }
    function AIReviewKey: string;
    procedure UpdateAIReviewItems;
    procedure MenuAIReviewClick(Sender: TObject);
    procedure MenuAIClearClick(Sender: TObject);
    procedure StartAIReview;
    procedure AIReviewDone(Sender: TObject);
    procedure AbandonAIReview;
    {** Shows the sparkle in the Search view's field while AIAvailable,
      lit while the agent looks, and AI > Ask Which Files... }
    procedure UpdateFindAction;
    procedure SearchAskAgent(Sender: TObject);
    procedure MenuAskFilesClick(Sender: TObject);
    procedure StartFindJob(const AQuestion: string);
    procedure FindJobDone(Sender: TObject);
    procedure AbandonFindJob;
    procedure ShowAnswers;
    procedure ShowAnswersAsync(Data: PtrInt);
    {** Asks the agent to resolve conflict AIndex of the shown file; its
      lines are written over the conflict when they come
      (WriteConflictBlock). }
    procedure StartConflictJob(AIndex: integer);
    procedure ConflictJobDone(Sender: TObject);
    function EditingRepoPath(const ARelPath: string): boolean;
    procedure AbandonConflictJob;
    {** AI > Split into Commits... while AIAvailable, enabled with
      something to commit or a plan held, and Commit > Compose
      Commits..., enabled while CanCompose; from UpdateMessageAction. }
    procedure UpdateSplitItem;
    procedure MenuSplitClick(Sender: TObject);
    procedure StartSplitJob;
    procedure SplitJobDone(Sender: TObject);
    procedure AbandonSplitJob;
    {** Whether commits can be composed: the tree's boxes choose, nothing
      is in progress or running, and Amend is off. }
    function CanCompose: boolean;
    {** The changes a plan is made of: every changed file but the
      conflicts, a modified text file as its blocks. }
    function ComposeKey(const AStat: TGittanFileStat; ADiff: boolean): string;
    procedure CarryComposeMemos(const AId, AParent: string);
    function ComposeBranch: string;
    function ComposeHead: string;
    function OfferCommitRemote(const AId, ASubject: string): boolean;
    function ComposeAsSeen(APaths: TStrings): boolean;
    function ComposeKindsOf(APaths: TStringList; AStatus: TStrings): TStringArray;
    function ComposeSourcesOf(APaths: TStringList; ASources: TStrings): TStringArray;
    function ComposeAllSources: TStringArray;
    function ComposeLiveSources(APaths: TStringList): TStringArray;
    function ComposeReviewedSources(APaths: TStringList): TStringArray;
    function SameSources(const A, B: TStringArray): string;
    function ShownRenamed(AIndex: integer): boolean;
    function KindsLive(const AChanges: TGittanChanges): boolean;
    procedure SaveComposeChoice;
    procedure SaveShownChoice;
    function ShownHeld(APaths: TStrings; out AStale: string): TStringList;
    procedure ShownTouched(const APath: string);
    procedure DropShown(const APath: string);
    function ComposeChanges(AFresh: TStrings = nil): TGittanChanges;
    function ComposeStamp(const APath: string; out AOk: boolean): string;
    function WholeStamp(const APath: string; AKinds: TStringList): string;
    function StatKinds: TStringList;
    function WholeStampChanged(const AShown: TGittanChanges; const AStamps: TStringArray;
      const AChanges: TGittanChanges): string;
    function TakeWholeStamps: TComposeWholeStamps;
    procedure KeepAskedStamps(var AStamps: TComposeWholeStamps);
    function PlanStampsOf(const AChanges: TGittanChanges): TStringArray;
    procedure MenuComposeClick(Sender: TObject);
    {** The plan in the dialog (gittan.composedlg), brought in step with
      the changes first, a plan of one commit when there is none; then
      what the dialog was closed with. }
    procedure ShowPlan;
    {** Includes the changes of the plan's commit AIndex alone, the
      blocks of its files that other commits take left out, and puts
      its message in the field, which gets the focus with AFocus. }
    procedure ApplyPlannedCommit(AIndex: integer; AFocus: boolean = True);
    {** Commit All: commits the plan's first commit; CommitJobDone asks
      for the next. }
    procedure ComposeNext;
    procedure ComposeOptionsBack;
    procedure OfferPullSubmodules;
    procedure DropPendingRemote;
    function SubmodulesDoneText(AJob: TGittanRemoteJob; out AAll: boolean): string;
    function CompositionKey: string;
    procedure KeepComposeShown;
    procedure ComposeNextAsync(Data: PtrInt);
    procedure ComposeEnd(const ANote: string);
    {** A click on a finding's Fix (FShown[AThread]): has the agent fix
      it, or stops it while it does. }
    procedure FixFindingClick(AThread: integer);
    procedure FixJobDone(Sender: TObject);
    procedure AbandonFixJob;
    {** The link at the right end of the first row of FShown[AThread]'s
      card, '' for none (see umain.reviews.inc). }
    function CardLink(AThread: integer): string;
    {** Has the agent explain how the lines of rows AFromRow to AToRow
      of the change view came to be, as a card under the last; stops it
      while it explains. }
    procedure StartWhyJob(AFromRow, AToRow: integer);
    procedure WhyJobDone(Sender: TObject);
    procedure AbandonWhyJob;
    procedure MenuWhyClick(Sender: TObject);
    procedure MenuWhyEditClick(Sender: TObject);
    {** Shows the AI notice busy under ATitle, with Stop as its button
      when AStop is given: a click on it calls AStop. }
    procedure ShowAIBusy(const ATitle: string; AStop: TNotifyEvent = nil);
    {** Shows AMarkdown, an agent's answer, in the AI notice under
      ATitle, with Copy as its button, which copies APlain when given
      (the answer before LinkCommits). }
    procedure ShowAIAnswer(const ATitle, AMarkdown: string; const APlain: string = '');
    procedure AINoticeButton(Sender: TObject; AIndex: integer);
    procedure AINoticeLink(Sender: TObject; const AURL: string);
    {** Has the agent summarize what the change view compares, the
      answer shown with ShowAIAnswer; stops it while it summarizes. }
    procedure StartSummaryJob;
    procedure SummaryJobDone(Sender: TObject);
    procedure AbandonSummaryJob;
    procedure MenuSummarizeClick(Sender: TObject);
    procedure MenuWrapClick(Sender: TObject);
    procedure MenuFoldClick(Sender: TObject);
    procedure ViewMenuClick(Sender: TObject);
    function FoldingShown: boolean;
    procedure SetFoldBand(AEd: TATSynEdit; AVisible: boolean);
    function FoldAction: TATEditorActionIfFolded;
    function FileLineOfRow(ARow: integer): integer;
    function RepoBusy: boolean;
    function RepoReady: boolean;
    function MovedWhileAsked(const AHead, ABranch, AMessage: string): boolean;
    function FoldPath: string;
    procedure KeepFolds;
    procedure RestoreFolds;
    procedure MenuOnlyChangesClick(Sender: TObject);
    procedure MenuContextLinesClick(Sender: TObject);
    procedure MenuSyntaxThemeClick(Sender: TObject);
    procedure SetSyntaxTheme(ATheme: integer);
    procedure MenuSideBySideClick(Sender: TObject);
    procedure MenuImageModeClick(Sender: TObject);
    procedure ImageModeChange(Sender: TObject);
    procedure MenuMarkdownPreviewClick(Sender: TObject);
    function MarkdownPreviewPath: string;
    procedure UpdateMarkdownPreview;
    procedure HideMarkdownPreview;
    procedure UpdateHomeReadme;
    function WebScope(const APath: string): string;
    procedure BeforeWebPage(APage: TGittanMarkdownPreview; const APath: string);
    procedure AfterWebPage(APage: TGittanMarkdownPreview; const APath: string);
    procedure AnswerWeb(AScope: string; AAnswer: TGittanWebAnswer);
    procedure WebAnswered(const AScope: string);
    procedure WebAllowClick(Sender: TObject);
    procedure WebDenyClick(Sender: TObject);
    procedure MenuWebContentClick(Sender: TObject);
    procedure UpdateWebItem;
    procedure LayoutHome;
    procedure SummaryResize(Sender: TObject);
    function PreviewTogglePath: string;
    procedure UpdatePreviewToggle;
    procedure HeaderToggle(Sender: TObject);
    procedure HeaderMenu(Sender: TObject; const AScreenRect: TRect);
    procedure HeaderLexer(Sender: TObject; const AScreenRect: TRect);
    procedure SyntaxPopupPick(Sender: TObject; AIndex: integer);
    procedure ViewPopupPick(Sender: TObject; AIndex: integer);
    procedure MdSplitterMoved(Sender: TObject);
    procedure MdTimerTimer(Sender: TObject);
    procedure EditChange(Sender: TObject);
    procedure MdPreviewOpenFile(Sender: TObject; const AFileName: string);
    procedure MenuIgnoreSpaceClick(Sender: TObject);
    procedure MenuNextFileClick(Sender: TObject);
    procedure MenuPrevFileClick(Sender: TObject);
    function StepFile(ANext: boolean): boolean;
    function WordAt(AEd: TATSynEdit; APos: TPoint; out AStart, AEnd: integer): string;
    function CodeTree(AAdapter: TATAdapterEControl; AEd: TATSynEdit): TGittanSymbols;
    function CodeRanges(AAdapter: TATAdapterEControl; AEd: TATSynEdit): TGittanCodeRanges;
    function ShownSymbolChanges(out ANew, AOld: TGittanSideText): TGittanSymbolChanges;
    procedure MenuChangedSymbolsClick(Sender: TObject);
    procedure MenuCallersClick(Sender: TObject);
    function FileSymbols(const ARelPath: string): TGittanSymbols;
    function IndexFileName: string;
    procedure SaveIndex;
    procedure StartIndexing;
    procedure StopIndexing;
    procedure IndexNext;
    procedure IndexNextAsync(Data: PtrInt);
    procedure IndexParseDone(Sender: TObject; ATime: integer);
    procedure IndexTimerTimer(Sender: TObject);
    function ShownRelPath: string;
    function TreeFilePaths: TStringList;
    function FindInRepo(const AWord: string; out APath: string;
      out ASymbol: TGittanSymbol): boolean;
    procedure ShowRepoFile(const ARelPath: string);
    function FindDefinition(AAdapter: TATAdapterEControl; AEd: TATSynEdit;
      const AWord: string; ASkipRow: integer): TPoint;
    function ParseScratch(const AFileName: string; ALexer: TecSyntAnalyzer): TATAdapterEControl;
    procedure JumpToDefinition(AEd: TATSynEdit; APos: TPoint; const AWord: string);
    procedure GoToDefinition(AEd: TATSynEdit);
    procedure MenuGoToDefinitionClick(Sender: TObject);
    procedure MenuGoToSymbolClick(Sender: TObject);
    procedure MenuGoToRepoSymbolClick(Sender: TObject);
    procedure SymbolBarPick(Sender: TObject; AIndex: integer);
    procedure SymbolBarClose(Sender: TObject);
    procedure TopRowVisibleChange(Sender: TObject);
    procedure EditMouseMove(Sender: TObject; Shift: TShiftState; X, Y: integer);
    procedure EditMouseLeave(Sender: TObject);
    procedure HoverLookup(Ed: TATSynEdit; const Word: string);
    procedure HoverTimerTimer(Sender: TObject);
    procedure ClearHover;
    function RowLabel(AEd: TATSynEdit; ARow: integer): string;
    procedure AdapterParseBegin(Sender: TObject);
    procedure AdapterParseDone(Sender: TObject; ATime: integer);
    function NeighbourFile(ANext: boolean): TTreeNode;
    procedure EditMouseWheel(Sender: TObject; Shift: TShiftState;
      WheelDelta: integer; MousePos: TPoint; var Handled: boolean);
    procedure SetOverscroll(AValue: integer);
    procedure ShowFileEnd;
    procedure OverscrollTimerTimer(Sender: TObject);
    procedure EditDrawEditor(Sender: TObject; C: TCanvas; const ARect: TRect);
    procedure BuildPopups;
    { The extensions (umain.ext.inc). }
    function ExtContextJson(AItem: TMenuItem): string;
    procedure ExtCommandClick(Sender: TObject);
    function ExtFire(const AEvent: string; AJson: TJSONObject): boolean;
    { Whether an extension listens to AEvent: asked before a payload that
      costs is built (a snapshot's JSON, a git run), since the arguments
      of ExtFire are built before it can tell. }
    function ExtListens(const AEvent: string): boolean;
    procedure ExtEmit(const AEvent: string; AJson: TJSONObject);
    procedure MenuExtReloadClick(Sender: TObject);
    procedure MenuExtFolderClick(Sender: TObject);
    procedure MenuExtSettingsClick(Sender: TObject);
    procedure RebuildExtMenuAsync(Data: PtrInt);
    procedure QueueExtCards;
    procedure ExtCardsAsync(Data: PtrInt);
    procedure ExtReloadForSettings(out AInfos: TGittanExtInfos;
      out ADefs: TGittanExtSettingDefs; AValues: TStrings);
    procedure FilePopupPopup(Sender: TObject);
    procedure SummaryContextFile(Sender: TObject; const APath: string;
      const AScreenPos: TPoint);
    procedure SummaryBranchClick(Sender: TObject; const AScreenRect: TRect);
    procedure SummaryTotalsClick(Sender: TObject; const AScreenRect: TRect);
    procedure CompositionPopupPick(Sender: TObject; AIndex: integer);
    procedure SummaryOpenUrl(Sender: TObject; const AUrl: string);
    function RepoFileExists(const APath: string): boolean;
    procedure OpenCommentLink(const AUrl: string);
    procedure ShowFileLine(const APath: string; ALine: integer);
    procedure SummarySelectCommit(Sender: TObject; const AHash: string);
    procedure BranchPopupPick(Sender: TObject; AIndex: integer);
    procedure ShowCommitGraph(const AFilter: string = ''; const AKeep: string = '');
    function LoadGraphCommits(ALimit: integer; out ACommits: TGittanGraphCommits): boolean;
    procedure GraphMore(Sender: TObject);
    procedure GraphReload(Sender: TObject);
    procedure GraphBranchFilterClear(Sender: TObject);
    function GraphBranchFilterText: string;
    procedure SetGraphBranchFilter(const AHidden: TStringArray; const AOnly: string);
    procedure GraphPathCommits(Sender: TObject; const APath: string; AHashes: TStrings);
    procedure GraphChangeCommits(Sender: TObject; const AChanges: TStringArray);
    procedure ChangeJobDone(Sender: TObject);
    procedure AbandonChangeJob;
    procedure VerifyGraphSignatures;
    procedure SignJobProgress(Sender: TObject);
    procedure SignJobDone(Sender: TObject);
    procedure AbandonSignJob;
    function CommitSignatureOf(const AHash: string): TGittanSignature;
    function TrustHost(out AOwner, ARepo: string): string;
    procedure TrustForgeKeys(const AHash: string);
    procedure TrustJobDone(Sender: TObject);
    procedure SummaryTrustClick(Sender: TObject);
    procedure MenuCommitGraphClick(Sender: TObject);
    procedure GraphPick(Sender: TObject; const AHash: string);
    procedure GraphPickChanges(Sender: TObject);
    procedure SetGraphPending;
    function MenuListAnchor: TRect;
    function CommitStepHash(AOlder: boolean): string;
    procedure GoToCommitStep(AOlder: boolean);
    procedure UpdateCommitSteps;
    procedure SummaryCommitStep(Sender: TObject; AOlder: boolean);
    procedure MenuOlderCommitClick(Sender: TObject);
    procedure MenuNewerCommitClick(Sender: TObject);
    procedure PullChipClick(const AScreenRect: TRect);
    procedure PullPopupPick(Sender: TObject; AIndex: integer);
    procedure StartPullFetch(const APull: TGittanPullRequest; const AReviewed: string;
      ABaseMoved: boolean = False);
    procedure PullFetchDone(AJob: TGittanRemoteJob);
    procedure SwitchBranch(const ABranch: string; ADetach: boolean = False;
      const ATrack: string = '');
    function ContextFullPath: string;
    procedure MenuCopyPathClick(Sender: TObject);
    procedure MenuCopyRelativePathClick(Sender: TObject);
    procedure MenuRevealClick(Sender: TObject);
    procedure MenuOpenInEditorClick(Sender: TObject);
    procedure EditPopupPopup(Sender: TObject);
    procedure MenuEditCopyClick(Sender: TObject);
    procedure MenuEditSelectAllClick(Sender: TObject);
    procedure MenuOpenOnForgeClick(Sender: TObject);
    procedure MenuCopyForgeUrlClick(Sender: TObject);
    procedure MenuOpenLineOnForgeClick(Sender: TObject);
    procedure MenuCopyLineForgeUrlClick(Sender: TObject);
    procedure MenuOpenCommitOnForgeClick(Sender: TObject);
    procedure MenuOpenIssueOnForgeClick(Sender: TObject);
    procedure MenuShowCommitClick(Sender: TObject);
    procedure PopupCaret(AKeepSelection: boolean);
    procedure MenuEditDefClick(Sender: TObject);
    procedure MenuEditHistoryClick(Sender: TObject);
    procedure MenuBlockKeepClick(Sender: TObject);
    procedure MenuBlockLeaveOutClick(Sender: TObject);
    procedure MenuBlockDiscardClick(Sender: TObject);
    procedure MenuCopyHashClick(Sender: TObject);
    function ForgeUrl(const ATarget: TGittanWebTarget; out AUrl: string): boolean;
    procedure OpenOnForge(const ATarget: TGittanWebTarget);
    {** Runs the pull request job. AForce asks again for the same
      repository and branch; AKeep keeps the data shown meanwhile, for a
      poll, where clearing it would blink the chip and the menu. }
    procedure StartPullJob(AForce: boolean; AKeep: boolean = False);
    procedure PullTimerTimer(Sender: TObject);
    procedure SetupTreeFilter;
    procedure SetupTitleBar;
    procedure ColorSidebar;
    procedure UpdateIndexBand;
    procedure UpdateIndexProgress;
    procedure SetupRepoFiles;
    procedure ColorRepoHeader;
    procedure FillRepoFiles;
    procedure LayoutRepoFiles;
    procedure FitCommitPanel;
    function CommitMemoWanted: integer;
    procedure RepoHeaderToggle(Sender: TObject);
    procedure FileTreeFolded(Sender: TObject; Node: TTreeNode);
    procedure TreePanelResize(Sender: TObject);
    procedure RepoTreeSelectionChanged(Sender: TObject);
    procedure SetupSubmodules;
    procedure SetupCommit;
    procedure FocusTreeAsync(Data: PtrInt);
    procedure CommitHeaderCheck(Sender: TObject);
    procedure SetAllChosen(AValue: boolean);
    procedure MenuTickAllClick(Sender: TObject);
    procedure MenuUntickAllClick(Sender: TObject);
    procedure UpdateSubjectCount;
    procedure CommitPushClick(Sender: TObject);
    procedure CommitPullClick(Sender: TObject);
    procedure OfferRemote(const ATitle, ADetail, AAction: string; AHandler: TNotifyEvent);
    function OfferHeld: boolean;
    procedure ColorCommit;
    procedure CommitHeaderToggle(Sender: TObject);
    procedure ShowCommitBox;
    function CommitChoosing: boolean;
    function CommitChosen(AIndex: integer): boolean;
    function CommitChosenByDefault(AIndex: integer): boolean;
    procedure SetCommitChosen(AIndex: integer; AValue: boolean);
    function CommitStatOf(ANode: TTreeNode): integer;
    procedure ApplyCommitChecks;
    procedure FlipCommitNode(ANode: TTreeNode);
    procedure FileTreeStateClick(Sender: TObject; Node: TTreeNode);
    procedure FileTreeKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    procedure ChosenCommitPaths(AList: TStrings);
    procedure UpdateCommitState;
    procedure CommitMemoChange(Sender: TObject);
    procedure CommitMemoKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    procedure CommitAmendClick(Sender: TObject);
    procedure CommitOptionsClick(Sender: TObject);
    procedure SignOffItemClick(Sender: TObject);
    procedure CoAuthorsItemClick(Sender: TObject);
    procedure SkipHooksItemClick(Sender: TObject);
    procedure UpdateCommitOptions;
    function MessageBlank: boolean;
    procedure UpdateOptionItems;
    procedure CommitButtonClick(Sender: TObject);
    procedure MenuCommitClick(Sender: TObject);
    {** Asks for the name and e-mail to commit under, the global ones
      or the repository's own; False when cancelled or git failed. }
    function EditIdentity: boolean;
    function EnsureIdentity: boolean;
    procedure IdentityClick(Sender: TObject);
    procedure CommitHeaderEnter(Sender: TObject);
    {** Who a commit is made as, read from git now: "Name <e-mail>" with
      whether it is the repository's own and what it signs with, or
      that git has neither. }
    function CommitterLine: string;
    {** The identity dialog from the Compose Commits dialog; gives
      CommitterLine afterwards. }
    function ComposeWho: string;
    function ComposePlan(ADone: TGittanComposePlanned): boolean;
    procedure ComposeStopPlan;
    procedure StartCommit;
    {** Commits the ticked files as a fixup of ACommit ("fixup! " and
      its subject, what git commit --fixup writes), which the
      interactive rebase folds into it (AutosquashSteps). }
    procedure StartFixupCommit(const ACommit: TGittanGraphCommit);
    procedure FixupFoldClick(Sender: TObject);
    {** The notice with a failed commit's reason (a hook's output, in
      its colors), Commit Again and Copy Output. }
    procedure ShowCommitFailure(const AError: string; APlanned: boolean);
    procedure CommitJobDone(Sender: TObject);
    procedure StopCommitJob(AWait: boolean);
    procedure DroppedCommitDone(Sender: TObject);
    procedure ForgetCommitted(AJob: TGittanCommitJob);
    procedure SaveCommitDraft;
    procedure LoadCommitDraft;
    procedure UpdateRemoteItems;
    procedure RevertTargets(AList: TStrings);
    function CanRevert: boolean;
    procedure RevertPaths(APaths: TStrings; const ALabel: string);
    procedure MenuRevertChangesClick(Sender: TObject);
    function CanMoveFiles: boolean;
    procedure MenuMoveFileClick(Sender: TObject);
    procedure MenuRemoveFileClick(Sender: TObject);
    procedure MenuFileHistoryClick(Sender: TObject);
    procedure MenuRevertFileClick(Sender: TObject);
    procedure MenuUndoRevertClick(Sender: TObject);
    function CanClean: boolean;
    procedure MenuCleanClick(Sender: TObject);
    function CloneParent: string;
    procedure StartClone(const AUrl, ATarget: string; ASubmodules: boolean);
    procedure CloneDone(AJob: TGittanRemoteJob);
    procedure ClonedOpened(Sender: TObject);
    procedure InitAlreadyOpened(Sender: TObject);
    procedure InitDoneOpened(Sender: TObject);
    procedure MenuCloneClick(Sender: TObject);
    procedure MenuInitClick(Sender: TObject);
    function CanEditRemotes: boolean;
    procedure EditRemotesAsk;
    procedure MenuRemotesClick(Sender: TObject);
    procedure RepoPageEditRemotes(Sender: TObject);
    procedure SubPageCopyCommit(Sender: TObject; const AHash: string);
    procedure BrowseCommit(const AHash, AName, ASubject: string);
    function PatchFolder: string;
    procedure CreatePatches(const AOlder, ANewer: string);
    function CanApplyPatches: boolean;
    procedure MenuApplyPatchesClick(Sender: TObject);
    function IsChangedPath(const APath: string): boolean;
    procedure ClearRevertUndo;
    procedure BranchContext(Sender: TObject; AIndex: integer; const AScreenPos: TPoint);
    procedure BranchMenuClick(Sender: TObject);
    function BranchAction(const AName: string): boolean;
    procedure RenameBranchAsk(const AName: string);
    function CheckNewBranch(const AValues: array of string): string;
    function CheckRenameBranch(const AValues: array of string): string;
    function CheckTagName(const AValues: array of string): string;
    function CheckMovePath(const AValues: array of string): string;
    function CheckWorktree(const AValues: array of string): string;
    function CheckCompareRef(const AValues: array of string): string;
    function BranchNameProblem(const AName: string): string;
    procedure DeleteBranchAsk(const AName: string);
    procedure DeleteGoneBranches;
    procedure MergeIntoCurrent(const ARef: string);
    function AskMergeWay(const ARef, AName: string; out AWay: TGittanMergeWay): boolean;
    function RunMerge(const ARef, AName: string; AWay: TGittanMergeWay): boolean;
    procedure RebaseOntoAsk(const ARef: string);
    {** Rebase (ARebase) or Merge in the summary's row of a branch behind
      the default branch: a fetch, then the rebase's question or the
      merge (AfterFetch). }
    procedure SummaryBehindAction(Sender: TObject; ARebase: boolean);
    procedure SummaryBehindClick(Sender: TObject);
    {** Runs the rebase or merge SummaryBehindAction waits with, after a
      fetch that went through, when the branch is still the one it was
      for. }
    procedure AfterFetch;
    procedure RebaseInteractiveAsk(const AOnto, AName: string; AFromGraph: boolean);
    procedure RunRebaseSteps(const AOnto: string; const ASteps: TGittanRebaseSteps;
      AFromGraph: boolean);
    procedure RewriteCommitAsk(const ACommit: TGittanGraphCommit; AAction: TGittanRebaseAction);
    procedure CompareSince(const ARef: string);
    procedure CompareCurrentSince(const ARef: string);
    procedure SummarizeCurrentSince(const ARef: string);
    procedure ShowBranchList(AMode: TGittanBranchListMode; const AScreenRect: TRect);
    procedure UpdateBranchItems;
    procedure BranchMenuOpen(Sender: TObject);
    procedure MenuBranchListClick(Sender: TObject);
    procedure MenuNewBranchClick(Sender: TObject);
    function CanMoveToBranch: boolean;
    function CheckMoveBranch(const AValues: array of string): string;
    procedure MoveToBranchAsk(APaths: TStrings);
    procedure MoveToBranchDone(AJob: TGittanCommitJob);
    procedure MoveSwitchClick(Sender: TObject);
    procedure MenuMoveIncludedClick(Sender: TObject);
    procedure MenuMoveChangesClick(Sender: TObject);
    procedure ShowUpstreamList(const ABranch: string; const AScreenRect: TRect);
    procedure UpstreamPopupPick(Sender: TObject; AIndex: integer);
    procedure MenuUpstreamClick(Sender: TObject);
    procedure ShowTagList(const AScreenRect: TRect);
    procedure TagPopupPick(Sender: TObject; AIndex: integer);
    procedure TagContext(Sender: TObject; AIndex: integer; const AScreenPos: TPoint);
    procedure TagMenuClick(Sender: TObject);
    procedure NewTagAsk;
    procedure CheckoutTagAsk(const ATag: TGittanTag);
    procedure BranchAtAsk(const ALabel, ACommit: string);
    function NewBranchAsk(const APrompt, ACommit: string): boolean;
    function TagAtAsk(const AShort, ACommit: string): boolean;
    procedure DeleteTagAsk(const ATag: TGittanTag);
    procedure MenuTagsClick(Sender: TObject);
    procedure MenuNewTagClick(Sender: TObject);
    procedure MenuPushTagsClick(Sender: TObject);
    procedure ShowReflogList(const AScreenRect: TRect);
    procedure ReflogPopupPick(Sender: TObject; AIndex: integer);
    procedure ReflogContext(Sender: TObject; AIndex: integer; const AScreenPos: TPoint);
    procedure ReflogMenuClick(Sender: TObject);
    procedure MenuReflogClick(Sender: TObject);
    function ResetTarget: string;
    function ResetAsk(const AHash, AShort: string; AMode: TGittanResetMode): boolean;
    function ResetToAsk(const AHash, AShort: string; AMode: TGittanResetMode): boolean;
    function StashLabel(const AStash: TGittanStash): string;
    function StashOfBase: integer;
    procedure ShowStashList(const AScreenRect: TRect);
    procedure StashPopupPick(Sender: TObject; AIndex: integer);
    procedure StashContext(Sender: TObject; AIndex: integer; const AScreenPos: TPoint);
    procedure StashMenuClick(Sender: TObject);
    procedure PopupStashMenu(const AStash: TGittanStash; const AScreenPos: TPoint);
    procedure SetGraphStashes;
    function StashById(const AId: string): integer;
    procedure GraphPickStash(Sender: TObject; const AHash: string);
    function IsThisWorktree(const AWorktree: TGittanWorktree): boolean;
    function OtherWorktreeBranches(out ABranches: TStringArray; out AError: string): boolean;
    procedure MenuWorktreesClick(Sender: TObject);
    procedure ListPaletteActions(AList: TStringList);
    procedure InitPaletteHelp;
    function PaletteHelpOf(AItem: TMenuItem): integer;
    function FindPaletteAction(const APath: string): TMenuItem;
    procedure MenuPaletteClick(Sender: TObject);
    function NavCurrent(out APlace: TGittanPlace): boolean;
    function NavSync: boolean;
    procedure NavIdle(Sender: TObject; var Done: boolean);
    procedure NavMark;
    procedure NavGraphPick(const AFilter, AHash: string);
    procedure NavClear;
    procedure UpdateUndoItems;
    procedure UndoRedo(ARedo: boolean);
    procedure MenuUndoClick(Sender: TObject);
    procedure MenuRedoClick(Sender: TObject);
    procedure NavUpdateItems;
    procedure NavRestoreRow(ARow, ACol, ATop: integer);
    function NavRestore(const APlace: TGittanPlace): boolean;
    procedure NavStep(AForward: boolean);
    procedure NavReturn;
    procedure MenuBackClick(Sender: TObject);
    procedure MenuForwardClick(Sender: TObject);
    procedure PalettePopupPick(Sender: TObject; AIndex: integer);
    procedure ShowPaletteSides;
    procedure PalettePopupClose(Sender: TObject);
    procedure PaletteSideClick(Sender: TObject; AIndex: integer);
    procedure ShowWorktreeList(const AScreenRect: TRect);
    procedure WorktreePopupPick(Sender: TObject; AIndex: integer);
    procedure OpenWorktree(const AWorktree: TGittanWorktree);
    procedure WorktreeContext(Sender: TObject; AIndex: integer; const AScreenPos: TPoint);
    procedure WorktreeMenuClick(Sender: TObject);
    procedure AddWorktreeAsk;
    procedure RemoveWorktreeAsk(const AWorktree: TGittanWorktree);
    procedure FillFlowMenu;
    procedure ApplyFlowSnapshot(const ASnap: TGittanRepoSnapshot);
    procedure FlowMenuClick(Sender: TObject);
    function CheckFlowSetup(const AValues: array of string): string;
    procedure FlowSetupAsk;
    function CheckFlowStart(const AValues: array of string): string;
    procedure FlowStartAsk(AKind: TGittanFlowKind);
    procedure FlowFinishAsk(const ABranch: TGittanFlowBranch);
    function FlowBranchOf(const ABranch: string; out AFlowBranch: TGittanFlowBranch): boolean;
    function FlowFinishCaption(const ABranch: TGittanFlowBranch): string;
    procedure UpdateRepoListItem;
    function SaveRepoList: boolean;
    procedure MenuRepoListClick(Sender: TObject);
    procedure MenuAddListClick(Sender: TObject);
    function ListMenuFolder: TGittanRepoEntry;
    function CheckListName(const AValues: array of string): string;
    procedure ListMenuClick(Sender: TObject);
    procedure StashChangesAsk(AChosenOnly: boolean);
    procedure ApplyStash(AStash: TGittanStash; APop: boolean);
    procedure DropStashAsk(AStash: TGittanStash);
    procedure BranchFromStashAsk(AStash: TGittanStash);
    function ComparingStash(const AId: string): boolean;
    procedure CompareStash(AStash: TGittanStash);
    procedure StashBaseClick(const AScreenRect: TRect);
    procedure StashBasePick(AIndex: integer);
    procedure UpdateStashItems;
    procedure StashMenuOpen(Sender: TObject);
    procedure MenuStashAllClick(Sender: TObject);
    procedure MenuStashChosenClick(Sender: TObject);
    procedure MenuPopStashClick(Sender: TObject);
    procedure MenuApplyStashClick(Sender: TObject);
    procedure MenuStashListClick(Sender: TObject);
    function CommitKnownName(const ACommit: TGittanGraphCommit): string;
    procedure GraphDrop(Sender: TObject; const ASource, ATarget: TGittanGraphCommit;
      const AScreenPos: TPoint);
    procedure GraphTipDismiss(Sender: TObject);
    procedure FillCommitMenu(ARoot: TMenuItem; const ACommit: TGittanGraphCommit);
    procedure FillBranchCommitMenu;
    procedure MenuPickCommitClick(Sender: TObject);
    procedure GraphContext(Sender: TObject; const ACommit: TGittanGraphCommit;
      const AScreenPos: TPoint);
    procedure CommitMenuClick(Sender: TObject);
    procedure GraphRefOpen(Sender: TObject; const ALabel: TGittanRefLabel);
    procedure BringRemoteBranch(const ARef: string);
    procedure MenuCompareDotsClick(Sender: TObject);
    procedure ExportArchive(const AHash, AName: string);
    procedure EditNoteAsk(const ACommit: TGittanGraphCommit);
    procedure RevealFile(const AFile: string);
    function CheckIssueTracker(const AValues: array of string): string;
    procedure MenuIssueTrackerClick(Sender: TObject);
    procedure SummaryIssueClick(Sender: TObject; const AId: string);
    procedure UpdateIssueTracker;
    function ContinueMode: boolean;
    function StrayRebase: boolean;
    function OperationLabel: string;
    function IsConflictPath(const APath: string): boolean;
    function MarkersLeft(const APath: string): integer;
    function ResolveIfDone(const APath: string; out ARemaining: integer): boolean;
    procedure ResolvePath(const APath: string; AAction: integer);
    function ConflictHeaderAction(AIndex: integer): boolean;
    function CanResolveBlocks: boolean;
    procedure FindConflictRows;
    function ConflictAtRow(ARow: integer): integer;
    procedure ResolveConflictAt(AIndex: integer);
    procedure ApplyConflictPick(AIndex: integer; APick: TGittanConflictPick);
    procedure WriteConflictBlock(const ABlock: TGittanDiscard; const APath: string;
      AAdvance: boolean; const AAgent: string = ''; const AWhy: string = '');
    procedure ConflictPopupPick(Sender: TObject; AIndex: integer);
    procedure ConflictBadgeClick(const AScreenRect: TRect);
    function ConflictDetail(const APath: string): string;
    function NextConflictFile(const AAfter: string; ANext: boolean): string;
    procedure ShowNextConflict(const AAfter: string; AAdvance: boolean);
    procedure GoToConflict(ANext: boolean);
    function CanOpenMerge: boolean;
    procedure OpenMergeEditor;
    procedure CloseMergeEditor;
    procedure ShowMergeView(const APath: string);
    procedure HideMergeView;
    procedure ClearMerge;
    function ReadMergeLines(out ALines: TStringArray): boolean;
    function KeepMergeChoices(const ADisk: TStringArray): boolean;
    procedure RestyleMergeView;
    procedure SetMergeActions;
    procedure MergeHeaderAction(AIndex: integer);
    procedure MergeChanged(Sender: TObject);
    function MergeDirty: boolean;
    function SaveMerge(ARefresh: boolean): boolean;
    function FlushMerge(ACancel: boolean = False): boolean;
    procedure MenuMergeEditorClick(Sender: TObject);
    procedure SummaryRowAction(Sender: TObject; const APath: string);
    procedure CommitNoteLink(Sender: TObject);
    procedure MenuNextConflictClick(Sender: TObject);
    procedure MenuPrevConflictClick(Sender: TObject);
    procedure UpdateResolveItems;
    procedure MenuResolveHereClick(Sender: TObject);
    procedure MenuResolveEditClick(Sender: TObject);
    procedure MenuResolveMineClick(Sender: TObject);
    procedure MenuResolveTheirsClick(Sender: TObject);
    procedure MenuMarkResolvedClick(Sender: TObject);
    procedure ContinueOperationClick;
    procedure SkipOperationClick(Sender: TObject);
    procedure AbortOperationClick(Sender: TObject);
    procedure SetupBisect;
    procedure UpdateBisectState;
    procedure BisectButtonClick(Sender: TObject);
    function RunBisect(AStep: TBisectStep; const ACommit: string;
      AMark: TGittanBisectMark; const AGood: string): boolean;
    procedure BisectReport(const ADone: string);
    procedure BisectMarkCommit(const ACommit: string; AMark: TGittanBisectMark);
    function BisectStartAt(const ABad, AGood: string): boolean;
    procedure BisectEndClick;
    procedure StartRemote(AKind: TGittanRemoteKind; AMode: TGittanPullMode = pmAuto;
      const AArg: string = ''; const ARemote: string = ''; ANoVerify: boolean = False;
      const APending: string = '');
    procedure RemoteJobDone(Sender: TObject);
    procedure RemoteJobEnded(Sender: TObject);
    procedure TellRemoteJob(Job: TGittanRemoteJob);
    procedure NotePullSubmodules(AJob: TGittanRemoteJob; const AMsg: string);
    function AskPullOther(const AWas: string): boolean;
    procedure RemoteJobOutput(Sender: TObject);
    procedure NoticeTimerTimer(Sender: TObject);
    procedure PushTimerTimer(Sender: TObject);
    procedure StopPush;
    procedure ShowPushBusy;
    procedure MenuStopPushClick(Sender: TObject);
    procedure NoticeButton(Sender: TObject; AIndex: integer);
    procedure ShowRemoteFailure(AJob: TGittanRemoteJob; AHookFailed: boolean);
    procedure ShowRemoteNotice;
    procedure ShowDockProgress;
    procedure EndDockProgress(AOk: boolean);
    procedure NotifyRemoteDone(AJob: TGittanRemoteJob; AHookFailed: boolean);
    procedure PullSubmodulesAgainClick(Sender: TObject);
    procedure KeepPullSubPending;
    procedure SavePullSubPending(const ARoot, APending, ATitle, ADetail: string);
    procedure LeftRemoteJobDone(Sender: TObject);
    procedure TakeBackPullSubPending;
    procedure ForgetPullSubPending(AIndex: integer);
    function RemoteDoneText(AJob: TGittanRemoteJob): string;
    function RemoteFailedTitle(AJob: TGittanRemoteJob; AHookFailed: boolean): string;
    function RemoteNoticeTitle: string;
    procedure StopRemoteJob(AWait: boolean);
    procedure MenuFetchClick(Sender: TObject);
    procedure MenuPullClick(Sender: TObject);
    procedure MenuPushClick(Sender: TObject);
    procedure ForcePushAsk;
    procedure MenuForcePushClick(Sender: TObject);
    function NoVerifyAsk: boolean;
    procedure MenuPushNoVerifyClick(Sender: TObject);
    procedure SyncClick(const AScreenRect: TRect);
    function BaseActionRef: string;
    procedure BaseClick(const AScreenRect: TRect);
    procedure SummaryBaseClick(Sender: TObject; const AScreenRect: TRect);
    function BlameShown: boolean;
    procedure SummaryBackClick(Sender: TObject);
    procedure SummarySyncClick(Sender: TObject; const AScreenRect: TRect);
    procedure BasePopupPick(Sender: TObject; AIndex: integer);
    procedure SyncPopupPick(Sender: TObject; AIndex: integer);
    function SubmoduleKey: string;
    procedure FillSubmodules;
    {** The index in FSubmodules of the submodule at APath, -1 for none. }
    function SubmoduleAt(const APath: string): integer;
    {** "6a1f2c0 → 1a377b1" for submodule AIndex when it moved, else
      empty. }
    function SubmoduleMoveText(AIndex: integer): string;
    {** Whether the submodule at APath is checked out at an older commit
      than the recorded one, as a pull leaves it (LeftBehind). }
    function SubmoduleLeftBehind(const APath: string): boolean;
    function SubmoduleOnlyBehind(const APath: string): boolean;
    {** The tooltip line of submodule AIndex that moved, empty when it
      did not: where it moved, or that it is left behind. }
    function SubmoduleMoveHint(AIndex: integer): string;
    {** Offers Catch Up All in the banner while two or more submodules
      are left behind; once closed, not again until which ones changes
      (FCatchUpShown). }
    procedure ShowCatchUpAll;
    procedure CatchUpAllClick(Sender: TObject);
    function SubmoduleUpdateTaken(const APath: string): boolean;
    procedure OfferCatchUpAgain;
    procedure SelectShownSubmodule;
    function SubmoduleRowText(AIndex: integer): string;
    function SubmoduleMark(AIndex: integer): string;
    procedure SubTreeAdvancedCustomDrawItem(Sender: TCustomTreeView;
      Node: TTreeNode; State: TCustomDrawState; Stage: TCustomDrawStage;
      var PaintImages, DefaultDraw: boolean);
    procedure FillSubmoduleTree;
    {** Starts a job per submodule. AKeep keeps what the previous jobs
      found shown meanwhile, for a poll. }
    procedure StartSubmoduleJobs(AKeep: boolean = False);
    procedure SubTimerTimer(Sender: TObject);
    procedure AbandonSubmoduleJobs;
    procedure SubmoduleJobDone(Sender: TObject);
    procedure SubTreeSelectionChanged(Sender: TObject);
    procedure ShowSubmodule(AIndex: integer; const ASince: string = '');
    { What the jobs found, to tell whether it changed. }
    function SubmoduleInfosKey: string;
    procedure OpenShownSubmodule;
    procedure RestoreSubmodule;
    function CanSubmoduleAction: boolean;
    procedure UpdateSubmoduleItems;
    procedure RecheckSubmodules;
    procedure UpdateSubmodulesAsk(const APath: string; const AAsked: string = '');
    procedure SyncSubmodulesNow(const APath: string);
    procedure AddSubmoduleAsk(const AUrl, APath, ABranch: string);
    procedure SubmoduleRemoteDone(AJob: TGittanRemoteJob);
    function PopupSubmodule: integer;
    function PopupSubmodulePath: string;
    procedure SubPopupPopup(Sender: TObject);
    procedure MenuSubUpdateAllClick(Sender: TObject);
    procedure MenuSubSyncAllClick(Sender: TObject);
    procedure MenuSubAddClick(Sender: TObject);
    procedure MenuSubUpdateClick(Sender: TObject);
    procedure MenuSubSyncClick(Sender: TObject);
    procedure MenuSubOpenClick(Sender: TObject);
    procedure MenuSubCopyPathClick(Sender: TObject);
    procedure FillIgnoreMenus(const APath: string);
    procedure MenuIgnoreClick(Sender: TObject);
    procedure FillLfsMenus(const APath: string);
    procedure MenuLfsTrackClick(Sender: TObject);
    procedure MenuLfsUntrackClick(Sender: TObject);
    function RepoFileName(const AFileName: string): boolean;
    procedure BeginEdit(const AFileName: string);
    procedure FlushEdit;
    procedure LeaveEdit;
    procedure UpdateEditState;
    function SaveEdit(ARefresh: boolean): boolean;
    procedure RevertEdit;
    procedure SelectRepoNode(const APath: string);
    procedure HeaderAction(Sender: TObject; AIndex: integer);
    procedure EditChangeModified(Sender: TObject);
    procedure MenuSaveClick(Sender: TObject);
    procedure TreeFilterChange(Sender: TObject);
    procedure TreeFilterKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    procedure MenuFilterFilesClick(Sender: TObject);
    procedure AbandonPullJob;
    procedure UpdateDialog;
    procedure MenuCheckUpdatesClick(Sender: TObject);
    procedure PullJobDone(Sender: TObject);
    procedure RebuildPullMenu;
    procedure StatusPopupPopup(Sender: TObject);
    procedure MenuComparePullClick(Sender: TObject);
    procedure MenuOpenPullClick(Sender: TObject);
    procedure MenuCopyPullUrlClick(Sender: TObject);
    function FileWebTarget(const APath: string; ALine: integer): TGittanWebTarget;
    function FileLineOfRow(AEd: TATSynEdit; ARow: integer): integer;
    procedure StatusPartClick(Sender: TObject; APart: TGittanStatusPart;
      const AScreenRect: TRect);
    procedure StatusStepClick(AStep: TStatusStep; const AScreenRect: TRect);
    {** Shows AText in the status bar for a while, or an error in the
      banner, its first line as the title. }
    procedure StatusNote(const AText: string; AError: boolean = False);
    {** Shows a failure in the banner until it is closed: ATitle in bold,
      ADetail (git's error, say) after it and unfolded on demand. }
    procedure BannerError(const ATitle, ADetail: string);
    {** Shows a note in the banner for a few seconds. }
    procedure BannerInfo(const ATitle: string; const ADetail: string = '');
    {** Shows in green for a few seconds that something went through. }
    procedure BannerSuccess(const ATitle: string; const ADetail: string = '');
    procedure BannerChange(Sender: TObject);
    {** Gives the space under the macOS title bar to the top control of
      the editor panel: the banner while it is shown, else the file
      header and the summary. }
    procedure PlaceUnderTitleBar;
    {** The caret's line and column in the status bar while the editor
      shows a file, nothing elsewhere. }
    procedure UpdateStatusPosition;
    procedure MenuCopyBranchClick(Sender: TObject);
    procedure MenuCopyRepoPathClick(Sender: TObject);
    procedure MenuOpenTerminalClick(Sender: TObject);
    procedure MenuInstallCliClick(Sender: TObject);
    procedure MenuUninstallCliClick(Sender: TObject);
    procedure ToolsMenuClick(Sender: TObject);
    procedure RebuildCompareMenu;
    procedure MenuCompareClick(Sender: TObject);
    procedure MenuCompareOtherClick(Sender: TObject);
    procedure MenuTakeSnapshotClick(Sender: TObject);
    procedure SetBase(const ARef: string; ASnapshot: boolean = False);
    function BaseLabel: string;
    function SnapshotsFileName: string;
    procedure LoadSnapshots;
    procedure SaveSnapshots;

  public
    {** Builds what the frame shows, once it is placed in AWindow, which
      it then drives (FWindow). It runs in the window's FormCreate, so
      the window scales what it makes to the screen afterwards, as it
      did when this was the form's own FormCreate. }
    procedure Init(AWindow: TRepoWindow);
    destructor Destroy; override;
    {** The window shows this frame now: its menu, its caption, the
      shade and band of the title bar. }
    procedure Activated;
    {** Nothing shown: no repository, none opening or cloning and no file; the
      window opens a repository in such a frame rather than in a new
      one. }
    function IsBlank: boolean;
    {** Takes the error of a repository that did not open off the
      welcome view, as New Tab reuses the frame. }
    procedure ClearOpenError;
    {** The root of the open repository, '' for none. }
    function RepoRoot: string;
    {** The open repository and its changed files, for the extensions
      (gittan.exthost); main thread only. }
    property Repository: TGittanRepo read FRepo;
    property Stats: TGittanFileStats read FStats;
    {** What an extension puts in the status bar (ASeconds 0 keeps it
      until cleared, an empty text clears it) and shows in the editor. }
    {** A pinch on the trackpad over AOver (macOS, gittan.pinch): zooms
      the editors when it is one of them, as View > Zoom In and Out do
      but in proportion to the pinch. }
    function PinchZoom(AOver: TControl; AMagnification: double; ABegan: boolean): boolean;
    {** Another tab zoomed (EditChangeZoom): the editors take its zoom,
      as OptScaleFont (0 for the default). }
    procedure TakeZoom(AScale: integer);
    {** The lists' zoom in the settings is another: the frame's lists
      take it. }
    procedure TakeListZoom;
    procedure ExtSetStatus(const AText: string; ASeconds: integer);
    procedure ExtOpenFile(const APath: string; ALine: integer);
    {** A banner from an extension: an error's, which stays, or a note. }
    procedure ExtNotify(const ATitle, ADetail: string; AError: boolean);
    {** A card of an extension under a line of the change view, and the
      cards of the extension AExtId (every extension's for '') dropped. }
    procedure ExtAddCard(const ACard: TGittanReviewThread);
    procedure ExtClearCards(const AExtId: string);
    function ExtDropOldSideCards: TGittanReviewThreads;
    procedure ExtRestoreCards(const ACards: TGittanReviewThreads);
    {** Builds the Extensions menu and the popups' items again from the
      commands registered. }
    procedure RebuildExtMenu;
    {** RebuildExtMenu once the event that asked for it is handled
      (TRepoWindow.ExtensionsChanged, a command gone): the registry
      changes from a click on an item of those menus, Reload Extensions
      or a command's, and the rebuild frees the items, the one clicked
      among them, while the widgetset is still in its click. Several
      asks before it runs give one rebuild. }
    procedure QueueRebuildExtMenu;
    {** The repository list changed (TRepoWindow.RepoListChanged): the
      welcome view and File > Add to Repository List follow. }
    procedure RepoListChanged;
    {** The folder an open job is opening, '' when none runs. }
    property OpeningDir: string read FOpeningDir;
    {** The root of the repository opening, as the window found it
      (TRepoFrame.OpenRepository's ARoot); '' when none opens. }
    property OpeningRoot: string read FOpeningRoot;
    {** AEvent is called with this frame as Sender once the repository
      opening now has opened, after any asked for before. }
    procedure WhenOpened(AEvent: TNotifyEvent);
    {** Go > Back and Go > Forward, for the title bar's chevrons, and
      whether there is somewhere to go (umain.nav.inc). }
    function CanGoBack: boolean;
    function CanGoForward: boolean;
    procedure GoBack;
    procedure GoForward;
    {** Something happened while the frame was in the background: a
      banner or a notice, a job that ended, files or commits that came;
      cleared when it is shown. }
    property HasNews: boolean read FHasNews;
    {** The tab's name: the repository's folder, the one opening, the
      file open without one, or New Tab. }
    function TabTitle: string;
    {** The tab's tooltip: the repository's or the file's path. }
    function TabHint: string;
    {** Names the window after the frame, while it is shown. }
    procedure UpdateCaption;
    {** The file being edited has changes not saved, which
      FormCloseQuery asks about. }
    function NeedsSave: boolean;
    {** The frame is in a wait that runs the message loop (a file
      loading, a parse waited for, a hold of the refresh), with its own
      code on the stack below: it must not be freed until it returns,
      so the window puts off closing it. }
    function InNestedLoop: boolean;
    {** The welcome view says ADir is opening, before it does; '' gives
      it its buttons back. }
    procedure ShowOpening(const ADir: string);
    {** The active account of the forge's tool changed (CheckAccounts):
      the pull requests, the login and the review comments of the
      account of before go, and the pull requests are asked for again. }
    procedure AccountChanged;
    {** Keys were trusted, in this frame or another (TrustJobDone): what
      was found of the signatures goes, and the rows and the card are
      checked again. }
    procedure SignaturesTrusted;
    {** The settings changed (TRepoWindow.SettingsChanged): AFont, ATheme
      and ATabSize in the editors, the agent found again, and with
      ATools the forge and the repository read again. }
    procedure SettingsChanged(AFont: TFont; ATheme, ATabSize: integer; ATools: boolean);
    {** AFrame is closing: an open this frame runs for it no longer calls
      it back (TRepoWindow.OpenRepository's AOnOpened). }
    procedure DropCallbacksOf(AFrame: TRepoFrame);
    {** Says the lexers' folder was not found. }
    procedure ShowNoLexers;
    {** Banners a git older than the one Gittan needs. }
    procedure CheckGitVersion;
    {** Banners, once, that the settings started over: an earlier
      build's gittan.ini was found and not read (OldIniFound). Remove
      with OldIniFound once the builds with gittan.ini are gone. }
    procedure CheckSettingsReset;
    {** The lexers are in (App.Lexers.OnLoaded, through the window). }
    procedure LexersLoaded(Sender: TObject);
    {** A check for a newer build ended (App.OnUpdateChecked, through
      the window): the badge, and when AManual the answer, which only
      the frame shown gives. }
    procedure UpdateChecked(Sender: TObject; AManual: boolean);
    procedure ShowUpdateBadge;
    {** The Commands page, from the name in the macOS toolbar. }
    procedure ShowCommandsPage;
    {$IFDEF LCLCocoa}
    {** The application menu's first items, set before the menu. }
    property AppMenuItem: TMenuItem read FAppMenuItem;
    {$ENDIF}
    {** The window's events, which the window passes on. FormClose
      saves the settings. }
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormCloseQuery(Sender: TObject; var CanClose: boolean);
    procedure FormKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    procedure FormActivate(Sender: TObject);
    {** A dropped folder opens as a repository, a dropped file as a
      file; also what Cocoa hands over when Gittan is asked to open a
      path (the gittan command, the Dock icon). }
    procedure FormDropFiles(Sender: TObject; const FileNames: array of string);
    {** Loads a file into the editor and picks its lexer from the file
      name. With ARaw a .po file is shown as text even with View >
      Translations on. }
    procedure OpenFile(AFileName: string; ARaw: boolean = False);
    {** Opens the git repository containing ADir, lists its changed files in
      the tree and shows the uncommitted changes as a diff in the editor.
      The git work runs in a thread (TGittanOpenJob), so the repository
      is open only once it is done; AOnOpened is called then, if it
      opened. }
    procedure OpenRepository(const ADir: string; AOnOpened: TNotifyEvent = nil;
      const ARoot: string = '');
    {** Whether the open repository has a remote for the repository
      ARepo ("owner/name" on the forge); False without one open. }
    function HasRemoteFor(const ARepo: string): boolean;
    {** The same by the remotes of the last snapshot, with no git run:
      for what is asked often, as the forge view's cards ask where a
      click on them goes. }
    function HoldsRepo(const ARepo: string): boolean;
    {** Fetches APull and compares with it, as Compare With > Pull
      Requests does; also for a pull request of the forge view. }
    procedure ComparePull(const APull: TGittanPullRequest);
    {** Compares APull with what it was when the user last reviewed it. }
    procedure ComparePullSince(const APull: TGittanPullRequest);
    {** File > Open Repository..., Settings... and About Gittan, which the
      forge view's menu runs here too, since they need no repository;
      and the settings at their Hosting page, for the forge view's note
      that the hosting features are not set up. }
    procedure MenuOpenRepoClick(Sender: TObject);
    procedure MenuSettingsClick(Sender: TObject);
    procedure MenuAboutClick(Sender: TObject);
    procedure ShowHostingSettings;
    {** A terminal in ARoot running ACommand when it is not empty (the
      window's RunInTerminal, for the forge view). }
    procedure OpenTerminalIn(const ARoot, ACommand: string);
  end;

{** Asks what AAction on APull needs before it runs: the words of a
  review (a request for changes and a comment must have some, an
  approval may), or whether to merge it, naming the method and the
  base branch. ARoot is the repository's folder, '' without one, which
  has no answer about the images of the web, so none are fetched. False
  when the user backed out. The last words written are kept, for the
  same action on the same pull request, until PullActionSent. }
function AskPullAction(const APull: TGittanPullRequest; AAction: TGittanPullAction;
  const ARoot: string; out AWords: string): boolean;

{** AAction went through on pull request ANumber of ARepo, as HostedRepo
  gives it, with AWords:
  what AskPullAction kept for it is forgotten, unless other words were
  written meanwhile, in another tab or the forge view. }
procedure PullActionSent(const ARepo: string; ANumber: integer; AAction: TGittanPullAction;
  const AWords: string);

const
  {** The tags of a pull request card's menu (FillPullCardMenu): compare
    with it, open it on the forge, copy its link, compare what is new
    since the user's review, show its failing checks, and pcAct plus an
    action's Ord. }
  pcCompare = 1;
  pcOpen = 2;
  pcCopy = 3;
  pcSince = 4;
  pcChecks = 5;
  pcAct = 10;

resourcestring
  rsPullActionFailed = 'Could not do it on %s';
  { What is being done to a pull request, and what was (PullActionDoing
    and PullActionDone of gittan.forge, the number, the forge's name):
    "Merging #12 on GitHub…", "Merged #12". }
  rsPullActing = '%s #%d on %s…';
  rsPullActionDone = '%s #%d';

{** Fills AMenu with what can be done to the pull request APull of a
  card, the Pull Requests page's or the forge view's: compare with it,
  open it on AForgeName and copy its link when it has one, and while
  AActs (the forge acts and no action runs) the reviews, the merges or,
  for a draft, Mark Ready, as PullActionFits allows for AViewer, the
  user's login on the forge ('' when not known), whose own pull request
  has Comment alone of the reviews; each item's OnClick is AOnClick,
  its Tag one of the pc tags. AOffers adds Show Changes Since My Review
  and Show Failing Checks. }
procedure FillPullCardMenu(AMenu: TPopupMenu; const APull: TGittanPullRequest;
  const AForgeName, AViewer: string; AActs: boolean; AOnClick: TNotifyEvent;
  AOffers: TPullOffers = []);
{** Fills AMenu with the ways to merge APull alone, for the menu of a
  card's Merge button: the same items, tags and conditions as in
  FillPullCardMenu; empty when it cannot be merged now. }
procedure FillPullMergeMenu(AMenu: TPopupMenu; const APull: TGittanPullRequest;
  AActs: boolean; AOnClick: TNotifyEvent);
{** The action a card menu item's tag ATag stands for; false for the
  other items. }
function PullCardAction(ATag: integer; out AAction: TGittanPullAction): boolean;
{** Makes the accounts marked active in APicked the active ones of
  AForge's tool, where they are not already; a switch that fails says
  why in a dialog. The window's CheckAccounts then lets the tabs
  follow. }
procedure SwitchForgeAccounts(AForge: TGittanForgeClass; const APicked: TGittanForgeAccounts);

implementation

{$R *.lfm}

uses
  Clipbrd, LCLIntf, Process, FileUtil, LazFileUtils, DateUtils, StrUtils, LazUTF8, LCLProc,
  LConvEncoding, InkMarkdown, ATStrings, EncConv, gittan.textfit, gittan.terminal
  {$IFDEF LCLCocoa}, CocoaConfig, gittan.titlebar{$ENDIF};

resourcestring
  rsAppName = 'Git Tree Analyzer & Navigator';
  rsAppShortName = 'Gittan';
  rsFile = '&File';
  rsRepoMenu = '&Repository';
  rsCommitMenuTitle = 'Co&mmit';
  rsChangesMenu = '&Changes';
  rsOpen = '&Open...';
  rsOpenRepo = 'Open &Repository...';
  rsNewTab = 'New &Tab';
  rsNewTabTitle = 'New Tab';
  rsCloseTab = 'Close Ta&b';
  rsNextTab = 'Next Tab';
  rsPrevTab = 'Previous Tab';
  rsOpenRecent = 'Open Re&cent';
  rsRepoListItem = 'Repository &List';
  rsAddListItem = 'Add to Repository List';
  rsListOpen = 'Open';
  rsListRename = 'Rename...';
  rsListRemove = 'Remove from List';
  rsListRemoveFolder = 'Remove Folder...';
  rsListAddRecent = 'Add to Repository List';
  rsListRemoveRecent = 'Remove from Recent';
  rsListClearRecent = 'Clear Recent';
  rsListNewFolder = 'New Folder...';
  rsListAddRepo = 'Add Repository...';
  rsListAddFolder = 'Add Repositories in Folder...';
  rsListRenameTitle = 'Rename';
  rsListFolderPrompt = 'Name of the folder';
  rsListRepoPrompt = 'Name in the list, empty for the folder''s';
  rsListNoName = 'The folder needs a name.';
  rsListNewFolderTitle = 'New Folder';
  rsListCreate = 'Create';
  rsListRemoveTitle = 'Remove Folder';
  rsListRemoveAsk = 'Remove the folder %s and the %d repositories in it from the list? ' +
    'The repositories themselves stay where they are.';
  rsListRemoveAction = 'Remove';
  rsListNotRepo = 'Not a git repository: %s';
  rsListHasIt = 'The repository list has it already';
  rsListAllListed = 'The repository list has every repository there already';
  rsListNoneFound = 'No repositories found in %s';
  rsListAdded = 'Added %s to the repository list';
  rsListFolderAdded = 'Added %d repositories to the repository list, in %s';
  rsListSaveFailed = 'Could not save the repository list';
  rsCloneItem = 'Clo&ne Repository...';
  rsInitItem = '&Init Repository...';
  rsInitTitle = 'Init Repository';
  rsInitInside = 'The folder %s is inside the repository %s. Make a repository of its own ' +
    'in it anyway? The outer repository then no longer sees its files.';
  rsInitAction = 'Init';
  rsInitFailed = 'Could not make a repository in %s';
  rsInitAlready = '%s is a repository already';
  rsInitDone = 'Made %s a new repository';
  rsRemotesItem = 'Re&motes...';
  rsCloning = 'Cloning %s...';
  rsOpening = 'Opening %s...';
  rsNoticeCloning = 'Cloning %s';
  rsCloneFailed = 'The clone failed';
  rsCloneAgain = 'Clone Again';
  rsCloned = 'Cloned %s';
  rsClearMenu = 'Clear Menu';
  rsSyntax = '&Syntax';
  rsAutomatic = '&Automatic';
  rsView = '&View';
  rsSummary = '&Summary';
  rsRepoDiff = '&Repository Diff';
  rsRepoInfo = 'Repository &Info';
  rsCommandsMenu = '&Commands';
  rsProjectMenu = 'Pro&ject';
  rsTerminalMenu = '&Terminal';
  rsCmdLogMenu = '&Git Log';
  rsBottomTerminal = 'Terminal';
  rsBottomCmdLog = 'Git Log';
  rsBottomSearch = 'Search';
  rsBottomChecks = 'Checks';
  rsChecksMenu = 'Failing Chec&ks';
  rsSearchMenu = 'Find in &Repository...';
  rsPanelHint = 'Panel: the terminal, the Git Log, Search and Checks';
  rsPanelClickHint = 'Click to show or hide it';
  rsPanelMenuHint = 'Pick what the panel shows';
  rsNavProject = 'Project';
  rsAutomaticKinds = 'Automatic';
  rsProjectKinds = 'Kinds of project';
  rsNoProjectKind = 'none found';
  rsCommandStillRunning = '%s is still running';
  rsCommandDone = '%s finished in %s';
  rsCommandFailed = '%s failed with exit code %d';
  rsCommandStopped = '%s was stopped';
  rsCommandNoStart = '%s could not be started';
  rsCommandConfirm = 'Run %s?';
  rsCommandRunAction = 'Run';
  rsNavHome = 'Home';
  rsNavGraph = 'Graph';
  rsNavRepository = 'Repository';
  rsCompAllFiles = 'All files';
  rsCompOneFile = '1 file';
  rsCompFiles = '%d files';
  rsNavCommands = 'Commands';
  rsNavChanges = 'Changes';
  rsNavPulls = 'Pull Requests';
  rsAllPulls = 'All Pull Requests';
  rsNeedsReviewHeader = 'Needs your review';
  rsFilesMenu = '&Files';
  rsAtCommit = 'at %s';
  rsBlobOpen = 'Open';
  rsBlobSaveAs = 'Save As…';
  rsBlobReadFailed = 'Could not read %s: %s';
  rsBlobWriteFailed = 'Could not write %s: %s';
  rsFilesOpen = '&Open';
  rsFilesSaveAs = '&Save As...';
  rsFilesSubmoduleUnknown = '%s is not among the submodules of this work tree';
  rsNavFiles = 'Files';
  rsNavHide = 'Hide navigation';
  rsNavShow = 'Show navigation';
  rsTreeClean = 'No changes';
  rsRefresh = 'Re&fresh';
  rsCompareWith = '&Compare With';
  rsWorkingTree = 'HEAD (Working Tree)';
  rsOtherRef = 'Other...';
  rsTakeSnapshot = 'Take S&napshot';
  rsSnapshot = 'Snapshot %s';
  rsVsSnapshot = 'snapshot %s';
  rsSnapshotFailed = 'Could not take a snapshot: %s';
  rsRefPrompt = 'Branch, tag or commit to compare the working tree against, ' +
    'or two commits: main...feature shows what feature changed since it left main, ' +
    'v1..v2 compares the two.';
  rsOnlyChanges = '&Hide Unchanged Lines';
  rsTranslations = 'T&ranslations';
  rsTranslationStats = '%d entries · %d fuzzy · %d untranslated';
  rsTranslationChanged = '%d changed · ';
  rsContextLines = 'Conte&xt Lines';
  rsNLines = '%d lines';
  rsSideBySide = 'Side &by Side';
  rsImageMenu = '&Image';
  rsWordWrap = '&Word Wrap';
  rsMarkdownPreview = '&Preview';
  rsPreviewToggle = 'Preview';
  rsPreviewHint = 'Show the file drawn beside its text (%s)';
  rsTranslationsHint = 'Show the originals beside the translations (%s)';
  rsIgnoreSpace = 'I&gnore Whitespace';
  rsFolding = 'F&olding';
  rsFold = '&Fold';
  rsUnfold = '&Unfold';
  rsFoldAll = 'Fold &All';
  rsUnfoldAll = 'U&nfold All';
  rsBlame = '&Blame';
  rsNotCommitted = 'Not committed';
  rsNotCommittedYet = 'Not committed yet';
  rsNewFileModes = 'The file is new: it has no committed lines to blame and no old side to show beside it.';
  rsNewFileBlame = 'The file is new: it has no committed lines to blame.';
  rsNewFileSide = 'The file is new: it has no old side to show beside it.';
  rsCommit = 'commit %s';
  rsHistory = 'Code &History';
  rsGoFileHistory = 'Fi&le History';
  rsTimelapse = '&Time-lapse';
  rsTimelapseTitle = 'Time-lapse of %s';
  rsTimelapseLoading = 'Loading the history of the file...';
  rsTimelapseNeedsFile = 'Show a file first: the time-lapse plays its history.';
  rsTimelapseBinary = 'A binary file has no lines to play.';
  rsNoTimelapse = 'The file has no committed history.';
  rsTimelapseCounter = '%d / %d';
  rsHistoryTitle = 'History of %s';
  rsHistoryIn = '%s in %s';
  rsHistoryLines = 'lines %d-%d';
  rsHistoryMore = '↓ %d older changes';
  rsHistoryCounts = '+%d −%d';
  rsHistoryLoading = 'Loading history...';
  rsHistoryNeedsFile = 'Show a file first: the history is of the selected lines, or of the function at the caret.';
  rsNoHistoryYet = 'These lines are not committed yet, so they have no history.';
  rsNoHistory = 'No history of these lines.';
  rsZoomIn = 'Zoom &In';
  rsZoomOut = 'Zoom &Out';
  rsZoomReset = 'Actual Si&ze';
  rsFont = 'Fo&nt...';
  rsMenuBar = '&Menu Bar';
  rsSyntaxTheme = 'Syntax T&heme';
  rsThemeLightOnly = '%s (Light Only)';
  rsThemeDarkOnly = '%s (Dark Only)';
  rsTagline = 'See what changed in a git repository';
  rsGo = '&Go';
  rsTools = '&Tools';
  rsExtensionsMenu = 'E&xtensions';
  rsReloadExtensions = 'Reload Extensions';
  rsOpenExtensionsFolder = 'Open Extensions Folder';
  rsExtCancelled = 'An extension stopped it';
  rsExtCancelledDetail = 'The extension gave no reason.';
  rsExtensionsSettings = 'Extensions Settings...';
  rsWindowMenu = '&Window';
  rsEditMenu = '&Edit';
  rsEditUndo = '&Undo';
  rsEditRedo = '&Redo';
  rsEditCut = 'Cu&t';
  rsEditPaste = '&Paste';
  rsMinimize = 'Minimize';
  rsZoom = 'Zoom';
  rsBringAllToFront = 'Bring All to Front';
  rsHelpMenu = '&Help';
  rsHelpWebsite = 'Gittan Website';
  rsHelpReleases = 'Release Notes';
  rsHelpIssue = 'Report an Issue';
  rsInstallCli = 'Install &CLI Command';
  rsUninstallCli = '&Uninstall CLI Command';
  rsCheckUpdates = 'Check for &Updates...';
  rsSettings = 'Se&ttings...';
  rsAbout = '&About Gittan';
  rsUpdateTitle = 'Gittan Updates';
  rsUpdateBadge = '%s available';
  rsUpdateHint = '%s is out; this is %s.';
  rsUpdateHintClick = 'Click to download it';
  rsUpdateAvailable = '%s is out; this is %s. Download it from GitHub?';
  rsUpdateDownload = 'Download';
  rsUpdateLater = 'Remind Me in %d Days';
  rsUpdateNotNow = 'Not Now';
  rsUpdateCurrent = 'Gittan is up to date: %s is the latest.';
  rsUpdateNoBuild = 'The latest release, %s, has no build number to compare %s with.';
  rsUpdateLocalBuild = 'This is a local build, so it is not compared with the releases. The latest release is %s.';
  rsUpdateOpenPage = 'Open Release Page';
  rsUpdateClose = 'Close';
  rsUpdateFailed = 'Could not ask GitHub for the latest release: %s';
  rsFind = '&Find...';
  rsFindNext = 'Find &Next';
  rsFindPrev = 'Find &Previous';
  rsGoToDefinition = 'Go to &Definition';
  rsGoToSymbol = 'Go to S&ymbol...';
  rsCommandPalette = 'Command &Palette...';
  rsBack = '&Back';
  rsForward = 'For&ward';
  rsNavGone = 'That place is no longer there.';
  rsFilterPalette = 'Type an action';
  rsPaletteRecent = 'Recently used';
  rsPsUndo = 'Undo';
  rsPsRedo = 'Redo';
  rsPsStash = 'Stash';
  rsPsPull = 'Pull';
  rsPsPush = 'Push';
  rsPsBranch = 'New Branch';
  rsPaletteOther = 'Other actions';
  rsGoToRepoSymbol = 'Go to Symbol in Re&pository...';
  rsChangedSymbols = 'Changed S&ymbols...';
  rsChangedSymbolHint = 'Changed symbol';
  rsRepoSymbolHint = 'Symbol in repository';
  rsNoChangedSymbols = 'No changed symbols in this file.';
  rsSymbolsNeedFile = 'Show a file first: the symbols are those of the file shown.';
  rsChangedSymbolsNeedFile = 'Show a file'#39's changes first: the symbols are those its diff changed.';
  rsCallers = 'Ca&llers of Changed Symbols...';
  rsCallerHint = 'Changed symbol or a line that uses it';
  rsCallersAbove = 'same name, listed above';
  rsNoCallers = 'No other file uses the changed symbols.';
  rsCallersStatus = 'The changed symbols are used in %s outside this file.';
  rsLookingFor = 'Looking for a definition of "%s"...';
  rsNoDefinition = 'No definition of "%s" in the repository.';
  rsIndexing = 'Indexing code %d/%d';
  rsIndexingHint = 'Indexing the code of the repository'#10'%d of %d files (%d%%)'#10 +
    'Go to Definition and the hover reach the files indexed so far.';
  rsNextChange = 'Next &Change';
  rsPrevChange = 'Previous C&hange';
  rsNextConflict = 'Next Conflic&t';
  rsPrevConflict = 'Pre&vious Conflict';
  rsConflictsSuffix = 'conflicts';
  rsNextFile = 'Next F&ile';
  rsPrevFile = 'Previous Fi&le';
  rsOlderCommit = 'Older Commit';
  rsNewerCommit = 'Newer Commit';
  rsRepoFiles = 'Config';
  rsCommitSection = 'Commit';
  rsCommitMenu = 'Co&mmit...';
  rsIdentityMenu = 'Name and Email...';
  rsCommitButton = 'Commit';
  rsCommitAmendButton = 'Amend Commit';
  rsCommitAmend = 'Amend';
  rsCommitMore = 'More';
  rsComposeButton = 'Compose';
  rsComposeButtonHint = 'Lay the changes out as several commits before any is made';
  rsSignOffItem = 'Sign Off';
  rsSkipHooksItem = 'Skip Hooks';
  rsCoAuthorsItem = 'Co-authors...';
  rsSignOffShort = 'Sign-off';
  rsSkipHooksShort = 'No hooks';
  rsCoAuthorShort = '+%s';
  rsCoAuthorsShort = '+%d';
  rsCommitOptionsCount = '%d options';
  rsCommitOptionsHint = 'Commit options: Sign Off adds a Signed-off-by line with your name ' +
    '(kept for this repository), Skip Hooks commits without the pre-commit and commit-msg ' +
    'hooks (this commit only), Co-authors credits the people who worked on it with you ' +
    '(this commit only)';
  rsWriteMessage = '✦ AI';
  rsAIMenuTitle = 'AI';
  rsAIReviewMenu = 'Review Changes';
  rsAIReviewStopMenu = 'Stop Reviewing Changes';
  rsAIClearMenu = 'Clear Review';
  rsAIReviewing = '%s is reviewing the changes...';
  rsAIReviewFailed = '%s could not review the changes';
  rsAIReviewNone = '%s found nothing to point out.';
  rsAIReviewOne = '%s found one thing to look at.';
  rsAIReviewMany = '%s found %d things to look at.';
  rsFindHint = 'Ask %s which files hold what you type';
  rsFindStopHint = 'Stop %s looking';
  rsFindEmpty = 'Type what you are looking for, then ask %s with the sparkle.';
  rsFindLooking = '%s is looking for "%s"...';
  rsFindNamed = '%s named %d files for "%s"';
  rsFindNamedOne = '%s named 1 file for "%s"';
  rsFindNone = '%s found no file for "%s"';
  rsFindFailed = '%s could not find it';
  rsAskFilesMenu = 'Ask Which Files...';
  rsResolveAI = 'Resolve with %s';
  rsResolveAIStop = 'Stop %s Resolving';
  rsResolvingAI = '%s is resolving the conflict at line %d of %s...';
  rsResolveAIFailed = '%s could not resolve the conflict';
  rsResolveAIEditing = '%s''s resolution was not used: %s is being edited.';
  rsResolvedAI = '%s resolved the conflict at line %d of %s: %s';
  rsResolvedAILast = '%s resolved the last conflict in %s, now marked resolved: %s';
  rsResolvedAIUndo = 'Changes > Undo Discard puts it back';
  rsSplitMenu = 'Split into Commits...';
  rsAbsorbMenu = 'Put Changes into Their Commits...';
  rsSplitStopMenu = 'Stop Splitting into Commits';
  rsSplitting = '%s is splitting the changes into commits...';
  rsSplitFailed = '%s could not split the changes';
  rsComposeMenu = 'Compose Commits...';
  rsComposeCoAuthor = 'co-author %s';
  rsComposeNothing = 'There are no changes to compose commits of';
  rsPlanNotNow = 'Commits cannot be composed now: a commit or another operation ' +
    'is under way, Amend is ticked, or no agent is set up';
  rsPlanTicked = 'Included the changes of commit %d of %d: commit them, then Commit > ' +
    'Compose Commits for the rest';
  rsComposeDoneOne = 'Committed 1 commit of the plan';
  rsComposeDone = 'Committed %d commits of the plan';
  rsComposeStopped = 'Commit All stopped after %d of the plan''s commits: Commit > ' +
    'Compose Commits has the rest';
  rsComposeBranch = 'Commit All stopped after %d of the plan''s commits, since another ' +
    'branch is checked out now: Commit > Compose Commits has the rest';
  rsComposeMoved = 'Commit All stopped after %d of the plan''s commits, since HEAD ' +
    'was moved to another commit from outside: Commit > Compose Commits has the rest';
  rsComposeChanged = 'Commit All stopped after %d of the plan''s commits, since the ' +
    'changes left have no message: Commit > Compose Commits has them';
  rsComposeMerged = 'Commit All stopped after %d of the plan''s commits, since git now ' +
    'shows blocks of %s as one: Commit > Compose Commits has it in the first commit it ' +
    'was in, with the messages';
  rsComposeUnsure = 'Commit All stopped after %d of the plan''s commits, since %s has ' +
    'the same change in several commits and it cannot be told any more which is which: ' +
    'look at it in Commit > Compose Commits';
  rsPlanUnread = 'The changes of %s could not be read, so the plan was left as it is';
  rsComposeUnread = 'Commit All stopped after %d of the plan''s commits, since the ' +
    'changes of a file in the plan could not be read';
  rsComposeRenamed = 'Commit All stopped after %d of the plan''s commits, since git now ' +
    'has %s renamed from another file than when it was reviewed: look at it in Commit > ' +
    'Compose Commits';
  rsComposeStatusUnread = 'Commit All stopped after %d of the plan''s commits, since ' +
    'git status could not be read: Commit > Compose Commits has the rest';
  rsPlanStatusUnread = 'Git status could not be read, so the plan was left as it is';
  rsComposeWholeChanged = 'Commit All stopped after %d of the plan''s commits, since %s ' +
    'changed after it was reviewed: look at it in Commit > Compose Commits';
  rsComposeLost = 'Commit All stopped after %d of the plan''s commits, since a change ' +
    'of %s was edited or undone after it was reviewed: look at it in Commit > Compose ' +
    'Commits';
  rsPlanBranch = 'Another branch is checked out now, so nothing was included and the plan ' +
    'was left as it is';
  rsPlanAskBranch = 'Another branch is checked out now, so the agent was not asked and ' +
    'the plan was left as it is';
  rsPlanAnswerBranch = 'Another branch was checked out while the agent planned, so its ' +
    'plan was not taken and the plan was left as it is';
  rsRetryStale = 'Not committed: the changes, the branch or what the repository is in the ' +
    'middle of are not as the plan had them. Look at Commit > Compose Commits again';
  rsSearchUnsaved = 'The file has changes that are not saved: the hit is where the saved ' +
    'file has it';
  rsShownStale = 'Not committed: a change the plan left out of %s is not as it was. ' +
    'The change view shows what the commit takes now; Commit again to take it so, or look ' +
    'at Commit > Compose Commits again';
  rsPlanStale = 'The changes are not as the plan had them, so nothing was included: ' +
    'look at Commit > Compose Commits again';
  rsPlanOne = '%s sees the changes as one commit';
  rsFixLink = '✦ Fix';
  rsFixStopLink = 'Stop Fixing';
  rsFixing = '%s is fixing the finding at line %d of %s...';
  rsFixBusy = '%s is fixing another finding; stop it first.';
  rsFixFailed = '%s could not fix it';
  rsFixNone = '%s changed nothing: %s';
  rsFixed = '%s fixed %s: %s';
  rsFixEditing = '%s''s fix was not used: %s is being edited.';
  rsFixWriteFailed = 'Could not write the fix: %s';
  rsSummarizeMenu = 'Summarize Changes';
  rsSummarizeStopMenu = 'Stop Summarizing Changes';
  rsSummarizeLink = '✦ Summarize';
  rsSummarizeStopLink = '✦ Stop';
  rsSummarizeHint = 'Summarize the changes with %s';
  rsSummarizing = '%s is summarizing the changes...';
  rsSummarizingTitle = '%s is summarizing the changes';
  rsSummaryTitle = 'The changes, summarized by %s';
  rsSummaryFailed = '%s could not summarize the changes';
  rsAIStop = 'Stop';
  rsAICopy = 'Copy';
  rsAICopied = 'Copied the answer as Markdown';
  rsWhyMenu = 'Explain Line History with AI';
  rsWhyAIMenu = 'Explain Line History';
  rsWhyStopMenu = 'Stop Explaining Line History';
  rsWhyNeedsChanges = 'Show a file''s changes first: the history is of the selected lines, ' +
    'or of the line at the caret.';
  rsWhyLooking = '%s is reading the history of lines %d to %d of %s...';
  rsWhyFailed = '%s could not explain the lines';
  rsWhyDone = '%s explained lines %d to %d of %s';
  rsSeverityHistory = 'Line history';
  rsSeverityBug = 'Bug';
  rsSeverityRisk = 'Risk';
  rsSeverityQuestion = 'Question';
  rsWriteMessageMenu = 'Write Commit Message';
  rsStopMessageMenu = 'Stop Writing Commit Message';
  rsWriteMessageHint = 'Write the message with %s from the included files';
  rsWritingMessage = 'Stop';
  rsWritingMessageHint = '%s is writing the message; click to stop';
  rsWritingStatus = '%s is writing the message...';
  rsMessageFailed = '%s wrote no message';
  rsMessageChanged = '%s''s message was not used: the field changed meanwhile.';
  rsCommitting = 'Committing...';
  rsCommitMessageHint = {$IFDEF DARWIN}'Message (⌘↩ to commit)'{$ELSE}'Message (Ctrl+Enter to commit)'{$ENDIF};
  rsCommitCount = '%d of %d';
  rsCommitNoChanges = 'no changes';
  rsCommitNotHead = 'Commits go on HEAD. Compare with HEAD to choose files.';
  rsCommitConflicts = 'Resolve the conflicts first (%d files).';
  rsCommitConflictOne = 'Resolve the conflict first.';
  rsNextConflictLink = 'Next Conflict (%s)';
  rsResolvePill = 'Resolve';
  rsCommitWhole = 'While %s, everything staged goes into the commit too.';
  rsCommitNothing = 'Include the files to commit.';
  rsCommitOneFile = 'Commit 1 File';
  rsCommitFiles = 'Commit %d Files';
  rsCommitNeedsMessage = 'Write a message to commit.';
  rsCommitNothingToDo = 'There is nothing to commit.';
  rsCommitWaits = 'Waits for the command that is running.';
  rsCommitRuns = 'Waits for the commit that is running.';
  rsCommitTickHint = 'A file with a tick goes into the commit. Click its box or press ' +
    'Space to leave it out.';
  rsDontShowAgain = 'Don''t Show Again';
  rsCommitIndexStale = 'Committed, but the index could not be updated, so the files may still ' +
    'show as changed. git reset <files> brings it up to date.';
  rsCommitted = 'Committed %s: %s';
  rsCommittedTitle = 'Committed %s';
  rsCommittedBehind = '%s · pull the %d new commits on %s, then push';
  rsCommittedBehindOne = '%s · pull the new commit on %s, then push';
  rsPulledPush = '%d commits to push';
  rsPulledPushOne = '1 commit to push';
  rsTickAllItem = 'Include All Files';
  rsUntickAllItem = 'Leave Out All Files';
  rsPushAction = 'Push';
  rsSubjectCount = '%d/%d';
  rsSubjectCountHint = 'Characters in the first line. git log and GitHub cut it after %d.';
  rsRepoConfigNotRead = '.gittan/repo.toml could not be read, so what it says is left out';
  rsSubjectCountHintRepo = 'Characters in the first line. .gittan/repo.toml keeps it to %d.';
  rsProtectedBranchNote = '%s is protected in .gittan/repo.toml: its changes come through ' +
    'pull requests. Commit on a branch of its own.';
  rsSubjectNoType = '.gittan/repo.toml asks for a subject such as "%s: what it does", ' +
    'with one of these types: %s.';
  rsSubjectUnknownType = '"%s" is not one of the types .gittan/repo.toml lists: %s.';
  rsSubjectUnknownScope = '"%s" is not one of the scopes .gittan/repo.toml lists: %s.';
  rsCommitFailed = 'The commit failed';
  rsCommitAgain = 'Commit Again';
  rsFetchMenu = '&Fetch';
  rsPullMenu = '&Pull';
  rsPushMenu = 'P&ush';
  rsFetchItem = 'Fetch';
  rsGitPullItem = 'Pull';
  rsPushItem = 'Push';
  rsCommitGraphItem = 'Commit Graph';
  rsPushNewBranch = 'new on the remote';
  rsFetching = 'Fetching...';
  rsPulling = 'Pulling...';
  rsPushing = 'Pushing...';
  rsRunningHook = 'Running the pre-push hook...';
  rsNoticeFetching = 'Fetching';
  rsOsNotifyFailedWith = '%s: %s';
  rsNoticePulling = 'Pulling';
  rsNoticePushing = 'Pushing';
  rsNoticeHook = 'Running the pre-push hook';
  rsNoticeDeleting = 'Deleting %s on the remote';
  rsHookFailed = 'The pre-push hook failed';
  rsPushAgain = 'Push Again';
  rsPushSilent = 'Waiting for the server, %s';
  rsPushHookSilent = 'Running the pre-push hook, %s without output';
  rsStopPushMenu = 'Stop Push';
  rsStopAction = 'Stop';
  rsStoppingPush = 'Stopping the push...';
  rsPushStopped = 'The push was stopped';
  rsPushStoppedDetail = 'The server may have taken it already; a fetch shows whether it did.';
  rsPushNoVerifyMenu = 'Push Without Hooks';
  rsPushNoVerifyAction = 'Push Without Hooks';
  rsNoVerifyLfsTitle = 'Push Without Hooks';
  rsNoVerifyLfs = 'The pre-push hook uploads the Git LFS files too. Without it the remote ' +
    'gets the commits but not the files they point to, until a push with the hook runs.';
  rsPullAgain = 'Pull Again';
  rsPullOtherTitle = 'Another Branch Is Checked Out';
  { %s is the branch the pull failed on, then the one checked out now
    (twice). }
  rsPullOther = 'The pull that failed was of %s, and %s is checked out now. A pull now ' +
    'is one of %s, which also updates its submodules.';
  rsPullOtherAction = 'Pull %s';
  rsFetchAgain = 'Fetch Again';
  rsTryAgain = 'Try Again';
  rsCopyOutput = 'Copy Output';
  rsOutputCopied = 'Copied the output';
  rsFetched = 'Fetched';
  rsFetchedBehind = 'Fetched: %d commits to pull';
  rsFetchedBehindOne = 'Fetched: 1 commit to pull';
  rsPulled = 'Pulled';
  rsPulledSubmodulesFailed = '%s, but the submodules it moved could not be updated';
  rsPulledOne = 'Pulled 1 commit into %s';
  rsPulledCount = 'Pulled %d commits into %s';
  rsPulledNothing = 'Pulled: %s was up to date';
  rsPushed = 'Pushed %d commits on %s';
  rsPushedOne = 'Pushed 1 commit on %s';
  rsPushedBranch = 'Pushed %s';
  rsFetchFailed = 'The fetch failed';
  rsGitPullFailed = 'The pull failed';
  rsPushFailed = 'The push failed';
  rsPullDivergedTitle = 'The Branch Has Diverged';
  rsPullDiverged = 'The branch and its upstream both have commits the other lacks.' +
    LineEnding + LineEnding + 'Merge keeps both histories as they are and joins them with a ' +
    'merge commit. Rebase puts your commits on top of the upstream''s, one line of history ' +
    'without a merge commit, your commits rewritten.';
  rsPullAlways = 'Always do this in this repository';
  rsPullRewrittenTitle = 'The Branch Was Rewritten';
  rsPullRewrittenOne = '%s was rewritten here (rebased or amended) since it was pushed, ' +
    'and %s still has the commit it replaced. A pull brings that commit back. A force ' +
    'push puts the branch''s commits in its place instead; if someone pushed since the ' +
    'last fetch, it is refused (--force-with-lease).';
  rsPullRewritten = '%s was rewritten here (rebased or amended) since it was pushed, ' +
    'and the %d commits it replaced are still on %s. A pull brings them back. A force ' +
    'push puts the branch''s commits in their place instead; if someone pushed since the ' +
    'last fetch, it is refused (--force-with-lease).';
  rsPullAnywayAction = 'Pull Anyway';
  rsMergeAction = 'Merge';
  rsRebaseAction = 'Rebase';
  rsPushRejectedTitle = 'The Push Was Rejected';
  rsPushRejected = 'The remote has commits the branch does not have yet. Pull them first?';
  rsPushRejectedDiverged = '%s has %d commits the branch lacks. Pull them in?';
  rsPushRejectedDivergedOne = '%s has a commit the branch lacks. Pull it in?';
  rsPushRejectedForce = 'If the branch was rewritten (rebased or amended) after it was ' +
    'pushed, force the push instead, which puts the branch''s commits in their place.';
  rsPullAction = 'Pull';
  rsForcePushMenu = 'Force Push (with &Lease)...';
  rsForcePushItem = 'Force Push';
  rsForcePushDetail = 'replaces ↓%d';
  rsForcePushAction = 'Force Push';
  rsForcePushTitle = 'Force Push';
  rsForceAsk = 'Force push %s over %s? The %d commits %s has that the branch lacks are ' +
    'taken off it. If someone pushed since the last fetch, the push is refused (--force-with-lease).';
  rsForceAskOne = 'Force push %s over %s? The commit %s has that the branch lacks is ' +
    'taken off it. If someone pushed since the last fetch, the push is refused (--force-with-lease).';
  rsForceNoUpstream = '%s has no upstream to force a push over';
  rsForcePushing = 'Force pushing...';
  rsNoticeForcePushing = 'Force pushing';
  rsForcePushed = 'Force pushed %s';
  rsForceStaleTitle = 'The Remote Has Moved';
  rsForceStale = '%s has commits pushed since the last fetch, which the forced push would ' +
    'lose. Fetch them first, to see what they are?';
  rsForceUnseenTitle = 'The Remote Has Commits Not Taken In';
  rsForceUnseen = '%s has commits that were fetched but were never in the branch, ' +
    'someone else''s work maybe, which the forced push would lose. Pull them in first?';
  rsGitTooOld = 'git %s is older than %d.%d';
  rsSettingsReset = 'Your settings were reset';
  rsSettingsDamaged = 'A settings file could not be read';
  rsSettingsDamagedDetail = '%0:s is not valid JSON, so what it holds starts from the defaults. Its text is kept as a copy named with %1:s at the end, in %2:s.';
  rsSettingsResetDetail = 'Gittan now keeps its settings in settings.json and state.json, and does not read the gittan.ini of earlier builds. Pick your options again in Settings; the old file is still in %s.';
  rsGitTooOldDetail = 'Gittan needs git %d.%d or later, and some of what it does fails with ' +
    'this one (%s). Update git, or set a newer one in Settings > Tools.';
  rsPushingTo = 'Pushing %s to %s...';
  rsPushingTags = 'Pushing the tags to %s...';
  rsNoticePushingTo = 'Pushing %s to %s';
  rsTheTags = 'the tags';
  rsNoticeDeletingOn = 'Deleting %s on %s';
  rsPushedBranchTo = 'Pushed %s to %s, which it now tracks';
  rsUpstreamDetached = 'HEAD is on no branch';
  rsPushedTag = 'Pushed the tag %s to %s';
  rsPushedTags = 'Pushed the tags to %s';
  rsDeletedRemoteTag = 'Deleted the tag %s on %s';
  rsNoRemote = 'The repository has no remote';
  rsCaShow = 'Show Commit';
  rsCaCompare = 'Compare with Working Tree';
  rsCaCompareAdds = 'Show What %s Adds to %s';
  rsCaGraphBranches = 'Branches in the Graph';
  rsCaGraphHide = 'Hide %s';
  rsCaGraphOnly = 'Show Only %s';
  rsCaGraphAll = 'Show Every Branch';
  rsGraphOnlyChip = 'Only %s';
  rsGraphHiddenChip = '%d Hidden';
  rsGraphFilterFailed = 'The graph''s branches could not be set';
  rsGraphRefBusy = 'Finish what git is in the middle of, or wait for the job, first';
  rsGraphRefUpToDate = '%s already has every commit of %s';
  rsGraphRefForwarded = 'Moved %s forward to %s';
  rsGraphRefApartTitle = 'Branches Gone Apart';
  rsGraphRefApart = '%s and %s have gone apart: each has commits the other lacks. ' +
    'Rebase %s onto %s, or merge %s into it?';
  rsGraphRefRebase = 'Rebase...';
  rsGraphRefMerge = 'Merge...';
  rsCaBrowse = 'Browse Files...';
  rsCaPatch = 'Create Patch...';
  rsCaArchive = 'Export Files as Archive...';
  rsArchiveTitle = 'Export Files as Archive';
  rsArchiveFilter = 'Zip archive (*.zip)|*.zip|Compressed tar archive (*.tar.gz)|*.tar.gz';
  rsArchiveWritten = 'Wrote %s';
  rsArchiveFailed = 'Could not write the archive';
  rsArchiveReplace = '%s exists already. Replace it?';
  rsArchiveReplaceAction = 'Replace';
  rsCaNoteAdd = 'Add Note...';
  rsCaNoteEdit = 'Edit Note...';
  rsNoteSaved = 'Saved the note on %s';
  rsNoteRemoved = 'Removed the note from %s';
  rsNoteFailed = 'Could not write the note';
  rsIssueTrackerItem = 'Issue Trac&ker...';
  rsIssueTrackerTitle = 'Issue Tracker';
  rsIssueTrackerNote = 'References to issues in commit messages become links in the ' +
    'commit''s card. The address has %BUGID% where the issue''s id goes. The regular ' +
    'expression finds the references; its first group is the id. With a second ' +
    'expression the first finds each reference ("Fixes #12 and #13") and the second the ' +
    'ids within it. Kept in the repository''s config as bugtraq.url and bugtraq.logregex, ' +
    'which other git clients read too; leave everything empty to take it out.';
  rsIssueTrackerRepoNote = ' While these are empty, .gittan/repo.toml''s tracker is used: ' +
    '%s. Its [issues] table is the repository''s own, changed in that file.';
  rsIssueTrackerUrl = 'Address of an issue';
  rsIssueTrackerRegex = 'Regular expression';
  rsIssueTrackerIdRegex = 'Expression for the ids within a reference (optional)';
  rsIssueTrackerSaved = 'Issue tracker saved';
  rsRepoIssuesUntrusted = 'This repository''s .gittan/repo.toml names an issue tracker';
  rsRepoIssuesUntrustedDetail = 'Its expression is used to link issues in commit messages once you allow it, ' +
    'since an expression from a clone could make Gittan hang.';
  rsRepoIssuesUse = 'Use It';
  rsWebItem = 'Allow &Web Content';
  rsWebAsk = 'This repository shows images from the web';
  rsWebAskFile = 'This file shows images from the web';
  rsWebAskMore = '%s and %d more';
  rsWebAllow = 'Allow';
  rsWebDeny = 'Don''t Allow';
  rsIssueTrackerFailed = 'Could not save the issue tracker';
  rsIssueNoAddress = 'No address is set for issue %s: Repository > Issue Tracker...';
  rsIssueNeedsRegex = 'An expression for the ids needs the regular expression that finds ' +
    'the references.';
  rsIssueBadRegex = 'That is no regular expression: %s';
  rsCaPatchSeries = 'Create Patch Series with Marked %s...';
  rsBrowseTitle = 'Files at %s';
  rsCaMark = 'Mark for Comparison';
  rsCaUnmark = 'Unmark';
  rsCaCompareMarked = 'Compare with Marked %s';
  rsCaSummarize = '✦ Summarize Changes Since This Commit';
  rsCaSummarizeMarked = '✦ Summarize Changes Between This and Marked %s';
  rsCaSwitch = 'Switch to %s';
  rsCaBranch = 'Create Branch Here...';
  rsCaTag = 'Create Tag Here...';
  rsUndoItem = 'Undo %s';
  rsRedoItem = 'Redo %s';
  rsUndoNone = 'Undo';
  rsRedoNone = 'Redo';
  rsUndid = 'Undid %s';
  rsRedid = 'Redid %s';
  rsUndoBusy = 'Finish what git is in the middle of first';
  rsUndoFailed = 'Could not undo';
  rsRedoFailed = 'Could not redo';
  rsUndoPushedTitle = 'Undo';
  rsUndoPushedAsk = 'Undo %s? %s has the commits it takes off %s, so the branch ' +
    'will be behind it and the next push replaces them.';
  rsUndoAction = 'Undo';
  rsUndoChanged = 'The branches changed meanwhile; Refresh and try again';
  rsCaMerge = 'Merge %s into %s';
  rsCaDropInHead = '%s is already in %s';
  rsCaCherryPick = 'Cherry-pick into %s';
  rsCaRevert = 'Revert Commit';
  rsCaReset = 'Reset %s to Here';
  rsCaResetSoft = 'Soft: keep the changes staged...';
  rsCaResetMixed = 'Mixed: keep the changes in the files...';
  rsCaResetHard = 'Hard: discard all changes...';
  rsCaBranchTitle = 'Create Branch';
  rsAskBadBranch = 'Not a branch name git takes: no spaces, "..", "~", "^", ":" or "?".';
  rsAskBranchTaken = 'A branch named %s exists.';
  rsAskBadTag = 'Not a tag name git takes: no spaces, "..", "~", "^", ":" or "?".';
  rsAskTagTaken = 'A tag named %s exists.';
  rsAskPathTaken = 'Something is at %s already.';
  rsAskNoSuchRef = 'git knows no commit named %s.';
  rsCaTagAction = 'Create Tag';
  rsCaBranchAction = 'Create Branch';
  rsStashAction = 'Stash';
  rsWtAddAction = 'Add Worktree';
  rsCompareAction = 'Compare';
  rsMoveAction = 'Move';
  rsCaBranchPrompt = 'Name of the new branch at %s';
  rsCaTagTitle = 'Create Tag';
  rsCaTagPrompt = 'Name of the tag on %s';
  rsCaTagMessage = 'Message (optional, makes it annotated)';
  rsCaResetTitle = 'Reset';
  rsCaResetAsk = 'Move %s to %s? The commits after it leave the branch.';
  rsCaResetForwardAsk = 'Move %s forward to %s? No commit leaves the branch.';
  rsCaResetAwayAsk = 'Move %s to %s? The commits it has that %1:s lacks leave the branch.';
  rsCaResetSoftAsk = 'Their changes stay staged.';
  rsCaResetMixedAsk = 'Their changes stay in the files, unstaged.';
  rsCaResetHardAsk = 'Their changes and every uncommitted change to a tracked file are lost.';
  rsCaResetForwardHardAsk = 'Every uncommitted change to a tracked file is lost.';
  rsCaResetAction = 'Reset';
  rsCaBranched = 'Created and switched to %s';
  rsCaTagged = 'Tagged %s as %s';
  rsCaMerged = 'Merged %s';
  rsCaPicked = 'Cherry-picked %s';
  rsCaReverted = 'Reverted %s';
  rsCaWasReset = 'Reset %s to %s';
  rsCaConflicts = 'Stopped with conflicts: resolve them, then continue';
  rsCaRebase = 'Rebase Interactively from Here...';
  rsCaReword = 'Reword Message...';
  rsCaDrop = 'Drop Commit...';
  rsRwHint = 'The commit gets this message, and it and every commit after it on %s are made ' +
    'again with new ids. Uncommitted changes are put aside and back.';
  rsRwPushed = 'It is already pushed, so the next push must be forced.';
  rsDcTitle = 'Drop Commit';
  rsDcAsk = 'Drop %s "%s" from %s? What it changed goes from every commit after it too, ' +
    'and they are made again with new ids. Uncommitted changes stay.';
  rsDcAskLast = 'Drop %s "%s" from %s? What it changed goes with it; uncommitted changes stay.';
  rsDcAction = 'Drop';
  rsCaFixup = 'Fixup with the Included Files';
  rsFixupCommitted = 'Committed a fixup of %s';
  rsFixupFold = 'Fold It In...';
  rsCaBisect = 'Bisect';
  rsCaBisectStartGood = 'Start Bisect: This Is Good, %s Is Bad';
  rsCaBisectStartBad = 'Start Bisect: This Is Bad';
  rsCaBisectGood = 'Mark as Good';
  rsCaBisectBad = 'Mark as Bad';
  rsCaBisectSkip = 'Skip: cannot be tested';
  rsCaBisectEnd = 'End Bisect';
  rsBisectGood = 'Good';
  rsBisectBad = 'Bad';
  rsBisectSkip = 'Skip';
  rsBisectShow = 'Show Commit';
  rsBisectEnd = 'End Bisect';
  rsBisectWaitBoth = 'Bisecting: mark a commit with the problem as bad and one from before it as good, in the commit graph, or the one checked out here.';
  rsBisectWaitGood = 'Bisecting: %s is bad. Mark a commit from before the problem as good, in the commit graph, or the one checked out here.';
  rsBisectWaitBad = 'Bisecting: mark a commit with the problem as bad, in the commit graph, or the one checked out here.';
  rsBisectTest = 'Test %s, the commit checked out, then mark it Good or Bad, or Skip it when it cannot be tested. %d commits are left to test, about %d steps.';
  rsBisectTestLast = 'Test %s, the commit checked out, then mark it Good or Bad, or Skip it when it cannot be tested. It is the last one left to test.';
  rsBisectFound = '%s is the first bad commit: %s';
  rsBisectSuspects = 'Only skipped commits are left to test: the first bad commit is one of %s.';
  rsBisectOnlySkipped = 'The bisect cannot narrow it down further';
  rsBisectStarted = 'Started bisecting';
  rsBisectMarkedGood = 'Marked %s as good';
  rsBisectMarkedBad = 'Marked %s as bad';
  rsBisectSkipped = 'Skipped %s';
  rsBisectEnded = 'Ended the bisect, back on %s';
  rsBisectEndedDetached = 'Ended the bisect';
  rsRebaseChoose = 'Choose Commits...';
  rsRiTitleFrom = 'Commits of %s after %s';
  rsRiNothing = '%s has no commits after %s: nothing to rewrite';
  rsRiMerges = 'The commits of %s since %s include a merge commit, which an interactive rebase would flatten.';
  rsRiPushed = '%d of these commits are already pushed, so the next push must be forced.';
  rsRiPushedOne = 'One of these commits is already pushed, so the next push must be forced.';
  rsRiDone = 'Rebased %s';
  rsRiStopped = 'The rebase stopped';
  rsRebaseStoppedAt = 'Stopped at %s to edit it: change the files, then Continue amends them into it';
  rsRebaseEditNote = 'Stopped at %s to edit it. Continue amends the changes into it and goes on.';
  rsCaFailed = 'Git refused';
  rsSwitched = 'Switched to %s';
  rsSwitchedAlong = 'Switched to %s with your changes';
  rsStashedSwitched = 'Stashed your changes and switched to %s';
  rsSwitchFailed = 'Could not switch to %s';
  rsSwitchBlockedTitle = 'Local Changes';
  rsSwitchBlocked = 'Your changes to these files would be overwritten by switching to %s:';
  rsSwitchMore = 'and %d more';
  rsStashAndSwitch = 'Stash and Switch';
  rsBringChanges = 'Bring Changes Along';
  rsStashMessage = 'Gittan: before switching to %s';
  rsStashFailed = 'Could not stash the changes';
  rsStashKept = 'Your changes are in the stash.';
  rsBmNew = 'New Branch...';
  rsBmGone = 'Delete Gone Branches...';
  rsBmNewPrompt = 'Name of the new branch, made at HEAD and switched to';
  rsBmSwitch = 'Switch to %s';
  rsBmMerge = 'Merge %s into %s';
  rsBmCompareSince = 'Show What %s Changed Since %s';
  rsBmCompareTree = 'Compare with Working Tree';
  rsBmSummarizeSince = '✦ Summarize What %s Changed Since %s';
  rsBmRebase = 'Rebase %s onto %s';
  rsBranchMenu = '&Branch';
  rsBmSwitchItem = '&Switch to Branch...';
  rsBmCommitMenu = 'Commit %s';
  rsGraphDragTip = 'Drag a commit onto %s to merge it.';
  rsGraphLoadFailed = 'Could not read the history';
  rsOpenFileFailed = 'Could not open %s';
  rsOpenFileGone = 'The file is no longer there.';
  rsBmCommitPick = 'Pick a Commit in the Graph...';
  rsBmNewItem = '&New Branch...';
  rsToBranchMoveIncludedItem = 'Move &Included Files to New Branch...';
  rsToBranchMoveChangesItem = 'Move Changes to New Branch...';
  rsToBranchMoveTitle = 'Move to New Branch';
  rsToBranchMoveNoteOne = 'The changes of %s are committed on a new branch and taken out of the work tree here. The other changes stay.';
  rsToBranchMoveNoteMany = 'The changes of %d files are committed on a new branch and taken out of the work tree here. The other changes stay.';
  rsToBranchMoveNamePrompt = 'Name of the new branch, made at HEAD';
  rsToBranchMoveMessagePrompt = 'Message of the commit there';
  rsToBranchMoveNoMessage = 'The commit needs a message.';
  rsToBranchMoveAction = 'Move';
  rsToBranchMoving = 'Moving to %s...';
  rsToBranchMoveFailed = 'Could not move the changes';
  rsToBranchMovedOne = 'Moved %s to %s';
  rsToBranchMovedMany = 'Moved %d files to %s';
  rsToBranchMoveSwitch = 'Switch to %s';
  rsToBranchMoveStayed = 'Committed on %s, and still there';
  rsToBranchMoveUnwritten = 'Moved to %s, but changes left out could not be written back';
  rsBmMergeItem = '&Merge into %s...';
  rsBmRebaseItem = '&Rebase %s onto...';
  rsBmCompareItem = 'Show What a Branch &Changed Since It Left %s...';
  rsBmCompareBackItem = 'Show What %s Changed Since It &Left...';
  rsBmCurrent = 'the Current Branch';
  rsBmMergeHeader = 'Merge into %s';
  rsBmRebaseHeader = 'Rebase %s onto';
  rsBmCompareHeader = 'Show what a branch changed since it left %s';
  rsBmCompareBackHeader = 'Show what %s changed since it left';
  rsBmMergeTitle = 'Merge';
  rsBmMergeAskForward = 'Merge %s into %s? It brings %d commits, and %s has none of its own ' +
    'since they parted, so it can move forward to %s with no merge commit.';
  rsBmMergeAskForwardOne = 'Merge %s into %s? It brings one commit, and %s has none of its own ' +
    'since they parted, so it can move forward to %s with no merge commit.';
  rsBmMergeAsk = 'Merge %s into %s? It brings %d commits since they parted, which a merge ' +
    'commit joins to those of %s.';
  rsBmMergeAskOne = 'Merge %s into %s? It brings one commit since they parted, which a merge ' +
    'commit joins to those of %s.';
  rsBmMergeSquashNote = 'Squash stages their changes for one commit of yours, written in the ' +
    'Commit section.';
  rsBmMergeNothing = '%s has no commits %s lacks: nothing to merge';
  rsBmMergeMoved = 'The checked-out branch changed while you were asked: nothing was merged';
  rsRiMoved = 'The checked-out branch changed while you were asked: nothing was rebased';
  rsCaResetMoved = 'The checked-out branch changed while you were asked: nothing was reset';
  rsBmFastForward = 'Fast-forward';
  rsBmMergeCommit = 'Merge Commit';
  rsBmSquash = 'Squash';
  rsBmSquashed = 'Squashed %s into %s: its changes are staged, ready to commit';
  rsBmRebaseTitle = 'Rebase';
  rsBmRebaseAsk = 'Rebase %s onto %s? Its %d commits since they parted are replayed on top of %s.';
  rsBmRebaseAskOne = 'Rebase %s onto %s? Its one commit since they parted is replayed on top of %s.';
  rsBmRebasePushed = '%d of them are already pushed, so the next push must be forced.';
  rsBmRebasePushedOne = 'One of them is already pushed, so the next push must be forced.';
  rsBmRebaseNothing = '%s has no commits since it left %s: nothing to rebase';
  rsBmRebased = 'Rebased %s onto %s';
  rsBmRename = 'Rename...';
  rsBmDelete = 'Delete...';
  rsBmDeleteRemote = 'Delete %s on the Remote...';
  rsBmRenameTitle = 'Rename Branch';
  rsBmRenameAction = 'Rename';
  rsBmRenamePrompt = 'New name for %s';
  rsBmRenamed = 'Renamed %s to %s';
  rsBmDeleteTitle = 'Delete Branch';
  rsBmDeleteAsk = 'Delete the branch %s?';
  rsBmNotMerged = '%s has commits that are in no other branch. Delete it anyway? ' +
    'Those commits are then only in the reflog.';
  rsBmDeleteAction = 'Delete';
  rsBmDeleted = 'Deleted %s';
  rsBmDeleteRemoteTitle = 'Delete on the Remote';
  rsBmDeleteRemoteAsk = 'Delete %s on the remote, for everyone who uses it?';
  rsBmGoneTitle = 'Delete Gone Branches';
  rsBmGoneAsk = 'Delete these %d branches, whose upstream was deleted on the remote?';
  rsBmGoneUnmerged = 'These %d have commits that are in no other branch. Delete them too?';
  rsBmGoneDeleted = 'Deleted %d branches';
  rsBmGoneDeletedOne = 'Deleted 1 branch';
  rsBmGoneFailed = 'Could not delete %d of the branches';
  rsBmUpstream = 'Set Upstream...';
  rsBmUpstreamItem = 'Set &Upstream of %s...';
  rsUpstreamHeader = 'Upstream of %s';
  rsUpstreamPush = 'Push to %s/%s';
  rsUpstreamStop = 'Stop Tracking %s';
  rsUpstreamTrack = 'Track a remote branch';
  rsUpstreamSet = '%s now tracks %s';
  rsUpstreamStopped = '%s tracks no upstream now';
  rsFilterUpstreams = 'Filter remote branches';
  rsTagsItem = '&Tags...';
  rsNewTagItem = 'New Tag at &HEAD...';
  rsPushTagsItem = 'Push All Tags';
  rsTags = 'Tags';
  rsNoTags = 'No tags';
  rsTagNewRow = 'New Tag at HEAD...';
  rsFilterTags = 'Filter tags';
  rsViewChip = 'View';
  rsViewChipHint = 'How the file is shown, and its history';
  rsFilterView = 'Filter';
  rsViewHeader = 'View';
  rsHistoryHeader = 'History';
  rsImageHeader = 'Image';
  rsFilterSubmodules = 'Filter submodules';
  rsSubmodulesHeader = 'Submodules';
  rsReflogItem = 'Re&flog...';
  rsWorktreesItem = '&Worktrees...';
  rsFlowMenu = 'Git &Flow';
  rsFlowFeature = 'Feature';
  rsFlowRelease = 'Release';
  rsFlowHotfix = 'Hotfix';
  rsFlowSetupItem = 'Set Up Git Flow...';
  rsFlowSettingsItem = 'Git Flow Settings...';
  rsFlowStartItem = 'Start %s...';
  rsFlowFinishItem = 'Finish %s %s...';
  rsFlowSetupTitle = 'Git Flow';
  rsFlowSetupNote = 'Features branch off the development branch and are merged back into it. ' +
    'Releases branch off it too, and hotfixes off the production branch; both are merged into ' +
    'the two branches and tagged. The setup goes in the repository''s config, where the ' +
    'git-flow command reads it too.';
  rsFlowMasterPrompt = 'Production branch';
  rsFlowDevelopPrompt = 'Development branch (made from the production branch if new)';
  rsFlowFeaturePrompt = 'Prefix of feature branches';
  rsFlowReleasePrompt = 'Prefix of release branches';
  rsFlowHotfixPrompt = 'Prefix of hotfix branches';
  rsFlowTagPrompt = 'Prefix of version tags (may be empty)';
  rsFlowSetupAction = 'Set Up';
  rsFlowSameBranch = 'The production and the development branch must be two branches.';
  rsFlowNoBranch = 'There is no branch %s.';
  rsFlowBadPrefix = 'Every kind of branch needs a prefix a branch name can start with.';
  rsFlowSamePrefix = 'Every kind of branch needs a prefix of its own.';
  rsFlowBadTagPrefix = 'A tag name cannot start with that.';
  rsFlowSetUp = 'Git flow is set up: %s for production, %s for development';
  rsFlowSetupFailed = 'Could not set up git flow';
  rsFlowTagTaken = 'The tag %s is there already.';
  rsFlowUnderWay = '%s is under way; finish it first';
  rsFlowStartTitle = 'Start %s';
  rsFlowStartPrompt = 'Name, after %s; the branch is made from %s and switched to';
  rsFlowStartTagNote = 'Finishing it tags the production branch with the name.';
  rsFlowStartTagNotePrefix = 'Finishing it tags the production branch with the name after %s.';
  rsFlowStartAction = 'Start';
  rsFlowStarted = 'Started %s from %s';
  rsFlowStartFailed = 'Could not start the branch';
  rsFlowIntoTwo = '%s and %s';
  rsFlowFinishTitle = 'Finish %s';
  rsFlowFinishFeature = 'Merge %s into %s and delete it? You end up on %s.';
  rsFlowFinishTagged = 'Merge %s into %s, tag %s as %s and delete the branch? You end up on %s.';
  rsFlowFinishAction = 'Finish';
  rsFlowTagMessage = '%s %s';
  rsFlowTagMessagePrompt = 'Message of the tag %s (empty for a plain tag)';
  rsFlowFinished = 'Finished %s: merged into %s';
  rsFlowFinishedTagged = 'Finished %s: merged into %s and tagged %s';
  rsFlowPushNote = 'Nothing is pushed yet: push %s, and the tag %s with Branch > Push Tags.';
  rsFlowConflicts = 'Merging %s into %s stopped with conflicts';
  rsFlowConflictsDetail = 'Resolve them and commit the merge, then finish %s again from ' +
    'Branch > Git Flow to go on.';
  rsFlowFinishFailed = 'Could not finish %s';
  rsWtHeader = 'Worktrees';
  rsWtAddRow = 'Add Worktree...';
  rsWtFilter = 'Filter worktrees';
  rsWtThisOne = 'this one';
  rsWtMain = 'the repository';
  rsWtLocked = 'locked';
  rsWtGone = 'folder is gone';
  rsWtBare = 'bare';
  rsWtDetached = 'at %s';
  rsWtOpen = 'Open in New Tab';
  rsWtLock = 'Lock';
  rsWtUnlock = 'Unlock';
  rsWtRemove = 'Remove...';
  rsWtPrune = 'Prune Worktrees';
  rsWtListFailed = 'Could not list the worktrees';
  rsWtFailed = 'Git refused';
  rsWtCannotOpen = '%s is not there to open';
  rsWtLockedNote = 'Locked %s';
  rsWtUnlockedNote = 'Unlocked %s';
  rsWtPruned = 'Pruned the worktrees whose folders are gone';
  rsWtAddTitle = 'Add Worktree';
  rsWtFolderPrompt = 'Folder of the new worktree';
  rsWtBranchPrompt = 'Branch (made if new, empty for one named after the folder)';
  rsWtFolderExists = '%s exists already.';
  rsWtAddFailed = 'Could not add the worktree';
  rsWtAdded = 'Added the worktree %s';
  rsWtRemoveTitle = 'Remove Worktree';
  rsWtRemoveAsk = 'Remove the worktree %s? Its folder, %s, is deleted. The branch stays.';
  rsWtRemoveForceAsk = 'The worktree %s cannot be removed as it is: %s' + LineEnding + LineEnding + 'Remove it anyway? Changes not committed there are lost.';
  rsWtRemoveAction = 'Remove';
  rsWtRemoveAnyway = 'Remove Anyway';
  rsWtRemoveOpen = '%s is open in a tab; close it first';
  rsWtRemoved = 'Removed the worktree %s';
  rsReflog = 'Where HEAD has been';
  rsNoReflog = 'The reflog is empty';
  rsReflogLost = 'only in the reflog';
  rsFilterReflog = 'Filter the reflog';
  rsTmCheckout = 'Check Out...';
  rsTmPush = 'Push to %s';
  rsTmCopy = 'Copy Name';
  rsTmDeleteRemote = 'Delete on %s...';
  rsTagCheckoutTitle = 'Check Out Tag';
  rsTagCheckoutAsk = 'Check out %s? HEAD is then on no branch, and commits made there ' +
    'belong to none. To work on from the tag, create a branch at it instead.';
  rsTagCheckoutAction = 'Check Out';
  rsCheckedOutDetached = 'Checked out %s: HEAD is on no branch';
  rsTagDeleteTitle = 'Delete Tag';
  rsTagDeleteAsk = 'Delete the tag %s here? The remotes keep theirs.';
  rsTagDeleted = 'Deleted the tag %s';
  rsTagDeleteRemoteAsk = 'Delete the tag %s on %s, for everyone who uses it? The local one stays.';
  rsStashMenu = '&Stash';
  rsStashAllItem = '&Stash Changes...';
  rsStashChosenItem = 'Stash &Included Files...';
  rsPopStashItem = '&Pop Latest Stash';
  rsApplyStashItem = '&Apply Latest Stash';
  rsStashListItem = 'Stas&hes...';
  rsStashes = 'Stashes';
  rsNoStashes = 'No stashes';
  rsStashNewRow = 'Stash Changes...';
  rsFilterStashes = 'Filter stashes';
  rsStashUntracked = 'with untracked files';
  rsStashTitle = 'Stash Changes';
  rsStashPrompt = 'A message for the stash of every change (may be left empty)';
  rsStashPromptChosen = 'A message for the stash of the %d included files (may be left empty)';
  rsStashed = 'Stashed the changes of %d files';
  rsStashedOne = 'Stashed the changes of 1 file';
  rsNothingToStash = 'Nothing to stash';
  rsSmApply = 'Apply';
  rsSmPop = 'Pop (Apply and Drop)';
  rsSmBranch = 'Create Branch from Stash...';
  rsSmCompare = 'Show the Stash';
  rsSmDrop = 'Drop...';
  rsStashApplied = 'Applied the stash: %s';
  rsStashPopped = 'Popped the stash: %s';
  rsStashApplyFailed = 'Could not apply the stash';
  rsStashConflictsTitle = 'The stash clashed with your changes';
  rsStashConflictsKept = 'The files are left in conflict, to resolve as after a merge. ' +
    'The stash is kept.';
  rsDropStashTitle = 'Drop Stash';
  rsDropStashAsk = 'Drop the stash "%s"? Its changes are then only in the reflog.';
  rsDropAction = 'Drop';
  rsStashDropped = 'Dropped the stash: %s';
  rsStashBranchTitle = 'Create Branch from Stash';
  rsStashBranchPrompt = 'Name of the branch, made where the stash was made and given its changes';
  rsStashBranched = 'Created %s from the stash and switched to it';
  rsVsStash = 'stash: %s';
  rsStashesHint = '%d stashes';
  rsStashHintOne = '1 stash';
  rsStashListHint = 'Click to list them';
  rsStashActionsHint = 'Apply, pop or drop the stash';
  rsDeletingRemote = 'Deleting %s...';
  rsDeletedRemote = 'Deleted %s on the remote';
  rsDeleteRemoteFailed = 'Could not delete %s on the remote';
  rsUseMine = 'Use Mine';
  rsUseTheirs = 'Use Theirs';
  rsMarkResolved = 'Mark Resolved';
  rsResolveMineItem = 'Resolve Using Mine';
  rsResolveTheirsItem = 'Resolve Using Theirs';
  rsMarkResolvedItem = 'Mark as Resolved';
  rsResolveTitle = 'Resolve the Conflict';
  rsResolveAsk = 'Replace %s with %s? Edits made to it since the conflict are lost.';
  rsResolveAction = 'Replace';
  rsSideMine = 'your version';
  rsSideTheirs = 'the incoming version';
  rsMarkResolvedTitle = 'Conflicts Left';
  rsMarkersLeft = '%s still has %d conflicts. Mark it resolved anyway?';
  rsResolved = 'Resolved %s';
  rsResolveFailed = 'Could not resolve %s: %s';
  rsResolveHere = 'Resolve &Conflict...';
  rsResolveBlockHint = 'Resolve this conflict.' + LineEnding +
    'Click to take mine, theirs or both';
  rsResolveBlockTitle = 'Conflict %d of %d';
  rsUseBothMineFirst = 'Use Both, Mine First';
  rsUseBothTheirsFirst = 'Use Both, Theirs First';
  rsResolvedBlock = 'Resolved the conflict at line %d of %s; %d left in the file';
  rsResolvedBlockOne = 'Resolved the conflict at line %d of %s; 1 left in the file';
  rsResolvedLast = 'Resolved the last conflict in %s and marked it resolved';
  rsResolveBlockFailed = 'Could not resolve the conflict: %s';
  rsOpenMerge = 'Merge Editor';
  rsMergeEditorItem = 'Open in &Merge Editor';
  rsMergeEditorPick = 'Open in Merge Editor';
  rsMergeMine = 'Mine';
  rsMergeTheirs = 'Theirs';
  rsMergePaneBase = 'Base';
  rsMergeResult = 'Result';
  rsMergeHeader = 'Conflict %d of %d';
  rsMergeNoLines = 'no lines';
  rsMergeEdited = 'edited by hand: the boxes are off until Reset';
  rsMergeResolvedCount = '%d of %d conflicts resolved';
  rsMergeAllMine = 'All Mine';
  rsMergeAllTheirs = 'All Theirs';
  rsMergeReset = 'Reset';
  rsMergeShowBase = 'Show Base';
  rsMergeHideBase = 'Hide Base';
  rsMergeSave = 'Save';
  rsMergeClose = 'Close';
  rsMergeNothing = 'Nothing to save: the result is the file as it is';
  rsMergeSaveFailed = 'Could not save the result: %s';
  rsMergeSaved = 'Saved the result to %s; %d conflicts left in the file';
  rsMergeSavedOne = 'Saved the result to %s; 1 conflict left in the file';
  rsMergeSaveAsk = 'Save the merge result of %s?';
  rsMergeChangedSaveAsk = '%s changed outside Gittan since the merge editor read it. ' +
    'Save the merge result over it?';
  rsMergeChangedAsk = '%s changed outside Gittan. Keep your choices in the merge editor, ' +
    'which Save then writes over the change, or read the file again?';
  rsMergeKeepChoices = 'Keep My Choices';
  rsMergeReadAgain = 'Read Again';
  rsConflictsInFile = '%d conflicts';
  rsConflictInFile = '1 conflict';
  rsConflictNoMarkers = 'no markers left';
  rsConflictGone = 'deleted';
  rsAllResolved = 'All conflicts resolved';
  rsAllResolvedCommit = 'All conflicts resolved: commit the merge';
  rsAllResolvedContinue = 'All conflicts resolved: continue %s';
  rsNounMerge = 'the merge';
  rsNounSquash = 'the squash merge';
  rsNounRebase = 'the rebase';
  rsNounCherryPick = 'the cherry-pick';
  rsNounRevert = 'the revert';
  rsNounPatches = 'applying the patches';
  rsContinueButton = 'Continue';
  rsSkipButton = 'Skip';
  rsAbortButton = 'Abort';
  rsCommitMergeButton = 'Commit Merge';
  rsContinueNote = 'Continue goes on with %s.';
  rsContinueFailed = 'Could not continue %s';
  rsContinueExtrasTitle = 'Other Changes';
  rsContinueExtrasAsk = 'Besides the resolved conflicts, these files have changes that ' +
    'Continue puts in the commit too:%s' + LineEnding + LineEnding +
    'To keep them out, cancel and put them away first, in a stash or with Discard.';
  rsContinueExtrasButton = 'Take Them Too';
  rsContinued = 'Finished %s';
  rsContinuedOn = 'Went on with %s';
  rsStoppedAgain = 'Stopped again with conflicts';
  rsSkipTitle = 'Skip the Commit';
  rsSkipAsk = 'Leave out the commit git stopped at, with its changes, and go on with the rest?';
  rsSkipped = 'Skipped the commit';
  rsSkipFailed = 'Could not skip the commit';
  rsAbortTitle = 'Abort';
  rsAbortAsk = 'Abort %s? The branch and the files go back to how they were before it started.';
  rsAborted = 'Aborted %s';
  rsAbortFailed = 'Could not abort %s';
  rsStrayRebaseNote = 'git is still rebasing %0:s, but HEAD is on %1:s. Abort takes %0:s back; ' +
    'Continue would make %0:s what %1:s is.';
  rsStrayAbortAsk = 'git is still rebasing %0:s, but HEAD is on %1:s.' + LineEnding + LineEnding +
    'Abort takes %0:s back to how it was before the rebase and checks it out again, ' +
    'the files with it; %1:s keeps its commits.' + LineEnding + LineEnding +
    'Forget the Rebase stays on %1:s and keeps the files as they are; git just stops rebasing.';
  rsQuitButton = 'Forget the Rebase';
  rsQuit = 'Forgot %s';
  rsQuitFailed = 'Could not forget %s';
  rsOperationOf = '%s %s';
  rsIdentityHint = 'Commits as %s <%s>%s. Click to change.';
  rsIdentityHintLocal = ' (this repository only)';
  rsIdentityHintSigns = ', signing with %s';
  rsCommitterLine = 'Commits as %s <%s>%s';
  rsCommitterNone = 'No name or e-mail to commit under: click to set them';
  rsTrustKeys = 'Trust %s''s keys';
  rsCaTrustKeys = 'Trust Signing Keys from %s';
  rsTrustAsking = 'Asking %s whose keys signed this commit...';
  rsTrustDone = 'Took %s''s word for the keys of %s: %d GPG, %d SSH. The commits are checked again.';
  rsTrustNothing = '%s lists no signing keys for %s.';
  rsTrustBusy = 'Keys are being fetched already.';
  rsIdentityNone = 'Git has no name or e-mail to commit under. Click to set them.';
  rsSubmodules = 'Submodules';
  rsSubmodulesNewer = '%d · %d behind';
  rsSubHintBehind = 'The remote''s %s has %s the recorded commit lacks.';
  rsSubHintAhead = 'The recorded commit is %s past the remote''s %s.';
  rsSubHintDiverged = 'The remote''s %s has %s the recorded commit lacks, and the recorded commit %s it lacks.';
  rsSubHintNotFetched = 'The remote''s %s has moved on to a commit not fetched here, so its new commits cannot be counted.';
  rsSubHintFailed = 'Could not ask the remote: %s';
  rsSubHintUpToDate = 'The recorded commit is where the remote''s %s is.';
  rsSubHintDefaultBranch = 'default branch';
  rsSubHintUpdate = 'Update brings the submodule to it.';
  rsOneCommit = '1 commit';
  rsCommitsCount = '%d commits';
  rsSubOpen = 'Open';
  rsSubUpdateAction = 'Update';
  rsSubmodulesMenu = 'Su&bmodules';
  rsSubUpdateAllItem = '&Update Submodules';
  rsSubSyncAllItem = '&Sync Submodule URLs';
  rsSubAddItem = '&Add Submodule...';
  rsSubUpdateItem = '&Update';
  rsSubSyncItem = '&Sync URL';
  rsSubOpenItem = '&Open as Repository';
  rsSubUpdateTitle = 'Update Submodules';
  rsSubUpdateMoved = 'These submodules are checked out at another commit than the one ' +
    'the repository records; Update checks out the recorded one:';
  rsSubUpdateMovedKeep = 'Their commits stay in them, and a branch checked out in one stays ' +
    'where it is.';
  rsSubUpdating = 'Updating %s...';
  rsSubUpdatingAll = 'Updating the submodules...';
  rsNoticeSubUpdating = 'Updating %s';
  rsNoticeSubUpdatingAll = 'Updating the submodules';
  rsSubUpdated = 'Updated %s';
  rsSubUpdatedAll = 'Updated the submodules';
  { %s is the paths of the submodules. }
  rsSubSkipped = 'Not updated, as the repository''s settings say not to: %s';
  rsSubStale = 'Not updated, as the repository or the submodule has been moved to another ' +
    'commit since the pull: %s';
  rsSubNotRedone = 'Already checked out, and what failed after the checkout before, such as ' +
    'a hook, was not run again: %s';
  rsSubNothingSafe = 'Nothing that was left can be done again safely: update it yourself.';
  rsSubUpdateUnread = 'Some of the submodules inside them could not be looked at, so one ' +
    'with commits of its own may not be told of here.';
  rsSubBusy = 'The submodules cannot be updated until what is running is done';
  rsSubUpdateFailed = 'The submodule update failed';
  rsLfsDownloadAction = 'Download';
  rsShowAsTextAction = 'Show as Text';
  rsShowAsBinaryAction = 'Show as Binary';
  rsCannotShowAsText = 'The file cannot be shown as text';
  rsLfsNotDownloaded = 'Not downloaded from Git LFS';
  rsLfsDownloading = 'Downloading %s from Git LFS...';
  rsNoticeLfsDownloading = 'Downloading %s from Git LFS';
  rsLfsDownloaded = 'Downloaded %s';
  rsLfsDownloadFailed = 'The Git LFS download failed';
  rsWaitingDropped = 'What waited for the background fetch was dropped, as the commit failed';
  rsComposeWaitingDropped = 'What waited for the background fetch was dropped, as Commit All ' +
    'stopped short';
  rsBranchWaitingDropped = 'The waiting pull or push was dropped, as another branch ' +
    'was checked out meanwhile';
  rsOfferBranchChanged = 'Nothing was pushed or pulled, as another branch was checked ' +
    'out since it was offered';
  rsWaitingForFetch = 'Waiting for the background fetch...';
  rsAlreadyWaiting = 'Another action is already waiting for the background fetch.';
  rsLfsMissingTitle = 'Git LFS is not installed';
  rsLfsMissingDetail = 'This repository keeps %d files in Git LFS. Without git-lfs they ' +
    'check out as small pointer files, and committing one would put its content in git ' +
    'itself. Install Git LFS, then run "git lfs install" once.';
  rsLfsGetAction = 'Get Git LFS';
  rsLfsNotSetUpTitle = 'Git LFS is not set up';
  rsLfsNotSetUpDetail = 'git-lfs is installed but "git lfs install" has not been run, so ' +
    'the %d files in Git LFS check out as pointer files and committing one would put its ' +
    'content in git itself. Set Up runs it: it adds the Git LFS filter to your global git ' +
    'config and its hooks to this repository.';
  rsLfsSetUpAction = 'Set Up';
  rsLfsPointersOne = '1 file from Git LFS is not downloaded';
  rsLfsPointers = '%d files from Git LFS are not downloaded';
  rsLfsPointersDetail = 'The work tree holds their pointers. Download All fetches them from ' +
    'the remote.';
  rsLfsPullAction = 'Download All';
  rsLfsPulling = 'Downloading the files from Git LFS...';
  rsNoticeLfsPulling = 'Downloading the files from Git LFS';
  rsLfsPulled = 'Downloaded the files from Git LFS';
  rsLfsInstalling = 'Setting up Git LFS...';
  rsNoticeLfsInstalling = 'Setting up Git LFS';
  rsLfsInstalled = 'Git LFS is set up';
  rsLfsInstallFailed = 'Setting up Git LFS failed';
  rsSubUpdateAgain = 'Update Again';
  rsSubSynced = 'Synced the URL of %s';
  rsSubSyncedAll = 'Synced the URLs of the submodules';
  rsSubSyncFailed = 'Could not sync the submodule URLs';
  rsSubAdding = 'Adding the submodule %s...';
  rsNoticeSubAdding = 'Adding the submodule %s';
  rsNoticeFetchingPull = 'Fetching pull request #%d';
  rsSubAddedOk = 'Added the submodule %s; commit it with .gitmodules';
  rsSubAddFailed = 'The submodule could not be added';
  rsSubNone = 'none';
  rsSubLeftBehind = 'behind the recorded commit';
  rsSubLeftBehindOne = '1 commit behind the recorded commit';
  rsSubLeftBehindCount = '%d commits behind the recorded commit';
  rsSubCatchUpPill = 'Catch Up';
  rsSubCatchUpHint = 'Checks out the commit this repository records for the submodule. ' +
    'That commit doesn''t change.';
  rsHintSubLeftBehind = 'Submodule checked out %s; Catch Up checks out the recorded one';
  rsSubCatchUpTitle = '%d submodules are behind the commits this repository records';
  rsSubCatchUpDetail = 'A pull or checkout left older commits checked out in them. ' +
    'Catch Up All checks out the recorded ones.';
  rsSubCatchUpAll = 'Catch Up All';
  rsSubCopied = 'Copied %s';
  rsHintSubmodule = 'Submodule moved %s; click to see the commits';
  rsAddToIgnore = 'Add to .&gitignore';
  rsAddToExclude = 'Add to .git/info/e&xclude';
  rsFileMoreMenu = 'More';
  rsIgnoreAdded = 'Added %s to %s';
  rsIgnoreFailed = 'Could not write %s';
  rsIgnoreAddedUntracked = 'Added %s to %s and stopped tracking %d files';
  rsIgnoreAddedUntrackedOne = 'Added %s to %s and stopped tracking %s';
  rsIgnoreNotUntracked = 'Added %s to .gitignore, but the files it matches could not be ' +
    'taken out of the index';
  rsLfsTrackMenu = 'Track with Git &LFS';
  rsLfsUntrackMenu = 'Stop Tracking with Git LFS';
  rsLfsTracked = 'Git LFS tracks %s now; files already committed move to it the next time ' +
    'they are committed';
  rsLfsUntracked = 'Git LFS no longer tracks %s; files committed from now on go into git ' +
    'itself';
  rsSave = '&Save';
  rsEditAction = 'Edit';
  rsSaveAction = 'Save';
  rsRevertAction = 'Revert';
  rsDontSave = 'Don''t Save';
  rsCancelButton = 'Cancel';
  rsSaveAsk = 'Save the changes to %s?';
  rsRevertAsk = 'Drop the changes to %s and load it from disk again?';
  rsSaved = 'Saved %s';
  rsSaveFailed = 'Could not save %s: %s';
  rsSaveNotRepoFile = 'it is a link now, or no longer one of the repository''s own files';
  rsSaveFailedAsk = 'Could not save %s. Try again, or drop the changes?';
  rsSaveAgain = 'Save Again';
  rsChangedOnDisk = 'changed on disk';
  rsDiscardChange = '&Discard Change';
  rsUndoDiscard = '&Undo Discard';
  rsLeaveOutItem = '&Leave Out of Commit';
  rsIncludeItem = '&Include in Commit';
  rsLeaveOutLinesItem = 'Leave Selected Lines Out of Commit';
  rsIncludeLinesItem = 'Include Selected Lines in Commit';
  rsLeftOutLines = 'Left %d changed lines of %s out of the commit';
  rsLeftOutLine = 'Left a changed line of %s out of the commit';
  rsIncludedLines = '%d changed lines of %s go into the commit';
  rsIncludedLine = 'A changed line of %s goes into the commit';
  rsRevertFile = 'Re&vert File...';
  rsUndoRevert = 'Undo Re&vert';
  rsCleanItem = 'C&lean...';
  rsCleaned = 'Deleted %d files and folders';
  rsCleanedOne = 'Deleted %s';
  rsCleanFailed = 'Could not clean';
  rsApplyPatchesItem = 'Appl&y Patches...';
  rsPatchFailed = 'Could not create the patches';
  rsPatchOnlyMerges = 'git makes no patches of merge commits, and there are only those.';
  rsPatchWritten = 'Wrote %s';
  rsPatchesWritten = 'Wrote %d patch files to %s';
  rsPatchCommitted = 'Committed the patch';
  rsPatchesCommitted = 'Committed %d patches';
  rsPatchApplied = 'Applied the patch to the work tree';
  rsPatchesApplied = 'Applied %d patches to the work tree';
  rsPatchAmConflicts = 'The patch stopped with conflicts: resolve them, then Continue in the ' +
    'Commit section';
  rsPatchConflicts = '%s went in with conflicts to resolve';
  rsPatchStopped = '%s does not apply: skip it or abort in the Commit section';
  rsPatchPartly = 'Applied %d of %d patches: %s does not apply';
  rsApplyFailed = 'Could not apply the patches';
  rsRevertChangesItem = 'Revert Changes...';
  rsFileHistoryItem = 'Show History';
  rsRevertTitle = 'Revert';
  rsRevertFilesAsk = 'Revert %s to how HEAD has it? Your changes are undone, and a new ' +
    'file is deleted. Changes > Undo Revert brings them back.';
  rsRevertFilesAction = 'Revert';
  rsRevertCount = '%d files in %s';
  rsReverted = 'Reverted %s';
  rsRevertFailed = 'Could not revert';
  rsRevertUndone = 'Brought back %s';
  rsRevertUndoFailed = 'Could not bring everything back: %s';
  rsMoveItem = 'Rename or Move...';
  rsMoveTitle = 'Rename or Move';
  rsMovePrompt = 'New path of %s, from the top of the repository';
  rsMoveBadPath = 'A path inside the repository, such as docs/notes.txt';
  rsMoved = 'Renamed %s to %s; the rename goes in with the next commit';
  rsMoveFailed = 'Could not rename %s';
  rsRemoveItem = 'Remove from Git...';
  rsRemoveTitle = 'Remove from Git';
  rsRemoveAsk = 'Take %s out of the repository? Stop Tracking keeps the file on disk, ' +
    'untracked from now on; Delete deletes it too. Either goes in with the next commit.';
  rsRemoveKeepAction = 'Stop Tracking';
  rsRemoveDeleteAction = 'Delete';
  rsUntracked = 'Stopped tracking %s; commit it to take it out of the repository';
  rsRemoved = 'Deleted %s; commit it to take it out of the repository';
  rsRemoveFailed = 'Could not remove %s';
  rsDiscardAction = 'Discard';
  rsKeepPill = 'Reviewed';
  rsKeepPillHint = 'Mark the change reviewed: it shows as plain code for the rest of ' +
    'the session. The file and the commit are not touched.';
  rsUnkeepPill = 'Not Reviewed';
  rsUnkeepPillHint = 'Show the change as a change again';
  rsUnkeepAction = 'Show %d Reviewed';
  rsKeptBlock = 'Marked the change at line %d of %s reviewed';
  rsUnkept = 'Shows the change at line %d of %s again';
  rsUnkeptAll = 'Shows every change of %s again';
  rsAbsorbItem = 'Put Change into Its Commit...';
  rsAbsorbPill = 'Put into Its Commit';
  rsAbsorbPillHint = 'Put the change into the commit of this branch that last changed these ' +
    'lines, as a fixup folded in at once';
  rsAbsorbTitle = 'Put into Its Commit';
  rsAbsorbAsk = 'Put the change at line %d of %s into %s "%s"?';
  rsAbsorbAskRewrites = 'The commits after it are rewritten; Branch > Undo takes it back.';
  rsAbsorbAction = 'Put';
  rsAbsorbCannot = 'The change at line %d of %s cannot be placed: %s.';
  rsAbsorbNoChanges = 'The ticked files have no changes to put into a commit';
  rsAbsorbDone = 'Put the changes into %d commits';
  rsAbsorbDoneOne = 'Put the change into "%s"';
  rsAbsorbFailed = 'Could not put the changes into their commits';
  rsLeaveOutPill = 'Leave Out of Commit';
  rsLeaveOutPillHint = 'Leave the change out of the next commit; it stays in the file';
  rsIncludePill = 'Include in Commit';
  rsIncludePillHint = 'Put the change back into the next commit';
  rsDiscardPillHint = 'Put the lines back as they were, after asking; ' +
    'Changes > Undo Discard brings them back';
  rsIncludeAllAction = 'Include All';
  rsBlockDiscardItem = 'Discard Change...';
  rsLeftOutBlock = 'Left the change at line %d of %s out of the commit';
  rsLeftOutFile = 'Left every change of %s out of the commit';
  rsIncludedBlock = 'The change at line %d of %s goes into the commit';
  rsIncludedAll = 'Every change of %s goes into the commit';
  rsDiscardAsk = 'Discard this change to %s?' + LineEnding +
    '%s. Changes > Undo Discard brings it back.';
  rsDiscardBackOne = 'The line goes back to how it is in %s';
  rsDiscardBackMany = 'The %d lines go back to how they are in %s';
  rsDiscarded = 'Discarded the change at line %d of %s';
  rsDiscardUndone = 'Put the change at line %d of %s back';
  rsDiscardFailed = 'Could not discard the change: %s';
  rsUndoDiscardFailed = 'Could not put the change back: %s';
  rsUnresolveFailed = 'The markers are back in %s, but git still counts it resolved: %s';
  rsGitignoreLexer = 'Gitignore';
  rsCopyPath = 'Copy &Path';
  rsCopyRelativePath = 'Copy &Relative Path';
  rsOpenInEditor = 'Open in &Editor';
  rsCopyBranch = 'Copy &Branch Name';
  rsCopyRepoPath = 'Copy Repository &Path';
  rsOpenTerminal = 'Open in &Terminal';
  rsPlainText = 'Plain text';
  rsNoLexers = 'No lexers found. Run "make lexlib" or set GITTAN_LEXLIB.';
  rsDiffLexer = 'Diff';
  rsBranches = 'Branches';
  rsRemoteBranches = 'Remote branches';
  rsBranchGone = 'deleted on remote';
  rsFilterBranches = 'Filter branches';
  rsVsBase = 'vs %s';
  rsVsSince = '%s since %s';
  rsRepoDiffTitle = 'Repository diff';
  rsChangedFiles = '%d changed files';
  rsOneChangedFile = '1 changed file';
  rsNoLongerChanged = '%s has no changes any more.';
  rsGapLines = '%d unchanged lines';
  rsGapLine = '1 unchanged line';
  rsGapDown = '↓ %d';
  rsGapUp = '↑ %d';
  rsGapAll = 'Show all';
  rsGapShow = 'Show';
  rsGapDownHint = 'Show the first %d of the hidden lines';
  rsGapUpHint = 'Show the last %d of the hidden lines';
  rsGapAllHint = 'Show all %d hidden lines';
  rsGapOneHint = 'Show the hidden line';
  rsPullNext = 'Next: %s  ↓';
  rsPullPrev = 'Previous: %s  ↑';
  rsSwitchBranchHint = 'Switch branch';
  rsBaseActionsHint = 'Merge or rebase';
  rsBlameActionsHint = 'Back to the working tree, or copy the commit id';
  rsBackToTree = 'Back to Working Tree';
  rsEndCompareHint = 'End the comparison: back to the working tree';
  rsCopyCommitId = 'Copy Commit ID';
  rsShowSummaryHint = 'Show the summary';
  rsShowConflictHint = 'Show the conflicted files';
  rsAheadHint = '%d commits not pushed yet';
  rsAheadOneHint = '1 commit not pushed yet';
  rsBehindHint = '%d commits not pulled yet';
  rsBehindOneHint = '1 commit not pulled yet';
  rsInSyncHint = 'Up to date with upstream';
  rsNoUpstreamHint = 'No upstream branch';
  rsNotOnRemoteHint = '%d commits on no remote yet';
  rsNotOnRemoteOneHint = '1 commit on no remote yet';
  { Under the status bar's transport: how the branch stands. }
  rsSyncAhead = '%d ahead of %s';
  rsSyncBehind = '%d behind %s';
  rsSyncBoth = '%d ahead, %d behind %s';
  rsSyncLevel = 'In sync with %s';
  rsSyncChecked = '%s · checked %s';
  rsSyncCheckedHint = 'The remote was last checked %s';
  { On Fetch in the list the row drops. }
  rsFetchCheckedDetail = 'checked %s';
  rsSyncUpstream = 'upstream';
  rsGraphHint = 'Click to pull, push or show the commit graph';
  rsOperationStep = '%s · %d of %d';
  rsResolveStep = 'Resolve %d conflicts';
  rsResolveOneStep = 'Resolve 1 conflict';
  rsUpToDateStep = 'Up to date';
  rsFetchStepHint = 'Fetch from the remote';
  rsPullStepHint = 'Click to pull them';
  rsPullFromStepHint = 'Click to pull them from %s';
  rsPullOneStepHint = 'Click to pull it';
  rsPullOneFromStepHint = 'Click to pull it from %s';
  rsPushStepHint = 'Click to push them';
  rsPushToStepHint = 'Click to push them to %s';
  rsPushOneStepHint = 'Click to push it';
  rsPushOneToStepHint = 'Click to push it to %s';
  rsPushNewBranchHint = 'Click to push the branch to the remote';
  rsDivergedHint = 'The branch and its upstream have both moved on';
  rsRewrittenHint = 'Rewritten since it was pushed (rebased or amended)';
  rsRewrittenReplacesOne = 'A force push replaces the 1 commit only the upstream has';
  rsRewrittenReplaces = 'A force push replaces the %d commits only the upstream has';
  rsForcePushStepHint = 'Click to force push (with lease)';
  rsForcePushToStepHint = 'Click to force push to %s (with lease)';
  rsAbortStepHint = 'Abort %s';
  rsSkipStepHint = 'Skip the commit %s stopped at';
  rsCommitGraph = 'Commit &Graph';
  rsPosition = 'Ln %d, Col %d';
  rsZoomStatus = '%d %%';
  rsZoomCode = 'Code zoom';
  rsZoomList = 'List zoom';
  rsZoomStatusHint = 'Click to change it, %s for actual size';
  rsPullHintTitle = '#%d %s';
  rsPullHintPassed = '%d checks passed';
  rsPullHintPassedOne = '1 check passed';
  rsPullHintFailed = '%d checks failing';
  rsPullHintFailedOne = '1 check failing';
  rsPullHintPending = '%d checks pending';
  rsPullHintPendingOne = '1 check pending';
  rsPullHintOpen = 'Click to compare with it or open it on %s';
  rsComparePull = 'Compare With This Pull Request';
  rsComparePullSince = 'Show Changes Since My Review';
  rsShowChecks = 'Show Failing Checks';
  rsVsPullSince = 'PR #%d since your review';
  rsSinceAsking = 'Asking %s what you reviewed…';
  rsSinceOffer = '#%d has changed since your review';
  rsSinceShow = 'Show Only What Is New';
  rsSinceNotReviewed = 'You have not reviewed #%d';
  rsSinceNothing = 'Nothing new in #%d since your review';
  rsSinceNothingDetail = 'Its commits are others, but what they change is the same.';
  rsSinceGone = 'The commit you reviewed is no longer on %s';
  rsSinceFailed = 'Could not tell what is new since your review';
  rsSinceGoneDetail = 'The whole pull request is shown.';
  rsSinceWithBase = 'What came from the base branch is shown too';
  rsSinceWithBaseDetail = 'Leaving it out needs git 2.38 or later.';
  rsSinceBaseMoved = 'What came from the base branch may be shown too';
  rsSinceBaseMovedDetail = 'The base branch was changed or rewritten after your review, and this clone does not know what it was then.';
  rsSinceBusy = 'Gittan is busy with something else: ask for what is new since your review again when it is done';
  rsSinceConflicts = 'What you reviewed conflicts with the new base in some files, whose old side shows the conflict:';
  rsCompareWorkingTree = 'Compare With the Working Tree';
  rsOpenPullOnForge = 'Open on %s';
  rsCopyPullLink = 'Copy Link';
  rsPullReviewHeader = 'Review';
  rsPullMergeHeader = 'Merge';
  rsPullApprove = 'Approve...';
  rsPullRequestChanges = 'Request Changes...';
  rsPullComment = 'Comment...';
  rsPullMerge = 'Merge...';
  rsPullSquash = 'Squash and Merge...';
  rsPullRebaseMerge = 'Rebase and Merge...';
  rsPullReady = 'Mark Ready for Review';
  rsPullApproveButton = 'Approve';
  rsPullRequestChangesButton = 'Request Changes';
  rsPullCommentButton = 'Comment';
  rsPullApproveTitle = 'Approve #%d';
  rsPullApprovePrompt = 'A comment with the approval (optional)';
  rsPullRequestChangesTitle = 'Request Changes on #%d';
  rsPullRequestChangesPrompt = 'What should change';
  rsPullCommentTitle = 'Comment on #%d';
  rsPullCommentPrompt = 'Comment';
  rsPullMergeTitle = 'Merge #%d';
  rsPullMergeAsk = 'Merge #%d "%s" into %s with a merge commit?';
  rsPullSquashAsk = 'Squash the commits of #%d "%s" into one on %s?';
  rsPullRebaseMergeAsk = 'Rebase the commits of #%d "%s" onto %s?';
  rsPullMergeAction = 'Merge';
  rsPositionOld = 'Ln %d (old), Col %d';
  rsReviewComments = 'Review &Comments';
  rsReviewResolved = 'Resolved';
  rsReviewOutdated = 'Outdated';
  rsReviewOnFile = 'On the file';
  rsReviewLine = 'On line %d';
  rsReviewLines = 'Lines %d–%d';
  rsReviewRemovedLine = 'On removed line %d';
  rsReviewWasLine = 'Was on line %d';
  rsReviewWasRemovedLine = 'Was on removed line %d';
  rsReviewBot = 'bot';
  rsReviewReplies = ' (+%d)';
  rsReviewSuggestion = 'Suggested change:';
  rsReviewLink = '%s ↗';
  rsReviewOpen = '%d open review threads';
  rsReviewOpenOne = '1 open review thread';
  rsReviewFailed = 'Could not fetch the review comments';
  rsConversation = 'Conversation of pull request #%d';
  rsReviewsCut = 'Pull request #%d has more review comments than Gittan reads; the rest are on the forge';
  rsTreeThreadOpen = ' · 1 open review thread';
  rsTreeThreadsOpen = ' · %d open review threads';
  rsTreeThreadsDone = ' · review comments, all resolved';

const
  { How far the editors and the lists zoom, in percent. }
  MinEditZoom = 60;
  MaxEditZoom = 400;
  MinListZoom = 80;
  MaxListZoom = 200;
  { The rows of the sidebar's pages (umain.repopage.inc). }
  navHome = 0;
  navGraph = 1;
  navRepository = 2;
  navCommands = 3;
  navFiles = 4;
  navPulls = 5;
  navProject = 6;
  { The tag of Automatic in the list of the kinds of project. }
  KindsAutomatic = -2;
  { The least the tree of changed files keeps of the tree panel, and the
    message box's height, which it shrinks to at least CommitMemoMin
    while the panel is short of room (FitCommitPanel) and which grows
    with a message of more lines up to CommitMemoMax, or a third of the
    tree panel (CommitMemoWanted); 96-DPI pixels. }
  MinFileTree = 80;
  CommitMemoHeight = 84;
  CommitMemoMin = 44;
  CommitMemoMax = 260;
  { Scrolling on past the bottom of a file goes to the next one, and
    past the top to the previous: the wheel delta the pull needs (120 is
    one notch of a mouse wheel, 8 one pixel of a trackpad on macOS), the
    quiet time after which a pull left half way is forgotten, and the
    pause that tells a new gesture from the momentum of the one that
    jumped. Milliseconds. }
  OverscrollNeeded = 600;
  OverscrollForget = 1200;
  OverscrollPause = 300;
  { How long a note in the status bar stays, and an error; seconds. }
  StatusNoteSeconds = 6;
  StatusErrorSeconds = 12;
  { How long a note stays in the banner, and one that offers an action. }
  BannerInfoSeconds = 8;
  BannerActionSeconds = 20;
  { How long the pull request data is kept before gh is asked again,
    while checks run and otherwise; ms. }
  PullPollPending = 30000;
  PullPollIdle = 300000;
  { How often the submodules' remotes are asked again; ms. }
  SubmodulePoll = 300000;
  ViewKeys = {$IFDEF DARWIN}[ssModifier, ssAlt]{$ELSE}[ssModifier, ssShift]{$ENDIF};
  rsReveal = {$IFDEF DARWIN}'Reveal in &Finder'{$ELSE}
    {$IFDEF WINDOWS}'Show in &Explorer'{$ELSE}'Show in &File Manager'{$ENDIF}{$ENDIF};
  rsEditCopy = '&Copy';
  rsEditSelectAll = 'Select &All';
  rsOpenOnForge = 'Open on &%s';
  rsOpenCommitOnForge = 'Open Co&mmit on %s';
  rsCopyForgeUrl = 'Copy %s &URL';
  rsOpenIssueOnForge = 'Open #%d on %s';
  rsShowCommit = 'Show Comm&it';
  rsCopyHash = 'Copy Commit &Hash';
  { Go > Code History in the editor menu, where H is Copy Commit Hash's. }
  rsEditHistory = 'Code Histor&y';
  { The forge's tool and its message. }
  rsForgeFailed = '%s: %s';
  rsFilterFiles = 'Fi&lter Files';
  rsMergeBase = '%s (Merge Base)';
  rsCompareSinceParted = 'Only What Changed Since They Parted';
  rsVsMergeBase = '%s (merge base)';
  rsConflictedFiles = '%d conflicted files';
  rsOneConflictedFile = '1 conflicted file';
  rsFilterHint = 'Filter files';
  rsKindModified = 'Modified';
  rsKindAdded = 'Added';
  rsKindDeleted = 'Deleted';
  rsKindRenamed = 'Renamed';
  rsKindUntracked = 'Untracked';
  rsKindConflict = 'Conflict';
  rsHintPartlyAdded = '%s · partly added with git add; Commit takes the whole file as ' +
    'shown, not only what git add took';
  rsPullRequests = 'Pull Re&quests';
  rsPullLoading = 'Loading...';
  rsNoPulls = 'No open pull requests';
  rsPullItem = '#%d %s';
  rsPullDraftItem = '#%d %s (draft)';
  rsVsPull = 'PR #%d';
  rsOpenPull = 'Open Pull Re&quest';
  rsCopyPullUrl = 'Copy Pull Request &URL';
  rsNewPullItem = 'Create &Pull Request...';
  rsNewPullAction = 'Create Pull Request';
  rsNewPullTitle = 'Create Pull Request';
  rsNewPullStep = 'New pull request';
  rsNewPullSince = '%d commits since #%d';
  rsNewPullSinceOne = '1 commit since #%d';
  rsNewPullStepHint = 'Click to open one on %s';
  rsNewPullPush = '%s is not on %s yet. Push it there first, then open the pull request ' +
    'on %s?';
  rsNewPullAhead = '%d commit(s) of %s are not pushed yet. Push them first, so the pull ' +
    'request holds them?';
  rsPushAndOpen = 'Push and Open';
  rsOpenAnyway = 'Open Anyway';
  rsNewPullOpening = 'Creating the pull request on %s…';
  rsNewPullCreated = 'Created pull request #%d';
  rsNewPullCreatedPlain = 'Created the pull request';
  rsNewPullFailed = 'Could not create the pull request on %s';
  rsNewPullRetry = 'Try Again';
  rsNewPullView = 'Open on %s';
  rsNewPullNoRemote = 'The repository has no remote to push %s to';
  rsNewPullHasOne = '%s already has pull request #%d';
  rsNewPullOtherHost = 'The remote %s is not on %s';
  rsNewPullLongBody = 'The description is too long to go along to %s; it is kept in the dialog';
  rsLfsLockItem = '&Lock File (Git LFS)';
  rsLfsUnlockItem = '&Unlock File';
  rsLfsForceUnlockItem = 'Force &Unlock (Locked by %s)...';
  rsLfsForceUnlockTitle = 'Force Unlock';
  rsLfsForceUnlockAsk = '%s is locked by %s. Take the lock away? Their changes to it ' +
    'can then not be pushed until they lock it again.';
  rsLfsForceUnlockAction = 'Force Unlock';
  rsLfsLockedBy = 'Locked by %s';
  rsLfsLocked = 'Locked %s';
  rsLfsUnlocked = 'Unlocked %s';
  rsLfsLocking = 'Locking %s...';
  rsLfsUnlocking = 'Unlocking %s...';
  rsNoticeLfsLocking = 'Locking %s';
  rsNoticeLfsUnlocking = 'Unlocking %s';
  rsLfsLockFailed = 'Could not lock %s';
  rsLfsUnlockFailed = 'Could not unlock %s';
  rsLfsLocksItem = 'Git LFS Loc&ks...';
  rsLfsLocksHeader = 'Git LFS locks';
  rsLfsNoLocks = 'No file is locked';
  rsLfsLockYou = 'you';
  rsLfsShowFile = 'Show File';
  rsLfsLockAction = 'Lock';
  rsLfsLockedCommitTitle = 'Locked Files';
  rsLfsLockedCommitOne = '%s is locked by %s. The commit can be made, but pushing it will ' +
    'be refused until the lock is given up.';
  rsLfsLockedCommitMany = '%d files are locked by others. The commit can be made, but ' +
    'pushing it will be refused until the locks are given up.';
  rsLfsLockedCommitLine = '%s (%s)';
  rsLfsLockedCommitMore = 'and %d more';
  rsCommitAnyway = 'Commit Anyway';
  rsLfsUnlockAction = 'Unlock';
  rsFilterLocks = 'Filter locks';
  rsFetchingPull = 'Fetching pull request #%d...';
  rsPullFailed = 'Could not fetch pull request #%d';
  rsFetchedPull = 'Fetched pull request #%d';
  { Bookmark kinds in the editor's second bookmark list, used only for the
    line backgrounds of a diff: an added line, a deleted one, a gap row
    standing for hidden lines, and a filler row of the side-by-side
    view. }
  bmAdded = 1;
  bmDeleted = 2;
  bmGap = 3;
  bmFiller = 4;
  { A legend row of the history view, and from bmHistoryBase on the
    rows of the history tinted by their commit: kind bmHistoryBase + the
    commit's index. }
  bmCommit = 5;
  { The lines of a conflict git left in a file: its marker lines, our
    side, the merge base and their side (see gittan.conflicts). }
  bmConflictMarker = 6;
  bmConflictOurs = 7;
  bmConflictBase = 8;
  bmConflictTheirs = 9;
  { An entry of the translation view that is fuzzy, and one that is not
    translated (see umain.translations.inc). }
  bmFuzzy = 10;
  bmUntranslated = 11;
  { An added and a deleted line left out of the commit (see
    umain.leaveout.inc). }
  bmLeftOutAdded = 12;
  bmLeftOutDeleted = 13;
  { A line the version shown in the time-lapse brought in, in the
    stronger tone of its commit: kind bmHistoryNew + the commit's hue. }
  bmHistoryNew = 50;
  bmHistoryBase = 100;
  { Tags of the editor's attribs that mark the words that differ inside
    an added or a deleted line. }
  tagWordAdded = 1;
  tagWordDeleted = 2;
  { The attribute that underlines the word under the mouse while Cmd is
    held, as a link to its definition. }
  tagHoverLink = 3;
  { The attributes of the history view: a legend row in bold and the
    plain text color, over the lexer's; a word that changed, shaded in
    its commit's tint (the commit in TagEx); the swatch of a legend row;
    and the italics of an older version or the strike-through of a
    removed line. }
  tagHistoryHeader = 4;
  tagHistoryWord = 5;
  tagHistorySwatch = 6;
  tagHistoryStyle = 7;
  { The context of an entry in the translation view, dimmed to the
    gutter's color (see umain.translations.inc). }
  tagPoContext = 8;
  { The gutter band of the blame (see umain.blame.inc), the width of its
    age column in characters and the most the author column takes. }
  gutterTagBlame = 100;
  { The band with the discard buttons (see umain.discard.inc), right of
    the editor's own bands, next to the text. }
  gutterTagDiscard = 101;
  { The band of the history view with the author's initial on every
    row (see umain.history.inc), next to the text, and its width in
    characters. }
  gutterTagInitial = 102;
  InitialCols = 3;
  BlameAgeCols = 5;
  BlameMaxAuthorCols = 20;
  { How long the mouse rests on a word before its definition is shown. }
  HoverPause = 600;
  { How long the mouse rests on a changed row before the pills show. }
  PillPause = 250;
  { Before the notice shows for a fetch, pull or push without a hook. }
  NoticeDelay = 1000;
  { How long a push may be silent before the seconds are counted, and
    before it can be stopped from the notice, in milliseconds. }
  PushSilentFrom = 10000;
  PushStopFrom = 60000;
  { How often the timer looks whether a background fetch is due. }
  AutoFetchCheck = 60000;
  { How long one parse may take before a lookup or the indexer gives up
    on it. }
  ParseTimeout = 3000;
  { How long typing pauses before the Markdown preview follows it. }
  MdPreviewPause = 300;
  { Row kinds in TGittanRow.Line. }
  rowGap = -1;
  rowFiller = -2;
  rowCommit = -3;
  rowMore = -4;
  { How many hidden lines a gap row's labels open at a time. }
  GapStep = 20;
  { What GapPartAt answers besides Ord of a TGapChip. }
  gapPartNone = -3;
  gapPartHeading = -2;
  gapPartRow = -1;
  { The smallest font of a painted gap row, in points. }
  MinGapFontSize = 8;
  { How many commits the history view shows at a time, and the line
    range that stands for the whole file (git clamps it to the end). }
  HistoryStep = 5;
  WholeFileLines = 1000000;

  { How often the watcher asks git whether the repository changed, and
    how often while another application is in front. }
  WatchInterval = 2000;
  WatchIdleInterval = 10000;
  { The choices of View > Context Lines. }
  ContextChoices: array[0..3] of integer = (1, 3, 5, 10);
  { Matches beyond this are not counted; the find bar says "10000+". }
  MaxMatches = 10000;

var
  { The words of each review not sent, and what they were for
    (PullWordsKey). }
  KeptWords: array of record
    Key, Words: string;
  end;
  { What was written for each pull request until it is open, so neither a
    refusal, Cancel nor the tab's closing loses it (KeptPullOf). }
  KeptPulls: array of record
    Key: string;
    Pull: TGittanNewPull;
    { It began with words that may not be the user's (FillNewPull). }
    Foreign: boolean;
  end;

function PullWordsKey(const ARepo: string; ANumber: integer;
  AAction: TGittanPullAction): string;
begin
  Result := Format('%s#%d#%d', [ARepo, ANumber, Ord(AAction)]);
end;

function KeptWordsOf(const AKey: string): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(KeptWords) do
    if KeptWords[i].Key = AKey then
      Exit(KeptWords[i].Words);
end;

{ Keeps AWords for AKey, or nothing for ''. }
procedure KeepWords(const AKey, AWords: string);
var
  i: integer;
begin
  i := 0;
  while (i < Length(KeptWords)) and (KeptWords[i].Key <> AKey) do
    Inc(i);
  if AWords = '' then
  begin
    if i < Length(KeptWords) then
      Delete(KeptWords, i, 1);
    Exit;
  end;
  if i = Length(KeptWords) then
    SetLength(KeptWords, i + 1);
  KeptWords[i].Key := AKey;
  KeptWords[i].Words := AWords;
end;

procedure PullActionSent(const ARepo: string; ANumber: integer; AAction: TGittanPullAction;
  const AWords: string);
var
  Key: string;
begin
  Key := PullWordsKey(ARepo, ANumber, AAction);
  if KeptWordsOf(Key) = AWords then
    KeepWords(Key, '');
end;

function AskPullAction(const APull: TGittanPullRequest; AAction: TGittanPullAction;
  const ARoot: string; out AWords: string): boolean;
var
  Title, Prompt, Button, Ask, Key: string;
begin
  Result := False;
  AWords := '';
  if PullActionIsReview(AAction) then
  begin
    case AAction of
      plApprove:
      begin
        Title := Format(rsPullApproveTitle, [APull.Number]);
        Prompt := rsPullApprovePrompt;
        Button := rsPullApproveButton;
      end;
      plRequestChanges:
      begin
        Title := Format(rsPullRequestChangesTitle, [APull.Number]);
        Prompt := rsPullRequestChangesPrompt;
        Button := rsPullRequestChangesButton;
      end;
      else
      begin
        Title := Format(rsPullCommentTitle, [APull.Number]);
        Prompt := rsPullCommentPrompt;
        Button := rsPullCommentButton;
      end;
    end;
    Key := PullWordsKey(HostedRepo(APull.Repo, APull.Url), APull.Number, AAction);
    AWords := KeptWordsOf(Key);
    Result := EditReview(Title, Prompt, Button, ARoot,
      (ARoot <> '') and (App.Settings.WebContentOf(ARoot) <> waDenied),
      AAction = plApprove, AWords);
    KeepWords(Key, AWords);
    Exit;
  end
  else if PullActionMerges(AAction) then
  begin
    case AAction of
      plMerge: Ask := rsPullMergeAsk;
      plSquash: Ask := rsPullSquashAsk;
      else
        Ask := rsPullRebaseMergeAsk;
    end;
    if AskDlg(Format(rsPullMergeTitle, [APull.Number]),
      Format(Ask, [APull.Number, APull.Title, APull.BaseRef]), mtConfirmation,
      [mrYes, rsPullMergeAction, 'IsDefault', mrCancel, rsCancelButton, 'IsCancel'], 0) <> mrYes then
      Exit;
  end;
  Result := True;
end;

{ A menu item under AParent, owned by AParent's menu, for the context
  menus that are filled as they open. }
function AddMenuItem(AParent: TMenuItem; const ACaption: string; ATag: integer;
  AEnabled: boolean; AOnClick: TNotifyEvent): TMenuItem;
begin
  Result := TMenuItem.Create(AParent.Owner);
  Result.Caption := ACaption;
  Result.Tag := ATag;
  Result.Enabled := AEnabled;
  Result.OnClick := AOnClick;
  AParent.Add(Result);
end;

{ TRepoFrame }

{ The place of AHash in ATrail, -1 when it is not there. }
function TrailIndex(const ATrail: TStringArray; const AHash: string): integer;
var
  i: integer;
begin
  Result := -1;
  if AHash = '' then
    Exit;
  for i := 0 to High(ATrail) do
    if ATrail[i] = AHash then
      Exit(i);
end;

{ TCommitMemo }

procedure TCommitMemo.InitializeWnd;
begin
  inherited InitializeWnd;
  {$IFDEF LCLCocoa}
  SetMemoPlaceholder(Handle, TextHint);
  { A text set before the field had its view is styled now. }
  if Owner is TRepoFrame then
    TRepoFrame(Owner).UpdateSubjectCount;
  {$ENDIF}
  {$IFDEF LCLWin32}
  FitMemoScrollBar(Self);
  {$ENDIF}
end;

{$IFDEF LCLCocoa}
procedure TCommitMemo.Resize;
begin
  inherited Resize;
  if HandleAllocated then
    PlaceMemoCorner(Handle);
end;
{$ENDIF}

{$IFDEF LCLWin32}
procedure TCommitMemo.Change;
begin
  inherited Change;
  FitMemoScrollBar(Self);
end;

procedure TCommitMemo.Resize;
begin
  inherited Resize;
  FitMemoScrollBar(Self);
end;
{$ENDIF}

{ TTreeView }

procedure TTreeView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  Node: TTreeNode;
begin
  if (Button = mbLeft) and Assigned(FOnStateClick) and (StateImages <> nil) then
  begin
    Node := GetNodeAt(X, Y);
    if (Node <> nil) and (Node.StateIndex >= 0) and
      (htOnStateIcon in GetHitTestInfoAt(X, Y)) then
    begin
      if not Focused and CanFocus then
        SetFocus;
      FOnStateClick(Self, Node);
      Exit;
    end;
  end;
  inherited MouseDown(Button, Shift, X, Y);
end;

{ In umain.actions.inc, which is included after Init. }
function ShortcutLabel(AShortCut: TShortCut): string; forward;

procedure TRepoFrame.Init(AWindow: TRepoWindow);
begin
  FWindow := AWindow;
  FRepoConfig := EmptyRepoConfig;
  FTitleBarHeight := FWindow.TitleBarHeight;
  FindAI;
  FTabSize := App.Settings.TabSize;
  if FTabSize <= 0 then
    FTabSize := DefaultTabSize;
  FChangeLines := TStringList.Create;
  FHotDiscard := -1;
  FHotRow := -1;
  FHotKeep := -1;
  FHotGapRow := -1;
  FHotGapChip := gapPartNone;
  FFramedBlock := -1;
  FHeaderUnkeep := -1;
  FAsTextPill := -1;
  FKeeps := TGittanKeeps.Create;
  FLeftOut := TGittanKeeps.Create;
  FHeaderInclude := -1;
  FRawChangeLines := TStringList.Create;
  FBlameCache := TStringList.Create;
  FBlameCache.CaseSensitive := True;
  FBlameZombies := TGittanJobReaper.Create;
  FSignCache := TGittanSignatureCache.Create;
  FNavHistory := TGittanNavHistory.Create;
  FUndoHistory := TGittanUndoHistory.Create;
  FLeftRemoteJobs := TFPList.Create;
  FCheckFiles := TStringList.Create;
  FCheckFiles.CaseSensitive := True;
  FCheckPaths := TStringList.Create;
  FPullSubRoots := TStringList.Create;
  FPullSubRoots.CaseSensitive := True;
  FPullSubSaved := TStringList.Create;
  FPullSubTitles := TStringList.Create;
  FPullSubDetails := TStringList.Create;
  Application.AddOnIdleHandler(@NavIdle);
  FDroppedCommits := TList.Create;
  FThreadFlips := TStringList.Create;
  FReviewMeasure := TBitmap.Create;
  FReviewMeasure.SetSize(1, 1);
  FReviewSegments := TFPObjectHashTable.Create(True);
  FReviewInk := THTMLLayoutCache.Create;
  FBlameCols := 12;
  FSideRatio := 0.5;
  FMdRatio := 0.5;
  { The editor comes from umain.lfm. The EControl adapter is not an IDE
    component, so it is created here. Gittan is a viewer, so the editor is
    read-only; ShowText and OpenFile lift that while they replace the text. }
  FAdapter := TATAdapterEControl.Create(Self);
  FAdapter.AddEditor(Edit);
  { Go to Definition waits for a parse through these (see WaitForParse). }
  FAdapter.OnParseBegin := @AdapterParseBegin;
  FAdapter.OnParseDone := @AdapterParseDone;
  SetupEditor(Edit);
  { The minimap shows where in the file the changes are: it paints the
    same line backgrounds as the text. }
  Edit.OptMinimapVisible := True;
  Edit.OptMinimapTooltipVisible := False;
  { A fixed, narrow minimap; the default takes a fifth of the editor. }
  Edit.OptMinimapCharWidth := 30;
  Edit.OnChangeCaretPos := @EditChangeCaretPos;
  Edit.OnChangeModified := @EditChangeModified;
  Edit.OnChange := @EditChange;
  { Scrolling on past the bottom pulls in the next file, and past the
    top the previous one; the pill that shows the pull is painted over
    the text (see EditMouseWheel). }
  Edit.OnDrawEditor := @EditDrawEditor;
  FOverscrollArmed := True;
  FOverscrollTimer := TTimer.Create(Self);
  FOverscrollTimer.Enabled := False;
  FOverscrollTimer.Interval := OverscrollForget;
  FOverscrollTimer.OnTimer := @OverscrollTimerTimer;
  FPullTimer := TTimer.Create(Self);
  FPullTimer.Enabled := False;
  FPullTimer.OnTimer := @PullTimerTimer;
  Application.AddOnActivateHandler(@AppActivate);
  Application.AddOnDeactivateHandler(@AppDeactivate);
  { The second editor shows the old side of the side-by-side view, left
    of the first, which then shows the new side. It has its own adapter,
    since an adapter parses one text. }
  FEditOld := TATSynEdit.Create(Self);
  FEditOld.Parent := EditorPanel;
  FEditOld.Align := alLeft;
  FEditOld.Width := EditorPanel.ClientWidth div 2;
  FEditOld.Visible := False;
  FEditOld.OptRulerVisible := False;
  FEditOld.OptUnprintedVisible := False;
  FEditOld.OptMinimapVisible := False;
  FEditOld.OnDrawEditor := @EditDrawEditor;
  FAdapterOld := TATAdapterEControl.Create(Self);
  FAdapterOld.AddEditor(FEditOld);
  FAdapterOld.OnParseBegin := @AdapterParseBegin;
  FAdapterOld.OnParseDone := @AdapterParseDone;
  SetupEditor(FEditOld);
  FSideSplitter := TSplitter.Create(Self);
  FSideSplitter.Parent := EditorPanel;
  FSideSplitter.Align := alLeft;
  FSideSplitter.Left := FEditOld.Width + 1;
  FSideSplitter.Visible := False;
  FSideSplitter.OnMoved := @SideSplitterMoved;
  EditorPanel.OnResize := @EditorPanelResize;

  { The status bar along the bottom; its parts answer clicks of their
    own (StatusPartClick). }
  FStatus := TGittanStatusBar.Create(Self);
  FStatus.Parent := Self;
  FStatus.Align := alBottom;
  FStatus.OnPartClick := @StatusPartClick;
  FStatus.PartHint[spBranch] := HintSwitch + ' ' + rsSwitchBranchHint;
  FStatus.PartHint[spPanel] := HintPanel + ' ' + rsPanelHint + LineEnding + rsPanelClickHint;
  FStatus.PartHint[spPanelMenu] := rsPanelMenuHint;

  FillTreeIcons(TreeImages);
  FileTree.Options := FileTree.Options + [tvoRightClickSelect];
  { The header names what the editor shows and holds the change
    navigator; it sits above the editor in the panel the two share with
    the summary. }
  FHeader := TGittanFileHeader.Create(Self);
  FHeader.Parent := EditorPanel;
  FHeader.Align := alTop;
  FHeader.Images := TreeImages;
  FHeader.Visible := False;
  FNav := FHeader.Nav;
  FNav.OnPrev := @MenuPrevChangeClick;
  FNav.OnNext := @MenuNextChangeClick;
  FHeader.ConflictNav.Suffix := rsConflictsSuffix;
  FHeader.ConflictNav.OnPrev := @MenuPrevConflictClick;
  FHeader.ConflictNav.OnNext := @MenuNextConflictClick;
  FHeader.OnAction := @HeaderAction;
  FHeader.OnToggle := @HeaderToggle;
  FHeader.OnMenu := @HeaderMenu;
  FHeader.OnLexer := @HeaderLexer;
  FHeader.SetMenu(rsViewChip, rsViewChipHint);
  UpdateChangeNav;
  { The banner sits over the header, hidden until something fails. }
  FBanner := TGittanBanner.Create(Self);
  FBanner.Parent := EditorPanel;
  FBanner.Top := 0;
  FBanner.Align := alTop;
  FBanner.Visible := False;
  FBanner.OnChange := @BannerChange;
  { The find bar sits under the header, above the editor. }
  FFindBar := TGittanFindBar.Create(Self);
  FFindBar.Parent := EditorPanel;
  FFindBar.Top := FHeader.Height;
  FFindBar.Align := alTop;
  FFindBar.Visible := False;
  FFindBar.OnSearch := @FindBarSearch;
  FFindBar.OnClose := @FindBarClose;
  { The symbol bar sits under the find bar. }
  FIndex := TGittanSymbolIndex.Create;
  FIndexQueue := TStringList.Create;
  FIndexTimer := TTimer.Create(Self);
  FIndexTimer.Enabled := False;
  FIndexTimer.Interval := ParseTimeout;
  FIndexTimer.OnTimer := @IndexTimerTimer;
  FHoverTimer := TTimer.Create(Self);
  FHoverTimer.Enabled := False;
  FHoverTimer.Interval := HoverPause;
  FHoverTimer.OnTimer := @HoverTimerTimer;
  { A file in the tree says what its badge means after a pause. }
  FTreeHintTimer := TTimer.Create(Self);
  FTreeHintTimer.Enabled := False;
  FTreeHintTimer.Interval := Application.HintPause;
  FTreeHintTimer.OnTimer := @TreeHintTimerTimer;
  FileTree.ShowHint := True;
  FileTree.OnMouseMove := @FileTreeMouseMove;
  FileTree.OnMouseLeave := @FileTreeMouseLeave;
  { Files with review comments get a speech bubble (umain.reviews.inc). }
  FileTree.OnAdvancedCustomDrawItem := @FileTreeAdvancedCustomDrawItem;
  FileTree.OnAdvancedCustomDraw := @FileTreeAdvancedCustomDraw;
  { The sections under the tree give it room for its rows. }
  FileTree.OnExpanded := @FileTreeFolded;
  FileTree.OnCollapsed := @FileTreeFolded;
  FSymbolBar := TGittanSymbolBar.Create(Self);
  FSymbolBar.Parent := EditorPanel;
  FSymbolBar.Top := FHeader.Height + FFindBar.Height;
  FSymbolBar.Align := alTop;
  FSymbolBar.Visible := False;
  FSymbolBar.OnPick := @SymbolBarPick;
  FSymbolBar.OnClose := @SymbolBarClose;
  FSymbolBar.OnVisibleChange := @TopRowVisibleChange;
  FHeader.AddHandlerOnVisibleChanged(@TopRowVisibleChange);
  { The time-lapse bar sits under the editor while a time-lapse plays. }
  FTimelapseBar := TGittanTimelapseBar.Create(Self);
  FTimelapseBar.Parent := EditorPanel;
  FTimelapseBar.Align := alBottom;
  FTimelapseBar.Visible := False;
  FTimelapseBar.OnColor := @TimelapseDotColor;
  FTimelapseBar.OnSeek := @TimelapseSeek;
  FTimelapseBar.OnPlay := @TimelapsePlay;
  FTimelapseTimer := TTimer.Create(Self);
  FTimelapseTimer.Enabled := False;
  FTimelapseTimer.OnTimer := @TimelapseTimerTimer;
  { The summary takes the editor's place until a file is picked. The
    scroll box gives it native scrolling; its resize keeps the summary at
    least as tall as the box, so the summary's background fills it. }
  FImageDiff := TGittanImageDiff.Create(Self);
  FImageDiff.Parent := EditorPanel;
  FImageDiff.Align := alClient;
  FImageDiff.OnModeChange := @ImageModeChange;
  FImageDiff.Visible := False;
  FBinaryView := TGittanBinaryView.Create(Self);
  FBinaryView.Parent := EditorPanel;
  FBinaryView.Align := alClient;
  FBinaryView.Visible := False;
  FMergeView := TGittanMergeView.Create(Self);
  FMergeView.Parent := EditorPanel;
  FMergeView.Align := alClient;
  FMergeView.Visible := False;
  FMergeView.SetKinds(bmConflictOurs, bmConflictTheirs, bmConflictBase, bmConflictMarker,
    bmFiller, bmGap);
  FMergeView.SetTexts(rsMergeMine, rsMergeTheirs, rsMergePaneBase, rsMergeResult, rsMergeHeader,
    rsMergeEdited, rsMergeResolvedCount, rsMergeNoLines);
  FMergeView.OnPicked := @MergeChanged;
  FMergeView.OnEdited := @MergeChanged;
  { The Markdown preview sits right of the editor, its splitter between
    them; both are created before the editor's alClient takes the rest. }
  FMdPreview := TGittanMarkdownPreview.Create(Self);
  FMdPreview.Parent := EditorPanel;
  FMdPreview.Align := alRight;
  FMdPreview.Width := EditorPanel.ClientWidth div 2;
  FMdPreview.Visible := False;
  FMdPreview.OnOpenFile := @MdPreviewOpenFile;
  FMdSplitter := TSplitter.Create(Self);
  FMdSplitter.Parent := EditorPanel;
  FMdSplitter.Align := alRight;
  FMdSplitter.Visible := False;
  FMdSplitter.OnMoved := @MdSplitterMoved;
  FMdTimer := TTimer.Create(Self);
  FMdTimer.Enabled := False;
  FMdTimer.Interval := MdPreviewPause;
  FMdTimer.OnTimer := @MdTimerTimer;
  FSummaryBox := TScrollBox.Create(Self);
  FSummaryBox.Parent := EditorPanel;
  FSummaryBox.Align := alClient;
  FSummaryBox.BorderStyle := bsNone;
  FSummaryBox.HorzScrollBar.Visible := False;
  FSummaryBox.OnResize := @SummaryBoxResize;
  FSummary := TGittanSummary.Create(Self);
  FSummary.Parent := FSummaryBox;
  FSummary.Images := TreeImages;
  FSummary.OnSelectFile := @SummarySelectFile;
  FSummary.OnContextFile := @SummaryContextFile;
  FSummary.OnBranchClick := @SummaryBranchClick;
  FSummary.OnBaseClick := @SummaryBaseClick;
  FSummary.OnSyncClick := @SummarySyncClick;
  FSummary.OnTotalsClick := @SummaryTotalsClick;
  FSummary.OnAction := @MenuSummarizeClick;
  FSummary.ShowHint := True;
  FSummary.OnBehindAction := @SummaryBehindAction;
  FSummary.OnBehindClick := @SummaryBehindClick;
  FSummary.OnOpenUrl := @SummaryOpenUrl;
  FSummary.OnIssueClick := @SummaryIssueClick;
  FSummary.OnFileExists := @RepoFileExists;
  FSummary.ForgeName := ForgeName;
  FSummary.OnReviewClick := @SummaryReviewClick;
  FSummary.OnSelectCommit := @SummarySelectCommit;
  FSummary.OnBackClick := @SummaryBackClick;
  FSummary.OnTrustClick := @SummaryTrustClick;
  FSummary.OnCommitStep := @SummaryCommitStep;
  FSummary.OnRowAction := @SummaryRowAction;
  FReadme := TGittanMarkdownPreview.Create(Self);
  FReadme.Visible := False;
  FReadme.Parent := FSummaryBox;
  FReadme.Align := alTop;
  FReadme.OnOpenFile := @MdPreviewOpenFile;
  FSummary.OnResize := @SummaryResize;
  { The branch list pops up over the form, under the branch. }
  FWebOffered := TStringList.Create;
  FWebOffered.CaseSensitive := True;
  FRevertUndo := TStringList.Create;
  FBranchNames := TStringList.Create;
  FBranchRefs := TStringList.Create;
  FGoneToDelete := TStringList.Create;
  FBranchMenu := TPopupMenu.Create(Self);
  FGoneBranches := TStringList.Create;
  FLfsLockable := TStringList.Create;
  FLfsLockable.Sorted := True;
  FZoomBox := TGittanZoomBox.Create(Self);
  FZoomBox.Parent := Self;
  FZoomBox.OnChange := @ZoomBoxChange;
  FBranchPopup := TGittanPopupList.Create(Self);
  FBranchPopup.Parent := Self;
  FBranchPopup.FilterHint := rsFilterBranches;
  FBranchPopup.OnPick := @BranchPopupPick;
  FBranchPopup.OnContext := @BranchContext;
  { The upstream list and the tag list drop from the status bar's
    branch. }
  FUpstreamRows := TStringList.Create;
  FUpstreamPopup := TGittanPopupList.Create(Self);
  FUpstreamPopup.Parent := Self;
  FUpstreamPopup.FilterHint := rsFilterUpstreams;
  FUpstreamPopup.OnPick := @UpstreamPopupPick;
  FTagMenu := TPopupMenu.Create(Self);
  FTagPopup := TGittanPopupList.Create(Self);
  FTagPopup.Parent := Self;
  FTagPopup.FilterHint := rsFilterTags;
  FTagPopup.OnPick := @TagPopupPick;
  FTagPopup.OnContext := @TagContext;
  FViewPopup := TGittanPopupList.Create(Self);
  FViewPopup.Parent := Self;
  FViewPopup.FilterHint := rsFilterView;
  FViewPopup.OnPick := @ViewPopupPick;
  FSubListPopup := TGittanPopupList.Create(Self);
  FSubListPopup.Parent := Self;
  FSubListPopup.FilterHint := rsFilterSubmodules;
  FSubListPopup.OnPick := @SubListPopupPick;
  FReflogMenu := TPopupMenu.Create(Self);
  FReflogPopup := TGittanPopupList.Create(Self);
  FReflogPopup.Parent := Self;
  FReflogPopup.FilterHint := rsFilterReflog;
  FReflogPopup.OnPick := @ReflogPopupPick;
  FReflogPopup.OnContext := @ReflogContext;
  { The stash list pops up under the status bar's stash chip. }
  FStashMenu := TPopupMenu.Create(Self);
  FStashPopup := TGittanPopupList.Create(Self);
  FStashPopup.Parent := Self;
  FStashPopup.FilterHint := rsFilterStashes;
  FStashPopup.OnPick := @StashPopupPick;
  FStashPopup.OnContext := @StashContext;
  FWorktreeMenu := TPopupMenu.Create(Self);
  FWorktreePopup := TGittanPopupList.Create(Self);
  FWorktreePopup.Parent := Self;
  FWorktreePopup.FilterHint := rsWtFilter;
  FWorktreePopup.OnPick := @WorktreePopupPick;
  FWorktreePopup.OnContext := @WorktreeContext;
  FPaletteNames := TStringList.Create;
  FPalettePopup := TGittanPopupList.Create(Self);
  FPalettePopup.Parent := Self;
  FPalettePopup.FilterHint := rsFilterPalette;
  FPalettePopup.OnPick := @PalettePopupPick;
  FPalettePopup.OnClose := @PalettePopupClose;
  FPaletteLeft := TGittanPaletteSide.Create(Self);
  FPaletteLeft.Parent := Self;
  FPaletteLeft.OnClick := @PaletteSideClick;
  FPalettePopup.AddKeeper(FPaletteLeft);
  FPaletteRight := TGittanPaletteSide.Create(Self);
  FPaletteRight.Parent := Self;
  FPaletteRight.OnClick := @PaletteSideClick;
  FPalettePopup.AddKeeper(FPaletteRight);
  { The Git LFS locks pop up under the status bar's branch, as the
    reflog does. }
  FLfsLocksMenu := TPopupMenu.Create(Self);
  FLfsLocksPopup := TGittanPopupList.Create(Self);
  FLfsLocksPopup.Parent := Self;
  FLfsLocksPopup.FilterHint := rsFilterLocks;
  FLfsLocksPopup.OnPick := @LfsLocksPopupPick;
  FLfsLocksPopup.OnContext := @LfsLocksContext;
  { The commit graph pops up in the middle of the form. }
  FGraph := TGittanCommitGraph.Create(Self);
  FGraph.Parent := Self;
  FGraph.OnPick := @GraphPick;
  FGraph.OnPickChanges := @GraphPickChanges;
  FGraph.OnPickStash := @GraphPickStash;
  FGraph.OnRefOpen := @GraphRefOpen;
  FGraph.OnBranchFilterClear := @GraphBranchFilterClear;
  FGraph.OnContext := @GraphContext;
  FGraph.OnTipDismiss := @GraphTipDismiss;
  FGraph.OnDrop := @GraphDrop;
  FGraph.OnMore := @GraphMore;
  FGraph.OnReload := @GraphReload;
  FGraph.OnPathCommits := @GraphPathCommits;
  FGraph.OnChangeCommits := @GraphChangeCommits;
  FCommitPopup := TPopupMenu.Create(Self);
  FPullCardPopup := TPopupMenu.Create(Self);
  FPullPopup := TGittanPopupList.Create(Self);
  FPullPopup.Parent := Self;
  FPullPopup.OnPick := @PullPopupPick;
  FReviewPopup := TGittanPopupList.Create(Self);
  FReviewPopup.Parent := Self;
  FReviewPopup.OnPick := @ReviewPopupPick;
  FPanelPopup := TGittanPopupList.Create(Self);
  FPanelPopup.Parent := Self;
  FPanelPopup.OnPick := @PanelPopupPick;
  FSyncPopup := TGittanPopupList.Create(Self);
  FSyncPopup.Parent := Self;
  FSyncPopup.OnPick := @SyncPopupPick;
  FSyntaxPopup := TGittanPopupList.Create(Self);
  FSyntaxPopup.Parent := Self;
  FSyntaxPopup.OnPick := @SyntaxPopupPick;
  FSyntaxPopupNames := TStringList.Create;
  FCompositionPopup := TGittanPopupList.Create(Self);
  FCompositionPopup.Parent := Self;
  FCompositionPopup.OnPick := @CompositionPopupPick;
  FBasePopup := TGittanPopupList.Create(Self);
  FBasePopup.Parent := Self;
  FBasePopup.OnPick := @BasePopupPick;
  FConflictPopup := TGittanPopupList.Create(Self);
  FConflictPopup.Parent := Self;
  FConflictPopup.OnPick := @ConflictPopupPick;
  { The pills beside the row the mouse is on in the discard band. }
  FDiscardPills := TGittanHoverPills.Create(Self);
  FDiscardPills.Parent := Self;
  FDiscardPills.OnPick := @DiscardPillsPick;
  FDiscardPills.OnLeave := @DiscardPillsLeave;
  FPillTimer := TTimer.Create(Self);
  FPillTimer.Enabled := False;
  FPillTimer.Interval := PillPause;
  FPillTimer.OnTimer := @PillTimerTimer;
  FResolveIndex := -1;
  FConflictAIItem := -1;
  { The welcome view shares the summary's box. }
  FCloneSubmodules := True;
  FWelcome := TGittanWelcome.Create(Self);
  FWelcome.Parent := FSummaryBox;
  FWelcome.Title := 'Gittan';
  FWelcome.Tagline := rsTagline;
  FWelcome.Shortcut := {$IFDEF DARWIN}'⇧⌘O'{$ELSE}'Ctrl+Shift+O'{$ENDIF};
  FWelcome.OnOpen := @WelcomeOpen;
  FWelcome.OnOpenRecent := @WelcomeOpenRecent;
  FWelcome.OnClone := @WelcomeClone;
  FWelcome.OnInit := @WelcomeInit;
  FWelcome.OnListMenu := @WelcomeListMenu;
  FWelcome.OnListChanged := @WelcomeListChanged;
  FWelcome.SetRepoList(App.RepoList);
  { The Repository page shares the box too; its links open as the
    summary's do. }
  FRepoPage := TGittanRepoPage.Create(Self);
  FRepoPage.Parent := FSummaryBox;
  FRepoPage.Visible := False;
  FRepoPage.OnOpenUrl := @SummaryOpenUrl;
  FRepoPage.OnEditRemotes := @RepoPageEditRemotes;
  FRepoPage.OnOpenTarget := @RepoPageOpenTarget;
  { And the Commands page, and the Files page. }
  SetupCommandPage;
  SetupFilesPage;
  SetupPullPage;
  SetupProjectPage;
  { So does the page of a submodule. }
  FSubPage := TGittanSubPage.Create(Self);
  FSubPage.Parent := FSummaryBox;
  FSubPage.Visible := False;
  FSubPage.OnOpenUrl := @SummaryOpenUrl;
  FSubPage.OnCopyCommit := @SubPageCopyCommit;
  { The notice over the form, with the same icon. }
  FNotice := TGittanNotice.Create(Self);
  FNotice.Parent := Self;
  FNotice.SetIcon(App.Icon);
  FNotice.OnButton := @NoticeButton;
  { An agent's answers: the same panel with the sparkle, kept until it
    is closed. }
  FAINotice := TGittanNotice.Create(Self);
  FAINotice.Parent := Self;
  FAINotice.Mark := nmSparkle;
  FAINotice.Sticky := True;
  FAINotice.OnButton := @AINoticeButton;
  FAINotice.OnLink := @AINoticeLink;
  FNoticeTimer := TTimer.Create(Self);
  FNoticeTimer.Enabled := False;
  FNoticeTimer.Interval := NoticeDelay;
  FNoticeTimer.OnTimer := @NoticeTimerTimer;
  FPushTimer := TTimer.Create(Self);
  FPushTimer.Enabled := False;
  FPushTimer.Interval := 1000;
  FPushTimer.OnTimer := @PushTimerTimer;
  FAutoFetchTimer := TTimer.Create(Self);
  FAutoFetchTimer.Interval := AutoFetchCheck;
  FAutoFetchTimer.OnTimer := @AutoFetchTimerTimer;
  ShowWelcome('');

  FRepo := TGittanRepo.Create;
  FSnapshots := TGittanSnapshots.Create;
  FDark := IsDarkMode;
  ApplyTheme;

  SetupTreeFilter;
  SetupRepoFiles;
  SetupSubmodules;
  SetupCommit;
  SetupTitleBar;
  { Until a repository opens. }
  ShowSidebar(False);
  ApplySettings;
  BuildMenu;
  BuildPopups;
  RebuildExtMenu;
  ApplyWrap;
  ShowSummary;
  if App.UpdateOk then
    ShowUpdateBadge;
end;

procedure TRepoFrame.Activated;
begin
  FHasNews := False;
  FBanner.RestartTime;
  {$IFDEF LCLCocoa}
  CocoaConfigMenu.appMenu.customMenus := FAppMenuItem;
  {$ENDIF}
  FWindow.Menu := FMainMenu;
  { Hidden once the menus are made, not before (BuildMenu), and before
    a repository opens, which the new tab's page is without. }
  FAIMenu.Visible := AIAvailable;
  {$IFDEF OWNBAR}
  { The title bar lists the menus and runs its shade to this frame's
    splitter. }
  if TreeSplitter.Visible then
    OwnBar.SplitControl := TreeSplitter
  else
    OwnBar.SplitControl := nil;
  OwnBar.Layout;
  {$ENDIF}
  {$IFDEF LCLGtk3}
  TGittanGtkTitleBar(OwnBar).HideNativeMenu;
  {$ENDIF}
  UpdateCaption;
  ColorSidebar;
  UpdateIndexBand;
  { Remind Me Later may have been answered in another tab. }
  if App.UpdateOk then
    ShowUpdateBadge;
  { After the click or the key that showed the tab is done with. }
  if FPlanWaiting then
    Application.QueueAsyncCall(@ShowAnswersAsync, 0);
end;

function TRepoFrame.IsBlank: boolean;
begin
  { A clone runs with no repository open yet: the frame is taken, or
    opening another one in it would stop the clone's job unseen. A
    running terminal is taken too: the repository opened in its tab
    would leave the shell in another folder. }
  Result := (FRepo.Root = '') and (FOpenJob = nil) and (FRemoteJob = nil) and
    (FView = gvSummary) and not ((FTermView <> nil) and FTermView.Running);
end;

procedure TRepoFrame.ClearOpenError;
begin
  FWelcome.SetError('');
  FWelcome.FitHeight(FSummaryBox.ClientHeight);
end;

function TRepoFrame.RepoRoot: string;
begin
  Result := FRepo.Root;
end;

function TRepoFrame.TabTitle: string;
begin
  if FRepo.Root <> '' then
    Result := ExtractFileName(ExcludeTrailingPathDelimiter(FRepo.Root))
  else if FOpenJob <> nil then
    Result := ExtractFileName(ExcludeTrailingPathDelimiter(FOpeningDir))
  else if Edit.FileName <> '' then
    Result := ExtractFileName(Edit.FileName)
  else
    Result := rsNewTabTitle;
end;

function TRepoFrame.TabHint: string;
begin
  if FRepo.Root <> '' then
    Result := FRepo.Root
  else if FOpenJob <> nil then
    Result := FOpeningDir
  else
    Result := Edit.FileName;
end;

function TRepoFrame.NeedsSave: boolean;
begin
  Result := ((FEditPath <> '') and Edit.Modified) or MergeDirty;
end;

{ Every wait of the frame that pumps messages sets one of these: the
  index's and the scratch editor's loads, a hover's lookup, and a hold
  of the refresh, which WaitForParse, OpenFile's load and FlushEdit's
  question take. }
function TRepoFrame.InNestedLoop: boolean;
begin
  Result := FIndexLoading or FScratchBusy or FHoverBusy or (FRefreshHold > 0);
end;

{ Something the user would want to see happened; a frame in the
  background has its tab show it (TRepoWindow.FrameChanged). }
procedure TRepoFrame.MarkNews;
begin
  if (FWindow = nil) or FWindow.IsActive(Self) or FHasNews or
    (csDestroying in ComponentState) then
    Exit;
  FHasNews := True;
  FWindow.FrameChanged(Self);
end;

procedure TRepoFrame.MenuNewTabClick(Sender: TObject);
begin
  FWindow.NewTab;
end;

procedure TRepoFrame.MenuCloseTabClick(Sender: TObject);
begin
  FWindow.CloseFrame(Self);
end;

procedure TRepoFrame.MenuNextTabClick(Sender: TObject);
begin
  FWindow.StepTab(1);
end;

procedure TRepoFrame.MenuPrevTabClick(Sender: TObject);
begin
  FWindow.StepTab(-1);
end;

procedure TRepoFrame.ShowOpening(const ADir: string);
begin
  if ADir = '' then
    FWelcome.SetBusy('')
  else
    FWelcome.SetBusy(OpeningText(ADir));
end;

procedure TRepoFrame.DropCallbacksOf(AFrame: TRepoFrame);
var
  i, n: integer;
begin
  n := 0;
  for i := 0 to High(FOnOpened) do
    if TMethod(FOnOpened[i]).Data <> Pointer(AFrame) then
    begin
      FOnOpened[n] := FOnOpened[i];
      Inc(n);
    end;
  SetLength(FOnOpened, n);
end;

procedure TRepoFrame.WhenOpened(AEvent: TNotifyEvent);
begin
  if not Assigned(AEvent) then
    Exit;
  SetLength(FOnOpened, Length(FOnOpened) + 1);
  FOnOpened[High(FOnOpened)] := AEvent;
end;

procedure TRepoFrame.ShowNoLexers;
begin
  FStatus.ShowMessage(rsNoLexers, stBad, 0);
end;

procedure TRepoFrame.ShowCommandsPage;
begin
  MenuCommandsClick(nil);
end;

{$IFDEF OWNBAR}
{ The window's title bar while this frame is shown, else nil: a frame in
  the background leaves it alone. }
function TRepoFrame.OwnBar: TGittanOwnTitleBar;
begin
  Result := nil;
  if (FWindow <> nil) and FWindow.IsActive(Self) then
    Result := FWindow.OwnBar;
end;
{$ENDIF}

function TRepoFrame.OpeningText(const ADir: string): string;
begin
  Result := Format(rsOpening, [ExtractFileName(ExcludeTrailingPathDelimiter(ADir))]);
end;

destructor TRepoFrame.Destroy;
begin
  Application.RemoveAsyncCalls(Self);
  { First: the waits below let queued calls through, and OpenJobDone
    would draw the repository into the form on its way out. }
  AbandonOpenJob;
  AbandonMessageJob;
  AbandonAIReview;
  AbandonFindJob;
  AbandonConflictJob;
  AbandonSplitJob;
  AbandonFixJob;
  AbandonWhyJob;
  AbandonSummaryJob;
  { Every job is let go of before the first wait (the commit and remote
    jobs', the watcher's, the blame zombies'), which runs queued calls
    and Synchronize: a done event that came then would queue a call on
    the frame being freed, or start a job of its own (the pull request's
    a review, the blame's the next blame) for the wait to wait on. }
  AbandonPullJob;
  AbandonPullAction;
  AbandonNewPull;
  ForgetChecks;
  AbandonReviewedJob;
  AbandonReviewJob;
  AbandonSubmoduleJobs;
  AbandonBlameJobs;
  { Those waited for below lose their handlers here, not one wait later:
    RemoteJobDone asks questions, and the watcher's change refreshes. }
  if FRemoteJob <> nil then
  begin
    FRemoteJob.OnDone := nil;
    FRemoteJob.OnOutput := nil;
  end;
  if FAutoFetchJob <> nil then
    FAutoFetchJob.OnDone := nil;
  if FWatcher <> nil then
    FWatcher.OnChange := nil;
  FreeAndNil(FAI);
  Application.RemoveOnActivateHandler(@AppActivate);
  Application.RemoveOnDeactivateHandler(@AppDeactivate);
  Application.RemoveOnIdleHandler(@NavIdle);
  StopCommitJob(True);
  FreeAndNil(FDroppedCommits);
  StopRemoteJob(True);
  StopWatcher;
  FreeAndNil(FNavHistory);
  FreeAndNil(FUndoHistory);
  FreeAndNil(FPullSubSaved);
  FreeAndNil(FCheckFiles);
  FreeAndNil(FCheckPaths);
  FreeAndNil(FLeftRemoteJobs);
  FreeAndNil(FPullSubTitles);
  FreeAndNil(FPullSubDetails);
  FreeAndNil(FPullSubRoots);
  FreeAndNil(FSubJobs);
  FreeAndNil(FForge);
  ClearRevertUndo;
  FreeAndNil(FKeeps);
  FreeAndNil(FLeftOut);
  FreeAndNil(FRawChangeLines);
  FRevertUndo.Free;
  FWebOffered.Free;
  FBranchNames.Free;
  FBranchRefs.Free;
  FGoneToDelete.Free;
  FUpstreamRows.Free;
  FPaletteNames.Free;
  FSyntaxPopupNames.Free;
  FGoneBranches.Free;
  FLfsLockable.Free;
  StopBlame;
  StopIndexing;
  SaveIndex;
  FAdapter.Lexer := nil;
  FAdapterOld.Lexer := nil;
  if FScratchAdapter <> nil then
    FScratchAdapter.Lexer := nil;
  if FIndexAdapter <> nil then
    FIndexAdapter.Lexer := nil;
  FreeAndNil(FRepo);
  FreeAndNil(FSnapshots);
  FreeAndNil(FChangeLines);
  FreeAndNil(FIndex);
  FreeAndNil(FIndexQueue);
  FreeAndNil(FSymbolFiles);
  FreeAndNil(FThreadFlips);
  FreeAndNil(FReviewMeasure);
  FreeAndNil(FReviewSegments);
  FreeAndNil(FReviewInk);
  FreeAndNil(FCommitOn);
  FreeAndNil(FCommitOff);
  { What the waits above queued, so nothing runs on the freed frame. }
  Application.RemoveAsyncCalls(Self);
  inherited Destroy;
end;

{ The options both editors share: read-only, every line numbered (the
  change view numbers lines itself, see SetRowNumbers, and the file view
  should look the same), fold icons only under the mouse, and the line
  states band hidden until a diff is shown. }
procedure TRepoFrame.SetupEditor(AEd: TATSynEdit);
var
  Actions: TATEditorMouseActions;
begin
  AEd.ModeReadOnly := True;
  { ATSynEdit draws a 1 px frame in Colors.BorderLine by default; the
    editors sit edge to edge with the header, the sidebar and the
    status bar, which it showed as a box around the text. }
  AEd.OptBorderVisible := False;
  { The scroll bars are ATSynEdit's own, painted in the palette's colors
    (see ApplyScrollbarTheme), on every widgetset: the vertical one always
    there, the horizontal one while a line is wider than the view. The
    system bars were hidden on macOS, since ATSynEdit takes their width
    off its client whenever it shows them, also macOS's overlay
    scrollers that take no room, so the minimap and the last line
    stopped a bar's width short of the bottom and the right edge. }
  AEd.OptScrollbarsNew := True;
  { The caret stays within the line: a click past its end lands at the
    end, and typing there (in a repository file open to edits) does not
    pad the line with spaces. }
  AEd.OptCaretVirtual := False;
  { Cmd+click (Ctrl+click elsewhere) goes to the definition of the word
    (see EditMouseUp); the editor's default for it, a second caret, is
    of no use in a viewer. }
  InitEditorMouseActions(Actions, True);
  AEd.MouseActions := Actions;
  AEd.OptNumbersStyle := TATEditorNumbersStyle.All;
  AEd.OptTabSize := FTabSize;
  AEd.OnCalcLineNumber := @EditCalcLineNumber;
  { A line's number background, strip and bookmark stay in the line's
    height, off the review cards under it (the gaps), and the block
    staples, the lines the editor draws down a block of code, stop at a
    card and go on under it. }
  AEd.OptGutterLineHeightAtGaps := True;
  AEd.OptStapleBreakAtGaps := True;
  AEd.OnChangeZoom := @EditChangeZoom;
  AEd.OnCalcBookmarkColor := @EditCalcBookmarkColor;
  AEd.OnMouseUp := @EditMouseUp;
  { The word under the mouse shows its definition (see EditMouseMove). }
  AEd.OnMouseMove := @EditMouseMove;
  AEd.OnMouseLeave := @EditMouseLeave;
  AEd.ShowHint := True;
  AEd.OnScroll := @EditorScroll;
  AEd.OnMouseWheel := @EditMouseWheel;
  { The fold band is shown where FoldingShown allows (see SetFoldBand),
    its icons only under the mouse. Folding itself stays enabled everywhere,
    since the wrap info skips hidden lines only then, and only while a
    fold range exists (see FillChangeEditor). }
  AEd.OptGutterShowFoldAlways := False;
  SetFoldBand(AEd, False);
  { A row followed by hidden lines gets a dashed underline; the gap row
    already says what is left out. }
  ATEditorOptions.FoldedUnderlineStyle := TATEditorFoldedUnderlineStyle.None;
  SetLineStatesBand(AEd, False);
  { The blame band, leftmost, hidden until View > Blame; the editor
    leaves its size alone (see SetBlameBand). }
  AEd.Gutter.Add(0, 0, gutterTagBlame, False, False);
  { The initials band, next to the text, shown in the history view (see
    SetInitialBand). }
  AEd.Gutter.Add(-1, 0, gutterTagInitial, False, False);
  { The discard band, rightmost, shown with a changed file (see
    SetDiscardBand). }
  AEd.Gutter.Add(-1, 0, gutterTagDiscard, False, False);
  AEd.OnClickGutter := @EditClickGutter;
  { The cards of the review comments (see umain.reviews.inc). }
  AEd.OnDrawGap := @EditDrawGap;
  AEd.OnClickGap := @EditClickGap;
  { A gap row is painted over its text (see EditDrawLine). }
  AEd.OnDrawLine := @EditDrawLine;
end;

function TRepoFrame.AdapterOf(AEd: TATSynEdit): TATAdapterEControl;
begin
  if AEd = FEditOld then
    Result := FAdapterOld
  else if AEd = FScratch then
    Result := FScratchAdapter
  else if AEd = FIndexEdit then
    Result := FIndexAdapter
  else
    Result := FAdapter;
end;

{ The desktop theme can change while Gittan runs. The LCL has no event for
  it, so the timer asks every other second; the check is a system color or
  registry lookup. }
procedure TRepoFrame.ThemeTimerTimer(Sender: TObject);
begin
  if IsDarkMode <> FDark then
  begin
    FDark := not FDark;
    ApplyTheme;
  end;
end;

{ ---------------------------------------------------------------------------
  Theme
  ---------------------------------------------------------------------------
  The native controls follow the desktop theme by themselves, on Windows
  through MetaDarkStyle (Gittan.lpr). The editor has
  its own palette, light by default, and the lexer colors are tuned for a
  white background, so both are set here from FDark. }
procedure TRepoFrame.ApplyEditorColors(AEd: TATSynEdit);
begin
  AEd.Colors.Init;
  { The strip in the gutter: added lines green, deleted (the "changed"
    state) red, in the summary's colors. }
  AEd.Colors.StateAdded := DiffTones(FDark).Added;
  AEd.Colors.StateChanged := DiffTones(FDark).Deleted;
  if FDark then
    with AEd.Colors do
    begin
      TextFont := RGBToColor(224, 224, 224);
      TextBG := RGBToColor(30, 30, 30);
      TextSelFont := clNone;
      TextSelBG := RGBToColor(38, 79, 120);
      TextDisabledFont := RGBToColor(128, 128, 128);
      TextDisabledBG := RGBToColor(40, 40, 40);
      GutterFont := RGBToColor(133, 133, 133);
      GutterBG := RGBToColor(37, 37, 38);
      GutterCaretFont := RGBToColor(200, 200, 200);
      GutterCaretBG := RGBToColor(55, 55, 56);
      GutterFoldLine := RGBToColor(133, 133, 133);
      GutterFoldLine2 := RGBToColor(160, 120, 120);
      GutterFoldBG := RGBToColor(55, 55, 56);
      GutterSeparatorBG := RGBToColor(60, 60, 60);
      CurrentLineBG := RGBToColor(42, 42, 42);
      IndentVertLines := RGBToColor(70, 70, 70);
      BlockStaple := RGBToColor(70, 70, 70);
      BlockSepLine := RGBToColor(70, 70, 70);
      MarginRight := RGBToColor(60, 60, 60);
      { A folded range in the file view: its first line, dimmed, in a
        grey frame like the navigator pills. }
      CollapseLine := RGBToColor(85, 85, 86);
      CollapseMarkFont := RGBToColor(150, 150, 150);
      CollapseMarkBG := RGBToColor(50, 50, 51);
      CollapseMarkBorder := RGBToColor(85, 85, 86);
      UnprintedFont := RGBToColor(110, 110, 160);
      UnprintedBG := RGBToColor(55, 55, 56);
      Links := RGBToColor(100, 160, 240);
      LockedBG := RGBToColor(40, 40, 40);
      MarkedLinesBG := RGBToColor(70, 60, 30);
      MinimapBorder := RGBToColor(60, 60, 60);
      BorderLine := RGBToColor(60, 60, 60);
      BorderLineFocused := RGBToColor(38, 79, 120);
      ComboboxArrow := RGBToColor(133, 133, 133);
      ComboboxArrowBG := RGBToColor(40, 40, 40);
    end;
  AEd.Invalidate;
end;

function TRepoFrame.Palette: TGittanPalette;
begin
  Result.Shade := SidebarShade(FDark);
  Result.Added := DiffTones(FDark).Added;
  Result.Deleted := DiffTones(FDark).Deleted;
  Result.Warning := DiffTones(FDark).Warning;
  if FDark then
  begin
    Result.Text := Edit.Colors.TextFont;
    Result.Dim := RGBToColor(150, 150, 150);
    Result.Line := RGBToColor(62, 62, 62);
    Result.Popup := Result.Shade;
    Result.Hover := RGBToColor(58, 58, 59);
    Result.Border := RGBToColor(85, 85, 86);
    Result.Raised := RGBToColor(58, 58, 59);
    Result.Accent := RGBToColor(100, 160, 240);
    Result.Pill := RGBToColor(50, 50, 51);
    Result.PillText := RGBToColor(200, 200, 200);
    Result.NoteInfo := RGBToColor(33, 44, 58);
    Result.NoteInfoLine := RGBToColor(44, 66, 92);
    Result.NoteError := RGBToColor(56, 34, 36);
    Result.NoteErrorLine := RGBToColor(100, 50, 54);
  end
  else
  begin
    Result.Text := RGBToColor(30, 30, 30);
    Result.Dim := RGBToColor(110, 110, 110);
    Result.Line := RGBToColor(222, 222, 222);
    Result.Popup := clWhite;
    Result.Hover := RGBToColor(235, 235, 235);
    Result.Border := RGBToColor(205, 205, 205);
    Result.Raised := RGBToColor(232, 232, 232);
    Result.Accent := RGBToColor(0, 110, 230);
    Result.Pill := clWhite;
    Result.PillText := RGBToColor(70, 70, 70);
    Result.NoteInfo := RGBToColor(234, 243, 252);
    Result.NoteInfoLine := RGBToColor(200, 222, 245);
    Result.NoteError := RGBToColor(253, 236, 236);
    Result.NoteErrorLine := RGBToColor(242, 198, 198);
  end;
end;

{ The editors' scroll bars (ATScrollBar, one theme for every bar): a
  track on the text background, a rounded thumb in the border color
  that darkens under the mouse and while dragged, a pixel of track
  around it, no arrows and no grip lines, as macOS draws its own. The
  global theme gives the sizes ATSynEdit reads; the colors follow this
  frame's syntax theme, so its bars take a copy of their own, told to
  take it again (Update sets its size and repaints) after a change. }
procedure TRepoFrame.ApplyScrollbarTheme(const P: TGittanPalette);
var
  Ed: TATSynEdit;
begin
  with ATScrollbarTheme do
  begin
    ColorBG := Edit.Colors.TextBG;
    ColorBorder := ColorBG;
    ColorScrolled := MixColor(ColorBG, P.Border, 0.4);
    ColorThumbFill := P.Border;
    ColorThumbFillOver := MixColor(P.Border, P.Dim, 0.5);
    ColorThumbFillPressed := P.Dim;
    ColorThumbBorder := ColorBG;
    ColorThumbDecor := ColorThumbFill;
    ColorThumbDecor2 := ColorThumbFill;
    ColorArrowBorder := ColorBG;
    ColorArrowFill := ColorBG;
    ColorArrowFillOver := ColorBG;
    ColorArrowFillPressed := ColorBG;
    ColorArrowSign := ColorBG;
    ColorArrowSignOver := ColorBG;
    ColorArrowSignPressed := ColorBG;
    ArrowStyleH := asaArrowsHidden;
    ArrowStyleV := asaArrowsHidden;
    InitialSize := 12;
    ScalePercents := Px(100);
    BorderSize := 0;
    ThumbMinSize := 24;
    { The grip lines are drawn on a thumb longer than this. }
    ThumbMarkerMinimalSize := MaxInt;
    ThumbRoundedRect := True;
  end;
  FScrollbarTheme := ATScrollbarTheme;
  for Ed in [Edit, FEditOld] do
    if Ed <> nil then
    begin
      Ed.ScrollbarVert.Theme := @FScrollbarTheme;
      Ed.ScrollbarHorz.Theme := @FScrollbarTheme;
      Ed.ScrollbarVert.Update;
      Ed.ScrollbarHorz.Update;
    end;
end;

{ The caption of the syntax theme AIndex in View > Syntax Theme: a theme
  of the other appearance, greyed out, says which it is for. }
function ThemeItemCaption(AIndex: integer; ADark: boolean): string;
begin
  Result := SyntaxThemes[AIndex].Name;
  if not SyntaxThemeFits(AIndex, ADark) then
    if ADark then
      Result := Format(rsThemeLightOnly, [Result])
    else
      Result := Format(rsThemeDarkOnly, [Result]);
end;

procedure TRepoFrame.ApplyTheme;
var
  P: TGittanPalette;
  List: TGittanPopupList;
  i: integer;
begin
  FColorBlind := ColorBlindTones;
  ApplyEditorColors(Edit);
  ApplyEditorColors(FEditOld);
  App.Lexers.ApplyTheme(FDark, FSyntaxTheme);
  { A theme of the other appearance would show the default's colors. }
  for i := 0 to High(FThemeItems) do
  begin
    FThemeItems[i].Enabled := SyntaxThemeFits(i, FDark);
    FThemeItems[i].Caption := ThemeItemCaption(i, FDark);
  end;
  { The graph's lanes take the history view's hues. }
  FGraph.SetLaneColors([HistoryColor(0, htSwatch), HistoryColor(1, htSwatch),
    HistoryColor(2, htSwatch), HistoryColor(3, htSwatch), HistoryColor(4, htSwatch),
    HistoryColor(5, htSwatch)]);
  { The header and the find bar take the gutter's shade; the navigator
    pills sit on it. }
  P := Palette;
  ApplyScrollbarTheme(P);
  FHeader.SetColors(P.Shade, P.Text, P.Dim, P.Added, P.Deleted, P.Line);
  FHeader.SetPillColors(P.Pill, P.Border, P.Accent);
  FNav.SetColors(P.Shade, P.Pill, P.Border, P.PillText, P.Accent);
  FFindBar.SetColors(P.Shade, P.Text, P.Dim, P.Line);
  FFindBar.Nav.SetColors(P.Shade, P.Pill, P.Border, P.PillText, P.Accent);
  FSymbolBar.SetColors(P.Shade, P.Text, P.Dim, P.Line);
  FTimelapseBar.SetColors(P.Shade, P.Text, P.Dim, P.Line, P.Accent);
  for List in [FBranchPopup, FStashPopup, FUpstreamPopup, FTagPopup, FViewPopup,
    FSubListPopup, FReflogPopup, FPullPopup, FReviewPopup, FSyncPopup, FPanelPopup,
    FSyntaxPopup, FBasePopup, FConflictPopup, FCompositionPopup, FWorktreePopup,
    FPalettePopup, FKindsPopup] do
    List.SetColors(P.Popup, P.Text, P.Dim, P.Hover, P.Border, P.Accent);
  FZoomBox.SetColors(P.Popup, P.Text, P.Dim, P.Border, P.Accent);
  FPaletteLeft.SetColors(P.Popup, P.Text, P.Dim, P.Hover, P.Border);
  FPaletteRight.SetColors(P.Popup, P.Text, P.Dim, P.Hover, P.Border);
  FGraph.SetColors(P.Popup, P.Text, P.Dim, P.Hover, P.Border, P.Accent, P.Warning, P.Added,
    P.Deleted);
  FBanner.SetColors(P.Shade, P.Text, P.Dim, P.Line, P.Line, P.Accent, P.Deleted, P.Added);
  FDiscardPills.SetColors(P.Popup, P.Text, P.Border, P.Accent, P.Added, P.Deleted);
  FStatus.SetColors(P.Shade, P.Text, P.Dim, P.Line, P.Raised, P.Accent, P.Added,
    P.Warning, P.Deleted);
  FPullFill := P.Pill;
  FPullBorder := P.Border;
  FBlockFrame := P.Accent;
  FPullText := P.PillText;
  FBandTrack := P.Line;
  FBandFill := P.Accent;
  FWelcome.SetAccent(P.Accent);
  FMergeView.SetColors(P.Shade, P.Text, P.Dim, P.Line, P.Accent);
  FMergeView.SetHeaderColors(KindColor(ckConflict), P.Pill, P.PillText, P.Border);
  RestyleMergeView;
  if FDark then
  begin
    FImageDiff.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont, P.Dim, P.Line, P.Deleted,
      P.Added, RGBToColor(58, 58, 60), RGBToColor(44, 44, 46), P.Accent);
    FBinaryView.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont, P.Dim,
      RGBToColor(44, 44, 46));
    FHeader.ConflictNav.SetColors(P.Shade, RGBToColor(58, 46, 68),
      RGBToColor(120, 80, 160), RGBToColor(210, 170, 245), RGBToColor(240, 215, 255));
    { The notice's accent is the light one in both, its red a softer one. }
    FNotice.SetColors(P.Popup, P.Text, P.Dim, P.Hover, P.Border, RGBToColor(0, 110, 230),
      RGBToColor(241, 112, 112));
    FAINotice.SetColors(P.Popup, P.Text, P.Dim, P.Hover, P.Border, RGBToColor(0, 110, 230),
      RGBToColor(241, 112, 112));
    FPullBar := RGBToColor(40, 80, 130);
    FLinkColor := RGBToColor(78, 161, 255);
  end
  else
  begin
    FImageDiff.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont, P.Dim, P.Line, P.Deleted,
      P.Added, RGBToColor(255, 255, 255), RGBToColor(230, 230, 230), P.Accent);
    FBinaryView.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont, P.Dim, P.Shade);
    FHeader.ConflictNav.SetColors(P.Shade, RGBToColor(248, 240, 255),
      RGBToColor(190, 160, 220), RGBToColor(110, 50, 160), RGBToColor(155, 63, 200));
    FNotice.SetColors(P.Popup, P.Text, P.Dim, P.Hover, P.Border, P.Accent,
      RGBToColor(200, 40, 40));
    FAINotice.SetColors(P.Popup, P.Text, P.Dim, P.Hover, P.Border, P.Accent,
      RGBToColor(200, 40, 40));
    FPullBar := RGBToColor(205, 225, 250);
    FLinkColor := RGBToColor(0, 102, 204);
  end;
  FSummaryBox.Color := Edit.Colors.TextBG;
  if FDark then
  begin
    FMdPreview.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont,
      RGBToColor(62, 62, 62), FLinkColor, True);
    FReadme.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont,
      RGBToColor(62, 62, 62), FLinkColor, True);
  end
  else
  begin
    FMdPreview.SetColors(Edit.Colors.TextBG, RGBToColor(30, 30, 30),
      RGBToColor(222, 222, 222), FLinkColor, False);
    FReadme.SetColors(Edit.Colors.TextBG, RGBToColor(30, 30, 30),
      RGBToColor(222, 222, 222), FLinkColor, False);
  end;
  FSummary.LinkColor := FLinkColor;
  FSummary.WarnColor := P.Warning;
  if FDark then
  begin
    FSummary.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont,
      RGBToColor(150, 150, 150), RGBToColor(45, 45, 46), RGBToColor(38, 38, 39),
      P.Added, P.Deleted, RGBToColor(62, 62, 62));
    FWelcome.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont,
      RGBToColor(150, 150, 150), RGBToColor(45, 45, 46), RGBToColor(85, 85, 86),
      P.Deleted);
    FRepoPage.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont,
      RGBToColor(150, 150, 150), RGBToColor(50, 50, 51), RGBToColor(62, 62, 62),
      FLinkColor, FLinkColor, P.Deleted);
    FRepoPage.SetCardColor(RGBToColor(40, 40, 41));
    FCommandPage.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont,
      RGBToColor(150, 150, 150), RGBToColor(50, 50, 51), RGBToColor(62, 62, 62),
      FLinkColor, P.Added, P.Deleted);
    FCommandPage.SetCardColor(RGBToColor(40, 40, 41));
    FCommandPage.Console.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont,
      RGBToColor(62, 62, 62), Edit.Colors.TextSelBG);
    FFilesPage.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont,
      RGBToColor(150, 150, 150), RGBToColor(50, 50, 51), RGBToColor(62, 62, 62),
      FLinkColor, P.Deleted);
    FPullPage.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont,
      RGBToColor(150, 150, 150), RGBToColor(50, 50, 51), RGBToColor(62, 62, 62),
      FLinkColor, P.Added, P.Warning, P.Deleted);
    FPullPage.SetCardColor(RGBToColor(40, 40, 41));
    FProjectPage.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont,
      RGBToColor(150, 150, 150), RGBToColor(50, 50, 51), RGBToColor(62, 62, 62),
      FLinkColor, P.Added, P.Warning, P.Deleted);
    FProjectPage.SetCardColor(RGBToColor(40, 40, 41));
    FSubPage.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont,
      RGBToColor(150, 150, 150), RGBToColor(45, 45, 46), RGBToColor(62, 62, 62),
      RGBToColor(40, 40, 41), FLinkColor, P.Added,
      P.Warning, P.Deleted);
  end
  else
  begin
    FSummary.SetColors(Edit.Colors.TextBG, RGBToColor(30, 30, 30),
      RGBToColor(110, 110, 110), RGBToColor(243, 243, 243), RGBToColor(248, 248, 248),
      P.Added, P.Deleted, RGBToColor(222, 222, 222));
    FWelcome.SetColors(Edit.Colors.TextBG, RGBToColor(30, 30, 30),
      RGBToColor(110, 110, 110), RGBToColor(243, 243, 243), RGBToColor(205, 205, 205),
      P.Deleted);
    FRepoPage.SetColors(Edit.Colors.TextBG, RGBToColor(30, 30, 30),
      RGBToColor(110, 110, 110), RGBToColor(235, 235, 235), RGBToColor(222, 222, 222),
      FLinkColor, FLinkColor, P.Deleted);
    FRepoPage.SetCardColor(RGBToColor(245, 245, 246));
    FCommandPage.SetColors(Edit.Colors.TextBG, RGBToColor(30, 30, 30),
      RGBToColor(110, 110, 110), RGBToColor(235, 235, 235), RGBToColor(222, 222, 222),
      FLinkColor, P.Added, P.Deleted);
    FCommandPage.SetCardColor(RGBToColor(245, 245, 246));
    FCommandPage.Console.SetColors(Edit.Colors.TextBG, RGBToColor(30, 30, 30),
      RGBToColor(222, 222, 222), Edit.Colors.TextSelBG);
    FFilesPage.SetColors(Edit.Colors.TextBG, RGBToColor(30, 30, 30),
      RGBToColor(110, 110, 110), RGBToColor(235, 235, 235), RGBToColor(222, 222, 222),
      FLinkColor, P.Deleted);
    FPullPage.SetColors(Edit.Colors.TextBG, RGBToColor(30, 30, 30),
      RGBToColor(110, 110, 110), RGBToColor(235, 235, 235), RGBToColor(222, 222, 222),
      FLinkColor, P.Added, P.Warning, P.Deleted);
    FPullPage.SetCardColor(RGBToColor(245, 245, 246));
    FProjectPage.SetColors(Edit.Colors.TextBG, RGBToColor(30, 30, 30),
      RGBToColor(110, 110, 110), RGBToColor(235, 235, 235), RGBToColor(222, 222, 222),
      FLinkColor, P.Added, P.Warning, P.Deleted);
    FProjectPage.SetCardColor(RGBToColor(245, 245, 246));
    FSubPage.SetColors(Edit.Colors.TextBG, RGBToColor(30, 30, 30),
      RGBToColor(110, 110, 110), RGBToColor(243, 243, 243), RGBToColor(222, 222, 222),
      RGBToColor(245, 245, 246), FLinkColor, P.Added,
      P.Warning, P.Deleted);
  end;
  FRepoPage.SetWarningColor(P.Warning);
  { The contributors take the graph's lane colors. }
  FRepoPage.SetLaneColors([HistoryColor(0, htSwatch), HistoryColor(1, htSwatch),
    HistoryColor(2, htSwatch), HistoryColor(3, htSwatch), HistoryColor(4, htSwatch),
    HistoryColor(5, htSwatch)]);
  if FRepoHeader <> nil then
    ColorRepoHeader;
  ColorCommit;
  ColorSidebar;
  RecolorWords(Edit);
  RecolorWords(FEditOld);
  ApplyTermTheme;
end;

{ A dropped folder opens as a repository, a dropped file as a file. }
procedure TRepoFrame.FormDropFiles(Sender: TObject; const FileNames: array of string);
begin
  if Length(FileNames) = 0 then
    Exit;
  if DirectoryExists(FileNames[0]) then
    FWindow.OpenRepository(FileNames[0])
  else
    OpenFile(FileNames[0]);
end;

procedure TRepoFrame.MenuOpenRepoClick(Sender: TObject);
begin
  if FRepo.Root <> '' then
    DirDialog.InitialDir := FRepo.Root;
  if DirDialog.Execute then
    FWindow.OpenRepository(DirDialog.FileName);
end;

function TRepoFrame.HasRemoteFor(const ARepo: string): boolean;
begin
  Result := (FRepo.Root <> '') and (ARepo <> '') and FRepo.HasRemoteFor(ARepo);
end;

function TRepoFrame.HoldsRepo(const ARepo: string): boolean;
begin
  Result := (FRepo.Root <> '') and (ARepo <> '') and RemoteUrlsHold(FRemoteUrls, ARepo);
end;

{ The window is named after the repository, or the file when none is
  open, as its tab is (FrameName, which tells folders of the same name
  apart); the header names the file, so the title does not change with it.
  Cocoa reads an ampersand in a window title as an accelerator and drops
  it, so there every ampersand is doubled. }
procedure TRepoFrame.UpdateCaption;
var
  Title: string;
begin
  { Nothing to tell a window the frame is leaving. }
  if csDestroying in ComponentState then
    Exit;
  if (FRepo.Root <> '') or (Edit.FileName <> '') then
    Title := FWindow.FrameName(Self) + ' - ' + rsAppName
  else
    Title := rsAppName;
  {$IFDEF LCLCocoa}
  Title := StringReplace(Title, '&', '&&', [rfReplaceAll]);
  {$ENDIF}
  if FWindow.IsActive(Self) then
    FWindow.Caption := Title;
  FWindow.FrameChanged(Self);
end;

{ A count of commits in the status bar's hints: AOne for one, AMany
  with the count otherwise. }
function CountHint(ACount: integer; const AOne, AMany: string): string;
begin
  if ACount = 1 then
    Result := AOne
  else
    Result := Format(AMany, [ACount]);
end;

{ What a click on push or pull does, with the upstream it goes to or
  comes from in bold (ANamed), or APlain when git could not name it. }
function StepHint(const APlain, ANamed, AUpstream: string): string;
begin
  if AUpstream = '' then
    Result := APlain
  else
    Result := Format(ANamed, [HintStrong(AUpstream)]);
end;

{ A transport button's caption with the commits it moves after it, none
  for 0. }
function CountCaption(const ACaption: string; ACount: integer): string;
begin
  Result := ACaption;
  if ACount > 0 then
    Result := Result + ' ' + IntToStr(ACount);
end;

{ The count after the icon of a transport's side button or of the changed
  files, '' for 0. }
function SideCount(ACount: integer): string;
begin
  Result := '';
  if ACount > 0 then
    Result := IntToStr(ACount);
end;

{ How the branch stands against its upstream AName, '' when git could not
  name it; level with it, with AAge, when the remote was last asked. }
function SyncLabel(AAhead, ABehind: integer; AName: string; const AAge: string): string;
begin
  if AName = '' then
    AName := rsSyncUpstream;
  if (AAhead > 0) and (ABehind > 0) then
    Result := Format(rsSyncBoth, [AAhead, ABehind, AName])
  else if AAhead > 0 then
    Result := Format(rsSyncAhead, [AAhead, AName])
  else if ABehind > 0 then
    Result := Format(rsSyncBehind, [ABehind, AName])
  else if AAge <> '' then
    Result := Format(rsSyncChecked, [AName, AAge])
  else
    Result := Format(rsSyncLevel, [AName]);
end;

{ The row under the transport: how the branch stands against its
  upstream. Level with it, the row says when the remote was last asked,
  as the button over it says the rest; the age follows the clock through
  AutoFetchTimerTimer. }
procedure TRepoFrame.UpdateSyncLabel;
var
  Sync, Age: string;
begin
  if FRepo.Root = '' then
    Exit;
  Age := '';
  if FHasUpstream and (FAhead = 0) and (FBehind = 0) then
    Age := RelativeAge(Max(FRepo.LastFetch, FSyncedAt), Now);
  if FHasUpstream then
    FStatus.SetSync(SyncLabel(FAhead, FBehind, FUpstreamName, Age))
  else if FNotOnRemote > 0 then
    FStatus.SetSync(CountHint(FNotOnRemote, rsNotOnRemoteOneHint, rsNotOnRemoteHint))
  else
    FStatus.SetSync(rsNoUpstreamHint);
  { The counts, or that there is nothing to push or pull, then what a
    click does. }
  Sync := '';
  if FHasUpstream and (FAhead > 0) then
    Sync := CountHint(FAhead, rsAheadOneHint, rsAheadHint);
  if FHasUpstream and (FBehind > 0) then
    Sync := Trim(Sync + LineEnding + CountHint(FBehind, rsBehindOneHint, rsBehindHint));
  if Sync = '' then
  begin
    if FHasUpstream then
    begin
      Sync := rsInSyncHint;
      if Age <> '' then
        Sync := Sync + LineEnding + Format(rsSyncCheckedHint, [Age]);
    end
    else if FNotOnRemote > 0 then
      Sync := rsNoUpstreamHint + LineEnding + CountHint(FNotOnRemote, rsNotOnRemoteOneHint,
        rsNotOnRemoteHint)
    else
      Sync := rsNoUpstreamHint;
  end;
  FStatus.PartHint[spSync] := HintSync + ' ' + Sync + LineEnding + rsGraphHint;
end;

{ The status bar shows the repository whenever one is open: its name,
  the branch, the commits ahead and behind, what git is in the middle of,
  the conflicted files, the base, the pull request, the indexing and the
  changed files (the header names the file and its lexer). Without one it
  shows the path of a plain file. Messages and the caret's position are
  set elsewhere and left alone. }
procedure TRepoFrame.UpdateStatus;
var
  Lexer, Op: string;
  Tone: TGittanStatusTone;
  Checks, OpPos, OpTotal, Since: integer;
begin
  if FView = gvImage then
    Lexer := ImageFormatName(FCurrentPath)
  else if (FView = gvBlob) and FImageDiff.Visible then
    Lexer := ImageFormatName(FBlobPath)
  else if FView = gvTranslation then
    Lexer := FPoStats
  else if (FView in [gvBinary, gvSubmodule]) or ((FView = gvBlob) and FBinaryView.Visible) then
    Lexer := ''
  else if ShownLexer = nil then
    Lexer := rsPlainText
  else
    Lexer := ShownLexer.LexerName;
  FHeader.SetLexer(Lexer);
  ShowZoomStatus;
  UpdatePreviewToggle;
  UpdateSyntaxChecks;
  if FRepo.Root = '' then
  begin
    FStatus.SetRepository(Edit.FileName, '');
    if Edit.FileName <> '' then
      FStatus.PartHint[spRepo] := HintFolder + ' ' + Edit.FileName
    else
      FStatus.PartHint[spRepo] := '';
    FStatus.SetSync('');
    FStatus.SetStashes(0);
    FStatus.SetOperation('', 0, 0);
    FStatus.SetTransport(StatusButton('', ''), StatusButton('', ''), StatusButton('', ''));
    FStatus.SetBase('');
    FStatus.SetPull('', '', '', stNormal, 0);
    FStatus.SetNewPull('');
    FStatus.SetPullThreads(0, 0);
    FStatus.SetFiles('');
    FStatus.SetProgress('', 0, 0);
    Exit;
  end;
  FStatus.SetRepository(ExtractFileName(FRepo.Root), FBranch);
  FStatus.PartHint[spRepo] := HintFolder + ' ' + FRepo.Root;
  UpdateSyncLabel;
  FStatus.SetStashes(Length(FStashes));
  if Length(FStashes) = 1 then
    FStatus.PartHint[spStash] := HintStash + ' ' + rsStashHintOne + LineEnding + rsStashListHint
  else
    FStatus.PartHint[spStash] := HintStash + ' ' + Format(rsStashesHint, [Length(FStashes)]) +
      LineEnding + rsStashListHint;
  { What git is in the middle of, on the track, with a rebase's steps. }
  if FOperation = '' then
    FStatus.SetOperation('', 0, 0)
  else
  begin
    Op := OperationLabel;
    Op := UpperCase(Copy(Op, 1, 1)) + Copy(Op, 2, MaxInt);
    if FRepo.OperationProgress(OpPos, OpTotal) then
      Op := Format(rsOperationStep, [Op, OpPos, OpTotal]);
    FStatus.SetOperation(Op, OpPos, OpTotal);
  end;
  UpdateStatusTransport;
  FStatus.SetBase(BaseLabel, (BaseActionRef <> '') or (StashOfBase >= 0) or BlameShown,
    FRepo.Base <> '');
  FStatus.PartHint[spBaseClose] := rsEndCompareHint;
  if BaseActionRef <> '' then
    FStatus.PartHint[spBase] := rsBaseActionsHint
  else if BlameShown then
    FStatus.PartHint[spBase] := rsBlameActionsHint
  else if StashOfBase >= 0 then
    FStatus.PartHint[spBase] := rsStashActionsHint
  else
    FStatus.PartHint[spBase] := '';
  { The page marks the pull request compared against. }
  if FPullPage <> nil then
    if (FPullRange <> '') and (FRepo.Base = FPullRange) and FRepo.IsRange then
      FPullPage.SetComparing(FPullNumber)
    else
      FPullPage.SetComparing(0);
  if FHasPull then
  begin
    Tone := PullChecks(FPull, Checks);
    FStatus.SetPull('#' + IntToStr(FPull.Number), FPull.Title, PullRequestNote(FPull),
      Tone, Checks, FPull.State <> prOpen);
    { The branch went on after it was merged: another one is next. }
    Since := CommitsSincePull;
    if Since > 0 then
    begin
      FStatus.SetNewPull(rsNewPullStep);
      FStatus.PartHint[spNewPull] := HintPull + ' ' + CountHint(Since,
        Format(rsNewPullSinceOne, [FPull.Number]),
        Format(rsNewPullSince, [Since, FPull.Number])) + LineEnding + HintLink + ' ' +
        Format(rsNewPullStepHint, [ForgeName]);
    end
    else
      FStatus.SetNewPull('');
    FStatus.PartHint[spPull] := PullHint(FPull);
    if FShowComments and (FThreadsNumber = FPull.Number) then
      FStatus.SetPullThreads(OpenThreads(FThreads), Length(FThreads))
    else
      FStatus.SetPullThreads(0, 0);
  end
  else
  begin
    FStatus.SetPull('', '', '', stNormal, 0);
    FStatus.SetNewPull('');
    FStatus.SetPullThreads(0, 0);
  end;
  UpdateIndexProgress;
  { The count alone after its icon; the hint says what of. }
  FStatus.SetFiles(SideCount(FFileCount));
  FStatus.PartHint[spFiles] := HintFile + ' ' + CountHint(FFileCount, rsOneChangedFile,
    rsChangedFiles) + LineEnding + rsShowSummaryHint;
end;

function OperationNoun(const AOperation: string): string; forward;
function FindingKey(const AThread: TGittanReviewThread): string; forward;
function ExtRemoteKind(AKind: TGittanRemoteKind): string; forward;
function ExtPullMode(AMode: TGittanPullMode): string; forward;
function SubUpdateNames(const AArg: string): string; forward;

{ The transport in the middle of the status bar: the primary button is
  the next step, with what else can be done on its sides. While git is
  in the middle of something they are Abort, then Resolve (the
  conflicts) or Continue (Commit Merge for a merge), then Skip where
  the operation can skip a commit. Otherwise Fetch, then Pull with
  commits to pull (also when both sides moved on), Force Push when the
  branch was rewritten since it was pushed (then Pull beside it), Push
  with commits to push or no upstream yet, or Up to date, which does
  nothing, then Push or Pull as the other one. Push and Pull have their
  count of commits after them. The buttons rest while a remote job or a
  commit runs. The side buttons' captions are their hints. }
procedure TRepoFrame.UpdateStatusTransport;
var
  L, P, R: TGittanStatusButton;
  Busy: boolean;
  Noun, Tip: string;
begin
  Busy := (FRemoteJob <> nil) or (FCommitJob <> nil) or FComposing;
  FStatusSteps[spLeft] := stepNone;
  FStatusSteps[spPrimary] := stepNone;
  FStatusSteps[spRight] := stepNone;
  { No repository, nothing to fetch, pull or push. }
  if (FRepo = nil) or (FRepo.Root = '') then
  begin
    FStatus.SetTransport(StatusButton('', ''), StatusButton('', ''), StatusButton('', ''));
    Exit;
  end;
  R := StatusButton('', '');
  if (FOperation <> '') and (FOperation <> 'bisecting') then
  begin
    Noun := OperationNoun(FOperation);
    { Abort says so: a bare cross beside Resolve read as a close box. }
    L := StatusButton(Format(rsAbortStepHint, [Noun]), HintFailed, stNormal, not Busy,
      rsAbortButton);
    FStatusSteps[spLeft] := stepAbort;
    if FConflictFiles > 0 then
    begin
      if FConflictFiles = 1 then
        P := StatusButton(rsResolveOneStep, HintWarn, stBad, not Busy)
      else
        P := StatusButton(Format(rsResolveStep, [FConflictFiles]), HintWarn, stBad, not Busy);
      FStatusSteps[spPrimary] := stepResolve;
      Tip := rsShowConflictHint;
    end
    else if FOperation = 'merging' then
    begin
      P := StatusButton(rsCommitMergeButton, HintPlay, stNormal, not Busy);
      FStatusSteps[spPrimary] := stepCommit;
      Tip := rsCommitMergeButton;
    end
    else
    begin
      P := StatusButton(rsContinueButton, HintPlay, stNormal, not Busy and ContinueMode);
      FStatusSteps[spPrimary] := stepContinue;
      if StrayRebase then
        Tip := Format(rsStrayRebaseNote, [FRebaseBranch, FBranch])
      else
        Tip := Format(rsContinueNote, [Noun]);
    end;
    if ContinueMode then
    begin
      R := StatusButton(Format(rsSkipStepHint, [Noun]), HintSkip, stNormal, not Busy);
      FStatusSteps[spRight] := stepSkip;
    end;
  end
  else
  begin
    L := StatusButton(rsFetchStepHint, HintFetch, stNormal, not Busy);
    FStatusSteps[spLeft] := stepFetch;
    if not FHasUpstream then
    begin
      P := StatusButton(CountCaption(rsPushItem, FNotOnRemote), HintUp, stNormal, not Busy);
      FStatusSteps[spPrimary] := stepPush;
      Tip := HintSync + ' ' + rsNoUpstreamHint + LineEnding + rsPushNewBranchHint;
      R := StatusButton(rsGitPullItem, HintDown, stNormal, False);
      FStatusSteps[spRight] := stepPull;
    end
    else if FRewritten and (FAhead > 0) and (FBehind > 0) then
    begin
      { Pulling would bring the replaced commits back. }
      P := StatusButton(CountCaption(rsForcePushItem, FAhead), HintUp, stNormal, not Busy);
      FStatusSteps[spPrimary] := stepForcePush;
      Tip := HintSync + ' ' + rsRewrittenHint + LineEnding;
      if FBehind = 1 then
        Tip := Tip + rsRewrittenReplacesOne
      else
        Tip := Tip + Format(rsRewrittenReplaces, [FBehind]);
      Tip := Tip + LineEnding + StepHint(rsForcePushStepHint, rsForcePushToStepHint, FPushName);
      R := StatusButton(rsGitPullItem, HintDown, stNormal, not Busy, SideCount(FBehind));
      FStatusSteps[spRight] := stepPull;
    end
    else if FBehind > 0 then
    begin
      P := StatusButton(CountCaption(rsGitPullItem, FBehind), HintDown, stNormal, not Busy);
      FStatusSteps[spPrimary] := stepPull;
      Tip := HintSync + ' ' + CountHint(FBehind, rsBehindOneHint, rsBehindHint);
      if FAhead > 0 then
        Tip := Tip + LineEnding + CountHint(FAhead, rsAheadOneHint, rsAheadHint) + LineEnding +
          rsDivergedHint;
      if FBehind = 1 then
        Tip := Tip + LineEnding + StepHint(rsPullOneStepHint, rsPullOneFromStepHint, FUpstreamName)
      else
        Tip := Tip + LineEnding + StepHint(rsPullStepHint, rsPullFromStepHint, FUpstreamName);
      R := StatusButton(rsPushItem, HintUp, stNormal, not Busy and (FAhead > 0),
        SideCount(FAhead));
      FStatusSteps[spRight] := stepPush;
    end
    else if FAhead > 0 then
    begin
      P := StatusButton(CountCaption(rsPushItem, FAhead), HintUp, stNormal, not Busy);
      FStatusSteps[spPrimary] := stepPush;
      Tip := HintSync + ' ' + CountHint(FAhead, rsAheadOneHint, rsAheadHint) + LineEnding;
      if FAhead = 1 then
        Tip := Tip + StepHint(rsPushOneStepHint, rsPushOneToStepHint, FPushName)
      else
        Tip := Tip + StepHint(rsPushStepHint, rsPushToStepHint, FPushName);
      R := StatusButton(rsGitPullItem, HintDown, stNormal, not Busy);
      FStatusSteps[spRight] := stepPull;
    end
    else
    begin
      P := StatusButton(rsUpToDateStep, HintPassed, stGood, False);
      Tip := HintPassed + ' ' + rsInSyncHint;
      R := StatusButton(rsPushItem, HintUp, stNormal, False);
      FStatusSteps[spRight] := stepPush;
    end;
  end;
  FStatus.SetTransport(L, P, R);
  FStatus.PartHint[spLeft] := L.Caption;
  FStatus.PartHint[spPrimary] := Tip;
  FStatus.PartHint[spRight] := R.Caption;
end;

procedure TRepoFrame.StatusNote(const AText: string; AError: boolean);
var
  S: string;
  i: integer;
begin
  if AError then
  begin
    S := Trim(AText);
    i := Pos(LineEnding, S);
    if i > 0 then
      BannerError(Copy(S, 1, i - 1), Copy(S, i + Length(LineEnding), MaxInt))
    else
      BannerError(S, '');
  end
  else
    FStatus.ShowMessage(AText, stNormal, StatusNoteSeconds);
end;

procedure TRepoFrame.BannerError(const ATitle, ADetail: string);
begin
  MarkNews;
  FBanner.DetailFont.Assign(Edit.Font);
  FBanner.Add(ATitle, ADetail, bkError);
end;

procedure TRepoFrame.BannerInfo(const ATitle: string; const ADetail: string);
begin
  MarkNews;
  FBanner.DetailFont.Assign(Edit.Font);
  FBanner.Add(ATitle, ADetail, bkInfo, BannerInfoSeconds);
end;

procedure TRepoFrame.BannerSuccess(const ATitle: string; const ADetail: string);
begin
  MarkNews;
  FBanner.DetailFont.Assign(Edit.Font);
  FBanner.Add(ATitle, ADetail, bkSuccess, BannerInfoSeconds);
end;

procedure TRepoFrame.BannerChange(Sender: TObject);
begin
  PlaceUnderTitleBar;
end;

procedure TRepoFrame.TopRowVisibleChange(Sender: TObject);
begin
  PlaceUnderTitleBar;
end;

{ Runs also as the header or the symbol bar is shown or hidden: one shown
  while the banner is up has the Top of when it was first, and would come
  before it, under the title bar.
  The banner is the first alTop control of the panel when shown (Top 0
  puts it before the header), and takes the strip's height as its own
  spacing so the header under it does not leave a gap. The find bar and
  the symbol bar follow the header in that order (a Top past the panel's
  height puts a control last among the alTop ones); over the summary,
  where the header is hidden, the symbol bar is the first row and takes
  the strip's height itself. }
procedure TRepoFrame.PlaceUnderTitleBar;
var
  Bar: boolean;
begin
  Bar := (FSymbolBar <> nil) and FSymbolBar.Visible;
  EditorPanel.DisableAlign;
  try
    if FSymbolBar <> nil then
    begin
      FFindBar.Top := EditorPanel.Height + 1;
      FSymbolBar.Top := EditorPanel.Height + 2;
      FSymbolBar.BorderSpacing.Top := 0;
    end;
    if FBanner.Visible then
    begin
      FBanner.BorderSpacing.Top := FTitleBarHeight;
      FBanner.Top := 0;
      FHeader.Top := FBanner.Height;
      FHeader.BorderSpacing.Top := 0;
      FSummaryBox.BorderSpacing.Top := 0;
    end
    else
    begin
      FBanner.BorderSpacing.Top := 0;
      FHeader.BorderSpacing.Top := FTitleBarHeight;
      { The page of a submodule has the header over the box. }
      if FHeader.Visible then
        FSummaryBox.BorderSpacing.Top := 0
      else if Bar then
      begin
        FSymbolBar.BorderSpacing.Top := FTitleBarHeight;
        FSummaryBox.BorderSpacing.Top := 0;
      end
      else
        FSummaryBox.BorderSpacing.Top := FTitleBarHeight;
    end;
  finally
    EditorPanel.EnableAlign;
  end;
end;

{ The line is the file's own: in the change view the new side's number,
  or the old side's for a deleted line, since the rows of the view are
  not the file's lines. The column counts characters from 1. The
  repository diff and the history have no file line to name. }
procedure TRepoFrame.UpdateStatusPosition;
var
  Row, Col, Line: integer;
  Old: boolean;
begin
  { Edit.Visible is no test: a file's view is built before ShowEditor
    shows the editor. }
  if (Edit.Carets.Count = 0) or not ((FView in [gvChanges, gvFile]) or
    ((FView = gvBlob) and not FImageDiff.Visible and not FBinaryView.Visible)) then
  begin
    FStatus.SetPosition('');
    Exit;
  end;
  Row := Edit.Carets[0].PosY;
  Col := Edit.Carets[0].PosX + 1;
  Old := False;
  Line := FileLineOfRow(Edit, Row);
  if (Line = 0) and (FView = gvChanges) and (Row <= High(FRows)) and
    (FRows[Row].Line >= 0) and (FRows[Row].Line <= High(FOldNum)) then
  begin
    Line := FOldNum[FRows[Row].Line];
    Old := Line > 0;
  end;
  if Line <= 0 then
    FStatus.SetPosition('')
  else if Old then
    FStatus.SetPosition(Format(rsPositionOld, [Line, Col]))
  else
    FStatus.SetPosition(Format(rsPosition, [Line, Col]));
end;

{ The Syntax menu marks the lexer in use and, when it was picked from the
  file name, Automatic as well. }
procedure TRepoFrame.UpdateSyntaxChecks;
var
  Group, Item: TMenuItem;
  Current: string;
  i, j: integer;
begin
  if FAutoLexerItem = nil then
    Exit;
  FAutoLexerItem.Checked := not FManualLexer;
  if ShownLexer = nil then
    Current := ''
  else
    Current := ShownLexer.LexerName;
  FPlainTextItem.Checked := Current = '';
  for i := 0 to FSyntaxMenu.Count - 1 do
  begin
    Group := FSyntaxMenu.Items[i];
    for j := 0 to Group.Count - 1 do
    begin
      Item := Group.Items[j];
      Item.Checked := Item.Hint = Current;
    end;
  end;
end;

{ ---------------------------------------------------------------------------
  Menus
  --------------------------------------------------------------------------- }
procedure TRepoFrame.BuildMenu;
var
  Main: TMainMenu;
  FileMenu, EditMenu, RepoMenu, CommitMenu, ChangesMenu, BranchMenu, StashMenu, ViewMenu, GoMenu,
    ToolsMenu, WindowMenu, HelpMenu, Item, Sub: TMenuItem;
  i: integer;
  m: TGittanImageMode;

  function AddItem(AParent: TMenuItem; const ACaption: string; AShortCut: TShortCut;
    AClick: TNotifyEvent): TMenuItem;
  begin
    Result := TMenuItem.Create(AParent);
    Result.Caption := ACaption;
    Result.ShortCut := AShortCut;
    Result.OnClick := AClick;
    AParent.Add(Result);
  end;

begin
  Main := TMainMenu.Create(Self);
  FMainMenu := Main;
  { On macOS About Gittan and Settings are in the application menu,
    which the LCL builds when the menu is set, with these items first,
    before Services. }
  {$IFDEF LCLCocoa}
  Item := TMenuItem.Create(Self);
  AddItem(Item, rsAbout, 0, @MenuAboutClick);
  Item.Add(NewLine);
  AddItem(Item, rsSettings, ShortCut(VK_OEM_COMMA, [ssModifier]), @MenuSettingsClick);
  FAppMenuItem := Item;
  {$ENDIF}

  { File: tabs, and getting repositories and files in and out. }
  FileMenu := TMenuItem.Create(Main);
  FileMenu.Caption := rsFile;
  FileMenu.OnClick := @FileMenuClick;
  Main.Items.Add(FileMenu);
  AddItem(FileMenu, rsNewTab, ShortCut(VK_T, [ssModifier]), @MenuNewTabClick);
  AddItem(FileMenu, rsOpenRepo, ShortCut(VK_O, [ssModifier, ssShift]), @MenuOpenRepoClick);
  FRecentMenu := AddItem(FileMenu, rsOpenRecent, 0, nil);
  RebuildRecentMenu;
  FCloneItem := AddItem(FileMenu, rsCloneItem, 0, @MenuCloneClick);
  FInitItem := AddItem(FileMenu, rsInitItem, 0, @MenuInitClick);
  FileMenu.Add(NewLine);
  AddItem(FileMenu, rsRepoListItem, 0, @MenuRepoListClick);
  FAddListItem := AddItem(FileMenu, rsAddListItem, 0, @MenuAddListClick);
  UpdateRepoListItem;
  FileMenu.Add(NewLine);
  AddItem(FileMenu, rsOpen, ShortCut(VK_O, [ssModifier]), @MenuOpenClick);
  FSaveItem := AddItem(FileMenu, rsSave, ShortCut(VK_S, [ssModifier]), @MenuSaveClick);
  FSaveItem.Enabled := False;
  AddItem(FileMenu, rsCloseTab, ShortCut(VK_W, [ssModifier]), @MenuCloseTabClick);

  { What the focused control does with text, as every application's Edit
    menu (EditAction), then Find, which acts on the editor. }
  EditMenu := TMenuItem.Create(Main);
  EditMenu.Caption := rsEditMenu;
  Main.Items.Add(EditMenu);
  AddItem(EditMenu, rsEditUndo, ShortCut(VK_Z, [ssModifier]), @MenuEditActionClick).Tag :=
    Ord(eaUndo);
  AddItem(EditMenu, rsEditRedo, ShortCut(VK_Z, [ssModifier, ssShift]),
    @MenuEditActionClick).Tag := Ord(eaRedo);
  EditMenu.Add(NewLine);
  AddItem(EditMenu, rsEditCut, ShortCut(VK_X, [ssModifier]), @MenuEditActionClick).Tag :=
    Ord(eaCut);
  AddItem(EditMenu, rsEditCopy, ShortCut(VK_C, [ssModifier]), @MenuEditActionClick).Tag :=
    Ord(eaCopy);
  AddItem(EditMenu, rsEditPaste, ShortCut(VK_V, [ssModifier]), @MenuEditActionClick).Tag :=
    Ord(eaPaste);
  AddItem(EditMenu, rsEditSelectAll, ShortCut(VK_A, [ssModifier]),
    @MenuEditActionClick).Tag := Ord(eaSelectAll);
  EditMenu.Add(NewLine);
  AddItem(EditMenu, rsFind, ShortCut(VK_F, [ssModifier]), @MenuFindClick);
  AddItem(EditMenu, rsFindNext, ShortCut(VK_G, [ssModifier]), @MenuFindNextClick);
  AddItem(EditMenu, rsFindPrev, ShortCut(VK_G, [ssModifier, ssShift]), @MenuFindPrevClick);
  { Not Shift+F as in VS Code: that is Filter Files, and Alt+F Fetch. }
  AddItem(EditMenu, rsSearchMenu, ShortCut(VK_F, [ssModifier, ssAlt, ssShift]),
    @MenuSearchClick);

  { Repository: what is done to the open repository as a whole, its
    remotes, its submodules and its untracked files (umain.remote.inc,
    umain.clone.inc, umain.submodules.inc, umain.clean.inc). }
  RepoMenu := TMenuItem.Create(Main);
  RepoMenu.Caption := rsRepoMenu;
  RepoMenu.OnClick := @RepoMenuOpen;
  Main.Items.Add(RepoMenu);
  FPullItem := AddItem(RepoMenu, rsPullMenu, ShortCut(VK_L, [ssModifier, ssShift]),
    @MenuPullClick);
  FPushItem := AddItem(RepoMenu, rsPushMenu, ShortCut(VK_P, [ssModifier, ssShift]),
    @MenuPushClick);
  FForcePushItem := AddItem(RepoMenu, rsForcePushMenu, ShortCut(VK_P, [ssModifier, ssShift,
    ssAlt]), @MenuForcePushClick);
  FPushNoVerifyItem := AddItem(RepoMenu, rsPushNoVerifyMenu, 0, @MenuPushNoVerifyClick);
  FStopPushItem := AddItem(RepoMenu, rsStopPushMenu, 0, @MenuStopPushClick);
  FFetchItem := AddItem(RepoMenu, rsFetchMenu, ShortCut(VK_F, [ssModifier, ssAlt]),
    @MenuFetchClick);
  RepoMenu.Add(NewLine);
  FRemotesItem := AddItem(RepoMenu, rsRemotesItem, 0, @MenuRemotesClick);
  Sub := AddItem(RepoMenu, rsSubmodulesMenu, 0, nil);
  FSubUpdateAllItem := AddItem(Sub, rsSubUpdateAllItem, 0, @MenuSubUpdateAllClick);
  FSubSyncAllItem := AddItem(Sub, rsSubSyncAllItem, 0, @MenuSubSyncAllClick);
  Sub.Add(NewLine);
  FSubAddItem := AddItem(Sub, rsSubAddItem, 0, @MenuSubAddClick);
  FIssueTrackerItem := AddItem(RepoMenu, rsIssueTrackerItem, 0, @MenuIssueTrackerClick);
  FWebItem := AddItem(RepoMenu, rsWebItem, 0, @MenuWebContentClick);
  UpdateWebItem;
  UpdateRemoteItems;
  RepoMenu.Add(NewLine);
  FCleanItem := AddItem(RepoMenu, rsCleanItem, 0, @MenuCleanClick);
  FApplyPatchesItem := AddItem(RepoMenu, rsApplyPatchesItem, 0, @MenuApplyPatchesClick);
  FLfsLocksItem := AddItem(RepoMenu, rsLfsLocksItem, 0, @MenuLfsLocksClick);
  FLfsLocksItem.Visible := False;
  RepoMenu.Add(NewLine);
  FTerminalItem := AddItem(RepoMenu, rsOpenTerminal, ShortCut(VK_T, [ssModifier, ssAlt]),
    @MenuOpenTerminalClick);
  FTerminalItem.Enabled := False;

  { Commit: the commit, its message and options, the person, and the
    menu of the commit shown (umain.commit.inc, umain.commitactions.inc). }
  CommitMenu := TMenuItem.Create(Main);
  CommitMenu.Caption := rsCommitMenuTitle;
  CommitMenu.OnClick := @CommitMenuOpen;
  Main.Items.Add(CommitMenu);
  FCommitItem := AddItem(CommitMenu, rsCommitMenu, ShortCut(VK_K, [ssModifier]),
    @MenuCommitClick);
  FCommitItem.Enabled := False;
  FComposeItem := AddItem(CommitMenu, rsComposeMenu, 0, @MenuComposeClick);
  FComposeItem.Enabled := False;
  FAbsorbItem := AddItem(CommitMenu, rsAbsorbMenu, 0, @MenuAbsorbClick);
  FAbsorbItem.Enabled := False;
  CommitMenu.Add(NewLine);
  { The Commit section's options, where they are found and in the
    palette; the chevron beside Amend has them too. }
  FSignOffMenuItem := AddItem(CommitMenu, rsSignOffItem, 0, @SignOffItemClick);
  FSkipHooksMenuItem := AddItem(CommitMenu, rsSkipHooksItem, 0, @SkipHooksItemClick);
  FCoAuthorsMenuItem := AddItem(CommitMenu, rsCoAuthorsItem, 0, @CoAuthorsItemClick);
  UpdateOptionItems;
  { The person in the Commit header, for the keyboard. }
  FIdentityItem := AddItem(CommitMenu, rsIdentityMenu, 0, @IdentityClick);
  FIdentityItem.Enabled := False;
  CommitMenu.Add(NewLine);
  { The commit menu of the commit shown, so cherry-pick, revert, reset
    and the rest are in the menu bar and the palette too. }
  FBranchCommitMenu := AddItem(CommitMenu, '', 0, nil);
  FPickCommitItem := AddItem(CommitMenu, rsBmCommitPick, 0, @MenuPickCommitClick);
  FillBranchCommitMenu;

  { Changes: what is done to a change or a changed file before it is
    committed (umain.discard.inc, umain.leaveout.inc, umain.conflicts.inc,
    umain.merge.inc, umain.revert.inc). }
  ChangesMenu := TMenuItem.Create(Main);
  ChangesMenu.Caption := rsChangesMenu;
  ChangesMenu.OnClick := @ChangesMenuOpen;
  Main.Items.Add(ChangesMenu);
  FDiscardItem := AddItem(ChangesMenu, rsDiscardChange, ShortCut(VK_BACK, [ssModifier, ssShift]),
    @MenuDiscardClick);
  FUndoDiscardItem := AddItem(ChangesMenu, rsUndoDiscard, ShortCut(VK_Z, [ssModifier, ssAlt]),
    @MenuUndoDiscardClick);
  FLeaveOutItem := AddItem(ChangesMenu, rsLeaveOutItem, ShortCut(VK_K, [ssModifier, ssAlt]),
    @MenuLeaveOutClick);
  FAbsorbChangeItem := AddItem(ChangesMenu, rsAbsorbItem, 0, @MenuAbsorbChangeClick);
  FAbsorbChangeItem.Enabled := False;
  ChangesMenu.Add(NewLine);
  FResolveItem := AddItem(ChangesMenu, rsResolveHere, ShortCut(VK_R, [ssModifier, ssShift]),
    @MenuResolveHereClick);
  FMergeEditorItem := AddItem(ChangesMenu, rsMergeEditorItem, ShortCut(VK_E, [ssModifier, ssShift]),
    @MenuMergeEditorClick);
  ChangesMenu.Add(NewLine);
  FRevertFileItem := AddItem(ChangesMenu, rsRevertFile, ShortCut(VK_BACK, [ssModifier, ssAlt]),
    @MenuRevertFileClick);
  FUndoRevertItem := AddItem(ChangesMenu, rsUndoRevert, 0, @MenuUndoRevertClick);
  UpdateDiscardItems;

  { The Branch menu: the verb first, then the branch from the list
    (umain.branches.inc). }
  BranchMenu := TMenuItem.Create(Main);
  BranchMenu.Caption := rsBranchMenu;
  BranchMenu.OnClick := @BranchMenuOpen;
  Main.Items.Add(BranchMenu);
  FUndoItem := AddItem(BranchMenu, rsUndoNone, 0, @MenuUndoClick);
  FRedoItem := AddItem(BranchMenu, rsRedoNone, 0, @MenuRedoClick);
  BranchMenu.Add(NewLine);
  FSwitchItem :=AddItem(BranchMenu, rsBmSwitchItem, ShortCut(VK_B, [ssModifier]),
    @MenuBranchListClick);
  FSwitchItem.Tag := Ord(blSwitch);
  FNewBranchItem := AddItem(BranchMenu, rsBmNewItem, 0, @MenuNewBranchClick);
  FMoveIncludedItem := AddItem(BranchMenu, rsToBranchMoveIncludedItem, 0, @MenuMoveIncludedClick);
  FNewPullItem := AddItem(BranchMenu, rsNewPullItem, 0, @MenuNewPullClick);
  FNewPullItem.Visible := Assigned(FForge);
  BranchMenu.Add(NewLine);
  FMergeItem := AddItem(BranchMenu, '', 0, @MenuBranchListClick);
  FMergeItem.Tag := Ord(blMerge);
  FRebaseItem := AddItem(BranchMenu, '', 0, @MenuBranchListClick);
  FRebaseItem.Tag := Ord(blRebase);
  BranchMenu.Add(NewLine);
  FCompareBranchItem := AddItem(BranchMenu, '', 0, @MenuBranchListClick);
  FCompareBranchItem.Tag := Ord(blBranchSince);
  FCompareBackItem := AddItem(BranchMenu, '', 0, @MenuBranchListClick);
  FCompareBackItem.Tag := Ord(blCurrentSince);
  BranchMenu.Add(NewLine);
  FUpstreamItem := AddItem(BranchMenu, '', 0, @MenuUpstreamClick);
  FFlowMenu := AddItem(BranchMenu, rsFlowMenu, 0, nil);
  FillFlowMenu;
  BranchMenu.Add(NewLine);
  FTagsItem := AddItem(BranchMenu, rsTagsItem, 0, @MenuTagsClick);
  FNewTagItem := AddItem(BranchMenu, rsNewTagItem, 0, @MenuNewTagClick);
  FPushTagsItem := AddItem(BranchMenu, rsPushTagsItem, 0, @MenuPushTagsClick);
  BranchMenu.Add(NewLine);
  FReflogItem := AddItem(BranchMenu, rsReflogItem, 0, @MenuReflogClick);
  FWorktreesItem := AddItem(BranchMenu, rsWorktreesItem, 0, @MenuWorktreesClick);
  UpdateBranchItems;

  { The Stash menu (umain.stash.inc). }
  StashMenu := TMenuItem.Create(Main);
  StashMenu.Caption := rsStashMenu;
  StashMenu.OnClick := @StashMenuOpen;
  Main.Items.Add(StashMenu);
  FStashAllItem := AddItem(StashMenu, rsStashAllItem, ShortCut(VK_S, [ssModifier, ssAlt]),
    @MenuStashAllClick);
  FStashChosenItem := AddItem(StashMenu, rsStashChosenItem, 0, @MenuStashChosenClick);
  StashMenu.Add(NewLine);
  FPopStashItem := AddItem(StashMenu, rsPopStashItem,
    ShortCut(VK_S, [ssModifier, ssAlt, ssShift]), @MenuPopStashClick);
  FApplyStashItem := AddItem(StashMenu, rsApplyStashItem, 0, @MenuApplyStashClick);
  StashMenu.Add(NewLine);
  FStashListItem := AddItem(StashMenu, rsStashListItem, 0, @MenuStashListClick);
  UpdateStashItems;

  ViewMenu := TMenuItem.Create(Main);
  ViewMenu.Caption := rsView;
  Main.Items.Add(ViewMenu);
  { Cmd with a digit picks a tab (uwindow), so the views take Cmd+Option
    with it on macOS, where Cmd+Shift+3 to 5 are the system's screen
    shots, and Ctrl+Shift elsewhere, where Ctrl+Alt is the repository
    commands' and AltGr types characters with the digits. }
  AddItem(ViewMenu, rsSummary, ShortCut(VK_1, ViewKeys), @MenuSummaryClick);
  AddItem(ViewMenu, rsRepoInfo, ShortCut(VK_I, [ssModifier, ssShift]), @MenuRepoInfoClick);
  AddItem(ViewMenu, rsRepoDiff, ShortCut(VK_2, ViewKeys), @MenuRepoDiffClick);
  AddItem(ViewMenu, rsCommitGraph, ShortCut(VK_3, ViewKeys), @MenuCommitGraphClick);
  AddItem(ViewMenu, rsCommandsMenu, ShortCut(VK_4, ViewKeys), @MenuCommandsClick);
  AddItem(ViewMenu, rsFilesMenu, ShortCut(VK_5, ViewKeys), @MenuFilesClick);
  FPullsItem := AddItem(ViewMenu, rsPullRequests, ShortCut(VK_6, ViewKeys),
    @MenuPullsClick);
  FPullsItem.Visible := Assigned(FForge);
  AddItem(ViewMenu, rsProjectMenu, ShortCut(VK_7, ViewKeys), @MenuProjectClick);
  { Cmd+J on macOS, Ctrl+J elsewhere, as VS Code's panel: Ctrl+` is a
    dead key on many layouts. }
  AddItem(ViewMenu, rsTerminalMenu, ShortCut(VK_J, [ssModifier]), @MenuTerminalClick);
  AddItem(ViewMenu, rsCmdLogMenu, 0, @MenuCmdLogClick);
  FChecksItem := AddItem(ViewMenu, rsChecksMenu, 0, @MenuChecksClick);
  FChecksItem.Visible := HasChecks;
  ViewMenu.Add(NewLine);
  FCompareMenu := AddItem(ViewMenu, rsCompareWith, 0, nil);
  RebuildCompareMenu;
  AddItem(ViewMenu, rsRefresh, ShortCut(VK_R, [ssModifier]), @MenuRefreshClick);
  ViewMenu.Add(NewLine);
  FOnlyChangesItem := AddItem(ViewMenu, rsOnlyChanges, ShortCut(VK_U, [ssModifier, ssShift]),
    @MenuOnlyChangesClick);
  FOnlyChangesItem.Checked := FOnlyChanges;
  Sub := AddItem(ViewMenu, rsContextLines, 0, nil);
  SetLength(FContextItems, Length(ContextChoices));
  for i := 0 to High(ContextChoices) do
  begin
    Item := AddItem(Sub, Format(rsNLines, [ContextChoices[i]]), 0, @MenuContextLinesClick);
    Item.Tag := ContextChoices[i];
    Item.RadioItem := True;
    Item.Checked := ContextChoices[i] = FContextLines;
    FContextItems[i] := Item;
  end;
  FSideItem := AddItem(ViewMenu, rsSideBySide, ShortCut(VK_S, [ssModifier, ssShift]),
    @MenuSideBySideClick);
  FSideItem.Checked := FSideBySide;
  FImageMenu := AddItem(ViewMenu, rsImageMenu, 0, nil);
  for m := Low(TGittanImageMode) to High(TGittanImageMode) do
  begin
    Item := AddItem(FImageMenu, ImageModeCaption(m), 0, @MenuImageModeClick);
    Item.Tag := Ord(m);
    Item.RadioItem := True;
    Item.Checked := m = FImageDiff.ShownMode;
    FImageModeItems[m] := Item;
  end;
  FMdPreviewItem := AddItem(ViewMenu, rsMarkdownPreview, ShortCut(VK_V, [ssModifier, ssShift]),
    @MenuMarkdownPreviewClick);
  FMdPreviewItem.Checked := FMdPreviewOn;
  FWrapItem := AddItem(ViewMenu, rsWordWrap, ShortCut(VK_W, [ssModifier, ssAlt]),
    @MenuWrapClick);
  FWrapItem.Checked := FWordWrap;
  FFoldMenu := AddItem(ViewMenu, rsFolding, 0, nil);
  AddItem(FFoldMenu, rsFold, ShortCut(VK_OEM_MINUS, [ssModifier, ssAlt]),
    @MenuFoldClick).Tag := cCommand_FoldingFoldAtCurLine;
  AddItem(FFoldMenu, rsUnfold, ShortCut(VK_OEM_PLUS, [ssModifier, ssAlt]),
    @MenuFoldClick).Tag := cCommand_FoldingUnfoldAtCurLine;
  AddItem(FFoldMenu, rsFoldAll, ShortCut(VK_OEM_MINUS, [ssModifier, ssAlt, ssShift]),
    @MenuFoldClick).Tag := cCommand_FoldAll;
  AddItem(FFoldMenu, rsUnfoldAll, ShortCut(VK_OEM_PLUS, [ssModifier, ssAlt, ssShift]),
    @MenuFoldClick).Tag := cCommand_UnfoldAll;
  ViewMenu.OnClick := @ViewMenuClick;
  FIgnoreSpaceItem := AddItem(ViewMenu, rsIgnoreSpace, ShortCut(VK_I, [ssModifier, ssAlt]),
    @MenuIgnoreSpaceClick);
  FIgnoreSpaceItem.Checked := FIgnoreWhitespace;
  FBlameItem := AddItem(ViewMenu, rsBlame, ShortCut(VK_B, [ssModifier, ssShift]),
    @MenuBlameClick);
  FBlameItem.Checked := FBlameOn;
  FTranslationsItem := AddItem(ViewMenu, rsTranslations, ShortCut(VK_L, [ssModifier, ssAlt]),
    @MenuTranslationsClick);
  FTranslationsItem.Checked := FTranslations;
  FReviewItem := AddItem(ViewMenu, rsReviewComments, ShortCut(VK_M, [ssModifier, ssShift]),
    @MenuReviewCommentsClick);
  FReviewItem.Checked := FShowComments;
  FReviewItem.Enabled := Assigned(FForge);
  ViewMenu.Add(NewLine);
  AddItem(ViewMenu, rsZoomIn, ShortCut(VK_OEM_PLUS, [ssModifier]), @MenuZoomInClick);
  AddItem(ViewMenu, rsZoomOut, ShortCut(VK_OEM_MINUS, [ssModifier]), @MenuZoomOutClick);
  AddItem(ViewMenu, rsZoomReset, ShortCut(VK_0, [ssModifier]), @MenuZoomResetClick);
  AddItem(ViewMenu, rsFont, 0, @MenuFontClick);
  { The lexer of the text shown, seldom changed, so not a menu of its
    own; the header's lexer name offers the same list with a filter. }
  FSyntaxMenu := AddItem(ViewMenu, rsSyntax, 0, nil);
  BuildSyntaxMenu;
  Sub := AddItem(ViewMenu, rsSyntaxTheme, 0, nil);
  SetLength(FThemeItems, Length(SyntaxThemes));
  for i := 0 to High(SyntaxThemes) do
  begin
    { VS Code's themes, after Gittan's own. }
    if i = BuiltinThemeCount then
      Sub.Add(NewLine);
    Item := AddItem(Sub, ThemeItemCaption(i, FDark), 0, @MenuSyntaxThemeClick);
    Item.Tag := i;
    Item.RadioItem := True;
    Item.Checked := i = FSyntaxTheme;
    Item.Enabled := SyntaxThemeFits(i, FDark);
    FThemeItems[i] := Item;
  end;
  {$IF DEFINED(LCLWin32) OR DEFINED(LCLGtk3)}
  ViewMenu.Add(NewLine);
  FMenuBarItem := AddItem(ViewMenu, rsMenuBar, 0, @MenuMenuBarClick);
  FMenuBarItem.Checked := App.Settings.MenuBar;
  {$ENDIF}

  GoMenu := TMenuItem.Create(Main);
  GoMenu.Caption := rsGo;
  Main.Items.Add(GoMenu);
  FPaletteItem := AddItem(GoMenu, rsCommandPalette, ShortCut(VK_P, [ssModifier]),
    @MenuPaletteClick);
  GoMenu.Add(NewLine);
  { Cmd+[ and Cmd+] as in Xcode and Safari; Alt+Left and Alt+Right
    elsewhere, as in a browser there. }
  {$IFDEF LCLCocoa}
  FBackItem := AddItem(GoMenu, rsBack, ShortCut(VK_OEM_4, [ssModifier]), @MenuBackClick);
  FForwardItem := AddItem(GoMenu, rsForward, ShortCut(VK_OEM_6, [ssModifier]),
    @MenuForwardClick);
  {$ELSE}
  FBackItem := AddItem(GoMenu, rsBack, ShortCut(VK_LEFT, [ssAlt]), @MenuBackClick);
  FForwardItem := AddItem(GoMenu, rsForward, ShortCut(VK_RIGHT, [ssAlt]), @MenuForwardClick);
  {$ENDIF}
  NavUpdateItems;
  { On macOS the tabs are stepped through from the Window menu. }
  {$IFNDEF LCLCocoa}
  GoMenu.Add(NewLine);
  AddItem(GoMenu, rsNextTab, ShortCut(VK_OEM_6, [ssModifier, ssShift]), @MenuNextTabClick);
  AddItem(GoMenu, rsPrevTab, ShortCut(VK_OEM_4, [ssModifier, ssShift]), @MenuPrevTabClick);
  {$ENDIF}
  GoMenu.Add(NewLine);
  AddItem(GoMenu, rsFilterFiles, ShortCut(VK_F, [ssModifier, ssShift]), @MenuFilterFilesClick);
  GoMenu.Add(NewLine);
  AddItem(GoMenu, rsGoToDefinition, ShortCut(VK_F12, []), @MenuGoToDefinitionClick);
  { As VS Code's Cmd+Shift+O, which is Open Repository here; Cmd+Enter
    is the commit message's and the tree filter's own. }
  AddItem(GoMenu, rsGoToSymbol, ShortCut(VK_O, [ssModifier, ssAlt]), @MenuGoToSymbolClick);
  AddItem(GoMenu, rsGoToRepoSymbol, ShortCut(VK_T, [ssModifier, ssShift]),
    @MenuGoToRepoSymbolClick);
  { Cmd+Y alone is the editor's delete-line key, which gets the key first. }
  AddItem(GoMenu, rsChangedSymbols, ShortCut(VK_Y, [ssModifier, ssShift]),
    @MenuChangedSymbolsClick);
  AddItem(GoMenu, rsCallers, ShortCut(VK_C, [ssModifier, ssShift]), @MenuCallersClick);
  FCodeHistoryItem := AddItem(GoMenu, rsHistory, ShortCut(VK_H, [ssModifier, ssShift]),
    @MenuHistoryClick);
  FTimelapseItem := AddItem(GoMenu, rsTimelapse, ShortCut(VK_H, [ssModifier, ssAlt]),
    @MenuTimelapseClick);
  FGoFileHistoryItem := AddItem(GoMenu, rsGoFileHistory, 0, @MenuGoFileHistoryClick);
  GoMenu.Add(NewLine);
  AddItem(GoMenu, rsNextChange, ShortCut(VK_F7, []), @MenuNextChangeClick);
  AddItem(GoMenu, rsPrevChange, ShortCut(VK_F7, [ssShift]), @MenuPrevChangeClick);
  AddItem(GoMenu, rsNextConflict, ShortCut(VK_F6, []), @MenuNextConflictClick);
  AddItem(GoMenu, rsPrevConflict, ShortCut(VK_F6, [ssShift]), @MenuPrevConflictClick);
  GoMenu.Add(NewLine);
  AddItem(GoMenu, rsNextFile, ShortCut(VK_F8, []), @MenuNextFileClick);
  AddItem(GoMenu, rsPrevFile, ShortCut(VK_F8, [ssShift]), @MenuPrevFileClick);
  GoMenu.Add(NewLine);
  FOlderCommitItem := AddItem(GoMenu, rsOlderCommit, ShortCut(VK_F9, []), @MenuOlderCommitClick);
  FNewerCommitItem := AddItem(GoMenu, rsNewerCommit, ShortCut(VK_F9, [ssShift]),
    @MenuNewerCommitClick);

  { What an agent does (umain.ai.inc), all in one menu that shows while
    the AI features are on (UpdateAIReviewItems): the commit's message
    and its split, the review of the changes, and what is to be read.
    It is made visible and hidden later, since Cocoa places the menus
    after one made hidden one place too early. }
  FAIMenu := TMenuItem.Create(Main);
  FAIMenu.Caption := rsAIMenuTitle;
  Main.Items.Add(FAIMenu);
  FMessageItem := AddItem(FAIMenu, rsWriteMessageMenu, ShortCut(VK_K, [ssModifier,
    ssShift]), @MessageActionClick);
  FSplitItem := AddItem(FAIMenu, rsSplitMenu, 0, @MenuSplitClick);
  FAIMenu.Add(NewLine);
  FAIReviewItem := AddItem(FAIMenu, rsAIReviewMenu, ShortCut(VK_R, [ssModifier, ssAlt]),
    @MenuAIReviewClick);
  FAIClearItem := AddItem(FAIMenu, rsAIClearMenu, 0, @MenuAIClearClick);
  FAIMenu.Add(NewLine);
  FSummarizeItem := AddItem(FAIMenu, rsSummarizeMenu, 0, @MenuSummarizeClick);
  FWhyItem := AddItem(FAIMenu, rsWhyAIMenu, 0, @MenuWhyClick);
  FAskFilesItem := AddItem(FAIMenu, rsAskFilesMenu, 0, @MenuAskFilesClick);

  ToolsMenu := TMenuItem.Create(Main);
  ToolsMenu.Caption := rsTools;
  ToolsMenu.OnClick := @ToolsMenuClick;
  Main.Items.Add(ToolsMenu);
  AddItem(ToolsMenu, rsInstallCli, 0, @MenuInstallCliClick);
  FUninstallCliItem := AddItem(ToolsMenu, rsUninstallCli, 0, @MenuUninstallCliClick);
  ToolsMenu.Add(NewLine);
  AddItem(ToolsMenu, rsCheckUpdates, 0, @MenuCheckUpdatesClick);
  {$IFNDEF LCLCocoa}
  ToolsMenu.Add(NewLine);
  AddItem(ToolsMenu, rsSettings, ShortCut(VK_OEM_COMMA, [ssModifier]), @MenuSettingsClick);
  AddItem(ToolsMenu, rsAbout, 0, @MenuAboutClick);
  {$ENDIF}

  { The extensions' commands, filled from the registry (RebuildExtMenu). }
  FExtMenu := TMenuItem.Create(Main);
  FExtMenu.Caption := rsExtensionsMenu;
  Main.Items.Add(FExtMenu);

  { The menus a Mac application has: Window, with the tabs, and Help,
    whose search field macOS adds itself, searching the menus too. }
  {$IFDEF LCLCocoa}
  WindowMenu := TMenuItem.Create(Main);
  WindowMenu.Caption := rsWindowMenu;
  Main.Items.Add(WindowMenu);
  AddItem(WindowMenu, rsMinimize, ShortCut(VK_M, [ssModifier]), @MenuMinimizeClick);
  AddItem(WindowMenu, rsZoom, 0, @MenuZoomWindowClick);
  WindowMenu.Add(NewLine);
  AddItem(WindowMenu, rsNextTab, ShortCut(VK_OEM_6, [ssModifier, ssShift]), @MenuNextTabClick);
  AddItem(WindowMenu, rsPrevTab, ShortCut(VK_OEM_4, [ssModifier, ssShift]), @MenuPrevTabClick);
  WindowMenu.Add(NewLine);
  AddItem(WindowMenu, rsBringAllToFront, 0, @MenuBringAllToFrontClick);
  {$ENDIF}
  HelpMenu := TMenuItem.Create(Main);
  HelpMenu.Caption := rsHelpMenu;
  Main.Items.Add(HelpMenu);
  AddItem(HelpMenu, rsHelpWebsite, 0, @MenuHelpWebsiteClick);
  AddItem(HelpMenu, rsHelpReleases, 0, @MenuHelpReleasesClick);
  AddItem(HelpMenu, rsHelpIssue, 0, @MenuHelpIssueClick);
end;

{ Edit > Undo, Cut, Copy and the rest act on the focused control: the
  editor through its commands; on macOS anything else through the first
  responder, as Cocoa's own Edit menu does, so a native field keeps its
  undo; elsewhere a field or memo through its own methods. }
procedure TRepoFrame.EditAction(AAction: TEditAction);
const
  EdCommands: array[TEditAction] of integer = (cCommand_Undo, cCommand_Redo,
    cCommand_ClipboardCut, cCommand_ClipboardCopy, cCommand_ClipboardPaste, cCommand_SelectAll);
  {$IFDEF LCLCocoa}
  Selectors: array[TEditAction] of string = ('undo:', 'redo:', 'cut:', 'copy:', 'paste:',
    'selectAll:');
  {$ENDIF}
var
  C: TWinControl;
begin
  C := Screen.ActiveControl;
  if C is TGittanTermView then
  begin
    case AAction of
      eaCopy: TGittanTermView(C).CopySelection;
      eaPaste: TGittanTermView(C).PasteClipboard;
      eaSelectAll: TGittanTermView(C).SelectAll;
    end;
    Exit;
  end;
  if C is TGittanConsole then
  begin
    case AAction of
      eaCopy: TGittanConsole(C).CopySelection;
      eaSelectAll: TGittanConsole(C).SelectAll;
    end;
    Exit;
  end;
  if C is TGittanCmdLogView then
  begin
    if AAction = eaCopy then
      TGittanCmdLogView(C).CopySelection;
    Exit;
  end;
  if C is TGittanSearchView then
  begin
    if AAction = eaCopy then
      TGittanSearchView(C).CopySelection;
    Exit;
  end;
  if C is TATSynEdit then
  begin
    TATSynEdit(C).DoCommand(EdCommands[AAction], TATCommandInvoke.AppInternal);
    Exit;
  end;
  {$IFDEF LCLCocoa}
  SendEditAction(Selectors[AAction]);
  {$ELSE}
  if C is TCustomEdit then
    case AAction of
      eaUndo: TCustomEdit(C).Undo;
      { Windows' edit keeps one step, which an undo again takes back
        (EM_UNDO); GTK 3's has no undo in the LCL. }
      eaRedo: TCustomEdit(C).Undo;
      eaCut: TCustomEdit(C).CutToClipboard;
      eaCopy: TCustomEdit(C).CopyToClipboard;
      eaPaste: TCustomEdit(C).PasteFromClipboard;
      eaSelectAll: TCustomEdit(C).SelectAll;
    end;
  {$ENDIF}
end;

procedure TRepoFrame.MenuEditActionClick(Sender: TObject);
begin
  EditAction(TEditAction(TMenuItem(Sender).Tag));
end;

procedure TRepoFrame.MenuMinimizeClick(Sender: TObject);
begin
  FWindow.WindowState := wsMinimized;
end;

procedure TRepoFrame.MenuZoomWindowClick(Sender: TObject);
begin
  {$IFDEF LCLCocoa}
  ZoomWindow(FWindow.Handle);
  {$ENDIF}
end;

procedure TRepoFrame.MenuBringAllToFrontClick(Sender: TObject);
begin
  Application.BringToFront;
end;

procedure TRepoFrame.MenuHelpWebsiteClick(Sender: TObject);
begin
  OpenURL(GittanSite);
end;

procedure TRepoFrame.MenuHelpReleasesClick(Sender: TObject);
begin
  OpenURL(GittanSource + '/releases');
end;

procedure TRepoFrame.MenuHelpIssueClick(Sender: TObject);
begin
  OpenURL(GittanSource + '/issues/new');
end;

{ Automatic and Plain text first, then the lexer list, which is long
  (hundreds of entries), grouped into one submenu per initial letter. The
  item caption is the lexer name; the hint keeps it without the
  accelerator ampersands the widgetset may insert. }
procedure TRepoFrame.BuildSyntaxMenu;
begin
  FAutoLexerItem := TMenuItem.Create(FSyntaxMenu);
  FAutoLexerItem.Caption := rsAutomatic;
  FAutoLexerItem.OnClick := @MenuAutoLexerClick;
  FSyntaxMenu.Add(FAutoLexerItem);
  FPlainTextItem := TMenuItem.Create(FSyntaxMenu);
  FPlainTextItem.Caption := rsPlainText;
  FPlainTextItem.OnClick := @MenuSyntaxClick;
  FSyntaxMenu.Add(FPlainTextItem);
  FSyntaxMenu.Add(NewLine);
  if App.Lexers.Loaded then
    AddLexerItems;
end;

{ The lexers in groups by initial, once they are loaded. }
procedure TRepoFrame.AddLexerItems;
var
  Names: TStringList;
  Group, Item: TMenuItem;
  LexName, Initial, LastInitial: string;
begin
  Names := TStringList.Create;
  try
    App.Lexers.GetNames(Names);
    Group := nil;
    LastInitial := '';
    for LexName in Names do
    begin
      Initial := UpperCase(Copy(LexName, 1, 1));
      if not (Initial[1] in ['A'..'Z']) then
        Initial := '#';
      if (Group = nil) or (Initial <> LastInitial) then
      begin
        Group := TMenuItem.Create(FSyntaxMenu);
        Group.Caption := Initial;
        FSyntaxMenu.Add(Group);
        LastInitial := Initial;
      end;
      Item := TMenuItem.Create(Group);
      Item.Caption := LexName;
      Item.Hint := LexName;
      Item.OnClick := @MenuSyntaxClick;
      Group.Add(Item);
    end;
  finally
    Names.Free;
  end;
end;

{ The lexers load in a thread (TGittanLexers.Load); the Syntax menu gets
  them when they are in, unless it is not built yet and takes them itself. }
procedure TRepoFrame.LexersLoaded(Sender: TObject);
begin
  if App.Lexers.Errors <> '' then
    DebugLn(App.Lexers.Errors);
  if not App.Lexers.HasLexers then
    FStatus.ShowMessage(rsNoLexers, stBad, 0);
  if FSyntaxMenu <> nil then
  begin
    AddLexerItems;
    UpdateSyntaxChecks;
  end;
end;

procedure TRepoFrame.MenuOpenClick(Sender: TObject);
var
  Dlg: TOpenDialog;
begin
  Dlg := TOpenDialog.Create(nil);
  try
    if Dlg.Execute then
      OpenFile(Dlg.FileName);
  finally
    Dlg.Free;
  end;
end;

procedure TRepoFrame.MenuSyntaxClick(Sender: TObject);
begin
  FManualLexer := True;
  if Sender = FPlainTextItem then
    SetLexer(nil)
  else
    SetLexer(App.Lexers.ByName(TMenuItem(Sender).Hint));
end;

procedure TRepoFrame.MenuAutoLexerClick(Sender: TObject);
begin
  FManualLexer := False;
  SetLexer(AutoLexer);
end;

{ The header's lexer name: the View > Syntax choices in one list with a
  filter, the current one checked. }
procedure TRepoFrame.HeaderLexer(Sender: TObject; const AScreenRect: TRect);
var
  Current: string;
  i: integer;
begin
  if ShownLexer = nil then
    Current := ''
  else
    Current := ShownLexer.LexerName;
  FSyntaxPopup.Clear;
  FSyntaxPopup.Add(StripHotkey(rsAutomatic), '', not FManualLexer, 0);
  FSyntaxPopup.Add(StripHotkey(rsPlainText), '', FManualLexer and (Current = ''), 1);
  FSyntaxPopup.AddHeader('');
  FSyntaxPopupNames.Clear;
  if App.Lexers.Loaded then
    App.Lexers.GetNames(FSyntaxPopupNames);
  for i := 0 to FSyntaxPopupNames.Count - 1 do
    FSyntaxPopup.Add(FSyntaxPopupNames[i], '', FManualLexer and
      (FSyntaxPopupNames[i] = Current), i + 2);
  FSyntaxPopup.Popup(AScreenRect);
end;

procedure TRepoFrame.SyntaxPopupPick(Sender: TObject; AIndex: integer);
var
  Pick: PtrInt;
begin
  Pick := FSyntaxPopup.TagOf(AIndex);
  if Pick = 0 then
    MenuAutoLexerClick(nil)
  else if Pick = 1 then
    MenuSyntaxClick(FPlainTextItem)
  else if (Pick >= 2) and (Pick - 2 < FSyntaxPopupNames.Count) then
  begin
    FManualLexer := True;
    SetLexer(App.Lexers.ByName(FSyntaxPopupNames[Pick - 2]));
  end;
end;

{ ---------------------------------------------------------------------------
  Files and lexers
  --------------------------------------------------------------------------- }

{ The lexer the shown text gets by itself: from the file name, or the
  Diff lexer for the repository diff. }
function TRepoFrame.AutoLexer: TecSyntAnalyzer;
begin
  case FView of
    gvChanges: Result := App.Lexers.ForFile(FCurrentPath, FRepo.Root);
    gvRepoDiff: Result := App.Lexers.ByName(rsDiffLexer);
    gvFile: Result := App.Lexers.ForFile(Edit.FileName);
    gvBlob: Result := App.Lexers.ForFile(FBlobPath, FRepo.Root);
    gvHistory: Result := App.Lexers.ForFile(FHistoryPath, FRepo.Root);
    gvMerge: Result := App.Lexers.ForFile(FMergePath, FRepo.Root);
    else
      Result := nil;
  end;
end;

{ The lexer of the text shown: the merge editor's in its view. }
function TRepoFrame.ShownLexer: TecSyntAnalyzer;
begin
  if FView = gvMerge then
    Result := FMergeView.Lexer
  else
    Result := FAdapter.Lexer;
end;

procedure TRepoFrame.SetEditorLexer(AEd: TATSynEdit; ALexer: TecSyntAnalyzer);
begin
  AdapterOf(AEd).Lexer := ALexer;
  { Assigning a lexer does not parse anything yet; a change event from line 0
    starts the adapter's background parse of the whole text. }
  if ALexer <> nil then
    AEd.DoEventChange(0);
  AEd.Update;
end;

{ Both editors show the same file, so they get the same lexer; the old
  side only while it is shown. The merge editor's panes take it in its
  view. }
procedure TRepoFrame.SetLexer(ALexer: TecSyntAnalyzer);
begin
  if FView = gvMerge then
  begin
    FMergeView.Lexer := ALexer;
    UpdateStatus;
    Exit;
  end;
  SetEditorLexer(Edit, ALexer);
  if FEditOld.Visible then
    SetEditorLexer(FEditOld, ALexer);
  UpdateStatus;
end;

{ Replaces the text with generated content that belongs to no file. A
  read-only ATSynEdit ignores assignments to Text, so read-only mode is
  lifted while the text is replaced. The load empties both bookmark
  lists, so the diff colors of the text before go with it. }
procedure TRepoFrame.ShowText(AEd: TATSynEdit; const AText: string;
  ALexer: TecSyntAnalyzer);
var
  i: integer;
begin
  if AEd = Edit then
  begin
    FlushEdit;
    LeaveEdit;
  end;
  AdapterOf(AEd).Lexer := nil;
  AEd.Gaps.Clear;
  ResetLineNumbers(AEd);
  AEd.ModeReadOnly := False;
  AEd.Text := UTF8Decode(AText);
  AEd.Update(True);
  AEd.ModeReadOnly := True;
  AEd.FileName := '';
  AEd.Modified := False;
  AEd.DoCaretSingle(0, 0);
  AEd.LineTop := 0;
  { The text comes with every line in the "added" state; MarkLine sets
    the states of the diff. }
  for i := 0 to AEd.Strings.Count - 1 do
    AEd.Strings.LinesState[i] := TATLineState.None;
  SetLineStatesBand(AEd, True);
  SetEditorLexer(AEd, ALexer);
end;

{ What FFileStamp keeps of a file shown: FileStatStamp, which a tool
  that keeps the modification time does not fool, but which looks at a
  symbolic link itself, so the age of the file it leads to too. }
function ShownFileStamp(const AFileName: string): string;
begin
  Result := FileStatStamp(AFileName) + '/' + IntToStr(FileAge(AFileName));
end;

{ AFileName is not a const: callers pass FEditPath, which LeaveEdit
  clears, and a const would then name freed memory. }
procedure TRepoFrame.OpenFile(AFileName: string; ARaw: boolean);
var
  Failure: string;
begin
  { A file dropped while a repository opens is shown instead. }
  AbandonOpenJob;
  FlushEdit;
  LeaveEdit;
  { Show as Text or as Binary holds until another file is shown, this one
    too; the same one opened keeps it. }
  if AFileName <> IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(FPlainPath) then
    FPlainPath := '';
  if AFileName <> IncludeTrailingPathDelimiter(FRepo.Root) + SetDirSeparators(FBinaryPath) then
    FBinaryPath := '';
  { The editor's LoadFromFile does nothing for a missing file and raises
    nothing: the text of the view before would pass for the file's, open
    to edits and to a save over its name. }
  if not FileExists(AFileName) then
  begin
    ShowSummary;
    UpdateChangeNav;
    BannerError(Format(rsOpenFileFailed, [ExtractFileName(AFileName)]), rsOpenFileGone);
    Exit;
  end;
  if FTranslations and not ARaw and IsPoPath(AFileName) then
  begin
    ShowTranslationFile(AFileName);
    UpdateChangeNav;
    Exit;
  end;
  if IsBinaryFile(AFileName) then
  begin
    ShowBinaryFile(AFileName);
    UpdateChangeNav;
    Exit;
  end;
  FAdapter.Lexer := nil;
  ResetLineNumbers(Edit);
  Edit.ModeReadOnly := False;
  { A large file's load pumps messages for its progress, where the tab
    may be closed (InNestedLoop) or the watcher's refresh come. }
  HoldRefresh;
  Failure := '';
  { Before the read: a write while it reads makes the stamp an older
    one's, and the next jump reads the file again. }
  FFileStamp := ShownFileStamp(AFileName);
  try
    try
      Edit.LoadFromFile(AFileName, []);
    except
      { No permission, or locked by another program on Windows. }
      on E: Exception do
      begin
        Failure := E.Message;
        if Failure = '' then
          Failure := E.ClassName;
      end;
    end;
  finally
    ReleaseRefresh;
  end;
  Edit.ModeReadOnly := True;
  { The load emptied the editor before it failed: the view before cannot
    stay, so the summary comes. }
  if Failure <> '' then
  begin
    ShowSummary;
    UpdateChangeNav;
    BannerError(Format(rsOpenFileFailed, [ExtractFileName(AFileName)]), Failure);
    Exit;
  end;
  SetLineStatesBand(Edit, False);
  Edit.FileName := AFileName;
  FHeader.SetFile(AFileName, -1);
  FSummary.Selected := '';
  FCurrentPath := '';
  FManualLexer := False;
  FView := gvFile;
  { One of the repository's own files is open to edits. }
  if RepoFileName(AFileName) then
    BeginEdit(AFileName);
  { The exclude file has .gitignore's syntax but not its name. }
  if (AFileName <> '') and (AFileName = FExcludePath) then
    SetLexer(App.Lexers.ByName(rsGitignoreLexer))
  else
    SetLexer(App.Lexers.ForFile(AFileName));
  LockNote;
  UpdateChangeNav;
  ShowEditor;
  UpdateCaption;
end;

{ ---------------------------------------------------------------------------
  Diff colors
  ---------------------------------------------------------------------------
  Added and deleted lines get a background through the editor's second
  bookmark list: a bookmark there colors its line but draws no gutter icon.
  The kind picks the color. }
{ The commit index as an attribute's TagEx, which is a byte. }
function HistoryTagEx(ACommit: integer): integer;
begin
  Result := Max(-1, Min(ACommit, 127));
end;

procedure TRepoFrame.EditCalcBookmarkColor(Sender: TObject; ABookmarkKind: integer;
  var AColor: TColor);
var
  T: TDiffTones;
begin
  { A faint tint of the editor background, so the syntax colors still
    read on top of it; a gap and a filler row take the gutter's shade, a
    legend row of the history view a cool one, a row of the history
    the tint of its commit, and the lines of a conflict a violet for the
    markers, a blue for our side, a grey for the base and an amber for
    theirs. }
  if ABookmarkKind >= bmHistoryBase then
  begin
    AColor := HistoryColor(ABookmarkKind - bmHistoryBase, htRow);
    Exit;
  end;
  if ABookmarkKind >= bmHistoryNew then
  begin
    AColor := HistoryColor(ABookmarkKind - bmHistoryNew, htWord);
    Exit;
  end;
  T := DiffTones(FDark);
  if FDark then
    case ABookmarkKind of
      bmAdded: AColor := T.AddedRow;
      bmDeleted: AColor := T.DeletedRow;
      bmGap: AColor := RGBToColor(44, 44, 46);
      bmFiller: AColor := RGBToColor(37, 37, 38);
      bmCommit: AColor := RGBToColor(40, 46, 58);
      bmConflictMarker: AColor := RGBToColor(74, 44, 92);
      bmConflictOurs: AColor := RGBToColor(30, 46, 72);
      bmConflictBase: AColor := RGBToColor(46, 46, 48);
      bmConflictTheirs: AColor := RGBToColor(62, 52, 28);
      bmFuzzy: AColor := RGBToColor(62, 52, 28);
      bmUntranslated: AColor := T.DeletedRow;
      bmLeftOutAdded: AColor := T.LeftOutAdded;
      bmLeftOutDeleted: AColor := T.LeftOutDeleted;
    end
  else
    case ABookmarkKind of
      bmAdded: AColor := T.AddedRow;
      bmDeleted: AColor := T.DeletedRow;
      bmGap: AColor := RGBToColor(238, 238, 238);
      bmFiller: AColor := RGBToColor(246, 246, 246);
      bmCommit: AColor := RGBToColor(226, 232, 240);
      bmConflictMarker: AColor := RGBToColor(232, 214, 246);
      bmConflictOurs: AColor := RGBToColor(221, 235, 255);
      bmConflictBase: AColor := RGBToColor(236, 236, 236);
      bmConflictTheirs: AColor := RGBToColor(255, 241, 208);
      bmFuzzy: AColor := RGBToColor(255, 241, 208);
      bmUntranslated: AColor := T.DeletedRow;
      bmLeftOutAdded: AColor := T.LeftOutAdded;
      bmLeftOutDeleted: AColor := T.LeftOutDeleted;
    end;
end;

{ The shade of a word that differs, on top of the line's tint: the same
  hue, strong enough to be told from the line, faint enough for the
  syntax colors to read. }
function TRepoFrame.WordColor(ATag: integer): TColor;
begin
  case ATag of
    tagWordAdded: Result := DiffTones(FDark).AddedWord;
    tagWordDeleted: Result := DiffTones(FDark).DeletedWord;
    else
      Result := clNone;
  end;
end;

{ Marks ASpans of row ARow, an added ('+') or deleted ('-') line, through
  the editor's attribs: a line part with only a background color, so the
  lexer's text color stays. AOffset is added to every span, for a text
  that keeps the diff marker in its first column. }
procedure TRepoFrame.MarkWords(AEd: TATSynEdit; ARow: integer; const ASpans: TGittanSpans;
  AChange: char; AOffset: integer);
var
  Part: TATLinePart;
  WordTag, i: integer;
begin
  if ASpans = nil then
    Exit;
  case AChange of
    '+': WordTag := tagWordAdded;
    '-': WordTag := tagWordDeleted;
    else
      Exit;
  end;
  InitLinePart(Part);
  Part.ColorBG := WordColor(WordTag);
  for i := 0 to High(ASpans) do
    AEd.Attribs.Add(Point(ASpans[i].Start + AOffset, ARow), Point(ASpans[i].Len, 0),
      TATMarkerTags.Init(WordTag, 0), @Part);
end;

{ After a theme change: the word marks take the colors of the new theme. }
type
  THistoryPalette = array[0..5, THistoryTone] of array[0..2] of byte;

const
  { The colors of the history view's commits, taken in turn. Six hues
    in OKLCH (245 blue, 55 orange, 285 violet, 195 teal, 330 pink, 110
    olive), each tone at one lightness and chroma, so every hue looks as
    light as the others: the rows at L 0.935 (light) and 0.32 (dark),
    the words at 0.86 and 0.42, the swatch at 0.60 and 0.75, which
    keeps it at 3.4:1 or more against the background. The hues keep
    away from the diff's red and green, which mean deleted and added
    elsewhere, and are ordered so that neighbours differ the most. }
  HistoryLight: THistoryPalette = (
    ((204, 238, 255), (152, 216, 255), (4, 134, 211)),
    ((255, 225, 199), (255, 192, 145), (194, 99, 0)),
    ((229, 229, 255), (202, 200, 255), (121, 112, 213)),
    ((191, 246, 245), (122, 230, 229), (0, 154, 156)),
    ((255, 221, 251), (247, 185, 240), (176, 91, 170)),
    ((235, 237, 195), (213, 215, 137), (135, 134, 0)));
  HistoryDark: THistoryPalette = (
    ((21, 54, 79), (25, 81, 123), (96, 182, 250)),
    ((74, 42, 18), (114, 62, 20), (237, 150, 88)),
    ((48, 46, 80), (73, 69, 124), (166, 161, 253)),
    ((0, 60, 60), (0, 91, 92), (0, 199, 199)),
    ((68, 39, 65), (104, 57, 100), (220, 143, 213)),
    ((53, 53, 11), (80, 81, 3), (179, 181, 73)));
  { The same for red-green color blindness (ColorBlindTones): one hue
    with another lightness, red and green, which the commonest color
    blindness sees alike, cannot tell commits apart, so these vary the
    lightness as well and keep every pair of a tone apart under
    deuteranopia, protanopia and tritanopia (Machado's simulation, CIE
    Lab distance 11 or more for the rows, 13 for the words and the
    swatches, where the palette above comes to 0.5 under deuteranopia).
    The swatch stays at 4.5:1 or more against the background. The diff
    is blue and orange then, so green may be used here. }
  HistoryCBLight: THistoryPalette = (
    ((204, 211, 251), (158, 169, 222), (15, 92, 190)),
    ((224, 208, 170), (190, 175, 137), (131, 110, 6)),
    ((248, 195, 214), (220, 152, 178), (210, 56, 132)),
    ((190, 247, 251), (105, 208, 216), (4, 131, 139)),
    ((239, 248, 205), (161, 180, 104), (78, 97, 31)),
    ((222, 251, 230), (195, 226, 205), (8, 103, 58)));
  HistoryCBDark: THistoryPalette = (
    ((67, 67, 105), (97, 98, 158), (138, 145, 254)),
    ((92, 66, 34), (127, 97, 63), (209, 143, 53)),
    ((31, 27, 61), (57, 50, 100), (194, 180, 255)),
    ((29, 75, 75), (3, 116, 117), (100, 222, 222)),
    ((60, 14, 32), (107, 39, 64), (246, 101, 154)),
    ((44, 31, 0), (76, 53, 0), (220, 188, 138)));
  { A line older than the history (commit -1) in the same lightness. }
  HistoryGreyLight: array[THistoryTone] of byte = (233, 209, 128);
  HistoryGreyDark: array[THistoryTone] of byte = (51, 77, 174);

{ The color of commit AIndex of the history view in tone ATone: the
  palette's colors in turn, as tints of the editor background in the
  way of the diff colors. A line older than the history (AIndex -1)
  gets a grey. }
function TRepoFrame.HistoryColor(AIndex: integer; ATone: THistoryTone): TColor;
var
  C: array[0..2] of byte;
begin
  if AIndex < 0 then
  begin
    if FDark then
      C[0] := HistoryGreyDark[ATone]
    else
      C[0] := HistoryGreyLight[ATone];
    Exit(RGBToColor(C[0], C[0], C[0]));
  end;
  if FColorBlind then
    if FDark then
      C := HistoryCBDark[AIndex mod Length(HistoryCBDark), ATone]
    else
      C := HistoryCBLight[AIndex mod Length(HistoryCBLight), ATone]
  else if FDark then
    C := HistoryDark[AIndex mod Length(HistoryDark), ATone]
  else
    C := HistoryLight[AIndex mod Length(HistoryLight), ATone];
  Result := RGBToColor(C[0], C[1], C[2]);
end;

{ Sets row ARow, a legend row of the history view, in bold and in the
  editor's text color: the lexer would otherwise color the words of
  the summary as code. The swatch at its start is colored on top. }
procedure TRepoFrame.MarkHeader(AEd: TATSynEdit; ARow: integer);
var
  Part: TATLinePart;
begin
  InitLinePart(Part);
  Part.ColorFont := AEd.Colors.TextFont;
  Part.FontStyles := afsFontBold;
  AEd.Attribs.Add(Point(0, ARow), Point(AEd.Strings.LinesLen[ARow], 0),
    TATMarkerTags.Init(tagHistoryHeader, 0), @Part);
end;

procedure TRepoFrame.RecolorWords(AEd: TATSynEdit);
var
  Item: TATMarkerItem;
  i: integer;
begin
  for i := 0 to AEd.Attribs.Count - 1 do
  begin
    Item := AEd.Attribs[i];
    if (Item.Tag = tagWordAdded) or (Item.Tag = tagWordDeleted) then
    begin
      Item.LinePart.ColorBG := WordColor(Item.Tag);
      AEd.Attribs[i] := Item;
    end
    else if Item.Tag = tagHistoryHeader then
    begin
      Item.LinePart.ColorFont := AEd.Colors.TextFont;
      AEd.Attribs[i] := Item;
    end
    else if Item.Tag = tagHistoryWord then
    begin
      Item.LinePart.ColorBG := HistoryColor(Item.TagEx, htWord);
      AEd.Attribs[i] := Item;
    end
    else if Item.Tag = tagHistorySwatch then
    begin
      Item.LinePart.ColorFont := HistoryColor(Item.TagEx, htSwatch);
      AEd.Attribs[i] := Item;
    end
    else if Item.Tag = tagPoContext then
    begin
      Item.LinePart.ColorFont := AEd.Colors.GutterFont;
      AEd.Attribs[i] := Item;
    end;
  end;
end;

{ AChange is the first character of a unified diff line. Besides the
  background, the line gets a state for the gutter's line states band,
  which paints a strip in the state's color: "added" for an added line,
  "changed" for a deleted one. ShowText clears the states and shows the
  band. }
procedure TRepoFrame.MarkLine(AEd: TATSynEdit; ALine: integer; AChange: char);
begin
  case AChange of
    '+':
      begin
        AEd.Strings.LinesState[ALine] := TATLineState.Added;
        MarkRow(AEd, ALine, bmAdded);
      end;
    '-':
      begin
        AEd.Strings.LinesState[ALine] := TATLineState.Changed;
        MarkRow(AEd, ALine, bmDeleted);
      end;
  end;
end;

{ The background alone, for a gap or filler row. }
procedure TRepoFrame.MarkRow(AEd: TATSynEdit; ARow, AKind: integer);
begin
  AEd.BookmarkSetForLine_2(ARow, AKind, '', TATBookmarkAutoDelete.DontDelete,
    False, 0);
end;

{ Whether the shown text may be folded: in the file view, and in the
  unified change view while it hides no lines. Hide Unchanged Lines hides
  them through the folding mechanism (see BuildChangeView), which a fold
  or unfold of a lexer range would disturb; Side by Side would lose its
  row alignment; the history view hides lines as the change view does. }
function TRepoFrame.FoldingShown: boolean;
begin
  Result := (FView in [gvFile, gvBlob]) or ((FView = gvChanges) and not FOnlyChanges and
    not FSideBySide);
end;

{ The fold band lets the ranges of the lexer (functions, classes,
  blocks) be folded by a click; it is shown where FoldingShown allows. }
procedure TRepoFrame.SetFoldBand(AEd: TATSynEdit; AVisible: boolean);
var
  Band: integer;
begin
  Band := AEd.Gutter.FindIndexByTag(ATEditorOptions.GutterTagFolding);
  if (Band >= 0) and (AEd.Gutter[Band].Visible <> AVisible) then
  begin
    AEd.Gutter[Band].Visible := AVisible;
    AEd.Gutter.Update;
  end;
end;

{ A jump to a folded line unfolds it where folding is shown; elsewhere a
  hidden line is the diff's, which a jump must leave hidden. }
function TRepoFrame.FoldAction: TATEditorActionIfFolded;
begin
  if FoldingShown then
    Result := TATEditorActionIfFolded.Unfold
  else
    Result := TATEditorActionIfFolded.Ignore;
end;

{ The line of the file shown in ARow, 1-based, for KeepFolds: the row
  itself in the file view, the line of the new file in the change view
  (0 for a deleted line, a gap or a filler). }
function TRepoFrame.FileLineOfRow(ARow: integer): integer;
begin
  Result := 0;
  if FView in [gvFile, gvBlob] then
    Result := ARow + 1
  else if (FView = gvChanges) and (ARow >= 0) and (ARow <= High(FRows)) and
    (FRows[ARow].Line >= 0) and (FRows[ARow].Line <= High(FNewNum)) then
    Result := FNewNum[FRows[ARow].Line];
end;

{ An operation (merge, rebase, cherry-pick, bisect...) is under way, or a
  commit or a remote job runs: nothing that moves HEAD or the index may
  start. }
function TRepoFrame.RepoBusy: boolean;
begin
  Result := (FOperation <> '') or (FCommitJob <> nil) or (FRemoteJob <> nil);
end;

{ A repository is open and not busy. }
function TRepoFrame.RepoReady: boolean;
begin
  Result := (FRepo.Root <> '') and not RepoBusy;
end;

{ After a question about HEAD's branch: whether it may have moved while
  it was asked (a commit from the terminal, a pull that waited for the
  fetch, a switch), or a job started, so what was asked about is no
  longer what would be done; AMessage in the status bar then. AHead and
  ABranch are HEAD's commit and FRepo.Branch from before the question. }
function TRepoFrame.MovedWhileAsked(const AHead, ABranch, AMessage: string): boolean;
begin
  Result := not RepoReady or (FRepo.CommitId('HEAD') <> AHead) or (FRepo.Branch <> ABranch);
  if Result then
    StatusNote(AMessage, True);
end;

{ The index in FStats of APath, -1 when it is not changed. }
function TRepoFrame.StatIndexOf(const APath: string): integer;
begin
  for Result := 0 to High(FStats) do
    if FStats[Result].Path = APath then
      Exit;
  Result := -1;
end;

{ The path of the shown text, for KeepFolds. }
function TRepoFrame.FoldPath: string;
begin
  if FView = gvFile then
    Result := Edit.FileName
  else if FView = gvBlob then
    Result := FBlobPath
  else
    Result := FCurrentPath;
end;

{ Remembers the folded ranges before the shown text is replaced by the
  same file again (a refresh, a view option), by the file line they
  start on; RestoreFolds folds them again once the lexer has parsed the
  new text. }
procedure TRepoFrame.KeepFolds;
var
  i, Line: integer;
  R: PATFoldRange;
begin
  FKeptFolds := nil;
  FKeptFoldsPath := '';
  if not FoldingShown then
    Exit;
  for i := 0 to Edit.Fold.Count - 1 do
  begin
    R := Edit.Fold.ItemPtr(i);
    if not R^.Folded then
      Continue;
    Line := FileLineOfRow(R^.Y);
    if Line > 0 then
    begin
      SetLength(FKeptFolds, Length(FKeptFolds) + 1);
      FKeptFolds[High(FKeptFolds)] := Line;
    end;
  end;
  if FKeptFolds <> nil then
    FKeptFoldsPath := FoldPath;
end;

{ From AdapterParseDone: folds the first range on each line KeepFolds
  remembered, when the text is the same file's and may be folded. }
procedure TRepoFrame.RestoreFolds;
var
  i, j, Line: integer;
  R: PATFoldRange;
  Folded: boolean;
begin
  if FKeptFolds = nil then
    Exit;
  if FoldingShown and (FoldPath = FKeptFoldsPath) then
  begin
    Folded := False;
    for i := 0 to Edit.Fold.Count - 1 do
    begin
      R := Edit.Fold.ItemPtr(i);
      if R^.Folded or R^.IsSimple then
        Continue;
      Line := FileLineOfRow(R^.Y);
      for j := 0 to High(FKeptFolds) do
        if FKeptFolds[j] = Line then
        begin
          FKeptFolds[j] := 0;
          Edit.DoRangeFold(i);
          Folded := True;
          Break;
        end;
    end;
    if Folded then
      Edit.Update;
  end;
  FKeptFolds := nil;
  FKeptFoldsPath := '';
end;

{ The line states band is meant for an editor, where it marks the lines
  changed since the file was loaded or saved; a freshly set text has every
  line marked as new. Gittan shows it only for a diff, with the states set
  by MarkLine. }
procedure TRepoFrame.SetLineStatesBand(AEd: TATSynEdit; AVisible: boolean);
var
  Band: integer;
begin
  Band := AEd.Gutter.FindIndexByTag(ATEditorOptions.GutterTagLineStates);
  if Band >= 0 then
    AEd.Gutter[Band].Visible := AVisible;
end;

{ ---------------------------------------------------------------------------
  Line numbers of the change view
  ---------------------------------------------------------------------------
  The change view keeps deleted lines in the text, so the editor's own
  numbering counts them and every line below a deletion shows a number
  too high. The editor asks for the text and the color of each number it
  paints (OnCalcLineNumber), so each row gets its number in the file
  there; a row without one (a deleted line in the unified view, a gap, a
  filler) gets none. The file view uses the editor's own numbering. }

{ ANumbers holds one number per row, 0 for none; AKinds the bookmark
  kind of the row, which colors the number. The editor sizes its number
  band from the number of rows, which says nothing of the numbers shown,
  so the band is sized here (UpdateNumberWidth). The caret's row gets no
  background in the band, as it had none before the numbers were the
  editor's. }
procedure TRepoFrame.SetRowNumbers(AEd: TATSynEdit; const ANumbers, AKinds: TIntegerDynArray);
var
  Old: boolean;
  Band, i: integer;
begin
  Old := AEd = FEditOld;
  FRowNumbers[Old] := nil;
  SetLength(FRowNumbers[Old], Length(ANumbers));
  for i := 0 to High(ANumbers) do
    if ANumbers[i] <> 0 then
      FRowNumbers[Old][i] := IntToStr(ANumbers[i]);
  FRowKinds[Old] := Copy(AKinds);
  FOwnNumbers[Old] := True;
  AEd.OptNumbersAutosize := False;
  AEd.OptShowGutterCaretBG := False;
  { The bookmark band is empty room left of the numbers. }
  Band := AEd.Gutter.FindIndexByTag(ATEditorOptions.GutterTagBookmarks);
  if Band >= 0 then
    AEd.Gutter[Band].Visible := False;
  UpdateNumberWidth(AEd);
end;

{ The text and the color of the number the editor is about to paint at
  row ALine: the change view's own while it has them. A row of the usual
  color keeps the one the editor chose. }
procedure TRepoFrame.EditCalcLineNumber(Sender: TObject; ALine: integer; var AText: string;
  var AColor: TColor);
var
  Old: boolean;
begin
  Old := Sender = FEditOld;
  if not Old and (Sender <> Edit) then
    Exit;
  if not FOwnNumbers[Old] then
    Exit;
  if (ALine < 0) or (ALine > High(FRowNumbers[Old])) then
  begin
    AText := '';
    Exit;
  end;
  AText := FRowNumbers[Old][ALine];
  if (ALine <= High(FRowKinds[Old])) and (FRowKinds[Old][ALine] <> 0) then
    AColor := LineNumberColor(FRowKinds[Old][ALine]);
end;

{ An added line's number takes the strip's green, a deleted line's (on
  the old side) its red, a fuzzy entry's in the translation view an
  amber; the rest the gutter's usual color. }
function TRepoFrame.LineNumberColor(AKind: integer): TColor;
begin
  case AKind of
    bmAdded: Result := Edit.Colors.StateAdded;
    bmDeleted: Result := Edit.Colors.StateChanged;
    bmFuzzy:
      if FDark then
        Result := RGBToColor(224, 176, 72)
      else
        Result := RGBToColor(168, 112, 0);
    else
      Result := Edit.Colors.GutterFont;
  end;
end;

{ Back to the editor's own numbering. }
procedure TRepoFrame.ResetLineNumbers(AEd: TATSynEdit);
var
  Old: boolean;
  Band: integer;
begin
  Old := AEd = FEditOld;
  FOwnNumbers[Old] := False;
  FRowNumbers[Old] := nil;
  FRowKinds[Old] := nil;
  AEd.OptNumbersAutosize := True;
  AEd.OptShowGutterCaretBG := True;
  Band := AEd.Gutter.FindIndexByTag(ATEditorOptions.GutterTagBookmarks);
  if Band >= 0 then
    AEd.Gutter[Band].Visible := True;
end;

{ The width of one character of AEd's font, at its zoom, measured here:
  the editor measures its own at its next paint, and the number band is
  sized before that, when the change view of the first file is built
  (the summary hides the editor until then) and on a zoom. Until then
  the editor's TextCharSize is a placeholder, and a band sized from it
  cuts the numbers once the editor applies it. }
{ The size of AEd's font at its zoom, as the editor sets its canvas. }
function EditorFontSize(AEd: TATSynEdit): integer;
begin
  if AEd.OptScaleFont > 0 then
    Result := AEd.Font.Size * AEd.OptScaleFont div 100
  else
    Result := ATEditorScaleFont(AEd.Font.Size);
end;

function EditorCharWidth(AEd: TATSynEdit): integer;
var
  C: TCanvas;
begin
  C := MeasureCanvas(AEd.Font);
  C.Font.Size := EditorFontSize(AEd);
  Result := Max(1, C.TextWidth(ATEditorOptions.SampleChar));
end;

{ The number band while the change view numbers the rows itself: room
  for the widest number and the editor's indent on both sides, as the
  editor sizes the band for its own numbers, and for two digits at
  least, as it does. The band width is reapplied by the editor on every
  update, so the option is set rather than the band. }
procedure TRepoFrame.UpdateNumberWidth(AEd: TATSynEdit);
var
  Old: boolean;
  Widest, CharW, i: integer;
begin
  Old := AEd = FEditOld;
  if not FOwnNumbers[Old] then
    Exit;
  Widest := 2;
  for i := 0 to High(FRowNumbers[Old]) do
    Widest := Max(Widest, UTF8Length(FRowNumbers[Old][i]));
  CharW := EditorCharWidth(AEd);
  AEd.OptGutterWidthNumbers := Widest * CharW +
    2 * (CharW * AEd.OptNumbersIndentPercents div 100);
end;

{ The two editors zoom together. }
procedure TRepoFrame.EditChangeZoom(Sender: TObject);
var
  Other: TATSynEdit;
  i: integer;
begin
  if Sender = FEditOld then
    Other := Edit
  else
    Other := FEditOld;
  if Other.OptScaleFont <> TATSynEdit(Sender).OptScaleFont then
    Other.OptScaleFont := TATSynEdit(Sender).OptScaleFont;
  EditorMetricsChanged;
  { One zoom for every tab, kept at once: each tab saves its own at the
    close, the shown one last, so a tab left at another zoom would
    otherwise put that back at the next start. }
  App.Settings.Zoom := TATSynEdit(Sender).OptScaleFont;
  for i := 0 to FWindow.FrameCount - 1 do
    if FWindow.FrameAt(i) <> Self then
      FWindow.FrameAt(i).TakeZoom(App.Settings.Zoom);
end;

procedure TRepoFrame.TakeZoom(AScale: integer);
begin
  if (Edit.OptScaleFont = AScale) and (FEditOld.OptScaleFont = AScale) then
    Exit;
  Edit.OptScaleFont := AScale;
  FEditOld.OptScaleFont := AScale;
  Edit.Invalidate;
  FEditOld.Invalidate;
  EditorMetricsChanged;
end;

{ The editors' font or zoom changed: the number and blame bands are
  sized from the character width, and the preview's text follows the
  editor's size. EditChangeZoom calls it, which the wheel and the
  editor's own keys reach through OnChangeZoom and the menu's Zoom In
  and Out and Actual Size directly; a new font and another tab's zoom
  (TakeZoom) call it themselves. }
procedure TRepoFrame.EditorMetricsChanged;
begin
  UpdateNumberWidth(Edit);
  UpdateNumberWidth(FEditOld);
  ApplyBlame;
  if FMdPreview.Visible then
    FMdPreview.SetFontSize(EditorFontSize(Edit));
  if FReadme.Visible then
    FReadme.SetFontSize(EditorFontSize(Edit));
  if FTermView <> nil then
  begin
    FTermView.Font.Size := EditorFontSize(Edit);
    FCmdLogView.Font.Size := EditorFontSize(Edit);
    FSearchView.Font.Size := EditorFontSize(Edit);
    FChecksView.Font.Size := EditorFontSize(Edit);
  end;
  ShowZoomStatus;
end;

{ 0 is the editor's own scale, which is 100 % here. }
function TRepoFrame.EditZoom: integer;
begin
  Result := Edit.OptScaleFont;
  if Result = 0 then
    Result := ATEditorScaleFontPercents;
  if Result = 0 then
    Result := 100;
end;

{ The zoom of what is shown: the lists' on the Files page, else the
  editors', whose size it is also on a page without one; the hint says
  which. At 100 % it is dimmed. It stays in its place while a repository
  is open, so the bar's end does not move from page to page. }
procedure TRepoFrame.ShowZoomStatus;
var
  Scale: integer;
  Title: string;
begin
  if ListZooms then
  begin
    Scale := ListZoom;
    Title := rsZoomList;
  end
  else
  begin
    Scale := EditZoom;
    Title := rsZoomCode;
  end;
  FStatus.PartHint[spZoom] := HintZoom + ' ' + Title + LineEnding +
    Format(rsZoomStatusHint, [ShortcutLabel(ShortCut(VK_0, [ssModifier]))]);
  if (Scale = 100) and (FRepo.Root = '') and not Edit.Visible then
    FStatus.SetZoom('')
  else
    FStatus.SetZoom(Format(rsZoomStatus, [Scale]), Scale = 100);
  { With its range: the box may have been opened over another view,
    and the lists zoom less far than the code. }
  if (FZoomBox <> nil) and FZoomBox.Visible then
  begin
    if ListZooms then
      FZoomBox.SetRange(MinListZoom, MaxListZoom, Scale)
    else
      FZoomBox.SetRange(MinEditZoom, MaxEditZoom, Scale);
  end;
end;

{ ---------------------------------------------------------------------------
  Change navigation
  ---------------------------------------------------------------------------
  The navigator in the header, and the Go menu, jump between the blocks of
  changed lines. }

{ The first line of every block of changed lines, in order. The second
  bookmark list is sorted by line; a block starts where the line before is
  not marked. A gap row is not a change; a filler row of the side-by-side
  view stands for a deleted line and is part of its block. }
function TRepoFrame.ChangeBlocks: TIntegerDynArray;
var
  Marks: TATBookmarks;
  Line, Prev, i, n: integer;
begin
  Result := nil;
  { The editor keeps the text of the file before an image or a binary
    file. }
  if (FView in [gvImage, gvBinary, gvMerge]) or ((FView = gvBlob) and not Edit.Visible) then
    Exit;
  { The translation view keeps its own blocks: the changed entries, or
    the ones that need work. }
  if FView = gvTranslation then
    Exit(FPoBlocks);
  Marks := Edit.Strings.Bookmarks2;
  SetLength(Result, Marks.Count);
  n := 0;
  Prev := -2;
  for i := 0 to Marks.Count - 1 do
  begin
    if (Marks[i]^.Data.Kind = bmGap) or (Marks[i]^.Data.Kind = bmCommit) then
      Continue;
    { The time-lapse's blocks are what the version shown changed. }
    if (FTimelapse <> nil) and (FView = gvHistory) and
      (Marks[i]^.Data.Kind >= bmHistoryBase) then
      Continue;
    Line := Marks[i]^.Data.LineNum;
    if Prev <> Line - 1 then
    begin
      Result[n] := Line;
      Inc(n);
    end;
    Prev := Line;
  end;
  SetLength(Result, n);
end;

{ The navigator in the header is shown only while the text has changes to
  jump to. Its counter names the last block the caret has reached, 0
  before the first. }
procedure TRepoFrame.UpdateChangeNav;
var
  Blocks: TIntegerDynArray;
  Cur, Current, i: integer;
begin
  UpdateSymbolCrumb;
  UpdateStatusPosition;
  UpdateDiscardItems;
  Blocks := ChangeBlocks;
  if Length(Blocks) = 0 then
  begin
    FHeader.SetChanges(0, 0);
    FHeader.SetConflicts(0, 0);
    Exit;
  end;
  Cur := Edit.Carets[0].PosY;
  Current := 0;
  for i := 0 to High(Blocks) do
    if Blocks[i] <= Cur then
      Current := i + 1
    else
      Break;
  FHeader.SetChanges(Current, Length(Blocks));
  { The conflict navigator counts the conflicts of a conflicted file the
    same way. }
  if (FView = gvChanges) and IsConflictPath(FCurrentPath) then
  begin
    Current := 0;
    for i := 0 to High(FConflictRows) do
      if FConflictRows[i] <= Cur then
        Current := i + 1
      else
        Break;
    FHeader.SetConflicts(Current, Length(FConflictRows));
  end
  else
    FHeader.SetConflicts(0, 0);
end;

{ The caret event fires from inside the editor's own updates, where
  resizing the header's navigator (it grows with its counter) made the
  editor, while the navigator was its child, recompute its scroll position
  from a half-updated state and scroll sideways. So the update waits for
  the message loop. }
procedure TRepoFrame.EditChangeCaretPos(Sender: TObject);
begin
  if FNavUpdateQueued then
    Exit;
  FNavUpdateQueued := True;
  Application.QueueAsyncCall(@UpdateChangeNavAsync, 0);
end;

procedure TRepoFrame.UpdateChangeNavAsync(Data: PtrInt);
begin
  FNavUpdateQueued := False;
  UpdateChangeNav;
end;

{ Jumps to the first line of the next (or previous) block of changed lines
  from the caret. Past the last block (or before the first) it goes on to
  the next (or previous) changed file in the tree, and wraps around in
  the file only when there is no other. The block lands a few lines below
  the top edge so its context stays in view. }
procedure TRepoFrame.GoToChange(ANext: boolean);
var
  Blocks: TIntegerDynArray;
  Cur, Target, i: integer;
begin
  { The merge editor's changes are its conflicts, in its panes. }
  if FView = gvMerge then
  begin
    GoToConflict(ANext);
    Exit;
  end;
  Blocks := ChangeBlocks;
  if Length(Blocks) = 0 then
  begin
    if ShowsChangedFile then
      StepFile(ANext);
    Exit;
  end;
  Cur := Edit.Carets[0].PosY;
  Target := -1;
  if ANext then
  begin
    for i := 0 to High(Blocks) do
      if Blocks[i] > Cur then
      begin
        Target := Blocks[i];
        Break;
      end;
    if Target < 0 then
    begin
      if ShowsChangedFile and StepFile(True) then
      begin
        Blocks := ChangeBlocks;
        if Length(Blocks) = 0 then
          Exit;
      end;
      Target := Blocks[0];
    end;
  end
  else
  begin
    for i := High(Blocks) downto 0 do
      if Blocks[i] < Cur then
      begin
        Target := Blocks[i];
        Break;
      end;
    if Target < 0 then
    begin
      if ShowsChangedFile and StepFile(False) then
      begin
        Blocks := ChangeBlocks;
        if Length(Blocks) = 0 then
          Exit;
      end;
      Target := Blocks[High(Blocks)];
    end;
  end;
  ShowChangeAt(Target);
end;

{ The caret goes to ARow, which lands a few lines below the top edge so
  the context above it stays in view. }
procedure TRepoFrame.ShowChangeAt(ARow: integer);
begin
  if FoldingShown then
    Edit.DoUnfoldLine(ARow);
  Edit.DoCaretSingle(0, ARow);
  Edit.LineTop := Max(0, ARow - 3);
  Edit.Update;
  SyncOldSide;
  UpdateChangeNav;
end;

{ A file chosen in the tree opens at its first change, or its first
  conflict, with the caret on it so that Next Change goes on to the
  second. A change that is already on the first screen leaves the top of
  the file in view. }
procedure TRepoFrame.GoToFirstChange;
var
  Blocks: TIntegerDynArray;
  Target, Row: integer;
begin
  if (FView = gvChanges) and IsConflictPath(FCurrentPath) and (Length(FConflictRows) > 0) then
    Blocks := FConflictRows
  else
    Blocks := ChangeBlocks;
  if Length(Blocks) = 0 then
    Exit;
  Target := Blocks[0];
  ShowChangeAt(Target);
  { Setting LineTop above has filled the wrap info, which counts the
    screen rows down to the change past any folds. }
  if Target > 3 then
  begin
    Row := Edit.WrapInfo.FindIndexOfLineNumber(Target);
    if (Row >= 0) and (Row < Edit.GetVisibleLines - 1) then
    begin
      Edit.LineTop := 0;
      Edit.Update;
      SyncOldSide;
    end;
  end;
end;

procedure TRepoFrame.MenuNextChangeClick(Sender: TObject);
begin
  GoToChange(True);
end;

procedure TRepoFrame.MenuPrevChangeClick(Sender: TObject);
begin
  GoToChange(False);
end;

{ ---------------------------------------------------------------------------
  Repository
  ---------------------------------------------------------------------------
  The editor shows the work tree's uncommitted changes as a unified diff
  under the Diff lexer; the file tree lists the changed files and the status
  bar counts them. }
procedure TRepoFrame.OpenRepository(const ADir: string; AOnOpened: TNotifyEvent;
  const ARoot: string);
begin
  { Open closes the previous repository even when it fails. }
  FlushEdit;
  LeaveEdit;
  FlushMerge;
  HideMergeView;
  ClearMerge;
  FMergePath := '';
  SaveCommitDraft;
  AbandonMessageJob;
  AbandonAIReview;
  AbandonFindJob;
  AbandonConflictJob;
  AbandonSplitJob;
  AbandonFixJob;
  AbandonWhyJob;
  AbandonSummaryJob;
  FAINotice.Close;
  FAIThreads := nil;
  FAIThreadsKey := '';
  FExtThreads := nil;
  FCommitPlan := nil;
  FPlanAgent := '';
  FPlanAsked := False;
  FComposeMemos := nil;
  FComposing := False;
  { What Commit All laid out and agreed to was of the previous
    repository. }
  FComposeSeen := nil;
  FComposeStamps := nil;
  FComposeKinds := nil;
  FComposeSources := nil;
  FComposeReviewed := nil;
  FComposeShown := nil;
  FComposeWholeStamps := nil;
  FComposeAgreed := nil;
  StopCommitJob(False);
  StopRemoteJob(False);
  { A failure's notice, which Try Again would run on this one. }
  FNotice.Close;
  StopWatcher;
  StopIndexing;
  SaveIndex;
  FSummary.Notice := '';
  FCurrentPath := '';
  { Show as Text or as Binary was asked of a path of the previous
    repository. }
  FPlainPath := '';
  FBinaryPath := '';
  { The discards, the keeps and the changes left out of the previous
    repository are not for this one. }
  FDiscards := nil;
  FKeeps.ClearAll;
  FLeftOut.ClearAll;
  { Nor what Show in Commit Section left out of them: the same path in
    this one would be held to it. }
  FShownPaths := nil;
  FShownKept := nil;
  ClearRevertUndo;
  UpdateDiscardItems;
  FPullRange := '';
  FPullSince := False;
  { Try Again would ask of the one opened now. }
  FBanner.CloseAction(@NewPullRetryClick);
  AbandonReviewedJob;
  ForgetChecks;
  KeepPullSubPending;
  FPullSubPending := '';
  FMarkHash := '';
  FSignCache.Clear;
  NavClear;
  FUndoHistory.Clear;
  UpdateUndoItems;
  FCleanKind := cnUntracked;
  FPatchFolder := '';
  FApplyFolder := '';
  FPatchCover := False;
  FApplyCommit := True;
  FMarkName := '';
  AbandonReviewJob;
  ClearReviews;
  FThreadFlips.Clear;
  FExcludePath := '';
  FPersonalPath := '';
  FRepoConfig := EmptyRepoConfig;
  AbandonSubmoduleJobs;
  FSubmodules := nil;
  FSubInfos := nil;
  FSubKey := '';
  FSubShown := '';
  FSubSince := '';
  { Its failures are not this one's; the extensions' from before the
    first are no repository's. }
  if FExtEarly then
    FBanner.ClearAllButExtensions
  else
    FBanner.Clear;
  FWebOffered.Clear;
  FWebAsked := '';
  FLfsChecked := '';
  FLfsShown := '';
  FCatchUpShown := '';
  FLfsInstalled := False;
  FLfsLockable.Clear;
  FLfsLocks := nil;
  FLockNote := '';
  FLockNoteWas := '';
  FAutoFetchTried := 0;
  FAutoFetchFails := 0;
  FSyncedAt := 0;
  { The next snapshot is the first of this repository (MarkNews). }
  FSnapHead := '';
  { Nothing is open while the job runs: the views are emptied, so no
    click reaches the previous repository, and the commit message box
    is no one's. }
  AbandonOpenJob;
  FRepo.Close;
  BottomFollowRepo;
  FCommitDraftFor := '';
  ClearRepositoryViews('');
  FWelcome.SetBusy(OpeningText(ADir));
  UpdateCommitState;
  FOnOpened := nil;
  WhenOpened(AOnOpened);
  FOpeningDir := ADir;
  FOpeningRoot := ARoot;
  FOpenJob := TGittanOpenJob.Create(ADir);
  FOpenJob.OnDone := @OpenJobDone;
  FOpenJob.IgnoreWhitespace := FIgnoreWhitespace;
  FOpenJob.Start;
  { After the job is set, so the tab names the folder opening. }
  UpdateCaption;
end;

{ The job is dropped; its result, if it comes, is thrown away. It is
  freed later from the zombie list, as a blame job is. }
procedure TRepoFrame.AbandonOpenJob;
begin
  FOnOpened := nil;
  FOpeningDir := '';
  FOpeningRoot := '';
  if FOpenJob = nil then
    Exit;
  FOpenJob.Stop(False);
  FBlameZombies.Add(FOpenJob);
  FOpenJob := nil;
end;

{ The repository is open in the job's thread, with its snapshot: the
  form takes it and draws it, and only then runs git again itself. }
procedure TRepoFrame.OpenJobDone(Sender: TObject);
var
  Job: TGittanOpenJob;
  Snap: TGittanRepoSnapshot;
  OnOpened: TOpenedEvents;
  i: integer;
begin
  Job := TGittanOpenJob(Sender);
  if Job <> FOpenJob then
    Exit;
  FOpenJob := nil;
  FOpeningDir := '';
  FOpeningRoot := '';
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  OnOpened := FOnOpened;
  FOnOpened := nil;
  if not Job.Opened then
  begin
    ShowError(Job.Error);
    UpdateCommitState;
    UpdateCaption;
    Exit;
  end;
  FRepo.OpenAt(Job.Root, Job.GitDir);
  { The extensions' messages from before are kept only until a
    repository is open, also through a folder that was none. }
  FExtEarly := False;
  BottomFollowRepo;
  { The commit a terminal link's id was found to be (TermLinkCommit) is
    the repository's before. }
  for i := 0 to High(FTermLinks) do
  begin
    FTermLinks[i].Id := '';
    FTermLinks[i].Commit := '';
  end;
  { The commands of an extension whose @repos names this root. }
  QueueRebuildExtMenu;
  ShowSidebar(True);
  { Before the draft: repo.toml's template and sign-off fill the
    section. }
  FRepoConfig := ReadRepoConfig(Job.Root);
  NoteRepoConfigError('');
  LoadCommitDraft;
  { The exclude file lives in the git directory, which git names (a
    work tree's is elsewhere), once per open: the section lists it and
    Add to .git/info/exclude writes to it. }
  FExcludePath := FRepo.GitDir;
  if FExcludePath <> '' then
    FExcludePath := IncludeTrailingPathDelimiter(FExcludePath) + SetDirSeparators(ExcludeFile);
  { The personal commands are the repository's, not one worktree's. }
  FPersonalPath := PersonalCommandsFileName(FRepo.CommonDir);
  UpdateCaption;
  FSummary.Selected := '';
  LoadSnapshots;
  Snap := Job.Snapshot;
  { Before the extensions are told: a message box of one lets a pull that
    was left running for this repository end, and what that leaves is
    added to what was kept. Offered further down. }
  TakeBackPullSubPending;
  { repo.opened tells the extensions, not ApplySnapshot's repo.changed;
    an error in it must not leave that silenced for the tab. }
  FExtOpening := True;
  try
    ApplySnapshot(Snap);
  finally
    FExtOpening := False;
  end;
  if Snap.Ok then
  begin
    ExtEmit('repo.opened', TJSONObject.Create(['branch', Snap.Branch, 'head', Snap.Head]));
    if ExtListens('repo.changed') then
      ExtEmit('repo.changed', SnapshotJson(Snap));
  end;
  if not Snap.Ok then
    ShowError(FLoadError)
  else
  begin
    App.Settings.AddRecent(FRepo.Root);
    RebuildRecentMenu;
    UpdateRepoListItem;
    ShowSummary;
    StartIndexing;
  end;
  { Its root is this one's whether or not it could be read: what the last
    pull left is offered all the same, over the error too. }
  if FPullSubPending <> '' then
    OfferPullSubmodules;
  StartWatcher;
  for i := 0 to High(OnOpened) do
    OnOpened[i](Self);
end;

{ A failure to open or read a repository is shown where the hint was: in
  the empty view, not in a dialog, so the next attempt is one drop away. }
procedure TRepoFrame.ShowError(const AMessage: string);
begin
  ClearRepositoryViews(AMessage);
  { The welcome view keeps the error; the bar's copy clears itself, so
    it is not left behind when a repository opens. }
  FStatus.ShowMessage(AMessage, stBad, StatusErrorSeconds);
  UpdateCaption;
end;

{ The views of no repository: the trees and the counts emptied, and the
  welcome view, with AError under its title. }
procedure TRepoFrame.ClearRepositoryViews(const AError: string);
begin
  FileTree.Items.Clear;
  FRepoTree.Items.Clear;
  FRepoPanel.Visible := False;
  AbandonSubmoduleJobs;
  FSubmodules := nil;
  FSubInfos := nil;
  FSubKey := '';
  FSubTree.Items.Clear;
  FSubPanel.Visible := False;
  FStats := nil;
  FFileCount := 0;
  ShowSidebar(False);
  ShowWelcome(AError);
  ShowSummary;
  UpdateStatus;
end;

{ The sidebar (the filter, the pages and the trees) and its splitter,
  which have nothing to offer while no repository is open: the welcome
  view takes the whole width then. }
procedure TRepoFrame.ShowSidebar(AShown: boolean);
begin
  if FTreePanel.Visible = AShown then
    Exit;
  FTreePanel.Visible := AShown;
  { Shown again, the splitter goes right of the panel, not where alLeft
    would put it first. }
  if AShown then
    TreeSplitter.Left := FTreePanel.Left + FTreePanel.Width;
  TreeSplitter.Visible := AShown;
  {$IFDEF OWNBAR}
  if FWindow.IsActive(Self) then
  begin
    if AShown then
      OwnBar.SplitControl := TreeSplitter
    else
      OwnBar.SplitControl := nil;
    OwnBar.Invalidate;
  end;
  {$ENDIF}
end;

{ Reads the branch and the changed files of the open repository into the
  tree and the summary. Returns false, with the message in FLoadError,
  when git failed; the views are empty then. }
{ Gathers the repository and draws it, all on this thread: the load when a
  repository is opened, where a short wait is expected. The watcher path
  gathers the snapshot in its own thread and calls ApplySnapshot alone. }
function TRepoFrame.LoadRepository: boolean;
var
  Snap: TGittanRepoSnapshot;
begin
  Result := FRepo.Snapshot(Snap);
  ApplySnapshot(Snap);
end;

{ The Project page's reports, built again for the snapshots that came
  since ApplySnapshot queued this, while the page still shows. }
procedure TRepoFrame.ReloadProjectAsync(Data: PtrInt);
begin
  FProjectReloadQueued := False;
  if (FView <> gvProject) or not FProjectStale then
    Exit;
  LoadProject;
  FProjectPage.FitHeight(FSummaryBox.ClientHeight);
end;

{ Draws a snapshot of the repository into the views, on the main thread.
  The git work that built it is ApplySnapshot's caller's business: it is
  done on this thread by LoadRepository, in the watcher thread otherwise. }
procedure TRepoFrame.ApplySnapshot(const ASnap: TGittanRepoSnapshot);
var
  Icons: array of integer;
  Texts, Actions, ActionHints: array of string;
  Behind: array of boolean;
  i: integer;
  RepoOwner, RepoName: string;
  Branch: string;
begin
  if not ASnap.Ok then
    FLoadError := ASnap.Error;
  FBranchCommit := Default(TGittanGraphCommit);
  { Files that changed in number, or commits that came, are news for a
    frame in the background; the first snapshot after an open is not,
    so the tabs opened at start come up without. }
  if (FSnapHead <> '') and ((Length(ASnap.Stats) <> Length(FStats)) or
    (ASnap.Behind <> FBehind) or (ASnap.Head <> FSnapHead)) then
    MarkNews;
  { What moved the branches since the last snapshot, for Undo; nothing
    while git is in the middle of something, which is one step once it
    ends. }
  FUndoHistory.Track(ASnap.RefState, ASnap.Operation <> '');
  UpdateUndoItems;
  ClearBlameCache;
  { The files a comment's paths link to may have come or gone, in the
    cards and in the conversation. }
  FReviewSegments.Clear;
  FSummary.RelinkNotes;
  { And those a check's log names. }
  FCheckFiles.Clear;
  FCheckPaths.Clear;
  FStats := ASnap.Stats;
  FStatsOk := ASnap.Ok;
  FBranch := ASnap.Branch;
  FHeadDetached := ASnap.Detached;
  FSnapHead := ASnap.Head;
  { The remotes decide the forge, before the pull request is looked up
    on it. }
  if ASnap.RemoteUrls <> FRemoteUrls then
  begin
    FRemoteUrls := ASnap.RemoteUrls;
    ReFindForge;
    { An extension's @repos may name a remote. }
    QueueRebuildExtMenu;
  end;
  { repo.toml follows the files, as the commands do: an edit or a pull. }
  LoadRepoConfig;
  FIssueTracker := ASnap.IssueTracker;
  UpdateIssueTracker;
  OfferRepoIssues;
  ApplyFlowSnapshot(ASnap);
  { The pull request is looked up for the branch HEAD is on, the detached
    id during a rebase, so this runs before the rebase branch stands in. }
  StartPullJob(False);
  FDefaultBranch := ASnap.DefaultBranch;
  FMergeBase := ASnap.MergeBase;
  FHasUpstream := ASnap.HasUpstream;
  FUpstreamName := ASnap.UpstreamName;
  FPushName := ASnap.PushName;
  FAhead := ASnap.Ahead;
  FBehind := ASnap.Behind;
  FRewritten := ASnap.Rewritten;
  FOperation := ASnap.Operation;
  FSquashPending := ASnap.SquashPending;
  FBisect := ASnap.Bisect;
  FRebaseBranch := ASnap.RebaseBranch;
  if (FOperation = 'rebasing') and (FRebaseBranch <> '') and ASnap.Detached then
    { HEAD is detached while a rebase stops; the branch is the one it
      rebases. A checkout in a terminal meanwhile leaves the rebase
      behind on its way: HEAD is on that branch then, and the summary
      says which branch the rebase is of (OperationLabel). }
    FBranch := FRebaseBranch;
  FConflictFiles := 0;
  for i := 0 to High(FStats) do
    if FStats[i].Kind = ckConflict then
      Inc(FConflictFiles);
  FFileCount := Length(FStats);
  FStashes := ASnap.Stashes;
  FRefs := ASnap.Refs;
  FillFileTree(FStats);
  UpdateCommitState;
  FillRepoFiles;
  FillSubmodules;
  { Its rows count what was changed before. }
  if FCompositionPopup.Visible and (CompositionKey <> FCompositionKey) then
    FCompositionPopup.Close;
  SetLength(Icons, Length(FStats));
  SetLength(Texts, Length(FStats));
  SetLength(Actions, Length(FStats));
  SetLength(ActionHints, Length(FStats));
  SetLength(Behind, Length(FStats));
  for i := 0 to High(FStats) do
  begin
    { A submodule has the folder icon, as in the Submodules section;
      one left behind without the dot of a change, since the user
      changed nothing. }
    Behind[i] := SubmoduleLeftBehind(FStats[i].Path);
    if Behind[i] then
      Icons[i] := iconFolder
    else if SubmoduleAt(FStats[i].Path) >= 0 then
      Icons[i] := FolderIcon(FStats[i].Kind)
    else
      Icons[i] := StatIcon(FStats[i]);
    Texts[i] := SubmoduleMoveText(SubmoduleAt(FStats[i].Path));
    ActionHints[i] := '';
    if FStats[i].Kind = ckConflict then
      Actions[i] := rsResolvePill
    else if SubmoduleLeftBehind(FStats[i].Path) then
    begin
      Actions[i] := rsSubCatchUpPill;
      ActionHints[i] := rsSubCatchUpHint;
    end
    else
      Actions[i] := '';
  end;
  Branch := FBranch;
  if FOperation <> '' then
    Branch := Branch + ' · ' + OperationLabel;
  FNotOnRemote := ASnap.NotOnRemote;
  FSummary.SetCommits(ASnap.Recent, FAhead, FBehind, FHasUpstream, FNotOnRemote,
    FRewritten);
  { Not in the middle of a merge or rebase, which the Commit section
    finishes first, nor when the commits change nothing, as the merge
    of this very branch. }
  if (FOperation = '') and not ASnap.DefaultNoChanges then
    FSummary.SetBehind(ASnap.BehindDefault, FDefaultBranch, ASnap.DefaultConflicts,
      ASnap.DefaultConflictPaths)
  else
    FSummary.SetBehind(0, '');
  FSummary.BaseClickable := (BaseActionRef <> '') or (StashOfBase >= 0) or BlameShown;
  if TrustHost(RepoOwner, RepoName) <> '' then
    FSummary.TrustCaption := Format(rsTrustKeys, [TrustHost(RepoOwner, RepoName)])
  else
    FSummary.TrustCaption := '';
  if BlameShown then
    FSummary.SetCommit(FBlameCommit, FBlameBody, FBlameSignature)
  else
    FSummary.SetCommit(Default(TGittanCommitLine), '', Default(TGittanSignature));
  UpdateCommitSteps;
  FSummary.SetRepository(ExtractFileName(FRepo.Root), Branch, BaseLabel, FStats, Icons,
    Texts, Actions, ActionHints, Behind);
  FWelcome.Visible := False;
  ShowSidebar(True);
  { The page of a submodule keeps the box; RefreshRepository shows it
    again. }
  FSummary.Visible := FView <> gvSubmodule;
  { The Repository page keeps the box, and reads the repository again,
    since the snapshot says it changed. }
  if FView = gvRepoInfo then
  begin
    HideBoxPages;
    FRepoPage.SetRepository(ExtractFileName(FRepo.Root), FRepo.Root);
    FRepoPage.Visible := True;
    StartRepoInfoJob;
  end;
  { The commands follow the files: an edit of the file or a pull. }
  LoadRepoCommands;
  if FView = gvCommands then
  begin
    HideBoxPages;
    FCommandPage.Visible := True;
    FCommandPage.FitHeight(FSummaryBox.ClientHeight);
  end;
  { The project's reports too, but only while the page shows: they
    take a few git runs, so they are built from the message loop, once
    for snapshots that come in a row, after the views are drawn. }
  FProjectStale := True;
  if FView = gvProject then
  begin
    HideBoxPages;
    FProjectPage.Visible := True;
    FProjectPage.FitHeight(FSummaryBox.ClientHeight);
    if not FProjectReloadQueued then
    begin
      FProjectReloadQueued := True;
      Application.QueueAsyncCall(@ReloadProjectAsync, 0);
    end;
  end;
  { The Files page follows HEAD, which a commit moved. }
  if FView = gvFiles then
  begin
    HideBoxPages;
    FFilesPage.Visible := True;
    RefreshFilesPage;
    FFilesPage.FitHeight(FSummaryBox.ClientHeight);
  end;
  if FView = gvPulls then
  begin
    HideBoxPages;
    FPullPage.Visible := True;
    FPullPage.FitHeight(FSummaryBox.ClientHeight);
  end;
  UpdateHomeReadme;
  RebuildCompareMenu;
  FTerminalItem.Enabled := FRepo.Root <> '';
  UpdateWebItem;
  UpdateBranchItems;
  UpdateStashItems;
  CheckLfs;
  if ASnap.Ok and not FExtOpening and ExtListens('repo.changed') then
    ExtEmit('repo.changed', SnapshotJson(ASnap));
end;

{ The badge of a file, ringed when the index holds part of its change
  (git add in a terminal took some of it), since the commit takes the
  whole file; an index that holds all of it changes nothing here. }
function TRepoFrame.StatIcon(const AStat: TGittanFileStat): integer;
begin
  if AStat.Staged and AStat.Unstaged then
    Result := StagedIcon(AStat.Kind, True)
  else
    Result := ChangeIcon(AStat.Kind);
end;

{ What a file's badge means: the kind of change, and that git add took
  only part of it. }
function TRepoFrame.StatHint(const AStat: TGittanFileStat): string;
const
  KindNames: array[TGittanChangeKind] of string = (rsKindModified,
    rsKindAdded, rsKindDeleted, rsKindRenamed, rsKindUntracked, rsKindConflict);
begin
  Result := KindNames[AStat.Kind];
  if AStat.Staged and AStat.Unstaged then
    Result := Format(rsHintPartlyAdded, [Result]);
end;

{ ---------------------------------------------------------------------------
  Watching the repository
  ---------------------------------------------------------------------------
  The branch and the changed files are read when the repository is opened.
  A branch switch, a commit or an edit in another program happens behind
  Gittan's back, so a watcher thread polls git and RefreshRepository
  reloads the views in place when something changed. View > Refresh does
  the same by hand. While another application is in front it polls
  every WatchIdleInterval only, which spares the git processes and the
  wakeups, yet still follows a tree edited beside Gittan; coming back
  to the front polls at once. }
procedure TRepoFrame.StartWatcher;
begin
  StopWatcher;
  if FRepo.Root = '' then
    Exit;
  FWatcher := TGittanWatcher.Create(FRepo.Root, FRepo.Base, FRepo.WholeTree,
    WatchPace);
  FWatcher.OnChange := @WatcherChange;
  FWatcher.IgnoreWhitespace := FRepo.IgnoreWhitespace;
  HoldWatcher;
  FWatcher.Start;
end;

{ No refresh of the index by the watcher while a commit or a job of the
  remote's runs: both want index.lock. Called before either starts and
  when it is done (UpdateRemoteItems). }
procedure TRepoFrame.HoldWatcher;
begin
  if FWatcher <> nil then
    FWatcher.HoldIndex((FCommitJob <> nil) or (FRemoteJob <> nil));
end;

{ The watcher is let go, not waited for: a poll under way (a status of a
  large tree, a snapshot) would hold every commit, stash and switch that
  stops it. The blame zombies free it once its thread ends; without them
  (gone already) it is waited for. }
procedure TRepoFrame.StopWatcher;
begin
  if FWatcher = nil then
    Exit;
  if FBlameZombies <> nil then
  begin
    FWatcher.Detach;
    FBlameZombies.Add(FWatcher);
    FWatcher := nil;
    FBlameZombies.FreeFinished(False);
  end
  else
    FreeAndNil(FWatcher);
end;

function TRepoFrame.WatchPace: integer;
begin
  if Application.Active then
    Result := WatchInterval
  else
    Result := WatchIdleInterval;
end;

procedure TRepoFrame.AppActivate(Sender: TObject);
begin
  if FPlanWaiting then
    Application.QueueAsyncCall(@ShowAnswersAsync, 0);
  if FWatcher = nil then
    Exit;
  FWatcher.Interval := WatchInterval;
  FWatcher.Poll;
end;

procedure TRepoFrame.AppDeactivate(Sender: TObject);
begin
  if FWatcher <> nil then
    FWatcher.Interval := WatchIdleInterval;
end;

procedure TRepoFrame.WatcherChange(Sender: TObject);
var
  Snap: TGittanRepoSnapshot;
begin
  { Runs on the main thread while the watcher is held in Synchronize, so
    its snapshot, gathered off the main thread, is copied out and applied
    without running any git here. Under a hold it would run in the middle
    of what holds (a modal question pumps messages, Synchronize's
    among them): it waits for the hold to end instead. }
  if FRefreshHold > 0 then
  begin
    FRefreshPending := True;
    Exit;
  end;
  Snap := FWatcher.Snapshot;
  RefreshRepository(@Snap);
end;

{ A stretch the watcher's refresh must not run under: FlushEdit's
  question, which ShowChanges, OpenFile and OpenRepository ask in the
  middle of their work, a wait that pumps messages (WaitForParse), and
  RefreshRepository itself. A change the watcher brings meanwhile is
  read again when the last hold ends, from the message loop, once the
  callers have returned. }
procedure TRepoFrame.HoldRefresh;
begin
  Inc(FRefreshHold);
end;

procedure TRepoFrame.ReleaseRefresh;
begin
  Dec(FRefreshHold);
  if (FRefreshHold = 0) and FRefreshPending and not FRefreshQueued then
  begin
    FRefreshQueued := True;
    Application.QueueAsyncCall(@RefreshPendingAsync, 0);
  end;
end;

{ Another hold may have begun before the queue ran it (a second modal
  question); its end queues this again. }
procedure TRepoFrame.RefreshPendingAsync(Data: PtrInt);
begin
  FRefreshQueued := False;
  if (FRefreshHold > 0) or not FRefreshPending then
    Exit;
  FRefreshPending := False;
  RefreshRepository;
end;

procedure TRepoFrame.MenuRefreshClick(Sender: TObject);
begin
  RefreshRepository;
  StartPullJob(True);
  { What the remote has since the last fetch, without waiting for the
    background fetch's turn; only when the user asked (SettingsChanged
    calls this with nil, in every tab). }
  if Sender <> nil then
    StartAutoFetch(True);
  if Sender <> nil then
    RefreshChecks;
  if FRepo.Root <> '' then
  begin
    StartSubmoduleJobs;
    FillSubmoduleTree;
    if FView = gvSubmodule then
      RestoreSubmodule;
  end;
end;

{ The path of the selected file in the tree, empty when none or a folder
  is selected. }
function TRepoFrame.SelectedPath: string;
begin
  Result := '';
  if (FileTree.Selected <> nil) and (FileTree.Selected.Data <> nil) then
    Result := FileTree.Selected.GetTextPath;
end;

{ Reloads the repository and keeps what the user looks at: the folders
  closed in the tree, the selected file with its scroll position, or the
  repository diff. A selected file that is no longer changed gives way to
  the summary, which says so; one the tree filter hides is shown again
  without being selected. Filling the tree drops the selection, so
  the view is noted first and restored by selecting the file again, which
  runs the usual selection handler. ASnap nil reads the repository here;
  otherwise it is the snapshot the watcher already gathered off the main
  thread, which is only drawn. The refresh holds the watcher's (see
  HoldRefresh): one that came under it would rebuild the view while
  this one does. }
procedure TRepoFrame.RefreshRepository(ASnap: PGittanRepoSnapshot = nil);
begin
  HoldRefresh;
  try
    RefreshRepositoryHeld(ASnap);
  finally
    ReleaseRefresh;
  end;
end;

procedure TRepoFrame.RefreshRepositoryHeld(ASnap: PGittanRepoSnapshot);
var
  Collapsed: TStringList;
  Node: TTreeNode;
  Path, RepoPath: string;
  View: TGittanView;
  TopLine, CaretY: integer;

  { Whether ANode was folded before: a row of several folders ("src/lib",
    FillFileTree's Compact) for any of them, as a folder left with one
    row shares that row's line and its own is gone. }
  function WasCollapsed(ANode: TTreeNode): boolean;
  var
    Full: string;
    i: integer;
  begin
    Full := ANode.GetTextPath;
    Result := Collapsed.IndexOf(Full) >= 0;
    i := Length(Full) - Length(ANode.Text) + 1;
    while not Result and (i <= Length(Full)) do
    begin
      if Full[i] = '/' then
        Result := Collapsed.IndexOf(Copy(Full, 1, i - 1)) >= 0;
      Inc(i);
    end;
  end;

  procedure RestoreScroll;
  begin
    if Edit.Strings.Count = 0 then
      Exit;
    Edit.DoCaretSingle(0, VisibleRow(CaretY));
    Edit.LineTop := Min(TopLine, Edit.Strings.Count - 1);
    Edit.Update;
    SyncOldSide;
    { Moving the caret here fires no caret event, and the navigator and
      the status bar still show where the view was built with it. }
    UpdateChangeNav;
  end;

begin
  if FRepo.Root = '' then
    Exit;
  View := FView;
  Path := SelectedPath;
  { The tree filter may hide the file shown; the tree then selects
    nothing. }
  if (Path = '') and (View in [gvChanges, gvImage, gvTranslation, gvBinary, gvMerge]) then
    Path := FCurrentPath;
  RepoPath := '';
  if (FRepoTree.Selected <> nil) and (FRepoTree.Selected.Data <> nil) then
    RepoPath := FRepoTree.Selected.GetTextPath;
  TopLine := Edit.LineTop;
  CaretY := Edit.Carets[0].PosY;
  Collapsed := TStringList.Create;
  try
    Collapsed.CaseSensitive := True;
    Node := FileTree.Items.GetFirstNode;
    while Node <> nil do
    begin
      if (Node.Data = nil) and not Node.Expanded then
        Collapsed.Add(Node.GetTextPath);
      Node := Node.GetNext;
    end;
    if ASnap = nil then
    begin
      if not LoadRepository then
        FStatus.ShowMessage(FLoadError, stBad, 0);
    end
    else
    begin
      ApplySnapshot(ASnap^);
      if not ASnap^.Ok then
        FStatus.ShowMessage(FLoadError, stBad, 0);
    end;
    if Collapsed.Count > 0 then
    begin
      FTreeFolding := True;
      try
        Node := FileTree.Items.GetFirstNode;
        while Node <> nil do
        begin
          if (Node.Data = nil) and WasCollapsed(Node) then
            Node.Collapse(False);
          Node := Node.GetNext;
        end;
      finally
        FTreeFolding := False;
      end;
      LayoutRepoFiles;
    end;
  finally
    Collapsed.Free;
  end;
  SelectRepoNode(RepoPath);
  case View of
    gvFile:
      { A repository file open to edits follows the disk while the
        editor holds it unchanged; an edit in progress is left alone and
        the header says the file changed behind it. }
      if (FEditPath <> '') and FileExists(FEditPath) and
        (FileAge(FEditPath) <> FEditStamp) then
        if Edit.Modified then
          FHeader.SetNote(rsChangedOnDisk)
        else
        begin
          KeepFolds;
          OpenFile(FEditPath, True);
          RestoreScroll;
        end;
    gvChanges, gvImage, gvTranslation, gvBinary, gvMerge:
      { A translation or a binary file opened from disk is not in the
        tree. }
      if not (View in [gvTranslation, gvBinary]) or (FCurrentPath <> '') then
      begin
        KeepFolds;
        SummarySelectFile(nil, Path);
        if FileTree.Selected <> nil then
          RestoreScroll
        { Else the summary is shown when the selection's ShowChanges
          failed. }
        else if FView <> gvSummary then
          if IsChangedPath(Path) then
          begin
            if ShowChanges(Path) then
              RestoreScroll;
          end
          else
          begin
            FSummary.Notice := Format(rsNoLongerChanged, [Path]);
            ShowSummary;
          end;
      end;
    gvRepoDiff:
      begin
        ShowRepoDiff;
        RestoreScroll;
      end;
    gvSubmodule:
      RestoreSubmodule;
    gvHistory:
      if FTimelapse <> nil then
        { The history up to the commit does not change with the work
          tree; the version is drawn again, for the lexer and colors. }
        ShowTimelapseVersion(FTimelapseCommit, False)
      else
      begin
        { The view is rebuilt when the job is done, at the same place. }
        FHistoryTopLine := TopLine;
        FHistoryCaretY := CaretY;
        StartHistory;
      end;
  end;
  UpdateStatus;
end;

{ ---------------------------------------------------------------------------
  Summary and editor
  ---------------------------------------------------------------------------
  The summary and the editor share the space right of the tree; one of
  them is shown. The summary is the view of the repository, the editor the
  view of one file or of the raw repository diff. }
procedure TRepoFrame.ShowSummary;
begin
  LeaveEditorViews;
  FSummaryBox.Visible := True;
  FView := gvSummary;
  { The Repository, Commands, Files, Pull Requests and Project pages and
    the page of a submodule give the box back. }
  if FRepoPage.Visible or FSubPage.Visible or FCommandPage.Visible or FFilesPage.Visible or
    FPullPage.Visible or ((FProjectPage <> nil) and FProjectPage.Visible) then
  begin
    HideBoxPages;
    FSummary.Visible := FRepo.Root <> '';
  end;
  UpdateHomeReadme;
  if FRepo.Root <> '' then
    SetNavRow(navHome)
  else
    SetNavRow(-1);
  FStatus.SetPosition('');
  { A file picked again after the summary must fire the selection event. }
  FileTree.Selected := nil;
  FRepoTree.Selected := nil;
  FSubTree.Selected := nil;
  if FRepo.Root <> '' then
    UpdateStatus;
end;

{ Hides every page of the box, for the one about to show. The welcome
  view is shown at startup, before the later pages exist. }
procedure TRepoFrame.HideBoxPages;
begin
  FWelcome.Visible := False;
  FSummary.Visible := False;
  FReadme.Visible := False;
  FRepoPage.Visible := False;
  FSubPage.Visible := False;
  if FCommandPage <> nil then
    FCommandPage.Visible := False;
  if FFilesPage <> nil then
    FFilesPage.Visible := False;
  if FPullPage <> nil then
    FPullPage.Visible := False;
  if FProjectPage <> nil then
    FProjectPage.Visible := False;
end;

{ Hides the editor and what goes with it, for a page in the box. }
procedure TRepoFrame.LeaveEditorViews;
begin
  FlushEdit;
  LeaveEdit;
  FlushMerge;
  HideMergeView;
  Edit.Visible := False;
  FEditOld.Visible := False;
  FSideSplitter.Visible := False;
  FImageDiff.Visible := False;
  FBinaryView.Visible := False;
  HideMarkdownPreview;
  FHeader.Visible := False;
  FFindBar.Visible := False;
  FSymbolBar.Visible := False;
  AbandonHistoryJob;
  EndTimelapse;
  if FBanner <> nil then
    PlaceUnderTitleBar;
end;

{ FView is set before the call: the layout depends on it. }
procedure TRepoFrame.ShowEditor;
begin
  { A history still being fetched is for a view that is no longer shown,
    unless the same file is shown again in the same comparison, as a
    refresh does while git log runs: that one would never come. A new
    base or range reads the file at another commit, so its job goes. }
  if (FView <> gvHistory) and not (((FHistoryJob <> nil) or (FTimelapseJob <> nil)) and
    (FHistoryPath <> '') and (ShownRelPath = FHistoryPath) and
    (FHistoryRef = HistoryRef)) then
  begin
    AbandonHistoryJob;
    EndTimelapse;
  end;
  { The symbol bar lists the file shown before. }
  FSymbolBar.Visible := False;
  FSummaryBox.Visible := False;
  SetNavRow(-1);
  FImageDiff.Visible := False;
  FBinaryView.Visible := False;
  HideMergeView;
  FHeader.Visible := True;
  SetFoldBand(Edit, FoldingShown);
  ApplyLayout;
  ApplyBlame;
  Edit.Visible := True;
  UpdateMarkdownPreview;
end;

{ An image in the change view: the version compared against and the new
  one side by side in FImageDiff, in the editor's place, under the file
  header. The editor's text is left as it was; FView keeps the views
  of text (find, blame, the navigator) away from it. }
procedure TRepoFrame.ShowImageChanges(const APath: string);
var
  OldRef, NewRef: string;
  OldData, NewData: RawByteString;
  HasOld, HasNew: boolean;
  Oid: string;
  Size: int64;
begin
  AbandonHistoryJob;
  EndTimelapse;
  FRepo.DiffSides(OldRef, NewRef);
  HasOld := FRepo.FileBlob(APath, OldRef, OldData);
  HasNew := FRepo.FileBlob(APath, NewRef, NewData);
  FImageDiff.SetImages(OldData, NewData, HasOld, HasNew);
  { FileBlob gives a pointer only for an object not downloaded. }
  FLfsSides := nil;
  if HasOld and ParseLfsPointer(OldData, Oid, Size) then
    FLfsSides := Concat(FLfsSides, [OldRef]);
  if HasNew and ParseLfsPointer(NewData, Oid, Size) then
    FLfsSides := Concat(FLfsSides, [NewRef]);
  ShowLfsDownload(APath);
  FView := gvImage;
  HideMergeView;
  FSymbolBar.Visible := False;
  FFindBar.Visible := False;
  FSummaryBox.Visible := False;
  SetNavRow(-1);
  FBinaryView.Visible := False;
  Edit.Visible := False;
  HideMarkdownPreview;
  FHeader.Visible := True;
  ApplyLayout;
  FImageDiff.Visible := True;
  FSummary.Selected := APath;
  FStatus.SetPosition('');
end;

{ Download in the header while a side of the file shown is not
  downloaded (FLfsSides): after Use Mine, Use Theirs and Mark Resolved
  for a file in conflict, alone otherwise. }
procedure TRepoFrame.ShowLfsDownload(const APath: string);
begin
  FLfsPill := -1;
  if FLfsSides = nil then
    Exit;
  if IsConflictPath(APath) then
  begin
    FHeader.SetActions([rsUseMine, rsUseTheirs, rsMarkResolved, rsLfsDownloadAction]);
    FLfsPill := 3;
  end
  else
  begin
    FHeader.SetActions([rsLfsDownloadAction]);
    FLfsPill := 0;
  end;
end;

{ A binary file in the change view: its sizes before and after in
  FBinaryView, in the editor's place, as an image is shown. }
procedure TRepoFrame.ShowBinaryChanges(const APath: string);
var
  OldRef, NewRef: string;
  OldSize, NewSize: int64;
  HasOld, HasNew, OldMissing, NewMissing: boolean;
begin
  AbandonHistoryJob;
  EndTimelapse;
  FRepo.DiffSides(OldRef, NewRef);
  HasOld := FRepo.FileSize(APath, OldRef, OldSize, OldMissing);
  HasNew := FRepo.FileSize(APath, NewRef, NewSize, NewMissing);
  FBinaryView.SetChange(APath, HasOld, HasNew, OldSize, NewSize);
  FLfsSides := nil;
  if HasOld and OldMissing then
    FLfsSides := Concat(FLfsSides, [OldRef]);
  if HasNew and NewMissing then
    FLfsSides := Concat(FLfsSides, [NewRef]);
  if FLfsSides <> nil then
    FBinaryView.SetNote(rsLfsNotDownloaded);
  ShowLfsDownload(APath);
  { Text with a stray NUL or two, or in an encoding git has no name
    for, may be read as text when the user asks. Not a file in
    conflict, whose header has its own pills, nor one in Git LFS that
    is not here. }
  FAsTextPill := -1;
  if (FLfsSides = nil) and not IsConflictPath(APath) then
  begin
    FHeader.SetActions([rsShowAsTextAction]);
    FAsTextPill := 0;
  end;
  FView := gvBinary;
  HideMergeView;
  FSymbolBar.Visible := False;
  FFindBar.Visible := False;
  FSummaryBox.Visible := False;
  SetNavRow(-1);
  FImageDiff.Visible := False;
  Edit.Visible := False;
  HideMarkdownPreview;
  FHeader.Visible := True;
  ApplyLayout;
  FBinaryView.Visible := True;
  FSummary.Selected := APath;
  FStatus.SetPosition('');
end;

{ A binary file from File > Open: its size, in the editor's place. }
procedure TRepoFrame.ShowBinaryFile(const AFileName: string);
var
  Info: TSearchRec;
  Size: int64;
begin
  AbandonHistoryJob;
  EndTimelapse;
  Size := 0;
  if FindFirst(AFileName, faAnyFile, Info) = 0 then
  begin
    Size := Info.Size;
    FindClose(Info);
  end;
  FBinaryView.SetFile(AFileName, Size);
  FHeader.SetFile(AFileName, -1);
  FSummary.Selected := '';
  FCurrentPath := '';
  FView := gvBinary;
  HideMergeView;
  Edit.FileName := AFileName;
  FSymbolBar.Visible := False;
  FFindBar.Visible := False;
  FSummaryBox.Visible := False;
  SetNavRow(-1);
  FImageDiff.Visible := False;
  Edit.Visible := False;
  HideMarkdownPreview;
  FHeader.Visible := True;
  ApplyLayout;
  FBinaryView.Visible := True;
  FStatus.SetPosition('');
  UpdateStatus;
  UpdateCaption;
end;

{ The summary paints its own background; it must cover the scroll box. }
procedure TRepoFrame.SummaryBoxResize(Sender: TObject);
begin
  LayoutHome;
  FWelcome.FitHeight(FSummaryBox.ClientHeight);
  FRepoPage.FitHeight(FSummaryBox.ClientHeight);
  FSubPage.FitHeight(FSummaryBox.ClientHeight);
  FCommandPage.FitHeight(FSummaryBox.ClientHeight);
  FFilesPage.FitHeight(FSummaryBox.ClientHeight);
  FPullPage.FitHeight(FSummaryBox.ClientHeight);
end;

{ The welcome view takes the summary's place in the box, with AError
  under its title when opening a repository failed; it stays until a
  repository loads, see LoadRepository. }
procedure TRepoFrame.ShowWelcome(const AError: string);
begin
  FWelcome.SetError(AError);
  FWelcome.SetBusy('');
  AbandonRepoInfoJob;
  { The welcome view is shown at startup, before the pages exist. }
  if FCommandPage <> nil then
    AbandonCommandJob(False);
  FRepoCommands := nil;
  HideBoxPages;
  SetNavRow(-1);
  FTreeClean := False;
  UpdateRepoListItem;
  FWelcome.Visible := True;
  FWelcome.FitHeight(FSummaryBox.ClientHeight);
end;

procedure TRepoFrame.WelcomeOpen(Sender: TObject);
begin
  MenuOpenRepoClick(Sender);
end;

procedure TRepoFrame.WelcomeOpenRecent(Sender: TObject; const ARoot: string);
begin
  FWindow.OpenRepository(ARoot);
end;

procedure TRepoFrame.WelcomeClone(Sender: TObject);
begin
  MenuCloneClick(Sender);
end;

procedure TRepoFrame.WelcomeInit(Sender: TObject);
begin
  MenuInitClick(Sender);
end;

{ A click on a file in the summary selects it in the tree, which shows its
  changes. The tree's node texts are the path components. }
procedure TRepoFrame.SummarySelectFile(Sender: TObject; const APath: string);
var
  Node: TTreeNode;
  Sub: integer;
begin
  { A submodule is shown whether or not the filter leaves its node in
    the tree; ShowSubmodule selects the node when it is there. }
  Sub := SubmoduleAt(APath);
  if Sub >= 0 then
  begin
    FileTree.Selected := nil;
    FSubTree.Selected := nil;
    ShowSubmodule(Sub);
    Exit;
  end;
  Node := FileTree.Items.GetFirstNode;
  while Node <> nil do
  begin
    if (Node.Data <> nil) and (Node.GetTextPath = APath) then
    begin
      FileTree.Selected := Node;
      Node.MakeVisible;
      Exit;
    end;
    Node := Node.GetNext;
  end;
end;

procedure TRepoFrame.MenuSummaryClick(Sender: TObject);
begin
  if FRepo.Root <> '' then
  begin
    FSummary.Notice := '';
    ShowSummary;
  end;
end;

procedure TRepoFrame.MenuRepoDiffClick(Sender: TObject);
begin
  if FRepo.Root <> '' then
    ShowRepoDiff;
end;

{ The work tree's uncommitted changes as one unified diff under the Diff
  lexer, with the +/- lines colored like the change view. }
procedure TRepoFrame.ShowRepoDiff;
var
  i, Added, Deleted: integer;
  Title, DiffText: string;
  Lines: TStringList;
  Spans: TGittanLineSpans;
  InHeader: boolean;
begin
  Title := rsRepoDiffTitle;
  if FRepo.Base <> '' then
    Title := Title + ' ' + BaseLabel;
  FHeader.SetTitle(Title);
  Added := 0;
  Deleted := 0;
  for i := 0 to High(FStats) do
  begin
    Inc(Added, FStats[i].Added);
    Inc(Deleted, FStats[i].Deleted);
  end;
  FHeader.SetCounts(Added, Deleted, False);
  FSummary.Notice := '';
  FCurrentPath := '';
  FManualLexer := False;
  FView := gvRepoDiff;
  DiffText := FRepo.Diff;
  ShowText(Edit, DiffText, App.Lexers.ByName(rsDiffLexer));
  { The words that differ, as in the change view. The diff's own lines
    (hunk and file headers) are given a blank marker so they do not
    count as changes; the text keeps its marker column, so the spans
    are shifted by one. A file's header runs from its "diff" line to
    its first hunk, so a "---"/"+++" line is a header only there: in a
    hunk it is a deleted "-- comment" or an added "++i;". }
  Lines := TStringList.Create;
  try
    Lines.Text := DiffText;
    InHeader := False;
    for i := 0 to Lines.Count - 1 do
    begin
      if Copy(Lines[i], 1, 5) = 'diff ' then
        InHeader := True
      else if Copy(Lines[i], 1, 2) = '@@' then
        InHeader := False;
      if (Lines[i] = '') or not (Lines[i][1] in ['+', '-']) or InHeader then
        Lines[i] := ' ' + Lines[i]
      else if i < Edit.Strings.Count then
        MarkLine(Edit, i, Lines[i][1]);
    end;
    WordDiff(Lines, FIgnoreWhitespace, Spans);
    for i := 0 to Min(High(Spans), Edit.Strings.Count - 1) do
      if Spans[i] <> nil then
        MarkWords(Edit, i, Spans[i], Lines[i][1], 1);
  finally
    Lines.Free;
  end;
  UpdateChangeNav;
  ShowEditor;
  FileTree.Selected := nil;
  FSummary.Selected := '';
  UpdateStatus;
end;

{ Shows one changed file with its deleted lines kept in place: the diff
  with the whole file as context, built into rows by BuildChangeView. The
  lexer comes from the file name. The gaps the user opened are kept when
  the same file is shown again, as on a refresh. False when git could
  not give the diff: the banner says why and the summary is shown, so
  the tree and the view do not tell of different files. }
function TRepoFrame.ShowChanges(const APath: string): boolean;
var
  Lines: TStringList;
  i, c, Added, Deleted: integer;
  Binary: boolean;
  Encoding: string;
begin
  { Asked before the header names the next file, not when the text is
    replaced further down. }
  FlushEdit;
  if APath <> FMergePath then
    FlushMerge;
  i := StatIndexOf(APath);
  Result := False;
  { A binary file has no lines to diff; a new one would be read as
    text. }
  Binary := (i >= 0) and FStats[i].Binary;
  FDecoded := '';
  FAsTextPill := -1;
  if APath <> FPlainPath then
    FPlainPath := '';
  if APath <> FBinaryPath then
    FBinaryPath := ''
  { Text by now, but asked to be seen as binary; one in conflict has no
    Show as Text to go back by. }
  else if (i >= 0) and (FStats[i].Kind <> ckConflict) then
    Binary := True;
  { Before the diff is read: a write meanwhile makes the stamp an older
    one's, and a jump to a line reads the changes again. }
  FFileStamp := ShownFileStamp(IncludeTrailingPathDelimiter(FRepo.Root) +
    SetDirSeparators(APath));
  Lines := TStringList.Create;
  try
    { UTF-16 is text, and so is what the user asked to see as text;
      read only: Discard and Leave Out go by the stat, still binary, and
      there is no Edit (SetChangeActions) or blame. }
    if Binary and not IsImagePath(APath) and (FBinaryPath <> APath) and
      (FRepo.DecodedChanges(APath, False, Lines, Encoding) or (FPlainPath = APath) and
      FRepo.DecodedChanges(APath, True, Lines, Encoding)) then
    begin
      Binary := False;
      FDecoded := Encoding;
    end
    else if not Binary and not FRepo.FileChanges(APath, Lines) then
    begin
      StatusNote(FRepo.Error, True);
      FSummary.Notice := '';
      ShowSummary;
      Exit;
    end;
    Result := True;
    FChangeLines.Assign(Lines);
    FRawChangeLines.Assign(Lines);
  finally
    Lines.Free;
  end;
  { The changes kept as code this session are plain lines from here on
    (see umain.discard.inc). Not in a binary file shown as text: its
    pairs are of the bytes, and no Unkeep is offered there to show them
    again, so a pair kept before it was decoded hides nothing. }
  if FDecoded = '' then
    FKeeps.Apply(APath, FChangeLines, FKeptOf, FKeptOldNum)
  else
    ApplyKeeps(FChangeLines, [], FKeptOf, FKeptOldNum);
  if APath <> FCurrentPath then
    FExpanded := nil;
  { The file may have changed since the head was mapped onto it. }
  FMapDiffKey := '';
  { The diff may have changed, so the blocks and their headings are
    found again after the parse. }
  FHeadings := nil;
  FCurrentPath := APath;
  SetOverscroll(0);
  FSummary.Notice := '';
  FHeader.SetFile(APath, -1);
  FConflictRoles := nil;
  FConflictStarts := nil;
  FConflictEnds := nil;
  if i >= 0 then
  begin
    FHeader.SetFile(APath, StatIcon(FStats[i]));
    FHeader.SetCounts(FStats[i].Added, FStats[i].Deleted, FStats[i].Binary or Binary);
    FHeader.SetStage(FStats[i].Staged, FStats[i].Unstaged);
    if FDecoded <> '' then
    begin
      { git counts no lines of a binary file. }
      Added := 0;
      Deleted := 0;
      { Of the diff as it is, before anything is shown as kept. }
      for c := 0 to FRawChangeLines.Count - 1 do
        if FRawChangeLines[c] <> '' then
          case FRawChangeLines[c][1] of
            '+': Inc(Added);
            '-': Inc(Deleted);
          end;
      FHeader.SetCounts(Added, Deleted, False);
      FHeader.SetDetail(FDecoded);
    end;
    if FStats[i].Kind = ckConflict then
    begin
      FConflictRoles := ConflictRoles(FChangeLines, FRepo.ConflictMarkerSize(APath));
      FConflictStarts := ConflictStarts(FConflictRoles, FChangeLines);
      SetLength(FConflictEnds, Length(FConflictStarts));
      for c := 0 to High(FConflictStarts) do
        FConflictEnds[c] := ConflictEnd(FChangeLines, FConflictRoles, FConflictStarts[c]);
      { The merge editor takes no decoded text (CanOpenMerge). }
      if (Length(FConflictStarts) > 0) and (FDecoded = '') then
        FHeader.SetActions([rsUseMine, rsUseTheirs, rsMarkResolved, rsOpenMerge])
      else
        FHeader.SetActions([rsUseMine, rsUseTheirs, rsMarkResolved]);
    end;
  end;
  LockNote;
  if IsImagePath(APath) then
  begin
    ShowImageChanges(APath);
    UpdateChangeNav;
    UpdateStatus;
    Exit;
  end;
  if Binary then
  begin
    ShowBinaryChanges(APath);
    UpdateChangeNav;
    UpdateStatus;
    Exit;
  end;
  { The translations are read from the file as it is, which is no use for
    one decoded (UTF-16). }
  if FTranslations and IsPoPath(APath) and (FConflictRoles = nil) and (FDecoded = '') then
  begin
    ShowTranslationChanges(APath);
    Exit;
  end;
  if FMergeMode and CanOpenMerge then
  begin
    ShowMergeView(APath);
    Exit;
  end;
  FManualLexer := False;
  FView := gvChanges;
  ApplyLeftOut;
  SetChangeActions;
  ApplyLayout;
  BuildChangeView;
  { The summary marks the row of the file the editor showed last. }
  FSummary.Selected := APath;
  UpdateChangeNav;
  ShowEditor;
  Edit.FileName := IncludeTrailingPathDelimiter(FRepo.Root) +
    SetDirSeparators(APath);
  UpdateStatus;
  Edit.Update;
  StartBlame;
end;

{ ---------------------------------------------------------------------------
  File tree
  ---------------------------------------------------------------------------
  One node per path component of each changed file. A file node has Data
  set and a badge for its change kind; a folder node has Data = nil and
  the folder icon with a dot for the worst change inside; a submodule,
  which git status reports as one entry, has Data = nil and the plain
  folder icon. A folder is never opened; a submodule shows ShowSubmodule.
  git lists paths sorted, so the folder node of the previous
  path is reused when the folder repeats. }
procedure TRepoFrame.FillFileTree(const AStats: TGittanFileStats);
var
  Path, Dir, Part: string;
  DirNode, Node, LastDir: TTreeNode;
  LastDirPath: string;
  i, Start, Sep: integer;
  Kind, FolderKind: TGittanChangeKind;
  { The folders above a path the filter hides, nil while none is. }
  Hidden: TStringList;

  { A folder whose one row is a file or another folder shares that
    row's line, "src/ui" or "assets/logo.bin": the row moves up in the
    folder's place with the folder's name before its own, so its path
    (GetTextPath) is what it was, and so on down while the folder it
    made has one row too. A folder the filter hides changes of keeps
    its row, which acts on all of them (HidesChanges). }
  function HidesChanges(ANode: TTreeNode): boolean;
  begin
    Result := (Hidden <> nil) and (Hidden.IndexOf(ANode.GetTextPath) >= 0);
  end;

  { Notes the folders above APath, a path the filter hides, in Hidden:
    one pass over the paths, where looking through all of them for each
    folder made a filter edit in a large change slow. }
  procedure NoteHidden(const APath: string);
  var
    j: integer;
  begin
    if Hidden = nil then
    begin
      Hidden := TStringList.Create;
      Hidden.CaseSensitive := True;
      Hidden.Sorted := True;
      Hidden.Duplicates := dupIgnore;
    end;
    for j := Length(APath) downto 2 do
      if APath[j] = '/' then
        Hidden.Add(Copy(APath, 1, j - 1));
  end;

  procedure Compact(ANode: TTreeNode);
  var
    Child, Next: TTreeNode;
  begin
    while (ANode.Data = nil) and (ANode.Count = 1) and not HidesChanges(ANode) do
    begin
      Child := ANode.GetFirstChild;
      Child.Text := ANode.Text + '/' + Child.Text;
      Child.MoveTo(ANode, naInsert);
      ANode.Delete;
      ANode := Child;
    end;
    Child := ANode.GetFirstChild;
    while Child <> nil do
    begin
      Next := Child.GetNextSibling;
      Compact(Child);
      Child := Next;
    end;
  end;

begin
  Hidden := nil;
  FileTree.BeginUpdate;
  try
    FileTree.Items.Clear;
    LastDir := nil;
    LastDirPath := '';
    for i := 0 to High(AStats) do
    begin
      Path := AStats[i].Path;
      if Path = '' then
        Continue;
      if (FTreeFilterText <> '') and (Pos(FTreeFilterText, LowerCase(Path)) = 0) then
      begin
        NoteHidden(Path);
        Continue;
      end;
      Dir := ExtractFilePath(Path);
      if (i > 0) and (Dir = LastDirPath) then
        DirNode := LastDir
      else
      begin
        DirNode := nil;
        Start := 1;
        repeat
          Sep := Pos('/', Path, Start);
          if Sep = 0 then
            Break;
          Part := Copy(Path, Start, Sep - Start);
          Start := Sep + 1;
          if DirNode = nil then
            Node := FileTree.Items.GetFirstNode
          else
            Node := DirNode.GetFirstChild;
          while (Node <> nil) and (Node.Text <> Part) do
            Node := Node.GetNextSibling;
          if Node = nil then
          begin
            Node := FileTree.Items.AddChild(DirNode, Part);
            Node.ImageIndex := iconFolder;
            Node.SelectedIndex := iconFolder;
          end;
          DirNode := Node;
        until False;
        LastDir := DirNode;
        LastDirPath := Dir;
      end;
      Node := FileTree.Items.AddChild(DirNode, ExtractFileName(Path));
      { A submodule is a folder on disk; a deleted file is not one, even
        when a folder of its name came in its place. }
      if (AStats[i].Kind <> ckDeleted) and DirectoryExists(IncludeTrailingPathDelimiter(FRepo.Root) +
        SetDirSeparators(Path)) then
        Node.ImageIndex := iconFolder
      else
      begin
        Node.Data := Pointer(1);
        Node.ImageIndex := StatIcon(AStats[i]);
      end;
      Node.SelectedIndex := Node.ImageIndex;
      { Every folder above carries a dot in the color of the most severe
        change inside it. }
      Kind := AStats[i].Kind;
      Node := DirNode;
      while Node <> nil do
      begin
        if FolderIconKind(Node.ImageIndex, FolderKind) then
          Kind := WorseKind(Kind, FolderKind);
        Node.ImageIndex := FolderIcon(Kind);
        Node.SelectedIndex := Node.ImageIndex;
        Node := Node.Parent;
      end;
    end;
    Node := FileTree.Items.GetFirstNode;
    while Node <> nil do
    begin
      LastDir := Node.GetNextSibling;
      Compact(Node);
      Node := LastDir;
    end;
    FileTree.CustomSort(@CompareTreeNodes);
    { Every changed file is in view from the start. }
    FTreeFolding := True;
    FileTree.FullExpand;
  finally
    FTreeFolding := False;
    FileTree.EndUpdate;
    Hidden.Free;
  end;
  LayoutRepoFiles;
  if FTreeClean <> (Length(AStats) = 0) then
  begin
    FTreeClean := Length(AStats) = 0;
    FileTree.Invalidate;
  end;
  if FCommitOn <> nil then
    ApplyCommitChecks;
end;

{ The empty tree of a clean repository shows the summary's mark for it
  in gray, so it stays quiet beside the green one in the summary: a
  large disc with a check cut out of it, with "No changes" under it, in
  the middle of the tree. }
procedure TRepoFrame.FileTreeAdvancedCustomDraw(Sender: TCustomTreeView;
  const ARect: TRect; Stage: TCustomDrawStage; var DefaultDraw: boolean);
const
  Disc = 40;
  Gap = 10;
var
  C: TCanvas;
  X, Y, TextH: integer;
  DiscColor: TColor;
begin
  DefaultDraw := True;
  if (Stage <> cdPostPaint) or not FTreeClean or (Sender.Items.Count > 0) then
    Exit;
  C := Sender.Canvas;
  C.Font := Sender.Font;
  TextH := C.TextHeight('Xg');
  X := (Sender.ClientWidth - Disc) div 2;
  Y := (Sender.ClientHeight - Disc - Gap - TextH) div 2;
  if FDark then
    DiscColor := RGBToColor(85, 85, 87)
  else
    DiscColor := RGBToColor(196, 196, 198);
  SmoothCheckDisc(C, X, Y, Disc, DiscColor, Sender.BackgroundColor, 4,
    Sender.GetCanvasScaleFactor);
  C.Brush.Style := bsClear;
  if FDark then
    C.Font.Color := RGBToColor(150, 150, 150)
  else
    C.Font.Color := RGBToColor(110, 110, 110);
  C.TextOut((Sender.ClientWidth - C.TextWidth(rsTreeClean)) div 2,
    Y + Disc + Gap, rsTreeClean);
end;

{ ---------------------------------------------------------------------------
  The tree filter
  ---------------------------------------------------------------------------
  The tree comes from umain.lfm aligned left on the form; it is moved
  into a panel of the same width under a native edit field, so the
  splitter sizes the panel and the settings keep its width. }
procedure TRepoFrame.SetupTreeFilter;
begin
  FTreePanel := TPanel.Create(Self);
  FTreePanel.BevelOuter := bvNone;
  FTreePanel.Caption := '';
  FTreePanel.Width := FileTree.Width;
  FTreePanel.Left := 0;
  FTreePanel.Align := alLeft;
  FTreePanel.Parent := Self;
  FSearchBox := TGittanSearchBox.Create(Self);
  FSearchBox.Align := alTop;
  FSearchBox.BorderSpacing.Around := 6;
  FSearchBox.OnChange := @TreeFilterChange;
  FSearchBox.ShowHint := True;
  FSearchBox.Parent := FTreePanel;
  FSearchBox.FitHeight;
  FTreeFilter := FSearchBox.Edit;
  FTreeFilter.TextHint := rsFilterHint;
  FTreeFilter.OnKeyDown := @TreeFilterKeyDown;
  SetupSideNav;
  FileTree.Parent := FTreePanel;
  FileTree.Align := alClient;
end;

{ ---------------------------------------------------------------------------
  The title bar
  ---------------------------------------------------------------------------
  On macOS the content reaches under the title bar, which is made
  transparent (gittan.titlebar.pp), so the tree panel's shade runs up to
  the top edge on the left and the editor's background on the right, as
  a sidebar does in Finder or Mail. The title bar still takes the mouse
  in the strip (a drag moves the window, a double click zooms it), so
  the controls at the top of both, the filter field and the header or
  the summary, are moved down by the strip's height, and the splitter
  too, which otherwise showed its cursor where a drag moved the window.
  The window makes the strip and the toolbar in it (uwindow); on Windows
  and GTK 3 it draws the title bar itself (gittan.owntitlebar), with the
  name, the menus and the caption buttons, above the frames. The filter
  field over the tree, the header's navigator and its pills are the
  frame's own. }
procedure TRepoFrame.SetupTitleBar;
begin
  FSearchBox.BorderSpacing.Top := FTitleBarHeight;
  PlaceUnderTitleBar;
  TreeSplitter.BorderSpacing.Top := FTitleBarHeight;
  ColorSidebar;
end;

{ The indexing's progress as a band along the top edge of the window,
  over the title bar (macOS) or in the form's own title bar (Windows and
  GTK 3; the status bar has its own bar). It is
  shown for every file, not only when the status bar is updated: the
  big files of a large repository take seconds between those. }
procedure TRepoFrame.UpdateIndexBand;
begin
  if not FWindow.IsActive(Self) then
    Exit;
  {$IFDEF LCLCocoa}
  if FIndexing then
    ShowTitleBand(FWindow.Handle, FIndexPos, FIndexTotal, ColorToRGB(FBandTrack),
      ColorToRGB(FBandFill))
  else
    HideTitleBand(FWindow.Handle);
  {$ENDIF}
  {$IFDEF OWNBAR}
  if FIndexing then
    OwnBar.SetBand(FIndexPos, FIndexTotal, FBandTrack, FBandFill)
  else
    OwnBar.SetBand(0, 0, FBandTrack, FBandFill);
  {$ENDIF}
end;

{ The tree panel and its trees take the gutter's shade, as the section
  headers do, so the sidebar is one block from the title bar down to the
  status bar, and the form too, for the notch above the splitter; the
  editor panel takes the editor's background, which shows in the strip
  above the header or the summary. }
procedure TRepoFrame.ColorSidebar;
var
  Shade: TColor;
begin
  if FTreePanel = nil then
    Exit;
  Shade := SidebarShade(FDark);
  FTreePanel.Color := Shade;
  if FDark then
    FSearchBox.SetColors(RGBToColor(48, 48, 49), RGBToColor(66, 66, 67),
      Edit.Colors.TextFont, RGBToColor(140, 140, 140), RGBToColor(220, 220, 220))
  else
    FSearchBox.SetColors(clWhite, RGBToColor(212, 212, 212), RGBToColor(30, 30, 30),
      RGBToColor(130, 130, 130), RGBToColor(40, 40, 40));
  Color := Shade;
  FWindow.Color := Shade;
  FileTree.BackgroundColor := Shade;
  ThemeSideNav(FSideNav, FDark, Edit.Colors.TextFont);
  if FRepoTree <> nil then
    FRepoTree.BackgroundColor := Shade;
  if FSubTree <> nil then
    FSubTree.BackgroundColor := Shade;
  EditorPanel.Color := Edit.Colors.TextBG;
  {$IFDEF OWNBAR}
  { The title bar runs the sidebar's shade over the sidebar and the
    editor's background over the rest, with the tabs on it. }
  if OwnBar <> nil then
    if FDark then
      OwnBar.SetColors(Shade, Edit.Colors.TextBG, Edit.Colors.TextFont,
        RGBToColor(150, 150, 150), RGBToColor(55, 55, 56), RGBToColor(85, 85, 86),
        RGBToColor(62, 62, 63), RGBToColor(100, 160, 240))
    else
      OwnBar.SetColors(Shade, Edit.Colors.TextBG, RGBToColor(30, 30, 30),
        RGBToColor(110, 110, 110), clWhite, RGBToColor(205, 205, 205),
        RGBToColor(229, 229, 229), RGBToColor(0, 110, 230));
  {$ENDIF}
end;

{ Rebuilds the tree for the new filter and keeps the shown file selected
  without reloading it. }
procedure TRepoFrame.TreeFilterChange(Sender: TObject);
var
  Handler: TNotifyEvent;
begin
  FTreeFilterText := LowerCase(Trim(FTreeFilter.Text));
  Handler := FileTree.OnSelectionChanged;
  FileTree.OnSelectionChanged := nil;
  try
    FillFileTree(FStats);
    if (FView = gvChanges) and (FCurrentPath <> '') then
      SummarySelectFile(nil, FCurrentPath);
  finally
    FileTree.OnSelectionChanged := Handler;
  end;
end;

{ Escape clears the filter, or leaves the field when it is empty; Enter
  and Down go to the tree. }
procedure TRepoFrame.TreeFilterKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
begin
  case Key of
    VK_ESCAPE:
      begin
        Key := 0;
        if FTreeFilter.Text <> '' then
          FTreeFilter.Text := ''
        else if FileTree.CanFocus then
          FileTree.SetFocus;
      end;
    VK_RETURN, VK_DOWN:
      begin
        Key := 0;
        if FileTree.CanFocus then
        begin
          if (FileTree.Selected = nil) and (FileTree.Items.Count > 0) then
            FileTree.Selected := FileTree.Items.GetFirstNode;
          FileTree.SetFocus;
        end;
      end;
  end;
end;


{ A command's key runs it (CommandKey). }
procedure TRepoFrame.FormKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
begin
  { The terminal's keys are the shell's, the Git Log's and the Search
    view's their own. }
  if BottomFocused then
    Exit;
  if TimelapseKey(Key, Shift) or HistoryEscape(Key, Shift) or CommandKey(Key, Shift) then
    Key := 0;
end;



procedure TRepoFrame.MenuFilterFilesClick(Sender: TObject);
begin
  if FTreeFilter.CanFocus then
  begin
    FTreeFilter.SetFocus;
    FTreeFilter.SelectAll;
  end;
end;

{ Folders before files, then by name ignoring case. }
function TRepoFrame.CompareTreeNodes(Node1, Node2: TTreeNode): integer;
begin
  Result := Ord(Node1.Data <> nil) - Ord(Node2.Data <> nil);
  if Result = 0 then
    Result := CompareText(Node1.Text, Node2.Text);
end;

{ Selecting a file shows its changes, a submodule how it moved. Folders
  only expand. A deleted file still has a diff: every line of it,
  deleted. }
procedure TRepoFrame.FileTreeSelectionChanged(Sender: TObject);
var
  Node: TTreeNode;
  Sub: integer;
begin
  Node := FileTree.Selected;
  if (Node = nil) or (FRepo.Root = '') then
    Exit;
  Sub := -1;
  if Node.Data = nil then
  begin
    Sub := SubmoduleAt(Node.GetTextPath);
    if Sub < 0 then
      Exit;
  end;
  { One selection among the trees. }
  FRepoTree.Selected := nil;
  FSubTree.Selected := nil;
  if Sub >= 0 then
    ShowSubmodule(Sub)
  else
  begin
    if ShowChanges(Node.GetTextPath) then
      GoToFirstChange;
  end;
end;

{ The file under the mouse gets its StatHint after Application.HintPause.
  The tree's own hint is set only when the timer fires and cleared when
  the mouse moves to another row, since the LCL's hint does not follow a
  hint that changes within one control on Cocoa. }
procedure TRepoFrame.FileTreeMouseMove(Sender: TObject; Shift: TShiftState; X, Y: integer);
var
  Node: TTreeNode;
  Tip, Path: string;
  i: integer;
begin
  Tip := '';
  Node := FileTree.GetNodeAt(X, Y);
  if (Node <> nil) and (Node.Data <> nil) then
  begin
    Path := Node.GetTextPath;
    i := StatIndexOf(Path);
    if i >= 0 then
      Tip := StatHint(FStats[i]) + FileThreadsHint(Path);
  end
  else if Node <> nil then
  begin
    i := SubmoduleAt(Node.GetTextPath);
    if i >= 0 then
      Tip := SubmoduleMoveHint(i);
  end;
  SetTreeHint(FileTree, Node, Tip);
end;

{ The hint ATip for ANode of ATree, shown after the hint pause; the same
  row with the same hint changes nothing, so the hint is not restarted
  as the mouse moves within it. }
procedure TRepoFrame.SetTreeHint(ATree: TTreeView; ANode: TTreeNode; const ATip: string);
begin
  if ATip = '' then
    ANode := nil;
  if (ATree = FTreeHintTree) and (ANode = FTreeHintNode) and (ATip = FTreeHint) then
    Exit;
  FileTreeMouseLeave(ATree);
  FTreeHintTree := ATree;
  FTreeHintNode := ANode;
  FTreeHint := ATip;
  FTreeHintTimer.Enabled := ATip <> '';
end;

{ Also the submodule tree's OnMouseLeave. }
procedure TRepoFrame.FileTreeMouseLeave(Sender: TObject);
begin
  FTreeHintTimer.Enabled := False;
  if (FTreeHintTree <> nil) and (FTreeHintTree.Hint <> '') then
  begin
    Application.CancelHint;
    FTreeHintTree.Hint := '';
  end;
  FTreeHint := '';
  FTreeHintNode := nil;
  FTreeHintTree := nil;
end;

procedure TRepoFrame.TreeHintTimerTimer(Sender: TObject);
begin
  FTreeHintTimer.Enabled := False;
  if (FTreeHint = '') or (FTreeHintTree = nil) then
    Exit;
  FTreeHintTree.Hint := FTreeHint;
  Application.ActivateHint(Mouse.CursorPos);
end;

const
  { The branch list's action rows (umain.branches.inc), in FBranchNames:
    no branch name holds a colon. }
  BranchNew = ':new';
  BranchGone = ':gone';

{$I umain.diffview.inc}
{$I umain.actions.inc}
{$I umain.gotodef.inc}
{$I umain.blame.inc}
{$I umain.discard.inc}
{$I umain.leaveout.inc}
{$I umain.absorb.inc}
{$I umain.index.inc}
{$I umain.history.inc}
{$I umain.timelapse.inc}
{$I umain.repofiles.inc}
{$I umain.repopage.inc}
{$I umain.commands.inc}
{$I umain.terminal.inc}
{$I umain.project.inc}
{$I umain.submodules.inc}
{$I umain.update.inc}
{$I umain.reviews.inc}
{$I umain.translations.inc}
{$I umain.conflicts.inc}
{$I umain.commitactions.inc}
{$I umain.issues.inc}
{$I umain.branches.inc}
{$I umain.tobranch.inc}
{$I umain.rebase.inc}
{$I umain.stash.inc}
{$I umain.worktrees.inc}
{$I umain.gitflow.inc}
{$I umain.repolist.inc}
{$I umain.palette.inc}
{$I umain.nav.inc}
{$I umain.undo.inc}
{$I umain.tags.inc}
{$I umain.reflog.inc}
{$I umain.bisect.inc}
{$I umain.revert.inc}
{$I umain.movefiles.inc}
{$I umain.clean.inc}
{$I umain.patches.inc}
{$I umain.clone.inc}
{$I umain.files.inc}
{$I umain.pulls.inc}
{$I umain.checks.inc}
{$I umain.commit.inc}
{$I umain.ai.inc}
{$I umain.remote.inc}
{$I umain.lfslocks.inc}
{$I umain.mdpreview.inc}
{$I umain.merge.inc}
{$I umain.ext.inc}

end.

