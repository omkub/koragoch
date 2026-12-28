/// ตัวเลขของหน้า "รายงานสรุปการลา" รายคน — กติกาเดียวกับรายงานใน app PC
///
/// - นับเฉพาะใบที่อนุมัติแล้ว และวันเริ่มลาอยู่ในรอบที่เลือก
/// - คนที่พ้นสภาพ นับเฉพาะปีงบที่ยังปฏิบัติงานอยู่
/// - มีใบลาแต่ไม่มีชื่อในทะเบียน = แสดงด้วย ไม่ให้ใบหายจากรายงาน
library;

import '../../services/firebase_service.dart';
import '../../services/official_trip_service.dart';
import '../../utils/admin_position.dart';
import '../../utils/staff_status.dart';
import '../../utils/teacher_sort.dart';
import '../../widgets/leave_form_data.dart';
import 'leave_actions.dart';

/// จำนวนครั้ง / วัน
typedef LeaveTally = ({int times, double days});

const _none = (times: 0, days: 0.0);

/// 3.0 → "3" · 0.5 → "0.5"
String formatCount(num v) => v % 1 == 0 ? v.toInt().toString() : v.toString();

class LeaveReportRow {
  final String name;

  /// ตำแหน่ง (กลุ่มสาระ) · ตำแหน่งบริหารในรอบนั้น · สถานะถ้าพ้นสภาพแล้ว
  final String subtitle;
  final LeaveTally sick;
  final LeaveTally personal;
  final LeaveTally maternity;

  /// ลาประเภทอื่น — รายงานของ PC ไม่มีช่องนี้ จึงไม่รวมในยอด
  final LeaveTally other;

  /// ไปราชการที่อนุมัติแล้ว · null = โหลดไม่ได้
  final LeaveTally? trips;

  const LeaveReportRow({
    required this.name,
    this.subtitle = '',
    this.sick = _none,
    this.personal = _none,
    this.maternity = _none,
    this.other = _none,
    this.trips,
  });

  int get totalTimes => sick.times + personal.times + maternity.times;
  double get totalDays => sick.days + personal.days + maternity.days;

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    return q.isEmpty || '$name $subtitle'.toLowerCase().contains(q);
  }
}

String _nameOf(Map<String, dynamic> m) =>
    (m['fullName'] ?? '').toString().trim();

