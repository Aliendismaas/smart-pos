import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'config/routes/app_routes.dart';
import 'core/data/hive_database.dart';
import 'core/l10n/l10n.dart';
import 'core/service_locator.dart' as di;
import 'core/services/device_name.dart';
import 'core/sync/sync_refresher.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/on_web.dart';
import 'core/web/already_open_app.dart';
import 'core/web/browser.dart';
import 'features/backup/backup_service.dart';
import 'features/backup/drive_backup.dart';
import 'features/businesses/business_scope.dart';
import 'features/safety/activity_log.dart';
import 'features/safety/recycle_bin.dart';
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
import 'features/invoices/data/invoice_service.dart';
import 'features/invoices/presentation/invoices_cubit.dart';
import 'features/reminders/reminder_watcher.dart';
import 'features/subscription/subscription.dart';
import 'features/desktop/desktop_frame.dart';

void main() async {
  final widgetsBinding = WidgetsFlutterBinding.ensureInitialized();
  if (onWeb) {
    if (!await claimTab()) return runApp(const AlreadyOpenApp());
    unawaited(keepStorage());
  } else if (!onWindows) {
    FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);
  }
  await HiveDatabase.init();
  await L10n.load();
  SubscriptionStore.load();
  await di.init();
  await loadDeviceName();
  runApp(BusinessScope(
    makeRouter: (location) => buildAppRouter(initialLocation: location),
    builder: (context, router) => MyApp(router: router),
    chores: _dailyChores,
  ));
}

/// Once a day, after the app has settled: a restore point on this phone
/// and, if turned on, a Google Drive backup.
Future<void> _dailyChores() async {
  await BackupService.dailyRestorePoint();
  await DriveBackup.dailyBackup();
  await RecycleBin.prune();
  await ActivityLog.prune();
}

/// The app for the business that is open (see [BusinessScope]).
class MyApp extends StatelessWidget {
  final GoRouter router;

  const MyApp({super.key, required this.router});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<ProductBloc>(
            create: (context) => di.sl<ProductBloc>()..add(LoadProducts())),
        BlocProvider<ShopBloc>(
            // Loaded at once: labels and shared products carry its name.
            lazy: false,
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
        BlocProvider<InvoicesCubit>(
            create: (context) => InvoicesCubit(
                InvoiceService(sales: di.sl(), products: di.sl()))),
      ],
      child: ReminderWatcher(
        router: router,
        child: SyncRefresher(
        child: StaffLockWatcher(
        child: ThemeReveal(
        child: ValueListenableBuilder(
        valueListenable: HiveDatabase.box(HiveDatabase.settingsBoxName).listenable(keys: ['dark_mode', themeSystemKey]),
        builder: (context, box, child) {
          final followSystem = box.get(themeSystemKey) == true;
          final isDarkMode = followSystem
              ? MediaQuery.platformBrightnessOf(context) == Brightness.dark
              : box.get('dark_mode', defaultValue: false) as bool;
          return ValueListenableBuilder<AppLanguage>(
            valueListenable: L10n.language,
            builder: (context, language, _) => MaterialApp.router(
            title: 'Trezora',
            locale: language.locale,
            supportedLocales: [for (final l in AppLanguage.values) l.locale],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: followSystem
                ? ThemeMode.system
                : isDarkMode ? ThemeMode.dark : ThemeMode.light,
            themeAnimationDuration: const Duration(milliseconds: 380),
            themeAnimationCurve: Curves.easeInOutCubic,
            routerConfig: router,
            debugShowCheckedModeBanner: false,
            // Pages with their own look (Scan) set theirs over this.
            builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
              value: AppTheme.systemBars(dark: isDarkMode),
              child: LanguageRebuilder(
                  child: DesktopFrame(
                      router: router, child: child ?? const SizedBox())),
            ),
            ),
          );
        },
      ),
        ),
      ),
      ),
      ),
    );
  }
}
