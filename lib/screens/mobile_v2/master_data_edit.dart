/// หมวดของข้อมูลพื้นฐาน + เพิ่ม / แก้ชื่อ / ลบ (ไม่มีหน้าจอ)
///
/// ⚠️ กติกาเดียวกับแท็บ "ข้อมูลพื้นฐานระบบ" ใน user_management_screen.dart
/// (app PC / แบบเดิม) แก้ที่หนึ่งต้องแก้อีกที่ · ตัวกันสิทธิ์จริงคือ RLS
library;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/firebase_service.dart';
import '../../utils/admin_position.dart';
import '../../utils/school_info.dart';
import '../../utils/teacher_sort.dart';
import 'personnel_data.dart';

/// [shared] = ใช้ร่วมกันทุกโรงเรียน แก้ได้เฉพาะส่วนกลาง
enum MasterTopic {
  position('ตำแหน่ง', Icons.work_outline_rounded, 'positions', 'positionName',
      'ID_Positions',
      shared: true),
  academic('วิทยฐานะ', Icons.stars_outlined, 'academics', 'AcademicsName',
      'ID_Academics',
      shared: true),
  department('กลุ่มสาระ', Icons.domain_rounded, 'departments',
      'DepartmentsName', 'ID_Departments'),
  role('สิทธิ์การเข้าถึง', Icons.shield_outlined, 'roles', 'Accessrights',
      'ID_Roles'),
  adminRole('ตำแหน่งบริหาร', Icons.account_balance_outlined, 'adminroles',
      'AdminRolesName', 'ID_AdminRoles'),
  leaveType('ประเภทการลา', Icons.description_outlined, 'LeaveTypes',
      'leaveName', 'id_leaveType',
      shared: true),
  leaveReason('เหตุผลการลา', Icons.notes_rounded, 'LeaveReasons', 'reasonName',
      'id_leaveReason');

  final String label;
  final IconData icon;
  final String table, nameField, idField;
  final bool shared;
  const MasterTopic(
      this.label, this.icon, this.table, this.nameField, this.idField,
      {this.shared = false});

  /// แก้หมวดนี้ได้ไหม — แอดมินโรงเรียนแก้ได้เฉพาะหมวดของโรงเรียน
  bool editable({required bool isAdmin, required bool isSuperAdmin}) =>
      isSuperAdmin || (isAdmin && !shared);

  Future<List<MasterItem>> load() async {
    final s = FirebaseService();
    if (this == role) {
      final rows = await s.getRoleRowsFromSupabase();
      return masterItems(this, [
        for (final r in rows) '${r['Accessrights'] ?? ''}'
      ], ownRoles: {
        for (final r in rows)
          if (r['id_school'] != null) '${r['Accessrights'] ?? ''}'.trim()
      });
    }
    return masterItems(
        this,
        await switch (this) {
          position => s.getPositions(),
          academic => s.getAcademics(),
          department => s.getDepartments(),
          role => s.getPermissions(),
          adminRole => s.getAdminRoles(),
          leaveType => s.getLeaveTypes(),
          leaveReason => s.getLeaveReasons(),
        });
  }
}

/// [locked] = รายการหลักของระบบ แก้หรือลบไม่ได้แม้เป็นแอดมิน
typedef MasterItem = ({String name, bool locked});

/// [ownRoles] = สิทธิ์ที่โรงเรียนเพิ่มเอง นอกนั้นเป็นสิทธิ์หลัก (ล็อก)
List<MasterItem> masterItems(MasterTopic topic, List<String> names,
        {Set<String> ownRoles = const {}}) =>
    [
      for (final n in {for (final n in names) n.trim()})
        if (n.isNotEmpty && !n.contains('เลือก'))
          (
            name: n,
            locked: switch (topic) {
              MasterTopic.role => !ownRoles.contains(n),
              MasterTopic.adminRole => AdminPosition.isNone(n),
              _ => false,
            }
          ),
    ];

