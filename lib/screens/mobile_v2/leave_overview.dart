/// ตัวเลขบนหน้า "สรุปผล" ของแอดมิน / ผู้บริหาร
library;

import '../../services/firebase_service.dart';
import '../../widgets/leave_form_data.dart';
import 'leave_actions.dart';

class LeaveOverview {
  /// ใบลารอพิจารณาทุกรอบ ยื่นก่อนอยู่ก่อน (ตรงกับตัวเลขบนปุ่มอนุมัติ)
  final List<Map<String, dynamic>> pending;

  /// ในรอบปีงบที่เลือก
  final int approved;

  /// จำนวนครั้งในรอบ แยกประเภท — ไม่นับใบที่ไม่อนุมัติ
  final int sick;
  final int personal;
  final int maternity;
  final int other;

  /// คนที่ลาวันนี้ (คนละครั้ง ไม่นับใบที่ไม่อนุมัติ)
  final int onLeaveToday;

  const LeaveOverview({
    this.pending = const [],
    this.approved = 0,
    this.sick = 0,
    this.personal = 0,
    this.maternity = 0,
    this.other = 0,
    this.onLeaveToday = 0,
  });

  int get total => sick + personal + maternity + other;

  /// [round] = รอบปีงบ (startDate / endDate แบบ วว/ดด/ปปปป) · null = ทุกใบ
  factory LeaveOverview.of(
    Iterable<Map<String, dynamic>> leaves, {
    Map<String, dynamic>? round,
    required DateTime today,
  }) {
    final pending = <Map<String, dynamic>>[];
    final away = <String>{};
    var approved = 0, sick = 0, personal = 0, maternity = 0, other = 0;
    final day = DateTime(today.year, today.month, today.day);

    for (final l in leaves) {
      final group = LeaveStatus.group(LeaveStatus.of(l));
      if (group == LeaveStatusGroup.pending) pending.add(l);
      if (group == LeaveStatusGroup.returned) continue;

      final start = LeaveFormData.parseDate(l['startDate']);
      final end = LeaveFormData.parseDate(l['endDate']) ?? start;
      if (start != null && !day.isBefore(start) && !day.isAfter(end!)) {
        away.add((l['id_user'] ?? l['fullName'] ?? '').toString());
      }

      if (round != null &&
          !FirebaseService.isDateInRange(
              (l['startDate'] ?? '').toString(),
              (round['startDate'] ?? '').toString(),
              (round['endDate'] ?? '').toString())) {
        continue;
      }
      if (group == LeaveStatusGroup.approved) approved++;
      final type = (l['leaveType'] ?? '').toString();
      if (type.contains('ป่วย')) {
        sick++;
      } else if (type.contains('กิจ')) {
        personal++;
      } else if (type.contains('คลอด')) {
        maternity++;
      } else {
        other++;
      }
    }

    final far = DateTime(9999);
    DateTime submitted(Map<String, dynamic> l) =>
        LeaveFormData.parseDate(l['timestamp'] ?? l['createdAt']) ?? far;
    pending.sort((a, b) => submitted(a).compareTo(submitted(b)));

    return LeaveOverview(
      pending: pending,
      approved: approved,
      sick: sick,
      personal: personal,
      maternity: maternity,
      other: other,
      onLeaveToday: away.length,
    );
  }
}
