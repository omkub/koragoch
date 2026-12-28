/// เลือกหน้าล็อกอิน: จอแคบ + เครื่องที่เคยเข้าโรงเรียนซึ่งใช้หน้าจอมือถือแบบใหม่
/// = แบบใหม่ · นอกนั้น (app PC / แบบเดิม / ยังไม่เคยล็อกอิน) = หน้าเดิม
library;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../login_screen.dart';
import 'mobile_login_screen.dart';
import 'mobile_login_service.dart';

class LoginGate extends StatefulWidget {
  const LoginGate({super.key});

  @override
  State<LoginGate> createState() => _LoginGateState();
}

class _LoginGateState extends State<LoginGate> {
  late final Future<bool> _isNew = SharedPreferences.getInstance()
      .then(usesNewLogin)
      .catchError((_) => false);

  @override
  Widget build(BuildContext context) {
    // เกณฑ์เดียวกับ ResponsiveLayout
    if (MediaQuery.sizeOf(context).width >= 1100) return const LoginScreen();
    return FutureBuilder(
      future: _isNew,
      builder: (_, snap) => switch (snap.data) {
        null => const Scaffold(),
        true => const MobileLoginScreen(),
        false => const LoginScreen(),
      },
    );
  }
}
