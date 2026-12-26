unit uwindow;

{** The main window: the shell around the repository frames (TRepoFrame
  in umain), each of which shows one repository. The window makes App
  (gittan.app) first and frees it last, keeps its own place and size in
  the settings, and owns the chrome: on macOS the toolbar (gittan.toolbar)
  and the strip under the title bar (gittan.titlebar), on Windows and
  GTK 3 the title bar it draws itself (gittan.owntitlebar).

  Several frames can be open; one is shown (FActive) and the others go
  on in the background, hidden. The shown one gives the window its menu
  and caption (TRepoFrame.Activated) and gets the window's events:
  the keys (KeyPreview, for the commands' keys from any view),
  activation and dropped files. Closing asks every frame and saves them
  all, the shown one last, since the settings keep its view options.
  App's news goes to every frame: the lexers loaded, a newer build.

  Beside the frames the window holds the forge view (TForgeView in
  uforge), one for the window: the user's pull requests across every
  repository of the forge (GitHub). The globe at the right end of the
  tab strip (the own title bar on Windows and GTK 3), there while
  there is a forge, shows it over the frame shown (ShowForgeView: its
  menu and caption take the frame's, the strip shows the view's own
  tabs instead of the frames' (UpdateTabs), and the frame counts as in
  the background meanwhile); the globe again, Escape or opening a
  repository hides it (HideForgeView, ActivateFrame), and the frame
  gets the window back (Activated).
  What the view needs a repository or the window for comes through
  TRepoWindow: the folder dialog, the settings, and a pull request to
  compare with, which goes to the frame with a remote for its
  repository, else to its clone opened in a tab (ComparePullRequest).

  OpenRepository is the one way a repository opens: it shows the frame
  that has it open already (or is opening it), else opens it in the
  shown frame while that one is empty, else in a new frame.

  The tabs show the frames, in the toolbar's tab strip on macOS and in
  the own title bar on Windows and GTK 3, a tab each with the
  frame's TabTitle and TabHint (UpdateTabs, whenever one changes, is
  shown, made or closed); File > New Tab (Cmd+T) and the plus make an
  empty one, File > Close Tab (Cmd+W), the cross and a middle click
  close one, Go > Next Tab and Previous Tab (Cmd+Shift+] and [, and
  Ctrl+Tab and Ctrl+Shift+Tab) step round them, and Cmd with a digit
  (Ctrl elsewhere) shows that tab, 9 the last one. Closing the last tab
  leaves an empty one. The repositories open in the tabs are kept in
  the settings (Tabs, ActiveTab) and open again at the next start. }

{$mode objfpc}{$H+}

{ The form draws its own title bar on Windows and GTK 3, and a row of tabs
  under the menu bar on Qt, as in umain. }
{$IF DEFINED(LCLWin32) OR DEFINED(LCLGtk3) OR DEFINED(LCLQt5) OR DEFINED(LCLQt6)}{$DEFINE OWNBAR}{$ENDIF}

interface

uses
  Classes, SysUtils, Types, Math, LCLType, Forms, Controls, Graphics, ExtCtrls, Menus,
  gittan.app, gittan.git, gittan.forge, gittan.forgepage, gittan.tabnames, umain, uforge,
  gittan.ext.host, gittan.exthost
  {$IFDEF LCLCocoa}, gittan.toolbar, gittan.titlebar, gittan.pinch, CocoaConfig{$ENDIF}
  {$IFDEF OWNBAR}, gittan.owntitlebar{$ENDIF}
  {$IFDEF LCLWin32}, gittan.wintitlebar{$ENDIF}
  {$IFDEF LCLGtk3}, gittan.gtktitlebar{$ENDIF};

