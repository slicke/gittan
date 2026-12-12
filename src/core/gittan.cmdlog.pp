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
  is starred before the command is kept, a token that is the name there
  and what follows "Authorization:" as well; the environment and what was
  written to the tool are never kept, and neither is what a tool wrote
  while its caller holds CmdLogSecret (a token, the environment) or of a
  command that prints a secret (IsSecretCommand), whoever ran it, an
  extension too. }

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
    FSeq, FCleared: QWord;
    FGitExe, FGitRunExe: string;
  public
    constructor Create(AMaxEntries: integer = 1000);
    destructor Destroy; override;
    {** Adds a command that ended now. }
    procedure Add(const AExe, ADir: string; const AArgs: array of string; AMs: integer;
      AStarted: boolean; AStatus: integer; const AOutput, AError: string);
    {** The same for a command that was git when it started (IsGitExe
      asked then, AGit): the git may be set to another path while the
      command runs, and its credential command must still keep no
      output. One that is git by the paths when it ends counts too. }
    procedure Add(const AExe, ADir: string; const AArgs: array of string; AGit: boolean;
      AMs: integer; AStarted: boolean; AStatus: integer; const AOutput, AError: string);
    {** The commands with a number over ASeq, the oldest first. }
    function Since(ASeq: QWord): TGittanCmdEntries;
    {** The same, with the number the log was last emptied at (0 when
      never) read under the same lock: a reader that sees another one
      than it had drops the rows it keeps. }
    function Since(ASeq: QWord; out ACleared: QWord): TGittanCmdEntries;
    {** Empties the log; the number of the newest command it held, which
      a reader goes on from (a command added right after is over it). }
    function Clear: QWord;
    {** The number of the newest command, 0 before the first. }
    function Last: QWord;
    {** The number of the oldest command kept, Last + 1 when empty. }
    function First: QWord;
    {** Tells the log the paths git runs by (SetCmdLogGitExes). }
    procedure SetGitExes(const AExe, ARunExe: string);
    {** Whether AExe is one of the paths git runs by, whatever its file
      is called. }
    function IsGitExe(const AExe: string): boolean;
  end;

{** The log of this program. }
function CmdLog: TGittanCmdLog;

{** Tells the log the path git runs by (GitExe in gittan.git) and the
  one it is started by (GitRunExe), so that a git whose file has another
  name (/opt/x/mygit) counts as git: its secret commands keep no output
  and its line drops the settings every call has. gittan.git calls it
  whenever the path is set. }
procedure SetCmdLogGitExes(const AExe, ARunExe: string);

{** The command as a line for a POSIX shell: the tool and its arguments,
  quoted where a shell would read them otherwise. For git, without the
  `-c name=value` settings Gittan puts first on every call unless
  AFull, which also gives the tool with its path (Exe), so the line
  runs the program that ran. }
function CmdLogLine(const AEntry: TGittanCmdEntry; AFull: boolean = False): string;

{** AArg as a POSIX shell reads it as one word. }
function ShellWord(const AArg: string): string;

{** AText with the password of an address in it (scheme://name:password@)
  starred, and a user part with no password that looks like a token
  (scheme://ghp_...@, a known prefix or 32 characters or more). With ACut the text is the start of a longer one: an address
  it ends in the middle of has what follows its colon starred too, as
  the @ that would tell a password from a port was cut off. }
function HideUrlPassword(const AText: string; ACut: boolean = False): string;

{** AText with what follows "Authorization:" on its line starred, in any
  case: the header git sends from http.extraheader, as a `-c` argument
  or as what `git config` wrote. }
function HideAuthHeader(const AText: string): string;

{** While held on the calling thread (AHold True until the matching
  False; they nest), a command is logged without what it wrote, its
  sizes only: for a tool whose output is a secret, such as gh auth token
  or env. }
procedure CmdLogSecret(AHold: boolean);

{** Whether the command prints a secret, so the log keeps only the sizes
  of what it wrote, as under CmdLogSecret: a forge tool's token (gh auth
  token, glab auth token, auth status --show-token, gcloud auth
  print-access-token), git credential and a credential helper, the
  macOS keychain's password (security find-generic-password or
  find-internet-password with -w or -g, dump-keychain -d) and the environment (env,
  printenv). git is a file named git or a path SetCmdLogGitExes gave. }
