/// ผู้ใช้งาน (เมนู 4): รายชื่อ → เมนูรายคน → ฟอร์ม
///
/// หน้าตั้งค่าอื่นของ UserManagementScreen (นำเข้าข้อมูล สิทธิ์ LINE วันหยุด ฯลฯ)
/// ไม่มีบนมือถือแบบใหม่ ทำที่ app PC
library;

import 'package:flutter/material.dart';

import 'mobile_user_actions.dart';
import 'mobile_user_form.dart';
import 'mobile_user_list.dart';

class MobileUsers extends StatelessWidget {
  const MobileUsers({super.key});

  @override
  Widget build(BuildContext context) => MobileUserList(
        onAdd: openUserForm,
        onUser: (context, user, request) =>
            openUserActions(context, user, request, onEdit: openUserForm),
      );
}
