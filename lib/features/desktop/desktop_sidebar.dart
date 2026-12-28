import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/businesses.dart';
import '../../core/l10n/l10n.dart';
import '../../core/services/sync_service.dart';
import '../../core/sync/live_sync.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_icons.dart';
import '../businesses/business_choice.dart';
import '../shop/presentation/bloc/shop_bloc.dart';
import '../staff/staff.dart';
import '../ai/ai_card.dart';
import '../subscription/subscription.dart';
import '../subscription/subscription_banner.dart';
import 'desktop_menu.dart';

/// The computer's left menu: the business, New sale, the pages in groups,
/// the plan and who is signed in.
class DesktopSidebar extends StatefulWidget {
  final GoRouter router;
  final String location;
  final VoidCallback onNewSale;

  static const width = 256.0;

  const DesktopSidebar({
    super.key,
    required this.router,
    required this.location,
    required this.onNewSale,
  });

  @override
  State<DesktopSidebar> createState() => _DesktopSidebarState();
}

class _DesktopSidebarState extends State<DesktopSidebar> {
  /// The group opened by hand; null follows the page that is open.
  String? _opened;
  bool _closedByHand = false;
  String? _lastGroup;

  /// The list of businesses under the name, opened from it.
  bool _businesses = false;

  /// Opens another business on this computer. One that is signed out of
  /// its online account is opened from My businesses, which signs it in.
  Future<void> _switchTo(PhoneBusiness b) async {
    setState(() => _businesses = false);
    if (!b.signedIn && b.shopId != null && SyncService.isConnected) {
      widget.router.go('/businesses');
      return;
    }
    if (!await leaveCart(context) || !mounted) return;
    await Businesses.open(b.key, name: b.name);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return ListenableBuilder(
      listenable: StaffSession.instance,
      builder: (context, _) {
        final menu = desktopMenu();
        final active = activeLink(menu, widget.location);
        final activeGroup = active == null
            ? null
            : menu.firstWhere((g) => g.links.contains(active)).label;
        // Moving to another group's page opens that group.
        if (activeGroup != _lastGroup) {
          _lastGroup = activeGroup;
          _opened = null;
          _closedByHand = false;
        }
        final open = _closedByHand ? null : (_opened ?? activeGroup);
        // In a short window the plan scrolls with the menu, so the menu
        // keeps its room.
        final ai = canUseAi();
        final short = MediaQuery.sizeOf(context).height < (ai ? 880 : 760);
        final plan = Column(
          children: [
            _PlanCard(onTap: () => widget.router.go('/subscription')),
            if (ai) ...[
              const SizedBox(height: 10),
              TrezoraAiCard(
                  compact: true, onTap: () => widget.router.go('/ai')),
            ],
          ],
        );

        return Container(
          width: DesktopSidebar.width,
          decoration: BoxDecoration(
            color: colors.isDark ? const Color(0xFF151729) : colors.card,
            border: Border(right: BorderSide(color: colors.border)),
          ),
          child: Column(
            children: [
              _BusinessHeader(
                  open: _businesses,
                  onTap: () => setState(() => _businesses = !_businesses)),
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: _businesses
                    ? _BusinessList(
                        onOpen: _switchTo,
                        onAdd: () {
                          setState(() => _businesses = false);
                          widget.router.push('/businesses/new');
                        },
                        onAll: () {
                          setState(() => _businesses = false);
                          widget.router.go('/businesses');
                        },
                      )
                    : const SizedBox(width: double.infinity),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                child: _NewSaleButton(onTap: widget.onNewSale),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                  children: [
                    for (final g in menu)
                      _Group(
                        group: g,
                        active: active,
                        open: open == g.label,
                        onHeader: () {
                          if (g.single) {
                            widget.router.go(g.links.first.path);
                            return;
                          }
                          setState(() {
                            final wasOpen = open == g.label;
                            _closedByHand = wasOpen;
                            _opened = wasOpen ? null : g.label;
                          });
                        },
                        onLink: (l) => widget.router.go(l.path),
                      ),
                    if (short)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                        child: plan,
                      ),
                  ],
                ),
              ),
              if (!short)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                  child: plan,
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: _PersonCard(onTap: () => widget.router.go('/account')),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BusinessHeader extends StatelessWidget {
  final VoidCallback onTap;
  final bool open;

  const _BusinessHeader({required this.onTap, required this.open});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 8),
      child: Material(
        color: open ? colors.stepperBg : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: const ValueKey('sidebar-business'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: colors.accentSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(AppIcons.shop, size: 20, color: colors.accent),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: BlocBuilder<ShopBloc, ShopState>(
                    builder: (context, state) {
                      final name =
                          state is ShopLoaded ? state.shop.name.trim() : '';
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            name.isEmpty ? tr('My shop') : name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                          Text(
                            tr('Trezora for computer'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12, color: colors.textMuted),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                Tooltip(
                  message: tr('My businesses'),
                  child: Icon(AppIcons.switchBusiness,
                      size: 16, color: colors.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The businesses on this computer, under the name: the open one ticked,
/// a tap opens another, and a business can be added.
class _BusinessList extends StatelessWidget {
  final ValueChanged<PhoneBusiness> onOpen;
  final VoidCallback onAdd;
  final VoidCallback onAll;

  const _BusinessList({
    required this.onOpen,
    required this.onAdd,
    required this.onAll,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final all = Businesses.all;
    Widget row({
      required Key key,
      required IconData icon,
      required String label,
      required VoidCallback? onTap,
      bool selected = false,
      bool muted = false,
    }) =>
        Material(
          color: selected ? colors.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            key: key,
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(icon,
                      size: 18,
                      color: selected
                          ? colors.accent
                          : muted
                              ? colors.textSecondary
                              : colors.textPrimary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w600,
                          color: selected
                              ? colors.accent
                              : muted
                                  ? colors.textSecondary
                                  : colors.textPrimary,
                        )),
                  ),
                  if (selected)
                    Icon(AppIcons.check, size: 16, color: colors.accent),
                ],
              ),
            ),
          ),
        );
    return Padding(
      key: const ValueKey('sidebar-businesses'),
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: colors.panel,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                primary: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final b in all)
                      row(
                        key: ValueKey('sidebar-business-${b.key}'),
                        icon: AppIcons.shop,
                        label: b.name.trim().isEmpty ? tr('My shop') : b.name,
                        selected: b.key == Businesses.currentKey,
                        onTap: b.key == Businesses.currentKey
                            ? null
                            : () => onOpen(b),
                      ),
                  ],
                ),
              ),
            ),
            Divider(height: 9, color: colors.divider),
            row(
              key: const ValueKey('sidebar-business-add'),
              icon: Icons.add_business_outlined,
              label: tr('Add a business'),
              muted: true,
              onTap: onAdd,
            ),
            row(
              key: const ValueKey('sidebar-business-all'),
              icon: AppIcons.switchBusiness,
              label: tr('My businesses'),
              muted: true,
              onTap: onAll,
            ),
          ],
        ),
      ),
    );
  }
}

