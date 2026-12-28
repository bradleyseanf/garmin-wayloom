import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;

const MIP_LAYERS = [0x000000,0x55AA55,0xAAAAAA,0x0055AA,0xAAFFFF,0x005500,0x555555,0x55AAAA];

// The factory and reference type arrived in CIQ 4. Keep the returned
// bitmap pinned for the view lifetime on devices with a graphics pool.
function mapLayer(w as Number, h as Number, palette as Array<Number>, indexed as Boolean) as Graphics.BufferedBitmap {
    if (Graphics has :createBufferedBitmap) {
        var ref = indexed ?
            Graphics.createBufferedBitmap({:width=>w,:height=>h,:palette=>palette,:colorDepth=>4}) :
            Graphics.createBufferedBitmap({:width=>w,:height=>h,:palette=>palette});
        if (ref has :get) { return ref.get() as Graphics.BufferedBitmap; }
    }
    return new Graphics.BufferedBitmap({:width=>w,:height=>h,:palette=>palette});
}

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
    // Only the standalone app has square, width-scaled touch coordinates.
    var square as Boolean = false;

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
    private var pad as Number = 0;
    private var selected as Array<Number> = [];
    private var weight as Number = 0;
    // At rest, verify the actual road strokes inside the round bezel.
    private var visible as Array<Number> = [];
    private var checkedX as Number = 0;
    private var checkedY as Number = 0;
    private var sparse as Boolean = false;
    var empty as Boolean = false;
    private const BATCH = 450;
    private var colors as Array<Number>;

    function initialize() {
        window = new MapWindow();
        // The small MIP watches have a limited palette. Use exact colors
        // for both the indexed layer and direct drawing on the display.
        colors = System.getDeviceSettings().screenWidth <= 280 ? MIP_LAYERS :
            [0x0B1F1C,0x7B9D75,0x687C79,0x17566C,0x96A6A1,0x233D38,0x344F46,0x507168];
    }

    private function sx(x as Number) as Number { return ((x-mx)*p+cx).toNumber(); }
    private function sy(y as Number) as Number { return ((y-my)*p+cy).toNumber(); }

    // Scan the WM1 index once per viewport, never once per batch or drag event.
    private function selectArea(map as Neighborhood) as Void {
        tile = map.digest;
        density = p;
        anchorX = window.x;
        anchorY = window.y;
        cursor = 0;
        weight = 0;
        selected = [];
        var dx = (w/2+10+pad)/p;
        var dy = (h/2+10+pad)/p;
        var l = ((anchorX-dx+4096)/32).toNumber();
        var t = ((anchorY-dy+4096)/32).toNumber();
        var r = ((anchorX+dx+4096)/32).toNumber();
        var bottom = ((anchorY+dy+4096)/32).toNumber();
        var boxes = map.boxes;
        var n = boxes.size();
        var offsets = map.offsets;
        var data = map.data;
        for (var j = 0; j < n; j++) {
            var bb = boxes[j];
            if ((bb&255) > r || ((bb>>8)&255) < l || ((bb>>16)&255) > bottom || ((bb>>24)&255) < t) { continue; }
            selected.add(j);
            weight += data[offsets[j]+1]+2;
        }
    }

    // A winding road's bounds can cover a whole neighborhood while all its
    // segments miss the display. Test the closest point of each segment.
    private function intersects(b as ByteArray, at as Number, limit as Float) as Boolean {
        var lake = b[at] == 3;
        var inside = false;
        var n = b[at+1];
        at += 6;
        var x = areaX(b,at)-window.x;
        var y = areaY(b,at)-window.y;
        if (x*x+y*y <= limit) { return true; }
        for (var i = 1; i < n; i++) {
            at += 3;
            var a = areaX(b,at)-window.x;
            var c = areaY(b,at)-window.y;
            if (a*a+c*c <= limit) { return true; }
            var dx = a-x;
            var dy = c-y;
            var length = dx*dx+dy*dy;
            var along = -(x*dx+y*dy);
            if (along > 0 && along < length) {
                var cross = x*dy-y*dx;
                if (cross*cross <= limit*length) { return true; }
            }
            // A lake can fill the viewport without a visible shoreline.
            if (lake && (y > 0) != (c > 0) && x > y*dx/dy) { inside = !inside; }
            x = a;
            y = c;
        }
        return inside;
    }

    private function findSparse(map as Neighborhood) as Boolean {
        visible = [];
        var radius = (w/2+4)/p;
        var limit = radius*radius;
        var boxes = map.boxes;
        var n = selected.size();
        var cost = 0;
        // Stop early for dense areas. Never infer an empty view if this
        // bounded test is incomplete.
        for (var j = 0; j < n; j++) {
            var index = selected[j];
            var bb = boxes[index];
            var dx = (bb&255)*32-4096-window.x;
            if (dx < 0) { dx = window.x+4064-((bb>>8)&255)*32; }
            var dy = ((bb>>16)&255)*32-4096-window.y;
            if (dy < 0) { dy = window.y+4064-((bb>>24)&255)*32; }
            if ((dx > 0 ? dx*dx : 0)+(dy > 0 ? dy*dy : 0) > limit) { continue; }
            var at = map.offsets[index];
            cost += map.data[at+1];
            if (cost > BATCH) { return false; }
            if (intersects(map.data,at,limit)) {
                visible.add(index);
                if (visible.size() > 6) { return false; }
            }
        }
        return true;
    }

    // A zero budget means an incremental pass into the offscreen surface.
    // Negative draws the few verified visible features. Positive samples the
    // entire selection when no offscreen memory is available.
    private function paint(dc as Dc, map as Neighborhood, first as Number, budget as Number) as Number {
        var buffer = budget == 0;
        var border = buffer ? pad : 0;
        var x0 = cx+border-(buffer ? anchorX : window.x)*p;
        var y0 = cy+border-(buffer ? anchorY : window.y)*p;
        var right = w+2*border+8;
        var foot = h+2*border+8;
        var b = map.data;
        var features = budget < 0 ? visible : selected;
        var n = features.size();
        var offsets = map.offsets;
        var pens = p < s*0.30f ? [0,1,2,0,3] : p < s*0.5f ? [0,2,3,0,4] : [0,2,4,0,6];
        var cost = 0;
        var skip = 0;
        var prev = -1;
        for (var j = first; j < n; j++) {
            if (buffer && cost >= BATCH) { return j; }
            var at = offsets[features[j]];
            var kind = b[at];
            var count = b[at+1];
            if (budget > 0 && weight > budget) {
                if (skip > 0) { skip -= (count+2)*budget; continue; }
                skip += (count+2)*(weight-budget);
            }
            cost += count+2;
            at += 6;
            if (prev != kind) {
                dc.setColor(colors[kind],Graphics.COLOR_TRANSPARENT);
                var pen = (pens[kind]*s).toNumber();
                dc.setPenWidth(pen < 1 ? 1 : pen);
                prev = kind;
            }
            if (kind == 3) {
                var lake = [] as Array<Graphics.Point2D>;
                for (var k = 0; k < count; k++) {
                    lake.add([(areaX(b,at)*p+x0).toNumber(),(areaY(b,at)*p+y0).toNumber()]);
                    at += 3;
                }
                dc.fillPolygon(lake);
            } else {
                var x = (areaX(b,at)*p+x0).toNumber();
                var y = (areaY(b,at)*p+y0).toNumber();
                at += 3;
                for (var k = 1; k < count; k++) {
                    var a = (areaX(b,at)*p+x0).toNumber();
                    var c = (areaY(b,at)*p+y0).toNumber();
                    if (!((x < -8 && a < -8) || (y < -8 && c < -8) || (x > right && a > right) ||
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
        selected = [];
        pending = false;
        empty = false;
        direct = false;
    }

    private function allocate() as Void {
        // Cover a typical swipe without a restart. The .get() object pins
        // these indexed pixels until hide. Short fields need less padding.
        pad = (w < h ? w : h)/4;
        // CIQ 3 keeps bitmaps in the app heap. Reserve the 128 KiB
        // activity field for map replacement and the live trail.
        if (!square && !(Graphics has :createBufferedBitmap)) {
            pad = 0;
            direct = true;
            return;
        }
        try {
            roads = mapLayer(w+2*pad,h+2*pad,colors,true);
        } catch (e) {
            pad = 0;
            try { roads = mapLayer(w,h,colors,false); }
            catch (fallback) { direct = true; }
        }
    }

    private function blit(dc as Dc, layer as Graphics.BufferedBitmap, dx as Number, dy as Number) as Void {
        // Clip source and destination together. Long drags can expose an edge
        // beyond the overscan until the new viewport is drawn on release.
        var x = dx > pad ? dx-pad : 0;
        var y = dy > pad ? dy-pad : 0;
        var left = x+pad-dx;
        var top = y+pad-dy;
        var width = w-x;
        var height = h-y;
        if (dx < -pad) { width += dx+pad; }
        if (dy < -pad) { height += dy+pad; }
        if (width <= 0 || height <= 0) { return; }
        if (dc has :drawOffsetBitmap) { dc.drawOffsetBitmap(x,y,left,top,width,height,layer); }
        else { dc.drawBitmap(dx-pad,dy-pad,layer); }
    }

    private function streets(dc as Dc, map as Neighborhood) as Void {
        if (roads == null && !direct) { allocate(); }
        var layer = roads;
        var dx = ((anchorX-window.x)*p).toNumber();
        var dy = ((anchorY-window.y)*p).toNumber();
        var fresh = !tile.equals(map.digest) || density != p ||
            (!dragging && (dx.abs() > pad || dy.abs() > pad));
        if (fresh) {
            selectArea(map);
            dx = 0;
            dy = 0;
            checkedX = w+1;
        }
        if (!dragging && (dx != checkedX || dy != checkedY)) {
            checkedX = dx;
            checkedY = dy;
            sparse = w == h && findSparse(map);
        }
        if (layer != null) {
            try {
                // roads holds the locked .get() resource for this view's
                // lifetime. A cache flag on a weak reference is unnecessary.
                if (fresh) {
                    var surface = layer.getDc();
                    surface.setColor(colors[0],colors[0]);
                    surface.clear();
                }
                var n = selected.size();
                if (cursor < n && (!dragging || fresh)) {
                    var before = cursor;
                    cursor = paint(layer.getDc(),map,cursor,0);
                    pending = !dragging && cursor > before && cursor < n;
                }
                if (dragging || !sparse) {
                    blit(dc,layer,dx,dy);
                } else {
                    // Draw sparse streets directly at rest as well, so a
                    // firmware blit issue cannot hide a few nearby roads.
                    paint(dc,map,0,-1);
                }
            } catch (e) { direct = true; }
        }
        if (direct || layer == null) {
            roads = null;
            direct = true;
            pending = false;
            paint(dc,map,0,dragging ? 120 : (sparse ? -1 : BATCH));
        }
        empty = !dragging && !pending && sparse && visible.size() == 0;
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
        // While moving, cap trail strokes and always retain both endpoints.
        var step = dragging ? (n+63)/64 : 1;
        var i = 0;
        while (i < n-1) {
            i += step;
            if (i >= n) { i = n-1; }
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
        var height = square && dc.getHeight() > dc.getWidth() ? dc.getWidth() : dc.getHeight();
        if (w != dc.getWidth() || h != height) { discard(); }
        w = dc.getWidth();
        h = height;
        cx = w/2;
        cy = h/2;
        dc.setColor(colors[0],colors[0]);
        dc.clear();
        s = (w < h ? w : h)/390.0f;
        if (s < 0.42f) { s = 0.42f; }
        p = s*mapScale(zoom);
        window.locate(live,map);
        mx = window.x;
        my = window.y;
        outside = window.outside;
        pending = false;
        empty = false;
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
