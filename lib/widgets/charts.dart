import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../util/dates.dart';
import 'common.dart' show scoreColor;
import 'theme.dart';

void _text(
  Canvas canvas,
  String s,
  Offset at,
  double size,
  Color color, {
  double width = 40,
  TextAlign align = TextAlign.left,
  bool bold = false,
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: s,
      style: TextStyle(
        fontFamily: kFont,
        fontSize: size,
        color: color,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
      ),
    ),
    textAlign: align,
    textDirection: TextDirection.ltr,
  )..layout(minWidth: width, maxWidth: width);
  tp.paint(canvas, at);
}

/// Two periods of daily values as paired columns: the period before pale on
/// the left, this one solid on the right, always on a 0–100 scale.
/// Tap a day to read both values.
class WeekBarChart extends StatefulWidget {
  const WeekBarChart({
    super.key,
    required this.current,
    required this.previous,
    required this.labels,
    required this.ink,
    this.todayIndex,
    this.height = 150,
    this.labelEvery = 1,
    this.unit = '',
  });

  final List<double?> current, previous;
  final List<String> labels;
  final Color ink;
  final int? todayIndex;
  final double height;
  final int labelEvery;
  final String unit;

  @override
  State<WeekBarChart> createState() => _WeekBarChartState();
}

class _WeekBarChartState extends State<WeekBarChart> {
  int? _selected;

