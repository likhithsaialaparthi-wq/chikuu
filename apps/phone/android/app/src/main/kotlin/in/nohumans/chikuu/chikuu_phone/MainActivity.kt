package `in`.nohumans.chikuu.chikuu_phone

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // a friend page's crashed renderer must not close the app
        flutterEngine.plugins.add(WebViewGuardPlugin())
    }
}
