import "package:flutter_test/flutter_test.dart";
import "package:island/app/island_mark.dart";
import "package:island/app/theme.dart";
import "package:material_ui/material_ui.dart";

void main() {
  testWidgets("the island mark is drawn at whole pixels per cell", (
    tester,
  ) async {
    await tester.pumpWidget(
      Theme(
        data: lightTheme,
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: IslandMark(scale: 6)),
        ),
      ),
    );
    expect(tester.getSize(find.byType(IslandMark)), const Size(84, 78));
  });
}
