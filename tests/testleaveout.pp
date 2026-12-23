unit testleaveout;

{** Tests of gittan.leaveout: the text committed for a file with some of
  its changes left out. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.keep, gittan.leaveout;

type
  TLeaveOutTest = class(TTestCase)
  private
    FLines: TStringList;
    procedure Lines(const ADiff: array of string);
    function Pair(const AOld, ANew: string; ALine: integer): TGittanKeep;
    function Text(const AFile: string; const ALeftOut: array of TGittanKeep): string;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestNothingLeftOut;
    procedure TestPairLeftOut;
    procedure TestOneBlockOfTwo;
    procedure TestPairInsideBlock;
    procedure TestDeletedAndAddedOnly;
    procedure TestLineEnds;
    procedure TestFinalNewline;
    procedure TestNotFound;
    procedure TestStale;
    procedure TestAllLeftOut;
  end;

implementation

uses
  gittan.discard, gittan.textfile;

procedure TLeaveOutTest.SetUp;
begin
  FLines := TStringList.Create;
end;

procedure TLeaveOutTest.TearDown;
begin
  FLines.Free;
end;

procedure TLeaveOutTest.Lines(const ADiff: array of string);
var
  s: string;
begin
  FLines.Clear;
  { "\" marks the line before as the last of its side without a newline. }
  for s in ADiff do
    if s = '\' then
      FLines.Objects[FLines.Count - 1] := NoNewlineMark
    else
      FLines.Add(s);
end;

{ A pair from its texts, '' for a side that is not there. }
function TLeaveOutTest.Pair(const AOld, ANew: string; ALine: integer): TGittanKeep;
begin
  Result.HasOld := AOld <> '';
  Result.HasNew := ANew <> '';
  Result.Old := AOld;
  Result.New := ANew;
  Result.Line := ALine;
end;

{ The text to commit for AFile with FLines as its diff; the error when
  there is none. }
function TLeaveOutTest.Text(const AFile: string; const ALeftOut: array of TGittanKeep): string;
var
  Found: integer;
  Err: string;
  Res: RawByteString;
begin
  if LeaveOutText(AFile, FLines, ALeftOut, Res, Found, Err) then
    Result := Res
  else
    Result := 'error: ' + Err;
end;

procedure TLeaveOutTest.TestNothingLeftOut;
begin
  Lines([' a', '-b', '+B', ' c']);
  AssertEquals('a'#10'B'#10'c'#10, Text('a'#10'B'#10'c'#10, []));
end;

procedure TLeaveOutTest.TestPairLeftOut;
var
  Found: integer;
  Err: string;
  Res: RawByteString;
begin
  Lines([' a', '-b', '+B', ' c']);
  AssertTrue(LeaveOutText('a'#10'B'#10'c'#10, FLines, [Pair('b', 'B', 2)], Res, Found, Err));
  AssertEquals('a'#10'b'#10'c'#10, Res);
  AssertEquals(1, Found);
  { The other way round: the pairs not left out go back. }
  Lines([' a', '-b', '+B', ' c', '-d', '+D']);
  AssertTrue(LeaveOutText('a'#10'B'#10'c'#10'D'#10, FLines, [Pair('b', 'B', 2)], Res, Found,
    Err, True));
  AssertEquals('a'#10'B'#10'c'#10'd'#10, Res);
  AssertEquals(1, Found);
end;

{ The block left out goes back, the other goes in. }
procedure TLeaveOutTest.TestOneBlockOfTwo;
begin
  Lines(['-a', '+A', ' b', '-c', '+C']);
  AssertEquals('A'#10'b'#10'c'#10, Text('A'#10'b'#10'C'#10, [Pair('c', 'C', 3)]));
  AssertEquals('a'#10'b'#10'C'#10, Text('A'#10'b'#10'C'#10, [Pair('a', 'A', 1)]));
end;

{ Two deleted and three added lines: the second pair left out puts its
  deleted line where its added one was, between the others. }
procedure TLeaveOutTest.TestPairInsideBlock;
begin
  Lines(['-a', '-b', '+A', '+B', '+C', ' d']);
  AssertEquals('A'#10'b'#10'C'#10'd'#10, Text('A'#10'B'#10'C'#10'd'#10, [Pair('b', 'B', 2)]));
  AssertEquals('a'#10'b'#10'd'#10, Text('A'#10'B'#10'C'#10'd'#10,
    [Pair('a', 'A', 1), Pair('b', 'B', 2), Pair('', 'C', 3)]));
end;

{ A deleted line left out comes back; an added line left out goes. }
procedure TLeaveOutTest.TestDeletedAndAddedOnly;
begin
  Lines([' a', '-x', ' c', '+n']);
  AssertEquals('a'#10'x'#10'c'#10'n'#10, Text('a'#10'c'#10'n'#10, [Pair('x', '', 2)]));
  AssertEquals('a'#10'c'#10, Text('a'#10'c'#10'n'#10, [Pair('', 'n', 3)]));
end;

{ CRLF is kept, and given to a line put back; a file without a final
  newline gets none. }
procedure TLeaveOutTest.TestLineEnds;
begin
  Lines([' a', '-b', '+B', ' c']);
  AssertEquals('a'#13#10'b'#13#10'c'#13#10,
    Text('a'#13#10'B'#13#10'c'#13#10, [Pair('b', 'B', 2)]));
  AssertEquals('a'#10'b'#10'c', Text('a'#10'B'#10'c', [Pair('b', 'B', 2)]));
  { An LF file whose first line was made CRLF: git shows that CR on the
    added line, so HEAD's lines had LF and a line put back keeps it. }
  Lines(['-top', '+top', ' sep', '-old', '+new']);
  FLines.Objects[1] := CrMark;
  AssertEquals('top'#13#10'sep'#10'old'#10,
    Text('top'#13#10'sep'#10'new'#10, [Pair('old', 'new', 3)]));
end;

{ A change left out that the diff does not hold any more is not found,
  and the file goes in as it is. }
{ The end of the text as the last line in it has it: an old line put
  back ends as the old side did, a line of the file as the file does. }
procedure TLeaveOutTest.TestFinalNewline;
begin
  { c added without a newline after b, which had one: left out, b ends
    the text with its newline. }
  Lines([' a', ' b', '+c', '\']);
  AssertEquals('a'#10'b'#10, Text('a'#10'b'#10'c', [Pair('', 'c', 3)]));
  { The old last line had none: put back, it has none. }
  Lines([' a', '-c', '\', '+b']);
  AssertEquals('a'#10'c', Text('a'#10'b'#10, [Pair('c', 'b', 2)]));
  { Only the newline changed, and the change is left out. }
  Lines([' a', '-b', '\', '+b']);
  AssertEquals('a'#10'b', Text('a'#10'b'#10, [Pair('b', 'b', 2)]));
  { Nothing left out: the file as it is. }
  AssertEquals('a'#10'b'#10, Text('a'#10'b'#10, []));
  Lines([' a', '-b', '+b', '\']);
  AssertEquals('a'#10'b', Text('a'#10'b', []));
  { CRLF lines, the old last one bare: put back without a CR either. }
  Lines(['-a', '-b', '\', '+A', '+B']);
  AssertEquals('A'#13#10'b', Text('A'#13#10'B'#13#10, [Pair('b', 'B', 2)]));
  { Followed by a line that stays, it ends as the file's lines do. }
  Lines(['-end', '\', '+end', '+more']);
  AssertEquals('end'#13#10'more'#13#10, Text('end'#13#10'more'#13#10, [Pair('end', 'end', 1)]));
  { With the CRs git shows on the added lines when nothing turns them
    to LF: still joined with the work tree's CRLF. }
  FLines.Objects[1] := CrMark;
  FLines.Objects[2] := CrMark;
  AssertEquals('end'#13#10'more'#13#10, Text('end'#13#10'more'#13#10, [Pair('end', 'end', 1)]));
end;

procedure TLeaveOutTest.TestNotFound;
var
  Found: integer;
  Err: string;
  Res: RawByteString;
begin
  Lines([' a', '-b', '+B', ' c']);
  AssertTrue(LeaveOutText('a'#10'B'#10'c'#10, FLines, [Pair('b', 'X', 2)], Res, Found, Err));
  AssertEquals('a'#10'B'#10'c'#10, Res);
  AssertEquals(0, Found);
end;

{ The file's added lines must be the diff's. }
procedure TLeaveOutTest.TestStale;
begin
  Lines([' a', '-b', '+B', ' c']);
  AssertEquals('error: ' + rsDiscardStale, Text('a'#10'Q'#10'c'#10, [Pair('b', 'B', 2)]));
  AssertEquals('error: ' + rsDiscardStale, Text('a'#10'B'#10'c'#10'd'#10, []));
end;

procedure TLeaveOutTest.TestAllLeftOut;
begin
  Lines([' a', '-b', '+B', ' c', '+d']);
  AssertFalse(AllLeftOut(FLines, [Pair('b', 'B', 2)]));
  AssertTrue(AllLeftOut(FLines, [Pair('', 'd', 4), Pair('b', 'B', 2)]));
  Lines([' a', ' b']);
  AssertFalse('nothing changed', AllLeftOut(FLines, []));
end;

initialization
  RegisterTest(TLeaveOutTest);
end.
