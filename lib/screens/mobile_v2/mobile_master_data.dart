/// ข้อมูลพื้นฐาน: ตัวเลือกที่ใช้ในฟอร์มต่างๆ
/// แอดมินเพิ่ม / แก้ชื่อ / ลบได้ คนอื่นที่มีเมนูนี้ดูได้อย่างเดียว
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../utils/school_info.dart';
import 'master_data_edit.dart';
import 'mobile_more_screen.dart';
import 'mobile_pages.dart';
import 'theme/m_tokens.dart';
import 'user_error.dart';
import 'widgets/m_action_sheet.dart';
import 'widgets/m_confirm.dart';
import 'widgets/m_load_error.dart';
import 'widgets/m_login_sheets.dart';

class MobileMasterData extends StatelessWidget {
  final bool isAdmin;
  const MobileMasterData({super.key, required this.isAdmin});

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('ตัวเลือกที่ใช้ในใบลาและข้อมูลบุคลากร แตะเพื่อดูรายการ',
              style: MText.secondary),
          const SizedBox(height: 12),
          for (final t in MasterTopic.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: MobileMenuRow(
                label: t.label,
                icon: t.icon,
                onTap: () => Navigator.of(context).push(CupertinoPageRoute(
                    builder: (_) => Theme(
                        data: buildMobileTheme(),
                        child: MobileSubPage(
                            title: t.label,
                            child: _MasterList(
                                topic: t,
                                canEdit: t.editable(
                                    isAdmin: isAdmin,
                                    isSuperAdmin:
                                        SchoolInfo.isSuperAdmin)))))),
              ),
            ),
        ],
      );
}

class _MasterList extends StatefulWidget {
  final MasterTopic topic;
  final bool canEdit;
  const _MasterList({required this.topic, required this.canEdit});

  @override
  State<_MasterList> createState() => _MasterListState();
}

class _MasterListState extends State<_MasterList> {
  List<MasterItem>? _items;
  bool _failed = false;
  bool _busy = false;

  MasterTopic get _topic => widget.topic;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await _topic.load();
      if (mounted) setState(() => _items = items);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  Future<void> _edit([String? current]) async {
    final saved = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: MColors.card,
      builder: (_) => Theme(
          data: buildMobileTheme(),
          child: _NameSheet(topic: _topic, items: _items!, current: current)),
    );
    if (saved == null || !mounted) return;
    _say('บันทึก "$saved" แล้ว');
    await _load();
  }

  Future<void> _delete(String name) async {
    setState(() => _busy = true);
    try {
      final used = await masterUsage(_topic, name);
      if (!mounted) return;
      final ok = await mConfirm(context,
          title: 'ลบ "$name"?',
          message: [
            if (used != null && used > 0)
              'มีบุคลากร $used คนใช้รายการนี้อยู่ ควรเปลี่ยนข้อมูลของคนเหล่านั้นก่อน',
            if (_topic.shared) 'รายการนี้ใช้ร่วมกันทุกโรงเรียน',
            'ลบแล้วจะไม่มีให้เลือกอีก',
          ].join('\n'),
          action: 'ลบรายการ',
          color: MColors.negative);
      if (!ok) return;
      await deleteMasterItem(_topic, name);
      if (!mounted) return;
      _say('ลบ "$name" แล้ว');
      await _load();
    } catch (e) {
      if (mounted) _say('ลบไม่สำเร็จ: ${userErrorText(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _menu(String name) async {
    final delete = await showMActions<bool>(context, title: name, actions: const [
      MAction(false, 'แก้ชื่อ', Icons.edit_outlined),
      MAction(true, 'ลบรายการ', Icons.delete_outline_rounded, danger: true),
    ]);
    if (delete == null || !mounted) return;
    await (delete ? _delete(name) : _edit(name));
  }

  String get _note {
    if (_topic.shared) {
      return widget.canEdit
          ? 'ใช้ร่วมกันทุกโรงเรียน แก้แล้วมีผลกับทุกโรงเรียน'
          : 'ใช้ร่วมกันทุกโรงเรียน แก้ไขได้เฉพาะผู้ดูแลส่วนกลาง';
    }
    if (!widget.canEdit) return 'แก้ไขได้เฉพาะผู้ดูแลระบบ';
    return _topic == MasterTopic.role
        ? 'รูปกุญแจ = สิทธิ์หลัก แก้ไม่ได้ · สิทธิ์ใหม่เริ่มต้นเหมือน "ครู"'
        : 'ใช้เฉพาะโรงเรียนนี้ แตะรายการเพื่อแก้ชื่อหรือลบ';
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items == null) {
      return _failed
          ? MLoadError(onRetry: () {
              setState(() => _failed = false);
              _load();
            })
          : const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(_note, style: MText.secondary),
        const SizedBox(height: 12),
        if (widget.canEdit) ...[
          FilledButton.icon(
            onPressed: _busy ? null : _edit,
            icon: const Icon(Icons.add_rounded, size: 20),
            label: Text('เพิ่ม${_topic.label}'),
          ),
          const SizedBox(height: 12),
        ],
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Text('ยังไม่มีรายการ',
                textAlign: TextAlign.center, style: MText.title),
          )
        else
          Material(
            color: MColors.card,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MRadius.control),
              side: const BorderSide(color: MColors.line),
            ),
            child: Column(children: [
              for (final (n, item) in items.indexed) ...[
                if (n > 0) const Divider(height: 1),
                _row(item),
              ],
            ]),
          ),
      ],
    );
  }

  Widget _row(MasterItem item) {
    final open = widget.canEdit && !item.locked;
    return InkWell(
      onTap: open && !_busy ? () => _menu(item.name) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(children: [
          Expanded(child: Text(item.name, style: MText.body)),
          if (open)
            const Icon(Icons.chevron_right_rounded,
                size: 20, color: MColors.textSecondary)
          else if (_topic.shared || item.locked)
            const Icon(Icons.lock_outline_rounded,
                size: 18, color: MColors.textSecondary),
        ]),
      ),
    );
  }
}

/// แผ่นกรอกชื่อ — บันทึกในแผ่นเลย ไม่สำเร็จข้อความที่พิมพ์ไว้ยังอยู่
class _NameSheet extends StatefulWidget {
  final MasterTopic topic;
  final List<MasterItem> items;
  final String? current;
  const _NameSheet({required this.topic, required this.items, this.current});

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  late final _name = TextEditingController(text: widget.current ?? '');
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final name = _name.text.trim();
    final current = widget.current;
    if (name == current) return Navigator.pop(context);
    final problem = masterNameProblem(name, widget.items, current);
    setState(() {
      _error = problem;
      _busy = problem == null;
    });
    if (problem != null) return;
    try {
      await (current == null
          ? addMasterItem(widget.topic, name)
          : renameMasterItem(widget.topic, current, name));
      if (mounted) Navigator.pop(context, name);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'บันทึกไม่สำเร็จ: ${userErrorText(e)}';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(
            16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                    widget.current == null
                        ? 'เพิ่ม${widget.topic.label}'
                        : 'แก้ชื่อ${widget.topic.label}',
                    style: MText.style(20, weight: FontWeight.w600)),
                const SizedBox(height: 16),
                LoginField(
                  label: 'ชื่อรายการ',
                  controller: _name,
                  enabled: !_busy,
                  autofocus: true,
                  onSubmitted: _save,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!,
                      style: MText.body.copyWith(color: MColors.negative)),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy ? null : _save,
                  child: Text(_busy ? 'กำลังบันทึก...' : 'บันทึก'),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  child: const Text('ยกเลิก'),
                ),
              ],
            ),
          ),
        ),
      );
}
