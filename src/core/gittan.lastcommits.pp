unit gittan.lastcommits;

{** The last commit that changed each entry of a folder in a commit's
  tree, for the rows of the Files page: git log with the names of the
  files each commit changed, newest first, where the first commit that
  names an entry, or a file inside it, is the entry's last.

  Git has no command for it, and an entry not changed for years needs
  the history read that far back, so it is read a batch at a time
  (TGittanLastCommitsJob, a thread that ends git when it is given up):
  the page shows what a batch found while the next, larger one runs,
  and what LastCommitBatches batches did not find stays without. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, gittan.git, gittan.job;

type
  {** The last commit that changed an entry: its id, its subject and its
    commit time in Unix seconds. Hash is '' while it is not known. }
  TGittanLastCommit = record
    Hash, Subject: string;
    Time: int64;
  end;
  TGittanLastCommits = array of TGittanLastCommit;

const
  {** The commits each batch reads, and how many batches there are. }
  LastCommitBatches: array[0..3] of integer = (500, 2000, 8000, 32000);

type
  {** Runs ReadLastCommits for batch ABatch on a thread and raises OnDone
    in the main thread with Found, an item for each of Names. The
    commits of the batches before are skipped. More is whether the
    history goes on after the batch and another one is left to run.
    Stop ends git. }
  TGittanLastCommitsJob = class(TGittanJob)
  private
    FRoot, FCommit, FFolder: string;
    FNames: TStringArray;
    FBatch: integer;
    FFound: TGittanLastCommits;
    FMore: boolean;
    function Cancelled: boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(const ARoot, ACommit, AFolder: string;
      const ANames: TStringArray; ABatch: integer);
    property Root: string read FRoot;
    property Commit: string read FCommit;
    property Folder: string read FFolder;
    property Names: TStringArray read FNames;
    property Batch: integer read FBatch;
    property Found: TGittanLastCommits read FFound;
    property More: boolean read FMore;
  end;

{** The last commit of each of ANames, the entries looked for in AFolder
  ('' for the root), from the output of the git log ReadLastCommits
  runs; ACount is how many commits it lists. }
function ParseLastCommits(const AOutput, AFolder: string; const ANames: TStringArray;
  out ACount: integer): TGittanLastCommits;

{** Looks for the last commit of each of ANames, the entries of AFolder
  in ACommit, among the AMax commits of its history that touch the
  folder after the first ASkip. AMore is whether there may be older
  ones. False when git failed, with its message in AError, or was ended
  through ACancel. }
function ReadLastCommits(const ARoot, ACommit, AFolder: string;
  const ANames: TStringArray; ASkip, AMax: integer; ACancel: TGittanCancelEvent;
  out AFound: TGittanLastCommits; out AMore: boolean; out AError: string): boolean;

implementation

const
  { Starts each commit's fields, so a commit is told from a file name. }
  CommitMark = #1;

{ With -z the fields and the names each end with a NUL. A commit is its
  mark and id, its time and its subject; the names follow, the first
  after a line feed, and an empty field stands between two commits. }
function ParseLastCommits(const AOutput, AFolder: string; const ANames: TStringArray;
  out ACount: integer): TGittanLastCommits;
var
  Fields, Wanted: TStringList;
  Current: TGittanLastCommit;
  Prefix, Name: string;
  i, n, Slash: integer;
begin
  ACount := 0;
  Result := nil;
  SetLength(Result, Length(ANames));
  for i := 0 to High(Result) do
    Result[i] := Default(TGittanLastCommit);
  Current := Default(TGittanLastCommit);
  Prefix := '';
  if AFolder <> '' then
    Prefix := AFolder + '/';
  Fields := TStringList.Create;
  Wanted := TStringList.Create;
  try
    Wanted.CaseSensitive := True;
    Wanted.UseLocale := False;
    for i := 0 to High(ANames) do
      Wanted.AddObject(ANames[i], TObject(PtrInt(i)));
    Wanted.Sorted := True;
    SplitNul(AOutput, Fields);
    i := 0;
    while i < Fields.Count do
    begin
      Name := Fields[i];
      Inc(i);
      if (Name <> '') and (Name[1] = CommitMark) then
      begin
        if i + 1 >= Fields.Count then
          Break;
        Current.Hash := Copy(Name, 2, MaxInt);
        Current.Time := StrToInt64Def(Fields[i], 0);
        Current.Subject := Fields[i + 1];
        Inc(i, 2);
        Inc(ACount);
        { The first name, after its line feed. }
        if (i < Fields.Count) and (Copy(Fields[i], 1, 1) = #10) then
          Fields[i] := Copy(Fields[i], 2, MaxInt);
        Continue;
      end;
      if (Name = '') or (Copy(Name, 1, Length(Prefix)) <> Prefix) then
        Continue;
      Delete(Name, 1, Length(Prefix));
      Slash := Pos('/', Name);
      if Slash > 0 then
        SetLength(Name, Slash - 1);
      if not Wanted.Find(Name, n) then
        Continue;
      n := PtrInt(Wanted.Objects[n]);
      if Result[n].Hash = '' then
        Result[n] := Current;
    end;
  finally
    Wanted.Free;
    Fields.Free;
  end;
end;

{ A merge names the files it changed against every parent (-c), so one
  settled in the merge itself is found too. The user's config may not
  change what is listed: log.follow takes a folder for a file, and
  log.showRoot hides what the first commit added. }
function ReadLastCommits(const ARoot, ACommit, AFolder: string;
  const ANames: TStringArray; ASkip, AMax: integer; ACancel: TGittanCancelEvent;
  out AFound: TGittanLastCommits; out AMore: boolean; out AError: string): boolean;
var
  Args: array of string;
  Output: string;
  Count: integer;
begin
  AFound := nil;
  AMore := False;
  Args := ['--literal-pathspecs', '-c', 'log.follow=false', '-c', 'log.showRoot=true',
    'log', '-z', '--no-show-signature', '--no-renames', '--ignore-submodules=none',
    '-c', '--name-only', '--format=%x01%H%x00%ct%x00%s', '--skip=' + IntToStr(ASkip),
    '-n', IntToStr(AMax), ACommit, '--'];
  if AFolder <> '' then
  begin
    SetLength(Args, Length(Args) + 1);
    Args[High(Args)] := AFolder;
  end;
  Result := RunGitEnv(ARoot, Args, [], Output, AError, '', nil, ACancel);
  if not Result then
    Exit;
  AFound := ParseLastCommits(Output, AFolder, ANames, Count);
  AMore := Count >= AMax;
end;

{ TGittanLastCommitsJob }

constructor TGittanLastCommitsJob.Create(const ARoot, ACommit, AFolder: string;
  const ANames: TStringArray; ABatch: integer);
begin
  inherited Create(True);
  FRoot := ARoot;
  FCommit := ACommit;
  FFolder := AFolder;
  FNames := Copy(ANames, 0, Length(ANames));
  FBatch := ABatch;
end;

function TGittanLastCommitsJob.Cancelled: boolean;
begin
  Result := Terminated;
end;

procedure TGittanLastCommitsJob.Execute;
var
  i, Skip: integer;
begin
  Skip := 0;
  for i := 0 to FBatch - 1 do
    Inc(Skip, LastCommitBatches[i]);
  if ReadLastCommits(FRoot, FCommit, FFolder, FNames, Skip, LastCommitBatches[FBatch],
    @Cancelled, FFound, FMore, FError) then
    FMore := FMore and (FBatch < High(LastCommitBatches));
  Done;
end;

end.
