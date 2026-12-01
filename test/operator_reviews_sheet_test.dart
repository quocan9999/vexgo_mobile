import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vexgo_app/core/network/api_client.dart';
import 'package:vexgo_app/core/widgets/operator_reviews_sheet.dart';
import 'package:vexgo_app/data/datasources/remote/review_remote_data_source.dart';
import 'package:vexgo_app/data/models/review_model.dart';
import 'package:vexgo_app/data/models/trip_model.dart';
import 'package:vexgo_app/features/user/search_trips/presentation/widgets/trip_card.dart';
import 'package:vexgo_app/l10n/app_localizations.dart';

class _FakePublicReviewDataSource extends ReviewRemoteDataSource {
  OperatorReviewsSummary? nextCompanySummary;
  Object? error;
  int companyCalls = 0;
  int? lastCompanyId;

  _FakePublicReviewDataSource({
    this.nextCompanySummary,
    this.error,
  });

  @override
  Future<ReviewModel> createReview({
    required int tripId,
    required int rating,
    String? comment,
  }) => throw UnsupportedError('Not used');

  @override
  Future<OperatorReviewsSummary> getBusCompanyReviews(int busCompanyId) async {
    companyCalls++;
    lastCompanyId = busCompanyId;
    if (error != null) throw error!;
    return nextCompanySummary!;
  }
}

Widget _host(
  Widget child, {
  Locale locale = const Locale('vi'),
  ReviewRemoteDataSource? reviewDataSource,
  Size? mediaSize,
  double textScale = 1.0,
}) {
  Widget wrapped = MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: Scaffold(body: child),
  );
  if (mediaSize != null || textScale != 1.0) {
    wrapped = MediaQuery(
      data: MediaQueryData(
        size: mediaSize ?? const Size(390, 844),
        textScaler: TextScaler.linear(textScale),
      ),
      child: wrapped,
    );
  }
  if (reviewDataSource != null) {
    return RepositoryProvider<ReviewRemoteDataSource>.value(
      value: reviewDataSource,
      child: wrapped,
    );
  }
  return wrapped;
}