  void _pick(Offset local, double width) {
    final n = widget.labels.length;
    if (n == 0) return;
    final slot = (width - _BarPainter.left - _BarPainter.right) / n;
    final i = ((local.dx - _BarPainter.left) / slot).floor().clamp(0, n - 1);
    setState(() => _selected = _selected == i ? null : i);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _pick(d.localPosition, box.maxWidth),
        child: TweenAnimationBuilder<double>(
          // Columns grow from the baseline when first shown.
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 800),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) => CustomPaint(
            size: Size(box.maxWidth, widget.height),
            painter: _BarPainter(
              current: widget.current,
              previous: widget.previous,
              labels: widget.labels,
              ink: widget.ink,
              todayIndex: widget.todayIndex,
              labelEvery: widget.labelEvery,
              selected: _selected,
              progress: t,
              unit: widget.unit,
            ),
          ),
        ),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter({
    required this.current,
    required this.previous,
    required this.labels,
    required this.ink,
    required this.todayIndex,
    required this.labelEvery,
    required this.selected,
    required this.progress,
    required this.unit,
  });

  static const left = 26.0, right = 4.0, top = 10.0, bottom = 22.0;

  final List<double?> current, previous;
  final List<String> labels;
  final Color ink;
  final int? todayIndex, selected;
  final int labelEvery;
  final double progress;
  final String unit;

  @override
  void paint(Canvas canvas, Size size) {
    final n = labels.length;
    if (n == 0) return;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    final slot = w / n;
    double y(double v) => top + h * (1 - v.clamp(0, 100) / 100);

    // Recessive grid; bars always start at zero.
    final grid = Paint()
      ..color = ink.withValues(alpha: 0.14)
      ..strokeWidth = 1;
    for (final v in [0.0, 50.0, 100.0]) {
      canvas.drawLine(Offset(left, y(v)), Offset(size.width - right, y(v)), grid);
      _text(
        canvas,
        v.round().toString(),
        Offset(0, y(v) - 6),
        10,
        ink.withValues(alpha: 0.6),
        width: left - 6,
        align: TextAlign.right,
      );
    }

    // A pair per day: 2px apart, the pair narrower than its slot.
    final dense = n > 10;
    final gap = dense ? 1.0 : 2.0;
    final pair = math.min(slot * (dense ? 0.8 : 0.62), 40.0);
    final bw = (pair - gap) / 2;
    final sel = selected;

    void bar(double x, double? v, Color color, {double? width}) {
      if (v == null) return;
      // A zero still shows as a stub on the baseline.
      final y0 = math.min(y(v * progress), top + h - 2);
      final r = Radius.circular(math.min(4, (width ?? bw) / 2));
      canvas.drawRRect(
        RRect.fromRectAndCorners(Rect.fromLTRB(x, y0, x + (width ?? bw), top + h), topLeft: r, topRight: r),
        Paint()..color = color,
      );
    }

    for (var i = 0; i < n; i++) {
      final cx = left + slot * (i + 0.5);
      final dim = sel != null && sel != i ? 0.4 : 1.0;
      final p = previous[i], c = current[i];
      if (dense && (p == null || c == null)) {
        // Over 30 days a day rarely has both: give the one bar the whole pair.
        bar(cx - pair / 2, p, ink.withValues(alpha: 0.38 * dim), width: pair);
        bar(cx - pair / 2, c, ink.withValues(alpha: dim), width: pair);
      } else {
        bar(cx - pair / 2, p, ink.withValues(alpha: 0.38 * dim));
        bar(cx - pair / 2 + bw + gap, c, ink.withValues(alpha: dim));
      }

      final today = i == todayIndex;
      if (i % labelEvery != 0 && !today && i != n - 1) continue;
      _text(
        canvas,
        labels[i],
        Offset(cx - 16, size.height - 15),
        11,
        ink.withValues(alpha: today || i == sel ? 1 : 0.65),
        width: 32,
        align: TextAlign.center,
        bold: today || i == sel,
      );
    }

    // Tapped day: both values.
    if (sel != null && progress == 1) {
      final now = current[sel], before = previous[sel];
      final lines = [
        labels[sel],
        if (now != null) '■ ${now.round()}$unit',
        if (before != null) '□ ${before.round()}$unit',
      ];
      if (lines.length > 1) {
        final tp = TextPainter(
          text: TextSpan(
            // The box is white in both themes, so its text is always dark.
            style: TextStyle(fontFamily: kFont, fontSize: 12, color: AppColors.light.ink, height: 1.35),
            children: [
              TextSpan(
                text: lines.first,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              for (final l in lines.skip(1)) TextSpan(text: '\n$l'),
            ],
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final cx = left + slot * (sel + 0.5);
        final boxW = tp.width + 16, boxH = tp.height + 10;
        var bx = cx + pair / 2 + 6;
        if (bx + boxW > size.width) bx = cx - pair / 2 - 6 - boxW;
        final r = RRect.fromRectAndRadius(Rect.fromLTWH(bx, top, boxW, boxH), const Radius.circular(8));
        canvas.drawRRect(r.shift(const Offset(0, 2)), Paint()..color = Colors.black.withValues(alpha: 0.12));
        canvas.drawRRect(r, Paint()..color = Colors.white);
        tp.paint(canvas, Offset(bx + 8, top + 5));
      }
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.progress != progress ||
      old.selected != selected ||
      old.current != current ||
      old.previous != previous ||
      old.ink != ink;
}

/// One row per subject: this week's average as a solid bar over last week's
/// as a pale one, with the change at the end.
class SubjectCompareBars extends StatelessWidget {
  const SubjectCompareBars({super.key, required this.rows, this.onTap});

  final List<({String name, double? now, double? before})> rows;
  final void Function(int index)? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      children: [
        for (final (i, r) in rows.indexed)
          InkWell(
            onTap: onTap == null ? null : () => onTap!(i),
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  SizedBox(
                    // Grows with the phone's text size, so names don't break.
                    width: MediaQuery.textScalerOf(context).scale(96),
                    child: Text(
                      r.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.ink),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Bar(value: r.now, color: c.accent, delay: i * 70),
                        const SizedBox(height: 3),
                        _Bar(value: r.before, color: c.accent.withValues(alpha: 0.38), delay: i * 70, thin: true),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 30,
                    child: Text(
                      // No grade yet this week: last week's score, greyed.
                      r.now != null ? '${r.now!.round()}' : (r.before != null ? '${r.before!.round()}' : '—'),
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: r.now == null ? c.muted.withValues(alpha: 0.7) : c.ink,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 46,
                    child: DeltaText(now: r.now, before: r.before, align: TextAlign.right),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.value, required this.color, required this.delay, this.thin = false});
  final double? value;
  final Color color;
  final int delay;
  final bool thin;

  @override
  Widget build(BuildContext context) {
    final target = ((value ?? 0) / 100).clamp(0.0, 1.0);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: target),
      duration: Duration(milliseconds: 700 + delay),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) => FractionallySizedBox(
        widthFactor: math.max(t, value == null ? 0 : 0.02),
        child: Container(
          height: thin ? 6 : 10,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
        ),
      ),
    );
  }
}

/// "▲ 6" in green, "▼ 3" in red, "=" when level; nothing without both weeks.
class DeltaText extends StatelessWidget {
  const DeltaText({
    super.key,
    required this.now,
    required this.before,
    this.align = TextAlign.left,
    this.suffix = '',
    this.level = '=',
  });
  final double? now, before;
  final TextAlign align;
  final String suffix;

  /// Shown when nothing changed.
  final String level;

  @override
  Widget build(BuildContext context) {
    if (now == null || before == null) return const SizedBox.shrink();
    final d = (now! - before!).round();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final up = dark ? const Color(0xFF34D399) : const Color(0xFF059669);
    final down = dark ? const Color(0xFFFB7185) : const Color(0xFFE11D48);
    final text = d == 0 ? level : '${d > 0 ? '▲' : '▼'} ${d.abs()}$suffix';
    return Text(
      text,
      textAlign: align,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: d == 0 ? context.c.muted : (d > 0 ? up : down),
      ),
    );
  }
}

/// The filled headline card: a big number, its change against the period
/// before, and a [WeekBarChart] of both periods underneath.
class HeroChartCard extends StatelessWidget {
  const HeroChartCard({
    super.key,
    required this.title,
    required this.value,
    required this.loading,
    required this.unit,
    required this.current,
    required this.previous,
    required this.labels,
    required this.currentLabel,
    required this.previousLabel,
    required this.changeLabel,
    this.before,
    this.badge,
    this.note,
    this.todayIndex,
    this.labelEvery = 1,
    this.changeSuffix = '',
    this.onTap,
    this.chart = true,
  });

  final String title, unit, currentLabel, previousLabel, changeLabel, changeSuffix;
  final double? value, before;
  final bool loading;
  final String? badge, note;
  final List<double?>? current, previous;
  final List<String> labels;
  final int? todayIndex;
  final int labelEvery;
  final VoidCallback? onTap;

  /// False keeps only the number, badge and change: over 30 days a bar a day
  /// beside the previous 30 is too dense to read (the per-day chart below has it).
  final bool chart;

  @override
  Widget build(BuildContext context) {
    const white = Colors.white;
    final cur = current, prev = previous;
    return Material(
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      color: kHeroFill,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: white.withValues(alpha: 0.8)),
                    ),
                  ),
                  if (badge != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        badge!,
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: white),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: value ?? 0),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOutCubic,
                    builder: (context, v, _) => Text(
                      value == null ? (loading ? '…' : '—') : '${v.round()}',
                      style: const TextStyle(
                        fontSize: 48,
                        height: 1.05,
                        fontWeight: FontWeight.w800,
                        color: white,
                        letterSpacing: -1,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 8),
                    child: Text(
                      unit,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: white.withValues(alpha: 0.7)),
                    ),
                  ),
                  const Spacer(),
                  if (value != null && before != null)
                    Flexible(
                      flex: 3,
                      child: _ChangePill(now: value!, before: before!, label: changeLabel, suffix: changeSuffix),
                    ),
                ],
              ),
              if (note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(note!, style: TextStyle(fontSize: 12, color: white.withValues(alpha: 0.8))),
                ),
              if (chart) ...[
                const SizedBox(height: 10),
                if (cur != null && prev != null)
                  WeekBarChart(
                    current: cur,
                    previous: prev,
                    labels: labels,
                    todayIndex: todayIndex,
                    labelEvery: labelEvery,
                    ink: white,
                    unit: unit == '%' ? '%' : '',
                  )
                else
                  const SizedBox(height: 150),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: [
                    _Legend(label: currentLabel),
                    _Legend(label: previousLabel, pale: true),
                  ],
                ),
              ] else
                const SizedBox(height: 6),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChangePill extends StatelessWidget {
  const _ChangePill({required this.now, required this.before, required this.label, required this.suffix});
  final double now, before;
  final String label, suffix;
  @override
  Widget build(BuildContext context) {
    final d = (now - before).round();
    final icon = d > 0 ? Icons.trending_up : (d < 0 ? Icons.trending_down : Icons.trending_flat);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(8, 5, 10, 5),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 16,
            color: d == 0 ? const Color(0xFF6E6A82) : (d > 0 ? const Color(0xFF059669) : const Color(0xFFE11D48)),
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              d == 0 ? context.t('dash.same') : '${d > 0 ? '+' : ''}$d$suffix $label',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1E1B2E)),
            ),
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.label, this.pale = false});
  final bool pale;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: pale ? 0.38 : 1),
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 6),
      Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: Colors.white.withValues(alpha: pale ? 0.8 : 1),
        ),
      ),
    ],
  );
}

