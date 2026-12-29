import 'package:PiliPlus/pages/skins/view.dart';
import 'package:PiliPlus/pages/skins/store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('open installed skin preview, toggle a part and back out', (
    tester,
  ) async {
    final s = InstalledSkin(
      '1',
      '云朵',
      {},
      {'bar': 0xff336699, 'top': 0xff112233},
      {'bar', 'top'},
    );
    skins.items = [s];
    skins.current = s;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: InkRipple.splashFactory),
        home: const SkinsPage(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('云朵'), findsOneWidget);
    await tester.tap(find.text('预览与部件设置'));
    await tester.pumpAndSettle();
    expect(find.text('保存并启用'), findsOneWidget);
    await tester.tap(find.text('首页顶图'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(skins.current!.enabled, {'top', 'bar'});
    expect(find.text('在线装扮'), findsOneWidget);
  });
}
