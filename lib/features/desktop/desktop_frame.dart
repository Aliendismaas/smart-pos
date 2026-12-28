import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../staff/staff.dart';
import '../../core/utils/on_web.dart';
import '../../core/services/sync_service.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/sheets.dart';
import '../onboarding/onboarding.dart';
import 'desktop_sidebar.dart';
import 'desktop_top_bar.dart';
import 'sell/desktop_sell_page.dart';

/// Tells pages they sit in the computer's frame, so they leave out the
/// phone's bottom bar and show their computer layout.
class DesktopScope extends InheritedWidget {
  const DesktopScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DesktopScope>() != null;

  @override
  bool updateShouldNotify(DesktopScope oldWidget) => false;
}

/// A page with its own computer layout; [PhoneColumn] leaves it alone.
abstract interface class DesktopLayout {}

/// A page without a computer layout yet: on a computer its phone layout
/// sits in a centred column instead of stretching across the screen, and
/// sees the column's width as the screen's.
class PhoneColumn extends StatelessWidget {
  final Widget child;

  static const maxWidth = 880.0;

  const PhoneColumn({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (child is DesktopLayout || !DesktopScope.of(context)) return child;
    final colors = PosColors.of(context);
    return ColoredBox(
      color: colors.panel,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: maxWidth),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border.symmetric(
                  vertical: BorderSide(color: colors.border)),
            ),
            child: LayoutBuilder(
              builder: (context, box) => MediaQuery(
                data: MediaQuery.of(context).copyWith(size: box.biggest),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A phone page shown as a window on a computer (a receipt, a return, a
/// new expense): a tall card in the middle, over the dimmed page it was
/// opened from. Esc closes it.
class PhoneWindow extends StatelessWidget {
  final Widget child;

  static const width = 560.0;

  const PhoneWindow({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!DesktopScope.of(context)) return child;
    final size = MediaQuery.sizeOf(context);
    final colors = PosColors.of(context);
    final box = Size(
      size.width - 48 < width ? size.width - 48 : width,
      size.height - 48,
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: FocusScope(
        autofocus: true,
        child: Center(
          child: Material(
            key: const ValueKey('phone-window'),
            color: colors.panel,
            elevation: 12,
            shadowColor: Colors.black45,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: colors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: SizedBox.fromSize(
              size: box,
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(
                    size: box, padding: EdgeInsets.zero,
                    viewPadding: EdgeInsets.zero),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The computer's frame around every page: the menu on the left and the
/// top bar with search, look, language, alerts and help. On a phone, a
/// narrow browser window and the pages before sign-in, it's left out.
class DesktopFrame extends StatefulWidget {
  final GoRouter router;
  final Widget child;

  /// Narrower than this, the phone layout is used.
  static const minWidth = 900.0;

  /// Everything in the frame is drawn this much smaller than on a phone:
  /// text, spacing and icons alike, so a computer screen holds more and
  /// the proportions stay the same.
  static const zoom = 0.9;

  /// True while the computer's layout is in use. The phone's More page
  /// has no place there (the side menu holds it), so the router sends
  /// anything bound for it to the dashboard instead.
  static bool shown = false;

  const DesktopFrame({super.key, required this.router, required this.child});

  /// Pages shown without the frame: the start, sign-in and lock screens.
  /// The online account is framed when opened from the menu, and alone
  /// while the shop is being set up.
  static bool bare(String location) {
    final uri = Uri.parse(location);
    const alone = {'/splash', '/welcome', '/connect', '/lock', '/no-access'};
    if (alone.contains(uri.path)) return true;
    return uri.path == '/account' &&
        !SyncService.isConnected &&
        (uri.queryParameters['from'] == 'welcome' || Onboarding.needed);
  }

  @override
  State<DesktopFrame> createState() => _DesktopFrameState();
}

class _DesktopFrameState extends State<DesktopFrame> {
  final _search = FocusNode(debugLabel: 'desktop search');

  GoRouterDelegate get _delegate => widget.router.routerDelegate;

  @override
  void initState() {
    super.initState();
    // Sheets opened from a computer page are windows in the middle.
    AppSheets.asWindow = DesktopScope.of;
    _delegate.addListener(_moved);
  }

  @override
  void didUpdateWidget(DesktopFrame old) {
    super.didUpdateWidget(old);
    if (old.router != widget.router) {
      old.router.routerDelegate.removeListener(_moved);
      _delegate.addListener(_moved);
    }
  }

  @override
  void dispose() {
    _delegate.removeListener(_moved);
    _search.dispose();
    super.dispose();
  }

  /// The router tells of a new page before its pages are built (and
  /// sometimes while the screen is being built), so the menu and the back
  /// arrow follow once that frame is done.
  void _moved() {
    if (!mounted) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// The address of the page on top, pushed ones included.
  String get _location {
    final config = _delegate.currentConfiguration;
    if (config.isEmpty) return '/';
    final last = config.last;
    return last is ImperativeRouteMatch
        ? last.matches.uri.toString()
        : config.uri.toString();
  }

  /// On the selling screen already, the page's own keys take over.
  void _newSale() {
    if (!isSellingPage(_location)) widget.router.push('/scan');
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= DesktopFrame.minWidth;
    final location = _location;
    DesktopFrame.shown = onComputer && wide;
    if (!onComputer || !wide || DesktopFrame.bare(location)) {
      return widget.child;
    }
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): _newSale,
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _search.requestFocus,
        // Lock the till: the next person signs in with their PIN.
        const SingleActivator(LogicalKeyboardKey.keyL, control: true): () {
          if (StaffSession.instance.enabled) StaffSession.instance.lock();
        },
      },
      child: Focus(
        autofocus: true,
        child: DesktopZoom(
          scale: DesktopFrame.zoom,
          child: Overlay.wrap(
          child: Material(
            color: PosColors.of(context).panel,
            child: Row(
            children: [
              DesktopSidebar(
                router: widget.router,
                location: location,
                onNewSale: _newSale,
              ),
              Expanded(
                child: Column(
                  children: [
                    DesktopTopBar(
                      router: widget.router,
                      location: location,
                      searchFocus: _search,
                    ),
                    // Pages see the size they get, not the window's.
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) => MediaQuery(
                          data: MediaQuery.of(context)
                              .copyWith(size: box.biggest),
                          child: ClipRect(
                              child: DesktopScope(child: widget.child)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          ),
          ),
        ),
      ),
    );
  }
}

/// Draws [child] [scale] times its size: it is laid out on a larger
/// screen (the space divided by [scale]) and shrunk to fit. Taps, menus
/// and windows inside follow the same scale.
class DesktopZoom extends StatelessWidget {
  final double scale;
  final Widget child;

  const DesktopZoom({super.key, required this.scale, required this.child});

  @override
  Widget build(BuildContext context) {
    if (scale == 1) return child;
    return LayoutBuilder(builder: (context, box) {
      final size = Size(box.maxWidth / scale, box.maxHeight / scale);
      return FittedBox(
        fit: BoxFit.fill,
        alignment: Alignment.topLeft,
        child: SizedBox.fromSize(
          size: size,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(size: size),
            child: child,
          ),
        ),
      );
    });
  }
}
