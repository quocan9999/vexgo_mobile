import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/data/models/review_model.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:vexgo_app/core/network/token_storage.dart';
import 'package:vexgo_app/core/network/api_exceptions.dart';
import 'cancellation_policy.dart';
import 'package:vexgo_app/core/network/api_client.dart';
import 'package:vexgo_app/core/network/api_config.dart';
import 'package:vexgo_app/data/datasources/remote/review_remote_data_source.dart';
import 'package:vexgo_app/data/models/ticket_model.dart';
import 'package:vexgo_app/data/repositories/booking_repository.dart';
import 'my_tickets_event.dart';
import 'my_tickets_state.dart';

class MyTicketsBloc extends Bloc<MyTicketsEvent, MyTicketsState> {
  final BookingRepository bookingRepository;
  int _generation = 0;
  int get sessionGeneration => _generation;
  String? _sessionKey;
  bool _sessionInitialized = false;
  bool _authenticated;
  bool _reviewSubmitting = false;
  final _uncertainReviews = <String>{};
  String _reviewKey(String id) {
    final ticket = state.tickets.where((t) => t.id == id).firstOrNull;
    return '${TokenStorage.sessionVersion}:${ticket?.trip.id ?? id}';
  }

  bool reviewUncertain(String id) => _uncertainReviews.contains(_reviewKey(id));
  final _reviewSnapshots = <String, ReviewModel?>{};
  int? _cancellationFlight;
  final _uncertainCancellations = <String>{};
  bool cancellationUncertain(String id) =>
      _uncertainCancellations.contains('${TokenStorage.sessionVersion}:$id');

  void setSession(String? key) {
    if (_sessionInitialized &&
        _sessionKey == key &&
        _authenticated == (key != null)) {
      return;
    }
    _sessionInitialized = true;
    _sessionKey = key;
    _authenticated = key != null;
    _generation++;
    _reviewSubmitting = false;
    _reviewSnapshots.clear();
    // Clear synchronously before pending account requests can complete.
    // ignore: invalid_use_of_visible_for_testing_member
    emit(MyTicketsState(requiresLogin: !_authenticated));
    if (_authenticated) add(const LoadMyTicketsEvent());
  }

  final ReviewRemoteDataSource reviewRemoteDataSource;

  MyTicketsBloc({
    BookingRepository? bookingRepository,
    bool authenticated = true,
    ReviewRemoteDataSource? reviewRemoteDataSource,
  }) : _authenticated = authenticated,
       bookingRepository = bookingRepository ?? HybridBookingRepository(),
       reviewRemoteDataSource =
           reviewRemoteDataSource ??
           ReviewRemoteDataSourceImpl(client: ApiClient()),
       super(const MyTicketsState()) {
    on<SyncTicketDetailsEvent>((event, emit) {
      if (!_authenticated || event.sessionGeneration != _generation) return;
      final tickets = List<TicketModel>.from(state.tickets);
      final index = tickets.indexWhere((t) => t.id == event.ticket.id);
      if (index < 0) return;
      tickets[index] = _reviewSnapshots.containsKey(event.ticket.trip.id)
          ? event.ticket.copyWith(
              review: _reviewSnapshots[event.ticket.trip.id],
              clearReview: _reviewSnapshots[event.ticket.trip.id] == null,
            )
          : event.ticket;
      emit(
        state.copyWith(
          tickets: tickets,
          detailsRevision: state.detailsRevision + 1,
          clearMessages: true,
        ),
      );
    });
    on<LoadMyTicketsEvent>(_onLoadMyTickets);
    on<AddNewTicketEvent>(_onAddNewTicket);
    on<ChangeTabEvent>(_onChangeTab);
    on<SearchTicketsEvent>(_onSearchTickets);
    on<CancelTicketEvent>(_onCancelTicket);
    on<CheckCancellationEvent>(_onCheckCancellation);
    on<SubmitTicketReviewEvent>(_onSubmitReview);
    on<RefreshTicketReviewEvent>((e, emit) => _manageReview(e.ticketId, emit));
    on<UpdateTicketReviewEvent>(
      (e, emit) => _manageReview(e.ticketId, emit, update: e.review),
    );
    on<DeleteTicketReviewEvent>(
      (e, emit) => _manageReview(e.ticketId, emit, delete: true),
    );
  }

