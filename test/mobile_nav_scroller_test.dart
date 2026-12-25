import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_leave_app/screens/mobile/mobile_main_layout.dart';

void main() {
  Future<void> pump(WidgetTester tester, int count, int selected) =>
      tester.pumpWidget(MaterialApp(
        home: Center(
          child: SizedBox(
            width: 374,
            height: 60,
            child: MobileNavScroller(
              itemCount: count,
              selectedIndex: selected,
              child: Row(children: [
                for (var i = 0; i < count; i++)
                  Expanded(child: Text('m$i', key: ValueKey(i))),
              ]),
            ),
          ),
        ),
      ));

  test('เมนูครู 5-6 ปุ่มพอดีจอ ไม่เลื่อน / แอดมิน 10 ปุ่มเลื่อน', () {
    expect(MobileNavScroller.scrollItemWidth(374, 5), isNull);
    expect(MobileNavScroller.scrollItemWidth(374, 6), isNull);
    for (final width in [304.0, 359.0, 374.0, 414.0]) {
      expect(MobileNavScroller.scrollItemWidth(width, 10),
          greaterThanOrEqualTo(MobileNavScroller.minItemWidth));
    }
  });

  testWidgets('เลือกเมนูสุดท้ายแล้วเลื่อนมาให้เห็น', (tester) async {
    await pump(tester, 10, 0);
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.byType(MobileNavScroller));
    expect(tester.getRect(find.byKey(const ValueKey(9))).left,
        greaterThan(bar.right));
    await pump(tester, 10, 9);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(const ValueKey(9))).right,
        lessThanOrEqualTo(bar.right + 0.1));
  });

  testWidgets('เมนูน้อยไม่มีตัวเลื่อน', (tester) async {
    await pump(tester, 5, 0);
    expect(find.byType(SingleChildScrollView), findsNothing);
  });
}
