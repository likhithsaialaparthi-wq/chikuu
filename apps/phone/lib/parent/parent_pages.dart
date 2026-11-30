// Building blocks and inner pages of the parent tabs (parent_shell.dart):
// the tab layout, tiles, switches, "Coming soon", area pages, friends, TV, data.
import 'package:flutter/material.dart';

import '../app/controller.dart';
import '../app/theme.dart';
import '../library/models.dart';
import '../link/tv_link.dart';
import 'friends_3d_screen.dart';
import 'library_filter_screen.dart';
import 'library_screen.dart';
import 'parent_areas.dart';
import 'parent_entry.dart';
import 'tv_picker.dart';

class TileSpec {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const TileSpec(this.label, this.icon, this.onTap);
}

/// The round home icon at the top left of the parent pages.
class HomeBadge extends StatelessWidget {
  final bool selected;
  final VoidCallback? onTap;
  const HomeBadge({super.key, this.selected = false, this.onTap});
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Home',
        button: onTap != null,
        child: InkWell(
          key: onTap == null ? null : const Key('parent-home'),
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Container(
            width: 48,
            height: 48,
            decoration: cardBox(radius: 24, shadow: false, color: selected ? C.biscuit : C.pCard),
            child: Icon(Icons.home_rounded, color: selected ? C.orange : C.pInk),
          ),
        ),
      );
}

/// Title row with the home icon and a small friends picture, a scrolling
/// 2-column tile grid, then one wide action.
class TabPage extends StatelessWidget {
  final String title;
  final VoidCallback onHome;
  final List<TileSpec> tiles;
  final Widget action;
  final String slot;
  const TabPage(
      {super.key, required this.title, required this.onHome, required this.tiles, required this.action, required this.slot});

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(children: [
            HomeBadge(onTap: onHome),
            const SizedBox(width: 12),
            Expanded(
              child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: headStyle(size: 22)),
            ),
            const SizedBox(width: 12),
            SizedBox(width: 64, height: 64, child: FriendsPicture(height: 64, radius: 18, slot: slot)),
          ]),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, mainAxisExtent: 124),
            itemCount: tiles.length,
            itemBuilder: (context, i) => _Tile(tiles[i]),
          ),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), child: action),
      ]);
}

class _Tile extends StatelessWidget {
  final TileSpec t;
  const _Tile(this.t);
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: t.onTap,
          child: Ink(
            padding: const EdgeInsets.all(14),
            decoration: cardBox(radius: 22),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: C.biscuit, borderRadius: BorderRadius.circular(12)),
                child: Icon(t.icon, color: C.orange),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Text(t.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: headStyle(size: 17)),
                ),
              ),
            ]),
          ),
        ),
      );
}

/// A wide on/off row saved in Prefs.
class PrefSwitch extends StatefulWidget {
  final String label, note;
  final bool Function() read;
  final void Function(bool) write;

  /// False: the switch is greyed out and stays off (the feature cannot work in this build).
  final bool enabled;
  const PrefSwitch(
      {super.key, required this.label, required this.note, required this.read, required this.write, this.enabled = true});
  @override
  State<PrefSwitch> createState() => _PrefSwitchState();
}

class _PrefSwitchState extends State<PrefSwitch> {
  @override
  Widget build(BuildContext context) {
    final on = widget.enabled && widget.read();
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      decoration: cardBox(radius: 20),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('${widget.label}: ${on ? 'on' : 'off'}', style: headStyle(size: 17)),
            Text(widget.note, style: bodyStyle(size: 13, color: C.pMute)),
          ]),
        ),
        Switch(value: on, onChanged: widget.enabled ? (v) => setState(() => widget.write(v)) : null),
      ]),
    );
  }
}

/// An honest page for a tile whose feature is not built yet.
class ComingSoonScreen extends StatelessWidget {
  final String title, line;
  const ComingSoonScreen({super.key, required this.title, required this.line});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.pBg,
        appBar: AppBar(title: Text(title, style: headStyle(size: 20))),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
          const FriendsPicture(height: 220, slot: ParentArt.soon),
          const SizedBox(height: 20),
          const Center(child: StatusPill('Coming soon', fg: C.pAmber, bg: C.pAmberSoft)),
          const SizedBox(height: 12),
          Text(line, textAlign: TextAlign.center, style: bodyStyle(size: 16)),
        ]),
      );
}