  Future<void> _onLoadMyTickets(
    LoadMyTicketsEvent event,
    Emitter<MyTicketsState> emit,
  ) async {
    if (!_authenticated) return;
    final generation = _generation;
    emit(state.copyWith(status: MyTicketsStatus.loading, clearMessages: true));

    try {
      final loadedTickets = await bookingRepository.getMyTickets();
      if (generation != _generation) return;

      emit(
        state.copyWith(
          status: MyTicketsStatus.loaded,
          tickets: loadedTickets
              .map(
                (t) => _reviewSnapshots.containsKey(t.trip.id)
                    ? t.copyWith(
                        review: _reviewSnapshots[t.trip.id],
                        clearReview: _reviewSnapshots[t.trip.id] == null,
                      )
                    : t,
              )
              .toList(),
          clearMessages: true,
        ),
      );
    } catch (e) {
      if (generation != _generation) return;
      emit(
        state.copyWith(
          status: MyTicketsStatus.error,
          errorMessage: LocaleController.strings.uiUnableToLoadTicketsWithReason(
            '$e',
          ),
        ),
      );
    }
  }

  void _onAddNewTicket(AddNewTicketEvent event, Emitter<MyTicketsState> emit) {
    if (!_authenticated) return;
    if (event.sessionGeneration != null &&
        event.sessionGeneration != _generation) {
      return;
    }
    if (event.tokenSessionVersion != null &&
        event.tokenSessionVersion != TokenStorage.sessionVersion) {
      return;
    }
    // Avoid duplicate
    final existingIndex = state.tickets.indexWhere(
      (t) => t.id == event.ticket.id,
    );
    List<TicketModel> updatedList;
    if (existingIndex >= 0) {
      updatedList = List.from(state.tickets);
      updatedList[existingIndex] = event.ticket;
    } else {
      updatedList = [event.ticket, ...state.tickets];
    }

    emit(
      state.copyWith(
        status: MyTicketsStatus.loaded,
        tickets: updatedList,
        selectedTab: TicketStatus.upcoming,
        successMessage: LocaleController.strings
            .uiBookingSuccessfulTicketCodeSaved(event.ticket.ticketCode),
      ),
    );
  }

  void _onChangeTab(ChangeTabEvent event, Emitter<MyTicketsState> emit) {
    emit(state.copyWith(selectedTab: event.status, clearMessages: true));
  }

  void _onSearchTickets(
    SearchTicketsEvent event,
    Emitter<MyTicketsState> emit,
  ) {
    emit(state.copyWith(searchQuery: event.query, clearMessages: true));
  }

  void _cancellationResult(
    Emitter<MyTicketsState> emit,
    TicketModel ticket,
    TicketCancellationStatus status,
    String message,
  ) {
    final tickets = List<TicketModel>.from(state.tickets);
    final index = tickets.indexWhere((t) => t.id == ticket.id);
    if (index >= 0) tickets[index] = ticket;
    emit(
      state
          .copyWith(clearMessages: true)
          .copyWith(
            tickets: tickets,
            cancellationStatus: status,
            cancellationTicketId: ticket.id,
            cancellationMessage: message,
            selectedTab: status == TicketCancellationStatus.succeeded
                ? TicketStatus.cancelled
                : null,
            successMessage: status == TicketCancellationStatus.succeeded
                ? message
                : null,
          ),
    );
  }

