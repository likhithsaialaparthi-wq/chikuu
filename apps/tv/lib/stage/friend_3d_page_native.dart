// Android TV: a friend's bundled 3D page in a WebView (see friend_3d_view.dart).
// The page may play its own voice line without a tap (the TV has no touch).
// If Android kills the WebView's renderer the app closes: webview_flutter_android
// 4.14.1 (the newest) does not report onRenderProcessGone, so the page cannot be
// reloaded from here.
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../ui/tv_theme.dart';

class Friend3dPage {
  /// Called each time a page has finished loading.
  final void Function() onLoaded;
  Friend3dPage({required this.onLoaded});

  WebViewController? _web;
  bool _loaded = false;

  /// Loads the bundled page [asset] (e.g. assets/friends3d/surya.html).
  void load(String asset) {
    _loaded = false;
    final c = _web ??= WebViewController(onPermissionRequest: (r) => r.deny()) // no microphone, no camera
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(C.pBg)
      ..setOnConsoleMessage((m) => debugPrint('chikuu3d ${m.level.name}: ${m.message}'))
      ..setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
        _loaded = true;
        onLoaded();
      }));
    final android = c.platform;
    if (android is AndroidWebViewController) android.setMediaPlaybackRequiresUserGesture(false);
    c.loadFlutterAsset(asset);
  }

  /// Runs [js] in the loaded page (dropped while it loads).
  void run(String js) {
    final web = _web;
    if (web == null || !_loaded) return;
    web.runJavaScript(js).catchError((Object e) => debugPrint('chikuu3d js: $e'));
  }

  /// The view (null before the first [load]).
  Widget? get view {
    final web = _web;
    return web == null ? null : WebViewWidget(controller: web);
  }
}
