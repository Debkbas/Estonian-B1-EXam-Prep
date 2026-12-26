# Rada — status, 26 Dec 2026 (v0.16.0)

Passes refer to `REVIEW-2026-11.md` §6.

## Done

- **Pass A, B** (Nov): broken-build fixes, committed native projects, stable Android signing.
- **Pass C — learning engine**: FSRS word deck (373 starter words by chapter), review screen, tutor corrections → cards, third quest item, readiness card.
- **Pass D — sync and export**: words, review history and writing practice now sync; auto-sync on launch, on return to the app and after each activity; more than 1000 rows per table; JSON export.
- **M1 leftovers**: real chapter titles and a direct link per chapter, from the public course maps.

- **M3 — speaking exam**: fourth tab in the speech studio. Both official tasks, timed (7 and 5 min), with an examiner and a second candidate, then a report with recordings, transcript, comments and corrections → cards.

- **M5 — speech on Android** through the Mac: pair once with a code, then pronunciation, voice conversation and the spoken exam use the Mac's Whisper (and LM Studio). Exams recorded away from home can be turned into text later.

- **M5 — reminder, menu bar, milestones, postcard**: one optional message a day on the phone; the streak in the Mac's menu bar, where Rada keeps running after its window is closed; milestones for real events; last week as a picture to share.
- **Keys in secure storage on the phone** (P2): the Claude key and the Mac pairing key moved out of the database, which Android may back up.

- **Honest study time and exam times** (P2): course and letter time pauses after 10 quiet minutes; limits per practice task follow the official section times; an optional 20-minute clock for letters.
- **Import of an export file**: preview, backup, then the newer version of each entry wins.

- **Real exam dates (Pass E)**: Harno's four B1 sessions for 2027 with deadlines and consultations, "I'm registered", reminders on Android, the deadline in the Mac's menu bar, and the "Exam registered" milestone.
- **Final 60 days (M6)**: a weekly plan, go/no-go advice, and a full mock of all four parts that can be continued later.
- **Grammar check and tap-to-translate** through the University of Tartu's free services.
- **Voices prepared ahead** for the speaking exam, drills and word reviews; **own sound files** for listening tasks; Claude Sonnet 5.6; TalTech's 2026 Whisper model in the README.

- **Offline voice**: Piper's Estonian voice with four speakers, downloaded in the app. Used everywhere Rada speaks; Tartu's online voice is the fallback.
- **My mistakes**: all corrections in one place, sorted by kind, with daily drills. Older letters and exams are read in once.
- **Listening practice**: twelve built-in exercises and new ones from the learner's own model.
- **Missions**: ten situations plus the learner's own: phrases, rehearsal, a report, and a milestone for the first one done for real.

- **Progress over time** (spec §8.3): mocks, words known, speaking clarity, fixed mistakes and study time by week.
- **A speaking drill that learns** (spec §6.3): the learner's own sentences, missed ones come back, and sounds that keep being misheard.
- **Reading practice**: twelve built-in texts and new ones from the learner's own model, with the same checks as listening.
- **Word forms**: the main forms of 344 starter words on the cards, and a drill that brings them back.
- **One plan for today**: words, two or three pieces of practice that fit the minutes, and the course. It replaces "Today's goal".

- **All words up to A2** (v0.12.0): 1,647 common words from the official list, each with a translation and a sentence, after the course words.
- **An honest Words bar** (v0.12.0): mastered words out of the official B1 list, with a line at A2. Before, it was out of Rada's own 373.
- **Twice the exam practice** (v0.12.0): 16 speaking topics, 16 phone-call cards, 12 listening and 12 reading exercises.

- **The whole official list up to B1** (v0.13.0): 2,340 more words with a translation and a sentence, after those up to A2. Every word that the Words bar counts can now be learned in Rada.
- **Word forms for the common words** (v0.13.0): 3,417 more, on the cards and in the drill.

