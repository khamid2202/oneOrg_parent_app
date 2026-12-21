// Renders App Store screenshots from the app's built-in sample data.
//
// Not part of the normal test run (it lives in its own folder and is skipped
// unless SCREENSHOTS=true). Run it with:
//
//   flutter test test/store_screenshots \
//     --dart-define=MOCK=true --dart-define=SCREENSHOTS=true
//
// The PNGs land in test/store_screenshots/out/<device>/<language>/.
// Everything shown is made-up sample data from lib/api/mock.dart; no network.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:oneorg_parents/api/api_client.dart';
import 'package:oneorg_parents/api/mock.dart';
import 'package:oneorg_parents/api/parent_api.dart';
import 'package:oneorg_parents/api/storage.dart';
import 'package:oneorg_parents/main.dart';
import 'package:oneorg_parents/screens/attendance_screen.dart';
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
import 'package:oneorg_parents/widgets/common.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _enabled = bool.fromEnvironment('SCREENSHOTS');

/// One App Store display size: pixels, scale, and the iOS safe area.
class _Device {
  const _Device(
    this.name,
    this.size,
    this.ratio,
    this.top,
    this.bottom,
    this.statusY,
  );
  final String name;
  final Size size; // physical pixels
  final double ratio;
  final double top, bottom; // logical safe-area insets
  final double statusY; // logical centre line of the status bar
}

const _devices = [
  // iPhone 16 Pro Max class, 6.9": 440 x 956 points at 3x.
  _Device('iphone-6.9', Size(1320, 2868), 3, 62, 34, 24),
  // iPad Pro 13": 1032 x 1376 points at 2x.
  _Device('ipad-13', Size(2064, 2752), 2, 24, 20, 12),
];

// Uzbek only: the store listing's sample data (subjects, names) is in Uzbek.
const _languages = ['uz'];
final _frame = GlobalKey();

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final p in paths) {
      loader.addFont(
        Future.value(ByteData.sublistView(File(p).readAsBytesSync())),
      );
    }
    await loader.load();
  }

  final cache =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  await load('Onest', [
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold'])
      'assets/fonts/Onest-$w.ttf',
  ]);
  await load('MaterialIcons', ['$cache/MaterialIcons-Regular.otf']);
  // System text the app doesn't style itself falls back to these names on iOS.
  final roboto = [
    'Regular',
    'Medium',
    'Bold',
  ].map((w) => '$cache/Roboto-$w.ttf').toList();
  for (final family in [
    'Roboto',
    'CupertinoSystemText',
    'CupertinoSystemDisplay',
    '.SF Pro Text',
    '.SF Pro Display',
  ]) {
    await load(family, roboto);
  }
}

/// A plain iOS-style status bar: the time, signal, Wi-Fi and battery.
class _StatusBar extends StatelessWidget {
  const _StatusBar(this.device);
  final _Device device;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF000000);
    final phone = device.name.startsWith('iphone');
    return IgnorePointer(
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          height: device.statusY * 2,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: phone ? 34 : 22),
            child: Row(
              children: [
                SizedBox(
                  width: phone ? 80 : null,
                  child: Text(
                    phone ? '9:41' : '9:41  Mon 21 Dec',
                    textAlign: phone ? TextAlign.center : TextAlign.left,
                    style: const TextStyle(
                      fontFamily: 'Onest',
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: ink,
                      height: 1,
                    ),
                  ),
                ),
                const Spacer(),
                const _Bars(),
                const SizedBox(width: 6),
                const Icon(Icons.wifi_rounded, size: 19, color: ink),
                const SizedBox(width: 6),
                const _Battery(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Bars extends StatelessWidget {
  const _Bars();
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      for (final h in [4.0, 6.5, 9.0, 11.5])
        Container(
          width: 3,
          height: h,
          margin: const EdgeInsets.only(left: 1.5),
          decoration: BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.circular(1),
          ),
        ),
    ],
  );
}

class _Battery extends StatelessWidget {
  const _Battery();
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 25,
        height: 12,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.black38, width: 1),
          borderRadius: BorderRadius.circular(3.5),
        ),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.circular(1.5),
          ),
        ),
      ),
      Container(
        width: 1.5,
        height: 4,
        margin: const EdgeInsets.only(left: 1),
        decoration: const BoxDecoration(
          color: Colors.black38,
          borderRadius: BorderRadius.horizontal(right: Radius.circular(1)),
        ),
      ),
    ],
  );
}

