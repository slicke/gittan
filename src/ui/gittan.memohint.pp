{ A placeholder for a TMemo on macOS, and what the commit message field
  shows of the message's form there: its first line, the subject, in
  bold with a little room under it, what is past the subject's limit in
  a warning color, and the subject's length in the box's lower right
  corner (StyleMemoSubject, SetMemoCorner).

  The LCL's Cocoa widgetset shows TextHint for a single-line edit, an
  NSTextField, but not for a memo: its handle is an NSScrollView around
  an NSTextView, which has no public placeholder. (Its private
  placeholderAttributedString takes the text but draws nothing on recent
  macOS.) So the hint is a label of its own: a borderless NSTextField
  that does not take the mouse or the focus, in the placeholder color
  and the view's font, laid in the text view where the first line
  starts, and hidden while the memo holds text.

  The unit uses CocoaAll alone; umain keeps it behind LCLCocoa, so the
  other widgetsets never see it. }
unit gittan.memohint;

{$mode objfpc}{$H+}
{$modeswitch objectivec1}

interface

{** Shows AText dimmed in the empty text view inside AScrollView, the
  handle of a TMemo on Cocoa, in the view's font; empty takes it away. }
procedure SetMemoPlaceholder(AScrollView: PtrUInt; const AText: string);
{** Shows or hides the placeholder SetMemoPlaceholder put in, as the
  memo is empty or not. }
procedure ShowMemoPlaceholder(AScrollView: PtrUInt; AShow: boolean);
{** The height the memo needs to show all of its text at the width it
  has, its border with it, in points; 0 when it cannot be told. }
function MemoFullHeight(AScrollView: PtrUInt): integer;
{** Draws the text's first line in bold, with a gap under it while more
  lines follow, and its characters past AHard in the color given, the
  rest in the view's font and color. Only how the text is drawn: the
  text, the selection and the undo history are left alone. Called after
  every change of the text, its font or its color. }
procedure StyleMemoSubject(AScrollView: PtrUInt; AHard: integer;
  AOverRed, AOverGreen, AOverBlue: byte);
{** Shows AText small in the lower right corner of the memo, in the
  color given, on a strip the text keeps clear of, with AHint as its
  tooltip; empty takes both away. }
procedure SetMemoCorner(AScrollView: PtrUInt; const AText: string;
  ARed, AGreen, ABlue: byte; const AHint: string = '');
{** Puts SetMemoCorner's label back in the corner after the memo was
  sized. }
procedure PlaceMemoCorner(AScrollView: PtrUInt);

implementation

uses
  Math, CocoaAll;

type
  { placeholderTextColor (10.10, older than any macOS the LCL's Cocoa
    widgetset runs on) is not in FPC's headers. }
  NSColorPlaceholder = objccategory external (NSColor)
    class function placeholderTextColor: NSColor; message 'placeholderTextColor';
  end;

const
  { The label's tag, so it is found again among the view's subviews. }
  HintTag = $67686E74;
  { The corner label's, among the scroll view's subviews. }
  CornerTag = $67636E72;
  { Under the subject, in points. }
  SubjectGap = 5;

function TextViewOf(AScrollView: PtrUInt): NSTextView;
var
  Scroll: NSScrollView;
begin
  Result := nil;
  if AScrollView = 0 then
    Exit;
  Scroll := NSScrollView(AScrollView);
  if Scroll.isKindOfClass(NSScrollView) and (Scroll.documentView <> nil) and
    Scroll.documentView.isKindOfClass(NSTextView) then
    Result := NSTextView(Scroll.documentView);
end;

function LabelOf(AView: NSTextView): NSTextField;
var
  V: NSView;
begin
  Result := nil;
  V := AView.viewWithTag(HintTag);
  if (V <> nil) and V.isKindOfClass(NSTextField) then
    Result := NSTextField(V);
end;

{ The label ignores the mouse, so a click on it reaches the text view. }
type
  TGittanHintLabel = objcclass(NSTextField)
    function hitTest(aPoint: NSPoint): NSView; override;
    function tag: NSInteger; override;
  end;

function TGittanHintLabel.hitTest(aPoint: NSPoint): NSView;
begin
  Result := nil;
end;

function TGittanHintLabel.tag: NSInteger;
begin
  Result := HintTag;
end;

type
  TGittanCornerLabel = objcclass(NSTextField)
    function hitTest(aPoint: NSPoint): NSView; override;
    function tag: NSInteger; override;
    procedure drawRect(dirtyRect: NSRect); override;
  end;

{ Clicks go through to the text, but for one on a label with a tooltip,
  which AppKit shows only over the view it hits. }
function TGittanCornerLabel.hitTest(aPoint: NSPoint): NSView;
begin
  if toolTip <> nil then
    Result := inherited hitTest(aPoint)
  else
    Result := nil;
end;

function TGittanCornerLabel.tag: NSInteger;
begin
  Result := CornerTag;
end;

{ On the text's own background, read as it draws so it follows the
  theme: the inset keeps the last line clear of the label, but a line
  scrolled to the middle passes under it. }
procedure TGittanCornerLabel.drawRect(dirtyRect: NSRect);
var
  V: NSView;
begin
  V := superview;
  if (V <> nil) and V.isKindOfClass(NSScrollView) and
    (NSScrollView(V).documentView <> nil) and
    NSScrollView(V).documentView.isKindOfClass(NSTextView) then
  begin
    NSTextView(NSScrollView(V).documentView).backgroundColor.setFill;
    NSRectFill(dirtyRect);
  end;
  inherited drawRect(dirtyRect);
end;

procedure SetMemoPlaceholder(AScrollView: PtrUInt; const AText: string);
var
  View: NSTextView;
  Lbl: NSTextField;
  X, Y: Double;
  S: NSString;
begin
  View := TextViewOf(AScrollView);
  if View = nil then
    Exit;
  Lbl := LabelOf(View);
  if AText = '' then
  begin
    if Lbl <> nil then
      Lbl.removeFromSuperview;
    Exit;
  end;
  if Lbl = nil then
  begin
    Lbl := TGittanHintLabel.alloc.initWithFrame(NSMakeRect(0, 0, 10, 10));
    Lbl.setEditable(False);
    Lbl.setSelectable(False);
    Lbl.setBordered(False);
    Lbl.setBezeled(False);
    Lbl.setDrawsBackground(False);
    View.addSubview(Lbl);
    Lbl.release;
  end;
  S := NSString.alloc.initWithUTF8String(PAnsiChar(AText));
  Lbl.setStringValue(S);
  S.release;
  if View.font <> nil then
    Lbl.setFont(View.font);
  Lbl.setTextColor(NSColor.placeholderTextColor);
  Lbl.sizeToFit;
  { Where the text view lays its first line: past the container's inset
    and the line fragment's padding (the view is flipped, so from the
    top). The cell draws its text two points in from its own edge. }
  X := View.textContainerInset.width - 2;
  if View.textContainer <> nil then
    X := X + View.textContainer.lineFragmentPadding;
  Y := View.textContainerInset.height;
  Lbl.setFrameOrigin(NSMakePoint(X, Y));
  Lbl.setHidden(View.string_.length > 0);
end;

{ The text as the layout manager has laid it in the container, the line
  after a last line break with it, with the container's inset over and
  under it and what the scroll view keeps for its border. }
function MemoFullHeight(AScrollView: PtrUInt): integer;
var
  View: NSTextView;
  Scroll: NSScrollView;
  Used: NSRect;
begin
  Result := 0;
  View := TextViewOf(AScrollView);
  if (View = nil) or (View.layoutManager = nil) or (View.textContainer = nil) then
    Exit;
  Scroll := NSScrollView(AScrollView);
  View.layoutManager.ensureLayoutForTextContainer(View.textContainer);
  Used := View.layoutManager.usedRectForTextContainer(View.textContainer);
  Result := Ceil(Used.size.height + 2 * View.textContainerInset.height +
    Scroll.frame.size.height - Scroll.contentSize.height +
    Scroll.contentInsets.bottom);
end;

function ColorOf(ARed, AGreen, ABlue: byte): NSColor;
begin
  Result := NSColor.colorWithCalibratedRed_green_blue_alpha(ARed / 255, AGreen / 255,
    ABlue / 255, 1);
end;

var
  { The memo's own color as it was last read off a first character
    that was not colored here, and the name of the attribute that marks
    what was. }
  PlainInk: NSColor = nil;
  OverMark: NSString = nil;

{ The attributes go into the text storage, since a temporary attribute
  of the layout manager takes no font. A plain text view gives the font
  and color of its first character as its own, so the font is read with
  the bold taken off again. The color is read only off a first
  character this did not color: what is past the limit is marked
  (OverMark), and once the characters before it are deleted the first
  one left has the warning color, which would be taken for the memo's
  and put on the whole message. The color read last is used then. }
procedure StyleMemoSubject(AScrollView: PtrUInt; AHard: integer;
  AOverRed, AOverGreen, AOverBlue: byte);
var
  View: NSTextView;
  Store: NSTextStorage;
  Base, Bold: NSFont;
  Ink: NSColor;
  Para: NSMutableParagraphStyle;
  Len, LineStart, LineEnd, TextEnd, SubjectEnd, HardAt: NSUInteger;
  Left: integer;
  Code: unichar;
begin
  View := TextViewOf(AScrollView);
  if (View = nil) or (View.textStorage = nil) or (View.font = nil) then
    Exit;
  { Not under a composition of an input method, which has attributes
    of its own; the change that ends it comes here again. }
  if View.hasMarkedText then
    Exit;
  Store := View.textStorage;
  Len := Store.length;
  if Len = 0 then
    Exit;
  Base := NSFontManager.sharedFontManager.convertFont_toNotHaveTrait(View.font,
    NSBoldFontMask);
  Bold := NSFontManager.sharedFontManager.convertFont_toHaveTrait(Base, NSBoldFontMask);
  if OverMark = nil then
    OverMark := NSString.alloc.initWithUTF8String('GittanOverLimit');
  if Store.attribute_atIndex_effectiveRange(OverMark, 0, nil) = nil then
  begin
    Ink := View.textColor;
    if Ink <> nil then
    begin
      Ink.retain;
      if PlainInk <> nil then
        PlainInk.release;
      PlainInk := Ink;
    end;
  end
  else
    Ink := PlainInk;
  if Ink = nil then
    Ink := NSColor.textColor;
  LineStart := 0;
  LineEnd := 0;
  TextEnd := 0;
  Store.string_.getLineStart_end_contentsEnd_forRange(@LineStart, @LineEnd, @TextEnd,
    NSMakeRange(0, 0));
  Store.beginEditing;
  Store.addAttribute_value_range(NSFontAttributeName, Base, NSMakeRange(0, Len));
  Store.addAttribute_value_range(NSForegroundColorAttributeName, Ink,
    NSMakeRange(0, Len));
  Store.removeAttribute_range(NSParagraphStyleAttributeName, NSMakeRange(0, Len));
  Store.removeAttribute_range(OverMark, NSMakeRange(0, Len));
  if TextEnd > 0 then
    Store.addAttribute_value_range(NSFontAttributeName, Bold, NSMakeRange(0, TextEnd));
  { AHard counts characters as the counter does, the range UTF-16
    units: an emoji is one of the first and two of the second. The
    counter leaves out the blanks at the subject's end (TrimRight), and
    so does the warning color, or a space typed after 72 characters
    would be marked over a count of 72/72. }
  SubjectEnd := TextEnd;
  while (SubjectEnd > 0) and (Store.string_.characterAtIndex(SubjectEnd - 1) <= 32) do
    Dec(SubjectEnd);
  HardAt := 0;
  Left := AHard;
  while (Left > 0) and (HardAt < SubjectEnd) do
  begin
    Code := Store.string_.characterAtIndex(HardAt);
    if (Code >= $D800) and (Code <= $DBFF) and (HardAt + 1 < TextEnd) then
      Inc(HardAt, 2)
    else
      Inc(HardAt);
    Dec(Left);
  end;
  if (AHard >= 0) and (Left <= 0) and (SubjectEnd > HardAt) then
  begin
    Store.addAttribute_value_range(NSForegroundColorAttributeName,
      ColorOf(AOverRed, AOverGreen, AOverBlue),
      NSMakeRange(HardAt, SubjectEnd - HardAt));
    Store.addAttribute_value_range(OverMark, OverMark,
      NSMakeRange(HardAt, SubjectEnd - HardAt));
  end;
  { The gap only under a subject with something after it, so a message
    of one line is no taller than it was. }
  if LineEnd < Len then
  begin
    Para := NSMutableParagraphStyle.alloc.init;
    Para.setParagraphSpacing(SubjectGap);
    Store.addAttribute_value_range(NSParagraphStyleAttributeName, Para,
      NSMakeRange(0, LineEnd));
    Para.release;
  end;
  Store.endEditing;
end;

{ A label over the scroll view, not in the text, so it stays in the
  corner as the text scrolls; the scroll view's bottom inset keeps the
  last line over it, and the label hides what scrolls under it. }
procedure SetMemoCorner(AScrollView: PtrUInt; const AText: string;
  ARed, AGreen, ABlue: byte; const AHint: string);
var
  View: NSTextView;
  Scroll: NSScrollView;
  V: NSView;
  Lbl: NSTextField;
  S: NSString;
  Inset: NSEdgeInsets;
  Size: NSSize;
begin
  View := TextViewOf(AScrollView);
  if View = nil then
    Exit;
  Scroll := NSScrollView(AScrollView);
  Lbl := nil;
  V := Scroll.viewWithTag(CornerTag);
  if (V <> nil) and V.isKindOfClass(NSTextField) then
    Lbl := NSTextField(V);
  Inset := Scroll.contentInsets;
  if AText = '' then
  begin
    if Lbl <> nil then
    begin
      Lbl.removeFromSuperview;
      Inset.bottom := 0;
      Scroll.setContentInsets(Inset);
    end;
    Exit;
  end;
  if Lbl = nil then
  begin
    Lbl := TGittanCornerLabel.alloc.initWithFrame(NSMakeRect(0, 0, 10, 10));
    Lbl.setEditable(False);
    Lbl.setSelectable(False);
    Lbl.setBordered(False);
    Lbl.setBezeled(False);
    Lbl.setDrawsBackground(False);
    Lbl.setFont(NSFont.systemFontOfSize(NSFont.smallSystemFontSize));
    Scroll.addSubview(Lbl);
    Lbl.release;
    Scroll.setAutomaticallyAdjustsContentInsets(False);
  end;
  S := NSString.alloc.initWithUTF8String(PAnsiChar(AText));
  Lbl.setStringValue(S);
  S.release;
  if AHint = '' then
    Lbl.setToolTip(nil)
  else
  begin
    S := NSString.alloc.initWithUTF8String(PAnsiChar(AHint));
    Lbl.setToolTip(S);
    S.release;
  end;
  Lbl.setTextColor(ColorOf(ARed, AGreen, ABlue));
  Lbl.sizeToFit;
  Size := Lbl.frame.size;
  PlaceMemoCorner(AScrollView);
  if Inset.bottom <> Size.height then
  begin
    Inset.bottom := Size.height;
    Scroll.setContentInsets(Inset);
  end;
end;

{ At the right and bottom edges. The memo calls this as it is sized:
  the LCL's scroll view does not move a subview by its autoresizing
  mask. }
procedure PlaceMemoCorner(AScrollView: PtrUInt);
var
  Scroll: NSScrollView;
  V: NSView;
  Size: NSSize;
  Y: Double;
begin
  if TextViewOf(AScrollView) = nil then
    Exit;
  Scroll := NSScrollView(AScrollView);
  V := Scroll.viewWithTag(CornerTag);
  if V = nil then
    Exit;
  Size := V.frame.size;
  if Scroll.isFlipped then
    Y := Scroll.bounds.size.height - Size.height - 2
  else
    Y := 2;
  V.setFrameOrigin(NSMakePoint(Scroll.bounds.size.width - Size.width - 4, Y));
end;

procedure ShowMemoPlaceholder(AScrollView: PtrUInt; AShow: boolean);
var
  View: NSTextView;
  Lbl: NSTextField;
begin
  View := TextViewOf(AScrollView);
  if View = nil then
    Exit;
  Lbl := LabelOf(View);
  if Lbl <> nil then
    Lbl.setHidden(not AShow);
end;

end.
