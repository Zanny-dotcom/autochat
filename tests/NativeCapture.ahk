#Include ..\DiamondReplay.ahk

; This sender deliberately uses a different tag, as mouse software or another
; process would. Events go through real SendInput and the installed mouse hook.
class ExternalTestMouse extends WindowsMouse {
    Send(flags, x := 0, y := 0) {
        inputSize := A_PtrSize = 8 ? 40 : 28
        offset := A_PtrSize = 8 ? 8 : 4
        inputData := Buffer(inputSize,0)
        NumPut("UInt",0,inputData)
        NumPut("Int",x,"Int",y,"UInt",0,"UInt",flags,"UInt",0,inputData,offset)
        NumPut("UPtr",0x54455354,inputData,offset+(A_PtrSize = 8 ? 24 : 20))
        if DllCall("SendInput","UInt",1,"Ptr",inputData,"Int",inputSize,"UInt") != 1
            throw Error("Native capture test could not send input")
    }
}
CaptureAssert(condition, description) {
    if !condition
        throw Error(description)
}
previousCaptureWindow := WinExist("A")
previousCapturePosition := WindowsMouse.Position()
captureSurface := Gui("+AlwaysOnTop -DPIScale", "Diamond Replay - four-click capture test")
captureSurface.BackColor := "192535"
captureSurface.SetFont("s12 cFFFFFF","Segoe UI")
captureSurface.AddText("x20 y12 w440 h55", "Testing four-click recording here.`nThis window closes automatically.")
captureSender := ExternalTestMouse()
ownSender := WindowsMouse()

try {
    captureSurface.Show("w480 h260")
    WinActivate(captureSurface)
    WinWaitActive(captureSurface,,2)
    captureSurface.GetClientPos(&surfaceX,&surfaceY)
    captureSender.Move(surfaceX+70,surfaceY+110)
    Sleep(60)
    replayApplication.BeginRecording()
    Sleep(60)
    CaptureAssert(replayApplication.mode = "recording", "One press starts capture without holding any key")
    for captureIndex, captureButton in ["R","L","R","L"] {
        captureSender.Move(surfaceX+70+captureIndex*60,surfaceY+130)
        Sleep(40)
        captureSender.Button(captureButton,true)
        Sleep(50)
        CaptureAssert(replayApplication.mode = "recording", "Capture waits for each button release")
        captureSender.Button(captureButton,false)
        Sleep(70)
        CaptureAssert(replayApplication.recording.completedClicks = captureIndex,
            "Native click " captureIndex " must be counted exactly once")
        if captureIndex < 4
            CaptureAssert(replayApplication.mode = "recording", "Capture remains active before the fourth click")
        if captureIndex = 2 {
            ; Playback's own tagged clicks must never increase the capture count.
            ownSender.Button("R",true)
            Sleep(30)
            ownSender.Button("R",false)
            Sleep(40)
            CaptureAssert(replayApplication.recording.completedClicks = 2,
                "Our own synthetic clicks remain excluded")
        }
    }
    CaptureAssert(replayApplication.mode = "stopped", "Fourth native release automatically stops recording")
    CaptureAssert(!replayApplication.overlay.passThrough, "Overlay exits recording mode after four native clicks")
    savedCapture := RecordingStore.Load(replayApplication.recordingPath)
    captureOrder := ""
    for captureEvent in savedCapture.events {
        if captureEvent.kind = "d"
            captureOrder .= captureEvent.button
    }
    CaptureAssert(savedCapture.completedClicks = 4 && captureOrder = "RLRL",
        "Native recording saves exactly right-left-right-left")
    frozenCaptureCount := replayApplication.recording.events.Length
    captureSender.Button("R",true)
    Sleep(30)
    captureSender.Button("R",false)
    Sleep(40)
    CaptureAssert(replayApplication.recording.events.Length = frozenCaptureCount,
        "A fifth native click does not extend the saved recording")
    CaptureAssert(!replayApplication.monitor.AcceptEvent(1,0x54455354),
        "Injected mouse events cannot trigger the physical movement gesture outside recording")
    captureSurface.Destroy()
    ownSender.Move(previousCapturePosition.x,previousCapturePosition.y)
    if previousCaptureWindow
        try WinActivate(previousCaptureWindow)
    FileAppend("PASS: native input capture records R-L-R-L, stops and saves after the fourth release, excludes a fifth click and ignores own playback tags.`n", "*")
    ExitApp(0)
} catch as failure {
    try captureSender.Button("L",false)
    try captureSender.Button("R",false)
    try replayApplication.Stop()
    captureSurface.Destroy()
    try ownSender.Move(previousCapturePosition.x,previousCapturePosition.y)
    if previousCaptureWindow
        try WinActivate(previousCaptureWindow)
    FileAppend("FAIL: " failure.Message "`n" failure.Stack "`n", "*")
    ExitApp(1)
}
