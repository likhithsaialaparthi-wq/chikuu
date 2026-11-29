# Chikuu TV as a web app (Samsung, LG and other smart TVs)

TVs that cannot install the Android TV app open Chikuu TV in their web
browser. The web TV cannot accept connections, so it connects out to the
server's relay (`wss://chikuu.nohumans.in/relay`, relay protocol v1 in
`packages/chikuu_core/lib/protocol/relay.dart`). The relay gives the TV a
4-digit code; the TV shows it, and the phone joins with
**Start TV Session → Use a TV code**. The same code pairs the phone (no
second code). Later the phone reconnects by the TV's id without a code.

## Build

From `apps/tv`:

```
flutter build web --release --base-href /tv/
```

The output is `apps/tv/build/web/`; serve it at `https://chikuu.nohumans.in/tv/`.
Another relay: add `--dart-define=RELAY_URL=wss://<host>/relay`
(default `wss://chikuu.nohumans.in/relay`).

The Android TV build (`flutter build apk`) is unchanged: it still runs the
WebSocket server and Wi-Fi discovery, not the relay.

## On the TV

Open **https://chikuu.nohumans.in/tv/** in the Samsung TV's **Internet** app
(LG: the **Web Browser** app). Use the remote's arrow keys and OK/Enter.
