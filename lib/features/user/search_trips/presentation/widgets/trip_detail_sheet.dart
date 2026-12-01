import 'package:vexgo_app/core/localization/client_labels.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/core/design/discovery_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:vexgo_app/data/repositories/trip_repository.dart';
import '../../bloc/trip_detail_cubit.dart';
import 'package:vexgo_app/core/constants/app_dimensions.dart';
import 'package:vexgo_app/core/utils/currency_formatter.dart';
import 'package:vexgo_app/core/widgets/operator_reviews_sheet.dart';
import 'package:vexgo_app/core/widgets/rating_badge.dart';
import 'package:vexgo_app/data/models/trip_model.dart';

class TripDetailSheet extends StatelessWidget {
  final TripModel trip;
  final ValueChanged<TripModel> onSelectTrip;

  const TripDetailSheet({
    super.key,
    required this.trip,
    required this.onSelectTrip,
  });

  static void show(
    BuildContext context, {
    required TripModel trip,
    required ValueChanged<TripModel> onSelectTrip,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RepositoryProvider<TripRepository>.value(
        value: context.read<TripRepository>(),
        child: TripDetailSheet(trip: trip, onSelectTrip: onSelectTrip),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => TripDetailCubit(
      repository: context.read<TripRepository>(),
      tripId: trip.id,
    )..load(),
    child: BlocBuilder<TripDetailCubit, TripDetailState>(
      builder: (context, state) {
        if (state.status != TripDetailStatus.loaded) {
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.95,
            ),
            child: Material(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(20),
              ),
              child: Center(
                child: state.status == TripDetailStatus.loading
                    ? const CircularProgressIndicator(
                        color: DiscoveryColors.primary,
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(AppDimensions.xl),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 56,
                              height: 56,
                              decoration: const BoxDecoration(
                                color: DiscoveryColors.errorLight,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.error_outline_rounded,
                                color: DiscoveryColors.error,
                                size: 32,
                              ),
                            ),
                            const SizedBox(height: AppDimensions.md),
                            Text(
                              context.l10n.uiUnableToLoadTripDetails,
                              style: DiscoveryTextStyles.titleMedium.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: AppDimensions.xs),
                            Text(
                              localizedClientLabel(
                                context,
                                state.error ??
                                    context
                                        .l10n
                                        .uiAnErrorOccurredWhileLoadingData,
                              ),
                              style: DiscoveryTextStyles.bodySmall.copyWith(
                                color: DiscoveryColors.neutral600,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: AppDimensions.lg),
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: AppDimensions.md,
                              runSpacing: AppDimensions.sm,
                              children: [
                                Semantics(
                                  button: true,
                                  label: context.l10n.uiCloseTripDetails,
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(96, 44),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                          AppDimensions.radiusMd,
                                        ),
                                      ),
                                    ),
                                    onPressed: () =>
                                        Navigator.of(context).pop(),
                                    child: Text(context.l10n.uiClose),
                                  ),
                                ),
                                Semantics(
                                  button: true,
                                  label: context.l10n.uiRetryLoadingTripDetails,
                                  child: ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: DiscoveryColors.primary,
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size(108, 44),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                          AppDimensions.radiusMd,
                                        ),
                                      ),
                                    ),
                                    onPressed: context
                                        .read<TripDetailCubit>()
                                        .load,
                                    child: Text(context.l10n.uiTryAgain),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
              ),
            ),
          );
        }
        return _TripDetailContent(
          trip: state.trip!,
          onSelectTrip: onSelectTrip,
        );
      },
    ),
  );
}

class _TripDetailContent extends StatelessWidget {
  final TripModel trip;
  final ValueChanged<TripModel> onSelectTrip;
  const _TripDetailContent({required this.trip, required this.onSelectTrip});

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final isCompactHeight = mediaQuery.size.height <= 450;

