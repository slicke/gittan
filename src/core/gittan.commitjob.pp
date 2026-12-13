unit gittan.commitjob;

{** The commit run in a thread: the repository's hooks can take their
  time (a linter, the tests), and the window must not hang meanwhile. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, gittan.git, gittan.job;

type
  {** Commits APaths of the repository at ARoot with AMessage, amending
    HEAD with AAmend, through TGittanRepo.Commit on a repository of its
    own (or, after MoveTo, on a new branch through MoveToBranch), AParts with the text they give and AOptions (sign-off, no
    hooks) as asked. OnDone is called in the main
    thread when it is done, unless the job has been stopped. A commit is
    never broken off: Stop only drops the handler, and the commit goes on
    to its end. The thread is not terminated for it, since a thread
    terminated before it starts never runs Execute at all. }
  TGittanCommitJob = class(TGittanJob)
  private
    FRoot, FMessage, FDraft: string;
    FPaths: TStringList;
    FAmend: boolean;
    FParts: TGittanCommitParts;
    FOptions: TGittanCommitOptions;
    FBranch, FOnBranch, FOnHead: string;
    FRest: TGittanCommitParts;
    FSeen: TGittanSeenFiles;
    FOk, FBack: boolean;
    FId, FNote, FParent: string;
  protected
    procedure Execute; override;
  public
    constructor Create(const ARoot, AMessage: string; APaths: TStrings;
      AAmend: boolean; const AParts: TGittanCommitParts = nil;
      AOptions: TGittanCommitOptions = []);
    destructor Destroy; override;
    {** Before Start: the commit is made on the new branch ABranch and
      HEAD goes back to where it was, through TGittanRepo.MoveToBranch
      with ARest. }
    procedure MoveTo(const ABranch: string; const ARest: TGittanCommitParts);
    property Root: string read FRoot;
    property Paths: TStringList read FPaths;
    property Amend: boolean read FAmend;
    property Options: TGittanCommitOptions read FOptions;
    property Message: string read FMessage;
    {** The text of the field the message came from, before what was
      added to it (co-authors); '' when it came from no field. }
    property Draft: string read FDraft write FDraft;
    {** The new branch the commit goes to (MoveTo), '' for a commit on
      the current one. }
    property Branch: string read FBranch;
    {** Before Start: the branch the commit was agreed to for (#0 for a
      detached HEAD), '' for whichever is checked out. The commit is
      not made on another: asked as the thread starts it, which leaves
      a checkout from outside the time git takes to start, no more, and
      by the commit, made through an index of its own for it, once more
      holding index.lock (TGittanRepo.Commit's ABranch), after which
      none can come; a commit git wrote elsewhere all the same, the
      branch renamed meanwhile, is said as not made (Ok false, Id
      set). }
    property OnBranch: string read FOnBranch write FOnBranch;
    {** Before Start: the commit HEAD was agreed to be at (#0 for an
      unborn branch, as HeadCommit gives it), '' for wherever it is; a
      HEAD git cannot read then is not committed on. Asked as OnBranch is, so a
      checkout or reset from outside does not have the commit made on
      a history nobody looked at. The commit is made on that commit
      (TGittanRepo.Commit's AHead), and one git made on another, a
      commit from outside in the time git takes to start, is said as
      not made (Ok false, Id set); so is one whose id or parent git
      cannot read after it is written (Id '?' when the id is not
      known). }
    property OnHead: string read FOnHead write FOnHead;
    {** Before Start: the commit's files as they were looked at, each
      with its FileFingerprint; one that is another once the commit has
      read it is not committed (TGittanRepo.Commit's ASeen). }
    property Seen: TGittanSeenFiles read FSeen write FSeen;
    {** Whether the commit was made. }
    property Ok: boolean read FOk;
    {** After MoveTo, when Ok: whether HEAD is back where it was; Error
      says why when it is not. }
    property Back: boolean read FBack;
    {** The new commit, when Ok; when not Ok, the one written though
      not as agreed to ('?' when git could not tell its id), '' when
      none was written. }
    property Id: string read FId;
    { The commit the one made follows ('' for none, or after a move to
      another branch). }
    property Parent: string read FParent;
    {** When Ok, what the user is to know of the index after the commit
      (TGittanRepo.CommitNote); '' for nothing. }
    property Note: string read FNote;
    {** Why nothing was committed (a hook's output, say), when not Ok. }
    property Error: string read FError;
  end;

{** The commit HEAD is at in ARepo, #0 when HEAD names a branch git
  has no commit for yet, '' when git cannot tell: a lookup of HEAD that
  failed for a moment is not taken for an unborn branch, or a commit
  agreed to there would be made on a first commit made from outside. }
function HeadCommit(ARepo: TGittanRepo): string;

implementation

function HeadCommit(ARepo: TGittanRepo): string;
var
  Ref, Listed, Err: string;
begin
  Result := ARepo.CommitId('HEAD');
  if (Result <> '') or (ARepo.Root = '') then
    Exit;
  if RunGitIn(ARepo.Root, ['symbolic-ref', '-q', 'HEAD'], Ref, Err) then
  begin
    Ref := Trim(Ref);
    if (Ref <> '') and RunGitIn(ARepo.Root, ['for-each-ref', '--format=%(refname)', Ref],
      Listed, Err) and (Trim(Listed) = '') then
      Result := #0;
  end;
end;

constructor TGittanCommitJob.Create(const ARoot, AMessage: string;
  APaths: TStrings; AAmend: boolean; const AParts: TGittanCommitParts;
  AOptions: TGittanCommitOptions);
begin
  { Never broken off: Stop leaves its git running. }
  inherited Create(False);
  FRoot := ARoot;
  FMessage := AMessage;
  FPaths := TStringList.Create;
  { A.txt is not a.txt to what looks a path up here. }
  FPaths.UseLocale := False;
  FPaths.CaseSensitive := True;
  FPaths.AddStrings(APaths);
  FAmend := AAmend;
  FParts := Copy(AParts);
  FOptions := AOptions;
end;

destructor TGittanCommitJob.Destroy;
begin
  inherited Destroy;
  FPaths.Free;
end;

procedure TGittanCommitJob.MoveTo(const ABranch: string; const ARest: TGittanCommitParts);
begin
  FBranch := ABranch;
  FRest := Copy(ARest);
end;

procedure TGittanCommitJob.Execute;
var
  Repo: TGittanRepo;
  Now, Listed, Err: string;
  Parents: TStringArray;
  Detached, Made, Checked: boolean;
begin
  { FOk, what Done reports, is set once the commit has returned: a
    commit that raises is not reported as made, and one made is not
    reported as failed by what is looked up after it. }
  Made := False;
  Repo := TGittanRepo.Create;
  try
    Made := Repo.Open(FRoot);
    if Made and (FOnBranch <> '') then
    begin
      Now := Repo.Branch(Detached);
      if Detached then
        Now := #0;
      Made := Now = FOnBranch;
      if not Made then
        FError := 'Not committed: another branch is checked out now.';
    end;
    if Made and (FOnHead <> '') then
    begin
      Now := HeadCommit(Repo);
      Made := (Now <> '') and (Now = FOnHead);
      if Now = '' then
        FError := 'Not committed: git could not tell which commit HEAD is at.'
      else if not Made then
        FError := 'Not committed: HEAD has moved to another commit since.';
    end;
    if Made then
    begin
      if FBranch <> '' then
        Made := Repo.MoveToBranch(FBranch, FMessage, FPaths, FId, FBack, FParts, FRest, FOptions)
      else
        Made := Repo.Commit(FMessage, FPaths, FAmend, FId, FParts, FOptions, FOnHead, FOnBranch,
          FSeen);
      if Made then
      begin
        { Made it is, whatever the lookups after it do. }
        FOk := True;
        FNote := Repo.CommitNote;
        Checked := True;
        if (FBranch = '') and not FAmend and (FOnHead <> '') then
        begin
          { A commit agreed to on a HEAD is checked against it: one
            whose id or parents git cannot read now is made, but
            unchecked, and nothing goes on from it either (Ok false,
            Id set, '?' for an id not known), as TGittanRepo.Commit
            says one made through an index of its own. }
          Checked := (FId <> '') and RunGitIn(FRoot, ['rev-list', '--parents', '-n', '1', FId],
            Listed, Err);
          if Checked then
          begin
            Parents := Trim(Listed).Split([' ']);
            if Length(Parents) > 1 then
              FParent := Parents[1];
          end
          else
          begin
            if FId = '' then
              FId := '?';
            FOk := False;
            Made := False;
            FError := 'The commit was made but could not be checked: git could not read ' +
              'it or its parent.';
          end;
        end
        { The parent is only for the cache (Parent): a lookup that fails
          leaves it empty, which carries nothing over. }
        else if (FBranch = '') and (FId <> '') then
          try
            FParent := Repo.CommitId(FId + '^');
          except
            FParent := '';
          end;
        { git commit --only reads HEAD itself: a commit made on the
          branch from outside after the look above is the parent of
          this one, which may then undo its changes. Made, but not as
          agreed to, which nothing goes on from. }
        if Checked and (FBranch = '') and not FAmend and (FOnHead <> '') and
          (((FOnHead = #0) and (FParent <> '')) or
          ((FOnHead <> #0) and (FParent <> FOnHead))) then
        begin
          FOk := False;
          Made := False;
          FError := 'Another commit was made on the branch while this one was prepared: ' +
            'the last commit is on top of it, and may undo its changes to other files.';
        end;
      end;
      { A move that is back may still have a file it could not write. }
      if (not Made and (FError = '')) or (FBranch <> '') then
        FError := Repo.Error;
    end
    else if FError = '' then
      FError := Repo.Error;
  finally
    Repo.Free;
  end;
  FOk := Made;
  Done;
end;

end.
