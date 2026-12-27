import Toybox.Application.Storage;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Position;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

enum Page { OVERVIEW, OPTIONS, MAP_INFO, TRANSFER, TRACK, DEMO, REMOVE, NOTICE, FINISH }

function freshFix(quality as Position.Quality, stamp as Number?, now as Number) as Boolean {
    return (quality == Position.QUALITY_GOOD || quality == Position.QUALITY_USABLE) &&
        (stamp == null || (stamp >= now-15 && stamp <= now+10));
}

class WayloomView extends PhoneView {
    private var course as Course;
    private var guide as Guide;
    private var canvas as MapCanvas;
    private var page as Page = OVERVIEW;
    private var slot as Number = 0;
    private var zoom as Number = 0;
    private var miles as Boolean;
    private var timer as Timer.Timer;
    private var gps as Boolean = false;
    private var fixTime as Number = 0;
    private var lastCue as Number = -1;
    private var transfer as Transfer?;
    private var message as String = "";
    private var hint as String = "";
    private var destination as Number = -1;

    function initialize() {
        PhoneView.initialize();
        canvas = new MapCanvas();
        timer = new Timer.Timer();
        miles = System.getDeviceSettings().distanceUnits == System.UNIT_STATUTE;
        var selected = Storage.getValue("current");
        if (selected instanceof Number && selected >= 1 && selected <= SLOT_COUNT) { slot = selected; }
        var loaded = parseCourse(stored(slot));
        if (loaded == null && slot != 0) { slot = 0; loaded = parseCourse(exampleBytes()); }
        course = loaded != null ? loaded : new Course();
        guide = new Guide(course);
    }

    function onShow() as Void {
        listen();
        timer.start(method(:tick),1000,true);
        if (page == TRACK) { startGPS(); }
    }

    function onHide() as Void {
        stopGPS();
        timer.stop();
        unplug();
        transfer = null;
        if (page == TRANSFER) { page = OPTIONS; }
    }

    private function startGPS() as Void {
        fixTime = 0;
        page = TRACK;
        try {
            Position.enableLocationEvents(Position.LOCATION_CONTINUOUS,method(:position));
            gps = true;
        } catch (e) { alert("GPS unavailable","Check permissions"); }
        WatchUi.requestUpdate();
    }

    private function stopGPS() as Void {
        if (gps) {
            gps = false;
            Position.enableLocationEvents(Position.LOCATION_DISABLE,null);
        }
        fixTime = 0;
    }

    function position(info as Position.Info) as Void {
        if (!gps || page != TRACK) { return; }
        var fix = info.position;
        var stamp = info.when;
        var now = Time.now().value();
        if (fix == null || !freshFix(info.accuracy,stamp == null ? null : stamp.value(),now)) { return; }
        var coord = fix.toDegrees();
        var wasOff = guide.off;
        fixTime = now;
        guide.locate(course.xFor(coord[1]),course.yFor(coord[0]));
        if (guide.off && !wasOff) { pulse(); }
        if (!guide.off && guide.cue >= 0 && lastCue != guide.cue && guide.until <= 60) {
            lastCue = guide.cue;
            pulse();
        }
        if (!guide.off && guide.done) {
            stopGPS();
            page = FINISH;
            pulse();
        }
        WatchUi.requestUpdate();
    }

    function tick() as Void {
        expire(16);
        if (page == DEMO) {
            if (!guide.done) {
                guide.simulate(guide.along+3.0f);
                WatchUi.requestUpdate();
            }
        } else if (page == TRACK && fixTime != 0 && Time.now().value()-fixTime > 15) {
            fixTime = 0;
            WatchUi.requestUpdate();
        }
    }

    private function alert(titleText as String, info as String) as Void {
        page = NOTICE;
        message = titleText;
        hint = info;
        transfer = null;
        waiting = 0;
        session = 0;
        WatchUi.requestUpdate();
    }

    private function loadSlot(target as Number, newCourse as Course) as Void {
        slot = target;
        course = newCourse;
        guide = new Guide(course);
        Storage.setValue("current",slot);
        page = OVERVIEW;
        zoom = 0;
        WatchUi.requestUpdate();
    }

    private function browse(direction as Number) as Void {
        var next = slot;
        for (var i = 0; i < SLOT_COUNT; i++) {
            next = (next+direction+SLOT_COUNT+1)%(SLOT_COUNT+1);
            var data = stored(next);
            if (data == null || next == slot) { continue; }
            var candidate = parseCourse(data);
            if (candidate != null) { loadSlot(next,candidate); return; }
        }
        page = OPTIONS;
        WatchUi.requestUpdate();
    }

    private function beginTransfer() as Void {
        if (waiting > 0) { return; }
        destination = emptySlot();
        if (destination <= 0) { alert("Routes full","Remove a saved route"); return; }
        page = TRANSFER;
        session = 0;
        transfer = new Transfer();
        ask("sync",{});
        WatchUi.requestUpdate();
    }