type

  { TGittanWindow }

  TGittanWindow = class(TRepoWindow)
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    { A dialog the LCL centers on the screen (an exception's, and the
      message boxes of ATSynEdit and EControl) is centered on the window
      instead, as Gittan's own dialogs are. }
    procedure ModalBegin(Sender: TObject);
    procedure ShowWholeHint(var HintStr: string; var CanShow: boolean;
      var HintInfo: THintInfo);
    procedure FormDropFiles(Sender: TObject; const FileNames: array of string);
  private
    FFrames: TList;
    { The frames CloseFrameAsync is closing: its save question runs the
      message loop, where a second close of the same one may come. }
    FClosing: TList;
    { The frames to close once the wait they are in is over. }
    FCloseWaiting: TList;
    FCloseTimer: TTimer;
    FActive: TRepoFrame;
    FTitleBarHeight: integer;
    { The forge view, over the frame shown while FForgeShown; the pull
      request a card of it compares with once its clone, which the view
      asked to open, is open. }
    FForgeView: TForgeView;
    FForgeShown: boolean;
    {$IFDEF LCLGtk3}
    { Alt is down with no other key pressed since: its release opens the
      menu, as on Windows. }
    FAltAlone: boolean;
    {$ENDIF}
    { The shown frame's name when the strip was last updated: the
      caption follows when another tab makes it change. }
    FActiveName: string;
    { The forges' active accounts at the last look (CheckAccounts), and
      the timer that looks now and then besides the window's activation,
      for a switch in a terminal while Gittan is in front. }
    FAccountsKey: string;
    { The menu of the globe's right click (ForgeMenuClick). }
    FForgeMenu: TPopupMenu;
    FAccountTimer: TTimer;
    {$IFDEF LCLCocoa}
    { The toolbar on macOS 11 and later, nil before. }
    FToolbar: TGittanToolbar;
    {$ENDIF}
    {$IFDEF OWNBAR}
    { A TGittanWinTitleBar or a TGittanGtkTitleBar, above the frames. }
    FOwnBar: TGittanOwnTitleBar;
    {$ENDIF}
    function GetFrame(AIndex: integer): TRepoFrame;
    procedure SetupChrome;
    procedure PlaceWindow;
    procedure SavePlace;
    function StartRepository: string;
    function FirstSavedTab: string;
    procedure OpenAtStartAsync(Data: PtrInt);
    { Loads the extensions once the window is up, so their permission
      prompts come over it. }
    procedure LoadExtensionsAsync(Data: PtrInt);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormCloseQuery(Sender: TObject; var CanClose: boolean);
    procedure FormKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    {$IFDEF LCLGtk3}
    procedure FormKeyUp(Sender: TObject; var Key: word; Shift: TShiftState);
    {$ENDIF}
    procedure FormActivate(Sender: TObject);
    procedure LexersLoaded(Sender: TObject);
    procedure UpdateChecked(Sender: TObject; AManual: boolean);
    function FrameNames: TStringArray;
    procedure UpdateTabs;
    procedure ForgeTabsChange(Sender: TObject);
    procedure ForgeUserChange(Sender: TObject);
    procedure SaveTabs;
    procedure CloseFrameAsync(Data: PtrInt);
    procedure CloseTimerTimer(Sender: TObject);
    procedure TabSelect(Sender: TObject; AIndex: integer);
    procedure TabClose(Sender: TObject; AIndex: integer);
    procedure TabNew(Sender: TObject);
    procedure TabBack(Sender: TObject);
    procedure TabForward(Sender: TObject);
    procedure UpdateNav;
    procedure ForgeClick(Sender: TObject);
    procedure ForgeMenuClick(Sender: TObject);
    procedure ShowForgeView;
    procedure UpdateForgeChrome;
    function AccountsKey: string;
    procedure AccountTimerTimer(Sender: TObject);
  public
    procedure OpenRepository(const ADir: string; AOnOpened: TNotifyEvent = nil;
      AInto: TRepoFrame = nil);
      override;
    function HasOpen(const ARoot: string): boolean; override;
    function IsActive(AFrame: TRepoFrame): boolean; override;
    function TitleBarHeight: integer; override;
    function FrameName(AFrame: TRepoFrame): string; override;
    {$IFDEF OWNBAR}
    function OwnBar: TGittanOwnTitleBar; override;
    {$ENDIF}
    procedure FrameChanged(AFrame: TRepoFrame); override;
    procedure NavChanged(AFrame: TRepoFrame); override;
    procedure NewTab; override;
    procedure CloseFrame(AFrame: TRepoFrame); override;
    procedure StepTab(ADelta: integer); override;
    procedure ShowFrame(AFrame: TRepoFrame); override;
    procedure SettingsChanged(AFont: TFont; ATheme, ATabSize: integer; ATools: boolean);
      override;
    function FrameForRoot(const ARoot: string): TRepoFrame; override;
    function ShownFrame: TRepoFrame; override;
    function FrameAt(AIndex: integer): TRepoFrame; override;
    procedure ExtensionsChanged; override;
    function ForgeViewForge: string; override;
    procedure ExtDeliver(ASeq: integer; const AExtId, AJson: string); override;
    procedure RepoListChanged; override;
    procedure ShowRepoList; override;
    procedure CheckAccounts; override;
    procedure AskOpenRepository; override;
    procedure ShowSettings; override;
    procedure ShowAbout; override;
    procedure ShowHostingSettings; override;
    procedure RunInTerminal(const ACommand: string); override;
    function HasFrameFor(const ARepo: string): boolean; override;
    function ComparePullRequest(const APull: TGittanPullRequest;
      const AClone: string; ASince: boolean = False): boolean; override;
    procedure HideForgeView; override;
    {** A new, empty frame, shown. }
    function NewFrame: TRepoFrame;
    {** Shows AFrame and hides the one shown before. }
    procedure ActivateFrame(AFrame: TRepoFrame);
    function FrameCount: integer; override;
    property Frames[AIndex: integer]: TRepoFrame read GetFrame;
    property ActiveFrame: TRepoFrame read FActive;
  end;

var
  GittanWindow: TGittanWindow;

implementation

{$R *.lfm}

{ The terminal's view, which the keys of the tabs and of GTK 3's menu
  leave alone: off macOS, and on GTK 3 also when it is compiled on macOS
  to check it. }
uses
  {$IF NOT DEFINED(DARWIN) OR DEFINED(LCLGtk3)}gittan.termview, {$ENDIF}WSControls;

const
  { How often CheckAccounts looks besides the window's activation, in ms. }
  AccountPoll = 60000;

{$IFDEF OWNBAR}
resourcestring
  { The name the own title bar shows. }
  rsAppShortName = 'Gittan';
{$ENDIF}
resourcestring
  { The tooltips of the title bar's chevrons, with the keys. }
  {$IFDEF LCLCocoa}
  rsNavBackHint = 'Back (⌘[)';
  rsNavForwardHint = 'Forward (⌘])';
  {$ELSE}
  rsNavBackHint = 'Back (Alt+Left)';
  rsNavForwardHint = 'Forward (Alt+Right)';
  {$ENDIF}
  { The tip in the empty part of the tab strip: the command palette's
    key (Go > Command Palette...). }
  {$IFDEF LCLCocoa}
  rsPaletteTip = '⌘P for all actions';
  {$ELSE}
  rsPaletteTip = 'Ctrl+P for all actions';
  {$ENDIF}


{$IFDEF LCLCocoa}
var
  { A pinch has begun and no editor has taken it yet; the frame that
    took it last, compared only. }
  PinchFresh: boolean = False;
  PinchFrame: TControl = nil;

{ A pinch on the trackpad goes to the frame under the mouse, which zooms
  the editor it is over; its beginning is kept for the first editor it
  reaches. }
procedure WindowPinch(AMagnification: double; ABegan: boolean);
var
  Over, C: TControl;
begin
  if ABegan then
    PinchFresh := True;
  Over := FindControlAtPosition(Mouse.CursorPos, False);
  C := Over;
  while (C <> nil) and not (C is TRepoFrame) do
    C := C.Parent;
  if C = nil then
    Exit;
  { One that moves to another tab's frame starts afresh there. }
  if C <> PinchFrame then
    PinchFresh := True;
  if TRepoFrame(C).PinchZoom(Over, AMagnification, PinchFresh) then
  begin
    PinchFresh := False;
    PinchFrame := C;
  end;
end;
{$ENDIF}

procedure TGittanWindow.FormCreate(Sender: TObject);
var
  Lexers: boolean;
begin
  { First: everything below reads the settings. }
  CreateApp;
  { The extensions' host, before any of them loads. }
  SetExtHost(TGittanExtUIHost.Create(Self));
  FFrames := TList.Create;
  FClosing := TList.Create;
  FCloseWaiting := TList.Create;
  FCloseTimer := TTimer.Create(Self);
  FCloseTimer.Enabled := False;
  FCloseTimer.Interval := 100;
  FCloseTimer.OnTimer := @CloseTimerTimer;
  PlaceWindow;
  Application.AddOnModalBeginHandler(@ModalBegin);
  Application.AddOnShowHintHandler(@ShowWholeHint);
  KeyPreview := True;
  OnKeyDown := @FormKeyDown;
  {$IFDEF LCLGtk3}
  OnKeyUp := @FormKeyUp;
  {$ENDIF}
  OnActivate := @FormActivate;
  OnClose := @FormClose;
  OnCloseQuery := @FormCloseQuery;
  App.OnUpdateChecked := @UpdateChecked;
  App.Lexers.OnLoaded := @LexersLoaded;
  SetupChrome;
  { Before the first frame builds its Syntax menu, which takes the
    lexers loaded by then and gets the rest from LexersLoaded. }
  Lexers := App.Lexers.Load;
  { The first frame is made here, in FormCreate, so the form scales it
    to the screen with the rest afterwards (TCustomForm.AfterConstruction). }
  NewFrame;
  { The forge view after the first frame, scaled with it. }
  FForgeView := TForgeView.Create(Self);
  FForgeView.Visible := False;
  FForgeView.Align := alClient;
  FForgeView.Parent := Self;
  FForgeView.OnUserChange := @ForgeUserChange;
  FForgeView.Init(Self);
  FForgeView.OnTabsChange := @ForgeTabsChange;
  UpdateForgeChrome;
  FAccountsKey := AccountsKey;
  FAccountTimer := TTimer.Create(Self);
  FAccountTimer.Interval := AccountPoll;
  FAccountTimer.OnTimer := @AccountTimerTimer;
  FAccountTimer.Enabled := True;
  if not Lexers then
    FActive.ShowNoLexers;
  { The welcome view says what opens, rather than offer its buttons
    until it does. }
  if FirstSavedTab <> '' then
    FActive.ShowOpening(FirstSavedTab)
  else if StartRepository <> '' then
    FActive.ShowOpening(StartRepository);
  { The extensions before the repositories, so they see them open:
    LoadExtensionsAsync queues the opening once they are loaded, since a
    permission's question runs the message loop that would run it. }
  Application.QueueAsyncCall(@LoadExtensionsAsync, 0);
end;

{ The LCL shows a hint up to its first |, what follows being for a status
  bar. Gittan's hints have no second part, but hold shell lines, branch
  names and code, where a pipe cut off the rest of what would run. A
  control that gave a text of its own keeps it. }
procedure TGittanWindow.ShowWholeHint(var HintStr: string; var CanShow: boolean;
  var HintInfo: THintInfo);
var
  Control: TControl;
  Short: string;
begin
  Control := HintInfo.HintControl;
  Short := '';
  while (Control <> nil) and (Short = '') do
  begin
    Short := GetShortHint(Control.Hint);
    Control := Control.Parent;
  end;
  if HintStr <> Short then
    Exit;
  Control := HintInfo.HintControl;
  while (Control <> nil) and (Control.Hint = '') do
    Control := Control.Parent;
  if Control = nil then
    Exit;
  HintInfo.HideTimeout := HintInfo.HideTimeout +
    Application.HintHidePausePerChar * (Length(Control.Hint) - Length(HintStr));
  HintStr := Control.Hint;
end;

{ ShowModal tells the application before it shows the form, and the
  form is placed as it shows, so a hidden form still to be centered on
  the screen is the one about to show: centered on the window
  instead. On a second screen the dialog then comes up beside the
  window, not on the primary screen. }
procedure TGittanWindow.ModalBegin(Sender: TObject);
var
  i: integer;
  F: TCustomForm;
begin
  if not Visible or (WindowState = wsMinimized) then
    Exit;
  for i := 0 to Screen.CustomFormCount - 1 do
  begin
    F := Screen.CustomForms[i];
    if (F <> Self) and not F.Visible and (F.Position = poScreenCenter) then
      F.Position := poMainFormCenter;
  end;
end;

procedure TGittanWindow.FormDestroy(Sender: TObject);
var
  Frame: TRepoFrame;
begin
  Application.RemoveOnModalBeginHandler(@ModalBegin);
  Application.RemoveOnShowHintHandler(@ShowWholeHint);
  Application.RemoveAsyncCalls(Self);
  { The host is gone before the frames it reaches. }
  SetExtHost(nil);
  App.OnUpdateChecked := nil;
  App.Lexers.OnLoaded := nil;
  FActive := nil;
  { Each leaves the list before it is freed: its Destroy waits for its
    jobs, while the other frames' handlers run and walk the list
    (FrameNames, through their UpdateCaption). }
  while FFrames.Count > 0 do
  begin
    Frame := Frames[FFrames.Count - 1];
    FFrames.Delete(FFrames.Count - 1);
    Frame.Free;
  end;
  FreeAndNil(FForgeView);
  FreeAndNil(FFrames);
  FreeAndNil(FClosing);
  FCloseTimer.Enabled := False;
  FreeAndNil(FCloseWaiting);
  {$IFDEF LCLCocoa}
  FreeAndNil(FToolbar);
  {$ENDIF}
  { Last: the lexers go with it, which the frames' editors let go of. }
  FreeApp;
end;

{ The chrome comes before the frames, which keep their content clear of
  the strip under the title bar (TitleBarHeight).

  On macOS the toolbar first, since it makes the strip taller; then the
  content reaches under the title bar. On Windows and GTK 3 the window
  draws its title bar itself, with the name, the menus (those of the
  frame shown) and the caption buttons, above the frames. }
procedure TGittanWindow.SetupChrome;
begin
  {$IFDEF LCLCocoa}
  InstallPinch(Handle, @WindowPinch);
  FToolbar := TGittanToolbar.Install(Handle);
  if FToolbar <> nil then
  begin
    FToolbar.OnSelect := @TabSelect;
    FToolbar.OnClose := @TabClose;
    FToolbar.OnNew := @TabNew;
    FToolbar.OnForge := @ForgeClick;
    FToolbar.OnForgeMenu := @ForgeMenuClick;
    FToolbar.OnBack := @TabBack;
    FToolbar.OnForward := @TabForward;
    FToolbar.SetTip(rsPaletteTip);
  end;
  FTitleBarHeight := ExtendUnderTitleBar(Handle);
  {$ENDIF}
  {$IFDEF LCLWin32}
  FOwnBar := TGittanWinTitleBar.Create(Self);
  {$ENDIF}
  {$IFDEF LCLGtk3}
  FOwnBar := TGittanGtkTitleBar.Create(Self);
  {$ENDIF}
  {$IF DEFINED(LCLQt5) OR DEFINED(LCLQt6)}
  { Qt keeps the window's caption and menu bar; the tabs go under them. }
  FOwnBar := TGittanTabBar.Create(Self);
  {$ENDIF}
  {$IFDEF OWNBAR}
  FOwnBar.Title := rsAppShortName;
  FOwnBar.Align := alTop;
  FOwnBar.Parent := Self;
  FOwnBar.OnTabSelect := @TabSelect;
  FOwnBar.OnTabClose := @TabClose;
  FOwnBar.OnNewTab := @TabNew;
  FOwnBar.OnForge := @ForgeClick;
  FOwnBar.OnForgeMenu := @ForgeMenuClick;
  FOwnBar.OnBack := @TabBack;
  FOwnBar.OnForward := @TabForward;
  FOwnBar.SetTip(rsPaletteTip);
  {$ENDIF}
  {$IFDEF LCLWin32}
  InstallTitleBar(Self, TGittanWinTitleBar(FOwnBar));
  {$ENDIF}
  {$IFDEF LCLGtk3}
  InstallTitleBar(Self, TGittanGtkTitleBar(FOwnBar));
  {$ENDIF}
  {$IF DEFINED(LCLWin32) OR DEFINED(LCLGtk3)}
  FOwnBar.PinnedMenu := App.Settings.MenuBar;
  {$ENDIF}
end;

function TGittanWindow.GetFrame(AIndex: integer): TRepoFrame;
begin
  Result := TRepoFrame(FFrames[AIndex]);
end;

function TGittanWindow.FrameCount: integer;
begin
  Result := FFrames.Count;
end;

{ A frame has no owner, so several can share the name from its resource,
  and the window frees them itself. Its PixelsPerInch is set to the
  window's before it is placed, so placing it does not scale it (the
  controls Init makes would be left out); once Init has made them, the
  frame and all of them are scaled from 96 DPI together, as the form
  scales the first frame after FormCreate. }
function TGittanWindow.NewFrame: TRepoFrame;
var
  DesignPPI: integer;
begin
  Result := TRepoFrame.Create(nil);
  FFrames.Add(Result);
  DesignPPI := Result.DesignTimePPI;
  Result.PixelsPerInch := PixelsPerInch;
  Result.Visible := False;
  Result.Align := alClient;
  Result.Parent := Self;
  Result.Init(Self);
  if PixelsPerInch <> DesignPPI then
  begin
    Result.PixelsPerInch := DesignPPI;
    Result.AutoAdjustLayout(lapAutoAdjustForDPI, DesignPPI, PixelsPerInch, 0, 0);
  end;
  ActivateFrame(Result);
end;

{ Hides the native views of the controls in AParent that are not
  visible, for it was shown just now: since LCL issue #42363 a control
  hidden while its parent was, as the notice of a pull that ended in a
  tab in the background, keeps its view, which would come back with the
  parent as a picture nothing paints. }
procedure HideLeftViews(AParent: TWinControl);
var
  i: integer;
  Child: TWinControl;
begin
  for i := 0 to AParent.ControlCount - 1 do
  begin
    if not (AParent.Controls[i] is TWinControl) then
      Continue;
    Child := TWinControl(AParent.Controls[i]);
    if not Child.IsControlVisible and Child.HandleAllocated then
      TWSWinControlClass(Child.WidgetSetClass).ShowHide(Child);
    HideLeftViews(Child);
  end;
end;

{ Also what hides the forge view: the frame then takes the window back
  (Activated), the one under the view too. }
procedure TGittanWindow.ActivateFrame(AFrame: TRepoFrame);
var
  Old: TRepoFrame;
begin
  if (AFrame = FActive) and not FForgeShown then
    Exit;
  Old := FActive;
  FActive := AFrame;
  if FForgeShown then
  begin
    FForgeShown := False;
    FForgeView.Visible := False;
    FForgeView.Hidden;
  end;
  AFrame.Visible := True;
  HideLeftViews(AFrame);
  AFrame.BringToFront;
  if (Old <> nil) and (Old <> AFrame) then
    Old.Visible := False;
  AFrame.Activated;
  UpdateTabs;
  UpdateForgeChrome;
end;

{ The frame under the forge view counts as in the background: the view
  has the menu, the caption and the title bar meanwhile. }
function TGittanWindow.IsActive(AFrame: TRepoFrame): boolean;
begin
  Result := (AFrame <> nil) and (AFrame = FActive) and not FForgeShown;
end;

{ The globe: the forge view, or the frame under it again. }
procedure TGittanWindow.ForgeClick(Sender: TObject);
begin
  if FForgeShown then
    HideForgeView
  else
    ShowForgeView;
end;

{ A right click on the globe: the accounts of the forges' tools, to
  switch between, at the mouse (TForgeView.FillAccountMenu). }
procedure TGittanWindow.ForgeMenuClick(Sender: TObject);
begin
  if FForgeView = nil then
    Exit;
  if FForgeMenu = nil then
    FForgeMenu := TPopupMenu.Create(Self);
  FForgeView.FillAccountMenu(FForgeMenu.Items);
  FForgeMenu.PopUp;
end;

{ The view over the frame shown, with its menu (and the application
  menu's items on macOS), the forge's name as the caption and the
  title bar's shade whole, since no sidebar is under it. }
procedure TGittanWindow.ShowForgeView;
begin
  if FForgeShown or (FForgeView = nil) then
    Exit;
  FForgeShown := True;
  FForgeView.Visible := True;
  HideLeftViews(FForgeView);
  FForgeView.BringToFront;
  {$IFDEF LCLCocoa}
  CocoaConfigMenu.appMenu.customMenus := FForgeView.AppMenuItem;
  {$ENDIF}
  Menu := FForgeView.MainMenu;
  {$IFDEF OWNBAR}
  FOwnBar.SplitControl := nil;
  FOwnBar.Layout;
  {$ENDIF}
  {$IFDEF LCLGtk3}
  TGittanGtkTitleBar(FOwnBar).HideNativeMenu;
  {$ENDIF}
  Caption := FForgeView.Title;
  FForgeView.Shown;
  UpdateTabs;
  UpdateForgeChrome;
end;

procedure TGittanWindow.HideForgeView;
begin
  if FForgeShown and (FActive <> nil) then
    ActivateFrame(FActive);
end;

{ The globe in the chrome: always there, since the view has Batch with
  no forge too; filled while the view is shown, the user's picture in
  its place once the forge has given one, and the pull requests waiting
  for the user's review counted on it. }
procedure TGittanWindow.UpdateForgeChrome;
begin
  if FForgeView = nil then
    Exit;
  {$IFDEF LCLCocoa}
  if FToolbar <> nil then
    FToolbar.SetForge(True, FForgeShown, FForgeView.ChromeHint, FForgeView.Picture,
      FForgeView.ReviewCount);
  {$ENDIF}
  {$IFDEF OWNBAR}
  FOwnBar.SetForge(True, FForgeShown, FForgeView.ChromeHint, FForgeView.Picture,
    FForgeView.ReviewCount);
  {$ENDIF}
end;

procedure TGittanWindow.AskOpenRepository;
begin
  FActive.MenuOpenRepoClick(nil);
end;

procedure TGittanWindow.ShowSettings;
begin
  FActive.MenuSettingsClick(nil);
end;

procedure TGittanWindow.ShowAbout;
begin
  FActive.MenuAboutClick(nil);
end;

procedure TGittanWindow.ShowHostingSettings;
begin
  FActive.ShowHostingSettings;
end;

procedure TGittanWindow.RunInTerminal(const ACommand: string);
var
  Home: string;
begin
  { The home folder without its last delimiter, but / stays /. }
  Home := ExcludeTrailingPathDelimiter(GetUserDir);
  if Home = '' then
    Home := PathDelim;
  FActive.OpenTerminalIn(Home, ACommand);
end;

function TGittanWindow.HasFrameFor(const ARepo: string): boolean;
var
  i: integer;
begin
  Result := False;
  for i := 0 to FFrames.Count - 1 do
    if Frames[i].HoldsRepo(ARepo) then
      Exit(True);
end;

type
  { A pull request to be compared with once the clone it is in is open;
    several may be opening. The window owns it, for one that never is. }
  TClonePull = class(TComponent)
  public
    Pull: TGittanPullRequest;
    Since: boolean;
    { Sender is the frame the clone opened in (OpenRepository). }
    procedure Opened(Sender: TObject);
  end;

procedure TClonePull.Opened(Sender: TObject);
var
  Target: TRepoFrame;
begin
  Target := TRepoFrame(Sender);
  if Target.HasRemoteFor(Pull.Repo) then
    if Since then
      Target.ComparePullSince(Pull)
    else
      Target.ComparePull(Pull);
  Application.ReleaseComponent(Self);
end;

{ The frame with a remote for the pull request's repository, shown,
  compares with it; else its clone opens (in the frame that has it, the
  shown one while empty, or a new one) and compares once open. }
function TGittanWindow.ComparePullRequest(const APull: TGittanPullRequest;
  const AClone: string; ASince: boolean): boolean;
var
  Opening: TClonePull;
  i: integer;
begin
  Result := True;
  for i := 0 to FFrames.Count - 1 do
    if Frames[i].HasRemoteFor(APull.Repo) then
    begin
      ActivateFrame(Frames[i]);
      if ASince then
        Frames[i].ComparePullSince(APull)
      else
        Frames[i].ComparePull(APull);
      Exit;
    end;
  if AClone <> '' then
  begin
    Opening := TClonePull.Create(Self);
    Opening.Pull := APull;
    Opening.Since := ASince;
    OpenRepository(AClone, @Opening.Opened);
    Exit;
  end;
  Result := False;
end;

function TGittanWindow.TitleBarHeight: integer;
begin
  Result := FTitleBarHeight;
end;

{$IFDEF OWNBAR}
function TGittanWindow.OwnBar: TGittanOwnTitleBar;
begin
  Result := FOwnBar;
end;
{$ENDIF}

{ The root git names for ADir, which may be a folder inside the work tree,
  so a repository is found open whichever of its folders is asked for;
  '' when ADir is not in one (the frame then says so). }
function RepositoryRootOf(const ADir: string): string;
var
  Probe: TGittanRepo;
begin
  Result := '';
  Probe := TGittanRepo.Create;
  try
    if Probe.Open(ADir) then
      Result := Probe.Root;
  finally
    Probe.Free;
  end;
end;

function TGittanWindow.HasOpen(const ARoot: string): boolean;
var
  Root: string;
  i: integer;
begin
  Root := ExpandFileName(ExcludeTrailingPathDelimiter(ARoot));
  for i := 0 to FFrames.Count - 1 do
    if ((Frames[i].RepoRoot <> '') and
      SameFileName(ExpandFileName(ExcludeTrailingPathDelimiter(Frames[i].RepoRoot)), Root)) or
      ((Frames[i].OpeningRoot <> '') and
      SameFileName(ExpandFileName(ExcludeTrailingPathDelimiter(Frames[i].OpeningRoot)), Root)) then
      Exit(True);
  Result := False;
end;

procedure TGittanWindow.OpenRepository(const ADir: string; AOnOpened: TNotifyEvent;
  AInto: TRepoFrame);
var
  Root: string;
  Target: TRepoFrame;
  i: integer;
begin
  { One git for ADir; a frame opening keeps the root it was given, so
    the frames are compared by name alone. }
  Root := ExcludeTrailingPathDelimiter(RepositoryRootOf(ADir));
  if Root <> '' then
    for i := 0 to FFrames.Count - 1 do
      if SameFileName(ExcludeTrailingPathDelimiter(Frames[i].RepoRoot), Root) then
      begin
        ActivateFrame(Frames[i]);
        if Assigned(AOnOpened) then
          AOnOpened(Frames[i]);
        Exit;
      end
      else if SameFileName(Frames[i].OpeningRoot, Root) then
      begin
        { Called once it has opened, with the frame's own. }
        ActivateFrame(Frames[i]);
        Frames[i].WhenOpened(AOnOpened);
        Exit;
      end;
  { The frame asked for while it is blank (a clone's, which finished
    there), not brought to the front when it is behind another: what
    the user turned to meanwhile stays in front. }
  if (AInto <> nil) and (FFrames.IndexOf(AInto) >= 0) and AInto.IsBlank then
    Target := AInto
  else if (FActive <> nil) and FActive.IsBlank then
  begin
    Target := FActive;
    { Opened from the forge view: the frame takes the window back. }
    ActivateFrame(Target);
  end
  else
    Target := NewFrame;
  Target.OpenRepository(ADir, AOnOpened, Root);
end;

{ The folder on the command line, else the repository of the last run
  when there is no argument; empty for a file or nothing to open. }
function TGittanWindow.StartRepository: string;
begin
  Result := '';
  if ParamCount > 0 then
  begin
    if DirectoryExists(ParamStr(1)) then
      Result := ParamStr(1);
  end
  else if (App.Settings.Recent.Count > 0) and DirectoryExists(App.Settings.Recent[0]) then
    Result := App.Settings.Recent[0];
end;

{ The first of the last run's tabs whose folder is still there, '' for
  none (a drive not mounted, a folder moved). }
function TGittanWindow.FirstSavedTab: string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to App.Settings.Tabs.Count - 1 do
    if DirectoryExists(App.Settings.Tabs[i]) then
      Exit(App.Settings.Tabs[i]);
end;

{ Opening a repository runs some twenty git commands one after the other,
  which takes seconds on Windows, where a process is slow to start; queued
  from FormCreate it runs once the window is shown and painted. A folder
  or file dropped on the Dock icon at launch may be open or opening by
  then (FormDropFiles), and stays. }
procedure TGittanWindow.OpenAtStartAsync(Data: PtrInt);
var
  Tabs: TStringList;
  Shown, Dropped: TRepoFrame;
  i, Opened: integer;
begin
  { The tabs of the last run, the one shown then shown again; then
    gittan [file | folder] in its own tab, else, with no tabs kept (a
    settings file from before tabs), the repository of the last run. }
  Shown := nil;
  Opened := 0;
  { A path dropped on the Dock icon at launch is open or opening by now
    (FormDropFiles); the tabs of the last run come too, and it stays
    shown. }
  Dropped := nil;
  if not FActive.IsBlank then
    Dropped := FActive;
  Tabs := TStringList.Create;
  try
    Tabs.Assign(App.Settings.Tabs);
    for i := 0 to Tabs.Count - 1 do
      if DirectoryExists(Tabs[i]) then
      begin
        OpenRepository(Tabs[i]);
        Inc(Opened);
        if i = App.Settings.ActiveTab then
          Shown := FActive;
      end;
    if Dropped <> nil then
      ActivateFrame(Dropped)
    else
    begin
      if Shown <> nil then
        ActivateFrame(Shown);
      if ParamCount > 0 then
      begin
        if DirectoryExists(ParamStr(1)) then
          OpenRepository(ParamStr(1))
        else if FActive.IsBlank then
          FActive.OpenFile(ParamStr(1))
        else
          NewFrame.OpenFile(ParamStr(1));
      end
      else if (Opened = 0) and (StartRepository <> '') then
        OpenRepository(StartRepository);
    end;
  finally
    Tabs.Free;
  end;
  { None of it there: the welcome view gets its buttons back. }
  if FActive.IsBlank then
    FActive.ShowOpening('');
  { After the repositories, whose opening clears the banners. }
  FActive.CheckGitVersion;
  FActive.CheckSettingsReset;
end;

{ The window where it was, if that is still on a screen. The sizes are
  kept at 96 DPI: this runs in FormCreate, and the form scales its size
  and the frame's to the screen's after it, its place not. Else
  FirstShare of the main screen's work area, no smaller than the
  designed size and no larger than FirstMaxWidth by FirstMaxHeight, in
  its middle: the place in the screen's pixels, the size at 96 DPI for
  the form to scale. }
procedure TGittanWindow.PlaceWindow;
const
  { The share of the screen's work area a window with no place of its
    own takes. }
  FirstShare = 0.7;
  { At most this at 96 DPI, so it is not a band across a wide screen. }
  FirstMaxWidth = 1600;
  FirstMaxHeight = 1000;
var
  R, Area: TRect;
  W, H: integer;
  Placed: boolean;
begin
  Placed := False;
  if (App.Settings.Width > 0) and (App.Settings.Height > 0) then
  begin
    R := Rect(App.Settings.Left, App.Settings.Top, App.Settings.Left + App.Settings.Width,
      App.Settings.Top + App.Settings.Height);
    Placed := IntersectRect(R, R, Screen.DesktopRect) and (R.Width > 100) and
      (R.Height > 100);
    if Placed then
      SetBounds(App.Settings.Left, App.Settings.Top, App.Settings.Width, App.Settings.Height);
  end;
  if not Placed then
  begin
    Area := Screen.PrimaryMonitor.WorkareaRect;
    W := Min(Area.Width, Max(Scale96ToScreen(Width), Min(Scale96ToScreen(FirstMaxWidth),
      Round(Area.Width * FirstShare))));
    H := Min(Area.Height, Max(Scale96ToScreen(Height), Min(Scale96ToScreen(FirstMaxHeight),
      Round(Area.Height * FirstShare))));
    SetBounds(Area.Left + (Area.Width - W) div 2, Area.Top + (Area.Height - H) div 2,
      MulDiv(W, 96, Screen.PixelsPerInch), MulDiv(H, 96, Screen.PixelsPerInch));
  end;
  if App.Settings.Maximized then
    WindowState := wsMaximized;
end;

{ The place and size go in the settings at 96 DPI; a maximized window
  keeps the place it is restored to. }
procedure TGittanWindow.SavePlace;
begin
  App.Settings.Maximized := WindowState = wsMaximized;
  if App.Settings.Maximized then
  begin
    App.Settings.Left := RestoredLeft;
    App.Settings.Top := RestoredTop;
    App.Settings.Width := RestoredWidth;
    App.Settings.Height := RestoredHeight;
  end
  else
  begin
    App.Settings.Left := Left;
    App.Settings.Top := Top;
    App.Settings.Width := Width;
    App.Settings.Height := Height;
  end;
  App.Settings.Width := MulDiv(App.Settings.Width, 96, Screen.PixelsPerInch);
  App.Settings.Height := MulDiv(App.Settings.Height, 96, Screen.PixelsPerInch);
end;

{ Every frame saves its own, the shown one last: the view options in
  the settings are its. Each writes the settings. }
procedure TGittanWindow.FormClose(Sender: TObject; var CloseAction: TCloseAction);
var
  Walk: TList;
  i: integer;
begin
  SavePlace;
  SaveTabs;
  { A copy: a frame's close may run the message loop, where a queued
    CloseFrameAsync takes a frame out of FFrames. One gone meanwhile is
    passed over. }
  Walk := TList.Create;
  try
    Walk.Assign(FFrames);
    for i := 0 to Walk.Count - 1 do
      if (Walk[i] <> Pointer(FActive)) and (FFrames.IndexOf(Walk[i]) >= 0) then
        TRepoFrame(Walk[i]).FormClose(Sender, CloseAction);
  finally
    Walk.Free;
  end;
  if FActive <> nil then
    FActive.FormClose(Sender, CloseAction);
end;

{ A frame with unsaved changes is shown before it asks. Once all may
  close, the frame shown before is shown again, so the tabs are saved
  with it active and its view options are the ones kept. }
procedure TGittanWindow.FormCloseQuery(Sender: TObject; var CanClose: boolean);
var
  Walk: TList;
  Frame: TRepoFrame;
  i: integer;
  Shown: TRepoFrame;
begin
  Shown := FActive;
  FActive.FormCloseQuery(Sender, CanClose);
  { A copy: a save question runs the message loop, where a queued
    CloseFrameAsync takes a frame out of FFrames. One gone meanwhile is
    passed over. }
  Walk := TList.Create;
  try
    Walk.Assign(FFrames);
    for i := 0 to Walk.Count - 1 do
    begin
      if not CanClose then
        Exit;
      Frame := TRepoFrame(Walk[i]);
      if (Frame <> Shown) and (FFrames.IndexOf(Frame) >= 0) then
      begin
        if Frame.NeedsSave then
          ActivateFrame(Frame);
        Frame.FormCloseQuery(Sender, CanClose);
      end;
    end;
  finally
    Walk.Free;
  end;
  if CanClose and (FActive <> Shown) and (FFrames.IndexOf(Shown) >= 0) then
    ActivateFrame(Shown);
end;

{ The shown frame's keys; on GTK Alt and a letter shows the menu bar
  with the menu of that accelerator open, as the native menu bar would
  have before the bar hid its names. }
procedure TGittanWindow.FormKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
var
  Index: integer;
begin
  { Cmd with a digit (Ctrl elsewhere) shows that tab, 9 the last one, as
    in a web browser; no menu item has those keys. Not Ctrl in the
    terminal, where Ctrl+2 and Ctrl+6 are keys of their own (NUL, RS)
    that the shell's programs read. }
  if (Key >= VK_1) and (Key <= VK_9) and (Shift * [ssShift, ssAlt, ssCtrl, ssMeta] =
    [{$IFDEF DARWIN}ssMeta{$ELSE}ssCtrl{$ENDIF}])
    {$IFNDEF DARWIN} and not (Screen.ActiveControl is TGittanTermView){$ENDIF} then
  begin
    { The forge view's tabs while it is shown, which the strip has. }
    if FForgeShown then
    begin
      if Key = VK_9 then
        FForgeView.SelectTab(FForgeView.TabCount - 1)
      else
        FForgeView.SelectTab(Key - VK_1);
      Key := 0;
      Exit;
    end;
    if Key = VK_9 then
      Index := FFrames.Count - 1
    else
      Index := Key - VK_1;
    { A digit past the last tab is left to the control with the focus. }
    if (Index >= 0) and (Index < FFrames.Count) then
    begin
      ActivateFrame(Frames[Index]);
      Key := 0;
    end;
    Exit;
  end;
  if (Key = VK_TAB) and (Shift * [ssCtrl, ssAlt, ssMeta] = [ssCtrl]) then
  begin
    if ssShift in Shift then
      StepTab(-1)
    else
      StepTab(1);
    Key := 0;
    Exit;
  end;
  { The menu bar Alt showed takes the keys itself. }
  {$IFDEF OWNBAR}
  if not FOwnBar.MenuActive then
  {$ENDIF}
  begin
    if FForgeShown then
      FForgeView.FormKeyDown(Sender, Key, Shift)
    else
      FActive.FormKeyDown(Sender, Key, Shift);
  end;
  {$IFDEF LCLGtk3}
  FAltAlone := (Key in [VK_MENU, VK_LMENU, VK_RMENU]) and (Shift * [ssCtrl, ssShift, ssMeta] = []);
  { F10 opens the menu, as GNOME's primary menu and Windows' menu bar;
    not in the terminal, whose programs read F10. }
  if (Key = VK_F10) and (Shift = []) and
    not (Screen.ActiveControl is TGittanTermView) then
  begin
    FOwnBar.OpenMenu;
    Key := 0;
  end;
  { Alt+letter opens the menu it underlines; not in the terminal either,
    where it is ESC and the letter (Alt+F a word forward). }
  if (Key <> 0) and (Shift * [ssAlt, ssCtrl, ssShift, ssMeta] = [ssAlt]) and
    (Key >= VK_A) and (Key <= VK_Z) and
    not (Screen.ActiveControl is TGittanTermView) and FOwnBar.OpenMenuByKey(Chr(Key)) then
    Key := 0;
  {$ENDIF}
end;

{$IFDEF LCLGtk3}
{ Alt let go with no key pressed with it shows the menu bar, or hides
  it again. }
procedure TGittanWindow.FormKeyUp(Sender: TObject; var Key: word; Shift: TShiftState);
begin
  if (Key in [VK_MENU, VK_LMENU, VK_RMENU]) and FAltAlone then
  begin
    FAltAlone := False;
    FOwnBar.OpenMenu;
    Key := 0;
  end;
end;
{$ENDIF}

procedure TGittanWindow.FormActivate(Sender: TObject);
begin
  {$IFDEF LCLGtk3}
  { An Alt held while the window was left (Alt+Tab) is not one alone. }
  FAltAlone := False;
  {$ENDIF}
  FActive.FormActivate(Sender);
  CheckAccounts;
end;

{ Every forge's active accounts, by its name. Reads the tools' files
  only when they changed, so it is cheap enough for a timer. }
function TGittanWindow.AccountsKey: string;
var
  Forge: TGittanForgeClass;
begin
  Result := '';
  for Forge in RegisteredForges do
    Result := Result + Forge.Name + ':'#10 + ActiveAccountsKey(Forge.Accounts);
end;

procedure TGittanWindow.AccountTimerTimer(Sender: TObject);
begin
  CheckAccounts;
end;

{ The shown tab last, as in SettingsChanged. }
procedure TGittanWindow.CheckAccounts;
var
  Key: string;
  i: integer;
begin
  Key := AccountsKey;
  if Key = FAccountsKey then
    Exit;
  FAccountsKey := Key;
  for i := 0 to FFrames.Count - 1 do
    if Frames[i] <> FActive then
      Frames[i].AccountChanged;
  if FActive <> nil then
    FActive.AccountChanged;
  if FForgeView <> nil then
    FForgeView.AccountChanged;
end;

{ Also how Cocoa hands over a path Gittan is asked to open (the gittan
  command, the Dock icon): a folder opens as a repository, a file in
  the frame shown. }
procedure TGittanWindow.FormDropFiles(Sender: TObject; const FileNames: array of string);
begin
  if FActive <> nil then
    FActive.FormDropFiles(Sender, FileNames);
end;

procedure TGittanWindow.LexersLoaded(Sender: TObject);
var
  i: integer;
begin
  for i := 0 to FFrames.Count - 1 do
    Frames[i].LexersLoaded(Sender);
end;

{ Every frame shows the badge; only the shown one answers the menu. }
procedure TGittanWindow.UpdateChecked(Sender: TObject; AManual: boolean);
var
  i: integer;
begin
  for i := 0 to FFrames.Count - 1 do
    if Frames[i] = FActive then
      Frames[i].UpdateChecked(Sender, AManual)
    else if App.UpdateOk then
      Frames[i].ShowUpdateBadge;
end;

procedure TGittanWindow.FrameChanged(AFrame: TRepoFrame);
begin
  UpdateTabs;
end;

procedure TGittanWindow.NavChanged(AFrame: TRepoFrame);
begin
  if AFrame = FActive then
    UpdateNav;
end;

{ The chevrons go back and forward in the frame shown; they are dim
  while the forge view is shown, which has no places of its own. }
procedure TGittanWindow.UpdateNav;
var
  Back, Forward: boolean;
begin
  Back := (FActive <> nil) and not FForgeShown and FActive.CanGoBack;
  Forward := (FActive <> nil) and not FForgeShown and FActive.CanGoForward;
  {$IFDEF LCLCocoa}
  if FToolbar <> nil then
    FToolbar.SetNav(Back, Forward, rsNavBackHint, rsNavForwardHint);
  {$ENDIF}
  {$IFDEF OWNBAR}
  FOwnBar.SetNav(Back, Forward, rsNavBackHint, rsNavForwardHint);
  {$ENDIF}
end;

procedure TGittanWindow.TabBack(Sender: TObject);
begin
  if (FActive <> nil) and not FForgeShown then
    FActive.GoBack;
end;

procedure TGittanWindow.TabForward(Sender: TObject);
begin
  if (FActive <> nil) and not FForgeShown then
    FActive.GoForward;
end;

{ The frames' names, left to right: the folder of each repository (or
  the file open without one), with its parents in front while another
  tab's has the same name (DistinctNames); New Tab for an empty one. }
function TGittanWindow.FrameNames: TStringArray;
var
  Paths: TStringArray;
  i: integer;
begin
  Paths := nil;
  SetLength(Paths, FFrames.Count);
  for i := 0 to FFrames.Count - 1 do
    Paths[i] := Frames[i].TabHint;
  Result := DistinctNames(Paths);
  for i := 0 to FFrames.Count - 1 do
    if Result[i] = '' then
      Result[i] := Frames[i].TabTitle;
end;

function TGittanWindow.FrameName(AFrame: TRepoFrame): string;
var
  i: integer;
begin
  i := FFrames.IndexOf(AFrame);
  if i < 0 then
    Exit(AFrame.TabTitle);
  Result := FrameNames[i];
end;

{ The strip shows the frames, or the forge view's own tabs while it is
  shown, which cannot be closed or added to. }
procedure TGittanWindow.UpdateTabs;
var
  Captions, Hints: TStringArray;
  Marks, Exts: TBooleanDynArray;
  i: integer;
begin
  if (csDestroying in ComponentState) or (FFrames = nil) then
    Exit;
  UpdateNav;
  if FForgeShown then
  begin
    i := FForgeView.Tabs(Captions, Hints, Marks, Exts);
    {$IFDEF LCLCocoa}
    if FToolbar <> nil then
      FToolbar.SetTabs(Captions, Hints, Marks, Exts, i, True);
    {$ENDIF}
    {$IFDEF OWNBAR}
    FOwnBar.SetTabs(Captions, Hints, Marks, Exts, i, True);
    {$ENDIF}
    Exit;
  end;
  Captions := FrameNames;
  Hints := nil;
  SetLength(Hints, FFrames.Count);
  Marks := nil;
  SetLength(Marks, FFrames.Count);
  for i := 0 to FFrames.Count - 1 do
  begin
    Hints[i] := Frames[i].TabHint;
    Marks[i] := Frames[i].HasNews;
  end;
  i := FFrames.IndexOf(FActive);
  { A tab opened or closed may change the shown one's name; its
    UpdateCaption comes back here, with the name as kept. }
  if (i >= 0) and (Captions[i] <> FActiveName) then
  begin
    FActiveName := Captions[i];
    FActive.UpdateCaption;
  end;
  {$IFDEF LCLCocoa}
  if FToolbar <> nil then
    FToolbar.SetTabs(Captions, Hints, Marks, [], i);
  {$ENDIF}
  {$IFDEF OWNBAR}
  FOwnBar.SetTabs(Captions, Hints, Marks, [], i);
  {$ENDIF}
end;

{ The repositories open in the tabs, left to right, and the shown one's
  place among them; one still opening counts (a quit right after start),
  a tab without one is left out. }
procedure TGittanWindow.SaveTabs;
var
  i: integer;
  Root: string;
begin
  App.Settings.Tabs.Clear;
  App.Settings.ActiveTab := 0;
  for i := 0 to FFrames.Count - 1 do
  begin
    Root := Frames[i].RepoRoot;
    if Root = '' then
      Root := Frames[i].OpeningRoot;
    if Root = '' then
      Continue;
    if Frames[i] = FActive then
      App.Settings.ActiveTab := App.Settings.Tabs.Count;
    App.Settings.Tabs.Add(Root);
  end;
end;

{ An empty tab (the welcome view) is shown rather than a second one
  like it, as File > Repository List does. }
procedure TGittanWindow.NewTab;
var
  i: integer;
begin
  HideForgeView;
  for i := 0 to FFrames.Count - 1 do
    if Frames[i].IsBlank then
    begin
      { A new tab says nothing of a repository that did not open in it. }
      Frames[i].ClearOpenError;
      ShowFrame(Frames[i]);
      Exit;
    end;
  NewFrame;
end;

{ From the message loop: the menu item that asks is the frame's own. }
procedure TGittanWindow.CloseFrame(AFrame: TRepoFrame);
begin
  Application.QueueAsyncCall(@CloseFrameAsync, PtrInt(AFrame));
end;

{ The frames whose closing waits; one gone meanwhile is not in FFrames,
  which CloseFrameAsync asks first. }
procedure TGittanWindow.CloseTimerTimer(Sender: TObject);
var
  Waiting: array of PtrInt;
  i: integer;
begin
  FCloseTimer.Enabled := False;
  Waiting := nil;
  SetLength(Waiting, FCloseWaiting.Count);
  for i := 0 to High(Waiting) do
    Waiting[i] := PtrInt(FCloseWaiting[i]);
  FCloseWaiting.Clear;
  for i := 0 to High(Waiting) do
    CloseFrameAsync(Waiting[i]);
end;

{ A frame with unsaved changes is shown before it asks, and stays when
  they are kept. It saves what closing the window saves, and the tab to
  its right is shown, else the one to its left, else a new empty one. }
procedure TGittanWindow.CloseFrameAsync(Data: PtrInt);
var
  Frame, Neighbour: TRepoFrame;
  Index, i: integer;
  CanClose: boolean;
  CloseAction: TCloseAction;
begin
  Frame := TRepoFrame(Data);
  Index := FFrames.IndexOf(Frame);
  if (Index < 0) or (FClosing.IndexOf(Frame) >= 0) then
    Exit;
  { Asked from inside a wait of the frame's that runs the message loop
    (a file loading, a parse): freed now, it would go on in freed
    memory once the wait returns. Asked again by the timer until the
    wait is over; a call queued at once would run in a tight loop. }
  if Frame.InNestedLoop then
  begin
    if FCloseWaiting.IndexOf(Frame) < 0 then
      FCloseWaiting.Add(Frame);
    FCloseTimer.Enabled := True;
    Exit;
  end;
  if Frame.NeedsSave then
    ActivateFrame(Frame);
  CanClose := True;
  FClosing.Add(Frame);
  try
    Frame.FormCloseQuery(Self, CanClose);
  finally
    FClosing.Remove(Frame);
  end;
  if not CanClose then
    Exit;
  { The dialog above runs the message loop, where a second close of
    this frame may have run. }
  Index := FFrames.IndexOf(Frame);
  if Index < 0 then
    Exit;
  CloseAction := caFree;
  Frame.FormClose(Self, CloseAction);
  FFrames.Delete(Index);
  { An open it asked another frame for no longer calls it back. }
  for i := 0 to FFrames.Count - 1 do
    Frames[i].DropCallbacksOf(Frame);
  if Frame = FActive then
  begin
    FActive := nil;
    if Index < FFrames.Count then
      Neighbour := Frames[Index]
    else if Index > 0 then
      Neighbour := Frames[Index - 1]
    else
      Neighbour := nil;
    if Neighbour <> nil then
      ActivateFrame(Neighbour)
    else
      NewFrame;
  end;
  Frame.Free;
  UpdateTabs;
end;

procedure TGittanWindow.StepTab(ADelta: integer);
var
  Index: integer;
begin
  if FForgeShown then
  begin
    FForgeView.StepTab(ADelta);
    Exit;
  end;
  if FFrames.Count < 2 then
    Exit;
  Index := FFrames.IndexOf(FActive) + ADelta;
  Index := ((Index mod FFrames.Count) + FFrames.Count) mod FFrames.Count;
  ActivateFrame(Frames[Index]);
end;

{ The shown tab last, so its view is the one read again last. }
procedure TGittanWindow.SettingsChanged(AFont: TFont; ATheme, ATabSize: integer;
  ATools: boolean);
var
  i: integer;
begin
  for i := 0 to FFrames.Count - 1 do
    if Frames[i] <> FActive then
      Frames[i].SettingsChanged(AFont, ATheme, ATabSize, ATools);
  if FActive <> nil then
    FActive.SettingsChanged(AFont, ATheme, ATabSize, ATools);
  { What needs attention may have changed. }
  if FForgeView <> nil then
    FForgeView.ReloadFilters;
  { The forge view's forge too; gone, the view keeps Batch alone. }
  if ATools and (FForgeView <> nil) then
  begin
    FForgeView.SettingsChanged;
    if FForgeShown then
    begin
      Caption := FForgeView.Title;
      UpdateTabs;
    end;
    UpdateForgeChrome;
  end;
end;

procedure TGittanWindow.ShowFrame(AFrame: TRepoFrame);
begin
  if FFrames.IndexOf(AFrame) >= 0 then
    ActivateFrame(AFrame);
end;

function TGittanWindow.FrameForRoot(const ARoot: string): TRepoFrame;
var
  Root: string;
  i: integer;
begin
  Result := nil;
  if ARoot = '' then
    Exit;
  Root := ExpandFileName(ExcludeTrailingPathDelimiter(ARoot));
  for i := 0 to FFrames.Count - 1 do
    if (Frames[i].RepoRoot <> '') and
      SameFileName(ExpandFileName(ExcludeTrailingPathDelimiter(Frames[i].RepoRoot)), Root) then
      Exit(Frames[i]);
end;

function TGittanWindow.ShownFrame: TRepoFrame;
begin
  Result := FActive;
end;

function TGittanWindow.FrameAt(AIndex: integer): TRepoFrame;
begin
  Result := Frames[AIndex];
end;

procedure TGittanWindow.ExtensionsChanged;
var
  i: integer;
begin
  for i := 0 to FFrames.Count - 1 do
    Frames[i].QueueRebuildExtMenu;
  if FForgeView <> nil then
    FForgeView.ExtensionsChanged;
end;

function TGittanWindow.ForgeViewForge: string;
begin
  if FForgeShown and (FForgeView <> nil) then
    Result := FForgeView.ForgeName
  else
    Result := '';
end;

procedure TGittanWindow.ExtDeliver(ASeq: integer; const AExtId, AJson: string);
begin
  if FForgeView <> nil then
    FForgeView.ExtDeliver(ASeq, AExtId, AJson);
end;

procedure TGittanWindow.RepoListChanged;
var
  i: integer;
begin
  for i := 0 to FFrames.Count - 1 do
    Frames[i].RepoListChanged;
end;

procedure TGittanWindow.ShowRepoList;
var
  i: integer;
begin
  HideForgeView;
  if ShownFrame.IsBlank then
    Exit;
  for i := 0 to FFrames.Count - 1 do
    if Frames[i].IsBlank then
    begin
      ShowFrame(Frames[i]);
      Exit;
    end;
  NewTab;
end;

procedure TGittanWindow.LoadExtensionsAsync(Data: PtrInt);
begin
  try
    App.Extensions.Load;
  finally
    Application.QueueAsyncCall(@OpenAtStartAsync, 0);
  end;
end;

procedure TGittanWindow.ForgeTabsChange(Sender: TObject);
begin
  if FForgeShown then
    UpdateTabs;
end;

procedure TGittanWindow.ForgeUserChange(Sender: TObject);
begin
  UpdateForgeChrome;
end;

procedure TGittanWindow.TabSelect(Sender: TObject; AIndex: integer);
begin
  if FForgeShown then
    FForgeView.SelectTab(AIndex)
  else if (AIndex >= 0) and (AIndex < FFrames.Count) then
    ActivateFrame(Frames[AIndex]);
end;

procedure TGittanWindow.TabClose(Sender: TObject; AIndex: integer);
begin
  if FForgeShown then
    Exit;
  if (AIndex >= 0) and (AIndex < FFrames.Count) then
    CloseFrame(Frames[AIndex]);
end;

procedure TGittanWindow.TabNew(Sender: TObject);
begin
  NewTab;
end;

end.
