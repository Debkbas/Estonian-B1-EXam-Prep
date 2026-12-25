import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lets real database work finish, then draws the result.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// Waits for something that has to load first, like the whole word list, which
/// takes longer on a busy computer. At most about 10 seconds.
Future<void> settleUntil(WidgetTester tester, Finder what) async {
  for (var i = 0; i < 80 && what.evaluate().isEmpty; i++) {
    await settle(tester);
  }
}

/// Real fonts, so text is as wide in tests as on a device.
Future<void> loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  final dir = '$root/bin/cache/artifacts/material_fonts';
  const text = ['Roboto-Regular', 'Roboto-Medium', 'Roboto-Bold'];
  for (final (family, files) in [
    ('Roboto', text),
    ('.AppleSystemUIFont', text), // what the app theme asks for
    ('MaterialIcons', ['MaterialIcons-Regular']),
  ]) {
    final loader = FontLoader(family);
    for (final f in files) {
      final file = [File('$dir/$f.ttf'), File('$dir/$f.otf')]
          .firstWhere((f) => f.existsSync());
      loader.addFont(file.readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  }
}
