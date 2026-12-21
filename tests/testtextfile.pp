unit testtextfile;

{** Tests of gittan.textfile: reading a file byte for byte, splitting at
  LF, walking lines and undoing escapes. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, StrUtils, {$IFDEF UNIX}BaseUnix, {$ENDIF}fpcunit, testregistry,
  fpjson, testhelpers, gittan.textfile;

type
  TTextFileTest = class(TTestCase)
  published
    procedure TestReadFileBytes;
    procedure TestIsRegularFile;
    procedure TestReadPlainFileBytes;
    procedure TestSplitLf;
    procedure TestBareLine;
    procedure TestNextLine;
    procedure TestUnescapeC;
    procedure TestJsonTooDeep;
    procedure TestGetJSONLimited;
    procedure TestUtf8Clean;
    procedure TestDecodeWideText;
    procedure TestControlPictures;
    procedure TestTomlTooDeep;
    procedure TestXmlTooDeep;
    procedure TestWriteThroughLink;
    procedure TestTempFileNamePrivate;
  end;

implementation

procedure TTextFileTest.TestReadFileBytes;
var
  i: integer;
  Path: string;
  F: TFileStream;
  Data: RawByteString;
begin
  Path := GetTempFileName;
  Data := 'a'#13#10'b'#0'c'#$C3#$A5;
  F := TFileStream.Create(Path, fmCreate);
  try
    F.WriteBuffer(Data[1], Length(Data));
  finally
    F.Free;
  end;
  try
    AssertEquals(Data, ReadFileBytes(Path));
    { Larger than one read of the stream: every byte back, in order. }
    SetLength(Data, 3 * 1024 * 1024 + 7);
    for i := 1 to Length(Data) do
      Data[i] := Chr((i * 7 + i div 251) and $FF);
    F := TFileStream.Create(Path, fmCreate);
    try
      F.WriteBuffer(Data[1], Length(Data));
    finally
      F.Free;
    end;
    AssertTrue('large file read back exactly', Data = ReadFileBytes(Path));
    F := TFileStream.Create(Path, fmCreate);
    F.Free;
    AssertEquals('', ReadFileBytes(Path));
  finally
    DeleteFile(Path);
  end;
end;

{ A plain file up to the limit, through a link too; nothing larger,
  no folder, nothing missing, and on Unix a FIFO with no writer passed
  over without waiting. }
procedure TTextFileTest.TestReadPlainFileBytes;
var
  Dir, Path: string;
  Bytes: RawByteString;
begin
  Dir := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-plainread-' +
    IntToStr(GetProcessID) + PathDelim;
  RemoveTree(Dir);
  ForceDirectories(Dir);
  try
    Path := Dir + 'a.txt';
    AssertFalse('missing', ReadPlainFileBytes(Path, 100, Bytes));
    AssertEquals('', Bytes);
    AssertFalse('a folder', ReadPlainFileBytes(Dir, 100, Bytes));
    WriteFileReplacing(Path, 'a'#0'b'#13#10);
    AssertTrue(ReadPlainFileBytes(Path, 100, Bytes));
    AssertEquals('a'#0'b'#13#10, Bytes);
    AssertTrue('at the limit', ReadPlainFileBytes(Path, 5, Bytes));
    AssertFalse('over the limit', ReadPlainFileBytes(Path, 4, Bytes));
    AssertEquals('', Bytes);
    WriteFileReplacing(Path, '');
    AssertTrue('empty', ReadPlainFileBytes(Path, 0, Bytes));
    AssertEquals('', Bytes);
    {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
    WriteFileReplacing(Path, 'linked');
    AssertEquals(0, FpSymlink(PChar(Path), PChar(Dir + 'link')));
    AssertTrue('through a link', ReadPlainFileBytes(Dir + 'link', 100, Bytes));
    AssertEquals('linked', Bytes);
    AssertEquals(0, FpMkFifo(Dir + 'fifo', &600));
    AssertFalse('a FIFO', ReadPlainFileBytes(Dir + 'fifo', 100, Bytes));
    AssertEquals(0, FpSymlink(PChar(Dir + 'fifo'), PChar(Dir + 'tofifo')));
    AssertFalse('a link to a FIFO', ReadPlainFileBytes(Dir + 'tofifo', 100, Bytes));
    {$IFDEF LINUX}
    { Its size is 0. }
    AssertTrue('of /proc', ReadPlainFileBytes('/proc/version', 4096, Bytes));
    AssertEquals('Linux', Copy(Bytes, 1, 5));
    AssertFalse('over the limit', ReadPlainFileBytes('/proc/version', 4, Bytes));
    AssertEquals('', Bytes);
    {$ENDIF}
    {$ENDIF}
  finally
    RemoveTree(Dir);
  end;
end;

{ A plain file, through a link too; no folder, nothing missing, and on
  Unix no FIFO. }
procedure TTextFileTest.TestIsRegularFile;
var
  Path: string;
begin
  Path := GetTempFileName;
  AssertFalse('missing', IsRegularFile(Path));
  AssertFalse('a folder', IsRegularFile(GetTempDir));
  WriteFileReplacing(Path, 'x');
  try
    AssertTrue(IsRegularFile(Path));
    {$IFDEF UNIX}
    AssertEquals(0, fpSymlink(PChar(Path), PChar(Path + '.link')));
    AssertTrue('through a link', IsRegularFile(Path + '.link'));
    AssertEquals(0, FpMkFifo(Path + '.fifo', &600));
    AssertFalse('a FIFO', IsRegularFile(Path + '.fifo'));
    {$ENDIF}
  finally
    DeleteFile(Path);
    {$IFDEF UNIX}
    DeleteFile(Path + '.link');
    DeleteFile(Path + '.fifo');
    {$ENDIF}
  end;
end;

{ A symbolic link stays a link, relative or through another one, and
  the file it leads to gets the text. }
procedure TTextFileTest.TestWriteThroughLink;
{$IFDEF UNIX}
var
  Dir, Target: string;
  Link: RawByteString;
begin
  Dir := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-textfile-' +
    IntToStr(GetProcessID) + '-' + IntToStr(Random(MaxInt));
  ForceDirectories(Dir + '/real');
  try
    Target := Dir + '/real/settings.json';
    AssertTrue(WriteFileReplacing(Target, 'old'));
    AssertEquals(0, fpSymlink('real/settings.json', PChar(Dir + '/link')));
    AssertEquals(0, fpSymlink('link', PChar(Dir + '/link2')));
    AssertTrue(WriteFileReplacing(Dir + '/link2', 'new'));
    AssertEquals('new', string(ReadFileBytes(Target)));
    AssertTrue('still a link', FileGetSymLinkTarget(Dir + '/link2', Link));
    AssertEquals('link', string(Link));
    AssertTrue(FileGetSymLinkTarget(Dir + '/link', Link));
    { One that leads nowhere yet gets its file. }
    AssertEquals(0, fpSymlink('real/later.json', PChar(Dir + '/dangling')));
    AssertTrue(WriteFileReplacing(Dir + '/dangling', 'made'));
    AssertEquals('made', string(ReadFileBytes(Dir + '/real/later.json')));
  finally
    RemoveTree(Dir);
  end;
end;
{$ELSE}
begin
end;
{$ENDIF}

procedure TTextFileTest.TestSplitLf;
var
  Lines: TStringList;
begin
  Lines := TStringList.Create;
  try
    SplitLf('one'#13#10'two'#10#10'three', Lines);
    AssertEquals(4, Lines.Count);
    AssertEquals('one'#13, Lines[0]);
    AssertEquals('two', Lines[1]);
    AssertEquals('', Lines[2]);
    AssertEquals('three', Lines[3]);
    SplitLf('last'#10, Lines);
    AssertEquals(1, Lines.Count);
    SplitLf('', Lines);
    AssertEquals(0, Lines.Count);
  finally
    Lines.Free;
  end;
end;

procedure TTextFileTest.TestBareLine;
begin
  AssertEquals('a', BareLine('a'#13));
  AssertEquals('a', BareLine('a'));
  AssertEquals('', BareLine(''));
  AssertEquals(#13'a', BareLine(#13'a'));
end;

procedure TTextFileTest.TestNextLine;
var
  Start: integer;
  Line: string;
begin
  Start := 1;
  AssertTrue(NextLine('a'#10#10'b', Start, Line));
  AssertEquals('a', Line);
  AssertTrue(NextLine('a'#10#10'b', Start, Line));
  AssertEquals('', Line);
  AssertTrue(NextLine('a'#10#10'b', Start, Line));
  AssertEquals('b', Line);
  AssertFalse(NextLine('a'#10#10'b', Start, Line));
  Start := 1;
  AssertTrue(NextLine('x'#10, Start, Line));
  AssertEquals('x', Line);
  AssertFalse(NextLine('x'#10, Start, Line));
end;

{ Valid UTF-8 comes through as it is; a CP1252 byte, a cut character,
  an overlong form and a surrogate each become U+FFFD. }
procedure TTextFileTest.TestUtf8Clean;
const
  Bad = #$EF#$BF#$BD;
begin
  AssertEquals('', Utf8Clean(''));
  AssertEquals('ändrad ✓ '#$F0#$9F#$98#$80, Utf8Clean('ändrad ✓ '#$F0#$9F#$98#$80));
  AssertEquals('caf' + Bad + ' x', Utf8Clean('caf'#$E9' x'));
  AssertEquals('cut ' + Bad + Bad, Utf8Clean('cut '#$E2#$9C));
  AssertEquals(Bad + Bad + '/', Utf8Clean(#$C0#$AF'/'));
  AssertEquals(Bad + Bad + Bad, Utf8Clean(#$ED#$A0#$80));
  AssertEquals(Bad + 'a', Utf8Clean(#$FF'a'));
end;

{ ASCII as UTF-16LE, without a mark. }
function Le16(const S: string): RawByteString;
var
  i: integer;
begin
  Result := '';
  for i := 1 to Length(S) do
    Result := Result + S[i] + #0;
end;

procedure TTextFileTest.TestDecodeWideText;
var
  Text: RawByteString;
  Enc: string;
  Ints: RawByteString;
  i: integer;
begin
  AssertFalse('empty', DecodeWideText('', Text, Enc));
  AssertEquals('', Enc);
  AssertTrue(DecodeWideText(#$FF#$FE + Le16('ab'#13#10), Text, Enc));
  AssertEquals('UTF-16LE', Enc);
  AssertEquals('the mark is left out', 'ab'#13#10, Text);
  AssertTrue(DecodeWideText(#$FE#$FF#0'a'#$00#$E4, Text, Enc));
  AssertEquals('UTF-16BE', Enc);
  AssertEquals('a'#$C3#$A4, Text);
  AssertTrue(DecodeWideText(#$FF#$FE#0#0'a'#0#0#0#0#$F6#1#0, Text, Enc));
  AssertEquals('UTF-32LE', Enc);
  AssertEquals('past the BMP', 'a'#$F0#$9F#$98#$80, Text);
  AssertTrue(DecodeWideText(#0#0#$FE#$FF#0#0#0'z', Text, Enc));
  AssertEquals('UTF-32BE', Enc);
  AssertEquals('z', Text);
  { A pair: U+1F600 as D83D DE00. }
  AssertTrue(DecodeWideText(#$FF#$FE#$3D#$D8#$00#$DE, Text, Enc));
  AssertEquals(#$F0#$9F#$98#$80, Text);
  AssertTrue(DecodeWideText(#$FF#$FE#$3D#$D8'a'#0, Text, Enc));
  AssertEquals('a lone surrogate', #$EF#$BF#$BD'a', Text);
  AssertTrue(DecodeWideText(#$FF#$FE'a'#0'b', Text, Enc));
  AssertEquals('a byte left over', 'a'#$EF#$BF#$BD, Text);
  { Without a mark. }
  AssertTrue(DecodeWideText(Le16('hello, world'#10), Text, Enc));
  AssertEquals('UTF-16LE', Enc);
  AssertEquals('hello, world'#10, Text);
  { The DE00 of a pair has its zero in the other half. }
  AssertTrue(DecodeWideText(Le16('hello ') + #$3D#$D8#$00#$DE + Le16(#10), Text, Enc));
  AssertEquals('UTF-16LE', Enc);
  AssertEquals('hello '#$F0#$9F#$98#$80#10, Text);
  AssertTrue(DecodeWideText(#0'h'#0'i'#0'!'#$D8#$3D#$DE#$00, Text, Enc));
  AssertEquals('UTF-16BE', Enc);
  AssertEquals('hi!'#$F0#$9F#$98#$80, Text);
  AssertTrue(DecodeWideText(#0'h'#0'i', Text, Enc));
  AssertEquals('UTF-16BE', Enc);
  AssertEquals('hi', Text);
  AssertTrue(DecodeWideText('h'#0#0#0'i'#0#0#0, Text, Enc));
  AssertEquals('UTF-32LE', Enc);
  AssertEquals('hi', Text);
  { As UTF-32 both would be U+A0061, where no character is. }
  AssertTrue(DecodeWideText(Le16('a'#10), Text, Enc));
  AssertEquals('UTF-16LE', Enc);
  AssertEquals('a'#10, Text);
  AssertTrue(DecodeWideText(#0#10#0'a', Text, Enc));
  AssertEquals('UTF-16BE', Enc);
  AssertEquals(#10'a', Text);
  AssertTrue(DecodeWideText(#0#1#4#0, Text, Enc));
  AssertEquals('of both orders the one with a character', 'UTF-32BE', Enc);
  AssertEquals('U+10400', #$F0#$90#$90#$80, Text);
  AssertFalse('a NUL character', DecodeWideText(Le16('ab') + #0#0 + Le16('cd'), Text, Enc));
  AssertFalse('odd length', DecodeWideText(Le16('ab') + 'c', Text, Enc));
  AssertFalse('plain ASCII', DecodeWideText('hello', Text, Enc));
  AssertFalse('a PNG', DecodeWideText(#$89'PNG'#13#10#$1A#10#0#0#0#13'IHDR', Text, Enc));
  { Small numbers as 32-bit integers have the zeros of UTF-32, but are
    control characters. }
  Ints := '';
  for i := 1 to 50 do
    Ints := Ints + Chr(i mod 7) + #0#0#0;
  AssertFalse('small numbers', DecodeWideText(Ints, Text, Enc));
  { As UTF-32 each is U+0080, a control character. }
  AssertFalse('numbers of 128', DecodeWideText(DupeString(#$80#0#0#0, 64), Text, Enc));
  AssertEquals('', Text);
  AssertEquals('', Enc);
end;

procedure TTextFileTest.TestControlPictures;
begin
  AssertEquals('', ControlPictures(''));
  AssertEquals('a'#9'b'#13#10, ControlPictures('a'#9'b'#13#10));
  AssertEquals('x'#$E2#$90#$80'y', ControlPictures('x'#0'y'));
  AssertEquals(#$E2#$90#$9B#$E2#$90#$A1, ControlPictures(#27#127));
  AssertEquals('ä', ControlPictures('ä'));
end;

procedure TTextFileTest.TestJsonTooDeep;
begin
  AssertFalse(JsonTooDeep('{"a": [1, {"b": [2]}]}'));
  AssertFalse('at the limit', JsonTooDeep(StringOfChar('[', MaxNesting) +
    StringOfChar(']', MaxNesting)));
  AssertTrue('one deeper', JsonTooDeep(StringOfChar('[', MaxNesting + 1)));
  AssertTrue(JsonTooDeep(StringOfChar('[', 100000)));
  AssertFalse('brackets in a string', JsonTooDeep('["' + StringOfChar('[', 500) + '"]'));
  AssertTrue('an escaped quote does not end it',
    JsonTooDeep('["\"", ' + StringOfChar('[', 500)));
  AssertFalse('closers do not go below none', JsonTooDeep(StringOfChar(']', 500) + '[1]'));
  { GetJSON reads a string in single quotes too, where a double quote
    is a character and hides nothing. }
  AssertTrue('a double quote in a single-quoted string',
    JsonTooDeep('[''"'', ' + StringOfChar('[', 500)));
  AssertFalse('brackets in a single-quoted string',
    JsonTooDeep('[''' + StringOfChar('[', 500) + ''']'));
  AssertTrue('a single quote in a string',
    JsonTooDeep('["''", ' + StringOfChar('[', 500)));
  { For a parser that reads comments, a bracket in one is none: a
    closer there does not take a level back, and openers there are no
    levels. }
  AssertFalse('comments are text to a strict parser',
    JsonTooDeep('{"a":' + DupeString('/*]*/[', 500) + '0', False));
  AssertTrue('a closer in a comment',
    JsonTooDeep('{"a":' + DupeString('/*]*/[', 500) + '0', True));
  AssertTrue('a closer in a line comment',
    JsonTooDeep('{"a":' + DupeString('//]'#10'[', 500) + '0', True));
  AssertFalse('openers in comments', JsonTooDeep('[1 /* ' + StringOfChar('[', 500) +
    ' */, 2 // ' + StringOfChar('{', 500) + #10']', True));
  AssertTrue('a comment left open hides nothing before it',
    JsonTooDeep(StringOfChar('[', 500) + '/*', True));
  AssertFalse('a slash in a string', JsonTooDeep('["//", "/*", [1]]', True));
end;

procedure TTextFileTest.TestTomlTooDeep;
var
  Deep: string;
begin
  Deep := StringOfChar('[', MaxNesting + 1);
  AssertFalse(TomlTooDeep('[a]'#10'x = [1, [2]]'#10'[[b]]'#10'y = {z = 1}'#10));
  AssertTrue(TomlTooDeep('x = ' + Deep));
  AssertFalse('in a basic string', TomlTooDeep('x = "' + Deep + '"'));
  AssertFalse('in a literal one', TomlTooDeep('x = ''' + Deep + ''''));
  AssertFalse('in a comment', TomlTooDeep('# ' + Deep));
  AssertFalse('in a multi-line string', TomlTooDeep('x = """'#10 + Deep + '"""'));
  AssertFalse('in a multi-line literal', TomlTooDeep('x = '''''''#10 + Deep + ''''''''));
  { What would hide the nesting if the scan took these for strings. }
  AssertTrue('a quote in a multi-line string',
    TomlTooDeep('x = """a"b"""'#10'y = ' + Deep));
  AssertTrue('quotes before the closing three', TomlTooDeep('x = """a""""'#10'y = ' + Deep));
  AssertTrue('a quote in a comment', TomlTooDeep('# "'#10'y = ' + Deep));
  AssertTrue('a string not closed ends at its line', TomlTooDeep('x = "a'#10'y = ' + Deep));
  { A dotted key or header makes a table of each part. }
  AssertFalse('a dotted key at the limit', TomlTooDeep(DupeString('a.', MaxNesting) + 'c = 1'));
  AssertTrue('a dotted key', TomlTooDeep(DupeString('a.', MaxNesting + 1) + 'c = 1'));
  AssertTrue(TomlTooDeep(DupeString('a.', 45000) + 'c = 1'));
  AssertTrue('a header', TomlTooDeep('[' + DupeString('a.', 45000) + 'c]'#10'x = 1'));
  AssertTrue('quoted parts', TomlTooDeep(DupeString('"a".', 45000) + 'c = 1'));
  AssertTrue('dots through inline tables',
    TomlTooDeep('x = ' + DupeString('{' + DupeString('a.', 99) + 'a = ', 3) + '1}}}'));
  AssertFalse('lines start again', TomlTooDeep(DupeString(DupeString('a.', 150) + 'c = 1'#10, 3)));
  AssertFalse('floats in a long array',
    TomlTooDeep('x = [' + DupeString('1.5, ', 1000) + '2.5]'));
  AssertFalse('dots in a string key', TomlTooDeep('"' + DupeString('a.', 500) + '" = 1'));
end;

procedure TTextFileTest.TestGetJSONLimited;
var
  Data: TJSONData;
  Raised: boolean;
begin
  Data := GetJSONLimited('{"a": [1, 2]}');
  try
    AssertEquals(2, TJSONObject(Data).Arrays['a'].Count);
  finally
    Data.Free;
  end;
  Raised := False;
  try
    GetJSONLimited(StringOfChar('[', 50000)).Free;
  except
    on E: EJSON do
      Raised := Pos('Nested deeper', E.Message) > 0;
  end;
  AssertTrue('too deep', Raised);
end;

procedure TTextFileTest.TestXmlTooDeep;
var
  Deep, Wide: string;
  i: integer;
begin
  Deep := DupeString('<a>', MaxNesting + 1);
  AssertFalse(XmlTooDeep('<?xml version="1.0"?><CONFIG><A><B Value="1"/></A></CONFIG>'));
  AssertFalse('at the limit', XmlTooDeep(DupeString('<a>', MaxNesting) +
    DupeString('</a>', MaxNesting)));
  AssertTrue('one deeper', XmlTooDeep(Deep));
  AssertTrue(XmlTooDeep(DupeString('<a x="1">', 30000)));
  AssertFalse('empty elements', XmlTooDeep('<r>' + DupeString('<a/>', 500) + '</r>'));
  AssertFalse('closed ones', XmlTooDeep(DupeString('<a></a>', 500)));
  AssertFalse('in a comment', XmlTooDeep('<r><!-- ' + Deep + ' --></r>'));
  AssertFalse('in CDATA', XmlTooDeep('<r><![CDATA[' + Deep + ']]></r>'));
  AssertFalse('in an instruction', XmlTooDeep('<?p ' + Deep + '?><r/>'));
  { What would hide the nesting if the scan took these the wrong way. }
  AssertTrue('a > in a value', XmlTooDeep('<r v="a>b/">' + Deep));
  AssertTrue('/> in a value', XmlTooDeep(DupeString('<a v="/>">', MaxNesting + 1)));
  { UTF-16, where U+0122 has a byte that reads as a quote and would hide
    the elements after it from a scan of bytes. }
  Wide := #$FF#$FE;
  for i := 1 to Length(Deep) do
    Wide := Wide + Deep[i] + #0;
  AssertTrue('UTF-16', XmlTooDeep(#$FF#$FE'<'#0'r'#0' '#0'v'#0'='#0'"'#0#$22#$01'"'#0'>'#0 +
    Copy(Wide, 3, MaxInt)));
end;

procedure TTextFileTest.TestUnescapeC;
begin
  AssertEquals('a'#10'b'#9'c'#13'\', UnescapeC('a\nb\tc\r\\'));
  AssertEquals('"q"', UnescapeC('\"q\"'));
  AssertEquals(#7#8#12#11, UnescapeC('\a\b\f\v'));
  AssertEquals('end\', UnescapeC('end\'));
  AssertEquals('', UnescapeC(''));
end;

{ Two names never meet, and on Unix they are in a folder of the user's
  own that no one else may enter, not in the shared /tmp itself. }
procedure TTextFileTest.TestTempFileNamePrivate;
var
  A, B: string;
  {$IFDEF UNIX}
  Info: Stat;
  {$ENDIF}
begin
  A := TempFileName('gittan-test-');
  B := TempFileName('gittan-test-');
  AssertTrue('two names', A <> B);
  AssertTrue('nothing there yet', not FileExists(A));
  AssertTrue('the folder is there', DirectoryExists(ExtractFileDir(A)));
  {$IFDEF UNIX}
  AssertTrue('not the temporary folder itself',
    ExcludeTrailingPathDelimiter(ExtractFileDir(A)) <>
    ExcludeTrailingPathDelimiter(GetTempDir));
  AssertEquals(0, fpLStat(ExtractFileDir(A), Info));
  AssertTrue('a folder, not a link', fpS_ISDIR(Info.st_mode));
  AssertEquals('the user''s', fpGetUID, Info.st_uid);
  AssertEquals('closed to others', 0, Info.st_mode and &077);
  {$ENDIF}
end;

initialization
  RegisterTest(TTextFileTest);
end.
