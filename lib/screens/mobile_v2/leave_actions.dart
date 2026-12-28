/// สถานะใบลา + การอนุมัติ / ไม่อนุมัติ / ลบ — ตรรกะเดียวกับหน้าประวัติมือถือเดิม
///
/// อนุมัติ = สถานะ "ส่งใบแล้ว" + ออกเลขรับ วันที่รับ เวลารับ
/// ไม่อนุมัติ = สถานะ "ยังไม่ส่ง" (ส่งกลับให้ผู้ลาแก้แล้วส่งใหม่)
/// มีแต่ผู้ดูแลระบบที่ทำได้ (ผู้บริหารไม่มีสิทธิ์อนุมัติ) — ฐานข้อมูลตรวจสิทธิ์ซ้ำอีกชั้น
library;

import 'package:flutter/material.dart';

import '../../services/firebase_service.dart';
import 'theme/m_tokens.dart';

enum LeaveStatusGroup { pending, approved, returned }

class LeaveStatus {
  LeaveStatus._();

  static const approveTo = 'ส่งใบแล้ว';
  static const returnTo = 'ยังไม่ส่ง';
  static const pending = 'รอพิจารณา';

  static String of(Map<String, dynamic> leave) =>
      (leave['status'] ?? 'รอพิจารณา').toString();

  static bool isApproved(String s) =>
      s == 'ส่งใบแล้ว' ||
      s == 'ส่งใบลาแล้ว' ||
      s == 'อนุมัติแล้ว' ||
      s == 'อนุญาต' ||
      (s.contains('อนุมัติ') && !s.contains('ไม่'));

  static LeaveStatusGroup group(String s) {
    if (isApproved(s)) return LeaveStatusGroup.approved;
    if (s.contains('รอ') || s.contains('พิจารณา')) {
      return LeaveStatusGroup.pending;
    }
    return LeaveStatusGroup.returned;
  }

  /// คำที่แสดงบนจอแบบใหม่ (ค่าในฐานข้อมูลยังเป็นคำเดิม แบบเดิม / PC ใช้อยู่)
  static String label(String s) {
    if (s.isEmpty) return '-';
    if (isApproved(s)) return 'อนุมัติแล้ว';
    if (s == returnTo || s.contains('ไม่')) return 'ไม่อนุมัติ';
    return s;
  }

  /// โทนสีของป้ายสถานะ
  static MTone tone(String s) => switch (group(s)) {
        LeaveStatusGroup.approved => MTone.approved,
        LeaveStatusGroup.pending => MTone.pending,
        LeaveStatusGroup.returned => MTone.returned,
      };

  /// ป้ายสถานะของใบลา
  static Widget stamp(String s, {bool large = false}) =>
      MStatusPill(label(s), tone: tone(s), large: large);
}

/// ช่วงวันที่ของใบลา เช่น "6 ธันวาคม 2569 – 7 ธันวาคม 2569"
String leaveRangeText(Map<String, dynamic> l) {
  final start = FirebaseService.formatThaiDate(l['startDate']);
  final end = FirebaseService.formatThaiDate(l['endDate']);
  return start == end ? start : '$start – $end';
}

class LeaveActions {
  LeaveActions._();

  static final _service = FirebaseService();

  /// อนุมัติ — คืนเลขรับที่ออกให้
  static Future<String> approve(String requestId) async {
    final receiveNumber = await _service.generateReceiveNumber();
    final now = DateTime.now();
    await _service.updateLeaveRequest(requestId, {
      'status': LeaveStatus.approveTo,
      'receiveNumber': receiveNumber,
      // คอลัมน์ receiveDate/receiveTime เป็น date/time ต้องส่ง ISO (ค.ศ.)
      'receiveDate': FirebaseService.toIsoDate(now),
      'receiveTime': FirebaseService.toIsoTime(now.hour, now.minute),
    });
    return '$receiveNumber';
  }

  /// ไม่อนุมัติ — ส่งกลับเป็น "ยังไม่ส่ง"
  static Future<void> returnToApplicant(String requestId) =>
      _service.updateLeaveRequest(requestId, {'status': LeaveStatus.returnTo});

  /// เจ้าของแก้ใบที่ไม่อนุมัติแล้วส่งใหม่ (กลับเป็น "รอพิจารณา")
  ///
  /// คืน false = บันทึกข้อมูลแล้วแต่สถานะยังไม่เปลี่ยน เพราะฐานข้อมูลยังไม่ได้รัน
  /// supabase/leave_resubmit.sql (trigger เดิมห้ามผู้ลาเปลี่ยนสถานะทุกกรณี)
  static Future<bool> resubmit(
      String requestId, Map<String, dynamic> data) async {
    try {
      await _service
          .updateLeaveRequest(requestId, {...data, 'status': LeaveStatus.pending});
      return true;
    } catch (e) {
      if (!'$e'.contains('เปลี่ยนสถานะใบลาได้เฉพาะ')) rethrow;
      await _service.updateLeaveRequest(requestId, data);
      return false;
    }
  }

  /// ลบถาวร (ลบไฟล์ใบรับรองแพทย์ที่แนบด้วย)
  static Future<void> delete(Map<String, dynamic> leave) async {
    final medicalUrl = leave['medicalCertificate']?.toString() ?? '';
    if (medicalUrl.isNotEmpty) {
      await _service.deleteDriveFileStrict(medicalUrl);
    }
    await _service
        .deleteLeaveFromSupabase(leave['requestId']?.toString() ?? '');
  }
}