/// [onlyName] = ผู้ใช้ที่ดูได้เฉพาะของตัวเอง
List<LeaveReportRow> buildLeaveReport({
  required List<Map<String, dynamic>> teachers,
  required List<Map<String, dynamic>> leaves,
  required List<Map<String, dynamic>>? trips,
  required Map<String, dynamic> round,
  required DateTime today,
  String? onlyName,
}) {
  final from = (round['startDate'] ?? '').toString();
  final to = (round['endDate'] ?? '').toString();
  bool inRound(dynamic date) => FirebaseService.isDateInRange(
      FirebaseService.formatToThaiSlashDate(date), from, to);

  final people = teachers
      .where((t) => onlyName != null
          ? _nameOf(t) == onlyName
          : _nameOf(t) != 'ผู้ดูแลระบบ' && t['is_super_admin'] != true)
      .toList();
  final known = people.map(_nameOf).toSet();

  final byName = <String, List<Map<String, dynamic>>>{};
  for (final l in leaves) {
    final name = _nameOf(l);
    if (name.isEmpty || (onlyName != null && name != onlyName)) continue;
    if (!inRound(l['startDate'])) continue;
    if (known.add(name)) {
      people.add({
        'fullName': name,
        'position': 'บุคลากร (ยังไม่มีในระบบ)',
        'department': l['department'] ?? '-',
        'isShadow': true,
      });
    }
    if (LeaveStatus.group(LeaveStatus.of(l)) == LeaveStatusGroup.approved) {
      (byName[name] ??= []).add(l);
    }
  }
  if (onlyName != null && onlyName.isNotEmpty && people.isEmpty) {
    people.add({
      'fullName': onlyName,
      'position': 'บุคลากร (ยังไม่มีข้อมูล)',
      'isShadow': true,
    });
  }

  final tripsBy = <String, LeaveTally>{};
  for (final t in trips ?? const <Map<String, dynamic>>[]) {
    if (t['status'] != OfficialTripService.approved) continue;
    if (!inRound(t['startDate'])) continue;
    final days = _daysOf(t);
    final who = {t['id_user'], ...(t['members'] as List? ?? const [])};
    for (final id in who) {
      if (id == null) continue;
      final old = tripsBy['$id'] ?? _none;
      tripsBy['$id'] = (times: old.times + 1, days: old.days + days);
    }
  }

  final start = LeaveFormData.parseDate(from);
  final fiscalYear =
      start == null ? null : StaffStatus.fiscalYearStart(start);
  final visible = people.where((t) =>
      t['isShadow'] == true ||
      fiscalYear == null ||
      StaffStatus.activeDuring(t, fiscalYear));

  return [
    for (final t in sortedTeachers(visible))
      () {
        final mine = byName[_nameOf(t)] ?? const <Map<String, dynamic>>[];
        LeaveTally tally(bool Function(String type) test) {
          final hit =
              mine.where((l) => test((l['leaveType'] ?? '').toString()));
          return (
            times: hit.length,
            days: hit.fold(0.0, (sum, l) => sum + _daysOf(l)),
          );
        }

        return LeaveReportRow(
          name: _nameOf(t).isEmpty ? '-' : _nameOf(t),
          subtitle: _subtitle(t, round, today),
          sick: tally((x) => x.contains('ป่วย')),
          personal: tally((x) => x.contains('กิจ')),
          maternity: tally((x) => x.contains('คลอด')),
          other: tally((x) =>
              !x.contains('ป่วย') && !x.contains('กิจ') && !x.contains('คลอด')),
          trips: trips == null ? null : tripsBy['${t['id_user']}'] ?? _none,
        );
      }(),
  ];
}

double _daysOf(Map<String, dynamic> row) =>
    double.tryParse('${row['totalDays'] ?? row['days'] ?? 0}') ?? 0;

String _subtitle(
    Map<String, dynamic> t, Map<String, dynamic> round, DateTime today) {
  final position = (t['position'] ?? '-').toString();
  final department = (t['department'] ?? '').toString().trim();
  final shadow = t['isShadow'] == true;
  final admin = shadow ? '' : _adminPosition(t, round, today);
  final parts = [
    department.isEmpty || department == '-'
        ? position
        : '$position ($department)',
    if (admin.isNotEmpty) admin,
  ];
  // พ้นสภาพแล้วแต่ยังอยู่ในรายงานปีงบนั้น — บอกให้รู้ว่าตอนนี้ไม่อยู่แล้ว
  if (!shadow && !StaffStatus.isActive(t)) {
    final left = StaffStatus.leftDateOf(t);
    parts.add([
      StaffStatus.label(StaffStatus.statusOf(t)),
      if (left != null) FirebaseService.formatThaiDate(left),
    ].join(' '));
  }
  return parts.join(' · ');
}

/// ตำแหน่งบริหารในรอบที่ดู ไม่ใช่ตำแหน่งวันนี้
String _adminPosition(
    Map<String, dynamic> t, Map<String, dynamic> round, DateTime today) {
  final start = LeaveFormData.parseDate(round['startDate']);
  final end = LeaveFormData.parseDate(round['endDate']);
  if (start == null || end == null) return '';
  final until = DateTime(end.year, end.month, end.day + 1);
  if (AdminPosition.historyOf(t).isEmpty) {
    // ไม่มีประวัติ รู้แค่ตำแหน่งวันนี้ — แสดงเฉพาะรอบที่ครอบวันนี้
    final now = !today.isBefore(start) && today.isBefore(until);
    return now ? AdminPosition.positionOn(t, today) : '';
  }
  return AdminPosition.describeDuring(t, start, until,
      formatDate: FirebaseService.formatThaiDate);
}
