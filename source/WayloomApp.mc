import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class WayloomApp extends Application.AppBase {
    function initialize() { AppBase.initialize(); }
    function getInitialView() as [Views] or [Views,InputDelegates] {
        var view = new NearbyView();
        return [view,new NearbyInput(view)];
    }
}

class WayloomInput extends WatchUi.BehaviorDelegate {
    private var view as WayloomView;
    function initialize(screen as WayloomView) {
        BehaviorDelegate.initialize();
        view = screen;
    }

    function onTap(evt as ClickEvent) as Boolean {
        var p = evt.getCoordinates();
        view.tap((p[0]/view.scale).toNumber(),(p[1]/view.scale).toNumber());
        return true;
    }

    function onKey(evt as KeyEvent) as Boolean {
        if (evt.getKey() == WatchUi.KEY_ESC) { return view.back(); }
        if (evt.getKey() != WatchUi.KEY_ENTER) { return false; }
        view.primary();
        return true;
    }

    function onSwipe(evt as SwipeEvent) as Boolean {
        var d = evt.getDirection();
        view.swipe(d);
        return true;
    }

    function onBack() as Boolean { return view.back(); }
}
