import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:vexgo_app/core/constants/app_colors.dart';
import 'package:vexgo_app/core/constants/app_dimensions.dart';
import 'package:vexgo_app/core/constants/app_text_styles.dart';
import 'package:vexgo_app/core/localization/client_labels.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/core/network/api_client.dart';
import 'package:vexgo_app/core/network/api_config.dart';
import 'package:vexgo_app/data/datasources/remote/review_remote_data_source.dart';
import 'package:vexgo_app/data/models/review_model.dart';

enum _ReviewSortOrder { newest, oldest, ratingDesc, ratingAsc }

class OperatorReviewsSheet extends StatefulWidget {
  final int? busCompanyId;
  final int? tripId;
  final String operatorName;
  final double? initialRating;
  final int? initialReviewsCount;
  final String? routeLabel;
  final ReviewRemoteDataSource? dataSource;

  const OperatorReviewsSheet({
    super.key,
    this.busCompanyId,
    this.tripId,
    required this.operatorName,
    this.initialRating,
    this.initialReviewsCount,
    this.routeLabel,
    this.dataSource,
  });

  static Future<void> show(
    BuildContext context, {
    int? busCompanyId,
    int? tripId,
    required String operatorName,
    double? initialRating,
    int? initialReviewsCount,
    String? routeLabel,
    ReviewRemoteDataSource? dataSource,
  }) {
    ReviewRemoteDataSource? resolvedSource = dataSource;
    if (resolvedSource == null) {
      try {
        resolvedSource = context.read<ReviewRemoteDataSource>();
      } catch (_) {
        resolvedSource = null;
      }
    }
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => OperatorReviewsSheet(
        busCompanyId: busCompanyId,
        tripId: tripId,
        operatorName: operatorName,
        initialRating: initialRating,
        initialReviewsCount: initialReviewsCount,
        routeLabel: routeLabel,
        dataSource: resolvedSource,
      ),
    );
  }

  @override
  State<OperatorReviewsSheet> createState() => _OperatorReviewsSheetState();
}

class _OperatorReviewsSheetState extends State<OperatorReviewsSheet> {
  late final ReviewRemoteDataSource _dataSource;
  bool _loading = true;
  String? _error;
  OperatorReviewsSummary? _summary;
  int? _starFilter; // null = all, 1..5, or -1 for 1-2 stars
  bool _onlyWithComment = false;
  _ReviewSortOrder _sortOrder = _ReviewSortOrder.newest;

