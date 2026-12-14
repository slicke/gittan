unit gittan.theme;

{** Dark mode support for Gittan.

  This unit tells whether the desktop theme is dark and adapts the colors
  Gittan sets itself: the editor palette and the lexer text colors, which
  the lexer collection tuned for a white background. The native controls
  follow the theme on their own on Cocoa and GTK 3, and on Windows through
  MetaDarkStyle. }

{$mode objfpc}{$H+}

interface

uses
  Graphics;

type
  {** The colors that tell an addition from a deletion: the text, gutter
    strip and counts (Added, Deleted), a changed line's background (Row),
    a changed word's on top of it (Word), and a line left out of the
    commit (LeftOut); beside them the warning's amber (Warning: a pending
    check, a tag), which sits between ok and error and must stay apart
    from both, and the Markdown preview's bar of a changed block
    (Changed). }
  TDiffTones = record
    Added, Deleted, Warning, Changed: TColor;
    AddedRow, DeletedRow: TColor;
    AddedWord, DeletedWord: TColor;
    LeftOutAdded, LeftOutDeleted: TColor;
  end;

var
  {** Whether DiffTones gives blue and orange in place of green and red,
    which red-green color blindness (the commonest) cannot tell apart;
    the settings' ColorBlind, set by the app as it reads them and by the
    settings dialog's OK. }
  ColorBlindTones: boolean = False;

{** The diff's colors for a dark (ADark) or light background, green and
  red, or blue and orange while ColorBlindTones is set. }
function DiffTones(ADark: boolean): TDiffTones;
{** As DiffTones, with blue and orange when AColorBlind, whatever
  ColorBlindTones is: for the settings' preview of the switch. }
function DiffTones(ADark, AColorBlind: boolean): TDiffTones;

{** True when the desktop theme is dark, as ThemeServices.IsDarkTheme
  tells: the appearance on Cocoa, how dark the system colors are
  elsewhere. On Windows it is what MetaDarkStyle decided at startup
  (Gittan.lpr), which does not follow a later change, so the editor and
  what Gittan draws stay as dark as the native controls until a restart. }
function IsDarkMode: boolean;

{** Perceived brightness of an RGB value, 0 to 255. }
function ColorLuminance(C: TColor): double;

{** AColor lightened until it reads on a dark background. Black becomes
  clNone so the editor's own text color applies; a color that is already
  bright is returned as is. System colors are not RGB and are left alone. }
function LightenForDark(AColor: TColor): TColor;

{** AFrom moved AWeight of the way to ATo, 0 to 1, channel by channel;
  system colors are resolved first. }
function MixColor(AFrom, ATo: TColor; AWeight: double): TColor;

{** AValue, a length in pixels at 96 DPI, at the screen's DPI, for the
  controls that paint themselves: their text comes in the scaled font,
  so their rows, margins and icons have to grow with it. Cocoa reports
  96 whatever the display, so this is AValue on macOS and at 100 %. }
function Px(AValue: integer): integer;

implementation

uses
  {$IFDEF LCLWin32}uDarkStyleParams,{$ENDIF}
  LCLType, Themes, Forms;

{ Black and the lexers' other dark colors are blended toward white until
  they reach this brightness. The editor's dark text color sits at 224, so
  the result stays a little dimmer than plain text. }
const
  DarkTextLuminance = 170;

function ColorLuminance(C: TColor): double;
begin
  Result := (C and $FF) * 0.3 + ((C shr 8) and $FF) * 0.59 +
    ((C shr 16) and $FF) * 0.11;
end;

function IsDarkMode: boolean;
begin
  {$IFDEF LCLWin32}
  Result := IsDarkModeEnabled;
  {$ELSE}
  Result := ThemeServices.IsDarkTheme;
  {$ENDIF}
end;

{ Every channel is moved the same fraction of its way to 255. Luminance is
  linear in the channels, so the fraction that lands exactly on the target
  brightness is known without iterating. }
function LightenForDark(AColor: TColor): TColor;
var
  Lum, K: double;

  function Up(Channel: byte): byte;
  begin
    Result := Round(Channel + (255 - Channel) * K);
  end;

begin
  Result := AColor;
  if (AColor = clNone) or (AColor = clDefault) or
    ((AColor and SYS_COLOR_BASE) <> 0) then
    Exit;
  if AColor = clBlack then
    Exit(clNone);
  Lum := ColorLuminance(AColor);
  if Lum >= DarkTextLuminance then
    Exit;
  K := (DarkTextLuminance - Lum) / (255 - Lum);
  Result := RGBToColor(Up(Red(AColor)), Up(Green(AColor)), Up(Blue(AColor)));
end;

function MixColor(AFrom, ATo: TColor; AWeight: double): TColor;
var
  f, t: longint;
begin
  f := ColorToRGB(AFrom);
  t := ColorToRGB(ATo);
  Result := RGBToColor(Round(Red(f) + (Red(t) - Red(f)) * AWeight),
    Round(Green(f) + (Green(t) - Green(f)) * AWeight),
    Round(Blue(f) + (Blue(t) - Blue(f)) * AWeight));
end;

function DiffTones(ADark: boolean): TDiffTones;
begin
  Result := DiffTones(ADark, ColorBlindTones);
end;

function DiffTones(ADark, AColorBlind: boolean): TDiffTones;
begin
  if AColorBlind then
    { GitHub's colors for protanopia and deuteranopia; the warning a
      yellow on dark and a magenta on light, since an amber lies too close
      to the orange there (a light yellow on white cannot be read). }
    if ADark then
    begin
      Result.Added := RGBToColor(88, 166, 255);
      Result.Deleted := RGBToColor(240, 136, 62);
      Result.Warning := RGBToColor(252, 204, 0);
      Result.Changed := Result.Warning;
      Result.AddedRow := RGBToColor(28, 45, 68);
      Result.DeletedRow := RGBToColor(66, 44, 28);
      Result.AddedWord := RGBToColor(36, 78, 128);
      Result.DeletedWord := RGBToColor(124, 70, 34);
      Result.LeftOutAdded := RGBToColor(37, 41, 47);
      Result.LeftOutDeleted := RGBToColor(47, 41, 37);
    end
    else
    begin
      Result.Added := RGBToColor(9, 105, 218);
      Result.Deleted := RGBToColor(188, 76, 0);
      Result.Warning := RGBToColor(130, 40, 140);
      Result.Changed := Result.Warning;
      Result.AddedRow := RGBToColor(221, 244, 255);
      Result.DeletedRow := RGBToColor(255, 241, 229);
      Result.AddedWord := RGBToColor(182, 227, 255);
      Result.DeletedWord := RGBToColor(255, 216, 181);
      Result.LeftOutAdded := RGBToColor(240, 244, 248);
      Result.LeftOutDeleted := RGBToColor(248, 244, 240);
    end
  else if ADark then
  begin
    Result.Added := RGBToColor(63, 185, 80);
    Result.Deleted := RGBToColor(248, 81, 73);
    Result.Warning := RGBToColor(227, 179, 65);
    Result.Changed := RGBToColor(210, 153, 34);
    Result.AddedRow := RGBToColor(32, 52, 37);
    Result.DeletedRow := RGBToColor(66, 38, 38);
    Result.AddedWord := RGBToColor(38, 98, 54);
    Result.DeletedWord := RGBToColor(124, 52, 52);
    Result.LeftOutAdded := RGBToColor(38, 43, 39);
    Result.LeftOutDeleted := RGBToColor(47, 39, 39);
  end
  else
  begin
    Result.Added := RGBToColor(26, 127, 55);
    Result.Deleted := RGBToColor(207, 34, 46);
    Result.Warning := RGBToColor(154, 103, 0);
    Result.Changed := RGBToColor(154, 103, 0);
    Result.AddedRow := RGBToColor(218, 251, 225);
    Result.DeletedRow := RGBToColor(255, 235, 233);
    Result.AddedWord := RGBToColor(171, 242, 188);
    Result.DeletedWord := RGBToColor(255, 196, 194);
    Result.LeftOutAdded := RGBToColor(240, 245, 241);
    Result.LeftOutDeleted := RGBToColor(248, 242, 241);
  end;
end;

function Px(AValue: integer): integer;
begin
  Result := MulDiv(AValue, Screen.PixelsPerInch, 96);
end;

end.
