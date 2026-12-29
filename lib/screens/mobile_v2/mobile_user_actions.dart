/// เมนูของผู้ใช้แต่ละคน: แก้ไข / สถานะบุคลากร / อนุมัติลืมรหัสผ่าน /
/// ดูรหัสผ่าน / ลบ
///
/// ⚠️ ขั้นตอนเดียวกับแท็บ "จัดการผู้ใช้งาน" ใน user_management_screen.dart
/// (app PC / แบบเดิม) — แก้กติกาที่หนึ่งต้องแก้อีกที่
library;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/firebase_service.dart';
import '../../utils/staff_status.dart';
import 'personnel_data.dart';
import 'theme/m_tokens.dart';
import 'user_error.dart';
import 'user_list_data.dart';
import 'widgets/m_action_sheet.dart';
import 'widgets/m_confirm.dart';
import 'widgets/m_date_picker.dart';
import 'widgets/m_login_sheets.dart';

enum _Do { edit, status, approve, password, delete }

/// คืน true เมื่อข้อมูลเปลี่ยน (ควรโหลดรายชื่อใหม่)
Future<bool> openUserActions(
  BuildContext context,
  Person user,
  Person? resetRequest, {
  required Future<bool> Function(BuildContext context, Person user) onEdit,
}) async {
  final name = _nameOf(user);
  final prefs = await SharedPreferences.getInstance();
  final isSelf = name == prefs.getString('currentUser');
  if (!context.mounted) return false;

  final picked = await showMActions<_Do>(context,
      title: name,
      subtitle: [
        (user['username'] ?? '').toString(),
        userRoleOf(user),
        employmentText(user),
      ].where((s) => s.trim().isNotEmpty).join(' · '),
      actions: [
        if (resetRequest != null)
          const MAction(
              _Do.approve, 'อนุมัติลืมรหัสผ่าน', Icons.lock_reset_rounded),
        const MAction(_Do.edit, 'แก้ไขข้อมูล', Icons.edit_outlined),
        StaffStatus.statusOf(user) == StaffStatus.active
            ? const MAction(_Do.status, 'พ้นสภาพ (ลาออก / เกษียณ / ย้าย)',
                Icons.person_off_outlined)
            : const MAction(_Do.status, 'แก้สถานะบุคลากร',
                Icons.settings_backup_restore_rounded),
        const MAction(_Do.password, 'ดูรหัสผ่าน', Icons.visibility_outlined),
        // ลบบัญชีที่กำลังใช้อยู่ = เข้าระบบไม่ได้อีก จึงไม่ให้ลบตัวเอง
        if (!isSelf)
          const MAction(_Do.delete, 'ลบผู้ใช้', Icons.delete_outline_rounded,
              danger: true),
      ]);
  if (picked == null || !context.mounted) return false;
  return switch (picked) {
    _Do.edit => onEdit(context, user),
    _Do.status => _changeStatus(context, user, isSelf: isSelf),
    _Do.approve => _approveReset(context, user, resetRequest!, onEdit),
    _Do.password => _viewPassword(context, user),
    _Do.delete => _deleteUser(context, user),
  };
}

String _nameOf(Person u) =>
    (u['fullName'] ?? u['name'] ?? u['username'] ?? '-').toString().trim();

void _say(BuildContext context, String text, {bool error = false}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: error ? MColors.negative : null, content: Text(text)));
}

// ── สถานะบุคลากร ──────────────────────────────────────────────────

/// ไม่ลบรายชื่อ ใบลาเก่ายังอยู่ครบ คนพ้นสภาพเข้าระบบไม่ได้และไม่ขึ้นใน
/// รายชื่อที่ใช้ทำงาน (supabase/staff_status.sql)
Future<bool> _changeStatus(BuildContext context, Person user,
    {required bool isSelf}) async {
  final client = FirebaseService().supabaseClient;
  final idUser = int.tryParse('${user['id_user']}');
  if (client == null || idUser == null) {
    _say(context, 'ตั้งสถานะไม่ได้ ไม่พบรหัสของผู้ใช้คนนี้', error: true);
    return false;
  }
  final change = await showStatusSheet(context, user, isSelf: isSelf);
  if (change == null || !context.mounted) return false;
  try {
    // เลือกแถวกลับมาด้วย — สิทธิ์ไม่พอฐานข้อมูลไม่แจ้ง error แต่ไม่แก้แถวใด
    final rows = await client
        .from('Teachers')
        .update(change.toRow())
        .eq('id_user', idUser)
        .select('id_user');
    if (rows.isEmpty) throw Exception('บัญชีนี้ไม่มีสิทธิ์แก้ผู้ใช้คนนี้');
    if (context.mounted) _say(context, change.doneText(_nameOf(user)));
    return true;
  } catch (e) {
    if (context.mounted) {
      _say(
          context,
          '$e'.contains('employment_status')
              ? 'ยังตั้งสถานะไม่ได้ — ต้องรัน supabase/staff_status.sql ก่อน'
              : 'บันทึกสถานะไม่สำเร็จ: ${userErrorText(e)}',
          error: true);
    }
    return false;
  }
}

