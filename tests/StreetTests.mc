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
