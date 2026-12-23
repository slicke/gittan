{ Ported from Trndi (https://github.com/slicke/trndi), GPL-3.0. }

unit gittan.ext.perm;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, StrUtils, Math,
  gittan.sha256, gittan.ext.fs;

type
  {** Coarse permission groups. ui/timers are baseline (granted without prompt);
      data (the repository's content), net, exec, settings, forge (the
      forge's tool with the user's account) and fs (the files of @paths)
      must be declared in the extension manifest and approved. }
  TExtPermGroup = (epData, epUI, epTimers, epNet, epExec, epSettings, epForge, epFs);
  TExtPermSet = set of TExtPermGroup;

  {** Parsed manifest from an extension's leading /* ... */ comment block.
      @name and @copyright are preferred; the historical first-line and (c)
      forms remain supported for existing extensions. }
  TExtManifest = record
    DisplayName: string;
    Author: string;
    Version: string;
    Description: string;
    Homepage: string;
    License: string;
    Requested: TExtPermSet;
    {** The repositories it runs for (@repos), every one when empty. }
    Repos: TStringArray;
    {** The forges it runs for (@forges), by name in lower case, every
      one when empty. }
    Forges: TStringArray;
    {** The files and folders Gittan.fs may use (@paths), which fs needs. }
    Paths: TStringArray;
    IsValid: boolean;
    ErrorMessage: string;
  end;

  {** A namespace of Gittan and the permission without which it is not
    there. }
  TExtNamespacePerm = record
    Name: string;
    Perm: TExtPermGroup;
  end;

const
  {** The most patterns @paths may name: the permission prompt lists them
    all, and has to fit on a screen for the user to see what is asked. }
  ExtMaxPaths = 16;

  {** The namespaces a permission gives, which ExtUnaskedUses looks for:
    a new permission adds its namespaces here. }
  ExtNamespacePerms: array[0..7] of TExtNamespacePerm = (
    (Name: 'repo'; Perm: epData),
    (Name: 'git'; Perm: epExec),
    (Name: 'exec'; Perm: epExec),
    (Name: 'forge'; Perm: epForge),
    (Name: 'forges'; Perm: epForge),
    (Name: 'fs'; Perm: epFs),
    (Name: 'net'; Perm: epNet),
    (Name: 'app'; Perm: epSettings));

  {** Always granted, no prompt. }
  PermBaseline: TExtPermSet = [epUI, epTimers];
  {** Must appear in @perms and be approved by the user. }
  PermPromptable: TExtPermSet = [epData, epNet, epExec, epSettings, epForge, epFs];
  {** Human-readable names. Order matches TExtPermGroup. }
  PermGroupName: array[TExtPermGroup] of string =
    ('data', 'ui', 'timers', 'net', 'exec', 'settings', 'forge', 'fs');
  PermGroupDesc: array[TExtPermGroup] of string =
    ('Read the repositories: the files and their content, changes and history',
     'Show dialogs, cards and messages, add commands to the menus, keep its own settings',
     'Schedule timers',
     'Make network requests (fetch)',
     'Run git and other programs',
     'Read Gittan''s own settings',
     'Use your account on the forge through its tool (gh): read and change whatever the ' +
     'account may',
     'Read files and folders in these paths, outside the repositories too, and write and ' +
     'remove them where they are not read only');

{** Parse the leading /* ... */ block from an extension source. A UTF-8 BOM
    and a single compiler-emitted "use strict"; prologue line are tolerated
    before it. Invalid directives make IsValid False and explain the reason
    in ErrorMessage. }
function ParseExtManifest(const Script: string): TExtManifest;

{** SHA-256 hex digest of the script source. Used to detect edits and force re-prompt. }
function HashScript(const Script: string): string;

{** Stable extension id derived from the file path. Lower-case basename, no extension. }
function ExtIdFromPath(const FileName: string): string;

{** Convert a permission set to comma-separated names, baseline excluded. }
function PermSetToCSV(const s: TExtPermSet): string;

{** Parse "net, exec, settings" into a set. Unknown names are ignored.
    ParseExtManifest validates permission names for extension manifests. }
function CSVToPermSet(const s: string): TExtPermSet;

{** Map a name like "net" to epNet. Returns False if unknown. }
function ParsePermName(const s: string; out g: TExtPermGroup): boolean;

{** APath on lines of at most AMax bytes, each after AIndent, broken
  after a directory separator where there is one (else where a UTF-8
  character starts): a label breaks at blanks alone and would cut off a
  path that has none. }
function BreakPath(const APath, AIndent: string; AMax: integer): string;

{** What ASource uses that ARequested (@perms) does not give, as
  "Gittan.fs needs fs" lines, '' for nothing: Gittan.<namespace> of
  ExtNamespacePerms, and a namespace imported by name from "gittan". A
  use the script guards (typeof Gittan.fs, Gittan.fs?., or
  Gittan.permissions.has("fs") anywhere in it) is taken to be meant, and
  left out. Text alone: a use in a comment or a string counts too. }
function ExtUnaskedUses(const ASource: string; const ARequested: TExtPermSet): string;

{** A remote's URL as @repos compares it: host and path in lower case,
    without the scheme, the user, the port, a trailing slash or ".git",
    so https://github.com/a/b.git and git@github.com:a/b are both
    github.com/a/b. }
function RemoteUrlKey(const AUrl: string): string;

{** Whether the repository at ARoot, with the remotes ARemoteUrls (a line
    each, "remote.<name>.url <url>" as RemoteUrlsIn gives them), is one of
    APatterns (@repos): a pattern that starts with /, ~, \\ or a drive is
    a root (~ the home folder), any other a remote (RemoteUrlKey); * and ?
    are wildcards. True when APatterns is empty. }
function ExtRepoInScope(const APatterns: TStringArray; const ARoot, ARemoteUrls: string): boolean;

{** Whether all of AText is what APattern says: * is any text, none and
  separators too, ? one character, and any other itself, ANoCase without
  regard to case. StrUtils' IsWild takes a ? past the end of the text for
  met ("/*??" and "/x"), which would let a script in where its pattern
  does not. }
function MatchesPattern(const AText, APattern: string; ANoCase: boolean): boolean;

{** Whether the forge AForgeName ("GitHub", '' for none) is one of
  AForges (@forges, in lower case): True when AForges is empty, False
  for no forge when it is not. }
function ExtForgeInScope(const AForges: TStringArray; const AForgeName: string): boolean;

implementation

function BreakPath(const APath, AIndent: string; AMax: integer): string;
var
  Line: string;
  i, Cut: integer;
begin
  Result := '';
  Line := APath;
  while Length(Line) > AMax do
  begin
    Cut := 0;
    for i := AMax downto 2 do
      if Line[i] in AllowDirectorySeparators then
      begin
        Cut := i;
        Break;
      end;
    if Cut = 0 then
    begin
      Cut := AMax;
      { Not inside a UTF-8 character: back to the start of the one cut. }
      while (Cut > 1) and (Ord(Line[Cut + 1]) and $C0 = $80) do
        Dec(Cut);
    end;
    Result := Result + AIndent + Copy(Line, 1, Cut) + LineEnding;
    Delete(Line, 1, Cut);
  end;
  Result := Result + AIndent + Line;
end;

function ParsePermName(const s: string; out g: TExtPermGroup): boolean;
var
  gi: TExtPermGroup;
  lc: string;
begin
  Result := False;
  lc := LowerCase(Trim(s));
  for gi := Low(TExtPermGroup) to High(TExtPermGroup) do
    if PermGroupName[gi] = lc then
    begin
      g := gi;
      Exit(True);
    end;
end;

function PermSetToCSV(const s: TExtPermSet): string;
var
  g: TExtPermGroup;
begin
  Result := '';
  for g := Low(TExtPermGroup) to High(TExtPermGroup) do
    if g in s then
    begin
      if Result <> '' then Result := Result + ',';
      Result := Result + PermGroupName[g];
    end;
end;

function CSVToPermSet(const s: string): TExtPermSet;
var
  parts: TStringArray;
  i: integer;
  g: TExtPermGroup;
begin
  Result := [];
  parts := s.Split([',', ' ', #9], TStringSplitOptions.ExcludeEmpty);
  for i := 0 to High(parts) do
    if ParsePermName(parts[i], g) then
      Include(Result, g);
end;

function HashScript(const Script: string): string;
var
  digest: TSHA256Digest;
  i: integer;
const
  HexChars: array[0..15] of char = '0123456789abcdef';
begin
  digest := SHA256String(Script);
  SetLength(Result, SizeOf(digest) * 2);
  for i := 0 to SizeOf(digest) - 1 do
  begin
    Result[1 + i * 2]     := HexChars[digest[i] shr 4];
    Result[2 + i * 2 + 0] := HexChars[digest[i] and $0F];
  end;
end;

function ExtIdFromPath(const FileName: string): string;
var
  base: string;
begin
  base := ExtractFileName(FileName);
  if LowerCase(ExtractFileExt(base)) = '.js' then
    base := Copy(base, 1, Length(base) - 3);
  Result := LowerCase(base);
end;

{ The first colon of S outside an IPv6 host's brackets ([::1]:22), 0
  when there is none. }
function HostColon(const S: string): integer;
var
  i: integer;
  InBrackets: boolean;
begin
  InBrackets := False;
  for i := 1 to Length(S) do
    case S[i] of
      '[': InBrackets := True;
      ']': InBrackets := False;
      ':': if not InBrackets then Exit(i);
    end;
  Result := 0;
end;

function RemoteUrlKey(const AUrl: string): string;
var
  s: string;
  p, Slash: integer;
begin
  s := LowerCase(Trim(AUrl));
  p := Pos('://', s);
  if p > 0 then
  begin
    Delete(s, 1, p + 2);
    Slash := Pos('/', s);
    if Slash = 0 then
      Slash := Length(s) + 1;
    p := Pos('@', s);
    if (p > 0) and (p < Slash) then
    begin
      Delete(s, 1, p);
      Dec(Slash, p);
    end;
    p := HostColon(s);
    if (p > 0) and (p < Slash) then
      Delete(s, p, Slash - p);
  end
  else if (s <> '') and not (s[1] in ['/', '.', '~', '\']) then
  begin
    { user@host:owner/repo, git's scp form: the colon comes before any
      slash. }
    Slash := Pos('/', s);
    if Slash = 0 then
      Slash := Length(s) + 1;
    p := HostColon(s);
    if (p > 0) and (p < Slash) then
    begin
      s[p] := '/';
      p := Pos('@', s);
      if (p > 0) and (p < Slash) then
        Delete(s, 1, p);
    end;
  end;
  while (s <> '') and (s[Length(s)] = '/') do
    SetLength(s, Length(s) - 1);
  if Copy(s, Length(s) - 3, 4) = '.git' then
    SetLength(s, Length(s) - 4);
  Result := s;
end;

{ A root or a root pattern with / for a separator and no trailing one. }
function ScopePath(const APath: string): string;
begin
  Result := StringReplace(APath, '\', '/', [rfReplaceAll]);
  while (Length(Result) > 1) and (Result[Length(Result)] = '/') do
    SetLength(Result, Length(Result) - 1);
end;

function IsPathPattern(const APattern: string): boolean;
begin
  Result := (APattern <> '') and ((APattern[1] in ['/', '~', '\']) or
    ((Length(APattern) >= 3) and (APattern[1] in ['A'..'Z', 'a'..'z']) and
    (APattern[2] = ':') and (APattern[3] in ['/', '\'])));
end;

function MatchesPattern(const AText, APattern: string; ANoCase: boolean): boolean;
var
  Text, Pattern: string;
  t, p, Star, From: integer;

  { Past the character at t: all bytes of one in UTF-8. }
  procedure Skip(var AAt: integer);
  begin
    Inc(AAt);
    while (AAt <= Length(Text)) and (Ord(Text[AAt]) and $C0 = $80) do
      Inc(AAt);
  end;

begin
  Text := AText;
  Pattern := APattern;
  if ANoCase then
  begin
    Text := AnsiUpperCase(Text);
    Pattern := AnsiUpperCase(Pattern);
  end;
  t := 1;
  p := 1;
  { The last * met, and where what comes after it was last tried. }
  Star := 0;
  From := 0;
  while t <= Length(Text) do
    if (p <= Length(Pattern)) and (Pattern[p] = '*') then
    begin
      Star := p;
      From := t;
      Inc(p);
    end
    else if (p <= Length(Pattern)) and (Pattern[p] = '?') then
    begin
      Skip(t);
      Inc(p);
    end
    else if (p <= Length(Pattern)) and (Pattern[p] = Text[t]) then
    begin
      Inc(t);
      Inc(p);
    end
    else if Star > 0 then
    begin
      Skip(From);
      t := From;
      p := Star + 1;
    end
    else
      Exit(False);
  while (p <= Length(Pattern)) and (Pattern[p] = '*') do
    Inc(p);
  Result := p > Length(Pattern);
end;

function ExtRepoInScope(const APatterns: TStringArray; const ARoot, ARemoteUrls: string): boolean;
var
  Pattern, Root, Line, Url: string;
  p: integer;
begin
  if Length(APatterns) = 0 then
    Exit(True);
  Root := ScopePath(ARoot);
  for Pattern in APatterns do
    if IsPathPattern(Pattern) then
    begin
      { GetUserDir ends in a separator, so ~/x would give two. }
      if Pattern[1] = '~' then
        Url := ScopePath(ExcludeTrailingPathDelimiter(GetUserDir) + Copy(Pattern, 2, MaxInt))
      else
        Url := ScopePath(Pattern);
      if (Root <> '') and MatchesPattern(Root, Url, not FileNameCaseSensitive) then
        Exit(True);
    end
    else
      for Line in ARemoteUrls.Split([#10]) do
      begin
        p := Pos(' ', Line);
        if p = 0 then
          Continue;
        Url := RemoteUrlKey(Copy(Line, p + 1, MaxInt));
        if (Url <> '') and MatchesPattern(Url, RemoteUrlKey(Pattern), False) then
          Exit(True);
      end;
  Result := False;
end;

function IsIdentChar(C: char): boolean;
begin
  Result := C in ['A'..'Z', 'a'..'z', '0'..'9', '_', '$'];
end;

function IsSpaceChar(C: char): boolean;
begin
  Result := C in [' ', #9, #10, #11, #12, #13];
end;

const
  { What is whitespace to JavaScript beyond ASCII, a byte order mark with
    it. }
  WideBlanks: array[0..18] of string = (#$C2#$A0, #$EF#$BB#$BF, #$E1#$9A#$80,
    #$E2#$80#$80, #$E2#$80#$81, #$E2#$80#$82, #$E2#$80#$83, #$E2#$80#$84, #$E2#$80#$85,
    #$E2#$80#$86, #$E2#$80#$87, #$E2#$80#$88, #$E2#$80#$89, #$E2#$80#$8A, #$E2#$80#$A8,
    #$E2#$80#$A9, #$E2#$80#$AF, #$E2#$81#$9F, #$E3#$80#$80);

{ How long the whitespace that starts at AAt is, or with ABefore the one
  that ends before it: 0 for none. }
function BlankAt(const ASource: string; AAt: integer; ABefore: boolean = False): integer;
var
  Blank: string;
begin
  if not ABefore and (AAt <= Length(ASource)) and IsSpaceChar(ASource[AAt]) or
    ABefore and (AAt > 1) and (AAt - 1 <= Length(ASource)) and IsSpaceChar(ASource[AAt - 1]) then
    Exit(1);
  { Each of them is of bytes past ASCII: most characters are not, and
    are past at once. }
  if not ABefore and ((AAt > Length(ASource)) or (Ord(ASource[AAt]) < $C2)) or
    ABefore and ((AAt < 2) or (AAt - 1 > Length(ASource)) or (Ord(ASource[AAt - 1]) < $80)) then
    Exit(0);
  for Blank in WideBlanks do
    if not ABefore and (Copy(ASource, AAt, Length(Blank)) = Blank) or
      ABefore and (AAt > Length(Blank)) and
      (Copy(ASource, AAt - Length(Blank), Length(Blank)) = Blank) then
      Exit(Length(Blank));
  Result := 0;
end;

{ Whether a line ends at AAt, as JavaScript has it: U+2028 and U+2029
  end one too, and a // comment with it. }
function EolAt(const ASource: string; AAt: integer): boolean;
begin
  Result := (ASource[AAt] in [#10, #13]) or (ASource[AAt] = #$E2) and
    (AAt + 2 <= Length(ASource)) and (ASource[AAt + 1] = #$80) and
    (ASource[AAt + 2] in [#$A8, #$A9]);
end;

{ Whether the character that ends before AAt, or with AAfter the one that
  starts there, is of an identifier: a letter beyond ASCII is one too. }
function IdentBeside(const ASource: string; AAt: integer; AAfter: boolean): boolean;
var
  Blank: string;
  C: char;
begin
  if AAfter then
  begin
    if AAt > Length(ASource) then
      Exit(False);
    C := ASource[AAt];
  end
  else
  begin
    if AAt < 2 then
      Exit(False);
    C := ASource[AAt - 1];
  end;
  if C < #128 then
    Exit(IsIdentChar(C));
  for Blank in WideBlanks do
    if AAfter and (Copy(ASource, AAt, Length(Blank)) = Blank) or
      not AAfter and (AAt > Length(Blank)) and
      (Copy(ASource, AAt - Length(Blank), Length(Blank)) = Blank) then
      Exit(False);
  Result := True;
end;

type
  { For each place in a source, where what is no blank and no comment
    comes next: the place itself when it is neither; and whether a dot
    comes before that place, with no more than blanks and comments between
    them (AfterDot); and, in brackets or not, where the "/" is that ends a
    regular expression that has come so far, 0 for none (RegExpEnd). }
  TPastBlanks = record
    Next: array of integer;
    Member: array of boolean;
    Close: array[boolean] of array of integer;
  end;

{ APast of ASource, made when it is asked for the first time and kept by
  the caller: in one pass from the end, so that neither a comment many
  matches come before nor a row of them is gone through again for each.
  A comment without an end runs to the source's. }
function PastBlanks(const ASource: string; AAt: integer; var APast: TPastBlanks): integer;
var
  i, Len, Blank, Close, CloseNext, CloseAfter, Eol: integer;
begin
  if APast.Next = nil then
  begin
    Len := Length(ASource);
    SetLength(APast.Next, Len + 2);
    APast.Next[Len + 1] := Len + 1;
    { Past the first "*/" that starts at i, i + 1 and i + 2 or later: the
      "/*" at i is closed by the last of them, as "/*/" closes nothing. }
    Close := Len + 1;
    CloseNext := Len + 1;
    Eol := Len + 1;
    for i := Len downto 1 do
    begin
      CloseAfter := CloseNext;
      CloseNext := Close;
      if (i < Len) and (ASource[i] = '*') and (ASource[i + 1] = '/') then
        Close := i + 2;
      if EolAt(ASource, i) then
        Eol := i;
      Blank := BlankAt(ASource, i);
      if Blank > 0 then
        APast.Next[i] := APast.Next[i + Blank]
      else if (i < Len) and (ASource[i] = '/') and (ASource[i + 1] = '*') then
        APast.Next[i] := APast.Next[CloseAfter]
      else if (i < Len) and (ASource[i] = '/') and (ASource[i + 1] = '/') then
        APast.Next[i] := APast.Next[Eol]
      else
        APast.Next[i] := i;
    end;
  end;
  Result := APast.Next[AAt];
end;

type
  { Where a look through a source from its start is (NextOfCode): the
    place, the quote of the string or template it is in, #0 for none, and
    the last place before it that is neither blank nor comment, 0 for
    none, -1 for the end of a regular expression; and the last such place
    before the word that ends there. Opens has a character for each "("
    not closed yet, #1 for one a control statement has its condition in,
    and Blocks for each brace, #1 for one of statements or of a class;
    Control is whether the last bracket of those that closed ended a
    condition or a block. }
  TCodeScan = record
    At, Last, Before: integer;
    Quote: char;
    Opens, Blocks: string;
    Control: boolean;
  end;

{ The word of ASource that ends at ALast (TCodeScan.Last); '' for none, or
  for one that is a name, after the dot of a member at ABefore
  (TCodeScan.Before). }
function WordBefore(const ASource: string; ALast, ABefore: integer): string;
var
  Start: integer;
begin
  Start := ALast;
  while (Start > 0) and (IsIdentChar(ASource[Start]) or (ASource[Start] > #127)) do
    Dec(Start);
  if (ABefore > 0) and (ASource[ABefore] = '.') then
    Exit('');
  Result := Copy(ASource, Start + 1, ALast - Start);
end;

{ Whether a "(" after what ends at ALast, with ABefore before it, has the
  condition of a control statement in it, or what a loop goes through. }
function OpensControl(const ASource: string; ALast, ABefore: integer): boolean;
const
  Words: array[0..3] of string = ('if', 'while', 'for', 'with');
var
  Name: string;
begin
  Name := WordBefore(ASource, ALast, ABefore);
  Result := AnsiMatchStr(Name, Words) or
    (Name = 'await') and (WordBefore(ASource, ABefore, 0) = 'for');
end;

{ Whether a brace that opens after what ends at ALast, with ABefore before it, begins a
  block and not an object: after nothing, a statement, a closing bracket,
  the "=>" of a function or a word that no value comes after. After a ":"
  it is taken for an object, as in one. }
function OpensBlock(const ASource: string; ALast, ABefore: integer): boolean;
const
  Words: array[0..12] of string = ('return', 'typeof', 'case', 'in', 'of', 'delete', 'void',
    'throw', 'new', 'instanceof', 'yield', 'await', 'default');
begin
  if ALast <= 0 then
    Exit(True);
  if IsIdentChar(ASource[ALast]) or (ASource[ALast] > #127) then
    Exit(not AnsiMatchStr(WordBefore(ASource, ALast, ABefore), Words));
  Result := (ASource[ALast] in [';', '{', '}', ')', ']', '"', '''', '`']) or
    (ALast > 1) and (ASource[ALast] = '>') and (ASource[ALast - 1] = '=');
end;

{ Whether a "/" after what ends at ALast (TCodeScan.Last) begins a regular
  expression, and does not divide: after nothing, an operator, an opening
  bracket or a word such as return, which after the dot of a member at
  ABefore (TCodeScan.Before) is a name. After a closing one it is taken
  to divide, as (a + b) / c, but for the one of a condition or a block
  (AControl), as if (a) /b/.test(c). }
function RegExpAfter(const ASource: string; ALast, ABefore: integer; AControl: boolean): boolean;
const
  Words: array[0..13] of string = ('return', 'typeof', 'case', 'in', 'of', 'delete', 'void',
    'throw', 'new', 'else', 'do', 'instanceof', 'yield', 'await');
begin
  if ALast <= 0 then
    Exit(ALast = 0);
  if ASource[ALast] in [')', '}'] then
    Exit(AControl);
  if ASource[ALast] in [']', '"', '''', '`'] then
    Exit(False);
  if not (IsIdentChar(ASource[ALast]) or (ASource[ALast] > #127)) then
    { After "a++" it divides. }
    Exit(not ((ASource[ALast] in ['+', '-']) and (ALast > 1) and
      (ASource[ALast - 1] = ASource[ALast])));
  Result := AnsiMatchStr(WordBefore(ASource, ALast, ABefore), Words);
end;

{ The place of the "/" that ends the regular expression that begins at
  AAt; 0 when the line ends before it, and it is none. One in brackets
  ([/]) or after a backslash ends nothing. The ends are found once for
  the source, in one pass from its end, as a line may have very many that
  begin and none that ends. }
function RegExpEnd(const ASource: string; AAt: integer; var APast: TPastBlanks): integer;
var
  i, Len: integer;
  InClass: boolean;
begin
  if APast.Close[False] = nil then
  begin
    Len := Length(ASource);
    for InClass in boolean do
      SetLength(APast.Close[InClass], Len + 3);
    for i := Len downto 1 do
      if not EolAt(ASource, i) then
        for InClass in boolean do
          case ASource[i] of
            '\':
              if (i < Len) and not EolAt(ASource, i + 1) then
                APast.Close[InClass][i] := APast.Close[InClass][i + 2];
            '[': APast.Close[InClass][i] := APast.Close[True][i + 1];
            ']': APast.Close[InClass][i] := APast.Close[False][i + 1];
            '/':
              if InClass then
                APast.Close[InClass][i] := APast.Close[InClass][i + 1]
              else
                APast.Close[InClass][i] := i;
            else
              APast.Close[InClass][i] := APast.Close[InClass][i + 1];
          end;
  end;
  Result := APast.Close[False][AAt + 1];
end;

{ Takes AScan to the next character of ASource that is in no comment and no
  regular expression, and no quote of a string or template; what is in
  those is told by Quote. A "//" or "/*" in a string (an address) starts
  no comment. False at the end. APast is PastBlanks'. }
function NextOfCode(const ASource: string; var AScan: TCodeScan; var APast: TPastBlanks): boolean;
var
  C: char;
  Close: integer;

  function InWord(AChar: char): boolean;
  begin
    Result := IsIdentChar(AChar) or (AChar > #127);
  end;

begin
  while AScan.At < Length(ASource) do
  begin
    Inc(AScan.At);
    C := ASource[AScan.At];
    case C of
      '/':
        if AScan.Quote = #0 then
        begin
          if PastBlanks(ASource, AScan.At, APast) > AScan.At then
          begin
            AScan.At := PastBlanks(ASource, AScan.At, APast) - 1;
            Continue;
          end;
          Close := 0;
          if RegExpAfter(ASource, AScan.Last, AScan.Before, AScan.Control) then
            Close := RegExpEnd(ASource, AScan.At, APast);
          if Close > 0 then
          begin
            AScan.At := Close;
            AScan.Last := -1;
            Continue;
          end;
        end;
      '\':
        begin
          { Escaped: no end of the string, and "\/" no start of a comment
            in a regular expression not known for one. A line's end may be
            of two characters. }
          if (AScan.Quote <> #0) and (Copy(ASource, AScan.At + 1, 2) = #13#10) then
            Inc(AScan.At, 2)
          else if (AScan.At < Length(ASource)) and ((AScan.Quote <> #0) or
            (ASource[AScan.At + 1] = '/')) then
            Inc(AScan.At);
          Continue;
        end;
      '"', '''', '`':
        if AScan.Quote in [#0, C] then
        begin
          if AScan.Quote = #0 then
            AScan.Quote := C
          else
            AScan.Quote := #0;
          AScan.Last := AScan.At;
          Continue;
        end;
      #10, #13:
        begin
          { Only a template goes on: a quote of a regular expression not
            known for one does no harm past its line. }
          if AScan.Quote <> '`' then
            AScan.Quote := #0;
          Continue;
        end;
    end;
    if (AScan.Quote = #0) and (BlankAt(ASource, AScan.At) = 0) then
    begin
      if C = '(' then
        AScan.Opens := AScan.Opens + Chr(Ord(OpensControl(ASource, AScan.Last, AScan.Before)))
      else if C = ')' then
      begin
        AScan.Control := (AScan.Opens <> '') and (AScan.Opens[Length(AScan.Opens)] = #1);
        SetLength(AScan.Opens, Max(0, Length(AScan.Opens) - 1));
      end
      else if C = '{' then
        AScan.Blocks := AScan.Blocks + Chr(Ord(OpensBlock(ASource, AScan.Last, AScan.Before)))
      else if C = '}' then
      begin
        AScan.Control := (AScan.Blocks <> '') and (AScan.Blocks[Length(AScan.Blocks)] = #1);
        SetLength(AScan.Blocks, Max(0, Length(AScan.Blocks) - 1));
      end;
      if (AScan.Last <> AScan.At - 1) or (AScan.Last = 0) or not InWord(C) or
        not InWord(ASource[AScan.Last]) then
        AScan.Before := AScan.Last;
      AScan.Last := AScan.At;
    end;
    { All of a blank beyond ASCII, whose later bytes are none on their
      own. }
    if AScan.Quote = #0 then
      Inc(AScan.At, Max(0, BlankAt(ASource, AScan.At) - 1));
    Exit(True);
  end;
  Result := False;
end;

{ Whether what is at AAt comes after a dot, blanks and comments between
  them or not, but for the last of a spread's three. APast is PastBlanks':
  the dots are found once for the source, from its start, as only from
  there it is known what a comment is: one that ends in a dot makes a
  member of nothing. The dots of a string make none either; a template's
  are taken, as it may have code. }
function AfterDot(const ASource: string; AAt: integer; var APast: TPastBlanks): boolean;
var
  Scan: TCodeScan;
begin
  if APast.Member = nil then
  begin
    SetLength(APast.Member, Length(ASource) + 2);
    Scan := Default(TCodeScan);
    while NextOfCode(ASource, Scan, APast) do
      if (ASource[Scan.At] = '.') and (Scan.Quote in [#0, '`']) and not ((Scan.At > 2) and
        (ASource[Scan.At - 1] = '.') and (ASource[Scan.At - 2] = '.')) then
        APast.Member[PastBlanks(ASource, Scan.At + 1, APast)] := True;
  end;
  Result := APast.Member[AAt];
end;

{ Whether a name of its own starts at AAt: no identifier character before
  it, and no dot, which would make it a member of something else
  (panel.Gittan, with blanks and comments around the dot too, AfterDot). }
function StartsName(const ASource: string; AAt: integer; var APast: TPastBlanks): boolean;
begin
  Result := not IdentBeside(ASource, AAt, False) and not AfterDot(ASource, AAt, APast);
end;

{ Whether ASource has AWord (an identifier, or ends in one) where a name
  of its own starts, with no identifier character after it. }
function HasWord(const ASource, AWord: string; var APast: TPastBlanks): boolean;
var
  At, After: integer;
begin
  At := Pos(AWord, ASource);
  while At > 0 do
  begin
    After := At + Length(AWord);
    if StartsName(ASource, At, APast) and not IdentBeside(ASource, After, True) then
      Exit(True);
    At := PosEx(AWord, ASource, At + 1);
  end;
  Result := False;
end;

{ Whether ASource has AParts one after the other from At, with any
  whitespace and comments between them, and some where two identifiers meet; the
  last, when it ends in an identifier, with none following it. AAfter is
  the place after them, APast PastBlanks'. }
function MatchesAt(const ASource: string; At: integer; const AParts: array of string;
  var APast: TPastBlanks; out AAfter: integer): boolean;
var
  i, Start: integer;
  Part, Last: string;
begin
  Result := False;
  AAfter := At;
  for i := 0 to High(AParts) do
  begin
    Part := AParts[i];
    Start := At;
    if i > 0 then
      At := PastBlanks(ASource, At, APast);
    if (i > 0) and (At = Start) and IsIdentChar(AParts[i - 1][Length(AParts[i - 1])]) and
      IsIdentChar(Part[1]) then
      Exit;
    if Copy(ASource, At, Length(Part)) <> Part then
      Exit;
    Inc(At, Length(Part));
  end;
  AAfter := At;
  Last := AParts[High(AParts)];
  Result := not IsIdentChar(Last[Length(Last)]) or not IdentBeside(ASource, At, True);
end;

{ MatchesAt with no member of the last after it either, comments before
  the dot or not: typeof Gittan.fs, not typeof Gittan.fs.readText, which
  throws without Gittan.fs. APast is PastBlanks'. }
function MatchesWholeAt(const ASource: string; At: integer; const AParts: array of string;
  var APast: TPastBlanks): boolean;
var
  After: integer;
begin
  Result := MatchesAt(ASource, At, AParts, APast, After);
  if not Result then
    Exit;
  After := PastBlanks(ASource, After, APast);
  Result := (After > Length(ASource)) or not (ASource[After] in ['.', '[']);
end;

{ Whether ASource has AParts (see MatchesAt) where its first part, when it
  is a name, begins one of its own (StartsName). }
function HasSequence(const ASource: string; const AParts: array of string;
  var APast: TPastBlanks): boolean;
var
  At, After: integer;
begin
  At := Pos(AParts[0], ASource);
  while At > 0 do
  begin
    if (not IsIdentChar(AParts[0][1]) or StartsName(ASource, At, APast)) and
      MatchesAt(ASource, At, AParts, APast, After) then
      Exit(True);
    At := PosEx(AParts[0], ASource, At + 1);
  end;
  Result := False;
end;

{ HasSequence by MatchesWholeAt. }
function HasWhole(const ASource: string; const AParts: array of string;
  var APast: TPastBlanks): boolean;
var
  At: integer;
begin
  At := Pos(AParts[0], ASource);
  while At > 0 do
  begin
    if (not IsIdentChar(AParts[0][1]) or StartsName(ASource, At, APast)) and
      MatchesWholeAt(ASource, At, AParts, APast) then
      Exit(True);
    At := PosEx(AParts[0], ASource, At + 1);
  end;
  Result := False;
end;

{ Whether ASource asks Gittan.permissions.has for AGroup, or with ABare
  permissions.has, in any quotes and spacing. }
function HasPermissionGuard(const ASource, AGroup: string; ABare: boolean;
  var APast: TPastBlanks): boolean;
const
  Quotes = '"''`';
var
  i: integer;
  Arg: string;
begin
  for i := 1 to Length(Quotes) do
  begin
    Arg := Quotes[i] + AGroup + Quotes[i];
    if HasSequence(ASource, ['Gittan', '.', 'permissions', '.', 'has', '(', Arg, ')'],
      APast) or (ABare and HasSequence(ASource, ['permissions', '.', 'has', '(', Arg, ')'],
      APast)) then
      Exit(True);
  end;
  Result := False;
end;

{ Whether ASource has { permissions } = Gittan, with other names beside
  it or not: one it calls something else there, or { ui } alone, leaves
  permissions a name of its own. One pass, which keeps for each brace
  still open where its property began and whether it had permissions: a
  large script may have many braces before a "= Gittan". The braces and
  commas of a comment or a regular expression are none (NextOfCode);
  those of a string count. APast is PastBlanks'. }
function TakesPermissions(const ASource: string; var APast: TPastBlanks): boolean;
var
  Starts: array of integer;
  Has: array of boolean;
  Depth, At: integer;
  Scan: TCodeScan;

  { Whether the property from AStart up to AEnd is permissions, by that
    name and with a default or not. }
  function IsIt(AStart, AEnd: integer): boolean;

    { Past whitespace and comments. }
    procedure SkipBlank;
    begin
      if AStart < AEnd then
        AStart := Min(PastBlanks(ASource, AStart, APast), AEnd);
    end;

    { In quotes it is the property's name alone, with a ":" after it. }
    function Name(AProperty: boolean): boolean;
    const
      Wanted = 'permissions';
    var
      Quote: string;
    begin
      SkipBlank;
      Quote := '';
      if AProperty and (AStart < AEnd) and (ASource[AStart] in ['"', '''']) then
        Quote := ASource[AStart];
      Result := (AStart + Length(Wanted) + 2 * Length(Quote) <= AEnd) and
        (Copy(ASource, AStart, Length(Wanted) + 2 * Length(Quote)) = Quote + Wanted + Quote);
      if Result then
        Inc(AStart, Length(Wanted) + 2 * Length(Quote));
      SkipBlank;
      Result := Result and ((Quote = '') or (AStart < AEnd) and (ASource[AStart] = ':'));
    end;

  begin
    Result := Name(True);
    if Result and (AStart < AEnd) and (ASource[AStart] = ':') then
    begin
      Inc(AStart);
      Result := Name(False);
    end;
    Result := Result and ((AStart = AEnd) or (ASource[AStart] = '='));
  end;

begin
  Result := False;
  Starts := nil;
  Has := nil;
  Depth := 0;
  Scan := Default(TCodeScan);
  while NextOfCode(ASource, Scan, APast) do
  begin
    At := Scan.At;
    case ASource[At] of
      '{':
      begin
        if Depth = Length(Starts) then
        begin
          SetLength(Starts, Depth * 2 + 16);
          SetLength(Has, Length(Starts));
        end;
        Starts[Depth] := At + 1;
        Has[Depth] := False;
        Inc(Depth);
      end;
      ',', '}':
        if Depth > 0 then
        begin
          Has[Depth - 1] := Has[Depth - 1] or IsIt(Starts[Depth - 1], At);
          Starts[Depth - 1] := At + 1;
          if ASource[At] = '}' then
          begin
            Dec(Depth);
            if Has[Depth] and MatchesWholeAt(ASource, At, ['}', '=', 'Gittan'], APast) then
              Exit(True);
          end;
        end;
    end;
  end;
end;

{ The names ASource imports from "gittan" with import { a, b as c }, and
  into ALocals what it calls each, at the same index (a and c). One
  pass: what is read for one import is not read again for the next, as a
  large script made by a tool has many words with "import" in them, and
  the names go into lists that grow by half again, Count of them used:
  an import may have many names, and a script many imports. }
function GittanImports(const ASource: string; out ALocals: TStringArray): TStringArray;
var
  At, Count: integer;
  Found, Locals: TStringArray;

  procedure Push(const AName, ALocal: string);
  begin
    if Count = Length(Found) then
    begin
      SetLength(Found, Count + Count div 2 + 16);
      SetLength(Locals, Length(Found));
    end;
    Found[Count] := AName;
    Locals[Count] := ALocal;
    Inc(Count);
  end;

  function Cur: char;
  begin
    if At <= Length(ASource) then
      Result := ASource[At]
    else
      Result := #0;
  end;

  { Past whitespace and comments. }
  procedure SkipBlank;
  begin
    while At <= Length(ASource) do
      if BlankAt(ASource, At) > 0 then
        Inc(At, BlankAt(ASource, At))
      else if Copy(ASource, At, 2) = '/*' then
      begin
        At := PosEx('*/', ASource, At + 2);
        if At = 0 then
          At := Length(ASource) + 1
        else
          Inc(At, 2);
      end
      else if Copy(ASource, At, 2) = '//' then
        while (At <= Length(ASource)) and not EolAt(ASource, At) do
          Inc(At)
      else
        Break;
  end;

  { The identifier at At, '' for none: a letter beyond ASCII is of it,
    a blank beyond ASCII such as U+00A0 ends it. }
  function Word: string;
  var
    Start: integer;
  begin
    Start := At;
    while (At <= Length(ASource)) and (IsIdentChar(ASource[At]) or
      (ASource[At] > #127) and (BlankAt(ASource, At) = 0)) do
      Inc(At);
    Result := Copy(ASource, Start, At - Start);
  end;

  { The name in quotes at At, as import { "fs" as files } has it, '' for
    none or one that does not end on its line. }
  function QuotedName: string;
  var
    Close: integer;
  begin
    Result := '';
    if not (Cur in ['"', '''']) then
      Exit;
    Close := At + 1;
    while (Close <= Length(ASource)) and (ASource[Close] <> Cur) and
      not (ASource[Close] in [#10, #13]) do
      Inc(Close);
    if (Close > Length(ASource)) or (ASource[Close] <> Cur) then
      Exit;
    Result := Copy(ASource, At + 1, Close - At - 1);
    At := Close + 1;
  end;

  { Past the import whose "import" was read, its names pushed; False,
    with At where the reading stopped, when it is none with names from
    "gittan", and what it pushed taken back by the caller. }
  function ReadImport: boolean;
  var
    Name, Local, Part: string;
    Start: integer;
  begin
    Result := False;
    { A default import and "type" may come before the brace. }
    repeat
      SkipBlank;
      Start := At;
      Part := Word;
      if Part = 'import' then
      begin
        At := Start;
        Exit;
      end;
      if (Part = '') and (Cur in [',', '*']) then
        Inc(At)
      else if Part = '' then
        Break;
    until False;
    if Cur <> '{' then
      Exit;
    Inc(At);
    Name := '';
    Local := '';
    repeat
      SkipBlank;
      Start := At;
      Part := Word;
      if Part = 'import' then
      begin
        At := Start;
        Exit;
      end;
      if (Part = '') and (Name = '') then
        Part := QuotedName;
      { The first word is the name imported, "as" and its alias after it. }
      if (Part <> '') and (Name = '') then
        Name := Part;
      { The last is what it is called here. }
      if Part <> '' then
      begin
        Local := Part;
        Continue;
      end;
      if not (Cur in [',', '}']) then
        Exit;
      if Name <> '' then
      begin
        Push(Name, Local);
      end;
      Name := '';
      Local := '';
      Inc(At);
      if ASource[At - 1] = '}' then
        Break;
    until False;
    SkipBlank;
    Start := At;
    if Word <> 'from' then
    begin
      At := Start;
      Exit;
    end;
    SkipBlank;
    Part := Copy(ASource, At, 8);
    Result := (Part = '"gittan"') or (Part = '''gittan''');
  end;

var
  Own: boolean;
  Before: integer;
begin
  Found := nil;
  Locals := nil;
  Count := 0;
  At := Pos('import', ASource);
  while At > 0 do
  begin
    { A byte order mark or U+00A0 before it leaves it a word of its own. }
    Own := not IdentBeside(ASource, At, False) and ((At = 1) or (ASource[At - 1] <> '.'));
    Inc(At, Length('import'));
    Before := Count;
    if not (Own and not IdentBeside(ASource, At, True) and ReadImport) then
      Count := Before;
    At := PosEx('import', ASource, At);
  end;
  SetLength(Found, Count);
  SetLength(Locals, Count);
  Result := Found;
  ALocals := Locals;
end;

function ExtUnaskedUses(const ASource: string; const ARequested: TExtPermSet): string;
var
  NS: TExtNamespacePerm;
  Imports, Locals: TStringArray;
  i: integer;
  Name, Member: string;
  Used, Bare: boolean;
  Past: TPastBlanks;
begin
  Result := '';
  Past := Default(TPastBlanks);
  Imports := GittanImports(ASource, Locals);
  { permissions is Gittan's when it is imported or taken from Gittan by
    that name; a script may have a set of its own by it, also beside an
    import { permissions as p }. }
  Bare := HasWhole(ASource, ['permissions', '=', 'Gittan', '.', 'permissions'], Past) or
    TakesPermissions(ASource, Past);
  for i := 0 to High(Imports) do
    Bare := Bare or ((Imports[i] = 'permissions') and (Locals[i] = 'permissions'));
  for NS in ExtNamespacePerms do
  begin
    if NS.Perm in ARequested then
      Continue;
    if HasPermissionGuard(ASource, PermGroupName[NS.Perm], Bare, Past) then
      Continue;
    Member := 'Gittan.' + NS.Name;
    if HasWhole(ASource, ['typeof', 'Gittan', '.', NS.Name], Past) or
      HasWhole(ASource, ['typeof', '(', 'Gittan', '.', NS.Name, ')'], Past) or
      HasSequence(ASource, ['Gittan', '.', NS.Name, '?.'], Past) then
      Continue;
    { Gittan . fs is Gittan.fs too. }
    Used := HasWord(ASource, Member, Past) or
      HasSequence(ASource, ['Gittan', '.', NS.Name], Past);
    for Name in Imports do
      Used := Used or (Name = NS.Name);
    if not Used then
      Continue;
    if Result <> '' then
      Result := Result + LineEnding;
    Result := Result + Member + ' needs ' + PermGroupName[NS.Perm];
  end;
end;

function ExtForgeInScope(const AForges: TStringArray; const AForgeName: string): boolean;
var
  Name: string;
begin
  if Length(AForges) = 0 then
    Exit(True);
  for Name in AForges do
    if (AForgeName <> '') and (Name = LowerCase(AForgeName)) then
      Exit(True);
  Result := False;
end;

{ Strip leading "*" decoration from a manifest body line. }
function StripLineDecoration(const line: string): string;
var
  s: string;
begin
  s := Trim(line);
  if (Length(s) >= 1) and (s[1] = '*') then
    s := Trim(Copy(s, 2, MaxInt));
  Result := s;
end;

function ParseExtManifest(const Script: string): TExtManifest;
const
  STRICT_DQ = '"use strict"';
  STRICT_SQ = '''use strict''';
var
  s, body: string;
  startIdx, endIdx: integer;
  prologueLen: integer;
  lines, parts: TStringArray;
  i, j, nRepos, nForges, nPaths, pathsNamed: integer;
  trimmed, lc, value: string;
  haveName, named: boolean;
  g: TExtPermGroup;

  { AValue onto the first AN of AList, which grows by half again: a line
    may name very many, each copied once. }
  procedure Push(var AList: TStringArray; var AN: integer; const AValue: string);
  begin
    if AN = Length(AList) then
      SetLength(AList, AN + AN div 2 + 4);
    AList[AN] := AValue;
    Inc(AN);
  end;

  function DirectiveValue(const Directive: string; out AValue: string): boolean;
  var
    rest: string;
  begin
    Result := False;
    if Copy(lc, 1, Length(Directive)) <> Directive then Exit;
    rest := Copy(trimmed, Length(Directive) + 1, MaxInt);
    if (rest <> '') and not (rest[1] in [' ', #9]) then Exit;
    AValue := Trim(rest);
    Result := True;
  end;

  procedure AddError(const Msg: string);
  begin
    Result.IsValid := False;
    if Result.ErrorMessage <> '' then
      Result.ErrorMessage := Result.ErrorMessage + sLineBreak;
    Result.ErrorMessage := Result.ErrorMessage + Msg;
  end;

begin
  Result.DisplayName := '';
  Result.Author := '';
  Result.Version := '';
  Result.Description := '';
  Result.Homepage := '';
  Result.License := '';
  Result.Requested := [];
  Result.Repos := nil;
  Result.Forges := nil;
  Result.Paths := nil;
  Result.IsValid := True;
  Result.ErrorMessage := '';

  s := Script;
  if s = '' then Exit;
  if Copy(s, 1, 3) = #$EF#$BB#$BF then
    Delete(s, 1, 3); // Permit UTF-8 files saved with a BOM.

  // Permit a compiler-emitted strict-mode prologue before the manifest.
  // TypeScript (unconditionally since 6.0) and Babel prepend '"use strict";'
  // when emitting a plain script, which would otherwise push the manifest off
  // byte one and silently strip a compiled extension of its name and perms.
  prologueLen := 0;
  if Copy(s, 1, Length(STRICT_DQ)) = STRICT_DQ then
    prologueLen := Length(STRICT_DQ)
  else if Copy(s, 1, Length(STRICT_SQ)) = STRICT_SQ then
    prologueLen := Length(STRICT_SQ);
  if prologueLen > 0 then
  begin
    Delete(s, 1, prologueLen);
    if (s <> '') and (s[1] = ';') then
      Delete(s, 1, 1);
    // Consume exactly one line ending (CRLF, CR or LF): the prologue excuses
    // its own line only. A blank line after it is still rejected, as it
    // would be in a file without one.
    if Copy(s, 1, 2) = #13#10 then
      Delete(s, 1, 2)
    else if (s <> '') and (s[1] in [#13, #10]) then
      Delete(s, 1, 1);
  end;

  startIdx := Pos('/*', s);
  if startIdx <> 1 then Exit;
  endIdx := PosEx('*/', s, startIdx + 2);
  if endIdx = 0 then Exit;

  body := Copy(s, startIdx + 2, endIdx - startIdx - 2);
  lines := body.Split([#13, #10], TStringSplitOptions.None);
  { A pattern with the two characters that end the comment in it
    (~/a/*/b) ends the manifest there: @paths ~/a/ would be asked for,
    more than was written. With a blank before the end it is the end. }
  if (Length(lines) > 0) and (body <> '') and not (body[Length(body)] in [' ', #9]) then
  begin
    lc := LowerCase(StripLineDecoration(lines[High(lines)]));
    if (Pos('@paths', lc) = 1) or (Pos('@repos', lc) = 1) then
      AddError(Copy(lc, 1, 6) + ': a pattern cannot hold */, which ends the comment ' +
        '(put a blank before the */ that ends it)');
  end;
  haveName := False;
  nRepos := 0;
  nForges := 0;
  nPaths := 0;
  pathsNamed := 0;
  for i := 0 to High(lines) do
  begin
    trimmed := StripLineDecoration(lines[i]);
    if trimmed = '' then Continue;
    lc := LowerCase(trimmed);

    if DirectiveValue('@name', value) then
    begin
      Result.DisplayName := value;
      haveName := value <> '';
    end
    else if DirectiveValue('@copyright', value) then
      Result.Author := value
    else if DirectiveValue('@version', value) then
      Result.Version := value
    else if DirectiveValue('@description', value) then
      Result.Description := value
    else if DirectiveValue('@homepage', value) then
      Result.Homepage := value
    else if DirectiveValue('@license', value) then
      Result.License := value
    else if DirectiveValue('@perms', value) then
    begin
      parts := value.Split([',', ' ', #9], TStringSplitOptions.ExcludeEmpty);
      for j := 0 to High(parts) do
        if ParsePermName(parts[j], g) then
          Include(Result.Requested, g)
        else
          AddError('Unknown permission: ' + parts[j]);
    end
    else if DirectiveValue('@repos', value) then
    begin
      { An empty Repos means every repository, so a line of commas and
        blanks is refused as an empty one is. }
      named := False;
      parts := value.Split([','], TStringSplitOptions.ExcludeEmpty);
      for j := 0 to High(parts) do
        if Trim(parts[j]) <> '' then
        begin
          Push(Result.Repos, nRepos, Trim(parts[j]));
          named := True;
        end;
      if not named then
        AddError('@repos names no repository');
    end
    else if DirectiveValue('@forges', value) then
    begin
      { Names alone, which the loader checks against the forges
        registered; an empty line is refused as an empty @repos is. }
      parts := value.Split([',', ' ', #9], TStringSplitOptions.ExcludeEmpty);
      for j := 0 to High(parts) do
        Push(Result.Forges, nForges, LowerCase(parts[j]));
      if Length(parts) = 0 then
        AddError('@forges names no forge');
    end
    else if DirectiveValue('@paths', value) then
    begin
      { Each one absolute or under ~: there is no folder a relative one
        could count from. }
      named := False;
      parts := value.Split([','], TStringSplitOptions.ExcludeEmpty);
      { Those past ExtMaxPaths are counted, not kept or looked at: the
        manifest is refused for them once, below. }
      for j := 0 to High(parts) do
        if Trim(parts[j]) <> '' then
        begin
          named := True;
          Inc(pathsNamed);
          if pathsNamed > ExtMaxPaths then
            Continue;
          if ExtIsPathPattern(Trim(parts[j])) then
            Push(Result.Paths, nPaths, Trim(parts[j]))
          else
            AddError('@paths: ' + Trim(parts[j]) + ' is not absolute ' + ExtFsAbsoluteHint);
        end;
      if not named then
        AddError('@paths names no path');
    end
    else if (Pos('(c)', lc) = 1) or (Pos('copyright', lc) = 1) then
    begin
      if Result.Author = '' then Result.Author := trimmed;
    end
    else if trimmed[1] = '@' then
      AddError('Unknown manifest directive: ' + trimmed)
    else if not haveName then
    begin
      Result.DisplayName := trimmed;
      haveName := True;
    end;
  end;
  SetLength(Result.Repos, nRepos);
  SetLength(Result.Forges, nForges);
  SetLength(Result.Paths, nPaths);
  if pathsNamed > ExtMaxPaths then
    AddError(Format('@paths names %d paths, more than the %d a prompt can show: ' +
      'name a folder they share', [pathsNamed, ExtMaxPaths]));
  { fs without @paths would be every file, which an extension has to
    say (@paths / for them, ~ for the home folder); @paths without fs is
    a mistake as well. }
  if (epFs in Result.Requested) and (Length(Result.Paths) = 0) then
    AddError('fs needs @paths: the files and folders it may use');
  if (Length(Result.Paths) > 0) and not (epFs in Result.Requested) then
    AddError('@paths needs fs in @perms');
end;

end.
