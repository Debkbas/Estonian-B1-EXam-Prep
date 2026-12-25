import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/answer_keys.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/features/vault/mock_run_screen.dart';
import 'package:rada/features/vault/mock_task.dart';
import 'package:rada/theme/themes.dart';

import 'support/fonts.dart';
import 'support/helpers.dart';
import 'time_journey_test.dart' show FakeAssets;

void main() {
  setUpAll(loadFonts);

  testWidgets('a recording can be heard again once it has ended',
      (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    final empty = Directory.systemTemp.createTempSync('rada_test');
    addTearDown(() => empty.deleteSync(recursive: true));
    messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => empty.path);
    messenger.setMockMethodCallHandler(
        const MethodChannel('com.ryanheise.audio_session'), (_) async => null);
    late String events;
    Future<void> event(int state, int position) =>
        messenger.handlePlatformMessage(
            events,
            const StandardMethodCodec().encodeSuccessEnvelope({
              'processingState': state,
              'updateTime': DateTime.now().millisecondsSinceEpoch,
              'updatePosition': position,
              'bufferedPosition': 0,
              'duration': 60000000,
              'currentIndex': 0,
            }),
            (_) {});
    messenger.setMockMethodCallHandler(
        const MethodChannel('com.ryanheise.just_audio.methods'), (c) async {
      if (c.method != 'init') return <String, Object?>{};
      final id = (c.arguments as Map)['id'];
      events = 'com.ryanheise.just_audio.events.$id';
      for (final n in ['events', 'data']) {
        messenger.setMockMethodCallHandler(
            MethodChannel('com.ryanheise.just_audio.$n.$id'),
            (_) async => null);
      }
      messenger.setMockMethodCallHandler(
          MethodChannel('com.ryanheise.just_audio.methods.$id'), (c) async {
        calls.add(c.method);
        if (c.method == 'load') {
          await event(3, 0);
          return {'duration': 60000000};
        }
        return <String, Object?>{};
      });
      return null;
    });

    final db = (await tester.runAsync(seededDb))!;
    addTearDown(() => tester.runAsync(db.close));
    final assets = (await tester.runAsync(Repo(db).examAssets))!;
    await tester.pumpWidget(MaterialApp(
        theme: vaikus.toThemeData(),
        home: MockRunScreen(
            repo: Repo(db),
            assets: FakeAssets(db)..offline = false,
            tokens: vaikus,
            l: const L10n('en'),
            title: 'Listening',
            section: 'kuulamine',
            tasks: [
              MockTask(
                  sheet: assets.first,
                  audio: assets.firstWhere((a) => a.id == 'asset-k1a'),
                  key: const SampleKey(1, ['a']))
            ])));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.play_circle_fill));
    await settle(tester);
    expect(calls, contains('play'));
    expect(find.byIcon(Icons.pause_circle_filled), findsOneWidget);

    await event(4, 60000000); // the end
    await settle(tester);
    expect(find.byIcon(Icons.play_circle_fill), findsOneWidget);
    expect(find.byTooltip('Play'), findsOneWidget);
    calls.clear();
    await tester.tap(find.byIcon(Icons.play_circle_fill));
    await settle(tester);
    expect(calls.where((c) => c == 'seek' || c == 'play'), ['seek', 'play']);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });
}