  Future<void> _onCancelTicket(
    CancelTicketEvent event,
    Emitter<MyTicketsState> emit,
  ) async {
    if (ApiConfig.isDemoMode) {
      await _onDemoCancelTicket(event, emit);
      return;
    }
    if (!_authenticated ||
        (event.sessionGeneration != null &&
            event.sessionGeneration != _generation) ||
        (event.tokenSessionVersion != null &&
            event.tokenSessionVersion != TokenStorage.sessionVersion) ||
        _cancellationFlight == _generation) {
      return;
    }
    final matches = state.tickets.where(
      (t) => t.id == event.ticketId || t.ticketCode == event.ticketId,
    );
    final consented =
        event.quotedTicket ?? (matches.isEmpty ? null : matches.first);
    if (consented == null) return;
    final generation = _generation;
    final version = TokenStorage.sessionVersion;
    bool current() =>
        !isClosed &&
        _authenticated &&
        generation == _generation &&
        version == TokenStorage.sessionVersion;
    if (cancellationUncertain(consented.id)) {
      _cancellationResult(
        emit,
        consented,
        TicketCancellationStatus.uncertain,
        LocaleController
            .strings
            .uiThePreviousCancellationIsUnconfirmedCheckStatusOnly,
      );
      return;
    }
    final reason = event.reason.trim();
    if (!hasUsableCancellationQuote(consented) ||
        reason.isEmpty ||
        reason.length > 500) {
      _cancellationResult(
        emit,
        consented,
        TicketCancellationStatus.failed,
        LocaleController.strings.uiTheFeeOrCancellationReasonIsInvalidRefresh,
      );
      return;
    }
    _cancellationFlight = generation;
    _cancellationResult(
      emit,
      consented,
      TicketCancellationStatus.submitting,
      LocaleController.strings.uiConfirmingTicketCancellation,
    );
    TicketModel latest = consented;
    var submitted = false;
    try {
      final fresh = await bookingRepository.getTicketById(consented.id);
      if (!current()) return;
      if (fresh == null ||
          !fresh.hasFullDetails ||
          fresh.id != consented.id ||
          fresh.ticketCode != consented.ticketCode) {
        throw StateError(
          LocaleController.strings.uiUnableToVerifyTheTicketToCancel,
        );
      }
      latest = fresh;
      if (!state.tickets.any((t) => t.id == fresh.id)) {
        emit(state.copyWith(tickets: [...state.tickets, fresh]));
      }
      if (!hasUsableCancellationQuote(fresh) ||
          !sameCancellationQuote(consented, fresh)) {
        _cancellationResult(
          emit,
          fresh,
          TicketCancellationStatus.failed,
          fresh.cancellation?.reason ??
              LocaleController
                  .strings
                  .uiCancellationFeesOrTicketDetailsHaveChangedReview,
        );
        return;
      }
      submitted = true;
      final response = await bookingRepository.cancelTicket(
        ticketCode: fresh.ticketCode,
        phoneNumber: fresh.passenger.phone,
        reason: reason,
        expectedCancelFeeRate: consented.cancellation!.cancelFeeRate,
        ticketCodes: event.ticketCodes,
        cargoItemIds: event.cargoItemIds,
      );
      if (!current()) return;
      final payload = response['data'] is Map<String, dynamic>
          ? response['data'] as Map<String, dynamic>
          : response;
      if (!confirmsCancellation(
        payload,
        fresh,
        expectedTicketCodes: event.ticketCodes,
      )) {
        throw StateError(
          LocaleController
              .strings
              .uiTheCancellationResponseDoesNotMatchThisTicket,
        );
      }
      final cargoCancellation = CargoCancellationResult.tryParse(
        payload['cargoCancellation'],
      );
      TicketModel applyCargoCancellation(TicketModel target) {
        if (cargoCancellation == null) return target;
        if (cargoCancellation.isFullyCancelled) {
          return target.copyWith(
            cargoStatus: 'DA_HUY',
            cargoItems: const [],
            cargoFee: 0,
          );
        }
        if (cargoCancellation.cancelledItemIds.isNotEmpty) {
          final cancelledSet = cargoCancellation.cancelledItemIds.toSet();
          return target.copyWith(
            cargoStatus: cargoCancellation.status,
            cargoItems: target.cargoItems
                .where((item) => item.id == null || !cancelledSet.contains(item.id))
                .toList(),
          );
        }
        return target.copyWith(cargoStatus: cargoCancellation.status);
      }

      final cancelled = applyCargoCancellation(
        fresh.copyWith(
          status: TicketStatus.cancelled,
          rawStatus: 'HUY',
          cancelReason: reason,
          refundAmount: (payload['refundAmount'] as num?)?.toInt(),
        ),
      );
      if (cargoCancellation != null && fresh.bookingId != null) {
        final bookingKey = fresh.bookingId.toString();
        final updatedSiblings = state.tickets.map((t) {
          if (t.id == cancelled.id) return cancelled;
          if (t.bookingId?.toString() == bookingKey) {
            return applyCargoCancellation(t);
          }
          return t;
        }).toList();
        emit(state.copyWith(tickets: updatedSiblings));
      }
      final strings = LocaleController.strings;
      final cargoSuffix = cargoCancellation == null
          ? ''
          : cargoCancellation.isFullyCancelled
          ? ' ${strings.uiAttachedLuggagePackageCancelledSuffix}'
          : cargoCancellation.cancelledItemIds.isNotEmpty
          ? ' ${strings.uiSelectedLuggageItemsCancelledSuffix(cargoCancellation.cancelledItemIds.length)}'
          : '';
      _cancellationResult(
        emit,
        cancelled,
        TicketCancellationStatus.succeeded,
        payload['refundAmount'] != null
            ? strings.uiTicketCancelledSuccessWithRefund(
                fresh.ticketCode,
                '${payload['refundAmount']}',
                cargoSuffix,
              )
            : strings.uiTicketCancelledSuccess(fresh.ticketCode, cargoSuffix),
      );
    } catch (error) {
      if (!current()) return;
      final rejected =
          error is ApiException &&
          error.statusCode >= 400 &&
          error.statusCode < 500 &&
          error.statusCode != 408;
      if (submitted && !rejected) {
        _uncertainCancellations.add('$version:${consented.id}');
        try {
          final checked = await bookingRepository.getTicketById(consented.id);
          if (!current()) return;
          if (checked != null &&
              checked.hasFullDetails &&
              checked.id == consented.id &&
              checked.ticketCode == consented.ticketCode &&
              checked.status == TicketStatus.cancelled &&
              TicketModel.parseSupportedStatus(checked.rawStatus) ==
                  TicketStatus.cancelled) {
            _uncertainCancellations.remove('$version:${consented.id}');
            _cancellationResult(
              emit,
              checked,
              TicketCancellationStatus.succeeded,
              LocaleController
                  .strings
                  .uiTicketCancellationConfirmedContactSupportWithYourTicket,
            );
            return;
          }
        } catch (_) {
          if (!current()) return;
        }
        _cancellationResult(
          emit,
          latest,
          TicketCancellationStatus.uncertain,
          LocaleController
              .strings
              .uiTicketCancellationIsUnconfirmedCheckStatusDoNot,
        );
      } else {
        final String failureMessage;
        if (error is ApiException &&
            error.errorCode == 'CANCELLATION_QUOTE_EXPIRED') {
          failureMessage = LocaleController
              .strings
              .uiTheCancellationFeeHasChangedReviewAndAgree;
        } else if (error is ApiException &&
            error.errorCode == 'TICKET_CANCELLATION_ACTIVE_SHIPMENT') {
          failureMessage = LocaleController
              .strings
              .uiThisBookingHasAnActiveAccompanyingShipmentContact;
        } else if (error is ApiException &&
            (error.errorCode == 'CARGO_SELECTION_NOT_APPLICABLE' ||
                error.errorCode == 'CONCURRENT_STATUS_UPDATE')) {
          failureMessage = error.message.trim().isNotEmpty
              ? error.message.trim()
              : LocaleController.strings.uiLuggageStatusChangedRefreshAndConfirm;
        } else {
          failureMessage = LocaleController
              .strings
              .uiUnableToCancelTheTicketRefreshItsDetails;
        }
        _cancellationResult(
          emit,
          latest,
          TicketCancellationStatus.failed,
          failureMessage,
        );
      }
    } finally {
      if (_cancellationFlight == generation) _cancellationFlight = null;
    }
  }

