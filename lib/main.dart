import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'config/routes/app_routes.dart';
import 'core/data/hive_database.dart';
import 'core/service_locator.dart' as di;
import 'core/sync/sync_refresher.dart';
import 'core/theme/app_theme.dart';
import 'features/staff/staff.dart';
import 'core/widgets/theme_reveal.dart';
import 'features/billing/presentation/bloc/billing_bloc.dart';
import 'features/product/presentation/bloc/product_bloc.dart';
import 'features/shop/presentation/bloc/shop_bloc.dart';
import 'features/settings/presentation/bloc/printer_bloc.dart';
import 'features/settings/presentation/bloc/printer_event.dart';
import 'features/sales/presentation/bloc/sales_bloc.dart';
import 'features/expenses/presentation/bloc/expense_bloc.dart';
import 'features/customers/presentation/customers_cubit.dart';
import 'features/inventory/presentation/inventory_cubit.dart';

void main() async {
  final widgetsBinding = WidgetsFlutterBinding.ensureInitialized();
  FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);
  await HiveDatabase.init();
  await di.init();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<ProductBloc>(
            create: (context) => di.sl<ProductBloc>()..add(LoadProducts())),
        BlocProvider<ShopBloc>(
            create: (context) => di.sl<ShopBloc>()..add(LoadShopEvent())),
        BlocProvider<BillingBloc>(
            create: (context) => BillingBloc(
                getProductByBarcodeUseCase: di.sl(),
                saveSaleUseCase: di.sl(),
                adjustStockUseCase: di.sl())),
        BlocProvider<PrinterBloc>(
            create: (context) => di.sl<PrinterBloc>()..add(InitPrinterEvent())),
        BlocProvider<SalesBloc>(
            create: (context) =>
                di.sl<SalesBloc>()..add(LoadDashboardEvent())),
        BlocProvider<ExpenseBloc>(
            create: (context) => di.sl<ExpenseBloc>()..add(LoadExpensesEvent())),
        BlocProvider<CustomersCubit>(create: (context) => CustomersCubit()),
        BlocProvider<InventoryCubit>(
            create: (context) => InventoryCubit(products: di.sl())),
      ],
      child: SyncRefresher(
        child: StaffLockWatcher(
        child: ThemeReveal(
        child: ValueListenableBuilder(
        valueListenable: Hive.box(HiveDatabase.settingsBoxName).listenable(keys: ['dark_mode']),
        builder: (context, box, child) {
          final isDarkMode = box.get('dark_mode', defaultValue: false) as bool;
          return MaterialApp.router(
            title: 'Smart POS',
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: isDarkMode ? ThemeMode.dark : ThemeMode.light,
            themeAnimationDuration: const Duration(milliseconds: 380),
            themeAnimationCurve: Curves.easeInOutCubic,
            routerConfig: router,
            debugShowCheckedModeBanner: false,
          );
        },
      ),
        ),
      ),
      ),
    );
  }
}
