import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

const WATER = 0x165166;
const LAND = 0x101F20;
const ROUTE = 0xBBF65E;
const ZOOMS = [1.38f,0.72f,0.36f];
const LAYERS = [LAND,0x34504D,0x48605F,WATER,0x617372];

class MapCanvas {
    private var scale as Float = 1.0f;
    private var pixels as Float = 1.0f;
    private var west as Float = 0.0f;
    private var north as Float = 0.0f;
    private var east as Float = 0.0f;
    private var south as Float = 0.0f;
    private var midX as Float = 0.0f;
    private var midY as Float = 0.0f;
    private var size as Number = 390;

    function initialize() {}

    function screenX(m as Coord) as Number { return ((m-midX)*pixels+195*scale).toNumber(); }
    function screenY(m as Coord) as Number { return ((m-midY)*pixels+188*scale).toNumber(); }

    function render(dc as Dc, course as Course, guide as Guide?, zoom as Number) as Void {
        var track = course.track;
        size = dc.getWidth();
        scale = size/390.0f;
        if (guide == null || zoom < 0) {
            var dx = track.east-track.west;
            var dy = track.south-track.north;
            if (dx < 40) { dx = 40; }
            if (dy < 40) { dy = 40; }
            pixels = (270.0f/dx < 163.0f/dy ? 270.0f/dx : 163.0f/dy)*scale;
            midX = (track.east+track.west)*0.5f;
            midY = (track.north+track.south)*0.5f;
        } else {
            pixels = ZOOMS[zoom]*scale;
            midX = guide.x;
            midY = guide.y;
        }
        var border = (size/2+22)/pixels;
        west = midX-border;
        east = midX+border;
        north = midY-border;
        south = midY+border;
        var palette = size <= 280 ? MIP_LAYERS : LAYERS;
        dc.setColor(palette[0],palette[0]);
        dc.clear();
        for (var i = 0; i < course.base.size(); i++) {
            var item = course.base[i];
            if (item.east < west || item.west > east || item.south < north || item.north > south) { continue; }
            if (item.kind == 3) {
                var water = [] as Array<Graphics.Point2D>;
                for (var j = 0; j < item.x.size(); j++) {
                    var wx = screenX(item.x[j]);
                    var wy = screenY(item.y[j]);
                    water.add([limit(wx),limit(wy)]);
                }
                dc.setColor(palette[3],Graphics.COLOR_TRANSPARENT);
                dc.fillPolygon(water);
            } else {
                stroke(dc,item,item.kind == 4 ? 5 : (item.kind == 2 ? 4 : 2),palette[item.kind],false);
            }
        }
        stroke(dc,track,12,0x0B1C1B,true);
        stroke(dc,track,7,ROUTE,true);
        var x = screenX(track.x[0]);
        var y = screenY(track.y[0]);
        if (inside(x,y)) {
            dc.setColor(BLACK,Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x,y,(12*scale).toNumber());
            dc.setColor(INK,Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x,y,(8*scale).toNumber());
        }
        var end = track.x.size()-1;
        if (lengthOf(track.x[end]-track.x[0],track.y[end]-track.y[0])*pixels > 19) {
            x = screenX(track.x[end]);
            y = screenY(track.y[end]);
            if (inside(x,y)) {
                dc.setColor(BLACK,Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(x,y,(12*scale).toNumber());
                dc.setColor(WARN,Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(x,y,(8*scale).toNumber());
            }
        }
        if (guide != null) { locate(dc,guide); }
    }

    private function limit(n as Number) as Number {
        return n < -8000 ? -8000 : (n > 8000 ? 8000 : n);
    }

    private function inside(x as Number, y as Number) as Boolean {
        return x >= -16 && x <= size+16 && y >= -16 && y <= size+16;
    }

    private function stroke(dc as Dc, item as Feature, width as Number, color as Number, rounded as Boolean) as Void {
        dc.setColor(color,Graphics.COLOR_TRANSPARENT);
        var w = (width*scale+0.5f).toNumber();
        dc.setPenWidth(w);
        var x = screenX(item.x[0]);
        var y = screenY(item.y[0]);
        for (var i = 1; i < item.x.size(); i++) {
            var a = screenX(item.x[i]);
            var b = screenY(item.y[i]);
            if (!((x < -10 && a < -10) || (y < -10 && b < -10) ||
                  (x > size+10 && a > size+10) || (y > size+10 && b > size+10))) {
                dc.drawLine(limit(x),limit(y),limit(a),limit(b));
                if (rounded && inside(x,y)) { dc.fillCircle(x,y,w/2); }
            }
            x = a;
            y = b;
        }
    }

    private function locate(dc as Dc,guide as Guide) as Void {
        var fx = screenX(guide.x);
        var fy = screenY(guide.y);
        if (!inside(fx,fy)) { return; }
        if (guide.off) {
            dc.setColor(WARN,Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth((4*scale).toNumber());
            var x = screenX(guide.nearX);
            var y = screenY(guide.nearY);
            dc.drawLine(fx,fy,limit(x),limit(y));
        } else if (!guide.done) {
            // The arrow follows the route. It does not rely on a compass heading.
            var track = guide.trail.track;
            var i = guide.segment;
            var dx = track.x[i+1]-track.x[i];
            var dy = track.y[i+1]-track.y[i];
            var factor = scale/lengthOf(dx,dy);
            var vx = dx*factor;
            var vy = dy*factor;
            var wings = [[(fx+31*vx).toNumber(),(fy+31*vy).toNumber()],
                         [(fx+10*vx+13*vy).toNumber(),(fy+10*vy-13*vx).toNumber()],
                         [(fx+10*vx-13*vy).toNumber(),(fy+10*vy+13*vx).toNumber()]] as Array<Graphics.Point2D>;
            dc.setColor(BLACK,Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon(wings);
            wings = [[(fx+26*vx).toNumber(),(fy+26*vy).toNumber()],
                     [(fx+9*vx+10*vy).toNumber(),(fy+9*vy-10*vx).toNumber()],
                     [(fx+9*vx-10*vy).toNumber(),(fy+9*vy+10*vx).toNumber()]] as Array<Graphics.Point2D>;
            dc.setColor(INK,Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon(wings);
        }
        dc.setColor(BLACK,Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(fx,fy,(17*scale).toNumber());
        dc.setColor(INK,Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(fx,fy,(14*scale).toNumber());
        dc.setColor(guide.off ? WARN : 0x268DFF,Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(fx,fy,(10*scale).toNumber());
    }
}
