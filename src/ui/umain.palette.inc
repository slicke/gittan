{ ---------------------------------------------------------------------------
  Command palette
  ---------------------------------------------------------------------------
  Go > Command Palette... (Cmd+P, Ctrl+P elsewhere) shows a list across
  the top of the frame with every action the menus offer right now: the
  items that are visible and enabled, after the menus' own open handlers
  have brought them up to date, each named by its menu path ("Branch:
  Switch Branch...") with its shortcut on the right and checked as in
  its menu. The Syntax menu,
  hundreds of lexers, is left out. The actions last run from it come
  first (Settings.PaletteRecent, kept across runs), the repositories of
  File > Open Recent last, under a header of their own; typing keeps the
  rows that have every word typed, in the name, in the action's note (a
  few words about it, dimmed after the name) or in its keywords, which
  are not shown (InitPaletteHelp). A pick finds the item with that name
  in the menus again (FindPaletteAction, which opens only the menus on
  its path) and clicks it, so a menu rebuilt meanwhile is no dangling
  item. }
const
  PaletteSep = ': ';

resourcestring
  rsPaletteRepos = 'Recent repositories';
  { The notes of the actions whose names do not say what they do. }
  rsPhHistory = 'Earlier versions of the selected lines, under them';
  rsPhTimelapse = 'Plays the file through every version it has had';
  rsPhFileHistory = 'The commits that changed this file';
  rsPhBlame = 'Who last changed each line, and when';
  rsPhAbsorbChange = 'Folds the change into the commit that last wrote those lines';
  rsPhAbsorb = 'Folds each change into the commit that last wrote its lines';
  rsPhLeaveOut = 'The change stays in the file and out of the commit';
  rsPhCompose = 'Lays the changes out as several commits before any is made';
  rsPhUndo = 'Takes back what git last did to the branch';
  rsPhGraph = 'Every branch and tag, searched by author, date, path or changed text';
  rsPhReflog = 'Where the branches have been, to get back to a lost commit';
  rsPhRepoDiff = 'Every changed file in one view';
  rsPhCmdLog = 'Every git command Gittan has run here';
  rsPhChecks = 'The logs of the pull request''s failing checks';
  rsPhChangedSymbols = 'The functions these changes touch';
  rsPhCallers = 'Who calls the functions these changes touch';
  rsPhPreview = 'Draws Markdown, HTML or SVG beside its changes';
  rsPhStash = 'Puts the uncommitted changes aside';
  rsPhWorktrees = 'A branch in a folder of its own, open as a tab';
  rsPhProject = 'The dependencies, and what changed in them since the last tag';
  rsPhAIReview = 'Bugs, risks and questions under the lines they are about';

{ What the palette knows about an action beside its name: a note shown
  after it and keywords it is found by, the words of git and of other
  clients for what Gittan names otherwise ("stage" for Leave Out of
  Commit, "fixup" for Put Change into Its Commit, "annotate" for Blame).
  An action is known by its handler, so a renamed menu item keeps its
  help; an item whose handler several items share gets none. Made once,
  the first time the palette opens. }
procedure TRepoFrame.InitPaletteHelp;

  procedure AddHelp(AClick: TNotifyEvent; const ANote, AKeywords: string);
  var
    n: integer;
  begin
    n := Length(FPaletteHelpCode);
    SetLength(FPaletteHelpCode, n + 1);
    SetLength(FPaletteHelpNote, n + 1);
    SetLength(FPaletteHelpKeys, n + 1);
    FPaletteHelpCode[n] := TMethod(AClick).Code;
    FPaletteHelpNote[n] := ANote;
    FPaletteHelpKeys[n] := AKeywords;
  end;

