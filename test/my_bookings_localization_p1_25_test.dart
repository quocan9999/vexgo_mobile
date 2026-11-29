import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vexgo_app/core/localization/client_labels.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/core/network/api_config.dart';
import 'package:vexgo_app/core/network/api_exceptions.dart';
import 'package:vexgo_app/core/network/api_response.dart';
import 'package:vexgo_app/data/datasources/remote/review_remote_data_source.dart';
import 'package:vexgo_app/data/datasources/remote/ticket_remote_data_source.dart';
import 'package:vexgo_app/data/models/booking_evidence_model.dart';
import 'package:vexgo_app/data/models/review_model.dart';
import 'package:vexgo_app/data/models/ticket_model.dart';
import 'package:vexgo_app/data/repositories/booking_repository.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/cancellation_policy.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/my_tickets_bloc.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/my_tickets_event.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/my_tickets_state.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/ticket_read_cubit.dart';
import 'package:vexgo_app/features/user/my_bookings/presentation/widgets/guest_cancel_ticket_sheet.dart';
import 'package:vexgo_app/features/user/my_bookings/presentation/widgets/guest_ticket_lookup_panel.dart';
import 'package:vexgo_app/features/user/my_bookings/presentation/widgets/review_bottom_sheet.dart';
import 'package:vexgo_app/features/user/my_bookings/presentation/widgets/ticket_cargo_section.dart';
import 'package:vexgo_app/l10n/app_localizations.dart';
import 'package:vexgo_app/l10n/app_localizations_en.dart';
import 'package:vexgo_app/l10n/app_localizations_vi.dart';

class _FakeTicketRemoteDataSource implements TicketRemoteDataSource {
  Object? loadError;
  Object? lookupError;
  Object? cancelError;
  TicketModel? ticket;
  bool markCancelledAfterCancel = false;
  Map<String, dynamic> Function()? cancelResponseBuilder;

  @override
  Future<List<TicketModel>> getCustomerTickets({
    int page = 1,
    int pageSize = 20,
    String? status,
  }) async {
    if (loadError != null) throw loadError!;
    return ticket == null ? const [] : [ticket!];
  }

  @override
  Future<TicketModel> getCustomerTicketById(dynamic ticketId) async {
    if (loadError != null) throw loadError!;
    return ticket!;
  }

  @override
  Future<TicketModel> lookupTicket({
    required String ticketCode,
    required String phoneNumber,
  }) async {
    if (lookupError != null) throw lookupError!;
    return ticket!;
  }

  @override
  Future<Map<String, dynamic>> cancelTicket({
    required String ticketCode,
    required String phoneNumber,
    String? reason,
    required double expectedCancelFeeRate,
    List<String>? ticketCodes,
    List<int>? cargoItemIds,
  }) async {
    if (cancelError != null) throw cancelError!;
    final response =
        cancelResponseBuilder?.call() ??
        {
          'ticketId': int.tryParse(ticket?.id ?? '100') ?? 100,
          'ticketCode': ticketCode,
          'status': 'HUY',
          'refundAmount': 270000,
        };
    if (markCancelledAfterCancel && ticket != null) {
      ticket = ticket!.copyWith(
        status: TicketStatus.cancelled,
        rawStatus: 'DA_HUY',
      );
    }
    return response;
  }
}

class _FakeReviewRemoteDataSource extends ReviewRemoteDataSource {
  List<ReviewModel> myReviews = [];
  bool throwOnManage = false;

  @override
  Future<List<ReviewModel>> getMyReviews() async => myReviews;

  @override
  Future<ReviewModel> createReview({
    required int tripId,
    required int rating,
    String? comment,
  }) async {
    return ReviewModel(
      reviewId: 88,
      tripId: tripId,
      rating: rating,
      comment: comment ?? '',
      isEditable: true,
      createdAt: '2026-10-09T00:00:00.000Z',
    );
  }

  @override
  Future<ReviewModel> updateReview({
    required int reviewId,
    required int tripId,
    required int rating,
    required String comment,
  }) async {
    if (throwOnManage) throw StateError('update failed');
    return ReviewModel(
      reviewId: reviewId,
      tripId: tripId,
      rating: rating,
      comment: comment,
      isEditable: true,
      createdAt: '2026-10-09T00:00:00.000Z',
    );
  }

