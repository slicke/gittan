unit testpty;

{** Tests of gittan.pty: programs started on a terminal of their own,
  /bin/sh doing what a shell in Gittan's terminal would. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.pty;

type
  TPtyTest = class(TTestCase)
  private
    FPty: TGittanPty;
    FOutput: string;
    procedure StartSh(const ALine: string; AEnv: TStrings = nil;
      const ADir: string = ''; ACols: integer = 80; ARows: integer = 24);
    {** Reads until AText came, or for AMs; true when it came. }
    function ReadUntil(const AText: string; AMs: integer = 5000): boolean;
    {** Reads until the terminal closes; true when it did within AMs. }
    function ReadToEnd(AMs: integer = 5000): boolean;
    function WaitExit(AMs: integer = 5000): boolean;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestTerminalAndSize;
    procedure TestEnvironmentAndDir;
    procedure TestInput;
    procedure TestResize;
    procedure TestTerminate;
    procedure TestMissingProgram;
    procedure TestReader;
  end;

implementation

{$if defined(unix) and not defined(haiku)}
{$define HAS_PTY}
{$endif}

procedure TPtyTest.SetUp;
begin
  {$ifndef HAS_PTY}
  Ignore('no pty here yet');
  {$endif}
  FPty := TGittanPty.Create;
  FOutput := '';
end;

procedure TPtyTest.TearDown;
begin
  FreeAndNil(FPty);
end;

procedure TPtyTest.StartSh(const ALine: string; AEnv: TStrings; const ADir: string;
  ACols, ARows: integer);
begin
  AssertTrue('start: ' + FPty.Error, FPty.Start('/bin/sh', ['-c', ALine], ADir, AEnv,
    ACols, ARows));
  AssertTrue('pid', FPty.Pid > 0);
end;

function TPtyTest.ReadUntil(const AText: string; AMs: integer): boolean;
var
  Stop: QWord;
  Buf: array[0..4095] of char;
  N: integer;
begin
  Stop := GetTickCount64 + AMs;
  while Pos(AText, FOutput) = 0 do
  begin
    if GetTickCount64 > Stop then
      Exit(False);
    if not FPty.WaitReadable(50) then
      Continue;
    N := FPty.Read(Buf, SizeOf(Buf));
    if N <= 0 then
      Exit(Pos(AText, FOutput) > 0);
    FOutput := FOutput + Copy(Buf, 1, N);
  end;
  Result := True;
end;

function TPtyTest.ReadToEnd(AMs: integer): boolean;
var
  Stop: QWord;
  Buf: array[0..4095] of char;
  N: integer;
begin
  Stop := GetTickCount64 + AMs;
  repeat
    if GetTickCount64 > Stop then
      Exit(False);
    if not FPty.WaitReadable(50) then
      Continue;
    N := FPty.Read(Buf, SizeOf(Buf));
    if N > 0 then
      FOutput := FOutput + Copy(Buf, 1, N);
  until N <= 0;
  Result := True;
end;

function TPtyTest.WaitExit(AMs: integer): boolean;
var
  Stop: QWord;
begin
  Stop := GetTickCount64 + AMs;
  while FPty.Running do
  begin
    if GetTickCount64 > Stop then
      Exit(False);
    Sleep(10);
  end;
  Result := True;
end;

procedure TPtyTest.TestTerminalAndSize;
begin
  StartSh('test -t 0 && test -t 1 && echo IS-TTY; stty size', nil, '', 100, 30);
  AssertTrue('read to end', ReadToEnd);
  AssertTrue(FOutput, Pos('IS-TTY', FOutput) > 0);
  AssertTrue(FOutput, Pos('30 100', FOutput) > 0);
  { The terminal turns a line end into CR LF, as a terminal window gets. }
  AssertTrue(FOutput, Pos('IS-TTY'#13#10, FOutput) > 0);
  AssertTrue('exit', WaitExit);
  AssertEquals(0, FPty.ExitCode);
end;

procedure TPtyTest.TestEnvironmentAndDir;
var
  Env: TStringList;
  Dir: string;
  i: integer;
begin
  Dir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'gittan-pty-test-' +
    IntToStr(GetProcessID);
  ForceDirectories(Dir);
  Env := TStringList.Create;
  try
    for i := 1 to GetEnvironmentVariableCount do
      Env.Add(GetEnvironmentString(i));
    Env.Add('GITTAN_PTY_TEST=hello there');
    StartSh('echo "[$GITTAN_PTY_TEST]"; pwd', Env, Dir);
    AssertTrue('read to end', ReadToEnd);
  finally
    Env.Free;
    RemoveDir(Dir);
  end;
  AssertTrue(FOutput, Pos('[hello there]', FOutput) > 0);
  AssertTrue(FOutput, Pos(ExtractFileName(Dir), FOutput) > 0);
end;

procedure TPtyTest.TestInput;
begin
  StartSh('printf "name? "; read L; echo "got:$L"; exit 3');
  AssertTrue('prompt', ReadUntil('name? '));
  { Return is CR on a terminal; the line discipline makes it the line's
    end and echoes what was typed. }
  AssertTrue('write', FPty.Write('abc'#13));
  AssertTrue(FOutput, ReadUntil('got:abc'));
  AssertTrue(FOutput, Pos('name? abc', FOutput) > 0);
  AssertTrue('read to end', ReadToEnd);
  AssertTrue('exit', WaitExit);
  AssertEquals(3, FPty.ExitCode);
end;

procedure TPtyTest.TestResize;
begin
  StartSh('trap "stty size; exit 0" WINCH; echo ready; ' +
    'while :; do sleep 0.1; done');
  AssertTrue(FOutput, ReadUntil('ready'));
  FPty.Resize(50, 10);
  AssertEquals(50, FPty.Cols);
  AssertEquals(10, FPty.Rows);
  AssertTrue(FOutput, ReadUntil('10 50'));
  AssertTrue('exit', WaitExit);
end;

procedure TPtyTest.TestTerminate;
begin
  StartSh('echo up; sleep 30; echo late');
  AssertTrue(FOutput, ReadUntil('up'));
  AssertTrue('running', FPty.Running);
  FPty.Terminate;
  AssertTrue('read to end', ReadToEnd);
  AssertTrue('exit', WaitExit);
  AssertEquals('ended by SIGHUP', 129, FPty.ExitCode);
  AssertEquals(FOutput, 0, Pos('late', FOutput));
end;

procedure TPtyTest.TestMissingProgram;
begin
  AssertTrue(FPty.Start('/nonexistent/gittan-program', [], '', nil, 80, 24));
  ReadToEnd;
  AssertTrue('exit', WaitExit);
  AssertEquals(127, FPty.ExitCode);
end;

procedure TPtyTest.TestReader;
var
  Reader: TGittanPtyReader;
  Stop: QWord;
  S: string;
begin
  StartSh('i=0; while [ $i -lt 2000 ]; do echo "line $i"; i=$((i+1)); done');
  Reader := TGittanPtyReader.Create(FPty);
  try
    S := '';
    Stop := GetTickCount64 + 10000;
    while not Reader.Ended and (GetTickCount64 < Stop) do
    begin
      S := S + Reader.Take;
      Sleep(10);
    end;
    AssertTrue('ended', Reader.Ended);
    S := S + Reader.Take;
  finally
    Reader.Free;
  end;
  AssertTrue('first', Pos('line 0'#13#10, S) > 0);
  AssertTrue('last', Pos('line 1999'#13#10, S) > 0);
end;

initialization
  RegisterTest(TPtyTest);
end.
