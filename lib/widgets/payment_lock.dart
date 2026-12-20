import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../screens/absence_screen.dart';
import '../screens/chat_screen.dart';
import '../screens/tuition_screen.dart';
import '../state/children.dart';
import '../state/payments.dart';
import '../state/settings.dart';
import '../util/dates.dart';
import 'common.dart';
import 'theme.dart';

/// Says that a child's tuition is late and when the app closes, or that the
/// school gave more time. Nothing while all is well.
class PaymentNotice extends StatelessWidget {
  const PaymentNotice({
    super.key,
    required this.child,
    required this.status,
    this.named = false,
    this.showOwed = true,
    this.onTap,
  });
  final Child child;
  final PaymentStatus status;

  /// With more than one child, say whose tuition it is.
  final bool named;
  final bool showOwed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final f = Fmt(context.lang);
    final String title, text;
    if (status.locked) {
      title = context.t('payment.locked');
      text = context.t('payment.lockedShort');
    } else if (status.warned) {
      title = context.t('payment.unpaid');
      final date = status.lockDate == null ? '' : f.day(status.lockDate!);
      text = switch (status.daysLeft) {
        null || <= 0 => context.t('payment.anyTime'),
        1 => context.t('payment.tomorrow', {'date': date}),
        final days => context.t('payment.inDays', {'days': days, 'date': date}),
      };
    } else if (status.extraTimeUntil case final until?) {
      title = context.t('payment.extraTime', {'date': f.day(until)});
      text = context.t('payment.extraTimeHint');
    } else {
      return const SizedBox.shrink();
    }
    final late = status.locked || status.warned;
    final color = late ? scoreColor(context, status.locked || (status.daysLeft ?? 0) <= 3 ? 0 : 50) : context.c.accent;
    final owed = status.owed ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Color.alphaBlend(color.withValues(alpha: 0.14), context.c.surface),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(status.locked ? Icons.lock_outline : Icons.schedule, size: 22, color: color),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        named ? '${child.shortName}: ${title[0].toLowerCase()}${title.substring(1)}' : title,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(text, style: const TextStyle(fontSize: 14, height: 1.35)),
                      if (showOwed && late && owed > 0) ...[
                        const SizedBox(height: 6),
                        Text(
                          context.t('tuition.leftShort', {'amount': money(context, owed)}),
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ],
                  ),
                ),
                if (onTap != null) Icon(Icons.chevron_right, size: 20, color: context.c.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// On Home: every child whose tuition is late, whichever child is open.
class PaymentNotices extends StatelessWidget {
  const PaymentNotices({super.key, this.except, this.top = 0});

  /// The open child, whose tuition card on Home already says it.
  final int? except;

  /// Space above, only when there is a notice to show.
  final double top;

  @override
  Widget build(BuildContext context) {
    final children = context.watch<Children>();
    final payments = context.watch<Payments>();
    final late = [
      for (final child in children.list)
        if (payments.of(child.id) case final s when child.id != except && (s.warned || s.locked)) (child, s),
    ];
    if (late.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        SizedBox(height: top),
        for (final (child, s) in late)
          PaymentNotice(
            child: child,
            status: s,
            named: children.list.length > 1,
            // Without amounts there is no page to open.
            onTap: s.owed == null
                ? null
                : () {
                    children.select(child.id);
                    openPage(context, const TuitionScreen());
                  },
          ),
      ],
    );
  }
}

/// In place of the tabs the school closed for this child.
class PaymentLocked extends StatefulWidget {
  const PaymentLocked({super.key, required this.child, required this.status});
  final Child child;
  final PaymentStatus status;
  @override
  State<PaymentLocked> createState() => _PaymentLockedState();
}

class _PaymentLockedState extends State<PaymentLocked> {
  bool _checking = false;

  Future<void> _check() async {
    final payments = context.read<Payments>();
    final messenger = ScaffoldMessenger.of(context);
    final still = tr(context.read<Settings>().language, 'payment.stillLocked');
    setState(() => _checking = true);
    await payments.refresh([widget.child.id]);
    if (!mounted) return;
    setState(() => _checking = false);
    if (payments.of(widget.child.id).locked) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(still)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final f = Fmt(context.lang);
    final status = widget.status;
    // The student's own login: the money and the chat are the parents'.
    final parent = status.owed != null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 28, 16, 24),
      children: [
        Icon(Icons.lock_outline, size: 48, color: scoreColor(context, 0)),
        const SizedBox(height: 12),
        Text(
          context.t('payment.locked'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          context.t(parent ? 'payment.lockedText' : 'payment.lockedStudent', {'name': widget.child.shortName}),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, height: 1.4, color: c.muted),
        ),
        const SizedBox(height: 20),
        if (parent) ...[
          Panel(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.t('tuition.left'), style: TextStyle(fontSize: 13, color: c.muted)),
                const SizedBox(height: 2),
                Text(money(context, status.owed), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                for (final m in status.months) LabelValue(label: f.month(m.month), value: money(context, m.left)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => openPage(context, const TuitionScreen()),
            child: Text(context.t('payment.open')),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => openPage(context, ChatScreen(personId: widget.child.id)),
            child: Text(context.t('payment.chat')),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => openPage(context, const AbsenceScreen()),
            child: Text(context.t('absence.title')),
          ),
          const SizedBox(height: 10),
        ],
        TextButton(
          onPressed: _checking ? null : _check,
          child: Text(context.t(_checking ? 'payment.checking' : 'payment.check')),
        ),
      ],
    );
  }
}
