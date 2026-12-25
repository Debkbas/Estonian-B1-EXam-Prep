import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/app.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/dates.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/milestones.dart';
import 'package:rada/features/trail/milestones_card.dart';
import 'package:rada/services/day_status.dart';
import 'package:rada/theme/themes.dart';

import 'support/fonts.dart';
import 'support/helpers.dart';

class FakeBar implements StreakBar {
  Future<void> Function()? refresh;
  String? title;
  List<String> lines = [];
  @override
  set onRefresh(Future<void> Function() callback) => refresh = callback;
  @override
  Future<void> show(
      {required String title,
      required List<String> lines,
      required String open,
      required String quit,
      required bool keepAwake}) async {
    this.title = title;
    this.lines = lines;
  }

  @override
  Future<void> hide() async => title = null;
}

class FakeReminders implements Reminders {
  bool allow = false;
  List<Reminder> planned = [];
  @override
  Future<bool> allowed() async => allow;
  @override
  Future<void> plan(List<Reminder> reminders) async => planned = reminders;
}

final _shots = Platform.environment['RADA_SHOTS'];

void main() {
  setUpAll(loadFonts);
  late RadaDb db;
  late Repo repo;

  Future<void> start(WidgetTester tester, String lang) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = (await tester.runAsync(seededDb))!;
    repo = Repo(db);
    addTearDown(() => tester.runAsync(db.close));
    await tester.runAsync(() => repo.setSetting('ui_lang', lang));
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

  Widget framed(Widget child) =>
      RepaintBoundary(key: const Key('shot'), child: child);

  for (final lang in L10n.modes) {
    testWidgets('reminder: refused, allowed, goal met, off ($lang)',
        (tester) async {
      await start(tester, lang);
      final reminders = FakeReminders();
      await tester.pumpWidget(framed(
          RadaApp(db: db, syncConfigured: false, reminders: reminders)));
      await settle(tester);
      expect(reminders.planned, isEmpty); // off until switched on
      await tester.scrollUntilVisible(find.byType(MilestonesCard), 150,
          scrollable: find.byType(Scrollable).first);
      await shot(tester, 'day-$lang-home');
      await tester.drag(
          find.byType(Scrollable).first, const Offset(0, 2000));
      await settle(tester);

      await tester.tap(find.byIcon(Icons.settings_outlined));
      await settle(tester);
      await tester.tap(find.byType(Switch));
      await settle(tester);
      expect(find.byIcon(Icons.schedule), findsNothing);
      expect(
          find.textContaining(
              lang == 'et' ? 'Teavitused on keelatud' : 'are blocked'),
          findsOneWidget);
      expect(reminders.planned, isEmpty);

      reminders.allow = true;
      await tester.tap(find.byType(Switch));
      await settle(tester);
      expect(find.byIcon(Icons.schedule), findsOneWidget);
      expect(reminders.planned.length, inInclusiveRange(13, 14));
      expect(reminders.planned.last.text,
          contains(lang == 'et' ? 'sõna ootab' : 'words waiting'));
      await shot(tester, 'day-$lang-settings');
      await tester.binding.handlePopRoute(); // the phone's back button
      await settle(tester);

      // Two times 15 minutes: the goal of 25 is met.
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byIcon(Icons.add_circle_outline));
        await settle(tester);
      }
      expect(reminders.planned, hasLength(13));
      expect(dayOf(reminders.planned.first.at),
          addDays(dayOf(DateTime.now()), 1));

      await tester.tap(find.byIcon(Icons.settings_outlined));
      await settle(tester);
      await tester.tap(find.byType(Switch));
      await settle(tester);
      expect(reminders.planned, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('menu bar follows the day and can be switched off',
      (tester) async {
    await start(tester, 'en');
    final bar = FakeBar();
    await tester.pumpWidget(
        framed(RadaApp(db: db, syncConfigured: false, menuBar: bar)));
    await settle(tester);
    expect(bar.title, '0');
    expect(bar.lines, ['0 of 25 minutes today', '10 words waiting']);

    // Studied elsewhere and synced: opening the menu asks again.
    await tester.runAsync(() => repo.logActivity(30, 'course'));
    bar.refresh!();
    await settle(tester);
    expect(bar.title, '1');
    expect(bar.lines.first, '30 of 25 minutes today');

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);
    await shot(tester, 'day-mac-settings');
    await tester.tap(find.byType(Switch));
    await settle(tester);
    expect(bar.title, isNull);
    await tester.tap(find.byType(Switch));
    await settle(tester);
    expect(bar.title, '1');
    expect(tester.takeException(), isNull);
  });

  testWidgets('milestones and last week from the home screen', (tester) async {
    await start(tester, 'both');
    await tester.runAsync(() async {
      final monday = postcardMonday(DateTime.now());
      for (final (i, day) in [0, 1, 3, 4].indexed) {
        await db.into(db.activityLog).insert(ActivityLogCompanion.insert(
            id: 'a$i',
            date: addDays(monday, day),
            minutes: 30,
            kind: 'course'));
      }
      for (final c in (await vocabOf(db).session()).take(4)) {
        await db.into(db.reviewLog).insert(ReviewLogCompanion.insert(
            id: 'r${c.id}',
            vocabItemId: c.id,
            reviewedAt: addDays(monday, 1),
            rating: 'good'));
      }
    });
    await tester.pumpWidget(framed(RadaApp(db: db, syncConfigured: false)));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Postcard (Postkaart)'), 100,
        scrollable: find.byType(Scrollable).first);
    await settle(tester);
    expect(find.textContaining('120 min'), findsOneWidget);
    await shot(tester, 'day-card');
    await tester.ensureVisible(find.textContaining('Milestones'));
    await settle(tester);
    await tester.tap(find.textContaining('Milestones'));
    await settle(tester);
    expect(find.textContaining('A missed day'), findsOneWidget);
    await shot(tester, 'day-milestones');
    await tester.binding.handlePopRoute();
    await settle(tester);
    await tester.tap(find.text('Postcard (Postkaart)'));
    await settle(tester);
    expect(find.text('120'), findsOneWidget);
    expect(find.text('4'), findsWidgets);
    await shot(tester, 'day-postcard');
  });

  testWidgets('sharing hands over a picture; a failure is explained',
      (tester) async {
    await start(tester, 'en');
    (Uint8List, String)? shared;
    var fails = true;
    await tester.pumpWidget(MaterialApp(
      theme: vaikus.toThemeData(),
      home: PostcardScreen(
        card: Postcard(
            monday: DateTime(2026, 12, 14),
            minutes: 1350,
            streak: 112,
            newWords: 118),
        tokens: vaikus,
        l: const L10n('en'),
        share: (png, name) async {
          if (fails) throw Exception('no app');
          shared = (png, name);
        },
      ),
    ));
    await settle(tester);
    await tester.tap(find.text('Share'));
    await settle(tester);
    expect(find.textContaining('Could not share'), findsOneWidget);
    fails = false;
    await tester.tap(find.text('Share'));
    await settle(tester);
    expect(shared!.$2, 'rada-week-51.png');
    expect(shared!.$1.sublist(1, 4), 'PNG'.codeUnits);
    expect(find.textContaining('Could not share'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
