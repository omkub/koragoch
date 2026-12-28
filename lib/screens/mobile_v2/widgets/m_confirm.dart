/// แผ่นยืนยันก่อนทำรายการสำคัญ (อนุมัติ / ไม่อนุมัติ / ยกเลิก / ลบ)
library;

import 'package:flutter/material.dart';

import '../theme/m_tokens.dart';

Future<bool> mConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  Color color = MColors.accent,
  String dismiss = 'ยกเลิก',
}) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: MColors.card,
    // ผู้เรียกอาจอยู่นอกชุดสีแบบใหม่ จึงครอบเอง
    builder: (ctx) => Theme(
      data: buildMobileTheme(),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: MText.style(20, weight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(message, style: MText.style(14, color: MColors.textSecondary)),
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: color),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(action),
              ),
              const SizedBox(height: 4),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(dismiss),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return ok == true;
}

/// ถามก่อนอนุมัติ — ใช้ทั้งหน้าสรุปผลและหน้ารายละเอียด
Future<bool> confirmApprove(BuildContext context, Map<String, dynamic> l) =>
    mConfirm(context,
        title: 'อนุมัติใบลานี้?',
        message: 'ใบลาของ ${l['fullName']} จะได้เลขรับทันที',
        action: 'อนุมัติ');

Future<bool> confirmReturn(BuildContext context, Map<String, dynamic> l) =>
    mConfirm(context,
        title: 'ไม่อนุมัติใบลานี้?',
        message: '${l['fullName']} จะได้รับแจ้ง และแก้ไขแล้วส่งใหม่ได้',
        action: 'ไม่อนุมัติ',
        color: MColors.negative);
