import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_leave_app/screens/mobile_v2/widgets/applicant_picker.dart';

void main() {
  const names = ['นายวิชัย', 'นางมาลี', 'นายสมชาย'];
  late String selected;

  Future<void> pump(WidgetTester t) async {
    selected = names.first;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (_, set) => Column(children: [
            ApplicantPicker(
                names: names,
                selected: selected,
                onSelected: (n) => set(() => selected = n)),
            const SizedBox(height: 320), // ให้พ้นรายชื่อที่กางลงมา
            const TextField(key: Key('other')),
          ]),
        ),
      ),
    ));
  }

  String shown(WidgetTester t) =>
      t.widget<TextField>(find.byType(TextField).first).controller!.text;

  testWidgets('แตะแล้วเห็นทุกคน เลือกคนอื่นได้', (t) async {
    await pump(t);
    await t.tap(find.byType(TextField).first);
    await t.pumpAndSettle();
    expect(find.byType(ListTile), findsNWidgets(3));
    await t.tap(find.text('นางมาลี'));
    await t.pumpAndSettle();
    expect(selected, 'นางมาลี');
    expect(shown(t), 'นางมาลี');
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('พิมพ์ค้างแล้วไม่เลือก ชื่อกลับเป็นคนเดิม', (t) async {
    await pump(t);
    await t.tap(find.byType(TextField).first);
    await t.enterText(find.byType(TextField).first, 'สมชาย');
    await t.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    await t.tap(find.byKey(const Key('other')));
    await t.pumpAndSettle();
    expect(selected, 'นายวิชัย');
    expect(shown(t), 'นายวิชัย');
  });
}
