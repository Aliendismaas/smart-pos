part of 'help_page.dart';

/// Help on a computer: search and the answers on the left, with a chip for
/// each topic; how to reach us and tips on the right.
class _DesktopHelp extends StatelessWidget {
  final _HelpPageState page;

  const _DesktopHelp(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final all = p._topics();
    final topic = all.any((t) => t.$1 == p._topic) ? p._topic : null;
    final shown =
        topic == null ? all : all.where((t) => t.$1 == topic).toList();

    final header = DesktopPageHeader(
      icon: AppIcons.help,
      title: tr('Help & support'),
    );

    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSearchField(
          key: const ValueKey('help-search'),
          hint: tr('What do you need help with?'),
          onChanged: (v) => p._set(() => p._query = v),
        ),
        if (all.length > 1) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              CountChip(
                key: const ValueKey('help-topic-all'),
                label: tr('All'),
                count: all.fold(0, (n, t) => n + t.$2.length),
                selected: topic == null,
                onTap: () => p._set(() => p._topic = null),
              ),
              for (final (i, (title, answers)) in all.indexed)
                CountChip(
                  key: ValueKey('help-topic-$i'),
                  label: title,
                  count: answers.length,
                  selected: topic == title,
                  onTap: () => p._set(() => p._topic = title),
                ),
            ],
          ),
        ],
        if (all.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: SectionCard(
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: tr('No answer found'),
                message: tr('Try other words, or ask us below.'),
              ),
            ),
          ),
        for (final (title, answers) in shown) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 24, 4, 10),
            child: Text(title,
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary)),
          ),
          p._topicCard(colors, answers),
        ],
      ],
    );

    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          key: const ValueKey('help-talk'),
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconChip(
                    icon: Icons.support_agent_rounded,
                    color: colors.accent,
                    background: colors.accentSoft,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(tr('Talk to us'),
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                tr('Can\'t find the answer? Ask us and we will help.'),
                style: TextStyle(
                    fontSize: 13.5, height: 1.4, color: colors.textSecondary),
              ),
              const SizedBox(height: 14),
              p._talkPart(colors),
            ],
          ),
        ),
        const SizedBox(height: 16),
        p._tipsPart(colors),
      ],
    );

    return Scaffold(
      backgroundColor: colors.panel,
      body: SingleChildScrollView(
        key: const ValueKey('help-page'),
        primary: false,
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 20),
            LayoutBuilder(builder: (context, box) {
              if (box.maxWidth < 900) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [main, const SizedBox(height: 28), side],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: main),
                  const SizedBox(width: 24),
                  SizedBox(
                      width: box.maxWidth >= 1200 ? 360 : 320, child: side),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }
}
