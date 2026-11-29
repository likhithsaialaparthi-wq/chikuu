// Relay protocol v1 helpers: URLs, control frames both ways, codec frames
// never mistaken for control frames, and the pairing manager's fixed code.
import 'dart:convert';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('relay URLs for the TV and the phone', () {
    expect(relayTvUri(defaultRelayUrl, 'a1b2c3d4').toString(), 'wss://chikuu.nohumans.in/relay?role=tv&id=a1b2c3d4');
    expect(relayPhoneUri('wss://x.test/relay', code: '1234').toString(), 'wss://x.test/relay?role=phone&code=1234');
    expect(relayPhoneUri('ws://127.0.0.1:9000/relay', id: 'tv-9').toString(),
        'ws://127.0.0.1:9000/relay?role=phone&id=tv-9');
    expect(() => relayPhoneUri(defaultRelayUrl), throwsArgumentError);
    expect(() => relayPhoneUri(defaultRelayUrl, code: '1', id: '2'), throwsArgumentError);
  });

  test('control frames parse', () {
    expect((parseRelayControl('{"relay":"code","code":"1234"}') as RelayCode).code, '1234');
    final j = parseRelayControl('{"relay":"joined","id":"tv1","code":"4321"}') as RelayJoined;
    expect((j.id, j.code), ('tv1', '4321'));
    expect(parseRelayControl('{"relay":"phone-joined"}'), isA<RelayPhoneJoined>());
    expect(parseRelayControl('{"relay":"phone-left"}'), isA<RelayPhoneLeft>());
    expect(parseRelayControl('{"relay":"tv-left"}'), isA<RelayTvLeft>());
    expect(parseRelayControl('{"relay":"replaced"}'), isA<RelayReplaced>());
    for (final r in [RelayReason.noTv, RelayReason.badRequest, RelayReason.slowDown]) {
      expect((parseRelayControl('{"relay":"error","reason":"$r"}') as RelayError).reason, r);
    }
    expect((parseRelayControl('{"relay":"later-thing"}') as RelayUnknown).kind, 'later-thing');
    expect(parseRelayControl('{"relay":"code"}'), isA<RelayUnknown>(), reason: 'code without a code');
  });

  test('control frames build and round trip', () {
    const all = <RelayControl>[
      RelayCode('1234'),
      RelayJoined(id: 'tv1', code: '1234'),
      RelayPhoneJoined(),
      RelayPhoneLeft(),
      RelayTvLeft(),
      RelayReplaced(),
      RelayError(RelayReason.noTv),
    ];
    for (final c in all) {
      final f = encodeRelayControl(c);
      expect(isRelayControl(f), isTrue);
      expect(jsonEncode(parseRelayControl(f)!.toJson()), f);
    }
    expect(jsonDecode(encodeRelayControl(const RelayJoined(id: 'a', code: '9876'))),
        {'relay': 'joined', 'id': 'a', 'code': '9876'});
  });

  test('codec frames and junk are not control frames', () {
    final codec = Codec();
    final frames = [
      codec.encode(const Hello(phoneId: 'p1')),
      codec.encode(const Cue(cueId: 'c', actor: 'surya', lineId: 'l', at: 1, durMs: 1, caption: Caption('"relay"', 'en'))),
      'not json',
      '[1,2]',
      '"relay"',
      '{"v":1,"t":"beat","id":"x-1","body":{"relay":"code"}}',
    ];
    for (final f in frames) {
      expect(isRelayControl(f), isFalse, reason: f);
      expect(parseRelayControl(f), isNull, reason: f);
    }
  });

  test('a fixed pairing code is the code to type, does not expire, and survives a pairing', () {
    var now = 0;
    final m = PairingManager(nowMs: () => now);
    m.fixedCode = '4321';
    expect(m.code, '4321');
    now += PairingManager.codeLifetimeMs * 2;
    expect(m.code, '4321');
    expect(m.tryCode('1111'), isA<PairRejected>());
    expect(m.tryCode('4321'), isA<PairAccepted>());
    expect(m.code, '4321');
    m.fixedCode = null;
    expect(m.fixedCode, isNull);
  });
}
