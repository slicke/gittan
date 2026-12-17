{ ---------------------------------------------------------------------------
  The Commands page
  ---------------------------------------------------------------------------
  The repository's own commands (gittan.repocommands: .gittan/commands.toml
  and the .toml files of .gittan/commands,
  the scripts of package.json, the targets of a Makefile) as tiles on a
  page in the box (gittan.commandpage), opened from the sidebar's
  Commands row, View > Commands (Cmd+4) and, on macOS, a click on
  "Gittan" in the toolbar. A tile runs its command in a TGittanCommandJob
  through the shell in the root, one at a time, its output drawn by the
  page's console as it comes; a command marked for the terminal opens in
  one instead. A key the file gives a command runs it from any view with
  Ctrl+Cmd (Ctrl+Alt elsewhere), once the file is trusted: a committed
  file could make a key run anything, so its commands wait for Trust
  Commands on the page, and the settings keep the hash of the text
  trusted per root. See spec/repo-commands.md. }

procedure TRepoFrame.SetupCommandPage;
begin
  FCommandPage := TGittanCommandPage.Create(Self);
  FCommandPage.Parent := FSummaryBox;
  FCommandPage.Visible := False;
  {$IFDEF DARWIN}
  FCommandPage.ShortcutPrefix := '⌃⌘';
  {$ELSE}
  FCommandPage.ShortcutPrefix := 'Ctrl+Alt+';
  {$ENDIF}
  FCommandPage.OnRun := @CommandPageRun;
  FCommandPage.OnRunInTerminal := @CommandPageRunInTerminal;
  FCommandPage.OnStop := @CommandPageStop;
  FCommandPage.OnTrust := @CommandPageTrust;
  FCommandPage.OnEditFile := @CommandPageEditFile;
  FCommandPage.OnEditPersonal := @CommandPageEditPersonal;
  FCommandPage.OnCopyOutput := @CommandPageCopyOutput;
end;

function TRepoFrame.CommandsTrusted: boolean;
begin
  Result := App.Settings.CommandsTrusted(FRepo.Root, FCommandsHash);
end;

{ Reads the commands again (three small files) and hands them to the
  page; from ApplySnapshot, so an edit of the file or a pull that brings
  one is seen. A command of another repository is ended first. }
procedure TRepoFrame.LoadRepoCommands;
begin
  if (FCommandJob <> nil) and (FCommandJob.Root <> FRepo.Root) then
    AbandonCommandJob(False);
  if FRepo.Root = '' then
  begin
    FRepoCommands := nil;
    FRepoProjects := nil;
    FCommandsFiles := nil;
    FCommandsHash := '';
    Exit;
  end;
  FRepoCommands := DiscoverRepoCommands(FRepo.Root, FRepoProjects, FCommandsFiles,
    App.Settings.ProjectKindsOf(FRepo.Root), FPersonalPath);
  FCommandsHash := CommandsHashOf(FCommandsFiles);
  FCommandPage.SetRepository(ExtractFileName(FRepo.Root), FRepo.Root);
  FCommandPage.SetCommands(FRepoCommands, FRepoProjects, FCommandsFiles, CommandsTrusted);
end;

procedure TRepoFrame.MenuCommandsClick(Sender: TObject);
begin
  if FRepo.Root <> '' then
    ShowCommands;
end;

{ The page takes the summary's place in the box, as the Repository page
  does. }
procedure TRepoFrame.ShowCommands;
begin
  if FRepo.Root = '' then
    Exit;
  if FGraph.Visible then
    FGraph.Close;
  LeaveEditorViews;
  FView := gvCommands;
  HideBoxPages;
  if FCommandPage.Root <> FRepo.Root then
    LoadRepoCommands;
  FCommandPage.Visible := True;
  FCommandPage.FitHeight(FSummaryBox.ClientHeight);
  FSummaryBox.Visible := True;
  FSummaryBox.VertScrollBar.Position := 0;
  FStatus.SetPosition('');
  { A file picked again after the page must fire the selection event. }
  FileTree.Selected := nil;
  FRepoTree.Selected := nil;
  FSubTree.Selected := nil;
  SetNavRow(navCommands);
  UpdateStatus;
end;

procedure TRepoFrame.CommandPageRun(Sender: TObject; AIndex: integer);
begin
  RunRepoCommand(AIndex, False);
end;

procedure TRepoFrame.CommandPageRunInTerminal(Sender: TObject; AIndex: integer);
begin
  RunRepoCommand(AIndex, False, True);
end;

