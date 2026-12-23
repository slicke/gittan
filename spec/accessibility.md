# Accessibility

What a screen reader (VoiceOver on macOS) is told about the controls Gittan draws itself.

## The interface

- A control that Gittan draws on a `TCustomControl` is a blank view to a screen reader: no role, no name, nothing to press. The LCL has `AccessibleRole` and `AccessibleName` on `TControl`, but its Cocoa widgetset does nothing with them (`RegisterLazAccessibleObject` in `cocoawsfactory.pas` registers nothing). So `gittan.access` (`src/ui`) has an interface of its own.
- A control implements `IGittanAccessible`:
  - `AccessCount` is how many items it has.
  - `AccessItem(i)` gives an item as a `TGittanAccessItem`: its role (button, check box, radio button, text), its name, its help, whether it is enabled, and whether it is checked, and for a text its value, which is read after the name.
  - `AccessPress(i)` does what a click on the item does.
- The control calls `AccessAttach(Self)` in `CreateWnd`, after `inherited`. It calls `AccessChanged(Self)` when its name changes, and the screen reader then reads it again.
- For now one item is supported, and that item is the control itself. Several items, each with its own rectangle, are the next step: the status bar's pills, the side navigator's rows, the panel tabs and the section headers. The record and the calls already take an index for that. After them come the lists (the file tree, the commit graph) and the change view, which need roles the interface does not have yet; the terminal is told as one text for now, without a cursor or ranges of its own.
- The other widgetsets do nothing with these calls yet.

## Cocoa

- For a `TCustomControl`, the widgetset makes three views:
  - a `TCocoaManualScrollHost`, which is the handle,
  - a `TCocoaManualScrollView` inside it,
  - a `TCocoaCustomControlWithBaseInputClient` inside that, which draws the control.
- `AccessAttach` changes the class of the view that draws to `TGittanAccessView`.
  - It is a subclass with no fields of its own, so changing the class of the live object is safe.
  - Only a view of exactly that class is changed. A `TCocoaFullControlEdit`, for example, is left alone.
- `TGittanAccessView` answers AppKit's accessibility calls from the control: role, label, help, value, enabled and press. It also answers the hit test and the focused element with itself.
  - The LCL's view is an `NSControl`, and an `NSControl` passes those last two calls to its cell. It has no cell, so a hit test over the control failed with "not implemented".
  - A view whose control has no single item answers as the LCL's view did.
- A press is queued (`Application.QueueAsyncCall`) and is not run inside AppKit's call.
  - Compose opens a modal dialog, and its loop would keep the screen reader's call waiting until the call timed out.
  - Pressing an item that is not enabled does nothing and returns false.
  - Each press is kept and run in turn (`TPresser`, a list of pending presses, one queued call each), so a press on Commit and one on Compose before either ran both run; a control freed meanwhile is skipped.
  - A press on a control behind an open modal form (one whose form is not the topmost modal form, `BehindModal`) is refused, when it comes and again when it runs, since the modal loop runs queued calls: Commit pressed behind a dialog would otherwise start a commit. A press inside the modal form itself runs.
- Without changes, the LCL's views hid the whole window from a screen reader. Every scroll host reported no children, so navigation stopped at the window's scroll area. Only a hit test over a native control, such as the message field, found anything.
- At startup, `gittan.access` gives some LCL classes accessibility methods that they lack (`class_addMethod`, so a method a class has of its own stays):
  - `TCocoaScrollView` gets children: the unignored elements of its document view.
  - `TCocoaManualScrollHost` is not an element, so each control is not wrapped in a scroll area of its own.
  - `TCocoaManualScrollView` and `TCocoaCustomControl` get children: the unignored elements among their subviews.
- These methods are lent from donor classes. A donor class is never instantiated. The lent methods must not call `inherited`, since `inherited` would resolve to the donor's superclass.

## Controls

- `TGittanMainButton` (Commit, Compose):
  - It is told as a button.
  - Its name is the whole caption ("Commit 2 Files"), never `ShortCaption`.
  - Its help is its hint, which says what is missing while it is not `Ready`.
  - A press clicks it.
  - A button that is not `Ready` is not told as dimmed, since a click still leads somewhere.
- `TComposeWho` (the Compose dialog's author line, which opens the identity editor):
  - It is told as a button named by its caption, with its hint as help.
  - It takes Tab focus, and Space, Return or a press clicks it.
- `TGittanTermView` (the terminal):
  - It is told as a text named "Terminal", with the title the shell set as help.
  - Its value is the screen's rows as they are now, one per line, without the blank rows under the last written and without the history.
  - A press gives it the focus, as a click does.
  - It tells of no change (`AccessChanged`): the screen reader would read the whole screen again at every line a program writes.

## Testing

- The accessibility tree can be read without VoiceOver through the AX API, which VoiceOver also uses. A small Swift tool can do it from Bash with `dangerouslyDisableSandbox`:
  - `AXUIElementCreateApplication(pid)` and a walk over `AXChildren` lists the elements.
  - `AXUIElementCopyElementAtPosition` hit-tests a point on the screen.
  - `AXUIElementPerformAction(e, kAXPressAction)` presses an element.
- The terminal listed as `AXStaticText` with the label "Terminal", and its value held what was typed into it and the shell's answer.
- When this was written, Commit and Compose listed as `AXButton` with their caption and hint, the hit test over them found them, and a press on Compose opened its dialog with the call returning at once.
