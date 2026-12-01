import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/core/design/discovery_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:vexgo_app/core/constants/app_dimensions.dart';
import 'package:vexgo_app/core/widgets/operator_reviews_sheet.dart';
import 'package:vexgo_app/core/widgets/rating_badge.dart';
import 'package:vexgo_app/data/models/operator_model.dart';
import '../../bloc/home_bloc.dart';
import '../../bloc/home_state.dart';

class FeaturedOperatorsSection extends StatelessWidget {
  const FeaturedOperatorsSection({super.key});

  void _showOperatorInfo(BuildContext context, OperatorModel op) {
    final rootContext = context;
    final operatorId = int.tryParse(op.id);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return Container(
          padding: const EdgeInsets.all(AppDimensions.xl),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(AppDimensions.radiusXl),
              topRight: Radius.circular(AppDimensions.radiusXl),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: DiscoveryColors.neutral300,
                    borderRadius: BorderRadius.circular(
                      AppDimensions.radiusFull,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppDimensions.base),
              Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: DiscoveryColors.primaryLight,
                      borderRadius: BorderRadius.circular(
                        AppDimensions.radiusMd,
                      ),
                    ),
                    child: const Icon(
                      Icons.directions_bus_rounded,
                      color: DiscoveryColors.primary,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: AppDimensions.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(op.name, style: DiscoveryTextStyles.h3),
                        if (op.rating != null) ...[
                          const SizedBox(height: 2),
                          RatingBadge(
                            rating: op.rating!,
                            reviewCount: op.reviewCount,
                            showChevron: operatorId != null && operatorId > 0,
                            onTap: operatorId != null && operatorId > 0
                                ? () {
                                    Navigator.of(sheetContext).pop();
                                    OperatorReviewsSheet.show(
                                      rootContext,
                                      busCompanyId: operatorId,
                                      operatorName: op.name,
                                      initialRating: op.rating,
                                      initialReviewsCount: op.reviewCount,
                                    );
                                  }
                                : null,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              if (op.hotline != null || op.policy != null) ...[
                const SizedBox(height: AppDimensions.lg),
                const Divider(),
                const SizedBox(height: AppDimensions.md),
              ],
              if (op.hotline != null && op.hotline!.isNotEmpty) ...[
                Row(
                  children: [
                    const Icon(
                      Icons.phone_in_talk_rounded,
                      color: DiscoveryColors.secondary,
                      size: 20,
                    ),
                    const SizedBox(width: AppDimensions.sm),
                    Text('Hotline: ', style: DiscoveryTextStyles.bodyMedium),
                    Flexible(
                      child: Text(
                        op.hotline!,
                        style: DiscoveryTextStyles.titleSmall.copyWith(
                          color: DiscoveryColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppDimensions.sm),
              ],
              if (op.policy != null && op.policy!.isNotEmpty) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      color: DiscoveryColors.neutral500,
                      size: 20,
                    ),
                    const SizedBox(width: AppDimensions.sm),
                    Expanded(
                      child: Text(
                        sheetContext.l10n.uiPolicy(op.policy!),
                        style: DiscoveryTextStyles.bodySmall.copyWith(
                          color: DiscoveryColors.neutral600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (operatorId != null && operatorId > 0) ...[
                const SizedBox(height: AppDimensions.lg),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey('operator-info-view-reviews'),
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      OperatorReviewsSheet.show(
                        rootContext,
                        busCompanyId: operatorId,
                        operatorName: op.name,
                        initialRating: op.rating,
                        initialReviewsCount: op.reviewCount,
                      );
                    },
                    icon: const Icon(Icons.rate_review_outlined, size: 18),
                    label: Text(sheetContext.l10n.uiViewOperatorReviews),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: DiscoveryColors.primary,
                      side: const BorderSide(color: DiscoveryColors.primary),
                      minimumSize: const Size(double.infinity, 44),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppDimensions.xl),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<HomeBloc, HomeState>(
      buildWhen: (prev, curr) =>
          prev.operators != curr.operators || prev.status != curr.status,
      builder: (context, state) {
        final operators = state.operators;
        if (operators.isEmpty) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.base,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.uiOurBusOperatorPartners,
                      style: DiscoveryTextStyles.h3.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox.shrink(),
                ],
              ),
            ),
            const SizedBox(height: AppDimensions.xs),
            SizedBox(
              height: 125,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.base,
                ),
                itemCount: operators.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(width: AppDimensions.md),
                itemBuilder: (context, index) {
                  final op = operators[index];
                  return InkWell(
                    onTap: () => _showOperatorInfo(context, op),
                    borderRadius: BorderRadius.circular(AppDimensions.radiusLg),
                    child: Container(
                      width: 185,
                      padding: const EdgeInsets.all(AppDimensions.md),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radiusLg,
                        ),
                        border: Border.all(color: DiscoveryColors.neutral200),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x08000000),
                            blurRadius: 6,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: DiscoveryColors.primaryLight,
                                  borderRadius: BorderRadius.circular(
                                    AppDimensions.radiusSm,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.directions_bus_rounded,
                                  color: DiscoveryColors.primary,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: AppDimensions.sm),
                              Expanded(
                                child: Text(
                                  op.shortName,
                                  style: DiscoveryTextStyles.titleSmall
                                      .copyWith(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          if (op.rating != null) ...[
                            const SizedBox(height: AppDimensions.sm),
                            RatingBadge(
                              rating: op.rating!,
                              reviewCount: op.reviewCount,
                            ),
                          ],
                          if (op.hotline != null && op.hotline!.isNotEmpty) ...[
                            const SizedBox(height: AppDimensions.xs),
                            Text(
                              'Hotline: ${op.hotline!}',
                              style: DiscoveryTextStyles.caption.copyWith(
                                color: DiscoveryColors.neutral500,
                                fontSize: 11,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
