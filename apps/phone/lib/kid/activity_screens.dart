// The six kid activities. Questions (Daily Questions, Maths), story pages,
// picture words (Word Training, Language) and a finger drawing pad (Creativity).
// Content comes from the library through KidLibrary. Every prompt is read aloud
// (kid_voice.dart) and can be replayed with the speaker button.
import 'dart:math';

import 'package:flutter/material.dart';

import '../app/controller.dart';
import '../app/theme.dart';
import '../library/library_image.dart';
import 'friend_3d_view.dart';
import 'kid_home.dart';
import 'kid_library.dart';
import 'kid_voice.dart';

Widget activityScreen(AppController app, KidActivity a) => switch (a) {
  KidActivity.dailyQuestions => QuizScreen(app: app, activity: a, areas: kDailyQuestionAreas),
  KidActivity.maths => QuizScreen(app: app, activity: a, areas: const {'numbers'}),
  KidActivity.stories => StoryScreen(app: app),
  KidActivity.wordTraining => ItemsScreen(app: app, activity: a, areas: const {'language'}),
  KidActivity.language => ItemsScreen(app: app, activity: a, areas: const {'literacy'}, letters: true),
  KidActivity.creativity => DrawScreen(app: app),
};

double _cardHeight(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  return min(s.width * 0.7, s.height * 0.24);
}

Widget _loading(AsyncSnapshot<Object?> snap) => Center(
  child: snap.connectionState == ConnectionState.done
      ? Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Nothing here yet.',
            textAlign: TextAlign.center,
            style: headStyle(size: 20, color: C.pMute),
          ),
        )
      : const CircularProgressIndicator(),
);

Widget _navRow({VoidCallback? onBack, VoidCallback? onNext, String nextLabel = 'Next'}) => Row(
  children: [
    Expanded(
      child: OutlinedButton.icon(
        key: const Key('kid-back'),
        onPressed: onBack,
        icon: const Icon(Icons.arrow_back),
        label: const Text('Back'),
      ),
    ),
    const SizedBox(width: 12),
    Expanded(
      child: BigButton(key: const Key('kid-next'), label: nextLabel, icon: Icons.arrow_forward, onPressed: onNext),
    ),
  ],
);

// ---- questions --------------------------------------------------------------

class QuizScreen extends StatefulWidget {
  final AppController app;
  final KidActivity activity;
  final Set<String> areas;
  const QuizScreen({super.key, required this.app, required this.activity, required this.areas});
  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<QuizScreen> {
  late final Future<List<KidQuestion>> _questions = KidLibrary(widget.app).questions(widget.areas);
  final _moods = FriendMoods();
  int _i = 0, _tries = 0;
  final Set<String> _wrong = {};
  bool _right = false;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Bring "Well done! / Try again!" and Next into view (they sit under the options).
  void _showNote() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  });

  void _tap(KidQuestion q, KidOption o) {
    _tries++;
    if (o.id == q.answer) {
      _moods.play('cheer');
      setState(() => _right = true);
      _speak('Well done! ${_line(q.cheers) ?? ''}');
    } else {
      _moods.play('surprised');
      setState(() => _wrong.add(o.id));
      _speak('Try again! ${_line(q.retries) ?? ''}');
    }
    _showNote();
  }

  void _next() {
    setState(() {
      _i++;
      _wrong.clear();
      _right = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _speak(String text) => kidSay(widget.app, text, actor: kActivityFriend[widget.activity]!, moods: _moods);

  String? _line(List<String> lines) => lines.isEmpty ? null : lines[(_i + _tries) % lines.length];

  @override
  Widget build(BuildContext context) => FutureBuilder<List<KidQuestion>>(
    future: _questions,
    builder: (context, snap) {
      final all = snap.data ?? const [];
      final asking = all.isNotEmpty && _i < all.length ? all[_i] : null;
      return KidActivityFrame(
        app: widget.app,
        activity: widget.activity,
        moods: _moods,
        // the friend asks the question in the speech bubble
        say: asking?.text ?? (all.isNotEmpty ? 'All done!' : null),
        sayKey: const Key('quiz-question'),
        promptId: 'q$_i',
        child: Builder(
          builder: (context) {
            if (all.isEmpty) return _loading(snap);
            if (_i >= all.length) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('All done!', style: headStyle(size: 30)),
                      const SizedBox(height: 16),
                      BigButton(
                        key: const Key('kid-again'),
                        label: 'Again',
                        icon: Icons.replay,
                        onPressed: () => setState(() => _i = 0),
                      ),
                    ],
                  ),
                ),
              );
            }
            final q = all[_i];
            return ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              children: [
                // no picture for this question: no empty card, so the options and Next fit on screen
                if (q.picture != null) ...[
                  KidPictureCard(picture: q.picture, icon: widget.activity.icon, height: _cardHeight(context)),
                  const SizedBox(height: 12),
                ] else
                  const SizedBox(height: 8),
                for (var r = 0; r < q.options.length; r += 2)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var c = r; c < r + 2; c++) ...[
                            if (c > r) const SizedBox(width: 10),
                            Expanded(
                              child: c < q.options.length
                                  ? KidChoiceButton(
                                      key: Key('quiz-option-${q.options[c].id}'),
                                      option: q.options[c],
                                      state: _right && q.options[c].id == q.answer
                                          ? ChoiceState.right
                                          : _wrong.contains(q.options[c].id)
                                          ? ChoiceState.wrong
                                          : ChoiceState.open,
                                      onTap: _right ? null : () => _tap(q, q.options[c]),
                                      onLongPress: () => _speak(q.options[c].label),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                if (_right) ...[
                  KidNote(title: 'Well done!', text: _line(q.cheers), good: true),
                  const SizedBox(height: 10),
                  BigButton(key: const Key('kid-next'), label: 'Next', icon: Icons.arrow_forward, onPressed: _next),
                ] else if (_wrong.isNotEmpty)
                  KidNote(title: 'Try again!', text: _line(q.retries), good: false),
              ],
            );
          },
        ),
      );
    },
  );
}

