{** A notice from the system, for what ended while Gittan was in the
  background: a fetch, pull, push or clone that was done or failed.

  Cocoa: UNUserNotificationCenter, the permission asked for once
  (OsNotifyPrepare, when the first such job is shown, so the system's
  question comes while the user waits for it) and the notice dropped when
  it was refused; a click on it brings Gittan forward, as the system does
  for an application's notice. It needs Gittan to run as an application
  (an identity LaunchServices knows), which the binary started on its
  own does not have: then nothing. Windows: a toast through PowerShell
  (there is no toast without an application id of its own, which Gittan
  has not registered), and the taskbar button flashes until Gittan is
  brought forward. Linux and the BSDs: notify-send, else gdbus to the
  desktop's notification service. Haiku and the others: nothing.

  Trndi's way (trndi.native.mac, .win, .linux), cut down to the one kind
  of notice. }
unit gittan.osnotify;

{$mode objfpc}{$H+}
{$IFDEF LCLCocoa}
{$modeswitch objectivec1}
{$linkframework UserNotifications}
{$ENDIF}

interface

{** Whether another application is in front of Gittan, or none of
  Gittan's windows has the focus. }
function AppInBackground: boolean;

{** Asks the system, once, whether Gittan may show notices: where it asks
  (macOS) the question comes now, not with the first notice, which it
  would drop. }
procedure OsNotifyPrepare;

{** Shows ATitle and ABody as a notice of the system. }
procedure OsNotify(const ATitle, ABody: string);

implementation

uses
  {$IFDEF LCLCocoa}CocoaAll,{$ENDIF}
  {$IFDEF WINDOWS}Windows, base64,{$ENDIF}
  {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}Process, FileUtil, gittan.git,{$ENDIF}
  Classes, SysUtils, Forms;

{$IF DEFINED(LCLCocoa)}
const
  ObjCLib = '/usr/lib/libobjc.A.dylib';
  BLOCK_IS_GLOBAL = 1 shl 28;
  { UNAuthorizationOptionBadge, Sound and Alert. }
  AuthOptions = 7;

type
  TObjCBlockLiteral = record
    isa: Pointer;
    flags: longint;
    reserved: longint;
    invoke: Pointer;
    descriptor: Pointer;
  end;
  TObjCBlockDescriptor = record
    reserved: NativeUInt;
    size: NativeUInt;
  end;

function objc_msgSend0(obj: id; sel: SEL): id; cdecl; external ObjCLib name 'objc_msgSend';
function objc_msgSend1(obj: id; sel: SEL; p1: id): id; cdecl; external ObjCLib name 'objc_msgSend';
function objc_msgSend2(obj: id; sel: SEL; p1, p2: id): id; cdecl; external ObjCLib name 'objc_msgSend';
function objc_msgSend3(obj: id; sel: SEL; p1, p2, p3: id): id; cdecl; external ObjCLib name 'objc_msgSend';
function objc_msgSend_uint_id(obj: id; sel: SEL; p1: NativeUInt; p2: Pointer): id; cdecl;
  external ObjCLib name 'objc_msgSend';

var
  { The class object of a block that captures nothing (the Blocks ABI). }
  _NSConcreteGlobalBlock: array[0..31] of Pointer; cvar; external;
  Asked, Refused: boolean;
  AuthBlockDesc: TObjCBlockDescriptor;
  AuthBlock: TObjCBlockLiteral;
  HasIdentity: integer = -1;

{ void (^)(BOOL granted, NSError *error), after the block itself; on a
  queue of the framework's, where a store of a boolean is all it does. }
procedure AuthDone({%H-}ABlock: Pointer; AGranted: boolean; {%H-}AError: id); cdecl;
begin
  Refused := not AGranted;
end;

{ The notification center traps (no exception a Pascal handler takes)
  when LaunchServices does not know the process: a binary started on its
  own, not as Gittan.app, which NSRunningApplication tells. }
function Identity: boolean;
begin
  if HasIdentity < 0 then
  begin
    HasIdentity := 0;
    if (NSBundle.mainBundle.bundleIdentifier <> nil) and
      (NSRunningApplication.currentApplication.bundleIdentifier <> nil) then
      HasIdentity := 1;
  end;
  Result := HasIdentity = 1;
end;

function Center: id;
var
  UN: id;
begin
  Result := nil;
  if not Identity then
    Exit;
  UN := objc_getClass('UNUserNotificationCenter');
  if UN <> nil then
    Result := objc_msgSend0(UN, sel_registerName('currentNotificationCenter'));
end;

function AppInBackground: boolean;
begin
  Result := not NSApp.isActive;
end;

procedure OsNotifyPrepare;
var
  C: id;
begin
  if Asked then
    Exit;
  Asked := True;
  C := Center;
  if C = nil then
    Exit;
  { The handler is declared nonnull, and the framework calls it. }
  AuthBlockDesc.reserved := 0;
  AuthBlockDesc.size := SizeOf(TObjCBlockLiteral);
  AuthBlock.isa := @_NSConcreteGlobalBlock;
  AuthBlock.flags := BLOCK_IS_GLOBAL;
  AuthBlock.reserved := 0;
  AuthBlock.invoke := CodePointer(@AuthDone);
  AuthBlock.descriptor := @AuthBlockDesc;
  objc_msgSend_uint_id(C, sel_registerName('requestAuthorizationWithOptions:completionHandler:'),
    AuthOptions, @AuthBlock);
end;

var
  NoticeCount: QWord = 0;

procedure OsNotify(const ATitle, ABody: string);
var
  C, Content, Request: id;
begin
  OsNotifyPrepare;
  C := Center;
  if (C = nil) or Refused then
    Exit;
  Content := objc_msgSend0(objc_getClass('UNMutableNotificationContent'), sel_registerName('new'));
  if Content = nil then
    Exit;
  { As UTF-8: NSSTR reads the system's encoding. Autoreleased. }
  objc_msgSend1(Content, sel_registerName('setTitle:'),
    NSString.stringWithUTF8String(PChar(ATitle)));
  objc_msgSend1(Content, sel_registerName('setBody:'),
    NSString.stringWithUTF8String(PChar(ABody)));
  { A new identifier each time: one notice does not take another's place,
    also of two tabs' jobs that end in the same millisecond. }
  Inc(NoticeCount);
  Request := objc_msgSend3(objc_getClass('UNNotificationRequest'),
    sel_registerName('requestWithIdentifier:content:trigger:'),
    NSString.stringWithUTF8String(PChar('gittan.' + IntToStr(GetTickCount64) + '.' +
    IntToStr(NoticeCount))), Content, nil);
  objc_msgSend2(C, sel_registerName('addNotificationRequest:withCompletionHandler:'),
    Request, nil);
  { Made with new; the request keeps its own. }
  objc_msgSend0(Content, sel_registerName('release'));
end;

{$ELSEIF DEFINED(WINDOWS)}

function AppInBackground: boolean;
var
  Pid: DWORD;
begin
  Pid := 0;
  GetWindowThreadProcessId(GetForegroundWindow, @Pid);
  Result := Pid <> GetCurrentProcessId;
end;

procedure OsNotifyPrepare;
begin
end;

{ A PowerShell string literal of S. }
function PSQuote(const S: unicodestring): unicodestring;
var
  Q: widechar;
begin
  { PowerShell takes the curly quotes for ' as well. }
  Result := S;
  for Q in [#$2018, #$2019, #$201A, #$201B] do
    Result := UnicodeStringReplace(Result, Q, '''', [rfReplaceAll]);
  Result := '''' + UnicodeStringReplace(Result, '''', '''''', [rfReplaceAll]) + '''';
end;

procedure OsNotify(const ATitle, ABody: string);
var
  Script, CommandLine, SysDir, Exe: unicodestring;
  Bytes: ansistring;
  SI: STARTUPINFOW;
  PI: PROCESS_INFORMATION;
  Info: FLASHWINFO;
begin
  { The taskbar button, until Gittan is in front again. }
  if Assigned(Application.MainForm) and Application.MainForm.HandleAllocated then
  begin
    FillChar(Info, SizeOf(Info), 0);
    Info.cbSize := SizeOf(Info);
    Info.hwnd := Application.MainForm.Handle;
    Info.dwFlags := FLASHW_TRAY or FLASHW_TIMERNOFG;
    FlashWindowEx(@Info);
  end;
  Script :=
    '$ErrorActionPreference = ''Stop''; try { ' +
    '[void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType=WindowsRuntime]; ' +
    '[void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType=WindowsRuntime]; ' +
    '$xml = New-Object Windows.Data.Xml.Dom.XmlDocument; ' +
    '$toast = $xml.CreateElement(''toast''); $visual = $xml.CreateElement(''visual''); ' +
    '$binding = $xml.CreateElement(''binding''); $binding.SetAttribute(''template'', ''ToastGeneric''); ' +
    '$t1 = $xml.CreateElement(''text''); $t2 = $xml.CreateElement(''text''); ' +
    '[void]$t1.AppendChild($xml.CreateTextNode(' + PSQuote(unicodestring(ATitle)) + ')); ' +
    '[void]$t2.AppendChild($xml.CreateTextNode(' + PSQuote(unicodestring(ABody)) + ')); ' +
    '[void]$binding.AppendChild($t1); [void]$binding.AppendChild($t2); ' +
    '[void]$visual.AppendChild($binding); [void]$toast.AppendChild($visual); [void]$xml.AppendChild($toast); ' +
    '$app = ''{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe''; ' +
    '[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($app).Show(' +
    '[Windows.UI.Notifications.ToastNotification]::new($xml)) } catch { }';
  { -EncodedCommand (UTF-16LE in base64): no quoting of the command line
    that a quote in the title could break out of. }
  SetLength(Bytes, Length(Script) * SizeOf(WideChar));
  if Bytes <> '' then
    Move(Script[1], Bytes[1], Length(Bytes));
  { By its whole path: a bare name is looked for in the current folder
    first, which may be a repository's. }
  SetLength(SysDir, MAX_PATH);
  SetLength(SysDir, GetSystemDirectoryW(PWideChar(SysDir), MAX_PATH));
  if (SysDir = '') or (Length(SysDir) >= MAX_PATH) then
    Exit;
  Exe := SysDir + '\WindowsPowerShell\v1.0\powershell.exe';
  CommandLine := '"' + Exe + '" -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand ' +
    unicodestring(EncodeStringBase64(Bytes));
  UniqueString(CommandLine);
  FillChar(SI, SizeOf(SI), 0);
  SI.cb := SizeOf(SI);
  SI.dwFlags := STARTF_USESHOWWINDOW;
  SI.wShowWindow := SW_HIDE;
  if CreateProcessW(PWideChar(Exe), PWideChar(CommandLine), nil, nil, False, CREATE_NO_WINDOW,
    nil, nil, SI, PI) then
  begin
    CloseHandle(PI.hThread);
    CloseHandle(PI.hProcess);
  end;
end;

{$ELSEIF DEFINED(UNIX) AND NOT DEFINED(DARWIN) AND NOT DEFINED(HAIKU)}

function AppInBackground: boolean;
begin
  Result := not Application.Active;
end;

procedure OsNotifyPrepare;
begin
end;

{ A GVariant text literal of S, for gdbus. }
function GVariantString(const S: string): string;
begin
  Result := '"' + StringReplace(StringReplace(S, '\', '\\', [rfReplaceAll]), '"', '\"',
    [rfReplaceAll]) + '"';
end;

{ Waits for the process on a thread of its own, so it leaves no zombie
  and Gittan does not wait for it. }
procedure Reap(AData: Pointer);
begin
  try
    TProcess(AData).WaitOnExit;
  finally
    TProcess(AData).Free;
  end;
end;

procedure Detached(const AExe: string; const AArgs: array of string);
var
  P: TProcess;
  S: string;
begin
  P := TProcess.Create(nil);
  P.Executable := AExe;
  for S in AArgs do
    P.Parameters.Add(S);
  P.Options := [poNoConsole];
  try
    SpawnProcess(P);
  except
    { Nothing to show it with. }
    P.Free;
    Exit;
  end;
  TThread.ExecuteInThread(@Reap, P);
end;

{ The body of a notification is a little HTML to the desktops (the
  title is not): a <T> in it would be taken for a tag and left out. }
function BodyMarkup(const S: string): string;
begin
  Result := StringReplace(S, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
end;

procedure OsNotify(const ATitle, ABody: string);
var
  Exe: string;
begin
  Exe := FindDefaultExecutablePath('notify-send');
  if Exe <> '' then
  begin
    Detached(Exe, ['--app-name=Gittan', '--icon=gittan', '--', ATitle, BodyMarkup(ABody)]);
    Exit;
  end;
  Exe := FindDefaultExecutablePath('gdbus');
  if Exe <> '' then
    Detached(Exe, ['call', '--session', '--dest', 'org.freedesktop.Notifications',
      '--object-path', '/org/freedesktop/Notifications',
      '--method', 'org.freedesktop.Notifications.Notify',
      '"Gittan"', '0', '"gittan"', GVariantString(ATitle), GVariantString(BodyMarkup(ABody)),
      { The type before it: a bare -1 would be read as an option. }
      '[]', '{}', 'int32 -1']);
end;

{$ELSE}

function AppInBackground: boolean;
begin
  Result := not Application.Active;
end;

procedure OsNotifyPrepare;
begin
end;

procedure OsNotify(const ATitle, ABody: string);
begin
end;
{$ENDIF}

end.
