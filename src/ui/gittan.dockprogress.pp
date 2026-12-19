{** How far a fetch, pull, push or clone has come, in the Dock (macOS) or
  on the taskbar button (Windows) as well as in the notice, so it is in
  view while Gittan is in the background.

  A job is known by its owner (the frame), so the frames share the one
  icon: it shows the job that has come least far. A job done fills the
  bar for a moment before the plain icon comes back; one given up takes
  it away at once.

  Cocoa: the Dock tile gets a view of its own while one runs, the
  application's icon with a bar along its bottom (an NSProgressIndicator
  over an NSImageView), and its plain icon back once all are done; the
  badge, should there be one, is drawn over either (Trndi's way,
  trndi.native.mac). Windows: ITaskbarList3 on the main window's button,
  as Explorer draws a copy's progress (Trndi's winutils.wintaskbar).
  Elsewhere: nothing. }
unit gittan.dockprogress;

{$mode objfpc}{$H+}
{$IFDEF LCLCocoa}
{$modeswitch objectivec1}
{$ENDIF}

interface

{** AOwner's job has come AValue of the way, from 0 to 1, or -1 while
  that is not known (a hook, a connection): the bar then stands at its
  start. It never goes back for an owner. }
procedure DockProgressSet(AOwner: TObject; AValue: single);

{** AOwner's job is over: AOk fills the bar for a moment when it was the
  last, else the plain icon comes back at once. Nothing for an owner
  with no job in the Dock. }
procedure DockProgressDone(AOwner: TObject; AOk: boolean);

implementation

{$IF DEFINED(LCLCocoa) OR DEFINED(WINDOWS)}
uses
  {$IFDEF LCLCocoa}CocoaAll,{$ENDIF}
  {$IFDEF WINDOWS}Windows, ComObj, Forms,{$ENDIF}
  Classes, SysUtils, Math, ExtCtrls;

{$IFDEF WINDOWS}
const
  CLSID_TaskbarList: TGUID = '{56FDF344-FD6D-11d0-958A-006097C9A090}';
  TBPF_NOPROGRESS = 0;
  TBPF_NORMAL = 2;

type
  { The calls before SetProgressState are only there for their places
    in the table. }
  ITaskbarList3 = interface(IUnknown)
    ['{EA1AFB91-9E28-4B86-90E9-9E9F8A5EEFAF}']
    function HrInit: HRESULT; stdcall;
    function AddTab(hwnd: HWND): HRESULT; stdcall;
    function DeleteTab(hwnd: HWND): HRESULT; stdcall;
    function ActivateTab(hwnd: HWND): HRESULT; stdcall;
    function SetActiveAlt(hwnd: HWND): HRESULT; stdcall;
    function MarkFullscreenWindow(hwnd: HWND; fFullscreen: BOOL): HRESULT; stdcall;
    function SetProgressValue(hwnd: HWND; ullCompleted, ullTotal: ULONGLONG): HRESULT; stdcall;
    function SetProgressState(hwnd: HWND; tbpFlags: DWORD): HRESULT; stdcall;
  end;
{$ENDIF}

