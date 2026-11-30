// Pairing view (LLD 3.1): this TV's name and the 4-digit code in large text.
// Android TV: the phone finds the TV on the Wi-Fi by itself
// (discovery_responder.dart), so no address is shown. Web TV: the code comes
// from the server relay and is also how the phone finds this TV, so it is
// always shown ("Connecting to Chikuu…" until the relay answers). No QR code
// (the phone has no camera use).
import 'dart:async';

import 'package:flutter/material.dart';

import 'stage_link.dart';
import 'ui/tv_theme.dart';

class PairingView extends StatefulWidget {
  final StageLink link;
  const PairingView({super.key, required this.link});
  @override
  State<PairingView> createState() => _PairingViewState();
}

class _PairingViewState extends State<PairingView> {
  late final Timer _tick = Timer.periodic(const Duration(seconds: 1), (_) {
    if (mounted) setState(() {}); // code renewal and cooldown countdown
  });

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.link;
    final cooldown = l.pairing.cooldownLeftSec;
    final k = tvScale(context);
    return Container(
      color: C.pBg,
      child: Row(children: [
        Expanded(flex: 2, child: Padding(padding: EdgeInsets.all(48 * k), child: Image.asset('assets/surya/wave.png'))),
        Expanded(
          flex: 3,
          child: Padding(
            padding: EdgeInsets.only(right: 48 * k),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('నమస్తే! నేను ${l.stage.registry.lead?.name('te') ?? 'Chikuu'}.', style: headStyle(size: 52, scale: k)),
              SizedBox(height: 12 * k),
              SizedBox(height: 8 * k),
              Text(l.tvName,
                  key: const Key('tv-name'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: headStyle(size: 64, scale: k, weight: FontWeight.w900, color: C.orangeDeep)),
              SizedBox(height: 16 * k),
              if (l.viaRelay)
                Text('On the phone, open Chikuu → Start TV Session → Use a TV code, and type:',
                    key: const Key('relay-help'), style: bodyStyle(size: 34, scale: k))
              else
                Text('On the phone, open Chikuu → Devices → TVs (or Start TV Session) and choose this TV.',
                    style: bodyStyle(size: 34, scale: k)),
              SizedBox(height: 20 * k),
              if (!l.carrierReady)
                Text('Connecting to Chikuu…', key: const Key('relay-connecting'), style: bodyStyle(size: 38, scale: k, color: C.pMute))
              else if (l.viaRelay || l.showCode || !l.pairing.hasTokens) ...[
                if (!l.viaRelay) ...[
                  Text('Then type this code:', style: bodyStyle(size: 34, scale: k)),
                  SizedBox(height: 12 * k),
                ],
                cooldown > 0
                    ? Text(l.viaRelay ? 'Wait $cooldown s, then try again' : 'Wait $cooldown s for a new code',
                        style: headStyle(size: 48, scale: k, color: C.pAmber))
                    : Row(key: const Key('code-digits'), children: [
                        for (final d in l.pairing.code.split(''))
                          Container(
                            margin: EdgeInsets.only(right: 20 * k),
                            width: 120 * k,
                            height: 150 * k,
                            alignment: Alignment.center,
                            decoration: cardBox(radius: 28 * k, line: C.orange, lineWidth: 6 * k),
                            child: Text(d, style: headStyle(size: 96, scale: k, weight: FontWeight.w900)),
                          ),
                      ]),
                if (!l.viaRelay) ...[
                  SizedBox(height: 16 * k),
                  Text('The code works for 10 minutes.', style: bodyStyle(size: 28, scale: k, color: C.pMute)),
                ],
              ] else
                Text('Waiting for your phone…', style: bodyStyle(size: 38, scale: k, color: C.pMute)),
              if (l.lastError != null)
                Padding(
                    padding: EdgeInsets.only(top: 16 * k),
                    child: Text(l.lastError!, style: bodyStyle(size: 30, scale: k, color: C.danger))),
            ]),
          ),
        ),
      ]),
    );
  }
}
