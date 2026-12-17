unit gittan.icons;

{** Icons for Gittan's file tree.

  The icons are drawn at startup with BGRABitmap instead of being shipped as
  image files: a folder, and badges per change kind carrying a sign for it:
  a plus for a new file, a minus for a deleted one, a dot for a modified,
  an arrow for a renamed and an exclamation mark for a conflict. How full a badge is tells how much of the change
  is in the index: a tint for none, a tint in a ring for part, a solid
  square for all. Every icon is drawn at each of IconSizes, so it stays
  sharp on a HiDPI screen and at 125 % and 150 %, which the LCL draws at
  16 px (it scales nothing up to 120 dpi) and scales the 32 px set down
  to 24 px for unless the list holds the size itself. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, Graphics, ImgList, gittan.git;

const
  {** Image index of the folder icon. }
  iconFolder = 0;
  {** Image index of the plain file icon, for a file listed without a
    change (the Config section), after the badges and the folders. }
  iconFile = 1 + 4 * (Ord(High(TGittanChangeKind)) + 1);

  {** State image indexes of the check boxes FillCheckIcons draws: not
    chosen, chosen, and a folder with some of its files chosen. }
  checkOff = 0;
  checkOn = 1;
  checkMixed = 2;

{** Image index of the badge for AKind. }
function ChangeIcon(AKind: TGittanChangeKind): integer;

{** Image index of the badge for AKind of a file whose change is in the
  index: the solid badge when all of it is (APartly false), the tinted one
  in a ring of the kind's color when only part of it is. }
function StagedIcon(AKind: TGittanChangeKind; APartly: boolean = False): integer;

{** Image index of the folder icon with a dot in the color of AKind and
  its sign: the most severe change among the files inside the folder. }
function FolderIcon(AKind: TGittanChangeKind): integer;

{** The kind of a folder icon from FolderIcon, false for any other index. }
function FolderIconKind(AIndex: integer; out AKind: TGittanChangeKind): boolean;

{** The color of the badge of AKind, for other views that draw a mark
  in the kind's color, such as the summary's dots. }
function KindColor(AKind: TGittanChangeKind): TColor;

{** The more severe of two kinds: a conflict before a deletion, then a
  modification, a rename, an addition, and last an untracked file. }
function WorseKind(A, B: TGittanChangeKind): TGittanChangeKind;

{** Fills the empty list AImages with the folder icon at iconFolder, the
  change badges at ChangeIcon, the dotted folders at FolderIcon, the
  staged and the partly staged badges at StagedIcon and the plain file at
  iconFile. }
procedure FillTreeIcons(AImages: TCustomImageList);

{** Fills the empty list AImages with the check boxes of the tree's
  commit choice, at checkOff, checkOn and checkMixed: a gray outline,
  and the accent blue with a white check or dash, which read on a light
  and a dark tree alike. }
procedure FillCheckIcons(AImages: TCustomImageList);

type
  {** The icons of files by what they are, for a list of a folder's
    content: a page in the color of its language with a letter or two
    for it (P, C+, JS), else the gray page with a mark for code, a
    configuration, an image or text. A changed file has a dot in the
    color of its change in the corner, as FolderIcon has. The folder is
    here too, so that a list has its icons at the size it is zoomed to.
    An icon is drawn when the first file that has it is asked for. }
  TGittanFileIcons = class
  private
    FImages: TImageList;
    { The image of each look and change: Keys[i] is image i's. }
    FKeys: array of integer;
    FSize: integer;
    procedure SetSize(AValue: integer);
    procedure NewList;
    {** Draws the icon of AKey, the next in the list. }
    procedure Draw(AKey: integer);
    function IndexOf(ALook: integer; AChanged: boolean; AKind: TGittanChangeKind): integer;
  public
    constructor Create;
    destructor Destroy; override;
    {** The image index in Images of the file at APath, by its name. }
    function Icon(const APath: string): integer;
    {** The same with the dot of AKind. }
    function ChangedIcon(const APath: string; AKind: TGittanChangeKind): integer;
    {** The index of the folder, and of one with the dot of AKind. }
    function Folder: integer;
    function ChangedFolder(AKind: TGittanChangeKind): integer;
    {** The icons' size at 96 DPI, 16 at first. A change draws them again
      at the new size, sharp on a HiDPI screen too, in another Images;
      their indexes stay. }
    property Size: integer read FSize write SetSize;
    property Images: TImageList read FImages;
  end;

implementation

uses
  StrUtils, BGRABitmap, BGRABitmapTypes, gittan.imagediff, gittan.repoinfo;

const
  Severity: array[TGittanChangeKind] of integer = (3, 1, 4, 2, 0, 5);
  KindCount = Ord(High(TGittanChangeKind)) + 1;

function ChangeIcon(AKind: TGittanChangeKind): integer;
begin
  Result := iconFolder + 1 + Ord(AKind);
end;

function FolderIcon(AKind: TGittanChangeKind): integer;
begin
  Result := iconFolder + 1 + KindCount + Ord(AKind);
end;

function StagedIcon(AKind: TGittanChangeKind; APartly: boolean): integer;
begin
  Result := iconFolder + 1 + 2 * KindCount + Ord(AKind);
  if APartly then
    Inc(Result, KindCount);
end;

function FolderIconKind(AIndex: integer; out AKind: TGittanChangeKind): boolean;
begin
  Result := (AIndex >= FolderIcon(Low(TGittanChangeKind))) and
    (AIndex <= FolderIcon(High(TGittanChangeKind)));
  if Result then
    AKind := TGittanChangeKind(AIndex - FolderIcon(Low(TGittanChangeKind)));
end;

function WorseKind(A, B: TGittanChangeKind): TGittanChangeKind;
begin
  if Severity[B] > Severity[A] then
    Result := B
  else
    Result := A;
end;

{ Green for new content, red for removed, blue for a move, purple for a
  conflict, gray for a file git does not track yet and orange for the
  common case, a modified file. }
function BadgeColor(AKind: TGittanChangeKind): TBGRAPixel;
begin
  case AKind of
    ckAdded: Result := BGRA($2E, $A0, $43);
    ckUntracked: Result := BGRA($8A, $94, $9E);
    ckDeleted: Result := BGRA($D8, $3A, $3A);
    ckRenamed: Result := BGRA($2F, $80, $D8);
    ckConflict: Result := BGRA($9B, $3F, $C8);
    else
      Result := BGRA($E0, $8A, $1E);
  end;
end;

function KindColor(AKind: TGittanChangeKind): TColor;
begin
  Result := BGRAToColor(BadgeColor(AKind));
end;

{ A folder: a tab above a body, in a neutral blue-gray. Coordinates are in
  16ths of the icon so the 32 pixel version is the same shape. }
function DrawFolder(ASize: integer): TBGRABitmap;
var
  s: single;
  Color: TBGRAPixel;
begin
  Result := TBGRABitmap.Create(ASize, ASize, BGRAPixelTransparent);
  s := ASize / 16;
  Color := BGRA($7A, $8C, $A6);
  Result.FillRoundRectAntialias(1 * s, 2 * s, 8 * s, 7 * s, 1.5 * s, 1.5 * s, Color);
  Result.FillRoundRectAntialias(1 * s, 4 * s, 15 * s, 13 * s, 1.5 * s, 1.5 * s, Color);
end;

type
  TFileMark = (fmText, fmCode, fmConfig, fmImage);

{ A file: a page with its top right corner folded, in a gray a shade
  lighter than the folder, with a faint mark of what is in it: two lines
  of text, the angle brackets of code, the two sliders of a
  configuration, or the hills and the sun of an image. }
function DrawFile(ASize: integer; AMark: TFileMark = fmText): TBGRABitmap;
var
  s: single;
  Color, Ink: TBGRAPixel;
begin
  Result := TBGRABitmap.Create(ASize, ASize, BGRAPixelTransparent);
  s := ASize / 16;
  Color := BGRA($9A, $A6, $B6);
  Result.FillPolyAntialias([PointF(3 * s, 1 * s), PointF(9.5 * s, 1 * s),
    PointF(13 * s, 4.5 * s), PointF(13 * s, 15 * s), PointF(3 * s, 15 * s)], Color);
  Result.FillPolyAntialias([PointF(9.5 * s, 1 * s), PointF(9.5 * s, 4.5 * s),
    PointF(13 * s, 4.5 * s)], BGRA($6E, $7C, $8E));
  Result.LineCap := pecRound;
  Result.JoinStyle := pjsRound;
  Ink := BGRA(255, 255, 255, 170);
  if AMark in [fmCode, fmImage] then
    Ink.alpha := 220;
  case AMark of
    fmText:
    begin
      Result.DrawLineAntialias(5 * s, 8 * s, 11 * s, 8 * s, Ink, 1.2 * s);
      Result.DrawLineAntialias(5 * s, 11 * s, 9.5 * s, 11 * s, Ink, 1.2 * s);
    end;
    fmCode:
    begin
      Result.DrawPolyLineAntialias([PointF(6.8 * s, 7.4 * s), PointF(4.8 * s, 9.7 * s),
        PointF(6.8 * s, 12 * s)], Ink, 1.2 * s);
      Result.DrawPolyLineAntialias([PointF(9.2 * s, 7.4 * s), PointF(11.2 * s, 9.7 * s),
        PointF(9.2 * s, 12 * s)], Ink, 1.2 * s);
    end;
    fmConfig:
    begin
      Result.DrawLineAntialias(5 * s, 8 * s, 11 * s, 8 * s, Ink, 1 * s);
      Result.DrawLineAntialias(5 * s, 11.5 * s, 11 * s, 11.5 * s, Ink, 1 * s);
      Result.FillEllipseAntialias(9.4 * s, 8 * s, 1.4 * s, 1.4 * s, BGRAWhite);
      Result.FillEllipseAntialias(6.6 * s, 11.5 * s, 1.4 * s, 1.4 * s, BGRAWhite);
    end;
    fmImage:
    begin
      Result.FillPolyAntialias([PointF(4.4 * s, 13 * s), PointF(7.2 * s, 8.6 * s),
        PointF(8.8 * s, 11 * s), PointF(9.8 * s, 9.8 * s), PointF(11.8 * s, 13 * s)], Ink);
      Result.FillEllipseAntialias(6 * s, 5.8 * s, 1.2 * s, 1.2 * s, Ink);
    end;
  end;
end;

{ The sign of AKind around the point AX, AY, in the coordinates of
  BGRABitmap, where a whole number is the middle of a pixel. AUnit is a
  sixteenth of a badge. It is drawn as shapes and not as a letter, so it
  is sharp at 16 pixels; AThick, the width of its strokes, is in pixels.
  An untracked file is a new file too and has the plus, in its gray. }
procedure DrawSign(ABitmap: TBGRABitmap; AKind: TGittanChangeKind;
  AX, AY, AUnit, AThick: single; AInk: TBGRAPixel);
var
  Half, Arm: single;
begin
  Half := AThick / 2;
  Arm := 4 * AUnit;
  case AKind of
    ckAdded, ckUntracked:
    begin
      ABitmap.FillRectAntialias(AX - Arm, AY - Half, AX + Arm, AY + Half, AInk);
      ABitmap.FillRectAntialias(AX - Half, AY - Arm, AX + Half, AY - Half, AInk);
      ABitmap.FillRectAntialias(AX - Half, AY + Half, AX + Half, AY + Arm, AInk);
    end;
    ckDeleted:
      ABitmap.FillRectAntialias(AX - Arm, AY - Half, AX + Arm, AY + Half, AInk);
    ckRenamed:
    begin
      ABitmap.FillRectAntialias(AX - Arm, AY - Half, AX, AY + Half, AInk);
      ABitmap.FillPolyAntialias([PointF(AX, AY - Arm),
        PointF(AX + 4.5 * AUnit, AY), PointF(AX, AY + Arm)], AInk);
    end;
    ckConflict:
    begin
      ABitmap.FillRectAntialias(AX - Half, AY - 5 * AUnit, AX + Half, AY + AUnit, AInk);
      ABitmap.FillRectAntialias(AX - Half, AY + 5 * AUnit - AThick, AX + Half,
        AY + 5 * AUnit, AInk);
    end;
    else
      ABitmap.FillEllipseAntialias(AX, AY, 2.75 * AUnit, 2.75 * AUnit, AInk);
  end;
end;

{ A dot in the kind's color over the lower right corner of AIcon, with
  the kind's sign in white, so that the color is not all that tells them
  apart; a modified file, the common case, has a smaller, plain dot. A
  transparent ring around the dot keeps it apart from the icon. A small
  one, further out, leaves the letters of a file's icon readable. }
procedure AddDot(AIcon: TBGRABitmap; AKind: TGittanChangeKind; ASmall: boolean = False);
var
  s, Middle, Radius: single;
begin
  s := AIcon.Width / 16;
  Middle := 11.5 * s - 0.5;
  Radius := 4.5 * s;
  if ASmall then
  begin
    Middle := 12.25 * s - 0.5;
    Radius := 3.75 * s;
  end;
  if AKind = ckModified then
  begin
    Middle := Middle + 0.75 * s;
    Radius := Radius - 0.9 * s;
  end;
  AIcon.EraseEllipseAntialias(Middle, Middle, Radius + s, Radius + s, 255);
  AIcon.FillEllipseAntialias(Middle, Middle, Radius, Radius, BadgeColor(AKind));
  if AKind <> ckModified then
    DrawSign(AIcon, AKind, Middle, Middle, Radius * 0.155, Radius * 0.38, BGRAWhite);
end;

function DrawDottedFolder(ASize: integer; AKind: TGittanChangeKind): TBGRABitmap;
begin
  Result := DrawFolder(ASize);
  AddDot(Result, AKind);
end;

type
  TBadgeFill = (bfTint, bfRing, bfSolid);

{ A rounded square with the kind's sign: a translucent tint of the
  kind's color under the sign in that color (bfTint), the same inside a
  ring of the color (bfRing), or the color itself under a white sign
  (bfSolid). The tint is translucent so it suits a light and a dark tree. }
function DrawBadge(ASize: integer; AKind: TGittanChangeKind;
  AFill: TBadgeFill): TBGRABitmap;
var
  s, Low_, High_, Middle: single;
  Color, Tint, Ink: TBGRAPixel;
begin
  Result := TBGRABitmap.Create(ASize, ASize, BGRAPixelTransparent);
  s := ASize / 16;
  Color := BadgeColor(AKind);
  Tint := Color;
  Tint.alpha := 64;
  Ink := Color;
  { The edges lie between two pixels, not through the middle of one. }
  Low_ := Round(s) - 0.5;
  High_ := ASize - Round(s) - 0.5;
  Middle := ASize / 2 - 0.5;
  case AFill of
    bfTint:
      Result.FillRoundRectAntialias(Low_, Low_, High_, High_, 3 * s, 3 * s, Tint);
    bfRing:
      Result.RoundRectAntialias(Low_ + 0.5 * s, Low_ + 0.5 * s, High_ - 0.5 * s,
        High_ - 0.5 * s, 2.5 * s, 2.5 * s, Color, s, Tint);
    bfSolid:
    begin
      Result.FillRoundRectAntialias(Low_, Low_, High_, High_, 3 * s, 3 * s, Color);
      Ink := BGRAWhite;
    end;
  end;
  { An even width puts both edges of a stroke between pixels too. }
  DrawSign(Result, AKind, Middle, Middle, Round(4 * s) / 4, 2 * Round(s), Ink);
end;

const
  {** The sizes each icon is drawn at: 100 %, 125 %, 150 % and 200 %. }
  IconSizes: array[0..3] of integer = (16, 20, 24, 32);

type
  TIconSet = array[0..High(IconSizes)] of TBGRABitmap;

{ Adds one icon drawn at each of IconSizes and frees the bitmaps. }
procedure AddIcon(AImages: TCustomImageList; const ABitmaps: TIconSet);
var
  Pictures: array[0..High(IconSizes)] of TCustomBitmap;
  i: integer;
begin
  try
    for i := 0 to High(IconSizes) do
      Pictures[i] := TCustomBitmap(ABitmaps[i].Bitmap);
    AImages.AddMultipleResolutions(Pictures);
  finally
    for i := 0 to High(IconSizes) do
      ABitmaps[i].Free;
  end;
end;

{ The list ready for icons of 16 px at 100 %, with every size of
  IconSizes, scaled by the PPI it is drawn at. }
procedure PrepareList(AImages: TCustomImageList);
begin
  AImages.Width := IconSizes[0];
  AImages.Height := IconSizes[0];
  AImages.RegisterResolutions(IconSizes);
  AImages.Scaled := True;
end;

type
  TTreeShape = (tsFolder, tsBadge, tsDotted, tsFile);

procedure FillTreeIcons(AImages: TCustomImageList);
var
  Kind: TGittanChangeKind;

  procedure Add(AShape: TTreeShape; AKind: TGittanChangeKind; AFill: TBadgeFill);
  var
    Set_: TIconSet;
    i: integer;
  begin
    for i := 0 to High(IconSizes) do
      case AShape of
        tsFolder: Set_[i] := DrawFolder(IconSizes[i]);
        tsBadge: Set_[i] := DrawBadge(IconSizes[i], AKind, AFill);
        tsDotted: Set_[i] := DrawDottedFolder(IconSizes[i], AKind);
        tsFile: Set_[i] := DrawFile(IconSizes[i]);
      end;
    AddIcon(AImages, Set_);
  end;

begin
  PrepareList(AImages);
  Add(tsFolder, ckModified, bfTint);
  for Kind := Low(TGittanChangeKind) to High(TGittanChangeKind) do
    Add(tsBadge, Kind, bfTint);
  for Kind := Low(TGittanChangeKind) to High(TGittanChangeKind) do
    Add(tsDotted, Kind, bfTint);
  for Kind := Low(TGittanChangeKind) to High(TGittanChangeKind) do
    Add(tsBadge, Kind, bfSolid);
  for Kind := Low(TGittanChangeKind) to High(TGittanChangeKind) do
    Add(tsBadge, Kind, bfRing);
  Add(tsFile, ckModified, bfTint);
end;

type
  TCheckMark = (cmNone, cmCheck, cmDash);

{ A rounded box a little smaller than the badges, so the two icons of a
  row stand apart. }
function DrawCheck(ASize: integer; AMark: TCheckMark): TBGRABitmap;
var
  s: single;
  Accent: TBGRAPixel;
begin
  Result := TBGRABitmap.Create(ASize, ASize, BGRAPixelTransparent);
  s := ASize / 16;
  Accent := BGRA($2F, $80, $D8);
  Result.LineCap := pecRound;
  Result.JoinStyle := pjsRound;
  if AMark = cmNone then
  begin
    Result.RoundRectAntialias(2.5 * s, 2.5 * s, 13.5 * s, 13.5 * s, 2.5 * s, 2.5 * s,
      BGRA($8A, $94, $9E), 1.2 * s);
    Exit;
  end;
  Result.FillRoundRectAntialias(2 * s, 2 * s, 14 * s, 14 * s, 3 * s, 3 * s, Accent);
  if AMark = cmCheck then
    Result.DrawPolyLineAntialias([PointF(4.8 * s, 8.2 * s), PointF(7 * s, 10.5 * s),
      PointF(11.2 * s, 5.6 * s)], BGRAWhite, 1.8 * s)
  else
    Result.DrawLineAntialias(5 * s, 8 * s, 11 * s, 8 * s, BGRAWhite, 1.8 * s);
end;

procedure FillCheckIcons(AImages: TCustomImageList);
var
  Mark: TCheckMark;
  Set_: TIconSet;
  i: integer;
begin
  PrepareList(AImages);
  for Mark := Low(TCheckMark) to High(TCheckMark) do
  begin
    for i := 0 to High(IconSizes) do
      Set_[i] := DrawCheck(IconSizes[i], Mark);
    AddIcon(AImages, Set_);
  end;
end;

{ ---------------------------------------------------------------------------
  TGittanFileIcons
  --------------------------------------------------------------------------- }

type
  TLanguage = record
    Mark: string;
    { As $RRGGBB: near the color GitHub gives the language, a little
      muted. }
    Color: cardinal;
    { Each with a space after it. }
    Exts: string;
  end;

const
  Languages: array[0..22] of TLanguage = (
    (Mark: 'P'; Color: $B4BE3F; Exts: '.pas .pp .inc .lpr .dpr .dpk .lfm .dfm '),
    (Mark: 'C'; Color: $6B7480; Exts: '.c .h '),
    (Mark: 'C+'; Color: $D9527E; Exts: '.cc .cpp .cxx .hh .hpp .hxx '),
    (Mark: 'C#'; Color: $3F9A4A; Exts: '.cs '),
    (Mark: 'OC'; Color: $4A86E0; Exts: '.m .mm '),
    (Mark: 'JS'; Color: $E5CF4B; Exts: '.js .mjs .cjs .jsx '),
    (Mark: 'TS'; Color: $3A78B8; Exts: '.ts .mts .cts .tsx '),
    (Mark: 'Py'; Color: $3E74A6; Exts: '.py .pyw .pyi '),
    (Mark: 'Rs'; Color: $C98562; Exts: '.rs '),
    (Mark: 'Go'; Color: $2BA3C4; Exts: '.go '),
    (Mark: 'J'; Color: $B5762B; Exts: '.java '),
    (Mark: 'K'; Color: $9A72E0; Exts: '.kt .kts '),
    (Mark: 'S'; Color: $E2664A; Exts: '.swift '),
    (Mark: 'Rb'; Color: $A0322F; Exts: '.rb '),
    (Mark: 'ph'; Color: $6570A8; Exts: '.php '),
    (Mark: 'Lu'; Color: $3C46A0; Exts: '.lua '),
    (Mark: 'D'; Color: $22A39B; Exts: '.dart '),
    (Mark: 'V'; Color: $45A779; Exts: '.vue '),
    (Mark: 'H'; Color: $D65A38; Exts: '.html .htm '),
    (Mark: '#'; Color: $7A55A8; Exts: '.css .scss .sass .less '),
    (Mark: '$'; Color: $5F9E3A; Exts: '.sh .bash .zsh .fish '),
    (Mark: 'PS'; Color: $2F6FB0; Exts: '.ps1 .psm1 .psd1 '),
    (Mark: 'Q'; Color: $C77E22; Exts: '.sql '));
  { The looks after the languages: the gray pages, by their mark. }
  MarkLook = Length(Languages);
  FolderLook = MarkLook + Ord(High(TFileMark)) + 1;
  { Files that are not text, which get the plain page, not code's. }
  PlainExts: array[0..22] of string = ('.pdf', '.zip', '.gz', '.xz', '.bz2', '.tar', '.7z',
    '.dll', '.so', '.dylib', '.a', '.o', '.exe', '.res', '.ttf', '.otf', '.woff', '.woff2',
    '.mp3', '.mp4', '.mov', '.wav', '.jar');
  ImageExts: array[0..1] of string = ('.svg', '.icns');

{ The look of the file at APath: the index of its language, or MarkLook
  and the mark of its gray page. }
function LookOf(const APath: string): integer;
var
  Ext: string;
  Mark: TFileMark;
begin
  Ext := LowerCase(ExtractFileExt(APath));
  if Ext <> '' then
    for Result := 0 to High(Languages) do
      if Pos(Ext + ' ', Languages[Result].Exts) > 0 then
        Exit;
  if IsImagePath(APath) or MatchStr(Ext, ImageExts) then
    Mark := fmImage
  else
    case FileCategory(APath) of
      fcConfig: Mark := fmConfig;
      fcDocs: Mark := fmText;
      else
        { A name with no extension (LICENSE) says nothing. }
        if (Ext = '') or MatchStr(Ext, PlainExts) then
          Mark := fmText
        else
          Mark := fmCode;
    end;
  Result := MarkLook + Ord(Mark);
end;

{ The page of a language, a little wider than the gray one to have room
  for the mark, which is white, or dark on a light color. }
function DrawLanguage(ASize: integer; const ALanguage: TLanguage): TBGRABitmap;
var
  s: single;
  Color, Ink: TBGRAPixel;
  Wide: integer;
begin
  Result := TBGRABitmap.Create(ASize, ASize, BGRAPixelTransparent);
  s := ASize / 16;
  Color := BGRA((ALanguage.Color shr 16) and $FF, (ALanguage.Color shr 8) and $FF,
    ALanguage.Color and $FF);
  Result.FillPolyAntialias([PointF(2 * s, 1 * s), PointF(10.5 * s, 1 * s),
    PointF(14 * s, 4.5 * s), PointF(14 * s, 15 * s), PointF(2 * s, 15 * s)], Color);
  Result.FillPolyAntialias([PointF(10.5 * s, 1 * s), PointF(10.5 * s, 4.5 * s),
    PointF(14 * s, 4.5 * s)], BGRA(Color.red * 2 div 3, Color.green * 2 div 3,
    Color.blue * 2 div 3));
  Ink := BGRAWhite;
  if Color.red * 299 + Color.green * 587 + Color.blue * 114 > 160000 then
    Ink := BGRA($26, $28, $20);
  Result.FontName := 'default';
  Result.FontStyle := [fsBold];
  Result.FontQuality := fqFineAntialiasing;
  Result.FontFullHeight := Round(11 * s);
  { Two wide letters are made smaller, to stay on the page. }
  Wide := Result.TextSize(ALanguage.Mark).cx;
  if Wide > 11 * s then
    Result.FontFullHeight := Trunc(Result.FontFullHeight * 11 * s / Wide);
  Result.TextOut(7.6 * s, 8.6 * s - Result.FontFullHeight / 2, ALanguage.Mark, Ink, taCenter);
end;

constructor TGittanFileIcons.Create;
begin
  inherited Create;
  FSize := IconSizes[0];
  NewList;
end;

destructor TGittanFileIcons.Destroy;
begin
  FImages.Free;
  inherited Destroy;
end;

{ The list's icon i is IconSizes[i] larger or smaller by FSize. }
procedure TGittanFileIcons.NewList;
var
  Sizes: array[0..High(IconSizes)] of integer;
  i: integer;
begin
  FreeAndNil(FImages);
  FImages := TImageList.Create(nil);
  for i := 0 to High(Sizes) do
    Sizes[i] := IconSizes[i] * FSize div IconSizes[0];
  FImages.Width := FSize;
  FImages.Height := FSize;
  FImages.RegisterResolutions(Sizes);
  FImages.Scaled := True;
end;

procedure TGittanFileIcons.SetSize(AValue: integer);
var
  i: integer;
begin
  if (AValue = FSize) or (AValue < 4) then
    Exit;
  FSize := AValue;
  NewList;
  for i := 0 to High(FKeys) do
    Draw(FKeys[i]);
end;

procedure TGittanFileIcons.Draw(AKey: integer);
var
  Set_: TIconSet;
  Look, Change, Pixels, i: integer;
begin
  Look := AKey div (KindCount + 1);
  Change := AKey mod (KindCount + 1) - 1;
  for i := 0 to High(IconSizes) do
  begin
    Pixels := IconSizes[i] * FSize div IconSizes[0];
    if Look = FolderLook then
      Set_[i] := DrawFolder(Pixels)
    else if Look < MarkLook then
      Set_[i] := DrawLanguage(Pixels, Languages[Look])
    else
      Set_[i] := DrawFile(Pixels, TFileMark(Look - MarkLook));
    if Change >= 0 then
      AddDot(Set_[i], TGittanChangeKind(Change), Look <> FolderLook);
  end;
  AddIcon(FImages, Set_);
end;

function TGittanFileIcons.IndexOf(ALook: integer; AChanged: boolean;
  AKind: TGittanChangeKind): integer;
var
  Key: integer;
begin
  Key := ALook * (KindCount + 1);
  if AChanged then
    Inc(Key, 1 + Ord(AKind));
  for Result := 0 to High(FKeys) do
    if FKeys[Result] = Key then
      Exit;
  Draw(Key);
  Result := Length(FKeys);
  SetLength(FKeys, Result + 1);
  FKeys[Result] := Key;
end;

function TGittanFileIcons.Folder: integer;
begin
  Result := IndexOf(FolderLook, False, ckModified);
end;

function TGittanFileIcons.ChangedFolder(AKind: TGittanChangeKind): integer;
begin
  Result := IndexOf(FolderLook, True, AKind);
end;

function TGittanFileIcons.Icon(const APath: string): integer;
begin
  Result := IndexOf(LookOf(APath), False, ckModified);
end;

function TGittanFileIcons.ChangedIcon(const APath: string; AKind: TGittanChangeKind): integer;
begin
  Result := IndexOf(LookOf(APath), True, AKind);
end;

end.
