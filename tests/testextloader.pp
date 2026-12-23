unit testextloader;

{** Tests of gittan.ext.loader against a folder of scripts and the
  fake host of testextengine: what loads, what is turned off, what is
  asked for and remembered, and what a reload picks up. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.ext.engine, gittan.ext.host,
  gittan.ext.loader, gittan.ext.perm, gittan.ext.quickjs, gittan.ext.functions,
  gittan.ext.promise, gittan.ext.api,
  gittan.settings, testextengine;

type
  TExtLoaderTest = class(TTestCase)
  private
    { What the tasks of the extension that throws (late) have under way and
      wrote, and what the others wrote. Every test's: the engine keeps the
      first test's tasks by their names. }
    class var FEntered, FWorking, FWrites, FLateWrites, FDropWaits: longint;
  private
    FHost: TFakeExtHost;
    FDir: string;
    FSettings: TGittanSettings;
    FLoader: TGittanExtLoader;
    FAskedAgain: boolean;
    procedure Put(const AName, AScript: string);
    procedure EditModule;
    procedure MoveLink;
    procedure EditModules(AEngine: TGittanExtEngine; AExt: PExtContextInfo);
    procedure SwapFiles(AEngine: TGittanExtEngine; AExt: PExtContextInfo);
    procedure AddSlowTask(AEngine: TGittanExtEngine; AExt: PExtContextInfo);
    procedure ReloadAgain;
    procedure AddWorkTask(AEngine: TGittanExtEngine; AExt: PExtContextInfo);
    procedure AddWorkAndApi(AEngine: TGittanExtEngine; AExt: PExtContextInfo);
    function WorkTask(const ctx: PJSContext; const func: string;
      const params: JSParameters; out res: JSValueVal): boolean;
    function LateTask(const ctx: PJSContext; const func: string;
      const params: JSParameters; out res: JSValueVal): boolean;
    procedure AwaitEntered;
    procedure DropWaits;
    procedure PumpEngine;
    function SlowTask(const ctx: PJSContext; const func: string;
      const params: JSParameters; out res: JSValueVal): boolean;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestLoadsInNameOrder;
    procedure TestTurnedOff;
    procedure TestInvalidManifest;
    procedure TestPermissionAskedAndKept;
    procedure TestPathsLeadElsewhere;
    procedure TestPathsMovedWhileAsked;
    procedure TestPermissionDenied;
    procedure TestChangedWhileAsked;
    procedure TestModuleRunsOnlyAsHashed;
    procedure TestReloadPicksUpEdits;
    procedure TestScriptErrorListed;
    procedure TestThrowDropsWhatWasRegistered;
    procedure TestThrowStartsNoMore;
    procedure TestThrowEndsItsWork;
    procedure TestThrowStoresNoMore;
    procedure TestCaseTwinRefused;
    procedure TestCaseTwinWithEqualsRefused;
    procedure TestNameRefused;
    procedure TestRunsWhatWasRead;
    procedure TestQueuedImportRunsWhatWasRead;
    procedure TestNoReloadDuringUnload;
    procedure TestUnaskedSaid;
  end;

implementation

uses
  {$IFDEF UNIX}BaseUnix,{$ENDIF} testhelpers, gittan.ext.fs;

procedure TExtLoaderTest.SetUp;
begin
  FHost := TFakeExtHost.Create;
  SetExtHost(FHost);
  FDir := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-extloader-' +
    IntToStr(GetProcessID) + '-' + IntToStr(Random(MaxInt));
  ForceDirectories(FDir);
  FSettings := TGittanSettings.Create(FDir);
  FLoader := TGittanExtLoader.Create(FSettings);
end;

procedure TExtLoaderTest.TearDown;
begin
  FLoader.Unload;
  FLoader.Free;
  FSettings.Free;
  SetExtHost(nil);
  RemoveTree(FDir);
end;

procedure TExtLoaderTest.Put(const AName, AScript: string);
var
  Lines: TStringList;
begin
  Lines := TStringList.Create;
  try
    Lines.Text := AScript;
    ForceDirectories(ExtractFileDir(IncludeTrailingPathDelimiter(FLoader.Dir) + AName));
    Lines.SaveToFile(IncludeTrailingPathDelimiter(FLoader.Dir) + AName);
  finally
    Lines.Free;
  end;
end;

{ Between the read and the run: a.js replaced, b.js (a module) too,
  c.js gone. }
procedure TExtLoaderTest.SwapFiles(AEngine: TGittanExtEngine; AExt: PExtContextInfo);
begin
  if ExtractFileName(AExt^.FileName) = 'a.js' then
    Put('a.js', '/* @name Ay */ Gittan.alert("swapped a");')
  else if ExtractFileName(AExt^.FileName) = 'b.js' then
    Put('b.js', '/* @name Bee */ export {}; Gittan.alert("swapped b");')
  else
    DeleteFile(AExt^.FileName);
end;

{ What runs is the text that was read and hashed for the grant, not the
  file read again: one changed or removed between the two runs as read,
  and the extensions after it still load. }
procedure TExtLoaderTest.TestRunsWhatWasRead;
begin
  Put('a.js', '/* @name Ay */ Gittan.alert("a");');
  Put('b.js', '/* @name Bee */ export {}; Gittan.alert("b");');
  Put('c.js', '/* @name Cee */ Gittan.alert("c");');
  Put('d.js', '/* @name Dee */ Gittan.alert("d");');
  FLoader.OnProvision := @SwapFiles;
  FLoader.Load;
  AssertEquals('what was read ran', 'a,b,c,d', FHost.Alerts.CommaText);
  AssertTrue('the removed one loaded', FLoader.Info(2).Loaded);
end;

{ A module's import() is a job: with more jobs of another extension
  queued before it than one pump runs, it comes after its load has
  returned, and still runs the text that was read, not the file. }
procedure TExtLoaderTest.TestQueuedImportRunsWhatWasRead;
var
  GiveUpAt: QWord;
begin
  { Jobs of a millisecond each: a pump stops after 50 ms of them. Windows's
    clock makes each some 15 ms, past the time a chain gets, which this
    test is not about. }
  ExtWatchdogMs := 60000;
  try
    Put('a.js', '/* @name Ay */ globalThis.n = 0; for (var i = 0; i < 2000; i++)' +
      ' Promise.resolve().then(function () { var e = Date.now() + 1; while (Date.now() < e);' +
      ' if (++globalThis.n == 2000) Gittan.alert("a done"); });');
    Put('b.js', '/* @name Bee */ export {}; Gittan.alert("b");');
    FLoader.OnProvision := @SwapFiles;
    FLoader.Load;
    AssertEquals('the import is still queued', '', FHost.Alerts.CommaText);
    GiveUpAt := GetTickCount64 + 60000;
    while (FHost.Alerts.Count < 2) and (GetTickCount64 < GiveUpAt) do
      TGittanExtEngine.Instance.PumpJobs;
    AssertEquals('both ran', 2, FHost.Alerts.Count);
    AssertEquals('what was read ran', 'b', FHost.Alerts[1]);
  finally
    ExtWatchdogMs := 10000;
  end;
end;

procedure TExtLoaderTest.AddSlowTask(AEngine: TGittanExtEngine; AExt: PExtContextInfo);
begin
  AEngine.AddPromise('slowTask', @SlowTask, 0, 0, True);
end;

function TExtLoaderTest.SlowTask(const ctx: PJSContext; const func: string;
  const params: JSParameters; out res: JSValueVal): boolean;
begin
  Sleep(300);
  res := StringToValueVal('done');
  Result := True;
end;

procedure TExtLoaderTest.AddWorkTask(AEngine: TGittanExtEngine; AExt: PExtContextInfo);
begin
  AEngine.AddPromise('workTask', @WorkTask, 0, 0, True);
  AEngine.AddPromise('lateTask', @LateTask, 0, 0, True);
  AddSlowTask(AEngine, AExt);
end;

{ One whose write was begun already, and which is under way still as the
  wait a dropped context starts with is over (DropWaits): nothing can
  call it back. }
function TExtLoaderTest.LateTask(const ctx: PJSContext; const func: string;
  const params: JSParameters; out res: JSValueVal): boolean;
var
  GiveUpAt: QWord;
begin
  Result := False;
  res := StringToValueVal('');
  if not ExtBeginWork then
    Exit;
  InterlockedIncrement(FWorking);
  InterlockedIncrement(FEntered);
  GiveUpAt := GetTickCount64 + 20000;
  try
    while (FDropWaits = 0) and (GetTickCount64 < GiveUpAt) do
      Sleep(2);
    InterlockedIncrement(FLateWrites);
  finally
    InterlockedDecrement(FWorking);
    ExtEndWork;
  end;
  Result := True;
end;

{ Holds the script that asks until both its tasks are let in. }
procedure TExtLoaderTest.AwaitEntered;
var
  GiveUpAt: QWord;
begin
  GiveUpAt := GetTickCount64 + 8000;
  while (FEntered < 2) and (GetTickCount64 < GiveUpAt) do
    Sleep(2);
end;

{ As Gittan.fs works: let in, then a while before the disk is changed. }
function TExtLoaderTest.WorkTask(const ctx: PJSContext; const func: string;
  const params: JSParameters; out res: JSValueVal): boolean;
begin
  Result := False;
  res := StringToValueVal('');
  if not ExtBeginWork then
    Exit;
  try
    Sleep(200);
    if not ExtWorkAbandoned then
      InterlockedIncrement(FWrites);
  finally
    ExtEndWork;
  end;
  Result := True;
end;

{ The window's loop, first run by a drop once its wait without it is
  over. }
procedure TExtLoaderTest.DropWaits;
begin
  InterlockedIncrement(FDropWaits);
end;

{ Until the last job has answered, however long the ones before it take. }
procedure TExtLoaderTest.PumpEngine;
var
  GiveUpAt: QWord;
begin
  GiveUpAt := GetTickCount64 + 20000;
  repeat
    TGittanExtEngine.Instance.PumpJobs;
  until (FHost.Alerts.IndexOf('refused') >= 0) or (FHost.Alerts.IndexOf('began') >= 0) or
    (GetTickCount64 >= GiveUpAt);
  DropWaits;
end;

{ What an extension that threw had queued runs while its work is waited
  for, and starts nothing more. }
procedure TExtLoaderTest.TestThrowStartsNoMore;
begin
  FWrites := 0;
  FLateWrites := 0;
  FEntered := 0;
  FDropWaits := 0;
  ExtWatchdogMs := 60000;
  try
    { More jobs than the load runs: the last of them comes in the wait. A
      pump stops at the 64th once 50 ms have gone, so one in 64 takes its
      time: each a millisecond would be some 15 on Windows, whose clock
      steps so, and the load would last until lateTask had ended. }
    Put('b.js', '/* @name Bee */ lateTask(); lateTask(); Gittan.confirm("entered");' +
      ' for (var i = 0; i < 128; i++) Promise.resolve().then(i % 64 ? function () {} :' +
      ' function () { var e = Date.now() + 60; while (Date.now() < e); });' +
      ' Promise.resolve().then(function () { try { workTask(); Gittan.alert("began"); }' +
      ' catch (e) { Gittan.alert("refused"); } });' +
      ' throw new Error("late");');
    FLoader.OnProvision := @AddWorkTask;
    FHost.OnConfirm := @AwaitEntered;
    FHost.OnPump := @PumpEngine;
    FLoader.Load;
    FHost.OnPump := nil;
    FHost.OnConfirm := nil;
    AssertEquals('what it had begun landed', 2, FLateWrites);
    AssertTrue('it began no more: ' + FHost.Alerts.CommaText,
      (FHost.Alerts.IndexOf('refused') >= 0) and (FHost.Alerts.IndexOf('began') < 0));
    AssertEquals('nor wrote', 0, FWrites);
  finally
    ExtWatchdogMs := 10000;
  end;
end;

procedure TExtLoaderTest.AddWorkAndApi(AEngine: TGittanExtEngine; AExt: PExtContextInfo);
begin
  AddWorkTask(AEngine, AExt);
  RegisterGittanApi(AEngine, AExt, FSettings);
end;

{ Nor does it store anything, which would outlive it. }
procedure TExtLoaderTest.TestThrowStoresNoMore;
begin
  FWrites := 0;
  FLateWrites := 0;
  FEntered := 0;
  FDropWaits := 0;
  ExtWatchdogMs := 60000;
  try
    Put('b.js', '/* @name Bee */ lateTask(); lateTask(); Gittan.confirm("entered");' +
      ' for (var i = 0; i < 128; i++) Promise.resolve().then(i % 64 ? function () {} :' +
      ' function () { var e = Date.now() + 60; while (Date.now() < e); });' +
      ' Promise.resolve().then(function () { try { Gittan.storage.set("k", "v"); Gittan.alert("began"); }' +
      ' catch (e) { Gittan.alert("refused"); } });' +
      ' throw new Error("late");');
    FLoader.OnProvision := @AddWorkAndApi;
    FHost.OnConfirm := @AwaitEntered;
    FHost.OnPump := @PumpEngine;
    FLoader.Load;
    AssertTrue('refused: ' + FHost.Alerts.CommaText, FHost.Alerts.IndexOf('refused') >= 0);
    AssertEquals('nothing stored', '', FSettings.ExtValue('b', 'k'));
  finally
    FHost.OnPump := nil;
    FHost.OnConfirm := nil;
    ExtWatchdogMs := 10000;
  end;
end;

{ What an extension that throws began on the disk changes nothing once it
  is listed as not loaded, and another extension's goes on. What ends
  while that is waited for (slowTask) does not call it. }
procedure TExtLoaderTest.TestThrowEndsItsWork;
var
  Inf: TGittanExtInfo;
  GiveUpAt: QWord;
begin
  FWrites := 0;
  FLateWrites := 0;
  FEntered := 0;
  FDropWaits := 0;
  Put('a.js', '/* @name Ay */ workTask();');
  Put('b.js', '/* @name Bee */ var goOn = function () { Gittan.alert("went on"); };' +
    ' slowTask().then(goOn, goOn); lateTask().then(goOn, goOn); lateTask().then(goOn, goOn);' +
    ' Gittan.confirm("entered");' +
    ' throw new Error("late");');
  FLoader.OnProvision := @AddWorkTask;
  FHost.OnConfirm := @AwaitEntered;
  FHost.OnPump := @DropWaits;
  FLoader.Load;
  FHost.OnPump := nil;
  FHost.OnConfirm := nil;
  AssertTrue('both were under way as it was dropped', FDropWaits > 0);
  AssertEquals('both were let in', 2, FEntered);
  AssertEquals('none of it under way once it is listed', 0, FWorking);
  AssertEquals('what it had begun landed before that', 2, FLateWrites);
  AssertEquals('it did not go on', -1, FHost.Alerts.IndexOf('went on'));
  AssertTrue(FLoader.FindInfo('b', Inf));
  AssertFalse('not loaded', Inf.Loaded);
  GiveUpAt := GetTickCount64 + 10000;
  while (ActiveAsyncTaskCount > 0) and (GetTickCount64 < GiveUpAt) do
    CheckSynchronize(10);
  AssertEquals('all ended', 0, ActiveAsyncTaskCount);
  AssertEquals('the one that loaded alone wrote', 1, FWrites);
end;

procedure TExtLoaderTest.ReloadAgain;
begin
  FAskedAgain := True;
  FHost.OnPump := nil;
  FLoader.Reload;
end;

{ The unload waits for the promise tasks with the message loop running,
  where a second Reload could come: it is refused, or it would load the
  extensions beside those still going and the first then free them. }
procedure TExtLoaderTest.TestNoReloadDuringUnload;
var
  Changed: integer;
begin
  Put('a.js', '/* @name Ay */ Gittan.alert("loaded"); slowTask();');
  FLoader.OnProvision := @AddSlowTask;
  FLoader.Load;
  Changed := FHost.Changed;
  FHost.OnPump := @ReloadAgain;
  FLoader.Reload;
  FHost.OnPump := nil;
  AssertTrue('the second Reload came during the unload', FAskedAgain);
  { The menus follow once for the unload and once for the load: a second
    Reload that ran would have unloaded and loaded (to nothing) again. }
  AssertEquals('one Reload ran', 2, FHost.Changed - Changed);
  AssertEquals('loaded twice', 'loaded,loaded', FHost.Alerts.CommaText);
  AssertEquals('one context', 1, TGittanExtEngine.Instance.ExtensionCount);
end;

procedure TExtLoaderTest.TestLoadsInNameOrder;
begin
  Put('b.js', '/* @name Bee */ Gittan.alert("b");');
  Put('a.js', '/* @name Ay */ Gittan.alert("a");');
  FLoader.Load;
  AssertEquals('both listed', 2, FLoader.Count);
  AssertEquals('a first', 'a', FLoader.Info(0).Id);
  AssertEquals('its name', 'Ay', FLoader.Info(0).DisplayName);
  AssertTrue('a loaded', FLoader.Info(0).Loaded);
  AssertTrue('b loaded', FLoader.Info(1).Loaded);
  AssertEquals('run in that order', 'a,b', FHost.Alerts.CommaText);
  AssertEquals('two contexts', 2, TGittanExtEngine.Instance.ExtensionCount);
  AssertEquals('menus told once at the end', 1, FHost.Changed);
end;

procedure TExtLoaderTest.TestTurnedOff;
var
  Inf: TGittanExtInfo;
begin
  Put('off.js', '/* @name Off */ Gittan.alert("off");');
  FSettings.SetExtEnabled('off', False);
  FLoader.Load;
  AssertTrue('listed', FLoader.FindInfo('off', Inf));
  AssertFalse('not on', Inf.Enabled);
  AssertFalse('not loaded', Inf.Loaded);
  AssertEquals('not run', '', FHost.Alerts.CommaText);
  AssertEquals('no context', 0, TGittanExtEngine.Instance.ExtensionCount);
end;

procedure TExtLoaderTest.TestInvalidManifest;
var
  Inf: TGittanExtInfo;
begin
  Put('bad.js', '/* @name Bad' + LineEnding + '@perms teleport */ Gittan.alert("bad");');
  FLoader.Load;
  AssertTrue('listed', FLoader.FindInfo('bad', Inf));
  AssertFalse('not loaded', Inf.Loaded);
  AssertTrue('says why: ' + Inf.Error, Inf.Error <> '');
  AssertEquals('reported', 1, FHost.Errors.Count);
  AssertEquals('not run', '', FHost.Alerts.CommaText);
end;

{ An extension that uses Gittan.fs without fs in @perms still loads, and
  the loader says what it leaves out, in a banner and in its info. }
procedure TExtLoaderTest.TestUnaskedSaid;
var
  Inf: TGittanExtInfo;
begin
  Put('journal.js', '/* @name Journal */' + LineEnding +
    'Gittan.commands.register({id: "c", title: "C", run: function () { Gittan.fs.readText("~/x"); }});');
  Put('fine.js', '/* @name Fine */ Gittan.alert("fine");');
  FLoader.Load;
  AssertTrue('loaded', FLoader.FindInfo('journal', Inf) and Inf.Loaded);
  AssertEquals('what it leaves out', 'Gittan.fs needs fs', Inf.Unasked);
  AssertEquals('said once: ' + FHost.Errors.Text, 1, FHost.Errors.Count);
  AssertTrue('by name', Pos('Journal uses what it does not ask for', FHost.Errors[0]) = 1);
  AssertTrue('and what', Pos('Gittan.fs needs fs', FHost.Errors[0]) > 0);
  AssertTrue('the other has nothing', FLoader.FindInfo('fine', Inf) and (Inf.Unasked = ''));
end;

procedure TExtLoaderTest.TestPermissionAskedAndKept;
var
  Inf: TGittanExtInfo;
begin
  Put('net.js', '/* @name Net' + LineEnding + '@copyright (c) Someone' + LineEnding +
    '@perms net */ Gittan.alert("net");');
  FHost.PermissionAnswer := True;
  FLoader.Load;
  AssertEquals('asked once', 1, FHost.Asked.Count);
  AssertEquals('for what', 'Net|(c) Someone|net', FHost.Asked[0]);
  AssertTrue('loaded', FLoader.FindInfo('net', Inf) and Inf.Loaded);
  AssertTrue('net granted', epNet in Inf.Granted);
  AssertTrue('kept', FSettings.HasExtPerm('net'));
  AssertEquals('as net', 'net', FSettings.ExtPerm('net', 'Granted'));
  AssertEquals('with the author', '(c) Someone', FSettings.ExtPerm('net', 'Author'));
  FLoader.Reload;
  AssertEquals('not asked again', 1, FHost.Asked.Count);
  AssertTrue('loaded again', FLoader.FindInfo('net', Inf) and Inf.Loaded);
  { A grant written into state.json gives no more than the file asks. }
  FSettings.SetExtPerm('net', 'Granted', 'net,exec,fs,settings');
  FLoader.Reload;
  AssertTrue(FLoader.FindInfo('net', Inf) and Inf.Loaded);
  AssertTrue('net still', epNet in Inf.Granted);
  AssertFalse('no exec', epExec in Inf.Granted);
  AssertFalse('no settings', epSettings in Inf.Granted);
  AssertEquals('the folder is Gittan''s', FSettings.Dir, ExtFsGuarded[0]);
  FSettings.ClearExtPerm('net');
  FLoader.Reload;
  AssertEquals('asked after a reset', 2, FHost.Asked.Count);
  Put('net.js', '/* @name Net' + LineEnding + '@copyright (c) Someone' + LineEnding +
    '@perms net */ Gittan.alert("net, edited");');
  FLoader.Reload;
  AssertEquals('asked after an edit', 3, FHost.Asked.Count);
  { A module in a subfolder runs under the grant too. }
  Put('lib' + PathDelim + 'util.js', 'export const x = 1;');
  FLoader.Reload;
  AssertEquals('asked after a module came', 4, FHost.Asked.Count);
  FLoader.Reload;
  AssertEquals('not asked for the same module', 4, FHost.Asked.Count);
  Put('lib' + PathDelim + 'util.js', 'export const x = 2;');
  FLoader.Reload;
  AssertEquals('asked after a module''s edit', 5, FHost.Asked.Count);
end;

procedure TExtLoaderTest.EditModule;
begin
  Put('lib' + PathDelim + 'util.js', 'export const x = 2;');
end;

{ A module edited while the question is up runs with what was not shown:
  the grant goes and the file is not loaded. }
procedure TExtLoaderTest.TestChangedWhileAsked;
var
  Inf: TGittanExtInfo;
begin
  Put('net.js', '/* @name Net' + LineEnding + '@perms net */ Gittan.alert("net");');
  Put('lib' + PathDelim + 'util.js', 'export const x = 1;');
  FHost.PermissionAnswer := True;
  FHost.OnAsk := @EditModule;
  FLoader.Load;
  FHost.OnAsk := nil;
  AssertTrue('found', FLoader.FindInfo('net', Inf));
  AssertFalse('not loaded', Inf.Loaded);
  AssertFalse('no grant kept', FSettings.HasExtPerm('net'));
  FLoader.Reload;
  AssertEquals('asked again', 2, FHost.Asked.Count);
  AssertTrue('loaded then', FLoader.FindInfo('net', Inf) and Inf.Loaded);
end;

{ A link of @paths put elsewhere asks again, though the file is the same. }
procedure TExtLoaderTest.TestPathsLeadElsewhere;
{$IFDEF UNIX}
var
  Link: string;
  Inf: TGittanExtInfo;
begin
  Link := FDir + '/link';
  ForceDirectories(FDir + '/one');
  ForceDirectories(FDir + '/two');
  AssertEquals(0, fpSymlink(PChar(FDir + '/one'), PChar(Link)));
  Put('notes.js', '/* @name Notes' + LineEnding + '@perms fs' + LineEnding + '@paths ' + Link +
    ' */ Gittan.alert("notes");');
  FHost.PermissionAnswer := True;
  FLoader.Load;
  AssertTrue('loaded', FLoader.FindInfo('notes', Inf) and Inf.Loaded);
  FLoader.Reload;
  AssertEquals('asked once', 1, FHost.Asked.Count);
  AssertEquals(0, fpUnlink(PChar(Link)));
  AssertEquals(0, fpSymlink(PChar(FDir + '/two'), PChar(Link)));
  FLoader.Reload;
  AssertEquals('asked again', 2, FHost.Asked.Count);
  FLoader.Reload;
  AssertEquals('and that kept', 2, FHost.Asked.Count);
end;
{$ELSE}
begin
  Ignore('symbolic links are made on Unix only');
end;
{$ENDIF}

{ A link of @paths put elsewhere while the question is up: it is asked
  once more, and where it leads then is what is kept. }
procedure TExtLoaderTest.TestPathsMovedWhileAsked;
{$IFDEF UNIX}
var
  Inf: TGittanExtInfo;
begin
  ForceDirectories(FDir + '/one');
  ForceDirectories(FDir + '/two');
  AssertEquals(0, fpSymlink(PChar(FDir + '/one'), PChar(FDir + '/link')));
  Put('notes.js', '/* @name Notes' + LineEnding + '@perms fs' + LineEnding + '@paths ' + FDir +
    '/link */ Gittan.alert("notes");');
  FHost.PermissionAnswer := True;
  FHost.OnAsk := @MoveLink;
  FLoader.Load;
  FHost.OnAsk := nil;
  AssertEquals('asked twice', 2, FHost.Asked.Count);
  AssertTrue('loaded', FLoader.FindInfo('notes', Inf) and Inf.Loaded);
  AssertTrue('where it leads', Pos('two', FSettings.ExtPerm('notes', 'Lead')) > 0);
  FLoader.Reload;
  AssertEquals('kept', 2, FHost.Asked.Count);
end;
{$ELSE}
begin
  Ignore('symbolic links are made on Unix only');
end;
{$ENDIF}

procedure TExtLoaderTest.MoveLink;
begin
  {$IFDEF UNIX}
  fpUnlink(PChar(FDir + '/link'));
  fpSymlink(PChar(FDir + '/two'), PChar(FDir + '/link'));
  {$ENDIF}
end;

procedure TExtLoaderTest.TestPermissionDenied;
var
  Inf: TGittanExtInfo;
begin
  Put('exec.js', '/* @name Exec' + LineEnding + '@perms exec */ Gittan.alert("exec");');
  FHost.PermissionAnswer := False;
  FLoader.Load;
  AssertTrue('listed', FLoader.FindInfo('exec', Inf));
  AssertFalse('not loaded', Inf.Loaded);
  AssertTrue('says why', Inf.Error <> '');
  AssertFalse('nothing kept', FSettings.HasExtPerm('exec'));
  AssertEquals('not run', '', FHost.Alerts.CommaText);
  FLoader.Reload;
  AssertEquals('asked again', 2, FHost.Asked.Count);
end;

{ A module imported after the load runs as it was hashed for the
  grants; one changed or added since waits for a reload. }
procedure TExtLoaderTest.TestModuleRunsOnlyAsHashed;
begin
  Put('lib/same.js', 'export const s = "same";');
  Put('lib/other.js', 'export const s = "other";');
  Put('a.js', '/* @name Ay */ for (const m of ["same", "other", "new"])' +
    ' import("./lib/" + m + ".js").then(function (n) { Gittan.alert(n.s); },' +
    ' function (e) { Gittan.alert(m + " " + String(e).includes("changed since")); });');
  FLoader.OnProvision := @EditModules;
  FLoader.Load;
  TGittanExtEngine.Instance.PumpJobs;
  FHost.Alerts.Sort;
  AssertEquals('"new true","other true",same', FHost.Alerts.CommaText);
  FLoader.OnProvision := nil;
  FHost.Alerts.Clear;
  FLoader.Reload;
  TGittanExtEngine.Instance.PumpJobs;
  FHost.Alerts.Sort;
  AssertEquals('after a reload', 'edited,new,same', FHost.Alerts.CommaText);
end;

procedure TExtLoaderTest.EditModules(AEngine: TGittanExtEngine; AExt: PExtContextInfo);
begin
  Put('lib/other.js', 'export const s = "edited";');
  Put('lib/new.js', 'export const s = "new";');
end;

procedure TExtLoaderTest.TestReloadPicksUpEdits;
begin
  Put('one.js', '/* @name One */ Gittan.commands.register({id: "a", title: "A", run: function () {}});');
  FLoader.Load;
  AssertEquals('one command', 1, TGittanExtEngine.Instance.Registry.CommandCount);
  Put('one.js', '/* @name One */ Gittan.commands.register({id: "b", title: "B", run: function () {}});' +
    'Gittan.commands.register({id: "c", title: "C", run: function () {}});');
  Put('two.js', '/* @name Two */');
  FLoader.Reload;
  AssertEquals('two listed', 2, FLoader.Count);
  AssertEquals('the new commands', 2, TGittanExtEngine.Instance.Registry.CommandCount);
  AssertEquals('b', 'b', TGittanExtEngine.Instance.Registry.Command(0).Id);
  DeleteFile(IncludeTrailingPathDelimiter(FLoader.Dir) + 'one.js');
  FLoader.Reload;
  AssertEquals('one listed', 1, FLoader.Count);
  AssertEquals('no command', 0, TGittanExtEngine.Instance.Registry.CommandCount);
end;

procedure TExtLoaderTest.TestScriptErrorListed;
var
  Inf: TGittanExtInfo;
begin
  Put('broken.js', '/* @name Broken */ this is not javascript');
  FLoader.Load;
  AssertTrue('listed', FLoader.FindInfo('broken', Inf));
  AssertFalse('not loaded', Inf.Loaded);
  AssertTrue('the error: ' + Inf.Error, Pos('SyntaxError', Inf.Error) > 0);
  AssertEquals('reported once', 1, FHost.Errors.Count);
end;

{ A script that throws after it registered something is shown as not
  loaded, so what it registered goes too; a script whose last value is
  a string starting with Error: did not throw and is loaded. }
procedure TExtLoaderTest.TestThrowDropsWhatWasRegistered;
var
  Inf: TGittanExtInfo;
  Engine: TGittanExtEngine;
  i: integer;
begin
  Put('half.js', '/* @name Half */' + LineEnding +
    'Gittan.on("commit.before", function () { return "stopped"; });' + LineEnding +
    'Gittan.commands.register({id: "x", title: "X", run: function () {}});' + LineEnding +
    'setInterval(function () {}, 60000);' + LineEnding +
    { A reaction queued before the throw, at the end of a chain longer
      than one pump of the jobs, runs after the drop. }
    'var p = Promise.resolve(); for (var i = 0; i < 20000; i++) p = p.then(function () {});' +
    'p.then(function () { Gittan.on("commit.before",' +
    ' function () { return "late stop"; }); setTimeout(function () {}, 60000); });' +
    LineEnding + 'throw new Error("late");');
  Put('says.js', '/* @name Says */' + LineEnding + '"Error: not one";');
  FLoader.Load;
  Engine := TGittanExtEngine.Instance;
  AssertTrue(FLoader.FindInfo('half', Inf));
  AssertFalse('not loaded', Inf.Loaded);
  AssertTrue(Inf.Error, Pos('late', Inf.Error) > 0);
  for i := 1 to 1000 do
    if Engine.PumpJobs then
      Break;
  AssertEquals('its listener gone, and none from a reaction after', 0,
    Engine.Registry.ListenerCount);
  AssertEquals('its command gone', 0, Engine.Registry.CommandCount);
  AssertTrue(FLoader.FindInfo('says', Inf));
  AssertTrue('a string is no error', Inf.Loaded);
  AssertEquals('one context, the one that loaded', 1, Engine.ExtensionCount);
end;

{ Test.js and test.js share the id test; the second is refused, so one
  context and one set of grants and values go with it. A file system
  that folds case (macOS and Windows as installed) keeps one file of
  the two, and there the one loads. }
procedure TExtLoaderTest.TestCaseTwinRefused;
var
  Found: TSearchRec;
  Files, Loaded, i: integer;
begin
  Put('Test.js', '/* @name Upper */ Gittan.alert("upper");');
  Put('test.js', '/* @name Lower */ Gittan.alert("lower");');
  Files := 0;
  if FindFirst(IncludeTrailingPathDelimiter(FLoader.Dir) + '*.js', faAnyFile, Found) = 0 then
  begin
    repeat
      Inc(Files);
    until FindNext(Found) <> 0;
    FindClose(Found);
  end;
  FLoader.Load;
  AssertEquals('each file listed', Files, FLoader.Count);
  Loaded := 0;
  for i := 0 to FLoader.Count - 1 do
    if FLoader.Info(i).Loaded then
      Inc(Loaded)
    else
      AssertTrue('the twin says which file it matched: ' + FLoader.Info(i).Error,
        Pos('.js', FLoader.Info(i).Error) > 0);
  AssertEquals('one of them loaded', 1, Loaded);
  AssertEquals('one context', 1, TGittanExtEngine.Instance.ExtensionCount);
  AssertEquals('one run', 1, FHost.Alerts.Count);
  AssertEquals('the twin reported', Files - 1, FHost.Errors.Count);
end;

{ An id with an = is matched whole, so A=B.js and a=b.js collide as
  Test.js and test.js do. }
procedure TExtLoaderTest.TestCaseTwinWithEqualsRefused;
var
  Found: TSearchRec;
  Files, Loaded, i: integer;
begin
  Put('A=B.js', '/* @name Upper */ Gittan.alert("upper");');
  Put('a=b.js', '/* @name Lower */ Gittan.alert("lower");');
  Files := 0;
  if FindFirst(IncludeTrailingPathDelimiter(FLoader.Dir) + '*.js', faAnyFile, Found) = 0 then
  begin
    repeat
      Inc(Files);
    until FindNext(Found) <> 0;
    FindClose(Found);
  end;
  FLoader.Load;
  AssertEquals('each file listed', Files, FLoader.Count);
  Loaded := 0;
  for i := 0 to FLoader.Count - 1 do
    if FLoader.Info(i).Loaded then
      Inc(Loaded)
    else
      AssertTrue('the twin says which file it matched: ' + FLoader.Info(i).Error,
        Pos('=', FLoader.Info(i).Error) > 0);
  AssertEquals('one of them loaded', 1, Loaded);
  AssertEquals('one run', 1, FHost.Alerts.Count);
  AssertEquals('the twin reported', Files - 1, FHost.Errors.Count);
end;

{ A name with what the old ini file could not hold (=, a ; first, ]) loads,
  its values kept under it; one with a control character, which a file
  name holds on Unix alone, does not. }
procedure TExtLoaderTest.TestNameRefused;
var
  Inf: TGittanExtInfo;
begin
  Put('a=b.js', '/* @name Eq */ Gittan.alert("eq");');
  Put(';c.js', '/* @name Semi */ Gittan.alert("semi");');
  Put('d]e.js', '/* @name Bracket */ Gittan.alert("bracket");');
  {$IFDEF UNIX}
  Put('t'#9'b.js', '/* @name Tab */ Gittan.alert("tab");');
  {$ENDIF}
  FLoader.Load;
  AssertTrue('= listed', FLoader.FindInfo('a=b', Inf));
  AssertTrue('= loaded', Inf.Loaded);
  AssertTrue('; listed', FLoader.FindInfo(';c', Inf));
  AssertTrue('; loaded', Inf.Loaded);
  AssertTrue('] listed', FLoader.FindInfo('d]e', Inf));
  AssertTrue('] loaded', Inf.Loaded);
  {$IFDEF UNIX}
  AssertTrue('tab listed', FLoader.FindInfo('t'#9'b', Inf));
  AssertFalse('tab not loaded', Inf.Loaded);
  AssertTrue('says why: ' + Inf.Error, Pos('Rename the file', Inf.Error) > 0);
  AssertEquals('one reported', 1, FHost.Errors.Count);
  {$ENDIF}
  AssertEquals('the three ran', 3, FHost.Alerts.Count);
  AssertTrue(FHost.Alerts.IndexOf('eq') >= 0);
  AssertTrue(FHost.Alerts.IndexOf('semi') >= 0);
  AssertTrue(FHost.Alerts.IndexOf('bracket') >= 0);
  FSettings.SetExtValue('d]e', 'k', 'v');
  FSettings.SetExtEnabled('d]e', False);
  FSettings.Save;
  FSettings.SetExtValue('d]e', 'k', '');
  FSettings.Load;
  AssertEquals('its value through the file', 'v', FSettings.ExtValue('d]e', 'k'));
  AssertFalse('turned off through the file', FSettings.ExtEnabled('d]e'));
end;

initialization
  RegisterTest(TExtLoaderTest);

end.