function IsSecretCommand(const AExe: string; const AArgs: array of string): boolean;

{** "12 ms", "1.4 s", "2 min 5 s". }
function CmdLogDuration(AMs: integer): string;

implementation

var
  GLog: TGittanCmdLog;

threadvar
  GSecret: integer;

procedure CmdLogSecret(AHold: boolean);
begin
  if AHold then
    Inc(GSecret)
  else if GSecret > 0 then
    Dec(GSecret);
end;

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

{ The %XX escapes of an address's user part decoded, as git and curl
  read it; one that is not two hex digits stays as it is. }
function PercentDecoded(const AText: string): string;
var
  i, n, V: integer;
begin
  SetLength(Result, Length(AText));
  i := 1;
  n := 0;
  while i <= Length(AText) do
  begin
    Inc(n);
    if (AText[i] = '%') and (i + 2 <= Length(AText)) and
      (AText[i + 1] in ['0'..'9', 'A'..'F', 'a'..'f']) and
      (AText[i + 2] in ['0'..'9', 'A'..'F', 'a'..'f']) then
    begin
      V := StrToInt('$' + Copy(AText, i + 1, 2));
      Result[n] := Chr(V);
      Inc(i, 3);
    end
    else
    begin
      Result[n] := AText[i];
      Inc(i);
    end;
  end;
  SetLength(Result, n);
end;

{ A user part with no password that is a token: what GitHub, GitLab and
  the like issue start with a prefix of their own; a name that long is
  taken for one too. It is read decoded (%67lpat- is glpat-), and the
  callers star the span as it is written. }
function LooksLikeToken(const AUser: string): boolean;
const
  Prefixes: array[0..9] of string = ('ghp_', 'gho_', 'ghu_', 'ghs_', 'ghr_',
    'github_pat_', 'glpat-', 'gldt-', 'glptt-', 'glrt-');
var
  User: string;
  i: integer;
begin
  User := PercentDecoded(AUser);
  for i := Low(Prefixes) to High(Prefixes) do
    if Copy(User, 1, Length(Prefixes[i])) = Prefixes[i] then
      Exit(True);
  Result := Length(User) >= 32;
end;

function HideUrlPassword(const AText: string; ACut: boolean): string;
var
  From, P, Colon, i: integer;
  Ended: boolean;
