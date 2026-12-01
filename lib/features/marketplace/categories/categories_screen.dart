import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/category_image.dart';

import '../../../app/routes/app_router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/cache/app_images.dart';
import '../../../core/domain/category_tree.dart';
import '../../../core/models/category.dart';
import '../../../core/models/company.dart';
import '../../../core/models/order.dart' show DeliveryType;
import '../../../core/services/auth_session.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/responsive_extensions.dart';
import '../../../core/widgets/back_to_admin_button.dart';
import '../../../core/widgets/modern_shimmer.dart';
import '../../../core/widgets/replay_stream_builder.dart';
import '../../auth/widgets/auth_bottom_sheet.dart';
import '../../checkout/cart/cart_cubit.dart';
import '../widgets/marketplace_bottom_nav.dart';
import '../widgets/section_header.dart';
import '../widgets/web_header.dart';

/// The most categories shown in one row on a phone.
const int kMobileCategoryColumns = 3;

/// Categories Screen displaying All Shops and All Shop Categories with rich styling.
class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  // Opened once: a rebuild must not open the queries again (and flash a
  // loader), and the tab keeps these while another tab is shown.
  late final Stream<List<Category>> _categories = repo.categories();
  late final Stream<List<Company>> _companies = repo.companies();

  static const _pastelColors = [
    AppColors.tintMint, // Mint Green
    AppColors.primarySoft, // Soft Coral
    AppColors.tintIce, // Soft Ice Blue
    AppColors.tintLavender, // Lavender
    AppColors.tintPeach, // Soft Peach
    AppColors.tintAmber, // Soft Amber
    AppColors.tintCyan, // Soft Cyan
  ];

  @override
  Widget build(BuildContext context) {
    final categoriesStream = _categories;
    final companiesStream = _companies;

    bool canPop() {
      try {
        return context.canPop();
      } catch (_) {
        return Navigator.of(context).canPop();
      }
    }

    void handleBack() {
      try {
        if (context.canPop()) {
          context.pop();
          return;
        }
      } catch (_) {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
          return;
        }
      }
      try {
        context.go(AppRoutes.home);
      } catch (_) {}
    }

    return PopScope(
      canPop: canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          handleBack();
        }
      },
      child: Scaffold(
        backgroundColor: AppTheme.backgroundLight,
        appBar: context.isDesktop
            ? const PreferredSize(
                preferredSize: Size.fromHeight(64),
                child: WebHeader(currentIndex: 1),
              )
            : AppBar(
                automaticallyImplyLeading: false,
                // A main tab: no back arrow (the bottom bar is how to move
                // around). The phone's own Back button still returns to Home.
                leading: null,
                backgroundColor: AppColors.white,
                elevation: 0,
                scrolledUnderElevation: 1,
                title: Text(
                  AppLocalizations.of(context).categoriesShops,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                    fontSize: 19,
                  ),
                ),
                actions: [
                  const BackToAdminButton(),
                  IconButton(
                    icon: const Icon(
                      Icons.search,
                      color: AppColors.textPrimary,
                    ),
                    onPressed: () => context.push(AppRoutes.search),
                  ),
                  BlocBuilder<CartCubit, CartState>(
                    builder: (context, state) {
                      final count = state.totalItems;
                      return IconButton(
                        icon: Badge(
                          isLabelVisible: count > 0,
                          label: Text(
                            '$count',
                            style: const TextStyle(
                              color: AppColors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 10,
                            ),
                          ),
                          backgroundColor: AppColors.primary,
                          child: const Icon(
                            Icons.shopping_cart_outlined,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        onPressed: () async {
                          if (AuthSession.currentUser == null) {
                            final ok = await AuthBottomSheet.show(context);
                            if (ok && context.mounted) {
                              context.push(AppRoutes.cart);
                            }
                            return;
                          }
                          context.push(AppRoutes.cart);
                        },
                      );
                    },
                  ),
                  AppSpacing.h8,
                ],
              ),
        body: CustomScrollView(
          // Build a little beyond the screen: tiles and shop cards are ready
          // before they scroll in (less pop-in while scrolling).
          scrollCacheExtent: const ScrollCacheExtent.pixels(800),
          slivers: [
            // Search Pill (mobile only, since desktop has search in header)
            if (!context.isDesktop)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: InkWell(
                    onTap: () => context.push(AppRoutes.search),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.gray200),
                        boxShadow: const [
                          BoxShadow(
                            color: Color.fromRGBO(0, 0, 0, 0.03),
                            blurRadius: 8,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.search,
                            color: AppColors.primary,
                            size: 20,
                          ),
                          AppSpacing.h10,
                          Expanded(
                            child: Text(
                              AppLocalizations.of(context)
                                  .searchCategoriesBrandsOrShops,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.gray400,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            // All Categories Section
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  context.isDesktop ? 24 : 16,
                  context.isDesktop ? 20 : 16,
                  context.isDesktop ? 24 : 16,
                  10,
                ),
                child: SectionHeader(
                  title: AppLocalizations.of(context).shopByCategory,
                ),
              ),
            ),
            SliverToBoxAdapter(child: _buildCategoriesGrid(categoriesStream)),

            // All Shops Section
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  context.isDesktop ? 24 : 16,
                  24,
                  context.isDesktop ? 24 : 16,
                  10,
                ),
                child: SectionHeader(
                  title: AppLocalizations.of(context).exploreAllShopsStores,
                ),
              ),
            ),
            _buildShopsSliver(companiesStream),

            const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
          ],
        ),
        bottomNavigationBar: context.isDesktop
            ? null
            : const MarketplaceBottomNav(currentIndex: 1),
      ),
    );
  }

  Widget _buildCategoriesGrid(Stream<List<Category>> categoriesStream) {
    return ReplayStreamBuilder<List<Category>>(
      stream: categoriesStream,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 8,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: kMobileCategoryColumns,
                mainAxisSpacing: 16,
                crossAxisSpacing: 12,
                childAspectRatio: 0.9,
              ),
              itemBuilder: (context, i) => const Column(
                children: [
                  M3ShadowCardContainer(
                    padding: EdgeInsets.zero,
                    width: 62,
                    height: 62,
                    borderRadius: 31,
                    child: ClipOval(
                      child: ModernShimmer(width: 62, height: 62),
                    ),
                  ),
                  AppSpacing.v6,
                  ModernShimmer.rectangular(
                    width: 50,
                    height: 10,
                    borderRadius: BorderRadius.all(Radius.circular(4)),
                  ),
                ],
              ),
            ),
          );
        }

        final list = snap.data ?? const <Category>[];
        if (list.isEmpty) {
          return SizedBox(
            height: 120,
            child: Center(
              child: Text(AppLocalizations.of(context).noCategoriesYet),
            ),
          );
        }

        // Only top level categories belong in the grid: sub-categories are
        // reachable from their parent, so mixing them in duplicated entries.
        final roots = CategoryTree.build(list).roots;
        if (roots.isEmpty) {
          return SizedBox(
            height: 120,
            child: Center(
              child: Text(AppLocalizations.of(context).noCategoriesYet),
            ),
          );
        }

        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.isDesktop ? 24 : 16,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // At most three categories per row on a phone, so each one is big
              // enough to read and to recognise by its picture.
              final cols = context.isDesktop
                  ? ((constraints.maxWidth + 14) / 120).floor().clamp(4, 12)
                  : kMobileCategoryColumns;
              final tile = cols == kMobileCategoryColumns ? 92.0 : 76.0;
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: roots.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 12,
                  childAspectRatio: cols == kMobileCategoryColumns ? 0.8 : 0.66,
                ),
                itemBuilder: (context, i) {
                  final cat = roots[i].category;
                  final bgColor = _pastelColors[i % _pastelColors.length];

                  return RepaintBoundary(
                    child: InkWell(
                      onTap: () => context.push(
                        '${AppRoutes.categoryPath(cat.id)}?name=${Uri.encodeComponent(cat.name)}',
                      ),
                      borderRadius: BorderRadius.circular(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: tile,
                            height: tile,
                            decoration: BoxDecoration(
                              color: bgColor,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppColors.white,
                                width: 2,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color.fromRGBO(0, 0, 0, 0.05),
                                  blurRadius: 8,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: ClipOval(child: _buildCategoryIcon(cat)),
                          ),
                          AppSpacing.v6,
                          SizedBox(
                            height: 32,
                            child: Center(
                              child: Text(
                                cat.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.1,
                                  color: AppColors.ink,
                                  height: 1.15,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildCategoryIcon(Category cat) => CategoryImage(
    category: cat,
    fallback: (c) => Center(child: _fallbackCategoryIcon(c)),
  );

  Widget _fallbackCategoryIcon(Category cat) {
    if (cat.iconUrl.isNotEmpty && cat.iconUrl.runes.length <= 4) {
      return Text(cat.iconUrl, style: const TextStyle(fontSize: 26));
    }
    final name = cat.name.toLowerCase();
    if (name.contains('cloth') ||
        name.contains('fashion') ||
        name.contains('wear')) {
      return const Icon(Icons.checkroom, color: AppColors.primary, size: 28);
    } else if (name.contains('sweet') ||
        name.contains('cake') ||
        name.contains('dessert')) {
      return const Icon(Icons.cake, color: AppColors.iconOrange, size: 28);
    } else if (name.contains('food') ||
        name.contains('snack') ||
        name.contains('grocery')) {
      return const Icon(Icons.fastfood, color: AppColors.iconGreen, size: 28);
    } else if (name.contains('electr') ||
        name.contains('gadget') ||
        name.contains('phone')) {
      return const Icon(Icons.devices, color: AppColors.iconBlue, size: 28);
    }
    return const Icon(Icons.category, color: AppColors.primary, size: 28);
  }

  Widget _buildShopsSliver(Stream<List<Company>> companiesStream) {
    return ReplayStreamBuilder<List<Company>>(
      stream: companiesStream,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, i) => const M3ShopCardSkeleton(),
                childCount: 3,
              ),
            ),
          );
        }

        final list = snap.data ?? const <Company>[];
        if (list.isEmpty) {
          return SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text(
                  AppLocalizations.of(context).noShopsRegisteredYet,
                  style: const TextStyle(color: AppColors.black54),
                ),
              ),
            ),
          );
        }

        if (context.isDesktop) {
          return SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 520,
                mainAxisSpacing: 16,
                crossAxisSpacing: 16,
                mainAxisExtent: 135,
              ),
              delegate: SliverChildBuilderDelegate((context, i) {
                final company = list[i];
                return _buildShopCard(context, company, i);
              }, childCount: list.length),
            ),
          );
        }

        return SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate((context, i) {
              final company = list[i];
              return _buildShopCard(context, company, i);
            }, childCount: list.length),
          ),
        );
      },
    );
  }

  Widget _buildShopCard(BuildContext context, Company company, int index) {
    // NOTE: no invented ratings / delivery times / offers any more — every
    // badge below is derived from real company data.
    final isOpen = company.isOpenNow();
    final offersHomeDelivery = company.deliveryTypes.contains(
      DeliveryType.homeDelivery,
    );
    final offersPickup = company.deliveryTypes.contains(
      DeliveryType.selfPickup,
    );

    return RepaintBoundary(
      child: _shopCardBody(
        context,
        company,
        index,
        isOpen,
        offersHomeDelivery,
        offersPickup,
      ),
    );
  }

  Widget _shopCardBody(
    BuildContext context,
    Company company,
    int index,
    bool isOpen,
    bool offersHomeDelivery,
    bool offersPickup,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.gray50),
        boxShadow: const [
          BoxShadow(
            color: Color.fromRGBO(0, 0, 0, 0.03),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: InkWell(
        onTap: () => context.push(AppRoutes.companyPath(company.slug)),
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Shop Logo / Avatar
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.tintCoral, width: 1.5),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child:
                      company.logoUrl.isNotEmpty &&
                          (company.logoUrl.startsWith('http://') ||
                              company.logoUrl.startsWith('https://'))
                      ? AppNetworkImage(
                          company.logoUrl,
                          fit: BoxFit.cover,
                          decodeWidth: 120,
                          showLoading: true,
                          errorBuilder: (_, _, _) =>
                              _shopFallbackAvatar(company),
                        )
                      : _shopFallbackAvatar(company),
                ),
              ),
              AppSpacing.h14,

              // Shop Details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            company.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        AppSpacing.h4,
                        const Icon(
                          Icons.verified,
                          color: AppColors.success,
                          size: 16,
                        ),
                      ],
                    ),
                    AppSpacing.v4,
                    if (company.address.isNotEmpty)
                      Text(
                        company.address,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.gray500,
                        ),
                      ),
                    AppSpacing.v8,

                    // Badges row: open state + real fulfilment options
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isOpen
                                ? AppColors.tintGreen
                                : AppColors.gray100,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isOpen ? Icons.schedule : Icons.event_busy,
                                size: 14,
                                color: isOpen
                                    ? AppColors.success
                                    : AppColors.gray500,
                              ),
                              AppSpacing.h2,
                              Text(
                                isOpen
                                    ? AppLocalizations.of(context).openNow
                                    : AppLocalizations.of(context).closed,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: isOpen
                                      ? AppColors.success
                                      : AppColors.gray500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        AppSpacing.h8,
                        if (offersHomeDelivery || offersPickup)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.gray100,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.bolt_rounded,
                                  size: 14,
                                  color: AppColors.primary,
                                ),
                                AppSpacing.h2,
                                Text(
                                  offersHomeDelivery && offersPickup
                                      ? AppLocalizations.of(context)
                                            .deliveryPickup
                                      : offersHomeDelivery
                                      ? AppLocalizations.of(context)
                                            .homeDelivery2
                                      : AppLocalizations.of(context).selfPickup,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.gray600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const Spacer(),
                        if (!company.isActive)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primarySoft,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              company.status.toUpperCase(),
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _shopFallbackAvatar(Company company) {
    return Container(
      color: AppColors.primarySoft,
      child: Center(
        child: Text(
          company.name.isNotEmpty
              ? company.name.substring(0, 1).toUpperCase()
              : 'S',
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: AppColors.primary,
          ),
        ),
      ),
    );
  }
}