type
  TDockJob = record
    Owner: TObject;
    Value: single;
  end;

  { The timer's handler, which has to be a method. }
  TDockTile = class
  private
    FJobs: array of TDockJob;
    FTimer: TTimer;
    FShown: boolean;
    {$IFDEF LCLCocoa}
    FView: NSImageView;
    FBar: NSProgressIndicator;
    {$ENDIF}
    {$IFDEF WINDOWS}
    FTaskbar: ITaskbarList3;
    FTried: boolean;
    function Taskbar(out AWnd: HWND): boolean;
    {$ENDIF}
    procedure Paint(AValue: single);
    procedure Hide;
    procedure TimerFired(Sender: TObject);
  public
    destructor Destroy; override;
    function IndexOf(AOwner: TObject): integer;
    procedure Update;
    procedure Finish;
  end;

const
  { How long a full bar stands before the plain icon comes back, in
    milliseconds. }
  FinishHold = 600;
  { Where the bar stands while how far is not known. }
  StartValue = 0.03;

var
  Tile: TDockTile;

{ At quitting, when the Dock and the taskbar take the icon back
  themselves: the views and the interface are left to the process's end. }
destructor TDockTile.Destroy;
begin
  FreeAndNil(FTimer);
  {$IFDEF WINDOWS}
  Pointer(FTaskbar) := nil;
  {$ENDIF}
  inherited Destroy;
end;

function TDockTile.IndexOf(AOwner: TObject): integer;
begin
  for Result := 0 to High(FJobs) do
    if FJobs[Result].Owner = AOwner then
      Exit;
  Result := -1;
end;

{$IFDEF LCLCocoa}
procedure TDockTile.Paint(AValue: single);
var
  Size: NSSize;
begin
  if not Assigned(FView) then
  begin
    Size := NSApp.dockTile.size;
    FView := NSImageView.alloc.initWithFrame(NSMakeRect(0, 0, Size.width, Size.height));
    FBar := NSProgressIndicator.alloc.initWithFrame(NSMakeRect(Size.width * 0.12,
      Size.height * 0.06, Size.width * 0.76, Size.height * 0.14));
    FBar.setStyle(NSProgressIndicatorBarStyle);
    FBar.setIndeterminate(False);
    FBar.setMinValue(0);
    FBar.setMaxValue(100);
    FView.addSubview(FBar);
  end;
  if not FShown then
  begin
    { Read anew: the icon may have changed since. }
    FView.setImage(NSApp.applicationIconImage);
    NSApp.dockTile.setContentView(FView);
    FShown := True;
  end;
  FBar.setDoubleValue(AValue * 100);
  NSApp.dockTile.display;
end;

procedure TDockTile.Hide;
begin
  if Assigned(FTimer) then
    FTimer.Enabled := False;
  if not FShown then
    Exit;
  FShown := False;
  NSApp.dockTile.setContentView(nil);
  NSApp.dockTile.display;
end;
{$ENDIF}

{$IFDEF WINDOWS}
{ The taskbar's interface and the main window's handle, False while
  either is not there (no taskbar before Windows 7, no window yet). }
function TDockTile.Taskbar(out AWnd: HWND): boolean;
begin
  AWnd := 0;
  if (FTaskbar = nil) and not FTried then
  begin
    FTried := True;
    try
      FTaskbar := CreateComObject(CLSID_TaskbarList) as ITaskbarList3;
      if Failed(FTaskbar.HrInit) then
        FTaskbar := nil;
    except
      FTaskbar := nil;
    end;
  end;
  if Assigned(Application.MainForm) and Application.MainForm.HandleAllocated then
    AWnd := Application.MainForm.Handle;
  Result := (FTaskbar <> nil) and (AWnd <> 0);
end;

procedure TDockTile.Paint(AValue: single);
var
  Wnd: HWND;
begin
  if not Taskbar(Wnd) then
    Exit;
  if not FShown then
  begin
    FTaskbar.SetProgressState(Wnd, TBPF_NORMAL);
    FShown := True;
  end;
  FTaskbar.SetProgressValue(Wnd, Round(AValue * 1000), 1000);
end;

procedure TDockTile.Hide;
var
  Wnd: HWND;
begin
  if Assigned(FTimer) then
    FTimer.Enabled := False;
  if not FShown then
    Exit;
  FShown := False;
  if Taskbar(Wnd) then
    FTaskbar.SetProgressState(Wnd, TBPF_NOPROGRESS);
end;
{$ENDIF}

{ The bar at the job that has come least far. }
procedure TDockTile.Update;
var
  Least: single;
  i: integer;
begin
  if Length(FJobs) = 0 then
    Exit;
  if Assigned(FTimer) then
    FTimer.Enabled := False;
  Least := 1;
  for i := 0 to High(FJobs) do
    Least := Min(Least, Max(FJobs[i].Value, StartValue));
  Paint(Least);
end;

procedure TDockTile.Finish;
begin
  if not FShown then
    Exit;
  Paint(1);
  if not Assigned(FTimer) then
  begin
    FTimer := TTimer.Create(nil);
    FTimer.Enabled := False;
    FTimer.Interval := FinishHold;
    FTimer.OnTimer := @TimerFired;
  end;
  FTimer.Enabled := True;
end;

procedure TDockTile.TimerFired(Sender: TObject);
begin
  if Length(FJobs) = 0 then
    Hide
  else
    FTimer.Enabled := False;
end;

procedure DockProgressSet(AOwner: TObject; AValue: single);
var
  i: integer;
begin
  if Tile = nil then
    Tile := TDockTile.Create;
  i := Tile.IndexOf(AOwner);
  if i < 0 then
  begin
    i := Length(Tile.FJobs);
    SetLength(Tile.FJobs, i + 1);
    Tile.FJobs[i].Owner := AOwner;
    Tile.FJobs[i].Value := -1;
  end;
  Tile.FJobs[i].Value := Max(Tile.FJobs[i].Value, Min(AValue, 1));
  Tile.Update;
end;

procedure DockProgressDone(AOwner: TObject; AOk: boolean);
var
  i: integer;
begin
  if Tile = nil then
    Exit;
  i := Tile.IndexOf(AOwner);
  if i < 0 then
    Exit;
  Delete(Tile.FJobs, i, 1);
  if Length(Tile.FJobs) > 0 then
    Tile.Update
  else if AOk then
    Tile.Finish
  else
    Tile.Hide;
end;

finalization
  FreeAndNil(Tile);
{$ELSE}

procedure DockProgressSet(AOwner: TObject; AValue: single);
begin
end;

procedure DockProgressDone(AOwner: TObject; AOk: boolean);
begin
end;
{$ENDIF}

end.
