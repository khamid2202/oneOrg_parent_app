import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../api/parent_api.dart';
import '../l10n/l10n.dart';
import '../state/children.dart';
import '../state/payments.dart';
import '../util/dates.dart';
import '../widgets/common.dart';
import '../widgets/dombit_logo.dart';
import '../widgets/payment_lock.dart';
import '../widgets/query.dart';
import '../widgets/theme.dart';

typedef Json = Map<String, dynamic>;

List<Json> _list(Object? v) => (v as List? ?? const []).cast<Json>();

/// "1 250 000"
String groupDigits(num n) =>
    n.round().abs().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ' ');

String money(BuildContext context, Object? v) => context.t('tuition.sum', {'amount': groupDigits(asNum(v) ?? 0)});

/// The server keeps the method as staff typed it. Local product names
/// ("E-xazna", "X/R") read the same in every language.
String _method(BuildContext context, Object? method) {
  const known = ['cash', 'card', 'QR code', 'transfer', 'cheque'];
  if (method == null || method == '') return '—';
  return known.contains(method) ? context.t('tuition.method.$method') : '$method';
}

/// What an invoice is for; servers before December 2026 only send tuition's
/// description.
String _fee(BuildContext context, Json invoice) {
  final category = '${invoice['category'] ?? 'tuition_fee'}';
  if (category == 'tuition_fee') return context.t('tuition.fee.tuition');
  if (category.contains('dorm')) return context.t('tuition.fee.dorm');
  return '${invoice['description'] ?? category.replaceAll('_', ' ')}';
}

DateTime _month(Json invoice) => DateTime((invoice['year'] as num).toInt(), (invoice['month'] as num).toInt());

num _left(Json invoice) => asNum(invoice['left']) ?? 0;

enum TuitionStage { paid, reminder, late }

/// This month's tuition (every fee billed for it, dorm included), for Home.
@immutable
class TuitionMonth {
  const TuitionMonth({required this.month, required this.left});

  /// Null when nothing is billed for this month.
  static TuitionMonth? of(List<Json> invoices, DateTime now) {
    final month = DateTime(now.year, now.month);
    final rows = [for (final i in invoices) if (_month(i) == month) i];
    if (rows.isEmpty) return null;
    return TuitionMonth(month: month, left: rows.fold<num>(0, (sum, i) => sum + (_left(i) > 0 ? _left(i) : 0)));
  }

  final DateTime month;
  final num left;

  /// Paid; unpaid up to the school's warning day; late after it.
  TuitionStage stage(DateTime now, int warningDay) => left <= 0
      ? TuitionStage.paid
      : now.day < warningDay
          ? TuitionStage.reminder
          : TuitionStage.late;
}

/// The child's invoices, payments and receipts, to look at only.
class TuitionScreen extends StatefulWidget {
  const TuitionScreen({super.key});

  static String cacheKey(int childId) => 'invoices:$childId';

  @override
  State<TuitionScreen> createState() => _TuitionScreenState();
}

class _TuitionScreenState extends State<TuitionScreen> {
  @override
  void initState() {
    super.initState();
    final child = context.read<Children>().child;
    if (child != null) context.read<Payments>().refresh([child.id]);
  }

