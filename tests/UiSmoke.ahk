#Include ..\DiamondReplay.ahk

try {
    SetTimer(replayApplication.tickCallback, 0)
    Sleep(200)
    replayApplication.overlay.window.GetClientPos(,, &width, &height)
    if width != 200 || height != 200
        throw Error("Overlay dimensions are incorrect: " width "x" height)
    if WinGetTransparent(replayApplication.overlay.window) != 128
        throw Error("Default overlay opacity must be 50%")
    replayApplication.mode := "waiting"
    replayApplication.nextPlayback := WindowsMouse.Now()+120000
    replayApplication.overlay.Update()
    replayApplication.mode := "recording"
    replayApplication.recordStarted := WindowsMouse.Now()
    replayApplication.overlay.Update()
    replayApplication.mode := "stopped"
    replayApplication.overlay.SetPassThrough(true)
    if !(WinGetExStyle(replayApplication.overlay.window) & 0x20)
        throw Error("Playback overlay must pass clicks through")
    replayApplication.overlay.SetPassThrough(false)
    replayApplication.overlay.window.GetPos(&originalX, &originalY)
    ControlClick(replayApplication.overlay.gear.Hwnd)
    Sleep(450)
    if !replayApplication.settingsWindow
        throw Error("Settings window did not open")
    if replayApplication.settingsWindow.Hwnd != replayApplication.overlay.window.Hwnd
        throw Error("Settings must expand inside the original overlay")
    replayApplication.overlay.window.GetClientPos(,, &expandedWidth, &expandedHeight)
    if expandedWidth != 420 || expandedHeight != 600
        throw Error("Expanded settings dimensions are incorrect")
    if WinGetExStyle(replayApplication.overlay.window) & 0x08000000
        throw Error("Settings must allow keyboard focus")
    drawer := replayApplication.overlay.settingsView
    drawer.minutes.Value := 0
    drawer.Save()
    if !replayApplication.settingsWindow || replayApplication.config.minutes != 2
        throw Error("Invalid settings must stay open without changing configuration")
    drawer.Reset()
    if drawer.shake.Value != 0.5
        throw Error("Defaults must restore a half-second movement interrupt")
    drawer.shake.Value := 0.4
    drawer.Save()
    if !replayApplication.settingsWindow || replayApplication.config.shakeSeconds != 0.5
        throw Error("Movement interruption cannot be set below half a second")
    drawer.Reset()
    drawer.minutes.Value := 59
    drawer.Cancel()
    Sleep(350)
    if replayApplication.settingsWindow || replayApplication.config.minutes != 2
        throw Error("Cancel must discard edits and close settings")
    replayApplication.overlay.window.GetPos(&restoredX, &restoredY, &restoredWidth, &restoredHeight)
    if restoredX != originalX || restoredY != originalY || restoredWidth != 200 || restoredHeight != 200
        throw Error("Closing settings must restore the compact overlay's position and size")
    if WinGetTransparent(replayApplication.overlay.window) != 128
        throw Error("Closing settings must restore the configured opacity")
    replayApplication.OpenSettings()
    Sleep(450)
    if drawer.minutes.Value != 2
        throw Error("Reopening must load saved settings rather than cancelled edits")
    replayApplication.overlay.HandleEscape()
    Sleep(350)
    ; Closing partway through expansion must not leave the panel stretched.
    replayApplication.OpenSettings()
    Sleep(60)
    replayApplication.overlay.HandleEscape()
    Sleep(350)
    if replayApplication.settingsWindow || drawer.animating
        throw Error("Escape during expansion must finish collapsing cleanly")
    MonitorGetWorkArea(, &workLeft, &workTop, &workRight, &workBottom)
    replayApplication.overlay.window.Move(workRight-200, workBottom-200)
    replayApplication.OpenSettings()
    Sleep(450)
    replayApplication.overlay.window.GetPos(&edgeX, &edgeY, &edgeW, &edgeH)
    if edgeX < workLeft || edgeY < workTop || edgeX+edgeW > workRight || edgeY+edgeH > workBottom
        throw Error("Settings must expand inward at the screen edge")
    drawer.record.Value := "^s"
    drawer.Save()
    if !replayApplication.settingsWindow || replayApplication.config.recordKey != "^a"
        throw Error("Duplicate shortcuts must leave settings open and unchanged")
    drawer.Cancel()
    Sleep(350)
    replayApplication.overlay.window.Move(originalX, originalY)
    replayApplication.Stop()
    FileAppend("PASS: overlay size/opacity, status rendering, click-through, same-window settings expansion, validation, cancel/reopen, animated collapse and clean shutdown.`n", "*")
    ExitApp(0)
} catch as failure {
    FileAppend("FAIL: " failure.Message "`n" failure.Stack "`n", "*")
    ExitApp(1)
}
