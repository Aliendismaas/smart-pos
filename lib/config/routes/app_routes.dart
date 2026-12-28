import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'kept_extras.dart';
import '../../features/ai/ai_page.dart';
import '../../core/utils/on_web.dart';
import '../../features/splash/presentation/pages/splash_page.dart';
import '../../features/billing/presentation/pages/scan_page.dart';
import '../../features/product/presentation/pages/product_list_page.dart';
import '../../features/product/presentation/pages/food_label_page.dart';
import '../../features/product/presentation/pages/product_form_page.dart';
import '../../features/product/presentation/pages/product_page.dart';
import '../../features/product/presentation/pages/print_labels_page.dart';
import '../../features/shop/presentation/pages/receipt_look_page.dart';
import '../../features/shop/presentation/pages/shop_details_page.dart';
import '../../features/settings/presentation/pages/printer_page.dart';
import '../../features/billing/presentation/pages/scanner_page.dart';
import '../../features/billing/presentation/pages/checkout_page.dart';
import '../../features/product/domain/entities/product.dart';
import '../../features/product/presentation/bloc/product_bloc.dart';
import '../../features/sales/presentation/pages/dashboard_page.dart';
import '../../features/end_of_day/presentation/pages/end_of_day_page.dart';
import '../../features/customers/presentation/pages/customers_page.dart';
import '../../features/sales/domain/entities/sale_transaction.dart';
import '../../features/sales/presentation/pages/receipt_page.dart';
import '../../features/sales/presentation/pages/return_page.dart';
import '../../features/invoices/domain/invoice.dart';
import '../../features/invoices/presentation/invoice_editor_page.dart';
import '../../features/invoices/presentation/invoice_page.dart';
import '../../features/invoices/presentation/invoice_preview_page.dart';
import '../../features/invoices/presentation/invoices_page.dart';
import '../../features/sales/presentation/pages/sales_page.dart';
import '../../features/expenses/presentation/pages/expense_list_page.dart';
import '../../features/expenses/presentation/pages/add_expense_page.dart';
import '../../features/expenses/domain/entities/expense.dart';
import '../../features/profit_loss/pages/profit_loss_page.dart';
import '../../features/onboarding/pages/onboarding_page.dart';
import '../../features/inventory/presentation/pages/expiry_page.dart';
import '../../features/inventory/presentation/pages/inventory_page.dart';
import '../../features/inventory/presentation/pages/receive_stock_page.dart';
import '../../features/inventory/presentation/pages/stock_alerts_page.dart';
import '../../features/inventory/presentation/pages/stock_count_page.dart';
import '../../features/inventory/presentation/pages/stock_history_page.dart';
import '../../features/inventory/domain/purchase_order.dart';
import '../../features/inventory/domain/stock_places.dart';
import '../../features/inventory/presentation/pages/import_products_page.dart';
import '../../features/inventory/presentation/pages/move_stock_page.dart';
import '../../features/inventory/presentation/pages/order_editor_page.dart';
import '../../features/inventory/presentation/pages/order_page.dart';
import '../../features/inventory/presentation/pages/orders_page.dart';
import '../../features/inventory/presentation/pages/deliveries_page.dart';
import '../../features/inventory/presentation/pages/places_page.dart';
import '../../features/help/about_page.dart';
import '../../features/help/help_page.dart';
import '../../features/home/presentation/pages/home_tab_page.dart';
import '../../features/manage/presentation/pages/manage_page.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../../features/desktop/desktop_frame.dart';
import '../../features/account/account_page.dart';
import '../../features/staff/pages/lock_page.dart';
import '../../features/staff/pages/no_access_page.dart';
import '../../features/backup/backup_page.dart';
import '../../features/staff/pages/staff_edit_page.dart';
import '../../features/staff/pages/staff_page.dart';
import '../../features/accounts/pages/accounts_page.dart';
import '../../features/catalogue/catalogue_page.dart';
import '../../features/businesses/businesses_page.dart';
import '../../features/businesses/new_business_page.dart';
import '../../features/loyalty/loyalty_page.dart';
import '../../features/reminders/reminders_page.dart';
import '../../features/accounts/pages/money_account_page.dart';
import '../../features/workers/pages/my_attendance_page.dart';
import '../../features/workers/pages/worker_edit_page.dart';
import '../../features/workers/pages/worker_page.dart';
import '../../features/workers/pages/workers_page.dart';
import '../../features/staff/staff.dart';
import '../../features/shell/presentation/app_shell.dart';
import '../../features/subscription/access_gate.dart';
import '../../features/subscription/connect_page.dart';
import '../../features/subscription/subscription.dart';
import '../../features/subscription/subscription_page.dart';
import '../../features/safety/pages/activity_page.dart';
import '../../features/safety/pages/export_page.dart';
import '../../features/safety/pages/recycle_bin_page.dart';

