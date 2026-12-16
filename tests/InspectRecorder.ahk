#Requires AutoHotkey v2.0
DetectHiddenWindows(true)
for hwnd in WinGetList("ahk_pid " A_Args[1]) {
    if WinGetTitle(hwnd) = "Diamond Replay"
        FileAppend(WinGetText(hwnd) "`n", "*")
}
ExitApp()
