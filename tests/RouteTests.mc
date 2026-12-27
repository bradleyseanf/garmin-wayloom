import Toybox.Position;
import Toybox.Lang;
import Toybox.Test;

(:test)
function fixtureCourse(logger as Logger) as Boolean {
    var bytes = exampleBytes();
    if (bytes == null) { return false; }
    Test.assertEqual("dLZ3j6qhOJtDZrEVt7uc6AcR5k7JIDaYDC0wp5RybbU=",checksum(bytes));
    var route = parseCourse(bytes);
    if (route == null) { return false; }
    Test.assertEqual("Reservoir loop",route.title);
    Test.assertEqual(54,route.track.x.size());
    Test.assertEqual(300,route.base.size());
    Test.assertEqual(3,route.turns.size());
    Test.assert(route.total > 2599 && route.total < 2604);
    Test.assert((route.xFor(-73.962078d)).abs() < 0.2f);
    Test.assert((route.yFor(40.785496d)).abs() < 0.2f);
    Test.assert(route.xFor(-73.961078d) > 83 && route.xFor(-73.961078d) < 85);
    return true;
}

(:test)
function rejectBrokenCourses(logger as Logger) as Boolean {
    Test.assert(parseCourse(new [8]b) == null);
    var data = exampleBytes();
    if (data == null) { return false; }
    data[12] = 255;
    data[13] = 255;
    Test.assert(parseCourse(data) == null);
    data[12] = 54;
    data[13] = 0;
    data[18] = 255;
    Test.assert(parseCourse(data) == null);
    return true;
}

(:test)
function loopStartAndEnd(logger as Logger) as Boolean {
    var c = parseCourse(exampleBytes());
    if (c == null) { return false; }
    var g = new Guide(c);
    g.locate(c.track.x[0].toFloat(),c.track.y[0].toFloat());
    Test.assert(g.along < 1 && !g.done && !g.off);
    Test.assertEqual(0,g.cue);
    g.locate(-3500.0f,8600.0f);
    Test.assert(g.off && g.gap > 1000);
    for (var i = 1; i < c.track.x.size(); i++) {
        g.locate(c.track.x[i].toFloat(),c.track.y[i].toFloat());
    }
    Test.assert(!g.off && g.done);
    Test.assertEqual(-1,g.cue);
    return true;
}

(:test)
function unitLabels(logger as Logger) as Boolean {
    Test.assertEqual("100 m",measure(100.0f,false));
    Test.assertEqual("1.00 mi",measure(1609.3f,true));
    Test.assertEqual("1.25 km",measure(1250.0f,false));
    return true;
}

(:test)
function gpsQuality(logger as Logger) as Boolean {
    Test.assert(!freshFix(Position.QUALITY_LAST_KNOWN,999,1000));
    Test.assert(!freshFix(Position.QUALITY_POOR,1000,1000));
    Test.assert(!freshFix(Position.QUALITY_GOOD,984,1000));
    Test.assert(!freshFix(Position.QUALITY_GOOD,1011,1000));
    Test.assert(freshFix(Position.QUALITY_USABLE,985,1000));
    Test.assert(freshFix(Position.QUALITY_GOOD,1000,1000));
    return true;
}

(:test)
function mapExitTouch(logger as Logger) as Boolean {
    Test.assert(hitsMapExit(68,108));
    Test.assert(hitsMapExit(28,130));
    Test.assert(hitsMapExit(103,75));
    Test.assert(!hitsMapExit(195,195));
    Test.assert(!hitsMapExit(195,319));
    Test.assert(!hitsMapExit(154,82));
    Test.assert(stored(0) == null);
    return true;
}
