import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../core/data/hive_database.dart';
import '../../core/services/sync_service.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../staff/staff.dart';

/// The online account's Google profile photo, or the first letter of
/// [name] when there is none. Updates when the photo arrives or the phone
/// signs out.
class AccountPhoto extends StatelessWidget {
  final String name;
  final double size;
  final bool circle;

  /// False shows the letter even when there is a photo.
  final bool usePhoto;

  /// Shown without a photo, instead of the letter.
  final Widget? placeholder;

  const AccountPhoto({
    super.key,
    required this.name,
    this.size = 44,
    this.circle = false,
    this.usePhoto = true,
    this.placeholder,
  });

  @override
  Widget build(BuildContext context) {
    final letter = placeholder ?? LetterAvatar(text: name, size: size);
    if (!usePhoto || !HiveDatabase.isOpen(HiveDatabase.settingsBoxName)) {
      return letter;
    }
    return ValueListenableBuilder(
      valueListenable:
          HiveDatabase.settingsBox.listenable(keys: [SyncService.photoKey]),
      builder: (context, _, __) {
        final photo = SyncService.userPhoto;
        if (photo == null) return letter;
        return ClipRRect(
          borderRadius: BorderRadius.circular(circle ? size / 2 : size * 0.3),
          child: Image.memory(
            photo,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            errorBuilder: (_, __, ___) => letter,
          ),
        );
      },
    );
  }
}

/// A staff member's picture: the owner gets the account's Google photo
/// (the owner is who made the online account), others their first letter.
class StaffAvatar extends StatelessWidget {
  final StaffMember member;
  final double size;

  const StaffAvatar({super.key, required this.member, this.size = 44});

  @override
  Widget build(BuildContext context) => AccountPhoto(
        name: member.name,
        size: size,
        usePhoto: member.role == StaffRole.owner,
      );
}
