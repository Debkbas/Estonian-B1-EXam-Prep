# Rada — Estonian 0→B1 companion

Personal study app (Android + macOS). Spec: `docs/estonian-b1-app-spec.md`. Status and what is left: `docs/STATUS.md` (background: `docs/REVIEW-2026-11.md`).

## Install

Builds are produced by CI and published to git branches:
`dist-macos` → `Rada.dmg` · `dist-android` → `rada.apk`.

- macOS 12 or later: quit Rada if it is running, open the .dmg and drag the app to Applications. The app is not signed with an Apple developer account, so macOS blocks the first launch: try to open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. (On macOS 14 and older, right-click → Open also works.)
- Android: sideload the .apk (allow unknown sources).

## In-app setup (no build-time config)

Everything the app needs is entered in-app — there is no `.env`:

- **Settings (gear)** → Supabase URL + publishable key for sync (create a free project, run `supabase/schema.sql` in its SQL editor first). Theme, daily goal, app language, exam date.
- **Speech studio → voice settings** → Anthropic API key + model (cloud) or LM Studio URL (local), Whisper server URL, TTS voice.

**After updating from 0.1:** if you use sync, run `supabase/schema.sql` again in the SQL editor (it only adds what is missing). Until then the new word tables are skipped and the app says so.

**After updating from 0.10.1 or earlier:** update Rada on every device and run `supabase/schema.sql` again. Then an edited or removed word stays that way when you review it on another device that has not synced yet, and the review counts too. Until then words sync as before: the later change to a word replaces the whole word.

### Words

The deck has 4,360 words. 373 of them follow the 29 course chapters: a chapter's words open when you reach it. The others are the rest of the official list up to level B1: first the 1,647 up to A2, then 2,340 more, each group with the most frequent first. They fill what is left of the day's ten new words (adjustable). The Words screen says when you will have met them all at that pace, and how many a day your exam date asks for. If you add or tap a word that Rada has already, you can ask for it to come next. **Mark words you know already** goes through the coming words one tap each: known ones take no place among the day's new words and come back once, weeks later, to be checked. After a break, waiting reviews are spread over several days, and new words pause until you have caught up. Reviews are scheduled with FSRS. In the speech studio, tap the list icon next to a correction to turn it into a "fix this sentence" card.

The deck is `vocab.tsv` (course) and `common.tsv` (common words) in `assets/seed`, one tab-separated line per word. Translations and sentences were written by AI for this app and went through automatic checks, but no native speaker has proofread them; any card can be edited in the app.

The Words bar on the home screen counts the words you have mastered against the official B1 list of 4,338 different words, with a line at A2 (1,937).

