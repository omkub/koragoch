/// ปุ่มเลือกประเภทการลา แถวละ 3 — รายการมาจากที่โรงเรียนตั้งไว้
library;

import 'package:flutter/material.dart';

import '../theme/m_tokens.dart';

IconData leaveTypeIcon(String type) {
  if (type.contains('ป่วย')) return Icons.medical_services_outlined;
  if (type.contains('คลอด') || type.contains('บุตร')) {
    return Icons.child_care_rounded;
  }
  if (type.contains('กิจ')) return Icons.assignment_outlined;
  if (type.contains('พักผ่อน')) return Icons.beach_access_outlined;
  return Icons.event_note_outlined;
}

class LeaveTypePicker extends StatelessWidget {
  final List<String> types;
  final String? selected;
  final ValueChanged<String> onChanged;

  const LeaveTypePicker({
    super.key,
    required this.types,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    const gap = 8.0;
    return LayoutBuilder(builder: (context, box) {
      final width = (box.maxWidth - gap * 2) / 3;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final t in types) SizedBox(width: width, child: _chip(t)),
        ],
      );
    });
  }

  Widget _chip(String type) {
    final on = type == selected;
    final color = on ? MColors.onAccentSoft : MColors.textSecondary;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(MRadius.control),
      side: BorderSide(color: on ? MColors.accent : MColors.line),
    );
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? MColors.accentSoft : MColors.card,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: () => onChanged(type),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(leaveTypeIcon(type), size: 20, color: color),
                  const SizedBox(height: 4),
                  Text(type,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: MText.style(12,
                          weight: FontWeight.w500, color: color)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
