unit gittan.pty;

{** A pseudo terminal: a program, such as the user's shell, started with
  a terminal of its own as its input and output, so it prompts, edits
  its line and colors its output as in a terminal window, and the bytes
  it writes for that terminal are read back here, for a screen
  (gittan.termscreen) to show.

  On Unix the terminal comes from posix_openpt; the child makes a
  session of its own (setsid), takes the terminal as its controlling one
  and runs the program there, so the shell's job control and ^C reach
  its own processes and none of Gittan's. Everything the child needs is
  made before the fork, which then calls only system calls, as a child
  of a program with threads must.

  On Windows (10 1809 and later) it is a pseudo console (ConPTY): the
  program runs on a console of its own whose screen conhost writes to a
  pipe as the bytes an xterm would read, and what is written to the
  other pipe reaches it as typed keys. The pipe stays open after the
  program ended, so Gittan closes the console then (on a thread of its
  own, since closing waits for conhost to write its last bytes), and the
  pipe ends once they are read. Haiku has none yet: Start fails there
  with Error set.

  Read waits for what the program writes and returns 0 once the terminal
  is closed on its side (the program and whatever it started are gone);
  TGittanPtyReader does that in a thread of its own and keeps what came
  for the main thread to take. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs;

type
  { TGittanPty }

  TGittanPty = class
  private
    FPid: longint;
    FMaster: longint;
    FCols, FRows: integer;
    FError: string;
    FExited: boolean;
    FExitCode: integer;
    { What Write could not hand the terminal yet. }
    FPending: string;
    {$ifdef windows}
    FProcess: THandle;
    FConsole: Pointer;
    FInput, FOutput: THandle;
    FLock: TCriticalSection;
    { The thread that writes FPending to the console (TPtyWriter), made
      by the first Write; FWriting while it holds a piece it took,
      FInFlight the bytes of that piece not written yet, and FInputGone
      once a write failed. All four and FPending under FLock. }
    FWriter: TThread;
    FWake: PRTLEvent;
    FWriting, FInputGone: boolean;
    FInFlight: integer;
    { When WaitReadable first saw that the program had ended, 0 before. }
    FExitSeen: QWord;
    { When WaitReadable last found the pipe empty after the exit, 0 while
      bytes come. }
    FQuietSince: QWord;
    procedure StopWriter;
    {** Takes the console and closes it, on a thread of its own when
      AWait is false; nothing when it is closed already. }
    procedure CloseConsole(AWait: boolean);
    {$endif}
  public
    constructor Create;
    {** Ends the program (Terminate) when it still runs and closes the
      terminal. }
    destructor Destroy; override;
    {** Starts AProgram with AArgs (not counting the program itself) in
      ADir with the environment AEnv (NAME=value lines; Gittan's own
      when nil) on a terminal of ACols by ARows; false, with Error set,
      when it could not, a folder that is gone and a program that cannot
      be run included (the child reports those before Start returns). }
    function Start(const AProgram: string; const AArgs: array of string;
      const ADir: string; AEnv: TStrings; ACols, ARows: integer): boolean;
    {** Waits for what the program writes and puts up to ACount bytes of
      it in ABuffer; 0 once the terminal is closed on its side, -1 when
      there was nothing to read and nothing came within 100 ms (Unix; ask
      again). On
      Windows only WaitReadable sees that the program ended and closes
      its console, which is what ends the output: call it before each
      Read, as the reader does, or the Read after the last byte waits. }
    function Read(var ABuffer; ACount: integer): integer;
    {** True when Read has something to return (bytes or the end) within
      AMs milliseconds. }
    function WaitReadable(AMs: integer): boolean;
    {** Writes AData as typed on the terminal, without waiting: what the
      terminal cannot take now (the program is not reading) is kept, in
      order, for the next Write or Flush (on Windows a thread of its own
      writes it, as a write to the console's pipe waits until it is
      read). False when the terminal is gone. }
    function Write(const AData: string): boolean;
    {** Writes what Write kept, as far as the terminal takes it now;
      false when the terminal is gone. }
    function Flush: boolean;
    {** True while Write kept something back. }
    function HasPending: boolean;
    {** How many bytes Write has kept back. }
    function PendingSize: integer;
    {** Tells the program the terminal is now ACols by ARows. }
    procedure Resize(ACols, ARows: integer);
    {** True while the program runs; finds its exit code once it ended. }
    function Running: boolean;
    {** Hangs up on the program and what it started, as closing a
      terminal window does. }
    procedure Terminate;
    property Pid: longint read FPid;
    property Cols: integer read FCols;
    property Rows: integer read FRows;
    {** The program's exit code once Running said false; 128 and the
      signal for one ended by a signal, as a shell says; on Windows 1
      for one ended by Terminate. }
    property ExitCode: integer read FExitCode;
    property Error: string read FError;
  end;

  { TGittanPtyReader }

  {** Reads a pty in a thread of its own and keeps what came until the
    main thread takes it (Take), which a timer does. The pty stays the
    owner's and outlives the reader. }
  TGittanPtyReader = class(TThread)
  private
    const
    { Past this the reader stops reading until the main thread took some,
      so a program that writes faster than the screen reads it waits on
      the terminal (and hears ^C at once) instead of filling memory. }
    MaxBuffer = 1 shl 20;
  private
    FPty: TGittanPty;
    FLock: TCriticalSection;
    { What came and was not taken yet is FBuffer from FHead on: a Take of
      a part moves FHead instead of moving the rest to the front, which
      happens only once FHead is past half the buffer. }
    FBuffer: string;
    FHead: integer;
    FEnded: boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(APty: TGittanPty);
    destructor Destroy; override;
    {** What came since the last Take, at most AMax bytes of it (a UTF-8
      character or an escape sequence may be cut; the screen reads on in
      the next piece). }
    function Take(AMax: integer = MaxInt): string;
    {** True once the terminal was closed on the program's side and
      everything it wrote was read; what is left is still to Take. }
    function Ended: boolean;
  end;

{** The shell a terminal starts: $SHELL, else /bin/sh; on Windows
  PowerShell 7 (pwsh) when it is on the PATH, else Windows PowerShell,
  else cmd; empty where there is no pty. }
function DefaultTermShell: string;

{** Its arguments: a login shell on macOS, as Terminal starts one, so
  the PATH is the one path_helper and the profile make even for a
  Gittan started from the Finder; -NoLogo for PowerShell; none
  elsewhere. }
function DefaultTermArgs: TStringArray;

{** Gittan's environment for a shell in a terminal, into AList: TERM
  xterm-256color, COLORTERM truecolor, TERM_PROGRAM Gittan, a UTF-8
  LANG when no locale is set (a Gittan started from the Finder has
  none, and the shell would show every non-ASCII byte as an escape),
  without the variables Gittan sets for the programs it reads
  (FORCE_COLOR, CLICOLOR_FORCE). On Windows only COLORTERM and
  TERM_PROGRAM, as Windows Terminal: programs there take a missing TERM
  for the console, and Git's own messages follow the system language
  without a LANG. }
procedure TermEnvironment(AList: TStrings);

{** The UTF-8 locale a shell gets as LANG when none is set, '' for none
  (always on Windows): en_US.UTF-8 on macOS and other Unix, on Linux and
  FreeBSD the first of C.UTF-8 and en_US.UTF-8 that loads. }
function FallbackLang: string;

implementation

{$if defined(unix) and not defined(haiku)}
{$define GITTAN_PTY}
{$endif}

uses
  {$if defined(GITTAN_PTY)}
  BaseUnix, Unix, TermIO, initc, gittan.git;
  {$elseif defined(windows)}
  Windows, Math;
  {$else}
  Math;
  {$endif}

{$ifdef GITTAN_PTY}
const
  { BaseUnix has it on Darwin, not on Linux; 1 on every POSIX system. }
  CloseOnExec = 1;
  { fcntl's F_DUPFD, a copy of a descriptor at a number or above it,
    which the Linux RTL has no name for. }
  DupFdFrom = {$ifdef HAIKU}1{$else}0{$endif};
  { The most files the child closes before the exec, whatever the
    limit: a limit of millions would hold the start up. }
  MaxClosed = 65536;

function posix_openpt(AFlags: cint): cint; cdecl; external 'c';
function grantpt(AFd: cint): cint; cdecl; external 'c';
function unlockpt(AFd: cint): cint; cdecl; external 'c';
function ptsname(AFd: cint): PChar; cdecl; external 'c';
{$if defined(FREEBSD) or defined(DRAGONFLY) or defined(OPENBSD) or defined(NETBSD)}
{ Closes every descriptor from ALowFd up, whatever the limit and
  whether /dev/fd lists them (FreeBSD's lists 0 to 2 without fdescfs);
  a system call, safe in the child after the fork. Some return an int,
  which is not looked at. }
procedure closefrom(ALowFd: cint); cdecl; external 'c';
{$define HAVE_CLOSEFROM}
{$endif}

type
  TPCharArray = array of PChar;

{ The highest descriptor open in Gittan, from the folder that lists them
  (/proc/self/fd on Linux, /dev/fd elsewhere), or -1 where there is no
  such folder. A file can be open above the limit (opened before the
  limit came down) or above MaxClosed, which closing up to the limit
  would leave to the shell. Read before the fork: the child may not
  allocate. }
function HighestOpenFd: cint;
var
  Dir: pDir;
  Entry: pDirent;
  Name: string;
  Fd, Code: integer;
begin
  Result := -1;
  {$ifdef LINUX}
  Dir := FpOpendir('/proc/self/fd');
  if Dir = nil then
  {$endif}
    Dir := FpOpendir('/dev/fd');
  if Dir = nil then
    Exit;
  try
    repeat
      Entry := FpReaddir(Dir^);
      if Entry <> nil then
      begin
        Name := StrPas(PChar(@Entry^.d_name[0]));
        Val(Name, Fd, Code);
        if (Code = 0) and (Fd > Result) then
          Result := Fd;
      end;
    until Entry = nil;
  finally
    FpClosedir(Dir^);
  end;
end;

function ToPChars(AList: TStrings): TPCharArray;
var
  i: integer;
begin
  Result := nil;
  SetLength(Result, AList.Count + 1);
  for i := 0 to AList.Count - 1 do
    Result[i] := PChar(AList[i]);
  Result[AList.Count] := nil;
end;
{$endif}

{$ifdef windows}
const
  ProcThreadAttributePseudoConsole = $00020016;
  ExtendedStartupInfoPresent = $00080000;
  PipeSize = 65536;

type
  { A COORD (columns in the low word, rows in the high one) passed as the
    DWORD it is the size of, as every ABI passes it. }
  TCreatePseudoConsole = function(ASize: DWORD; AInput, AOutput: THandle;
    AFlags: DWORD; out AConsole: Pointer): HRESULT; stdcall;
  TResizePseudoConsole = function(AConsole: Pointer; ASize: DWORD): HRESULT; stdcall;
  TClosePseudoConsole = procedure(AConsole: Pointer); stdcall;
  TInitializeProcThreadAttributeList = function(AList: Pointer; ACount, AFlags: DWORD;
    var ASize: SIZE_T): BOOL; stdcall;
  TUpdateProcThreadAttribute = function(AList: Pointer; AFlags: DWORD;
    AAttribute: DWORD_PTR; AValue: Pointer; ASize: SIZE_T;
    APrevious, AReturnSize: Pointer): BOOL; stdcall;
  TDeleteProcThreadAttributeList = procedure(AList: Pointer); stdcall;

  TStartupInfoExW = record
    StartupInfo: STARTUPINFOW;
    AttributeList: Pointer;
  end;

var
  { Loaded from kernel32 the first time, so a Windows without ConPTY
    still starts Gittan. }
  ConPtyLoaded: boolean = False;
  CreatePseudoConsole: TCreatePseudoConsole = nil;
  ResizePseudoConsole: TResizePseudoConsole = nil;
  ClosePseudoConsole: TClosePseudoConsole = nil;
  InitializeProcThreadAttributeList: TInitializeProcThreadAttributeList = nil;
  UpdateProcThreadAttribute: TUpdateProcThreadAttribute = nil;
  DeleteProcThreadAttributeList: TDeleteProcThreadAttributeList = nil;

function LoadConPty: boolean;
var
  Lib: HMODULE;
begin
  if not ConPtyLoaded then
  begin
    ConPtyLoaded := True;
    Lib := GetModuleHandle('kernel32.dll');
    if Lib <> 0 then
    begin
      Pointer(CreatePseudoConsole) := GetProcAddress(Lib, 'CreatePseudoConsole');
      Pointer(ResizePseudoConsole) := GetProcAddress(Lib, 'ResizePseudoConsole');
      Pointer(ClosePseudoConsole) := GetProcAddress(Lib, 'ClosePseudoConsole');
      Pointer(InitializeProcThreadAttributeList) :=
        GetProcAddress(Lib, 'InitializeProcThreadAttributeList');
      Pointer(UpdateProcThreadAttribute) :=
        GetProcAddress(Lib, 'UpdateProcThreadAttribute');
      Pointer(DeleteProcThreadAttributeList) :=
        GetProcAddress(Lib, 'DeleteProcThreadAttributeList');
    end;
  end;
  Result := Assigned(CreatePseudoConsole) and Assigned(ResizePseudoConsole) and
    Assigned(ClosePseudoConsole) and Assigned(InitializeProcThreadAttributeList) and
    Assigned(UpdateProcThreadAttribute) and Assigned(DeleteProcThreadAttributeList);
end;

function ConsoleSize(ACols, ARows: integer): DWORD;
begin
  Result := DWORD(Word(ACols)) or (DWORD(Word(ARows)) shl 16);
end;

{ One argument as the C runtime reads it back: quoted when it has a
  space, a tab or a quote, its quotes escaped, and the backslashes before
  a quote or the closing one doubled. }
function QuoteArg(const AArg: string): string;
var
  i, Slashes: integer;
begin
  if (AArg <> '') and (LastDelimiter(' '#9'"', AArg) = 0) then
    Exit(AArg);
  Result := '"';
  Slashes := 0;
  for i := 1 to Length(AArg) do
    if AArg[i] = '\' then
    begin
      Inc(Slashes);
      Result := Result + '\';
    end
    else
    begin
      if AArg[i] = '"' then
        Result := Result + StringOfChar('\', Slashes + 1);
      Slashes := 0;
      Result := Result + AArg[i];
    end;
  Result := Result + StringOfChar('\', Slashes) + '"';
end;

{ The name of a NAME=value line. A leading = belongs to the name, as
  in the =C:=C:\dir lines cmd.exe keeps. }
function EnvName(const ALine: string): string;
var
  i: integer;
begin
  i := Pos('=', Copy(ALine, 2, MaxInt));
  if i = 0 then
    Result := ALine
  else
    Result := Copy(ALine, 1, i);
end;

{ By name alone, so A comes before A0 whatever their values. }
function CompareEnvNames(AList: TStringList; A, B: integer): integer;
begin
  Result := CompareText(EnvName(AList[A]), EnvName(AList[B]));
end;

{ The NAME=value lines as CreateProcess wants them: UTF-16, sorted by
  name, each ended by a #0 and the block by another. }
function EnvironmentBlock(AList: TStrings): UnicodeString;
var
  Sorted: TStringList;
  i: integer;
begin
  Result := '';
  Sorted := TStringList.Create;
  try
    Sorted.Assign(AList);
    Sorted.CustomSort(@CompareEnvNames);
    for i := 0 to Sorted.Count - 1 do
      if Sorted[i] <> '' then
        Result := Result + UTF8Decode(Sorted[i]) + #0;
  finally
    Sorted.Free;
  end;
  Result := Result + #0;
end;

function CloseConsoleThread(AConsole: Pointer): PtrInt;
begin
  ClosePseudoConsole(AConsole);
  Result := 0;
end;

{ Ends a WriteFile another thread waits in (Vista and later). }
function CancelSynchronousIo(AThread: THandle): BOOL; stdcall;
  external 'kernel32' name 'CancelSynchronousIo';

type
  { Writes what TGittanPty.Write kept to the console's input pipe. The
    pipe is synchronous: WriteFile comes back once conhost has read the
    bytes, and whether it goes on reading its input while its output is
    held up (the reader stops at 1 MB until the screen has taken some)
    is not promised. On the main thread a large paste could so wait on
    a program whose output waited on the main thread. }
  TPtyWriter = class(TThread)
  private
    FPty: TGittanPty;
  protected
    procedure Execute; override;
  public
    constructor Create(APty: TGittanPty);
  end;

constructor TPtyWriter.Create(APty: TGittanPty);
begin
  FPty := APty;
  inherited Create(False);
end;

procedure TPtyWriter.Execute;
const
  { A piece at a time, so the thread asks for Terminated in between. }
  Piece = 4096;
var
  S: string;
  Done: integer;
  N: DWORD;
  Ok: boolean;
begin
  while not Terminated do
  begin
    FPty.FLock.Enter;
    try
      S := FPty.FPending;
      FPty.FPending := '';
      FPty.FWriting := S <> '';
      FPty.FInFlight := Length(S);
    finally
      FPty.FLock.Leave;
    end;
    if S = '' then
    begin
      RTLEventWaitFor(FPty.FWake, 100);
      Continue;
    end;
    Done := 0;
    Ok := True;
    while Ok and (Done < Length(S)) and not Terminated do
    begin
      N := 0;
      Ok := WriteFile(FPty.FInput, S[Done + 1], Min(Piece, Length(S) - Done), N, nil) and
        (N > 0);
      Inc(Done, N);
      { What PendingSize counts goes down as the program reads it. }
      FPty.FLock.Enter;
      try
        FPty.FInFlight := Length(S) - Done;
      finally
        FPty.FLock.Leave;
      end;
    end;
    FPty.FLock.Enter;
    try
      FPty.FWriting := False;
      FPty.FInFlight := 0;
      { The console is gone, and what was to be written with it. }
      if not Ok and not Terminated then
      begin
        FPty.FInputGone := True;
        FPty.FPending := '';
      end;
    finally
      FPty.FLock.Leave;
    end;
  end;
end;

{ A variable of Gittan's environment in UTF-8: SysUtils reads the ANSI
  one, which turns a user folder such as C:\Users\Björn into question
  marks. }
function EnvVar(const AName: string): string;
var
  Buf: array[0..32767] of WideChar;
  N: DWORD;
begin
  N := GetEnvironmentVariableW(PWideChar(UTF8Decode(AName)), @Buf[0], Length(Buf));
  if (N = 0) or (N >= Length(Buf)) then
    Result := ''
  else
    Result := UTF8Encode(Copy(UnicodeString(PWideChar(@Buf[0])), 1, N));
end;
{$endif}

{ Gittan's environment as NAME=value lines in UTF-8. On Windows also the
  lines of the folder of each drive (=C:=C:\...), which cmd keeps
  there. }
procedure ReadEnvironment(AList: TStrings);
{$ifdef windows}
var
  Block, P: PWideChar;
begin
  AList.Clear;
  Block := GetEnvironmentStringsW;
  if Block = nil then
    Exit;
  try
    P := Block;
    while P^ <> #0 do
    begin
      AList.Add(UTF8Encode(UnicodeString(P)));
      while P^ <> #0 do
        Inc(P);
      Inc(P);
    end;
  finally
    FreeEnvironmentStringsW(Block);
  end;
end;
{$else}
var
  i: integer;
begin
  AList.Clear;
  for i := 1 to GetEnvironmentVariableCount do
    AList.Add(GetEnvironmentString(i));
end;
{$endif}

function DefaultTermShell: string;
begin
  {$if defined(GITTAN_PTY)}
  Result := SysUtils.GetEnvironmentVariable('SHELL');
  if (Result = '') or not FileExists(Result) then
    Result := '/bin/sh';
  {$elseif defined(windows)}
  { The PATH only: ExeSearch looks in Gittan's working folder first. A
    folder in it may be quoted ("C:\Tools\PowerShell 7"). }
  Result := FileSearch('pwsh.exe', EnvVar('PATH'), [sfoStripQuotes]);
  if Result = '' then
  begin
    Result := IncludeTrailingPathDelimiter(EnvVar('SystemRoot')) +
      'System32\WindowsPowerShell\v1.0\powershell.exe';
    if not FileExists(Result) then
      Result := EnvVar('ComSpec');
    if Result = '' then
      Result := 'cmd.exe';
  end;
  {$else}
  Result := '';
  {$endif}
end;

function DefaultTermArgs: TStringArray;
{$ifdef windows}
var
  Name: string;
{$endif}
begin
  Result := nil;
  {$ifdef darwin}
  Result := TStringArray.Create('-l');
  {$endif}
  {$ifdef windows}
  Name := LowerCase(ExtractFileName(DefaultTermShell));
  if (Name = 'pwsh.exe') or (Name = 'powershell.exe') then
    Result := TStringArray.Create('-NoLogo');
  {$endif}
end;

{$if defined(GITTAN_PTY) and (defined(linux) or defined(freebsd))}
const
  { newlocale's mask for LC_CTYPE: its category is 0 in glibc and musl,
    2 in FreeBSD, whose masks start at LC_COLLATE's (1). }
  LcCtypeMask = {$ifdef linux}1{$else}2{$endif};

function newlocale(AMask: cint; ALocale: PChar; ABase: Pointer): Pointer; cdecl;
  external 'c';
procedure freelocale(ALocale: Pointer); cdecl; external 'c';

{ This system has the locale AName (a Linux without en_US built has
  C.UTF-8 only, and one that has neither would warn at every program). }
function LocaleLoads(const AName: string): boolean;
var
  L: Pointer;
begin
  L := newlocale(LcCtypeMask, PChar(AName), nil);
  Result := L <> nil;
  if Result then
    freelocale(L);
end;
{$endif}

function FallbackLang: string;
begin
  {$if defined(windows)}
  Result := '';
  {$elseif defined(GITTAN_PTY) and (defined(linux) or defined(freebsd))}
  if LocaleLoads('C.UTF-8') then
    Result := 'C.UTF-8'
  else if LocaleLoads('en_US.UTF-8') then
    Result := 'en_US.UTF-8'
  else
    Result := '';
  {$else}
  { macOS has en_US.UTF-8 always, and no C.UTF-8 before macOS 15. }
  Result := 'en_US.UTF-8';
  {$endif}
end;

procedure TermEnvironment(AList: TStrings);
const
  Dropped: array[0..6] of string = ('TERM', 'COLORTERM', 'TERM_PROGRAM',
    'TERM_PROGRAM_VERSION', 'FORCE_COLOR', 'CLICOLOR_FORCE', 'TERM_SESSION_ID');
var
  Env: TStringList;
  k: integer;
  S, Name: string;
  Keep, HasLocale: boolean;
begin
  AList.Clear;
  HasLocale := False;
  Env := TStringList.Create;
  try
    ReadEnvironment(Env);
    for S in Env do
    begin
      { The = after the first character, for Windows' =C: lines. }
      Name := Copy(S, 1, Pos('=', Copy(S, 2, MaxInt)));
      if Name = '' then
        Continue;
      Keep := True;
      for k := 0 to High(Dropped) do
        {$ifdef windows}
        if SameText(Name, Dropped[k]) then
        {$else}
        if Name = Dropped[k] then
        {$endif}
          Keep := False;
      if not Keep then
        Continue;
      { An empty LANG= would hide the fallback below from getenv, which
        reads the first one; empty, it means nothing anyway. }
      if (Name = 'LANG') and (Length(S) = Length(Name) + 1) then
        Continue;
      if ((Name = 'LANG') or (Name = 'LC_ALL') or (Name = 'LC_CTYPE')) and
        (Length(S) > Length(Name) + 1) then
        HasLocale := True;
      AList.Add(S);
    end;
  finally
    Env.Free;
  end;
  {$ifndef windows}
  AList.Add('TERM=xterm-256color');
  {$endif}
  AList.Add('COLORTERM=truecolor');
  AList.Add('TERM_PROGRAM=Gittan');
  if not HasLocale then
  begin
    S := FallbackLang;
    if S <> '' then
      AList.Add('LANG=' + S);
  end;
end;

{ TGittanPty }

constructor TGittanPty.Create;
begin
  inherited Create;
  FPid := 0;
  FMaster := -1;
  {$ifdef windows}
  FLock := SyncObjs.TCriticalSection.Create;
  FWake := RTLEventCreate;
  {$endif}
end;

destructor TGittanPty.Destroy;
{$ifdef GITTAN_PTY}
var
  i: integer;
  Status: cint;
  R: TPid;
{$endif}
begin
  {$ifdef windows}
  { The output pipe first, so closing the console does not wait for
    bytes nobody reads; closing it ends the programs on it. }
  if FOutput <> 0 then
    CloseHandle(FOutput);
  FOutput := 0;
  CloseConsole(True);
  if (FProcess <> 0) and Running then
    TerminateProcess(FProcess, 1);
  { Before its pipe and its lock go. }
  StopWriter;
  if FInput <> 0 then
    CloseHandle(FInput);
  if FProcess <> 0 then
    CloseHandle(FProcess);
  RTLEventDestroy(FWake);
  FLock.Free;
  {$endif}
  {$ifdef GITTAN_PTY}
  if (FPid > 0) and Running then
    Terminate;
  if FMaster >= 0 then
    FpClose(FMaster);
  { Reaps the child, so no zombie stays with Gittan: a shell ends a few
    milliseconds after the hangup; one that ignores it for 200 ms is
    killed, as closing a terminal window does. }
  if (FPid > 0) and not FExited then
  begin
    for i := 1 to 100 do
    begin
      if not Running then
        Break;
      Sleep(2);
    end;
    if Running then
    begin
      FpKill(FPid, SIGKILL);
      repeat
        R := FpWaitPid(FPid, Status, 0);
      until (R >= 0) or (fpgeterrno <> ESysEINTR);
      FExited := True;
      FExitCode := 128 + SIGKILL;
    end;
  end;
  {$endif}
  inherited Destroy;
end;

function TGittanPty.Start(const AProgram: string; const AArgs: array of string;
  const ADir: string; AEnv: TStrings; ACols, ARows: integer): boolean;
{$if defined(GITTAN_PTY)}
var
  Args, Env: TStringList;
  ArgV, EnvV: TPCharArray;
  SlaveName, Dir: string;
  Slave, Fd, LastFd, i: cint;
  {$IF DECLARED(FpGetRLimit) AND DECLARED(RLIMIT_NOFILE)}
  Limit: TRLimit;
  {$ENDIF}
  Size: TWinSize;
  Mask: TSigSet;
  Child: TPid;
  S: string;
  Report: TFilDes;
  Failed: array[0..1] of cint;
  N: TSsize;
  Status, Err: cint;
begin
  Result := False;
  FError := '';
  FCols := ACols;
  FRows := ARows;
  { The master and the report pipe are made and set close-on-exec while
    holding the lock every other start of a process takes (HoldSpawn),
    so no process forks before they are close-on-exec: one forked on
    another thread afterwards holds them only until its exec, whereas a
    git forked before the mark would keep them open through its exec,
    and Start would wait on the pipe for as long as that git ran. }
  HoldSpawn(True);
  try
    FMaster := posix_openpt(O_RDWR or O_NOCTTY);
    if FMaster < 0 then
    begin
      { libc's own errno: the RTL's fpgeterrno holds what its own calls
        left there. }
      FError := 'posix_openpt: ' + SysErrorMessage(fpgetCerrno);
      Exit;
    end;
    { The master is Gittan's alone: a program it starts later must not
      keep it open, or the shell would never see its terminal close. }
    FpFcntl(FMaster, F_SETFD, CloseOnExec);
    { The child tells over this pipe why it could not start the program;
      a successful exec closes it (close-on-exec) and Start reads nothing. }
    if FpPipe(Report) <> 0 then
    begin
      FError := 'pipe: ' + SysErrorMessage(fpgeterrno);
      FpClose(FMaster);
      FMaster := -1;
      Exit;
    end;
    { Past the standard three, which the child gives the terminal: a
      Gittan started with those closed got the pipe there, and the
      child's word of a failed start went to the terminal instead. }
    for i := 0 to 1 do
      if Report[i] <= 2 then
      begin
        Fd := FpFcntl(Report[i], DupFdFrom, 3);
        if Fd < 0 then
        begin
          FError := 'pipe: ' + SysErrorMessage(fpgeterrno);
          FpClose(Report[0]);
          FpClose(Report[1]);
          FpClose(FMaster);
          FMaster := -1;
          Exit;
        end;
        FpClose(Report[i]);
        Report[i] := Fd;
      end;
    FpFcntl(Report[0], F_SETFD, CloseOnExec);
    FpFcntl(Report[1], F_SETFD, CloseOnExec);
  finally
    HoldSpawn(False);
  end;
  if (grantpt(FMaster) <> 0) or (unlockpt(FMaster) <> 0) or
    (ptsname(FMaster) = nil) then
  begin
    FError := 'grantpt: ' + SysErrorMessage(fpgetCerrno);
    FpClose(Report[0]);
    FpClose(Report[1]);
    FpClose(FMaster);
    FMaster := -1;
    Exit;
  end;
  { Non-blocking, so a write to a program that does not read never holds
    up the main thread (Write keeps the rest); Read waits with poll. }
  FpFcntl(FMaster, F_SETFL, FpFcntl(FMaster, F_GETFL) or O_NONBLOCK);
  SlaveName := StrPas(ptsname(FMaster));
  { The child sets the size on the slave (macOS forgets one set on the
    master before the slave is open); Start returns only after the exec,
    so a Resize after it is never undone. }
  Size.ws_col := ACols;
  Size.ws_row := ARows;
  Size.ws_xpixel := 0;
  Size.ws_ypixel := 0;
  Dir := ADir;
  Args := TStringList.Create;
  Env := TStringList.Create;
  try
    Args.Add(AProgram);
    for S in AArgs do
      Args.Add(S);
    if AEnv <> nil then
      Env.Assign(AEnv)
    else
      ReadEnvironment(Env);
    ArgV := ToPChars(Args);
    EnvV := ToPChars(Env);
    FpSigEmptySet(Mask);
    { The highest file there can be, asked for here: the child closes
      up to it. With the limit raised past the usual 1024 a file over
      it would stay open in the shell. }
    LastFd := 1023;
    {$IF DECLARED(FpGetRLimit) AND DECLARED(RLIMIT_NOFILE)}
    if FpGetRLimit(RLIMIT_NOFILE, @Limit) = 0 then
      if Limit.rlim_cur > MaxClosed then
        LastFd := MaxClosed - 1
      else if Limit.rlim_cur > 1024 then
        LastFd := Limit.rlim_cur - 1;
    {$ENDIF}
    { Up to the highest one open now too: one opened on another thread
      meanwhile takes the lowest free number, under the bound above. }
    Fd := HighestOpenFd;
    if Fd > LastFd then
      LastFd := Fd;
    { The report pipe is kept by the loop, not by where closefrom
      starts. }
    if Report[1] > LastFd then
      LastFd := Report[1];
    Child := FpFork;
    if Child = 0 then
    begin
      { The child: system calls only, up to the exec. }
      FpSigProcMask(SIG_SETMASK, @Mask, nil);
      for i := 1 to 31 do
        if (i <> SIGKILL) and (i <> SIGSTOP) then
          FpSignal(i, signalhandler(SIG_DFL));
      FpSetsid;
      Failed[0] := 0;
      Slave := FpOpen(PChar(SlaveName), O_RDWR);
      if Slave >= 0 then
      begin
        FpIOCtl(Slave, TIOCSCTTY, nil);
        FpIOCtl(Slave, TIOCSWINSZ, @Size);
        { A shell without the terminal as one of its streams is no start
          either, said as the terminal's failure. }
        Failed[0] := 1;
        if (FpDup2(Slave, 0) >= 0) and (FpDup2(Slave, 1) >= 0) and (FpDup2(Slave, 2) >= 0) then
        begin
          { Gittan's own files, its pipes and the other terminals'
            masters stay with Gittan; the report pipe stays until the
            exec. }
          for Fd := 3 to LastFd do
            if Fd <> Report[1] then
              FpClose(Fd);
          {$ifdef HAVE_CLOSEFROM}
          { And all above, which /dev/fd may not have shown. }
          closefrom(LastFd + 1);
          {$endif}
          { A folder that is gone fails the start rather than starting
            the shell in Gittan's own. }
          Failed[0] := 2;
          if (Dir = '') or (FpChdir(PChar(Dir)) = 0) then
          begin
            Failed[0] := 3;
            FpExecve(ArgV[0], PPChar(@ArgV[0]), PPChar(@EnvV[0]));
          end;
        end;
      end
      else
        Failed[0] := 1;
      Failed[1] := fpgeterrno;
      FpWrite(Report[1], Failed, SizeOf(Failed));
      FpExit(127);
    end;
    FpClose(Report[1]);
    if Child < 0 then
    begin
      FError := 'fork: ' + SysErrorMessage(fpgeterrno);
      FpClose(Report[0]);
      FpClose(FMaster);
      FMaster := -1;
      Exit;
    end;
    repeat
      N := FpRead(Report[0], Failed, SizeOf(Failed));
    until (N >= 0) or (fpgeterrno <> ESysEINTR);
    Err := fpgeterrno;
    FpClose(Report[0]);
    { Nothing read is the exec closing the pipe: the start went well.
      A report cut short, or a read that failed, tells nothing of the
      child, which is ended rather than taken for a start. }
    if N <> 0 then
    begin
      if N = SizeOf(Failed) then
      begin
        case Failed[0] of
          1: FError := SlaveName + ': ';
          2: FError := Dir + ': ';
          else
            FError := AProgram + ': ';
        end;
        FError := FError + SysErrorMessage(Failed[1]);
      end
      else
      begin
        if N < 0 then
          FError := 'pipe: ' + SysErrorMessage(Err)
        else
          FError := 'pipe: short report';
        FpKill(Child, SIGKILL);
      end;
      repeat
      until (FpWaitPid(Child, Status, 0) >= 0) or (fpgeterrno <> ESysEINTR);
      FpClose(FMaster);
      FMaster := -1;
      Exit;
    end;
    FPid := Child;
    FExited := False;
    Result := True;
  finally
    Env.Free;
    Args.Free;
  end;
end;
{$elseif defined(windows)}
var
  InRead, InWrite, OutRead, OutWrite: THandle;
  Info: TStartupInfoExW;
  Proc: PROCESS_INFORMATION;
  AttrSize: SIZE_T;
  Attrs: Pointer;
  Line, Dir, EnvBlock: UnicodeString;
  Env: TStringList;
  S: string;
  R: HRESULT;
  Ok, Inited: boolean;
begin
  Result := False;
  FError := '';
  FCols := ACols;
  FRows := ARows;
  if not LoadConPty then
  begin
    FError := 'This Windows has no pseudo console (Windows 10 1809 or later).';
    Exit;
  end;
  { Each pipe's handles are kept here until both pipes exist, so a
    failed second one leaves nothing open. }
  if not CreatePipe(InRead, InWrite, nil, PipeSize) then
  begin
    FError := 'CreatePipe: ' + SysErrorMessage(GetLastError);
    Exit;
  end;
  if not CreatePipe(OutRead, OutWrite, nil, PipeSize) then
  begin
    FError := 'CreatePipe: ' + SysErrorMessage(GetLastError);
    CloseHandle(InRead);
    CloseHandle(InWrite);
    Exit;
  end;
  FInput := InWrite;
  FOutput := OutRead;
  R := CreatePseudoConsole(ConsoleSize(ACols, ARows), InRead, OutWrite, 0, FConsole);
  { The console has its own copies of its ends of the pipes. }
  CloseHandle(InRead);
  CloseHandle(OutWrite);
  if R <> S_OK then
  begin
    FError := 'CreatePseudoConsole: ' + SysErrorMessage(R);
    FConsole := nil;
    { The pipes' own ends go too: the view keeps a pty that did not
      start until the next one. }
    CloseHandle(FInput);
    CloseHandle(FOutput);
    FInput := 0;
    FOutput := 0;
    Exit;
  end;
  Line := UTF8Decode(QuoteArg(AProgram));
  for S in AArgs do
    Line := Line + ' ' + UTF8Decode(QuoteArg(S));
  Dir := UTF8Decode(ADir);
  Env := TStringList.Create;
  try
    if AEnv <> nil then
      Env.Assign(AEnv)
    else
      ReadEnvironment(Env);
    EnvBlock := EnvironmentBlock(Env);
  finally
    Env.Free;
  end;
  AttrSize := 0;
  InitializeProcThreadAttributeList(nil, 1, 0, AttrSize);
  Attrs := GetMem(AttrSize);
  Inited := False;
  try
    FillChar(Info, SizeOf(Info), 0);
    Info.StartupInfo.cb := SizeOf(Info);
    { Standard handles that are none, or a Gittan whose own are
      redirected would hand those to the program instead of the
      console's. }
    Info.StartupInfo.dwFlags := STARTF_USESTDHANDLES;
    Info.StartupInfo.hStdInput := INVALID_HANDLE_VALUE;
    Info.StartupInfo.hStdOutput := INVALID_HANDLE_VALUE;
    Info.StartupInfo.hStdError := INVALID_HANDLE_VALUE;
    Info.AttributeList := Attrs;
    { A list made is deleted again, also when the console could not be
      put in it. }
    Inited := InitializeProcThreadAttributeList(Attrs, 1, 0, AttrSize);
    Ok := Inited and UpdateProcThreadAttribute(Attrs, 0, ProcThreadAttributePseudoConsole,
      FConsole, SizeOf(FConsole), nil, nil);
    if Ok then
    begin
      FillChar(Proc, SizeOf(Proc), 0);
      UniqueString(Line);
      Ok := CreateProcessW(nil, PWideChar(Line), nil, nil, False,
        ExtendedStartupInfoPresent or CREATE_UNICODE_ENVIRONMENT,
        PWideChar(EnvBlock), PWideChar(Pointer(Dir)), Info.StartupInfo, Proc);
      if not Ok then
        FError := AProgram + ': ' + SysErrorMessage(GetLastError);
    end
    else if Inited then
      FError := 'UpdateProcThreadAttribute: ' + SysErrorMessage(GetLastError)
    else
      FError := 'InitializeProcThreadAttributeList: ' + SysErrorMessage(GetLastError);
  finally
    if Inited then
      DeleteProcThreadAttributeList(Attrs);
    FreeMem(Attrs);
  end;
  if not Ok then
  begin
    { The pipes first: before Windows 11 24H2 closing a console whose
      output nobody reads can wait for ever. }
    CloseHandle(FInput);
    CloseHandle(FOutput);
    FInput := 0;
    FOutput := 0;
    CloseConsole(True);
    Exit;
  end;
  CloseHandle(Proc.hThread);
  FProcess := Proc.hProcess;
  FPid := Proc.dwProcessId;
  FExited := False;
  Result := True;
end;
{$else}
begin
  FError := 'No terminal on this system yet.';
  FCols := ACols;
  FRows := ARows;
  Result := False;
end;
{$endif}

function TGittanPty.Read(var ABuffer; ACount: integer): integer;
{$ifdef GITTAN_PTY}
var
  Err: longint;
{$endif}
begin
  Result := 0;
  {$ifdef GITTAN_PTY}
  if FMaster < 0 then
    Exit;
  repeat
    Result := FpRead(FMaster, ABuffer, ACount);
    if Result >= 0 then
      Break;
    Err := fpgeterrno;
    { The master is non-blocking: nothing yet (a flush on the child's
      side can take back what WaitReadable saw, on macOS), so wait for
      it, but no more than 100 ms, so that the reader gets to ask for
      Terminated: -1, nothing yet. }
    if Err = ESysEAGAIN then
    begin
      if not WaitReadable(100) then
        Exit(-1);
    end
    else if Err <> ESysEINTR then
      Break;
  until False;
  { Linux says EIO once the last holder of the terminal closed it. }
  if Result < 0 then
    Result := 0;
  {$endif}
  {$ifdef windows}
  if (FOutput = 0) or (ACount <= 0) then
    Exit;
  if not ReadFile(FOutput, ABuffer, ACount, DWORD(Result), nil) then
    Result := 0;
  {$endif}
end;

function TGittanPty.WaitReadable(AMs: integer): boolean;
{$if defined(GITTAN_PTY)}
var
  P: TPollFd;
  R: cint;
begin
  if FMaster < 0 then
    Exit(True);
  P.fd := FMaster;
  P.events := POLLIN;
  P.revents := 0;
  repeat
    R := FpPoll(@P, 1, AMs);
  until (R >= 0) or (fpgeterrno <> ESysEINTR);
  { POLLHUP or an error: Read returns the end. }
  Result := R <> 0;
end;
{$elseif defined(windows)}
const
  { How long output still coming is read after the program ended before
    the console is closed over it, in milliseconds. }
  ExitGrace = 2000;
  { How long the pipe must stay empty after the program ended before the
    console is closed: conhost draws the last frame a little after the
    exit, and closing first loses it (before Windows 11 24H2). }
  ExitQuiet = 150;
var
  Stop: QWord;
  Avail: DWORD;
begin
  if FOutput = 0 then
    Exit(True);
  Stop := GetTickCount64 + QWord(Max(AMs, 0));
  repeat
    Avail := 0;
    { A broken pipe: Read returns the end. }
    if not PeekNamedPipe(FOutput, nil, 0, nil, @Avail, nil) then
      Exit(True);
    { The program ended: closing its console flushes its last bytes and
      then breaks the pipe. Only once the pipe has been empty for
      ExitQuiet, as closing over bytes not yet read, or before conhost
      drew its last frame, loses what the program wrote last; but
      something else on the console that goes on writing would keep the
      pipe from ever being empty and the console open, so after
      ExitGrace it is closed all the same. CloseConsole closes it once. }
    if (FConsole <> nil) and (WaitForSingleObject(FProcess, 0) = WAIT_OBJECT_0) then
    begin
      if FExitSeen = 0 then
        FExitSeen := GetTickCount64;
      if Avail > 0 then
        FQuietSince := 0
      else if FQuietSince = 0 then
        FQuietSince := GetTickCount64;
      if ((FQuietSince <> 0) and (GetTickCount64 - FQuietSince >= ExitQuiet)) or
        (GetTickCount64 - FExitSeen >= ExitGrace) then
        CloseConsole(False);
    end;
    if Avail > 0 then
      Exit(True);
    if GetTickCount64 >= Stop then
      Exit(False);
    Sleep(Min(10, AMs));
  until False;
end;
{$else}
begin
  Result := True;
end;
{$endif}

function TGittanPty.Write(const AData: string): boolean;
begin
  {$ifdef windows}
  { The writer first: one that cannot start leaves nothing queued for
    the next to send. }
  if (FWriter = nil) and (FInput <> 0) then
    FWriter := TPtyWriter.Create(Self);
  FLock.Enter;
  try
    Result := (FInput <> 0) and not FInputGone;
    if Result then
      FPending := FPending + AData;
  finally
    FLock.Leave;
  end;
  if Result then
    RTLEventSetEvent(FWake);
  {$else}
  FPending := FPending + AData;
  Result := Flush;
  {$endif}
end;

function TGittanPty.PendingSize: integer;
begin
  {$ifdef windows}
  { The piece the writer took counts until it is written. }
  FLock.Enter;
  try
    Result := Length(FPending) + FInFlight;
  finally
    FLock.Leave;
  end;
  {$else}
  Result := Length(FPending);
  {$endif}
end;

function TGittanPty.HasPending: boolean;
begin
  {$ifdef windows}
  FLock.Enter;
  try
    Result := (FPending <> '') or FWriting;
  finally
    FLock.Leave;
  end;
  {$else}
  Result := FPending <> '';
  {$endif}
end;

{$ifdef windows}
procedure TGittanPty.StopWriter;
begin
  if FWriter = nil then
    Exit;
  FWriter.Terminate;
  RTLEventSetEvent(FWake);
  { A write nobody reads is ended; asked again, as the thread may have
    been between two writes the first time. }
  while WaitForSingleObject(FWriter.Handle, 10) = WAIT_TIMEOUT do
    CancelSynchronousIo(FWriter.Handle);
  FWriter.WaitFor;
  FreeAndNil(FWriter);
end;
{$endif}

function TGittanPty.Flush: boolean;
{$if defined(GITTAN_PTY)}
const
  { How long one call goes on writing while the program takes it, and
    how long it waits for room before the rest is left for the next
    call, in milliseconds. macOS's terminal takes about 1 KB at a time,
    so one write a call sent a paste of 1 MB in a quarter of a minute,
    the keys typed after it behind it. A program that reads nothing
    costs a call the short wait alone. }
  FlushMs = 8;
  RoomMs = 2;
var
  Done, N: integer;
  Began: QWord;
  P: TPollFd;
  R: cint;
begin
  Result := FMaster >= 0;
  if not Result then
  begin
    FPending := '';
    Exit;
  end;
  Done := 0;
  Began := GetTickCount64;
  { The clock is asked before every write, also after one that went well
    or was interrupted; the first is always made. }
  while (Done < Length(FPending)) and ((Done = 0) or (GetTickCount64 - Began < FlushMs)) do
  begin
    N := FpWrite(FMaster, FPending[Done + 1], Length(FPending) - Done);
    if N > 0 then
      Inc(Done, N)
    else if (N < 0) and (fpgeterrno = ESysEINTR) then
    begin
      if GetTickCount64 - Began >= FlushMs then
        Break;
    end
    else
    begin
      { Anything but full (EAGAIN): the terminal is gone, and so is the
        rest. }
      if (N < 0) and (fpgeterrno <> ESysEAGAIN) then
      begin
        Result := False;
        Done := Length(FPending);
        Break;
      end;
      { Full: the rest waits for the next call, unless the program
        makes room at once. }
      if GetTickCount64 - Began >= FlushMs then
        Break;
      P.fd := FMaster;
      P.events := POLLOUT;
      P.revents := 0;
      repeat
        R := FpPoll(@P, 1, RoomMs);
      until (R >= 0) or (fpgeterrno <> ESysEINTR) or (GetTickCount64 - Began >= FlushMs);
      if R <= 0 then
        Break;
    end;
  end;
  Delete(FPending, 1, Done);
end;
{$elseif defined(windows)}
begin
  { The writer thread writes; nothing waits here. }
  FLock.Enter;
  try
    Result := (FInput <> 0) and not FInputGone;
  finally
    FLock.Leave;
  end;
end;
{$else}
begin
  FPending := '';
  Result := False;
end;
{$endif}

procedure TGittanPty.Resize(ACols, ARows: integer);
{$ifdef GITTAN_PTY}
var
  Size: TWinSize;
{$endif}
begin
  if (ACols = FCols) and (ARows = FRows) then
    Exit;
  FCols := ACols;
  FRows := ARows;
  {$ifdef GITTAN_PTY}
  if FMaster < 0 then
    Exit;
  Size.ws_col := ACols;
  Size.ws_row := ARows;
  Size.ws_xpixel := 0;
  Size.ws_ypixel := 0;
  { The kernel sends SIGWINCH to the terminal's foreground group. }
  FpIOCtl(FMaster, TIOCSWINSZ, @Size);
  {$endif}
  {$ifdef windows}
  { Under the lock, so the console is not closed meanwhile. }
  FLock.Enter;
  try
    if FConsole <> nil then
      ResizePseudoConsole(FConsole, ConsoleSize(ACols, ARows));
  finally
    FLock.Leave;
  end;
  {$endif}
end;

function TGittanPty.Running: boolean;
{$ifdef GITTAN_PTY}
var
  Status: cint;
  R: TPid;
{$endif}
begin
  Result := False;
  {$ifdef GITTAN_PTY}
  if (FPid <= 0) or FExited then
    Exit;
  repeat
    R := FpWaitPid(FPid, Status, WNOHANG);
  until (R >= 0) or (fpgeterrno <> ESysEINTR);
  if R = 0 then
    Exit(True);
  FExited := True;
  if R < 0 then
    FExitCode := -1
  else if WIFEXITED(Status) then
    FExitCode := WEXITSTATUS(Status)
  else if WIFSIGNALED(Status) then
    FExitCode := 128 + WTERMSIG(Status)
  else
    FExitCode := -1;
  {$endif}
  {$ifdef windows}
  if (FProcess = 0) or FExited then
    Exit;
  if WaitForSingleObject(FProcess, 0) <> WAIT_OBJECT_0 then
    Exit(True);
  FExited := True;
  if not GetExitCodeProcess(FProcess, DWORD(FExitCode)) then
    FExitCode := -1;
  {$endif}
end;

procedure TGittanPty.Terminate;
begin
  {$ifdef GITTAN_PTY}
  if (FPid > 0) and not FExited then
  begin
    { The session is the shell's process group; SIGCONT wakes a stopped
      one so it hears the hangup. }
    FpKill(-FPid, SIGHUP);
    FpKill(-FPid, SIGCONT);
    FpKill(FPid, SIGHUP);
  end;
  {$endif}
  {$ifdef windows}
  { The shell at once, since a program has seconds to answer
    CTRL_CLOSE_EVENT and cmd goes on with its line meanwhile; then the
    console, as closing a console window, which sends that to what the
    shell started. }
  if (FProcess <> 0) and not FExited then
  begin
    TerminateProcess(FProcess, 1);
    CloseConsole(False);
  end;
  {$endif}
end;

{$ifdef windows}
procedure TGittanPty.CloseConsole(AWait: boolean);
var
  Console: Pointer;
  Thread: TThreadID;
begin
  FLock.Enter;
  try
    Console := FConsole;
    FConsole := nil;
  finally
    FLock.Leave;
  end;
  if Console = nil then
    Exit;
  if AWait then
    ClosePseudoConsole(Console)
  else
  begin
    Thread := BeginThread(TThreadFunc(@CloseConsoleThread), Console);
    if Thread = 0 then
    begin
      { No thread to close it on: not here, as before Windows 11 24H2
        the close waits for the output to be read, which the caller
        (the reader) would then never do. The console is kept, so the
        next call tries again and Destroy closes it after the pipe. }
      FLock.Enter;
      try
        if FConsole = nil then
          FConsole := Console;
      finally
        FLock.Leave;
      end;
    end
    else
      CloseThread(Thread);
  end;
end;
{$endif}

{ TGittanPtyReader }

constructor TGittanPtyReader.Create(APty: TGittanPty);
begin
  FPty := APty;
  FHead := 1;
  FLock := SyncObjs.TCriticalSection.Create;
  inherited Create(False);
end;

destructor TGittanPtyReader.Destroy;
begin
  { Execute looks at Terminated at least every 100 ms. }
  Terminate;
  { Handle is 0 when the thread could not be made (Create raised), and
    WaitFor would then wait for ever for a thread that never runs. }
  if Handle <> TThreadID(0) then
    WaitFor;
  FLock.Free;
  inherited Destroy;
end;

procedure TGittanPtyReader.Execute;
var
  Buf: array[0..16383] of byte;
  N: integer;
  S: string;
  Full: boolean;
begin
  repeat
    FLock.Enter;
    try
      Full := Length(FBuffer) - FHead + 1 >= MaxBuffer;
    finally
      FLock.Leave;
    end;
    if Full then
    begin
      Sleep(5);
      N := 1;
      Continue;
    end;
    { Asks for Terminated now and then: closing the terminal does not end
      a read another thread waits in on Linux. }
    if not FPty.WaitReadable(100) then
    begin
      N := 1;
      Continue;
    end;
    N := FPty.Read(Buf, SizeOf(Buf));
    if N < 0 then
    begin
      N := 1;
      Continue;
    end;
    if N > 0 then
    begin
      SetString(S, PChar(@Buf[0]), N);
      FLock.Enter;
      try
        FBuffer := FBuffer + S;
      finally
        FLock.Leave;
      end;
    end;
  until (N <= 0) or Terminated;
  FLock.Enter;
  try
    FEnded := True;
  finally
    FLock.Leave;
  end;
end;

function TGittanPtyReader.Take(AMax: integer): string;
begin
  FLock.Enter;
  try
    if Length(FBuffer) - FHead + 1 <= AMax then
    begin
      if FHead = 1 then
        Result := FBuffer
      else
        Result := Copy(FBuffer, FHead, MaxInt);
      FBuffer := '';
      FHead := 1;
    end
    else
    begin
      Result := Copy(FBuffer, FHead, AMax);
      Inc(FHead, AMax);
      if FHead > Length(FBuffer) div 2 then
      begin
        Delete(FBuffer, 1, FHead - 1);
        FHead := 1;
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

function TGittanPtyReader.Ended: boolean;
begin
  FLock.Enter;
  try
    Result := FEnded;
  finally
    FLock.Leave;
  end;
end;

end.