enum ChoiceState { open, wrong, right }

/// One answer: its picture when there is one, and its word. A wrong answer greys out.
class KidChoiceButton extends StatelessWidget {
  final KidOption option;
  final ChoiceState state;
  final VoidCallback? onTap;

  /// Holding an answer says it aloud (for children who cannot read it yet).
  final VoidCallback? onLongPress;
  const KidChoiceButton({super.key, required this.option, required this.state, required this.onTap, this.onLongPress});

  bool get enabled => state == ChoiceState.open && onTap != null;

  @override
  Widget build(BuildContext context) {
    final p = option.picture;
    final (bg, line, ink) = switch (state) {
      ChoiceState.wrong => (C.pLine, C.pLine, C.pMute),
      ChoiceState.right => (C.greenSoft, C.green, C.green),
      ChoiceState.open => (C.pCard, C.pLine, C.pInk),
    };
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: enabled ? onTap : null,
        onLongPress: onLongPress,
        child: Container(
          // no picture: a bigger button and bigger word
          constraints: BoxConstraints(minHeight: p == null ? 104 : 72),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: line, width: 2),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (p != null)
                Opacity(
                  opacity: state == ChoiceState.wrong ? 0.4 : 1,
                  child: SizedBox(
                    height: 76,
                    child: LibraryImage(path: p.path, fallbackPath: p.fallback, placeholder: const SizedBox.shrink()),
                  ),
                ),
              Text(
                option.label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: headStyle(size: p == null ? 28 : 20, color: ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- stories ----------------------------------------------------------------

class StoryScreen extends StatefulWidget {
  final AppController app;
  const StoryScreen({super.key, required this.app});
  @override
  State<StoryScreen> createState() => _StoryScreenState();
}

class _StoryScreenState extends State<StoryScreen> {
  late final Future<List<KidStory>> _stories = KidLibrary(widget.app).stories();
  final _moods = FriendMoods();
  int _story = 0, _page = 0;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<KidStory>>(
    future: _stories,
    builder: (context, snap) {
      final all = snap.data ?? const [];
      final reading = all.isEmpty ? null : all[_story % all.length].pages[_page];
      return KidActivityFrame(
        app: widget.app,
        activity: KidActivity.stories,
        moods: _moods,
        // the friend tells the page in the speech bubble
        say: reading?.text,
        sayKey: const Key('story-text'),
        promptId: 's$_story-$_page',
        child: Builder(
          builder: (context) {
            if (all.isEmpty) return _loading(snap);
            final s = all[_story % all.length];
            final page = s.pages[_page];
            final last = _page == s.pages.length - 1;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              children: [
                Text(
                  s.title,
                  textAlign: TextAlign.center,
                  style: headStyle(size: 20, color: C.pMute),
                ),
                const SizedBox(height: 8),
                KidPictureCard(picture: page.picture, icon: KidActivity.stories.icon, height: _cardHeight(context)),
                const SizedBox(height: 12),
                const SizedBox(height: 2),
                _navRow(
                  onBack: _page == 0
                      ? null
                      : () {
                          _moods.play('calm'); // keeps the friend awake
                          setState(() => _page--);
                        },
                  onNext: last
                      ? () {
                          _moods.play('cheer');
                          kidSay(widget.app, 'The End!', actor: kActivityFriend[KidActivity.stories]!, moods: _moods);
                        }
                      : () {
                          _moods.play('calm');
                          setState(() => _page++);
                        },
                  nextLabel: last ? 'The End' : 'Next',
                ),
                if (last || all.length > 1)
                  TextButton.icon(
                    key: const Key('story-another'),
                    onPressed: () {
                      if (last) _moods.play('cheer');
                      setState(() {
                        _story++;
                        _page = 0;
                      });
                    },
                    icon: const Icon(Icons.shuffle),
                    label: const Text('Another story'),
                  ),
              ],
            );
          },
        ),
      );
    },
  );
}

// ---- picture words and letters ----------------------------------------------

class ItemsScreen extends StatefulWidget {
  final AppController app;
  final KidActivity activity;
  final Set<String> areas;

  /// Letters: the word is drawn very big and an alphabet stays in order.
  final bool letters;
  const ItemsScreen({super.key, required this.app, required this.activity, required this.areas, this.letters = false});
  @override
  State<ItemsScreen> createState() => _ItemsScreenState();
}

class _ItemsScreenState extends State<ItemsScreen> {
  late final Future<List<KidItem>> _items = KidLibrary(widget.app).items(widget.areas, mix: !widget.letters);
  final _moods = FriendMoods();
  int _i = 0;

  /// A single Latin letter is shown as capital and small ("A a").
  String _big(String w) =>
      w.length == 1 && RegExp('[a-zA-Z]').hasMatch(w) ? '${w.toUpperCase()} ${w.toLowerCase()}' : w;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<KidItem>>(
    future: _items,
    builder: (context, snap) {
      final all = snap.data ?? const [];
      final done = all.isNotEmpty && _i >= all.length;
      final showing = all.isEmpty || done ? null : all[_i];
      return KidActivityFrame(
        app: widget.app,
        activity: widget.activity,
        moods: _moods,
        // the friend says the sentence ("Papa is eating. Say it with me!"), else the word
        say: done ? 'All done! Well done!' : (showing == null ? null : (showing.text.isNotEmpty ? showing.text : showing.word)),
        promptId: 'i$_i',
        child: Builder(
          builder: (context) {
            if (all.isEmpty) return _loading(snap);
            if (done) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('All done!', key: const Key('items-done'), style: headStyle(size: 34)),
                    const SizedBox(height: 16),
                    BigButton(
                      key: const Key('kid-again'),
                      label: 'Again',
                      icon: Icons.replay,
                      onPressed: () {
                        _moods.play('hello');
                        setState(() => _i = 0);
                      },
                    ),
                  ],
                ),
              );
            }
            final it = all[_i];
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              children: [
                if (widget.letters)
                  Text(
                    _big(it.word),
                    key: const Key('item-word'),
                    textAlign: TextAlign.center,
                    style: headStyle(size: 72),
                  ),
                KidPictureCard(
                  picture: it.picture,
                  icon: widget.activity.icon,
                  height: widget.letters ? _cardHeight(context) * 0.7 : _cardHeight(context),
                ),
                const SizedBox(height: 12),
                if (!widget.letters)
                  Text(it.word, key: const Key('item-word'), textAlign: TextAlign.center, style: headStyle(size: 40)),
                const SizedBox(height: 14),
                _navRow(
                  onBack: _i == 0
                      ? null
                      : () {
                          _moods.play('calm'); // keeps the friend awake
                          setState(() => _i--);
                        },
                  onNext: () {
                    // after the last word: the friend cheers instead of starting over
                    _moods.play(_i == all.length - 1 ? 'cheer' : 'hello');
                    setState(() => _i++);
                  },
                ),
              ],
            );
          },
        ),
      );
    },
  );
}