  @override
  Widget build(BuildContext context) {
    final child = context.watch<Children>().child!;
    final status = context.watch<Payments>().of(child.id);
    final api = context.read<ParentApi>();
    final c = context.c;
    return SubPage(
      title: context.t('tuition.title'),
      subtitle: child.shortName,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          PaymentNotice(child: child, status: status, showOwed: false),
          QueryView<Json>(
            cacheKey: TuitionScreen.cacheKey(child.id),
            load: () => api.invoices(child.id),
            isEmpty: (d) => d['enabled'] != true || _list(d['result']).isEmpty,
            emptyText: context.t('tuition.empty'),
            builder: (context, data, _) {
              final now = DateTime.now();
              final invoices = _list(data['result'])..sort((a, b) => _month(a).compareTo(_month(b)));
              // Billed ahead of time: not a debt yet.
              bool ahead(Json i) => _month(i).isAfter(DateTime(now.year, now.month));
              final due = [for (final i in invoices) if (_left(i) > 0 && !ahead(i)) i];
              final later = [for (final i in invoices) if (_left(i) > 0 && ahead(i)) i];
              final paid = [for (final i in invoices.reversed) if (_left(i) <= 0) i];
              final total = due.fold<num>(0, (sum, i) => sum + _left(i));
              Widget section(String title, List<Json> rows) => Padding(
                    padding: const EdgeInsets.only(top: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SectionTitle(context.t(title)),
                        PanelList(
                          children: [
                            for (final i in rows) _InvoiceRow(key: ValueKey(i['id']), invoice: i, child: child, due: due.contains(i)),
                          ],
                        ),
                      ],
                    ),
                  );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Panel(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(context.t('tuition.left'), style: TextStyle(fontSize: 13, color: c.muted)),
                        const SizedBox(height: 2),
                        Text(
                          total > 0 ? money(context, total) : context.t('tuition.nothingLeft'),
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            color: scoreColor(context, total > 0 ? 0 : 100),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (due.isNotEmpty) section('tuition.section.due', due),
                  if (later.isNotEmpty) section('tuition.section.later', later),
                  if (paid.isNotEmpty) section('tuition.section.paid', paid),
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(context.t('tuition.hint'), style: TextStyle(fontSize: 12, color: c.muted)),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _InvoiceRow extends StatelessWidget {
  const _InvoiceRow({super.key, required this.invoice, required this.child, required this.due});
  final Json invoice;
  final Child child;

  /// Owed now, not only billed ahead.
  final bool due;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final f = Fmt(context.lang);
    final left = _left(invoice);
    final paid = asNum(invoice['paid']) ?? 0;
    final required = asNum(invoice['required']) ?? 0;
    final payments = _list(invoice['payments']);
    final discount = asNum(invoice['discount_percent']) ?? 0;
    final tuition = '${invoice['category'] ?? 'tuition_fee'}' == 'tuition_fee';
    final (icon, color, text) = left > 0
        ? (
            paid > 0 ? Icons.timelapse : (due ? Icons.error_outline : Icons.schedule),
            due ? scoreColor(context, paid > 0 ? 50 : 0) : c.muted,
            context.t('tuition.leftShort', {'amount': money(context, left)}),
          )
        : (
            Icons.check_circle_outline,
            scoreColor(context, 100),
            switch (invoice['status']) {
              'Refunded' => context.t('tuition.refunded'),
              'Voucher' => context.t('tuition.voucher'),
              _ => context.t(required <= 0 ? 'tuition.free' : 'tuition.paid'),
            },
          );
    return Theme(
      // No lines of its own inside the list.
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        leading: Icon(icon, size: 22, color: color),
        title: Text(
          tuition ? f.month(_month(invoice)) : '${f.month(_month(invoice))} · ${_fee(context, invoice)}',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(text, style: TextStyle(fontSize: 13, color: color)),
        children: [
          if (discount > 0) ...[
            if (invoice['subtotal'] != null)
              LabelValue(label: context.t('tuition.subtotal'), value: money(context, invoice['subtotal'])),
            LabelValue(label: context.t('tuition.discount'), value: '${fmtNum(discount)}%'),
          ],
          LabelValue(label: context.t('tuition.required'), value: money(context, required)),
          LabelValue(label: context.t('tuition.paidAmount'), value: money(context, paid)),
          if (payments.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(context.t('tuition.payments'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.muted)),
            for (final p in payments) _PaymentRow(payment: p, invoice: invoice, child: child),
          ],
        ],
      ),
    );
  }
}

class _PaymentRow extends StatelessWidget {
  const _PaymentRow({required this.payment, required this.invoice, required this.child});
  final Json payment, invoice;
  final Child child;

  @override
  Widget build(BuildContext context) {
    final refund = payment['is_refund'] == true;
    // Servers before December 2026 send no payment number.
    final hasReceipt = payment['id'] != null;
    return InkWell(
      onTap: hasReceipt ? () => openPage(context, ReceiptScreen(payment: payment, invoice: invoice, child: child)) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Icon(Icons.receipt_long_outlined, size: 20, color: context.c.accent),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${refund ? '−' : ''}${money(context, payment['amount'])}',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    [
                      if (refund) context.t('tuition.refund'),
                      Fmt(context.lang).dayYear(dayOf(payment['date'])),
                      _method(context, payment['method']),
                    ].join(' · '),
                    style: TextStyle(fontSize: 13, color: context.c.muted),
                  ),
                ],
              ),
            ),
            if (hasReceipt) ...[
              Text(context.t('tuition.receipt'), style: TextStyle(fontSize: 13, color: context.c.accent)),
              Icon(Icons.chevron_right, size: 18, color: context.c.accent),
            ],
          ],
        ),
      ),
    );
  }
}

