import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/localization/locale_controller.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/network/token_storage.dart';
import '../../../data/models/ai_chatbot_model.dart';
import '../../../data/repositories/ai_chatbot_repository.dart';

export '../../../data/models/ai_chatbot_model.dart';

/// One acknowledged local exchange; history remains a separate read snapshot.
class AiChatExchange {
  final String question;
  final AiChatReply answer;
  const AiChatExchange(this.question, this.answer);
}

class AiChatbotState {
  final List<AiChatExchange> exchanges;
  final List<AiSuggestion> suggestions;
  final String draft;
  final bool sending,
      recoveringRequest,
      loadingSuggestions,
      loadingHistory,
      uncertain;
  final String? error, suggestionsError, historyError;
  final AiChatHistory? historySnapshot;
  // Capabilities, kept in memory only. Never render/log or pass via route URLs.
  final String? sessionToken;
  final String? pendingRequestId;
  final String? pendingRecoveryKey;
  final String? pendingRequestQuestion;
  final String? pendingRequestSessionToken;
  final int? pendingRequestCompanyId;
  final int? companyId;
  const AiChatbotState({
    this.exchanges = const [],
    this.suggestions = const [],
    this.draft = '',
    this.sending = false,
    this.recoveringRequest = false,
    this.loadingSuggestions = false,
    this.loadingHistory = false,
    this.uncertain = false,
    this.error,
    this.suggestionsError,
    this.historyError,
    this.historySnapshot,
    this.sessionToken,
    this.pendingRequestId,
    this.pendingRecoveryKey,
    this.pendingRequestQuestion,
    this.pendingRequestSessionToken,
    this.pendingRequestCompanyId,
    this.companyId,
  });
  bool get canSend =>
      !sending &&
      !recoveringRequest &&
      !loadingHistory &&
      !uncertain &&
      draft.trim().isNotEmpty &&
      draft.trim().runes.length <= 2000;
  bool get canRecoverPendingRequest =>
      pendingRequestId != null &&
      !sending &&
      !recoveringRequest &&
      !loadingHistory;
  bool get requiresHumanHandoff =>
      exchanges.isNotEmpty && exchanges.last.answer.requiresHumanHandoff;
  String? get handoffReason =>
      requiresHumanHandoff ? exchanges.last.answer.handoffReason : null;
  static const _keep = Object();
  AiChatbotState copyWith({
    List<AiChatExchange>? exchanges,
    List<AiSuggestion>? suggestions,
    String? draft,
    bool? sending,
    bool? recoveringRequest,
    bool? loadingSuggestions,
    bool? loadingHistory,
    bool? uncertain,
    Object? error = _keep,
    Object? suggestionsError = _keep,
    Object? historyError = _keep,
    Object? historySnapshot = _keep,
    Object? sessionToken = _keep,
    Object? pendingRequestId = _keep,
    Object? pendingRecoveryKey = _keep,
    Object? pendingRequestQuestion = _keep,
    Object? pendingRequestSessionToken = _keep,
    Object? pendingRequestCompanyId = _keep,
  }) => AiChatbotState(
    exchanges: exchanges == null
        ? this.exchanges
        : List.unmodifiable(exchanges),
    suggestions: suggestions == null
        ? this.suggestions
        : List.unmodifiable(suggestions),
    draft: draft ?? this.draft,
    sending: sending ?? this.sending,
    recoveringRequest: recoveringRequest ?? this.recoveringRequest,
    loadingSuggestions: loadingSuggestions ?? this.loadingSuggestions,
    loadingHistory: loadingHistory ?? this.loadingHistory,
    uncertain: uncertain ?? this.uncertain,
    error: identical(error, _keep) ? this.error : error as String?,
    suggestionsError: identical(suggestionsError, _keep)
        ? this.suggestionsError
        : suggestionsError as String?,
    historyError: identical(historyError, _keep)
        ? this.historyError
        : historyError as String?,
    historySnapshot: identical(historySnapshot, _keep)
        ? this.historySnapshot
        : historySnapshot as AiChatHistory?,
    sessionToken: identical(sessionToken, _keep)
        ? this.sessionToken
        : sessionToken as String?,
    pendingRequestId: identical(pendingRequestId, _keep)
        ? this.pendingRequestId
        : pendingRequestId as String?,
    pendingRecoveryKey: identical(pendingRecoveryKey, _keep)
        ? this.pendingRecoveryKey
        : pendingRecoveryKey as String?,
    pendingRequestQuestion: identical(pendingRequestQuestion, _keep)
        ? this.pendingRequestQuestion
        : pendingRequestQuestion as String?,
    pendingRequestSessionToken: identical(pendingRequestSessionToken, _keep)
        ? this.pendingRequestSessionToken
        : pendingRequestSessionToken as String?,
    pendingRequestCompanyId: identical(pendingRequestCompanyId, _keep)
        ? this.pendingRequestCompanyId
        : pendingRequestCompanyId as int?,
    companyId: companyId,
  );
}