/// ข้อความเตือนของชื่อที่กรอก (null = ใช้ได้) · [current] = ชื่อเดิมตอนแก้
String? masterNameProblem(String name, List<MasterItem> items,
    [String? current]) {
  final n = name.trim();
  if (n.isEmpty) return 'กรอกชื่อรายการ';
  // รายชื่อตัวเลือกทุกหน้าซ่อนคำว่า "เลือก" (ใช้กับ ---เลือก---)
  if (n.contains('เลือก')) return 'ใช้คำว่า "เลือก" ในชื่อไม่ได้';
  final same = items.any((i) =>
      i.name != current && i.name.toLowerCase() == n.toLowerCase());
  return same ? 'มีรายการนี้อยู่แล้ว' : null;
}

/// จำนวนบุคลากรในโรงเรียนนี้ที่ใช้รายการอยู่ (null = หมวดที่ไม่ผูกกับบุคลากร)
Future<int?> masterUsage(MasterTopic topic, String name) async {
  final String Function(Person)? read = switch (topic) {
    MasterTopic.position => positionOf,
    MasterTopic.academic => academicOf,
    MasterTopic.department => departmentOf,
    MasterTopic.adminRole => adminRoleOf,
    // สิทธิ์: ฐานข้อมูลไม่ให้ลบถ้ายังมีคนใช้ และบอกจำนวนเอง
    _ => null,
  };
  if (read == null) return null;
  return (await fetchPeople()).where((u) => read(u).trim() == name).length;
}

SupabaseClient get _client =>
    FirebaseService().supabaseClient ??
    (throw Exception('ยังเชื่อมต่อฐานข้อมูลไม่ได้ ลองใหม่อีกครั้ง'));

Future<void> addMasterItem(MasterTopic t, String name) async {
  final client = _client;
  final row = {t.nameField: name.trim()};
  // สิทธิ์ใหม่เป็นของโรงเรียนนี้เสมอ และฐานข้อมูลออกเลขให้
  if (t == MasterTopic.role) {
    final school = SchoolInfo.currentSchoolId;
    if (school == null) throw Exception('ยังไม่ได้เลือกโรงเรียน');
    await client.from(t.table).insert({...row, 'id_school': school});
    return;
  }
  final record = FirebaseService.withSchool(t.table, row);
  final ids = await client.from(t.table).select(t.idField);
  var next = 1;
  for (final r in ids) {
    final id = int.tryParse('${r[t.idField]}') ?? 0;
    if (id >= next) next = id + 1;
  }
  try {
    await client.from(t.table).insert({...record, t.idField: next});
  } on PostgrestException catch (e) {
    // ฐานข้อมูลออกเลขเอง หรือเลขชนกับโรงเรียนอื่นที่มองไม่เห็น → ไม่ส่งเลข
    final letDbNumber = e.code == '428C9' ||
        (e.code == '23505' && e.message.contains('_pkey'));
    if (!letDbNumber) rethrow;
    await client.from(t.table).insert(record);
  }
}

Future<void> renameMasterItem(MasterTopic t, String from, String to) async {
  final changed = await _ownRows(
          t,
          _client
              .from(t.table)
              .update({t.nameField: to.trim()}).eq(t.nameField, from))
      .select();
  // RLS ไม่ให้แก้ = ไม่มีแถวเปลี่ยนแต่ไม่ error
  if (changed.isEmpty) throw Exception('ไม่มีสิทธิ์แก้รายการนี้');
}

Future<void> deleteMasterItem(MasterTopic t, String name) async {
  final deleted = await _ownRows(
          t, _client.from(t.table).delete().eq(t.nameField, name))
      .select();
  if (deleted.isEmpty) throw Exception('ไม่มีสิทธิ์ลบรายการนี้');
}

/// ค้นด้วยชื่อ จึงต้องจำกัดโรงเรียน ไม่งั้นส่วนกลางจะแก้ของโรงเรียนอื่นไปด้วย
PostgrestFilterBuilder<T> _ownRows<T>(
    MasterTopic t, PostgrestFilterBuilder<T> query) {
  if (t.shared) return query;
  if (SchoolInfo.currentSchoolId == null) {
    throw Exception('ยังไม่ได้เลือกโรงเรียน');
  }
  return FirebaseService.inSchool(query);
}
