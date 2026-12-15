{** Whether the desktop asks for less motion: what a control that
  animates reads before it moves anything, and shows the end state at
  once instead.

  Cocoa: Reduce motion in the accessibility settings
  (accessibilityDisplayShouldReduceMotion of NSWorkspace). Windows:
  "Animation effects" off (SPI_GETCLIENTAREAANIMATION). GTK 3:
  gtk-enable-animations off, which GNOME's Reduce Animation and KDE's
  animation speed set. Qt and the others: never. }
unit gittan.motion;

{$mode objfpc}{$H+}
{$IFDEF LCLCocoa}
{$modeswitch objectivec1}
{$ENDIF}

interface

{** True when the desktop asks for no animation. Read anew each time,
  so a change of the setting applies from the next animation on. }
function ReduceMotion: boolean;

implementation

{$IFDEF LCLCocoa}
uses
  CocoaAll;

type
  { 10.12's, not in FPC's headers. }
  NSWorkspaceMotion = objccategory external (NSWorkspace)
    function accessibilityDisplayShouldReduceMotion: objcbool;
      message 'accessibilityDisplayShouldReduceMotion';
  end;

function ReduceMotion: boolean;
var
  W: NSWorkspace;
begin
  W := NSWorkspace.sharedWorkspace;
  Result := W.respondsToSelector(objcselector('accessibilityDisplayShouldReduceMotion')) and
    W.accessibilityDisplayShouldReduceMotion;
end;
{$ELSE}
{$IFDEF LCLWin32}
uses
  Windows;

const
  SPI_GETCLIENTAREAANIMATION = $1042;

function ReduceMotion: boolean;
var
  On: BOOL;
begin
  On := True;
  Result := SystemParametersInfo(SPI_GETCLIENTAREAANIMATION, 0, @On, 0) and not On;
end;
{$ELSE}
{$IFDEF LCLGtk3}
uses
  LazGtk3, LazGObject2, LazGLib2;

function ReduceMotion: boolean;
var
  Settings: PGtkSettings;
  On: gboolean;
begin
  Result := False;
  Settings := gtk_settings_get_default;
  if Settings = nil then
    Exit;
  On := True;
  g_object_get(PGObject(Settings), 'gtk-enable-animations', [@On, nil]);
  Result := not On;
end;
{$ELSE}
function ReduceMotion: boolean;
begin
  Result := False;
end;
{$ENDIF}
{$ENDIF}
{$ENDIF}

end.
