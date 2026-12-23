unit testvscodethemes;

{** Tests of gittan.vscodethemes: finding the themes of a folder of
  extensions, reading a theme file with its include, comments and
  trailing commas, the scope rules each role takes its color from, and
  the default theme standing in on the other appearance. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.syntaxthemes,
  gittan.vscodethemes;

type
  TVSCodeThemesTest = class(TTestCase)
  private
    FDir: string;
    FThemeCount: integer;
    procedure WriteText(const APath, AText: string);
    function ExtDir: string;
    { An extension folder AName under ExtDir with a package.json that
      brings one theme, AThemeJson, as themes/t.json. }
    procedure MakeExtension(const AName, ALabel, AUiTheme, AThemeJson: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestParseColor;
    procedure TestFindsThemesAndLabels;
    procedure TestObsoleteAndNewerVersionFirst;
    procedure TestRolesFromRules;
    procedure TestIncludeComesFirst;
    procedure TestTextMateFile;
    procedure TestContextSelectorsLeftOut;
    procedure TestFontStyles;
    procedure TestNoRulesNoTheme;
    procedure TestAddSkipsTakenNames;
    procedure TestOtherSideTakesDefault;
    procedure TestFifoNotRead;
  end;

implementation

uses
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}BaseUnix,{$ENDIF}
  StrUtils, testhelpers;

const
  { A dark theme as VS Code's files are written: comments, a trailing
    comma, a scope as a string with commas and as a list. }
  DarkTheme =
    '{'#10 +
    '  // a comment'#10 +
    '  "name": "Test Dark",'#10 +
    '  "type": "dark",'#10 +
    '  "tokenColors": ['#10 +
    '    { "settings": { "foreground": "#FFFFFF", "background": "#000000" } },'#10 +
    '    { "scope": "keyword", "settings": { "foreground": "#112233" } },'#10 +
    '    { "scope": "keyword.control, storage", "settings": { "foreground": "#445566" } },'#10 +
    '    { "scope": ["string", "string.regexp"], "settings": { "foreground": "#a1b2c3" } },'#10 +
    '    { "scope": "string.regexp", "settings": { "foreground": "#F00" } },'#10 +
    '    /* the later of two equals wins */'#10 +
    '    { "scope": "comment", "settings": { "foreground": "#010101" } },'#10 +
    '    { "scope": "comment", "settings": { "foreground": "#020202", "fontStyle": "italic" } },'#10 +
    '    { "scope": "constant.numeric", "settings": { "foreground": "#33445566" } },'#10 +
    '  ],'#10 +
    '}';

procedure TVSCodeThemesTest.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-vscthemes-' +
    IntToStr(GetProcessID) + PathDelim;
  RemoveTree(FDir);
  ForceDirectories(ExtDir);
  FThemeCount := Length(SyntaxThemes);
end;

procedure TVSCodeThemesTest.TearDown;
begin
  SetLength(SyntaxThemes, FThemeCount);
  RemoveTree(FDir);
end;

procedure TVSCodeThemesTest.WriteText(const APath, AText: string);
var
  L: TStringList;
begin
  ForceDirectories(ExtractFilePath(APath));
  L := TStringList.Create;
  try
    L.Text := AText;
    L.SaveToFile(APath);
  finally
    L.Free;
  end;
end;

function TVSCodeThemesTest.ExtDir: string;
begin
  Result := FDir + 'extensions' + PathDelim;
end;

procedure TVSCodeThemesTest.MakeExtension(const AName, ALabel, AUiTheme,
  AThemeJson: string);
begin
  WriteText(ExtDir + AName + PathDelim + 'package.json',
    '{"name":"x","contributes":{"themes":[{"label":"' + ALabel +
    '","uiTheme":"' + AUiTheme + '","path":"./themes/t.json"}]}}');
  WriteText(ExtDir + AName + PathDelim + 'themes' + PathDelim + 't.json',
    AThemeJson);
end;

procedure TVSCodeThemesTest.TestParseColor;
begin
  AssertEquals(Integer($AABBCC), Integer(ParseThemeColor('#AABBCC')));
  AssertEquals(Integer($aabbcc), Integer(ParseThemeColor('#aabbcc')));
  AssertEquals('#RGB', Integer($FF0000), Integer(ParseThemeColor('#F00')));
  AssertEquals('#RGBA', Integer($112233), Integer(ParseThemeColor('#1238')));
  AssertEquals('alpha left out', Integer($112233),
    Integer(ParseThemeColor('#11223380')));
  AssertTrue(ParseThemeColor('') = NoColor);
  AssertTrue(ParseThemeColor('red') = NoColor);
  AssertTrue(ParseThemeColor('#12345') = NoColor);
  AssertTrue(ParseThemeColor('#GGHHII') = NoColor);
  AssertTrue('a bad digit of #RGBA', ParseThemeColor('#123Z') = NoColor);
  AssertTrue('a bad alpha', ParseThemeColor('#112233ZZ') = NoColor);
  AssertTrue('no sign', ParseThemeColor('#-12345') = NoColor);
end;

procedure TVSCodeThemesTest.TestFindsThemesAndLabels;
var
  Refs: TVSCodeThemeRefs;
begin
  MakeExtension('a.plain-1.0.0', 'Plain Dark', 'vs-dark', DarkTheme);
  MakeExtension('b.nls-1.0.0', '%themeLabel%', 'vs', DarkTheme);
  WriteText(ExtDir + 'b.nls-1.0.0' + PathDelim + 'package.nls.json',
    '{"themeLabel": "From Nls"}');
  { An extension with no theme, and a theme whose file is missing. }
  WriteText(ExtDir + 'c.none-1.0.0' + PathDelim + 'package.json',
    '{"name":"c","contributes":{"commands":[]}}');
  WriteText(ExtDir + 'd.gone-1.0.0' + PathDelim + 'package.json',
    '{"contributes":{"themes":[{"label":"Gone","path":"./nope.json"}]}}');
  { A key written with an escape is the same key to a JSON reader. }
  WriteText(ExtDir + 'e.escaped-1.0.0' + PathDelim + 'package.json',
    '{"contributes":{"\u0074hemes":[{"label":"Escaped","path":"./t.json"}]}}');
  WriteText(ExtDir + 'e.escaped-1.0.0' + PathDelim + 't.json', DarkTheme);
  Refs := FindVSCodeThemes([ExtDir]);
  AssertEquals(3, Length(Refs));
  { Newer versions first sorts the folders from Z to A. }
  AssertEquals('Escaped', Refs[0].Name);
  AssertEquals('From Nls', Refs[1].Name);
  AssertTrue('vs is light', Refs[1].Side = tsLight);
  AssertTrue(FileExists(Refs[1].FileName));
  AssertEquals('Plain Dark', Refs[2].Name);
  AssertTrue('vs-dark is dark', Refs[2].Side = tsDark);
end;

procedure TVSCodeThemesTest.TestObsoleteAndNewerVersionFirst;
var
  Refs: TVSCodeThemeRefs;
begin
  MakeExtension('p.t-1.9.0', 'Old', 'vs-dark', DarkTheme);
  MakeExtension('p.t-1.10.0', 'New', 'vs-dark', DarkTheme);
  MakeExtension('p.t-2.0.0', 'Removed', 'vs-dark', DarkTheme);
  WriteText(ExtDir + '.obsolete', '{"p.t-2.0.0":true}');
  Refs := FindVSCodeThemes([ExtDir]);
  AssertEquals(2, Length(Refs));
  AssertEquals('1.10 before 1.9', 'New', Refs[0].Name);
  AssertEquals('Old', Refs[1].Name);
end;

procedure TVSCodeThemesTest.TestRolesFromRules;
var
  Ref: TVSCodeThemeRef;
  T: TSyntaxTheme;
begin
  MakeExtension('a.t-1.0.0', 'T', 'vs-dark', DarkTheme);
  Ref := FindVSCodeThemes([ExtDir])[0];
  AssertTrue(LoadVSCodeTheme(Ref, T));
  AssertEquals('T', T.Name);
  AssertTrue(T.Side = tsDark);
  AssertEquals('keyword', Integer($112233), Integer(T.Dark[trKeyword]));
  AssertEquals('keyword.control beats keyword', Integer($445566),
    Integer(T.Dark[trControl]));
  AssertEquals('string', Integer($A1B2C3), Integer(T.Dark[trString]));
  AssertEquals('the later of equals', Integer($FF0000), Integer(T.Dark[trRegex]));
  AssertEquals('comment', Integer($020202), Integer(T.Dark[trComment]));
  AssertEquals('number', Integer($334455), Integer(T.Dark[trNumber]));
  AssertTrue('the text keeps the editor''s', T.Dark[trText] = NoColor);
  AssertTrue('no rule, no color', T.Dark[trTag] = NoColor);
  AssertTrue('the same on both', T.Light[trKeyword] = T.Dark[trKeyword]);
end;

procedure TVSCodeThemesTest.TestIncludeComesFirst;
var
  Ref: TVSCodeThemeRef;
  T: TSyntaxTheme;
begin
  MakeExtension('a.t-1.0.0', 'T', 'vs',
    '{"include":"./base.json","tokenColors":[' +
    '{"scope":"keyword","settings":{"foreground":"#000001"}}]}');
  WriteText(ExtDir + 'a.t-1.0.0' + PathDelim + 'themes' + PathDelim +
    'base.json', '{"type":"light","tokenColors":[' +
    '{"scope":"keyword","settings":{"foreground":"#0000AA"}},' +
    '{"scope":"entity.name.tag","settings":{"foreground":"#0000BB"}}]}');
  Ref := FindVSCodeThemes([ExtDir])[0];
  AssertTrue(LoadVSCodeTheme(Ref, T));
  AssertEquals('own rule over the include', Integer($000001),
    Integer(T.Light[trKeyword]));
  AssertEquals('from the include', Integer($0000BB), Integer(T.Light[trTag]));
  AssertTrue(T.Side = tsLight);
end;

{ tokenColors may name a TextMate theme file in place of the rules. }
procedure TVSCodeThemesTest.TestTextMateFile;
const
  Plist =
    '<?xml version="1.0" encoding="UTF-8"?>'#10 +
    '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" ' +
    '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">'#10 +
    '<plist version="1.0"><dict>'#10 +
    '<key>name</key><string>Old</string>'#10 +
    '<key>settings</key><array>'#10 +
    '<dict><key>settings</key><dict><key>background</key><string>#000000</string>' +
    '</dict></dict>'#10 +
    '<dict><key>name</key><string>Words</string><key>scope</key>' +
    '<string>keyword, storage</string><key>settings</key><dict>' +
    '<key>fontStyle</key><string>bold</string>' +
    '<key>foreground</key><string>#0A0B0C</string></dict></dict>'#10 +
    '<dict><key>scope</key><string>comment</string><key>settings</key><dict>' +
    '<key>foreground</key><string>#010203</string></dict></dict>'#10 +
    '</array></dict></plist>';
var
  Ref: TVSCodeThemeRef;
  T: TSyntaxTheme;
begin
  MakeExtension('a.t-1.0.0', 'T', 'vs-dark',
    '{"colors":{"editor.background":"#000000"},"tokenColors":"./old.tmTheme"}');
  WriteText(ExtDir + 'a.t-1.0.0' + PathDelim + 'themes' + PathDelim + 'old.tmTheme', Plist);
  Ref := FindVSCodeThemes([ExtDir])[0];
  AssertTrue(LoadVSCodeTheme(Ref, T));
  AssertEquals(Integer($0A0B0C), Integer(T.Dark[trKeyword]));
  AssertTrue(trKeyword in T.Bold);
  AssertEquals(Integer($010203), Integer(T.Dark[trComment]));
  { A file that is no property list, or is not there, gives no theme. }
  WriteText(ExtDir + 'a.t-1.0.0' + PathDelim + 'themes' + PathDelim + 'old.tmTheme',
    '<plist><dict><key>settings</key>');
  AssertFalse(LoadVSCodeTheme(Ref, T));
  MakeExtension('a.t-1.0.0', 'T', 'vs-dark', '{"tokenColors":"./none.tmTheme"}');
  AssertFalse(LoadVSCodeTheme(Ref, T));
  { Nested without end, which would use up the stack in the parser or
    as the document is freed: no theme, and no crash. }
  MakeExtension('a.t-1.0.0', 'T', 'vs-dark', '{"tokenColors":"./old.tmTheme"}');
  WriteText(ExtDir + 'a.t-1.0.0' + PathDelim + 'themes' + PathDelim + 'old.tmTheme',
    '<plist>' + DupeString('<dict>', 300000) + DupeString('</dict>', 300000) + '</plist>');
  AssertFalse(LoadVSCodeTheme(Ref, T));
  { The same behind a DOCTYPE whose quoted name holds a > and a
    comment's start, which would hide the nesting from a check made
    before the DOCTYPE is blanked out. }
  WriteText(ExtDir + 'a.t-1.0.0' + PathDelim + 'themes' + PathDelim + 'old.tmTheme',
    '<!DOCTYPE plist SYSTEM "x><!--">' + '<plist>' + DupeString('<dict>', 300000) +
    '-->' + DupeString('</dict>', 300000) + '</plist>');
  AssertFalse(LoadVSCodeTheme(Ref, T));
  { Entities declared in the file, which the parser would expand (ten
    that each name the one before ten times make gigabytes): no theme,
    though this one would make a good one. }
  WriteText(ExtDir + 'a.t-1.0.0' + PathDelim + 'themes' + PathDelim + 'old.tmTheme',
    StringReplace(StringReplace(Plist, '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">',
    '"http://www.apple.com/DTDs/PropertyList-1.0.dtd" [<!ENTITY k "keyword">]>', []),
    '<string>keyword, storage</string>', '<string>&k;</string>', []));
  AssertFalse(LoadVSCodeTheme(Ref, T));
  { An external DTD on disk is never read: its entity is unknown, so no
    theme, and a DTD that is no DTD at all spoils nothing. }
  WriteText(ExtDir + 'ents.dtd', '<!ENTITY k "keyword">');
  WriteText(ExtDir + 'a.t-1.0.0' + PathDelim + 'themes' + PathDelim + 'old.tmTheme',
    StringReplace(StringReplace(Plist, 'PUBLIC "-//Apple//DTD PLIST 1.0//EN" ' +
    '"http://www.apple.com/DTDs/PropertyList-1.0.dtd"', 'SYSTEM "file://' +
    ExtDir + 'ents.dtd"', []), '<string>keyword, storage</string>',
    '<string>&k;</string>', []));
  AssertFalse(LoadVSCodeTheme(Ref, T));
  WriteText(ExtDir + 'ents.dtd', '<!garbage');
  WriteText(ExtDir + 'a.t-1.0.0' + PathDelim + 'themes' + PathDelim + 'old.tmTheme',
    StringReplace(Plist, 'PUBLIC "-//Apple//DTD PLIST 1.0//EN" ' +
    '"http://www.apple.com/DTDs/PropertyList-1.0.dtd"', 'SYSTEM "file://' +
    ExtDir + 'ents.dtd"', []));
  AssertTrue(LoadVSCodeTheme(Ref, T));
  { "<!DOCTYPE" in a comment before the DOCTYPE is none: the DOCTYPE
    after it, which names the DTD on disk, is still left unread. }
  WriteText(ExtDir + 'ents.dtd', '<!ENTITY k "keyword">');
  WriteText(ExtDir + 'a.t-1.0.0' + PathDelim + 'themes' + PathDelim + 'old.tmTheme',
    StringReplace(StringReplace(Plist, '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" ' +
    '"http://www.apple.com/DTDs/PropertyList-1.0.dtd"', '<!-- <!DOCTYPE x> -->'#10 +
    '<!DOCTYPE plist SYSTEM "file://' + ExtDir + 'ents.dtd"', []),
    '<string>keyword, storage</string>', '<string>&k;</string>', []));
  AssertFalse(LoadVSCodeTheme(Ref, T));
  WriteText(ExtDir + 'a.t-1.0.0' + PathDelim + 'themes' + PathDelim + 'old.tmTheme',
    StringReplace(Plist, '<!DOCTYPE', '<!-- <!DOCTYPE x [ --><!DOCTYPE', []));
  AssertTrue('a comment before the DOCTYPE', LoadVSCodeTheme(Ref, T));
  { An entity's declaration in a comment declares none. }
  WriteText(ExtDir + 'a.t-1.0.0' + PathDelim + 'themes' + PathDelim + 'old.tmTheme',
    StringReplace(Plist, '<plist version', '<!-- <!ENTITY k "keyword"> --><plist version', []));
  AssertTrue('an entity in a comment', LoadVSCodeTheme(Ref, T));
  { A [ in the DOCTYPE's quoted name is no internal subset. }
  WriteText(ExtDir + 'a.t-1.0.0' + PathDelim + 'themes' + PathDelim + 'old.tmTheme',
    StringReplace(Plist, 'PropertyList-1.0.dtd', 'PropertyList[1].dtd', []));
  AssertTrue(LoadVSCodeTheme(Ref, T));
  { The same in JSON, each level behind a comment that closes one for
    a reader that takes comments for text. }
  MakeExtension('a.t-1.0.0', 'T', 'vs-dark',
    '{"tokenColors":[{"scope":"keyword","settings":{"foreground":"#010203"}}],"x":' +
    DupeString('/*]*/[', 300000) + '0' + StringOfChar(']', 300000) + '}');
  AssertFalse(LoadVSCodeTheme(FindVSCodeThemes([ExtDir])[0], T));
end;

procedure TVSCodeThemesTest.TestContextSelectorsLeftOut;
var
  Ref: TVSCodeThemeRef;
  T: TSyntaxTheme;
begin
  MakeExtension('a.t-1.0.0', 'T', 'vs-dark', '{"tokenColors":[' +
    '{"scope":"keyword","settings":{"foreground":"#000001"}},' +
    '{"scope":"source.python keyword","settings":{"foreground":"#000002"}},' +
    '{"scope":"-keyword","settings":{"foreground":"#000003"}},' +
    '{"scope":"keywordish","settings":{"foreground":"#000004"}}]}');
  Ref := FindVSCodeThemes([ExtDir])[0];
  AssertTrue(LoadVSCodeTheme(Ref, T));
  AssertEquals(Integer($000001), Integer(T.Dark[trKeyword]));
end;

procedure TVSCodeThemesTest.TestFontStyles;
var
  Ref: TVSCodeThemeRef;
  T: TSyntaxTheme;
begin
  MakeExtension('a.t-1.0.0', 'T', 'vs-dark', '{"tokenColors":[' +
    '{"scope":"keyword","settings":{"foreground":"#000001","fontStyle":"bold italic strikethrough"}},' +
    '{"scope":"keyword.control","settings":{"fontStyle":""}},' +
    '{"scope":"comment","settings":{"fontStyle":"italic strikethrough"}},' +
    '{"scope":"string","settings":{"foreground":"#000005"}},' +
    '{"scope":"string.quoted","settings":{"fontStyle":"bold"}},' +
    '{"scope":"entity.name.function","settings":{"foreground":"#000006"}},' +
    '{"scope":"support.function","settings":{"fontStyle":"italic"}}]}');
  Ref := FindVSCodeThemes([ExtDir])[0];
  AssertTrue(LoadVSCodeTheme(Ref, T));
  AssertTrue(trKeyword in T.Bold);
  AssertTrue(trKeyword in T.Italic);
  AssertTrue(trKeyword in T.StrikeOut);
  AssertFalse('an empty fontStyle takes it away', trControl in T.Bold);
  AssertFalse('strikethrough too', trControl in T.StrikeOut);
  AssertTrue('strikethrough', trComment in T.StrikeOut);
  AssertFalse(trString in T.StrikeOut);
  AssertTrue('a style with no color', trComment in T.Italic);
  AssertTrue(T.Dark[trComment] = NoColor);
  AssertTrue('a style of the same scope as the color', trString in T.Bold);
  AssertFalse('not of a later scope than the color''s',
    trFunction in T.Italic);
end;

procedure TVSCodeThemesTest.TestNoRulesNoTheme;
var
  Ref: TVSCodeThemeRef;
  T: TSyntaxTheme;
begin
  MakeExtension('a.t-1.0.0', 'T', 'vs-dark', '{"colors":{"editor.background":"#000000"}}');
  Ref := FindVSCodeThemes([ExtDir])[0];
  AssertFalse(LoadVSCodeTheme(Ref, T));
  Ref.FileName := FDir + 'missing.json';
  AssertFalse(LoadVSCodeTheme(Ref, T));
  WriteText(FDir + 'broken.json', '{"tokenColors": [');
  Ref.FileName := FDir + 'broken.json';
  AssertFalse(LoadVSCodeTheme(Ref, T));
end;

procedure TVSCodeThemesTest.TestAddSkipsTakenNames;
var
  i: integer;
  C: cardinal;
  S: TThemeFontStyles;
begin
  MakeExtension('a.b-1.0.0', 'Zed', 'vs-dark', DarkTheme);
  MakeExtension('a.a-1.0.0', 'Alpha', 'vs-dark', DarkTheme);
  MakeExtension('a.c-1.0.0', 'github', 'vs-dark', DarkTheme);
  MakeExtension('a.d-1.0.0', 'Empty', 'vs-dark', '{}');
  { A name taken twice, in another case, is added once. }
  MakeExtension('a.e-1.0.0', 'ALPHA', 'vs-dark', DarkTheme);
  AssertEquals(3, AddVSCodeThemes([ExtDir]));
  AssertEquals(FThemeCount + 3, Length(SyntaxThemes));
  AssertTrue('sorted by name', SameText('Alpha', SyntaxThemes[FThemeCount].Name));
  AssertEquals('Empty', SyntaxThemes[FThemeCount + 1].Name);
  AssertEquals('Zed', SyntaxThemes[FThemeCount + 2].Name);
  for i := 0 to BuiltinThemeCount - 1 do
    AssertTrue(SyntaxThemes[i].Name, SyntaxThemes[i].Side = tsBoth);
  AssertEquals('none twice', 0, AddVSCodeThemes([ExtDir]));
  { The files are read as a theme is first used. }
  AssertTrue('not read yet', SyntaxThemes[FThemeCount + 2].Source <> '');
  AssertTrue(SyntaxThemeStyle(FThemeCount + 2, 'IdKeyword', True, C, S));
  AssertEquals('read', '', SyntaxThemes[FThemeCount + 2].Source);
  AssertEquals('Zed', SyntaxThemes[FThemeCount + 2].Name);
  AssertTrue(SyntaxThemes[FThemeCount + 2].Side = tsDark);
  AssertEquals(Integer($112233), Integer(C));
  { One that colors nothing has the default theme's colors. }
  AssertTrue(SyntaxThemeStyle(FThemeCount + 1, 'IdKeyword', True, C, S));
  AssertEquals(Integer($569CD6), Integer(C));
end;

procedure TVSCodeThemesTest.TestOtherSideTakesDefault;
var
  i: integer;
  C: cardinal;
  S: TThemeFontStyles;
begin
  MakeExtension('a.t-1.0.0', 'Test Dark', 'vs-dark', DarkTheme);
  AssertEquals(1, AddVSCodeThemes([ExtDir]));
  i := FindSyntaxTheme('Test Dark');
  AssertTrue(i >= BuiltinThemeCount);
  AssertTrue(SyntaxThemeStyle(i, 'IdKeyword', True, C, S));
  AssertEquals('its own side', Integer($112233), Integer(C));
  AssertTrue(SyntaxThemeStyle(i, 'IdKeyword', False, C, S));
  AssertEquals('the default theme on the other', Integer($0000FF), Integer(C));
  AssertTrue(SyntaxThemeStyle(i, 'Comment', False, C, S));
  AssertTrue('nor its font styles', S = []);
  AssertTrue(SyntaxThemeFits(i, True));
  AssertFalse('greyed out on a light editor', SyntaxThemeFits(i, False));
  AssertTrue('Gittan''s own fit both', SyntaxThemeFits(DefaultSyntaxTheme, False));
  AssertTrue(SyntaxThemeFits(DefaultSyntaxTheme, True));
  AssertFalse(SyntaxThemeFits(-1, True));
end;

{ A FIFO where a file is read (.obsolete, a package.json, a
  package.nls.json, a theme file) is passed over: opened, it would hold
  the scan until something wrote to it. }
procedure TVSCodeThemesTest.TestFifoNotRead;
var
  Refs: TVSCodeThemeRefs;
begin
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  MakeExtension('a.plain-1.0.0', 'Plain Dark', 'vs-dark', DarkTheme);
  AssertEquals(0, FpMkFifo(ExtDir + '.obsolete', &600));
  ForceDirectories(ExtDir + 'b.fifo-1.0.0');
  AssertEquals(0, FpMkFifo(ExtDir + 'b.fifo-1.0.0' + PathDelim + 'package.json', &600));
  WriteText(ExtDir + 'c.nls-1.0.0' + PathDelim + 'package.json',
    '{"contributes":{"themes":[{"label":"%x%","id":"Nls Fallback","path":"./t.json"}]}}');
  WriteText(ExtDir + 'c.nls-1.0.0' + PathDelim + 't.json', DarkTheme);
  AssertEquals(0, FpMkFifo(ExtDir + 'c.nls-1.0.0' + PathDelim + 'package.nls.json', &600));
  WriteText(ExtDir + 'd.theme-1.0.0' + PathDelim + 'package.json',
    '{"contributes":{"themes":[{"label":"Fifo","path":"./t.json"}]}}');
  AssertEquals(0, FpMkFifo(ExtDir + 'd.theme-1.0.0' + PathDelim + 't.json', &600));
  Refs := FindVSCodeThemes([ExtDir]);
  AssertEquals(2, Length(Refs));
  AssertEquals('Nls Fallback', Refs[0].Name);
  AssertEquals('Plain Dark', Refs[1].Name);
  {$ELSE}
  Ignore('no FIFOs here');
  {$ENDIF}
end;

initialization
  RegisterTest(TVSCodeThemesTest);
end.
