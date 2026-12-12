import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/parent_api.dart';
import '../l10n/l10n.dart';
import '../state/children.dart';
import '../state/payments.dart';
import '../state/push.dart';
import '../state/query_cache.dart';
import '../util/dates.dart';
import '../widgets/common.dart';
import '../widgets/payment_lock.dart';
import '../widgets/query.dart';
import '../widgets/states.dart';
import '../widgets/theme.dart';
import 'absence_screen.dart';
import 'attendance_screen.dart';
import 'chat_screen.dart';
import 'grades_screen.dart';
import 'home_screen.dart';
import 'more_screens.dart';
import 'more_tab.dart';
import 'schedule_screen.dart';
import 'summary_screen.dart';

/// Unread notifications (the bell) and chat messages (the Messages tab) over
/// all children.
class Unread extends ChangeNotifier {
  Unread(this._api);
  final ParentApi _api;
  int count = 0;
  int chat = 0;
  int get total => count + chat;
  Timer? _timer;

  void start(List<Child> children) {
    _timer?.cancel();
    refresh(children);
    _timer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => refresh(children),
    );
  }

  Future<void> refresh(List<Child> children) async {
    final (counts, inChats) = await (
      Future.wait(
        children.map(
          (c) => _api
              .unreadCount(c.id)
              .then((r) => (r['unread_count'] as num?)?.toInt() ?? 0)
              .catchError((Object _) => 0),
        ),
      ),
      _api
          .chatThreads()
          .then((r) => (r['result'] as List? ?? const [])
              .fold<int>(0, (n, t) => n + (((t as Map)['unread_count'] as num?)?.toInt() ?? 0)))
          // No chat on this server, or offline.
          .catchError((Object _) => 0),
    ).wait;
    count = counts.fold(0, (a, b) => a + b);
    chat = inChats;
    notifyListeners();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    count = 0;
    chat = 0;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  /// Asks the open shell to show a tab ([kTabGrades]…), for what isn't the
  /// shell itself but links to a tab.
  static final tabRequest = ValueNotifier<int?>(null);

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;

  late final Push _push = context.read<Push>();
  late final Unread _unread = context.read<Unread>();
  late final AppLifecycleListener _lifecycle;
  int _lastUnread = 0;

  @override
  void initState() {
    super.initState();
    final children = context.read<Children>();
    _push.onMessage = _onPush;
    Shell.tabRequest.addListener(_onTabRequest);
    _unread.addListener(_onUnread);
    _lastUnread = _unread.total;
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    children.load().then((_) {
      if (!mounted) return;
      context.read<Unread>().start(children.list);
      context.read<Payments>().start([for (final c in children.list) c.id]);
      _push.enableFor([for (final c in children.list) c.id]);
      // Only now can a tapped push pick its child; one that came earlier waited.
      _push.onOpen = _openFromPush;
      _push.takePendingOpen(_openFromPush);
    });
  }

  @override
  void dispose() {
    Shell.tabRequest.removeListener(_onTabRequest);
    _unread.removeListener(_onUnread);
    _lifecycle.dispose();
    _push
      ..onOpen = null
      ..onMessage = null;
    super.dispose();
  }

  /// Back from the background, maybe hours or a day later.
  void _onResume() {
    if (!mounted) return;
    context.read<QueryCache>().refresh();
    final children = context.read<Children>().list;
    _unread.refresh(children);
    context.read<Payments>().refresh([for (final c in children) c.id]);
    // Rebuilds the tabs if the day changed.
    setState(() {});
  }

  /// New notifications mean new grades, attendance… also without push.
  void _onUnread() {
    final more = _unread.total > _lastUnread;
    _lastUnread = _unread.total;
    if (more && mounted) context.read<QueryCache>().refresh();
  }

  void _onTabRequest() {
    final tab = Shell.tabRequest.value;
    if (tab == null || !mounted) return;
    Shell.tabRequest.value = null;
    Navigator.of(context).popUntil((r) => r.isFirst);
    _goTo(tab);
    // The tab may be the one already open underneath.
    context.read<QueryCache>().refresh();
  }

  /// A push was tapped: switch to that child and show what it is about.
  void _openFromPush(PushTap tap) {
    if (!mounted) return;
    final children = context.read<Children>();
    final personId = tap.personId;
    final known = personId != null && children.list.any((c) => c.id == personId);
    if (known) children.select(personId);
    _onPush(personId);
    Navigator.of(context).popUntil((r) => r.isFirst);
    _goTo(tap.type == 'chat' ? kTabMessages : 0);
    // Home says it all: the warning, or that the app is closed.
    if (tap.type == 'payment') return;
    if (known && tap.type != 'chat' && context.read<Payments>().of(personId).locked) {
      if (tap.type.startsWith('absence')) openPage(context, const AbsenceScreen());
      return;
    }
    switch (tap.type) {
      case 'chat':
        if (known) openPage(context, ChatScreen(personId: personId));
      case 'weekly' || 'daily':
        openPage(context, const SummaryScreen());
      case 'gate':
        openPage(context, const AttendanceScreen());
      default:
        openPage(context, const NotificationsScreen());
    }
  }

  /// A push arrived: the badge, that child's inbox and the chats are out of date.
  void _onPush(int? personId) {
    if (!mounted) return;
    final children = context.read<Children>().list;
    context.read<Unread>().refresh(children);
    context.read<Payments>().refresh([for (final c in children) c.id]);
    // The inbox holds every child's notifications, so any push makes it stale.
    context.read<QueryCache>().refresh();
  }

  void _goTo(int tab) => setState(() => _tab = tab);

  static Widget _badge(int unread, Widget icon) => Badge(isLabelVisible: unread > 0, label: Text(unread > 99 ? '99+' : '$unread'), child: icon);

  @override
  Widget build(BuildContext context) {
    final children = context.watch<Children>();
    final child = children.child;
    final unread = context.watch<Unread>();

    Widget body;
    if (children.loading) {
      body = const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: LoadingState());
    } else if (children.error != null && children.list.isEmpty) {
      body = ErrorState(error: children.error, onRetry: children.load);
    } else if (child == null) {
      body = EmptyState(
        text: context.t('children.none'),
        icon: Icons.family_restroom,
      );
    } else {
      final payment = context.watch<Payments>().of(child.id);
      final closed = payment.locked ? PaymentLocked(key: ValueKey(child.id), child: child, status: payment) : null;
      final pages = [
        closed ?? HomeScreen(onOpen: _goTo),
        closed ?? const ScheduleScreen(),
        closed ?? const GradesScreen(),
        const ChatsTab(),
        const MoreTab(),
      ];
      body = IndexedStack(
        // A new day starts the tabs afresh: their date ranges follow today.
        key: ValueKey(today()),
        index: _tab,
        children: [
          for (final (i, page) in pages.indexed) TabShown(shown: i == _tab, child: page),
        ],
      );
    }

    final tabs = [
      (Icons.home_outlined, Icons.home, 'nav.home'),
      (Icons.calendar_month_outlined, Icons.calendar_month, 'nav.schedule'),
      (Icons.star_outline, Icons.star, 'nav.grades'),
      (Icons.chat_bubble_outline, Icons.chat_bubble, 'nav.messages'),
      (Icons.menu, Icons.menu, 'nav.more'),
    ];

    return PopScope(
      // Back on an inner tab goes Home; only Home closes the app.
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goTo(0);
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 16,
          toolbarHeight: 60,
          title: const ChildSwitcher(),
          actions: [
            if (child != null)
              IconButton(
                tooltip: context.t('nav.notifications'),
                onPressed: () => openPage(context, const NotificationsScreen()),
                icon: _badge(unread.count, const Icon(Icons.notifications_none_rounded)),
              ),
            const SizedBox(width: 4),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Divider(height: 1, thickness: 1, color: context.c.line),
          ),
        ),
        body: body,
        // Five labels in one row: large text would break the words apart.
        bottomNavigationBar: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1,
          child: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: _goTo,
            destinations: [
              for (final (i, (icon, selected, key)) in tabs.indexed)
                NavigationDestination(
                  icon: _badge(i == kTabMessages ? unread.chat : 0, Icon(icon)),
                  selectedIcon: _badge(i == kTabMessages ? unread.chat : 0, Icon(selected)),
                  label: context.t(key),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The open child's name and class. With more than one child, a switch
/// button moves to the next child, wrapping round after the last.
class ChildSwitcher extends StatelessWidget {
  const ChildSwitcher({super.key});
  @override
  Widget build(BuildContext context) {
    final children = context.watch<Children>();
    final child = children.child;
    if (child == null) return const SizedBox.shrink();
    final list = children.list;

    final current = Row(
      children: [
        Expanded(
          // A ticker: the next child rolls up from below, the old one leaves upward.
          child: ClipRect(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 550),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.centerLeft,
                children: [...previous, ?current],
              ),
              transitionBuilder: (widget, animation) {
                // The leaving child's animation runs 1 → 0, so its tween starts
                // above: it slides from 0 up to -1 as it goes.
                final incoming = widget.key == ValueKey(child.id);
                final offset = Tween<Offset>(
                  begin: incoming ? const Offset(0, 1) : const Offset(0, -1),
                  end: Offset.zero,
                ).animate(animation);
                return SlideTransition(
                  position: offset,
                  child: FadeTransition(opacity: animation, child: widget),
                );
              },
              child: Row(
                key: ValueKey(child.id),
                children: [
                  Avatar(name: child.fullName, url: child.picture, size: 36),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          child.fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (child.className.isNotEmpty)
                          Text(
                            child.className,
                            style: TextStyle(
                              fontSize: 12,
                              color: context.c.muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (list.length > 1) ...[
          const SizedBox(width: 4),
          Icon(Icons.keyboard_arrow_down, color: context.c.accent),
        ],
      ],
    );
    if (list.length < 2) return current;

    // Tapping the child opens a list of all children to pick from.
    return PopupMenuButton<int>(
      tooltip: context.t('children.switch'),
      position: PopupMenuPosition.under,
      offset: const Offset(0, 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      onSelected: children.select,
      itemBuilder: (_) => [
        for (final c in list)
          PopupMenuItem<int>(
            value: c.id,
            child: Row(
              children: [
                Avatar(name: c.fullName, url: c.picture, size: 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(c.fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      if (c.className.isNotEmpty)
                        Text(c.className, style: TextStyle(fontSize: 12, color: context.c.muted)),
                    ],
                  ),
                ),
                if (c.id == child.id) ...[
                  const SizedBox(width: 8),
                  Icon(Icons.check, size: 20, color: context.c.accent),
                ],
              ],
            ),
          ),
      ],
      child: current,
    );
  }
}