  Future<void> _onCheckCancellation(
    CheckCancellationEvent event,
    Emitter<MyTicketsState> emit,
  ) async {
    if (!_authenticated ||
        _cancellationFlight == _generation ||
        !cancellationUncertain(event.ticketId)) {
      return;
    }
    final generation = _generation;
    final version = TokenStorage.sessionVersion;
    final matches = state.tickets.where((t) => t.id == event.ticketId);
    if (matches.isEmpty) return;
    final ticket = matches.first;
    _cancellationFlight = generation;
    _cancellationResult(
      emit,
      ticket,
      TicketCancellationStatus.submitting,
      LocaleController.strings.uiCheckingTicketStatus,
    );
    try {
      final checked = await bookingRepository.getTicketById(event.ticketId);
      if (generation != _generation ||
          version != TokenStorage.sessionVersion ||
          isClosed) {
        return;
      }
      if (checked != null &&
          checked.hasFullDetails &&
          checked.id == ticket.id &&
          checked.ticketCode == ticket.ticketCode &&
          checked.status == TicketStatus.cancelled &&
          TicketModel.parseSupportedStatus(checked.rawStatus) ==
              TicketStatus.cancelled) {
        _uncertainCancellations.remove('$version:${ticket.id}');
        _cancellationResult(
          emit,
          checked,
          TicketCancellationStatus.succeeded,
          LocaleController
              .strings
              .uiTicketCancellationConfirmedContactSupportWithYourTicket,
        );
        return;
      }
    } catch (_) {
      if (generation != _generation ||
          version != TokenStorage.sessionVersion ||
          isClosed) {
        return;
      }
    } finally {
      if (_cancellationFlight == generation) _cancellationFlight = null;
    }
    _cancellationResult(
      emit,
      ticket,
      TicketCancellationStatus.uncertain,
      LocaleController
          .strings
          .uiTicketCancellationIsUnconfirmedCheckAgainLaterDo,
    );
  }

