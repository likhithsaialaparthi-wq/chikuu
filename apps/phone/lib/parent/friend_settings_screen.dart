// Model Settings > Friends: the parent renames each friend and picks its voice
// (LIBRARY-API.md section 11). Saved on this phone only; every screen and a
// linked TV show the new name at once. Names come from the registry only.
import 'package:chikuu_core/chikuu_core.dart' show Friend, FriendVoice;
import 'package:flutter/material.dart';

import '../app/controller.dart';
import '../app/theme.dart';
import '../library/friend_settings.dart';

const Map<String, String> _langLabel = {'en': 'English', 'te': 'Telugu', 'hi': 'Hindi', 'kn': 'Kannada'};
const List<String> _langOrder = ['en', 'te', 'hi', 'kn'];

List<String> _ordered(Iterable<String> langs) {
  final l = langs.toSet().toList();
  int rank(String x) => _langOrder.contains(x) ? _langOrder.indexOf(x) : _langOrder.length;
  l.sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a.compareTo(b));
  return l;
}

/// The friends; tap one to rename it or change its voice.
class FriendSettingsListScreen extends StatelessWidget {
  final AppController app;
  const FriendSettingsListScreen({super.key, required this.app});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.pBg,
        appBar: AppBar(title: Text('Friends', style: headStyle(size: 20))),
        body: ListenableBuilder(
          listenable: app,
          builder: (context, _) {
            final friends = app.content.registry.friends;
            return ListView(padding: const EdgeInsets.all(16), children: [
              Text('NAME AND VOICE', style: labelStyle()),
              const SizedBox(height: 8),
              for (final f in friends)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: ListTile(
                      key: Key('friend-${f.id}'),
                      leading: const Icon(Icons.face_outlined, color: C.orange),
                      title: Text(f.name('en'), style: headStyle(size: 17)),
                      subtitle: app.content.overrides[f.id] == null
                          ? null
                          : Text('Changed on this phone', style: bodyStyle(size: 13, color: C.pMute)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                          context, MaterialPageRoute(builder: (_) => FriendEditScreen(app: app, friendId: f.id))),
                    ),
                  ),
                ),
            ]);
          },
        ),
      );
}

/// One friend: names per language, a voice per language, pitch, pace and
/// loudness. Save stores the override; Reset removes it.
class FriendEditScreen extends StatefulWidget {
  final AppController app;
  final String friendId;
  const FriendEditScreen({super.key, required this.app, required this.friendId});
  @override
  State<FriendEditScreen> createState() => _FriendEditScreenState();
}

class _FriendEditScreenState extends State<FriendEditScreen> {
  late Friend _library; // the core pack's friend (before the parent's changes)
  final Map<String, TextEditingController> _names = {};
  late Map<String, String> _speakers;
  late double _pitch, _pace, _loudness;

