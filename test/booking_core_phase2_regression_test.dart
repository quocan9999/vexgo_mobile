import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vexgo_app/core/design/discovery_theme.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/core/network/api_config.dart';
import 'package:vexgo_app/core/network/token_storage.dart';
import 'package:vexgo_app/data/models/booking_cargo_model.dart';
import 'package:vexgo_app/data/models/booking_quote_model.dart';
import 'package:vexgo_app/data/models/luggage_policy.dart';
import 'package:vexgo_app/data/models/seat_hold_model.dart';
import 'package:vexgo_app/data/models/seat_model.dart';
import 'package:vexgo_app/data/models/stop_point_model.dart';
import 'package:vexgo_app/data/models/trip_model.dart';
import 'package:vexgo_app/data/models/voucher_model.dart';
import 'package:vexgo_app/data/repositories/booking_repository.dart';
import 'package:vexgo_app/data/repositories/cargo_repository.dart';
import 'package:vexgo_app/data/repositories/luggage_repository.dart';
import 'package:vexgo_app/data/repositories/seat_repository.dart';
import 'package:vexgo_app/data/repositories/trip_repository.dart';
import 'package:vexgo_app/features/user/booking/bloc/booking_flow_bloc.dart';
import 'package:vexgo_app/features/user/booking/bloc/booking_flow_event.dart';
import 'package:vexgo_app/features/user/booking/bloc/booking_flow_state.dart';
import 'package:vexgo_app/features/user/booking/bloc/booking_rate_limit.dart';
import 'package:vexgo_app/features/user/booking/bloc/luggage_cubit.dart';
import 'package:vexgo_app/features/user/booking/presentation/screens/booking_flow_screen.dart';
import 'package:vexgo_app/features/user/booking/presentation/steps/step_5_trip_summary.dart';
import 'package:vexgo_app/features/user/booking/presentation/steps/step_6_payment.dart';
import 'package:vexgo_app/features/user/booking/presentation/widgets/booking_passenger_info_view.dart';
import 'package:vexgo_app/features/user/booking/presentation/widgets/booking_rate_limit_view.dart';
import 'package:vexgo_app/features/user/booking/presentation/widgets/booking_trip_summary_view.dart';
import 'package:vexgo_app/features/user/round_trip/presentation/screens/round_trip_booking_screen.dart';
import 'package:vexgo_app/features/user/round_trip/presentation/screens/round_trip_search_screen.dart';
import 'package:vexgo_app/features/user/round_trip/presentation/widgets/round_trip_passenger_step.dart';
import 'package:vexgo_app/features/user/round_trip/presentation/widgets/round_trip_payment_view.dart';
import 'package:vexgo_app/features/user/round_trip/presentation/widgets/round_trip_summary_step.dart';
import 'package:vexgo_app/features/user/round_trip/round_trip_checkout_cubit.dart';
import 'package:vexgo_app/features/user/round_trip/round_trip_request.dart';
import 'package:vexgo_app/features/user/round_trip/round_trip_search_cubit.dart';
import 'package:vexgo_app/l10n/app_localizations.dart';

import 'round_trip_core_test.dart' as core;

const _pickup = StopPointModel(
  id: '1',
  tripPointId: 11,
  name: 'Bến xe Miền Đông',
  time: '08:00',
  address: '292 Đinh Bộ Lĩnh',
  type: 'pickup',
  isDefault: true,
);

const _dropoff = StopPointModel(
  id: '2',
  tripPointId: 22,
  name: 'Bến xe Đà Lạt',
  time: '14:00',
  address: '01 Tô Hiến Thành',
  type: 'dropoff',
  isDefault: true,
);

const _seatA01 = SeatModel(
  id: '1',
  name: 'A01',
  floor: 1,
  status: SeatStatus.available,
  price: 250000,
  row: 0,
  col: 0,
);

TripModel _sampleTrip([int id = 101]) => TripModel(
  id: id.toString(),
  routeId: '1',
  operatorId: '10',
  operatorName: 'Nhà xe VexGo',
  vehicleType: 'Limousine 34 chỗ',
  fromCityId: 'hcm',
  fromCityName: 'TP. Hồ Chí Minh',
  toCityId: 'dalat',
  toCityName: 'Đà Lạt',
  departureTime: '08:00',
  arrivalTime: '14:00',
  duration: '6 giờ',
  durationMinutes: 360,
  pickupPoint: 'Bến xe Miền Đông',
  pickupAddress: '292 Đinh Bộ Lĩnh',
  dropoffPoint: 'Bến xe Đà Lạt',
  dropoffAddress: '01 Tô Hiến Thành',
  originalPrice: 250000,
  discountPrice: 250000,
  availableSeats: 10,
  totalSeats: 34,
  seatLayoutType: 'SLEEPER_34',
  rating: 4.8,
  reviewCount: 20,
  pickupPoints: const [_pickup],
  dropoffPoints: const [_dropoff],
);

