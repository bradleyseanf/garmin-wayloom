import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

// One renderer for a full watch app and the differently shaped Run fields.
class NorthMap {
    private var mx as Float = 0.0f;
    private var my as Float = 0.0f;
    private var cx as Number = 0;
    private var cy as Number = 0;
    private var w as Number = 0;
    private var h as Number = 0;
    private var p as Float = 1.0f;
    private var s as Float = 1.0f;
    var outside as Boolean = false;

    var window as MapWindow;
    var pending as Boolean = false;
    var dragging as Boolean = false;
    private var roads as Graphics.BufferedBitmap?;
    private var anchorX as Float = 0.0f;
    private var anchorY as Float = 0.0f;
    private var density as Float = 0.0f;
    private var tile as String = "";
    private var cursor as Number = 0;
    private var direct as Boolean = false;
    private const MARGIN = 24;
    private const BATCH = 450;

    function initialize() { window = new MapWindow(); }

    private function sx(x as Number) as Number { return ((x-mx)*p+cx).toNumber(); }
    private function sy(y as Number) as Number { return ((y-my)*p+cy).toNumber(); }

    // A full area may contain thousands of points. Rasterize a bounded
    // part of the static streets per callback. The trail and controls are
    // always current and do not require another map decode.
    private function mapLayer(dc as Dc, map as Neighborhood, first as Number, pad as Number) as Number {
        var b = map.data;
        var dx = (w/2+10+pad)/p;
        var dy = (h/2+10+pad)/p;
        var l = ((mx-dx+4096)/32).toNumber();
        var t = ((my-dy+4096)/32).toNumber();
        var r = ((mx+dx+4096)/32).toNumber();
        var bottom = ((my+dy+4096)/32).toNumber();
        var n = map.offsets.size();
        var colors = [0x0E1F1E,0x7B9D75,0x687C79,0x17566C,0x96A6A1];
        var pens = p < s*0.30f ? [0,1,2,0,3] : p < s*0.5f ? [0,2,3,0,4] : [0,2,4,0,6];
        var cost = 0;
        var boxes = map.boxes;
        var offsets = map.offsets;
        var low = -8-pad;
        var right = w+8+pad;
        var foot = h+8+pad;
        for (var j = first; j < n; j++) {
            if (cost >= BATCH) { return j; }
            var bb = boxes[j];
            if ((bb&255) > r || ((bb>>8)&255) < l || ((bb>>16)&255) > bottom || ((bb>>24)&255) < t) { continue; }
            var at = offsets[j];
            var kind = b[at];
            var count = b[at+1];
            cost += count+2;
            at += 6;
            dc.setColor(colors[kind],Graphics.COLOR_TRANSPARENT);
            if (kind == 3) {
                var lake = [] as Array<Graphics.Point2D>;
                for (var k = 0; k < count; k++) {
                    lake.add([sx(areaX(b,at)),sy(areaY(b,at))]);
                    at += 3;
                }
                dc.fillPolygon(lake);
            } else {
                var pen = (pens[kind]*s).toNumber();
                dc.setPenWidth(pen < 1 ? 1 : pen);
                var x = sx(areaX(b,at));
                var y = sy(areaY(b,at));
                at += 3;
                for (var k = 1; k < count; k++) {
                    var a = sx(areaX(b,at));
                    var c = sy(areaY(b,at));
                    if (!((x < low && a < low) || (y < low && c < low) || (x > right && a > right) ||
                          (y > foot && c > foot))) { dc.drawLine(x,y,a,c); }
                    x = a;
                    y = c;
                    at += 3;
                }
            }
        }
        return n;
    }

    function discard() as Void {
        roads = null;
        tile = "";
        pending = false;
        direct = false;
    }

    private function streets(dc as Dc, map as Neighborhood) as Void {
        var pad = MARGIN;
        var layer = roads;
        if (layer != null && (layer.getWidth() != w+2*pad || layer.getHeight() != h+2*pad)) {
            discard();
            layer = null;
        }
        if (layer == null && !direct) {
            try {
                layer = Graphics.createBufferedBitmap({:width=>w+2*pad,:height=>h+2*pad})
                    .get() as Graphics.BufferedBitmap;
                layer.getDc().setAntiAlias(true);
                roads = layer;
            } catch (e) {
                layer = null;
                try {
                    layer = Graphics.createBufferedBitmap({:width=>w+2*pad,:height=>h+2*pad,
                        :palette=>[0x0B1F1C,0x7B9D75,0x687C79,0x17566C,0x96A6A1,0x233D38,0x344F46,0x507168]
                    }).get() as Graphics.BufferedBitmap;
                    roads = layer;
                } catch (fallback) { direct = true; }
            }
        }
        if (layer == null) {
            // A constrained field can still draw a bounded map and live GPS.
            mapLayer(dc,map,0,0);
            return;
        }
        var dx = ((anchorX-window.x)*p).toNumber();
        var dy = ((anchorY-window.y)*p).toNumber();
        var reuse = dragging ? w/3 : pad;
        var surface = layer.getDc();
        if (!tile.equals(map.digest) || density != p || dx.abs() > reuse || dy.abs() > reuse) {
            tile = map.digest;
            density = p;
            anchorX = window.x;
            anchorY = window.y;
            cursor = 0;
            dx = 0;
            dy = 0;
            surface.setColor(0x0B1F1C,0x0B1F1C);
            surface.clear();
        }
        if (cursor < map.offsets.size()) {
            mx = anchorX;
            my = anchorY;
            cx += pad;
            cy += pad;
            cursor = mapLayer(surface,map,cursor,pad);
            cx -= pad;
            cy -= pad;
            mx = window.x;
            my = window.y;
            pending = cursor < map.offsets.size();
        }
        dc.drawBitmap(dx-pad,dy-pad,layer);
    }

