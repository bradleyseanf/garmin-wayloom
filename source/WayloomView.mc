import Toybox.Application.Storage;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Position;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

enum Page { OVERVIEW, OPTIONS, MAP_INFO, TRANSFER, TRACK, REMOVE, NOTICE, FINISH }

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
    private var focus as Number = -1;

    function initialize() {
        PhoneView.initialize();
        canvas = new MapCanvas();
        timer = new Timer.Timer();
        miles = System.getDeviceSettings().distanceUnits == System.UNIT_STATUTE;
        var selected = Storage.getValue("current");
        if (selected instanceof Number && selected >= 1 && selected <= SLOT_COUNT) { slot = selected; }
        var loaded = parseCourse(stored(slot));
        if (loaded == null) {
            slot = 0;
            for (var i = 1; i <= SLOT_COUNT; i++) {
                loaded = parseCourse(stored(i));
                if (loaded != null) { slot = i; break; }
            }
        }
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
        gps = startPosition(method(:position));
        if (!gps) { alert("GPS unavailable","Check permissions"); }
        WatchUi.requestUpdate();
    }

    private function stopGPS() as Void {
        if (gps) {
            gps = false;
            stopPosition();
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
        if (page == TRACK && fixTime != 0 && Time.now().value()-fixTime > 15) {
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
        if (slot > 0) { page = OPTIONS; }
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
        if (page == TRANSFER) { alert("No route received","Open Maps in Fieldpin"); }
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

    private function openGuide() as Void {
        if (slot == 0 || course.track.x.size() < 2) { beginTransfer(); return; }
        guide = new Guide(course);
        zoom = 0;
        lastCue = -1;
        startGPS();
    }

    private function removeCurrent() as Void {
        if (slot == 0) { return; }
        try {
            Storage.deleteValue(slot);
            for (var i = 1; i <= SLOT_COUNT; i++) {
                var other = parseCourse(stored(i));
                if (other != null) { loadSlot(i,other); return; }
            }
            loadSlot(0,new Course());
        } catch(e) { alert("Could not remove","Try again"); }
    }

    function key(key as WatchUi.Key) as Boolean {
        if (key == WatchUi.KEY_ESC) { return back(); }
        if (key == WatchUi.KEY_ENTER) { primary(); return true; }
        var step = key == WatchUi.KEY_UP ? -1 : key == WatchUi.KEY_DOWN ? 1 : 0;
        if (key == WatchUi.KEY_MENU && page == OVERVIEW) {
            focus = 0;
            page = OPTIONS;
        } else if (step == 0) { return false; }
        else if (page == OVERVIEW) {
            if (slot > 0) { browse(step); }
            else { page = OPTIONS; }
            focus = 0;
        } else if (page == OPTIONS) {
            var n = slot > 0 ? 3 : 2;
            focus = focus < 0 ? 0 : (focus+n+step)%n;
        } else if (page == TRACK) {
            zoom = (zoom+ZOOMS.size()+step)%ZOOMS.size();
        } else { return false; }
        WatchUi.requestUpdate();
        return true;
    }

    function primary() as Void {
        if (page == OVERVIEW) { openGuide(); }
        else if (page == TRACK) { zoom = (zoom+1)%ZOOMS.size(); }
        else if (page == OPTIONS) {
            if (focus == 1) { page = MAP_INFO; }
            else if (focus == 2 && slot > 0) { page = REMOVE; }
            else { beginTransfer(); }
        }
        else if (page == REMOVE && focus == 2) { removeCurrent(); }
        else { back(); }
        WatchUi.requestUpdate();
    }

    function swipe(d as SwipeDirection) as Void {
        if (d == WatchUi.SWIPE_RIGHT) { back(); return; }
        if (page == OVERVIEW) {
            if (d == WatchUi.SWIPE_LEFT && slot > 0) {
                browse(1);
            } else { page = OPTIONS; }
        } else if (page == TRACK) { zoom = (zoom+1)%ZOOMS.size(); }
        else { back(); }
        WatchUi.requestUpdate();
    }

    function back() as Boolean {
        if (page == OVERVIEW) {
            WatchUi.popView(WatchUi.SLIDE_RIGHT);
            return true;
        }
        if (page == TRACK) { stopGPS(); }
        if (page == TRANSFER) { waiting = 0; session = 0; transfer = null; }
        page = (page == MAP_INFO || page == REMOVE) ? OPTIONS : OVERVIEW;
        WatchUi.requestUpdate();
        return true;
    }

    function tap(x as Number, y as Number) as Void {
        if (y >= 390) { return; }
        if (page == OVERVIEW) {
            if (slot == 0) {
                if (y >= 213 && y < 299) { beginTransfer(); }
                else if (y >= 299) { back(); }
            } else if (y > 276 && x >= 63 && x <= 221) { openGuide(); }
            else if (y < 96) { browse(1); }
            else { page = OPTIONS; }
        } else if (page == OPTIONS) {
            focus = -1;
            if (y >= 75 && y <= 142) { beginTransfer(); }
            else if (y >= 148 && y <= 210) { page = MAP_INFO; }
            else if (y >= 215 && y <= 276 && slot > 0) { page = REMOVE; }
            else { back(); }
        } else if (page == REMOVE) {
            if (y >= 265 && x > 80 && x < 310 && slot > 0) { removeCurrent(); }
            else { back(); }
        } else if (page == TRACK) {
            zoom = (zoom+1)%ZOOMS.size();
        } else { back(); }
        WatchUi.requestUpdate();
    }

    private function overview(dc as Dc) as Void {
        if (course.track.x.size() < 2) {
            label(dc,195,88,body,"Planned routes",INK);
            label(dc,195,152,small,"Send a route from",SUBTLE);
            label(dc,195,183,small,"Maps in Fieldpin",SUBTLE);
            capsule(dc,195,254,248,67,ACCENT);
            label(dc,195,254,body,"Receive route",BLACK);
            label(dc,195,326,small,"Back",INK);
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

    private function options(dc as Dc) as Void {
        fit(dc,195,47,220,small,course.title,ACCENT);
        menuRow(dc,108,"Receive route",focus == 0);
        menuRow(dc,178,"Map info",focus == 1);
        if (slot > 0) { menuRow(dc,245,"Remove route",focus == 2); }
        label(dc,195,314,small,"Back",ACCENT);
    }

    private function info(dc as Dc) as Void {
        label(dc,195,53,small,"Map info",ACCENT);
        label(dc,195,108,small,buttonsOnly ? "Up and Down for routes." : "Swipe left for next route.",INK);
        label(dc,195,143,small,buttonsOnly ? "Start to zoom on the go." : "Tap to zoom on the go.",INK);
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

        var bottom = searching ? "Go outdoors" : (guide.off ? "Rejoin route" : measure(course.total-guide.along,miles)+" left");
        capsule(dc,195,323,227,57,BLACK);
        fit(dc,195,323,206,small,bottom,INK);
    }

    function onUpdate(dc as Dc) as Void {
        begin(dc);
        if (page == OVERVIEW) { overview(dc); }
        else if (page == OPTIONS) { options(dc); }
        else if (page == MAP_INFO) { info(dc); }
        else if (page == TRACK) { navigation(dc); }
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
