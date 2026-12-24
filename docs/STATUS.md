# Rada — status, 24 Dec 2026 (v0.6.0)

Passes refer to `REVIEW-2026-11.md` §6.

## Done

- **Pass A, B** (Nov): broken-build fixes, committed native projects, stable Android signing.
- **Pass C — learning engine**: FSRS word deck (373 starter words by chapter), review screen, tutor corrections → cards, third quest item, readiness card.
- **Pass D — sync and export**: words, review history and writing practice now sync; auto-sync on launch, on return to the app and after each activity; more than 1000 rows per table; JSON export.
- **M1 leftovers**: real chapter titles and a direct link per chapter, from the public course maps.

- **M3 — speaking exam**: fourth tab in the speech studio. Both official tasks, timed (7 and 5 min), with an examiner and a second candidate, then a report with recordings, transcript, comments and corrections → cards.

- **M5 — speech on Android** through the Mac: pair once with a code, then pronunciation, voice conversation and the spoken exam use the Mac's Whisper (and LM Studio). Exams recorded away from home can be turned into text later.

- **M5 — reminder, menu bar, milestones, postcard**: one optional message a day on the phone; the streak in the Mac's menu bar, where Rada keeps running after its window is closed; five milestones for real events; last week as a picture to share.
- **Keys in secure storage on the phone** (P2): the Claude key and the Mac pairing key moved out of the database, which Android may back up.

- **Honest study time and exam times** (P2): course and letter time pauses after 10 quiet minutes; limits per practice task follow the official section times; an optional 20-minute clock for letters.
- **Import of an export file**: preview, backup, then the newer version of each entry wins.

### Found and fixed along the way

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
- **Phones reach the Mac through Rada, not Whisper directly.** Whisper has no password. Rada's switch is off by default, a code pairs one phone, and the Mac stores only a hash of its key. The traffic is not encrypted, so it is meant for a home network. The phone finds the Mac by UDP broadcast (port 8787) instead of mDNS, which needs no extra plugin; typing the address is the fallback.
- **Reminders are planned two weeks ahead, one by one**, each time Rada opens or closes. That way today's can be dropped once the goal is met, and they stop by themselves if Rada is not opened. The phone only knows about study on the Mac after a sync. Android may deliver them some minutes late.
- **Milestones are worked out from the synced logs**, so past achievements count and all devices agree. A conversation means five replies in one day; a speaking exam counts when its last part was reached. "Exam registered" waits for the 2027 dates.
- **The Mac keeps its keys in the database.** Without an Apple developer signature, macOS sees every update as a different app: in a test, the updated app was refused its own keychain entry, so it would mean entering the login password after each update. Revisit if Rada is ever signed. If a phone's secure storage fails, the key stays in the database rather than being lost.
- **Android's backup leaves out app preferences** (sign-ins, encrypted keys). After moving to a new phone, enter the Claude key and pair with the Mac again.
- **Study time stops after 10 minutes without a tap, scroll, key press or sound**, and those minutes are dropped. With the app hidden, only sound counts. Someone who reads one page for longer than 10 minutes without touching it loses that stretch.
- **Limits per task are our split.** Harno publishes 50 min for reading (33 questions) and 30–35 min for listening (30 questions); we share them out by question. The letter gets 20 of the 35 writing minutes, by points.
- **Import takes no addresses, keys or pairings from a file**, even an edited one, and takes settings only on a device without study of its own.
- **Material comes from the `material_ui` package** (moved 24 Dec 2026), not from Flutter itself. New files import `package:material_ui/material_ui.dart`; deprecation notices fail CI again.

## Left to do

| What | Why it waits |
|---|---|
| Real 2027 exam dates and registration deadlines (Pass E) | Harno publishes them from 1 Jan 2027. Until then the stored deadline is a guess and is not shown. |
| Exam phase at T−60, go/no-go advice, full four-section mock (M6) | Needs the dates above |
| Cloud speech-to-text for the phone away from home (M5) | Left out on purpose: another account, and your voice goes to another company. Add it if live conversation away from home is missed. |
| "Exam registered" milestone | Needs the dates above |
| Offline course copy (M4) | Parked: lowest value per hour |

## Needs a person

- A native speaker's look at `assets/seed/vocab.tsv` and `assets/seed/speaking.json`.
- On real devices: the course page keeps its login, microphone + Whisper, Claude replies, a full spoken exam, a phone paired with the Mac over Wi-Fi, the daily reminder (also after a restart), the menu bar and closing the window, sharing a postcard, the pause on the real course pages, choosing a file to import, sync against a real Supabase project.
