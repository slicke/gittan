{** How far a fetch, pull, push or clone has come, in the Dock as well as
  in the notice, so it is in view while Gittan is in the background.

  Cocoa: the Dock tile gets a view of its own while one runs, the
  application's icon with a bar along its bottom (an NSProgressIndicator
  over an NSImageView), and its plain icon back once all are done; the
  badge, should there be one, is drawn over either. A job is known by its
  owner (the frame), so the windows share the tile: it shows the one that
  has come least far. A job done fills the bar for a moment before the
  icon comes back; one given up takes it away at once. Elsewhere: nothing. }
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

{$IFDEF LCLCocoa}
uses
  Classes, SysUtils, Math, ExtCtrls, CocoaAll;

type
  TDockJob = record
    Owner: TObject;
    Value: single;
  end;

  { The timer's handler, which has to be a method. }
  TDockTile = class
  private
    FJobs: array of TDockJob;
    FView: NSImageView;
    FBar: NSProgressIndicator;
    FTimer: TTimer;
    procedure Show;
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

{ At quitting, when the Dock takes its tile back itself: the views are
  left to the process's end. }
destructor TDockTile.Destroy;
begin
  FreeAndNil(FTimer);
  inherited Destroy;
end;

function TDockTile.IndexOf(AOwner: TObject): integer;
begin
  for Result := 0 to High(FJobs) do
    if FJobs[Result].Owner = AOwner then
      Exit;
  Result := -1;
end;

procedure TDockTile.Show;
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
  if NSApp.dockTile.contentView <> NSView(FView) then
  begin
    { Read anew: the icon may have changed since. }
    FView.setImage(NSApp.applicationIconImage);
    NSApp.dockTile.setContentView(FView);
  end;
end;

procedure TDockTile.Hide;
begin
  if Assigned(FTimer) then
    FTimer.Enabled := False;
  NSApp.dockTile.setContentView(nil);
  NSApp.dockTile.display;
end;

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
  Show;
  FBar.setDoubleValue(Least * 100);
  NSApp.dockTile.display;
end;

procedure TDockTile.Finish;
begin
  if not Assigned(FView) then
    Exit;
  FBar.setDoubleValue(100);
  NSApp.dockTile.display;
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
