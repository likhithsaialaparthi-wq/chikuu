// Pairing view (LLD 3.1): the 4-digit code and the IP:port in large text.
// No QR code (the phone has no camera use).
import 'dart:async';

import 'package:flutter/material.dart';

import 'link_server.dart';
import 'ui/tv_theme.dart';

class PairingView extends StatefulWidget {
  final LinkServer link;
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
    final addr = l.addresses.isEmpty ? 'No Wi-Fi address' : '${l.addresses.first}:${l.port}';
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
              Text('నమస్తే! నేను సూర్య.', style: headStyle(size: 52, scale: k)),
              SizedBox(height: 12 * k),
              Text('On the phone, open Chikuu and type:', style: bodyStyle(size: 34, scale: k)),
              SizedBox(height: 16 * k),
              Text(addr, style: headStyle(size: 68, scale: k, weight: FontWeight.w900, color: C.orangeDeep)),
              SizedBox(height: 24 * k),
              if (l.showCode || !l.pairing.hasTokens) ...[
                Text('Then this code:', style: bodyStyle(size: 34, scale: k)),
                SizedBox(height: 8 * k),
                cooldown > 0
                    ? Text('Wait $cooldown s for a new code', style: headStyle(size: 48, scale: k, color: C.pAmber))
                    : Row(children: [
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
                SizedBox(height: 16 * k),
                Text('The code works for 10 minutes.', style: bodyStyle(size: 28, scale: k, color: C.pMute)),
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
