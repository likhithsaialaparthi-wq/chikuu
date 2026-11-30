// The parent space after the PIN: Home plus 5 tabs (Plan, Report, Models,
// Devices, Settings) with one bottom bar. Every tab is a title, the friends
// picture, a 2-column tile grid and one wide action.
import 'package:flutter/material.dart';

import '../app/controller.dart';
import '../app/theme.dart';
import 'friend_settings_screen.dart';
import 'friends_3d_screen.dart';
import 'home_screen.dart';
import 'library_filter_screen.dart';
import 'library_screen.dart';
import 'parent_areas.dart';
import 'parent_entry.dart';
import 'parent_pages.dart';
import '../talk/live_talk.dart';
import 'progress_screen.dart';

/// "Good morning" / "Good afternoon" / "Good evening" for [now].
String timeGreeting(DateTime now) => now.hour < 12
    ? 'Good morning'
    : now.hour < 17
        ? 'Good afternoon'
        : 'Good evening';

const _tabs = [
  (label: 'Plan', icon: Icons.event_note_outlined, key: 'tab-plan'),
  (label: 'Report', icon: Icons.insights_outlined, key: 'tab-report'),
  (label: 'Models', icon: Icons.smart_toy_outlined, key: 'tab-models'),
  (label: 'Devices', icon: Icons.devices_other_outlined, key: 'tab-devices'),
  (label: 'Settings', icon: Icons.settings_outlined, key: 'tab-settings'),
];

class ParentShell extends StatelessWidget {
  final AppController app;
  final String parentName;

  /// null = Home, else the tab index (0..4).
  final int? tab;
  final ValueChanged<int?> onTab;

  /// Back to Login (after "Delete everything").
  final VoidCallback onLock;
  final VoidCallback onAddParent;

  const ParentShell({
    super.key,
    required this.app,
    required this.parentName,
    required this.tab,
    required this.onTab,
    required this.onLock,
    required this.onAddParent,
  });

  @override
  Widget build(BuildContext context) {
    void home() => onTab(null);
    return Scaffold(
      backgroundColor: C.pBg,
      body: SafeArea(
        bottom: false,
        child: IndexedStack(index: tab == null ? 0 : tab! + 1, children: [
          _HomeTab(app: app, parentName: parentName),
          _planTab(context, home),
          _reportTab(context, home),
          _modelsTab(context, home),
          _devicesTab(context, home),
          _settingsTab(context, home),
        ]),
      ),
      bottomNavigationBar: _TabBar(selected: tab, onTab: onTab),
    );
  }