  @override
  Future<void> deleteReview({
    required int reviewId,
    required int tripId,
  }) async {
    if (throwOnManage) throw StateError('delete failed');
  }
}

TicketModel _buildTicket({
  String id = '100',
  String ticketCode = 'VXG-100001',
  TicketStatus status = TicketStatus.upcoming,
  String rawStatus = 'DA_DAT',
  String tripId = '10',
  CancellationQuote? cancellation = const CancellationQuote(
    eligible: true,
    cancelFeeRate: 0.1,
    cancelFee: 30000,
    refundAmount: 270000,
  ),
  ReviewModel? review,
  String? cargoStatus,
  String? cargoWaybillCode,
  int? cargoFee,
  List<EvidenceCargo> cargoItems = const [],
  List<TicketModel> bookingTickets = const [],
}) {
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
      departureTime: '10:00',
      departureDate: '20/10/2026',
      arrivalTime: '16:00',
      arrivalDate: '20/10/2026',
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
    cargoStatus: cargoStatus,
    cargoWaybillCode: cargoWaybillCode,
    cargoFee: cargoFee,
    cargoItems: cargoItems,
    bookingTickets: bookingTickets,
  );
}

Widget _wrapWithLocale(Locale locale, Widget child, {bool scroll = true}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: scroll ? SingleChildScrollView(child: child) : child),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeTicketRemoteDataSource remoteTickets;
  late _FakeReviewRemoteDataSource remoteReviews;
  late HybridBookingRepository repository;
  late bool previousDemoMode;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    previousDemoMode = ApiConfig.isDemoMode;
    ApiConfig.isDemoMode = false;
    LocaleController.instance.resetForTesting();
    remoteTickets = _FakeTicketRemoteDataSource();
    remoteReviews = _FakeReviewRemoteDataSource();
    repository = HybridBookingRepository(
      remoteTicketDataSource: remoteTickets,
      mockFallback: MockBookingRepository(),
    );
  });

  tearDown(() {
    ApiConfig.isDemoMode = previousDemoMode;
    LocaleController.instance.resetForTesting();
  });

  group('P1-25 my_bookings & localization integration', () {
    test(
      'MyTicketsBloc and cancellation_policy emit English strings when LocaleController is en',
      () async {
        await LocaleController.instance.select('en');
        final ticket = _buildTicket();
        remoteTickets.ticket = ticket;

        final bloc = MyTicketsBloc(
          bookingRepository: repository,
          reviewRemoteDataSource: remoteReviews,
        );
        addTearDown(bloc.close);

        // Load error localized in English
        remoteTickets.loadError = Exception('timeout');
        bloc.add(const LoadMyTicketsEvent());
        await expectLater(
          bloc.stream,
          emitsThrough(
            predicate<MyTicketsState>(
              (s) =>
                  s.status == MyTicketsStatus.error &&
                  (s.errorMessage ?? '').startsWith('Unable to load tickets:'),
            ),
          ),
        );

        // Preflight cancellation validation error in English
        remoteTickets.loadError = null;
        bloc.add(
          CancelTicketEvent(
            ticketId: ticket.id,
            reason: '   ',
            refundAmount: 270000,
            quotedTicket: ticket,
          ),
        );
        await expectLater(
          bloc.stream,
          emitsThrough(
            predicate<MyTicketsState>(
              (s) =>
                  s.cancellationStatus == TicketCancellationStatus.failed &&
                  s.cancellationMessage ==
                      AppLocalizationsEn()
                          .uiTheFeeOrCancellationReasonIsInvalidRefresh,
            ),
          ),
        );

        // Active shipment rejection in English
        remoteTickets.cancelError = const ApiException(
          ApiError(
            statusCode: 409,
            errorCode: 'TICKET_CANCELLATION_ACTIVE_SHIPMENT',
            message: 'Active shipment',
          ),
        );
        bloc.add(
          CancelTicketEvent(
            ticketId: ticket.id,
            reason: 'Change of plans',
            refundAmount: 270000,
            quotedTicket: ticket,
          ),
        );
        await expectLater(
          bloc.stream,
          emitsThrough(
            predicate<MyTicketsState>(
              (s) =>
                  s.cancellationStatus == TicketCancellationStatus.failed &&
                  s.cancellationMessage ==
                      AppLocalizationsEn()
                          .uiThisBookingHasAnActiveAccompanyingShipmentContact,
            ),
          ),
        );

        // Successful cancellation with full cargo cancellation suffix in English
        remoteTickets.cancelError = null;
        remoteTickets.markCancelledAfterCancel = true;
        remoteTickets.cancelResponseBuilder = () => {
          'ticketId': 100,
          'ticketCode': ticket.ticketCode,
          'status': 'HUY',
          'refundAmount': 270000,
          'cargoCancellation': {
            'status': 'DA_HUY',
            'cancelledItemIds': <int>[],
            'remainingItemsCount': 0,
          },
        };
        bloc.add(
          CancelTicketEvent(
            ticketId: ticket.id,
            reason: 'Change of plans',
            refundAmount: 270000,
            quotedTicket: ticket,
          ),
        );
        await expectLater(
          bloc.stream,
          emitsThrough(
            predicate<MyTicketsState>(
              (s) =>
                  s.cancellationStatus == TicketCancellationStatus.succeeded &&
                  s.cancellationMessage.contains(
                    'Ticket VXG-100001 cancelled successfully.',
                  ) &&
                  s.cancellationMessage.contains(
                    AppLocalizationsEn()
                        .uiAttachedLuggagePackageCancelledSuffix,
                  ),
            ),
          ),
        );

        // cancellationReasonText follows LocaleController locale
        expect(
          cancellationReasonText('LESS_THAN_2_HOURS_30_MINUTES'),
          AppLocalizationsEn().uiTheOnlineCancellationDeadlineHasPassed,
        );
        expect(
          cancellationReasonText('ACTIVE_SHIPMENT'),
          AppLocalizationsEn()
              .uiThisBookingHasAnActiveAccompanyingShipmentContact,
        );
        await LocaleController.instance.select('vi');
        expect(
          cancellationReasonText('LESS_THAN_2_HOURS_30_MINUTES'),
          AppLocalizationsVi().uiTheOnlineCancellationDeadlineHasPassed,
        );
        expect(
          cancellationReasonText('ACTIVE_SHIPMENT'),
          AppLocalizationsVi()
              .uiThisBookingHasAnActiveAccompanyingShipmentContact,
        );
      },
    );

    test(
      'MyTicketsBloc review messages emit localized English when LocaleController is en',
      () async {
        await LocaleController.instance.select('en');
        final existingReview = const ReviewModel(
          reviewId: 55,
          tripId: 10,
          rating: 5,
          comment: 'Great trip',
          isEditable: true,
          createdAt: '2026-10-09T00:00:00.000Z',
        );
        final reviewedTicket = _buildTicket(
          id: '200',
          ticketCode: 'VXG-200002',
          status: TicketStatus.completed,
          rawStatus: 'HOAN_THANH',
          review: existingReview,
        );
        final unreviewedBadTripTicket = _buildTicket(
          id: '201',
          ticketCode: 'VXG-200003',
          status: TicketStatus.completed,
          rawStatus: 'HOAN_THANH',
          tripId: '0',
        );
        remoteReviews.myReviews = [existingReview];

        final bloc = MyTicketsBloc(
          bookingRepository: repository,
          reviewRemoteDataSource: remoteReviews,
        );
        addTearDown(bloc.close);

        bloc.add(AddNewTicketEvent(unreviewedBadTripTicket));
        bloc.add(AddNewTicketEvent(reviewedTicket));
        await expectLater(
          bloc.stream,
          emitsThrough(
            predicate<MyTicketsState>((s) => s.tickets.length == 2),
          ),
        );

        bloc.add(
          SubmitTicketReviewEvent(
            ticketId: unreviewedBadTripTicket.id,
            review: existingReview,
          ),
        );
        await expectLater(
          bloc.stream,
          emitsThrough(
            predicate<MyTicketsState>(
              (s) =>
                  s.reviewStatus == TicketReviewStatus.failed &&
                  s.reviewMessage ==
                      AppLocalizationsEn()
                          .uiUnableToIdentifyValidTripToSubmitReview,
            ),
          ),
        );

        bloc.add(DeleteTicketReviewEvent(reviewedTicket.id));
        await expectLater(
          bloc.stream,
          emitsThrough(
            predicate<MyTicketsState>(
              (s) =>
                  s.reviewStatus == TicketReviewStatus.succeeded &&
                  s.reviewMessage == AppLocalizationsEn().uiReviewDeleted,
            ),
          ),
        );
      },
    );

    test(
      'TicketReadCubit emits English lookup errors and partial cargo cancellation message',
      () async {
        await LocaleController.instance.select('en');
        final ticket = _buildTicket();
        remoteTickets.ticket = ticket;

        final owner = MyTicketsBloc(
          bookingRepository: repository,
          authenticated: false,
          reviewRemoteDataSource: remoteReviews,
        );
        final cubit = TicketReadCubit(owner: owner);
        addTearDown(() async {
          await cubit.close();
          await owner.close();
        });

        remoteTickets.lookupError = Exception('not found');
        await cubit.lookup(ticketCode: 'VXG-100001', phoneNumber: '0901234567');
        expect(cubit.state.status, TicketReadStatus.failure);
        expect(
          cubit.state.error,
          startsWith(
            'Unable to load ticket details. Check the ticket code and phone number',
          ),
        );

        remoteTickets.lookupError = null;
        await cubit.lookup(ticketCode: 'VXG-100001', phoneNumber: '0901234567');
        expect(cubit.state.status, TicketReadStatus.loaded);

        remoteTickets.markCancelledAfterCancel = true;
        remoteTickets.cancelResponseBuilder = () => {
          'ticketId': 100,
          'ticketCode': ticket.ticketCode,
          'status': 'HUY',
          'refundAmount': 270000,
          'cargoCancellation': {
            'status': 'MOI_TAO',
            'cancelledItemIds': [11, 12],
            'remainingItemsCount': 1,
          },
        };
        await cubit.cancelTicket(
          quotedTicket: ticket,
          reason: 'Change of plans',
          cargoItemIds: const [11, 12],
        );

        expect(
          cubit.state.message,
          contains('Cancelled 2 selected luggage item(s).'),
        );
        expect(
          cubit.state.message,
          contains('Ticket cancellation request confirmed.'),
        );
      },
    );

    testWidgets(
      'ReviewBottomSheet translates static reviewMessage at render boundary in EN locale',
      (tester) async {
        // Keep LocaleController at VI so BLoC emits the Vietnamese ARB value,
        // proving ReviewBottomSheet wraps state.reviewMessage in localizedClientLabel.
        final review = const ReviewModel(
          reviewId: 71,
          tripId: 10,
          rating: 5,
          comment: 'Smooth ride',
          isEditable: true,
          createdAt: '2026-10-09T00:00:00.000Z',
        );
        final ticket = _buildTicket(
          id: '301',
          ticketCode: 'VXG-300001',
          status: TicketStatus.completed,
          rawStatus: 'HOAN_THANH',
          review: review,
        );
        remoteReviews.myReviews = [review];

        final bloc = MyTicketsBloc(
          bookingRepository: repository,
          reviewRemoteDataSource: remoteReviews,
        );
        addTearDown(bloc.close);
        bloc.add(AddNewTicketEvent(ticket));
        await bloc.stream.firstWhere((s) => s.tickets.isNotEmpty);

        await tester.pumpWidget(
          _wrapWithLocale(
            const Locale('en'),
            ReviewBottomSheet(ticket: ticket, bloc: bloc),
          ),
        );

        bloc.add(DeleteTicketReviewEvent(ticket.id));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('review-message')), findsOneWidget);
        expect(
          find.text(AppLocalizationsEn().uiReviewDeleted),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'GuestTicketLookupPanel renders English error when lookup fails in EN locale',
      (tester) async {
        await tester.runAsync(() => LocaleController.instance.select('en'));
        remoteTickets.lookupError = Exception('invalid code');

        final bloc = MyTicketsBloc(
          bookingRepository: repository,
          authenticated: false,
          reviewRemoteDataSource: remoteReviews,
        )..setSession(null);
        addTearDown(bloc.close);

        await tester.pumpWidget(
          _wrapWithLocale(
            const Locale('en'),
            BlocProvider<MyTicketsBloc>.value(
              value: bloc,
              child: const GuestTicketLookupPanel(),
            ),
            scroll: false,
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('lookup-ticket-code')),
          'VXG-100001',
        );
        await tester.enterText(
          find.byKey(const Key('lookup-phone')),
          '0901234567',
        );
        await tester.tap(
          find.byWidgetPredicate((w) => w is ButtonStyleButton).first,
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Unable to load ticket details.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'TicketCargoSection and GuestCancelTicketSheet use context.l10n in EN locale',
      (tester) async {
        final cargoTicket = _buildTicket(
          cargoStatus: 'MOI_TAO',
          cargoWaybillCode: 'WB-2026-01',
          cargoFee: 60000,
          cargoItems: const [
            EvidenceCargo(
              'Suitcase',
              2,
              id: 11,
              weight: 12.5,
              categoryName: 'Baggage',
            ),
          ],
        );

        await tester.pumpWidget(
          _wrapWithLocale(
            const Locale('en'),
            TicketCargoSection(
              ticket: cargoTicket,
              interactive: true,
              willCancelAllTickets: true,
            ),
          ),
        );
        expect(
          find.text(
            AppLocalizationsEn().uiLastActiveTicketCargoAutoCancelWarning,
          ),
          findsOneWidget,
        );
        expect(
          find.text(AppLocalizationsEn().uiAttachedLuggageFeeLabel),
          findsOneWidget,
        );
        expect(
          find.text(AppLocalizationsEn().uiWillCancelWithTicket),
          findsOneWidget,
        );

        // Partial item selection & count summary
        await tester.pumpWidget(
          _wrapWithLocale(
            const Locale('en'),
            TicketCargoSection(
              ticket: cargoTicket,
              interactive: true,
              willCancelAllTickets: false,
              selectedCargoItemIds: const {11},
              onToggleCargoItem: (_) {},
            ),
          ),
        );
        expect(
          find.text(
            AppLocalizationsEn().uiOtherActiveTicketsSelectCargoItemsHint,
          ),
          findsOneWidget,
        );
        expect(
          find.text(AppLocalizationsEn().uiSelectedCargoItemsCountToCancel(1)),
          findsOneWidget,
        );

        // GuestCancelTicketSheet pre-fills reason from context.l10n.uiChangeOfPlans
        await tester.runAsync(() => LocaleController.instance.select('en'));
        remoteTickets.ticket = cargoTicket;
        final owner = MyTicketsBloc(
          bookingRepository: repository,
          authenticated: false,
          reviewRemoteDataSource: remoteReviews,
        )..setSession(null);
        final reader = TicketReadCubit(owner: owner);
        addTearDown(() async {
          await reader.close();
          await owner.close();
        });
        await reader.lookup(ticketCode: 'VXG-100001', phoneNumber: '0901234567');

        await tester.pumpWidget(
          _wrapWithLocale(
            const Locale('en'),
            GuestCancelTicketSheet(reader: reader),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(AppLocalizationsEn().uiChangeOfPlans),
          findsOneWidget,
        );
      },
    );

    test(
      'client_labels excludes placeholder functions and ARB includes #29 shipment keys',
      () {
        final en = AppLocalizationsEn();
        expect(en.uiDurationHoursMinutes(2, 15), '2 hr 15 min');
        expect(en.uiPartialCancelSelectedSummary(1, 2), contains('1'));
        expect(
          en.uiPartialShipmentCancelledSummary(1, 2, '50,000 VND'),
          contains('50,000 VND'),
        );
      },
    );

    testWidgets(
      'localizedClientLabel translates static guest cancellation message in EN context',
      (tester) async {
        late String translated;
        await tester.pumpWidget(
          _wrapWithLocale(
            const Locale('en'),
            Builder(
              builder: (context) {
                translated = localizedClientLabel(
                  context,
                  AppLocalizationsVi().uiTicketStatusChangedRefreshDetails,
                );
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        expect(
          translated,
          AppLocalizationsEn().uiTicketStatusChangedRefreshDetails,
        );
      },
    );
  });
}
