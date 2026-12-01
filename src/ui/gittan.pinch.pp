{ A pinch on the trackpad (macOS).

  The LCL's Cocoa widgetset passes no magnify events on: its views leave
  magnifyWithEvent: to NSResponder, which hands the event up the
  responder chain to the window, where it ends. So the window's class
  gets the method (class_addMethod, which leaves the class alone when
  it has one already) and calls a procedure with the event's
  magnification; what is under the mouse is for that procedure to find.

  The unit uses CocoaAll alone; uwindow keeps it behind LCLCocoa, so the
  other widgetsets never see it. }
unit gittan.pinch;

{$mode objfpc}{$H+}
{$modeswitch objectivec1}

interface

type
  {** One event of a pinch: AMagnification is the change since the last
    one (0.1 for a tenth larger, negative for smaller), ABegan is true on
    the first event of a gesture. }
  TPinchProc = procedure(AMagnification: double; ABegan: boolean);

{** Sends the pinches on the window of the form whose handle is AHandle
  to AProc, the one procedure for every window. }
procedure InstallPinch(AHandle: PtrUInt; AProc: TPinchProc);

implementation

uses
  CocoaAll;

var
  PinchProc: TPinchProc;

procedure WindowMagnify(self: id; _cmd: SEL; event: NSEvent); cdecl;
begin
  if Assigned(PinchProc) then
    PinchProc(event.magnification, event.phase and NSEventPhaseBegan <> 0);
end;

procedure InstallPinch(AHandle: PtrUInt; AProc: TPinchProc);
var
  Win: NSWindow;
begin
  PinchProc := AProc;
  if AHandle = 0 then
    Exit;
  Win := NSView(AHandle).window;
  if Win = nil then
    Exit;
  class_addMethod(object_getClass(Win), sel_registerName('magnifyWithEvent:'),
    IMP(@WindowMagnify), 'v@:@');
end;

end.
