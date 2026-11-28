# Chikuu (చిక్కూ): product overview

*"India Runs on Voice" hackathon (Scaler × Wispr Flow). **Submission due Sunday night, 29 Nov 2026.***

## The one-line idea
Chikuu is a friend for children aged 3–8 that speaks the family's mother tongue (**Telugu and Hindi first**, with English words mixed in, the way families really talk). It turns **TV time into talking time**. The family TV is the screen; the phone is the microphone **and the voice** (the TV itself stays silent while the friends' mouths move in time). The child plays by talking.

## The problem
In many Telugu homes, small children spend their screen time watching cartoons, usually in Hindi or English. Watching is one-way, and the child's home language gets less practice each year. Children of 3–8 can't read or type, so most "learning apps" either don't fit them or turn into more tapping and watching.

## What Chikuu does
- **Speaks first, listens properly.** Every activity is a short voice turn: Chikuu says something in Telugu, the child answers aloud, and the TV responds with a picture, the next part of a story, or a laugh.
- **Uses the TV the family already owns.** A small Chikuu app on the Android/Google TV shows a four-digit code. The parent types it on their phone, and the two are paired.
- **The phone is the brain; the TV is the stage.** The phone app (Flutter, Android) listens, thinks and decides. It sends tiny instruction packets over home Wi-Fi, and the TV makes the characters move and talk at full quality. During a session the phone shows one huge button; the child holds it, or the phone listens hands-free.

## The friends who live inside the TV
Like a classic "magical friend" story, Chikuu's friends live in a little world behind the TV screen. A session starts with a knock from inside the screen, then:
- **Akka and tammudu** (a Telugu sister and brother; names to confirm), the hosts who play, ask and tell stories.
- **Surya**, the golden sunshine bunny, and **Vennela**, the moon rabbit (చందమామలో కుందేలు). They're the plush friends who cheer, giggle and get things wrong so the child can fix them.

Parents choose the language (Telugu or Hindi), which friends appear (siblings + bunnies, one child, or bunnies only) and their look (everyday or festival clothes, skin tone, accessories). Telugu and Hindi are built for the demo; the other languages are shown as "Coming soon". All words and lines live in language files, so adding Tamil, Kannada or Bengali later needs no code change.
- **Parents decide everything.** Only a parent can start a session. They choose which activities are on, how long sessions last, and when goodnight is, and they see a plain report of what the child did.

## Who it's for
| | Child (3–8) | Parent |
|---|---|---|
| Where | TV screen + phone as mic | Phone |
| Feel | Funny, warm, bright, huge targets | Calm, clear, quick |
| Language | Telugu or Hindi, English words accepted | English or the family's language (switch anytime) |
| Signs in? | Never. A parent starts each session. | Yes (email code) |

## The child experience
1. **Repeat after me (నా తర్వాత చెప్పు / मेरे बाद बोलो):** a friend says the word twice, slowly, then "Now you say it", while the TV shows a big picture with the word in script. The child says it by voice only.
   - Mixed answers count: "enugu", "elephant", or "elephant ante enugu" all pass. Near-sounds pass too.
   - If Chikuu isn't sure, it asks "Did you say *enugu*?"; if it couldn't hear, it asks once more, then shows two pictures to tap.
   - It **never says "wrong"**. It says the word again: "Try again, I'm here." After three tries: "That was a good try, let's do another." A word missed twice goes on the parent's "needs practice" list.
   - Silent child: at 5 s "Take your time"; at 10 s it offers to skip.
   - Three right in a row moves the level up; two misses move it down.
2. **Thinking blocks (బుర్రకు పని):** odd one out, patterns, riddles, twenty questions, sorted by level.
3. **Value stories (కథలు):** pre-written, approved stories with one choice point (respect, tidying up, gratitude, trying again). The child says the choice; the story follows it kindly either way.
4. **My own story (నా కథ):** the child tells a story aloud and it becomes a picture page in Telugu script, using the child's own words.
5. **Draw and tell, and "Chikuu says" movement games:** off-screen play that Chikuu leads by voice.
6. **Goodnight (శుభరాత్రి):** every session ends on its own with a goodnight, and the TV goes quiet.

## The parent experience
- **Consent first:** before any child use, one screen explains plainly what is stored (nickname, age band, word results) and what is not (audio, photos, camera).
- **Set the day by voice:** the parent says "Today, fruits" (or ఈరోజు పండ్లు / आज फल). The app shows what it understood ("Today: fruits: mango, banana, apple…") and asks for a tap or a "yes".
- **Daily time limit and a pause button.**
- **Summary, spoken and written:** after each session, from a fixed template: words learned, words that need practice, number of tries, level. It states only what the child said and did.
- **Daily schedule:** short phone-only habit moments (morning, after school, bedtime) and one 15-minute TV session.
- **Controls:** which activities are on, session length, goodnight time, today's focus.
- **Approval queue:** stories recorded by grandparents and relatives wait for the parent's yes before the child hears them.
- **Progress:** a map of blocks (done, in progress, next), words learned this week, words the child found hard, and one idea for practising together.

## Rules we never break
- **No camera, no emotion detection, no scoring of behaviour, no open chat, no ads.** We report what the child *did*, never what they *felt*.
- **No coins, streaks or other hooks.** The reward is the picture, the story, the next block.
- **Stories are pre-written and approved.** Nothing a child hears as a story is generated live. In the demo, simple rules judge every answer; the AI only helps understand the parent's spoken plan. Later, the AI may judge open answers and tidy the child's own words, but it never invents a story.
- **Store as little as possible.** A nickname and an age band, never a birth date, photo or surname. Children's audio is not stored. Parental consent is taken at setup (as India's DPDP Act requires for children's data).

## Weekend scope (submit Sunday 29 Nov, night)
**Build:** phone + TV apps and pairing (4-digit code, expires after 10 minutes) · consent screen · parent sets the day by voice · repeat after me with the full rules above, in Telugu and Hindi · spoken + written summary · daily time limit and pause · the four live characters (Telugu everyday look) · repeat after me · one thinking block (odd one out) · one value story · my own story · "Choose your friends" setup · parent controls · progress screen · one phone-only habit moment (morning brushing song).
**Show as "next" on the roadmap screen:** riddles, patterns, twenty questions, draw and tell, "Chikuu says" movement games, the relative-story approval queue (screen shown, not wired), more stories, the after-school and bedtime moments, more levels.

## What the demo should prove
1. A 4-year-old can play with no reading, typing or help.
2. Telugu or Hindi speech in (even mixed with English) → a kind, sensible response on the TV in about 2 seconds.
3. A parent can set up, start a session and read the report in under a minute.

## Biggest risk
**Telugu and Hindi recognition through Wispr Flow is not confirmed.** Wispr's docs claim 100+ languages and accept a `language` list, but no page names Telugu, and API access needs an approved organisation. Plan: test it in the first two hours. All speech sits behind one interface with three adapters: Wispr, Sarvam `saaras:v4` (documents Telugu and Hindi), and the phone's own built-in recogniser, so the app always runs even with no keys. See `02-ARCHITECTURE.md`.
