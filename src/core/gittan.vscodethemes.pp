unit gittan.vscodethemes;

{** VS Code's color themes as syntax themes.

  VS Code, its Insiders build, VSCodium and Cursor keep their extensions
  in folders of their own, the themes that come with the program in one
  and those the user installed in another. An extension that brings
  themes lists them in its package.json (contributes.themes: a label, the
  appearance as uiTheme and the path of the theme file). A theme file is
  JSON with comments; its tokenColors are TextMate rules, a scope
  selector or a list of them with a foreground and a fontStyle, and it
  may include another theme file whose rules come first.

  Gittan's themes give a color per role (gittan.syntaxthemes), so a VS
  Code theme becomes one by asking it, for each role, the color it gives
  a scope a token of that role has: keyword.control for the control
  keywords, entity.name.function for functions and so on, the rule whose
  selector matches with the most parts winning, and of equals the later.
  A selector with a parent scope (source.python keyword) or an exclusion
  holds only in a context, so it is left out. Only the token colors are
  read: the editor's background and text stay Gittan's, and a theme
  colors the appearance it is made for (Side), the other keeping the
  default theme.

  The unit has no LCL dependency, so the tests can use it. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, gittan.syntaxthemes;

type
  {** A theme an extension brings: its label, its file and its side. }
  TVSCodeThemeRef = record
    Name, FileName: string;
    Side: TThemeSide;
  end;
  TVSCodeThemeRefs = array of TVSCodeThemeRef;

{** The folders VS Code and its kin keep extensions in on this system,
  the user's first, those that exist. }
function VSCodeExtensionDirs: TStringArray;

{** The themes the extensions in ADirs bring, in the order of ADirs; an
  extension VS Code marked obsolete (.obsolete) is left out, and of two
  versions of one the newer comes first. A label of the extension's
  package.nls.json (%themeLabel%) is looked up there. }
function FindVSCodeThemes(const ADirs: array of string): TVSCodeThemeRefs;

{** The syntax theme ARef's file gives, with its includes. False when the
  file cannot be read or colors no role. }
function LoadVSCodeTheme(const ARef: TVSCodeThemeRef;
  out ATheme: TSyntaxTheme): boolean;

{** A color of a theme file (#RGB, #RGBA, #RRGGBB, #RRGGBBAA) as
  $RRGGBB, the alpha left out; NoColor when it is none. }
function ParseThemeColor(const S: string): cardinal;

{** Adds the themes of ADirs (VSCodeExtensionDirs when empty) to
  SyntaxThemes, in the order of their names, a name taken already (a
  theme Gittan has, or the same theme in a second program) left out.
  Only their names and sides are read here, from the package.json files:
  a theme's file is read as the theme is first used (Source,
  SyntaxThemeLoader), as Gittan starts with this and uses one theme at
  most. Returns how many were added. }
function AddVSCodeThemes(const ADirs: array of string): integer;

implementation

uses
  fpjson, jsonparser, jsonscanner, DOM, XMLRead, gittan.textfile, gittan.git;

const
  { Larger files are no theme or package.json worth reading. }
  MaxJsonBytes = 4 * 1024 * 1024;
  { Includes followed, against a file that includes itself. }
  MaxIncludes = 8;

type
  TScopeRule = record
    Selectors: TStringArray;
    Foreground: cardinal;
    HasStyle: boolean;
    Style: TThemeFontStyles;
  end;
  TScopeRules = array of TScopeRule;

  TRoleProbes = array of string;

{ The scopes a token of each role has in VS Code's grammars, the most
  telling first: the first that a rule matches decides. }
function ProbesOf(ARole: TThemeRole): TRoleProbes;
begin
  case ARole of
    trVariable: Result := TRoleProbes.Create('variable.other.readwrite',
        'variable');
    trType: Result := TRoleProbes.Create('entity.name.type', 'support.type',
        'support.class');
    trFunction: Result := TRoleProbes.Create('entity.name.function',
        'support.function');
    trConstant: Result := TRoleProbes.Create('variable.other.constant',
        'constant.language');
    trKeyword: Result := TRoleProbes.Create('keyword', 'storage.type');
    trControl: Result := TRoleProbes.Create('keyword.control');
    trError: Result := TRoleProbes.Create('invalid.illegal');
    trString: Result := TRoleProbes.Create('string.quoted.double');
    trRegex: Result := TRoleProbes.Create('string.regexp');
    trComment: Result := TRoleProbes.Create('comment.line');
    trPreproc: Result := TRoleProbes.Create('meta.preprocessor',
        'keyword.control.directive');
    trNumber: Result := TRoleProbes.Create('constant.numeric');
    trValue: Result := TRoleProbes.Create('support.constant.property-value',
        'constant.other.color');
    trTagBound: Result := TRoleProbes.Create('punctuation.definition.tag');
    trTag: Result := TRoleProbes.Create('entity.name.tag');
    trAttribute: Result := TRoleProbes.Create('entity.other.attribute-name');
    else
      Result := nil;
  end;
end;

{ ---- reading ---- }

{ The JSON object S holds (comments and trailing commas allowed), or nil
  when it is too deep, no JSON or no object. }
function ParseJsonObject(S: RawByteString): TJSONObject;
var
  P: TJSONParser;
  D: TJSONData;
begin
  Result := nil;
  try
    { A UTF-8 byte order mark, which some theme files start with. }
    if Copy(S, 1, 3) = #$EF#$BB#$BF then
      Delete(S, 1, 3);
    { As the parser reads it, comments left out: a bracket in one is
      none to the parser. }
    if JsonTooDeep(S, True) then
      Exit;
    P := TJSONParser.Create(S, [joUTF8, joComments, joIgnoreTrailingComma]);
    try
      D := P.Parse;
    finally
      P.Free;
    end;
    if D is TJSONObject then
      Result := TJSONObject(D)
    else
      D.Free;
  except
    Result := nil;
  end;
end;

{ The JSON object of AFileName, or nil when it cannot be read, is no
  plain file (a FIFO there would hold the read until something wrote to
  it), is larger than MaxJsonBytes, or ParseJsonObject gives none. }
function ReadJsonFile(const AFileName: string): TJSONObject;
var
  S: RawByteString;
begin
  Result := nil;
  if ReadPlainFileBytes(AFileName, MaxJsonBytes, S) then
    Result := ParseJsonObject(S);
end;

function ParseThemeColor(const S: string): cardinal;
var
  H: string;
  V: longint;
  i: integer;
begin
  Result := NoColor;
  if (Length(S) < 2) or (S[1] <> '#') then
    Exit;
  H := Copy(S, 2, MaxInt);
  { Every digit, the alpha's too: TryStrToInt would let a sign or a
    blank through, and the alpha is cut off unread. }
  for i := 1 to Length(H) do
    if not (H[i] in ['0'..'9', 'A'..'F', 'a'..'f']) then
      Exit;
  case Length(H) of
    3, 4: H := H[1] + H[1] + H[2] + H[2] + H[3] + H[3];
    6: ;
    8: H := Copy(H, 1, 6);
    else
      Exit;
  end;
  if TryStrToInt('$' + H, V) then
    Result := cardinal(V);
end;

{ The selectors of a rule's scope: a string with commas or a list of
  them. A selector with a parent scope or an exclusion is left out. }
function SelectorsOf(AScope: TJSONData): TStringArray;
var
  Parts: TStringList;
  i: integer;
  S: string;

  procedure AddText(const AText: string);
  var
    j: integer;
    Bits: TStringArray;
  begin
    Bits := AText.Split([',']);
    for j := 0 to High(Bits) do
    begin
      S := Trim(Bits[j]);
      if (S <> '') and (Pos(' ', S) = 0) and (S[1] <> '-') then
        Parts.Add(S);
    end;
  end;

begin
  Result := nil;
  Parts := TStringList.Create;
  try
    if AScope is TJSONString then
      AddText(AScope.AsString)
    else if AScope is TJSONArray then
      for i := 0 to AScope.Count - 1 do
        if AScope.Items[i] is TJSONString then
          AddText(AScope.Items[i].AsString);
    SetLength(Result, Parts.Count);
    for i := 0 to Parts.Count - 1 do
      Result[i] := Parts[i];
  finally
    Parts.Free;
  end;
end;

function FontStyleOf(const S: string): TThemeFontStyles;
var
  Words: TStringArray;
  i: integer;
begin
  Result := [];
  Words := LowerCase(S).Split([' ']);
  for i := 0 to High(Words) do
    if Words[i] = 'bold' then
      Include(Result, tfsBold)
    else if Words[i] = 'italic' then
      Include(Result, tfsItalic)
    else if Words[i] = 'strikethrough' then
      Include(Result, tfsStrikeOut);
end;

{ A rule of AScope with ASettings' foreground and fontStyle (nil for a
  style not given) is added to ARules, unless it gives neither. }
procedure AddRule(var ARules: TScopeRules; AScope: TJSONData; const AForeground: string;
  AFontStyle: PString);
var
  R: TScopeRule;
begin
  R.Selectors := SelectorsOf(AScope);
  if R.Selectors = nil then
    Exit;
  R.Foreground := ParseThemeColor(AForeground);
  R.HasStyle := AFontStyle <> nil;
  if R.HasStyle then
    R.Style := FontStyleOf(AFontStyle^)
  else
    R.Style := [];
  if (R.Foreground = NoColor) and not R.HasStyle then
    Exit;
  SetLength(ARules, Length(ARules) + 1);
  ARules[High(ARules)] := R;
end;

{ The value of AKey in the property list's <dict> ADict: the element
  after its <key>, nil for none. }
function PlistValue(ADict: TDOMNode; const AKey: string): TDOMNode;
var
  N: TDOMNode;
begin
  Result := nil;
  if ADict = nil then
    Exit;
  N := ADict.FirstChild;
  while N <> nil do
  begin
    if (N.NodeType = ELEMENT_NODE) and (N.NodeName = 'key') and
      (UTF8Encode(N.TextContent) = AKey) then
    begin
      repeat
        N := N.NextSibling;
      until (N = nil) or (N.NodeType = ELEMENT_NODE);
      Exit(N);
    end;
    N := N.NextSibling;
  end;
end;

{ Where the DOCTYPE of AXml starts, 0 for none: the one in its prolog,
  after the XML declaration, comments, processing instructions and white
  space, so the text "<!DOCTYPE" in a comment before it, or in what
  follows the root element's start, is none. }
function DocTypeStart(const AXml: RawByteString): SizeInt;
const
  DocType = '<!DOCTYPE';
var
  i, Stop: SizeInt;
begin
  Result := 0;
  i := 1;
  if Copy(AXml, 1, 3) = #$EF#$BB#$BF then
    i := 4;
  while i <= Length(AXml) do
  begin
    if AXml[i] in [' ', #9, #10, #13] then
      Inc(i)
    else if Copy(AXml, i, 4) = '<!--' then
    begin
      Stop := Pos('-->', AXml, i + 4);
      if Stop = 0 then
        Exit;
      i := Stop + 3;
    end
    else if Copy(AXml, i, 2) = '<?' then
    begin
      Stop := Pos('?>', AXml, i + 2);
      if Stop = 0 then
        Exit;
      i := Stop + 2;
    end
    else
    begin
      if Copy(AXml, i, Length(DocType)) = DocType then
        Result := i;
      Exit;
    end;
  end;
end;

{ Whether the XML has a DOCTYPE with declarations of its own (an
  internal subset, in brackets): fcl-xml expands entities as it reads,
  and a few that each name the one before ten times (700 bytes) make
  gigabytes. An entity can be declared nowhere else, so "<!ENTITY" in a
  comment or a string is let be. A property list's DOCTYPE names
  Apple's DTD alone. A NUL means UTF-16, where the bytes would not show
  the declarations: no property list is written so. }
function XmlDeclaresEntities(const AXml: RawByteString): boolean;
const
  DocType = '<!DOCTYPE';
var
  i: SizeInt;
  Quote: char;
begin
  if Pos(#0, AXml) > 0 then
    Exit(True);
  i := DocTypeStart(AXml);
  if i = 0 then
    Exit(False);
  Inc(i, Length(DocType));
  { To the DOCTYPE's >, past the quoted names in it; a [ before is the
    start of the internal subset. }
  while i <= Length(AXml) do
  begin
    case AXml[i] of
      '>':
        Exit(False);
      '[':
        Exit(True);
      '"', '''':
        begin
          Quote := AXml[i];
          Inc(i);
          while (i <= Length(AXml)) and (AXml[i] <> Quote) do
            Inc(i);
        end;
    end;
    Inc(i);
  end;
  Result := False;
end;

{ Blanks out the DOCTYPE of AXml, which XmlDeclaresEntities let through
  with no internal subset: FPC's reader loads the external one its
  SYSTEM id names, a file on disk with entities of its own, and a theme
  needs none of it (a plist's DTD only names Apple's). Spaces keep the
  places of what follows. }
procedure BlankDocType(var AXml: RawByteString);
const
  DocType = '<!DOCTYPE';
var
  i, Start: SizeInt;
  Quote: char;
begin
  Start := DocTypeStart(AXml);
  if Start = 0 then
    Exit;
  UniqueString(AXml);
  i := Start + Length(DocType);
  while (i <= Length(AXml)) and (AXml[i] <> '>') do
  begin
    if AXml[i] in ['"', ''''] then
    begin
      Quote := AXml[i];
      Inc(i);
      while (i <= Length(AXml)) and (AXml[i] <> Quote) do
        Inc(i);
    end;
    Inc(i);
  end;
  if i > Length(AXml) then
    i := Length(AXml);
  FillChar(AXml[Start], i - Start + 1, ' ');
end;

{ Appends the rules of a TextMate theme file (a property list in XML,
  .tmTheme), which a theme's tokenColors may name in place of holding
  the rules: under settings a list of entries, each with a scope and
  its settings. A file that cannot be read adds nothing. }
procedure ReadTmRules(const AFileName: string; var ARules: TScopeRules);
var
  Doc: TXMLDocument;
  Source: TStringStream;
  Entry, Scope, Settings, Fore, Style: TDOMNode;
  ScopeText: TJSONString;
  Foreground, FontStyle: string;
  Bytes: RawByteString;
begin
  { A plain file of at most MaxJsonBytes only. }
  if not ReadPlainFileBytes(AFileName, MaxJsonBytes, Bytes) then
    Exit;
  Doc := nil;
  Source := nil;
  try
    try
      { Elements nested without end would use up the stack, in the
        parser and again when the document is freed. The depth is
        measured in what the parser gets, past the DOCTYPE blanked out:
        XmlTooDeep ends a <! at its first >, though one in the DOCTYPE's
        quoted name does not end it. }
      if XmlDeclaresEntities(Bytes) then
        Exit;
      BlankDocType(Bytes);
      if XmlTooDeep(Bytes) then
        Exit;
      Source := TStringStream.Create(Bytes);
      ReadXMLFile(Doc, Source);
      if (Doc = nil) or (Doc.DocumentElement = nil) then
        Exit;
      Entry := Doc.DocumentElement.FirstChild;
      while (Entry <> nil) and not ((Entry.NodeType = ELEMENT_NODE) and
        (Entry.NodeName = 'dict')) do
        Entry := Entry.NextSibling;
      Entry := PlistValue(Entry, 'settings');
      if (Entry = nil) or (Entry.NodeName <> 'array') then
        Exit;
      Entry := Entry.FirstChild;
      while Entry <> nil do
      begin
        if (Entry.NodeType = ELEMENT_NODE) and (Entry.NodeName = 'dict') then
        begin
          Scope := PlistValue(Entry, 'scope');
          Settings := PlistValue(Entry, 'settings');
          if (Scope <> nil) and (Scope.NodeName = 'string') and (Settings <> nil) and
            (Settings.NodeName = 'dict') then
          begin
            Fore := PlistValue(Settings, 'foreground');
            Style := PlistValue(Settings, 'fontStyle');
            Foreground := '';
            if Fore <> nil then
              Foreground := Trim(UTF8Encode(Fore.TextContent));
            ScopeText := TJSONString.Create(UTF8Encode(Scope.TextContent));
            try
              if Style <> nil then
              begin
                FontStyle := UTF8Encode(Style.TextContent);
                AddRule(ARules, ScopeText, Foreground, @FontStyle);
              end
              else
                AddRule(ARules, ScopeText, Foreground, nil);
            finally
              ScopeText.Free;
            end;
          end;
        end;
        Entry := Entry.NextSibling;
      end;
    except
      { No property list: no rules. }
    end;
  finally
    Doc.Free;
    Source.Free;
  end;
end;

{ Appends the rules of AFileName to ARules, those of its include first. }
procedure ReadRules(const AFileName: string; var ARules: TScopeRules;
  ADepth: integer);
var
  O, Item, Settings: TJSONObject;
  Colors: TJSONArray;
  D: TJSONData;
  R: TScopeRule;
  i: integer;
  IncludeName: string;
begin
  if ADepth > MaxIncludes then
    Exit;
  { An extension may bring a TextMate theme file as it is. }
  if LowerCase(ExtractFileExt(AFileName)) = '.tmtheme' then
  begin
    ReadTmRules(AFileName, ARules);
    Exit;
  end;
  O := ReadJsonFile(AFileName);
  if O = nil then
    Exit;
  try
    IncludeName := O.Get('include', '');
    if IncludeName <> '' then
      ReadRules(ExpandFileName(ExtractFilePath(AFileName) +
        SetDirSeparators(IncludeName)), ARules, ADepth + 1);
    D := O.Find('tokenColors');
    { The rules in a TextMate theme file beside this one. }
    if D is TJSONString then
      ReadTmRules(ExpandFileName(ExtractFilePath(AFileName) +
        SetDirSeparators(D.AsString)), ARules);
    if not (D is TJSONArray) then
      Exit;
    Colors := TJSONArray(D);
    for i := 0 to Colors.Count - 1 do
    begin
      if not (Colors.Items[i] is TJSONObject) then
        Continue;
      Item := TJSONObject(Colors.Items[i]);
      D := Item.Find('scope');
      if D = nil then
        Continue;
      R.Selectors := SelectorsOf(D);
      if R.Selectors = nil then
        Continue;
      D := Item.Find('settings');
      if not (D is TJSONObject) then
        Continue;
      Settings := TJSONObject(D);
      R.Foreground := ParseThemeColor(Settings.Get('foreground', ''));
      D := Settings.Find('fontStyle');
      R.HasStyle := D is TJSONString;
      if R.HasStyle then
        R.Style := FontStyleOf(D.AsString)
      else
        R.Style := [];
      if (R.Foreground = NoColor) and not R.HasStyle then
        Continue;
      SetLength(ARules, Length(ARules) + 1);
      ARules[High(ARules)] := R;
    end;
  finally
    O.Free;
  end;
end;

{ ---- matching ---- }

{ How many parts of ASelector match AProbe (its parts from the first),
  or 0 when it does not match. }
function MatchScore(const ASelector, AProbe: string): integer;
var
  i: integer;
begin
  if (AProbe = ASelector) or ((Length(AProbe) > Length(ASelector)) and
    (Copy(AProbe, 1, Length(ASelector) + 1) = ASelector + '.')) then
  begin
    Result := 1;
    for i := 1 to Length(ASelector) do
      if ASelector[i] = '.' then
        Inc(Result);
  end
  else
    Result := 0;
end;

{ The index of the rule that gives AProbe a color (AStyle False) or a
  font style (True), or -1. }
function BestRule(const ARules: TScopeRules; const AProbe: string;
  AStyle: boolean): integer;
var
  i, j, Score, Best: integer;
begin
  Result := -1;
  Best := 0;
  for i := 0 to High(ARules) do
  begin
    if AStyle then
    begin
      if not ARules[i].HasStyle then
        Continue;
    end
    else if ARules[i].Foreground = NoColor then
      Continue;
    for j := 0 to High(ARules[i].Selectors) do
    begin
      Score := MatchScore(ARules[i].Selectors[j], AProbe);
      { The later of two equals wins, as in VS Code. }
      if (Score > 0) and (Score >= Best) then
      begin
        Best := Score;
        Result := i;
      end;
    end;
  end;
end;

function LoadVSCodeTheme(const ARef: TVSCodeThemeRef;
  out ATheme: TSyntaxTheme): boolean;
var
  Rules: TScopeRules;
  R: TThemeRole;
  Probes: TRoleProbes;
  i, Rule, Last: integer;
  Colored: boolean;
begin
  Rules := nil;
  ReadRules(ARef.FileName, Rules, 0);
  ATheme := Default(TSyntaxTheme);
  ATheme.Name := ARef.Name;
  ATheme.Side := ARef.Side;
  Colored := False;
  for R := Low(TThemeRole) to High(TThemeRole) do
  begin
    ATheme.Light[R] := NoColor;
    Probes := ProbesOf(R);
    { The font style is looked for apart from the color, in the scopes
      up to the one the color came from: Monokai colors keyword and
      storage.type alike but slants only the latter, while a scope
      before the color's may give the style alone. }
    Last := High(Probes);
    for i := 0 to High(Probes) do
    begin
      Rule := BestRule(Rules, Probes[i], False);
      if Rule >= 0 then
      begin
        ATheme.Light[R] := Rules[Rule].Foreground;
        Colored := True;
        Last := i;
        Break;
      end;
    end;
    for i := 0 to Last do
    begin
      Rule := BestRule(Rules, Probes[i], True);
      if Rule >= 0 then
      begin
        if tfsBold in Rules[Rule].Style then
          Include(ATheme.Bold, R);
        if tfsItalic in Rules[Rule].Style then
          Include(ATheme.Italic, R);
        if tfsStrikeOut in Rules[Rule].Style then
          Include(ATheme.StrikeOut, R);
        Break;
      end;
    end;
  end;
  { A theme of one side has the same colors on both; SyntaxThemeStyle
    takes the default theme's for the other. }
  ATheme.Dark := ATheme.Light;
  Result := Colored;
end;

{ ---- finding ---- }

function SideOfUiTheme(const S: string): TThemeSide;
begin
  if (S = 'vs') or (S = 'hc-light') then
    Result := tsLight
  else
    Result := tsDark;
end;

{ The label of a theme: ALabel, or when it is %key% the key's text in the
  extension's package.nls.json, read into ANls the first time one asks
  (ARead) and kept for the extension's other themes. }
function ThemeLabel(const AExtDir, ALabel, AFallback: string;
  var ANls: TJSONObject; var ARead: boolean): string;
var
  Key: string;
begin
  Result := ALabel;
  if (Length(ALabel) > 2) and (ALabel[1] = '%') and
    (ALabel[Length(ALabel)] = '%') then
  begin
    Key := Copy(ALabel, 2, Length(ALabel) - 2);
    Result := '';
    if not ARead then
    begin
      ANls := ReadJsonFile(AExtDir + 'package.nls.json');
      ARead := True;
    end;
    if (ANls <> nil) and (ANls.Find(Key) is TJSONString) then
      Result := ANls.Strings[Key];
  end;
  if Trim(Result) = '' then
    Result := AFallback;
end;

{ The names of the extensions VS Code has done with (.obsolete in its
  extensions folder: their folder names as keys). }
procedure ReadObsolete(const ADir: string; AList: TStrings);
var
  O: TJSONObject;
  i: integer;
begin
  O := ReadJsonFile(ADir + '.obsolete');
  if O = nil then
    Exit;
  try
    for i := 0 to O.Count - 1 do
      AList.Add(O.Names[i]);
  finally
    O.Free;
  end;
end;

{ Sorts folder names so that the newer of two versions comes first:
  publisher.name-1.10.0 before publisher.name-1.9.0. }
function NewerFirst(List: TStringList; Index1, Index2: integer): integer;

  { The name with every run of digits padded, so they sort as numbers. }
  function Padded(const S: string): string;
  var
    i, Start: integer;
  begin
    Result := '';
    i := 1;
    while i <= Length(S) do
      if S[i] in ['0'..'9'] then
      begin
        Start := i;
        while (i <= Length(S)) and (S[i] in ['0'..'9']) do
          Inc(i);
        Result := Result + StringOfChar('0', 10 - (i - Start)) +
          Copy(S, Start, i - Start);
      end
      else
      begin
        Result := Result + S[i];
        Inc(i);
      end;
  end;

begin
  Result := CompareStr(Padded(List[Index2]), Padded(List[Index1]));
end;

procedure AddThemesOf(const AExtDir: string; var ARefs: TVSCodeThemeRefs);
var
  S: RawByteString;
  Pkg, T: TJSONObject;
  D: TJSONData;
  Themes: TJSONArray;
  i: integer;
  Ref: TVSCodeThemeRef;
  Path, Fallback: string;
  Nls: TJSONObject;
  NlsRead: boolean;
begin
  Nls := nil;
  NlsRead := False;
  { A plain file only (a FIFO in its place would hold the read), and one
    past MaxJsonBytes is not read at all. }
  if not ReadPlainFileBytes(AExtDir + 'package.json', MaxJsonBytes, S) then
    Exit;
  { Most extensions bring no theme; their package.json is not parsed.
    A JSON string may write a letter of the key as \u0074, so a file
    with such an escape is parsed though "themes" is not in it. }
  if (Pos('"themes"', S) = 0) and (Pos('\u', S) = 0) then
    Exit;
  Pkg := ParseJsonObject(S);
  if Pkg = nil then
    Exit;
  try
    D := Pkg.FindPath('contributes.themes');
    if not (D is TJSONArray) then
      Exit;
    Themes := TJSONArray(D);
    for i := 0 to Themes.Count - 1 do
    begin
      if not (Themes.Items[i] is TJSONObject) then
        Continue;
      T := TJSONObject(Themes.Items[i]);
      Path := T.Get('path', '');
      if Path = '' then
        Continue;
      Ref.FileName := ExpandFileName(AExtDir + SetDirSeparators(Path));
      if not IsRegularFile(Ref.FileName) then
        Continue;
      Fallback := T.Get('id', ChangeFileExt(ExtractFileName(Path), ''));
      Ref.Name := ThemeLabel(AExtDir, T.Get('label', ''), Fallback, Nls, NlsRead);
      Ref.Side := SideOfUiTheme(T.Get('uiTheme', ''));
      SetLength(ARefs, Length(ARefs) + 1);
      ARefs[High(ARefs)] := Ref;
    end;
  finally
    Pkg.Free;
    Nls.Free;
  end;
end;

function FindVSCodeThemes(const ADirs: array of string): TVSCodeThemeRefs;
var
  i, j: integer;
  Dir: string;
  Subs, Obsolete: TStringList;
  SR: TSearchRec;
begin
  Result := nil;
  Subs := TStringList.Create;
  Obsolete := TStringList.Create;
  try
    for i := 0 to High(ADirs) do
    begin
      Dir := IncludeTrailingPathDelimiter(ADirs[i]);
      Subs.Clear;
      Obsolete.Clear;
      ReadObsolete(Dir, Obsolete);
      if FindFirst(Dir + AllFilesMask, faDirectory, SR) = 0 then
      try
        repeat
          if (SR.Attr and faDirectory <> 0) and (SR.Name <> '.') and
            (SR.Name <> '..') and (Obsolete.IndexOf(SR.Name) < 0) then
            Subs.Add(SR.Name);
        until FindNext(SR) <> 0;
      finally
        FindClose(SR);
      end;
      Subs.CustomSort(@NewerFirst);
      for j := 0 to Subs.Count - 1 do
        AddThemesOf(Dir + Subs[j] + PathDelim, Result);
    end;
  finally
    Obsolete.Free;
    Subs.Free;
  end;
end;

function VSCodeExtensionDirs: TStringArray;
var
  Home: string;
  Dirs: TStringList;
  i: integer;

  procedure Add(const ADir: string);
  begin
    if DirectoryExists(ADir) then
      Dirs.Add(ADir);
  end;

  {$IFDEF WINDOWS}
  { The program's folder, and each folder in it: an install that updates
    in versions (VS Code's win32VersionedUpdate) keeps the app under a
    folder per version. }
  procedure AddWin(const ABase, AProgram: string);
  var
    Dir: string;
    SR: TSearchRec;
  begin
    if ABase = '' then
      Exit;
    Dir := IncludeTrailingPathDelimiter(ABase) + AProgram + '\';
    Add(Dir + 'resources\app\extensions');
    if FindFirst(Dir + AllFilesMask, faDirectory, SR) = 0 then
    try
      repeat
        if (SR.Attr and faDirectory <> 0) and (SR.Name <> '.') and
          (SR.Name <> '..') and not SameText(SR.Name, 'resources') then
          Add(Dir + SR.Name + '\resources\app\extensions');
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
  end;
  {$ENDIF}

  {$IFDEF DARWIN}
  procedure AddMac(const AApp: string);
  begin
    Add('/Applications/' + AApp + '/Contents/Resources/app/extensions');
    Add(Home + 'Applications/' + AApp + '/Contents/Resources/app/extensions');
  end;
  {$ENDIF}

begin
  Result := nil;
  Home := IncludeTrailingPathDelimiter(GetUserDir);
  Dirs := TStringList.Create;
  try
    { What the user installed first: a theme there under the name of a
      built-in one is the newer. }
    Add(Home + '.vscode' + PathDelim + 'extensions');
    Add(Home + '.vscode-insiders' + PathDelim + 'extensions');
    Add(Home + '.vscode-oss' + PathDelim + 'extensions');
    Add(Home + '.cursor' + PathDelim + 'extensions');
    {$IF DEFINED(WINDOWS)}
    { EnvironmentVariable reads the wide environment: SysUtils' reads the
      ANSI one, where a user folder such as C:\Users\Björn comes out
      as another name and no folder under it is found. }
    AddWin(EnvironmentVariable('LOCALAPPDATA'), 'Programs\Microsoft VS Code');
    AddWin(EnvironmentVariable('ProgramFiles'), 'Microsoft VS Code');
    AddWin(EnvironmentVariable('LOCALAPPDATA'),
      'Programs\Microsoft VS Code Insiders');
    AddWin(EnvironmentVariable('LOCALAPPDATA'), 'Programs\VSCodium');
    AddWin(EnvironmentVariable('ProgramFiles'), 'VSCodium');
    AddWin(EnvironmentVariable('LOCALAPPDATA'), 'Programs\cursor');
    {$ELSEIF DEFINED(DARWIN)}
    AddMac('Visual Studio Code.app');
    AddMac('Visual Studio Code - Insiders.app');
    AddMac('VSCodium.app');
    AddMac('Cursor.app');
    {$ELSE}
    Add('/usr/share/code/resources/app/extensions');
    Add('/usr/lib/code/extensions');
    Add('/opt/visual-studio-code/resources/app/extensions');
    Add('/snap/code/current/usr/share/code/resources/app/extensions');
    Add('/usr/share/code-insiders/resources/app/extensions');
    Add('/usr/share/codium/resources/app/extensions');
    Add('/opt/vscodium-bin/resources/app/extensions');
    Add('/var/lib/flatpak/app/com.visualstudio.code/current/active/files/extra/vscode/resources/app/extensions');
    {$ENDIF}
    SetLength(Result, Dirs.Count);
    for i := 0 to Dirs.Count - 1 do
      Result[i] := Dirs[i];
  finally
    Dirs.Free;
  end;
end;

{ SyntaxThemeLoader: the colors of a theme AddVSCodeThemes added. }
function LoadAddedTheme(var ATheme: TSyntaxTheme): boolean;
var
  Ref: TVSCodeThemeRef;
  T: TSyntaxTheme;
begin
  Ref.Name := ATheme.Name;
  Ref.FileName := ATheme.Source;
  Ref.Side := ATheme.Side;
  Result := LoadVSCodeTheme(Ref, T);
  if Result then
    ATheme := T;
end;

function AddVSCodeThemes(const ADirs: array of string): integer;
var
  Refs: TVSCodeThemeRefs;
  Names: TStringList;
  T: TSyntaxTheme;
  i, k, First: integer;
begin
  Result := 0;
  SyntaxThemeLoader := @LoadAddedTheme;
  if Length(ADirs) = 0 then
    Refs := FindVSCodeThemes(VSCodeExtensionDirs)
  else
    Refs := FindVSCodeThemes(ADirs);
  { The names taken, sorted: those of the themes there already (-1),
    then the first ref under each new name, the order the pickers show.
    A sorted list finds a name in a few steps, where thousands of labels
    in one manifest would each scan the whole list. }
  Names := TStringList.Create;
  try
    Names.CaseSensitive := False;
    Names.Sorted := True;
    Names.Duplicates := dupIgnore;
    for i := 0 to High(SyntaxThemes) do
      Names.AddObject(SyntaxThemes[i].Name, TObject(PtrInt(-1)));
    { Find first: FPC 3.2.2's AddObject sets the object of the line a
      duplicate was ignored for, which gave a built-in's name to a ref. }
    for i := 0 to High(Refs) do
      if (Refs[i].Name <> '') and not Names.Find(Refs[i].Name, k) then
        Names.AddObject(Refs[i].Name, TObject(PtrInt(i)));
    { Each name is new, so AddSyntaxTheme's own check (another scan) is
      not needed: the list grows once. }
    First := Length(SyntaxThemes);
    SetLength(SyntaxThemes, First + Names.Count);
    for i := 0 to Names.Count - 1 do
      if PtrInt(Names.Objects[i]) >= 0 then
      begin
        T := Default(TSyntaxTheme);
        T.Name := Refs[PtrInt(Names.Objects[i])].Name;
        T.Side := Refs[PtrInt(Names.Objects[i])].Side;
        T.Source := Refs[PtrInt(Names.Objects[i])].FileName;
        SyntaxThemes[First + Result] := T;
        Inc(Result);
      end;
    SetLength(SyntaxThemes, First + Result);
  finally
    Names.Free;
  end;
end;

end.
