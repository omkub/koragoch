/// ปฏิทินเลือกวัน (พ.ศ.) แบบแผ่นเลื่อนจากล่าง — แตะวันแล้วเลือกทันที
library;

import 'package:flutter/material.dart';

import '../theme/m_tokens.dart';
import 'm_month_grid.dart';

Future<DateTime?> showMobileDatePicker(
  BuildContext context, {
  required String title,
  required DateTime initial,
  Set<String> holidays = const {},
  Set<String> workingDays = const {},
  String note = 'ตัวเลขสีแดง = วันหยุด (ไม่นับเป็นวันลา ยกเว้นลาคลอด)',
}) =>
    showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _DateSheet(
          title: title,
          initial: initial,
          holidays: holidays,
          workingDays: workingDays,
          note: note),
    );

class _DateSheet extends StatefulWidget {
  final String title;
  final DateTime initial;
  final Set<String> holidays;
  final Set<String> workingDays;

  /// คำอธิบายใต้ปฏิทิน ('' = ไม่แสดง)
  final String note;

  const _DateSheet({
    required this.title,
    required this.initial,
    required this.holidays,
    required this.workingDays,
    required this.note,
  });

  @override
  State<_DateSheet> createState() => _DateSheetState();
}

class _DateSheetState extends State<_DateSheet> {
  late DateTime _month = DateTime(widget.initial.year, widget.initial.month);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title, style: MText.style(20, weight: FontWeight.w600)),
            MMonthGrid(
              month: _month,
              selected: widget.initial,
              holidays: widget.holidays,
              workingDays: widget.workingDays,
              onMonthChanged: (m) => setState(() => _month = m),
              onPick: (d) => Navigator.pop(context, d),
            ),
            if (widget.note.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(widget.note, style: MText.meta),
            ],
          ],
        ),
      ),
    );
  }
}
