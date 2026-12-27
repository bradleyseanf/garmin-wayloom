import Toybox.Lang;
import Toybox.Math;

// Look up the live watch position, independently of zoom, manual browsing
// and the display's provisional phone or cached-location marker.
class StreetName {
    private const NEAR = 16;
    private const GAP = 7;
    private const REUSE = 32;
    private var digest as String = "";
    private var candidates as Array<Number> = [];
    private var centerX as Float = 0.0f;
    private var centerY as Float = 0.0f;
    private var lastX as Float = 0.0f;
    private var lastY as Float = 0.0f;
    private var lastId as Number = 0;
    private var label as String?;

    function initialize() {}

    // A small index covers subsequent fixes within 32 m of this one. Include
    // unnamed paths as competitors so a nearby named road cannot steal a fix.
    private function collect(map as Neighborhood, x as Float, y as Float) as Void {
        digest = map.digest;
        centerX = x;
        centerY = y;
        candidates = [];
        var range = REUSE+NEAR+GAP;
        var left = ((x-range+4096)/32).toNumber();
        var right = ((x+range+4096)/32).toNumber();
        var top = ((y-range+4096)/32).toNumber();
        var bottom = ((y+range+4096)/32).toNumber();
        var boxes = map.boxes;
        var n = boxes.size();
        for (var i = 0; i < n; i++) {
            var box = boxes[i];
            if ((box&255) > right || ((box>>8)&255) < left || ((box>>16)&255) > bottom ||
                ((box>>24)&255) < top || map.data[map.offsets[i]] == 3) { continue; }
            // An incomplete search cannot establish a unique winner.
            if (candidates.size() >= 96) { candidates = []; return; }
            candidates.add(i);
        }
    }

    // Squared distance to the nearest point on a finite polyline. Interior
    // projections need the cross product, endpoints use ordinary distance.
    private function distance2(b as ByteArray, at as Number, x as Float, y as Float) as Float {
        var n = b[at+1];
        at += 6;
        var ax = areaX(b,at)-x;
        var ay = areaY(b,at)-y;
        var best = ax*ax+ay*ay;
        for (var i = 1; i < n; i++) {
            at += 3;
            var bx = areaX(b,at)-x;
            var by = areaY(b,at)-y;
            var dx = bx-ax;
            var dy = by-ay;
            var span = dx*dx+dy*dy;
            var along = -(ax*dx+ay*dy);
            var d = bx*bx+by*by;
            if (along > 0 && along < span) {
                var cross = ax*dy-ay*dx;
                d = cross*cross/span;
            }
            if (d < best) { best = d; }
            ax = bx;
            ay = by;
        }
        return best;
    }

    private function nearest(map as Neighborhood, x as Float, y as Float) as Number {
        var range = NEAR+GAP;
        var left = ((x-range+4096)/32).toNumber();
        var right = ((x+range+4096)/32).toNumber();
        var top = ((y-range+4096)/32).toNumber();
        var bottom = ((y+range+4096)/32).toNumber();
        var b = map.data;
        var n = candidates.size();
        var winner = -1;
        var best = 100000.0f;
        var other = best;
        var points = 0;
        for (var i = 0; i < n; i++) {
            var feature = candidates[i];
            var box = map.boxes[feature];
            if ((box&255) > right || ((box>>8)&255) < left ||
                ((box>>16)&255) > bottom || ((box>>24)&255) < top) { continue; }
            var at = map.offsets[feature];
            points += b[at+1];
            if (points > 400) { return 0; }
            var id = b[map.nameIndex+feature];
            var d = distance2(b,at,x,y);
            if (d < best) {
                // Several adjacent features can be pieces of the same street.
                if (id != winner) { other = best; winner = id; }
                best = d;
            } else if (id != winner && d < other) { other = d; }
        }
        if (winner < 1 || best > NEAR*NEAR) { return 0; }
        var limit = Math.sqrt(best)+GAP;
        return other <= limit*limit ? 0 : winner;
    }

    function current(map as Neighborhood?, live as Footpath) as String? {
        if (map == null || map.nameIndex == 0 || !live.base || !live.fix) { return null; }
        var x = (longitudeDelta(live.longitude,map.lon)*map.factor).toFloat();
        var y = ((map.lat-live.latitude)*111195.0d).toFloat();
        if (x.abs() > map.radius || y.abs() > map.radius) { return null; }
        var changed = !digest.equals(map.digest);
        if (!changed && x == lastX && y == lastY) { return label; }
        if (changed || (x-centerX).abs() > REUSE || (y-centerY).abs() > REUSE) {
            collect(map,x,y);
        }
        lastX = x;
        lastY = y;
        var id = nearest(map,x,y);
        if (changed || id != lastId) {
            lastId = id;
            label = map.nameFor(id);
        }
        return label;
    }
}