  void _push(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  TileSpec _soon(BuildContext context, String label, IconData icon, String line) =>
      TileSpec(label, icon, () => _push(context, ComingSoonScreen(title: label, line: line)));

  Widget _planTab(BuildContext context, VoidCallback home) => TabPage(
        title: 'Plan',
        onHome: home,
        slot: ParentArt.plan,
        tiles: [
          for (final a in kParentAreas)
            TileSpec(a.label, a.icon, () => _push(context, AreaPlanScreen(app: app, area: a))),
        ],
        action: BigButton(
          label: 'Auto Plan',
          icon: Icons.auto_awesome_outlined,
          onPressed: () => _push(context, LibraryScreen(app: app)),
        ),
      );

  Widget _reportTab(BuildContext context, VoidCallback home) => TabPage(
        title: 'Performance Report',
        onHome: home,
        slot: ParentArt.report,
        tiles: [
          for (final a in kParentAreas)
            TileSpec(a.label, a.icon, () => _push(context, AreaReportScreen(app: app, area: a))),
        ],
        action: BigButton(label: 'Overall Report', onPressed: () => _push(context, ProgressScreen(app: app))),
      );

  Widget _modelsTab(BuildContext context, VoidCallback home) => TabPage(
        title: 'Model Settings',
        onHome: home,
        slot: ParentArt.models,
        tiles: [
          TileSpec('Models type', Icons.face_outlined, () => _push(context, FriendsListScreen(app: app))),
          _soon(context, 'Usage', Icons.timer_outlined, 'See how long the friends talked and played each day.'),
          TileSpec('Friends', Icons.record_voice_over_outlined, () => _push(context, FriendSettingsListScreen(app: app))),
          _soon(context, 'Help', Icons.help_outline, 'Answers to common questions about the friends.'),
        ],
        action: Column(mainAxisSize: MainAxisSize.min, children: [
          PrefSwitch(
            key: const Key('switch-ai-voice'),
            label: 'AI friend voice',
            note: 'Paused for now: the friends use built-in lines.',
            read: () => app.prefs.aiVoiceOn,
            write: (v) => app.prefs.aiVoiceOn = v,
          ),
          const SizedBox(height: 10),
          PrefSwitch(
            key: const Key('switch-live-talk'),
            label: 'Live talk (test)',
            note: liveTalkAvailable
                ? 'Live talk sends what your child says (as text) to our server and to an AI model '
                    "(Claude by Anthropic) to write the friend's reply, and to Sarvam for speech. "
                    'Replies are checked by a safety filter but not by a person. Stay nearby.'
                : 'Unavailable in this build: it needs the server address and app key.',
            enabled: liveTalkAvailable,
            read: () => app.prefs.liveTalkOn,
            write: (v) => app.prefs.liveTalkOn = v,
          ),
        ]),
      );

  Widget _devicesTab(BuildContext context, VoidCallback home) => TabPage(
        title: 'Devices connected',
        onHome: home,
        slot: ParentArt.devices,
        tiles: [
          TileSpec('TVs', Icons.tv, () => _push(context, TvScreen(app: app))),
          _soon(context, 'Bluetooth', Icons.bluetooth, 'Play the friends\' voices on a Bluetooth speaker or headphones.'),
          _soon(context, 'Camera', Icons.photo_camera_outlined, 'Use the phone camera in activities, only when you allow it.'),
          _soon(context, 'Help', Icons.help_outline, 'Step-by-step help for pairing the TV and other devices.'),
        ],
        action: PrefSwitch(
          key: const Key('switch-use-tv'),
          label: 'Use the TV',
          note: 'Saved on this phone. Sessions still start on the TV for now.',
          read: () => app.prefs.useTv,
          write: (v) => app.prefs.useTv = v,
        ),
      );

  Widget _settingsTab(BuildContext context, VoidCallback home) => TabPage(
        title: 'Settings',
        onHome: home,
        slot: ParentArt.settings,
        tiles: [
          TileSpec('General', Icons.child_care,
              () => _push(context, HomeScreen(app: app, title: 'Child profile & language'))),
          TileSpec('Data', Icons.storage_outlined, () => _push(context, DataScreen(app: app, onDeleted: onLock))),
          _soon(context, 'Billing', Icons.receipt_long_outlined, 'Your plan and payments.'),
          _soon(context, 'Usage', Icons.timer_outlined, 'Time spent in Chikuu each day, with daily limits.'),
          _soon(context, 'Community', Icons.groups_outlined, 'Tips and stories from other parents.'),
          _soon(context, 'Report Bug', Icons.bug_report_outlined, 'Tell us when something goes wrong, from inside the app.'),
          TileSpec('Child controls', Icons.shield_outlined, () => _push(context, LibraryFilterScreen(app: app))),
          TileSpec('Content Preference', Icons.tune, () => _push(context, LibraryFilterScreen(app: app))),
        ],
        action: Column(mainAxisSize: MainAxisSize.min, children: [
          BigButton(
            label: 'Request New features',
            onPressed: () => _push(
                context, const ComingSoonScreen(title: 'Request New features', line: 'Tell us what you would like Chikuu to do next.')),
          ),
          TextButton.icon(
            key: const Key('add-parent'),
            onPressed: onAddParent,
            icon: const Icon(Icons.person_add_alt_1_outlined, size: 20),
            label: const Text('Add another parent'),
          ),
        ]),
      );
}

class _HomeTab extends StatelessWidget {
  final AppController app;
  final String parentName;
  const _HomeTab({required this.app, required this.parentName});

  @override
  Widget build(BuildContext context) {
    final p = app.prefs;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      Row(children: [
        const HomeBadge(selected: true),
        const SizedBox(width: 12),
        Expanded(
          child: Text('Parent space', style: bodyStyle(size: 14, color: C.pMute)),
        ),
      ]),
      const SizedBox(height: 14),
      Text('${timeGreeting(DateTime.now())}, $parentName!', style: headStyle(size: 28)),
      const SizedBox(height: 4),
      Text('${app.leadName} and friends are ready when you are.', style: bodyStyle(size: 15, color: C.pMute)),
      const SizedBox(height: 16),
      const AspectRatio(aspectRatio: 1, child: FriendsPicture(radius: 28, slot: ParentArt.home)),
      const SizedBox(height: 20),
      BigButton(
        label: 'Start TV Session',
        icon: Icons.play_arrow_rounded,
        onPressed: () {
          app.sessionLang = p.lang;
          app.machine.startTapped();
        },
      ),
      const SizedBox(height: 8),
      Center(
        child: TextButton.icon(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Friends3dScreen(app: app))),
          icon: const Icon(Icons.view_in_ar_outlined, size: 20),
          label: const Text('3D friends'),
        ),
      ),
    ]);
  }
}

class _TabBar extends StatelessWidget {
  final int? selected;
  final ValueChanged<int?> onTab;
  const _TabBar({required this.selected, required this.onTab});

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(
          color: C.pCard,
          border: Border(top: BorderSide(color: C.pLine, width: 1.5)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Row(children: [
              for (var i = 0; i < _tabs.length; i++)
                Expanded(
                  child: InkWell(
                    key: Key(_tabs[i].key),
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => onTab(i),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                        width: 52,
                        height: 30,
                        decoration: BoxDecoration(
                          color: selected == i ? C.biscuit : Colors.transparent,
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Icon(_tabs[i].icon, size: 22, color: selected == i ? C.orange : C.pMute),
                      ),
                      const SizedBox(height: 3),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(_tabs[i].label,
                            style: bodyStyle(
                                size: 12,
                                weight: selected == i ? FontWeight.w800 : FontWeight.w600,
                                color: selected == i ? C.pInk : C.pMute)),
                      ),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      );
}