/// Topics in [area] that pass the parent's filter, English titles.
Future<List<TopicTags>> areaTopics(AppController app, ParentArea area) async {
  final lang = app.prefs.lang;
  final out = [
    for (final t in await app.allTopics())
      if (area.covers(t) && app.filter.matches(t, lang)) t
  ]..sort((a, b) => a.titleFor('en').compareTo(b.titleFor('en')));
  return out;
}

Widget _infoCard(String text) => Container(
      padding: const EdgeInsets.all(16),
      decoration: cardBox(radius: 20, shadow: false),
      child: Text(text, style: bodyStyle(size: 15, color: C.pMute)),
    );

/// Plan > area: the topics the child can get in that area; tap one to see it.
class AreaPlanScreen extends StatelessWidget {
  final AppController app;
  final ParentArea area;
  const AreaPlanScreen({super.key, required this.app, required this.area});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.pBg,
        appBar: AppBar(title: Text('Plan: ${area.label}', style: headStyle(size: 20))),
        body: ListenableBuilder(
          listenable: app,
          builder: (context, _) => FutureBuilder<List<TopicTags>>(
            future: areaTopics(app, area),
            builder: (context, snap) {
              final topics = snap.data ?? const <TopicTags>[];
              return ListView(padding: const EdgeInsets.all(16), children: [
                Text('${topics.length} topics match your choices', style: labelStyle()),
                const SizedBox(height: 12),
                if (snap.connectionState == ConnectionState.done && topics.isEmpty) ...[
                  _infoCard('No topics in this area match your choices yet.'),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LibraryFilterScreen(app: app))),
                    child: const Text('Choose topics'),
                  ),
                ],
                for (final t in topics)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: ListTile(
                        title: Text(t.titleFor('en'), style: headStyle(size: 16)),
                        subtitle: Text('Ages ${t.agesMin}-${t.agesMax}', style: bodyStyle(size: 13, color: C.pMute)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TopicScreen(app: app, topic: t))),
                      ),
                    ),
                  ),
              ]);
            },
          ),
        ),
      );
}

/// Report > area: what is open to the child in that area. No scores yet.
class AreaReportScreen extends StatelessWidget {
  final AppController app;
  final ParentArea area;
  const AreaReportScreen({super.key, required this.app, required this.area});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.pBg,
        appBar: AppBar(title: Text('Report: ${area.label}', style: headStyle(size: 20))),
        body: FutureBuilder<List<TopicTags>>(
          future: areaTopics(app, area),
          builder: (context, snap) {
            final topics = snap.data ?? const <TopicTags>[];
            return ListView(padding: const EdgeInsets.all(16), children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: cardBox(radius: 22),
                child: Row(children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(color: C.biscuit, borderRadius: BorderRadius.circular(16)),
                    child: Icon(area.icon, color: C.orange, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${topics.length}', style: headStyle(size: 28)),
                      Text('topics open to your child', style: bodyStyle(size: 14, color: C.pMute)),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(height: 12),
              _infoCard('Progress by area appears after the first sessions.'),
              const SizedBox(height: 12),
              for (final t in topics)
                ListTile(
                  leading: const Icon(Icons.check_circle_outline, color: C.green),
                  title: Text(t.titleFor('en'), style: bodyStyle(size: 15, weight: FontWeight.w700)),
                ),
            ]);
          },
        ),
      );
}

