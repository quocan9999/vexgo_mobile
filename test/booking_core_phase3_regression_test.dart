import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vexgo_app/app/routes.dart';
import 'package:vexgo_app/core/design/discovery_theme.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/core/network/api_config.dart';
import 'package:vexgo_app/core/network/token_storage.dart';
import 'package:vexgo_app/core/utils/currency_formatter.dart';
import 'package:vexgo_app/data/models/booking_cargo_model.dart';
import 'package:vexgo_app/data/models/city_model.dart';
import 'package:vexgo_app/data/models/luggage_policy.dart';
import 'package:vexgo_app/data/models/seat_model.dart';
import 'package:vexgo_app/data/models/stop_point_model.dart';
import 'package:vexgo_app/data/models/trip_model.dart';
import 'package:vexgo_app/data/repositories/luggage_repository.dart';
import 'package:vexgo_app/data/repositories/trip_repository.dart';
import 'package:vexgo_app/features/user/booking/bloc/booking_flow_state.dart';
import 'package:vexgo_app/features/user/booking/bloc/luggage_cubit.dart';
import 'package:vexgo_app/features/user/booking/presentation/widgets/booking_cargo_section_card.dart';
import 'package:vexgo_app/features/user/booking/presentation/widgets/booking_luggage_section_card.dart';
import 'package:vexgo_app/features/user/booking/presentation/widgets/booking_stepper.dart';
import 'package:vexgo_app/features/user/booking/presentation/widgets/seat_hold_countdown_bar.dart';
import 'package:vexgo_app/features/user/home/bloc/home_bloc.dart';
import 'package:vexgo_app/features/user/home/bloc/home_event.dart';
import 'package:vexgo_app/features/user/home/presentation/widgets/search_form_card.dart';
import 'package:vexgo_app/features/user/round_trip/presentation/widgets/round_trip_passenger_step.dart';
import 'package:vexgo_app/l10n/app_localizations.dart';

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

TripModel _sampleTrip() => const TripModel(
  id: '101',
  routeId: '1',
  operatorId: '10',
  operatorName: 'Nhà xe VexGo Tuyến Miền Trung Dài',
  vehicleType: 'Limousine 34 chỗ',
  fromCityId: 'hcm',
  fromCityName: 'TP. Hồ Chí Minh',
  toCityId: 'dalat',
  toCityName: 'Đà Lạt & Bảo Lộc',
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
  pickupPoints: [_pickup],
  dropoffPoints: [_dropoff],
);

LuggageOptions _sampleLuggageOptions() => LuggageOptions(
  LuggagePolicy(
    tripId: 101,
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
    tripId: 101,
    categories: const [
      CargoCategory(id: 1, name: 'Kiện tiêu chuẩn', group: CargoGroup.parcel),
      CargoCategory(id: 2, name: 'Xe máy', group: CargoGroup.motorcycle),
    ],
    capacity: CargoCapacity(
      acceptsShipments: true,
      slots: {
        CargoGroup.parcel: const CargoSlots(total: 10, used: 0, remaining: 10),
        CargoGroup.motorcycle: const CargoSlots(
          total: 2,
          used: 0,
          remaining: 2,
        ),
      },
    ),
    points: CargoRoutePoints(
      tripId: 101,
      senders: const [CargoPoint(id: 1, name: 'Bến đi', address: '1 A')],
      receivers: const [CargoPoint(id: 2, name: 'Bến đến', address: '2 B')],
    ),
  ),
);

class _FakeLuggageRepo implements LuggageRepository {
  @override
  Future<LuggageOptions> load(int tripId) async => _sampleLuggageOptions();
}

