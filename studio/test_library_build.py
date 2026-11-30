"""Tests for library_build.py, run against the real content/ folder.

Run:  python -m unittest discover -s studio -v      (from chikuu/)
"""
import hashlib
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import curriculum_check as cc  # noqa: E402
import library_build as lb  # noqa: E402


def snapshot(d: Path) -> dict[str, str]:
    return {p.relative_to(d).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in sorted(d.rglob("*")) if p.is_file()}


class LibraryBuild(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls._tmp = tempfile.TemporaryDirectory()
        cls.out = Path(cls._tmp.name) / "a"
        # commit dates are an input that other sessions move by committing; pin them so only content counts
        cls._dates = mock.patch.object(lb, "last_commit_dates", return_value={"vocab-fruits": "2026-01-02"})
        cls._dates.start()
        cls.manifest = lb.build(cls.out)
        cls.files = snapshot(cls.out)

    @classmethod
    def tearDownClass(cls):
        cls._dates.stop()
        cls._tmp.cleanup()

    def pack(self, entry):
        return json.loads((self.out / entry["url"]).read_bytes().decode("utf-8"))

    def test_deterministic(self):
        # back-to-back builds: other sessions edit content/ live, so compare builds made seconds apart
        b, c = Path(self._tmp.name) / "b", Path(self._tmp.name) / "c2"
        lb.build(b, check=False)
        lb.build(c, check=False)
        self.assertEqual(snapshot(b), snapshot(c))
        lb.build(c, check=False)  # rebuilding in place changes nothing either
        self.assertEqual(snapshot(b), snapshot(c))

    def test_manifest_hashes_and_sizes_match_packs(self):
        m = self.manifest
        listed = [m["core"]] + m["topics"]
        for e in listed:
            data = (self.out / e["url"]).read_bytes()
            self.assertEqual(hashlib.sha256(data).hexdigest(), e["sha256"], e["url"])
            self.assertEqual(len(data), e["size"], e["url"])
            self.assertIn(e["sha256"][:12], e["url"])
        on_disk = {k for k in self.files if k.startswith("packs/")}
        self.assertEqual(on_disk, {e["url"] for e in listed}, "no unlisted or missing packs")
        self.assertEqual(json.loads((self.out / "manifest.json").read_bytes()), m)

    def test_stale_pack_removed(self):
        stale = self.out.parent / "c"
        (stale / "packs").mkdir(parents=True)
        (stale / "packs" / "old-000000000000.json").write_text("{}", encoding="utf-8")
        lb.build(stale, check=False)
        self.assertFalse((stale / "packs" / "old-000000000000.json").exists())

    def test_every_curriculum_folder_and_entry_present(self):
        folders = sorted(p.name for p in cc.CUR.iterdir() if p.is_dir())
        self.assertGreaterEqual(len(folders), 110)
        self.assertEqual([t["id"] for t in self.manifest["topics"]], folders)
        acts = cc.activity_ids()
        for t in self.manifest["topics"]:
            errs = []
            header, entries, stories = cc.parse_curriculum(cc.CUR / t["id"] / "curriculum.txt", acts, errs)
            pack = self.pack(t)
            got = [(e["kind"], e["id"]) for b in pack["blocks"] for e in b["entries"]]
            self.assertEqual(got, [(e["kind"], e["id"]) for e in entries], t["id"])
            self.assertEqual([b["id"] for b in pack["blocks"] if b["type"] == "story"], [s for s, _ in stories])
            images = cc.parse_assets(cc.CUR / t["id"] / "assets.txt", errs)
            self.assertEqual(sorted(pack["images"]), sorted(images), t["id"])
            self.assertEqual(t["counts"]["entries"], len(entries))

    def test_filter_tags_match_header(self):
        acts = cc.activity_ids()
        for t in self.manifest["topics"]:
            h, _, _ = cc.parse_curriculum(cc.CUR / t["id"] / "curriculum.txt", acts, [])
            lo, hi = (int(x) for x in h["AGES"].split("-"))
            self.assertEqual(t["ages"], [lo, hi])
            self.assertEqual(t["area"], h["AREA"])
            self.assertEqual(t["day"], h["DAY"])
            self.assertEqual(t["months"], h["MONTHS"].split())
            self.assertEqual(t["tradition"], h["TRADITION"].split())
            self.assertEqual(t["region"], h["REGION"].split())
            self.assertEqual(t.get("host"), h.get("HOST"), t["id"])
            self.assertIn(t["host"], ("surya", "vennela"), t["id"])
            self.assertEqual(t["title"], {"en": h["TITLE-EN"]})  # parent side: English only
            self.assertEqual(t.get("lang"), h.get("LANG"), t["id"])
            if h.get("LANG"):  # a one-language topic: only that language, nothing else
                self.assertEqual(t["languages"], [h["LANG"]], t["id"])
            else:
                self.assertTrue({"en", "te", "hi"} <= set(t["languages"]), t["id"])
            pack = self.pack(t)
            for k in ("id", "title", "ages", "area", "months", "day", "tradition", "region", "host", "lang", "languages"):
                self.assertEqual(pack.get(k), t.get(k), f"{t['id']} {k}")
        by_id = {t["id"]: t for t in self.manifest["topics"]}
        self.assertEqual(by_id["rhymes-kannada"]["languages"], ["kn"])
        self.assertEqual(by_id["rhymes-english"]["languages"], ["en"])
        self.assertEqual(by_id["telugu-aksharalu"]["lang"], "te")
        self.assertNotIn("kn", by_id["vocab-fruits"]["languages"])
        self.assertTrue(all(t["lang"] == "te" for t in self.manifest["topics"] if t["id"].startswith("stories-")))
        names = {a["id"]: a["name"] for a in self.manifest["areas"]}
        self.assertEqual(names["numbers"], "Numbers & Maths")
        self.assertTrue({t["area"] for t in self.manifest["topics"]} <= set(names))

    def test_lang_topic_word_uses_stay_plain(self):
        """In a LANG topic the topic's own language decides tokens: moonlight and sun stay words."""
        texts = json.dumps(self.pack(next(t for t in self.manifest["topics"] if t["id"] == "riddles-telugu")),
                           ensure_ascii=False)
        self.assertIn("రాత్రి వెన్నెల", texts)
        texts = json.dumps(self.pack(next(t for t in self.manifest["topics"] if t["id"] == "kannada-aksharagalu")),
                           ensure_ascii=False)
        self.assertIn("ಸೂರ್ಯ, ಸೂರ್ಯ", texts)
        self.assertNotIn("{surya}, {surya}", texts)

    def test_checker_rejects_other_language_in_lang_topic(self):
        src = (cc.CUR / "riddles-english" / "curriculum.txt").read_text(encoding="utf-8")
        bad = src.replace("\n  en: ", "\n  hi: नमस्ते\n  en: ", 1)
        self.assertNotEqual(bad, src)
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / "riddles-english" / "curriculum.txt"
            p.parent.mkdir()
            p.write_text(bad, encoding="utf-8")
            errs: list[str] = []
            cc.parse_curriculum(p, cc.activity_ids(), errs)
        self.assertTrue(any("LANG is en, so drop hi" in e for e in errs), errs)

    def test_checker_rejects_non_english_topic_title(self):
        src = (cc.CUR / "vocab-fruits" / "curriculum.txt").read_text(encoding="utf-8")
        bad = src.replace("\nAGES:", "\nTITLE-TE: పండ్లు\nAGES:", 1)
        self.assertNotEqual(bad, src)
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / "vocab-fruits" / "curriculum.txt"
            p.parent.mkdir()
            p.write_text(bad, encoding="utf-8")
            errs: list[str] = []
            cc.parse_curriculum(p, cc.activity_ids(), errs)
        self.assertTrue(any("TITLE-TE" in e and "English only" in e for e in errs), errs)

    def test_story_carries_live_reply_context(self):
        pack = self.pack(next(t for t in self.manifest["topics"] if t["id"] == "stories-panchatantra"))
        story = next(b for b in pack["blocks"] if b["type"] == "story")
        self.assertEqual(story["id"], "monkey-and-crocodile")
        self.assertTrue(story["context"].startswith("A monkey lives"))
        self.assertEqual(set(story["title"]), {"en", "te"})  # en for the parent, te for the child
        self.assertEqual(pack["lang"], "te")
        self.assertTrue(story["value"] and story["source"])
        asks = [e for e in story["entries"] if e["kind"] == "CHILD-ASKS"]
        self.assertTrue(asks and set(asks[0]["q"]) == {"te"} == set(asks[0]["a"]))
        self.assertTrue(pack["goal"] and pack["teacherNotes"])

    def test_entry_fields(self):
        e = lb._entry({"kind": "ASK", "id": "x", "act": "which-one", "line": 1,
                       "f": {"en": "Which?", "te": "ఏది?", "accept-te": "ఆపిల్, apple", "options": "a, b ,c",
                             "answer": "a", "image": "apple", "q-en": "Q"}})
        self.assertEqual(e, {"kind": "ASK", "id": "x", "activity": "which-one", "text": {"en": "Which?", "te": "ఏది?"},
                             "accept": {"te": ["ఆపిల్", "apple"]}, "options": ["a", "b", "c"], "answer": "a",
                             "image": "apple", "q": {"en": "Q"}})

    def test_core_pack(self):
        core = self.pack(self.manifest["core"])
        self.assertEqual(core["words"], lb.drop_audio(json.loads((lb.CONTENT / "words.json").read_text(encoding="utf-8"))))
        self.assertNotIn('"audio"', json.dumps(core))  # audio is a separate interface
        self.assertIn("categories", core["categories"])
        self.assertTrue({"te", "hi"} <= set(core["lines"]))

    def test_core_pack_carries_friend_voices(self):
        friends = {f["id"]: f for f in self.pack(self.manifest["core"])["characters"]["friends"]}
        self.assertEqual(friends["surya"]["voice"], {
            "speakers": {"te": "kavitha_te_conversation", "kn": "chaitra_kn_conversation", "hi": "simran_hi_assistant"},
            "pitch": 0, "pace": 1.0, "loudness": 1.0})
        self.assertEqual(friends["vennela"]["voice"], {
            "speakers": {"te": "aarti_hi_customer", "kn": "aarti_hi_customer", "hi": "aarti_hi_customer"},
            "pitch": 0.2, "pace": 0.85, "loudness": 1.1})
        import tts_build  # the audio build voices each line with its friend's speaker
        v = tts_build.load_voices()
        self.assertEqual(tts_build.voice_for(v, "surya", "te"), "kavitha_te_conversation")
        self.assertEqual(tts_build.voice_for(v, "vennela", "kn"), "aarti_hi_customer")
        self.assertIsNone(tts_build.voice_for(v, "vennela", "en"))  # not listed: backend default
        self.assertEqual(tts_build.prosody_for(v, "vennela"), {"pitch": 0.2, "pace": 0.85, "loudness": 1.1})

    def test_core_pack_carries_voice_list(self):
        voices = self.pack(self.manifest["core"])["voices"]
        self.assertEqual({lg: len(v) for lg, v in voices["speakers"].items()}, {"te": 4, "kn": 4, "hi": 116, "en": 62})
        te = {s["id"]: s for s in voices["speakers"]["te"]}
        self.assertEqual(te["pooja_te_conversation"]["label"], "Pooja (conversation)")
        self.assertTrue(all(s["suggested"] for s in voices["speakers"]["te"]))
        for lg in ("te", "hi", "kn", "en"):
            self.assertIn("{name}", voices["sample"][lg])

    def test_friend_voice_must_be_in_voice_list(self):
        reg = json.loads((lb.CONTENT / "characters.json").read_text(encoding="utf-8"))
        reg["friends"][0]["voice"]["speakers"]["te"] = "nobody_te_conversation"
        real = Path.read_text

        def fake(self, *a, **k):
            return json.dumps(reg) if self.name == "characters.json" else real(self, *a, **k)
        with mock.patch.object(Path, "read_text", fake):
            with self.assertRaisesRegex(lb.BuildError, "not in content/voices.json"):
                lb.load_friends()

    def test_tts_sends_friend_prosody_and_rerenders_on_change(self):
        import tts_build
        sent = []

        class Resp:
            def __enter__(self): return self
            def __exit__(self, *a): return False
            def read(self): return b"RIFF"

        def fake_urlopen(req, timeout=0):
            sent.append(json.loads(req.data.decode("utf-8")))
            return Resp()

        p = tts_build.prosody_for(tts_build.load_voices(), "vennela")
        with mock.patch.object(tts_build.urllib.request, "urlopen", fake_urlopen):
            tts_build.tts("http://x", "t", "హాయ్", "te", "aarti_hi_customer", p)
        self.assertEqual(sent[0], {"text": "హాయ్", "lang": "te-IN", "sampleRate": 24000, "pitch": 0.2, "pace": 0.85,
                                   "loudness": 1.1, "speaker": "aarti_hi_customer"})
        line = {"text": "హాయ్"}
        h = tts_build.line_hash(line, "te", "aarti_hi_customer", p)
        self.assertNotEqual(h, tts_build.line_hash(line, "te", "aarti_hi_customer", {**p, "pitch": 0.1}))
        self.assertEqual(tts_build.line_hash(line, "te", "x", {}), tts_build.line_hash(line, "te", "x"))

    def test_bad_voice_stops_build(self):
        reg = json.loads((lb.CONTENT / "characters.json").read_text(encoding="utf-8"))
        cases = [("pitch", 0.6), ("pace", 0.4), ("loudness", 2.6), ("loudness", 0.05), ("pitch", "0.2"), ("speakers", {}),
                 ("speakers", {"ta": "x_ta"})]
        for key, bad in cases:
            r = json.loads(json.dumps(reg))
            r["friends"][1]["voice"][key] = bad
            with mock.patch.object(Path, "read_text", return_value=json.dumps(r)):
                with self.assertRaises(lb.BuildError, msg=f"{key}={bad!r}"):
                    lb.load_friends()
        r = json.loads(json.dumps(reg))
        del r["friends"][0]["voice"]
        with mock.patch.object(Path, "read_text", return_value=json.dumps(r)):
            with self.assertRaises(lb.BuildError):
                lb.load_friends()

    def test_check_failure_stops_build(self):
        target = Path(self._tmp.name) / "d"
        with mock.patch.object(lb, "run_check", return_value=(1, "FAIL: something")):
            with self.assertRaises(lb.BuildError):
                lb.build(target)
            self.assertEqual(lb.main(["--out", str(target), "--quiet"]), 1)
        self.assertFalse(target.exists())

    def test_no_audio_in_packs(self):
        self.assertIsNone(self.manifest["audio"])
        self.assertEqual(next(t for t in self.manifest["topics"] if t["id"] == "vocab-fruits")["updated"], "2026-01-02")
        pack = self.pack(next(t for t in self.manifest["topics"] if t["id"] == "vocab-animals-home"))
        self.assertNotIn("sounds", pack)
        self.assertFalse(any("sound" in e for b in pack["blocks"] for e in b["entries"]))

    def test_last_commit_dates(self):
        dates = lb.last_commit_dates()
        if dates:  # empty when git is missing
            self.assertRegex(next(iter(dates.values())), r"^\d{4}-\d{2}-\d{2}$")

    def test_friend_tokens(self):
        f = lb.load_friends()
        e = f.entry({"text": {"en": "Surya and Vennela say hi.", "te": "సూర్యకి వెన్నెల హాయ్. సూర్యుడు.",
                              "hi": "सूर्या और वेन्नेला। सूर्यास्त।"}})
        self.assertEqual(e["text"], {"en": "{surya} and {vennela} say hi.", "te": "{surya}కి {vennela} హాయ్. సూర్యుడు.",
                                     "hi": "{surya} और {vennela}। सूर्यास्त।"})
        moon = {"en": "The moon gives light at night.", "te": "చందమామ! రాత్రి వెన్నెల ఇస్తాడు."}
        self.assertEqual(f.lang_map(dict(moon)), moon)  # English twin has no friend: untouched
        self.assertEqual(f.en("He did Surya Namaskar with Surya."), "He did Surya Namaskar with {surya}.")
        self.assertEqual(f.render("{surya}కి", "te"), "చికుకి")  # shown name since the rename
        self.assertEqual(f.render("{surya}కి", "te", source=True), "సూర్యకి")  # the curriculum's wording

    def test_sun_god_is_not_the_friend(self):
        f = lb.load_friends()
        for en in ("thank the Sun God, Surya, and Chhathi Maiya", "Surya Dev rises", "Lord Surya shines",
                   "He did Surya Namaskar"):
            self.assertEqual(f.en(en), en)
        e = f.entry({"text": {"en": "Thank the Sun God, Surya.", "te": "సూర్య భగవానుడికి కృతజ్ఞతలు."}})
        self.assertNotIn("{surya}", str(e))
        e = f.entry({"text": {"en": "Surya waves at Sun God Surya.", "te": "సూర్య సూర్య భగవానుడికి చేయి ఊపాడు."}})
        self.assertEqual(e["text"]["te"], "{surya} సూర్య భగవానుడికి చేయి ఊపాడు.")
        self.assertEqual(f.en("Surya laughs."), "{surya} laughs.")

    def test_chhath_sun_god_is_plain_but_friend_is_token(self):
        pack = self.pack(next(t for t in self.manifest["topics"] if t["id"] == "festival-chhath"))
        entries = {e["id"]: e for b in pack["blocks"] for e in b["entries"]}
        for lg in ("en", "te", "hi"):  # "the Sun God, Surya" / సూర్య భగవానుడికి stays plain text
            self.assertNotIn("{surya}", entries["l1-what"]["text"][lg])
        self.assertTrue(entries["l1-what"]["text"]["en"].count("Surya") == 1)
        # the playful friend in the review question is a token, in every language
        for lg in ("en", "te", "hi"):
            self.assertIn("{surya}", entries["r-tos"]["text"][lg])

    def test_tokens_render_back_to_source_text(self):
        f = lb.load_friends()
        acts = cc.activity_ids()
        for t in self.manifest["topics"]:
            _, entries, _ = cc.parse_curriculum(cc.CUR / t["id"] / "curriculum.txt", acts, [])
            pack, _ = lb.topic_pack(cc.CUR / t["id"], acts, f)  # same moment as the parse (content is edited live)
            got = [e for b in pack["blocks"] for e in b["entries"]]
            for src, e in zip(entries, got):
                for key in ("text", "q", "a"):
                    for lg, txt in e.get(key, {}).items():
                        field = lg if key == "text" else f"{key}-{lg}"
                        self.assertEqual(f.render(txt, lg, source=True), src["f"][field], f"{t['id']} {e['id']} {field}")
        core = self.pack(self.manifest["core"])
        self.assertEqual([x["id"] for x in core["characters"]["friends"]], ["surya", "vennela"])

    def test_check_leaves_report_files_alone(self):
        # spy on file opens (an mtime check races with other sessions running the checker)
        import io
        real_open, written = io.open, []

        def spy(file, mode="r", *a, **k):
            if any(c in mode for c in "wax"):
                written.append(Path(file).resolve())
            return real_open(file, mode, *a, **k)

        with mock.patch("io.open", spy):
            code, report = lb.run_check()
        self.assertFalse([p for p in written if p.parent == cc.CUR.resolve()])
        self.assertIn("curricula", report)
        self.assertIn(code, (0, 1))

if __name__ == "__main__":
    unittest.main()
