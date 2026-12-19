unit gittan.exthost;

{** The extension host of the window (gittan.ext.host): what an
  extension's dialogs, errors and permission prompt show, the open
  repositories a command and the natives act on, and the window's status
  bar, banners and change view for what an extension puts there. The
  window makes one in its FormCreate and gives it to the engine
  (SetExtHost) before the extensions load, and takes it back (SetExtHost
  nil) in its FormDestroy, before the frames go. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Dialogs, gittan.ext.host, gittan.ext.perm,
  gittan.git, gittan.reviews, umain;

type

  { TGittanExtUIHost }

  TGittanExtUIHost = class(TGittanExtHost)
  private
    FWindow: TRepoWindow;
    {** The frame that has ARoot open, the shown one for '' or an
      unknown root; nil before any frame. }
    function FrameOf(const ARoot: string): TRepoFrame;
  public
    constructor Create(AWindow: TRepoWindow);
    procedure Alert(const AName, AText: string); override;
    function Confirm(const AName, AText: string): boolean; override;
    function Prompt(const AName, ACaption, AText, ADefault: string; out AValue: string): boolean; override;
    function Message(const AName, ATitle, AText: string; AKind: TExtMessageKind;
      const AButtons: array of string; ADefault, ACancel: integer): integer; override;
    function Select(const AName, ACaption, AText: string; const AOptions: array of string): integer; override;
    procedure ShowLog(const AName, ATitle, AText: string); override;
    procedure ReportError(const ATitle, ADetail: string); override;
    function AskPermission(const AName, AFile, AAuthor: string;
      const ARequested: TExtPermSet; const APaths: TStringArray): boolean; override;
    procedure Pump; override;
    function Terminated: boolean; override;
    function ActiveRoot: string; override;
    function RepoFor(const ARoot: string): TGittanRepo; override;
    function StatsFor(const ARoot: string): TGittanFileStats; override;
    procedure AddCard(const ARoot: string; const ACard: TGittanReviewThread); override;
    procedure ClearCards(const ARoot, AExtId: string); override;
    procedure SetStatus(const ARoot, AText: string; ASeconds: integer); override;
    procedure Notify(const ARoot, AName, ATitle, ADetail: string; AError: boolean); override;
    procedure OpenFile(const ARoot, APath: string; ALine: integer); override;
    procedure CommandsChanged; override;
    function ForgeViewForge: string; override;
    procedure Deliver(ASeq: integer; const AExtId, AJson: string); override;
  end;

implementation

uses
  StrUtils, gittan.askdlg, gittan.app, gittan.ext.fs;

resourcestring
  rsExtMessage = 'Extension';
  rsExtNamedTitle = '%s: %s';
  rsExtQuestion = 'Extension question';
  rsExtOK = 'OK';
  rsExtFrom = 'From the extension %s';
  rsExtFromSome = 'From an extension';
  rsExtError = 'Extension error';
  rsExtPermTitle = 'An extension asks for permissions';
  rsExtPermText = '%s' + LineEnding + LineEnding + 'File: %s' + LineEnding;
  rsExtPermAuthor = 'Author: %s' + LineEnding;
  rsExtPermRequested = LineEnding + 'It asks for:' + LineEnding;
  rsExtPermReadOnly = ' (read only)';
  rsExtPermPrograms = '    It may change files that make other programs run, such as git hooks or a ' +
    'shell''s startup files.';
  rsExtPermBaseline = LineEnding + 'Every extension may %s.' + LineEnding +
    LineEnding + 'Load it with these permissions? Gittan asks again when the file changes.';
  rsExtPermAllow = 'Load';
  rsExtPermDeny = 'Do Not Load';

constructor TGittanExtUIHost.Create(AWindow: TRepoWindow);
begin
  inherited Create;
  FWindow := AWindow;
end;

function TGittanExtUIHost.FrameOf(const ARoot: string): TRepoFrame;
begin
  Result := nil;
  if FWindow = nil then
    Exit;
  if ARoot <> '' then
    Result := FWindow.FrameForRoot(ARoot);
  if Result = nil then
    Result := FWindow.ShownFrame;
end;

{ The line at the left of an extension's dialog's buttons, with the
  puzzle piece (AskDlgFrom), so it cannot pass for one of Gittan's own. }
function FromLine(const AName: string): string;
begin
  if AName <> '' then
    Result := Format(rsExtFrom, [AName])
  else
    Result := rsExtFromSome;
end;

{ alert and confirm have no title of their own: the extension's name
  heads the text. }
procedure TGittanExtUIHost.Alert(const AName, AText: string);
var
  Title: string;
begin
  Title := AName;
  if Title = '' then
    Title := rsExtMessage;
  AskDlgFrom(Title, AText, mtInformation, [mrOK, 'IsDefault', 'IsCancel'],
    FromLine(AName));
end;

function TGittanExtUIHost.Confirm(const AName, AText: string): boolean;
var
  Title: string;
begin
  Title := AName;
  if Title = '' then
    Title := rsExtQuestion;
  Result := AskDlgFrom(Title, AText, mtConfirmation, [mrYes, mrNo],
    FromLine(AName)) = mrYes;
end;

function TGittanExtUIHost.Prompt(const AName, ACaption, AText, ADefault: string;
  out AValue: string): boolean;
begin
  AValue := ADefault;
  Result := AskText(ACaption, AText, AValue, nil, '', FromLine(AName), True);
  if not Result then
    AValue := '';
end;

{ The extension's title heads the text (its name when it gives none, as
  alert's), and the line at the left of the buttons names the extension,
  so a message cannot pass for one of Gittan's own. A button's modal result is ButtonBase plus its index, above the
  LCL's own, so Escape and the close box without a cancel button
  (mrCancel) answer -1. }
function TGittanExtUIHost.Message(const AName, ATitle, AText: string;
  AKind: TExtMessageKind; const AButtons: array of string;
  ADefault, ACancel: integer): integer;
const
  ButtonBase = 1000;
  Kinds: array[TExtMessageKind] of TMsgDlgType =
    (mtInformation, mtWarning, mtError, mtConfirmation);
var
  Caption, Text: string;
  Labels: array of string;
  Args: array of TVarRec;
  i, n: integer;
  Pressed: TModalResult;

  procedure Put(const AValue: TVarRec);
  begin
    SetLength(Args, Length(Args) + 1);
    Args[High(Args)] := AValue;
  end;

  procedure PutInt(AValue: integer);
  var
    V: TVarRec;
  begin
    V := Default(TVarRec);
    V.VType := vtInteger;
    V.VInteger := AValue;
    Put(V);
  end;

  procedure PutStr(const AValue: string);
  var
    V: TVarRec;
  begin
    V := Default(TVarRec);
    V.VType := vtAnsiString;
    V.VAnsiString := Pointer(AValue);
    Put(V);
  end;

begin
  Caption := ATitle;
  Text := AText;
  if Text = '' then
  begin
    { A title alone is the text, under the name as alert's. }
    Text := Caption;
    Caption := '';
  end;
  if Caption = '' then
    Caption := AName;
  if Caption = '' then
    Caption := rsExtMessage;
  { The labels are kept in Labels while Args points at them. }
  Labels := nil;
  Args := nil;
  if Length(AButtons) = 0 then
  begin
    SetLength(Labels, 1);
    Labels[0] := rsExtOK;
  end
  else
  begin
    SetLength(Labels, Length(AButtons));
    for i := 0 to High(AButtons) do
      Labels[i] := AButtons[i];
  end;
  for i := 0 to High(Labels) do
  begin
    PutInt(ButtonBase + i);
    PutStr(Labels[i]);
    if i = ADefault then
      PutStr('IsDefault');
    if i = ACancel then
      PutStr('IsCancel');
  end;
  Pressed := AskDlgFrom(Caption, Text, Kinds[AKind], Args, FromLine(AName));
  n := Pressed - ButtonBase;
  if (n >= 0) and (n <= High(Labels)) then
    Result := n
  else
    Result := -1;
end;

function TGittanExtUIHost.Select(const AName, ACaption, AText: string;
  const AOptions: array of string): integer;
var
  List: TStringList;
  Option: string;
begin
  List := TStringList.Create;
  try
    for Option in AOptions do
      List.Add(Option);
    { First, where no text of the extension's can push it off. }
    Result := InputCombo(ACaption, FromLine(AName) + LineEnding + AText, List);
  finally
    List.Free;
  end;
end;

procedure TGittanExtUIHost.ShowLog(const AName, ATitle, AText: string);
begin
  AskDlgFrom(ATitle, AText, mtInformation, [mrOK, 'IsDefault', 'IsCancel'],
    FromLine(AName));
end;

procedure TGittanExtUIHost.ReportError(const ATitle, ADetail: string);
var
  Frame: TRepoFrame;
begin
  Frame := FrameOf('');
  { The forge view lies over the frame's banner, as for Notify. }
  if (Frame <> nil) and (FWindow.ForgeViewForge = '') then
    Frame.ExtNotify(ATitle, ADetail, True)
  else
    TellDlg(rsExtError, ATitle + LineEnding + ADetail, mtError);
end;

{ APath indented under its permission, on more lines when it is long,
  broken after a separator: the dialog's label breaks at blanks alone and
  would cut off a path that has none, which is what the user approves. }
function WrapPath(const APath: string): string;
const
  Indent = '      ';
  MaxLine = 44;
var
  Line: string;
  i, Cut: integer;
begin
  Result := '';
  Line := APath;
  while Length(Line) > MaxLine do
  begin
    Cut := 0;
    for i := MaxLine downto 2 do
      if Line[i] in AllowDirectorySeparators then
      begin
        Cut := i;
        Break;
      end;
    if Cut = 0 then
    begin
      Cut := MaxLine;
      { Not inside a UTF-8 character: back to the start of the one cut. }
      while (Cut > 1) and (Ord(Line[Cut + 1]) and $C0 = $80) do
        Dec(Cut);
    end;
    Result := Result + Indent + Copy(Line, 1, Cut) + LineEnding;
    Delete(Line, 1, Cut);
  end;
  Result := Result + Indent + Line;
end;

function TGittanExtUIHost.AskPermission(const AName, AFile, AAuthor: string;
  const ARequested: TExtPermSet; const APaths: TStringArray): boolean;
var
  Text, Path, Pattern: string;
  g: TExtPermGroup;
begin
  Text := Format(rsExtPermText, [AName, ExtractFileName(AFile)]);
  if AAuthor <> '' then
    Text := Text + Format(rsExtPermAuthor, [AAuthor]);
  Text := Text + rsExtPermRequested;
  for g := Low(TExtPermGroup) to High(TExtPermGroup) do
    if g in ARequested then
    begin
      Text := Text + '  • ' + PermGroupName[g] + ': ' + PermGroupDesc[g] + LineEnding;
      if g = epFs then
        for Path in APaths do
          if ExtSplitPathEntry(Path, Pattern) then
            Text := Text + WrapPath(Pattern) + rsExtPermReadOnly + LineEnding
          else
            Text := Text + WrapPath(Pattern) + LineEnding;
      if (g = epFs) and ExtPathsRunPrograms(APaths) then
        Text := Text + rsExtPermPrograms + LineEnding;
    end;
  Text := Text + Format(rsExtPermBaseline, [LowerCase(PermGroupDesc[epUI]) + ' and ' +
    LowerCase(PermGroupDesc[epTimers])]);
  Result := AskDlg(rsExtPermTitle, Text, mtConfirmation,
    [mrYes, rsExtPermAllow, mrNo, rsExtPermDeny, 'IsDefault']) = mrYes;
end;

procedure TGittanExtUIHost.Pump;
begin
  Application.ProcessMessages;
  Sleep(5);
end;

function TGittanExtUIHost.Terminated: boolean;
begin
  Result := Application.Terminated;
end;

function TGittanExtUIHost.ActiveRoot: string;
var
  Frame: TRepoFrame;
begin
  Result := '';
  Frame := FrameOf('');
  if Frame <> nil then
    Result := Frame.RepoRoot;
end;

function TGittanExtUIHost.RepoFor(const ARoot: string): TGittanRepo;
var
  Frame: TRepoFrame;
begin
  Result := nil;
  if FWindow = nil then
    Exit;
  Frame := FWindow.FrameForRoot(ARoot);
  if (Frame <> nil) and (Frame.RepoRoot <> '') then
    Result := Frame.Repository;
end;

function TGittanExtUIHost.StatsFor(const ARoot: string): TGittanFileStats;
var
  Frame: TRepoFrame;
begin
  Result := nil;
  if FWindow = nil then
    Exit;
  Frame := FWindow.FrameForRoot(ARoot);
  if Frame <> nil then
    Result := Frame.Stats;
end;

procedure TGittanExtUIHost.AddCard(const ARoot: string; const ACard: TGittanReviewThread);
var
  Frame: TRepoFrame;
begin
  { A repository no longer open takes no card, not the shown one's. }
  if (ARoot <> '') and (FWindow <> nil) then
    Frame := FWindow.FrameForRoot(ARoot)
  else
    Frame := FrameOf(ARoot);
  if Frame <> nil then
    Frame.ExtAddCard(ACard);
end;

procedure TGittanExtUIHost.ClearCards(const ARoot, AExtId: string);
var
  Frame: TRepoFrame;
  i: integer;
begin
  if FWindow = nil then
    Exit;
  if ARoot = '' then
    for i := 0 to FWindow.FrameCount - 1 do
      FWindow.FrameAt(i).ExtClearCards(AExtId)
  else
  begin
    Frame := FWindow.FrameForRoot(ARoot);
    if Frame <> nil then
      Frame.ExtClearCards(AExtId);
  end;
end;

procedure TGittanExtUIHost.SetStatus(const ARoot, AText: string; ASeconds: integer);
var
  Frame: TRepoFrame;
begin
  Frame := FrameOf(ARoot);
  if Frame <> nil then
    Frame.ExtSetStatus(AText, ASeconds);
end;

procedure TGittanExtUIHost.Notify(const ARoot, AName, ATitle, ADetail: string; AError: boolean);
var
  Frame: TRepoFrame;
  Text: string;
  Kind: TMsgDlgType;
begin
  { The forge view has no banner, and the frame's is under it. }
  if (FWindow <> nil) and (FWindow.ForgeViewForge <> '') and (ARoot = ActiveRoot) then
  begin
    Text := ATitle;
    if ADetail <> '' then
      Text := Text + LineEnding + LineEnding + ADetail;
    if AError then
      Kind := mtError
    else
      Kind := mtInformation;
    AskDlgFrom(rsExtMessage, Text, Kind, [mrOK, 'IsDefault', 'IsCancel'], FromLine(AName));
    Exit;
  end;
  { The banner names whose message it is, unless the title does. }
  Text := ATitle;
  if (AName <> '') and not AnsiStartsText(AName, Text) then
    Text := Format(rsExtNamedTitle, [AName, Text]);
  Frame := FrameOf(ARoot);
  if Frame <> nil then
    Frame.ExtNotify(Text, ADetail, AError);
end;

procedure TGittanExtUIHost.OpenFile(const ARoot, APath: string; ALine: integer);
var
  Frame: TRepoFrame;
begin
  Frame := FrameOf(ARoot);
  if Frame <> nil then
  begin
    FWindow.ShowFrame(Frame);
    Frame.ExtOpenFile(APath, ALine);
  end;
end;

procedure TGittanExtUIHost.CommandsChanged;
begin
  { Once at the end of a load, rather than for every command a script
    registers. }
  if (App <> nil) and (App.Extensions <> nil) and App.Extensions.Loading then
    Exit;
  if FWindow <> nil then
    FWindow.ExtensionsChanged;
end;

function TGittanExtUIHost.ForgeViewForge: string;
begin
  if FWindow <> nil then
    Result := FWindow.ForgeViewForge
  else
    Result := '';
end;

procedure TGittanExtUIHost.Deliver(ASeq: integer; const AExtId, AJson: string);
begin
  if FWindow <> nil then
    FWindow.ExtDeliver(ASeq, AExtId, AJson);
end;

end.
