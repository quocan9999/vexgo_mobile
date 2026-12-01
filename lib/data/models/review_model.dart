import 'package:equatable/equatable.dart';

class ReviewModel extends Equatable {
  final int? reviewId, tripId;
  final bool? isEditable;
  final bool isEdited;
  final String? replyContent, responderName, replyCreatedAt;
  final int rating; // 1 to 5
  final String comment;
  final List<String>
  tags; // ['Đúng giờ', 'Xe sạch sẽ', 'Lái xe an toàn', 'Nhân viên nhiệt tình']
  final String createdAt;

  const ReviewModel({
    required this.rating,
    this.reviewId,
    this.tripId,
    this.isEditable,
    this.isEdited = false,
    this.replyContent,
    this.responderName,
    this.replyCreatedAt,
    required this.comment,
    this.tags = const [],
    required this.createdAt,
  });

  factory ReviewModel.fromJson(Map<String, dynamic> json) {
    return ReviewModel(
      reviewId: (json['reviewId'] ?? json['id']) as int?,
      tripId: json['tripId'] as int?,
      isEditable: json['isEditable'] as bool?,
      isEdited: json['isEdited'] == true,
      replyContent: (json['reply'] as Map?)?['content'] as String?,
      responderName: (json['reply'] as Map?)?['responderName'] as String?,
      replyCreatedAt: (json['reply'] as Map?)?['createdAt'] as String?,
      rating: json['rating'] as int? ?? 5,
      comment: json['comment'] as String? ?? '',
      tags:
          (json['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
          [],
      createdAt: json['createdAt'] as String? ?? '',
    );
  }

  factory ReviewModel.fromServerJson(
    Map<String, dynamic> json, {
    required int tripId,
  }) {
    final rating = json['rating'];
    final createdAt = json['createdAt'];
    if (tripId <= 0 ||
        json['tripId'] != tripId ||
        (json['reviewId'] ?? json['id']) is! int ||
        ((json['reviewId'] ?? json['id']) as int) <= 0 ||
        rating is! int ||
        rating < 1 ||
        rating > 5 ||
        (json['comment'] != null && json['comment'] is! String) ||
        createdAt is! String ||
        DateTime.tryParse(createdAt) == null) {
      throw const FormatException('Máy chủ chưa xác nhận đánh giá hợp lệ.');
    }
    final reply = json['reply'];
    if ((json['isEditable'] != null && json['isEditable'] is! bool) ||
        (json['isEdited'] != null && json['isEdited'] is! bool) ||
        (reply != null &&
            (reply is! Map ||
                reply['content'] is! String ||
                (reply['content'] as String).trim().isEmpty ||
                (reply['responderName'] != null &&
                    reply['responderName'] is! String) ||
                (reply['createdAt'] != null &&
                    (reply['createdAt'] is! String ||
                        DateTime.tryParse(reply['createdAt']) == null))))) {
      throw const FormatException('Dữ liệu đánh giá/phản hồi chưa hợp lệ.');
    }
    return ReviewModel(
      reviewId: (json['reviewId'] ?? json['id']) as int,
      tripId: tripId,
      rating: rating,
      comment: json['comment'] as String? ?? '',
      createdAt: createdAt,
      isEditable: json['isEditable'] as bool?,
      isEdited: json['isEdited'] == true,
      replyContent: reply?['content'] as String?,
      responderName: reply?['responderName'] as String?,
      replyCreatedAt: reply?['createdAt'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    if (reviewId != null) 'reviewId': reviewId,
    if (tripId != null) 'tripId': tripId,
    if (isEditable != null) 'isEditable': isEditable,
    'isEdited': isEdited,
    if (replyContent != null)
      'reply': {
        'content': replyContent,
        'responderName': responderName,
        'createdAt': replyCreatedAt,
      },
    'rating': rating,
    'comment': comment,
    'tags': tags,
    'createdAt': createdAt,
  };

  @override
  List<Object?> get props => [
    reviewId,
    tripId,
    rating,
    comment,
    tags,
    createdAt,
    isEditable,
    isEdited,
    replyContent,
    responderName,
    replyCreatedAt,
  ];
}

class BusCompanyReviewItem extends Equatable {
  final int id;
  final int rating;
  final String comment;
  final String customerName;
  final String createdAt;
  final bool isEdited;
  final String? tripDate;
  final String? tripTime;
  final String? tripCode;
  final String? routeName;
  final String? replyContent;
  final String? responderName;
  final String? replyCreatedAt;

  const BusCompanyReviewItem({
    required this.id,
    required this.rating,
    required this.comment,
    required this.customerName,
    required this.createdAt,
    this.isEdited = false,
    this.tripDate,
    this.tripTime,
    this.tripCode,
    this.routeName,
    this.replyContent,
    this.responderName,
    this.replyCreatedAt,
  });

  bool get hasComment => comment.trim().isNotEmpty;
  bool get hasReply => (replyContent ?? '').trim().isNotEmpty;

  factory BusCompanyReviewItem.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'] ?? json['reviewId'];
    final id = rawId is num ? rawId.toInt() : int.tryParse('$rawId') ?? 0;
    final rawRating = json['rating'];
    final rating = rawRating is num
        ? rawRating.toInt()
        : int.tryParse('$rawRating') ?? 0;
    final createdAt = json['createdAt'] as String? ?? '';
    if (id <= 0 ||
        rating < 1 ||
        rating > 5 ||
        createdAt.isEmpty ||
        DateTime.tryParse(createdAt) == null) {
      throw const FormatException('Dữ liệu đánh giá nhà xe không hợp lệ.');
    }
    final reply = json['reply'];
    if (reply != null && reply is! Map) {
      throw const FormatException('Dữ liệu phản hồi nhà xe không hợp lệ.');
    }
    final replyMap = reply is Map ? reply : null;

    return BusCompanyReviewItem(
      id: id,
      rating: rating,
      comment: (json['comment'] as String? ?? '').trim(),
      customerName: (json['customerName'] as String? ?? '').trim(),
      createdAt: createdAt,
      isEdited: json['isEdited'] == true,
      tripDate: json['tripDate'] as String?,
      tripTime: json['tripTime'] as String?,
      tripCode: json['tripCode'] as String?,
      routeName: json['routeName'] as String?,
      replyContent: (replyMap?['content'] as String?)?.trim(),
      responderName: (replyMap?['responderName'] as String?)?.trim(),
      replyCreatedAt: replyMap?['createdAt'] as String?,
    );
  }

  @override
  List<Object?> get props => [
    id,
    rating,
    comment,
    customerName,
    createdAt,
    isEdited,
    tripDate,
    tripTime,
    tripCode,
    routeName,
    replyContent,
    responderName,
    replyCreatedAt,
  ];
}

class OperatorReviewsSummary extends Equatable {
  final int? busCompanyId;
  final int? tripId;
  final double? rating;
  final int reviewsCount;
  final List<BusCompanyReviewItem> reviews;

  const OperatorReviewsSummary({
    this.busCompanyId,
    this.tripId,
    required this.rating,
    required this.reviewsCount,
    required this.reviews,
  });

  factory OperatorReviewsSummary.fromJson(Map<String, dynamic> json) {
    final rawList = json['reviews'];
    if (rawList is! List) {
      throw const FormatException('Danh sách đánh giá nhà xe chưa hợp lệ.');
    }
    final parsed = <BusCompanyReviewItem>[];
    for (final item in rawList) {
      if (item is Map<String, dynamic>) {
        parsed.add(BusCompanyReviewItem.fromJson(item));
      } else if (item is Map) {
        parsed.add(
          BusCompanyReviewItem.fromJson(Map<String, dynamic>.from(item)),
        );
      } else {
        throw const FormatException('Phần tử đánh giá nhà xe chưa hợp lệ.');
      }
    }
    final rawRating = json['rating'];
    final rating = rawRating is num ? rawRating.toDouble() : null;
    final rawCount = json['reviewsCount'];
    final count = rawCount is num ? rawCount.toInt() : parsed.length;
    final rawCompanyId = json['busCompanyId'];
    final rawTripId = json['tripId'];

    return OperatorReviewsSummary(
      busCompanyId: rawCompanyId is num ? rawCompanyId.toInt() : null,
      tripId: rawTripId is num ? rawTripId.toInt() : null,
      rating: rating,
      reviewsCount: count < parsed.length ? parsed.length : count,
      reviews: List.unmodifiable(parsed),
    );
  }

  @override
  List<Object?> get props => [
    busCompanyId,
    tripId,
    rating,
    reviewsCount,
    reviews,
  ];
}
