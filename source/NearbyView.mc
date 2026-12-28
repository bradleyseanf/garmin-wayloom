import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

enum NearbyPage { LIVE, MENU, CREDITS, DETAILS }
enum MapChoice { SAVE_MAP, ROUTES, MAP_HELP, ATTRIBUTION, PAN_MAP, RETRY_FIX }
const MAP_CHOICES = ["Sync nearby map","Planned routes","Using maps","Map credits","Pan map","Retry GPS"];

// Keep the touch target well inside the round bezel and independent of GPS.
function hitsMapExit(x as Number,y as Number) as Boolean {
    return x >= 22 && x <= 112 && y >= 64 && y <= 150;
}

enum StreetAction { NONE, GET, REPLACE, WIDER }

function streetAction(hasArea as Boolean, outside as Boolean, empty as Boolean, zoom as Number) as StreetAction {
    if (!hasArea) { return GET; }
    if (outside) { return REPLACE; }
    if (empty && zoom > -2) { return WIDER; }
    return NONE;
}

class NearbyView extends Dial {
    private var sync as AreaSync;
    private var path as Footpath;
    private var map as NorthMap;
    private var streetName as StreetName;
    private var caption as Graphics.FontType;
    private var screen as NearbyPage = LIVE;
    private var clock as Timer.Timer;
    private var miles as Boolean;
    private var zoom as Number = 0;
    private var since as Number = 0;
    private var gps as Boolean = false;
    private var last as Number = 0;
    private var pin as StartPin;
    private var checkAt as Number = 0;
    private var prompt as GpsPrompt;
    private var fallbackUsed as Boolean = false;
    private var pan as MapPan;
    private var redraw as Timer.Timer;
    private var scheduled as Boolean = false;
    private var queued as Boolean = false;
    private var recenter as Boolean = false;
    private var notified as Boolean = false;
    private var street as StreetAction = NONE;
    private var pickedScale as Boolean = false;
    private var keyMenu as Array<MapChoice> = [];
    private var focus as Number = 0;
    private var axis as Number = 0;

    function initialize() {
        Dial.initialize();
        sync = new AreaSync();
        path = new Footpath();
        pin = new StartPin();
        prompt = new GpsPrompt();
        map = new NorthMap();
        map.square = true;
        streetName = new StreetName();
        caption = WatchUi.loadResource(Rez.Fonts.Caption) as Graphics.FontType;
        pan = new MapPan(map.window);
        redraw = new Timer.Timer();
        clock = new Timer.Timer();
        miles = System.getDeviceSettings().distanceUnits == System.UNIT_STATUTE;
    }

    function onShow() as Void {
        sync.show();
        pan.reset();
        axis = 0;
        queued = false;
        recenter = false;
        notified = false;
        street = NONE;
        fallbackUsed = false;
        since = Time.now().value();
        screen = LIVE;
        clock.start(method(:tick),1000,true);
        pin = new StartPin();
        map.dragging = false;
        prompt.start(since);
        // Start with the watch's normal acquisition policy. A cold start can
        // take several minutes. Do not continuously reset the receiver.
        gps = startDefaultPosition(method(:position));
        if (!gps) { gps = startPosition(method(:position)); fallbackUsed = true; }
        checkAt = since+2;
        readLatest();
    }

    function onHide() as Void {
        clock.stop();
        redraw.stop();
        scheduled = false;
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
        var now = Time.now().value();
        if (path.fix && (now < last || now-last > 15)) {
            path.fix = false;
            since = now;
            prompt.lost(now);
            WatchUi.requestUpdate();
        }
        if (path.fix) { return; }
        if (now >= checkAt) {
            checkAt = now+2;
            readLatest();
        }
        if (path.fix) { return; }
        if (prompt.tick(now)) { WatchUi.requestUpdate(); }
        if (now-since >= 100 && !fallbackUsed && !path.base && pin.until < now) {
            // Retry once with the best supported satellite configuration.
            // A second cold start is never scheduled automatically.
            retry();
            return;
        }
        if (pin.until != 0 && now > pin.until) {
            pin = new StartPin();
            WatchUi.requestUpdate();
        }
    }

