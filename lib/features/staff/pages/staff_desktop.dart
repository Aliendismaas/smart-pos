part of 'staff_page.dart';

/// Staff on a computer: everyone who uses the till as a table, and beside
/// it what each role can do. Before PIN login is on, what it gives and the
/// button to set it up.
class _DesktopStaff extends StatelessWidget {
  final StaffPage page;

  const _DesktopStaff(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final session = StaffSession.instance;
    return Scaffold(
      backgroundColor: colors.panel,
      body: ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final enabled = session.enabled;
          final people = session.members;
          final header = DesktopPageHeader(
            icon: AppIcons.staff,
            title: tr('Staff'),
            primary: enabled
                ? BarAction(
                    key: const ValueKey('staff-add'),
                    icon: Icons.person_add_alt_1_rounded,
                    label: tr('Add staff'),
                    onTap: () => context.push('/staff/edit'),
                  )
                : BarAction(
                    key: const ValueKey('staff-setup'),
                    icon: Icons.lock_person_outlined,
                    label: tr('Set up staff'),
                    onTap: () => context.push('/staff/edit?setup=1'),
                  ),
          );
          final roles = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                child: Text(tr('What each role can do'),
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary)),
              ),
              const _Roles(),
              if (enabled) ...[
                const SizedBox(height: 20),
                AppButton(
                  key: const ValueKey('staff-off'),
                  label: tr('Turn off PIN login'),
                  icon: Icons.lock_open_rounded,
                  style: AppButtonStyle.dangerTonal,
                  onPressed: () => page._turnOff(context, session),
                ),
              ],
            ],
          );
          final main = enabled
              ? _StaffTable(people: people, me: session.current)
              : _StaffIntro(colors: colors);

          return LayoutBuilder(builder: (context, box) {
            const padding = EdgeInsets.fromLTRB(28, 24, 28, 24);
            if (box.maxWidth >= 1100 && box.maxHeight >= 560) {
              return Padding(
                padding: padding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    const SizedBox(height: 20),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                              child: enabled
                                  ? main
                                  : SingleChildScrollView(child: main)),
                          const SizedBox(width: 20),
                          SizedBox(
                            width: 400,
                            child: SingleChildScrollView(child: roles),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }
            return SingleChildScrollView(
              key: const ValueKey('staff-page'),
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: 20),
                  if (enabled) SizedBox(height: 380, child: main) else main,
                  const SizedBox(height: 24),
                  roles,
                ],
              ),
            );
          });
        },
      ),
    );
  }
}

class _StaffIntro extends StatelessWidget {
  final PosColors colors;

  const _StaffIntro({required this.colors});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.groups_2_outlined,
                  color: Colors.white, size: 34),
              const SizedBox(height: 12),
              Text(
                tr('Give everyone their own PIN'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                tr('See who made each sale, and keep prices, stock and reports '
                    'for the people you trust. Works without internet.'),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.9),
                  fontSize: 15.5,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        if (!SyncService.isConnected) ...[
          const SizedBox(height: AppSpacing.md),
          _Tip(
            text: tr('Tip: set up an online account first (Manage → Online '
                'account). Then a forgotten owner PIN can be reset with the '
                'account password, and staff can use their PIN on every '
                'phone.'),
            colors: colors,
          ),
        ],
      ],
    );
  }
}

const _roleWidth = 170.0;
const _statusWidth = 170.0;

class _StaffTable extends StatelessWidget {
  final List<StaffMember> people;
  final StaffMember? me;

  const _StaffTable({required this.people, required this.me});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return TableCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
            child: Text(
                trn(people.length, '{n} person', '{n} people'),
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary)),
          ),
          TableHead(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            columns: [
              (tr('Name'), null, false),
              (tr('Role'), _roleWidth, false),
              (tr('Sign in'), _statusWidth, false),
            ],
          ),
          Divider(height: 1, color: colors.divider),
          Expanded(
            child: ListView.builder(
              key: const ValueKey('staff-list'),
              padding: EdgeInsets.zero,
              itemCount: people.length,
              itemBuilder: (context, i) {
                final m = people[i];
                return _StaffLine(
                    key: ValueKey('staff-${m.id}'),
                    member: m,
                    isMe: m.id == me?.id);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _StaffLine extends StatelessWidget {
  final StaffMember member;
  final bool isMe;

  const _StaffLine(
      {super.key, required this.member, required this.isMe});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final m = member;
    final cell = TextStyle(fontSize: 14.5, color: colors.textSecondary);
    return InkWell(
      onTap: () => context.push('/staff/edit/${m.id}'),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.divider)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Row(
            children: [
              IconChip(
                icon: m.role.icon,
                color: m.active ? null : colors.textMuted,
                background: m.active ? null : colors.stepperBg,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(m.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary)),
                    ),
                    if (isMe) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: colors.accentSoft,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(tr('You'),
                            style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: colors.accent)),
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(
                width: _roleWidth,
                child: Text(m.role.label,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: cell),
              ),
              SizedBox(
                width: _statusWidth,
                child: Row(
                  children: [
                    Icon(
                        m.active
                            ? Icons.check_circle_rounded
                            : Icons.block_rounded,
                        size: 16,
                        color: m.active ? colors.success : colors.danger),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                          m.active ? tr('Can sign in') : tr("Can't sign in"),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: cell),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
