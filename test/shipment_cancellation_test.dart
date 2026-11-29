import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/core/network/token_storage.dart';
import 'package:vexgo_app/features/user/shipments/shipment_flow_cubit.dart';
import 'package:vexgo_app/features/user/shipments/presentation/widgets/shipment_cancellation_section.dart';
import 'package:vexgo_app/l10n/app_localizations.dart';
import 'standalone_shipments_core_test.dart' as fixture;

class CancelServer extends fixture.Server {
  int cancels = 0;
  bool paid = false,
      lose = false,
      wrong = false,
      conflict = false,
      linked = false;
  int partialNewTotalFee = 25000;
  Completer<void>? gate;
  @override
  Future<http.Response> handle(http.Request r) async {
    final path = r.url.path.replaceFirst('/api/v1', '');
    if (path == '/shipments/cancel') {
      requests.add(r);
      cancels++;
      await gate?.future;
      if (linked) {
        return fixture.response({
          'message': 'Hành lý đi kèm vé cần liên hệ nhà xe',
          'error': 'BOOKING_SHIPMENT_TRIP_FIXED',
        }, 409);
      }
      if (conflict) {
        result['status'] = 'DA_TIEP_NHAN';
        return fixture.response({
          'message': 'Hàng đã được tiếp nhận',
          'error': 'SHIPMENT_CANNOT_BE_CANCELLED_ONLINE',
        }, 409);
      }
      final body = jsonDecode(r.body) as Map<String, dynamic>;
      final currentItems = List<Map<String, dynamic>>.from(
        (result['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)),
      );
      final rawIds = (body['itemIds'] as List?)?.cast<int>() ?? const <int>[];
      final rawIndices =
          (body['itemIndices'] as List?)?.cast<int>() ?? const <int>[];
      final effectiveIds = rawIds.isNotEmpty
          ? rawIds
          : [
              for (final idx in rawIndices)
                if (idx >= 0 && idx < currentItems.length)
                  currentItems[idx]['id'] as int,
            ];
      if (effectiveIds.isNotEmpty) {
        final remaining = currentItems
            .where((item) => !effectiveIds.contains(item['id']))
            .toList();
        if (remaining.isNotEmpty) {
          if (lose) throw const SocketException('response lost after commit');
          result['items'] = remaining;
          (result['pricing'] as Map)['totalFee'] = partialNewTotalFee;
          (result['pricing'] as Map)['baseFee'] = partialNewTotalFee;
          return fixture.response({
            'data': {
              'waybillCode': wrong ? 'OTHER-ORDER' : 'WAY-50',
              'status': 'MOI_TAO',
              'updatedAt': fixture.time.toIso8601String(),
              'hasPaidBeforeCancel': false,
              'cancelledItemIds': effectiveIds,
              'remainingItemsCount': remaining.length,
              'newTotalFee': partialNewTotalFee,
              'message':
                  'Đã hủy ${effectiveIds.length} kiện hành lý. Còn lại ${remaining.length} kiện trong đơn.',
            },
          });
        }
      }
      result['status'] = 'DA_HUY';
      if (lose) throw const SocketException('response lost after commit');
      return fixture.response({
        'data': {
          'waybillCode': wrong ? 'OTHER-ORDER' : 'WAY-50',
          'status': 'DA_HUY',
          'updatedAt': fixture.time.toIso8601String(),
          'hasPaidBeforeCancel': paid,
          'message': 'Đã hủy',
        },
      });
    }
    if (path == '/shipments/lookup') {
      requests.add(r);
      return fixture.response({
        'data': {
          ...fixture.lookupJson(method: 'TAI_BEN'),
          'status': result['status'],
          'orderStatus': result['status'] == 'DA_HUY'
              ? 'DA_HUY'
              : 'CHO_THANH_TOAN',
        },
      });
    }
    return super.handle(r);
  }
}

Future<ShipmentFlowCubit> opened(CancelServer s) async {
  final c = ShipmentFlowCubit(
    repository: s.repository,
    now: () => fixture.time,
  );
  await c.openDetail(50);
  return c;
}

Widget host(
  ShipmentFlowCubit c, {
  bool fromLookup = false,
  double scale = 1,
  Locale locale = const Locale('vi'),
}) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: Scaffold(
    body: SingleChildScrollView(
      child: BlocBuilder<ShipmentFlowCubit, ShipmentFlowState>(
        bloc: c,
        builder: (_, state) => ShipmentCancellationSection(
          cubit: c,
          state: state,
          fromLookup: fromLookup,
        ),
      ),
    ),
  ),
);
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocaleController.instance.resetForTesting();
    TokenStorage.setStorageAdapterForTesting(InMemorySecureStorageAdapter());
    await TokenStorage.saveTokens(accessToken: 'cancel-fixture-owner');
  });
  tearDown(() {
    LocaleController.instance.resetForTesting();
    TokenStorage.resetStorageAdapter();
  });
  test(
    'confirmed cancellation updates detail and sends only public customer endpoint',
    () async {
      final s = CancelServer();
      final c = await opened(s);
      addTearDown(c.close);
      await c.cancelShipment(reason: 'Đặt nhầm');
      expect(c.state.record!.status, ShipmentStatus.cancelled);
      expect(s.cancels, 1);
      expect(c.canCancelShipment(), isFalse);
      final req = s.requests.singleWhere((r) => r.url.path.endsWith('/cancel'));
      expect(jsonDecode(req.body), {
        'waybillCode': 'WAY-50',
        'phoneNumber': '+84901234567',
        'reason': 'Đặt nhầm',
      });
      expect(s.requests.any((r) => r.url.path.contains('/admin')), isFalse);
    },
  );
  test(
    'public receiver lookup cancels using the verified phone even after UI input changes',
    () async {
      final s = CancelServer();
      final c = ShipmentFlowCubit(repository: s.repository);
      addTearDown(c.close);
      await c.lookup(waybillCode: 'WAY-50', phone: '0907654321');
      await c.cancelShipment(fromLookup: true);
      expect(
        jsonDecode(
          s.requests.singleWhere((r) => r.url.path.endsWith('/cancel')).body,
        )['phoneNumber'],
        '0907654321',
      );
      expect(c.state.lookup!.status, ShipmentStatus.cancelled);
    },
  );
  test('accepted and unknown statuses cannot send a cancellation', () async {
    for (final status in [
      'DA_TIEP_NHAN',
      'DANG_VAN_CHUYEN',
      'DA_GIAO',
      'DA_HUY',
      'FUTURE_STATUS',
    ]) {
      final s = CancelServer()..result['status'] = status;
      final c = await opened(s);
      await c.cancelShipment();
      expect(s.cancels, 0);
      await c.close();
    }
  });
  test(
    'legacy BOOKING_SHIPMENT_TRIP_FIXED does not permanently lock standalone cancellation',
    () async {
      final s = CancelServer()..linked = true;
      final c = await opened(s);
      addTearDown(c.close);
      await c.cancelShipment();
      expect(c.state.record!.status, ShipmentStatus.created);
      expect(c.canCancelShipment(), isTrue);
      s.linked = false;
      await c.cancelShipment();
      expect(s.cancels, 2);
      expect(c.state.record!.status, ShipmentStatus.cancelled);
    },
  );
  test('single flight blocks double tap and detail navigation', () async {
    final s = CancelServer()..gate = Completer<void>();
    final c = await opened(s);
    addTearDown(c.close);
    final task = c.cancelShipment();
    await Future<void>.delayed(Duration.zero);
    await c.cancelShipment();
    await c.openDetail(51);
    expect(s.cancels, 1);
    s.gate!.complete();
    await task;
    expect(c.state.record!.status, ShipmentStatus.cancelled);
  });
  test(
    'lost response locks retry; read-only lookup recovers authoritative cancelled status',
    () async {
      final s = CancelServer()..lose = true;
      final c = await opened(s);
      addTearDown(c.close);
      await c.cancelShipment();
      expect(c.state.cancellationUncertain, isTrue);
      await c.cancelShipment();
      expect(s.cancels, 1);
      await c.refreshCancellationStatus();
      expect(c.state.record!.status, ShipmentStatus.cancelled);
      expect(c.state.cancellationUncertain, isFalse);
      expect(s.cancels, 1);
    },
  );
  test(
    'wrong acknowledgement never claims success and keeps recovery available',
    () async {
      final s = CancelServer()..wrong = true;
      final c = await opened(s);
      addTearDown(c.close);
      await c.cancelShipment();
      expect(c.state.record!.status, ShipmentStatus.created);
      expect(c.state.cancellation, isNull);
      expect(c.state.cancellationUncertain, isTrue);
    },
  );
  test('conflict reloads status and removes stale cancel action', () async {
    final s = CancelServer()..conflict = true;
    final c = await opened(s);
    addTearDown(c.close);
    await c.cancelShipment();
    expect(c.state.record!.status, ShipmentStatus.accepted);
    expect(c.canCancelShipment(), isFalse);
    expect(c.state.cancellation, isNull);
  });
  test(
    'late acknowledgement cannot restore data after account switch',
    () async {
      final s = CancelServer()..gate = Completer<void>();
      final c = await opened(s);
      addTearDown(c.close);
      final task = c.cancelShipment();
      await Future<void>.delayed(Duration.zero);
      await TokenStorage.clearTokens();
      s.gate!.complete();
      await task;
      expect(c.state.phase, ShipmentCreationPhase.invalidated);
      expect(c.state.record, isNull);
      expect(c.state.cancellation, isNull);
    },
  );
  test('reason beyond 255 chars is rejected before POST', () async {
    final s = CancelServer();
    final c = await opened(s);
    addTearDown(c.close);
    await c.cancelShipment(reason: 'x' * 256);
    expect(s.cancels, 0);
    expect(c.state.cancellationError, isNotNull);
  });
  testWidgets(
    'confirmation can keep order; confirmed paid cancellation shows support guidance',
    (t) async {
      final s = CancelServer()..paid = true;
      late ShipmentFlowCubit c;
      await t.runAsync(() async {
        c = await opened(s);
      });
      addTearDown(c.close);
      await t.pumpWidget(host(c));
      await t.tap(find.byKey(const ValueKey('shipment-detail-cancel')));
      await t.pumpAndSettle();
      await t.tap(find.text('Giữ đơn'));
      await t.pumpAndSettle();
      expect(s.cancels, 0);
      await t.tap(find.byKey(const ValueKey('shipment-detail-cancel')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('shipment-cancel-confirm')));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pumpAndSettle();
      expect(c.state.record!.status, ShipmentStatus.cancelled);
      expect(find.textContaining('liên hệ nhà xe'), findsOneWidget);
    },
  );
  testWidgets(
    'open cancellation dialog removes old content after session changes',
    (t) async {
      final s = CancelServer();
      late ShipmentFlowCubit c;
      await t.runAsync(() async {
        c = await opened(s);
      });
      addTearDown(c.close);
      await t.pumpWidget(host(c));
      await t.tap(find.byKey(const ValueKey('shipment-detail-cancel')));
      await t.pumpAndSettle();
      await t.runAsync(TokenStorage.clearTokens);
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('shipment-cancel-confirm')),
        findsNothing,
      );
      expect(find.textContaining('WAY-50'), findsNothing);
      expect(s.cancels, 0);
    },
  );
  testWidgets('confirmation scrolls with large text and landscape keyboard', (
    t,
  ) async {
    t.view.physicalSize = const Size(640, 360);
    t.view.devicePixelRatio = 1;
    t.view.viewInsets = const FakeViewPadding(bottom: 150);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetViewInsets);
    final s = CancelServer();
    late ShipmentFlowCubit c;
    await t.runAsync(() async {
      c = await opened(s);
    });
    addTearDown(c.close);
    await t.pumpWidget(host(c, scale: 2));
    await t.tap(find.byKey(const ValueKey('shipment-detail-cancel')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.ensureVisible(
      find.byKey(const ValueKey('shipment-cancel-confirm')),
    );
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'English cancel dialog opens without crash, supports Other custom reason, and submits trimmed text',
    (t) async {
      final s = CancelServer();
      late ShipmentFlowCubit c;
      await t.runAsync(() async {
        c = await opened(s);
      });
      addTearDown(c.close);
      await t.pumpWidget(host(c, locale: const Locale('en')));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const ValueKey('shipment-detail-cancel')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('Shipping no longer needed'), findsOneWidget);
      expect(find.byKey(const ValueKey('shipment-cancel-reason')), findsNothing);

      await t.tap(
        find.byKey(const ValueKey('shipment-cancel-reason-dropdown')),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Other').last);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);

      final otherField = find.byKey(const ValueKey('shipment-cancel-reason'));
      expect(otherField, findsOneWidget);
      await t.enterText(otherField, '  Change delivery plan  ');
      await t.pumpAndSettle();

      await t.tap(find.byKey(const ValueKey('shipment-cancel-confirm')));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      expect(c.state.record!.status, ShipmentStatus.cancelled);
      final req = s.requests.singleWhere((r) => r.url.path.endsWith('/cancel'));
      expect(jsonDecode(req.body)['reason'], 'Change delivery plan');
    },
  );
  testWidgets(
    'Vietnamese cancel dialog supports Other custom reason and submits trimmed text',
    (t) async {
      final s = CancelServer();
      late ShipmentFlowCubit c;
      await t.runAsync(() async {
        c = await opened(s);
      });
      addTearDown(c.close);
      await t.pumpWidget(host(c, locale: const Locale('vi')));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const ValueKey('shipment-detail-cancel')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('Không còn nhu cầu gửi hàng'), findsOneWidget);
      expect(find.byKey(const ValueKey('shipment-cancel-reason')), findsNothing);

      await t.tap(
        find.byKey(const ValueKey('shipment-cancel-reason-dropdown')),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Khác').last);
      await t.pumpAndSettle();

      final otherField = find.byKey(const ValueKey('shipment-cancel-reason'));
      expect(otherField, findsOneWidget);
      await t.enterText(otherField, '  Đổi kế hoạch gửi hàng  ');
      await t.pumpAndSettle();

      await t.tap(find.byKey(const ValueKey('shipment-cancel-confirm')));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      expect(c.state.record!.status, ShipmentStatus.cancelled);
      final req = s.requests.singleWhere((r) => r.url.path.endsWith('/cancel'));
      expect(jsonDecode(req.body)['reason'], 'Đổi kế hoạch gửi hàng');
    },
  );
  testWidgets(
    'English cancel dialog submits localized preset reason when not Other',
    (t) async {
      final s = CancelServer();
      late ShipmentFlowCubit c;
      await t.runAsync(() async {
        c = await opened(s);
      });
      addTearDown(c.close);
      await t.pumpWidget(host(c, locale: const Locale('en')));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const ValueKey('shipment-detail-cancel')));
      await t.pumpAndSettle();
      await t.tap(
        find.byKey(const ValueKey('shipment-cancel-reason-dropdown')),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Incorrect shipment details').last);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('shipment-cancel-reason')), findsNothing);

      await t.tap(find.byKey(const ValueKey('shipment-cancel-confirm')));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      expect(c.state.record!.status, ShipmentStatus.cancelled);
      final req = s.requests.singleWhere((r) => r.url.path.endsWith('/cancel'));
      expect(jsonDecode(req.body)['reason'], 'Incorrect shipment details');
    },
  );

  group('P1-15 partial item cancellation & P1-25 error localization', () {
    Map<String, dynamic> twoItemReceipt() => {
      ...fixture.receipt(),
      'pricing': <String, dynamic>{
        'baseFee': 80000,
        'serviceFee': 0,
        'discount': 0,
        'totalFee': 80000,
      },
      'items': [
        {
          'id': 1,
          'name': 'Thùng trái cây',
          'quantity': 1,
          'weight': 5,
          'category': 'Hàng nhẹ',
          'dimensions': null,
          'note': null,
        },
        {
          'id': 2,
          'name': 'Tài liệu',
          'quantity': 2,
          'weight': 1.5,
          'category': 'Bưu phẩm',
          'dimensions': null,
          'note': null,
        },
      ],
    };

    test(
      'ShipmentCancellation.fromJson supports MOI_TAO partial cancellation and fails closed when malformed',
      () {
        final partial = ShipmentCancellation.fromJson({
          'waybillCode': 'WAY-50',
          'status': 'MOI_TAO',
          'updatedAt': fixture.time.toIso8601String(),
          'hasPaidBeforeCancel': false,
          'cancelledItemIds': [101],
          'remainingItemsCount': 2,
          'newTotalFee': 45000,
          'message': 'Đã hủy 1 kiện.',
        });
        expect(partial.status, ShipmentStatus.created);
        expect(partial.isPartial, isTrue);
        expect(partial.cancelledItemIds, [101]);
        expect(partial.remainingItemsCount, 2);
        expect(partial.newTotalFee, 45000);

        expect(
          () => ShipmentCancellation.fromJson({
            'waybillCode': 'WAY-50',
            'status': 'MOI_TAO',
            'updatedAt': fixture.time.toIso8601String(),
            'hasPaidBeforeCancel': false,
            'cancelledItemIds': <int>[],
            'remainingItemsCount': 1,
            'newTotalFee': 20000,
            'message': 'Malformed empty ids',
          }),
          throwsFormatException,
        );

        expect(
          () => ShipmentCancellation.fromJson({
            'waybillCode': 'WAY-50',
            'status': 'MOI_TAO',
            'updatedAt': fixture.time.toIso8601String(),
            'hasPaidBeforeCancel': false,
            'cancelledItemIds': [101],
            'remainingItemsCount': 0,
            'newTotalFee': 20000,
            'message': 'Malformed remaining count',
          }),
          throwsFormatException,
        );
      },
    );

    test(
      'RealShipmentRepository.cancel sends deduped itemIds/itemIndices and rejects invalid values',
      () async {
        final s = CancelServer()
          ..result = twoItemReceipt()
          ..partialNewTotalFee = 30000;
        final partial = await s.repository.cancel(
          waybillCode: 'WAY-50',
          phone: '0901234567',
          itemIds: [1, 1],
        );
        expect(partial.status, ShipmentStatus.created);
        expect(partial.cancelledItemIds, [1]);
        expect(partial.newTotalFee, 30000);
        final req1 = jsonDecode(
          s.requests.lastWhere((r) => r.url.path.endsWith('/cancel')).body,
        );
        expect(req1['itemIds'], [1]);
        expect(req1.containsKey('itemIndices'), isFalse);

        final s2 = CancelServer()
          ..result = twoItemReceipt()
          ..partialNewTotalFee = 50000;
        final byIndex = await s2.repository.cancel(
          waybillCode: 'WAY-50',
          phone: '0901234567',
          itemIndices: [0, 0],
        );
        expect(byIndex.cancelledItemIds, [1]);
        final req2 = jsonDecode(
          s2.requests.lastWhere((r) => r.url.path.endsWith('/cancel')).body,
        );
        expect(req2['itemIndices'], [0]);

        await expectLater(
          s.repository.cancel(
            waybillCode: 'WAY-50',
            phone: '0901234567',
            itemIds: [0],
          ),
          throwsArgumentError,
        );
        await expectLater(
          s.repository.cancel(
            waybillCode: 'WAY-50',
            phone: '0901234567',
            itemIndices: [-1],
          ),
          throwsArgumentError,
        );
      },
    );

    test(
      'cubit partial cancellation updates items & fee, keeps MOI_TAO cancellable, then allows full cancellation',
      () async {
        final s = CancelServer()
          ..result = twoItemReceipt()
          ..partialNewTotalFee = 30000;
        final c = await opened(s);
        addTearDown(c.close);

        expect(c.state.record!.items.length, 2);
        expect(c.state.record!.totalFee, 80000);

        await c.cancelShipment(itemIds: [1], reason: 'Gửi nhầm 1 kiện');
        expect(c.state.record!.status, ShipmentStatus.created);
        expect(c.state.record!.items.map((e) => e.id).toList(), [2]);
        expect(c.state.record!.totalFee, 30000);
        expect(c.state.record!.baseFee, 30000);
        expect(c.state.cancellation!.isPartial, isTrue);
        expect(c.canCancelShipment(), isTrue);

        // Second cancellation cancels remaining shipment completely.
        await c.cancelShipment(reason: 'Hủy nốt');
        expect(c.state.record!.status, ShipmentStatus.cancelled);
        expect(c.canCancelShipment(), isFalse);
        expect(s.cancels, 2);
      },
    );

    testWidgets(
      'multi-item cancel dialog supports partial item selection in EN, blocks empty selection, and displays partial summary',
      (t) async {
        final s = CancelServer()
          ..result = twoItemReceipt()
          ..partialNewTotalFee = 30000;
        late ShipmentFlowCubit c;
        await t.runAsync(() async {
          c = await opened(s);
        });
        addTearDown(c.close);

        await t.pumpWidget(host(c, locale: const Locale('en')));
        await t.pumpAndSettle();

        await t.tap(find.byKey(const ValueKey('shipment-detail-cancel')));
        await t.pumpAndSettle();
        expect(find.text('Select items to cancel'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('shipment-cancel-item-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('shipment-cancel-item-2')),
          findsOneWidget,
        );
        expect(find.text('The entire shipment will be cancelled.'), findsOneWidget);

        // Uncheck both items -> confirm button disabled and validation message shown
        await t.tap(find.byKey(const ValueKey('shipment-cancel-item-1')));
        await t.tap(find.byKey(const ValueKey('shipment-cancel-item-2')));
        await t.pumpAndSettle();
        expect(
          find.text('Select at least one item to cancel.'),
          findsOneWidget,
        );
        final confirmDisabled = t.widget<FilledButton>(
          find.byKey(const ValueKey('shipment-cancel-confirm')),
        );
        expect(confirmDisabled.onPressed, isNull);

        // Re-check only item 1 -> partial summary shown & itemIds: [1] submitted
        await t.tap(find.byKey(const ValueKey('shipment-cancel-item-1')));
        await t.pumpAndSettle();
        expect(
          find.text(
            'Cancelling 1 selected item(s); keeping 1 item(s) with recalculated fee.',
          ),
          findsOneWidget,
        );

        await t.tap(find.byKey(const ValueKey('shipment-cancel-confirm')));
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pumpAndSettle();

        expect(t.takeException(), isNull);
        final req = s.requests.singleWhere((r) => r.url.path.endsWith('/cancel'));
        expect(jsonDecode(req.body)['itemIds'], [1]);
        expect(c.state.record!.status, ShipmentStatus.created);
        expect(c.state.record!.items.length, 1);
        expect(
          find.byKey(const ValueKey('shipment-partial-cancel-summary')),
          findsOneWidget,
        );
        expect(find.textContaining('Cancelled 1 item(s)'), findsOneWidget);
        // Cancel button remains available for the remaining item
        expect(
          find.byKey(const ValueKey('shipment-detail-cancel')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'single-item cancel dialog does not show item selection checkboxes',
      (t) async {
        final s = CancelServer();
        late ShipmentFlowCubit c;
        await t.runAsync(() async {
          c = await opened(s);
        });
        addTearDown(c.close);

        await t.pumpWidget(host(c, locale: const Locale('en')));
        await t.pumpAndSettle();

        await t.tap(find.byKey(const ValueKey('shipment-detail-cancel')));
        await t.pumpAndSettle();

        expect(find.text('Select items to cancel'), findsNothing);
        expect(
          find.byKey(const ValueKey('shipment-cancel-item-1')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'cancellation section localizes cubit errors in English under Locale(en)',
      (t) async {
        final s = CancelServer()..lose = true;
        late ShipmentFlowCubit c;
        await t.runAsync(() async {
          c = await opened(s);
        });
        addTearDown(c.close);

        await t.runAsync(() => c.cancelShipment());
        await t.pumpWidget(host(c, locale: const Locale('en')));
        await t.pumpAndSettle();

        expect(
          find.text(
            'Cancellation is unconfirmed. Check status; do not resubmit.',
          ),
          findsOneWidget,
        );
      },
    );
  });
}
