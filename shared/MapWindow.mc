import Toybox.Lang;

// The center stays in local meters. Panning across the screen never edits
// a recorded position or changes the distance of a live trail.
class MapWindow {
    var x as Float = 0.0f;
    var y as Float = 0.0f;
    var targetX as Float = 0.0f;
    var targetY as Float = 0.0f;
    var manual as Boolean = false;
    var outside as Boolean = false;
    var canPan as Boolean = false;
    private var region as String = "";
    private var radius as Number = 0;

    function initialize() {}

    function locate(live as Footpath, regionMap as Neighborhood?) as Void {
        var key = regionMap == null ? "" : regionMap.digest;
        if (!key.equals(region)) { manual = false; region = key; }
        targetX = live.x;
        targetY = live.y;
        radius = 0;
        outside = false;
        if (regionMap != null) {
            targetX = 0.0f;
            targetY = 0.0f;
            radius = regionMap.radius;
            if (live.base) {
                targetX = (longitudeDelta(live.longitude,regionMap.lon)*regionMap.factor).toFloat();
                targetY = ((regionMap.lat-live.latitude)*111195.0d).toFloat();
                outside = targetX.abs() > radius || targetY.abs() > radius;
            }
        }
        // With just one fix, there is no trail or street to browse.
        canPan = regionMap != null || live.xs.size() > 1;
        if (!canPan) { manual = false; }
        if (!manual) { follow(); }
    }

    // Use the round bezel, not the enclosing square. Reserve the outline of
    // the marker so the return control appears before the dot disappears.
    function offscreen(level as Number) as Boolean {
        if (!manual) { return false; }
        var k = mapScale(level);
        var dx = (targetX-x)*k;
        var dy = (targetY-y)*k;
        // A dot behind the scale or the top controls also needs a way back.
        if (dy > 71 && dy < 164 && dx.abs() < 148) { return true; }
        if (dy < -119 && dx.abs() < 111) { return true; }
        var edge = dx.abs()-127;
        if (edge*edge+(dy+87)*(dy+87) < 44*44) { return true; }
        return dx*dx+dy*dy > 176*176;
    }

    function follow() as Void {
        x = targetX;
        y = targetY;
        manual = false;
    }

    private function limited(value as Float, target as Float) as Float {
        // Keep some content within reach, even if you swipe past the edge.
        var low = target - 3500.0f;
        var high = target + 3500.0f;
        if (radius > 0 && !outside) {
            low = -radius.toFloat();
            high = radius.toFloat();
        }
        return value < low ? low : value > high ? high : value;
    }

    function move(dx as Number, dy as Number, level as Number) as Void {
        if (!canPan || (dx == 0 && dy == 0)) { return; }
        var k = mapScale(level);
        manual = true;
        x = limited(x-dx/k,targetX);
        y = limited(y-dy/k,targetY);
    }
}

function mapScale(level as Number) as Float {
    if (level >= 2) { return 2.9f; }
    if (level == 1) { return 1.52f; }
    if (level == 0) { return 0.78f; }
    if (level == -1) { return 0.36f; }
    return 0.18f;
}
