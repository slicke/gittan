unit gittan.syntaxthemes;

{** The syntax themes Gittan can color code with.

  CudaText names its theme styles (Id, IdKeyword, String, Comment, ...) and
  every lexer's .cuda-lexmap maps the lexer's own style names to them, so
  one palette colors all lexers alike. A theme here does not list those
  styles one by one: each style plays a role (keyword, string, comment,
  type, ...), and a theme gives a color per role for a light and a dark
  editor, plus the roles it shows in bold or italics. The text role is
  always NoColor, which leaves the editor's text color in place. The
  background styles (BracketBG, SectionBG1, ...) are not listed: Gittan
  paints no style backgrounds, so the themes only color text.

  The unit has no LCL dependency, so the tests can use it. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

const
  {** A role color that leaves the editor's text color in place. }
  NoColor = $FFFFFFFF;

type
  TThemeFontStyle = (tfsBold, tfsItalic, tfsStrikeOut);
  TThemeFontStyles = set of TThemeFontStyle;

  TThemeRole = (trText, trVariable, trType, trFunction, trConstant, trKeyword,
    trControl, trError, trString, trRegex, trComment, trPreproc, trNumber,
    trValue, trTagBound, trTag, trAttribute);
  TThemeRoles = set of TThemeRole;
  {** $RRGGBB per role. }
  TThemeRoleColors = array[TThemeRole] of cardinal;

  {** The appearances a theme is made for. A theme of one side (a VS Code
    theme is light or dark) leaves the other to the default theme. }
  TThemeSide = (tsBoth, tsLight, tsDark);

  TSyntaxTheme = record
    Name: string;
    Light, Dark: TThemeRoleColors;
    Bold, Italic: TThemeRoles;
    Side: TThemeSide;
    {** For a theme added before its colors were read (a VS Code theme),
      what SyntaxThemeLoader reads them from when the theme is first
      used; '' once read, and for Gittan's own. }
    Source: string;
    {** The roles struck through (a VS Code theme's strikethrough); last,
      so the built-in themes, which have none, leave it out. }
    StrikeOut: TThemeRoles;
  end;

  {** Reads the colors of ATheme from its Source, keeping its name and
    side; false when there are none. }
  TSyntaxThemeLoader = function(var ATheme: TSyntaxTheme): boolean;

const
  {** The theme a fresh install and an unknown name get: VS Code. }
  DefaultSyntaxTheme = 0;

  { Role order: Text, Variable, Type, Function, Constant, Keyword, Control,
    Error, String, Regex, Comment, Preproc, Number, Value, TagBound, Tag,
    Attribute. }
  BuiltinSyntaxThemes: array[0..5] of TSyntaxTheme = (
    { VS Code's Light+ and Dark+ token colors. }
    (Name: 'VS Code';
     Light: (NoColor, $001080, $267F99, $795E26, $0070C1, $0000FF, $AF00DB,
       $CD3131, $A31515, $811F3F, $008000, $AF00DB, $098658, $0451A5,
       $800000, $800000, $E50000);
     Dark: (NoColor, $9CDCFE, $4EC9B0, $DCDCAA, $4FC1FF, $569CD6, $C586C0,
       $F44747, $CE9178, $D16969, $6A9955, $C586C0, $B5CEA8, $CE9178,
       $808080, $569CD6, $9CDCFE);
     Bold: []; Italic: []; Side: tsBoth),
    { RAD Studio's default editor colors: reserved words bold navy,
      comments green italics, strings and numbers blue, directives teal,
      identifiers plain. The dark side carries the same scheme over to a
      dark background. }
    (Name: 'Delphi';
     Light: (NoColor, NoColor, NoColor, NoColor, NoColor, $000080, $000080,
       $FF0000, $0000FF, $0000FF, $008000, $008080, $0000FF, $0000FF,
       $000080, $000080, $800000);
     Dark: (NoColor, NoColor, NoColor, NoColor, NoColor, $9DB8F0, $9DB8F0,
       $FF6B6B, $5FA8FF, $5FA8FF, $6CBF6C, $4EC9C9, $5FA8FF, $5FA8FF,
       $9DB8F0, $9DB8F0, $E5A07A);
     Bold: [trKeyword, trControl]; Italic: [trComment]; Side: tsBoth),
    { GitHub's Primer colors, as on github.com in light and dark mode. }
    (Name: 'GitHub';
     Light: (NoColor, $953800, $953800, $8250DF, $0550AE, $CF222E, $CF222E,
       $82071E, $0A3069, $116329, $6E7781, $CF222E, $0550AE, $0A3069,
       NoColor, $116329, $0550AE);
     Dark: (NoColor, $FFA657, $FFA657, $D2A8FF, $79C0FF, $FF7B72, $FF7B72,
       $FFA198, $A5D6FF, $7EE787, $8B949E, $FF7B72, $79C0FF, $A5D6FF,
       NoColor, $7EE787, $79C0FF);
     Bold: []; Italic: []; Side: tsBoth),
    { Ethan Schoonover's Solarized: the same accent colors on either side,
      the comments in the base tone meant for the background. }
    (Name: 'Solarized';
     Light: (NoColor, $268BD2, $B58900, $268BD2, $2AA198, $859900, $859900,
       $DC322F, $2AA198, $DC322F, $93A1A1, $CB4B16, $D33682, $2AA198,
       NoColor, $268BD2, $B58900);
     Dark: (NoColor, $268BD2, $B58900, $268BD2, $2AA198, $859900, $859900,
       $DC322F, $2AA198, $DC322F, $586E75, $CB4B16, $D33682, $2AA198,
       NoColor, $268BD2, $B58900);
     Bold: []; Italic: [trComment]; Side: tsBoth),
    { Xcode's Default (Light) and Default (Dark). }
    (Name: 'Xcode';
     Light: (NoColor, $326D74, $0B4F79, $326D74, $6C36A9, $9B2393, $9B2393,
       $C41A16, $C41A16, $C41A16, $5D6C79, $643820, $1C00CF, $1C00CF,
       NoColor, $9B2393, $815F03);
     Dark: (NoColor, $67B7A4, $5DD8FF, $67B7A4, $A167E6, $FC5FA3, $FC5FA3,
       $FF8170, $FC6A5D, $FC6A5D, $6C7986, $FD8F3F, $D0BF69, $D0BF69,
       NoColor, $FC5FA3, $BF8555);
     Bold: [trKeyword, trControl]; Italic: []; Side: tsBoth),
    { Gittan's own, the colors of its identity (spec/icon.md) on the
      icon's dark blue and on white. Every role has a color of its own
      kind, since the lexers use them all (Python's keywords and YAML's
      keys are Id1, a variable): blue keywords, violet control flow, sky
      variables, teal types, amber function names over paler amber
      strings, coral numbers and constants, pink regular expressions,
      grey comments in italics. Red and green are left to the diff; only
      an error is red. }
    (Name: 'Gittan';
     Light: (NoColor, $0A70A8, $00736B, $A86400, $C23B14, $1F5FD0, $7A3FC8,
       $D22B3A, $70500E, $A83279, $5E6A82, $7A3FC8, $C23B14, $C23B14,
       $5E6A82, $1F5FD0, $00736B);
     Dark: (NoColor, $9FD0FF, $5FD4C8, $FFB02E, $FF9E7A, $7AA7FF, $C49BFF,
       $FF4B58, $EED08A, $F2A0C8, $8C98AF, $C49BFF, $FF9E7A, $FF9E7A,
       $8C98AF, $7AA7FF, $5FD4C8);
     Bold: []; Italic: [trComment]; Side: tsBoth)
  );

  {** How many of SyntaxThemes are Gittan's own; the rest were added. }
  BuiltinThemeCount = Length(BuiltinSyntaxThemes);

var
  {** Every theme: BuiltinSyntaxThemes, then those AddSyntaxTheme added
    (VS Code's, gittan.vscodethemes). }
  SyntaxThemes: array of TSyntaxTheme;
  {** What reads a theme with a Source (gittan.vscodethemes sets it). }
  SyntaxThemeLoader: TSyntaxThemeLoader = nil;

{** Whether ATheme is made for a dark (ADark) or a light editor: a theme
  of the other side shows the default theme's colors there, so the menu
  and the settings grey it out. }
function SyntaxThemeFits(ATheme: integer; ADark: boolean): boolean;

{** Adds ATheme to SyntaxThemes and returns its index, or -1 when a
  theme of that name is there already. }
function AddSyntaxTheme(const ATheme: TSyntaxTheme): integer;

{** The index of the theme with this name (case ignored), or -1. }
function FindSyntaxTheme(const AName: string): integer;

{** The color ($RRGGBB, or NoColor) and font style ATheme gives the
  CudaText theme style AStyleName on a dark or a light editor. False when
  the style is not one the themes color; the lexer then keeps its own. A
  theme made for the other appearance (Side) answers with the default
  theme's colors. }
function SyntaxThemeStyle(ATheme: integer; const AStyleName: string;
  ADark: boolean; out AColor: cardinal; out AStyle: TThemeFontStyles): boolean;

implementation

type
  TStyleRole = record
    Name: string;
    Role: TThemeRole;
    Style: TThemeFontStyles;
  end;

const
  { Every CudaText theme style that colors text, with its role. The Text*
    styles carry their own font style on top of the role's. }
  StyleRoles: array[0..34] of TStyleRole = (
    (Name: 'Id'; Role: trText; Style: []),
    (Name: 'Id1'; Role: trVariable; Style: []),
    (Name: 'Id2'; Role: trType; Style: []),
    (Name: 'Id3'; Role: trFunction; Style: []),
    (Name: 'Id4'; Role: trConstant; Style: []),
    (Name: 'IdKeyword'; Role: trKeyword; Style: []),
    (Name: 'IdVar'; Role: trVariable; Style: []),
    (Name: 'IdBad'; Role: trError; Style: []),
    (Name: 'String'; Role: trString; Style: []),
    (Name: 'String2'; Role: trRegex; Style: []),
    (Name: 'String3'; Role: trString; Style: []),
    (Name: 'Symbol'; Role: trText; Style: []),
    (Name: 'Symbol2'; Role: trControl; Style: []),
    (Name: 'SymbolBad'; Role: trError; Style: []),
    (Name: 'Comment'; Role: trComment; Style: []),
    (Name: 'Comment2'; Role: trPreproc; Style: []),
    (Name: 'CommentDoc'; Role: trComment; Style: []),
    (Name: 'Number'; Role: trNumber; Style: []),
    (Name: 'Label'; Role: trFunction; Style: []),
    (Name: 'Color'; Role: trValue; Style: []),
    (Name: 'TagBound'; Role: trTagBound; Style: []),
    (Name: 'TagId'; Role: trTag; Style: []),
    (Name: 'TagIdBad'; Role: trError; Style: []),
    (Name: 'TagProp'; Role: trAttribute; Style: []),
    (Name: 'TagPropBad'; Role: trError; Style: []),
    (Name: 'TagInclude'; Role: trPreproc; Style: []),
    (Name: 'SeparLine'; Role: trText; Style: []),
    (Name: 'TextBold'; Role: trText; Style: [tfsBold]),
    (Name: 'TextItalic'; Role: trText; Style: [tfsItalic]),
    (Name: 'TextBoldItalic'; Role: trText; Style: [tfsBold, tfsItalic]),
    (Name: 'TextCross'; Role: trText; Style: [tfsStrikeOut]),
    (Name: 'TextCrossBold'; Role: trText; Style: [tfsStrikeOut, tfsBold]),
    (Name: 'TextCrossItalic'; Role: trText; Style: [tfsStrikeOut, tfsItalic]),
    (Name: 'TextCrossBoldItalic'; Role: trText;
      Style: [tfsStrikeOut, tfsBold, tfsItalic]),
    (Name: 'Keyword'; Role: trKeyword; Style: [])
  );

function FindSyntaxTheme(const AName: string): integer;
begin
  for Result := 0 to High(SyntaxThemes) do
    if SameText(SyntaxThemes[Result].Name, AName) then
      Exit;
  Result := -1;
end;

function SyntaxThemeFits(ATheme: integer; ADark: boolean): boolean;
begin
  if (ATheme < 0) or (ATheme > High(SyntaxThemes)) then
    Exit(False);
  case SyntaxThemes[ATheme].Side of
    tsLight: Result := not ADark;
    tsDark: Result := ADark;
    else
      Result := True;
  end;
end;

function AddSyntaxTheme(const ATheme: TSyntaxTheme): integer;
begin
  if FindSyntaxTheme(ATheme.Name) >= 0 then
    Exit(-1);
  Result := Length(SyntaxThemes);
  SetLength(SyntaxThemes, Result + 1);
  SyntaxThemes[Result] := ATheme;
end;

{ A theme added unread gets its colors as it is first used; one that has
  none, its file gone or broken since, the default theme's. }
procedure LoadSyntaxTheme(ATheme: integer);
var
  T: TSyntaxTheme;
begin
  if SyntaxThemes[ATheme].Source = '' then
    Exit;
  T := SyntaxThemes[ATheme];
  if not Assigned(SyntaxThemeLoader) or not SyntaxThemeLoader(T) then
  begin
    T.Light := BuiltinSyntaxThemes[DefaultSyntaxTheme].Light;
    T.Dark := BuiltinSyntaxThemes[DefaultSyntaxTheme].Dark;
    T.Bold := BuiltinSyntaxThemes[DefaultSyntaxTheme].Bold;
    T.Italic := BuiltinSyntaxThemes[DefaultSyntaxTheme].Italic;
    T.StrikeOut := BuiltinSyntaxThemes[DefaultSyntaxTheme].StrikeOut;
  end;
  T.Name := SyntaxThemes[ATheme].Name;
  T.Side := SyntaxThemes[ATheme].Side;
  T.Source := '';
  SyntaxThemes[ATheme] := T;
end;

function SyntaxThemeStyle(ATheme: integer; const AStyleName: string;
  ADark: boolean; out AColor: cardinal; out AStyle: TThemeFontStyles): boolean;
var
  i: integer;
  R: TThemeRole;
begin
  AColor := NoColor;
  AStyle := [];
  if (ATheme < 0) or (ATheme > High(SyntaxThemes)) then
    ATheme := DefaultSyntaxTheme;
  if ((SyntaxThemes[ATheme].Side = tsLight) and ADark) or
    ((SyntaxThemes[ATheme].Side = tsDark) and not ADark) then
    ATheme := DefaultSyntaxTheme;
  LoadSyntaxTheme(ATheme);
  for i := 0 to High(StyleRoles) do
    if StyleRoles[i].Name = AStyleName then
    begin
      R := StyleRoles[i].Role;
      with SyntaxThemes[ATheme] do
      begin
        if ADark then
          AColor := Dark[R]
        else
          AColor := Light[R];
        AStyle := StyleRoles[i].Style;
        if R in Bold then
          Include(AStyle, tfsBold);
        if R in Italic then
          Include(AStyle, tfsItalic);
        if R in StrikeOut then
          Include(AStyle, tfsStrikeOut);
      end;
      Exit(True);
    end;
  Result := False;
end;

procedure InitThemes;
var
  i: integer;
begin
  SetLength(SyntaxThemes, Length(BuiltinSyntaxThemes));
  for i := 0 to High(BuiltinSyntaxThemes) do
    SyntaxThemes[i] := BuiltinSyntaxThemes[i];
end;

initialization
  InitThemes;
end.
