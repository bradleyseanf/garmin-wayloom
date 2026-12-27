import Toybox.Test;
import Toybox.Lang;
import Toybox.Graphics;
import Toybox.WatchUi;

(:test)
function followAfterDrag(logger as Logger) as Boolean {
    var b = unbase64("V00BAD1TbgLndZf7NAcBAAICY2RxcTKWcUCWcQ==");
    if (b == null) { return false; }
    var area = areaFrom(b);
    if (area == null) { return false; }
    var trail = new Footpath();
    var pan = new MapWindow();
    pan.locate(trail,area);
    Test.assert(!pan.manual && pan.x == 0 && pan.y == 0);
    pan.move(0,0,0);
    Test.assert(!pan.manual);
    pan.move(78,-39,0);
    Test.assert(pan.manual && (pan.x+100).abs()<0.01f && (pan.y-50).abs()<0.01f);
    // Getting a fix while browsing should not take the map out from under a finger.
    trail.locate(area.lat,area.lon,true);
    pan.locate(trail,area);
    Test.assert(pan.manual && !pan.outside && (pan.x+100).abs()<0.01f);
    trail.locate(area.lat+0.001d,area.lon,true);
    pan.locate(trail,area);
    Test.assert(pan.targetY < -110 && pan.y > 49);
    var meters = trail.distance;
    pan.move(9999,-9999,-2);
    Test.assert(pan.x == -area.radius && pan.y == area.radius);
    pan.follow();
    Test.assert(!pan.manual && pan.y == pan.targetY && pan.x == pan.targetX);
    Test.assert(trail.distance == meters && trail.xs.size() == 2);
    return true;
}

(:test)
function followOutsideSavedArea(logger as Logger) as Boolean {
    var trail = new Footpath();
    var pan = new MapWindow();
    trail.locate(1.0d,2.0d,true);
    trail.locate(1.001d,2.0d,true);
    pan.locate(trail,null);
    Test.assert(pan.x == trail.x && pan.y == trail.y);
    for (var zoom = -2; zoom <= 2; zoom++) {
        pan.follow();
        pan.move(-60,75,zoom);
        Test.assert(((pan.targetX-pan.x)*mapScale(zoom)+60).abs() < 0.01f);
        Test.assert(((pan.targetY-pan.y)*mapScale(zoom)-75).abs() < 0.01f);
    }
    var b = unbase64("V00BAD1TbgLndZf7NAcBAAICY2RxcTKWcUCWcQ==");
    if (b == null) { return false; }
    var area = areaFrom(b);
    if (area == null) { return false; }
    pan.locate(trail,area);
    Test.assert(!pan.manual && pan.outside && pan.targetY == pan.y);
    return true;
}

(:test)
function lonePointStaysVisible(logger as Logger) as Boolean {
    var trail = new Footpath();
    var pan = new MapWindow();
    trail.locate(0.0d,0.0d,true);
    pan.locate(trail,null);
    pan.move(240,160,2);
    Test.assert(!pan.manual && !pan.canPan && !pan.offscreen(2));
    trail.locate(0.001d,0.0d,true);
    pan.locate(trail,null);
    Test.assert(pan.canPan);
    // Both axes are inside the square, but the dot crosses the round bezel.
    pan.move(130,130,0);
    Test.assert(pan.manual && pan.offscreen(0));
    Test.assert(!pan.offscreen(-1));
    pan.follow();
    Test.assert(!pan.manual && !pan.offscreen(0));
    return true;
}

(:test)
function oneMovePerGesture(logger as Logger) as Boolean {
    var trail = new Footpath();
    trail.locate(1.0d,2.0d,true);
    trail.locate(1.001d,2.0d,true);
    var win = new MapWindow();
    win.locate(trail,null);
    var pan = new MapPan(win);
    Test.assert(!pan.drag(WatchUi.DRAG_TYPE_START,120,150,0,100));
    Test.assert(!pan.drag(WatchUi.DRAG_TYPE_CONTINUE,121,152,0,110));
    Test.assert(pan.drag(WatchUi.DRAG_TYPE_CONTINUE,159,150,0,135));
    Test.assert(pan.moving && (win.x+50).abs() < 0.01f);
    Test.assert(!pan.drag(WatchUi.DRAG_TYPE_START,150,150,0,145));
    Test.assert(pan.drag(WatchUi.DRAG_TYPE_STOP,198,150,0,190));
    Test.assert(!pan.moving && (win.x+100).abs() < 0.01f);
    Test.assert(!pan.release(120,150,0,200));
    Test.assert(!pan.flick(198,150,90,0,210));
    Test.assert(!pan.swipe(WatchUi.SWIPE_RIGHT,0,220));
    Test.assert(pan.consumeTap(225) && (win.x+100).abs() < 0.01f);
    Test.assert(!pan.consumeTap(600));
    Test.assert(pan.swipe(WatchUi.SWIPE_UP,0,700));
    var y = win.y;
    Test.assert(!pan.flick(120,120,0,0,710) && win.y == y);
    return true;
}

