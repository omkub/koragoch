/// รอบปีงบประมาณ (ดูอย่างเดียว)
///
/// ตารางรอบใช้ร่วมกันทุกโรงเรียน และใบลาผูกกับรอบ การเพิ่ม / ลบจึงทำที่ app PC
library;

import 'package:flutter/material.dart';

import '../../services/firebase_service.dart';
import 'theme/m_tokens.dart';

class MobileRounds extends StatefulWidget {
  const MobileRounds({super.key});

  @override
  State<MobileRounds> createState() => _MobileRoundsState();
}

class _MobileRoundsState extends State<MobileRounds> {
  late final _rounds = FirebaseService().getFiscalRounds();

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = '${now.day}/${now.month}/${now.year + 543}';
    return FutureBuilder(
      future: _rounds,
      builder: (_, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final rounds = snap.data!;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('รอบปีงบใช้ร่วมกันทุกโรงเรียน เพิ่มหรือลบได้ที่ app PC เมนูจัดการระบบ',
                style: MText.secondary),
            const SizedBox(height: 12),
            if (rounds.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Text('ไม่พบรอบปีงบประมาณ',
                    textAlign: TextAlign.center, style: MText.title),
              ),
            for (final r in rounds)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _card(
                    r,
                    FirebaseService.isDateInRange(
                        today, '${r['startDate']}', '${r['endDate']}')),
              ),
          ],
        );
      },
    );
  }

  Widget _card(Map<String, dynamic> r, bool current) => Container(
        padding: const EdgeInsets.all(16),
        decoration: mCardDecoration(),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ปีงบ ${r['year']} · รอบที่ ${r['round']}',
                    style: MText.title),
                const SizedBox(height: 2),
                Text(
                    '${FirebaseService.formatThaiDate(r['startDate'])} – '
                    '${FirebaseService.formatThaiDate(r['endDate'])}',
                    style: MText.secondary),
              ],
            ),
          ),
          if (current) ...[
            const SizedBox(width: 8),
            const MStatusPill('รอบปัจจุบัน', tone: MTone.approved),
          ],
        ]),
      );
}
