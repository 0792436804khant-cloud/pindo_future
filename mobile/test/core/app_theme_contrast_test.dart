import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/core/theme/app_theme.dart';

/// Contrast ratio between two colours (WCAG): 4.5 or more reads well.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  // The screens are drawn dark: Flutter's own parts must not come out white on white, or navy on
  // a dark page, as they did on the light theme.
  final theme = AppTheme.darkTheme;
  const page = AppTheme.darkScaffold;

  test('the base theme is dark', () {
    expect(theme.brightness, Brightness.dark);
    expect(theme.colorScheme.brightness, Brightness.dark);
  });

  test('chips are see-through dark with white text', () {
    final chips = theme.chipTheme;
    expect(chips.labelStyle?.color, Colors.white);
    final fill = Color.alphaBlend(chips.backgroundColor!, page);
    expect(_contrast(chips.labelStyle!.color!, fill), greaterThan(4.5));
    final selected = Color.alphaBlend(chips.selectedColor!, page);
    expect(_contrast(Colors.white, selected), greaterThan(4.5));
  });

  test('text buttons, filled buttons, dialogs and menus read well', () {
    final s = theme.colorScheme;
    expect(_contrast(s.primary, page), greaterThan(4.5), reason: 'text buttons on the page');
    expect(_contrast(s.onPrimary, s.primary), greaterThan(4.5), reason: 'filled buttons');
    expect(_contrast(s.onSurface, AppTheme.darkPanel), greaterThan(4.5), reason: 'dialogs and sheets');
    expect(_contrast(s.onSurface, AppTheme.darkRaised), greaterThan(4.5), reason: 'menus and cards');
    expect(_contrast(Colors.white, theme.snackBarTheme.backgroundColor!), greaterThan(4.5));
  });

  testWidgets('a chip on a dark screen draws white text on a dark fill', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: Scaffold(body: Center(child: ActionChip(label: const Text('2 ساعة'), onPressed: () {}))),
    ));
    final text = tester.widget<DefaultTextStyle>(
        find.ancestor(of: find.text('2 ساعة'), matching: find.byType(DefaultTextStyle)).first);
    expect(text.style.color, Colors.white);
  });
}
