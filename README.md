# Chikuu

A voice-first friend for children aged 3 to 8, in **Telugu, Hindi and Kannada** (parent screens in English).
Two soft friends, **Chiku** (a golden bunny with a red scarf) and **Vennela** (a lavender moon rabbit with a mint
bow), talk with the child, ask questions, tell stories and play. The **phone** is the brain, the **TV** is the
stage, and a small **server** holds the keys and the content library.

## Run it

You need Docker (Docker Desktop on Windows or Mac). No keys and no `.env` file are needed.

```sh
git clone https://github.com/likhithsaialaparthi-wq/chikuu.git
cd chikuu
docker compose up --build
```

Then open **http://localhost:3000**. The first build takes a few minutes.

What you see on port 3000:

- **The web demo page**: meet Chiku and Vennela in 3D, and browse all 111 topics of the content library
  (lessons, questions, stories, real photos) in Telugu, Hindi, Kannada or English.
- **Server status**: without keys it says "key not set" for voice (Sarvam) and AI (Claude). Everything else works.
- `http://localhost:3000/library/manifest.json`: the content library the phone app downloads.
- `http://localhost:3000/health`: a small JSON status.

Turning on voice and AI (optional): copy `.env.example` to `.env` next to `docker-compose.yml`, fill in
`SARVAM_API_KEY`, `ANTHROPIC_API_KEY` and `CHIKUU_DEV_TOKEN`, then run `docker compose up --build` again.

Stop it with `Ctrl+C`, or `docker compose down`.

### Without Docker

Needs Node 22+ and Python 3.11+.

```sh
python studio/library_build.py          # builds library/ from content/
cd server && npm ci && npm start         # http://localhost:8787
```

Run the server tests with `cd server && npm test` (no keys or internet needed).

## What is in this repository

| Folder | What it is |
|---|---|
| `server/` | Node server: the web demo page (`server/site`), the content library at `/library/`, the phone–TV relay, and the Sarvam speech and Claude Haiku relays. Keys stay here, never on the phone. Details in `server/README.md`. |
| `apps/phone` | Flutter phone app: kid side (talk, quiz, stories, words, letters, drawing with a 3D friend) and the English parent side. |
| `apps/tv` | Flutter TV app: the big-screen stage. Pairs with the phone by a short code, on Wi-Fi or through the server relay. Also builds for the web (`/tv/`). |
| `packages/chikuu_core` | Shared Dart code for both apps. |
| `content/` | Our lesson files: 111 topics, words, lines and checked free-licence photos (credits in `content/images/real/CREDITS.json`). |
| `studio/` | Python content studio: checks every lesson and builds the library packs. |
| `art/`, `tools3d/`, `puppet/` | The friends' art and 3D models, and the tools that made them. |

## Services it uses

- **Sarvam AI**: speech to text and text to speech in Indian languages (`saaras`, `bulbul`).
- **Claude Haiku** (Anthropic): what the friend says next, and the parent's plan helper.
- Without either key the app still starts: the phone falls back to on-device speech, and the server answers
  "key not set" for those routes.
