unit testextfs;

{** Tests of gittan.ext.fs: real paths through links and "..", the scope
  of @paths (a link out of it, a name that only starts like a folder of
  it), and the operations of Gittan.fs in a temporary folder. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.ext.fs, gittan.ext.folder;

type
  TExtFsTest = class(TTestCase)
  private
    FDir, FReal: string;
    procedure NeedHeld;
    function P(const AName: string): string;
    function Op(const APatterns: array of string; const AOp, APath: string;
      const AData: string = ''): string;
    function Refused(const APatterns: array of string; const AOp, APath: string;
      const AData: string = ''): string;
    procedure Put(const AName, AText: string);
    function ReadText(const APatterns: array of string; const APath: string): string;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestUnavailable;
    procedure TestRealPath;
    procedure TestRealPathThroughLinks;
    procedure TestLeadsIntoFolder;
    procedure TestScope;
    procedure TestLinkOutOfScope;
    procedure TestReadWrite;
    procedure TestListAndStat;
    procedure TestMkdir;
    procedure TestRemove;
    procedure TestReadOnly;
    procedure TestStatExactName;
    procedure TestBackslash;
    procedure TestSpecialFile;
    procedure TestUnreadable;
    procedure TestStatOfLink;
    procedure TestGrantOfLink;
    procedure TestAppendRace;
    procedure TestAbandoned;
    procedure TestNul;
    procedure TestTildeFile;
    procedure TestGitFolder;
    procedure TestGitDirByName;
    procedure TestGuarded;
    procedure TestRunsPrograms;
    procedure TestBackOverFile;
    procedure TestWildInFolderName;
    procedure TestLeadsElsewhere;
    procedure TestLeadNamesEntry;
    procedure TestAskedAgain;
    procedure TestGitByCase;
    procedure TestFolderSwapped;
    {$IFDEF WINDOWS}
    procedure TestHeldMadeJunction;
    procedure TestPlainNames;
    {$ENDIF}
    procedure TestNewFileMode;
    procedure TestNamedAsFolder;
    procedure TestLinkNamesFolder;
    procedure TestHardLink;
    procedure TestCaseOfFolder;
    procedure TestCaseOfMount;
  end;

implementation

uses
  {$IFDEF UNIX}BaseUnix,{$ENDIF} {$IFDEF WINDOWS}Windows,{$ENDIF}
  {$IF DEFINED(WINDOWS) OR DEFINED(DARWIN)}Process,{$ENDIF} fpjson, testhelpers;

function AlwaysAbandoned: boolean;
begin
  Result := True;
end;

function Arr(const A: array of string): TStringArray;
var
  i: integer;
begin
  Result := nil;
  SetLength(Result, Length(A));
  for i := 0 to High(A) do
    Result[i] := A[i];
end;

type
  { One append to a file, from a thread of its own. }
  TAppender = class(TThread)
  private
    FPath, FText: string;
  protected
    procedure Execute; override;
  public
    Error: string;
    constructor Create(const APath, AText: string);
  end;

constructor TAppender.Create(const APath, AText: string);
begin
  FPath := APath;
  FText := AText;
  inherited Create(True);
end;

procedure TAppender.Execute;
begin
  try
    ExtFsRun(Arr([ExtractFileDir(FPath)]), 'append', FPath, FText);
  except
    on E: Exception do
      Error := E.Message;
  end;
end;

procedure TExtFsTest.SetUp;
var
  Err: string;
begin
  Err := '';
  FDir := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-extfs-' +
    IntToStr(GetProcessID) + '-' + IntToStr(Random(MaxInt));
  ForceDirectories(FDir + PathDelim + 'in');
  ForceDirectories(FDir + PathDelim + 'out');
  { The temporary folder is behind a link on macOS (/var is
    /private/var), which the real paths go through. }
  AssertTrue('real: ' + Err, ExtRealPath(FDir, FReal, Err));
end;

procedure TExtFsTest.TearDown;
begin
  RemoveTree(FDir);
end;

{ The operations are refused where no folder is held, so a test of them
  has nothing to test there. }
procedure TExtFsTest.NeedHeld;
begin
  if not ExtFolderHeld then
    Ignore('Gittan.fs works only where a folder is held');
end;

{ Where no folder is held every operation is refused, read too. }
procedure TExtFsTest.TestUnavailable;
var
  Message: string;
begin
  if ExtFolderHeld then
    Exit;
  Message := '';
  try
    ExtFsRun(Arr([FDir]), 'read', P('in/a.txt'), '');
  except
    on E: Exception do
      Message := E.Message;
  end;
  AssertTrue(Message, Pos('not on this system', Message) > 0);
end;

function TExtFsTest.P(const AName: string): string;
begin
  Result := FDir + PathDelim + SetDirSeparators(AName);
end;

function TExtFsTest.Op(const APatterns: array of string; const AOp, APath: string;
  const AData: string): string;
var
  Data: TJSONData;
begin
  NeedHeld;
  Data := GetJSON(ExtFsRun(Arr(APatterns), AOp, APath, AData));
  try
    Result := TJSONObject(Data).Elements['value'].AsJSON;
  finally
    Data.Free;
  end;
end;

function TExtFsTest.Refused(const APatterns: array of string; const AOp, APath: string;
  const AData: string): string;
begin
  NeedHeld;
  Result := '';
  try
    ExtFsRun(Arr(APatterns), AOp, APath, AData);
  except
    on E: Exception do
      Exit(E.Message);
  end;
  Fail(AOp + ' ' + APath + ' was not refused');
end;

function TExtFsTest.ReadText(const APatterns: array of string; const APath: string): string;
var
  Data: TJSONData;
begin
  NeedHeld;
  Data := GetJSON(ExtFsRun(Arr(APatterns), 'read', APath, ''));
  try
    Result := TJSONObject(Data).Strings['value'];
  finally
    Data.Free;
  end;
end;

{ The bytes of the file AFileName. }
function ReadFileToString(const AFileName: string): string;
var
  F: TFileStream;
begin
  Result := '';
  F := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, F.Size);
    if F.Size > 0 then
      F.ReadBuffer(Result[1], F.Size);
  finally
    F.Free;
  end;
end;

procedure TExtFsTest.Put(const AName, AText: string);
var
  F: TFileStream;
begin
  F := TFileStream.Create(P(AName), fmCreate);
  try
    if AText <> '' then
      F.WriteBuffer(AText[1], Length(AText));
  finally
    F.Free;
  end;
end;

{ A separator or a "." after a file's name makes it a folder's, and there
  is none. }
procedure TExtFsTest.TestNamedAsFolder;
var
  After: string;
begin
  Put('in/note.txt', 'old');
  for After in TStringArray.Create('/', '/.', '/./', '//') do
  begin
    Refused([P('in')], 'write', P('in/note.txt') + After, 'new');
    Refused([P('in')], 'append', P('in/note.txt') + After, 'new');
    Refused([P('in')], 'read', P('in/note.txt') + After);
    AssertEquals('stat ' + After, 'null', Op([P('in')], 'stat', P('in/note.txt') + After));
    AssertTrue('a folder ' + After, Op([P('in')], 'stat', P('in') + After) <> 'null');
  end;
  AssertEquals('kept', 'old', ReadFileToString(P('in/note.txt')));
  Refused([P('in')], 'write', P('in/none') + '/', 'new');
  AssertFalse('none made', FileExists(P('in/none')));
  Op([P('in')], 'mkdir', P('in/made') + '/');
  AssertTrue('mkdir', DirectoryExists(P('in/made')));
end;

{ A link written as leading to a folder leads to no file, as the system
  has it. }
procedure TExtFsTest.TestLinkNamesFolder;
{$IFDEF UNIX}
var
  Target: string;