{ Runs the command at AIndex: in a terminal when it asks for one or
  AInTerminal (the tile's terminal), else in a job whose output the
  page shows. The file's commands, and the
  keys it gives (AByKey), wait for the file to be trusted: the page is
  shown with its card instead. One the file marks with confirm asks
  first. }
procedure TRepoFrame.RunRepoCommand(AIndex: integer; AByKey, AInTerminal: boolean);
var
  Cmd: TGittanRepoCommand;
  Ask: string;
begin
  if (FRepo.Root = '') or (AIndex < 0) or (AIndex > High(FRepoCommands)) then
    Exit;
  Cmd := FRepoCommands[AIndex];
  { A section that names no script or target has nothing to run. }
  if Cmd.Command = '' then
    Exit;
  { The personal file's, and the keys it gives, are the user's own. }
  if not CommandsTrusted and not Cmd.Personal and (AByKey or (Cmd.Source = csFile)) then
  begin
    ShowCommands;
    Exit;
  end;
  { confirm in the file: a clean or a deploy waits for a yes, whether a
    tile, a key, the terminal or Run Again asked. }
  if Cmd.Confirm then
  begin
    if Cmd.ConfirmText <> '' then
      Ask := Cmd.ConfirmText
    else
      Ask := Format(rsCommandConfirm, [Cmd.Name]);
    if AskDlg(Cmd.Name, Ask + LineEnding + LineEnding + Cmd.Command, mtConfirmation,
      [mrYes, rsCommandRunAction, mrCancel, rsCancelButton, 'IsCancel', 'IsDefault'], 0) <> mrYes then
      Exit;
  end;
  RunCommandRecord(Cmd, AInTerminal);
end;

{ Runs ACmd, a command of the page or one a button elsewhere gives
  (the Project page's), in a terminal when it asks for one or
  AInTerminal, else in the job whose output the Commands page shows,
  which it then opens. }
procedure TRepoFrame.RunCommandRecord(const ACmd: TGittanRepoCommand; AInTerminal: boolean);
var
  Cmd: TGittanRepoCommand;
begin
  Cmd := ACmd;
  if (FRepo.Root = '') or (Cmd.Command = '') then
    Exit;
  if Cmd.Terminal or AInTerminal then
  begin
    OpenTerminal(Cmd.Command);
    Exit;
  end;
  if FCommandJob <> nil then
  begin
    StatusNote(Format(rsCommandStillRunning, [FCommandName]), True);
    ShowCommands;
    Exit;
  end;
  FCommandName := Cmd.Name;
  FCommandSource := Cmd.Source;
  FCommandProject := Cmd.Project;
  FCommandLine := Cmd.Command;
  FCommandRead := 0;
  FCommandJob := TGittanCommandJob.Create(FRepo.Root, Cmd.Command);
  FCommandJob.OnOutput := @CommandJobOutput;
  FCommandJob.OnDone := @CommandJobDone;
  { The editor's font, as the notice's detail takes it: ApplyEditorFont
    reaches the console only when the font changes, and the font read
    from the settings at start never went through it. }
  FCommandPage.Console.Font.Assign(Edit.Font);
  FCommandPage.Console.Text := '';
  FCommandPage.Console.FollowEnd := True;
  FCommandPage.SetRun(Cmd.Name, Cmd.Source, Cmd.Project, Cmd.Command, True, -1, 0, True, False);
  FCommandJob.Start;
  ShowCommands;
  { No further than the panel's end needs: the console fills the box
    when the tiles leave room, and the tiles stay in sight above it. }
  FSummaryBox.VertScrollBar.Position := Max(0, FCommandPage.Height -
    FSummaryBox.ClientHeight);
end;

{ What the command wrote since the last piece goes to the console; the
  whole text again when the job cut its start. }
procedure TRepoFrame.CommandJobOutput(Sender: TObject);
var
  Written: string;
begin
  if Sender <> FCommandJob then
    Exit;
  Written := FCommandJob.Output;
  if (Length(Written) >= FCommandRead) and (Length(Written) < OutputKeep) then
    FCommandPage.Console.Append(Copy(Written, FCommandRead + 1, MaxInt))
  else
    FCommandPage.Console.Text := Written;
  FCommandRead := Length(Written);
end;

procedure TRepoFrame.CommandJobDone(Sender: TObject);
var
  Job: TGittanCommandJob;
begin
  Job := TGittanCommandJob(Sender);
  if Job <> FCommandJob then
    Exit;
  CommandJobOutput(Job);
  FCommandJob := nil;
  { It may have built the project, which the Project page tells. }
  FProjectStale := True;
  FBlameZombies.Add(Job);
  Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  FCommandPage.Console.FollowEnd := False;
  FCommandPage.SetRun(FCommandName, FCommandSource, FCommandProject, FCommandLine, False,
    Job.ExitCode, Job.ElapsedMs, Job.Started, Job.Killed);
  if FCommandPage.Visible then
    FCommandPage.FitHeight(FSummaryBox.ClientHeight);
  { The page says it in red too, so the status bar's note is enough. }
  if not Job.Started then
    FStatus.ShowMessage(Format(rsCommandNoStart, [FCommandName]), stBad, StatusErrorSeconds)
  else if Job.Killed then
    StatusNote(Format(rsCommandStopped, [FCommandName]))
  else if Job.ExitCode = 0 then
    StatusNote(Format(rsCommandDone, [FCommandName, FormatElapsed(Job.ElapsedMs)]))
  else
    FStatus.ShowMessage(Format(rsCommandFailed, [FCommandName, Job.ExitCode]), stBad,
      StatusErrorSeconds);
end;

{ Ends the command and drops the job: its end, if it comes, is thrown
  away. AWait, as on quitting, waits for it; else it goes to the zombie
  list as a blame job does. }
procedure TRepoFrame.AbandonCommandJob(AWait: boolean);
var
  Job: TGittanCommandJob;
  Elapsed: int64;
begin
  if FCommandJob = nil then
    Exit;
  Job := FCommandJob;
  FCommandJob := nil;
  Job.Kill;
  Job.Stop(AWait);
  { Read before a wait frees the job. }
  Elapsed := Job.ElapsedMs;
  if AWait then
    Job.Free
  else
  begin
    FBlameZombies.Add(Job);
    Application.QueueAsyncCall(@FreeBlameJobsAsync, 0);
  end;
  FCommandPage.Console.FollowEnd := False;
  FCommandPage.SetRun(FCommandName, FCommandSource, FCommandProject, FCommandLine, False,
    -1, Elapsed, True, True);
end;

{ Stop on the page: the job ends it, and its end comes as Killed. }
procedure TRepoFrame.CommandPageStop(Sender: TObject);
begin
  if FCommandJob <> nil then
    FCommandJob.Kill;
end;

procedure TRepoFrame.CommandPageTrust(Sender: TObject);
begin
  if FRepo.Root = '' then
    Exit;
  App.Settings.TrustCommands(FRepo.Root, FCommandsHash);
  App.Settings.Save;
  FCommandPage.SetCommands(FRepoCommands, FRepoProjects, FCommandsFiles, CommandsTrusted);
end;

{ Edit… or Create…: commands.toml opens in the editor as a Config file
  does; a new one is written with its commented example first, and the
  Config section lists it. }
procedure TRepoFrame.CommandPageEditFile(Sender: TObject);
begin
  if FRepo.Root = '' then
    Exit;
  EditCommandsFile(IncludeTrailingPathDelimiter(FRepo.Root) + CommandsFolder + PathDelim +
    CommandsFile, CommandsPath, CommandsFileTemplate);
end;

{ The same for the personal file in the git directory, which the Config
  section lists after the exclude file. }
procedure TRepoFrame.CommandPageEditPersonal(Sender: TObject);
begin
  if (FRepo.Root = '') or (FPersonalPath = '') then
    Exit;
  EditCommandsFile(FPersonalPath, PersonalCommandsShown, PersonalCommandsTemplate);
end;

{ Opens AFileName, a commands file the Config section lists as AShown,
  writing ATemplate first when it is missing. }
procedure TRepoFrame.EditCommandsFile(const AFileName, AShown, ATemplate: string);
var
  F: TFileStream;
begin
  if not FileExists(AFileName) then
  begin
    try
      ForceDirectories(ExtractFileDir(AFileName));
      F := TFileStream.Create(AFileName, fmCreate);
      try
        F.WriteBuffer(ATemplate[1], Length(ATemplate));
      finally
        F.Free;
      end;
    except
      on E: Exception do
      begin
        StatusNote(E.Message, True);
        Exit;
      end;
    end;
    FillRepoFiles;
    LoadRepoCommands;
  end;
  if AFileName = FPersonalPath then
  begin
    { Not under the root, so not through ShowRepoFile: the section's row
      is selected as a click on it would. }
    FileTree.Selected := nil;
    OpenFile(AFileName);
    SelectRepoNode(AShown);
  end
  else
    ShowRepoFile(AShown);
end;

procedure TRepoFrame.CommandPageCopyOutput(Sender: TObject);
begin
  Clipboard.AsText := FCommandPage.Console.PlainText;
end;

{ A key of a command, with Ctrl+Cmd on macOS and Ctrl+Alt elsewhere;
  true when it ran one. }
function TRepoFrame.CommandKey(AKey: word; AShift: TShiftState): boolean;
var
  i: integer;
begin
  Result := False;
  {$IFDEF DARWIN}
  if AShift * [ssShift, ssAlt, ssCtrl, ssMeta] <> [ssCtrl, ssMeta] then
    Exit;
  {$ELSE}
  if AShift * [ssShift, ssAlt, ssCtrl, ssMeta] <> [ssCtrl, ssAlt] then
    Exit;
  {$IFDEF WINDOWS}
  { Windows reports AltGr as Ctrl+Alt: AltGr and a letter types a
    character (€, @) on many layouts, and is left to it. }
  if GetKeyState(VK_RMENU) < 0 then
    Exit;
  {$ENDIF}
  {$ENDIF}
  if not (((AKey >= VK_A) and (AKey <= VK_Z)) or ((AKey >= VK_0) and (AKey <= VK_9))) then
    Exit;
  i := CommandByKey(FRepoCommands, Chr(AKey));
  if i < 0 then
    Exit;
  RunRepoCommand(i, True);
  Result := True;
end;
