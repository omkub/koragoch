/// รายละเอียดใบลาของแบบใหม่ (mobile_v2)
///
/// สถานะ + ข้อมูลใบลา → ปุ่มของผู้ลา (แก้ไข / ส่งใหม่ / ยกเลิก) → ปุ่มพิจารณาของแอดมิน
library;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/firebase_service.dart';
import '../../widgets/leave_form_page.dart';
import 'leave_actions.dart';
import 'menu_access.dart';
import 'mobile_pages.dart';
import '../../utils/leave_permissions.dart';
import 'theme/m_tokens.dart';
import 'widgets/m_confirm.dart';

class MobileLeaveDetail extends StatefulWidget {
  final Map<String, dynamic> leave;
  final MenuAccess access;
  final List<Map<String, dynamic>> allUsers;
  final List<Map<String, dynamic>> allLeaves;
  final ValueChanged<Map<String, dynamic>> onEdit;

  const MobileLeaveDetail({
    super.key,
    required this.leave,
    required this.access,
    required this.allUsers,
    required this.allLeaves,
    required this.onEdit,
  });

  @override
  State<MobileLeaveDetail> createState() => _MobileLeaveDetailState();
}

class _MobileLeaveDetailState extends State<MobileLeaveDetail> {
  late Map<String, dynamic> _leave = widget.leave;
  bool _busy = false;
  bool _changed = false;

  String get _id => (_leave['requestId'] ?? '').toString();
  bool get _isAdmin => widget.access.isAdmin;

  void _close() => Navigator.of(context).pop(_changed);

