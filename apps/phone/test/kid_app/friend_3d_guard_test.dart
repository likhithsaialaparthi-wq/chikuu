// A friend page whose WebView renderer died is made again (at most twice a
// minute, then nothing is shown) instead of closing the app, and the page is
// paused while the app is in the background.
import 'package:chikuu_phone/kid/friend_3d_view.dart';
import 'package:chikuu_phone/kid/webview_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Counts how often a friend's page view is made from scratch (a new page = a reload).
final inits = <String, int>{};

class _Probe extends StatefulWidget {
  final String id;
  const _Probe(this.id);
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    inits[widget.id] = (inits[widget.id] ?? 0) + 1;
  }

  @override
  Widget build(BuildContext context) => Text('3d:${widget.id}');
}

final runs = <String>[];
final guards = <void Function(bool didCrash)>[];

void main() {
  setUp(() {
    inits.clear();
    runs.clear();
    guards.clear();
    Friend3dView.debugBuilder = (_, id) => _Probe(id);
    Friend3dView.debugRun = (_, js) => runs.add(js);
    Friend3dView.debugGuard = (_, gone) => guards.add(gone);
  });
  tearDown(() {
    Friend3dView.debugBuilder = null;
    Friend3dView.debugRun = null;
    Friend3dView.debugGuard = null;
  });

  testWidgets('a dead renderer makes the page again, twice a minute at most, then shows nothing', (t) async {
    await t.pumpWidget(const MaterialApp(home: Friend3dView(friendId: 'surya')));
    expect(inits, {'surya': 1});
    expect(guards, hasLength(1), reason: 'the page is guarded when it is made');

    guards.last(true);
    await t.pump();
    expect(inits, {'surya': 2}, reason: 'a new page');
    expect(guards, hasLength(2), reason: 'and the new page is guarded too');

    guards.last(true);
    await t.pump();
    expect(inits, {'surya': 3});

    guards.last(true);
    await t.pump();
    expect(find.text('3d:surya'), findsNothing, reason: 'a third death in a minute: the friend is given up');
    expect(inits, {'surya': 3});
    expect(guards, hasLength(3));
  });

  testWidgets('the page is paused while the app is in the background', (t) async {
    await t.pumpWidget(const MaterialApp(home: Friend3dView(friendId: 'surya')));
    List<String> pauses() => [for (final js in runs) if (js.contains('chikuuPause')) js];
    expect(pauses(), isEmpty);

    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(pauses(), isEmpty, reason: 'a dialog over the app does not pause the friend');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(pauses(), hasLength(1));
    expect(pauses().last, contains("typeof window.chikuuPause === 'function'"));
    expect(pauses().last, endsWith('chikuuPause(true)'));

    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(pauses(), hasLength(2));
    expect(pauses().last, endsWith('chikuuPause(false)'));
  });

  testWidgets('Android tells the guard a WebView is gone: its page hears it once', (t) async {
    final heard = <bool>[];
    WebViewGuard.watch(7, heard.add);
    Future<void> gone(int id) => t.binding.defaultBinaryMessenger.handlePlatformMessage(WebViewGuard.channel.name,
        WebViewGuard.channel.codec.encodeMethodCall(MethodCall('gone', {'id': id, 'didCrash': true})), (_) {});
    await gone(8);
    expect(heard, isEmpty, reason: 'another WebView');
    await gone(7);
    await gone(7);
    expect(heard, [true]);
  });

  test('two reloads a minute', () {
    final b = ReloadBudget();
    expect([b.take(), b.take(), b.take()], [true, true, false]);
  });
}
