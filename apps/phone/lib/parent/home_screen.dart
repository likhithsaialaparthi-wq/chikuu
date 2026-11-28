import 'package:flutter/material.dart';

import '../app/content.dart';
import '../app/controller.dart';
import '../app/theme.dart';
import '../config.dart';
import '../link/tv_link.dart';

class HomeScreen extends StatefulWidget {
  final AppController app;
  const HomeScreen({super.key, required this.app});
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chikuu', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'forget') await link.forget();
              if (v == 'delete') await _confirmDelete();
              setState(() {});
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'forget', child: Text('Forget this TV')),
              PopupMenuItem(value: 'delete', child: Text('Delete everything')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(children: [
            Image.asset('assets/surya.png', height: 96),
            const SizedBox(width: 12),
            const Expanded(
              child: Text('Good evening!\nSurya is ready to play.',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: C.pInk)),
            ),
          ]),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Your child', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 8),
                TextField(
                  controller: _nick,
                  decoration: const InputDecoration(labelText: 'Nickname (stays on this phone)'),
                  onChanged: (v) => p.nickname = v,
                ),
                const SizedBox(height: 12),
                const Text('Age', style: TextStyle(color: C.pMute)),
                Wrap(spacing: 8, children: [
                  for (final a in ['3-5', '6-8'])
                    ChoiceChip(
                      label: Text('$a years'),
                      selected: p.ageBand == a,
                      onSelected: (_) => setState(() => p.ageBand = a),
                    ),
                ]),
                const SizedBox(height: 8),
                const Text('Language', style: TextStyle(color: C.pMute)),
                Wrap(spacing: 8, children: [
                  for (final l in ['te', 'hi'])
                    ChoiceChip(
                      label: Text(langNames[l]!),
                      selected: p.lang == l,
                      onSelected: (_) => setState(() => p.lang = l),
                    ),
                ]),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: Icon(Icons.tv,
                  color: link.status == LinkStatus.ready ? C.leaf : C.pMute, size: 32),
              title: Text(switch (link.status) {
                LinkStatus.ready => link.tvName ?? 'TV connected',
                LinkStatus.connecting => 'Connecting to ${link.address}…',
                LinkStatus.needsCode => 'TV is asking for its code',
                LinkStatus.off => p.tvHost == null ? 'No TV paired yet' : 'TV not connected',
              }),
              subtitle: Text(link.status == LinkStatus.ready ? 'Paired · ready' : 'You can pair when you start'),
            ),
          ),
          if (!AppConfig.hasBackend)
            Card(
              color: C.pAmberSoft,
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  'Practice mode: no backend address was built in, so the child\'s words are typed on the phone. '
                  'Build with --dart-define=BACKEND_URL=… and BACKEND_TOKEN=… for real speech.',
                  style: TextStyle(color: C.pAmber),
                ),
              ),
            ),
          const SizedBox(height: 20),
          FilledButton.icon(
            icon: const Icon(Icons.play_arrow_rounded, size: 28),
            label: const Text('Start TV session'),
            onPressed: () {
              app.sessionLang = p.lang;
              app.machine.startTapped();
            },
          ),
        ],
      ),
    );
  }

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
