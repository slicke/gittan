unit gittan.ext.folder;

{** A folder held open while Gittan.fs works in it. gittan.ext.fs checks
  the real path of what an extension names, which has no link in it, and
  then acts; between the two another program can put a link in place of
  a folder on the way, and the same name leads elsewhere. So the folder
  is opened from the root down, a part at a time and no link followed,
  and what is done is done in the folder that was opened, not by the
  path. On Linux and macOS with the *at calls of the system; on Windows
  every folder on the way is kept open without letting others rename or
  delete it, so the path stays what it was. Elsewhere (Haiku, the BSDs)
  by the path, as the runtime has no such calls there. No LCL. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, gittan.textfile
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}, BaseUnix{$ENDIF}
  {$IFDEF WINDOWS}, Windows{$ENDIF};

{$IF DEFINED(DARWIN) OR (DEFINED(LINUX) AND (DEFINED(CPUX86_64) OR DEFINED(CPUAARCH64)))}
  {$DEFINE ATCALLS}
{$ENDIF}

const
  {** Whether a folder is held here, so that what is done in it is done
    where its path was checked: false where it goes by the path (Haiku,
    the BSDs), where gittan.ext.fs refuses every operation. }
  ExtFolderHeld = {$IF DEFINED(ATCALLS) OR DEFINED(WINDOWS)}True{$ELSE}False{$ENDIF};

type
  {** What the system refused, with its error in Code. }
  EExtFolder = class(Exception)
  public
    Code: longint;
    constructor CreateCode(ACode: longint);
    {** Whether it says only that nothing is there. }
    function NothingThere: boolean;
  end;

  {** An entry as it is: a link as the link, with LinkToDir when it leads
    to a folder. Modified is local time. }
  TExtEntry = record
    Name: string;
    Dir, Link, LinkToDir: boolean;
    Size: Int64;
    Modified: TDateTime;
  end;
  TExtEntries = array of TExtEntry;

  {** Asked before the folder ADir is made: raises to refuse it. }
  TExtMayMake = procedure(const ADir: string) of object;

  { TExtFolder }

  TExtFolder = class
  private
    FPath: string;
    {$IFDEF WINDOWS}
    FHeld: array of THandle;
    procedure Hold(const APath: string; AFile: boolean);
    {$ELSE}
    FFd: cint;
    function OpenAt(const AName: string; AFlags: cint; AMode: TMode): cint;
    function StatAt(const AName: string; AFollow: boolean; out AInfo: Stat): boolean;
    function EntryAt(const AName: string; AFollow: boolean): TExtEntry;
    {$ENDIF}
    procedure Walk(const ADir: string; AMayMake: TExtMayMake);
  public
    {** Opens ADir, a real path (no link in it, whole). Raises EExtFolder
      for one that is not there or has a link in it by now. }
    constructor Open(const ADir: string);
    {** The same, made with the folders on the way where they are not
      there, AMayMake asked of each. }
    constructor Make(const ADir: string; AMayMake: TExtMayMake);
    destructor Destroy; override;
    {** What is at AName in it ('' for the folder itself), not followed. }
    function Entry(const AName: string): TExtEntry;
    {** Every entry but . and .., in the order the system gives them. A
      folder that cannot be read to its end raises: it is no short one. }
    function Entries: TExtEntries;
    {** The plain file AName, at most AMaxBytes of it. False for one that
      is larger or not plain; a link raises, and so does a file with
      another name, a hard link, which may be anywhere. }
    function ReadFile(const AName: string; AMaxBytes: Int64; out ABytes: RawByteString): boolean;
    {** AData as the whole of AName, or with AAppend at its end in writes
      that neither truncate nor seek, the file made when it is not there.
      False for what is no plain file; a link raises, and so does a file
      with another name, a hard link, which may be anywhere. }
    function WriteFile(const AName: string; const AData: RawByteString;
      AAppend: boolean): boolean;
    {** Removes AName itself: an empty folder with ADir, else a file or a
      link. }
    procedure Remove(const AName: string; ADir: boolean);
    property Path: string read FPath;
  end;

