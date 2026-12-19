unit testextfs;

{** Tests of gittan.ext.fs: real paths through links and "..", the scope
  of @paths (a link out of it, a name that only starts like a folder of
  it), and the operations of Gittan.fs in a temporary folder. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.ext.fs;

type
  TExtFsTest = class(TTestCase)
  private
    FDir, FReal: string;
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
    procedure TestRealPath;
    procedure TestRealPathThroughLinks;
    procedure TestScope;
    procedure TestLinkOutOfScope;
    procedure TestReadWrite;
    procedure TestListAndStat;
    procedure TestMkdir;
    procedure TestRemove;
    procedure TestReadOnly;
  end;

implementation

uses
  {$IFDEF UNIX}BaseUnix,{$ENDIF} fpjson, testhelpers;

function Arr(const A: array of string): TStringArray;
var
  i: integer;
begin
  Result := nil;
  SetLength(Result, Length(A));
  for i := 0 to High(A) do
    Result[i] := A[i];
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

function TExtFsTest.P(const AName: string): string;
begin
  Result := FDir + PathDelim + SetDirSeparators(AName);
end;

function TExtFsTest.Op(const APatterns: array of string; const AOp, APath: string;
  const AData: string): string;
var
  Data: TJSONData;
begin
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

initialization
  RegisterTest(TExtFsTest);

end.
