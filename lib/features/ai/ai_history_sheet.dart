import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/l10n/l10n.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_ui.dart';
import 'ai_chat.dart';
import 'ai_history.dart';

/// History: the shop's saved chats by day. Tapping one opens it in [chat].
Future<void> showAiHistory(BuildContext context, AiChat chat,
        {DateTime? now}) =>
    showAppSheet<void>(
      context: context,
      title: tr('History'),
      builder: (sheet) => _History(chat: chat, now: now),
    );

class _History extends StatelessWidget {
  final AiChat chat;
  final DateTime? now;

  const _History({required this.chat, this.now});

  Future<void> _clearAll(BuildContext context) async {
    final yes = await showConfirmSheet(
      context: context,
      title: tr('Delete all chats?'),
      message: tr('Every saved chat is deleted, on all your devices.'),
      actionLabel: tr('Clear all'),
    );
    if (!yes) return;
    await AiHistory.clear();
    chat.clear();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return ListenableBuilder(
      listenable: AiHistory.changes,
      builder: (context, _) {
        final chats = AiHistory.all();
        if (chats.isEmpty) {
          return Padding(
            key: const ValueKey('ai-history-empty'),
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 28),
            child: Text(
              tr('No chats yet. Your questions and answers will show here.'),
              style: TextStyle(fontSize: 15, color: colors.textSecondary),
            ),
          );
        }
        final today = DateUtils.dateOnly(now ?? DateTime.now());
        final yesterday = today.subtract(const Duration(days: 1));
        final groups = <(String, List<AiSavedChat>)>[
          (tr('Today'), []),
          (tr('Yesterday'), []),
          (tr('Earlier'), []),
        ];
        for (final c in chats) {
          final day = DateUtils.dateOnly(c.updated);
          groups[day == today
                  ? 0
                  : day == yesterday
                      ? 1
                      : 2]
              .$2
              .add(c);
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ListView(
                key: const ValueKey('ai-history'),
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                children: [
                  for (final (i, (label, list)) in groups.indexed)
                    if (list.isNotEmpty) ...[
                      Padding(
                        padding: EdgeInsets.fromLTRB(14, i == 0 ? 2 : 12, 14, 4),
                        child: Text(label,
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: colors.textSecondary)),
                      ),
                      for (final c in list)
                        _Row(
                          chat: c,
                          open: c.id == chat.id,
                          time: i < 2
                              ? DateFormat('HH:mm').format(c.updated)
                              : DateFormat('d MMM').format(c.updated),
                          onOpen: () {
                            chat.open(c);
                            Navigator.of(context).maybePop();
                          },
                          onDelete: () async {
                            await AiHistory.delete(c.id);
                            if (chat.id == c.id) chat.clear();
                          },
                        ),
                    ],
                ],
              ),
            ),
            Divider(height: 1, color: colors.divider),
            TextButton(
              key: const ValueKey('ai-history-clear'),
              onPressed: () => _clearAll(context),
              style: TextButton.styleFrom(
                foregroundColor: colors.danger,
                padding: const EdgeInsets.symmetric(vertical: 18),
                shape: const RoundedRectangleBorder(),
              ),
              child: Text(tr('Clear all'),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ],
        );
      },
    );
  }
}

class _Row extends StatelessWidget {
  final AiSavedChat chat;

  /// The chat on the screen now.
  final bool open;
  final String time;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  const _Row({
    required this.chat,
    required this.open,
    required this.time,
    required this.onOpen,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return InkWell(
      key: ValueKey('ai-history-${chat.id}'),
      onTap: onOpen,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 2, 4),
        child: Row(
          children: [
            Expanded(
              child: Text(chat.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: open ? FontWeight.w600 : FontWeight.w400,
                      color: open ? colors.accent : colors.textPrimary)),
            ),
            const SizedBox(width: 12),
            Text(time,
                style: TextStyle(fontSize: 13.5, color: colors.textSecondary)),
            IconButton(
              key: ValueKey('ai-history-delete-${chat.id}'),
              tooltip: tr('Delete'),
              onPressed: onDelete,
              icon: Icon(AppIcons.delete, size: 20, color: colors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
