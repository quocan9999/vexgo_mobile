import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/core/network/api_client.dart';
import 'package:vexgo_app/core/network/api_exceptions.dart';
import 'package:vexgo_app/core/network/token_storage.dart';
import 'package:vexgo_app/data/repositories/ai_chatbot_repository.dart';
import 'package:vexgo_app/features/user/ai_chatbot/ai_chatbot_cubit.dart';
import 'package:vexgo_app/features/user/round_trip/round_trip_request.dart';

const token = 'ab12cd34-1234-4567-8901-123456789012';
const otherToken = 'ab12cd34-1234-4567-8901-123456789013';
const reqUuid = 'b7c3d4e5-f6a7-4b8c-9d0e-1f2a3b4c5d6e';
Map<String, Object?> answer({String session = token, bool handoff = false}) => {
  'sessionToken': session,
  'reply': 'Thông tin từ hệ thống',
  'intent': 'GENERAL',
  'citations': <Object>[],
  'requiresHumanHandoff': handoff,
  'latencyMs': 15,
  if (handoff) 'handoffReason': 'EXPLICIT_HUMAN_REQUEST',
};
Map<String, Object?> trip() => {
  'tripId': 833,
  'code': 'QA',
  'operator': 'Hoa Mai',
  'origin': 'TP.HCM',
  'destination': 'Đà Lạt',
  'departureDate': '2026-11-08',
  'departureTime': '22:00',
  'arrivalTime': null,
  'vehicleType': 'Ghế ngồi',
  'price': null,
  'availableSeats': 2,
  'bookingUrl': 'https://untrusted.example/path',
};
Map<String, Object?> history({
  String session = token,
  List<Object?>? messages,
}) => {
  'sessionToken': session,
  'status': 'ACTIVE',
  'messages':
      messages ??
      [
        {
          'id': 1,
          'role': 'ASSISTANT',
          'content': 'Phản hồi đã lưu',
          'createdAt': '2026-11-08T10:00:00Z',
          'requiresHumanHandoff': false,
          'citations': null,
          'toolCalls': null,
        },
      ],
};
http.Response ok(Object? value, [int status = 200]) => http.Response(
  jsonEncode({'data': value}),
  status,
  headers: {'content-type': 'application/json'},
);
http.Response failure(int status) => http.Response(
  jsonEncode({
    'statusCode': status,
    'error': status == 404 ? 'SESSION_NOT_FOUND' : 'QA_ERROR',
    'message': 'sensitive-server-message',
  }),
  status,
  headers: {'content-type': 'application/json'},
);
RealAiChatbotRepository repo(
  Future<http.Response> Function(http.Request) handler,
) =>
    RealAiChatbotRepository(client: ApiClient(httpClient: MockClient(handler)));
AiChatbotCubit cubit(
  Future<http.Response> Function(http.Request) handler, {
  Duration recoveryPollDelay = Duration.zero,
  int maxRecoveryPolls = 2,
}) {
  final c = AiChatbotCubit(
    repository: repo(handler),
    recoveryPollDelay: recoveryPollDelay,
    maxRecoveryPolls: maxRecoveryPolls,
  );
  addTearDown(c.close);
  return c;
}