begin
  Put('in/victim', 'old');
  Put('in/plain', 'old');
  for Target in TStringArray.Create('victim/', 'victim/.', P('in/victim') + '/') do
  begin
    FpUnlink(P('in/link'));
    AssertEquals(0, FpSymlink(PChar(Target), PChar(P('in/link'))));
    Refused([P('in')], 'write', P('in/link'), 'new');
    Refused([P('in')], 'append', P('in/link'), 'new');
    Refused([P('in')], 'read', P('in/link'));
    AssertEquals('kept', 'old', ReadFileToString(P('in/victim')));
    AssertTrue('the link itself', Op([P('in')], 'stat', P('in/link')) <> 'null');
  end;
  { Through another link too. }
  AssertEquals(0, FpSymlink('link', PChar(P('in/again'))));
  Refused([P('in')], 'write', P('in/again'), 'new');
  Op([P('in')], 'remove', P('in/link'));
  AssertTrue('the link alone went', FileExists(P('in/victim')));
  AssertEquals(0, FpSymlink('plain', PChar(P('in/link'))));
  Op([P('in')], 'write', P('in/link'), 'new');
  AssertEquals('a file''s link', 'new', ReadFileToString(P('in/plain')));
end;
{$ELSE}
begin
  Ignore('links made on Unix alone');
end;
{$ENDIF}

{ A file with a name outside the paths too is neither written, as that
  one would change with it, nor read, as that one may not be. }
procedure TExtFsTest.TestHardLink;
{$IFDEF UNIX}
begin
  Put('out/secret', 'old');
  if FpLink(PChar(P('out/secret')), PChar(P('in/name'))) <> 0 then
    Ignore('the file system has no hard links');
  AssertTrue(Pos('hard link', Refused([P('in')], 'write', P('in/name'), 'new')) > 0);
  AssertTrue(Pos('hard link', Refused([P('in')], 'append', P('in/name'), 'new')) > 0);
  AssertTrue(Pos('hard link', Refused([P('in')], 'read', P('in/name'))) > 0);
  AssertTrue(Pos('hard link', Refused([P('in/name') + ' (read)'], 'read', P('in/name'))) > 0);
  AssertEquals('kept', 'old', ReadFileToString(P('out/secret')));
  Op([P('in')], 'remove', P('in/name'));
  Op([P('in')], 'write', P('in/name'), 'new');
  AssertEquals('a file of its own', 'old', ReadFileToString(P('out/secret')));
end;
{$ELSE}
begin
  Ignore('hard links made on Unix alone');
end;
{$ENDIF}

{ On Windows a folder may tell names apart by case, and then a grant of
  one of its names is none of the other. }
procedure TExtFsTest.TestCaseOfFolder;
{$IFDEF WINDOWS}
var
  Output: string;
begin
  ForceDirectories(P('in/case'));
  Put('in/plain.txt', 'p');
  AssertEquals('another case', '"p"', Op([P('in/PLAIN.txt')], 'read', P('in/plain.txt')));
  if not RunCommand('fsutil.exe', ['file', 'setCaseSensitiveInfo', P('in/case'), 'enable'],
    Output) then
    Ignore('no folder can be made to tell names apart here: ' + Trim(Output));
  Put('in/case/a.txt', 'small');
  Put('in/case/A.txt', 'large');
  AssertEquals('granted', '"small"', Op([P('in/case/a.txt')], 'read', P('in/case/a.txt')));
  Refused([P('in/case/a.txt')], 'read', P('in/case/A.txt'));
end;
{$ELSE}
begin
  Ignore('folders differ in this on Windows only');
end;
{$ENDIF}

{ A volume that ignores case, mounted in a folder of one that tells names
  apart: a grant of a folder there is none of the folder by the same name
  in capitals, while case is ignored in the mounted one. }
procedure TExtFsTest.TestCaseOfMount;
{$IFDEF DARWIN}

  { A volume of the file system AKind at AAt. }
  function Mounted(const AName, AKind, AAt: string): boolean;
  var
    Output: string;
  begin
    ForceDirectories(AAt);
    Result := RunCommand('hdiutil', ['create', '-quiet', '-size', '4m', '-fs', AKind,
      '-volname', AName, FDir + '/' + AName + '.dmg'], Output) and
      RunCommand('hdiutil', ['attach', '-quiet', '-nobrowse', '-mountpoint', AAt,
      FDir + '/' + AName + '.dmg'], Output);
  end;

var
  Output: string;
  Outer, Inner: boolean;
