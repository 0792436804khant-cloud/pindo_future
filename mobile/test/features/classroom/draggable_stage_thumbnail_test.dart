import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/draggable_stage_thumbnail.dart';

void main() {
  Widget host({VoidCallback? onStageTap}) => MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 500,
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    key: const ValueKey('stage'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onStageTap,
                  ),
                ),
                const Positioned.fill(
                  child: DraggableStageThumbnail(child: ColoredBox(color: Colors.teal)),
                ),
              ],
            ),
          ),
        ),
      );

  testWidgets('starts bottom-right and can be dragged away', (tester) async {
    await tester.pumpWidget(host());
    final thumb = find.byKey(const ValueKey('stage_thumbnail'));
    expect(tester.getBottomRight(thumb), const Offset(800 - 14, 500 - 14));

    await tester.drag(thumb, const Offset(-500, -300));
    await tester.pump();
    expect(tester.getTopLeft(thumb).dx, lessThan(300));
  });

  testWidgets('shrinks to a dot and comes back', (tester) async {
    await tester.pumpWidget(host());
    final thumb = find.byKey(const ValueKey('stage_thumbnail'));
    await tester.tap(find.byKey(const ValueKey('stage_thumbnail_minimize')));
    await tester.pump();
    expect(tester.getSize(thumb), const Size(40, 40));

    await tester.tap(thumb);
    await tester.pump();
    expect(tester.getSize(thumb), const Size(140, 98));
  });

  testWidgets('the rest of the stage still receives touches', (tester) async {
    var taps = 0;
    await tester.pumpWidget(host(onStageTap: () => taps++));
    await tester.tapAt(const Offset(100, 100));
    expect(taps, 1);
  });
}
