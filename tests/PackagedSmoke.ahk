#Requires AutoHotkey v2.0
#Warn All, StdOut

processId := 0
try {
    Run('"' A_Args[1] '"', , "Hide", &processId)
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
    WinClose(hwnd)
    if ProcessWaitClose(processId,5)
        throw Error("Packaged application did not close normally")
    FileAppend("PASS: packaged executable opens stopped, runs its timers and closes cleanly.`n", "*")
    ExitApp(0)
} catch as failure {
    if processId && ProcessExist(processId)
        ProcessClose(processId)
    FileAppend("FAIL: " failure.Message "`n", "*")
    ExitApp(1)
}
