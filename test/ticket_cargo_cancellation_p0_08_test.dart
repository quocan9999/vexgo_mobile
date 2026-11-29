import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vexgo_app/core/network/api_client.dart';
import 'package:vexgo_app/core/network/api_config.dart';
import 'package:vexgo_app/core/network/api_exceptions.dart';
import 'package:vexgo_app/core/network/api_response.dart';
import 'package:vexgo_app/core/network/token_storage.dart';
import 'package:vexgo_app/data/datasources/remote/ticket_remote_data_source.dart';
import 'package:vexgo_app/data/models/booking_evidence_model.dart';
import 'package:vexgo_app/data/models/ticket_model.dart';
import 'package:vexgo_app/data/repositories/booking_repository.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/my_tickets_bloc.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/my_tickets_event.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/my_tickets_state.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/ticket_read_cubit.dart';
import 'package:vexgo_app/features/user/my_bookings/presentation/screens/ticket_detail_screen.dart';
import 'package:vexgo_app/features/user/my_bookings/presentation/widgets/cancel_ticket_sheet.dart';
import 'package:vexgo_app/features/user/my_bookings/presentation/widgets/guest_cancel_ticket_sheet.dart';

import 'qa/qa_fixtures.dart';

class _CargoCancelRepo extends MockBookingRepository {
  final Map<String, TicketModel> ticketsById = {};
  final List<Map<String, dynamic>> cancelCalls = [];
  Map<String, dynamic>? nextCancelResponse;
  ApiException? nextError;

  void put(TicketModel ticket) {
    ticketsById[ticket.id] = ticket;
  }

  @override
  Future<List<TicketModel>> getMyTickets() async => ticketsById.values.toList();

  @override
  Future<TicketModel?> getTicketById(String id) async => ticketsById[id];

  @override
  Future<TicketModel?> lookupTicket({
    required String ticketCode,
    required String phoneNumber,
  }) async {
    return ticketsById.values.firstWhere((t) => t.ticketCode == ticketCode);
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
    cancelCalls.add({
      'ticketCode': ticketCode,
      'phoneNumber': phoneNumber,
      'reason': reason,
      'expectedCancelFeeRate': expectedCancelFeeRate,
      'ticketCodes': ticketCodes,
      'cargoItemIds': cargoItemIds,
    });
    if (nextError != null) {
      throw nextError!;
    }
    final target = ticketsById.values.firstWhere(
      (t) => t.ticketCode == ticketCode,
    );
    final response =
        nextCancelResponse ??
        {
          'data': {
            'ticketId': target.id,
            'ticketCode': target.ticketCode,
            'cancelledTicketCodes': ticketCodes ?? [target.ticketCode],
            'status': 'HUY',
            'cancelFeeRate': expectedCancelFeeRate,
            'cancelFee': target.cancellation?.cancelFee ?? 25000,
            'refundAmount': target.cancellation?.refundAmount ?? 225000,
            'cargoCancellation': cargoItemIds != null && cargoItemIds.isNotEmpty
                ? {
                    'status': 'MOI_TAO',
                    'cancelledItemIds': cargoItemIds,
                    'remainingItemsCount':
                        target.cargoItems.length - cargoItemIds.length,
                  }
                : {
                    'status': 'DA_HUY',
                    'cancelledItemIds': target.cargoItems
                        .map((i) => i.id)
                        .whereType<int>()
                        .toList(),
                    'remainingItemsCount': 0,
                  },
          },
        };
    ticketsById[target.id] = target.copyWith(
      status: TicketStatus.cancelled,
      rawStatus: 'HUY',
    );
    return response;
  }
}

