unit testai;

{** Tests of gittan.ai: the changes a commit message is written for and
  a review sees, made against a repository in a temporary folder with
  the real git, the prompts, the reading of the answers, and the file
  list a model that cannot search is given, and the find job's rounds
  with an agent of the test's own (TFakeAI) that answers what it is
  given. The agents themselves are tested in testagentcli and
  testopenai; none is run here. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.git, gittan.reviews, gittan.ai,
  gittan.discard, gittan.compose, testhelpers{$IFDEF UNIX}, BaseUnix{$ENDIF};

type
  {** An agent that answers Answers in turn (an empty one is a failure,
    "no answer"), keeps what it was asked in Tasks and Inputs, and reads
    files or not as Reads says. The job holds a clone, so all of it is
    the class's. HoldLocate makes the second round wait until the job
    is stopped (for the cancel test), and Cancelled says it was told. }
  TFakeAI = class(TGittanAI)
  public
    class var Reads, HoldLocate, Cancelled: boolean;
    class var Answers, Inputs: array of string;
    class var Tasks: array of TGittanAITask;
    class procedure Reset;
    class function Kind: TGittanAgent; override;
    class function ReadsFiles: boolean; override;
    class function Find(const ASetting: string): string; override;
    function Ask(const ARoot: string; ATask: TGittanAITask; const AInput: string;
      ACancel: TGittanCancelEvent; out AText, AError: string): boolean; override;
    function About: string; override;
  end;

  TAiTest = class(TTestCase)
  private
    FDir: string;
    FDone: integer;
    procedure Git(const AArgs: array of string);
    procedure WriteFile(const AName, AContent: string);
    function Changes(const APaths: array of string; AAmend: boolean = False): string;
    procedure JobDone(Sender: TObject);
    function RunFind(const AQuestion: string): TGittanFindJob;
    function MakeConflict: TGittanDiscard;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestChangesOfChosenPaths;
    procedure TestChangesBeforeFirstCommit;
    procedure TestChangesAmend;
    procedure TestNoChanges;
    procedure TestLongDiffIsCut;
    procedure TestCleanMessage;
    procedure TestAgentOfKey;
    procedure TestNumberDiff;
    procedure TestParseFindings;
    procedure TestParseFindingsAround;
    procedure TestReviewChangesWorkTree;
    procedure TestReviewChangesRange;
    procedure TestReviewChangesGoneFile;
    procedure TestReviewChangesWildcardName;
    procedure TestParseFoundFiles;
    procedure TestTaskPrompt;
    procedure TestRepoFileList;
    procedure TestFindListInput;
    procedure TestFindLinesInput;
    procedure TestMergeFoundLines;
    procedure TestFindJobRounds;
    procedure TestFindJobSecondFails;
    procedure TestFindJobTool;
    procedure TestFindJobStopped;
    procedure TestParseResolution;
    procedure TestConflictInput;
    procedure TestConflictJob;
    procedure TestSplitJob;
    procedure TestSplitSummary;
    procedure TestParseFixEdits;
    procedure TestApplyFixEdits;
    procedure TestFixBlock;
    procedure TestFixInputWindow;
    procedure TestFixJob;
    procedure TestWhyInput;
    procedure TestWhyJob;
    procedure TestSummaryInput;
    procedure TestSummaryJob;
    procedure TestLinkCommits;
  end;

implementation

{ TFakeAI }

class procedure TFakeAI.Reset;
begin
  Reads := False;
  HoldLocate := False;
  Cancelled := False;
  Answers := nil;
  Inputs := nil;
  Tasks := nil;
end;

class function TFakeAI.Kind: TGittanAgent;
begin
  Result := gaOpenAI;
end;

class function TFakeAI.ReadsFiles: boolean;
begin
  Result := Reads;
end;

class function TFakeAI.Find(const ASetting: string): string;
begin
  Result := ASetting;
end;

function TFakeAI.Ask(const ARoot: string; ATask: TGittanAITask; const AInput: string;
  ACancel: TGittanCancelEvent; out AText, AError: string): boolean;
var
  n, Waited: integer;
begin
  n := Length(Tasks);
  SetLength(Tasks, n + 1);
  Tasks[n] := ATask;
  SetLength(Inputs, n + 1);
  Inputs[n] := AInput;
  if (ATask = atLocate) and HoldLocate then
  begin
    Waited := 0;
    while not ACancel() and (Waited < 5000) do
    begin
      Sleep(10);
      Inc(Waited);
    end;
    Cancelled := ACancel();
  end;
  AText := '';
  if n < Length(Answers) then
    AText := Answers[n];
  AError := '';
  Result := AText <> '';
  if not Result then
    AError := 'no answer';
end;

function TFakeAI.About: string;
begin
  Result := '';
end;

{ TAiTest }

procedure TAiTest.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-ai-' +
    IntToStr(GetProcessID) + '-' + IntToStr(Random(MaxInt));
  ForceDirectories(FDir);
  Git(['init', '-q']);
end;

procedure TAiTest.TearDown;
begin
  RemoveTree(FDir);
end;

procedure TAiTest.JobDone(Sender: TObject);
begin
  Inc(FDone);
end;

{ A find job for AQuestion with the fake agent, run to its end, its
  queued notification let through as the application's loop would. }
function TAiTest.RunFind(const AQuestion: string): TGittanFindJob;
var
  AI: TGittanAI;
begin
  AI := TFakeAI.Create('', '', 'fake');
  try
    Result := TGittanFindJob.Create(FDir, AI, AQuestion);
  finally
    AI.Free;
  end;
  Result.OnDone := @JobDone;
  FDone := 0;
  Result.Start;
  Result.WaitFor;
  CheckSynchronize(0);
end;

procedure TAiTest.Git(const AArgs: array of string);
var
  Output, Error: string;
begin
  Error := '';
  AssertTrue('git ' + AArgs[0] + ': ' + Error, RunGitIn(FDir, AArgs, Output, Error));
end;

procedure TAiTest.WriteFile(const AName, AContent: string);
var
  L: TStringList;
begin
  L := TStringList.Create;
  try
    L.Text := AContent;
    L.SaveToFile(IncludeTrailingPathDelimiter(FDir) + AName);
  finally
    L.Free;
  end;
end;

function TAiTest.Changes(const APaths: array of string; AAmend: boolean): string;
var
  Paths: TStringList;
  Error: string;
  S: string;
begin
  Error := '';
  Paths := TStringList.Create;
  try
    for S in APaths do
      Paths.Add(S);
    AssertTrue('CommitChanges: ' + Error, CommitChanges(FDir, Paths, AAmend, Result, Error));
  finally
    Paths.Free;
  end;
end;

procedure TAiTest.TestChangesOfChosenPaths;
var
  Text, Output, Error: string;
begin
  WriteFile('a.txt', 'one');
  WriteFile('b.txt', 'two');
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'Add a and b']);
  WriteFile('a.txt', 'one changed');
  WriteFile('b.txt', 'two changed');
  WriteFile('new file.txt', 'brand new');
  Git(['add', 'b.txt']);
  Text := Changes(['a.txt', 'new file.txt']);
  AssertTrue('the subjects', Pos('Add a and b', Text) > 0);
  AssertTrue('a tracked file', Pos('+one changed', Text) > 0);
  AssertTrue('an untracked file', Pos('+brand new', Text) > 0);
  AssertTrue('the summary', Pos('git diff --stat', Text) > 0);
  AssertEquals('a file not chosen is left out', 0, Pos('two changed', Text));
  { The real index is left as it was. }
  AssertTrue(RunGitIn(FDir, ['diff', '--cached', '--name-only'], Output, Error));
  AssertEquals('b.txt', Trim(Output));
end;

procedure TAiTest.TestChangesBeforeFirstCommit;
var
  Text: string;
begin
  WriteFile('first.txt', 'hello');
  Text := Changes(['first.txt']);
  AssertTrue(Pos('+hello', Text) > 0);
  AssertEquals('no subjects without a commit', 0, Pos('Recent commit', Text));
end;

procedure TAiTest.TestChangesAmend;
var
  Text: string;
begin
  WriteFile('a.txt', 'one');
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'First']);
  WriteFile('a.txt', 'two');
  Git(['commit', '-q', '-am', 'Second']);
  { Amending with nothing new describes HEAD's own change. }
  Text := Changes([], True);
  AssertTrue(Pos('-one', Text) > 0);
  AssertTrue(Pos('+two', Text) > 0);
  AssertTrue(Pos('amends HEAD', Text) > 0);
end;

procedure TAiTest.TestNoChanges;
begin
  WriteFile('a.txt', 'one');
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'First']);
  AssertEquals('', Changes(['a.txt']));
