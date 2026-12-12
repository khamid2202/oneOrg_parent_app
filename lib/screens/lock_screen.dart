import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../state/app_lock.dart';
import '../state/auth.dart';
import '../widgets/theme.dart';

/// Covers the whole app, pushed pages and sheets included, while it is locked.
class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;
  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> {
  late final AppLock _lock = context.read<AppLock>();
  bool _opened = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: _lock.left, onShow: _lock.cameBack);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locked = context.watch<AppLock>().locked && context.watch<Auth>().loggedIn;
    _opened = _opened || !locked;
    // Nothing is loaded before the first unlock. The shell would also ask for
    // the notification permission, which closes the fingerprint prompt.
    if (!_opened) return const _LockScreen();
    return Stack(
      children: [
        // Kept alive underneath, but neither seen, read aloud nor touched.
        ExcludeSemantics(
          excluding: locked,
          child: ExcludeFocus(excluding: locked, child: Offstage(offstage: locked, child: widget.child)),
        ),
        if (locked) const Positioned.fill(child: _LockScreen()),
      ],
    );
  }
}

class _LockScreen extends StatefulWidget {
  const _LockScreen();
  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  late final AppLifecycleListener _lifecycle;

  /// Ask as soon as the app is in front: at first, and after each time away.
  /// Not on every resume, as closing the prompt itself is one.
  bool _due = true;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onShow: () => _due = _due || !context.read<AppLock>().asking,
      onResume: _askIfDue,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) _askIfDue();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _askIfDue() {
    if (!_due) return;
    _due = false;
    _unlock();
  }

  void _unlock() {
    if (!mounted) return;
    final lang = Localizations.localeOf(context).languageCode;
    context.read<AppLock>().unlock(tr(lang, 'lock.reason'));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Material(
      color: c.page,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Icon(Icons.lock_outline, size: 56, color: c.accent),
              const SizedBox(height: 16),
              Text(
                context.t('lock.title'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              FilledButton(onPressed: _unlock, child: Text(context.t('lock.unlock'))),
              const SizedBox(height: 8),
              TextButton(onPressed: () => context.read<Auth>().logout(), child: Text(context.t('auth.logOut'))),
            ],
          ),
        ),
      ),
    );
  }
}