begin
  if Length(FPaletteHelpCode) > 0 then
    Exit;
  { History. }
  AddHelp(@MenuHistoryClick, rsPhHistory, 'log past evolution versions annotate blame');
  AddHelp(@MenuTimelapseClick, rsPhTimelapse, 'history replay film versions log timeline');
  AddHelp(@MenuGoFileHistoryClick, rsPhFileHistory, 'log follow');
  AddHelp(@MenuBlameClick, rsPhBlame, 'annotate author praise');
  AddHelp(@MenuCommitGraphClick, rsPhGraph, 'log history tree gitk pickaxe search');
  AddHelp(@MenuReflogClick, rsPhReflog, 'history recover lost undo');
  AddHelp(@MenuCmdLogClick, rsPhCmdLog, 'commands history output');
  { What goes into a commit. }
  AddHelp(@MenuAbsorbChangeClick, rsPhAbsorbChange, 'absorb fixup amend autosquash squash');
  AddHelp(@MenuAbsorbClick, rsPhAbsorb, 'absorb fixup amend autosquash squash');
  AddHelp(@MenuLeaveOutClick, rsPhLeaveOut, 'stage unstage index hunk partial add exclude');
  AddHelp(@MenuComposeClick, rsPhCompose, 'split stage hunk partial plan');
  AddHelp(@MenuCommitClick, '', 'stage index add');
  AddHelp(@MenuSplitClick, '', 'compose plan stage');
  AddHelp(@MenuDiscardClick, '', 'revert checkout restore reset hunk');
  AddHelp(@MenuRevertFileClick, '', 'checkout restore discard reset');
  AddHelp(@MenuUndoClick, rsPhUndo, 'reflog reset');
  AddHelp(@MenuRedoClick, '', 'reflog');
  AddHelp(@MenuStashAllClick, rsPhStash, 'shelve save wip');
  AddHelp(@MenuStashChosenClick, '', 'shelve save wip partial');
  { The views. }
  AddHelp(@MenuRepoDiffClick, rsPhRepoDiff, 'all changes diff');
  AddHelp(@MenuMarkdownPreviewClick, rsPhPreview, 'render markdown html svg');
  AddHelp(@MenuOnlyChangesClick, '', 'context collapse fold');
  AddHelp(@MenuSideBySideClick, '', 'split unified columns');
  AddHelp(@MenuProjectClick, rsPhProject, 'packages lock versions npm cargo');
  AddHelp(@MenuRepoInfoClick, '', 'statistics lines contributors size');
  AddHelp(@MenuTerminalClick, '', 'shell console');
  AddHelp(@MenuChecksClick, rsPhChecks, 'ci log actions build error rerun');
  AddHelp(@MenuPullsClick, '', 'pr review merge request');
  { Code. }
  AddHelp(@MenuChangedSymbolsClick, rsPhChangedSymbols, 'functions methods outline');
  AddHelp(@MenuCallersClick, rsPhCallers, 'references usages impact');
  AddHelp(@MenuGoToDefinitionClick, '', 'declaration jump');
  AddHelp(@MenuGoToRepoSymbolClick, '', 'function class find');
  AddHelp(@MenuSearchClick, '', 'grep search text');
  AddHelp(@MenuAskFilesClick, '', 'ai agent where which files find search');
  { The repository. }
  AddHelp(@MenuFetchClick, '', 'update remote sync');
  AddHelp(@MenuForcePushClick, '', 'overwrite lease');
  AddHelp(@MenuPushNoVerifyClick, '', 'no-verify');
  AddHelp(@MenuNewPullClick, '', 'pr merge request');
  AddHelp(@MenuCleanClick, '', 'untracked remove delete ignored');
  AddHelp(@MenuApplyPatchesClick, '', 'am mailbox format-patch');
  AddHelp(@MenuWorktreesClick, rsPhWorktrees, 'checkout parallel');
  AddHelp(@MenuMergeEditorClick, '', 'conflict resolve three-way');
  AddHelp(@IdentityClick, '', 'user author config signing');
  { AI. }
  AddHelp(@MenuAIReviewClick, rsPhAIReview, 'code review');
  AddHelp(@MenuWhyClick, '', 'why blame log');
end;