begin
  Inner := False;
  Outer := Mounted('outer', 'Case-sensitive HFS+', P('outer'));
  try
    if Outer then
    begin
      ForceDirectories(P('outer/CASE/m'));
      Inner := Mounted('inner', 'HFS+', P('outer/case/m'));
    end;
    if not Inner then
      Ignore('no volume could be mounted here');
    Put('outer/case/m/a.txt', 'small');
    AssertEquals('granted', '"small"', Op([P('outer/case')], 'read', P('outer/case/m/a.txt')));
    AssertEquals('another case where it is ignored', '"small"',
      Op([P('outer/case/m/A.TXT')], 'read', P('outer/case/m/a.txt')));
    AssertEquals('by a wildcard too', '"small"',
      Op([P('outer/case/m/A.*')], 'read', P('outer/case/m/a.txt')));
    Refused([P('outer/CASE/m')], 'read', P('outer/case/m/a.txt'));
    Refused([P('outer/CASE')], 'read', P('outer/case/m/a.txt'));
    Refused([P('outer/CA*')], 'read', P('outer/case/m/a.txt'));
    { .GIT is git's where case is ignored alone. }
    Op([P('outer')], 'mkdir', P('outer/.GIT'));
    Op([P('outer')], 'write', P('outer/.GIT/report.txt'), 'x');
    Refused([P('outer')], 'write', P('outer/.git/config'), 'x');
    Refused([P('outer')], 'mkdir', P('outer/case/m/.GIT'));
  finally
    if Inner then
      RunCommand('hdiutil', ['detach', '-quiet', '-force', P('outer/case/m')], Output);
    if Outer then
      RunCommand('hdiutil', ['detach', '-quiet', '-force', P('outer')], Output);
  end;
end;
{$ELSE}
begin
  Ignore('volumes made on macOS alone');
end;
{$ENDIF}

procedure TExtFsTest.TestRealPath;
var
  Real, Err: string;
begin
  AssertTrue(ExtRealPath(P('in/../in/./f.txt'), Real, Err));
  AssertEquals('dots', FReal + PathDelim + 'in' + PathDelim + 'f.txt', Real);
  AssertTrue(ExtRealPath(P('new/deeper'), Real, Err));
  AssertEquals('not there yet', FReal + PathDelim + 'new' + PathDelim + 'deeper', Real);
  AssertFalse('relative', ExtRealPath('in/f.txt', Real, Err));
  AssertTrue('says so', Pos('not absolute', Err) > 0);
  AssertFalse('a NUL', ExtRealPath(P('in') + #0 + 'x', Real, Err));
  AssertTrue('home', ExtRealPath('~', Real, Err));
  AssertTrue('home is a folder', DirectoryExists(Real));
end;

procedure TExtFsTest.TestLeadsIntoFolder;
var
  Home: string;
begin
  Home := FDir + PathDelim + 'in';
  AssertTrue(LeadsIntoFolder(Home, Home + PathDelim + 'a.png'));
  AssertFalse(LeadsIntoFolder(Home, FDir + PathDelim + 'out' + PathDelim + 'a.png'));
  AssertFalse(LeadsIntoFolder('', Home + PathDelim + 'a.png'));
  AssertTrue('the folder itself', LeadsIntoFolder(Home, Home));
  AssertFalse('the one it is in', LeadsIntoFolder(Home, FDir));
  {$IFDEF UNIX}
  AssertEquals(0, FpSymlink('a.png', PChar(Home + '/b.png')));
  AssertEquals(0, FpSymlink('../out', PChar(Home + '/away')));
  AssertEquals(0, FpSymlink('in', PChar(FDir + '/also')));
  AssertTrue('a link inside', LeadsIntoFolder(Home, Home + '/b.png'));
  AssertFalse('a folder''s link out', LeadsIntoFolder(Home, Home + '/away/a.png'));
  AssertTrue('a link to the folder', LeadsIntoFolder(Home, FDir + '/also'));
  AssertTrue('the folder a link itself', LeadsIntoFolder(FDir + '/also', FDir + '/also/a.png'));
  {$ENDIF}
end;

procedure TExtFsTest.TestRealPathThroughLinks;
{$IFDEF UNIX}
var
  Real, Err: string;
begin
  AssertEquals(0, fpSymlink('in', PChar(P('rel'))));
  AssertEquals(0, fpSymlink(PChar(P('out')), PChar(P('in/abs'))));
  AssertEquals(0, fpSymlink('loop2', PChar(P('loop1'))));
  AssertEquals(0, fpSymlink('loop1', PChar(P('loop2'))));
  AssertTrue(ExtRealPath(P('rel/f.txt'), Real, Err));
  AssertEquals('relative link', FReal + '/in/f.txt', Real);
  AssertTrue(ExtRealPath(P('in/abs/f.txt'), Real, Err));
  AssertEquals('absolute link', FReal + '/out/f.txt', Real);
  { ".." after a link goes up from where the link leads, as the system
    takes it, not from the link's own folder. }
  AssertTrue(ExtRealPath(P('in/abs/../in'), Real, Err));
  AssertEquals('dots after a link', FReal + '/in', Real);
  AssertFalse('a loop', ExtRealPath(P('loop1/x'), Real, Err));
  AssertTrue('says so', Pos('too many links', Err) > 0);
end;
{$ELSE}
begin
  Ignore('symbolic links are made on Unix only');
end;
{$ENDIF}

procedure TExtFsTest.TestScope;
var
  S: TStringArray;
begin
  S := Arr([P('in')]);
  AssertTrue('the folder', ExtPathInScope(S, FReal + PathDelim + 'in'));
  AssertTrue('in it', ExtPathInScope(S, FReal + PathDelim + 'in' + PathDelim + 'a' +
    PathDelim + 'b'));
  AssertFalse('a name that starts like it', ExtPathInScope(S, FReal + PathDelim + 'inside'));
  AssertFalse('beside it', ExtPathInScope(S, FReal + PathDelim + 'out'));
  AssertFalse('above it', ExtPathInScope(S, FReal));
  S := Arr([P('n*.md')]);
  AssertTrue('a wildcard', ExtPathInScope(S, FReal + PathDelim + 'notes.md'));
  AssertFalse('not the wildcard', ExtPathInScope(S, FReal + PathDelim + 'notes.txt'));
  AssertFalse('none', ExtPathInScope(nil, FReal));
  AssertFalse('a relative pattern', ExtPathInScope(Arr(['in']), FReal + PathDelim + 'in'));
  { Another case is the same folder where the volume ignores case (the
    RTL says macOS does not), and another folder where it does not. }
  S := Arr([P('in')]);
  AssertEquals('another case', DirectoryExists(P('IN')),
    ExtPathInScope(S, FReal + PathDelim + 'IN' + PathDelim + 'a'));
end;

procedure TExtFsTest.TestLinkOutOfScope;
{$IFDEF UNIX}
var
  Msg: string;
begin
  Put('out/secret.txt', 'secret');
  AssertEquals(0, fpSymlink(PChar(P('out')), PChar(P('in/esc'))));
  AssertEquals(0, fpSymlink(PChar(P('out/secret.txt')), PChar(P('in/s.txt'))));
  Msg := Refused([P('in')], 'read', P('in/esc/secret.txt'));
  AssertTrue('through a folder link: ' + Msg, Pos('outside', Msg) > 0);
  Refused([P('in')], 'read', P('in/s.txt'));
  Refused([P('in')], 'write', P('in/s.txt'), 'changed');
  Refused([P('in')], 'read', P('in/../out/secret.txt'));
  AssertEquals('untouched', 'secret', ReadFileToString(P('out/secret.txt')));
  { The link itself is in the folder: remove takes it, not its file. }
  Op([P('in')], 'remove', P('in/s.txt'));
  AssertTrue('the file stays', FileExists(P('out/secret.txt')));
end;
{$ELSE}
begin
  Ignore('symbolic links are made on Unix only');
end;
{$ENDIF}

procedure TExtFsTest.TestReadWrite;
var
  Msg: string;
begin
  AssertEquals('write', 'null', Op([P('in')], 'write', P('in/a.txt'), 'one'#10'två'#10));
  AssertEquals('read', 'one'#10'två'#10, ReadText([P('in')], P('in/a.txt')));
  Op([P('in')], 'append', P('in/a.txt'), 'three');
  Op([P('in')], 'append', P('in/b.txt'), 'new');
  AssertEquals('appended', 'one'#10'två'#10'three', ReadFileToString(P('in/a.txt')));
  AssertEquals('append makes it', 'new', ReadFileToString(P('in/b.txt')));
  Op([P('in')], 'write', P('in/a.txt'), 'over');
  AssertEquals('overwritten', 'over', ReadFileToString(P('in/a.txt')));
  Msg := Refused([P('in')], 'write', P('out/a.txt'), 'x');
  AssertTrue('outside: ' + Msg, Pos('Gittan.fs.write: ', Msg) = 1);
  AssertFalse('not written', FileExists(P('out/a.txt')));
  Msg := Refused([P('in')], 'read', P('in'));
  AssertTrue('a folder: ' + Msg, Pos('is a folder', Msg) > 0);
  Msg := Refused([P('in')], 'read', P('in/none.txt'));
  AssertTrue('missing: ' + Msg, Pos('does not exist', Msg) > 0);
  Msg := Refused([P('in')], 'write', P('in/no/a.txt'), 'x');
  AssertTrue('no folder: ' + Msg, Pos('does not exist', Msg) > 0);
  Refused([P('in')], 'read', 'in/a.txt');
  Refused([P('in')], 'read', '');
  Refused([P('in')], 'chmod', P('in/a.txt'));
end;

{ Work of an extension unloaded since it was let in changes nothing on
  the disk; it may still read. }
procedure TExtFsTest.TestAbandoned;
var
  Msg: string;
  Was: function: boolean;
begin
  Put('in/a.txt', 'a');
  Was := ExtFsAbandoned;
  ExtFsAbandoned := @AlwaysAbandoned;
  try
    Msg := Refused([P('in')], 'write', P('in/a.txt'), 'x');
    AssertTrue('write: ' + Msg, Pos('unloaded', Msg) > 0);
    Msg := Refused([P('in')], 'append', P('in/b.txt'), 'x');
    AssertTrue('append: ' + Msg, Pos('unloaded', Msg) > 0);
    AssertFalse('not made', FileExists(P('in/b.txt')));
    Msg := Refused([P('in')], 'mkdir', P('in/sub'));
    AssertTrue('mkdir: ' + Msg, Pos('unloaded', Msg) > 0);
    Msg := Refused([P('in')], 'remove', P('in/a.txt'));
    AssertTrue('remove: ' + Msg, Pos('unloaded', Msg) > 0);
    AssertEquals('kept', 'a', ReadText([P('in')], P('in/a.txt')));
  finally
    ExtFsAbandoned := Was;
  end;
end;

{ No operation takes a path with a NUL, which the system would cut. }
procedure TExtFsTest.TestNul;
const
  Ops: array[0..6] of string = ('read', 'write', 'append', 'list', 'stat', 'mkdir', 'remove');
var
  Name, Msg: string;
begin
  Put('in/a.txt', 'a');
  for Name in Ops do
  begin
    Msg := Refused([P('in')], Name, P('in/a.txt') + #0 + '.bak', 'x');
    AssertTrue(Name + ': ' + Msg, Pos('NUL', Msg) > 0);
  end;
  AssertEquals('kept', 'a', ReadText([P('in')], P('in/a.txt')));
end;

{ ~ is the home folder at the start of a path, a name like any other at
  its end. }
procedure TExtFsTest.TestTildeFile;
var
  Msg: string;
begin
  Op([P('in')], 'write', P('in/~'), 'x');
  AssertTrue('made', FileExists(P('in/~')));
  Op([P('in')], 'remove', P('in/~'));
  AssertFalse('gone', FileExists(P('in/~')));
  { The home folder itself, which is not even in scope here. }
  Msg := Refused([P('in')], 'remove', '~');
  AssertTrue('no name: ' + Msg, Pos('names no file', Msg) > 0);
  AssertTrue(ExtIsPathPattern('~'));
  AssertTrue(ExtIsPathPattern('~/notes (read)'));
  AssertFalse('not expanded', ExtIsPathPattern('~notes'));
  AssertFalse('a NUL', ExtIsPathPattern('~/notes'#0'/../private'));
end;

{ What git runs, its hooks and what its config names, is written only
  where a pattern names .git. }
procedure TExtFsTest.TestGitFolder;
var
  Msg: string;
begin
  ForceDirectories(P('in/repo/.git/hooks'));
  Put('in/repo/.git/hooks/pre-commit', 'old');
  Msg := Refused([P('in')], 'write', P('in/repo/.git/hooks/pre-commit'), 'new');
  AssertTrue('says why: ' + Msg, Pos('.git folder', Msg) > 0);
  Refused([P('in')], 'append', P('in/repo/.git/config'), 'new');
  Refused([P('in')], 'remove', P('in/repo/.git/hooks/pre-commit'));
  Refused([P('in')], 'mkdir', P('in/other/.git/hooks'));
  AssertFalse('nothing made', DirectoryExists(P('in/other')));
  Refused([P('in')], 'write', P('in/.git'), 'gitdir: x');
  AssertEquals('read', 'old', ReadText([P('in')], P('in/repo/.git/hooks/pre-commit')));
  Op([P('in')], 'write', P('in/repo/.gitignore'), 'x');
  Op([P('in/repo/.git/hooks')], 'write', P('in/repo/.git/hooks/pre-commit'), 'new');
  AssertEquals('named', 'new', ReadText([P('in')], P('in/repo/.git/hooks/pre-commit')));
  {$IFDEF UNIX}
  { A link to it is no way around. }
  AssertEquals(0, fpSymlink(PChar(P('in/repo/.git')), PChar(P('in/link'))));
  Refused([P('in')], 'write', P('in/link/config'), 'x');
  Refused([P('in/link')], 'write', P('in/link/config'), 'x');
  {$ENDIF}
end;

{ A git directory under another name than .git, told by what is in it,
  is written only where a pattern names it. }
procedure TExtFsTest.TestGitDirByName;
const
  Heads: array[0..1] of string = ('ref:refs/heads/main', 'ref:'#9'refs/heads/main');
var
  Msg, Head: string;
begin
  ForceDirectories(P('in/store/x.gitdir/objects'));
  ForceDirectories(P('in/store/x.gitdir/refs'));
  ForceDirectories(P('in/store/x.gitdir/hooks'));
  Put('in/store/x.gitdir/HEAD', 'ref: refs/heads/main'#10);
  Put('in/store/x.gitdir/config', 'old');
  Msg := Refused([P('in')], 'write', P('in/store/x.gitdir/config'), 'new');
  AssertTrue('says why: ' + Msg, Pos('git''s own', Msg) > 0);
  Refused([P('in')], 'write', P('in/store/x.gitdir/hooks/pre-commit'), 'x');
  Refused([P('in/store/*')], 'write', P('in/store/x.gitdir/config'), 'new');
  AssertEquals('read', 'old', ReadText([P('in')], P('in/store/x.gitdir/config')));
  Op([P('in/store/x.gitdir')], 'write', P('in/store/x.gitdir/config'), 'new');
  Op([P('in/store/x.gitdir/hooks')], 'write', P('in/store/x.gitdir/hooks/pre-commit'), 'x');
  { A work tree's, with a commit in HEAD. }
  ForceDirectories(P('in/wt'));
  Put('in/wt/HEAD', StringOfChar('a', 40) + #10);
  Put('in/wt/commondir', '../store/x.gitdir'#10);
  Refused([P('in')], 'write', P('in/wt/HEAD'), 'x');
  { A long ref's name, which makes HEAD long. }
  ForceDirectories(P('in/long/objects'));
  ForceDirectories(P('in/long/refs'));
  Put('in/long/HEAD', 'ref: refs/heads/' + StringOfChar('b', 400) + #10);
  Refused([P('in')], 'write', P('in/long/config'), 'x');
  { The other ways git takes a HEAD to be written. }
  for Head in Heads do
  begin
    Put('in/long/HEAD', Head + #10);
    Refused([P('in')], 'write', P('in/long/config'), 'x');
  end;
  Put('in/long/HEAD', StringOfChar('A', 40) + #10);
  Refused([P('in')], 'write', P('in/long/config'), 'x');
  {$IFDEF UNIX}
  { A link to a branch with no commit yet. }
  AssertTrue(DeleteFile(P('in/long/HEAD')));
  AssertEquals(0, fpSymlink('refs/heads/main', PChar(P('in/long/HEAD'))));
  Refused([P('in')], 'write', P('in/long/config'), 'x');
  {$ENDIF}
  { A HEAD alone, or one that names nothing, is any file. }
  ForceDirectories(P('in/plain/objects'));
  ForceDirectories(P('in/plain/refs'));
  Put('in/plain/HEAD', 'not a head');
  Op([P('in')], 'write', P('in/plain/HEAD'), 'x');
  AssertTrue('named', ExtPathsRunPrograms(Arr([P('in/store/x.gitdir')])));
  AssertTrue('in it', ExtPathsRunPrograms(Arr([P('in/store/x.gitdir/hooks')])));
  AssertFalse('read only', ExtPathsRunPrograms(Arr([P('in/store/x.gitdir') + ' (read)'])));
  AssertFalse('around it', ExtPathsRunPrograms(Arr([P('in')])));
  {$IFDEF UNIX}
  { A link to it is no way around. }
  AssertEquals(0, fpSymlink(PChar(P('in/store/x.gitdir')), PChar(P('in/alias'))));
  Refused([P('in/alias')], 'write', P('in/alias/config'), 'x');
  {$ENDIF}
end;

{ Gittan's own folder is out of reach of every operation, whatever the
  patterns take in. }
procedure TExtFsTest.TestGuarded;
var
  Msg: string;
begin
  ForceDirectories(P('in/gittan/extensions'));
  Put('in/gittan/state.json', '{}');
  Put('in/notes.txt', 'mine');
  ExtFsGuarded := [P('in/gittan')];
  try
    Msg := Refused([P('in')], 'write', P('in/gittan/state.json'), '{"x": 1}');
    AssertTrue('says why: ' + Msg, Pos('Gittan''s own', Msg) > 0);
    Refused([P('in')], 'read', P('in/gittan/state.json'));
    Refused([P('in/gittan')], 'read', P('in/gittan/state.json'));
    Refused([P('in')], 'list', P('in/gittan'));
    Refused([P('in')], 'stat', P('in/gittan/state.json'));
    Refused([P('in')], 'remove', P('in/gittan/state.json'));
    Refused([P('in')], 'write', P('in/gittan/extensions/new.js'), 'x');
    Refused([P('in')], 'remove', P('in/gittan/extensions'));
    AssertEquals('beside it', '"mine"', Op([P('in')], 'read', P('in/notes.txt')));
    {$IFDEF WINDOWS}
    { Nor by a name Windows takes for it. }
    Refused([P('in')], 'write', P('in/gittan./state.json'), 'x');
    Refused([P('in')], 'write', P('in/gittan /state.json'), 'x');
    {$ENDIF}
    {$IFDEF UNIX}
    { Nor through a link. }
    AssertEquals(0, fpSymlink(PChar(P('in/gittan')), PChar(P('in/way'))));
    Refused([P('in')], 'write', P('in/way/state.json'), 'x');
    Refused([P('in')], 'read', P('in/way/state.json'));
    Refused([P('in')], 'list', P('in/way'));
    { The link itself is no part of it. }
    AssertTrue('the link looked at', Pos('"link"', Op([P('in')], 'stat', P('in/way'))) > 0);
    Op([P('in')], 'remove', P('in/way'));
    AssertFalse('the link gone', FileExists(P('in/way/state.json')));
    { But for a link the folder is reached by: with it gone, or another
      in its place, Gittan would have another folder. }
    AssertEquals(0, fpSymlink(PChar(P('in/gittan')), PChar(P('in/way'))));
    AssertEquals(0, fpSymlink('way', PChar(P('in/first'))));
    ExtFsGuarded := [P('in/first')];
    Refused([P('in')], 'remove', P('in/first'));
    Refused([P('in')], 'remove', P('in/way'));
    Refused([P('in')], 'read', P('in/gittan/state.json'));
    AssertEquals('beside it', '"mine"', Op([P('in')], 'read', P('in/notes.txt')));
    {$ENDIF}
    {$IFDEF WINDOWS}
    { Nor through a junction, which is itself no part of it. }
    AssertTrue('made', RunCommand('cmd', ['/c', 'mklink', '/J', P('in\way'), P('in\gittan')], Msg));
    Refused([P('in')], 'write', P('in\way\state.json'), 'x');
    AssertTrue('the link looked at', Pos('"link"', Op([P('in')], 'stat', P('in\way'))) > 0);
    Op([P('in')], 'remove', P('in\way'));
    AssertFalse('the link gone', DirectoryExists(P('in\way')));
    {$ENDIF}
  finally
    ExtFsGuarded := nil;
  end;
  AssertEquals('as it was', '{}', ReadText([P('in')], P('in/gittan/state.json')));
  AssertFalse('nothing made', FileExists(P('in/gittan/extensions/new.js')));
end;

procedure TExtFsTest.TestRunsPrograms;
begin
  AssertTrue('the home folder', ExtPathsRunPrograms(Arr(['~'])));
  AssertFalse('read only', ExtPathsRunPrograms(Arr(['~ (read)'])));
  AssertTrue('a hook', ExtPathsRunPrograms(Arr([P('in/repo/.git/hooks')])));
  AssertFalse('notes', ExtPathsRunPrograms(Arr([P('in')])));
  AssertTrue('a startup file', ExtPathsRunPrograms(Arr(['~/notes', '~/.zshrc'])));
  AssertTrue('of a login', ExtPathsRunPrograms(Arr(['~/.bash_login'])));
  AssertTrue('of zsh''s', ExtPathsRunPrograms(Arr(['~/.zlogin'])));
  AssertFalse('read only', ExtPathsRunPrograms(Arr(['~/.bash_login (read)'])));
  AssertTrue('a snippet of fish''s', ExtPathsRunPrograms(Arr(['~/.config/fish/conf.d/journal.fish'])));
  AssertTrue('some of them', ExtPathsRunPrograms(Arr(['~/.config/fish/conf.d/j*.fish'])));
  AssertTrue('all of them', ExtPathsRunPrograms(Arr(['~/.config/fish/c*.fish'])));
  AssertTrue('one by a folder''s wildcard',
    ExtPathsRunPrograms(Arr(['~/.config/*/conf.d/journal.fish'])));
  AssertTrue('and by single ones', ExtPathsRunPrograms(Arr(['~/.config/f??h/conf.d/j?.fish'])));
  AssertFalse('read only', ExtPathsRunPrograms(Arr(['~/.config/*/conf.d/journal.fish (read)'])));
  AssertFalse('another shell''s', ExtPathsRunPrograms(Arr(['~/.config/*/conf.d/journal.nu'])));
  AssertFalse('a letter short', ExtPathsRunPrograms(Arr(['~/.config/f?h/conf.d/journal.fish'])));
  AssertFalse('read only', ExtPathsRunPrograms(Arr(['~/.config/fish/conf.d/journal.fish (read)'])));
  AssertFalse('beside them', ExtPathsRunPrograms(Arr(['~/.config/fish/themes/a.theme'])));
  { Another share than the home folder's is not looked at, and may hold
    a git directory named apart: warned of, without asking its server. }
  {$IFDEF WINDOWS}
  AssertTrue('a share', ExtPathsRunPrograms(Arr(['\\gittan-test.invalid\share'])));
  AssertFalse('one read only', ExtPathsRunPrograms(Arr(['\\gittan-test.invalid\share (read)'])));
  {$ELSE}
  AssertFalse('a share', ExtPathsRunPrograms(Arr(['\\gittan-test.invalid\share'])));
  {$ENDIF}
end;

{ blocker/../victim is no path to the system when blocker is a file. }
procedure TExtFsTest.TestBackOverFile;
var
  Msg: string;
begin
  Put('in/blocker', 'b');
  Put('in/victim', 'old');
  Put('out/blocker', 'b');
  ForceDirectories(P('in/sub'));
  Msg := Refused([P('in')], 'write', P('in/blocker/../victim'), 'new');
  AssertTrue('says why: ' + Msg, Pos('no folder', Msg) > 0);
  Refused([P('in')], 'append', P('in/blocker/../victim'), 'new');
  Refused([P('in')], 'read', P('in/blocker/../victim'));
  Refused([P('in')], 'stat', P('in/blocker/../victim'));
  Refused([P('in')], 'remove', P('in/blocker/../victim'));
  AssertEquals('kept', 'old', ReadText([P('in')], P('in/victim')));
  Msg := Refused([P('in')], 'write', P('in/missing/../victim'), 'new');
  AssertTrue('nothing there: ' + Msg, Pos('not there', Msg) > 0);
  AssertEquals('kept', 'old', ReadText([P('in')], P('in/victim')));
  Op([P('in')], 'write', P('in/sub/../victim'), 'new');
  AssertEquals('over a folder', 'new', ReadText([P('in')], P('in/sub/../victim')));
  { Refused there too, as the system would, but nothing is told of what
    is outside the paths. }
  Msg := Refused([P('in')], 'write', P('out/blocker/../../in/victim'), 'newer');
  AssertTrue('a file there: ' + Msg, (Pos('outside the paths', Msg) > 0) and (Pos('no folder', Msg) = 0));
  Msg := Refused([P('in')], 'write', P('out/none/../../in/victim'), 'newer');
  AssertTrue('nothing there: ' + Msg, (Pos('outside the paths', Msg) > 0) and (Pos('not there', Msg) = 0));
  Refused([P('in')], 'read', P('out/none/../../in/victim'));
  Refused([P('in')], 'stat', P('out/none/../../in/victim'));
  Refused([P('in')], 'remove', P('out/none/../../in/victim'));
  AssertEquals('kept', 'new', ReadText([P('in')], P('in/victim')));
end;

procedure TExtFsTest.TestListAndStat;
var
  Data: TJSONData;
  List: TJSONArray;
begin
  Put('in/b.txt', 'bb');
  Put('in/a.txt', 'a');
  ForceDirectories(P('in/sub'));
  Data := GetJSON(Op([P('in')], 'list', P('in')));
  try
    List := Data as TJSONArray;
    AssertEquals('entries', 3, List.Count);
    AssertEquals('by name', 'a.txt', List.Objects[0].Strings['name']);
    AssertEquals('size', 2, List.Objects[1].Integers['size']);
    AssertFalse('a file', List.Objects[1].Booleans['dir']);
    AssertTrue('a folder', List.Objects[2].Booleans['dir']);
    AssertTrue('a time', List.Objects[0].Strings['modified'] <> '');
  finally
    Data.Free;
  end;
  Data := GetJSON(Op([P('in')], 'stat', P('in/b.txt')));
  try
    AssertTrue('file', TJSONObject(Data).Booleans['file']);
    AssertEquals('its size', 2, TJSONObject(Data).Integers['size']);
  finally
    Data.Free;
  end;
  AssertEquals('nothing there', 'null', Op([P('in')], 'stat', P('in/none')));
  Refused([P('in')], 'list', P('out'));
  Refused([P('in')], 'list', P('in/a.txt'));
end;

procedure TExtFsTest.TestMkdir;
begin
  Op([P('in')], 'mkdir', P('in/x/y'));
  AssertTrue('made', DirectoryExists(P('in/x/y')));
  Op([P('in')], 'mkdir', P('in/x/y'));
  { The folder of @paths may not be there yet, but what is made above it
    would be outside. }
  Refused([P('new/notes')], 'mkdir', P('new/notes/today'));
  AssertFalse('nothing made', DirectoryExists(P('new')));
  Put('in/f', '');
  Refused([P('in')], 'mkdir', P('in/f'));
end;

procedure TExtFsTest.TestRemove;
var
  Msg: string;
begin
  Put('in/a.txt', 'a');
  ForceDirectories(P('in/full'));
  Put('in/full/x', 'x');
  Op([P('in')], 'remove', P('in/a.txt'));
  AssertFalse('gone', FileExists(P('in/a.txt')));
  Msg := Refused([P('in')], 'remove', P('in/full'));
  AssertTrue('not empty: ' + Msg, Pos('empty', Msg) > 0);
  Op([P('in')], 'remove', P('in/full/x'));
  Op([P('in')], 'remove', P('in/full/'));
  AssertFalse('the folder gone', DirectoryExists(P('in/full')));
  { A separator after the name asks for a folder: a file stays. }
  Put('in/note.txt', 'n');
  Refused([P('in')], 'remove', P('in/note.txt') + PathDelim);
  AssertTrue('the file kept', FileExists(P('in/note.txt')));
  Msg := Refused([P('in')], 'remove', P('in/none'));
  AssertTrue('missing: ' + Msg, Pos('does not exist', Msg) > 0);
  Put('out/keep', 'k');
  Refused([P('in')], 'remove', P('out/keep'));
  Refused([P('in')], 'remove', P('in/../out/keep'));
  AssertTrue('kept', FileExists(P('out/keep')));
end;

{ A pattern marked (read) may be read, listed and looked at, not written,
  made or removed; one without the mark beside it still may. }
procedure TExtFsTest.TestReadOnly;
var
  Pattern, Msg: string;
  S: TStringArray;
begin
  AssertTrue('marked', ExtSplitPathEntry(' ~/x  (READ) ', Pattern));
  AssertEquals('its pattern', '~/x', Pattern);
  AssertFalse('a name that ends like it', ExtSplitPathEntry('/a/x(read)', Pattern));
  AssertEquals('kept whole', '/a/x(read)', Pattern);
  AssertFalse('unmarked', ExtSplitPathEntry('~/x', Pattern));

  Put('in/a.txt', 'a');
  ForceDirectories(P('in/sub'));
  S := Arr([P('in') + ' (read)', P('in/sub')]);
  AssertTrue('read scope', ExtPathInScope(S, FReal + PathDelim + 'in'));
  AssertFalse('no write scope', ExtPathInScope(S, FReal + PathDelim + 'in', True));
  AssertEquals('read', 'a', ReadText([P('in') + ' (read)'], P('in/a.txt')));
  Op([P('in') + ' (read)'], 'list', P('in'));
  Op([P('in') + ' (read)'], 'stat', P('in/a.txt'));
  Msg := Refused([P('in') + ' (read)'], 'write', P('in/a.txt'), 'b');
  AssertTrue('says it may be read: ' + Msg, Pos('may only be read', Msg) > 0);
  Refused([P('in') + ' (read)'], 'append', P('in/a.txt'), 'b');
  Refused([P('in') + ' (read)'], 'mkdir', P('in/x'));
  Msg := Refused([P('in') + ' (read)'], 'remove', P('in/a.txt'));
  AssertTrue('remove too: ' + Msg, Pos('may only be read', Msg) > 0);
  AssertEquals('untouched', 'a', ReadFileToString(P('in/a.txt')));
  AssertFalse('nothing made', DirectoryExists(P('in/x')));
  Msg := Refused([P('in') + ' (read)'], 'write', P('out/a.txt'), 'b');
  AssertTrue('outside is outside: ' + Msg, Pos('outside', Msg) > 0);
  { The folder without the mark inside the read-only one. }
  Op([P('in') + ' (read)', P('in/sub')], 'write', P('in/sub/b.txt'), 'b');
  AssertEquals('written', 'b', ReadFileToString(P('in/sub/b.txt')));
end;

{ stat asks of the name as it is: ? is no wildcard, and the time is
  the one list gives. }
procedure TExtFsTest.TestStatExactName;
var
  Listed, Stat: TJSONData;
begin
  Put('in/report1.md', 'r');
  AssertEquals('no wildcard', 'null', Op([P('in')], 'stat', P('in/report?.md')));
  Listed := GetJSON(Op([P('in')], 'list', P('in')));
  Stat := GetJSON(Op([P('in')], 'stat', P('in/report1.md')));
  try
    AssertEquals('the same time',
      (Listed as TJSONArray).Objects[0].Strings['modified'],
      TJSONObject(Stat).Strings['modified']);
    AssertFalse('no link', TJSONObject(Stat).Booleans['link']);
  finally
    Stat.Free;
    Listed.Free;
  end;
  Stat := GetJSON(Op([P('in')], 'stat', P('in')));
  try
    AssertTrue('a folder', TJSONObject(Stat).Booleans['dir']);
  finally
    Stat.Free;
  end;
end;

{ The check of the scope takes a backslash as the system does: on
  Windows a separator, so in\b.txt is in/b.txt; elsewhere part of a
  name, so in\b.txt is a file beside the folder, which is out. The
  test binary has gittan.textfile, which makes it so, as Gittan has. }
procedure TExtFsTest.TestBackslash;
begin
  {$IFDEF WINDOWS}
  Op([P('in')], 'write', P('in') + '\b.txt', 'b');
  AssertEquals('written in the folder', 'b', ReadFileToString(P('in/b.txt')));
  {$ELSE}
  AssertFalse('a name here', '\' in AllowDirectorySeparators);
  Refused([P('in')], 'write', P('in') + '\b.txt', 'b');
  AssertFalse('nothing beside it', FileExists(FDir + PathDelim + 'in\b.txt'));
  AssertFalse('nothing in it', FileExists(P('in/b.txt')));
  Op([P('in')], 'write', P('in/a\b.txt'), 'b');
  AssertEquals('a name with one in the folder', 'b', ReadFileToString(P('in') + '/a\b.txt'));
  {$ENDIF}
  Refused([P('in')], 'write', P('in') + '\..\out\x.txt', 'x');
  AssertFalse('nothing outside', FileExists(P('out/x.txt')));
end;

{ A FIFO is refused, not waited on: no writer comes to this one. }
procedure TExtFsTest.TestSpecialFile;
begin
  {$IFDEF UNIX}
  AssertEquals('made', 0, FpMkfifo(P('in/pipe'), &600));
  AssertTrue('read', Pos('no plain file', Refused([P('in')], 'read', P('in/pipe'))) > 0);
  AssertTrue('write', Pos('no plain file', Refused([P('in')], 'write', P('in/pipe'), 'x')) > 0);
  AssertTrue('append', Pos('no plain file', Refused([P('in')], 'append', P('in/pipe'), 'x')) > 0);
  {$ENDIF}
end;

{ A folder that may not be read is refused, not empty, and what is in
  one that may not be looked in is refused, not missing. }
procedure TExtFsTest.TestUnreadable;
begin
  {$IFDEF UNIX}
  { root reads every folder. }
  if FpGetuid = 0 then
    Exit;
  ForceDirectories(P('in/locked'));
  Put('in/locked/f', 'f');
  FpChmod(P('in/locked'), &000);
  try
    AssertTrue('list', Pos('could not be listed',
      Refused([P('in')], 'list', P('in/locked'))) > 0);
    AssertTrue('stat', Pos('could not be looked at',
      Refused([P('in')], 'stat', P('in/locked/f'))) > 0);
  finally
    FpChmod(P('in/locked'), &700);
  end;
  {$ENDIF}
end;

{ The link field of stat's answer AJson. }
function LinkOf(const AJson: string): string;
var
  Data: TJSONData;
begin
  Data := GetJSON(AJson);
  try
    Result := TJSONObject(Data).Elements['link'].AsJSON;
  finally
    Data.Free;
  end;
end;

{ stat looks at a link as a link when the name is in scope, and at
  where it leads when only that is. }
procedure TExtFsTest.TestStatOfLink;
{$IFDEF UNIX}
begin
  Put('in/f.txt', 'f');
  AssertEquals(0, fpSymlink(PChar(P('in/f.txt')), PChar(P('in/l.txt'))));
  AssertEquals(0, fpSymlink(PChar(P('in/f.txt')), PChar(P('out/lo'))));
  AssertEquals('the link', 'true', LinkOf(Op([P('in')], 'stat', P('in/l.txt'))));
  AssertEquals('the file', 'false', LinkOf(Op([P('in')], 'stat', P('in/f.txt'))));
  AssertEquals('a link outside, to a file in scope: the file', 'false',
    LinkOf(Op([P('in')], 'stat', P('out/lo'))));
  { A link in scope that leads out of it, or nowhere: list shows it and
    remove takes it, so stat looks at it too, and at no more than it. }
  Put('out/secret.txt', 'secret');
  AssertEquals(0, fpSymlink(PChar(P('out/secret.txt')), PChar(P('in/esc'))));
  AssertEquals(0, fpSymlink(PChar(P('in/loop')), PChar(P('in/loop'))));
  AssertEquals('a link that leads out', 'true', LinkOf(Op([P('in')], 'stat', P('in/esc'))));
  AssertEquals('a link to itself', 'true', LinkOf(Op([P('in')], 'stat', P('in/loop'))));
  Refused([P('in')], 'read', P('in/esc'));
  Refused([P('in')], 'stat', P('out/secret.txt'));
end;
{$ELSE}
begin
  Ignore('symbolic links are made on Unix only');
end;
{$ENDIF}

{ A grant that names a link covers where it leads and the link itself,
  which remove takes, not the folder it leads to. }
procedure TExtFsTest.TestGrantOfLink;
{$IFDEF UNIX}
begin
  ForceDirectories(P('out/dir'));
  Put('out/dir/x', 'x');
  AssertEquals(0, fpSymlink(PChar(P('out/dir')), PChar(P('in/el'))));
  AssertEquals('through it', '"x"', Op([P('in/el')], 'read', P('in/el/x')));
  Refused([P('in/el')], 'read', P('in/other'));
  Op([P('in/el')], 'remove', P('in/el'));
  AssertFalse('the link gone', FileExists(P('in/el')) or DirectoryExists(P('in/el')));
  AssertTrue('its folder kept', FileExists(P('out/dir/x')));
end;
{$ELSE}
begin
  Ignore('symbolic links are made on Unix only');
end;
{$ENDIF}

{ Two first appends to a file at once both land: neither truncates what
  the other wrote. }
procedure TExtFsTest.TestAppendRace;
var
  A, B: TAppender;
  i: integer;
  Path, Text: string;
begin
  NeedHeld;
  for i := 1 to 40 do
  begin
    Path := P('in/race' + IntToStr(i) + '.txt');
    A := TAppender.Create(Path, 'a');
    B := TAppender.Create(Path, 'b');
    try
      A.Start;
      B.Start;
      { WaitFor on the main thread looks every 100 ms. }
      while not (A.Finished and B.Finished) do
        Sleep(1);
      A.WaitFor;
      B.WaitFor;
      AssertEquals('a: ' + A.Error, '', A.Error);
      AssertEquals('b: ' + B.Error, '', B.Error);
      Text := ReadFileToString(Path);
      AssertEquals('both in ' + Text, 2, Length(Text));
    finally
      A.Free;
      B.Free;
    end;
  end;
end;

{ The entry a pattern names is another when the folder it is in is, though
  both are links to one file: remove would take the other. }
procedure TExtFsTest.TestLeadNamesEntry;
{$IFDEF UNIX}
var
  Lead, Text: string;
begin
  NeedHeld;
  ForceDirectories(P('out/one'));
  ForceDirectories(P('out/two'));
  AssertEquals(0, fpSymlink(PChar(P('out/file')), PChar(P('out/one/note'))));
  AssertEquals(0, fpSymlink(PChar(P('out/file')), PChar(P('out/two/note'))));
  AssertEquals(0, fpSymlink(PChar(P('out/one')), PChar(P('in/to'))));
  Lead := ExtPathsAsk(Arr([P('in/to/note')]), nil).Lead;
  AssertTrue('as it was', ExtPathsLeadStill(Arr([P('in/to/note')]), Lead));
  AssertEquals(0, fpUnlink(PChar(P('in/to'))));
  AssertEquals(0, fpSymlink(PChar(P('out/two')), PChar(P('in/to'))));
  Text := '';
  try
    ExtFsRun(Arr([P('in/to/note')]), 'remove', P('in/to/note'), '', Lead);
  except
    on E: Exception do
      Text := E.Message;
  end;
  AssertTrue(Text, Pos('leads elsewhere', Text) > 0);
  AssertTrue('left', fpReadLink(P('out/two/note')) <> '');
end;
{$ELSE}
begin
  Ignore('symbolic links are made on Unix only');
end;
{$ENDIF}

{ What the user was asked holds as long as nothing of it is another. }
procedure TExtFsTest.TestAskedAgain;
var
  Was, Now: TExtPathsAsked;
begin
  Was := ExtPathsAsk(Arr([P('in/a'), P('in/b')]), nil);
  AssertEquals('no share', 0, Length(Was.LedTo));
  AssertFalse(Was.Runs);
  AssertTrue('the same', ExtPathsAsAsked(Was, ExtPathsAsk(Arr([P('in/a'), P('in/b')]), Was.Shares)));
  Now := Was;
  Now.Runs := True;
  AssertFalse('a new warning', ExtPathsAsAsked(Was, Now));
  AssertTrue('one that went', ExtPathsAsAsked(Now, Was));
  Now := Was;
  Now.Reals := Arr([Was.Reals[0], P('in/c')]);
  AssertFalse('another path', ExtPathsAsAsked(Was, Now));
  Now := Was;
  Now.Names := Arr([Was.Names[0], '']);
  AssertFalse('another entry', ExtPathsAsAsked(Was, Now));
  Now := Was;
  Now.Shares := Arr(['\\gittan-test.invalid\share']);
  AssertFalse('a share not told of', ExtPathsAsAsked(Was, Now));
end;

{ A pattern through a link is good for where it led when it was allowed. }
procedure TExtFsTest.TestLeadsElsewhere;
{$IFDEF UNIX}
var
  Lead, Text: string;
begin
  NeedHeld;
  ForceDirectories(P('out/one'));
  ForceDirectories(P('out/two'));
  AssertEquals(0, fpSymlink(PChar(P('out/one')), PChar(P('in/to'))));
  Lead := ExtPathsAsk(Arr([P('in/to/*.txt'), P('in/new (read)')]), nil).Lead;
  AssertTrue('as it was', ExtPathsLeadStill(Arr([P('in/to/*.txt'), P('in/new (read)')]), Lead));
  ExtFsRun(Arr([P('in/to/*.txt'), P('in/new (read)')]), 'write', P('in/to/a.txt'), 'a', Lead);
  ForceDirectories(P('in/new'));
  AssertTrue('a folder made there since', ExtPathsLeadStill(Arr([P('in/to/*.txt'),
    P('in/new (read)')]), Lead));
  AssertEquals(0, fpUnlink(PChar(P('in/to'))));
  AssertEquals(0, fpSymlink(PChar(P('out/two')), PChar(P('in/to'))));
  AssertFalse('elsewhere', ExtPathsLeadStill(Arr([P('in/to/*.txt'), P('in/new (read)')]), Lead));
  Text := '';
  try
    ExtFsRun(Arr([P('in/to/*.txt'), P('in/new (read)')]), 'write', P('in/to/a.txt'), 'a', Lead);
  except
    on E: Exception do
      Text := E.Message;
  end;
  AssertTrue(Text, Pos('leads elsewhere', Text) > 0);
  AssertFalse('not written', FileExists(P('out/two/a.txt')));
  AssertFalse('none kept', ExtPathsLeadStill(Arr([P('in/to')]), ''));
end;
{$ELSE}
begin
  Ignore('symbolic links are made on Unix only');
end;
{$ENDIF}

{ A folder named .GIT is git's only where case is ignored. }
procedure TExtFsTest.TestGitByCase;
begin
  if DirectoryExists(UpperCase(FDir)) or DirectoryExists(P('IN')) then
    Refused([P('in')], 'mkdir', P('in/.GIT'))
  else
  begin
    Op([P('in')], 'mkdir', P('in/.GIT'));
    Op([P('in')], 'write', P('in/.GIT/report.txt'), 'x');
  end;
  Refused([P('in')], 'mkdir', P('in/.git'));
end;

{ A * in the name of a folder on the disk is no wildcard: a link of
  @paths that leads to a*b does not take axb along. }
procedure TExtFsTest.TestWildInFolderName;
begin
  {$IFDEF UNIX}
  ForceDirectories(FDir + '/out/a*b');
  ForceDirectories(P('out/axb'));
  Put('out/axb/secret', 's');
  AssertEquals(0, fpSymlink(PChar(FDir + '/out/a*b'), PChar(P('in/l'))));
  Op([P('in/l')], 'write', P('in/l/f'), 'f');
  AssertTrue('written where the link leads', FileExists(FDir + '/out/a*b/f'));
  Refused([P('in/l')], 'read', P('out/axb/secret'));
  { With a wildcard of its own after it, which is one. }
  Op([P('in/l/*.txt')], 'write', P('in/l/x.txt'), 'x');
  Refused([P('in/l/*.txt')], 'write', P('out/axb/x.txt'), 'x');
  { Each ? is a character, at the end too. }
  Op([P('in/l/*??')], 'write', P('in/l/xy'), 'x');
  Refused([P('in/l/*??')], 'write', P('in/l/x'), 'x');
  { The same for a folder above a link named in a pattern. }
  AssertEquals(0, fpSymlink('f', PChar(FDir + '/out/a*b/g')));
  AssertEquals(0, fpSymlink('secret', PChar(P('out/axb/g'))));
  Refused([P('in/l/g')], 'remove', P('out/axb/g'));
  {$ENDIF}
end;

{$IFDEF WINDOWS}
{ Makes a junction of the empty folder AName, which stays the folder it
  is, to ATarget. }
function MakeJunctionOf(const AName, ATarget: string): boolean;
const
  SetReparsePoint = $000900A4;
  WriteAttributes = $100;
  OpenLink = $02200000;
var
  H: THandle;
  Data: array[0..2047] of byte;
  Target: UnicodeString;
  Len, Got: DWORD;
begin
  H := CreateFileW(PWideChar(UnicodeString(AName)), WriteAttributes, 7, nil, OPEN_EXISTING,
    OpenLink, 0);
  if H = INVALID_HANDLE_VALUE then
    Exit(False);
  Target := UnicodeString('\??\' + ATarget);
  Len := Length(Target) * 2;
  FillChar(Data, SizeOf(Data), 0);
  PDWORD(@Data[0])^ := $A0000003;
  PWord(@Data[4])^ := Len + 12;
  PWord(@Data[10])^ := Len;
  PWord(@Data[12])^ := Len + 2;
  Move(Target[1], Data[16], Len);
  Result := DeviceIoControl(H, SetReparsePoint, @Data, Len + 20, nil, 0, Got, nil);
  CloseHandle(H);
end;

{ An empty folder can be made a junction while it is held: nothing is
  done where that leads, be it in the folder or on the way to one. }
procedure TExtFsTest.TestHeldMadeJunction;
var
  Folder: TExtFolder;
  Data: RawByteString;
  Bare: string;
  Step: integer;
begin
  Put('out/f', 'outside');
  Bare := FReal + '\in\bare';
  ForceDirectories(Bare);
  Folder := TExtFolder.Open(Bare);
  try
    AssertTrue('made', MakeJunctionOf(Bare, FReal + '\out'));
    AssertTrue('leads out', FileExists(Bare + '\f'));
    for Step := 1 to 5 do
    try
      Data := '';
      case Step of
        1: Folder.WriteFile('new', 'n', False);
        2: Folder.WriteFile('f', 'n', True);
        3: Folder.ReadFile('f', 100, Data);
        4: Folder.Remove('f', False);
        5: AssertEquals('listed', 0, Length(Folder.Entries));
      end;
      AssertEquals('read', '', string(Data));
    except
      on E: EExtFolder do;
    end;
  finally
    Folder.Free;
  end;
  AssertFalse('not made there', FileExists(P('out/new')));
  AssertEquals('kept as it was', 'outside', ReadFileToString(P('out/f')));
  try
    TExtFolder.Open(Bare).Free;
    Fail('opened');
  except
    on E: EExtFolder do;
  end;
end;

{ Names as Windows takes them: no file is made that it could not name
  again, and none for a device. }
procedure TExtFsTest.TestPlainNames;
var
  Folder: TExtFolder;
  Data: RawByteString;
begin
  Folder := TExtFolder.Open(FReal + '\in');
  try
    AssertTrue(Folder.WriteFile('Dot. ', 'd', False));
    AssertEquals('without the dot', 'Dot', Folder.Entry('dot').Name);
    AssertTrue(Folder.ReadFile('DOT.', 10, Data));
    AssertEquals('d', string(Data));
    AssertTrue(Folder.WriteFile('dot', 'e', True));
    AssertEquals(2, Folder.Entry('Dot').Size);
    try
      Folder.WriteFile('..\out\x', 'x', False);
      Fail('went out');
    except
      on E: EExtFolder do;
    end;
    AssertFalse(FileExists(P('out/x')));
  finally
    Folder.Free;
  end;
end;
{$ENDIF}

{ A folder that becomes a link after it was opened is still the one that
  was opened, and one that is a link by the time it is opened is not. }
procedure TExtFsTest.TestFolderSwapped;
var
  Folder: TExtFolder;
  Data: RawByteString;
  Refusal: string;
begin
  NeedHeld;
  ForceDirectories(FReal + PathDelim + 'in' + PathDelim + 'sub');
  Put('in/sub/f', 'inside');
  Put('out/f', 'outside');
  Folder := TExtFolder.Open(FReal + PathDelim + 'in' + PathDelim + 'sub');
  try
    {$IFDEF WINDOWS}
    AssertFalse('held where it is', RenameFile(P('in/sub'), P('in/moved')));
    {$ELSE}
    AssertTrue('moved', RenameFile(P('in/sub'), P('in/moved')));
    AssertEquals(0, fpSymlink(PChar(P('out')), PChar(P('in/sub'))));
    {$ENDIF}
    {$IF DEFINED(WINDOWS) OR DEFINED(LINUX) OR DEFINED(DARWIN)}
    AssertTrue('read', Folder.ReadFile('f', 100, Data));
    AssertEquals('of the folder opened', 'inside', string(Data));
    AssertTrue('written', Folder.WriteFile('new', 'n', False));
    AssertFalse('not where the link leads', FileExists(P('out/new')));
    AssertEquals('listed', 2, Length(Folder.Entries));
    Folder.Remove('f', False);
    AssertTrue('the one outside kept', FileExists(P('out/f')));
    {$ENDIF}
  finally
    Folder.Free;
  end;
  {$IF DEFINED(LINUX) OR DEFINED(DARWIN)}
  Refusal := '';
  try
    TExtFolder.Open(FReal + '/in/sub').Free;
  except
    on E: EExtFolder do
      Refusal := E.Message;
  end;
  AssertTrue('a link on the way refused', Refusal <> '');
  { Nor does the file itself lead out. }
  AssertEquals(0, fpSymlink(PChar(P('out/f')), PChar(P('in/moved/l'))));
  Folder := TExtFolder.Open(FReal + '/in/moved');
  try
    Refusal := '';
    try
      Folder.WriteFile('l', 'x', False);
    except
      on E: EExtFolder do
        Refusal := E.Message;
    end;
    AssertTrue('a link for a file refused', Refusal <> '');
  finally
    Folder.Free;
  end;
  AssertEquals('kept', 'outside', ReadFileToString(P('out/f')));
  {$ENDIF}
end;

{ A file and a folder made are the user's to read and write. }
procedure TExtFsTest.TestNewFileMode;
{$IFDEF UNIX}
var
  Info: Stat;
  Mask: TMode;
begin
  Mask := FpUmask(&022);
  try
    Op([P('in')], 'write', P('in/w'), 'w');
    Op([P('in')], 'append', P('in/a'), 'a');
    Op([P('in')], 'mkdir', P('in/d/e'));
  finally
    FpUmask(Mask);
  end;
  AssertEquals(0, FpStat(P('in/w'), Info));
  AssertEquals('write', &644, Info.st_mode and &777);
  AssertEquals(0, FpStat(P('in/a'), Info));
  AssertEquals('append', &644, Info.st_mode and &777);
  AssertEquals(0, FpStat(P('in/d/e'), Info));
  AssertEquals('mkdir', &755, Info.st_mode and &777);
end;
{$ELSE}
begin
end;
{$ENDIF}

initialization
  RegisterTest(TExtFsTest);

end.
