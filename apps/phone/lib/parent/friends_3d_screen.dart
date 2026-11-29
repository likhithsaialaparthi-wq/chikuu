// The 3D friends inside the app: the same three.js viewer as docs/<id>-3d.html,
// bundled offline (tools3d/make_app_3d.py) and shown in a WebView (Friend3dView).
// Names come from the friend registry; a friend with no 3D page is not listed.
import 'package:flutter/material.dart';

import '../app/controller.dart';
import '../app/theme.dart';
import '../kid/friend_3d_view.dart';

export '../kid/friend_3d_view.dart' show kFriend3dPages, kPrototype3dNames;

class Friends3dScreen extends StatefulWidget {
  final AppController app;
  const Friends3dScreen({super.key, required this.app});
  @override
  State<Friends3dScreen> createState() => _Friends3dScreenState();
}

class _Friends3dScreenState extends State<Friends3dScreen> {
  late final List<({String id, String name})> _friends = [
    for (final f in widget.app.content.registry.friends)
      if (kFriend3dPages.containsKey(f.id)) (id: f.id, name: f.name('en')),
    for (final p in kPrototype3dNames.entries)
      if (kFriend3dPages.containsKey(p.key) && widget.app.content.registry.byId(p.key) == null) (id: p.key, name: p.value),
  ];
  late String? _shown = _friends.isEmpty ? null : _friends.first.id;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.pBg,
      appBar: AppBar(backgroundColor: C.pBg, title: Text('3D friends', style: headStyle(size: 20))),
      body: Column(children: [
        if (_friends.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Wrap(spacing: 8, children: [
              for (final f in _friends)
                ChoiceChip(
                  key: Key('friend3d-${f.id}'),
                  label: Text(f.name),
                  selected: f.id == _shown,
                  onSelected: (_) => setState(() => _shown = f.id),
                ),
            ]),
          ),
        Expanded(
          child: _shown == null
              ? Center(child: Text('No 3D friends yet.', style: bodyStyle(color: C.pMute)))
              // Repeat-after-me on this review screen may use the microphone.
              : Friend3dView(friendId: _shown!, allowMic: true),
        ),
      ]),
    );
  }
}
