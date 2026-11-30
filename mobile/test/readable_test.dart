import "package:flutter_test/flutter_test.dart";
import "package:island/app/app.dart";
import "package:material_ui/material_ui.dart";

void main() {
  testWidgets("folding and unfolding a phone keeps the screen as it was", (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 3;
    Future<void> window(Size size) async {
      tester.view.physicalSize = size * 3;
      await tester.pumpAndSettle();
    }

    await window(const Size(390, 844));
    await tester.pumpWidget(
      const MaterialApp(
        builder: readable,
        home: Scaffold(body: TextField()),
      ),
    );
    await tester.enterText(find.byType(TextField), "laptop");
    expect(tester.getSize(find.byType(Scaffold)).width, 390);

    // An iPhone turned on its side, an iPhone Duo's inner display, an iPad.
    for (final wide in const [
      Size(844, 390),
      Size(669, 951),
      Size(1032, 1376),
    ]) {
      await window(wide);
      final column = tester.getRect(find.byType(Scaffold));
      expect(column.width, readableWidth);
      expect(column.center.dx, wide.width / 2);
      expect(find.text("laptop"), findsOneWidget);
    }

    await window(const Size(390, 844));
    expect(tester.getSize(find.byType(Scaffold)).width, 390);
    expect(find.text("laptop"), findsOneWidget);
  });
}