/// คืน null = ไม่บันทึก
Future<StatusChange?> showStatusSheet(BuildContext context, Person user,
        {required bool isSelf}) =>
    showModalBottomSheet<StatusChange>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: MColors.card,
      builder: (_) => Theme(
          data: buildMobileTheme(),
          child: _StatusSheet(user: user, isSelf: isSelf)),
    );

class _StatusSheet extends StatefulWidget {
  final Person user;
  final bool isSelf;
  const _StatusSheet({required this.user, required this.isSelf});

  @override
  State<_StatusSheet> createState() => _StatusSheetState();
}

class _StatusSheetState extends State<_StatusSheet> {
  late String _status = StaffStatus.statusOf(widget.user);
  late DateTime _left =
      StaffStatus.leftDateOf(widget.user) ?? DateUtils.dateOnly(DateTime.now());

  Future<void> _pickDate() async {
    final d = await showMobileDatePicker(context,
        title: 'พ้นสภาพตั้งแต่วันที่', initial: _left, note: '');
    if (d != null && mounted) setState(() => _left = d);
  }

  @override
  Widget build(BuildContext context) {
    final change = StatusChange(_status, _left);
    final when = FirebaseService.formatThaiDate(_left);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('สถานะบุคลากร', style: MText.style(20, weight: FontWeight.w600)),
            Text(_nameOf(widget.user), style: MText.secondary),
            const SizedBox(height: 8),
            for (final s in StaffStatus.all)
              ListTile(
                contentPadding: EdgeInsets.zero,
                selected: s == _status,
                title: Text(StaffStatus.label(s),
                    style: s == _status
                        ? MText.label.copyWith(color: MColors.accent)
                        : MText.body),
                trailing: s == _status
                    ? const Icon(Icons.check_rounded, color: MColors.accent)
                    : null,
                onTap: () => setState(() => _status = s),
              ),
            if (change.leaving) ...[
              const Divider(height: 24),
              Text('พ้นสภาพตั้งแต่วันที่', style: MText.label),
              Text('วันแรกที่ไม่ได้ปฏิบัติงาน เช่น เกษียณ 1 ต.ค.',
                  style: MText.secondary),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text(when),
              ),
              const SizedBox(height: 12),
              Text(
                  change.later
                      ? 'ก่อนวันที่ $when ยังเข้าระบบได้ตามปกติ ตั้งแต่วันนั้นจะเข้าระบบไม่ได้และไม่ขึ้นในรายชื่อ'
                      : 'บันทึกแล้วจะเข้าระบบไม่ได้และไม่ขึ้นในรายชื่อ',
                  style: MText.secondary),
              Text('ใบลาเก่ายังอยู่ครบ', style: MText.secondary),
              if (widget.isSelf) ...[
                const SizedBox(height: 8),
                Text(
                    change.later
                        ? 'นี่คือบัญชีของคุณเอง ตั้งแต่วันที่ $when คุณจะเข้าระบบไม่ได้'
                        : 'นี่คือบัญชีของคุณเอง บันทึกแล้วคุณจะเข้าระบบไม่ได้ทันที',
                    style: MText.label.copyWith(color: MColors.negative)),
              ],
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(context, change),
              child: const Text('บันทึกสถานะ'),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('ยกเลิก'),
            ),
          ],
        ),
      ),
    );
  }
}

// ── ลืมรหัสผ่าน ────────────────────────────────────────────────────

/// อนุมัติแล้วรหัส = เลข 6 หลักท้ายของเลขบัตร (Edge Function password-reset)
/// ข้อความ / เงื่อนไขตรงกับ lib/widgets/forgot_password_approval.dart
Future<bool> _approveReset(
  BuildContext context,
  Person user,
  Person request,
  Future<bool> Function(BuildContext, Person) onEdit,
) async {
  final name = _nameOf(user);
  if (request['has_citizen_id'] != true) {
    final edit = await mConfirm(context,
        title: 'ยังไม่มีเลขบัตรประชาชน',
        message: 'ต้องบันทึกเลขบัตร 13 หลักของ $name ก่อน จึงจะอนุมัติได้',
        action: 'ไปกรอกเลขบัตร');
    if (!edit || !context.mounted) return false;
    return onEdit(context, user);
  }
  final ok = await mConfirm(context,
      title: 'อนุมัติลืมรหัสผ่าน?',
      message: 'รหัสผ่านของ $name จะเปลี่ยนเป็นเลข 6 หลักท้ายของเลขบัตรประชาชน '
          'อนุมัติแล้วกรุณาแจ้งเจ้าของบัญชี',
      action: 'อนุมัติ');
  if (!ok || !context.mounted) return false;
  try {
    await FirebaseService().approveForgotPassword(request['request_id']);
    if (context.mounted) {
      _say(context,
          'อนุมัติแล้ว แจ้ง $name ให้เข้าระบบด้วยเลข 6 หลักท้ายของเลขบัตร');
    }
    return true;
  } catch (e) {
    if (context.mounted) _say(context, userErrorText(e), error: true);
    return false;
  }
}

