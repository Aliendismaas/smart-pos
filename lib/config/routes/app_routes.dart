import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../features/splash/presentation/pages/splash_page.dart';
import '../../features/billing/presentation/pages/scan_page.dart';
import '../../features/product/presentation/pages/product_list_page.dart';
import '../../features/product/presentation/pages/product_form_page.dart';
import '../../features/product/presentation/pages/print_labels_page.dart';
import '../../features/shop/presentation/pages/shop_details_page.dart';
import '../../features/settings/presentation/pages/settings_page.dart';
import '../../features/billing/presentation/pages/scanner_page.dart';
import '../../features/billing/presentation/pages/checkout_page.dart';
import '../../features/product/domain/entities/product.dart';
import '../../features/product/presentation/bloc/product_bloc.dart';
import '../../features/sales/presentation/pages/dashboard_page.dart';
import '../../features/end_of_day/presentation/pages/end_of_day_page.dart';
import '../../features/customers/presentation/pages/customers_page.dart';
import '../../features/sales/domain/entities/sale_transaction.dart';
import '../../features/sales/presentation/pages/receipt_page.dart';
import '../../features/sales/presentation/pages/sales_page.dart';
import '../../features/expenses/presentation/pages/expense_list_page.dart';
import '../../features/expenses/presentation/pages/add_expense_page.dart';
import '../../features/expenses/domain/entities/expense.dart';
import '../../features/profit_loss/pages/profit_loss_page.dart';
import '../../features/onboarding/pages/onboarding_page.dart';
import '../../features/inventory/presentation/pages/inventory_page.dart';
import '../../features/inventory/presentation/pages/receive_stock_page.dart';
import '../../features/inventory/presentation/pages/stock_alerts_page.dart';
import '../../features/inventory/presentation/pages/stock_count_page.dart';
import '../../features/inventory/presentation/pages/stock_history_page.dart';
import '../../features/home/presentation/pages/home_tab_page.dart';
import '../../features/manage/presentation/pages/manage_page.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../../features/account/account_page.dart';
import '../../features/staff/pages/lock_page.dart';
import '../../features/staff/pages/no_access_page.dart';
import '../../features/staff/pages/staff_edit_page.dart';
import '../../features/staff/pages/staff_page.dart';
import '../../features/staff/staff.dart';
import '../../features/shell/presentation/app_shell.dart';

/// Glides in from the right (most pages). See [PageMotion.push].
CustomTransitionPage<T> _slideFade<T>({
  required BuildContext context,
  required GoRouterState state,
  required Widget child,
}) {
  return CustomTransitionPage<T>(
    key: state.pageKey,
    child: EntranceScope(child: child),
    transitionDuration: PageMotion.pushDuration,
    reverseTransitionDuration: PageMotion.popDuration,
    transitionsBuilder: PageMotion.push,
  );
}

/// Rises from the bottom (cart, scanner, forms). See [PageMotion.modal].
CustomTransitionPage<T> _slideUp<T>({
  required BuildContext context,
  required GoRouterState state,
  required Widget child,
}) {
  return CustomTransitionPage<T>(
    key: state.pageKey,
    child: EntranceScope(child: child),
    transitionDuration: PageMotion.modalDuration,
    reverseTransitionDuration: PageMotion.popDuration,
    transitionsBuilder: PageMotion.modal,
  );
}

/// Sends everyone to /lock while PIN login is on and nobody is signed in,
/// and away from screens the signed-in person may not open.
String? staffRedirect(Uri uri) {
  final session = StaffSession.instance;
  final path = uri.path;
  const open = {'/splash', '/welcome', '/lock'};
  if (session.locked) {
    if (open.contains(path)) return null;
    // From "not allowed", come back to the screen that was refused.
    final from = path == '/no-access'
        ? uri.queryParameters['from'] ?? '/home'
        : uri.toString();
    return from == '/' || from == '/home'
        ? '/lock'
        : '/lock?from=${Uri.encodeComponent(from)}';
  }
  if (path == '/lock') {
    final from = uri.queryParameters['from'];
    return from != null && from.startsWith('/') && !from.startsWith('/lock')
        ? from
        : '/home';
  }
  final need = permissionFor(path);
  if (need != null && !session.can(need)) {
    return '/no-access?from=${Uri.encodeComponent(uri.toString())}';
  }
  return null;
}

final GlobalKey<NavigatorState> rootNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'root');

final router = buildAppRouter();

