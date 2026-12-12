import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/core/theme/app_theme.dart';

void main() {
  test('the Arabic font is bundled and registered', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final manifest = await rootBundle.loadString('FontManifest.json');
    for (final family in AppTheme.arabicFontFallback) {
      expect(manifest, contains(family));
    }
  });

  testWidgets('text and buttons fall back to the bundled Arabic font', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: Column(children: [
          const Text('نص'),
          ElevatedButton(onPressed: () {}, child: const Text('زر')),
        ]),
      ),
    ));
    for (final label in ['نص', 'زر']) {
      final text = tester.widget<RichText>(
        find.descendant(of: find.text(label), matching: find.byType(RichText)),
      );
      expect(text.text.style?.fontFamilyFallback, AppTheme.arabicFontFallback, reason: label);
    }
  });

  // The theme pads elevated buttons by 14px above and below, which leaves too little room for
  // Arabic text once a fixed height is imposed: the label is cut in half.
  test('every fixed-height elevated button sets its own padding', () {
    final fixedHeight = RegExp(r'height: (\d+)(?:\.0)?,\s*child: ElevatedButton');
    final offenders = <String>[];
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      for (final match in fixedHeight.allMatches(source)) {
        if (int.parse(match[1]!) > 56) continue;
        final start = source.indexOf('(', match.end);
        var depth = 0, end = start;
        do {
          if (source[end] == '(') depth++;
          if (source[end] == ')') depth--;
          end++;
        } while (depth > 0);
        if (!source.substring(start, end).contains('padding:')) {
          offenders.add('${file.path}:${source.substring(0, match.start).split('\n').length}');
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
