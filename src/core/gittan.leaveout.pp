unit gittan.leaveout;

{** Leaving changes out of a commit: a file whose changes are not all
  to be committed is committed as the work tree has it with the changes
  left out put back as HEAD has them. A change left out is a pair of a
  block, as a keep is (gittan.keep): the k-th deleted line with the k-th
  added line, a deleted line past the added ones, or an added line past
  the deleted ones; it is kept by its content and found again in a fresh
  diff by it (MatchKeeps), so it survives the diff being taken again and
  goes by itself when its lines are gone. LeaveOutText writes the file
  by its lines, as DiscardBlock does, not from the diff's text, since
  the diff may have been taken with whitespace ignored: the added lines
  are checked against the file first, so a file that changed since the
  diff was taken is not committed with the wrong lines, and its line
  ends (LF or CRLF) and whether it ends with a newline are kept: a line
  put back ends as HEAD's did (CrMark) when HEAD's side of the diff has
  a CR anywhere, else as the file's first line does, since a file
  that git turns from CRLF to LF (core.autocrlf) has none there; but
  with LF when an added line has a CR, as git then sees the file's
  CRs and HEAD's lines had none. No LCL;
  tested in tests/testleaveout.pp. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, gittan.keep;

{** The text to commit for a file: AText, the file as it is, with the
  pairs of ALeftOut found in ALines (its diff against HEAD, the whole
  file as context, ' ', '-' and '+' markers in column 1) as HEAD has
  them: a left out pair's deleted line is put back and its added line
  taken out. AFound is how many of ALeftOut the diff holds. False with
  rsDiscardStale in AError when the file's lines are not the diff's.
  With AOthers it is the other pairs that go back to HEAD's, and those
  of ALeftOut that stay: the file as it is left once the rest of its
  changes are taken out of it (TGittanRepo.MoveToBranch). }
function LeaveOutText(const AText: RawByteString; ALines: TStrings;
  const ALeftOut: array of TGittanKeep; out AResult: RawByteString;
  out AFound: integer; out AError: string; AOthers: boolean = False): boolean;

{** Whether ALeftOut leaves out every pair of ALines, so nothing of the
  file would be committed. False for a diff without changes. }
function AllLeftOut(ALines: TStrings; const ALeftOut: array of TGittanKeep): boolean;

implementation

uses
  gittan.discard, gittan.textfile;

function LeaveOutText(const AText: RawByteString; ALines: TStrings;
  const ALeftOut: array of TGittanKeep; out AResult: RawByteString;
  out AFound: integer; out AError: string; AOthers: boolean = False): boolean;
var
  FileLines: TStringList;
  Out: TStringBuilder;
  Match: TIntegerDynArray;
  Pairs: TGittanKeepArray;
  Found: array of boolean;
  Cr, FileCr: string;
  i, k, Old, Next, Left, Emitted, NewLine, Seen: integer;
  FinalNewline, EndNewline, BareCr, OwnCr: boolean;

  { ALine goes into the result; ABare when no newline may follow it,
    as the last line of a side git marks so. }
  procedure Emit(const ALine: string; ABare: boolean);
  begin
    if Emitted > 0 then
    begin
      { A line put back with no newline of its own is not the last after
        all: it ends as the file's lines do (FileCr, the work tree's,
        also when an added line's CR keeps it from lines put back). }
      if BareCr then
        Out.Append(FileCr);
      Out.Append(#10);
    end;
    BareCr := False;
    Out.Append(ALine);
    Inc(Emitted);
    EndNewline := not ABare;
  end;

  { The file's line Next goes into the result: the file's own last
    newline, or not, when it is the last. }
  procedure EmitFileLine;
  begin
    Emit(FileLines[Next], (Next = FileLines.Count - 1) and not FinalNewline);
    BareCr := not EndNewline;
  end;

  { The file's next line, which must be the added line ANew; it is put
    in the result when AUse is set. False when it is not there. }
  function Take(const ANew: string; AUse: boolean): boolean;
  begin
    Result := (Next < FileLines.Count) and (BareLine(FileLines[Next]) = ANew);
    if not Result then
      Exit;
    if AUse then
      EmitFileLine;
    Inc(Next);
  end;

begin
  Result := False;
  AResult := '';
  AFound := 0;
  AError := rsDiscardStale;
  Match := MatchKeeps(ALines, ALeftOut);
  Found := nil;
  SetLength(Found, Length(ALeftOut));
  for i := 0 to High(Match) do
    if (Match[i] >= 0) and not Found[Match[i]] then
    begin
      Found[Match[i]] := True;
      Inc(AFound);
    end;
  FileLines := TStringList.Create;
  Out := TStringBuilder.Create;
  try
    { The lines as they are, each with the CR it may end with, split at
      LF; a line put back gets the CR its line in HEAD had when HEAD's
      side has CRs (OwnCr: a CRLF line in an LF file stays one), else
      when the file's first line has one. }
    FinalNewline := (AText = '') or (AText[Length(AText)] = #10);
    SplitLf(AText, FileLines);
    Cr := '';
    if (FileLines.Count > 0) and (FileLines[0] <> BareLine(FileLines[0])) then
      Cr := #13;
    FileCr := Cr;
    { A CR on an added line: git sees the file's CRs (no autocrlf turns
      them to LF), so HEAD's side without one has LF lines, and a line
      put back is not given the file's CR. }
    OwnCr := False;
    for i := 0 to ALines.Count - 1 do
      if HasCr(ALines, i) then
        if ALines[i][1] <> '+' then
        begin
          OwnCr := True;
          Break;
        end
        else
          Cr := '';
    Next := 0;
    Emitted := 0;
    BareCr := False;
    NewLine := 1;
    Seen := 0;
    EndNewline := True;
    i := 0;
    while i < ALines.Count do
    begin
      if ALines[i][1] = ' ' then
      begin
        { A context line is not checked: with whitespace ignored, git
          may show it as HEAD has it. }
        if Next >= FileLines.Count then
          Exit;
        EmitFileLine;
        Inc(Next);
        Inc(i);
        Continue;
      end;
      { The new line counted on from the last block: BlockPairs counts
        from the top, which made this quadratic. }
      NewLine := NextNewLine(ALines, Seen, NewLine, i);
      Seen := i;
      Pairs := BlockPairsAt(ALines, i, NewLine);
      Old := 0;
      while (i + Old < ALines.Count) and (ALines[i + Old][1] = '-') do
        Inc(Old);
      for k := 0 to High(Pairs) do
      begin
        if Pairs[k].HasOld then
          Left := Match[i + k]
        else
          Left := Match[i + Old + k];
        if (Left >= 0) <> AOthers then
        begin
          { A bare last line gets no CR either while it ends the file. }
          if Pairs[k].HasOld then
            if HasNoNewline(ALines, i + k) then
            begin
              { With the CR it ended in, "old\r" at the end, which
                makes a CRLF of it when a line still follows. }
              if HasCr(ALines, i + k) then
                Emit(Pairs[k].Old + #13, True)
              else
              begin
                Emit(Pairs[k].Old, True);
                BareCr := True;
              end;
            end
            else if not OwnCr then
              Emit(Pairs[k].Old + Cr, False)
            else if HasCr(ALines, i + k) then
              Emit(Pairs[k].Old + #13, False)
            else
              Emit(Pairs[k].Old, False);
          if Pairs[k].HasNew and not Take(Pairs[k].New, False) then
            Exit;
        end
        else if Pairs[k].HasNew and not Take(Pairs[k].New, True) then
          Exit;
      end;
      while (i < ALines.Count) and (ALines[i][1] <> ' ') do
        Inc(i);
    end;
    if Next <> FileLines.Count then
      Exit;
    { The end as the last line put in it has it: an old line put back
      as the old side ended, a line of the file as the file does. }
    if (Emitted > 0) and EndNewline then
      Out.Append(#10);
    AResult := Out.ToString;
    AError := '';
    Result := True;
  finally
    Out.Free;
    FileLines.Free;
  end;
end;

function AllLeftOut(ALines: TStrings; const ALeftOut: array of TGittanKeep): boolean;
var
  Match: TIntegerDynArray;
  i: integer;
begin
  Match := MatchKeeps(ALines, ALeftOut);
  Result := False;
  for i := 0 to ALines.Count - 1 do
    if ALines[i][1] <> ' ' then
    begin
      if Match[i] < 0 then
        Exit(False);
      Result := True;
    end;
end;

end.
