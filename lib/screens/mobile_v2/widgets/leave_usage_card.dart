/// แถบเขียวบนหน้ายื่นใบลา: ชื่อผู้ลา + วันลาที่ใช้ไปในปีงบ
library;

import 'package:flutter/material.dart';

import '../../../services/firebase_service.dart';
import '../../../utils/profile_image.dart';
import '../leave_usage.dart';
import '../theme/m_tokens.dart';

class LeaveUsageCard extends StatelessWidget {
  final String name;
  final String subtitle;
  final String? imageUrl;
  final String fiscalYear;

  /// null = กำลังโหลด
  final LeaveUsage? usage;

  const LeaveUsageCard({
    super.key,
    required this.name,
    required this.subtitle,
    required this.fiscalYear,
    this.imageUrl,
    this.usage,
  });

  @override
  Widget build(BuildContext context) {
    final u = usage;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: MColors.accent,
        borderRadius: BorderRadius.circular(MRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ProfileAvatar(
                imageUrl: imageUrl,
                size: 40,
                name: name.isEmpty ? '?' : name,
                backgroundColor: MColors.accentDeep,
                foregroundColor: Colors.white,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name.isEmpty ? 'กำลังโหลดข้อมูล...' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MText.title.copyWith(color: Colors.white)),
                    if (subtitle.isNotEmpty)
                      Text(subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: MText.style(12, color: Colors.white)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, color: MColors.accentDeep),
          const SizedBox(height: 10),
          Text('ใช้ไปแล้วในปีงบ $fiscalYear',
              style: MText.style(12, color: MColors.accentLight)),
          const SizedBox(height: 4),
          Row(
            children: [
              _cell('ลาป่วย', u?.sick),
              _cell('ลากิจ', u?.personal),
              _cell('รวมทุกประเภท', u?.total),
            ],
          ),
        ],
      ),
    );
  }

  Widget _cell(String label, num? days) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                days == null
                    ? '–'
                    : '${FirebaseService.formatLeaveDayCount(days)} วัน',
                style: MText.figure(16, color: Colors.white)),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MText.style(12, color: MColors.accentLight)),
          ],
        ),
      );
}