end;

procedure TAiTest.TestLongDiffIsCut;
var
  Text, Big: string;
  i: integer;
begin
  Big := '';
  for i := 1 to MessageDiffKeep div 20 do
    Big := Big + Format('line number %8d', [i]) + LineEnding;
  WriteFile('big.txt', Big);
  Text := Changes(['big.txt']);
  AssertTrue('said to be cut', Pos('The diff is cut here', Text) > 0);
  AssertTrue('near the limit', Length(Text) < MessageDiffKeep + 2000);
  AssertTrue('the summary is whole', Pos('big.txt', Text) > 0);
end;

procedure TAiTest.TestCleanMessage;
begin
  AssertEquals('Subject'#10#10'Body', CleanCommitMessage(#10'Subject'#10#10'Body'#10#10));
  AssertEquals('Subject'#10#10'Body', CleanCommitMessage('```'#10'Subject'#10#10'Body'#10'```'));
  AssertEquals('Subject', CleanCommitMessage('```text'#10'Subject'#10'```'#10));
  { An agent on Windows ends its lines in CRLF; the message ends them in
    LF there too. }
  AssertEquals('Subject'#10#10'Body', CleanCommitMessage('Subject'#13#10#13#10'Body'#13#10));
  { A fence inside the body stays. }
  AssertEquals('Subject'#10#10'```'#10'code'#10'```', CleanCommitMessage(
    'Subject'#10#10'```'#10'code'#10'```'));
end;

procedure TAiTest.TestAgentOfKey;
begin
  AssertTrue(AgentOfKey('copilot') = gaCopilot);
  AssertTrue(AgentOfKey('Copilot') = gaCopilot);
  AssertTrue(AgentOfKey('claude') = gaClaude);
  AssertTrue(AgentOfKey('openai') = gaOpenAI);
  AssertTrue('an unknown key is Claude Code', AgentOfKey('') = gaClaude);
end;

procedure TAiTest.TestNumberDiff;
var
  Text: string;
begin
  Text := NumberDiff('diff --git a/x.txt b/x.txt'#10'--- a/x.txt'#10'+++ b/x.txt'#10 +
    '@@ -10,3 +10,3 @@ func'#10' keep'#10'-old'#10'+new'#10' tail'#10 +
    '@@ -40 +40,2 @@'#10' same'#10'+added'#10);
  AssertTrue('headers stay', Pos(#10'--- a/x.txt'#10, Text) > 0);
  AssertTrue('hunk headers stay', Pos(#10'@@ -10,3 +10,3 @@ func'#10, Text) > 0);
  AssertTrue('context on the new side', Pos(#10'N10  keep'#10, Text) > 0);
  AssertTrue('a removed line on the old side', Pos(#10'O11 -old'#10, Text) > 0);
  AssertTrue('an added line on the new side', Pos(#10'N11 +new'#10, Text) > 0);
  AssertTrue('both sides go on after it', Pos(#10'N12  tail'#10, Text) > 0);
  AssertTrue('a hunk without a count', Pos(#10'N40  same'#10'N41 +added'#10, Text) > 0);
end;

procedure TAiTest.TestParseFindings;
var
  T: TGittanReviewThreads;
begin
  AssertTrue(ParseReviewFindings('[{"path":"src/a.pp","line":12,"side":"new",' +
    '"severity":"Bug","body":"Off by one."},{"path":"b/src/b.pp","line":"7",' +
    '"side":"old","severity":"risk","body":"Gone check."},{"path":"","line":3,' +
    '"body":"no path"},{"path":"c","line":0,"body":"no line"},{"path":"d","line":4,' +
    '"body":"  "}]', 'Claude Code', T));
  AssertEquals('the ones without a path, a line or a body are left out', 2, Length(T));
  AssertEquals('src/a.pp', T[0].Path);
  AssertEquals(12, T[0].Line);
  AssertFalse(T[0].LeftSide);
  AssertEquals('bug', T[0].Severity);
  AssertEquals('Claude Code', T[0].Agent);
  AssertEquals('Claude Code', T[0].Comments[0].Author);
  AssertEquals('Off by one.', T[0].Comments[0].Body);
  AssertEquals('', T[0].Comments[0].Url);
  AssertEquals('a diff path loses its prefix', 'src/b.pp', T[1].Path);
  AssertEquals('a line given as text', 7, T[1].Line);
  AssertTrue(T[1].LeftSide);
  AssertTrue('no findings', ParseReviewFindings('[]', 'Claude Code', T));
  AssertEquals(0, Length(T));
end;

procedure TAiTest.TestParseFindingsAround;
var
  T: TGittanReviewThreads;
  Many: string;
  i: integer;
begin
  AssertTrue('in a fence after a sentence', ParseReviewFindings('Here they are:'#10 +
    '```json'#10'[{"path":"a","line":1,"body":"x [y]"}]'#10'```', 'GitHub Copilot', T));
  AssertEquals(1, Length(T));
  AssertEquals('x [y]', T[0].Comments[0].Body);
  AssertTrue('brackets in the prose around it', ParseReviewFindings('See [1].'#10 +
    '[{"path":"a","line":1,"body":"x"}]'#10'[2] too.', 'Claude Code', T));
  AssertEquals(1, Length(T));
  AssertTrue('a stray item before the finding', ParseReviewFindings(
    '[null,{"path":"a","line":3,"body":"x"}]', 'Claude Code', T));
  AssertEquals(1, Length(T));
  AssertEquals(3, T[0].Line);
  AssertTrue('an array of other objects after it', ParseReviewFindings(
    '[{"path":"a","line":2,"body":"x"}]'#10'Example metadata: [{"count":1}]', 'Claude Code', T));
  AssertEquals(1, Length(T));
  AssertEquals(2, T[0].Line);
  { An answer that is an array alone gives what it has, nothing for a
    stray item, and a finding nested in an item is no finding. }
  AssertTrue('a stray item alone', ParseReviewFindings('[null]', 'Claude Code', T));
  AssertEquals(0, Length(T));
  AssertTrue('a finding nested', ParseReviewFindings(
    '[[{"path":"a","line":1,"body":"x"}]]', 'Claude Code', T));
  AssertEquals(0, Length(T));
  AssertFalse('no array', ParseReviewFindings('Nothing to point out.', 'Claude Code', T));
  AssertFalse('not JSON', ParseReviewFindings('[oops', 'Claude Code', T));
  { A broken answer is no answer: not the "[]" of the prose after it,
    nor an array inside one of its items. }
  AssertFalse('broken, a [] after it', ParseReviewFindings(
    '[{"path":"a","line":1,"body":"x",}]'#10'Else [].', 'Claude Code', T));
  AssertFalse('broken, an array in an item', ParseReviewFindings(
    '[{"a":"x"y"}, {"b":[{"c":1}]}]', 'Claude Code', T));
  AssertTrue('a [] in the prose after a whole one', ParseReviewFindings(
    '[{"path":"a","line":1,"body":"x"}]'#10'Else [].', 'Claude Code', T));
  AssertEquals(1, Length(T));
  Many := '[';
  for i := 1 to 15 do
  begin
    if i > 1 then
      Many := Many + ',';
    Many := Many + Format('{"path":"a","line":%d,"body":"b"}', [i]);
  end;
  AssertTrue(ParseReviewFindings(Many + ']', 'Claude Code', T));
  AssertEquals('at most the limit', ReviewMaxFindings, Length(T));
end;

procedure TAiTest.TestReviewChangesWorkTree;
var
  Paths: TStringList;
  Text, Error: string;
begin
  WriteFile('a.txt', 'one'#10'two');
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'First']);
  WriteFile('a.txt', 'one'#10'two'#10'three');
  WriteFile('new.txt', 'fresh');
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    Paths.Add('new.txt');
    Error := '';
    AssertTrue(Error, ReviewChanges(FDir, '', False, Paths, Text, Error));
  finally
    Paths.Free;
  end;
  AssertTrue('numbered', Pos('N3 +three', Text) > 0);
  AssertTrue('an untracked file is in it', Pos('N1 +fresh', Text) > 0);
  AssertTrue('the summary', Pos('git diff --stat', Text) > 0);
end;

procedure TAiTest.TestReviewChangesRange;
var
  Paths: TStringList;
  Text, Error: string;
begin
  WriteFile('a.txt', 'one');
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'First']);
  Git(['tag', 'start']);
  WriteFile('a.txt', 'two');
  Git(['commit', '-q', '-am', 'Second']);
  WriteFile('a.txt', 'not committed');
  Paths := TStringList.Create;
  try
    Error := '';
    AssertTrue(Error, ReviewChanges(FDir, 'start..HEAD', True, Paths, Text, Error));
  finally
    Paths.Free;
  end;
  AssertTrue('the range', Pos('O1 -one', Text) > 0);
  AssertTrue(Pos('N1 +two', Text) > 0);
  AssertEquals('the work tree is no part of a range', 0, Pos('not committed', Text));
end;

{ Against an older commit the changed files include one a commit since
  removed, which neither HEAD nor the disk has, and one removed and not
  yet committed. }
procedure TAiTest.TestReviewChangesGoneFile;
var
  Paths: TStringList;
  Text, Error: string;
begin
  WriteFile('a.txt', 'one');
  WriteFile('old.txt', 'was here');
  WriteFile('b.txt', 'bee');
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'First']);
  Git(['tag', 'start']);
  Git(['rm', '-q', 'old.txt']);
  Git(['commit', '-q', '-m', 'Remove it']);
  DeleteFile(FDir + DirectorySeparator + 'b.txt');
  WriteFile('a.txt', 'two');
  Paths := TStringList.Create;
  try
    Paths.Add('a.txt');
    Paths.Add('b.txt');
    Paths.Add('old.txt');
    Error := '';
    AssertTrue(Error, ReviewChanges(FDir, 'start', False, Paths, Text, Error));
  finally
    Paths.Free;
  end;
  AssertTrue('the changed file', Pos('N1 +two', Text) > 0);
  AssertTrue('removed in a commit since', Pos('O1 -was here', Text) > 0);
  AssertTrue('removed on disk', Pos('O1 -bee', Text) > 0);
end;

{ A removed file whose name has a ? is not taken for the file on disk
  the ? would match. Windows allows no such name. }
procedure TAiTest.TestReviewChangesWildcardName;
{$IFNDEF WINDOWS}
var
  Paths: TStringList;
  Text, Error: string;
{$ENDIF}
begin
  {$IFNDEF WINDOWS}
  WriteFile('a?.txt', 'was here');
  WriteFile('ab.txt', 'bee');
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'First']);
  Git(['tag', 'start']);
  Git(['--literal-pathspecs', 'rm', '-q', 'a?.txt']);
  Git(['commit', '-q', '-m', 'Remove it']);
  WriteFile('ab.txt', 'two');
  Paths := TStringList.Create;
  try
    Paths.Add('ab.txt');
    Paths.Add('a?.txt');
    Error := '';
    AssertTrue(Error, ReviewChanges(FDir, 'start', False, Paths, Text, Error));
  finally
    Paths.Free;
  end;
  AssertTrue('the changed file', Pos('N1 +two', Text) > 0);
  AssertTrue('removed in a commit since', Pos('O1 -was here', Text) > 0);
  {$ENDIF}
end;

procedure TAiTest.TestParseFoundFiles;
var
  F: TGittanFoundFiles;
  Many: string;
  i: integer;
begin
  AssertTrue(ParseFoundFiles('Here:'#10'```json'#10'[{"path":"src/a.pp","line":12,' +
    '"why":" The parser "},{"path":"./src\\b.pp","line":"7"},{"path":"","line":3},' +
    '{"path":"c.pp","line":-4}]'#10'```', F));
  AssertEquals('the one without a path is left out', 3, Length(F));
  AssertEquals('src/a.pp', F[0].Path);
  AssertEquals(12, F[0].Line);
  AssertEquals('The parser', F[0].Why);
  AssertEquals('./ off, backslashes made /', 'src/b.pp', F[1].Path);
  AssertEquals('a line given as text', 7, F[1].Line);
  AssertEquals('no why', '', F[1].Why);
  AssertEquals('a negative line is the file', 0, F[2].Line);
  AssertTrue('none', ParseFoundFiles('[]', F));
  AssertEquals(0, Length(F));
  AssertTrue('a stray item before the file', ParseFoundFiles(
    '[null,{"path":"src/a.pp","line":5}]', F));
  AssertEquals(1, Length(F));
  AssertEquals('src/a.pp', F[0].Path);
  AssertTrue('a stray item alone', ParseFoundFiles('[null]', F));
  AssertEquals(0, Length(F));
  AssertFalse('no array', ParseFoundFiles('It is in the parser.', F));
  Many := '[';
  for i := 1 to 15 do
  begin
    if i > 1 then
      Many := Many + ',';
    Many := Many + Format('{"path":"f%d"}', [i]);
  end;
  AssertTrue(ParseFoundFiles(Many + ']', F));
  AssertEquals('at most the limit', FindMaxFiles, Length(F));
  { The second round, for the lines: an example of paths alone after the
    answer is not taken for it; in the first round paths alone are an
    answer. }
  Many := 'Result: [{"path":"src/a.pp","line":3}]. Example: [{"path":"src/a.pp"}]';
  AssertTrue(ParseFoundFiles(Many, F, True));
  AssertEquals(1, Length(F));
  AssertEquals('the line kept', 3, F[0].Line);
  Many := 'Result: [{"path":"a.txt","line":2}]. Example: [{"line":1}]';
  AssertTrue(ParseFoundFiles(Many, F, True));
  AssertEquals('an example of a line alone is no answer', 1, Length(F));
  AssertEquals('a.txt', F[0].Path);
  AssertEquals('its line kept', 2, F[0].Line);
  AssertTrue(ParseFoundFiles('[{"path":"src/a.pp"}]', F, True));
  AssertEquals('paths alone still read', 1, Length(F));
  AssertTrue(ParseFoundFiles('[{"path":"src/b.pp"}]', F));
  AssertEquals('src/b.pp', F[0].Path);
end;

procedure TAiTest.TestTaskPrompt;
var
  Task: TGittanAITask;
begin
  for Task in TGittanAITask do
  begin
    AssertTrue('an agent that reads files may', (Task = atLocate) or
      (Pos('read the repository''s files', LowerCase(TaskPrompt(Task, True))) > 0));
    AssertEquals('one that sees what it is sent may not', 0,
      Pos('read the repository''s files', LowerCase(TaskPrompt(Task, False))));
    AssertEquals('both get the same task', Copy(TaskPrompt(Task, True), 1, 30),
      Copy(TaskPrompt(Task, False), 1, 30));
  end;
  AssertTrue('the message is asked to be short', Pos('at most 72 characters',
    TaskPrompt(atMessage, True)) > 0);
  AssertTrue(Pos('JSON array', TaskPrompt(atReview, True)) > 0);
  AssertTrue(Pos('cannot open the files', TaskPrompt(atReview, False)) > 0);
  AssertTrue('the find prompt says the list follows', Pos('paths of the repository',
    TaskPrompt(atFind, False)) > 0);
  AssertTrue(Pos('JSON array', TaskPrompt(atFind, False)) > 0);
  AssertTrue('the second round says the text follows', Pos('lines numbered',
    TaskPrompt(atLocate, False)) > 0);
  AssertTrue(Pos('JSON array', TaskPrompt(atLocate, False)) > 0);
  AssertEquals('one prompt for the second round, which no tool gets',
    TaskPrompt(atLocate, False), TaskPrompt(atLocate, True));
end;

procedure TAiTest.TestRepoFileList;
var
  List, Error: string;
begin
  WriteFile('a.txt', 'one');
  WriteFile('.gitignore', '*.log');
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'Add a']);
  WriteFile('new file.txt', 'brand new');
  WriteFile('build.log', 'noise');
  AssertTrue(RepoFileList(FDir, List, Error));
  AssertTrue('a tracked file', Pos('a.txt'#10, List) > 0);
  AssertTrue('an untracked file', Pos('new file.txt'#10, List) > 0);
  AssertEquals('an ignored file is left out', 0, Pos('build.log', List));
  AssertFalse('no repository', RepoFileList(FDir + '-none', List, Error));
end;

procedure TAiTest.TestFindListInput;
var
  Text: string;
begin
  Text := FindListInput('the parser', 'a.txt'#10'b.txt'#10);
  AssertEquals(1, Pos('The question: the parser', Text));
  AssertTrue('the list after its heading, on the platform''s line end', Pos('files:' +
    LineEnding + 'a.txt'#10'b.txt', Text) > 0);
end;

procedure TAiTest.TestFindLinesInput;
const
  List = 'a.pas'#10'missing.txt'#10'sub/b.txt'#10'bin.dat'#10'big.txt'#10'long.txt'#10 +
    'link.txt'#10'sub/link/c.txt'#10;
var
  Files: TGittanFoundFiles;
  Last: TGittanLineCounts;
  Text, Big, Outside: string;
  Stream: TFileStream;
  i: integer;
begin
  WriteFile('a.pas', 'one'#10'two'#10'three');
  ForceDirectories(FDir + PathDelim + 'sub');
  WriteFile('sub' + PathDelim + 'b.txt', 'four');
  Stream := TFileStream.Create(IncludeTrailingPathDelimiter(FDir) + 'bin.dat', fmCreate);
  try
    Text := 'x'#0'y';
    Stream.WriteBuffer(Text[1], Length(Text));
  finally
    Stream.Free;
  end;
  SetLength(Files, 5);
  Files[0].Path := 'a.pas';
  Files[1].Path := 'missing.txt';
  Files[2].Path := 'sub/b.txt';
  Files[3].Path := 'bin.dat';
  Files[4].Path := '../' + ExtractFileName(FDir) + '/a.pas';
  Text := FindLinesInput(FDir, 'the parser', List, Files, Last);
  AssertEquals(1, Pos('The question: the parser', Text));
  AssertEquals('the lines given of each', 3, Last[0]);
  AssertEquals(0, Last[1]);
  AssertEquals(1, Last[2]);
  AssertEquals('none of a binary file', 0, Last[3]);
  AssertEquals(0, Last[4]);
  AssertTrue('each line numbered', Pos('File: a.pas' + LineEnding +
    '1: one'#10'2: two'#10'3: three'#10, Text) > 0);
  AssertTrue('a file in a folder, by its path with /', Pos('File: sub/b.txt' +
    LineEnding + '1: four'#10, Text) > 0);
  AssertEquals('a file that is not there is left out', 0, Pos('missing.txt', Text));
  AssertTrue('a binary file is named without its text', Pos('File: bin.dat' +
    LineEnding + '[A binary file', Text) > 0);
  AssertEquals('no path out of the repository', 0, Pos('..', Text));
  AssertEquals('none there', '', FindLinesInput(FDir, 'q', List, Copy(Files, 1, 1), Last));
  { A file the list does not name, an ignored one, is not read. }
  WriteFile('secret.env', 'key');
  SetLength(Files, 1);
  Files[0].Path := 'secret.env';
  AssertEquals('not in the list', '', FindLinesInput(FDir, 'q', List, Files, Last));
  {$IFDEF UNIX}
  { Nor one through a symbolic link, the file or a folder, which may
    lead out of the repository. }
  Outside := FDir + '-outside';
  ForceDirectories(Outside);
  try
    WriteFile('..' + PathDelim + ExtractFileName(Outside) + PathDelim + 'c.txt', 'out');
    FpSymlink(PChar(Outside + PathDelim + 'c.txt'), PChar(FDir + PathDelim + 'link.txt'));
    FpSymlink(PChar(Outside), PChar(FDir + PathDelim + 'sub' + PathDelim + 'link'));
    SetLength(Files, 2);
    Files[0].Path := 'link.txt';
    Files[1].Path := 'sub/link/c.txt';
    AssertEquals('not through a link', '', FindLinesInput(FDir, 'q', List, Files, Last));
  finally
    RemoveTree(Outside);
  end;
  {$ENDIF}
  { A file past its share of the budget (the whole of it, for one file
    that is there) is cut at a line end before it is numbered: its first
    80000 bytes end in line 3119. }
  Big := '';
  for i := 1 to 10000 do
    Big := Big + 'line ' + IntToStr(i) + ' of the big file' + #10;
  Stream := TFileStream.Create(IncludeTrailingPathDelimiter(FDir) + 'big.txt', fmCreate);
  try
    Stream.WriteBuffer(Big[1], Length(Big));
  finally
    Stream.Free;
  end;
  SetLength(Files, 2);
  Files[0].Path := 'big.txt';
  Files[1].Path := 'missing.txt';
  Text := FindLinesInput(FDir, 'q', List, Files, Last);
  AssertTrue('the lines within the budget; a missing file takes no share of it',
    Pos(#10'3119: line 3119 of', Text) > 0);
  AssertEquals('none past it', 0, Pos(#10'3120: ', Text));
  AssertTrue('says how much is cut', Pos(Format('[The file is cut here: %d of its %d ' +
    'bytes are left out.]', [Length(Big) - Pos('line 3120 of', Big) + 1, Length(Big)]),
    Text) > 0);
  { One line longer than the share is cut where the share ends, not
    left out whole. }
  WriteFile('long.txt', StringOfChar('x', MessageDiffKeep + 100));
  Files[0].Path := 'long.txt';
  Text := FindLinesInput(FDir, 'q', List, Files, Last);
  AssertTrue('the share of the line', Pos('1: ' + StringOfChar('x', MessageDiffKeep) +
    #10'[The file is cut here: ', Text) > 0);
end;

procedure TAiTest.TestMergeFoundLines;
var
  Files, Lines: TGittanFoundFiles;
begin
  SetLength(Files, 2);
  Files[0].Path := 'a.pas';
  Files[0].Why := 'the parser';
  Files[1].Path := 'b.pas';
  Files[1].Why := 'its tests';
  SetLength(Lines, 2);
  Lines[0].Path := 'b.pas';
  Lines[0].Line := 7;
  Lines[1].Path := 'a.pas';
  Lines[1].Line := 42;
  Lines[1].Why := 'ParseIt';
  MergeFoundLines(Files, Lines, [50, 7]);
  AssertEquals('the first answer''s order', 'a.pas', Files[0].Path);
  AssertEquals(42, Files[0].Line);
  AssertEquals('a why given replaces', 'ParseIt', Files[0].Why);
  AssertEquals(7, Files[1].Line);
  AssertEquals('a why not given stays', 'its tests', Files[1].Why);
  Lines[0].Line := 8;
  MergeFoundLines(Files, Lines, [50, 7]);
  AssertEquals('a line past those given is none', 0, Files[1].Line);
  MergeFoundLines(Files, Lines, [50]);
  AssertEquals('nor one of a file not given', 0, Files[1].Line);
  SetLength(Lines, 0);
  MergeFoundLines(Files, Lines, [50, 7]);
  AssertEquals('a file not named again gets 0', 0, Files[0].Line);
end;

{ A model that cannot read files names the files from the list, then
  gets their text and gives the lines. }
procedure TAiTest.TestFindJobRounds;
var
  Job: TGittanFindJob;
begin
  WriteFile('a.pas', 'one'#10'two'#10'three');
  WriteFile('b.pas', 'four');
  TFakeAI.Reset;
  TFakeAI.Answers := ['[{"path":"a.pas","why":"the parser"},{"path":"b.pas","line":9}]',
    '[{"path":"a.pas","line":2,"why":"two"}]'];
  Job := RunFind('the parser');
  try
    AssertEquals(1, FDone);
    AssertTrue(Job.Error, Job.Ok);
    AssertEquals('two rounds', 2, Length(TFakeAI.Tasks));
    AssertTrue(TFakeAI.Tasks[0] = atFind);
    AssertTrue('the first gets the list', Pos('a.pas'#10'b.pas', TFakeAI.Inputs[0]) > 0);
    AssertTrue(TFakeAI.Tasks[1] = atLocate);
    AssertTrue('the second gets the text', Pos('File: a.pas' + LineEnding + '1: one'#10,
      TFakeAI.Inputs[1]) > 0);
    AssertTrue(Pos('File: b.pas', TFakeAI.Inputs[1]) > 0);
    AssertEquals(2, Length(Job.Files));
    AssertEquals('a.pas', Job.Files[0].Path);
    AssertEquals(2, Job.Files[0].Line);
    AssertEquals('two', Job.Files[0].Why);
    AssertEquals('a line guessed from the path is dropped', 0, Job.Files[1].Line);
  finally
    Job.Free;
  end;
end;

{ A second answer that fails leaves the first's files, without lines. }
procedure TAiTest.TestFindJobSecondFails;
var
  Job: TGittanFindJob;
begin
  WriteFile('a.pas', 'one');
  TFakeAI.Reset;
  TFakeAI.Answers := ['[{"path":"a.pas","why":"the parser"}]'];
  Job := RunFind('the parser');
  try
    AssertEquals(1, FDone);
    AssertTrue(Job.Error, Job.Ok);
    AssertEquals(2, Length(TFakeAI.Tasks));
    AssertEquals(1, Length(Job.Files));
    AssertEquals(0, Job.Files[0].Line);
    AssertEquals('the parser', Job.Files[0].Why);
    AssertEquals('', Job.Error);
  finally
    Job.Free;
  end;
end;

{ A tool that reads files gets the question alone, and no second round. }
procedure TAiTest.TestFindJobTool;
var
  Job: TGittanFindJob;
begin
  WriteFile('a.pas', 'one');
  TFakeAI.Reset;
  TFakeAI.Reads := True;
  TFakeAI.Answers := ['[{"path":"a.pas","line":1}]'];
  Job := RunFind('the parser');
  try
    AssertEquals(1, FDone);
    AssertTrue(Job.Ok);
    AssertEquals('one round', 1, Length(TFakeAI.Tasks));
    AssertEquals('the question alone', 'the parser', TFakeAI.Inputs[0]);
    AssertEquals(1, Job.Files[0].Line);
  finally
    Job.Free;
  end;
end;

{ A job stopped during the second round ends without a word. }
procedure TAiTest.TestFindJobStopped;
var
  AI: TGittanAI;
  Job: TGittanFindJob;
  Waited: integer;
begin
  WriteFile('a.pas', 'one');
  TFakeAI.Reset;
  TFakeAI.HoldLocate := True;
  TFakeAI.Answers := ['[{"path":"a.pas"}]', '[{"path":"a.pas","line":1}]'];
  AI := TFakeAI.Create('', '', 'fake');
  try
    Job := TGittanFindJob.Create(FDir, AI, 'the parser');
  finally
    AI.Free;
  end;
  try
    Job.OnDone := @JobDone;
    FDone := 0;
    Job.Start;
    Waited := 0;
    while (Length(TFakeAI.Tasks) < 2) and (Waited < 500) do
    begin
      Sleep(10);
      Inc(Waited);
    end;
    AssertEquals('reached the second round', 2, Length(TFakeAI.Tasks));
    Job.Stop(True);
    CheckSynchronize(0);
    AssertTrue('the agent was told', TFakeAI.Cancelled);
    AssertEquals('no word', 0, FDone);
  finally
    Job.Free;
  end;
end;

procedure TAiTest.TestParseResolution;
var
  Lines: TStringArray;
  Why: string;
begin
  AssertTrue(ParseResolution('Here it is:'#10'<resolved>'#10'  a := 1;'#10'  b := 2;'#10 +
    '</resolved>'#10'<why>Kept both</why>', Lines, Why));
  AssertEquals(2, Length(Lines));
  AssertEquals('  a := 1;', Lines[0]);
  AssertEquals('  b := 2;', Lines[1]);
  AssertEquals('Kept both', Why);
  AssertTrue('CRLF and a fence', ParseResolution('<RESOLVED>'#13#10'```pascal'#13#10'x'#13#10 +
    '```'#13#10'</Resolved>', Lines, Why));
  AssertEquals(1, Length(Lines));
  AssertEquals('x', Lines[0]);
  AssertEquals('no why', '', Why);
  AssertTrue('nothing is an answer', ParseResolution('<resolved>'#10'</resolved>', Lines, Why));
  AssertEquals(0, Length(Lines));
  AssertTrue('a blank line at the end is kept', ParseResolution('<resolved>'#10'x'#10#10 +
    '</resolved>', Lines, Why));
  AssertEquals(2, Length(Lines));
  AssertEquals('', Lines[1]);
  AssertTrue('the why on one line', ParseResolution('<resolved>'#10'x'#10'</resolved>' +
    '<why>one'#10'two</why>', Lines, Why));
  AssertEquals('one two', Why);
  AssertFalse('no tags', ParseResolution('x := 1;', Lines, Why));
  AssertFalse('markers left', ParseResolution('<resolved>'#10'<<<<<<< HEAD'#10'x'#10 +
    '=======' + #10'y'#10'>>>>>>> other'#10'</resolved>', Lines, Why));
  AssertEquals(0, Length(Lines));
  AssertFalse('a separator left', ParseResolution('<resolved>'#10'x'#10'=======' + #10 +
    'y'#10'</resolved>', Lines, Why));
  AssertFalse('a base marker left', ParseResolution('<resolved>'#10'||||||| base'#10 +
    'x'#10'</resolved>', Lines, Why));
  AssertTrue('a longer underline is text', ParseResolution('<resolved>'#10'Title'#10 +
    '========'#10'</resolved>', Lines, Why));
end;

{ A merge that conflicts in a.txt, and its conflict as the frame takes
  it: the lines from the "<<<<<<<" to the ">>>>>>>". }
function TAiTest.MakeConflict: TGittanDiscard;
var
  Lines: TStringList;
  Output, Error: string;
  i: integer;
begin
  WriteFile('a.txt', 'one'#10'two'#10'three'#10'four');
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'Add a']);
  Git(['checkout', '-q', '-b', 'other']);
  WriteFile('a.txt', 'one'#10'two theirs'#10'three'#10'four');
  Git(['commit', '-q', '-am', 'Theirs changes two']);
  Git(['checkout', '-q', '-']);
  WriteFile('a.txt', 'one'#10'two mine'#10'three'#10'four');
  Git(['commit', '-q', '-am', 'Mine changes two']);
  AssertFalse('the merge conflicts', RunGitIn(FDir, ['merge', '-q', 'other'], Output, Error));
  Result := Default(TGittanDiscard);
  Result.FileName := IncludeTrailingPathDelimiter(FDir) + 'a.txt';
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(Result.FileName);
    for i := 0 to Lines.Count - 1 do
    begin
      if Copy(Lines[i], 1, 7) = '<<<<<<<' then
        Result.Line := i + 1;
      if Result.Line > 0 then
      begin
        SetLength(Result.NewLines, Length(Result.NewLines) + 1);
        Result.NewLines[High(Result.NewLines)] := Lines[i];
        if Copy(Lines[i], 1, 7) = '>>>>>>>' then
          Break;
      end;
    end;
  finally
    Lines.Free;
  end;
  AssertEquals('the conflict is at line 2', 2, Result.Line);
end;

procedure TAiTest.TestConflictInput;
var
  Block: TGittanDiscard;
  Text: string;
begin
  Block := MakeConflict;
  Text := ConflictInput(FDir, 'a.txt', 'merging', False, Block);
  AssertTrue('the file', Pos('The file: a.txt', Text) > 0);
  AssertTrue('what git does', Pos('Git is merging', Text) > 0);
  AssertTrue('mine is <<<<<<<', Pos('"<<<<<<<" side is the user''s own', Text) > 0);
  AssertTrue('our commits', Pos('Mine changes two', Text) > 0);
  AssertTrue('their commits', Pos('Theirs changes two', Text) > 0);
  AssertEquals('a merge head is not the change', 0, Pos('The commit being applied', Text));
  AssertTrue('the line before', Pos('before the conflict:' + LineEnding + 'one' +
    LineEnding, Text) > 0);
  AssertTrue('the conflict', Pos('two mine' + LineEnding + '=======' + LineEnding +
    'two theirs', Text) > 0);
  AssertTrue('the lines after', Pos('after the conflict:' + LineEnding + 'three' +
    LineEnding + 'four' + LineEnding, Text) > 0);
  Text := ConflictInput(FDir, 'a.txt', 'rebasing', True, Block);
  AssertTrue('mine is >>>>>>> in a rebase', Pos('">>>>>>>" side is the user''s own', Text) > 0);
end;

procedure TAiTest.TestConflictJob;
var
  AI: TGittanAI;
  Job: TGittanConflictJob;
begin
  TFakeAI.Reset;
  TFakeAI.Answers := ['<resolved>'#10'two mine and theirs'#10'</resolved>'#10 +
    '<why>Both changes kept.</why>'];
  AI := TFakeAI.Create('', '', 'fake');
  try
    Job := TGittanConflictJob.Create(FDir, AI, 'a.txt', 'merging', False, MakeConflict);
  finally
    AI.Free;
  end;
  try
    Job.OnDone := @JobDone;
    FDone := 0;
    Job.Start;
    Job.WaitFor;
    CheckSynchronize(0);
    AssertEquals(1, FDone);
    AssertTrue(Job.Error, Job.Ok);
    AssertTrue(TFakeAI.Tasks[0] = atResolve);
    AssertEquals(1, Length(Job.Block.OldLines));
    AssertEquals('two mine and theirs', Job.Block.OldLines[0]);
    AssertEquals('the conflict is kept', 5, Length(Job.Block.NewLines));
    AssertEquals('Both changes kept.', Job.Why);
  finally
    Job.Free;
  end;
end;

{ The summary adds a file's blocks up wherever they stand, names a file
  as the list of names does, and calls a file with no lines none. }
procedure TAiTest.TestSplitSummary;
var
  C: TGittanChanges;
  Text, Error: string;
begin
  C := nil;
  Insert(FileChangesOf('a.txt', nil, False, 2, 1)[0], C, 0);
  Insert(FileChangesOf('two'#10'lines.txt', nil, False, 1, 0)[0], C, 1);
  Insert(FileChangesOf('a.txt', nil, False, 3, 0)[0], C, 2);
  Insert(FileChangesOf('run.sh', nil, False, 0, 0)[0], C, 3);
  AssertTrue(SplitInput(FDir, C, Text, Error));
  AssertTrue(Text, Pos(' a.txt | +5 -1' + LineEnding + ' "two\nlines.txt" | +1 -0' +
    LineEnding + ' run.sh | no lines' + LineEnding, Text) > 0);
end;

procedure TAiTest.TestSplitJob;
var
  AI: TGittanAI;
  Job: TGittanSplitJob;
  Repo: TGittanRepo;
  Lines: TStringList;
  Parts: TGittanChanges;
  {$IFDEF UNIX}
  Outside: string;
  {$ENDIF}
begin
  WriteFile('a.txt', 'one'#10'2'#10'3'#10'4'#10'5'#10'6'#10'7'#10'8'#10'nine'#10);
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'Add a']);
  WriteFile('a.txt', 'one changed'#10'2'#10'3'#10'4'#10'5'#10'6'#10'7'#10'8'#10'nine too'#10);
  WriteFile('b.txt', 'new');
  { A link to a file outside the repository: the agent is shown where
    it leads, as git keeps it, never what the file there says. }
  {$IFDEF UNIX}
  Outside := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'gittan-split-outside-' +
    IntToStr(GetProcessID) + '.txt';
  {$ENDIF}
  TFakeAI.Reset;
  TFakeAI.Answers := ['[{"changes": ["b.txt", "a.txt#2"], "message": "```\nAdd b\n```"}, ' +
    '{"changes": ["a.txt#1", "link.txt"], "message": "Change a"}]'];
  AI := TFakeAI.Create('', '', 'fake');
  Repo := TGittanRepo.Create;
  Lines := TStringList.Create;
  Job := nil;
  { The file outside goes when the setup fails too: TearDown removes
    only FDir. }
  try
    try
      {$IFDEF UNIX}
      with TStringList.Create do
        try
          Text := 'not for the agent';
          SaveToFile(Outside);
        finally
          Free;
        end;
      AssertEquals(0, fpSymlink(PChar(Outside), PChar(IncludeTrailingPathDelimiter(FDir) +
        'link.txt')));
      {$ENDIF}
      AssertTrue(Repo.Open(FDir));
      AssertTrue(Repo.FileChanges('a.txt', Lines));
      Parts := FileChangesOf('a.txt', Lines, True, 2, 2);
      AssertEquals(2, Length(Parts));
      AssertTrue(Repo.FileChanges('b.txt', Lines));
      Insert(FileChangesOf('b.txt', Lines, False, 1, 0)[0], Parts, 2);
      {$IFDEF UNIX}
      AssertTrue(Repo.FileChanges('link.txt', Lines));
      AssertEquals(1, Lines.Count);
      AssertEquals('+' + Outside, Lines[0]);
      Insert(FileChangesOf('link.txt', Lines, False, 1, 0)[0], Parts, 3);
      {$ENDIF}
      Job := TGittanSplitJob.Create(FDir, AI, Parts);
    finally
      Lines.Free;
      Repo.Free;
      AI.Free;
    end;
  except
    {$IFDEF UNIX}
    DeleteFile(Outside);
    {$ENDIF}
    raise;
  end;
  try
    Job.OnDone := @JobDone;
    FDone := 0;
    Job.Start;
    Job.WaitFor;
    CheckSynchronize(0);
    AssertEquals(1, FDone);
    AssertTrue(Job.Error, Job.Ok);
    AssertTrue(TFakeAI.Tasks[0] = atSplit);
    AssertTrue('the summary, from the changes', Pos(' a.txt | +2 -2' + LineEnding +
      ' b.txt | +1 -0' + LineEnding, TFakeAI.Inputs[0]) > 0);
    AssertTrue('a block under its name', Pos('=== a.txt#1' + LineEnding + '@@ line 1 @@'#10 +
      '-one'#10'+one changed', TFakeAI.Inputs[0]) > 0);
    AssertTrue('the untracked file', Pos('+new', TFakeAI.Inputs[0]) > 0);
    {$IFDEF UNIX}
    AssertTrue('the link', Pos('=== link.txt' + LineEnding, TFakeAI.Inputs[0]) > 0);
    AssertEquals('not what it leads to', 0, Pos('not for the agent', TFakeAI.Inputs[0]));
    {$ENDIF}
    AssertTrue('the names', Pos('The names:' + LineEnding + 'a.txt#1' + LineEnding +
      'a.txt#2' + LineEnding + 'b.txt', TFakeAI.Inputs[0]) > 0);
    AssertEquals(2, Length(Job.Plan));
    AssertEquals(2, Length(Job.Plan[0].Changes));
    AssertEquals('a block of a.txt with b.txt', 2, Job.Plan[0].Changes[0].Block);
    AssertEquals('b.txt', Job.Plan[0].Changes[1].Path);
    AssertEquals('the fence cleaned', 'Add b', Job.Plan[0].Message);
    AssertEquals('Change a', Job.Plan[1].Message);
    AssertEquals(1, Job.Plan[1].Changes[0].Block);
  finally
    Job.Free;
    {$IFDEF UNIX}
    DeleteFile(Outside);
    {$ENDIF}
  end;
end;

procedure TAiTest.TestParseFixEdits;
var
  Edits: TGittanFixEdits;
  Why: string;
begin
  AssertTrue(ParseFixEdits('<find>'#10'  if a then'#10'</find>'#10'<replace>'#10 +
    '  if a and b then'#10'</replace>'#10'<FIND>'#13#10'x;'#13#10'</FIND>'#13#10 +
    '<replace>'#13#10'</replace>'#10'<why>Checks b too.</why>', Edits, Why));
  AssertEquals(2, Length(Edits));
  AssertEquals('  if a then', Edits[0].Find[0]);
  AssertEquals('  if a and b then', Edits[0].Replace[0]);
  AssertEquals('x;', Edits[1].Find[0]);
  AssertEquals('a line dropped', 0, Length(Edits[1].Replace));
  AssertEquals('Checks b too.', Why);
  AssertTrue('no change needed', ParseFixEdits('<why>The finding is wrong.</why>', Edits, Why));
  AssertEquals(0, Length(Edits));
  AssertEquals('The finding is wrong.', Why);
  AssertFalse('neither', ParseFixEdits('I would change line 3.', Edits, Why));
  AssertFalse('a find without a replace', ParseFixEdits('<find>'#10'x'#10'</find>', Edits, Why));
  AssertFalse('an empty find', ParseFixEdits('<find>'#10'</find><replace>'#10'y'#10 +
    '</replace>', Edits, Why));
end;

procedure TAiTest.TestApplyFixEdits;
var
  Lines, New: TStringArray;
  Edits: TGittanFixEdits;
  Error: string;
begin
  Lines := ['begin', '  a := 1;', '  b := 2;  ', '  a := 1;', 'end'];
  SetLength(Edits, 1);
  Edits[0].Find := ['  b := 2;  '];
  Edits[0].Replace := ['  b := 3;', '  c := 4;'];
  AssertTrue(Error, ApplyFixEdits(Lines, Edits, New, Error));
  AssertEquals(6, Length(New));
  AssertEquals('  b := 3;', New[2]);
  AssertEquals('  c := 4;', New[3]);
  AssertEquals('the lines given are left', '  b := 2;  ', Lines[2]);
  Edits[0].Find := ['  b := 2;'];
  AssertTrue('spaces at the end ignored', ApplyFixEdits(Lines, Edits, New, Error));
  Edits[0].Find := ['3:   b := 2;', '4:   a := 1;'];
  Edits[0].Replace := [];
  AssertTrue('numbers copied', ApplyFixEdits(Lines, Edits, New, Error));
  AssertEquals(3, Length(New));
  AssertEquals('end', New[2]);
  { The replacement numbered too: the numbers are not written. }
  Edits[0].Find := ['3:   b := 2;', '4:'];
  Edits[0].Replace := ['3:   b := 5;'];
  Lines := ['begin', '  a := 1;', '  b := 2;', '', 'end'];
  AssertTrue(Error, ApplyFixEdits(Lines, Edits, New, Error));
  AssertEquals(4, Length(New));
  AssertEquals('  b := 5;', New[2]);
  { A replacement whose lines merely start with a number and a colon,
    not where the find's numbers start, is the code itself: a case label. }
  Edits[0].Find := ['3:   b := 2;'];
  Edits[0].Replace := ['1: x := 2;'];
  AssertTrue(Error, ApplyFixEdits(Lines, Edits, New, Error));
  AssertEquals('the label kept', '1: x := 2;', New[2]);
  { Numbers that do not count up are not FixInput's. }
  Edits[0].Find := ['3:   b := 2;', '7:'];
  AssertFalse('not numbered lines', ApplyFixEdits(Lines, Edits, New, Error));
  Lines := ['begin', '  a := 1;', '  b := 2;  ', '  a := 1;', 'end'];
  Edits[0].Find := ['  a := 1;'];
  AssertFalse('twice', ApplyFixEdits(Lines, Edits, New, Error));
  AssertTrue(Error, Pos('2 times', Error) > 0);
  Edits[0].Find := ['  z := 1;'];
  AssertFalse('nowhere', ApplyFixEdits(Lines, Edits, New, Error));
  AssertEquals(0, Length(New));
  { An edit sees the lines the one before it left. }
  SetLength(Edits, 2);
  Edits[0].Find := ['begin'];
  Edits[0].Replace := ['begin', '  z := 0;'];
  Edits[1].Find := ['  z := 0;'];
  Edits[1].Replace := ['  z := 9;'];
  AssertTrue(Error, ApplyFixEdits(Lines, Edits, New, Error));
  AssertEquals('  z := 9;', New[1]);
end;

{ A file too long for the budget gives the lines round the finding's,
  with notes for those left out; a short one comes whole. }
procedure TAiTest.TestFixInputWindow;
var
  Finding: TGittanReviewThread;
  Lines: TStringArray;
  Text: string;
  i: integer;
begin
  Finding := Default(TGittanReviewThread);
  Finding.Path := 'big.txt';
  Finding.Line := 15000;
  SetLength(Lines, 20000);
  for i := 0 to High(Lines) do
    Lines[i] := 'line number ' + IntToStr(i + 1);
  Text := FixInput(FDir, '', Finding, Lines);
  AssertTrue('within the budget', Length(Text) <= MessageDiffKeep);
  AssertTrue('the finding''s line', Pos(#10'15000: line number 15000'#10, Text) > 0);
  AssertTrue('the start left out', Pos('[Lines 1 to ', Text) > 0);
  AssertTrue('the end left out', Pos(' to 20000 are left out.]', Text) > 0);
  { A line below too long for the budget does not stop the lines above. }
  Lines[15000] := StringOfChar('x', MessageDiffKeep);
  Text := FixInput(FDir, '', Finding, Lines);
  AssertTrue('the lines above still come', Pos(#10'14990: line number 14990'#10, Text) > 0);
  AssertEquals('the long line left out', 0, Pos('xxxx', Text));
  Lines[15000] := 'line number 15001';
  SetLength(Lines, 3);
  Finding.Line := 2;
  Text := FixInput(FDir, '', Finding, Lines);
  AssertTrue(Pos(#10'1: line number 1'#10, Text) > 0);
  AssertEquals('nothing left out', 0, Pos('left out', Text));
end;

procedure TAiTest.TestFixBlock;
var
  B: TGittanDiscard;
  Error: string;
  L: TStringList;
begin
  B := FixBlock('f', ['a', 'b', 'c', 'd'], ['a', 'x', 'y', 'd']);
  AssertEquals(2, B.Line);
  AssertEquals(2, Length(B.NewLines));
  AssertEquals('b', B.NewLines[0]);
  AssertEquals('x', B.OldLines[0]);
  { An insert keeps the line before it, or after it at the top. }
  B := FixBlock('f', ['a', 'b'], ['a', 'n', 'b']);
  AssertEquals('an insert', 1, B.Line);
  AssertEquals(1, Length(B.NewLines));
  AssertEquals('a', B.NewLines[0]);
  AssertEquals(2, Length(B.OldLines));
  AssertEquals('n', B.OldLines[1]);
  B := FixBlock('f', ['a'], ['n', 'a']);
  AssertEquals('an insert at the top', 1, B.Line);
  AssertEquals('a', B.NewLines[0]);
  AssertEquals('n', B.OldLines[0]);
  AssertEquals('a', B.OldLines[1]);
  B := FixBlock('f', [], ['n']);
  AssertEquals('into an empty file', 0, Length(B.NewLines));
  B := FixBlock('f', ['a', 'b'], ['a', 'b']);
  AssertEquals('no change', 0, Length(B.NewLines) + Length(B.OldLines));
  { Written and undone as a discard. }
  WriteFile('f.txt', 'a'#10'b'#10'c');
  B := FixBlock(IncludeTrailingPathDelimiter(FDir) + 'f.txt', ['a', 'b', 'c'], ['a', 'B', 'c']);
  AssertTrue(Error, DiscardBlock(B, Error));
  L := TStringList.Create;
  try
    L.LoadFromFile(B.FileName);
    AssertEquals('B', L[1]);
    AssertTrue(Error, DiscardBlock(Swapped(B), Error));
    L.LoadFromFile(B.FileName);
    AssertEquals('b', L[1]);
    { An insert into a file changed where it goes is refused. }
    B := FixBlock(B.FileName, ['a', 'b', 'c'], ['a', 'n', 'b', 'c']);
    WriteFile('f.txt', 'z'#10'b'#10'c');
    AssertFalse('stale insert', DiscardBlock(B, Error));
  finally
    L.Free;
  end;
end;

procedure TAiTest.TestFixJob;
var
  AI: TGittanAI;
  Job: TGittanFixJob;
  Finding: TGittanReviewThread;
begin
  WriteFile('a.pas', 'one'#10'two'#10'three');
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'Add a']);
  WriteFile('a.pas', 'one'#10'two changed'#10'three');
  Finding := Default(TGittanReviewThread);
  Finding.Path := 'a.pas';
  Finding.Line := 2;
  Finding.Severity := 'bug';
  SetLength(Finding.Comments, 1);
  Finding.Comments[0].Body := 'Two is wrong.';
  TFakeAI.Reset;
  TFakeAI.Answers := ['<find>'#10'two changed'#10'</find>'#10'<replace>'#10'two fixed'#10 +
    '</replace>'#10'<why>Fixed two.</why>'];
  AI := TFakeAI.Create('', '', 'fake');
  try
    Job := TGittanFixJob.Create(FDir, AI, '', Finding);
  finally
    AI.Free;
  end;
  try
    Job.OnDone := @JobDone;
    FDone := 0;
    Job.Start;
    Job.WaitFor;
    CheckSynchronize(0);
    AssertEquals(1, FDone);
    AssertTrue(Job.Error, Job.Ok);
    AssertTrue(TFakeAI.Tasks[0] = atFix);
    AssertTrue('the finding', Pos('on line 2 of a.pas, a bug:', TFakeAI.Inputs[0]) > 0);
    AssertTrue('the body', Pos('Two is wrong.', TFakeAI.Inputs[0]) > 0);
    AssertTrue('the diff', Pos('+two changed', TFakeAI.Inputs[0]) > 0);
    AssertTrue('the file numbered', Pos('2: two changed', TFakeAI.Inputs[0]) > 0);
    AssertTrue(Job.Changed);
    AssertEquals(2, Job.Block.Line);
    AssertEquals('two changed', Job.Block.NewLines[0]);
    AssertEquals('two fixed', Job.Block.OldLines[0]);
    AssertEquals('Fixed two.', Job.Why);
  finally
    Job.Free;
  end;
end;

procedure TAiTest.TestWhyInput;
var
  Text, Error: string;
begin
  WriteFile('a.pas', 'one'#10'two'#10'three');
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'Add a']);
  WriteFile('a.pas', 'one'#10'two, because of the bug'#10'three');
  Git(['commit', '-q', '-am', 'Fix two'#10#10'Two was wrong.']);
  WriteFile('a.pas', 'one changed'#10'two, because of the bug'#10'three');
  Git(['commit', '-q', '-am', 'Change one']);
  AssertTrue(Error, WhyInput(FDir, 'a.pas', 'HEAD', 2, 2, Text, Error));
  AssertTrue('the line', Pos('The lines 2 to 2 of a.pas:' + LineEnding +
    'two, because of the bug' + LineEnding, Text) > 0);
  AssertTrue('the commit that changed it, its body too', Pos('Two was wrong.', Text) > 0);
  AssertTrue('its diff', Pos('+two, because of the bug', Text) > 0);
  AssertTrue('the first', Pos('Add a', Text) > 0);
  AssertEquals('a commit that did not touch it', 0, Pos('Change one', Text));
  AssertFalse('a file git does not have', WhyInput(FDir, 'b.pas', 'HEAD', 1, 1, Text, Error));
end;

procedure TAiTest.TestWhyJob;
var
  AI: TGittanAI;
  Job: TGittanWhyJob;
begin
  WriteFile('a.pas', 'one'#10'two');
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'Add a']);
  TFakeAI.Reset;
  TFakeAI.Answers := [#10'It came in with **abc1234**.'#13#10#10];
  AI := TFakeAI.Create('', '', 'fake');
  try
    Job := TGittanWhyJob.Create(FDir, AI, 'a.pas', 'HEAD', 1, 2);
  finally
    AI.Free;
  end;
  try
    Job.OnDone := @JobDone;
    FDone := 0;
    Job.Start;
    Job.WaitFor;
    CheckSynchronize(0);
    AssertEquals(1, FDone);
    AssertTrue(Job.Error, Job.Ok);
    AssertTrue(TFakeAI.Tasks[0] = atWhy);
    AssertTrue(Pos('Add a', TFakeAI.Inputs[0]) > 0);
    AssertEquals('It came in with **abc1234**.', Job.Text);
  finally
    Job.Free;
  end;
end;

procedure TAiTest.TestSummaryInput;
var
  Text, Error: string;
  Paths: TStringList;
begin
  WriteFile('a.pas', 'one');
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'Add a']);
  Git(['tag', 'start']);
  WriteFile('a.pas', 'two');
  Git(['commit', '-q', '-am', 'Change a'#10#10'One was wrong.']);
  WriteFile('b.pas', 'new');
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'Add b']);
  Paths := TStringList.Create;
  try
    AssertTrue(Error, SummaryInput(FDir, '', False, Paths, Text, Error));
    AssertEquals('nothing against HEAD', '', Text);

    { The work tree against a commit: the commits since, and the diff
      with what is not committed. }
    WriteFile('c.pas', 'untracked');
    Paths.Add('a.pas');
    Paths.Add('b.pas');
    Paths.Add('c.pas');
    AssertTrue(Error, SummaryInput(FDir, 'start', False, Paths, Text, Error));
    AssertTrue('the range', Pos('git log start..HEAD', Text) > 0);
    AssertTrue('a commit, its body too', Pos('One was wrong.', Text) > 0);
    AssertTrue('the newest', Pos('Add b', Text) > 0);
    AssertEquals('the base itself', 0, Pos('Add a' + LineEnding, Text));
    AssertTrue('the diff', Pos('+two', Text) > 0);
    AssertTrue('an untracked file', Pos('+untracked', Text) > 0);
    AssertEquals('no line numbers', 0, Pos('N1 +two', Text));

    { A range is diffed as it is; three dots list the commits of two. }
    AssertTrue(Error, SummaryInput(FDir, 'start...HEAD~1', True, Paths, Text, Error));
    AssertTrue('the range', Pos('git log start..HEAD~1', Text) > 0);
    AssertTrue(Pos('Change a', Text) > 0);
    AssertEquals('past the range', 0, Pos('Add b', Text));
    AssertEquals('the work tree', 0, Pos('untracked', Text));

    { Against HEAD there are no commits, only what is not committed. }
    AssertTrue(Error, SummaryInput(FDir, '', False, Paths, Text, Error));
    AssertEquals(0, Pos('The commits', Text));
    AssertTrue(Pos('+untracked', Text) > 0);

    { A base with commits HEAD lacks: the diff undoes them, which the
      agent is told. }
    AssertEquals('none behind', 0, Pos('Note:', Text));
    Git(['branch', 'ahead']);
    Git(['reset', '-q', '--hard', 'start']);
    Paths.Clear;
    Paths.Add('a.pas');
    AssertTrue(Error, SummaryInput(FDir, 'ahead', False, Paths, Text, Error));
    AssertTrue('the note', Pos('Note: ahead has 2 commit(s) that HEAD does not have', Text) > 0);
    AssertTrue(Error, SummaryInput(FDir, 'ahead..start', True, Paths, Text, Error));
    AssertTrue('a range', Pos('Note: ahead has 2 commit(s) that start does not have', Text) > 0);
    AssertTrue(Error, SummaryInput(FDir, 'ahead...start', True, Paths, Text, Error));
    AssertEquals('three dots', 0, Pos('Note:', Text));

    AssertFalse('a base git does not have', SummaryInput(FDir, 'nowhere', False, Paths,
      Text, Error));
  finally
    Paths.Free;
  end;
end;

procedure TAiTest.TestSummaryJob;
var
  AI: TGittanAI;
  Job: TGittanSummaryJob;
  Paths: TStringList;
begin
  WriteFile('a.pas', 'one');
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'Add a']);
  WriteFile('a.pas', 'two');
  Git(['commit', '-q', '-am', 'Change a']);
  TFakeAI.Reset;
  TFakeAI.Answers := [#10'One **fix**.'#13#10#13#10'- `a.pas` says two'#10];
  AI := TFakeAI.Create('', '', 'fake');
  Paths := TStringList.Create;
  try
    Job := TGittanSummaryJob.Create(FDir, AI, 'HEAD~1', False, Paths);
  finally
    Paths.Free;
    AI.Free;
  end;
  try
    Job.OnDone := @JobDone;
    FDone := 0;
    Job.Start;
    Job.WaitFor;
    CheckSynchronize(0);
    AssertEquals(1, FDone);
    AssertTrue(Job.Error, Job.Ok);
    AssertTrue(TFakeAI.Tasks[0] = atSummary);
    AssertTrue(Pos('Change a', TFakeAI.Inputs[0]) > 0);
    AssertEquals('One **fix**.'#10#10'- `a.pas` says two', Job.Text);
  finally
    Job.Free;
  end;

  { Nothing compared is said without asking the agent. }
  TFakeAI.Reset;
  AI := TFakeAI.Create('', '', 'fake');
  Paths := TStringList.Create;
  try
    Job := TGittanSummaryJob.Create(FDir, AI, '', False, Paths);
  finally
    Paths.Free;
    AI.Free;
  end;
  try
    Job.OnDone := @JobDone;
    FDone := 0;
    Job.Start;
    Job.WaitFor;
    CheckSynchronize(0);
    AssertFalse(Job.Ok);
    AssertEquals(rsNothingToSummarize, Job.Error);
    AssertEquals(0, Length(TFakeAI.Tasks));
  finally
    Job.Free;
  end;
end;

procedure TAiTest.TestLinkCommits;
var
  Full, Short, Url, Text, Error: string;
begin
  WriteFile('a.pas', 'one');
  Git(['add', '.']);
  Git(['commit', '-q', '-m', 'Add a']);
  AssertTrue(RunGitIn(FDir, ['rev-parse', 'HEAD'], Full, Error));
  Full := Trim(Full);
  Short := Copy(Full, 1, 7);
  Url := CommitLinkScheme + Full;
  AssertEquals('a word', 'Fixed in [' + Short + '](' + Url + ').',
    LinkCommits(FDir, 'Fixed in ' + Short + '.'));
  AssertEquals('a code span', '- [`' + Short + '`](' + Url + ') adds a',
    LinkCommits(FDir, '- `' + Short + '` adds a'));
  AssertEquals('the full hash', '(**[' + Full + '](' + Url + ')**)',
    LinkCommits(FDir, '(**' + Full + '**)'));
  Text := 'see 1234567 and deadbee and `' + Short + ' more` and x' + Short + ' and ' +
    Short + 'x and src/' + Short + ' and ' + Short + '/a and v1.' + Short;
  AssertEquals('no commit, or not by itself', Text, LinkCommits(FDir, Text));
  Text := '[' + Short + '](https://example.com/' + Short + ') <https://x/' + Short +
    '> <a href="' + Short + '">';
  AssertEquals('links and tags', Text, LinkCommits(FDir, Text));
  Text := 'a'#10'```'#10 + Short + #10'```'#10 + Short;
  AssertEquals('fenced code', 'a'#10'```'#10 + Short + #10'```'#10'[' + Short + '](' +
    Url + ')', LinkCommits(FDir, Text));
  AssertEquals('ABCDEF1 is not lowercase', 'ABCDEF1', LinkCommits(FDir, 'ABCDEF1'));
end;

initialization
  RegisterTest(TAiTest);
end.
