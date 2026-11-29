// The 3D friends inside the app: the same three.js viewer as docs/<id>-3d.html,
// bundled offline (tools3d/make_app_3d.py) and shown in a WebView.
// Names come from the friend registry; a friend with no 3D page is not listed.
import 'package:flutter/material.dart';
import 'package:record/record.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app/controller.dart';
import '../app/theme.dart';

/// Friend id -> bundled 3D page.
const Map<String, String> kFriend3dPages = {
  'surya': 'assets/friends3d/surya.html',
  'vennela': 'assets/friends3d/vennela.html',
  'akka': 'assets/friends3d/akka.html',
};

/// 3D prototypes of characters that are not in the friend registry (shown for review only).
const Map<String, String> kPrototype3dNames = {'akka': 'Elder sister'};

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
  WebViewController? _web;

  bool _micOk = false;

  @override
  void initState() {
    super.initState();
    // Repeat-after-me needs the microphone: ask Android once (the sound stays on the phone).
    AudioRecorder().hasPermission().then((ok) => _micOk = ok).catchError((_) => false);
    if (_shown != null) _load(_shown!);
  }

  void _load(String id) {
    final c = _web ??= WebViewController(
      // The page may only use the microphone, and only when Android allowed it.
      onPermissionRequest: (r) {
        final onlyMic = r.types.every((t) => t == WebViewPermissionResourceType.microphone);
        if (onlyMic && _micOk) {
          r.grant();
        } else {
          r.deny();
        }
      },
    )
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(C.pBg);
    c.loadFlutterAsset(kFriend3dPages[id]!);
    setState(() => _shown = id);
  }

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
                  onSelected: (_) => _load(f.id),
                ),
            ]),
          ),
        Expanded(
          child: _web == null
              ? Center(child: Text('No 3D friends yet.', style: bodyStyle(color: C.pMute)))
              : WebViewWidget(controller: _web!),
        ),
      ]),
    );
  }
}
