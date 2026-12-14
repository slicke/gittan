{ What the commit message field shows of the message's form on GTK 3, as
  gittan.memohint does on Cocoa: its first line, the subject, in bold
  with a little room under it, and what is past the subject's limit in a
  warning color.

  The LCL's TMemo is a GtkTextView there, in a scrolled window that is
  its handle's widget. Tags of the text buffer give a range of the text
  a weight, a color or room under its paragraph; they change neither
  the text nor the selection, and the buffer's "changed" signal, which
  the LCL turns into the memo's OnChange, does not fire for them.

  umain keeps the unit behind LCLGtk3, so the other widgetsets never see
  it. }
unit gittan.gtkmemo;

{$mode objfpc}{$H+}

interface

uses
  StdCtrls, Graphics;

{** Draws AMemo's first line in bold, with a gap under it while more
  lines follow, and its characters past AHard in AOver, the rest in the
  memo's font and color. Only how the text is drawn. Called after every
  change of the text. }
procedure StyleMemoSubject(AMemo: TCustomMemo; AHard: integer; AOver: TColor);

implementation

uses
  SysUtils, LazUTF8, LazGtk3, LazGObject2, LazGLib2, gtk3widgets;

const
  { The tags' names in the buffer's table, so they are found again. }
  SubjectTag = 'gittan-subject';
  GapTag = 'gittan-gap';
  OverTag = 'gittan-over';
  { Under the subject, in pixels; Cocoa's is 5 points. }
  SubjectGap = 5;
  { Pango's bold. }
  WeightBold = 700;

function TextViewOf(AMemo: TCustomMemo): PGtkTextView;
var
  W: TGtk3Widget;
  Child: PGtkWidget;
begin
  Result := nil;
  if (AMemo = nil) or not AMemo.HandleAllocated then
    Exit;
  W := TGtk3Widget(AMemo.Handle);
  if not W.IsWidgetOk or (W.Widget = nil) then
    Exit;
  Child := PGtkBin(W.Widget)^.get_child;
  if (Child <> nil) and g_type_check_instance_is_a(PGTypeInstance(Child),
    gtk_text_view_get_type) then
    Result := PGtkTextView(Child);
end;

{ The tag named AName in ABuffer's table, made the first time. }
function TagOf(ABuffer: PGtkTextBuffer; const AName: string): PGtkTextTag;
var
  Table: PGtkTextTagTable;
begin
  Table := ABuffer^.get_tag_table;
  Result := Table^.lookup(PChar(AName));
  if Result <> nil then
    Exit;
  Result := TGtkTextTag.new(PChar(AName));
  if AName = SubjectTag then
    g_object_set(PGObject(Result), 'weight', [WeightBold, nil])
  else if AName = GapTag then
    g_object_set(PGObject(Result), 'pixels-below-lines', [SubjectGap, nil]);
  Table^.add(Result);
  { The table holds it now. }
  g_object_unref(PGObject(Result));
end;

procedure StyleMemoSubject(AMemo: TCustomMemo; AHard: integer; AOver: TColor);
var
  View: PGtkTextView;
  Buffer: PGtkTextBuffer;
  Subject, Gap, Over: PGtkTextTag;
  First, Last, LineEnd, From, Till: TGtkTextIter;
  Line: PChar;
  SubjectLen, LineLen: integer;
  C: TColor;
begin
  View := TextViewOf(AMemo);
  if View = nil then
    Exit;
  Buffer := View^.get_buffer;
  if Buffer = nil then
    Exit;
  Subject := TagOf(Buffer, SubjectTag);
  Gap := TagOf(Buffer, GapTag);
  Over := TagOf(Buffer, OverTag);
  C := ColorToRGB(AOver);
  g_object_set(PGObject(Over), 'foreground', [PChar(Format('#%.2x%.2x%.2x',
    [Red(C), Green(C), Blue(C)])), nil]);
  Buffer^.get_start_iter(@First);
  Buffer^.get_end_iter(@Last);
  Buffer^.remove_tag(Subject, @First, @Last);
  Buffer^.remove_tag(Gap, @First, @Last);
  Buffer^.remove_tag(Over, @First, @Last);
  Buffer^.get_start_iter(@LineEnd);
  if not LineEnd.ends_line then
    LineEnd.forward_to_line_end;
  LineLen := LineEnd.get_offset;
  if LineLen > 0 then
    Buffer^.apply_tag(Subject, @First, @LineEnd);
  { GTK counts characters (code points), as the counter does
    (UTF8Length). The counter leaves out the blanks at the subject's end
    (TrimRight), and so does the warning color, or a space typed after
    72 characters would be marked over a count of 72/72. }
  Line := Buffer^.get_text(@First, @LineEnd, False);
  if Line <> nil then
  begin
    SubjectLen := UTF8Length(TrimRight(string(Line)));
    g_free(Line);
  end
  else
    SubjectLen := 0;
  if (AHard >= 0) and (SubjectLen > AHard) then
  begin
    Buffer^.get_iter_at_offset(@From, AHard);
    Buffer^.get_iter_at_offset(@Till, SubjectLen);
    Buffer^.apply_tag(Over, @From, @Till);
  end;
  { The gap only under a subject with something after it, so a message
    of one line is no taller than it was. The range takes the line's
    end too, so an empty first line has room under it as well. }
  if Buffer^.get_line_count > 1 then
  begin
    Buffer^.get_iter_at_offset(@Till, LineLen + 1);
    Buffer^.apply_tag(Gap, @First, @Till);
  end;
end;

end.
