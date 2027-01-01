import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/utils/go_back.dart';
import '../../core/widgets/ui/app_icons.dart';
import '../customers/presentation/customers_cubit.dart';
import '../desktop/desktop_frame.dart';
import '../expenses/presentation/bloc/expense_bloc.dart';
import '../inventory/presentation/inventory_cubit.dart';
import '../product/presentation/bloc/product_bloc.dart';
import 'ai_answers.dart';
import 'ai_chat.dart';
import 'ai_history_sheet.dart';
import 'ai_server.dart';
import '../sales/presentation/sales_of.dart';

/// Trezora AI: ask about the shop. Route: /ai.
///
/// For now the suggested questions are answered on this device from the
/// shop's own numbers; other questions wait for the server.
class AiPage extends StatefulWidget implements DesktopLayout {
  /// Fixed clock for tests.
  final DateTime? now;

  const AiPage({super.key, this.now});

  @override
  State<AiPage> createState() => _AiPageState();
}

class _AiPageState extends State<AiPage> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final AiChat _chat = AiChat.current;

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _chat.addListener(_changed);
    _input.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _chat.removeListener(_changed);
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    // The newest message in sight.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(_scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  AiShopData _data() {
    final customers = context.read<CustomersCubit>().state;
    return AiShopData(
      customers: customers.customers,
      payments: customers.payments,
      sales: context.readSales(),
      expenses: context.read<ExpenseBloc>().state.allExpenses,
      moves: context.read<InventoryCubit>().state.moves,
      products: context.read<ProductBloc>().state.products,
      now: _now,
      onComputer: DesktopScope.of(context),
    );
  }

  void _ask(String question, {AiTopic? topic}) {
    if (question.trim().isEmpty || _chat.busy) return;
    final onComputer = DesktopScope.of(context);
    _chat.ask(question, (t) => AiAnswers.answer(t, _data()),
        topic: topic,
        // Typed questions go to Trezora AI online when the account is on.
        online: AiServer.available
            ? (q, history) =>
                AiServer.ask(q, history, onComputer: onComputer)
            : null,
        offline: tr('Turn on your online account in Settings to ask Trezora '
            'AI anything. For now I can answer the questions below.'));
    _input.clear();
  }

  void _newChat() {
    _chat.clear();
    _focus.requestFocus();
  }

  void _history() => showAiHistory(context, _chat, now: widget.now);

  String get _greeting {
    final h = _now.hour;
    return h < 12
        ? tr('Good morning')
        : h < 17
            ? tr('Good afternoon')
            : tr('Good evening');
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final desktop = DesktopScope.of(context);
    final maxWidth = desktop ? 820.0 : double.infinity;

    Widget centred(Widget child) => Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          ),
        );

    final body = Column(
      children: [
        desktop ? _desktopBar(colors) : _phoneBar(colors),
        Expanded(
          child: _chat.isEmpty
              ? SingleChildScrollView(
                  key: const ValueKey('ai-welcome'),
                  padding: EdgeInsets.fromLTRB(
                      desktop ? 32 : 20, desktop ? 48 : 24, desktop ? 32 : 20, 24),
                  child: centred(_Welcome(
                    greeting: _greeting,
                    desktop: desktop,
                    onAsk: (t) => _ask(t.question, topic: t),
                  )),
                )
              // A chat is short: all of it laid out, so the end is known.
              : SingleChildScrollView(
                  key: const ValueKey('ai-messages'),
                  controller: _scroll,
                  padding: EdgeInsets.fromLTRB(
                      desktop ? 32 : 16, 16, desktop ? 32 : 16, 24),
                  child: Column(children: [
                    for (final (i, m) in _chat.messages.indexed)
                      centred(Padding(
                        padding: const EdgeInsets.only(bottom: 18),
                        child: _Message(
                          message: m,
                          key: ValueKey('ai-message-$i'),
                          // What to ask next, under the newest answer.
                          last: i == _chat.messages.length - 1,
                          onAsk: (t) => _ask(t.question, topic: t),
                          onAskText: _ask,
                        ),
                      )),
                  ]),
                ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(desktop ? 32 : 16, 8,
              desktop ? 32 : 16, desktop ? 20 : 12),
          child: centred(_InputBar(
            controller: _input,
            focus: _focus,
            busy: _chat.busy,
            inside: desktop,
            onSend: () => _ask(_input.text),
          )),
        ),
      ],
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            context.goBack('/home'),
      },
      child: Scaffold(
        key: const ValueKey('ai-page'),
        backgroundColor: colors.panel,
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: colors.isDark
                ? null
                : LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color.lerp(colors.panel, colors.accent, 0.04)!,
                      Color.lerp(colors.panel, colors.accent, 0.09)!,
                    ],
                  ),
          ),
          child: desktop ? body : SafeArea(child: body),
        ),
      ),
    );
  }

  Widget _phoneBar(PosColors colors) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: Row(
          children: [
            _RoundButton(
              key: const ValueKey('ai-back'),
              icon: AppIcons.back,
              tooltip: tr('Back'),
              onTap: () => context.goBack('/home'),
            ),
            const Spacer(),
            _RoundButton(
              key: const ValueKey('ai-new-chat'),
              icon: AppIcons.add,
              tooltip: tr('New chat'),
              onTap: _chat.isEmpty ? null : _newChat,
            ),
            const SizedBox(width: 10),
            _MoreMenu(
              onHistory: _history,
              child: const _RoundButton(icon: AppIcons.moreVertical),
            ),
          ],
        ),
      );

  Widget _desktopBar(PosColors colors) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 20, 0),
        child: Row(
          children: [
            Icon(AppIcons.sparkles, size: 18, color: colors.accent),
            const SizedBox(width: 8),
            Text(tr('Trezora AI'),
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary)),
            const Spacer(),
            TextButton.icon(
              key: const ValueKey('ai-history-button'),
              onPressed: _history,
              icon: const Icon(AppIcons.history, size: 18),
              label: Text(tr('History')),
              style: TextButton.styleFrom(
                foregroundColor: colors.textPrimary,
                textStyle: const TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 4),
            TextButton.icon(
              key: const ValueKey('ai-new-chat'),
              onPressed: _chat.isEmpty ? null : _newChat,
              icon: const Icon(AppIcons.add, size: 18),
              label: Text(tr('New chat')),
              style: TextButton.styleFrom(
                foregroundColor: colors.textPrimary,
                disabledForegroundColor: colors.textMuted,
                textStyle:
                    const TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 4),
            _MoreMenu(
              onHistory: _history,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(AppIcons.moreVertical,
                    size: 20, color: colors.textSecondary),
              ),
            ),
          ],
        ),
      );
}