  Future<void> _run(Future<String> Function() action) async {
    setState(() => _busy = true);
    try {
      final message = await action();
      if (!mounted) return;
      _changed = true;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message), backgroundColor: MColors.text));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('ทำรายการไม่สำเร็จ: $e'), backgroundColor: MColors.negative));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _approve() async {
    if (!await confirmApprove(context, _leave)) return;
    await _run(() async {
      final number = await LeaveActions.approve(_id);
      setState(() => _leave = {
            ..._leave,
            'status': LeaveStatus.approveTo,
            'receiveNumber': number,
          });
      return 'อนุมัติแล้ว (รับที่ $number)';
    });
  }

  Future<void> _return() async {
    if (!await confirmReturn(context, _leave)) return;
    await _run(() async {
      await LeaveActions.returnToApplicant(_id);
      setState(() => _leave = {..._leave, 'status': LeaveStatus.returnTo});
      return 'ไม่อนุมัติแล้ว ผู้ลาแก้ไขแล้วส่งใหม่ได้';
    });
  }

  /// เจ้าของ = "ยกเลิกใบลา" · แอดมินกับใบของคนอื่น = "ลบใบลา" (ลบถาวรเหมือนกัน)
  Future<void> _delete({required bool own}) async {
    final verb = own ? 'ยกเลิกใบลา' : 'ลบใบลา';
    if (!await mConfirm(context,
        title: '$verbนี้?',
        message: own
            ? '${_leave['leaveType']} ${leaveRangeText(_leave)} จะถูกลบถาวร กู้คืนไม่ได้'
            : 'ใบลาของ ${_leave['fullName']} จะถูกลบถาวร กู้คืนไม่ได้',
        action: verb,
        color: MColors.negative,
        dismiss: 'ไม่ใช่ตอนนี้')) {
      return;
    }
    setState(() => _busy = true);
    try {
      await LeaveActions.delete(_leave);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(own ? 'ยกเลิกใบลาแล้ว' : 'ลบใบลาแล้ว')));
      _changed = true;
      _close();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('$verbไม่สำเร็จ: $e'), backgroundColor: MColors.negative));
    }
  }

  void _openDocument() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => LeaveFormPage(
        leaf: _leave,
        allUsers: widget.allUsers,
        allLeaveRequests: widget.allLeaves,
      ),
    ));
  }

  void _edit() {
    Navigator.of(context).pop(_changed);
    widget.onEdit(_leave);
  }

  @override
  Widget build(BuildContext context) {
    final status = LeaveStatus.of(_leave);
    final group = LeaveStatus.group(status);
    final own = LeavePermissions.isOwn(_leave, myName: widget.access.currentUser);
    final canEdit = LeavePermissions.canModify(_leave,
        role: widget.access.userRole, myName: widget.access.currentUser);
    final resubmit = own && status == LeaveStatus.returnTo;
    final medical = (_leave['medicalCertificate'] ?? '').toString().trim();
    final receiveNumber = (_leave['receiveNumber'] ?? '').toString().trim();
    final halfDay = _leave['isHalfDay'] == true
        ? (_leave['halfDayPeriod'] == 'afternoon' ? ' ครึ่งบ่าย' : ' ครึ่งเช้า')
        : '';

    final rows = <(String, String)>[
      ('ผู้ลา', (_leave['fullName'] ?? '').toString()),
      ('วันที่ลา', '${leaveRangeText(_leave)}$halfDay'),
      ('เหตุผล', (_leave['reason'] ?? '').toString()),
      ('เบอร์ติดต่อ', (_leave['phone'] ?? '').toString()),
      ('เลขรับ', receiveNumber),
    ];

    return Theme(
      data: buildMobileTheme(),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _close();
        },
        child: Scaffold(
          appBar: mobileAppBar('รายละเอียดใบลา'),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: mCardDecoration(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LeaveStatus.stamp(status, large: true),
                    const SizedBox(height: 12),
                    Text(
                        '${_leave['leaveType'] ?? ''} ${FirebaseService.formatLeaveDayCount(_leave['totalDays'])} วัน',
                        style: MText.style(20, weight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    for (final (label, value) in rows)
                      if (value.trim().isNotEmpty) _row(label, value),
                    if (medical.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () => launchUrl(Uri.parse(medical),
                              mode: LaunchMode.externalApplication),
                          icon: const Icon(Icons.attach_file_rounded, size: 18),
                          label: const Text('เปิดใบรับรองแพทย์'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (resubmit) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: MColors.negativeSoft,
                    borderRadius: BorderRadius.circular(MRadius.control),
                  ),
                  child: Text('ใบลานี้ไม่ได้รับอนุมัติ แก้ไขแล้วส่งใหม่ได้',
                      style: MText.style(14, color: MColors.onNegativeSoft)),
                ),
              ],
              const SizedBox(height: 16),
              if (_isAdmin && group != LeaveStatusGroup.approved) ...[
                _reviewButtons(group),
                const SizedBox(height: 8),
              ],
              if (resubmit) ...[
                FilledButton.icon(
                  onPressed: _busy ? null : _edit,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('แก้ไขแล้วส่งใหม่'),
                ),
                const SizedBox(height: 8),
              ] else if (canEdit) ...[
                OutlinedButton.icon(
                  onPressed: _busy ? null : _edit,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('แก้ไขใบลา'),
                ),
                const SizedBox(height: 8),
              ],
              OutlinedButton.icon(
                onPressed: _busy ? null : _openDocument,
                icon: const Icon(Icons.print_outlined, size: 18),
                label: const Text('ดูใบลา / พิมพ์'),
              ),
              if (canEdit) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  style: TextButton.styleFrom(
                      foregroundColor: MColors.negative,
                      minimumSize: const Size.fromHeight(48)),
                  onPressed: _busy ? null : () => _delete(own: own),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: Text(own ? 'ยกเลิกใบลา' : 'ลบใบลา'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 88, child: Text(label, style: MText.secondary)),
            Expanded(child: Text(value, style: MText.body)),
          ],
        ),
      );

  Widget _reviewButtons(LeaveStatusGroup group) => Row(
        children: [
          Expanded(
            child: OutlinedButton(
              style:
                  OutlinedButton.styleFrom(foregroundColor: MColors.negative),
              onPressed:
                  _busy || group == LeaveStatusGroup.returned ? null : _return,
              child: const Text('ไม่อนุมัติ'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(
              onPressed: _busy ? null : _approve,
              child: Text(_busy ? 'กำลังบันทึก...' : 'อนุมัติ'),
            ),
          ),
        ],
      );
}
