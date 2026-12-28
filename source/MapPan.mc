import Toybox.Lang;
import Toybox.WatchUi;

// The drag callbacks are optional on devices before CIQ 3.3.
enum PanPhase { PAN_START, PAN_CONTINUE, PAN_STOP }

// A single touch can finish with drag-stop, release, flick, swipe and tap
// callbacks. Once displacement has been applied, consume the trailing events.
class MapPan {
    private var window as MapWindow;
    private var active as Boolean = false;
    private var x as Number = 0;
    private var y as Number = 0;
    private var ended as Number = -1000;
    var moving as Boolean = false;

    function initialize(viewport as MapWindow) { window = viewport; }

    function reset() as Void {
        active = false;
        moving = false;
        ended = -1000;
    }

    private function recent(now as Number) as Boolean {
        var elapsed = now-ended;
        return elapsed >= 0 && elapsed < 320;
    }

    private function finish(now as Number) as Boolean {
        active = false;
        if (!moving) { return false; }
        moving = false;
        ended = now;
        return true;
    }

    // A true return value means the view needs a frame, including the last
    // frame after lift when a partially drawn street layer can resume.
    function drag(kind as PanPhase, px as Number, py as Number, zoom as Number, now as Number) as Boolean {
        if (!window.canPan) { return false; }
        if (kind == PAN_START || !active) {
            if (active || kind == PAN_STOP ||
                (kind == PAN_CONTINUE && recent(now))) { return false; }
            active = true;
            x = px;
            y = py;
            return false;
        }
        var dx = px-x;
        var dy = py-y;
        var changed = (dx != 0 || dy != 0) && (moving || dx.abs()+dy.abs() >= 5);
        if (changed) {
            window.move(dx,dy,zoom);
            moving = true;
            x = px;
            y = py;
        }
        if (kind == PAN_STOP) { return finish(now); }
        return changed;
    }

    function release(px as Number, py as Number, zoom as Number, now as Number) as Boolean {
        // A release may describe the original hold point. Only use that pair
        // of coordinates when the firmware sent no continuous drag events.
        if (moving) { return finish(now); }
        return drag(PAN_STOP,px,py,zoom,now);
    }

    function swipe(dir as WatchUi.SwipeDirection, zoom as Number, now as Number) as Boolean {
        if (finish(now)) { return true; }
        if (!window.canPan || recent(now)) { return false; }
        if (dir == WatchUi.SWIPE_RIGHT) { window.move(90,0,zoom); }
        else if (dir == WatchUi.SWIPE_LEFT) { window.move(-90,0,zoom); }
        else if (dir == WatchUi.SWIPE_UP) { window.move(0,-90,zoom); }
        else { window.move(0,90,zoom); }
        ended = now;
        return true;
    }

    function flick(px as Number, py as Number, direction as Number, zoom as Number, now as Number) as Boolean {
        if (drag(PAN_STOP,px,py,zoom,now)) { return true; }
        if (direction < 45 || direction >= 315) { return swipe(WatchUi.SWIPE_UP,zoom,now); }
        if (direction < 135) { return swipe(WatchUi.SWIPE_RIGHT,zoom,now); }
        if (direction < 225) { return swipe(WatchUi.SWIPE_DOWN,zoom,now); }
        return swipe(WatchUi.SWIPE_LEFT,zoom,now);
    }

    function consumeTap(now as Number) as Boolean {
        return finish(now) || recent(now);
    }
}