    private function retry() as Void {
        var now = Time.now().value();
        if (!prompt.beginRetry(now,path.fix)) { return; }
        if (gps) { stopPosition(); }
        gps = startPosition(method(:position));
        fallbackUsed = true;
        since = now;
        readLatest();
        WatchUi.requestUpdate();
    }

    function back() as Boolean {
        if (screen == LIVE) {
            if (axis == 0) { System.exit(); }
            axis = 0;
            map.window.follow();
            frame();
            return true;
        }
        screen = screen == MENU ? LIVE : MENU;
        WatchUi.requestUpdate();
        return true;
    }

    function options() as Void {
        keyMenu = [];
        screen = screen == LIVE ? MENU : LIVE;
        WatchUi.requestUpdate();
    }

    // Keep the map alive while navigating buttons. Pushing a system menu
    // would stop the location feed and interrupt a pending map transfer.
    function openKeyMenu() as Boolean {
        if (screen == MENU && keyMenu.size() > 0) { return back(); }
        screen = MENU;
        keyMenu = [SAVE_MAP,ROUTES];
        if (map.window.canPan) { keyMenu.add(PAN_MAP); }
        if (!path.fix && prompt.available()) { keyMenu.add(RETRY_FIX); }
        keyMenu.add(MAP_HELP);
        keyMenu.add(ATTRIBUTION);
        focus = 0;
        frame();
        return true;
    }

    private function choose(item as MapChoice) as Void {
        if (item == ROUTES) {
            var view = new WayloomView();
            WatchUi.pushView(view,new WayloomInput(view),WatchUi.SLIDE_UP);
        } else if (item == MAP_HELP) { screen = DETAILS; }
        else if (item == ATTRIBUTION) { screen = CREDITS; }
        else {
            screen = LIVE;
            if (item == SAVE_MAP) { sync.checkPhone(map.outside); }
            else if (item == RETRY_FIX) { retry(); }
            else if (item == PAN_MAP) { axis = 1; }
        }
    }

    function keyChoice() as MapChoice? {
        return screen == MENU && keyMenu.size() > 0 ? keyMenu[focus] : null;
    }

    function key(key as WatchUi.Key) as Boolean {
        if (key == WatchUi.KEY_ESC) { return back(); }
        if (key == WatchUi.KEY_MENU) { return openKeyMenu(); }
        var step = key == WatchUi.KEY_UP ? -1 : key == WatchUi.KEY_DOWN ? 1 : 0;
        if (step == 0 && key != WatchUi.KEY_ENTER) { return false; }
        var item = keyChoice();
        if (item != null) {
            var count = keyMenu.size();
            if (step == 0) { choose(item); }
            else { focus = (focus+count+step)%count; }
        } else if (screen != LIVE) { return back(); }
        else if (axis != 0) {
            if (step == 0) { axis = 3-axis; }
            else { map.window.move(axis == 2 ? -step*80 : 0,axis == 1 ? -step*80 : 0,zoom); }
        } else if (step == 0 && !buttonsOnly) { zoomIn(); }
        else if (step == 0 || !hasMap()) { return openKeyMenu(); }
        else {
            pickedScale = true;
            if ((step < 0 && zoom < 2) || (step > 0 && zoom > -2)) { zoom -= step; }
        }
        frame();
        return true;
    }

    function zoomIn() as Void {
        if (screen != LIVE) { back(); return; }
        pickedScale = true;
        zoom = zoom < 2 ? zoom+1 : -2;
        WatchUi.requestUpdate();
    }

    function hasMap() as Boolean {
        return screen == LIVE && (sync.area != null || path.base);
    }

    // Fold all input received between display callbacks into the next frame.
    private function frame() as Void {
        if (!queued) {
            queued = true;
            WatchUi.requestUpdate();
        }
    }

