// Android TV: a friend's bundled 3D page in a WebView (see friend_3d_view.dart).
// The page may play its own voice line without a tap (the TV has no touch).
// The WebView is guarded (webview_guard.dart): if its renderer dies the WebView
// is destroyed and [Friend3dPage.onGone] is called, instead of the app closing.
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../ui/tv_theme.dart';
import 'webview_guard.dart';

class Friend3dPage {
  /// Called each time a page has finished loading.
  final void Function() onLoaded;

  /// Called once if the WebView's renderer dies (the WebView is gone; make a new page).
  final void Function() onGone;
  Friend3dPage({required this.onLoaded, required this.onGone});

  WebViewController? _web;
  bool _loaded = false;
  int? _guardId;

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
      })).then((_) => _guard());
    final android = c.platform;
    if (android is AndroidWebViewController) android.setMediaPlaybackRequiresUserGesture(false);
    c.loadFlutterAsset(asset);
  }

  /// Android: a dead renderer destroys the WebView instead of closing the app.
  void _guard() {
    final android = _web?.platform;
    if (android is! AndroidWebViewController || _guardId != null) return;
    final id = _guardId = android.webViewIdentifier;
    WebViewGuard.guard(id, (_) {
      _loaded = false;
      onGone();
    });
  }

  /// The page is no longer shown.
  void dispose() {
    final id = _guardId;
    if (id != null) WebViewGuard.forget(id);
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
