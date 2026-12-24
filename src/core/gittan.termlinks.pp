unit gittan.termlinks;

{** What a line of a terminal holds that a click could open: an address
  (http, https, file), a commit's id and the name of a file, with the
  line and the column a compiler, grep or a stack trace wrote after it.

  FindTermLinks only reads the text: whether a name is a file and an id
  a commit is for the caller to check, against the folder the shell is
  in. A file's name is a run of the characters names are made of (no
  spaces: a name with one is not found), followed by its place as
  `name:12`, `name:12:5`, `name(12)`, `name(12,5)` or `name", line 12`.
  A run of 7 to 64 hex digits with a digit among them is taken for a
  commit's id, and both ends of `a1b2c3d..e4f5a6b` are; a lone one may
  be a file's name too (Fallback), which the caller asks when it names
  no commit. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  {** tlNone is no link: the Fallback of a link that has none. }
  TGittanTermLinkKind = (tlNone, tlUrl, tlFile, tlCommit);

  TGittanTermLink = record
    {** The first byte of the link in the text, from 1, and its bytes. }
    Start, Len: integer;
    Kind: TGittanTermLinkKind;
    {** What the text is taken for when it is not a Kind: tlFile for a
      commit's id standing alone (a name of hex digits), tlNone
      otherwise. }
    Fallback: TGittanTermLinkKind;
    {** The address, the file's name as written, or the id. }
    Target: string;
    {** The line and the column after a file's name, 0 for none. }
    Line, Col: integer;
  end;

  TGittanTermLinks = array of TGittanTermLink;

  TGittanTermLinkEvent = procedure(Sender: TObject; const ALink: TGittanTermLink) of object;
  {** Whether ALink is something to open: a file that is there, a
    commit of the repository. }
  TGittanTermLinkCheck = function(Sender: TObject; const ALink: TGittanTermLink): boolean of object;

{** The links of AText, in the order they stand. }
function FindTermLinks(const AText: string): TGittanTermLinks;

{** The link of AText that holds byte APos (from 1). }
function TermLinkAt(const AText: string; APos: integer; out ALink: TGittanTermLink): boolean;

implementation

const
  Digits = ['0'..'9'];
  HexDigits = ['0'..'9', 'a'..'f', 'A'..'F'];
  { What a file's name is made of; a colon only after a drive's letter. }
  NameChars = ['A'..'Z', 'a'..'z', '0'..'9', '_', '-', '.', '/', '\', '~', '+', '@',
    '%', '#', #128..#255];
  UrlEnds = [#0..' ', '<', '>', '"', '''', '`', #127];
  MinCommit = 7;
  { A whole id of a SHA-256 repository. }
  MaxCommit = 64;

function IsHex(const S: string): boolean;
var
  i: integer;
begin
  Result := S <> '';
  for i := 1 to Length(S) do
    if not (S[i] in HexDigits) then
      Exit(False);
end;

function IsCommitId(const S: string): boolean;
var
  i: integer;
  HasDigit: boolean;
begin
  if (Length(S) < MinCommit) or (Length(S) > MaxCommit) or not IsHex(S) then
    Exit(False);
  { A word of the letters a to f alone (`defaced`) is no id. }
  HasDigit := False;
  for i := 1 to Length(S) do
    if S[i] in Digits then
      HasDigit := True;
  Result := HasDigit;
end;

{ Reads a number at APos and moves past it. A run of more than 9
  digits is no line or column (its start would be another number): false,
  APos left where it was. }
function ReadNumber(const AText: string; var APos: integer; out ANumber: integer): boolean;
var
  Start: integer;
begin
  Start := APos;
  while (APos <= Length(AText)) and (AText[APos] in Digits) do
    Inc(APos);
  Result := (APos > Start) and (APos - Start <= 9);
  if Result then
    ANumber := StrToIntDef(Copy(AText, Start, APos - Start), 0)
  else
  begin
    APos := Start;
    ANumber := 0;
  end;
end;

function StartsAt(const AText, AWhat: string; APos: integer): boolean;
begin
  Result := (APos + Length(AWhat) - 1 <= Length(AText)) and
    (CompareByte(AText[APos], AWhat[1], Length(AWhat)) = 0);
end;

{ AWhat at APos, its letters in either case. }
function StartsAtText(const AText, AWhat: string; APos: integer): boolean;
begin
  Result := SameText(Copy(AText, APos, Length(AWhat)), AWhat);
end;

function FindTermLinks(const AText: string): TGittanTermLinks;
var
  Count: integer;

  procedure Add(AStart, ALen: integer; AKind: TGittanTermLinkKind; const ATarget: string;
    ALine, ACol: integer; AFallback: TGittanTermLinkKind = tlNone);
  begin
    if Count = Length(Result) then
      SetLength(Result, Count * 2 + 4);
    Result[Count].Start := AStart;
    Result[Count].Len := ALen;
    Result[Count].Kind := AKind;
    Result[Count].Target := ATarget;
    Result[Count].Line := ALine;
    Result[Count].Col := ACol;
    Result[Count].Fallback := AFallback;
    Inc(Count);
  end;

  { The address that starts at APos; the position after it. }
  function Url(APos: integer): integer;
  var
    Stop, Parens, Squares, TailParens, TailSquares: integer;
    Angled: boolean;
  begin
    { In one pass, counted once: counted again for every bracket taken
      off its end, a row of thousands of them was millions of bytes read
      as the mouse moved. Per kind of bracket how many are open, and how
      many of the closing ones at the end (with the punctuation among
      them) close none opened in the address; any other character starts
      that end anew, so the ")" of "a)b(c)" closes the "(" after it. }
    Stop := APos;
    Parens := 0;
    Squares := 0;
    TailParens := 0;
    TailSquares := 0;
    while (Stop <= Length(AText)) and not (AText[Stop] in UrlEnds) do
    begin
      case AText[Stop] of
        ')':
          if Parens > 0 then
            Dec(Parens)
          else
            Inc(TailParens);
        ']':
          if Squares > 0 then
            Dec(Squares)
          else
            Inc(TailSquares);
        '.', ',', ';', ':', '!', '?': ;
        else
        begin
          case AText[Stop] of
            '(': Inc(Parens);
            '[': Inc(Squares);
          end;
          TailParens := 0;
          TailSquares := 0;
        end;
      end;
      Inc(Stop);
    end;
    { The sentence's own punctuation after it, and a bracket that
      closes one opened before the address: one of its own kind, so the
      "]" of "[https://host/a(b]" is not taken for the "(" 's. Between
      "<" and ">" the whole of it is the address's. }
    Angled := (APos > 1) and (AText[APos - 1] = '<') and (Stop <= Length(AText)) and
      (AText[Stop] = '>');
    while (Stop > APos) and not Angled do
      case AText[Stop - 1] of
        '.', ',', ';', ':', '!', '?':
          Dec(Stop);
        ')':
          begin
            if TailParens <= 0 then
              Break;
            Dec(TailParens);
            Dec(Stop);
          end;
        ']':
          begin
            if TailSquares <= 0 then
              Break;
            Dec(TailSquares);
            Dec(Stop);
          end;
        else
          Break;
      end;
    Add(APos, Stop - APos, tlUrl, Copy(AText, APos, Stop - APos), 0, 0);
    Result := Stop;
  end;

  { The name from AStart to before AStop, with what follows it. }
  procedure Name(AStart, AStop: integer);
  var
    S, Left: string;
    P, Line, Col, Dots, Stop: integer;
  begin
    Stop := AStop;
    { A sentence's full stop is not the name's. }
    while (Stop > AStart) and (AText[Stop - 1] = '.') and
      ((Stop > Length(AText)) or not (AText[Stop] in [':', '('])) do
      Dec(Stop);
    S := Copy(AText, AStart, Stop - AStart);
    if S = '' then
      Exit;
    Line := 0;
    Col := 0;
    P := Stop;
    if (P <= Length(AText)) and (AText[P] = ':') then
    begin
      Inc(P);
      if ReadNumber(AText, P, Line) then
      begin
        if (P < Length(AText)) and (AText[P] = ':') and (AText[P + 1] in Digits) then
        begin
          Inc(P);
          { The colon is not the link's without a column. }
          if not ReadNumber(AText, P, Col) then
            Dec(P);
        end;
      end
      else
        P := Stop;
    end
    else if (P <= Length(AText)) and (AText[P] = '(') then
    begin
      Inc(P);
      if ReadNumber(AText, P, Line) then
      begin
        if (P < Length(AText)) and (AText[P] = ',') and (AText[P + 1] in Digits) then
        begin
          Inc(P);
          ReadNumber(AText, P, Col);
        end;
        if (P <= Length(AText)) and (AText[P] = ')') then
          Inc(P)
        else
        begin
          Line := 0;
          Col := 0;
          P := Stop;
        end;
      end
      else
        P := Stop;
    end
    else if StartsAt(AText, '", line ', P) then
    begin
      { Python's `File "name", line 12`: the name alone is the link.
        A name with a space is none, and its last word is not it. }
      if (AStart = 1) or (AText[AStart - 1] <> '"') then
        Exit;
      P := P + 8;
      ReadNumber(AText, P, Line);
      P := Stop;
    end;
    if Line = 0 then
    begin
      if IsCommitId(S) then
      begin
        { The whole name: it may be a file's that names no commit. }
        Add(AStart, Length(S), tlCommit, S, 0, 0, tlFile);
        Exit;
      end;
      { A range, a1b2c3d..e4f5a6b or with three dots. }
      Dots := Pos('..', S);
      if Dots > 0 then
      begin
        Left := Copy(S, 1, Dots - 1);
        P := Dots + 2;
        if (P <= Length(S)) and (S[P] = '.') then
          Inc(P);
        if IsCommitId(Left) and IsCommitId(Copy(S, P, MaxInt)) then
        begin
          Add(AStart, Length(Left), tlCommit, Left, 0, 0);
          Add(AStart + P - 1, Length(S) - P + 1, tlCommit, Copy(S, P, MaxInt), 0, 0);
          Exit;
        end;
      end;
      P := Stop;
    end;
    Add(AStart, P - AStart, tlFile, S, Line, Col);
  end;

  { The end of a name that starts at AStart: the first character that
    is not a name's, a drive's colon after the first letter allowed. }
  function NameEnd(AStart: integer): integer;
  begin
    Result := AStart;
    while Result <= Length(AText) do
      if AText[Result] in NameChars then
        Inc(Result)
      { C:\ and C:/ of a path on Windows. }
      else if (AText[Result] = ':') and (Result = AStart + 1) and
        (AText[AStart] in ['A'..'Z', 'a'..'z']) and (Result < Length(AText)) and
        (AText[Result + 1] in ['\', '/']) then
        Inc(Result)
      else
        Break;
  end;

var
  i, Start, Quote, Next: integer;
begin
  Result := nil;
  Count := 0;
  i := 1;
  while i <= Length(AText) do
  begin
    { Python's `File "name", line 12`, taken from its opening quote: the
      name is the link when it is all a name's characters, and nothing
      in the quotes is one when it is not (a space or a bracket in it),
      so neither a word of it nor what follows a bracket is taken for
      another file. The name ends at the quote before `, line `, not at
      the first quote: a name with a quote in it (`File "a"b.py", line
      12`) is none, and the part after its quote is no other file. }
    if (AText[i] = '"') and (i > 5) and StartsAt(AText, 'File "', i - 5) then
    begin
      Quote := Pos('", line ', AText, i + 1);
      { Not past the next such field: this quote opened none. }
      Next := Pos('File "', AText, i + 1);
      if (Next > 0) and (Next < Quote) then
        Quote := 0;
      if Quote > 0 then
      begin
        if (Quote > i + 1) and (NameEnd(i + 1) = Quote) then
          Name(i + 1, Quote);
        i := Quote + 1;
        Continue;
      end;
    end;
    if not (AText[i] in NameChars) then
    begin
      Inc(i);
      Continue;
    end;
    { An address's scheme in either case, as a browser takes it. }
    if StartsAtText(AText, 'http://', i) or StartsAtText(AText, 'https://', i) or
      StartsAtText(AText, 'file://', i) then
    begin
      i := Url(i);
      Continue;
    end;
    Start := i;
    i := NameEnd(Start);
    Name(Start, i);
    { Past the place written after the name, so `name:12:5` does not
      give the name `12` too. }
    if (Count > 0) and (Result[Count - 1].Start + Result[Count - 1].Len > i) then
      i := Result[Count - 1].Start + Result[Count - 1].Len;
  end;
  SetLength(Result, Count);
end;

function TermLinkAt(const AText: string; APos: integer; out ALink: TGittanTermLink): boolean;
var
  Links: TGittanTermLinks;
  i: integer;
begin
  Links := FindTermLinks(AText);
  for i := 0 to High(Links) do
    if (APos >= Links[i].Start) and (APos < Links[i].Start + Links[i].Len) then
    begin
      ALink := Links[i];
      Exit(True);
    end;
  ALink := Default(TGittanTermLink);
  Result := False;
end;

end.
