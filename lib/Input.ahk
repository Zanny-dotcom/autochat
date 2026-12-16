#Requires AutoHotkey v2.0

; Physical key state is independent of window focus and of the logical Ctrl-up
; sent while recording. Never store key text or a history of keyboard input.
class PhysicalKeyboard {
    __New() {
        this.down := Map()
        this.suppressedVk := 0
        this.hook := 0
        Loop 254
            this.down[A_Index] := !!(DllCall("GetAsyncKeyState", "Int", A_Index, "Short") & 0x8000)
        this.callback := CallbackCreate(ObjBindMethod(this, "Handle"), "", 3)
        this.Rehook()
    }
    Rehook() {
        if this.hook
            DllCall("UnhookWindowsHookEx", "Ptr", this.hook)
        ; Install after AHK's hotkeys so the physical state is seen before a
        ; consumed shortcut or autorepeat can be swallowed by another handler.
        this.hook := DllCall("SetWindowsHookExW", "Int", 13, "Ptr", this.callback,
            "Ptr", DllCall("GetModuleHandleW", "Ptr", 0, "Ptr"), "UInt", 0, "Ptr")
        if !this.hook
            throw OSError(A_LastError, "Physical keyboard monitoring could not start")
    }
    Handle(code, message, data) {
        if code >= 0 {
            if this.Observe(NumGet(data, 0, "UInt"), NumGet(data, 4, "UInt"), NumGet(data, 8, "UInt"))
                return 1
        }
        return DllCall("CallNextHookEx", "Ptr", this.hook, "Int", code,
            "UPtr", message, "Ptr", data, "Ptr")
    }
    Observe(vk, scanCode, flags) {
        ; Our synthetic Ctrl-up and application-injected releases must not end
        ; a physical hold. Only hardware transitions change this state.
        if flags & 0x10
            return false
        if vk = 0x10
            vk := scanCode = 0x36 ? 0xA1 : 0xA0
        else if vk = 0x11
            vk := flags & 1 ? 0xA3 : 0xA2
        else if vk = 0x12
            vk := flags & 1 ? 0xA5 : 0xA4
        released := !!(flags & 0x80)
        this.down[vk] := !released
        if vk = this.suppressedVk {
            if !released
                return true
            this.suppressedVk := 0
            ; Forward the real key-up so AHK also clears its own hook state.
        }
        return false
    }
    Held(key) {
        vk := GetKeyVK(key)
        if vk = 0x10
            return this.down[0xA0] || this.down[0xA1]
        if vk = 0x11
            return this.down[0xA2] || this.down[0xA3]
        if vk = 0x12
            return this.down[0xA4] || this.down[0xA5]
        ; Mouse buttons belong to the mouse hook, not the keyboard hook.
        if vk <= 6
            return GetKeyState(key, "P")
        return this.down.Has(vk) && this.down[vk]
    }
    SuppressRepeats(key) => this.suppressedVk := GetKeyVK(key)
    ClearSuppression() => this.suppressedVk := 0
    Close() {
        if this.hook {
            DllCall("UnhookWindowsHookEx", "Ptr", this.hook)
            this.hook := 0
        }
        if this.callback {
            CallbackFree(this.callback)
            this.callback := 0
        }
    }
}

