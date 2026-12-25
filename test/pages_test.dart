import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:oneorg_parents/api/api_client.dart';
import 'package:oneorg_parents/api/mock.dart';
import 'package:oneorg_parents/api/parent_api.dart';
import 'package:oneorg_parents/api/storage.dart';
import 'package:oneorg_parents/l10n/l10n.dart';
import 'package:oneorg_parents/main.dart';
import 'package:oneorg_parents/screens/attendance_screen.dart';
import 'package:oneorg_parents/screens/gate_screen.dart';
import 'package:oneorg_parents/screens/menu_screen.dart';
import 'package:oneorg_parents/screens/more_screens.dart';
import 'package:oneorg_parents/screens/shell.dart';
import 'package:oneorg_parents/state/app_lock.dart';
import 'package:oneorg_parents/state/app_updates.dart';
import 'package:oneorg_parents/state/auth.dart';
import 'package:oneorg_parents/state/children.dart';
import 'package:oneorg_parents/state/payments.dart';
import 'package:oneorg_parents/state/push.dart';
import 'package:oneorg_parents/state/query_cache.dart';
import 'package:oneorg_parents/state/settings.dart';
import 'package:oneorg_parents/util/dates.dart';
import 'package:oneorg_parents/widgets/charts.dart';
import 'package:oneorg_parents/widgets/chat_photo.dart';
import 'package:oneorg_parents/widgets/emoji_panel.dart';
import 'package:oneorg_parents/widgets/paper_menu_viewer.dart';
import 'package:oneorg_parents/widgets/payment_lock.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Hands over [photos] instead of opening the phone's gallery or camera.
class _Picker extends ImagePickerPlatform {
  _Picker(this.photos);
  final List<Uint8List> photos;

