import Toybox.Lang;
import Toybox.StringUtil;
import Toybox.Test;
import Toybox.Time;

// Replay the phone replies in the same state machine as the watch. Nothing
// in this fixture writes to app storage or transmits to a paired phone.
(:test)
class TestMapLink extends AreaSync {
    var queries as Number = 0;
    var latest as Number = 0;
    var lastOp as String = "";
    var commits as Number = 0;
    var writable as Boolean = true;
    var online as Boolean = true;
    var installed as String = "";
    var elapsed as Number = 0;
    var baseTime as Number = 0;

    function initialize() {
        AreaSync.initialize();
        var old = streetCrossing().slice(0,40);
        old[2] = 1;
        area = areaFrom(old);
        installed = checksum(old);
        visible = true;
        baseTime = Time.now().value();
        tick();
    }

    function phoneOnline() as Boolean { return online; }
    function clock() as Number { return baseTime+elapsed; }
    function advance(seconds as Number) as Void { elapsed += seconds; tick(); }

    function transmit(fields as Fields, id as Number) as Void {
        latest = id;
        lastOp = fields["op"] as String;
        if (lastOp.equals("area")) { queries++; }
    }

    function store(candidate as Neighborhood) as Boolean {
        if (!writable) { return false; }
        Test.assertEqual(checksum(candidate.data),candidate.digest);
        commits++;
        return true;
    }

    function announce(delta as Number) as Void {
        handleReply({"op"=>"areaReady","v"=>1,"t"=>clock()+delta});
    }

    function answer(kind as String) as Void { answerAuto(kind,null); }

    function answerAuto(kind as String, enabled as Number?) as Void {
        var b = {"v"=>1,"id"=>latest,"op"=>kind,"sid"=>42,"t"=>clock()} as Reply;
        if (enabled != null) { b["auto"] = enabled; }
        if (kind.equals("offer")) {
            var raw = streetCrossing();
            b["n"] = 1;
            b["bytes"] = raw.size();
            b["hash"] = checksum(raw);
        } else if (kind.equals("part")) {
            b["i"] = 0;
            b["data"] = StringUtil.convertEncodedString(streetCrossing(),{
                :fromRepresentation=>StringUtil.REPRESENTATION_BYTE_ARRAY,
                :toRepresentation=>StringUtil.REPRESENTATION_STRING_BASE64
            }) as String;
        }
        handleReply(b);
    }

    function expectDigest(expected as String) as Void {
        var map = area;
        Test.assert(map != null && expected.equals(map.digest));
    }
}

(:test)
function replaceDuringPull(logger as Logger) as Boolean {
    var link = new TestMapLink();
    link.answer("offer");
    var stale = link.latest;
    Test.assertEqual("apart",link.lastOp);
    link.announce(0);
    link.announce(0);
    link.answer("idle");
    link.tick();
    link.expectDigest(link.installed);
    Test.assertEqual("area",link.lastOp);
    Test.assertEqual(2,link.queries);
    link.handleReply({"v"=>1,"id"=>stale,"op"=>"idle","t"=>Time.now().value()});
    link.failed(stale);
    link.answer("offer");
    link.answer("part");
    link.expectDigest(checksum(streetCrossing()));
    Test.assertEqual("astored",link.lastOp);
    link.answer("stored");
    link.tick();
    Test.assertEqual(1,link.commits);
    Test.assertEqual(2,link.queries);
    return true;
}

(:test)
function replaceDuringQuery(logger as Logger) as Boolean {
    var link = new TestMapLink();
    link.announce(0);
    link.answer("current");
    link.tick();
    Test.assertEqual(2,link.queries);
    link.answer("current");
    link.tick();
    Test.assertEqual(2,link.queries);
    link.expectDigest(link.installed);
    return true;
}

(:test)
function replaceWhileConfirming(logger as Logger) as Boolean {
    var link = new TestMapLink();
    link.answer("offer");
    link.answer("part");
    Test.assertEqual("astored",link.lastOp);
    link.announce(0);
    link.answer("stored");
    link.tick();
    Test.assertEqual(2,link.queries);
    link.answer("idle");
    link.tick();
    Test.assertEqual(2,link.queries);
    return true;
}

