unit testprojlazarus;

{** Tests of gittan.proj.lazarus: its parsers as functions of the text, and its
  section of the Project page built in a temporary folder. }

{$mode objfpc}{$H+}

interface

uses
  {$IFDEF UNIX}BaseUnix,{$ENDIF}
  Classes, SysUtils, StrUtils, fpcunit, testregistry, gittan.manifest, gittan.project,
  gittan.submodules, gittan.proj.lazarus, testhelpers;

type
  TProjLazarusTest = class(TTestCase)
  private
    FDir: string;
    procedure Put(const ARel, AText: string);
    function Names(const ADeps: TGittanDependencies): string;
    function Find(const ADeps: TGittanDependencies; const AName: string): TGittanDependency;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestLpi;
    procedure TestLpiVersion;
    procedure TestReadProject;
    procedure TestReadPackage;
    procedure TestFindPackages;
    procedure TestCommandsPerMode;
    procedure TestSection;
    procedure TestSectionMove;
    procedure TestBuiltFile;
    procedure TestIndirect;
  end;

implementation

const
  LE = LineEnding;

procedure TProjLazarusTest.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-projlazarus-' +
    IntToStr(GetProcessID) + '-' + IntToStr(Random(MaxInt));
  ForceDirectories(FDir);
end;

procedure TProjLazarusTest.TearDown;
begin
  RemoveTree(FDir);
end;

procedure TProjLazarusTest.Put(const ARel, AText: string);
var
  Name: string;
  F: TFileStream;
begin
  Name := IncludeTrailingPathDelimiter(FDir) + SetDirSeparators(ARel);
  ForceDirectories(ExtractFileDir(Name));
  F := TFileStream.Create(Name, fmCreate);
  try
    if AText <> '' then
      F.WriteBuffer(AText[1], Length(AText));
  finally
    F.Free;
  end;
end;

function TProjLazarusTest.Names(const ADeps: TGittanDependencies): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(ADeps) do
  begin
    if i > 0 then
      Result := Result + ' ';
    Result := Result + ADeps[i].Name;
  end;
end;

function TProjLazarusTest.Find(const ADeps: TGittanDependencies;
  const AName: string): TGittanDependency;
var
  i: integer;
begin
  for i := 0 to High(ADeps) do
    if ADeps[i].Name = AName then
      Exit(ADeps[i]);
  Fail('no dependency ' + AName);
  Result := Default(TGittanDependency);
end;

procedure TProjLazarusTest.TestLpi;
var
  D: TGittanDependencies;
begin
  { The old form, Item1 and Item2 with a count; the new one, Item. }
  D := ParseLpiPackages('<CONFIG><ProjectOptions><RequiredPackages Count="2">' +
    '<Item1><PackageName Value="LCL"/></Item1>' +
    '<Item2><PackageName Value="atsynedit_package"/>' +
    '<MinVersion Major="2" Minor="4" Valid="True"/></Item2>' +
    '</RequiredPackages><Units Count="1"><Item><Filename Value="x.pp"/></Item></Units>' +
    '</ProjectOptions></CONFIG>');
  AssertEquals('LCL atsynedit_package', Names(D));
  AssertEquals('', Find(D, 'LCL').Version);
  AssertEquals('>= 2.4', Find(D, 'atsynedit_package').Version);
  D := ParseLpiPackages('<CONFIG><ProjectOptions><RequiredPackages>' +
    '<Item><PackageName Value="LCL"/></Item><Item><PackageName Value="LazUtils"/></Item>' +
    '</RequiredPackages></ProjectOptions></CONFIG>');
  AssertEquals('LCL LazUtils', Names(D));
  AssertEquals(0, Length(ParseLpiPackages('<CONFIG/>')));
  { Lazarus leaves out the parts that are 0; Release counts. }
  D := ParseLpiPackages('<CONFIG><ProjectOptions><RequiredPackages>' +
    '<Item><PackageName Value="a"/><MinVersion Minor="1" Release="1" Valid="True"/></Item>' +
    '<Item><PackageName Value="b"/><MinVersion Major="2" Minor="4" Release="1"/></Item>' +
    '<Item><PackageName Value="c"/><MinVersion Major="3" Valid="True"/></Item>' +
    '</RequiredPackages></ProjectOptions></CONFIG>');
  AssertEquals('>= 0.1.1', Find(D, 'a').Version);
  AssertEquals('>= 2.4.1', Find(D, 'b').Version);
  AssertEquals('>= 3.0', Find(D, 'c').Version);
