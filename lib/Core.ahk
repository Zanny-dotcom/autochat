#Requires AutoHotkey v2.0

; Pure recording, path planning and playback logic. No Windows input in this file.
class ReplayMath {
    static Clamp(n, low, high) => Max(low, Min(high, n))
    static Distance(a, b) => Sqrt((b.x-a.x)**2 + (b.y-a.y)**2)
    static Point(x, y) => {x: x, y: y}
    static WaitMs(minutes) => Random(Round(minutes*60000*0.9), Round(minutes*60000*1.1))
    static ClickGap() => Random(100, 120)
    static Jitter(p, bounds) => this.Point(
        this.Clamp(p.x + Random(-1, 1), bounds.left, bounds.right),
        this.Clamp(p.y + Random(-1, 1), bounds.top, bounds.bottom))

    static Duration(originalDistance, changedDistance, originalMs) {
        ; Zero-length original spans need a conservative speed for new tiny offsets.
        if originalDistance < 0.00001
            return Max(originalMs, changedDistance / 0.12)
        return Max(originalMs, originalMs * changedDistance / originalDistance,
            changedDistance / 0.12 * (originalMs = 0))
    }
}

class MouseRecording {
    __New(clickLimit := 0) {
        this.clickLimit := clickLimit
        this.events := []
        this.held := Map()
        this.clicks := 0
        this.completedClicks := 0
        this.captureComplete := false
    }
    Begin(x, y) {
        this.events := [{t: 0, x: x, y: y, kind: "m", button: ""}]
        this.held := Map()
        this.clicks := 0
        this.completedClicks := 0
        this.captureComplete := false
    }
    Add(t, x, y, kind := "m", button := "") {
        ; Freeze at the final release, even if more input arrives before the UI
        ; timer saves the recording. No extra click or trailing motion can leak in.
        if this.captureComplete
            return
        if !this.events.Length
            this.Begin(x, y)
        t := Max(t, this.events[-1].t)
        if kind = "d" {
            if this.held.Has(button) || (this.clickLimit && this.clicks >= this.clickLimit)
                return
            this.held[button] := true
            this.clicks += 1
        } else if kind = "u" {
            if !this.held.Has(button)
                return
            this.held.Delete(button)
            this.completedClicks += 1
        } else if this.events[-1].kind = "m" && this.events.Length > 1
            && t - this.events[-1].t < 8 {
            ; Limit samples without repeatedly moving the retained timestamp forward.
            return
        }
        this.events.Push({t: t, x: x, y: y, kind: kind, button: button})
        if this.clickLimit && this.completedClicks >= this.clickLimit && !this.held.Count
            this.captureComplete := true
    }
    Finish(t, x, y) {
        if this.captureComplete
            return
        buttons := []
        for button in this.held
            buttons.Push(button)
        for button in buttons
            this.Add(t, x, y, "u", button)
        this.Add(t, x, y)
    }
    Duration => this.events.Length ? this.events[-1].t : 0
    Usable => this.events.Length >= 2 && this.Duration > 0
}

class PathPlanner {
    static Build(recording, bounds) {
        events := recording.events
        if events.Length < 2
            throw Error("Record a movement or click first.")
        anchors := [1]
        targets := Map(1, ReplayMath.Point(events[1].x, events[1].y))
        pressed := Map()
        for i, e in events {
            if e.kind = "d" {
                targets[i] := ReplayMath.Jitter(e, bounds)
                pressed[e.button] := {index: i, point: targets[i]}
                anchors.Push(i)
            } else if e.kind = "u" {
                dragged := false
                if pressed.Has(e.button) {
                    press := pressed[e.button]
                    Loop i - press.index {
                        if ReplayMath.Distance(events[press.index], events[press.index+A_Index]) > 3 {
                            dragged := true
                            break
                        }
                    }
                    ; A normal click must not become a tiny drag between down and up.
                    targets[i] := dragged ? ReplayMath.Jitter(e, bounds) : press.point
                    pressed.Delete(e.button)
                } else
                    targets[i] := ReplayMath.Jitter(e, bounds)
                anchors.Push(i)
            }
        }
        if anchors[-1] != events.Length {
            anchors.Push(events.Length)
            targets[events.Length] := ReplayMath.Point(events[-1].x, events[-1].y)
        }
        plan := {start: targets[1], nodes: [], distance: 0, originalMs: recording.Duration,
            movingMs: 0, originalDistance: 0}
        Loop events.Length-1 {
            movingDistance := ReplayMath.Distance(events[A_Index],events[A_Index+1])
            movingTime := events[A_Index+1].t-events[A_Index].t
            if movingDistance > 0 && movingTime > 0 {
                plan.originalDistance += movingDistance
                plan.movingMs += movingTime
            }
        }
        Loop anchors.Length - 1 {
            first := anchors[A_Index], last := anchors[A_Index+1]
            this.AppendSpan(plan, events, first, last, targets[first], targets[last], bounds)
        }
        return plan
    }

