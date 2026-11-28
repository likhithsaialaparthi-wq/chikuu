"""Unit tests for keys_and_collisions.py: LLD 7.3/7.4 rules and the 7.5 vectors, run against content/words.json.

Run:  python -m unittest discover -s studio -v      (from chikuu/)
"""
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import keys_and_collisions as k  # noqa: E402

WORDS = {w["id"]: w for w in json.loads((k.CONTENT / "words.json").read_text(encoding="utf-8"))}
k.fill_word_keys(list(WORDS.values()))


def band(heard, target, lang, also=(), age="6-8"):
    session = [WORDS[target]] + [WORDS[a] for a in also]
    alts = heard if isinstance(heard, list) else [heard]
    return k.match(alts, WORDS[target], lang, session, age)


class Transliteration(unittest.TestCase):
    def test_telugu(self):
        self.assertEqual(k.transliterate("ఏనుగు"), "eenugu")
        self.assertEqual(k.transliterate("ఎలిఫెంట్"), "eliphent")
        self.assertEqual(k.transliterate("పిల్లి"), "pilli")

    def test_devanagari_final_schwa(self):
        self.assertEqual(k.transliterate("बंदर"), "bandar")
        self.assertEqual(k.transliterate("सेब"), "seb")
        self.assertEqual(k.transliterate("हाथी"), "haathii")

    def test_anusvara_before_labial(self):
        self.assertEqual(k.transliterate("అంబ"), "amba")
        self.assertEqual(k.transliterate("అంటే"), "antee")

    def test_nukta_and_chandrabindu(self):
        self.assertEqual(k.transliterate("चिड़िया"), "chiriyaa")
        self.assertEqual(k.transliterate("फ़िश"), "fish")
        self.assertEqual(k.transliterate("अँगूर"), "anguur")

    def test_ai_au_letters_only(self):
        self.assertEqual(k.alias_keys("ऐपल"), ["epal"])          # the letter ऐ → e
        self.assertEqual(k.phonetic_key("gai"), "gai")           # a Latin vowel pair is never merged

    def test_medial_schwa_variant(self):
        self.assertEqual(sorted(k.alias_keys("मछली")), ["macali", "macli"])


class Kannada(unittest.TestCase):
    def test_kannada_transliteration(self):
        self.assertEqual(k.transliterate("ಆನೆ"), "aane")
        self.assertEqual(k.alias_keys("ಆನೆ"), ["ane"])
        self.assertEqual(k.transliterate("ಮಾವಿನ ಹಣ್ಣು"), "maavina hannu")
        self.assertEqual(k.transliterate("ಬೆಕ್ಕು"), "bekku")
        self.assertEqual(k.alias_keys("ಬೆಕ್ಕು"), ["beku"])

    def test_kannada_maps_to_telugu(self):
        self.assertEqual(k.kannada_to_telugu("ಕೋತಿ"), "కోతి")
        self.assertEqual(k.transliterate("ಕೋತಿ"), k.transliterate("కోతి"))
        self.assertEqual(k.transliterate("ಮಂಗ"), "manga")             # anusvara

    def test_kannada_special_letters(self):
        self.assertEqual(k.transliterate("ೞ"), "la")                  # LLLA → l
        self.assertEqual(k.transliterate("ಅವನ್ೝ"), "avann")            # nakaara pollu → n
        self.assertEqual(k.transliterate("ಕ಼"), "ka")                  # nukta dropped

    def test_aane_matches_elephant_kn(self):
        for h in ("aane", "ಆನೆ", "elephant andare aane"):
            self.assertEqual(band(h, "elephant", "kn"), "high", h)
        self.assertEqual(band("bekku", "cat", "kn", also=["dog"]), "high")
        self.assertEqual(band("naayi", "cat", "kn", also=["dog"]), "none")

    def test_banned_prefix_kn(self):
        self.assertTrue(k.banned_hits("kn", {"x": "ಅದು ತಪ್ಪು"}))
        self.assertTrue(k.banned_hits("kn", {"x": "ಅದು ತಪ್ಪಾಗಿ ಹೇಳಿದೆ"}))

    def test_kn_word_counts(self):
        cats = {}
        for w in WORDS.values():
            self.assertTrue(w["kn"]["script"], w["id"])
            self.assertEqual(w["kn"]["audio"], f"kn.word.{w['id']}")
            self.assertTrue(k.word_lang_keys(w, "kn"), w["id"])
            for c in w["categories"]:
                cats[c] = cats.get(c, 0) + 1
        self.assertEqual(len(WORDS), 12)
        self.assertGreaterEqual(cats["fruits"], 5)
        self.assertGreaterEqual(cats["animals"], 5)