class WindowsMouse {
    static Marker := 0x444D4E44
    __New() {
        this.lastX := -999999
        this.lastY := -999999
    }
    static Now() {
        static frequency := 0
        if !frequency
            DllCall("QueryPerformanceFrequency", "Int64*", &frequency)
        value := 0
        DllCall("QueryPerformanceCounter", "Int64*", &value)
        return value*1000/frequency
    }
    static Position() {
        p := Buffer(8)
        DllCall("GetCursorPos", "Ptr", p)
        return {x: NumGet(p, 0, "Int"), y: NumGet(p, 4, "Int")}
    }
    static Bounds() => {left: SysGet(76), top: SysGet(77),
        right: SysGet(76)+SysGet(78)-1, bottom: SysGet(77)+SysGet(79)-1}
    Move(x, y) {
        x := Round(x), y := Round(y)
        if x = this.lastX && y = this.lastY
            return
        b := WindowsMouse.Bounds()
        nx := Round((x-b.left)*65535/Max(1, b.right-b.left))
        ny := Round((y-b.top)*65535/Max(1, b.bottom-b.top))
        this.Send(0x0001 | 0x8000 | 0x4000, nx, ny)
        this.lastX := x, this.lastY := y
    }
    Button(button, down) {
        flags := button = "L" ? (down ? 0x0002 : 0x0004) : (down ? 0x0008 : 0x0010)
        this.Send(flags)
    }
    Send(flags, x := 0, y := 0) {
        size := A_PtrSize = 8 ? 40 : 28
        offset := A_PtrSize = 8 ? 8 : 4
        data := Buffer(size, 0)
        NumPut("UInt", 0, data)
        NumPut("Int", x, "Int", y, "UInt", 0, "UInt", flags, "UInt", 0, data, offset)
        NumPut("UPtr", WindowsMouse.Marker, data, offset+(A_PtrSize = 8 ? 24 : 20))
        if DllCall("SendInput", "UInt", 1, "Ptr", data, "Int", size, "UInt") != 1
            throw Error("Windows could not send mouse input. Check that the target app uses the same permission level.")
    }
}

class MouseMonitor {
    __New(app) {
        this.app := app
        this.callback := CallbackCreate(ObjBindMethod(this, "Handle"), "", 3)
        this.hook := DllCall("SetWindowsHookExW", "Int", 14, "Ptr", this.callback,
            "Ptr", DllCall("GetModuleHandleW", "Ptr", 0, "Ptr"), "UInt", 0, "Ptr")
        if !this.hook
            throw OSError(A_LastError, "Mouse monitoring could not start")
    }
    Handle(code, message, data) {
        if code >= 0 {
            flags := NumGet(data, 12, "UInt")
            marker := NumGet(data, A_PtrSize = 8 ? 24 : 20, "UPtr")
            ; Mouse utilities and remote/virtual devices can legitimately deliver
            ; injected clicks. During capture, exclude only our tagged playback.
            ; The movement-stop gesture still uses strictly physical input.
            if this.AcceptEvent(flags, marker) {
                x := NumGet(data, 0, "Int"), y := NumGet(data, 4, "Int")
                if this.Observe(message, x, y, WindowsMouse.Now())
                    return 1
            }
        }
        return DllCall("CallNextHookEx", "Ptr", this.hook, "Int", code,
            "UPtr", message, "Ptr", data, "Ptr")
    }
    AcceptEvent(flags, marker) {
        if marker = WindowsMouse.Marker
            return false
        return this.app.mode = "recording" || !(flags & 1)
    }
    Observe(message, x, y, now) {
        app := this.app
        if app.mode = "recording" {
            elapsed := now-app.recordStarted
            switch message {
                case 0x200: app.recording.Add(elapsed, x, y)
                case 0x201: app.recording.Add(elapsed, x, y, "d", "L")
                case 0x202: app.recording.Add(elapsed, x, y, "u", "L")
                case 0x204: app.recording.Add(elapsed, x, y, "d", "R")
                case 0x205: app.recording.Add(elapsed, x, y, "u", "R")
            }
        } else if app.enabled && app.mode = "playing" {
            if message = 0x200 {
                position := WindowsMouse.Position()
                if (x != position.x || y != position.y) && app.gesture.Feed(now)
                    app.stopRequested := true
            }
            ; Retain cursor control and protect held drags during playback.
            return true
        }
        return false
    }
    Close() {
        if this.hook {
            DllCall("UnhookWindowsHookEx", "Ptr", this.hook)
            this.hook := 0
        }
        if this.callback {
            CallbackFree(this.callback)
            this.callback := 0
        }
    }
}
