import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/banner.dart';
import 'package:myshop/features/admin/banners/admin_ads_banners_screen.dart';
import 'package:myshop/features/admin/banners/admin_banners_screen.dart';
import 'package:myshop/features/marketplace/home/home_screen.dart';

import '../helpers/storefront_unlock.dart';
import '../helpers/test_harness.dart';

void main() {
  late MockAppRepository repo;

  setUp(() {
    TestHarness.setupPlatformChannels();
    repo = TestHarness.useMockRepository();
    TestHarness.signIn(TestHarness.admin);
  });

  tearDown(() {
    TestHarness.signOut();
  });

  group('Banner ordering helpers', () {
    test('sorts by explicit displayOrder ascending when present', () {
      final sorted = AdBanner.sortList([
        const AdBanner(id: 'b', image: '', displayOrder: 2, priority: 10),
        const AdBanner(id: 'a', image: '', displayOrder: 0, priority: 1),
        const AdBanner(id: 'c', image: '', displayOrder: 1, priority: 5),
      ]);
      expect(sorted.map((b) => b.id).toList(), ['a', 'c', 'b']);
    });

    test('falls back to descending priority when displayOrder is null', () {
      final sorted = OfferBanner.sortList([
        const OfferBanner(id: 'low', companyId: 'c1', image: '', priority: 1),
        const OfferBanner(id: 'high', companyId: 'c1', image: '', priority: 9),
      ]);
      expect(sorted.map((b) => b.id).toList(), ['high', 'low']);
    });
  });

  group('AdminAdsBannersScreen', () {
    testWidgets(
      'removes Priority UI, allows rearranging list, and updates Home carousel order',
      (tester) async {
        configureStorefrontLock(repo);
        await repo.saveAdBanner(
          const AdBanner(
            id: 'ad_first',
            image: '',
            actionType: BannerActionType.product,
            actionTarget: 'p_apple',
            displayOrder: 0,
            priority: 99,
            shopId: 'c_organic',
          ),
        );
        await repo.saveAdBanner(
          const AdBanner(
            id: 'ad_second',
            image: '',
            actionType: BannerActionType.category,
            actionTarget: 'cat_veg',
            displayOrder: 1,
            priority: 1,
            shopId: 'c_organic',
          ),
        );

        await pumpTestApp(
          tester,
          const AdminAdsBannersScreen(),
          user: TestHarness.admin,
          size: const Size(1200, 900),
        );
        await unlockStorefront(tester);

        expect(find.textContaining('Priority'), findsNothing);
        expect(find.text('#1'), findsOneWidget);
        expect(find.text('#2'), findsOneWidget);

        // Open create sheet and verify no Priority field exists.
        await tester.tap(find.byKey(const Key('ads-banner-add')));
        await tester.pumpAndSettle();
        expect(find.text('Priority'), findsNothing);
        expect(
          find.byKey(const Key('ads-banner-priority-field')),
          findsNothing,
        );

        // Add a third banner and verify it appends at displayOrder 2.
        await tester.enterText(
          find.byKey(const Key('ads-banner-image-field')),
          'https://example.com/ad_third.jpg',
        );
        await tester.tap(find.byKey(const Key('ads-banner-save')));
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();

        final afterCreate = await repo.adBanners(shopId: 'c_organic').first;
        expect(afterCreate.length, 3);
        expect(afterCreate.last.image, 'https://example.com/ad_third.jpg');
        expect(afterCreate.last.displayOrder, 2);

        // Move ad_first down -> order becomes [ad_second, ad_first, new].
        await tester.tap(
          find.byKey(const Key('ads-banner-move-down-ad_first')),
        );
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();

        final afterMove = await repo.adBanners(shopId: 'c_organic').first;
        expect(afterMove[0].id, 'ad_second');
        expect(afterMove[0].displayOrder, 0);
        expect(afterMove[1].id, 'ad_first');
        expect(afterMove[1].displayOrder, 1);
        expect(afterMove[2].displayOrder, 2);

        // Verify shopper HomeScreen shows the rearranged first banner first.
        await pumpTestApp(
          tester,
          const HomeScreen(shopId: 'c_organic'),
          user: TestHarness.shopper,
          size: const Size(390, 900),
        );
        for (var i = 0; i < 4; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byKey(const Key('ad-banner-ad_second')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('AdminBannersScreen', () {
    testWidgets(
      'removes Priority UI and allows rearranging offer banners cleanly on mobile width',
      (tester) async {
        // Clear pre-seeded c_organic banner to control exact test items.
        await repo.deleteBanner('ob_1', companyId: 'c_organic');
        await repo.saveBanner(
          const OfferBanner(
            id: 'ob_a',
            companyId: 'c_organic',
            image: '',
            actionType: BannerActionType.product,
            targetProdId: 'p_apple',
            displayOrder: 0,
            priority: 10,
          ),
        );
        await repo.saveBanner(
          const OfferBanner(
            id: 'ob_b',
            companyId: 'c_organic',
            image: '',
            actionType: BannerActionType.category,
            targetCatId: 'cat_fruit',
            displayOrder: 1,
            priority: 2,
          ),
        );

        await pumpTestApp(
          tester,
          const AdminBannersScreen(),
          user: TestHarness.admin,
          size: const Size(375, 812),
        );

        expect(find.byKey(const Key('offer-banner-list')), findsOneWidget);
        expect(find.byKey(const Key('offer-banner-card-ob_a')), findsOneWidget);
        expect(find.byKey(const Key('offer-banner-card-ob_b')), findsOneWidget);
        expect(find.textContaining('Priority'), findsNothing);
        expect(find.text('#1'), findsOneWidget);
        expect(find.text('#2'), findsOneWidget);

        // Verify Edit/Create sheet has no Priority input field.
        await tester.tap(find.byKey(const Key('edit-banner-ob_a')));
        await tester.pumpAndSettle();
        expect(find.text('Priority'), findsNothing);
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();

        // Move ob_b up -> order becomes [ob_b, ob_a].
        await tester.tap(find.byKey(const Key('offer-banner-move-up-ob_b')));
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();

        final reordered = await repo.offerBanners('c_organic').first;
        expect(reordered.map((b) => b.id).toList(), ['ob_b', 'ob_a']);
        expect(reordered[0].displayOrder, 0);
        expect(reordered[1].displayOrder, 1);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
