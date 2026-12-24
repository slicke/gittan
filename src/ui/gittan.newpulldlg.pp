unit gittan.newpulldlg;

{** The dialog of Create Pull Request: which branch goes into which
  repository, the branch there it goes into, the title, the description
  and whether it is a draft. Create is off while the title or the branch
  is empty. Continue on the forge opens its page instead, for what the
  dialog lacks (reviewers, labels). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, gittan.forge,
  gittan.mdfield;

type
  {** How the dialog was left: backed out of, Create, or the forge's page
    asked for. }
  TGittanNewPullChoice = (npCancel, npCreate, npWeb);

{** Asks for the pull request ANew, starting with what it holds; ABases
  are the branches offered to go into (another may be typed), AForgeName
  names the forge, ARoot is the repository's folder, which the
  description's preview reads its images from. ANew has the fields as they were left, whatever the
  answer, so the caller can keep what was written. }
function EditNewPull(var ANew: TGittanNewPull; ABases: TStrings;
  const AForgeName, ARoot: string): TGittanNewPullChoice;

implementation

uses
  Graphics, LCLType;

resourcestring
  rsPullTitle = 'Create Pull Request';
  rsPullFromTo = 'From %s into %s';
  rsPullBase = 'Into';
  rsPullName = 'Title';
  rsPullDraft = 'Create as a draft';
  rsPullCreate = 'Create';
  rsPullWeb = 'Continue on %s';
  rsPullCancel = 'Cancel';

const
  Margin = 12;
  LabelWidth = 48;

type

  { TNewPullForm }

  TNewPullForm = class(TForm)
  private
    FBase: TComboBox;
    FTitle: TEdit;
    FBody: TGittanMarkdownField;
    FDraft: TCheckBox;
    FCreate: TButton;
    FNextTop: integer;
    procedure Row(const ACaption: string; AControl: TWinControl);
    function Button(AParent: TWinControl; const ACaption: string; AResult: TModalResult;
      AAlign: TAlign): TButton;
    procedure Check(Sender: TObject);
    procedure BodyKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
  protected
    procedure DoShow; override;
  public
    constructor CreateFor(AOwner: TComponent; const ANew: TGittanNewPull; ABases: TStrings;
      const AForgeName: string);
  end;

constructor TNewPullForm.CreateFor(AOwner: TComponent; const ANew: TGittanNewPull;
  ABases: TStrings; const AForgeName: string);
var
  Lbl: TLabel;
  Buttons: TPanel;
  Cancel: TButton;
begin
  inherited CreateNew(AOwner);
  Caption := rsPullTitle;
  BorderStyle := bsSizeable;
  Position := poMainFormCenter;
  Width := Scale96ToForm(620);
  Height := Scale96ToForm(480);
  Constraints.MinWidth := Scale96ToForm(460);
  Constraints.MinHeight := Scale96ToForm(320);

  Lbl := TLabel.Create(Self);
  Lbl.ShowAccelChar := False;
  Lbl.WordWrap := True;
  Lbl.Caption := Format(rsPullFromTo, [ANew.HeadBranch, RemoteRepoPath(ANew.RepoUrl)]);
  Lbl.Align := alTop;
  Lbl.BorderSpacing.Around := Scale96ToForm(Margin);
  Lbl.Parent := Self;

  { The title first: it takes the focus, and a key typed at once must not
    change the branch. }
  FTitle := TEdit.Create(Self);
  FTitle.OnChange := @Check;
  Row(rsPullName, FTitle);
  FBase := TComboBox.Create(Self);
  FBase.Items.Assign(ABases);
  FBase.OnChange := @Check;
  Row(rsPullBase, FBase);

  Buttons := TPanel.Create(Self);
  Buttons.BevelOuter := bvNone;
  Buttons.AutoSize := True;
  Buttons.Align := alBottom;
  Buttons.BorderSpacing.Around := Scale96ToForm(Margin);
  Buttons.Parent := Self;
  Button(Buttons, Format(rsPullWeb, [AForgeName]), mrRetry, alLeft);
  FCreate := Button(Buttons, rsPullCreate, mrOK, alRight);
  FCreate.Default := True;
  Cancel := Button(Buttons, rsPullCancel, mrCancel, alRight);
  Cancel.Cancel := True;
  { Create on the right on macOS, Cancel on the right elsewhere. }
  {$IFDEF DARWIN}
  Cancel.Left := 0;
  FCreate.Left := 1000;
  {$ELSE}
  FCreate.Left := 0;
  Cancel.Left := 1000;
  {$ENDIF}
  FCreate.BorderSpacing.Left := Scale96ToForm(8);
  Cancel.BorderSpacing.Left := Scale96ToForm(8);

  FDraft := TCheckBox.Create(Self);
  FDraft.Caption := rsPullDraft;
  FDraft.Align := alBottom;
  FDraft.Top := 0;
  FDraft.BorderSpacing.Left := Scale96ToForm(Margin);
  FDraft.Parent := Self;

  FBody := TGittanMarkdownField.Create(Self);
  FBody.Align := alClient;
  FBody.BorderSpacing.Left := Scale96ToForm(Margin);
  FBody.BorderSpacing.Right := Scale96ToForm(Margin);
  FBody.BorderSpacing.Bottom := Scale96ToForm(8);
  FBody.Memo.OnKeyDown := @BodyKeyDown;
  OnShortCut := @FBody.FormShortCut;
  FBody.Parent := Self;

  FBase.Text := ANew.BaseBranch;
  FTitle.Text := ANew.Title;
  FBody.Markdown := ANew.Body;
  FDraft.Checked := ANew.IsDraft;
  Check(nil);
end;

{ A row under the ones before it: the caption in a column of its own,
  then AControl filling the rest. }
procedure TNewPullForm.Row(const ACaption: string; AControl: TWinControl);
var
  Panel: TPanel;
  Lbl: TLabel;
begin
  Panel := TPanel.Create(Self);
  Panel.BevelOuter := bvNone;
  Panel.Align := alTop;
  Inc(FNextTop, 1000);
  Panel.Top := FNextTop;
  Panel.BorderSpacing.Left := Scale96ToForm(Margin);
  Panel.BorderSpacing.Right := Scale96ToForm(Margin);
  Panel.BorderSpacing.Bottom := Scale96ToForm(8);
  Panel.AutoSize := True;
  Panel.Parent := Self;
  Lbl := TLabel.Create(Self);
  Lbl.Caption := ACaption;
  Lbl.AutoSize := False;
  Lbl.Width := Scale96ToForm(LabelWidth);
  Lbl.Align := alLeft;
  Lbl.Layout := tlCenter;
  Lbl.Parent := Panel;
  AControl.Align := alClient;
  AControl.Parent := Panel;
end;

function TNewPullForm.Button(AParent: TWinControl; const ACaption: string;
  AResult: TModalResult; AAlign: TAlign): TButton;
begin
  Result := TButton.Create(Self);
  Result.Caption := ACaption;
  Result.ModalResult := AResult;
  Result.AutoSize := True;
  Result.Constraints.MinWidth := Scale96ToForm(84);
  Result.Align := AAlign;
  Result.Parent := AParent;
end;

procedure TNewPullForm.DoShow;
begin
  inherited DoShow;
  ActiveControl := FTitle;
end;

procedure TNewPullForm.Check(Sender: TObject);
begin
  FCreate.Enabled := (Trim(FTitle.Text) <> '') and (Trim(FBase.Text) <> '');
end;

{ Return makes a line in the description, so Cmd+Return (Ctrl+Return
  elsewhere) creates. }
procedure TNewPullForm.BodyKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
begin
  if (Key = VK_RETURN) and (Shift * [ssCtrl, ssMeta] <> []) then
  begin
    Key := 0;
    if FCreate.Enabled then
      ModalResult := mrOK;
  end;
end;

function EditNewPull(var ANew: TGittanNewPull; ABases: TStrings;
  const AForgeName, ARoot: string): TGittanNewPullChoice;
var
  F: TNewPullForm;
begin
  F := TNewPullForm.CreateFor(Screen.ActiveForm, ANew, ABases, AForgeName);
  try
    F.FBody.Root := ARoot;
    case F.ShowModal of
      mrOK: Result := npCreate;
      mrRetry: Result := npWeb;
      else
        Result := npCancel;
    end;
    ANew.BaseBranch := Trim(F.FBase.Text);
    ANew.Title := Trim(F.FTitle.Text);
    ANew.Body := F.FBody.Markdown;
    ANew.IsDraft := F.FDraft.Checked;
  finally
    F.Free;
  end;
end;

end.