end;

procedure TProjLazarusTest.TestLpiVersion;
begin
  AssertEquals('1.2.0', LpiVersion('<CONFIG><ProjectOptions><VersionInfo>' +
    '<UseVersionInfo Value="True"/><MajorVersionNr Value="1"/><MinorVersionNr Value="2"/>' +
    '</VersionInfo></ProjectOptions></CONFIG>'));
  AssertEquals('1.2.3.4', LpiVersion('<VersionInfo><UseVersionInfo Value="True"/>' +
    '<MajorVersionNr Value="1"/><MinorVersionNr Value="2"/><RevisionNr Value="3"/>' +
    '<BuildNr Value="4"/></VersionInfo>'));
  AssertEquals('not in use', '', LpiVersion('<VersionInfo><MajorVersionNr Value="1"/>' +
    '</VersionInfo>'));
  AssertEquals('', LpiVersion('<CONFIG/>'));
end;

const
  { A project as Trndi's: the default mode with the project's options, a
    mode with its own, a mode for GTK3 through a macro. }
  TrndiLpi = '<?xml version="1.0" encoding="UTF-8"?>' + LE + '<CONFIG><ProjectOptions>' +
    '<General><SessionStorage Value="InProjectDir"/><Title Value="Trndi"/></General>' +
    '<VersionInfo><UseVersionInfo Value="True"/><MajorVersionNr Value="23"/>' +
    '<BuildNr Value="248"/></VersionInfo>' +
    '<BuildModes><Item Name="No Ext (Release)" Default="True"/>' +
    '<Item Name="Extensions (Debug)"><CompilerOptions><Target><Filename Value="Trndi"/></Target>' +
    '<SearchPaths><UnitOutputDirectory Value="lib\$(TargetCPU)-$(TargetOS)"/></SearchPaths>' +
    '<CodeGeneration><Optimizations><OptimizationLevel Value="0"/></Optimizations></CodeGeneration>' +
    '<Linking><Debugging><DebugInfoType Value="dsDwarf3"/></Debugging></Linking>' +
    '<Other><CustomOptions Value="-dEXT"/></Other></CompilerOptions></Item>' +
    '<Item Name="GTK3"><MacroValues Count="1"><Macro3 Name="LCLWidgetType" Value="gtk3"/>' +
    '</MacroValues><CompilerOptions><Target><Filename Value="Trndi"/></Target>' +
    '<CodeGeneration><TargetOS Value="linux"/><TargetCPU Value="x86_64"/>' +
    '<SmartLinkUnit Value="True"/><Optimizations><OptimizationLevel Value="3"/></Optimizations>' +
    '</CodeGeneration><Linking><Debugging><GenerateDebugInfo Value="False"/>' +
    '<StripSymbols Value="True"/></Debugging></Linking></CompilerOptions></Item></BuildModes>' +
    '<RequiredPackages><Item><PackageName Value="atsynedit_package"/>' +
    '<MinVersion Major="2" Minor="4" Valid="True"/></Item>' +
    '<Item><PackageName Value="LCL"/></Item><Item><PackageName Value="mypkg"/></Item>' +
    '<Item><PackageName Value="ghostpkg"/></Item></RequiredPackages>' +
    '<Units><Unit><Filename Value="Trndi.lpr"/></Unit><Unit><Filename Value="a.pp"/></Unit></Units>' +
    '</ProjectOptions><CompilerOptions><Target><Filename Value="Trndi"/></Target>' +
    '<CodeGeneration><Optimizations><OptimizationLevel Value="2"/></Optimizations></CodeGeneration>' +
    '<Linking><Debugging><GenerateDebugInfo Value="False"/></Debugging></Linking>' +
    '</CompilerOptions></CONFIG>';

procedure TProjLazarusTest.TestReadProject;
var
  P: TLazProject;