implementation

uses
  {$IFDEF LINUX}syscall,{$ENDIF}
  DateUtils;

{$WARN SYMBOL_PLATFORM OFF}

const
  HardLinked = 'it has another name elsewhere (a hard link), which may be outside the ' +
    'paths';

constructor EExtFolder.CreateCode(ACode: longint);
begin
  Create(SysErrorMessage(ACode));
  Code := ACode;
end;

function EExtFolder.NothingThere: boolean;
begin
  {$IFDEF WINDOWS}
  { ERROR_FILE_NOT_FOUND, ERROR_PATH_NOT_FOUND, ERROR_NO_MORE_FILES }
  Result := (Code = 2) or (Code = 3) or (Code = 18);
  {$ELSE}
  { Compared one by one, not as a set: Haiku's error numbers are negative
    (B_ENTRY_NOT_FOUND), which no set holds. }
  Result := (Code = ESysENOENT) or (Code = ESysENOTDIR);
  {$ENDIF}
end;

constructor TExtFolder.Open(const ADir: string);
begin
  {$IFNDEF WINDOWS}
  FFd := -1;
  {$ENDIF}
  Walk(ADir, nil);
end;

constructor TExtFolder.Make(const ADir: string; AMayMake: TExtMayMake);
begin
  {$IFNDEF WINDOWS}
  FFd := -1;
  {$ENDIF}
  Walk(ADir, AMayMake);
end;

{$IFNDEF WINDOWS}

const
  {$IF DEFINED(DARWIN)}
  FlagNoFollow = $100;
  FlagDirectory = $100000;
  FlagCloExec = $1000000;
  { O_SEARCH: a folder that may be gone through and not listed opens. }
  FlagThrough = $40000000;
  AtNoFollow = $20;
  AtRemoveDir = $80;
  {$ELSEIF DEFINED(ATCALLS)}
  {$IFDEF CPUAARCH64}
  FlagNoFollow = &100000;
  FlagDirectory = &40000;
  CallStatAt = 79;
  {$ELSE}
  FlagNoFollow = &400000;
  FlagDirectory = &200000;
  CallStatAt = 262;
  {$ENDIF}
  FlagCloExec = &2000000;
  { O_PATH, for the same. }
  FlagThrough = &10000000;
  AtNoFollow = $100;
  AtRemoveDir = $200;
  {$ELSE}
  FlagNoFollow = 0;
  FlagCloExec = 0;
  {$ENDIF}

{$IFDEF DARWIN}
function c_openat(fd: cint; path: PChar; flags: cint): cint; cdecl; varargs;
  external 'c' name 'openat';
function mkdirat(fd: cint; path: PChar; mode: TMode): cint; cdecl; external 'c';
function unlinkat(fd: cint; path: PChar; flag: cint): cint; cdecl; external 'c';
{ By their plain names on x86_64 too, whose records have 32-bit inode
  numbers: the runtime's stat, readdir and closedir there, and its Stat
  and Dirent, are those, not the $INODE64 ones of the C headers. }
function fstatat(fd: cint; path: PChar; buf: PStat; flag: cint): cint; cdecl; external 'c';
function fdopendir(fd: cint): pDir; cdecl; external 'c';
{$ENDIF}

procedure Failed;
begin
  raise EExtFolder.CreateCode(fpgeterrno);
end;

