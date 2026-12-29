/// ข้อความผิดพลาดที่คนอ่านเข้าใจ
library;

import 'package:supabase_flutter/supabase_flutter.dart'
    show FunctionException, PostgrestException;

/// Edge Function ตอบ 4xx มาเป็น FunctionException ซึ่งเหตุผลจริงอยู่ใน
/// details['error'] · ฐานข้อมูลตอบมาใน PostgrestException.message
String userErrorText(Object e) {
  if (e is FunctionException) {
    final d = e.details;
    return d is Map && d['error'] != null
        ? '${d['error']}'
        : 'เซิร์ฟเวอร์ตอบกลับผิดพลาด (${e.status})';
  }
  if (e is PostgrestException) {
    // ข้อความไทยที่ฐานข้อมูลเขียนไว้เองแสดงตามเดิม แปลเฉพาะข้อความดิบ
    if (!e.message.contains('violates')) return e.message;
    return switch (e.code) {
      '23503' => 'ยังมีข้อมูลอื่นใช้รายการนี้อยู่',
      '23505' => 'ข้อมูลนี้มีอยู่แล้ว',
      '42501' => 'ไม่มีสิทธิ์ทำรายการนี้',
      _ => e.message,
    };
  }
  return e.toString().replaceFirst('Exception: ', '');
}
