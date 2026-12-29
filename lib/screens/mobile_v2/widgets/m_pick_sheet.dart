/// แผ่นเลือกหนึ่งตัวเลือกจากล่างจอ (กลุ่มสาระ / ปีงบ ฯลฯ)
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/m_tokens.dart';

typedef MOption<T> = ({T value, String label});

/// คืน null = ปิดแผ่นโดยไม่เลือก
Future<T?> showMPicker<T>(
  BuildContext context, {
  required String title,
  required List<MOption<T>> options,
  required T current,
}) {
  HapticFeedback.lightImpact();
  FocusScope.of(context).unfocus();
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: MColors.card,
    builder: (ctx) => Theme(
      data: buildMobileTheme(),
      child: SafeArea(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Text(title, style: MText.style(20, weight: FontWeight.w600)),
              const SizedBox(height: 8),
              for (final o in options)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(o.label,
                      style: o.value == current
                          ? MText.label.copyWith(color: MColors.accent)
                          : MText.body),
                  trailing: o.value == current
                      ? const Icon(Icons.check_rounded, color: MColors.accent)
                      : null,
                  onTap: () => Navigator.pop(ctx, o.value),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// ปุ่มเต็มความกว้างที่เปิดแผ่นเลือก — แสดงค่าที่เลือกอยู่
class MPickerButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const MPickerButton({super.key, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 12)),
        child: Row(children: [
          Expanded(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          const Icon(Icons.expand_more_rounded, size: 20),
        ]),
      );
}