Widget _localizedApp(
  Widget child, {
  Locale locale = const Locale('en'),
  double textScale = 1.0,
}) => DiscoveryTheme(
  child: MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, widget) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
      ),
      child: widget!,
    ),
    home: child,
  ),
);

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

  group('P2-14: Residual booking & round_trip i18n', () {
    testWidgets(
      'BookingLuggageSectionCard localizes kg/item, estimated fee, and Height (cm) in English',
      (tester) async {
        final cubit = LuggageCubit(
          tripId: 101,
          passengerCount: 1,
          repository: _FakeLuggageRepo(),
        );
        addTearDown(cubit.close);
        await tester.runAsync(() => cubit.load());
        cubit.select(
          LuggageSelection(
            checked: [
              CheckedLuggageItem(
                cargo: const CargoItemDraft(
                  name: 'Suitcase',
                  kind: CargoKind.parcel,
                  categoryId: 1,
                  quantity: 1,
                  weight: 8,
                ),
                packageCode: 'S',
              ),
            ],
            senderPointId: 1,
            receiverPointId: 2,
          ),
        );

        await tester.pumpWidget(
          _localizedApp(
            Scaffold(
              body: SingleChildScrollView(
                child: BookingLuggageSectionCard(
                  cubit: cubit,
                  locked: false,
                ),
              ),
            ),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('8 kg/item'), findsOneWidget);
        expect(find.textContaining('kg/kiện'), findsNothing);

        // Editor mode: estimated package fee & Height (cm)
        await tester.pumpWidget(
          _localizedApp(
            Scaffold(
              body: SingleChildScrollView(
                child: BookingLuggageSectionCard(
                  cubit: cubit,
                  editorMode: true,
                  locked: false,
                ),
              ),
            ),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('luggage-add-checked-btn-oneway')),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining(
            'Estimated ${CurrencyFormatter.format(30000)}',
          ),
          findsAtLeastNWidgets(2),
        );
        expect(find.textContaining('Dự tính'), findsNothing);

        final disclosure = find.byKey(
          const ValueKey('luggage-dimensions-disclosure-oneway'),
        );
        await tester.ensureVisible(disclosure);
        await tester.pumpAndSettle();
        await tester.tap(disclosure);
        await tester.pumpAndSettle();

        expect(find.text('Height (cm)'), findsOneWidget);
        expect(find.text('Cao (cm)'), findsNothing);
      },
    );

    testWidgets(
      'BookingStepper and BookingStepExtension.title localize all 6 step titles in English',
      (tester) async {
        await tester.pumpWidget(
          _localizedApp(
            Scaffold(
              body: BookingStepper(
                currentStep: BookingStep.pickupPoint,
                onStepTapped: (_) {},
              ),
            ),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Select pick-up point'), findsNWidgets(2));
        expect(find.text('Select seats'), findsOneWidget);
        expect(find.text('Select drop-off'), findsOneWidget);
        expect(find.text('Passenger information'), findsOneWidget);
        expect(find.text('Trip information'), findsOneWidget);
        expect(find.text('Pay for tickets'), findsOneWidget);
        expect(find.text('Chọn điểm đón'), findsNothing);

        await LocaleController.instance.select('en');
        expect(BookingStep.pickupPoint.title, 'Select pick-up point');
        expect(BookingStep.passengerInfo.title, 'Passenger information');
      },
    );

    testWidgets(
      'RoundTripPassengerStep localizes name hint in English',
      (tester) async {
        await tester.pumpWidget(
          _localizedApp(
            Scaffold(
              body: RoundTripPassengerStep(
                initialName: '',
                initialPhone: '',
                initialEmail: '',
                initialNote: '',
                isValid: false,
                busy: false,
                onUpdate: (_) {},
                onNext: () {},
                onBack: () {},
              ),
            ),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Example: Nguyễn Văn An'), findsOneWidget);
        expect(find.text('Nguyễn Văn A'), findsNothing);
      },
    );
  });

  group('P2-15: Responsive 320dp @ 2.0x text scale & landscape layouts', () {
    testWidgets(
      'BookingCompactHeader, BookingStepper, and SeatHoldCountdownBar render without overflow at 320dp @ 2.0x and 640x360 landscape',
      (tester) async {
        for (final size in const [Size(640, 1280), Size(1280, 720)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 2.0;

          final state = BookingFlowState(
            trip: _sampleTrip(),
            date: DateTime(2026, 12, 1),
            step: BookingStep.passengerInfo,
            selectedSeats: const [_seatA01],
            countdownSeconds: 45,
          );

          await tester.pumpWidget(
            _localizedApp(
              Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    children: [
                      BookingCompactHeader(
                        state: state,
                        onBack: () {},
                        onStep: (_) {},
                        onDetails: () {},
                      ),
                      const SeatHoldCountdownBar(
                        remainingSeconds: 45,
                        seatCodes: ['A01', 'A02', 'B03'],
                      ),
                      const SeatHoldCountdownBar(
                        remainingSeconds: 300,
                        compact: true,
                        seatCodes: ['A01'],
                      ),
                      BookingStepper(
                        currentStep: BookingStep.passengerInfo,
                        onStepTapped: (_) {},
                      ),
                    ],
                  ),
                ),
              ),
              locale: const Locale('en'),
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.textContaining('00:45'), findsOneWidget);
          expect(find.textContaining('05:00'), findsOneWidget);
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );

    testWidgets(
      'BookingCargoSectionCard stacks quantity/weight, L/W/H dimensions, and vehicle fields vertically at 320dp @ 2.0x without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(640, 1280);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final options = _sampleLuggageOptions().cargo;
        await tester.pumpWidget(
          _localizedApp(
            Scaffold(
              body: SingleChildScrollView(
                child: BookingCargoSectionCard(
                  cargo: BookingCargoState(enabled: true, options: options),
                  locked: false,
                  onToggleEnabled: (_) {},
                  onRefresh: () {},
                  onUpdateDraft: (_) {},
                ),
              ),
            ),
            locale: const Locale('en'),
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();

        final addBtn = find.byKey(const ValueKey('cargo-add-item-btn-oneway'));
        await tester.ensureVisible(addBtn);
        await tester.pumpAndSettle();
        await tester.tap(addBtn);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        final qtyPos = tester.getTopLeft(
          find.byKey(const ValueKey('cargo-item-quantity-oneway')),
        );
        final weightPos = tester.getTopLeft(
          find.byKey(const ValueKey('cargo-item-weight-oneway')),
        );
        final lenPos = tester.getTopLeft(
          find.byKey(const ValueKey('cargo-item-length-oneway')),
        );
        final widPos = tester.getTopLeft(
          find.byKey(const ValueKey('cargo-item-width-oneway')),
        );
        final hgtPos = tester.getTopLeft(
          find.byKey(const ValueKey('cargo-item-height-oneway')),
        );

        expect(weightPos.dy, greaterThan(qtyPos.dy));
        expect(widPos.dy, greaterThan(lenPos.dy));
        expect(hgtPos.dy, greaterThan(widPos.dy));

        // Switch to motorcycle -> vehicle model & license plate also stack cleanly
        final motoChip = find.byKey(
          const ValueKey('cargo-kind-motorcycle-oneway'),
        );
        await tester.ensureVisible(motoChip);
        await tester.pumpAndSettle();
        await tester.tap(motoChip);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final modelPos = tester.getTopLeft(
          find.byKey(const ValueKey('cargo-item-vehicle-model-oneway')),
        );
        final platePos = tester.getTopLeft(
          find.byKey(const ValueKey('cargo-item-license-plate-oneway')),
        );
        expect(platePos.dy, greaterThan(modelPos.dy));
      },
    );

    testWidgets(
      'BookingLuggageSectionCard stacks qty/weight, L/W/H dimensions, and vehicle fields vertically at 320dp @ 2.0x without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(640, 1280);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final cubit = LuggageCubit(
          tripId: 101,
          passengerCount: 1,
          repository: _FakeLuggageRepo(),
        );
        addTearDown(cubit.close);
        await tester.runAsync(() => cubit.load());

        await tester.pumpWidget(
          _localizedApp(
            Scaffold(
              body: SingleChildScrollView(
                child: BookingLuggageSectionCard(
                  cubit: cubit,
                  editorMode: true,
                  locked: false,
                ),
              ),
            ),
            locale: const Locale('en'),
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();

        final addChecked = find.byKey(
          const ValueKey('luggage-add-checked-btn-oneway'),
        );
        await tester.ensureVisible(addChecked);
        await tester.pumpAndSettle();
        await tester.tap(addChecked);
        await tester.pumpAndSettle();

        final disclosure = find.byKey(
          const ValueKey('luggage-dimensions-disclosure-oneway'),
        );
        await tester.ensureVisible(disclosure);
        await tester.pumpAndSettle();
        await tester.tap(disclosure);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        final qtyPos = tester.getTopLeft(
          find.byKey(const ValueKey('luggage-checked-qty-oneway')),
        );
        final weightPos = tester.getTopLeft(
          find.byKey(const ValueKey('luggage-checked-weight-oneway')),
        );
        final lenPos = tester.getTopLeft(
          find.byKey(const ValueKey('luggage-checked-length-oneway')),
        );
        final widPos = tester.getTopLeft(
          find.byKey(const ValueKey('luggage-checked-width-oneway')),
        );
        final hgtPos = tester.getTopLeft(
          find.byKey(const ValueKey('luggage-checked-height-oneway')),
        );

        expect(weightPos.dy, greaterThan(qtyPos.dy));
        expect(widPos.dy, greaterThan(lenPos.dy));
        expect(hgtPos.dy, greaterThan(widPos.dy));

        final cancelChecked = find.byKey(
          const ValueKey('luggage-checked-cancel-btn-oneway'),
        );
        await tester.ensureVisible(cancelChecked);
        await tester.pumpAndSettle();
        await tester.tap(cancelChecked);
        await tester.pumpAndSettle();

        final addVehicle = find.byKey(
          const ValueKey('luggage-add-vehicle-btn-oneway'),
        );
        await tester.ensureVisible(addVehicle);
        await tester.pumpAndSettle();
        await tester.tap(addVehicle);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final modelPos = tester.getTopLeft(
          find.byKey(const ValueKey('luggage-vehicle-model-oneway')),
        );
        final platePos = tester.getTopLeft(
          find.byKey(const ValueKey('luggage-license-plate-oneway')),
        );
        expect(platePos.dy, greaterThan(modelPos.dy));
      },
    );
  });

  group('P2-17: SearchFormCard effectiveReturnDate & URI query encoding', () {
    testWidgets(
      'uses departureDate + 2 days consistently for URL returnDate and extraMap, and safely URL-encodes city names',
      (tester) async {
        final homeBloc = HomeBloc(tripRepository: MockTripRepository());
        addTearDown(homeBloc.close);

        const fromCity = CityModel(
          id: 'HCM',
          name: 'TP. Hồ Chí Minh',
          region: 'South',
          isPopular: true,
        );
        const toCity = CityModel(
          id: 'DL',
          name: 'Đà Lạt & Bảo Lộc',
          region: 'Highlands',
          isPopular: true,
        );
        final departure = DateTime(2026, 12, 1);

        homeBloc.add(const SelectDepartureCityEvent(fromCity));
        homeBloc.add(const SelectDestinationCityEvent(toCity));
        homeBloc.add(SelectDepartureDateEvent(departure));
        homeBloc.add(const ToggleRoundTripEvent(true));

        Uri? capturedUri;
        Map<String, dynamic>? capturedExtra;

        final router = GoRouter(
          initialLocation: '/',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => Scaffold(
                body: SingleChildScrollView(
                  child: BlocProvider<HomeBloc>.value(
                    value: homeBloc,
                    child: const SearchFormCard(),
                  ),
                ),
              ),
            ),
            GoRoute(
              path: AppRoutes.roundTripSearch,
              builder: (_, state) {
                capturedUri = state.uri;
                capturedExtra = state.extra as Map<String, dynamic>?;
                return const Scaffold(body: Text('RT Search'));
              },
            ),
            GoRoute(
              path: '/search-trips',
              builder: (_, state) {
                capturedUri = state.uri;
                capturedExtra = state.extra as Map<String, dynamic>?;
                return const Scaffold(body: Text('One-Way Search'));
              },
            ),
          ],
        );

        await tester.pumpWidget(
          DiscoveryTheme(
            child: MaterialApp.router(
              locale: const Locale('vi'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Round-trip with null returnDate -> defaults both query & extra to 2026-12-03
        final findBtn = find.byType(DiscoveryButton).last;
        await tester.ensureVisible(findBtn);
        await tester.pumpAndSettle();
        await tester.tap(findBtn);
        await tester.pumpAndSettle();

        expect(capturedUri, isNotNull);
        expect(capturedUri!.path, AppRoutes.roundTripSearch);
        expect(capturedUri!.queryParameters['returnDate'], '2026-12-03');
        expect(capturedUri!.toString(), isNot(contains('returnDate=null')));
        expect(capturedUri!.queryParameters['fromCityName'], 'TP. Hồ Chí Minh');
        expect(
          capturedUri!.queryParameters['toCityName'],
          'Đà Lạt & Bảo Lộc',
        );
        expect(capturedExtra!['returnDate'], DateTime(2026, 12, 3));

        // 2. Pop back, set explicit returnDate -> pushes explicit date
        router.pop();
        await tester.pumpAndSettle();
        capturedUri = null;
        capturedExtra = null;

        homeBloc.add(SelectReturnDateEvent(DateTime(2026, 12, 5)));
        await tester.pumpAndSettle();
        await tester.tap(findBtn);
        await tester.pumpAndSettle();

        expect(capturedUri!.queryParameters['returnDate'], '2026-12-05');
        expect(capturedExtra!['returnDate'], DateTime(2026, 12, 5));

        // 3. Switch to one-way -> omits returnDate & keeps encoded city names
        router.pop();
        await tester.pumpAndSettle();
        capturedUri = null;
        capturedExtra = null;

        homeBloc.add(const ToggleRoundTripEvent(false));
        await tester.pumpAndSettle();
        await tester.tap(findBtn);
        await tester.pumpAndSettle();

        expect(capturedUri!.path, '/search-trips');
        expect(capturedUri!.queryParameters.containsKey('returnDate'), isFalse);
        expect(
          capturedUri!.queryParameters['toCityName'],
          'Đà Lạt & Bảo Lộc',
        );
      },
    );
  });
}