(:test)
function expiredHintsAndFullStorage(logger as Logger) as Boolean {
    var link = new TestMapLink();
    link.announce(-60);
    link.announce(60);
    link.handleReply({"op"=>"areaReady","v"=>2,"t"=>Time.now().value()});
    link.answer("offer");
    link.writable = false;
    link.answer("part");
    link.tick();
    link.expectDigest(link.installed);
    Test.assertEqual(0,link.commits);
    Test.assertEqual(1,link.queries);
    Test.assertEqual("Storage full",link.note);
    return true;
}

(:test)
function reconnectWhilePending(logger as Logger) as Boolean {
    var link = new TestMapLink();
    link.online = false;
    link.tick();
    link.online = true;
    link.tick();
    Test.assertEqual(1,link.queries);
    link.failed(link.latest);
    link.tick();
    Test.assertEqual(2,link.queries);
    link.answer("current");
    link.tick();
    Test.assertEqual(2,link.queries);
    return true;
}

(:test)
class TestAreaStorage extends AreaSync {
    var disk as ByteArray?;
    var writes as Number = 0;
    var fault as Number = 0;

    function initialize() {
        AreaSync.initialize();
        var old = streetCrossing().slice(0,40);
        old[2] = 1;
        area = areaFrom(old);
        disk = old;
    }

    function readArea() as Object? {
        if (fault == 1) { throw new Lang.Exception(); }
        if (fault == 2) { return [42]b; }
        return disk;
    }

    function writeArea(bytes as ByteArray?) as Void {
        disk = bytes;
        writes++;
    }

    function install(raw as ByteArray) as Boolean {
        var candidate = areaFrom(raw);
        if (candidate == null || !store(candidate)) { return false; }
        Test.assertEqual(checksum(raw),checksum(candidate.data));
        return true;
    }

    function digest() as String {
        var b = disk;
        return b != null ? checksum(b) : "";
    }
}

(:test)
function rollbackOnVerificationFailure(logger as Logger) as Boolean {
    var test = new TestAreaStorage();
    var old = test.digest();
    var replacement = streetCrossing();
    var expected = checksum(replacement);
    test.fault = 1;
    Test.assert(!test.install(replacement));
    Test.assertEqual(old,test.digest());
    test.fault = 2;
    Test.assert(!test.install(replacement));
    Test.assertEqual(old,test.digest());
    test.fault = 0;
    Test.assert(test.install(replacement));
    Test.assertEqual(expected,test.digest());
    Test.assertEqual(5,test.writes);
    var first = new TestAreaStorage();
    first.area = null;
    first.disk = null;
    first.fault = 1;
    Test.assert(!first.install(replacement));
    Test.assert(first.disk == null);
    return true;
}

(:test)
function automaticDigestWithoutHint(logger as Logger) as Boolean {
    var link = new TestMapLink();
    link.answerAuto("current",1);
    link.advance(119);
    Test.assertEqual(1,link.queries);
    link.advance(1);
    Test.assertEqual(2,link.queries);
    link.answerAuto("offer",1);
    Test.assertEqual("apart",link.lastOp);
    link.answer("part");
    link.answer("stored");
    link.expectDigest(checksum(streetCrossing()));
    Test.assertEqual(1,link.commits);
    return true;
}

(:test)
function automaticDigestStopsOnOptOut(logger as Logger) as Boolean {
    var link = new TestMapLink();
    link.answerAuto("current",1);
    link.advance(120);
    Test.assertEqual(2,link.queries);
    link.answerAuto("current",0);
    link.advance(120);
    Test.assertEqual(2,link.queries);
    link.announce(0);
    link.answer("current");
    link.advance(120);
    Test.assertEqual(3,link.queries);
    return true;
}

(:test)
function automaticDigestRetriesAfterTimeoutAndReconnect(logger as Logger) as Boolean {
    var link = new TestMapLink();
    link.answerAuto("current",1);
    link.advance(120);
    link.advance(14);
    Test.assertEqual(2,link.queries);
    link.advance(106);
    Test.assertEqual(3,link.queries);
    link.answerAuto("current",1);
    link.online = false;
    link.advance(240);
    Test.assertEqual(3,link.queries);
    link.online = true;
    link.tick();
    Test.assertEqual(4,link.queries);
    link.answer("idle");
    link.advance(120);
    Test.assertEqual(4,link.queries);
    return true;
}
