// Pairing view (LLD 3.1): the 4-digit code and the IP:port in large text.
// No QR code (the phone has no camera use).
import 'dart:async';

import 'package:flutter/material.dart';

import 'link_server.dart';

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
    return Container(
      color: const Color(0xFFFFF4DC),
      child: Row(children: [
        Expanded(flex: 2, child: Padding(padding: const EdgeInsets.all(48), child: Image.asset('assets/surya/wave.png'))),
        Expanded(
          flex: 3,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('నమస్తే! నేను సూర్య.', style: TextStyle(fontSize: 44, fontWeight: FontWeight.w800, color: Color(0xFF2B1B4A))),
            const SizedBox(height: 12),
            const Text('On the phone, open Chikuu and type:', style: TextStyle(fontSize: 30, color: Color(0xFF2B1B4A))),
            const SizedBox(height: 16),
            Text(addr, style: const TextStyle(fontSize: 64, fontWeight: FontWeight.w800, color: Color(0xFF1F6F65))),
            const SizedBox(height: 24),
            if (l.showCode || !l.pairing.hasTokens) ...[
              const Text('Then this code:', style: TextStyle(fontSize: 30, color: Color(0xFF2B1B4A))),
              const SizedBox(height: 8),
              cooldown > 0
                  ? Text('Wait $cooldown s for a new code', style: const TextStyle(fontSize: 44, color: Color(0xFFB54708)))
                  : Row(children: [
                      for (final d in l.pairing.code.split(''))
                        Container(
                          margin: const EdgeInsets.only(right: 16),
                          width: 110,
                          height: 140,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: const Color(0xFFFF8A1F), width: 6),
                          ),
                          child: Text(d, style: const TextStyle(fontSize: 96, fontWeight: FontWeight.w900, color: Color(0xFF2B1B4A))),
                        ),
                    ]),
              const SizedBox(height: 12),
              const Text('The code works for 10 minutes.', style: TextStyle(fontSize: 24, color: Color(0xFF667085))),
            ] else
              const Text('Waiting for your phone…', style: TextStyle(fontSize: 34, color: Color(0xFF667085))),
            if (l.lastError != null)
              Padding(padding: const EdgeInsets.only(top: 16), child: Text(l.lastError!, style: const TextStyle(fontSize: 28, color: Colors.red))),
          ]),
        ),
      ]),
    );
  }
}