    return DefaultTabController(
      length: 4,
      child: Container(
        height: mediaQuery.size.height * (isCompactHeight ? 0.96 : 0.88),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(AppDimensions.radiusXl),
            topRight: Radius.circular(AppDimensions.radiusXl),
          ),
        ),
        child: Column(
          children: [
            // Drag handle
            if (!isCompactHeight)
              Center(
                child: Container(
                  margin: const EdgeInsets.only(
                    top: AppDimensions.md,
                    bottom: AppDimensions.xs,
                  ),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: DiscoveryColors.neutral300,
                    borderRadius: BorderRadius.circular(
                      AppDimensions.radiusFull,
                    ),
                  ),
                ),
              )
            else
              const SizedBox(height: 4),

            // Top Header: Operator & Price
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppDimensions.base,
                vertical: isCompactHeight ? 4 : AppDimensions.sm,
              ),
              child: Row(
                children: [
                  Container(
                    width: isCompactHeight ? 36 : 44,
                    height: isCompactHeight ? 36 : 44,
                    decoration: BoxDecoration(
                      color: DiscoveryColors.primaryLight,
                      borderRadius: BorderRadius.circular(
                        AppDimensions.radiusSm,
                      ),
                    ),
                    child: Icon(
                      Icons.directions_bus_rounded,
                      color: DiscoveryColors.primary,
                      size: isCompactHeight ? 20 : 24,
                    ),
                  ),
                  const SizedBox(width: AppDimensions.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trip.operatorName,
                          style: DiscoveryTextStyles.titleMedium.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: AppDimensions.xs,
                          runSpacing: 2,
                          children: [
                            if (trip.rating != null)
                              RatingBadge(
                                rating: trip.rating!,
                                reviewCount: trip.reviewCount,
                                showChevron: true,
                                onTap: () => OperatorReviewsSheet.show(
                                  context,
                                  busCompanyId: int.tryParse(trip.operatorId),
                                  tripId: int.tryParse(trip.id),
                                  operatorName: trip.operatorName,
                                  initialRating: trip.rating,
                                  initialReviewsCount: trip.reviewCount,
                                  routeLabel:
                                      trip.fromCityName.isNotEmpty &&
                                          trip.toCityName.isNotEmpty
                                      ? '${trip.fromCityName} - ${trip.toCityName}'
                                      : null,
                                ),
                              ),
                            Text(
                              '• ${trip.vehicleType}',
                              style: DiscoveryTextStyles.caption.copyWith(
                                color: DiscoveryColors.neutral600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 40,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // Tab bar
            MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: MediaQuery.textScalerOf(
                  context,
                ).clamp(maxScaleFactor: 1.2),
              ),
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                padding: EdgeInsets.zero,
                labelPadding: const EdgeInsets.symmetric(horizontal: 10),
                labelColor: DiscoveryColors.primary,
                unselectedLabelColor: DiscoveryColors.neutral500,
                indicatorColor: DiscoveryColors.primary,
                indicatorWeight: 2.5,
                tabs: [
                  Tab(text: context.l10n.uiVehiclePhotos),
                  Tab(text: context.l10n.uiAmenities),
                  Tab(text: context.l10n.uiPickUpDropOff),
                  Tab(text: context.l10n.uiCancellationPolicy),
                ],
              ),
            ),

            // Tab view content
            Expanded(
              child: TabBarView(
                children: [
                  // Tab 1: Hình ảnh xe
                  _buildImagesTab(),

                  // Tab 2: Tiện ích
                  _buildAmenitiesTab(),

                  // Tab 3: Điểm đón / trả
                  _buildPickupDropoffTab(),

                  // Tab 4: Chính sách hủy
                  _buildPolicyTab(),
                ],
              ),
            ),

            // Bottom CTA Bar
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: AppDimensions.base,
                vertical: isCompactHeight ? 6 : AppDimensions.base,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Color(0x14000000),
                    blurRadius: 10,
                    offset: Offset(0, -3),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                bottom: !isCompactHeight,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final textScale = MediaQuery.textScalerOf(
                      context,
                    ).scale(1.0);
                    final isNarrow =
                        constraints.maxWidth < 320 && textScale > 1.2;

                    final priceCol = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          context.l10n.uiFaresFrom,
                          style: DiscoveryTextStyles.caption.copyWith(
                            color: DiscoveryColors.neutral500,
                          ),
                        ),
                        Text(
                          CurrencyFormatter.format(trip.discountPrice),
                          style: DiscoveryTextStyles.price.copyWith(
                            fontSize: isCompactHeight ? 16 : 18,
                          ),
                        ),
                      ],
                    );

                    final ctaBtn = DiscoveryButton(
                      text: trip.availableSeats > 0
                          ? context.l10n.uiSelectThisTrip
                          : context.l10n.uiSoldOut,
                      type: ButtonType.secondary,
                      height: isCompactHeight ? 42 : 48,
                      width: isNarrow ? double.infinity : null,
                      onPressed: trip.availableSeats <= 0
                          ? null
                          : () {
                              Navigator.of(context).pop();
                              onSelectTrip(trip);
                            },
                    );