    function moreStreets() as Void {
        scheduled = false;
        if (screen == LIVE && map.pending && !pan.moving) { frame(); }
    }

    function drag(kind as PanPhase,x as Number,y as Number) as Boolean {
        if (!hasMap()) { return false; }
        if (pan.drag(kind,x,y,zoom,System.getTimer())) { frame(); }
        return true;
    }

    function finishDrag(x as Number,y as Number) as Boolean {
        if (!hasMap()) { return false; }
        if (pan.release(x,y,zoom,System.getTimer())) { frame(); }
        return true;
    }

    function swipe(dir as WatchUi.SwipeDirection) as Boolean {
        if (!hasMap()) {
            if (dir == WatchUi.SWIPE_RIGHT) { return back(); }
            options();
            return true;
        }
        if (pan.swipe(dir,zoom,System.getTimer())) { frame(); }
        return true;
    }

    function flick(x as Number,y as Number,direction as Number) as Boolean {
        if (!hasMap()) { return false; }
        if (pan.flick(x,y,direction,zoom,System.getTimer())) { frame(); }
        return true;
    }

    function tap(x as Number, y as Number) as Void {
        if (y >= 390) { return; }
        if (screen == LIVE) {
            if (pan.consumeTap(System.getTimer())) { frame(); return; }
            if (hitsMapExit(x,y)) { back(); return; }
            if (sync.area == null && !path.base) {
                if (sync.percent < 0 && y >= 272 && x >= 82 && x <= 308) { sync.checkPhone(false); }
                else if (y < 200) { retry(); }
                else { options(); }
            } else if (street != NONE && x >= 86 && x <= 304 && y >= 218 && y < 270) {
                if (street == WIDER) {
                    if (zoom > -2) { zoom--; }
                    pickedScale = true;
                } else { sync.checkPhone(street == REPLACE); }
            } else if ((x >= 280 && x <= 366 && y >= 68 && y <= 150) ||
                       (recenter && x >= 150 && x < 280 && y >= 79 && y <= 138)) {
                var browsing = map.window.manual;
                map.window.follow();
                if (!browsing && !path.fix && sync.area != null) { sync.checkPhone(false); }
            } else if (y >= 270 && y <= 354 && x >= 40 && x <= 350) {
                if (x < 119) { pickedScale = true; if (zoom > -2) { zoom--; } }
                else if (x < 193) { map.window.follow(); }
                else if (x < 258) { pickedScale = true; if (zoom < 2) { zoom++; } }
                else { options(); }
            } else if (y <= 78) {
                // Starting the receiver must not move a browsed map.
                retry();
            } else if ((x-195).abs()+(y-195).abs() > 18) {
                // A precise one-tap alternative on firmware that sends only
                // long cardinal swipes instead of continuous drag events.
                map.window.move(195-x,195-y,zoom);
            } else { map.window.follow(); }
        } else if (screen == MENU) {
            if (keyMenu.size() > 0) {
                var row = (y-70)/69;
                var index = row + (focus < 4 ? 0 : focus-3);
                if (y >= 70 && row < 4 && index < keyMenu.size()) { choose(keyMenu[index]); }
                else { back(); }
            } else if (y >= 71 && y < 142) { choose(SAVE_MAP); }
            else if (y >= 142 && y < 211) { choose(ROUTES); }
            else if (y >= 211 && y < 279) { choose(MAP_HELP); }
            else if (y >= 279 && y < 346) { choose(ATTRIBUTION); }
            else { back(); }
        } else { back(); }
        WatchUi.requestUpdate();
    }

    private function row(dc as Dc, y as Number, text as String) as Void {
        capsule(dc,195,y,256,56,WELL);
        label(dc,195,y,small,text,INK);
    }