void main() {
  setUp(() {
    TokenStorage.setStorageAdapterForTesting(InMemorySecureStorageAdapter());
  });

  test(
    'history attaches owner bearer, guest omits it, and reads USER messages',
    () async {
      var requests = 0;
      final r = repo((request) async {
        expect(
          request.headers['Authorization'],
          requests++ == 0 ? null : 'Bearer qa-owner',
        );
        return ok(
          history(
            messages: [
              {
                'id': 1,
                'role': 'USER',
                'content': 'Câu hỏi đã lưu',
                'createdAt': '2026-11-08T10:00:00Z',
                'requiresHumanHandoff': false,
                'citations': null,
                'toolCalls': null,
              },
            ],
          ),
        );
      });
      await r.history(token);
      await TokenStorage.saveAccessToken('qa-owner');
      expect((await r.history(token)).messages.single.role, 'USER');
      expect(requests, 2);
    },
  );

  test(
    'expired history bearer refreshes without changing identity or posting chat again',
    () async {
      await TokenStorage.saveTokens(
        accessToken: 'expired-owner',
        refreshToken: 'qa-refresh',
      );
      final version = TokenStorage.sessionVersion;
      var reads = 0, refreshes = 0;
      final r = repo((request) async {
        if (request.url.path.endsWith('/auth/refresh')) {
          refreshes++;
          expect(request.method, 'POST');
          return ok({
            'accessToken': 'fresh-owner',
            'refreshToken': 'fresh-refresh',
          });
        }
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/ai-chatbot/sessions/$token/messages');
        reads++;
        if (request.headers['Authorization'] == 'Bearer expired-owner') {
          return failure(401);
        }
        expect(request.headers['Authorization'], 'Bearer fresh-owner');
        return ok(history());
      });
      await r.history(token);
      expect(reads, 2);
      expect(refreshes, 1);
      expect(TokenStorage.sessionVersion, version);
    },
  );

  test(
    'parse real reply shape and nullable trip fields, reject invalid required data',
    () {
      final data = answer()..['suggestedTrips'] = [trip()];
      final reply = AiChatReply.fromJson(data);
      expect(reply.suggestedTrips.single.tripId, 833);
      expect(reply.suggestedTrips.single.price, isNull);
      expect(reply.suggestedQuestions, isEmpty);
      expect(() => reply.suggestedTrips.clear(), throwsUnsupportedError);
      for (final malformed in [
        answer()..['requiresHumanHandoff'] = 'true',
        answer()..['sessionToken'] = '../secret',
        answer()..['latencyMs'] = -1,
        answer()..remove('reply'),
      ]) {
        expect(() => AiChatReply.fromJson(malformed), throwsFormatException);
      }
      expect(
        () =>
            AiSuggestedTrip.fromJson(trip()..['departureDate'] = '2026-02-31'),
        throwsFormatException,
      );
      expect(
        () => AiSuggestedTrip.fromJson(trip()..['price'] = 0.5),
        throwsFormatException,
      );
      expect(
        () => AiSuggestedTrip.fromJson(trip()..['departureTime'] = '24:00'),
        throwsFormatException,
      );
    },
  );

  test('history uses its own shape; invalid roles rejected', () {
    final parsed = AiChatHistory.fromJson(history());
    expect(parsed.messages.single.content, 'Phản hồi đã lưu');
    expect(parsed.messages.single.suggestedTrips, isEmpty);
    expect(
      () => AiChatHistory.fromJson(
        history(
          messages: [
            {
              'id': 1,
              'role': 'BOT',
              'content': 'x',
              'createdAt': '2026-11-08T00:00:00Z',
              'requiresHumanHandoff': false,
            },
          ],
        ),
      ),
      throwsFormatException,
    );
  });

  test(
    'repository sends guest contract, then authenticated optional bearer and tenant',
    () async {
      var count = 0;
      final r = repo((request) async {
        expect(request.url.path, '/api/v1/ai-chatbot/messages');
        expect(request.method, 'POST');
        final body = jsonDecode(request.body) as Map;
        expect(body['message'], 'Hỏi chính sách');
        if (count++ == 0) {
          expect(request.headers['Authorization'], isNull);
          expect(body.containsKey('sessionToken'), false);
        } else {
          expect(request.headers['Authorization'], 'Bearer qa-token');
          expect(body['nhaXeId'], 3);
          expect(body['sessionToken'], token);
        }
        return ok(answer());
      });
      await r.send(message: ' Hỏi chính sách ');
      await TokenStorage.saveAccessToken('qa-token');
      await r.send(
        message: 'Hỏi chính sách',
        sessionToken: token,
        companyId: 3,
      );
      expect(count, 2);
    },
  );

  test(
    'validation blocks invalid payload before HTTP; history token cannot inject path',
    () async {
      var calls = 0;
      final r = repo((_) async {
        calls++;
        return ok(answer());
      });
      await expectLater(r.send(message: ' '), throwsArgumentError);
      await expectLater(r.send(message: 'x' * 2001), throwsArgumentError);
      await expectLater(
        r.send(message: 'x', companyId: 0),
        throwsArgumentError,
      );
      await expectLater(r.history('../private'), throwsFormatException);
      expect(calls, 0);
    },
  );

  test(
    'suggestions envelope, read-only history endpoint and missing-session404',
    () async {
      var calls = 0;
      final r = repo((request) async {
        calls++;
        expect(request.method, 'GET');
        if (request.url.path.endsWith('/suggestions')) {
          return ok([
            {
              'id': 's',
              'category': 'POLICY',
              'question': 'Hỏi?',
              'description': 'Mô tả',
            },
          ]);
        }
        expect(request.url.path, '/api/v1/ai-chatbot/sessions/$token/messages');
        return calls == 2 ? ok(history()) : failure(404);
      });
      expect((await r.suggestions()).single.question, 'Hỏi?');
      expect((await r.history(token)).messages.length, 1);
      await expectLater(
        r.history(token),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 404)),
      );
    },
  );

  test(
    'repository accepts rotated send session token, rejects invalid/history mismatch and late prior-identity reply',
    () async {
      final r = repo((_) async => ok(answer(session: otherToken)));
      final rotated = await r.send(message: 'x', sessionToken: token);
      expect(rotated.sessionToken, otherToken);
      final invalidTokenRepo = repo(
        (_) async => ok(answer(session: 'not-a-valid-uuid')),
      );
      await expectLater(
        invalidTokenRepo.send(message: 'x', sessionToken: token),
        throwsFormatException,
      );
      await expectLater(r.history(token), throwsFormatException);
      final gate = Completer<http.Response>();
      final old = repo((_) => gate.future).send(message: 'old');
      await Future<void>.delayed(Duration.zero);
      await TokenStorage.clearTokens();
      gate.complete(ok(answer()));
      await expectLater(old, throwsA(isA<UnauthorizedException>()));
    },
  );

  test(
    'cubit adopts rotated sessionToken when backend expires old session TTL without losing exchanges or locking uncertain',
    () async {
      final sentTokens = <Object?>[];
      final historyPaths = <String>[];
      var postCalls = 0;
      final c = cubit((request) async {
        if (request.method == 'GET') {
          historyPaths.add(request.url.path);
          return ok(history(session: otherToken));
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sentTokens.add(body['sessionToken']);
        postCalls++;
        if (postCalls == 1) {
          return ok(answer(session: token)..['reply'] = 'Trả lời phiên cũ');
        }
        return ok(
          answer(session: otherToken)..['reply'] = 'Trả lời phiên mới #$postCalls',
        );
      });

      c.setDraft('Câu hỏi 1');
      await c.send();
      expect(c.state.sessionToken, token);
      expect(c.state.exchanges.length, 1);
      expect(c.state.uncertain, false);

      // Simulate backend TTL expiry: client sends old token, backend rotates to otherToken
      c.setDraft('Câu hỏi 2 sau khi hết TTL');
      await c.send();
      expect(c.state.sessionToken, otherToken);
      expect(c.state.uncertain, false);
      expect(c.state.error, isNull);
      expect(c.state.draft, isEmpty);
      expect(c.state.exchanges.length, 2);
      expect(c.state.exchanges[0].question, 'Câu hỏi 1');
      expect(c.state.exchanges[0].answer.reply, 'Trả lời phiên cũ');
      expect(c.state.exchanges[1].question, 'Câu hỏi 2 sau khi hết TTL');
      expect(c.state.exchanges[1].answer.reply, 'Trả lời phiên mới #2');

      // Next send and history readback use the rotated sessionToken
      c.setDraft('Câu hỏi 3');
      await c.send();
      expect(c.state.exchanges.length, 3);
      expect(sentTokens, [null, token, otherToken]);

      await c.readHistory();
      expect(historyPaths, ['/api/v1/ai-chatbot/sessions/$otherToken/messages']);
      expect(c.state.historyError, isNull);
      expect(c.state.historySnapshot?.sessionToken, otherToken);
    },
  );

  test('single flight and preserve a new draft typed while sending', () async {
    var calls = 0;
    final gate = Completer<http.Response>();
    final c = cubit((_) {
      calls++;
      return gate.future;
    });
    c.setDraft('Câu đầu');
    final pending = c.send();
    await c.send();
    await Future<void>.delayed(Duration.zero);
    c.setDraft('Câu tiếp theo');
    gate.complete(ok(answer(handoff: true)));
    await pending;
    expect(calls, 1);
    expect(c.state.exchanges.single.question, 'Câu đầu');
    expect(c.state.draft, 'Câu tiếp theo');
    expect(c.state.requiresHumanHandoff, true);
    expect(c.state.handoffReason, 'EXPLICIT_HUMAN_REQUEST');
    expect(c.state.sessionToken, token);
  });

  test(
    'blank/overlong draft blocked, errors do not disclose raw server details',
    () async {
      var calls = 0;
      final c = cubit((_) async {
        calls++;
        return failure(400);
      });
      await c.send();
      c.setDraft('a' * 2001);
      await c.send();
      expect(calls, 0);
      c.setDraft('valid');
      await c.send();
      expect(c.state.draft, 'valid');
      expect(c.state.error, isNot(contains('sensitive-server-message')));
      expect(c.state.uncertain, false);
      expect(c.state.canSend, true);
    },
  );

  test(
    'timeout first POST checks request status, keeps draft and blocks retry until explicit new conversation',
    () async {
      var postCalls = 0;
      var recoveryCalls = 0;
      final c = cubit((r) async {
        if (r.method == 'POST') {
          postCalls++;
        } else if (r.url.path.contains('/requests/')) {
          recoveryCalls++;
        }
        throw http.ClientException('offline');
      });
      c.setDraft('Câu chưa rõ');
      await c.send();
      expect(c.state.uncertain, true);
      expect(c.state.draft, 'Câu chưa rõ');
      expect(c.state.sessionToken, isNull);
      expect(c.state.canRecoverPendingRequest, true);
      c.setDraft('Câu chưa rõ');
      expect(c.state.error, isNotNull);
      await c.send();
      await c.readHistory();
      expect(postCalls, 1);
      expect(recoveryCalls, 1);
      c.newConversation(keepDraft: true);
      expect(c.state.uncertain, false);
      expect(c.state.canRecoverPendingRequest, false);
      expect(c.state.draft, 'Câu chưa rõ');
    },
  );

  test(
    '500 checks recovery once and marks uncertain if still 500; malformed200 marks uncertain; 429 stays retryable and never auto retries',
    () async {
      for (final status in [500, 200, 429]) {
        var postCalls = 0;
        var recoveryCalls = 0;
        final c = cubit((r) async {
          if (r.method == 'POST') {
            postCalls++;
          } else if (r.url.path.contains('/requests/')) {
            recoveryCalls++;
          }
          return status == 200 ? ok({'reply': 'incomplete'}) : failure(status);
        });
        c.setDraft('Câu hỏi');
        await c.send();
        expect(postCalls, 1);
        expect(recoveryCalls, status == 500 ? 1 : 0);
        expect(c.state.uncertain, status != 429);
        expect(c.state.draft, 'Câu hỏi');
      }
    },
  );

  test(
    'history readback never silently unlocks uncertain POST or drops local user messages',
    () async {
      var sends = 0;
      final c = cubit((r) async {
        if (r.method == 'GET') return ok(history());
        if (sends++ == 0) return ok(answer());
        return failure(500);
      });
      c.setDraft('first');
      await c.send();
      c.setDraft('second');
      await c.send();
      await c.readHistory();
      expect(c.state.historySnapshot!.messages.length, 1);
      expect(c.state.exchanges.single.question, 'first');
      expect(c.state.uncertain, true);
      expect(c.state.draft, 'second');
      await c.send();
      expect(sends, 2);
    },
  );

  test('history404 preserves known token, local exchange and draft', () async {
    final c = cubit(
      (r) async => r.method == 'POST' ? ok(answer()) : failure(404),
    );
    c.setDraft('first');
    await c.send();
    c.setDraft('next');
    await c.readHistory();
    expect(c.state.historyError, contains('Chưa tìm thấy'));
    expect(c.state.sessionToken, token);
    expect(c.state.exchanges.length, 1);
    expect(c.state.draft, 'next');
  });

  test('logout clears visible state and ignores late send', () async {
    final gate = Completer<http.Response>();
    final c = cubit((_) => gate.future);
    c.setDraft('private');
    final pending = c.send();
    await Future<void>.delayed(Duration.zero);
    await TokenStorage.clearTokens();
    gate.complete(ok(answer()));
    await pending;
    expect(c.state.exchanges, isEmpty);
    expect(c.state.sessionToken, isNull);
    expect(c.state.draft, isEmpty);
    expect(c.state.sending, false);
  });

  test(
    'login replacement clears acknowledged guest chat and prior handoff',
    () async {
      final c = cubit((_) async => ok(answer(handoff: true)));
      c.setDraft('guest');
      await c.send();
      await TokenStorage.saveAccessToken('new-user');
      expect(c.state.exchanges, isEmpty);
      expect(c.state.requiresHumanHandoff, false);
      expect(c.state.sessionToken, isNull);
    },
  );

  test(
    'tenant switch/new conversation/close discard late HTTP without emitting',
    () async {
      for (final action in ['tenant', 'new', 'close']) {
        final gate = Completer<http.Response>();
        final c = AiChatbotCubit(repository: repo((_) => gate.future));
        c.setDraft('old');
        final pending = c.send();
        await Future<void>.delayed(Duration.zero);
        if (action == 'tenant') {
          c.setCompany(3);
        } else if (action == 'new') {
          c.newConversation();
        } else {
          await c.close();
        }
        gate.complete(ok(answer()));
        await pending;
        if (action != 'close') {
          expect(c.state.exchanges, isEmpty);
          expect(c.state.companyId, action == 'tenant' ? 3 : null);
          await c.close();
        }
      }
    },
  );

  test(
    'suggestions failure does not block manual send; late history discarded after tenant change',
    () async {
      final gate = Completer<http.Response>();
      final c = cubit((r) async {
        if (r.url.path.endsWith('/suggestions')) return failure(500);
        if (r.method == 'GET') return gate.future;
        return ok(answer());
      });
      await c.loadSuggestions();
      expect(c.state.suggestionsError, isNotNull);
      c.setDraft('manual');
      await c.send();
      final pending = c.readHistory();
      await Future<void>.delayed(Duration.zero);
      c.setCompany(3);
      gate.complete(ok(history()));
      await pending;
      expect(c.state.historySnapshot, isNull);
      expect(c.state.loadingHistory, false);
    },
  );

  test('session token is redacted from ApiClient debug URI', () {
    final url = Uri.parse(
      'https://api.example/api/v1/ai-chatbot/sessions/$token/messages',
    );
    expect(ApiClient.sanitizeUriForLog(url), isNot(contains(token)));
  });

  group('Stage 2 P1-12, P1-13, P1-14, P1-25', () {
    test(
      'P1-12: handoff validates input, attaches bearer (with refresh), and parses result',
      () async {
        var calls = 0;
        final unvalidated = repo((_) async {
          calls++;
          return ok({});
        });
        await expectLater(
          unvalidated.handoff(
            sessionToken: 'bad-token',
            nhaXeId: 1,
            requestId: reqUuid,
          ),
          throwsFormatException,
        );
        await expectLater(
          unvalidated.handoff(
            sessionToken: token,
            nhaXeId: 1,
            requestId: 'not-uuid-v4',
          ),
          throwsFormatException,
        );
        await expectLater(
          unvalidated.handoff(
            sessionToken: token,
            nhaXeId: 0,
            requestId: reqUuid,
          ),
          throwsArgumentError,
        );
        await expectLater(
          unvalidated.handoff(
            sessionToken: token,
            nhaXeId: 1,
            requestId: reqUuid,
            clientNote: 'x' * 501,
          ),
          throwsArgumentError,
        );
        expect(calls, 0);

        await TokenStorage.saveTokens(
          accessToken: 'expired-jwt',
          refreshToken: 'refresh-jwt',
        );
        var refreshes = 0;
        final r = repo((request) async {
          if (request.url.path.endsWith('/auth/refresh')) {
            refreshes++;
            return ok({
              'accessToken': 'fresh-jwt',
              'refreshToken': 'fresh-refresh',
            });
          }
          expect(request.method, 'POST');
          expect(
            request.url.path,
            '/api/v1/ai-chatbot/sessions/$token/handoff',
          );
          if (request.headers['Authorization'] == 'Bearer expired-jwt') {
            return failure(401);
          }
          expect(request.headers['Authorization'], 'Bearer fresh-jwt');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body, {
            'nhaXeId': 5,
            'requestId': reqUuid,
            'clientNote': 'Cần hỗ trợ',
          });
          return ok({
            'conversationId': 101,
            'status': 'CHO_TIEP_NHAN',
            'created': true,
          });
        });

        final res = await r.handoff(
          sessionToken: token,
          nhaXeId: 5,
          requestId: reqUuid,
          clientNote: ' Cần hỗ trợ ',
        );
        expect(refreshes, 1);
        expect(res.conversationId, 101);
        expect(res.status, 'CHO_TIEP_NHAN');
        expect(res.created, true);

        final gate = Completer<http.Response>();
        final inFlight = repo((_) => gate.future).handoff(
          sessionToken: token,
          nhaXeId: 5,
          requestId: reqUuid,
        );
        await Future<void>.delayed(Duration.zero);
        await TokenStorage.clearTokens();
        gate.complete(
          ok({'conversationId': 101, 'status': 'CHO_TIEP_NHAN', 'created': true}),
        );
        await expectLater(inFlight, throwsA(isA<UnauthorizedException>()));
      },
    );

    test(
      'P1-13: AiChatReply parses round-trip fields, validates untrusted/invalid URLs, and builds RoundTripRequest route',
      () {
        final returnTrip = {
          ...trip(),
          'tripId': 901,
          'code': 'VG-901',
          'origin': 'Đà Lạt',
          'destination': 'TP.HCM',
          'departureDate': '2026-11-12',
          'departureTime': '14:00',
          'price': 310000,
        };
        final reply = AiChatReply.fromJson({
          ...answer(),
          'isRoundTrip': true,
          'suggestedTrips': [trip()],
          'suggestedReturnTrips': [returnTrip],
          'roundTripBookingUrl':
              '/trips?tripType=round-trip&from=TP.HCM&to=%C4%90%C3%A0%20L%E1%BA%A1t&date=2026-11-08&returnDate=2026-11-12',
        });

        expect(reply.isRoundTrip, true);
        expect(reply.hasRoundTripSection, true);
        expect(reply.suggestedReturnTrips.single.tripId, 901);
        expect(reply.roundTripBookingUrl, startsWith('/trips?'));

        final target = reply.roundTripSearchTarget;
        expect(target, isNotNull);
        expect(target!.originQueryValue, 'TP.HCM');
        expect(target.destinationQueryValue, 'Đà Lạt');
        expect(target.departureDate, '2026-11-08');
        expect(target.returnDate, '2026-11-12');

        final routeUri = target.toRouteUri('/round-trip/search');
        final parsedRouteReq = RoundTripRequest.fromRoute(
          query: routeUri.queryParameters,
        );
        expect(parsedRouteReq.origin.id, 'TP.HCM');
        expect(parsedRouteReq.destination.id, 'Đà Lạt');
        expect(parsedRouteReq.departureDate, DateTime(2026, 11, 8));
        expect(parsedRouteReq.returnDate, DateTime(2026, 11, 12));

        // Rejects malformed round-trip fields
        expect(
          () => AiChatReply.fromJson({...answer(), 'isRoundTrip': 'yes'}),
          throwsFormatException,
        );
        expect(
          () => AiChatReply.fromJson({...answer(), 'roundTripBookingUrl': 123}),
          throwsFormatException,
        );

        // External/untrusted URL is ignored; invalid return date produces null target
        final invalidDates = AiChatReply.fromJson({
          ...answer(),
          'isRoundTrip': true,
          'roundTripBookingUrl':
              'https://evil.example/trips?from=HCM&to=DL&date=2026-11-12&returnDate=2026-11-08',
          'suggestedTrips': [trip()],
          'suggestedReturnTrips': [
            {...returnTrip, 'departureDate': '2026-11-05'},
          ],
        });
        expect(invalidDates.roundTripSearchTarget, isNull);
      },
    );

    test(
      'P1-14: repository sends requestId + recoveryKey and requestStatus passes x-recovery-key header',
      () async {
        final r = repo((request) async {
          if (request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body['requestId'], reqUuid);
            expect(body['recoveryKey'], 'rcv_secret_key_123');
            return ok(answer()..['requestId'] = reqUuid);
          }
          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/ai-chatbot/requests/$reqUuid');
          expect(request.url.queryParameters, isEmpty);
          expect(request.headers['x-recovery-key'], 'rcv_secret_key_123');
          return ok({
            'requestId': reqUuid,
            'status': 'COMPLETED',
            'sessionToken': token,
            'result': answer(),
          });
        });

        final sendRes = await r.send(
          message: 'Hỏi chính sách',
          requestId: reqUuid,
          recoveryKey: 'rcv_secret_key_123',
        );
        expect(sendRes.requestId, reqUuid);

        final statusRes = await r.requestStatus(
          reqUuid,
          recoveryKey: 'rcv_secret_key_123',
        );
        expect(statusRes.status, AiRequestRecoveryStatus.completed);
        expect(statusRes.result?.reply, 'Thông tin từ hệ thống');
      },
    );

    test(
      'P1-14: cubit recovers COMPLETED reply after POST timeout (including PROCESSING -> COMPLETED poll) without locking uncertain',
      () async {
        String? capturedReqId;
        String? capturedRecoveryKey;
        var getCalls = 0;

        final c = cubit((request) async {
          if (request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            capturedReqId = body['requestId'] as String?;
            capturedRecoveryKey = body['recoveryKey'] as String?;
            expect(capturedReqId, isNotNull);
            expect(capturedRecoveryKey, isNotNull);
            throw http.ClientException('timeout');
          }
          expect(request.method, 'GET');
          expect(
            request.url.path,
            '/api/v1/ai-chatbot/requests/$capturedReqId',
          );
          expect(request.headers['x-recovery-key'], capturedRecoveryKey);
          getCalls++;
          if (getCalls == 1) {
            return ok({
              'requestId': capturedReqId,
              'status': 'PROCESSING',
              'sessionToken': null,
            });
          }
          return ok({
            'requestId': capturedReqId,
            'status': 'COMPLETED',
            'sessionToken': token,
            'result': answer()..['reply'] = 'Phản hồi đã phục hồi',
          });
        });

        c.setDraft('Câu hỏi bị timeout');
        await c.send();

        expect(getCalls, 2);
        expect(c.state.uncertain, false);
        expect(c.state.sending, false);
        expect(c.state.recoveringRequest, false);
        expect(c.state.error, isNull);
        expect(c.state.draft, isEmpty);
        expect(c.state.sessionToken, token);
        expect(c.state.exchanges.single.answer.reply, 'Phản hồi đã phục hồi');
        expect(c.state.pendingRequestId, isNull);
      },
    );

    test(
      'P1-14: cubit keeps pendingRequestId when PROCESSING exceeds polls, then manual recoverPendingRequest unlocks and completes',
      () async {
        String? capturedReqId;
        var allowComplete = false;

        final c = cubit((request) async {
          if (request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            capturedReqId = body['requestId'] as String?;
            throw http.ClientException('timeout');
          }
          if (!allowComplete) {
            return ok({
              'requestId': capturedReqId,
              'status': 'PROCESSING',
              'sessionToken': token,
            });
          }
          return ok({
            'requestId': capturedReqId,
            'status': 'COMPLETED',
            'sessionToken': token,
            'result': answer()..['reply'] = 'Phục hồi thủ công thành công',
          });
        }, maxRecoveryPolls: 1);

        c.setDraft('Câu hỏi lâu');
        await c.send();

        expect(c.state.uncertain, true);
        expect(c.state.canRecoverPendingRequest, true);
        expect(c.state.sessionToken, token);
        expect(c.state.draft, 'Câu hỏi lâu');

        allowComplete = true;
        await c.recoverPendingRequest();

        expect(c.state.uncertain, false);
        expect(c.state.draft, isEmpty);
        expect(
          c.state.exchanges.single.answer.reply,
          'Phục hồi thủ công thành công',
        );
        expect(c.state.canRecoverPendingRequest, false);
      },
    );

    test(
      'P1-14: FAILED/404 recovery unlocks retry with identical requestId; editing draft generates a new requestId',
      () async {
        final postedRequestIds = <String>[];
        var postCalls = 0;

        final c = cubit((request) async {
          if (request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            postedRequestIds.add(body['requestId'] as String);
            postCalls++;
            if (postCalls == 1) {
              throw http.ClientException('offline');
            }
            if (postCalls == 2) {
              return ok(answer()..['reply'] = 'Thành công khi retry');
            }
            return ok(answer()..['reply'] = 'Câu hỏi mới');
          }
          return failure(404);
        });

        c.setDraft('Câu hỏi A');
        await c.send();
        expect(c.state.uncertain, false);
        expect(c.state.canSend, true);
        expect(c.state.draft, 'Câu hỏi A');

        // Retrying exact same draft reuses the same requestId (idempotent)
        await c.send();
        expect(postedRequestIds.length, 2);
        expect(postedRequestIds[1], postedRequestIds[0]);
        expect(c.state.exchanges.length, 1);

        // Editing to a new draft generates a new requestId
        c.setDraft('Câu hỏi B');
        await c.send();
        expect(postedRequestIds.length, 3);
        expect(postedRequestIds[2], isNot(postedRequestIds[0]));
      },
    );

    test('P1-25: cubit error messages localize to English when LocaleController is en', () async {
      LocaleController.instance.value = const Locale('en');
      addTearDown(LocaleController.instance.resetForTesting);

      var mode = 'suggestions_fail';
      final c = cubit((r) async {
        if (mode == 'suggestions_fail' && r.url.path.endsWith('/suggestions')) {
          return failure(500);
        }
        if (mode == '429') return failure(429);
        if (mode == '400') return failure(400);
        if (mode == '401') return failure(401);
        if (mode == 'history404' && r.method == 'GET') return failure(404);
        if (mode == 'history500' && r.method == 'GET') return failure(500);
        return ok(answer());
      });

      await c.loadSuggestions();
      expect(
        c.state.suggestionsError,
        LocaleController.strings.uiUnableToLoadSuggestionsYouCanStillEnter,
      );
      expect(c.state.suggestionsError, contains('Unable to load suggestions'));

      await c.send();
      expect(c.state.error, contains('between 1 and 2,000 characters'));

      c.setDraft('Hello');
      mode = '429';
      await c.send();
      expect(c.state.error, contains('too quickly'));

      mode = '400';
      await c.send();
      expect(c.state.error, contains('Unable to send'));

      mode = '401';
      await c.send();
      expect(c.state.error, contains('session has expired'));

      mode = 'ok';
      await c.send();
      mode = 'history404';
      await c.readHistory();
      expect(c.state.historyError, contains('No history was found'));

      mode = 'history500';
      await c.readHistory();
      expect(c.state.historyError, contains('Unable to load history'));
    });
  });
}
