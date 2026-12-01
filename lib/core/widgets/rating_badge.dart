import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../constants/app_dimensions.dart';
import '../constants/app_text_styles.dart';

class RatingBadge extends StatelessWidget {
  final double rating;
  final int? reviewCount;
  final bool showReviewCount;
  final VoidCallback? onTap;
  final bool showChevron;

  const RatingBadge({
    super.key,
    required this.rating,
    this.reviewCount,
    this.showReviewCount = true,
    this.onTap,
    this.showChevron = false,
  });

  String _formatCount(int count) {
    if (count >= 1000) {
      final k = count / 1000;
      return '(${k.toStringAsFixed(1)}k)';
    }
    return '($count)';
  }

  @override
  Widget build(BuildContext context) {
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.sm,
            vertical: 2.0,
          ),
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.star_rounded,
                size: 14,
                color: Color(0xFFFFD700),
              ),
              const SizedBox(width: 3),
              Text(
                rating.toStringAsFixed(1),
                style: AppTextStyles.caption.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
        if (showReviewCount && reviewCount != null) ...[
          const SizedBox(width: AppDimensions.xs),
          Flexible(
            child: Text(
              _formatCount(reviewCount!),
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.neutral500,
                fontSize: 12,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
        if (showChevron) ...[
          const SizedBox(width: 2),
          const Icon(
            Icons.chevron_right_rounded,
            size: 16,
            color: AppColors.primary,
          ),
        ],
      ],
    );

    if (onTap == null) return content;

    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
            child: content,
          ),
        ),
      ),
    );
  }
}
