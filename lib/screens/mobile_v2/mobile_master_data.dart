/// ข้อมูลพื้นฐาน: ตัวเลือกที่ใช้ในฟอร์มต่างๆ (ดูอย่างเดียว)
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../services/firebase_service.dart';
import 'mobile_more_screen.dart';
import 'mobile_pages.dart';
import 'theme/m_tokens.dart';
import 'widgets/m_load_error.dart';

/// หมวดของข้อมูลพื้นฐาน · [shared] = ใช้ร่วมกันทุกโรงเรียน แก้ได้เฉพาะส่วนกลาง
enum MasterTopic {
  position('ตำแหน่ง', Icons.work_outline_rounded, shared: true),
  academic('วิทยฐานะ', Icons.stars_outlined, shared: true),
  department('กลุ่มสาระ', Icons.domain_rounded),
  role('สิทธิ์การเข้าถึง', Icons.shield_outlined),
  adminRole('ตำแหน่งบริหาร', Icons.account_balance_outlined),
  leaveType('ประเภทการลา', Icons.description_outlined, shared: true),
  leaveReason('เหตุผลการลา', Icons.notes_rounded);

  final String label;
  final IconData icon;
  final bool shared;
  const MasterTopic(this.label, this.icon, {this.shared = false});

  Future<List<String>> load() {
    final s = FirebaseService();
    return switch (this) {
      position => s.getPositions(),
      academic => s.getAcademics(),
      department => s.getDepartments(),
      role => s.getPermissions(),
      adminRole => s.getAdminRoles(),
      leaveType => s.getLeaveTypes(),
      leaveReason => s.getLeaveReasons(),
    };
  }
}

class MobileMasterData extends StatelessWidget {
  const MobileMasterData({super.key});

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
                            title: t.label, child: _MasterList(topic: t))))),
              ),
            ),
        ],
      );
}

class _MasterList extends StatefulWidget {
  final MasterTopic topic;
  const _MasterList({required this.topic});

  @override
  State<_MasterList> createState() => _MasterListState();
}

class _MasterListState extends State<_MasterList> {
  late Future<List<String>> _items = widget.topic.load();

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _items,
        builder: (_, snap) {
          if (snap.connectionState == ConnectionState.done && snap.hasError) {
            return MLoadError(
                onRetry: () =>
                    setState(() => _items = widget.topic.load()));
          }
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final items = [
            for (final i in snap.data!)
              if (i.trim().isNotEmpty && !i.contains('เลือก')) i.trim()
          ];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                  widget.topic.shared
                      ? 'ใช้ร่วมกันทุกโรงเรียน แก้ไขได้เฉพาะผู้ดูแลส่วนกลาง'
                      : 'เพิ่มหรือแก้ไขได้ที่ app PC เมนูจัดการระบบ',
                  style: MText.secondary),
              const SizedBox(height: 12),
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Text('ยังไม่มีรายการ',
                      textAlign: TextAlign.center, style: MText.title),
                )
              else
                Container(
                  decoration: mCardDecoration(),
                  child: Column(children: [
                    for (final (n, item) in items.indexed) ...[
                      if (n > 0) const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                        child: Row(children: [
                          Expanded(child: Text(item, style: MText.body)),
                          if (widget.topic.shared)
                            const Icon(Icons.lock_outline_rounded,
                                size: 18, color: MColors.textSecondary),
                        ]),
                      ),
                    ],
                  ]),
                ),
            ],
          );
        },
      );
}
