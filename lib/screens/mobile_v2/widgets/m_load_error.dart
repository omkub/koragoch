/// โหลดข้อมูลไม่สำเร็จ + ปุ่มลองใหม่
library;

import 'package:flutter/material.dart';

import '../theme/m_tokens.dart';

class MLoadError extends StatelessWidget {
  final VoidCallback onRetry;
  const MLoadError({super.key, required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('โหลดข้อมูลไม่สำเร็จ', style: MText.title),
            const SizedBox(height: 4),
            Text('ตรวจอินเทอร์เน็ตแล้วลองใหม่', style: MText.secondary),
            const SizedBox(height: 12),
            FilledButton(onPressed: onRetry, child: const Text('ลองใหม่')),
          ],
        ),
      );
}
