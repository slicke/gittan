program gittantests;

{** Unit tests for Gittan's non-visual units. Run with `make test`; the
  runner takes fpcunit's console options (--all, --format=plain, ...). }

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  {$IFDEF WINDOWS}
  Windows,
  {$ENDIF}
  Classes, SysUtils, consoletestrunner, fpcunit, fpcunitreport, plaintestreport,
  testworddiff, testgit, testsettings, testsymbols, testlexerpick,
  testsymbolindex, testsnapshots, testblame, testhistory, testsyntaxthemes, testvscodethemes,
  testgithub, testconflicts, testcli, testsymbolchanges,
  testcallers, testrepofiles, testdiscard, testkeep, testleaveout, testcompose, testsubmodules, testupdate,
  testreviews, testgraph, testaskpass, testpofile, testcommitjob, testrepoinfo, testrebase, testcommitstats, testwatch, testjob, testterminal, {$IFNDEF HAIKU}testpty,{$ENDIF} testtermscreen, testtermlinks, testcmdlog, testreposearch, testhttp,
  testtextfile, testrepocommands, testproject, testmanifest, testprojlazarus, testprojnode,
  testprojrust, testprojgo, testprojpython, testsha256, testai, testagentcli, testopenai, testforge,
  testlfslocks, testworktrees, testgitflow, testrepolist, testpickaxe, testlastcommits, testnavhistory, testtimelapse, testundo, testmerge, testtabnames,
  testextperm, testextfs, testextmodules, testextquickjs, testextengine, testextloader, testextapi, testextviews,
  testissuelinks, testabsorb, testbatch, testrepoconfig, testsigning, testtrustkeys, testauthorpictures,
  testwebimages, testchecklogs;

{ Every git the tests start reads this file as the user's config and no
  system config, so what the developer has set (signed commits, a hooks
  path, core.autocrlf=true, which Git for Windows sets system-wide and
  which makes a checkout write CRLF) does not change what git does. The
  settings a parent process passes in the environment (GIT_CONFIG_COUNT
  with its keys and values, and GIT_CONFIG_PARAMETERS, which git -c
  sets for what it runs) come after the config files, so they are
  cleared too. Git looks for a repository no higher than the folders in
  the temporary folder (GIT_CEILING_DIRECTORIES, the temporary folder
  itself), where every test makes its own, so a test's folder outside a
  repository is not taken for one when the temporary folder lies in a
  repository's work tree. }
function IsolateGitConfig: string;
var
  Lines: TStringList;
begin
  Result := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-tests-' +
    IntToStr(GetProcessID) + '.gitconfig';
  Lines := TStringList.Create;
  try
    Lines.Add('[user]');
    Lines.Add(#9'name = Gittan Test');
    Lines.Add(#9'email = test@example.invalid');
    Lines.Add('[core]');
    Lines.Add(#9'autocrlf = false');
    Lines.Add('[commit]');
    Lines.Add(#9'gpgsign = false');
    Lines.Add('[tag]');
    Lines.Add(#9'gpgsign = false');
    {$IFDEF HAIKU}
    { HaikuPorts' git now and then fails a push with "pthread_join
      failed" and "error in sideband demultiplexer": send-pack reads the
      side band in a thread of its own. Without the side band it starts
      none. }
    Lines.Add('[sendpack]');
    Lines.Add(#9'sideband = false');
    {$ENDIF}
    Lines.SaveToFile(Result);
  finally
    Lines.Free;
  end;
  SetTestVariable('GIT_CONFIG_GLOBAL', Result);
  SetTestVariable('GIT_CONFIG_NOSYSTEM', '1');
  SetTestVariable('GIT_CONFIG_COUNT', '0');
  SetTestVariable('GIT_CONFIG_PARAMETERS', '');
  if ExcludeTrailingPathDelimiter(GetTempDir) <> '' then
    SetTestVariable('GIT_CEILING_DIRECTORIES', ExcludeTrailingPathDelimiter(GetTempDir));
end;

type
  { With GITTAN_TEST_TRACE set, each test's name goes to stderr as it
    starts, at once: a leg whose output goes to a file (Haiku's) shows
    nothing when a test hangs, and the last name says which. }
  TTracingWriter = class(TPlainResultsWriter)
  public
    procedure StartTest(ATest: TTest); override;
  end;

  TGittanTestRunner = class(TTestRunner)
  protected
    function GetResultsWriter: TCustomResultsWriter; override;
  end;

procedure TTracingWriter.StartTest(ATest: TTest);
begin
  inherited StartTest(ATest);
  WriteLn(StdErr, 'test: ', ATest.TestSuiteName, '.', ATest.TestName);
  Flush(StdErr);
end;

function TGittanTestRunner.GetResultsWriter: TCustomResultsWriter;
begin
  if GetEnvironmentVariable('GITTAN_TEST_TRACE') <> '' then
    Result := TTracingWriter.Create(nil)
  else
    Result := inherited GetResultsWriter;
end;

var
  App: TGittanTestRunner;
  GitConfig: string;
begin
  { Strings are UTF-8, as LazUTF8 makes them in the app; without it a
    string reaches CreateProcessW and the file functions on Windows in
    the ANSI code page, and "Björn" becomes "BjÃ¶rn", and on every
    platform one given to fpjson (a UTF8String) is converted from the
    system's page on the way, so "ändrad" comes back broken. }
  SetMultiByteConversionCodePage(CP_UTF8);
  SetMultiByteRTLFileSystemCodePage(CP_UTF8);
  GitConfig := IsolateGitConfig;
  App := TGittanTestRunner.Create(nil);
  try
    App.Initialize;
    App.Title := 'Gittan tests';
    App.Run;
  finally
    App.Free;
    DeleteFile(GitConfig);
  end;
end.
