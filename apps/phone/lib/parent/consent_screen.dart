// Consent in plain words (LLD 19). No child screen without it.
import 'package:flutter/material.dart';

import '../app/controller.dart';
import '../app/theme.dart';
import '../speech/sarvam.dart';

class ConsentScreen extends StatefulWidget {
  final AppController app;
  const ConsentScreen({super.key, required this.app});
  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  bool _ok = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Before we play')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _section(Icons.phone_android, 'Stored on this phone',
              'Your child\'s nickname, age band, word results and timings.'),
          _section(Icons.block, 'Never stored', 'Audio, recordings or photos. No camera is used.'),
          _section(Icons.record_voice_over, 'Who hears speech while playing',
              'Sarvam, Wispr and Google (the phone\'s recogniser) turn speech into text. The app keeps none of it.'),
          _section(Icons.delete_outline, 'Delete everything', 'Available at any time from the menu on the home screen.'),
          const SizedBox(height: 8),
          CheckboxListTile(
            value: _ok,
            onChanged: (v) => setState(() => _ok = v ?? false),
            title: const Text('I am the parent or guardian and I agree.'),
            controlAffinity: ListTileControlAffinity.leading,
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _ok
                ? () async {
                    final s = widget.app.childSpeech;
                    if (s is SarvamProvider) await s.ensurePermission(); // mic permission now, not mid-game
                    widget.app.machine.consentAccepted();
                  }
                : null,
            child: const Text('Agree and continue'),
          ),
        ],
      ),
    );
  }

  Widget _section(IconData icon, String title, String body) => Card(
        child: ListTile(
          leading: Icon(icon, color: C.pTeal),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(body),
        ),
      );
}