/// The empty chat: the greeting and questions to start with.
class _Welcome extends StatelessWidget {
  final String greeting;
  final bool desktop;
  final ValueChanged<AiTopic> onAsk;

  const _Welcome(
      {required this.greeting, required this.desktop, required this.onAsk});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final size = desktop ? 30.0 : 34.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Mark(size: 64),
        const SizedBox(height: 24),
        Text(greeting,
            style: TextStyle(
                fontSize: size,
                height: 1.15,
                fontWeight: FontWeight.w700,
                color: colors.textMuted)),
        Text(tr('what do you want to know?'),
            style: TextStyle(
                fontSize: size,
                height: 1.15,
                fontWeight: FontWeight.w800,
                color: colors.textPrimary)),
        SizedBox(height: desktop ? 32 : 28),
        _Card(
          child: Column(
            children: [
              for (final (i, t) in AiTopic.values.indexed) ...[
                if (i > 0) Divider(height: 1, color: colors.divider),
                InkWell(
                  key: ValueKey('ai-suggest-${t.name}'),
                  onTap: () => onAsk(t),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                        horizontal: 20, vertical: desktop ? 16 : 18),
                    child: Row(
                      children: [
                        Icon(t.icon, size: 21, color: colors.accent),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text(t.question,
                              style: TextStyle(
                                  fontSize: desktop ? 15.5 : 16,
                                  color: colors.textPrimary)),
                        ),
                        Icon(AppIcons.arrowRight,
                            size: 19, color: colors.textMuted),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Trezora AI's sign: sparkles on an indigo circle.
class _Mark extends StatelessWidget {
  final double size;

  const _Mark({required this.size});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(colors.accent, Colors.white, 0.2)!,
            Color.lerp(colors.accent, Colors.black, 0.15)!,
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: colors.accent.withValues(alpha: 0.3),
            blurRadius: size / 3,
            offset: Offset(0, size / 12),
          ),
        ],
      ),
      child: Icon(AppIcons.sparkles, size: size * 0.48, color: Colors.white),
    );
  }
}

class _Card extends StatelessWidget {
  final Widget child;