/// Builds the app's routes. Tests pass another [initialLocation].
///
/// The four tabs (Home, Products, Sales, Manage) live in a shell with the
/// bottom bar; every other screen is full-screen on the root navigator so it
/// covers the bar.
GoRouter buildAppRouter({
  String initialLocation = '/splash',
  GlobalKey<NavigatorState>? navigatorKey,
}) {
  return GoRouter(
    navigatorKey: navigatorKey ?? rootNavigatorKey,
    initialLocation: initialLocation,
    refreshListenable: StaffSession.instance,
    redirect: (context, state) => staffRedirect(state.uri),
    routes: [
      GoRoute(
        path: '/lock',
        pageBuilder: (context, state) => _slideUp(
          context: context,
          state: state,
          child: const LockPage(),
        ),
      ),
      GoRoute(
        path: '/no-access',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const NoAccessPage(),
        ),
      ),
      GoRoute(
        path: '/staff',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const StaffPage(),
        ),
        routes: [
          GoRoute(
            path: 'edit',
            pageBuilder: (context, state) => _slideUp(
              context: context,
              state: state,
              child: StaffEditPage(
                setup: state.uri.queryParameters['setup'] == '1',
              ),
            ),
          ),
          GoRoute(
            path: 'edit/:id',
            pageBuilder: (context, state) => _slideUp(
              context: context,
              state: state,
              child: StaffEditPage(
                id: state.pathParameters['id'],
                reset: state.uri.queryParameters['reset'] == '1',
              ),
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/splash',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const SplashPage(),
        ),
      ),
      GoRoute(path: '/', redirect: (_, __) => '/home'),
      GoRoute(
        path: '/account',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: AccountPage(
            signIn: state.uri.queryParameters['mode'] == 'signin',
            fromWelcome: state.uri.queryParameters['from'] == 'welcome',
          ),
        ),
      ),
      GoRoute(
        path: '/welcome',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const OnboardingPage(),
        ),
      ),
      // Full-screen pages first, so "/products/add" is not taken for a tab.
      GoRoute(
        path: '/scan',
        pageBuilder: (context, state) => _slideUp(
          context: context,
          state: state,
          child: const ScanPage(),
        ),
      ),
      GoRoute(
        path: '/scanner',
        pageBuilder: (context, state) => _slideUp(
          context: context,
          state: state,
          child: const ScannerPage(),
        ),
      ),
      GoRoute(
        path: '/checkout',
        pageBuilder: (context, state) => _slideUp(
          context: context,
          state: state,
          child: const CheckoutPage(),
        ),
      ),
      GoRoute(
        path: '/products/add',
        pageBuilder: (context, state) => _slideUp(
          context: context,
          state: state,
          // A scanned barcode can be passed in to start the form with it.
          child: ProductFormPage(initialBarcode: state.extra as String?),
        ),
      ),
      GoRoute(
        path: '/products/labels',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: PrintLabelsPage(
            preselectedIds: (state.extra as List?)?.cast<String>() ?? const [],
          ),
        ),
      ),
      GoRoute(
        path: '/products/edit/:id',
        pageBuilder: (context, state) {
          // Opened from a list the product comes along; otherwise (e.g.
          // a restored route) it is looked up by id.
          final id = state.pathParameters['id'];
          final product = state.extra as Product? ??
              context
                  .read<ProductBloc>()
                  .state
                  .products
                  .where((p) => p.id == id)
                  .firstOrNull;
          return _slideFade(
            context: context,
            state: state,
            child: product == null
                ? const ProductListPage()
                : ProductFormPage(product: product),
          );
        },
      ),
      GoRoute(
        path: '/end-of-day',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const EndOfDayPage(),
        ),
      ),
      GoRoute(
        path: '/customers',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const CustomersPage(),
        ),
        routes: [
          GoRoute(
            path: ':id',
            pageBuilder: (context, state) => _slideFade(
              context: context,
              state: state,
              child: CustomerPage(customerId: state.pathParameters['id']!),
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/sales/receipt/:id',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: ReceiptPage(
            saleId: state.pathParameters['id']!,
            sale: state.extra as SaleTransaction?,
          ),
        ),
      ),
      StatefulShellRoute(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        navigatorContainerBuilder: (context, navigationShell, children) =>
            FadeThroughTabs(
          currentIndex: navigationShell.currentIndex,
          children: children,
        ),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/home',
              builder: (context, state) => const HomeTabPage(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/products',
              builder: (context, state) => ProductListPage(
                restockOnly: state.uri.queryParameters['filter'] == 'restock',
              ),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/sales',
              builder: (context, state) => const SalesPage(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/manage',
              builder: (context, state) => const ManagePage(),
            ),
          ]),
        ],
      ),
      GoRoute(
        path: '/settings',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const SettingsPage(),
        ),
      ),
      GoRoute(
        path: '/shop',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const ShopDetailsPage(),
        ),
      ),
      GoRoute(
        path: '/dashboard',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const DashboardPage(),
        ),
      ),
      GoRoute(
        path: '/receipt-history',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const SalesPage(),
        ),
      ),
      GoRoute(
        path: '/expenses',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: ExpenseListPage(
              month: _monthParam(state.uri.queryParameters['month'])),
        ),
      ),
      GoRoute(
        path: '/expenses/add',
        pageBuilder: (context, state) => _slideUp(
          context: context,
          state: state,
          child: AddExpensePage(template: state.extra as Expense?),
        ),
      ),
      GoRoute(
        path: '/expenses/edit',
        pageBuilder: (context, state) => _slideUp(
          context: context,
          state: state,
          child: AddExpensePage(expense: state.extra as Expense?),
        ),
      ),
      GoRoute(
        path: '/inventory',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const InventoryPage(),
        ),
        routes: [
          GoRoute(
            path: 'receive',
            pageBuilder: (context, state) => _slideUp(
              context: context,
              state: state,
              child: ReceiveStockPage(
                initial: (state.extra as List?)?.cast<Product>() ?? const [],
              ),
            ),
          ),
          GoRoute(
            path: 'count',
            pageBuilder: (context, state) => _slideFade(
              context: context,
              state: state,
              child: const StockCountPage(),
            ),
          ),
          GoRoute(
            path: 'alerts',
            pageBuilder: (context, state) => _slideFade(
              context: context,
              state: state,
              child: const StockAlertsPage(),
            ),
          ),
          GoRoute(
            path: 'history',
            pageBuilder: (context, state) => _slideFade(
              context: context,
              state: state,
              child: const StockHistoryPage(),
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/profit-loss',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: ProfitLossPage(
              month: _monthParam(state.uri.queryParameters['month'])),
        ),
      ),
    ],
  );
}

/// "2026-12" → 1 Dec 2026; null when missing or malformed.
DateTime? _monthParam(String? value) {
  final match = RegExp(r'^(\d{4})-(\d{1,2})$').firstMatch(value ?? '');
  if (match == null) return null;
  final month = int.parse(match.group(2)!);
  if (month < 1 || month > 12) return null;
  return DateTime(int.parse(match.group(1)!), month);
}
