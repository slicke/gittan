unit gittan.ext.folder;

{** A folder held open while Gittan.fs works in it. gittan.ext.fs checks
  the real path of what an extension names, which has no link in it, and
  then acts; between the two another program can put a link in place of
  a folder on the way, and the same name leads elsewhere. So the folder
  is opened from the root down, a part at a time and no link followed,
  and what is done is done in the folder that was opened, not by the
  path. On Linux and macOS with the *at calls of the system, on Windows
  with NtCreateFile, which takes a name in a folder that is open; there
  every folder on the way is kept open too, without letting others rename
  or delete it. Elsewhere (Haiku, the BSDs)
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
    function Last: THandle;
    procedure Hold(const APart: UnicodeString; AMake: boolean);
    function Query(const AName: UnicodeString): TExtEntries;
    procedure OpenData(AHandle: THandle; const AName: UnicodeString; AAttributes, AAccess: DWORD;
      out AData: THandle);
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

type
  { What NtCreateFile takes and gives: CreateFileW has no way to name a
    file by the folder that is open around it. }
  TNtName = record
    Length, MaximumLength: word;
    Buffer: PWideChar;
  end;
  PNtName = ^TNtName;

  TNtObject = record
    Length: DWORD;
    Root: THandle;
    Name: PNtName;
    Attributes: DWORD;
    Security, Quality: pointer;
  end;

  TNtResult = record
    Status: PtrInt;
    Information: PtrUInt;
  end;

  { FILE_BOTH_DIR_INFORMATION; EaSize is the tag of a reparse point. }
  TNtEntry = record
    Next, Index: DWORD;
    Created, Accessed, Written, Changed, EndOfFile, Allocated: Int64;
    Attributes, NameLength, EaSize: DWORD;
    ShortLength: byte;
    ShortName: array[0..11] of WideChar;
    Name: array[0..0] of WideChar;
  end;
  PNtEntry = ^TNtEntry;

  { FILE_ATTRIBUTE_TAG_INFO }
  TAttributeTag = record
    Attributes, Tag: DWORD;
  end;

const
  ShareAllButDelete = FILE_SHARE_READ or FILE_SHARE_WRITE;
  ShareAll = ShareAllButDelete or 4;
  BackupSemantics = $02000000;
  ReparseAttr = $400;
  TagSymlink = $A000000C;
  TagMount = $A0000003;
  ListFolder = 1;
  GoThrough = $20;
  DeleteIt = $00010000;
  { NtCreateFile's: what to do, }
  NtOpen = 1;
  NtOpenOrMake = 3;
  { and how. }
  NtFolder = 1;
  NtSynchronous = $20;
  NtNoFolder = $40;
  NtOpenLink = $00200000;
  { OBJ_DONT_REPARSE, of the name and not of the open: it fails at a link. }
  NtNoReparse = $00001000;

function NtCreateFile(out AHandle: THandle; AAccess: DWORD; const AObject: TNtObject;
  out AResult: TNtResult; ASize: pointer; AAttributes, AShare, AWhat, AHow: DWORD;
  AEa: pointer; AEaLength: DWORD): longint; stdcall; external 'ntdll';
function NtQueryDirectoryFile(AHandle, AEvent: THandle; AApc, AContext: pointer;
  out AResult: TNtResult; AInfo: pointer; ALength, AClass: DWORD; ASingle: ByteBool;
  AName: PNtName; ARestart: ByteBool): longint; stdcall; external 'ntdll';
{ Declared here, as the runtime's differ from one version to the next. }
function FullPathName(AName: PWideChar; ALength: DWORD; ABuffer: PWideChar;
  APart: pointer): DWORD; stdcall; external 'kernel32' name 'GetFullPathNameW';
function RtlNtStatusToDosError(AStatus: longint): DWORD; stdcall; external 'ntdll';
function GetFileInformationByHandleEx(AFile: THandle; AClass: longint; AInfo: pointer;
  ASize: DWORD): BOOL; stdcall; external 'kernel32';
function SetFileInformationByHandle(AFile: THandle; AClass: longint; AInfo: pointer;
  ASize: DWORD): BOOL; stdcall; external 'kernel32';

procedure Failed;
begin
  raise EExtFolder.CreateCode(GetLastError);
end;

function Below(const APath, AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(APath) + AName;
end;

{ The name Windows makes of AName in the folder APath (it drops a dot or a
  blank at its end), which NtCreateFile takes as it is. Raises for one that
  is of no file there: a device's, or none. }
function PlainName(const APath, AName: string): UnicodeString;
var
  Folder: UnicodeString;
  Len: DWORD;
begin
  Folder := UnicodeString(IncludeTrailingPathDelimiter(APath));
  SetLength(Result, 32768);
  Len := FullPathName(PWideChar(Folder + UnicodeString(AName)), Length(Result),
    PWideChar(Result), nil);
  if Len = 0 then
    Failed;
  if (Len <= DWORD(Length(Folder))) or (Len >= DWORD(Length(Result))) or
    (Copy(Result, 1, Length(Folder)) <> Folder) then
    raise EExtFolder.CreateCode(ERROR_INVALID_NAME);
  Result := Copy(Result, Length(Folder) + 1, Len - DWORD(Length(Folder)));
  if Pos(UnicodeString('\'), Result) > 0 then
    raise EExtFolder.CreateCode(ERROR_INVALID_NAME);
end;

{ Opens AName in the folder ARoot is open on ('' for that folder), whatever
  is at its path by now: once a link is made of it, the system refuses.
  The answer is the error, 0 for none. }
function OpenIn(ARoot: THandle; const AName: UnicodeString; AAccess, AShare, AWhat,
  AHow: DWORD; out AHandle: THandle; AMore: DWORD = 0): DWORD;
const
  NoCase = $40;
var
  Name: TNtName;
  Obj: TNtObject;
  Res: TNtResult;
begin
  Name.Length := Length(AName) * 2;
  Name.MaximumLength := Name.Length;
  Name.Buffer := PWideChar(AName);
  Obj := Default(TNtObject);
  Obj.Length := SizeOf(Obj);
  Obj.Root := ARoot;
  Obj.Name := @Name;
  Obj.Attributes := NoCase or AMore;
  Result := RtlNtStatusToDosError(NtCreateFile(AHandle, AAccess or SYNCHRONIZE or
    FILE_READ_ATTRIBUTES, Obj, Res, nil, FILE_ATTRIBUTE_NORMAL, AShare, AWhat,
    AHow or NtSynchronous, nil, 0));
  if Result <> 0 then
    AHandle := INVALID_HANDLE_VALUE;
end;

{ Whether what AHandle is open on is a symbolic link or a junction;
  another reparse point (a file of a cloud folder) is no link. }
function IsLink(AHandle: THandle; out AAttributes: DWORD): boolean;
const
  AttributeTagInfo = 9;
var
  Info: TAttributeTag;
begin
  Info := Default(TAttributeTag);
  if not GetFileInformationByHandleEx(AHandle, AttributeTagInfo, @Info, SizeOf(Info)) then
    Failed;
  AAttributes := Info.Attributes;
  Result := (Info.Attributes and ReparseAttr <> 0) and
    ((Info.Tag = TagSymlink) or (Info.Tag = TagMount));
end;

function TExtFolder.Last: THandle;
begin
  Result := FHeld[High(FHeld)];
end;

{ Keeps the folder APart of the one held last, or the root FPath before
  any, open until the object goes: while it is, nobody renames or deletes
  it. An empty one can be made a link all the same, so nothing is looked up
  by its path after this, but in the folder that is open (OpenIn).
  A folder the user may only go through, not list (one above the home
  folder), is held by that right, which keeps it from the same; one that
  gives neither cannot be held, and is refused: who may rename it is not
  known. Raises for a link. With AMake it is made when it is not there. }
procedure TExtFolder.Hold(const APart: UnicodeString; AMake: boolean);
const
  Tries = 10;
var
  H: THandle;
  Access, Code, What, How, Attributes: DWORD;
  Left: integer;
begin
  Access := ListFolder;
  What := NtOpen;
  How := NtOpenLink;
  if AMake then
  begin
    What := NtOpenOrMake;
    How := NtOpenLink or NtFolder;
  end;
  Left := Tries;
  repeat
    if FHeld <> nil then
      Code := OpenIn(Last, APart, Access, ShareAllButDelete, What, How, H)
    else
    begin
      H := CreateFileW(PWideChar(UnicodeString(FPath)), Access, ShareAllButDelete, nil,
        OPEN_EXISTING, BackupSemantics, 0);
      Code := 0;
      if H = INVALID_HANDLE_VALUE then
        Code := GetLastError;
    end;
    if Code = 0 then
      Break;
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
  if IsLink(H, Attributes) then
    raise EExtFolder.CreateCode(ERROR_DIRECTORY);
  if Attributes and FILE_ATTRIBUTE_DIRECTORY = 0 then
    raise EExtFolder.CreateCode(ERROR_PATH_NOT_FOUND);
end;

procedure TExtFolder.Walk(const ADir: string; AMayMake: TExtMayMake);
var
  Drive, Part: string;
  Name: UnicodeString;
begin
  Drive := ExtractFileDrive(ADir);
  FPath := IncludeTrailingPathDelimiter(Drive);
  Hold('', False);
  for Part in Copy(ADir, Length(Drive) + 1, MaxInt).Split(['\', '/'],
    TStringSplitOptions.ExcludeEmpty) do
  begin
    Name := PlainName(FPath, Part);
    FPath := Below(FPath, UTF8Encode(Name));
    try
      Hold(Name, False);
    except
      on E: EExtFolder do
      begin
        if (AMayMake = nil) or (E.Code <> ERROR_FILE_NOT_FOUND) then
          raise;
        AMayMake(FPath);
        Hold(Name, True);
      end;
    end;
  end;
end;

destructor TExtFolder.Destroy;
var
  H: THandle;
begin
  for H in FHeld do
    CloseHandle(H);
  inherited Destroy;
end;

{ The entries of the folder, or with AName the one of that name. }
function TExtFolder.Query(const AName: UnicodeString): TExtEntries;
const
  BothDirectoryInfo = 3;
  Room = 65536;
var
  H: THandle;
  Name: TNtName;
  Filter: PNtName;
  Res: TNtResult;
  Buffer: array of Int64;
  Item: PNtEntry;
  Shown: UnicodeString;
  Stamp: TFileTime;
  Local: TSystemTime;
  Code: DWORD;
  Count: integer;
  Found: TExtEntry;
begin
  Result := nil;
  Count := 0;
  { Opened anew: the system keeps to the name the first question had. }
  Code := OpenIn(Last, '', ListFolder, ShareAll, NtOpen, NtOpenLink or NtFolder, H);
  if Code <> 0 then
    raise EExtFolder.CreateCode(Code);
  try
    Filter := nil;
    if AName <> '' then
    begin
      Name.Length := Length(AName) * 2;
      Name.MaximumLength := Name.Length;
      Name.Buffer := PWideChar(AName);
      Filter := @Name;
    end;
    { Of Int64, as the entries are aligned to eight bytes. }
    SetLength(Buffer, Room div SizeOf(Int64));
    repeat
      Code := RtlNtStatusToDosError(NtQueryDirectoryFile(H, 0, nil, nil, Res, @Buffer[0], Room,
        BothDirectoryInfo, False, Filter, False));
      if Code <> 0 then
        Break;
      Item := @Buffer[0];
      repeat
        SetString(Shown, PWideChar(@Item^.Name), Item^.NameLength div 2);
        if (Shown <> '.') and (Shown <> '..') then
        begin
          Found := Default(TExtEntry);
          Found.Name := UTF8Encode(Shown);
          Found.Dir := Item^.Attributes and FILE_ATTRIBUTE_DIRECTORY <> 0;
          Found.Link := (Item^.Attributes and ReparseAttr <> 0) and
            ((Item^.EaSize = TagSymlink) or (Item^.EaSize = TagMount));
          Found.LinkToDir := Found.Link and Found.Dir;
          Found.Size := Item^.EndOfFile;
          Move(Item^.Written, Stamp, SizeOf(Stamp));
          if FileTimeToLocalFileTime(Stamp, Stamp) and FileTimeToSystemTime(Stamp, Local) then
            Found.Modified := SystemTimeToDateTime(Local);
          if Count = Length(Result) then
            SetLength(Result, Count * 2 + 16);
          Result[Count] := Found;
          Inc(Count);
        end;
        if Item^.Next = 0 then
          Break;
        Item := PNtEntry(PByte(Item) + Item^.Next);
      until False;
    until False;
  finally
    CloseHandle(H);
  end;
  { None of that name, or no more of them. }
  if (Code <> ERROR_NO_MORE_FILES) and (Code <> ERROR_FILE_NOT_FOUND) then
    raise EExtFolder.CreateCode(Code);
  SetLength(Result, Count);
end;

function TExtFolder.Entry(const AName: string): TExtEntry;
var
  Found: TExtEntries;
  Name: UnicodeString;
  C: WideChar;
begin
  if AName = '' then
  begin
    { A root, which has no name. }
    Result := Default(TExtEntry);
    Result.Dir := True;
    Exit;
  end;
  Name := PlainName(FPath, AName);
  { No name here holds them, and the system would take them as wildcards. }
  for C in Name do
    if (C = '*') or (C = '?') or (C = '<') or (C = '>') or (C = '"') then
      raise EExtFolder.CreateCode(ERROR_FILE_NOT_FOUND);
  Found := Query(Name);
  if Found = nil then
    raise EExtFolder.CreateCode(ERROR_FILE_NOT_FOUND);
  Result := Found[0];
end;

function TExtFolder.Entries: TExtEntries;
begin
  Result := Query('');
end;

{ Opens the file AName, looked at in AHandle, once more in AData, as a file
  of a cloud folder, which is a reparse point too, has its text only for an
  open that minds it. The name is looked up again for it: a link made of
  the file meanwhile would lead this open elsewhere, so only one of the
  file looked at is taken, and a link is refused by the open itself
  (NtNoReparse), which then asks no server of a share it leads to; the
  file of a cloud folder opens all the same. A Windows that does not know
  that opens one that was no reparse point (AAttributes) as the link it
  may be by now. }
procedure TExtFolder.OpenData(AHandle: THandle; const AName: UnicodeString;
  AAttributes, AAccess: DWORD; out AData: THandle);
var
  Info, Opened: TByHandleFileInformation;
  Code, How, Attributes: DWORD;
begin
  if not GetFileInformationByHandle(AHandle, Info) then
    Failed;
  if Info.nNumberOfLinks > 1 then
    raise EExtFolder.Create(HardLinked);
  How := NtNoFolder;
  if AAttributes and ReparseAttr = 0 then
    How := How or NtOpenLink;
  Code := OpenIn(Last, AName, AAccess, ShareAllButDelete, NtOpen, NtNoFolder, AData,
    NtNoReparse);
  if Code = ERROR_INVALID_PARAMETER then
    Code := OpenIn(Last, AName, AAccess, ShareAllButDelete, NtOpen, How, AData)
  else
    How := NtNoFolder;
  if Code <> 0 then
    raise EExtFolder.CreateCode(Code);
  try
    { One that is another reparse point by now would give no text of its
      own by such an open. }
    if IsLink(AData, Attributes) or ((How and NtOpenLink <> 0) and
      (Attributes and ReparseAttr <> 0)) then
      raise EExtFolder.CreateCode(ERROR_INVALID_NAME);
  except
    CloseHandle(AData);
    raise;
  end;
  if not GetFileInformationByHandle(AData, Opened) or
    (Opened.dwVolumeSerialNumber <> Info.dwVolumeSerialNumber) or
    (Opened.nFileIndexHigh <> Info.nFileIndexHigh) or
    (Opened.nFileIndexLow <> Info.nFileIndexLow) then
  begin
    CloseHandle(AData);
    raise EExtFolder.CreateCode(ERROR_INVALID_NAME);
  end;
end;

function TExtFolder.ReadFile(const AName: string; AMaxBytes: Int64;
  out ABytes: RawByteString): boolean;
const
  Tries = 10;
var
  H, Data: THandle;
  Name: UnicodeString;
  Code, Attributes: DWORD;
  Left: integer;
  Stream: THandleStream;
  Size: Int64;
begin
  ABytes := '';
  Result := False;
  Name := PlainName(FPath, AName);
  Left := Tries;
  repeat
    Code := OpenIn(Last, Name, GENERIC_READ, ShareAllButDelete, NtOpen, NtOpenLink, H);
    Dec(Left);
    { As in Hold. }
    if (Code <> ERROR_SHARING_VIOLATION) or (Left = 0) then
      Break;
    Sleep(20);
  until False;
  if Code <> 0 then
    raise EExtFolder.CreateCode(Code);
  try
    if IsLink(H, Attributes) then
      raise EExtFolder.CreateCode(ERROR_DIRECTORY);
    if Attributes and FILE_ATTRIBUTE_DIRECTORY <> 0 then
      Exit;
    OpenData(H, Name, Attributes, GENERIC_READ, Data);
    try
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
    CloseHandle(H);
  end;
end;

function TExtFolder.WriteFile(const AName: string; const AData: RawByteString;
  AAppend: boolean): boolean;
var
  H, Data: THandle;
  Name: UnicodeString;
  Access, Wrote, Code, Attributes: DWORD;
  Done: SizeInt;
begin
  Name := PlainName(FPath, AName);
  { FILE_APPEND_DATA alone: every write goes to the end. Shared for
    writing, so a second append at once waits for nothing and fails at
    nothing, its writes after the first's. }
  if AAppend then
    Access := FILE_APPEND_DATA
  else
    Access := GENERIC_WRITE;
  { The link itself would open, never what it leads to; and open like
    this, without letting others delete it, it stays the one looked at. }
  Code := OpenIn(Last, Name, Access, ShareAllButDelete, NtOpenOrMake, NtOpenLink or NtNoFolder, H);
  if Code <> 0 then
    raise EExtFolder.CreateCode(Code);
  try
    if GetFileType(H) <> FILE_TYPE_DISK then
      Exit(False);
    if IsLink(H, Attributes) then
      raise EExtFolder.CreateCode(ERROR_INVALID_NAME);
    OpenData(H, Name, Attributes, Access, Data);
    try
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
const
  DispositionInfo = 4;
var
  H: THandle;
  Code, Attributes: DWORD;
  Gone: ByteBool;
  Link: boolean;
begin
  Code := OpenIn(Last, PlainName(FPath, AName), DeleteIt, ShareAll, NtOpen, NtOpenLink, H);
  if Code <> 0 then
    raise EExtFolder.CreateCode(Code);
  try
    Link := IsLink(H, Attributes);
    { A junction and a link to a folder go as a folder does, which leaves
      what they lead to; a folder put where a file was does not go. }
    if ADir and (Attributes and FILE_ATTRIBUTE_DIRECTORY = 0) then
      raise EExtFolder.CreateCode(ERROR_DIRECTORY);
    if not ADir and not Link and (Attributes and FILE_ATTRIBUTE_DIRECTORY <> 0) then
      raise EExtFolder.CreateCode(ERROR_ACCESS_DENIED);
    Gone := True;
    if not SetFileInformationByHandle(H, DispositionInfo, @Gone, SizeOf(Gone)) then
      Failed;
  finally
    CloseHandle(H);
  end;
end;
{$ENDIF}

{$IFDEF HAIKU}
initialization
  InitCriticalSection(AppendLock);

finalization
  DoneCriticalSection(AppendLock);
{$ENDIF}

end.
