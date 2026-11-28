// Parent plan (LLD 10): category synonyms and minutes on the phone first,
// then the backend `/plan` (Claude Haiku) as a fallback. A plan is never used
// without the parent's confirmation (the plan screen shows a confirm card).
import 'dart:async';
import 'dart:convert';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:http/http.dart' as http;

import '../app/content.dart';
import '../config.dart';

class ParsedPlan {
  final List<String> categoryIds;
  final int? minutes;
  final bool guessed; // came from the Claude fallback: "I think you meant…"
  const ParsedPlan(this.categoryIds, this.minutes, {this.guessed = false});
  bool get found => categoryIds.isNotEmpty;
}

const _minuteWords = {'min', 'mins', 'minute', 'minutes', 'minat', 'minit', 'nimishalu', 'nimishaalu', 'nimisham', 'निमिष', 'मिनट', 'నిమిషాలు', 'నిమిషం'};

ParsedPlan parsePlanLocally(String transcript, String lang, List<Category> cats) {
  final toks = tokenise(transcript);
  final keys = toks.map(tokenKey).toList();
  final found = <String>[];
  for (final c in cats) {
    final names = <String>{for (final n in c.namesFor(lang)) ...aliasKeys(n)};
    var hit = false;
    for (var i = 0; i < keys.length && !hit; i++) {
      if (names.contains(keys[i])) hit = true;
      if (i + 1 < keys.length && names.contains(keys[i] + keys[i + 1])) hit = true;
    }
    if (hit) found.add(c.id);
  }
  int? minutes;
  final rawToks = transcript.toLowerCase().split(RegExp(r'\s+'));
  for (var i = 0; i < rawToks.length; i++) {
    final m = RegExp(r'^(\d{1,2})(min|mins|minutes?)?$').firstMatch(rawToks[i]);
    if (m == null) continue;
    final n = int.parse(m.group(1)!);
    final unitHere = m.group(2) != null;
    final unitNext = i + 1 < rawToks.length && _minuteWords.any((w) => rawToks[i + 1].startsWith(w));
    if ((unitHere || unitNext) && n >= 1 && n <= 60) minutes = n;
  }
  return ParsedPlan(found, minutes);
}

/// Backend fallback (2 s, no retry). Returns an empty plan on any failure.
Future<ParsedPlan> parsePlanRemote(String transcript, String lang, List<Category> cats) async {
  if (!AppConfig.hasBackend) return const ParsedPlan([], null);
  try {
    final res = await http
        .post(
          Uri.parse('${AppConfig.backendUrl}/plan'),
          headers: {'Authorization': 'Bearer ${AppConfig.backendToken}', 'Content-Type': 'application/json'},
          body: jsonEncode({
            'lang': langTags[lang] ?? 'te-IN',
            'transcript': transcript,
            'categories': [
              for (final c in cats) {'id': c.id, 'names': c.namesFor(lang).take(20).toList()}
            ],
          }),
        )
        .timeout(const Duration(seconds: 2));
    if (res.statusCode != 200) return const ParsedPlan([], null);
    final j = jsonDecode(res.body) as Map;
    final ids = ((j['categoryIds'] as List?) ?? const []).cast<String>();
    return ParsedPlan(ids, j['minutes'] as int?, guessed: true);
  } catch (_) {
    return const ParsedPlan([], null);
  }
}

/// 5 words from the chosen categories, needs-practice words first.
List<Word> pickWords(Content content, List<String> categoryIds, List<String> needsPractice, {int n = 5}) {
  final pool = <Word>[for (final c in categoryIds) ...content.wordsIn(c)];
  final seen = <String>{};
  final uniq = [for (final w in pool) if (seen.add(w.id)) w];
  uniq.sort((a, b) {
    final pa = needsPractice.contains(a.id) ? 0 : 1;
    final pb = needsPractice.contains(b.id) ? 0 : 1;
    return pa.compareTo(pb);
  });
  return uniq.take(n).toList();
}