- **A word pace for the exam** (v0.14.0): the Words screen says when all words up to A2 and up to B1 will have come up, and how many new ones a day it takes to be done a month before the exam. One tap switches to that number.
- **No more double words** (v0.14.0): adding a word that Rada has already (with +, in a text or in a mission) shows its card and offers it as the next new one. Before, that made a second card. An own card is still possible, for another meaning.

- **Skip the words you know** (v0.15.0): a quick check goes through the coming words, one tap each. Known ones take no place among the day's new words, the A2 and B1 dates move closer, and each comes back once, after three weeks or more, to be checked. New words have the same button in a review. Every answer can be undone, also later in the word's window.
- **A gentle return after a break** (v0.15.0): when far more reviews wait than on a normal day, they are spread over several days and new words pause until then. The Words screen says for about how long; one tap gives them all at once.

- **Which form a verb needs** (v0.16.0): 159 common verbs with a sentence each, in a drill that brings missed ones back.
- **More writing** (v0.16.0): 16 messages and 16 letters instead of 5 of each, with useful phrases and a sample answer. Messages can be written in the speech studio too, and the plan suggests one about once a week.
- **Type what you hear** (v0.16.0): words and short sentences from the deck by ear, with the missed letters marked.

### Found and fixed along the way

v0.15.0:

- **The Mac app of v0.14.0 was built but not published**: the upload to its branch failed. All four uploads now try up to five times (`.github/push.sh`).

v0.11.2:

- **All text colours are readable**: green, red, grey and teal in the light theme, and red in the dark one, now have at least 4.5 : 1 on the page and on cards. A test checks every theme.
- **Numbers in the speaking drill**: "esimesel" heard as "1." and "kaheksast" heard as "8-st" counted as mistakes.
- **A letter or mock writing not finished yet** was in the export, but an import left it out. It now moves to a new device. A device with study of its own keeps its own.
- **The Mac's address for pairing** was the one from when the switch was turned on. It now follows a change of network while a code is shown.
- **Buttons smaller than a finger** on the phone: the exam date, õ ä ö ü, today's plan, this week's exam tasks and the chapters. A test looks for them on every screen.
- "1 words" and the like.

v0.11.1:

- **A speaking exam cut off by a crash or a closed app can be continued** from the last answer, with the time that was left, or finished where it is. Exams cut off before this version cannot: they did not note their remaining questions.
- In the discussion and the phone call, an answer was saved only after Whisper had written it down, so closing the app at that moment lost it.
- **Orange warning text** had a contrast of 2.8 : 1 in the light theme. It now has at least 4.5 : 1, also on cards, with a test for every theme.

v0.11.0:

- **A word edited or removed on one device** came back unchanged when another device reviewed it before syncing. Text and review progress are now merged separately. Needs `supabase/schema.sql` run again.
- **The phone sent its key with every request**, so a device on the same network could copy it and use the Mac. The key now travels only once, when pairing. Phones have to be paired again.
- **Deleting a mission or exercise** can be undone, and closing the word window asks before typed text is lost.
- **Every sentence read aloud and every conversation reply counted as a minute.** Now the real time counts, without waiting for the model or time on another tab. Earlier days keep their old numbers.

v0.10.1 was a check of the whole app, with a test for each bug:

- **Work that got lost**: a spoken exam was saved only at its end, a mock section or its letters only when handed in, and an unchecked letter not at all. All are now kept as they go. An answer given during a sync could be overwritten, and a removed mistake could come back.
- **Things that were not true**: streaks stopped at 120 days; one time zone further west every day moved back by one; "7" heard as *seitse* counted as a mistake; 44.8 % was shown as 45 % beside "Below 45 %"; a speaking exam stopped early was ticked as done; time with the app hidden or left open overnight counted as study.
- **The microphone** went on recording while the app was hidden, and on Android a notification sound could pause it for good.
- **Freezes and double taps**: a one-word "word order" correction froze the app; a quick second tap could skip a word, save twice or close a screen.
- **Large text and screen readers**: no cut-off text at twice the normal size on a small phone; answers say whether they are right.

Earlier:

