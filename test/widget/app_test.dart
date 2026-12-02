// The app's screens against a real SQLite database (FFI), with platform side effects switched off.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kalachakra/app.dart';
import 'package:kalachakra/data/thread_repository.dart';
import 'package:kalachakra/state/providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late ThreadRepository repo;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('kw');
    repo = await ThreadRepository.open(path: '${dir.path}/k.db', factory: databaseFactoryFfi);
  });
  tearDown(() async {
    // Let any reload still in flight finish before the database goes away.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await repo.close();
    dir.deleteSync(recursive: true);
  });

  Future<ProviderContainer> pump(WidgetTester tester) async {
    final container = ProviderContainer(overrides: [repositoryProvider.overrideWithValue(repo), effectsProvider.overrideWithValue(const Effects.none())]);
    addTearDown(container.dispose);
    await tester.binding.setSurfaceSize(const Size(420, 1800));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: KalachakraApp(router: buildRouter((_) {})),
      ),
    );
    await tester.runAsync(() => container.read(threadProvider.future));
    await tester.pump();
    return container;
  }

  /// Real SQLite work happens outside the fake clock: give it several real-time cycles (slow CI machines included),
  /// pumping frames in between so continuations scheduled in the test zone run too.
  Future<void> settle(WidgetTester tester, ProviderContainer c) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a first start: stopped, then Start → pick an activity → it runs, then Stop', (tester) async {
    final c = await pump(tester);
    expect(find.text('THE THREAD IS STOPPED'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('start-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('What are you doing now?'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('switcher-search')), 'deep');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('act-k-deep')).first);
    await settle(tester, c);

    expect(find.byKey(const ValueKey('now-title')), findsOneWidget);
    expect(find.text('Deep Focused Work'), findsWidgets);
    final spans = (await tester.runAsync(repo.load))!.spans;
    expect(spans.single.activityId, 'k-deep');
    expect(spans.single.isOpen, isTrue);

    await tester.tap(find.byKey(const ValueKey('stop-button')));
    await settle(tester, c);
    expect(find.text('THE THREAD IS STOPPED'), findsOneWidget);
    expect((await tester.runAsync(repo.load))!.active, isNull);
  });

  testWidgets('a quick-switch chip switches in one tap; typing something new creates it', (tester) async {
    final c = await pump(tester);
    await tester.tap(find.byKey(const ValueKey('quick-k-sleep')));
    await settle(tester, c);
    expect((await tester.runAsync(repo.load))!.active!.activityId, 'k-sleep');

    await tester.tap(find.byKey(const ValueKey('switch-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.enterText(find.byKey(const ValueKey('switcher-search')), 'Sitar practice');
    await tester.pump();
    expect(find.text('Start “Sitar practice”'), findsOneWidget);
    await tester.tap(find.text('Start “Sitar practice”'));
    await settle(tester, c);
    final s = (await tester.runAsync(repo.load))!;
    expect(s.active!.title, 'Sitar practice');
    expect(s.spans.length, 2);
    expect(s.activities.any((a) => a.title == 'Sitar practice'), isTrue);
  });

  testWidgets('Today and Past render the thread; More lists the settings', (tester) async {
    final t0 = DateTime.now().millisecondsSinceEpoch;
    await tester.runAsync(
      () => repo.db.insert('spans', {
        'id': 'a', 'start_ms': t0 - 2 * 3600000, 'end_ms': t0 - 3600000, 'title': 'Running / Walking', 'kosha': 'anna', 'sphere': 'outer', //
        'quality': 'shreyas', 'activity_id': 'k-run', 'target': 30,
      }),
    );
    final c = await pump(tester);
    await tester.tap(find.text('Today'));
    await settle(tester, c);
    expect(find.text('Running / Walking'), findsOneWidget);
    expect(find.textContaining('untracked'), findsWidgets);

    await tester.tap(find.text('Past'));
    await settle(tester, c);
    expect(find.text('Where the time went'), findsOneWidget);
    expect(find.text('Running / Walking'), findsOneWidget);

    await tester.tap(find.text('More'));
    await settle(tester, c);
    expect(find.text('Measure alerts'), findsOneWidget);
    expect(find.text('Export database (.sqlite)'), findsOneWidget);
  });
}
