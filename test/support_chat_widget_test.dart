import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vexgo_app/core/network/api_config.dart';
import 'package:vexgo_app/data/models/ai_chatbot_model.dart';
import 'package:vexgo_app/data/models/support_chat_model.dart';
import 'package:vexgo_app/data/models/user_model.dart';
import 'package:vexgo_app/data/repositories/ai_chatbot_repository.dart';
import 'package:vexgo_app/data/repositories/auth_repository.dart';
import 'package:vexgo_app/features/user/profile/bloc/auth_bloc.dart';
import 'package:vexgo_app/features/user/profile/bloc/auth_state.dart';
import 'package:vexgo_app/features/user/support_chat/bloc/support_chat_cubit.dart';
import 'package:vexgo_app/features/user/support_chat/presentation/screens/support_chat_screen.dart';
import 'support_chat_regression_test.dart' as fixture;

class _FakeAiHandoffRepository implements AiChatbotRepository {
  final List<
    ({String sessionToken, int nhaXeId, String requestId, String? clientNote})
  >
  handoffCalls = [];
  bool shouldThrow = false;
  Future<AiHandoffResult> Function(
    String sessionToken,
    int nhaXeId,
    String requestId,
  )?
  onHandoff;

  @override
  Future<AiHandoffResult> handoff({
    required String sessionToken,
    required int nhaXeId,
    required String requestId,
    String? clientNote,
  }) async {
    handoffCalls.add((
      sessionToken: sessionToken,
      nhaXeId: nhaXeId,
      requestId: requestId,
      clientNote: clientNote,
    ));
    if (onHandoff != null) {
      return onHandoff!(sessionToken, nhaXeId, requestId);
    }
    if (shouldThrow) {
      throw Exception('handoff failed');
    }
    return AiHandoffResult(
      conversationId: nhaXeId,
      status: 'CHO_TIEP_NHAN',
      created: true,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class WidgetAuthBloc extends AuthBloc {
  WidgetAuthBloc() : super(authRepository: MockAuthRepository());
  void session(int? account) {
    // ignore: invalid_use_of_visible_for_testing_member
    emit(
      account == null
          ? const AuthState(status: AuthStatus.unauthenticated)
          : AuthState(
              status: AuthStatus.authenticated,
              user: UserModel(
                taiKhoanId: account,
                maKhachHang: 'TEST',
                hoTen: 'Test',
                soDienThoai: 'test',
              ),
            ),
    );
  }
}

void main() {
  late fixture.FakeRepository repository;
  late fixture.FakeSocket socket;
  late SupportChatCubit cubit;
  late WidgetAuthBloc auth;
  setUp(() async {
    ApiConfig.isDemoMode = false;
    repository = fixture.FakeRepository();
    socket = fixture.FakeSocket();
    auth = WidgetAuthBloc()..session(7);
    cubit = SupportChatCubit(
      repository: repository,
      socket: socket,
      accessToken: () async => 'fixture-token',
      sessionVersion: () => 0,
    );
    cubit.setSession('7');
    await cubit.activate();
  });
  tearDown(() async {
    await auth.close();
    await cubit.close();
  });
  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: auth),
          BlocProvider<SupportChatCubit>.value(value: cubit),
        ],
        child: const MaterialApp(home: SupportChatScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> remove(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
  }

  testWidgets(
    'list opens transcript, sends text, persists after refresh and reopen',
    (tester) async {
      repository.onSend = (id, text, clientId) async {
        final message = ChatMessage.fromJson({
          ...fixture.messageJson(100, conversation: id, clientId: clientId),
          'noiDung': text,
        });
        repository.records[id] = [message];
        return message;
      };
      await open(tester);
      await tester.tap(find.text('Nhà xe 1'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(
        find.byKey(const ValueKey('chat-composer')),
        'Xin hỗ trợ chuyến đi',
      );
      await tester.tap(find.byTooltip('Gửi tin nhắn'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Xin hỗ trợ chuyến đi'), findsOneWidget);
      expect(find.textContaining('Đã gửi'), findsOneWidget);
      await tester.tap(find.byTooltip('Tải lại'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Xin hỗ trợ chuyến đi'), findsOneWidget);
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Nhà xe 1'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Xin hỗ trợ chuyến đi'), findsOneWidget);
      expect(repository.sends.length, 1);
      await remove(tester);
    },
  );
  testWidgets(
    'mounted transcript and typed draft disappear on session change',
    (tester) async {
      repository.records[1] = [fixture.message(23, sender: 8)];
      await open(tester);
      await tester.tap(find.text('Nhà xe 1'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(
        find.byKey(const ValueKey('chat-composer')),
        'Bản nháp riêng',
      );
      expect(find.text('Nội dung 23'), findsOneWidget);
      auth.session(null);
      cubit.setSession(null);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Nội dung 23'), findsNothing);
      expect(find.text('Bản nháp riêng'), findsNothing);
      expect(find.byKey(const ValueKey('chat-composer')), findsNothing);
      expect(find.text('Đăng nhập để trò chuyện với nhà xe.'), findsOneWidget);
      await remove(tester);
    },
  );
  testWidgets(
    'staff realtime message renders and exact loaded ID is marked read',
    (tester) async {
      await open(tester);
      await tester.tap(find.text('Nhà xe 1'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      // The fixture subscription is created in setUp's real async zone.
      await tester.runAsync(() async {
        socket.incoming(
          'support.message.new',
          fixture.messageJson(60, sender: 8),
        );
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(cubit.state.messages.map((m) => m.id), [60]);
      expect(find.text('Nội dung 60'), findsOneWidget);
      expect(repository.readCalls, [
        [60],
      ]);
      await remove(tester);
    },
  );
  testWidgets('closed conversation has no composer or send button', (
    tester,
  ) async {
    repository.statuses[1] = 'DA_DONG';
    await open(tester);
    await tester.tap(find.text('Nhà xe 1'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Đã kết thúc'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-composer')), findsNothing);
    expect(find.byTooltip('Gửi tin nhắn'), findsNothing);
    await remove(tester);
  });
  testWidgets(
    'offscreen transcript messages remain unread until scrolled into view',
    (tester) async {
      repository.records[1] = List.generate(
        30,
        (i) => fixture.message(i + 1, sender: 8),
      );
      await open(tester);
      await tester.tap(find.text('Nhà xe 1'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      final initialRead = repository.readCalls.expand((ids) => ids).toSet();
      expect(initialRead, isNotEmpty);
      expect(initialRead.contains(1), isFalse);
      expect(initialRead.length, lessThan(30));
      final list = tester.widget<ListView>(find.byType(ListView));
      list.controller!.jumpTo(list.controller!.position.maxScrollExtent);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(repository.readCalls.expand((ids) => ids).contains(1), isTrue);
      await remove(tester);
    },
  );

  testWidgets(
    'P1-12: SupportChatScreen with handoffSessionToken + initialCompanyId auto-hands off with UUID v4 requestId and opens chat',
    (tester) async {
      const aiToken = 'ab12cd34-1234-4567-8901-123456789012';
      final aiRepo = _FakeAiHandoffRepository();
      repository.records[1] = [
        fixture.message(201, conversation: 1, sender: 7),
      ];

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<AuthBloc>.value(value: auth),
            BlocProvider<SupportChatCubit>.value(value: cubit),
          ],
          child: MaterialApp(
            home: SupportChatScreen(
              handoffSessionToken: aiToken,
              initialCompanyId: 1,
              aiChatbotRepository: aiRepo,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(aiRepo.handoffCalls.length, 1);
      final call = aiRepo.handoffCalls.single;
      expect(call.sessionToken, aiToken);
      expect(call.nhaXeId, 1);
      expect(
        RegExp(
          r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
        ).hasMatch(call.requestId),
        isTrue,
      );
      expect(cubit.state.selected?.id, 1);
      expect(find.text('Nội dung 201'), findsOneWidget);
      await remove(tester);
    },
  );

  testWidgets(
    'P1-12: SupportChatScreen without initialCompanyId shows handoff banner, reuses requestId on retry, switches requestId per company, and opens chat even if handoff fails',
    (tester) async {
      const aiToken = 'ab12cd34-1234-4567-8901-123456789012';
      final aiRepo = _FakeAiHandoffRepository()..shouldThrow = true;

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<AuthBloc>.value(value: auth),
            BlocProvider<SupportChatCubit>.value(value: cubit),
          ],
          child: MaterialApp(
            home: SupportChatScreen(
              handoffSessionToken: aiToken,
              aiChatbotRepository: aiRepo,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.byKey(const Key('support-chat-handoff-banner')),
        findsOneWidget,
      );

      // Tap existing conversation 1 -> handoff throws -> non-blocking warning shown and chat opens
      await tester.tap(find.text('Nhà xe 1'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(aiRepo.handoffCalls.length, 1);
      final reqIdForCompany1 = aiRepo.handoffCalls.single.requestId;
      expect(cubit.state.selected?.id, 1);
      expect(
        find.byKey(const Key('support-chat-handoff-warning-banner')),
        findsOneWidget,
      );

      // Go back and retry same company -> reuses identical requestId (idempotency)
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Nhà xe 1'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(aiRepo.handoffCalls.length, 2);
      expect(aiRepo.handoffCalls[1].requestId, reqIdForCompany1);

      // Go back and tap company 2 -> uses a fresh requestId and clears token on success
      aiRepo.shouldThrow = false;
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Nhà xe 2'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(aiRepo.handoffCalls.length, 3);
      expect(aiRepo.handoffCalls[2].nhaXeId, 2);
      expect(aiRepo.handoffCalls[2].requestId, isNot(reqIdForCompany1));
      expect(
        find.byKey(const Key('support-chat-handoff-banner')),
        findsNothing,
      );
      await remove(tester);
    },
  );

  testWidgets(
    'P1-12: switching authenticated account clears pending AI handoff token',
    (tester) async {
      const aiToken = 'ab12cd34-1234-4567-8901-123456789012';
      final aiRepo = _FakeAiHandoffRepository();

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<AuthBloc>.value(value: auth),
            BlocProvider<SupportChatCubit>.value(value: cubit),
          ],
          child: MaterialApp(
            home: SupportChatScreen(
              handoffSessionToken: aiToken,
              aiChatbotRepository: aiRepo,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.byKey(const Key('support-chat-handoff-banner')),
        findsOneWidget,
      );

      // Account switches from 7 to 8 -> pending AI handoff token from 7 is cleared
      auth.session(8);
      cubit.setSession('8');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.byKey(const Key('support-chat-handoff-banner')),
        findsNothing,
      );
      await tester.tap(find.text('Nhà xe 1'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(aiRepo.handoffCalls, isEmpty);
      expect(cubit.state.selected?.id, 1);
      await remove(tester);
    },
  );

  testWidgets(
    'P2-16a: unmounting and closing cubit mid-activation ignores late completions safely',
    (tester) async {
      final convCompleter = Completer<ChatPage<ChatConversation>>();
      final pendingRepo = fixture.FakeRepository()
        ..onConversations = (_) => convCompleter.future;
      final pendingSocket = fixture.FakeSocket();
      final pendingCubit = SupportChatCubit(
        repository: pendingRepo,
        socket: pendingSocket,
        accessToken: () async => 'fixture-token',
        sessionVersion: () => 0,
      )..setSession('7');
      var closed = false;
      addTearDown(() async {
        if (!closed) {
          await pendingCubit.close();
        }
      });

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<AuthBloc>.value(value: auth),
            BlocProvider<SupportChatCubit>.value(value: pendingCubit),
          ],
          child: const MaterialApp(home: SupportChatScreen()),
        ),
      );
      await tester.pump();
      await remove(tester);
      closed = true;
      await tester.runAsync(() => pendingCubit.close());
      convCompleter.complete(const ChatPage([], 1));
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'P2-16b: unmounting mid-handoff ignores late handoff completion safely',
    (tester) async {
      const aiToken = 'ab12cd34-1234-4567-8901-123456789012';
      final handoffCompleter = Completer<AiHandoffResult>();
      final aiRepo = _FakeAiHandoffRepository()
        ..onHandoff = (_, _, _) => handoffCompleter.future;

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<AuthBloc>.value(value: auth),
            BlocProvider<SupportChatCubit>.value(value: cubit),
          ],
          child: MaterialApp(
            home: SupportChatScreen(
              handoffSessionToken: aiToken,
              aiChatbotRepository: aiRepo,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Nhà xe 1'));
      await tester.pump();

      await remove(tester);
      handoffCompleter.complete(
        const AiHandoffResult(
          conversationId: 1,
          status: 'CHO_TIEP_NHAN',
          created: true,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'P2-16c: unmounting mid-auto-open ignores late conversation creation safely',
    (tester) async {
      final createCompleter = Completer<ChatConversation>();
      repository.onCreate = (_) => createCompleter.future;
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<AuthBloc>.value(value: auth),
            BlocProvider<SupportChatCubit>.value(value: cubit),
          ],
          child: const MaterialApp(
            home: SupportChatScreen(initialCompanyId: 9),
          ),
        ),
      );
      await tester.pump();
      await remove(tester);
      createCompleter.complete(fixture.fixtureConversation(9));
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'P2-16: no overflow at 320dp @ 2.0x and 640x360 @ 2.0x with handoff banner and typing indicator',
    (tester) async {
      tester.view.physicalSize = const Size(640, 1280);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);

      const aiToken = 'ab12cd34-1234-4567-8901-123456789012';
      final aiRepo = _FakeAiHandoffRepository()..shouldThrow = true;

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<AuthBloc>.value(value: auth),
            BlocProvider<SupportChatCubit>.value(value: cubit),
          ],
          child: MaterialApp(
            home: SupportChatScreen(
              handoffSessionToken: aiToken,
              aiChatbotRepository: aiRepo,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      // Open company 1 (handoff throws -> shows both error banner and kept handoff state if failed)
      await tester.tap(find.text('Nhà xe 1'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      // Trigger remote typing indicator in narrow 320dp transcript
      socket.incoming('support.typing', {
        'cuocTroChuyenId': 1,
        'taiKhoanId': 8,
        'isTyping': true,
      });
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      // Compact landscape 640x360 @ 2.0x with soft keyboard open
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      await remove(tester);
    },
  );
}
