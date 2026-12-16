#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn All, StdOut
#Include %A_LineFile%\..\lib\Core.ahk
#Include %A_LineFile%\..\lib\Input.ahk
#Include %A_LineFile%\..\lib\Overlay.ahk
#Include %A_LineFile%\..\lib\Settings.ahk
#Include %A_LineFile%\..\lib\Calculator.ahk

; Physical screen pixels on every display, independent of desktop scaling.
try DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")
CoordMode("Mouse", "Screen")
SetWorkingDir(A_ScriptDir)
Persistent()

for argument in A_Args {
    if argument = "--check" {
        FileAppend("Diamond Replay: script parsed successfully.`n", "*")
        ExitApp(0)
    }
}

class ReplayApp {
    static RecordingClickLimit := 4
    __New() {
        this.mode := "stopped"
        this.enabled := false
        this.stopRequested := false
        this.notice := "", this.noticeUntil := 0
        this.recordStarted := 0, this.nextPlayback := 0
        this.recordBase := ""
        this.recordLatch := false, this.playLatch := false
        this.pendingRepeatKey := "", this.pendingRepeatBase := ""
        this.bindings := []
        this.generation := 0
        this.settingsWindow := 0
        this.dataDir := A_ScriptDir "\data"
        if A_Args.Length && A_Args[1] = "--test"
            this.dataDir := A_ScriptDir "\artifacts\runtime-" A_Now "-" DllCall("GetCurrentProcessId")
        DirCreate(this.dataDir)
        this.configPath := this.dataDir "\settings.ini"
        this.recordingPath := this.dataDir "\recording.dmr"
        this.config := this.LoadConfig()
        this.recording := MouseRecording()
        try this.recording := RecordingStore.Load(this.recordingPath)
        catch as err
            this.Notify("Saved recording could not load")
        this.sink := WindowsMouse()
        this.engine := PlaybackEngine(this.sink)
        this.gesture := MovementGesture(this.config.shakeSeconds*1000)
        this.overlay := ReplayOverlay(this)
        this.calculator := ScreenNumberCalculator(this)
        this.monitor := MouseMonitor(this)
        this.BindKeys()
        this.keyboard := PhysicalKeyboard()
        this.tickCallback := ObjBindMethod(this, "Tick")
        this.uiCallback := (*) => this.overlay.Update()
        this.exitCallback := ObjBindMethod(this, "Cleanup")
        OnExit(this.exitCallback)
        DllCall("winmm\timeBeginPeriod", "UInt", 1)
        SetTimer(this.tickCallback, 10)
        SetTimer(this.uiCallback, 90)
        A_TrayMenu.Delete()
        A_TrayMenu.Add("Show settings", (*) => this.OpenSettings())
        A_TrayMenu.Add("Stop", (*) => this.Stop())
        if !A_IsAdmin
            A_TrayMenu.Add("Restart as administrator", (*) => this.RestartAsAdministrator())
        A_TrayMenu.Add("Exit", (*) => this.Exit())
        A_IconTip := "Diamond Replay"
    }
    LoadConfig() {
        p := this.configPath
        config := {minutes: 2, opacity: 50, shakeSeconds: 0.5,
            recordKey: "^a", playKey: "^s", stopKey: "F7", multiplier: "1", x: "", y: ""}
        for key in ["minutes", "opacity", "shakeSeconds", "recordKey", "playKey", "stopKey", "multiplier", "x", "y"] {
            try config.%key% := IniRead(p, "Settings", key, config.%key%)
        }
        config.minutes := IsNumber(config.minutes) ? ReplayMath.Clamp(Round(config.minutes),1,59) : 2
        config.opacity := IsNumber(config.opacity) ? ReplayMath.Clamp(Round(config.opacity),20,100) : 50
        config.shakeSeconds := IsNumber(config.shakeSeconds) ? ReplayMath.Clamp(config.shakeSeconds,0.5,10) : 0.5
        try NumberValue.Parse(config.multiplier)
        catch
            config.multiplier := "1"
        if !IsNumber(config.x) || !IsNumber(config.y)
            config.x := "", config.y := ""
        return config
    }
    SaveConfig() {
        temp := this.configPath ".tmp"
        try {
            for key in ["minutes", "opacity", "shakeSeconds", "recordKey", "playKey", "stopKey", "multiplier", "x", "y"]
                IniWrite(this.config.%key%, temp, "Settings", key)
            FileMove(temp, this.configPath, true)
        } catch as err {
            this.Notify("Could not save settings")
        }
    }
    BindKeys() {
        for key in this.bindings
            Hotkey(key, "Off")
        this.bindings := []
        try {
            for pair in [[this.config.recordKey, ObjBindMethod(this, "BeginRecording")],
                [this.config.playKey, ObjBindMethod(this, "ArmPlayback")],
                ["^q", ObjBindMethod(this.calculator, "Begin")],
                [this.config.stopKey, ObjBindMethod(this, "Stop")]] {
                key := (pair[1] = this.config.stopKey ? "$*" : "$") pair[1]
                Hotkey(key, pair[2], "On")
                this.bindings.Push(key)
            }
            if this.HasOwnProp("keyboard")
                this.keyboard.Rehook()
        } catch as err {
            for key in this.bindings
                Hotkey(key, "Off")
            this.bindings := []
            throw Error("One of the keyboard shortcuts is invalid.")
        }
    }
    ParseShortcut(shortcut) {
        modifiers := []
        for symbol, name in Map("^","Ctrl", "!","Alt", "+","Shift", "#","LWin") {
            if InStr(shortcut, symbol)
                modifiers.Push(name)
        }
        base := RegExReplace(shortcut, "[\^!+#<>$~*]")
        return {primary: base, modifiers: modifiers}
    }
    Held(key) => this.keyboard.Held(key)
    BeginRecording(*) {
        if this.config.recordKey = "^a" && this.SelectInputText()
            return
        if this.recordLatch || this.settingsWindow || this.calculator.Busy
            return
        if this.mode = "recording" {
            this.recordLatch := true
            if this.Held(this.recordBase)
                this.keyboard.SuppressRepeats(this.recordBase)
            this.FinishRecording(true)
            this.Notify("Recording cancelled")
            return
        }
        this.Stop()
        shortcut := this.ParseShortcut(this.config.recordKey)
        this.recordBase := shortcut.primary
        this.recordLatch := true
        this.suppressedKeys := []
        ; Consume repeat presses of the held record key after releasing logical Ctrl.
        this.repeatKey := shortcut.primary
        if this.Held(shortcut.primary)
            this.keyboard.SuppressRepeats(shortcut.primary)
        else
            this.keyboard.ClearSuppression()
        for modifier in shortcut.modifiers {
            variants := modifier = "LWin" ? ["LWin","RWin"] : ["L" modifier, "R" modifier]
            for key in variants {
                if this.Held(key) {
                    this.suppressedKeys.Push(key)
                    SendEvent("{Blind}{" key " up}")
                }
            }
        }
        p := WindowsMouse.Position()
        this.previousRecording := this.recording
        this.recording := MouseRecording(ReplayApp.RecordingClickLimit)
        this.recording.Begin(p.x, p.y)
        this.recordStarted := WindowsMouse.Now()
        this.mode := "recording"
        this.notice := ""
        this.overlay.SetPassThrough(true)
        this.overlay.Update()
    }
    FinishRecording(cancel := false) {
        if this.mode != "recording"
            return
        this.mode := "stopped"
        if cancel
            this.recording := this.previousRecording
        else {
            p := WindowsMouse.Position()
            this.recording.Finish(WindowsMouse.Now()-this.recordStarted, p.x, p.y)
        }
        this.previousRecording := 0
        this.overlay.SetPassThrough(false)
        if this.Held(this.recordBase) {
            this.pendingRepeatKey := this.repeatKey
            this.pendingRepeatBase := this.recordBase
        } else
            this.keyboard.ClearSuppression()
        for key in this.suppressedKeys {
            if this.Held(key)
                SendEvent("{Blind}{" key " down}")
        }
        if !cancel {
            try RecordingStore.Save(this.recording, this.recordingPath)
            catch as err
                this.Notify("Recording kept; save failed")
        }
        this.overlay.Update()
    }
    ArmPlayback(source := "") {
        if source != "" {
            if this.playLatch
                return
            this.playLatch := true
        }
        if this.enabled || this.mode = "recording" || this.settingsWindow || this.calculator.Busy
            return
        if !this.recording.Usable {
            this.Notify("Record a movement first")
            return
        }
        if !this.RecordingFitsScreen() {
            this.Notify("Display changed: record again")
            return
        }
        this.enabled := true
        this.mode := "arming"
        this.stopRequested := false
        this.notice := ""
        this.gesture.Reset()
        this.armBase := this.ParseShortcut(this.config.playKey).primary
        this.overlay.Update()
    }
    RecordingFitsScreen() {
        b := WindowsMouse.Bounds()
        for e in this.recording.events {
            if e.x < b.left || e.x > b.right || e.y < b.top || e.y > b.bottom
                return false
        }
        return true
    }
    BeginPlayback() {
        if !this.enabled
            return
        if !this.RecordingFitsScreen() {
            this.Stop()
            this.Notify("Display changed: record again")
            return
        }
        generation := this.generation
        this.mode := "preparing"
        this.overlay.Update()
        plan := PathPlanner.Build(this.recording, WindowsMouse.Bounds())
        if !this.enabled || generation != this.generation
            return
        p := WindowsMouse.Position()
        this.sink.lastX := -999999, this.sink.lastY := -999999
        this.engine.Start(plan, p, WindowsMouse.Now())
        this.gesture.Reset()
        this.mode := "playing"
        this.overlay.SetPassThrough(true)
    }
    Tick() {
        try {
            if !this.Held("q")
                this.calculator.latch := false
            if this.recordBase != "" && !this.Held(this.recordBase)
                this.recordLatch := false
            if !this.Held(this.ParseShortcut(this.config.playKey).primary)
                this.playLatch := false
            if this.pendingRepeatKey != "" && !this.Held(this.pendingRepeatBase) {
                this.keyboard.ClearSuppression()
                this.pendingRepeatKey := ""
            }
            if this.stopRequested {
                this.Stop()
                this.Notify("Stopped by mouse movement")
                return
            }
            now := WindowsMouse.Now()
            if this.mode = "recording" {
                if this.recording.captureComplete {
                    this.FinishRecording()
                    this.Notify(Format("Saved {} clicks", this.recording.completedClicks))
                } else if this.recording.events.Length >= 149990 || now-this.recordStarted >= 3599900
                    this.FinishRecording()
            } else if this.mode = "arming" {
                if !this.Held(this.armBase) && !this.Held("Ctrl")
                    && !this.Held("Alt") && !this.Held("Shift")
                    && !this.Held("LWin") && !this.Held("RWin")
                    && !this.Held("LButton") && !this.Held("RButton")
                    this.BeginPlayback()
            } else if this.mode = "playing" {
                if !this.engine.Tick(now) && this.enabled {
                    this.mode := "waiting"
                    this.gesture.Reset()
                    this.nextPlayback := WindowsMouse.Now()+ReplayMath.WaitMs(this.config.minutes)
                    this.overlay.SetPassThrough(false)
                }
            } else if this.mode = "waiting" && now >= this.nextPlayback {
                ; Do not begin a cycle underneath a physically held button/modifier.
                this.mode := "arming"
            }
        } catch as err {
            this.Stop()
            this.Notify("Playback stopped: input error")
            MsgBox(err.Message, "Diamond Replay", "Icon!")
        }
    }
    Stop(*) {
        if this.HasOwnProp("calculator") && this.calculator.Busy
            this.calculator.Cancel()
        this.generation += 1
        this.enabled := false
        this.stopRequested := false
        if this.mode = "recording"
            this.FinishRecording()
        try this.engine.Stop()
        this.mode := "stopped"
        this.gesture.Reset()
        this.overlay.SetPassThrough(false)
        this.overlay.Update()
    }
    Notify(message) {
        this.notice := message
        this.noticeUntil := WindowsMouse.Now()+5000
    }
    SelectInputText() {
        if !WinActive(this.overlay.window) && !(this.calculator.resultWindow && WinActive(this.calculator.resultWindow))
            return false
        focused := DllCall("GetFocus", "Ptr")
        if focused && (focused = this.overlay.multiplier.Hwnd
            || (this.calculator.resultWindow && focused = this.calculator.quantity.Hwnd)) {
            SendMessage(0xB1, 0, -1, focused)
            return true
        }
        return false
    }
    RestartAsAdministrator(*) {
        if A_IsAdmin {
            this.Notify("Already running as administrator")
            return
        }
        this.Stop()
        this.SaveConfig()
        command := A_IsCompiled ? '*RunAs "' A_ScriptFullPath '"'
            : '*RunAs "' A_AhkPath '" "' A_ScriptFullPath '"'
        try {
            ; Use the same entry point and data folder. Windows owns the UAC
            ; approval; cancellation keeps this stopped instance available.
            Run(command, A_ScriptDir)
        } catch as err {
            this.Notify("Administrator restart cancelled")
            return
        }
        ExitApp()
    }
    OpenSettings(*) {
        if this.settingsWindow {
            WinActivate(this.settingsWindow)
            return
        }
        this.Stop()
        this.calculator.CloseResult()
        this.overlay.OpenSettings()
    }
    Cleanup(*) {
        this.enabled := false
        try SetTimer(this.tickCallback, 0)
        try SetTimer(this.uiCallback, 0)
        try this.monitor.Close()
        try this.engine.Stop()
        if this.mode = "recording"
            try this.FinishRecording()
        try this.keyboard.Close()
        try this.calculator.Close()
        try this.overlay.Close()
        DllCall("winmm\timeEndPeriod", "UInt", 1)
    }
    Exit(*) => ExitApp()
}

try {
    replayApplication := ReplayApp()
} catch as startupError {
    if A_Args.Length && A_Args[1] = "--test" {
        FileAppend("FAIL startup: " startupError.Message "`n" startupError.Stack "`n", "*")
        ExitApp(1)
    }
    MsgBox("Diamond Replay could not start.`n`n" startupError.Message, "Diamond Replay", "Icon!")
    ExitApp(1)
}
