// Words, categories and the friend's lines.

import 'package:chikuu_core/chikuu_core.dart';

import '../library/friend_settings.dart';
import '../library/library_store.dart';
import '../library/models.dart';

class Category {
  final String id;
  final Map<String, List<String>> names; // per language
  final Map<String, String> label;
  const Category(this.id, this.names, this.label);

  factory Category.fromJson(Map<String, Object?> j) => Category(
        j['id'] as String,
        {
          for (final e in ((j['names'] as Map?) ?? const {}).entries)
            e.key as String: (e.value as List).cast<String>()
        },
        {
          for (final e in ((j['label'] as Map?) ?? const {}).entries) e.key as String: e.value as String
        },
      );

  String labelFor(String lang) => label[lang] ?? label['en'] ?? id;
  List<String> namesFor(String lang) => {...?names[lang], ...?names['en']}.toList();
}

class Content {
  final List<Word> words;
  final List<Category> categories;

  /// The friends with the parent's renames and voices merged in. Names and
  /// voices come only from here ({id} tokens in text).
  final FriendRegistry registry;

  /// The core pack's friends, before the parent's overrides.
  final FriendRegistry libraryRegistry;

  /// The parent's friend settings (phone only), merged into [registry].
  final FriendOverrides overrides;

  /// The voices a parent can pick for a friend.
  final VoiceCatalog voices;

  /// Friend lines from the library core pack, per language.
  final Map<String, List<LineDef>> lines;

  /// Where topics and topic packs come from (null in tests).
  final LibraryStore? store;

  /// Image url templates from the manifest (`graphic`, `real`).
  final Map<String, String> imageUrls;

  /// [registry] is the core pack's; [overrides] are merged over it.
  Content(this.words, this.categories,
      {FriendRegistry registry = const FriendRegistry([]),
      this.overrides = FriendOverrides.none,
      this.voices = VoiceCatalog.empty,
      this.lines = const {},
      this.store,
      this.imageUrls = const {}})
      : libraryRegistry = registry,
        registry = overrides.applyTo(registry);

  /// The same content with other parent overrides.
  Content withOverrides(FriendOverrides o) => Content(words, categories,
      registry: libraryRegistry, overrides: o, voices: voices, lines: lines, store: store, imageUrls: imageUrls);

  /// The core pack from the phone's library (DB), else the bundled copy.
  static Future<Content> load(LibraryStore store) async {
    final core = await store.core();
    return Content(
      core.words,
      core.categories.map(Category.fromJson).toList(),
      registry: core.characters,
      voices: core.voices,
      lines: core.lines,
      store: store,
      imageUrls: await store.imageUrls(),
    );
  }

  Word? word(String id) {
    for (final w in words) {
      if (w.id == id) return w;
    }
    return null;
  }

  List<Word> wordsIn(String categoryId) => words.where((w) => w.categories.contains(categoryId)).toList();

  /// Fills {friend} tokens. Call last, right before text is shown or spoken.
  String render(String text, String lang) => registry.render(text, lang);

  String get leadId => registry.lead?.id ?? 'friend';

  /// The line template for [kind] in [lang] and the friend who says it.
  /// Library line when one maps to [kind], else the built-in table. The text
  /// keeps {w}/{learned}/{practice} and {friend} tokens.
  ({String text, String? actor}) line(LineKind kind, String lang) {
    final lib = _libraryLine(kind, lang);
    if (lib != null) {
      return (text: lib.text.replaceAll('{word}', '{w}'), actor: registry.byId(lib.role) != null ? lib.role : null);
    }
    final table = lineTexts[lang] ?? lineTexts['en']!;
    return (text: (table[kind] ?? '').replaceAll('{lead}', '{$leadId}'), actor: null);
  }

  LineDef? _libraryLine(LineKind kind, String lang) {
    final list = lines[lang];
    if (list == null || list.isEmpty) return null;
    LineDef? byId(String suffix) {
      for (final l in list) {
        if (l.id == '$lang.$suffix') return l;
      }
      return null;
    }

    LineDef? byTagLead(String tag) {
      for (final l in list) {
        if (l.tags.contains(tag) && l.role == leadId) return l;
      }
      return null;
    }

    return switch (kind) {
      // The friend's own line first (`te.greet.surya`), then any line of theirs with the tag.
      LineKind.greeting => byId('greet.$leadId') ?? byTagLead('greeting'),
      LineKind.goodnight => byId('night.$leadId') ?? byTagLead('goodnight'),
      LineKind.prompt => byId('rar.prompt'),
      LineKind.emptyRetry => byId('nohear'),
      LineKind.takeYourTime => byId('wait'),
      LineKind.tryAnother => byId('skip.offer'),
      LineKind.sayBack => byId('rar.echo'),
      LineKind.confirmAsk => byId('rar.confirm'),
      LineKind.choiceAsk => byId('rar.choice'),
      LineKind.goodTry => byId('goodtry'),
      _ => null,
    };
  }
}