    private function info(dc as Dc) as Void {
        if (screen == MENU && keyMenu.size() > 0) {
            label(dc,195,43,small,"Wayloom "+(focus+1)+"/"+keyMenu.size(),ACCENT);
            var start = focus < 4 ? 0 : focus-3;
            for (var i = start; i < start+4 && i < keyMenu.size(); i++) {
                menuRow(dc,105+(i-start)*69,MAP_CHOICES[keyMenu[i]],i == focus);
            }
        } else if (screen == MENU) {
            label(dc,195,43,small,"Wayloom",ACCENT);
            row(dc,105,"Sync nearby map");
            row(dc,175,"Planned routes");
            row(dc,244,"Using maps");
            label(dc,195,310,small,"Map credits",SUBTLE);
        } else if (screen == DETAILS) {
            label(dc,195,59,small,"Offline maps",ACCENT);
            label(dc,195,114,small,"In Fieldpin, open Maps.",INK);
            label(dc,195,149,small,"Choose Use my area.",INK);
            label(dc,195,201,small,buttonsOnly ? "Up and Down zoom." : "Drag or tap to move.",SUBTLE);
            label(dc,195,236,small,buttonsOnly ? "Start opens the menu." : "Tap the target to follow.",SUBTLE);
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

    private function returnArrow(dc as Dc) as Void {
        // The bearing is relative to the north-up map, not a compass reading.
        var dx = map.window.targetX-map.window.x;
        var dy = map.window.targetY-map.window.y;
        var length = Math.sqrt(dx*dx+dy*dy).toFloat();
        if (length <= 0) { return; }
        var ax = dx/length;
        var ay = dy/length;
        var tipX = 322+15*ax;
        var tipY = 108+15*ay;
        line(dc,322-14*ax,108-14*ay,tipX,tipY,5,BLACK);
        line(dc,tipX,tipY,322+2*ax+12*ay,108+2*ay-12*ax,5,BLACK);
        line(dc,tipX,tipY,322+2*ax-12*ay,108+2*ay+12*ax,5,BLACK);
    }

    private function controls(dc as Dc) as Void {
        if (buttonsOnly || axis != 0) {
            capsule(dc,195,309,250,67,BLACK);
            if (axis == 0) {
                label(dc,195,295,small,"Start for menu",ACCENT);
                fit(dc,151,322,106,small,map.scaleText(miles),INK);
                map.scaleBar(dc,px(245),px(326),miles);
            } else {
                label(dc,195,295,small,axis == 1 ? "Pan north/south" : "Pan west/east",ACCENT);
                fit(dc,195,322,225,small,"Start to switch",INK);
                chip(dc,108,"Back to follow",INK);
            }
            return;
        }
        closeButton(dc);
        var browse = map.window.manual;
        disc(dc,322,108,31,browse ? ACCENT : 0x577369);
        disc(dc,322,108,29,browse ? ACCENT : BLACK);
        if (recenter) {
            capsule(dc,245,108,174,52,ACCENT);
            fit(dc,226,108,120,small,"Recenter",BLACK);
            returnArrow(dc);
        } else {
            locator(dc,322,108,browse ? BLACK : ACCENT);
            if (!browse && path.fix) { disc(dc,322,108,4,ACCENT); }
        }
        capsule(dc,195,308,268,64,BLACK);
        line(dc,79,308,103,308,5,zoom > -2 ? ACCENT : 0x70837F);
        fit(dc,155,299,86,small,map.scaleText(miles),INK);
        map.scaleBar(dc,px(155),px(323),miles);
        var plus = zoom < 2 ? ACCENT : 0x70837F;
        line(dc,213,308,237,308,5,plus);
        line(dc,225,296,225,320,5,plus);
        for (var i = -1; i <= 1; i++) { disc(dc,290+i*11,308,3.4f,INK); }
    }

    function onUpdate(dc as Dc) as Void {
        queued = false;
        street = NONE;
        begin(dc);
        if (screen != LIVE) { info(dc); return; }
        var area = sync.area;
        var text = sync.note;
        if (sync.percent >= 0) { text = "Saving "+sync.percent+"%"; }
        if (area == null && !path.base) {
            disc(dc,195,73,40,0x213C34);
            locator(dc,195,73,WARN);
            fit(dc,195,152,342,title,prompt.text(gps,path),prompt.available() ? WARN : INK);
            fit(dc,195,205,340,small,!gps ? "Check location access." :
                prompt.available() ? "Step outside for GPS." : "Your trail starts with GPS.",SUBTLE);
            fit(dc,195,243,338,small,text.length() == 0 ? "Save streets with Fieldpin." : text,INK);
            if (buttonsOnly) { button(dc,310,"Menu",ACCENT); }
            else {
                if (sync.percent < 0) { button(dc,310,"Get map",ACCENT); }
                else { row(dc,310,"Options"); }
                closeButton(dc);
            }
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
        map.dragging = pan.moving;
        map.draw(dc,point,area,zoom);
        recenter = point.base && map.window.offscreen(zoom);
        // Yield to touch events between finite batches of static geometry.
        if (map.pending && !scheduled) {
            scheduled = true;
            redraw.start(method(:moreStreets),50,false);
        }
        var state = prompt.text(gps,path);
        chip(dc,44,state,path.fix ? ACCENT : WARN);
        // Widen an empty first view automatically. Never override a chosen
        // scale or browse position, or zoom out because a batch is unfinished.
        var widen = map.empty && !map.outside && !pickedScale && !map.window.manual && zoom > -2;
        if (text.length() == 0 && !pan.moving && !widen) {
            street = streetAction(area != null,map.outside,map.empty,zoom);
            if (street == NONE) {
                if (point != path) { text = pin.caption; }
                else if (map.empty) { text = "No streets here"; }
            }
        }
        if (text.length() > 0) { chip(dc,246,text,INK); }
        else if (street == NONE && !pan.moving && !map.outside && path.fix && area != null) {
            // Tie the caption to the live, on-wrist position. Keep the
            // marker clear when a drag places it behind the label.
            var dotY = (map.window.targetY-map.window.y)*mapScale(zoom);
            if (!map.window.manual || dotY < 10 || dotY > 92) {
                var name = streetName.current(area,path);
                if (name != null) { drawStreet(dc,name,small,caption,px(246),px(322),px(40)); }
            }
        }
        if (street != NONE) {
            capsule(dc,195,246,204,46,ACCENT);
            fit(dc,195,246,188,small,street == GET ? "Get streets" :
                street == REPLACE ? "Update area" : "Zoom out",BLACK);
        }
        controls(dc);
        if (widen) { zoom--; frame(); }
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
        return view.key(evt.getKey());
    }
    function onMenu() as Boolean { return view.openKeyMenu(); }
    function onSwipe(evt as SwipeEvent) as Boolean {
        return view.swipe(evt.getDirection());
    }
    (:dragAPI)
    function onDrag(evt as DragEvent) as Boolean {
        var p = evt.getCoordinates();
        var kind = evt.getType();
        var phase = kind == WatchUi.DRAG_TYPE_START ? PAN_START :
            kind == WatchUi.DRAG_TYPE_CONTINUE ? PAN_CONTINUE : PAN_STOP;
        return view.drag(phase,(p[0]/view.scale).toNumber(),(p[1]/view.scale).toNumber());
    }
    function onHold(evt as ClickEvent) as Boolean {
        var p = evt.getCoordinates();
        return view.drag(PAN_START,(p[0]/view.scale).toNumber(),(p[1]/view.scale).toNumber());
    }
    function onRelease(evt as ClickEvent) as Boolean {
        var p = evt.getCoordinates();
        return view.finishDrag((p[0]/view.scale).toNumber(),(p[1]/view.scale).toNumber());
    }
    (:dragAPI)
    function onFlick(evt as FlickEvent) as Boolean {
        var p = evt.getCoordinates();
        return view.flick((p[0]/view.scale).toNumber(),(p[1]/view.scale).toNumber(),evt.getDirection());
    }
    function onBack() as Boolean { return view.back(); }
}