/// The home indicator line at the bottom of Face ID iPhones and iPads.
class _HomeIndicator extends StatelessWidget {
  const _HomeIndicator(this.device);
  final _Device device;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        width: device.name.startsWith('iphone') ? 140 : 320,
        height: 5,
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
    ),
  );
}

Future<Widget> _app(_Device device) async {
  final storage = await Storage.open();
  final api = ParentApi(ApiClient(storage));
  final cache = QueryCache();
  final settings = Settings(storage);
  final push = Push(api, storage)..language = () => settings.language;
  final auth = Auth(api, storage, cache);
  return MultiProvider(
    providers: [
      Provider.value(value: storage),
      Provider.value(value: api),
      Provider.value(value: cache),
      Provider(create: (_) => AppUpdates(storage)),
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider.value(value: auth),
      ChangeNotifierProvider.value(value: push),
      ChangeNotifierProvider(create: (_) => AppLock(storage)),
      ChangeNotifierProvider(create: (_) => Children(api, storage)),
      ChangeNotifierProvider(create: (_) => Unread(api)),
      ChangeNotifierProvider(create: (_) => Payments(api, cache)),
    ],
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(
        key: _frame,
        child: Stack(
          children: [
            const RepaintBoundary(child: ParentsApp()),
            _StatusBar(device),
            _HomeIndicator(device),
          ],
        ),
      ),
    ),
  );
}

/// Waits out the sample API's delays and the screens' animations. Fixed
/// steps, not pumpAndSettle, since a chart or spinner may keep animating.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

void main() {
  if (!_enabled || !kMock) {
    test(
      'store screenshots (skipped: run with MOCK=true and SCREENSHOTS=true)',
      () {},
      skip: true,
    );
    return;
  }

  setUpAll(() async {
    await initializeDateFormatting('ru');
    await initializeDateFormatting('en_US');
    await _loadFonts();
    // Good news only, and tuition paid, so no reminders or warnings.
    MockAdapter.paymentStates.clear();
    MockAdapter.showcase = true;
  });

  for (final device in _devices) {
    for (final lang in _languages) {
      testWidgets('${device.name} $lang', (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        tester.view
          ..physicalSize = device.size
          ..devicePixelRatio = device.ratio
          ..padding = FakeViewPadding(
            top: device.top * device.ratio,
            bottom: device.bottom * device.ratio,
          )
          ..viewPadding = FakeViewPadding(
            top: device.top * device.ratio,
            bottom: device.bottom * device.ratio,
          );
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({
          Storage.language: lang,
          Storage.theme: 'light',
          Storage.passkeyOfferDone: true,
        });
        FlutterSecureStorage.setMockInitialValues({'parents_token': 'sample'});

        final app = await tester.runAsync(() => _app(device));
        await tester.pumpWidget(app!);
        await _settle(tester);

        var n = 0;
        Future<void> shot(String name) async {
          await _settle(tester);
          n++;
          final boundary =
              _frame.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final file = File(
            'test/store_screenshots/out/${device.name}/$lang/${n.toString().padLeft(2, '0')}_$name.png',
          );
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: device.ratio);
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            image.dispose();
            file.parent.createSync(recursive: true);
            file.writeAsBytesSync(png!.buffer.asUint8List());
          });
        }

        BuildContext shellContext() =>
            tester.element(find.byType(Shell, skipOffstage: false));
        Future<void> tab(int index) async {
          await tester.tap(find.byType(NavigationDestination).at(index));
          await _settle(tester);
        }

        Future<void> open(Widget screen) async {
          openPage(shellContext(), screen);
          await _settle(tester);
        }

        Future<void> back() async {
          Navigator.of(shellContext()).pop();
          await _settle(tester);
        }

        // More than one Monday's worth of grades and attendance.
        Future<void> pickRange(int index) async {
          await tester.tap(find.byType(Pill).at(index));
          await _settle(tester);
        }

        await shot('home');
        await tab(1);
        await shot('schedule');
        await tab(2);
        await pickRange(2); // 30 days
        await shot('grades');
        await open(const AttendanceScreen());
        await pickRange(1); // last week
        await shot('attendance');
        await back();
        await open(const PointsScreen());
        await shot('points');
        await back();
        await open(const MenuScreen());
        await shot('menu');
        await back();
        debugDefaultTargetPlatformOverride = null;
      });
    }
  }
}
