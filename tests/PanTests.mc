import Toybox.Test;
import Toybox.Lang;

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