function Below(const APath, AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(APath) + AName;
end;

function TExtFolder.OpenAt(const AName: string; AFlags: cint; AMode: TMode): cint;
begin
  repeat
    {$IF DEFINED(DARWIN)}
    Result := c_openat(FFd, PChar(AName), AFlags or FlagNoFollow or FlagCloExec, cint(AMode));
    {$ELSEIF DEFINED(ATCALLS)}
    Result := do_syscall(syscall_nr_openat, FFd, TSysParam(PChar(AName)),
      AFlags or FlagNoFollow or FlagCloExec, AMode);
    {$ELSE}
    Result := FpOpen(Below(FPath, AName), AFlags, AMode);
    {$ENDIF}
  until (Result >= 0) or (fpgeterrno <> ESysEINTR);
end;

function TExtFolder.StatAt(const AName: string; AFollow: boolean; out AInfo: Stat): boolean;
{$IFDEF ATCALLS}
var
  Flag: cint;
{$ENDIF}
begin
  {$IFDEF ATCALLS}
  if AFollow then
    Flag := 0
  else
    Flag := AtNoFollow;
  {$ENDIF}
  {$IF DEFINED(DARWIN)}
  Result := fstatat(FFd, PChar(AName), @AInfo, Flag) = 0;
  {$ELSEIF DEFINED(ATCALLS)}
  Result := do_syscall(CallStatAt, FFd, TSysParam(PChar(AName)), TSysParam(@AInfo), Flag) = 0;
  {$ELSE}
  if AFollow then
    Result := FpStat(Below(FPath, AName), AInfo) = 0
  else
    Result := FpLStat(Below(FPath, AName), AInfo) = 0;
  {$ENDIF}
end;

procedure TExtFolder.Walk(const ADir: string; AMayMake: TExtMayMake);
var
  Parts: TStringArray;
  Part, Next: string;
  {$IFDEF ATCALLS}
  Fd: cint;

  function OpenPart: boolean;
  begin
    Fd := OpenAt(Part, O_RDONLY or FlagDirectory or FlagThrough, 0);
    Result := Fd >= 0;
  end;

  procedure MakePart;
  begin
    {$IFDEF DARWIN}
    if (mkdirat(FFd, PChar(Part), &777) <> 0) and (fpgeterrno <> ESysEEXIST) then
    {$ELSE}
    if (do_syscall(syscall_nr_mkdirat, FFd, TSysParam(PChar(Part)), &777) <> 0) and
      (fpgeterrno <> ESysEEXIST) then
    {$ENDIF}
      Failed;
  end;
  {$ELSE}
  Info: Stat;
  {$ENDIF}

begin
  FPath := '/';
  {$IFDEF ATCALLS}
  FFd := FpOpen(PChar('/'), O_RDONLY or FlagDirectory or FlagThrough or FlagCloExec);
  if FFd < 0 then
    Failed;
  {$ENDIF}
  Parts := ADir.Split(['/'], TStringSplitOptions.ExcludeEmpty);
  for Part in Parts do
  begin
    Next := Below(FPath, Part);
    {$IFDEF ATCALLS}
    if not OpenPart then
    begin
      if (AMayMake = nil) or (fpgeterrno <> ESysENOENT) then
        Failed;
      AMayMake(Next);
      MakePart;
      if not OpenPart then
        Failed;
    end;
    FpClose(FFd);
    FFd := Fd;
    {$ELSE}
    if FpStat(Next, Info) <> 0 then
    begin
      if (AMayMake = nil) or (fpgeterrno <> ESysENOENT) then
        Failed;
      AMayMake(Next);
      if (FpMkdir(Next, &777) <> 0) and (fpgeterrno <> ESysEEXIST) then
        Failed;
      { Put there meanwhile, it need not be a folder. }
      if FpStat(Next, Info) <> 0 then
        Failed;
      if not FpS_ISDIR(Info.st_mode) then
        raise EExtFolder.CreateCode(ESysENOTDIR);
    end
    else if not FpS_ISDIR(Info.st_mode) then
      raise EExtFolder.CreateCode(ESysENOTDIR);
    {$ENDIF}
    FPath := Next;
  end;
end;

destructor TExtFolder.Destroy;
begin
  if FFd >= 0 then
    FpClose(FFd);
  inherited Destroy;
end;

function TExtFolder.EntryAt(const AName: string; AFollow: boolean): TExtEntry;
var
  Info: Stat;
begin
  Result := Default(TExtEntry);
  Result.Name := AName;
  if not StatAt(AName, False, Info) then
    Failed;
  Result.Dir := FpS_ISDIR(Info.st_mode);
  Result.Link := FpS_ISLNK(Info.st_mode);
  Result.Size := Info.st_size;
  Result.Modified := UniversalTimeToLocal(UnixToDateTime(Info.st_mtime));
  Result.LinkToDir := AFollow and Result.Link and StatAt(AName, True, Info) and
    FpS_ISDIR(Info.st_mode);
end;

function TExtFolder.Entry(const AName: string): TExtEntry;
begin
  if AName = '' then
    Result := EntryAt('.', False)
  else
    Result := EntryAt(AName, False);
end;

function TExtFolder.Entries: TExtEntries;
var
  Count: integer;

  procedure Add(const AName: string);
  var
    Item: TExtEntry;
  begin
    if (AName = '.') or (AName = '..') or (AName = '') then
      Exit;
    try
      Item := EntryAt(AName, True);
    except
      { Removed since the folder gave its name. }
      on E: EExtFolder do
        if E.NothingThere then
          Exit
        else
          raise;
    end;
    if Count = Length(Result) then
      SetLength(Result, Count * 2 + 16);
    Result[Count] := Item;
    Inc(Count);
  end;

{$IF DEFINED(LINUX) AND DEFINED(ATCALLS)}
const
  { linux_dirent64: the inode, the offset, the record's length, the type
    and the name. }
  LengthAt = 16;
  NameAt = 19;
var
  Fd: cint;
  Buffer: array[0..32767] of byte;
  Got, At: TSysResult;
begin
  Result := nil;
  Count := 0;
  Fd := OpenAt('.', O_RDONLY or FlagDirectory, 0);
  if Fd < 0 then
    Failed;
  try
    repeat
      Got := do_syscall(syscall_nr_getdents64, Fd, TSysParam(@Buffer[0]), SizeOf(Buffer));
      if Got < 0 then
        Failed;
      At := 0;
      while At < Got do
      begin
        Add(string(PChar(@Buffer[At + NameAt])));
        Inc(At, PWord(@Buffer[At + LengthAt])^);
      end;
    until Got = 0;
  finally
    FpClose(Fd);
  end;
  SetLength(Result, Count);
end;
{$ELSE}
var
  Dir: pDir;
  Item: pDirent;
  {$IFDEF ATCALLS}
  Fd: cint;
  {$ENDIF}
begin
  Result := nil;
  Count := 0;
  {$IFDEF ATCALLS}
  Fd := OpenAt('.', O_RDONLY or FlagDirectory, 0);
  if Fd < 0 then
    Failed;
  Dir := fdopendir(Fd);
  if Dir = nil then
  begin
    FpClose(Fd);
    Failed;
  end;
  {$ELSE}
  Dir := FpOpendir(FPath);
  if Dir = nil then
    Failed;
  {$ENDIF}
  try
    repeat
      { nil at the end and for an error, which errno tells apart. }
      fpseterrno(0);
      Item := FpReaddir(Dir^);
      if Item = nil then
        if fpgeterrno <> 0 then
          Failed
        else
          Break;
      Add(string(PChar(@Item^.d_name)));
    until False;
  finally
    FpClosedir(Dir^);
  end;
  SetLength(Result, Count);
end;
{$ENDIF}

function TExtFolder.ReadFile(const AName: string; AMaxBytes: Int64;
  out ABytes: RawByteString): boolean;
var
  Fd: cint;
  Info: Stat;
begin
  { Without waiting: a FIFO would hold the open until a writer came. }
  Fd := OpenAt(AName, O_RDONLY or O_NONBLOCK, 0);
  if Fd < 0 then
    Failed;
  try
    if (FpFStat(Fd, Info) = 0) and FpS_ISREG(Info.st_mode) and (Info.st_nlink > 1) then
      raise EExtFolder.Create(HardLinked);
    Result := ReadPlainHandleBytes(Fd, AMaxBytes, ABytes);
  finally
    FpClose(Fd);
  end;
end;

{$IFDEF HAIKU}
var
  { Haiku finds the end of the file before it locks it, so of two appends
    at once the second may land on the first (TestAppendRace): they are
    made one at a time. One of another program is not kept out. }
  AppendLock: TRTLCriticalSection;
{$ENDIF}

function TExtFolder.WriteFile(const AName: string; const AData: RawByteString;
  AAppend: boolean): boolean;
var
  Fd, Flags, Tries: cint;
  Info: Stat;
  Done, N: SizeInt;
begin
  Flags := O_WRONLY or O_CREAT or O_NONBLOCK;
  if AAppend then
    Flags := Flags or O_APPEND;
  { macOS now and then says that nothing is there to the one of two opens
    that comes second in making the file: it is there the next time. }
  Tries := 100;
  repeat
    Fd := OpenAt(AName, Flags, &666);
    Dec(Tries);
  until (Fd >= 0) or (fpgeterrno <> ESysENOENT) or (Tries = 0);
  if Fd < 0 then
    Failed;
  {$IFDEF HAIKU}
  EnterCriticalSection(AppendLock);
  {$ENDIF}
  try
    if (FpFStat(Fd, Info) <> 0) or not FpS_ISREG(Info.st_mode) then
      Exit(False);
    if Info.st_nlink > 1 then
      raise EExtFolder.Create(HardLinked);
    if not AAppend and (FpFtruncate(Fd, 0) <> 0) then
      Failed;
    Done := 0;
    while Done < Length(AData) do
    begin
      N := FpWrite(Fd, AData[Done + 1], Length(AData) - Done);
      if (N < 0) and (fpgeterrno = ESysEINTR) then
        Continue;
      if N <= 0 then
        Failed;
      Inc(Done, N);
    end;
    { A network folder, or one with a quota, may say no sooner than now
      that the text was not kept. The handle is gone either way. }
    Done := FpClose(Fd);
    Fd := -1;
    if (Done <> 0) and (fpgeterrno <> ESysEINTR) then
      Failed;
    Result := True;
  finally
    {$IFDEF HAIKU}
    LeaveCriticalSection(AppendLock);
    {$ENDIF}
    if Fd >= 0 then
      FpClose(Fd);
  end;
end;

procedure TExtFolder.Remove(const AName: string; ADir: boolean);
var
  Ok: boolean;
{$IFDEF ATCALLS}
  Flag: cint;
begin
  Flag := 0;
  if ADir then
    Flag := AtRemoveDir;
  {$IFDEF DARWIN}
  Ok := unlinkat(FFd, PChar(AName), Flag) = 0;
  {$ELSE}
  Ok := do_syscall(syscall_nr_unlinkat, FFd, TSysParam(PChar(AName)), Flag) = 0;
  {$ENDIF}
{$ELSE}
begin
  if ADir then
    Ok := FpRmdir(Below(FPath, AName)) = 0
  else
    Ok := FpUnlink(Below(FPath, AName)) = 0;
{$ENDIF}
  if not Ok then
    Failed;
end;

{$ELSE}

const
  ShareAllButDelete = FILE_SHARE_READ or FILE_SHARE_WRITE;
  OpenReparsePoint = $00200000;
  BackupSemantics = $02000000;
  ReparseAttr = $400;
  TagSymlink = $A000000C;
  TagMount = $A0000003;

procedure Failed;
begin
  raise EExtFolder.CreateCode(GetLastError);
end;

function Below(const APath, AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(APath) + AName;
end;

{ Whether APath is a symbolic link or a junction; another reparse point
  (a file of a cloud folder) is no link. }
function IsLinkAt(const APath: string): boolean;
var
  Find: TWin32FindDataW;
  Found: THandle;
begin
  Found := FindFirstFileW(PWideChar(UnicodeString(APath)), @Find);
  if Found = INVALID_HANDLE_VALUE then
    Failed;
  Windows.FindClose(Found);
  Result := (Find.dwFileAttributes and ReparseAttr <> 0) and
    ((Find.dwReserved0 = TagSymlink) or (Find.dwReserved0 = TagMount));
end;

{ Keeps APath, a folder or with AFile a file, open until the object goes:
  while it is, nobody renames or deletes it, so no link takes its place.
  A folder the user may only go through, not list (one above the home
  folder), is held by that right, which keeps it from the same; one that
  gives neither cannot be held, and is refused: who may rename it is not
  known. Raises for a link. }
procedure TExtFolder.Hold(const APath: string; AFile: boolean);
const
  ListFolder = 1;
  GoThrough = $20;
  Tries = 10;
var
  H: THandle;
  Access, Code: DWORD;
  Left: integer;
begin
  Access := ListFolder;
  if AFile then
    Access := GENERIC_READ;
  Left := Tries;
  repeat
    H := CreateFileW(PWideChar(UnicodeString(APath)), Access, ShareAllButDelete, nil,
      OPEN_EXISTING, OpenReparsePoint or BackupSemantics, 0);
    if H <> INVALID_HANDLE_VALUE then
      Break;
    Code := GetLastError;
    if (Code = ERROR_ACCESS_DENIED) and (Access = ListFolder) then
    begin
      Access := GoThrough;
      Continue;
    end;
    Dec(Left);
    { Somebody has it open to rename or delete it, as a rule for an
      instant (a virus scanner, the indexer). }
    if (Code <> ERROR_SHARING_VIOLATION) or (Left = 0) then
      raise EExtFolder.CreateCode(Code);
    Sleep(20);
  until False;
  SetLength(FHeld, Length(FHeld) + 1);
  FHeld[High(FHeld)] := H;
  if IsLinkAt(APath) then
    raise EExtFolder.CreateCode(ERROR_DIRECTORY);
end;

procedure TExtFolder.Walk(const ADir: string; AMayMake: TExtMayMake);
var
  Drive, Part: string;
begin
  Drive := ExtractFileDrive(ADir);
  FPath := IncludeTrailingPathDelimiter(Drive);
  for Part in Copy(ADir, Length(Drive) + 1, MaxInt).Split(['\', '/'],
    TStringSplitOptions.ExcludeEmpty) do
  begin
    FPath := Below(FPath, Part);
    if (AMayMake <> nil) and not DirectoryExists(FPath) then
    begin
      AMayMake(FPath);
      if not CreateDirectoryW(PWideChar(UnicodeString(FPath)), nil) and
        (GetLastError <> ERROR_ALREADY_EXISTS) then
        Failed;
    end;
    Hold(FPath, False);
  end;
  if not DirectoryExists(FPath) then
    raise EExtFolder.CreateCode(ERROR_PATH_NOT_FOUND);
end;

destructor TExtFolder.Destroy;
var
  H: THandle;
begin
  for H in FHeld do
    CloseHandle(H);
  inherited Destroy;
end;

function EntryOf(const ASR: TSearchRec): TExtEntry;
begin
  Result := Default(TExtEntry);
  Result.Name := ASR.Name;
  Result.Dir := (ASR.Attr and faDirectory) <> 0;
  Result.Link := (ASR.Attr and faSymLink) <> 0;
  Result.LinkToDir := Result.Link and Result.Dir;
  Result.Size := ASR.Size;
  Result.Modified := ASR.TimeStamp;
end;

function TExtFolder.Entry(const AName: string): TExtEntry;
var
  SR: TSearchRec;
  Code: longint;
begin
  if AName = '' then
  begin
    { A root, which FindFirst does not name. }
    Result := Default(TExtEntry);
    Result.Dir := True;
    Exit;
  end;
  { No name here holds them, and FindFirst would take them as wildcards. }
  if (Pos('*', AName) > 0) or (Pos('?', AName) > 0) then
    raise EExtFolder.CreateCode(ERROR_FILE_NOT_FOUND);
  Code := SysUtils.FindFirst(Below(FPath, AName), faAnyFile or faSymLink, SR);
  if Code <> 0 then
    raise EExtFolder.CreateCode(Code);
  try
    Result := EntryOf(SR);
  finally
    SysUtils.FindClose(SR);
  end;
end;

function TExtFolder.Entries: TExtEntries;
var
  SR: TSearchRec;
  Code: longint;
  Count: integer;
begin
  Result := nil;
  Count := 0;
  Code := SysUtils.FindFirst(Below(FPath, '*'), faAnyFile or faSymLink, SR);
  if Code = 0 then
  try
    while Code = 0 do
    begin
      if (SR.Name <> '.') and (SR.Name <> '..') then
      begin
        if Count = Length(Result) then
          SetLength(Result, Count * 2 + 16);
        Result[Count] := EntryOf(SR);
        Inc(Count);
      end;
      Code := SysUtils.FindNext(SR);
    end;
  finally
    SysUtils.FindClose(SR);
  end
  else if Code = ERROR_FILE_NOT_FOUND then
    { An empty root, which has no . and .. either. }
    Code := ERROR_NO_MORE_FILES;
  if Code <> ERROR_NO_MORE_FILES then
    raise EExtFolder.CreateCode(Code);
  SetLength(Result, Count);
end;

function TExtFolder.ReadFile(const AName: string; AMaxBytes: Int64;
  out ABytes: RawByteString): boolean;
var
  Folders: integer;
  Data: THandle;
  Info, Opened: TByHandleFileInformation;
  Stream: THandleStream;
  Size: Int64;
begin
  ABytes := '';
  Result := False;
  Folders := Length(FHeld);
  try
    Hold(Below(FPath, AName), True);
    if not GetFileInformationByHandle(FHeld[Folders], Info) then
      Failed;
    if Info.dwFileAttributes and FILE_ATTRIBUTE_DIRECTORY <> 0 then
      Exit;
    if Info.nNumberOfLinks > 1 then
      raise EExtFolder.Create(HardLinked);
    { Opened again, as a file of a cloud folder has its text only for an
      open that minds it, and held against the one looked at, as in
      WriteFile: a link set on it meanwhile would lead elsewhere. }
    Data := CreateFileW(PWideChar(UnicodeString(Below(FPath, AName))), GENERIC_READ,
      ShareAllButDelete, nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
    if Data = INVALID_HANDLE_VALUE then
      Failed;
    try
      if not GetFileInformationByHandle(Data, Opened) then
        Failed;
      if (Opened.dwVolumeSerialNumber <> Info.dwVolumeSerialNumber) or
        (Opened.nFileIndexHigh <> Info.nFileIndexHigh) or
        (Opened.nFileIndexLow <> Info.nFileIndexLow) then
        raise EExtFolder.CreateCode(ERROR_INVALID_NAME);
      Stream := THandleStream.Create(Data);
      try
        try
          Size := Stream.Size;
          if (Size >= 0) and (Size <= AMaxBytes) then
          begin
            SetLength(ABytes, Size);
            if Size > 0 then
              Stream.ReadBuffer(ABytes[1], Size);
            Result := True;
          end;
        except
          on Exception do
          begin
            ABytes := '';
            Result := False;
          end;
        end;
      finally
        Stream.Free;
      end;
    finally
      CloseHandle(Data);
    end;
  finally
    { The file only while it is read. }
    if Length(FHeld) > Folders then
    begin
      CloseHandle(FHeld[Folders]);
      SetLength(FHeld, Folders);
    end;
  end;
end;

function TExtFolder.WriteFile(const AName: string; const AData: RawByteString;
  AAppend: boolean): boolean;
var
  H, Data: THandle;
  Name: UnicodeString;
  Access, Wrote: DWORD;
  Done: SizeInt;
  Info, Opened: TByHandleFileInformation;
begin
  Name := UnicodeString(Below(FPath, AName));
  { FILE_APPEND_DATA alone: every write goes to the end. Shared for
    writing, so a second append at once waits for nothing and fails at
    nothing, its writes after the first's. }
  if AAppend then
    Access := FILE_APPEND_DATA
  else
    Access := GENERIC_WRITE;
  { The link itself would open, never what it leads to; and open like
    this, without letting others delete it, it stays the one looked at. }
  H := CreateFileW(PWideChar(Name), Access, ShareAllButDelete, nil, OPEN_ALWAYS,
    FILE_ATTRIBUTE_NORMAL or OpenReparsePoint, 0);
  if H = INVALID_HANDLE_VALUE then
    Failed;
  try
    if GetFileType(H) <> FILE_TYPE_DISK then
      Exit(False);
    if IsLinkAt(Below(FPath, AName)) then
      raise EExtFolder.CreateCode(ERROR_INVALID_NAME);
    if not GetFileInformationByHandle(H, Info) then
      Failed;
    if Info.nNumberOfLinks > 1 then
      raise EExtFolder.Create(HardLinked);
    { A file of a cloud folder is a reparse point too, whose text comes
      and goes only with an open that minds it. }
    Data := CreateFileW(PWideChar(Name), Access, ShareAllButDelete, nil, OPEN_EXISTING,
      FILE_ATTRIBUTE_NORMAL, 0);
    if Data = INVALID_HANDLE_VALUE then
      Failed;
    try
      { The name is looked up again for it: a link made of the file in
        its place meanwhile (a reparse point set on it) would lead this
        open elsewhere. Only the file looked at is written. }
      if not GetFileInformationByHandle(Data, Opened) then
        Failed;
      if (Opened.dwVolumeSerialNumber <> Info.dwVolumeSerialNumber) or
        (Opened.nFileIndexHigh <> Info.nFileIndexHigh) or
        (Opened.nFileIndexLow <> Info.nFileIndexLow) then
        raise EExtFolder.CreateCode(ERROR_INVALID_NAME);
      if not AAppend and not SetEndOfFile(Data) then
        Failed;
      Done := 0;
      while Done < Length(AData) do
      begin
        if not Windows.WriteFile(Data, AData[Done + 1], DWORD(Length(AData) - Done), Wrote,
          nil) or (Wrote = 0) then
          Failed;
        Inc(Done, Wrote);
      end;
    finally
      CloseHandle(Data);
    end;
    Result := True;
  finally
    CloseHandle(H);
  end;
end;

procedure TExtFolder.Remove(const AName: string; ADir: boolean);
var
  Name: UnicodeString;
  Attributes: DWORD;
begin
  Name := UnicodeString(Below(FPath, AName));
  Attributes := GetFileAttributesW(PWideChar(Name));
  if Attributes = DWORD(-1) then
    Failed;
  { A junction and a link to a folder go as a folder does, which leaves
    what they lead to; a folder put where a file was does not go. }
  if Attributes and FILE_ATTRIBUTE_DIRECTORY = 0 then
  begin
    if ADir then
      raise EExtFolder.CreateCode(ERROR_DIRECTORY);
    if not DeleteFileW(PWideChar(Name)) then
      Failed;
  end
  else if not ADir and (Attributes and ReparseAttr = 0) then
    raise EExtFolder.CreateCode(ERROR_ACCESS_DENIED)
  else if not RemoveDirectoryW(PWideChar(Name)) then
    Failed;
end;
{$ENDIF}

{$IFDEF HAIKU}
initialization
  InitCriticalSection(AppendLock);

finalization
  DoneCriticalSection(AppendLock);
{$ENDIF}

end.
