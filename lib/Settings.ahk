#Requires AutoHotkey v2.0

; Settings live in the original overlay HWND. Only its bounds and visible
; controls change, so opening and closing stay anchored to the user's panel.
class ReplaySettings {
    __New(overlay) {
        this.overlay := overlay, this.app := overlay.app, this.window := overlay.window
        this.controls := [], this.buttons := Map(), this.animating := false
        this.hotkeyFields := Map()
        this.fieldBrush := DllCall("CreateSolidBrush", "UInt", 0x4B3825, "Ptr")
        this.fieldPaintCallback := CallbackCreate(ObjBindMethod(this, "PaintHotkey"), , 6)
        this.motionCallback := ObjBindMethod(this, "AnimateFrame")
        this.background := this.Add("Picture", "x0 y0 w420 h600 +0xE", "")
        this.backgroundBitmap := overlay.painter.SettingsBackground()
        SendMessage(0x172, 0, this.backgroundBitmap, this.background.Hwnd)
        this.Text("x78 y22 w245 h30", "Settings", "s19 Bold cE7F1FA")
        this.Text("x79 y56 w270 h18", "Make the rhythm yours.", "s9 Norm c91A7BC")
        this.closeButton := this.Button("x366 y22 w30 h30", Chr(0x00D7), (*) => this.Cancel())
        this.Text("x26 y94 w360 h18", "PLAYBACK & APPEARANCE", "s8 Bold c8BE8BE")

        this.Text("x32 y132 w260 h21 Background182534", "Wait between playbacks", "s10 Norm cE2EDF7")
        this.Text("x32 y155 w260 h17 Background182534", "Minutes after each run  /  always +/-10%", "s8 c91A7BC")
        this.minutes := this.Field("Edit", "x308 y135 w76 h28 Number Center", this.app.config.minutes)
        this.Text("x32 y197 w260 h21 Background182534", "Overlay opacity", "s10 cE2EDF7")
        this.Text("x32 y220 w260 h17 Background182534", "20-100%  /  settings stay easy to read", "s8 c91A7BC")
        this.opacity := this.Field("Edit", "x308 y200 w76 h28 Number Center", this.app.config.opacity)
        this.Text("x32 y262 w260 h21 Background182534", "Move mouse to stop", "s10 cE2EDF7")
        this.Text("x32 y285 w260 h17 Background182534", "0.5-10 seconds  /  only during playback", "s8 c91A7BC")
        this.shake := this.Field("Edit", "x308 y265 w76 h28 Center", this.app.config.shakeSeconds)

        this.Text("x26 y332 w360 h18", "KEYBOARD SHORTCUTS", "s8 Bold c8BE8BE")
        this.Text("x32 y371 w200 h22 Background182534", "Record / cancel take", "s10 Norm cE2EDF7")
        this.record := this.Field("Hotkey", "x242 y365 w142 h28", this.app.config.recordKey)
        this.Text("x32 y415 w200 h22 Background182534", "Start playback", "s10 cE2EDF7")
        this.play := this.Field("Hotkey", "x242 y409 w142 h28", this.app.config.playKey)
        this.Text("x32 y459 w200 h22 Background182534", "Stop immediately", "s10 cE2EDF7")
        this.stop := this.Field("Hotkey", "x242 y453 w142 h28", this.app.config.stopKey)

        this.message := this.Text("x24 y501 w372 h34", "Playback is stopped while you adjust settings.`nSave to apply your changes.", "s8 c91A7BC")
        this.defaultsButton := this.Button("x24 y548 w90 h32", "Defaults", (*) => this.Reset())
        this.cancelButton := this.Button("x208 y548 w80 h32", "Cancel", (*) => this.Cancel())
        this.saveButton := this.Button("x298 y548 w98 h32 Default", "Save", (*) => this.Save(), true)
    }
    Add(kind, options, value) {
        control := this.window.Add(kind, "Hidden " options, value)
        this.controls.Push(control)
        return control
    }
    Text(options, value, font) {
        this.window.SetFont(font, "Segoe UI")
        return this.Add("Text", options, value)
    }
    Field(kind, options, value) {
        this.window.SetFont("s10 Norm cE7F1FA", "Segoe UI")
        control := this.Add(kind, options " -Theme -E0x200" (kind = "Edit" ? " Background25384B" : ""), value)
        if kind = "Hotkey" {
            this.hotkeyFields[control.Hwnd] := control
            WinSetStyle("-0x800000", control.Hwnd)
            WinSetExStyle("-0x200", control.Hwnd)
            DllCall("SetWindowPos", "Ptr", control.Hwnd, "Ptr", 0, "Int", 0, "Int", 0,
                "Int", 0, "Int", 0, "UInt", 0x37)
            DllCall("comctl32\SetWindowSubclass", "Ptr", control.Hwnd, "Ptr", this.fieldPaintCallback, "UPtr", 1, "UPtr", 0)
        }
        return control
    }
    PaintHotkey(hwnd, msg, wParam, lParam, subclassId, reference) {
        if msg = 0xF || msg = 0x318 || msg = 0x317 {
            paintBuffer := Buffer(80, 0), clientRect := Buffer(16, 0)
            dc := msg = 0xF ? DllCall("BeginPaint", "Ptr", hwnd, "Ptr", paintBuffer, "Ptr") : wParam
            DllCall("GetClientRect", "Ptr", hwnd, "Ptr", clientRect)
            if this.buttons.Has(hwnd) {
                this.DrawButton(dc, hwnd, clientRect)
                if msg = 0xF
                    DllCall("EndPaint", "Ptr", hwnd, "Ptr", paintBuffer)
                return 0
            }
            DllCall("FillRect", "Ptr", dc, "Ptr", clientRect, "Ptr", this.fieldBrush)
            fontHandle := SendMessage(0x31, 0, 0, hwnd)
            oldFont := DllCall("SelectObject", "Ptr", dc, "Ptr", fontHandle, "Ptr")
            DllCall("SetBkMode", "Ptr", dc, "Int", 1)
            DllCall("SetTextColor", "Ptr", dc, "UInt", 0xFAF1E7)
            if DllCall("GetFocus", "Ptr") = hwnd {
                DllCall("DrawFocusRect", "Ptr", dc, "Ptr", clientRect)
                DllCall("HideCaret", "Ptr", hwnd)
            }
            NumPut("Int", 8, clientRect)
            fieldValue := this.hotkeyFields[hwnd].Value
            DllCall("DrawTextW", "Ptr", dc, "WStr", fieldValue ? HotkeyLabel(fieldValue) : "Press shortcut",
                "Int", -1, "Ptr", clientRect, "UInt", 0x24)
            DllCall("SelectObject", "Ptr", dc, "Ptr", oldFont)
            if msg = 0xF
                DllCall("EndPaint", "Ptr", hwnd, "Ptr", paintBuffer)
            return 0
        }
        result := DllCall("comctl32\DefSubclassProc", "Ptr", hwnd, "UInt", msg, "UPtr", wParam, "Ptr", lParam, "Ptr")
        if msg = 7 || msg = 8 || msg = 0x100 || msg = 0x101 || msg = 0x104 || msg = 0x105 || msg = 0x401 || msg = 0xF3
            DllCall("InvalidateRect", "Ptr", hwnd, "Ptr", 0, "Int", false)
        return result
    }
    Button(options, label, callback, primary := false) {
        this.window.SetFont("s9 Norm cE7F1FA", "Segoe UI")
        control := this.Add("Button", options " -Theme", label)
        this.buttons[control.Hwnd] := {control: control, primary: primary}
        DllCall("comctl32\SetWindowSubclass", "Ptr", control.Hwnd, "Ptr", this.fieldPaintCallback, "UPtr", 1, "UPtr", 0)
        control.OnEvent("Click", callback)
        return control
    }
    DrawButton(dc, buttonHwnd, clientRect) {
        entry := this.buttons[buttonHwnd]
        buttonWidth := NumGet(clientRect, 8, "Int"), buttonHeight := NumGet(clientRect, 12, "Int")
        state := SendMessage(0xF2, 0, 0, buttonHwnd), pressed := state & 4
        g := 0
        DllCall("gdiplus\GdipCreateFromHDC", "Ptr", dc, "Ptr*", &g)
        DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", g, "Int", 4)
        DllCall("gdiplus\GdipGraphicsClear", "Ptr", g, "UInt", 0xFF101824)
        color := entry.primary ? (pressed ? 0xFF48BD8A : 0xFF83EABB) : (pressed ? 0xFF344C61 : 0xFF243448)
        if state & 8
            this.overlay.painter.RoundRect(g, 0xFFBDF9DF, 0, 0, buttonWidth, buttonHeight, 8)
        this.overlay.painter.RoundRect(g, color, 1, 1, buttonWidth-2, buttonHeight-2, 7)
        DllCall("gdiplus\GdipDeleteGraphics", "Ptr", g)
        fontHandle := SendMessage(0x31, 0, 0, entry.control.Hwnd)
        oldFont := DllCall("SelectObject", "Ptr", dc, "Ptr", fontHandle, "Ptr")
        DllCall("SetBkMode", "Ptr", dc, "Int", 1)
        DllCall("SetTextColor", "Ptr", dc, "UInt", entry.primary ? 0x243010 : 0xFAF1E7)
        DllCall("DrawTextW", "Ptr", dc, "WStr", entry.control.Text, "Int", -1,
            "Ptr", clientRect, "UInt", 0x25)
        DllCall("SelectObject", "Ptr", dc, "Ptr", oldFont)
        return true
    }
    Open() {
        this.app.settingsWindow := this.window
        ; Let the shortcut fields receive even the currently assigned keys.
        ; Playback is already stopped; restore global bindings on collapse.
        for boundKey in this.app.bindings
            Hotkey(boundKey, "Off")
        this.minutes.Value := this.app.config.minutes
        this.opacity.Value := this.app.config.opacity
        this.shake.Value := this.app.config.shakeSeconds
        this.record.Value := this.app.config.recordKey
        this.play.Value := this.app.config.playKey
        this.stop.Value := this.app.config.stopKey
        this.message.SetFont("c91A7BC")
        this.message.Text := "Playback is stopped while you adjust settings.`nSave to apply your changes."
        this.window.GetPos(&x, &y, &w, &h)
        this.compact := {x:x, y:y, w:w, h:h}
        ; Expand into the work area of the monitor containing the diamond.
        MonitorGetWorkArea(, &left, &top, &right, &bottom)
        Loop MonitorGetCount() {
            MonitorGet(A_Index, &ml, &mt, &mr, &mb)
            if x+100 >= ml && x+100 < mr && y+100 >= mt && y+100 < mb {
                MonitorGetWorkArea(A_Index, &left, &top, &right, &bottom)
                break
            }
        }
        targetX := x+420 <= right ? x : x+200-420
        targetY := y+600 <= bottom ? y : y+200-600
        this.expanded := {x:Max(left, Min(targetX, right-420)), y:Max(top, Min(targetY, bottom-600)), w:420, h:600}
        WinSetExStyle("-0x08000000", this.window)
        WinActivate(this.window)
        this.Animate(true)
    }
    Animate(opening) {
        SetTimer(this.motionCallback, 0)
        this.opening := opening, this.animating := true
        this.window.GetPos(&x, &y, &w, &h)
        this.from := {x:x, y:y, w:w, h:h}
        this.to := opening ? this.expanded : this.compact
        this.fromAlpha := WinGetTransparent(this.window)
        this.toAlpha := Round((opening ? Max(94, this.app.config.opacity) : this.app.config.opacity)*255/100)
        for control in this.overlay.mainControls
            control.Visible := false
        for control in this.controls
            control.Visible := false
        this.overlay.picture.Visible := true
        this.started := WindowsMouse.Now()
        this.duration := opening ? 340 : 260
        this.AnimateFrame()
        SetTimer(this.motionCallback, 10)
    }
    AnimateFrame() {
        t := Min(1, (WindowsMouse.Now()-this.started)/this.duration)
        ; Width unfolds first, followed by height: a soft genie-like stretch.
        wide := 1-(1-t)**4
        tall := t*t*(3-2*t)
        if !this.opening
            wide := tall, tall := 1-(1-t)**3
        x := Round(this.from.x+(this.to.x-this.from.x)*wide)
        y := Round(this.from.y+(this.to.y-this.from.y)*tall)
        w := Round(this.from.w+(this.to.w-this.from.w)*wide)
        h := Round(this.from.h+(this.to.h-this.from.h)*tall)
        this.window.Move(x, y, w, h)
        region := DllCall("CreateRoundRectRgn", "Int", 0, "Int", 0, "Int", w+1, "Int", h+1,
            "Int", Round(20+20*(w-200)/220), "Int", Round(20+20*(w-200)/220), "Ptr")
        if !DllCall("SetWindowRgn", "Ptr", this.window.Hwnd, "Ptr", region, "Int", true)
            DllCall("DeleteObject", "Ptr", region)
        this.overlay.picture.Move(Round((w-144)/2), Round((h-62)/2))
        WinSetTransparent(Round(this.fromAlpha+(this.toAlpha-this.fromAlpha)*tall), this.window)
        if t < 1
            return
        SetTimer(this.motionCallback, 0)
        this.animating := false
        this.overlay.picture.Move(28, 26)
        this.overlay.picture.Visible := false
        if this.opening {
            for control in this.controls
                control.Visible := true
            this.minutes.Focus()
        } else {
            this.app.settingsWindow := 0
            this.app.BindKeys()
            WinSetExStyle("-0x08000000", this.window)
            for control in this.overlay.mainControls
                control.Visible := true
            this.overlay.Update()
        }
        DllCall("RedrawWindow", "Ptr", this.window.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x185)
    }
    Cancel(*) {
        if !this.app.settingsWindow || (this.animating && !this.opening)
            return
        this.Animate(false)
    }
    Reset() {
        this.minutes.Value := 2, this.opacity.Value := 50, this.shake.Value := 0.5
        this.record.Value := "^a", this.play.Value := "^s", this.stop.Value := "F7"
        this.message.SetFont("c91A7BC")
        this.message.Text := "Defaults restored in this form.`nSave to apply them, or Cancel to keep your settings."
    }
    Invalid(message, control) {
        this.message.SetFont("cFF9CAD")
        this.message.Text := message
        control.Focus()
    }
    Save() {
        if this.animating
            return
        for field in [[this.minutes,1,59,"Wait must be a whole number from 1 to 59 minutes."],
                      [this.opacity,20,100,"Opacity must be a whole number from 20 to 100%."]] {
            if !IsInteger(field[1].Value) || field[1].Value < field[2] || field[1].Value > field[3] {
                this.Invalid(field[4], field[1])
                return
            }
        }
        if !IsNumber(this.shake.Value) || this.shake.Value < 0.5 || this.shake.Value > 10 {
            this.Invalid("Movement time must be from 0.5 to 10 seconds.", this.shake)
            return
        }
        keys := [this.record.Value, this.play.Value, this.stop.Value]
        for shortcut in keys {
            if StrLower(shortcut) = "^q" {
                this.Invalid("Ctrl + Q is reserved for the screen calculator.", this.record)
                return
            }
        }
        if !keys[1] || !keys[2] || !keys[3] || StrLower(keys[1]) = StrLower(keys[2])
            || StrLower(keys[1]) = StrLower(keys[3]) || StrLower(keys[2]) = StrLower(keys[3]) {
            this.Invalid("Choose three different, non-empty shortcuts.", this.record)
            return
        }
        oldKeys := [this.app.config.recordKey, this.app.config.playKey, this.app.config.stopKey]
        this.app.config.recordKey := keys[1], this.app.config.playKey := keys[2], this.app.config.stopKey := keys[3]
        try this.app.BindKeys()
        catch as err {
            this.app.config.recordKey := oldKeys[1], this.app.config.playKey := oldKeys[2], this.app.config.stopKey := oldKeys[3]
            this.app.BindKeys()
            this.Invalid(err.Message, this.record)
            return
        }
        this.app.config.minutes := Integer(this.minutes.Value)
        this.app.config.opacity := Integer(this.opacity.Value)
        this.app.config.shakeSeconds := Float(this.shake.Value)
        this.app.gesture.threshold := this.app.config.shakeSeconds*1000
        this.app.SaveConfig()
        this.app.Notify("Settings saved")
        this.Cancel()
    }
    Dispose() {
        SetTimer(this.motionCallback, 0)
        for fieldHwnd in this.hotkeyFields
            DllCall("comctl32\RemoveWindowSubclass", "Ptr", fieldHwnd, "Ptr", this.fieldPaintCallback, "UPtr", 1)
        for buttonHwnd in this.buttons
            DllCall("comctl32\RemoveWindowSubclass", "Ptr", buttonHwnd, "Ptr", this.fieldPaintCallback, "UPtr", 1)
        CallbackFree(this.fieldPaintCallback)
        DllCall("DeleteObject", "Ptr", this.fieldBrush)
        oldBitmap := SendMessage(0x172, 0, 0, this.background.Hwnd)
        if oldBitmap
            DllCall("DeleteObject", "Ptr", oldBitmap)
    }
}