/// Built-in friend lines: the fallback when the library has no line for a
/// kind (and for English, which the library has no lines for yet).
/// {lead} = the registry's first friend. Lines until recorded packs (LLD 15.3) exist. Played with the
/// phone's TTS. Telugu and Hindi texts need a native speaker's check.
/// Never says "wrong".
const Map<String, Map<LineKind, String>> lineTexts = {
  'te': {
    LineKind.greeting: 'నమస్తే నేస్తమా! నేను {lead}. ఆడుకుందామా?',
    LineKind.prompt: '{w}… {w}… ఇప్పుడు నువ్వు చెప్పు!',
    LineKind.promptShort: '{w}',
    LineKind.emptyRetry: 'నాకు వినిపించలేదు, మళ్ళీ చెప్పు!',
    LineKind.takeYourTime: 'నెమ్మదిగా చెప్పు, నేను ఇక్కడే ఉన్నాను.',
    LineKind.tryAnother: 'ఇంకోటి చూద్దామా?',
    LineKind.cheer: '{w}! భలే! చాలా బాగా చెప్పావు!',
    LineKind.sayBack: '{w}! అవును!',
    LineKind.confirmAsk: 'నువ్వు {w} అన్నావా?',
    LineKind.miss: '{w}. మళ్ళీ ప్రయత్నించు, నేను ఇక్కడే ఉన్నాను.',
    LineKind.goodTry: 'మంచి ప్రయత్నం! ఇంకోటి చేద్దాం.',
    LineKind.skip: 'పర్వాలేదు! ఇంకోటి చూద్దాం.',
    LineKind.choiceAsk: '{w} ఏది? బొమ్మను తాకు!',
    LineKind.choiceShow: 'ఇదిగో, ఇది {w}!',
    LineKind.sayOnceMore: 'ఇంకోసారి చెప్పు!',
    LineKind.timeToRest: 'ఇక విశ్రాంతి సమయం!',
    LineKind.summary: 'ఈ రోజు నువ్వు నేర్చుకున్నావు… {learned}… కలిసి సాధన చేద్దాం… {practice}!',
    LineKind.goodnight: 'శుభరాత్రి నేస్తమా!',
  },
  'hi': {
    LineKind.greeting: 'नमस्ते दोस्त! मैं {lead} हूँ। खेलें?',
    LineKind.prompt: '{w}… {w}… अब तुम बोलो!',
    LineKind.promptShort: '{w}',
    LineKind.emptyRetry: 'मुझे सुनाई नहीं दिया, फिर से बोलो!',
    LineKind.takeYourTime: 'आराम से बोलो, मैं यहीं हूँ।',
    LineKind.tryAnother: 'दूसरा वाला करें?',
    LineKind.cheer: '{w}! वाह! बहुत बढ़िया!',
    LineKind.sayBack: '{w}! हाँ!',
    LineKind.confirmAsk: 'क्या तुमने {w} कहा?',
    LineKind.miss: '{w}. फिर से कोशिश करो, मैं यहीं हूँ।',
    LineKind.goodTry: 'अच्छी कोशिश! चलो दूसरा करें।',
    LineKind.skip: 'कोई बात नहीं! चलो दूसरा देखें।',
    LineKind.choiceAsk: '{w} कौन सा है? तस्वीर छुओ!',
    LineKind.choiceShow: 'ये रहा {w}!',
    LineKind.sayOnceMore: 'एक बार और बोलो!',
    LineKind.timeToRest: 'अब आराम का समय!',
    LineKind.summary: 'आज तुमने सीखा… {learned}… साथ में अभ्यास करेंगे… {practice}!',
    LineKind.goodnight: 'शुभ रात्रि दोस्त!',
  },
  'en': {
    LineKind.greeting: 'Hello my friend! I am {lead}. Shall we play?',
    LineKind.prompt: '{w}… {w}… now you say it!',
    LineKind.promptShort: '{w}',
    LineKind.emptyRetry: "I couldn't hear you, say it again!",
    LineKind.takeYourTime: "Take your time, I'm here.",
    LineKind.tryAnother: 'Shall we try another one?',
    LineKind.cheer: '{w}! Yay! You said it!',
    LineKind.sayBack: '{w}! Yes!',
    LineKind.confirmAsk: 'Did you say {w}?',
    LineKind.miss: "{w}. Try again, I'm here.",
    LineKind.goodTry: "That was a good try, let's do another.",
    LineKind.skip: "That's okay! Let's see another one.",
    LineKind.choiceAsk: 'Which one is {w}? Touch the picture!',
    LineKind.choiceShow: 'Here it is, {w}!',
    LineKind.sayOnceMore: 'Say it once more!',
    LineKind.timeToRest: 'Time to rest!',
    LineKind.summary: "Today you learned… {learned}… Let's practise… {practice} together!",
    LineKind.goodnight: 'Good night, my friend!',
  },
};

/// Display names of the session languages.
const Map<String, String> langNames = {'te': 'తెలుగు', 'hi': 'हिन्दी', 'en': 'English'};
const Map<String, String> langTags = {'te': 'te-IN', 'hi': 'hi-IN', 'en': 'en-IN'};
