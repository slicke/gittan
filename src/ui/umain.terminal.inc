{%MainUnit umain.pp}

{ The terminal (spec/terminal.md): the user's shell in the repository's
  root, in a panel under the editor with a splitter over it. View >
  Terminal (Cmd+J on macOS, Ctrl+J elsewhere, as VS Code's panel) shows
  it, gives it the focus when it is shown already and hides it when it
  has the focus. It is made the first time it is shown and keeps its
  shell while hidden; a shell that ends (exit) hides it, and the next
  show starts another.

  The panel has a second view, the Git Log (gittan.cmdlogview): the
  commands Gittan ran in this repository. A strip of tabs over the two
  (gittan.paneltabs) picks one, and View > Git Log shows the panel with
  that one, as View > Terminal does with the terminal. }

const
  BottomTerminal = 0;
  BottomCmdLog = 1;


function TRepoFrame.BottomShown(ATab: integer): boolean;
begin
  Result := (FBottomPanel <> nil) and FBottomPanel.Visible and (FBottomTab = ATab);
end;

procedure TRepoFrame.MenuTerminalClick(Sender: TObject);
begin
  if BottomShown(BottomTerminal) then
  begin
    if FTermView.Focused then
      ShowBottom(False)
    else if FTermView.CanFocus then
      FTermView.SetFocus;
  end
  else
    ShowBottom(True, BottomTerminal);
end;

procedure TRepoFrame.MenuCmdLogClick(Sender: TObject);
begin
  if BottomShown(BottomCmdLog) then
  begin
    if FCmdLogView.Focused then
      ShowBottom(False)
    else if FCmdLogView.CanFocus then
      FCmdLogView.SetFocus;
  end
  else
    ShowBottom(True, BottomCmdLog);
end;

{ The status bar's button shows or hides the panel, whatever has the
  focus: a click that only moved the focus would look like nothing. It
  comes back with the view it had. }
procedure TRepoFrame.TerminalButtonClick;
begin
  ShowBottom((FBottomPanel = nil) or not FBottomPanel.Visible);
end;

function TRepoFrame.TermFocused: boolean;
begin
  Result := BottomShown(BottomTerminal) and FTermView.Focused;
end;

{ The panel's keys are its own while one of its views has the focus. }
function TRepoFrame.BottomFocused: boolean;
begin
  Result := TermFocused or (BottomShown(BottomCmdLog) and FCmdLogView.Focused);
end;

procedure TRepoFrame.BottomTabPick(Sender: TObject);
begin
  ShowBottom(True, FBottomTabs.Index);
end;

procedure TRepoFrame.BottomTabClose(Sender: TObject);
begin
  ShowBottom(False);
end;

procedure TRepoFrame.ShowTerminal(AShow: boolean);
begin
  if AShow then
    ShowBottom(True, BottomTerminal)
  else
    ShowBottom(False);
end;

{ Shows the panel with the view ATab (the one it had for -1), or hides
  it. }
procedure TRepoFrame.ShowBottom(AShow: boolean; ATab: integer);
var
  Dir: string;
  HadFocus: boolean;
begin
  if not AShow then
  begin
    if FBottomPanel = nil then
      Exit;
    { The editor takes the focus only from the panel: a shell that
      ends while the user types elsewhere leaves them there. }
    HadFocus := FTermView.Focused or FCmdLogView.Focused;
    FBottomPanel.Visible := False;
    FTermSplitter.Visible := False;
    FStatus.SetTerminal(False);
    if HadFocus and Edit.Visible and Edit.CanFocus then
      Edit.SetFocus;
    Exit;
  end;
  if FBottomPanel = nil then
  begin
    FBottomPanel := TPanel.Create(Self);
    FBottomPanel.Visible := False;
    FBottomPanel.BevelOuter := bvNone;
    FBottomPanel.Caption := '';
    FBottomPanel.Parent := EditorPanel;
    FBottomPanel.Align := alBottom;
    FBottomPanel.Height := Max(Px(160), EditorPanel.ClientHeight div 3);
    FBottomTabs := TGittanPanelTabs.Create(Self);
    FBottomTabs.Parent := FBottomPanel;
    FBottomTabs.Align := alTop;
    FBottomTabs.SetTabs([rsBottomTerminal, rsBottomCmdLog]);
    FBottomTabs.OnPick := @BottomTabPick;
    FBottomTabs.OnClose := @BottomTabClose;
    FTermView := TGittanTermView.Create(Self);
    FTermView.Visible := False;
    FTermView.Parent := FBottomPanel;
    FTermView.Align := alClient;
    FTermView.OnExit := @TermExit;
    FTermView.OnLinkCheck := @TermLinkCheck;
    FTermView.OnLink := @TermLinkClick;
    FTermView.Font.Assign(Edit.Font);
    FTermView.Font.Size := EditorFontSize(Edit);
    FCmdLogView := TGittanCmdLogView.Create(Self);
    FCmdLogView.Visible := False;
    FCmdLogView.Parent := FBottomPanel;
    FCmdLogView.Align := alClient;
    FCmdLogView.Font.Assign(Edit.Font);
    FCmdLogView.Font.Size := EditorFontSize(Edit);
    FTermSplitter := TSplitter.Create(Self);
    FTermSplitter.Visible := False;
    FTermSplitter.Parent := EditorPanel;
    FTermSplitter.Align := alBottom;
    FTermSplitter.ResizeStyle := rsUpdate;
    FTermSplitter.MinSize := Px(60);
    ApplyTermTheme;
  end;
  if ATab >= 0 then
    FBottomTab := ATab;
  FBottomTabs.Index := FBottomTab;
  FCmdLogView.Root := FRepo.Root;
  FTermView.Visible := FBottomTab = BottomTerminal;
  FCmdLogView.Visible := FBottomTab = BottomCmdLog;
  if not FBottomPanel.Visible then
  begin
    { Under everything else at the bottom, the timelapse bar included:
      alBottom orders by the bottom edge. Not MaxInt div 2, as the Commit
      panel has: a control with a handle cannot be moved past 32767. }
    EditorPanel.DisableAlign;
    try
      FBottomPanel.Top := EditorPanel.ClientHeight + 2;
      FTermSplitter.Top := EditorPanel.ClientHeight;
      FTermSplitter.Visible := True;
      FBottomPanel.Visible := True;
    finally
      EditorPanel.EnableAlign;
    end;
  end;
  FStatus.SetTerminal(True);
  if FBottomTab = BottomCmdLog then
  begin
    FCmdLogView.Refresh;
    if FCmdLogView.CanFocus then
      FCmdLogView.SetFocus;
    Exit;
  end;
  if not FTermView.Running then
  begin
    Dir := FRepo.Root;
    if (Dir = '') or not DirectoryExists(Dir) then
      Dir := GetUserDir;
    FTermView.Start(Dir);
  end;
  if FTermView.CanFocus then
    FTermView.SetFocus;
end;

{ The shell ended: the panel goes, as in VS Code, unless it shows the
  Git Log; the terminal's tab then starts another. }
procedure TRepoFrame.TermExit(Sender: TObject);
begin
  if FBottomTab = BottomTerminal then
    ShowBottom(False);
end;

{ The file a name in the terminal stands for: an absolute path, one
  under the home folder (~/), or one in the folder the shell is in (what
  it last said with OSC 7, else where it was started), then in the
  repository's root, there also without the a/ or b/ a diff writes
  before it. }
function TRepoFrame.TermLinkFile(const AName: string; out AFull: string): boolean;

  function IsFile(const APath: string): boolean;
  begin
    Result := FileExists(APath) and not DirectoryExists(APath);
    if Result then
      AFull := ExpandFileName(APath);
  end;

var
  Path, Dir: string;
begin
  Result := False;
  AFull := '';
  Path := SetDirSeparators(AName);
  if (Path = '') or (FTermView = nil) then
    Exit;
  if Copy(Path, 1, 2) = '~' + PathDelim then
    Exit(IsFile(IncludeTrailingPathDelimiter(GetUserDir) + Copy(Path, 3, MaxInt)));
  if (Path[1] = PathDelim) or ((Length(Path) > 2) and (Path[2] = ':')) then
    Exit(IsFile(Path));
  Dir := FTermView.Screen.WorkDir;
  if (Dir = '') or not DirectoryExists(Dir) then
    Dir := FTermView.Dir;
  if (Dir <> '') and IsFile(IncludeTrailingPathDelimiter(Dir) + Path) then
    Exit(True);
  if FRepo.Root = '' then
    Exit;
  Dir := IncludeTrailingPathDelimiter(FRepo.Root);
  Result := IsFile(Dir + Path) or
    ((Length(Path) > 2) and (Path[1] in ['a', 'b']) and (Path[2] = PathDelim) and
    IsFile(Dir + Copy(Path, 3, MaxInt)));
end;

{ The commit an id in the terminal names, '' when the repository has
  none; the last answer is kept, since the mouse asks at every cell. }
function TRepoFrame.TermLinkCommit(const AId: string): string;
begin
  if AId <> FTermLinkId then
  begin
    FTermLinkId := AId;
    FTermLinkCommit := FRepo.CommitId(AId);
  end;
  Result := FTermLinkCommit;
end;

function TRepoFrame.TermLinkCheck(Sender: TObject; const ALink: TGittanTermLink): boolean;
var
  Full: string;
begin
  case ALink.Kind of
    tlFile: Result := TermLinkFile(ALink.Target, Full);
    tlCommit: Result := TermLinkCommit(ALink.Target) <> '';
    else
      Result := IsWebUrl(ALink.Target) or (DecodeFileUrl(ALink.Target) <> '');
  end;
end;

{ A click with Cmd (Ctrl elsewhere) on a link in the terminal: a file
  of the repository is shown at its line, another file goes to the
  editor of the settings or the desktop's application, a commit is
  shown against its parent, and an address is opened as a comment's
  link is (a forge's address of a file of the repository shows the
  file). }
procedure TRepoFrame.TermLinkClick(Sender: TObject; const ALink: TGittanTermLink);
var
  Full, Root, Id: string;
begin
  case ALink.Kind of
    tlCommit:
      begin
        Id := TermLinkCommit(ALink.Target);
        if Id <> '' then
          ShowBlameCommit(Id);
      end;
    tlFile, tlUrl:
      begin
        if ALink.Kind = tlFile then
        begin
          if not TermLinkFile(ALink.Target, Full) then
            Exit;
        end
        else
        begin
          Full := DecodeFileUrl(ALink.Target);
          if Full = '' then
          begin
            OpenCommentLink(ALink.Target);
            Exit;
          end;
          if not FileExists(Full) and not DirectoryExists(Full) then
            Exit;
          Full := ExpandFileName(Full);
        end;
        Root := '';
        if FRepo.Root <> '' then
          Root := IncludeTrailingPathDelimiter(ExpandFileName(FRepo.Root));
        if (Root <> '') and (Copy(Full, 1, Length(Root)) = Root) and not DirectoryExists(Full) then
          ShowFileLine(StringReplace(Copy(Full, Length(Root) + 1, MaxInt), PathDelim, '/',
            [rfReplaceAll]), ALink.Line)
        else if (Trim(App.Settings.EditorCommand) = '') or DirectoryExists(Full) then
          OpenDocument(Full)
        else
          RunCommandWith(App.Settings.EditorCommand, [Full]);
      end;
  end;
end;

procedure TRepoFrame.ApplyTermTheme;
var
  P: TGittanPalette;
begin
  if FBottomPanel = nil then
    Exit;
  P := Palette;
  FBottomPanel.Color := Edit.Colors.TextBG;
  FTermView.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont, P.Line, Edit.Colors.TextSelBG);
  FCmdLogView.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont, P.Dim, P.Hover, P.Deleted,
    P.Line);
  FBottomTabs.SetColors(Edit.Colors.TextBG, P.Text, P.Dim, P.Accent, P.Line);
  FTermSplitter.Color := P.Line;
end;
