/// ช่องค้นหามาตรฐานของแบบใหม่ — มีปุ่มล้างเมื่อพิมพ์แล้ว
library;

import 'package:flutter/material.dart';

import '../theme/m_tokens.dart';

class MSearchField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;

  /// เรียกทั้งตอนพิมพ์และตอนกดล้าง
  final VoidCallback onChanged;

  const MSearchField(
      {super.key,
      required this.controller,
      required this.hint,
      required this.onChanged});

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        style: MText.body,
        textInputAction: TextInputAction.search,
        onChanged: (_) => onChanged(),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'ล้างคำค้นหา',
                  onPressed: () {
                    controller.clear();
                    onChanged();
                  },
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
        ),
      );
}
