import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils/on_web.dart';
import '../../core/l10n/l10n.dart';
import '../customers/presentation/customers_cubit.dart';
import '../expenses/presentation/bloc/expense_bloc.dart';
import '../inventory/presentation/inventory_cubit.dart';
import '../product/presentation/bloc/product_bloc.dart';
import '../sales/presentation/bloc/sales_bloc.dart';
import 'reminder_service.dart';
import 'reminders.dart';

/// Keeps the planned reminders up to date while the app is open, and opens
/// the reminders screen when a notification is tapped.
class ReminderWatcher extends StatefulWidget {
  final GoRouter router;
  final Widget child;

  const ReminderWatcher({super.key, required this.router, required this.child});

  @override
  State<ReminderWatcher> createState() => _ReminderWatcherState();
}

class _ReminderWatcherState extends State<ReminderWatcher> {
  /// Long enough for a sale and everything it changes to settle.
  static const _wait = Duration(seconds: 5);

  final _subscriptions = <StreamSubscription<Object?>>[];
  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  bool _wantsOpen = false;

  @override
  void initState() {
    super.initState();
    for (final Stream<Object?> s in [
      context.read<ProductBloc>().stream,
      context.read<SalesBloc>().stream,
      context.read<CustomersCubit>().stream,
      context.read<InventoryCubit>().stream,
      context.read<ExpenseBloc>().stream,
    ]) {
      _subscriptions.add(s.listen((_) => _soon()));
    }
    ReminderSettings.changes.addListener(_soon);
    L10n.language.addListener(_soon);
    _lifecycle = AppLifecycleListener(onResume: _soon, onPause: _now);
    _soon();
    if (!onComputer) _listenForTaps();
  }

  @override
  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    ReminderSettings.changes.removeListener(_soon);
    L10n.language.removeListener(_soon);
    widget.router.routerDelegate.removeListener(_openIfReady);
    _lifecycle.dispose();
    _timer?.cancel();
    super.dispose();
  }

  void _soon() {
    _timer?.cancel();
    _timer = Timer(_wait, _refresh);
  }

  /// Leaving the app: don't lose a change that was still waiting.
  void _now() {
    if (_timer?.isActive ?? false) {
      _timer!.cancel();
      _refresh();
    }
  }

  void _refresh() {
    if (!mounted) return;
    // Nothing loaded yet would look like nothing to remind about.
    final status = context.read<ProductBloc>().state.status;
    if (status == ProductStatus.initial || status == ProductStatus.loading) {
      return;
    }
    ReminderService.refresh(ReminderData.of(context, listen: false));
  }

  Future<void> _listenForTaps() async {
    try {
      final opened = await ReminderService.notifier.start(_open);
      if (opened) _open();
    } catch (e) {
      debugPrint('Notifications are not available: $e');
    }
  }

  void _open() {
    if (!mounted) return;
    _wantsOpen = true;
    widget.router.routerDelegate.addListener(_openIfReady);
    _openIfReady();
  }

  /// Waits for the splash screen and the PIN before opening reminders.
  void _openIfReady() {
    if (!_wantsOpen) return;
    final path = widget.router.routerDelegate.currentConfiguration.uri.path;
    const waiting = {'', '/', '/splash', '/welcome', '/lock', '/connect'};
    if (waiting.contains(path)) return;
    _wantsOpen = false;
    widget.router.routerDelegate.removeListener(_openIfReady);
    if (path == '/reminders') return;
    // Not while the router is still telling its listeners.
    scheduleMicrotask(() => widget.router.push('/reminders'));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
