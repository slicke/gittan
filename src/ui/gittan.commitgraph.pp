unit gittan.commitgraph;

{** The commit graph: a panel in the middle of the form that shows the
  newest commits of every branch as a graph, each in its lane with the
  lines to its parents, the branches and tags on it as chips, its
  subject, author, age and short id, and an arrow on those not pushed
  or not pulled yet. The header names the branch and how far it is from
  its upstream, and holds the search field: what is typed there
  (ParseGraphFilter in gittan.graph: words, author:, since:, until:,
  path:, change:) keeps only the commits that match, as a flat list,
  since the lanes of a part of the history mean nothing. The commits a
  path filter asks for come from the owner (OnPathCommits), who asks
  git; those a change filter asks for take longer, so the owner is
  asked (OnChangeCommits) and answers later with SetChangeCommits,
  the list saying meanwhile that it searches;
  when the log shown was cut and a filter is typed, the owner is asked
  for the whole log once (OnMore), as it is by a click on the last row
  that says the log was cut.

  Like the popup list it is a child of the form, placed over whatever
  the form shows. Up and Down move in it, Enter or a click picks a
  commit (OnPick with its id); a right click or the Menu key asks for
  the commit's menu (OnContext, with the commit and where to show it);
  Escape (with an empty field; else it empties the field), the close
  button, a click outside the panel or the application going to the
  background closes it. The rows sit in a TScrollBox for native
  scrolling; a control may not be taller than 32767 px in the LCL, so
  with more rows than fit that the rows control stays at MaxRowsHeight
  and the scroll position is mapped onto the rows (RowShift), which costs
  nothing but a coarser scroll. One commit may be marked (Marked, its
  id), for the owner's "compare with the marked commit": its short id
  is shown in the accent.

  A row can be dragged onto the row of the commit HEAD is on: that row
  is outlined in the accent while the mouse is over it, the box scrolls
  when the mouse nears its top or bottom, and the release there asks the
  owner (OnDrop, with both commits and where to show a menu) what to do,
  a merge of the dragged commit into the branch. Escape gives the drag
  up. A tip (Tip, from the owner) may say so in a strip at the bottom
  of the panel, with a Don't Show Again link that raises OnTipDismiss.

  The Statistics toggle in the header shows, in the place of the rows,
  how many of the commits shown there are per week, as a bar for every
  week with each of the authors with the most commits in a lane color,
  and a row for every author with their count and their weeks; a click
  on an author's row filters the log to them (CommitStats in
  gittan.commitstats). Turned on while the log shown was cut, it asks
  for the whole log first, as a filter does.

  While the owner leaves branches out of the log (BranchFilter, what it
  says: "Only main", "2 Hidden"), a chip left of the toggles says so,
  and a click on it raises OnBranchFilterClear.

  With AuthorPictures on, each author's picture (gittan.authorpictures)
  is drawn in the place of their initials once it has come, fetched by a
  job a few authors at a time, from the top row down, and kept for as
  long as the graph is; an author without a picture keeps the
  initials. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, Forms, StdCtrls, ExtCtrls,
  LCLType, LMessages, gittan.graph, gittan.commitstats, gittan.popuphook, gittan.signing,
  gittan.job, gittan.avatar, gittan.authorpictures;

