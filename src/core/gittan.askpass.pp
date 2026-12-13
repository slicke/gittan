unit gittan.askpass;

{** Questions git and ssh ask while they run, answered in Gittan's window.

  git asks for a user name and a password over HTTPS when no credential
  helper has them (GIT_ASKPASS), ssh for a key's passphrase, a password,
  or whether to trust a host it does not know yet (SSH_ASKPASS, with
  SSH_ASKPASS_REQUIRE=force since Gittan has no terminal). Both run the
  program those variables name with the question as its argument and
  read the answer from its output. That program is a small shell script
  TGittanAskpass writes into a folder of its own (readable by the user
  alone): it makes a FIFO named after its process id, puts the question
  in a file beside it (`<id>.ask`: the process id of the git or ssh that
  asks on the first line, the kind ssh gives in SSH_ASKPASS_PROMPT on the
  second) and waits on the FIFO. Gittan finds the file (Next), asks, and
  writes the answer into the FIFO (Answer) or gives the question up
  (Cancel), so the answer is never written to a file. An ssh notice with
  nothing to answer (kind "none", a security key waiting for a touch) is
  not asked, nor a question whose git or ssh has gone since (a fetch
  given up, its git ended but not the script it ran).

  Unix only (macOS, Linux, the BSDs, Haiku): Windows has no FIFO a
  shell script can wait on, and Git for Windows asks through its own
  credential manager. No LCL, so it is tested on its own. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  {** The folder and the script; see the unit's description. }
  TGittanAskpass = class
  private
    FDir, FScript: string;
    FEnvironment: TStringArray;
  public
    {** Makes the folder and the script; Ok says whether that worked. }
    constructor Create;
    {** Gives up every question still waiting and removes the folder. }
    destructor Destroy; override;
    {** Whether the script is in place, so Environment can be used. }
    function Ok: boolean;
    {** The variables that make git and ssh ask through the script:
      GIT_ASKPASS, SSH_ASKPASS and SSH_ASKPASS_REQUIRE=force. Empty when
      not Ok. }
    property Environment: TStringArray read FEnvironment;
    {** The script's path. }
    property Script: string read FScript;
    {** The question asked first of those not yet taken: AId names it for
      Answer and Cancel, APrompt is what git or ssh asks ("Password for
      'https://ann@example.com': ", "Enter passphrase for key
      '/Users/ann/.ssh/id_ed25519': "), AKind ssh's SSH_ASKPASS_PROMPT
      ('' from git, "confirm" for a yes that the exit status gives).
      False when none waits. Each question is given once; one whose git
      or ssh is gone is given up instead. }
    function Next(out AId, APrompt, AKind: string): boolean;
    {** Gives AText to the question AId as its answer. False when the
      question is gone (git or ssh no longer waits). }
    function Answer(const AId, AText: string): boolean;
    {** Gives the question AId up: the script ends with a failure, and git
      or ssh with it. }
    procedure Cancel(const AId: string);
    {** Gives up every question waiting, taken or not. }
    procedure CancelAll;
  end;

{** Whether APrompt asks for something that may be shown as it is typed
  (a user name, or yes and no), rather than a password or passphrase. }
function AskpassEchoes(const APrompt: string): boolean;

{** Whether APrompt is ssh's question whether to trust a host, answered
  with yes or no. }
function AskpassYesNo(const APrompt: string): boolean;

{** AError, what git said when it failed, as said when a question was
  cancelled: git's line about the script's answer left out, and "could
  not read Password for '<url>': terminal prompts disabled" (there was
  no terminal to fall back on) said as what it is. Otherwise AError. }
function AskpassError(const AError: string): string;

{** The variables of the TGittanAskpass made the app's (SetAskpass), for
  a fetch, pull, push or clone the user started (see
  RemoteEnvironmentIn); empty with none. Safe from any thread once set. }
function AskpassEnvironment: TStringArray;

{** Makes AAskpass the app's, nil for none. Set it in the main thread
  before any job runs, and to nil before freeing it. }
procedure SetAskpass(AAskpass: TGittanAskpass);

{** Gives up every question of the app's askpass (CancelAll), for a wait
  in the main thread on a job whose git may be asking: nobody can answer
  while it waits. Main thread only. }
procedure CancelAskpassQuestions;

implementation

uses
  {$IFDEF UNIX}BaseUnix,{$ENDIF} StrUtils;

var
  GAskpass: TGittanAskpass = nil;

function AskpassEchoes(const APrompt: string): boolean;
var
  S: string;
begin
  S := LowerCase(TrimLeft(APrompt));
  Result := AnsiStartsStr('username', S) or AskpassYesNo(APrompt);
end;

function AskpassYesNo(const APrompt: string): boolean;
begin
  Result := Pos('(yes/no', LowerCase(APrompt)) > 0;
end;

function AskpassError(const AError: string): string;
const
  NoAnswer = 'error: unable to read askpass response from ';
  CouldNot = 'fatal: could not read ';
  NoTerminal = ': terminal prompts disabled';
var
  Lines: TStringArray;
  Line, What: string;
  i: integer;
  Cancelled: boolean;
begin
  if Pos(NoAnswer, AError) = 0 then
    Exit(AError);
  Result := '';
  Cancelled := False;
  Lines := AError.Split([#10]);
  for i := 0 to High(Lines) do
  begin
    Line := TrimRight(Lines[i]);
    if Line = '' then
      Continue;
    if AnsiStartsStr(NoAnswer, Line) then
    begin
      Cancelled := True;
      Continue;
    end;
    if Cancelled and AnsiStartsStr(CouldNot, Line) and AnsiEndsStr(NoTerminal, Line) then
    begin
      What := Copy(Line, Length(CouldNot) + 1, Length(Line) - Length(CouldNot) - Length(NoTerminal));
      if What <> '' then
        What[1] := LowerCase(What[1]);
      Line := 'Cancelled: git asked for the ' + What + ' and got no answer.';
    end;
    if Result <> '' then
      Result := Result + #10;
    Result := Result + Line;
  end;
end;

function AskpassEnvironment: TStringArray;
begin
  if (GAskpass <> nil) and GAskpass.Ok then
    Result := GAskpass.Environment
  else
    Result := nil;
end;

procedure SetAskpass(AAskpass: TGittanAskpass);
begin
  GAskpass := AAskpass;
end;

{ AText in single quotes for sh, a quote in it closed, escaped and
  opened again. }
function ShellQuote(const AText: string): string;
begin
  Result := '''' + StringReplace(AText, '''', '''\''''', [rfReplaceAll]) + '''';
end;

{ Writes AData and a line break into the FIFO of the question AId. The
  script holds it open from before it puts the question out, so the
  FIFO of a question always has a reader; one without (a script that
  has made its FIFO but not yet opened it, or was killed) is tried
  ATries times 50 ms apart, never blocking. }
function WriteAnswer(const ADir, AId, AData: string; ATries: integer): boolean;
{$IFDEF UNIX}
var
  Fd: cint;
  i: integer;
  Done: TSsize;
  Data: string;
{$ENDIF}
begin
  Result := False;
  {$IFDEF UNIX}
  if (ADir = '') or (AId = '') or (Pos('/', AId) > 0) then
    Exit;
  Fd := -1;
  for i := 1 to ATries do
  begin
    Fd := FpOpen(ADir + '/' + AId + '.answer', O_WRONLY or O_NONBLOCK);
    if (Fd >= 0) or (FpGetErrno <> ESysENXIO) then
      Break;
    Sleep(50);
  end;
  if Fd < 0 then
    Exit;
  try
    Data := AData + #10;
    Done := FpWrite(Fd, Data[1], Length(Data));
    Result := Done = Length(Data);
  finally
    FpClose(Fd);
  end;
  {$ENDIF}
end;

{ Removes the folder ADir and the files in it. }
procedure RemoveFolder(const ADir: string);
var
  Info: TSearchRec;
begin
  if FindFirst(ADir + '/*', faAnyFile, Info) = 0 then
  begin
    repeat
      if (Info.Name <> '.') and (Info.Name <> '..') then
        DeleteFile(ADir + '/' + Info.Name);
    until FindNext(Info) <> 0;
    FindClose(Info);
  end;
  RemoveDir(ADir);
end;

{ Whether APath is a folder of the user's own, not a link to one: the
  temporary folder may be shared (/tmp), and another user's entry there,
  or a link to a folder of this user's, is never removed. }
function OwnFolder(const APath: string): boolean;
{$IFDEF UNIX}
var
  St: Stat;
{$ENDIF}
begin
  {$IFDEF UNIX}
  Result := (FpLstat(APath, St) = 0) and FpS_ISDIR(St.st_mode) and (St.st_uid = FpGetuid);
  {$ELSE}
  Result := False;
  {$ENDIF}
end;

{ The folders a Gittan left in ATemp when it was killed: their name holds
  its process id, and no process has it now. }
procedure RemoveStale(const ATemp: string);
{$IFDEF UNIX}
var
  Info: TSearchRec;
  Rest: string;
  Pid: integer;
{$ENDIF}
begin
  {$IFDEF UNIX}
  if FindFirst(ATemp + 'gittan-askpass-*', faDirectory, Info) <> 0 then
    Exit;
  repeat
    Rest := Copy(Info.Name, Length('gittan-askpass-') + 1, MaxInt);
    if (Pos('-', Rest) > 1) and TryStrToInt(Copy(Rest, 1, Pos('-', Rest) - 1), Pid) and
      (Pid <> FpGetpid) and (FpKill(Pid, 0) <> 0) and (FpGetErrno = ESysESRCH) and
      OwnFolder(ATemp + Info.Name) then
      RemoveFolder(ATemp + Info.Name);
  until FindNext(Info) <> 0;
  FindClose(Info);
  {$ENDIF}
end;

const
  { The script: the FIFO first, so it is there before the question is;
    the question written to a temporary name and moved, so Next never
    reads half of one. The answer comes with a 1 before it, a give-up
    as a 0 or nothing (Gittan gone). }
  ScriptText =
    '#!/bin/sh' + LineEnding +
    '# Written by Gittan, which removes it when it quits: git and ssh run it' + LineEnding +
    '# for a password, a passphrase or a yes, and Gittan asks in its window.' + LineEnding +
    'd=%s' + LineEnding +
    'k="$SSH_ASKPASS_PROMPT"' + LineEnding +
    '[ "$k" = none ] && exit 0' + LineEnding +
    'f="$d/$$.answer"' + LineEnding +
    'trap ''rm -f "$f" "$d/$$.ask" "$d/$$.tmp"'' EXIT' + LineEnding +
    'trap ''exit 1'' HUP INT TERM' + LineEnding +
    'mkfifo -m 600 "$f" || exit 1' + LineEnding +
    '# Open for reading and writing, which does not wait for Gittan: from' + LineEnding +
    '# here an answer written into the FIFO is kept until it is read.' + LineEnding +
    'exec 3<>"$f" || exit 1' + LineEnding +
    '[ -e "$d/closed" ] && exit 1' + LineEnding +
    'printf ''%%s\n%%s\n%%s'' "$PPID" "$k" "$1" > "$d/$$.tmp" && mv "$d/$$.tmp" "$d/$$.ask" || exit 1' + LineEnding +
    'IFS= read -r r <&3 || exit 1' + LineEnding +
    'case "$r" in' + LineEnding +
    '  1*) printf ''%%s\n'' "${r#1}" ;;' + LineEnding +
    '  *) exit 1 ;;' + LineEnding +
    'esac' + LineEnding;

constructor TGittanAskpass.Create;
{$IFDEF UNIX}
var
  Base: string;
  i: integer;
  Lines: TStringList;
{$ENDIF}
begin
  inherited Create;
  FEnvironment := nil;
  FDir := '';
  FScript := '';
  {$IFDEF UNIX}
  RemoveStale(IncludeTrailingPathDelimiter(GetTempDir(False)));
  Base := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'gittan-askpass-' +
    IntToStr(FpGetpid) + '-';
  Randomize;
  for i := 1 to 20 do
  begin
    FDir := Base + IntToHex(Random($7FFFFFFF), 8);
    { Readable by the user alone; fails when the name is taken. }
    if FpMkdir(FDir, &700) = 0 then
      Break;
    FDir := '';
  end;
  if FDir = '' then
    Exit;
  FScript := FDir + '/askpass.sh';
  Lines := TStringList.Create;
  try
    Lines.Text := Format(ScriptText, [ShellQuote(FDir)]);
    try
      Lines.SaveToFile(FScript);
    except
      FScript := '';
    end;
  finally
    Lines.Free;
  end;
  if (FScript = '') or (FpChmod(FScript, &700) <> 0) then
  begin
    FScript := '';
    Exit;
  end;
  FEnvironment := ['GIT_ASKPASS=' + FScript, 'SSH_ASKPASS=' + FScript,
    'SSH_ASKPASS_REQUIRE=force'];
  {$ENDIF}
end;

destructor TGittanAskpass.Destroy;
begin
  if GAskpass = Self then
    GAskpass := nil;
  {$IFDEF UNIX}
  if FDir <> '' then
  begin
    { First the word for the scripts that have not put their question
      out yet; one that has holds its FIFO open, so CancelAll reaches
      it. }
    FileClose(FileCreate(FDir + '/closed'));
    CancelAll;
    RemoveFolder(FDir);
  end;
  {$ENDIF}
  inherited Destroy;
end;

procedure TGittanAskpass.CancelAll;
{$IFDEF UNIX}
var
  Info: TSearchRec;
{$ENDIF}
begin
  {$IFDEF UNIX}
  if (FDir = '') or (FindFirst(FDir + '/*.answer', faAnyFile, Info) <> 0) then
    Exit;
  repeat
    { Once: a FIFO left by a script that was killed has no reader. }
    WriteAnswer(FDir, ChangeFileExt(Info.Name, ''), '0', 1);
    DeleteFile(FDir + '/' + ChangeFileExt(Info.Name, '.ask'));
  until FindNext(Info) <> 0;
  FindClose(Info);
  {$ENDIF}
end;

function TGittanAskpass.Ok: boolean;
begin
  Result := FScript <> '';
end;

{ Whether the process APid still runs; True when that cannot be told (no
  number, or another user's process). Best effort: kill(pid, 0) still
  finds a process that ended until its parent waits for it, and POSIX
  has no portable way to tell that state without waiting for it. The
  parents that end an asker wait for it at once (TProcess.Terminate in
  RunTool, the shell in the terminal, init for an orphaned ssh), so a
  question is taken for a live one only in that moment, and at worst
  asks once for nothing. }
function Alive(APid: integer): boolean;
begin
  {$IFDEF UNIX}
  Result := (APid <= 0) or (FpKill(APid, 0) = 0) or (FpGetErrno <> ESysESRCH);
  {$ELSE}
  Result := True;
  {$ENDIF}
end;

function TGittanAskpass.Next(out AId, APrompt, AKind: string): boolean;
var
  Info: TSearchRec;
  Text: TStringList;
  Path, Id: string;
  Asker: integer;
begin
  AId := '';
  APrompt := '';
  AKind := '';
  Result := False;
  if FDir = '' then
    Exit;
  if FindFirst(FDir + '/*.ask', faAnyFile, Info) <> 0 then
    Exit;
  Text := TStringList.Create;
  try
    repeat
      Path := FDir + '/' + Info.Name;
      Id := ChangeFileExt(Info.Name, '');
      try
        Text.LoadFromFile(Path);
      except
        { Given up, and the next one tried, so it does not stand before
          every later question. }
        DeleteFile(Path);
        WriteAnswer(FDir, Id, '0', 1);
        Continue;
      end;
      { Taken: the script waits on its FIFO from here. }
      DeleteFile(Path);
      if Text.Count > 0 then
      begin
        Asker := StrToIntDef(Text[0], 0);
        Text.Delete(0);
        if not Alive(Asker) then
        begin
          WriteAnswer(FDir, Id, '0', 1);
          Continue;
        end;
      end;
      AId := Id;
      if Text.Count > 0 then
      begin
        AKind := Text[0];
        Text.Delete(0);
      end;
      APrompt := TrimRight(Text.Text);
      Result := True;
    until Result or (FindNext(Info) <> 0);
  finally
    FindClose(Info);
    Text.Free;
  end;
end;

function TGittanAskpass.Answer(const AId, AText: string): boolean;
begin
  { One line: a line break would end the answer there anyway. }
  Result := WriteAnswer(FDir, AId, '1' + StringReplace(StringReplace(AText, #13, '',
    [rfReplaceAll]), #10, '', [rfReplaceAll]), 40);
end;

procedure CancelAskpassQuestions;
begin
  if GAskpass <> nil then
    GAskpass.CancelAll;
end;

procedure TGittanAskpass.Cancel(const AId: string);
begin
  WriteAnswer(FDir, AId, '0', 40);
end;

end.
