// Choose a TV (LLD 3.2): looks for Chikuu TVs on the Wi-Fi, lists them by
// name, connects to the one tapped (or the only one found), then asks for
// the 4-digit code the TV shows. There is no address to type.
import 'dart:async';

import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../link/tv_finder.dart';
import '../link/tv_link.dart';

class TvPicker extends StatefulWidget {
  final TvLink link;
  const TvPicker({super.key, required this.link});
  @override
  State<TvPicker> createState() => _TvPickerState();
}

class _TvPickerState extends State<TvPicker> {
  StreamSubscription<List<FoundTv>>? _sub;
  List<FoundTv> _found = const [];
  bool _scanning = false;
  String _code = '';

  @override
  void initState() {
    super.initState();
    _scan();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  /// Starts a scan; call inside setState (or from initState).
  void _scan() {
    _sub?.cancel();
    _scanning = true;
    _found = const [];
    _sub = widget.link.finder.scan().listen((l) {
      if (mounted) setState(() => _found = l);
    }, onDone: () {
      if (!mounted) return;
      setState(() => _scanning = false);
      if (_found.length == 1 && !_isCurrent(_found.single)) _choose(_found.single);
    });
  }

  /// Already connected (or connecting) to this TV.
  bool _isCurrent(FoundTv tv) => widget.link.tvId == tv.id && widget.link.status != LinkStatus.off;

  void _choose(FoundTv tv) {
    setState(() => _code = '');
    widget.link.connectTo(tv);
  }

  void _digit(String d) {
    if (_code.length >= 4) return;
    setState(() => _code += d);
    if (_code.length == 4) {
      widget.link.pair(_code);
      Future.delayed(const Duration(milliseconds: 600), () {
        if (mounted) setState(() => _code = '');
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.link,
        builder: (context, _) {
          final link = widget.link;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: cardBox(radius: 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _status(link),
                const SizedBox(height: 12),
                if (_scanning)
                  Row(children: [
                    const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5)),
                    const SizedBox(width: 10),
                    Text('Looking for your TV…', style: bodyStyle(size: 16, weight: FontWeight.w700)),
                  ]),
                for (final tv in _found) _tvRow(link, tv),
                if (!_scanning && _found.isEmpty) ...[
                  Text('No TV found. Make sure the TV app is open and both are on the same Wi-Fi.',
                      key: const Key('tv-none-help'), style: bodyStyle(size: 15, color: C.pAmber)),
                  const SizedBox(height: 10),
                ],
                if (!_scanning)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      key: const Key('tv-search-again'),
                      onPressed: () => setState(_scan),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Search again'),
                    ),
                  ),
              ]),
            ),
            if (link.status == LinkStatus.needsCode) ...[
              const SizedBox(height: 16),
              _codeCard(link),
              const SizedBox(height: 16),
              _keypad(),
            ],
          ]);
        },
      );

  Widget _status(TvLink link) {
    final (icon, text, color) = switch (link.status) {
      LinkStatus.off => (Icons.tv_off, link.error ?? 'Choose your TV', C.pMute),
      LinkStatus.connecting => (Icons.sync, link.error ?? 'Connecting to ${link.tvName ?? 'your TV'}…', C.pMute),
      LinkStatus.needsCode => (Icons.pin, 'The TV is showing a code', C.pAmber),
      LinkStatus.ready => (Icons.check_circle, 'Paired with ${link.tvName ?? 'TV'}', C.green),
    };
    return Row(children: [
      Icon(icon, color: color, size: 20),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: bodyStyle(size: 16, weight: FontWeight.w700))),
    ]);
  }

  Widget _tvRow(TvLink link, FoundTv tv) {
    final current = link.tvId == tv.id && link.status != LinkStatus.off;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: current ? C.greenSoft : C.biscuit,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: Key('tv-${tv.id}'),
          borderRadius: BorderRadius.circular(16),
          onTap: () => _choose(tv),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Icon(Icons.tv, color: current ? C.green : C.pInk),
              const SizedBox(width: 12),
              Expanded(child: Text(tv.name, style: bodyStyle(size: 17, weight: FontWeight.w800))),
              Icon(current ? Icons.check_circle : Icons.chevron_right, color: current ? C.green : C.pMute),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _codeCard(TvLink link) {
    final fail = link.lastPairFail;
    return Container(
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
    );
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
