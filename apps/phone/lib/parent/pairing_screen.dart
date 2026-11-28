// Pair with the TV (LLD 3.2): type the IP:port the TV shows, then its
// 4-digit code. (NSD discovery is not built yet.)
import 'package:chikuu_core/chikuu_core.dart' hide Card;
import 'package:flutter/material.dart';

import '../app/controller.dart';
import '../app/theme.dart';
import '../config.dart';
import '../link/tv_link.dart';

class PairingScreen extends StatefulWidget {
  final AppController app;
  final SessionView view;
  const PairingScreen({super.key, required this.app, required this.view});
  @override
  State<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends State<PairingScreen> {
  late final _addr = TextEditingController(
      text: widget.app.prefs.tvHost == null ? '' : '${widget.app.prefs.tvHost}:${widget.app.prefs.tvPort ?? AppConfig.defaultTvPort}');
  String _code = '';

  void _connect() {
    final t = _addr.text.trim();
    if (t.isEmpty) return;
    final parts = t.split(':');
    final port = parts.length > 1 ? int.tryParse(parts[1]) ?? AppConfig.defaultTvPort : AppConfig.defaultTvPort;
    widget.app.link.connect(parts[0], port);
  }

  void _digit(String d) {
    if (_code.length >= 4) return;
    setState(() => _code += d);
    if (_code.length == 4) {
      widget.app.link.pair(_code);
      Future.delayed(const Duration(milliseconds: 600), () {
        if (mounted) setState(() => _code = '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final link = widget.app.link;
    final fail = link.lastPairFail;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pair with your TV'),
        leading: IconButton(icon: const Icon(Icons.close), onPressed: () => widget.app.machine.endByParent()),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Open Chikuu on the TV. It shows numbers like 192.168.1.20:47800.',
              style: TextStyle(color: C.pMute)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _addr,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(labelText: 'TV address (IP:port)', border: OutlineInputBorder()),
                onSubmitted: (_) => _connect(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(onPressed: _connect, child: const Text('Connect')),
          ]),
          const SizedBox(height: 12),
          _status(link),
          if (link.status == LinkStatus.needsCode) ...[
            const SizedBox(height: 16),
            const Text('Type the 4 digits shown on the TV screen.',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < 4; i++)
                Container(
                  width: 52,
                  height: 60,
                  margin: const EdgeInsets.all(4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: C.pCard,
                    border: Border.all(color: C.pLine, width: 2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(i < _code.length ? _code[i] : '', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                ),
            ]),
            if (fail != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  fail.cooldownSec > 0 ? 'Please wait ${fail.cooldownSec} s, then use the new code.' : 'Not quite, ${fail.triesLeft} tries left.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: C.pAmber),
                ),
              ),
            const SizedBox(height: 8),
            _keypad(),
          ],
          if (widget.view.showTvHelp) ...[
            const SizedBox(height: 20),
            Card(
              color: C.pAmberSoft,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Find your TV', style: TextStyle(fontWeight: FontWeight.w700)),
                  const Text('Phone and TV must be on the same Wi-Fi. Check the address on the TV screen.'),
                  const SizedBox(height: 8),
                  OutlinedButton(onPressed: widget.app.machine.playOnPhoneOnly, child: const Text('Play on phone only')),
                ]),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _status(TvLink link) {
    final (icon, text, color) = switch (link.status) {
      LinkStatus.off => (Icons.tv_off, link.error ?? 'Not connected', C.pMute),
      LinkStatus.connecting => (Icons.sync, link.error ?? 'Connecting…', C.pMute),
      LinkStatus.needsCode => (Icons.pin, 'The TV is showing a code', C.pTeal),
      LinkStatus.ready => (Icons.check_circle, 'Paired with ${link.tvName ?? 'TV'}', C.leaf),
    };
    return Row(children: [Icon(icon, color: color), const SizedBox(width: 8), Expanded(child: Text(text))]);
  }

  Widget _keypad() {
    Widget key(String label, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.all(4),
          child: SizedBox(
            width: 80,
            height: 56,
            child: OutlinedButton(onPressed: onTap, child: Text(label, style: const TextStyle(fontSize: 22))),
          ),
        );
    final rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
    ];
    return Column(children: [
      for (final r in rows) Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final d in r) key(d, () => _digit(d))]),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        const SizedBox(width: 88),
        key('0', () => _digit('0')),
        key('⌫', () => setState(() => _code = _code.isEmpty ? '' : _code.substring(0, _code.length - 1))),
      ]),
    ]);
  }
}