    function failed() as Void {
        if (page == TRANSFER) { alert("No route received","Open Routes in Fieldpin"); }
    }

    function received(packet as Reply) as Void {
        if (page != TRANSFER) { return; }
        var job = transfer;
        if (job == null) { failed(); return; }
        if (job.id == 0) {
            if (!job.offer(packet)) { failed(); return; }
        } else if (!job.append(packet)) { alert("Transfer paused","Send the route again"); return; }
        if (job.received == job.pieces) {
            if (!job.complete()) { alert("Incomplete map","Send the route again"); return; }
            var next = parseCourse(job.data);
            if (next == null) { alert("Unsupported map","Update Fieldpin"); return; }
            try {
                Storage.setValue(destination,job.data);
                var saved = stored(destination);
                if (saved == null || !job.expected.equals(checksum(saved))) {
                    Storage.deleteValue(destination);
                    alert("Could not save","Check watch storage");
                    return;
                }
                loadSlot(destination,next);
                transfer = null;
            } catch (e) { alert("Could not save","Check watch storage"); return; }
            pulse();
            ask("done",{});
        } else { ask("part",{"i"=>job.received}); }
        WatchUi.requestUpdate();
    }

    private function openGuide(simulated as Boolean) as Void {
        if (course.track.x.size() < 2) { alert("No route","Receive from Fieldpin"); return; }
        guide = new Guide(course);
        zoom = 0;
        lastCue = -1;
        if (simulated) { page = DEMO; guide.simulate(0.0f); }
        else { startGPS(); }
        WatchUi.requestUpdate();
    }

    private function skipCue() as Void {
        if (guide.done) { guide.simulate(0.0f); }
        else if (guide.cue < 0) { guide.simulate(course.total); }
        else {
            var point = course.distance[course.turns[guide.cue]];
            if (point-guide.along > 50) { guide.simulate(point-40); }
            else { guide.simulate(point+4); }
        }
        WatchUi.requestUpdate();
    }

    function primary() as Void {
        if (page == OVERVIEW) { openGuide(false); }
        else if (page == TRACK) { zoom = (zoom+1)%ZOOMS.size(); }
        else if (page == DEMO) { skipCue(); }
        else if (page == OPTIONS) { beginTransfer(); }
        else { back(); }
        WatchUi.requestUpdate();
    }

    function swipe(d as SwipeDirection) as Void {
        if (page == OVERVIEW) {
            if (d == WatchUi.SWIPE_LEFT || d == WatchUi.SWIPE_RIGHT) {
                browse(d == WatchUi.SWIPE_LEFT ? 1 : -1);
            } else { page = OPTIONS; }
        } else if (page == TRACK || page == DEMO) { zoom = (zoom+1)%ZOOMS.size(); }
        else { back(); }
        WatchUi.requestUpdate();
    }

    function back() as Boolean {
        if (page == OVERVIEW) { return false; }
        if (page == TRACK) { stopGPS(); }
        if (page == TRANSFER) { waiting = 0; session = 0; transfer = null; }
        page = (page == MAP_INFO || page == REMOVE) ? OPTIONS : OVERVIEW;
        WatchUi.requestUpdate();
        return true;
    }

    function tap(x as Number, y as Number) as Void {
        if (page == OVERVIEW) {
            if (y > 276 && x >= 72 && x <= 218) { openGuide(false); }
            else if (y < 96) { browse(1); }
            else { page = OPTIONS; }
        } else if (page == OPTIONS) {
            if (y >= 75 && y <= 142) { beginTransfer(); }
            else if (y >= 148 && y <= 210) { openGuide(true); }
            else if (y >= 215 && y <= 276) { page = MAP_INFO; }
            else if (y >= 282 && slot > 0) { page = REMOVE; }
            else { back(); }
        } else if (page == REMOVE) {
            if (y >= 265 && x > 80 && x < 310 && slot > 0) {
                var example = parseCourse(exampleBytes());
                if (example != null) { Storage.deleteValue(slot); loadSlot(0,example); }
            } else { back(); }
        } else if (page == TRACK || page == DEMO) {
            if (page == DEMO && y < 100) { skipCue(); }
            else { zoom = (zoom+1)%ZOOMS.size(); }
        } else { back(); }
        WatchUi.requestUpdate();
    }

    private function overview(dc as Dc) as Void {
        if (course.track.x.size() < 2) {
            label(dc,195,147,title,"Wayloom",INK);
            button(dc,245,"Routes",ACCENT);
            return;
        }
        canvas.render(dc,course,null,-1);
        capsule(dc,195,56,222,77,BLACK);
        fit(dc,195,41,184,small,course.title,INK);
        label(dc,195,72,small,measure(course.total,miles),ACCENT);
        capsule(dc,145,321,150,66,ACCENT);
        label(dc,145,320,body,"Start",BLACK);
        disc(dc,267,321,34,BLACK);
        for (var i = -1; i <= 1; i++) {
            capsule(dc,267,321+i*10,31,4,INK);
        }
    }

