import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Position;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

enum NearbyPage { LIVE, MENU, CREDITS, DETAILS }

// Keep the touch target well inside the round bezel and independent of GPS.
function hitsMapExit(x as Number,y as Number) as Boolean {
    return x >= 22 && x <= 112 && y >= 64 && y <= 150;
}

class NearbyView extends Dial {
    private var sync as AreaSync;
    private var path as Footpath;
    private var map as NorthMap;
    private var screen as NearbyPage = LIVE;
    private var clock as Timer.Timer;
    private var miles as Boolean;
    private var zoom as Number = 0;
    private var since as Number = 0;
    private var gps as Boolean = false;
    private var last as Number = 0;
    private var pin as StartPin;
    private var checkAt as Number = 0;
    private var allowRetry as Number = 0;
    private var waitingOutside as Boolean = false;

    function initialize() {
        Dial.initialize();
        sync = new AreaSync();
        path = new Footpath();
        pin = new StartPin();
        map = new NorthMap();
        clock = new Timer.Timer();
        miles = System.getDeviceSettings().distanceUnits == System.UNIT_STATUTE;
    }

    function onShow() as Void {
        sync.show();
        since = Time.now().value();
        screen = LIVE;
        clock.start(method(:tick),1000,true);
        pin = new StartPin();
        waitingOutside = false;
        gps = startPosition(method(:position));
        allowRetry = since+12;
        checkAt = since+2;
        readLatest();
    }

    function onHide() as Void {
        clock.stop();
        sync.hide();
        if (gps) { stopPosition(); }
        gps = false;
        path.fix = false;
    }

    private function readLatest() as Void {
        if (!gps || path.fix) { return; }
        // Some firmware reports a cached point before the first event, or
        // omits the initial callback. Never promote an undated cache entry.
        try { usePosition(Position.getInfo(),false); }
        catch (e) { /* Continue listening for the next watch update. */ }
    }

    function position(info as Position.Info) as Void {
        usePosition(info,true);
    }

    private function usePosition(info as Position.Info, event as Boolean) as Void {
        var coords = info.position;
        var when = info.when;
        var now = Time.now().value();
        if (!gps || coords == null) { return; }
        var pair = coords.toDegrees();
        var stamp = when == null ? null : when.value();
        if (freshFix(info.accuracy,stamp,now) && (event || (stamp != null && stamp >= now-5))) {
            if (stamp != null && stamp < last) { return; }
            path.locate(pair[0],pair[1],true);
            if (path.fix) { last = stamp == null ? now : stamp; }
        } else if (path.base || !pin.reading(info.accuracy,stamp,now,pair[0],pair[1])) { return; }
        if (screen == LIVE) { WatchUi.requestUpdate(); }
    }

    function tick() as Void {
        sync.tick();
        var now = Time.now().value();
        if (path.fix && (now < last || now-last > 15)) {
            path.fix = false;
            since = now;
            waitingOutside = false;
            WatchUi.requestUpdate();
        }
        if (path.fix) { return; }
        if (now >= checkAt) {
            checkAt = now+2;
            readLatest();
        }
        if (now-since >= 25 && !waitingOutside) {
            waitingOutside = true;
            WatchUi.requestUpdate();
        }
        if (pin.until != 0 && now > pin.until) {
            pin = new StartPin();
            WatchUi.requestUpdate();
        }
    }

    private function retry() as Void {
        var now = Time.now().value();
        if (path.fix || now < allowRetry) { return; }
        if (gps) { stopPosition(); }
        gps = startPosition(method(:position));
        allowRetry = now+20;
        since = now;
        waitingOutside = false;
        readLatest();
        WatchUi.requestUpdate();
    }

    function back() as Boolean {
        if (screen == LIVE) {
            System.exit();
        }
        screen = screen == MENU ? LIVE : MENU;
        WatchUi.requestUpdate();
        return true;
    }

    function options() as Void {
        screen = screen == LIVE ? MENU : LIVE;
        WatchUi.requestUpdate();
    }

    function zoomIn() as Void {
        if (screen != LIVE) { back(); return; }
        zoom = (zoom+1)%3;
        WatchUi.requestUpdate();
    }

    function tap(x as Number, y as Number) as Void {
        if (screen == LIVE) {
            if (hitsMapExit(x,y)) { back(); return; }
            if (sync.area == null && !path.base) {
                if (sync.percent < 0 && y >= 272 && x >= 82 && x <= 308) { sync.checkPhone(); }
                else if (y < 193 && (waitingOutside || !gps)) { retry(); }
                else { options(); }
            } else if (y > 275) {
                if (x < 220 && sync.area == null) { sync.checkPhone(); }
                else { options(); }
            } else if (y <= 70 && !path.fix && (waitingOutside || !gps)) { retry(); }
            else { zoomIn(); }
        } else if (screen == MENU) {
            if (y >= 71 && y < 142) {
                sync.checkPhone();
                screen = LIVE;
            } else if (y >= 142 && y < 211) {
                var view = new WayloomView();
                WatchUi.pushView(view,new WayloomInput(view),WatchUi.SLIDE_UP);
            } else if (y >= 211 && y < 279) { screen = DETAILS; }
            else if (y >= 279 && y < 346) { screen = CREDITS; }
            else { back(); }
        } else { back(); }
        WatchUi.requestUpdate();
    }

    private function row(dc as Dc, y as Number, text as String) as Void {
        capsule(dc,195,y,256,56,WELL);
        label(dc,195,y,small,text,INK);
    }