    private function track(dc as Dc, live as Footpath) as Void {
        var xs = live.xs;
        var ys = live.ys;
        var n = xs.size();
        if (n < 1) { return; }
        // Trail coordinates are relative to the first real fix, even after
        // switching maps. The window uses the saved region's origin.
        mx = live.x + (window.x-window.targetX);
        my = live.y + (window.y-window.targetY);
        dc.setColor(0xBDF469,Graphics.COLOR_TRANSPARENT);
        var pen = (7*s).toNumber();
        dc.setPenWidth(pen < 3 ? 3 : pen);
        var x = sx(xs[0]);
        var y = sy(ys[0]);
        for (var i = 1; i < n; i++) {
            var nx = sx(xs[i]);
            var ny = sy(ys[i]);
            if (!((x < -8 && nx < -8) || (y < -8 && ny < -8) || (x > w+8 && nx > w+8) ||
                  (y > h+8 && ny > h+8)) && (nx-x).abs() < 30000 && (ny-y).abs() < 30000) {
                dc.drawLine(x,y,nx,ny);
            }
            x = nx;
            y = ny;
        }
        x = sx(xs[0]);
        y = sy(ys[0]);
        if (x > 0 && y > 0 && x < w && y < h) {
            dc.setColor(0x091A18,Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x,y,(12*s).toNumber());
            dc.setColor(0xBDF469,Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x,y,(8*s).toNumber());
        }
    }

    function draw(dc as Dc, live as Footpath, map as Neighborhood?, zoom as Number) as Void {
        w = dc.getWidth();
        h = dc.getHeight();
        cx = w/2;
        cy = h/2;
        dc.setColor(0x0B1F1C,0x0B1F1C);
        dc.clear();
        s = (w < h ? w : h)/390.0f;
        if (s < 0.42f) { s = 0.42f; }
        p = s*mapScale(zoom);
        window.locate(live,map);
        mx = window.x;
        my = window.y;
        outside = window.outside;
        pending = false;
        if (map != null && mx.abs() <= map.radius+w/(2*p) && my.abs() <= map.radius+h/(2*p)) {
            streets(dc,map);
        }
        if (!live.base) { return; }
        track(dc,live);
        var dotX = ((window.targetX-window.x)*p+cx).toNumber();
        var dotY = ((window.targetY-window.y)*p+cy).toNumber();
        if (dotX < 0 || dotY < 0 || dotX >= w || dotY >= h) { return; }
        dc.setColor(0x081912,Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(dotX,dotY,(19*s).toNumber());
        dc.setColor(0xFCFFFA,Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(dotX,dotY,(16*s).toNumber());
        dc.setColor(live.fix ? 0x168AF8 : 0x7C99A8,Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(dotX,dotY,(12*s).toNumber());
        if (!live.fix) {
            dc.setColor(0x0B1F1C,Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(dotX,dotY,(8*s).toNumber());
        }
    }

    private function scaleLength(miles as Boolean) as Number {
        var wide = 76*s/p;
        if (miles) {
            if (wide > 360) { return 1000; }
            if (wide > 165) { return 500; }
            if (wide > 80) { return 250; }
            if (wide > 40) { return 125; }
            return 75;
        }
        return wide > 370 ? 350 : wide > 205 ? 200 : wide > 70 ? 75 : wide > 42 ? 50 : 25;
    }

    function scaleText(miles as Boolean) as String {
        return scaleLength(miles).toString()+(miles ? " ft" : " m");
    }

    function scaleBar(dc as Dc, middle as Number, y as Number, miles as Boolean) as Void {
        var meters = scaleLength(miles)*(miles ? 0.3048f : 1.0f);
        var dx = (meters*p/2).toNumber();
        dc.setPenWidth(2);
        dc.setColor(0xF8FFF9,Graphics.COLOR_TRANSPARENT);
        dc.drawLine(middle-dx,y,middle+dx,y);
        dc.drawLine(middle-dx,y,middle-dx,y-5);
        dc.drawLine(middle+dx,y,middle+dx,y-5);
    }
}
