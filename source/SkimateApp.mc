import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class SkimateApp extends Application.AppBase {

    var mField as SkimateField?;

    function initialize() {
        AppBase.initialize();
    }

    function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        mField = new SkimateField();
        return [mField];
    }

    function onSettingsChanged() as Void {
        if (mField != null) {
            mField.loadSettings();
        }
        WatchUi.requestUpdate();
    }
}
