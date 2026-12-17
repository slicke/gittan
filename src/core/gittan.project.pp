unit gittan.project;

{** The kinds of project a repository can be, and what Gittan shows of
  them. A kind is a driver: a class in a unit of its own under src/proj
  (gittan.proj.lazarus, gittan.proj.node, gittan.proj.rust,
  gittan.proj.go, gittan.proj.python) that registers itself as it
  loads, as a forge does. Each driver says whether the files at a root
  make the repository one of its kind (Identify), which commands its
  tools offer (the Commands page lists them under the kind's name), and
  what its section of the Project page holds (Section): the page paints
  whatever blocks a driver gives it, facts, tables, checks and notes,
  so a driver shows what only its kind has (Lazarus its build modes and
  where each package comes from, Go its module and replace lines).

  This unit holds the base class, the registry, the page's model and
  the helpers that build it, the dependency comparison every driver
  with a manifest shares (StandardSection), and the context a driver
  reads git through (TGittanProjectContext; TGittanGitProjectContext
  asks the real git). Nothing here needs the LCL; tested in
  tests/testproject.pp, each driver in tests/testproj<kind>.pp. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, gittan.manifest, gittan.submodules;

type
  {** A command of a kind's tools: its name on the tile and the shell
    line that runs it, in a terminal when it keeps running. }
  TGittanProjectCommand = record
    Name: string;
    Command: string;
    Terminal: boolean;
  end;
  TGittanProjectCommands = array of TGittanProjectCommand;

  {** Something a kind warns about: the text, the path it is about
    (relative to the root, '' when it is about no file) and the pattern
    that would put the path in .gitignore ('' when ignoring is not the
    answer). }
  TGittanProjectCheck = record
    Text, Path, IgnorePattern: string;
  end;
  TGittanProjectChecks = array of TGittanProjectCheck;

  {** How the page paints a cell: plain text, dimmed, bold, in the link
    color, in the ok, warning or error color, as a button (with a
    Command; the page runs it as the Commands page would), or as a
    badge: the text on a rounded fill. }
  TGittanProjectStyle = (psText, psDim, psStrong, psLink, psOk, psWarn, psError, psButton,
    psBadge);

  {** A cell of a table or a fact's value. Url makes it a link that
    opens in the browser, Command a button that runs the shell line
    under the name CommandName, Submodule (its path) one that shows
    that submodule, with the commits since SinceCommit when it is set;
    Hint is the tooltip. }
  TGittanProjectCell = record
    Text, Hint, Url, Command, CommandName: string;
    Submodule, SinceCommit: string;
    Style: TGittanProjectStyle;
  end;
  TGittanProjectCells = array of TGittanProjectCell;

  {** A row of a table: its cells under the columns, or, when Heading is
    set, a subheading over the rows that follow. }
  TGittanProjectRow = record
    Cells: TGittanProjectCells;
    Heading: string;
  end;
  TGittanProjectRows = array of TGittanProjectRow;

  {** What a block is: facts (a label and a value per row, the label
    dimmed), a line (the cells of its rows after each other, a dot
    between them), a table (its columns as headers when Columns is set;
    a column with nothing in any row is left out), the checks in a card,
    or a dim note. }
  TGittanProjectBlockKind = (pbFacts, pbLine, pbTable, pbChecks, pbNote);

  TGittanProjectBlock = record
    Kind: TGittanProjectBlockKind;
    {** Painted as a subheading over the block, '' for none. }
    Title: string;
    Columns: TStringArray;
    Rows: TGittanProjectRows;
    Checks: TGittanProjectChecks;
    Text: string;
  end;
  TGittanProjectBlocks = array of TGittanProjectBlock;

  TGittanProjectKind = class;
  TGittanProjectKindClass = class of TGittanProjectKind;

  {** One kind's section of the Project page: its heading (the name, a
    detail after it, a state at the right end in its style) and its
    blocks. }
  TGittanProjectSection = record
    Kind: TGittanProjectKindClass;
    Name, Detail, State: string;
    StateStyle: TGittanProjectStyle;
    Blocks: TGittanProjectBlocks;
  end;
  TGittanProjectSections = array of TGittanProjectSection;

  { TGittanProjectContext }

  {** What a driver may ask of git while it builds its section: the
    root, the tag the page compares with (Since, '' for none), the files
    git tracks, a file's text at the tag, a submodule's commit at a
    ref, the submodules. The base answers from what it was given and
    nothing for the rest, which the tests use; TGittanGitProjectContext
    asks git. }
  TGittanProjectContext = class
  private
    FRoot, FSince: string;
    FTracked: TStringList;
    FRemotes: TGittanSubmoduleInfos;
  public
    {** ATracked is copied, sorted; nil for none. }
    constructor Create(const ARoot, ASince: string; ATracked: TStrings);
    destructor Destroy; override;
    {** The text of APath (from the root, "/") at Since; '' when there is
      no Since or the file was not there. }
    function ReadAt(const APath: string): string; virtual;
    {** The commit the submodule at APath records at ARef ('' for
      HEAD); '' when it is no submodule there. }
    function GitlinkAt(const APath, ARef: string): string; virtual;
    {** A name for ACommit of the submodule at APath: its tag, or
      tag-n-gHASH, else the short hash. }
    function Describe(const APath, ACommit: string): string; virtual;
    {** How many commits ATo has past AOld in the submodule at APath, and
      how many of AOld's it lacks; false when that cannot be told. }
    function CountMoved(const APath, AOld, ATo: string; out AAdded, ARemoved: integer): boolean;
      virtual;
    {** What the remote of the submodule at APath was found to hold
      (Remotes); its State is smUnknown when it was not asked. }
    function RemoteOf(const APath: string): TGittanSubmoduleInfo;
    {** The submodules of the repository, with the commits the index
      records. }
    function Submodules: TGittanSubmodules; virtual;
    {** Whether git tracks APath. }
    function IsTracked(const APath: string): boolean;
    {** Whether git tracks a path that starts with APrefix, the first
      such in AFirst. }
    function TrackedUnder(const APrefix: string; out AFirst: string): boolean;
    {** The first tracked path with the extension AExt, ''. }
    function TrackedWithExt(const AExt: string): string;
    property Root: string read FRoot;
    property Since: string read FSince;
    property Tracked: TStringList read FTracked;
    {** What the submodules' remotes hold, as the one who makes the
      context knows it: a driver never asks the network. }
    property Remotes: TGittanSubmoduleInfos read FRemotes write FRemotes;
  end;

  { TGittanGitProjectContext }

  {** The context of a real repository: Since is the tag nearest HEAD
    (git describe --tags --abbrev=0: the closest reachable one, not the
    newest by version), the tracked files git ls-files, the files at
    the tag git cat-file. }
  TGittanGitProjectContext = class(TGittanProjectContext)
  private
    FSubmodules: TGittanSubmodules;
    FSubmodulesRead: boolean;
  public
    constructor Create(const ARoot: string);
    function ReadAt(const APath: string): string; override;
    function GitlinkAt(const APath, ARef: string): string; override;
    function Describe(const APath, ACommit: string): string; override;
    function CountMoved(const APath, AOld, ATo: string; out AAdded, ARemoved: integer): boolean;
      override;
    function Submodules: TGittanSubmodules; override;
  end;

  { TGittanProjectKind }

  {** One kind of project, a driver. Every method reads files at most
    and asks git only through the context, never the network, since the
    kinds are asked on every snapshot. Only Name and Identify are
    required; the rest have a default of nothing. }
  TGittanProjectKind = class
  public
    {** How the interface names it: "Rust", "Go". Short and stable, as
      the commands file and the settings name a kind by it. }
    class function Name: string; virtual; abstract;
    {** Whether the files at ARoot make the repository one of this kind,
      with the file that tells it in AManifest, as the page shows it
      ("Cargo.toml", "Gittan.lpi"). }
    class function Identify(const ARoot: string; out AManifest: string): boolean;
      virtual; abstract;
    {** The commands the kind's tools offer for the repository at
      ARoot. }
    class function Commands(const ARoot: string): TGittanProjectCommands; virtual;
    {** The file at ARoot that lists the dependencies, from the root;
      '' when the kind lists none. }
    class function DependencyFile(const ARoot: string): string; virtual;
    {** The lock file at ARoot with the resolved versions; ''. }
    class function LockFile(const ARoot: string): string; virtual;
    {** Every name the dependency file and the lock file may have, the
      one preferred first, so the files at Since are read under the
      names they had there; none when there is only the one
      DependencyFile and LockFile give. }
    class function DependencyFileNames: TStringArray; virtual;
    class function LockFileNames: TStringArray; virtual;
    {** The dependencies the dependency file's text asks for. }
    class function Dependencies(const AText: string): TGittanDependencies; virtual;
    {** The packages the text of the lock file AName resolved. }
    class function Locked(const AName, AText: string): TGittanDependencies; virtual;
    {** What two names of a package are compared by: the name as it is,
      Python's normalized (PyYAML and pyyaml, typing_extensions and
      typing-extensions are one package). }
    class function NameKey(const AName: string): string; virtual;
    {** Whether the manifest's ranges are SemVer's (npm, Cargo), where
      a partial version with <= or > stands for all of its versions:
      <=1.2 is below 1.3.0, >1.2 from 1.3.0. False: Python's, where 1.2
      is 1.2.0. }
    class function SemverRanges: boolean; virtual;
    {** The project's own version from the dependency file's text. }
    class function Version(const AText: string): string; virtual;
    {** The page of the package AName on the kind's registry; ''. }
    class function PackageUrl(const AName: string): string; virtual;
    {** What is worth a warning. }
    class function Checks(AContext: TGittanProjectContext): TGittanProjectChecks; virtual;
    {** The kind's section of the Project page. The default is
      StandardSection; a driver overrides it to show what its kind has
      beyond dependencies, building on StandardSection or not. }
    class function Section(AContext: TGittanProjectContext;
      const AManifest: string): TGittanProjectSection; virtual;
    {** The section every driver with a manifest can have: the heading
      (the manifest, the version, the count of dependencies, how many
      changed since the tag), the dependencies table and the checks. }
    class function StandardSection(AContext: TGittanProjectContext;
      const AManifest: string): TGittanProjectSection;
  end;

  {** A kind found or chosen at a root, with the file that told it ('',
    for a kind chosen with no file). }
  TGittanProject = record
    Kind: TGittanProjectKindClass;
    Name: string;
    Manifest: string;
  end;
  TGittanProjects = array of TGittanProject;
  TGittanProjectKindClasses = array of TGittanProjectKindClass;

  {** How a dependency differs between two versions of the files. }
  TGittanDependencyChangeKind = (dcAdded, dcRemoved, dcChanged);

  TGittanDependencyChange = record
    Name, Group: string;
    {** The versions as shown: the resolved one when there is one, else
      the one asked for. }
    OldVersion, NewVersion: string;
    Kind: TGittanDependencyChangeKind;
  end;
  TGittanDependencyChanges = array of TGittanDependencyChange;

{** Adds a kind to those DetectProjects asks, in the order registered. }
procedure RegisterProjectKind(AClass: TGittanProjectKindClass);

{** The kinds registered, in that order. }
function ProjectKinds: TGittanProjectKindClasses;

{** The kind named AName, whatever the case; nil for none. }
function ProjectKindByName(const AName: string): TGittanProjectKindClass;

{** Every registered kind that identifies the repository at ARoot, in
  the order registered, each with its manifest. }
function DetectProjects(const ARoot: string): TGittanProjects;

{** The kinds of ANames ("rust", "go"), in the registered order, each
  once, with the manifest its Identify gives at ARoot ('' when it does
  not identify it); an unknown name is skipped. }
function ProjectsNamed(const ARoot: string; const ANames: array of string): TGittanProjects;

{** The names of a choice as written ("rust, go"; commas or spaces),
  "none" left out. }
function SplitProjectChoice(const AValue: string): TStringArray;

{** A command as a kind returns it. }
function ProjectCommand(const AName, ACommand: string; ATerminal: boolean = False):
  TGittanProjectCommand;
procedure AddProjectCommand(var ACommands: TGittanProjectCommands;
  const ACommand: TGittanProjectCommand);

{** A check as a kind returns it. }
function ProjectCheck(const AText, APath: string; const AIgnorePattern: string = ''):
  TGittanProjectCheck;
procedure AddProjectCheck(var AChecks: TGittanProjectChecks; const ACheck: TGittanProjectCheck);

{** The page's model. }
function ProjectCell(const AText: string; AStyle: TGittanProjectStyle = psText;
  const AHint: string = ''; const AUrl: string = ''): TGittanProjectCell;
function ProjectButton(const AText, ACommandName, ACommand: string;
  const AHint: string = ''): TGittanProjectCell;
function ProjectRow(const ACells: array of TGittanProjectCell): TGittanProjectRow;
function ProjectHeadingRow(const AHeading: string): TGittanProjectRow;
function ProjectBlock(AKind: TGittanProjectBlockKind; const ATitle: string = ''):
  TGittanProjectBlock;
procedure AddRow(var ABlock: TGittanProjectBlock; const ARow: TGittanProjectRow);
{** A fact: ALabel dimmed, AValue in AStyle; nothing when AValue is ''. }
procedure AddFact(var ABlock: TGittanProjectBlock; const ALabel, AValue: string;
  AStyle: TGittanProjectStyle = psText; const AUrl: string = '');
{** Adds ABlock, unless it is empty (no rows, no checks, no text). }
procedure AddBlock(var ASection: TGittanProjectSection; const ABlock: TGittanProjectBlock);
{** A note block with AText. }
function ProjectNote(const AText: string): TGittanProjectBlock;
{** The checks as a block. }
function ChecksBlock(const AChecks: TGittanProjectChecks): TGittanProjectBlock;

{** The version of a dependency as shown: the resolved one when the
  lock file has it, else what the manifest asks for. }
function DependencyShown(const ADependency: TGittanDependency): string;

{** Fills each dependency's Resolved from the locked packages of the
  same name (its Package when it has one), as AKind's NameKey compares
  them (as they are without a kind). }
procedure ResolveDependencies(var ADependencies: TGittanDependencies;
  const ALocked: TGittanDependencies; AKind: TGittanProjectKindClass = nil);

{** How ANew's dependencies differ from AOld's, by name and group: the
  ones added and changed in ANew's order, then the ones removed. One
  locked on one side alone is compared by what is asked for. }
function DependencyChanges(const AOld, ANew: TGittanDependencies;
  AKind: TGittanProjectKindClass = nil): TGittanDependencyChanges;

{** The dependencies of AKind at the context's root, resolved by the
  lock file, and how they differ from those at Since (none without a
  Since). False when the kind has no dependency file. }
function ReadDependencies(AKind: TGittanProjectKindClass; AContext: TGittanProjectContext;
  out ADependencies: TGittanDependencies; out AChanges: TGittanDependencyChanges): boolean;

{** Whether the lock file's AResolved is past the version AAsked names:
  4.21.2 for "^4.17.0". Only for a single constraint with a floor ("^",
  "~", "~=", ">=", "=", "==" or none before a version); a range, a
  wildcard, a tag or a URL names no one version to be past. }
function ResolvedPastAsked(const AAsked, AResolved: string; ASemver: boolean): boolean;

{** The table of dependencies: the name (a link to the registry), what
  is asked for, what is resolved (a badge when it is past what is asked
  for, ResolvedPastAsked), and the change since the tag;
  the groups under subheadings, the removed ones at their group's end. }
function DependencyTable(AKind: TGittanProjectKindClass; const ASince: string;
  const ADependencies: TGittanDependencies; const AChanges: TGittanDependencyChanges):
  TGittanProjectBlock;

{** How the page names a dependency group: Development for dev, and so
  on; another as it is, with a capital. }
function GroupTitle(const AGroup: string): string;

{** The sections of the page for AProjects: each kind's Section, or its
  StandardSection when it was picked with no manifest. }
function ProjectSections(const AProjects: TGittanProjects;
  AContext: TGittanProjectContext): TGittanProjectSections;

{ Helpers the drivers share. }

{** ARoot + AName. }
function RootFile(const ARoot, AName: string): string;
function HasFile(const ARoot, AName: string): boolean;
function HasDir(const ARoot, AName: string): boolean;
{** The text of the file AName at ARoot, '' without it. }
function TextOf(const ARoot, AName: string): string;
{** The files at ARoot whose name ends with AExt, by name. }
function FilesWithExt(const ARoot, AExt: string): TStringArray;
{** A name for the shell: quoted when it has a space or a character
  the shell reads, in single quotes for sh (a quote in it as '\''), in
  double quotes on Windows. }
function ShellName(const AName: string): string;
{** The note of a kind picked by hand whose file AFileName is not there. }
function PickedNoFileNote(const AFileName: string): TGittanProjectBlock;
{** Whether a name a repository's file gives can go on a command line
  through ShellName as itself. Not one that starts with - or @, which a
  tool takes for an option (fpc for a file of them), with a control
  character (a line feed starts a second command in sh, a NUL ends the
  line on Windows) or with a \, which fish, the login shell of some,
  reads inside single quotes; on Windows not with a " or a % either,
  which cmd reads inside its quotes. }
function PlainName(const AName: string): boolean;
{** A button that runs ACommandLine, or an empty cell when AName, which
  goes on it, is no PlainName. }
function ProjectNameButton(const AName, AText, ACommandName,
  ACommandLine: string): TGittanProjectCell;

implementation

uses
  gittan.git, gittan.textfile;

resourcestring
  rsChangesSince = '%d changed since %s';
  rsOneChangeSince = '1 changed since %s';
  rsNoChangesSince = 'no changes since %s';
  rsDependencies = '%d dependencies';
  rsOneDependency = '1 dependency';
  rsNoDependencies = 'No dependencies in %s.';
  rsPickedNoFile = 'Picked by hand, but there is no %s at the root.';
  rsPicked = 'picked';
  rsAdded = 'added';
  rsRemoved = 'removed';
  rsChangedHint = '%s was %s at %s';
  rsAddedHint = '%s is new since %s';
  rsPastAskedHint = '%s is locked at %s, past the %s asked for';
  rsRemovedHint = '%s was %s at %s and is gone';
  rsGroupDev = 'Development';
  rsGroupBuild = 'Build';
  rsGroupPeer = 'Peer';
  rsGroupOptional = 'Optional';
  rsGroupIndirect = 'Indirect';

var
  GKinds: TGittanProjectKindClasses;

{ ---------------------------------------------------------------------------
  The registry
  --------------------------------------------------------------------------- }

procedure RegisterProjectKind(AClass: TGittanProjectKindClass);
var
  i: integer;
begin
  for i := 0 to High(GKinds) do
    if GKinds[i] = AClass then
      Exit;
  SetLength(GKinds, Length(GKinds) + 1);
  GKinds[High(GKinds)] := AClass;
end;

function ProjectKinds: TGittanProjectKindClasses;
begin
  Result := Copy(GKinds);
end;

function ProjectKindByName(const AName: string): TGittanProjectKindClass;
var
  i: integer;
begin
  for i := 0 to High(GKinds) do
    if SameText(GKinds[i].Name, Trim(AName)) then
      Exit(GKinds[i]);
  Result := nil;
end;

function DetectProjects(const ARoot: string): TGittanProjects;
var
  i: integer;
  Manifest: string;
begin
  Result := nil;
  if (ARoot = '') or not DirectoryExists(ARoot) then
    Exit;
  for i := 0 to High(GKinds) do
    if GKinds[i].Identify(ARoot, Manifest) then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)].Kind := GKinds[i];
      Result[High(Result)].Name := GKinds[i].Name;
      Result[High(Result)].Manifest := Manifest;
    end;
end;

function ProjectsNamed(const ARoot: string; const ANames: array of string): TGittanProjects;
var
  i, j: integer;
  Wanted: boolean;
  Manifest: string;
begin
  Result := nil;
  for i := 0 to High(GKinds) do
  begin
    Wanted := False;
    for j := 0 to High(ANames) do
      if SameText(Trim(ANames[j]), GKinds[i].Name) then
        Wanted := True;
    if not Wanted then
      Continue;
    if (ARoot = '') or not DirectoryExists(ARoot) or
      not GKinds[i].Identify(ARoot, Manifest) then
      Manifest := '';
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)].Kind := GKinds[i];
    Result[High(Result)].Name := GKinds[i].Name;
    Result[High(Result)].Manifest := Manifest;
  end;
end;

function SplitProjectChoice(const AValue: string): TStringArray;
var
  Parts: TStringArray;
  i: integer;
begin
  Result := nil;
  Parts := AValue.Split([',', ' ', ';'], TStringSplitOptions.ExcludeEmpty);
  for i := 0 to High(Parts) do
    if not SameText(Parts[i], 'none') then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := Parts[i];
    end;
end;

function ProjectCommand(const AName, ACommand: string; ATerminal: boolean): TGittanProjectCommand;
begin
  Result.Name := AName;
  Result.Command := ACommand;
  Result.Terminal := ATerminal;
end;

procedure AddProjectCommand(var ACommands: TGittanProjectCommands;
  const ACommand: TGittanProjectCommand);
begin
  SetLength(ACommands, Length(ACommands) + 1);
  ACommands[High(ACommands)] := ACommand;
end;

function ProjectCheck(const AText, APath: string; const AIgnorePattern: string):
  TGittanProjectCheck;
begin
  Result.Text := AText;
  Result.Path := APath;
  Result.IgnorePattern := AIgnorePattern;
end;

procedure AddProjectCheck(var AChecks: TGittanProjectChecks; const ACheck: TGittanProjectCheck);
begin
  SetLength(AChecks, Length(AChecks) + 1);
  AChecks[High(AChecks)] := ACheck;
end;

{ ---------------------------------------------------------------------------
  The page's model
  --------------------------------------------------------------------------- }

function ProjectCell(const AText: string; AStyle: TGittanProjectStyle; const AHint: string;
  const AUrl: string): TGittanProjectCell;
begin
  Result := Default(TGittanProjectCell);
  Result.Text := AText;
  Result.Style := AStyle;
  Result.Hint := AHint;
  Result.Url := AUrl;
end;

function ProjectButton(const AText, ACommandName, ACommand: string;
  const AHint: string): TGittanProjectCell;
begin
  Result := Default(TGittanProjectCell);
  Result.Text := AText;
  Result.Style := psButton;
  Result.CommandName := ACommandName;
  Result.Command := ACommand;
  if AHint <> '' then
    Result.Hint := AHint
  else
    Result.Hint := ACommand;
end;

function ProjectRow(const ACells: array of TGittanProjectCell): TGittanProjectRow;
var
  i: integer;
begin
  Result := Default(TGittanProjectRow);
  SetLength(Result.Cells, Length(ACells));
  for i := 0 to High(ACells) do
    Result.Cells[i] := ACells[i];
end;

function ProjectHeadingRow(const AHeading: string): TGittanProjectRow;
begin
  Result := Default(TGittanProjectRow);
  Result.Heading := AHeading;
end;

function ProjectBlock(AKind: TGittanProjectBlockKind; const ATitle: string): TGittanProjectBlock;
begin
  Result := Default(TGittanProjectBlock);
  Result.Kind := AKind;
  Result.Title := ATitle;
end;

procedure AddRow(var ABlock: TGittanProjectBlock; const ARow: TGittanProjectRow);
begin
  SetLength(ABlock.Rows, Length(ABlock.Rows) + 1);
  ABlock.Rows[High(ABlock.Rows)] := ARow;
end;

procedure AddFact(var ABlock: TGittanProjectBlock; const ALabel, AValue: string;
  AStyle: TGittanProjectStyle; const AUrl: string);
begin
  if AValue = '' then
    Exit;
  AddRow(ABlock, ProjectRow([ProjectCell(ALabel, psDim), ProjectCell(AValue, AStyle, AUrl, AUrl)]));
end;

procedure AddBlock(var ASection: TGittanProjectSection; const ABlock: TGittanProjectBlock);
begin
  case ABlock.Kind of
    pbFacts, pbLine, pbTable:
      if Length(ABlock.Rows) = 0 then
        Exit;
    pbChecks:
      if Length(ABlock.Checks) = 0 then
        Exit;
    pbNote:
      if ABlock.Text = '' then
        Exit;
  end;
  SetLength(ASection.Blocks, Length(ASection.Blocks) + 1);
  ASection.Blocks[High(ASection.Blocks)] := ABlock;
end;

function ProjectNote(const AText: string): TGittanProjectBlock;
begin
  Result := ProjectBlock(pbNote);
  Result.Text := AText;
end;

function ChecksBlock(const AChecks: TGittanProjectChecks): TGittanProjectBlock;
begin
  Result := ProjectBlock(pbChecks);
  Result.Checks := AChecks;
end;

{ ---------------------------------------------------------------------------
  Dependencies
  --------------------------------------------------------------------------- }

function DependencyShown(const ADependency: TGittanDependency): string;
begin
  if ADependency.Resolved <> '' then
    Result := ADependency.Resolved
  else
    Result := ADependency.Version;
end;

{ The numbers of a version: 1, 2, 3 of "1.2.3-beta"; a part that does
  not start with a digit ends them ("1.x" is 1). }
function VersionParts(const AVersion: string): TStringArray;
var
  Parts: TStringArray;
  i, k: integer;
begin
  Result := nil;
  Parts := AVersion.Split(['.']);
  for i := 0 to High(Parts) do
  begin
    k := 1;
    while (k <= Length(Parts[i])) and (Parts[i][k] in ['0'..'9']) do
      Inc(k);
    if k = 1 then
      Break;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := Copy(Parts[i], 1, k - 1);
    if k <= Length(Parts[i]) then
      Break;
  end;
end;

{ What follows the numbers of AVersion, in lower case, without the
  separator before it: "post1" of "1.4.post1". }
function VersionSuffix(const AVersion: string): string;
var
  i: integer;
begin
  i := 1;
  if (i <= Length(AVersion)) and (AVersion[i] in ['v', 'V']) then
    Inc(i);
  while (i <= Length(AVersion)) and (AVersion[i] in ['0'..'9', '.', '*', 'x', 'X']) do
    Inc(i);
  Result := LowerCase(Copy(AVersion, i, MaxInt));
  while (Result <> '') and (Result[1] in ['.', '-', '_']) do
    Delete(Result, 1, 1);
end;

{ Whether AVersion is a Python post-release, "1.4.post1" or "1.4post1":
  after the release with the same numbers. Not "1.4.0-post1", which in
  SemVer (npm, Cargo) is a pre-release of 1.4.0. }
function IsPostRelease(const AVersion: string): boolean;
var
  i: integer;
begin
  i := 1;
  if (i <= Length(AVersion)) and (AVersion[i] in ['v', 'V']) then
    Inc(i);
  while (i <= Length(AVersion)) and (AVersion[i] in ['0'..'9', '.']) do
    Inc(i);
  { The dot before "post" is taken with the numbers above. }
  Result := (i <= Length(AVersion)) and (AVersion[i] <> '-') and
    (Copy(VersionSuffix(AVersion), 1, 4) = 'post');
end;

{ Whether AVersion is a pre-release: something after its numbers, as
  "1.2.3-beta" or Python's "1.2rc1"; it comes before the release itself.
  Build metadata after "+" is not one, nor a wildcard or a post-release. }
function IsPreRelease(const AVersion: string): boolean;
var
  i: integer;
begin
  if IsPostRelease(AVersion) then
    Exit(False);
  i := 1;
  if (i <= Length(AVersion)) and (AVersion[i] in ['v', 'V']) then
    Inc(i);
  { A wildcard, as in 1.4.* or 1.x, is no pre-release either. }
  while (i <= Length(AVersion)) and (AVersion[i] in ['0'..'9', '.', '*', 'x', 'X']) do
    Inc(i);
  Result := (i <= Length(AVersion)) and (AVersion[i] <> '+');
end;

{ -1, 0 or 1 as the version A is below, equal to or above B, by their
  numbers, a missing one counted as 0. }
function CompareVersionParts(const A, B: TStringArray): integer;
var
  i, Last: integer;
  X, Y: int64;
begin
  Last := High(A);
  if High(B) > Last then
    Last := High(B);
  for i := 0 to Last do
  begin
    X := 0;
    Y := 0;
    if i <= High(A) then
      X := StrToInt64Def(A[i], 0);
    if i <= High(B) then
      Y := StrToInt64Def(B[i], 0);
    if X < Y then
      Exit(-1);
    if X > Y then
      Exit(1);
  end;
  Result := 0;
end;

{ -1 for a pre-release, 0 for the release, 1 for a post-release. }
function VersionRank(const AVersion: string): integer;
begin
  if IsPreRelease(AVersion) then
    Result := -1
  else if IsPostRelease(AVersion) then
    Result := 1
  else
    Result := 0;
end;

{ The parts of a suffix (VersionSuffix), without its local label or
  build metadata: "beta", "2" of "beta.2", "rc", "1" of Python's "rc1".
  SemVer's identifiers are split at dots alone: "beta2" is one. }
function SuffixParts(const ASuffix: string; ASemver: boolean): TStringArray;
var
  S, Part: string;
  i: integer;

  procedure Add;
  begin
    if Part <> '' then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := Part;
    end;
    Part := '';
  end;

begin
  Result := nil;
  S := ASuffix;
  if Pos('+', S) > 0 then
    S := Copy(S, 1, Pos('+', S) - 1);
  Part := '';
  for i := 1 to Length(S) do
    if (S[i] = '.') or (not ASemver and (S[i] in ['-', '_'])) then
      Add
    else
    begin
      { A number and a word written together are two parts. }
      if not ASemver and (Part <> '') and
        ((S[i] in ['0'..'9']) <> (Part[1] in ['0'..'9'])) then
        Add;
      Part := Part + S[i];
    end;
  Add;
end;

{ -1, 0 or 1 as the suffix of a pre- or post-release A (VersionSuffix)
  is below, equal to or above that of B, as SemVer and Python order
  them: part by part, a number below a word, numbers by value, words
  in the order dev, alpha (a), beta (b), rc (c, pre, preview), the
  others by their letters; when one runs out first it is the lower.
  SemVer (ASemver) has no such words: its identifiers that are not
  numbers go by their letters alone, beta10 below beta2, and no dev. }
function CompareSuffixes(const A, B: string; ASemver: boolean): integer;
var
  X, Y: TStringArray;
  i: integer;

  function KnownWord(const APart: string): string;
  begin
    if ASemver then
      Result := APart
    else if APart = 'dev' then
      Result := #1
    else if (APart = 'a') or (APart = 'alpha') then
      Result := 'alpha'
    else if (APart = 'b') or (APart = 'beta') then
      Result := 'beta'
    else if (APart = 'c') or (APart = 'pre') or (APart = 'preview') then
      Result := 'rc'
    else
      Result := APart;
  end;

  function Number(const APart: string): string;
  begin
    { By value without overflow: no leading zeros, then the longer is
      the greater. }
    Result := APart;
    while (Length(Result) > 1) and (Result[1] = '0') do
      Delete(Result, 1, 1);
  end;

  function ComparePart(const P, Q: string): integer;
  var
    PNum, QNum: boolean;
  begin
    PNum := P[1] in ['0'..'9'];
    QNum := Q[1] in ['0'..'9'];
    if PNum <> QNum then
      Exit(Ord(QNum) - Ord(PNum));
    if PNum then
    begin
      Result := Length(Number(P)) - Length(Number(Q));
      if Result = 0 then
        Result := CompareStr(Number(P), Number(Q));
    end
    else
      Result := CompareStr(KnownWord(P), KnownWord(Q));
    if Result < 0 then
      Result := -1
    else if Result > 0 then
      Result := 1;
  end;

begin
  X := SuffixParts(A, ASemver);
  Y := SuffixParts(B, ASemver);
  { The longer is the higher (beta.1 past beta), but Python's .devN
    goes before what it follows: 1.0a1.dev1 is below 1.0a1. }
  for i := 0 to High(X) do
  begin
    if i > High(Y) then
    begin
      if not ASemver and (X[i] = 'dev') then
        Exit(-1);
      Exit(1);
    end;
    Result := ComparePart(X[i], Y[i]);
    if Result <> 0 then
      Exit;
  end;
  if Length(Y) > Length(X) then
  begin
    if not ASemver and (Y[Length(X)] = 'dev') then
      Result := 1
    else
      Result := -1;
  end
  else
    Result := 0;
end;

{ CompareVersionParts of two versions as written, a pre-release below
  the release with the same numbers and a post-release above it; two
  pre-releases (or post-releases) of it by their suffixes, beta.1 below
  beta.2 and rc1, in SemVer's way or Python's (CompareSuffixes). }
function CompareVersions(const A, B: string; ASemver: boolean): integer;
begin
  Result := CompareVersionParts(VersionParts(A), VersionParts(B));
  if Result = 0 then
    Result := VersionRank(A) - VersionRank(B);
  if (Result = 0) and (VersionRank(A) <> 0) then
    Result := CompareSuffixes(VersionSuffix(A), VersionSuffix(B), ASemver);
end;

{ Whether AVersion starts with the numbers of APrefix. }
function HasVersionPrefix(const AVersion, APrefix: TStringArray): boolean;
var
  i: integer;
begin
  if Length(APrefix) > Length(AVersion) then
    Exit(False);
  for i := 0 to High(APrefix) do
    if StrToInt64Def(AVersion[i], 0) <> StrToInt64Def(APrefix[i], 0) then
      Exit(False);
  Result := True;
end;

{ The local label of a suffix, what follows its "+". }
function LocalLabel(const ASuffix: string): string;
begin
  if Pos('+', ASuffix) = 0 then
    Result := ''
  else
    Result := Copy(ASuffix, Pos('+', ASuffix) + 1, MaxInt);
end;

{ Whether AVersion meets one constraint of a requirement: ">=1.2",
  "<2", "==1.4", "~1.2" (or ~= of Python: the same 1.2), "^1.2" or a
  bare "1.2" (Cargo's and npm's caret: the same major, the same 0.x
  below 1), "!=1.3". One without a number ("*", "workspace", "latest")
  is met by every version. }
function MeetsConstraint(const AVersion: TStringArray; const AText: string;
  const AConstraint: string; ASemver: boolean): boolean;
var
  Op, Text, Suffix: string;
  Want, Prefix: TStringArray;
  i, c: integer;
  WantPre: boolean;
begin
  i := 1;
  while (i <= Length(AConstraint)) and (AConstraint[i] in ['<', '>', '=', '!', '~', '^']) do
    Inc(i);
  Op := Copy(AConstraint, 1, i - 1);
  { npm's "v1.2". }
  if (i <= Length(AConstraint)) and (AConstraint[i] = 'v') then
    Inc(i);
  Want := VersionParts(Copy(AConstraint, i, MaxInt));
  if Length(Want) = 0 then
    Exit(True);
  Text := Copy(AConstraint, i, MaxInt);
  { A wildcard, 1.2.* or 1.2.x, is the versions that start so (npm's
    ~1.2.x, Python's !=1.4.*), but npm's ^1.2.x is ^1.2, which goes on to
    1.3.0: the caret below takes the numbers before the wildcard. }
  if (Pos('*', Text) > 0) or (Pos('.x', LowerCase(Text)) > 0) then
    if Op = '!=' then
      Exit(not HasVersionPrefix(AVersion, Want))
    else if (Op = '') or (Op = '=') or (Op = '==') or (Op = '~') or (Op = '~=') then
      Exit(HasVersionPrefix(AVersion, Want));
  WantPre := IsPreRelease(Text);
  { 1.2.3-beta is below 1.2.3 and beta.2, Python's 1.4.post1 above 1.4
    (<=1.4 and !=1.4 see it so). }
  c := CompareVersions(AText, Text, ASemver);
  { But 1.4.post1 is not >1.4: > leaves out the post-releases of the
    version it names. }
  if (Op = '>') and (VersionRank(AText) = 1) and (VersionRank(Text) = 0) and
    (CompareVersionParts(AVersion, Want) = 0) then
    c := 0;
  Suffix := VersionSuffix(AText);
  { ==1.4 is 1.4+cu118 too: a local label counts only when the
    constraint has one. }
  if (Op = '==') and (Pos('+', AConstraint) = 0) and (Pos('+', Suffix) > 0) then
    Suffix := Copy(Suffix, 1, Pos('+', Suffix) - 1);
  if Op = '>=' then
    Result := c >= 0
  else if ASemver and (Op = '>') and (Length(Want) < 3) and not WantPre then
    { npm's and Cargo's >1.2 is past every 1.2.x. }
    Result := (c > 0) and not HasVersionPrefix(AVersion, Want)
  else if Op = '>' then
    Result := c > 0
  else if ASemver and (Op = '<=') and (Length(Want) < 3) and not WantPre then
    { And <=1.2 is every 1.2.x too. }
    Result := (c <= 0) or HasVersionPrefix(AVersion, Want)
  else if Op = '<=' then
    Result := c <= 0
  else if Op = '<' then
    Result := c < 0
  else if Op = '!=' then
    Result := c <> 0
  else if (Op = '===') or ((Op = '==') and (Pos('*', AConstraint) = 0)) then
    { Python's ==1.4 is 1.4 alone; ==1.4.* is 1.4.x. }
    { 1.4.post1 is not ==1.4 either: CompareVersions holds the suffixes
      the same, alpha1 as a1; a local label must be the one asked for. }
    Result := (c = 0) and (LocalLabel(Suffix) = LocalLabel(VersionSuffix(Text)))
  else if ((Op = '=') or (Op = '==')) and WantPre then
    { Cargo's and npm's =2.0.0-beta.1 is that pre-release alone. }
    Result := c = 0
  else if (Op = '=') or (Op = '==') then
    { Cargo's and npm's =1.2 is 1.2.x. }
    Result := HasVersionPrefix(AVersion, Want)
  else if (Op = '~') or (Op = '~=') then
  begin
    { ~1.2 is 1.2.x, ~1 is 1.x; Python's ~=1.4.2 is 1.4.x. }
    Prefix := Copy(Want, 0, 2);
    if (Op = '~=') and (Length(Want) > 1) then
      Prefix := Copy(Want, 0, Length(Want) - 1);
    Result := HasVersionPrefix(AVersion, Prefix) and (c >= 0);
  end
  else
  begin
    { The caret, written or not: the first number that is not 0 stays. }
    i := 0;
    while (i < High(Want)) and (StrToInt64Def(Want[i], 0) = 0) do
      Inc(i);
    Result := HasVersionPrefix(AVersion, Copy(Want, 0, i + 1)) and (c >= 0);
  end;
end;

{ Whether AVersion meets a requirement as a manifest writes it: any of
  its "||" alternatives, each a list of constraints by commas or spaces
  (">=1.2, <2", ">=1.2 <2"). }
{ Whether the pre-release AVersion may meet a range whose constraints
  are AConstraints: only when one of them names a pre-release, of the
  same numbers in SemVer (ASemver) as npm and Cargo have it, so <2 and
  ^1.2 leave out 2.0.0-rc.1 and 1.6.0-beta; of any numbers in Python,
  whose >=1.0rc1 takes 1.1rc1. Any other version may. }
function PreReleaseAllowed(const AVersion: string; const AConstraints: array of string;
  ASemver: boolean): boolean;
var
  k, i: integer;
  Text: string;
begin
  if not IsPreRelease(AVersion) then
    Exit(True);
  for k := 0 to High(AConstraints) do
  begin
    Text := Trim(AConstraints[k]);
    i := 1;
    while (i <= Length(Text)) and (Text[i] in ['<', '>', '=', '!', '~', '^', 'v']) do
      Inc(i);
    Text := Copy(Text, i, MaxInt);
    if (VersionParts(Text) <> nil) and IsPreRelease(Text) and (not ASemver or
      (CompareVersionParts(VersionParts(Text), VersionParts(AVersion)) = 0)) then
      Exit(True);
  end;
  Result := False;
end;

function MeetsRequirement(const AVersion, ARequirement: string; ASemver: boolean): boolean;
var
  Version, Alternatives, Constraints, Upper: TStringArray;
  Req, UpperText: string;
  i, k, p: integer;
  All, InRange: boolean;
begin
  Version := VersionParts(AVersion);
  { An operator and its number are one constraint: ">= 1.2". }
  Req := '';
  for i := 1 to Length(ARequirement) do
    if not ((ARequirement[i] = ' ') and (Req <> '') and
      (Req[Length(Req)] in ['<', '>', '=', '!', '~', '^'])) then
      Req := Req + ARequirement[i];
  Alternatives := Req.Split(['||']);
  for i := 0 to High(Alternatives) do
  begin
    { npm's hyphen range, "1.2 - 2.3": from the first to the second, a
      partial one standing for all of its versions (2.3.x). }
    p := Pos(' - ', Alternatives[i]);
    if p > 0 then
    begin
      UpperText := Trim(Copy(Alternatives[i], p + 3, MaxInt)).TrimLeft(['v']);
      Upper := VersionParts(UpperText);
      { A pre-release as the end is a whole version: 2.0.0 is past
        2.0.0-beta.1. }
      if IsPreRelease(UpperText) then
        InRange := CompareVersions(AVersion, UpperText, ASemver) <= 0
      else
        InRange := (CompareVersionParts(Version, Upper) <= 0) or
          HasVersionPrefix(Version, Upper);
      if InRange and
        MeetsConstraint(Version, AVersion, '>=' + Trim(Copy(Alternatives[i], 1, p - 1)), ASemver) and
        PreReleaseAllowed(AVersion, [Copy(Alternatives[i], 1, p - 1), UpperText], ASemver) then
        Exit(True);
      Continue;
    end;
    Constraints := Alternatives[i].Split([',', ' '], TStringSplitOptions.ExcludeEmpty);
    All := True;
    for k := 0 to High(Constraints) do
      if not MeetsConstraint(Version, AVersion, Constraints[k], ASemver) then
        All := False;
    if All and PreReleaseAllowed(AVersion, Constraints, ASemver) then
      Exit(True);
  end;
  Result := Length(Alternatives) = 0;
end;

function ResolvedPastAsked(const AAsked, AResolved: string; ASemver: boolean): boolean;
var
  Text, Op: string;
  i: integer;
begin
  Result := False;
  Text := Trim(AAsked);
  if (AResolved = '') or (Text = '') then
    Exit;
  for i := 1 to Length(Text) do
    if Text[i] in [' ', ',', '|', '*', ':', '/', '<'] then
      Exit;
  i := 1;
  while (i <= Length(Text)) and (Text[i] in ['>', '=', '!', '~', '^']) do
    Inc(i);
  Op := Copy(Text, 1, i - 1);
  if (Op <> '') and (Op <> '^') and (Op <> '~') and (Op <> '~=') and (Op <> '>=') and
    (Op <> '=') and (Op <> '==') then
    Exit;
  { npm's "v1.2". }
  if (i <= Length(Text)) and (Text[i] = 'v') then
    Inc(i);
  Text := Copy(Text, i, MaxInt);
  if (Text = '') or not (Text[1] in ['0'..'9']) or (Pos('.x', LowerCase(Text)) > 0) then
    Exit;
  Result := CompareVersions(AResolved, Text, ASemver) > 0;
end;

function KeyOf(AKind: TGittanProjectKindClass; const AName: string): string;
begin
  if AKind = nil then
    Result := AName
  else
    Result := AKind.NameKey(AName);
end;

procedure ResolveDependencies(var ADependencies: TGittanDependencies;
  const ALocked: TGittanDependencies; AKind: TGittanProjectKindClass);
var
  i, j, Count, Best: integer;
  Keys: TStringArray;
  Want: string;
begin
  Keys := nil;
  SetLength(Keys, Length(ALocked));
  for j := 0 to High(ALocked) do
    Keys[j] := KeyOf(AKind, ALocked[j].Name);
  for i := 0 to High(ADependencies) do
  begin
    Count := 0;
    Best := -1;
    if ADependencies[i].Package <> '' then
      Want := KeyOf(AKind, ADependencies[i].Package)
    else
      Want := KeyOf(AKind, ADependencies[i].Name);
    for j := 0 to High(ALocked) do
      if Keys[j] = Want then
      begin
        Inc(Count);
        Best := j;
      end;
    if Count > 1 then
    begin
      { Several versions locked: the one the manifest asks for, exactly
        when one is, else the newest that meets the requirement; none
        when none meets it, rather than one that is wrong. }
      Best := -1;
      for j := 0 to High(ALocked) do
        if (Keys[j] = Want) and
          MeetsRequirement(ALocked[j].Resolved, ADependencies[i].Version,
          (AKind <> nil) and AKind.SemverRanges) then
        begin
          if ALocked[j].Resolved = ADependencies[i].Version then
          begin
            Best := j;
            Break;
          end;
          if (Best < 0) or (CompareVersions(ALocked[j].Resolved,
            ALocked[Best].Resolved, (AKind <> nil) and AKind.SemverRanges) > 0) then
            Best := j;
        end;
    end;
    if Best >= 0 then
      ADependencies[i].Resolved := ALocked[Best].Resolved;
  end;
end;

function DependencyChanges(const AOld, ANew: TGittanDependencies;
  AKind: TGittanProjectKindClass): TGittanDependencyChanges;
var
  i, j: integer;
  Found: boolean;

  function Same(const A, B: TGittanDependency): boolean;
  begin
    Result := (A.Group = B.Group) and (KeyOf(AKind, A.Name) = KeyOf(AKind, B.Name));
  end;

  procedure Add(const AName, AGroup, AOldVersion, ANewVersion: string;
    AKind: TGittanDependencyChangeKind);
  begin
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)].Name := AName;
    Result[High(Result)].Group := AGroup;
    Result[High(Result)].OldVersion := AOldVersion;
    Result[High(Result)].NewVersion := ANewVersion;
    Result[High(Result)].Kind := AKind;
  end;

begin
  Result := nil;
  for i := 0 to High(ANew) do
  begin
    Found := False;
    for j := 0 to High(AOld) do
      if Same(AOld[j], ANew[i]) then
      begin
        Found := True;
        { Locked on one side alone (no lock file at the tag, or none now),
          what is asked for is what can be compared. }
        if (AOld[j].Resolved = '') <> (ANew[i].Resolved = '') then
        begin
          if AOld[j].Version <> ANew[i].Version then
            Add(ANew[i].Name, ANew[i].Group, AOld[j].Version, ANew[i].Version, dcChanged);
        end
        else if DependencyShown(AOld[j]) <> DependencyShown(ANew[i]) then
          Add(ANew[i].Name, ANew[i].Group, DependencyShown(AOld[j]), DependencyShown(ANew[i]),
            dcChanged);
        Break;
      end;
    if not Found then
      Add(ANew[i].Name, ANew[i].Group, '', DependencyShown(ANew[i]), dcAdded);
  end;
  for j := 0 to High(AOld) do
  begin
    Found := False;
    for i := 0 to High(ANew) do
      if Same(AOld[j], ANew[i]) then
      begin
        Found := True;
        Break;
      end;
    if not Found then
      Add(AOld[j].Name, AOld[j].Group, DependencyShown(AOld[j]), '', dcRemoved);
  end;
end;

{ The name of the file at Since and its text: ACurrent when it was
  there, else the first of ANames that was; '' for none. }
function FileAtSince(AContext: TGittanProjectContext; const ACurrent: string;
  const ANames: TStringArray; out AText: string): string;
var
  i: integer;
begin
  AText := '';
  if ACurrent <> '' then
  begin
    AText := AContext.ReadAt(ACurrent);
    if AText <> '' then
      Exit(ACurrent);
  end;
  for i := 0 to High(ANames) do
    if ANames[i] <> ACurrent then
    begin
      AText := AContext.ReadAt(ANames[i]);
      if AText <> '' then
        Exit(ANames[i]);
    end;
  Result := '';
end;

function ReadDependencies(AKind: TGittanProjectKindClass; AContext: TGittanProjectContext;
  out ADependencies: TGittanDependencies; out AChanges: TGittanDependencyChanges): boolean;
var
  DepFile, LockName, OldText, OldLockName, OldLock: string;
  Old: TGittanDependencies;
begin
  ADependencies := nil;
  AChanges := nil;
  DepFile := AKind.DependencyFile(AContext.Root);
  if DepFile = '' then
    Exit(False);
  Result := True;
  ADependencies := AKind.Dependencies(TextOf(AContext.Root, DepFile));
  LockName := AKind.LockFile(AContext.Root);
  if LockName <> '' then
    ResolveDependencies(ADependencies, AKind.Locked(LockName, TextOf(AContext.Root, LockName)),
      AKind);
  if AContext.Since = '' then
    Exit;
  { The tag's files under the names they had there: a project that
    moved from requirements.txt to pyproject.toml, or to another lock
    file, is compared with what it had. }
  FileAtSince(AContext, DepFile, AKind.DependencyFileNames, OldText);
  Old := AKind.Dependencies(OldText);
  OldLockName := FileAtSince(AContext, LockName, AKind.LockFileNames, OldLock);
  if OldLockName <> '' then
    ResolveDependencies(Old, AKind.Locked(OldLockName, OldLock), AKind);
  AChanges := DependencyChanges(Old, ADependencies, AKind);
end;

function GroupTitle(const AGroup: string): string;
begin
  if AGroup = 'dev' then
    Result := rsGroupDev
  else if AGroup = 'build' then
    Result := rsGroupBuild
  else if AGroup = 'peer' then
    Result := rsGroupPeer
  else if AGroup = 'optional' then
    Result := rsGroupOptional
  else if AGroup = 'indirect' then
    Result := rsGroupIndirect
  else if AGroup = '' then
    Result := ''
  else
    Result := UpperCase(Copy(AGroup, 1, 1)) + Copy(AGroup, 2, MaxInt);
end;

function DependencyTable(AKind: TGittanProjectKindClass; const ASince: string;
  const ADependencies: TGittanDependencies; const AChanges: TGittanDependencyChanges):
  TGittanProjectBlock;
var
  Groups: TStringArray;
  g, i, k: integer;
  D: TGittanDependency;
  Note, Locked: TGittanProjectCell;
  Url: string;

  procedure AddGroup(const AGroup: string);
  var
    n: integer;
  begin
    for n := 0 to High(Groups) do
      if Groups[n] = AGroup then
        Exit;
    SetLength(Groups, Length(Groups) + 1);
    Groups[High(Groups)] := AGroup;
  end;

begin
  Result := ProjectBlock(pbTable);
  Groups := nil;
  AddGroup('');
  for i := 0 to High(ADependencies) do
    AddGroup(ADependencies[i].Group);
  for i := 0 to High(AChanges) do
    if AChanges[i].Kind = dcRemoved then
      AddGroup(AChanges[i].Group);
  for g := 0 to High(Groups) do
  begin
    if Groups[g] <> '' then
      AddRow(Result, ProjectHeadingRow(GroupTitle(Groups[g])));
    for i := 0 to High(ADependencies) do
    begin
      D := ADependencies[i];
      if D.Group <> Groups[g] then
        Continue;
      Note := ProjectCell('');
      for k := 0 to High(AChanges) do
        if (AChanges[k].Name = D.Name) and (AChanges[k].Group = D.Group) then
          case AChanges[k].Kind of
            dcAdded:
              Note := ProjectCell(rsAdded, psOk, Format(rsAddedHint, [D.Name, ASince]));
            dcChanged:
              Note := ProjectCell(AChanges[k].OldVersion + ' → ' + AChanges[k].NewVersion, psText,
                Format(rsChangedHint, [D.Name, AChanges[k].OldVersion, ASince]));
            dcRemoved: ;
          end;
      { The resolved version when it differs from what is asked for
        (go.mod asks for the exact one). }
      if D.Resolved = D.Version then
        Locked := ProjectCell('')
      else if ResolvedPastAsked(D.Version, D.Resolved, AKind.SemverRanges) then
        Locked := ProjectCell(D.Resolved, psBadge, Format(rsPastAskedHint, [D.Name, D.Resolved,
          D.Version]))
      else
        Locked := ProjectCell(D.Resolved);
      Url := AKind.PackageUrl(D.Name);
      AddRow(Result, ProjectRow([ProjectCell(D.Name, psStrong, Url, Url),
        ProjectCell(D.Version, psDim), Locked, Note]));
    end;
    for i := 0 to High(AChanges) do
      if (AChanges[i].Kind = dcRemoved) and (AChanges[i].Group = Groups[g]) then
        AddRow(Result, ProjectRow([ProjectCell(AChanges[i].Name, psDim),
          ProjectCell(AChanges[i].OldVersion, psDim), ProjectCell(''),
          ProjectCell(rsRemoved, psError, Format(rsRemovedHint, [AChanges[i].Name,
          AChanges[i].OldVersion, ASince]))]));
    { A heading with nothing under it goes again. }
    if (Length(Result.Rows) > 0) and (Result.Rows[High(Result.Rows)].Heading <> '') then
      SetLength(Result.Rows, Length(Result.Rows) - 1);
  end;
end;

{ ---------------------------------------------------------------------------
  The context
  --------------------------------------------------------------------------- }

constructor TGittanProjectContext.Create(const ARoot, ASince: string; ATracked: TStrings);
begin
  inherited Create;
  FRoot := ARoot;
  FSince := ASince;
  FTracked := TStringList.Create;
  FTracked.CaseSensitive := True;
  { By bytes, which TrackedUnder's search by prefix goes by; a locale may
    put Lib/a after lib/. }
  FTracked.UseLocale := False;
  if ATracked <> nil then
    FTracked.AddStrings(ATracked);
  FTracked.Sorted := True;
end;

destructor TGittanProjectContext.Destroy;
begin
  FTracked.Free;
  inherited Destroy;
end;

function WithoutBom(const AText: string): string; forward;

function TGittanProjectContext.ReadAt(const APath: string): string;
begin
  Result := '';
end;

function TGittanProjectContext.GitlinkAt(const APath, ARef: string): string;
begin
  Result := '';
end;

function TGittanProjectContext.Describe(const APath, ACommit: string): string;
begin
  Result := Copy(ACommit, 1, 7);
end;

function TGittanProjectContext.CountMoved(const APath, AOld, ATo: string;
  out AAdded, ARemoved: integer): boolean;
begin
  AAdded := -1;
  ARemoved := -1;
  Result := False;
end;

function TGittanProjectContext.RemoteOf(const APath: string): TGittanSubmoduleInfo;
var
  i: integer;
begin
  for i := 0 to High(FRemotes) do
    if FRemotes[i].Path = APath then
      Exit(FRemotes[i]);
  Result := Default(TGittanSubmoduleInfo);
end;

function TGittanProjectContext.Submodules: TGittanSubmodules;
begin
  Result := nil;
end;

function TGittanProjectContext.IsTracked(const APath: string): boolean;
var
  i: integer;
begin
  Result := FTracked.Find(APath, i);
end;

function TGittanProjectContext.TrackedUnder(const APrefix: string; out AFirst: string): boolean;
var
  i: integer;
begin
  AFirst := '';
  { Sorted, so the first path with the prefix is where it would go. }
  FTracked.Find(APrefix, i);
  if (i < FTracked.Count) and (Pos(APrefix, FTracked[i]) = 1) then
  begin
    AFirst := FTracked[i];
    Exit(True);
  end;
  Result := False;
end;

function TGittanProjectContext.TrackedWithExt(const AExt: string): string;
var
  i: integer;
begin
  for i := 0 to FTracked.Count - 1 do
    if SameText(ExtractFileExt(FTracked[i]), AExt) then
      Exit(FTracked[i]);
  Result := '';
end;

constructor TGittanGitProjectContext.Create(const ARoot: string);
var
  Output, Err, Tag, Path: string;
  List: TStringList;
begin
  Tag := '';
  if RunGitIn(ARoot, ['describe', '--tags', '--abbrev=0'], Output, Err) then
    Tag := Trim(Output);
  List := TStringList.Create;
  try
    if RunGitIn(ARoot, ['ls-files', '-z', '--cached'], Output, Err) then
      for Path in Output.Split([#0], TStringSplitOptions.ExcludeEmpty) do
        List.Add(Path);
    inherited Create(ARoot, Tag, List);
  finally
    List.Free;
  end;
end;

function TGittanGitProjectContext.ReadAt(const APath: string): string;
var
  Err: string;
begin
  if (Since = '') or (APath = '') or not RunGitIn(Root, ['cat-file', 'blob',
    Since + ':' + APath], Result, Err) then
    Result := ''
  else
    Result := WithoutBom(Result);
end;

function TGittanGitProjectContext.GitlinkAt(const APath, ARef: string): string;
var
  Output, Err, Ref: string;
begin
  Ref := ARef;
  if Ref = '' then
    Ref := 'HEAD';
  if RunGitIn(Root, ['ls-tree', '-z', Ref, '--', APath], Output, Err) then
    Result := ParseGitlink(Output)
  else
    Result := '';
end;

function TGittanGitProjectContext.Describe(const APath, ACommit: string): string;
var
  Output, Err: string;
begin
  if (ACommit <> '') and RunGitIn(IncludeTrailingPathDelimiter(Root) + SetDirSeparators(APath),
    ['describe', '--tags', '--always', ACommit], Output, Err) and (Trim(Output) <> '') then
    Result := Trim(Output)
  else
    Result := Copy(ACommit, 1, 7);
end;

function TGittanGitProjectContext.CountMoved(const APath, AOld, ATo: string;
  out AAdded, ARemoved: integer): boolean;
begin
  Result := SubmoduleCountApart(Root, APath, AOld, ATo, AAdded, ARemoved);
end;

function TGittanGitProjectContext.Submodules: TGittanSubmodules;
var
  Err: string;
begin
  if not FSubmodulesRead then
  begin
    FSubmodulesRead := True;
    if not ListSubmodules(Root, FSubmodules, Err) then
      FSubmodules := nil;
  end;
  Result := FSubmodules;
end;

{ ---------------------------------------------------------------------------
  The base class
  --------------------------------------------------------------------------- }

class function TGittanProjectKind.Commands(const ARoot: string): TGittanProjectCommands;
begin
  Result := nil;
end;

class function TGittanProjectKind.DependencyFile(const ARoot: string): string;
begin
  Result := '';
end;

class function TGittanProjectKind.LockFile(const ARoot: string): string;
begin
  Result := '';
end;

class function TGittanProjectKind.DependencyFileNames: TStringArray;
begin
  Result := nil;
end;

class function TGittanProjectKind.LockFileNames: TStringArray;
begin
  Result := nil;
end;

class function TGittanProjectKind.Dependencies(const AText: string): TGittanDependencies;
begin
  Result := nil;
end;

class function TGittanProjectKind.Locked(const AName, AText: string): TGittanDependencies;
begin
  Result := nil;
end;

class function TGittanProjectKind.NameKey(const AName: string): string;
begin
  Result := AName;
end;

class function TGittanProjectKind.SemverRanges: boolean;
begin
  Result := False;
end;

class function TGittanProjectKind.Version(const AText: string): string;
begin
  Result := '';
end;

class function TGittanProjectKind.PackageUrl(const AName: string): string;
begin
  Result := '';
end;

class function TGittanProjectKind.Checks(AContext: TGittanProjectContext): TGittanProjectChecks;
begin
  Result := nil;
end;

class function TGittanProjectKind.Section(AContext: TGittanProjectContext;
  const AManifest: string): TGittanProjectSection;
begin
  Result := StandardSection(AContext, AManifest);
end;

class function TGittanProjectKind.StandardSection(AContext: TGittanProjectContext;
  const AManifest: string): TGittanProjectSection;
var
  Deps: TGittanDependencies;
  Changes: TGittanDependencyChanges;
  DepFile, Ver: string;
  n: integer;
begin
  Result := Default(TGittanProjectSection);
  Result.Kind := Self;
  Result.Name := Name;
  Result.Detail := AManifest;
  if AManifest = '' then
    Result.Detail := rsPicked;
  Result.StateStyle := psDim;
  DepFile := DependencyFile(AContext.Root);
  if (AManifest = '') and (DepFile = '') and (Length(DependencyFileNames) > 0) then
    DepFile := DependencyFileNames[0];
  { A kind picked with no file of its own has nothing to read, but the
    checks that need no such file still hold. }
  if (DepFile <> '') and not HasFile(AContext.Root, DepFile) then
  begin
    AddBlock(Result, PickedNoFileNote(DepFile));
    AddBlock(Result, ChecksBlock(Checks(AContext)));
    Exit;
  end;
  if ReadDependencies(Self, AContext, Deps, Changes) then
  begin
    Ver := Version(TextOf(AContext.Root, DepFile));
    if Ver <> '' then
      Result.Detail := Result.Detail + ' · ' + Ver;
    n := Length(Deps);
    if n = 1 then
      Result.Detail := Result.Detail + ' · ' + rsOneDependency
    else if n > 1 then
      Result.Detail := Result.Detail + ' · ' + Format(rsDependencies, [n]);
    if AContext.Since <> '' then
    begin
      n := Length(Changes);
      if n = 0 then
        Result.State := Format(rsNoChangesSince, [AContext.Since])
      else
      begin
        if n = 1 then
          Result.State := Format(rsOneChangeSince, [AContext.Since])
        else
          Result.State := Format(rsChangesSince, [n, AContext.Since]);
        Result.StateStyle := psText;
      end;
    end;
    if (Length(Deps) = 0) and (Length(Changes) = 0) then
      AddBlock(Result, ProjectNote(Format(rsNoDependencies, [DepFile])))
    else
      AddBlock(Result, DependencyTable(Self, AContext.Since, Deps, Changes));
  end;
  AddBlock(Result, ChecksBlock(Checks(AContext)));
end;

function ProjectSections(const AProjects: TGittanProjects;
  AContext: TGittanProjectContext): TGittanProjectSections;
var
  i: integer;
begin
  SetLength(Result, Length(AProjects));
  for i := 0 to High(AProjects) do
    { A kind picked by hand that its files do not tell has nothing of
      its own to show: the standard section says so. }
    if AProjects[i].Manifest = '' then
      Result[i] := AProjects[i].Kind.StandardSection(AContext, '')
    else
      Result[i] := AProjects[i].Kind.Section(AContext, AProjects[i].Manifest);
end;

{ ---------------------------------------------------------------------------
  Helpers the drivers share
  --------------------------------------------------------------------------- }

function RootFile(const ARoot, AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) + SetDirSeparators(AName);
end;

function HasFile(const ARoot, AName: string): boolean;
begin
  Result := (AName <> '') and FileExists(RootFile(ARoot, AName));
end;

function HasDir(const ARoot, AName: string): boolean;
begin
  Result := DirectoryExists(RootFile(ARoot, AName));
end;

{ The text without a UTF-8 byte order mark in front, which Notepad
  writes and npm and pip skip: fpjson refuses it, and it would stick to
  a requirements file's first name. }
function WithoutBom(const AText: string): string;
begin
  if Copy(AText, 1, 3) = #$EF#$BB#$BF then
    Result := Copy(AText, 4, MaxInt)
  else
    Result := AText;
end;

function TextOf(const ARoot, AName: string): string;
begin
  Result := '';
  if HasFile(ARoot, AName) then
    try
      Result := WithoutBom(ReadFileBytes(RootFile(ARoot, AName)));
    except
      { Gone or locked since HasFile looked: as if it were not there. }
      Result := '';
    end;
end;

function FilesWithExt(const ARoot, AExt: string): TStringArray;
var
  Info: TSearchRec;
  Names: TStringList;
  i: integer;
begin
  Result := nil;
  Names := TStringList.Create;
  try
    if FindFirst(RootFile(ARoot, '*' + AExt), faAnyFile and not faDirectory, Info) = 0 then
    begin
      repeat
        if SameText(ExtractFileExt(Info.Name), AExt) then
          Names.Add(Info.Name);
      until FindNext(Info) <> 0;
      FindClose(Info);
    end;
    Names.Sort;
    SetLength(Result, Names.Count);
    for i := 0 to Names.Count - 1 do
      Result[i] := Names[i];
  finally
    Names.Free;
  end;
end;

function PickedNoFileNote(const AFileName: string): TGittanProjectBlock;
begin
  Result := ProjectNote(Format(rsPickedNoFile, [AFileName]));
end;

function PlainName(const AName: string): boolean;
var
  i: integer;
begin
  if (AName = '') or (AName[1] in ['-', '@']) then
    Exit(False);
  for i := 1 to Length(AName) do
    if (AName[i] < ' ') or (AName[i] in [#127, '\'])
      {$IFDEF WINDOWS} or (AName[i] in ['"', '%']){$ENDIF} then
      Exit(False);
  Result := True;
end;

function ProjectNameButton(const AName, AText, ACommandName,
  ACommandLine: string): TGittanProjectCell;
begin
  if PlainName(AName) then
    Result := ProjectButton(AText, ACommandName, ACommandLine)
  else
    Result := ProjectCell('');
end;

function ShellName(const AName: string): string;
var
  i: integer;
begin
  { zsh reads a leading = as the path of the command after it. }
  for i := 1 to Length(AName) do
    if not (AName[i] in ['A'..'Z', 'a'..'z', '0'..'9', '_', '-', '.', '/', '+', '=', ':', ',']) or
      ((i = 1) and (AName[i] = '=')) then
      {$IFDEF WINDOWS}
      { cmd.exe reads no \" (a name like x" & calc & " ran calc): a quote
        is doubled, which turns cmd's quoting off and on again and is one
        quote to the program. cmd expands %VAR% inside quotes too, so a %
        stands in quotes of its own: %"PATH"% names no variable. }
      Exit('"' + StringReplace(StringReplace(AName, '"', '""', [rfReplaceAll]), '%', '"%"',
        [rfReplaceAll]) + '"');
      {$ELSE}
      { Single quotes, where sh reads nothing ($, `, \ and " included);
        a quote of the name ends them, is escaped and opens them again. }
      Exit('''' + StringReplace(AName, '''', '''\''''', [rfReplaceAll]) + '''');
      {$ENDIF}
  Result := AName;
end;

end.
