import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/core/network/api_config.dart';
import 'package:vexgo_app/data/datasources/remote/review_remote_data_source.dart';
import 'package:vexgo_app/data/datasources/remote/ticket_remote_data_source.dart';
import 'package:vexgo_app/data/models/review_model.dart';
import 'package:vexgo_app/data/models/ticket_model.dart';
import 'package:vexgo_app/data/repositories/booking_repository.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/my_tickets_bloc.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/my_tickets_event.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/my_tickets_state.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/ticket_read_cubit.dart';
import 'package:vexgo_app/features/user/my_bookings/presentation/widgets/guest_cancel_ticket_sheet.dart';
import 'package:vexgo_app/features/user/my_bookings/presentation/widgets/review_bottom_sheet.dart';
import 'package:vexgo_app/l10n/app_localizations.dart';
import 'package:vexgo_app/l10n/app_localizations_en.dart';
import 'package:vexgo_app/l10n/app_localizations_vi.dart';

class _FakeTicketRemoteDataSource implements TicketRemoteDataSource {
  TicketModel? ticket;

  @override
  Future<List<TicketModel>> getCustomerTickets({
    int page = 1,
    int pageSize = 20,
    String? status,
  }) async => ticket == null ? const [] : [ticket!];

  @override
  Future<TicketModel> getCustomerTicketById(dynamic ticketId) async => ticket!;

  @override
  Future<TicketModel> lookupTicket({
    required String ticketCode,
    required String phoneNumber,
  }) async => ticket!;

  @override
  Future<Map<String, dynamic>> cancelTicket({
    required String ticketCode,
    required String phoneNumber,
    String? reason,
    required double expectedCancelFeeRate,
    List<String>? ticketCodes,
    List<int>? cargoItemIds,
  }) async => {
    'ticketId': int.tryParse(ticket?.id ?? '100') ?? 100,
    'ticketCode': ticketCode,
    'status': 'HUY',
    'refundAmount': 240000,
  };
}

class _FakeReviewRemoteDataSource extends ReviewRemoteDataSource {
  List<ReviewModel> myReviews;
  _FakeReviewRemoteDataSource([this.myReviews = const []]);

  @override
  Future<List<ReviewModel>> getMyReviews() async => myReviews;

  @override
  Future<ReviewModel> createReview({
    required int tripId,
    required int rating,
    String? comment,
  }) async => ReviewModel(
    reviewId: 99,
    tripId: tripId,
    rating: rating,
    comment: comment ?? '',
    isEditable: true,
    createdAt: '2026-10-09T00:00:00.000Z',
  );
}

TicketModel _fallbackTicket({
  String id = '401',
  String ticketCode = 'VXG-401',
  String tripId = '40',
  required DateTime departure,
  TicketStatus status = TicketStatus.upcoming,
  String rawStatus = 'DA_DAT',
  CancellationQuote? cancellation,
  ReviewModel? review,
}) {
  String two(int n) => n.toString().padLeft(2, '0');
  return TicketModel(
    id: id,
    ticketCode: ticketCode,
    status: status,
    rawStatus: rawStatus,
    bookingDate: '09/10/2026 10:00',
    trip: TicketTripSummary(
      id: tripId,
      operatorName: 'VexGo Express',
      vehicleType: 'Limousine',
      departureTime: '${two(departure.hour)}:${two(departure.minute)}',
      departureDate:
          '${two(departure.day)}/${two(departure.month)}/${departure.year}',
      arrivalTime: '23:00',
      arrivalDate:
          '${two(departure.day)}/${two(departure.month)}/${departure.year}',
      fromCity: 'Ho Chi Minh City',
      toCity: 'Da Lat',
      pickupPoint: 'Mien Dong',
      pickupAddress: 'Binh Thanh',
      dropoffPoint: 'Da Lat',
      dropoffAddress: 'To Hien Thanh',
    ),
    seats: const ['A01'],
    totalAmount: 300000,
    discountAmount: 0,
    finalAmount: 300000,
    paymentMethod: 'MoMo',
    passenger: const PassengerInfo(
      fullName: 'Nguyen Van An',
      phone: '0901234567',
      email: 'an@gmail.com',
    ),
    cancellation: cancellation,
    review: review,
  );
}