Map<String, dynamic> _ticketWithCargoJson({
  int ticketId = 91,
  String ticketCode = 'QA-TK-91',
  String seatNumber = 'A01',
  String status = 'DA_DAT',
  String? cargoStatus = 'MOI_TAO',
  String? cargoWaybillCode = 'VD-2026-001',
  int cargoFee = 60000,
  List<Map<String, dynamic>>? cargoItems,
  bool eligible = true,
  String? ineligibleReason,
  List<Map<String, dynamic>>? bookingTickets,
}) {
  return {
    ...qaTicketJson(),
    'ticketId': ticketId,
    'ticketCode': ticketCode,
    'bookingId': 888,
    'bookingCode': 'BOOK-888',
    'seatNumber': seatNumber,
    'status': status,
    'cargoWaybillCode': cargoWaybillCode,
    'cargoStatus': cargoStatus,
    'cargoFee': cargoFee,
    'cargoItems':
        cargoItems ??
        [
          {
            'id': 101,
            'name': 'Vali cỡ lớn',
            'quantity': 1,
            'weight': 12.5,
            'category': 'HANG_NHE',
            'categoryName': 'Hành lý ký gửi',
            'note': 'Hàng dễ vỡ',
          },
          {
            'hangHoaId': 102,
            'name': 'Thùng quà Đà Lạt',
            'quantity': 2,
            'weight': 4.0,
            'category': 'HANG_NHE',
            'categoryName': 'Hàng nhẹ',
          },
        ],
    'cancellation': {
      'eligible': eligible,
      'reason': ?ineligibleReason,
      'cancelFeeRate': eligible ? 0.1 : 0.0,
      'cancelFee': eligible ? 25000 : 0,
      'refundAmount': eligible ? 225000 : 0,
    },
    'bookingTickets': ?bookingTickets,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final fontFile = File('assets/fonts/PlusJakartaSans.ttf');
    if (fontFile.existsSync()) {
      final bytes = fontFile.readAsBytesSync();
      final fontLoader = FontLoader('VexGoJakarta')
        ..addFont(Future.value(ByteData.view(bytes.buffer)));
      await fontLoader.load();
    }
  });

  setUp(() {
    ApiConfig.isDemoMode = false;
    GoogleFonts.config.allowRuntimeFetching = false;
    TokenStorage.setStorageAdapterForTesting(InMemorySecureStorageAdapter());
  });

  tearDown(TokenStorage.resetStorageAdapter);

  group('P0-08 Model Parsing (EvidenceCargo.id, TicketModel cargo fields)', () {
    test(
      'EvidenceCargo parses id from id and hangHoaId and preserves through toJson',
      () {
        final fromId = EvidenceCargo.fromJson({
          'id': 101,
          'name': 'Vali',
          'quantity': 1,
          'weight': 10,
        });
        expect(fromId.id, 101);
        expect(fromId.toJson()['id'], 101);

        final fromHangHoaId = EvidenceCargo.fromJson({
          'hangHoaId': 202,
          'name': 'Xe đạp',
          'quantity': 1,
          'weight': 15.5,
        });
        expect(fromHangHoaId.id, 202);
        expect(EvidenceCargo.fromJson(fromHangHoaId.toJson()), fromHangHoaId);

        final legacy = EvidenceCargo.fromJson({
          'name': 'Gói không id',
          'quantity': 2,
        });
        expect(legacy.id, isNull);
        expect(legacy.toJson().containsKey('id'), isFalse);

        for (final badId in [0, -5, 'abc', 1.5]) {
          expect(
            () => EvidenceCargo.fromJson({
              'id': badId,
              'name': 'Bad',
              'quantity': 1,
            }),
            throwsFormatException,
          );
        }
      },
    );

    test(
      'TicketModel parses cargoWaybillCode, cargoStatus, bookingTickets and CargoCancellationResult',
      () {
        final sibling = _ticketWithCargoJson(
          ticketId: 92,
          ticketCode: 'QA-TK-92',
          seatNumber: 'A02',
        );
        final ticket = TicketModel.fromJson(
          _ticketWithCargoJson(bookingTickets: [_ticketWithCargoJson(), sibling]),
        );

        expect(ticket.cargoWaybillCode, 'VD-2026-001');
        expect(ticket.cargoStatus, 'MOI_TAO');
        expect(ticket.isCargoNew, isTrue);
        expect(ticket.isCargoCancelled, isFalse);
        expect(ticket.cargoItems.map((i) => i.id).toList(), [101, 102]);
        expect(ticket.bookingTickets, hasLength(2));
        expect(ticket.bookingTickets.last.ticketCode, 'QA-TK-92');

        final roundTripped = TicketModel.fromJson(ticket.toJson());
        expect(roundTripped.cargoWaybillCode, 'VD-2026-001');
        expect(roundTripped.cargoStatus, 'MOI_TAO');
        expect(roundTripped.cargoItems, ticket.cargoItems);
        expect(roundTripped.bookingTickets, hasLength(2));
        expect(ticket, isNot(ticket.copyWith(cargoStatus: 'DA_HUY')));

        final cargoCancel = CargoCancellationResult.fromJson({
          'status': 'MOI_TAO',
          'cancelledItemIds': [101],
          'remainingItemsCount': 1,
        });
        expect(cargoCancel.status, 'MOI_TAO');
        expect(cargoCancel.cancelledItemIds, [101]);
        expect(cargoCancel.remainingItemsCount, 1);
        expect(cargoCancel.isFullyCancelled, isFalse);

        final fullCancel = CargoCancellationResult.fromJson({
          'status': 'DA_HUY',
          'cancelledItemIds': [101, 102],
          'remainingItemsCount': 0,
        });
        expect(fullCancel.isFullyCancelled, isTrue);
      },
    );
  });

  group('P0-08 TicketRemoteDataSource.cancelTicket payload', () {
    test(
      'sends deduplicated ticketCodes and cargoItemIds and omits empty arrays',
      () async {
        final sentBodies = <Map<String, dynamic>>[];
        final mockHttp = MockClient((request) async {
          sentBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode({
              'data': {
                'ticketId': 91,
                'ticketCode': 'QA-TK-91',
                'status': 'HUY',
              },
            }),
            200,
          );
        });
        final ds = TicketRemoteDataSourceImpl(
          client: ApiClient(httpClient: mockHttp),
        );

        await ds.cancelTicket(
          ticketCode: 'QA-TK-91',
          phoneNumber: '0901234567',
          reason: 'Đổi kế hoạch',
          expectedCancelFeeRate: 0.1,
          ticketCodes: ['QA-TK-91', ' QA-TK-92 ', 'QA-TK-91'],
          cargoItemIds: [101, 102, 101],
        );

        expect(sentBodies.single['ticketCodes'], ['QA-TK-91', 'QA-TK-92']);
        expect(sentBodies.single['cargoItemIds'], [101, 102]);

        await ds.cancelTicket(
          ticketCode: 'QA-TK-91',
          phoneNumber: '0901234567',
          reason: 'Đổi kế hoạch',
          expectedCancelFeeRate: 0.1,
          ticketCodes: const [],
          cargoItemIds: const [],
        );

        expect(sentBodies.last.containsKey('ticketCodes'), isFalse);
        expect(sentBodies.last.containsKey('cargoItemIds'), isFalse);
      },
    );
  });

  group('P0-08 CancelTicketSheet, GuestCancelTicketSheet & TicketDetailScreen', () {
    testWidgets(
      'CancelTicketSheet warns that MOI_TAO cargo is auto-cancelled when cancelling the last active ticket',
      (tester) async {
        final repo = _CargoCancelRepo();
        final ticket = TicketModel.fromJson(_ticketWithCargoJson());
        repo.put(ticket);
        final bloc = MyTicketsBloc(bookingRepository: repo)..setSession('u1');
        addTearDown(bloc.close);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => CancelTicketSheet.show(context, ticket, bloc),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.textContaining('VD-2026-001'), findsOneWidget);
        expect(find.text('Mới tạo'), findsOneWidget);
        expect(
          find.byKey(const Key('cargo-auto-cancel-warning')),
          findsOneWidget,
        );
        expect(find.textContaining('tự động bị hủy'), findsOneWidget);
        expect(find.byKey(const Key('cargo-cancel-item-101')), findsNothing);

        final checkbox = find.byType(CheckboxListTile);
        await tester.ensureVisible(checkbox);
        await tester.tap(checkbox);
        await tester.pumpAndSettle();

        final submit = find.widgetWithText(FilledButton, 'Xác nhận hủy vé');
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();

        expect(repo.cancelCalls, hasLength(1));
        expect(repo.cancelCalls.single['cargoItemIds'], isNull);
        expect(bloc.state.tickets.single.cargoStatus, 'DA_HUY');
        expect(bloc.state.tickets.single.cargoItems, isEmpty);
      },
    );

    testWidgets(
      'CancelTicketSheet allows selecting cargoItemIds when another active ticket remains in booking',
      (tester) async {
        final repo = _CargoCancelRepo();
        final ticket1 = TicketModel.fromJson(_ticketWithCargoJson());
        final ticket2 = TicketModel.fromJson(
          _ticketWithCargoJson(
            ticketId: 92,
            ticketCode: 'QA-TK-92',
            seatNumber: 'A02',
          ),
        );
        repo.put(ticket1);
        repo.put(ticket2);
        final bloc = MyTicketsBloc(bookingRepository: repo)..setSession('u1');
        addTearDown(bloc.close);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => CancelTicketSheet.show(context, ticket1, bloc),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('cargo-auto-cancel-warning')), findsNothing);
        final item101 = find.byKey(const Key('cargo-cancel-item-101'));
        expect(item101, findsOneWidget);
        await tester.ensureVisible(item101);
        await tester.tap(item101);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('cargo-selected-summary')), findsOneWidget);

        final checkbox = find.byType(CheckboxListTile);
        await tester.ensureVisible(checkbox);
        await tester.tap(checkbox);
        await tester.pumpAndSettle();

        final submit = find.widgetWithText(FilledButton, 'Xác nhận hủy vé');
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();

        expect(repo.cancelCalls, hasLength(1));
        expect(repo.cancelCalls.single['cargoItemIds'], [101]);
        final remainingSibling = bloc.state.tickets.firstWhere(
          (t) => t.id == '92',
        );
        expect(remainingSibling.cargoItems.map((i) => i.id).toList(), [102]);
      },
    );

    testWidgets(
      'CancelTicketSheet ACTIVE_SHIPMENT shows waybill and shortcuts to support and shipments',
      (tester) async {
        final repo = _CargoCancelRepo();
        final blockedTicket = TicketModel.fromJson(
          _ticketWithCargoJson(
            cargoStatus: 'DA_TIEP_NHAN',
            cargoWaybillCode: 'VD-ACTIVE-999',
            eligible: false,
            ineligibleReason: 'ACTIVE_SHIPMENT',
          ),
        );
        repo.put(blockedTicket);
        final bloc = MyTicketsBloc(bookingRepository: repo)..setSession('u1');
        addTearDown(bloc.close);

        String? copied;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String?;
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });

        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, _) => Scaffold(
                body: ElevatedButton(
                  onPressed: () =>
                      CancelTicketSheet.show(context, blockedTicket, bloc),
                  child: const Text('Open'),
                ),
              ),
            ),
            GoRoute(
              path: '/support-chat',
              builder: (_, _) => const Scaffold(body: Text('CSKH Page')),
            ),
            GoRoute(
              path: '/shipments',
              builder: (_, _) => const Scaffold(body: Text('Shipments Page')),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.textContaining('VD-ACTIVE-999'), findsOneWidget);
        expect(find.text('Đã tiếp nhận'), findsOneWidget);

        final lookupBtn = find.byKey(const Key('cargo-lookup-shipment-button'));
        await tester.ensureVisible(lookupBtn);
        await tester.tap(lookupBtn);
        await tester.pumpAndSettle();

        expect(copied, 'VD-ACTIVE-999');
        expect(find.text('Shipments Page'), findsOneWidget);
      },
    );

    testWidgets(
      'GuestCancelTicketSheet selects cargoItemIds when bookingTickets has another active ticket',
      (tester) async {
        final repo = _CargoCancelRepo();
        final siblingJson = _ticketWithCargoJson(
          ticketId: 92,
          ticketCode: 'QA-TK-92',
          seatNumber: 'A02',
        );
        final guestTicket = TicketModel.fromJson(
          _ticketWithCargoJson(
            bookingTickets: [_ticketWithCargoJson(), siblingJson],
          ),
        );
        repo.put(guestTicket);

        final bloc = MyTicketsBloc(bookingRepository: repo, authenticated: false)
          ..setSession(null);
        addTearDown(bloc.close);
        final reader = TicketReadCubit(owner: bloc);
        addTearDown(reader.close);
        await reader.lookup(
          ticketCode: guestTicket.ticketCode,
          phoneNumber: guestTicket.passenger.phone,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: GuestCancelTicketSheet(reader: reader)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('VD-2026-001'), findsOneWidget);
        final item102 = find.byKey(const Key('cargo-cancel-item-102'));
        await tester.ensureVisible(item102);
        await tester.tap(item102);
        await tester.pumpAndSettle();

        final checkbox = find.byType(CheckboxListTile);
        await tester.ensureVisible(checkbox);
        await tester.tap(checkbox);
        await tester.pumpAndSettle();

        final submit = find.widgetWithText(FilledButton, 'Xác nhận hủy vé');
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();

        expect(repo.cancelCalls, hasLength(1));
        expect(repo.cancelCalls.single['cargoItemIds'], [102]);
      },
    );

    testWidgets(
      'TicketDetailScreen displays cargo waybill, status, items and handles narrow 2x text without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(320 * 2, 740 * 2);
        tester.view.devicePixelRatio = 2.0;
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });

        final repo = _CargoCancelRepo();
        final ticket = TicketModel.fromJson(
          _ticketWithCargoJson(
            cargoStatus: 'DANG_VAN_CHUYEN',
            cargoWaybillCode: 'VD-DETAIL-777',
            eligible: false,
            ineligibleReason: 'ACTIVE_SHIPMENT',
          ),
        );
        repo.put(ticket);
        final bloc = MyTicketsBloc(bookingRepository: repo)..setSession('u1');
        addTearDown(bloc.close);

        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => TicketDetailScreen(initialTicket: ticket),
            ),
            GoRoute(
              path: '/support-chat',
              builder: (_, _) => const Scaffold(body: Text('CSKH Detail')),
            ),
            GoRoute(
              path: '/shipments',
              builder: (_, _) => const Scaffold(body: Text('Shipments Detail')),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          BlocProvider.value(
            value: bloc,
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('VD-DETAIL-777'), findsWidgets);
        expect(find.text('Đang vận chuyển'), findsWidgets);
        expect(find.textContaining('Vali cỡ lớn'), findsWidgets);
        expect(tester.takeException(), isNull);

        final supportBtn = find.byKey(const Key('cargo-contact-support-button'));
        await tester.scrollUntilVisible(
          supportBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(supportBtn);
        await tester.pumpAndSettle();

        expect(find.text('CSKH Detail'), findsOneWidget);
      },
    );

    test(
      'MyTicketsBloc surfaces ACTIVE_SHIPMENT backend error clearly without locking uncertain',
      () async {
        final repo = _CargoCancelRepo()
          ..nextError = const ApiException(
            ApiError(
              statusCode: 409,
              errorCode: 'TICKET_CANCELLATION_ACTIVE_SHIPMENT',
              message: 'Đơn có hàng gửi kèm còn hiệu lực.',
            ),
          );
        final ticket = TicketModel.fromJson(_ticketWithCargoJson());
        repo.put(ticket);
        final bloc = MyTicketsBloc(bookingRepository: repo)..setSession('u1');
        await Future<void>.delayed(Duration.zero);

        bloc.add(
          CancelTicketEvent(
            ticketId: ticket.id,
            reason: 'Đổi kế hoạch',
            refundAmount: ticket.cancellation!.refundAmount,
            quotedTicket: ticket,
            sessionGeneration: bloc.sessionGeneration,
            tokenSessionVersion: TokenStorage.sessionVersion,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(bloc.state.cancellationStatus, TicketCancellationStatus.failed);
        expect(
          bloc.state.cancellationMessage,
          contains('hàng gửi kèm còn hiệu lực'),
        );
        expect(bloc.cancellationUncertain(ticket.id), isFalse);
        await bloc.close();
      },
    );
  });
}
