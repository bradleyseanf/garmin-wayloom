import Toybox.Lang;
import Toybox.Math;

class Guide {
    var trail as Course;
    var x as Float = 0.0f;
    var y as Float = 0.0f;
    var nearX as Float = 0.0f;
    var nearY as Float = 0.0f;
    var along as Float = -1.0f;
    var gap as Float = 0.0f;
    var off as Boolean = false;
    var done as Boolean = false;
    var cue as Number = -1;
    var until as Float = 0.0f;
    var segment as Number = 0;
    private var startedAt as Float = -1.0f;

    function initialize(route as Course) { trail = route; }

    // Project onto segments instead of choosing the nearest sampled vertex.
    // A limited continuity cost disambiguates crossings and the ends of loops.
    function locate(fx as Float,fy as Float) as Void {
        x = fx;
        y = fy;
        var path = trail.track;
        var best = 1.0e20f;
        var progress = 0.0f;
        for (var i = 1; i < path.x.size(); i++) {
            var ax = path.x[i-1];
            var ay = path.y[i-1];
            var dx = (path.x[i]-ax).toFloat();
            var dy = (path.y[i]-ay).toFloat();
            var d2 = dx*dx + dy*dy;
            var t = ((x-ax)*dx+(y-ay)*dy)/d2;
            if (t < 0) { t = 0.0f; }
            if (t > 1) { t = 1.0f; }
            var px = ax+t*dx;
            var py = ay+t*dy;
            var dist = squared(px-x,py-y);
            var here = trail.distance[i-1] + (trail.distance[i]-trail.distance[i-1])*t;
            var score = dist;
            if (along >= 0) {
                var delta = (here-along).abs();
                if (delta > 65) { score += delta > 300 ? 900.0f : delta*3.0f; }
                else if (delta > 15) { score += delta*0.3f; }
            } else if (trail.total-here < 40 && squared(x-path.x[0],y-path.y[0]) < 900) {
                score += 900;
            }
            if (score < best) {
                best = score;
                gap = Math.sqrt(dist).toFloat();
                nearX = px;
                nearY = py;
                progress = here;
                segment = i-1;
            }
        }
        off = off ? gap > 25 : gap > 40;
        if (off) { return; }
        along = progress;
        if (startedAt < 0) { startedAt = along; }
        if (trail.total-along <= 15 && gap < 18 && along-startedAt >= (trail.total < 80 ? trail.total/2 : 40)) {
            done = true;
        }
        nextTurn();
    }

    function simulate(meters as Float) as Void {
        var path = trail.track;
        var i = 1;
        while (i+1 < trail.distance.size() && trail.distance[i] < meters) { i++; }
        along = meters > trail.total ? trail.total : meters;
        done = along >= trail.total;
        var t = (along-trail.distance[i-1])/(trail.distance[i]-trail.distance[i-1]);
        x = path.x[i-1]+t*(path.x[i]-path.x[i-1]);
        y = path.y[i-1]+t*(path.y[i]-path.y[i-1]);
        segment = i-1;
        off = false;
        nextTurn();
    }

    private function nextTurn() as Void {
        cue = -1;
        until = trail.total-along;
        for (var j = 0; j < trail.turns.size(); j++) {
            var ahead = trail.distance[trail.turns[j]] - along;
            if (ahead > 3) { cue = j; until = ahead; return; }
        }
    }
}
