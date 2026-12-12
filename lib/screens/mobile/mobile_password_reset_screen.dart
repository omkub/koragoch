import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../services/firebase_service.dart';
import '../../widgets/forgot_password_approval.dart';

class MobilePasswordResetScreen extends StatefulWidget {
  final VoidCallback? onBack;

  const MobilePasswordResetScreen({super.key, this.onBack});

  @override
  State<MobilePasswordResetScreen> createState() => _MobilePasswordResetScreenState();
}

class _MobilePasswordResetScreenState extends State<MobilePasswordResetScreen> {
  final FirebaseService _firebaseService = FirebaseService();
  late Future<List<Map<String, dynamic>>> _future =
      _firebaseService.getPendingResetsFromSupabase();

  void _reload() {
    if (!mounted) return;
    setState(() => _future = _firebaseService.getPendingResetsFromSupabase());
  }

  // แจ้งลืมรหัสใหม่ / มีคนอนุมัติจากเครื่องอื่น → รายการอัปเดตเองไม่ต้องรีเฟรช
  VoidCallback? _stopLive;

  @override
  void initState() {
    super.initState();
    _stopLive = _firebaseService.onPasswordResetRequestsChanged(_reload);
  }

  @override
  void dispose() {
    _stopLive?.call();
    super.dispose();
  }

  /// คำขอลืมรหัสผ่าน (ตาราง PasswordResetRequests) — อนุมัติแล้วรหัส = เลขท้ายบัตร 6 หลัก
  /// ดู lib/widgets/forgot_password_approval.dart
  Future<void> _approveReset(Map<String, dynamic> request) async {
    if (await approveForgotPasswordRequest(context, request)) _reload();
  }

  Future<void> _cancelReset(Map<String, dynamic> request) async {
    if (await cancelForgotPasswordRequest(context, request)) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Color(0xFF0F172A), size: 20),
          onPressed: widget.onBack ?? () => Navigator.pop(context),
        ),
        title: Text('จัดการรหัสผ่าน',
            style: GoogleFonts.sarabun(fontSize: 18, fontWeight: FontWeight.bold, color: const Color(0xFF0F172A))),
        centerTitle: true,
        surfaceTintColor: Colors.transparent,
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final docs = snapshot.data ?? [];

          if (docs.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(40),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Colors.green.withValues(alpha: 0.1),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.check_circle_rounded, size: 64, color: Colors.green),
                    ),
                    const SizedBox(height: 24),
                    Text('ไม่มีรายการรอดำเนินการ',
                        style: GoogleFonts.sarabun(fontSize: 18, fontWeight: FontWeight.bold, color: const Color(0xFF0F172A))),
                    const SizedBox(height: 8),
                    Text('ขณะนี้ไม่มีผู้แจ้งลืมรหัสผ่านรอการอนุมัติ',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.sarabun(fontSize: 13, color: Colors.blueGrey)),
                  ],
                ),
              ),
            );
          }

          return Column(
            children: [
              // แถบแจ้งเตือนจำนวน
              Container(
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.red.shade600, Colors.red.shade800],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.notifications_active_rounded, color: Colors.white, size: 24),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'แจ้งลืมรหัสผ่าน ${docs.length} รายการ — อนุมัติแล้วรหัส = เลข 6 หลักท้ายบัตร',
                        style: GoogleFonts.sarabun(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
              // รายการครูที่แจ้งลืมรหัส
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    final user = docs[index];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.orange.withValues(alpha: 0.3), width: 1.5),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.orange.withValues(alpha: 0.05),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 22,
                                backgroundColor: Colors.orange.withValues(alpha: 0.15),
                                child: Text(
                                  (user['fullName'] ?? user['username'] ?? '?')[0],
                                  style: GoogleFonts.sarabun(
                                      fontSize: 18, fontWeight: FontWeight.bold, color: Colors.orange.shade700),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(user['fullName'] ?? user['username'] ?? '-',
                                        style: GoogleFonts.sarabun(fontSize: 15, fontWeight: FontWeight.bold)),
                                    Text((user['username'] ?? '-').toString(),
                                        style: GoogleFonts.sarabun(fontSize: 12, color: Colors.black54)),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.orange.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text('รอดำเนินการ',
                                    style: GoogleFonts.sarabun(
                                        fontSize: 10, color: Colors.orange.shade700, fontWeight: FontWeight.bold)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          const Divider(height: 1, color: Color(0xFFF1F5F9)),
                          const SizedBox(height: 12),
                          Text(
                            user['has_citizen_id'] == true
                                ? 'มีเลขบัตรประชาชนในระบบแล้ว — อนุมัติได้'
                                : 'ยังไม่มีเลขบัตรประชาชน — บันทึกเลขบัตรก่อนจึงอนุมัติได้',
                            style: GoogleFonts.sarabun(
                                fontSize: 12,
                                color: user['has_citizen_id'] == true
                                    ? Colors.green.shade700
                                    : Colors.red.shade700),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: () => _approveReset(user),
                              icon: const Icon(Icons.key_rounded, size: 18),
                              label: Text('อนุมัติ (รหัส = เลขท้ายบัตร 6 หลัก)',
                                  style: GoogleFonts.sarabun(fontWeight: FontWeight.bold, fontSize: 14)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: user['has_citizen_id'] == true
                                    ? const Color(0xFF1E3A8A)
                                    : Colors.grey,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                elevation: 0,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => _cancelReset(user),
                            child: Text('ยกเลิกคำขอ',
                                style: GoogleFonts.sarabun(color: Colors.blueGrey)),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
