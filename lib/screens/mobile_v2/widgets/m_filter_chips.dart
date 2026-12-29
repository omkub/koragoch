/// แถวปุ่มกรองแบบเม็ดยา เลือกได้ครั้งละหนึ่ง พร้อมจำนวน
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/m_tokens.dart';

class MFilterChips<T> extends StatelessWidget {
  final List<({T value, String label, int count})> items;
  final T current;
  final ValueChanged<T> onChanged;

  const MFilterChips(
      {super.key,
      required this.items,
      required this.current,
      required this.onChanged});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          for (final (n, item) in items.indexed) ...[
            if (n > 0) const SizedBox(width: 8),
            _chip(item.value, '${item.label} ${item.count}'),
          ],
        ]),
      );

  Widget _chip(T value, String text) {
    final on = value == current;
    final shape = StadiumBorder(
        side: BorderSide(color: on ? MColors.accent : MColors.line));
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? MColors.accent : MColors.card,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: () {
            HapticFeedback.selectionClick();
            onChanged(value);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Text(text,
                style: MText.figure(13,
                    color: on ? Colors.white : MColors.textSecondary)),
          ),
        ),
      ),
    );
  }
}
