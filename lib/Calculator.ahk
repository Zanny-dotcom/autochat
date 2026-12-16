#Requires AutoHotkey v2.0

class NumberValue {
    static Parse(text) {
        value := StrUpper(Trim(text))
        value := RegExReplace(value, "\s+([KM])$", "$1")
        if !RegExMatch(value, "^(\d+(?:\.\d{1,6})?|\d{1,3}(?:,\d{3})+(?:\.\d{1,6})?)([KM]?)$", &match)
            throw ValueError("Enter one number, optionally ending in K or M.")
        amount := Float(StrReplace(match[1], ",")) * (match[2] = "K" ? 1000 : match[2] = "M" ? 1000000 : 1)
        if amount > 1000000000000
            throw ValueError("That number is too large.")
        return amount
    }
    static Product(quantity, multiplier) {
        result := quantity*multiplier
        if result > 9007199254740991
            throw ValueError("Total is too large to calculate accurately.")
        return result
    }
    static Display(amount) {
        text := RTrim(RTrim(Format("{:.6f}", amount), "0"), ".")
        parts := StrSplit(text, ".")
        wholeDigits := parts[1]
        wholeDigits := RegExReplace(wholeDigits, "\B(?=(\d{3})+(?!\d))", ",")
        return wholeDigits (parts.Length = 2 ? "." parts[2] : "")
    }
    static ReadOutput(text) {
        lines := StrSplit(Trim(text, "`r`n"), "`n", "`r")
        if !lines.Length || lines[1] != "OK"
            throw Error(lines.Length > 1 ? lines[2] : "The screen reader could not finish.")
        candidates := Map(), original := ""
        for index, line in lines {
            if index = 1 || Trim(line) = ""
                continue
            try value := this.Parse(line)
            catch
                throw ValueError("Unclear text. Select just one number, or enter it below.")
            candidates[this.Display(value)] := value
            original := Trim(line)
        }
        if candidates.Count != 1
            throw ValueError(candidates.Count ? "Different readings. Crop tighter, or enter the quantity below."
                : "No clear number found. Crop tighter, or enter the quantity below.")
        return original
    }
}