/// Glides in from the right (most pages). See [PageMotion.push].
CustomTransitionPage<T> _slideFade<T>({
  required BuildContext context,
  required GoRouterState state,
  required Widget child,
}) {
  return CustomTransitionPage<T>(
    key: state.pageKey,
    child: EntranceScope(child: PhoneColumn(child: child)),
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
    child: EntranceScope(child: PhoneColumn(child: child)),
    transitionDuration: PageMotion.modalDuration,
    reverseTransitionDuration: PageMotion.popDuration,
    transitionsBuilder: PageMotion.modal,
  );
}

/// A form: on a phone it moves in like other pages; on a computer it is a
/// window over the page it was opened from, which stays dimmed behind it.
Page<T> _formPage<T>({
  required BuildContext context,
  required GoRouterState state,
  required Widget child,
  bool orSlideFade = false,
}) {
  if (!DesktopScope.of(context)) {
    return orSlideFade
        ? _slideFade(context: context, state: state, child: child)
        : _slideUp(context: context, state: state, child: child);
  }
  return CustomTransitionPage<T>(
    key: state.pageKey,
    child: child,
    opaque: false,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 220),
    reverseTransitionDuration: const Duration(milliseconds: 160),
    transitionsBuilder: (context, animation, _, child) {
      if (Motion.reduced(context)) return child;
      final curve = CurvedAnimation(
          parent: animation, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curve,
        child: ScaleTransition(
          scale: Tween(begin: 0.97, end: 1.0).animate(curve),
          child: child,
        ),
      );
    },
  );
}

