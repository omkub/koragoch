/// ออกจากระบบ (แบบใหม่) — ใช้ร่วมกันระหว่างหน้าบัญชีกับหน้าเมนู
library;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../utils/school_info.dart';
import '../../utils/web_platform.dart' as platform;
import 'mobile_login_gate.dart';
import 'theme/m_tokens.dart';

Future<void> _clearSessionPrefs(SharedPreferences prefs) async {
  await prefs.remove('isLoggedIn');
  await prefs.remove('loginAt');
  await prefs.remove('currentUser');
  await prefs.remove('userRole');
  await prefs.remove('userFullDataJson');
  platform.clearBrowserSsoStorage();
}

Future<void> mobileLogout(BuildContext context) async {
  // 'here' = ออกเฉพาะเครื่องนี้ · 'all' = ออกทุกเครื่อง (ใช้เมื่อสงสัยว่ามีคนเข้าแทน)
  final String? choice = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text("ออกจากระบบ",
          style: MText.font(fontWeight: FontWeight.w600)),
      content: Text("คุณแน่ใจหรือไม่ว่าต้องการออกจากระบบบัญชีของคุณ?",
          style: MText.font(fontSize: 14)),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, null),
            child:
                Text("ยกเลิก", style: MText.font(color: MColors.textMuted))),
        TextButton(
            onPressed: () => Navigator.pop(context, 'all'),
            child: Text("ออกจากระบบทุกเครื่อง",
                style: MText.font(
                    color: MColors.negative,
                    fontWeight: FontWeight.w600))),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
              backgroundColor: MColors.negative,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12))),
          onPressed: () => Navigator.pop(context, 'here'),
          child: Text("ยืนยัน",
              style: MText.font(
                  color: Colors.white, fontWeight: FontWeight.w600)),
        ),
      ],
    ),
  );

  if (choice != null) {
    final prefs = await SharedPreferences.getInstance();
    await _clearSessionPrefs(prefs);

    try {
      await Supabase.instance.client.auth.signOut(
          scope:
              choice == 'all' ? SignOutScope.global : SignOutScope.local);
    } catch (e) {
      debugPrint('⚠️  ออกจากระบบ Supabase ไม่สำเร็จ: $e');
    }
    SchoolInfo.reset();

    if (!context.mounted) return;
    Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => const LoginGate()),
        (route) => false);
  }
}
