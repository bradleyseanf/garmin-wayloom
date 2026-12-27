import Toybox.Lang;
import Toybox.Test;

(:test)
function actionForMissingStreets(logger as Logger) as Boolean {
    Test.assertEqual(GET,streetAction(false,false,false,0));
    Test.assertEqual(REPLACE,streetAction(true,true,true,0));
    Test.assertEqual(WIDER,streetAction(true,false,true,1));
    Test.assertEqual(NONE,streetAction(true,false,true,-2));
    Test.assertEqual(NONE,streetAction(true,false,false,0));
    return true;
}

(:test)
function mapsAndCoursesHaveIndependentLimits(logger as Logger) as Boolean {
    var hash = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
    var packet = {"op"=>"offer","sid"=>9,"n"=>27,"bytes"=>24300,"hash"=>hash} as Reply;
    var course = new Transfer();
    Test.assert(!course.offer(packet));
    var area = new Transfer();
    Test.assert(area.areaOffer(packet));
    Test.assertEqual(27,area.pieces);
    packet["bytes"] = 24301;
    packet["n"] = 28;
    var bigger = new Transfer();
    Test.assert(!bigger.areaOffer(packet));
    return true;
}

(:test)
function occludedPointGetsReturnControl(logger as Logger) as Boolean {
    var w = new MapWindow();
    var walk = new Footpath();
    walk.locate(0.0d,0.0d,true);
    walk.locate(0.0002d,0.0d,true);
    w.locate(walk,null);
    w.move(0,97,0);
    Test.assert(w.offscreen(0));
    w.follow();
    w.move(0,-149,0);
    Test.assert(w.offscreen(0));
    w.follow();
    w.move(103,-88,0);
    Test.assert(w.offscreen(0));
    w.follow();
    w.move(50,3,0);
    Test.assert(!w.offscreen(0));
    return true;
}
