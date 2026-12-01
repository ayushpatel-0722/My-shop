import 'dart:async';

import '../models/company.dart';

/// Hides what belongs to shops shoppers may not see (closed, or plan
/// expired). Applied in the repositories, so every shopper-facing list gets
/// it, not just the screens that remember to ask.
class ShopVisibility {
  const ShopVisibility._();

  /// Ids of the shops hidden from shoppers.
  static Set<String> hiddenIds(Iterable<Company> all, [DateTime? now]) => {
    for (final c in all)
      if (!c.isVisibleToShoppers(now)) c.id,
  };

  /// [items] without those of a hidden shop, following [companies] live (a
  /// shop closing or reopening updates the list). Items of a shop that is not
  /// in [companies], or with no shop id, are kept. If the shop list cannot
  /// be read, nothing is hidden rather than showing an empty catalogue.
  static Stream<List<T>> withoutHiddenShops<T>(
    Stream<List<T>> items,
    Stream<List<Company>> companies,
    String Function(T) companyIdOf,
  ) {
    // `multi`: every listener gets its own subscriptions, so a screen can
    // watch the same list from several places (the shared streams this wraps
    // allow that too).
    return Stream<List<T>>.multi((out) {
      StreamSubscription<List<T>>? itemsSub;
      StreamSubscription<List<Company>>? companiesSub;
      List<T>? latest;
      Set<String>? hidden;

      void emit() {
        final l = latest;
        final h = hidden;
        if (l == null || h == null) return;
        out.add(
          h.isEmpty ? l : l.where((e) => !h.contains(companyIdOf(e))).toList(),
        );
      }

      companiesSub = companies.listen(
        (c) {
          hidden = hiddenIds(c);
          emit();
        },
        onError: (_) {
          hidden = <String>{};
          emit();
        },
      );
      itemsSub = items.listen((l) {
        latest = l;
        emit();
      }, onError: out.addError);
      out.onCancel = () async {
        await itemsSub?.cancel();
        await companiesSub?.cancel();
      };
    }, isBroadcast: true);
  }
}