  @override
  Future<List<XFile>> getMultiImageWithOptions({
    MultiImagePickerOptions options = const MultiImagePickerOptions(),
  }) async => [for (final p in photos) XFile.fromData(p)];

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => XFile.fromData(photos.first);
}

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// Opens every page on a small phone with large text, on the mock data. A row
/// that doesn't fit, or a crash, fails the test.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The real font: the test one is far wider.
  setUpAll(() async {
    final font = FontLoader('Onest');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      font.addFont(rootBundle.load('assets/fonts/Onest-$weight.ttf'));
    }
    await font.load();
  });

  Future<void> start(WidgetTester tester, String lang) async {
    await initializeDateFormatting('ru');
    await initializeDateFormatting('en_US');
    tester.view
      ..physicalSize = const Size(360, 640)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    FlutterSecureStorage.setMockInitialValues({'parents_token': 'mock'});
    SharedPreferences.setMockInitialValues({'language': lang});
    final storage = (await tester.runAsync(Storage.open))!;
    final client = ApiClient(storage)
      ..dio.httpClientAdapter = MockAdapter()
      ..dio.interceptors.removeWhere((i) => i is LogInterceptor);
    final api = ParentApi(client);
    final cache = QueryCache();
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider.value(value: storage),
        Provider.value(value: api),
        Provider.value(value: cache),
        Provider(create: (_) => AppUpdates(storage)),
        ChangeNotifierProvider(create: (_) => Settings(storage)),
        ChangeNotifierProvider(create: (_) => Auth(api, storage, cache)),
        ChangeNotifierProvider(create: (_) => Push(api, storage)),
        ChangeNotifierProvider(create: (_) => AppLock(storage)),
        ChangeNotifierProvider(create: (_) => Children(api, storage)),
        ChangeNotifierProvider(create: (_) => Unread(api)),
        ChangeNotifierProvider(create: (_) => Payments(api, cache)),
      ],
      child: const ParentsApp(),
    ));
  }

  // Not pumpAndSettle: spinners and polls never settle.
  Future<void> wait(WidgetTester tester, [int seconds = 2]) async {
    for (var i = 0; i < seconds * 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> scroll(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.drag(find.byType(Scrollable).hitTestable().first, const Offset(0, -400), warnIfMissed: false);
      await wait(tester, 1);
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.tap(find.byType(BackButton));
    await wait(tester, 1);
  }

  for (final lang in ['uz', 'ru', 'en']) {
    testWidgets('every page opens ($lang)', (tester) async {
      await start(tester, lang);
      await wait(tester, 3);
      expect(find.text(tr(lang, 'homework.title')), findsWidgets);
      await scroll(tester);
      for (final tab in ['nav.schedule', 'nav.grades', 'nav.messages']) {
        await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tr(lang, tab))));
        await wait(tester);
        if (tab != 'nav.messages') await scroll(tester);
      }

      expect(find.text('Nodira Saidova'), findsWidgets);
      await tester.tap(find.text('Nodira Saidova').first);
      await wait(tester);
      // The mock data is shared: later languages find more messages below it.
      if (lang == 'uz') expect(find.text('Ertaga sport formasini olib kelsin.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Salom $lang');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await wait(tester, 1);
      expect(find.text('Salom $lang'), findsOneWidget);

      await tester.tap(find.byTooltip(tr(lang, 'chat.emojis')));
      await wait(tester, 1);
      await tester.tap(find.text('🙏'));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await wait(tester, 1);
      expect(find.text('🙏'), findsNWidgets(2)); // the message and the panel
      await tester.tap(find.byTooltip(tr(lang, 'chat.keyboard')));
      await wait(tester, 1);
      expect(find.byType(EmojiPanel), findsNothing);

      ImagePickerPlatform.instance = _Picker([_png]);
      await tester.tap(find.byTooltip(tr(lang, 'chat.photo')));
      await wait(tester, 1);
      await tester.tap(find.text(tr(lang, 'chat.gallery')));
      await wait(tester, 1);
      await tester.tap(find.widgetWithText(FilledButton, tr(lang, 'chat.send')));
      await wait(tester, 2);
      expect(find.byType(ChatPhoto), findsWidgets);
      // The mock teacher answers; the poll brings it in.
      await wait(tester, 10);
      expect(find.text('Rahmat, tushundim.'), findsWidgets);
      await close(tester);

      // The bell: the notifications, apart from the chats.
      expect(find.text('Parent meeting'), findsNothing);
      await tester.tap(find.byIcon(Icons.notifications_none_rounded));
      await wait(tester);
      expect(find.text('Parent meeting'), findsOneWidget);
      expect(find.text('Nodira Saidova').hitTestable(), findsNothing);
      // The mock data is shared, so a later language may find them read.
      if (find.byIcon(Icons.done_all).evaluate().isNotEmpty) await tester.tap(find.byIcon(Icons.done_all));
      await wait(tester, 1);
      expect(find.byIcon(Icons.done_all), findsNothing);
      await close(tester);

      for (final page in [
        'nav.attendance',
        'homework.title',
        'menu.title',
        'summary.title',
        'nav.exams',
        'nav.points',
        'nav.calendar',
        'absence.title',
        'tuition.title',
        'nav.settings',
      ]) {
        await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tr(lang, 'nav.more'))));
        await wait(tester, 1);
        final row = find.widgetWithText(ListTile, tr(lang, page));
        await tester.ensureVisible(row);
        await tester.pump();
        await tester.tap(row);
        await wait(tester);
        expect(find.byType(BackButton), findsOneWidget, reason: page);
        if (page == 'nav.exams') {
          // Closed at first; a tap opens the subjects.
          expect(find.text('Physics'), findsNothing);
          await tester.tap(find.text('Term 1 Finals'));
          await wait(tester, 1);
          expect(find.text('Physics'), findsOneWidget);
        }
        if (page == 'menu.title') {
          expect(find.text(tr(lang, 'menu.thisWeek')), findsOneWidget);
          expect(find.text(tr(lang, 'menu.paper')), findsOneWidget);
          expect(find.text(tr(lang, 'menu.meal.lunch')), findsWidgets);
          // Dishes the chef wrote only in Uzbek stay Uzbek.
          expect(find.text('Kompot', skipOffstage: false), findsWidgets);
          // It opens at today; the week's arrows are above.
          await tester.ensureVisible(find.byTooltip(tr(lang, 'menu.previous')));
          await wait(tester, 1);
          await tester.tap(find.byTooltip(tr(lang, 'menu.previous')));
          await wait(tester, 1);
          expect(find.text(tr(lang, 'menu.week')), findsOneWidget);
          expect(find.text(tr(lang, 'menu.paper')), findsNothing);
          await tester.tap(find.byTooltip(tr(lang, 'menu.next')));
          await wait(tester, 1);
          await tester.ensureVisible(find.byTooltip(tr(lang, 'menu.next')));
          await wait(tester, 1);
          await tester.tap(find.byTooltip(tr(lang, 'menu.next')), warnIfMissed: false);
          await wait(tester, 1);
          expect(find.text(tr(lang, 'menu.thisWeek')), findsOneWidget);
          // A meal card opens the meal on its own page.
          final card = find.byType(MealCard).first;
          await tester.ensureVisible(card);
          await wait(tester, 1);
          await tester.tap(card);
          await wait(tester, 1);
          expect(find.byType(MealPage), findsOneWidget);
          await close(tester);
        }
        if (page == 'nav.points') {
          expect(find.text(r'$36.54'), findsOneWidget);
          await tester.scrollUntilVisible(find.text(r'-$5'), 100, scrollable: find.byType(Scrollable).hitTestable().first);
          expect(find.text(tr(lang, 'points.kind.spent')), findsOneWidget);
        }
        await scroll(tester);
        await close(tester);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  }

  test('a menu shows the app language, else the chef’s Uzbek', () {
    expect(dishName({'uz': 'Osh', 'ru': 'Плов', 'en': null}, 'ru'), 'Плов');
    expect(dishName({'uz': 'Osh', 'ru': 'Плов', 'en': ' '}, 'en'), 'Osh');
    expect(weekOf('2026-12-16'), '2026-12-14');
    expect(weekOf('2026-12-20'), '2026-12-14');
    final week = {
      'days': [
        {'date': '2026-12-14', 'meals': {'dinner': {'dishes': []}, 'breakfast': {'dishes': []}}},
      ],
    };
    expect(mealsOf(week, '2026-12-14').map((m) => m.$1), ['breakfast', 'dinner']);
    expect(mealsOf(week, '2026-12-15'), isEmpty);
  });

  test('the calendar lists only what is not over', () {
    final events = [
      {'key': 'past', 'start_date': '2026-12-10', 'end_date': '2026-12-11'},
      {'key': 'running', 'start_date': '2026-12-10', 'end_date': '2026-12-12'},
      {'key': 'today', 'start_date': '2026-12-12'},
      {'key': 'ahead', 'start_date': '2026-12-18', 'end_date': '2026-12-18'},
    ];
    expect(CalendarScreen.notOver(events, '2026-12-12').map((e) => e['key']), ['running', 'today', 'ahead']);
  });

  testWidgets('the paper menu opens inside the app, with a way to try again', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'en'});
    final storage = (await tester.runAsync(Storage.open))!;
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => Settings(storage),
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => PaperMenuViewer.open(context, uri: Uri.parse('https://example.test/menu.jpg'), pdf: false),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await wait(tester);
    expect(find.text(tr('en', 'menu.paper')), findsOneWidget);
    expect(find.byTooltip(tr('en', 'menu.openBrowser')), findsOneWidget);
    // Tests have no network, so the photo fails like it would offline.
    expect(find.text(tr('en', 'menu.fileFailed')), findsOneWidget);
    await tester.tap(find.text(tr('en', 'common.retry')));
    await wait(tester);
    expect(find.text(tr('en', 'menu.fileFailed')), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await wait(tester, 1);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('home says the child is at school while the turnstile has them inside', (tester) async {
    await start(tester, 'en');
    await wait(tester, 3);
    expect(find.text(tr('en', 'home.atSchool', {'name': 'Ali'})), findsOneWidget);
    expect(find.text(tr('en', 'home.came.present', {'name': 'Ali'})), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }, skip: DateTime.now().weekday == DateTime.sunday);

  testWidgets('home says the child left once the turnstile saw them go', (tester) async {
    addTearDown(() => MockAdapter.leftToday = null);
    MockAdapter.leftToday = '15:05';
    await start(tester, 'en');
    await wait(tester, 3);
    expect(find.text(tr('en', 'home.left', {'name': 'Ali'})), findsOneWidget);
    expect(find.textContaining(tr('en', 'gate.left', {'time': '15:05'})), findsOneWidget);
    expect(find.text(tr('en', 'home.came.present', {'name': 'Ali'})), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }, skip: DateTime.now().weekday == DateTime.sunday);

  testWidgets('home shows what is left to pay for the tuition, and opens the tuition page', (tester) async {
    // Not late: a late child gets the warning notice instead of this card.
    final before = MockAdapter.paymentStates[100];
    MockAdapter.paymentStates.remove(100);
    addTearDown(() => MockAdapter.paymentStates[100] = before!);
    await start(tester, 'en');
    await wait(tester, 3);
    final owed = find.textContaining('1 250 000');
    await tester.scrollUntilVisible(owed, 200, scrollable: find.byType(Scrollable).first);
    expect(owed, findsOneWidget);
    await tester.tap(owed);
    await wait(tester, 2);
    expect(find.text(tr('en', 'tuition.section.due')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('more opens every entry and exit, a month at a time', (tester) async {
    await start(tester, 'en');
    await wait(tester, 3);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tr('en', 'nav.more'))));
    await wait(tester, 2);
    await tester.tap(find.text(tr('en', 'gate.title')));
    await wait(tester, 2);
    expect(find.byType(GateScreen), findsOneWidget);
    expect(find.text(tr('en', 'common.today')), findsOneWidget);
    expect(find.byType(GateDayRow), findsWidgets);
    // A day he went out at lunch and came back has four passes.
    final now = DateTime.now();
    final wednesday = [
      for (var d = 1; d <= now.day; d++)
        if (DateTime(now.year, now.month, d).weekday == DateTime.wednesday && d != now.day) d,
    ];
    if (wednesday.isNotEmpty) expect(find.text('12:35', skipOffstage: false), findsWidgets);
    await tester.tap(find.byTooltip(tr('en', 'common.previous')));
    await wait(tester, 2);
    expect(find.text(Fmt('en').month(DateTime(now.year, now.month - 1))), findsOneWidget);
    expect(find.text(tr('en', 'common.today')), findsNothing);
    expect(find.byType(GateDayRow), findsWidgets);

    // Home's "In at 08:12" card opens the same page.
    await tester.pageBack();
    await wait(tester, 1);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tr('en', 'nav.home'))));
    await wait(tester, 2);
    await tester.tap(find.textContaining(tr('en', 'gate.arrived', {'time': '08:12'})));
    await wait(tester, 2);
    expect(find.byType(GateScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets("home has today's menu after the payment, and it opens the week's menu", (tester) async {
    await start(tester, 'en');
    await wait(tester, 3);
    final menu = find.text(tr('en', 'menu.today'));
    expect(menu, findsOneWidget);
    final late = find.textContaining('1 250 000');
    expect(tester.getTopLeft(menu).dy, greaterThan(tester.getTopLeft(late.first).dy));
    await Scrollable.ensureVisible(tester.element(menu), alignment: 0.5);
    await wait(tester, 1);
    await tester.tap(menu);
    await wait(tester, 2);
    expect(find.text(tr('en', 'menu.title')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('30 days on the grades page shows the scores as a line, not one average', (tester) async {
    await start(tester, 'en');
    await wait(tester, 3);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tr('en', 'nav.grades'))));
    await wait(tester, 2);
    await tester.tap(find.text(tr('en', 'grades.period.days30')));
    await wait(tester, 2);
    expect(find.byType(ScoreLineChart), findsOneWidget);
    expect(find.text(tr('en', 'grades.average')), findsNothing);
    await tester.tap(find.text(tr('en', 'grades.period.thisWeek')));
    await wait(tester, 2);
    expect(find.byType(ScoreLineChart), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('home shows the Dombit dollars the points page leads with', (tester) async {
    await start(tester, 'en');
    await wait(tester, 3);
    final row = find.text(tr('en', 'points.reward'));
    await tester.scrollUntilVisible(row, 100, scrollable: find.byType(Scrollable).hitTestable().first);
    await wait(tester, 1);
    expect(find.text(r'$36.54'), findsOneWidget);
    expect(find.text(tr('en', 'home.pointsMonth')), findsNothing);
    await tester.tap(row);
    await wait(tester, 2);
    expect(find.text(tr('en', 'nav.points')), findsOneWidget);
    expect(find.text(r'$36.54'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('30 days of attendance keeps the rate but drops the dense day bars', (tester) async {
    // Tall enough that the rate card under the gate panel is built.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Sixty days of lessons is a big reply that dio decodes on another
    // isolate, so give it real time as well as fake time.
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await wait(tester, 1);
      }
    }

    final bars = find.descendant(of: find.byType(AttendanceScreen), matching: find.byType(WeekBarChart));
    await start(tester, 'en');
    await wait(tester, 3);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tr('en', 'nav.more'))));
    await wait(tester, 1);
    await tester.tap(find.widgetWithText(ListTile, tr('en', 'nav.attendance')));
    await settle();
    expect(bars, findsOneWidget);
    await tester.tap(find.text(tr('en', 'grades.period.days30')));
    await settle();
    expect(bars, findsNothing);
    expect(find.text(tr('en', 'attendance.rate')), findsOneWidget);
    expect(find.text(tr('en', 'attendance.prev.days30')), findsNothing);
    await tester.tap(find.text(tr('en', 'grades.period.lastWeek')));
    await wait(tester, 2);
    expect(bars, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('pulling down reloads every tab and inner page', (tester) async {
    await start(tester, 'en');
    await wait(tester, 3);
    Future<void> pull() async {
      final indicator = find.byType(RefreshIndicator).last;
      expect(indicator, findsOneWidget);
      await tester.fling(find.descendant(of: indicator, matching: find.byType(Scrollable)).first, const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.state<RefreshIndicatorState>(indicator).mounted, isTrue);
      await wait(tester, 2);
    }

    // Home: the cards keep (and get back) their data, no placeholders left.
    await pull();
    expect(find.textContaining('1 250 000'), findsOneWidget);
    expect(find.text(tr('en', 'menu.today')), findsOneWidget);

    for (final tab in ['nav.schedule', 'nav.more']) {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tr('en', tab))));
      await wait(tester, 2);
      await pull();
    }
    await tester.tap(find.text(tr('en', 'homework.title')));
    await wait(tester, 2);
    await pull();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('an absence is sent, listed and taken back', (tester) async {
    await start(tester, 'en');
    await wait(tester, 3);
    await tester.tap(find.text('More'));
    await wait(tester, 1);
    await tester.scrollUntilVisible(find.text('Report an absence'), 100,
        scrollable: find.byType(Scrollable).hitTestable().first);
    await tester.tap(find.text('Report an absence'));
    await wait(tester);
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await wait(tester, 1);
      await tester.tap(f);
      await wait(tester);
    }

    await tap(find.text('Send to the class teacher'));
    expect(find.text('Choose a reason.'), findsOneWidget);
    await tap(find.text('Travel'));
    await tap(find.text('Send to the class teacher'));
    expect(find.textContaining('· Travel', skipOffstage: false), findsOneWidget);
    await wait(tester, 5);
    await tap(find.byIcon(Icons.close, skipOffstage: false).first);
    await tester.tap(find.widgetWithText(TextButton, 'Take back'));
    await wait(tester);
    expect(find.textContaining('· Travel', skipOffstage: false), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  for (final lang in ['uz', 'ru', 'en']) {
    testWidgets('unpaid tuition warns, then closes one child until it is paid ($lang)', (tester) async {
      String t(String key) => tr(lang, key);
      addTearDown(() => MockAdapter.paymentStates[100] = 'warned');
      MockAdapter.paymentStates[100] = 'warned';
      Future<void> tab(String key) async {
        await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(t(key))));
        await wait(tester);
      }

      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await wait(tester, 1);
        await tester.tap(f);
        await wait(tester);
      }

      await start(tester, lang);
      await wait(tester, 3);
      // The open child's late tuition is one red card, after the attendance.
      final late = find.text(tr(lang, 'home.tuitionLate', {'amount': tr(lang, 'tuition.sum', {'amount': '1 250 000'})}));
      expect(late, findsOneWidget);
      expect(find.byType(PaymentNotice), findsNothing);
      await tap(late);
      expect(find.text(t('tuition.section.due')), findsOneWidget);

      // A paid month, its payments, and one receipt.
      final card = find.textContaining(t('tuition.method.card'));
      final now = DateTime.now();
      await tap(find.text(Fmt(lang).month(DateTime(now.year, now.month - 1)), skipOffstage: false).first);
      await tap(card);
      expect(find.text('Valiyev Ali Olimovich'), findsOneWidget);
      expect(find.text('3002', skipOffstage: false), findsOneWidget);
      expect(find.text('Karimova Dilnoza', skipOffstage: false), findsOneWidget);
      expect(find.text('Oʻqish uchun, karta orqali', skipOffstage: false), findsOneWidget);
      await scroll(tester);
      await close(tester);

      // An admin locks while the parent is in the app: a closed page says so.
      await close(tester);
      await tab('nav.more');
      await tap(find.widgetWithText(ListTile, t('homework.title')));
      MockAdapter.paymentStates[100] = 'locked';
      tester.element(find.byType(BackButton)).read<QueryCache>().refresh();
      await wait(tester, 3);
      expect(find.text(t('errors.paymentLocked')), findsOneWidget);
      await close(tester);

      expect(find.widgetWithText(ListTile, t('homework.title')), findsNothing);
      expect(find.widgetWithText(ListTile, t('tuition.title')), findsOneWidget);
      expect(find.widgetWithText(ListTile, t('absence.title')), findsOneWidget);
      for (final closed in ['nav.schedule', 'nav.grades', 'nav.home']) {
        await tab(closed);
        expect(find.byType(PaymentLocked), findsOneWidget, reason: closed);
      }
      await scroll(tester);
      await tester.drag(find.byType(Scrollable).hitTestable().first, const Offset(0, 2000));
      await wait(tester, 1);
      Future<void> tapBelow(String key) async {
        await tester.scrollUntilVisible(find.text(t(key)), 100, scrollable: find.byType(Scrollable).hitTestable().first);
        await tap(find.text(t(key)));
      }

      await tapBelow('payment.chat');
      expect(find.byType(TextField), findsOneWidget);
      await close(tester);

      // The sister is not affected.
      final children = tester.element(find.byType(NavigationBar)).read<Children>()..select(101);
      await wait(tester, 3);
      expect(find.byType(PaymentLocked), findsNothing);
      expect(find.byType(PaymentNotice), findsOneWidget);
      children.select(100);
      await wait(tester);

      await tapBelow('payment.check');
      expect(find.text(t('payment.stillLocked')), findsOneWidget);
      MockAdapter.paymentStates[100] = 'ok';
      // By itself, within a minute.
      await wait(tester, 63);
      expect(find.byType(PaymentLocked), findsNothing);
      expect(find.byType(PaymentNotice), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  }
}
