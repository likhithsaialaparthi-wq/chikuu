// "Repeat after me" turn logic (LLD 9). Pure functions, no timers.
import '../content/word.dart';
import '../match/match.dart';

enum WordResult { learned, helped, notYet, skipped }

class WordProgress {
  final String wordId;
  int tries = 0; // attempts with speech, max 3
  int misses = 0;
  bool emptyRetryUsed = false;
  WordResult? result;
  WordProgress(this.wordId);

  bool get needsPractice =>
      misses >= 2 || result == WordResult.helped || result == WordResult.notYet;

  Map<String, Object?> toJson() =>
      {'id': wordId, 'result': result?.name, 'tries': tries, 'misses': misses};
}

enum TurnAction {
  /// Accept: cheer, card pops. Result learned. -> feedback
  accept,

  /// Age 3-5 medium: accept and the friend says the word back. -> feedback
  acceptSayBack,

  /// Age 6-8 medium: "Did you say …?" -> confirm
  confirm,

  /// Miss with tries < 3: the friend says the word again. -> wordPrompt (short)
  retry,

  /// Third try: "That was a good try". Result notYet. -> feedback
  goodTry,

  /// First empty: "I couldn't hear you" (not a try). -> wordPrompt
  emptyRetry,

  /// Second empty: two pictures. -> choice
  choice,
}

const int maxTries = 3;

/// Decides what happens after a band, and updates [p] (LLD 9).
TurnAction decideTurn(Band band, AgeBand age, WordProgress p) {
  switch (band) {
    case Band.empty:
      if (!p.emptyRetryUsed) {
        p.emptyRetryUsed = true;
        return TurnAction.emptyRetry;
      }
      return TurnAction.choice;
    case Band.high:
      p.tries++;
      p.result = WordResult.learned;
      return TurnAction.accept;
    case Band.medium:
      if (age == AgeBand.a3to5) {
        p.tries++;
        p.result = WordResult.learned;
        return TurnAction.acceptSayBack;
      }
      // the try is counted when the confirm is answered (a timeout is not a try)
      return TurnAction.confirm;
    case Band.close:
    case Band.none:
      p.tries++;
      return _miss(p);
  }
}

TurnAction _miss(WordProgress p) {
  p.misses++;
  if (p.tries >= maxTries) {
    p.result = WordResult.notYet;
    return TurnAction.goodTry;
  }
  return TurnAction.retry;
}

enum ConfirmAnswer { yes, no, timeout }

/// Resolves a confirm (LLD 8.3 confirm rows). Returns accept, retry, goodTry,
/// or emptyRetry-like "not a try" (returned as [TurnAction.retry] with no
/// counter change for a timeout).
TurnAction resolveConfirm(ConfirmAnswer a, WordProgress p) {
  switch (a) {
    case ConfirmAnswer.yes:
      p.tries++;
      p.result = WordResult.learned;
      return TurnAction.accept;
    case ConfirmAnswer.no:
      p.tries++;
      return _miss(p);
    case ConfirmAnswer.timeout:
      return TurnAction.retry;
  }
}

/// Yes words for the confirm step (LLD 9).
const Set<String> yesWords = {'avunu', 'haa', 'haan', 'yes', 'ha', 'ok', 'sare', 'okay', 'అవును', 'హా', 'सरे', 'हाँ', 'हां', 'हा'};

bool isYes(List<Alt> alts) {
  final yesKeys = {for (final w in yesWords) ...aliasKeys(w)};
  for (final a in alts) {
    for (final t in tokenise(a.text)) {
      if (yesKeys.contains(tokenKey(t))) return true;
    }
  }
  return false;
}

/// Levels (LLD 11): 3 accepted attempts in a row -> +1; 2 missed in a row -> -1 (min 1).
class LevelTracker {
  int level;
  int streakOk = 0, streakMiss = 0;
  LevelTracker([this.level = 1]);

  void accepted() {
    streakMiss = 0;
    if (++streakOk >= 3 && level < 5) {
      level++;
      streakOk = 0;
    } else if (streakOk >= 3) {
      streakOk = 0;
    }
  }

  void missed() {
    streakOk = 0;
    if (++streakMiss >= 2) {
      if (level > 1) level--;
      streakMiss = 0;
    }
  }
}
