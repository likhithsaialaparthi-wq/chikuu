// Progress (Stitch "progress_fluency"). The app keeps no session history yet,
// so this shows only real numbers and an honest empty state: no charts, streaks or scores.
import 'package:flutter/material.dart';

import '../app/content.dart';
import '../app/controller.dart';
import '../app/theme.dart';

class ProgressScreen extends StatelessWidget {
  final AppController app;
  const ProgressScreen({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    final p = app.prefs;
    final lang = p.lang;
    final lname = langNames[lang] ?? lang;
    final nick = p.nickname.trim();
    final available = app.content.words.where((w) => w.langs.containsKey(lang)).length;
    final practice = p.needsPractice(lang).length;
    return Scaffold(
      backgroundColor: C.pBg,
      appBar: AppBar(title: Text('Progress', style: headStyle(size: 20))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        Row(children: [
          Container(
            width: 48,
            height: 48,
            padding: const EdgeInsets.all(6),
            decoration: cardBox(radius: 24, shadow: false),
            child: Image.asset('assets/surya.png'),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(nick.isEmpty ? 'Your child' : nick, style: headStyle(size: 24))),
          StatusPill(lname),
        ]),
        const SizedBox(height: 6),
        Text('Joyful bilingual immersion & speech mastery', style: bodyStyle(size: 15, color: C.pMute)),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: _stat(Icons.menu_book_outlined, '$available', 'words in $lname')),
          const SizedBox(width: 12),
          Expanded(child: _stat(Icons.favorite_border, '$practice', 'to practise again')),
        ]),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: cardBox(radius: 28),
          child: Column(children: [
            Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(color: C.biscuit, shape: BoxShape.circle),
              child: const Icon(Icons.insights_outlined, size: 36, color: C.orange),
            ),
            const SizedBox(height: 16),
            Text('Progress appears after a few sessions', textAlign: TextAlign.center, style: headStyle(size: 20)),
            const SizedBox(height: 8),
            Text(
              'Weekly rhythm and speech quality will show up here once ${nick.isEmpty ? 'your child' : nick} has played a few times.',
              textAlign: TextAlign.center,
              style: bodyStyle(size: 15, color: C.pMute),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: cardBox(color: C.biscuit, radius: 20, shadow: false),
          child: Row(children: [
            const Icon(Icons.verified_user_outlined, color: C.green),
            const SizedBox(width: 12),
            Expanded(
              child: Text('Speech is not recorded or stored. Only which words need practice is kept, on this phone.',
                  style: bodyStyle(size: 14, color: C.pMute)),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _stat(IconData icon, String value, String label) => Container(
        padding: const EdgeInsets.all(16),
        decoration: cardBox(radius: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: C.orange),
          const SizedBox(height: 8),
          Text(value, style: headStyle(size: 28)),
          Text(label, style: bodyStyle(size: 14, color: C.pMute)),
        ]),
      );
}
