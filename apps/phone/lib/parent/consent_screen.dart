// Consent in plain words (LLD 19). No child screen without it.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:record/record.dart';

import '../app/controller.dart';
import '../app/theme.dart';

class ConsentScreen extends StatefulWidget {
  final AppController app;

  /// Kid entry: called once consent is saved. Without it, Agree moves the TV session on.
  final VoidCallback? onAccepted;
  const ConsentScreen({super.key, required this.app, this.onAccepted});

  /// Asks the phone for the microphone (now, not mid-game). Replaceable in
  /// widget tests, where creating the recorder fails.
  @visibleForTesting
  static Future<bool> Function() askMic = _askMic;

  static Future<bool> _askMic() async {
    final rec = AudioRecorder();
    try {
      return await rec.hasPermission();
    } catch (_) {
      return false;
    } finally {
      unawaited(rec.dispose());
    }
  }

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
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Center(
            child: Stack(clipBehavior: Clip.none, children: [
              Container(
                width: 72,
                height: 72,
                decoration: const BoxDecoration(color: C.greenSoft, shape: BoxShape.circle),
                child: const Icon(Icons.verified_user_outlined, color: C.green, size: 36),
              ),
              Positioned(
                right: -10,
                top: -4,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: const BoxDecoration(color: C.pAmberSoft, shape: BoxShape.circle),
                  child: const Icon(Icons.hearing, color: C.orange, size: 18),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: cardBox(radius: 14, shadow: false),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.lock_outline, size: 14, color: C.pMute),
                const SizedBox(width: 6),
                Text('PARENTS ONLY', style: labelStyle().copyWith(fontSize: 12)),
              ]),
            ),
          ),
          const SizedBox(height: 14),
          Text('Your Child\'s Privacy Comes First',
              textAlign: TextAlign.center, style: headStyle(size: 28, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text('Our clear, uncompromised safety promise',
              textAlign: TextAlign.center, style: bodyStyle(size: 16, color: C.pMute)),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: cardBox(radius: 24),
            child: Column(children: [
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                ClipOval(child: Image.asset('assets/surya.png', width: 72, height: 72, fit: BoxFit.cover)),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: cardBox(color: C.pAmberSoft, radius: 20, shadow: false),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        const Icon(Icons.mic_none, size: 16, color: C.pAmber),
                        const SizedBox(width: 4),
                        Text('${widget.app.leadName}\'s Promise', style: bodyStyle(size: 14, weight: FontWeight.w800, color: C.pAmber)),
                      ]),
                      const SizedBox(height: 4),
                      Text('“I only listen while we are playing together.”',
                          style: bodyStyle(size: 15, weight: FontWeight.w600)),
                    ]),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              _section(Icons.phone_android, C.green, C.greenSoft, 'Stored on this phone',
                  'Your child\'s nickname, age band, word results and timings.'),
              _section(Icons.cloud_off_outlined, C.orange, C.pAmberSoft, "We don't store your child's voice.",
                  'No recordings or photos are kept. No camera is used.'),
              _section(Icons.record_voice_over_outlined, C.pAmber, C.biscuit, 'Who hears speech while playing',
                  'Sarvam, Wispr and Google (the phone\'s recogniser) turn speech into text. The app keeps none of it.'),
              _section(Icons.forum_outlined, C.pAmber, C.biscuit, 'Live talk (only if a parent turns it on)',
                  'If a parent turns on Live talk, what your child says goes as text to our server and to an AI model '
                  '(Claude by Anthropic) and to Sarvam for speech; replies are written by AI and checked by a filter, '
                  'not a person.'),
              _section(Icons.delete_outline, C.pAmber, C.biscuit, 'Delete everything',
                  'Available at any time from the menu on the home screen.'),
            ]),
          ),
          const SizedBox(height: 16),
          InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: () => setState(() => _ok = !_ok),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: cardBox(radius: 24),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Checkbox(
                  value: _ok,
                  onChanged: (v) => setState(() => _ok = v ?? false),
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Flexible(child: Text('Parental Confirmation', style: headStyle(size: 17))),
                      const SizedBox(width: 8),
                      const StatusPill('Required'),
                    ]),
                    const SizedBox(height: 6),
                    Text('I am the parent or guardian and I agree.', style: bodyStyle(size: 15, color: C.pMute)),
                  ]),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 14),
          Text('Next, the phone asks to use the microphone, so your child can talk with the friends.',
              key: const Key('consent-mic-note'), textAlign: TextAlign.center, style: bodyStyle(size: 14, color: C.pMute)),
          const SizedBox(height: 14),
          BigButton(
            key: const Key('consent-agree'),
            label: 'Agree & Continue',
            icon: Icons.arrow_forward,
            onPressed: _ok ? _agree : null,
          ),
          const SizedBox(height: 12),
          Text('You can delete everything any time from the home screen menu.',
              textAlign: TextAlign.center, style: bodyStyle(size: 14, color: C.pMute)),
        ],
      ),
    );
  }

  Future<void> _agree() async {
    await ConsentScreen.askMic();
    final done = widget.onAccepted;
    if (done == null) {
      widget.app.machine.consentAccepted();
      return;
    }
    await widget.app.saveConsent();
    widget.app.machine.hasConsent = true;
    done();
  }

  Widget _section(IconData icon, Color fg, Color bg, String title, String body) => Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: C.pBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: C.pLine, width: 1.5),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: fg, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: headStyle(size: 17)),
              const SizedBox(height: 4),
              Text(body, style: bodyStyle(size: 15, color: C.pMute)),
            ]),
          ),
        ]),
      );
}