  AppController get app => widget.app;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _library = app.content.libraryRegistry.byId(widget.friendId)!;
    final o = app.content.overrides[widget.friendId] ?? const FriendOverride();
    final merged = o.applyTo(_library);
    for (final lang in _ordered({..._library.names.keys, 'en'})) {
      // English shows the current name; other languages only what the parent typed.
      final text = lang == 'en' ? merged.name('en') : (o.names[lang] ?? '');
      (_names[lang] ??= TextEditingController()).text = text;
    }
    _speakers = {...merged.voice.speakers};
    _pitch = merged.voice.pitch;
    _pace = merged.voice.pace;
    _loudness = merged.voice.loudness;
  }

  @override
  void dispose() {
    for (final c in _names.values) {
      c.dispose();
    }
    super.dispose();
  }

  String get _english => _names['en']!.text.trim();

  /// The name the friend has in [lang] with what is typed now.
  String _nameIn(String lang) {
    final t = _names[lang]?.text.trim() ?? '';
    return t.isNotEmpty ? t : _shown(lang);
  }

  /// What an empty [lang] field means (the merge rule in friend_settings.dart): the new
  /// English name after a rename, else the library's own name in that language.
  String _shown(String lang) {
    final renamed = _english.isNotEmpty && _english != _library.name('en');
    return renamed ? _english : _library.name(lang);
  }

  FriendVoice get _voice => FriendVoice(speakers: _speakers, pitch: _pitch, pace: _pace, loudness: _loudness);

  String? _problem(String lang) => friendNameProblem(_names[lang]!.text, required: lang == 'en');

  bool get _valid => _names.keys.every((l) => _problem(l) == null);

  /// Only what differs from the library is stored.
  FriendOverride _override() {
    final typed = {
      for (final e in _names.entries)
        if (e.key != 'en' && e.value.text.trim().isNotEmpty) e.key: e.value.text.trim()
    };
    final renamed = _english != _library.name('en');
    final lib = _library.voice;
    return FriendOverride(
      names: {if (renamed) 'en': _english, ...typed},
      speakers: {
        for (final e in _speakers.entries)
          if (lib.speakers[e.key] != e.value) e.key: e.value
      },
      pitch: _pitch == lib.pitch ? null : _pitch,
      pace: _pace == lib.pace ? null : _pace,
      loudness: _loudness == lib.loudness ? null : _loudness,
    );
  }

  Future<void> _save() async {
    await app.setFriendOverride(widget.friendId, _override());
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved. ${_nameIn('en')} is ready.')));
  }

  Future<void> _reset() async {
    await app.setFriendOverride(widget.friendId, null);
    setState(_load);
  }

  @override
  Widget build(BuildContext context) {
    final gender = switch (_library.gender) { 'm' => 'boy', 'f' => 'girl', _ => null };
    final voices = app.content.voices;
    return Scaffold(
      backgroundColor: C.pBg,
      appBar: AppBar(title: Text(_library.name('en'), style: headStyle(size: 20))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('NAME', style: labelStyle()),
        const SizedBox(height: 8),
        for (final lang in _names.keys)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextField(
              key: Key('friend-name-$lang'),
              controller: _names[lang],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: lang == 'en' ? 'Name in English' : 'Name in ${_langLabel[lang] ?? lang} (optional)',
                hintText: lang == 'en' ? null : 'Empty: says ${_shown(lang)}',
                errorText: _problem(lang),
                filled: true,
                fillColor: C.pCard,
              ),
            ),
          ),
        if (gender != null)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: cardBox(radius: 18, shadow: false, color: C.pAmberSoft),
            child: Text(
              '${_library.name('en')} is a $gender in the stories; the new name will be talked about as a $gender.',
              style: bodyStyle(size: 14, color: C.pAmber),
            ),
          ),
        const SizedBox(height: 20),
        Text('VOICE', style: labelStyle()),
        const SizedBox(height: 4),
        Text('Pick a voice and listen: the voice list does not say boy or girl.',
            style: bodyStyle(size: 13, color: C.pMute)),
        const SizedBox(height: 8),
        _slider('Pitch', _pitch, FriendVoice.pitchMin, FriendVoice.pitchMax, 20,
            (v) => _pitch = FriendVoice.clampPitch(v)),
        _slider('Pace', _pace, FriendVoice.paceMin, FriendVoice.paceMax, 30, (v) => _pace = FriendVoice.clampPace(v)),
        _slider('Loudness', _loudness, FriendVoice.loudnessMin, FriendVoice.loudnessMax, 24,
            (v) => _loudness = FriendVoice.clampLoudness(v)),
        for (final lang in _ordered(voices.speakers.keys)) _languageVoices(lang, voices),
        const SizedBox(height: 16),
        BigButton(key: const Key('friend-save'), label: 'Save', icon: Icons.check, onPressed: _valid ? _save : null),
        const SizedBox(height: 8),
        TextButton(
          key: const Key('friend-reset'),
          onPressed: _reset,
          child: Text('Reset to ${_library.name('en')}', style: bodyStyle(size: 15, color: C.danger)),
        ),
      ]),
    );
  }

  Widget _slider(String label, double value, double min, double max, int steps, void Function(double) set) =>
      Row(children: [
        SizedBox(width: 88, child: Text(label, style: bodyStyle(size: 15, weight: FontWeight.w700))),
        Expanded(
          child: Slider(
            key: Key('friend-${label.toLowerCase()}'),
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: steps,
            label: value.toStringAsFixed(2),
            onChanged: (v) => setState(() => set(double.parse(v.toStringAsFixed(2)))),
          ),
        ),
        SizedBox(width: 44, child: Text(value.toStringAsFixed(2), style: bodyStyle(size: 13, color: C.pMute))),
      ]);

  Widget _languageVoices(String lang, VoiceCatalog voices) {
    final list = voices.speakers[lang] ?? const <VoiceSpeaker>[];
    final current = _speakers[lang];
    Widget pick(VoiceSpeaker s) => ListTile(
          key: Key('voice-$lang-${s.id}'),
          dense: true,
          title: Text(s.label, style: bodyStyle(size: 15)),
          trailing: Icon(s.id == current ? Icons.radio_button_checked : Icons.radio_button_off, color: C.orange),
          onTap: () => setState(() => _speakers[lang] = s.id),
        );
    final more = [for (final s in list) if (!s.suggested) s];
    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ListTile(
            title: Text('${_langLabel[lang] ?? lang} voice', style: headStyle(size: 17)),
            subtitle: Text(current == null ? 'The usual voice' : voices.labelOf(current),
                style: bodyStyle(size: 13, color: C.pMute)),
            trailing: OutlinedButton.icon(
              key: Key('friend-sample-$lang'),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Play sample'),
              onPressed: () => app.playFriendSample(_nameIn(lang), lang, _voice),
            ),
          ),
          for (final s in list)
            if (s.suggested) pick(s),
          if (more.isNotEmpty)
            ExpansionTile(
              key: Key('more-voices-$lang'),
              title: Text('More voices (${more.length})', style: bodyStyle(size: 15, weight: FontWeight.w700)),
              children: [for (final s in more) pick(s)],
            ),
        ]),
      ),
    );
  }
}
