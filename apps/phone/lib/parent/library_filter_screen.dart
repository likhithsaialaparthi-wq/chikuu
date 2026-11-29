// Parent: which library topics to offer (age, tradition, place, areas).
// Saved on this phone only; never sent anywhere.
import 'package:flutter/material.dart';

import '../app/controller.dart';
import '../app/theme.dart';
import '../library/models.dart';
import '../library/parent_filter.dart';
import 'library_screen.dart';

class LibraryFilterScreen extends StatefulWidget {
  final AppController app;
  const LibraryFilterScreen({super.key, required this.app});
  @override
  State<LibraryFilterScreen> createState() => _LibraryFilterScreenState();
}

class _LibraryFilterScreenState extends State<LibraryFilterScreen> {
  late final Future<List<TopicTags>> _topics = widget.app.allTopics();
  late final Future<List<String>> _langs = widget.app.content.store?.languages() ?? Future.value(const <String>[]);
  late final Future<List<Area>> _areas = widget.app.content.store?.areas() ?? Future.value(const <Area>[]);
  late final Future<DateTime?> _fetched = widget.app.content.store?.fetchedAt() ?? Future.value(null);

  ParentFilter get f => widget.app.filter;
  void _set(ParentFilter n) {
    widget.app.setFilter(n);
    setState(() {});
  }

  Set<String> _toggle(Set<String> s, String v) => s.contains(v) ? ({...s}..remove(v)) : {...s, v};

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.pBg,
      appBar: AppBar(backgroundColor: C.pBg, title: Text('Choose topics', style: headStyle(size: 20))),
      body: FutureBuilder<List<TopicTags>>(
        future: _topics,
        builder: (context, snap) {
          final topics = snap.data ?? const <TopicTags>[];
          final traditions = tagValues(topics, (t) => t.tradition);
          final regions = tagValues(topics, (t) => t.region);
          final present = {for (final t in topics) t.area}..remove('');
          final lang = widget.app.prefs.lang;
          final shown = f.apply(topics, lang, DateTime.now().month).length;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text('$shown of ${topics.length} topics shown', key: const Key('filter-count'), style: labelStyle()),
            const SizedBox(height: 16),
            _head('Child\'s age: ${f.ageMin}-${f.ageMax}'),
            RangeSlider(
              values: RangeValues(f.ageMin.toDouble(), f.ageMax.toDouble()),
              min: 1,
              max: 8,
              divisions: 7,
              labels: RangeLabels('${f.ageMin}', '${f.ageMax}'),
              onChanged: (v) => _set(f.copyWith(ageMin: v.start.round(), ageMax: v.end.round())),
            ),
            _head('Festivals and traditions'),
            Text('Topics for everyone always show. Pick the traditions your family wants too.', style: bodyStyle(size: 13, color: C.pMute)),
            Wrap(spacing: 8, children: [
              for (final t in traditions)
                FilterChip(
                  key: Key('tradition-$t'),
                  label: Text(_nice(t)),
                  selected: f.traditions.contains(t),
                  onSelected: (_) => _set(f.copyWith(traditions: _toggle(f.traditions, t))),
                ),
            ]),
            const SizedBox(height: 12),
            _head('Place'),
            Wrap(spacing: 8, children: [
              for (final r in regions)
                FilterChip(
                  key: Key('region-$r'),
                  label: Text(_nice(r)),
                  selected: f.regions.contains(r),
                  onSelected: (_) => _set(f.copyWith(regions: _toggle(f.regions, r))),
                ),
            ]),
            const SizedBox(height: 12),
            _head('Areas'),
            FutureBuilder<List<Area>>(
              future: _areas,
              builder: (context, as) {
                // Manifest order and names; any area the manifest does not list goes last by id.
                final listed = [
                  for (final a in as.data ?? const <Area>[])
                    if (present.contains(a.id)) a
                ];
                final rest = [
                  for (final id in present.toList()..sort())
                    if (!listed.any((a) => a.id == id)) Area(id, _nice(id))
                ];
                return Column(children: [
                  for (final a in [...listed, ...rest])
                    SwitchListTile(
                      key: Key('area-${a.id}'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(a.name, style: bodyStyle()),
                      value: !f.offAreas.contains(a.id),
                      onChanged: (_) => _set(f.copyWith(offAreas: _toggle(f.offAreas, a.id))),
                    ),
                ]);
              },
            ),
            const SizedBox(height: 12),
            _head('Play language'),
            Text('The language your child plays in (same as on the home screen).', style: bodyStyle(size: 13, color: C.pMute)),
            FutureBuilder<List<String>>(
              future: _langs,
              builder: (context, ls) => Wrap(spacing: 8, children: [
                for (final l in (ls.data == null || ls.data!.isEmpty) ? [lang] : ls.data!)
                  ChoiceChip(
                    key: Key('lang-$l'),
                    label: Text(kLangNamesEn[l] ?? l.toUpperCase()),
                    selected: l == lang,
                    onSelected: (_) => setState(() {
                      widget.app.prefs.lang = l;
                      widget.app.refresh();
                    }),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            _head('Also offer songs, riddles, alphabets and stories in'),
            Text('These topics are written in one language and always play in it.', style: bodyStyle(size: 13, color: C.pMute)),
            FutureBuilder<List<String>>(
              future: _langs,
              builder: (context, ls) => Wrap(spacing: 8, children: [
                for (final l in (ls.data ?? const <String>[]).where((l) => l != lang))
                  FilterChip(
                    key: Key('also-$l'),
                    label: Text(kLangNamesEn[l] ?? l.toUpperCase()),
                    selected: f.langs.contains(l),
                    onSelected: (_) => _set(f.copyWith(langs: _toggle(f.langs, l))),
                  ),
              ]),
            ),
            if (f.offTopics.isNotEmpty) ...[
              const SizedBox(height: 12),
              _head('Hidden topics'),
              for (final id in f.offTopics)
                SwitchListTile(
                  key: Key('topic-$id'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(topics.where((t) => t.id == id).map((t) => t.titleFor('en')).firstOrNull ?? id, style: bodyStyle()),
                  value: false,
                  onChanged: (_) => _set(f.copyWith(offTopics: _toggle(f.offTopics, id))),
                ),
            ],
            FutureBuilder<DateTime?>(
              future: _fetched,
              builder: (context, d) => d.data == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text('Last updated: ${_when(d.data!)}', style: bodyStyle(size: 13, color: C.pMute)),
                    ),
            ),
            const SizedBox(height: 16),
            ListenableBuilder(
              listenable: widget.app,
              builder: (context, _) => Row(children: [
                Expanded(child: Text(syncLabel(widget.app), style: bodyStyle(size: 13, color: C.pMute))),
                TextButton(onPressed: widget.app.syncing ? null : () => widget.app.syncLibrary(), child: const Text('Update library now')),
              ]),
            ),
          ]);
        },
      ),
    );
  }

  Widget _head(String t) => Padding(padding: const EdgeInsets.only(top: 8, bottom: 4), child: Text(t, style: headStyle(size: 16)));

  static String _when(DateTime t) {
    final l = t.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${l.day}/${l.month}/${l.year} ${two(l.hour)}:${two(l.minute)}';
  }

  static String _nice(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
