# Diamond Replay

A small, standalone Windows mouse recorder built with AutoHotkey v2. The portable executable is **`dist\DiamondReplay.exe`**; it does not require AutoHotkey to be installed.

## Use it

1. Open `DiamondReplay.exe`. The red diamond means playback is stopped.
2. **Press Ctrl + A once** to start recording, then release the keys. Move the mouse and perform **four clicks: right, left, right, left**. **Recording stops and saves automatically when the fourth click is released.** The amber diamond counts from `0 / 4` through `3 / 4` while recording. **Press Ctrl + A again to cancel a mistaken take; press it once more to start fresh at `0 / 4`.** Cancelling keeps your previous saved recording. A completed recording replaces it.
3. Press **Ctrl + S**, then release the shortcut. Playback starts immediately, and repeats until stopped. The diamond is green with animated sparkles both during playback and between repetitions.
4. Stop with **F7** or the **Stop** control. During active playback only, moving your physical mouse continuously for **half a second (500 ms)** also stops the loop by default. You can adjust this to 0.5–10 seconds in settings. Mouse movement during the cooldown never stops it or counts toward the next playback's movement gesture. Small gaps up to 200 ms are allowed in the active-playback gesture.
5. Click the **gear at the top-right** to expand the overlay into settings. The dark panel unfolds from the diamond with a short stretch animation. Change the shortcuts, interval, opacity and movement-stop threshold, then **Save**. **Cancel**, **Escape**, or the close icon discards edits and contracts the panel. Drag the title or diamond in the compact view to reposition it. Right-click the compact panel for additional commands.

The 200 × 200 pixel panel starts at 50% opacity. Its Start/Stop controls work while it is idle or waiting. During recording and active playback, the panel lets clicks pass through so it cannot intercept a recorded target. During active playback, physical mouse input is suppressed while movement is still monitored; use F7 or the half-second movement gesture to regain control. During the cooldown, the mouse is free to use for any length of time. Use Stop or F7 to cancel the repeat loop.

Opening settings stops playback. Settings use the same floating window, expand within the current monitor's work area, and stay at least 94% opaque for readability. Closing restores the compact panel's original position and configured opacity. Shortcut fields accept the currently assigned keys while settings are open; global shortcuts resume when it closes. Start is unavailable until a recording exists. The app always opens stopped, even when it has a saved recording.

## Playback behavior

- **Interval:** 1–59 whole minutes, default 2. Each playback finishes before its wait begins. Each wait is freshly randomized by ±10%: a two-minute setting means 108–132 seconds of waiting, plus the time taken by the recording. Runs never overlap.
- **Click timing:** each successive button press gets a fresh 100–120 ms minimum gap from the preceding press. Longer recorded gaps and button holds remain intact. Necessary delays shift later events; playback never catches up by speeding up.
- **Click positions:** each left/right press selects X and Y offsets independently from −1, 0 and +1 pixel. This is a 3 × 3 square, not ±3 pixels. A normal click uses the same position for its release. Drag press/release positions are randomized separately.
- **Paths:** recorded bends vary by up to 20%, with the added sideways deviation capped at 2 pixels. Nearly straight paths also receive a small random bend. The added bend fades out during the final 20 pixels of travel into a click, avoiding exaggerated approach corrections. Recorded movement and the 3 × 3 click-position variation are retained. Every playback gets fresh variation; paths stay within desktop bounds.
- **Initial positioning:** before each playback, the cursor makes a quick, smooth glide from its current position to the recording's starting point. The glide takes approximately 60–350 ms depending on distance, with gentle acceleration and deceleration and no overshoot. This positioning speed is independent of the recorded speed. If the cursor is already at the start, there is no positioning delay.
- **Recorded speed:** elapsed time carries across movement samples, so dense recordings do not gain an extra timer wait at every sample. Each changed movement span still takes at least its recorded duration, and longer paths take additional time to respect the original speed. Actual button holds and minimum click gaps are preserved; large timer stalls slow playback rather than cause catch-up jumps. Pixel rounding and Windows timer scheduling limit subpixel/submillisecond precision.
- **Four-click recording:** perform right → left → right → left; playback preserves the buttons and order you actually record. Releasing Ctrl or A or switching focus does not end recording. Pressing the record shortcut again cancels the partial take without replacing the previous saved recording; the next press starts a new take. Holding the shortcut does not repeatedly toggle recording. The capture freezes at the fourth release; a fifth click and subsequent movement are excluded. F7 can still stop and save a recording early.
- **Mouse software compatibility:** recording accepts Windows mouse events from mouse utilities and virtual devices, including externally synthesized clicks. Only Diamond Replay's own tagged playback events are excluded. The movement-stop gesture still counts physical movement only.
- **Dragging:** left and right button holds are recorded and maintained through movement. A complete press-drag-release counts as one click. The fourth drag is recorded through its release before capture stops. Stop releases held playback buttons.
- **Shortcut handling:** the recording shortcut is consumed, including repeated key presses, and its modifiers are logically released so Ctrl does not turn the initial clicks into Ctrl-clicks. Recording is latched on by the shortcut press; it does not depend on holding any keys. Playback waits for held shortcut keys/buttons to be released.

Coordinates are absolute screen positions. Keep the target window and its contents in the same position. Moving a window, changing its layout or resizing it requires a new recording. Re-record after changing display layout or scaling. This app records mouse movement and left/right buttons, not typing, wheel scrolling or side buttons.

Recordings and settings are stored only in the `data` folder next to the executable. There is one saved recording, no network communication, and no integration with any particular application. Recordings are limited to 150,000 samples or one hour to bound memory use.

Native Windows input has been tested in an isolated test window. Compatibility with a particular third-party application still needs a short trial there. **If your target runs as administrator, run Diamond Replay as administrator too.** A permission mismatch can prevent input recording or playback in that window, including its title bar. **Right-click the compact panel → Restart as administrator** (also available from the tray menu), then approve the Windows UAC prompt. This preserves the same recording/settings folder and restarts stopped. You can also right-click the executable and choose **Run as administrator**. Cancelling UAC leaves the existing instance stopped and available.

## Source and build

- `DiamondReplay.ahk` — app state, shortcuts, settings and scheduling.
- `lib/Core.ahk` — recording, randomized paths, playback, persistence and movement gesture.
- `lib/Input.ahk` — Windows input, physical mouse monitoring and focus-independent keyboard state.
- `lib/Overlay.ahk` — floating panel and animated diamond.
- `lib/Settings.ahk` — dark settings controls, validation and animated expansion/collapse.

To run from source, open `DiamondReplay.ahk` with **AutoHotkey v2**.

To test and rebuild with AutoHotkey v2 and Ahk2Exe installed:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
```

The build runs the core and UI tests, generates the icon, compiles the executable, and checks that the packaged script loads. It never starts playback. To additionally exercise native mouse input inside a temporary test window:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 -NativeInputTest
```

That optional test moves the pointer and tests clicks/drags only in its own window, then restores the previous pointer position. F7 or sustained physical movement cancels the test.

The tests cover randomized geometry and position bounds, local speed limits, actual minimum click spacing, retained holds, mid-drag stop, injected-input filtering, high-rate recording, wait ranges, saved recordings, overlay rendering and settings. Recording tests check right-left-right-left playback order, complete drags, shortcut release, focus changes, quick taps, exact cutoff after four clicks and exclusion of a fifth click. Automated testing does not replace checking the shortcut and movement-stop gesture on your own mouse/keyboard.