{ The index of AItem's help in the FPaletteHelp arrays, or -1: the item
  whose handler is one of this frame's that InitPaletteHelp names. }
function TRepoFrame.PaletteHelpOf(AItem: TMenuItem): integer;
var
  ItemClick: TNotifyEvent;
  i: integer;
begin
  Result := -1;
  ItemClick := AItem.OnClick;
  if not Assigned(ItemClick) or (TMethod(ItemClick).Data <> Pointer(Self)) then
    Exit;
  for i := 0 to High(FPaletteHelpCode) do
    if FPaletteHelpCode[i] = TMethod(ItemClick).Code then
      Exit(i);
end;

{ The actions of the menus (and of the application menu on macOS), by
  name, each with its menu item as the object, in menu order. }
procedure TRepoFrame.ListPaletteActions(AList: TStringList);

  procedure Walk(AItem: TMenuItem; const APrefix: string);
  var
    i: integer;
    Child: TMenuItem;
    Path: string;
  begin
    for i := 0 to AItem.Count - 1 do
    begin
      Child := AItem.Items[i];
      if Child.IsLine or not Child.Visible or not Child.Enabled or
        (Child = FSyntaxMenu) or (Child = FPaletteItem) then
        Continue;
      Path := StripHotkey(Child.Caption);
      if Path = '' then
        Continue;
      if APrefix <> '' then
        Path := APrefix + PaletteSep + Path;
      if Child.Count > 0 then
      begin
        { What the menu does as it opens, such as enabling its items. }
        if Assigned(Child.OnClick) then
          Child.OnClick(Child);
        Walk(Child, Path);
      end
      else if Assigned(Child.OnClick) then
        AList.AddObject(Path, Child);
    end;
  end;

begin
  AList.Clear;
  if FMainMenu <> nil then
    Walk(FMainMenu.Items, '');
  {$IFDEF LCLCocoa}
  if FAppMenuItem <> nil then
    Walk(FAppMenuItem, 'Gittan');
  {$ENDIF}
end;

{ The action named APath as ListPaletteActions names it, or nil: only
  the menus on its path are walked, and only their open handlers run,
  so a pick does not bring every menu up to date again. }
function TRepoFrame.FindPaletteAction(const APath: string): TMenuItem;

  function Find(AItem: TMenuItem; const APrefix: string): TMenuItem;
  var
    i: integer;
    Child: TMenuItem;
    Path: string;
  begin
    Result := nil;
    for i := 0 to AItem.Count - 1 do
    begin
      Child := AItem.Items[i];
      if Child.IsLine or not Child.Visible or not Child.Enabled or
        (Child = FSyntaxMenu) or (Child = FPaletteItem) then
        Continue;
      Path := StripHotkey(Child.Caption);
      if Path = '' then
        Continue;
      if APrefix <> '' then
        Path := APrefix + PaletteSep + Path;
      if Child.Count > 0 then
      begin
        if Copy(APath, 1, Length(Path) + Length(PaletteSep)) <> Path + PaletteSep then
          Continue;
        if Assigned(Child.OnClick) then
          Child.OnClick(Child);
        Result := Find(Child, Path);
      end
      else if (Path = APath) and Assigned(Child.OnClick) then
        Result := Child;
      if Result <> nil then
        Exit;
    end;
  end;

begin
  Result := nil;
  if FMainMenu <> nil then
    Result := Find(FMainMenu.Items, '');
  {$IFDEF LCLCocoa}
  if (Result = nil) and (FAppMenuItem <> nil) then
    Result := Find(FAppMenuItem, 'Gittan');
  {$ENDIF}
end;

procedure TRepoFrame.MenuPaletteClick(Sender: TObject);
var
  Actions: TStringList;
  Recent: TStringList;
  i, j: integer;
  Added, Repos: boolean;

  { A row for the action at AIndex in Actions, checked as in its menu,
    with its note and keywords when it has any. }
  procedure AddRow(AIndex: integer);
  var
    Item: TMenuItem;
    Row, h: integer;
  begin
    Item := TMenuItem(Actions.Objects[AIndex]);
    Row := FPalettePopup.Add(Actions[AIndex], ShortcutLabel(Item.ShortCut), Item.Checked,
      FPaletteNames.Add(Actions[AIndex]));
    h := PaletteHelpOf(Item);
    if h >= 0 then
      FPalettePopup.SetExtra(Row, FPaletteHelpNote[h], FPaletteHelpKeys[h]);
  end;

  { Whether the action at AIndex opens a repository of File > Open
    Recent: not the menu's Clear, which is an action like any other. }
  function IsRecentRepo(AIndex: integer): boolean;
  var
    Item: TMenuItem;
    Opens: TNotifyEvent;
  begin
    Item := TMenuItem(Actions.Objects[AIndex]);
    Opens := @MenuRecentClick;
    Result := (FRecentMenu <> nil) and (Item.Parent = FRecentMenu) and
      (TMethod(Item.OnClick).Code = TMethod(Opens).Code);
  end;

begin
  InitPaletteHelp;
  Actions := TStringList.Create;
  try
    ListPaletteActions(Actions);
    FPaletteNames.Clear;
    FPalettePopup.Clear;
    Recent := App.Settings.PaletteRecent;
    Added := False;
    for i := 0 to Recent.Count - 1 do
    begin
      j := Actions.IndexOf(Recent[i]);
      if j < 0 then
        Continue;
      if not Added then
        FPalettePopup.AddHeader(rsPaletteRecent);
      Added := True;
      AddRow(j);
    end;
    if Added then
      FPalettePopup.AddHeader(rsPaletteOther);
    { The recent repositories, as many as ten rows at the top of the
      File menu, come after the actions. }
    Repos := False;
    for i := 0 to Actions.Count - 1 do
      if not Added or (Recent.IndexOf(Actions[i]) < 0) then
        if IsRecentRepo(i) then
          Repos := True
        else
          AddRow(i);
    if Repos then
    begin
      FPalettePopup.AddHeader(rsPaletteRepos);
      for i := 0 to Actions.Count - 1 do
        if IsRecentRepo(i) and (not Added or (Recent.IndexOf(Actions[i]) < 0)) then
          AddRow(i);
    end;
  finally
    Actions.Free;
  end;
  FPalettePopup.PopupCentered(FTitleBarHeight + Px(8));
  ShowPaletteSides;
end;

{ ---------------------------------------------------------------------------
  The buttons beside the palette
  ---------------------------------------------------------------------------
  Undo, Redo and Stash on the left of the palette, Pull, Push and New
  Branch on the right, while it is open: the menu items themselves,
  dimmed while disabled (the palette has just run the menus' own open
  handlers), the item's whole caption and shortcut as the hint. They
  are the palette's keepers, so a press on one leaves it open until the
  click, which closes it and clicks the item. A window too narrow for
  them beside the palette shows none. }
procedure TRepoFrame.ShowPaletteSides;
const
  Gap = 10;

  procedure Tile(ASide: TGittanPaletteSide; const ACaption, AIcon: string;
    AItem: TMenuItem);
  var
    Tip: string;
  begin
    Tip := StripHotkey(AItem.Caption);
    if AItem.ShortCut <> 0 then
      Tip := Tip + ' (' + ShortcutLabel(AItem.ShortCut) + ')';
    ASide.Add(ACaption, AIcon, Tip, AItem.Visible and AItem.Enabled, AItem);
  end;

begin
  FPaletteLeft.Clear;
  Tile(FPaletteLeft, rsPsUndo, HintUndo, FUndoItem);
  Tile(FPaletteLeft, rsPsRedo, HintRedo, FRedoItem);
  Tile(FPaletteLeft, rsPsStash, HintStash, FStashAllItem);
  FPaletteRight.Clear;
  Tile(FPaletteRight, rsPsPull, HintDown, FPullItem);
  Tile(FPaletteRight, rsPsPush, HintUp, FPushItem);
  Tile(FPaletteRight, rsPsBranch, HintBranch, FNewBranchItem);
  FPaletteLeft.Fit;
  FPaletteRight.Fit;
  { Too narrow: the columns of an earlier show go too. }
  if FPalettePopup.Left - Px(Gap) - FPaletteLeft.Width < Px(Gap) then
  begin
    FPaletteLeft.Visible := False;
    FPaletteRight.Visible := False;
    Exit;
  end;
  FPaletteLeft.SetBounds(FPalettePopup.Left - Px(Gap) - FPaletteLeft.Width,
    FPalettePopup.Top, FPaletteLeft.Width, FPaletteLeft.Height);
  FPaletteRight.SetBounds(FPalettePopup.Left + FPalettePopup.Width + Px(Gap),
    FPalettePopup.Top, FPaletteRight.Width, FPaletteRight.Height);
  FPaletteLeft.Visible := True;
  FPaletteRight.Visible := True;
  FPaletteLeft.BringToFront;
  FPaletteRight.BringToFront;
end;

procedure TRepoFrame.PalettePopupClose(Sender: TObject);
begin
  FPaletteLeft.Visible := False;
  FPaletteRight.Visible := False;
end;

procedure TRepoFrame.PaletteSideClick(Sender: TObject; AIndex: integer);
var
  Item: TObject;
begin
  Item := (Sender as TGittanPaletteSide).DataOf(AIndex);
  FPalettePopup.Close;
  if (Item is TMenuItem) and TMenuItem(Item).Enabled then
    TMenuItem(Item).Click;
end;

procedure TRepoFrame.PalettePopupPick(Sender: TObject; AIndex: integer);
var
  Item: TMenuItem;
  Path: string;
  i: integer;
begin
  { The list raises OnClose, which hides the columns, only after this:
    a dialog the item opens would have them over the frame meanwhile. }
  PalettePopupClose(Sender);
  i := FPalettePopup.TagOf(AIndex);
  if (i < 0) or (i >= FPaletteNames.Count) then
    Exit;
  Path := FPaletteNames[i];
  Item := FindPaletteAction(Path);
  if Item = nil then
    Exit;
  App.Settings.AddPaletteRecent(Path);
  Item.Click;
end;
