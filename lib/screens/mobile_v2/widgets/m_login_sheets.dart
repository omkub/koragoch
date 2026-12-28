/// แผ่นที่ใช้กับหน้าล็อกอินแบบใหม่: ลืมรหัสผ่าน · เลือกรหัสหลังอนุมัติ · ตั้งรหัสใหม่
library;

import 'package:flutter/material.dart';

import '../../../services/firebase_service.dart';
import '../theme/m_tokens.dart';

/// ช่องกรอกที่มีชื่อช่องอยู่ด้านบน
class LoginField extends StatelessWidget {
  final String label;
  final String? hint;
  final IconData? icon;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool enabled;
  final bool autofocus;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onSubmitted;

  /// null = ไม่ใช่ช่องรหัสผ่าน
  final bool? hidden;
  final VoidCallback? onToggleHidden;

  const LoginField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.icon,
    this.focusNode,
    this.enabled = true,
    this.autofocus = false,
    this.keyboardType,
    this.onChanged,
    this.onSubmitted,
    this.hidden,
    this.onToggleHidden,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: MText.label),
          const SizedBox(height: 4),
          TextField(
            controller: controller,
            focusNode: focusNode,
            enabled: enabled,
            autofocus: autofocus,
            obscureText: hidden ?? false,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: keyboardType,
            onChanged: onChanged,
            onSubmitted: (_) => onSubmitted?.call(),
            // iPhone ซูมหน้าจอเองเมื่อช่องกรอกเล็กกว่า 16
            style: MText.style(16),
            decoration: InputDecoration(
              hintText: hint,
              prefixIcon: icon == null ? null : Icon(icon, size: 20),
              suffixIcon: onToggleHidden == null
                  ? null
                  : IconButton(
                      tooltip: hidden! ? 'แสดงรหัสผ่าน' : 'ซ่อนรหัสผ่าน',
                      onPressed: onToggleHidden,
                      icon: Icon(
                          hidden!
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 20),
                    ),
            ),
          ),
        ],
      );
}

/// คืนข้อความจาก server เมื่อส่งคำขอแล้ว · null = ปิดโดยไม่ส่ง
Future<String?> showForgotPassword(BuildContext context,
        {String initial = ''}) =>
    _open(context, (_) => _ForgotSheet(initial), dismissible: true);

/// คืน '' = ใช้เลขท้ายบัตรต่อ · รหัสใหม่ = ตั้งเอง · null = ออกจากระบบ
/// บันทึกที่ server ในแผ่นนี้เลย ผิดพลาดก็แสดงในแผ่น ไม่ปิด
Future<String?> askCidResetChoice(BuildContext context) => _open(
    context,
    (_) => _PasswordSheet(
        offerKeep: true,
        onSave: (p) =>
            FirebaseService().chooseCidResetPassword(newPassword: p)));

/// ตั้งรหัสใหม่หลังเข้าด้วยรหัสชั่วคราว (null = ยกเลิก)
Future<String?> askNewPassword(BuildContext context) =>
    _open(context, (_) => const _PasswordSheet(offerKeep: false));

Future<String?> _open(BuildContext context, WidgetBuilder builder,
        {bool dismissible = false}) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: dismissible,
      isDismissible: dismissible,
      enableDrag: dismissible,
      builder: (ctx) => Padding(
        // ยกแผ่นขึ้นเหนือแป้นพิมพ์
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(16, dismissible ? 0 : 24, 16, 16),
            child: builder(ctx),
          ),
        ),
      ),
    );

/// รหัสใหม่ใช้ได้ไหม (null = ผ่าน)
String? checkNewPassword(String next, String confirm) {
  if (next.length < 6) return 'รหัสผ่านต้องยาวอย่างน้อย 6 ตัว';
  if (next != confirm) return 'รหัสผ่านทั้งสองช่องไม่ตรงกัน';
  return null;
}

String _message(Object e) => e.toString().replaceFirst('Exception: ', '');

Widget _errorText(String text) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(text, style: MText.style(14, color: MColors.negative)),
    );

const _spinner = SizedBox(
    width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2));

class _ForgotSheet extends StatefulWidget {
  final String initial;
  const _ForgotSheet(this.initial);

  @override
  State<_ForgotSheet> createState() => _ForgotSheetState();
}

