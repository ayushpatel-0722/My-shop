import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/routes/app_router.dart';
import '../../core/domain/store_profile.dart';
import '../../core/models/review.dart';
import '../../core/services/service_locator.dart';
import '../../core/widgets/modern_shimmer.dart';

/// Lists all visible reviews for a company (Section 14.2, user side).
class ReviewsScreen extends StatelessWidget {
  final String companyId;
  const ReviewsScreen({super.key, required this.companyId});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.reviews),
        leading: BackButton(
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.home);
            }
          },
        ),
      ),
      body: StreamBuilder<List<Review>>(
        stream: repo.reviews(companyId),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting &&
              !snap.hasData) {
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: 4,
              itemBuilder: (_, _) => const M3ListTileSkeleton(),
            );
          }
          // A failed load must not look like "no reviews".
          if (snap.hasError && !snap.hasData) {
            return Center(
              key: const Key('reviews-error'),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_outlined, size: 40),
                    AppSpacing.v12,
                    Text(l10n.reviewsLoadError, textAlign: TextAlign.center),
                  ],
                ),
              ),
            );
          }
          // Same rule as every count in the app: visible, valid, once each.
          final list = StoreStats.countable(snap.data ?? const <Review>[]);
          if (list.isEmpty) {
            return Center(
              child: Text(AppLocalizations.of(context).noReviewsYet),
            );
          }
          final avg = list.fold(0, (s, r) => s + r.rating) / list.length;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _averageCard(context, avg, list.length),
              AppSpacing.v12,
              for (final r in list) _reviewCard(r),
            ],
          );
        },
      ),
    );
  }

  Widget _averageCard(BuildContext context, double avg, int count) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Text(
              avg.toStringAsFixed(1),
              style: const TextStyle(fontSize: 40, fontWeight: FontWeight.bold),
            ),
            AppSpacing.h16,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: List.generate(
                    5,
                    (i) => Icon(
                      i < avg.round() ? Icons.star : Icons.star_border,
                      color: AppColors.amber,
                      size: 20,
                    ),
                  ),
                ),
                Text(AppLocalizations.of(context).reviews2('$count')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _reviewCard(Review r) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Row(
          children: [
            Expanded(child: Text(r.userName)),
            Row(
              children: List.generate(
                5,
                (i) => Icon(
                  i < r.rating ? Icons.star : Icons.star_border,
                  color: AppColors.amber,
                  size: 16,
                ),
              ),
            ),
          ],
        ),
        subtitle: (r.message.isEmpty && r.productName.isEmpty)
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Which product the review is about.
                  if (r.productName.isNotEmpty)
                    Text(
                      r.productName,
                      key: Key('review-product-${r.id}'),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.slate500,
                      ),
                    ),
                  if (r.message.isNotEmpty) Text(r.message),
                ],
              ),
      ),
    );
  }
}