// ── ดูรหัสผ่าน ─────────────────────────────────────────────────────

/// ยืนยันด้วยรหัสผ่านของแอดมินเอง ตรวจที่ Edge Function เท่านั้น
/// รหัสที่ได้แสดงในแผ่นนี้ ปิดแล้วหายไป ไม่เก็บไว้ในรายชื่อ
Future<bool> _viewPassword(BuildContext context, Person user) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: MColors.card,
    builder: (_) =>
        Theme(data: buildMobileTheme(), child: _PasswordSheet(user: user)),
  );
  return false;
}

class _PasswordSheet extends StatefulWidget {
  final Person user;
  const _PasswordSheet({required this.user});

  @override
  State<_PasswordSheet> createState() => _PasswordSheetState();
}

class _PasswordSheetState extends State<_PasswordSheet> {
  final _own = TextEditingController();
  bool _hidden = true;
  bool _busy = false;
  String? _error;
  String? _password;

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final own = _own.text.trim();
    if (own.isEmpty) {
      setState(() => _error = 'กรุณากรอกรหัสผ่านของคุณ');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final p = await FirebaseService()
          .viewTeacherPassword(widget.user['id_user'] ?? widget.user['id'], own);
      if (!mounted) return;
      _own.clear();
      setState(() => _password = p);
    } catch (e) {
      if (mounted) setState(() => _error = userErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final password = _password;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('ดูรหัสผ่าน', style: MText.style(20, weight: FontWeight.w600)),
              Text(_nameOf(widget.user), style: MText.secondary),
              const SizedBox(height: 16),
              if (password != null) ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: mCardDecoration(),
                  child: password.isEmpty
                      ? Text('ไม่มีข้อมูลรหัสผ่านของคนนี้', style: MText.body)
                      : SelectableText(password, style: MText.figure(20)),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('ปิด'),
                ),
              ] else ...[
                LoginField(
                  label: 'รหัสผ่านของคุณ (ยืนยันตัวตน)',
                  controller: _own,
                  enabled: !_busy,
                  autofocus: true,
                  hidden: _hidden,
                  onToggleHidden: () => setState(() => _hidden = !_hidden),
                  onSubmitted: _submit,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!,
                      style: MText.body.copyWith(color: MColors.negative)),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: Text(_busy ? 'กำลังตรวจ...' : 'ดูรหัสผ่าน'),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('ยกเลิก'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ── ลบ ─────────────────────────────────────────────────────────────

Future<bool> _deleteUser(BuildContext context, Person user) async {
  final id = (user['id_user'] ?? user['id'] ?? '').toString();
  if (id.isEmpty) return false;
  final name = _nameOf(user);
  final ok = await mConfirm(context,
      title: 'ลบ $name?',
      message: 'รายการไปราชการของคนนี้จะถูกลบด้วย และย้อนกลับไม่ได้\n\n'
          'ถ้าลาออก เกษียณ หรือย้าย ให้ใช้ "พ้นสภาพ" แทน ข้อมูลเก่าจะยังอยู่ครบ',
      action: 'ลบผู้ใช้',
      color: MColors.negative);
  if (!ok || !context.mounted) return false;

  final service = FirebaseService();
  try {
    await service.deleteUser(id);
  } catch (e) {
    if (context.mounted) {
      _say(context, 'ลบไม่สำเร็จ: ${userErrorText(e)}', error: true);
    }
    return false;
  }
  // ลบรูปหลังลบแถวสำเร็จแล้วเท่านั้น — ถ้าลบแถวไม่ได้ รูปต้องยังอยู่
  final files = {
    for (final k in const [
      'profileImage',
      'photoUrl',
      'profilePhoto',
      'medicalCertificate'
    ])
      (user[k] ?? '').toString().trim()
  }..remove('');
  for (final f in files) {
    await service.deleteDriveFile(f);
  }
  if (context.mounted) _say(context, 'ลบ $name แล้ว');
  return true;
}
