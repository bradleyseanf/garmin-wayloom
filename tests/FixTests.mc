import Toybox.Test;
import Toybox.Lang;
import Toybox.Position;

(:test)
function watchEstimates(logger as Logger) as Boolean {
    var p = new StartPin();
    Test.assert(!p.reading(Position.QUALITY_LAST_KNOWN,null,1000,0.0d,0.0d));
    Test.assert(!p.reading(Position.QUALITY_NOT_AVAILABLE,999,1000,0.0d,0.0d));
    Test.assert(!p.reading(Position.QUALITY_LAST_KNOWN,399,1000,0.0d,0.0d));
    Test.assert(p.reading(Position.QUALITY_LAST_KNOWN,400,1000,0.0d,0.0d));
    Test.assertEqual("Last location",p.caption);
    Test.assert(!p.reading(Position.QUALITY_POOR,954,1000,0.0d,0.0d));
    Test.assert(p.reading(Position.QUALITY_POOR,955,1000,0.0d,0.0d));
    Test.assertEqual("Approximate",p.caption);
    Test.assert(!p.reading(Position.QUALITY_LAST_KNOWN,950,1000,0.0d,0.0d));
    Test.assert(!p.point.fix && p.point.xs.size() == 0);
    Test.assertEqual(1000,p.until);
    return true;
}

(:test)
function phoneEstimates(logger as Logger) as Boolean {
    var b = unbase64("V00BAD1TbgLndZf7NAcBAAICY2RxcTKWcUCWcQ==");
    if (b == null) { return false; }
    var area = areaFrom(b);
    if (area == null) { return false; }
    var p = new StartPin();
    Test.assert(!p.usable(area,1000));
    Test.assert(mapHint([1,2],1000) == null);
    Test.assert(mapHint(["0",0,990],1000) == null);
    Test.assert(mapHint([0,0,879],1000) == null);
    Test.assert(mapHint([0,0,1011],1000) == null);
    Test.assert(mapHint([0,-51,999],1000) == null);
    Test.assert(mapHint([-2850,0,980],1000) == null);
    Test.assert(!p.fromPhone(area,[1850,0,990],1000));
    var packet = mapHint([-200,-100,990],1000);
    if (packet == null) { return false; }
    Test.assert(p.fromPhone(area,packet,1000));
    Test.assert(p.usable(area,1110));
    Test.assert(!p.usable(area,1111));
    Test.assert(!p.point.fix && p.point.xs.size() == 0);
    Test.assert(p.point.latitude > area.lat && p.point.longitude < area.lon);
    Test.assert(p.reading(Position.QUALITY_LAST_KNOWN,1000,1000,0.0d,0.0d));
    Test.assert(!p.usable(area,1000));
    return true;
}