begin
  Result := AText;
  From := 1;
  repeat
    P := Pos('://', Result, From);
    if P = 0 then
      Break;
    From := P + 3;
    { name:password@ before the first slash of what follows, or a token
      alone as token@. }
    Colon := 0;
    Ended := False;
    for i := From to Length(Result) do
    begin
      case Result[i] of
        ':':
          if Colon = 0 then
            Colon := i;
        '@':
          begin
            if Colon > 0 then
            begin
              { A token may be the name with a filler as the password
                (ghp_...:x-oauth-basic@): the name goes too then. }
              if LooksLikeToken(Copy(Result, From, Colon - From)) then
              begin
                Result := Copy(Result, 1, From - 1) + '***:***' + Copy(Result, i, MaxInt);
                From := From + 7;
              end
              else
              begin
                Result := Copy(Result, 1, Colon) + '***' + Copy(Result, i, MaxInt);
                From := Colon + 4;
              end;
            end
            else if LooksLikeToken(Copy(Result, From, i - From)) then
            begin
              Result := Copy(Result, 1, From - 1) + '***' + Copy(Result, i, MaxInt);
              From := From + 3;
            end;
            Ended := True;
          end;
        '/', ' ', #9, #10, #13, '?', '#':
          Ended := True;
      end;
      if Ended then
        Break;
    end;
    { The text was cut inside this address: what is after the colon may
      be the start of a password, and a token's prefix the start of one. }
    if ACut and not Ended then
      if Colon > 0 then
      begin
        if LooksLikeToken(Copy(Result, From, Colon - From)) then
          Result := Copy(Result, 1, From - 1) + '***:***'
        else
          Result := Copy(Result, 1, Colon) + '***';
        Break;
      end
      else if LooksLikeToken(Copy(Result, From, MaxInt)) then
      begin
        Result := Copy(Result, 1, From - 1) + '***';
        Break;
      end;
  until False;
end;

function HideAuthHeader(const AText: string): string;
const
  Name = 'authorization:';
var
  Lower: string;
  P, Stop: integer;
begin
  Result := AText;
  Lower := LowerCase(Result);
  P := Pos(Name, Lower);
  while P > 0 do
  begin
    Inc(P, Length(Name));
    Stop := P;
    while (Stop <= Length(Result)) and not (Result[Stop] in [#10, #13]) do
      Inc(Stop);
    Result := Copy(Result, 1, P - 1) + ' ***' + Copy(Result, Stop, MaxInt);
    { As long as Result again, for the next one's place. }
    Lower := Copy(Lower, 1, P - 1) + ' ***' + Copy(Lower, Stop, MaxInt);
    P := Pos(Name, Lower, P);
  end;
end;

{ A setting RunGitEnv in gittan.git puts first on every call of git,
  which says nothing of the command; one a command brings itself
  (tag.gpgSign=false) says why it did what it did. }
function EveryCallSetting(const ASetting: string): boolean;
begin
  Result := (ASetting = 'core.quotepath=false') or
    (ASetting = 'diff.suppressBlankEmpty=false') or (ASetting = 'log.showSignature=false');
end;

function CmdLogLine(const AEntry: TGittanCmdEntry; AFull: boolean): string;
var
  i: integer;
begin
  if AFull and (AEntry.Exe <> '') then
    Result := ShellWord(AEntry.Exe)
  else
    Result := ShellWord(AEntry.Tool);
  i := 0;
  if not AFull and (AEntry.Tool = 'git') then
    while (i + 1 <= High(AEntry.Args)) and (AEntry.Args[i] = '-c') and
      EveryCallSetting(AEntry.Args[i + 1]) do
      Inc(i, 2);
  while i <= High(AEntry.Args) do
  begin
    Result := Result + ' ' + ShellWord(AEntry.Args[i]);
    Inc(i);
  end;
end;

procedure SetCmdLogGitExes(const AExe, ARunExe: string);
begin
  if GLog <> nil then
    GLog.SetGitExes(AExe, ARunExe);
end;

function IsSecretCommand(const AExe: string; const AArgs: array of string): boolean;
var
  Tool, Arg, Cmd: string;
  i: integer;
  Auth: boolean;
begin
  if (GLog <> nil) and GLog.IsGitExe(AExe) then
    Tool := 'git'
  else
    Tool := LowerCase(ChangeFileExt(ExtractFileName(AExe), ''));
  if (Tool = 'env') or (Tool = 'printenv') or (Copy(Tool, 1, 15) = 'git-credential-') then
    Exit(True);
  if Tool = 'git' then
  begin
    { The command is the first word that is no option; -c, -C and the
      like take the word after them. }
    i := 0;
    while i <= High(AArgs) do
    begin
      Arg := AArgs[i];
      if (Arg = '-c') or (Arg = '-C') or (Arg = '--git-dir') or (Arg = '--work-tree') or
        (Arg = '--namespace') or (Arg = '--config-env') or (Arg = '--attr-source') or
        (Arg = '--shallow-file') or (Arg = '--super-prefix') then
        Inc(i, 2)
      else if Copy(Arg, 1, 1) = '-' then
        Inc(i)
      else
        Exit((Arg = 'credential') or (Copy(Arg, 1, 11) = 'credential-'));
    end;
    Exit(False);
  end;
  if Tool = 'security' then
  begin
    { find-generic-password and find-internet-password print the
      password with -w (to stdout) and with -g (to stderr), and
      dump-keychain prints every one with -d; the options may come in one
      word (-gs, -wa). A -w elsewhere (add-generic-password -w SECRET)
      counts too, as it always has. }
    Cmd := '';
    for i := 0 to High(AArgs) do
    begin
      Arg := AArgs[i];
      if Arg = '-w' then
        Exit(True);
      if (Arg = 'find-generic-password') or (Arg = 'find-internet-password') or
        (Arg = 'dump-keychain') then
        Cmd := Arg
      else if (Cmd <> '') and (Copy(Arg, 1, 1) = '-') and (Copy(Arg, 1, 2) <> '--') then
        if Cmd = 'dump-keychain' then
        begin
          if Pos('d', Arg) > 0 then
            Exit(True);
        end
        else if (Pos('g', Arg) > 0) or (Pos('w', Arg) > 0) then
          Exit(True);
    end;
    Exit(False);
  end;
  { gh, glab, gcloud and the like: auth, and after it what prints the
    token. }
  Auth := False;
  for i := 0 to High(AArgs) do
  begin
    Arg := AArgs[i];
    if Arg = 'auth' then
      Auth := True
    else if Auth and ((Arg = 'token') or (Arg = '--show-token') or (Arg = '-t') or
      (Copy(Arg, 1, 6) = 'print-')) then
      Exit(True);
  end;
  Result := False;
end;

{ What each word of env's arguments is: options come first (with the
  word an option such as -u NAME, -C DIR or -S STRING takes after it,
  which is not the command), then the NAME=value settings, then the
  command and its own arguments. -S's string, given after it
  (ewSplit) or in the same word (ewSplitOption: -S'A=b cmd',
  --split-string=...), has settings env makes as it makes its own. One
  pass over the words: a long list of settings costs no more than its
  length. }
type
  TEnvWord = (ewOther, ewSetting, ewSplit, ewSplitOption);
  TEnvWords = array of TEnvWord;

function EnvWords(const AArgs: array of string): TEnvWords;
const
  { The short options of GNU and BSD env that take a word, and the long
    ones. }
  ShortOperand = ['u', 'C', 'S', 'P', 'L', 'a'];
var
  Arg: string;
  i, j: integer;
  Options, Operand, Split: boolean;
begin
  Result := nil;
  SetLength(Result, Length(AArgs));
  for i := 0 to High(Result) do
    Result[i] := ewOther;
  Options := True;
  Operand := False;
  Split := False;
  for i := 0 to High(AArgs) do
  begin
    Arg := AArgs[i];
    if Operand then
    begin
      if Split then
        Result[i] := ewSplit;
      Operand := False;
      Continue;
    end;
    if Options and (Arg = '--') then
      Options := False
    else if Options and (Copy(Arg, 1, 2) = '--') then
    begin
      if Copy(Arg, 1, 15) = '--split-string=' then
        Result[i] := ewSplitOption
      else
      begin
        Operand := (Pos('=', Arg) = 0) and ((Arg = '--unset') or
          (Arg = '--chdir') or (Arg = '--split-string') or (Arg = '--argv0'));
        Split := Arg = '--split-string';
      end;
    end
    else if Options and (Length(Arg) > 1) and (Arg[1] = '-') then
    begin
      { -iu NAME takes the next word, -uNAME has it in itself. }
      for j := 2 to Length(Arg) do
        if Arg[j] in ShortOperand then
        begin
          Operand := j = Length(Arg);
          Split := Arg[j] = 'S';
          if Split and not Operand then
            Result[i] := ewSplitOption;
          Break;
        end;
    end
    else if Pos('=', Arg) > 1 then
    begin
      Options := False;
      Result[i] := ewSetting;
    end
    else if not (Options and (Arg = '-')) then
      { The command: what follows is its own. }
      Exit;
  end;
end;

{ The word of AArgs at AIndex as the log keeps it: an address's password
  and an Authorization header starred, and a secret given as an argument:
  the value of --password=, --token= and of the word after a lone
  --password or --token, and for security the word after -w
  (add-generic-password -w SECRET; a -w with no word after it asks for
  the password to be printed and stays). AEnv is what the word is to
  env, ewOther for any other tool. }
function LoggedArg(const ATool: string; const AArgs: array of string;
  AIndex: integer; AEnv: TEnvWord): string;
var
  Prev: string;
begin
  Result := AArgs[AIndex];
  { env's NAME=value settings, before the command it runs, and -S's
    string, which may set variables of its own: kept only without an
    =, the option of a word that holds it too. A separate string is
    starred whole, whatever it starts with. }
  case AEnv of
    ewSetting:
      Exit(Copy(Result, 1, Pos('=', Result)) + '***');
    ewSplit:
      if Pos('=', Result) > 0 then
        Exit('***');
    ewSplitOption:
      if Pos('=', Result) > 0 then
        if Copy(Result, 1, 2) = '--' then
          Exit('--split-string=***')
        else
          { The letters before -S's take no word, so the first S is it. }
          Exit(Copy(Result, 1, Pos('S', Result)) + '***');
  end;
  if AIndex > 0 then
  begin
    Prev := AArgs[AIndex - 1];
    if ((Prev = '--password') or (Prev = '--token') or
      ((ATool = 'security') and (Prev = '-w'))) and (Copy(Result, 1, 1) <> '-') then
      Exit('***');
  end;
  if Copy(Result, 1, 11) = '--password=' then
    Exit('--password=***');
  if Copy(Result, 1, 8) = '--token=' then
    Exit('--token=***');
  Result := HideAuthHeader(HideUrlPassword(Result));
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

{ The start of what a command wrote, as the log keeps it. The secrets
  are starred in a little more than is kept and the cut made after: an
  address whose token the cut would part is told for one by the whole
  token (a token without its last character does not look like one),
  and what the cut leaves of it is stars. }
function KeptOutput(const AText: string): string;
const
  Ahead = 1024;
begin
  Result := Copy(HideAuthHeader(HideUrlPassword(Copy(AText, 1, CmdLogOutput + Ahead),
    Length(AText) > CmdLogOutput + Ahead)), 1, CmdLogOutput);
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
begin
  Add(AExe, ADir, AArgs, False, AMs, AStarted, AStatus, AOutput, AError);
end;

procedure TGittanCmdLog.Add(const AExe, ADir: string; const AArgs: array of string;
  AGit: boolean; AMs: integer; AStarted: boolean; AStatus: integer;
  const AOutput, AError: string);
var
  E: TGittanCmdEntry;
  i: integer;
  IsGit, Secret: boolean;
  Env: TEnvWords;
begin
  E := Default(TGittanCmdEntry);
  E.Time := Now;
  E.Exe := AExe;
  IsGit := AGit or IsGitExe(AExe);
  if IsGit then
    E.Tool := 'git'
  else
    E.Tool := ChangeFileExt(ExtractFileName(AExe), '');
  if E.Tool = '' then
    E.Tool := AExe;
  E.Dir := ADir;
  { A copy: the caller runs its own AArgs as they are. }
  SetLength(E.Args, Length(AArgs));
  Env := nil;
  if LowerCase(E.Tool) = 'env' then
    Env := EnvWords(AArgs);
  for i := 0 to High(AArgs) do
    if Env <> nil then
      E.Args[i] := LoggedArg(LowerCase(E.Tool), AArgs, i, Env[i])
    else
      E.Args[i] := LoggedArg(LowerCase(E.Tool), AArgs, i, ewOther);
  E.Ms := AMs;
  E.Started := AStarted;
  E.Status := AStatus;
  { The git this log was told of by its name, whatever its file is
    called. }
  if IsGit then
    Secret := IsSecretCommand('git', AArgs)
  else
    Secret := IsSecretCommand(AExe, AArgs);
  if (GSecret = 0) and not Secret then
  begin
    E.Output := KeptOutput(AOutput);
    E.Error := KeptOutput(AError);
  end;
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
  Cleared: QWord;
begin
  Result := Since(ASeq, Cleared);
end;

function TGittanCmdLog.Since(ASeq: QWord; out ACleared: QWord): TGittanCmdEntries;
var
  i, Skip: integer;
  Oldest: QWord;
begin
  Result := nil;
  EnterCriticalSection(FLock);
  try
    ACleared := FCleared;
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

function TGittanCmdLog.Clear: QWord;
var
  i: integer;
begin
  EnterCriticalSection(FLock);
  try
    for i := 0 to High(FItems) do
      FItems[i] := Default(TGittanCmdEntry);
    FStart := 0;
    FCount := 0;
    FCleared := FSeq;
    Result := FSeq;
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

procedure TGittanCmdLog.SetGitExes(const AExe, ARunExe: string);
begin
  EnterCriticalSection(FLock);
  try
    FGitExe := AExe;
    FGitRunExe := ARunExe;
  finally
    LeaveCriticalSection(FLock);
  end;
end;

function TGittanCmdLog.IsGitExe(const AExe: string): boolean;
var
  Exe, RunExe: string;
begin
  if AExe = '' then
    Exit(False);
  EnterCriticalSection(FLock);
  try
    { Read under the lock: another thread may set new paths. }
    Exe := FGitExe;
    RunExe := FGitRunExe;
  finally
    LeaveCriticalSection(FLock);
  end;
  Result := ((Exe <> '') and SameFileName(AExe, Exe)) or
    ((RunExe <> '') and SameFileName(AExe, RunExe));
end;

initialization
  GLog := TGittanCmdLog.Create;

finalization
  FreeAndNil(GLog);
end.