    private function choice(dc as Dc,y as Number,name as String) as Void {
        capsule(dc,195,y,258,57,WELL);
        label(dc,195,y,small,name,INK);
    }

    private function options(dc as Dc) as Void {
        fit(dc,195,47,220,small,course.title,ACCENT);
        choice(dc,108,"Receive route");
        choice(dc,178,"Preview turns");
        choice(dc,245,"Map info");
        if (slot > 0) { label(dc,195,314,small,"Remove",WARN); }
        else { label(dc,195,314,small,"Example route",SUBTLE); }
    }

    private function info(dc as Dc) as Void {
        label(dc,195,53,small,"Map info",ACCENT);
        label(dc,195,108,small,"Swipe to switch routes.",INK);
        label(dc,195,143,small,"Tap to zoom on the go.",INK);
        label(dc,195,187,small,"Turns follow the track.",SUBTLE);
        label(dc,195,218,small,"No rerouting.",SUBTLE);
        if (course.base.size() > 0) {
            label(dc,195,272,small,"© OpenStreetMap",INK);
            label(dc,195,302,small,"contributors",INK);
            label(dc,195,333,small,"ODbL",ACCENT);
        } else { label(dc,195,286,small,"Route only",ACCENT); }
    }

    private function turnArrow(dc as Dc,dir as Number) as Void {
        if (dir == 3) {
            line(dc,149,75,149,43,5,ACCENT);
            line(dc,149,43,123,43,5,ACCENT);
            line(dc,123,43,123,67,5,ACCENT);
            line(dc,123,67,115,59,5,ACCENT);
            line(dc,123,67,131,59,5,ACCENT);
        } else {
            var side = dir == 1 ? -1 : 1;
            var x = 135+side*18;
            line(dc,135-side*11,76,135-side*11,55,6,ACCENT);
            line(dc,135-side*11,55,x,55,6,ACCENT);
            line(dc,x,55,x-side*13,42,6,ACCENT);
            line(dc,x,55,x-side*13,68,6,ACCENT);
        }
    }

    private function navigation(dc as Dc) as Void {
        var searching = page == TRACK && fixTime == 0;
        var distant = guide.off && guide.gap > 900;
        canvas.render(dc,course,searching || distant ? null : guide,searching || distant ? -1 : zoom);
        capsule(dc,195,59,228,70,BLACK);
        if (searching) { label(dc,195,59,small,"Finding GPS",INK); }
        else if (guide.off) {
            label(dc,195,45,small,"Off course",WARN);
            fit(dc,195,74,213,small,distant ? "Outside map" : measure(guide.gap,miles),INK);
        } else if (guide.done) { label(dc,195,59,body,"Finish",ACCENT); }
        else if (guide.cue < 0) { label(dc,195,59,small,"To finish",INK); }
        else {
            turnArrow(dc,course.directions[guide.cue]);
            fit(dc,222,59,126,body,measure(guide.until,miles),INK);
        }

        var bottom = page == DEMO ? "Preview" :
            (searching ? "Go outdoors" : (guide.off ? "Rejoin route" : measure(course.total-guide.along,miles)+" left"));
        capsule(dc,195,323,227,57,BLACK);
        fit(dc,195,323,206,small,bottom,page == DEMO ? ACCENT : INK);
    }

    function onUpdate(dc as Dc) as Void {
        begin(dc);
        if (page == OVERVIEW) { overview(dc); }
        else if (page == OPTIONS) { options(dc); }
        else if (page == MAP_INFO) { info(dc); }
        else if (page == TRACK || page == DEMO) { navigation(dc); }
        else if (page == TRANSFER) {
            var job = transfer;
            var done = (job != null && job.pieces > 0) ? (100*job.received)/job.pieces : 0;
            label(dc,195,88,body,"Receiving",INK);
            label(dc,195,165,title,done.toString()+"%",ACCENT);
            capsule(dc,195,221,237,13,WELL);
            if (done > 0) { line(dc,77,221,77+236*done/100,221,12,ACCENT); }
            button(dc,304,"Cancel",INK);
        } else if (page == REMOVE) {
            label(dc,195,110,body,"Remove route?",INK);
            fit(dc,195,177,320,body,course.title,ACCENT);
            label(dc,195,225,small,"From this watch",SUBTLE);
            button(dc,305,"Remove",WARN);
        } else if (page == FINISH) {
            label(dc,195,115,title,"Finish",ACCENT);
            fit(dc,195,177,312,body,course.title,INK);
            label(dc,195,224,small,measure(course.total,miles),SUBTLE);
            button(dc,305,"Done",ACCENT);
        } else {
            fit(dc,195,137,337,body,message,INK);
            fit(dc,195,203,333,small,hint,SUBTLE);
            button(dc,294,"Back",ACCENT);
        }
    }
}
