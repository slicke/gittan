unit gittan.checklogs;

{** The failing checks of a pull request with what they wrote, as the
  Checks view under the editor shows them (gittan.checksview): what one
  is (TGittanCheckLog), a runner's log made fit to read (CleanCheckLog)
  and the repository's file a name in it stands for (CheckLogPath).

  A log comes as the forge's runner wrote it: each line may start with
  the job's and the step's name and has the time, the runner's own
  commands stand as ##[error] and the like, and what a program colored
  has its escape sequences, which gh writes with the escape as "^[".
  Nothing here needs the LCL. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

const
  {** The lines of a log that are kept, the last ones up to the error. }
  MaxCheckLines = 3000;

type
  {** One failing check: its name, its page on the forge, the run and
    the job it is on the forge's own runners (both '' for a check of
    another service, whose log the forge does not have), its log as
    CleanCheckLog gives it, and why there is none (Error). }
  TGittanCheckLog = record
    Name, Url, Run, Job: string;
    Log, Error: string;
    { Error is no failure: the log is one too many to be read. }
    LeftOut: boolean;
  end;
  TGittanCheckLogs = array of TGittanCheckLog;

{** ARaw, a runner's log, as a console shows it: without the job's and
  the step's name and the time before each line, the escape sequences
  as such, the runner's commands colored (an error red, a warning
  yellow, a command cyan, a group's name bold) and an ended group's
  line left out. It ends with the last error, since what follows is the
  runner cleaning up, and holds at most AMaxLines lines, with a line at
  the top that says how many are left out there. }
function CleanCheckLog(const ARaw: string; AMaxLines: integer = MaxCheckLines): string;

{** The path in the repository named ARepoName that a file's name in a
  log may stand for: AName with slashes, without a ./ before it, and
  without the runner's work folder, which ends in the repository's name
  twice (/home/runner/work/gittan/gittan/, D:\a\gittan\gittan\). '' for
  a path that leads elsewhere: an absolute one, one with a "..". }
function CheckLogPath(const AName, ARepoName: string): string;

{** The runs of ALogs, each once. }
function CheckRuns(const ALogs: TGittanCheckLogs): TStringArray;

implementation

resourcestring
  rsCheckLinesCut = '… %d earlier lines are left out';

const
  Reset = #27'[0m';
  Bold = #27'[1m';
  Red = #27'[1;31m';
  Yellow = #27'[33m';
  Cyan = #27'[36m';
  Dim = #27'[2m';

{ The length of the time a runner writes at APos of ALine with the space
  after it, "2026-12-22T00:10:03.8525958Z ", 0 when there is none. }
function StampLength(const ALine: string; APos: integer): integer;
const
  Shape = '0000-00-00T00:00:00';
var
  i: integer;
begin
  Result := 0;
  if Length(ALine) < APos + Length(Shape) then
    Exit;
  for i := 1 to Length(Shape) do
    if Shape[i] = '0' then
    begin
      if not (ALine[APos + i - 1] in ['0'..'9']) then
        Exit;
    end
    else if ALine[APos + i - 1] <> Shape[i] then
      Exit;
  i := APos + Length(Shape);
  while (i <= Length(ALine)) and (ALine[i] in ['0'..'9', '.']) do
    Inc(i);
  if (i > Length(ALine)) or (ALine[i] <> 'Z') then
    Exit;
  Inc(i);
  if (i <= Length(ALine)) and (ALine[i] = ' ') then
    Inc(i);
  Result := i - APos;
end;

