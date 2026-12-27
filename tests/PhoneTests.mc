import Toybox.Test;
import Toybox.Lang;

(:test)
function matchingResponsesOnly(logger as Logger) as Boolean {
    var reply = {"v"=>1,"op"=>"sync","id"=>33,"t"=>200};
    Test.assert(currentReply(reply,33,201));
    Test.assert(!currentReply(reply,33,235));
    Test.assert(!currentReply(reply,32,200));
    Test.assert(!currentReply(reply,33,150));
    Test.assert(!currentReply({},33,200));
    Test.assert(!currentReply({"v"=>1,"op"=>"sync","id"=>0,"t"=>200},0,200));
    Test.assertEqual(10,integer(10l));
    Test.assert(integer(4294967296l) == null);
    return true;
}
