import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:vexgo_app/app/routes.dart';
import 'package:vexgo_app/core/network/support_chat_socket.dart';
import 'package:vexgo_app/core/network/token_storage.dart';
import 'package:vexgo_app/data/models/city_model.dart';
import 'package:vexgo_app/data/models/operator_model.dart';
import 'package:vexgo_app/data/models/popular_route_model.dart';
import 'package:vexgo_app/data/models/trip_model.dart';
import 'package:vexgo_app/data/repositories/ai_chatbot_repository.dart';
import 'package:vexgo_app/data/repositories/support_chat_repository.dart';
import 'package:vexgo_app/data/repositories/trip_repository.dart';
import 'package:vexgo_app/features/user/ai_chatbot/ai_chatbot_cubit.dart';
import 'package:vexgo_app/features/user/ai_chatbot/presentation/screens/ai_chatbot_screen.dart';
import 'package:vexgo_app/features/user/profile/bloc/auth_bloc.dart';
import 'package:vexgo_app/features/user/round_trip/presentation/screens/round_trip_search_screen.dart';
import 'package:vexgo_app/features/user/support_chat/bloc/support_chat_cubit.dart';
import 'package:vexgo_app/features/user/support_chat/presentation/screens/support_chat_screen.dart';
import 'auth_and_profile_flow_test.dart' show FakeAuthRepository;

class _Trips implements TripRepository {
  @override
  Future<List<CityModel>> getCities() async => [];
  @override
  Future<List<PopularRouteModel>> getPopularRoutes() async => [];
  @override
  Future<List<OperatorModel>> getOperators() async => [];
  @override
  Future<List<TripModel>> searchTrips({
    required String fromCityId,
    required String toCityId,
    String? date,
  }) async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSocket implements ChatSocket {
  @override
  Stream<ChatSocketEvent> get events => const Stream.empty();
  @override
  bool get connected => false;
  @override
  void connect(String token) {}
  @override
  void disconnect() {}
  @override
  Future<void> dispose() async {}
  @override
  Future<Map<String, dynamic>> request(
    String event,
    Map<String, dynamic> payload,
  ) async => {'success': true};
}

class _FakeSupportRepo implements SupportChatRepository {
  @override
  Future<List<OperatorModel>> companies() async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Ai implements AiChatbotRepository {
  int loads = 0;
  @override
  Future<List<AiSuggestion>> suggestions() async {
    loads++;
    return const [
      AiSuggestion('qa', 'POLICY', 'Câu hỏi QA từ API', 'Gợi ý kiểm thử'),
    ];
  }

  @override
  Future<AiChatReply> send({
    required String message,
    String? sessionToken,
    int? companyId,
    String? requestId,
    String? recoveryKey,
  }) async {
    return AiChatReply.fromJson({
      'sessionToken': 'ab12cd34-1234-4567-8901-123456789012',
      'reply': 'Gợi ý khứ hồi TP.HCM - Đà Lạt',
      'intent': 'TRIP_SEARCH',
      'citations': const [],
      'isRoundTrip': true,
      'roundTripBookingUrl':
          '/trips?tripType=round-trip&from=TP.HCM&to=%C4%90%C3%A0%20L%E1%BA%A1t&date=2026-11-15&returnDate=2026-11-18',
      'suggestedTrips': const [],
      'suggestedReturnTrips': const [],
      'requiresHumanHandoff': true,
      'handoffReason': 'EXPLICIT_HUMAN_REQUEST',
      'latencyMs': 10,
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'actual app routes: Home and Account open AI; root back, company scope, round-trip CTA, and support handoff route work',
    (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      TokenStorage.setStorageAdapterForTesting(InMemorySecureStorageAdapter());
      addTearDown(TokenStorage.resetStorageAdapter);
      final ai = _Ai();
      final auth = AuthBloc(authRepository: FakeAuthRepository());
      final supportCubit = SupportChatCubit(
        repository: _FakeSupportRepo(),
        socket: _FakeSocket(),
        accessToken: () async => null,
        sessionVersion: () => 0,
      );
      addTearDown(auth.close);
      addTearDown(supportCubit.close);
      AppRoutes.router.go(AppRoutes.home);
      await tester.pumpWidget(
        MultiRepositoryProvider(
          providers: [
            RepositoryProvider<AiChatbotRepository>.value(value: ai),
            RepositoryProvider<TripRepository>.value(value: _Trips()),
          ],
          child: MultiBlocProvider(
            providers: [
              BlocProvider<AuthBloc>.value(value: auth),
              BlocProvider<SupportChatCubit>.value(value: supportCubit),
            ],
            child: MaterialApp.router(routerConfig: AppRoutes.router),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final entry = find.byKey(const Key('ai-chatbot-entry-card'));
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.byType(AiChatbotScreen), findsOneWidget);
      expect(find.text('Câu hỏi QA từ API'), findsOneWidget);
      expect(find.byType(BottomNavigationBar), findsNothing);
      await tester.tap(find.byKey(const Key('ai-chatbot-back-btn')));
      await tester.pumpAndSettle();
      expect(find.byType(BottomNavigationBar), findsOneWidget);
      await tester.tap(find.text('Tài khoản').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trợ lý AI'));
      await tester.pumpAndSettle();
      expect(find.byType(AiChatbotScreen), findsOneWidget);
      expect(ai.loads, 2);
      AppRoutes.router.go(AppRoutes.home);
      await tester.pumpAndSettle();
      AppRoutes.router.push(AppRoutes.aiChatbot, extra: 3);
      await tester.pumpAndSettle();
      expect(find.text('Đang lọc theo nhà xe #3'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('ai-chatbot-composer-input')),
        'Tìm vé khứ hồi',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ai-chatbot-send-btn')));
      await tester.pumpAndSettle();

      // P1-13: Tapping "Đặt vé khứ hồi" opens RoundTripSearchScreen
      final rtBtn = find.byKey(const Key('ai-chatbot-round-trip-btn-0'));
      await tester.ensureVisible(rtBtn);
      await tester.tap(rtBtn);
      await tester.pumpAndSettle();
      expect(find.byType(RoundTripSearchScreen), findsOneWidget);

      AppRoutes.router.pop();
      await tester.pumpAndSettle();

      // P1-12: Tapping "Chat với nhân viên" passes handoffSessionToken + companyId to SupportChatScreen
      final handoffBtn = find.byKey(const Key('ai-chatbot-handoff-btn-0'));
      await tester.ensureVisible(handoffBtn);
      await tester.tap(handoffBtn);
      await tester.pumpAndSettle();
      final supportScreen = tester.widget<SupportChatScreen>(
        find.byType(SupportChatScreen),
      );
      expect(
        supportScreen.handoffSessionToken,
        'ab12cd34-1234-4567-8901-123456789012',
      );
      expect(supportScreen.initialCompanyId, 3);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
