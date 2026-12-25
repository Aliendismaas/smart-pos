import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../features/customers/presentation/customers_cubit.dart';
import '../../features/expenses/presentation/bloc/expense_bloc.dart';
import '../../features/inventory/presentation/inventory_cubit.dart';
import '../../features/invoices/presentation/invoices_cubit.dart';
import '../../features/product/presentation/bloc/product_bloc.dart';
import '../../features/sales/presentation/bloc/sales_bloc.dart';
import '../../features/shop/presentation/bloc/shop_bloc.dart';
import '../services/sync_service.dart';
import 'live_sync.dart';

/// Syncs when the app starts or comes back to the front, keeps live updates
/// running while it is open, and reloads every screen's data after changes
/// arrive from the server.
class SyncRefresher extends StatefulWidget {
  final Widget child;

  const SyncRefresher({super.key, required this.child});

  @override
  State<SyncRefresher> createState() => _SyncRefresherState();
}

class _SyncRefresherState extends State<SyncRefresher> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    SyncService.dataVersion.addListener(_reload);
    _lifecycle = AppLifecycleListener(
      onResume: () {
        SyncService.syncSoon();
        _live();
      },
      // A phone in the background stops listening; a computer's window
      // that is only hidden or minimised keeps listening.
      onPause: LiveSync.stop,
      onDetach: LiveSync.stop,
    );
    SyncService.syncSoon();
    _live();
  }

  void _live() {
    if (SyncService.runsByItself) LiveSync.start();
  }

  @override
  void dispose() {
    SyncService.dataVersion.removeListener(_reload);
    _lifecycle.dispose();
    LiveSync.stop();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    context.read<ProductBloc>().add(LoadProducts());
    context.read<ShopBloc>().add(LoadShopEvent());
    context.read<SalesBloc>().add(LoadDashboardEvent());
    context.read<ExpenseBloc>().add(LoadExpensesEvent());
    context.read<CustomersCubit>().load();
    context.read<InventoryCubit>().load();
    context.read<InvoicesCubit>().load();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
