import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneorg_parents/api/storage.dart';
import 'package:oneorg_parents/state/app_updates.dart';
import 'package:oneorg_parents/state/settings.dart';
import 'package:oneorg_parents/widgets/theme.dart';
import 'package:oneorg_parents/widgets/update_dialog.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakePlay extends PlayStore {
  FakePlay(this.state, {this.outcome = UpdateOutcome.done});
  UpdateState state;
  UpdateOutcome outcome;
  bool offline = false;
  int updates = 0, pages = 0;

  @override
  Future<UpdateState> check() async => offline ? throw Exception('offline') : state;
  @override
  Future<UpdateOutcome> update() async {
    updates++;
    return outcome;
  }

  @override
  Future<void> openPage() async => pages++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Storage storage;
  var now = DateTime(2026, 12, 2, 13);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = await Storage.open();
    now = DateTime(2026, 12, 2, 13);
  });

  AppUpdates updates(FakePlay play) => AppUpdates(storage, play: play, now: () => now);

  Future<int> asks(AppUpdates u, bool? answer) async {
    var n = 0;
    await u.run(() async {
      n++;
      return answer;
    });
    return n;
  }

  test('asks only when Play has an update, and never fails', () async {
    expect(await asks(updates(FakePlay(UpdateState.none)), true), 0);
    expect(await asks(updates(FakePlay(UpdateState.available)..offline = true), true), 0);
  });

  test('update now opens the update', () async {
    final play = FakePlay(UpdateState.available);
    expect(await asks(updates(play), true), 1);
    expect(play.updates, 1);
    expect(play.pages, 0);
  });

  test('remind later stays quiet for 24 hours, across restarts', () async {
    final play = FakePlay(UpdateState.available);
    expect(await asks(updates(play), false), 1);
    expect(play.updates, 0);
    now = now.add(const Duration(hours: 23, minutes: 59));
    expect(await asks(updates(play), false), 0);
    now = now.add(const Duration(minutes: 1));
    expect(await asks(updates(play), false), 1);
  });

  test('a clock moved back does not silence it', () async {
    final play = FakePlay(UpdateState.available);
    await asks(updates(play), false);
    now = now.subtract(const Duration(days: 30));
    expect(await asks(updates(play), false), 1);
  });

  test('closing without an answer asks next time', () async {
    final play = FakePlay(UpdateState.available);
    await asks(updates(play), null);
    expect(await asks(updates(play), null), 1);
  });

  test('a failed update opens the Play page; a declined one does not', () async {
    final failed = FakePlay(UpdateState.available, outcome: UpdateOutcome.failed);
    await asks(updates(failed), true);
    expect(failed.pages, 1);
    expect(await asks(updates(failed), true), 0);

    now = now.add(const Duration(days: 2));
    final declined = FakePlay(UpdateState.available, outcome: UpdateOutcome.declined);
    await asks(updates(declined), true);
    expect(declined.pages, 0);
    expect(await asks(updates(declined), true), 0);
  });

  test('an update already in progress continues without asking', () async {
    final play = FakePlay(UpdateState.inProgress);
    expect(await asks(updates(play), false), 0);
    expect(play.updates, 1);
  });

  test('backing out of an update in progress does not reopen it', () async {
    final play = FakePlay(UpdateState.inProgress, outcome: UpdateOutcome.declined);
    await asks(updates(play), true);
    await asks(updates(play), true);
    expect(play.updates, 1);
  });

  for (final lang in ['uz', 'ru', 'en']) {
    testWidgets('dialog fits a small phone and returns the choice ($lang)', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await storage.setString(Storage.language, lang);
      bool? answer;
      await tester.pumpWidget(ChangeNotifierProvider(
        create: (_) => Settings(storage),
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (c) => TextButton(
              onPressed: () async => answer = await showUpdateDialog(c),
              child: const Text('go'),
            ),
          ),
        ),
      ));
      final later = {'uz': 'Keyinroq eslatish', 'ru': 'Напомнить позже', 'en': 'Remind later'}[lang]!;
      final update = {'uz': 'Hozir yangilash', 'ru': 'Обновить сейчас', 'en': 'Update now'}[lang]!;
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text(later));
      await tester.pumpAndSettle();
      expect(answer, isFalse);
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(update));
      await tester.pumpAndSettle();
      expect(answer, isTrue);
    });
  }
}
