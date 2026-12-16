#Requires AutoHotkey v2.0
#Warn All, StdOut
#Include ..\lib\Core.ahk

class TestSink {
    __New() {
        this.events := []
        this.moves := []
        this.now := 0
        this.x := 0, this.y := 0
    }
    Move(x, y) {
        this.x := x, this.y := y
        this.moves.Push({t: this.now, x: x, y: y})
    }
    Button(button, down) => this.events.Push({t: this.now, button: button, down: down, x: this.x, y: this.y})
}

Assert(condition, description) {
    if !condition
        throw Error(description)
}

Fixture() {
    r := MouseRecording()
    r.Begin(100,100)
    r.Add(200,140,110)
    r.Add(400,200,100,"d","L")
    r.Add(440,200,100,"u","L")
    r.Add(450,200,100,"d","R")
    r.Add(460,200,100,"u","R")
    r.Add(800,220,100,"d","L")
    r.Add(1000,280,120)
    r.Add(1400,350,200)
    r.Add(1500,380,230,"u","L")
    r.Finish(1700,380,230)
    return r
}

RunTests() {
    bounds := {left: -1920, top: -1080, right: 1919, bottom: 1079}
    rec := Fixture()
    Assert(rec.clicks = 3 && rec.held.Count = 0, "Recording balances button holds")
    signatures := Map()
    Loop 100 {
        plan := PathPlanner.Build(rec, bounds)
        anchorIndex := 1, previousDown := 0
        signature := ""
        for node in plan.nodes {
            Assert(node.ms+0.00001 >= node.originalMs, "Planner cannot shorten recorded spans")
            newDistance := ReplayMath.Distance(node.from,node.to)
            if node.originalDistance > 0.0001 && node.originalMs > 0
                Assert(newDistance/Max(0.0001,node.ms) <= node.originalDistance/node.originalMs+0.00001,
                    "Local movement speed must not exceed its recording")
            Assert(node.to.x >= bounds.left && node.to.x <= bounds.right
                && node.to.y >= bounds.top && node.to.y <= bounds.bottom, "Path stays inside desktop")
            if node.kind != "m" {
                loop {
                    anchorIndex += 1
                    if rec.events[anchorIndex].kind != "m"
                        break
                }
                original := rec.events[anchorIndex]
                Assert(Abs(node.to.x-original.x) <= 1 && Abs(node.to.y-original.y) <= 1,
                    "Press/release jitter must stay within the 3x3 square")
                if node.kind = "d" {
                    Assert(node.gap >= 100 && node.gap <= 120, "Fresh click gap bounds")
                    previousDown := node
                } else if original.t < 500
                    Assert(ReplayMath.Distance(previousDown.to,node.to) = 0, "A click cannot turn into a drag")
                signature .= node.to.x "," node.to.y ";"
            }
        }
        signatures[signature] := true
    }
    Assert(signatures.Count > 10, "Fresh randomness across playbacks")

    straight := MouseRecording()
    straight.Begin(0,0)
    straight.Add(1000,100,0,"d","L")
    straight.Add(1050,100,0,"u","L")
    straight.Finish(1060,100,0)
    Loop 20 {
        straightPlan := PathPlanner.Build(straight,bounds)
        bent := false
        for node in straightPlan.nodes {
            if node.to.x > 25 && node.to.x < 75 && Abs(node.to.y) > 0.1
                bent := true
        }
        Assert(bent, "Straight paths always receive a gentle bend")
    }

    sink := TestSink(), engine := PlaybackEngine(sink)
    plan := PathPlanner.Build(rec,bounds)
    engine.Start(plan,plan.start,0)
    time := 0
    while engine.active && time < 30000 {
        time += Mod(time,170) = 0 ? 120 : 10
        sink.now := time
        engine.Tick(time)
    }
    Assert(!engine.active && sink.events.Length = 6, "Full playback completes once with all button events")
    lastDown := -1.0e15
    for event in sink.events {
        if event.down {
            Assert(event.t-lastDown >= 100, "Actual playback enforces minimum click gap")
            lastDown := event.t
        }
    }
    Assert(sink.events[2].t-sink.events[1].t >= 40, "Recorded button hold is preserved")
    Assert(sink.events[6].t-sink.events[5].t >= 700, "Recorded drag duration is preserved")
    Assert(time >= rec.Duration, "Lag never causes accelerated playback")

    sink2 := TestSink(), engine2 := PlaybackEngine(sink2)
    engine2.Start(plan,plan.start,0)
    time := 0
    while sink2.events.Length < 5 && time < 30000 {
        time += 10, sink2.now := time
        engine2.Tick(time)
    }
    engine2.Stop()
    Assert(sink2.events.Length = 6 && !sink2.events[-1].down, "Stopping mid-drag releases the held button")
    count := sink2.events.Length
    engine2.Tick(time+1000)
    engine2.Stop()
    Assert(sink2.events.Length = count, "Stopped playback cannot dispatch later actions")

    gesture := MovementGesture()
    Loop 50
        Assert(!gesture.Feed((A_Index-1)*10), "Short movements must not stop playback")
    Assert(!gesture.Feed(499), "Movement shorter than half a second must not stop playback")
    Assert(gesture.Feed(500), "Half a second of physical movement stops playback")
    gesture.Reset()
    gesture.Feed(0), gesture.Feed(1000)
    Assert(!gesture.Feed(2000), "Separated movements reset the gesture")
    Loop 49
        gesture.Feed(2000+A_Index*10)
    Assert(gesture.Feed(2500), "Continuous movement after reset still stops")

    samples := MouseRecording()
    samples.Begin(0,0)
    Loop 1000
        samples.Add(A_Index,A_Index,0)
    Assert(samples.events.Length > 100 && samples.events.Length < 140,
        "High-rate mouse sampling retains the full path without unbounded growth")
    samples.Add(1001,1000,0,"d","R")
    samples.Finish(1100,1000,0)
    Assert(samples.held.Count = 0 && samples.events[-2].kind = "u", "Ending a recording balances unfinished drags")

    for pair in [["L","L"],["L","R"],["R","L"],["R","R"]] {
        twoClicks := MouseRecording(2)
        twoClicks.Begin(100,100)
        twoClicks.Add(10,100,100,"d",pair[1])
        twoClicks.Add(20,100,100,"u",pair[1])
        Assert(!twoClicks.captureComplete && twoClicks.completedClicks = 1,
            "One complete click does not end capture")
        twoClicks.Add(30,100,100,"d",pair[2])
        Assert(!twoClicks.captureComplete, "Second press alone does not cut off its release")
        twoClicks.Add(40,100,100,"u",pair[2])
        Assert(twoClicks.captureComplete && twoClicks.completedClicks = 2,
            "All left/right combinations auto-complete at the second release")
        capturedCount := twoClicks.events.Length
        twoClicks.Add(41,200,200,"d","L")
        twoClicks.Add(42,200,200,"u","L")
        twoClicks.Add(100,300,300)
        twoClicks.Finish(200,400,400)
        Assert(twoClicks.events.Length = capturedCount && twoClicks.Duration = 40,
            "Third clicks and trailing movement cannot leak into the saved take")
    }
    twoDrags := MouseRecording(2)
    twoDrags.Begin(100,100)
    twoDrags.Add(10,100,100,"d","L")
    twoDrags.Add(500,200,150)
    twoDrags.Add(800,300,200,"u","L")
    twoDrags.Add(900,300,200,"d","R")
    twoDrags.Add(1500,400,300)
    Assert(!twoDrags.captureComplete && twoDrags.held.Has("R"), "Second drag remains recorded while held")
    twoDrags.Add(2000,500,400,"u","R")
    Assert(twoDrags.captureComplete && twoDrags.Duration = 2000 && !twoDrags.held.Count,
        "Automatic finish retains the complete second drag")

    overlap := MouseRecording(2)
    overlap.Begin(100,100)
    overlap.Add(10,100,100,"d","L")
    overlap.Add(20,100,100,"d","R")
    overlap.Add(30,100,100,"u","L")
    overlap.Add(40,100,100,"d","L")
    overlap.Add(45,100,100,"u","L")
    Assert(!overlap.captureComplete && overlap.clicks = 2, "Overlapping buttons cannot admit a third press")
    overlap.Add(60,100,100,"u","R")
    Assert(overlap.captureComplete && !overlap.held.Count, "Both accepted button holds finish before auto-stop")

    fourClicks := MouseRecording(4)
    fourClicks.Begin(100,100)
    for i, button in ["R","L","R"] {
        fourClicks.Add(i*100,100+i*10,100,"d",button)
        fourClicks.Add(i*100+50,100+i*10,100,"u",button)
        Assert(!fourClicks.captureComplete, "Capture stays active after each of the first three clicks")
    }
    fourClicks.Add(400,140,100,"d","L")
    fourClicks.Add(600,180,120)
    Assert(!fourClicks.captureComplete, "The fourth drag remains active until release")
    fourClicks.Add(800,200,150,"u","L")
    Assert(fourClicks.captureComplete && fourClicks.completedClicks = 4, "The fourth release completes capture")
    fourCount := fourClicks.events.Length
    fourClicks.Add(810,200,150,"d","R")
    fourClicks.Add(850,200,150,"u","R")
    fourClicks.Add(900,300,300)
    fourClicks.Finish(1000,400,400)
    Assert(fourClicks.events.Length = fourCount && fourClicks.Duration = 800,
        "Capture excludes a fifth click and all trailing movement")
    fourPlan := PathPlanner.Build(fourClicks,bounds)
    fourSink := TestSink(), fourEngine := PlaybackEngine(fourSink)
    fourEngine.Start(fourPlan,fourPlan.start,0)
    time := 0
    while fourEngine.active && time < 10000 {
        time += 10, fourSink.now := time
        fourEngine.Tick(time)
    }
    playedOrder := ""
    for event in fourSink.events {
        if event.down
            playedOrder .= event.button
    }
    Assert(!fourEngine.active && fourSink.events.Length = 8 && playedOrder = "RLRL",
        "Playback dispatches exactly right-left-right-left with matching releases")

    Loop 1000 {
        wait := ReplayMath.WaitMs(2)
        Assert(wait >= 108000 && wait <= 132000, "Two-minute wait has exactly +/-10% bounds")
        Assert(ReplayMath.WaitMs(59) >= 3186000, "59-minute interval accepted")
    }
    testPath := A_Temp "\DiamondReplay-test-" DllCall("GetCurrentProcessId") ".dmr"
    try {
        RecordingStore.Save(rec,testPath)
        loaded := RecordingStore.Load(testPath)
        Assert(loaded.events.Length = rec.events.Length && loaded.clicks = rec.clicks,
            "Recording saves and reloads without losing events")
        out := FileOpen(testPath,"w")
        out.Write("DIAMOND-REPLAY|1`n0|1|1|m|`n1|1|1|d|L`n")
        out.Close()
        rejected := false
        try RecordingStore.Load(testPath)
        catch
            rejected := true
        Assert(rejected,"Corrupt recordings with held buttons are rejected")
    } finally {
        if FileExist(testPath)
            FileDelete(testPath)
    }
    FileAppend("PASS: four-click cutoff and R-L-R-L playback, generic capture limits, complete drags, overlap, randomized paths, speed limits, click spacing, stopping, gesture and persistence.`n", "*")
}

try {
    RunTests()
    ExitApp(0)
} catch as failure {
    FileAppend("FAIL: " failure.Message "`n" failure.Stack "`n", "*")
    ExitApp(1)
}
