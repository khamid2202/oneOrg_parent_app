import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/parent_api.dart';
import '../l10n/l10n.dart';
import '../state/children.dart';
import '../util/dates.dart';
import '../widgets/common.dart';
import '../widgets/paper_menu_viewer.dart';
import '../widgets/query.dart';
import '../widgets/states.dart';
import '../widgets/theme.dart';

typedef Json = Map<String, dynamic>;

const kMeals = ['breakfast', 'lunch', 'snack', 'dinner'];

const _mealIcons = {
  'breakfast': Icons.free_breakfast_outlined,
  'lunch': Icons.lunch_dining_outlined,
  'snack': Icons.cookie_outlined,
  'dinner': Icons.dinner_dining_outlined,
};

List<Json> _list(Object? v) => (v as List? ?? const []).cast<Json>();

/// The dish in the app's language; the chef only has to write Uzbek.
String dishName(Json dish, String lang) {
  final own = '${dish[lang] ?? ''}'.trim();
  return own.isNotEmpty ? own : '${dish['uz'] ?? ''}'.trim();
}

/// The meals of [date] that have something in them, in meal order.
List<(String, Json)> mealsOf(Json week, String date) {
  final day = _list(week['days']).where((d) => d['date'] == date).firstOrNull;
  final meals = (day?['meals'] as Map?)?.cast<String, dynamic>() ?? const {};
  return [
    for (final m in kMeals)
      if (meals[m] case final Json meal) (m, meal),
  ];
}

/// Whether any day of [week] has a meal.
bool hasMenu(Json week) => _list(week['days']).any((d) => (d['meals'] as Map?)?.isNotEmpty ?? false);

/// A meal's dish names in [lang], blanks left out.
List<String> dishesOf(Json meal, String lang) =>
    [for (final d in _list(meal['dishes'])) dishName(d, lang)]..removeWhere((d) => d.isEmpty);

/// The Monday of the week [day] (YYYY-MM-DD) is in, as YYYY-MM-DD.
String weekOf(String day) => iso(mondayOf(toDate(day)));

/// One request for Home and the page, so opening the page is instant.
class MenuQuery extends StatelessWidget {
  const MenuQuery({super.key, required this.childId, this.week, required this.builder});
  final int childId;

  /// The Monday; this week when null.
  final String? week;
  final Widget Function(BuildContext context, Snap<Json> q) builder;

  static String cacheKey(int childId, String week) => 'menu:$childId:$week';

  @override
  Widget build(BuildContext context) {
    final monday = week ?? weekOf(today());
    return Query<Json>(
      cacheKey: cacheKey(childId, monday),
      load: () => context.read<ParentApi>().menu(childId, monday),
      builder: builder,
    );
  }
}

class MenuScreen extends StatefulWidget {
  const MenuScreen({super.key});

  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> {
  String _week = weekOf(today());
  final _todayKey = GlobalKey();
  bool _scrolled = false;

  /// Opens at today rather than Monday, once.
  void _scrollToToday() {
    if (_scrolled) return;
    _scrolled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _todayKey.currentContext;
      if (target != null && mounted) Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 250));
    });
  }

  @override
  Widget build(BuildContext context) {
    final child = context.watch<Children>().child!;
    final fmt = Fmt(context.lang);
    final thisWeek = weekOf(today());
    return SubPage(
      title: context.t('menu.title'),
      subtitle: child.shortName,
      child: MenuQuery(
        childId: child.id,
        week: _week,
        builder: (context, q) {
          final data = q.data;
          final days = _list(data?['days']);
          final file = (data?['file'] as Map?)?.cast<String, dynamic>();
          final prev = data?['previous_week'] as String?;
          final next = data?['next_week'] as String?;
          final sunday = iso(toDate(_week).add(const Duration(days: 6)));
          // A whole week is short; one column lets it open at today.
          return SingleChildScrollView(
            // Pull-to-refresh works even when the week fits on screen.
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: context.t('menu.previous'),
                      onPressed: prev == null ? null : () => setState(() => _week = prev),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            _week == thisWeek ? context.t('menu.thisWeek') : context.t('menu.week'),
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${fmt.day(_week)} – ${fmt.day(sunday)}',
                            style: TextStyle(fontSize: 13, color: context.c.muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: context.t('menu.next'),
                      onPressed: next == null ? null : () => setState(() => _week = next),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (q.loading)
                  const LoadingState(padding: 40)
                else if (data == null)
                  ErrorState(error: q.error, onRetry: q.reload)
                else ...[
                  if (file != null) ...[_PaperMenu(file: file), const SizedBox(height: 16)],
                  if (days.any((d) => d['date'] == today()))
                    Builder(
                      builder: (_) {
                        _scrollToToday();
                        return const SizedBox.shrink();
                      },
                    ),
                  if (days.isEmpty && file == null)
                    EmptyState(text: context.t('menu.empty'))
                  else
                    for (final day in days) ...[
                      if (day['date'] == today()) SizedBox(key: _todayKey, height: 0),
                      SectionTitle(
                        day['date'] == today()
                            ? '${context.t('common.today')} · ${fmt.dayLong(day['date'])}'
                            : fmt.dayLong(day['date']),
                      ),
                      _DayMeals(
                        date: '${day['date']}',
                        meals: {for (final (meal, m) in mealsOf(data, '${day['date']}')) meal: m},
                      ),
                      const SizedBox(height: 16),
                    ],
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A day: four cards, two by two (breakfast, lunch, snack, dinner), each with
/// its dishes; a meal the school didn't serve says so.
class _DayMeals extends StatelessWidget {
  const _DayMeals({required this.date, required this.meals});
  final String date;
  final Map<String, Json> meals;

  @override
  Widget build(BuildContext context) {
    Widget pair(String a, String b) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: MealCard(date: date, meal: a, data: meals[a]),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: MealCard(date: date, meal: b, data: meals[b]),
          ),
        ],
      ),
    );
    return Column(children: [pair(kMeals[0], kMeals[1]), const SizedBox(height: 10), pair(kMeals[2], kMeals[3])]);
  }
}

/// One meal of the day as a card: its name, then the dishes.
class MealCard extends StatelessWidget {
  const MealCard({super.key, required this.date, required this.meal, required this.data});
  final String date;
  final String meal;
  final Json? data;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dishes = data == null ? const <String>[] : dishesOf(data!, context.lang);
    final photo = Uri.tryParse('${data?['photo_url'] ?? ''}');
    final hasPhoto = photo != null && photo.isScheme('https');
    final card = Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_mealIcons[meal], size: 18, color: c.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  context.t('menu.meal.$meal'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.accentInk),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (dishes.isEmpty)
            Text('—', style: TextStyle(fontSize: 14, color: c.muted))
          else
            for (final d in dishes) Text(d, style: const TextStyle(fontSize: 14, height: 1.4)),
          if (hasPhoto) ...[const SizedBox(height: 6), const _HasPhoto()],
        ],
      ),
    );
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: data == null
          ? card
          : InkWell(
              onTap: () => openPage(context, MealPage(date: date, meal: meal, data: data!)),
              child: card,
            ),
    );
  }
}

