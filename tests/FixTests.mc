import Toybox.Test;
import Toybox.Lang;
import Toybox.Position;

(:test)
function retryWithoutMap(logger as Logger) as Boolean {
    var prompt = new GpsPrompt();
    var trail = new Footpath();
    prompt.start(1000);
    Test.assertEqual("Finding GPS",prompt.text(true,trail));
    Test.assertEqual("Allow GPS",prompt.text(false,trail));
    Test.assert(!prompt.tick(1019) && !prompt.beginRetry(1019,false));
    Test.assert(prompt.tick(1020) && !prompt.tick(1021));
    Test.assertEqual("Retry GPS",prompt.text(true,trail));
    Test.assert(prompt.beginRetry(1021,false));
    Test.assertEqual("Retrying GPS",prompt.text(true,trail));
    Test.assert(!prompt.beginRetry(1022,false) && !prompt.tick(1050));
    Test.assert(prompt.tick(1051));
    Test.assertEqual("Retry GPS",prompt.text(true,trail));
    Test.assert(!trail.base && !trail.fix && trail.xs.size() == 0);
    return true;
}

(:test)
function retryAfterLostFix(logger as Logger) as Boolean {
    var prompt = new GpsPrompt();
    var trail = new Footpath();
    prompt.start(1000);
    trail.locate(1.0d,2.0d,true);
    Test.assertEqual("GPS ready",prompt.text(true,trail));
    trail.fix = false;
    prompt.lost(1200);
    Test.assertEqual("GPS lost",prompt.text(true,trail));
    Test.assert(!prompt.tick(1204) && prompt.tick(1205));
    Test.assertEqual("Retry GPS",prompt.text(true,trail));
    Test.assert(prompt.beginRetry(1205,trail.fix));
    Test.assertEqual("Retrying GPS",prompt.text(true,trail));
    trail.fix = true;
    Test.assertEqual("GPS ready",prompt.text(true,trail));
    // A brief fix must not shorten the previous retry's cooldown.
    trail.fix = false;
    prompt.lost(1222);
    Test.assert(!prompt.tick(1234) && !prompt.beginRetry(1234,trail.fix));
    Test.assertEqual("GPS lost",prompt.text(true,trail));
    Test.assert(prompt.tick(1235));
    trail.fix = true;
    Test.assert(!prompt.beginRetry(1235,trail.fix));
    Test.assertEqual("GPS ready",prompt.text(true,trail));
    return true;
}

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