  Future<void> _onDemoCancelTicket(
    CancelTicketEvent event,
    Emitter<MyTicketsState> emit,
  ) async {
    if (!_authenticated) return;
    final generation = _generation;
    final ticketIndex = state.tickets.indexWhere(
      (t) => t.id == event.ticketId || t.ticketCode == event.ticketId,
    );
    if (ticketIndex == -1) {
      emit(
        state.copyWith(
          errorMessage: LocaleController.strings.uiTheTicketToCancelWasNotFound,
          clearMessages: false,
        ),
      );
      return;
    }

    final ticket = state.tickets[ticketIndex];

    // Business Rule sub_uc_huy_ve: Cancellation requires departure eligibility
    if (!ticket.canCancel) {
      emit(
        state.copyWith(
          errorMessage: LocaleController
              .strings
              .uiCancellationUnavailableWithin2Hours30Minutes,
          clearMessages: false,
        ),
      );
      return;
    }

    try {
      final cancelResult = await bookingRepository.cancelTicket(
        ticketCode: ticket.ticketCode,
        phoneNumber: ticket.passenger.phone,
        reason: event.reason,
        expectedCancelFeeRate: ticket.cancelFeeRate,
        ticketCodes: event.ticketCodes,
        cargoItemIds: event.cargoItemIds,
      );

      if (generation != _generation) return;
      final payload = cancelResult['data'] is Map<String, dynamic>
          ? cancelResult['data'] as Map<String, dynamic>
          : cancelResult;

      final serverRefund = (payload['refundAmount'] as num?)?.toInt();

      final updatedTicket = ticket.copyWith(
        status: TicketStatus.cancelled,
        cancelReason: event.reason,
        refundAmount: serverRefund,
      );

      final updatedList = List<TicketModel>.from(state.tickets);
      final currentIndex = updatedList.indexWhere((t) => t.id == ticket.id);
      if (currentIndex < 0) return;
      updatedList[currentIndex] = updatedTicket;

      final successMessage = serverRefund != null
          ? LocaleController.strings.uiDemoTicketCancelledSuccessWithRefund(
              ticket.ticketCode,
              '$serverRefund',
            )
          : LocaleController.strings.uiDemoTicketCancellationSubmitted(
              ticket.ticketCode,
            );

      emit(
        state.copyWith(
          tickets: updatedList,
          selectedTab: TicketStatus.cancelled,
          successMessage: successMessage,
        ),
      );
    } catch (e) {
      if (generation != _generation) return;
      emit(
        state.copyWith(
          errorMessage: LocaleController.strings.uiUnableToCancelTicketWithReason(
            '$e',
          ),
          clearMessages: false,
        ),
      );
    }
  }

  Future<int> _reviewTrip(TicketModel ticket) async {
    final id = int.tryParse(ticket.trip.id);
    if (id != null && id > 0) return id;
    if (ticket.bookingId != null) {
      final booking = await bookingRepository.getBookingById(ticket.bookingId);
      if (booking != null &&
          booking.bookingId.toString() == ticket.bookingId.toString() &&
          booking.tripId > 0) {
        return booking.tripId;
      }
    }
    throw StateError(
      LocaleController.strings.uiUnableToIdentifyTheTripForReviewManagement,
    );
  }

  void _saveReviewSnapshot(
    Emitter<MyTicketsState> emit,
    TicketModel target,
    int tripId,
    ReviewModel? review,
    TicketReviewStatus status,
    String message,
  ) {
    _reviewSnapshots[tripId.toString()] = review;
    emit(
      state.copyWith(
        tickets: state.tickets
            .map(
              (t) => t.id == target.id || int.tryParse(t.trip.id) == tripId
                  ? t.copyWith(review: review, clearReview: review == null)
                  : t,
            )
            .toList(),
        reviewStatus: status,
        reviewTicketId: target.id,
        reviewMessage: message,
      ),
    );
  }