LuggageOptions _sampleLuggageOptions(int tripId) => LuggageOptions(
  LuggagePolicy(
    tripId: tripId,
    routeId: 1,
    busCompanyId: 10,
    busCompanyName: 'Nhà xe VexGo',
    freeWeightPerPassengerKg: 10,
    packages: const [
      LuggagePackage(
        code: 'S',
        name: 'Gói S',
        maxWeightKg: 10,
        lengthCm: 40,
        widthCm: 30,
        heightCm: 20,
        referenceFee: 30000,
      ),
    ],
    vehicleFees: const {
      'motorcycleWave': 120000,
      'motorcycleScooter': 150000,
      'motorcycleBig': 200000,
      'bicycle': 60000,
    },
    serviceFees: const {'fragile': 15000, 'valuable': 25000},
  ),
  CargoOptions(
    tripId: tripId,
    categories: const [
      CargoCategory(id: 1, name: 'Kiện tiêu chuẩn', group: CargoGroup.parcel),
    ],
    capacity: CargoCapacity(
      acceptsShipments: true,
      slots: {
        CargoGroup.parcel: const CargoSlots(total: 10, used: 0, remaining: 10),
      },
    ),
    points: CargoRoutePoints(
      tripId: tripId,
      senders: const [CargoPoint(id: 1, name: 'Bến đi', address: '1 A')],
      receivers: const [CargoPoint(id: 2, name: 'Bến đến', address: '2 B')],
    ),
  ),
);

CheckedLuggageItem _sampleCheckedItem() => CheckedLuggageItem(
  cargo: const CargoItemDraft(
    name: 'Vali',
    kind: CargoKind.parcel,
    categoryId: 1,
    quantity: 1,
    weight: 8,
    length: 40,
    width: 30,
    height: 20,
  ),
  packageCode: 'S',
);

class _FakeLuggageRepo implements LuggageRepository {
  bool shouldFail = false;

  @override
  Future<LuggageOptions> load(int tripId) async {
    if (shouldFail) {
      throw Exception('network error');
    }
    return _sampleLuggageOptions(tripId);
  }
}

class _FakeCargoRepo implements CargoRepository {
  @override
  Future<CargoOptions> loadOptions(int tripId) async =>
      _sampleLuggageOptions(tripId).cargo;
}

class _FakeSeatRepo implements SeatRepository {
  final DateTime Function() now;
  _FakeSeatRepo(this.now);

  @override
  Future<SeatLayoutModel> getSeatLayout(String seatLayoutType) async =>
      const SeatLayoutModel(
        vehicleType: 'Limousine 34 chỗ',
        hasTwoFloors: false,
        lowerFloor: [_seatA01],
        upperFloor: [],
      );

  @override
  Future<List<SeatModel>> getTripSeats(dynamic tripId) async => const [
    _seatA01,
  ];

  @override
  Future<SeatHoldModel> createSeatHold({
    required int tripId,
    required List<int> seatIds,
  }) async => SeatHoldModel(
    holdToken: 'hold-$tripId',
    tripId: tripId,
    seatIds: seatIds,
    seatCodes: const ['A01'],
    expiresAt: now().add(const Duration(minutes: 10)),
  );

  @override
  Future<bool> releaseSeatHold(String holdToken) async => true;
}

class _FakeBookingRepo implements BookingRepository {
  @override
  Future<List<VoucherModel>> getVouchers() async => const [];