/// Does not navigate, call an LLM provider, persist a token, or send to CSKH.
class AiChatbotCubit extends Cubit<AiChatbotState> {
  final AiChatbotRepository repository;
  final Duration recoveryPollDelay;
  final int maxRecoveryPolls;
  late final StreamSubscription<void> _changes, _invalidations;
  int _generation = 0;
  bool _closing = false;
  AiChatbotCubit({
    required this.repository,
    int? companyId,
    this.recoveryPollDelay = const Duration(milliseconds: 800),
    this.maxRecoveryPolls = 2,
  }) : super(AiChatbotState(companyId: companyId)) {
    if (companyId != null && companyId < 1) {
      throw ArgumentError('Invalid company');
    }
    _changes = TokenStorage.sessionChanges.listen(
      (_) => _reset(state.companyId),
    );
    _invalidations = TokenStorage.sessionInvalidations.listen(
      (_) => _reset(state.companyId),
    );
  }
  bool _current(int generation, int session) =>
      !_closing &&
      !isClosed &&
      _generation == generation &&
      TokenStorage.sessionVersion == session;
  void _reset(int? companyId, {String draft = ''}) {
    if (_closing || isClosed) return;
    _generation++;
    emit(AiChatbotState(companyId: companyId, draft: draft));
  }

  void setCompany(int? id) {
    if (id != null && id < 1) throw ArgumentError('Invalid company');
    if (id != state.companyId) _reset(id);
  }

  /// Explicit user action, especially after an uncertain first POST.
  /// Starts a separate session; it cannot undo/delete the request on the server.
  void newConversation({bool keepDraft = false}) =>
      _reset(state.companyId, draft: keepDraft ? state.draft : '');

  void setDraft(String text) {
    if (!_closing && !isClosed) {
      emit(
        state.copyWith(
          draft: text,
          error: state.uncertain ? state.error : null,
        ),
      );
    }
  }

  Future<void> loadSuggestions() async {
    if (_closing || isClosed || state.loadingSuggestions) return;
    final generation = _generation, session = TokenStorage.sessionVersion;
    emit(state.copyWith(loadingSuggestions: true, suggestionsError: null));
    try {
      final suggestions = await repository.suggestions();
      if (_current(generation, session)) {
        emit(
          state.copyWith(suggestions: suggestions, loadingSuggestions: false),
        );
      }
    } catch (_) {
      if (_current(generation, session)) {
        emit(
          state.copyWith(
            loadingSuggestions: false,
            suggestionsError:
                LocaleController.strings.uiUnableToLoadSuggestionsYouCanStillEnter,
          ),
        );
      }
    }
  }