/// One payment, with the same lines as the receipt the cashier prints.
class ReceiptScreen extends StatelessWidget {
  const ReceiptScreen({super.key, required this.payment, required this.invoice, required this.child});
  final Json payment, invoice;
  final Child child;

  @override
  Widget build(BuildContext context) {
    final f = Fmt(context.lang);
    final refund = payment['is_refund'] == true;
    final received = DateTime.tryParse('${payment['received_at'] ?? ''}')?.toLocal();
    final amount = '${refund ? '−' : ''}${money(context, payment['amount'])}';
    String? text(Object? v) => v == null || '$v'.trim().isEmpty ? null : '$v'.trim();
    final receivedBy = text(payment['received_by']);
    final comment = text(payment['comment']);
    return SubPage(
      title: context.t('tuition.receipt'),
      subtitle: child.shortName,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Panel(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: DombitLogo(height: 52)),
                const SizedBox(height: 10),
                const Text(
                  'Dombit International School',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 16),
                Text(
                  context.t(refund ? 'tuition.receiptRefund' : 'tuition.receiptPayment'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: context.c.muted),
                ),
                const SizedBox(height: 2),
                Text(
                  amount,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
                ),
                Divider(height: 32, color: context.c.line),
                LabelValue(label: context.t('tuition.student'), value: child.fullName),
                if (child.code.isNotEmpty) LabelValue(label: context.t('tuition.code'), value: child.code),
                if (child.className.isNotEmpty) LabelValue(label: context.t('tuition.class'), value: child.className),
                LabelValue(label: context.t('tuition.for'), value: '${_fee(context, invoice)}, ${f.month(_month(invoice))}'),
                LabelValue(label: context.t('tuition.required'), value: money(context, invoice['required'])),
                LabelValue(label: context.t('tuition.method'), value: _method(context, payment['method'])),
                LabelValue(label: context.t('tuition.date'), value: f.dayYear(dayOf(payment['date']))),
                if (received != null)
                  LabelValue(
                    label: context.t('tuition.recorded'),
                    value: '${f.dayYear(received)}, ${DateFormat('HH:mm').format(received)}',
                  ),
                if (receivedBy != null) LabelValue(label: context.t('tuition.receivedBy'), value: receivedBy),
                LabelValue(label: context.t('tuition.number'), value: '${payment['id']}'),
                if (comment != null) ...[
                  const SizedBox(height: 8),
                  Text(context.t('tuition.comment'), style: TextStyle(fontSize: 14, color: context.c.muted)),
                  const SizedBox(height: 2),
                  Text(comment, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(context.t('tuition.receiptHint'), style: TextStyle(fontSize: 12, color: context.c.muted)),
          ),
        ],
      ),
    );
  }
}

class LabelValue extends StatelessWidget {
  const LabelValue({super.key, required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 4, child: Text(label, style: TextStyle(fontSize: 14, color: context.c.muted))),
            const SizedBox(width: 12),
            Expanded(
              flex: 5,
              child: Text(value, textAlign: TextAlign.end, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );
}
