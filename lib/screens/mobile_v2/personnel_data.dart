/// จัดกลุ่ม / ค้นหาบุคลากร และทำเนียบผู้บริหารตามปีงบ (ไม่มีหน้าจอ ทดสอบได้)
/// กติกาเดียวกับ personnel_screen.dart ของ app PC / แบบเดิม
library;

import '../../services/firebase_service.dart';
import '../../utils/admin_position.dart';
import '../../utils/school_info.dart';
import '../../utils/teacher_sort.dart';

typedef Person = Map<String, dynamic>;

/// รายชื่อทุกคนของโรงเรียน (รวมคนพ้นสภาพ)
///
/// getUsers คืนรายการว่างเมื่อโหลดไม่สำเร็จ ไม่โยน error — คนที่เปิดหน้านี้อยู่
/// ต้องมีชื่อตัวเองอย่างน้อยหนึ่งคน ว่าง = โหลดไม่สำเร็จ (ยกเว้นส่วนกลาง
/// ที่เปิดดูโรงเรียนใหม่ซึ่งยังไม่มีใคร)
Future<List<Person>> fetchPeople() async {
  final users = await FirebaseService().getUsers();
  if (users.isEmpty && !SchoolInfo.isSuperAdmin) {
    throw Exception('โหลดรายชื่อไม่สำเร็จ');
  }
  return users;
}

/// "26 ตุลาคม 2569 – ปัจจุบัน"
String periodText(AdminPositionPeriod p) {
  final from = p.start == null
      ? 'ก่อนเริ่มบันทึก'
      : FirebaseService.formatThaiDate(p.start!);
  final to = p.end == null
      ? 'ปัจจุบัน'
      : FirebaseService.formatThaiDate(
          p.end!.subtract(const Duration(days: 1)));
  return '$from – $to';
}

/// บัญชีกลางชื่อ "ผู้ดูแลระบบ" ไม่ใช่คน — ครูที่มีสิทธิ์ผู้ดูแลยังแสดงตามปกติ
List<Person> realPeople(Iterable<Person> users) =>
    [for (final u in users) if (u['fullName'] != 'ผู้ดูแลระบบ') u];

String groupOf(Person u) {
  final d = departmentOf(u);
  return d.isEmpty ? 'อื่นๆ' : d;
}

/// ตำแหน่งบริหารปัจจุบัน ('' = ไม่มี)
String adminRoleOf(Person u) {
  final v = (u['ตำแหน่งงานบริหาร'] ?? '').toString().trim();
  return AdminPosition.isNone(v) || v.contains('เลือก') ? '' : v;
}

/// วิทยฐานะ ('' = ไม่มี)
String academicLabel(Person u) {
  final v = academicOf(u);
  return v == '-' || v == 'ไม่มีวิทยฐานะ' ? '' : v;
}

/// กลุ่มสาระ → สมาชิก เรียงตามลำดับกลางของระบบ
/// [group] '' = ทุกกลุ่ม · [query] หาจากชื่อ ตำแหน่ง และกลุ่มสาระ
Map<String, List<Person>> groupPeople(Iterable<Person> people,
    {String group = '', String query = ''}) {
  final q = query.trim().toLowerCase();
  final byGroup = <String, List<Person>>{};
  for (final u in people) {
    final g = groupOf(u);
    if (group.isNotEmpty && g != group) continue;
    final text = [u['fullName'], adminRoleOf(u), positionOf(u), g]
        .join(' ')
        .toLowerCase();
    if (!text.contains(q)) continue;
    byGroup.putIfAbsent(g, () => []).add(u);
  }
  return {
    for (final g in sortedDepartmentNames(byGroup.keys))
      g: sortedTeachers(byGroup[g]!)
  };
}

/// ผู้ดำรงตำแหน่งหนึ่งคน · [period] ว่าง = ดำรงตลอดปีงบ
typedef RosterEntry = ({String name, dynamic image, String period});

/// ตำแหน่ง → ผู้ดำรงในปีงบ [year] (พ.ศ.) · ผอ. ก่อน แล้วรอง แล้วตำแหน่งอื่น
///
/// [users] ต้องรวมคนพ้นสภาพ เพราะผู้บริหารปีก่อนๆ ส่วนใหญ่ย้าย / เกษียณแล้ว
Map<String, List<RosterEntry>> rosterFor(Iterable<Person> users, int year) {
  // ปีงบ พ.ศ. 2570 = 1 ต.ค. 2569 ถึงก่อน 1 ต.ค. 2570
  final from = DateTime(year - 544, 10, 1);
  final until = DateTime(year - 543, 10, 1);
  final byRole = <String, List<RosterEntry>>{};
  for (final u in users) {
    final name = (u['fullName'] ?? '').toString().trim();
    if (name.isEmpty) continue;
    for (final p in AdminPosition.historyOf(u)) {
      final text = AdminPosition.describeDuring(
        {...u, 'adminPositionHistory': [p.toMap()]},
        from,
        until,
        formatDate: FirebaseService.formatThaiDate,
      );
      if (text.isEmpty) continue;
      // describeDuring คืน "ตำแหน่ง (ช่วงวันที่)" — เก็บเฉพาะช่วงวันที่
      final period = text
          .substring(p.role.length)
          .trim()
          .replaceAll(RegExp(r'^\(|\)$'), '');
      byRole
          .putIfAbsent(p.role, () => [])
          .add((name: name, image: u['profileImage'], period: period));
    }
  }
  int rank(String r) => r.contains('รอง')
      ? 1
      : r.contains('ผู้อำนวยการ')
          ? 0
          : 2;
  final roles = byRole.keys.toList()
    ..sort((a, b) {
      final c = rank(a).compareTo(rank(b));
      return c != 0 ? c : a.compareTo(b);
    });
  return {for (final r in roles) r: byRole[r]!};
}