    private function info(dc as Dc) as Void {
        if (screen == MENU) {
            label(dc,195,43,small,"Wayloom",ACCENT);
            row(dc,105,"Sync nearby map");
            row(dc,175,"Planned routes");
            row(dc,244,"Using maps");
            label(dc,195,310,small,"Map credits",SUBTLE);
        } else if (screen == DETAILS) {
            label(dc,195,59,small,"Offline maps",ACCENT);
            label(dc,195,114,small,"In Fieldpin, open Maps.",INK);
            label(dc,195,149,small,"Choose Use my area.",INK);
            label(dc,195,208,small,"North is up.",SUBTLE);
            label(dc,195,242,small,"Tap the map to zoom.",SUBTLE);
            label(dc,195,306,small,"Back",ACCENT);
        } else {
            label(dc,195,58,small,"Map credits",ACCENT);
            label(dc,195,111,small,"OpenFreeMap",INK);
            label(dc,195,153,small,"© OpenMapTiles",INK);
            label(dc,195,195,small,"© OpenStreetMap",INK);
            label(dc,195,228,small,"contributors",INK);
            label(dc,195,265,small,"ODbL",SUBTLE);
            label(dc,195,316,small,"Back",ACCENT);
        }
    }

    private function finding() as String {
        if (!gps) { return "Allow GPS"; }
        return waitingOutside ? "Waiting for GPS" : "Finding GPS";
    }

    private function closeButton(dc as Dc) as Void {
        disc(dc,68,108,31,0x577369);
        disc(dc,68,108,29,BLACK);
        line(dc,58,98,78,118,5,INK);
        line(dc,78,98,58,118,5,INK);
    }

    function onUpdate(dc as Dc) as Void {
        begin(dc);
        if (screen != LIVE) { info(dc); return; }
        var area = sync.area;
        var text = sync.note;
        if (sync.percent >= 0) { text = "Saving "+sync.percent+"%"; }
        if (area == null && !path.base) {
            disc(dc,195,73,42,0x213C34);
            disc(dc,195,73,29,0x355944);
            disc(dc,195,73,16,INK);
            disc(dc,195,73,11,0x269DF2);
            fit(dc,195,155,340,title,text.length() == 0 ? finding() : text,INK);
            fit(dc,195,210,340,small,waitingOutside ? "Step outside for GPS." : "Your trail starts with GPS.",SUBTLE);
            fit(dc,195,245,338,small,"Save streets with Fieldpin.",INK);
            if (sync.percent < 0) { button(dc,310,"Get map",ACCENT); }
            else { row(dc,310,"Options"); }
            closeButton(dc);
            return;
        }
        var point = path;
        if (!path.base && area != null) {
            var hint = sync.estimate;
            var now = Time.now().value();
            if (hint != null) {
                pin.fromPhone(area,hint,now);
                sync.estimate = null;
            }
            if (pin.usable(area,now)) { point = pin.point; }
        }
        map.draw(dc,point,area,zoom);
        if (point != path) {
            dc.setPenWidth(px(3));
            paint(dc,BLACK);
            dc.drawCircle(px(195),px(195),px(24));
            paint(dc,INK);
            dc.drawCircle(px(195),px(195),px(21));
            disc(dc,195,195,8,0x269DF2);
        }
        closeButton(dc);
        if (text.length() == 0) {
            if (point != path) { text = pin.caption; }
            else if (!path.fix && path.base) { text = "GPS lost"; }
            else if (!path.fix) { text = waitingOutside ? "Saved area" : finding(); }
            else if (map.outside) { text = "Outside map"; }
            else if (area == null) { text = "Live trail"; }
            else { text = "N"; }
        }
        var wide = dc.getTextWidthInPixels(text,small)/scale+34;
        if (wide < 46) { wide = 46; }
        capsule(dc,195,44,wide,44,BLACK);
        fit(dc,195,44,206,small,text,text.equals("N") ? INK : ACCENT);
        capsule(dc,195,318,211,68,BLACK);
        if (area == null) {
            label(dc,167,318,small,"Get map",ACCENT);
        } else if (path.base && map.outside) {
            fit(dc,167,318,128,small,measure(path.distance,miles),ACCENT);
        } else {
            label(dc,167,308,small,map.scaleText(miles),INK);
            map.scaleBar(dc,px(167),px(336),miles);
        }
        for (var i = -1; i <= 1; i++) {
            capsule(dc,259,318+i*10,29,4,ACCENT);
        }
    }
}

class NearbyInput extends WatchUi.BehaviorDelegate {
    private var view as NearbyView;
    function initialize(screen as NearbyView) {
        BehaviorDelegate.initialize();
        view = screen;
    }
    function onTap(evt as ClickEvent) as Boolean {
        var p = evt.getCoordinates();
        view.tap((p[0]/view.scale).toNumber(),(p[1]/view.scale).toNumber());
        return true;
    }
    function onKey(evt as KeyEvent) as Boolean {
        if (evt.getKey() == WatchUi.KEY_ESC) { return view.back(); }
        if (evt.getKey() != WatchUi.KEY_ENTER) { return false; }
        view.zoomIn();
        return true;
    }
    function onSwipe(evt as SwipeEvent) as Boolean {
        if (evt.getDirection() == WatchUi.SWIPE_RIGHT) { return view.back(); }
        view.options();
        return true;
    }
    function onBack() as Boolean { return view.back(); }
}
