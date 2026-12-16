#Requires AutoHotkey v2.0
#Warn All, StdOut
#Include ..\lib\Core.ahk

class PaceSink {
    __New() {
        this.x := 0, this.y := 0, this.moves := 0
    }
    Move(x,y) {
        this.x := x, this.y := y
        this.moves += 1
    }
    Button(button,down) => 0
}
PaceAssert(condition,description) {
    if !condition
        throw Error(description)
}
CheckPlaybackTiming() {
    bounds := {left:-2000,top:-2000,right:2000,bottom:2000}
    dense := MouseRecording()
    dense.Begin(0,0)
    Loop 125
        dense.Add(A_Index*8,A_Index*2,0)
    dense.Add(1000,250,0,"d","L")
    dense.Add(1100,250,0,"u","L")
    for cadence in [10,15.625] {
        Loop 20 {
            plan := PathPlanner.Build(dense,bounds)
            plannedMs := 0
            for node in plan.nodes
                plannedMs += node.ms
            sink := PaceSink(), player := PlaybackEngine(sink)
            player.Start(plan,plan.start,0)
            now := 0, ticks := 0
            while player.active && now < 10000 {
                now += cadence, ticks += 1
                player.Tick(now)
            }
            PaceAssert(!player.active,"Dense playback completes")
            PaceAssert(now >= plannedMs,"Playback never runs faster than its planned movement and hold time")
            PaceAssert(now <= plannedMs+4*cadence,
                "Dense samples must not gain a separate timer wait per sample")
            PaceAssert(sink.moves <= ticks,"A timer tick sends one current cursor position, not a waypoint burst")
        }
    }

    stalledSink := PaceSink(), stalledPlayer := PlaybackEngine(stalledSink)
    simple := {start:{x:0,y:0}, originalMs:1000, distance:1000,
        nodes:[{from:{x:0,y:0},to:{x:1000,y:0},ms:1000,kind:"m",button:"",gap:0}]}
    stalledPlayer.Start(simple,simple.start,0)
    stalledPlayer.Tick(500)
    PaceAssert(stalledSink.x <= 20.001,"A long timer stall cannot cause a catch-up jump")
    stalledPlayer.Tick(510)
    PaceAssert(Abs(stalledSink.x-30) < 0.001,"A stall does not leave a catch-up backlog")

    paused := MouseRecording()
    paused.Begin(0,0)
    paused.Add(100,100,0)
    paused.Add(10100,100,0,"d","L")
    paused.Add(10200,100,0,"u","L")
    pausedPlan := PathPlanner.Build(paused,bounds)
    returnPlayer := PlaybackEngine(PaceSink())
    returnPlayer.Start(pausedPlan,{x:-500,y:0},0)
    PaceAssert(Abs(returnPlayer.nodes[1].ms-500/3) < 0.001,
        "Initial positioning uses its own quick pace, independent of recorded movement")
    PaceAssert(returnPlayer.nodes[2] = pausedPlan.nodes[1],
        "Quick positioning does not alter any recorded movement node")
    landingPlan := {start:{x:0,y:0}, originalMs:1000, distance:0,
        nodes:[{from:{x:0,y:0},to:{x:0,y:0},ms:1000,kind:"m",button:"",gap:0}]}
    for approachDistance in [1,10,500,2000,8000] {
        landingSink := PaceSink(), landingPlayer := PlaybackEngine(landingSink)
        landingPlayer.Start(landingPlan,{x:-approachDistance,y:0},0)
        glideMs := landingPlayer.nodes[1].ms
        PaceAssert(glideMs >= 60 && glideMs <= 350,
            "Initial positioning is bounded to 60-350 ms at every distance")
        previousX := -approachDistance, now := 0
        while now < glideMs {
            now += 10
            landingPlayer.Tick(now)
            PaceAssert(landingSink.x >= previousX && landingSink.x <= 0,
                "The smooth initial glide approaches without overshooting")
            previousX := landingSink.x
        }
        PaceAssert(landingSink.x = 0 && landingPlayer.index = 2,
            "The initial glide reaches the exact recording start before playback")
    }
    alreadyThere := PlaybackEngine(PaceSink())
    alreadyThere.Start(landingPlan,landingPlan.start,0)
    PaceAssert(alreadyThere.nodes.Length = landingPlan.nodes.Length,
        "Starting at the recording origin adds no positioning delay")

    curved := MouseRecording()
    curved.Begin(0,0)
    Loop 125
        curved.Add(A_Index*8,A_Index*8,200*Sin(3.141592653589793*A_Index/125))
    curved.Add(1000,1000,0,"d","L")
    curved.Add(1100,1000,0,"u","L")
    Loop 30 {
        curvedPlan := PathPlanner.Build(curved,bounds)
        originalTime := 0
        for node in curvedPlan.nodes {
            originalTime += node.originalMs
            reference := originalTime < 1000
                ? {x:originalTime,y:200*Sin(3.141592653589793*originalTime/1000)}
                : {x:1000,y:0}
            PaceAssert(ReplayMath.Distance(reference,node.to) < 3.5,
                "Added curve deviation is bounded to 2px plus the 3x3 endpoint jitter")
        }
    }
    FileAppend("PASS: dense playback timing, bounded smooth 60-350ms positioning, no approach overshoot, unchanged recorded timing, no stall catch-up and bounded curve variation.`n","*")
}
try {
    CheckPlaybackTiming()
    ExitApp(0)
} catch as failure {
    FileAppend("FAIL: " failure.Message "`n" failure.Stack "`n","*")
    ExitApp(1)
}