  Future<void> _manageReview(
    String ticketId,
    Emitter<MyTicketsState> emit, {
    ReviewModel? update,
    bool delete = false,
  }) async {
    if (!_authenticated ||
        _reviewSubmitting ||
        ((update != null || delete) && reviewUncertain(ticketId))) {
      return;
    }
    final matches = state.tickets.where((t) => t.id == ticketId).toList();
    if (matches.length != 1) return;
    final ticket = matches.single,
        generation = _generation,
        token = TokenStorage.sessionVersion;
    bool active() =>
        !isClosed &&
        !emit.isDone &&
        _authenticated &&
        generation == _generation &&
        token == TokenStorage.sessionVersion;
    _reviewSubmitting = true;
    emit(
      state.copyWith(
        reviewStatus: update != null || delete
            ? TicketReviewStatus.submitting
            : TicketReviewStatus.loading,
        reviewTicketId: ticketId,
        clearMessages: true,
      ),
    );
    try {
      final tripId = await _reviewTrip(ticket);
      if (!active()) return;
      final mine = await reviewRemoteDataSource.getMyReviews();
      if (!active()) return;
      final candidates = mine.where((r) => r.tripId == tripId).toList();
      final current =
          candidates
              .where((r) => r.reviewId == ticket.review?.reviewId)
              .firstOrNull ??
          (candidates.length == 1 ? candidates.single : null);
      if (candidates.length > 1 && current == null) {
        throw StateError(
          LocaleController.strings.uiThereAreMultipleReviewsForThisTripThe,
        );
      }
      if (update == null && !delete) {
        _uncertainReviews.remove(_reviewKey(ticketId));
        _saveReviewSnapshot(
          emit,
          ticket,
          tripId,
          current,
          TicketReviewStatus.idle,
          LocaleController.strings.uiReviewRefreshed,
        );
        return;
      }
      if (current?.reviewId == null) {
        throw StateError(
          LocaleController.strings.uiThisReviewNoLongerExistsRefreshTheDetails,
        );
      }
      if (delete) {
        await reviewRemoteDataSource.deleteReview(
          reviewId: current!.reviewId!,
          tripId: tripId,
        );
        if (active()) {
          _saveReviewSnapshot(
            emit,
            ticket,
            tripId,
            null,
            TicketReviewStatus.succeeded,
            LocaleController.strings.uiReviewDeleted,
          );
        }
      } else {
        if (current!.isEditable != true) {
          throw StateError(
            LocaleController.strings.uiReviewEditingPeriodExpired,
          );
        }
        final saved = await reviewRemoteDataSource.updateReview(
          reviewId: current.reviewId!,
          tripId: tripId,
          rating: update!.rating,
          comment: update.comment,
        );
        if (active()) {
          _saveReviewSnapshot(
            emit,
            ticket,
            tripId,
            saved,
            TicketReviewStatus.succeeded,
            LocaleController.strings.uiReviewUpdated,
          );
        }
      }
    } catch (e) {
      if (active() &&
          ((e is ApiException && e.statusCode >= 500) ||
              (e is! ApiException &&
                  e is! StateError &&
                  e is! UnsupportedError))) {
        _uncertainReviews.add(_reviewKey(ticketId));
      }
      if (active()) {
        emit(
          state.copyWith(
            reviewStatus:
                (e is ApiException && e.statusCode < 500) ||
                    e is StateError ||
                    e is UnsupportedError
                ? TicketReviewStatus.failed
                : TicketReviewStatus.uncertain,
            reviewTicketId: ticketId,
            reviewMessage: e is ApiException
                ? e.message
                : e is StateError
                ? e.message.toString()
                : LocaleController
                      .strings
                      .uiReviewChangesUnconfirmedRefreshBeforeRetrying,
          ),
        );
      }
    } finally {
      if (generation == _generation) _reviewSubmitting = false;
    }
  }

