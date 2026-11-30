// First screen when no session runs: Login (Parent / Kid), the parent PIN
// (create, enter, forgot) and then the parent space (parent_shell.dart).
// Kid needs consent once, then a grown-up hand-over every time: the parent
// PIN, or (no parent yet) a button held for two seconds.
// The PIN is a local lock on this phone only; profiles live in Prefs.
import 'dart:math';

import 'package:flutter/material.dart';

import '../app/controller.dart';
import '../app/theme.dart';
import '../kid/kid_gate.dart';
import '../kid/kid_home.dart';
import 'consent_screen.dart';
import 'parent_shell.dart';

/// Which parent is unlocked in this app run. Kept outside the widget so a
/// TV session (consent, plan, pairing, summary) does not ask for the PIN again.
class ParentSession {
  String? unlocked;
}

final ParentSession parentSession = ParentSession();

/// One picture per place on the parent side: `assets/parent/<slot>.png`.
/// Drop a new PNG with the slot's name in that folder to change a place's picture.
/// A slot with no file shows the group picture (assets/splash.webp).
abstract final class ParentArt {
  static const home = 'home', plan = 'plan', report = 'report', models = 'models';
  static const devices = 'devices', settings = 'settings', soon = 'soon';
}

/// A friends picture, rounded. With [slot] it shows that place's own picture
/// (whole figure, on the biscuit card colour); without, the group picture.
class FriendsPicture extends StatelessWidget {
  final double? height;
  final double radius;
  final String? slot;
  const FriendsPicture({super.key, this.height, this.radius = 24, this.slot});

  Widget _group() => Image.asset(
        'assets/splash.webp',
        height: height,
        width: double.infinity,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(height: height, color: C.biscuit),
      );

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: slot == null
            ? _group()
            : Image.asset(
                'assets/parent/$slot.png',
                height: height,
                width: double.infinity,
                fit: BoxFit.contain,
                frameBuilder: (_, child, frame, sync) => Container(color: C.biscuit, height: height, child: child),
                errorBuilder: (_, _, _) => _group(),
              ),
      );
}

enum _Stage { login, create, setPin, pin, forgot, home, kidPin, kidHold }

class ParentEntry extends StatefulWidget {
  final AppController app;
  final ParentSession? session;
  const ParentEntry({super.key, required this.app, this.session});
  @override
  State<ParentEntry> createState() => _ParentEntryState();
}

class _ParentEntryState extends State<ParentEntry> with SingleTickerProviderStateMixin {
  late final ParentSession _session = widget.session ?? parentSession;
  late final AnimationController _shake;
  final _nameField = TextEditingController();
  final _answerField = TextEditingController();
  final _rnd = Random();

  late _Stage _stage = _unlockedStillSaved ? _Stage.home : _Stage.login;
  int? _tab; // null = Home, else 0..4 (Plan, Report, Models, Devices, Settings)
  String? _name; // the parent being unlocked or created
  String _typed = '';
  String? _firstPin; // set while the new PIN is typed the second time
  String? _message;
  late int _a, _b; // grown-up check

  bool get _unlockedStillSaved =>
      _session.unlocked != null && widget.app.prefs.parentProfiles.any((p) => p.name == _session.unlocked);

  @override
  void initState() {
    super.initState();
    _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  }

  @override
  void dispose() {
    _shake.dispose();
    _nameField.dispose();
    _answerField.dispose();
    super.dispose();
  }

  void _go(_Stage s, {String? message}) => setState(() {
        _stage = s;
        _typed = '';
        _firstPin = null;
        _message = message;
      });

  void _lock() {
    _session.unlocked = null;
    _tab = null;
    _go(_Stage.login);
  }

  void _unlock(String name) {
    _session.unlocked = name;
    _name = name;
    _tab = null;
    _go(_Stage.home);
  }

  void _parentTapped() {
    final profiles = widget.app.prefs.parentProfiles;
    if (profiles.isEmpty) {
      _nameField.clear();
      _go(_Stage.create);
    } else {
      if (!profiles.any((p) => p.name == _name)) _name = profiles.last.name;
      _go(_Stage.pin);
    }
  }

