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
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: C.greenSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFCFE6CD)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.cast, size: 16, color: C.green),
                const SizedBox(width: 6),
                Text('SCREEN CAST PAIRING', style: labelStyle(color: C.green).copyWith(fontSize: 12)),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          Text('Connect to Big Screen', style: headStyle(size: 28)),
          const SizedBox(height: 6),
          Text('Open Chikuu on the TV. It shows numbers like 192.168.1.20:47800.',
              style: bodyStyle(size: 16, color: C.pMute)),
          const SizedBox(height: 16),
          // address
          Container(
            padding: const EdgeInsets.all(16),
            decoration: cardBox(radius: 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: C.greenSoft, borderRadius: BorderRadius.circular(14)),
                  child: const Icon(Icons.tv, color: C.green),
                ),
                const SizedBox(width: 12),
                Expanded(child: _status(link)),
              ]),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _addr,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(labelText: 'TV address (IP:port)'),
                    onSubmitted: (_) => _connect(),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 56,
                  child: FilledButton(onPressed: _connect, child: const Text('Connect')),
                ),
              ]),
            ]),
          ),
          if (link.status == LinkStatus.needsCode) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: cardBox(radius: 24),
              child: Column(children: [
                Text('Enter 4-Digit TV Code', style: headStyle(size: 22)),
                const SizedBox(height: 6),
                Text('Type the 4 digits shown on the TV screen.',
                    textAlign: TextAlign.center, style: bodyStyle(size: 15, color: C.pMute)),
                const SizedBox(height: 16),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (var i = 0; i < 4; i++)
                    Container(
                      width: 64,
                      height: 76,
                      margin: const EdgeInsets.symmetric(horizontal: 5),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: C.biscuit,
                        border: Border.all(color: i == _code.length ? C.orange : C.pLine, width: i == _code.length ? 2 : 1.5),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Text(i < _code.length ? _code[i] : '', style: headStyle(size: 34, weight: FontWeight.w800)),
                    ),
                ]),
                if (fail != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      fail.cooldownSec > 0 ? 'Please wait ${fail.cooldownSec} s, then use the new code.' : 'Not quite, ${fail.triesLeft} tries left.',
                      textAlign: TextAlign.center,
                      style: bodyStyle(size: 15, weight: FontWeight.w700, color: C.pAmber),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const Icon(Icons.check_circle_outline, size: 18, color: C.green),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text('Digits link your phone automatically',
                            style: bodyStyle(size: 14, weight: FontWeight.w600, color: C.green)),
                      ),
                    ]),
                  ),
              ]),
            ),
            const SizedBox(height: 16),
            _keypad(),
          ],
          if (widget.view.showTvHelp) ...[
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: cardBox(color: C.pAmberSoft, radius: 22, shadow: false),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Icon(Icons.help_outline, color: C.pAmber, size: 20),
                  const SizedBox(width: 8),
                  Text('Find your TV', style: headStyle(size: 17)),
                ]),
                const SizedBox(height: 6),
                Text('Phone and TV must be on the same Wi-Fi. Check the address on the TV screen.',
                    style: bodyStyle(size: 15, color: C.pAmber)),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: widget.app.machine.playOnPhoneOnly, child: const Text('Play on phone only')),
              ]),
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
      LinkStatus.needsCode => (Icons.pin, 'The TV is showing a code', C.pAmber),
      LinkStatus.ready => (Icons.check_circle, 'Paired with ${link.tvName ?? 'TV'}', C.green),
    };
    return Row(children: [
      Icon(icon, color: color, size: 20),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: bodyStyle(size: 16, weight: FontWeight.w700))),
    ]);
  }

  Widget _keypad() {
    Widget key(Widget child, VoidCallback onTap, {Color color = Colors.white}) => Padding(
          padding: const EdgeInsets.all(5),
          child: Material(
            color: color,
            borderRadius: BorderRadius.circular(20),
            elevation: 0,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: onTap,
              child: Container(
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: color == Colors.white ? ambientShadow : null,
                ),
                child: child,
              ),
            ),
          ),
        );
    Widget digit(String d) => Expanded(child: key(Text(d, style: headStyle(size: 24)), () => _digit(d)));
    final rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
    ];
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: C.biscuit,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: C.pLine, width: 1.5),
      ),
      child: Column(children: [
        for (final r in rows) Row(children: [for (final d in r) digit(d)]),
        Row(children: [
          Expanded(
            child: key(Text('CLEAR', style: labelStyle()), () => setState(() => _code = ''), color: C.pLine),
          ),
          digit('0'),
          Expanded(
            child: key(const Icon(Icons.backspace_outlined, color: C.pInk),
                () => setState(() => _code = _code.isEmpty ? '' : _code.substring(0, _code.length - 1)),
                color: C.pLine),
          ),
        ]),
      ]),
    );
  }
}
