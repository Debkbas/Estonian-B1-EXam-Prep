import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/app.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/answer_keys.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/study_clock.dart';
import 'package:rada/features/course/course_webview_screen.dart';
import 'package:rada/features/speech/speech_config.dart';
import 'package:rada/features/speech/write_tab.dart';
import 'package:rada/features/vault/mock_run_screen.dart';
import 'package:rada/features/vault/mock_task.dart';
import 'package:rada/services/asset_service.dart';
import 'package:rada/services/export_service.dart';
import 'package:rada/theme/themes.dart';

import 'support/fonts.dart';
import 'support/helpers.dart';

class FakeAssets extends AssetService {
  FakeAssets(super.db);
  bool offline = true;
  int discarded = 0;
  @override
  Future<String> ensureDownloaded(ExamAsset asset) async =>
      offline ? throw Exception('offline') : '/tmp/x.mp3';
  @override
  Future<void> discard(String path) async => discarded++;
}

class FakeFiles implements DataFiles {
  String? next;
  final List<String> saved = [];
  @override
  Future<SoundFile?> pickSound() async => null;
  @override
  Future<String?> pick() async => next;
  @override
  Future<String> save(String json) async {
    saved.add(json);
    return 'backup.json';
  }
}

final _shots = Platform.environment['RADA_SHOTS'];

void main() {
  setUpAll(loadFonts);
  late RadaDb db;

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = (await tester.runAsync(seededDb))!;
    addTearDown(() => tester.runAsync(db.close));
  }

  Future<void> shot(WidgetTester tester, String name) async {
    expect(tester.takeException(), isNull, reason: name);
    if (_shots == null) return;
    final box = tester
        .renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
    await tester.runAsync(() async {
      final png = await (await box.toImage())
          .toByteData(format: ui.ImageByteFormat.png);
      await File('$_shots/$name.png').writeAsBytes(png!.buffer.asUint8List());
    });
  }

  Widget app(Widget home) => RepaintBoundary(
      key: const Key('shot'),
      child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: vaikus.toThemeData(),
          home: home));

  testWidgets('course: a note while paused, and the right seconds at the end',
      (tester) async {
    await start(tester);
    var now = DateTime(2026, 12, 24, 12);
    int? seconds;
    await tester.pumpWidget(app(Builder(
      builder: (context) => TextButton(
        child: const Text('go'),
        onPressed: () async => seconds =
            await Navigator.of(context).push<int>(MaterialPageRoute(
                builder: (_) => StudyTimeScreen(
                      title: 'Keeleklikk',
                      l: const L10n('both'),
                      clock: StudyClock(() => now),
                      builder: (_) => const Center(child: Text('page')),
                    ))),
      ),
    )));
    await tester.tap(find.text('go'));
    await settle(tester);
    now = now.add(const Duration(minutes: 5));
    await tester.tap(find.text('page'));
    now = now.add(const Duration(minutes: 40));
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('Study time paused'), findsOneWidget);
    await shot(tester, 'time-paused');
    await tester.tap(find.text('page'));
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('Study time paused'), findsNothing);
    now = now.add(const Duration(minutes: 2));
    await tester.pageBack();
    await settle(tester);
    expect(seconds, 7 * 60);
  });

  testWidgets('listening: no clock and no result without the recording',
      (tester) async {
    await start(tester);
    final all = (await tester.runAsync(Repo(db).examAssets))!;
    ExamAsset asset(String id) => all.firstWhere((a) => a.id == id);
    final assets = FakeAssets(db);
    late void Function(bool) loaded;
    await tester.pumpWidget(app(MockRunScreen(
      repo: Repo(db),
      assets: assets,
      tokens: vaikus,
      l: const L10n('both'),
      title: 'Kuulamine 1',
      section: 'kuulamine',
      tasks: [
        MockTask(
            sheet: asset('asset-k1'),
            audio: asset('asset-k1a'),
            key: const SampleKey(1, ['a', 'b', 'c', 'a', 'b', 'c', 'a']))
      ],
      player: (_, onLoaded) {
        loaded = onLoaded;
        return const Text('player');
      },
    )));
    await settle(tester);
    expect(find.text('08:00'), findsOneWidget);
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    await shot(tester, 'time-mock');
    await tester.scrollUntilVisible(find.textContaining('Submit'), 100,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.textContaining('Submit'));
    await settle(tester);
    expect((await tester.runAsync(Repo(db).mockHistory))!, isEmpty);

    await tester.scrollUntilVisible(
        find.textContaining('Try again'), -100,
        scrollable: find.byType(Scrollable).first);
    assets.offline = false;
    await tester.tap(find.textContaining('Try again'));
    await settle(tester);
    loaded(false); // a download that is not a sound file
    await settle(tester);
    expect(assets.discarded, 1);
    await tester.tap(find.textContaining('Try again'));
    await settle(tester);
    loaded(true);
    await settle(tester);
    await tester.scrollUntilVisible(find.textContaining('Submit'), 100,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.textContaining('Submit'));
    await settle(tester);
    expect((await tester.runAsync(Repo(db).mockHistory))!, hasLength(1));
  });

  testWidgets('letter: the optional clock fits and can be stopped',
      (tester) async {
    await start(tester);
    final config =
        (await tester.runAsync(() => SpeechConfig.load(Repo(db))))!;
    await tester.pumpWidget(app(Scaffold(
        body: WriteTab(
            repo: Repo(db),
            tokens: vaikus,
            l: const L10n('both'),
            config: config))));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Tere ' * 100);
    await settle(tester);
    await shot(tester, 'time-letter-off');
    await tester.tap(find.text('20 min'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining(RegExp(r'^(20:00|19:5\d)$')), findsOneWidget);
    await shot(tester, 'time-letter');
    await tester.tap(find.byIcon(Icons.timer_off_outlined));
    await settle(tester);
    expect(find.text('20 min'), findsOneWidget);
  });

  testWidgets('import from settings: preview, backup, new data on screen',
      (tester) async {
    await start(tester);
    final files = FakeFiles();
    files.next = await tester.runAsync(() async {
      final other = await seededDb();
      final repo = Repo(other);
      await repo.logActivity(15, 'course');
      await repo.setChapterDone('kk-01', true);
      await repo.setSetting('goal_minutes', '40');
      await repo.setSetting('ui_lang', 'both');
      final json = await exportJson(other);
      await other.close();
      return json;
    });
    await tester.pumpWidget(RepaintBoundary(
        key: const Key('shot'),
        child: RadaApp(db: db, syncConfigured: false, files: files)));
    await settle(tester);

    Future<void> open() async {
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await settle(tester);
      await tester.ensureVisible(find.textContaining('Import my data'));
      await settle(tester);
      await tester.tap(find.textContaining('Import my data'));
      await settle(tester);
    }

    await open();
    expect(find.textContaining('2 new entries'), findsOneWidget);
    await shot(tester, 'time-import');
    await tester.tap(find.text('Import (Impordi)'));
    await settle(tester);
    expect(files.saved, hasLength(1));
    expect(find.textContaining('(15/40)'), findsOneWidget);
    expect(find.text('1/29'), findsWidgets);
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);

    await open(); // the same file again
    expect(find.textContaining('already have everything'), findsOneWidget);
    await tester.tap(find.text('Close (Sulge)'));
    await settle(tester);
    files.next = 'not json';
    await open();
    expect(find.textContaining('not a Rada export'), findsOneWidget);
    await tester.tap(find.text('Close (Sulge)'));
    await settle(tester);
    files.next = null; // changed their mind
    await open();
    expect(find.byType(AlertDialog), findsNothing);
    expect(files.saved, hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