- The speaking drill counted "7" for *seitse* and *kahe toaline* for *kahetoaline* as mistakes.
- The Mac app stayed at an old version because GitHub had no Apple-chip machine free, several builds in a row. It is now built on their Intel Macs, for both chips.

- A tutor reply that ended in "--- ✓" on the same line showed those marks and had them read aloud.

- The Claude connection read only the first block of a reply. Claude Sonnet 5.6 always thinks first, so every reply would have failed after changing the model name.
- Scrolling down a listening task could stop its recording.
- After the exam, the home screen counted down below zero ("exam in -3 days").
- A sound file cut off while downloading stayed broken for good.

- A listening task counted down, and could score 0 %, while its recording had not loaded. The clock now waits, and nothing can be submitted without the recording. (On 24 Dec 2026 projektid.edu.ee, which hosts the recordings, did not answer.)
- Every letter was logged as at least 5 minutes, however long it took.

- **Keeletee did not open at all.** `keeletee.edu.ee` now returns an empty page; the course lives at `keeleklikk.ee/en/B1/coursemap`. Existing installs are corrected on next launch.
- **Heat-map lost days around clock changes.** It stepped in 24 h blocks, so in winter every day before 25 October looked empty. The streak could also skip a day in March.
- The exam countdown was one day short.
- Switching tabs in the speech studio erased the conversation or an unfinished letter.
- The Android build broke when Flutter 3.50 raised its minimum tool versions; Gradle, the Android plugin and Kotlin now match Flutter's own template.
- A second sound in a row was reported as finished at once, so nothing could wait for it to end.
- Seed corrections never reached existing installs (B12) — fixed for the syllabus; the exam-file list is still seeded once.

## Decisions worth knowing

- **Readiness is three bars, not one score.** The spec asked for a single composite against the 60 % line. Chapters and words are not exam points, so only mock results are measured against 60 % / 45 %.
- **Corrections are added by hand**, one tap each: a wrong correction repeated for weeks does harm, and local models are unreliable. Those cards say "not verified".
- **The speaking exam gives no score.** Harno publishes 20 raw points scaled to 25, but not how they are split, so a number would be a guess. It does not count towards readiness either.
- **Speaking exam times** are the upper ends of Harno's 6–7 and 4–5 minutes, which two candidates share. The clock stops while the app loads, transcribes or waits for the model. At zero there are 10 seconds to finish a sentence. Halfway through each task the exam moves to its second part.
- **It works without Whisper or a model**, with less: answers are only recorded, the planning is done alone, and the phone call follows the card. Recordings stay on the device (last 3 exams); transcripts sync.
- Topics and cards in `assets/seed/speaking.json` are our own, in the official format.
- **Phones reach the Mac through Rada, not Whisper directly.** Whisper has no password. Rada's switch is off by default, a code pairs one phone, and afterwards both sides sign every request and answer with a shared key that is not sent again. The Mac has to keep that key in its database, so whoever can read the database can pose as the phone until it is removed there. The traffic is not encrypted, and someone listening during the pairing itself could copy the key, so it is meant for a home network. The phone finds the Mac by UDP broadcast (port 8787) instead of mDNS, which needs no extra plugin; typing the address is the fallback.
- **Reminders are planned two weeks ahead, one by one**, each time Rada opens or closes. That way today's can be dropped once the goal is met, and they stop by themselves if Rada is not opened. The phone only knows about study on the Mac after a sync. Android may deliver them some minutes late.
- **Words are merged in two parts**, text (with removal) and review progress, each from the device that changed it last. Two edits of the same word on two devices still leave only the later one. A server without the two new columns gets whole rows, as before.
- **A cut-off speaking exam goes on only on its own device.** Another one may show it while it is still running, and does not have the recordings.
- **Milestones are worked out from the synced logs**, so past achievements count and all devices agree. A conversation means five replies in one day; a speaking exam counts when its last part was reached. "Exam registered" is kept when a later exam is chosen.
- **The Mac keeps its keys in the database.** Without an Apple developer signature, macOS sees every update as a different app: in a test, the updated app was refused its own keychain entry, so it would mean entering the login password after each update. Revisit if Rada is ever signed. If a phone's secure storage fails, the key stays in the database rather than being lost.
- **Android's backup leaves out app preferences** (sign-ins, encrypted keys), the offline voice, cached speech and exam recordings. Above 25 MB Android would back up nothing at all. After moving to a new phone, enter the Claude key and pair with the Mac again.
- **Study time stops after 10 minutes without a tap, scroll, key press or sound**, and those minutes are dropped. With the app hidden, only sound counts. Someone who reads one page for longer than 10 minutes without touching it loses that stretch.
- **Limits per task are our split.** Harno publishes 50 min for reading (33 questions) and 30–35 min for listening (30 questions); we share them out by question. The letter gets 20 of the 35 writing minutes, by points.
- **Import takes no addresses, keys or pairings from a file**, even an edited one, and takes settings only on a device without study of its own.
- **Exam dates are built in**, read from harno.ee on 25 Dec 2026, because the page has no data feed. The 2028 list has to be added once Harno publishes it, around the end of 2027. The Estonian list shows the November date garbled ("07.11.202 7").
- **Go/no-go advice** compares the listening and reading average with 60 % and 45 %. Writing and speaking are half of the exam and are not scored, which the card says.
- **Full mock**: writing and speaking tasks are our own; questions and answers for listening and reading are Harno's. The PDFs are opened, not copied into the app; only the answer letters are. The booklet's answers are in the same PDF, so the app says which sheets to skip.
- **A grammar correction becomes a card with its whole sentence**, marked as not verified: the check is automatic, and in our trial it also changed wording that seemed fine.
- **No translation during the speaking exam**, as in the real one. It is there in the report.
- **Tartu's voice service** needed 40 s or more per sentence on 25 Dec 2026, or gave up. Rada fetches two lines at a time and stops after three failures in a row.
- **Material comes from the `material_ui` package** (moved 24 Dec 2026), not from Flutter itself. New files import `package:material_ui/material_ui.dart`; deprecation notices fail CI again.

