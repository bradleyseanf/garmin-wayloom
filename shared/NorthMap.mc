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

    function initialize() {}

    private function sx(x as Number) as Number { return ((x-mx)*p+cx).toNumber(); }
    private function sy(y as Number) as Number { return ((y-my)*p+cy).toNumber(); }

    private function mapLayer(dc as Dc, map as Neighborhood) as Void {
        var b = map.data;
        var dx = (w/2+10)/p;
        var dy = (h/2+10)/p;
        var l = ((mx-dx+4096)/32).toNumber();
        var t = ((my-dy+4096)/32).toNumber();
        var r = ((mx+dx+4096)/32).toNumber();
        var bottom = ((my+dy+4096)/32).toNumber();
        var n = map.offsets.size();
        var colors = [0x0E1F1E,0x7B9D75,0x687C79,0x17566C,0x96A6A1];
        var pens = [0,2,4,0,6];
        for (var j = 0; j < n; j++) {
            var bb = map.boxes[j];
            if ((bb&255) > r || ((bb>>8)&255) < l || ((bb>>16)&255) > bottom || ((bb>>24)&255) < t) { continue; }
            var at = map.offsets[j];
            var kind = b[at];
            var count = b[at+1];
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
                    if (!((x < -8 && a < -8) || (y < -8 && c < -8) || (x > w+8 && a > w+8) ||
                          (y > h+8 && c > h+8))) { dc.drawLine(x,y,a,c); }
                    x = a;
                    y = c;
                    at += 3;
                }
            }
        }
    }

    private function track(dc as Dc, live as Footpath) as Void {
        var xs = live.xs;
        var ys = live.ys;
        var n = xs.size();
        if (n < 1) { return; }
        mx = live.x;
        my = live.y;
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
        p = s * (zoom == 0 ? 0.78f : zoom == 1 ? 1.52f : 0.36f);
        outside = false;
        if (map != null) {
            mx = 0.0f;
            my = 0.0f;
            if (live.base) {
                mx = (longitudeDelta(live.longitude,map.lon)*map.factor).toFloat();
                my = ((map.lat-live.latitude)*111195.0d).toFloat();
                outside = mx.abs() > map.radius || my.abs() > map.radius;
            }
            if (!outside) { mapLayer(dc,map); }
        }
        if (live.base) { track(dc,live); }
        if (live.fix) {
            dc.setColor(0x10241D,Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(cx,cy,(18*s).toNumber());
            dc.setColor(0xF8FFF9,Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(cx,cy,(15*s).toNumber());
            dc.setColor(0x269DF2,Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(cx,cy,(10*s).toNumber());
        }
    }

    function scaleText(miles as Boolean) as String {
        var wide = 94*s/p;
        if (miles) { return wide > 185 ? "500 ft" : wide > 100 ? "300 ft" : "150 ft"; }
        return wide > 200 ? "200 m" : wide > 100 ? "100 m" : "50 m";
    }

    function scaleBar(dc as Dc, middle as Number, y as Number, miles as Boolean) as Void {
        var wide = 94*s/p;
        var meters = wide > 200 ? 200.0f : wide > 100 ? 100.0f : 50.0f;
        if (miles) { meters = (wide > 185 ? 500.0f : wide > 100 ? 300.0f : 150.0f)*0.3048f; }
        var dx = (meters*p/2).toNumber();
        dc.setPenWidth(2);
        dc.setColor(0xF8FFF9,Graphics.COLOR_TRANSPARENT);
        dc.drawLine(middle-dx,y,middle+dx,y);
        dc.drawLine(middle-dx,y,middle-dx,y-5);
        dc.drawLine(middle+dx,y,middle+dx,y-5);
    }
}
