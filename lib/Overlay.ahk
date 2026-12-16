#Requires AutoHotkey v2.0

class DiamondPainter {
    __New() {
        this.token := 0
        this.module := DllCall("LoadLibraryW", "Str", "gdiplus", "Ptr")
        startup := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
        NumPut("UInt", 1, startup)
        token := 0
        if DllCall("gdiplus\GdiplusStartup", "UPtr*", &token, "Ptr", startup, "Ptr", 0)
            throw Error("The diamond display could not start.")
        this.token := token
    }
    Polygon(g, color, points) {
        pointBuffer := Buffer(points.Length*8)
        for i, p in points
            NumPut("Float", p[1], "Float", p[2], pointBuffer, (i-1)*8)
        brush := 0
        DllCall("gdiplus\GdipCreateSolidFill", "UInt", color, "Ptr*", &brush)
        DllCall("gdiplus\GdipFillPolygon", "Ptr", g, "Ptr", brush,
            "Ptr", pointBuffer, "Int", points.Length, "Int", 0)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
    }
    Line(g, color, width, x1, y1, x2, y2) {
        pen := 0
        DllCall("gdiplus\GdipCreatePen1", "UInt", color, "Float", width, "Int", 2, "Ptr*", &pen)
        DllCall("gdiplus\GdipDrawLine", "Ptr", g, "Ptr", pen,
            "Float", x1, "Float", y1, "Float", x2, "Float", y2)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
    }
    RoundRect(g, color, x, y, w, h, radius := 14) {
        path := 0, brush := 0, diameter := radius*2
        DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &path)
        for arc in [[x,y,180],[x+w-diameter,y,270],[x+w-diameter,y+h-diameter,0],[x,y+h-diameter,90]]
            DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", arc[1], "Float", arc[2],
                "Float", diameter, "Float", diameter, "Float", arc[3], "Float", 90)
        DllCall("gdiplus\GdipClosePathFigure", "Ptr", path)
        DllCall("gdiplus\GdipCreateSolidFill", "UInt", color, "Ptr*", &brush)
        DllCall("gdiplus\GdipFillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
        DllCall("gdiplus\GdipDeletePath", "Ptr", path)
    }
    SettingsBackground() {
        bitmap := 0, g := 0, result := 0
        DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", 420, "Int", 600,
            "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &bitmap)
        DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bitmap, "Ptr*", &g)
        DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", g, "Int", 4)
        DllCall("gdiplus\GdipGraphicsClear", "Ptr", g, "UInt", 0xFF101824)
        this.RoundRect(g, 0xFF293C4B, 0, 0, 420, 600, 20)
        this.RoundRect(g, 0xFF101824, 1, 1, 418, 598, 19)
        this.RoundRect(g, 0xFF1C3B36, 24, 24, 40, 40, 12)
        this.Polygon(g, 0xFF67EAB1, [[44,31],[56,44],[44,57],[32,44]])
        this.Polygon(g, 0xFFC5FFE4, [[44,31],[44,44],[32,44]])
        this.RoundRect(g, 0xFF182534, 16, 118, 388, 196, 14)
        this.RoundRect(g, 0xFF182534, 16, 356, 388, 132, 14)
        for y in [183,248]
            this.Line(g, 0xFF263747, 1, 32, y, 388, y)
        for y in [400,444]
            this.Line(g, 0xFF263747, 1, 32, y, 388, y)
        DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "Ptr", bitmap, "Ptr*", &result, "UInt", 0xFF101824)
        DllCall("gdiplus\GdipDeleteGraphics", "Ptr", g)
        DllCall("gdiplus\GdipDisposeImage", "Ptr", bitmap)
        return result
    }
    Render(mode, phase) {
        bitmap := 0, g := 0, result := 0
        DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", 144, "Int", 62,
            "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &bitmap)
        DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bitmap, "Ptr*", &g)
        DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", g, "Int", 4)
        DllCall("gdiplus\GdipGraphicsClear", "Ptr", g, "UInt", 0xFF101824)
        transform := 0
        DllCall("gdiplus\GdipCreateMatrix2", "Float", 0.62, "Float", 0, "Float", 0,
            "Float", 0.62, "Float", 27.36, "Float", 2, "Ptr*", &transform)
        DllCall("gdiplus\GdipSetWorldTransform", "Ptr", g, "Ptr", transform)
        DllCall("gdiplus\GdipDeleteMatrix", "Ptr", transform)
        running := mode = "playing" || mode = "waiting" || mode = "arming" || mode = "preparing"
        recording := mode = "recording"
        rgb := running ? 0x36FF98 : recording ? 0xFFBE46 : 0xFF4A68
        outline := running ? 0xFF075734 : recording ? 0xFF68421B : 0xFF671E34
        light := running ? 0xFFBDFFDC : recording ? 0xFFFFE7B3 : 0xFFFFBDCA
        pulse := 0.5+0.5*Sin(phase)
        Loop 9 {
            radius := 45-A_Index
            alpha := Round(4+A_Index*1.6+pulse*3)
            this.Polygon(g, (alpha << 24) | rgb,
                [[72,47-radius],[72+radius*0.88,47],[72,47+radius],[72-radius*0.88,47]])
        }
        this.Polygon(g, outline, [[72,9],[106,47],[72,85],[38,47]])
        this.Polygon(g, 0xFF000000 | rgb, [[72,15],[100,47],[72,79],[44,47]])
        this.Polygon(g, light, [[72,15],[72,47],[44,47]])
        this.Polygon(g, (0x88000000 | rgb), [[72,47],[100,47],[72,79]])
        this.Line(g, 0x99FFFFFF, 1.1, 72, 16, 99, 47)
        this.Line(g, 0x66FFFFFF, 1, 45, 47, 99, 47)
        this.Line(g, 0x66FFFFFF, 1, 72, 16, 72, 78)
        if running {
            Loop 8 {
                angle := A_Index*2.39996
                life := Mod(phase*0.35+A_Index*0.127, 1)
                radius := 32+life*30
                x := 72+Cos(angle)*radius, y := 47+Sin(angle)*radius*0.68
                alpha := Round(230*Sin(life*3.14159265))
                size := 1.4+2.6*(1-life)
                color := (alpha << 24) | 0xB9FFD7
                this.Line(g, color, 1.3, x-size, y, x+size, y)
                this.Line(g, color, 1.3, x, y-size, x, y+size)
            }
        }
        DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "Ptr", bitmap, "Ptr*", &result, "UInt", 0xFF101824)
        DllCall("gdiplus\GdipDeleteGraphics", "Ptr", g)
        DllCall("gdiplus\GdipDisposeImage", "Ptr", bitmap)
        return result
    }
    Close() {
        if this.token {
            DllCall("gdiplus\GdiplusShutdown", "UPtr", this.token)
            this.token := 0
        }
        if this.module {
            DllCall("FreeLibrary", "Ptr", this.module)
            this.module := 0
        }
    }
}

