unit gittan.askpassdlg;

{** The questions git and ssh ask during a fetch, pull, push or clone
  (gittan.askpass), in a dialog: a password or a key's passphrase in a
  field that hides it, a user name in a plain one, whether to trust a
  host ssh does not know yet with Connect and Cancel, and ssh's
  confirmation of a key's use with Allow and Deny. TGittanAskpassWatch
  makes the askpass the app's and looks for a question every
  AskpassPoll ms, one dialog at a time; App holds it. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, gittan.askpass;

const
  {** How often a question is looked for, ms. }
  AskpassPoll = 250;

type
  {** The app's askpass and the timer that answers its questions. }
  TGittanAskpassWatch = class
  private
    FAskpass: TGittanAskpass;
    FTimer: TTimer;
    procedure TimerTick(Sender: TObject);
  public
    constructor Create;
    destructor Destroy; override;
  end;

{** Asks APrompt (from git or ssh; AKind is ssh's SSH_ASKPASS_PROMPT) in a
  dialog. True with the answer in AText; False when it was cancelled. }
function AskForGit(const APrompt, AKind: string; out AText: string): boolean;

implementation

uses
  Graphics, LCLType;

resourcestring
  rsAskSignIn = 'Sign In';
  rsAskPassphrase = 'Key Passphrase';
  rsAskHost = 'Unknown Host';
  rsAskConfirm = 'Use of a Key';
  rsAskSecretHint = 'git or ssh asked for this. It goes to them alone; Gittan does not keep it, ' +
    'but a credential helper you have set up may.';
  rsAskHostHint = 'Connect only when you know this fingerprint is the server''s. ssh then ' +
    'remembers the host in known_hosts.';
  rsAskOk = 'OK';
  rsAskConnect = 'Connect';
  rsAskAllow = 'Allow';
  rsAskDeny = 'Deny';
  rsAskCancel = 'Cancel';

const
  Margin = 16;

type
  TAskKind = (akSecret, akText, akHost, akConfirm);

  { TAskForm }

  TAskForm = class(TForm)
  private
    FEdit: TEdit;
    FCancel: TButton;
  protected
    procedure DoShow; override;
  public
    constructor CreateFor(AOwner: TComponent; const APrompt: string; AKind: TAskKind);
  end;

constructor TAskForm.CreateFor(AOwner: TComponent; const APrompt: string; AKind: TAskKind);
var
  Lbl, Note: TLabel;
  Row: TPanel;
  Ok, Cancel: TButton;
begin
  inherited CreateNew(AOwner);
  case AKind of
    akHost: Caption := rsAskHost;
    akConfirm: Caption := rsAskConfirm;
    else
      if Pos('passphrase', LowerCase(APrompt)) > 0 then
        Caption := rsAskPassphrase
      else
        Caption := rsAskSignIn;
  end;
  BorderStyle := bsDialog;
  Position := poMainFormCenter;
  { AutoSize would make it as narrow as its buttons. }
  Constraints.MinWidth := Scale96ToForm(440);
  Constraints.MaxWidth := Scale96ToForm(440);
  AutoSize := True;

  Lbl := TLabel.Create(Self);
  Lbl.WordWrap := True;
  Lbl.Align := alTop;
  Lbl.Caption := APrompt;
  Lbl.BorderSpacing.Left := Scale96ToForm(Margin);
  Lbl.BorderSpacing.Right := Scale96ToForm(Margin);
  Lbl.BorderSpacing.Top := Scale96ToForm(Margin);
  Lbl.Constraints.MaxWidth := Scale96ToForm(440 - 2 * Margin);
  Lbl.Parent := Self;

  if AKind in [akSecret, akText] then
  begin
    FEdit := TEdit.Create(Self);
    FEdit.Align := alTop;
    FEdit.Top := 1000;
    if AKind = akSecret then
      FEdit.PasswordChar := '*';
    FEdit.BorderSpacing.Left := Scale96ToForm(Margin);
    FEdit.BorderSpacing.Right := Scale96ToForm(Margin);
    FEdit.BorderSpacing.Top := Scale96ToForm(8);
    FEdit.Parent := Self;
  end;

  if AKind in [akSecret, akHost] then
  begin
    Note := TLabel.Create(Self);
    Note.WordWrap := True;
    Note.Align := alTop;
    Note.Top := 2000;
    if AKind = akHost then
      Note.Caption := rsAskHostHint
    else
      Note.Caption := rsAskSecretHint;
    Note.Font.Color := clGrayText;
    Note.BorderSpacing.Left := Scale96ToForm(Margin);
    Note.BorderSpacing.Right := Scale96ToForm(Margin);
    Note.BorderSpacing.Top := Scale96ToForm(8);
    Note.Constraints.MaxWidth := Scale96ToForm(440 - 2 * Margin);
    Note.Parent := Self;
  end;

  Row := TPanel.Create(Self);
  Row.BevelOuter := bvNone;
  Row.AutoSize := True;
  Row.Align := alTop;
  Row.Top := 3000;
  Row.BorderSpacing.Around := Scale96ToForm(Margin);
  Row.Parent := Self;
  Ok := TButton.Create(Self);
  case AKind of
    akHost: Ok.Caption := rsAskConnect;
    akConfirm: Ok.Caption := rsAskAllow;
    else
      Ok.Caption := rsAskOk;
  end;
  Ok.ModalResult := mrOK;
  { An unknown host is not trusted by a press of Return: no default
    button, and the focus on Cancel (DoShow). }
  Ok.Default := AKind <> akHost;
  Ok.AutoSize := True;
  Ok.Constraints.MinWidth := Scale96ToForm(84);
  Ok.Align := alRight;
  Ok.Parent := Row;
  Cancel := TButton.Create(Self);
  if AKind = akConfirm then
    Cancel.Caption := rsAskDeny
  else
    Cancel.Caption := rsAskCancel;
  Cancel.ModalResult := mrCancel;
  Cancel.Cancel := True;
  FCancel := Cancel;
  Cancel.AutoSize := True;
  Cancel.Constraints.MinWidth := Scale96ToForm(84);
  Cancel.Align := alRight;
  Cancel.Parent := Row;
  { The default button on the right on macOS, Cancel on the right
    elsewhere. }
  {$IFDEF DARWIN}
  Cancel.Left := 0;
  Ok.Left := 1000;
  {$ELSE}
  Ok.Left := 0;
  Cancel.Left := 1000;
  {$ENDIF}
  Cancel.BorderSpacing.Left := Scale96ToForm(8);
  Ok.BorderSpacing.Left := Scale96ToForm(8);
end;

procedure TAskForm.DoShow;
begin
  inherited DoShow;
  if FEdit <> nil then
    ActiveControl := FEdit
  else if FCancel.CanFocus then
    ActiveControl := FCancel;
end;

function AskForGit(const APrompt, AKind: string; out AText: string): boolean;
var
  F: TAskForm;
  Kind: TAskKind;
begin
  AText := '';
  if AKind = 'confirm' then
    Kind := akConfirm
  else if AskpassYesNo(APrompt) then
    Kind := akHost
  else if AskpassEchoes(APrompt) then
    Kind := akText
  else
    Kind := akSecret;
  F := TAskForm.CreateFor(Screen.ActiveForm, APrompt, Kind);
  try
    Application.BringToFront;
    Result := F.ShowModal = mrOK;
    if Result then
      case Kind of
        akHost: AText := 'yes';
        akConfirm: AText := '';
        else
          AText := F.FEdit.Text;
      end;
  finally
    F.Free;
  end;
end;

{ TGittanAskpassWatch }

constructor TGittanAskpassWatch.Create;
begin
  inherited Create;
  FAskpass := TGittanAskpass.Create;
  if not FAskpass.Ok then
    Exit;
  SetAskpass(FAskpass);
  FTimer := TTimer.Create(nil);
  FTimer.Interval := AskpassPoll;
  FTimer.OnTimer := @TimerTick;
  FTimer.Enabled := True;
end;

destructor TGittanAskpassWatch.Destroy;
begin
  FTimer.Free;
  SetAskpass(nil);
  { Ends every script still waiting, and git or ssh with it. }
  FAskpass.Free;
  inherited Destroy;
end;

{ One question at a time: the timer waits while its dialog is up. }
procedure TGittanAskpassWatch.TimerTick(Sender: TObject);
var
  Id, Prompt, Kind, Answer: string;
begin
  if not FAskpass.Next(Id, Prompt, Kind) then
    Exit;
  FTimer.Enabled := False;
  try
    if AskForGit(Prompt, Kind, Answer) then
      FAskpass.Answer(Id, Answer)
    else
      FAskpass.Cancel(Id);
  finally
    FTimer.Enabled := True;
  end;
end;

end.
