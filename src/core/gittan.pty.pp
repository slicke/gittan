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
  of a program with threads must. Windows (ConPTY) and Haiku have none
  yet: Start fails there with Error set.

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
  public
    constructor Create;
    {** Ends the program (Terminate) when it still runs and closes the
      terminal. }
    destructor Destroy; override;
    {** Starts AProgram with AArgs (not counting the program itself) in
      ADir with the environment AEnv (NAME=value lines; Gittan's own
      when nil) on a terminal of ACols by ARows; false, with Error set,
      when it could not. }
    function Start(const AProgram: string; const AArgs: array of string;
      const ADir: string; AEnv: TStrings; ACols, ARows: integer): boolean;
    {** Waits for what the program writes and puts up to ACount bytes of
      it in ABuffer; 0 once the terminal is closed on its side. }
    function Read(var ABuffer; ACount: integer): integer;
    {** True when Read has something to return (bytes or the end) within
      AMs milliseconds. }
    function WaitReadable(AMs: integer): boolean;
    {** Writes AData as typed on the terminal; false when it could not. }
    function Write(const AData: string): boolean;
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
      signal for one ended by a signal, as a shell says. }
    property ExitCode: integer read FExitCode;
    property Error: string read FError;
  end;

  { TGittanPtyReader }

  {** Reads a pty in a thread of its own and keeps what came until the
    main thread takes it (Take), which a timer does. The pty stays the
    owner's and outlives the reader. }
  TGittanPtyReader = class(TThread)
  private
    FPty: TGittanPty;
    FLock: TCriticalSection;
    FBuffer: string;
    FEnded: boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(APty: TGittanPty);
    destructor Destroy; override;
    {** What came since the last Take. }
    function Take: string;
    {** True once the terminal was closed on the program's side and
      everything it wrote was read; what is left is still to Take. }
    function Ended: boolean;
  end;

{** The shell a terminal starts: $SHELL, else /bin/sh; empty where there
  is no pty. }
function DefaultTermShell: string;

{** Its arguments: a login shell on macOS, as Terminal starts one, so
  the PATH is the one path_helper and the profile make even for a
  Gittan started from the Finder; none elsewhere. }
function DefaultTermArgs: TStringArray;

{** Gittan's environment for a shell in a terminal, into AList: TERM
  xterm-256color, COLORTERM truecolor, TERM_PROGRAM Gittan, a UTF-8
  LANG when no locale is set (a Gittan started from the Finder has
  none, and the shell would show every non-ASCII byte as an escape),
  without the variables Gittan sets for the programs it reads
  (FORCE_COLOR, CLICOLOR_FORCE). }
procedure TermEnvironment(AList: TStrings);

implementation

{$if defined(unix) and not defined(haiku)}
{$define GITTAN_PTY}
{$endif}

uses
  {$ifdef GITTAN_PTY}
  BaseUnix, Unix, TermIO;
  {$else}
  Math;
  {$endif}

{$ifdef GITTAN_PTY}
const
  { BaseUnix has it on Darwin, not on Linux; 1 on every POSIX system. }
  CloseOnExec = 1;

function posix_openpt(AFlags: cint): cint; cdecl; external 'c';
function grantpt(AFd: cint): cint; cdecl; external 'c';
function unlockpt(AFd: cint): cint; cdecl; external 'c';
function ptsname(AFd: cint): PChar; cdecl; external 'c';

type
  TPCharArray = array of PChar;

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

function DefaultTermShell: string;
begin
  {$ifdef GITTAN_PTY}
  Result := GetEnvironmentVariable('SHELL');
  if (Result = '') or not FileExists(Result) then
    Result := '/bin/sh';
  {$else}
  Result := '';
  {$endif}
end;

function DefaultTermArgs: TStringArray;
begin
  Result := nil;
  {$ifdef darwin}
  Result := TStringArray.Create('-l');
  {$endif}
end;

procedure TermEnvironment(AList: TStrings);
const
  Dropped: array[0..6] of string = ('TERM', 'COLORTERM', 'TERM_PROGRAM',
    'TERM_PROGRAM_VERSION', 'FORCE_COLOR', 'CLICOLOR_FORCE', 'TERM_SESSION_ID');
var
  i, k: integer;
  S, Name: string;
  Keep, HasLocale: boolean;
begin
  AList.Clear;
  HasLocale := False;
  for i := 1 to GetEnvironmentVariableCount do
  begin
    S := GetEnvironmentString(i);
    Name := Copy(S, 1, Pos('=', S) - 1);
    if Name = '' then
      Continue;
    Keep := True;
    for k := 0 to High(Dropped) do
      if Name = Dropped[k] then
        Keep := False;
    if not Keep then
      Continue;
    if ((Name = 'LANG') or (Name = 'LC_ALL') or (Name = 'LC_CTYPE')) and
      (Length(S) > Length(Name) + 1) then
      HasLocale := True;
    AList.Add(S);
  end;
  AList.Add('TERM=xterm-256color');
  AList.Add('COLORTERM=truecolor');
  AList.Add('TERM_PROGRAM=Gittan');
  if not HasLocale then
    AList.Add('LANG=en_US.UTF-8');
end;

{ TGittanPty }

constructor TGittanPty.Create;
begin
  inherited Create;
  FPid := 0;
  FMaster := -1;
end;

destructor TGittanPty.Destroy;
begin
  {$ifdef GITTAN_PTY}
  if (FPid > 0) and Running then
    Terminate;
  if FMaster >= 0 then
    FpClose(FMaster);
  { Reaps the child when it is gone by now, so no zombie is left; one
    that ignores the hangup is left to init. }
  if (FPid > 0) and not FExited then
    Running;
  {$endif}
  inherited Destroy;
end;

function TGittanPty.Start(const AProgram: string; const AArgs: array of string;
  const ADir: string; AEnv: TStrings; ACols, ARows: integer): boolean;
{$ifdef GITTAN_PTY}
var
  Args, Env: TStringList;
  ArgV, EnvV: TPCharArray;
  SlaveName, Dir: string;
  Slave, Fd, i: cint;
  Size: TWinSize;
  Mask: TSigSet;
  Child: TPid;
  S: string;
begin
  Result := False;
  FError := '';
  FCols := ACols;
  FRows := ARows;
  FMaster := posix_openpt(O_RDWR or O_NOCTTY);
  if FMaster < 0 then
  begin
    FError := 'posix_openpt: ' + SysErrorMessage(fpgeterrno);
    Exit;
  end;
  if (grantpt(FMaster) <> 0) or (unlockpt(FMaster) <> 0) or
    (ptsname(FMaster) = nil) then
  begin
    FError := 'grantpt: ' + SysErrorMessage(fpgeterrno);
    FpClose(FMaster);
    FMaster := -1;
    Exit;
  end;
  { The master is Gittan's alone: a program it starts later must not
    keep it open, or the shell would never see its terminal close. }
  FpFcntl(FMaster, F_SETFD, CloseOnExec);
  SlaveName := StrPas(ptsname(FMaster));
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
      for i := 1 to GetEnvironmentVariableCount do
        Env.Add(GetEnvironmentString(i));
    ArgV := ToPChars(Args);
    EnvV := ToPChars(Env);
    FpSigEmptySet(Mask);
    Child := FpFork;
    if Child = 0 then
    begin
      { The child: system calls only, up to the exec. }
      FpSigProcMask(SIG_SETMASK, @Mask, nil);
      for i := 1 to 31 do
        if (i <> SIGKILL) and (i <> SIGSTOP) then
          FpSignal(i, signalhandler(SIG_DFL));
      FpSetsid;
      Slave := FpOpen(PChar(SlaveName), O_RDWR);
      if Slave < 0 then
        FpExit(127);
      FpIOCtl(Slave, TIOCSCTTY, nil);
      FpIOCtl(Slave, TIOCSWINSZ, @Size);
      FpDup2(Slave, 0);
      FpDup2(Slave, 1);
      FpDup2(Slave, 2);
      { Gittan's own files, its pipes and the other terminals' masters
        stay with Gittan. }
      for Fd := 3 to 1023 do
        FpClose(Fd);
      if Dir <> '' then
        FpChdir(PChar(Dir));
      FpExecve(ArgV[0], PPChar(@ArgV[0]), PPChar(@EnvV[0]));
      FpExit(127);
    end;
    if Child < 0 then
    begin
      FError := 'fork: ' + SysErrorMessage(fpgeterrno);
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
{$else}
begin
  FError := 'No terminal on this system yet.';
  FCols := ACols;
  FRows := ARows;
  Result := False;
end;
{$endif}

function TGittanPty.Read(var ABuffer; ACount: integer): integer;
begin
  Result := 0;
  {$ifdef GITTAN_PTY}
  if FMaster < 0 then
    Exit;
  repeat
    Result := FpRead(FMaster, ABuffer, ACount);
  until (Result >= 0) or (fpgeterrno <> ESysEINTR);
  { Linux says EIO once the last holder of the terminal closed it. }
  if Result < 0 then
    Result := 0;
  {$endif}
end;

function TGittanPty.WaitReadable(AMs: integer): boolean;
{$ifdef GITTAN_PTY}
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
{$else}
begin
  Result := True;
end;
{$endif}

function TGittanPty.Write(const AData: string): boolean;
{$ifdef GITTAN_PTY}
var
  Done, N: integer;
begin
  Result := FMaster >= 0;
  Done := 0;
  while Result and (Done < Length(AData)) do
  begin
    N := FpWrite(FMaster, AData[Done + 1], Length(AData) - Done);
    if N > 0 then
      Inc(Done, N)
    else if (N < 0) and (fpgeterrno = ESysEINTR) then
      Continue
    else
      Result := False;
  end;
end;
{$else}
begin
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
end;

{ TGittanPtyReader }

constructor TGittanPtyReader.Create(APty: TGittanPty);
begin
  FPty := APty;
  FLock := TCriticalSection.Create;
  inherited Create(False);
end;

destructor TGittanPtyReader.Destroy;
begin
  { Execute looks at Terminated at least every 100 ms. }
  Terminate;
  WaitFor;
  FLock.Free;
  inherited Destroy;
end;

procedure TGittanPtyReader.Execute;
var
  Buf: array[0..16383] of byte;
  N: integer;
  S: string;
begin
  repeat
    { Asks for Terminated now and then: closing the terminal does not end
      a read another thread waits in on Linux. }
    if not FPty.WaitReadable(100) then
    begin
      N := 1;
      Continue;
    end;
    N := FPty.Read(Buf, SizeOf(Buf));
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

function TGittanPtyReader.Take: string;
begin
  FLock.Enter;
  try
    Result := FBuffer;
    FBuffer := '';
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
