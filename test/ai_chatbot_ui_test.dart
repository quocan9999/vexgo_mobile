import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vexgo_app/app/routes.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/core/network/api_client.dart';
import 'package:vexgo_app/core/network/token_storage.dart';
import 'package:vexgo_app/data/models/city_model.dart';
import 'package:vexgo_app/data/models/operator_model.dart';
import 'package:vexgo_app/data/models/popular_route_model.dart';
import 'package:vexgo_app/data/models/trip_model.dart';
import 'package:vexgo_app/data/repositories/ai_chatbot_repository.dart';
import 'package:vexgo_app/data/repositories/trip_repository.dart';
import 'package:vexgo_app/features/user/ai_chatbot/ai_chatbot_cubit.dart';
import 'package:vexgo_app/features/user/ai_chatbot/presentation/screens/ai_chatbot_screen.dart';
import 'package:vexgo_app/features/user/ai_chatbot/presentation/widgets/ai_chatbot_entry_card.dart';
import 'package:vexgo_app/l10n/app_localizations.dart';

const _sessionToken = 'ab12cd34-1234-4567-8901-123456789012';

http.Response _ok(Object? data, [int status = 200]) => http.Response(
  jsonEncode({'data': data}),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response _fail(
  int status, {
  String message = 'sensitive-internal-trace',
}) => http.Response(
  jsonEncode({
    'statusCode': status,
    'error': status == 404 ? 'SESSION_NOT_FOUND' : 'SERVER_ERR',
    'message': message,
  }),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, Object?> _replyPayload({
  String session = _sessionToken,
  String reply =
      'Hành khách được miễn phí 1 kiện xách tay theo hạn mức chuyến.',
  bool handoff = false,
  List<Object?> citations = const [],
  List<Object?> suggestedTrips = const [],
  List<Object?> suggestedReturnTrips = const [],
  bool isRoundTrip = false,
  String? roundTripBookingUrl,
  List<String> suggestedQuestions = const [],
}) => {
  'sessionToken': session,
  'reply': reply,
  'intent': 'POLICY',
  'citations': citations,
  'suggestedTrips': suggestedTrips,
  if (suggestedReturnTrips.isNotEmpty || isRoundTrip)
    'suggestedReturnTrips': suggestedReturnTrips,
  if (isRoundTrip) 'isRoundTrip': isRoundTrip,
  'roundTripBookingUrl': ?roundTripBookingUrl,
  'suggestedQuestions': suggestedQuestions,
  'requiresHumanHandoff': handoff,
  'latencyMs': 24,
  if (handoff) 'handoffReason': 'EXPLICIT_HUMAN_REQUEST',
};

Map<String, Object?> _citationPayload({
  String code = 'POL-LUG-01',
  String title = 'Quy định hành lý đi kèm 2026',
  String path = 'Chính sách hành khách > Mục 2.1 Hành lý xách tay',
}) => {
  'documentCode': code,
  'title': title,
  'hierarchyPath': path,
  'relevanceScore': 0.94,
};

Map<String, Object?> _tripPayload({
  int tripId = 833,
  int? price,
  String? arrivalTime = '05:30',
}) => {
  'tripId': tripId,
  'code': 'VG-833',
  'operator': 'Phương Trang',
  'origin': 'TP. Hồ Chí Minh',
  'destination': 'Đà Lạt',
  'departureDate': '2026-11-15',
  'departureTime': '22:00',
  'arrivalTime': arrivalTime,
  'vehicleType': 'Giường nằm Limousine 34 phòng',
  'price': price,
  'availableSeats': 5,
  'bookingUrl': '/trips/833',
};

class _FakeTripRepository implements TripRepository {
  final Map<String, TripModel?> tripsById = {};
  final Map<String, Completer<TripModel?>> pendingById = {};
  bool shouldThrow = false;
  final List<String> requestedIds = [];

  @override
  Future<TripModel?> getTripById(String id) async {
    requestedIds.add(id);
    if (pendingById.containsKey(id)) {
      return pendingById[id]!.future;
    }
    if (shouldThrow) {
      throw Exception('trip-lookup-failed');
    }
    return tripsById[id];
  }

  @override
  Future<List<CityModel>> getCities() async => const [];

  @override
  Future<List<OperatorModel>> getOperators() async => const [];

  @override
  Future<List<PopularRouteModel>> getPopularRoutes() async => const [];

  @override
  Future<List<TripModel>> searchTrips({
    required String fromCityId,
    required String toCityId,
    String? date,
  }) async => const [];
}

TripModel _verifiedTripModel(
  int id, {
  String? rawDepartureTime = '2026-11-15T15:00:00.000Z',
}) => TripModel(
  id: id.toString(),
  operatorId: 'op-1',
  operatorName: 'Phương Trang',
  vehicleType: 'Giường nằm Limousine 34 phòng',
  fromCityId: 'HCM',
  fromCityName: 'TP. Hồ Chí Minh',
  toCityId: 'DL',
  toCityName: 'Đà Lạt',
  departureTime: '22:00',
  arrivalTime: '05:30',
  rawDepartureTime: rawDepartureTime,
  duration: '7h30m',
  pickupPoint: 'Bến xe Miền Đông',
  pickupAddress: '292 Đinh Bộ Lĩnh',
  dropoffPoint: 'Bến xe Liên Tỉnh Đà Lạt',
  dropoffAddress: '01 Tô Hiến Thành',
  originalPrice: 320000,
  discountPrice: 320000,
  availableSeats: 5,
  totalSeats: 34,
  seatLayoutType: 'sleeper_34',
  rating: 4.8,
  reviewCount: 120,
);

RealAiChatbotRepository _makeRepo(
  Future<http.Response> Function(http.Request) handler,
) =>
    RealAiChatbotRepository(client: ApiClient(httpClient: MockClient(handler)));

void main() {
  setUp(() {
    TokenStorage.setStorageAdapterForTesting(InMemorySecureStorageAdapter());
  });

  tearDown(TokenStorage.resetStorageAdapter);

  group(
    'AI Chatbot UI - Suggestions, Exchanges, Pending, Citations, Trips, Handoff',
    () {
      testWidgets(
        '1. Loads initial suggestions, handles suggestion error + retry without blocking manual send, and tapping suggestion sends question',
        (tester) async {
          var failSuggestions = true;
          final repo = _makeRepo((req) async {
            if (req.url.path.endsWith('/suggestions')) {
              if (failSuggestions) return _fail(500);
              return _ok([
                {
                  'id': 'sug-1',
                  'category': 'LUGGAGE',
                  'question': 'Hành lý xách tay miễn phí bao nhiêu kg?',
                  'description': 'Quy định số kiện và cân nặng miễn phí.',
                },
              ]);
            }
            return _ok(_replyPayload());
          });

          await tester.pumpWidget(
            MaterialApp(home: AiChatbotScreen(repository: repo)),
          );
          await tester.pumpAndSettle();

          // Suggestion error is shown with Retry button, but composer is still usable
          expect(
            find.byKey(const Key('ai-chatbot-suggestions-error')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('ai-chatbot-suggestions-retry-btn')),
            findsOneWidget,
          );

          // Retry suggestions -> succeeds and renders suggestion card
          failSuggestions = false;
          await tester.tap(
            find.byKey(const Key('ai-chatbot-suggestions-retry-btn')),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('ai-chatbot-suggestion-card-0')),
            findsOneWidget,
          );
          expect(find.text('Hành lý'), findsOneWidget);
          expect(
            find.text('Hành lý xách tay miễn phí bao nhiêu kg?'),
            findsOneWidget,
          );

          // Tap suggestion card -> sends and displays user + AI bubbles, never renders sessionToken
          await tester.tap(
            find.byKey(const Key('ai-chatbot-suggestion-card-0')),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('ai-chatbot-user-bubble-0')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('ai-chatbot-assistant-bubble-0')),
            findsOneWidget,
          );
          expect(
            find.text(
              'Hành khách được miễn phí 1 kiện xách tay theo hạn mức chuyến.',
            ),
            findsOneWidget,
          );
          expect(find.textContaining(_sessionToken), findsNothing);
        },
      );

      testWidgets(
        '2. Pending state locks send button, allows editing a new draft during in-flight POST, preserves new draft on ACK, and never leaks raw server errors',
        (tester) async {
          final sendCompleter = Completer<http.Response>();
          var callCount = 0;
          final repo = _makeRepo((req) async {
            if (req.url.path.endsWith('/suggestions')) return _ok(const []);
            if (callCount++ == 0) return sendCompleter.future;
            return _fail(429, message: 'internal-rate-limiter-stack-trace');
          });

          await tester.pumpWidget(
            MaterialApp(home: AiChatbotScreen(repository: repo)),
          );
          await tester.pumpAndSettle();

          // Type first question and tap Send
          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Câu hỏi đầu tiên',
          );
          await tester.pump();

          final sendBtn = find.byKey(const ValueKey('ai-chatbot-send-btn'));
          await tester.tap(sendBtn);
          await tester.pump();

          // Pending exchange and typing indicator are visible; send button is disabled
          expect(
            find.byKey(const Key('ai-chatbot-pending-exchange')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('ai-chatbot-typing-indicator')),
            findsOneWidget,
          );
          expect(find.text('Trợ lý AI đang trả lời…'), findsOneWidget);
          expect(tester.widget<IconButton>(sendBtn).onPressed, isNull);

          // User edits composer while first POST is still in-flight
          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Câu hỏi thứ hai đang gõ dở',
          );
          await tester.pump();

          // Pending bubble still displays the sent question ('Câu hỏi đầu tiên')
          expect(find.text('Câu hỏi đầu tiên'), findsOneWidget);

          // Complete first POST -> exchange is added AND new draft ('Câu hỏi thứ hai đang gõ dở') is preserved
          sendCompleter.complete(
            _ok(_replyPayload(reply: 'Phản hồi cho câu đầu tiên')),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('ai-chatbot-user-bubble-0')),
            findsOneWidget,
          );
          expect(find.text('Phản hồi cho câu đầu tiên'), findsOneWidget);
          final textField = tester.widget<TextField>(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
          );
          expect(textField.controller?.text, 'Câu hỏi thứ hai đang gõ dở');

          // Send second question -> receives 429; draft is retained and raw server message is NOT rendered
          await tester.tap(sendBtn);
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('ai-chatbot-error-banner')),
            findsOneWidget,
          );
          expect(find.textContaining('Bạn đang gửi quá nhanh'), findsOneWidget);
          expect(
            find.textContaining('internal-rate-limiter-stack-trace'),
            findsNothing,
          );
          expect(textField.controller?.text, 'Câu hỏi thứ hai đang gõ dở');
        },
      );

      testWidgets(
        '3. Expandable citations, suggested trips with null price ("Chưa có giá"), and verified trip navigation via TripRepository.getTripById',
        (tester) async {
          final fakeTrips = _FakeTripRepository()
            ..tripsById['833'] = _verifiedTripModel(833);
          TripModel? navigatedTrip;
          DateTime? navigatedDate;

          final repo = _makeRepo((req) async {
            if (req.url.path.endsWith('/suggestions')) return _ok(const []);
            return _ok(
              _replyPayload(
                citations: [_citationPayload()],
                suggestedTrips: [
                  _tripPayload(tripId: 833, price: null, arrivalTime: null),
                  _tripPayload(
                    tripId: 834,
                    price: 320000,
                    arrivalTime: '05:30',
                  ),
                ],
                suggestedQuestions: const [
                  'Chuyến này có nhận gửi xe máy không?',
                ],
              ),
            );
          });

          await tester.pumpWidget(
            MaterialApp(
              home: AiChatbotScreen(
                repository: repo,
                tripRepository: fakeTrips,
                onOpenVerifiedTrip: (trip, date) {
                  navigatedTrip = trip;
                  navigatedDate = date;
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Tìm chuyến đi Đà Lạt tối nay',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();

          // Citations collapsed initially -> expand to view documentCode, title, hierarchyPath
          final citationToggle = find.byKey(
            const Key('ai-chatbot-citations-toggle-0'),
          );
          expect(citationToggle, findsOneWidget);
          expect(find.text('POL-LUG-01'), findsNothing);

          await Scrollable.ensureVisible(
            tester.element(citationToggle),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(citationToggle);
          await tester.pumpAndSettle();

          expect(find.text('POL-LUG-01'), findsOneWidget);
          expect(find.text('Quy định hành lý đi kèm 2026'), findsOneWidget);
          expect(
            find.text('Chính sách hành khách > Mục 2.1 Hành lý xách tay'),
            findsOneWidget,
          );

          // Collapse citations again
          await Scrollable.ensureVisible(
            tester.element(citationToggle),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(citationToggle);
          await tester.pumpAndSettle();
          expect(find.text('POL-LUG-01'), findsNothing);

          // Suggested Trip 0 has price == null -> renders "Chưa có giá"
          expect(
            find.byKey(const Key('ai-chatbot-trip-price-0-0')),
            findsOneWidget,
          );
          expect(find.text('Chưa có giá'), findsOneWidget);
          // Suggested Trip 1 has price == 320000 -> renders formatted currency
          expect(find.textContaining('320.000'), findsOneWidget);

          // Tap "Xem & chọn chuyến" on Trip 0 (id: 833) -> verifies via TripRepository.getTripById('833')
          final selectTrip0 = find.byKey(
            const Key('ai-chatbot-trip-select-btn-0-0'),
          );
          await Scrollable.ensureVisible(
            tester.element(selectTrip0),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(selectTrip0);
          await tester.pumpAndSettle();

          expect(fakeTrips.requestedIds, ['833']);
          expect(navigatedTrip?.id, '833');
          expect(navigatedDate, DateTime.parse('2026-11-15'));

          // Tap Trip 1 (id: 834, which returns null from fakeTrips) -> shows safe error banner without navigating
          final selectTrip1 = find.byKey(
            const Key('ai-chatbot-trip-select-btn-0-1'),
          );
          await Scrollable.ensureVisible(
            tester.element(selectTrip1),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(selectTrip1);
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('ai-chatbot-trip-error-banner')),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        '4. Human handoff CTA does not auto-navigate; only navigates when user explicitly taps "Chat với nhân viên"',
        (tester) async {
          var supportChatOpened = 0;
          final repo = _makeRepo((req) async {
            if (req.url.path.endsWith('/suggestions')) return _ok(const []);
            return _ok(
              _replyPayload(
                reply: 'Tôi sẽ chuyển bạn sang bộ phận CSKH.',
                handoff: true,
              ),
            );
          });

          await tester.pumpWidget(
            MaterialApp(
              home: AiChatbotScreen(
                repository: repo,
                onOpenSupportChat: () => supportChatOpened++,
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Cho tôi gặp nhân viên tổng đài',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();

          // Handoff card is shown, but supportChatOpened is still 0 (no auto-redirect)
          expect(
            find.byKey(const Key('ai-chatbot-handoff-card-0')),
            findsOneWidget,
          );
          expect(
            find.textContaining('chưa tự động kết nối hay gửi nội dung'),
            findsOneWidget,
          );
          expect(supportChatOpened, 0);

          // User explicitly taps "Chat với nhân viên"
          final handoffBtn = find.byKey(const Key('ai-chatbot-handoff-btn-0'));
          await Scrollable.ensureVisible(
            tester.element(handoffBtn),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(handoffBtn);
          await tester.pumpAndSettle();

          expect(supportChatOpened, 1);
        },
      );
    },
  );

  group(
    'AI Chatbot UI - Uncertain State, Read-Only History, Session Isolation & Responsive QA',
    () {
      testWidgets(
        '5. Uncertain state locks send, preserves draft, reads history without unlocking uncertain, and supports starting new conversation with or without draft',
        (tester) async {
          var postCall = 0;
          var historyNotFound = false;
          final repo = _makeRepo((req) async {
            if (req.url.path.endsWith('/suggestions')) return _ok(const []);
            if (req.method == 'POST') {
              postCall++;
              if (postCall == 1) {
                return _ok(_replyPayload(reply: 'Câu trả lời số 1'));
              }
              return _fail(500);
            }
            // GET history
            if (historyNotFound) return _fail(404);
            return _ok({
              'sessionToken': _sessionToken,
              'status': 'ACTIVE',
              'messages': [
                {
                  'id': 10,
                  'role': 'ASSISTANT',
                  'content': 'Câu trả lời số 1 đã lưu trên máy chủ',
                  'createdAt': '2026-11-08T10:30:00Z',
                  'requiresHumanHandoff': false,
                  'citations': null,
                  'toolCalls': null,
                },
              ],
            });
          });

          await tester.pumpWidget(
            MaterialApp(home: AiChatbotScreen(repository: repo)),
          );
          await tester.pumpAndSettle();

          // 1st POST succeeds -> sessionToken is acquired
          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Câu hỏi 1',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();

          // 2nd POST fails with 500 -> uncertain state
          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Câu hỏi 2 bị gián đoạn',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('ai-chatbot-uncertain-banner')),
            findsOneWidget,
          );
          // Send button is locked while uncertain
          final sendBtn = find.byKey(const ValueKey('ai-chatbot-send-btn'));
          expect(tester.widget<IconButton>(sendBtn).onPressed, isNull);

          // Tap "Kiểm tra phản hồi đã lưu" -> loads read-only history without dropping local exchanges or unlocking uncertain
          final readHistoryBtn = find.byKey(
            const Key('ai-chatbot-uncertain-history-btn'),
          );
          await Scrollable.ensureVisible(
            tester.element(readHistoryBtn),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(readHistoryBtn);
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('ai-chatbot-history-card')),
            findsOneWidget,
          );
          expect(
            find.text('Câu trả lời số 1 đã lưu trên máy chủ'),
            findsOneWidget,
          );
          expect(find.text('Câu hỏi 1'), findsOneWidget);
          // Still uncertain -> send button remains locked
          expect(tester.widget<IconButton>(sendBtn).onPressed, isNull);

          // Refresh history when server returns 404 SESSION_NOT_FOUND
          historyNotFound = true;
          final refreshHistoryBtn = find.byKey(
            const Key('ai-chatbot-history-refresh-btn'),
          );
          await Scrollable.ensureVisible(
            tester.element(refreshHistoryBtn),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(refreshHistoryBtn);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('ai-chatbot-history-error')),
            findsOneWidget,
          );
          expect(
            find.textContaining('Chưa tìm thấy lịch sử phiên này'),
            findsOneWidget,
          );

          // Tap "Hội thoại mới (Giữ nháp)" -> clears uncertain and preserves 'Câu hỏi 2 bị gián đoạn'
          final keepDraftBtn = find.byKey(
            const Key('ai-chatbot-uncertain-new-keep-btn'),
          );
          await Scrollable.ensureVisible(
            tester.element(keepDraftBtn),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(keepDraftBtn);
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('ai-chatbot-uncertain-banner')),
            findsNothing,
          );
          final textField = tester.widget<TextField>(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
          );
          expect(textField.controller?.text, 'Câu hỏi 2 bị gián đoạn');
          expect(tester.widget<IconButton>(sendBtn).onPressed, isNotNull);
        },
      );

      testWidgets(
        '6. Account login/logout switch and company filter reset visible exchanges, composer draft, and in-flight trip lookup; Back button pops cleanly',
        (tester) async {
          final fakeTrips = _FakeTripRepository();
          final tripCompleter = Completer<TripModel?>();
          fakeTrips.pendingById['833'] = tripCompleter;
          TripModel? navigatedTrip;

          final repo = _makeRepo((req) async {
            if (req.url.path.endsWith('/suggestions')) return _ok(const []);
            return _ok(
              _replyPayload(
                reply: 'Phản hồi riêng tư của phiên trước',
                suggestedTrips: [_tripPayload(tripId: 833)],
              ),
            );
          });

          final router = GoRouter(
            initialLocation: '/',
            routes: [
              GoRoute(
                path: '/',
                builder: (context, _) =>
                    Scaffold(body: AiChatbotEntryCard(companyId: 5)),
              ),
              GoRoute(
                path: '/ai-chatbot',
                builder: (context, state) => AiChatbotScreen(
                  repository: repo,
                  tripRepository: fakeTrips,
                  initialCompanyId: state.extra as int?,
                  onOpenVerifiedTrip: (trip, _) => navigatedTrip = trip,
                ),
              ),
            ],
          );

          await tester.pumpWidget(MaterialApp.router(routerConfig: router));
          await tester.pumpAndSettle();

          // Tap entry card to open AI Chatbot with companyId = 5
          await tester.tap(find.byKey(const Key('ai-chatbot-entry-card')));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('ai-chatbot-company-banner')),
            findsOneWidget,
          );
          expect(find.text('Đang lọc theo nhà xe #5'), findsOneWidget);

          // Send a message and start verifying trip 833
          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Tin nhắn riêng tư',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();
          expect(
            find.text('Phản hồi riêng tư của phiên trước'),
            findsOneWidget,
          );

          final selectTripBtn = find.byKey(
            const Key('ai-chatbot-trip-select-btn-0-0'),
          );
          await Scrollable.ensureVisible(
            tester.element(selectTripBtn),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(selectTripBtn);
          await tester.pump();

          // Type a draft and open New Conversation confirmation bar
          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Nháp chưa gửi',
          );
          await tester.pump();
          await tester.tap(find.byKey(const Key('ai-chatbot-new-conv-btn')));
          await tester.pump();
          expect(
            find.byKey(const Key('ai-chatbot-new-conv-confirm-bar')),
            findsOneWidget,
          );

          // Switch account via TokenStorage -> clears exchanges, draft, confirmation bar, and ignores late trip lookup
          await TokenStorage.saveAccessToken('new-user-jwt');
          await tester.pumpAndSettle();

          tripCompleter.complete(_verifiedTripModel(833));
          await tester.pumpAndSettle();

          expect(navigatedTrip, isNull);
          expect(find.text('Phản hồi riêng tư của phiên trước'), findsNothing);
          expect(
            find.byKey(const Key('ai-chatbot-new-conv-confirm-bar')),
            findsNothing,
          );
          final textField = tester.widget<TextField>(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
          );
          expect(textField.controller?.text, isEmpty);

          // Tap Back button -> returns to '/'
          await tester.tap(find.byKey(const Key('ai-chatbot-back-btn')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('ai-chatbot-entry-card')),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        '7. Responsive QA: 320x640 at 2.0x textScale with long content/citations/trips/handoff + 640x360 landscape with keyboard open has 0 overflow and >= 48dp touch targets',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
            tester.view.resetViewInsets();
          });

          final cubit = AiChatbotCubit(
            repository: _makeRepo((req) async {
              if (req.url.path.endsWith('/suggestions')) {
                return _ok([
                  {
                    'id': 's1',
                    'category': 'POLICY',
                    'question':
                        'Chính sách hoàn hủy vé lễ Tết và đổi giờ khởi hành trước 24 giờ như thế nào?',
                    'description':
                        'Hướng dẫn chi tiết điều kiện hủy vé và liên hệ nhà xe hoàn tiền.',
                  },
                ]);
              }
              return _ok(
                _replyPayload(
                  reply:
                      'Nội dung trả lời rất dài để kiểm tra khả năng tự xuống dòng trên màn hình hẹp 320dp ở mức phóng chữ 2.0x mà không gây lỗi tràn khung giao diện.',
                  handoff: true,
                  citations: [
                    _citationPayload(
                      code: 'DOC-REFUND-2026-LONG',
                      title: 'Quy chế hoàn hủy vé xe khách liên tỉnh năm 2026',
                      path:
                          'Chương III > Điều 12 > Khoản 4: Hoàn tiền tại quầy',
                    ),
                  ],
                  suggestedTrips: [
                    _tripPayload(tripId: 833, price: null),
                    _tripPayload(tripId: 834, price: 450000),
                  ],
                  suggestedQuestions: const [
                    'Phí hủy vé trước 12 tiếng là bao nhiêu?',
                  ],
                ),
              );
            }),
            companyId: 12,
          );
          addTearDown(cubit.close);

          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2.0)),
                child: child!,
              ),
              home: AiChatbotScreen(cubit: cubit),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Verify touch targets >= 48x48dp
          for (final key in [
            const ValueKey('ai-chatbot-send-btn'),
            const Key('ai-chatbot-new-conv-btn'),
            const Key('ai-chatbot-header-support-btn'),
          ]) {
            final size = tester.getSize(find.byKey(key));
            expect(size.width, greaterThanOrEqualTo(48.0));
            expect(size.height, greaterThanOrEqualTo(48.0));
          }

          // Send a question and expand citations at 320dp 2.0x textScale
          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Kiểm tra giao diện 2.0x',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final citationToggle = find.byKey(
            const Key('ai-chatbot-citations-toggle-0'),
          );
          await Scrollable.ensureVisible(
            tester.element(citationToggle),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(citationToggle);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Switch to 640x360 landscape with keyboard open (bottom = 160)
          tester.view.physicalSize = const Size(640, 360);
          tester.view.viewInsets = FakeViewPadding(bottom: 160);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        '8. Late trip result must not navigate after New Conversation',
        (tester) async {
          final pending = Completer<TripModel?>();
          final trips = _FakeTripRepository()..pendingById['833'] = pending;
          TripModel? navigated;
          final repo = _makeRepo(
            (req) async => req.method == 'GET'
                ? _ok(const [])
                : _ok(_replyPayload(suggestedTrips: [_tripPayload()])),
          );

          await tester.pumpWidget(
            MaterialApp(
              home: AiChatbotScreen(
                repository: repo,
                tripRepository: trips,
                onOpenVerifiedTrip: (trip, _) => navigated = trip,
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Tìm chuyến',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();

          final select = find.byKey(
            const Key('ai-chatbot-trip-select-btn-0-0'),
          );
          await Scrollable.ensureVisible(
            tester.element(select),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(select);
          await tester.pump();

          // Start a new conversation before getTripById finishes
          await tester.tap(find.byKey(const Key('ai-chatbot-new-conv-btn')));
          await tester.pump();
          await tester.tap(
            find.byKey(const Key('ai-chatbot-confirm-new-clear-btn')),
          );
          await tester.pump();

          pending.complete(_verifiedTripModel(833));
          await tester.pumpAndSettle();

          expect(
            navigated,
            isNull,
            reason:
                'Old conversation trip result must not navigate after visible chat was reset',
          );
        },
      );

      testWidgets(
        '9. Verified trip schedule overrides stale AI suggestion date (with UTC+7 conversion) and rejects missing/invalid schedule date without falling back to AI date or today',
        (tester) async {
          final updated = TripModel.fromJson({
            ..._verifiedTripModel(833).toJson(),
            'rawDepartureTime': '2026-11-16T15:00:00.000Z',
          });
          final missingDateTrip = _verifiedTripModel(
            834,
            rawDepartureTime: null,
          );
          final trips = _FakeTripRepository()
            ..tripsById['833'] = updated
            ..tripsById['834'] = missingDateTrip;
          DateTime? openedDate;
          TripModel? openedTrip;

          final repo = _makeRepo(
            (req) async => req.method == 'GET'
                ? _ok(const [])
                : _ok(
                    _replyPayload(
                      suggestedTrips: [
                        _tripPayload(tripId: 833),
                        _tripPayload(tripId: 834),
                      ],
                    ),
                  ),
          );

          await tester.pumpWidget(
            MaterialApp(
              home: AiChatbotScreen(
                repository: repo,
                tripRepository: trips,
                onOpenVerifiedTrip: (trip, date) {
                  openedTrip = trip;
                  openedDate = date;
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Tìm chuyến',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();

          // Trip 833: AI suggested 2026-11-15, but verified TripModel departs 2026-11-16T15:00:00.000Z (Nov 16 22:00 UTC+7)
          final select0 = find.byKey(
            const Key('ai-chatbot-trip-select-btn-0-0'),
          );
          await Scrollable.ensureVisible(
            tester.element(select0),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(select0);
          await tester.pumpAndSettle();

          expect(openedTrip?.id, '833');
          expect(openedDate, DateTime(2026, 11, 16));

          // Trip 834: Verified TripModel lacks rawDepartureTime -> must show error banner and NOT navigate
          openedTrip = null;
          openedDate = null;
          final select1 = find.byKey(
            const Key('ai-chatbot-trip-select-btn-0-1'),
          );
          await Scrollable.ensureVisible(
            tester.element(select1),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(select1);
          await tester.pumpAndSettle();

          expect(openedTrip, isNull);
          expect(openedDate, isNull);
          expect(
            find.byKey(const Key('ai-chatbot-trip-error-banner')),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        '10. New-conversation confirmation fits narrow 320x640 at 2.0x textScale with keyboard bottom = 300 without overflow',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;
          tester.view.viewInsets = FakeViewPadding(bottom: 300);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetViewInsets);

          final repo = _makeRepo((_) async => _ok(const []));
          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2.0)),
                child: child!,
              ),
              home: AiChatbotScreen(repository: repo),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Nháp',
          );
          await tester.pump();
          expect(
            tester.takeException(),
            isNull,
            reason: 'Before opening confirmation',
          );

          await tester.tap(find.byKey(const Key('ai-chatbot-new-conv-btn')));
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason:
                'Confirmation is inside scroll area and must not overflow above keyboard',
          );
          expect(
            find.byKey(const Key('ai-chatbot-new-conv-confirm-bar')),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        '11. Assistant reply and server history render Markdown formatting safely while keeping user input plain text and blocking remote images/links',
        (tester) async {
          const mdReply = '''### Quy định hành lý

- Miễn phí **1 kiện xách tay** dưới *9 kg*
- Mã áp dụng: `LUG-FREE`
- Link tham khảo [Trang ngoài](https://untrusted.example/phish)
- ![Ảnh minh họa](https://untrusted.example/pixel.png)

> Liên hệ nhà xe nếu mang hành lý cồng kềnh.''';

          final repo = _makeRepo((req) async {
            if (req.url.path.endsWith('/suggestions')) return _ok(const []);
            if (req.method == 'POST') {
              return _ok(_replyPayload(reply: mdReply));
            }
            return _ok({
              'sessionToken': _sessionToken,
              'status': 'ACTIVE',
              'messages': [
                {
                  'id': 1,
                  'role': 'USER',
                  'content': 'Hỏi về **hành lý** của tôi',
                  'createdAt': '2026-11-08T10:29:00Z',
                  'requiresHumanHandoff': false,
                  'citations': null,
                  'toolCalls': null,
                },
                {
                  'id': 2,
                  'role': 'ASSISTANT',
                  'content': 'Kết quả: **Miễn phí 9kg** cho hành lý xách tay.',
                  'createdAt': '2026-11-08T10:30:00Z',
                  'requiresHumanHandoff': false,
                  'citations': null,
                  'toolCalls': null,
                },
              ],
            });
          });

          await tester.pumpWidget(
            MaterialApp(home: AiChatbotScreen(repository: repo)),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Hỏi về **hành lý**',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();

          // User bubble stays literal plain text (Markdown syntax preserved)
          expect(find.text('Hỏi về **hành lý**'), findsOneWidget);

          // Assistant bubble renders via AiChatbotMarkdownText without raw markers
          expect(
            find.byKey(const Key('ai-chatbot-assistant-markdown-0')),
            findsOneWidget,
          );
          expect(find.text('Quy định hành lý'), findsOneWidget);
          expect(find.textContaining('###'), findsNothing);
          expect(find.textContaining('**1 kiện'), findsNothing);
          expect(
            find.textContaining('Miễn phí 1 kiện xách tay dưới 9 kg'),
            findsOneWidget,
          );
          expect(find.textContaining('LUG-FREE'), findsOneWidget);
          expect(
            find.textContaining('Liên hệ nhà xe nếu mang hành lý cồng kềnh.'),
            findsOneWidget,
          );

          // Remote images must never be rendered as Image widgets; alt fallback is shown
          expect(find.byType(Image), findsNothing);
          expect(find.text('Ảnh minh họa'), findsOneWidget);

          // Tapping inert Markdown link text causes no exception
          expect(find.textContaining('Trang ngoài'), findsOneWidget);
          await tester.tap(find.textContaining('Trang ngoài'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Open read-only server history -> ASSISTANT uses Markdown, USER stays plain text
          await tester.tap(
            find.byKey(const Key('ai-chatbot-read-history-btn')),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('ai-chatbot-history-card')),
            findsOneWidget,
          );
          expect(find.text('Hỏi về **hành lý** của tôi'), findsOneWidget);
          expect(
            find.byKey(const Key('ai-chatbot-history-markdown-1')),
            findsOneWidget,
          );
          expect(
            find.text('Kết quả: Miễn phí 9kg cho hành lý xách tay.'),
            findsOneWidget,
          );
          expect(find.textContaining('**Miễn phí 9kg**'), findsNothing);
        },
      );

      testWidgets(
        '12. Markdown tables, code blocks, and nested lists have 0 overflow at 320x640 with 2.0x textScale',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          const complexMarkdown = '''## Bảng cước hành lý dự tính

| Hạng mục | Kích thước tối đa | Cước tham khảo | Ghi chú |
| --- | --- | --- | --- |
| Gói S | 40x30x20 cm | **50.000đ** | Thu tại bến |
| Gói XL | 90x60x45 cm | **180.000đ** | Cần xác nhận nhà xe |

1. Kiểm tra cân nặng tại quầy
   - Xách tay miễn phí theo chính sách tuyến
2. Lưu mã tra cứu:

```
VEXGO-BOOKING-CONFIRMATION-CODE-20261127-LONG-LINE
```''';

          final repo = _makeRepo((req) async {
            if (req.url.path.endsWith('/suggestions')) return _ok(const []);
            return _ok(_replyPayload(reply: complexMarkdown));
          });

          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2.0)),
                child: child!,
              ),
              home: AiChatbotScreen(repository: repo),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Bảng cước hành lý',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const Key('ai-chatbot-assistant-markdown-0')),
            findsOneWidget,
          );
          expect(find.text('Bảng cước hành lý dự tính'), findsOneWidget);
          expect(find.byType(Table), findsOneWidget);
        },
      );

      testWidgets(
        '13. Nested inline Markdown preserves parent styles (heading+bold, bold+italic, bold+strike, heading+link)',
        (tester) async {
          const nestedMarkdown = '''## **Chính sách hủy vé**

**Lưu ý *quan trọng*** và **~~Giá cũ~~**

### [Chi tiết quy định](https://untrusted.example/policy)''';

          final repo = _makeRepo((req) async {
            if (req.url.path.endsWith('/suggestions')) return _ok(const []);
            return _ok(_replyPayload(reply: nestedMarkdown));
          });

          await tester.pumpWidget(
            MaterialApp(home: AiChatbotScreen(repository: repo)),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Kiểm tra markdown lồng nhau',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();

          final markdownFinder = find.byKey(
            const Key('ai-chatbot-assistant-markdown-0'),
          );
          expect(markdownFinder, findsOneWidget);

          // Collect all leaf TextSpans with their effective merged TextStyle.
          final leafStyles = <String, TextStyle>{};
          void collectSpans(InlineSpan span, TextStyle? inherited) {
            if (span is TextSpan) {
              final effective = inherited == null
                  ? span.style
                  : inherited.merge(span.style);
              if (span.text != null &&
                  span.text!.isNotEmpty &&
                  effective != null) {
                leafStyles[span.text!] = effective;
              }
              for (final child in span.children ?? const <InlineSpan>[]) {
                collectSpans(child, effective);
              }
            }
          }

          final selectableTexts = tester.widgetList<SelectableText>(
            find.descendant(
              of: markdownFinder,
              matching: find.byType(SelectableText),
            ),
          );
          for (final st in selectableTexts) {
            if (st.textSpan != null) {
              collectSpans(st.textSpan!, null);
            }
          }

          // 1. ## **Chính sách hủy vé** -> keeps h2 fontSize (17) and bold
          final headingBold = leafStyles['Chính sách hủy vé'];
          expect(headingBold, isNotNull);
          expect(headingBold!.fontSize, 17.0);
          expect(headingBold.fontWeight, FontWeight.w700);

          // 2. **Lưu ý *quan trọng*** -> keeps both bold and italic
          final boldItalic = leafStyles['quan trọng'];
          expect(boldItalic, isNotNull);
          expect(boldItalic!.fontWeight, FontWeight.w700);
          expect(boldItalic.fontStyle, FontStyle.italic);

          // 3. **~~Giá cũ~~** -> keeps both bold and strikethrough
          final boldStrike = leafStyles['Giá cũ'];
          expect(boldStrike, isNotNull);
          expect(boldStrike!.fontWeight, FontWeight.w700);
          expect(boldStrike.decoration, TextDecoration.lineThrough);

          // 4. ### [Chi tiết quy định](...) -> keeps h3 fontSize (16) and bold
          final headingLink = leafStyles['Chi tiết quy định'];
          expect(headingLink, isNotNull);
          expect(headingLink!.fontSize, 16.0);
          expect(headingLink.fontWeight, FontWeight.w700);
        },
      );

      testWidgets(
        '14. P1-13 Round-trip AI reply renders grouped outbound & return legs, verifies return trip, navigates to RoundTripSearch, and has 0 overflow at 320x640 @ 2.0x',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final fakeTrips = _FakeTripRepository()
            ..tripsById['901'] = _verifiedTripModel(
              901,
              rawDepartureTime: '2026-11-18T14:00:00.000Z',
            );
          TripModel? openedTrip;
          AiRoundTripSearchTarget? openedRoundTripTarget;

          final repo = _makeRepo((req) async {
            if (req.url.path.endsWith('/suggestions')) return _ok(const []);
            return _ok(
              _replyPayload(
                reply: 'Đã tìm thấy chuyến khứ hồi TP.HCM ↔ Đà Lạt.',
                isRoundTrip: true,
                roundTripBookingUrl:
                    '/trips?tripType=round-trip&from=TP.HCM&to=%C4%90%C3%A0%20L%E1%BA%A1t&date=2026-11-15&returnDate=2026-11-18',
                suggestedTrips: [_tripPayload(tripId: 833, price: 320000)],
                suggestedReturnTrips: [
                  {
                    ..._tripPayload(tripId: 901, price: 310000),
                    'origin': 'Đà Lạt',
                    'destination': 'TP. Hồ Chí Minh',
                    'departureDate': '2026-11-18',
                  },
                ],
              ),
            );
          });

          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2.0)),
                child: child!,
              ),
              home: AiChatbotScreen(
                repository: repo,
                tripRepository: fakeTrips,
                onOpenVerifiedTrip: (trip, _) => openedTrip = trip,
                onOpenRoundTripSearch: (target) =>
                    openedRoundTripTarget = target,
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Tìm vé khứ hồi TP.HCM đi Đà Lạt ngày 15/11 về 18/11',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const Key('ai-chatbot-round-trip-section-0')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('ai-chatbot-round-trip-outbound-0')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('ai-chatbot-round-trip-return-0')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('ai-chatbot-return-trip-card-0-0')),
            findsOneWidget,
          );

          final returnSelectBtn = find.byKey(
            const Key('ai-chatbot-return-trip-select-btn-0-0'),
          );
          await Scrollable.ensureVisible(
            tester.element(returnSelectBtn),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(returnSelectBtn);
          await tester.pumpAndSettle();

          expect(fakeTrips.requestedIds, ['901']);
          expect(openedTrip?.id, '901');

          final roundTripBtn = find.byKey(
            const Key('ai-chatbot-round-trip-btn-0'),
          );
          expect(tester.getSize(roundTripBtn).height, greaterThanOrEqualTo(48));
          await Scrollable.ensureVisible(
            tester.element(roundTripBtn),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(roundTripBtn);
          await tester.pumpAndSettle();

          expect(openedRoundTripTarget, isNotNull);
          expect(
            openedRoundTripTarget!
                .toRouteUri(AppRoutes.roundTripSearch)
                .toString(),
            startsWith(AppRoutes.roundTripSearch),
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        '15. P1-14 Uncertain banner shows Check result button for pending requestId and recovers reply when tapped',
        (tester) async {
          var allowComplete = false;
          String? capturedReqId;

          final repo = _makeRepo((req) async {
            if (req.url.path.endsWith('/suggestions')) return _ok(const []);
            if (req.method == 'POST') {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              capturedReqId = body['requestId'] as String?;
              throw http.ClientException('timeout');
            }
            if (!allowComplete) {
              return _ok({
                'requestId': capturedReqId,
                'status': 'PROCESSING',
                'sessionToken': _sessionToken,
              });
            }
            return _ok({
              'requestId': capturedReqId,
              'status': 'COMPLETED',
              'sessionToken': _sessionToken,
              'result': _replyPayload(reply: 'Câu trả lời đã được khôi phục!'),
            });
          });

          final customCubit = AiChatbotCubit(
            repository: repo,
            recoveryPollDelay: Duration.zero,
            maxRecoveryPolls: 0,
          );
          addTearDown(customCubit.close);

          await tester.pumpWidget(
            MaterialApp(home: AiChatbotScreen(cubit: customCubit)),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Kiểm tra khôi phục',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('ai-chatbot-uncertain-banner')),
            findsOneWidget,
          );
          final recoverBtn = find.byKey(
            const Key('ai-chatbot-uncertain-recover-btn'),
          );
          expect(recoverBtn, findsOneWidget);

          allowComplete = true;
          await Scrollable.ensureVisible(tester.element(recoverBtn));
          await tester.pumpAndSettle();
          await tester.tap(recoverBtn);
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('ai-chatbot-uncertain-banner')),
            findsNothing,
          );
          expect(
            find.text('Câu trả lời đã được khôi phục!'),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        '16. P1-25 English locale renders AI intro, suggestion error, rate limit, and history errors in English',
        (tester) async {
          LocaleController.instance.value = const Locale('vi');
          addTearDown(LocaleController.instance.resetForTesting);

          var postCount = 0;
          final repo = _makeRepo((req) async {
            if (req.url.path.endsWith('/suggestions')) return _fail(500);
            if (req.method == 'POST') {
              postCount++;
              if (postCount == 1) return _fail(429);
              return _ok(_replyPayload());
            }
            return _fail(404);
          });

          await tester.pumpWidget(
            MaterialApp(
              locale: const Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: AiChatbotScreen(repository: repo),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.textContaining('VexGo AI assistant'),
            findsOneWidget,
          );
          expect(
            find.textContaining('Unable to load suggestions'),
            findsOneWidget,
          );

          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Luggage rules?',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();

          expect(find.textContaining('sending too quickly'), findsOneWidget);

          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();

          await tester.tap(
            find.byKey(const Key('ai-chatbot-read-history-btn')),
          );
          await tester.pumpAndSettle();

          expect(
            find.textContaining('No history was found for this session'),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        '17. P2-16 Unmounting AiChatbotScreen mid-trip-lookup and mid-send ignores late completions safely',
        (tester) async {
          final tripCompleter = Completer<TripModel?>();
          final secondSendCompleter = Completer<http.Response>();
          final trips = _FakeTripRepository()
            ..pendingById['833'] = tripCompleter;
          TripModel? navigated;
          var postCount = 0;

          final repo = _makeRepo((req) async {
            if (req.url.path.endsWith('/suggestions')) return _ok(const []);
            if (req.method == 'POST') {
              postCount++;
              if (postCount == 1) {
                return _ok(_replyPayload(suggestedTrips: [_tripPayload()]));
              }
              return secondSendCompleter.future;
            }
            return _ok(const []);
          });

          await tester.pumpWidget(
            MaterialApp(
              home: AiChatbotScreen(
                repository: repo,
                tripRepository: trips,
                onOpenVerifiedTrip: (trip, _) => navigated = trip,
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Tìm chuyến đi Đà Lạt',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();

          final selectBtn = find.byKey(
            const Key('ai-chatbot-trip-select-btn-0-0'),
          );
          await Scrollable.ensureVisible(
            tester.element(selectBtn),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(selectBtn);
          await tester.pump();

          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Câu hỏi đang gửi dở',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pump();

          // Unmount widget tree before either trip lookup or POST completes.
          await tester.pumpWidget(const SizedBox.shrink());

          tripCompleter.complete(_verifiedTripModel(833));
          secondSendCompleter.complete(_ok(_replyPayload(reply: 'Trả lời muộn')));
          await tester.pump();

          expect(navigated, isNull);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        '18. P2-16 No layout overflow at 320dp @ 2.0x and 640x360 @ 2.0x with English long button labels, round-trip, trip select, handoff, and keyboard',
        (tester) async {
          LocaleController.instance.value = const Locale('vi');
          addTearDown(LocaleController.instance.resetForTesting);
          tester.view.physicalSize = const Size(640, 1280);
          tester.view.devicePixelRatio = 2.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetViewInsets);

          var failFirstPost = true;
          final repo = _makeRepo((req) async {
            if (req.url.path.endsWith('/suggestions')) {
              return _fail(500);
            }
            if (req.method == 'POST') {
              if (failFirstPost) {
                failFirstPost = false;
                return _fail(429);
              }
              return _ok(
                _replyPayload(
                  handoff: true,
                  citations: [_citationPayload()],
                  suggestedTrips: [_tripPayload()],
                  suggestedReturnTrips: [_tripPayload(tripId: 834)],
                  isRoundTrip: true,
                  roundTripBookingUrl:
                      '/trips/round-trip-search?from=HCM&to=DL&date=2026-11-15&returnDate=2026-11-18',
                  suggestedQuestions: const [
                    'What is the baggage allowance for overnight sleeper coaches?',
                  ],
                ),
              );
            }
            return _ok(const []);
          });

          await tester.pumpWidget(
            MaterialApp(
              locale: const Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: AiChatbotScreen(repository: repo),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.enterText(
            find.byKey(const ValueKey('ai-chatbot-composer-input')),
            'Find round trip with luggage and agent support',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          expect(
            find.byKey(const Key('ai-chatbot-round-trip-btn-0')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('ai-chatbot-trip-select-btn-0-0')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('ai-chatbot-handoff-btn-0')),
            findsOneWidget,
          );

          // Simulate 640x360dp @ 2.0x compact landscape with soft keyboard open
          tester.view.physicalSize = const Size(1280, 720);
          tester.view.viewInsets = const FakeViewPadding(bottom: 180);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    },
  );
}
