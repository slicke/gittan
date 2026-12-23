unit testextengine;

{** Tests of gittan.ext.engine with a host of the tests' own
  (TFakeExtHost): a script's commands reach the registry and run with
  their context, a listener cancels an event or not, the dialogs reach
  the host, a permission left out leaves its natives out, and an unload
  empties the registry. The engine is one for the process (a released
  instance cannot be made again), unloaded between tests. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.ext.quickjs, gittan.ext.engine,
  gittan.ext.functions, gittan.ext.promise, gittan.ext.host, gittan.ext.registry, gittan.ext.perm, gittan.reviews;

type

  { TFakeExtHost }

  TFakeExtHost = class(TGittanExtHost)
  public
    Alerts, AlertNames, Errors, Logs: TStringList;
    { Each permission prompt as "name|author|perms", each banner as
      "title|detail|0 or 1" and each card as "path|line|text|severity|ext". }
    Asked, Notified, Cards: TStringList;
    { The @paths of the last question. }
    AskedPaths: string;
    { Each answer of a tab or an operation as "seq|ext|json". }
    Delivered: TStringList;
    { What ForgeViewForge answers. }
    ViewForge: string;
    Status, Cleared: string;
    ConfirmAnswer, PermissionAnswer: boolean;
    { How long Confirm and ShowLog take, as the user would, in
      milliseconds. }
    ConfirmDelay: integer;
    PromptAnswer: string;
    SelectAnswer, Changed: integer;
    { What Message answers, and each message as
      "name|title|text|kind|button,button|default|cancel". }
    MessageAnswer: integer;
    Messages: TStringList;
    { Run as a permission is asked, while the real host's dialog is up. }
    OnAsk: procedure of object;
    { Run as Confirm is asked. }
    OnConfirm: procedure of object;
    { Run as the engine lets the message loop run while it waits. }
    OnPump: procedure of object;
    constructor Create;
    destructor Destroy; override;
    procedure Alert(const AName, AText: string); override;
    function Confirm(const AName, AText: string): boolean; override;
    function Prompt(const AName, ACaption, AText, ADefault: string; out AValue: string): boolean; override;
    function Select(const AName, ACaption, AText: string; const AOptions: array of string): integer; override;
    function Message(const AName, ATitle, AText: string; AKind: TExtMessageKind;
      const AButtons: array of string; ADefault, ACancel: integer): integer; override;
    procedure ShowLog(const AName, ATitle, AText: string); override;
    procedure ReportError(const ATitle, ADetail: string); override;
    function AskPermission(const AName, AFile, AAuthor: string;
      const ARequested: TExtPermSet; const APaths, ALedTo: TStringArray;
      ARuns: boolean): boolean; override;
    procedure Pump; override;
    procedure AddCard(const ARoot: string; const ACard: TGittanReviewThread); override;
    procedure ClearCards(const ARoot, AExtId: string); override;
    procedure SetStatus(const ARoot, AText: string; ASeconds: integer); override;
    procedure Notify(const ARoot, AName, ATitle, ADetail: string; AError: boolean); override;
    procedure CommandsChanged; override;
    function ForgeViewForge: string; override;
    procedure Deliver(ASeq: integer; const AExtId, AJson: string); override;
  end;

  { TExtEngineTest }

  TExtEngineTest = class(TTestCase)
  private
    FHost: TFakeExtHost;
    FDir: string;
    FEngine: TGittanExtEngine;
    function Load(const AName, AScript: string; AGranted: TExtPermSet): PExtContextInfo;
    function LoadResult(const AName, AScript: string): string;
    function EvalIn(ctx: JSContext; const ASrc: string): string;
    { The result of a load is the script's last value; an error starts
      with Error:. }
    procedure AssertLoaded(const AMsg, AResult: string);
    function BigTask(const ctx: PJSContext; const func: string;
      const params: JSParameters; out res: JSValueVal): boolean;
    function SlowTask(const ctx: PJSContext; const func: string;
      const params: JSParameters; out res: JSValueVal): boolean;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestCommandRegisteredAndRun;
    procedure TestCommandContextNeedsData;
    procedure TestCommandUnregister;
    procedure TestListenerCancels;
    procedure TestListenerScopedToRepos;
    procedure TestListenerFalseAndObject;
    procedure TestListenerThrowDoesNotCancel;
    procedure TestOff;
    procedure TestUnknownEvent;
    procedure TestDialogsReachHost;
    procedure TestPermissionGate;
    procedure TestUnloadClearsRegistry;
    procedure TestEveryListenerIsCalled;
    procedure TestPayloadWithoutData;
    procedure TestListenerScopedToForges;
    procedure TestForgeTabsAndBatch;
    procedure TestCommandKeysApart;
    procedure TestTimers;
    procedure TestNoExceptionLeftPending;
    procedure TestConsoleLinesCut;
    procedure TestDialogTextFromChangingToString;
    procedure TestWatchdogStopsNativeLoop;
    procedure TestRunawayChainEnded;
    procedure TestTimerPumpsCountForChain;
    procedure TestNestedWaitCountedOnce;
    procedure TestUnloadWithPromisePending;
    procedure TestLogGoesToConsole;
    procedure TestNoExceptionCrossesExtensions;
    procedure TestTasksCapped;
    procedure TestValuesThatCannotBeShown;
    procedure TestResultTooLarge;
    procedure TestAnswerOutOfReach;
    procedure TestUnloadGetter;
    procedure TestDialogsWhileUnloading;
    procedure TestUnaskedHint;
  end;

implementation

uses
  testhelpers;

{ TFakeExtHost }

constructor TFakeExtHost.Create;
begin
  inherited Create;
  Alerts := TStringList.Create;
  Messages := TStringList.Create;
  AlertNames := TStringList.Create;
  Errors := TStringList.Create;
  Logs := TStringList.Create;
  Asked := TStringList.Create;
  Notified := TStringList.Create;
  Cards := TStringList.Create;
  Delivered := TStringList.Create;
  SelectAnswer := -1;
end;

destructor TFakeExtHost.Destroy;
begin
  Delivered.Free;
  Cards.Free;
  Notified.Free;
  Asked.Free;
  Logs.Free;
  Errors.Free;
  AlertNames.Free;
  Messages.Free;
  Alerts.Free;
  inherited Destroy;
end;

procedure TFakeExtHost.Alert(const AName, AText: string);
begin
  Alerts.Add(AText);
  AlertNames.Add(AName);
end;

function TFakeExtHost.Confirm(const AName, AText: string): boolean;
begin
  Alerts.Add('confirm:' + AText);
  if Assigned(OnConfirm) then
    OnConfirm();
  if ConfirmDelay > 0 then
    Sleep(ConfirmDelay);
  Result := ConfirmAnswer;
end;

function TFakeExtHost.Prompt(const AName, ACaption, AText, ADefault: string;
  out AValue: string): boolean;
begin
  AValue := PromptAnswer;
  Result := PromptAnswer <> '';
end;

function TFakeExtHost.Select(const AName, ACaption, AText: string;
  const AOptions: array of string): integer;
begin
  Result := SelectAnswer;
end;

function TFakeExtHost.Message(const AName, ATitle, AText: string;
  AKind: TExtMessageKind; const AButtons: array of string;
  ADefault, ACancel: integer): integer;
var
  Labels: string;
  i: integer;
begin
  Labels := '';
  for i := 0 to High(AButtons) do
  begin
    if i > 0 then
      Labels := Labels + ',';
    Labels := Labels + AButtons[i];
  end;
  Messages.Add(AName + '|' + ATitle + '|' + AText + '|' + IntToStr(Ord(AKind)) + '|' +
    Labels + '|' + IntToStr(ADefault) + '|' + IntToStr(ACancel));
  Result := MessageAnswer;
end;

procedure TFakeExtHost.ShowLog(const AName, ATitle, AText: string);
begin
  Logs.Add(AName + ' · ' + ATitle + ': ' + AText);
  if ConfirmDelay > 0 then
    Sleep(ConfirmDelay);
end;

procedure TFakeExtHost.ReportError(const ATitle, ADetail: string);
begin
  Errors.Add(ATitle + ': ' + ADetail);
end;

function TFakeExtHost.AskPermission(const AName, AFile, AAuthor: string;
  const ARequested: TExtPermSet; const APaths, ALedTo: TStringArray; ARuns: boolean): boolean;
begin
  Asked.Add(AName + '|' + AAuthor + '|' + PermSetToCSV(ARequested));
  AskedPaths := string.Join(',', APaths);
  if Assigned(OnAsk) then
    OnAsk();
  Result := PermissionAnswer;
end;

procedure TFakeExtHost.Pump;
begin
  if Assigned(OnPump) then
    OnPump();
  inherited Pump;
end;

procedure TFakeExtHost.AddCard(const ARoot: string; const ACard: TGittanReviewThread);
begin
  Cards.Add(ACard.Path + '|' + IntToStr(ACard.Line) + '|' + ACard.Comments[0].Body + '|' +
    ACard.Severity + '|' + ACard.Extension);
end;

procedure TFakeExtHost.ClearCards(const ARoot, AExtId: string);
begin
  Cleared := AExtId;
end;

procedure TFakeExtHost.SetStatus(const ARoot, AText: string; ASeconds: integer);
begin
  Status := AText + '|' + IntToStr(ASeconds);
end;

procedure TFakeExtHost.Notify(const ARoot, AName, ATitle, ADetail: string; AError: boolean);
begin
  Notified.Add(ATitle + '|' + ADetail + '|' + IntToStr(Ord(AError)));
end;

procedure TFakeExtHost.CommandsChanged;
begin
  Inc(Changed);
end;

function TFakeExtHost.ForgeViewForge: string;
begin
  Result := ViewForge;
end;

procedure TFakeExtHost.Deliver(ASeq: integer; const AExtId, AJson: string);
begin
  Delivered.Add(IntToStr(ASeq) + '|' + AExtId + '|' + AJson);
end;

{ TExtEngineTest }

procedure TExtEngineTest.SetUp;
begin
  FHost := TFakeExtHost.Create;
  SetExtHost(FHost);
  FDir := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-extengine-' +
    IntToStr(GetProcessID) + '-' + IntToStr(Random(MaxInt));
  ForceDirectories(FDir);
  FEngine := TGittanExtEngine.Instance;
  AssertNotNull('engine', FEngine);
end;

procedure TExtEngineTest.TearDown;
begin
  FEngine.UnloadExtensions;
  SetExtHost(nil);
  FHost := nil;
  RemoveTree(FDir);
end;

function TExtEngineTest.Load(const AName, AScript: string;
  AGranted: TExtPermSet): PExtContextInfo;
var
  FileName: string;
  Lines: TStringList;
begin
  FileName := IncludeTrailingPathDelimiter(FDir) + AName + '.js';
  Lines := TStringList.Create;
  try
    Lines.Text := AScript;
    Lines.SaveToFile(FileName);
  finally
    Lines.Free;
  end;
  Result := FEngine.NewExtensionContext(ExtIdFromPath(FileName), FileName,
    HashScript(AScript), AName, 'tests', AGranted);
  AssertNotNull('context of ' + AName, Result);
end;

function TExtEngineTest.LoadResult(const AName, AScript: string): string;
begin
  Result := string(FEngine.ExtExecuteFile(Load(AName, AScript, PermBaseline + [epData])));
end;

function TExtEngineTest.EvalIn(ctx: JSContext; const ASrc: string): string;
var
  v: JSValue;
  err: RawUtf8;
begin
  v := ctx^.Eval(RawUtf8(ASrc), 'test.js', JS_EVAL_TYPE_GLOBAL, err);
  if v.IsException then
    Exit('exception: ' + string(err));
  Result := string(JS_ToUtf8(ctx, v));
  ctx^.Free(v);
end;

procedure TExtEngineTest.AssertLoaded(const AMsg, AResult: string);
begin
  AssertTrue(AMsg + ': ' + AResult, Pos('Error:', AResult) <> 1);
end;

procedure TExtEngineTest.TestCommandRegisteredAndRun;
var
  Info: PExtContextInfo;
  Cmd: TGittanExtCommand;
begin
  Info := Load('hello', 'Gittan.commands.register({id: "hi", title: "Say Hi", ' +
    'where: ["menu", "file"], run: function (c) { globalThis.ran = c.repo + ":" + c.path; }});',
    PermBaseline);
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  AssertEquals('one command', 1, FEngine.Registry.CommandCount);
  AssertEquals('menus told', 1, FHost.Changed);
  Cmd := FEngine.Registry.Command(0);
  AssertEquals('ext id', 'hello', Cmd.ExtId);
  AssertEquals('id', 'hi', Cmd.Id);
  AssertEquals('title', 'Say Hi', Cmd.Title);
  AssertTrue('in the menu', cwMenu in Cmd.Where);
  AssertTrue('in the file popup', cwFilePopup in Cmd.Where);
  AssertFalse('not in the editor popup', cwEditorPopup in Cmd.Where);
  AssertTrue('runs', FEngine.RunCommand(TGittanExtRegistry.CommandKey('hello', 'hi'),
    '{"repo": "/r", "path": "a.txt"}'));
  AssertEquals('no data, no file', 'undefined:undefined', EvalIn(Info^.Ctx, 'globalThis.ran'));
  AssertFalse('no such command', FEngine.RunCommand('hello'#9'nope', '{}'));
end;

{ Without data a command learns neither the file nor the code; exec and
  forge keep the repository's root, which they could run git or gh in
  anyway, and its name; the login is forge's alone. }
procedure TExtEngineTest.TestCommandContextNeedsData;
const
  Script = 'Gittan.commands.register({id: "c", title: "C", run: function (c) {' +
    ' globalThis.ran = [c.repo, c.path, c.selection, c.line, c.name, c.login].join("|"); }});';
  Ctx = '{"repo": "/r", "path": "a.txt", "selection": "code", "line": 3, "name": "r", "login": "me"}';
var
  Plain, Exec, Forge, Data: PExtContextInfo;
begin
  Plain := Load('plain', Script, PermBaseline);
  Exec := Load('exec', Script, PermBaseline + [epExec]);
  Forge := Load('forge', Script, PermBaseline + [epForge]);
  Data := Load('data', Script, PermBaseline + [epData]);
  AssertLoaded('plain', string(FEngine.ExtExecuteFile(Plain)));
  AssertLoaded('exec', string(FEngine.ExtExecuteFile(Exec)));
  AssertLoaded('forge', string(FEngine.ExtExecuteFile(Forge)));
  AssertLoaded('data', string(FEngine.ExtExecuteFile(Data)));
  AssertTrue(FEngine.RunCommand(TGittanExtRegistry.CommandKey('plain', 'c'), Ctx));
  AssertTrue(FEngine.RunCommand(TGittanExtRegistry.CommandKey('exec', 'c'), Ctx));
  AssertTrue(FEngine.RunCommand(TGittanExtRegistry.CommandKey('forge', 'c'), Ctx));
  AssertTrue(FEngine.RunCommand(TGittanExtRegistry.CommandKey('data', 'c'), Ctx));
  AssertEquals('plain', '|||3||', EvalIn(Plain^.Ctx, 'globalThis.ran'));
  AssertEquals('exec', '/r|||3|r|', EvalIn(Exec^.Ctx, 'globalThis.ran'));
  AssertEquals('forge', '/r|||3|r|me', EvalIn(Forge^.Ctx, 'globalThis.ran'));
  AssertEquals('data', '/r|a.txt|code|3|r|', EvalIn(Data^.Ctx, 'globalThis.ran'));
end;

procedure TExtEngineTest.TestCommandUnregister;
var
  Info: PExtContextInfo;
begin
  Info := Load('cmds', 'Gittan.commands.register({id: "a", title: "A", run: function () {}});' +
    'Gittan.commands.register({id: "b", title: "B", run: function () {}});' +
    'globalThis.gone = Gittan.commands.unregister("a");' +
    'globalThis.again = Gittan.commands.unregister("a");', PermBaseline);
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  AssertEquals('one left', 1, FEngine.Registry.CommandCount);
  AssertEquals('b left', 'b', FEngine.Registry.Command(0).Id);
  AssertEquals('was there', 'true', EvalIn(Info^.Ctx, 'globalThis.gone'));
  AssertEquals('not twice', 'false', EvalIn(Info^.Ctx, 'globalThis.again'));
  AssertEquals('menus told each time', 3, FHost.Changed);
end;

procedure TExtEngineTest.TestListenerCancels;
var
  Msg: string;
begin
  AssertLoaded('loads', LoadResult('lint',
    'Gittan.on("commit.before", function (p) { ' +
    'if (p.message.length > 10) return "Subject too long: " + p.message.length; });'));
  AssertEquals('one listener', 1, FEngine.Registry.ListenerCount);
  AssertTrue('listened to', FEngine.Registry.HasListener('commit.before'));
  AssertFalse('another not', FEngine.Registry.HasListener('commit.after'));
  AssertTrue('short goes', FEngine.Fire('commit.before', '{"message": "short"}', Msg));
  AssertEquals('no message', '', Msg);
  AssertFalse('long is stopped', FEngine.Fire('commit.before',
    '{"message": "a rather long subject"}', Msg));
  AssertEquals('its reason', 'Subject too long: 21', Msg);
  AssertTrue('other events untouched', FEngine.Fire('push.before', '{}', Msg));
end;

procedure TExtEngineTest.TestListenerScopedToRepos;
const
  Urls = 'remote.origin.url git@github.com:slicke/gittan.git'#10;
var
  Info: PExtContextInfo;
  Msg: string;
begin
  Info := Load('scoped', 'Gittan.on("commit.before", function () { return "stopped"; });',
    PermBaseline + [epData]);
  Info^.Repos := ['github.com/slicke/*'];
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  AssertTrue('listens for its remote', FEngine.Listens('commit.before', '/a', Urls));
  AssertFalse('not for another', FEngine.Listens('commit.before', '/b', ''));
  AssertTrue('in scope', FEngine.ExtInScope('scoped', '/a', Urls));
  AssertFalse('out of scope', FEngine.ExtInScope('scoped', '/b', ''));
  AssertFalse('its repository is stopped', FEngine.Fire('commit.before', '{}', '/a', Urls, Msg));
  AssertEquals('its reason', 'stopped', Msg);
  AssertTrue('another goes', FEngine.Fire('commit.before', '{}', '/b', '', Msg));
  AssertFalse('unscoped reaches it', FEngine.Fire('commit.before', '{}', Msg));
end;

procedure TExtEngineTest.TestListenerFalseAndObject;
var
  Msg: string;
begin
  AssertLoaded('loads', LoadResult('cancel',
    'Gittan.on("push.before", function (p) { return p.kind === "force" ? false : undefined; });' +
    'Gittan.on("pull.before", function (p) { return {cancel: p.stop, message: "not now"}; });'));
  AssertFalse('false cancels', FEngine.Fire('push.before', '{"kind": "force"}', Msg));
  AssertEquals('no reason', '', Msg);
  AssertTrue('undefined does not', FEngine.Fire('push.before', '{"kind": "push"}', Msg));
  AssertFalse('object cancels', FEngine.Fire('pull.before', '{"stop": true}', Msg));
  AssertEquals('its message', 'not now', Msg);
  AssertTrue('object without cancel does not', FEngine.Fire('pull.before',
    '{"stop": false}', Msg));
end;

procedure TExtEngineTest.TestListenerThrowDoesNotCancel;
var
  Msg: string;
begin
  AssertLoaded('loads', LoadResult('broken',
    'Gittan.on("commit.before", function () { throw new Error("oops"); });'));
  FHost.Errors.Clear;
  AssertTrue('a throw does not cancel', FEngine.Fire('commit.before', '{}', Msg));
  AssertEquals('reported', 1, FHost.Errors.Count);
  AssertTrue('the throw is reported under the extension''s name: ' + FHost.Errors[0],
    (Pos('broken', FHost.Errors[0]) > 0) and (Pos('oops', FHost.Errors[0]) > 0));
end;

{ Gittan.log goes to the console console.pop shows, which keeps its
  newest lines only, however much is logged. }
procedure TExtEngineTest.TestLogGoesToConsole;
var
  Info: PExtContextInfo;
begin
  Info := Load('logger', 'Gittan.log("first", 2);' +
    'for (var i = 0; i < 5000; i++) Gittan.log("x".repeat(1000));' +
    'Gittan.log("last"); console.pop();', PermBaseline);
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  AssertEquals('one log shown', 1, FHost.Logs.Count);
  AssertTrue('the newest kept', Pos('[logger] last', FHost.Logs[0]) > 0);
  AssertEquals('the oldest gone', 0, Pos('first2', FHost.Logs[0]));
  AssertTrue('capped', Length(FHost.Logs[0]) < 3000000);
end;

procedure TExtEngineTest.TestOff;
var
  Info: PExtContextInfo;
begin
  Info := Load('off', 'function f() {} Gittan.on("repo.changed", f);' +
    'globalThis.first = Gittan.off("repo.changed", f);' +
    'globalThis.second = Gittan.off("repo.changed", f);', PermBaseline);
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  AssertEquals('none left', 0, FEngine.Registry.ListenerCount);
  AssertEquals('was listening', 'true', EvalIn(Info^.Ctx, 'globalThis.first'));
  AssertEquals('not twice', 'false', EvalIn(Info^.Ctx, 'globalThis.second'));
end;

procedure TExtEngineTest.TestUnknownEvent;
var
  Res: string;
begin
  Res := LoadResult('unknown', 'Gittan.on("nope", function () {});');
  AssertTrue('refused: ' + Res, Pos('Error:', Res) = 1);
  AssertTrue('names the event: ' + Res, Pos('unknown event "nope"', Res) > 0);
  AssertEquals('reported to the host', 1, FHost.Errors.Count);
  AssertEquals('nothing kept', 0, FEngine.Registry.ListenerCount);
end;

procedure TExtEngineTest.TestDialogsReachHost;
var
  Info: PExtContextInfo;
begin
  FHost.ConfirmAnswer := True;
  FHost.PromptAnswer := 'typed';
  FHost.SelectAnswer := 1;
  Info := Load('dialogs', 'alert("one"); Gittan.alert("two", 3);' +
    'globalThis.c = Gittan.confirm("sure?");' +
    'globalThis.p = Gittan.prompt("Name", "Your name", "x");' +
    'globalThis.s = Gittan.select("Pick", "One of", "a", "b", "c");' +
    'console.log("logged");', PermBaseline);
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  AssertEquals('alerts', 'one,two3,confirm:sure?', FHost.Alerts.CommaText);
  AssertEquals('alerts name the extension', 'dialogs', FHost.AlertNames[0]);
  AssertEquals('confirm answer', 'true', EvalIn(Info^.Ctx, 'globalThis.c'));
  AssertEquals('prompt answer', 'typed', EvalIn(Info^.Ctx, 'globalThis.p'));
  AssertEquals('select answer', '1', EvalIn(Info^.Ctx, 'globalThis.s'));
  AssertEquals('console.log shown', 1, FHost.Logs.Count);
  AssertTrue('with its text', Pos('logged', FHost.Logs[0]) > 0);
  AssertEquals('under the extension''s name', 'dialogs · console.log: logged', FHost.Logs[0]);
end;

{ console.push keeps each line of an entry as a line and cuts a long one,
  so neither a many-line entry nor a huge one gets past the cap. }
procedure TExtEngineTest.TestConsoleLinesCut;
var
  Info: PExtContextInfo;
begin
  Info := Load('cons', 'console.push("a\nb"); console.push("x".repeat(5000));' +
    'globalThis.n = console.pop();', PermBaseline);
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  AssertEquals('three lines', '3', EvalIn(Info^.Ctx, 'globalThis.n'));
  AssertEquals('one log', 1, FHost.Logs.Count);
  AssertTrue('the long line cut', Length(FHost.Logs[0]) < 2200);
  AssertTrue('with an ellipsis', Pos('…', FHost.Logs[0]) > 0);
end;

procedure TExtEngineTest.TestDialogTextFromChangingToString;
var
  Info: PExtContextInfo;
begin
  // Each toString call answers longer: the text is what one call gave,
  // not a buffer sized by one call and filled by the next
  FHost.ConfirmAnswer := True;
  Info := Load('grows', 'globalThis.n = 0;' +
    'var o = {toString() { globalThis.n++; return "x".repeat(globalThis.n * 16); }};' +
    'alert(o); globalThis.c = Gittan.confirm(o);', PermBaseline);
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  AssertEquals('two dialogs', 2, FHost.Alerts.Count);
  AssertEquals('alert has the first answer', StringOfChar('x', 16), FHost.Alerts[0]);
  AssertEquals('confirm has the second', 'confirm:' + StringOfChar('x', 32),
    FHost.Alerts[1]);
  AssertEquals('toString called once each', '2', EvalIn(Info^.Ctx, 'String(globalThis.n)'));
end;

{ A loop whose body sits in a native (a split of a long text) is polled
  seldom, with gaps far over half a second between polls: the watchdog
  still stops it once its budget, counted from the load, is spent. The
  loop ends by itself after 30 s, so a broken watchdog fails the test
  rather than hang it. A dialog's wait is not the script's. }
procedure TExtEngineTest.TestWatchdogStopsNativeLoop;
var
  Res: string;
  T: QWord;
begin
  ExtWatchdogMs := 1000;
  try
    T := GetTickCount64;
    Res := LoadResult('splitloop',
      'var text = "line of text\n".repeat(8000), end = Date.now() + 30000;' +
      'while (Date.now() < end) text.split("\n"); "ran to the end";');
    T := GetTickCount64 - T;
    AssertTrue('stopped: ' + Res, Pos('Error:', Res) = 1);
    AssertTrue('in its budget, not 30 s: ' + IntToStr(T), T < 15000);
    FHost.ConfirmDelay := 1500;
    Res := LoadResult('asks',
      'function busy(ms) { var e = Date.now() + ms; while (Date.now() < e); }' +
      'busy(300); Gittan.confirm("go on?"); busy(300); "done";');
    AssertEquals('the wait for the user is not counted', 'done', Res);
    Res := LoadResult('logs',
      'function busy(ms) { var e = Date.now() + ms; while (Date.now() < e); }' +
      'busy(300); console.log("read me"); busy(300); "done";');
    AssertEquals('nor the time the log is read', 'done', Res);
  finally
    FHost.ConfirmDelay := 0;
    ExtWatchdogMs := 10000;
  end;
end;

{ A reaction that queues the next and returns runs each job well inside
  the watchdog's budget and never empties the queue, so no rejection was
  reported again: the timer's pumps that leave jobs queued count up, and
  past the budget the chain is stopped. A finite one runs to its end. }
procedure TExtEngineTest.TestRunawayChainEnded;
var
  Fin, Chain: PExtContextInfo;
  GiveUpAt: QWord;
  Drained: boolean;
  Runs: string;
begin
  ExtWatchdogMs := 300;
  try
    Fin := Load('finite', 'globalThis.left = 20000; function step() {' +
      ' if (--globalThis.left > 0) Promise.resolve().then(step); } step(); "loaded";', PermBaseline);
    AssertLoaded('finite', string(FEngine.ExtExecuteFile(Fin)));
    GiveUpAt := GetTickCount64 + 5000;
    while (EvalIn(Fin^.Ctx, 'String(globalThis.left)') <> '0') and (GetTickCount64 < GiveUpAt) do
      FEngine.OnJSTimer(nil);
    AssertEquals('a finite chain runs to its end', '0', EvalIn(Fin^.Ctx, 'String(globalThis.left)'));
    Chain := Load('chain', 'globalThis.runs = 0; function again() { globalThis.runs++;' +
      ' Promise.resolve().then(again); } again(); "loaded";', PermBaseline);
    AssertLoaded('chain', string(FEngine.ExtExecuteFile(Chain)));
    Drained := False;
    GiveUpAt := GetTickCount64 + 5000;
    while not Drained and (GetTickCount64 < GiveUpAt) do
    begin
      FEngine.OnJSTimer(nil);
      Drained := FEngine.PumpJobs;
    end;
    AssertTrue('the chain was stopped', Drained);
    Runs := EvalIn(Chain^.Ctx, 'String(globalThis.runs)');
    FEngine.OnJSTimer(nil);
    AssertEquals('and stays stopped', Runs, EvalIn(Chain^.Ctx, 'String(globalThis.runs)'));
    FHost.Alerts.Clear;
    LoadResult('rejecter', 'Promise.reject(new Error("seen")); "loaded";');
    FEngine.OnJSTimer(nil);
    AssertTrue('a rejection is reported again: ' + FHost.Alerts.Text, Pos('seen', FHost.Alerts.Text) > 0);
  finally
    ExtWatchdogMs := 10000;
  end;
end;

{ The pumps after each due timer count toward a runaway chain, and the
  pump that empties the queue ends the stop, whichever pump it is. With
  twenty intervals a tick ran twenty pumps of 50 ms and only the timer's
  own one was counted, and a stop that a pump outside the timer emptied
  stayed on and stopped the next reaction long enough to reach a poll. }
procedure TExtEngineTest.TestTimerPumpsCountForChain;
var
  Chain: PExtContextInfo;
  Began, GiveUpAt: QWord;
  Drained: boolean;
begin
  ExtWatchdogMs := 300;
  try
    Chain := Load('timers', 'for (var i = 0; i < 20; i++) setInterval(function () {}, 0);' +
      ' globalThis.runs = 0; function again() { globalThis.runs++;' +
      ' Promise.resolve().then(again); } again(); "loaded";', PermBaseline);
    Began := GetTickCount64;
    AssertLoaded('timers', string(FEngine.ExtExecuteFile(Chain)));
    Drained := False;
    GiveUpAt := Began + 6000;
    while not Drained and (GetTickCount64 < GiveUpAt) do
    begin
      FEngine.OnJSTimer(nil);
      Drained := FEngine.PumpJobs;
    end;
    AssertTrue('the chain was stopped', Drained);
    AssertTrue('within its budget and a tick: ' + IntToStr(GetTickCount64 - Began) + ' ms',
      GetTickCount64 - Began < 2500);
    AssertEquals('queued', 'queued', EvalIn(Chain^.Ctx,
      'Promise.resolve().then(function () { for (var i = 0, n = 0; i < 200000; i++) n += i;' +
      ' globalThis.after = "ran"; }); "queued"'));
    FEngine.PumpJobs;
    AssertEquals('a reaction after it runs', 'ran', EvalIn(Chain^.Ctx, 'String(globalThis.after)'));
  finally
    ExtWatchdogMs := 10000;
  end;
end;

{ A wait inside another is left out as soon as it ends, so a pump run in
  the outer dialog does not count the inner dialog as its own time; the
  outer one adds only the rest. }
procedure TExtEngineTest.TestNestedWaitCountedOnce;
var
  Outer, Inner: TJSWait;
  Before, AtInner, T0, TInner, Total: QWord;
begin
  Before := JSWaitedMs;
  T0 := GetTickCount64;
  Outer := JSWaitBegin;
  Sleep(50);
  TInner := GetTickCount64;
  Inner := JSWaitBegin;
  Sleep(200);
  JSWaitEnd(Inner);
  TInner := GetTickCount64 - TInner;
  AtInner := JSWaitedMs - Before;
  AssertTrue('the inner wait counted when it ended: ' + IntToStr(AtInner),
    (AtInner >= 180) and (AtInner <= TInner));
  Sleep(50);
  JSWaitEnd(Outer);
  Total := JSWaitedMs - Before;
  { Not a fixed bound: a busy machine sleeps longer. Once is at most the
    time the outer wait took, twice would be the inner wait more. }
  AssertTrue('the outer one adds the rest: ' + IntToStr(Total) + ' of ' +
    IntToStr(GetTickCount64 - T0), (Total > AtInner) and (Total <= GetTickCount64 - T0));
end;

{ A threaded promise native that takes a while, as a git or a fetch would. }
function TExtEngineTest.SlowTask(const ctx: PJSContext; const func: string;
  const params: JSParameters; out res: JSValueVal): boolean;
begin
  Sleep(200);
  res := StringToValueVal('done');
  Result := True;
end;

{ An extension unloaded while a promise of it is pending lets its heap
  go: the resolve and reject the task held kept the freed context alive,
  so six reloads of one that holds some 12 MB ran into the 64 MB cap. }
procedure TExtEngineTest.TestUnloadWithPromisePending;
var
  Info: PExtContextInfo;
  Round: integer;
  Res: string;
begin
  for Round := 1 to 10 do
  begin
    Info := Load('heavy', '', PermBaseline);
    FEngine.BeginRegistration(Info);
    try
      FEngine.AddPromise('slowTask', @SlowTask, 0, 0, True);
    finally
      FEngine.EndRegistration;
    end;
    Res := string(FEngine.ExtExecuteFile(Info));
    Res := EvalIn(Info^.Ctx, 'globalThis.big = new Array(400000).fill(0.5);' +
      'slowTask().then(function () { globalThis.done = true; }); "started"');
    AssertEquals('round ' + IntToStr(Round), 'started', Res);
    FEngine.UnloadExtensions;
  end;
end;

{ A job stopped by the watchdog, or a rejection whose reason throws as
  it is shown, left its exception pending on the runtime, and the next
  native another extension called threw it after doing its work. }
procedure TExtEngineTest.TestNoExceptionCrossesExtensions;
var
  Res: string;
begin
  ExtWatchdogMs := 300;
  try
    LoadResult('spinner', 'Promise.resolve().then(function () { for (;;); }); "a";');
  finally
    ExtWatchdogMs := 10000;
  end;
  FHost.Alerts.Clear;
  Res := LoadResult('after1', 'alert("one"); "b";');
  AssertEquals('the next extension''s native works', 'b', Res);
  LoadResult('rejecter', 'Promise.reject(Object.create(null)); "c";');
  Res := LoadResult('after2', 'alert("two"); "d";');
  AssertEquals('after a reason that cannot be shown', 'd', Res);
  AssertEquals('both alerts shown', 'one,two', FHost.Alerts.CommaText);
end;

{ An extension that starts many calls at once gets MaxAsyncTasksPerContext
  of them run and the rest rejected, and every one counted out again. }
procedure TExtEngineTest.TestTasksCapped;
var
  Info: PExtContextInfo;
  GiveUpAt: QWord;
begin
  Info := Load('many', '', PermBaseline);
  FEngine.BeginRegistration(Info);
  try
    FEngine.AddPromise('slowTask', @SlowTask, 0, 0, True);
  finally
    FEngine.EndRegistration;
  end;
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  EvalIn(Info^.Ctx, 'globalThis.ok = 0; globalThis.no = 0; globalThis.why = "";' +
    'for (var i = 0; i < 100; i++) slowTask().then(function () { globalThis.ok++; },' +
    '  function (e) { globalThis.no++; globalThis.why = String(e); });');
  AssertEquals('the cap of them under way', MaxAsyncTasksPerContext, AsyncTasksOf(Info^.Ctx));
  GiveUpAt := GetTickCount64 + 10000;
  while (EvalIn(Info^.Ctx, 'String(globalThis.ok + globalThis.no)') <> '100') and
    (GetTickCount64 < GiveUpAt) do
  begin
    CheckSynchronize(10);
    FEngine.PumpJobs;
  end;
  AssertEquals('run', IntToStr(MaxAsyncTasksPerContext), EvalIn(Info^.Ctx, 'String(globalThis.ok)'));
  AssertEquals('rejected', IntToStr(100 - MaxAsyncTasksPerContext),
    EvalIn(Info^.Ctx, 'String(globalThis.no)'));
  AssertTrue(EvalIn(Info^.Ctx, 'globalThis.why'),
    Pos('under way at once', EvalIn(Info^.Ctx, 'globalThis.why')) > 0);
  GiveUpAt := GetTickCount64 + 5000;
  while (ActiveAsyncTaskCount > 0) and (GetTickCount64 < GiveUpAt) do
    CheckSynchronize(10);
  AssertEquals('counted out', 0, AsyncTasksOf(Info^.Ctx));
  AssertEquals('none left', 0, ActiveAsyncTaskCount);
end;

procedure TExtEngineTest.TestPermissionGate;
var
  NoUI, WithUI: PExtContextInfo;
begin
  NoUI := Load('noui', '', [epTimers]);
  WithUI := Load('withui', '', PermBaseline);
  AssertEquals('no commands without ui', 'undefined',
    EvalIn(NoUI^.Ctx, 'typeof Gittan.commands'));
  AssertEquals('no registerCommand without ui', 'undefined',
    EvalIn(NoUI^.Ctx, 'typeof Gittan.registerCommand'));
  AssertEquals('no alert without ui', 'undefined', EvalIn(NoUI^.Ctx, 'typeof alert'));
  AssertEquals('on always', 'function', EvalIn(NoUI^.Ctx, 'typeof Gittan.on'));
  AssertEquals('commands with ui', 'object', EvalIn(WithUI^.Ctx, 'typeof Gittan.commands'));
  AssertEquals('alert with ui', 'function', EvalIn(WithUI^.Ctx, 'typeof alert'));
end;

procedure TExtEngineTest.TestUnloadClearsRegistry;
begin
  AssertLoaded('loads', LoadResult('bye',
    'Gittan.commands.register({id: "x", title: "X", run: function () {}});' +
    'Gittan.on("repo.opened", function () {});' +
    'Gittan.on("unload", function () { Gittan.alert("bye"); });'));
  AssertEquals('a command', 1, FEngine.Registry.CommandCount);
  AssertEquals('two listeners', 2, FEngine.Registry.ListenerCount);
  FEngine.UnloadExtensions;
  AssertEquals('unload reached the script', 'bye', FHost.Alerts.CommaText);
  AssertEquals('no command', 0, FEngine.Registry.CommandCount);
  AssertEquals('no listener', 0, FEngine.Registry.ListenerCount);
  AssertEquals('no context', 0, FEngine.ExtensionCount);
end;

procedure TExtEngineTest.TestEveryListenerIsCalled;
var
  Msg: string;
begin
  AssertLoaded('first loads', LoadResult('first',
    'Gittan.on("commit.before", function () { Gittan.alert("first"); return "stop"; });'));
  AssertLoaded('second loads', LoadResult('second',
    'Gittan.on("commit.before", function () { Gittan.alert("second"); return "too"; });'));
  AssertFalse('cancelled', FEngine.Fire('commit.before', '{}', Msg));
  AssertEquals('the first reason', 'stop', Msg);
  AssertEquals('both called', 'first,second', FHost.Alerts.CommaText);
end;

{ A listener without data gets what happened, not the content. }
procedure TExtEngineTest.TestPayloadWithoutData;
var
  NoData, WithData: PExtContextInfo;
  Msg: string;
begin
  NoData := Load('nodata', 'var got = function (p) { globalThis.got = JSON.stringify(p); };' +
    ' Gittan.on("commit.after", got); Gittan.on("pull.after", got);',
    PermBaseline);
  AssertLoaded('nodata loads', string(FEngine.ExtExecuteFile(NoData)));
  WithData := Load('withdata', 'Gittan.on("commit.after", function (p) { globalThis.got = JSON.stringify(p); });',
    PermBaseline + [epData]);
  AssertLoaded('withdata loads', string(FEngine.ExtExecuteFile(WithData)));
  FEngine.Fire('commit.after', '{"repo": "/r", "ok": true, "id": "abc", "amend": false, "message": "secret"}', Msg);
  AssertEquals('only what happened', '{"ok":true,"amend":false}', EvalIn(NoData^.Ctx, 'globalThis.got'));
  AssertEquals('everything', '{"repo":"/r","ok":true,"id":"abc","amend":false,"message":"secret"}',
    EvalIn(WithData^.Ctx, 'globalThis.got'));
  FEngine.Fire('pull.after', '{"repo": "/r", "ok": true, "error": "", "submodulesOk": false, "submoduleError": "no"}', Msg);
  AssertEquals('a pull''s submodules', '{"ok":true,"submodulesOk":false}',
    EvalIn(NoData^.Ctx, 'globalThis.got'));
end;

{ @forges keeps an extension to the repositories whose remotes are on
  those forges (GitHub is registered in the tests, testgithub), and to
  the forge view of those forges. }
procedure TExtEngineTest.TestListenerScopedToForges;
const
  OnGitHub = 'remote.origin.url git@github.com:slicke/gittan.git'#10;
  Elsewhere = 'remote.origin.url https://git.example.net/a/b.git'#10;
var
  Info: PExtContextInfo;
begin
  Info := Load('forged', 'Gittan.on("commit.before", function () { return "stopped"; });',
    PermBaseline + [epData]);
  Info^.Forges := ['github'];
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  AssertTrue('a repository on GitHub', FEngine.ExtInScope('forged', '/a', OnGitHub));
  AssertTrue('listens there', FEngine.Listens('commit.before', '/a', OnGitHub));
  AssertFalse('not on another host', FEngine.ExtInScope('forged', '/b', Elsewhere));
  AssertFalse('not without a remote', FEngine.ExtInScope('forged', '/c', ''));
  AssertFalse('nor listens there', FEngine.Listens('commit.before', '/c', ''));
  AssertTrue('the forge view of GitHub', FEngine.ExtForgeInScope('forged', 'GitHub'));
  AssertFalse('of another forge', FEngine.ExtForgeInScope('forged', 'GitLab'));
  AssertFalse('one not loaded', FEngine.ExtForgeInScope('nope', 'GitHub'));
end;

{ A tab and an operation are kept beside a command of the same id, and
  their functions answer through _deliver, a promise's value or its
  error, with the request's seq. }
procedure TExtEngineTest.TestForgeTabsAndBatch;
var
  Info: PExtContextInfo;
  Tabs: TGittanExtCommands;
begin
  Info := Load('forgy',
    'Gittan.commands.register({id: "prs", title: "Mine", where: "forge", run: function () {}});' +
    'Gittan.forgeTabs.register({id: "prs", title: "Old PRs", description: "Stale ones",' +
    '  render: function (c) { return Promise.resolve({rows: [{title: c.forge + "/" + c.login}]}); },' +
    '  action: function (a, row, c) { return a + ":" + row.title; }});' +
    'Gittan.batch.register({id: "b", title: "Count", run: function (c) {' +
    '  if (c.repo === "/bad") throw new Error("boom");' +
    '  if (c.repo === "/loop") { var o = {}; o.self = o; return o; }' +
    '  return c.repo + "!"; }});' +
    'globalThis.typeOk = typeof Gittan._deliver + typeof Gittan.registerBatch +' +
    '  typeof Gittan.registerForgeTab;', PermBaseline + [epExec, epForge]);
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  AssertEquals('deliver and the raw natives out of reach', 'undefinedundefinedundefined',
    EvalIn(Info^.Ctx, 'globalThis.typeOk'));
  AssertEquals('three', 3, FEngine.Registry.CommandCount);
  Tabs := FEngine.Registry.CommandsIn(cwForgeTab);
  AssertEquals('one tab', 1, Length(Tabs));
  AssertEquals('its title', 'Old PRs', Tabs[0].Title);
  AssertEquals('its note', 'Stale ones', Tabs[0].Note);
  AssertEquals('one operation', 1, Length(FEngine.Registry.CommandsIn(cwBatch)));
  AssertEquals('one forge command', 1, Length(FEngine.Registry.CommandsIn(cwForge)));
  AssertEquals('not in the frames'' menu', 0, Length(FEngine.Registry.CommandsIn(cwMenu)));

  AssertTrue('renders', FEngine.RunCommand(TGittanExtRegistry.KindKey('forgy', 'prs', cwForgeTab),
    '{"seq": 7, "kind": "render", "forge": "GitHub", "login": "octo"}'));
  AssertEquals('rendered', '7|forgy|{"value":{"rows":[{"title":"GitHub/octo"}]}}',
    FHost.Delivered.Text.Trim);
  FHost.Delivered.Clear;
  FEngine.RunCommand(TGittanExtRegistry.KindKey('forgy', 'prs', cwForgeTab),
    '{"seq": 8, "kind": "action", "action": "close", "row": {"title": "x"}}');
  AssertEquals('acted', '8|forgy|{"value":"close:x"}', FHost.Delivered.Text.Trim);
  FHost.Delivered.Clear;
  FEngine.RunCommand(TGittanExtRegistry.KindKey('forgy', 'b', cwBatch), '{"seq": 9, "repo": "/r"}');
  FEngine.RunCommand(TGittanExtRegistry.KindKey('forgy', 'b', cwBatch), '{"seq": 10, "repo": "/bad"}');
  AssertEquals('ran', '9|forgy|{"value":"/r!"}', FHost.Delivered[0]);
  AssertEquals('threw', '10|forgy|{"error":"boom"}', FHost.Delivered[1]);
  FEngine.RunCommand(TGittanExtRegistry.KindKey('forgy', 'b', cwBatch), '{"seq": 11, "repo": "/loop"}');
  AssertEquals('an answer that is no JSON still answers', 3, FHost.Delivered.Count);
  AssertTrue('as an error: ' + FHost.Delivered[2],
    Pos('11|forgy|{"error":"The answer is not JSON: ', FHost.Delivered[2]) = 1);

  AssertEquals('the command goes alone', 'true', EvalIn(Info^.Ctx, 'String(Gittan.commands.unregister("prs"))'));
  AssertEquals('the tab stays', 1, Length(FEngine.Registry.CommandsIn(cwForgeTab)));
  AssertEquals('then the tab', 'true', EvalIn(Info^.Ctx, 'String(Gittan.forgeTabs.unregister("prs"))'));
  AssertEquals('the operation stays', 1, FEngine.Registry.CommandCount);
end;

{ A thrown or a last value that cannot be a string leaves nothing pending:
  the next extension's listener still cancels, and loads. }
procedure TExtEngineTest.TestValuesThatCannotBeShown;
var
  Msg: string;
  Info: PExtContextInfo;
begin
  LoadResult('last1', 'var a = Object.create(null); a;');
  AssertLoaded('the next loads', LoadResult('last2', 'Symbol("x");'));
  AssertLoaded('and the next', LoadResult('thrower',
    'Gittan.on("commit.before", function () { throw Symbol("s"); });'));
  AssertLoaded('guard', LoadResult('guard',
    'Gittan.on("commit.before", function () { return "subject too long"; });'));
  FHost.Errors.Clear;
  AssertFalse('the guard is heard', FEngine.Fire('commit.before', '{}', Msg));
  AssertEquals('subject too long', Msg);
  AssertEquals('the throw is reported', 1, FHost.Errors.Count);
  Info := Load('stacker', 'Gittan.on("push.before", function () {' +
    ' var e = new Error("x"); Object.defineProperty(e, "stack",' +
    ' {get: function () { throw 1; }}); throw e; });', PermBaseline);
  AssertLoaded('stacker', string(FEngine.ExtExecuteFile(Info)));
  AssertTrue(FEngine.Fire('push.before', '{}', Msg));
  AssertFalse('nothing pending', JS_HasException(Info^.Ctx));
end;

function TExtEngineTest.BigTask(const ctx: PJSContext; const func: string;
  const params: JSParameters; out res: JSValueVal): boolean;
begin
  res := StringToValueVal(StringOfChar('x', 80 * 1024 * 1024));
  Result := True;
end;

{ A result past the JS heap's limit rejects its promise and leaves no
  error behind. }
procedure TExtEngineTest.TestResultTooLarge;
var
  Info: PExtContextInfo;
  GiveUpAt: QWord;
begin
  {$IFDEF HAIKU}
  Ignore('QuickJS cannot measure its allocations on Haiku');
  {$ENDIF}
  Info := Load('big', '', PermBaseline);
  FEngine.BeginRegistration(Info);
  try
    FEngine.AddPromise('bigTask', @BigTask, 0, 0, True);
  finally
    FEngine.EndRegistration;
  end;
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  EvalIn(Info^.Ctx, 'globalThis.r = ""; bigTask().then(' +
    'function (v) { globalThis.r = "resolved " + typeof v; },' +
    'function (e) { globalThis.r = "rejected " + e; });');
  GiveUpAt := GetTickCount64 + 10000;
  while (EvalIn(Info^.Ctx, 'globalThis.r') = '') and (GetTickCount64 < GiveUpAt) do
  begin
    CheckSynchronize(10);
    FEngine.PumpJobs;
  end;
  AssertEquals('rejected bigTask: the result does not fit in the extension''s memory',
    EvalIn(Info^.Ctx, 'globalThis.r'));
  AssertFalse('nothing pending', JS_HasException(Info^.Ctx));
end;

{ A tab or an operation answers whatever the extension puts in place of
  the built-ins, also with every timer taken. }
procedure TExtEngineTest.TestAnswerOutOfReach;
var
  Info: PExtContextInfo;
begin
  Info := Load('meddler', 'Function.prototype.call = function () { throw 1; };' +
    'JSON.stringify = function () { throw 2; }; globalThis.setTimeout = undefined;' +
    'Promise.prototype.then = function () {}; globalThis.Promise = undefined;' +
    'Gittan.batch.register({id: "b", run: function (c) { return c.repo + "!"; }}); "ok";',
    PermBaseline + [epExec]);
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  FHost.Delivered.Clear;
  FEngine.RunCommand(TGittanExtRegistry.KindKey('meddler', 'b', cwBatch), '{"seq": 1, "repo": "/r"}');
  AssertEquals('1|meddler|{"value":"/r!"}', FHost.Delivered.Text.Trim);
  Info := Load('full', 'Gittan.batch.register({id: "b", run: function (c) { return 1; }});' +
    'try { for (;;) setTimeout(function () {}, 600000); } catch (e) {} "ok";', PermBaseline);
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  FHost.Delivered.Clear;
  FEngine.RunCommand(TGittanExtRegistry.KindKey('full', 'b', cwBatch), '{"seq": 2, "repo": "/r"}');
  AssertEquals('answered', 1, FHost.Delivered.Count);
  AssertTrue(FHost.Delivered[0], Pos('2|full|{"error":', FHost.Delivered[0]) = 1);
  Info := Load('sweeper', 'Gittan.batch.register({id: "b", run: function () {' +
    ' var id = setTimeout(function () {}, 600000);' +
    ' for (var i = 0; i <= id; i++) clearTimeout(i); return new Promise(function () {}); }}); "ok";',
    PermBaseline);
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  FEngine.RunCommand(TGittanExtRegistry.KindKey('sweeper', 'b', cwBatch), '{"seq": 3, "repo": "/r"}');
  AssertEquals('the shim''s timer is left', 1, FEngine.TimersOf(Info^.Ctx));
  { Nor by an id that only the native reads as the shim's. }
  Info := Load('fraction', 'Gittan.batch.register({id: "b", run: function () {' +
    ' var id = setTimeout(function () {}, 600000);' +
    ' for (var i = 0; i <= id; i++) clearTimeout(i + 0.5); return new Promise(function () {}); }}); "ok";',
    PermBaseline);
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  FEngine.RunCommand(TGittanExtRegistry.KindKey('fraction', 'b', cwBatch), '{"seq": 4, "repo": "/r"}');
  AssertEquals('left', 1, FEngine.TimersOf(Info^.Ctx));
  Info := Load('parser', 'JSON.parse = function () { return null; };' +
    'Gittan.batch.register({id: "b", run: function (c) { return c.repo; }}); "ok";', PermBaseline + [epExec]);
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  FHost.Delivered.Clear;
  FEngine.RunCommand(TGittanExtRegistry.KindKey('parser', 'b', cwBatch), '{"seq": 5, "repo": "/r"}');
  AssertEquals('5|parser|{"value":"/r"}', FHost.Delivered.Text.Trim);
  AssertFalse('nothing threw', JS_HasException(Info^.Ctx));
end;

{ The unload hook behind a getter that throws the second time, or at
  once: nothing is left pending for another extension's load. }
procedure TExtEngineTest.TestUnloadGetter;
var
  Info: PExtContextInfo;
begin
  AssertLoaded('loads', LoadResult('getter', 'var n = 0; Object.defineProperty(globalThis,' +
    ' "unloadCallback", { get() { if (n++) throw new Error("x"); return function () {}; } }); "ok";'));
  AssertLoaded('loads', LoadResult('thrower', 'Object.defineProperty(globalThis,' +
    ' "unloadCallback", { get() { throw new Error("y"); } }); "ok";'));
  FEngine.UnloadExtensions;
  Info := Load('after', 'globalThis.v = Gittan.commands ? 1 : 0; "ok";', PermBaseline);
  AssertFalse('nothing pending', JS_HasException(Info^.Ctx));
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
end;

{ alert and confirm from a job that an unload listener queued. }
procedure TExtEngineTest.TestDialogsWhileUnloading;
begin
  FHost.ConfirmAnswer := True;
  AssertLoaded('loads', LoadResult('bye', 'Gittan.on("unload", function () {' +
    ' Promise.resolve().then(function () { Gittan.alert("saved"); Gittan.confirm("sure?"); }); }); "ok";'));
  FHost.Alerts.Clear;
  FHost.Errors.Clear;
  FEngine.UnloadExtensions;
  AssertEquals('saved,confirm:sure?', FHost.Alerts.CommaText);
  AssertEquals('bye', FHost.AlertNames[FHost.AlertNames.Count - 1]);
  AssertEquals(0, FHost.Errors.Count);
end;

{ A command whose id looks like a tab's or an operation's key is found
  apart from them: each kind has its mark. }
{ The timers run from the engine's tick: a timeout once, an interval
  until it clears itself from its own callback, and no more than
  MaxTimersPerContext at once, where each had a thread of its own. }
procedure TExtEngineTest.TestTimers;
var
  Info: PExtContextInfo;
  GiveUpAt: QWord;
begin
  Info := Load('timers', 'globalThis.t = 0; setTimeout(function (a) { globalThis.t = a; }, 0, 7);' +
    'globalThis.n = 0; var id = setInterval(function () { if (++globalThis.n === 3) clearInterval(id); }, 1);' +
    'globalThis.never = 0; clearTimeout(setTimeout(function () { globalThis.never = 1; }, 0));' +
    'try { for (var i = 0; i < 2000; i++) setTimeout(function () {}, 600000); globalThis.cap = "none"; }' +
    ' catch (e) { globalThis.cap = String(e); } "loaded";', PermBaseline);
  AssertLoaded('timers', string(FEngine.ExtExecuteFile(Info)));
  AssertEquals('not before a tick', '0', EvalIn(Info^.Ctx, 'String(globalThis.t)'));
  AssertTrue(EvalIn(Info^.Ctx, 'globalThis.cap'),
    Pos('More than 1000 timers', EvalIn(Info^.Ctx, 'globalThis.cap')) > 0);
  GiveUpAt := GetTickCount64 + 5000;
  while (EvalIn(Info^.Ctx, 'String(globalThis.t === 7 && globalThis.n === 3)') <> 'true') and
    (GetTickCount64 < GiveUpAt) do
  begin
    Sleep(5);
    FEngine.OnJSTimer(nil);
  end;
  AssertEquals('the timeout ran with its argument', '7', EvalIn(Info^.Ctx, 'String(globalThis.t)'));
  AssertEquals('the interval ran three times', '3', EvalIn(Info^.Ctx, 'String(globalThis.n)'));
  Sleep(20);
  FEngine.OnJSTimer(nil);
  FEngine.OnJSTimer(nil);
  AssertEquals('and was cleared', '3', EvalIn(Info^.Ctx, 'String(globalThis.n)'));
  AssertEquals('a cleared timeout never runs', '0', EvalIn(Info^.Ctx, 'String(globalThis.never)'));  { Set and cleared at once: freed when it is safe, at the top level at
    the next set; inside a timer's callback they wait, and count. }
  Info := Load('churn', 'for (var i = 0; i < 5000; i++) clearTimeout(setTimeout(function () {}, 600000));' +
    'globalThis.inner = "";' +
    'setTimeout(function () { try { for (var j = 0; j < 2000; j++)' +
    ' clearTimeout(setTimeout(function () {}, 600000)); globalThis.inner = "none"; }' +
    ' catch (e) { globalThis.inner = String(e); } }, 0); "loaded";', PermBaseline);
  AssertLoaded('churn', string(FEngine.ExtExecuteFile(Info)));
  GiveUpAt := GetTickCount64 + 5000;
  while (EvalIn(Info^.Ctx, 'globalThis.inner') = '') and (GetTickCount64 < GiveUpAt) do
  begin
    Sleep(5);
    FEngine.OnJSTimer(nil);
  end;
  AssertTrue(EvalIn(Info^.Ctx, 'globalThis.inner'),
    Pos('More than 1000 timers', EvalIn(Info^.Ctx, 'globalThis.inner')) > 0);
  { A timer that throws is reported under its extension's name. }
  FHost.Errors.Clear;
  Info := Load('ticker', 'setTimeout(function () { throw new Error("tick failed"); }, 0);',
    PermBaseline);
  AssertLoaded('ticker', string(FEngine.ExtExecuteFile(Info)));
  GiveUpAt := GetTickCount64 + 5000;
  while (FHost.Errors.Count = 0) and (GetTickCount64 < GiveUpAt) do
  begin
    Sleep(5);
    FEngine.OnJSTimer(nil);
  end;
  AssertEquals('the throw reported', 1, FHost.Errors.Count);
  AssertTrue(FHost.Errors[0], (Pos('ticker', FHost.Errors[0]) > 0) and
    (Pos('tick failed', FHost.Errors[0]) > 0));
end;

{ An exception raised while a native read its argument (a toString that
  throws) or while the engine read a listener's answer (a getter of
  cancel that throws) was left pending on the context, and the next call
  into it failed with an error it never raised. The native's is thrown
  where it was called; the getter's cancels nothing and is cleared. }
procedure TExtEngineTest.TestNoExceptionLeftPending;
var
  Info: PExtContextInfo;
  Msg: string;
begin
  Info := Load('pending', 'try { alert({toString: function () { throw new Error("ts"); }});' +
    ' globalThis.r = "no throw"; } catch (e) { globalThis.r = e.message; }' +
    'Gittan.on("commit.before", function () {' +
    ' return {get cancel() { throw new Error("getter"); }}; }); "loaded";', PermBaseline);
  AssertLoaded('pending', string(FEngine.ExtExecuteFile(Info)));
  AssertEquals('thrown where alert was called', 'ts', EvalIn(Info^.Ctx, 'globalThis.r'));
  AssertEquals('the next call is clean', '2', EvalIn(Info^.Ctx, 'String(1 + 1)'));
  AssertTrue('a getter that throws cancels nothing', FEngine.Fire('commit.before', '{}', Msg));
  AssertEquals('and leaves the context clean', '3', EvalIn(Info^.Ctx, 'String(1 + 2)'));
end;

procedure TExtEngineTest.TestCommandKeysApart;
var
  Info: PExtContextInfo;
begin
  Info := Load('keyed',
    'globalThis.ran = "";' +
    'Gittan.commands.register({id: "tab:x", title: "T", run: function () { globalThis.ran += "c"; }});' +
    'Gittan.commands.register({id: "batch:y", title: "B", run: function () { globalThis.ran += "d"; }});' +
    'Gittan.forgeTabs.register({id: "x", title: "X", render: function () { globalThis.ran += "t"; return {rows: []}; }});' +
    'Gittan.batch.register({id: "y", title: "Y", run: function () { globalThis.ran += "b"; return 1; }});',
    PermBaseline);
  AssertLoaded('loads', string(FEngine.ExtExecuteFile(Info)));
  AssertEquals('four', 4, FEngine.Registry.CommandCount);
  FEngine.RunCommand(TGittanExtRegistry.CommandKey('keyed', 'tab:x'), '{}');
  FEngine.RunCommand(TGittanExtRegistry.KindKey('keyed', 'x', cwForgeTab), '{"seq": 1, "kind": "render"}');
  FEngine.RunCommand(TGittanExtRegistry.CommandKey('keyed', 'batch:y'), '{}');
  FEngine.RunCommand(TGittanExtRegistry.KindKey('keyed', 'y', cwBatch), '{"seq": 2, "repo": "/r"}');
  AssertEquals('each its own', 'ctdb', EvalIn(Info^.Ctx, 'globalThis.ran'));
end;

{ A TypeError of an extension whose @perms leaves something out says
  so, in a command's error and in an unhandled rejection, which names
  the extension; another error, and an extension that leaves nothing
  out, are reported as they are. }
procedure TExtEngineTest.TestUnaskedHint;
var
  Info, Plain: PExtContextInfo;
  First: string;
begin
  Info := Load('journal', 'Gittan.commands.register({id: "c", title: "C", run: function () {' +
    ' Gittan.fs.readText("~/x"); }});' +
    'Gittan.commands.register({id: "d", title: "D", run: function () { throw new Error("own"); }});' +
    'async function later() { await null; Gittan.fs.readText("~/x"); } later(); "loaded";',
    PermBaseline);
  Info^.Unasked := 'Gittan.fs needs fs';
  FHost.Alerts.Clear;
  FHost.AlertNames.Clear;
  AssertLoaded('journal', string(FEngine.ExtExecuteFile(Info)));
  FEngine.OnJSTimer(nil);
  AssertTrue('the rejection: ' + FHost.Alerts.Text, Pos('Gittan.fs needs fs', FHost.Alerts.Text) > 0);
  AssertEquals('names the extension', 'journal', FHost.AlertNames[FHost.AlertNames.Count - 1]);
  FHost.Errors.Clear;
  FEngine.RunCommand(TGittanExtRegistry.CommandKey('journal', 'c'), '{}');
  First := FHost.Errors[0] + #10;
  First := Copy(First, 1, Pos(#10, First) - 1);
  AssertTrue('the command, on its first line: ' + FHost.Errors.Text,
    Pos('Gittan.fs needs fs', First) > 0);
  FHost.Errors.Clear;
  FEngine.RunCommand(TGittanExtRegistry.CommandKey('journal', 'd'), '{}');
  AssertTrue('its own error', Pos('own', FHost.Errors.Text) > 0);
  AssertEquals('without the hint', 0, Pos('@perms', FHost.Errors.Text));
  Plain := Load('plain2', 'Gittan.commands.register({id: "c", title: "C", run: function () {' +
    ' Gittan.fs.readText("~/x"); }}); "loaded";', PermBaseline);
  AssertLoaded('plain2', string(FEngine.ExtExecuteFile(Plain)));
  FHost.Errors.Clear;
  FEngine.RunCommand(TGittanExtRegistry.CommandKey('plain2', 'c'), '{}');
  AssertTrue('a TypeError still', Pos('TypeError', FHost.Errors.Text) > 0);
  AssertEquals('nothing left out, no hint', 0, Pos('@perms', FHost.Errors.Text));
end;

initialization
  RegisterTest(TExtEngineTest);

finalization
  TGittanExtEngine.ReleaseInstance;

end.
