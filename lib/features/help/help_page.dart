import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../inventory/presentation/widgets/inventory_widgets.dart';
import '../inventory/presentation/widgets/stock_ui.dart';
import '../shop/presentation/bloc/shop_bloc.dart';
import '../subscription/subscription.dart';
import 'help_topics.dart';
import 'support.dart';
import 'tips.dart';

/// Answers to common questions and how to reach support. Route: /help.
class HelpPage extends StatefulWidget {
  const HelpPage({super.key});

  @override
  State<HelpPage> createState() => _HelpPageState();
}

class _HelpPageState extends State<HelpPage> {
  String _query = '';

  /// The question that is open, if any.
  String? _open;

  Future<void> _write() async {
    final shop = context.read<ShopBloc>().state;
    final ok =
        await Support.writeToUs(shop is ShopLoaded ? shop.shop.name : '');
    if (!ok && mounted) {
      showStockMessage(context, tr('Could not open WhatsApp'), error: true);
    }
  }

  Future<void> _call() async {
    if (!await Support.call() && mounted) {
      showStockMessage(context, tr('Could not open the phone app'),
          error: true);
    }
  }

  Future<void> _tips() async {
    await Tips.start();
    if (mounted) {
      showStockMessage(
          context, tr('Tips will show again as you open each screen'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    // Loads the shop if nothing has yet: messages are sent in its name.
    context.watch<ShopBloc>();
    final query = _query.trim();
    final topics = [
      for (final t in HelpTopic.all())
        (
          t.title,
          [
            for (final a in t.answers)
              if (query.isEmpty || a.matches(query)) a
          ]
        ),
    ].where((t) => t.$2.isNotEmpty).toList();

    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: tr('Help & support')),
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(AppSpacing.lg, 4, AppSpacing.lg,
                    MediaQuery.paddingOf(context).bottom + 24),
                children: [
                  AppSearchField(
                    key: const ValueKey('help-search'),
                    hint: tr('What do you need help with?'),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  if (topics.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.lg),
                      child: SectionCard(
                        child: EmptyState(
                          icon: Icons.search_off_rounded,
                          title: tr('No answer found'),
                          message: tr('Try other words, or ask us below.'),
                        ),
                      ),
                    ),
                  for (final (title, answers) in topics) ...[
                    SectionTitle(title),
                    SectionCard(
                      padding: EdgeInsets.zero,
                      child: Column(children: [
                        for (final a in answers) ...[
                          if (a != answers.first)
                            Divider(
                                height: 1,
                                indent: 16,
                                endIndent: 16,
                                color: colors.border),
                          _Answer(
                            key: ValueKey('help-${a.question}'),
                            answer: a,
                            open: _open == a.question,
                            onTap: () => setState(() => _open =
                                _open == a.question ? null : a.question),
                          ),
                        ],
                      ]),
                    ),
                  ],
                  SectionTitle(tr('Talk to us')),
                  ValueListenableBuilder(
                    valueListenable: SubscriptionStore.current,
                    builder: (context, _, __) => Support.hasContact
                        ? MenuGroup(children: [
                            if (Support.whatsapp.isNotEmpty)
                              MenuTile(
                                key: const ValueKey('help-whatsapp'),
                                icon: Icons.chat_outlined,
                                title: tr('Write to us on WhatsApp'),
                                subtitle: tr('Ask a question, report a '
                                    'problem or send an idea'),
                                iconColor: colors.success,
                                iconBackground: colors.successSoft,
                                onTap: _write,
                              ),
                            if (Support.phone.isNotEmpty)
                              MenuTile(
                                key: const ValueKey('help-call'),
                                icon: Icons.call_outlined,
                                title: tr('Call us'),
                                subtitle: Support.phone,
                                onTap: _call,
                              ),
                          ])
                        : SectionCard(
                            child: Text(
                              tr('Our number shows here once this phone has '
                                  'connected to your online account.'),
                              style: TextStyle(
                                  fontSize: 14.5,
                                  height: 1.4,
                                  color: colors.textSecondary),
                            ),
                          ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  MenuGroup(children: [
                    MenuTile(
                      key: const ValueKey('help-tips'),
                      icon: Icons.lightbulb_outline_rounded,
                      title: tr('Show tips again'),
                      subtitle: tr('Short hints at the top of each screen'),
                      iconColor: colors.warning,
                      iconBackground: colors.warningSoft,
                      showChevron: false,
                      onTap: _tips,
                    ),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Answer extends StatelessWidget {
  final HelpAnswer answer;
  final bool open;
  final VoidCallback onTap;

  const _Answer(
      {super.key,
      required this.answer,
      required this.open,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Semantics(
      button: true,
      expanded: open,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      answer.question,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: open ? colors.accent : colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: open ? 0.5 : 0,
                    duration: Motion.of(context, Motion.medium),
                    child: Icon(Icons.keyboard_arrow_down_rounded,
                        color: colors.textMuted),
                  ),
                ],
              ),
              Reveal(
                visible: open,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 8, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        answer.answer,
                        style: TextStyle(
                            fontSize: 14.5,
                            height: 1.45,
                            color: colors.textSecondary),
                      ),
                      if (answer.canOpen) ...[
                        const SizedBox(height: 12),
                        AppButton(
                          key: const ValueKey('help-show-me'),
                          label: tr('Show me'),
                          style: AppButtonStyle.tonal,
                          height: 42,
                          expand: false,
                          onPressed: () => _go(context, answer.route!),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Tabs are switched to; everything else opens on top, so Back returns
  /// to Help.
  void _go(BuildContext context, String route) =>
      const {'/home', '/products', '/sales', '/manage'}.contains(route)
          ? context.go(route)
          : context.push(route);
}
