unit gittan.cmdlog;

{** The log of the commands Gittan runs: every git, gh and other tool
  that gittan.git's RunTool starts, with when, where, for how long, how
  it ended and the start of what it wrote, for the Git Log panel under
  the editor.

  CmdLog is one for the program and safe to call from any thread, as
  the tools run on many. It keeps the last MaxEntries commands; each
  has a number that only goes up (Seq), so a reader asks for what came
  since the last one it has (Since) and learns from First what the log
  dropped meanwhile. A password in an address (https://me:secret@host)
  is starred before the command is kept; the environment and what was
  written to the tool are never kept. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

const
  {** How much of what a command wrote is kept, of each stream. }
  CmdLogOutput = 4096;

type
  TGittanCmdEntry = record
    Seq: QWord;
    {** When it ended, local time. }
    Time: TDateTime;
    {** The tool's name without its folder (git, gh), and its path. }
    Tool, Exe: string;
    Dir: string;
    Args: array of string;
    {** How long it ran. }
    Ms: integer;
    {** False when it could not be started or was refused. }
    Started: boolean;
    {** Its exit code, -1 when it was ended or never ran. }
    Status: integer;
    {** The start of its standard output and of its standard error, and
      how many bytes each wrote in all. }
    Output, Error: string;
    OutputSize, ErrorSize: SizeInt;
  end;

  TGittanCmdEntries = array of TGittanCmdEntry;

  { TGittanCmdLog }

  TGittanCmdLog = class
  private
    FLock: TRTLCriticalSection;
    FItems: array of TGittanCmdEntry;
    FStart, FCount: integer;
    FSeq: QWord;
  public
    constructor Create(AMaxEntries: integer = 1000);
    destructor Destroy; override;
    {** Adds a command that ended now. }
    procedure Add(const AExe, ADir: string; const AArgs: array of string; AMs: integer;
      AStarted: boolean; AStatus: integer; const AOutput, AError: string);
    {** The commands with a number over ASeq, the oldest first. }
    function Since(ASeq: QWord): TGittanCmdEntries;
    procedure Clear;
    {** The number of the newest command, 0 before the first. }
    function Last: QWord;
    {** The number of the oldest command kept, Last + 1 when empty. }
    function First: QWord;
  end;

{** The log of this program. }
function CmdLog: TGittanCmdLog;

{** The command as a line for a POSIX shell: the tool and its arguments,
  quoted where a shell would read them otherwise. For git, without the
  `-c name=value` settings Gittan puts first on every call unless
  AFull. }
function CmdLogLine(const AEntry: TGittanCmdEntry; AFull: boolean = False): string;

{** AArg as a POSIX shell reads it as one word. }
function ShellWord(const AArg: string): string;

{** AText with the password of an address in it (scheme://name:password@)
  starred. }
function HideUrlPassword(const AText: string): string;

{** "12 ms", "1.4 s", "2 min 5 s". }
function CmdLogDuration(AMs: integer): string;

implementation

var
  GLog: TGittanCmdLog;

function CmdLog: TGittanCmdLog;
begin
  Result := GLog;
end;

function ShellWord(const AArg: string): string;
const
  Plain = ['A'..'Z', 'a'..'z', '0'..'9', '_', '-', '.', '/', ':', '=', '@', '%', '+', ',',
    '^', #128..#255];
var
  i: integer;
begin
  if AArg = '' then
    Exit('''''');
  for i := 1 to Length(AArg) do
    if not (AArg[i] in Plain) then
      Exit('''' + StringReplace(AArg, '''', '''\''''', [rfReplaceAll]) + '''');
  Result := AArg;
end;

function HideUrlPassword(const AText: string): string;
var
  From, P, Colon, i: integer;
begin
  Result := AText;
  From := 1;
  repeat
    P := Pos('://', Result, From);
    if P = 0 then
      Break;
    From := P + 3;
    { name:password@ before the first slash of what follows. }
    Colon := 0;
    for i := From to Length(Result) do
      case Result[i] of
        ':':
          if Colon = 0 then
            Colon := i;
        '@':
          begin
            if Colon > 0 then
            begin
              Result := Copy(Result, 1, Colon) + '***' + Copy(Result, i, MaxInt);
              From := Colon + 4;
            end;
            Break;
          end;
        '/', ' ', #9, #10, #13, '?', '#':
          Break;
      end;
  until False;
end;

function CmdLogLine(const AEntry: TGittanCmdEntry; AFull: boolean): string;
var
  i: integer;
begin
  Result := ShellWord(AEntry.Tool);
  i := 0;
  if not AFull and (AEntry.Tool = 'git') then
    while (i + 1 <= High(AEntry.Args)) and (AEntry.Args[i] = '-c') do
      Inc(i, 2);
  while i <= High(AEntry.Args) do
  begin
    Result := Result + ' ' + ShellWord(AEntry.Args[i]);
    Inc(i);
  end;
end;

function CmdLogDuration(AMs: integer): string;
begin
  if AMs < 1000 then
    Result := Format('%d ms', [AMs])
  else if AMs < 60000 then
    Result := Format('%d.%d s', [AMs div 1000, (AMs mod 1000) div 100])
  else
    Result := Format('%d min %d s', [AMs div 60000, (AMs mod 60000) div 1000]);
end;

{ TGittanCmdLog }

constructor TGittanCmdLog.Create(AMaxEntries: integer);
begin
  inherited Create;
  InitCriticalSection(FLock);
  if AMaxEntries < 1 then
    AMaxEntries := 1;
  SetLength(FItems, AMaxEntries);
end;

destructor TGittanCmdLog.Destroy;
begin
  DoneCriticalSection(FLock);
  inherited Destroy;
end;

procedure TGittanCmdLog.Add(const AExe, ADir: string; const AArgs: array of string;
  AMs: integer; AStarted: boolean; AStatus: integer; const AOutput, AError: string);
var
  E: TGittanCmdEntry;
  i: integer;
begin
  E := Default(TGittanCmdEntry);
  E.Time := Now;
  E.Exe := AExe;
  E.Tool := ChangeFileExt(ExtractFileName(AExe), '');
  if E.Tool = '' then
    E.Tool := AExe;
  E.Dir := ADir;
  SetLength(E.Args, Length(AArgs));
  for i := 0 to High(AArgs) do
    E.Args[i] := HideUrlPassword(AArgs[i]);
  E.Ms := AMs;
  E.Started := AStarted;
  E.Status := AStatus;
  E.Output := HideUrlPassword(Copy(AOutput, 1, CmdLogOutput));
  E.Error := HideUrlPassword(Copy(AError, 1, CmdLogOutput));
  E.OutputSize := Length(AOutput);
  E.ErrorSize := Length(AError);
  EnterCriticalSection(FLock);
  try
    Inc(FSeq);
    E.Seq := FSeq;
    if FCount < Length(FItems) then
    begin
      FItems[(FStart + FCount) mod Length(FItems)] := E;
      Inc(FCount);
    end
    else
    begin
      FItems[FStart] := E;
      FStart := (FStart + 1) mod Length(FItems);
    end;
  finally
    LeaveCriticalSection(FLock);
  end;
end;

function TGittanCmdLog.Since(ASeq: QWord): TGittanCmdEntries;
var
  i, Skip: integer;
  Oldest: QWord;
begin
  Result := nil;
  EnterCriticalSection(FLock);
  try
    if (FCount = 0) or (ASeq >= FSeq) then
      Exit;
    Oldest := FSeq - QWord(FCount) + 1;
    Skip := 0;
    if ASeq >= Oldest then
      Skip := integer(ASeq - Oldest + 1);
    SetLength(Result, FCount - Skip);
    for i := Skip to FCount - 1 do
      Result[i - Skip] := FItems[(FStart + i) mod Length(FItems)];
  finally
    LeaveCriticalSection(FLock);
  end;
end;

procedure TGittanCmdLog.Clear;
var
  i: integer;
begin
  EnterCriticalSection(FLock);
  try
    for i := 0 to High(FItems) do
      FItems[i] := Default(TGittanCmdEntry);
    FStart := 0;
    FCount := 0;
  finally
    LeaveCriticalSection(FLock);
  end;
end;

function TGittanCmdLog.Last: QWord;
begin
  EnterCriticalSection(FLock);
  Result := FSeq;
  LeaveCriticalSection(FLock);
end;

function TGittanCmdLog.First: QWord;
begin
  EnterCriticalSection(FLock);
  Result := FSeq - QWord(FCount) + 1;
  LeaveCriticalSection(FLock);
end;

initialization
  GLog := TGittanCmdLog.Create;

finalization
  FreeAndNil(GLog);
end.
