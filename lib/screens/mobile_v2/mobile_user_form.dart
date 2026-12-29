/// ฟอร์มเพิ่ม / แก้ไขผู้ใช้ — หน้าเต็มจอ แบ่งหมวด ปุ่มบันทึกติดล่างจอ
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../services/citizen_id_service.dart';
import '../../services/firebase_service.dart';
import '../../utils/admin_position.dart';
import '../../utils/profile_image.dart';
import '../../utils/web_platform.dart' as platform;
import 'mobile_pages.dart';
import 'personnel_data.dart';
import 'theme/m_tokens.dart';
import 'user_error.dart';
import 'user_form_data.dart';
import 'widgets/m_action_sheet.dart';
import 'widgets/m_confirm.dart';
import 'widgets/m_date_picker.dart';
import 'widgets/m_load_error.dart';
import 'widgets/m_pick_sheet.dart';

/// [user] null = เพิ่มคนใหม่ · คืน true เมื่อมีข้อมูลถูกบันทึก
Future<bool> openUserForm(BuildContext context, [Person? user]) async =>
    await Navigator.of(context).push<bool>(CupertinoPageRoute(
        builder: (_) =>
            Theme(data: buildMobileTheme(), child: MobileUserForm(user: user)))) ??
    false;

class MobileUserForm extends StatefulWidget {
  final Person? user;
  const MobileUserForm({super.key, this.user});

  @override
  State<MobileUserForm> createState() => _MobileUserFormState();
}

class _Options {
  final List<String> positions, departments, academics, roles, adminRoles;
  const _Options(this.positions, this.departments, this.academics, this.roles,
      this.adminRoles);
}

class _MobileUserFormState extends State<MobileUserForm> {
  final _service = FirebaseService();
  late final _f = widget.user == null ? UserForm() : UserForm.of(widget.user!);
  late final _title = _f.isNew ? 'เพิ่มผู้ใช้' : 'แก้ไขผู้ใช้';

  late final _name = TextEditingController(text: _f.name);
  late final _username = TextEditingController(text: _f.username);
  late final _email = TextEditingController(text: _f.email);
  late final _phone = TextEditingController(text: _f.phone);
  final _password = TextEditingController();
  final _citizen = TextEditingController();

  _Options? _options;
  bool _loadFailed = false;

  /// ใช้หาว่าใครดำรงตำแหน่งบริหารที่กำลังจะตั้งให้อยู่
  List<Person> _people = const [];
  late List<AdminPositionPeriod> _history =
      widget.user == null ? const [] : AdminPosition.historyOf(widget.user!);

  bool _hidden = true;
  bool _dirty = false;
  bool _saving = false;
  bool _uploading = false;

  /// บันทึกไปแล้วบางส่วน — ปิดฟอร์มเมื่อไรรายชื่อต้องโหลดใหม่
  bool _changed = false;
  Map<String, String> _errors = const {};
  String? _error;

