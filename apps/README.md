# Chikuu apps (Flutter, Android)

- `packages/chikuu_core`: shared Dart code: protocol codec (LLD 2), pairing rules and clock offset (LLD 3, 4.1), word matching (LLD 7), speech interfaces and a fake provider (LLD 6), session state machine, timers and turn logic (LLD 8, 9, 11).
- `apps/phone`: the brain and the voice (Android phone).
- `apps/tv`: the silent stage (Android TV / Google TV).

## Tools on this laptop
- Flutter 3.44.1 stable at `C:\flutter` (not on PATH; call `C:\flutter\bin\flutter.bat`).
- Android SDK at `C:\dev\android` (platform 36, build-tools 36, platform-tools). JDK 21 (Microsoft build, already installed) is used for Gradle.
- **Build from the `Q:` drive.** The repo path is too long for the Flutter shader compiler, so it is mapped with `subst Q: <repo>` (the mapping is lost on reboot; run it again). A junction (`mklink /J`) does not help: Gradle resolves it back to the long path.

```
subst Q: "<full path to chikuu>"
cd /d Q:\packages\chikuu_core && C:\flutter\bin\flutter.bat test
cd /d Q:\apps\tv    && C:\flutter\bin\flutter.bat build apk --debug
cd /d Q:\apps\phone && C:\flutter\bin\flutter.bat build apk --debug --dart-define=BACKEND_URL=http://<laptop-ip>:8787 --dart-define=BACKEND_TOKEN=<CHIKUU_DEV_TOKEN from server\.env>
```
Without `BACKEND_URL` the phone runs in **practice mode**: the child's words are typed on the phone (fake speech provider).

APKs: `apps/phone/build/app/outputs/flutter-apk/app-debug.apk`, `apps/tv/build/app/outputs/flutter-apk/app-debug.apk`.

Install (USB debugging on the phone; on the TV turn on Developer options → Network/ADB debugging):
```
adb install -r apps\phone\build\app\outputs\flutter-apk\app-debug.apk
adb connect <tv-ip>:5555
adb -s <tv-ip>:5555 install -r apps\tv\build\app\outputs\flutter-apk\app-debug.apk
```

After the content session changes `content/words.json` or `categories.json`, run `apps\sync_content.cmd`, then rebuild. To re-cut the Surya images from `art/surya` (green screen), run `python apps/tv/tools/cutout.py`.

## Demo flow
1. TV: open Chikuu TV. It shows `IP:47800`.
2. Phone: start `chikuu/server` (`start.cmd`) on the laptop, same Wi-Fi.
3. Phone: Start TV session → consent → plan ("Today, fruits", typed or held-to-speak) → confirm → type the TV address → type the 4-digit code from the TV.
4. Surya greets, then 5 words: hold the big button and say the word. Summary on the phone and the TV, then goodnight.

## What works and what is stubbed
| Area | State |
|---|---|
| Protocol, pairing (code, 5 tries, 30 s cooldown, 10 min code, ≤5 tokens, unpair, reset) | built and tested (core + TV socket test) |
| Heartbeat, 3 missed beats → reconnect every 2 s → snapshot | built; not tested on devices |
| Clock burst + 10 s refresh, lowest-rtt offset | built; not measured |
| Matching (transliteration, phonetic key, bands, collision guard) | built; all LLD 7.5 vectors pass |
| State machine (every LLD 8.3 row), timers, turn logic, mic gate | built; scripted fake-provider tests |
| Sarvam adapter via `stt-proxy` (hold-to-talk, manual endpointing, 100 ms PCM frames, levels) | built; **not yet run against the live server** |
| Parent plan: local synonyms + minutes, `/plan` fallback, category buttons, confirm card | built; spoken plan uses Sarvam (Wispr not approved) |
| Friend's voice | **stub: phone TTS** (`flutter_tts`) with estimated durations; recorded packs, visemes, calibration and `cue.started` are not built |
| TV stage | 2D cut-out Surya: pose swap, breathing, bob, blink, hop on cheer, lean while listening, drawn mouth timed by the cue (rhythm, not visemes); card, two-choice (remote arrows/OK → `tap`), waiting, summary board, goodnight; watchdog (5 s → waiting, 2 min → goodnight) |
| Not built | NSD discovery (type IP:port instead), Wi-Fi locks, Drift DB (uses shared_preferences), device/wispr adapters, PCM ring replay, controls screen, calibration screen, word images (emoji placeholders), second friend |

## Swapping in a 3D Surya later
The TV stage draws friends through one interface, `FriendRenderer` in `apps/tv/lib/stage/stage.dart`:
```dart
abstract class FriendRenderer {
  Widget build(BuildContext context, StageModel model, String actor);
}
```
`StageModel` (`stage_model.dart`) has everything a renderer needs: `mouthTimeMs()` (LLD 4.3 timing, mouth leads by 40 ms), `cue.pose`, `react` (kind + time), `listening`, `level`, `paused`, `scene`. Write `Surya3D implements FriendRenderer` and change the one line `static const FriendRenderer friend = Surya2D();` in `apps/tv/lib/main.dart`. Scenes, cards and captions stay as they are.