(:test)
function holdReleaseAndSecondDrag(logger as Logger) as Boolean {
    var b = unbase64("V00BAD1TbgLndZf7NAcBAAICY2RxcTKWcUCWcQ==");
    if (b == null) { return false; }
    var win = new MapWindow();
    win.locate(new Footpath(),areaFrom(b));
    var pan = new MapPan(win);
    pan.drag(WatchUi.DRAG_TYPE_START,120,150,0,1000);
    Test.assert(pan.release(159,150,0,1500));
    // A real new touch can start immediately after a completed gesture.
    pan.drag(WatchUi.DRAG_TYPE_START,159,150,0,1510);
    Test.assert(pan.drag(WatchUi.DRAG_TYPE_CONTINUE,198,150,0,1550));
    Test.assert(pan.release(159,150,0,1570));
    Test.assert((win.x+100).abs() < 0.01f && !pan.moving);
    return true;
}

(:test)
function sparseStreetsAndEmptyView(logger as Logger) as Boolean {
    var b = unbase64("V00BAD1TbgLndZf7NAcBAAICY2RxcTKWcUCWcQ==");
    if (b == null) { return false; }
    var area = areaFrom(b);
    if (area == null) { return false; }
    var screen = Graphics.createBufferedBitmap({:width=>180,:height=>180}).get() as Graphics.BufferedBitmap;
    var dc = screen.getDc();
    var trail = new Footpath();
    var map = new NorthMap();
    trail.locate(area.lat,area.lon,true);
    map.draw(dc,trail,area,0);
    Test.assert(map.empty && !map.pending && !map.outside);
    map.draw(dc,trail,area,-2);
    Test.assert(!map.empty && !map.pending);
    trail.locate(area.lat+462.0d/111195,area.lon-900.0d/area.factor,true);
    map.draw(dc,trail,area,0);
    Test.assert(!map.empty && !map.pending && !map.outside);
    map.dragging = true;
    map.window.move(280,0,0);
    map.draw(dc,trail,area,0);
    Test.assert(!map.pending && !map.empty && map.window.offscreen(0));
    map.dragging = false;
    map.window.follow();
    map.draw(dc,trail,area,0);
    Test.assert(!map.empty && !map.pending);
    map.discard();
    return true;
}

(:test)
function roundStreetVisibility(logger as Logger) as Boolean {
    // U-shaped road, straight diameter, and a lake surrounding the watch.
    // Every vertex is outside the bezel. All three bounds include the center.
    var around = areaFrom(unbase64("V00BAAAAAAAAAAAACAcBAAIEeYZ5hpxHhpzHeWTIeWRIhg=="));
    var across = areaFrom(unbase64("V00BAAAAAAAAAAAACAcBAAICeYaAgJwHgGQIgA=="));
    var lake = areaFrom(unbase64("V00BAAAAAAAAAAAACAcBAAMFeYZ5hpxHhpzHeWTIeWRIhpxHhg=="));
    if (around == null || across == null || lake == null) { return false; }
    var screen = Graphics.createBufferedBitmap({:width=>180,:height=>180}).get() as Graphics.BufferedBitmap;
    var dc = screen.getDc();
    var trail = new Footpath();
    var map = new NorthMap();
    map.draw(dc,trail,around,1);
    Test.assert(map.empty);
    map.draw(dc,trail,around,0);
    Test.assert(!map.empty);
    map.draw(dc,trail,across,2);
    Test.assert(!map.empty);
    map.draw(dc,trail,lake,2);
    Test.assert(!map.empty);
    map.discard();
    return true;
}