/// A key on the keyboard, drawn as a small chip ("Ctrl N").
class KeyHint extends StatelessWidget {
  final String text;
  final Color color;
  final Color background;

  const KeyHint(this.text,
      {super.key, required this.color, required this.background});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          text,
          style: TextStyle(
              fontSize: 11, fontWeight: FontWeight.w600, color: color),
        ),
      );
}

class _NewSaleButton extends StatelessWidget {
  final VoidCallback onTap;

  const _NewSaleButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Material(
      color: colors.accent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: const ValueKey('desktop-new-sale'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                const Icon(AppIcons.add, size: 18, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('New sale'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
                KeyHint('Ctrl N',
                    color: Colors.white,
                    background: Colors.white.withValues(alpha: 0.2)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  final MenuGroup group;
  final MenuLink? active;
  final bool open;
  final VoidCallback onHeader;
  final ValueChanged<MenuLink> onLink;

  const _Group({
    required this.group,
    required this.active,
    required this.open,
    required this.onHeader,
    required this.onLink,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final here = group.links.contains(active);
    final lit = group.single ? here : here && !open;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Row(
          key: ValueKey('menu-${group.label}'),
          selected: lit,
          onTap: onHeader,
          child: Row(
            children: [
              Icon(group.icon,
                  size: 19,
                  color: lit || here ? colors.accent : colors.textSecondary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  group.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: here ? FontWeight.w600 : FontWeight.w500,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              if (!group.single)
                AnimatedRotation(
                  turns: open ? 0.25 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(AppIcons.forward,
                      size: 16, color: colors.textMuted),
                ),
            ],
          ),
        ),
        if (open && !group.single)
          Padding(
                  padding: const EdgeInsets.only(left: 21, bottom: 6),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border(left: BorderSide(color: colors.border)),
                    ),
                    padding: const EdgeInsets.only(left: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final l in group.links)
                          _Row(
                            key: ValueKey('menu-link-${l.path}'),
                            selected: l == active,
                            compact: true,
                            marker: l == active,
                            onTap: () => onLink(l),
                            child: Text(
                              l.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: l == active
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: l == active
                                    ? colors.textPrimary
                                    : colors.textSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
      ],
    );
  }
}

/// One clickable row of the menu.
class _Row extends StatelessWidget {
  final bool selected;
  final bool compact;

  /// The accent line on the left of the open page.
  final bool marker;
  final VoidCallback onTap;
  final Widget child;

  const _Row({
    super.key,
    required this.selected,
    required this.onTap,
    required this.child,
    this.compact = false,
    this.marker = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Stack(
        // The whole row is clickable, not just its words.
        fit: StackFit.passthrough,
        children: [
          Material(
            color: selected ? colors.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(10),
              hoverColor: colors.stepperBg,
              child: Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: 12, vertical: compact ? 8 : 10),
                child: child,
              ),
            ),
          ),
          if (marker)
            Positioned(
              left: -9.5,
              top: 6,
              bottom: 6,
              child: Container(
                width: 3,
                decoration: BoxDecoration(
                  color: colors.accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The plan: what it is and what is left, with a button to the plans.
class _PlanCard extends StatelessWidget {
  final VoidCallback onTap;

  const _PlanCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return ValueListenableBuilder<Subscription?>(
      valueListenable: SubscriptionStore.current,
      builder: (context, sub, _) {
        final summary = subscriptionSummary(sub);
        final cut = summary.indexOf(' · ');
        final title = cut < 0 ? tr('Subscription') : summary.substring(0, cut);
        final detail = cut < 0 ? summary : summary.substring(cut + 3);
        final status = sub?.statusAt(SubscriptionStore.now);
        final paid = status == SubStatus.active;
        return ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  colors.accent,
                  Color.lerp(colors.accent, Colors.black, 0.25)!,
                ],
              ),
            ),
            child: Stack(
              children: [
                Positioned(
                  right: -30,
                  top: -30,
                  child: CircleAvatar(
                    radius: 50,
                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(AppIcons.crown,
                                size: 15, color: Color(0xFFFFD27A)),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.white.withValues(alpha: 0.9),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        detail,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Material(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        child: InkWell(
                          onTap: onTap,
                          borderRadius: BorderRadius.circular(20),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 7),
                            child: Text(
                              paid ? tr('See plan') : tr('Pay now'),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: colors.isDark
                                    ? const Color(0xFF3B41B8)
                                    : colors.accent,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Who is signed in, and whether the shop is saved online.
class _PersonCard extends StatelessWidget {
  final VoidCallback onTap;

  const _PersonCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(
          [SyncService.busy, StaffSession.instance, LiveSync.state]),
      builder: (context, _) {
        final staff = StaffSession.instance.current;
        final name = staff?.name ??
            (SyncService.userName.trim().isEmpty
                ? tr('Owner')
                : SyncService.userName.trim());
        final (dot, state) = !SyncService.isConnected
            ? (colors.warning, tr('Sync is off'))
            : SyncService.isSyncing
                ? (colors.accent, tr('Syncing…'))
                : LiveSync.state.value == LiveState.live
                    // Other devices' changes arrive within seconds.
                    ? (colors.success, tr('Live sync'))
                    : (colors.success, tr('Sync is on'));
        return Material(
          color: colors.stepperBg,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: colors.accentSoft,
                    child: Text(
                      name.characters.first.toUpperCase(),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: colors.accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                  color: dot, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                state,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 12, color: colors.textMuted),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // With PIN login on: lock, so the next person signs in.
                  if (StaffSession.instance.enabled)
                    Tooltip(
                      message: '${tr('Lock and switch person')} (Ctrl L)',
                      child: Material(
                        color: colors.card,
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          key: const ValueKey('desktop-lock'),
                          onTap: StaffSession.instance.lock,
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 34,
                            height: 34,
                            child: Icon(AppIcons.lock,
                                size: 17, color: colors.textSecondary),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
