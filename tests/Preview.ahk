#Include ..\DiamondReplay.ahk

try {
    SetTimer(replayApplication.tickCallback, 0)
    replayApplication.overlay.SetOpacity(100)
    replayApplication.overlay.multiplier.Value := "5"
    Sleep(200)
    CaptureOverlay("stopped")
    replayApplication.mode := "waiting"
    replayApplication.nextPlayback := WindowsMouse.Now()+115000
    replayApplication.overlay.Update()
    Sleep(100)
    CaptureOverlay("running")
    replayApplication.mode := "stopped"
    replayApplication.OpenSettings()
    Sleep(500)
    CaptureOverlay("settings")
    replayApplication.overlay.settingsView.Cancel()
    Sleep(350)
    replayApplication.calculator.multiplier := 5
    replayApplication.calculator.ShowResult("432K")
    Sleep(150)
    CaptureOverlay("calculator", replayApplication.calculator.resultWindow)
    replayApplication.calculator.CloseResult()
    FileAppend("PASS: overlay previews saved.`n", "*")
    ExitApp(0)
} catch as failure {
    FileAppend("FAIL: " failure.Message "`n" failure.Stack "`n", "*")
    ExitApp(1)
}

CaptureOverlay(name, previewWindow := 0) {
    global replayApplication
    if !previewWindow
        previewWindow := replayApplication.overlay.window
    hwnd := previewWindow.Hwnd
    previewWindow.GetClientPos(,, &captureWidth, &captureHeight)
    dc := DllCall("GetDC", "Ptr", hwnd, "Ptr")
    memory := DllCall("CreateCompatibleDC", "Ptr", dc, "Ptr")
    hBitmap := DllCall("CreateCompatibleBitmap", "Ptr", dc, "Int", captureWidth, "Int", captureHeight, "Ptr")
    previous := DllCall("SelectObject", "Ptr", memory, "Ptr", hBitmap, "Ptr")
    DllCall("PrintWindow", "Ptr", hwnd, "Ptr", memory, "UInt", 2)
    bitmap := 0
    DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "Ptr", hBitmap, "Ptr", 0, "Ptr*", &bitmap)
    encoder := Buffer(16)
    DllCall("ole32\CLSIDFromString", "WStr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "Ptr", encoder)
    DirCreate(A_ScriptDir "\artifacts")
    path := A_ScriptDir "\artifacts\" name ".png"
    status := DllCall("gdiplus\GdipSaveImageToFile", "Ptr", bitmap, "WStr", path, "Ptr", encoder, "Ptr", 0)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", bitmap)
    DllCall("SelectObject", "Ptr", memory, "Ptr", previous)
    DllCall("DeleteObject", "Ptr", hBitmap)
    DllCall("DeleteDC", "Ptr", memory)
    DllCall("ReleaseDC", "Ptr", hwnd, "Ptr", dc)
    if status
        throw Error("Preview capture failed")
}
