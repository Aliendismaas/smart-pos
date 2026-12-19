import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/services/phone_contacts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../customers_cubit.dart';

/// Lets the shop choose from the phone's contacts. With [many], several
/// can be ticked, and people who are customers already can't be added
/// again; otherwise tapping one chooses it. Null when closed.
Future<List<PhoneContact>?> showContactPicker(BuildContext context,
    {bool many = false}) {
  final customers = context.read<CustomersCubit>().state.customers;
  return showAppSheet<List<PhoneContact>>(
    context: context,
    title: tr('Add from contacts'),
    builder: (_) => _ContactPicker(
      many: many,
      known: {
        for (final c in customers)
          if (c.phone.isNotEmpty) PhoneContact.keyOf(c.phone),
      },
    ),
  );
}

class _ContactPicker extends StatefulWidget {
  final bool many;

  /// Number keys of the shop's customers.
  final Set<String> known;

  const _ContactPicker({required this.many, required this.known});

  @override
  State<_ContactPicker> createState() => _ContactPickerState();
}

class _ContactPickerState extends State<_ContactPicker>
    with WidgetsBindingObserver {
  ContactsAccess? _access;
  List<PhoneContact>? _contacts;
  bool _failed = false;
  String _query = '';

  /// By contact, so nobody is added twice for having two numbers.
  final Map<String, PhoneContact> _picked = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load(ask: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the phone's settings, perhaps with access now.
    if (state == AppLifecycleState.resumed &&
        _access == ContactsAccess.blocked) {
      _load(ask: false);
    }
  }

  Future<void> _load({required bool ask}) async {
    setState(() => _failed = false);
    try {
      final access = await PhoneContacts.access(ask: ask);
      if (!mounted) return;
      if (access != ContactsAccess.allowed) {
        // Without asking, Android can't tell "denied" from "blocked".
        if (ask || _access == null) setState(() => _access = access);
        return;
      }
      setState(() => _access = access);
      final contacts = await PhoneContacts.list();
      if (mounted) setState(() => _contacts = contacts);
    } catch (e) {
      debugPrint('Could not read the contacts: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  void _tap(PhoneContact contact) {
    if (!widget.many) {
      Navigator.of(context).pop([contact]);
      return;
    }
    Haptics.select();
    setState(() {
      final was = _picked[contact.contactId];
      // The same number can also be saved under another name.
      _picked.removeWhere((id, c) =>
          id == contact.contactId || c.numberKey == contact.numberKey);
      if (!identical(was, contact)) _picked[contact.contactId] = contact;
    });
  }

  @override
  Widget build(BuildContext context) {
    final contacts = _contacts;
    if (_failed) {
      return _Message(
        icon: Icons.error_outline_rounded,
        title: tr('Could not read your contacts'),
        actionLabel: tr('Try again'),
        onAction: () => _load(ask: true),
      );
    }
    if (_access == ContactsAccess.denied || _access == ContactsAccess.blocked) {
      final blocked = _access == ContactsAccess.blocked;
      return _Message(
        icon: Icons.contacts_outlined,
        title: tr('Allow access to contacts'),
        message: blocked
            ? tr('Contacts are turned off for Smart POS. In the phone\'s '
                'settings, tap Permissions, then Contacts, then Allow.')
            : tr('Smart POS shows your contacts so you can choose '
                'customers. Only the people you choose are saved.'),
        actionLabel: blocked ? tr('Open settings') : tr('Allow'),
        onAction: blocked ? openAppSettings : () => _load(ask: true),
      );
    }
    if (contacts == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 56),
        child: Center(heightFactor: 1, child: CircularProgressIndicator()),
      );
    }
    if (contacts.isEmpty) {
      return _Message(
        icon: Icons.contacts_outlined,
        title: tr('No contacts found'),
        message: tr('There are no contacts with a phone number on this '
            'phone.'),
      );
    }

    final colors = PosColors.of(context);
    final shown = contacts.where((c) => c.matches(_query)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: AppSearchField(
            hint: tr('Search contacts'),
            onCard: true,
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    tr('No contact matches "{query}".',
                        {'query': _query.trim()}),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: colors.textSecondary),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  itemCount: shown.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: colors.divider),
                  itemBuilder: (context, i) {
                    final c = shown[i];
                    final known = widget.known.contains(c.numberKey);
                    return _ContactRow(
                      contact: c,
                      tick: widget.many,
                      known: known,
                      picked: identical(_picked[c.contactId], c),
                      onTap: widget.many && known ? null : () => _tap(c),
                    );
                  },
                ),
        ),
        if (widget.many)
          Reveal(
            visible: _picked.isNotEmpty,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: AppButton(
                key: const ValueKey('add-contacts'),
                label: trn(
                    _picked.length, 'Add {n} customer', 'Add {n} customers'),
                icon: Icons.check_rounded,
                onPressed: _picked.isEmpty
                    ? null
                    : () => Navigator.of(context).pop(_picked.values.toList()),
              ),
            ),
          ),
      ],
    );
  }
}

class _ContactRow extends StatelessWidget {
  final PhoneContact contact;
  final bool tick;
  final bool known;
  final bool picked;
  final VoidCallback? onTap;

  const _ContactRow({
    required this.contact,
    required this.tick,
    required this.known,
    required this.picked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final on = picked || (tick && known);
    return Semantics(
      checked: tick ? on : null,
      enabled: onTap != null,
      child: InkWell(
        key: ValueKey('contact-${contact.contactId}-${contact.phone}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.tile),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Row(
            children: [
              if (tick)
                Icon(
                  on
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 26,
                  color: picked
                      ? colors.accent
                      : colors.textMuted.withValues(alpha: known ? 0.5 : 1),
                )
              else
                LetterAvatar(text: contact.name),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      contact.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: tick && known
                            ? colors.textSecondary
                            : colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      contact.phone,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 14, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              if (known) ...[
                const SizedBox(width: 8),
                StatusTag(
                  label: tr('Customer'),
                  color: colors.accent,
                  background: colors.accentSoft,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _Message({
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final label = actionLabel;
    return SingleChildScrollView(
      child: EmptyState(
        icon: icon,
        title: title,
        message: message,
        action: label == null
            ? null
            : AppButton(
                label: label, expand: false, height: 48, onPressed: onAction),
      ),
    );
  }
}
