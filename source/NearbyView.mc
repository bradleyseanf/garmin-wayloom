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
    private var fallbackUsed as Boolean = false;
    private var dragActive as Boolean = false;
    private var dragX as Number = 0;
    private var dragY as Number = 0;
    private var moved as Boolean = false;
    private var lastMotion as Number = -1000;
    private var drawAt as Number = 0;
    private var notified as Boolean = false;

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
        dragActive = false;
        notified = false;
        fallbackUsed = false;
        since = Time.now().value();
        screen = LIVE;
        clock.start(method(:tick),1000,true);
        pin = new StartPin();
        map.dragging = false;
        waitingOutside = false;
        // Start with the watch's normal acquisition policy. A cold start can
        // take several minutes. Do not continuously reset the receiver.
        gps = startDefaultPosition(method(:position));
        if (!gps) { gps = startPosition(method(:position)); fallbackUsed = true; }
        allowRetry = since+20;
        checkAt = since+2;
        readLatest();
    }

    function onHide() as Void {
        clock.stop();
        sync.hide();
        map.discard();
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
            if (path.fix) {
                last = stamp == null ? now : stamp;
                if (!notified) {
                    notified = true;
                    pulse();
                }
            }
        } else if (path.base || !pin.reading(info.accuracy,stamp,now,pair[0],pair[1])) { return; }
        if (screen == LIVE) { WatchUi.requestUpdate(); }
    }

    function tick() as Void {
        sync.tick();
        if (map.pending && screen == LIVE) { WatchUi.requestUpdate(); }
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
        if (path.fix) { return; }
        if (now-since >= 100 && !fallbackUsed && !path.base && pin.until < now) {
            // Retry once with the best supported satellite configuration.
            // A second cold start is never scheduled automatically.
            retry();
            return;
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
        fallbackUsed = true;
        allowRetry = now+30;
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
        zoom = zoom < 2 ? zoom+1 : -2;
        WatchUi.requestUpdate();
    }

    function hasMap() as Boolean {
        return screen == LIVE && (sync.area != null || path.base);
    }

    private function recentGesture() as Boolean {
        var elapsed = System.getTimer()-lastMotion;
        return elapsed >= 0 && elapsed < 250;
    }

    private function shift(dx as Number,dy as Number) as Void {
        map.window.move(dx,dy,zoom);
        lastMotion = System.getTimer();
        // Coalesce intermediate drags on a dense area, keeping the final
        // touch position even if a frame is skipped.
        if (lastMotion >= drawAt || lastMotion < drawAt-1000) {
            drawAt = lastMotion+55;
            WatchUi.requestUpdate();
        }
    }

    function drag(kind as WatchUi.DragType,x as Number,y as Number) as Boolean {
        if (!hasMap()) { return false; }
        if (kind == WatchUi.DRAG_TYPE_START) {
            dragActive = true;
            moved = false;
            dragX = x;
            dragY = y;
            return true;
        }
        if (!dragActive) {
            if (kind == WatchUi.DRAG_TYPE_CONTINUE && !recentGesture()) {
                dragActive = true;
                moved = false;
                dragX = x;
                dragY = y;
                return true;
            }
            return recentGesture();
        }
        if (moved || (x-dragX).abs()+(y-dragY).abs() >= 5) {
            moved = true;
            shift(x-dragX,y-dragY);
            dragX = x;
            dragY = y;
        }
        if (kind == WatchUi.DRAG_TYPE_STOP) {
            dragActive = false;
            if (moved) { WatchUi.requestUpdate(); }
        }
        return true;
    }

    function finishDrag(x as Number,y as Number) as Boolean {
        if (dragActive) {
            drag(WatchUi.DRAG_TYPE_STOP,x,y);
            if (moved) { return true; }
        }
        return recentGesture();
    }

    function swipe(dir as WatchUi.SwipeDirection) as Boolean {
        if (!hasMap()) {
            if (dir == WatchUi.SWIPE_RIGHT) { return back(); }
            options();
            return true;
        }
        if (dragActive) {
            dragActive = false;
            if (moved) { WatchUi.requestUpdate(); return true; }
        }
        if (recentGesture()) { return true; }
        if (dir == WatchUi.SWIPE_RIGHT) { shift(105,0); }
        else if (dir == WatchUi.SWIPE_LEFT) { shift(-105,0); }
        else if (dir == WatchUi.SWIPE_UP) { shift(0,-105); }
        else { shift(0,105); }
        return true;
    }

    function flick(x as Number,y as Number,direction as Number) as Boolean {
        if (!hasMap()) { return false; }
        if (finishDrag(x,y)) { return true; }
        if (direction < 45 || direction >= 315) { return swipe(WatchUi.SWIPE_UP); }
        if (direction < 135) { return swipe(WatchUi.SWIPE_RIGHT); }
        if (direction < 225) { return swipe(WatchUi.SWIPE_DOWN); }
        return swipe(WatchUi.SWIPE_LEFT);
    }

    function tap(x as Number, y as Number) as Void {
        if (screen == LIVE) {
            if (recentGesture()) { return; }
            if (hitsMapExit(x,y)) { back(); return; }
            if (sync.area == null && !path.base) {
                if (sync.percent < 0 && y >= 272 && x >= 82 && x <= 308) { sync.checkPhone(); }
                else if (y < 200) { retry(); }
                else { options(); }
            } else if (x >= 280 && x <= 366 && y >= 68 && y <= 150) {
                var browsing = map.window.manual;
                map.window.follow();
                if (!browsing && !path.fix && sync.area != null) { sync.checkPhone(); }
            } else if (y >= 270 && y <= 354 && x >= 40 && x <= 350) {
                if (x < 119) { if (zoom > -2) { zoom--; } }
                else if (x < 193) { map.window.follow(); }
                else if (x < 258) { if (zoom < 2) { zoom++; } }
                else { options(); }
            } else if (y <= 78) {
                if (!path.fix) { retry(); }
                map.window.follow();
            } else if ((x-195).abs()+(y-195).abs() > 18) {
                // A precise one-tap alternative on firmware that sends only
                // long cardinal swipes instead of continuous drag events.
                map.window.move(195-x,195-y,zoom);
            } else { map.window.follow(); }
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
            label(dc,195,201,small,"Drag or tap to move.",SUBTLE);
            label(dc,195,236,small,"Tap the target to follow.",SUBTLE);
            label(dc,195,268,small,"Blue means GPS ready.",SUBTLE);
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

    private function locator(dc as Dc,x as Number,y as Number,color as Number) as Void {
        paint(dc,color);
        dc.setPenWidth(px(4));
        dc.drawCircle(px(x),px(y),px(12));
        for (var i = -1; i <= 1; i += 2) {
            line(dc,x+i*12,y,x+i*19,y,4,color);
            line(dc,x,y+i*12,x,y+i*19,4,color);
        }
    }

    private function chip(dc as Dc,y as Number,text as String,color as Number) as Void {
        var width = dc.getTextWidthInPixels(text,small)/scale+34;
        if (width > 224) { width = 224; }
        capsule(dc,195,y,width,44,BLACK);
        fit(dc,195,y,196,small,text,color);
    }

    private function controls(dc as Dc) as Void {
        closeButton(dc);
        var browse = map.window.manual;
        disc(dc,322,108,31,browse ? ACCENT : 0x577369);
        disc(dc,322,108,29,browse ? ACCENT : BLACK);
        locator(dc,322,108,browse ? BLACK : ACCENT);
        if (!browse && path.fix) { disc(dc,322,108,4,ACCENT); }
        capsule(dc,195,308,268,64,BLACK);
        line(dc,79,308,103,308,5,zoom > -2 ? ACCENT : 0x70837F);
        fit(dc,155,299,78,small,map.scaleText(miles),INK);
        map.scaleBar(dc,px(155),px(323),miles);
        var plus = zoom < 2 ? ACCENT : 0x70837F;
        line(dc,213,308,237,308,5,plus);
        line(dc,225,296,225,320,5,plus);
        for (var i = -1; i <= 1; i++) { disc(dc,290+i*11,308,3.4f,INK); }
    }

    function onUpdate(dc as Dc) as Void {
        begin(dc);
        if (screen != LIVE) { info(dc); return; }
        var area = sync.area;
        var text = sync.note;
        if (sync.percent >= 0) { text = "Saving "+sync.percent+"%"; }
        if (area == null && !path.base) {
            disc(dc,195,73,40,0x213C34);
            locator(dc,195,73,WARN);
            fit(dc,195,152,342,title,finding(),INK);
            fit(dc,195,205,340,small,!gps ? "Check location access." :
                waitingOutside ? "Step outside for GPS." : "Your trail starts with GPS.",SUBTLE);
            fit(dc,195,243,338,small,text.length() == 0 ? "Save streets with Fieldpin." : text,INK);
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
        map.dragging = dragActive && moved;
        map.draw(dc,point,area,zoom);
        if (map.pending) { WatchUi.requestUpdate(); }
        var state = path.fix ? "GPS ready" : path.base && gps ? "GPS lost" : finding();
        chip(dc,44,state,path.fix ? ACCENT : WARN);
        if (text.length() == 0) {
            if (point != path) { text = pin.caption; }
            else if (map.outside) { text = "Outside map"; }
            else if (area == null) { text = measure(path.distance,miles); }
        }
        if (text.length() > 0) { chip(dc,246,text,INK); }
        controls(dc);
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
        return view.swipe(evt.getDirection());
    }
    function onDrag(evt as DragEvent) as Boolean {
        var p = evt.getCoordinates();
        return view.drag(evt.getType(),(p[0]/view.scale).toNumber(),(p[1]/view.scale).toNumber());
    }
    function onHold(evt as ClickEvent) as Boolean {
        var p = evt.getCoordinates();
        return view.drag(WatchUi.DRAG_TYPE_START,(p[0]/view.scale).toNumber(),(p[1]/view.scale).toNumber());
    }
    function onRelease(evt as ClickEvent) as Boolean {
        var p = evt.getCoordinates();
        return view.finishDrag((p[0]/view.scale).toNumber(),(p[1]/view.scale).toNumber());
    }
    function onFlick(evt as FlickEvent) as Boolean {
        var p = evt.getCoordinates();
        return view.flick((p[0]/view.scale).toNumber(),(p[1]/view.scale).toNumber(),evt.getDirection());
    }
    function onBack() as Boolean { return view.back(); }
}
