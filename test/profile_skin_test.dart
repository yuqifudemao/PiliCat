import 'dart:convert';

import 'package:PiliPlus/pages/mine/widgets/profile_skin.dart';
import 'package:PiliPlus/pages/skins/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('profile style requires a matching, enabled asset', () {
    final original = skins.current;
    addTearDown(() => skins.current = original);
    skins.current = null;
    expect(activeProfileSkin, isNull);
    final skin = InstalledSkin('1', '海', {'bar'}, {}, {'profile'});
    skins.current = skin;
    expect(activeProfileSkin, isNull);
    skin.keys.add('profile');
    expect(activeProfileSkin, same(skin));
    skin.enabled.clear();
    expect(activeProfileSkin, isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('profile artwork, legibility and shortcuts in $brightness', (
      tester,
    ) async {
      int called = 0;
      final image = MemoryImage(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: brightness,
            splashFactory: InkRipple.splashFactory,
          ),
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: SingleChildScrollView(
                child: SizedBox(
                  width: 320,
                  child: Column(
                    children: [
                      ProfileCover(image: image, child: const Text('个人资料')),
                      ProfileShortcuts(
                        actions: [
                          for (final title in ['离线缓存', '观看记录', '我的订阅', '稍后再看'])
                            (
                              icon: Icons.history,
                              title: title,
                              onTap: () {
                                if (title == '观看记录') called++;
                              },
                            ),
                        ],
                      ),
                      ProfilePanel(
                        child: ProfileShelf(
                          decorated: true,
                          itemCount: 3,
                          itemBuilder: (_, i) =>
                              ColoredBox(key: ValueKey(i), color: Colors.blue),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('个人资料')).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.byType(Image)).dy),
      );
      expect(find.byType(ProfilePanel), findsNWidgets(2));
      final first = tester.getRect(find.byKey(const ValueKey(0)));
      final second = tester.getRect(find.byKey(const ValueKey(1)));
      final shelf = tester.getRect(find.byType(ProfileShelf));
      expect(first.left - shelf.left, 14);
      expect(shelf.right - second.right, 14);
      expect(second.left - first.right, 14);
      expect(shelf.height, greaterThan(180));
      await tester.tap(find.text('观看记录'));
      await tester.pumpAndSettle();
      expect(called, 1);
      expect(tester.takeException(), isNull);
    });
  }
}
