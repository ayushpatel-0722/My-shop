import 'package:flutter_test/flutter_test.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/database/shop_visibility.dart';
import 'package:myshop/core/domain/plan_expiry.dart';
import 'package:myshop/core/models/category.dart';
import 'package:myshop/core/models/company.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/core/models/voucher.dart';

void main() {
  test('a filtered list can be listened to more than once', () async {
    final shops = Stream.value([
      Company.fromMap('a', {'name': 'A', 'status': true}),
      Company.fromMap('b', {'name': 'B', 'status': false}),
    ]).asBroadcastStream();
    final items = Stream.value(['a1', 'b1']).asBroadcastStream();
    final filtered = ShopVisibility.withoutHiddenShops<String>(
      items,
      shops,
      (s) => s.substring(0, 1),
    );
    expect(filtered.isBroadcast, isTrue);
    final first = filtered.first;
    final second = filtered.first;
    expect(await first, ['a1']);
    expect(await second, ['a1']);
  });

  group('PlanExpiry', () {
    // 12:00 in India on 10 March 2026.
    final now = DateTime.utc(2026, 3, 10, 6, 30);

    test('reads a bare date, and the other usual spellings', () {
      final d = DateTime.utc(2026, 3, 9);
      expect(PlanExpiry.parse('2026-03-09'), d);
      expect(PlanExpiry.parse('09-03-2026'), d);
      expect(PlanExpiry.parse('09/03/2026'), d);
      expect(PlanExpiry.parse('2026-03-09T00:00:00'), d);
      expect(PlanExpiry.parse(DateTime.utc(2026, 3, 9, 5)), d);
      expect(PlanExpiry.parse(null), isNull);
      expect(PlanExpiry.parse(''), isNull);
      expect(PlanExpiry.parse('soon'), isNull);
      expect(PlanExpiry.parse('2026-13-40'), isNull);
    });

    test('a moment is read as its date in India, not in UTC', () {
      // 9 March 20:00 UTC is already 10 March 01:30 in India.
      expect(
        PlanExpiry.parse('2026-03-09T20:00:00Z'),
        DateTime.utc(2026, 3, 10),
      );
      expect(
        PlanExpiry.parse(DateTime.utc(2026, 3, 9, 20)),
        DateTime.utc(2026, 3, 10),
      );
    });

    test('expired only when today is later than the stored date', () {
      expect(PlanExpiry.isExpired(PlanExpiry.parse('2026-03-09'), now), isTrue);
      // On the expiry date itself the plan is still valid.
      expect(
        PlanExpiry.isExpired(PlanExpiry.parse('2026-03-10'), now),
        isFalse,
      );
      expect(
        PlanExpiry.isExpired(PlanExpiry.parse('2026-03-11'), now),
        isFalse,
      );
      expect(PlanExpiry.isExpired(null, now), isFalse);
    });

    test('"today" follows India time near midnight', () {
      // 18:29 UTC = 23:59 IST on the 10th; 18:31 UTC = 00:01 IST on the 11th.
      final lastMinute = DateTime.utc(2026, 3, 10, 18, 29);
      final firstMinute = DateTime.utc(2026, 3, 10, 18, 31);
      final stored = PlanExpiry.parse('2026-03-10');
      expect(PlanExpiry.isExpired(stored, lastMinute), isFalse);
      expect(PlanExpiry.isExpired(stored, firstMinute), isTrue);
    });
  });

  group('Company status and plan_expired', () {
    test('status is read as a boolean, and from older text values', () {
      Company c(Object? status) =>
          Company.fromMap('c', {'name': 'x', 'status': status});
      expect(c(true).isActive, isTrue);
      expect(c(false).isActive, isFalse);
      expect(c('active').isActive, isTrue);
      expect(c('suspended').isActive, isFalse);
      expect(c(null).isActive, isTrue, reason: 'older shops stay visible');
    });

    test('status is saved as a boolean; plan_expired is never written', () {
      final c = Company.fromMap('c', {
        'name': 'x',
        'status': false,
        'plan_expired': '2020-01-01',
      });
      expect(c.toMap()['status'], false);
      expect(c.toEditableMap()['status'], false);
      expect(c.toMap().containsKey('plan_expired'), isFalse);
      expect(c.toEditableMap().containsKey('plan_expired'), isFalse);
      expect(c.planExpiresOn, DateTime.utc(2020));
    });

    test('visible to shoppers only when published and not expired', () {
      final now = DateTime.utc(2026, 3, 10, 6);
      Company c(bool status, String? expiry) => Company.fromMap('c', {
        'name': 'x',
        'status': status,
        'plan_expired': ?expiry,
      });
      expect(c(true, null).isVisibleToShoppers(now), isTrue);
      expect(c(true, '2026-03-10').isVisibleToShoppers(now), isTrue);
      expect(c(true, '2026-03-09').isVisibleToShoppers(now), isFalse);
      expect(c(false, '2030-01-01').isVisibleToShoppers(now), isFalse);
    });
  });

  group('the repository hides closed and expired shops from shoppers', () {
    late MockAppRepository repo;

    Product product(String id, String shop) => Product(
      id: id,
      companyId: shop,
      categoryId: 'cat_$shop',
      name: 'Item $id',
      isRecommended: true,
    );

    setUp(() async {
      repo = MockAppRepository();
      // `plan_expired` is not editable from the app, so the expired shop is
      // created the way the database holds it.
      for (final c in [
        Company.fromMap('c_open', {'name': 'Open', 'status': true}),
        Company.fromMap('c_closed', {'name': 'Closed', 'status': false}),
        Company.fromMap('c_expired', {
          'name': 'Expired',
          'status': true,
          'plan_expired': '2000-01-01',
        }),
      ]) {
        await repo.createCompany(c);
        await repo.saveProduct(product('p_${c.id}', c.id));
      }
    });

    Future<List<String>> shopIds({bool all = false}) async =>
        (await repo.companies(includeHidden: all).first)
            .map((c) => c.id)
            .toList();

    test('companies(): closed and expired shops are hidden', () async {
      final shown = await shopIds();
      expect(shown, contains('c_open'));
      expect(shown, isNot(contains('c_closed')));
      expect(shown, isNot(contains('c_expired')));
      // The admin side can still list them all.
      expect(await shopIds(all: true), containsAll(['c_closed', 'c_expired']));
    });

    test('their products are not listed to shoppers', () async {
      for (final shop in ['c_closed', 'c_expired']) {
        expect(await repo.products(companyId: shop).first, isEmpty);
      }
      final everything = await repo.products().first;
      expect(everything.map((p) => p.id), contains('p_c_open'));
      expect(everything.map((p) => p.id), isNot(contains('p_c_closed')));
      expect(everything.map((p) => p.id), isNot(contains('p_c_expired')));
      // Searching does not bring them back.
      expect(await repo.products(search: 'Item').first, hasLength(1));
      // The admin side still works with the whole catalogue.
      final admin = await repo
          .products(companyId: 'c_closed', includeUnpublished: true)
          .first;
      expect(admin, hasLength(1));
    });

    test('categories and vouchers of hidden shops are not listed', () async {
      for (final id in ['c_open', 'c_closed', 'c_expired']) {
        await repo.saveCategory(
          Category(id: 'cat_$id', name: id, companyId: id),
        );
        await repo.saveVoucher(
          Voucher(id: 'v_$id', companyId: id, code: 'CODE_${id.toUpperCase()}'),
        );
      }
      final cats = (await repo.categories().first).map((c) => c.companyId);
      expect(cats, contains('c_open'));
      expect(cats, isNot(contains('c_closed')));
      expect(cats, isNot(contains('c_expired')));
      final vouchers = (await repo.vouchers('').first).map((v) => v.companyId);
      expect(vouchers, contains('c_open'));
      expect(vouchers, isNot(contains('c_closed')));
      expect(vouchers, isNot(contains('c_expired')));
      expect(await repo.vouchers('c_closed').first, isEmpty);
      // The admin side keeps seeing them.
      expect(
        await repo
            .categories(companyId: 'c_expired', includeHidden: true)
            .first,
        isNotEmpty,
      );
      expect(
        await repo.vouchers('c_closed', includeHidden: true).first,
        isNotEmpty,
      );
    });

    test('orders of a shop stay visible to its admin when it closes', () async {
      await repo.placeOrder(
        Order(
          id: '',
          userId: 'u1',
          companyId: 'c_organic',
          items: [
            const OrderItem(
              productId: 'p',
              qty: 1,
              unitPrice: 10,
              name: 'Tomatoes',
            ),
          ],
        ),
      );
      final before = await repo.orders(companyId: 'c_organic').first;
      expect(before, isNotEmpty);
      final shop = (await repo.company('c_organic'))!;
      await repo.updateCompanyDetails(shop.copyWith(status: 'inactive'));
      expect(await shopIds(), isNot(contains('c_organic')));
      final after = await repo.orders(companyId: 'c_organic').first;
      expect(after.length, before.length);
    });

    test('recommendations skip them', () async {
      final ids = (await repo.recommendations()).map((p) => p.id);
      expect(ids, contains('p_c_open'));
      expect(ids, isNot(contains('p_c_closed')));
      expect(ids, isNot(contains('p_c_expired')));
    });

    test('closing and reopening a shop takes effect at once', () async {
      final open = (await repo.company('c_open'))!;
      await repo.updateCompanyDetails(open.copyWith(status: 'inactive'));
      expect(await shopIds(), isNot(contains('c_open')));
      expect(await repo.products(companyId: 'c_open').first, isEmpty);

      await repo.updateCompanyDetails(open.copyWith(status: 'active'));
      expect(await shopIds(), contains('c_open'));
      expect(await repo.products(companyId: 'c_open').first, hasLength(1));
    });

    test('an expired shop stays fully available to its admin', () async {
      // Plan expiry only limits what shoppers see.
      final shop = await repo.company('c_expired');
      expect(shop, isNotNull);
      expect(shop!.isActive, isTrue, reason: 'expiry is not the status switch');
      expect(shop.isPlanExpired(), isTrue);
      expect(await shopIds(all: true), contains('c_expired'));
      final products = await repo
          .products(companyId: 'c_expired', includeUnpublished: true)
          .first;
      expect(products, hasLength(1));
      // Shop settings can still be saved, and nothing is deleted or changed.
      await repo.updateCompanyDetails(shop.copyWith(details: 'Still editable'));
      final after = (await repo.company('c_expired'))!;
      expect(after.details, 'Still editable');
      expect(after.isActive, isTrue);
      expect(after.planExpiresOn, DateTime.utc(2000));
    });

    test('the status switch and plan expiry are independent', () async {
      final closed = (await repo.company('c_closed'))!;
      expect(closed.isActive, isFalse);
      expect(closed.isPlanExpired(), isFalse);
      final expired = (await repo.company('c_expired'))!;
      expect(expired.isActive, isTrue);
      expect(expired.isPlanExpired(), isTrue);
    });

    test('saving a shop never touches plan_expired', () async {
      final expired = (await repo.company('c_expired'))!;
      await repo.updateCompanyDetails(expired.copyWith(details: 'New'));
      final after = (await repo.company('c_expired'))!;
      expect(after.planExpiresOn, DateTime.utc(2000));
      expect(after.isVisibleToShoppers(), isFalse);
    });
  });
}
