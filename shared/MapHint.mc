import Toybox.Lang;

// A one-shot coarse marker, separate from the saved neighborhood. The
// optional array only contains 50 m grid offsets and the sample timestamp.
function mapHint(raw as Object?, now as Number) as Array<Number>? {
    if (!(raw instanceof Array) || raw.size() != 3) { return null; }
    var a = raw as Array<Object?>;
    var x = integer(a[0]);
    var y = integer(a[1]);
    var t = integer(a[2]);
    if (x == null || x < -2800 || x > 2800 || x%50 != 0) { return null; }
    if (y == null || y < -2800 || y > 2800 || y%50 != 0) { return null; }
    if (t == null || t <= 0 || t < now-120 || t > now+10) { return null; }
    return [x,y,t];
}
