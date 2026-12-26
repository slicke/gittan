unit gittan.ext.fs;

{** Gittan.fs: the files an extension with the fs permission may read and
  write, outside the repositories too, kept to the paths its @paths
  names. A path is absolute or starts with ~ (the home folder); it is
  taken to its real path, every symbolic link on the way followed and
  ".." taken back over the real folder, before it is matched with the
  patterns, whose own folders are taken to theirs, so a link inside a
  folder of @paths cannot lead out of it. What does not exist yet is
  kept as written. ExtFsRun does one operation for the promise thread:
  strings in, JSON out. No LCL. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

const
  {** The most Gittan.fs.readText reads, in bytes. }
  ExtFsReadLimit = 32 shl 20;
  {** The most links one path may go through, so a loop of them ends. }
  ExtFsMaxLinks = 40;
  {** How an absolute path starts here, for the error of one that is not. }
  {$IFDEF WINDOWS}
  ExtFsAbsoluteHint = '(start it with a drive, as C:\, or ~)';
  {$ELSE}
  ExtFsAbsoluteHint = '(start it with / or ~)';
  {$ENDIF}

{** The real path of APath (absolute, or ~ and ~/... for the home folder):
  every link on the way followed, ".." taken back over the real folder,
  a part that does not exist kept as written. False, with AError, for a
  relative path, a NUL or too many links. }
function ExtRealPath(const APath: string; out AReal, AError: string): boolean;

{** Whether APath, every link on the way followed, is in the folder ADir,
  or is what ADir itself leads to. No network share is looked at but the
  one ADir is on. }
function LeadsIntoFolder(const ADir, APath: string): boolean;

{** Whether the real path AReal is in APatterns (@paths), for writing
  when AWrite: a pattern names a file or a folder and everything in it,
  with * and ? as wildcards (* also across folders); ~ is the home
  folder, and the folders of a pattern before its first wildcard are
  taken to their real paths. A pattern that ends in (read) is left out
  for writing, and so is one that names no .git for what is in a .git
  folder, or in a git directory by another name (a bare repository, one
  of git init --separate-git-dir, told by its HEAD, objects and refs)
  that the pattern is not in. False when APatterns is empty. }
function ExtPathInScope(const APatterns: TStringArray; const AReal: string;
  AWrite: boolean = False): boolean;

type
  {** What @paths comes to as the user is asked for them, all of one
    reading (ExtPathsAsk): Lead is where each leads, to be kept with the
    grant (ExtPathsLeadStill); Shares the network shares they are on or
    lead to, and LedTo those of them that no pattern names, which the
    question tells of; Runs what ExtPathsRunPrograms says. Reals and
    Names are the paths themselves. }
  TExtPathsAsked = record
    Lead: string;
    Shares, LedTo, Reals, Names: TStringArray;
    Runs: boolean;
  end;

{** Reads APatterns for the question. No network share is looked at but the
  home folder's and AShares, those the user has been told of. }
function ExtPathsAsk(const APatterns, AShares: TStringArray): TExtPathsAsked;

{** Whether ANow, read after the answer with the shares of AAsked, is what
  the user was asked: no path leads elsewhere, but for what is on a share
  not looked at before, no other share is met, and no warning is new. }
function ExtPathsAsAsked(const AAsked, ANow: TExtPathsAsked): boolean;

{** Whether APatterns let an extension write what makes git or a shell run
  a program: a .git folder (its hooks, its config) one of them names or
  a git directory by another name it is in, or git's config or a shell's
  startup file in the home folder. The question for the permission says
  so. }
function ExtPathsRunPrograms(const APatterns: TStringArray): boolean;

{** Whether APatterns lead where ALead (TExtPathsAsked) has them: a link
  or a junction on the way may have been put elsewhere since the user
  allowed them. No share but those of ALead is asked. }
function ExtPathsLeadStill(const APatterns: TStringArray; const ALead: string): boolean;

{** The pattern of an entry of @paths without its (read) mark, and
  whether it had one: then the files there may be read, listed and
  looked at, but not written, made or removed. }
function ExtSplitPathEntry(const AEntry: string; out APattern: string): boolean;

{** Whether AEntry can be one of @paths: absolute or starting with ~,
  with or without (read). }
function ExtIsPathPattern(const AEntry: string): boolean;

{** Does AOp on APath for an extension whose @paths are APatterns, AData
  the text of write and append, and gives an object with the answer in
  value, as JSON (write, append, mkdir and remove need a pattern without
  (read)): read (the text), write and append (null), list (the
  entries by name, each with name, dir, link, size and modified), stat
  (dir, file, link, size and modified; null for nothing there), mkdir
  (null; the folders on the way
  too, each in scope) and remove (null; a file, a link itself or an
  empty folder). Raises an Exception whose message says what is wrong.
  With ALead (TExtPathsAsked) nothing is done once a pattern leads
  elsewhere than when it was allowed. }
function ExtFsRun(const APatterns: TStringArray; const AOp, APath, AData: string;
  const ALead: string = ''): string;

const
  {** Why ExtFsRun refuses everything where gittan.ext.folder holds no
    folder (ExtFolderHeld). }
  ExtFsUnavailable = 'not on this system, where a folder cannot be held open while ' +
    'Gittan works in it';

var
  {** Folders no operation reaches, nor anything in them, whatever @paths
    says, set by the host: Gittan's own (settings.json with its keys and
    the programs it runs, state.json with the grants, the extensions),
    so an extension with fs alone cannot give itself more. }
  ExtFsGuarded: TStringArray = nil;

  {** Whether the work under way was let in before an unload that began
    since, set by gittan.ext.api (ExtBeginWork's epoch): a write, an
    append, a mkdir or a remove asks it just before it touches the disk,
    so one held up on the way (a network folder that stalls) does not
    land after the reload. Nil: never. }
  ExtFsAbandoned: function: boolean = nil;

implementation

{ faSymLink is Unix's and Windows' both, which is what Gittan runs on. }
{$WARN SYMBOL_PLATFORM OFF}

uses
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}BaseUnix,{$ENDIF}
  {$IFDEF WINDOWS}Windows,{$ENDIF}
  { DateUtils for LocalTimeToUniversal: FPC 3.2.2 has it only there. }
  DateUtils, Math, StrUtils, fpjson, gittan.ext.folder, gittan.ext.perm, gittan.repofiles,
  gittan.textfile;

{ ---------------------------------------------------------------------------
  Real paths
  --------------------------------------------------------------------------- }

function IsSep(C: char): boolean;
begin
  Result := C in AllowDirectorySeparators;
end;

function HasWild(const S: string): boolean;
begin
  Result := (Pos('*', S) > 0) or (Pos('?', S) > 0);
end;

{ ~ and ~/... with the home folder in front; any other path as it is. }
function ExpandHome(const APath: string): string;
begin
  if (APath = '~') or ((Length(APath) > 1) and (APath[1] = '~') and IsSep(APath[2])) then
    Result := ExcludeTrailingPathDelimiter(GetUserDir) + Copy(APath, 2, MaxInt)
  else
    Result := APath;
end;

function IsAbsolute(const APath: string): boolean;
begin
  {$IFDEF WINDOWS}
  Result := ((Length(APath) >= 3) and (APath[1] in ['A'..'Z', 'a'..'z']) and
    (APath[2] = ':') and IsSep(APath[3])) or
    ((Length(APath) >= 2) and IsSep(APath[1]) and IsSep(APath[2]));
  {$ELSE}
  Result := (APath <> '') and (APath[1] = '/');
  {$ENDIF}
end;

function ExtSplitPathEntry(const AEntry: string; out APattern: string): boolean;
const
  Mark = '(read)';
var
  S: string;
begin
  S := Trim(AEntry);
  { A blank before the mark, so a file named x(read) is a pattern. }
  Result := (Length(S) > Length(Mark)) and
    SameText(Copy(S, Length(S) - Length(Mark) + 1, Length(Mark)), Mark) and
    (S[Length(S) - Length(Mark)] in [' ', #9]);
  if Result then
    APattern := Trim(Copy(S, 1, Length(S) - Length(Mark)))
  else
    APattern := S;
end;

function ExtIsPathPattern(const AEntry: string): boolean;
var
  Pattern: string;
begin
  { A NUL would end it for who reads it and for the system, not here. }
  if Pos(#0, AEntry) > 0 then
    Exit(False);
  ExtSplitPathEntry(AEntry, Pattern);
  { ~name, another user's home in a shell, is not expanded here. }
  Result := IsAbsolute(ExpandHome(Pattern));
end;

{ The root of the absolute path APath (/, C:\ or \\server\share\) and the
  rest after it. }
procedure SplitRoot(const APath: string; out ARoot, ARest: string);
{$IFDEF WINDOWS}
var
  Drive: string;
{$ENDIF}
begin
  {$IFDEF WINDOWS}
  Drive := ExtractFileDrive(APath);
  ARoot := IncludeTrailingPathDelimiter(StringReplace(Drive, '/', '\', [rfReplaceAll]));
  ARest := Copy(APath, Length(Drive) + 1, MaxInt);
  {$ELSE}
  ARoot := '/';
  ARest := Copy(APath, 2, MaxInt);
  {$ENDIF}
end;

{ The parts of APath between its separators, the empty ones and "."
  left out, added to AParts at AAt. }
procedure InsertParts(AParts: TStrings; AAt: integer; const APath: string);
var
  Start, i: integer;
  Part: string;
begin
  Start := 1;
  for i := 1 to Length(APath) + 1 do
    if (i > Length(APath)) or IsSep(APath[i]) then
    begin
      Part := Copy(APath, Start, i - Start);
      Start := i + 1;
      if (Part = '') or (Part = '.') then
        Continue;
      AParts.Insert(AAt, Part);
      Inc(AAt);
    end;
end;

function JoinPath(const ADir, AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ADir) + AName;
end;

{ ADir's parent, ADir itself at the root ARoot. }
function ParentOf(const ADir, ARoot: string): string;
begin
  if Length(ADir) <= Length(ARoot) then
    Exit(ARoot);
  Result := ExtractFileDir(ExcludeTrailingPathDelimiter(ADir));
  if Length(Result) < Length(ARoot) then
    Result := ARoot;
end;

{$IFDEF WINDOWS}
{ Whether APath is a symbolic link or a junction, with the target its
  reparse data holds, as it was written (relative or whole), in
  ATarget, '' when that cannot be read: also of one that leads nowhere,
  which FileGetSymLinkTarget has none for. Another reparse point (a file
  of a cloud folder) is no link. }
function ReparseLink(const APath: string; out ATarget: string): boolean;
const
  GetReparsePoint = $000900A8;
  TagSymlink = $A000000C;
  TagMount = $A0000003;
  OpenReparsePoint = $00200000;
  BackupSemantics = $02000000;
  ShareAll = 7;
  OpenExisting = 3;
  ReparseAttr = $400;
  { The most reparse data a file has. }
  MaxData = 16384;
type
  { REPARSE_DATA_BUFFER: the names follow at their offsets, from byte 20
    of a symbolic link's (after its flags), from byte 16 of a
    junction's. }
  TLinkData = packed record
    Tag: cardinal;
    DataLength, Reserved: word;
    SubstituteOffset, SubstituteLength, PrintOffset, PrintLength: word;
    Rest: array[0..MaxData div 2 - 1] of WideChar;
  end;
var
  Find: TWin32FindDataW;
  Found, Handle: THandle;
  Data: TLinkData;
  Got, Base: cardinal;
  Name: UnicodeString;
begin
  ATarget := '';
  Result := False;
  Found := FindFirstFileW(PWideChar(UnicodeString(APath)), @Find);
  if Found = INVALID_HANDLE_VALUE then
    Exit;
  Windows.FindClose(Found);
  if (Find.dwFileAttributes and ReparseAttr = 0) or
    ((Find.dwReserved0 <> TagSymlink) and (Find.dwReserved0 <> TagMount)) then
    Exit;
  Result := True;
  Handle := CreateFileW(PWideChar(UnicodeString(APath)), 0, ShareAll, nil, OpenExisting,
    OpenReparsePoint or BackupSemantics, 0);
  if Handle = INVALID_HANDLE_VALUE then
    Exit;
  try
    Got := 0;
    if not DeviceIoControl(Handle, GetReparsePoint, nil, 0, @Data, SizeOf(Data), Got, nil) then
      Exit;
    if Data.Tag = TagSymlink then
      Base := 20
    else if Data.Tag = TagMount then
      Base := 16
    else
      Exit;
    if (Got < Base) or (Base + cardinal(Data.SubstituteOffset) + Data.SubstituteLength > Got) then
      Exit;
    SetString(Name, PWideChar(PByte(@Data) + Base + Data.SubstituteOffset),
      Data.SubstituteLength div 2);
    ATarget := UTF8Encode(Name);
    { A whole path as the kernel keeps it: \??\C:\there, a share's as
      \??\UNC\server\share. }
    if Copy(ATarget, 1, 8) = '\??\UNC\' then
      ATarget := '\\' + Copy(ATarget, 9, MaxInt)
    else if Copy(ATarget, 1, 4) = '\??\' then
      ATarget := Copy(ATarget, 5, MaxInt);
  finally
    CloseHandle(Handle);
  end;
end;
{$ENDIF}

{ Whether APath is a link (False for what is not there), with its
  target in ATarget; '' for one whose target cannot be read, which
  ExtRealPath refuses rather than take the link for a file: an open of
  it would follow it out of the paths. }
function LinkTarget(const APath: string; out ATarget: string): boolean;
{$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
var
  T: RawByteString;
{$ENDIF}
begin
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  T := fpReadLink(RawByteString(APath));
  ATarget := string(T);
  Result := ATarget <> '';
  {$ELSE}
  { Not FileGetSymLinkTarget, which looks for the target too: on a
    network share that asks its server. }
  Result := ReparseLink(APath, ATarget);
  {$ENDIF}
end;

{ The \\server\share of a network path, '' for any other, and off
  Windows, where a share is a folder like any other. }
function UncRoot(const APath: string): string;
begin
  Result := '';
  {$IFDEF WINDOWS}
  if (Length(APath) >= 2) and IsSep(APath[1]) and IsSep(APath[2]) then
    Result := StringReplace(ExtractFileDrive(APath), '/', '\', [rfReplaceAll]);
  {$ENDIF}
end;

{ Whether APath is written as a folder, with a separator or a "." after
  it: to the system a file is nothing by that name, while the real path
  has lost what was after it. }
function NamesFolder(const APath: string): boolean;
var
  n: integer;
begin
  n := Length(APath);
  if (n > 1) and (APath[n] = '.') then
    Dec(n)
  else if n = 1 then
    Exit(False);
  Result := (n > 0) and IsSep(APath[n]);
end;

{ ExtRealPath, which looks at any network share on the way with
  AAnyShare, and else at those of AShares alone: following the links of
  a share's folders asks its server, which an extension granted local
  folders, and no net, is not to reach, whether the path names the share
  or a link on the way leads to it. AThrough is the first file a ".."
  was taken back over, '' for none: to the system that is no path.
  AFolder is whether a link APath ends in is written as leading to a
  folder (NamesFolder), where a file is nothing either. AVisited, when
  given, gets each share met on the way, and ANamed APath with its
  folders taken to their real path and its last part as it is (NamedPath),
  also when that leads nowhere; '' for a path that ends in no name. }
function ResolvePath(const APath: string; AAnyShare: boolean; const AShares: TStringArray;
  out AReal, AError, AThrough: string; out AFolder: boolean; AVisited: TStrings = nil;
  ANamed: PString = nil): boolean;

  function ShareRefused(const ARoot: string): boolean;
  var
    Share, Known: string;
  begin
    Share := UncRoot(ARoot);
    if (Share <> '') and (AVisited <> nil) and (AVisited.IndexOf(Share) < 0) then
      AVisited.Add(Share);
    if AAnyShare or (Share = '') then
      Exit(False);
    for Known in AShares do
      if SameText(Known, Share) then
        Exit(False);
    AError := APath + ' is outside the paths this extension may use (@paths)';
    Result := True;
  end;

var
  Full, Root, Rest, Cur, Next, Target, TRoot, TRest: string;
  Parts: TStringList;
  Part: string;
  Links, At: integer;
  Last: boolean;
begin
  Result := False;
  AReal := '';
  AError := '';
  AThrough := '';
  AFolder := False;
  if ANamed <> nil then
    ANamed^ := '';
  if Pos(#0, APath) > 0 then
  begin
    AError := 'a path may hold no NUL';
    Exit;
  end;
  Full := ExpandHome(APath);
  if not IsAbsolute(Full) then
  begin
    AError := 'the path ' + APath + ' is not absolute ' + ExtFsAbsoluteHint;
    Exit;
  end;
  SplitRoot(Full, Root, Rest);
  if ShareRefused(Root) then
    Exit;
  Parts := TStringList.Create;
  try
    InsertParts(Parts, 0, Rest);
    Cur := Root;
    Links := 0;
    At := 0;
    Last := False;
    while At < Parts.Count do
    begin
      Part := Parts[At];
      Inc(At);
      if Part = '..' then
      begin
        { A file, or nothing: the system goes back over neither. }
        if (AThrough = '') and (Length(Cur) > Length(Root)) and not DirectoryExists(Cur) then
          AThrough := Cur;
        Cur := ParentOf(Cur, Root);
        Continue;
      end;
      Next := JoinPath(Cur, Part);
      { The last of APath's own: what a link has goes in after it. }
      if (At = Parts.Count) and not Last then
      begin
        Last := True;
        if ANamed <> nil then
          ANamed^ := Next;
      end;
      if LinkTarget(Next, Target) then
      begin
        if Target = '' then
        begin
          AError := 'the link ' + Next + ' on the path ' + APath + ' could not be read';
          Exit;
        end;
        Inc(Links);
        if Links > ExtFsMaxLinks then
        begin
          AError := 'the path ' + APath + ' goes through too many links';
          Exit;
        end;
        if (At = Parts.Count) and NamesFolder(Target) then
          AFolder := True;
        if IsAbsolute(Target) then
        begin
          SplitRoot(Target, TRoot, TRest);
          if ShareRefused(TRoot) then
            Exit;
          Root := TRoot;
          Cur := TRoot;
          InsertParts(Parts, At, TRest);
        end
        else
          InsertParts(Parts, At, Target);
        Continue;
      end;
      Cur := Next;
    end;
    AReal := Cur;
    Result := True;
  finally
    Parts.Free;
  end;
end;

function ExtRealPath(const APath: string; out AReal, AError: string): boolean;
var
  Through: string;
  Folder: boolean;
begin
  Result := ResolvePath(APath, True, nil, AReal, AError, Through, Folder);
end;

function LeadsIntoFolder(const ADir, APath: string): boolean;
var
  Dir, Path, Err, Through: string;
  Folder: boolean;
begin
  Result := (ADir <> '') and (APath <> '') and
    ResolvePath(ADir, True, nil, Dir, Err, Through, Folder) and
    ResolvePath(APath, False, [UncRoot(ADir), UncRoot(Dir)], Path, Err, Through, Folder) and
    (SameFileName(Dir, Path) or LiesInFolder(Dir, Path));
end;

{ APath with its folders taken to their real path and its last part as
  it is, so a link there is the link, not where it leads; '' when APath
  ends in no name (/, ., .., ~) or its folder has no real path, or one
  on a share that AAnyShare and AShares (ResolvePath) leave out. AThrough
  and AVisited as ResolvePath has them. }
function NamedPath(const APath: string; AAnyShare: boolean; const AShares: TStringArray;
  out AThrough: string; AVisited: TStrings = nil): string;
var
  Path, Name, Dir, Err: string;
  Folder: boolean;
begin
  Result := '';
  AThrough := '';
  Path := ExpandHome(APath);
  while (Length(Path) > 1) and IsSep(Path[Length(Path)]) do
    SetLength(Path, Length(Path) - 1);
  Name := ExtractFileName(Path);
  if (Name = '') or (Name = '.') or (Name = '..') or not IsAbsolute(Path) then
    Exit;
  if ResolvePath(ExtractFileDir(Path), AAnyShare, AShares, Dir, Err, AThrough, Folder,
    AVisited) then
    Result := JoinPath(Dir, Name);
end;

{ ---------------------------------------------------------------------------
  The scope
  --------------------------------------------------------------------------- }

{ A path with / for a separator and no trailing one, as the patterns and
  the paths are compared. A backslash is a separator on Windows alone:
  elsewhere it is part of a name (gittan.textfile takes it out of
  AllowDirectorySeparators), and taken for one, ~/notes\x would pass for
  a file in ~/notes while the system wrote a file beside it. }
function Slashed(const APath: string): string;
begin
  {$IFDEF WINDOWS}
  Result := StringReplace(APath, '\', '/', [rfReplaceAll]);
  {$ELSE}
  Result := APath;
  {$ENDIF}
  while (Length(Result) > 1) and (Result[Length(Result)] = '/') do
    SetLength(Result, Length(Result) - 1);
end;

{ The pattern's folders before its first wildcard, taken to their real
  path, in AReal, and the rest, from the separator before the part with
  the wildcard on, in AWild; False for one that is not absolute. Apart,
  as a folder on the disk may have a * or a ? in its name, which is no
  wildcard: only those written in @paths are. False too for one on, or
  leading to, a share that AAnyShare and AShares (ResolvePath) leave
  out. ANamed is ResolvePath's of the folders. }
function SplitPattern(const APattern: string; AAnyShare: boolean; const AShares: TStringArray;
  out AReal, AWild: string; AVisited: TStrings = nil; ANamed: PString = nil): boolean;
var
  Full, Root, Rest, Fixed, Real, Err, Through: string;
  Parts: TStringList;
  i: integer;
  Folder: boolean;
begin
  Result := False;
  AReal := '';
  AWild := '';
  Full := ExpandHome(Trim(APattern));
  if not IsAbsolute(Full) then
    Exit;
  SplitRoot(Full, Root, Rest);
  Parts := TStringList.Create;
  try
    InsertParts(Parts, 0, Rest);
    Fixed := Root;
    i := 0;
    while (i < Parts.Count) and not HasWild(Parts[i]) do
    begin
      Fixed := JoinPath(Fixed, Parts[i]);
      Inc(i);
    end;
    while i < Parts.Count do
    begin
      AWild := AWild + '/' + Parts[i];
      Inc(i);
    end;
  finally
    Parts.Free;
  end;
  if not ResolvePath(Fixed, AAnyShare, AShares, Real, Err, Through, Folder, AVisited,
    ANamed) then
    Exit;
  AReal := Slashed(Real);
  Result := AReal <> '';
end;

type
  { An entry of @paths as it was resolved: without its (read) mark
    (ReadOnly), with SplitPattern's Real and Wild, Real '' for one that
    leads nowhere, and the link it names itself (Named, NamedPath), ''
    for one with a wildcard. }
  TScopeEntry = record
    Pattern, Real, Wild, Named: string;
    ReadOnly: boolean;
  end;

  { @paths resolved once, for all an operation asks of them: a link put
    elsewhere meanwhile is not looked at again. Shares are the network
    shares they are on, or lead to or through, which the user approved:
    the ones the operation may look at. }
  TPathScope = record
    Entries: array of TScopeEntry;
    Shares: TStringArray;
  end;

{ APath without the separators it ends in, but for a root's. }
function CutSeparators(const APath: string): string;
begin
  Result := APath;
  while (Length(Result) > 1) and IsSep(Result[Length(Result)]) do
    SetLength(Result, Length(Result) - 1);
end;

{ APatterns resolved, with no share asked but, without AAnyShare, those of
  AShares: a pattern on or leading to another leads nowhere. }
function ScopeOf(const APatterns: TStringArray; AAnyShare: boolean;
  const AShares: TStringArray): TPathScope;
var
  Visited: TStringList;
  i: integer;
begin
  Result := Default(TPathScope);
  SetLength(Result.Entries, Length(APatterns));
  Visited := TStringList.Create;
  try
    for i := 0 to High(APatterns) do
      with Result.Entries[i] do
      begin
        ReadOnly := ExtSplitPathEntry(APatterns[i], Pattern);
        if not SplitPattern(Pattern, AAnyShare, AShares, Real, Wild, Visited, @Named) then
          Real := '';
        if (Wild <> '') or NamesFolder(CutSeparators(Trim(Pattern))) then
          Named := '';
        if Named <> '' then
          Named := Slashed(Named);
      end;
    Result.Shares := Visited.ToStringArray;
  finally
    Visited.Free;
  end;
end;

{ AScope as it is kept with the grant, '' for one of no paths: where each
  leads, the entry each names, which may be a link, and the shares. }
function LeadOf(const AScope: TPathScope): string;
var
  Lead: TJSONObject;
  Paths, Names, Shares: TJSONArray;
  Entry: TScopeEntry;
  Share: string;
begin
  Result := '';
  if Length(AScope.Entries) = 0 then
    Exit;
  Paths := TJSONArray.Create;
  Names := TJSONArray.Create;
  Shares := TJSONArray.Create;
  Lead := TJSONObject.Create(['paths', Paths, 'names', Names, 'shares', Shares]);
  try
    for Entry in AScope.Entries do
    begin
      Paths.Add(Entry.Real);
      Names.Add(Entry.Named);
    end;
    for Share in AScope.Shares do
      Shares.Add(Share);
    Result := Lead.AsJSON;
  finally
    Lead.Free;
  end;
end;

{ The shares ALead, LeadOf's, was allowed; none for a text that is no such
  thing, as in a state.json someone wrote. }
function SharesOfLead(const ALead: string): TStringArray;
var
  Data, List: TJSONData;
  i: integer;
begin
  Result := nil;
  Data := nil;
  try
    try
      Data := GetJSON(ALead);
      if Data is TJSONObject then
      begin
        List := TJSONObject(Data).Find('shares');
        if List is TJSONArray then
          for i := 0 to TJSONArray(List).Count - 1 do
            Result := Concat(Result, [TJSONArray(List).Strings[i]]);
      end;
    except
      Result := nil;
    end;
  finally
    Data.Free;
  end;
end;

function ExtPathsLeadStill(const APatterns: TStringArray; const ALead: string): boolean;
begin
  Result := LeadOf(ScopeOf(APatterns, False, SharesOfLead(ALead))) = ALead;
end;

type
  { For each part of a real path, the root's first, whether the folder it
    is in ignores case in its names (CaseOf). }
  TCaseParts = array of boolean;

{ Whether the part APart ignores case, by AParts; one past the last is as
  the last. }
function IgnoresAt(const AParts: TCaseParts; APart: integer): boolean;
begin
  Result := (Length(AParts) > 0) and AParts[Min(APart, High(AParts))];
end;

{ Whether a part of APath is a .git folder or file: git runs the hooks in
  it and the programs its config names. On Windows also by the names the
  system takes for it (a dot or a blank after it, a stream, its short
  name). With AParts (CaseOf) .GIT is one only in a folder that ignores
  case, else anywhere. }
function HasGitPart(const APath: string; const AParts: TCaseParts = nil): boolean;
var
  Start, i, Index: integer;
  Part: string;
begin
  Result := False;
  Index := -1;
  Start := 1;
  for i := 1 to Length(APath) + 1 do
    if (i > Length(APath)) or IsSep(APath[i]) then
    begin
      Part := Copy(APath, Start, i - Start);
      Start := i + 1;
      Inc(Index);
      {$IFDEF WINDOWS}
      if Pos(':', Part) > 0 then
        Part := Copy(Part, 1, Pos(':', Part) - 1);
      while (Part <> '') and (Part[Length(Part)] in ['.', ' ']) do
        SetLength(Part, Length(Part) - 1);
      if SameText(Copy(Part, 1, 4), 'git~') then
        Exit(True);
      {$ENDIF}
      if (Part = '.git') or SameText(Part, '.git') and
        ((AParts = nil) or IgnoresAt(AParts, Index)) then
        Exit(True);
    end;
end;

{ Whether the folder ADir is a git directory, as git tells one: a HEAD
  that names a branch or a commit, and objects and refs, or the commondir
  of a work tree's. A HEAD that cannot be read short (a long ref's name
  makes it longer than a commit's) is taken for one that names a branch:
  rather a folder refused that need not be than a git directory let
  through. }
function IsGitDir(const ADir: string): boolean;
{$IFDEF WINDOWS}
const
  { A constant, as FPC 3.2.2 cuts the strings of a for-in literal. }
  Parts: array[0..3] of string = ('HEAD', 'objects', 'refs', 'commondir');
{$ENDIF}
var
  Head: RawByteString;
  Dir, Target: string;
  i: integer;
  {$IFDEF WINDOWS}
  Name: string;
  Attributes: DWORD;
  {$ENDIF}
begin
  Dir := IncludeTrailingPathDelimiter(ADir);
  {$IFDEF WINDOWS}
  { A link among them may lead to a share, which is not to be asked for
    one no pattern is on: taken for a git directory's, unread, so it is
    written only where a pattern names it. Asked of the link itself,
    which follows nothing. }
  for Name in Parts do
  begin
    Attributes := GetFileAttributesW(PWideChar(UnicodeString(Dir + Name)));
    if (Attributes <> DWORD(-1)) and (Attributes and FILE_ATTRIBUTE_REPARSE_POINT <> 0) then
      Exit(True);
  end;
  {$ENDIF}
  { An old one is a link to its branch, which may not be there yet. }
  if LinkTarget(Dir + 'HEAD', Target) then
    Head := 'ref:'
  else if not ReadPlainFileBytes(Dir + 'HEAD', 256, Head) then
    if FileExists(Dir + 'HEAD') then
      Head := 'ref:'
    else
      Exit(False);
  { git takes any blank after "ref:", or none, and a commit in capitals. }
  if Copy(Head, 1, 4) <> 'ref:' then
  begin
    i := 1;
    while (i <= Length(Head)) and (Head[i] in ['0'..'9', 'a'..'f', 'A'..'F']) do
      Inc(i);
    if not (i - 1 in [40, 64]) then
      Exit(False);
  end;
  Result := DirectoryExists(Dir + 'objects') and DirectoryExists(Dir + 'refs') or
    FileExists(Dir + 'commondir');
end;

{ The git directory the real path AReal is, or is in, by what is there
  and not by its name: '' for none. One kept under another name than
  .git (git init --separate-git-dir, a bare repository) has the hooks
  and the config that a .git folder has. }
function GitDirOf(const AReal: string): string;
var
  Path, Parent, Target: string;
begin
  Result := '';
  Path := ExcludeTrailingPathDelimiter(AReal);
  repeat
    { A link's own name is in the folder the link is in, and where it
      leads, a share perhaps, is not asked. }
    if not LinkTarget(Path, Target) and DirectoryExists(Path) and IsGitDir(Path) then
      Exit(Path);
    Parent := ExtractFileDir(Path);
    if (Parent = Path) or (Parent = '') then
      Break;
    Path := Parent;
  until False;
end;

{ Whether a part of APath is AName. }
function HasPart(const APath, AName: string; ANoCase: boolean): boolean;
var
  Start, i: integer;
  Part: string;
begin
  Result := False;
  Start := 1;
  for i := 1 to Length(APath) + 1 do
    if (i > Length(APath)) or IsSep(APath[i]) then
    begin
      Part := Copy(APath, Start, i - Start);
      Start := i + 1;
      if (Part = AName) or ANoCase and SameText(Part, AName) then
        Exit(True);
    end;
end;

{ How many parts APath (Slashed) has, the root one of them. }
function PartCount(const APath: string): integer;
var
  C: char;
begin
  Result := 1;
  if APath <> '/' then
    for C in APath do
      if C = '/' then
        Inc(Result);
end;

{ Whether APath is ABase or in it (both Slashed), each part compared by
  the case of the folder it is in: as long as the parts before it are the
  same, that is one folder for both. ARest is what APath has after it,
  from the separator on. }
function StartsWithPath(const APath, ABase: string; const AParts: TCaseParts;
  out ARest: string): boolean;
var
  Path, Base, One, Other: string;
  AtPath, AtBase, EndPath, EndBase, Part: integer;
begin
  Result := False;
  ARest := '';
  if (APath = '') or (ABase = '') then
    Exit;
  Path := APath;
  Base := ABase;
  if Path = '/' then
    Path := '';
  if Base = '/' then
    Base := '';
  AtPath := 1;
  AtBase := 1;
  Part := 0;
  repeat
    EndPath := PosEx('/', Path, AtPath);
    if EndPath = 0 then
      EndPath := Length(Path) + 1;
    EndBase := PosEx('/', Base, AtBase);
    if EndBase = 0 then
      EndBase := Length(Base) + 1;
    One := Copy(Path, AtPath, EndPath - AtPath);
    Other := Copy(Base, AtBase, EndBase - AtBase);
    if (One <> Other) and not (IgnoresAt(AParts, Part) and
      (AnsiUpperCase(One) = AnsiUpperCase(Other))) then
      Exit;
    if EndBase > Length(Base) then
    begin
      ARest := Copy(Path, EndPath, MaxInt);
      Exit(True);
    end;
    if EndPath > Length(Path) then
      Exit;
    AtPath := EndPath + 1;
    AtBase := EndBase + 1;
    Inc(Part);
  until False;
end;

{ Whether APath is AFolder or in it. }
function InFolder(const APath, AFolder: string; const AParts: TCaseParts): boolean;
var
  Rest: string;
begin
  Result := StartsWithPath(Slashed(APath), Slashed(AFolder), AParts, Rest);
end;

{ What tells the folder or file at APath from every other, whatever name
  it is reached by (on Windows "gittan." and "gittan " too, and the short
  name): its device and inode, on Windows its volume and file index. ''
  when there is nothing there to ask. A link's is its own: a real path
  has none, a name (NamedPath) may be one, and following it would ask the
  server of a share it leads to. }
function IdentityOf(const APath: string): string;
{$IFDEF WINDOWS}
const
  ShareAll = 7;
  OpenReparsePoint = $00200000;
  BackupSemantics = $02000000;
var
  Handle: THandle;
  Info: TByHandleFileInformation;
begin
  Result := '';
  Handle := CreateFileW(PWideChar(UnicodeString(APath)), 0, ShareAll, nil, OPEN_EXISTING,
    OpenReparsePoint or BackupSemantics, 0);
  if Handle = INVALID_HANDLE_VALUE then
    Exit;
  try
    if GetFileInformationByHandle(Handle, Info) then
      Result := IntToStr(Info.dwVolumeSerialNumber) + ':' + IntToStr(Info.nFileIndexHigh) +
        ':' + IntToStr(Info.nFileIndexLow);
  finally
    CloseHandle(Handle);
  end;
end;
{$ELSE}
var
  Info: Stat;
begin
  if FpLstat(APath, Info) = 0 then
    Result := IntToStr(Info.st_dev) + ':' + IntToStr(Info.st_ino)
  else
    Result := '';
end;
{$ENDIF}

function CaseOf(const AReal: string): TCaseParts; forward;

{ Adds to AIds the identity of each link on the way to APath, through
  the links those lead to: with one of them gone or another in its place,
  APath is another folder. }
procedure AddLinksTo(const APath: string; ADepth: integer; AIds: TStringList);
var
  Path, Named, Target, Through, Parent, Id: string;
begin
  Path := ExcludeTrailingPathDelimiter(ExpandHome(APath));
  if ADepth > 40 then
    Exit;
  repeat
    Named := NamedPath(Path, True, nil, Through);
    if (Named <> '') and LinkTarget(Named, Target) then
      Id := IdentityOf(Named)
    else
      Id := '';
    { Once each: many may lead through the same one. }
    if (Id <> '') and (AIds.IndexOf(Id) < 0) then
    begin
      AIds.Add(Id);
      if (Target <> '') and not IsAbsolute(Target) then
        Target := JoinPath(ExtractFileDir(Named), Target);
      if Target <> '' then
        AddLinksTo(Target, ADepth + 1, AIds);
    end;
    Parent := ExtractFileDir(Path);
    if (Parent = Path) or (Parent = '') then
      Break;
    Path := Parent;
  until False;
end;

{ Whether the real path AReal is one of ExtFsGuarded's or in it: by its
  name, and by what each folder on its way is, so no other spelling of
  the name gets past. A link that leads there is not, and may be looked at
  and removed as any other, but for those ExtFsGuarded is reached by. }
function IsGuarded(const AReal: string): boolean;
var
  Folder, Real, Err, Path, Parent, Id: string;
  Ids: TStringList;
  Parts: TCaseParts;
begin
  Result := False;
  if Length(ExtFsGuarded) = 0 then
    Exit;
  Parts := CaseOf(AReal);
  Ids := TStringList.Create;
  try
    for Folder in ExtFsGuarded do
      if ExtRealPath(Folder, Real, Err) then
      begin
        if InFolder(AReal, Real, Parts) then
          Exit(True);
        Id := IdentityOf(Real);
        if Id <> '' then
          Ids.Add(Id);
        AddLinksTo(Folder, 0, Ids);
      end;
    if Ids.Count = 0 then
      Exit;
    Path := ExcludeTrailingPathDelimiter(AReal);
    repeat
      Id := IdentityOf(Path);
      if (Id <> '') and (Ids.IndexOf(Id) >= 0) then
        Exit(True);
      Parent := ExtractFileDir(Path);
      if (Parent = Path) or (Parent = '') then
        Break;
      Path := Parent;
    until False;
  finally
    Ids.Free;
  end;
end;

{$IFDEF DARWIN}
function pathconf(path: PChar; name: cint): clong; cdecl; external 'c';
{$ENDIF}

{$IFDEF WINDOWS}
function GetFileInformationByHandleEx(AFile: THandle; AClass: longint; AInfo: pointer;
  ASize: DWORD): BOOL; stdcall; external 'kernel32';

{ Whether the folder ADir is one of those that tell names apart by case,
  which a folder may be set to (fsutil, and WSL for its own). False for
  one that does not answer, a share's or an older Windows's: they do
  not. }
function TellsCase(const ADir: string): boolean;
const
  CaseSensitiveInfo = 23;
  ReadAttributes = $80;
  ShareAll = 7;
  BackupSemantics = $02000000;
var
  Handle: THandle;
  Flags: DWORD;
begin
  Handle := CreateFileW(PWideChar(UnicodeString(ADir)), ReadAttributes, ShareAll, nil,
    OPEN_EXISTING, BackupSemantics, 0);
  if Handle = INVALID_HANDLE_VALUE then
    Exit(False);
  Flags := 0;
  Result := GetFileInformationByHandleEx(Handle, CaseSensitiveInfo, @Flags, SizeOf(Flags)) and
    (Flags and 1 <> 0);
  CloseHandle(Handle);
end;
{$ENDIF}

{ For each part of the real path AReal whether names are told apart by
  case in the folder it is in: a volume that ignores case may be mounted
  in one that does not, so no one answer does for the path. The RTL says
  they are told apart on macOS, whose volumes ignore case unless made
  otherwise, so each folder's volume is asked there; one that does not
  answer tells them apart, which lets in the least. On Windows each folder
  has its own say. A folder not there yet would be as the one it is in. }
function CaseOf(const AReal: string): TCaseParts;
{$IF DEFINED(DARWIN) OR DEFINED(WINDOWS)}
{$IFDEF DARWIN}
const
  PC_CASE_SENSITIVE = 11;
{$ENDIF}
var
  Path, Folder: string;
  i, First, Part: integer;
  Ignores, There: boolean;
begin
  Path := Slashed(AReal);
  Result := nil;
  SetLength(Result, PartCount(Path));
  { The root's own name, a drive's or a share's (//server/share), which is
    in no folder. }
  Result[0] := True;
  First := 1;
  {$IFDEF WINDOWS}
  if Copy(Path, 1, 2) = '//' then
    First := 4;
  {$ENDIF}
  Ignores := {$IFDEF WINDOWS}True{$ELSE}False{$ENDIF};
  There := Pos(#0, Path) = 0;
  Part := 0;
  for i := 1 to Length(Path) do
    if (Path[i] = '/') and (Part < High(Result)) then
    begin
      Inc(Part);
      Folder := Copy(Path, 1, i - 1);
      if Part = 1 then
        Folder := Folder + '/';
      if There and (Part >= First) then
      begin
        There := DirectoryExists(Folder);
        if There then
          {$IFDEF DARWIN}
          Ignores := pathconf(PChar(Folder), PC_CASE_SENSITIVE) = 0;
          {$ELSE}
          Ignores := not TellsCase(Folder);
          {$ENDIF}
      end;
      Result[Part] := Ignores;
    end;
end;
{$ELSE}
begin
  Result := nil;
  SetLength(Result, 1);
  Result[0] := not FileNameCaseSensitive;
end;
{$ENDIF}

{ Whether the last part of AFolder, which AParts is of or of a path in it,
  ignores case. }
function NameIgnoresCase(const AFolder: string; const AParts: TCaseParts): boolean;
begin
  Result := IgnoresAt(AParts, PartCount(Slashed(AFolder)) - 1);
end;

{ Whether APath (Slashed) is AReal with, after it, what the wildcards
  of AWild take: those may take several folders, so without regard to case
  only when each of them ignores it. }
function MatchesReal(const APath, AReal, AWild: string; const AParts: TCaseParts): boolean;
var
  Rest: string;
  i: integer;
  NoCase: boolean;
begin
  if not StartsWithPath(APath, AReal, AParts, Rest) then
    Exit(False);
  if AWild = '' then
    Exit(Rest = '');
  if APath = '/' then
    Rest := '/';
  NoCase := True;
  for i := PartCount(AReal) to PartCount(APath) - 1 do
    NoCase := NoCase and IgnoresAt(AParts, i);
  Result := MatchesPattern(Rest, AWild, NoCase);
end;

{ ExtPathInScope by patterns resolved already. }
function InScope(const AScope: TPathScope; const AReal: string; AWrite: boolean): boolean;
var
  Entry: TScopeEntry;
  Path, Parent, GitDir: string;
  Reals, Wilds: TStringArray;
  i: integer;
  InGit: boolean;
  Parts: TCaseParts;

  function NamesGitDir(const APattern, APatternReal: string): boolean;
  begin
    Result := HasGitPart(APattern) or (GitDir <> '') and
      HasPart(APattern, ExtractFileName(GitDir), NameIgnoresCase(GitDir, Parts)) and
      InFolder(APatternReal, GitDir, Parts);
  end;

begin
  Result := False;
  Reals := nil;
  Wilds := nil;
  if IsGuarded(AReal) then
    Exit;
  Parts := CaseOf(AReal);
  { A git directory by another name is one all the same. }
  GitDir := '';
  if AWrite then
    GitDir := GitDirOf(AReal);
  InGit := AWrite and (HasGitPart(Slashed(AReal), Parts) or (GitDir <> ''));
  for Entry in AScope.Entries do
  begin
    if Entry.ReadOnly and AWrite then
      Continue;
    if Entry.Real <> '' then
    begin
      { The pattern names a .git, or the git directory by its name, as
        the user read it: not only where a link of it leads. }
      if InGit and not NamesGitDir(Entry.Pattern, Entry.Real) then
        Continue;
      Reals := Concat(Reals, [Entry.Real]);
      Wilds := Concat(Wilds, [Entry.Wild]);
    end;
    { A pattern that names a link exactly covers the link too, not only
      where it leads, so the link can be removed or looked at. }
    if (Entry.Named <> '') and not (InGit and not NamesGitDir(Entry.Pattern, Entry.Named)) then
    begin
      Reals := Concat(Reals, [Entry.Named]);
      Wilds := Concat(Wilds, ['']);
    end;
  end;
  if Length(Reals) = 0 then
    Exit;
  { The path and each folder it is in, up to the root. }
  Path := Slashed(AReal);
  repeat
    for i := 0 to High(Reals) do
      if MatchesReal(Path, Reals[i], Wilds[i], Parts) then
        Exit(True);
    Parent := Path;
    while (Parent <> '') and (Parent[Length(Parent)] <> '/') do
      SetLength(Parent, Length(Parent) - 1);
    Parent := Slashed(Parent);
    if (Parent = Path) or (Parent = '') then
      Break;
    Path := Parent;
  until False;
end;

function ExtPathInScope(const APatterns: TStringArray; const AReal: string;
  AWrite: boolean): boolean;
begin
  Result := InScope(ScopeOf(APatterns, True, nil), AReal, AWrite);
end;

{ Whether some path is both AReal with AWild after it and BReal with BWild
  after it: the first of each is text as it is, in the second * is any text
  and ? one character (MatchesPattern). }
function PatternsMeet(const AReal, AWild, BReal, BWild: string; ANoCase: boolean): boolean;
var
  A, B: UnicodeString;
  FixedA, FixedB, i, j: integer;
  { Whether the rests of A and B after i and j characters meet, for the i
    looked at and the one after it. }
  Row, Below: array of boolean;

  { Case is told apart but for a to z, as MatchesPattern has it. }
  function Text(const AFixed, ARest: string; out AFixedLen: integer): UnicodeString;
  begin
    if ANoCase then
      Result := UTF8Decode(LowerCase(AFixed))
    else
      Result := UTF8Decode(AFixed);
    AFixedLen := Length(Result);
    if ANoCase then
      Result := Result + UTF8Decode(LowerCase(ARest))
    else
      Result := Result + UTF8Decode(ARest);
  end;

  function Star(const S: UnicodeString; AFixed, AAt: integer): boolean;
  begin
    Result := (AAt > AFixed) and (AAt <= Length(S)) and (S[AAt] = '*');
  end;

  function Same: boolean;
  begin
    Result := (A[i + 1] = B[j + 1]) or (i + 1 > FixedA) and (A[i + 1] = '?') or
      (j + 1 > FixedB) and (B[j + 1] = '?');
  end;

begin
  A := Text(AReal, AWild, FixedA);
  B := Text(BReal, BWild, FixedB);
  SetLength(Row, Length(B) + 1);
  SetLength(Below, Length(B) + 1);
  for i := Length(A) downto 0 do
  begin
    for j := Length(B) downto 0 do
      if (i = Length(A)) and (j = Length(B)) then
        Row[j] := True
      else if Star(A, FixedA, i + 1) then
        Row[j] := Below[j] or (j < Length(B)) and Row[j + 1]
      else if Star(B, FixedB, j + 1) then
        Row[j] := Row[j + 1] or (i < Length(A)) and Below[j]
      else
        Row[j] := (i < Length(A)) and (j < Length(B)) and Same and Below[j + 1];
    Below := Copy(Row);
  end;
  Result := Below[0];
end;

{ Asked for the question, so before anything is granted: of the network
  shares only those the user's own home folder and files are on are
  looked at. A pattern on another covers none of them, but may be a git
  directory named apart from its work tree, which is not looked at
  there: it is warned of all the same. }
function RunsPrograms(const AScope: TPathScope; const AHome: TStringArray): boolean;
const
  { What git and the shells read as they start, under the home folder. }
  Files: array[0..10] of string = ('.gitconfig', '.config/git/config', '.profile',
    '.bashrc', '.bash_profile', '.zshrc', '.zshenv', '.zprofile',
    '.bash_login', '.zlogin', '.config/fish/config.fish');
  { And a folder fish reads every .fish of. }
  FishSnippets = '~/.config/fish/conf.d';
var
  Entry: TScopeEntry;
  Name, Real, Git, Snippets: string;
  Fish: TPathScope;
  NoCase: boolean;

  { The real path of APath, of the home folder; False for one that a link
    leads to another share, which is not asked. }
  function OwnPath(const APath: string): boolean;
  var
    Err, Through: string;
    Folder: boolean;
  begin
    Result := ResolvePath(APath, False, AHome, Real, Err, Through, Folder);
  end;

  function Elsewhere(const APath: string): boolean;
  var
    Share: string;
  begin
    Share := UncRoot(APath);
    Result := (Share <> '') and not SameText(Share, AHome[0]);
  end;

begin
  Fish := ScopeOf([FishSnippets], False, AHome);
  Snippets := Fish.Entries[0].Real;
  NoCase := (Snippets <> '') and NameIgnoresCase(Snippets, CaseOf(Snippets));
  for Entry in AScope.Entries do
  begin
    if Entry.ReadOnly then
      Continue;
    if Elsewhere(ExpandHome(Trim(Entry.Pattern))) or Elsewhere(Entry.Real) then
      Exit(True);
    {$IFDEF WINDOWS}
    { Nor is one that a link leads to a share. }
    if Entry.Real = '' then
      Exit(True);
    {$ENDIF}
    if HasGitPart(Entry.Pattern) then
      Exit(True);
    if Entry.Real = '' then
      Continue;
    Git := GitDirOf(Entry.Real);
    if (Git <> '') and HasPart(Entry.Pattern, ExtractFileName(Git),
      NameIgnoresCase(Git, CaseOf(Entry.Real))) then
      Exit(True);
    { One in it, by whatever name, or one that takes its files. }
    if InScope(Fish, Entry.Real, True) then
      Exit(True);
    { Or whose wildcards take one of them, by whatever name. }
    if (Snippets <> '') and (Entry.Wild <> '') and
      PatternsMeet(Entry.Real, Entry.Wild, Snippets, '/*.fish', NoCase) then
      Exit(True);
  end;
  if OwnPath(FishSnippets + '/gittan.fish') and InScope(AScope, Real, True) then
    Exit(True);
  for Name in Files do
    if OwnPath('~/' + Name) and InScope(AScope, Real, True) then
      Exit(True);
  Result := False;
end;

{ The share the home folder is on, '' for none. }
function HomeShare: TStringArray;
begin
  Result := [UncRoot(ExpandHome('~'))];
end;

function ExtPathsRunPrograms(const APatterns: TStringArray): boolean;
begin
  Result := RunsPrograms(ScopeOf(APatterns, False, HomeShare), HomeShare);
end;

function HasShare(const AList: TStringArray; const AShare: string): boolean;
var
  Share: string;
begin
  for Share in AList do
    if SameText(Share, AShare) then
      Exit(True);
  Result := False;
end;

function ExtPathsAsk(const APatterns, AShares: TStringArray): TExtPathsAsked;
var
  Scope: TPathScope;
  Entry: TScopeEntry;
  Told: TStringArray;
  Share: string;
begin
  Result := Default(TExtPathsAsked);
  Scope := ScopeOf(APatterns, False, Concat(HomeShare, AShares));
  Result.Lead := LeadOf(Scope);
  Result.Shares := Scope.Shares;
  Result.Runs := RunsPrograms(Scope, HomeShare);
  Told := HomeShare;
  for Entry in Scope.Entries do
  begin
    Result.Reals := Concat(Result.Reals, [Entry.Real]);
    Result.Names := Concat(Result.Names, [Entry.Named]);
    Told := Concat(Told, [UncRoot(ExpandHome(Trim(Entry.Pattern)))]);
  end;
  for Share in Scope.Shares do
    if not HasShare(Told, Share) then
      Result.LedTo := Concat(Result.LedTo, [Share]);
end;

function ExtPathsAsAsked(const AAsked, ANow: TExtPathsAsked): boolean;

  { One not looked at, as it is on a share, is there now. }
  function Same(const AWas, AIs: TStringArray): boolean;
  var
    i: integer;
  begin
    if Length(AWas) <> Length(AIs) then
      Exit(False);
    for i := 0 to High(AWas) do
      if (AWas[i] <> AIs[i]) and ((AWas[i] <> '') or (UncRoot(AIs[i]) = '')) then
        Exit(False);
    Result := True;
  end;

var
  Share: string;
begin
  Result := Same(AAsked.Reals, ANow.Reals) and Same(AAsked.Names, ANow.Names) and
    (AAsked.Runs or not ANow.Runs);
  if Result then
    for Share in ANow.Shares do
      if not HasShare(AAsked.Shares, Share) then
        Exit(False);
end;

{ ---------------------------------------------------------------------------
  The operations
  --------------------------------------------------------------------------- }

function TimeJson(ATime: TDateTime): TJSONData;
begin
  if ATime <= 0 then
    Result := TJSONNull.Create
  else
    Result := TJSONString.Create(FormatDateTime('yyyy"-"mm"-"dd"T"hh":"nn":"ss"Z"',
      LocalTimeToUniversal(ATime)));
end;

procedure Refuse(const AOp, AText: string);
begin
  raise Exception.Create('Gittan.fs.' + AOp + ': ' + AText);
end;

{ Before the disk is changed: not for an extension unloaded since. }
procedure CheckCurrent(const AOp: string);
begin
  if Assigned(ExtFsAbandoned) and ExtFsAbandoned() then
    Refuse(AOp, 'the extension was unloaded');
end;

{ Refuses APath, whose real path AReal is not in scope for AWrite: one
  that may be read is said to be so. }
procedure RefuseScope(const AScope: TPathScope; const AOp, APath, AReal: string;
  AWrite: boolean);
begin
  if IsGuarded(AReal) then
    Refuse(AOp, APath + ' is Gittan''s own (its settings, the grants, the extensions), ' +
      'which no extension may use');
  if AWrite and (HasGitPart(Slashed(AReal), CaseOf(AReal)) or (GitDirOf(AReal) <> '')) and
    InScope(AScope, AReal, False) then
    Refuse(AOp, APath + ' is in a .git folder or another of git''s own, which a path of ' +
      '@paths has to name to be written in');
  if AWrite and InScope(AScope, AReal, False) then
    Refuse(AOp, APath + ' may only be read (@paths)');
  Refuse(AOp, APath + ' is outside the paths this extension may use (@paths)');
end;

{ The folder AReal is in, held open until it is freed (TExtFolder), with
  the name of AReal there, '' for a root: what was checked by its path is
  then worked with in that folder, whatever is put at the path. }
function FolderOf(const AOp, APath, AReal: string; out AName: string): TExtFolder;
var
  Dir: string;
begin
  Dir := ExtractFileDir(ExcludeTrailingPathDelimiter(AReal));
  AName := ExtractFileName(ExcludeTrailingPathDelimiter(AReal));
  if AName = '' then
    Dir := AReal;
  try
    Result := TExtFolder.Open(Dir);
  except
    on E: EExtFolder do
      if E.NothingThere then
        Refuse(AOp, 'the folder of ' + APath + ' does not exist')
      else
        Refuse(AOp, 'the folder of ' + APath + ' could not be opened: ' + E.Message);
  end;
end;

{ Refuses APath when it goes back over the file AThrough (ResolvePath),
  as the system does. One outside the paths is not told of, as that
  would say what is there. }
procedure RefuseThrough(const AScope: TPathScope; const AOp, APath, AThrough: string);
begin
  if AThrough = '' then
    Exit;
  if InScope(AScope, AThrough, False) then
    if FileExists(AThrough) then
      Refuse(AOp, APath + ' goes through ' + AThrough + ', which is no folder')
    else
      Refuse(AOp, APath + ' goes through ' + AThrough + ', which is not there');
  { The system would refuse it too; why is not told of, as it is outside
    the paths. }
  Refuse(AOp, APath + ' is outside the paths this extension may use (@paths)');
end;

{ The real path of APath, in scope for AWrite, or an exception. AFolder
  as ResolvePath has it. }
function ScopedPath(const AScope: TPathScope; const AOp, APath: string;
  AWrite: boolean; out AFolder: boolean): string;
var
  Err, Through: string;
begin
  if APath = '' then
    Refuse(AOp, 'a path is expected');
  if not ResolvePath(APath, False, AScope.Shares, Result, Err, Through, AFolder) then
    Refuse(AOp, Err);
  RefuseThrough(AScope, AOp, APath, Through);
  if not InScope(AScope, Result, AWrite) then
    RefuseScope(AScope, AOp, APath, Result, AWrite);
end;

{ Whether AReal is no plain file: a FIFO, a socket or a device, which an
  open would wait on or read without end. }
function IsSpecialFile(const AReal: string): boolean;
{$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
var
  Info: Stat;
begin
  Result := (FpStat(AReal, Info) = 0) and not FpS_ISREG(Info.st_mode) and
    not FpS_ISDIR(Info.st_mode);
end;
{$ELSE}
begin
  Result := False;
end;
{$ENDIF}

function ReadText(const AOp, AReal, APath: string): TJSONData;
var
  Data: RawByteString;
  Folder: TExtFolder;
  Name: string;
begin
  if DirectoryExists(AReal) then
    Refuse(AOp, APath + ' is a folder');
  if not FileExists(AReal) then
    Refuse(AOp, APath + ' does not exist');
  Data := '';
  Folder := FolderOf(AOp, APath, AReal, Name);
  try
    try
      { The open does not wait on a FIFO, and the type and the size are
        asked of the handle read. }
      if not Folder.ReadFile(Name, ExtFsReadLimit, Data) then
      begin
        if IsSpecialFile(AReal) then
          Refuse(AOp, APath + ' is no plain file');
        if Folder.Entry(Name).Size > ExtFsReadLimit then
          Refuse(AOp, APath + ' is larger than ' + IntToStr(ExtFsReadLimit shr 20) + ' MB');
        Refuse(AOp, APath + ' could not be read');
      end;
    except
      on E: EExtFolder do
        Refuse(AOp, APath + ' could not be read: ' + E.Message);
    end;
  finally
    Folder.Free;
  end;
  Result := TJSONString.Create(string(Data));
end;

{ One open that makes the file when it is not there, and with AAppend
  neither truncates nor seeks: two appends to a file not yet there both
  land, where a check for it and then a create let the second truncate
  what the first wrote. }
procedure WriteText(const AOp, AReal, APath, AData: string; AAppend: boolean);
var
  Folder: TExtFolder;
  Name: string;
begin
  if DirectoryExists(AReal) then
    Refuse(AOp, APath + ' is a folder');
  { An open for writing would wait on a FIFO for a reader. }
  if IsSpecialFile(AReal) then
    Refuse(AOp, APath + ' is no plain file');
  Folder := FolderOf(AOp, APath, AReal, Name);
  try
    CheckCurrent(AOp);
    try
      if not Folder.WriteFile(Name, RawByteString(AData), AAppend) then
        Refuse(AOp, APath + ' is no plain file');
    except
      on E: EExtFolder do
        Refuse(AOp, APath + ' could not be written: ' + E.Message);
    end;
  finally
    Folder.Free;
  end;
end;

function EntryJson(const AEntry: TExtEntry; AWithName: boolean): TJSONObject;
var
  IsDir: boolean;
begin
  Result := TJSONObject.Create;
  IsDir := AEntry.Dir;
  if AWithName then
  begin
    IsDir := IsDir or AEntry.LinkToDir;
    Result.Add('name', AEntry.Name);
  end;
  Result.Add('dir', IsDir);
  if not AWithName then
    Result.Add('file', not IsDir);
  Result.Add('link', AEntry.Link);
  Result.Add('size', AEntry.Size);
  Result.Add('modified', TimeJson(AEntry.Modified));
end;

function ListDir(const AOp, AReal, APath: string): TJSONData;
var
  Folder: TExtFolder;
  Entries: TExtEntries;
  Names: TStringList;
  Arr: TJSONArray;
  i: integer;
begin
  if not DirectoryExists(AReal) then
    Refuse(AOp, APath + ' is no folder');
  { A folder that cannot be read, or not to its end, is no empty or
    short one. }
  try
    Folder := TExtFolder.Open(AReal);
    try
      Entries := Folder.Entries;
    finally
      Folder.Free;
    end;
  except
    on E: EExtFolder do
      Refuse(AOp, APath + ' could not be listed: ' + E.Message);
  end;
  Names := TStringList.Create;
  Arr := TJSONArray.Create;
  try
    { With their place in Entries. }
    for i := 0 to High(Entries) do
      Names.AddObject(Entries[i].Name, TObject(PtrUInt(i)));
    Names.Sort;
    for i := 0 to Names.Count - 1 do
      Arr.Add(EntryJson(Entries[PtrUInt(Names.Objects[i])], True));
    Result := Arr;
    Arr := nil;
  finally
    Arr.Free;
    Names.Free;
  end;
end;

{ What is at AReal itself, null for nothing: the name asked of as it is,
  * and ? in it no wildcards; an error other than none being there, such
  as a folder that may not be looked in, is refused. }
function StatPath(const AOp, AReal, APath: string): TJSONData;
var
  Folder: TExtFolder;
  Name: string;
begin
  Result := nil;
  Name := ExtractFileName(ExcludeTrailingPathDelimiter(AReal));
  try
    if Name = '' then
      Folder := TExtFolder.Open(AReal)
    else
      Folder := TExtFolder.Open(ExtractFileDir(ExcludeTrailingPathDelimiter(AReal)));
    try
      Result := EntryJson(Folder.Entry(Name), False);
    finally
      Folder.Free;
    end;
  except
    on E: EExtFolder do
      if E.NothingThere then
        Result := TJSONNull.Create
      else
        Refuse(AOp, APath + ' could not be looked at: ' + E.Message);
  end;
end;

type
  { What MakeDir asks of each folder it is about to make. }
  TMakeCheck = class
    Scope: TPathScope;
    Op: string;
    procedure MayMake(const ADir: string);
  end;

procedure TMakeCheck.MayMake(const ADir: string);
begin
  if not InScope(Scope, ADir, True) then
    Refuse(Op, 'the folder ' + ADir + ' it would make is outside the paths this ' +
      'extension may use (@paths)');
  CheckCurrent(Op);
end;

procedure MakeDir(const AScope: TPathScope; const AOp, AReal, APath: string);
var
  Dir: string;
  Check: TMakeCheck;
begin
  if FileExists(AReal) and not DirectoryExists(AReal) then
    Refuse(AOp, APath + ' is a file');
  CheckCurrent(AOp);
  Check := TMakeCheck.Create;
  try
    Check.Scope := AScope;
    Check.Op := AOp;
    { Every folder made on the way has to be in scope too, all of them
      before the first is made. }
    Dir := AReal;
    while not DirectoryExists(Dir) do
    begin
      Check.MayMake(Dir);
      if ExtractFileDir(ExcludeTrailingPathDelimiter(Dir)) = Dir then
        Break;
      Dir := ExtractFileDir(ExcludeTrailingPathDelimiter(Dir));
    end;
    try
      TExtFolder.Make(AReal, @Check.MayMake).Free;
    except
      on E: EExtFolder do
        Refuse(AOp, APath + ' could not be made: ' + E.Message);
    end;
  finally
    Check.Free;
  end;
end;

{ The entry the path names itself, a link not followed: its folder is
  taken to its real path, its name kept. A separator after it names a
  folder, as it does to the system: nothing else goes then. }
procedure RemovePath(const AScope: TPathScope; const AOp, APath: string);
var
  Path, Name, Dir, Target, Err, Through: string;
  Folder: TExtFolder;
  Entry: TExtEntry;
  FolderOnly, LinkFolder: boolean;
begin
  Entry := Default(TExtEntry);
  Path := APath;
  while (Length(Path) > 1) and IsSep(Path[Length(Path)]) do
    SetLength(Path, Length(Path) - 1);
  FolderOnly := Length(Path) < Length(APath);
  Name := ExtractFileName(Path);
  if (Name = '') or (Name = '.') or (Name = '..') or (Path = '~') then
    Refuse(AOp, APath + ' names no file or folder');
  if not ResolvePath(ExtractFileDir(Path), False, AScope.Shares, Dir, Err, Through, LinkFolder) then
    Refuse(AOp, Err);
  RefuseThrough(AScope, AOp, APath, Through);
  Target := JoinPath(Dir, Name);
  if not InScope(AScope, Target, True) then
    RefuseScope(AScope, AOp, APath, Target, True);
  try
    Folder := TExtFolder.Open(Dir);
    try
      Entry := Folder.Entry(Name);
      if FolderOnly and (Entry.Link or not Entry.Dir) then
        Refuse(AOp, APath + ' is no folder');
      CheckCurrent(AOp);
      Folder.Remove(Name, Entry.Dir and not Entry.Link);
    finally
      Folder.Free;
    end;
  except
    on E: EExtFolder do
      if E.NothingThere then
        Refuse(AOp, APath + ' does not exist')
      else if Entry.Dir and not Entry.Link then
        Refuse(AOp, APath + ' could not be removed (a folder has to be empty)')
      else
        Refuse(AOp, APath + ' could not be removed: ' + E.Message);
  end;
end;

function ExtFsRun(const APatterns: TStringArray; const AOp, APath, AData: string;
  const ALead: string): string;
var
  Value: TJSONData;
  Envelope: TJSONObject;
  Real, Named: string;
  Scope: TPathScope;
  Folder: boolean;

  function NameInScope(out AName: string): boolean;
  var
    Through: string;
  begin
    AName := NamedPath(APath, False, Scope.Shares, Through);
    RefuseThrough(Scope, AOp, APath, Through);
    Result := (AName <> '') and InScope(Scope, AName, False);
  end;

begin
  Value := nil;
  { Checked by the path and done by the path again, another program
    could put a link on the way between the two: not done at all. }
  if not ExtFolderHeld then
    Refuse(AOp, ExtFsUnavailable);
  { The system would take a name up to its NUL: another file. }
  if Pos(#0, APath) > 0 then
    Refuse(AOp, 'a path may hold no NUL');
  { Resolved here alone: what was compared is what is gone by. }
  Scope := ScopeOf(APatterns, ALead = '', SharesOfLead(ALead));
  if (ALead <> '') and (LeadOf(Scope) <> ALead) then
    Refuse(AOp, 'a path of @paths leads elsewhere than when it was allowed; reload the ' +
      'extensions to be asked again');
  if AOp = 'remove' then
  begin
    if APath = '' then
      Refuse(AOp, 'a path is expected');
    RemovePath(Scope, AOp, APath);
  end
  else if (AOp = 'stat') and (APath <> '') and not NamesFolder(APath) and
    NameInScope(Named) then
    { What is at the name, a link as a link, when the name itself is in
      scope: before where it leads is asked for, which may be outside
      the paths, or nowhere (a loop), for a link list shows and remove
      takes. }
    Value := StatPath(AOp, Named, APath)
  else
  begin
    Real := ScopedPath(Scope, AOp, APath,
      (AOp = 'write') or (AOp = 'append') or (AOp = 'mkdir'), Folder);
    if (NamesFolder(APath) or Folder) and (AOp <> 'mkdir') and (AOp <> 'list') and
      not DirectoryExists(Real) then
    begin
      if AOp <> 'stat' then
        Refuse(AOp, APath + ' names a folder, and there is none');
      Value := TJSONNull.Create;
    end
    else if AOp = 'read' then
      Value := ReadText(AOp, Real, APath)
    else if (AOp = 'write') or (AOp = 'append') then
      WriteText(AOp, Real, APath, AData, AOp = 'append')
    else if AOp = 'list' then
      Value := ListDir(AOp, Real, APath)
    else if AOp = 'stat' then
      { The name is not in scope (a pattern names where it leads). }
      Value := StatPath(AOp, Real, APath)
    else if AOp = 'mkdir' then
      MakeDir(Scope, AOp, Real, APath)
    else
      Refuse(AOp, 'no such operation');
  end;
  if Value = nil then
    Value := TJSONNull.Create;
  Envelope := TJSONObject.Create(['value', Value]);
  try
    Result := Envelope.AsJSON;
  finally
    Envelope.Free;
  end;
end;

end.
