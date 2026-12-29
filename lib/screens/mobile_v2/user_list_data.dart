/// กรอง / เรียงรายชื่อผู้ใช้งาน (ไม่มีหน้าจอ ทดสอบได้)
///
/// ⚠️ กติกาชุดเดียวกับแท็บ "จัดการผู้ใช้งาน" ใน user_management_screen.dart
/// (app PC / แบบเดิม) — แก้ที่หนึ่งต้องแก้อีกที่
library;

import '../../services/firebase_service.dart';
import '../../utils/staff_status.dart';
import 'personnel_data.dart';

enum UserFilter { active, inactive, reset }

/// key เดียวกับ PasswordResetRequests.id_user
String userKey(Person u) => (u['id_user'] ?? u['id'] ?? '').toString();

String userRoleOf(Person u) =>
    (u['permission'] ?? u['role'] ?? '').toString().trim();

/// บัญชีผู้ดูแลส่วนกลางไม่ใช่บุคลากรของโรงเรียน — เห็นเฉพาะส่วนกลางเอง
List<Person> schoolUsers(Iterable<Person> all, {required bool superAdmin}) =>
    [for (final u in all) if (superAdmin || !StaffStatus.isSuperAdmin(u)) u];

/// [waiting] = userKey ของคนที่แจ้งลืมรหัสผ่าน
List<Person> visibleUsers(
  Iterable<Person> users, {
  required UserFilter filter,
  required Set<String> waiting,
  String query = '',
}) {
  final q = query.trim().toLowerCase();
  final list = [
    for (final u in users)
      if (switch (filter) {
            UserFilter.active => StaffStatus.isActive(u),
            UserFilter.inactive => !StaffStatus.isActive(u),
            UserFilter.reset => waiting.contains(userKey(u)),
          } &&
          [userKey(u), u['fullName'], u['username']]
              .join(' ')
              .toLowerCase()
              .contains(q))
        u
  ];
  int rank(Person u) => waiting.contains(userKey(u)) ? -1 : userPriority(u);
  list.sort((a, b) {
    final c = rank(a).compareTo(rank(b));
    return c != 0 ? c : '${a['fullName']}'.compareTo('${b['fullName']}');
  });
  return list;
}

/// ผอ. → รอง → ตำแหน่งบริหารอื่น → ผู้ดูแลระบบ → วิทยฐานะสูงไปต่ำ → ทั่วไป
int userPriority(Person u) {
  final pos = (u['position'] ?? '').toString();
  final admin = adminRoleOf(u);
  final rank = (u['academicStanding'] ?? '').toString();
  final both = '$pos $admin';
  if (both.contains('ผู้อำนวยการ') && !both.contains('รอง')) return 0;
  if (both.contains('รองผู้อำนวยการ')) return 1;
  if (admin.isNotEmpty) return 2;
  if (userRoleOf(u) == 'ผู้ดูแลระบบ') return 3;
  if (rank.contains('เชี่ยวชาญพิเศษ')) return 10;
  if (rank.contains('เชี่ยวชาญ')) return 20;
  if (rank.contains('ชำนาญการพิเศษ')) return 30;
  if (rank.contains('ชำนาญการ')) return 40;
  return 100;
}

/// ตั้งพ้นสภาพล่วงหน้าไว้ วันนี้ยังปฏิบัติงานอยู่
bool leaveScheduled(Person u) =>
    StaffStatus.statusOf(u) != StaffStatus.active && StaffStatus.isActive(u);

/// "เกษียณ 1 ตุลาคม 2569" / "ย้าย มีผล 26 ตุลาคม 2569" · '' = ปฏิบัติงานปกติ
String employmentText(Person u) {
  if (StaffStatus.statusOf(u) == StaffStatus.active) return '';
  final label = StaffStatus.label(StaffStatus.statusOf(u));
  final left = StaffStatus.leftDateOf(u);
  if (left == null) return label;
  final when = FirebaseService.formatThaiDate(left);
  return leaveScheduled(u) ? '$label มีผล $when' : '$label $when';
}

/// สถานะบุคลากรที่กำลังจะบันทึก · [left] = วันแรกที่ไม่ได้ปฏิบัติงาน
class StatusChange {
  final String status;
  final DateTime left;
  const StatusChange(this.status, this.left);

  bool get leaving => status != StaffStatus.active;

  /// วันที่มีผลยังไม่ถึง = วันนี้ยังปฏิบัติงานอยู่
  bool get later => leaving && StaffStatus.isActive(toRow());

  /// ค่าที่เขียนลง Teachers — กลับมาปฏิบัติงาน = ล้างวันที่
  Map<String, dynamic> toRow() => {
        'employment_status': status,
        'left_date': leaving ? FirebaseService.toIsoDate(left) : null,
      };

  String doneText(String name) => !leaving
      ? 'คืนสถานะปฏิบัติงานให้ $name แล้ว'
      : later
          ? '$name จะเป็น ${StaffStatus.label(status)} '
              'ตั้งแต่วันที่ ${FirebaseService.formatThaiDate(left)}'
          : 'ตั้ง $name เป็น ${StaffStatus.label(status)} แล้ว';
}