{ Takes the BOM a log's first line has off at APos. }
procedure SkipBom(const ALine: string; var APos: integer);
begin
  if Copy(ALine, APos, 3) = #$EF#$BB#$BF then
    Inc(APos, 3);
end;

{ ALine without what the runner and gh write before it. APrefix is the
  "job<tab>step<tab>" last seen, which a line without a time (one a
  program broke) has too. }
function BareLogLine(const ALine: string; var APrefix: string): string;
var
  At, Tab, Len: integer;
begin
  At := 1;
  SkipBom(ALine, At);
  Len := StampLength(ALine, At);
  if Len = 0 then
  begin
    Tab := Pos(#9, ALine);
    if Tab > 0 then
      Tab := Pos(#9, ALine, Tab + 1);
    if Tab > 0 then
    begin
      At := Tab + 1;
      SkipBom(ALine, At);
      Len := StampLength(ALine, At);
      if Len > 0 then
        APrefix := Copy(ALine, 1, Tab);
    end;
  end;
  if Len > 0 then
    Exit(Copy(ALine, At + Len, MaxInt));
  if (APrefix <> '') and (Copy(ALine, 1, Length(APrefix)) = APrefix) then
    Exit(Copy(ALine, Length(APrefix) + 1, MaxInt));
  Result := ALine;
end;

{ A runner's command colored; false for a line that is left out. }
function DressLine(var ALine: string; out AIsError: boolean): boolean;

  function Command(const AName, AStyle: string): boolean;
  begin
    Result := Copy(ALine, 1, Length(AName)) = AName;
    if Result then
      ALine := AStyle + Copy(ALine, Length(AName) + 1, MaxInt) + Reset;
  end;

begin
  AIsError := False;
  if Copy(ALine, 1, 12) = '##[endgroup]' then
    Exit(False);
  Result := True;
  if (ALine = '') or not (ALine[1] in ['#', '[']) then
    Exit;
  AIsError := Command('##[error]', Red);
  if not AIsError and not Command('##[warning]', Yellow) and
    not Command('##[group]', Bold) and not Command('##[command]', Cyan) and
    not Command('[command]', Cyan) and not Command('##[debug]', Dim) then
    Command('##[notice]', Bold);
end;

function CleanCheckLog(const ARaw: string; AMaxLines: integer): string;
var
  Lines, Kept: TStringList;
  Line, Prefix: string;
  i, Last, First: integer;
  IsError: boolean;
begin
  Prefix := '';
  Last := -1;
  Lines := TStringList.Create;
  Kept := TStringList.Create;
  try
    Lines.Text := ARaw;
    for i := 0 to Lines.Count - 1 do
    begin
      Line := StringReplace(BareLogLine(Lines[i], Prefix), '^[[', #27'[', [rfReplaceAll]);
      if not DressLine(Line, IsError) then
        Continue;
      Kept.Add(Line);
      if IsError then
        Last := Kept.Count - 1;
    end;
    if Last < 0 then
      Last := Kept.Count - 1;
    First := 0;
    if Last + 1 > AMaxLines then
      First := Last + 1 - AMaxLines;
    Lines.Clear;
    if First > 0 then
      Lines.Add(Dim + Format(rsCheckLinesCut, [First]) + Reset);
    for i := First to Last do
      Lines.Add(Kept[i]);
    Lines.LineBreak := #10;
    Result := Lines.Text;
  finally
    Lines.Free;
    Kept.Free;
  end;
end;

function CheckLogPath(const AName, ARepoName: string): string;
var
  Work: string;
  p: integer;
begin
  Result := StringReplace(AName, '\', '/', [rfReplaceAll]);
  if ARepoName <> '' then
  begin
    Work := '/' + LowerCase(ARepoName) + '/' + LowerCase(ARepoName) + '/';
    p := Pos(Work, LowerCase(Result));
    if (p > 0) and ((Result[1] = '/') or (Copy(Result, 2, 1) = ':')) then
      Result := Copy(Result, p + Length(Work), MaxInt);
  end;
  while Copy(Result, 1, 2) = './' do
    Delete(Result, 1, 2);
  if (Result = '') or (Result[1] in ['/', '~']) or (Copy(Result, 2, 1) = ':') or
    (Pos('/../', '/' + Result + '/') > 0) then
    Result := '';
end;

function CheckRuns(const ALogs: TGittanCheckLogs): TStringArray;
var
  i, j: integer;
  Known: boolean;
begin
  Result := nil;
  for i := 0 to High(ALogs) do
  begin
    Known := ALogs[i].Run = '';
    for j := 0 to High(Result) do
      Known := Known or (Result[j] = ALogs[i].Run);
    if not Known then
      Result := Concat(Result, [ALogs[i].Run]);
  end;
end;

end.
