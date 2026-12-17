# Panel navigation

The compact notch expands into the sections declared, in order, by
`NotchSection` in `Sources/NotchRouterApp/NotchViewModel.swift`. Users can
navigate by mouse, keyboard, hover shortcuts, or the menu-bar extra.

## Sub-features

- `navigation.expand-collapse`: click expands; Collapse notch or Escape collapses.
- `navigation.sections`: section buttons and number keys select the same section.
- `navigation.menu`: menu entries open the requested section.
- `navigation.quit`: quit controls terminate the selected app.

## How to get to it (user POV)

- Hover or click the notch, then a section button.
- Expanded keyboard controls are the number keys in section order, Left/Right
  Arrow, Tab/Shift-Tab, and Escape.
- The menu-bar extra has a Show… entry per section, plus Settings… and Quit
  NotchRouter. Read the exact names from its tree; they need not match the
  section titles.
- Quit also appears on the hover power button, expanded power button,
  right-click context menu, and Command-Q while expanded.

## Driving it with native cua_repl

Preconditions: doctor passed; exact verification bundle bound to `notch`.

- Expand: click the `NotchRouter` container from fresh state. Require
  `NOTCH ROUTER`, a button for every section, and `Private event API ready`.
- Section buttons: click each named button and capture the selected state and
  section-specific controls. Use the corresponding feature recipe for results.
- Section keys: `await notch.pressKey("2")` then `await notch.getAXState()`
  must select the second section. Repeat separately for every other number,
  matching each to its section's position.
- Arrow navigation: `await notch.pressKey("Right")` or
  `await notch.pressKey("Left")`, then inspect the selected section.
- Focus traversal: `await notch.pressKey("Tab")` and
  `await notch.pressKey("shift+Tab")`; require the focused element to move.
  Buttons join the Tab order only when the system Keyboard Navigation setting
  (`AppleKeyboardUIMode`) is on; with it off, expect Tab to reach text fields
  such as Search activities.
- Collapse: click `Collapse notch`; separately test
  `await notch.pressKey("Escape")`. Each should remove expanded controls.
- Menu entries: select the verification app's menu extra from its own tree,
  then click the exact Show… name. Require the corresponding selected section.
- Quit: after saving evidence, click the bound app's `Quit NotchRouter`.
  For the keyboard entry, use `await notch.pressKey("super+q")` on the expanded
  app. `ps -p` for the recorded PID must show it exited; run cleanup afterward.

## Gotchas

- A physical notch and an external display have different geometry. Capture
  the display used; neither proves the other.
- If menu-extra or hover controls are absent from the accessibility tree,
  capture a fresh screenshot and use only the bound app's observed controls.
  A hidden entry point is unverified, not equivalent to a passing section key.
- Avoid desktop-wide coordinates when the installed app overlaps the test app.
- Once Quit succeeds, do not call `cua.getApp` again; it could relaunch without
  the isolated environment.