begin
  P := ReadLazProject(TrndiLpi);
  AssertEquals('Trndi', P.Title);
  AssertEquals('23.0.0.248', P.Version);
  AssertEquals('InProjectDir', P.SessionStorage);
  AssertEquals(2, P.Units);
  AssertEquals(3, Length(P.Modes));
  AssertEquals('No Ext (Release)', P.Modes[0].Name);
  AssertTrue(P.Modes[0].IsDefault);
  AssertEquals('the project''s options', '2', P.Modes[0].Optimization);
  AssertEquals('off', P.Modes[0].Debug);
  AssertEquals('Extensions (Debug)', P.Modes[1].Name);
  AssertFalse(P.Modes[1].IsDefault);
  AssertEquals('0', P.Modes[1].Optimization);
  AssertEquals('DWARF 3', P.Modes[1].Debug);
  AssertEquals('-dEXT', P.Modes[1].CustomOptions);
  AssertEquals('lib\$(TargetCPU)-$(TargetOS)', P.Modes[1].UnitOutput);
  AssertEquals('gtk3', P.Modes[2].Widgetset);
  AssertEquals('linux', P.Modes[2].TargetOS);
  AssertEquals('x86_64', P.Modes[2].TargetCPU);
  AssertTrue(P.Modes[2].SmartLink);
  AssertTrue(P.Modes[2].Strip);
  AssertEquals(4, Length(P.Packages));
  AssertEquals('>= 2.4', P.Packages[0].Version);
  AssertEquals('not XML', 0, Length(ReadLazProject('<nope').Modes));
  { Entities ten times each, nine deep: about 30 GB if expanded. }
  AssertEquals('a DOCTYPE is not read', 0, Length(ReadLazProject(
    '<?xml version="1.0"?><!DOCTYPE CONFIG [<!ENTITY a0 "xxxxxxxxxx">' +
    '<!ENTITY a1 "&a0;&a0;&a0;&a0;&a0;&a0;&a0;&a0;&a0;&a0;">' +
    '<!ENTITY a2 "&a1;&a1;&a1;&a1;&a1;&a1;&a1;&a1;&a1;&a1;">' +
    '<!ENTITY a3 "&a2;&a2;&a2;&a2;&a2;&a2;&a2;&a2;&a2;&a2;">' +
    '<!ENTITY a4 "&a3;&a3;&a3;&a3;&a3;&a3;&a3;&a3;&a3;&a3;">' +
    '<!ENTITY a5 "&a4;&a4;&a4;&a4;&a4;&a4;&a4;&a4;&a4;&a4;">' +
    '<!ENTITY a6 "&a5;&a5;&a5;&a5;&a5;&a5;&a5;&a5;&a5;&a5;">' +
    '<!ENTITY a7 "&a6;&a6;&a6;&a6;&a6;&a6;&a6;&a6;&a6;&a6;">' +
    '<!ENTITY a8 "&a7;&a7;&a7;&a7;&a7;&a7;&a7;&a7;&a7;&a7;">' +
    '<!ENTITY a9 "&a8;&a8;&a8;&a8;&a8;&a8;&a8;&a8;&a8;&a8;">]>' +
    '<CONFIG><ProjectOptions><General><Title Value="&a9;"/></General>' +
    '</ProjectOptions></CONFIG>').Modes));
  { No modes listed: Lazarus's one. }
  AssertEquals('Default', ReadLazProject('<CONFIG><ProjectOptions/></CONFIG>').Modes[0].Name);
  { 30 000 levels ended the process in Find's recursion. }
  AssertEquals('nested too deep', 0, Length(ReadLazProject('<?xml version="1.0"?><CONFIG>' +
    DupeString('<a>', 30000) + DupeString('</a>', 30000) +
    '<ProjectOptions><Title Value="x"/></ProjectOptions></CONFIG>').Modes));
  AssertEquals('a package nested too deep', '', ReadLazPackage('<CONFIG>' +
    DupeString('<a>', 30000) + DupeString('</a>', 30000) +
    '<Package><Name Value="p"/></Package></CONFIG>').Name);
end;

procedure TProjLazarusTest.TestReadPackage;
var
  P: TLazPackage;
begin
  P := ReadLazPackage('<CONFIG><Package Version="5"><Name Value="atsynedit_package"/>' +
    '<Author Value="Alexey"/><Description Value="Multi-line editor"/>' +
    '<License Value="MPL 2.0"/><Version Major="2" Minor="28"/>' +
    '<RequiredPkgs Count="2"><Item1><PackageName Value="BGRABitmapPack"/></Item1>' +
    '<Item2><PackageName Value="LCL"/></Item2></RequiredPkgs></Package></CONFIG>');
  AssertEquals('atsynedit_package', P.Name);
  AssertEquals('2.28', P.Version);
  AssertEquals('Multi-line editor', P.Description);
  AssertEquals('BGRABitmapPack LCL', string.Join(' ', P.Requires));
  AssertEquals('11.6.9', ReadLazPackage('<CONFIG><Package><Version Major="11" Minor="6" ' +
    'Release="9"/></Package></CONFIG>').Version);
end;

procedure TProjLazarusTest.TestFindPackages;
var
  F: TStringArray;
  Complete: boolean;
begin
  Put('vendor/a/pkg/a_package.lpk', '<CONFIG/>');
  Put('lib/x86_64-linux/b.lpk', '<CONFIG/>');
  Put('backup/c.lpk', '<CONFIG/>');
  Put('.hidden/d.lpk', '<CONFIG/>');
  Put('one/two/three/four/five/six/e.lpk', '<CONFIG/>');
  Put('mine.lpk', '<CONFIG/>');
  F := FindLazPackages(FDir, Complete);
  AssertTrue('all of it seen', Complete);
  AssertEquals('mine.lpk vendor/a/pkg/a_package.lpk', string.Join(' ', F));
  {$IFDEF UNIX}
  { Committed links: to . (walked again at every level before) and to
    a file; neither is followed. }
  AssertEquals(0, fpSymlink('.', PChar(FDir + PathDelim + 'loop')));
  AssertEquals(0, fpSymlink('..', PChar(FDir + PathDelim + 'vendor' + PathDelim + 'up')));
  AssertEquals(0, fpSymlink('mine.lpk', PChar(FDir + PathDelim + 'linked.lpk')));
  try
    F := FindLazPackages(FDir, Complete);
    AssertEquals('mine.lpk vendor/a/pkg/a_package.lpk', string.Join(' ', F));
  finally
    { Before TearDown's RemoveTree, which would follow them. }
    fpUnlink(PChar(FDir + PathDelim + 'loop'));
    fpUnlink(PChar(FDir + PathDelim + 'vendor' + PathDelim + 'up'));
    fpUnlink(PChar(FDir + PathDelim + 'linked.lpk'));
  end;
  {$ENDIF}
  AssertTrue(IsLazarusPackage('lcl'));
  AssertFalse(IsLazarusPackage('atsynedit_package'));
end;

procedure TProjLazarusTest.TestCommandsPerMode;
var
  C: TGittanProjectCommands;
begin
  Put('Trndi.lpi', TrndiLpi);
  C := TGittanLazarusKind.Commands(FDir);
  AssertEquals(3, Length(C));
  AssertEquals('build:No Ext (Release)', C[0].Name);
  {$IFDEF WINDOWS}
  AssertTrue('quoted for the shell: ' + C[0].Command,
    Pos('--bm="No Ext (Release)" Trndi.lpi', C[0].Command) > 0);
  {$ELSE}
  AssertTrue('quoted for the shell: ' + C[0].Command,
    Pos('--bm=''No Ext (Release)'' Trndi.lpi', C[0].Command) > 0);
  {$ENDIF}
  AssertEquals('build:GTK3', C[2].Name);
  AssertTrue(Pos('--bm=GTK3 Trndi.lpi', C[2].Command) > 0);
end;

type
  { A context with a submodule at vendor/a that moved since the tag. }
  TFakeContext = class(TGittanProjectContext)
  public
    function Submodules: TGittanSubmodules; override;
    function GitlinkAt(const APath, ARef: string): string; override;
    function Describe(const APath, ACommit: string): string; override;
    function ReadAt(const APath: string): string; override;
    function CountMoved(const APath, AOld, ATo: string; out AAdded, ARemoved: integer): boolean;
      override;
  end;

function TFakeContext.CountMoved(const APath, AOld, ATo: string;
  out AAdded, ARemoved: integer): boolean;
begin
  AAdded := 8;
  ARemoved := 0;
  Result := (APath = 'vendor/a') and (AOld = 'aaaaaaaaaa') and (ATo = 'bbbbbbbbbb');
end;

function TFakeContext.Submodules: TGittanSubmodules;
begin
  { The second one is left in .gitmodules alone, which is no submodule. }
  SetLength(Result, 2);
  Result[1] := Default(TGittanSubmodule);
  Result[1].Path := 'vendor/gone';
  Result[0] := Default(TGittanSubmodule);
  Result[0].Path := 'vendor/a';
  Result[0].Url := 'https://example.com/a.git';
  Result[0].Recorded := 'bbbbbbbbbb';
end;

function TFakeContext.GitlinkAt(const APath, ARef: string): string;
begin
  if (APath = 'vendor/a') and (ARef = 'v1') then
    Result := 'aaaaaaaaaa'
  else
    Result := '';
end;

function TFakeContext.Describe(const APath, ACommit: string): string;
begin
  if ACommit = 'aaaaaaaaaa' then
    Result := '2.0'
  else
    Result := '2.1';
end;

function TFakeContext.ReadAt(const APath: string): string;
begin
  { At the tag the project required LCL and a package since dropped. }
  Result := '<CONFIG><ProjectOptions><RequiredPackages><Item><PackageName Value="LCL"/></Item>' +
    '<Item><PackageName Value="atsynedit_package"/></Item>' +
    '<Item><PackageName Value="oldpkg"/></Item></RequiredPackages></ProjectOptions></CONFIG>';
end;

procedure TProjLazarusTest.TestSection;
var
  C: TFakeContext;
  Tracked: TStringList;
  Sec: TGittanProjectSection;
  Modes, Pkgs, Checks: TGittanProjectBlock;
  i: integer;
begin
  Put('Trndi.lpi', TrndiLpi);
  Put('vendor/a/atsynedit/atsynedit_package.lpk', '<CONFIG><Package><Name Value="atsynedit_package"/>' +
    '<Description Value="Editor"/><Version Major="2" Minor="28"/></Package></CONFIG>');
  Put('src/mypkg.lpk', '<CONFIG><Package><Version Major="1"/></Package></CONFIG>');
  Tracked := TStringList.Create;
  try
    Tracked.Add('Trndi.lps');
    C := TFakeContext.Create(FDir, 'v1', Tracked);
  finally
    Tracked.Free;
  end;
  try
    Sec := TGittanLazarusKind.Section(C, 'Trndi.lpi');
  finally
    C.Free;
  end;
  AssertEquals('Trndi.lpi', Sec.Detail);
  AssertTrue('the title, the version and so on', Sec.Blocks[0].Kind = pbLine);
  AssertEquals('version 23.0.0.248', Sec.Blocks[0].Rows[0].Cells[1].Text);
  { mypkg and ghostpkg added, the version of atsynedit asked for, oldpkg
    removed, and the submodule moved. }
  AssertEquals('5 changed since v1', Sec.State);
  for i := 0 to High(Sec.Blocks) do
    if Sec.Blocks[i].Title = 'Build modes' then
      Modes := Sec.Blocks[i]
    else if Sec.Blocks[i].Title = 'Packages' then
      Pkgs := Sec.Blocks[i]
    else if Sec.Blocks[i].Kind = pbChecks then
      Checks := Sec.Blocks[i];
  AssertEquals(3, Length(Modes.Rows));
  AssertEquals('No Ext (Release) · default', Modes.Rows[0].Cells[0].Text);
  AssertEquals('-O2', Modes.Rows[0].Cells[3].Text);
  AssertEquals('x86_64-linux · gtk3', Modes.Rows[2].Cells[2].Text);
  AssertEquals('-O3 · smart link', Modes.Rows[2].Cells[3].Text);
  AssertEquals('off · stripped', Modes.Rows[2].Cells[4].Text);
  AssertTrue(Modes.Rows[1].Cells[5].Style = psButton);
  AssertEquals('build:Extensions (Debug)', Modes.Rows[1].Cells[5].CommandName);
  AssertEquals(5, Length(Pkgs.Rows));
  { atsynedit: in the submodule, its version, the move. }
  AssertEquals('vendor/a @ 2.1', Pkgs.Rows[0].Cells[2].Text);
  AssertEquals('2.28', Pkgs.Rows[0].Cells[3].Text);
  AssertEquals('Editor', Pkgs.Rows[0].Cells[0].Hint);
  AssertEquals('the min version wins over the move: it is the dependency''s own change',
    'any → >= 2.4', Pkgs.Rows[0].Cells[4].Text);
  AssertEquals('Lazarus', Pkgs.Rows[1].Cells[2].Text);
  AssertEquals('src/mypkg.lpk', Pkgs.Rows[2].Cells[2].Text);
  AssertEquals('added', Pkgs.Rows[2].Cells[4].Text);
  AssertEquals('not found', Pkgs.Rows[3].Cells[2].Text);
  AssertTrue(Pkgs.Rows[3].Cells[2].Style = psWarn);
  AssertEquals('oldpkg', Pkgs.Rows[4].Cells[0].Text);
  AssertEquals('removed', Pkgs.Rows[4].Cells[4].Text);
  { The .lps tracked and ghostpkg found nowhere. }
  AssertEquals(2, Length(Checks.Checks));
  AssertEquals('*.lps', Checks.Checks[0].IgnorePattern);
  AssertTrue(Pos('ghostpkg', Checks.Checks[1].Text) > 0);
end;

procedure TProjLazarusTest.TestSectionMove;
var
  C: TFakeContext;
  Sec: TGittanProjectSection;
  Infos: TGittanSubmoduleInfos;
  i: integer;
begin
  { The same packages as at the tag: the move alone is the change. }
  Put('a.lpi', '<CONFIG><ProjectOptions><RequiredPackages><Item><PackageName Value="LCL"/></Item>' +
    '<Item><PackageName Value="atsynedit_package"/></Item>' +
    '<Item><PackageName Value="oldpkg"/></Item></RequiredPackages></ProjectOptions></CONFIG>');
  Put('vendor/a/atsynedit_package.lpk', '<CONFIG/>');
  Put('oldpkg.lpk', '<CONFIG/>');
  C := TFakeContext.Create(FDir, 'v1', nil);
  SetLength(Infos, 1);
  Infos[0] := Default(TGittanSubmoduleInfo);
  Infos[0].Path := 'vendor/a';
  Infos[0].State := smBehind;
  Infos[0].Behind := 3;
  C.Remotes := Infos;
  try
    Sec := TGittanLazarusKind.Section(C, 'a.lpi');
  finally
    C.Free;
  end;
  AssertEquals('1 changed since v1', Sec.State);
  for i := 0 to High(Sec.Blocks) do
    if Sec.Blocks[i].Title = 'Packages' then
    begin
      AssertEquals('Since v1', Sec.Blocks[i].Columns[4]);
      AssertEquals('2.0 → 2.1 · 8 commits', Sec.Blocks[i].Rows[1].Cells[4].Text);
      AssertTrue(Sec.Blocks[i].Rows[1].Cells[4].Style = psLink);
      AssertEquals('vendor/a', Sec.Blocks[i].Rows[1].Cells[4].Submodule);
      AssertEquals('aaaaaaaaaa', Sec.Blocks[i].Rows[1].Cells[4].SinceCommit);
      { What the remote holds, from the context. }
      AssertEquals('3 behind', Sec.Blocks[i].Rows[1].Cells[5].Text);
      AssertTrue(Sec.Blocks[i].Rows[1].Cells[5].Style = psWarn);
      AssertEquals('vendor/a', Sec.Blocks[i].Rows[1].Cells[5].Submodule);
      AssertEquals('', Sec.Blocks[i].Rows[1].Cells[5].SinceCommit);
      AssertEquals('no submodule', '', Sec.Blocks[i].Rows[0].Cells[5].Text);
    end;
end;

procedure TProjLazarusTest.TestBuiltFile;
var
  Time: TDateTime;
  Size: int64;
  Sec: TGittanProjectSection;
  C: TFakeContext;
  i, Lines: integer;
begin
  Put('out/app', '12345');
  Put('tool.exe', '123');
  AssertEquals('out/app', BuiltFile(FDir, 'out/app', Time, Size));
  AssertEquals(5, Size);
  AssertTrue('just written', Abs(Now - Time) < 1 / 24);
  AssertEquals('out/app', BuiltFile(FDir, 'out\app', Time, Size));
  AssertEquals('tool.exe', BuiltFile(FDir, 'tool', Time, Size));
  AssertEquals('a folder is none', '', BuiltFile(FDir, 'out', Time, Size));
  AssertEquals('', BuiltFile(FDir, 'gone', Time, Size));
  AssertEquals('', BuiltFile(FDir, '', Time, Size));
  AssertEquals('not outside the root', '', BuiltFile(FDir + '/out', '../tool.exe', Time, Size));
  AssertEquals('', BuiltFile(FDir, '\\host\share\app', Time, Size));
  AssertEquals('', BuiltFile(FDir, 'out/$(TargetOS)', Time, Size));
  AssertEquals('no pattern', '', BuiltFile(FDir, 'out/*', Time, Size));
  { Two modes that build the same file have one line. }
  Put('a.lpi', '<CONFIG><ProjectOptions><BuildModes><Item Name="Default" Default="True"/>' +
    '<Item Name="Release"><CompilerOptions><Target><Filename Value="out/app"/></Target>' +
    '</CompilerOptions></Item></BuildModes></ProjectOptions><CompilerOptions><Target>' +
    '<Filename Value="out/app"/></Target></CompilerOptions></CONFIG>');
  C := TFakeContext.Create(FDir, '', nil);
  try
    Sec := TGittanLazarusKind.Section(C, 'a.lpi');
  finally
    C.Free;
  end;
  Lines := 0;
  for i := 0 to High(Sec.Blocks) do
    if Sec.Blocks[i].Kind = pbLine then
    begin
      Inc(Lines);
      AssertEquals(1, Length(Sec.Blocks[i].Rows));
      AssertEquals('out/app', Sec.Blocks[i].Rows[0].Cells[0].Text);
      AssertEquals('1 KB', Sec.Blocks[i].Rows[0].Cells[2].Text);
    end;
  AssertEquals(1, Lines);
end;

procedure TProjLazarusTest.TestIndirect;
var
  C: TFakeContext;
  Sec: TGittanProjectSection;
  Rows: TGittanProjectRows;
  i: integer;

  function Lpk(const ARequires: string): string;
  begin
    Result := '<CONFIG><Package><RequiredPkgs><Item1><PackageName Value="' + ARequires +
      '"/></Item1><Item2><PackageName Value="LCL"/></Item2></RequiredPkgs></Package></CONFIG>';
  end;

begin
  { one requires two, two requires three, three requires one again and
    nothing found is left out. }
  Put('a.lpi', '<CONFIG><ProjectOptions><RequiredPackages><Item><PackageName Value="one"/></Item>' +
    '</RequiredPackages></ProjectOptions></CONFIG>');
  Put('one.lpk', Lpk('two'));
  Put('vendor/a/two.lpk', Lpk('three'));
  Put('three.lpk', Lpk('ONE'));
  Put('unused.lpk', Lpk('nowhere'));
  C := TFakeContext.Create(FDir, '', nil);
  try
    Sec := TGittanLazarusKind.Section(C, 'a.lpi');
  finally
    C.Free;
  end;
  Rows := nil;
  for i := 0 to High(Sec.Blocks) do
    if Sec.Blocks[i].Title = 'Packages' then
      Rows := Sec.Blocks[i].Rows;
  AssertEquals(4, Length(Rows));
  AssertEquals('one', Rows[0].Cells[0].Text);
  AssertEquals('Required by these', Rows[1].Heading);
  AssertEquals('two', Rows[2].Cells[0].Text);
  AssertTrue(Rows[2].Cells[0].Style = psDim);
  AssertEquals('Required by one', Rows[2].Cells[0].Hint);
  AssertEquals('vendor/a @ 2.1', Rows[2].Cells[2].Text);
  AssertEquals('three', Rows[3].Cells[0].Text);
  AssertEquals('Required by two', Rows[3].Cells[0].Hint);
end;

initialization
  RegisterTest(TProjLazarusTest);

end.
