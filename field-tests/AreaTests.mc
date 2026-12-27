import Toybox.Lang;
import Toybox.Test;

// One synthetic street encoded by FieldpinKit's AreaTests.
(:test)
function nearbyMap(logger as Logger) as Boolean {
    var b = unbase64("V00BAD1TbgLndZf7NAcBAAICY2RxcTKWcUCWcQ==");
    if (b == null) { return false; }
    var map = areaFrom(b);
    if (map == null) { return false; }
    Test.assertEqual("M6tkr+ItYOB6PAGeevpw4cXs1IHlMJscidEE1s6GLFE=",map.digest);
    Test.assert((map.lat-40.784701d).abs() < 0.000001d);
    Test.assert((map.lon+73.959961d).abs() < 0.000001d);
    Test.assertEqual(1844,map.radius);
    Test.assertEqual(1,map.boxes.size());
    Test.assertEqual(-924,areaX(b,22));
    Test.assertEqual(-896,areaX(b,25));
    Test.assertEqual(-462,areaY(b,25));
    Test.assert(areaFrom(b.slice(0,27)) == null);
    b[16] = 3;
    Test.assert(areaFrom(b) == null);
    b[16] = 2;
    b[18] = 101;
    Test.assert(areaFrom(b) == null);
    b[18] = 99;
    b[14] = 2;
    Test.assert(areaFrom(b) == null);
    return true;
}

(:test)
function nearbyTransfer(logger as Logger) as Boolean {
    var job = new Transfer();
    var hash = "M6tkr+ItYOB6PAGeevpw4cXs1IHlMJscidEE1s6GLFE=";
    var text = "V00BAD1TbgLndZf7NAcBAAICY2RxcTKWcUCWcQ==";
    Test.assert(!job.complete());
    Test.assert(!job.offer({"op"=>"offer","sid"=>3,"bytes"=>28,"n"=>2,"hash"=>hash}));
    Test.assert(job.offer({"op"=>"offer","sid"=>3,"bytes"=>28,"n"=>1,"hash"=>hash}));
    Test.assert(!job.append({"op"=>"part","sid"=>7,"i"=>0,"data"=>text}));
    Test.assert(!job.append({"op"=>"part","sid"=>3,"i"=>0,"data"=>"QQ=="}));
    Test.assert(job.append({"op"=>"part","sid"=>3,"i"=>0,"data"=>text}));
    Test.assert(!job.append({"op"=>"part","sid"=>3,"i"=>0,"data"=>text}));
    Test.assert(job.complete());
    Test.assert(areaFrom(job.data) != null);
    job.data[17] = 99;
    Test.assert(!job.complete());
    return true;
}

(:test)
function breadcrumbs(logger as Logger) as Boolean {
    var path = new Footpath();
    path.locate(91.0d,10.0d,true);
    Test.assert(!path.fix);
    path.locate(0.0d,179.9999d,false);
    Test.assertEqual(0,path.xs.size());
    path.locate(0.0d,179.9999d,true);
    path.locate(0.0d,-179.9999d,true);
    Test.assertEqual(2,path.xs.size());
    Test.assert(path.distance > 21 && path.distance < 23);
    path.locate(0.0d,-179.99989d,true);
    path.locate(0.0d,-179.9996d,false);
    Test.assertEqual(2,path.xs.size());
    Test.assert(path.x > 50 && path.x < 60);
    return true;
}
