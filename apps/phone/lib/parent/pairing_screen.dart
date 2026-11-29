// Pair with the TV (LLD 3.2): choose the TV found on the Wi-Fi, then type
// its 4-digit code (tv_picker.dart).
import 'package:chikuu_core/chikuu_core.dart' hide Card;
import 'package:flutter/material.dart';

import '../app/controller.dart';
import '../app/theme.dart';
import 'tv_picker.dart';

class PairingScreen extends StatefulWidget {
  final AppController app;
  final SessionView view;
  const PairingScreen({super.key, required this.app, required this.view});
  @override
  State<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends State<PairingScreen> {
  @override
  Widget build(BuildContext context) {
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
          Text('Open Chikuu on the TV, then choose it here.', style: bodyStyle(size: 16, color: C.pMute)),
          const SizedBox(height: 16),
          TvPicker(link: widget.app.link),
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
                Text('Phone and TV must be on the same Wi-Fi, and the Chikuu TV app must be open.',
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
}