    static AppendSpan(plan, events, first, last, start, finish, bounds) {
        a := events[first], b := events[last]
        dx := b.x-a.x, dy := b.y-a.y
        chord := Sqrt(dx*dx+dy*dy)
        nx := chord > 0 ? -dy/chord : 0
        ny := chord > 0 ? dx/chord : 1
        distances := [0.0], length := 0.0, maxBend := 0.0
        Loop last-first {
            i := first+A_Index
            length += ReplayMath.Distance(events[i-1], events[i])
            distances.Push(length)
            maxBend := Max(maxBend, Abs((events[i].x-a.x)*nx+(events[i].y-a.y)*ny))
        }
        ; Exclude a near-zero variation so every moving span receives a new bend.
        factor := Random(0.02, 0.20) * (Random(0, 1) ? 1 : -1)
        amplitude := maxBend < 2 ? Random(0.5, 2.0) * (Random(0, 1) ? 1 : -1) : 0
        previous := start
        Loop last-first {
            i := first+A_Index
            old := events[i-1], current := events[i]
            rawDistance := ReplayMath.Distance(old, current)
            rawMs := Max(0, current.t-old.t)
            steps := Max(1, Min(1000, Ceil(rawMs/10), Ceil(rawDistance/3)))
            Loop steps {
                f := A_Index/steps
                x := old.x+(current.x-old.x)*f
                y := old.y+(current.y-old.y)*f
                traversed := distances[i-first] + rawDistance*f
                s := length > 0 ? traversed/length : (i-first-1+f)/(last-first)
                bend := (x-a.x)*nx+(y-a.y)*ny
                perturb := length > 0 ? bend*factor + amplitude*Sin(3.141592653589793*s) : 0
                ; Keep the extra bend subtle, and settle onto the final approach
                ; before reaching a click. This never amplifies a wide recorded
                ; curve into a large new overshoot.
                fade := Min(1, traversed/20, (length-traversed)/20)
                perturb := ReplayMath.Clamp(perturb,-2,2) * Max(0,fade)**2
                px := x+(start.x-a.x)*(1-s)+(finish.x-b.x)*s+nx*perturb
                py := y+(start.y-a.y)*(1-s)+(finish.y-b.y)*s+ny*perturb
                point := ReplayMath.Point(ReplayMath.Clamp(px, bounds.left, bounds.right),
                    ReplayMath.Clamp(py, bounds.top, bounds.bottom))
                if i = last && A_Index = steps
                    point := finish
                distance := ReplayMath.Distance(previous, point)
                kind := A_Index = steps ? current.kind : "m"
                node := {from: previous, to: point,
                    ms: ReplayMath.Duration(rawDistance/steps, distance, rawMs/steps),
                    kind: kind, button: kind = "m" ? "" : current.button,
                    gap: kind = "d" ? ReplayMath.ClickGap() : 0,
                    originalDistance: rawDistance/steps, originalMs: rawMs/steps}
                plan.nodes.Push(node)
                plan.distance += distance
                previous := point
            }
        }
    }
}