type
  TGittanGraphPickEvent = procedure(Sender: TObject; const AHash: string) of object;
  TGittanGraphContextEvent = procedure(Sender: TObject; const ACommit: TGittanGraphCommit;
    const AScreenPos: TPoint) of object;
  {** ASource was dragged onto ATarget, the commit HEAD is on, and let
    go at AScreenPos. }
  TGittanGraphDropEvent = procedure(Sender: TObject;
    const ASource, ATarget: TGittanGraphCommit; const AScreenPos: TPoint) of object;
  {** Asked for the ids of the commits that touched APath, added to
    AHashes. }
  TGittanGraphPathEvent = procedure(Sender: TObject; const APath: string;
    AHashes: TStrings) of object;
  TGittanGraphChangeEvent = procedure(Sender: TObject;
    const AChanges: TStringArray) of object;
  {** A double click on a branch's label: ALabel is the ref it names. }
  TGittanGraphRefEvent = procedure(Sender: TObject; const ALabel: TGittanRefLabel) of object;

  TGittanCommitGraph = class;

  { TGittanGraphBox }

  {** The scroll box: a scroll repaints the rows, since with the mapped
    scroll position more than the exposed strip changes. }
  TGittanGraphBox = class(TScrollBox)
  private
    FGraph: TGittanCommitGraph;
  protected
    procedure WMVScroll(var Message: TLMVScroll); message LM_VSCROLL;
  end;

  { TGittanGraphRows }

  {** The rows, inside the scroll box: painting and the mouse are the
    graph's, it only forwards them. }
  TGittanGraphRows = class(TCustomControl)
  private
    FGraph: TGittanCommitGraph;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
      override;
    procedure MouseMove(Shift: TShiftState; X, Y: integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
      override;
    procedure MouseLeave; override;
    procedure KeyDown(var Key: word; Shift: TShiftState); override;
    procedure DoOnShowHint(HintInfo: PHintInfo); override;
  end;

  { TGittanCommitGraph }

  TGittanCommitGraph = class(TCustomControl)
  private
    FBox: TGittanGraphBox;
    FRows: TGittanGraphRows;
    FEdit: TEdit;
    FTimer: TTimer;
    FCommits: TGittanGraphCommits;
    { Per commit, worked out once since a paint of a row has to be quick
      while it scrolls: the author and age, the age alone, the subject
      as it was last cut to fit, with the room it was cut for (-1 before
      the first paint), and for the filter the text the words are
      looked for in and the author, both in lower case. }
    FMetaFull, FMetaAge, FSubjects, FSearch, FAuthorKeys: array of string;
    FSubjectRoom: TIntegerDynArray;
    { The length of the longest short id, which follows core.abbrev and
      the size of the repository (seven at least): the column is as
      wide as that many zeros. }
    FIdChars: integer;
    { The commit of every row shown: all of them, or those the filter
      keeps. }
    FShown: TIntegerDynArray;
    FFilter: TGittanGraphFilter;
    FFiltered: boolean;
    { The commits touching the paths of the filter, and the paths they
      were asked for. }
    FPathHashes: TStringList;
    FPathKey: string;
    { The commits making the changes of the filter: the changes they are
      wanted for (FChangeKey, '' for none), those they were found for
      (FChangeDone), and git's reason when the search failed. }
    FChangeHashes: TStringList;
    FChangeKey, FChangeDone, FChangeError: string;
    { The commit highlighted when a search for changes began, highlighted
      again when it ends, since the rows are empty meanwhile. }
    FChangeKeep: string;
    { The search text the rows were last filtered with, which a pick
      keeps with them: the field may hold more not yet applied. }
    FAppliedText: string;
    { By FCommits' index too: the labels of the refs, and the author's
      initials and the number that picks the disc's color. }
    FLabels: array of TGittanRefLabels;
    { Where PaintRefs drew each label of a row, left (X) to right (Y),
      for a click on one; by FCommits' index as FLabels, and only for the
      labels that had room. }
    FLabelSpans: array of array of TPoint;
    { A click on a branch's label waits a double click's time for the
      second (FClickTimer); FClickRef is the label, FClickRow its row and
      FClickHash that row's commit (a reload or a filter meanwhile moves
      it), and FSwallowUp drops the release of the second click. }
    FClickTimer: TTimer;
    FClickRow: integer;
    FClickHash: string;
    FClickRef: TGittanRefLabel;
    FSwallowUp: boolean;
    FOnRefOpen: TGittanGraphRefEvent;
    FInitials: array of string;
    { Each row's author's email, trimmed and in lower case; the pictures
      by those (an avatar without an image for one asked for that has
      none), those whose request got no answer (asked again after the
      next Load), the job fetching more, the jobs done with, and whether
      to fetch them at all. }
    FEmailKeys: array of string;
    FPictures, FPicturesMissed: TStringList;
    FPictureJob: TGittanAuthorPictureJob;
    FPictureZombies: TGittanJobReaper;
    FAuthorPictures: boolean;
    FRemoteNames: TStringArray;
    FAuthorHues: TIntegerDynArray;
    { The width of the labels' column, -1 until it is measured. }
    FLabelWidth: integer;
    { The uncommitted changes: how many files, how many of them go into
      the commit (-1 when that is not chosen), whether FCommits starts
      with their row, and the row their own line ends at. }
    FPendingFiles, FPendingIncluded, FPendingEnd: integer;
    FPending: boolean;
    FOnPickChanges: TNotifyEvent;
    { The stashes the owner gave (SetStashes), and how many of them got a
      row above the commit they were made on. }
    FStashRows: TGittanGraphCommits;
    FStashCount: integer;
    FOnPickStash: TGittanGraphPickEvent;
    FLanes: integer;
    FMore, FAskedMore: boolean;
    FBranch: string;
    FAhead, FBehind: integer;
    FHasUpstream: boolean;
    { The highlighted row, the one Enter picks; -1 for none. }
    FCurrent: integer;
    FMarked: string;
    { A drag: the row the left button went down on (-1 for none) and
      where, whether the mouse has gone far enough from there for a
      drag, the row it would be dropped on (-1 for none), and the timer
      that scrolls the box while the mouse is near its top or bottom.
      FDragGivenUp: a drag given up with the button still down, whose
      release then does nothing. }
    FPressRow, FDropRow: integer;
    FPressPoint: TPoint;
    FDragging, FDragGivenUp: boolean;
    FDragTimer: TTimer;
    FCloseRect: TRect;
    FCloseHot, FFooterHot: boolean;
    { The statistics shown in the place of the rows while FStatsOn, the
      toggle's place in the header, and the week and author under the
      mouse (-1 for none). }
    FStatsOn, FStatsHot: boolean;
    FStats: TGittanCommitStats;
    FStatsRect: TRect;
    { The toggles left of it, First Parent (0) and No Merges (1): what
      the log was read with, their places, and the one under the mouse
      (-1 for none). The owner reads the log again on OnReload. }
    FFirstParent, FNoMerges: boolean;
    FOptionRects: array[0..2] of TRect;
    FOptionHot: integer;
    FOnReload: TNotifyEvent;
    { The chip of the branches left out (2 in FOptionRects): its caption,
      '' while there is none. }
    FBranchFilter: string;
    FOnBranchFilterClear: TNotifyEvent;
    FTip: string;
    FTipRect, FTipLinkRect: TRect;
    FTipHot: boolean;
    FOnTipDismiss: TNotifyEvent;
    FStatsWeek, FStatsAuthor: integer;
    { The most commits one author made in one week, which the authors'
      bars are drawn against. }
    FStatsAuthorMax: integer;
    FHook: TGittanPopupHook;
    FBack, FText, FDim, FHover, FLine, FAccent, FTag, FOk, FErrorColor: TColor;
    { What is known of each commit's signature (by FCommits' index;
      ssNone until the owner tells, SetSignatures), the commits' ids
      sorted with their indexes, and whether any is signed, which gives
      every row room for the shield. }
    FSigns: array of TGittanSignature;
    FSignIndex: TStringList;
    FAnySigned: boolean;
    FLaneColors: array of TColor;
    FOnPick: TGittanGraphPickEvent;
    FOnContext: TGittanGraphContextEvent;
    FOnDrop: TGittanGraphDropEvent;
    FOnMore: TNotifyEvent;
    FOnPathCommits: TGittanGraphPathEvent;
    FOnChangeCommits: TGittanGraphChangeEvent;
    FOnClose: TNotifyEvent;
    procedure Context(const AScreenPos: TPoint);
    function LaneColor(AIndex: integer): TColor;
    function LaneX(ALane: integer): integer;
    function ShownLanes: integer;
    function GraphRight: integer;
    function HasFooter: boolean;
    function ContentHeight: integer;
    function TotalHeight: integer;
    function PhysHeight: integer;
    function RowShift: integer;
    function LogicalTop: integer;
    procedure SetLogicalTop(AValue: integer);
    procedure Scrolled;
    procedure ScrollAsync(Data: PtrInt);
    function FooterClickable: boolean;
    function FooterText: string;
    function ChangePending: boolean;
    procedure Load(const ACommits: TGittanGraphCommits; AMore: boolean;
      const AKeep: string);
    function CurrentHash: string;
    procedure ApplyFilter;
    procedure More;
    procedure Arrange;
    procedure Place;
    function RowAt(Y: integer): integer;
    function FooterAt(Y: integer): boolean;
    procedure SetCurrent(AValue: integer);
    procedure SetCloseHot(AValue: boolean);
    procedure SetFooterHot(AValue: boolean);
    procedure SetMarked(const AValue: string);
    procedure SetStatsOn(AValue: boolean);
    procedure SetStatsHot(AValue: boolean);
    function Flat: boolean;
    function OptionAt(X, Y: integer): integer;
    procedure SetOptionHot(AValue: integer);
    procedure SetFirstParent(AValue: boolean);
    procedure SetNoMerges(AValue: boolean);
    procedure SetBranchFilter(const AValue: string);
    procedure SetAuthorPictures(AValue: boolean);
    procedure RequestPictures;
    procedure PicturesDone(Sender: TObject);
    function PictureOf(ARow: integer): TGittanAvatar;
    function BranchFilterCaption: string;
    procedure PaintChip(const ARect: TRect; const ACaption: string; AOn, AHot: boolean);
    procedure SetTip(const AValue: string);
    function TipHeight: integer;
    procedure CountStats;
    function StatsPlot(out ALeft, ARight: integer): boolean;
    function StatsAuthorsTop: integer;
    procedure StatsHover(X, Y: integer);
    procedure StatsClick(X, Y: integer);
    procedure PaintStats(ACanvas: TCanvas);
    procedure Step(ADelta: integer);
    procedure ScrollIntoView;
    procedure PaintRows(ACanvas: TCanvas);
    procedure PaintRow(ACanvas: TCanvas; ARow, ATop: integer);
    function PaintRefs(ACanvas: TCanvas; AIndex, ACenterY: integer): integer;
    procedure PaintPending(ACanvas: TCanvas; ACenterY: integer);
    function LabelText(const ALabel: TGittanRefLabel): string;
    function LabelExtra(const ALabel: TGittanRefLabel): integer;
    function LabelColumn: integer;
    function LabelHint(ARow: integer): string;
    function MarkHint(ARow, AX: integer; out ALeft, ARight: integer): string;
    function CommitTotal: integer;
    function IsPendingRow(ARow: integer): boolean;
    function ShownCommits: TIntegerDynArray;
    function FitText(ACanvas: TCanvas; const AText: string; ARoom: integer): string;
    procedure Pick;
    procedure Dismiss;
    function IsHeadRow(ARow: integer): boolean;
    procedure SetDropRow(AValue: integer);
    function DropRowAt(X, Y: integer): integer;
    function DragMove(Shift: TShiftState; X, Y: integer): boolean;
    procedure Drop(X, Y: integer);
    procedure EndDrag;
    procedure GiveUpDrag;
    procedure DragTimerTick(Sender: TObject);
    function LabelAt(ARow, X: integer; out ALabel: TGittanRefLabel): boolean;
    procedure ClickTimerTick(Sender: TObject);
    procedure KeyInput(var Key: word);
    procedure EditChange(Sender: TObject);
    procedure EditKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    procedure TimerTick(Sender: TObject);
    function GetKeeper: TControl;
    procedure SetKeeper(AValue: TControl);
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure MouseMove(Shift: TShiftState; X, Y: integer); override;
    procedure MouseLeave; override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
      override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    {** Shows ACommits, laid out by LayoutGraph, in the middle of the
      parent, under a header with ABranch and how many commits it is
      ahead of (AAhead) and behind (ABehind) its upstream when it has
      one; AMore says the log was cut, which the last row says. AFilter
      goes into the search field. The focus goes to the field, the
      highlight to AKeep when it is among the commits, else to the
      commit HEAD is on. With AAllAsked the commits are already as many
      as OnMore would give, so a filter does not ask for them again. }
    procedure Popup(const ACommits: TGittanGraphCommits; AMore: boolean;
      const ABranch: string; AAhead, ABehind: integer; AHasUpstream: boolean;
      const AFilter: string = ''; const AKeep: string = ''; AAllAsked: boolean = False);
    {** The hashes of the rows the filter shows, newest first: the order
      the owner steps through after a pick. }
    function ShownHashes: TStringArray;
    {** The search text the rows ShownHashes gives were filtered with,
      which may lag what the field holds while a filter waits. }
    function FilterText: string;
    {** Puts ACommits in the place of the ones shown, the answer to
      OnMore: the filter and the highlighted commit stay. }
    procedure Replace(const ACommits: TGittanGraphCommits; AMore: boolean);
    {** The answer to OnChangeCommits: AHashes are the commits making
      AChanges, or AError says why git could not look (AHashes then
      empty). An answer for changes the filter no longer asks for is
      dropped. }
    procedure SetChangeCommits(const AChanges: TStringArray; AHashes: TStrings;
      const AError: string);
    {** Hides the panel without a pick. }
    procedure Close;
    {** Keeps the panel in the middle of the parent after it resized. }
    procedure Recenter;
    {** The colors: the background, the text, the dim text, the
      highlighted row, the border and the dividers, the accent (the
      current branch, the commits not pushed), the tags, and the
      shield of a verified and of a bad signature. }
    procedure SetColors(ABack, AText, ADim, AHover, ALine, AAccent, ATag, AOk,
      AError: TColor);
    {** The uncommitted changes, for a row on top that a click on raises
      OnPickChanges from: AFiles of them (none, no row), AIncluded going
      into the commit, -1 when that is not chosen. Set before Popup or
      Replace. }
    procedure SetPending(AFiles, AIncluded: integer);
    property OnPickChanges: TNotifyEvent read FOnPickChanges write FOnPickChanges;
    {** The stashes, newest first, each a row right above the commit it
      was made on (its first parent; see AddStashes) while that commit is
      loaded and no filter is typed. A pick of one raises OnPickStash
      with the stash's commit, and its menu is the owner's through
      OnContext (the commit's Stash set). Set before Popup or Replace. }
    procedure SetStashes(const AStashes: TGittanGraphCommits);
    property OnPickStash: TGittanGraphPickEvent read FOnPickStash write FOnPickStash;
    {** The ids of the commits loaded, in their order. }
    function CommitHashes: TStringArray;
    {** What the owner found of the commits' signatures, those of
      ACommits from AFrom up to ACount (all with -1); a commit not
      loaded is passed over. The rows are painted again. }
    procedure SetSignatures(const ACommits: TGittanSignedCommits; ACount: integer = -1;
      AFrom: integer = 0);
    {** The colors the lanes take in turn. }
    procedure SetLaneColors(const AColors: array of TColor);
    {** The id of the commit marked for a comparison, '' for none. }
    property Marked: string read FMarked write SetMarked;
    {** The toggles of the header, as the owner read the log: only the
      first parent of each merge followed, and the merges left out (the
      rows are then a flat list, since their parents may be missing).
      Set before Popup; a click raises OnReload, and the owner answers
      with Replace. }
    property FirstParent: boolean read FFirstParent write SetFirstParent;
    property NoMerges: boolean read FNoMerges write SetNoMerges;
    {** Whether the authors' pictures are fetched and drawn. }
    property AuthorPictures: boolean read FAuthorPictures write SetAuthorPictures;
    {** The repository's remotes, set before Load, so origin/main and
      main share a label (GroupGraphRefs). }
    property RemoteNames: TStringArray read FRemoteNames write FRemoteNames;
    {** What the owner leaves out of the log, for the chip; '' for none. }
    property BranchFilter: string read FBranchFilter write SetBranchFilter;
    {** A click on the chip: the owner shows every branch again. }
    property OnBranchFilterClear: TNotifyEvent read FOnBranchFilterClear
      write FOnBranchFilterClear;
    property OnReload: TNotifyEvent read FOnReload write FOnReload;
    property OnPick: TGittanGraphPickEvent read FOnPick write FOnPick;
    {** A double click on the label of a local or remote branch: the
      panel is closed first, as for a pick. A single click there picks
      the row once a double click's time has gone by. }
    property OnRefOpen: TGittanGraphRefEvent read FOnRefOpen write FOnRefOpen;
    {** A right click on a commit, or the Menu key on the highlighted one:
      the panel stays open under the menu the handler shows at
      AScreenPos. }
    property OnContext: TGittanGraphContextEvent read FOnContext write FOnContext;
    {** A commit was dragged onto the one HEAD is on: the panel stays
      open under the menu the handler shows at AScreenPos. }
    property OnDrop: TGittanGraphDropEvent read FOnDrop write FOnDrop;
    {** A line at the bottom of the panel, as how to drag a commit onto
      the branch; '' for none. }
    property Tip: string read FTip write SetTip;
    {** The tip's Don't Show Again link was clicked; the owner sets Tip
      to '' (and keeps it so). }
    property OnTipDismiss: TNotifyEvent read FOnTipDismiss write FOnTipDismiss;
    {** The whole log is wanted: the handler answers with Replace. Asked
      once per Popup. }
    property OnMore: TNotifyEvent read FOnMore write FOnMore;
    {** The commits that touched a path of the filter are wanted. }
    property OnPathCommits: TGittanGraphPathEvent read FOnPathCommits write FOnPathCommits;
    {** The commits making the changes of the filter are wanted: the
      handler starts the search (dropping one still running) and
      answers with SetChangeCommits. }
    property OnChangeCommits: TGittanGraphChangeEvent
      read FOnChangeCommits write FOnChangeCommits;
    {** The panel went away, however it was closed. }
    property OnClose: TNotifyEvent read FOnClose write FOnClose;
    {** A control whose clicks leave the panel open, as its own do, so
      that a row of it can close the panel on the click's release
      instead of the press closing it and the release opening it again. }
    property Keeper: TControl read GetKeeper write SetKeeper;
  end;

implementation

uses
  Math, DateUtils, LazUTF8, LazFileUtils, LCLIntf, gittan.reviews, gittan.statusbar,
  gittan.repoinfo, gittan.theme, gittan.signmark, gittan.smooth,
  gittan.refmark;

resourcestring
  rsGraphTitle = 'Commit Graph';
  rsGraphNotPushed = '%d not pushed';
  rsGraphNotPulled = '%d not pulled';
  rsGraphInSync = 'up to date with upstream';
  rsGraphMore = 'Showing the newest %d commits';
  rsGraphLoadAll = 'Load all';
  rsGraphMatches = '%d of %d commits match';
  rsGraphMatchesCut = '%d of the newest %d commits match';
  rsGraphEmpty = 'No commits yet';
  rsGraphNoMatch = 'No commits match';
  rsGraphFilterHint = 'Search (author: since: until: path: change:)';
  rsGraphSearchingChanges = 'Searching the history for the change...';
  rsGraphChangeFailed = 'git could not search: %s';
  rsGraphStats = 'Statistics';
  rsGraphFirstParent = 'First Parent';
  rsGraphNoMerges = 'No Merges';
  rsGraphUncommitted = 'Uncommitted changes';
  rsGraphOneFile = '1 file';
  rsGraphFiles = '%d files';
  rsGraphIncluded = '%d included';
  rsGraphLeftOut = '%d left out';
  rsGraphTipDismiss = 'Don''t Show Again';
  rsGraphHintUnpushed = 'Not pushed to the upstream yet';
  rsGraphHintUnpulled = 'On the upstream, not pulled yet';
  rsGraphHintMarked = 'Marked for a comparison';
  rsStatsSummary = '%s commits by %s authors';
  rsStatsSummaryOne = '%s commits by one author';
  rsStatsCut = 'the newest %d';
  rsStatsMatching = 'those the search keeps';
  rsStatsWeek = 'Week of %s: %s commits';
  rsStatsAll = 'All authors';
  rsStatsMostWeek = 'at most %s a week';
  rsStatsNoTime = 'No commit has a time';

const
  { Room around the panel within the form, and its widest. }
  Margin = 40;
  MaxPanelWidth = 1200;
  HeaderHeight = 48;
  Pad = 16;
  Gap = 10;
  RowHeight = 28;
  ShieldSize = 11;
  LaneWidth = 16;
  LineWidth = 2;
  { How wide a line turns into another lane. }
  BendRadius = 10;
  { The most lanes drawn; a commit further right sits at the last. }
  MaxLanes = 12;
  DotRadius = 4;
  HeadRadius = 7;
  ChipPadX = 6;
  ChipGap = 5;
  ChipMaxChars = 28;
  MarkSize = 12;
  MarkGap = 3;
  { The labels' column at its widest, and at most this part of the rows. }
  MaxLabelWidth = 240;
  LabelPart = 4;
  DiscSize = 18;
  DashLength = 3;
  CloseSize = 24;
  EditWidth = 300;
  { Room at the right for the scroll bar, which overlays on macOS. }
  ScrollRoom = 8;
  Border = 1;
  { The tallest the rows control gets (the LCL sends a size in 16 bits,
    so a control over 32767 px fails); more rows than that are reached
    through RowShift. }
  MaxRowsHeight = 32000;
  { How long typing may pause before the filter is applied. }
  FilterDelay = 200;
  { How far the mouse goes with the button down before a drag starts,
    and how often a drag near the top or bottom scrolls the box. }
  DragThreshold = 5;
  DragScrollInterval = 40;
  { The statistics: the height of the weeks' bars, the column of the
    names and counts left of the weeks, the narrowest a week is drawn,
    and how many authors of a week the line above the bars names. }
  ChartHeight = 140;
  StatsLabelWidth = 260;
  MinWeekWidth = 3;
  WeekAuthors = 3;
  DateFormat = 'yyyy-mm-dd';

{ TGittanGraphBox }

procedure TGittanGraphBox.WMVScroll(var Message: TLMVScroll);
begin
  inherited WMVScroll(Message);
  if FGraph <> nil then
    FGraph.Scrolled;
end;

{ TGittanGraphRows }

procedure TGittanGraphRows.Paint;
begin
  FGraph.PaintRows(Canvas);
end;

procedure TGittanGraphRows.MouseDown(Button: TMouseButton; Shift: TShiftState;
  X, Y: integer);
var
  Ref: TGittanRefLabel;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button = mbLeft then
    FGraph.FDragGivenUp := False;
  { The second click on a branch's label: the ref is opened, not the
    commit picked. }
  if (Button = mbLeft) and (ssDouble in Shift) and FGraph.FClickTimer.Enabled then
  begin
    FGraph.FClickTimer.Enabled := False;
    FGraph.FSwallowUp := True;
    if (FGraph.RowAt(Y) = FGraph.FClickRow) and
      FGraph.LabelAt(FGraph.FClickRow, X, Ref) and (Ref.Name = FGraph.FClickRef.Name) and
      (Ref.Kind = FGraph.FClickRef.Kind) then
    begin
      FGraph.Dismiss;
      if Assigned(FGraph.FOnRefOpen) then
        FGraph.FOnRefOpen(FGraph, Ref);
    end
    else
      FGraph.Pick;
    Exit;
  end;
  if (Button = mbLeft) and not FGraph.FStatsOn then
  begin
    FGraph.FPressRow := FGraph.RowAt(Y);
    { The uncommitted changes and a stash cannot be merged. }
    if FGraph.IsPendingRow(FGraph.FPressRow) or ((FGraph.FPressRow >= 0) and
      FGraph.FCommits[FGraph.FShown[FGraph.FPressRow]].Stash) then
      FGraph.FPressRow := -1;
    FGraph.FPressPoint := Point(X, Y);
  end;
end;

{ The mouse over empty space under the rows keeps the row the keys
  chose, which Enter and the Menu key act on. }
procedure TGittanGraphRows.MouseMove(Shift: TShiftState; X, Y: integer);
var
  Row: integer;
begin
  inherited MouseMove(Shift, X, Y);
  if FGraph.FStatsOn then
  begin
    FGraph.StatsHover(X, Y);
    Exit;
  end;
  if FGraph.DragMove(Shift, X, Y) then
    Exit;
  Row := FGraph.RowAt(Y);
  if Row >= 0 then
    FGraph.SetCurrent(Row);
  if (X < FGraph.LabelColumn) and (Row >= 0) then
    Hint := FGraph.LabelHint(Row)
  else
    Hint := '';
  FGraph.SetFooterHot(FGraph.FooterAt(Y) and FGraph.FooterClickable);
end;

procedure TGittanGraphRows.MouseUp(Button: TMouseButton; Shift: TShiftState;
  X, Y: integer);
var
  Row: integer;
  Ref: TGittanRefLabel;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if (Button = mbLeft) and FGraph.FSwallowUp then
  begin
    FGraph.FSwallowUp := False;
    FGraph.EndDrag;
    Exit;
  end;
  if FGraph.FStatsOn then
  begin
    if Button = mbLeft then
      FGraph.StatsClick(X, Y);
    Exit;
  end;
  if (Button = mbLeft) and FGraph.FDragging then
  begin
    FGraph.Drop(X, Y);
    Exit;
  end;
  if (Button = mbLeft) and FGraph.FDragGivenUp then
  begin
    FGraph.FDragGivenUp := False;
    Exit;
  end;
  if Button = mbLeft then
    FGraph.EndDrag;
  Row := FGraph.RowAt(Y);
  if (Button = mbLeft) and (Row >= 0) and Assigned(FGraph.FOnRefOpen) and
    FGraph.LabelAt(Row, X, Ref) and (Ref.Kind in [grBranch, grRemote]) then
  begin
    FGraph.SetCurrent(Row);
    FGraph.FClickRow := Row;
    FGraph.FClickHash := FGraph.FCommits[FGraph.FShown[Row]].Hash;
    FGraph.FClickRef := Ref;
    FGraph.FClickTimer.Enabled := False;
    FGraph.FClickTimer.Enabled := True;
  end
  else if (Button = mbLeft) and (Row >= 0) then
  begin
    FGraph.SetCurrent(Row);
    FGraph.Pick;
  end
  else if (Button = mbLeft) and FGraph.FooterAt(Y) and FGraph.FooterClickable then
    FGraph.More
  else if (Button = mbRight) and (Row >= 0) then
  begin
    FGraph.SetCurrent(Row);
    FGraph.Context(ClientToScreen(Point(X, Y)));
  end;
end;

procedure TGittanGraphRows.MouseLeave;
begin
  inherited MouseLeave;
  FGraph.SetFooterHot(False);
  if FGraph.FStatsOn then
    FGraph.StatsHover(-1, -1);
  if not FGraph.FDragging then
    Cursor := crDefault;
end;

procedure TGittanGraphRows.KeyDown(var Key: word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  FGraph.KeyInput(Key);
end;

{ Every ref of a row's labels, which may be cut short or left to the
  count after them; past the labels, what the mark under the mouse
  means (MarkHint). A new hint for every row and mark. }
procedure TGittanGraphRows.DoOnShowHint(HintInfo: PHintInfo);
var
  Row, L, R: integer;
begin
  inherited DoOnShowHint(HintInfo);
  Row := FGraph.RowAt(HintInfo^.CursorPos.Y);
  HintInfo^.HintStr := '';
  if (Row < 0) or FGraph.FStatsOn then
    Exit;
  if HintInfo^.CursorPos.X < FGraph.LabelColumn then
  begin
    HintInfo^.HintStr := FGraph.LabelHint(Row);
    HintInfo^.CursorRect := Rect(0, Row * Px(RowHeight) - FGraph.RowShift,
      FGraph.LabelColumn, (Row + 1) * Px(RowHeight) - FGraph.RowShift);
    Exit;
  end;
  HintInfo^.HintStr := FGraph.MarkHint(Row, HintInfo^.CursorPos.X, L, R);
  HintInfo^.CursorRect := Rect(L, Row * Px(RowHeight) - FGraph.RowShift, R,
    (Row + 1) * Px(RowHeight) - FGraph.RowShift);
end;

{ TGittanCommitGraph }

constructor TGittanCommitGraph.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FHook := TGittanPopupHook.Create(Self, @Close, True);
  FSignIndex := TStringList.Create;
  FSignIndex.Sorted := True;
  FSignIndex.CaseSensitive := True;
  FSignIndex.Duplicates := dupIgnore;
  FPictures := TStringList.Create;
  FPictures.Sorted := True;
  FPictures.CaseSensitive := True;
  FPictures.OwnsObjects := True;
  FPicturesMissed := TStringList.Create;
  FPicturesMissed.Sorted := True;
  FPicturesMissed.CaseSensitive := True;
  FPicturesMissed.Duplicates := dupIgnore;
  FPictureZombies := TGittanJobReaper.Create;
  ControlStyle := ControlStyle + [csOpaque];
  Visible := False;
  FCurrent := -1;
  FPressRow := -1;
  FDropRow := -1;
  FStatsWeek := -1;
  FStatsAuthor := -1;
  FOptionHot := -1;
  FPathHashes := TStringList.Create;
  FPathHashes.Sorted := True;
  FPathHashes.Duplicates := dupIgnore;
  FPathHashes.CaseSensitive := True;
  FChangeHashes := TStringList.Create;
  FChangeHashes.Sorted := True;
  FChangeHashes.Duplicates := dupIgnore;
  FChangeHashes.CaseSensitive := True;
  FBox := TGittanGraphBox.Create(Self);
  FBox.FGraph := Self;
  FBox.Parent := Self;
  FBox.BorderStyle := bsNone;
  FBox.HorzScrollBar.Visible := False;
  FRows := TGittanGraphRows.Create(Self);
  FRows.FGraph := Self;
  FRows.Parent := FBox;
  FRows.Align := alTop;
  FRows.ControlStyle := FRows.ControlStyle + [csOpaque];
  FRows.TabStop := True;
  FRows.ShowHint := True;
  FLabelWidth := -1;
  FEdit := TEdit.Create(Self);
  FEdit.Parent := Self;
  FEdit.TextHint := rsGraphFilterHint;
  FEdit.OnChange := @EditChange;
  FEdit.OnKeyDown := @EditKeyDown;
  FTimer := TTimer.Create(Self);
  FTimer.Enabled := False;
  FTimer.Interval := FilterDelay;
  FTimer.OnTimer := @TimerTick;
  FDragTimer := TTimer.Create(Self);
  FDragTimer.Enabled := False;
  FDragTimer.Interval := DragScrollInterval;
  FDragTimer.OnTimer := @DragTimerTick;
  FClickTimer := TTimer.Create(Self);
  FClickTimer.Enabled := False;
  FClickTimer.Interval := Max(200, Min(800, integer(GetDoubleClickTime)));
  FClickTimer.OnTimer := @ClickTimerTick;
  FClickRow := -1;
  SetColors(clWindow, clWindowText, clGrayText, clBtnFace, clBtnShadow,
    clHighlight, clMaroon, clGreen, clRed);
  SetLaneColors([clHighlight]);
end;

destructor TGittanCommitGraph.Destroy;
begin
  if FPictureJob <> nil then
  begin
    FPictureJob.Stop;
    FPictureZombies.Add(FPictureJob);
    FPictureJob := nil;
  end;
  FPictureZombies.Free;
  FPictures.Free;
  FPicturesMissed.Free;
  Application.RemoveAsyncCalls(Self);
  FHook.Hook(False);
  FPathHashes.Free;
  FChangeHashes.Free;
  FSignIndex.Free;
  inherited Destroy;
end;

procedure TGittanCommitGraph.SetColors(ABack, AText, ADim, AHover, ALine,
  AAccent, ATag, AOk, AError: TColor);
begin
  FBack := ABack;
  FText := AText;
  FDim := ADim;
  FHover := AHover;
  FLine := ALine;
  FAccent := AAccent;
  FTag := ATag;
  FOk := AOk;
  FErrorColor := AError;
  Color := ABack;
  FBox.Color := ABack;
  FRows.Color := ABack;
  Invalidate;
  FRows.Invalidate;
end;

procedure TGittanCommitGraph.SetLaneColors(const AColors: array of TColor);
var
  i: integer;
begin
  SetLength(FLaneColors, Length(AColors));
  for i := 0 to High(AColors) do
    FLaneColors[i] := AColors[i];
  FRows.Invalidate;
end;

procedure TGittanCommitGraph.SetMarked(const AValue: string);
begin
  if FMarked = AValue then
    Exit;
  FMarked := AValue;
  FRows.Invalidate;
end;

function TGittanCommitGraph.LaneColor(AIndex: integer): TColor;
begin
  if Length(FLaneColors) = 0 then
    Exit(FAccent);
  Result := FLaneColors[AIndex mod Length(FLaneColors)];
end;

function TGittanCommitGraph.LaneX(ALane: integer): integer;
begin
  Result := LabelColumn + Px(Pad) + Min(ALane, MaxLanes - 1) * Px(LaneWidth) + Px(LaneWidth) div 2;
end;

{ The rows are a flat list, a dot each and no lines: while a filter
  picks commits out of the history, and without the merges, whose
  children then name parents the list lacks. }
function TGittanCommitGraph.Flat: boolean;
begin
  Result := FFiltered or FNoMerges;
end;

{ The lanes drawn: one while the list is flat. }
function TGittanCommitGraph.ShownLanes: integer;
begin
  if Flat then
    Result := 1
  else
    Result := FLanes;
end;

{ Where the text starts, right of the widest row's lanes. }
function TGittanCommitGraph.GraphRight: integer;
begin
  Result := LabelColumn + Px(Pad) + Max(1, Min(ShownLanes, MaxLanes)) * Px(LaneWidth) + Px(Gap);
end;

{ A last row for the cut of the log or the count of the matches. }
function TGittanCommitGraph.HasFooter: boolean;
begin
  Result := (Length(FShown) > 0) and (FMore or FFiltered);
end;

{ The height of every row and the footer, or of the statistics. }
function TGittanCommitGraph.ContentHeight: integer;
begin
  if FStatsOn and (Length(FShown) > 0) then
    Result := StatsAuthorsTop + Length(FStats.Authors) * Px(RowHeight) + Px(Pad) div 2
  else
    Result := Max(1, Length(FShown) + Ord(HasFooter)) * Px(RowHeight);
end;

{ What the rows control gets of the content: all of it unless it is
  taller than a control may be. }
function TGittanCommitGraph.TotalHeight: integer;
begin
  Result := ContentHeight;
end;

function TGittanCommitGraph.PhysHeight: integer;
begin
  Result := Min(TotalHeight, MaxRowsHeight);
end;

{ How far the rows are above where the box has scrolled to: 0 while the
  rows control holds them all, else the scroll position mapped from the
  control's height onto the height of every row, less the position. }
function TGittanCommitGraph.RowShift: integer;
var
  Page, Pos, Total, Phys: integer;
begin
  Result := 0;
  Total := TotalHeight;
  Phys := PhysHeight;
  Page := FBox.ClientHeight;
  if (Total <= Phys) or (Phys <= Page) then
    Exit;
  Pos := FBox.VertScrollBar.Position;
  Result := int64(Pos) * (Total - Page) div (Phys - Page) - Pos;
end;

{ The row pixel at the top of the box. }
function TGittanCommitGraph.LogicalTop: integer;
begin
  Result := FBox.VertScrollBar.Position + RowShift;
end;

procedure TGittanCommitGraph.SetLogicalTop(AValue: integer);
var
  Page, Total, Phys: integer;
begin
  Total := TotalHeight;
  Phys := PhysHeight;
  Page := FBox.ClientHeight;
  AValue := Max(0, AValue);
  if (Total <= Phys) or (Phys <= Page) then
    FBox.VertScrollBar.Position := AValue
  else
    FBox.VertScrollBar.Position := int64(AValue) * (Phys - Page) div (Total - Page);
  FRows.Invalidate;
end;

procedure TGittanCommitGraph.Scrolled;
begin
  if TotalHeight > PhysHeight then
    FRows.Invalidate;
end;

{ The box takes a new height of the rows control in its own time, so a
  position set at once is clamped to the old range: it is set again
  from the message loop. }
procedure TGittanCommitGraph.ScrollAsync(Data: PtrInt);
begin
  if Visible then
    ScrollIntoView;
end;

function TGittanCommitGraph.FooterClickable: boolean;
begin
  Result := HasFooter and FMore and not FFiltered and not FAskedMore and Assigned(FOnMore);
end;

function TGittanCommitGraph.FooterText: string;
begin
  if FFiltered then
  begin
    if FMore then
      Result := Format(rsGraphMatchesCut, [Length(FShown), CommitTotal])
    else
      Result := Format(rsGraphMatches, [Length(FShown), CommitTotal]);
  end
  else
  begin
    Result := Format(rsGraphMore, [CommitTotal]);
    if FooterClickable then
      Result := Result + ' · ' + rsGraphLoadAll;
  end;
end;

{ AText with its accented letters composed, as the history view does:
  macOS gives git a user name in decomposed form, which is not what is
  typed into the field. }
function Composed(const AText: string): string;
begin
  {$IFDEF DARWIN}
  Result := GetDarwinNormalizedFilename(AText, 2);
  {$ELSE}
  Result := AText;
  {$ENDIF}
end;

{ Takes ACommits with what every row needs; every commit is shown, the
  highlight on the one with the id AKeep, else on the one HEAD is on,
  else on the first. }
procedure TGittanCommitGraph.Load(const ACommits: TGittanGraphCommits;
  AMore: boolean; const AKeep: string);
var
  i, r: integer;
begin
  { A copy: the rows for the stashes and the changes lay the commits out
    anew. Not in the flat list of No Merges, which draws no lines. }
  FCommits := Copy(ACommits);
  FStashCount := 0;
  if not FNoMerges then
    FStashCount := AddStashes(FCommits, FStashRows);
  FPending := (FPendingFiles > 0) and not FNoMerges and AddUncommitted(FCommits);
  FPendingEnd := -1;
  if FPending then
    FPendingEnd := UncommittedEnd(FCommits);
  FLanes := GraphWidth(FCommits);
  FLabelWidth := -1;
  SetLength(FLabels, Length(FCommits));
  FLabelSpans := nil;
  SetLength(FLabelSpans, Length(FCommits));
  SetLength(FInitials, Length(FCommits));
  SetLength(FEmailKeys, Length(FCommits));
  SetLength(FAuthorHues, Length(FCommits));
  FMore := AMore;
  SetLength(FMetaFull, Length(FCommits));
  SetLength(FMetaAge, Length(FCommits));
  SetLength(FSubjects, Length(FCommits));
  SetLength(FSubjectRoom, Length(FCommits));
  SetLength(FSearch, Length(FCommits));
  SetLength(FAuthorKeys, Length(FCommits));
  SetLength(FShown, Length(FCommits));
  FSigns := nil;
  SetLength(FSigns, Length(FCommits));
  FSignIndex.Clear;
  FAnySigned := False;
  FIdChars := 7;
  for r := 0 to High(FCommits) do
  begin
    FSignIndex.AddObject(FCommits[r].Hash, TObject(PtrInt(r)));
    FIdChars := Max(FIdChars, Length(FCommits[r].Short));
    FMetaAge[r] := '';
    if FCommits[r].Date > 0 then
      FMetaAge[r] := ReviewAge(FCommits[r].Date, LocalTimeToUniversal(Now));
    FMetaFull[r] := FCommits[r].Author;
    if (FMetaFull[r] <> '') and (FMetaAge[r] <> '') then
      FMetaFull[r] := FMetaFull[r] + ' · ';
    FMetaFull[r] := FMetaFull[r] + FMetaAge[r];
    FSubjectRoom[r] := -1;
    { As the statistics count authors (NameKey): case, accents and the
      two forms of an ö alike, on every system. }
    FAuthorKeys[r] := NameKey(FCommits[r].Author);
    FLabels[r] := GroupGraphRefs(FCommits[r].Refs, FRemoteNames);
    FInitials[r] := Initials(FCommits[r].Author);
    FEmailKeys[r] := LowerCase(Trim(FCommits[r].AuthorEmail));
    FAuthorHues[r] := 0;
    for i := 1 to Length(FAuthorKeys[r]) do
      FAuthorHues[r] := (FAuthorHues[r] * 31 + Ord(FAuthorKeys[r][i])) and $FFFF;
    FSearch[r] := UTF8LowerCase(Composed(FCommits[r].Subject + #10 + FCommits[r].Body + #10 +
      FCommits[r].Note + #10 + FCommits[r].Author)) + #10 + FCommits[r].Hash;
    FShown[r] := r;
  end;
  FCurrent := -1;
  for r := 0 to High(FCommits) do
    if (AKeep <> '') and (FCommits[r].Hash = AKeep) then
      FCurrent := r;
  for r := 0 to High(FCommits) do
  begin
    if FCurrent >= 0 then
      Break;
    for i := 0 to High(FCommits[r].Refs) do
      if FCommits[r].Refs[i].Kind = grHead then
        FCurrent := r;
  end;
  if (FCurrent < 0) and (Length(FCommits) > 0) then
    FCurrent := 0;
  FPicturesMissed.Clear;
  RequestPictures;
end;

procedure TGittanCommitGraph.SetAuthorPictures(AValue: boolean);
begin
  if FAuthorPictures = AValue then
    Exit;
  FAuthorPictures := AValue;
  if FAuthorPictures then
    RequestPictures
  else if FPictureJob <> nil then
  begin
    { No more asked once it is off; turned on again, what this job did
      not get is asked for anew. }
    FPictureJob.Stop;
    FPictureZombies.Add(FPictureJob);
    FPictureJob := nil;
  end;
  if FRows <> nil then
    FRows.Invalidate;
end;

{ The authors not asked for yet, from the top row down, a batch at a
  time: the rows on screen get theirs first, and each batch is drawn
  when it comes. One job at a time; PicturesDone asks for the next. }
procedure TGittanCommitGraph.RequestPictures;
const
  Batch = 16;
var
  Wanted: TStringList;
  r: integer;
begin
  FPictureZombies.FreeFinished(False);
  if not FAuthorPictures or (FPictureJob <> nil) then
    Exit;
  Wanted := TStringList.Create;
  try
    Wanted.Sorted := True;
    Wanted.Duplicates := dupIgnore;
    for r := 0 to High(FCommits) do
    begin
      if Wanted.Count >= Batch then
        Break;
      if (FEmailKeys[r] <> '') and not FCommits[r].Stash and
        (FPictures.IndexOf(FEmailKeys[r]) < 0) and (FPicturesMissed.IndexOf(FEmailKeys[r]) < 0) then
        Wanted.Add(FEmailKeys[r]);
    end;
    if Wanted.Count = 0 then
      Exit;
    FPictureJob := TGittanAuthorPictureJob.Create(Wanted.ToStringArray);
  finally
    Wanted.Free;
  end;
  FPictureJob.OnDone := @PicturesDone;
  FPictureJob.Start;
end;

procedure TGittanCommitGraph.PicturesDone(Sender: TObject);
var
  Job: TGittanAuthorPictureJob;
  Avatar: TGittanAvatar;
  i: integer;
begin
  Job := Sender as TGittanAuthorPictureJob;
  if Job <> FPictureJob then
    Exit;
  FPictureJob := nil;
  FPictureZombies.Add(Job);
  for i := 0 to High(Job.Emails) do
    if not Job.Answered[i] then
      FPicturesMissed.Add(Job.Emails[i])
    else if FPictures.IndexOf(Job.Emails[i]) < 0 then
    begin
      Avatar := TGittanAvatar.Create;
      Avatar.SetData(Job.Pictures[i]);
      FPictures.AddObject(Job.Emails[i], Avatar);
    end;
  FRows.Invalidate;
  RequestPictures;
end;

function TGittanCommitGraph.PictureOf(ARow: integer): TGittanAvatar;
var
  i: integer;
begin
  Result := nil;
  if not FAuthorPictures or (ARow < 0) or (ARow > High(FEmailKeys)) then
    Exit;
  i := FPictures.IndexOf(FEmailKeys[ARow]);
  if i >= 0 then
    Result := TGittanAvatar(FPictures.Objects[i]);
  if (Result <> nil) and not Result.HasImage then
    Result := nil;
end;

function TGittanCommitGraph.CurrentHash: string;
begin
  Result := '';
  if (FCurrent >= 0) and (FCurrent <= High(FShown)) then
    Result := FCommits[FShown[FCurrent]].Hash;
end;

function TGittanCommitGraph.ShownHashes: TStringArray;
var
  Rows: TIntegerDynArray;
  i: integer;
begin
  Result := nil;
  Rows := ShownCommits;
  SetLength(Result, Length(Rows));
  for i := 0 to High(Rows) do
    Result[i] := FCommits[Rows[i]].Hash;
end;

procedure TGittanCommitGraph.SetPending(AFiles, AIncluded: integer);
begin
  FPendingFiles := AFiles;
  FPendingIncluded := AIncluded;
end;

procedure TGittanCommitGraph.SetStashes(const AStashes: TGittanGraphCommits);
begin
  FStashRows := Copy(AStashes);
end;

{ How many commits are loaded, without the rows for the changes and the
  stashes. }
function TGittanCommitGraph.CommitTotal: integer;
begin
  Result := Length(FCommits) - Ord(FPending) - FStashCount;
end;

function TGittanCommitGraph.IsPendingRow(ARow: integer): boolean;
begin
  Result := FPending and (ARow >= 0) and (ARow <= High(FShown)) and (FShown[ARow] = 0);
end;

{ FShown without the rows for the changes and the stashes. }
function TGittanCommitGraph.ShownCommits: TIntegerDynArray;
var
  i, n: integer;
begin
  Result := nil;
  SetLength(Result, Length(FShown));
  n := 0;
  for i := 0 to High(FShown) do
    if not IsPendingRow(i) and not FCommits[FShown[i]].Stash then
    begin
      Result[n] := FShown[i];
      Inc(n);
    end;
  SetLength(Result, n);
end;

function TGittanCommitGraph.FilterText: string;
begin
  Result := FAppliedText;
end;

procedure TGittanCommitGraph.Popup(const ACommits: TGittanGraphCommits;
  AMore: boolean; const ABranch: string; AAhead, ABehind: integer;
  AHasUpstream: boolean; const AFilter: string; const AKeep: string; AAllAsked: boolean);
begin
  if Parent = nil then
    Exit;
  Dismiss;
  { The release of a double click whose first press hid the graph never
    came. }
  FSwallowUp := False;
  FBranch := ABranch;
  FAhead := AAhead;
  FBehind := ABehind;
  FHasUpstream := AHasUpstream;
  FCloseHot := False;
  FFooterHot := False;
  FAskedMore := AAllAsked;
  FStatsOn := False;
  FStatsHot := False;
  FPathKey := '';
  FPathHashes.Clear;
  FChangeKey := '';
  FChangeDone := '';
  FChangeError := '';
  FChangeKeep := '';
  FChangeHashes.Clear;
  Load(ACommits, AMore, AKeep);
  FEdit.Text := AFilter;
  ApplyFilter;
  Place;
  FHook.SaveFocus;
  Visible := True;
  BringToFront;
  FBox.VertScrollBar.Position := 0;
  ScrollIntoView;
  if FEdit.CanFocus then
    FEdit.SetFocus
  else if FRows.CanFocus then
    FRows.SetFocus;
  FHook.Hook(True);
end;

function TGittanCommitGraph.CommitHashes: TStringArray;
var
  r, n: integer;
begin
  Result := nil;
  SetLength(Result, CommitTotal);
  n := 0;
  for r := Ord(FPending) to High(FCommits) do
    if not FCommits[r].Stash and (n <= High(Result)) then
    begin
      Result[n] := FCommits[r].Hash;
      Inc(n);
    end;
end;

procedure TGittanCommitGraph.SetSignatures(const ACommits: TGittanSignedCommits; ACount: integer;
  AFrom: integer);
var
  i, k: integer;
begin
  if (ACount < 0) or (ACount > Length(ACommits)) then
    ACount := Length(ACommits);
  for i := Max(0, AFrom) to ACount - 1 do
    if FSignIndex.Find(ACommits[i].Hash, k) then
    begin
      FSigns[PtrInt(FSignIndex.Objects[k])] := ACommits[i].Signature;
      if ACommits[i].Signature.State <> ssNone then
        FAnySigned := True;
    end;
  FRows.Invalidate;
end;

procedure TGittanCommitGraph.Replace(const ACommits: TGittanGraphCommits; AMore: boolean);
begin
  { The rows a press or a drag was on move. }
  GiveUpDrag;
  Load(ACommits, AMore, CurrentHash);
  ApplyFilter;
  Place;
  Application.QueueAsyncCall(@ScrollAsync, 0);
end;

{ The changes of a filter as one string, '' for none. }
function ChangeKeyOf(const AChanges: TStringArray): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(AChanges) do
    Result := Result + AChanges[i] + #1;
end;

procedure TGittanCommitGraph.SetChangeCommits(const AChanges: TStringArray;
  AHashes: TStrings; const AError: string);
var
  Key: string;
begin
  Key := ChangeKeyOf(AChanges);
  if (Key = '') or (Key <> FChangeKey) then
    Exit;
  FChangeHashes.Clear;
  if AHashes <> nil then
    FChangeHashes.AddStrings(AHashes);
  FChangeDone := Key;
  FChangeError := AError;
  if Visible then
    ApplyFilter;
end;

{ Whether the changes the filter asks for are still being looked for. }
function TGittanCommitGraph.ChangePending: boolean;
begin
  Result := (FChangeKey <> '') and (FChangeKey <> FChangeDone);
end;

{ Reads the field and keeps the rows that match. Lower case and composed
  on both sides, so neither the case nor how an ö is written matters
  (the Repository page gives an author's name as git has it). The commits of a path come from
  the owner, asked again only when the paths change; those of a change
  come later (SetChangeCommits), and until then no commit is shown.
  When the log shown
  was cut, the owner is asked for all of it first (once), and answers
  with Replace, which comes back here. The highlight stays on the same
  commit when it is still shown. }
procedure TGittanCommitGraph.ApplyFilter;
var
  Current, Key: string;
  i, n: integer;
  Hashes: TStringList;
begin
  FTimer.Enabled := False;
  FFilter := ParseGraphFilter(FEdit.Text);
  for i := 0 to High(FFilter.Words) do
    FFilter.Words[i] := UTF8LowerCase(Composed(FFilter.Words[i]));
  for i := 0 to High(FFilter.Authors) do
    if Copy(FFilter.Authors[i], 1, 1) = '=' then
      FFilter.Authors[i] := '=' + NameKey(Copy(FFilter.Authors[i], 2, MaxInt))
    else
      FFilter.Authors[i] := NameKey(FFilter.Authors[i]);
  FFiltered := not GraphFilterEmpty(FFilter);
  if FFiltered and FMore and not FAskedMore and Assigned(FOnMore) then
  begin
    More;
    Exit;
  end;
  FAppliedText := FEdit.Text;
  Key := '';
  for i := 0 to High(FFilter.Paths) do
    Key := Key + FFilter.Paths[i] + #1;
  if Key <> FPathKey then
  begin
    FPathHashes.Clear;
    if Assigned(FOnPathCommits) then
    begin
      Hashes := TStringList.Create;
      Screen.Cursor := crHourGlass;
      try
        for i := 0 to High(FFilter.Paths) do
        begin
          Hashes.Clear;
          FOnPathCommits(Self, FFilter.Paths[i], Hashes);
          FPathHashes.AddStrings(Hashes);
        end;
      finally
        Screen.Cursor := crDefault;
        Hashes.Free;
      end;
    end;
    FPathKey := Key;
  end;
  Key := '';
  if Assigned(FOnChangeCommits) then
    Key := ChangeKeyOf(FFilter.Changes);
  if Key <> FChangeKey then
  begin
    FChangeKey := Key;
    { None to search for (the filter cleared, or back to the one done)
      stops a search still running. }
    if ChangePending then
      FOnChangeCommits(Self, FFilter.Changes)
    else if Assigned(FOnChangeCommits) then
      FOnChangeCommits(Self, nil);
  end;
  Current := CurrentHash;
  if Current = '' then
    Current := FChangeKeep;
  if ChangePending then
    FChangeKeep := Current
  else
    FChangeKeep := '';
  SetLength(FShown, Length(FCommits));
  n := 0;
  if not ChangePending then
    for i := 0 to High(FCommits) do
      if not FFiltered or ((not FPending or (i > 0)) and not FCommits[i].Stash and MatchesGraphFilter(FFilter, FSearch[i], FAuthorKeys[i],
        FCommits[i].Date) and ((Length(FFilter.Paths) = 0) or
        (FPathHashes.IndexOf(FCommits[i].Hash) >= 0)) and ((FChangeKey = '') or
        (FChangeHashes.IndexOf(FCommits[i].Hash) >= 0))) then
    begin
      FShown[n] := i;
      Inc(n);
    end;
  SetLength(FShown, n);
  FLabelWidth := -1;
  FCurrent := -1;
  for i := 0 to High(FShown) do
    if FCommits[FShown[i]].Hash = Current then
      FCurrent := i;
  if FStatsOn then
  begin
    CountStats;
    Place;
  end;
  Arrange;
  if FCurrent < 0 then
  begin
    if n > 0 then
      FCurrent := 0;
    FBox.VertScrollBar.Position := 0;
  end
  else
    ScrollIntoView;
  FRows.Invalidate;
  Invalidate;
end;

procedure TGittanCommitGraph.More;
begin
  if FAskedMore or not Assigned(FOnMore) then
    Exit;
  FAskedMore := True;
  SetFooterHot(False);
  FOnMore(Self);
end;

procedure TGittanCommitGraph.EditChange(Sender: TObject);
begin
  FTimer.Enabled := False;
  FTimer.Enabled := True;
end;

procedure TGittanCommitGraph.TimerTick(Sender: TObject);
begin
  ApplyFilter;
end;

{ The field passes the keys that move in the list and pick on to it;
  Home and End only while it is empty, since they move its caret
  otherwise. Escape empties it first and closes the panel when it is
  empty. }
procedure TGittanCommitGraph.EditKeyDown(Sender: TObject; var Key: word;
  Shift: TShiftState);
begin
  if (Key = VK_ESCAPE) and FDragging then
  begin
    GiveUpDrag;
    Key := 0;
    Exit;
  end;
  case Key of
    VK_UP, VK_DOWN, VK_PRIOR, VK_NEXT, VK_RETURN, VK_APPS:
      KeyInput(Key);
    VK_HOME, VK_END:
      if FEdit.Text = '' then
        KeyInput(Key);
    VK_ESCAPE:
    begin
      if FEdit.Text <> '' then
      begin
        FEdit.Text := '';
        ApplyFilter;
      end
      else
        Close;
      Key := 0;
    end;
  end;
end;

{ In the middle of the parent, as wide as it allows up to MaxPanelWidth
  and as high as it allows, and no higher than the rows need. }
procedure TGittanCommitGraph.Place;
var
  W, H: integer;
begin
  if Parent = nil then
    Exit;
  W := Max(200, Min(Px(MaxPanelWidth), Parent.ClientWidth - 2 * Px(Margin)));
  H := Px(HeaderHeight) + ContentHeight + Px(Pad) div 2 + Border + TipHeight;
  H := Max(Px(HeaderHeight) + Px(RowHeight), Min(H, Parent.ClientHeight - 2 * Px(Margin)));
  SetBounds((Parent.ClientWidth - W) div 2, (Parent.ClientHeight - H) div 2, W, H);
  Arrange;
end;

procedure TGittanCommitGraph.Recenter;
begin
  if Visible then
    Place;
end;

procedure TGittanCommitGraph.Arrange;
var
  W: integer;
begin
  if (FBox = nil) or (FRows = nil) or (FEdit = nil) then
    Exit;
  FBox.SetBounds(Border, Px(HeaderHeight), Width - 2 * Border,
    Max(Px(RowHeight), Height - Px(HeaderHeight) - Border - TipHeight));
  FTipRect := Rect(Border, Height - Border - TipHeight, Width - Border, Height - Border);
  FRows.Height := PhysHeight;
  FCloseRect := Rect(Width - Px(Pad) - Px(CloseSize) + 4, (Px(HeaderHeight) - Px(CloseSize)) div 2,
    Width - Px(Pad) + 4, (Px(HeaderHeight) + Px(CloseSize)) div 2);
  W := Min(Px(EditWidth), Width div 3);
  FEdit.SetBounds(FCloseRect.Left - Px(Gap) - W, (Px(HeaderHeight) - FEdit.Height) div 2, W,
    FEdit.Height);
  if HandleAllocated then
  begin
    Canvas.Font := Font;
    W := Canvas.TextWidth(rsGraphStats) + 4 * Px(ChipPadX);
  end
  else
    W := 90;
  FStatsRect := Rect(FEdit.Left - Px(Gap) - W, FEdit.Top, FEdit.Left - Px(Gap), FEdit.Top + FEdit.Height);
  { The toggles, No Merges then First Parent going left. }
  if HandleAllocated then
    W := Canvas.TextWidth(rsGraphNoMerges) + 4 * Px(ChipPadX)
  else
    W := 90;
  FOptionRects[1] := Rect(FStatsRect.Left - Px(Gap) - W, FEdit.Top, FStatsRect.Left - Px(Gap),
    FEdit.Top + FEdit.Height);
  if HandleAllocated then
    W := Canvas.TextWidth(rsGraphFirstParent) + 4 * Px(ChipPadX)
  else
    W := 90;
  FOptionRects[0] := Rect(FOptionRects[1].Left - Px(Gap) - W, FEdit.Top,
    FOptionRects[1].Left - Px(Gap), FEdit.Top + FEdit.Height);
  if FBranchFilter = '' then
    FOptionRects[2] := Rect(FOptionRects[0].Left, FEdit.Top, FOptionRects[0].Left, FEdit.Top)
  else
  begin
    if HandleAllocated then
      W := Canvas.TextWidth(BranchFilterCaption) + 4 * Px(ChipPadX)
    else
      W := 120;
    FOptionRects[2] := Rect(FOptionRects[0].Left - Px(Gap) - W, FEdit.Top,
      FOptionRects[0].Left - Px(Gap), FEdit.Top + FEdit.Height);
  end;
end;

function TGittanCommitGraph.BranchFilterCaption: string;
begin
  Result := FBranchFilter + '  ×';
end;

procedure TGittanCommitGraph.SetBranchFilter(const AValue: string);
begin
  if FBranchFilter = AValue then
    Exit;
  FBranchFilter := AValue;
  Arrange;
  Invalidate;
end;

function TGittanCommitGraph.TipHeight: integer;
begin
  if FTip = '' then
    Result := 0
  else
    Result := Px(RowHeight);
end;

procedure TGittanCommitGraph.SetTip(const AValue: string);
begin
  if FTip = AValue then
    Exit;
  FTip := AValue;
  FTipHot := False;
  if Visible then
    Place;
  Invalidate;
end;

procedure TGittanCommitGraph.Resize;
begin
  inherited Resize;
  FLabelWidth := -1;
  { The weeks that fit follow the width. }
  if FStatsOn then
    CountStats;
  Arrange;
end;

procedure TGittanCommitGraph.Dismiss;
begin
  FTimer.Enabled := False;
  FClickTimer.Enabled := False;
  EndDrag;
  if not Visible then
    Exit;
  FHook.Hook(False);
  { A label's hint, up while a click waited for a second one, would
    stay over what the panel leaves. }
  Application.CancelHint;
  Visible := False;
  FHook.RestoreFocus;
  if Assigned(FOnClose) then
    FOnClose(Self);
end;

procedure TGittanCommitGraph.Close;
begin
  Dismiss;
end;

procedure TGittanCommitGraph.Context(const AScreenPos: TPoint);
begin
  if (FCurrent >= 0) and (FCurrent <= High(FShown)) and not IsPendingRow(FCurrent) and
    Assigned(FOnContext) then
    FOnContext(Self, FCommits[FShown[FCurrent]], AScreenPos);
end;

procedure TGittanCommitGraph.Pick;
var
  Hash: string;
  IsStash: boolean;
begin
  Hash := CurrentHash;
  if Hash = '' then
    Exit;
  IsStash := FCommits[FShown[FCurrent]].Stash;
  Dismiss;
  if Hash = UncommittedHash then
  begin
    if Assigned(FOnPickChanges) then
      FOnPickChanges(Self);
  end
  else if IsStash then
  begin
    if Assigned(FOnPickStash) then
      FOnPickStash(Self, Hash);
  end
  else if Assigned(FOnPick) then
    FOnPick(Self, Hash);
end;

{ The label of row ARow at X, of those PaintRefs drew. }
function TGittanCommitGraph.LabelAt(ARow, X: integer; out ALabel: TGittanRefLabel): boolean;
var
  Index, i: integer;
begin
  Result := False;
  ALabel := Default(TGittanRefLabel);
  if (ARow < 0) or (ARow > High(FShown)) or (X >= LabelColumn) then
    Exit;
  Index := FShown[ARow];
  if (Index > High(FLabelSpans)) or (Index > High(FLabels)) then
    Exit;
  for i := 0 to Min(High(FLabelSpans[Index]), High(FLabels[Index])) do
    if (X >= FLabelSpans[Index][i].X) and (X < FLabelSpans[Index][i].Y) then
    begin
      ALabel := FLabels[Index][i];
      Exit(True);
    end;
end;

{ No second click came: the first picks its row, as any click does. }
procedure TGittanCommitGraph.ClickTimerTick(Sender: TObject);
var
  r: integer;
begin
  FClickTimer.Enabled := False;
  if not Visible or (FClickHash = '') then
    Exit;
  { The commit clicked, where it is now; none when it is gone. }
  if (FClickRow < 0) or (FClickRow > High(FShown)) or
    (FCommits[FShown[FClickRow]].Hash <> FClickHash) then
  begin
    FClickRow := -1;
    for r := 0 to High(FShown) do
      if FCommits[FShown[r]].Hash = FClickHash then
      begin
        FClickRow := r;
        Break;
      end;
    if FClickRow < 0 then
      Exit;
  end;
  SetCurrent(FClickRow);
  Pick;
end;

{ ---------------------------------------------------------------------------
  Dragging a commit onto HEAD's
  --------------------------------------------------------------------------- }

function TGittanCommitGraph.IsHeadRow(ARow: integer): boolean;
var
  i: integer;
begin
  Result := False;
  if (ARow < 0) or (ARow > High(FShown)) then
    Exit;
  for i := 0 to High(FCommits[FShown[ARow]].Refs) do
    if FCommits[FShown[ARow]].Refs[i].Kind = grHead then
      Exit(True);
end;

{ Only HEAD's row takes a drop, and not from itself. }
procedure TGittanCommitGraph.SetDropRow(AValue: integer);
begin
  if (AValue = FPressRow) or not IsHeadRow(AValue) then
    AValue := -1;
  if FDragging then
    if AValue >= 0 then
      FRows.Cursor := crDrag
    else
      FRows.Cursor := crNoDrop;
  if FDropRow = AValue then
    Exit;
  FDropRow := AValue;
  FRows.Invalidate;
end;

{ The mouse moved over the rows with the button down on one: true while
  that is a drag, which keeps the pressed row highlighted. The drag
  starts once the mouse is DragThreshold away from the press, so a
  click that shakes a little still picks. }
function TGittanCommitGraph.DragMove(Shift: TShiftState; X, Y: integer): boolean;
begin
  Result := False;
  if FPressRow < 0 then
    Exit;
  if not (ssLeft in Shift) then
  begin
    EndDrag;
    Exit;
  end;
  if not FDragging then
  begin
    if (Abs(X - FPressPoint.X) < Px(DragThreshold)) and
      (Abs(Y - FPressPoint.Y) < Px(DragThreshold)) then
      Exit;
    FDragging := True;
    SetCurrent(FPressRow);
    FDragTimer.Enabled := True;
  end;
  SetDropRow(DropRowAt(X, Y));
  Result := True;
end;

procedure TGittanCommitGraph.Drop(X, Y: integer);
var
  Source, Target: integer;
begin
  Source := FPressRow;
  SetDropRow(DropRowAt(X, Y));
  Target := FDropRow;
  EndDrag;
  if (Target >= 0) and (Source >= 0) and (Source <= High(FShown)) and Assigned(FOnDrop) then
    FOnDrop(Self, FCommits[FShown[Source]], FCommits[FShown[Target]],
      FRows.ClientToScreen(Point(X, Y)));
end;

{ A drag ended with the button still down (Escape, the rows replaced):
  its release picks nothing. A press not yet a drag is forgotten. }
procedure TGittanCommitGraph.GiveUpDrag;
begin
  FDragGivenUp := FDragging;
  EndDrag;
end;

procedure TGittanCommitGraph.EndDrag;
begin
  FDragTimer.Enabled := False;
  FPressRow := -1;
  if FDragging then
  begin
    FDragging := False;
    if FCurrent >= 0 then
      FRows.Cursor := crHandPoint
    else
      FRows.Cursor := crDefault;
  end;
  SetDropRow(-1);
end;

{ The mouse within a row of the box's top or bottom scrolls it half a
  row a tick, and the row under the mouse is looked for again, since
  the rows moved under it. }
procedure TGittanCommitGraph.DragTimerTick(Sender: TObject);
var
  P: TPoint;
  InBox: integer;
begin
  if not FDragging then
    Exit;
  InBox :=FBox.ScreenToClient(Mouse.CursorPos).Y;
  if InBox < Px(RowHeight) then
    SetLogicalTop(LogicalTop - Px(RowHeight) div 2)
  else if InBox > FBox.ClientHeight - Px(RowHeight) then
    SetLogicalTop(Min(LogicalTop + Px(RowHeight) div 2,
      Max(0, TotalHeight - FBox.ClientHeight)))
  else
    Exit;
  P := FRows.ScreenToClient(Mouse.CursorPos);
  SetDropRow(DropRowAt(P.X, P.Y));
end;

{ The row a drag at X, Y of the rows would drop on: none outside the box
  that shows them, where the rows go on out of sight (the mouse is
  captured, so a release anywhere comes here). }
function TGittanCommitGraph.DropRowAt(X, Y: integer): integer;
begin
  if PtInRect(FBox.ClientRect, FBox.ScreenToClient(FRows.ClientToScreen(Point(X, Y)))) then
    Result := RowAt(Y)
  else
    Result := -1;
end;

function TGittanCommitGraph.RowAt(Y: integer): integer;
begin
  Result := -1;
  if (Y < 0) or FStatsOn then
    Exit;
  Result := (Y + RowShift) div Px(RowHeight);
  if Result > High(FShown) then
    Result := -1;
end;

function TGittanCommitGraph.FooterAt(Y: integer): boolean;
begin
  Result := not FStatsOn and HasFooter and (Y >= 0) and ((Y + RowShift) div Px(RowHeight) = Length(FShown));
end;

procedure TGittanCommitGraph.SetCurrent(AValue: integer);
begin
  if FCurrent = AValue then
    Exit;
  FCurrent := AValue;
  if AValue >= 0 then
    FRows.Cursor := crHandPoint
  else if not FFooterHot then
    FRows.Cursor := crDefault;
  FRows.Invalidate;
end;

procedure TGittanCommitGraph.SetCloseHot(AValue: boolean);
begin
  if FCloseHot = AValue then
    Exit;
  FCloseHot := AValue;
  Invalidate;
end;

procedure TGittanCommitGraph.SetFooterHot(AValue: boolean);
begin
  if FFooterHot = AValue then
    Exit;
  FFooterHot := AValue;
  if AValue then
    FRows.Cursor := crHandPoint
  else if FCurrent < 0 then
    FRows.Cursor := crDefault;
  FRows.Invalidate;
end;

procedure TGittanCommitGraph.Step(ADelta: integer);
begin
  if Length(FShown) = 0 then
    Exit;
  SetCurrent(EnsureRange(FCurrent + ADelta, 0, High(FShown)));
  ScrollIntoView;
end;

{ The footer comes along with the last row, so End shows it. }
procedure TGittanCommitGraph.ScrollIntoView;
var
  RowTop, RowBottom, Pos: integer;
begin
  if (FCurrent < 0) or FStatsOn then
    Exit;
  RowTop := FCurrent * Px(RowHeight);
  RowBottom := RowTop + Px(RowHeight);
  if (FCurrent = High(FShown)) and HasFooter then
    Inc(RowBottom, Px(RowHeight));
  Pos := LogicalTop;
  if RowTop < Pos then
    SetLogicalTop(RowTop)
  else if RowBottom > Pos + FBox.ClientHeight then
    SetLogicalTop(RowBottom - FBox.ClientHeight);
end;

{ Up and Down move a row, Page Up and Page Down a box, Home and End to
  the ends, Enter picks, the Menu key opens the commit's menu under its
  row, Escape closes. }
procedure TGittanCommitGraph.KeyInput(var Key: word);
var
  Page: integer;
begin
  Page := Max(1, FBox.ClientHeight div Px(RowHeight) - 1);
  if (Key = VK_ESCAPE) and FDragging then
  begin
    GiveUpDrag;
    Key := 0;
    Exit;
  end;
  { The statistics have no rows to move to: the keys scroll. }
  if FStatsOn then
  begin
    case Key of
      VK_UP: SetLogicalTop(LogicalTop - Px(RowHeight));
      VK_DOWN: SetLogicalTop(LogicalTop + Px(RowHeight));
      VK_PRIOR: SetLogicalTop(LogicalTop - Page * Px(RowHeight));
      VK_NEXT: SetLogicalTop(LogicalTop + Page * Px(RowHeight));
      VK_HOME: SetLogicalTop(0);
      VK_END: SetLogicalTop(TotalHeight);
      VK_ESCAPE: Close;
      VK_RETURN, VK_APPS, VK_TAB: ;
      else
        Exit;
    end;
    Key := 0;
    Exit;
  end;
  case Key of
    VK_UP: Step(-1);
    VK_DOWN: Step(1);
    VK_PRIOR: Step(-Page);
    VK_NEXT: Step(Page);
    VK_HOME: Step(-Length(FShown));
    VK_END: Step(Length(FShown));
    VK_RETURN: Pick;
    VK_ESCAPE: Close;
    VK_APPS:
      if FCurrent >= 0 then
        Context(FRows.ClientToScreen(Point(LaneX(ShownLanes),
          (FCurrent + 1) * Px(RowHeight) - RowShift)));
    VK_TAB: ;
    else
      Exit;
  end;
  Key := 0;
end;

procedure TGittanCommitGraph.MouseMove(Shift: TShiftState; X, Y: integer);
begin
  inherited MouseMove(Shift, X, Y);
  SetCloseHot(PtInRect(FCloseRect, Point(X, Y)));
  SetStatsHot(PtInRect(FStatsRect, Point(X, Y)));
  SetOptionHot(OptionAt(X, Y));
  if FTipHot <> ((FTip <> '') and PtInRect(FTipLinkRect, Point(X, Y))) then
  begin
    FTipHot := not FTipHot;
    Invalidate;
  end;
  if FCloseHot or FStatsHot or FTipHot or (FOptionHot >= 0) then
    Cursor := crHandPoint
  else
    Cursor := crDefault;
end;

procedure TGittanCommitGraph.MouseLeave;
begin
  inherited MouseLeave;
  SetCloseHot(False);
  SetStatsHot(False);
  SetOptionHot(-1);
  if FTipHot then
  begin
    FTipHot := False;
    Invalidate;
  end;
end;

procedure TGittanCommitGraph.MouseUp(Button: TMouseButton; Shift: TShiftState;
  X, Y: integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  if (Button = mbLeft) and PtInRect(FCloseRect, Point(X, Y)) then
    Close
  else if (Button = mbLeft) and PtInRect(FStatsRect, Point(X, Y)) then
    SetStatsOn(not FStatsOn)
  else if (Button = mbLeft) and (OptionAt(X, Y) = 2) then
  begin
    if Assigned(FOnBranchFilterClear) then
      FOnBranchFilterClear(Self);
  end
  else if (Button = mbLeft) and (OptionAt(X, Y) >= 0) then
  begin
    if OptionAt(X, Y) = 0 then
      SetFirstParent(not FFirstParent)
    else
      SetNoMerges(not FNoMerges);
    if Assigned(FOnReload) then
      FOnReload(Self);
  end
  else if (Button = mbLeft) and (FTip <> '') and PtInRect(FTipLinkRect, Point(X, Y)) and
    Assigned(FOnTipDismiss) then
    FOnTipDismiss(Self);
end;

function TGittanCommitGraph.GetKeeper: TControl;
begin
  Result := FHook.Keeper;
end;

procedure TGittanCommitGraph.SetKeeper(AValue: TControl);
begin
  FHook.Keeper := AValue;
end;

{ The border, the header (the title, the branch and how far it is from
  its upstream, the search field, the close button) and the divider
  under it. }
procedure TGittanCommitGraph.Paint;
var
  X, Y, BodyHeight, CenterY, Room, TailWidth, NParts, i: integer;
  Parts: array[0..2] of string;
  PartColors: array[0..2] of TColor;
  BranchText: string;

  procedure Part(const AText: string; AColor: TColor);
  begin
    Canvas.Font.Color := FDim;
    Canvas.TextOut(X, Y, ' · ');
    Inc(X, Canvas.TextWidth(' · '));
    Canvas.Font.Color := AColor;
    Canvas.TextOut(X, Y, AText);
    Inc(X, Canvas.TextWidth(AText));
  end;

begin
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := FBack;
  Canvas.FillRect(ClientRect);
  Canvas.Pen.Color := FLine;
  Canvas.Brush.Style := bsClear;
  Canvas.Rectangle(0, 0, Width, Height);
  Canvas.Line(Border, Px(HeaderHeight) - 1, Width - Border, Px(HeaderHeight) - 1);

  Canvas.Font := Font;
  BodyHeight := Canvas.TextHeight('Xg');
  CenterY := Px(HeaderHeight) div 2;
  Canvas.Font.Style := [fsBold];
  Canvas.Font.Size := Max(Font.Size, 13) + 1;
  Canvas.Font.Color := FText;
  Canvas.TextOut(Px(Pad), CenterY - Canvas.TextHeight('Xg') div 2, rsGraphTitle);
  X := Px(Pad) + Canvas.TextWidth(rsGraphTitle) + 2 * Px(Gap);
  Canvas.Font := Font;
  Y := CenterY - BodyHeight div 2;
  { The branch and how far it is from its upstream end before the
    Statistics toggle: a long name is cut, and the upstream goes when
    it leaves the name too little room. }
  Room := FOptionRects[2].Left - Px(Gap) - (X + BodyHeight - 4 + 5);
  if (FBranch <> '') and (Room > Canvas.TextWidth('…')) then
  begin
    NParts := 0;
    if FHasUpstream then
    begin
      if FAhead > 0 then
      begin
        Parts[NParts] := '↑ ' + Format(rsGraphNotPushed, [FAhead]);
        PartColors[NParts] := FAccent;
        Inc(NParts);
      end;
      if FBehind > 0 then
      begin
        Parts[NParts] := '↓ ' + Format(rsGraphNotPulled, [FBehind]);
        PartColors[NParts] := FText;
        Inc(NParts);
      end;
      if (FAhead = 0) and (FBehind = 0) then
      begin
        Parts[NParts] := rsGraphInSync;
        PartColors[NParts] := FDim;
        Inc(NParts);
      end;
    end;
    TailWidth := 0;
    for i := 0 to NParts - 1 do
      Inc(TailWidth, Canvas.TextWidth(' · ') + Canvas.TextWidth(Parts[i]));
    if Room - TailWidth < Min(Canvas.TextWidth(FBranch), Canvas.TextWidth('mmmmmm')) then
    begin
      NParts := 0;
      TailWidth := 0;
    end;
    DrawStatusIcon(Canvas, HintBranch, X, Y, BodyHeight, FDim);
    Canvas.Pen.Width := 1;
    Canvas.Brush.Style := bsClear;
    Inc(X, BodyHeight - 4 + 5);
    Canvas.Font.Color := FText;
    BranchText := FitText(Canvas, FBranch, Room - TailWidth);
    Canvas.TextOut(X, Y, BranchText);
    Inc(X, Canvas.TextWidth(BranchText));
    for i := 0 to NParts - 1 do
      Part(Parts[i], PartColors[i]);
  end;

  if FCloseHot then
  begin
    Canvas.Pen.Style := psClear;
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := FHover;
    Canvas.RoundRect(FCloseRect, 6, 6);
    Canvas.Pen.Style := psSolid;
    Canvas.Brush.Style := bsClear;
  end;
  { The toggles: outlined, filled in the accent while on. }
  PaintChip(FOptionRects[0], rsGraphFirstParent, FFirstParent, FOptionHot = 0);
  PaintChip(FOptionRects[1], rsGraphNoMerges, FNoMerges, FOptionHot = 1);
  if FBranchFilter <> '' then
    PaintChip(FOptionRects[2], BranchFilterCaption, not (FOptionHot = 2), False);
  PaintChip(FStatsRect, rsGraphStats, FStatsOn, FStatsHot);

  Canvas.Pen.Color := FDim;
  Canvas.Pen.Width := 2;
  with FCloseRect do
  begin
    Canvas.Line(Left + 8, Top + 8, Right - 8, Bottom - 8);
    Canvas.Line(Right - 8, Top + 8, Left + 8, Bottom - 8);
  end;
  Canvas.Pen.Width := 1;

  { The tip, dim, over a divider, with its link at the right. }
  FTipLinkRect := Rect(0, 0, 0, 0);
  if FTip <> '' then
  begin
    Canvas.Pen.Color := FLine;
    Canvas.Line(FTipRect.Left, FTipRect.Top, FTipRect.Right, FTipRect.Top);
    Y := (FTipRect.Top + FTipRect.Bottom - BodyHeight) div 2;
    X := FTipRect.Right - Px(Pad) - Canvas.TextWidth(rsGraphTipDismiss);
    FTipLinkRect := Rect(X, FTipRect.Top, FTipRect.Right - Px(Pad), FTipRect.Bottom);
    if FTipHot then
      Canvas.Font.Style := [fsUnderline];
    Canvas.Font.Color := FAccent;
    Canvas.TextOut(X, Y, rsGraphTipDismiss);
    Canvas.Font.Style := [];
    Canvas.Font.Color := FDim;
    { Cut short before the link in a narrow graph. }
    Canvas.TextOut(Px(Pad), Y, FitText(Canvas, FTip, X - 2 * Px(Pad)));
  end;
end;

{ Only the rows the box shows are painted: the log may have thousands.
  The footer, when there is one, says the log was cut (a click loads
  all of it) or how many commits match the filter. }
procedure TGittanCommitGraph.PaintRows(ACanvas: TCanvas);
var
  First, Last, i, FootTop, Up: integer;
  R: TRect;
begin
  ACanvas.Brush.Style := bsSolid;
  ACanvas.Brush.Color := FBack;
  ACanvas.FillRect(FRows.ClientRect);
  ACanvas.Font := Font;
  if FStatsOn and (Length(FShown) > 0) then
  begin
    PaintStats(ACanvas);
    Exit;
  end;
  if Length(FShown) = 0 then
  begin
    ACanvas.Brush.Style := bsClear;
    ACanvas.Font.Color := FDim;
    if ChangePending then
      ACanvas.TextOut(Px(Pad), (Px(RowHeight) - ACanvas.TextHeight('Xg')) div 2,
        rsGraphSearchingChanges)
    else if (FChangeKey <> '') and (FChangeError <> '') then
      ACanvas.TextOut(Px(Pad), (Px(RowHeight) - ACanvas.TextHeight('Xg')) div 2,
        Format(rsGraphChangeFailed, [FChangeError]))
    else if FFiltered then
      ACanvas.TextOut(Px(Pad), (Px(RowHeight) - ACanvas.TextHeight('Xg')) div 2, rsGraphNoMatch)
    else
      ACanvas.TextOut(Px(Pad), (Px(RowHeight) - ACanvas.TextHeight('Xg')) div 2, rsGraphEmpty);
    Exit;
  end;
  R := ACanvas.ClipRect;
  if IsRectEmpty(R) then
    R := FRows.ClientRect;
  Up := RowShift;
  First := Max(0, (R.Top + Up) div Px(RowHeight));
  Last := Min(High(FShown), (R.Bottom + Up) div Px(RowHeight));
  for i := First to Last do
    PaintRow(ACanvas, i, i * Px(RowHeight) - Up);
  if HasFooter and (R.Bottom + Up >= Length(FShown) * Px(RowHeight)) then
  begin
    FootTop := Length(FShown) * Px(RowHeight) - Up;
    if FFooterHot then
    begin
      ACanvas.Pen.Style := psClear;
      ACanvas.Brush.Style := bsSolid;
      ACanvas.Brush.Color := FHover;
      ACanvas.RoundRect(Px(Pad) div 2, FootTop + 1, FRows.Width - Px(Pad) div 2,
        FootTop + Px(RowHeight) - 1, 8, 8);
      ACanvas.Pen.Style := psSolid;
    end;
    ACanvas.Brush.Style := bsClear;
    if FooterClickable then
      ACanvas.Font.Color := FAccent
    else
      ACanvas.Font.Color := FDim;
    ACanvas.TextOut(GraphRight, FootTop + (Px(RowHeight) - ACanvas.TextHeight('Xg')) div 2,
      FooterText);
  end;
end;

{ The row's highlight, its half of every line through it (none in the
  flat list of a filter), its dot (a ring around it on the commit HEAD
  is on), then from the left the refs and the subject, from the right
  the short id (in the accent on the marked commit) with an arrow when
  the commit is not pushed or not pulled, and the author and age,
  dropped when the subject would get too little room. }
procedure TGittanCommitGraph.PaintRow(ACanvas: TCanvas; ARow, ATop: integer);
var
  C: TGittanGraphCommit;
  i, Index, CenterY, Bottom, X, Right, TextY, Room: integer;
  IsHead: boolean;
  Meta, Mark: string;

  { From a lane at the row's edge to the commit at its middle. }
  procedure PaintBend(AEdgeX, AEdgeY, ADotX, AColor: integer);
  begin
    if AEdgeX <> ADotX then
      SmoothBend(ACanvas, AEdgeX, AEdgeY, ADotX, CenterY, Px(BendRadius), LineWidth,
        LaneColor(AColor), GetCanvasScaleFactor);
  end;

  { Filled, since a canvas puts a pen's line half a pixel beside the
    bends on some systems. }
  procedure PaintStraight(AFromX, AToX, AFromY, AToY, AColor: integer; ADashed: boolean);
  var
    DashY: integer;
  begin
    if AFromX <> AToX then
      Exit;
    ACanvas.Brush.Style := bsSolid;
    ACanvas.Brush.Color := LaneColor(AColor);
    Dec(AFromX, LineWidth div 2);
    if not ADashed then
    begin
      ACanvas.FillRect(AFromX, AFromY, AFromX + LineWidth, AToY);
      Exit;
    end;
    ACanvas.Brush.Color := FDim;
    DashY := AFromY;
    while DashY < AToY do
    begin
      ACanvas.FillRect(AFromX, DashY, AFromX + LineWidth, Min(AToY, DashY + Px(DashLength)));
      Inc(DashY, 2 * Px(DashLength));
    end;
  end;

  { The line of the uncommitted changes, before it becomes a branch's. }
  function Dashed(const AEdge: TGittanGraphEdge; AUntil: integer): boolean;
  begin
    Result := FPending and (AEdge.FromLane = 0) and (AEdge.ToLane = 0) and (Index <= AUntil);
  end;

begin
  Index := FShown[ARow];
  C := FCommits[Index];
  CenterY := ATop + Px(RowHeight) div 2;
  Bottom := ATop + Px(RowHeight);
  if ARow = FCurrent then
  begin
    ACanvas.Pen.Style := psClear;
    ACanvas.Brush.Style := bsSolid;
    ACanvas.Brush.Color := FHover;
    ACanvas.RoundRect(Px(Pad) div 2, ATop + 1, FRows.Width - Px(Pad) div 2, Bottom - 1, 8, 8);
    ACanvas.Pen.Style := psSolid;
  end;
  { The row a drag would be dropped on, outlined in the accent. }
  if ARow = FDropRow then
  begin
    ACanvas.Pen.Style := psSolid;
    ACanvas.Pen.Color := FAccent;
    ACanvas.Pen.Width := 2;
    ACanvas.Brush.Style := bsClear;
    ACanvas.RoundRect(Px(Pad) div 2 + 1, ATop + 2, FRows.Width - Px(Pad) div 2 - 1,
      Bottom - 2, 8, 8);
    ACanvas.Pen.Width := 1;
  end;

  Right := PaintRefs(ACanvas, Index, CenterY);
  if not Flat then
  begin
    { From the labels to the dot, under every line. }
    if Right > 0 then
    begin
      ACanvas.Brush.Style := bsSolid;
      ACanvas.Brush.Color := MixColor(FBack, LaneColor(C.Color), 0.5);
      ACanvas.FillRect(Right, CenterY, LaneX(C.Lane), CenterY + 1);
    end;
    { The turns first, so a line that goes straight by stays whole, and
      those from afar under the nearer ones they run along. }
    for i := High(C.TopEdges) downto 0 do
      PaintBend(LaneX(C.TopEdges[i].FromLane), ATop, LaneX(C.TopEdges[i].ToLane),
        C.TopEdges[i].Color);
    for i := High(C.BottomEdges) downto 0 do
      PaintBend(LaneX(C.BottomEdges[i].ToLane), Bottom, LaneX(C.BottomEdges[i].FromLane),
        C.BottomEdges[i].Color);
    for i := 0 to High(C.TopEdges) do
      PaintStraight(LaneX(C.TopEdges[i].FromLane), LaneX(C.TopEdges[i].ToLane),
        ATop, CenterY, C.TopEdges[i].Color, Dashed(C.TopEdges[i], FPendingEnd));
    for i := 0 to High(C.BottomEdges) do
      PaintStraight(LaneX(C.BottomEdges[i].FromLane), LaneX(C.BottomEdges[i].ToLane),
        CenterY, Bottom, C.BottomEdges[i].Color, Dashed(C.BottomEdges[i], FPendingEnd - 1));
  end;

  if IsPendingRow(ARow) then
  begin
    PaintPending(ACanvas, CenterY);
    Exit;
  end;
  IsHead := False;
  for i := 0 to High(C.Refs) do
    if C.Refs[i].Kind = grHead then
      IsHead := True;
  if Flat then
    X := LaneX(0)
  else
    X := LaneX(C.Lane);
  if IsHead then
  begin
    ACanvas.Pen.Color := FText;
    ACanvas.Pen.Width := 2;
    if ARow = FCurrent then
      ACanvas.Brush.Color := FHover
    else
      ACanvas.Brush.Color := FBack;
    ACanvas.Brush.Style := bsSolid;
    ACanvas.Ellipse(X - Px(HeadRadius), CenterY - Px(HeadRadius), X + Px(HeadRadius) + 1,
      CenterY + Px(HeadRadius) + 1);
    ACanvas.Pen.Width := 1;
  end;
  if C.Stash then
  begin
    { A stash is a box, as in the status bar, on the row's color so the
      line under it does not show through. }
    ACanvas.Pen.Style := psClear;
    ACanvas.Brush.Style := bsSolid;
    if ARow = FCurrent then
      ACanvas.Brush.Color := FHover
    else
      ACanvas.Brush.Color := FBack;
    ACanvas.FillRect(X - Px(HeadRadius), CenterY - Px(HeadRadius), X + Px(HeadRadius) + 1,
      CenterY + Px(HeadRadius) + 1);
    ACanvas.Pen.Style := psSolid;
    DrawStatusIcon(ACanvas, HintStash, X - Px(HeadRadius) + 1, CenterY - Px(HeadRadius) - 1,
      2 * Px(HeadRadius) + 2, LaneColor(C.Color));
    ACanvas.Pen.Width := 1;
  end
  else
  begin
    ACanvas.Pen.Style := psClear;
    ACanvas.Brush.Style := bsSolid;
    ACanvas.Brush.Color := LaneColor(C.Color);
    ACanvas.Ellipse(X - Px(DotRadius), CenterY - Px(DotRadius), X + Px(DotRadius) + 1,
      CenterY + Px(DotRadius) + 1);
    ACanvas.Pen.Style := psSolid;
  end;
  ACanvas.Brush.Style := bsClear;

  ACanvas.Font := Font;
  TextY := CenterY - ACanvas.TextHeight('Xg') div 2;
  Right := FRows.Width - Px(Pad) - Px(ScrollRoom);
  if (FMarked <> '') and (C.Hash = FMarked) then
  begin
    ACanvas.Font.Style := [fsBold];
    ACanvas.Font.Color := FAccent;
  end
  else
    ACanvas.Font.Color := FDim;
  ACanvas.TextOut(Right - ACanvas.TextWidth(C.Short), TextY, C.Short);
  ACanvas.Font.Style := [];
  Dec(Right, ACanvas.TextWidth(StringOfChar('0', FIdChars)) + 4);
  Mark := '';
  if C.Unpushed then
  begin
    Mark := '↑';
    ACanvas.Font.Color := FAccent;
  end
  else if C.Unpulled then
  begin
    Mark := '↓';
    ACanvas.Font.Color := FText;
  end;
  if Mark <> '' then
    ACanvas.TextOut(Right - ACanvas.TextWidth(Mark), TextY, Mark);
  Dec(Right, ACanvas.TextWidth('↑') + Px(Gap) + Px(Gap) div 2);
  { The signature's shield, in a slot of its own once any commit of the
    list is signed, so the rows line up. }
  if FAnySigned then
  begin
    if FSigns[Index].State <> ssNone then
      PaintShield(ACanvas, Right - Px(ShieldSize), CenterY - Px(ShieldSize) div 2,
        Px(ShieldSize), SignatureColor(FSigns[Index], FOk, FDim, FErrorColor), FBack,
        ShieldFilled(FSigns[Index]), FSigns[Index].State in [ssGood, ssTrusted]);
    ACanvas.Brush.Style := bsClear;
    Dec(Right, Px(ShieldSize) + Px(Gap) div 2);
  end;

  X := GraphRight;
  if C.Stash then
    { No author: the subject lines up with the others'. }
    Inc(X, Px(DiscSize) + Px(Gap) - Px(Gap) div 4)
  else if PictureOf(Index) <> nil then
  begin
    PictureOf(Index).Draw(ACanvas, X, CenterY - Px(DiscSize) div 2, Px(DiscSize),
      GetCanvasScaleFactor);
    ACanvas.Font := Font;
    Inc(X, Px(DiscSize) + Px(Gap) - Px(Gap) div 4);
  end
  else if FInitials[Index] <> '' then
  begin
    PaintInitials(ACanvas, X, CenterY - Px(DiscSize) div 2, Px(DiscSize), FInitials[Index],
      LaneColor(FAuthorHues[Index]), GetCanvasScaleFactor);
    ACanvas.Font := Font;
    Inc(X, Px(DiscSize) + Px(Gap) - Px(Gap) div 4);
  end;
  Meta := FMetaFull[Index];
  if Right - ACanvas.TextWidth(Meta) - Px(Gap) - X < FRows.Width div 3 then
    Meta := FMetaAge[Index];
  if Right - ACanvas.TextWidth(Meta) - Px(Gap) - X < FRows.Width div 4 then
    Meta := '';
  if Meta <> '' then
  begin
    ACanvas.Font.Color := FDim;
    ACanvas.TextOut(Right - ACanvas.TextWidth(Meta), TextY, Meta);
    Dec(Right, ACanvas.TextWidth(Meta) + Px(Gap) + Px(Gap) div 2);
  end;

  Room := Right - X;
  if FSubjectRoom[Index] <> Room then
  begin
    FSubjects[Index] := FitText(ACanvas, C.Subject, Room);
    FSubjectRoom[Index] := Room;
  end;
  if C.Stash then
    ACanvas.Font.Color := FDim
  else
    ACanvas.Font.Color := FText;
  ACanvas.TextOut(X, TextY, FSubjects[Index]);
end;

{ ---------------------------------------------------------------------------
  Statistics
  --------------------------------------------------------------------------- }

procedure TGittanCommitGraph.SetStatsHot(AValue: boolean);
begin
  if FStatsHot = AValue then
    Exit;
  FStatsHot := AValue;
  Invalidate;
end;

{ A toggle of the header: outlined, filled in the accent while on, in
  the hover color under the mouse. }
procedure TGittanCommitGraph.PaintChip(const ARect: TRect; const ACaption: string;
  AOn, AHot: boolean);
var
  BodyHeight: integer;
begin
  Canvas.Font := Font;
  BodyHeight := Canvas.TextHeight('Xg');
  if AOn then
  begin
    Canvas.Pen.Color := FAccent;
    Canvas.Brush.Color := FAccent;
  end
  else
  begin
    Canvas.Pen.Color := FLine;
    if AHot then
      Canvas.Brush.Color := FHover
    else
      Canvas.Brush.Color := FBack;
  end;
  Canvas.Brush.Style := bsSolid;
  Canvas.RoundRect(ARect, 8, 8);
  Canvas.Brush.Style := bsClear;
  if AOn then
    Canvas.Font.Color := FBack
  else
    Canvas.Font.Color := FText;
  Canvas.TextOut((ARect.Left + ARect.Right - Canvas.TextWidth(ACaption)) div 2,
    (ARect.Top + ARect.Bottom - BodyHeight) div 2, ACaption);
end;

function TGittanCommitGraph.OptionAt(X, Y: integer): integer;
var
  k: integer;
begin
  Result := -1;
  for k := 0 to 1 do
    if PtInRect(FOptionRects[k], Point(X, Y)) then
      Exit(k);
  if (FBranchFilter <> '') and PtInRect(FOptionRects[2], Point(X, Y)) then
    Result := 2;
end;

procedure TGittanCommitGraph.SetOptionHot(AValue: integer);
begin
  if FOptionHot = AValue then
    Exit;
  FOptionHot := AValue;
  Invalidate;
end;

procedure TGittanCommitGraph.SetFirstParent(AValue: boolean);
begin
  if FFirstParent = AValue then
    Exit;
  FFirstParent := AValue;
  Invalidate;
end;

{ The lanes come or go with the merges, so the rows are laid out again. }
procedure TGittanCommitGraph.SetNoMerges(AValue: boolean);
begin
  if FNoMerges = AValue then
    Exit;
  FNoMerges := AValue;
  Arrange;
  FRows.Invalidate;
  Invalidate;
end;

{ Statistics of the newest commits alone would mislead, so a log that
  was cut is asked for whole first, as a filter asks for it; the answer
  (Replace) counts them again. }
procedure TGittanCommitGraph.SetStatsOn(AValue: boolean);
begin
  if FStatsOn = AValue then
    Exit;
  FStatsOn := AValue;
  { A label clicked just before picks no commit after the switch. }
  FClickTimer.Enabled := False;
  FStatsWeek := -1;
  FStatsAuthor := -1;
  FRows.Cursor := crDefault;
  if FStatsOn then
  begin
    if FMore and not FAskedMore and Assigned(FOnMore) then
      More;
    CountStats;
  end;
  Place;
  FBox.VertScrollBar.Position := 0;
  ScrollIntoView;
  FRows.Invalidate;
  Invalidate;
end;

{ The weeks are as many as fit at MinWeekWidth each, in local time. }
procedure TGittanCommitGraph.CountStats;
var
  L, R, i, j: integer;
begin
  StatsPlot(L, R);
  FStats := CommitStats(FCommits, ShownCommits, Max(1, (R - L) div Px(MinWeekWidth)),
    Now - LocalTimeToUniversal(Now));
  FStatsAuthorMax := 1;
  for i := 0 to High(FStats.Authors) do
    for j := 0 to High(FStats.Authors[i].Weeks) do
      FStatsAuthorMax := Max(FStatsAuthorMax, FStats.Authors[i].Weeks[j]);
  FStatsWeek := -1;
  FStatsAuthor := -1;
end;

{ Where the weeks are drawn, right of the names and counts. }
function TGittanCommitGraph.StatsPlot(out ALeft, ARight: integer): boolean;
begin
  ALeft := Px(Pad) + Min(Px(StatsLabelWidth), (Width - 2 * Border) * 2 div 5);
  ARight := Width - 2 * Border - Px(Pad) - Px(ScrollRoom);
  Result := ARight - ALeft >= Px(MinWeekWidth);
end;

{ The line over the bars, the bars and the dates under them come
  first; the authors' rows start here. }
function TGittanCommitGraph.StatsAuthorsTop: integer;
begin
  Result := Px(Pad) div 2 + Px(RowHeight) + Px(Gap) div 2 + Px(ChartHeight) + Px(RowHeight) + Px(Gap);
end;

procedure TGittanCommitGraph.StatsHover(X, Y: integer);
var
  L, R, Week, Author, ChartTop: integer;
begin
  Week := -1;
  Author := -1;
  if (X >= 0) and StatsPlot(L, R) then
  begin
    Inc(Y, RowShift);
    ChartTop := Px(Pad) div 2 + Px(RowHeight) + Px(Gap) div 2;
    if (Length(FStats.Weeks) > 0) and (X >= L) and (X < R) and (Y >= ChartTop) and
      (Y < StatsAuthorsTop) then
      Week := Min(High(FStats.Weeks), Trunc((X - L) / ((R - L) / Length(FStats.Weeks))));
    if Y >= StatsAuthorsTop then
    begin
      Author := (Y - StatsAuthorsTop) div Px(RowHeight);
      if Author > High(FStats.Authors) then
        Author := -1;
    end;
  end;
  if Author >= 0 then
    FRows.Cursor := crHandPoint
  else
    FRows.Cursor := crDefault;
  if (Week = FStatsWeek) and (Author = FStatsAuthor) then
    Exit;
  FStatsWeek := Week;
  FStatsAuthor := Author;
  FRows.Invalidate;
end;

{ A click on an author shows their commits: the search keeps its paths
  and names the author in the place of what else it held. }
procedure TGittanCommitGraph.StatsClick(X, Y: integer);
var
  Search: string;
  i: integer;

  function Quoted(const APrefix, AValue: string): string;
  begin
    if Pos(' ', AValue) > 0 then
      Result := APrefix + '"' + AValue + '"'
    else
      Result := APrefix + AValue;
  end;

begin
  StatsHover(X, Y);
  if FStatsAuthor < 0 then
    Exit;
  Search := '';
  for i := 0 to High(FFilter.Paths) do
    Search := Search + Quoted('path:', FFilter.Paths[i]) + ' ';
  for i := 0 to High(FFilter.Changes) do
    Search := Search + Quoted('change:', FFilter.Changes[i]) + ' ';
  FEdit.Text := Search + Quoted('author:=', FStats.Authors[FStatsAuthor].Name);
  FEdit.SelStart := Length(FEdit.Text);
  SetStatsOn(False);
  ApplyFilter;
end;

{ The line over the bars says how many commits and authors there are
  and over which days, or for the week under the mouse its count and
  the authors with the most commits in it. Under it a bar for every
  week, each author's part of it in their color (the authors with the
  most commits in the lane colors, the others dim), with the first and
  the last week's dates under them; then a row for every author with
  their count and their weeks as small bars, drawn against the most one
  author made in a week. }
procedure TGittanCommitGraph.PaintStats(ACanvas: TCanvas);
var
  Up, TextH, L, R, n, i, a, Most, Sum, X0, X1, Y, RowTop, ChartTop, ChartBottom,
    CountW, Best, k: integer;
  ColW: double;
  Line, Part, Count: string;
  Done: array of boolean;
  Clip: TRect;

  function AuthorColor(AIndex: integer): TColor;
  begin
    if AIndex < Length(FLaneColors) then
      Result := LaneColor(AIndex)
    else
      Result := FDim;
  end;

  procedure WeekX(AWeek: integer; out AX0, AX1: integer);
  begin
    AX0 := L + Round(AWeek * ColW);
    AX1 := L + Round((AWeek + 1) * ColW);
    if AX1 - AX0 >= Px(MinWeekWidth) then
      Dec(AX1);
    AX1 := Max(AX1, AX0 + 1);
  end;

  procedure Fill(AX0, AY0, AX1, AY1: integer; AColor: TColor);
  begin
    ACanvas.Brush.Style := bsSolid;
    ACanvas.Brush.Color := AColor;
    ACanvas.FillRect(AX0, AY0, AX1, AY1);
  end;

begin
  Up := RowShift;
  ACanvas.Font := Font;
  TextH := ACanvas.TextHeight('Xg');
  StatsPlot(L, R);
  n := Length(FStats.Weeks);
  if n > 0 then
    ColW := (R - L) / n
  else
    ColW := 1;
  Clip := ACanvas.ClipRect;
  if IsRectEmpty(Clip) then
    Clip := FRows.ClientRect;

  { The line over the bars. }
  if (FStatsWeek >= 0) and (FStatsWeek < n) then
  begin
    Line := Format(rsStatsWeek, [FormatDateTime(DateFormat,
      FStats.FirstWeek + 7 * FStatsWeek), GroupDigits(FStats.Weeks[FStatsWeek])]);
    Done := nil;
    SetLength(Done, Length(FStats.Authors));
    for k := 1 to WeekAuthors do
    begin
      Best := -1;
      for a := 0 to High(FStats.Authors) do
        if not Done[a] and (FStats.Authors[a].Weeks[FStatsWeek] > 0) and ((Best < 0) or
          (FStats.Authors[a].Weeks[FStatsWeek] > FStats.Authors[Best].Weeks[FStatsWeek])) then
          Best := a;
      if Best < 0 then
        Break;
      Done[Best] := True;
      if k = 1 then
        Line := Line + ' · '
      else
        Line := Line + ', ';
      Line := Line + FStats.Authors[Best].Name + ' ' +
        IntToStr(FStats.Authors[Best].Weeks[FStatsWeek]);
    end;
  end
  else
  begin
    if Length(FStats.Authors) = 1 then
      Line := Format(rsStatsSummaryOne, [GroupDigits(FStats.Commits)])
    else
      Line := Format(rsStatsSummary, [GroupDigits(FStats.Commits),
        GroupDigits(Length(FStats.Authors))]);
    if FStats.Newest > 0 then
      Line := Line + ' · ' + FormatDateTime(DateFormat, FStats.Oldest) + ' – ' +
        FormatDateTime(DateFormat, FStats.Newest);
    if FMore then
      Line := Line + ' · ' + Format(rsStatsCut, [CommitTotal]);
    if FFiltered then
      Line := Line + ' · ' + rsStatsMatching;
  end;
  ACanvas.Brush.Style := bsClear;
  ACanvas.Font.Color := FDim;
  ACanvas.TextOut(Px(Pad), Px(Pad) div 2 + (Px(RowHeight) - TextH) div 2 - Up,
    FitText(ACanvas, Line, FRows.Width - 2 * Px(Pad) - Px(ScrollRoom)));

  { The bars, with the names column left of them. }
  ChartTop := Px(Pad) div 2 + Px(RowHeight) + Px(Gap) div 2 - Up;
  ChartBottom := ChartTop + Px(ChartHeight);
  Most := 1;
  for i := 0 to n - 1 do
    Most := Max(Most, FStats.Weeks[i]);
  ACanvas.Font.Style := [fsBold];
  ACanvas.Font.Color := FText;
  Count := GroupDigits(FStats.Commits);
  CountW := ACanvas.TextWidth(Count);
  ACanvas.TextOut(L - Px(Gap) - CountW, ChartTop, Count);
  ACanvas.TextOut(Px(Pad), ChartTop, FitText(ACanvas, rsStatsAll, L - 2 * Px(Gap) - Px(Pad) - CountW));
  ACanvas.Font.Style := [];
  ACanvas.Font.Color := FDim;
  if n = 0 then
    ACanvas.TextOut(L, ChartTop, rsStatsNoTime);
  if (FStatsWeek >= 0) and (FStatsWeek < n) then
  begin
    WeekX(FStatsWeek, X0, X1);
    Fill(X0 - 1, ChartTop, X1 + 1, ChartBottom, FHover);
  end;
  for i := 0 to n - 1 do
  begin
    if FStats.Weeks[i] = 0 then
      Continue;
    WeekX(i, X0, X1);
    Sum := 0;
    Y := ChartBottom;
    for a := 0 to High(FStats.Authors) do
    begin
      if FStats.Authors[a].Weeks[i] = 0 then
        Continue;
      Inc(Sum, FStats.Authors[a].Weeks[i]);
      RowTop := ChartBottom - Max(1, Round(Sum * (Px(ChartHeight) - 2) / Most));
      if RowTop < Y then
        Fill(X0, RowTop, X1, Y, AuthorColor(a));
      Y := RowTop;
    end;
  end;
  ACanvas.Pen.Color := FLine;
  ACanvas.Line(L, ChartBottom, R, ChartBottom);
  ACanvas.Brush.Style := bsClear;
  if n > 0 then
  begin
    ACanvas.Font.Color := FDim;
    ACanvas.TextOut(Px(Pad), ChartTop + TextH + 4, FitText(ACanvas,
      Format(rsStatsMostWeek, [GroupDigits(Most)]), L - 2 * Px(Gap) - Px(Pad)));
    Part := FormatDateTime(DateFormat, FStats.FirstWeek);
    ACanvas.TextOut(L, ChartBottom + 4, Part);
    if n > 1 then
    begin
      Line := FormatDateTime(DateFormat, FStats.FirstWeek + 7 * (n - 1));
      if R - ACanvas.TextWidth(Line) > L + ACanvas.TextWidth(Part) + Px(Gap) then
        ACanvas.TextOut(R - ACanvas.TextWidth(Line), ChartBottom + 4, Line);
    end;
  end;
  Y := StatsAuthorsTop - Px(Gap) div 2 - Up;
  ACanvas.Pen.Color := FLine;
  ACanvas.Line(Px(Pad) div 2, Y, FRows.Width - Px(Pad) div 2, Y);

  { The authors, only those in view. }
  for a := Max(0, (Clip.Top + Up - StatsAuthorsTop) div Px(RowHeight)) to
    Min(High(FStats.Authors), (Clip.Bottom + Up - StatsAuthorsTop) div Px(RowHeight)) do
  begin
    RowTop := StatsAuthorsTop + a * Px(RowHeight) - Up;
    if a = FStatsAuthor then
    begin
      ACanvas.Pen.Style := psClear;
      ACanvas.Brush.Style := bsSolid;
      ACanvas.Brush.Color := FHover;
      ACanvas.RoundRect(Px(Pad) div 2, RowTop + 1, FRows.Width - Px(Pad) div 2, RowTop + Px(RowHeight) - 1, 8, 8);
      ACanvas.Pen.Style := psSolid;
    end;
    ACanvas.Pen.Style := psClear;
    ACanvas.Brush.Style := bsSolid;
    ACanvas.Brush.Color := AuthorColor(a);
    Y := RowTop + Px(RowHeight) div 2;
    ACanvas.RoundRect(Px(Pad), Y - 5, Px(Pad) + 10, Y + 5, 4, 4);
    ACanvas.Pen.Style := psSolid;
    ACanvas.Brush.Style := bsClear;
    Count := GroupDigits(FStats.Authors[a].Total);
    CountW := ACanvas.TextWidth(Count);
    ACanvas.Font.Color := FDim;
    ACanvas.TextOut(L - Px(Gap) - CountW, Y - TextH div 2, Count);
    ACanvas.Font.Color := FText;
    ACanvas.TextOut(Px(Pad) + 18, Y - TextH div 2, FitText(ACanvas, FStats.Authors[a].Name,
      L - 2 * Px(Gap) - Px(Pad) - 18 - CountW));
    for i := 0 to n - 1 do
      if FStats.Authors[a].Weeks[i] > 0 then
      begin
        WeekX(i, X0, X1);
        Fill(X0, RowTop + Px(RowHeight) - 5 - Max(1, Round(FStats.Authors[a].Weeks[i] *
          (Px(RowHeight) - 10) / FStatsAuthorMax)), X1, RowTop + Px(RowHeight) - 5, AuthorColor(a));
      end;
    ACanvas.Brush.Style := bsClear;
  end;
end;

{ AText cut to fit ARoom with an ellipsis. A subject can be a whole
  paragraph, and measuring is slow, so it is first cut to as many
  characters as could fit at a third of the width of an "n", then the
  longest start that fits is found by halving. }
function TGittanCommitGraph.FitText(ACanvas: TCanvas; const AText: string;
  ARoom: integer): string;
var
  Lo, Hi, Mid, MaxChars: integer;
  S: string;
begin
  if ARoom <= 0 then
    Exit('');
  MaxChars := ARoom div Max(1, ACanvas.TextWidth('n') div 3) + 1;
  if UTF8Length(AText) > MaxChars then
    S := UTF8Copy(AText, 1, MaxChars)
  else
  begin
    S := AText;
    if ACanvas.TextWidth(S) <= ARoom then
      Exit(S);
  end;
  { The longest start of S that fits with the ellipsis: Lo fits, Hi
    does not. }
  Lo := 0;
  Hi := UTF8Length(S) + 1;
  while Hi - Lo > 1 do
  begin
    Mid := (Lo + Hi) div 2;
    if ACanvas.TextWidth(UTF8Copy(S, 1, Mid) + '…') <= ARoom then
      Lo := Mid
    else
      Hi := Mid;
  end;
  if Lo = 0 then
    Result := ''
  else
    Result := TrimRight(UTF8Copy(S, 1, Lo)) + '…';
end;

function TGittanCommitGraph.LabelText(const ALabel: TGittanRefLabel): string;
begin
  Result := ALabel.Name;
  if UTF8Length(Result) > ChipMaxChars then
    Result := UTF8Copy(Result, 1, ChipMaxChars - 1) + '…';
end;

{ The width of a label around its name. }
function TGittanCommitGraph.LabelExtra(const ALabel: TGittanRefLabel): integer;
begin
  Result := 2 * Px(ChipPadX) + (Ord(ALabel.Local) + Ord(ALabel.Remote) +
    Ord(ALabel.Kind = grTag)) * (Px(MarkSize) + Px(MarkGap));
end;

{ The column left of the lanes, as wide as the widest row's labels up to
  a limit, with room after them; 0 when no row has any. }
function TGittanCommitGraph.LabelColumn: integer;
var
  i, j, W, Most, Limit: integer;
begin
  if FLabelWidth >= 0 then
    Exit(FLabelWidth);
  if not FRows.HandleAllocated then
    Exit(0);
  Limit := Min(Px(MaxLabelWidth), FRows.Width div LabelPart);
  Most := 0;
  FRows.Canvas.Font := Font;
  for i := 0 to High(FShown) do
  begin
    W := 0;
    for j := 0 to High(FLabels[FShown[i]]) do
    begin
      if FLabels[FShown[i]][j].Kind = grHead then
        FRows.Canvas.Font.Style := [fsBold]
      else
        FRows.Canvas.Font.Style := [];
      Inc(W, FRows.Canvas.TextWidth(LabelText(FLabels[FShown[i]][j])) +
        LabelExtra(FLabels[FShown[i]][j]) + Px(ChipGap));
    end;
    Most := Max(Most, W);
    if Most >= Limit then
      Break;
  end;
  if Most > 0 then
    Most := Px(Pad) + Min(Most, Limit);
  FLabelWidth := Most;
  Result := Most;
end;

{ The refs of a row, a line each; '' without any. }
function TGittanCommitGraph.LabelHint(ARow: integer): string;
var
  i: integer;
begin
  Result := '';
  if (ARow < 0) or (ARow > High(FShown)) then
    Exit;
  for i := 0 to High(FCommits[FShown[ARow]].Refs) do
  begin
    if Result <> '' then
      Result := Result + LineEnding;
    Result := Result + FCommits[FShown[ARow]].Refs[i].Name;
  end;
end;

{ What the mark of row ARow at AX means, where PaintRow draws it: the
  author's picture or initials name the author and e-mail, the arrow
  says not pushed or not pulled, the shield the signature, the short id
  the whole one (and that it is marked); '' elsewhere. ALeft and ARight
  bound the mark, or the space between two, so the hint is asked again
  past them. }
function TGittanCommitGraph.MarkHint(ARow, AX: integer; out ALeft, ARight: integer): string;
var
  C: TGittanGraphCommit;
  Index, Right, W: integer;
  Cv: TCanvas;

  function Zone(AFrom, ATo: integer; const AText: string): boolean;
  begin
    Result := (AX >= AFrom) and (AX < ATo);
    if not Result then
      Exit;
    ALeft := AFrom;
    ARight := ATo;
    MarkHint := AText;
  end;

begin
  Result := '';
  ALeft := AX;
  ARight := AX + 1;
  if (ARow < 0) or (ARow > High(FShown)) or IsPendingRow(ARow) then
    Exit;
  Index := FShown[ARow];
  C := FCommits[Index];
  Cv := FRows.Canvas;
  Cv.Font := Font;
  Right := FRows.Width - Px(Pad) - Px(ScrollRoom);
  W := Cv.TextWidth(StringOfChar('0', FIdChars));
  if (FMarked <> '') and (C.Hash = FMarked) then
  begin
    if Zone(Right - W, Right + Px(Gap), C.Hash + LineEnding + rsGraphHintMarked) then
      Exit;
  end
  else if Zone(Right - W, Right + Px(Gap), C.Hash) then
    Exit;
  Dec(Right, W + 4);
  W := Cv.TextWidth('↑');
  if C.Unpushed and Zone(Right - W - Px(Gap) div 2, Right, rsGraphHintUnpushed) then
    Exit;
  if C.Unpulled and Zone(Right - W - Px(Gap) div 2, Right, rsGraphHintUnpulled) then
    Exit;
  Dec(Right, W + Px(Gap) + Px(Gap) div 2);
  if FAnySigned then
  begin
    if (FSigns[Index].State <> ssNone) and Zone(Right - Px(ShieldSize) - Px(Gap) div 4,
      Right + Px(Gap) div 4, SignatureText(FSigns[Index])) then
      Exit;
    Dec(Right, Px(ShieldSize) + Px(Gap) div 2);
  end;
  if not C.Stash and ((PictureOf(Index) <> nil) or (FInitials[Index] <> '')) then
    if C.AuthorEmail <> '' then
      Zone(GraphRight, GraphRight + Px(DiscSize), C.Author + ' <' + C.AuthorEmail + '>')
    else
      Zone(GraphRight, GraphRight + Px(DiscSize), C.Author);
end;

{ The labels of a commit in their column: a branch in its lane's color
  (the accent in a flat list, whose lanes mean nothing), filled with it
  when HEAD is on it and tinted otherwise, fainter for one only on a
  remote; tags in the tag color, a bisect's marks red for bad, green for
  good and dim for skip. The first is cut to fit, those there is no room
  for become a count. Returns where they end, 0 without any. }
function TGittanCommitGraph.PaintRefs(ACanvas: TCanvas; AIndex, ACenterY: integer): integer;
var
  i, X, W, H, TextH, Limit, Rest: integer;
  LabelName: string;
  Hue, Fill, Ink: TColor;
  Refs: TGittanRefLabels;

  procedure Pill(AWidth: integer; AFill: TColor);
  begin
    SmoothRoundRect(ACanvas, Rect(X, ACenterY - H div 2, X + AWidth, ACenterY - H div 2 + H),
      H, AFill, GetCanvasScaleFactor);
    ACanvas.Brush.Style := bsClear;
  end;

  procedure Mark(AMark: TGittanRefMark; var AX: integer);
  begin
    PaintRefMark(ACanvas, AX, ACenterY - Px(MarkSize) div 2, Px(MarkSize), AMark, Ink,
      GetCanvasScaleFactor);
    Inc(AX, Px(MarkSize) + Px(MarkGap));
  end;

  procedure Names;
  var
    TextX: integer;
  begin
    TextX := X + Px(ChipPadX);
    if Refs[i].Kind = grTag then
      Mark(rmTag, TextX);
    ACanvas.Brush.Style := bsClear;
    ACanvas.Font.Color := Ink;
    ACanvas.TextOut(TextX, ACenterY - TextH div 2, LabelName);
    Inc(TextX, ACanvas.TextWidth(LabelName) + Px(MarkGap));
    if Refs[i].Local then
      Mark(rmLocal, TextX);
    if Refs[i].Remote then
      Mark(rmRemote, TextX);
  end;

begin
  Result := 0;
  Refs := FLabels[AIndex];
  if AIndex <= High(FLabelSpans) then
    SetLength(FLabelSpans[AIndex], 0);
  if Length(Refs) = 0 then
    Exit;
  ACanvas.Font := Font;
  TextH := ACanvas.TextHeight('Xg');
  H := TextH + 4;
  X := Px(Pad);
  Limit := LabelColumn - Px(ChipGap);
  i := 0;
  while i <= High(Refs) do
  begin
    { Room for the count of those after this one. }
    ACanvas.Font.Style := [];
    Rest := 0;
    if i < High(Refs) then
      Rest := Px(ChipGap) + ACanvas.TextWidth('+' + IntToStr(High(Refs) - i)) + 2 * Px(ChipPadX);
    if Refs[i].Kind = grHead then
      ACanvas.Font.Style := [fsBold];
    LabelName := LabelText(Refs[i]);
    if X + ACanvas.TextWidth(LabelName) + LabelExtra(Refs[i]) + Rest > Limit then
    begin
      if i > 0 then
        Break;
      LabelName := FitText(ACanvas, LabelName, Limit - Rest - X - LabelExtra(Refs[i]));
      if LabelName = '' then
        Break;
    end;
    W := ACanvas.TextWidth(LabelName) + LabelExtra(Refs[i]);
    case Refs[i].Kind of
      grTag: Hue := FTag;
      grBisect:
        if Refs[i].Name = 'bad' then
          Hue := RGBToColor(214, 76, 76)
        else if Refs[i].Name = 'good' then
          Hue := RGBToColor(56, 158, 92)
        else
          Hue := FDim;
      else
        if not Flat then
          Hue := LaneColor(FCommits[AIndex].Color)
        else if Refs[i].Kind = grRemote then
          Hue := FDim
        else
          Hue := FAccent;
    end;
    Ink := FText;
    if Refs[i].Kind = grHead then
    begin
      Fill := Hue;
      Ink := InkOn(Hue);
    end
    else if Refs[i].Kind = grRemote then
      Fill := MixColor(FBack, Hue, 0.18)
    else
      Fill := MixColor(FBack, Hue, 0.35);
    Pill(W, Fill);
    Names;
    if AIndex <= High(FLabelSpans) then
    begin
      SetLength(FLabelSpans[AIndex], i + 1);
      FLabelSpans[AIndex][i] := Point(X, X + W);
    end;
    Inc(X, W + Px(ChipGap));
    Inc(i);
  end;
  if i <= High(Refs) then
  begin
    ACanvas.Font.Style := [];
    LabelName := '+' + IntToStr(Length(Refs) - i);
    W := ACanvas.TextWidth(LabelName) + 2 * Px(ChipPadX);
    Pill(W, MixColor(FBack, FDim, 0.3));
    ACanvas.Font.Color := FText;
    ACanvas.TextOut(X + Px(ChipPadX), ACenterY - TextH div 2, LabelName);
    Inc(X, W + Px(ChipGap));
  end;
  Result := X - Px(ChipGap);
end;

{ The row of the uncommitted changes: a dashed ring, and how many files
  go into the commit and are left out of it, or how many there are. }
procedure TGittanCommitGraph.PaintPending(ACanvas: TCanvas; ACenterY: integer);
var
  X, TextH: integer;

  procedure Count(const AText: string; AColor: TColor);
  var
    W, H: integer;
  begin
    W := ACanvas.TextWidth(AText) + 2 * Px(ChipPadX);
    H := TextH + 4;
    if X + W > FRows.Width - Px(Pad) then
      Exit;
    SmoothRoundRect(ACanvas, Rect(X, ACenterY - H div 2, X + W, ACenterY - H div 2 + H), H,
      MixColor(FBack, AColor, 0.3), GetCanvasScaleFactor);
    ACanvas.Brush.Style := bsClear;
    ACanvas.Font.Color := FText;
    ACanvas.TextOut(X + Px(ChipPadX), ACenterY - TextH div 2, AText);
    Inc(X, W + Px(ChipGap));
  end;

begin
  { The dashed line ends at the ring. }
  SmoothEllipse(ACanvas, Rect(LaneX(0) - Px(HeadRadius), ACenterY - Px(HeadRadius),
    LaneX(0) + Px(HeadRadius), ACenterY + Px(HeadRadius)), FBack, GetCanvasScaleFactor);
  SmoothDashRing(ACanvas, LaneX(0), ACenterY, Px(HeadRadius), 1.5, FDim, GetCanvasScaleFactor);
  ACanvas.Font := Font;
  TextH := ACanvas.TextHeight('Xg');
  X := GraphRight;
  ACanvas.Brush.Style := bsClear;
  ACanvas.Font.Color := FText;
  ACanvas.TextOut(X, ACenterY - TextH div 2, rsGraphUncommitted);
  Inc(X, ACanvas.TextWidth(rsGraphUncommitted) + Px(Gap));
  if FPendingIncluded >= 0 then
  begin
    if FPendingIncluded > 0 then
      Count(Format(rsGraphIncluded, [FPendingIncluded]), FOk);
    if FPendingFiles > FPendingIncluded then
      Count(Format(rsGraphLeftOut, [FPendingFiles - FPendingIncluded]), FTag);
  end
  else if FPendingFiles = 1 then
    Count(rsGraphOneFile, FTag)
  else
    Count(Format(rsGraphFiles, [FPendingFiles]), FTag);
end;

end.
