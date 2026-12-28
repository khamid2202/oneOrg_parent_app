import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/parent_api.dart';
import '../l10n/l10n.dart';
import '../state/children.dart';
import '../state/payments.dart';
import '../widgets/common.dart';
import '../widgets/query.dart';
import '../widgets/theme.dart';
import 'absence_screen.dart';
import 'attendance_screen.dart';
import 'gate_screen.dart';
import 'homework_screen.dart';
import 'menu_screen.dart';
import 'more_screens.dart';
import 'summary_screen.dart';
import 'tuition_screen.dart';

/// The Yana tab: every page that isn't a tab of its own.
class MoreTab extends StatelessWidget {
  const MoreTab({super.key});

  @override
  Widget build(BuildContext context) {
    final child = context.watch<Children>().child!;
    final locked = context.watch<Payments>().of(child.id).locked;
    return Query<Map<String, dynamic>>(
      cacheKey: TuitionScreen.cacheKey(child.id),
      load: () => context.read<ParentApi>().invoices(child.id),
      builder: (context, tuition) => PullToRefresh(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            PageTitle(context.t('nav.more')),
            const SizedBox(height: 12),
            // What the school closed for unpaid tuition.
            if (!locked) ...[
              PanelList(
                children: [
                  _Row(Icons.event_available_outlined, 'nav.attendance', () => const AttendanceScreen()),
                  _Row(Icons.door_front_door_outlined, 'gate.title', () => const GateScreen()),
                  _Row(Icons.menu_book_outlined, 'homework.title', () => const HomeworkScreen()),
                  _Row(Icons.restaurant_menu_outlined, 'menu.title', () => const MenuScreen()),
                  _Row(Icons.insights_outlined, 'summary.title', () => const SummaryScreen()),
                  _Row(Icons.school_outlined, 'nav.exams', () => const ExamsScreen()),
                  _Row(Icons.emoji_events_outlined, 'nav.points', () => const PointsScreen()),
                  _Row(Icons.event_outlined, 'nav.calendar', () => const CalendarScreen()),
                ],
              ),
              const SizedBox(height: 16),
            ],
            PanelList(
              children: [
                _Row(Icons.event_busy_outlined, 'absence.title', () => const AbsenceScreen()),
                // Only once the school has switched it on.
                if (tuition.data?['enabled'] == true)
                  _Row(Icons.receipt_long_outlined, 'tuition.title', () => const TuitionScreen()),
              ],
            ),
            const SizedBox(height: 16),
            PanelList(children: [_Row(Icons.settings_outlined, 'nav.settings', () => const SettingsScreen())]),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.icon, this.label, this.screen);
  final IconData icon;
  final String label;
  final Widget Function() screen;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Material(
      color: Colors.transparent,
      child: ListTile(
        onTap: () => openPage(context, screen()),
        leading: Icon(icon, size: 22, color: c.accent),
        title: Text(context.t(label), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
        trailing: Icon(Icons.chevron_right, size: 20, color: c.muted),
      ),
    );
  }
}
