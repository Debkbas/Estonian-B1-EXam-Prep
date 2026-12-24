# Rada — status, 24 Dec 2026 (v0.4.0)

Passes refer to `REVIEW-2026-11.md` §6.

## Done

- **Pass A, B** (Nov): broken-build fixes, committed native projects, stable Android signing.
- **Pass C — learning engine**: FSRS word deck (373 starter words by chapter), review screen, tutor corrections → cards, third quest item, readiness card.
- **Pass D — sync and export**: words, review history and writing practice now sync; auto-sync on launch, on return to the app and after each activity; more than 1000 rows per table; JSON export.
- **M1 leftovers**: real chapter titles and a direct link per chapter, from the public course maps.

- **M3 — speaking exam**: fourth tab in the speech studio. Both official tasks, timed (7 and 5 min), with an examiner and a second candidate, then a report with recordings, transcript, comments and corrections → cards.

- **M5 — speech on Android** through the Mac: pair once with a code, then pronunciation, voice conversation and the spoken exam use the Mac's Whisper (and LM Studio). Exams recorded away from home can be turned into text later.

### Found and fixed along the way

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
- **Phones reach the Mac through Rada, not Whisper directly.** Whisper has no password. Rada's switch is off by default, a code pairs one phone, and the Mac stores only a hash of its key. The traffic is not encrypted, so it is meant for a home network. The phone finds the Mac by UDP broadcast (port 8787) instead of mDNS, which needs no extra plugin; typing the address is the fallback.

## Left to do

| What | Why it waits |
|---|---|
| Real 2027 exam dates and registration deadlines (Pass E) | Harno publishes them from 1 Jan 2027. Until then the stored deadline is a guess and is not shown. |
| Exam phase at T−60, go/no-go advice, full four-section mock (M6) | Needs the dates above |
| Cloud speech-to-text for the phone away from home (M5) | Left out on purpose: another account, and your voice goes to another company. Add it if live conversation away from home is missed. |
| Reminders, menu-bar streak, badges, weekly postcard (M5) | Not started |
| Anthropic key in the system keychain (P2) | Not started; it is in the app database, and left out of exports |
| Idle cut-off for course time, mock time limits per section (P2) | Not started |
| Import of an export file | Not started; sync covers moving between devices |
| Move to the `material_ui` package | Flutter 3.50 deprecates the built-in one; the notice is silenced for now because it fails CI |
| Offline course copy (M4) | Parked: lowest value per hour |

## Needs a person

- A native speaker's look at `assets/seed/vocab.tsv` and `assets/seed/speaking.json`.
- On real devices: the course page keeps its login, microphone + Whisper, Claude replies, a full spoken exam, a phone paired with the Mac over Wi-Fi, sync against a real Supabase project.
