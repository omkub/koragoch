/// วันลาที่ใช้ไปในปีงบประมาณ (ระบบยังไม่มีข้อมูลโควตา จึงไม่แสดง "คงเหลือ")
library;

import '../../widgets/leave_form_data.dart';

class LeaveUsage {
  final num sick;
  final num personal;

  /// ทุกประเภทรวมกัน (รวมลาคลอดและประเภทที่โรงเรียนเพิ่มเอง)
  final num total;

  const LeaveUsage({this.sick = 0, this.personal = 0, this.total = 0});

  /// นับจากวันเริ่มลา ไม่นับใบที่ไม่อนุมัติ / ถูกส่งกลับ
  factory LeaveUsage.of(
      Iterable<Map<String, dynamic>> leaves, String fiscalYear) {
    num sick = 0, personal = 0, total = 0;
    for (final l in leaves) {
      if (LeaveFormData.fiscalYearOfLeave(l) != fiscalYear.trim()) continue;
      final status = (l['status'] ?? '').toString();
      if (status.contains('ไม่') || status.contains('ยกเลิก')) continue;
      final days = num.tryParse('${l['totalDays']}') ?? 0;
      final type = (l['leaveType'] ?? '').toString();
      total += days;
      if (type.contains('ป่วย')) {
        sick += days;
      } else if (type.contains('กิจ')) {
        personal += days;
      }
    }
    return LeaveUsage(sick: sick, personal: personal, total: total);
  }
}
