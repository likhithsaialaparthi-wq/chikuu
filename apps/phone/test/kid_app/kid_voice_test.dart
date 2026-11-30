import 'dart:async';

import 'package:chikuu_phone/app/content.dart';
import 'package:chikuu_phone/app/controller.dart';
import 'package:chikuu_phone/kid/kid_voice.dart';
import 'package:chikuu_phone/store/prefs.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SlowStopSpeaker implements KidSpeaker {
  final said = <String>[];
  final stops = <Completer<void>>[];
  @override
  Future<void> say(String text, {required String actor}) async => said.add(text);
  @override
  Future<void> stop() {
    final c = Completer<void>();
    stops.add(c);
    return c.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => KidSpeaker.debugOverride = null);

  test('two quick kidSay calls: only the latest line is spoken, even if the stops finish in order', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter_tts'), (_) async => 1);
    SharedPreferences.setMockInitialValues({});
    final app = AppController(await Prefs.open(), Content(const [], const []));
    final speaker = _SlowStopSpeaker();
    KidSpeaker.debugOverride = (_) => speaker;

    kidSay(app, 'first', actor: 'a');
    kidSay(app, 'second', actor: 'a');
    for (final c in speaker.stops) {
      c.complete();
    }
    await Future<void>.delayed(Duration.zero);
    expect(speaker.said, ['second']);
  });
}