void main() {
  group('ReviewRemoteDataSource public operator & trip reviews', () {
    test('getBusCompanyReviews parses summary, items and reply', () async {
      late Uri requestedUri;
      final client = ApiClient(
        httpClient: MockClient((req) async {
          requestedUri = req.url;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'data': {
                  'busCompanyId': 7,
                  'rating': 4.5,
                  'reviewsCount': 2,
                  'reviews': [
                    {
                      'id': 101,
                      'rating': 5,
                      'comment': 'Xe chạy rất êm và đúng giờ.',
                      'customerName': 'Nguyễn Văn A',
                      'createdAt': '2026-11-25T10:00:00.000Z',
                      'isEdited': true,
                      'tripDate': '2026-11-24',
                      'tripTime': '08:30',
                      'tripCode': 'CX-101',
                      'routeName': 'TP.HCM - Đà Lạt',
                      'reply': {
                        'content': 'Cảm ơn quý khách đã đồng hành.',
                        'createdAt': '2026-11-25T12:00:00.000Z',
                        'responderName': 'Phương Trang',
                      },
                    },
                    {
                      'id': 102,
                      'rating': 4,
                      'comment': '',
                      'customerName': 'Trần Thị B',
                      'createdAt': '2026-11-23T09:00:00.000Z',
                      'isEdited': false,
                      'reply': null,
                    },
                  ],
                },
              }),
            ),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );

      final ds = ReviewRemoteDataSourceImpl(client: client);
      final summary = await ds.getBusCompanyReviews(7);

      expect(requestedUri.path, endsWith('/reviews/bus-companies/7'));
      expect(summary.busCompanyId, 7);
      expect(summary.rating, 4.5);
      expect(summary.reviewsCount, 2);
      expect(summary.reviews.length, 2);
      expect(summary.reviews.first.customerName, 'Nguyễn Văn A');
      expect(summary.reviews.first.isEdited, isTrue);
      expect(summary.reviews.first.routeName, 'TP.HCM - Đà Lạt');
      expect(summary.reviews.first.replyContent, 'Cảm ơn quý khách đã đồng hành.');
      expect(summary.reviews.first.responderName, 'Phương Trang');
      expect(summary.reviews.last.hasComment, isFalse);
    });

    test('getTripReviews hits /reviews/trips/:id', () async {
      late Uri requestedUri;
      final client = ApiClient(
        httpClient: MockClient((req) async {
          requestedUri = req.url;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'data': {
                  'tripId': 15,
                  'rating': 5.0,
                  'reviewsCount': 1,
                  'reviews': [
                    {
                      'id': 201,
                      'rating': 5,
                      'comment': 'Tài xế thân thiện.',
                      'customerName': 'Lê Văn C',
                      'createdAt': '2026-11-26T07:00:00.000Z',
                    },
                  ],
                },
              }),
            ),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );

      final ds = ReviewRemoteDataSourceImpl(client: client);
      final summary = await ds.getTripReviews(15);

      expect(requestedUri.path, endsWith('/reviews/trips/15'));
      expect(summary.tripId, 15);
      expect(summary.reviews.single.comment, 'Tài xế thân thiện.');
    });
  });

  group('OperatorReviewsSheet widget', () {
    final sampleSummary = OperatorReviewsSummary(
      busCompanyId: 7,
      rating: 4.3,
      reviewsCount: 3,
      reviews: [
        const BusCompanyReviewItem(
          id: 1,
          rating: 5,
          comment: 'Rất hài lòng với chất lượng xe.',
          customerName: 'Nguyễn Minh',
          createdAt: '2026-11-26T10:00:00.000Z',
          isEdited: true,
          routeName: 'TP.HCM - Đà Lạt',
          tripDate: '2026-11-25',
          tripTime: '07:00',
          replyContent: 'Nhà xe xin cảm ơn bạn!',
          responderName: 'Phương Trang',
          replyCreatedAt: '2026-11-26T12:00:00.000Z',
        ),
        const BusCompanyReviewItem(
          id: 2,
          rating: 4,
          comment: '',
          customerName: 'Trần Lan',
          createdAt: '2026-11-24T10:00:00.000Z',
        ),
        const BusCompanyReviewItem(
          id: 3,
          rating: 2,
          comment: 'Xe xuất phát hơi trễ 15 phút.',
          customerName: 'Phạm Huy',
          createdAt: '2026-11-22T10:00:00.000Z',
        ),
      ],
    );

    testWidgets('renders summary, reply, star & comment filters', (tester) async {
      final ds = _FakePublicReviewDataSource(nextCompanySummary: sampleSummary);

      await tester.pumpWidget(
        _host(
          OperatorReviewsSheet(
            busCompanyId: 7,
            operatorName: 'Nhà xe Phương Trang',
            dataSource: ds,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('4.3'), findsOneWidget);
      expect(find.text('3 đánh giá'), findsOneWidget);
      expect(find.text('Rất hài lòng với chất lượng xe.'), findsOneWidget);
      expect(find.text('Nhà xe xin cảm ơn bạn!'), findsOneWidget);

      // Lọc 1-2 sao
      await tester.tap(find.byKey(const ValueKey('review-filter-low')));
      await tester.pumpAndSettle();
      expect(find.text('Xe xuất phát hơi trễ 15 phút.'), findsOneWidget);
      expect(find.text('Rất hài lòng với chất lượng xe.'), findsNothing);

      // Bỏ lọc sao, bật "Có bình luận"
      await tester.tap(find.byKey(const ValueKey('review-filter-low')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('review-filter-comment')));
      await tester.pumpAndSettle();
      expect(find.text('Rất hài lòng với chất lượng xe.'), findsOneWidget);
      expect(find.text('Trần Lan'), findsNothing);
    });

    testWidgets('handles error state and retry', (tester) async {
      final ds = _FakePublicReviewDataSource(
        error: Exception('Network error'),
      );

      await tester.pumpWidget(
        _host(
          OperatorReviewsSheet(
            busCompanyId: 7,
            operatorName: 'Nhà xe Phương Trang',
            dataSource: ds,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Không thể tải danh sách đánh giá.'), findsOneWidget);
      ds.error = null;
      ds.nextCompanySummary = sampleSummary;

      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Rất hài lòng với chất lượng xe.'), findsOneWidget);
    });

    testWidgets('renders cleanly in English on 320dp at 2.0x text scale', (
      tester,
    ) async {
      final ds = _FakePublicReviewDataSource(nextCompanySummary: sampleSummary);

      await tester.pumpWidget(
        _host(
          OperatorReviewsSheet(
            busCompanyId: 7,
            operatorName: 'Phuong Trang Bus Lines',
            routeLabel: 'Ho Chi Minh City - Da Lat',
            dataSource: ds,
          ),
          locale: const Locale('en'),
          mediaSize: const Size(320, 640),
          textScale: 2.0,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Operator reviews'), findsOneWidget);
      expect(find.text('3 reviews'), findsOneWidget);
    });

    testWidgets('tapping RatingBadge on TripCard opens OperatorReviewsSheet', (
      tester,
    ) async {
      final ds = _FakePublicReviewDataSource(nextCompanySummary: sampleSummary);
      const trip = TripModel(
        id: '10',
        operatorId: '7',
        operatorName: 'Nhà xe Phương Trang',
        vehicleType: 'Limousine 34 giường',
        fromCityId: '1',
        fromCityName: 'TP.HCM',
        toCityId: '2',
        toCityName: 'Đà Lạt',
        departureTime: '07:00',
        arrivalTime: '14:00',
        duration: '7 giờ',
        pickupPoint: 'Bến xe Miền Tây',
        pickupAddress: '395 Kinh Dương Vương',
        dropoffPoint: 'Bến xe Đà Lạt',
        dropoffAddress: '01 Tô Hiến Thành',
        originalPrice: 300000,
        discountPrice: 280000,
        availableSeats: 12,
        totalSeats: 34,
        seatLayoutType: '34_G',
        rating: 4.3,
        reviewCount: 3,
      );

      await tester.pumpWidget(
        _host(
          TripCard(trip: trip, onSelect: (_) {}),
          reviewDataSource: ds,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('4.3'));
      await tester.pumpAndSettle();

      expect(ds.companyCalls, 1);
      expect(ds.lastCompanyId, 7);
      expect(find.text('Đánh giá nhà xe'), findsOneWidget);
      expect(find.text('Rất hài lòng với chất lượng xe.'), findsOneWidget);
    });
  });
}