/// Model Settings > Models type: the friends in the registry.
class FriendsListScreen extends StatelessWidget {
  final AppController app;
  const FriendsListScreen({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    final friends = app.content.registry.friends;
    return Scaffold(
      backgroundColor: C.pBg,
      appBar: AppBar(title: Text('Models type', style: headStyle(size: 20))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('THE FRIENDS', style: labelStyle()),
        const SizedBox(height: 8),
        if (friends.isEmpty) _infoCard('No friends are on this phone yet.'),
        for (final f in friends)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.face_outlined, color: C.orange),
                title: Text(f.name('en'), style: headStyle(size: 17)),
                subtitle: f.gender.isEmpty
                    ? null
                    : Text('${f.gender[0].toUpperCase()}${f.gender.substring(1)}',
                        style: bodyStyle(size: 13, color: C.pMute)),
              ),
            ),
          ),
        const SizedBox(height: 12),
        BigButton(
          label: 'See the friends in 3D',
          icon: Icons.view_in_ar_outlined,
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Friends3dScreen(app: app))),
        ),
      ]),
    );
  }
}

/// Devices > TVs: the paired TV and "Forget this TV".
class TvScreen extends StatelessWidget {
  final AppController app;
  const TvScreen({super.key, required this.app});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.pBg,
        appBar: AppBar(title: Text('TVs', style: headStyle(size: 20))),
        body: ListenableBuilder(
          listenable: app.link,
          builder: (context, _) {
            final link = app.link;
            final p = app.prefs;
            final name = link.tvName ?? p.tvName;
            final relay = link.viaRelay || p.tvRelay;
            final paired = p.tvHost != null || relay || name != null;
            return ListView(padding: const EdgeInsets.all(16), children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: cardBox(radius: 22),
                child: Row(children: [
                  Icon(Icons.tv, size: 32, color: link.status == LinkStatus.ready ? C.green : C.pMute),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(paired ? (name ?? 'Paired TV') : 'No TV paired yet', style: headStyle(size: 18)),
                      Text(
                        switch (link.status) {
                          LinkStatus.ready => relay ? 'Connected over the internet' : 'Connected',
                          LinkStatus.connecting => 'Connecting…',
                          LinkStatus.needsCode => 'The TV is asking for its code',
                          LinkStatus.off => paired ? 'Not connected now' : 'Not connected',
                        },
                        style: bodyStyle(size: 14, color: C.pMute),
                      ),
                      if (relay && link.status != LinkStatus.ready)
                        Text('Joined with a TV code (over the internet)', style: bodyStyle(size: 13, color: C.pMute)),
                    ]),
                  ),
                  if (link.status == LinkStatus.ready) const StatusPill('Ready'),
                ]),
              ),
              if (!p.useTv) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: cardBox(color: C.pAmberSoft, radius: 20, shadow: false),
                  child: Text('"Use the TV" is off. This is saved; sessions still start on the TV for now.',
                      style: bodyStyle(size: 14, color: C.pAmber)),
                ),
              ],
              const SizedBox(height: 12),
              Text('Choose a TV', style: headStyle(size: 18)),
              const SizedBox(height: 8),
              TvPicker(link: link),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: paired ? () => _forget(context) : null,
                icon: const Icon(Icons.tv_off_outlined),
                label: const Text('Forget this TV'),
              ),
            ]);
          },
        ),
      );

  Future<void> _forget(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Forget this TV?'),
        content: const Text('The phone unpairs from the TV. You can pair again from Start TV Session.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Forget')),
        ],
      ),
    );
    if (ok == true) await app.link.forget();
  }
}

/// Settings > Data: "Delete everything" on this phone.
class DataScreen extends StatelessWidget {
  final AppController app;
  final VoidCallback onDeleted;
  const DataScreen({super.key, required this.app, required this.onDeleted});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.pBg,
        appBar: AppBar(title: Text('Data', style: headStyle(size: 20))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          _infoCard('Chikuu keeps the child profile, consent, word progress, topic choices, parent PINs and the TV pairing '
              'on this phone. It keeps no audio and no transcripts.'),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: C.danger,
              backgroundColor: C.dangerSoft,
              side: const BorderSide(color: C.danger, width: 1.5),
            ),
            onPressed: () => _confirmDelete(context),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete everything'),
          ),
        ]),
      );

  Future<void> _confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete everything?'),
        content: const Text(
            'This removes the child profile, consent, word progress, parent PINs and the TV pairing from this phone. '
            'It cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await app.deleteEverything();
    onDeleted();
    if (context.mounted) Navigator.popUntil(context, (r) => r.isFirst);
  }
}
