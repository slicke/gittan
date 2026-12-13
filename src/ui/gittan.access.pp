{ What a screen reader is told about a control the program draws itself.

  A control drawn on a TCustomControl is a blank view to VoiceOver: no
  role, no name, nothing to press. The LCL has AccessibleRole and
  AccessibleName on TControl, but its Cocoa widgetset does nothing with
  them, so such a control implements IGittanAccessible and calls
  AccessAttach once its handle is made (CreateWnd), and AccessChanged
  when what it says changes.

  A control is told as its items, AccessCount of them. For now one item
  is supported, which is the control itself: its role, its name, its
  help and a press. More than one item, each with its rectangle (the
  status bar's pills, the side navigator's rows), is the next step.

  On Cocoa the view the widgetset makes for a TCustomControl, a
  TCocoaCustomControlWithBaseInputClient inside a scroll view inside a
  scroll host, gets the class TGittanAccessView, a subclass with no
  fields of its own that answers AppKit's accessibility questions from
  the control. Changing the class of a live object is safe as the
  subclass adds no fields; a view of any other class is left alone. A
  press is queued, so that AppKit's call returns before a click that
  runs a dialog's loop; every press is kept, in order, and one of a
  control behind an open modal form is refused, when it comes and again
  as it runs.

  The LCL's views also hid the whole window from a screen reader: each
  scroll host told no children. At startup the unit lends the LCL's
  scroll views, manual scroll views and custom controls the children
  they lack, and makes the scroll host no element of its own, so that
  each control is not a scroll area (FixTree). On the other widgetsets
  both calls do nothing yet. See spec/accessibility.md. }
unit gittan.access;

{$mode objfpc}{$H+}
{$IFDEF LCLCocoa}
{$modeswitch objectivec1}
{$ENDIF}

interface

uses
  Classes, SysUtils, Controls;

