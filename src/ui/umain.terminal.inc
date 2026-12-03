{%MainUnit umain.pp}

{ The terminal (spec/terminal.md): the user's shell in the repository's
  root, in a panel under the editor with a splitter over it. View >
  Terminal (Cmd+J on macOS, Ctrl+J elsewhere, as VS Code's panel) shows
  it, gives it the focus when it is shown already and hides it when it
  has the focus. It is made the first time it is shown and keeps its
  shell while hidden; a shell that ends (exit) hides it, and the next
  show starts another. }

procedure TRepoFrame.MenuTerminalClick(Sender: TObject);
begin
  if (FTermView <> nil) and FTermView.Visible then
  begin
    if FTermView.Focused then
      ShowTerminal(False)
    else if FTermView.CanFocus then
      FTermView.SetFocus;
  end
  else
    ShowTerminal(True);
end;

{ The status bar's button shows or hides the panel, whatever has the
  focus: a click that only moved the focus would look like nothing. }
procedure TRepoFrame.TerminalButtonClick;
begin
  ShowTerminal((FTermView = nil) or not FTermView.Visible);
end;

function TRepoFrame.TermFocused: boolean;
begin
  Result := (FTermView <> nil) and FTermView.Visible and FTermView.Focused;
end;

procedure TRepoFrame.ShowTerminal(AShow: boolean);
var
  Dir: string;
  HadFocus: boolean;
begin
  if not AShow then
  begin
    if FTermView = nil then
      Exit;
    { The editor takes the focus only from the terminal: a shell that
      ends while the user types elsewhere leaves them there. }
    HadFocus := FTermView.Focused;
    FTermView.Visible := False;
    FTermSplitter.Visible := False;
    FStatus.SetTerminal(False);
    if HadFocus and Edit.Visible and Edit.CanFocus then
      Edit.SetFocus;
    Exit;
  end;
  if FTermView = nil then
  begin
    FTermView := TGittanTermView.Create(Self);
    FTermView.Visible := False;
    FTermView.Parent := EditorPanel;
    FTermView.Align := alBottom;
    FTermView.Height := Max(Px(140), EditorPanel.ClientHeight div 3);
    FTermView.OnExit := @TermExit;
    FTermView.Font.Assign(Edit.Font);
    FTermView.Font.Size := EditorFontSize(Edit);
    FTermSplitter := TSplitter.Create(Self);
    FTermSplitter.Visible := False;
    FTermSplitter.Parent := EditorPanel;
    FTermSplitter.Align := alBottom;
    FTermSplitter.ResizeStyle := rsUpdate;
    FTermSplitter.MinSize := Px(60);
    ApplyTermTheme;
  end;
  { Under everything else at the bottom, the timelapse bar included:
    alBottom orders by the bottom edge. Not MaxInt div 2, as the Commit
    panel has: a control with a handle cannot be moved past 32767. }
  EditorPanel.DisableAlign;
  try
    FTermView.Top := EditorPanel.ClientHeight + 2;
    FTermSplitter.Top := EditorPanel.ClientHeight;
    FTermSplitter.Visible := True;
    FTermView.Visible := True;
  finally
    EditorPanel.EnableAlign;
  end;
  FStatus.SetTerminal(True);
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

{ The shell ended: the panel goes, as in VS Code. }
procedure TRepoFrame.TermExit(Sender: TObject);
begin
  ShowTerminal(False);
end;

procedure TRepoFrame.ApplyTermTheme;
begin
  if FTermView = nil then
    Exit;
  FTermView.SetColors(Edit.Colors.TextBG, Edit.Colors.TextFont, Palette.Line,
    Edit.Colors.TextSelBG);
  FTermSplitter.Color := Palette.Line;
end;
