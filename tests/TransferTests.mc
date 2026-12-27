import Toybox.Lang;
import Toybox.Test;
import Toybox.StringUtil;

(:test)
function completeAndContiguous(logger as Logger) as Boolean {
    var b = exampleBytes();
    if (b == null) { return false; }
    var transfer = new Transfer();
    Test.assert(!transfer.offer({"op"=>"offer","sid"=>4,"n"=>1,"bytes"=>b.size(),"hash"=>checksum(b)}));
    Test.assert(transfer.offer({"op"=>"offer","sid"=>4,"n"=>6,"bytes"=>b.size(),"hash"=>checksum(b)}));
    Test.assert(!transfer.append({"op"=>"part","sid"=>9,"i"=>0,"data"=>"AQ=="}));
    Test.assert(!transfer.complete());
    for (var i = 0; i < 6; i++) {
        var end = (i+1)*CHUNK_BYTES;
        var piece = b.slice(i*CHUNK_BYTES,end > b.size() ? b.size() : end);
        var s = StringUtil.convertEncodedString(piece,{
            :fromRepresentation=>StringUtil.REPRESENTATION_BYTE_ARRAY,
            :toRepresentation=>StringUtil.REPRESENTATION_STRING_BASE64
        }) as String;
        Test.assert(!transfer.append({"op"=>"part","sid"=>4,"i"=>i+1,"data"=>s}));
        Test.assert(transfer.append({"op"=>"part","sid"=>4,"i"=>i,"data"=>s}));
    }
    Test.assert(transfer.complete());
    transfer.data[32] = 0;
    Test.assert(!transfer.complete());
    return true;
}
