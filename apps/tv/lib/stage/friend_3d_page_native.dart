// Android TV: a friend's bundled 3D page in a WebView (see friend_3d_view.dart).
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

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
