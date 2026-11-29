// Parent: the lesson library from the server (or the phone's stored copy),
// filtered by the parent's choices. Tap a topic to see its lessons.
import 'package:flutter/material.dart';

import '../app/controller.dart';
import '../app/theme.dart';
import '../library/library_image.dart';
import '../library/library_sync.dart';
import '../library/models.dart';
import '../library/parent_filter.dart';
import 'library_filter_screen.dart';

String syncLabel(AppController app) {
  if (app.syncing) return 'Updating the library…';
  return switch (app.lastSync) {
    SyncResult.updated => 'Library updated just now',
    SyncResult.upToDate => 'Library is up to date',
    SyncResult.offline => 'Offline: using the copy on this phone',
    SyncResult.appTooOld => 'Please update the Chikuu app to get new lessons',
    SyncResult.failed => 'Could not update; using the copy on this phone',
    null => app.sync == null ? 'No library server set: built-in words only' : 'Not updated yet',
  };
}

class LibraryScreen extends StatelessWidget {
  final AppController app;
  const LibraryScreen({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final lang = app.prefs.lang;
        return Scaffold(
          backgroundColor: C.pBg,
          appBar: AppBar(
            backgroundColor: C.pBg,
            title: Text('Lesson library', style: headStyle(size: 20)),
            actions: [
              IconButton(
                key: const Key('library-filter'),
                tooltip: 'Filter',
                icon: const Icon(Icons.tune),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LibraryFilterScreen(app: app))),
              ),
            ],
          ),
          body: FutureBuilder<(List<TopicTags>, int, Map<String, String>)>(
            future: () async {
              final all = await app.allTopics();
              final areas = {for (final a in await app.content.store?.areas() ?? const <Area>[]) a.id: a.name};
              return (app.filter.apply(all, lang, DateTime.now().month), all.length, areas);
            }(),
            builder: (context, snap) {
              final topics = snap.data?.$1 ?? const <TopicTags>[];
              final total = snap.data?.$2 ?? 0;
              final areaNames = snap.data?.$3 ?? const <String, String>{};
              return ListView(padding: const EdgeInsets.all(16), children: [
                Row(children: [
                  Expanded(child: Text(syncLabel(app), style: bodyStyle(size: 13, color: C.pMute))),
                  TextButton.icon(
                    onPressed: app.syncing ? null : () => app.syncLibrary(),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Update now'),
                  ),
                ]),
                const SizedBox(height: 4),
                Text('${topics.length} of $total topics match your choices', style: labelStyle()),
                const SizedBox(height: 12),
                if (snap.connectionState == ConnectionState.done && total == 0)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('No topics on this phone yet. They download from the library server the first time the phone is online.',
                        textAlign: TextAlign.center, style: bodyStyle(color: C.pMute)),
                  ),
                for (final t in topics)
                  Card(
                    color: C.pCard,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: C.pLine)),
                    child: ListTile(
                      title: Text(t.titleFor('en'), style: headStyle(size: 16)),
                      subtitle: Text(
                          [
                            'Ages ${t.agesMin}-${t.agesMax}',
                            areaNames[t.area] ?? t.area,
                            if (t.lang != null) '${kLangNamesEn[t.lang] ?? t.lang} only',
                          ].join(' • '),
                          style: bodyStyle(size: 13, color: C.pMute)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TopicScreen(app: app, topic: t))),
                    ),
                  ),
              ]);
            },
          ),
        );
      },
    );
  }
}

/// One topic: its blocks and entries, with friend names filled in and
/// placeholder pictures where art is not ready yet.
class TopicScreen extends StatelessWidget {
  final AppController app;
  final TopicTags topic;
  const TopicScreen({super.key, required this.app, required this.topic});

  @override
  Widget build(BuildContext context) {
    // The child's text plays in the topic's own language when it has one (LANG topics).
    final lang = topic.playLang(app.prefs.lang);
    return Scaffold(
      backgroundColor: C.pBg,
      appBar: AppBar(backgroundColor: C.pBg, title: Text(topic.titleFor('en'), style: headStyle(size: 18)), actions: [
        ListenableBuilder(
          listenable: app,
          builder: (context, _) {
            final hidden = app.filter.offTopics.contains(topic.id);
            return TextButton(
              key: const Key('topic-hide'),
              onPressed: () => app.setFilter(app.filter.copyWith(
                  offTopics: hidden ? ({...app.filter.offTopics}..remove(topic.id)) : {...app.filter.offTopics, topic.id})),
              child: Text(hidden ? 'Show this topic' : 'Hide this topic'),
            );
          },
        ),
      ]),
      body: FutureBuilder<TopicPack?>(
        future: app.content.store?.topicPack(topic.id),
        builder: (context, snap) {
          final p = snap.data;
          if (p == null) {
            return Center(child: snap.connectionState == ConnectionState.done ? const Text('This topic is not on the phone.') : const CircularProgressIndicator());
          }
          final urls = app.imageUrls;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text(p.goal, style: bodyStyle(size: 13, color: C.pMute)),
            for (final b in p.blocks) ...[
              const SizedBox(height: 18),
              // Block titles are parent-side (English); a story's child-language title is shown under it.
              Text(app.renderText(b.titleFor('en'), 'en'), style: headStyle(size: 17)),
              if (b.storyTitle?[lang] != null && lang != 'en')
                Text(app.renderText(b.storyTitle![lang]!, lang), style: bodyStyle(size: 15, color: C.pMute)),
              for (final e in b.entries) _entry(e, p, urls, lang),
            ],
          ]);
        },
      ),
    );
  }

  Widget _entry(Entry e, TopicPack p, Map<String, String> urls, String lang) {
    final text = app.renderText(e.textFor(lang), lang);
    final answer = e.a[lang] ?? e.a['en'];
    final img = e.image == null ? null : (p.images[e.image!] ?? ImageRef(e.image!));
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (img != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: LibraryImage(
              path: LibraryImages.packImagePath(img, urls),
              fallbackPath: LibraryImages.packImageFallback(img, urls),
              // The entry text is shown once, below the picture.
              placeholder: ScenePlaceholder(shows: img.shows.isEmpty ? img.id : img.shows, height: 110),
            ),
          ),
        if (text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(text, style: bodyStyle(size: 15))),
        if (answer != null) Text(app.renderText(answer, lang), style: bodyStyle(size: 14, color: C.pAmber)),
      ]),
    );
  }
}