/// One column per day, split by attendance status (bottom to top in
/// [order]), as tall as that day's lessons. Tap a column to read it.
class DailyStackedBars extends StatefulWidget {
  const DailyStackedBars({
    super.key,
    required this.days,
    required this.order,
    required this.colorOf,
    required this.describe,
    this.labelEvery = 1,
    this.height = 140,
  });

  final List<({String label, String title, Map<String, int> counts})> days;
  final List<String> order;
  final Color Function(String status) colorOf;

  /// The line shown for a tapped day, e.g. "Se, 18 noy · 5 keldi, 1 kechikdi".
  final String Function(int index) describe;
  final int labelEvery;
  final double height;

  @override
  State<DailyStackedBars> createState() => _DailyStackedBarsState();
}

class _DailyStackedBarsState extends State<DailyStackedBars> {
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final days = widget.days;
    final most = days.fold<int>(1, (m, d) => math.max(m, d.counts.values.fold(0, (a, b) => a + b)));
    final n = days.length;
    final gap = n > 10 ? 3.0 : 8.0;
    final sel = _selected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 18,
          child: Text(
            sel == null ? '' : widget.describe(sel),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: c.ink),
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: widget.height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (i, d) in days.indexed) ...[
                if (i > 0) SizedBox(width: gap),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _selected = _selected == i ? null : i),
                    child: _Column(
                      counts: d.counts,
                      order: widget.order,
                      colorOf: widget.colorOf,
                      share: d.counts.values.fold(0, (a, b) => a + b) / most,
                      dimmed: sel != null && sel != i,
                      delay: i * (n > 10 ? 15 : 60),
                      empty: c.line,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final (i, d) in days.indexed) ...[
              if (i > 0) SizedBox(width: gap),
              Expanded(
                child: Text(
                  i % widget.labelEvery == 0 || i == n - 1 ? d.label : '',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.visible,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 11,
                    color: i == sel ? c.ink : c.muted,
                    fontWeight: i == sel ? FontWeight.w700 : null,
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _Column extends StatelessWidget {
  const _Column({
    required this.counts,
    required this.order,
    required this.colorOf,
    required this.share,
    required this.dimmed,
    required this.delay,
    required this.empty,
  });
  final Map<String, int> counts;
  final List<String> order;
  final Color Function(String) colorOf;
  final double share;
  final bool dimmed;
  final int delay;
  final Color empty;

  @override
  Widget build(BuildContext context) {
    final parts = [
      for (final s in order)
        if ((counts[s] ?? 0) > 0) s,
    ];
    return LayoutBuilder(
      builder: (context, box) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: share),
        duration: Duration(milliseconds: 700 + delay),
        curve: Curves.easeOutCubic,
        builder: (context, t, _) => AnimatedOpacity(
          duration: const Duration(milliseconds: 150),
          opacity: dimmed ? 0.35 : 1,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: parts.isEmpty
                // A school day with nothing marked: a stub on the baseline.
                ? Container(
                    height: 3,
                    decoration: BoxDecoration(color: empty, borderRadius: BorderRadius.circular(2)),
                  )
                : SizedBox(
                    height: math.max(4, box.maxHeight * t),
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                      child: Column(
                        verticalDirection: VerticalDirection.up,
                        children: [
                          for (final (i, s) in parts.indexed) ...[
                            // A 2px gap between segments keeps them apart.
                            if (i > 0) const SizedBox(height: 2),
                            Expanded(
                              flex: counts[s]!,
                              child: Container(color: colorOf(s)),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Scores over time as one line on a 0–100 scale: one point per day that has
/// a score, spaced by date, so a week without lessons shows as a gap in time.
/// Tap (or drag) to read a day.
class ScoreLineChart extends StatefulWidget {
  const ScoreLineChart({super.key, required this.points, required this.start, required this.end, this.height = 180});

  /// Day and its score, oldest first.
  final List<(DateTime, double)> points;

  /// The period shown, so the line sits where its days are.
  final DateTime start, end;
  final double height;

  @override
  State<ScoreLineChart> createState() => _ScoreLineChartState();
}

class _ScoreLineChartState extends State<ScoreLineChart> {
  int? _selected;

  void _pick(Offset local, double width) {
    if (widget.points.isEmpty) return;
    var best = 0;
    var bestDx = double.infinity;
    for (final (i, p) in widget.points.indexed) {
      final dx = (_LinePainter.xOf(p.$1, widget.start, widget.end, width) - local.dx).abs();
      if (dx < bestDx) {
        bestDx = dx;
        best = i;
      }
    }
    setState(() => _selected = best);
  }

  _LinePainter _painter(BuildContext context, double width) {
    final f = Fmt(context.lang);
    return _LinePainter(
      points: widget.points,
      start: widget.start,
      end: widget.end,
      ink: context.c.ink,
      line: context.c.accent,
      surface: context.c.surface,
      colorOf: (v) => scoreColor(context, v),
      selected: _selected,
      startLabel: f.day(widget.start),
      endLabel: f.day(widget.end),
      selectedLabel: _selected == null ? null : f.day(widget.points[_selected!].$1),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (d) => _pick(d.localPosition, box.maxWidth),
      onHorizontalDragUpdate: (d) => _pick(d.localPosition, box.maxWidth),
      child: CustomPaint(size: Size(box.maxWidth, widget.height), painter: _painter(context, box.maxWidth)),
    ),
  );
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.points,
    required this.start,
    required this.end,
    required this.ink,
    required this.line,
    required this.surface,
    required this.colorOf,
    required this.selected,
    required this.startLabel,
    required this.endLabel,
    required this.selectedLabel,
  });

  static const left = 26.0, right = 10.0, top = 30.0, bottom = 22.0;

  final List<(DateTime, double)> points;
  final DateTime start, end;
  final Color ink, line, surface;
  final Color Function(double) colorOf;
  final int? selected;
  final String startLabel, endLabel;
  final String? selectedLabel;

  double x(DateTime d, double width) => xOf(d, start, end, width);

  /// Where a day sits across the chart (also used to find the tapped day).
  static double xOf(DateTime d, DateTime start, DateTime end, double width) {
    final span = end.difference(start).inDays;
    final t = span <= 0 ? 0.5 : (d.difference(start).inDays / span).clamp(0.0, 1.0);
    return left + (width - left - right) * t;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height - top - bottom;
    double y(double v) => top + h * (1 - v.clamp(0, 100) / 100);

    final grid = Paint()
      ..color = ink.withValues(alpha: 0.14)
      ..strokeWidth = 1;
    for (final v in [0.0, 50.0, 100.0]) {
      canvas.drawLine(Offset(left, y(v)), Offset(size.width - right, y(v)), grid);
      _text(
        canvas,
        v.round().toString(),
        Offset(0, y(v) - 6),
        10,
        ink.withValues(alpha: 0.5),
        width: 22,
        align: TextAlign.right,
      );
    }
    _text(canvas, startLabel, Offset(left, size.height - 14), 10, ink.withValues(alpha: 0.5), width: 60);
    _text(
      canvas,
      endLabel,
      Offset(size.width - right - 60, size.height - 14),
      10,
      ink.withValues(alpha: 0.5),
      width: 60,
      align: TextAlign.right,
    );
    if (points.isEmpty) return;

    final offsets = [for (final p in points) Offset(x(p.$1, size.width), y(p.$2))];
    // The line follows each day averaged with the days either side, so it
    // shows the trend at a glance (each day's own scores are listed below).
    final average = threeDayAverage([for (final p in points) p.$2]);
    final trend = [for (final (i, o) in offsets.indexed) Offset(o.dx, y(average[i]))];
    if (offsets.length > 1) {
      final path = smoothPath(trend);
      // A soft fill under the curve.
      canvas.drawPath(
        Path.from(path)
          ..lineTo(trend.last.dx, top + h)
          ..lineTo(trend.first.dx, top + h)
          ..close(),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [line.withValues(alpha: 0.22), line.withValues(alpha: 0)],
          ).createShader(Rect.fromLTRB(0, top, size.width, top + h)),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }

    if (selected case final i?) {
      canvas.drawLine(
        Offset(offsets[i].dx, top - 4),
        Offset(offsets[i].dx, top + h),
        Paint()
          ..color = ink.withValues(alpha: 0.25)
          ..strokeWidth = 1,
      );
    }

    // Only the line: one dot, on the line, for the day that was tapped.
    if (selected case final i?) {
      final value = average[i];
      canvas.drawCircle(trend[i], 7, Paint()..color = surface);
      canvas.drawCircle(trend[i], 5.5, Paint()..color = colorOf(value));
      if (selectedLabel != null) {
        final label = '$selectedLabel · ${value.round()}';
        const w = 110.0;
        final cx = trend[i].dx.clamp(left + w / 2, size.width - right - w / 2);
        _text(canvas, label, Offset(cx - w / 2, 4), 12, ink, width: w, align: TextAlign.center, bold: true);
      }
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.points != points ||
      old.selected != selected ||
      old.ink != ink ||
      old.line != line ||
      old.startLabel != startLabel;
}

/// A smooth curve through [p] (monotone cubic): it passes every point and
/// never bulges past its neighbours, so it doesn't show scores that weren't.
Path smoothPath(List<Offset> p) {
  final path = Path()..moveTo(p.first.dx, p.first.dy);
  if (p.length < 3) {
    for (final o in p.skip(1)) {
      path.lineTo(o.dx, o.dy);
    }
    return path;
  }
  final n = p.length;
  final slope = [for (var i = 0; i < n - 1; i++) (p[i + 1].dy - p[i].dy) / math.max(p[i + 1].dx - p[i].dx, 1e-6)];
  final m = List<double>.filled(n, 0);
  m[0] = slope[0];
  m[n - 1] = slope[n - 2];
  for (var i = 1; i < n - 1; i++) {
    m[i] = slope[i - 1] * slope[i] <= 0 ? 0 : (slope[i - 1] + slope[i]) / 2;
  }
  for (var i = 0; i < n - 1; i++) {
    if (slope[i] == 0) {
      m[i] = 0;
      m[i + 1] = 0;
      continue;
    }
    final a = m[i] / slope[i], b = m[i + 1] / slope[i];
    final r = a * a + b * b;
    if (r > 9) {
      final t = 3 / math.sqrt(r);
      m[i] = t * a * slope[i];
      m[i + 1] = t * b * slope[i];
    }
  }
  for (var i = 0; i < n - 1; i++) {
    final dx = (p[i + 1].dx - p[i].dx) / 3;
    path.cubicTo(
      p[i].dx + dx,
      p[i].dy + m[i] * dx,
      p[i + 1].dx - dx,
      p[i + 1].dy - m[i + 1] * dx,
      p[i + 1].dx,
      p[i + 1].dy,
    );
  }
  return path;
}

/// Each value averaged with its neighbours (one each side; the ends use what
/// they have).
List<double> threeDayAverage(List<double> v) => [
  for (var i = 0; i < v.length; i++)
    () {
      final from = math.max(0, i - 1), to = math.min(v.length - 1, i + 1);
      var sum = 0.0;
      for (var j = from; j <= to; j++) {
        sum += v[j];
      }
      return sum / (to - from + 1);
    }(),
];
