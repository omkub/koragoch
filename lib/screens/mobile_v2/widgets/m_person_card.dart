/// การ์ดบุคคล: รูป + ชื่อ + รายละเอียด — ใช้ในหน้าบุคลากรและผู้ใช้งาน
library;

import 'package:flutter/material.dart';

import '../../../utils/profile_image.dart';
import '../theme/m_tokens.dart';

class MPersonCard extends StatelessWidget {
  final String name;
  final dynamic imageUrl;

  /// บรรทัดใต้ชื่อ — ค่าว่างจะไม่แสดง
  final List<String> details;

  /// ป้ายสถานะใต้รายละเอียด (เช่น แจ้งลืมรหัสผ่าน)
  final Widget? badge;
  final VoidCallback? onTap;

  const MPersonCard({
    super.key,
    required this.name,
    this.imageUrl,
    this.details = const [],
    this.badge,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(MRadius.card),
      side: const BorderSide(color: MColors.line),
    );
    return Material(
      color: MColors.card,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            ProfileAvatar(
              imageUrl: imageUrl,
              name: name,
              size: 44,
              backgroundColor: MColors.accentSoft,
              foregroundColor: MColors.accent,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: MText.title),
                  for (final d in details)
                    if (d.trim().isNotEmpty) Text(d, style: MText.secondary),
                  if (badge != null) ...[const SizedBox(height: 6), badge!],
                ],
              ),
            ),
            if (onTap != null)
              const Icon(Icons.chevron_right_rounded,
                  color: MColors.textSecondary),
          ]),
        ),
      ),
    );
  }
}
