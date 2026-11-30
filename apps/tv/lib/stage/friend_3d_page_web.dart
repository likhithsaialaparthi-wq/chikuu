// Web TV: a friend's bundled 3D page in an <iframe> (see friend_3d_view.dart).
// The page is served from the app's own assets (same origin), so moods and
// talking run the same JavaScript as on Android, in the iframe's window.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

class Friend3dPage {
  /// Called each time a page has finished loading.
  final void Function() onLoaded;

  /// Not called on the web (an iframe's crash does not close the app).
  final void Function() onGone;
  Friend3dPage({required this.onLoaded, required this.onGone});

  web.HTMLIFrameElement? _frame;
  String? _src;
  bool _loaded = false;
  Widget? _view;

  /// Loads the bundled page [asset] (e.g. assets/friends3d/surya.html, served
  /// at assets/assets/friends3d/surya.html under the base href).
  void load(String asset) {
    _loaded = false;
    final src = _src = ui_web.assetManager.getAssetUrl(asset);
    _frame?.src = src;
    _view ??= HtmlElementView.fromTagName(tagName: 'iframe', onElementCreated: _created);
  }

  void _created(Object element) {
    final f = _frame = element as web.HTMLIFrameElement;
    f.style
      ..border = 'none'
      ..width = '100%'
      ..height = '100%'
      ..backgroundColor = 'transparent'
      ..pointerEvents = 'none'; // the TV has no pointer; keys stay with the app
    f.setAttribute('allowtransparency', 'true');
    f.setAttribute('allow', 'autoplay'); // the friend's voice line, without a tap
    f.tabIndex = -1;
    f.onload = ((web.Event _) {
      _loaded = true;
      onLoaded();
    }).toJS;
    final src = _src;
    if (src != null) f.src = src;
  }

  /// The page is no longer shown.
  void dispose() {}

  /// Runs [js] in the loaded page (dropped while it loads).
  void run(String js) {
    final w = _frame?.contentWindow;
    if (w == null || !_loaded) return;
    try {
      w.callMethod<JSAny?>('eval'.toJS, js.toJS);
    } catch (e) {
      debugPrint('chikuu3d js: $e');
    }
  }

  /// The view (null before the first [load]).
  Widget? get view => _view;
}
