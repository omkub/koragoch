import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'firebase_service.dart';

// ═══════════════════════════════════════════════════════════════
// เลขบัตรประชาชนบุคลากร — ตาราง TeacherCitizenIds
// (supabase/teachers_citizen_id.sql)
//
// อ่านได้เฉพาะเจ้าของ / แอดมินโรงเรียน / super admin (RLS)
// เขียนผ่าน RPC set_teacher_citizen_id() เท่านั้น
// กติกาตรวจเลขตรงกับ is_valid_thai_citizen_id() ในฐานข้อมูล
// และ central/src/citizenId.ts ฝั่ง web
// ═══════════════════════════════════════════════════════════════

class CitizenIdService {
  CitizenIdService._();

  static SupabaseClient? get _client => FirebaseService().supabaseClient;

  /// ตัดทุกอย่างที่ไม่ใช่ตัวเลข
  static String clean(String value) => value.replaceAll(RegExp(r'\D'), '');

  /// 13 หลัก + หลักตรวจสอบ mod 11
  static bool isValid(String value) {
    final d = clean(value);
    if (!RegExp(r'^\d{13}$').hasMatch(d)) return false;
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      sum += int.parse(d[i]) * (13 - i);
    }
    return (11 - (sum % 11)) % 10 == int.parse(d[12]);
  }

  /// 1101700203453 → 1-1017-00203-45-3 (พิมพ์ไม่ครบก็จัดเท่าที่มี)
  static String format(String value) {
    var d = clean(value);
    if (d.length > 13) d = d.substring(0, 13);
    final cuts = [1, 5, 10, 12, 13];
    final parts = <String>[];
    var start = 0;
    for (final end in cuts) {
      if (start >= d.length) break;
      parts.add(d.substring(start, end > d.length ? d.length : end));
      start = end;
    }
    return parts.join('-');
  }

  /// 1-1017-xxxxx-xx-3
  static String mask(String? value) {
    final d = clean(value ?? '');
    if (d.length != 13) return '';
    return '${d[0]}-${d.substring(1, 5)}-xxxxx-xx-${d[12]}';
  }

  /// ข้อความเตือน (null = ใช้ได้ หรือยังว่าง)
  static String? problem(String value) {
    final d = clean(value);
    if (d.isEmpty) return null;
    if (d.length != 13) return 'ต้องมี 13 หลัก (ตอนนี้ ${d.length} หลัก)';
    if (!isValid(d)) return 'เลขบัตรไม่ถูกต้อง (หลักสุดท้ายไม่ตรง)';
    return null;
  }

  /// เลขบัตรของ [idUser] ('' = ยังไม่กรอก / ไม่มีสิทธิ์เห็น / ยังไม่ได้รัน SQL)
  static Future<String> fetch(int idUser) async {
    final client = _client;
    if (client == null) return '';
    try {
      final row = await client
          .from('TeacherCitizenIds')
          .select('citizen_id')
          .eq('id_user', idUser)
          .maybeSingle();
      return (row?['citizen_id'] ?? '').toString();
    } catch (e) {
      debugPrint('⚠️  โหลดเลขบัตรไม่สำเร็จ: $e');
      return '';
    }
  }

  /// ตั้ง / ล้าง (ค่าว่าง) — โยน Exception พร้อมข้อความจากฐานข้อมูลถ้าไม่สำเร็จ
  static Future<void> save(int idUser, String value) async {
    final client = _client;
    if (client == null) throw Exception('ยังเชื่อมต่อฐานข้อมูลไม่ได้');
    try {
      await client.rpc('set_teacher_citizen_id', params: {
        'p_id_user': idUser,
        'p_citizen_id': clean(value),
      });
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }
}