class PhoneticKey(unittest.TestCase):
    def test_steps(self):
        self.assertEqual(k.phonetic_key("cat"), "kat")          # c → k
        self.assertEqual(k.phonetic_key("chepa"), "cep")        # ch stays c; final a dropped
        self.assertEqual(k.phonetic_key("haathi"), "hati")      # aspiration, long vowel
        self.assertEqual(k.phonetic_key("elephant"), "elefant")  # ph → f
        self.assertEqual(k.phonetic_key("yenugu"), "enugu")     # initial ye → e
        self.assertEqual(k.phonetic_key("gaay"), "ga")          # final y after a vowel
        self.assertEqual(k.phonetic_key("kukka"), "kuk")        # doubles, final a
        self.assertEqual(k.phonetic_key("ama"), "ama")          # final a kept when key is 3 letters


class Vectors75(unittest.TestCase):
    """LLD 7.5 test vectors (all of them apply to the word keys in words.json)."""

    def test_elephant_te(self):
        for h in ("enugu", "ఏనుగు", "enugulu", "yenugu", "e nu gu",
                  "elephant ante enugu", "ఎలిఫెంట్ అంటే ఏనుగు"):
            self.assertEqual(band(h, "elephant", "te"), "high", h)

    def test_enuku_medium_for_older_child(self):
        self.assertEqual(band("enuku", "elephant", "te", age="6-8"), "medium")

    def test_elephant_hi(self):
        for h in ("haathi", "hathi", "हाथी"):
            self.assertEqual(band(h, "elephant", "hi"), "high", h)

    def test_fish_hi_medial_schwa(self):
        for h in ("machli", "मछली"):
            self.assertEqual(band(h, "fish", "hi"), "high", h)

    def test_monkey_hi(self):
        for h in ("bandar", "बंदर"):
            self.assertEqual(band(h, "monkey", "hi"), "high", h)

    def test_cow_hi(self):
        for h in ("gai", "गाय"):
            self.assertEqual(band(h, "cow", "hi"), "high", h)

    def test_cat_en(self):
        self.assertEqual(band("cat", "cat", "en"), "high")

    def test_cat_te_with_dog(self):
        self.assertEqual(band("pilli", "cat", "te", also=["dog"]), "high")
        self.assertEqual(band("kukka", "cat", "te", also=["dog"]), "none")

    def test_separator_blocks_merge(self):
        self.assertNotEqual(band("amma idi", "mango", "te", age="3-5"), "medium")
        self.assertNotIn("amedi", k.heard_span_keys("amma idi"))

    def test_mamidi_pandu(self):
        self.assertEqual(band("mamidi pandu", "mango", "te"), "high")

    def test_empty(self):
        self.assertEqual(band("", "elephant", "te"), "empty")
        self.assertEqual(band("!!", "elephant", "te"), "empty")

    def test_long_sentence(self):
        self.assertEqual(band("I want to go to the park now please", "elephant", "te"), "none")


class ContentChecks(unittest.TestCase):
    def test_no_collisions(self):
        fails, _ = k.collisions(list(WORDS.values()))
        self.assertEqual(fails, [])

    def test_collision_is_detected(self):
        a = {"id": "a", "te": {"keys": ["enugu"]}, "hi": {}, "en": {}}
        b = {"id": "b", "te": {"keys": ["enuku"]}, "hi": {}, "en": {}}
        self.assertEqual(len(k.collisions([a, b])[0]), 1)

    def test_banned_prefix_catches_inflections(self):
        hits = k.banned_hits("te", {"x": "అది తప్పుగా ఉంది"})
        self.assertTrue(hits)
        hits = k.banned_hits("hi", {"x": "यह गलती है"})
        self.assertTrue(hits)

    def test_lines_have_no_banned_words(self):
        words = list(WORDS.values())
        for lang in k.LANGS:
            self.assertEqual(k.banned_hits(lang, k.line_texts(lang, words)), [], lang)

    def test_word_counts(self):
        cats = {}
        for w in WORDS.values():
            for c in w["categories"]:
                cats[c] = cats.get(c, 0) + 1
        self.assertGreaterEqual(len(WORDS), 12)
        self.assertGreaterEqual(cats["fruits"], 5)
        self.assertGreaterEqual(cats["animals"], 5)


if __name__ == "__main__":
    unittest.main()