  bool get _busy => _saving || _uploading;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_name, _username, _email, _phone, _password, _citizen]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final id = _f.idUser;
    try {
      final lists = Future.wait([
        _service.getPositions(),
        _service.getDepartments(),
        _service.getAcademics(),
        _service.getPermissions(),
        _service.getAdminRoles(),
      ]);
      final people = _service.getUsers();
      final citizen =
          id == null ? Future.value('') : CitizenIdService.fetch(id);
      final l = [
        for (final items in await lists)
          [
            for (final i in items)
              if (i.trim().isNotEmpty && !i.contains('เลือก')) i.trim()
          ]
      ];
      if (l[0].isEmpty || l[1].isEmpty) throw Exception('โหลดตัวเลือกไม่ได้');
      final all = await people;
      final cid = CitizenIdService.clean(await citizen);
      if (!mounted) return;
      setState(() {
        _options = _Options(l[0], l[1], l[2], l[3],
            [for (final r in l[4]) if (!AdminPosition.isNone(r)) r]);
        _people = all;
        _f
          ..originalCitizen = cid
          ..citizen = cid;
        _citizen.text = CitizenIdService.format(cid);
      });
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  void _edit(VoidCallback change) => setState(() {
        change();
        _dirty = true;
        // แก้แล้วตรวจช่องที่เคยเตือนใหม่ทันที
        if (_errors.isNotEmpty) {
          final now = _f.problems();
          _errors = {
            for (final k in _errors.keys)
              if (now[k] != null) k: now[k]!
          };
        }
      });

  Future<void> _save() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final problems = _f.problems();
    setState(() {
      _errors = problems;
      _error = problems.isEmpty ? null : problems.values.join(' · ');
      _saving = problems.isEmpty;
    });
    if (problems.isNotEmpty) return;
    try {
      await saveUserForm(_f, LiveUserStore());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('บันทึก ${_f.name.trim()} แล้ว')));
      Navigator.pop(context, true);
    } catch (e) {
      // บางขั้นอาจสำเร็จแล้ว (ตำแหน่ง / สร้างแถว) จึงให้รายชื่อโหลดใหม่เสมอ
      if (mounted) {
        setState(() {
          _changed = true;
          _error = userErrorText(e);
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _leave() async {
    if (_busy) return;
    if (_dirty) {
      final ok = await mConfirm(context,
          title: 'ออกโดยไม่บันทึก?',
          message: 'ข้อมูลที่แก้ไว้จะหายไป',
          action: 'ออกโดยไม่บันทึก',
          dismiss: 'แก้ต่อ',
          color: MColors.negative);
      if (!ok || !mounted) return;
    }
    Navigator.pop(context, _changed);
  }

  // ── รูป ──

  Future<void> _photoMenu() async {
    final remove = await showMActions<bool>(context,
        title: 'รูปโปรไฟล์',
        actions: [
          const MAction(false, 'เลือกรูปจากเครื่อง', Icons.photo_outlined),
          if (_f.photo.isNotEmpty)
            const MAction(true, 'เอารูปออก', Icons.delete_outline_rounded,
                danger: true),
        ]);
    if (remove == null || !mounted) return;
    if (remove) return _edit(() => _f.photo = '');

    final data = await platform.pickAndCompressImage();
    if (data == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final res = await _service.uploadDriveFile(
        fileData: data,
        fileName: 'Profile_${DateTime.now().millisecondsSinceEpoch}.jpg',
        mimeType: 'image/jpeg',
        folderType: 'profile',
        folderId: FirebaseService.driveProfileFolderId,
      );
      if (mounted) _edit(() => _f.photo = '${res['url'] ?? ''}');
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'อัปโหลดรูปไม่สำเร็จ: ${userErrorText(e)}');
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  // ── ตำแหน่งบริหาร ──

  /// ผู้ดำรงตำแหน่งที่เลือก ณ วันก่อนตำแหน่งใหม่มีผล ('' = ว่างอยู่)
  String get _holder {
    if (_f.adminRole.isEmpty) return '';
    final others = _people.where((u) => '${u['id_user']}' != '${_f.idUser}');
    final h = AdminPosition.holderOn(others, _f.adminRole,
        _f.adminFrom.subtract(const Duration(days: 1)));
    return (h?['fullName'] ?? '').toString();
  }

  Future<void> _deletePeriod(AdminPositionPeriod p) async {
    final ok = await mConfirm(context,
        title: 'ลบประวัติ "${p.role}"?',
        message:
            'ใช้เมื่อบันทึกผิด ถ้ารายการนี้ไปแทนคนเดิม คนเดิมจะกลับมาดำรงตำแหน่งต่อ',
        action: 'ลบประวัติ',
        color: MColors.negative);
    if (!ok || !mounted) return;
    try {
      await _service.deleteAdminPosition(p.id!);
      _changed = true;
      // อ่านใหม่ — การลบอาจต่อช่วงของรายการอื่นกลับ
      final fresh = await _service.getUsers();
      final me = fresh.where((u) => '${u['id_user']}' == '${_f.idUser}');
      if (!mounted || me.isEmpty) return;
      setState(() {
        _people = fresh;
        _history = AdminPosition.historyOf(me.first);
        _f
          ..adminRole = adminRoleOf(me.first)
          ..originalAdminRole = adminRoleOf(me.first);
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'ลบประวัติไม่สำเร็จ: ${userErrorText(e)}');
      }
    }
  }

  // ── หน้าจอ ──

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_dirty && !_changed && !_busy,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _leave();
        },
        child: Scaffold(
          backgroundColor: MColors.page,
          appBar: mobileAppBar(_title),
          body: _options == null
              ? _loadFailed
                  ? MLoadError(onRetry: () {
                      setState(() => _loadFailed = false);
                      _load();
                    })
                  : const Center(child: CircularProgressIndicator())
              : Column(children: [
                  Expanded(
                    child: AbsorbPointer(
                      absorbing: _saving,
                      // ไม่ใช้ ListView แบบสร้างทีละส่วน — ช่องที่เลื่อนพ้นจอ
                      // ต้องยังอยู่ ให้แป้นพิมพ์ "ถัดไป" ข้ามไปได้
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: _sections(_options!),
                        ),
                      ),
                    ),
                  ),
                  _saveBar(),
                ]),
        ),
      );

  Widget _saveBar() => Container(
        decoration: const BoxDecoration(
            color: MColors.card,
            border: Border(top: BorderSide(color: MColors.line))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null) ...[
                  Text(_error!,
                      style: MText.style(13, color: MColors.negative)),
                  const SizedBox(height: 8),
                ],
                FilledButton(
                  onPressed: _busy ? null : _save,
                  child: Text(_saving
                      ? 'กำลังบันทึก...'
                      : _uploading
                          ? 'กำลังอัปโหลดรูป...'
                          : 'บันทึก'),
                ),
              ],
            ),
          ),
        ),
      );

  List<Widget> _sections(_Options o) => [
        _photo(),
        const SizedBox(height: 24),
        const MobileSectionHeader(title: 'ข้อมูลส่วนตัว'),
        _text('ชื่อ-นามสกุล', _name, (v) => _f.name = v,
            error: 'name', hint: 'เช่น นางสมศรี เรียนดี'),
        _text('เบอร์โทร', _phone, (v) => _f.phone = v,
            keyboard: TextInputType.phone),
        _text('อีเมล', _email, (v) => _f.email = v,
            keyboard: TextInputType.emailAddress),
        _text('เลขบัตรประชาชน', _citizen, (v) => _f.citizen = v,
            error: 'citizen',
            hint: 'x-xxxx-xxxxx-xx-x',
            keyboard: TextInputType.number,
            help: 'ใช้เข้าระบบ และใช้ตอนลืมรหัสผ่าน'),
        const SizedBox(height: 12),
        const MobileSectionHeader(title: 'การเข้าระบบ'),
        _text('ชื่อผู้ใช้', _username, (v) => _f.username = v,
            error: 'username', plain: true),
        if (_f.isNew || _f.needsLogin)
          _text('รหัสผ่าน', _password, (v) => _f.password = v,
              error: 'password', plain: true, secret: true),
        _choice('สิทธิ์การเข้าถึง', _f.role, o.roles, (v) => _f.role = v),
        const SizedBox(height: 12),
        const MobileSectionHeader(title: 'ตำแหน่งงาน'),
        _choice('ตำแหน่ง', _f.position, o.positions, (v) => _f.position = v,
            error: 'position'),
        _choice('กลุ่มสาระ', _f.department, o.departments,
            (v) => _f.department = v,
            error: 'department'),
        _choice('วิทยฐานะ', _f.academic, o.academics, (v) => _f.academic = v),
        const SizedBox(height: 12),
        const MobileSectionHeader(title: 'ตำแหน่งบริหาร'),
        _choice('ตำแหน่งบริหาร', _f.adminRole, o.adminRoles,
            (v) => _f.adminRole = v,
            none: AdminPosition.none,
            help: 'ใช้แสดงชื่อผู้ลงนามท้ายใบลา'),
        if (_f.adminRoleChanged) _adminChange(),
        if (_history.isNotEmpty) _historyCard(),
      ];

  Widget _photo() => Center(
        child: Column(children: [
          _uploading
              ? const SizedBox(
                  width: 96,
                  height: 96,
                  child: Center(child: CircularProgressIndicator()))
              : ProfileAvatar(
                  imageUrl: _f.photo,
                  name: _f.name,
                  size: 96,
                  backgroundColor: MColors.accentSoft,
                  foregroundColor: MColors.accent,
                ),
          TextButton(
            onPressed: _busy ? null : _photoMenu,
            child: Text(_f.photo.isEmpty ? 'เพิ่มรูป' : 'เปลี่ยนรูป'),
          ),
        ]),
      );

  Widget _labelled(String label, Widget field, {String? help}) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: MText.label),
            const SizedBox(height: 4),
            field,
            if (help != null) ...[
              const SizedBox(height: 4),
              Text(help, style: MText.meta),
            ],
          ],
        ),
      );

  /// [plain] = ปิดตัวแก้คำของแป้นพิมพ์ (ชื่อผู้ใช้ / รหัสผ่าน)
  Widget _text(
    String label,
    TextEditingController c,
    ValueChanged<String> set, {
    String? error,
    String? hint,
    String? help,
    TextInputType? keyboard,
    bool plain = false,
    bool secret = false,
  }) =>
      _labelled(
        label,
        Semantics(
          label: label,
          child: TextField(
            controller: c,
            onChanged: (v) => _edit(() => set(v)),
            keyboardType: keyboard,
            textInputAction: TextInputAction.next,
            autocorrect: !plain,
            enableSuggestions: !plain,
            obscureText: secret && _hidden,
            // iPhone ซูมหน้าจอเองเมื่อช่องกรอกเล็กกว่า 16
            style: MText.style(16),
            decoration: InputDecoration(
              hintText: hint,
              errorText: _errors[error],
              errorStyle: MText.style(12, color: MColors.negative),
              suffixIcon: !secret
                  ? null
                  : IconButton(
                      tooltip: _hidden ? 'แสดงรหัสผ่าน' : 'ซ่อนรหัสผ่าน',
                      onPressed: () => setState(() => _hidden = !_hidden),
                      icon: Icon(
                          _hidden
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 20),
                    ),
            ),
          ),
        ),
        help: help,
      );

  /// [none] = ข้อความของตัวเลือก "ไม่มี" (ค่า '')
  Widget _choice(String label, String value, List<String> items,
      ValueChanged<String> set,
      {String? error, String? none, String? help}) {
    final problem = _errors[error];
    return _labelled(
      label,
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        MPickerButton(
          label: value.isNotEmpty ? value : none ?? 'เลือก$label',
          onTap: () async {
            final v = await showMPicker(context,
                title: 'เลือก$label',
                current: value,
                options: [
                  if (none != null) (value: '', label: none),
                  // ค่าเดิมที่ถูกลบออกจากตัวเลือกแล้ว ยังต้องเห็นและเก็บไว้ได้
                  if (value.isNotEmpty && !items.contains(value))
                    (value: value, label: value),
                  for (final i in items) (value: i, label: i),
                ]);
            if (v != null && v != value && mounted) _edit(() => set(v));
          },
        ),
        if (problem != null) ...[
          const SizedBox(height: 4),
          Text(problem, style: MText.style(12, color: MColors.negative)),
        ],
      ]),
      help: help,
    );
  }

  Widget _adminChange() {
    final ending = _f.adminRole.isEmpty;
    final when = FirebaseService.formatThaiDate(_f.adminFrom);
    final holder = _holder;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: mCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(ending ? 'พ้นตำแหน่งบริหารตั้งแต่วันที่' : 'ตำแหน่งใหม่มีผลตั้งแต่วันที่',
              style: MText.label),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () async {
              final d = await showMobileDatePicker(context,
                  title: 'วันที่มีผล', initial: _f.adminFrom, note: '');
              if (d != null && mounted) _edit(() => _f.adminFrom = d);
            },
            icon: const Icon(Icons.event_outlined, size: 18),
            label: Text(when),
          ),
          const SizedBox(height: 8),
          Text('ก่อนวันนี้ใบลายังขึ้นผู้ลงนามตามตำแหน่งเดิม ใบลาเก่าไม่เปลี่ยน',
              style: MText.secondary),
          if (holder.isNotEmpty) ...[
            const Divider(height: 24),
            Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('แทน $holder', style: MText.label),
                    Text(
                        _f.adminReplace
                            ? 'คนเดิมพ้นตำแหน่งนี้ตั้งแต่ $when'
                            : 'ทั้งสองคนดำรงตำแหน่งนี้พร้อมกัน',
                        style: MText.secondary),
                  ],
                ),
              ),
              Switch(
                value: _f.adminReplace,
                onChanged: (v) => _edit(() => _f.adminReplace = v),
              ),
            ]),
          ],
        ],
      ),
    );
  }

  Widget _historyCard() => Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        decoration: mCardDecoration(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('ประวัติตำแหน่งบริหาร', style: MText.label),
            for (final p in _history.reversed)
              Row(children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.role, style: MText.body),
                        Text(periodText(p), style: MText.secondary),
                      ],
                    ),
                  ),
                ),
                if (p.id != null)
                  IconButton(
                    tooltip: 'ลบรายการที่บันทึกผิด',
                    onPressed: _busy ? null : () => _deletePeriod(p),
                    icon: const Icon(Icons.delete_outline_rounded,
                        color: MColors.negative),
                  ),
              ]),
          ],
        ),
      );
}
