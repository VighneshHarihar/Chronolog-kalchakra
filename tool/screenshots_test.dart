// Renders the main screens, light and dark, to PNG with real fonts: a visual check without a device.
//   SHOTS=/tmp/shots flutter test tool/screenshots_test.dart --update-goldens
// Lives outside test/ because it writes images rather than asserting on them.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kalachakra/app.dart';
import 'package:kalachakra/data/settings.dart';
import 'package:kalachakra/data/thread_repository.dart';
import 'package:kalachakra/domain/canon.dart';
import 'package:kalachakra/domain/models.dart';
import 'package:kalachakra/domain/thread.dart';
import 'package:kalachakra/state/providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const fonts = '/opt/sdk/flutter/bin/cache/artifacts/material_fonts';
final out = Platform.environment['SHOTS'] ?? '/tmp/shots';

Future<void> loadFonts() async {
  final roboto = FontLoader('Roboto');
  for (final f in ['Roboto-Regular', 'Roboto-Medium', 'Roboto-Bold', 'Roboto-Light']) {
    roboto.addFont(Future.value(ByteData.sublistView(File('$fonts/$f.ttf').readAsBytesSync())));
  }
  await roboto.load();
  final icons = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(File('$fonts/MaterialIcons-Regular.otf').readAsBytesSync())));
  await icons.load();
}

void main() {
  sqfliteFfiInit();
  final key = GlobalKey();
  setUpAll(loadFonts);

  Future<void> shot(WidgetTester t, String name) async {
    await expectLater(find.byKey(key), matchesGoldenFile(Uri.file('$out/$name.png')));
  }

  for (final dark in [false, true]) {
    testWidgets('screens ${dark ? 'dark' : 'light'}', (t) async {
      final dir = Directory.systemTemp.createTempSync('ks');
      final repo = (await t.runAsync(() => ThreadRepository.open(path: '${dir.path}/k.db', factory: databaseFactoryFfi)))!;
      final now = DateTime.now().millisecondsSinceEpoch;
      final d0 = DateTime.now();
      int at(double h) => DateTime(d0.year, d0.month, d0.day).millisecondsSinceEpoch + (h * 3600000).round();
      Snap s(String id) => Snap.ofActivity(defaultActivities.firstWhere((a) => a.id == id), defaultFocuses);
      // A morning, then deep work started 52 minutes ago.
      final plan = <(String, double)>[
        ('k-sleep', -1.2),
        ('k-breathe', 6.6),
        ('k-run', 6.9),
        ('k-eat', 7.5),
        ('k-social', 8.0),
        ('k-code', 8.3),
        ('k-meet', 9.6),
      ];
      await t.runAsync(() async {
        var i = 0;
        for (final (id, h) in plan) {
          if (at(h) < now) await repo.mutate((x) => switchTo(x, s(id), at(h), 's${i++}', now));
        }
        await repo.mutate((x) => switchTo(x, s('k-deep'), now - 52 * 60000, 'live', now));
        await Settings(theme: dark ? ThemePref.dark : ThemePref.light).save(repo);
      });
      final c = ProviderContainer(overrides: [repositoryProvider.overrideWithValue(repo), effectsProvider.overrideWithValue(const Effects.none())]);
      await t.runAsync(() async {
        await c.read(threadProvider.future);
        await c.read(settingsProvider.future);
      });
      await t.binding.setSurfaceSize(const Size(400, 860));
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: RepaintBoundary(
            key: key,
            child: KalachakraApp(router: buildRouter((_) {})),
          ),
        ),
      );
      Future<void> settle() async {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      }

      final m = dark ? 'dark' : 'light';
      await settle();
      await shot(t, '1-now-$m');
      await t.tap(find.byKey(const ValueKey('switch-button')));
      await settle();
      await shot(t, '2-switcher-$m');
      await t.tapAt(const Offset(200, 40));
      await settle();
      await t.tap(find.text('Today'));
      await settle();
      await shot(t, '3-today-$m');
      await t.tap(find.text('Past'));
      await settle();
      await shot(t, '4-past-$m');
      await t.tap(find.text('More'));
      await settle();
      await shot(t, '5-more-$m');
      c.dispose();
      await t.runAsync(repo.close);
    });
  }
}
