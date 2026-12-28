/// แผ่นเลือกรอบปีงบประมาณ — ใช้ร่วมกันในหน้าประวัติและรายงาน
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/m_tokens.dart';

/// null = ทุกรอบ
String roundName(Map<String, dynamic>? r) {
  if (r == null) return 'ทุกรอบปีงบ';
  final name = (r['roundName'] ?? '').toString().trim();
  return name.isNotEmpty ? name : 'รอบที่ ${r['round']} / ${r['year']}';
}

/// คืน null = ปิดแผ่นโดยไม่เลือก · `.round` null = เลือก "ทุกรอบ"
Future<({Map<String, dynamic>? round})?> pickRound(
  BuildContext context, {
  required List<Map<String, dynamic>> rounds,
  required Map<String, dynamic>? current,
  bool allowAll = false,
}) {
  HapticFeedback.lightImpact();
  FocusScope.of(context).unfocus();
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      Widget row(Map<String, dynamic>? r) {
        final on = current?['id'] == r?['id'];
        return ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(roundName(r),
              style: on
                  ? MText.label.copyWith(color: MColors.accent)
                  : MText.body),
          trailing: on
              ? const Icon(Icons.check_rounded, color: MColors.accent)
              : null,
          onTap: () => Navigator.pop(ctx, (round: r)),
        );
      }

      return SafeArea(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.6),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Text('เลือกรอบปีงบประมาณ',
                  style: MText.style(20, weight: FontWeight.w600)),
              const SizedBox(height: 8),
              if (allowAll) row(null),
              for (final r in rounds) row(r),
            ],
          ),
        ),
      );
    },
  );
}
