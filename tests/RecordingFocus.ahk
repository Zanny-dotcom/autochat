#Include ..\DiamondReplay.ahk

CheckFocus(condition, description) {
    if !condition
        throw Error(description)
}

focusBeforeTest := WinExist("A")
firstWindow := Gui("+AlwaysOnTop", "Diamond Replay - focus source")
firstWindow.AddText("w340 h70", "Testing one-press, four-click recording across a focus change.")
secondWindow := Gui("+AlwaysOnTop", "Diamond Replay - focus target")
secondWindow.AddText("w340 h70", "Recording must continue after this window gains focus.")

try {
    ; Only the keyboard tracker and normal application timer remain live.
    ; Feed physical transitions at their input-handler boundary, without sending
    ; keystrokes or clicks to the user's applications.
    replayApplication.monitor.Close()
    firstWindow.Show()
    secondWindow.Show()
    WinActivate(firstWindow)
    replayApplication.keyboard.Observe(0xA2,0x1D,0)
    replayApplication.keyboard.Observe(0x41,0x1E,0)
    replayApplication.BeginRecording()
    Sleep(60)
    CheckFocus(replayApplication.mode = "recording", "Recording survives its own synthetic Ctrl release")
    CheckFocus(!GetKeyState("Ctrl"), "Logical Ctrl is released so recording uses ordinary clicks")
    replayApplication.keyboard.Observe(0x41,0x1E,0x80)
    replayApplication.keyboard.Observe(0xA2,0x1D,0x80)
    Sleep(60)
    CheckFocus(replayApplication.mode = "recording", "Releasing both shortcut keys leaves recording active")

    WinActivate(secondWindow)
    WinWaitActive(secondWindow,,2)
    ; Another application or a focus handoff may inject key releases. They are
    ; irrelevant to the active recording, which ends after four clicks.
    SendEvent("{Blind}{LCtrl up}{a up}")
    Sleep(80)
    CheckFocus(replayApplication.mode = "recording", "Focus handoff and injected key-up cannot stop recording")

    testPoint := WindowsMouse.Position()
    for clickNumber, clickMessages in [[0x204,0x205],[0x201,0x202],[0x204,0x205],[0x201,0x202]] {
        replayApplication.monitor.Observe(clickMessages[1],testPoint.x+clickNumber,testPoint.y,WindowsMouse.Now())
        Sleep(25)
        CheckFocus(replayApplication.mode = "recording", "Button holds are not truncated")
        replayApplication.monitor.Observe(clickMessages[2],testPoint.x+clickNumber,testPoint.y,WindowsMouse.Now())
        if clickNumber < 4 {
            Sleep(25)
            CheckFocus(replayApplication.mode = "recording", "Recording continues until four clicks are complete")
        }
    }
    replayApplication.monitor.Observe(0x204,testPoint.x+5,testPoint.y,WindowsMouse.Now())
    replayApplication.monitor.Observe(0x205,testPoint.x+5,testPoint.y,WindowsMouse.Now())
    CheckFocus(replayApplication.recording.clicks = 4, "Four clicks are retained and the fifth is excluded")
    Sleep(60)
    CheckFocus(replayApplication.mode = "stopped", "Fourth click automatically finishes recording without another key press")
    SendEvent("{Blind}{LCtrl up}")
    saved := RecordingStore.Load(replayApplication.recordingPath)
    CheckFocus(saved.clicks = 4, "Clicks survive save and reload after focus handoff")
    focusPlan := PathPlanner.Build(saved,WindowsMouse.Bounds())
    pressCount := 0, releaseCount := 0, buttonOrder := ""
    for focusNode in focusPlan.nodes {
        if focusNode.kind = "d" {
            pressCount += 1
            buttonOrder .= focusNode.button
        } else if focusNode.kind = "u"
            releaseCount += 1
    }
    CheckFocus(pressCount = 4 && releaseCount = 4 && buttonOrder = "RLRL", "All four clicks are scheduled in right-left-right-left order")

    replayApplication.keyboard.Observe(0xA2,0x1D,0)
    replayApplication.keyboard.Observe(0x41,0x1E,0)
    replayApplication.BeginRecording()
    Sleep(40)
    replayApplication.keyboard.Observe(0xA2,0x1D,0x80)
    Sleep(60)
    CheckFocus(replayApplication.mode = "recording", "Ctrl release does not end recording")
    for clickMessages in [[0x204,0x205],[0x201,0x202],[0x204,0x205],[0x201,0x202]] {
        replayApplication.monitor.Observe(clickMessages[1],testPoint.x,testPoint.y,WindowsMouse.Now())
        replayApplication.monitor.Observe(clickMessages[2],testPoint.x,testPoint.y,WindowsMouse.Now())
    }
    Sleep(40)
    CheckFocus(replayApplication.mode = "stopped", "Four clicks finish while the shortcut key is still held")
    CheckFocus(replayApplication.keyboard.Observe(0x41,0x1E,0), "A repeats remain consumed until A is released")
    replayApplication.keyboard.Observe(0x41,0x1E,0x80)
    Sleep(30)
    CheckFocus(replayApplication.keyboard.suppressedVk = 0, "A release clears repeat suppression")
    ; A very quick tap can be released before its callback runs. The shortcut
    ; invocation still starts recording; no held-key precondition is needed.
    replayApplication.BeginRecording()
    Sleep(40)
    CheckFocus(replayApplication.mode = "recording", "A quick completed tap still starts recording")
    replayApplication.Stop()
    firstWindow.Destroy(), secondWindow.Destroy()
    if focusBeforeTest
        try WinActivate(focusBeforeTest)
    FileAppend("PASS: one-press recording survives shortcut release and focus changes, saves R-L-R-L, auto-stops after four clicks, excludes a fifth click and supports quick taps.`n", "*")
    ExitApp(0)
} catch as failure {
    replayApplication.keyboard.Observe(0x41,0x1E,0x80)
    replayApplication.keyboard.Observe(0xA2,0x1D,0x80)
    SendEvent("{Blind}{LCtrl up}{a up}")
    try replayApplication.Stop()
    firstWindow.Destroy(), secondWindow.Destroy()
    if focusBeforeTest
        try WinActivate(focusBeforeTest)
    FileAppend("FAIL: " failure.Message "`n" failure.Stack "`n", "*")
    ExitApp(1)
}