class ScreenNumberCalculator {
    __New(app) {
        this.app := app, this.state := "idle", this.resultWindow := 0
        this.selectionWindow := 0, this.selectionHwnd := 0, this.desktopBitmap := 0, this.desktopDC := 0
        this.processHandle := 0, this.jobDir := "", this.lastRaw := "", this.lastTotal := ""
        this.startPoint := 0, this.latch := false
        this.pollCallback := ObjBindMethod(this, "Poll")
        this.dragCallback := ObjBindMethod(this, "DrawSelection")
        this.downCallback := ObjBindMethod(this, "MouseDown")
        this.upCallback := ObjBindMethod(this, "MouseUp")
        this.cursorCallback := ObjBindMethod(this, "SetCursor")
        OnMessage(0x201, this.downCallback)
        OnMessage(0x202, this.upCallback)
        OnMessage(0x20, this.cursorCallback)
    }
    Busy => this.state != "idle"
    Begin(source := "") {
        if source != "" {
            if this.latch
                return
            this.latch := true
        }
        if this.Busy || this.app.settingsWindow
            return
        if this.app.mode = "recording" {
            this.app.Notify("Finish or cancel recording first")
            return
        }
        try {
            this.multiplier := NumberValue.Parse(this.app.overlay.multiplier.Value)
        } catch {
            this.app.Notify("Enter a valid multiplier")
            this.app.overlay.multiplier.Focus()
            return
        }
        this.app.config.multiplier := this.app.overlay.multiplier.Value
        this.app.SaveConfig()
        this.app.Stop()
        this.CloseResult()
        this.state := "selecting"
        try this.SelectArea()
        catch as err {
            this.Cancel()
            this.ShowResult("", err.Message)
        }
    }
    SelectArea() {
        this.app.overlay.window.Hide()
        Sleep(80)
        this.bounds := WindowsMouse.Bounds()
        b := this.bounds, w := b.right-b.left+1, h := b.bottom-b.top+1
        screenDC := DllCall("GetDC", "Ptr", 0, "Ptr")
        try {
            this.desktopDC := DllCall("CreateCompatibleDC", "Ptr", screenDC, "Ptr")
            this.desktopBitmap := DllCall("CreateCompatibleBitmap", "Ptr", screenDC, "Int", w, "Int", h, "Ptr")
            this.oldDesktopBitmap := DllCall("SelectObject", "Ptr", this.desktopDC, "Ptr", this.desktopBitmap, "Ptr")
            if !DllCall("BitBlt", "Ptr", this.desktopDC, "Int", 0, "Int", 0, "Int", w, "Int", h,
                "Ptr", screenDC, "Int", b.left, "Int", b.top, "UInt", 0x40CC0020)
                throw OSError(A_LastError, "Could not capture the screen.")
        } finally DllCall("ReleaseDC", "Ptr", 0, "Ptr", screenDC)
        this.selectionWindow := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale", "Select a number")
        this.selectionHwnd := this.selectionWindow.Hwnd
        this.selectionWindow.MarginX := 0, this.selectionWindow.MarginY := 0
        this.screenPicture := this.selectionWindow.AddPicture("x0 y0 w" w " h" h " +0xE", "")
        ; Give the picture its own bitmap; retain the untouched original for cropping.
        displayBitmap := DllCall("CopyImage", "Ptr", this.desktopBitmap, "UInt", 0, "Int", 0, "Int", 0, "UInt", 0, "Ptr")
        SendMessage(0x172, 0, displayBitmap, this.screenPicture.Hwnd)
        this.edges := []
        Loop 4
            this.edges.Push(this.selectionWindow.AddText("Hidden x0 y0 w1 h1 Background83EABB", ""))
        this.selectionWindow.OnEvent("Escape", (*) => this.Cancel())
        this.selectionWindow.OnEvent("Close", (*) => this.Cancel())
        this.selectionWindow.OnEvent("ContextMenu", (*) => this.Cancel())
        this.selectionWindow.Show("x" b.left " y" b.top " w" w " h" h)
    }
    OwnsSelection(hwnd) => this.state = "selecting" && this.selectionHwnd
        && DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") = this.selectionHwnd
    SetCursor(wParam, lParam, msg, hwnd) {
        if !this.OwnsSelection(hwnd)
            return
        DllCall("SetCursor", "Ptr", DllCall("LoadCursor", "Ptr", 0, "Ptr", 32515, "Ptr"))
        return true
    }
    MouseDown(wParam, lParam, msg, hwnd) {
        if !this.OwnsSelection(hwnd)
            return
        this.startPoint := this.MessagePoint(lParam, hwnd)
        DllCall("SetCapture", "Ptr", this.selectionWindow.Hwnd)
        SetTimer(this.dragCallback, 15)
        return 0
    }
    MessagePoint(lParam, hwnd) {
        x := lParam & 0xFFFF, y := (lParam >> 16) & 0xFFFF
        if x >= 0x8000
            x -= 0x10000
        if y >= 0x8000
            y -= 0x10000
        pointBuffer := Buffer(8)
        NumPut("Int", x, "Int", y, pointBuffer)
        DllCall("ClientToScreen", "Ptr", hwnd, "Ptr", pointBuffer)
        return {x:NumGet(pointBuffer,0,"Int"),y:NumGet(pointBuffer,4,"Int")}
    }
    SelectionRect(point) {
        b := this.bounds, start := this.startPoint
        x := ReplayMath.Clamp(Min(start.x,point.x),b.left,b.right)
        y := ReplayMath.Clamp(Min(start.y,point.y),b.top,b.bottom)
        right := ReplayMath.Clamp(Max(start.x,point.x),b.left,b.right)
        bottom := ReplayMath.Clamp(Max(start.y,point.y),b.top,b.bottom)
        return {x:x-b.left, y:y-b.top, w:right-x, h:bottom-y}
    }
    DrawSelection() {
        if !this.startPoint || this.state != "selecting"
            return
        r := this.SelectionRect(WindowsMouse.Position())
        for index, edge in [[r.x,r.y,Max(2,r.w),2],[r.x,r.y,2,Max(2,r.h)],
                            [r.x,r.y+r.h,Max(2,r.w),2],[r.x+r.w,r.y,2,Max(2,r.h)]] {
            this.edges[index].Move(edge*)
            this.edges[index].Visible := true
        }
    }
    MouseUp(wParam, lParam, msg, hwnd) {
        if !this.OwnsSelection(hwnd) || !this.startPoint
            return
        SetTimer(this.dragCallback, 0)
        DllCall("ReleaseCapture")
        r := this.SelectionRect(this.MessagePoint(lParam, hwnd))
        this.startPoint := 0
        this.FinishSelection(r)
        return 0
    }
    FinishSelection(r) {
        try {
            if r.w < 5 || r.h < 5 || r.w > 2000 || r.h > 1000
                throw ValueError("Select a small rectangle around one number.")
            this.jobDir := this.app.dataDir "\ocr-" DllCall("GetCurrentProcessId") "-" A_TickCount
            DirCreate(this.jobDir)
            this.SaveCrop(r, this.jobDir "\input.png")
            this.EndSelection()
            this.StartWorker()
        } catch as err {
            this.Cancel()
            this.ShowResult("", err.Message)
        }
    }
    SaveCrop(r, path) {
        bitmap := 0, cropped := 0
        try {
            if DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "Ptr", this.desktopBitmap, "Ptr", 0, "Ptr*", &bitmap)
                throw Error("Could not capture the selected area.")
            if DllCall("gdiplus\GdipCloneBitmapAreaI", "Int", r.x, "Int", r.y, "Int", r.w, "Int", r.h,
                "Int", 0x26200A, "Ptr", bitmap, "Ptr*", &cropped)
                throw Error("Could not crop the selected area.")
            encoder := Buffer(16)
            DllCall("ole32\CLSIDFromString", "WStr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "Ptr", encoder)
            if DllCall("gdiplus\GdipSaveImageToFile", "Ptr", cropped, "WStr", path, "Ptr", encoder, "Ptr", 0)
                throw Error("Could not read the selected area.")
        } finally {
            if cropped
                DllCall("gdiplus\GdipDisposeImage", "Ptr", cropped)
            if bitmap
                DllCall("gdiplus\GdipDisposeImage", "Ptr", bitmap)
        }
    }
    EndSelection() {
        SetTimer(this.dragCallback, 0)
        this.selectionHwnd := 0
        this.startPoint := 0
        DllCall("ReleaseCapture")
        if this.selectionWindow {
            old := SendMessage(0x172, 0, 0, this.screenPicture.Hwnd)
            if old
                DllCall("DeleteObject", "Ptr", old)
            this.selectionWindow.Destroy()
            this.selectionWindow := 0
        }
        if this.desktopDC {
            DllCall("SelectObject", "Ptr", this.desktopDC, "Ptr", this.oldDesktopBitmap)
            DllCall("DeleteDC", "Ptr", this.desktopDC)
            this.desktopDC := 0
        }
        if this.desktopBitmap {
            DllCall("DeleteObject", "Ptr", this.desktopBitmap)
            this.desktopBitmap := 0
        }
        this.app.overlay.window.Show("NA")
    }
    StartWorker() {
        worker := this.jobDir "\NumberOcr.ps1"
        if A_IsCompiled {
            FileInstall("lib\NumberOcr.ps1", worker, true)
            FileInstall("lib\NumberPixels.cs", this.jobDir "\NumberPixels.cs", true)
        } else {
            source := RegExReplace(A_LineFile, "[^\\]+$", "") "NumberOcr.ps1"
            FileCopy(source, worker, true)
            FileCopy(RegExReplace(A_LineFile, "[^\\]+$", "") "NumberPixels.cs", this.jobDir "\NumberPixels.cs", true)
        }
        this.outputPath := this.jobDir "\result.txt"
        command := '"' A_WinDir '\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "'
            . worker '" -ImagePath "' this.jobDir '\input.png" -OutputPath "' this.outputPath '"'
        this.state := "reading"
        this.app.overlay.calcHint.Text := "Reading selected number..."
        Run(command, this.jobDir, "Hide", &workerPid)
        this.processHandle := DllCall("OpenProcess", "UInt", 0x100001, "Int", false, "UInt", workerPid, "Ptr")
        this.started := WindowsMouse.Now()
        SetTimer(this.pollCallback, 100)
    }
    Poll() {
        if this.state != "reading"
            return
        raw := "", message := ""
        try {
            if FileExist(this.outputPath)
                raw := NumberValue.ReadOutput(FileRead(this.outputPath, "UTF-8"))
            else if WindowsMouse.Now()-this.started > 20000
                throw Error("Reading timed out. Select a smaller area and try again.")
            else if this.processHandle && DllCall("WaitForSingleObject", "Ptr", this.processHandle, "UInt", 0) = 0
                throw Error("Screen reading could not start. Try selecting the number again.")
            else
                return
        } catch as err
            message := err.Message
        this.Cancel()
        this.ShowResult(raw, message)
    }
    Cancel(*) {
        SetTimer(this.pollCallback, 0)
        if this.processHandle {
            if DllCall("WaitForSingleObject", "Ptr", this.processHandle, "UInt", 0) != 0 {
                DllCall("TerminateProcess", "Ptr", this.processHandle, "UInt", 1)
                DllCall("WaitForSingleObject", "Ptr", this.processHandle, "UInt", 1000)
            }
            DllCall("CloseHandle", "Ptr", this.processHandle)
            this.processHandle := 0
        }
        if this.state = "selecting" || this.selectionWindow || this.desktopDC
            this.EndSelection()
        this.state := "idle"
        if this.jobDir != "" {
            for name in ["input.png","NumberOcr.ps1","NumberPixels.cs","result.txt","result.txt.tmp","result.txt.variant.png"]
                try FileDelete(this.jobDir "\" name)
            try DirDelete(this.jobDir)
            this.jobDir := ""
        }
        this.app.overlay.calcHint.Text := "Ctrl + Q: read one number"
    }
    ShowResult(raw, message := "") {
        this.CloseResult()
        this.lastRaw := raw
        g := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +Owner" this.app.overlay.window.Hwnd, "Number calculator")
        this.resultWindow := g
        g.BackColor := "101824"
        g.SetFont("s9 Bold c83EABB", "Segoe UI")
        g.AddText("x20 y20 w340 h22", "QUICK CALCULATOR")
        close := g.AddText("x374 y14 w26 h26 Center +0x100 +0x200 Background243448", Chr(0x00D7))
        close.OnEvent("Click", (*) => this.CloseResult())
        g.SetFont("s9 Norm c91A7BC")
        g.AddText("x20 y52 w380 h22", "Read once. Check the quantity before using the total.")
        g.SetFont("s8 Bold c91A7BC")
        g.AddText("x20 y91 w180 h18", "QUANTITY  /  EDITABLE")
        g.AddText("x224 y91 w176 h18", "MULTIPLIER")
        g.SetFont("s12 Norm cE7F1FA")
        this.quantity := g.AddEdit("x20 y113 w180 h30 -Theme -E0x200 Background25384B", raw)
        g.AddText("x224 y113 w176 h30 +0x200", NumberValue.Display(this.multiplier))
        g.SetFont("s23 Bold c83EABB")
        this.totalText := g.AddText("x20 y165 w380 h42", "")
        g.SetFont("s9 Norm c91A7BC")
        this.resultMessage := g.AddText("x20 y215 w380 h38", "")
        g.SetFont("s9 Bold c83EABB")
        this.copyButton := g.AddText("x20 y266 w180 h30 Center +0x100 +0x200 Background1C3B36", "COPY TOTAL")
        again := g.AddText("x220 y266 w180 h30 Center +0x100 +0x200 Background243448", "SELECT AGAIN")
        this.copyButton.OnEvent("Click", (*) => this.CopyTotal())
        again.OnEvent("Click", (*) => this.Begin())
        this.quantity.OnEvent("Change", (*) => this.Calculate())
        g.OnEvent("Escape", (*) => this.CloseResult())
        g.OnEvent("Close", (*) => this.CloseResult())
        this.Calculate()
        if message != ""
            this.resultMessage.Text := message
        this.app.overlay.window.GetPos(&x, &y)
        bounds := WindowsMouse.Bounds()
        x := x+220+420 <= bounds.right ? x+220 : x-440
        x := Max(bounds.left, Min(x,bounds.right-419))
        y := Max(bounds.top, Min(y,bounds.bottom-319))
        g.Show("x" x " y" y " w420 h316")
        WinSetRegion("0-0 w420 h316 R20-20", g)
    }
    Calculate() {
        try {
            quantity := NumberValue.Parse(this.quantity.Value)
            this.total := NumberValue.Product(quantity,this.multiplier)
            this.totalText.SetFont(this.total >= 1000000000000 ? "s17" : "s23")
            this.totalText.Text := NumberValue.Display(this.total)
            this.resultMessage.Text := NumberValue.Display(quantity) " " Chr(0x00D7) " " NumberValue.Display(this.multiplier)
            this.copyButton.Enabled := true
            this.lastTotal := NumberValue.Display(this.total)
            this.app.overlay.calcHint.Text := "Total: " this.lastTotal
        } catch {
            this.totalText.Text := "--"
            this.resultMessage.Text := "Enter one quantity, such as 432K or 20M."
            this.copyButton.Enabled := false
            this.lastTotal := ""
        }
    }
    CopyTotal() {
        if !this.copyButton.Enabled
            return
        A_Clipboard := NumberValue.Display(this.total)
        this.resultMessage.Text := "Total copied."
    }
    CloseResult() {
        if this.resultWindow {
            this.resultWindow.Destroy()
            this.resultWindow := 0
        }
    }
    Close() {
        this.Cancel()
        this.CloseResult()
        OnMessage(0x201, this.downCallback, 0)
        OnMessage(0x202, this.upCallback, 0)
        OnMessage(0x20, this.cursorCallback, 0)
    }
}
