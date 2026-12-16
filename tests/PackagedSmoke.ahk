#Requires AutoHotkey v2.0
#Warn All, StdOut
try DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")

processId := 0
try {
    Run('"' A_Args[1] '" --test', , "Hide", &processId)
    hwnd := WinWait("Diamond Replay ahk_pid " processId,,5)
    if !hwnd
        throw Error("Packaged overlay did not appear")
    Sleep(2000)
    for candidate in WinGetList("ahk_pid " processId) {
        if WinGetClass(candidate) = "#32770"
            throw Error("Packaged application displayed an error: " WinGetText(candidate))
    }
    if WinGetTransparent(hwnd) != 128
        throw Error("Packaged app did not start at default opacity")
    fixtureWindow := Gui("+AlwaysOnTop -DPIScale", "Packaged OCR test")
    fixtureWindow.BackColor := "FFFFFF"
    fixtureWindow.SetFont("s26 c000000", "Segoe UI")
    fixtureWindow.AddText("x20 y20 w250 h60", "432K")
    fixtureWindow.Show("w290 h100")
    Sleep(200)
    fixtureWindow.GetClientPos(&fixtureX, &fixtureY)
    calculatorControl := 0
    for candidateControl in WinGetControlsHwnd(hwnd) {
        if ControlGetText(candidateControl) = "Ctrl + Q: read one number"
            calculatorControl := candidateControl
    }
    if !calculatorControl
        throw Error("Packaged calculator control is missing")
    ControlClick(calculatorControl)
    selector := WinWait("Select a number ahk_pid " processId,,5)
    if !selector
        throw Error("Packaged selection overlay did not appear")
    WinGetClientPos(&selectorX,&selectorY,,,selector)
    cropX := fixtureX+15-selectorX, cropY := fixtureY+15-selectorY
    SendMessage(0x201,1,((cropY & 0xFFFF)<<16)|(cropX & 0xFFFF),,selector)
    SendMessage(0x202,0,(((cropY+70) & 0xFFFF)<<16)|((cropX+265) & 0xFFFF),,selector)
    resultWindow := WinWait("Number calculator ahk_pid " processId,,20)
    if !resultWindow || !InStr(WinGetText(resultWindow),"432,000")
        throw Error("Packaged offline OCR did not return 432,000")
    fixtureWindow.Destroy()
    WinClose(hwnd)
    if ProcessWaitClose(processId,5)
        throw Error("Packaged application did not close normally")
    FileAppend("PASS: packaged executable opens stopped, captures a selection, runs embedded offline OCR, calculates a total and closes cleanly.`n", "*")
    ExitApp(0)
} catch as failure {
    if processId && ProcessExist(processId)
        ProcessClose(processId)
    FileAppend("FAIL: " failure.Message "`n", "*")
    ExitApp(1)
}
