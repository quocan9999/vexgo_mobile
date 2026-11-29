import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/core/network/api_client.dart';
import 'package:vexgo_app/core/network/api_config.dart';
import 'package:vexgo_app/core/network/token_storage.dart';
import 'package:vexgo_app/data/datasources/remote/booking_remote_data_source.dart';
import 'package:vexgo_app/data/models/booking_receipt_model.dart';
import 'package:vexgo_app/data/models/ticket_model.dart';
import 'package:vexgo_app/data/repositories/booking_repository.dart';
import 'package:vexgo_app/features/user/booking/bloc/booking_flow_state.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/my_tickets_bloc.dart';
import 'package:vexgo_app/features/user/receipts/presentation/receipt_entry_button.dart';
import 'package:vexgo_app/features/user/round_trip/presentation/screens/round_trip_booking_screen.dart';
import 'package:vexgo_app/features/user/round_trip/presentation/widgets/round_trip_success_view.dart';
import 'package:vexgo_app/features/user/round_trip/round_trip_checkout_cubit.dart';
import 'package:vexgo_app/features/user/round_trip/round_trip_request.dart';

import 'round_trip_core_test.dart' as core;

class _FakeBookingRepo implements BookingRepository {
  @override
  Future<List<TicketModel>> getMyTickets() async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

TicketModel _issuedTicket({
  required String id,
  required String code,
  required int tripId,
  required String seat,
  bool paid = true,
}) => TicketModel(
  id: id,
  ticketCode: code,
  status: TicketStatus.upcoming,
  bookingDate: '2026-11-10',
  seatNumber: seat,
  seats: [seat],
  bookingId: int.parse(id) + 5000,
  bookingStatus: paid ? 'DA_THANH_TOAN' : 'CHO_THANH_TOAN',
  paymentStatus: paid ? 'DA_THANH_TOAN' : 'CHO_THANH_TOAN',
  rawStatus: 'DA_THANH_TOAN',
  trip: TicketTripSummary(
    id: tripId.toString(),
    operatorName: 'Nhà xe VexGo',
    vehicleType: 'Limousine',
    departureTime: '08:00',
    departureDate: '2026-11-10',
    arrivalTime: '14:00',
    arrivalDate: '2026-11-10',
    fromCity: 'TP. Hồ Chí Minh',
    toCity: 'Đà Lạt',
    pickupPoint: 'Bến xe Miền Đông',
    pickupAddress: '292 Đinh Bộ Lĩnh',
    dropoffPoint: 'Bến xe Đà Lạt',
    dropoffAddress: '01 Tô Hiến Thành',
  ),
  totalAmount: 200000,
  discountAmount: 0,
  finalAmount: 200000,
  paymentMethod: 'vietqr',
  passenger: const PassengerInfo(
    fullName: 'Nguyễn Văn A',
    phone: '0912345678',
    email: 'test@vexgo.com',
  ),
);

http.Response _jsonResp(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _bookingJson(int id, String code) => {
  'bookingId': id,
  'bookingCode': code,
  'tripId': 101,
  'status': 'CHO_THANH_TOAN',
  'paymentStatus': 'CHO_THANH_TOAN',
  'pickupPoint': 'Bến xe Miền Đông',
  'dropoffPoint': 'Bến xe Đà Lạt',
  'seats': ['A01'],
  'seatIds': [1],
  'totalAmount': 250000,
  'contact': {
    'fullName': 'Nguyễn Văn A',
    'phone': '0912345678',
    'email': 'a@vexgo.vn',
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocaleController.instance.resetForTesting();
    ApiConfig.isDemoMode = false;
    ApiConfig.resetBaseUrl();
    TokenStorage.setStorageAdapterForTesting(InMemorySecureStorageAdapter());
    await TokenStorage.clearTokens();
  });

  tearDown(() async {
    LocaleController.instance.resetForTesting();
    await TokenStorage.clearTokens();
    TokenStorage.resetStorageAdapter();
    ApiConfig.resetBaseUrl();
    ApiConfig.isDemoMode = false;
  });

  group('P1-23: ApiClient Accept-Language header', () {
    test(
      'sends Accept-Language matching LocaleController across HTTP verbs and updates on locale switch',
      () async {
        final captured = <http.Request>[];
        final client = ApiClient(
          httpClient: MockClient((request) async {
            captured.add(request);
            return _jsonResp({'data': {}});
          }),
        );

        await client.get('/trips');
        await client.post('/bookings', body: {'tripId': 1});
        await client.put('/me', body: {'fullName': 'A'});
        await client.patch('/me', body: {'fullName': 'B'});
        await client.delete('/sessions');

        expect(captured, hasLength(5));
        for (final req in captured) {
          expect(req.headers['Accept-Language'], 'vi');
        }

        await LocaleController.instance.select('en');
        captured.clear();

        await client.get('/trips');
        await client.post('/bookings', body: {'tripId': 2});
        expect(captured, hasLength(2));
        for (final req in captured) {
          expect(req.headers['Accept-Language'], 'en');
        }
      },
    );

    test(
      'allows extraHeaders to override Accept-Language regardless of header casing',
      () async {
        final captured = <http.Request>[];
        final client = ApiClient(
          httpClient: MockClient((request) async {
            captured.add(request);
            return _jsonResp({'data': {}});
          }),
        );

        await client.get('/trips', headers: {'Accept-Language': 'en'});
        await client.get('/trips', headers: {'accept-language': 'fr'});

        expect(captured[0].headers['Accept-Language'], 'en');
        // http headers are case-insensitive: the override fully replaces the
        // default instead of being merged/duplicated.
        expect(captured[1].headers['accept-language'], 'fr');
        expect(captured[1].headers['Accept-Language'], 'fr');
      },
    );

    test('sends Accept-Language on refresh token rotation request', () async {
      await TokenStorage.saveTokens(
        accessToken: 'expired',
        refreshToken: 'refresh-1',
      );
      await LocaleController.instance.select('en');
      String? refreshLang;
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/refresh')) {
            refreshLang = request.headers['Accept-Language'];
            return _jsonResp({
              'data': {
                'accessToken': 'new-access',
                'refreshToken': 'new-refresh',
              },
            });
          }
          if (request.headers['Authorization'] == 'Bearer expired') {
            return _jsonResp({'error': 'UNAUTHORIZED'}, 401);
          }
          return _jsonResp({'data': []});
        }),
      );

      await client.get('/tickets', requiresAuth: true);
      expect(refreshLang, 'en');
    });
  });

  group('P1-22: BookingRemoteDataSourceImpl session cache hygiene', () {
    test(
      'clears checkout PII and _guestCheckouts on logout so getBookingById does not send requiresAuth: true',
      () async {
        await TokenStorage.saveTokens(accessToken: 'user-a-token');
        final requests = <http.Request>[];
        final api = ApiClient(
          httpClient: MockClient((request) async {
            requests.add(request);
            if (request.method == 'POST' &&
                request.url.path.endsWith('/bookings')) {
              return _jsonResp({'data': _bookingJson(101, 'BK-USER-A')}, 201);
            }
            return _jsonResp({'data': _bookingJson(101, 'BK-USER-A')});
          }),
        );
        final ds = BookingRemoteDataSourceImpl(client: api);
        addTearDown(ds.dispose);

        await ds.createBooking(
          tripId: 101,
          seatIds: const [1],
          pickupPoint: 'A',
          dropoffPoint: 'B',
          contact: const PassengerInfo(
            fullName: 'User A',
            phone: '0901111111',
            email: 'a@vexgo.vn',
          ),
          holdToken: 'hold-1',
        );
        expect(ds.isGuestCheckout(101), isFalse);

        // Logout clears cached _guestCheckouts / _checkoutContacts / _checkoutCodes
        await TokenStorage.clearTokens();
        requests.clear();

        // Must NOT attempt requiresAuth: true (which would throw UnauthorizedException / 401);
        // instead falls back to guest lookup and fails closed with StateError due to cleared PII.
        await expectLater(ds.getBookingById(101), throwsA(isA<StateError>()));
        expect(requests, isEmpty);
      },
    );

    test(
      'clears guest checkout cache upon login so guest PII headers are never reused',
      () async {
        final requests = <http.Request>[];
        final api = ApiClient(
          httpClient: MockClient((request) async {
            requests.add(request);
            if (request.method == 'POST' &&
                request.url.path.endsWith('/bookings')) {
              return _jsonResp({'data': _bookingJson(202, 'BK-GUEST')}, 201);
            }
            return _jsonResp({'data': _bookingJson(202, 'BK-GUEST')});
          }),
        );
        final ds = BookingRemoteDataSourceImpl(client: api);
        addTearDown(ds.dispose);

        await ds.createBooking(
          tripId: 101,
          seatIds: const [1],
          pickupPoint: 'A',
          dropoffPoint: 'B',
          contact: const PassengerInfo(
            fullName: 'Guest User',
            phone: '0909999999',
            email: '',
          ),
          holdToken: 'hold-2',
        );
        expect(ds.isGuestCheckout(202), isTrue);

        // Before login, guest lookup uses /detail + guest headers.
        await ds.getBookingById(202);
        expect(requests.last.url.path, endsWith('/bookings/202/detail'));
        expect(requests.last.headers['x-booking-code'], 'BK-GUEST');
        expect(requests.last.headers['x-booking-phone'], '0909999999');

        // Login as authenticated user clears guest flag & PII cache.
        await TokenStorage.saveTokens(accessToken: 'user-b-token');
        expect(ds.isGuestCheckout(202), isFalse);

        await ds.getBookingById(202);
        expect(requests.last.url.path, endsWith('/bookings/202'));
        expect(requests.last.headers['Authorization'], 'Bearer user-b-token');
        expect(requests.last.headers.containsKey('x-booking-code'), isFalse);
        expect(requests.last.headers.containsKey('x-booking-phone'), isFalse);
      },
    );

    test(
      'preserves cache across token refresh rotation and drops in-flight create cache if session changes mid-request',
      () async {
        await TokenStorage.saveTokens(
          accessToken: 'user-a',
          refreshToken: 'refresh-a',
        );
        final gate = Completer<void>();
        final started = Completer<void>();
        final api = ApiClient(
          httpClient: MockClient((request) async {
            if (!started.isCompleted && request.url.path.endsWith('/bookings')) {
              started.complete();
              await gate.future;
            }
            return _jsonResp({'data': _bookingJson(303, 'BK-INFLIGHT')}, 201);
          }),
        );
        final ds = BookingRemoteDataSourceImpl(client: api);
        addTearDown(ds.dispose);

        // First test token rotation keeps cache intact for a guest booking
        final guestApi = ApiClient(
          httpClient: MockClient(
            (_) async =>
                _jsonResp({'data': _bookingJson(304, 'BK-ROTATE')}, 201),
          ),
        );
        final dsRotate = BookingRemoteDataSourceImpl(client: guestApi);
        addTearDown(dsRotate.dispose);

        await dsRotate.createBooking(
          tripId: 101,
          seatIds: const [1],
          pickupPoint: 'A',
          dropoffPoint: 'B',
          contact: const PassengerInfo(
            fullName: 'Rotate User',
            phone: '0902222222',
            email: '',
          ),
          holdToken: 'hold-r',
        );
        final rotated = await TokenStorage.rotateTokensIfCurrent(
          expectedVersion: TokenStorage.sessionVersion,
          accessToken: 'user-a-rotated',
          refreshToken: 'refresh-a-rotated',
        );
        expect(rotated, isTrue);
        // Same session version -> authenticated getBookingById still works without throwing StateError
        await expectLater(dsRotate.getBookingById(304), completes);

        // Now test in-flight guest create whose session changes before response returns
        await TokenStorage.clearTokens();
        final inFlight = ds.createBooking(
          tripId: 101,
          seatIds: const [1],
          pickupPoint: 'A',
          dropoffPoint: 'B',
          contact: const PassengerInfo(
            fullName: 'Stale Guest',
            phone: '0908888888',
            email: '',
          ),
          holdToken: 'hold-stale',
        );
        await started.future;
        await TokenStorage.saveTokens(accessToken: 'new-session-user');
        gate.complete();
        await inFlight;

        expect(ds.isGuestCheckout(303), isFalse);
      },
    );
  });

  group('P1-21: RoundTripSuccessView sync, QR, copy, receipt & session safety', () {
    testWidgets(
      'syncs both outbound and inbound tickets into MyTicketsBloc and renders QR, copy buttons, and ReceiptEntryButton for each leg',
      (tester) async {
        await tester.runAsync(
          () => TokenStorage.saveTokens(accessToken: 'logged-in-user'),
        );
        final myTicketsBloc = MyTicketsBloc(
          bookingRepository: _FakeBookingRepo(),
        )..setSession('user-1');
        addTearDown(myTicketsBloc.close);

        String? copiedText;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedText = (call.arguments as Map)['text'] as String;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );

        final outTicket = _issuedTicket(
          id: '1001',
          code: 'TK-OUT-01',
          tripId: 101,
          seat: 'A01',
        );
        final inTicket = _issuedTicket(
          id: '1002',
          code: 'TK-IN-02',
          tripId: 102,
          seat: 'B02',
        );

        ReceiptLookupRequest? pushedReceiptRequest;
        final router = GoRouter(
          initialLocation: '/',
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => RoundTripSuccessView(
                request: core.request(),
                outbound: BookingFlowState(
                  status: BookingFlowStatus.success,
                  paymentConfirmed: true,
                  createdTickets: [outTicket],
                ),
                inbound: BookingFlowState(
                  status: BookingFlowStatus.success,
                  paymentConfirmed: true,
                  createdTickets: [inTicket],
                ),
                onOpenMyTickets: () {},
                onOpenHome: () {},
              ),
            ),
            GoRoute(
              path: '/booking-receipt',
              builder: (context, state) {
                pushedReceiptRequest = state.extra as ReceiptLookupRequest?;
                return const Scaffold(body: Text('Receipt Screen'));
              },
            ),
          ],
        );

        await tester.pumpWidget(
          BlocProvider<MyTicketsBloc>.value(
            value: myTicketsBloc,
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        // Both legs synced into MyTicketsBloc immediately
        expect(
          myTicketsBloc.state.tickets.map((t) => t.id),
          containsAll(['1001', '1002']),
        );

        // QR codes rendered for both tickets
        expect(find.byType(QrImageView), findsNWidgets(2));
        expect(find.byKey(const ValueKey('ticket-qr-1001')), findsOneWidget);
        expect(find.byKey(const ValueKey('ticket-qr-1002')), findsOneWidget);

        // Receipt buttons rendered for both legs
        expect(find.byType(ReceiptEntryButton), findsNWidgets(2));
        final outReceiptBtn = find.byKey(
          const ValueKey('receipt-entry-outbound-success'),
        );
        final inReceiptBtn = find.byKey(
          const ValueKey('receipt-entry-inbound-success'),
        );
        expect(outReceiptBtn, findsOneWidget);
        expect(inReceiptBtn, findsOneWidget);

        // Copy button has >= 48dp touch target, copies code and shows SnackBar
        final copyInBtn = find.byKey(const ValueKey('copy-ticket-1002'));
        await tester.ensureVisible(copyInBtn);
        await tester.pumpAndSettle();
        expect(tester.getSize(copyInBtn).height, greaterThanOrEqualTo(48));
        await tester.tap(copyInBtn);
        await tester.pumpAndSettle();

        expect(copiedText, 'TK-IN-02');
        expect(find.text('Đã sao chép mã vé vào bộ nhớ tạm!'), findsOneWidget);

        // Tapping inbound receipt button navigates with inbound ticket's code & phone
        await tester.ensureVisible(inReceiptBtn);
        await tester.pumpAndSettle();
        await tester.tap(inReceiptBtn);
        await tester.pumpAndSettle();

        expect(pushedReceiptRequest, isNotNull);
        expect(pushedReceiptRequest!.code, 'TK-IN-02');
        expect(pushedReceiptRequest!.phone, '0912345678');
      },
    );

    testWidgets(
      'RoundTripBookingScreen syncs both legs to MyTicketsBloc when checkout completes',
      (tester) async {
        final server = core.Server();
        late RoundTripCheckoutCubit cubit;
        await tester.runAsync(() async {
          await TokenStorage.saveTokens(accessToken: 'round-trip-user');
          cubit = server.checkout();
          await core.ready(cubit);
          await cubit.submit();
          server.paid.add(1001);
          server.paid.add(1002);
          await cubit.recheckAll();
        });
        addTearDown(cubit.close);
        expect(cubit.state.isComplete, isTrue);

        final myTicketsBloc = MyTicketsBloc(
          bookingRepository: _FakeBookingRepo(),
        )..setSession('round-trip-user');
        addTearDown(myTicketsBloc.close);

        await tester.pumpWidget(
          BlocProvider<MyTicketsBloc>.value(
            value: myTicketsBloc,
            child: MaterialApp(
              home: RoundTripBookingScreen(
                selection: RoundTripSelection(
                  request: core.request(),
                  outbound: core.trip(101),
                  inbound: core.trip(102),
                ),
                cubit: cubit,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(RoundTripSuccessView), findsOneWidget);
        expect(myTicketsBloc.state.tickets, hasLength(2));
        expect(find.byType(ReceiptEntryButton), findsNWidgets(2));
      },
    );

    testWidgets(
      'hides QR and ticket details when session changes and renders cleanly at 320dp 2.0x text scale',
      (tester) async {
        tester.view.physicalSize = const Size(640, 1480);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.runAsync(
          () => TokenStorage.saveTokens(accessToken: 'account-a'),
        );
        final myTicketsBloc = MyTicketsBloc(
          bookingRepository: _FakeBookingRepo(),
        )..setSession('a');
        addTearDown(myTicketsBloc.close);

        final outTicket = _issuedTicket(
          id: '2001',
          code: 'TK-LONG-OUTBOUND-2001',
          tripId: 101,
          seat: 'A01',
        );
        final inTicket = _issuedTicket(
          id: '2002',
          code: 'TK-LONG-INBOUND-2002',
          tripId: 102,
          seat: 'B02',
          paid: false,
        );

        await tester.pumpWidget(
          BlocProvider<MyTicketsBloc>.value(
            value: myTicketsBloc,
            child: MaterialApp(
              home: MediaQuery(
                data: const MediaQueryData(
                  textScaler: TextScaler.linear(2.0),
                ),
                child: RoundTripSuccessView(
                  request: core.request(),
                  outbound: BookingFlowState(
                    status: BookingFlowStatus.success,
                    paymentConfirmed: true,
                    createdTickets: [outTicket],
                  ),
                  inbound: BookingFlowState(
                    status: BookingFlowStatus.success,
                    paymentConfirmed: true,
                    createdTickets: [inTicket],
                  ),
                  onOpenMyTickets: () {},
                  onOpenHome: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Zero layout overflow at 320dp 2.0x text scale
        expect(tester.takeException(), isNull);
        // Paid outbound shows QR; unpaid inbound shows fallback notice
        expect(find.byType(QrImageView), findsOneWidget);
        expect(find.byKey(const ValueKey('ticket-qr-2001')), findsOneWidget);
        expect(find.byKey(const ValueKey('ticket-qr-2002')), findsNothing);

        // Session change hides QR & codes immediately
        await tester.runAsync(
          () => TokenStorage.saveTokens(accessToken: 'account-b'),
        );
        myTicketsBloc.setSession('b');
        await tester.pumpAndSettle();

        expect(find.byType(QrImageView), findsNothing);
        expect(find.textContaining('TK-LONG-OUTBOUND-2001'), findsNothing);
        expect(myTicketsBloc.state.tickets, isEmpty);
      },
    );
  });
}