  const _Card({required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.border),
        boxShadow: colors.isDark
            ? null
            : [
                BoxShadow(
                  color: colors.accent.withValues(alpha: 0.07),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _Message extends StatelessWidget {
  final AiMessage message;

  /// The newest message: what to ask next shows under it.
  final bool last;
  final ValueChanged<AiTopic> onAsk;
  final ValueChanged<String> onAskText;

  const _Message({
    super.key,
    required this.message,
    required this.last,
    required this.onAsk,
    required this.onAskText,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final m = message;
    // The server's own next questions, else the ones answered here.
    final next = !last || m.mine || m.working
        ? const <(String, IconData, String, VoidCallback)>[]
        : switch (m.answer) {
            final a? when a.suggestions.isNotEmpty => [
                for (final (i, q) in a.suggestions.indexed)
                  ('ai-next-$i', AppIcons.sparkles, q, () => onAskText(q)),
              ],
            final a? when a.topic == null => const <(String, IconData, String, VoidCallback)>[],
            final a => [
                for (final t in a?.followUps ?? AiTopic.values)
                  ('ai-follow-${t.name}', t.icon, t.question, () => onAsk(t)),
              ],
          };
    if (m.mine) {
      return Align(
        alignment: Alignment.centerRight,
        child: LayoutBuilder(
          builder: (context, box) => ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth * 0.8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(
                color: colors.accent,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(20),
                  topRight: Radius.circular(20),
                  bottomLeft: Radius.circular(20),
                  bottomRight: Radius.circular(6),
                ),
              ),
              child: Text(m.text,
                  style: const TextStyle(
                      fontSize: 15.5, height: 1.35, color: Colors.white)),
            ),
          ),
        ),
      );
    }

    final answer = m.answer;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Mark(size: 36),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (m.working)
                  _Working(text: m.text)
                else
                  Text(m.text,
                      style: TextStyle(
                          fontSize: 15.5,
                          height: 1.4,
                          color: colors.textPrimary)),
                if (answer != null && answer.rows.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _Card(
                    child: Column(
                      children: [
                        for (final (i, r) in answer.rows.indexed) ...[
                          if (i > 0) Divider(height: 1, color: colors.divider),
                          _AnswerRow(
                              row: r, number: answer.steps ? i + 1 : null),
                        ],
                      ],
                    ),
                  ),
                ],
                if (answer?.moreRoute case final route?) ...[
                  const SizedBox(height: 6),
                  InkWell(
                    key: const ValueKey('ai-more-link'),
                    // Plans is a main page, not one on top.
                    onTap: () => route == '/subscription'
                        ? context.go(route)
                        : context.push(route),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(answer!.moreLabel ?? '',
                                style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: colors.accent)),
                          ),
                          const SizedBox(width: 6),
                          Icon(AppIcons.arrowRight,
                              size: 16, color: colors.accent),
                        ],
                      ),
                    ),
                  ),
                ],
                if (next.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (key, icon, label, ask) in next)
                        ActionChip(
                          key: ValueKey(key),
                          avatar: Icon(icon, size: 16, color: colors.accent),
                          label: Text(label),
                          onPressed: ask,
                          backgroundColor: colors.card,
                          side: BorderSide(color: colors.border),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20)),
                          labelStyle: TextStyle(
                              fontSize: 13.5, color: colors.textPrimary),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// "Checking who owes what…" with a small turning circle.
class _Working extends StatelessWidget {
  final String text;

  const _Working({required this.text});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Row(
      key: const ValueKey('ai-working'),
      children: [
        Flexible(
          child: Text(text.isEmpty ? tr('Thinking…') : text,
              style: TextStyle(fontSize: 15.5, color: colors.textSecondary)),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(
              strokeWidth: 2, color: colors.accent),
        ),
      ],
    );
  }
}

class _AnswerRow extends StatelessWidget {
  final AiRow row;

  /// Set for steps.
  final int? number;

