import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/firebase_service.dart';

/// อนุมัติ / ยกเลิกคำขอ "ลืมรหัสผ่าน" (ใช้ร่วมกัน app PC + มือถือ)
///
/// อนุมัติแล้วรหัสของผู้ใช้ = เลข 6 หลักท้ายของเลขบัตรประชาชน
/// (supabase/functions/password-reset — action approve)
/// ต้องมีเลขบัตรในระบบก่อน (`has_citizen_id`) ไม่งั้นแจ้งให้บันทึกเลขบัตรก่อน
///
/// [request] = แถวจาก FirebaseService.getPendingResetsFromSupabase()
/// คืน true เมื่อสถานะคำขอเปลี่ยน (ควรโหลดรายการใหม่)
Future<bool> approveForgotPasswordRequest(
    BuildContext context, Map<String, dynamic> request) async {
  final name = (request['fullName'] ?? request['username'] ?? '-').toString();

  if (request['has_citizen_id'] != true) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('ยังไม่มีเลขบัตรประชาชน',
            style: GoogleFonts.sarabun(fontWeight: FontWeight.bold)),
        content: Text(
            '"$name" ยังไม่มีเลขบัตรประชาชนในระบบ\n'
            'ต้องบันทึกเลขบัตร 13 หลักก่อน จึงจะอนุมัติได้\n\n'
            'แก้ไขข้อมูลบุคลากร → ช่อง "เลขบัตรประชาชน"',
            style: GoogleFonts.sarabun(fontSize: 14)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('ตกลง',
                style: GoogleFonts.sarabun(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    return false;
  }

  final confirm = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text('อนุมัติลืมรหัสผ่าน?',
          style: GoogleFonts.sarabun(fontWeight: FontWeight.bold)),
      content: Text(
          'รหัสผ่านของ "$name" จะเปลี่ยนเป็น\n'
          'เลข 6 หลักท้ายของเลขบัตรประชาชน\n\n'
          'อนุมัติแล้วกรุณาแจ้งเจ้าของบัญชีให้เข้าระบบด้วยชื่อผู้ใช้\n'
          'และเลข 6 หลักท้ายของเลขบัตรตัวเอง',
          style: GoogleFonts.sarabun(fontSize: 14)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text('ยกเลิก', style: GoogleFonts.sarabun(color: Colors.grey)),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF1E3A8A),
            foregroundColor: Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: Text('อนุมัติ',
              style: GoogleFonts.sarabun(fontWeight: FontWeight.bold)),
        ),
      ],
    ),
  );
  if (confirm != true || !context.mounted) return false;

  try {
    await FirebaseService().approveForgotPassword(request['request_id']);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            'อนุมัติแล้ว — แจ้ง $name ให้เข้าระบบด้วยเลข 6 หลักท้ายของเลขบัตร',
            style: GoogleFonts.sarabun()),
      ));
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: Colors.red,
        content: Text(e.toString().replaceFirst('Exception: ', ''),
            style: GoogleFonts.sarabun()),
      ));
    }
    return false;
  }
}

/// ยกเลิกคำขอ (เช่น ผู้ใช้จำรหัสได้แล้ว / ไม่ใช่เจ้าของบัญชี)
Future<bool> cancelForgotPasswordRequest(
    BuildContext context, Map<String, dynamic> request) async {
  final name = (request['fullName'] ?? request['username'] ?? '-').toString();
  final confirm = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('ยกเลิกคำขอ?',
          style: GoogleFonts.sarabun(fontWeight: FontWeight.bold)),
      content: Text('ยกเลิกคำขอลืมรหัสผ่านของ "$name" — รหัสผ่านเดิมไม่เปลี่ยน',
          style: GoogleFonts.sarabun(fontSize: 14)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text('ไม่', style: GoogleFonts.sarabun(color: Colors.grey)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text('ยกเลิกคำขอ',
              style: GoogleFonts.sarabun(
                  color: Colors.red, fontWeight: FontWeight.bold)),
        ),
      ],
    ),
  );
  if (confirm != true || !context.mounted) return false;
  try {
    await FirebaseService().cancelForgotPassword(request['request_id']);
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: Colors.red,
        content: Text(e.toString().replaceFirst('Exception: ', ''),
            style: GoogleFonts.sarabun()),
      ));
    }
    return false;
  }
}
