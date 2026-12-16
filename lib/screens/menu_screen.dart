import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/parent_api.dart';
import '../l10n/l10n.dart';
import '../state/children.dart';
import '../util/dates.dart';
import '../widgets/common.dart';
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
                      PanelList(
                        children: [
                          for (final (meal, m) in mealsOf(data, '${day['date']}')) MealRow(meal: meal, data: m),
                        ],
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

/// A meal: its name, the dishes, and the chef's photo if there is one.
class MealRow extends StatelessWidget {
  const MealRow({super.key, required this.meal, required this.data, this.short = false, this.onTap});
  final String meal;
  final Json data;

  /// Home: the dishes on one line, no photo.
  final bool short;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final lang = context.lang;
    final dishes = [for (final d in _list(data['dishes'])) dishName(d, lang)]..removeWhere((d) => d.isEmpty);
    final photo = short ? null : Uri.tryParse('${data['photo_url'] ?? ''}');
    final hasPhoto = photo != null && photo.isScheme('https');
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(_mealIcons[meal], size: 22, color: c.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.t('menu.meal.$meal'),
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.accentInk),
                    ),
                    const SizedBox(height: 2),
                    if (short)
                      Text(
                        dishes.join(', '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15),
                      )
                    else
                      for (final d in dishes) Text(d, style: const TextStyle(fontSize: 15, height: 1.4)),
                  ],
                ),
              ),
              if (hasPhoto) ...[const SizedBox(width: 12), _Photo(url: photo.toString())],
            ],
          ),
        ),
      ),
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final placeholder = Container(width: 64, height: 64, color: c.line);
    return GestureDetector(
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _PhotoView(url: url))),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.network(
          url,
          width: 64,
          height: 64,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => placeholder,
          loadingBuilder: (_, image, progress) => progress == null ? image : placeholder,
        ),
      ),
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

/// The chef's paper menu, opened in the phone's own viewer.
class _PaperMenu extends StatelessWidget {
  const _PaperMenu({required this.file});
  final Json file;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final uri = Uri.tryParse('${file['url'] ?? ''}');
    if (uri == null || !uri.isScheme('https')) return const SizedBox.shrink();
    final pdf = file['type'] == 'application/pdf';
    final failed = context.t('menu.fileFailed');
    return Panel(
      child: ListTile(
        leading: Icon(pdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined, color: c.accent),
        title: Text(context.t('menu.paper'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
        trailing: Icon(Icons.open_in_new, size: 18, color: c.muted),
        onTap: () async {
          final messenger = ScaffoldMessenger.of(context);
          final ok = await launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false);
          if (!ok) messenger.showSnackBar(SnackBar(content: Text(failed)));
        },
      ),
    );
  }
}