  /// Kid: consent once (saved on this phone), then the grown-up hand-over.
  Future<void> _kidTapped() async {
    final app = widget.app;
    if (!app.prefs.hasConsent) {
      final ok = await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (c) => ConsentScreen(app: app, onAccepted: () => Navigator.pop(c, true))),
      );
      if (ok != true || !mounted) return;
    }
    final profiles = app.prefs.parentProfiles;
    if (profiles.isEmpty) {
      _go(_Stage.kidHold);
    } else {
      if (!profiles.any((p) => p.name == _name)) _name = profiles.last.name;
      _go(_Stage.kidPin);
    }
  }

  void _openKid() {
    _go(_Stage.login); // back from Kid mode lands on Login
    Navigator.push(context, MaterialPageRoute(builder: (_) => KidGreetingScreen(app: widget.app)));
  }

  void _addParent() {
    _nameField.clear();
    _go(_Stage.create);
  }

  void _newQuestion() {
    _a = 3 + _rnd.nextInt(7);
    _b = 3 + _rnd.nextInt(7);
  }

  void _back() {
    switch (_stage) {
      case _Stage.home when _tab != null:
        setState(() => _tab = null);
      case _Stage.home:
        _lock();
      default:
        _go(_Stage.login);
    }
  }

  void _digit(String d) {
    if (_typed.length >= 4) return;
    setState(() {
      _typed += d;
      _message = null;
    });
    if (_typed.length == 4) _pinDone(_typed);
  }

  void _delete() {
    if (_typed.isEmpty) return;
    setState(() => _typed = _typed.substring(0, _typed.length - 1));
  }

  Future<void> _pinDone(String pin) async {
    final prefs = widget.app.prefs;
    if (_stage == _Stage.pin || _stage == _Stage.kidPin) {
      if (_name != null && prefs.checkPin(_name!, pin)) {
        if (_stage == _Stage.kidPin) {
          _openKid();
        } else {
          _unlock(_name!);
        }
      } else {
        _shake.forward(from: 0);
        setState(() {
          _typed = '';
          _message = 'Try again';
        });
      }
      return;
    }
    // setPin: first entry, then the same PIN again
    if (_firstPin == null) {
      setState(() {
        _firstPin = pin;
        _typed = '';
      });
    } else if (_firstPin == pin) {
      await prefs.saveParentProfile(_name!, pin);
      _unlock(_name!);
    } else {
      _shake.forward(from: 0);
      setState(() {
        _firstPin = null;
        _typed = '';
        _message = 'The two PINs did not match. Choose a PIN again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final Widget page = switch (_stage) {
      _Stage.login => _login(),
      _Stage.create => _create(),
      _Stage.setPin => _pinPage(
          title: _firstPin == null ? 'Choose a 4-digit PIN' : 'Enter the PIN again',
          sub: 'The PIN keeps the parent space for grown-ups. It stays on this phone.'),
      _Stage.pin => _pinPage(title: 'Welcome', chooser: true, forgot: true),
      _Stage.kidPin => _pinPage(title: 'Grown-up: hand over the phone', sub: 'Enter your PIN to start Kid mode.', chooser: true),
      _Stage.kidHold => _kidHold(),
      _Stage.forgot => _forgot(),
      _Stage.home => ParentShell(
          app: widget.app,
          parentName: _session.unlocked ?? '',
          tab: _tab,
          onTab: (t) => setState(() => _tab = t),
          onLock: _lock,
          onAddParent: _addParent,
        ),
    };
    return PopScope(
      canPop: _stage == _Stage.login,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: page,
    );
  }

  Widget _frame({required List<Widget> children, bool backButton = true}) => Scaffold(
        backgroundColor: C.pBg,
        appBar: backButton
            ? AppBar(leading: IconButton(tooltip: 'Back', icon: const Icon(Icons.arrow_back), onPressed: _back))
            : null,
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: children),
        ),
      );

  Widget _login() {
    final friends = widget.app.content.registry.friends.map((f) => f.name('en')).join(' & ');
    return _frame(backButton: false, children: [
      const SizedBox(height: 12),
      const FriendsPicture(height: 300, radius: 28),
      const SizedBox(height: 20),
      Text('Welcome to Chikuu', textAlign: TextAlign.center, style: headStyle(size: 28)),
      const SizedBox(height: 4),
      Text(friends.isEmpty ? 'Who is using the phone?' : 'Who is playing with $friends today?',
          textAlign: TextAlign.center, style: bodyStyle(size: 15, color: C.pMute)),
      const SizedBox(height: 24),
      BigButton(key: const Key('login-parent'), label: 'Parent', icon: Icons.lock_outline, onPressed: _parentTapped),
      const SizedBox(height: 14),
      BigButton(
        key: const Key('login-kid'),
        label: 'Kid',
        icon: Icons.child_care,
        onPressed: _kidTapped,
      ),
    ]);
  }

  Widget _kidHold() => _frame(children: [
        const SizedBox(height: 12),
        Text('Grown-up: hold this button for 2 seconds', textAlign: TextAlign.center, style: headStyle(size: 26)),
        const SizedBox(height: 6),
        Text('Then hand the phone to your child.', textAlign: TextAlign.center, style: bodyStyle(size: 15, color: C.pMute)),
        const SizedBox(height: 32),
        GrownUpHoldButton(key: const Key('kid-hold'), onDone: _openKid),
      ]);

  Widget _create() => _frame(children: [
        Text('Set up the parent space', style: headStyle(size: 26)),
        const SizedBox(height: 6),
        Text('Your name, then a 4-digit PIN. Both stay on this phone.', style: bodyStyle(size: 15, color: C.pMute)),
        const SizedBox(height: 20),
        Text('YOUR NAME', style: labelStyle()),
        const SizedBox(height: 8),
        TextField(
          key: const Key('parent-name'),
          controller: _nameField,
          textCapitalization: TextCapitalization.words,
          style: bodyStyle(size: 17, weight: FontWeight.w700),
          decoration: InputDecoration(hintText: 'For example: Amma', hintStyle: bodyStyle(size: 15, color: C.pMute)),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 20),
        BigButton(
          label: 'Next',
          icon: Icons.arrow_forward,
          onPressed: _nameField.text.trim().isEmpty
              ? null
              : () {
                  _name = _nameField.text.trim();
                  _go(_Stage.setPin);
                },
        ),
      ]);

  Widget _pinPage({required String title, String? sub, bool chooser = false, bool forgot = false}) {
    final profiles = widget.app.prefs.parentProfiles;
    return _frame(children: [
      Text(title, textAlign: TextAlign.center, style: headStyle(size: 26)),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: cardBox(radius: 22),
        child: Column(children: [
          Text(_name ?? '', textAlign: TextAlign.center, style: headStyle(size: 22)),
          if (sub != null) ...[
            const SizedBox(height: 4),
            Text(sub, textAlign: TextAlign.center, style: bodyStyle(size: 14, color: C.pMute)),
          ],
          if (chooser && profiles.length > 1) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
              for (final p in profiles)
                ChoiceChip(
                  label: Text(p.name),
                  selected: p.name == _name,
                  onSelected: (_) => setState(() {
                    _name = p.name;
                    _typed = '';
                    _message = null;
                  }),
                ),
            ]),
          ],
        ]),
      ),
      const SizedBox(height: 20),
      AnimatedBuilder(
        animation: _shake,
        builder: (context, child) => Transform.translate(
          offset: Offset(sin(_shake.value * pi * 6) * 12 * (1 - _shake.value), 0),
          child: child,
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < 4; i++)
            Container(
              key: Key('pin-dot-$i-${i < _typed.length ? 'on' : 'off'}'),
              width: 22,
              height: 22,
              margin: const EdgeInsets.symmetric(horizontal: 9),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < _typed.length ? C.orange : Colors.white,
                border: Border.all(color: i < _typed.length ? C.orange : C.pLine, width: 2),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 10),
      SizedBox(
        height: 22,
        child: Text(_message ?? '',
            textAlign: TextAlign.center, style: bodyStyle(size: 14, weight: FontWeight.w700, color: C.danger)),
      ),
      const SizedBox(height: 10),
      _PinPad(onDigit: _digit, onDelete: _delete),
      if (forgot) ...[
        const SizedBox(height: 12),
        TextButton(
          onPressed: () {
            _answerField.clear();
            _newQuestion();
            _go(_Stage.forgot);
          },
          child: const Text('Forgot pin?'),
        ),
      ],
    ]);
  }

  Widget _forgot() => _frame(children: [
        Text('Grown-up check', style: headStyle(size: 26)),
        const SizedBox(height: 6),
        Text('Answer this to choose a new PIN for ${_name ?? 'this parent'}.',
            style: bodyStyle(size: 15, color: C.pMute)),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: cardBox(radius: 22),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('What is $_a + $_b?', style: headStyle(size: 24)),
            const SizedBox(height: 12),
            TextField(
              key: const Key('grownup-answer'),
              controller: _answerField,
              keyboardType: TextInputType.number,
              style: bodyStyle(size: 18, weight: FontWeight.w700),
              decoration: InputDecoration(hintText: 'Type the answer', hintStyle: bodyStyle(size: 15, color: C.pMute)),
            ),
            if (_message != null) ...[
              const SizedBox(height: 8),
              Text(_message!, style: bodyStyle(size: 14, weight: FontWeight.w700, color: C.danger)),
            ],
          ]),
        ),
        const SizedBox(height: 20),
        BigButton(
          label: 'Check',
          onPressed: () {
            if (int.tryParse(_answerField.text.trim()) == _a + _b) {
              _go(_Stage.setPin);
            } else {
              _answerField.clear();
              setState(() {
                _newQuestion();
                _message = 'Not quite. Try again.';
              });
            }
          },
        ),
      ]);
}

/// 3x3 number keys, then 0 and delete under them.
class _PinPad extends StatelessWidget {
  final void Function(String digit) onDigit;
  final VoidCallback onDelete;
  const _PinPad({required this.onDigit, required this.onDelete});

  Widget _key(Widget child, VoidCallback? onTap, {Key? key}) => Expanded(
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: key,
              borderRadius: BorderRadius.circular(20),
              onTap: onTap,
              child: Container(
                height: 62,
                alignment: Alignment.center,
                decoration: onTap == null ? null : cardBox(radius: 20, shadow: false),
                child: child,
              ),
            ),
          ),
        ),
      );

  Widget _num(String d) => _key(Text(d, style: headStyle(size: 26)), () => onDigit(d), key: Key('pin-key-$d'));

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Row(children: [for (final d in row) _num(d)]),
        Row(children: [
          _key(const SizedBox.shrink(), null),
          _num('0'),
          _key(const Icon(Icons.backspace_outlined, color: C.pInk), onDelete, key: const Key('pin-delete')),
        ]),
      ]);
}