type
  TGittanAccessRole = (garButton, garCheckBox, garRadioButton, garText);

  TGittanAccessItem = record
    Role: TGittanAccessRole;
    {** What is read out first: a button's caption. }
    Name: string;
    {** Read after a pause: what the control's hint says. }
    Help: string;
    {** False for one that takes no press; read as "dimmed". }
    Enabled: boolean;
    {** A check box's tick, a radio button's choice. }
    Checked: boolean;
    {** What a text holds, read after its name: a terminal's screen. }
    Value: string;
  end;

  IGittanAccessible = interface
    ['{6B0E2E9A-3C41-4F7A-9D55-2A1C8E4F0B17}']
    function AccessCount: integer;
    function AccessItem(AIndex: integer): TGittanAccessItem;
    {** Does what a click on the item does; False when it cannot. }
    function AccessPress(AIndex: integer): boolean;
  end;

{** Lets the screen reader ask AControl, which implements
  IGittanAccessible, about itself. Called after its handle is made. }
procedure AccessAttach(AControl: TWinControl);
{** Tells the screen reader that what AControl says has changed. }
procedure AccessChanged(AControl: TWinControl);

implementation

{$IFDEF LCLCocoa}
uses
  Forms, CocoaAll, CocoaPrivate, CocoaCustomControl, CocoaScrolling;

function object_getClass(AObj: id): Pointer; cdecl; external name 'object_getClass';
function object_setClass(AObj: id; AClass: Pointer): Pointer; cdecl;
  external name 'object_setClass';

type
  TGittanAccessView = objcclass(TCocoaCustomControlWithBaseInputClient)
  public
    function isAccessibilityElement: ObjCBOOL; override;
    function accessibilityRole: NSString; override;
    function accessibilityLabel: NSString; override;
    function accessibilityHelp: NSString; override;
    function accessibilityValue: id; override;
    function isAccessibilityEnabled: ObjCBOOL; override;
    function accessibilityPerformPress: ObjCBOOL; override;
    function accessibilityChildren: NSArray; override;
    function accessibilityHitTest(point: NSPoint): id; override;
    function accessibilityFocusedUIElement: id; override;
  end;

type
  { Never made: their methods are put into the LCL's classes (FixTree). }
  TGittanAXViewDonor = objcclass(NSView)
    function accessibilityChildren: NSArray; override;
  end;

  TGittanAXScrollDonor = objcclass(NSScrollView)
    function accessibilityChildren: NSArray; override;
    function isAccessibilityElement: ObjCBOOL; override;
  end;

function TGittanAXViewDonor.accessibilityChildren: NSArray;
begin
  Result := NSAccessibilityUnignoredChildren(subviews);
end;

function TGittanAXScrollDonor.accessibilityChildren: NSArray;
begin
  if documentView = nil then
    Result := nil
  else
    Result := NSAccessibilityUnignoredChildren(NSArray.arrayWithObject(documentView));
end;

function TGittanAXScrollDonor.isAccessibilityElement: ObjCBOOL;
begin
  Result := False;
end;

{ Gives AClass ADonor's method ASel, unless AClass has one of its own. }
procedure Lend(AClass, ADonor: pobjc_class; const ASel: string);
var
  S: SEL;
  M: Method;
begin
  S := sel_registerName(PChar(ASel));
  M := class_getInstanceMethod(ADonor, S);
  class_addMethod(AClass, S, method_getImplementation(M), method_getTypeEncoding(M));
end;

procedure FixTree;
begin
  Lend(TCocoaScrollView.classClass, TGittanAXScrollDonor.classClass, 'accessibilityChildren');
  Lend(TCocoaManualScrollHost.classClass, TGittanAXScrollDonor.classClass, 'isAccessibilityElement');
  Lend(TCocoaManualScrollView.classClass, TGittanAXViewDonor.classClass, 'accessibilityChildren');
  Lend(TCocoaCustomControl.classClass, TGittanAXViewDonor.classClass, 'accessibilityChildren');
end;

type
  TPendingPress = record
    { nil once the control is freed. }
    Control: TWinControl;
    Index: integer;
  end;

  { Presses later, so that the screen reader's call returns before a
    click that runs a dialog's loop. Each press is kept and run in turn,
    so a second one before the first ran loses neither. }
  TPresser = class(TComponent)
  private
    FPending: array of TPendingPress;
    procedure Run(AData: PtrInt);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    procedure Press(AControl: TWinControl; AIndex: integer);
  end;

var
  Presser: TPresser;

{ Whether a modal form other than AControl's own is open: the modal loop
  runs queued calls, and a press of a control behind the dialog (Commit
  in the main window) would start what the dialog is to come before. The
  topmost modal form is the first in Screen's order (ShowModal moves it
  to the front), so a press inside a dialog shown over another dialog
  still counts. }
function BehindModal(AControl: TControl): boolean;
var
  i: integer;
  F: TCustomForm;
begin
  for i := 0 to Screen.CustomFormCount - 1 do
  begin
    F := Screen.CustomForms[i];
    if fsModal in F.FormState then
      Exit(F <> GetParentForm(AControl));
  end;
  Result := False;
end;

procedure TPresser.Press(AControl: TWinControl; AIndex: integer);
begin
  SetLength(FPending, Length(FPending) + 1);
  FPending[High(FPending)].Control := AControl;
  FPending[High(FPending)].Index := AIndex;
  AControl.FreeNotification(Self);
  Application.QueueAsyncCall(@Run, 0);
end;

{ Runs the first press waiting; one call is queued per press. }
procedure TPresser.Run(AData: PtrInt);
var
  P: TPendingPress;
  i: integer;
  Again: boolean;
  Intf: IGittanAccessible;
begin
  if Length(FPending) = 0 then
    Exit;
  P := FPending[0];
  for i := 1 to High(FPending) do
    FPending[i - 1] := FPending[i];
  SetLength(FPending, Length(FPending) - 1);
  if P.Control = nil then
    Exit;
  Again := False;
  for i := 0 to High(FPending) do
    Again := Again or (FPending[i].Control = P.Control);
  if not Again then
    P.Control.RemoveFreeNotification(Self);
  { Asked again as the press runs: a dialog may have opened since. }
  if BehindModal(P.Control) then
    Exit;
  if Supports(P.Control, IGittanAccessible, Intf) then
    Intf.AccessPress(P.Index);
end;

procedure TPresser.Notification(AComponent: TComponent; Operation: TOperation);
var
  i: integer;
begin
  inherited Notification(AComponent, Operation);
  if Operation = opRemove then
    for i := 0 to High(FPending) do
      if FPending[i].Control = AComponent then
        FPending[i].Control := nil;
end;

function NS(const S: string): NSString;
begin
  Result := NSString.stringWithUTF8String(PChar(S));
end;

{ The control behind AView, when it has one item to tell; nil else. }
function AccessOf(AView: NSView; out AItem: TGittanAccessItem): IGittanAccessible;
var
  Owner: TObject;
begin
  Result := nil;
  AItem := Default(TGittanAccessItem);
  Owner := AView.lclGetTarget;
  if not (Owner is TWinControl) or
    not Supports(Owner, IGittanAccessible, Result) then
    Exit(nil);
  if Result.AccessCount <> 1 then
    Exit(nil);
  AItem := Result.AccessItem(0);
end;

function TGittanAccessView.isAccessibilityElement: ObjCBOOL;
var
  Item: TGittanAccessItem;
begin
  Result := AccessOf(Self, Item) <> nil;
end;

function TGittanAccessView.accessibilityRole: NSString;
var
  Item: TGittanAccessItem;
begin
  if AccessOf(Self, Item) = nil then
    Exit(inherited accessibilityRole);
  case Item.Role of
    garButton: Result := NSAccessibilityButtonRole;
    garCheckBox: Result := NSAccessibilityCheckBoxRole;
    garRadioButton: Result := NSAccessibilityRadioButtonRole;
    else
      Result := NSAccessibilityStaticTextRole;
  end;
end;

function TGittanAccessView.accessibilityLabel: NSString;
var
  Item: TGittanAccessItem;
begin
  if AccessOf(Self, Item) = nil then
    Exit(inherited accessibilityLabel);
  Result := NS(Item.Name);
end;

function TGittanAccessView.accessibilityHelp: NSString;
var
  Item: TGittanAccessItem;
begin
  if AccessOf(Self, Item) = nil then
    Exit(inherited accessibilityHelp);
  if Item.Help = '' then
    Result := nil
  else
    Result := NS(Item.Help);
end;

function TGittanAccessView.accessibilityValue: id;
var
  Item: TGittanAccessItem;
begin
  if AccessOf(Self, Item) = nil then
    Exit(inherited accessibilityValue);
  if Item.Role in [garCheckBox, garRadioButton] then
    Result := NSNumber.numberWithInt(Ord(Item.Checked))
  else if (Item.Role = garText) and (Item.Value <> '') then
    Result := NS(Item.Value)
  else
    Result := nil;
end;

function TGittanAccessView.isAccessibilityEnabled: ObjCBOOL;
var
  Item: TGittanAccessItem;
begin
  if AccessOf(Self, Item) = nil then
    Exit(inherited isAccessibilityEnabled);
  Result := Item.Enabled;
end;

function TGittanAccessView.accessibilityPerformPress: ObjCBOOL;
var
  Item: TGittanAccessItem;
  Intf: IGittanAccessible;
begin
  Intf := AccessOf(Self, Item);
  if Intf = nil then
    Exit(inherited accessibilityPerformPress);
  Result := Item.Enabled and not BehindModal(TWinControl(lclGetTarget));
  if Result then
    Presser.Press(TWinControl(lclGetTarget), 0);
end;

function TGittanAccessView.accessibilityChildren: NSArray;
var
  Item: TGittanAccessItem;
begin
  if AccessOf(Self, Item) = nil then
    Result := inherited accessibilityChildren
  else
    Result := nil;
end;

{ NSControl, which the LCL's view is, asks its cell, and it has none. }
function TGittanAccessView.accessibilityHitTest(point: NSPoint): id;
var
  Item: TGittanAccessItem;
begin
  if AccessOf(Self, Item) = nil then
    Result := inherited accessibilityHitTest(point)
  else
    Result := Self;
end;

function TGittanAccessView.accessibilityFocusedUIElement: id;
var
  Item: TGittanAccessItem;
begin
  if AccessOf(Self, Item) = nil then
    Result := inherited accessibilityFocusedUIElement
  else
    Result := Self;
end;

{ The view that draws: the scroll host's document's document. }
function DrawnView(AControl: TWinControl): NSView;
var
  V: NSView;
  Depth: integer;
begin
  Result := nil;
  if not AControl.HandleAllocated then
    Exit;
  V := NSView(AControl.Handle);
  for Depth := 1 to 3 do
  begin
    if V = nil then
      Exit;
    if V.isKindOfClass(TCocoaCustomControl) then
      Exit(V);
    V := V.lclContentView;
  end;
end;

procedure AccessAttach(AControl: TWinControl);
var
  V: NSView;
begin
  V := DrawnView(AControl);
  if (V <> nil) and
    (object_getClass(V) = Pointer(TCocoaCustomControlWithBaseInputClient.classClass)) then
    object_setClass(V, TGittanAccessView.classClass);
end;

procedure AccessChanged(AControl: TWinControl);
var
  V: NSView;
begin
  V := DrawnView(AControl);
  if (V <> nil) and V.isKindOfClass(TGittanAccessView) then
    NSAccessibilityPostNotification(V, NSAccessibilityTitleChangedNotification);
end;

initialization
  Presser := TPresser.Create(nil);
  FixTree;

finalization
  Application.RemoveAsyncCalls(Presser);
  Presser.Free;

{$ELSE}

procedure AccessAttach(AControl: TWinControl);
begin
end;

procedure AccessChanged(AControl: TWinControl);
begin
end;

{$ENDIF}

end.