Widget _wrapWithLocale(Locale locale, Widget child) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeTicketRemoteDataSource remoteTickets;
  late HybridBookingRepository repository;
  late bool previousDemoMode;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    previousDemoMode = ApiConfig.isDemoMode;
    ApiConfig.isDemoMode = false;
    LocaleController.instance.resetForTesting();
    remoteTickets = _FakeTicketRemoteDataSource();
    repository = HybridBookingRepository(
      remoteTicketDataSource: remoteTickets,
      mockFallback: MockBookingRepository(),
    );
  });

  tearDown(() {
    ApiConfig.isDemoMode = previousDemoMode;
    LocaleController.instance.resetForTesting();
  });

  group('P2-08 2.5h fallback cancellation policy', () {
    test(
      'TicketModel fallback uses 2.5h cutoff and 20%/10% fee tiers',
      () {
        final now = DateTime.now();

        final underCutoff = _fallbackTicket(
          departure: now.add(const Duration(minutes: 148)),
        );
        expect(underCutoff.canCancel, isFalse);
        expect(underCutoff.cancelFeeRate, 0.0);

        final atCutoff = _fallbackTicket(
          departure: now.add(const Duration(minutes: 152)),
        );
        expect(atCutoff.canCancel, isTrue);
        expect(atCutoff.cancelFeeRate, 0.2);

        final fourHours = _fallbackTicket(
          departure: now.add(const Duration(hours: 4)),
        );
        expect(fourHours.canCancel, isTrue);
        expect(fourHours.cancelFeeRate, 0.2);

        final over24Hours = _fallbackTicket(
          departure: now.add(const Duration(hours: 25)),
        );
        expect(over24Hours.canCancel, isTrue);
        expect(over24Hours.cancelFeeRate, 0.1);

        final overriddenByQuote = _fallbackTicket(
          departure: now.add(const Duration(hours: 48)),
          cancellation: const CancellationQuote(
            eligible: false,
            reason: 'ACTIVE_SHIPMENT',
            cancelFeeRate: 0,
            cancelFee: 0,
            refundAmount: 0,
          ),
        );
        expect(overriddenByQuote.canCancel, isFalse);
      },
    );

    test(
      'MyTicketsBloc demo/fallback allows 4h departure and blocks < 2.5h with 2h30m message in VI and EN',
      () async {
        ApiConfig.isDemoMode = true;
        final now = DateTime.now();
        final blockedTicket = _fallbackTicket(
          id: '410',
          ticketCode: 'VXG-410',
          departure: now.add(const Duration(minutes: 120)),
        );
        final allowedTicket = _fallbackTicket(
          id: '411',
          ticketCode: 'VXG-411',
          departure: now.add(const Duration(hours: 4)),
        );
        remoteTickets.ticket = allowedTicket;

        final bloc = MyTicketsBloc(bookingRepository: repository);
        addTearDown(bloc.close);

        bloc.add(AddNewTicketEvent(blockedTicket));
        bloc.add(AddNewTicketEvent(allowedTicket));
        await bloc.stream.firstWhere((s) => s.tickets.length == 2);

        // VI rejected < 2.5h
        bloc.add(
          const CancelTicketEvent(
            ticketId: '410',
            reason: 'Bận đột xuất',
            refundAmount: 0,
          ),
        );
        await expectLater(
          bloc.stream,
          emitsThrough(
            predicate<MyTicketsState>(
              (s) =>
                  s.errorMessage ==
                  AppLocalizationsVi()
                      .uiCancellationUnavailableWithin2Hours30Minutes,
            ),
          ),
        );

        // EN rejected < 2.5h
        await LocaleController.instance.select('en');
        bloc.add(
          const CancelTicketEvent(
            ticketId: '410',
            reason: 'Change of plans',
            refundAmount: 0,
          ),
        );
        await expectLater(
          bloc.stream,
          emitsThrough(
            predicate<MyTicketsState>(
              (s) =>
                  s.errorMessage ==
                  AppLocalizationsEn()
                      .uiCancellationUnavailableWithin2Hours30Minutes,
            ),
          ),
        );

        // 4h ticket succeeds (would previously have been blocked under 12h)
        bloc.add(
          const CancelTicketEvent(
            ticketId: '411',
            reason: 'Change of plans',
            refundAmount: 240000,
          ),
        );
        await expectLater(
          bloc.stream,
          emitsThrough(
            predicate<MyTicketsState>(
              (s) =>
                  s.selectedTab == TicketStatus.cancelled &&
                  s.cancelledTickets.any((t) => t.id == '411'),
            ),
          ),
        );
      },
    );
  });

  group('P2-14 my_bookings remaining l10n in VI and EN', () {
    testWidgets(
      'GuestCancelTicketSheet formats cancellation fee label using context.l10n in VI and EN',
      (tester) async {
        final ticket = _fallbackTicket(
          id: '501',
          ticketCode: 'VXG-501',
          departure: DateTime.now().add(const Duration(hours: 6)),
          cancellation: const CancellationQuote(
            eligible: true,
            cancelFeeRate: 0.2,
            cancelFee: 60000,
            refundAmount: 240000,
          ),
        );
        remoteTickets.ticket = ticket;

        final owner = MyTicketsBloc(
          bookingRepository: repository,
          authenticated: false,
        )..setSession(null);
        final reader = TicketReadCubit(owner: owner);
        addTearDown(() async {
          await reader.close();
          await owner.close();
        });
        await reader.lookup(ticketCode: 'VXG-501', phoneNumber: '0901234567');

        await tester.pumpWidget(
          _wrapWithLocale(
            const Locale('vi'),
            GuestCancelTicketSheet(reader: reader),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Phí hủy (20%):'), findsOneWidget);

        await tester.runAsync(() => LocaleController.instance.select('en'));
        await tester.pumpWidget(
          _wrapWithLocale(
            const Locale('en'),
            GuestCancelTicketSheet(reader: reader),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Cancellation fee (20%):'), findsOneWidget);
        expect(find.textContaining('Phí hủy'), findsNothing);
      },
    );

    testWidgets(
      'ReviewBottomSheet localizes rating summary and star tooltips in VI and EN',
      (tester) async {
        final review = const ReviewModel(
          reviewId: 12,
          tripId: 40,
          rating: 4,
          comment: 'Clean bus',
          isEditable: false,
          createdAt: '2026-10-09T00:00:00.000Z',
        );
        final reviewedTicket = _fallbackTicket(
          id: '601',
          ticketCode: 'VXG-601',
          tripId: '40',
          departure: DateTime.now().subtract(const Duration(days: 1)),
          status: TicketStatus.completed,
          rawStatus: 'HOAN_THANH',
          review: review,
        );
        final unreviewedTicket = _fallbackTicket(
          id: '602',
          ticketCode: 'VXG-602',
          tripId: '41',
          departure: DateTime.now().subtract(const Duration(days: 1)),
          status: TicketStatus.completed,
          rawStatus: 'HOAN_THANH',
        );

        final bloc = MyTicketsBloc(
          bookingRepository: repository,
          reviewRemoteDataSource: _FakeReviewRemoteDataSource([review]),
        );
        addTearDown(bloc.close);
        bloc.add(AddNewTicketEvent(reviewedTicket));
        bloc.add(AddNewTicketEvent(unreviewedTicket));
        await bloc.stream.firstWhere((s) => s.tickets.length == 2);

        // Reviewed state in VI & EN
        await tester.pumpWidget(
          _wrapWithLocale(
            const Locale('vi'),
            ReviewBottomSheet(ticket: reviewedTicket, bloc: bloc),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('4/5 sao'), findsOneWidget);

        await tester.pumpWidget(
          _wrapWithLocale(
            const Locale('en'),
            ReviewBottomSheet(ticket: reviewedTicket, bloc: bloc),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('4/5 stars'), findsOneWidget);
        expect(find.textContaining('sao'), findsNothing);

        // Unreviewed star tooltips in VI & EN
        await tester.pumpWidget(
          _wrapWithLocale(
            const Locale('vi'),
            ReviewBottomSheet(ticket: unreviewedTicket, bloc: bloc),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byTooltip('1 sao'), findsOneWidget);
        expect(find.byTooltip('5 sao'), findsOneWidget);

        await tester.pumpWidget(
          _wrapWithLocale(
            const Locale('en'),
            ReviewBottomSheet(ticket: unreviewedTicket, bloc: bloc),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byTooltip('1 star'), findsOneWidget);
        expect(find.byTooltip('2 stars'), findsOneWidget);
        expect(find.byTooltip('5 stars'), findsOneWidget);
      },
    );
  });
}
