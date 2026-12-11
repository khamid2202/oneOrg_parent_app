import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../l10n/l10n.dart';
import 'theme.dart';

/// Grey blocks in the shape of a card and a list, until the data arrives.
class LoadingState extends StatefulWidget {
  const LoadingState({super.key, this.padding = 8});
  final double padding;
  @override
  State<LoadingState> createState() => _LoadingStateState();
}

class _LoadingStateState extends State<LoadingState> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Still when the phone asks for less motion.
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: context.t('common.loading'),
        child: FadeTransition(
          opacity: Tween(begin: 1.0, end: 0.45).animate(_pulse),
          // Cut off, not overflowing, where the space is short.
          child: SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            primary: false,
            padding: EdgeInsets.symmetric(vertical: widget.padding),
            child: Column(
              children: [
                const SkeletonBox(height: 112),
                for (var i = 0; i < 4; i++) ...[const SizedBox(height: 10), const SkeletonBox(height: 56)],
              ],
            ),
          ),
        ),
      );
}

class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, required this.height});
  final double height;
  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: BoxDecoration(color: context.c.line, borderRadius: BorderRadius.circular(16)),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.text, this.icon = Icons.inbox_outlined});
  final String text;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
        child: Column(
          children: [
            Icon(icon, size: 30, color: context.c.muted.withValues(alpha: 0.7)),
            const SizedBox(height: 8),
            Text(text, textAlign: TextAlign.center, style: TextStyle(color: context.c.muted, fontSize: 14)),
          ],
        ),
      );
}

class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.error, this.onRetry});
  final Object? error;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
        child: Column(
          children: [
            const Icon(Icons.error_outline, size: 30, color: Color(0xFFF43F5E)),
            const SizedBox(height: 8),
            Text(context.t(errorKey(error)),
                textAlign: TextAlign.center, style: TextStyle(color: context.c.muted, fontSize: 14)),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: onRetry,
                child: Text(context.t('common.retry')),
              ),
            ],
          ],
        ),
      );
}
