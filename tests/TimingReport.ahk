#Requires AutoHotkey v2.0
#Include ..\lib\Core.ahk

class TimingSink {
    Move(x,y) => 0
    Button(button,down) => 0
}
AnalyzeTiming(path) {
    take := RecordingStore.Load(path)
    bounds := {left:-100000,top:-100000,right:100000,bottom:100000}
    totalPlanned := 0, totalPlayed := 0, maxPlanned := 0
    oldReturnTotal := 0, newReturnTotal := 0
    Loop 10 {
        candidate := PathPlanner.Build(take,bounds)
        planned := 0
        for segment in candidate.nodes
            planned += segment.ms
        player := PlaybackEngine(TimingSink())
        player.Start(candidate,candidate.start,0)
        clockMs := 0
        while player.active && clockMs < 3600000 {
            clockMs += 15.625
            player.Tick(clockMs)
        }
        totalPlanned += planned, totalPlayed += clockMs
        maxPlanned := Max(maxPlanned,planned)
        returnDistance := ReplayMath.Distance(take.events[-1],candidate.start)
        if returnDistance > 0 {
            oldReturnTotal += Max(150,returnDistance/Max(0.02,Min(0.4,candidate.distance/candidate.originalMs)))
            player.Start(candidate,take.events[-1],0)
            newReturnTotal += player.nodes[1].ms
        }
    }
    FileAppend(Format("Samples: {}; recorded: {:.0f} ms; planned average: {:.0f} ms; playback average at 64 Hz: {:.0f} ms; ratio: {:.2f}x`n",
        take.events.Length,take.Duration,totalPlanned/10,totalPlayed/10,totalPlayed/(10*take.Duration)),"*")
    FileAppend(Format("Return from final click: previous pacing {:.0f} ms; updated pacing {:.0f} ms.`n",oldReturnTotal/10,newReturnTotal/10),"*")
}
try {
    AnalyzeTiming(A_Args[1])
    ExitApp(0)
} catch as failure {
    FileAppend("FAIL: " failure.Message "`n", "*")
    ExitApp(1)
}
