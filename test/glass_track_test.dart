import 'package:PiliPlus/common/widgets/floating_navigation_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('tap and drag share one lens, crossing tabs defers navigation', (
    tester,
  ) async {
    final calls = <int>[];
    int active = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (context, update) => FloatingNavigationBar(
                selectedIndex: active,
                onDestinationSelected: (i) {
                  calls.add(i);
                  update(() => active = i);
                },
                destinations: [
                  for (final label in ['首页', '动态', '我的'])
                    FloatingNavigationDestination(
                      label: label,
                      icon: const Icon(Icons.star),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final lens = find.byKey(const ValueKey('glass-lens'));
    final start = tester.getCenter(lens);
    final drag = await tester.startGesture(start);
    await drag.moveBy(const Offset(33, 0));
    await tester.pump();
    await drag.moveBy(const Offset(50, 0));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getCenter(lens).dx, greaterThan(start.dx + 40));
    expect(calls, isEmpty);
    await drag.moveBy(const Offset(95, 0));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(calls, [2]);
    final last = tester.getCenter(lens);
    final back = await tester.startGesture(last);
    await back.moveBy(const Offset(-40, 0));
    await back.moveBy(const Offset(-95, 0));
    await tester.pump();
    await back.cancel();
    await tester.pumpAndSettle();
    expect(tester.getCenter(lens), last);
    expect(calls, [2]);
    await tester.dragFrom(last, const Offset(-31, 0));
    await tester.pumpAndSettle();
    expect(calls, [2]);
    expect(tester.getCenter(lens), last);
    await tester.tapAt(start);
    await tester.pumpAndSettle();
    expect(calls, [2, 0]);
    expect(tester.getCenter(lens), start);
  });
}
