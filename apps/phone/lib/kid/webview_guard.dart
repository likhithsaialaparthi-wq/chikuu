// Android: a WebView whose renderer dies would close the app
// (webview_flutter_android 4.14.1 does not handle onRenderProcessGone).
// MainActivity's WebViewGuardPlugin wraps a guarded WebView's client: when the
// renderer dies the WebView is destroyed and [WebViewGuard] calls the page's
// onGone, which makes a new WebView and loads the page again, at most
// [ReloadBudget.perMinute] times a minute.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class WebViewGuard {
  static const channel = MethodChannel('chikuu/webview');
  static final Map<int, void Function(bool didCrash)> _gone = {};
  static bool _listening = false;

  /// Guards the WebView [id] (AndroidWebViewController.webViewIdentifier): [onGone] is called once
  /// if its renderer dies. False when it is not guarded (Android before 8, or no such WebView).
  static Future<bool> guard(int id, void Function(bool didCrash) onGone) async {
    watch(id, onGone);
    try {
      final ok = await channel.invokeMethod<bool>('guard', {'id': id}) ?? false;
      if (!ok) _gone.remove(id);
      return ok;
    } catch (e) {
      _gone.remove(id);
      debugPrint('chikuu3d guard: $e');
      return false;
    }
  }

  /// The WebView [id] is no longer used.
  static void forget(int id) => _gone.remove(id);

  /// Calls [onGone] when the app is told the WebView [id] is gone (no guard call; tests).
  @visibleForTesting
  static void watch(int id, void Function(bool didCrash) onGone) {
    if (!_listening) {
      _listening = true;
      channel.setMethodCallHandler(_onCall);
    }
    _gone[id] = onGone;
  }

  static Future<void> _onCall(MethodCall call) async {
    if (call.method != 'gone') return;
    final args = call.arguments as Map;
    final id = args['id'] as int;
    debugPrint('chikuu3d renderer gone (WebView $id, crashed: ${args['didCrash']})');
    _gone.remove(id)?.call(args['didCrash'] == true);
  }
}

/// At most [perMinute] page reloads after a dead renderer in any minute.
class ReloadBudget {
  static const perMinute = 2;
  final List<DateTime> _used = [];

  /// Takes one reload; false when [perMinute] were taken in the last minute.
  bool take() {
    final now = DateTime.now();
    _used.removeWhere((t) => now.difference(t) >= const Duration(minutes: 1));
    if (_used.length >= perMinute) return false;
    _used.add(now);
    return true;
  }
}
