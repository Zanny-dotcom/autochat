#Include ..\DiamondReplay.ahk

CheckCalculator(condition, description) {
    if !condition
        throw Error(description)
}
RunCalculatorChecks() {
    global replayApplication
    app := replayApplication
    SetTimer(app.tickCallback,0)
    app.monitor.Close()
    for pair in [["432K",432000],["20M",20000000],["2147M",2147000000],["1.5k",1500],
                 ["1,250.5",1250.5],["20 M",20000000],["0",0],["0.125",0.125]]
        CheckCalculator(NumberValue.Parse(pair[1])=pair[2],"Parse " pair[1])
    for invalid in ["1K2M","abc","1 2","432K 20M","1,25","-1","1000000000001"] {
        rejected := false
        try NumberValue.Parse(invalid)
        catch
            rejected := true
        CheckCalculator(rejected,"Reject ambiguous quantity: " invalid)
    }
    CheckCalculator(NumberValue.Display(2160000)="2,160,000","Totals have readable grouping")
    CheckCalculator(NumberValue.Display(0)="0","Zero is retained")
    CheckCalculator(NumberValue.Display(1.25)="1.25","Decimal precision is retained")
    CheckCalculator(NumberValue.ReadOutput("OK`n432K`n432 K")="432 K","Equivalent OCR variants agree")
    for ambiguous in ["OK`n100`n200","OK`n","OK`n1O0","ERROR`nNo OCR language"] {
        rejected := false
        try NumberValue.ReadOutput(ambiguous)
        catch
            rejected := true
        CheckCalculator(rejected,"Unclear OCR cannot produce a total")
    }
    app.overlay.multiplier.Value := "5"
    app.overlay.SaveMultiplier()
    CheckCalculator(app.LoadConfig().multiplier="5","Multiplier persists separately from recordings")
    calc := app.calculator
    calc.multiplier := 5
    calc.ShowResult("432K")
    CheckCalculator(calc.totalText.Text="2,160,000","432K times 5 is calculated and displayed")
    calc.quantity.Value := "20M"
    calc.Calculate()
    CheckCalculator(calc.totalText.Text="100,000,000","Correcting the quantity recalculates the total")
    calc.quantity.Value := "unclear"
    calc.Calculate()
    CheckCalculator(!calc.copyButton.Enabled && calc.totalText.Text="--","Invalid input clears the old total")
    calc.CloseResult()
    calc.bounds := {left:-1920,top:-200,right:1919,bottom:1079}
    calc.startPoint := {x:100,y:100}
    rect := calc.SelectionRect({x:-100,y:-50})
    CheckCalculator(rect.x=1820 && rect.y=150 && rect.w=200 && rect.h=150,
        "Reverse dragging and negative monitor coordinates select the correct pixels")
    calc.startPoint := 0

    ; End-to-end capture and offline OCR in an isolated window; the pointer
    ; remains untouched and no clicks are sent to any user application.
    fixture := Gui("+AlwaysOnTop -DPIScale", "Calculator test quantity")
    fixture.BackColor := "FFFFFF"
    fixture.SetFont("s26 c000000", "Segoe UI")
    fixture.AddText("x20 y20 w250 h60", "432K")
    fixture.Show("w290 h100")
    Sleep(200)
    fixture.GetClientPos(&fixtureX,&fixtureY)
    calc.Begin()
    CheckCalculator(calc.state="selecting", "Calculator opens the selection overlay")
    app.ArmPlayback()
    CheckCalculator(!app.enabled,"Selection cannot start a playback")
    app.BeginRecording()
    CheckCalculator(app.mode="stopped","Selection cannot start a recording")
    calc.FinishSelection({x:fixtureX+15-calc.bounds.left,y:fixtureY+15-calc.bounds.top,w:265,h:70})
    jobPath := calc.jobDir
    if jobPath != ""
        FileCopy(jobPath "\input.png", A_ScriptDir "\artifacts\calculator-capture.png", true)
    deadline := A_TickCount+20000
    while calc.Busy && A_TickCount<deadline
        Sleep(50)
    CheckCalculator(!calc.Busy && calc.resultWindow,"A selection completes exactly once")
    CheckCalculator(calc.totalText.Text="2,160,000","Captured screen pixels produce the expected total: " calc.resultMessage.Text " / " calc.quantity.Value)
    CheckCalculator(!DirExist(jobPath),"Temporary screenshot and OCR files are removed")
    beforeResult := calc.totalText.Text
    Sleep(400)
    CheckCalculator(calc.totalText.Text=beforeResult && !calc.Busy,"Results do not start continuous reading")
    calc.CloseResult()
    calc.Begin()
    app.Stop()
    CheckCalculator(!calc.Busy && !calc.selectionWindow && !calc.desktopBitmap,"Stop cancels capture and releases its screen resources")
    fixture.Destroy()
}

try {
    RunCalculatorChecks()
    FileAppend("PASS: K/M and decimal quantities, ambiguity rejection, multiplier persistence, corrected totals, selection geometry, real screen capture, offline OCR, one-shot operation and cancellation.`n", "*")
    ExitApp(0)
} catch as failure {
    FileAppend("FAIL: " failure.Message "`n" failure.Stack "`n", "*")
    ExitApp(1)
}
