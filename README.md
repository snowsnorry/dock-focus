# DockFocus

DockFocus is a native macOS menu bar app for people who use an extended desktop.
Click an application’s Dock icon on one display and DockFocus tries to give
keyboard focus to its frontmost window there. It never moves or resizes windows.

## Run locally

Requires macOS 13 or later and a Swift 6 toolchain with the macOS SDK to build.
There are no third-party dependencies. The interface supports English and Russian.

```sh
git clone https://github.com/snowsnorry/dock-focus.git
cd dock-focus
swift test
CONFIGURATION=release ./script/build_and_run.sh --verify
```

The script builds `dist/DockFocus.app`, signs it locally, launches it, and
checks the process. Use `--build` for packaging only. The Codex Run action
uses the debug configuration by default.

Keep the app at a stable path. To install it, quit DockFocus and move the
bundle to Applications before granting access or enabling launch at login.
The default signature is ad hoc. Rebuilding or moving the app may require
granting access again. Set `CODE_SIGN_IDENTITY` to an available signing
identity for a signed local build. The script does not notarize the app.

## Set up

The menu bar icon shows an arrow pointing up from the Dock. A small exclamation
mark means Accessibility access is missing, even when paused or using one display.
Open the menu to see the current operating status.

1. Open DockFocus. On first launch the settings window opens if access is missing.
   You can also choose **Settings…** from the menu bar icon.
2. Click **Open System Settings…**. Under **Privacy & Security → Accessibility**,
   enable DockFocus. If needed, use the plus button to select the built app.
   Return to DockFocus. The status should change within a few seconds.
3. Connect at least two independent displays. With one screen the mouse
   monitor stays off. Use **Pause** or **Resume** for a temporary override.
4. Optionally enable **Launch at login**. If macOS asks for approval,
   use **Login Items** in System Settings.
5. Under **Exclusions**, choose **Add Applications…**. Use the minus button
   to remove an exception. Selections are stored locally by bundle identifier
   and apply to all copies of an app with that identifier.

## Privacy

DockFocus processes mouse events and window information locally. It uses
Accessibility to identify the clicked Dock icon and focus a window. It stores
the setup flag and excluded applications' names and bundle identifiers in
macOS preferences. It makes no network requests.

To see focus outcomes and elapsed times in the macOS system log, run
`./script/build_and_run.sh --telemetry`. DockFocus does not log window titles,
URLs, or key presses.

## How it works

The app observes ordinary primary clicks without consuming them. A drag,
long press, secondary click, modifier click, or minimized-window thumbnail
does not trigger correction. Switching with Command-Tab does not trigger it either.

After the click, DockFocus checks the foreground process and focused window.
If any positive area of that window already lies on the clicked display, it
does nothing. Otherwise it uses the front-to-back order of on-screen windows
from Core Graphics. It considers the current desktop after Dock activation,
including visible full-screen windows. It does not change Spaces or restore
minimized windows itself.

DockFocus asks the target application's Accessibility hierarchy which window
is on top at the center of the candidate's intersection with the display.
It checks the owner, bounds, and minimized state. This distinguishes stacked
Chrome windows with identical sizes and positions. If no window is returned
by the hit test, only a unique geometry match is accepted. Conflicting results,
missing focus, missing permissions, or a stale click result in no correction.
A new click, a switch away from the target app, or a display configuration
change cancels pending work. The app issues at most one focus request and
does not retry failures.

The release path gives the Dock a short head start (12 ms). If another app
was foreground, an activation notification can complete the pending click.
Requests expire 300 ms after release. Actual response times vary because
Accessibility calls are asynchronous relative to user input.
A quick shortcut can reach the old window, and a request already sent to
another process cannot be recalled. Some apps may raise a window without
accepting keyboard focus. Verify focus before closing anything important.

## Verification

`FocusCore` contains the geometry, click, and activation rules.
`swift test` exercises these rules without changing system settings.
The macOS adapters and the menu bar UI live in `Sources/DockFocus`.

For an end-to-end check, use expendable Chrome windows on two displays.

1. On display A (with the Dock), stack two Chrome windows with identical
   bounds. Cover them with another application. Click a Chrome window on
   display B and check that the other application still covers Chrome on A.
2. With Chrome already active on B, click Chrome in the Dock on A, then
   press Command-L. The address bar should be selected in the top Chrome
   window on A. Reverse the order of the two stacked windows and repeat.
3. Repeat after activating the covering application on A before the Dock click.
   Check both display directions where Dock placement allows it.
4. Move part of the window on B onto A. Focus should stay in that window. Also
   check a minimized window, a visible full-screen window, and a different Space.
5. Verify the app leaves excluded applications alone. Remove an exclusion,
   pause and resume, reconnect the second display, and verify launch at login
   on a subsequent sign-in.

The signed app was checked on macOS 27.3.1 with Chrome 160.0.8195.44 on
Apple silicon. In a two-display test with identical overlapping windows,
both stacking orders and the return from a different application passed.
The three focus requests completed in 84–197 ms. Command-L was checked
320 ms after each click. Shortcuts sent earlier may still race activation.
