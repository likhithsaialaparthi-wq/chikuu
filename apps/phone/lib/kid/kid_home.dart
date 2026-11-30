// The kid side: greeting ("Hello, <child>!", the lead friend, Start), the menu
// of six activities, and the frame every activity screen shares (wavy title
// band, the activity's 3D friend on top with a speech bubble, then the content).
// The child can hold the friend's talk button and hear it said back in a funny
// voice, on the phone only; with the parent's "Live talk (test)" switch on, the
// friend answers instead (lib/talk). No way from here to the parent screens.
import 'dart:async';

import 'package:chikuu_core/chikuu_core.dart' show LineKind;
import 'package:flutter/material.dart';

import '../app/controller.dart';
import '../app/theme.dart';
import '../library/library_image.dart';
import '../talk/live_talk.dart';
import 'activity_screens.dart';
import 'friend_3d_view.dart';
import 'kid_library.dart';
import 'kid_time.dart';
import 'kid_voice.dart';

enum KidActivity {
  dailyQuestions('Daily Questions', Icons.lightbulb_outline, C.sun),
  stories('Stories', Icons.auto_stories_outlined, C.grape),
  wordTraining('Word Training', Icons.image_search, C.leaf),
  language('Language', Icons.abc, C.sky),
  maths('Maths', Icons.calculate_outlined, C.orange),
  creativity('Creativity', Icons.brush_outlined, C.pink);

  final String title;
  final IconData icon;
  final Color color;
  const KidActivity(this.title, this.icon, this.color);
}

/// Which 3D friend joins each activity (ids from the friend registry / kFriend3dPages).
const Map<KidActivity, String> kActivityFriend = {
  KidActivity.dailyQuestions: 'surya',
  KidActivity.maths: 'surya',
  KidActivity.stories: 'vennela',
  KidActivity.language: 'vennela',
  KidActivity.wordTraining: 'akka',
  KidActivity.creativity: 'akka',
};

/// Library areas behind the question activities.
const Set<String> kDailyQuestionAreas = {'world', 'festivals', 'thinking', 'feelings', 'body'};

class KidGreetingScreen extends StatefulWidget {
  final AppController app;
  const KidGreetingScreen({super.key, required this.app});

  @override
  State<KidGreetingScreen> createState() => _KidGreetingScreenState();
}

class _KidGreetingScreenState extends State<KidGreetingScreen> {
  // The lead friend waves and says their own hello once (played when the page has loaded).
  // When today's time is already used up, the friend sleeps instead.
  final _moods = FriendMoods();
  bool _shown = false, _asleep = false;
  KidTimer? _timer;
  Timer? _goodnight;
  ModalRoute<dynamic>? _route;

  AppController get app => widget.app;

  @override
  void initState() {
    super.initState();
    unawaited(_begin());
  }