  @override
  void initState() {
    super.initState();
    _dataSource =
        widget.dataSource ?? ReviewRemoteDataSourceImpl(client: ApiClient());
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    if (ApiConfig.isDemoMode) {
      setState(() {
        _loading = false;
        _summary = OperatorReviewsSummary(
          busCompanyId: widget.busCompanyId,
          tripId: widget.tripId,
          rating: widget.initialRating ?? 4.7,
          reviewsCount: widget.initialReviewsCount ?? 3,
          reviews: [
            BusCompanyReviewItem(
              id: 9001,
              rating: 5,
              comment: 'Xe chạy êm, sạch sẽ, nhân viên hỗ trợ rất nhiệt tình.',
              customerName: 'Nguyễn Minh Anh',
              createdAt: '2026-11-28T08:30:00.000Z',
              isEdited: false,
              tripDate: '2026-11-27',
              tripTime: '07:00',
              routeName: widget.routeLabel ?? 'TP.HCM - Đà Lạt',
              replyContent:
                  'Cảm ơn bạn đã tin tưởng đồng hành cùng nhà xe!',
              responderName: widget.operatorName,
              replyCreatedAt: '2026-11-28T10:15:00.000Z',
            ),
            BusCompanyReviewItem(
              id: 9002,
              rating: 4,
              comment: 'Đón đúng giờ, wifi trên xe ổn định.',
              customerName: 'Trần Quốc Bảo',
              createdAt: '2026-11-25T14:20:00.000Z',
              tripDate: '2026-11-24',
              tripTime: '22:00',
              routeName: widget.routeLabel ?? 'TP.HCM - Đà Lạt',
            ),
            BusCompanyReviewItem(
              id: 9003,
              rating: 2,
              comment: 'Điểm đón trung chuyển hơi trễ 10 phút vào giờ cao điểm.',
              customerName: 'Lê Thu Hà',
              createdAt: '2026-11-20T16:45:00.000Z',
              isEdited: true,
              tripDate: '2026-11-19',
              tripTime: '13:30',
              routeName: widget.routeLabel ?? 'TP.HCM - Đà Lạt',
            ),
          ],
        );
      });
      return;
    }

    try {
      final OperatorReviewsSummary result;
      if (widget.busCompanyId != null && widget.busCompanyId! > 0) {
        result = await _dataSource.getBusCompanyReviews(widget.busCompanyId!);
      } else if (widget.tripId != null && widget.tripId! > 0) {
        result = await _dataSource.getTripReviews(widget.tripId!);
      } else {
        result = OperatorReviewsSummary(
          rating: widget.initialRating,
          reviewsCount: widget.initialReviewsCount ?? 0,
          reviews: const [],
        );
      }
      if (!mounted) return;
      setState(() {
        _summary = result;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  List<BusCompanyReviewItem> get _filteredReviews {
    final reviews = List<BusCompanyReviewItem>.from(
      _summary?.reviews ?? const [],
    );
    final filtered = reviews.where((r) {
      if (_starFilter == -1) {
        if (r.rating > 2) return false;
      } else if (_starFilter != null) {
        if (r.rating != _starFilter) return false;
      }
      if (_onlyWithComment && !r.hasComment) {
        return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      final tA = DateTime.tryParse(a.createdAt)?.millisecondsSinceEpoch ?? 0;
      final tB = DateTime.tryParse(b.createdAt)?.millisecondsSinceEpoch ?? 0;
      switch (_sortOrder) {
        case _ReviewSortOrder.oldest:
          return tA.compareTo(tB);
        case _ReviewSortOrder.ratingDesc:
          final cmp = b.rating.compareTo(a.rating);
          return cmp != 0 ? cmp : tB.compareTo(tA);
        case _ReviewSortOrder.ratingAsc:
          final cmp = a.rating.compareTo(b.rating);
          return cmp != 0 ? cmp : tB.compareTo(tA);
        case _ReviewSortOrder.newest:
          return tB.compareTo(tA);
      }
    });
    return filtered;
  }

  String _formatDate(String raw) {
    if (raw.isEmpty) return '—';
    if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw)) {
      final parts = raw.split('-');
      return '${parts[2]}/${parts[1]}/${parts[0]}';
    }
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    final local = parsed.toLocal();
    return DateFormat('dd/MM/yyyy').format(local);
  }

  String _sortLabel(BuildContext context, _ReviewSortOrder order) {
    switch (order) {
      case _ReviewSortOrder.newest:
        return context.l10n.uiSortNewest;
      case _ReviewSortOrder.oldest:
        return context.l10n.uiSortOldest;
      case _ReviewSortOrder.ratingDesc:
        return context.l10n.uiSortHighestRating;
      case _ReviewSortOrder.ratingAsc:
        return context.l10n.uiSortLowestRating;
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final sheetHeight = height <= 480 ? height * 0.94 : height * 0.86;
    final reviews = _summary?.reviews ?? const <BusCompanyReviewItem>[];
    final effectiveRating = _summary?.rating ?? widget.initialRating;
    final effectiveCount = _summary?.reviewsCount ??
        widget.initialReviewsCount ??
        reviews.length;
    final commentCount = reviews.where((r) => r.hasComment).length;
    final starCounts = <int, int>{5: 0, 4: 0, 3: 0, 2: 0, 1: 0};
    for (final r in reviews) {
      if (starCounts.containsKey(r.rating)) {
        starCounts[r.rating] = starCounts[r.rating]! + 1;
      }
    }
    final filtered = _filteredReviews;

    return Container(
      height: sheetHeight,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppDimensions.radiusXl),
        ),
      ),
      child: Column(
        children: [
          const SizedBox(height: AppDimensions.sm),
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.neutral300,
                borderRadius: BorderRadius.circular(AppDimensions.radiusFull),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppDimensions.base,
              AppDimensions.sm,
              AppDimensions.xs,
              AppDimensions.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.uiOperatorReviews,
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.operatorName,
                        style: AppTextStyles.titleMedium.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (widget.routeLabel != null &&
                          widget.routeLabel!.trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          widget.routeLabel!,
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.neutral500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey('operator-reviews-close'),
                  tooltip: context.l10n.uiClose,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(color: AppColors.primary),
                  )
                : _error != null
                ? _buildErrorState(context)
                : RefreshIndicator(
                    color: AppColors.primary,
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.all(AppDimensions.base),
                      itemCount:
                          2 +
                          (reviews.isEmpty || filtered.isEmpty
                              ? 1
                              : filtered.length),
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          return Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppDimensions.md,
                            ),
                            child: _buildSummaryCard(
                              context,
                              effectiveRating: effectiveRating,
                              effectiveCount: effectiveCount,
                              starCounts: starCounts,
                              totalLoaded: reviews.length,
                            ),
                          );
                        }
                        if (index == 1) {
                          return Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppDimensions.md,
                            ),
                            child: _buildFilterBar(
                              context,
                              commentCount: commentCount,
                            ),
                          );
                        }
                        if (reviews.isEmpty) {
                          return _buildEmptyState(
                            context,
                            message: context.l10n.uiNoReviewsYet,
                            showClearFilter: false,
                          );
                        }
                        if (filtered.isEmpty) {
                          return _buildEmptyState(
                            context,
                            message: context.l10n.uiNoMatchingReviews,
                            showClearFilter: true,
                          );
                        }
                        return _buildReviewCard(context, filtered[index - 2]);
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppDimensions.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: AppColors.error,
              size: 40,
            ),
            const SizedBox(height: AppDimensions.sm),
            Text(
              context.l10n.uiUnableToLoadReviews,
              style: AppTextStyles.titleSmall.copyWith(
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            if (_error != null && _error!.trim().isNotEmpty) ...[
              const SizedBox(height: AppDimensions.xs),
              Text(
                localizedClientLabel(context, _error!),
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.neutral600,
                ),
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: AppDimensions.md),
            ElevatedButton(
              onPressed: _load,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                minimumSize: const Size(120, 44),
              ),
              child: Text(context.l10n.uiTryAgain),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard(
    BuildContext context, {
    required double? effectiveRating,
    required int effectiveCount,
    required Map<int, int> starCounts,
    required int totalLoaded,
  }) {
    final displayScore = effectiveRating != null
        ? effectiveRating.toStringAsFixed(1)
        : '—';

    return Container(
      padding: const EdgeInsets.all(AppDimensions.md),
      decoration: BoxDecoration(
        color: AppColors.primaryLight.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(AppDimensions.radiusLg),
        border: Border.all(color: AppColors.neutral200),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow =
              constraints.maxWidth < 310 ||
              MediaQuery.textScalerOf(context).scale(1) > 1.35;

          final scoreBox = Column(
            crossAxisAlignment: isNarrow
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    displayScore,
                    style: AppTextStyles.h1.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '/5',
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.neutral500,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(5, (i) {
                  final filled =
                      effectiveRating != null && effectiveRating >= i + 0.5;
                  return Icon(
                    filled ? Icons.star_rounded : Icons.star_border_rounded,
                    size: 16,
                    color: const Color(0xFFF59E0B),
                  );
                }),
              ),
              const SizedBox(height: 4),
              Text(
                context.l10n.uiReviewsCountSummary(effectiveCount),
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.neutral600,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          );

          final bars = Column(
            children: [5, 4, 3, 2, 1].map((star) {
              final count = starCounts[star] ?? 0;
              final ratio = totalLoaded > 0 ? count / totalLoaded : 0.0;
              final active = _starFilter == star;
              return InkWell(
                onTap: () {
                  setState(() {
                    _starFilter = active ? null : star;
                  });
                },
                borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 24,
                        child: Text(
                          '$star★',
                          style: AppTextStyles.caption.copyWith(
                            fontWeight: active
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: active
                                ? AppColors.primary
                                : AppColors.neutral700,
                          ),
                        ),
                      ),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: ratio,
                            minHeight: 7,
                            backgroundColor: AppColors.neutral200,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              active
                                  ? AppColors.primary
                                  : const Color(0xFFF59E0B),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 28,
                        child: Text(
                          '$count',
                          textAlign: TextAlign.end,
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.neutral600,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          );

          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: scoreBox),
                const SizedBox(height: AppDimensions.md),
                bars,
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              scoreBox,
              const SizedBox(width: AppDimensions.lg),
              Expanded(child: bars),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFilterBar(BuildContext context, {required int commentCount}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _buildFilterChip(
              key: const ValueKey('review-filter-all'),
              label: context.l10n.uiAll,
              selected: _starFilter == null,
              onTap: () => setState(() => _starFilter = null),
            ),
            for (final star in [5, 4, 3])
              _buildFilterChip(
                key: ValueKey('review-filter-$star'),
                label: star == 1
                    ? context.l10n.uiSingleStar
                    : context.l10n.uiMultipleStars(star),
                selected: _starFilter == star,
                onTap: () => setState(
                  () => _starFilter = _starFilter == star ? null : star,
                ),
              ),
            _buildFilterChip(
              key: const ValueKey('review-filter-low'),
              label: context.l10n.uiLowRatings12Stars,
              selected: _starFilter == -1,
              onTap: () =>
                  setState(() => _starFilter = _starFilter == -1 ? null : -1),
            ),
            _buildFilterChip(
              key: const ValueKey('review-filter-comment'),
              label: context.l10n.uiReviewsWithComments(commentCount),
              selected: _onlyWithComment,
              onTap: () =>
                  setState(() => _onlyWithComment = !_onlyWithComment),
            ),
          ],
        ),
        const SizedBox(height: AppDimensions.sm),
        Align(
          alignment: Alignment.centerRight,
          child: PopupMenuButton<_ReviewSortOrder>(
            key: const ValueKey('review-sort-menu'),
            initialValue: _sortOrder,
            onSelected: (value) => setState(() => _sortOrder = value),
            itemBuilder: (context) => _ReviewSortOrder.values
                .map(
                  (order) => PopupMenuItem<_ReviewSortOrder>(
                    value: order,
                    child: Text(_sortLabel(context, order)),
                  ),
                )
                .toList(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
                border: Border.all(color: AppColors.neutral300),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.sort_rounded, size: 16),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      _sortLabel(context, _sortOrder),
                      style: AppTextStyles.caption.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFilterChip({
    Key? key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return FilterChip(
      key: key,
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: AppColors.primaryLight,
      checkmarkColor: AppColors.primary,
      labelStyle: AppTextStyles.caption.copyWith(
        color: selected ? AppColors.primary : AppColors.neutral700,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
      side: BorderSide(
        color: selected ? AppColors.primary : AppColors.neutral300,
      ),
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
  }

  Widget _buildEmptyState(
    BuildContext context, {
    required String message,
    required bool showClearFilter,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimensions.xl),
      child: Column(
        children: [
          const Icon(
            Icons.rate_review_outlined,
            size: 40,
            color: AppColors.neutral400,
          ),
          const SizedBox(height: AppDimensions.sm),
          Text(
            message,
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.neutral600,
            ),
            textAlign: TextAlign.center,
          ),
          if (showClearFilter) ...[
            const SizedBox(height: AppDimensions.sm),
            TextButton(
              onPressed: () {
                setState(() {
                  _starFilter = null;
                  _onlyWithComment = false;
                });
              },
              child: Text(context.l10n.uiResetReviewFilters),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildReviewCard(BuildContext context, BusCompanyReviewItem item) {
    final displayName = item.customerName.isNotEmpty
        ? item.customerName
        : context.l10n.uiVexgoCustomerFallback;
    final initial = displayName.trim().isNotEmpty
        ? displayName.trim().substring(0, 1).toUpperCase()
        : 'V';

    return Container(
      margin: const EdgeInsets.only(bottom: AppDimensions.md),
      padding: const EdgeInsets.all(AppDimensions.md),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppDimensions.radiusLg),
        border: Border.all(color: AppColors.neutral200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: AppColors.primaryLight,
                child: Text(
                  initial,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: AppDimensions.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      style: AppTextStyles.titleSmall.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 2,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: List.generate(
                            5,
                            (i) => Icon(
                              i < item.rating
                                  ? Icons.star_rounded
                                  : Icons.star_border_rounded,
                              size: 14,
                              color: const Color(0xFFF59E0B),
                            ),
                          ),
                        ),
                        Text(
                          _formatDate(item.createdAt),
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.neutral700,
                          ),
                        ),
                        if (item.isEdited)
                          Text(
                            '(${context.l10n.uiEdited})',
                            style: AppTextStyles.caption.copyWith(
                              color: AppColors.neutral700,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (item.routeName != null || item.tripDate != null) ...[
            const SizedBox(height: AppDimensions.xs),
            Wrap(
              spacing: 8,
              runSpacing: 2,
              children: [
                if (item.routeName != null && item.routeName!.trim().isNotEmpty)
                  Text(
                    item.routeName!,
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.neutral600,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                if (item.tripDate != null && item.tripDate!.trim().isNotEmpty)
                  Text(
                    '${_formatDate(item.tripDate!)}${(item.tripTime ?? '').isNotEmpty ? ' • ${item.tripTime}' : ''}',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.neutral500,
                    ),
                  ),
              ],
            ),
          ],
          if (item.hasComment) ...[
            const SizedBox(height: AppDimensions.sm),
            Text(
              item.comment,
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.neutral800,
              ),
            ),
          ],
          if (item.hasReply) ...[
            const SizedBox(height: AppDimensions.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppDimensions.sm),
              decoration: BoxDecoration(
                color: AppColors.neutral100,
                borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
                border: Border.all(color: AppColors.neutral200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    children: [
                      Text(
                        context.l10n.uiOperatorReply(
                          (item.responderName ?? '').isNotEmpty
                              ? item.responderName!
                              : widget.operatorName,
                        ),
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if ((item.replyCreatedAt ?? '').isNotEmpty)
                        Text(
                          _formatDate(item.replyCreatedAt!),
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.neutral700,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item.replyContent!,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.neutral800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