Word list: Jelena Kallas and Kristina Koppel, *Eesti keele A1-, A2- ja B1-taseme sõnavara loend*, © [Eesti Keele Instituut](https://arhiiv.eki.ee/litsents/) 2018, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Changed: Rada uses only the words, each once, at the lowest level that lists it.

Mac keys while reviewing: space shows the answer, 1–4 grade it, Z undoes, S speaks.

### Your exam

Tap the exam date at the top of the home screen. Rada lists the official 2027 B1 dates with their registration deadlines and consultations; any other date works too. From a month before registration opens, a card on the home screen tells you what to do, and an Android phone also gets a few reminders. On the Mac the deadline is in the menu bar.

In the last 60 days the card becomes a weekly plan, with advice on whether this date is right for you. The advice uses your listening and reading results only.

### Full mock exam

**Exam vault → Full mock exam**: writing, listening, reading and speaking with the official times, about 2 hours and 15 minutes. You can stop between parts and go on another day. There are two official papers, Harno's booklet and the set of sample tasks, and both come with their answer keys.

If a recording cannot be loaded, download it from [Harno's page](https://harno.ee/eesti-keele-tasemeeksamid) in your browser and choose **Use my own file**.

### Grammar check and translation

These use the University of Tartu's free services, without a key. Your text is sent to `api.tartunlp.ai`.

- **Speech studio → Write → Check grammar** corrects a text sentence by sentence.
- Tap a word in the tutor's replies, exam reports, drills and example sentences to see its sentence in English and add the word to your deck. In written feedback, select text and choose **Translate**.

### Practice

A card on the home screen leads to seven kinds of practice.

- **My mistakes** collects every correction from your letters, grammar checks, conversations, rehearsals and speaking exams, sorted by kind (after a number, word order, -ma or -da…). Up to ten short drills a day come from your own sentences. A right answer comes back after 1, 3, 7, 16 and 35 days. If a correction was wrong, remove it with one tap.
- **Listening** has twelve built-in exercises, and your own model (Claude or LM Studio) writes as many new ones as you like. As in the exam, you read the questions, hear the text twice and answer; then you can read it, tap words and replay single lines.
- **Reading** works the same way: twelve built-in texts (notices, emails, adverts, articles) and new ones from your own model. You can tap words once you have checked your answers.
- **Word forms** asks for *raamatu, raamatut* or *lugeda, loen, lugesin*, for words you have met in your deck; 3,761 of them have forms. What you get right comes back later and later. The forms are also on the back of each card.
- **Verbs and cases** asks which form a verb needs: *Ma helistan ___ (ema)* → *emale*. There are 159 verbs, each with one sentence; a verb comes up once you have met it in your deck. After each answer Rada names the question and the case, and missed ones come back the next day.
- **Type what you hear** says a word or a short sentence from your deck, and you write it down. The letters you missed are marked, such as õ for ö or a single for a double letter. It works offline once the offline voice is there.
- **Missions** are things to do in Estonian outside the app, such as a pharmacy visit or a call to the doctor. Learn the phrases, rehearse with your model in the other role, do it for real, and note how it went. What you could not say is translated and goes into your deck. You can add a situation of your own.

### Today's plan

The card at the top of the home screen has your words, two or three things that fit your daily minutes, and the next chapter. It picks what you have left longest: mistakes, sentences to say, word forms, verbs, dictation, or listening or reading, whichever is weaker. Once you have met 100 words, it also suggests a short message to write, about once a week. In the last 60 days, a letter and a speaking exam come first until this week's are done.

### Writing

**Speech studio → Write** has 16 messages (about 50 words) and 16 letters (about 100 words), the two kinds of text in the exam, with an optional clock. Each has a few useful phrases, and a sample answer that opens once you have written about half of the text yourself.

### Reading aloud

**Speech studio → Pronounce** gives you sentences to say, and Whisper writes down what it understood. The sentences come from your own corrections, mission phrases, listening texts you have answered, and everyday life. One that was not understood comes back after a few others, the next day, and three days later.

**Often misheard** lists sounds that keep being written as others, such as õ as o, with a button to practise sentences that have them. This is what a speech recogniser hears, not a teacher's judgement.

### Progress

**Exam readiness → Progress** shows the last 12 weeks or the last year: mock results against the 60 and 45 lines, words you know, how clearly you speak, mistakes you fixed, and study time by kind. Tap a week to see it in every chart. It uses what Rada has logged since you started.

### Offline voice

**Speech studio → voice settings → Get the offline voice** (77 MB, once per device). Rada then speaks at once and without internet, with two women and two men. Until then it uses the University of Tartu's online service, which can be slow or not answer.

The voice is [Piper's](https://huggingface.co/rhasspy/piper-voices) Estonian one, trained on the Speech corpus of Estonian news sentences (University of Tartu, CC BY). It runs in [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) with [eSpeak NG](https://github.com/espeak-ng/espeak-ng) (GPL v3).

### Speaking exam

**Speech studio → Exam** runs both official B1 speaking tasks against the clock, about 15 minutes. Speak or type. With Whisper and a model running, the other candidate reacts to you and you get comments and corrections at the end; without them your answers are recorded for you to hear again. There is no score: Harno does not publish how the points are split.

### Speech on your phone

Your Mac does the listening. With Whisper and Rada running on the Mac:

1. Mac: **Speech studio → voice settings → Let my phone use this Mac**. A 6-digit code appears.
2. Phone, on the same Wi-Fi: **Speech studio → voice settings → Pair with a Mac**, and type the code.

Paired before 0.11? Update Rada on both devices, then pair once more.

The Mac must stay awake with Rada running; with the streak in the menu bar you can close its window. If the phone does not find it, type the address shown under the code; guest networks often keep devices apart. Sound is not encrypted on the way, so use it at home, not on public Wi-Fi. Away from home the speaking exam still records, and **Turn into text** in its report catches up later.

### Reminder and streak

- **Phone:** Settings → Daily reminder. One message at the time you choose, none once you have met your goal, and silence after two weeks away.
- **Mac:** the flame in the menu bar shows your streak. Closing the window leaves Rada running there; quit from its menu or with ⌘Q. Settings → Streak in the menu bar turns this off.

### Your data

**Settings → Export my data** saves everything you created as JSON (Downloads on the Mac, the app's folder on Android, or copy it). Keys and the sync address are left out.

**Settings → Import my data** reads such a file: it shows what would change, saves a backup, then adds what is missing and keeps the newer version of everything else. Enter keys again on a new device.

### Whisper server (pronunciation / voice input)

```bash
brew install whisper-cpp
whisper-server -m <model.bin> --port 8090 --language et
```

For Estonian, use TalTech's own model (1.6 GB, ready to use):

```bash
curl -L -o ggml-model.bin https://huggingface.co/TalTechNLP/whisper-large-v3-turbo-et-verbatim-2604/resolve/main/ggml/ggml-model.bin
```

## Developing locally

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run -d macos   # or an Android device
TZ=Europe/Tallinn flutter test   # this time zone also exercises the clock-change tests
```

Native folders (`android/`, `macos/`) are committed. Android release builds are signed with the committed dev keystore (`android/rada-dev.jks`, which CI installs as the debug keystore) so updates install over previous versions — this is a personal app; never reuse that key for anything distributed.

## CI

- Every push: `flutter analyze` + tests (Linux). Log published to `ci-logs` branch.
- Push to `main` or manual dispatch: macOS .dmg and Android .apk → `dist-*` branches.