class _ForgotSheetState extends State<_ForgotSheet> {
  late final _ctrl = TextEditingController(text: widget.initial.trim());
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final id = _ctrl.text.trim();
    if (_busy) return;
    if (id.isEmpty) {
      setState(() => _error = 'กรอกชื่อผู้ใช้ หรือเลขบัตรประชาชน');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final message = await FirebaseService().requestForgotPassword(id);
      if (mounted) Navigator.pop(context, message);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _message(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('ลืมรหัสผ่าน', style: MText.style(20, weight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
              'ส่งคำขอให้เจ้าหน้าที่ของโรงเรียน เมื่ออนุมัติแล้ว '
              'เข้าระบบด้วยเลขท้ายบัตรประชาชน 6 หลัก',
              style: MText.secondary),
          const SizedBox(height: 16),
          LoginField(
            label: 'ชื่อผู้ใช้ หรือเลขบัตรประชาชน',
            icon: Icons.person_outline_rounded,
            controller: _ctrl,
            enabled: !_busy,
            onSubmitted: _send,
          ),
          if (_error != null) _errorText(_error!),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: _busy ? null : _send,
              child: _busy ? _spinner : const Text('ส่งคำขอ')),
          const SizedBox(height: 4),
          TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('ยกเลิก')),
        ],
      );
}

class _PasswordSheet extends StatefulWidget {
  /// มีตัวเลือก "ใช้เลขท้ายบัตรต่อ" (หลังอนุมัติลืมรหัสผ่าน)
  final bool offerKeep;

  /// บันทึกก่อนปิดแผ่น (null = ใช้เลขท้ายบัตรต่อ)
  final Future<void> Function(String? password)? onSave;

  const _PasswordSheet({required this.offerKeep, this.onSave});

  @override
  State<_PasswordSheet> createState() => _PasswordSheetState();
}

class _PasswordSheetState extends State<_PasswordSheet> {
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  final _confirmFocus = FocusNode();
  late bool _setOwn = !widget.offerKeep;
  bool _hidden = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _next.dispose();
    _confirm.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  Future<void> _save({required bool keep}) async {
    if (_busy) return;
    final next = keep ? null : _next.text.trim();
    if (next != null) {
      final problem = checkNewPassword(next, _confirm.text.trim());
      if (problem != null) {
        setState(() => _error = problem);
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave?.call(next);
      if (mounted) Navigator.pop(context, next ?? '');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _message(e);
      });
    }
  }

  void _show(bool setOwn) => setState(() {
        _setOwn = setOwn;
        _error = null;
      });

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_setOwn ? 'ตั้งรหัสผ่านใหม่' : 'เลือกรหัสผ่านที่จะใช้ต่อ',
              style: MText.style(20, weight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
              widget.offerKeep
                  ? 'ตอนนี้เข้าระบบด้วยเลขท้ายบัตรประชาชน 6 หลัก'
                  : 'เข้าระบบด้วยรหัสชั่วคราว ตั้งรหัสผ่านใหม่เพื่อใช้ครั้งต่อไป',
              style: MText.secondary),
          const SizedBox(height: 16),
          if (_setOwn) ..._fields() else ..._choices(),
          if (_error != null) _errorText(_error!),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _busy
                ? null
                : () => widget.offerKeep && _setOwn
                    ? _show(false)
                    : Navigator.pop(context),
            child: Text(widget.offerKeep && _setOwn ? 'ย้อนกลับ' : 'ออกจากระบบ'),
          ),
        ],
      );

  List<Widget> _choices() => [
        FilledButton(
            onPressed: _busy ? null : () => _save(keep: true),
            child: _busy ? _spinner : const Text('ใช้เลขท้ายบัตร 6 หลักต่อ')),
        const SizedBox(height: 8),
        OutlinedButton(
            onPressed: _busy ? null : () => _show(true),
            child: const Text('ตั้งรหัสผ่านเอง')),
      ];

  List<Widget> _fields() => [
        LoginField(
          label: 'รหัสผ่านใหม่ (อย่างน้อย 6 ตัว)',
          controller: _next,
          enabled: !_busy,
          autofocus: true,
          hidden: _hidden,
          onToggleHidden: () => setState(() => _hidden = !_hidden),
          onSubmitted: _confirmFocus.requestFocus,
        ),
        const SizedBox(height: 12),
        LoginField(
          label: 'ยืนยันรหัสผ่านใหม่',
          controller: _confirm,
          focusNode: _confirmFocus,
          enabled: !_busy,
          hidden: _hidden,
          onSubmitted: () => _save(keep: false),
        ),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: _busy ? null : () => _save(keep: false),
            child: _busy ? _spinner : const Text('บันทึกและเข้าสู่ระบบ')),
      ];
}
