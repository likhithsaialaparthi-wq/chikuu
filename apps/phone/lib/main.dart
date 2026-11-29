import 'dart:async';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'app/content.dart';
import 'app/controller.dart';
import 'app/theme.dart';
import 'child/child_mic_screen.dart';
import 'config.dart';
import 'library/library_db.dart';
import 'library/library_image.dart';
import 'library/library_store.dart';
import 'library/library_sync.dart';
import 'library/stand_ins.dart';
import 'parent/consent_screen.dart';
import 'parent/pairing_screen.dart';
import 'parent/parent_entry.dart';
import 'parent/plan_screen.dart';
import 'parent/summary_screen.dart';
import 'store/prefs.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final prefs = await Prefs.open();
  LibraryDb? db;
  try {
    db = LibraryDb.open();
  } catch (_) {} // no DB: bundled core only
  final store = LibraryStore(db, () => rootBundle.loadString('assets/library/core.json'),
      bundledCharacters: () => rootBundle.loadString('assets/library/characters.json'));
  final content = await Content.load(store);
  final sync = db == null || AppConfig.libraryUrl.isEmpty ? null : LibrarySync(db, http.Client(), AppConfig.libraryUrl);
  LibraryImages.instance = LibraryImages(db: db, baseUrl: AppConfig.libraryUrl);
  await StandIns.load();
  final welcomeBack = prefs.openedBefore;
  prefs.openedBefore = true;
  final controller = AppController(prefs, content, sync: sync);
  runApp(ChikuuPhone(controller: controller, welcomeBack: welcomeBack));
  // Never block start-up on the network: update after the first frame.
  WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(controller.syncLibrary()));
}

class ChikuuPhone extends StatelessWidget {
  final AppController controller;

  /// The app was opened before: the start animation says "Welcome back!".
  final bool welcomeBack;
  const ChikuuPhone({super.key, required this.controller, this.welcomeBack = false});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chikuu',
      debugShowCheckedModeBanner: false,
      theme: parentTheme(),
      // Follow the phone's text size only up to 1.15x: larger settings blew the designed
      // layouts up past the screen (seen on a Samsung with big text).
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: mq.textScaler.clamp(minScaleFactor: 1.0, maxScaleFactor: 1.15)),
          child: child!,
        );
      },
      // Start animation (no button): plays once, then shows the first screen by itself.
      home: SplashGate(
        image: const AssetImage('assets/splash.webp'),
        lang: controller.prefs.lang,
        welcomeBack: welcomeBack,
        child: SessionShell(app: controller),
      ),
    );
  }
}

/// One screen per session state: the machine decides, the shell shows.
class SessionShell extends StatelessWidget {
  final AppController app;
  const SessionShell({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) => StreamBuilder<SessionView>(
        stream: app.machine.views,
        initialData: app.machine.view,
        builder: (context, snap) {
          final v = snap.data ?? app.machine.view;
          final Widget page = switch (v.state) {
            SState.idle => v.report != null && _showSummary
                ? SummaryScreen(app: app, report: v.report!, onDone: () => _showSummary = false)
                : ParentEntry(app: app),
            SState.consent => ConsentScreen(app: app),
            SState.plan => PlanScreen(app: app),
            SState.connecting => PairingScreen(app: app, view: v),
            SState.summary || SState.goodnight => SummaryScreen(app: app, report: v.report, live: true),
            _ => ChildMicScreen(app: app, view: v),
          };
          if (v.state == SState.summary) _showSummary = true;
          return AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: page);
        },
      ),
    );
  }
}

/// Keeps the written summary on screen after goodnight until the parent leaves it.
bool _showSummary = false;
