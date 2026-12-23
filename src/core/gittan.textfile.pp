unit gittan.textfile;

{** Small helpers for text as git and the files have it, byte for byte:
  reading a whole file, splitting at LF with the CRs kept, a line
  without its CR, walking the lines of git's output, and undoing the
  backslash escapes the symbol index and .po files write, and writing a
  whole file through a temporary one renamed over it. No LCL; tested in
  tests/testtextfile.pp. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson;

{** The bytes of the file AFileName, unconverted; raises when it cannot
  be read, or gives fewer bytes than its size (EReadError). }
function ReadFileBytes(const AFileName: string): RawByteString;

{** The bytes of AFileName in ABytes when it is a plain file of at most
  AMaxBytes, read through the one handle its type and size are asked of,
  so a file put in its place or grown after a check of the name is
  never read past the limit. On Unix the open does not wait: a FIFO with
  no writer at the name is passed over, as are a socket, a device and a
  folder; a symbolic link to a plain file is followed. False, with
  ABytes empty, when it is none of that or cannot be read whole. }
function ReadPlainFileBytes(const AFileName: string; AMaxBytes: Int64;
  out ABytes: RawByteString): boolean;

{$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
{** The same of a handle that is open already, which stays open. }
function ReadPlainHandleBytes(AHandle: THandle; AMaxBytes: Int64;
  out ABytes: RawByteString): boolean;
{$ENDIF}

{** Whether AName is a plain file, following a symbolic link: not a
  FIFO, socket or device, whose open or read would wait, nor a folder.
  On Windows, where there are none of those to meet, FileExists. }
function IsRegularFile(const AName: string): boolean;

{** AText's lines into ALines (cleared first), split at LF only, so each
  keeps the CR a CRLF file ends it with. A final LF starts no line. }
procedure SplitLf(const AText: RawByteString; ALines: TStrings);

{** ALine without the CR a CRLF file ends it with. }
function BareLine(const ALine: string): string;

{** The line of S that starts at AStart, without its LF, in ALine;
  AStart moves past it. False at the end of S. }
function NextLine(const S: string; var AStart: integer; out ALine: string): boolean;

{** S with the C escapes read: \n, \t, \r, \a, \b, \f, \v and a
  backslash before any other character for that character. }
function UnescapeC(const S: string): string;

{** The deepest a JSON, TOML or XML file a repository holds may nest its
  arrays, tables and elements. fpjson, toml-fp and fcl-xml (with the
  code that walks its tree) read nesting by recursion, and
  100 000 levels end the process on a stack overflow that no except
  catches, so a deeper text is refused before it is parsed. }
const
  MaxNesting = 200;
  {** The largest TOML file of .gittan that is parsed, in bytes. toml-fp
    takes time that grows with the square of a number's length (its
    underscores are deleted one by one) and memory a hundred times the
    text's size, and the files are read on the main thread with every
    snapshot. }
  MaxTomlBytes = 64 * 1024;

resourcestring
  rsNestedTooDeep = 'Nested deeper than %d levels.';
  rsTomlTooLarge = 'The file is too large to be read here (over %d KB).';

{** The bytes of the TOML file AFileName, as ReadFileBytes gives them; an
  exception when there are more than MaxTomlBytes, before any is read. }
function ReadTomlBytes(const AFileName: string): RawByteString;

{** Whether AJson nests arrays and objects deeper than MaxNesting, its
  strings left out, and with AComments its comments too (// to the
  line's end, /* to */), for text a parser with joComments reads: a
  bracket in a comment is none to that parser, so "/*]*/[" a thousand
  times is a thousand levels deep to it. }
function JsonTooDeep(const AJson: string; AComments: boolean = False): boolean;

{** GetJSON of AJson, which raises as on text that is not JSON when it
  nests deeper than MaxNesting; for JSON that others write, an
  extension's included. }
function GetJSONLimited(const AJson: string): TJSONData;

{** The same for TOML: its basic, literal and multi-line strings and its
  comments left out, inline tables and arrays counted, and the parts of
  a dotted key or table header (a.b.c, [a.b.c]) as one level each. }
function TomlTooDeep(const AToml: string): boolean;

{** The same for XML: its elements counted, an empty one (<a/>) not,
  comments, CDATA sections, processing instructions and the quoted
  values of attributes left out. Text with a NUL byte counts as too
  deep: UTF-16 or UTF-32, which the scan of bytes cannot read (a
  character with a byte of 22h would pass for a quote) and the parser
  can. }
function XmlTooDeep(const AXml: string): boolean;

{** S with every byte that does not start a valid UTF-8 character (a
  CP1252 é, a character cut in half, an overlong form or a surrogate)
  replaced by U+FFFD, so a JSON body built from it is valid UTF-8. }
function Utf8Clean(const S: RawByteString): RawByteString;

{** ABytes as UTF-8 in AUtf8 when they are UTF-16 or UTF-32 text, which
  git calls binary for the NULs in it, with the encoding's name in
  AEncoding ('UTF-16LE', 'UTF-16BE', 'UTF-32LE' or 'UTF-32BE'). A byte
  order mark says which, and is left out of AUtf8; without one, UTF-16
  is told by the zero byte most characters of a Latin text have in the
  same half, and UTF-32 by the zero high byte every character has, and
  in both nearly all of what the start of the text decodes to must be
  printable, so an array of small numbers is not taken for text. A
  surrogate without its other half, a code point past U+10FFFF and a
  byte left over at the end become U+FFFD. False, with both empty, for
  anything else, empty bytes too. }
function DecodeWideText(const ABytes: RawByteString; out AUtf8: RawByteString;
  out AEncoding: string): boolean;

{** S, which is UTF-8, with the C0 control characters other than tab,
  LF and CR, and DEL, shown as their Control Pictures (U+2400 for NUL to
  U+241F, U+2421 for DEL), so a text with stray NULs can be put in the
  editor. }
function ControlPictures(const S: RawByteString): RawByteString;

{** The object TGittanRepo.FileChanges gives the line of a diff that
  ends its side without a newline (git's "\ No newline at end of file"
  after it): a mark, never an object to use or free. }
function NoNewlineMark: TObject;

{** Whether ALines' line AIndex has NoNewlineMark or NoNewlineCrMark. }
function HasNoNewline(ALines: TStrings; AIndex: integer): boolean;

{** The object TGittanRepo.FileChanges gives a line of a diff that ended
  in CR before the CR was taken off it, a line of HEAD's side ('-' or
  ' ') put back as it was (LeaveOutText). A mark, never an object to
  use or free. }
function CrMark: TObject;

{** The object TGittanRepo.FileChanges gives the last line of a side
  that ends in a CR of its own and no newline after it ("old\r" at the
  end of the file): both NoNewlineMark and CrMark, so the CR, taken off
  the text as for any line, is put back with it (LeaveOutText). A mark,
  never an object to use or free. }
function NoNewlineCrMark: TObject;

{** Whether ALines' line AIndex has CrMark or NoNewlineCrMark. }
function HasCr(ALines: TStrings; AIndex: integer): boolean;

{** A path in the temporary folder that no other call, in this process
  or another, gets: APrefix, the process id and a count. Nothing is
  there (a file an earlier run with the same id left is deleted); the
  caller writes it, or git makes it. GetTempFileName only skips names
  that exist, so two threads asking before either wrote got the same.
  On Unix the folder is one of the user's own inside the temporary one
  (PrivateTempDir), since /tmp is shared: another user could otherwise
  put a file or a link at the name first and read or redirect what is
  written there, a partial commit's text among it. }
function TempFileName(const APrefix: string): string;

{** Writes AText as the whole of AFileName, creating its folder: into a
  temporary file beside it first (AFileName, the process id, a count of
  the writes and .tmp, so two writers never share one), then renamed over
  it in one step, so a failed or cut write leaves the old file as it
  was. A symbolic link at AFileName stays: the file it leads to is the
  one replaced (a settings file linked into a folder of dotfiles).
  AMode is the new file's permissions on Unix (&600 for one with a
  secret in it), less the umask; Windows has none. False when it could
  not be written. }
function WriteFileReplacing(const AFileName: RawByteString; const AText: RawByteString;
  AMode: integer = &644): boolean;

{** Renames AFrom over ATo, in one step also where a rename replaces no
  file (Windows): ATo is the old file or the new one, never none. }
function MoveReplacing(const AFrom, ATo: RawByteString): boolean;

{** AFileName, or the file the symbolic link there leads to, through a
  few links at most (a loop of them ends there); a relative target
  counts from the link's folder. }
function ThroughLinks(const AFileName: RawByteString): RawByteString;

implementation

uses
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}BaseUnix,{$ENDIF}
  { The parser GetJSON reads with. }
  jsonparser;

{ ASize bytes of AStream from where it stands, every one of them:
  ReadBuffer raises EReadError when a read comes short (an I/O error, a
  file cut meanwhile), where Read would give 0 and a prefix would pass
  for the whole file. }
function ReadStreamBytes(AStream: TStream; ASize: Int64): RawByteString;
const
  { ReadBuffer takes a Longint count: a file over 2 GiB is read in parts. }
  Chunk = 1 shl 30;
var
  Got, n: Int64;
begin
  Result := '';
  SetLength(Result, ASize);
  Got := 0;
  while Got < ASize do
  begin
    n := ASize - Got;
    if n > Chunk then
      n := Chunk;
    AStream.ReadBuffer(Result[Got + 1], n);
    Inc(Got, n);
  end;
end;

function ReadFileBytes(const AFileName: string): RawByteString;
var
  F: TFileStream;
begin
  F := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
  try
    { The size asked once, and every byte of it read. }
    Result := ReadStreamBytes(F, F.Size);
  finally
    F.Free;
  end;
end;

{$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
function ReadPlainHandleBytes(AHandle: THandle; AMaxBytes: Int64;
  out ABytes: RawByteString): boolean;
var
  Info: Stat;
  Got, Room: Int64;
  n, Want: TSsize;
begin
  ABytes := '';
  Result := False;
  if (FpFStat(AHandle, Info) <> 0) or not FpS_ISREG(Info.st_mode) or
    (Info.st_size > AMaxBytes) then
    Exit;
  { To its end, not to its size: the files of /proc say they are empty,
    those of /sys that they hold a page. }
  SetLength(ABytes, Info.st_size + 1);
  Got := 0;
  repeat
    if Got = Length(ABytes) then
    begin
      { One byte over the limit tells that there is more. }
      Room := Got * 2 + 4096;
      if Room > AMaxBytes then
        Room := AMaxBytes + 1;
      SetLength(ABytes, Room);
    end;
    n := Length(ABytes) - Got;
    if n > 1 shl 30 then
      n := 1 shl 30;
    Want := n;
    { A signal that came first is no end: Continue would go to the loop's
      condition, which takes it for one. }
    repeat
      n := FpRead(AHandle, ABytes[Got + 1], Want);
    until (n >= 0) or (fpgeterrno <> ESysEINTR);
    if n > 0 then
      Inc(Got, n);
  until (n <= 0) or (Got > AMaxBytes);
  Result := (n = 0) and (Got <= AMaxBytes);
  if not Result then
    Got := 0;
  SetLength(ABytes, Got);
end;
{$ENDIF}

function ReadPlainFileBytes(const AFileName: string; AMaxBytes: Int64;
  out ABytes: RawByteString): boolean;
{$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
var
  Fd: cint;
begin
  ABytes := '';
  Result := False;
  { Without waiting: a FIFO put there would hold the open until a writer
    came, and is refused below with what is not a plain file. }
  repeat
    Fd := FpOpen(AFileName, O_RDONLY or O_NONBLOCK);
  until (Fd >= 0) or (fpgeterrno <> ESysEINTR);
  if Fd < 0 then
    Exit;
  try
    try
      Result := ReadPlainHandleBytes(Fd, AMaxBytes, ABytes);
    except
      on Exception do
      begin
        ABytes := '';
        Result := False;
      end;
    end;
  finally
    FpClose(Fd);
  end;
end;
{$ELSE}
var
  F: TFileStream;
  Size: Int64;
begin
  ABytes := '';
  Result := False;
  if not FileExists(AFileName) then
    Exit;
  try
    F := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
    try
      Size := F.Size;
      if Size > AMaxBytes then
        Exit;
      ABytes := ReadStreamBytes(F, Size);
      Result := True;
    finally
      F.Free;
    end;
  except
    on Exception do
      ABytes := '';
  end;
end;
{$ENDIF}

function IsRegularFile(const AName: string): boolean;
{$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
var
  Info: Stat;
begin
  Result := (FpStat(AName, Info) = 0) and FpS_ISREG(Info.st_mode);
end;
{$ELSE}
begin
  Result := FileExists(AName);
end;
{$ENDIF}

procedure SplitLf(const AText: RawByteString; ALines: TStrings);
var
  i, Start: integer;
begin
  ALines.Clear;
  Start := 1;
  for i := 1 to Length(AText) do
    if AText[i] = #10 then
    begin
      ALines.Add(Copy(AText, Start, i - Start));
      Start := i + 1;
    end;
  if Start <= Length(AText) then
    ALines.Add(Copy(AText, Start, MaxInt));
end;

function BareLine(const ALine: string): string;
begin
  Result := ALine;
  if (Result <> '') and (Result[Length(Result)] = #13) then
    SetLength(Result, Length(Result) - 1);
end;

function NextLine(const S: string; var AStart: integer; out ALine: string): boolean;
var
  Stop: integer;
begin
  Result := AStart <= Length(S);
  if not Result then
  begin
    ALine := '';
    Exit;
  end;
  Stop := Pos(#10, S, AStart);
  if Stop = 0 then
    Stop := Length(S) + 1;
  ALine := Copy(S, AStart, Stop - AStart);
  AStart := Stop + 1;
end;

function UnescapeC(const S: string): string;
var
  i, n: integer;
begin
  Result := '';
  SetLength(Result, Length(S));
  n := 0;
  i := 1;
  while i <= Length(S) do
  begin
    Inc(n);
    if (S[i] = '\') and (i < Length(S)) then
    begin
      Inc(i);
      case S[i] of
        'n': Result[n] := #10;
        't': Result[n] := #9;
        'r': Result[n] := #13;
        'a': Result[n] := #7;
        'b': Result[n] := #8;
        'f': Result[n] := #12;
        'v': Result[n] := #11;
        else
          Result[n] := S[i];
      end;
    end
    else
      Result[n] := S[i];
    Inc(i);
  end;
  SetLength(Result, n);
end;

function JsonTooDeep(const AJson: string; AComments: boolean): boolean;
var
  i, Depth: integer;
  Quote: char;
begin
  Depth := 0;
  i := 1;
  while i <= Length(AJson) do
  begin
    case AJson[i] of
      '/':
        if AComments and (i < Length(AJson)) and (AJson[i + 1] = '/') then
          while (i < Length(AJson)) and not (AJson[i + 1] in [#10, #13]) do
            Inc(i)
        else if AComments and (i < Length(AJson)) and (AJson[i + 1] = '*') then
        begin
          Inc(i, 2);
          while (i < Length(AJson)) and not ((AJson[i] = '*') and (AJson[i + 1] = '/')) do
            Inc(i);
          Inc(i);
        end;
      { GetJSON is not strict and reads a string in single quotes too. }
      '"', '''':
      begin
        Quote := AJson[i];
        Inc(i);
        while (i <= Length(AJson)) and (AJson[i] <> Quote) do
        begin
          if AJson[i] = '\' then
            Inc(i);
          Inc(i);
        end;
      end;
      '[', '{':
      begin
        Inc(Depth);
        if Depth > MaxNesting then
          Exit(True);
      end;
      ']', '}':
        if Depth > 0 then
          Dec(Depth);
    end;
    Inc(i);
  end;
  Result := False;
end;

function Utf8Clean(const S: RawByteString): RawByteString;
const
  Bad = #$EF#$BF#$BD;
var
  i, n, Len, k: integer;
  b: byte;
  Code, Least: longword;
  Ok: boolean;
  Out: integer;
begin
  Len := Length(S);
  { A bad byte grows to three. }
  SetLength(Result, Len * 3);
  Out := 0;
  i := 1;
  while i <= Len do
  begin
    b := Ord(S[i]);
    if b < $80 then
    begin
      n := 0;
      Least := 0;
      Code := b;
    end
    else if b and $E0 = $C0 then
    begin
      n := 1;
      Least := $80;
      Code := b and $1F;
    end
    else if b and $F0 = $E0 then
    begin
      n := 2;
      Least := $800;
      Code := b and $0F;
    end
    else if b and $F8 = $F0 then
    begin
      n := 3;
      Least := $10000;
      Code := b and $07;
    end
    else
      n := -1;
    Ok := (n >= 0) and (i + n <= Len);
    if Ok then
      for k := 1 to n do
        if Ord(S[i + k]) and $C0 <> $80 then
        begin
          Ok := False;
          Break;
        end
        else
          Code := (Code shl 6) or (Ord(S[i + k]) and $3F);
    { Overlong forms, surrogates and code points past U+10FFFF are not
      UTF-8 either. }
    if Ok and ((Code < Least) or (Code > $10FFFF) or
      ((Code >= $D800) and (Code <= $DFFF))) then
      Ok := False;
    if Ok then
    begin
      Move(S[i], Result[Out + 1], n + 1);
      Inc(Out, n + 1);
      Inc(i, n + 1);
    end
    else
    begin
      Move(Bad[1], Result[Out + 1], 3);
      Inc(Out, 3);
      Inc(i);
    end;
  end;
  SetLength(Result, Out);
end;

{ Code as UTF-8 at Out + 1 of S, which has room for it; Out moves past
  it. }
procedure PutUtf8(var S: RawByteString; var Out: integer; Code: longword);
begin
  if Code < $80 then
  begin
    S[Out + 1] := Chr(Code);
    Inc(Out);
  end
  else if Code < $800 then
  begin
    S[Out + 1] := Chr($C0 or (Code shr 6));
    S[Out + 2] := Chr($80 or (Code and $3F));
    Inc(Out, 2);
  end
  else if Code < $10000 then
  begin
    S[Out + 1] := Chr($E0 or (Code shr 12));
    S[Out + 2] := Chr($80 or ((Code shr 6) and $3F));
    S[Out + 3] := Chr($80 or (Code and $3F));
    Inc(Out, 3);
  end
  else
  begin
    S[Out + 1] := Chr($F0 or (Code shr 18));
    S[Out + 2] := Chr($80 or ((Code shr 12) and $3F));
    S[Out + 3] := Chr($80 or ((Code shr 6) and $3F));
    S[Out + 4] := Chr($80 or (Code and $3F));
    Inc(Out, 4);
  end;
end;

const
  { How much of a text without a byte order mark is looked at, as git
    looks at the first 8000 bytes for a NUL. }
  WideSniffBytes = 8000;
  { The least share of the characters there that must be printable. }
  WidePrintable = 0.95;

type
  TWideKind = (wkUtf16LE, wkUtf16BE, wkUtf32LE, wkUtf32BE);

{ The code unit of ABytes at AAt (1-based), two bytes of it for UTF-16
  and four for UTF-32. }
function UnitAt(const ABytes: RawByteString; AAt: integer; AKind: TWideKind): longword;
var
  b: PByte;
begin
  b := @ABytes[AAt];
  case AKind of
    wkUtf16LE: Result := b[0] or (longword(b[1]) shl 8);
    wkUtf16BE: Result := b[1] or (longword(b[0]) shl 8);
    wkUtf32LE: Result := b[0] or (longword(b[1]) shl 8) or (longword(b[2]) shl 16) or
        (longword(b[3]) shl 24);
  else
    Result := b[3] or (longword(b[2]) shl 8) or (longword(b[1]) shl 16) or
      (longword(b[0]) shl 24);
  end;
end;

{ The code points of ABytes from AStart to ALast (1-based, inclusive) read
  as AKind, into AUtf8 when AOut is set; the count of them in ACount and
  of the printable ones in APrintable. }
procedure DecodeWide(const ABytes: RawByteString; AStart, ALast: integer; AKind: TWideKind;
  AOut: boolean; out AUtf8: RawByteString; out ACount, APrintable: integer);
var
  Size, i, Out: integer;
  Code, Low: longword;
begin
  if AKind in [wkUtf16LE, wkUtf16BE] then
    Size := 2
  else
    Size := 4;
  AUtf8 := '';
  if AOut then
    { Two bytes of UTF-16 are at most three of UTF-8, four (a pair) are
      four; four of UTF-32 are at most four; a lone byte is three. }
    SetLength(AUtf8, (ALast - AStart + 1) * 3 div 2 + 4);
  Out := 0;
  ACount := 0;
  APrintable := 0;
  i := AStart;
  while i <= ALast do
  begin
    if i + Size - 1 > ALast then
    begin
      { A byte or three left over: a cut character. }
      Code := $FFFD;
      i := ALast + 1;
    end
    else
    begin
      Code := UnitAt(ABytes, i, AKind);
      Inc(i, Size);
      if Size = 2 then
      begin
        if (Code >= $D800) and (Code <= $DBFF) and (i + 1 <= ALast) then
        begin
          Low := UnitAt(ABytes, i, AKind);
          if (Low >= $DC00) and (Low <= $DFFF) then
          begin
            Code := $10000 + ((Code - $D800) shl 10) + (Low - $DC00);
            Inc(i, 2);
          end
          else
            Code := $FFFD;
        end
        else if (Code >= $D800) and (Code <= $DFFF) then
          Code := $FFFD;
      end
      else if (Code > $10FFFF) or ((Code >= $D800) and (Code <= $DFFF)) then
        Code := $FFFD;
    end;
    Inc(ACount);
    { Neither the C0 nor the C1 control characters: 80 00 00 00 again and
      again is an array of numbers. Nor the planes with no character in
      them: 61 00 0A 00 is "a" and a line break in UTF-16, and U+A0061 in
      UTF-32. }
    if ((Code >= $20) and not ((Code >= $40000) and (Code <= $DFFFF)) and not ((Code >= $7F) and (Code <= $9F)) and (Code <> $FFFD)) or (Code = 9) or
      (Code = 10) or (Code = 13) then
      Inc(APrintable);
    if AOut then
      PutUtf8(AUtf8, Out, Code);
  end;
  if AOut then
    SetLength(AUtf8, Out);
end;

function DecodeWideText(const ABytes: RawByteString; out AUtf8: RawByteString;
  out AEncoding: string): boolean;
const
  Names: array[TWideKind] of string = ('UTF-16LE', 'UTF-16BE', 'UTF-32LE', 'UTF-32BE');
var
  Len, Start, Sniff, i, Zero0, Zero1, Pairs, Count, Printable: integer;
  Kind: TWideKind;
  Found: boolean;
  Dummy: RawByteString;
  b: PByte;
begin
  AUtf8 := '';
  AEncoding := '';
  Len := Length(ABytes);
  if Len < 2 then
    Exit(False);
  b := PByte(@ABytes[1]);
  Kind := wkUtf16LE;
  Found := True;
  Start := 1;
  { UTF-32LE's mark starts with UTF-16LE's, so it is asked first. }
  if (Len >= 4) and (b[0] = $FF) and (b[1] = $FE) and (b[2] = 0) and (b[3] = 0) then
  begin
    Kind := wkUtf32LE;
    Start := 5;
  end
  else if (Len >= 4) and (b[0] = 0) and (b[1] = 0) and (b[2] = $FE) and (b[3] = $FF) then
  begin
    Kind := wkUtf32BE;
    Start := 5;
  end
  else if (b[0] = $FF) and (b[1] = $FE) then
  begin
    Kind := wkUtf16LE;
    Start := 3;
  end
  else if (b[0] = $FE) and (b[1] = $FF) then
  begin
    Kind := wkUtf16BE;
    Start := 3;
  end
  else
    Found := False;
  if not Found then
  begin
    Sniff := Len;
    if Sniff > WideSniffBytes then
      Sniff := WideSniffBytes;
    { UTF-32 first: every character has its high byte zero and the next
      at most $10, which would pass for UTF-16 NULs. }
    if (Len mod 4 = 0) and (Sniff >= 4) then
    begin
      Sniff := Sniff - Sniff mod 4;
      { Short ones may pass for both, 00 01 04 00, with a character in one
        of them alone. }
      for Kind := wkUtf32LE to wkUtf32BE do
      begin
        Found := True;
        i := 0;
        while Found and (i < Sniff) do
        begin
          if Kind = wkUtf32LE then
            Found := (b[i + 3] = 0) and (b[i + 2] <= $10)
          else
            Found := (b[i] = 0) and (b[i + 1] <= $10);
          Inc(i, 4);
        end;
        if Found then
        begin
          DecodeWide(ABytes, 1, Sniff, Kind, False, Dummy, Count, Printable);
          Found := Printable >= Count * WidePrintable;
        end;
        if Found then
          Break;
      end;
    end;
    if not Found and (Len mod 2 = 0) then
    begin
      Sniff := Len;
      if Sniff > WideSniffBytes then
        Sniff := WideSniffBytes;
      Sniff := Sniff - Sniff mod 2;
      Zero0 := 0;
      Zero1 := 0;
      Pairs := Sniff div 2;
      i := 0;
      while i < Sniff do
      begin
        { A NUL character is no text's. }
        if (b[i] = 0) and (b[i + 1] = 0) then
          Exit(False);
        if b[i] = 0 then
          Inc(Zero0)
        else if b[i + 1] = 0 then
          Inc(Zero1);
        Inc(i, 2);
      end;
      { Most characters with the zero in one half. The other half may have
        one now and then, as the DE00 of a pair or U+0100. }
      if Zero1 * 2 > Pairs then
      begin
        Kind := wkUtf16LE;
        Found := True;
      end
      else if Zero0 * 2 > Pairs then
      begin
        Kind := wkUtf16BE;
        Found := True;
      end;
      if Found then
      begin
        DecodeWide(ABytes, 1, Sniff, Kind, False, Dummy, Count, Printable);
        Found := Printable >= Count * WidePrintable;
      end;
    end;
    if not Found then
      Exit(False);
  end;
  DecodeWide(ABytes, Start, Len, Kind, True, AUtf8, Count, Printable);
  AEncoding := Names[Kind];
  Result := True;
end;

function ControlPictures(const S: RawByteString): RawByteString;
var
  i, Out: integer;
  c: byte;
begin
  SetLength(Result, Length(S) * 3);
  Out := 0;
  for i := 1 to Length(S) do
  begin
    c := Ord(S[i]);
    if ((c < $20) and not (c in [9, 10, 13])) or (c = $7F) then
    begin
      if c = $7F then
        c := $21;
      { U+2400 + c: E2 90 80 + c. }
      Result[Out + 1] := #$E2;
      Result[Out + 2] := #$90;
      Result[Out + 3] := Chr($80 + c);
      Inc(Out, 3);
    end
    else
    begin
      Result[Out + 1] := S[i];
      Inc(Out);
    end;
  end;
  SetLength(Result, Out);
end;

function ReadTomlBytes(const AFileName: string): RawByteString;
var
  F: TFileStream;
begin
  Result := '';
  F := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
  try
    if F.Size > MaxTomlBytes then
      raise Exception.CreateFmt(rsTomlTooLarge, [MaxTomlBytes div 1024]);
    SetLength(Result, F.Size);
    if Result <> '' then
      F.ReadBuffer(Result[1], Length(Result));
  finally
    F.Free;
  end;
end;

function GetJSONLimited(const AJson: string): TJSONData;
begin
  if JsonTooDeep(AJson) then
    raise EJSON.CreateFmt(rsNestedTooDeep, [MaxNesting]);
  Result := GetJSON(AJson);
end;

function TomlTooDeep(const AToml: string): boolean;
var
  i, Depth, Dots, Carried: integer;
  { What Carried was outside each bracket open. }
  Outer: array[1..MaxNesting] of integer;

  function At(const AQuote: string): boolean;
  begin
    Result := Copy(AToml, i, Length(AQuote)) = AQuote;
  end;

  { Past a multi-line string opened at i: to its closing three quotes
    and the one or two quotes of the content TOML lets stand before
    them. A backslash escapes in the basic kind only. }
  procedure SkipMultiLine(AQuote: char; AEscapes: boolean);
  begin
    Inc(i, 3);
    while (i <= Length(AToml)) and not At(StringOfChar(AQuote, 3)) do
    begin
      if AEscapes and (AToml[i] = '\') then
        Inc(i);
      Inc(i);
    end;
    Inc(i, 3);
    while (i <= Length(AToml)) and (AToml[i] = AQuote) do
      Inc(i);
  end;

  { Past a one-line string opened at i, to its quote or the end of the
    line, where a string that is not closed ends. }
  procedure SkipLine(AQuote: char; AEscapes: boolean);
  begin
    Inc(i);
    while (i <= Length(AToml)) and not (AToml[i] in [AQuote, #10]) do
    begin
      if AEscapes and (AToml[i] = '\') and (i < Length(AToml)) and
        (AToml[i + 1] <> #10) then
        Inc(i);
      Inc(i);
    end;
    Inc(i);
  end;

{ toml-fp makes a table of every part of a dotted key, a.b.c = 1 or
  [a.b.c], and frees them by recursion too, so the dots count as levels:
  those of the key and value being read (Dots, which a comma, a line or
  a bracket starts again) on top of the brackets open and of the keys
  that led into them (Carried). A dot in a value, the one of 1.5, adds
  one to its key's. }
begin
  Depth := 0;
  Dots := 0;
  Carried := 0;
  i := 1;
  while i <= Length(AToml) do
    if At('"""') then
      SkipMultiLine('"', True)
    else if At('''''''') then
      SkipMultiLine('''', False)
    else
    begin
      case AToml[i] of
        '"': SkipLine('"', True);
        '''': SkipLine('''', False);
        '#':
          while (i <= Length(AToml)) and (AToml[i] <> #10) do
            Inc(i);
        '.':
        begin
          Inc(Dots);
          if Depth + Carried + Dots > MaxNesting then
            Exit(True);
          Inc(i);
        end;
        ',', #10:
        begin
          Dots := 0;
          Inc(i);
        end;
        '[', '{':
        begin
          Inc(Depth);
          if Depth + Carried + Dots > MaxNesting then
            Exit(True);
          Outer[Depth] := Carried;
          Inc(Carried, Dots);
          Dots := 0;
          Inc(i);
        end;
        ']', '}':
        begin
          if Depth > 0 then
          begin
            Carried := Outer[Depth];
            Dec(Depth);
          end;
          Dots := 0;
          Inc(i);
        end;
        else
          Inc(i);
      end;
    end;
  Result := False;
end;

function XmlTooDeep(const AXml: string): boolean;
var
  i, Depth: integer;

  function At(const AText: string): boolean;
  begin
    Result := Copy(AXml, i, Length(AText)) = AText;
  end;

  { Past the first AEnd from i on, or to the end of the text. }
  procedure SkipPast(const AEnd: string);
  var
    Found: SizeInt;
  begin
    Found := Pos(AEnd, AXml, i);
    if Found = 0 then
      i := Length(AXml) + 1
    else
      i := Found + Length(AEnd);
  end;

  { Past the tag opened at i, to its >; a > in a quoted value does not
    end it. Whether it ends in />. }
  function SkipTag: boolean;
  var
    Quote: char;
  begin
    Result := False;
    Inc(i);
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
    Result := (i <= Length(AXml)) and (AXml[i - 1] = '/');
    Inc(i);
  end;

begin
  if Pos(#0, AXml) > 0 then
    Exit(True);
  Depth := 0;
  i := 1;
  while i <= Length(AXml) do
    if AXml[i] <> '<' then
      Inc(i)
    else if At('<!--') then
      SkipPast('-->')
    else if At('<![CDATA[') then
      SkipPast(']]>')
    else if At('<?') then
      SkipPast('?>')
    else if At('<!') then
      SkipPast('>')
    else if At('</') then
    begin
      if Depth > 0 then
        Dec(Depth);
      SkipPast('>');
    end
    else if not SkipTag then
    begin
      Inc(Depth);
      if Depth > MaxNesting then
        Exit(True);
    end;
  Result := False;
end;

{$IFDEF WINDOWS}
{ Declared here rather than taken from the Windows unit, whose DeleteFile
  would shadow that of SysUtils. }
function MoveFileExW(AFrom, ATo: PWideChar; AFlags: longword): LongBool; stdcall;
  external 'kernel32' name 'MoveFileExW';

const
  MOVEFILE_REPLACE_EXISTING = 1;
  MOVEFILE_WRITE_THROUGH = 8;
{$ENDIF}

var
  { The writes so far, which name each one's temporary file. }
  WriteCount: longint = 0;
{$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  { The private folder PrivateTempDir settled on, '' before the first. }
  PrivateTemp: string = '';
  { The jobs' threads ask for temporary files too. }
  PrivateTempLock: TRTLCriticalSection;
{$ENDIF}

function ThroughLinks(const AFileName: RawByteString): RawByteString;
var
  Target: RawByteString;
  n: integer;
begin
  Result := AFileName;
  for n := 1 to 8 do
  begin
    {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
    { readlink itself: FileGetSymLinkTarget reads no link whose file is
      not there yet. '' for what is no link. }
    Target := fpReadLink(Result);
    if Target = '' then
      Exit;
    {$ELSE}
    Target := '';
    { It raises for a name that is not there, a file not yet written. }
    try
      if not FileGetSymLinkTarget(Result, Target) or (Target = '') then
        Exit;
    except
      Exit;
    end;
    {$ENDIF}
    if (Target[1] in AllowDirectorySeparators) or
      ((Length(Target) > 1) and (Target[2] = ':')) then
      Result := Target
    else
      Result := ExpandFileName(ExtractFilePath(ExpandFileName(Result)) + Target);
  end;
end;

function NoNewlineMark: TObject;
begin
  Result := TObject(PtrUInt(1));
end;

function HasNoNewline(ALines: TStrings; AIndex: integer): boolean;
begin
  Result := (AIndex >= 0) and (AIndex < ALines.Count) and
    ((ALines.Objects[AIndex] = NoNewlineMark) or (ALines.Objects[AIndex] = NoNewlineCrMark));
end;

function CrMark: TObject;
begin
  Result := TObject(PtrUInt(2));
end;

function NoNewlineCrMark: TObject;
begin
  Result := TObject(PtrUInt(3));
end;

function HasCr(ALines: TStrings; AIndex: integer): boolean;
begin
  Result := (AIndex >= 0) and (AIndex < ALines.Count) and
    ((ALines.Objects[AIndex] = CrMark) or (ALines.Objects[AIndex] = NoNewlineCrMark));
end;

{$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
{ Whether ADir is a folder (not a link to one) of this user that no one
  else may enter. }
function OwnPrivateDir(const ADir: string): boolean;
var
  Info: Stat;
begin
  Result := (fpLStat(ADir, Info) = 0) and fpS_ISDIR(Info.st_mode) and
    (Info.st_uid = fpGetUID) and ((Info.st_mode and &077) = 0);
end;

{ The temporary folder's gittan-<uid>, made 0700 when it is not there;
  when someone else's or a link is there, a new folder of the user's
  own with a name nobody can tell in advance. The temporary folder
  itself only when no folder can be made, as before. }
function PrivateTempDir: string;
var
  Base, Dir, Name: string;
  i: integer;
begin
  Dir := PrivateTemp;
  if (Dir <> '') and OwnPrivateDir(Dir) then
    Exit(IncludeTrailingPathDelimiter(Dir));
  Base := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-' + IntToStr(fpGetUID);
  fpMkdir(Base, &700);
  if OwnPrivateDir(Base) then
    Dir := Base
  else
  begin
    Dir := '';
    Randomize;
    for i := 1 to 20 do
    begin
      Name := Base + '-' + IntToHex(Random($7FFFFFFF), 8);
      if fpMkdir(Name, &700) = 0 then
      begin
        Dir := Name;
        Break;
      end;
    end;
  end;
  if Dir = '' then
    Exit(IncludeTrailingPathDelimiter(GetTempDir));
  PrivateTemp := Dir;
  Result := IncludeTrailingPathDelimiter(Dir);
end;
{$ENDIF}

function TempFileName(const APrefix: string): string;
begin
  {$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
  EnterCriticalSection(PrivateTempLock);
  try
    Result := PrivateTempDir;
  finally
    LeaveCriticalSection(PrivateTempLock);
  end;
  {$ELSE}
  Result := IncludeTrailingPathDelimiter(GetTempDir);
  {$ENDIF}
  Result := Result + APrefix + IntToStr(GetProcessID) + '-' +
    IntToStr(InterLockedIncrement(WriteCount)) + '.tmp';
  DeleteFile(Result);
end;

function MoveReplacing(const AFrom, ATo: RawByteString): boolean;
begin
  {$IFDEF WINDOWS}
  { RenameFile does not replace a file on Windows; MoveFileEx does, in
    one step, so the file on disk stays the old one when it fails. }
  Result := MoveFileExW(PWideChar(UTF8Decode(AFrom)), PWideChar(UTF8Decode(ATo)),
    MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH);
  {$ELSE}
  Result := RenameFile(AFrom, ATo);
  {$ENDIF}
end;

function WriteFileReplacing(const AFileName: RawByteString; const AText: RawByteString;
  AMode: integer): boolean;
var
  Name, Temp: RawByteString;
  F: THandle;
begin
  Result := False;
  { The rename would put the new file in the link's place. }
  Name := ThroughLinks(AFileName);
  Temp := Name + '.' + IntToStr(GetProcessID) + '-' +
    IntToStr(InterLockedIncrement(WriteCount)) + '.tmp';
  ForceDirectories(ExtractFileDir(Name));
  { One left by an earlier run with the same process id would keep its
    own mode. }
  DeleteFile(Temp);
  F := FileCreate(Temp, AMode);
  if F = THandle(-1) then
    Exit;
  Result := (AText = '') or (FileWrite(F, AText[1], Length(AText)) = Length(AText));
  { On the disk before the rename: a crash after it could otherwise leave
    the new name on a file whose bytes never got there, and the old one
    gone. }
  { A flush that fails leaves the old file: the new one may not be on
    the disk. }
  if Result then
    Result := FileFlush(F);
  FileClose(F);
  if not Result then
  begin
    DeleteFile(Temp);
    Exit;
  end;
  Result := MoveReplacing(Temp, Name);
  if not Result then
    DeleteFile(Temp);
end;

{$IF DEFINED(UNIX) OR DEFINED(HAIKU)}
initialization
  InitCriticalSection(PrivateTempLock);
  { A backslash is part of a name here, as git and the system have it:
    FPC takes it for a separator everywhere, so SetDirSeparators and
    ExpandFileName made "a\b.txt" a file b.txt in a folder a. With
    this they leave it, in every unit: they read this set. }
  AllowDirectorySeparators := ['/'];

finalization
  DoneCriticalSection(PrivateTempLock);
{$ENDIF}

end.