- **sherpa_onnx stays at 1.13.8.** Version 2 removed eSpeak NG, which turns Estonian text into sounds, and stops with an error on Piper models. That is why it is pinned without a caret.
- **The voice model is downloaded, not bundled**, from a fixed revision and with its checksum verified. Rada appends the labels sherpa-onnx needs to the file, and leaves out five double sounds that the library cannot read; it says them as two sounds. Pauses between sentences are added by Rada.
- **Licences of the voice**: eSpeak NG is GPL v3. That is fine for this app with its public source; an app under a closed licence could not include it.
- **The Android file leaves out Intel devices** and is compressed: with the voice library for four processor types it would exceed GitHub's 100 MB per file.
- **Every correction is collected, not only good ones**, because a mistake is worth one drill even when nobody made a card of it. Automatic ones are marked, and removing one also keeps it from coming back. Cards already in the deck are not drilled twice.
- **The kind of a mistake is worked out by rules** from the words that changed and the tutor's reason. It can be wrong; it is not stored, so better rules also re-sort old mistakes.
- **Exercises a model writes are checked by the model**: it answers its own questions without the key, and only those it gets right are kept (at least three). That finds unclear questions, not bad Estonian; local models are marked.
- **Listening practice counts for the weekly plan, not for readiness**: it is not an official paper.
- **Mistakes, exercises and missions are rows of `practice_sessions`**, so sync needs no change in Supabase.

- **Words known over time are worked out by replaying the review log**, since a card only keeps its present state. The last point is the deck's own number.
- **Listening texts are read aloud only after they have been answered**, so that the drill does not give an exercise away.
- **Misheard sounds need two occurrences and similar words.** A word heard as something quite different says nothing about one sound.
- **No training of the three sound lengths.** The offline voice says the second and third length alike (*linna* "of the town" and "into the town"), so it would teach something wrong. It needs recordings of people.
- **The plan depends on this morning, not on the last tap.** Practice done today only ticks things off; it does not change what was picked. Reading aloud appears once it has been used, since it needs Whisper.
- **Word forms are built in, not worked out on the device.** The 344 of the course were written by hand and compared with Vabamorf. The 3,417 for the common words come from Vabamorf, were read through, and corrected where it took the wrong one of two words that look alike (*palk*, *koor*) or where a word does not change (*valmis*). Words the learner adds get none: guessing would sometimes teach a wrong form.
- **No forms for** participles used as adjectives (*tuntud*) and long numbers (*kakskümmend*), which have up to four right forms each.
- **Verbs said of things** (*toimuma*, *algama*) are drilled as *see toimub*, not *ma toimun*.
- **Reading practice counts for the weekly plan, not for readiness**, like listening.

