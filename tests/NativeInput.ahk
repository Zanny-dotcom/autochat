#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn All, StdOut
#Include ..\lib\Core.ahk
#Include ..\lib\Input.ahk

try DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")
CoordMode("Mouse", "Screen")
SetWorkingDir(A_ScriptDir)

class AuditMonitor extends MouseMonitor {
    __New(app) {
        this.counts := Map()
        super.__New(app)
    }
    Handle(code,message,data) {
        if code >= 0 {
            key := Format("{:X}/{:X}/{:X}", message, NumGet(data,12,"UInt"), NumGet(data,A_PtrSize = 8 ? 24 : 20,"UPtr"))
            this.counts[key] := this.counts.Has(key) ? this.counts[key]+1 : 1
        }
        return super.Handle(code,message,data)
    }
}

class NativeInputTest {
    __New() {
        this.originalPosition := WindowsMouse.Position()
        this.originalWindow := WinExist("A")
        this.events := []
        this.dragMoves := 0
        this.window := Gui("+AlwaysOnTop -DPIScale", "Diamond Replay - harmless input test")
        this.window.BackColor := "192535"
        this.window.SetFont("s12 cFFFFFF", "Segoe UI")
        this.window.AddText("x20 y12 w440 h50", "Testing cursor motion, clicks and a drag here.`nThis window closes automatically.")
        this.window.Show("w480 h260")
        WinActivate(this.window)
        this.window.GetClientPos(&x, &y)
        this.x := x, this.y := y
        this.handler := ObjBindMethod(this,"Message")
        for message in [0x200,0x201,0x202,0x204,0x205]
            OnMessage(message,this.handler)
        this.fakeApp := {mode: "recording", enabled: false, stopRequested: false,
            recordStarted: WindowsMouse.Now(), recording: MouseRecording(), gesture: MovementGesture()}
        this.fakeApp.recording.Begin(x+50,y+100)
        this.monitor := AuditMonitor(this.fakeApp)
        this.sink := WindowsMouse()
        this.engine := PlaybackEngine(this.sink)
        Hotkey("$*F7", (*) => this.fakeApp.stopRequested := true)
    }
    Message(wParam,lParam,message,hwnd) {
        if hwnd != this.window.Hwnd
            return
        x := lParam & 0xFFFF, y := (lParam >> 16) & 0xFFFF
        if message = 0x200 {
            if wParam & 1
                this.dragMoves += 1
        } else
            this.events.Push({message: message, x: x, y: y, t: WindowsMouse.Now()})
    }
    Run() {
        x := this.x, y := this.y
        rec := MouseRecording()
        rec.Begin(x+50,y+100)
        rec.Add(300,x+130,y+110,"d","L")
        rec.Add(350,x+130,y+110,"u","L")
        rec.Add(800,x+250,y+110,"d","R")
        rec.Add(850,x+250,y+110,"u","R")
        rec.Add(1250,x+130,y+180,"d","L")
        rec.Add(1550,x+220,y+195)
        rec.Add(1850,x+320,y+180,"u","L")
        rec.Finish(1900,x+320,y+180)
        plan := PathPlanner.Build(rec,WindowsMouse.Bounds())
        this.sink.Move(plan.start.x,plan.start.y)
        Sleep(100)
        this.fakeApp.mode := "playing", this.fakeApp.enabled := true
        this.engine.Start(plan,plan.start,WindowsMouse.Now())
        deadline := WindowsMouse.Now()+15000
        while this.engine.active && WindowsMouse.Now() < deadline {
            if this.fakeApp.stopRequested
                throw Error("Native test stopped by physical movement or F7")
            this.engine.Tick(WindowsMouse.Now())
            Sleep(10)
        }
        Sleep(100)
        if this.engine.active
            throw Error("Native playback did not finish in time")
        if this.events.Length != 6
            throw Error("Expected 6 native button messages, received " this.events.Length)
        expected := [[0x201,130,110],[0x202,130,110],[0x204,250,110],
            [0x205,250,110],[0x201,130,180],[0x202,320,180]]
        for i,event in this.events {
            e := expected[i]
            if event.message != e[1] || Abs(event.x-e[2]) > 1 || Abs(event.y-e[3]) > 1
                throw Error("Unexpected native click position or ordering at event " i ": " event.x "," event.y)
        }
        if this.dragMoves < 10
            throw Error("The test window did not receive movement with the button held")
        if !this.monitor.counts.Has("200/1/444D4E44")
            throw Error("Native movement was not marked as injected")
        if this.monitor.counts.Has("200/0/444D4E44")
            throw Error("Own movement was incorrectly classified as physical")
        ; Stop a second run while it holds a button, and verify Windows receives up.
        this.events := []
        this.engine.Start(plan,WindowsMouse.Position(),WindowsMouse.Now())
        deadline := WindowsMouse.Now()+15000
        while this.events.Length < 5 && WindowsMouse.Now() < deadline {
            if this.fakeApp.stopRequested
                throw Error("Native test stopped by physical movement or F7")
            this.engine.Tick(WindowsMouse.Now())
            Sleep(10)
        }
        this.engine.Stop()
        Sleep(100)
        if this.events.Length != 6 || this.events[-1].message != 0x202
            throw Error("Stopping mid-drag did not release the native left button")
        FileAppend("PASS: native Windows movement, exact jitter bounds, left/right clicks, held drag, injected-event filtering and mid-drag stop.`n", "*")
    }
    Close() {
        try this.engine.Stop()
        try this.monitor.Close()
        try this.window.Destroy()
        ; Restore the pointer without sending a click to any other application.
        try this.sink.Move(this.originalPosition.x,this.originalPosition.y)
        if this.originalWindow
            try WinActivate(this.originalWindow)
    }
}

test := 0
try {
    test := NativeInputTest()
    test.Run()
    test.Close()
    ExitApp(0)
} catch as failure {
    if test
        test.Close()
    FileAppend("FAIL: " failure.Message "`n" failure.Stack "`n", "*")
    ExitApp(1)
}
