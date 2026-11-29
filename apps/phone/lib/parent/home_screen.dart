import 'package:flutter/material.dart';

import '../app/content.dart';
import '../app/controller.dart';
import '../app/theme.dart';
import '../config.dart';
import '../link/tv_link.dart';
import 'friends_3d_screen.dart';
import 'library_screen.dart';
import 'progress_screen.dart';
import 'vocabulary_screen.dart';

class HomeScreen extends StatefulWidget {
  final AppController app;

  /// Shown instead of the Chikuu header when this screen is opened as a page (Settings > General).
  final String? title;
  const HomeScreen({super.key, required this.app, this.title});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final TextEditingController _nick = TextEditingController(text: widget.app.prefs.nickname);

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final p = app.prefs;
    final link = app.link;
    final nick = p.nickname.trim();
    Future<void> menu(String v) async {
      if (v == 'forget') await link.forget();
      if (v == 'delete') await _confirmDelete();
      setState(() {});
    }

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        titleSpacing: 20,
        title: widget.title != null ? Text(widget.title!, style: headStyle(size: 20)) : Row(children: [
          Container(
            width: 48,
            height: 48,
            padding: const EdgeInsets.all(6),
            decoration: cardBox(radius: 24, shadow: false),
            child: Image.asset('assets/surya.png'),
          ),
          const SizedBox(width: 12),
          // Expanded + Flexible + FittedBox: the title row shrinks instead of overflowing on narrow screens or large text sizes
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Text('Chikuu', style: headStyle(size: 22)),
                const SizedBox(width: 8),
                const Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: StatusPill('Safe & Private'))),
              ]),
              Text('Parent Space • Home',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: bodyStyle(size: 13, color: C.pMute)),
            ]),
          ),
        ]),
        actions: [
          PopupMenuButton<String>(
            onSelected: menu,
            icon: Container(
              width: 44,
              height: 44,
              decoration: cardBox(radius: 22, shadow: false),
              child: const Icon(Icons.person_outline, color: C.pInk),
            ),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'forget', child: Text('Forget this TV')),
              PopupMenuItem(value: 'delete', child: Text('Delete everything')),
            ],
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          // greeting
          Container(
            padding: const EdgeInsets.all(20),
            decoration: cardBox(radius: 24),
            child: Row(children: [
              Container(
                width: 76,
                height: 76,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: C.biscuit,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: C.pLine, width: 1.5),
                ),
                child: Image.asset('assets/surya.png'),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.circle, size: 9, color: C.green),
                    const SizedBox(width: 6),
                    // one line each, shrunk to fit on narrow (zoomed) screens like the design
                    Flexible(
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('${app.leadName.toUpperCase()} IS READY TO PLAY', style: labelStyle(color: C.green)))),
                  ]),
                  const SizedBox(height: 4),
                  FittedBox(fit: BoxFit.scaleDown, child: Text('Good evening!', style: headStyle(size: 26))),
                  const SizedBox(height: 2),
                  Text(nick.isEmpty ? 'Pick a language and start the story.' : '$nick\'s story is waiting.',
                      style: bodyStyle(size: 15, color: C.pMute)),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          // child profile
          Container(
            padding: const EdgeInsets.all(20),
            decoration: cardBox(radius: 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: C.biscuit, borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.sentiment_satisfied_alt_outlined, color: C.orange),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text('Child Profile', style: headStyle(size: 20))),
                if (nick.isNotEmpty) StatusPill(nick, fg: C.orange, bg: C.biscuit),
              ]),
              const SizedBox(height: 20),
              Text('NICKNAME', style: labelStyle()),
              const SizedBox(height: 8),
              TextField(
                controller: _nick,
                style: bodyStyle(size: 17, weight: FontWeight.w700),
                decoration: InputDecoration(
                  hintText: 'Nickname (stays on this phone)',
                  hintStyle: bodyStyle(size: 15, color: C.pMute),
                  suffixIcon: const Icon(Icons.edit_outlined, color: C.pMute, size: 20),
                ),
                onChanged: (v) => setState(() => p.nickname = v),
              ),
              const SizedBox(height: 20),
              Text('AGE GROUP', style: labelStyle()),
              const SizedBox(height: 8),
              Row(children: [
                for (final a in ['3-5', '6-8']) ...[
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => p.ageBand = a),
                      child: Container(
                        height: 56,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: p.ageBand == a ? C.orange : Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: p.ageBand == a ? C.orange : C.pLine, width: 1.5),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (p.ageBand == a) ...[
                            const Icon(Icons.check, size: 20, color: Colors.white),
                            const SizedBox(width: 6),
                          ],
                          Text('$a years',
                              style: bodyStyle(
                                  size: 16,
                                  weight: FontWeight.w800,
                                  color: p.ageBand == a ? Colors.white : C.pInk)),
                        ]),
                      ),
                    ),
                  ),
                  if (a == '3-5') const SizedBox(width: 12),
                ],
              ]),
              const SizedBox(height: 20),
              Text('COMPANION LANGUAGE', style: labelStyle()),
              const SizedBox(height: 8),
              for (final l in ['te', 'hi'])
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: GestureDetector(
                    onTap: () => setState(() => p.lang = l),
                    child: Container(
                      height: 60,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: p.lang == l ? C.greenSoft : Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: p.lang == l ? C.green : C.pLine, width: 1.5),
                      ),
                      child: Row(children: [
                        Icon(p.lang == l ? Icons.check_circle : Icons.radio_button_unchecked,
                            color: p.lang == l ? C.green : C.pLine, size: 28),
                        const SizedBox(width: 12),
                        Text(langNames[l]!, style: bodyStyle(size: 20, weight: FontWeight.w800)),
                        const Spacer(),
                        if (p.lang == l)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: C.green),
                            ),
                            child: Text('Selected', style: bodyStyle(size: 13, weight: FontWeight.w700, color: C.green)),
                          )
                        else
                          Text('Tap to choose', style: bodyStyle(size: 14, color: C.pMute)),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 16),
          // TV status
          Container(
            padding: const EdgeInsets.all(16),
            decoration: cardBox(radius: 24),
            child: Row(children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: link.status == LinkStatus.ready ? C.greenSoft : C.biscuit,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: C.pLine, width: 1.5),
                ),
                child: Icon(Icons.tv, color: link.status == LinkStatus.ready ? C.green : C.pMute, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    switch (link.status) {
                      LinkStatus.ready => link.tvName ?? 'TV connected',
                      LinkStatus.connecting => 'Connecting to ${link.tvName ?? 'your TV'}…',
                      LinkStatus.needsCode => 'TV is asking for its code',
                      LinkStatus.off => p.tvHost == null ? 'No TV paired yet' : 'TV not connected',
                    },
                    style: headStyle(size: 17),
                  ),
                  const SizedBox(height: 2),
                  Text(link.status == LinkStatus.ready ? 'Paired · ready' : 'You can pair when you start',
                      style: bodyStyle(size: 14, color: C.pMute)),
                ]),
              ),
              if (link.status == LinkStatus.ready) const StatusPill('Ready'),
            ]),
          ),
          if (!AppConfig.hasBackend) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: cardBox(color: C.pAmberSoft, radius: 20, shadow: false),
              child: Text(
                'Practice mode: no backend address was built in, so the child\'s words are typed on the phone. '
                'Build with --dart-define=BACKEND_URL=… and BACKEND_TOKEN=… for real speech.',
                style: bodyStyle(size: 14, color: C.pAmber),
              ),
            ),
          ],
          const SizedBox(height: 20),
          BigButton(
            label: 'Start TV Session',
            icon: Icons.play_arrow_rounded,
            onPressed: () {
              app.sessionLang = p.lang;
              app.machine.startTapped();
            },
          ),
          const SizedBox(height: 10),
          Text('${app.content.registry.friends.map((f) => f.name(p.lang)).join(' & ')} will appear on screen and play in ${langNames[p.lang] ?? p.lang}.',
              textAlign: TextAlign.center, style: bodyStyle(size: 14, color: C.pMute)),
          const SizedBox(height: 20),
          Row(children: [
            Expanded(
              child: _navCard(Icons.menu_book_outlined, 'Words', 'Word Vault',
                  () => Navigator.push(context, MaterialPageRoute(builder: (_) => VocabularyScreen(app: app)))),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _navCard(Icons.insights_outlined, 'Progress', 'How it is going',
                  () => Navigator.push(context, MaterialPageRoute(builder: (_) => ProgressScreen(app: app)))),
            ),
          ]),
          const SizedBox(height: 12),
          _navCard(Icons.auto_stories_outlined, 'Lesson library', 'Topics, festivals and stories',
              () => Navigator.push(context, MaterialPageRoute(builder: (_) => LibraryScreen(app: app)))),
          const SizedBox(height: 12),
          _navCard(Icons.view_in_ar_outlined, '3D friends', 'Turn and play with the friends in 3D',
              () => Navigator.push(context, MaterialPageRoute(builder: (_) => Friends3dScreen(app: app)))),
          const SizedBox(height: 20),
          // controls
          Container(
            padding: const EdgeInsets.all(16),
            decoration: cardBox(radius: 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.shield_outlined, size: 20, color: C.pMute),
                const SizedBox(width: 8),
                Text('PARENT CONTROLS', style: labelStyle()),
              ]),
              const SizedBox(height: 12),
              _controlRow(Icons.tv_off_outlined, 'Forget this TV', C.pInk, C.pLine, Colors.white,
                  Icons.chevron_right, () => menu('forget')),
              const SizedBox(height: 10),
              _controlRow(Icons.delete_outline, 'Delete everything', C.danger, const Color(0xFFF3C9C4),
                  C.dangerSoft, Icons.arrow_forward, () => menu('delete')),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _navCard(IconData icon, String title, String sub, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: cardBox(radius: 22),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: C.biscuit, borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: C.orange),
            ),
            const SizedBox(height: 10),
            Text(title, style: headStyle(size: 18)),
            Text(sub, style: bodyStyle(size: 13, color: C.pMute)),
          ]),
        ),
      );

  Widget _controlRow(IconData icon, String text, Color fg, Color border, Color bg, IconData tail, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          height: 58,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: border, width: 1.5),
          ),
          child: Row(children: [
            Icon(icon, color: fg, size: 22),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: bodyStyle(size: 16, weight: FontWeight.w700, color: fg))),
            Icon(tail, color: fg, size: 20),
          ]),
        ),
      );

  Future<void> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete everything?'),
        content: const Text('This removes the child profile, consent, word progress and the TV pairing from this phone. It cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) {
      await widget.app.deleteEverything();
      _nick.text = '';
    }
  }
}