class ReplayOverlay {
    __New(app) {
        this.app := app
        this.painter := DiamondPainter()
        this.bitmap := 0
        this.phase := 0.0
        this.passThrough := false
        this.settingsView := 0
        this.window := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale", "Diamond Replay")
        this.window.BackColor := "101824"
        this.window.MarginX := 0, this.window.MarginY := 0
        this.window.SetFont("s9 cDDE8F5", "Segoe UI")
        this.window.SetFont("s8 Bold cA9BAD0", "Segoe UI")
        title := this.window.AddText("x14 y12 w150 h20 +0x100", "DIAMOND REPLAY")
        title.OnEvent("Click", ObjBindMethod(this, "Drag"))
        this.window.SetFont("s16 Norm c8FA9BC", "Segoe UI Symbol")
        this.gear := this.window.AddText("x167 y5 w27 h29 Center +0x100", Chr(0x2699))
        this.gear.OnEvent("Click", (*) => app.OpenSettings())
        this.picture := this.window.AddPicture("x28 y26 w144 h62 +0xE", "")
        this.picture.OnEvent("Click", ObjBindMethod(this, "Drag"))
        this.window.SetFont("s10 Bold cFF7287", "Segoe UI")
        this.status := this.window.AddText("x10 y87 w180 h21 Center", "STOPPED")
        this.window.SetFont("s8 Norm cA9BAD0", "Segoe UI")
        this.detail := this.window.AddText("x6 y109 w188 h16 Center", "Press Ctrl + A to record")
        this.window.SetFont("s8 Bold c91F3C4", "Segoe UI")
        this.start := this.window.AddText("x12 y130 w84 h22 Center +0x100 +0x200 Background1C3B36", "START")
        this.window.SetFont("cFF9CAD")
        this.stop := this.window.AddText("x104 y130 w84 h22 Center +0x100 +0x200 Background352432", "STOP")
        this.start.OnEvent("Click", (*) => app.ArmPlayback())
        this.stop.OnEvent("Click", (*) => app.Stop())
        this.window.SetFont("s8 Norm c91A7BC", "Segoe UI")
        this.window.AddText("x12 y161 w47 h18", "MULT. " Chr(0x00D7))
        this.window.SetFont("s9 cE7F1FA")
        this.multiplier := this.window.AddEdit("x64 y157 w124 h23 -Theme -E0x200 Background25384B", app.config.multiplier)
        this.multiplierSaveCallback := ObjBindMethod(this, "SaveMultiplier")
        this.multiplier.OnEvent("Change", (*) => SetTimer(this.multiplierSaveCallback, -500))
        this.window.SetFont("s8 c91A7BC")
        this.calcHint := this.window.AddText("x6 y183 w188 h16 Center +0x100", "Ctrl + Q: read one number")
        this.calcHint.OnEvent("Click", (*) => app.calculator.Begin())
        this.window.OnEvent("ContextMenu", ObjBindMethod(this, "Menu"))
        this.window.OnEvent("Close", (*) => this.HandleClose())
        this.window.OnEvent("Escape", (*) => this.HandleEscape())
        this.mainControls := []
        for control in this.window
            this.mainControls.Push(control)
        x := app.config.x, y := app.config.y
        if x = "" || y = "" {
            MonitorGetWorkArea(, &left, &top, &right, &bottom)
            x := right-220, y := top+40
        }
        b := WindowsMouse.Bounds()
        x := ReplayMath.Clamp(x, b.left, b.right-199)
        y := ReplayMath.Clamp(y, b.top, b.bottom-199)
        this.window.Show("NA x" x " y" y " w200 h200")
        region := DllCall("CreateRoundRectRgn", "Int", 0, "Int", 0, "Int", 201, "Int", 201,
            "Int", 20, "Int", 20, "Ptr")
        DllCall("SetWindowRgn", "Ptr", this.window.Hwnd, "Ptr", region, "Int", true)
        this.SetOpacity(app.config.opacity)
        this.Update()
    }
    SetOpacity(percent) => WinSetTransparent(Round((this.app.settingsWindow ? Max(94, percent) : percent)*255/100), this.window)
    SaveMultiplier() {
        try NumberValue.Parse(this.multiplier.Value)
        catch {
            this.calcHint.Text := "Enter a valid multiplier"
            return
        }
        this.app.config.multiplier := this.multiplier.Value
        this.app.SaveConfig()
        this.calcHint.Text := "Ctrl + Q: read one number"
    }
    OpenSettings() {
        if !this.settingsView
            this.settingsView := ReplaySettings(this)
        this.settingsView.Open()
    }
    HandleClose() {
        if this.app.settingsWindow
            this.settingsView.Cancel()
        else
            this.app.Exit()
    }
    HandleEscape() {
        if this.app.settingsWindow
            this.settingsView.Cancel()
    }
    SetPassThrough(enabled) {
        if enabled = this.passThrough
            return
        this.passThrough := enabled
        WinSetExStyle(enabled ? "+0x20" : "-0x20", this.window)
    }
    Drag(*) {
        if this.app.mode = "recording" || this.app.mode = "playing" || this.app.settingsWindow
            return
        DllCall("ReleaseCapture")
        SendMessage(0xA1, 2, 0, , this.window)
        this.window.GetPos(&x, &y)
        this.app.config.x := x, this.app.config.y := y
        this.app.SaveConfig()
    }
    Menu(*) {
        if this.app.settingsWindow
            return
        contextMenu := Menu()
        contextMenu.Add("Settings...", (*) => this.app.OpenSettings())
        if !A_IsAdmin
            contextMenu.Add("Restart as administrator", (*) => this.app.RestartAsAdministrator())
        contextMenu.Add()
        contextMenu.Add("Start playback", (*) => this.app.ArmPlayback())
        contextMenu.Add("Stop", (*) => this.app.Stop())
        contextMenu.Add()
        contextMenu.Add("Reset overlay position", (*) => this.ResetPosition())
        contextMenu.Add("Exit", (*) => this.app.Exit())
        contextMenu.Show()
    }
    ResetPosition() {
        MonitorGetWorkArea(, &left, &top, &right, &bottom)
        this.window.Move(right-220, top+40)
        this.app.config.x := right-220, this.app.config.y := top+40
        this.app.SaveConfig()
    }
    Update() {
        app := this.app
        this.phase += 0.14
        bitmap := this.painter.Render(app.mode, this.phase)
        old := SendMessage(0x172, 0, bitmap, this.picture.Hwnd)
        if old
            DllCall("DeleteObject", "Ptr", old)
        this.bitmap := bitmap
        status := "STOPPED", detail := "Press " HotkeyLabel(app.config.recordKey) " to record", color := "FF7287"
        switch app.mode {
            case "recording":
                status := "RECORDING", color := "FFCE72"
                detail := Format("{} / {} clicks  /  {:.1f}s", app.recording.completedClicks, ReplayApp.RecordingClickLimit, (WindowsMouse.Now()-app.recordStarted)/1000)
            case "arming":
                status := "READY", color := "67FFAC", detail := "Release shortcut to play"
            case "preparing":
                status := "PREPARING", color := "67FFAC", detail := "Creating a fresh path"
            case "playing":
                status := "PLAYING", color := "67FFAC", detail := HotkeyLabel(app.config.stopKey) " / move mouse " app.config.shakeSeconds "s to stop"
            case "waiting":
                status := "RUNNING", color := "67FFAC"
                seconds := Max(0, Ceil((app.nextPlayback-WindowsMouse.Now())/1000))
                detail := Format("Next in {}:{:02}  /  {} min", Floor(seconds/60), Mod(seconds,60), app.config.minutes)
            default:
                if app.recording.Usable
                    detail := Format("{:.1f}s  /  {} clicks  /  {} min", app.recording.Duration/1000, app.recording.clicks, app.config.minutes)
        }
        if app.notice != "" && WindowsMouse.Now() < app.noticeUntil
            detail := app.notice
        if this.status.Text != status {
            this.status.Text := status
            this.status.SetFont("c" color)
        }
        if this.detail.Text != detail
            this.detail.Text := detail
        this.start.Enabled := app.recording.Usable && !app.enabled && app.mode != "recording"
    }
    Close() {
        SetTimer(this.multiplierSaveCallback, 0)
        if this.settingsView
            this.settingsView.Dispose()
        old := SendMessage(0x172, 0, 0, this.picture.Hwnd)
        if old
            DllCall("DeleteObject", "Ptr", old)
        this.window.Destroy()
        this.painter.Close()
    }
}

HotkeyLabel(key) {
    label := ""
    if InStr(key, "^")
        label .= "Ctrl + "
    if InStr(key, "!")
        label .= "Alt + "
    if InStr(key, "+")
        label .= "Shift + "
    if InStr(key, "#")
        label .= "Win + "
    return label StrUpper(RegExReplace(key, "[\^!+#<>$~*]"))
}