- **Common words come after the course's**, in the order of frequency that the list gives, and share the same daily limit. A word the learner added is not offered again. A tapped word that is still waiting its turn can be added, and then comes next.
- **The Words bar counts different words**: 4,338 up to B1 and 1,937 up to A2. The institute prints 4,455 and 2,005, because it lists some words more than once. Only mastered words count (FSRS expects them to hold for three weeks), including the learner's own if the list has them.
- **B1 words wait for those up to A2.** One that is needed earlier can be asked for with + or by tapping it in a text. The card is marked `next` in `source`, which syncs already, so the database stays as it is.
- **Rada never suggests more than 30 new words a day**, since each one brings several reviews. If the exam date asks for more, it says so, and that the exam can be passed without every word.
- **A word marked as known is not counted as mastered** until it was remembered at its check. It starts with a stability of 20 days, just below the 21 that count. Nothing else in the database says so, and the review log notes `known` instead of a grade, so sync needs no change. At most 15 checks are planned for one day.
- **After a break, a day's portion** is five times the new words a day, at least 50, or the usual number of the last ten study days if that is higher. Up to one and a half portions are done in one go. In a simulation of breaks from 4 to 30 days, spreading the pile cost no more words than doing it at once, and the order made no clear difference; the ones closest to forgetting come first.
- **Rada only adds the words that are missing** when it opens, instead of trying all of them again.

- **A verb comes up in the drill once it was met in the deck**, so that the drill asks about the form and not about the word. Verbs with two right forms accept both; anything else can be marked as right by the learner.
- **Dictation marks spelling only.** Capitals and punctuation do not count. The offline voice says the second and third length alike, which only matters for *k*, *p*, *t* (*kapi*, *kappi*); the deck's words are basic forms, where that is rare, and **Mine was right too** is there for the rest. It comes into the plan once it was used, since it needs sound.
- **The weekly message** starts at 100 words met. It is suggested on a weekend first, then seven days after the last writing, on two days of each week: every day until done would push out all other practice. In the last 60 days the exam's own weekly letter takes over.
- **Sample answers open after half the words**, so they are compared with one's own text instead of copied. New tasks go at the end of their lists, because unfinished mock exams remember positions.

## Left to do

| What | Why it waits |
|---|---|
| Cloud speech-to-text for the phone away from home (M5) | Left out on purpose: another account, and your voice goes to another company. Add it if live conversation away from home is missed. |
| 2028 exam dates | Harno publishes them around the end of 2027 |
| Offline course copy (M4) | Parked: lowest value per hour |

## Needs a person

- A native speaker's look at `vocab.tsv`, `common.tsv`, `verbs.tsv`, `forms.tsv`, `speaking.json`, `listening.json`, `reading.json` and `missions.json` in `assets/seed/`, and at the tasks and sample answers in `lib/domain/writing_tasks.dart`. All but `forms.tsv`, which was compared with Vabamorf, went through Tartu's grammar check or a spelling check only.
- On real devices: a notification sound during a recording on Android, the speaking drill with a real voice and Whisper, the offline voice (download, sound, memory on an older phone), the course page keeps its login, microphone + Whisper, Claude replies, a full spoken exam, a phone paired with the Mac over Wi-Fi, the daily reminder (also after a restart), the menu bar and closing the window, sharing a postcard, the pause on the real course pages, choosing a file to import or to listen to, the exam reminders, sync against a real Supabase project.
