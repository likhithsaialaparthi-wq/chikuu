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
          final areas = ({for (final t in topics) t.area}..remove('')).toList()..sort();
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
            for (final a in areas)
              SwitchListTile(
                key: Key('area-$a'),
                contentPadding: EdgeInsets.zero,
                title: Text(_nice(a), style: bodyStyle()),
                value: !f.offAreas.contains(a),
                onChanged: (_) => _set(f.copyWith(offAreas: _toggle(f.offAreas, a))),
              ),
            const SizedBox(height: 12),
            Text('Language: topics show in ${lang.toUpperCase()} (the language chosen on the home screen) when the whole topic is in it.',
                style: bodyStyle(size: 13, color: C.pMute)),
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

  static String _nice(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