                    if (isNarrow) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          priceCol,
                          const SizedBox(height: AppDimensions.sm),
                          ctaBtn,
                        ],
                      );
                    }

                    return Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        priceCol,
                        const SizedBox(width: AppDimensions.base),
                        Expanded(child: ctaBtn),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImagesTab() {
    return ListView(
      padding: const EdgeInsets.all(AppDimensions.base),
      children: [
        if (trip.images.isNotEmpty)
          ...trip.images.map((imgUrl) {
            return Container(
              margin: const EdgeInsets.only(bottom: AppDimensions.md),
              height: 200,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppDimensions.radiusLg),
                color: DiscoveryColors.neutral100,
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.network(
                imgUrl,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => const Center(
                  child: Icon(
                    Icons.directions_bus_rounded,
                    size: 50,
                    color: DiscoveryColors.primary,
                  ),
                ),
              ),
            );
          })
        else
          Center(
            child: Padding(
              padding: const EdgeInsets.all(AppDimensions.xxl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.image_not_supported_outlined,
                    size: 40,
                    color: DiscoveryColors.neutral400,
                  ),
                  const SizedBox(height: AppDimensions.sm),
                  Text(
                    LocaleController
                        .strings
                        .uiNoVehiclePhotosAreAvailableForThisTrip,
                    style: DiscoveryTextStyles.bodyMedium.copyWith(
                      color: DiscoveryColors.neutral600,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildAmenitiesTab() {
    if (trip.amenities.isEmpty) {
      return SingleChildScrollView(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppDimensions.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 40,
                  color: DiscoveryColors.neutral400,
                ),
                const SizedBox(height: AppDimensions.sm),
                Text(
                  LocaleController
                      .strings
                      .uiNoAmenityInformationIsAvailableForThisTrip,
                  style: DiscoveryTextStyles.bodyMedium.copyWith(
                    color: DiscoveryColors.neutral600,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(AppDimensions.base),
      children: trip.amenities.map((amenity) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: AppDimensions.sm),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(AppDimensions.xs + 2),
                decoration: BoxDecoration(
                  color: DiscoveryColors.successLight,
                  borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                ),
                child: const Icon(
                  Icons.check_rounded,
                  color: DiscoveryColors.success,
                  size: 16,
                ),
              ),
              const SizedBox(width: AppDimensions.md),
              Expanded(
                child: Text(
                  amenity,
                  style: DiscoveryTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildPickupDropoffTab() {
    return ListView(
      padding: const EdgeInsets.all(AppDimensions.base),
      children: [
        // Pickup
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Column(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: const BoxDecoration(
                    color: DiscoveryColors.primary,
                    shape: BoxShape.circle,
                  ),
                ),
                Container(
                  width: 2,
                  height: 60,
                  color: DiscoveryColors.primaryLight,
                ),
              ],
            ),
            const SizedBox(width: AppDimensions.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        LocaleController.strings.uiPickUpb65f22(
                          trip.departureTime,
                        ),
                        style: DiscoveryTextStyles.titleSmall.copyWith(
                          color: DiscoveryColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    trip.pickupPoint,
                    style: DiscoveryTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    trip.pickupAddress,
                    style: DiscoveryTextStyles.bodySmall.copyWith(
                      color: DiscoveryColors.neutral500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),

        // Dropoff
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: const BoxDecoration(
                color: DiscoveryColors.secondary,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: AppDimensions.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        LocaleController.strings.uiDropOff37f63f(
                          trip.arrivalTime,
                        ),
                        style: DiscoveryTextStyles.titleSmall.copyWith(
                          color: DiscoveryColors.secondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    trip.dropoffPoint,
                    style: DiscoveryTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    trip.dropoffAddress,
                    style: DiscoveryTextStyles.bodySmall.copyWith(
                      color: DiscoveryColors.neutral500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPolicyTab() {
    return ListView(
      padding: const EdgeInsets.all(AppDimensions.base),
      children: [
        _buildPolicyRow(
          LocaleController.strings.uiCancellationConditions,
          LocaleController
              .strings
              .uiOpenTicketDetailsToCheckConfirmedCancellationConditions,
        ),
        const SizedBox(height: AppDimensions.md),
        Container(
          padding: const EdgeInsets.all(AppDimensions.md),
          decoration: BoxDecoration(
            color: DiscoveryColors.warningLight,
            borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: DiscoveryColors.warning,
                size: 20,
              ),
              const SizedBox(width: AppDimensions.sm),
              Expanded(
                child: Text(
                  LocaleController
                      .strings
                      .uiNoteDuringPublicHolidaysTheOperatorSSpecial,
                  style: DiscoveryTextStyles.caption.copyWith(
                    color: DiscoveryColors.neutral800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPolicyRow(String time, String rule) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimensions.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.circle, size: 8, color: DiscoveryColors.primary),
          const SizedBox(width: AppDimensions.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  time,
                  style: DiscoveryTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  rule,
                  style: DiscoveryTextStyles.bodySmall.copyWith(
                    color: DiscoveryColors.neutral600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