  Future<void> _onSubmitReview(
    SubmitTicketReviewEvent event,
    Emitter<MyTicketsState> emit,
  ) async {
    if (!_authenticated ||
        _reviewSubmitting ||
        reviewUncertain(event.ticketId)) {
      return;
    }
    final generation = _generation;
    final version = TokenStorage.sessionVersion;
    bool active() =>
        !isClosed &&
        !emit.isDone &&
        _authenticated &&
        generation == _generation &&
        version == TokenStorage.sessionVersion;
    final ticketIndex = state.tickets.indexWhere(
      (t) => t.id == event.ticketId || t.ticketCode == event.ticketId,
    );
    if (ticketIndex == -1) {
      emit(
        state.copyWith(
          errorMessage: LocaleController.strings.uiTicketToReviewNotFound,
        ),
      );
      return;
    }

    final ticket = state.tickets[ticketIndex];

    if (ticket.review != null) {
      emit(state.copyWith(clearMessages: true));
      emit(
        state.copyWith(
          errorMessage:
              LocaleController.strings.uiYouHaveAlreadyReviewedThisTrip,
        ),
      );
      return;
    }

    if (ApiConfig.isDemoMode) {
      if (!active()) return;
      final updatedTicket = ticket.copyWith(review: event.review);
      final updatedList = List<TicketModel>.from(state.tickets);
      final currentIndex = updatedList.indexWhere((t) => t.id == ticket.id);
      if (currentIndex < 0) return;
      updatedList[currentIndex] = updatedTicket;

      emit(
        state.copyWith(
          tickets: updatedList,
          successMessage:
              LocaleController.strings.uiDemoReviewRecordedLocally,
        ),
      );
      return;
    }

    _reviewSubmitting = true;
    emit(
      state.copyWith(
        clearMessages: true,
        reviewStatus: TicketReviewStatus.submitting,
        reviewTicketId: event.ticketId,
      ),
    );
    try {
      // Resolve tripId authoritatively: check ticket.trip.id, or query booking
      int? tripId;
      final parsedTripId = int.tryParse(ticket.trip.id);
      if (parsedTripId != null && parsedTripId > 0) {
        tripId = parsedTripId;
      } else if (ticket.bookingId != null) {
        final booking = await bookingRepository.getBookingById(
          ticket.bookingId,
        );
        if (!active()) return;
        if (booking != null &&
            booking.bookingId.toString() == ticket.bookingId.toString() &&
            booking.tripId > 0) {
          tripId = booking.tripId;
        }
      }

      if (tripId == null || tripId <= 0) {
        final message =
            LocaleController.strings.uiUnableToIdentifyValidTripToSubmitReview;
        emit(
          state.copyWith(
            reviewStatus: TicketReviewStatus.failed,
            reviewTicketId: event.ticketId,
            reviewMessage: message,
            errorMessage: message,
          ),
        );
        return;
      }

      final savedReview = await reviewRemoteDataSource.createReview(
        tripId: tripId,
        rating: event.review.rating.round(),
        comment: event.review.comment,
      );

      if (!active()) return;
      _reviewSnapshots[tripId.toString()] = savedReview;
      final updatedList = List<TicketModel>.from(state.tickets);
      final currentIndex = updatedList.indexWhere((t) => t.id == ticket.id);
      if (currentIndex < 0) return;
      for (var i = 0; i < updatedList.length; i++) {
        final current = updatedList[i];
        if (current.id == ticket.id ||
            int.tryParse(current.trip.id) == tripId) {
          updatedList[i] = current.copyWith(review: savedReview);
        }
      }

      emit(
        state.copyWith(
          tickets: updatedList,
          reviewStatus: TicketReviewStatus.succeeded,
          reviewTicketId: event.ticketId,
          reviewMessage: LocaleController.strings.uiReviewSubmitted,
          successMessage: LocaleController.strings
              .uiThankYouForReviewingOperatorTrip(ticket.trip.operatorName),
        ),
      );
    } catch (e) {
      if (!active()) return;
      if (e is! ApiException || e.statusCode >= 500) {
        _uncertainReviews.add(_reviewKey(event.ticketId));
      }
      final failureMessage = e is ApiException
          ? e.message
          : LocaleController
                .strings
                .uiReviewSubmissionUnconfirmedRefreshBeforeResubmitting;
      emit(
        state.copyWith(
          reviewStatus: e is ApiException && e.statusCode < 500
              ? TicketReviewStatus.failed
              : TicketReviewStatus.uncertain,
          reviewTicketId: event.ticketId,
          reviewMessage: failureMessage,
          errorMessage: failureMessage,
        ),
      );
    } finally {
      if (generation == _generation) _reviewSubmitting = false;
    }
  }
}
