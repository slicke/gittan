unit testchecklogs;

{** Tests of gittan.checklogs: a runner's log made fit to read, and the
  repository's file a name in it stands for. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.checklogs;

type
  TCheckLogsTest = class(TTestCase)
  published
    procedure TestClean;
    procedure TestCleanRaw;
    procedure TestCleanCut;
    procedure TestPath;
    procedure TestRuns;
  end;

implementation

procedure TCheckLogsTest.TestClean;
const
  P = 'Build (linux)'#9'UNKNOWN STEP'#9;
  T = '2026-12-22T00:10:03.8525958Z ';
begin
  AssertEquals(
    #27'[1mRun make'#27'[0m'#10 +
    'a'#9'tab stays'#10 +
    #27'[36;1mmake'#27'[0m'#10 +
    'no time here'#10 +
    #10 +
    #27'[1;31mProcess completed with exit code 1.'#27'[0m'#10,
    CleanCheckLog(
    P + #$EF#$BB#$BF + T + '##[group]Run make'#10 +
    P + T + 'a'#9'tab stays'#10 +
    P + T + '^[[36;1mmake^[[0m'#10 +
    P + 'no time here'#10 +
    P + T + '##[endgroup]'#10 +
    P + T + #10 +
    P + T + '##[error]Process completed with exit code 1.'#10 +
    P + T + 'Cleaning up orphan processes'#10));
end;

{ As the API gives it: the time alone before each line. A line that only
  looks like a command in the middle is text. }
procedure TCheckLogsTest.TestCleanRaw;
begin
  AssertEquals('one ##[error] two'#10#27'[33mcareful'#27'[0m'#10,
    CleanCheckLog(#$EF#$BB#$BF'2026-12-22T00:10:03Z one ##[error] two'#13#10 +
    '2026-12-22T00:10:03.1Z ##[warning]careful'#13#10));
  AssertEquals('', CleanCheckLog(''));
end;

procedure TCheckLogsTest.TestCleanCut;
var
  Lines: TStringArray;
begin
  Lines := CleanCheckLog('1'#10'2'#10'3'#10'##[error]4'#10'5'#10, 2).Split([#10]);
  AssertEquals(4, Length(Lines));
  AssertTrue(Lines[0], Pos(' 2 ', Lines[0]) > 0);
  AssertEquals('3', Lines[1]);
  AssertTrue(Lines[2], Pos('4', Lines[2]) > 0);
end;

procedure TCheckLogsTest.TestPath;
begin
  AssertEquals('src/a.pp', CheckLogPath('/home/runner/work/gittan/gittan/src/a.pp', 'gittan'));
  AssertEquals('src/a.pp', CheckLogPath('D:\a\Gittan\Gittan\src\a.pp', 'gittan'));
  AssertEquals('src/a.pp', CheckLogPath('./src/a.pp', 'gittan'));
  AssertEquals('a.pp', CheckLogPath('a.pp', 'gittan'));
  AssertEquals('x/gittan/gittan/a.pp', CheckLogPath('x/gittan/gittan/a.pp', 'gittan'));
  AssertEquals('', CheckLogPath('/usr/lib/a.pp', 'gittan'));
  AssertEquals('', CheckLogPath('C:\lazarus\a.pp', 'gittan'));
  AssertEquals('', CheckLogPath('../a.pp', 'gittan'));
  AssertEquals('', CheckLogPath('/home/runner/work/gittan/gittan/../a.pp', 'gittan'));
  AssertEquals('', CheckLogPath('~/a.pp', 'gittan'));
end;

procedure TCheckLogsTest.TestRuns;
var
  Logs: TGittanCheckLogs;
  Runs: TStringArray;
begin
  Logs := nil;
  AssertEquals(0, Length(CheckRuns(Logs)));
  SetLength(Logs, 4);
  Logs[0].Run := '7';
  Logs[2].Run := '8';
  Logs[3].Run := '7';
  Runs := CheckRuns(Logs);
  AssertEquals(2, Length(Runs));
  AssertEquals('7', Runs[0]);
  AssertEquals('8', Runs[1]);
end;

initialization
  RegisterTest(TCheckLogsTest);

end.
