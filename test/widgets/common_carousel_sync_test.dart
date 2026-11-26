import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/features/marketplace/widgets/common_carousel.dart';

void main() {
  testWidgets('carousel keeps its page after scrolling away and back', (
    tester,
  ) async {
    final ctrl = PageController();
    final scroll = ScrollController();
    int page = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: ListView(
              controller: scroll,
              children: [
                CommonCarousel.banner(
                  controller: ctrl,
                  itemCount: 5,
                  autoScroll: false,
                  initialPage: page,
                  onPageChanged: (i) => setState(() => page = i),
                  itemBuilder: (_, i) =>
                      Center(child: Text('slide-$i', key: Key('s$i'))),
                ),
                const SizedBox(height: 3000),
              ],
            ),
          ),
        ),
      ),
    );

    for (var n = 0; n < 3; n++) {
      await tester.fling(find.byType(PageView), const Offset(-600, 0), 3000);
      await tester.pumpAndSettle();
    }
    final before = page;
    expect(before, greaterThan(0));
    expect(find.byKey(Key('s$before')), findsOneWidget);

    scroll.jumpTo(2500);
    await tester.pumpAndSettle();
    scroll.jumpTo(0);
    await tester.pumpAndSettle();

    expect(ctrl.page!.round(), before);
    expect(find.byKey(Key('s$before')), findsOneWidget);
  });
}
