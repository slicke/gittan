unit gittan.reviewdlg;

{** The dialog of a review's words: what an approval says, what should
  change, or a comment, in a Markdown field with a preview. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, gittan.mdfield;

{** Asks for the words of a review under ATitle, APrompt saying which,
  starting with AWords; AOkCaption names the button, which is off while
  there are none unless AOptional. ARoot is the repository's folder, for
  the preview's images ('' without one), and AWebImages whether it
  fetches those of the web. True when the button was
  pressed; AWords has the text as it was left either way, so the caller
  can keep it. }
function EditReview(const ATitle, APrompt, AOkCaption, ARoot: string;
  AWebImages, AOptional: boolean; var AWords: string): boolean;

implementation

uses
  Graphics;

resourcestring
  rsReviewCancel = 'Cancel';

const
  Margin = 12;

type

  { TReviewForm }

  TReviewForm = class(TForm)
  private
    FField: TGittanMarkdownField;
    FOk: TButton;
    FOptional: boolean;
    procedure Check(Sender: TObject);
    procedure Submit(Sender: TObject);
  protected
    procedure DoShow; override;
  public
    constructor CreateFor(AOwner: TComponent; const ATitle, APrompt, AOkCaption: string;
      AOptional: boolean);
  end;

constructor TReviewForm.CreateFor(AOwner: TComponent;
  const ATitle, APrompt, AOkCaption: string; AOptional: boolean);
var
  Lbl: TLabel;
  Buttons: TPanel;
  Cancel: TButton;
begin
  inherited CreateNew(AOwner);
  FOptional := AOptional;
  Caption := ATitle;
  BorderStyle := bsSizeable;
  Position := poMainFormCenter;
  Width := Scale96ToForm(560);
  Height := Scale96ToForm(360);
  Constraints.MinWidth := Scale96ToForm(360);
  Constraints.MinHeight := Scale96ToForm(240);

  Lbl := TLabel.Create(Self);
  Lbl.Caption := APrompt;
  Lbl.Align := alTop;
  Lbl.BorderSpacing.Around := Scale96ToForm(Margin);
  Lbl.Parent := Self;

  Buttons := TPanel.Create(Self);
  Buttons.BevelOuter := bvNone;
  Buttons.AutoSize := True;
  Buttons.Align := alBottom;
  Buttons.BorderSpacing.Around := Scale96ToForm(Margin);
  Buttons.Parent := Self;
  FOk := TButton.Create(Self);
  FOk.Caption := AOkCaption;
  FOk.ModalResult := mrOK;
  FOk.Default := True;
  FOk.AutoSize := True;
  FOk.Constraints.MinWidth := Scale96ToForm(84);
  FOk.Align := alRight;
  FOk.Parent := Buttons;
  Cancel := TButton.Create(Self);
  Cancel.Caption := rsReviewCancel;
  Cancel.ModalResult := mrCancel;
  Cancel.Cancel := True;
  Cancel.AutoSize := True;
  Cancel.Constraints.MinWidth := Scale96ToForm(84);
  Cancel.Align := alRight;
  Cancel.Parent := Buttons;
  { The default button on the right on macOS, Cancel on the right
    elsewhere. }
  {$IFDEF DARWIN}
  Cancel.Left := 0;
  FOk.Left := 1000;
  {$ELSE}
  FOk.Left := 0;
  Cancel.Left := 1000;
  {$ENDIF}
  Cancel.BorderSpacing.Left := Scale96ToForm(8);
  FOk.BorderSpacing.Left := Scale96ToForm(8);

  FField := TGittanMarkdownField.Create(Self);
  FField.Align := alClient;
  FField.BorderSpacing.Left := Scale96ToForm(Margin);
  FField.BorderSpacing.Right := Scale96ToForm(Margin);
  FField.Memo.OnChange := @Check;
  FField.OnSubmit := @Submit;
  FField.Parent := Self;
  OnShortCut := @FField.FormShortCut;
end;

procedure TReviewForm.DoShow;
begin
  inherited DoShow;
  ActiveControl := FField.Memo;
  FField.Memo.SelStart := Length(FField.Memo.Text);
end;

procedure TReviewForm.Check(Sender: TObject);
begin
  FOk.Enabled := FOptional or (FField.Markdown <> '');
end;

procedure TReviewForm.Submit(Sender: TObject);
begin
  if FOk.Enabled then
    ModalResult := mrOK;
end;

function EditReview(const ATitle, APrompt, AOkCaption, ARoot: string;
  AWebImages, AOptional: boolean; var AWords: string): boolean;
var
  F: TReviewForm;
begin
  F := TReviewForm.CreateFor(Screen.ActiveForm, ATitle, APrompt, AOkCaption, AOptional);
  try
    F.FField.Root := ARoot;
    F.FField.FetchImages := AWebImages;
    F.FField.Markdown := AWords;
    F.Check(nil);
    Result := F.ShowModal = mrOK;
    AWords := F.FField.Markdown;
  finally
    F.Free;
  end;
end;

end.
