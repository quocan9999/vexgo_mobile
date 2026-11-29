import '../../core/network/api_client.dart';
import '../../core/network/api_exceptions.dart';
import '../../core/network/token_storage.dart';
import '../models/ai_chatbot_model.dart';

abstract class AiChatbotRepository {
  Future<List<AiSuggestion>> suggestions();
  Future<AiChatReply> send({
    required String message,
    String? sessionToken,
    int? companyId,
    String? requestId,
    String? recoveryKey,
  });
  Future<AiRequestStatusResult> requestStatus(
    String requestId, {
    String? recoveryKey,
  });
  Future<AiHandoffResult> handoff({
    required String sessionToken,
    required int nhaXeId,
    required String requestId,
    String? clientNote,
  });
  Future<AiChatHistory> history(String sessionToken);
}

class RealAiChatbotRepository implements AiChatbotRepository {
  final ApiClient client;
  RealAiChatbotRepository({ApiClient? client}) : client = client ?? ApiClient();
  void _check(int version) {
    if (version != TokenStorage.sessionVersion) throw UnauthorizedException();
  }

  @override
  Future<List<AiSuggestion>> suggestions() async {
    final version = TokenStorage.sessionVersion;
    final result = await client.get('/ai-chatbot/suggestions');
    _check(version);
    return aiList(aiMap(result)['data'], AiSuggestion.fromJson);
  }

  @override
  Future<AiChatReply> send({
    required String message,
    String? sessionToken,
    int? companyId,
    String? requestId,
    String? recoveryKey,
  }) async {
    final text = message.trim();
    final trimmedRecovery = recoveryKey?.trim();
    if (text.isEmpty ||
        text.runes.length > 2000 ||
        (companyId != null && companyId < 1) ||
        (trimmedRecovery != null && trimmedRecovery.length > 64)) {
      throw ArgumentError('Invalid chatbot input');
    }
    if (sessionToken != null) aiSessionToken(sessionToken);
    if (requestId != null) aiRequestId(requestId);
    final version = TokenStorage.sessionVersion;
    final result = await client.post(
      '/ai-chatbot/messages',
      body: {
        'message': text,
        'sessionToken': ?sessionToken,
        'nhaXeId': ?companyId,
        'requestId': ?requestId,
        if (trimmedRecovery != null && trimmedRecovery.isNotEmpty)
          'recoveryKey': trimmedRecovery,
      },
      optionalAuth: true,
      expectedSessionVersion: version,
    );
    _check(version);
    // Backend rotates to a new UUID sessionToken when an inactive session
    // expires TTL; AiChatReply.fromJson still enforces valid UUID format.
    return AiChatReply.fromJson(aiMap(result)['data']);
  }

  @override
  Future<AiRequestStatusResult> requestStatus(
    String requestId, {
    String? recoveryKey,
  }) async {
    aiSessionToken(requestId);
    final trimmedRecovery = recoveryKey?.trim();
    if (trimmedRecovery != null && trimmedRecovery.length > 64) {
      throw ArgumentError('Invalid recovery key');
    }
    final version = TokenStorage.sessionVersion;
    final result = await client.get(
      '/ai-chatbot/requests/${Uri.encodeComponent(requestId)}',
      headers: (trimmedRecovery != null && trimmedRecovery.isNotEmpty)
          ? {'x-recovery-key': trimmedRecovery}
          : null,
      optionalAuth: true,
    );
    _check(version);
    final parsed = AiRequestStatusResult.fromJson(aiMap(result)['data']);
    if (parsed.requestId != requestId) {
      throw const FormatException('AI request mismatch');
    }
    return parsed;
  }

  @override
  Future<AiHandoffResult> handoff({
    required String sessionToken,
    required int nhaXeId,
    required String requestId,
    String? clientNote,
  }) async {
    aiSessionToken(sessionToken);
    aiRequestId(requestId);
    final trimmedNote = clientNote?.trim();
    if (nhaXeId < 1 ||
        (trimmedNote != null && trimmedNote.runes.length > 500)) {
      throw ArgumentError('Invalid handoff input');
    }
    final version = TokenStorage.sessionVersion;
    final result = await client.post(
      '/ai-chatbot/sessions/${Uri.encodeComponent(sessionToken)}/handoff',
      body: {
        'nhaXeId': nhaXeId,
        'requestId': requestId,
        if (trimmedNote != null && trimmedNote.isNotEmpty)
          'clientNote': trimmedNote,
      },
      requiresAuth: true,
      expectedSessionVersion: version,
    );
    _check(version);
    return AiHandoffResult.fromJson(aiMap(result)['data']);
  }

  @override
  Future<AiChatHistory> history(String sessionToken) async {
    aiSessionToken(sessionToken);
    final version = TokenStorage.sessionVersion;
    final result = await client.get(
      '/ai-chatbot/sessions/${Uri.encodeComponent(sessionToken)}/messages',
      optionalAuth: true,
    );
    _check(version);
    final history = AiChatHistory.fromJson(aiMap(result)['data']);
    if (history.sessionToken != sessionToken) {
      throw const FormatException('AI session mismatch');
    }
    return history;
  }
}
