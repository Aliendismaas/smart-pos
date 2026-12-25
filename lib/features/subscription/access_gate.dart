import '../../core/utils/on_web.dart';
import '../../core/services/sync_service.dart';
import '../onboarding/onboarding.dart';
import 'subscription.dart';

/// Who may go where:
///
/// * Every shop needs its online (Google) account. A phone that isn't
///   signed in (an older install, or after signing out) goes to /connect.
/// * Once the subscription has ended (after the grace days) or is
///   suspended, the screens that make new sales send to /subscription.
///   Everything else - past sales, reports, backups - stays open.
class AccessGate {
  /// Most widget tests turn this off (test/flutter_test_config.dart).
  static bool requireAccount = true;

  /// Screens that make a sale.
  static const sellingPaths = {
    '/scan',
    '/scanner',
    '/checkout',
    '/invoices/new'
  };

  static const _open = {'/splash', '/welcome', '/account', '/connect'};

  static String? redirect(Uri uri) {
    final path = uri.path;
    final signedIn = SyncService.isConnected;
    if (requireAccount &&
        !signedIn &&
        !_open.contains(path) &&
        !Onboarding.needed) {
      return '/connect';
    }
    // A browser can open any page first.
    if (onWeb &&
        !signedIn &&
        Onboarding.needed &&
        !_open.contains(path)) {
      return '/welcome';
    }
    if (path == '/connect' && signedIn) return '/home';
    if (sellingPaths.contains(path) && !SubscriptionStore.canSell) {
      return '/subscription?blocked=1';
    }
    return null;
  }
}