class PlaybackEngine {
    __New(sink) {
        this.sink := sink
        this.active := false
        this.held := Map()
    }
    Start(plan, current, now) {
        this.Stop()
        this.nodes := []
        ; Positioning before playback is a separate, quick glide. Its duration
        ; must not inherit the speed or pauses of the recorded sequence.
        distance := ReplayMath.Distance(current, plan.start)
        if distance > 0
            this.nodes.Push({from: current, to: plan.start,
                ms: ReplayMath.Clamp(distance/3,60,350), approach: true,
                kind: "m", button: "", gap: 0})
        for node in plan.nodes
            this.nodes.Push(node)
        this.index := 1
        this.elapsed := 0
        this.lastTick := now
        this.lastDown := -1.0e15
        this.active := true
    }
    Tick(now) {
        ; Keep each short dispatch atomic with respect to the Stop hotkey.
        wasCritical := A_IsCritical
        Critical("On")
        try return this.Advance(now)
        finally Critical(wasCritical)
    }
    Advance(now) {
        if !this.active
            return false
        ; A late timer may slow playback, but must never trigger a catch-up jump.
        budget := Max(0, Min(20, now-this.lastTick))
        this.lastTick := now
        ; Consume one elapsed-time budget across adjacent movement samples. Only
        ; the current visible position is sent, not a burst of past waypoints.
        ; Clicks are barriers: after dispatch, their following hold/movement gets
        ; its full duration starting from the actual dispatch time.
        Loop 4096 {
            node := this.nodes[this.index]
            consumed := Min(budget,Max(0,node.ms-this.elapsed))
            this.elapsed += consumed
            budget -= consumed
            f := node.ms > 0 ? Min(1,this.elapsed/node.ms) : 1
            progress := node.HasOwnProp("approach") ? f*f*(3-2*f) : f
            x := node.from.x+(node.to.x-node.from.x)*progress
            y := node.from.y+(node.to.y-node.from.y)*progress
            if f < 1 {
                this.sink.Move(x,y)
                return true
            }
            if node.kind != "m" {
                this.sink.Move(x,y)
                if node.kind = "d" {
                    if now-this.lastDown < node.gap
                        return true
                    this.sink.Button(node.button,true)
                    this.held[node.button] := true
                    this.lastDown := now
                } else if node.kind = "u" {
                    this.sink.Button(node.button,false)
                    if this.held.Has(node.button)
                        this.held.Delete(node.button)
                }
            }
            this.index += 1
            this.elapsed := 0
            if this.index > this.nodes.Length {
                if node.kind = "m"
                    this.sink.Move(x,y)
                this.Stop()
                return false
            }
            if node.kind != "m"
                return true
        }
        this.sink.Move(x,y)
        return true
    }
    Stop() {
        this.active := false
        for button in this.held {
            try this.sink.Button(button, false)
        }
        this.held := Map()
    }
}

class MovementGesture {
    __New(threshold := 500, gap := 200) {
        this.threshold := threshold
        this.gap := gap
        this.Reset()
    }
    Reset() {
        this.since := -1
        this.last := -1
    }
    Feed(now) {
        if this.last < 0 || now-this.last > this.gap
            this.since := now
        this.last := now
        return now-this.since >= this.threshold
    }
}

class RecordingStore {
    static Save(recording, path) {
        content := "DIAMOND-REPLAY|1`n"
        for e in recording.events
            content .= Format("{:.3f}|{}|{}|{}|{}`n", e.t, e.x, e.y, e.kind, e.button)
        temp := path ".tmp"
        saveFile := FileOpen(temp, "w", "UTF-8-RAW")
        saveFile.Write(content)
        saveFile.Close()
        FileMove(temp, path, true)
    }
    static Load(path) {
        rec := MouseRecording()
        if !FileExist(path)
            return rec
        if FileGetSize(path) > 25000000
            throw Error("The saved recording is too large.")
        lines := StrSplit(StrReplace(FileRead(path, "UTF-8"), "`r"), "`n")
        if lines[1] != "DIAMOND-REPLAY|1"
            throw Error("Unrecognized recording format.")
        lastT := -1, held := Map()
        Loop lines.Length-1 {
            line := lines[A_Index+1]
            if line = ""
                continue
            p := StrSplit(line, "|")
            if p.Length != 5 || !IsNumber(p[1]) || !IsInteger(p[2]) || !IsInteger(p[3])
                throw Error("Invalid saved recording row.")
            t := Number(p[1]), x := Integer(p[2]), y := Integer(p[3]), kind := p[4], button := p[5]
            if t < lastT || t < 0 || t > 3600000 || Abs(x) > 100000 || Abs(y) > 100000
                throw Error("Invalid saved recording coordinates or timing.")
            if kind != "m" && kind != "d" && kind != "u"
                throw Error("Invalid saved mouse action.")
            if kind != "m" && button != "L" && button != "R"
                throw Error("Invalid saved mouse button.")
            if kind = "d" {
                if held.Has(button)
                    throw Error("Unbalanced saved mouse presses.")
                held[button] := true
                rec.clicks += 1
            } else if kind = "u" {
                if !held.Has(button)
                    throw Error("Unbalanced saved mouse releases.")
                held.Delete(button)
                rec.completedClicks += 1
            }
            rec.events.Push({t: t, x: x, y: y, kind: kind, button: button})
            lastT := t
            if rec.events.Length > 150000
                throw Error("The recording has too many samples.")
        }
        if held.Count || (rec.events.Length && rec.events[1].kind != "m")
            throw Error("The recording ended with an unfinished button hold.")
        return rec
    }
}