  @override
  Future<BookingQuoteModel> getBookingQuote({
    required int tripId,
    required List<int> seatIds,
    String? promotionCode,
    String? contactPhone,
    int? pickupTripPointId,
    int? dropoffTripPointId,
  }) async {
    final count = seatIds.length;
    return BookingQuoteModel(
      unitPrice: 250000,
      seatCount: count,
      originalTotal: 250000 * count,
      discountAmount: 0,
      finalTotal: 250000 * count,
      appliedPromotionCode: promotionCode,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingTripRepo extends MockTripRepository {
  @override
  Future<List<TripModel>> searchTrips({
    required String fromCityId,
    required String toCityId,
    String? date,
  }) async {
    throw Exception('search failed');
  }
}

Widget _localizedApp(Widget child, {Locale locale = const Locale('en')}) =>
    DiscoveryTheme(
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: child,
      ),
    );

BookingFlowBloc _createReadyStep4Bloc(DateTime Function() now) {
  final bloc = BookingFlowBloc(
    seatRepository: _FakeSeatRepo(now),
    bookingRepository: _FakeBookingRepo(),
    cargoRepository: _FakeCargoRepo(),
    now: now,
  );
  return bloc;
}

Future<void> _pumpStep(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> _advanceBlocToPassengerStep(
  BookingFlowBloc bloc,
  TripModel trip,
  DateTime date,
) async {
  Future<void> dispatchAndWait(
    BookingFlowEvent event,
    bool Function(BookingFlowState) check,
  ) async {
    if (check(bloc.state)) return;
    final future = bloc.stream
        .firstWhere(check)
        .timeout(const Duration(seconds: 5));
    bloc.add(event);
    await future;
  }

  await dispatchAndWait(
    InitBookingFlowEvent(trip: trip, date: date, ticketCount: 1),
    (s) =>
        s.status == BookingFlowStatus.loaded ||
        s.status == BookingFlowStatus.failure,
  );
  expect(
    bloc.state.status,
    BookingFlowStatus.loaded,
    reason: bloc.state.errorMessage ?? 'Init failed without message',
  );
  await dispatchAndWait(
    const ToggleSeatEvent(_seatA01),
    (s) => s.selectedSeats.isNotEmpty,
  );
  await dispatchAndWait(
    const NextStepEvent(),
    (s) => s.step == BookingStep.pickupPoint,
  );
  await dispatchAndWait(
    const SelectPickupPointEvent(_pickup),
    (s) => s.selectedPickupPoint != null,
  );
  await dispatchAndWait(
    const NextStepEvent(),
    (s) => s.step == BookingStep.dropoffPoint,
  );
  await dispatchAndWait(
    const SelectDropoffPointEvent(_dropoff),
    (s) => s.selectedDropoffPoint != null,
  );
  await dispatchAndWait(
    const NextStepEvent(),
    (s) => s.step == BookingStep.passengerInfo,
  );
  await dispatchAndWait(
    const UpdatePassengerInfoEvent(
      name: 'Nguyễn Văn A',
      phone: '0912345678',
      email: 'a@vexgo.vn',
    ),
    (s) => s.isPassengerValid,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocaleController.instance.resetForTesting();
    ApiConfig.isDemoMode = false;
    TokenStorage.setStorageAdapterForTesting(InMemorySecureStorageAdapter());
    await TokenStorage.clearTokens();
  });

  tearDown(() async {
    LocaleController.instance.resetForTesting();
    await TokenStorage.clearTokens();
    TokenStorage.resetStorageAdapter();
    ApiConfig.isDemoMode = false;
  });

  group('P1-26: LuggageCubit stale policy with empty vs selected luggage', () {
    test(
      'empty ready selection remains valid and exportable when 5-min policy expires',
      () async {
        var clock = DateTime(2026, 11, 10, 8, 0);
        final cubit = LuggageCubit(
          tripId: 101,
          passengerCount: 1,
          repository: _FakeLuggageRepo(),
          now: () => clock,
        );
        addTearDown(cubit.close);

        await cubit.load();
        expect(cubit.state.phase, LuggagePhase.ready);
        expect(cubit.hasSelectedLuggage, isFalse);
        expect(cubit.policyIsFresh, isTrue);

        clock = clock.add(const Duration(minutes: 6));
        expect(cubit.policyIsFresh, isFalse);
        expect(cubit.hasSelectedLuggage, isFalse);
        expect(cubit.validationError, isNull);
        expect(cubit.canContinueBooking, isTrue);
        expect(cubit.referenceFee, 0);
        expect(
          cubit.exportForBooking(expectedTripId: 101, expectedPassengerCount: 1),
          isNull,
        );
      },
    );

    test(
      'checked luggage still blocks continuation when 5-min policy expires',
      () async {
        var clock = DateTime(2026, 11, 10, 8, 0);
        final cubit = LuggageCubit(
          tripId: 101,
          passengerCount: 1,
          repository: _FakeLuggageRepo(),
          now: () => clock,
        );
        addTearDown(cubit.close);

        await cubit.load();
        cubit.select(
          LuggageSelection(
            checked: [_sampleCheckedItem()],
            senderPointId: 1,
            receiverPointId: 2,
          ),
        );
        expect(cubit.hasSelectedLuggage, isTrue);
        expect(cubit.canContinueBooking, isTrue);

        clock = clock.add(const Duration(minutes: 6));
        expect(cubit.policyIsFresh, isFalse);
        expect(
          cubit.validationError,
          'Chính sách hành lý đã cũ. Vui lòng tải lại.',
        );
        expect(cubit.canContinueBooking, isFalse);
        expect(cubit.referenceFee, isNull);
        expect(
          () => cubit.exportForBooking(
            expectedTripId: 101,
            expectedPassengerCount: 1,
          ),
          throwsStateError,
        );
      },
    );

    test(
      'carry-on luggage also keeps stale-policy guard active when expired',
      () async {
        var clock = DateTime(2026, 11, 10, 8, 0);
        final cubit = LuggageCubit(
          tripId: 101,
          passengerCount: 1,
          repository: _FakeLuggageRepo(),
          now: () => clock,
        );
        addTearDown(cubit.close);

        await cubit.load();
        cubit.select(
          LuggageSelection(carryOn: const [CarryOnBag(weightKg: 5)]),
        );
        expect(cubit.hasSelectedLuggage, isTrue);
        expect(cubit.canContinueBooking, isTrue);

        clock = clock.add(const Duration(minutes: 6));
        expect(cubit.policyIsFresh, isFalse);
        expect(
          cubit.validationError,
          'Chính sách hành lý đã cũ. Vui lòng tải lại.',
        );
        expect(cubit.canContinueBooking, isFalse);
        expect(cubit.referenceFee, isNull);
        expect(
          () => cubit.exportForBooking(
            expectedTripId: 101,
            expectedPassengerCount: 1,
          ),
          throwsStateError,
        );
      },
    );

    test(
      'failure and revoked phases still block continuation until explicit skip',
      () async {
        final repo = _FakeLuggageRepo()..shouldFail = true;
        final cubit = LuggageCubit(
          tripId: 101,
          passengerCount: 1,
          repository: repo,
        );
        addTearDown(cubit.close);

        await cubit.load();
        expect(cubit.state.phase, LuggagePhase.failure);
        expect(cubit.canContinueBooking, isFalse);
        expect(cubit.validationError, isNotNull);

        cubit.skip();
        expect(cubit.state.phase, LuggagePhase.idle);
        expect(cubit.canContinueBooking, isTrue);

        repo.shouldFail = false;
        await cubit.load();
        expect(cubit.state.phase, LuggagePhase.ready);
        await TokenStorage.saveTokens(accessToken: 'changed-session-token');
        await Future<void>.delayed(Duration.zero);
        expect(cubit.state.phase, LuggagePhase.revoked);
        expect(cubit.canContinueBooking, isFalse);
        expect(cubit.validationError, 'Phiên hành lý đã thay đổi.');
      },
    );

    testWidgets(
      'BookingFlowScreen allows continuing Step 4 and Step 5 when luggage was opened with nothing selected and 5-min policy expires',
      (tester) async {
        var clock = DateTime(2026, 11, 10, 8, 0);
        late final BookingFlowBloc bloc;
        final trip = _sampleTrip(101);
        final travelDate = DateTime(2026, 11, 10);

        await tester.runAsync(() async {
          bloc = _createReadyStep4Bloc(() => clock);
          await _advanceBlocToPassengerStep(bloc, trip, travelDate);
        });
        addTearDown(bloc.close);
        expect(bloc.state.step, BookingStep.passengerInfo);

        await tester.pumpWidget(
          _localizedApp(
            BookingFlowScreen(
              trip: trip,
              date: travelDate,
              bloc: bloc,
              luggageRepository: _FakeLuggageRepo(),
              now: () => clock,
            ),
            locale: const Locale('vi'),
          ),
        );
        await _pumpStep(tester);

        // Open luggage sheet -> loads policy, select nothing -> tap Done
        final openLuggageBtn = find.byKey(
          const ValueKey('luggage-open-btn-oneway'),
        );
        await tester.ensureVisible(openLuggageBtn);
        await _pumpStep(tester);
        await tester.tap(openLuggageBtn);
        await _pumpStep(tester);

        expect(
          find.byKey(const ValueKey('luggage-manager-oneway')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('luggage-manager-done-oneway')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          find.byKey(const ValueKey('luggage-manager-oneway')),
          findsNothing,
        );

        // Policy becomes stale (> 5 minutes), while hold stays valid (only 6m < 10m)
        clock = clock.add(const Duration(minutes: 6));
        await tester.pump();

        final continueStep4 = find
            .descendant(
              of: find.byType(BookingPassengerDock),
              matching: find.byType(DiscoveryButton),
            )
            .last;
        expect(
          tester.widget<DiscoveryButton>(continueStep4).onPressed,
          isNotNull,
        );
        await tester.tap(continueStep4);
        for (
          var i = 0;
          i < 20 && bloc.state.step != BookingStep.tripSummary;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 50));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }

        expect(bloc.state.step, BookingStep.tripSummary);
        await _pumpStep(tester);

        // On Step 5, stale empty luggage must also allow continuing to payment
        final continueStep5 = find
            .descendant(
              of: find.byType(BookingTripSummaryDock),
              matching: find.byType(DiscoveryButton),
            )
            .last;
        expect(
          tester.widget<DiscoveryButton>(continueStep5).onPressed,
          isNotNull,
        );
        await tester.tap(continueStep5);
        for (
          var i = 0;
          i < 20 && bloc.state.step != BookingStep.payment;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 50));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }

        expect(bloc.state.step, BookingStep.payment);
      },
    );

    testWidgets(
      'BookingPassengerDock disables continue and shows localized stale error when checked luggage is selected',
      (tester) async {
        var clock = DateTime(2026, 11, 10, 8, 0);
        late final BookingFlowBloc bloc;
        final trip = _sampleTrip(101);
        final travelDate = DateTime(2026, 11, 10);

        await tester.runAsync(() async {
          bloc = _createReadyStep4Bloc(() => clock);
          await _advanceBlocToPassengerStep(bloc, trip, travelDate);
        });
        addTearDown(bloc.close);

        final luggageCubit = LuggageCubit(
          tripId: 101,
          passengerCount: 1,
          repository: _FakeLuggageRepo(),
          now: () => clock,
        );
        addTearDown(luggageCubit.close);
        await tester.runAsync(() => luggageCubit.load());
        luggageCubit.select(
          LuggageSelection(
            checked: [_sampleCheckedItem()],
            senderPointId: 1,
            receiverPointId: 2,
          ),
        );

        // Expire 5-minute policy while checked luggage IS selected
        clock = clock.add(const Duration(minutes: 6));

        await tester.pumpWidget(
          _localizedApp(
            Scaffold(
              bottomNavigationBar: BookingPassengerDock(
                state: bloc.state,
                luggageCubit: luggageCubit,
                onBack: () {},
                onNext: () {},
              ),
            ),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();

        final continueBtn = tester.widget<DiscoveryButton>(
          find.byType(DiscoveryButton).last,
        );
        expect(continueBtn.onPressed, isNull);
        expect(
          find.text('The luggage policy is outdated. Refresh it.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'RoundTripPassengerStep and RoundTripSummaryStep allow empty stale luggage and block selected stale luggage',
      (tester) async {
        var clock = DateTime(2026, 11, 10, 8, 0);
        final outCubit = LuggageCubit(
          tripId: 101,
          passengerCount: 1,
          repository: _FakeLuggageRepo(),
          now: () => clock,
        );
        final inCubit = LuggageCubit(
          tripId: 102,
          passengerCount: 1,
          repository: _FakeLuggageRepo(),
          now: () => clock,
        );
        addTearDown(outCubit.close);
        addTearDown(inCubit.close);
        await tester.runAsync(() async {
          await outCubit.load();
          await inCubit.load();
        });

        // Expire 5-min policy with empty luggage
        clock = clock.add(const Duration(minutes: 6));
        expect(outCubit.policyIsFresh, isFalse);
        expect(inCubit.policyIsFresh, isFalse);

        var continuedPassenger = false;
        final outboundState = BookingFlowState(
          trip: _sampleTrip(101),
          step: BookingStep.passengerInfo,
          selectedSeats: const [_seatA01],
          selectedPickupPoint: _pickup,
          selectedDropoffPoint: _dropoff,
        );
        final inboundState = BookingFlowState(
          trip: _sampleTrip(102),
          step: BookingStep.passengerInfo,
          selectedSeats: const [_seatA01],
          selectedPickupPoint: _pickup,
          selectedDropoffPoint: _dropoff,
        );

        await tester.pumpWidget(
          _localizedApp(
            Scaffold(
              body: RoundTripPassengerStep(
                initialName: 'Nguyễn Văn A',
                initialPhone: '0912345678',
                initialEmail: 'a@vexgo.vn',
                initialNote: '',
                outboundState: outboundState,
                inboundState: inboundState,
                outboundLuggageCubit: outCubit,
                inboundLuggageCubit: inCubit,
                isValid: true,
                busy: false,
                onUpdate: (_) {},
                onNext: () => continuedPassenger = true,
                onBack: () {},
              ),
            ),
            locale: const Locale('vi'),
          ),
        );
        await tester.pumpAndSettle();

        final passengerContinue = find.byType(ElevatedButton).last;
        await tester.ensureVisible(passengerContinue);
        await tester.pumpAndSettle();
        expect(
          tester.widget<ElevatedButton>(passengerContinue).onPressed,
          isNotNull,
        );
        await tester.tap(passengerContinue);
        await tester.pump();
        expect(continuedPassenger, isTrue);

        // Summary step with empty stale luggage -> confirm allowed
        var confirmedSummary = false;
        await tester.pumpWidget(
          _localizedApp(
            Scaffold(
              body: RoundTripSummaryStep(
                request: core.request(),
                outbound: outboundState.copyWith(
                  step: BookingStep.tripSummary,
                ),
                inbound: inboundState.copyWith(step: BookingStep.tripSummary),
                totalAmount: 500000,
                busy: false,
                outboundLuggageCubit: outCubit,
                inboundLuggageCubit: inCubit,
                onApplyOutboundVoucher: (_) {},
                onRemoveOutboundVoucher: () {},
                onApplyInboundVoucher: (_) {},
                onRemoveInboundVoucher: () {},
                onSubmit: () => confirmedSummary = true,
                onBack: () {},
              ),
            ),
            locale: const Locale('vi'),
          ),
        );
        await tester.pumpAndSettle();

        final summaryConfirm = find.byKey(
          const ValueKey('confirm-and-pay-btn'),
        );
        await tester.ensureVisible(summaryConfirm);
        await tester.pumpAndSettle();
        expect(
          tester.widget<ElevatedButton>(summaryConfirm).onPressed,
          isNotNull,
        );
        await tester.tap(summaryConfirm);
        await tester.pump();
        expect(confirmedSummary, isTrue);

        // Now add checked luggage while still stale -> Summary confirm disabled
        outCubit.select(
          LuggageSelection(
            checked: [_sampleCheckedItem()],
            senderPointId: 1,
            receiverPointId: 2,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.widget<ElevatedButton>(summaryConfirm).onPressed, isNull);
      },
    );

    testWidgets(
      'RoundTripBookingScreen end-to-end continues past Summary when both legs have empty stale luggage',
      (tester) async {
        var clock = DateTime(2026, 11, 10, 8, 0);
        final server = core.Server();
        late RoundTripCheckoutCubit cubit;
        await tester.runAsync(() async {
          cubit = server.checkout();
          await core.ready(cubit);
        });
        addTearDown(cubit.close);

        await tester.pumpWidget(
          _localizedApp(
            RoundTripBookingScreen(
              selection: RoundTripSelection(
                request: core.request(),
                outbound: core.trip(101),
                inbound: core.trip(102),
              ),
              cubit: cubit,
              luggageRepository: _FakeLuggageRepo(),
              now: () => clock,
            ),
            locale: const Locale('vi'),
          ),
        );
        await _pumpStep(tester);

        // Advance from Passenger step if currently there, or open luggage card
        if (find
            .byKey(const ValueKey('luggage-open-btn-outbound'))
            .evaluate()
            .isNotEmpty) {
          await tester.ensureVisible(
            find.byKey(const ValueKey('luggage-open-btn-outbound')),
          );
          await _pumpStep(tester);
          await tester.tap(
            find.byKey(const ValueKey('luggage-open-btn-outbound')),
          );
          await _pumpStep(tester);
          await tester.tap(
            find.byKey(const ValueKey('luggage-manager-done-outbound')),
          );
          await _pumpStep(tester);
        }

        // Advance clock past 5 minutes with no luggage selected
        clock = clock.add(const Duration(minutes: 6));
        await tester.pump();

        final cta = find.byKey(const ValueKey('confirm-and-pay-btn'));
        await tester.ensureVisible(cta);
        await _pumpStep(tester);
        expect(tester.widget<ElevatedButton>(cta).onPressed, isNotNull);
        await tester.tap(cta);
        for (
          var i = 0;
          i < 40 && !cubit.state.hasBothOrders && cubit.state.error == null;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 50));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        expect(
          cubit.state.hasBothOrders,
          isTrue,
          reason:
              'error=${cubit.state.error}, out=${cubit.state.outbound.step}/${cubit.state.outbound.errorMessage}, in=${cubit.state.inbound.step}/${cubit.state.inbound.errorMessage}',
        );
      },
    );
  });

  group('P1-25: Booking & RoundTrip error/rate-limit localization', () {
    testWidgets(
      'BookingRateLimit and BookingRateLimitView localize both unpaid and generic notices in vi and en',
      (tester) async {
        const unpaid = BookingRateLimit(
          unpaidBookings: true,
          existingOrder: false,
        );
        const generic = BookingRateLimit(
          unpaidBookings: false,
          existingOrder: false,
        );

        expect(unpaid.title, 'Cần kiểm tra các đơn trước');
        expect(generic.title, 'Bạn đang thao tác quá nhanh');

        await tester.pumpWidget(
          _localizedApp(
            BookingRateLimitView(
              notice: unpaid,
              onResume: () {},
              onReviewOrders: () {},
              onSupport: () {},
            ),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Check existing bookings'), findsOneWidget);
        expect(
          find.textContaining('multiple unpaid bookings or expired holds'),
          findsOneWidget,
        );

        await LocaleController.instance.select('en');
        expect(unpaid.title, 'Check existing bookings');
        expect(generic.title, 'Too many requests');
        expect(
          generic.message,
          'Requests are temporarily limited. Wait a while and try again.',
        );

        await tester.pumpWidget(
          _localizedApp(
            BookingRateLimitView(
              notice: generic,
              onResume: () {},
              onReviewOrders: () {},
              onSupport: () {},
            ),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Too many requests'), findsOneWidget);
        expect(
          find.text(
            'Requests are temporarily limited. Wait a while and try again.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Step5TripSummary and Step6Payment localize quoteError via localizedClientLabel',
      (tester) async {
        final clock = DateTime(2026, 11, 10, 8, 0);
        final bloc = _createReadyStep4Bloc(() => clock);
        addTearDown(bloc.close);

        final step5State = BookingFlowState(
          trip: _sampleTrip(101),
          step: BookingStep.tripSummary,
          selectedSeats: const [_seatA01],
          selectedPickupPoint: _pickup,
          selectedDropoffPoint: _dropoff,
          passengerName: 'Nguyễn Văn A',
          passengerPhone: '0912345678',
          quoteError: 'Thông tin đặt vé đã thay đổi. Vui lòng cập nhật giá.',
        );

        await tester.pumpWidget(
          _localizedApp(
            Scaffold(
              body: Step5TripSummary(state: step5State, bloc: bloc),
            ),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Booking details have changed. Update the fare.'),
          findsOneWidget,
        );
        expect(
          find.text('Thông tin đặt vé đã thay đổi. Vui lòng cập nhật giá.'),
          findsNothing,
        );

        final step6State = step5State.copyWith(
          step: BookingStep.payment,
          quoteError:
              'Chưa xác minh được giá vé hoặc mã khuyến mãi. Vui lòng cập nhật giá.',
        );
        await tester.pumpWidget(
          _localizedApp(
            Scaffold(
              body: Step6Payment(state: step6State, bloc: bloc),
            ),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('The fare or promo code is unverified. Update the fare.'),
          findsOneWidget,
        );
        expect(
          find.text(
            'Chưa xác minh được giá vé hoặc mã khuyến mãi. Vui lòng cập nhật giá.',
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'RoundTripSearchCubit and RoundTripSearchScreen localize outbound/return search failures',
      (tester) async {
        final cubit = RoundTripSearchCubit(_FailingTripRepo());
        addTearDown(cubit.close);

        await cubit.search(core.request());
        expect(
          cubit.state.outboundError,
          'Không tải được chuyến đi. Vui lòng thử lại.',
        );
        expect(
          cubit.state.inboundError,
          'Không tải được chuyến về. Vui lòng thử lại.',
        );

        await LocaleController.instance.select('en');
        await cubit.search(core.request());
        expect(
          cubit.state.outboundError,
          'Unable to load outbound trips. Please try again.',
        );
        expect(
          cubit.state.inboundError,
          'Unable to load return trips. Please try again.',
        );

        // Reset LocaleController to vi so widget test also proves localizedClientLabel translates vi -> en
        LocaleController.instance.resetForTesting();
        await tester.pumpWidget(
          RepositoryProvider<TripRepository>.value(
            value: _FailingTripRepo(),
            child: _localizedApp(
              RoundTripSearchScreen(
                query: {
                  'fromCityId': core.request().origin.id,
                  'fromCityName': core.request().origin.name,
                  'toCityId': core.request().destination.id,
                  'toCityName': core.request().destination.name,
                  'date': RoundTripRequest.formatDate(
                    core.request().departureDate,
                  ),
                  'returnDate': RoundTripRequest.formatDate(
                    core.request().returnDate,
                  ),
                  'ticketCount': '1',
                },
              ),
              locale: const Locale('en'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Unable to load outbound trips. Please try again.'),
          findsOneWidget,
        );
        expect(
          find.text('Không tải được chuyến đi. Vui lòng thử lại.'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'RoundTripSummaryStep, RoundTripPaymentView, and RoundTripCheckoutCubit localize leg and summary errors',
      (tester) async {
        await LocaleController.instance.select('en');
        expect(
          LocaleController.strings.uiOutboundLegNotReadyOrHoldExpired,
          'Outbound leg is not ready or the seat hold expired. Any created booking is kept.',
        );
        expect(
          LocaleController.strings.uiReturnLegNotReadyOrHoldExpired,
          'Return leg is not ready or the seat hold expired. Any created booking is kept.',
        );
        expect(
          LocaleController.strings.uiOutboundLegUnverifiedExistingBookingKept,
          'Unable to verify outbound leg. Any existing booking is kept.',
        );
        expect(
          LocaleController.strings.uiReturnLegUnverifiedExistingBookingKept,
          'Unable to verify return leg. Any existing booking is kept.',
        );

        LocaleController.instance.resetForTesting();
        await tester.pumpWidget(
          _localizedApp(
            Scaffold(
              body: RoundTripSummaryStep(
                request: core.request(),
                outbound: BookingFlowState(
                  trip: core.trip(101),
                  step: BookingStep.tripSummary,
                  selectedSeats: const [_seatA01],
                  selectedPickupPoint: _pickup,
                  selectedDropoffPoint: _dropoff,
                  quoteError:
                      'Thông tin đặt vé đã thay đổi. Vui lòng cập nhật giá.',
                ),
                inbound: BookingFlowState(
                  trip: core.trip(102),
                  step: BookingStep.tripSummary,
                  selectedSeats: const [_seatA01],
                  selectedPickupPoint: _pickup,
                  selectedDropoffPoint: _dropoff,
                ),
                totalAmount: 500000,
                busy: false,
                error:
                    'Kiểm tra lại chặng đã tạo trước khi tiếp tục chặng còn lại.',
                onApplyOutboundVoucher: (_) {},
                onRemoveOutboundVoucher: () {},
                onApplyInboundVoucher: (_) {},
                onRemoveInboundVoucher: () {},
                onSubmit: () {},
                onBack: () {},
              ),
            ),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Check the existing leg before continuing with the other leg.'),
          findsOneWidget,
        );
        expect(
          find.text('Booking details have changed. Update the fare.'),
          findsOneWidget,
        );

        await tester.pumpWidget(
          _localizedApp(
            Scaffold(
              body: RoundTripPaymentView(
                request: core.request(),
                state: RoundTripCheckoutState(
                  outbound: BookingFlowState(
                    trip: core.trip(101),
                    status: BookingFlowStatus.failure,
                    pendingBookingId: 1001,
                    errorMessage:
                        'Chưa xác minh được chặng đi. Đơn đã có được giữ nguyên.',
                  ),
                  inbound: BookingFlowState(
                    trip: core.trip(102),
                    status: BookingFlowStatus.paymentPending,
                    pendingBookingId: 1002,
                  ),
                ),
                onRecheck: (_) {},
                onOpenMyTickets: () {},
                onOpenSupport: () {},
              ),
            ),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Unable to verify outbound leg. Any existing booking is kept.'),
          findsOneWidget,
        );
        expect(
          find.text('Chưa xác minh được chặng đi. Đơn đã có được giữ nguyên.'),
          findsNothing,
        );
      },
    );
  });
}