// ---- drawing ----------------------------------------------------------------

class Stroke {
  final Color color;
  final double width;
  final List<Offset> points;
  Stroke(this.color, this.width, this.points);
}

/// Paints the child's strokes on white. The eraser is a wide white stroke.
class DrawPainter extends CustomPainter {
  final List<Stroke> strokes;
  final int version;
  DrawPainter(this.strokes, this.version);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    for (final s in strokes) {
      final paint = Paint()
        ..color = s.color
        ..strokeWidth = s.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      if (s.points.length == 1) {
        canvas.drawCircle(s.points.first, s.width / 2, paint..style = PaintingStyle.fill);
        continue;
      }
      final path = Path()..moveTo(s.points.first.dx, s.points.first.dy);
      for (final p in s.points.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(DrawPainter old) => old.version != version;
}

/// Crayon colours from the theme palette.
const List<Color> kCrayons = [C.orange, C.leaf, C.sky, C.grape, C.pink, Color(0xFF000000), Color(0xFF795548)];

class DrawScreen extends StatefulWidget {
  final AppController app;
  const DrawScreen({super.key, required this.app});
  @override
  State<DrawScreen> createState() => _DrawScreenState();
}

class _DrawScreenState extends State<DrawScreen> {
  // Picture words from the vocabulary topics, else any picture item.
  late final Future<List<KidItem>> _items = _load();
  Future<List<KidItem>> _load() async {
    final lib = KidLibrary(widget.app);
    final words = await lib.items({'language'});
    return words.isNotEmpty ? words : await lib.items({'world', 'festivals', 'thinking', 'numbers', 'literacy'});
  }

  final _moods = FriendMoods();
  final List<Stroke> _strokes = [];
  int _version = 0, _i = 0;
  Color _color = kCrayons.first;
  bool _eraser = false;

  void _start(Offset p) => setState(() {
    _moods.play('calm'); // drawing keeps the friend awake
    _strokes.add(Stroke(_eraser ? C.pCard : _color, _eraser ? 28 : 9, [p]));
    _version++;
  });

  void _move(Offset p) => setState(() {
    if (_strokes.isEmpty) return;
    _strokes.last.points.add(p);
    _version++;
  });

  void _clear() => setState(() {
    _strokes.clear();
    _version++;
  });

  Future<void> _confirmClear() async {
    kidSay(widget.app, 'Clear your drawing?', actor: kActivityFriend[KidActivity.creativity]!, moods: _moods);
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Clear your drawing?', style: headStyle(size: 24)),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          SizedBox(
            width: 120,
            height: 64,
            child: FilledButton(
              key: const Key('draw-clear-yes'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Clear', style: TextStyle(fontSize: 22)),
            ),
          ),
          SizedBox(
            width: 120,
            height: 64,
            child: OutlinedButton(
              key: const Key('draw-clear-keep'),
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep', style: TextStyle(fontSize: 22)),
            ),
          ),
        ],
      ),
    );
    if (yes == true && mounted) _clear();
  }

  Widget _crayon(Color c, int n) {
    final on = !_eraser && _color == c;
    return GestureDetector(
      key: Key('crayon-$n'),
      onTap: () => setState(() {
        _color = c;
        _eraser = false;
      }),
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          border: Border.all(color: on ? C.pInk : C.pCard, width: 3),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<KidItem>>(
    future: _items,
    builder: (context, snap) {
      final all = snap.data ?? const [];
      final drawing = all.isEmpty ? null : all[_i % all.length];
      return KidActivityFrame(
        app: widget.app,
        activity: KidActivity.creativity,
        moods: _moods,
        friendShare: 0.26,
        // the friend asks for the drawing in the speech bubble
        say: drawing == null ? null : 'Draw the ${drawing.word}!',
        sayKey: const Key('draw-prompt'),
        promptId: 'd$_i',
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(
            children: [
              FutureBuilder<List<KidItem>>(
                future: _items,
                builder: (context, snap) {
                  final all = snap.data ?? const [];
                  if (all.isEmpty) return const SizedBox.shrink();
                  final it = all[_i % all.length];
                  return Row(
                    children: [
                      SizedBox(
                        width: 110,
                        child: KidPictureCard(picture: it.picture, icon: KidActivity.creativity.icon, height: 90),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(it.word, style: headStyle(size: 22))),
                      IconButton(
                        key: const Key('draw-another'),
                        tooltip: 'Another picture',
                        icon: const Icon(Icons.refresh),
                        onPressed: () => setState(() => _i++),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Container(
                  decoration: cardBox(radius: 24),
                  clipBehavior: Clip.antiAlias,
                  child: GestureDetector(
                    onPanStart: (d) => _start(d.localPosition),
                    onPanUpdate: (d) => _move(d.localPosition),
                    child: CustomPaint(
                      key: const Key('draw-pad'),
                      painter: DrawPainter(_strokes, _version),
                      size: Size.infinite,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (var n = 0; n < kCrayons.length; n++) _crayon(kCrayons[n], n),
                  IconButton.outlined(
                    key: const Key('draw-eraser'),
                    tooltip: 'Eraser',
                    isSelected: _eraser,
                    onPressed: () => setState(() => _eraser = true),
                    icon: const Icon(Icons.cleaning_services_outlined),
                  ),
                  TextButton.icon(
                    key: const Key('draw-clear'),
                    onPressed: _confirmClear,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Clear'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
