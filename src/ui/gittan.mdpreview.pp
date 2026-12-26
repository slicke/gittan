unit gittan.mdpreview;

{** The preview of a Markdown, HTML or SVG file beside the editor: the
  text drawn as GitHub draws it (headings, lists, tables, quotes,
  highlighted code, images), by the vendored LazInk (vendor/lazink),
  which lays HTML and Markdown out on the canvas with no browser engine.
  LazInk draws no SVG, so an SVG file, and an SVG image a page links to,
  is drawn by BGRABitmap's BGRASVG and handed to the page as a PNG
  through OnResource, as is a picture in a format LazInk does not read
  (a TGA, a PSD) that the image view does. A changed SVG is drawn twice, before and after,
  at one scale, each under a caption with its size, the new one telling
  how many of the pixels differ, as the image view does. A changed
  Markdown or HTML page is drawn with its changes marked (see
  gittan.richdiff): a bar beside the blocks that are new or changed, and
  the deleted ones struck through where they were.

  The page takes its colors from the form, as the image view does, and
  keeps its scroll position when the same file is shown again, so it
  follows an edit without jumping to the top. With FetchImages set the
  images of the web are fetched, a few at a time, and drawn as they come
  (gittan.webimages); without it their text stands for them. An image in
  a <picture> is the source for the color scheme shown. Relative images and links
  are resolved against the file's folder; a link to another local file
  goes to OnOpenFile, one to the web to the browser, and one to a
  heading of the page scrolls there. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, Graphics, LMessages, InkPage, InkDom, gittan.job, gittan.webimages;

type
  {** A local file a link points at, by its full path. }
  TGittanOpenFileEvent = procedure(Sender: TObject; const AFileName: string) of object;

  { TGittanMarkdownPreview }

  TGittanMarkdownPreview = class(TInkPage)
  private
    FFileName, FText, FOldText, FRoot: string;
    FCompare: boolean;
    FSvgSerial, FSvgZoom: integer;
    FBack, FFore, FDim, FLink: TColor;
    FDark: boolean;
    FOnOpenFile: TGittanOpenFileEvent;
    { The images of the web by their address: those that came (their
      bytes in FWebData), those that did not, the ones waiting and the
      jobs that fetch. FWebUses holds "address<TAB>the page's own" for
      the images to draw again when one comes. }
    FFetchImages, FLocalFiles: boolean;
    { The page's images that share an address but not their <picture>'s
      sources have addresses of their own (SplitPictures). }
    FSplit: boolean;
    FWebUrls, FWebFailed, FWebQueue, FWebUses: TStringList;
    { The pixels LazInk holds of each image of the web, by what the page
      calls it: it keeps those of the page at FWebPixelsFor decoded, also
      when that is loaded again. FWebMoving are the GIFs and WebPs, which
      it decodes anew for each <img> and does not keep. }
    FWebPixels, FWebMoving: TStringList;
    FWebPixelsFor: string;
    { What each image of the page FPicturesFor is drawn from
      (PictureSourcesChanged). }
    FPictures: TStringList;
    FPicturesFor: string;
    FWebData: array of RawByteString;
    FWebBytes: int64;
    FWebFailedAt: QWord;
    FWebJobs: TList;
    FWebDone: TGittanJobReaper;
    procedure ForgetWebImages;
    procedure RetryWebImages;
    procedure StartWebJobs;
    procedure ShowingAsync(Data: PtrInt);
    procedure PixelsOfPage;
    procedure WebImageDone(Sender: TObject);
    function PictureSource(AImage: TInkNode; ADark: boolean): string;
    function OwnSource(AImage: TInkNode): string;
    procedure SplitPictures;
    function ShownSource(const AUrl: string; out AOwn: string): string;
    function WebResource(const AUrl, AShown: string; ADest: TStream): boolean;
    procedure SetFetchImages(AValue: boolean);
    procedure ApplyStyle;
    procedure Show(const AFileName, AText, AOldText: string; ACompare: boolean);
    procedure Load;
    procedure ShowSvg(const AText: string);
    procedure ShowSvgChange;
    procedure ShowRichDiff;
    function MayRead(const APath: string): boolean;
    procedure PicturesChanged;
    procedure PictureSourcesChanged;
    function ReadWebImage(const AUrl, AShown: string; ADest: TStream): boolean;
    procedure PageResource(Sender: TObject; const URL: string; Destination: TStream;
      var Handled: boolean);
    function DrawnResource(const AUrl, AShown: string; ADest: TStream): boolean;
    procedure PageLinkActivate(Sender: TObject; const Link: TInkLinkInfo;
      var Handled: boolean);
  protected
    procedure CMShowingChanged(var Message: TLMessage); message CM_SHOWINGCHANGED;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    {** Shows AText, the text of the file AFileName (a full path, which
      places its relative links and images), as Markdown, HTML or SVG by
      its extension. The same text again does nothing; the same file
      keeps the scroll position. }
    procedure ShowFile(const AFileName, AText: string);
    {** Shows a change of the file AFileName: ANew, its new text, as
      ShowFile does, an SVG as AOld and ANew drawn one above the other,
      before and after, and a Markdown or HTML page with what changed
      since AOld marked. An empty side has no version (an added or a
      deleted file); an added page is shown as it is. }
    procedure ShowChange(const AFileName, AOld, ANew: string);
    {** Forgets the text, so the next ShowFile draws it again. }
    procedure Clear;
    {** The hosts the page's images would be fetched from, each once, in
      the page's order. }
    function WebHosts: TStringArray;
    {** The palette: the background, the text, quotes and rules, and
      links. ADark picks the page's color scheme. }
    procedure SetColors(ABack, AText, ADim, ALink: TColor; ADark: boolean);
    {** The size of the body text in points, which the headings and the
      code are measured from. }
    procedure SetFontSize(ASize: integer);
    property FileName: string read FFileName;
    {** The repository's folder. A page reads images and style sheets
      below it and below its own folder, and nothing else. }
    property Root: string read FRoot write FRoot;
    {** Whether the page reads files at all, on unless set off, for a
      text that is of no folder. }
    property LocalFiles: boolean read FLocalFiles write FLocalFiles;
    {** Whether images are fetched from the web. Turned on or off the page
      shown is drawn again with them or without, so one of another
      repository is to be loaded first. None is asked for while the page
      is hidden, itself or what it stands in. }
    property FetchImages: boolean read FFetchImages write SetFetchImages;
    property OnOpenFile: TGittanOpenFileEvent read FOnOpenFile write FOnOpenFile;
  end;

{** Whether APath names a Markdown file, by its extension. }
function IsMarkdownPath(const APath: string): boolean;

{** Whether APath names an HTML file, by its extension. }
function IsHtmlPath(const APath: string): boolean;

{** Whether APath names an SVG file, by its extension. }
function IsSvgPath(const APath: string): boolean;

{** Whether the preview shows APath: Markdown, HTML or SVG. }
function IsPreviewPath(const APath: string): boolean;

implementation

uses
  Forms, LCLIntf, URIParser, Math, BGRABitmap, BGRABitmapTypes, BGRASVG, BGRACanvas2D,
  InkMarkdown, InkWebP, gittan.forge, gittan.imagediff, gittan.richdiff, gittan.theme, gittan.git,
  gittan.repofiles, gittan.ext.fs, gittan.http, gittan.svgguard, gittan.textfile, gittan.reviews;

resourcestring
  rsCannotReadSvg = 'The SVG cannot be read.';
  rsCannotDraw = 'Cannot draw this SVG';

const
  { The attribute an <img> given another address keeps its own in. }
  OwnSourceAttr = 'data-gittan-src';
  { The URL of the SVG file the page shows, numbered per load, since
    LazInk keeps a picture by its URL. }
  SvgScheme = 'gittan-svg:';
  { The end of the URL of the old side of a change. }
  OldSuffix = '-old.png';
  { A small SVG, an icon, is drawn larger: up to this many pixels on its
    longer side, a whole number of times its size. }
  SvgMinSide = 256;
  SvgMaxZoom = 8;
  { Images of the web: how many are fetched at a time and for one page,
    their bytes together, and how long after a failure the page asks
    again when it is shown. }
  WebImagesAtOnce = 4;
  MaxWebImages = 200;
  MaxWebBytes = 100 * 1024 * 1024;
  { Decoded, four bytes each: two of the largest images there may be. }
  MaxWebPixels = 2 * MaxImagePixels;
  WebRetryMs = 60 * 1000;

function IsMarkdownPath(const APath: string): boolean;
var
  Ext: string;
begin
  Ext := LowerCase(ExtractFileExt(APath));
  Result := (Ext = '.md') or (Ext = '.markdown') or (Ext = '.mdown') or
    (Ext = '.mkd') or (Ext = '.mkdn');
end;

function IsHtmlPath(const APath: string): boolean;
var
  Ext: string;
begin
  Ext := LowerCase(ExtractFileExt(APath));
  Result := (Ext = '.html') or (Ext = '.htm');
end;

function IsSvgPath(const APath: string): boolean;
begin
  Result := LowerCase(ExtractFileExt(APath)) = '.svg';
end;

function IsPreviewPath(const APath: string): boolean;
begin
  Result := IsMarkdownPath(APath) or IsHtmlPath(APath) or IsSvgPath(APath);
end;

{ The size ASvg is drawn at by itself, in pixels; 0 by 0 when
  it cannot be read. }
function SvgSize(ASvg: TBGRASVG): TPointF;
begin
  if ASvg.preserveAspectRatio.Preserve then
    Result := ASvg.ViewSizeInUnit[cuPixel]
  else
    Result := PointF(ASvg.WidthAsPixel, ASvg.HeightAsPixel);
end;

{ The size of AText, an SVG, in pixels; 0 by 0 when it cannot be read. }
function SvgTextSize(const AText: string): TPointF;
var
  Svg: TBGRASVG;
begin
  Result := PointF(0, 0);
  if (AText = '') or XmlTooDeep(AText) then
    Exit;
  try
    Svg := TBGRASVG.CreateFromString(AText);
    try
      Result := SvgSize(Svg);
      { Too large to draw: shown as one that cannot be read. }
      if ImageTooLarge(Result.X, Result.Y) or SvgTooHeavy(Svg) then
        Result := PointF(0, 0);
    finally
      Svg.Free;
    end;
  except
    Result := PointF(0, 0);
  end;
end;

{ AText, an SVG, drawn AZoom times its size; nil when it cannot be read,
  has no size or is too heavy to draw. Smaller when it would be over
  MaxImagePixels: a page that shows it at 1x is not empty at 2x. }
function SvgBitmap(const AText: string; AZoom: single): TBGRABitmap;
var
  Svg: TBGRASVG;
  C2d: TBGRACanvas2D;
  Size: TPointF;
begin
  Result := nil;
  Svg := nil;
  if XmlTooDeep(AText) then
    Exit;
  try
    try
      Svg := TBGRASVG.CreateFromString(AText);
      DropLargeImages(Svg);
      Size := SvgSize(Svg);
      if (Size.X < 1) or (Size.Y < 1) or ImageTooLarge(Size.X, Size.Y) or SvgTooHeavy(Svg) then
        Exit;
      while ImageTooLarge(Size.X * AZoom, Size.Y * AZoom) do
        AZoom := AZoom * 0.8;
      Result := TBGRABitmap.Create(Ceil(Size.X * AZoom), Ceil(Size.Y * AZoom));
      C2d := TBGRACanvas2D.Create(Result);
      try
        Svg.StretchDraw(C2d, 0, 0, Result.Width, Result.Height, True);
      finally
        C2d.Free;
      end;
    except
      FreeAndNil(Result);
    end;
  finally
    Svg.Free;
  end;
end;

{ Whether LazInk reads the picture APath itself: the formats it shows as
  a page of their own. }
function PageReadsImage(const APath: string): boolean;
var
  Ext: string;
begin
  Ext := LowerCase(ExtractFileExt(APath));
  Result := (Ext = '.png') or (Ext = '.gif') or (Ext = '.jpg') or (Ext = '.jpeg') or
    (Ext = '.bmp') or (Ext = '.ico') or (Ext = '.webp');
end;

{ The picture in the file APath decoded by DecodeImage and written to
  ADest as a PNG; False when it cannot be read, or is over
  MaxRenderImage, since it is decoded on the main thread. }
function RenderImage(const APath: string; ADest: TStream): boolean;
const
  MaxRenderImage = 64 shl 20;
var
  Data: RawByteString;
  F: TFileStream;
  Bmp: TBGRABitmap;
begin
  Result := False;
  try
    F := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
    try
      if F.Size > MaxRenderImage then
        Exit;
      SetLength(Data, F.Size);
      if Data <> '' then
        F.ReadBuffer(Data[1], Length(Data));
    finally
      F.Free;
    end;
  except
    Exit;
  end;
  Bmp := DecodeImage(Data);
  if Bmp = nil then
    Exit;
  try
    Bmp.SaveToStreamAsPng(ADest);
    Result := True;
  finally
    Bmp.Free;
  end;
end;

{ AText, an SVG, drawn AZoom times its size as a PNG into ADest. False
  when it cannot be read or has no size. }
function RenderSvg(const AText: string; AZoom: single; ADest: TStream): boolean;
var
  Bmp: TBGRABitmap;
begin
  Bmp := SvgBitmap(AText, AZoom);
  Result := Bmp <> nil;
  if Result then
    try
      Bmp.SaveToStreamAsPng(ADest);
    finally
      Bmp.Free;
    end;
end;

{ A TColor as CSS, system colors resolved. }
function Css(AColor: TColor): string;
var
  c: longint;
begin
  c := ColorToRGB(AColor);
  Result := Format('#%.2x%.2x%.2x', [Red(c), Green(c), Blue(c)]);
end;

constructor TGittanMarkdownPreview.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  BorderStyle := bsNone;
  { A README's badges and <details> are HTML; the text is the user's
    own repository, not something from the web. }
  MarkdownRawHTML := True;
  FLocalFiles := True;
  KeepHistory := False;
  OnLinkActivate := @PageLinkActivate;
  OnResource := @PageResource;
  FBack := clWindow;
  FFore := clWindowText;
  FDim := clGrayText;
  FLink := clHighlight;
  FWebUrls := TStringList.Create;
  FWebUrls.CaseSensitive := True;
  FWebFailed := TStringList.Create;
  FWebFailed.CaseSensitive := True;
  FWebQueue := TStringList.Create;
  FWebQueue.CaseSensitive := True;
  FWebUses := TStringList.Create;
  FWebUses.CaseSensitive := True;
  FWebPixels := TStringList.Create;
  FWebPixels.CaseSensitive := True;
  FWebMoving := TStringList.Create;
  FWebMoving.CaseSensitive := True;
  FWebMoving.Sorted := True;
  FPictures := TStringList.Create;
  FPictures.CaseSensitive := True;
  FWebJobs := TList.Create;
  FWebDone := TGittanJobReaper.Create;
end;

destructor TGittanMarkdownPreview.Destroy;
begin
  Application.RemoveAsyncCalls(Self);
  ForgetWebImages;
  FreeAndNil(FWebDone);
  FreeAndNil(FWebJobs);
  FreeAndNil(FWebUses);
  FreeAndNil(FWebPixels);
  FreeAndNil(FWebMoving);
  FreeAndNil(FPictures);
  FreeAndNil(FWebQueue);
  FreeAndNil(FWebFailed);
  FreeAndNil(FWebUrls);
  inherited Destroy;
end;

{ The page's own sheet: the body in the editor's colors, with room at
  the sides, at the control's font size (CSS's medium). LazInk adds GitHub's look of Markdown (quotes, code, tables)
  on top, mixed from Color and Font.Color, but shades code toward white,
  which a white page does not show, so code is shaded toward the text
  here. Images are no wider than the
  column, but never stretched past their own size or the width the page
  gives them; one from the web,
  while those are not fetched, leaves no hole when it has no text to stand in
  for it (alt="", a logo). The blocks a rich
  diff marks get a bar in the margin in the diff's colors (a table row
  and a list item a tint, since a row draws no border and an item's bar
  would fall between its bullet and its text), a deleted one struck
  through. }
procedure TGittanMarkdownPreview.ApplyStyle;
var
  Unfetched: string;
  AddedColor, ChangedColor, DeletedColor: TColor;
begin
  ChangedColor := DiffTones(FDark).Changed;
  AddedColor := DiffTones(FDark).Added;
  DeletedColor := DiffTones(FDark).Deleted;
  Unfetched := '';
  if not FFetchImages then
    Unfetched := 'img[alt=""][src^="http"] { display: none; }';
  Color := FBack;
  Font.Color := FFore;
  StyleSheet.Text :=
    'html, body { background: ' + Css(FBack) + '; }' +
    'body { color: ' + Css(FFore) + '; font-family: sans-serif; ' +
    'line-height: 1.5; margin: 0; padding: 16px 24px; }' +
    'h1, h2 { padding-bottom: 0.3em; border-bottom: 1px solid ' + Css(FDim) + '; }' +
    'a { color: ' + Css(FLink) + '; }' +
    'pre, code { background: ' + Css(MixColor(FBack, FFore, 0.07)) + '; }' +
    'pre code { background: transparent; }' +
    'img { max-width: 100%; }' +
    'img[width] { height: auto; }' +
    Unfetched +
    '.' + RichAddedClass + ', .' + RichChangedClass + ', .' + RichDeletedClass +
    ' { padding-left: 9px; margin-left: -12px; }' +
    '.' + RichAddedClass + ' { border-left: 3px solid ' + Css(AddedColor) + '; }' +
    '.' + RichChangedClass + ' { border-left: 3px solid ' + Css(ChangedColor) + '; }' +
    '.' + RichDeletedClass + ' { border-left: 3px solid ' + Css(DeletedColor) + '; ' +
    'color: ' + Css(MixColor(FFore, DeletedColor, 0.6)) + '; text-decoration: line-through; }' +
    'tr.' + RichAddedClass + ' td, li.' + RichAddedClass + ' { background: ' +
    Css(MixColor(FBack, AddedColor, 0.18)) + '; }' +
    'tr.' + RichChangedClass + ' td, li.' + RichChangedClass + ' { background: ' +
    Css(MixColor(FBack, ChangedColor, 0.18)) + '; }' +
    'tr.' + RichDeletedClass + ' td, li.' + RichDeletedClass + ' { background: ' +
    Css(MixColor(FBack, DeletedColor, 0.18)) + '; }' +
    'li.' + RichAddedClass + ', li.' + RichChangedClass + ', li.' + RichDeletedClass +
    ' { border-left: none; padding-left: 0; margin-left: 0; }';
end;

procedure TGittanMarkdownPreview.ShowFile(const AFileName, AText: string);
begin
  Show(AFileName, AText, '', False);
end;

procedure TGittanMarkdownPreview.ShowChange(const AFileName, AOld, ANew: string);
begin
  Show(AFileName, ANew, AOld, IsSvgPath(AFileName) or
    ((AOld <> '') and (AOld <> ANew)));
end;

procedure TGittanMarkdownPreview.Show(const AFileName, AText, AOldText: string;
  ACompare: boolean);
var
  Same: boolean;
  Y: integer;
begin
  if (AFileName = FFileName) and (AText = FText) and (ACompare = FCompare) and
    (AOldText = FOldText) then
  begin
    RetryWebImages;
    Exit;
  end;
  Same := AFileName = FFileName;
  if not Same then
    ForgetWebImages;
  Y := ScrollY;
  FFileName := AFileName;
  FText := AText;
  FOldText := AOldText;
  FCompare := ACompare;
  Load;
  if Same then
    ScrollTo(Y);
end;

{ Puts the text kept in the fields on the page. Every load is a step of
  the page's history; the preview has none. }
procedure TGittanMarkdownPreview.Load;
begin
  FSplit := False;
  if FCompare and IsSvgPath(FFileName) then
    ShowSvgChange
  else if FCompare then
    ShowRichDiff
  else if IsSvgPath(FFileName) then
    ShowSvg(FText)
  else if IsHtmlPath(FFileName) then
    LoadHTML(FText, FilenameToURI(FFileName))
  else
    LoadMarkdown(TameMarkdown(FText), FilenameToURI(FFileName));
  SplitPictures;
  PixelsOfPage;
  PictureSourcesChanged;
end;

{ Another page: LazInk has let go of the pictures of the one before. }
procedure TGittanMarkdownPreview.PixelsOfPage;
begin
  if FWebPixelsFor = Location then
    Exit;
  FWebPixelsFor := Location;
  FWebPixels.Clear;
  FWebMoving.Clear;
end;

{ LazInk keeps the images of a page that is loaded again, by address: one
  whose <picture> names another source now is asked for anew. }
procedure TGittanMarkdownPreview.PictureSourcesChanged;
var
  Images: TInkNodeArray;
  Now_, Other: TStringList;
  Url: string;
  i, k: integer;
begin
  Now_ := TStringList.Create;
  Other := TStringList.Create;
  try
    if Document <> nil then
    begin
      Images := Document.GetElementsByTagName('img');
      for i := 0 to High(Images) do
      begin
        Url := ResolveURL(Images[i].GetAttribute('src')) + #9;
        Now_.Add(Url + OwnSource(Images[i]) + #9 + PictureSource(Images[i], False) + #9 +
          PictureSource(Images[i], True));
        if FPicturesFor = FFileName then
          for k := 0 to FPictures.Count - 1 do
            if (Copy(FPictures[k], 1, Length(Url)) = Url) and
              (FPictures[k] <> Now_[Now_.Count - 1]) and (Other.IndexOf(Url) < 0) then
              Other.Add(Url);
      end;
    end;
    FPicturesFor := FFileName;
    FPictures.Assign(Now_);
    for i := 0 to Other.Count - 1 do
      ResourceChanged(Copy(Other[i], 1, Length(Other[i]) - 1));
  finally
    Now_.Free;
    Other.Free;
  end;
end;

{ LazInk asks for an image by its address alone, so two <picture>s with
  the same <img> and other sources would show one image. The later of
  them get an address of their own, a fragment more, which OwnSource
  sees through; the page is then loaded again from its tree. }
procedure TGittanMarkdownPreview.SplitPictures;
var
  Images: TInkNodeArray;
  Seen: TStringList;
  Url, Sources: string;
  i, At, Count: integer;
begin
  if Document = nil then
    Exit;
  Count := 0;
  Images := Document.GetElementsByTagName('img');
  Seen := TStringList.Create;
  try
    Seen.CaseSensitive := True;
    for i := 0 to High(Images) do
    begin
      Url := ResolveURL(Images[i].GetAttribute('src'));
      Sources := PictureSource(Images[i], False) + #9 + PictureSource(Images[i], True);
      if Images[i].GetAttribute('src') = '' then
        Continue;
      At := 0;
      while (At < Seen.Count) and (Copy(Seen[At], 1, Length(Url) + 1) <> Url + #9) do
        Inc(At);
      if At = Seen.Count then
        Seen.Add(Url + #9 + Sources)
      else if Seen[At] <> Url + #9 + Sources then
      begin
        Inc(Count);
        Images[i].SetAttribute(OwnSourceAttr, Images[i].GetAttribute('src'));
        if Pos('#', Url) = 0 then
          Url := Url + '#';
        Images[i].SetAttribute('src', Url + 'gittan-' + IntToStr(Count));
      end;
    end;
  finally
    Seen.Free;
  end;
  if Count = 0 then
    Exit;
  FSplit := True;
  LoadHTML(InkSerializeHTML(Document), FilenameToURI(FFileName),
    IsMarkdownPath(FFileName) and not FCompare);
end;

{ The SVG centered on a page of its own, at its size or, a small one, a
  whole number of times larger; PageResource draws it at the screen's
  pixels. One that cannot be read says so. }
procedure TGittanMarkdownPreview.ShowSvg(const AText: string);
var
  Size: TPointF;
begin
  Size := SvgTextSize(AText);
  Inc(FSvgSerial);
  if (Size.X < 1) or (Size.Y < 1) then
  begin
    LoadHTML('<p style="text-align: center; color: ' + Css(FDim) + '">' +
      rsCannotReadSvg + '</p>');
    Exit;
  end;
  FSvgZoom := EnsureRange(Trunc(SvgMinSide / Max(Size.X, Size.Y)), 1, SvgMaxZoom);
  LoadHTML(Format('<p style="text-align: center"><img src="%s%d.png" ' +
    'style="width: %dpx"></p>', [SvgScheme, FSvgSerial, Ceil(Size.X * FSvgZoom)]),
    FilenameToURI(FFileName));
end;

{ Both sides of a changed SVG, before over after, at one scale: the
  zoom ShowSvg would give the larger of the two. Each has a caption with
  its size in pixels and bytes, the new side how many of the pixels
  differ when the sizes match (counted at the SVG's own size); a side
  without a version, or one that cannot be drawn, says so in a dotted
  box. }
procedure TGittanMarkdownPreview.ShowSvgChange;
const
  Suffix: array[0..1] of string = (OldSuffix, '.png');
var
  Texts: array[0..1] of string;
  Sizes: array[0..1] of TPointF;
  Bmps: array[0..1] of TBGRABitmap;
  Differing: int64;
  Html, Detail, Faint: string;
  Side: integer;
  Longest: single;
  Drawn: boolean;
begin
  Texts[0] := FOldText;
  Texts[1] := FText;
  Longest := 0;
  for Side := 0 to 1 do
  begin
    Sizes[Side] := SvgTextSize(Texts[Side]);
    if (Sizes[Side].X >= 1) and (Sizes[Side].Y >= 1) then
      Longest := Max(Longest, Max(Sizes[Side].X, Sizes[Side].Y));
  end;
  FSvgZoom := 1;
  if Longest > 0 then
    FSvgZoom := EnsureRange(Trunc(SvgMinSide / Longest), 1, SvgMaxZoom);
  Differing := -1;
  if (Sizes[0].X >= 1) and (Sizes[1].X >= 1) then
  begin
    Bmps[0] := SvgBitmap(Texts[0], 1);
    Bmps[1] := SvgBitmap(Texts[1], 1);
    try
      Differing := DifferingPixels(Bmps[0], Bmps[1]);
    finally
      Bmps[0].Free;
      Bmps[1].Free;
    end;
  end;
  Inc(FSvgSerial);
  Faint := Css(MixColor(FBack, FFore, 0.55));
  Html := '';
  for Side := 0 to 1 do
  begin
    if Side = 0 then
      Html := Html + '<p style="margin: 0 0 4px 0"><b>' + rsBefore + '</b>'
    else
      Html := Html + '<p style="margin: 24px 0 4px 0"><b>' + rsAfter + '</b>';
    Detail := '';
    Drawn := (Texts[Side] <> '') and (Sizes[Side].X >= 1) and (Sizes[Side].Y >= 1);
    if Drawn then
    begin
      Detail := Format(rsImageSize, [Ceil(Sizes[Side].X), Ceil(Sizes[Side].Y)]) +
        ' · ' + ByteSize(Length(Texts[Side]));
      if (Side = 1) and (Differing >= 0) then
        Detail := Detail + ' · ' + DifferingNote(Differing,
          int64(Ceil(Sizes[1].X)) * Ceil(Sizes[1].Y));
    end
    else if Texts[Side] <> '' then
      Detail := ByteSize(Length(Texts[Side]));
    if Detail <> '' then
      Html := Html + '<br><span style="color: ' + Faint + '">' + Detail + '</span>';
    Html := Html + '</p>';
    if Texts[Side] = '' then
      Html := Html + '<p style="text-align: center; color: ' + Faint +
        '; border: 1px dashed ' + Faint + '; padding: 24px">' + rsNotInVersion + '</p>'
    else if not Drawn then
      Html := Html + '<p style="text-align: center; color: ' + Faint +
        '; border: 1px dashed ' + Faint + '; padding: 24px">' + rsCannotDraw + '</p>'
    else
      Html := Html + Format('<p style="text-align: center"><img src="%s%d%s" ' +
        'style="width: %dpx"></p>', [SvgScheme, FSvgSerial, Suffix[Side],
        Ceil(Sizes[Side].X * FSvgZoom)]);
  end;
  LoadHTML(Html, FilenameToURI(FFileName));
end;

{ The new page with its changes from the old marked, the classes of
  gittan.richdiff drawn by the style sheet. It is loaded as HTML, which
  LazInk does not give the look of Markdown (MarkdownSheet), so a
  Markdown page carries that sheet itself, followed by ours again, since
  a page's own sheet wins over the host's. The sheet is in the control's
  colors, so SetColors loads the page again. }
procedure TGittanMarkdownPreview.ShowRichDiff;
var
  Html: string;
  p: integer;
begin
  if IsHtmlPath(FFileName) then
  begin
    LoadHTML(MarkRichDiff(FOldText, FText), FilenameToURI(FFileName));
    Exit;
  end;
  Html := MarkRichDiff(MarkdownToHTML(TameMarkdown(FOldText), [imoRawHTML]),
    MarkdownToHTML(TameMarkdown(FText), [imoRawHTML]));
  p := Pos('<head>', Html);
  if p > 0 then
    Insert('<style>' + MarkdownSheet + StyleSheet.Text + '</style>', Html,
      p + Length('<head>'));
  LoadHTML(Html, FilenameToURI(FFileName));
end;

{ Whether the page may read the file APath: one of the repository's, or
  in the folder of the page's file, by its name first and then by where
  its links lead. A page of a cloned repository names any path, a link
  committed to it leads anywhere, and on Windows looking one up on
  //host/share signs in to that host. }
function TGittanMarkdownPreview.MayRead(const APath: string): boolean;
begin
  Result := FLocalFiles and (LiesInFolder(FRoot, APath) and LeadsIntoFolder(FRoot, APath) or
    LiesInFolder(ExtractFileDir(FFileName), APath) and
    LeadsIntoFolder(ExtractFileDir(FFileName), APath));
end;

{ The SVG file shown, both sides of a changed one, and an SVG image of a
  page, drawn as a PNG: the file at the screen's pixels at the width
  ShowSvg or ShowSvgChange set, an image at its own size, since the
  page draws it at the PNG's. A <picture>'s source that cannot be had,
  one of the web while those are not fetched, leaves the <img>'s own
  file.
  Whatever is not handled LazInk opens by itself at URL, so a file there
  the page may not read is handled with nothing in it. }
procedure TGittanMarkdownPreview.PageResource(Sender: TObject; const URL: string;
  Destination: TStream; var Handled: boolean);
var
  Path, Shown, Own: string;
begin
  if Copy(URL, 1, Length(SvgScheme)) = SvgScheme then
  begin
    if Copy(URL, Length(URL) - Length(OldSuffix) + 1, MaxInt) = OldSuffix then
      Handled := RenderSvg(FOldText, FSvgZoom * GetCanvasScaleFactor, Destination)
    else
      Handled := RenderSvg(FText, FSvgZoom * GetCanvasScaleFactor, Destination);
    Exit;
  end;
  Shown := ShownSource(URL, Own);
  Handled := (Shown <> '') and DrawnResource(URL, Shown, Destination);
  if not Handled and (Own <> '') and (Own <> Shown) and not IsWebUrl(Own) then
  begin
    Destination.Size := 0;
    Handled := DrawnResource(URL, Own, Destination);
  end;
  if not Handled and URIToFilename(URL, Path) and not MayRead(Path) then
  begin
    Destination.Size := 0;
    Handled := True;
  end;
end;

{ The image at AShown in ADest, for the one the page has at AUrl; False
  when it is not there, may not be read or cannot be drawn, and for a
  file at AUrl itself that LazInk reads. }
function TGittanMarkdownPreview.DrawnResource(const AUrl, AShown: string;
  ADest: TStream): boolean;
var
  Path: string;
  Lines: TStringList;
  F: TFileStream;
begin
  Result := False;
  if IsWebUrl(AShown) then
    Exit(FFetchImages and WebResource(AUrl, AShown, ADest));
  if not URIToFilename(AShown, Path) or not MayRead(Path) or not FileExists(Path) then
    Exit;
  if IsSvgPath(Path) then
  begin
    Lines := TStringList.Create;
    try
      Lines.LoadFromFile(Path);
      Result := RenderSvg(Lines.Text, 1, ADest);
    finally
      Lines.Free;
    end;
  end
  else if IsImagePath(Path) and not PageReadsImage(Path) then
    Result := RenderImage(Path, ADest)
  else if AShown <> AUrl then
  try
    { LazInk would open the <img>'s own. }
    F := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
    try
      ADest.CopyFrom(F, 0);
      Result := True;
    finally
      F.Free;
    end;
  except
    on EStreamError do
      Result := False;
  end;
end;

procedure TGittanMarkdownPreview.Clear;
begin
  { Nothing is fetched for a page no one sees. }
  ForgetWebImages;
  FFileName := '';
  FText := '';
  FOldText := '';
  FCompare := False;
end;

procedure TGittanMarkdownPreview.SetColors(ABack, AText, ADim, ALink: TColor;
  ADark: boolean);
var
  Y: integer;
  Scheme: boolean;
begin
  Scheme := FDark <> ADark;
  FBack := ABack;
  FFore := AText;
  FDim := ADim;
  FLink := ALink;
  FDark := ADark;
  if ADark then
    ColorScheme := icsDark
  else
    ColorScheme := icsLight;
  ApplyStyle;
  if FCompare and not IsSvgPath(FFileName) then
  begin
    Y := ScrollY;
    Load;
    ScrollTo(Y);
  end;
  { A <picture> has another source for the other scheme. }
  if Scheme then
    PicturesChanged;
end;

{ Asks for the image of every <picture> again: LazInk keeps those it has
  drawn, by the <img>'s own address. }
procedure TGittanMarkdownPreview.PicturesChanged;
var
  Images: TInkNodeArray;
  i: integer;
begin
  if Document = nil then
    Exit;
  Images := Document.GetElementsByTagName('img');
  for i := 0 to High(Images) do
    if (Images[i].Parent <> nil) and Images[i].Parent.IsElement('picture') then
      ResourceChanged(ResolveURL(Images[i].GetAttribute('src')));
end;

procedure TGittanMarkdownPreview.SetFetchImages(AValue: boolean);
var
  Uses_: TStringList;
  i, Y: integer;
begin
  if FFetchImages = AValue then
    Exit;
  FFetchImages := AValue;
  Uses_ := TStringList.Create;
  try
    if not AValue then
    begin
      Uses_.Assign(FWebUses);
      { Those it has from before the page was shown again, too. }
      for i := 0 to FWebPixels.Count - 1 do
        Uses_.Add(#9 + FWebPixels[i]);
      for i := 0 to FWebMoving.Count - 1 do
        Uses_.Add(#9 + FWebMoving[i]);
      ForgetWebImages;
      FWebPixels.Clear;
      FWebMoving.Clear;
    end;
    { The style sheet set reads the page again, which asks for the
      images; a rich diff has the sheet in it. }
    ApplyStyle;
    if FCompare and (FFileName <> '') and not IsSvgPath(FFileName) then
    begin
      Y := ScrollY;
      Load;
      ScrollTo(Y);
    end;
    { LazInk keeps those it has drawn. }
    for i := 0 to Uses_.Count - 1 do
      ResourceChanged(Copy(Uses_[i], Pos(#9, Uses_[i]) + 1, MaxInt));
    { Until now its <img>'s own file stood in for a source of the web. }
    if AValue then
      PicturesChanged;
  finally
    Uses_.Free;
  end;
end;

function TGittanMarkdownPreview.WebHosts: TStringArray;
var
  Images: TInkNodeArray;
  Hosts: TStringList;
  Url, Host, Path: string;
  Secure: boolean;
  i, Port: integer;
begin
  Result := nil;
  if Document = nil then
    Exit;
  Hosts := TStringList.Create;
  try
    Images := Document.GetElementsByTagName('img');
    for i := 0 to High(Images) do
    begin
      Url := PictureSource(Images[i], FDark);
      if Url = '' then
        Url := OwnSource(Images[i]);
      if MayFetchImage(Url) and SplitUrl(Url, Secure, Host, Port, Path) and
        (Hosts.IndexOf(Host) < 0) then
        Hosts.Add(LowerCase(Host));
    end;
    Result := Hosts.ToStringArray;
  finally
    Hosts.Free;
  end;
end;

{ Another page: what was fetched for this one goes, and what is still on
  its way is given up. }
procedure TGittanMarkdownPreview.ForgetWebImages;
var
  i: integer;
begin
  for i := 0 to FWebJobs.Count - 1 do
  begin
    TGittanWebImageJob(FWebJobs[i]).Stop;
    FWebDone.Add(TGittanWebImageJob(FWebJobs[i]));
  end;
  FWebJobs.Clear;
  FWebUrls.Clear;
  FWebData := nil;
  FWebBytes := 0;
  FWebFailed.Clear;
  FWebQueue.Clear;
  FWebUses.Clear;
end;

{ Hidden, itself or what it stands in, the page fetches nothing: what is
  on its way is given up, and asked for again when the page is shown. A
  refresh may hide a page and show it at once, so only what it has come
  to is looked at. }
procedure TGittanMarkdownPreview.CMShowingChanged(var Message: TLMessage);
begin
  inherited;
  if ComponentState * [csDestroying, csDesigning] <> [] then
    Exit;
  Application.RemoveAsyncCalls(Self);
  Application.QueueAsyncCall(@ShowingAsync, 0);
end;

procedure TGittanMarkdownPreview.ShowingAsync(Data: PtrInt);
var
  i: integer;
begin
  if not Showing then
  begin
    for i := FWebJobs.Count - 1 downto 0 do
    begin
      FWebQueue.Insert(0, TGittanWebImageJob(FWebJobs[i]).Url);
      TGittanWebImageJob(FWebJobs[i]).Stop;
      FWebDone.Add(TGittanWebImageJob(FWebJobs[i]));
    end;
    FWebJobs.Clear;
  end
  else
    RetryWebImages;
  StartWebJobs;
end;

{ The page is shown again a while after an image did not come, as the
  network was away: those are asked for once more. }
procedure TGittanMarkdownPreview.RetryWebImages;
begin
  if (FWebFailed.Count = 0) or (GetTickCount64 - FWebFailedAt < WebRetryMs) then
    Exit;
  FWebQueue.AddStrings(FWebFailed);
  FWebFailed.Clear;
  StartWebJobs;
end;

procedure TGittanMarkdownPreview.StartWebJobs;
var
  Job: TGittanWebImageJob;
begin
  FWebDone.FreeFinished(False);
  if not Showing then
    Exit;
  while (FWebQueue.Count > 0) and (FWebJobs.Count < WebImagesAtOnce) do
  begin
    Job := TGittanWebImageJob.Create(FWebQueue[0]);
    FWebQueue.Delete(0);
    FWebJobs.Add(Job);
    Job.OnDone := @WebImageDone;
    Job.Start;
  end;
end;

{ An image came: every one of the page's that shows it is drawn again. }
procedure TGittanMarkdownPreview.WebImageDone(Sender: TObject);
var
  Job: TGittanWebImageJob;
  Uses_: TStringList;
  i: integer;
begin
  Job := Sender as TGittanWebImageJob;
  if FWebJobs.Remove(Job) < 0 then
    Exit;
  FWebDone.Add(Job);
  if (Job.Bytes = '') or (FWebBytes + Length(Job.Bytes) > MaxWebBytes) then
  begin
    FWebFailed.Add(Job.Url);
    FWebFailedAt := GetTickCount64;
  end
  else
  begin
    FWebUrls.Add(Job.Url);
    SetLength(FWebData, FWebUrls.Count);
    FWebData[High(FWebData)] := Job.Bytes;
    Inc(FWebBytes, Length(Job.Bytes));
    { Drawing asks for the images again, which may add to the list. }
    Uses_ := TStringList.Create;
    try
      Uses_.Assign(FWebUses);
      for i := 0 to Uses_.Count - 1 do
        if Copy(Uses_[i], 1, Length(Job.Url) + 1) = Job.Url + #9 then
          ResourceChanged(Copy(Uses_[i], Length(Job.Url) + 2, MaxInt));
    finally
      Uses_.Free;
    end;
  end;
  StartWebJobs;
end;

{ Whether AData is a WebP that moves and LazInk can draw. }
function MovingWebP(const AData: RawByteString): boolean;
var
  Size: TPoint;
  Stream: TStringStream;
  WebP: TInkWebP;
begin
  Result := False;
  if not InkIsWebP(Copy(AData, 1, 12)) then
    Exit;
  Size := WebPHeaderSize(AData);
  if (Size.X < 1) or (Size.Y < 1) or ImageTooLarge(Size.X, Size.Y) then
    Exit;
  Stream := TStringStream.Create(AData);
  try
    try
      WebP := TInkWebP.Create(Stream);
      try
        Result := WebP.Decoded and WebP.Animated;
      finally
        WebP.Free;
      end;
    except
      Result := False;
    end;
  finally
    Stream.Free;
  end;
end;

{ The image at AShown in ADest, when it has come; else it is asked for,
  and AUrl, what the page calls it, drawn again as it does. An SVG, a
  still WebP, and a format whose size is not known before it is decoded,
  is handed over as a PNG. }
function TGittanMarkdownPreview.ReadWebImage(const AUrl, AShown: string;
  ADest: TStream): boolean;
var
  Data: RawByteString;
  Bmp: TBGRABitmap;
  i, W, H: integer;
begin
  Result := False;
  { Forgotten (Clear), the page is still there and may be drawn again. }
  if (FFileName = '') or not MayFetchImage(AShown) then
    Exit;
  if FWebUses.IndexOf(AShown + #9 + AUrl) < 0 then
    FWebUses.Add(AShown + #9 + AUrl);
  i := FWebUrls.IndexOf(AShown);
  if i < 0 then
  begin
    if (FWebFailed.IndexOf(AShown) >= 0) or (FWebQueue.IndexOf(AShown) >= 0) or
      (FWebUrls.Count + FWebFailed.Count + FWebQueue.Count + FWebJobs.Count >= MaxWebImages) then
      Exit;
    for i := 0 to FWebJobs.Count - 1 do
      if TGittanWebImageJob(FWebJobs[i]).Url = AShown then
        Exit;
    FWebQueue.Add(AShown);
    StartWebJobs;
    Exit;
  end;
  Data := FWebData[i];
  if PictureSize(Data, W, H) then
    Result := not ImageTooLarge(W, H)
  else if GifPixels(Data) > 0 then
    Result := not ImageTooLarge(GifPixels(Data), 1)
  else if MovingWebP(Data) then
    Result := True
  else if Pos('<svg', Copy(Data, 1, 4096)) > 0 then
    Exit(RenderSvg(Data, 1, ADest))
  else
  begin
    Bmp := DecodeImage(Data);
    if Bmp <> nil then
    try
      Bmp.SaveToStreamAsPng(ADest);
      Exit(True);
    finally
      Bmp.Free;
    end;
  end;
  if Result then
    ADest.WriteBuffer(Data[1], Length(Data));
end;

{ ReadWebImage's, unless the page's images are too many pixels with it:
  the bytes are few, but LazInk keeps each one decoded, and a GIF or a
  WebP once for each <img> that shows it. }
function TGittanMarkdownPreview.WebResource(const AUrl, AShown: string;
  ADest: TStream): boolean;
var
  Data: RawByteString;
  Pixels: int64;
  Images: TInkNodeArray;
  i, k, W, H: integer;

  procedure Forget(AList: TStringList);
  var
    n: integer;
  begin
    n := AList.IndexOf(AUrl);
    if n >= 0 then
      AList.Delete(n);
  end;

begin
  Result := ReadWebImage(AUrl, AShown, ADest);
  if not Result then
    Exit;
  PixelsOfPage;
  SetLength(Data, ADest.Size);
  ADest.Position := 0;
  if Data <> '' then
    ADest.ReadBuffer(Data[1], Length(Data));
  if PictureSize(Data, W, H) then
    Pixels := int64(W) * H
  else if InkIsWebP(Copy(Data, 1, 12)) then
    { Its picture, and the canvas its frames are put on. }
    with WebPHeaderSize(Data) do
      Pixels := 2 * int64(X) * Y
  else
    { The screen its frames are put on, and the picture made of it. }
    Pixels := 2 * GifPixels(Data);
  { One that moves keeps the file as well, to read the next frame from. }
  if (Copy(Data, 1, 3) = 'GIF') or (Copy(Data, 1, 4) = 'RIFF') then
    Inc(Pixels, Length(Data) div 4);
  Forget(FWebPixels);
  Forget(FWebMoving);
  if (Copy(Data, 1, 3) = 'GIF') or (Copy(Data, 1, 4) = 'RIFF') then
    FWebMoving.AddObject(AUrl, TObject(PtrInt(Pixels)))
  else
    FWebPixels.AddObject(AUrl, TObject(PtrInt(Pixels)));
  Pixels := 0;
  for i := 0 to FWebPixels.Count - 1 do
    Inc(Pixels, PtrInt(FWebPixels.Objects[i]));
  if (FWebMoving.Count > 0) and (Document <> nil) then
  begin
    Images := Document.GetElementsByTagName('img');
    for i := 0 to High(Images) do
    begin
      k := FWebMoving.IndexOf(ResolveURL(Images[i].GetAttribute('src')));
      if k >= 0 then
        Inc(Pixels, PtrInt(FWebMoving.Objects[k]));
    end;
  end;
  if Pixels <= MaxWebPixels then
    Exit;
  Forget(FWebPixels);
  Forget(FWebMoving);
  ADest.Size := 0;
  Result := False;
end;

{ The address the page gave AImage, which SplitPictures may have
  replaced. }
function TGittanMarkdownPreview.OwnSource(AImage: TInkNode): string;
begin
  Result := AImage.GetAttribute(OwnSourceAttr);
  if not FSplit or (Result = '') then
    Result := AImage.GetAttribute('src');
  Result := ResolveURL(Result);
end;

{ The address of the <source> of AImage's <picture> made for the dark
  color scheme or the light; '' without one. LazInk draws the <img>
  alone. }
function TGittanMarkdownPreview.PictureSource(AImage: TInkNode; ADark: boolean): string;
const
  Schemes: array[boolean] of string = ('light', 'dark');
var
  Node: TInkNode;
  Media: string;
  p: integer;
begin
  Result := '';
  if (AImage.Parent = nil) or not AImage.Parent.IsElement('picture') then
    Exit;
  Node := AImage.Parent.FirstElementChild;
  while Node <> nil do
  begin
    Media := LowerCase(StringReplace(Node.GetAttribute('media'), ' ', '', [rfReplaceAll]));
    if Node.IsElement('source') and
      (Media = '(prefers-color-scheme:' + Schemes[ADark] + ')') then
    begin
      { The first of "a.png 1x, a@2x.png 2x". }
      Result := Trim(Node.GetAttribute('srcset'));
      p := 1;
      while (p <= Length(Result)) and (Result[p] > ' ') do
        Inc(p);
      SetLength(Result, p - 1);
      while (Result <> '') and (Result[Length(Result)] = ',') do
        SetLength(Result, Length(Result) - 1);
      if Result <> '' then
        Exit(ResolveURL(Result));
    end;
    Node := Node.NextElementSibling;
  end;
end;

{ What to draw for AUrl, an image's: the source of its <picture>, else
  its own address, which AOwn is; both '' for an address on the web that
  is no image's. }
function TGittanMarkdownPreview.ShownSource(const AUrl: string; out AOwn: string): string;
var
  Images: TInkNodeArray;
  i: integer;
begin
  if Document <> nil then
  begin
    Images := Document.GetElementsByTagName('img');
    for i := 0 to High(Images) do
      if ResolveURL(Images[i].GetAttribute('src')) = AUrl then
      begin
        AOwn := OwnSource(Images[i]);
        Result := PictureSource(Images[i], FDark);
        if Result = '' then
          Result := AOwn;
        Exit;
      end;
  end;
  { No image, as a style sheet: never fetched. }
  if IsWebUrl(AUrl) then
    Result := ''
  else
    Result := AUrl;
  AOwn := Result;
end;

{ The page takes the size as it loads, so a page shown is loaded again
  at the new size, where it was scrolled to. }
procedure TGittanMarkdownPreview.SetFontSize(ASize: integer);
var
  Y: integer;
begin
  if Font.Size = ASize then
    Exit;
  Font.Size := ASize;
  if FFileName = '' then
    Exit;
  Y := ScrollY;
  Load;
  ScrollTo(Y);
end;

{ A heading of this page scrolls there; another local file goes to the
  form, anything else to the browser. }
procedure TGittanMarkdownPreview.PageLinkActivate(Sender: TObject;
  const Link: TInkLinkInfo; var Handled: boolean);
var
  Url, Anchor, Path: string;
  p: integer;
begin
  Handled := True;
  Url := Link.URL;
  Anchor := '';
  p := Pos('#', Url);
  if p > 0 then
  begin
    Anchor := Copy(Url, p + 1, MaxInt);
    Url := Copy(Url, 1, p - 1);
  end;
  if (Url = '') or (Url = Location) then
  begin
    if Anchor <> '' then
      JumpToAnchor(Anchor);
    Exit;
  end;
  if URIToFilename(Url, Path) then
  begin
    { No file on another host either. }
    if (Copy(Path, 1, 2) = PathDelim + PathDelim) and not MayRead(Path) then
      Exit;
    if Assigned(FOnOpenFile) and FileExists(Path) then
      FOnOpenFile(Self, Path);
    Exit;
  end;
  { A README may link any scheme; only the web and mail leave Gittan. }
  if IsWebUrl(Link.URL) then
    OpenURL(Link.URL);
end;

end.