  Future<void> _begin() async {
    if (await kidLimitReached()) {
      if (mounted) _sleep(leave: true);
      return;
    }
    if (!mounted) return;
    _moods
      ..play('hello')
      ..say();
    _timer = KidTimer(onLimit: () {
      if (mounted) _sleep(leave: false);
    })..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  /// The time is up: back to the greeting, the friend falls asleep and says goodnight, then on to Login.
  void _sleep({required bool leave}) {
    if (_asleep) return;
    _timer?.dispose();
    _timer = null;
    final route = _route;
    if (route != null && !leave) Navigator.of(context).popUntil((r) => r == route);
    final line = app.content.line(LineKind.goodnight, app.prefs.lang);
    final text = app.content.render(line.text, app.prefs.lang);
    final actor = line.actor ?? app.content.registry.lead?.id ?? '';
    setState(() => _asleep = true);
    _moods.play('sleepy');
    kidSay(app, text, actor: actor);
    // after the line (the same estimate kidSay uses for the mouth), back to Login
    final ms = (500 + text.trim().runes.length * 70).clamp(600, 9000) + 800;
    _goodnight = Timer(Duration(milliseconds: ms), () {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  @override
  void dispose() {
    _timer?.dispose();
    _goodnight?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = app.prefs.nickname.trim();
    final lead = app.content.registry.lead?.id;
    // Only one friend WebView at a time: the greeting drops its own while another screen covers it.
    final covered = !(ModalRoute.isCurrentOf(context) ?? true);
    if (!covered && lead != null) _shown = true;
    // Once greeted, a friend rebuilt on return replays a calm mood, not the stored hello (no second wave).
    if (covered && _shown && _moods.last == 'hello') _moods.last = 'neutral';
    return Scaffold(
      backgroundColor: C.pBg,
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.maybePop(context),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                name.isEmpty ? 'Hello!' : 'Hello, $name!',
                key: const Key('kid-hello'),
                textAlign: TextAlign.center,
                style: headStyle(size: 34),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: lead == null || covered
                  ? const SizedBox.shrink()
                  : Friend3dView(friendId: lead, moods: _moods, talk: true, liveTalk: liveTalkFor(app)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
              child: BigButton(
                key: const Key('kid-start'),
                label: 'Start',
                icon: Icons.play_arrow_rounded,
                onPressed: _asleep
                    ? null
                    : () => Navigator.push(context, MaterialPageRoute(builder: (_) => KidMenuScreen(app: app))),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class KidMenuScreen extends StatelessWidget {
  final AppController app;
  const KidMenuScreen({super.key, required this.app});

  Widget _tile(BuildContext context, KidActivity a) => Material(
    color: Colors.transparent,
    child: InkWell(
      key: Key('kid-activity-${a.name}'),
      borderRadius: BorderRadius.circular(26),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => activityScreen(app, a))),
      // press and hold reads the title aloud
      onLongPress: () => kidSay(app, a.title, actor: kActivityFriend[a]!),
      child: Container(
        // No fixed height: a two-line label makes the tile taller instead of clipping.
        padding: const EdgeInsets.fromLTRB(10, 18, 10, 16),
        decoration: cardBox(radius: 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(color: a.color, shape: BoxShape.circle),
              child: Icon(a.icon, size: 46, color: Colors.white),
            ),
            const SizedBox(height: 10),
            Text(a.title, textAlign: TextAlign.center, maxLines: 2, style: headStyle(size: 19)),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final all = KidActivity.values;
    return Scaffold(
      backgroundColor: C.pBg,
      appBar: AppBar(
        backgroundColor: C.pBg,
        title: Text('What shall we do?', style: headStyle(size: 22)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          for (var i = 0; i < all.length; i += 2)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _tile(context, all[i])),
                    const SizedBox(width: 14),
                    Expanded(child: i + 1 < all.length ? _tile(context, all[i + 1]) : const SizedBox.shrink()),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Soft wave along the bottom of the title band.
class _WaveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size s) => Path()
    ..lineTo(0, s.height - 18)
    ..quadraticBezierTo(s.width * 0.25, s.height, s.width * 0.5, s.height - 14)
    ..quadraticBezierTo(s.width * 0.75, s.height - 28, s.width, s.height - 10)
    ..lineTo(s.width, 0)
    ..close();
  @override
  bool shouldReclip(covariant CustomClipper<Path> old) => false;
}

/// The layout every activity shares: wavy title band, [child], the activity's friend.
/// The friend reads [say] aloud once when it appears (a new [promptId] is a new prompt),
/// and the big speaker button beside the bubble says it again.
class KidActivityFrame extends StatefulWidget {
  final AppController app;
  final KidActivity activity;
  final FriendMoods moods;
  final Widget child;

  /// Share of the screen height for the 3D friend (big: the friend is the star of the screen).
  final double friendShare;

  /// What the friend says, in a speech bubble beside them (the question, the story page, ...).
  final String? say;
  final Key? sayKey;

  /// Which prompt [say] is (the question or page index); defaults to the text itself.
  final Object? promptId;
  const KidActivityFrame({
    super.key,
    required this.app,
    required this.activity,
    required this.moods,
    required this.child,
    this.friendShare = 0.36,
    this.say,
    this.sayKey,
    this.promptId,
  });

  @override
  State<KidActivityFrame> createState() => _KidActivityFrameState();
}

class _KidActivityFrameState extends State<KidActivityFrame> {
  Object? _spoken;
  final DateTime _visitStart = KidClock.now();

  String get _friend => kActivityFriend[widget.activity]!;

  @override
  void initState() {
    super.initState();
    _autoSay();
  }

  @override
  void didUpdateWidget(KidActivityFrame old) {
    super.didUpdateWidget(old);
    _autoSay();
  }

  @override
  void dispose() {
    unawaited(kidLogVisit(widget.activity.name, _visitStart, KidClock.now()));
    unawaited(KidSpeaker.of(widget.app).stop());
    super.dispose();
  }

  /// A prompt is read aloud once, when it first shows.
  void _autoSay() {
    final text = widget.say?.trim() ?? '';
    if (text.isEmpty) return;
    final id = widget.promptId ?? text;
    if (id == _spoken) return;
    _spoken = id;
    _replay();
  }

  void _replay() {
    final text = widget.say;
    if (text != null) kidSay(widget.app, text, actor: _friend, moods: widget.moods);
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app, activity = widget.activity, say = widget.say;
    final friend = _friend;
    final name = friendDisplayName(app, friend, app.prefs.lang);
    return Scaffold(
      backgroundColor: C.pBg,
      body: Column(
        children: [
          ClipPath(
            clipper: _WaveClipper(),
            child: Container(
              color: activity.color,
              padding: EdgeInsets.fromLTRB(4, MediaQuery.paddingOf(context).top + 4, 16, 30),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                    onPressed: () => Navigator.maybePop(context),
                  ),
                  Expanded(
                    child: Text(activity.title, maxLines: 2, style: headStyle(size: 26, color: Colors.white)),
                  ),
                ],
              ),
            ),
          ),
          // the friend on top, big; the question or activity below it
          SizedBox(
            height: MediaQuery.sizeOf(context).height * widget.friendShare,
            child: LayoutBuilder(
              builder: (context, box) {
                final talking = say != null && say.trim().isNotEmpty;
                // talking: the friend steps left and the bubble takes the right side
                final friendW = talking ? box.maxWidth * 0.46 : box.maxWidth;
                return Stack(
                  children: [
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: friendW,
                      child: Friend3dView(friendId: friend, moods: widget.moods, talk: true, liveTalk: liveTalkFor(app)),
                    ),
                    if (talking)
                      Positioned(
                        left: friendW - 6,
                        right: 10,
                        top: 10,
                        bottom: 10,
                        child: Row(
                          children: [
                            Expanded(child: SpeechBubble(say, key: widget.sayKey)),
                            const SizedBox(width: 6),
                            KidSpeakerButton(onPressed: _replay),
                          ],
                        ),
                      ),
                    if (name.isNotEmpty)
                      Positioned(
                        left: 12,
                        bottom: 8,
                        child: StatusPill(name, fg: C.pInk, bg: C.biscuit),
                      ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Expanded(child: widget.child),
        ],
      ),
    );
  }
}

/// A white speech bubble with a small tail on its left, pointing at the friend.
/// Long text (a story page) gets smaller type and scrolls inside the bubble.
class SpeechBubble extends StatelessWidget {
  final String text;
  const SpeechBubble(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final n = text.length;
    final size = n <= 40 ? 22.0 : (n <= 90 ? 19.0 : 16.0);
    return CustomPaint(
      painter: _BubblePainter(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(26, 14, 16, 14),
        child: SingleChildScrollView(
          child: Text(text, style: headStyle(size: size)),
        ),
      ),
    );
  }
}

class _BubblePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const tail = 12.0, r = 22.0;
    final body = RRect.fromLTRBR(tail, 0, size.width, size.height, const Radius.circular(r));
    final mid = size.height * 0.55;
    final path = Path()
      ..addRRect(body)
      ..moveTo(tail + 1, mid - 10)
      ..lineTo(0, mid + 6)
      ..lineTo(tail + 1, mid + 6)
      ..close();
    canvas.drawPath(path, Paint()..color = C.pCard);
    canvas.drawRRect(
      body,
      Paint()
        ..color = C.pLine
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_BubblePainter old) => false;
}

/// A big rounded white card holding a library picture (or a soft placeholder).
class KidPictureCard extends StatelessWidget {
  final KidPicture? picture;
  final IconData icon;
  final double height;
  const KidPictureCard({super.key, required this.picture, required this.icon, required this.height});

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      height: height,
      width: double.infinity,
      color: C.biscuit,
      child: Icon(icon, size: 72, color: C.pMute),
    );
    final p = picture;
    return Container(
      height: height,
      width: double.infinity,
      decoration: cardBox(radius: 28),
      clipBehavior: Clip.antiAlias,
      child: p == null ? placeholder : LibraryImage(path: p.path, fallbackPath: p.fallback, placeholder: placeholder),
    );
  }
}

/// A short message under the picture: well done (green) or try again (amber).
class KidNote extends StatelessWidget {
  final String title;
  final String? text;
  final bool good;
  const KidNote({super.key, required this.title, this.text, required this.good});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: good ? C.greenSoft : C.pAmberSoft, borderRadius: BorderRadius.circular(20)),
    child: Column(
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: headStyle(size: 22, color: good ? C.green : C.pAmber),
        ),
        if (text != null && text!.isNotEmpty) Text(text!, textAlign: TextAlign.center, style: bodyStyle(size: 16)),
      ],
    ),
  );
}

/// The big round "say it again" button.
class KidSpeakerButton extends StatelessWidget {
  final VoidCallback onPressed;
  const KidSpeakerButton({super.key = const Key('kid-replay'), required this.onPressed});

  @override
  Widget build(BuildContext context) => IconButton.filled(
    tooltip: 'Say it again',
    iconSize: 34,
    padding: const EdgeInsets.all(12),
    style: IconButton.styleFrom(backgroundColor: C.orange, foregroundColor: Colors.white),
    onPressed: onPressed,
    icon: const Icon(Icons.volume_up_rounded),
  );
}
