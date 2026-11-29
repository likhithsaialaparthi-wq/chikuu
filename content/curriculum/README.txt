CHIKUU CURRICULUM LIBRARY
=========================

Every curriculum lives in its own folder here. Each folder has exactly two files:

  curriculum.txt   Everything the friends say and ask, in English (en), Telugu (te) and Hindi (hi),
                   final and ready to play. Nothing is generated at play time.
  assets.txt       Every picture and recording this curriculum needs.

Shared files in this folder:

  README.txt       This file: the format.
  ACTIVITIES.txt   Every activity (game) type, how it plays, and what it needs.
  INDEX.txt        Generated list of all curricula (ages, months, area). Do not edit by hand.
  IMAGES-ALL.txt   Generated list of every picture needed across all curricula. Do not edit by hand.

Run  python studio/curriculum_check.py  after any change. It checks every folder, makes INDEX.txt
and IMAGES-ALL.txt, and fails on missing languages, unknown activities, missing pictures or banned words.


1. curriculum.txt FORMAT
------------------------

Plain text, UTF-8. Lines starting with # are comments. Indent with two spaces.

Header (top of the file, one per line):

  ID: english-alphabet                    folder name, lowercase, hyphens
  TITLE-EN: English alphabet A to Z       the topic title is for parents: English only (no TITLE-TE/HI/KN)
  AGES: 4-6                               youngest-oldest
  AREA: language                          one of: language, literacy, numbers, thinking, world,
                                          feelings, body, culture, stories, festivals, music
                                          (ids from content/areas.json, which holds each one's parent-side
                                          English name, e.g. numbers = Numbers & Maths)
  MONTHS: jun jul aug sep                 three-letter months when it is taught (or: all)
  DAY: thu                                weekday slot from the year plan (mon..sun, or: any)
  TRADITION: all                          all | hindu | muslim | christian | sikh | buddhist | jain
  REGION: all                             all | telangana | andhra | north
  HOST: vennela                           optional: the one friend (id from content/characters.json)
                                          who voices the whole topic, praise and retries included.
                                          Prefer the friend the lines do NOT name, so the host never
                                          says their own name.
  LANG: te                                optional: en | te | hi | kn. A topic that belongs to one
                                          language (its rhymes, riddles, alphabet; all stories-* are te) is written in that
                                          language ONLY: every entry has just that field (te:, q-te:,
                                          a-te:, accept-te:) and no other language. Topics without LANG
                                          need en, te and hi. The app offers a LANG topic when the
                                          parent has that language on, and plays it in that language.
  GOAL: One plain sentence: what the child can do after this curriculum.
  ACTIVITIES: listen-repeat name-it which-one first-sound      ids from ACTIVITIES.txt
  TEACHER NOTES:
    - free lines for the person or model running the lesson

Blocks (in order of teaching). A block starts with "== " and ends at the next "== ":

  == LESSON 01: Title ==          a lesson, about 5 minutes
  == STORY: story-id ==            a story (see section 3)
  == REVIEW: Title ==              revision of earlier lessons

Inside a block, entries:

  SAY <id>                         something a friend says
    en: ...
    te: ...
    hi: ...

  ITEM <id>                        one thing taught (a word, a letter, a number…)
    image: <image-id>              optional, must be in assets.txt
    en: ...
    te: ...
    hi: ...
    accept-en: word, other way     what we accept when the child says it (script and roman spellings)
    accept-te: ...
    accept-hi: ...

  ASK <id> [<activity-id>]         a question or game turn
    en: ...
    te: ...
    hi: ...
    answer: <item-id or word>      the expected answer (omit for open questions)
    options: a, b, c               picture or word choices, if the activity shows choices
    ideas: ...                     for open questions only: good-answer ideas, for the judge

  KIND <id>                        what a friend says after an answer (cheer or kind retry)
    en/te/hi ...

  Every SAY, ITEM, ASK and KIND has all three languages: en, te, hi.
  Telugu in Telugu script, Hindi in Devanagari. English words inside te/hi are fine where children
  really say them (for example "apple" in Telugu speech).
  Never use "wrong", "no, that's bad" or anything that shames or scares (the checker looks).


2. assets.txt FORMAT
--------------------

  IMAGE <image-id>
    kind: card | scene | page | letter
    graphic: yes | no             a drawn picture in Chikuu's style
    real: yes | no                a real photograph (own photo or a free-licence site such as
                                  Pexels, Unsplash or Wikimedia public domain; note the source)
    shows: what the picture must show, for the artist or photographer

  RECORD <id>                      a sound a person must record (songs that are sung)
    what: ...

  SOUND <id>                       a sound effect (animal sound, bell...)
    what: ...

  Image ids are GLOBAL: the same id means the same picture in every curriculum. Reuse ids
  (apple, cow, red...) instead of inventing new ones. IMAGES-ALL.txt lists each id once.

  Sizes:
    card    1024 x 1024, one object, plain light background (graphic) / plain background (real)
    scene   1920 x 1080, several objects (for counting, finding, odd one out)
    page    1920 x 1080, a story page (graphic only)
    letter  1024 x 1024, a letter or number drawn big and clear (graphic only)
  File names (made by the build): images/graphic/<id>.webp and images/real/<id>.webp

  Rule of thumb: real things a child can see in life (apple, cow, bus) get BOTH graphic and real.
  Story pages, letters, numbers and made-up scenes get graphic only.

  All spoken lines in curriculum.txt are turned into speech automatically (Sarvam voices).
  Nobody records ordinary speech.


3. STORIES
----------

A story block:

  == STORY: squirrel-bridge ==
  TITLE-EN/TE/HI:
  AGES: 5-8
  VALUE: kindness; every help matters
  SOURCE: where the story comes from (Panchatantra book 1, Jataka 407, folk tale from Andhra...)
  PAGE 01
    image: squirrel-bridge-p01
    en/te/hi: 1 to 3 short sentences
  ...
  ASK / ASK with [story-why] / CHILD-ASKS
  CONTEXT:                         half a page for Claude: what happens, characters, the value,
                                   words to use, topics to avoid

  CHILD-ASKS <id>                  a question a child is likely to ask, with a prepared answer
    q-en/q-te/q-hi: ...
    a-en/a-te/a-hi: ...

  Stories are retold in our own words. Never copy text from a website or book.
  Every story appears in exactly one folder in the whole library (the checker looks for repeats).
