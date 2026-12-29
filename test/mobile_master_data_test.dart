import 'package:flutter_test/flutter_test.dart';
import 'package:school_leave_app/screens/mobile_v2/master_data_edit.dart';
import 'package:school_leave_app/screens/mobile_v2/user_error.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  Set<MasterTopic> can({bool admin = false, bool central = false}) => {
        for (final t in MasterTopic.values)
          if (t.editable(isAdmin: admin, isSuperAdmin: central)) t
      };

  test('ใครแก้หมวดไหนได้', () {
    expect(can(), isEmpty);
    expect(can(admin: true), {
      MasterTopic.department,
      MasterTopic.role,
      MasterTopic.adminRole,
      MasterTopic.leaveReason,
    });
    expect(can(admin: true, central: true), MasterTopic.values.toSet());
  });

  test('สิทธิ์หลักและ "ไม่มีตำแหน่งบริหาร" ล็อกไว้', () {
    expect(
        masterItems(MasterTopic.role, ['ครู', 'แม่บ้าน'], ownRoles: {'แม่บ้าน'}),
        [(name: 'ครู', locked: true), (name: 'แม่บ้าน', locked: false)]);
    expect(
        masterItems(
            MasterTopic.adminRole, ['ไม่มีตำแหน่งบริหาร', 'ผู้อำนวยการ']),
        [
          (name: 'ไม่มีตำแหน่งบริหาร', locked: true),
          (name: 'ผู้อำนวยการ', locked: false)
        ]);
    expect(
        masterItems(MasterTopic.department, ['---เลือก---', ' ไทย ', 'ไทย', '']),
        [(name: 'ไทย', locked: false)]);
  });

  test('ชื่อว่าง / ซ้ำ บันทึกไม่ได้ แต่แก้ตัวพิมพ์ของตัวเองได้', () {
    final items = masterItems(MasterTopic.department, ['ไทย', 'Art']);
    expect(masterNameProblem(' ', items), isNotNull);
    expect(masterNameProblem('art', items), 'มีรายการนี้อยู่แล้ว');
    expect(masterNameProblem('ART', items, 'Art'), isNull);
    expect(masterNameProblem('ไทย', items, 'Art'), isNotNull);
    expect(masterNameProblem('---เลือก---', items), isNotNull);
    expect(masterNameProblem('ศิลปะ', items), isNull);
  });

  test('ข้อความจากฐานข้อมูลอ่านรู้เรื่อง', () {
    expect(
        userErrorText(const PostgrestException(
            message: 'update or delete violates foreign key', code: '23503')),
        'ยังมีข้อมูลอื่นใช้รายการนี้อยู่');
    expect(
        userErrorText(const PostgrestException(
            message: 'ยังมีบุคลากร 2 คนใช้สิทธิ์นี้', code: 'P0001')),
        'ยังมีบุคลากร 2 คนใช้สิทธิ์นี้');
  });
}