  Future<void> send() async {
    if (_closing ||
        isClosed ||
        state.sending ||
        state.recoveringRequest ||
        state.loadingHistory ||
        state.uncertain) {
      return;
    }
    final question = state.draft.trim();
    if (question.isEmpty || question.runes.length > 2000) {
      emit(
        state.copyWith(
          error: LocaleController.strings.uiEnterAQuestionBetween1And2000,
        ),
      );
      return;
    }
    final generation = _generation, session = TokenStorage.sessionVersion;
    final originalDraft = state.draft;
    final matchesPendingPayload =
        state.pendingRequestId != null &&
        state.pendingRequestQuestion == question &&
        state.pendingRequestSessionToken == state.sessionToken &&
        state.pendingRequestCompanyId == state.companyId;
    final requestId = matchesPendingPayload
        ? state.pendingRequestId!
        : generateAiUuidV4();
    final recoveryKey = matchesPendingPayload
        ? (state.pendingRecoveryKey ?? generateAiRecoveryKey())
        : generateAiRecoveryKey();

    emit(
      state.copyWith(
        sending: true,
        error: null,
        historySnapshot: null,
        historyError: null,
        pendingRequestId: requestId,
        pendingRecoveryKey: recoveryKey,
        pendingRequestQuestion: question,
        pendingRequestSessionToken: state.sessionToken,
        pendingRequestCompanyId: state.companyId,
      ),
    );
    try {
      final answer = await repository.send(
        message: question,
        sessionToken: state.sessionToken,
        companyId: state.companyId,
        requestId: requestId,
        recoveryKey: recoveryKey,
      );
      if (!_current(generation, session)) return;
      emit(
        state.copyWith(
          sending: false,
          uncertain: false,
          error: null,
          sessionToken: answer.sessionToken,
          exchanges: [...state.exchanges, AiChatExchange(question, answer)],
          draft: state.draft == originalDraft ? '' : state.draft,
          pendingRequestId: null,
          pendingRecoveryKey: null,
          pendingRequestQuestion: null,
          pendingRequestSessionToken: null,
          pendingRequestCompanyId: null,
        ),
      );
    } catch (e) {
      if (!_current(generation, session)) return;
      final shouldRecover =
          e is NetworkException ||
          (e is ApiException &&
              (e.statusCode >= 500 ||
                  e.statusCode == 408 ||
                  (e.statusCode == 409 &&
                      e.errorCode == 'IDEMPOTENCY_CONCURRENT_PROCESSING')));
      if (shouldRecover) {
        await _recoverRequest(
          generation: generation,
          session: session,
          requestId: requestId,
          recoveryKey: recoveryKey,
          question: question,
          originalDraft: originalDraft,
        );
        return;
      }

      if (e is ApiException &&
          e.statusCode == 409 &&
          e.errorCode == 'IDEMPOTENCY_PAYLOAD_MISMATCH') {
        emit(
          state.copyWith(
            sending: false,
            uncertain: false,
            error: LocaleController.strings.uiUnableToSendYourQuestionCheckAndTry,
            pendingRequestId: null,
            pendingRecoveryKey: null,
            pendingRequestQuestion: null,
            pendingRequestSessionToken: null,
            pendingRequestCompanyId: null,
          ),
        );
        return;
      }

      // Parse/unknown errors after HTTP 200 may occur after server-side persistence.
      final uncertain = e is! ApiException;
      final message = uncertain
          ? LocaleController.strings.uiItIsUnclearWhetherYourQuestionWasProcessed
          : e is UnauthorizedException
          ? LocaleController.strings.uiYourSessionHasExpiredSignInAgain
          : e.statusCode == 429
          ? LocaleController.strings.uiYouAreSendingTooQuicklyWaitAndTry
          : LocaleController.strings.uiUnableToSendYourQuestionCheckAndTry;
      emit(
        state.copyWith(sending: false, uncertain: uncertain, error: message),
      );
    }
  }

  Future<void> recoverPendingRequest() async {
    final requestId = state.pendingRequestId;
    if (_closing ||
        isClosed ||
        state.sending ||
        state.recoveringRequest ||
        state.loadingHistory ||
        requestId == null) {
      return;
    }
    final generation = _generation, session = TokenStorage.sessionVersion;
    final question = state.pendingRequestQuestion ?? state.draft.trim();
    final originalDraft = state.draft;
    emit(state.copyWith(recoveringRequest: true, error: null));
    await _recoverRequest(
      generation: generation,
      session: session,
      requestId: requestId,
      recoveryKey: state.pendingRecoveryKey,
      question: question,
      originalDraft: originalDraft,
    );
  }