/// A meal on its own page: the day, every dish, and the cook's photo.
class MealPage extends StatelessWidget {
  const MealPage({super.key, required this.date, required this.meal, required this.data});
  final String date;
  final String meal;
  final Json data;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dishes = dishesOf(data, context.lang);
    final photo = Uri.tryParse('${data['photo_url'] ?? ''}');
    final url = photo != null && photo.isScheme('https') ? photo.toString() : null;
    return SubPage(
      title: context.t('menu.meal.$meal'),
      subtitle: Fmt(context.lang).dayLong(date),
      refresh: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          if (url != null) ...[
            GestureDetector(
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _PhotoView(url: url))),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: Image.network(
                    url,
                    fit: BoxFit.cover,
                    loadingBuilder: (_, image, progress) => progress == null
                        ? image
                        : ColoredBox(
                            color: c.sunken,
                            child: const Center(child: CircularProgressIndicator()),
                          ),
                    errorBuilder: (_, _, _) => ColoredBox(
                      color: c.sunken,
                      child: Icon(Icons.broken_image_outlined, color: c.muted, size: 40),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (dishes.isEmpty)
            Text('—', style: TextStyle(color: c.muted))
          else
            PanelList(
              children: [
                for (final d in dishes)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Row(
                      children: [
                        Icon(_mealIcons[meal], size: 18, color: c.accent),
                        const SizedBox(width: 12),
                        Expanded(child: Text(d, style: const TextStyle(fontSize: 16))),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// On a card: the cook added a photo (it opens with the meal).
class _HasPhoto extends StatelessWidget {
  const _HasPhoto();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.image_outlined, size: 16, color: c.accent),
        const SizedBox(width: 4),
        Text(
          context.t('menu.photo'),
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.accentInk),
        ),
      ],
    );
  }
}

class _PhotoView extends StatelessWidget {
  const _PhotoView({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      leading: const CloseButton(),
    ),
    body: InteractiveViewer(
      maxScale: 5,
      child: Center(
        child: Image.network(
          url,
          errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48),
        ),
      ),
    ),
  );
}

/// The chef's paper menu, opened full screen inside the app.
class _PaperMenu extends StatelessWidget {
  const _PaperMenu({required this.file});
  final Json file;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final uri = Uri.tryParse('${file['url'] ?? ''}');
    if (uri == null || !uri.isScheme('https')) return const SizedBox.shrink();
    final pdf = file['type'] == 'application/pdf';
    return Panel(
      child: ListTile(
        leading: Icon(pdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined, color: c.accent),
        title: Text(context.t('menu.paper'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
        trailing: Icon(Icons.chevron_right, color: c.muted),
        onTap: () => PaperMenuViewer.open(context, uri: uri, pdf: pdf),
      ),
    );
  }
}
