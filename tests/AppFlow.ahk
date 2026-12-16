#Include ..\DiamondReplay.ahk

class CompletedPlayback {
    Start(*) => 0
    Tick(now) => false
    Stop() => 0
}
Require(condition, description) {
    if !condition
        throw Error(description)
}

try {
    SetTimer(replayApplication.tickCallback,0)
    SetTimer(replayApplication.uiCallback,0)
    replayApplication.monitor.Close()
    Require(replayApplication.config.stopKey = "F7", "F7 is the default stop shortcut")
    Require(replayApplication.config.shakeSeconds = 0.5 && replayApplication.gesture.threshold = 500,
        "Default movement interruption is half a second")
    foundStopBinding := false
    for checkedBinding in replayApplication.bindings {
        if checkedBinding = "$*F7"
            foundStopBinding := true
    }
    Require(foundStopBinding, "F7 is bound as a global stop shortcut, including with modifiers held")
    heldKeys := Map("a",true,"ctrl",true)
    replayApplication.DefineProp("Held", {Call: (self,key) => heldKeys.Has(StrLower(key)) && heldKeys[StrLower(key)]})
    replayApplication.BeginRecording()
    Require(replayApplication.mode = "recording", "Pressing the recording shortcut begins recording")
    fixturePosition := WindowsMouse.Position()
    replayApplication.recording.Add(100,fixturePosition.x,fixturePosition.y,"d","R")
    replayApplication.recording.Add(150,fixturePosition.x,fixturePosition.y,"u","R")
    heldKeys["ctrl"] := false
    heldKeys["a"] := false
    replayApplication.Tick()
    Require(replayApplication.mode = "recording", "Releasing the shortcut does not end recording")
    heldKeys["a"] := true, heldKeys["ctrl"] := true
    replayApplication.BeginRecording()
    Require(replayApplication.mode = "stopped" && !replayApplication.recording.Usable
        && !FileExist(replayApplication.recordingPath), "Cancelling the first take leaves no saved recording")
    replayApplication.BeginRecording()
    Require(replayApplication.mode = "stopped", "Holding the cancellation shortcut cannot restart recording")
    heldKeys["a"] := false, heldKeys["ctrl"] := false
    replayApplication.Tick()
    replayApplication.BeginRecording()
    Require(replayApplication.mode = "recording" && replayApplication.recording.clicks = 0,
        "The next press starts a fresh recording")
    replayApplication.recording.Add(100,fixturePosition.x,fixturePosition.y,"d","R")
    replayApplication.recording.Add(150,fixturePosition.x,fixturePosition.y,"u","R")
    replayApplication.recording.Add(300,fixturePosition.x+10,fixturePosition.y,"d","L")
    replayApplication.Tick()
    Require(replayApplication.mode = "recording", "Second button press waits for its release")
    replayApplication.recording.Add(350,fixturePosition.x+10,fixturePosition.y,"u","L")
    replayApplication.Tick()
    Require(replayApplication.mode = "recording", "Two clicks no longer stop recording")
    replayApplication.recording.Add(450,fixturePosition.x+20,fixturePosition.y,"d","R")
    replayApplication.recording.Add(500,fixturePosition.x+20,fixturePosition.y,"u","R")
    replayApplication.Tick()
    Require(replayApplication.mode = "recording", "Three clicks leave recording active")
    replayApplication.recording.Add(600,fixturePosition.x+30,fixturePosition.y,"d","L")
    replayApplication.Tick()
    Require(replayApplication.mode = "recording", "Fourth press waits for its release")
    replayApplication.recording.Add(650,fixturePosition.x+30,fixturePosition.y,"u","L")
    replayApplication.Tick()
    Require(replayApplication.mode = "stopped" && replayApplication.recording.Usable,
        "The fourth completed click automatically finishes recording")
    Require(FileExist(replayApplication.recordingPath), "Recording is saved automatically")
    Require(replayApplication.recording.clicks = 4 && replayApplication.recording.Duration = 650,
        "The recording ends exactly at the fourth release")

    savedTake := replayApplication.recording
    savedTakeText := FileRead(replayApplication.recordingPath)
    heldKeys["a"] := true, heldKeys["ctrl"] := true
    replayApplication.BeginRecording()
    replayApplication.BeginRecording()
    Require(replayApplication.mode = "recording", "Holding the start shortcut cannot cancel recording")
    for fixtureClick, fixtureButton in ["R","L"] {
        replayApplication.recording.Add(fixtureClick*100,fixturePosition.x,fixturePosition.y,"d",fixtureButton)
        replayApplication.recording.Add(fixtureClick*100+50,fixturePosition.x,fixturePosition.y,"u",fixtureButton)
    }
    Require(replayApplication.recording.completedClicks = 2, "Cancellation fixture reaches two of four clicks")
    heldKeys["a"] := false, heldKeys["ctrl"] := false
    replayApplication.Tick()
    heldKeys["a"] := true, heldKeys["ctrl"] := true
    replayApplication.BeginRecording()
    Require(replayApplication.mode = "stopped" && replayApplication.recording = savedTake,
        "Cancelling at two of four clicks restores the previous take in memory")
    Require(FileRead(replayApplication.recordingPath) = savedTakeText,
        "Cancellation leaves the previous saved file unchanged")
    Require(replayApplication.keyboard.suppressedVk = GetKeyVK("a"),
        "Cancellation consumes held-key repeats until release")
    heldKeys["a"] := false, heldKeys["ctrl"] := false
    replayApplication.Tick()
    Require(replayApplication.keyboard.suppressedVk = 0, "Releasing cancellation clears repeat suppression")
    replayApplication.BeginRecording()
    Require(replayApplication.recording.completedClicks = 0 && replayApplication.recording.events.Length = 1,
        "Restarting after cancellation discards every event from the partial take")
    replayApplication.Tick()
    replayApplication.BeginRecording()
    Require(replayApplication.mode = "stopped" && replayApplication.recording = savedTake,
        "A quick completed tap can cancel the fresh take")

    heldKeys["ctrl"] := true, heldKeys["s"] := true
    replayApplication.ArmPlayback("$^s")
    replayApplication.Tick()
    Require(replayApplication.mode = "arming", "Playback waits for shortcut release")
    replayApplication.Stop()
    replayApplication.ArmPlayback("$^s")
    Require(!replayApplication.enabled, "Held play shortcut cannot restart after Stop")
    heldKeys["ctrl"] := false, heldKeys["s"] := false
    replayApplication.Tick()

    originalEngine := replayApplication.engine
    replayApplication.engine := CompletedPlayback()
    replayApplication.mode := "playing", replayApplication.enabled := true
    replayApplication.gesture.Feed(0)
    replayApplication.gesture.Feed(100)
    before := WindowsMouse.Now()
    replayApplication.Tick()
    Require(replayApplication.mode = "waiting", "Playback completion enters waiting state")
    Require(replayApplication.gesture.last = -1, "Entering cooldown clears accumulated mouse movement")
    Require(replayApplication.nextPlayback-before >= 108000
        && replayApplication.nextPlayback-WindowsMouse.Now() <= 132000,
        "Random wait starts after completion")
    replayApplication.Tick()
    Require(replayApplication.mode = "waiting", "No overlapping playback while waiting")
    Loop 301 {
        blocked := replayApplication.monitor.Observe(0x200,fixturePosition.x+10,fixturePosition.y,A_Index*10)
        Require(!blocked, "The mouse remains free during cooldown")
    }
    Require(replayApplication.enabled && !replayApplication.stopRequested
        && replayApplication.gesture.last = -1, "Continuous cooldown movement cannot stop or arm the movement gesture")
    replayApplication.nextPlayback := WindowsMouse.Now()-1
    replayApplication.Tick()
    Require(replayApplication.mode = "arming", "Cooldown still advances to the next playback")
    Loop 301
        replayApplication.monitor.Observe(0x200,fixturePosition.x+10,fixturePosition.y,A_Index*10)
    Require(!replayApplication.stopRequested, "Mouse movement while arming cannot stop playback")
    replayApplication.gesture.Feed(0)
    replayApplication.BeginPlayback()
    Require(replayApplication.mode = "playing" && replayApplication.gesture.last = -1,
        "Every playback starts with a fresh movement gesture")
    Loop 5 {
        currentMouse := WindowsMouse.Position()
        replayApplication.monitor.Observe(0x200,currentMouse.x+10,currentMouse.y,(A_Index-1)*100)
    }
    Require(!replayApplication.stopRequested, "Active playback needs half a second of movement")
    currentMouse := WindowsMouse.Position()
    replayApplication.monitor.Observe(0x200,currentMouse.x+10,currentMouse.y,499)
    Require(!replayApplication.stopRequested, "499 ms of movement cannot stop playback")
    replayApplication.monitor.Observe(0x200,currentMouse.x+10,currentMouse.y,500)
    Require(replayApplication.stopRequested, "500 ms of movement during playback requests Stop")
    replayApplication.Tick()
    Require(!replayApplication.enabled && replayApplication.mode = "stopped",
        "Active movement stops playback and its repeat timer")
    replayApplication.engine := originalEngine

    replayApplication.OpenSettings()
    Sleep(450)
    form := replayApplication.settingsWindow
    edits := [], shortcutControls := []
    for formControl in form {
        if formControl.Type = "Edit"
            edits.Push(formControl)
        if formControl.Type = "Hotkey"
            shortcutControls.Push(formControl)
        if formControl.Type = "Button" && formControl.Text = "Save"
            saveButton := formControl
    }
    edits[1].Value := 3, edits[2].Value := 60, edits[3].Value := 0.75
    shortcutControls[1].Value := "^q", shortcutControls[2].Value := "^w", shortcutControls[3].Value := "F9"
    ControlClick(saveButton.Hwnd)
    Sleep(350)
    Require(!replayApplication.settingsWindow, "Settings Save closes the dialog")
    Require(replayApplication.config.minutes = 3 && replayApplication.config.opacity = 60
        && replayApplication.config.shakeSeconds = 0.75 && replayApplication.gesture.threshold = 750,
        "Numeric settings retain fractional seconds")
    Require(replayApplication.LoadConfig().shakeSeconds = 0.75,
        "Fractional movement time survives save and reload")
    Require(replayApplication.config.recordKey = "^q" && replayApplication.config.playKey = "^w"
        && replayApplication.config.stopKey = "F9", "Custom shortcuts are rebound")
    Require(IniRead(replayApplication.configPath,"Settings","minutes") = 3,
        "Settings persist on disk")
    FileAppend("PASS: four-click recording, cancellation and fresh restart, saved-take preservation, shortcut debounce, F7 binding, cooldown movement immunity, active-only movement stop, gesture reset, scheduling and saved settings.`n", "*")
    ExitApp(0)
} catch as failure {
    FileAppend("FAIL: " failure.Message "`n" failure.Stack "`n", "*")
    ExitApp(1)
}