  Future<void> _recoverRequest({
    required int generation,
    required int session,
    required String requestId,
    required String? recoveryKey,
    required String question,
    required String originalDraft,
  }) async {
    for (var attempt = 0; attempt <= maxRecoveryPolls; attempt++) {
      if (!_current(generation, session)) return;
      try {
        final statusResult = await repository.requestStatus(
          requestId,
          recoveryKey: recoveryKey,
        );
        if (!_current(generation, session)) return;

        switch (statusResult.status) {
          case AiRequestRecoveryStatus.completed:
            final reply = statusResult.result!;
            final shouldClearDraft =
                state.draft == originalDraft || state.draft.trim() == question;
            emit(
              state.copyWith(
                sending: false,
                recoveringRequest: false,
                uncertain: false,
                error: null,
                sessionToken: reply.sessionToken,
                exchanges: [
                  ...state.exchanges,
                  AiChatExchange(question, reply),
                ],
                draft: shouldClearDraft ? '' : state.draft,
                pendingRequestId: null,
                pendingRecoveryKey: null,
                pendingRequestQuestion: null,
                pendingRequestSessionToken: null,
                pendingRequestCompanyId: null,
              ),
            );
            return;

          case AiRequestRecoveryStatus.failed:
            emit(
              state.copyWith(
                sending: false,
                recoveringRequest: false,
                uncertain: false,
                error: LocaleController
                    .strings
                    .uiPreviousRequestDidNotCompleteRetry,
              ),
            );
            return;

          case AiRequestRecoveryStatus.processing:
            if (attempt < maxRecoveryPolls) {
              if (recoveryPollDelay > Duration.zero) {
                await Future<void>.delayed(recoveryPollDelay);
              }
              continue;
            }
            emit(
              state.copyWith(
                sending: false,
                recoveringRequest: false,
                uncertain: true,
                sessionToken: statusResult.sessionToken ?? state.sessionToken,
                error: LocaleController
                    .strings
                    .uiRequestStillProcessingTryAgainLater,
              ),
            );
            return;
        }
      } catch (e) {
        if (!_current(generation, session)) return;
        if (e is ApiException && e.statusCode == 404) {
          emit(
            state.copyWith(
              sending: false,
              recoveringRequest: false,
              uncertain: false,
              error: LocaleController
                  .strings
                  .uiPreviousRequestDidNotCompleteRetry,
            ),
          );
          return;
        }
        if (e is UnauthorizedException) {
          emit(
            state.copyWith(
              sending: false,
              recoveringRequest: false,
              uncertain: false,
              error:
                  LocaleController.strings.uiYourSessionHasExpiredSignInAgain,
            ),
          );
          return;
        }
        emit(
          state.copyWith(
            sending: false,
            recoveringRequest: false,
            uncertain: true,
            error:
                LocaleController.strings.uiItIsUnclearWhetherYourQuestionWasProcessed,
          ),
        );
        return;
      }
    }
  }

  /// Read-only snapshot, never a replacement for local exchanges. ec75064
  /// stores ASSISTANT only and has no request ID to reconcile a timed-out POST.
  Future<void> readHistory() async {
    if (_closing ||
        isClosed ||
        state.sending ||
        state.recoveringRequest ||
        state.loadingHistory ||
        state.sessionToken == null) {
      return;
    }
    final token = state.sessionToken!;
    final generation = _generation, session = TokenStorage.sessionVersion;
    emit(state.copyWith(loadingHistory: true, historyError: null));
    try {
      final history = await repository.history(token);
      if (_current(generation, session)) {
        emit(state.copyWith(loadingHistory: false, historySnapshot: history));
      }
    } catch (e) {
      if (_current(generation, session)) {
        emit(
          state.copyWith(
            loadingHistory: false,
            historyError: e is ApiException && e.statusCode == 404
                ? LocaleController.strings.uiNoHistoryWasFoundForThisSession
                : LocaleController
                      .strings
                      .uiUnableToLoadHistoryYourLocalConversationIs,
          ),
        );
      }
    }
  }

  @override
  Future<void> close() async {
    _closing = true;
    _generation++;
    await _changes.cancel();
    await _invalidations.cancel();
    return super.close();
  }
}
