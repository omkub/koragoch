/// แผ่นเมนูคำสั่งจากล่างจอ — แทนเมนู ⋮ แบบป๊อปอัป
/// คำสั่งอันตราย (ลบ) แยกไว้ท้ายสุด มีเส้นคั่น ไม่ปนกับคำสั่งทั่วไป
library;

import 'package:flutter/material.dart';

import '../theme/m_tokens.dart';

class MAction<T> {
  final T value;
  final String label;
  final IconData icon;
  final bool danger;

  const MAction(this.value, this.label, this.icon, {this.danger = false});
}

/// คืน null = ปิดแผ่นโดยไม่เลือก
Future<T?> showMActions<T>(
  BuildContext context, {
  required String title,
  String subtitle = '',
  required List<MAction<T>> actions,
}) {
  final danger = actions.where((a) => a.danger);
  return showModalBottomSheet<T>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: MColors.card,
    // ผู้เรียกอาจอยู่นอกชุดสีแบบใหม่ จึงครอบเอง
    builder: (ctx) {
      Widget row(MAction<T> a) {
        final color = a.danger ? MColors.negative : MColors.accent;
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(a.icon, color: color),
          title: Text(a.label,
              style: MText.label
                  .copyWith(color: a.danger ? color : MColors.text)),
          onTap: () => Navigator.pop(ctx, a.value),
        );
      }

      return Theme(
        data: buildMobileTheme(),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: MText.style(20, weight: FontWeight.w600)),
                if (subtitle.isNotEmpty) Text(subtitle, style: MText.secondary),
                const SizedBox(height: 8),
                for (final a in actions)
                  if (!a.danger) row(a),
                if (danger.isNotEmpty) const Divider(height: 16),
                for (final a in danger) row(a),
              ],
            ),
          ),
        ),
      );
    },
  );
}