  const _AnswerRow({required this.row, this.number});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final route = row.route;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          if (number != null) ...[
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.accent.withValues(alpha: 0.12),
              ),
              child: Text('$number',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colors.accent)),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(row.title,
                    // Steps in full; names on one line.
                    maxLines: number == null ? 1 : null,
                    overflow: number == null ? TextOverflow.ellipsis : null,
                    style: TextStyle(
                        fontSize: 15,
                        height: 1.35,
                        fontWeight:
                            number == null ? FontWeight.w600 : FontWeight.w400,
                        color: colors.textPrimary)),
                if (row.subtitle.isNotEmpty)
                  Text(row.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13, color: colors.textSecondary)),
              ],
            ),
          ),
          if (row.value.isNotEmpty) ...[
            const SizedBox(width: 12),
            Text(row.value,
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: row.warn ? colors.danger : colors.textPrimary)),
          ],
          if (route != null) ...[
            const SizedBox(width: 6),
            Icon(AppIcons.forward, size: 18, color: colors.textMuted),
          ],
        ],
      ),
    );
    if (route == null) return content;
    return InkWell(onTap: () => context.push(route), child: content);
  }
}

class _InputBar extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focus;
  final bool busy;

  /// The send button inside the box (computer) or beside it (phone).
  final bool inside;
  final VoidCallback onSend;

  const _InputBar({
    required this.controller,
    required this.focus,
    required this.busy,
    required this.inside,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final ready = controller.text.trim().isNotEmpty && !busy;
    final size = inside ? 44.0 : 56.0;
    final send = Material(
      key: const ValueKey('ai-send'),
      color: ready
          ? colors.accent
          : colors.accent.withValues(alpha: busy ? 0.85 : 0.45),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: ready ? onSend : null,
        child: SizedBox(
          width: size,
          height: size,
          child: busy
              ? const Padding(
                  padding: EdgeInsets.all(13),
                  child: CircularProgressIndicator(
                      strokeWidth: 2.2, color: Colors.white),
                )
              : Icon(AppIcons.arrowUp, size: size * 0.42, color: Colors.white),
        ),
      ),
    );
    final field = Container(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: colors.border),
        boxShadow: colors.isDark
            ? null
            : [
                BoxShadow(
                  color: colors.accent.withValues(alpha: 0.10),
                  blurRadius: 22,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      padding: EdgeInsets.fromLTRB(22, 4, inside ? 6 : 22, 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('ai-input'),
              controller: controller,
              focusNode: focus,
              textInputAction: TextInputAction.send,
              textCapitalization: TextCapitalization.sentences,
              // Empty or busy is checked when it is sent.
              onSubmitted: (_) {
                onSend();
                focus.requestFocus();
              },
              style: TextStyle(fontSize: 16, color: colors.textPrimary),
              decoration: InputDecoration(
                hintText: tr('Ask anything about your shop…'),
                hintStyle: TextStyle(color: colors.textMuted),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
          if (inside) send,
        ],
      ),
    );
    if (inside) return field;
    return Row(
      children: [
        Expanded(child: field),
        const SizedBox(width: 12),
        send,
      ],
    );
  }
}

/// ⋮: History, plans and help. AI credits join here once they are decided.
class _MoreMenu extends StatelessWidget {
  final Widget child;
  final VoidCallback onHistory;

  const _MoreMenu({required this.child, required this.onHistory});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return PopupMenuButton<String>(
      key: const ValueKey('ai-more'),
      tooltip: tr('More'),
      color: colors.card,
      surfaceTintColor: Colors.transparent,
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.border),
      ),
      onSelected: (route) => route == 'history'
          ? onHistory()
          : route == '/subscription'
              ? context.go(route)
              : context.push(route),
      itemBuilder: (context) => [
        for (final (key, icon, label, route) in [
          ('ai-history-open', AppIcons.history, tr('History'), 'history'),
          ('ai-plans', AppIcons.crown, tr('See plans'), '/subscription'),
          ('ai-help', AppIcons.help, tr('Help & support'), '/help'),
        ])
          PopupMenuItem(
            key: ValueKey(key),
            value: route,
            height: 52,
            child: Row(
              children: [
                Icon(icon, size: 20, color: colors.textSecondary),
                const SizedBox(width: 14),
                Text(label,
                    style:
                        TextStyle(fontSize: 15.5, color: colors.textPrimary)),
              ],
            ),
          ),
      ],
      child: child,
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String? tooltip;
  final VoidCallback? onTap;

  const _RoundButton({super.key, required this.icon, this.tooltip, this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final button = Material(
      color: colors.card.withValues(alpha: onTap == null && tooltip != null ? 0.6 : 1),
      shape: CircleBorder(side: BorderSide(color: colors.border)),
      elevation: 0,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(icon,
              size: 22,
              color: onTap == null && tooltip != null
                  ? colors.textMuted
                  : colors.textPrimary),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}
