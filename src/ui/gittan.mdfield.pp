unit gittan.mdfield;

{** A field for Markdown that goes to a forge, a pull request's
  description or a comment: the text in a memo under Write, and under
  Preview the same text drawn as the forge will draw it
  (TGittanMarkdownPreview), a line break in the text a line break there
  (CommentBreaks). Cmd+Shift+V (Ctrl+Shift+V elsewhere), View > Preview's
  shortcut, goes between the two, and Cmd+Return (Ctrl+Return), since
  Return makes a line, is OnSubmit, once the form's OnShortCut is
  FormShortCut. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, StdCtrls, ComCtrls, LMessages, gittan.mdpreview;

type

  { TGittanMarkdownField }

  TGittanMarkdownField = class(TPageControl)
  private
    FMemo: TMemo;
    FPreview: TGittanMarkdownPreview;
    FOnSubmit: TNotifyEvent;
    function GetMarkdown: string;
    procedure SetMarkdown(const AText: string);
    function GetRoot: string;
    procedure SetRoot(const AFolder: string);
    function GetPreviewing: boolean;
    procedure SetPreviewing(AValue: boolean);
    function GetFetchImages: boolean;
    procedure SetFetchImages(AValue: boolean);
  protected
    procedure DoChange; override;
  public
    constructor Create(AOwner: TComponent); override;
    {** Takes View > Preview's shortcut and Cmd+Return, for the form's
      OnShortCut. }
    procedure FormShortCut(var Msg: TLMKey; var Handled: boolean);
    property Memo: TMemo read FMemo;
    {** The text, its lines ended by LF, without the blank ends. }
    property Markdown: string read GetMarkdown write SetMarkdown;
    {** The repository's folder, which the text's relative images are
      read from; nothing outside it is, and nothing at all without one. }
    property Root: string read GetRoot write SetRoot;
    {** Whether the preview fetches the images of the web. }
    property FetchImages: boolean read GetFetchImages write SetFetchImages;
    {** Whether the text is drawn rather than written. }
    property Previewing: boolean read GetPreviewing write SetPreviewing;
    {** Cmd+Return, Ctrl+Return elsewhere. }
    property OnSubmit: TNotifyEvent read FOnSubmit write FOnSubmit;
  end;

implementation

uses
  Graphics, Forms, LCLType, gittan.reviews, gittan.theme;

resourcestring
  rsMdWrite = 'Write';
  rsMdPreview = 'Preview';
  rsMdNothing = 'Nothing to preview.';

constructor TGittanMarkdownField.Create(AOwner: TComponent);
var
  Sheet: TTabSheet;
begin
  inherited Create(AOwner);
  Sheet := AddTabSheet;
  Sheet.Caption := rsMdWrite;
  FMemo := TMemo.Create(Self);
  FMemo.Align := alClient;
  FMemo.ScrollBars := ssAutoVertical;
  FMemo.WantReturns := True;
  FMemo.WantTabs := False;
  FMemo.Parent := Sheet;
  Sheet := AddTabSheet;
  Sheet.Caption := rsMdPreview;
  FPreview := TGittanMarkdownPreview.Create(Self);
  FPreview.Align := alClient;
  FPreview.LocalFiles := False;
  FPreview.Parent := Sheet;
  ActivePageIndex := 0;
end;

{ Without the empty lines around it; the first line keeps its indent,
  which may make it code. }
function TGittanMarkdownField.GetMarkdown: string;
var
  i, Start: integer;
begin
  Result := TrimRight(AdjustLineBreaks(FMemo.Text, tlbsLF));
  Start := 1;
  for i := 1 to Length(Result) do
    if Result[i] = #10 then
      Start := i + 1
    else if Result[i] > ' ' then
      Break;
  Delete(Result, 1, Start - 1);
end;

procedure TGittanMarkdownField.SetMarkdown(const AText: string);
begin
  FMemo.Text := AdjustLineBreaks(AText);
end;

function TGittanMarkdownField.GetRoot: string;
begin
  Result := FPreview.Root;
end;

procedure TGittanMarkdownField.SetRoot(const AFolder: string);
begin
  FPreview.LocalFiles := AFolder <> '';
  FPreview.Root := AFolder;
end;

function TGittanMarkdownField.GetFetchImages: boolean;
begin
  Result := FPreview.FetchImages;
end;

procedure TGittanMarkdownField.SetFetchImages(AValue: boolean);
begin
  FPreview.FetchImages := AValue;
end;

function TGittanMarkdownField.GetPreviewing: boolean;
begin
  Result := ActivePageIndex = 1;
end;

procedure TGittanMarkdownField.SetPreviewing(AValue: boolean);
begin
  if AValue = Previewing then
    Exit;
  ActivePageIndex := Ord(AValue);
  DoChange;
  if AValue then
  begin
    if FPreview.CanSetFocus then
      FPreview.SetFocus;
  end
  else if FMemo.CanSetFocus then
    FMemo.SetFocus;
end;

{ The page is drawn as it is shown: the appearance may have changed, and
  the text has. The name is of no file, only the place the relative
  images are looked for from; without a repository the page reads none
  (LocalFiles). }
procedure TGittanMarkdownField.DoChange;
var
  Source, Folder: string;
  Dark: boolean;
begin
  inherited DoChange;
  if not Previewing then
    Exit;
  Dark := IsDarkMode;
  if Dark then
    FPreview.SetColors(ColorToRGB(clWindow), ColorToRGB(clWindowText),
      RGBToColor(62, 62, 62), RGBToColor(88, 166, 255), True)
  else
    FPreview.SetColors(ColorToRGB(clWindow), ColorToRGB(clWindowText),
      RGBToColor(222, 222, 222), RGBToColor(0, 102, 204), False);
  Source := Markdown;
  if Source = '' then
    Source := '*' + rsMdNothing + '*';
  Folder := Root;
  if Folder = '' then
    Folder := GetTempDir;
  FPreview.ShowFile(IncludeTrailingPathDelimiter(Folder) + 'preview.md', CommentBreaks(Source));
end;

procedure TGittanMarkdownField.FormShortCut(var Msg: TLMKey; var Handled: boolean);
const
  Command = {$IFDEF DARWIN}ssMeta{$ELSE}ssCtrl{$ENDIF};
var
  Shift: TShiftState;
begin
  Shift := KeyDataToShiftState(Msg.KeyData) * [ssShift, ssAlt, ssCtrl, ssMeta];
  if (Msg.CharCode = VK_V) and (Shift = [ssShift, Command]) then
  begin
    Previewing := not Previewing;
    Handled := True;
  end
  else if (Msg.CharCode = VK_RETURN) and (Shift = [Command]) and Assigned(FOnSubmit) then
  begin
    Handled := True;
    FOnSubmit(Self);
  end;
end;

end.
