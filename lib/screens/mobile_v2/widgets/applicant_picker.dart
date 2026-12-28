/// ช่องเลือกผู้ลา (แอดมินยื่นแทน): แตะแล้วเห็นทุกคน พิมพ์ทับเพื่อค้นได้ทันที
library;

import 'package:flutter/material.dart';

import '../theme/m_tokens.dart';

class ApplicantPicker extends StatefulWidget {
  final List<String> names;

  /// คนที่เลือกอยู่ ('' = ยังไม่เลือก)
  final String selected;
  final bool enabled;
  final ValueChanged<String> onSelected;

  const ApplicantPicker({
    super.key,
    required this.names,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
  });

  @override
  State<ApplicantPicker> createState() => _ApplicantPickerState();
}

class _ApplicantPickerState extends State<ApplicantPicker> {
  late final _text = TextEditingController(text: widget.selected);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(ApplicantPicker old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected && !_focus.hasFocus) {
      _text.text = widget.selected;
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (_focus.hasFocus) {
      _selectAll();
    } else if (_text.text != widget.selected) {
      // พิมพ์ค้างแล้วไม่ได้เลือก ต้องไม่ให้ชื่อบนจอต่างจากคนที่จะยื่นจริง
      _text.text = widget.selected;
    }
  }

  void _selectAll() => _text.selection =
      TextSelection(baseOffset: 0, extentOffset: _text.text.length);

  @override
  Widget build(BuildContext context) => RawAutocomplete<String>(
        textEditingController: _text,
        focusNode: _focus,
        optionsBuilder: (v) {
          if (!widget.enabled) return const [];
          final q = v.text.trim();
          return q == widget.selected
              ? widget.names
              : widget.names.where((n) => n.contains(q));
        },
        onSelected: (name) {
          widget.onSelected(name);
          _focus.unfocus();
        },
        fieldViewBuilder: (_, ctrl, focus, __) => TextField(
          controller: ctrl,
          focusNode: focus,
          enabled: widget.enabled,
          style: MText.body,
          onTap: _selectAll,
          decoration: InputDecoration(
            hintText: 'ค้นหาชื่อบุคลากร',
            prefixIcon: const Icon(Icons.person_search_outlined, size: 20),
            suffixIcon: Icon(
                widget.enabled
                    ? Icons.arrow_drop_down_rounded
                    : Icons.lock_outline_rounded,
                size: 20),
          ),
        ),
        optionsViewBuilder: (context, onSelected, options) => Align(
          alignment: Alignment.topLeft,
          child: Material(
            color: MColors.card,
            elevation: 4,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MRadius.control),
              side: const BorderSide(color: MColors.line),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: options.length,
                itemBuilder: (_, i) {
                  final name = options.elementAt(i);
                  return ListTile(
                    title: Text(name, style: MText.body),
                    trailing: name == widget.selected
                        ? const Icon(Icons.check_rounded,
                            size: 20, color: MColors.accent)
                        : null,
                    onTap: () => onSelected(name),
                  );
                },
              ),
            ),
          ),
        ),
      );
}
