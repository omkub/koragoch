/// ตารางวันของหนึ่งเดือน (เริ่มวันอาทิตย์, พ.ศ.) — ใช้ร่วมกันทั้งแผ่นเลือกวันและปฏิทินการลา
library;

import 'package:flutter/material.dart';

import '../../../utils/leave_days.dart';
import '../theme/m_tokens.dart';

const thaiMonths = [
  'มกราคม', 'กุมภาพันธ์', 'มีนาคม', 'เมษายน', 'พฤษภาคม', 'มิถุนายน',
  'กรกฎาคม', 'สิงหาคม', 'กันยายน', 'ตุลาคม', 'พฤศจิกายน', 'ธันวาคม',
];

/// วันหยุด = เสาร์-อาทิตย์ หรือวันหยุดพิเศษ เว้นแต่เป็นวันทำงานพิเศษ
bool isDayOff(DateTime d, Set<String> holidays, Set<String> workingDays) {
  final key = LeaveDays.dateKey(d);
  if (workingDays.contains(key)) return false;
  return holidays.contains(key) ||
      d.weekday == DateTime.saturday ||
      d.weekday == DateTime.sunday;
}

class MMonthGrid extends StatelessWidget {
  /// วันใดก็ได้ในเดือนที่แสดง
  final DateTime month;
  final DateTime? selected;
  final Set<String> holidays;
  final Set<String> workingDays;

  /// วันที่มีรายการ (คีย์ LeaveDays.dateKey) — แสดงจุดใต้ตัวเลข
  final Set<String> marked;
  final ValueChanged<DateTime> onMonthChanged;
  final ValueChanged<DateTime> onPick;

  const MMonthGrid({
    super.key,
    required this.month,
    required this.onMonthChanged,
    required this.onPick,
    this.selected,
    this.holidays = const {},
    this.workingDays = const {},
    this.marked = const {},
  });

  @override
  Widget build(BuildContext context) {
    final lead = DateTime(month.year, month.month).weekday % 7;
    final count = DateTime(month.year, month.month + 1, 0).day;
    final rows = ((lead + count) / 7).ceil();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            IconButton(
                tooltip: 'เดือนก่อน',
                onPressed: () =>
                    onMonthChanged(DateTime(month.year, month.month - 1)),
                icon: const Icon(Icons.chevron_left_rounded)),
            Expanded(
              child: Text('${thaiMonths[month.month - 1]} ${month.year + 543}',
                  textAlign: TextAlign.center, style: MText.title),
            ),
            IconButton(
                tooltip: 'เดือนถัดไป',
                onPressed: () =>
                    onMonthChanged(DateTime(month.year, month.month + 1)),
                icon: const Icon(Icons.chevron_right_rounded)),
          ],
        ),
        Row(
          children: [
            for (final d in const ['อา', 'จ', 'อ', 'พ', 'พฤ', 'ศ', 'ส'])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child:
                      Text(d, textAlign: TextAlign.center, style: MText.meta),
                ),
              ),
          ],
        ),
        for (var r = 0; r < rows; r++)
          Row(
            children: [
              for (var c = 0; c < 7; c++)
                Expanded(child: _day(r * 7 + c - lead + 1, count)),
            ],
          ),
      ],
    );
  }

  Widget _day(int n, int count) {
    if (n < 1 || n > count) return const SizedBox(height: 44);
    final d = DateTime(month.year, month.month, n);
    final on = DateUtils.isSameDay(d, selected);
    final today = DateUtils.isSameDay(d, DateTime.now());
    final color = on
        ? Colors.white
        : isDayOff(d, holidays, workingDays)
            ? MColors.negative
            : MColors.text;
    return SizedBox(
      height: 44,
      child: Center(
        child: Material(
          color: on ? MColors.accent : Colors.transparent,
          shape: CircleBorder(
              side: today && !on
                  ? const BorderSide(color: MColors.accent)
                  : BorderSide.none),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => onPick(d),
            child: SizedBox(
              width: 40,
              height: 40,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Text('$n',
                      style: MText.figure(14,
                          color: color, weight: FontWeight.w500)),
                  if (marked.contains(LeaveDays.dateKey(d)))
                    Positioned(
                      bottom: 4,
                      child: Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                            color: on ? Colors.white : MColors.pending,
                            shape: BoxShape.circle),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