/// Sends everyone to /lock while PIN login is on and nobody is signed in,
/// and away from screens the signed-in person may not open.
String? staffRedirect(Uri uri) {
  final session = StaffSession.instance;
  final path = uri.path;
  const open = {'/splash', '/welcome', '/lock', '/connect'};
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
    // A browser opens the page in its address, except after switching
    // business: that page belongs to the other one.
    overridePlatformDefaultLocation: onWeb && initialLocation != '/splash',
    refreshListenable:
        Listenable.merge([StaffSession.instance, SubscriptionStore.current]),
    // Pages keep what they were opened with when the above re-checks them.
    extraCodec: KeptExtras(),
    redirect: (context, state) =>
        AccessGate.redirect(state.uri) ?? staffRedirect(state.uri),
    routes: [
      GoRoute(
        path: '/connect',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const ConnectAccountPage(),
        ),
      ),
      GoRoute(
        path: '/businesses',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const BusinessesPage(),
        ),
        routes: [
          GoRoute(
            path: 'new',
            pageBuilder: (context, state) => _formPage(
              context: context,
              state: state,
              child: const NewBusinessPage(),
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/subscription',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: SubscriptionPage(
              blocked: state.uri.queryParameters['blocked'] == '1'),
        ),
      ),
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
      for (final (path, page) in [
        ('/recycle-bin', const RecycleBinPage()),
        ('/activity', const ActivityPage()),
        ('/export', const ExportPage()),
        ('/loyalty', const LoyaltyPage()),
        ('/catalogue', const CataloguePage()),
        ('/reminders', const RemindersPage()),
        ('/reminders/settings', const ReminderSettingsPage()),
      ])
        GoRoute(
          path: path,
          pageBuilder: (context, state) =>
              _slideFade(context: context, state: state, child: page),
        ),
      GoRoute(
        path: '/backup',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const BackupPage(),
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
            pageBuilder: (context, state) => _formPage(
              context: context,
              state: state,
              child: StaffEditPage(
                setup: state.uri.queryParameters['setup'] == '1',
              ),
            ),
          ),
          GoRoute(
            path: 'edit/:id',
            pageBuilder: (context, state) => _formPage(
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
        path: '/workers',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const WorkersPage(),
        ),
        routes: [
          // Before ":id", so "edit" is not taken for a worker.
          GoRoute(
            path: 'edit',
            pageBuilder: (context, state) => _formPage(
              context: context,
              state: state,
              child: const WorkerEditPage(),
            ),
          ),
          GoRoute(
            path: 'edit/:id',
            pageBuilder: (context, state) => _formPage(
              context: context,
              state: state,
              child: WorkerEditPage(id: state.pathParameters['id']),
            ),
          ),
          GoRoute(
            path: ':id',
            pageBuilder: (context, state) => _slideFade(
              context: context,
              state: state,
              child: WorkerPage(id: state.pathParameters['id']!),
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/my-attendance',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const MyAttendancePage(),
        ),
      ),
      GoRoute(
        path: '/accounts',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const AccountsPage(),
        ),
        routes: [
          GoRoute(
            path: ':id',
            pageBuilder: (context, state) => _slideFade(
              context: context,
              state: state,
              child: MoneyAccountPage(id: state.pathParameters['id']!),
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
        pageBuilder: (context, state) => _formPage(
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
        path: '/products/view/:id',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: ProductPage(
            id: state.pathParameters['id']!,
            product: state.extra as Product?,
          ),
        ),
        routes: [
          GoRoute(
            path: 'food',
            pageBuilder: (context, state) => _formPage(
              context: context,
              state: state,
              orSlideFade: true,
              child: FoodLabelPage(id: state.pathParameters['id']!),
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/products/edit/:id',
        pageBuilder: (context, state) {
          // Opened from a list the product comes along; otherwise (e.g.
          // a restored route) it is looked up by id.
          return _formPage(
            context: context,
            state: state,
            orSlideFade: true,
            child: _EditProduct(
                id: state.pathParameters['id']!,
                product: state.extra as Product?),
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
            sendBill: state.uri.queryParameters['send'] == '1',
          ),
        ),
      ),
      GoRoute(
        path: '/sales/return/:id',
        pageBuilder: (context, state) => _formPage(
          context: context,
          state: state,
          child: ReturnPage(
            saleId: state.pathParameters['id']!,
            sale: state.extra as SaleTransaction?,
          ),
        ),
      ),
      GoRoute(
        path: '/invoices',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: InvoicesPage(
              estimates: state.uri.queryParameters['kind'] == 'estimates'),
        ),
      ),
      GoRoute(
        path: '/invoices/new',
        // Refreshing a browser page loses what it was opened with.
        redirect: (_, state) =>
            state.extra is InvoiceEditorArgs ? null : '/invoices',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: InvoiceEditorPage(args: state.extra as InvoiceEditorArgs),
        ),
      ),
      GoRoute(
        path: '/invoices/preview',
        redirect: (_, state) =>
            state.extra is Invoice || state.extra is (Invoice, double)
                ? null
                : '/invoices',
        pageBuilder: (context, state) {
          final extra = state.extra;
          return _slideFade(
            context: context,
            state: state,
            child: extra is (Invoice, double)
                ? InvoicePreviewPage(invoice: extra.$1, paid: extra.$2)
                : InvoicePreviewPage(invoice: extra as Invoice),
          );
        },
      ),
      GoRoute(
        path: '/invoices/:id',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: InvoicePage(invoiceId: state.pathParameters['id']!),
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
              builder: (context, state) =>
                  const PhoneColumn(child: SalesPage()),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/manage',
              redirect: (_, __) => DesktopFrame.shown ? '/home' : null,
              builder: (context, state) =>
                  const PhoneColumn(child: ManagePage()),
            ),
          ]),
        ],
      ),
      GoRoute(
        path: '/ai',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const AiPage(),
        ),
      ),
      GoRoute(
        path: '/help',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const HelpPage(),
        ),
      ),
      GoRoute(
        path: '/about',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const AboutPage(),
        ),
      ),
      GoRoute(
        path: '/settings',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const PrinterPage(),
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
        path: '/shop/receipt',
        pageBuilder: (context, state) => _slideFade(
          context: context,
          state: state,
          child: const ReceiptLookPage(),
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
        pageBuilder: (context, state) => _formPage(
          context: context,
          state: state,
          child: AddExpensePage(template: state.extra as Expense?),
        ),
      ),
      GoRoute(
        path: '/expenses/edit',
        redirect: (_, state) => state.extra is Expense ? null : '/expenses',
        pageBuilder: (context, state) => _formPage(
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
            path: 'received',
            // A computer page; on a phone the stock history shows this.
            redirect: (_, __) =>
                DesktopFrame.shown ? null : '/inventory/history',
            pageBuilder: (context, state) => _slideFade(
              context: context,
              state: state,
              child: const DeliveriesPage(),
            ),
          ),
          GoRoute(
            path: 'receive',
            pageBuilder: (context, state) => _formPage(
              context: context,
              state: state,
              child: switch (state.extra) {
                final PurchaseOrder order => ReceiveStockPage(order: order),
                final List list =>
                  ReceiveStockPage(initial: list.cast<Product>()),
                _ => const ReceiveStockPage(),
              },
            ),
          ),
          GoRoute(
            path: 'count',
            pageBuilder: (context, state) => _slideFade(
              context: context,
              state: state,
              child: StockCountPage(
                place: state.extra is StockPlace
                    ? state.extra! as StockPlace
                    : null,
              ),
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
            path: 'expiry',
            pageBuilder: (context, state) => _slideFade(
              context: context,
              state: state,
              child: const ExpiryPage(),
            ),
          ),
          GoRoute(
            path: 'history',
            pageBuilder: (context, state) => _slideFade(
              context: context,
              state: state,
              child: StockHistoryPage(
                  search: state.uri.queryParameters['q'] ?? ''),
            ),
          ),
          GoRoute(
            path: 'orders',
            pageBuilder: (context, state) => _slideFade(
              context: context,
              state: state,
              child: const OrdersPage(),
            ),
          ),
          GoRoute(
            path: 'orders/new',
            pageBuilder: (context, state) => _formPage(
              context: context,
              state: state,
              child: OrderEditorPage(
                initial: (state.extra as List?)?.cast<Product>() ?? const [],
              ),
            ),
          ),
          GoRoute(
            path: 'orders/:id',
            pageBuilder: (context, state) => _slideFade(
              context: context,
              state: state,
              child: OrderPage(orderId: state.pathParameters['id']!),
            ),
          ),
          GoRoute(
            path: 'orders/:id/edit',
            pageBuilder: (context, state) => _formPage(
              context: context,
              state: state,
              child: OrderEditorPage(orderId: state.pathParameters['id']),
            ),
          ),
          GoRoute(
            path: 'places',
            pageBuilder: (context, state) => _slideFade(
              context: context,
              state: state,
              child: const PlacesPage(),
            ),
          ),
          GoRoute(
            path: 'places/:id',
            pageBuilder: (context, state) => _slideFade(
              context: context,
              state: state,
              child: PlacePage(placeId: state.pathParameters['id']!),
            ),
          ),
          GoRoute(
            path: 'move',
            pageBuilder: (context, state) => _formPage(
              context: context,
              state: state,
              child: MoveStockPage(
                start: state.extra is MoveStart
                    ? state.extra! as MoveStart
                    : const MoveStart(),
              ),
            ),
          ),
          GoRoute(
            path: 'import',
            pageBuilder: (context, state) => _slideFade(
              context: context,
              state: state,
              child: const ImportProductsPage(),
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

/// The form for one product, looked up once the products are loaded.
class _EditProduct extends StatefulWidget {
  final String id;
  final Product? product;

  const _EditProduct({required this.id, this.product});

  @override
  State<_EditProduct> createState() => _EditProductState();
}

class _EditProductState extends State<_EditProduct> {
  late Product? _product = widget.product;

  @override
  Widget build(BuildContext context) {
    // Kept once found: a sync must not replace a form being typed in.
    var product = _product;
    if (product == null) {
      final state = context.watch<ProductBloc>().state;
      product = _product =
          state.products.where((p) => p.id == widget.id).firstOrNull;
      if (product == null) {
        return state.status == ProductStatus.initial ||
                state.status == ProductStatus.loading
            ? const Scaffold(body: Center(child: CircularProgressIndicator()))
            : const ProductListPage();
      }
    }
    return ProductFormPage(product: product);
  }
}
