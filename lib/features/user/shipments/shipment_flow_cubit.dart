import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/network/token_storage.dart';
import '../../../core/network/vietqr_config.dart';
import '../../../data/models/shipment_model.dart';
import '../../../data/repositories/shipment_repository.dart';

export '../../../data/models/shipment_model.dart';

enum ShipmentCreationPhase {
  editing,
  submitting,
  created,
  uncertain,
  invalidated,
}

class ShipmentFlowState {
  final ShipmentCreationPhase phase;
  final bool cancelling, cancellationUncertain;
  final ShipmentCancellation? cancellation;
  final String? cancellationError;
  final String? cancellationWaybill;
  final ShipmentDraft? draft;
  final List<ShipmentRoute> routes;
  final int? selectedRouteId;
  final ShipmentOptions? options;
  final ShipmentQuote? quote;
  final bool quoting;
  final String? quoteError, quoteFingerprint;
  final DateTime? quotedAt;
  final String? sendDate;
  final ShipmentRecord? record;
  final ShipmentIdentity? recovery;
  final ShipmentLookup? lookup;
  final ShipmentLookup? paymentSnapshot;
  final ShipmentPage? myShipments;
  final bool searching, loadingOptions, lookingUp, loadingMine, refreshing;
  final String? searchError,
      optionsError,
      createError,
      lookupError,
      listError,
      refreshError;
  final Map<String, String> fieldErrors;
  final DateTime? verifiedAt;
  final DateTime? nextPaymentReadAt;
  const ShipmentFlowState({
    this.phase = ShipmentCreationPhase.editing,
    this.cancelling = false,
    this.cancellationUncertain = false,
    this.cancellation,
    this.cancellationError,
    this.cancellationWaybill,
    this.draft,
    this.routes = const [],
    this.selectedRouteId,
    this.options,
    this.record,
    this.quote,
    this.quoting = false,
    this.quoteError,
    this.quoteFingerprint,
    this.quotedAt,
    this.sendDate,
    this.recovery,
    this.lookup,
    this.paymentSnapshot,
    this.myShipments,
    this.searching = false,
    this.loadingOptions = false,
    this.lookingUp = false,
    this.loadingMine = false,
    this.refreshing = false,
    this.searchError,
    this.optionsError,
    this.createError,
    this.lookupError,
    this.listError,
    this.refreshError,
    this.fieldErrors = const {},
    this.verifiedAt,
    this.nextPaymentReadAt,
  });

  // Explicit null setters avoid silently retaining data after a failed/new read.
  ShipmentFlowState copyWith({
    ShipmentCreationPhase? phase,
    bool? cancelling,
    bool? cancellationUncertain,
    ShipmentCancellation? Function()? cancellation,
    String? Function()? cancellationError,
    String? Function()? cancellationWaybill,
    ShipmentDraft? Function()? draft,
    List<ShipmentRoute>? routes,
    int? Function()? selectedRouteId,
    ShipmentOptions? Function()? options,
    ShipmentQuote? Function()? quote,
    bool? quoting,
    String? Function()? quoteError,
    String? Function()? quoteFingerprint,
    DateTime? Function()? quotedAt,
    String? Function()? sendDate,
    ShipmentRecord? Function()? record,
    ShipmentIdentity? Function()? recovery,
    ShipmentLookup? Function()? lookup,
    ShipmentLookup? Function()? paymentSnapshot,
    ShipmentPage? Function()? myShipments,
    bool? searching,
    bool? loadingOptions,
    bool? lookingUp,
    bool? loadingMine,
    bool? refreshing,
    String? Function()? searchError,
    String? Function()? optionsError,
    String? Function()? createError,
    String? Function()? lookupError,
    String? Function()? listError,
    String? Function()? refreshError,
    Map<String, String>? fieldErrors,
    DateTime? Function()? verifiedAt,
    DateTime? Function()? nextPaymentReadAt,
  }) => ShipmentFlowState(
    phase: phase ?? this.phase,
    cancelling: cancelling ?? this.cancelling,
    cancellationUncertain: cancellationUncertain ?? this.cancellationUncertain,
    cancellation: cancellation != null ? cancellation() : this.cancellation,
    cancellationError: cancellationError != null
        ? cancellationError()
        : this.cancellationError,
    cancellationWaybill: cancellationWaybill != null
        ? cancellationWaybill()
        : this.cancellationWaybill,
    draft: draft != null ? draft() : this.draft,
    routes: routes ?? this.routes,
    selectedRouteId: selectedRouteId != null
        ? selectedRouteId()
        : this.selectedRouteId,
    options: options != null ? options() : this.options,
    quote: quote != null ? quote() : this.quote,
    quoting: quoting ?? this.quoting,
    quoteError: quoteError != null ? quoteError() : this.quoteError,
    quoteFingerprint: quoteFingerprint != null
        ? quoteFingerprint()
        : this.quoteFingerprint,
    quotedAt: quotedAt != null ? quotedAt() : this.quotedAt,
    sendDate: sendDate != null ? sendDate() : this.sendDate,
    record: record != null ? record() : this.record,
    recovery: recovery != null ? recovery() : this.recovery,
    lookup: lookup != null ? lookup() : this.lookup,
    paymentSnapshot: paymentSnapshot != null
        ? paymentSnapshot()
        : this.paymentSnapshot,
    myShipments: myShipments != null ? myShipments() : this.myShipments,
    searching: searching ?? this.searching,
    loadingOptions: loadingOptions ?? this.loadingOptions,
    lookingUp: lookingUp ?? this.lookingUp,
    loadingMine: loadingMine ?? this.loadingMine,
    refreshing: refreshing ?? this.refreshing,
    searchError: searchError != null ? searchError() : this.searchError,
    optionsError: optionsError != null ? optionsError() : this.optionsError,
    createError: createError != null ? createError() : this.createError,
    lookupError: lookupError != null ? lookupError() : this.lookupError,
    listError: listError != null ? listError() : this.listError,
    refreshError: refreshError != null ? refreshError() : this.refreshError,
    fieldErrors: Map.unmodifiable(fieldErrors ?? this.fieldErrors),
    verifiedAt: verifiedAt != null ? verifiedAt() : this.verifiedAt,
    nextPaymentReadAt: nextPaymentReadAt != null
        ? nextPaymentReadAt()
        : this.nextPaymentReadAt,
  );
}

/// One owner per shipments flow; UI must retain it across create/result screens.
/// No timers: UI may refresh while visible, at most once per 15 seconds.
class ShipmentFlowCubit extends Cubit<ShipmentFlowState> {
  final ShipmentRepository repository;
  final VietQrReceivingAccount account;
  final DateTime Function() now;
  late final int _session;
  late final StreamSubscription<void> _changes, _invalidations;
  int _quote = 0;
  int _search = 0,
      _options = 0,
      _lookup = 0,
      _list = 0,
      _refresh = 0,
      _detail = 0;
  bool _mutation = false;
  int _cancel = 0;
  bool _closing = false;
  final Set<String> _unverifiedCancellations = {};
  final Set<String> _ineligibleCancellations = {};
  String? _lookupPhone;
  String? _lookupCode;
  ShipmentFlowCubit({
    required this.repository,
    this.account = VietQrConfig.account,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now,
       super(const ShipmentFlowState()) {
    _session = TokenStorage.sessionVersion;
    _changes = TokenStorage.sessionChanges.listen((_) => invalidate());
    _invalidations = TokenStorage.sessionInvalidations.listen(
      (_) => invalidate(),
    );
  }
  bool get _current =>
      !isClosed &&
      !_closing &&
      _session == TokenStorage.sessionVersion &&
      state.phase != ShipmentCreationPhase.invalidated;
  bool get _editable =>
      _current && !_mutation && state.phase == ShipmentCreationPhase.editing;
  String _message(Object error) => error is ApiException
      ? error.message
      : error is ShipmentValidationException
      ? error.toString()
      : LocaleController.strings.uiUnableToVerifyServerDataCheckYourConnection;
  void invalidate() {
    if (isClosed || state.phase == ShipmentCreationPhase.invalidated) return;
    _cancel++;
    _unverifiedCancellations.clear();
    _ineligibleCancellations.clear();
    _lookupPhone = null;
    _lookupCode = null;
    _quote++;
    _search++;
    _options++;
    _lookup++;
    _list++;
    _refresh++;
    emit(const ShipmentFlowState(phase: ShipmentCreationPhase.invalidated));
  }

  void clearRouteSelection() {
    if (!_editable) return;
    _search++;
    _options++;
    _quote++;
    emit(
      state.copyWith(
        routes: [],
        selectedRouteId: () => null,
        options: () => null,
        draft: () => null,
        quote: () => null,
        quoteFingerprint: () => null,
        searching: false,
        loadingOptions: false,
        quoting: false,
        searchError: () => null,
        optionsError: () => null,
        quoteError: () => null,
      ),
    );
  }

  Future<void> searchRoutes({
    required String from,
    required String to,
    required String date,
    int page = 1,
  }) async {
    if (!_editable) return;
    final request = ++_search;
    ++_quote;
    ++_options;
    emit(
      state.copyWith(
        searching: true,
        sendDate: () => date,
        quote: () => null,
        quoting: false,
        quoteError: () => null,
        quoteFingerprint: () => null,
        loadingOptions: false,
        routes: [],
        selectedRouteId: () => null,
        options: () => null,
        draft: () => null,
        searchError: () => null,
        optionsError: () => null,
      ),
    );
    try {
      final routes = await repository.searchRoutes(
        from: from,
        to: to,
        date: date,
        page: page,
      );
      if (!_current || request != _search) return;
      emit(state.copyWith(searching: false, routes: List.unmodifiable(routes)));
    } catch (e) {
      if (_current && request == _search) {
        emit(state.copyWith(searching: false, searchError: () => _message(e)));
      }
    }
  }

  Future<void> selectRoute(int routeId) async {
    if (!_editable || !state.routes.any((t) => t.id == routeId)) return;
    final request = ++_options;
    ++_quote;
    emit(
      state.copyWith(
        selectedRouteId: () => routeId,
        quote: () => null,
        quoting: false,
        quoteError: () => null,
        quoteFingerprint: () => null,
        loadingOptions: true,
        options: () => null,
        draft: () => null,
        optionsError: () => null,
        createError: () => null,
        fieldErrors: {},
      ),
    );
    try {
      final options = await repository.loadOptions(routeId);
      if (!_current || request != _options) return;
      if (options.routeId != routeId) {
        throw const FormatException('Wrong trip');
      }
      emit(
        state.copyWith(
          loadingOptions: false,
          options: () => options,
          optionsError: () =>
              options.senders.isEmpty || options.receivers.isEmpty
              ? LocaleController.strings.uiThisRouteDoesNotHaveEnoughDropOff
              : null,
        ),
      );
    } catch (e) {
      if (_current && request == _options) {
        emit(
          state.copyWith(
            loadingOptions: false,
            optionsError: () => _message(e),
          ),
        );
      }
    }
  }

  void updateDraft(ShipmentDraft draft) {
    if (!_editable) return;
    ++_quote;
    emit(
      state.copyWith(
        quote: () => null,
        quoting: false,
        quoteError: () => null,
        quoteFingerprint: () => null,
        draft: () => draft,
        fieldErrors: {},
        createError: () => null,
      ),
    );
  }

  String _fingerprint(ShipmentDraft draft) => jsonEncode(draft.toJson());

  bool hasCurrentQuoteFor(ShipmentDraft draft) {
    final age = state.quotedAt == null
        ? null
        : now().toUtc().difference(state.quotedAt!);
    return _current &&
        draft.errors.isEmpty &&
        !state.quoting &&
        state.quote != null &&
        age != null &&
        !age.isNegative &&
        age <= const Duration(minutes: 2) &&
        state.quoteFingerprint == _fingerprint(draft);
  }

  void invalidateQuote() {
    if (!_editable) return;
    _quote++;
    emit(
      state.copyWith(
        quote: () => null,
        quoteFingerprint: () => null,
        quotedAt: () => null,
        quoteError: () => null,
        quoting: false,
      ),
    );
  }

  Future<void> refreshQuote() async {
    if (!_editable || state.draft == null) return;
    final draft = state.draft!;
    if (draft.errors.isNotEmpty ||
        draft.routeId != state.selectedRouteId ||
        draft.sendDate != state.sendDate) {
      emit(
        state.copyWith(
          fieldErrors: {
            ...draft.errors,
            'quote':
                LocaleController.strings.uiCheckTheRouteShippingDateAndItemDetails,
          },
        ),
      );
      return;
    }
    final request = ++_quote, fingerprint = _fingerprint(draft);
    emit(
      state.copyWith(
        quoting: true,
        quote: () => null,
        quoteError: () => null,
        quoteFingerprint: () => null,
        quotedAt: () => null,
      ),
    );
    try {
      final quote = await repository.quote(draft);
      if (!_current ||
          request != _quote ||
          state.draft == null ||
          _fingerprint(state.draft!) != fingerprint) {
        return;
      }
      emit(
        state.copyWith(
          quoting: false,
          quote: () => quote,
          quoteFingerprint: () => fingerprint,
          quotedAt: () => now().toUtc(),
        ),
      );
    } catch (e) {
      if (_current && request == _quote) {
        emit(state.copyWith(quoting: false, quoteError: () => _message(e)));
      }
    }
  }

  Future<void> create() async {
    if (!_editable) return;
    final l10n = LocaleController.strings;
    final draft = state.draft, options = state.options;
    if (draft == null) {
      emit(state.copyWith(fieldErrors: {'draft': l10n.uiEnterShippingDetails}));
      return;
    }
    final errors = {...draft.errors};
    if (options == null ||
        options.routeId != draft.routeId ||
        state.selectedRouteId != draft.routeId) {
      errors['routeId'] = l10n.uiLoadShippingOptionsForTheCorrectRoute;
    } else {
      if (!(options.senders.any((p) => p.id == draft.senderPointId))) {
        errors['senderPointId'] = l10n.uiTheDropOffPointIsNotOnThe;
      }
      if (!(options.receivers.any((p) => p.id == draft.receiverPointId))) {
        errors['receiverPointId'] = l10n.uiTheCollectionPointIsNotOnTheSelected;
      }
      for (var i = 0; i < draft.items.length; i++) {
        if (!options.categories.any((c) => c.id == draft.items[i].categoryId)) {
          errors['items.$i.categoryId'] = l10n.uiThisItemTypeIsNoLongerValid;
        }
      }
    }
    if (draft.sendDate != state.sendDate) {
      errors['sendDate'] = l10n.uiTheShippingDateHasChangedSearchRoutesAgain;
    }
    final age = state.quotedAt == null
        ? null
        : now().toUtc().difference(state.quotedAt!);
    if (errors.isEmpty &&
        (state.quoting ||
            state.quote == null ||
            age == null ||
            age.isNegative ||
            age > const Duration(minutes: 2) ||
            state.quoteFingerprint != _fingerprint(draft))) {
      errors['quote'] = l10n.uiRequestANewQuoteForTheCurrentDetails;
    }
    if (errors.isNotEmpty) {
      emit(state.copyWith(fieldErrors: errors));
      return;
    }
    await _submit(draft);
  }

  /// Explicit retry uses the same repository-held idempotency key and payload.
  Future<void> retryUncertainCreation() async {
    if (!_current ||
        _mutation ||
        state.phase != ShipmentCreationPhase.uncertain ||
        state.draft == null) {
      return;
    }
    await _submit(state.draft!, retryUncertain: true);
  }

  Future<void> _submit(
    ShipmentDraft draft, {
    bool retryUncertain = false,
  }) async {
    _mutation = true;
    emit(
      state.copyWith(
        phase: ShipmentCreationPhase.submitting,
        fieldErrors: {},
        createError: () => null,
      ),
    );
    try {
      final record = await repository.create(
        draft,
        retryUncertain: retryUncertain,
      );
      if (!_current) return;
      emit(
        state.copyWith(
          phase: ShipmentCreationPhase.created,
          record: () => record,
          recovery: () => record.identity,
          lookup: () => null,
          verifiedAt: () => null,
        ),
      );
    } catch (e) {
      if (!_current) return;
      final rejected =
          e is ApiException &&
          e.statusCode >= 400 &&
          e.statusCode < 500 &&
          e.statusCode != 408 &&
          e.statusCode != 409;
      emit(
        state.copyWith(
          phase: rejected
              ? ShipmentCreationPhase.editing
              : ShipmentCreationPhase.uncertain,
          recovery: () => e is ShipmentCreationUncertain ? e.identity : null,
          fieldErrors: e is ApiException
              ? {for (final d in e.details) d.field: d.message}
              : {},
          createError: () => rejected
              ? _message(e)
              : LocaleController.strings.uiShipmentCreationIsUnconfirmedDoNotCreateIt,
        ),
      );
    } finally {
      _mutation = false;
    }
  }

  String? cancellationCode({bool fromLookup = false}) => fromLookup
      ? state.lookup?.waybillCode
      : state.record?.identity.waybillCode;

  bool canCancelShipment({bool fromLookup = false}) {
    if (!_current || _mutation || state.cancelling) {
      return false;
    }
    final code = cancellationCode(fromLookup: fromLookup);
    if (code == null ||
        _unverifiedCancellations.contains(code) ||
        _ineligibleCancellations.contains(code) ||
        (state.cancellation?.waybillCode == code &&
            state.cancellation?.status == ShipmentStatus.cancelled)) {
      return false;
    }
    if (fromLookup) {
      return state.lookup?.status == ShipmentStatus.created &&
          _lookupCode == code &&
          _lookupPhone != null;
    }
    return state.record?.status == ShipmentStatus.created &&
        validShipmentPhone(state.record!.senderPhone);
  }

  String? _cancellationPhone(bool fromLookup) =>
      fromLookup ? _lookupPhone : state.record?.senderPhone;

  void _applyCancellationSnapshot(String code, ShipmentLookup snapshot) {
    final record = state.record;
    if (record != null &&
        record.identity.waybillCode == code &&
        snapshot.orderCode != record.identity.orderCode) {
      throw FormatException(
        LocaleController.strings.uiTheReturnedStatusBelongsToAnotherShipment,
      );
    }
    if (snapshot.status != ShipmentStatus.created) {
      _unverifiedCancellations.remove(code);
    }
    emit(
      state.copyWith(
        record: () => record != null && record.identity.waybillCode == code
            ? record.copyWithTracking(
                status: snapshot.rawStatus,
                paymentStatus: snapshot.rawPaymentStatus,
                history: snapshot.timeline,
              )
            : record,
        lookup: () =>
            state.lookup?.waybillCode == code ? snapshot : state.lookup,
        paymentSnapshot: () => null,
        verifiedAt: () => null,
        myShipments: () => null,
      ),
    );
  }

  Future<void> cancelShipment({
    bool fromLookup = false,
    String? reason,
    List<int>? itemIds,
    List<int>? itemIndices,
  }) async {
    if (!canCancelShipment(fromLookup: fromLookup)) return;
    final l10n = LocaleController.strings;
    final code = cancellationCode(fromLookup: fromLookup)!,
        phone = _cancellationPhone(fromLookup)!;
    if ((reason?.trim().length ?? 0) > 255) {
      emit(
        state.copyWith(
          cancellationWaybill: () => code,
          cancellationError: () =>
              l10n.uiCancellationReasonMustBeAtMost255Characters,
        ),
      );
      return;
    }
    final normalizedItemIds = itemIds?.toSet().toList();
    final normalizedItemIndices = itemIndices?.toSet().toList();
    if ((normalizedItemIds?.any((id) => id <= 0) ?? false) ||
        (normalizedItemIndices?.any((idx) => idx < 0) ?? false)) {
      emit(
        state.copyWith(
          cancellationWaybill: () => code,
          cancellationError: () => l10n.uiInvalidShipmentCancelSelection,
        ),
      );
      return;
    }
    _mutation = true;
    _unverifiedCancellations.add(code);
    final request = ++_cancel;
    _refresh++;
    _lookup++;
    _detail++;
    _list++;
    emit(
      state.copyWith(
        cancelling: true,
        cancellationWaybill: () => code,
        refreshing: false,
        lookingUp: false,
        loadingMine: false,
        cancellation: () => null,
        cancellationError: () => null,
        paymentSnapshot: () => null,
        verifiedAt: () => null,
      ),
    );
    try {
      final result = await repository.cancel(
        waybillCode: code,
        phone: phone,
        reason: reason,
        itemIds: normalizedItemIds,
        itemIndices: normalizedItemIndices,
      );
      if (!_current || request != _cancel) return;
      _unverifiedCancellations.remove(code);
      final record = state.record, lookup = state.lookup;
      final isPartial = result.isPartial;
      final cancelledSet = result.cancelledItemIds.toSet();
      ShipmentRecord? updatedRecord = record;
      if (record?.identity.waybillCode == code) {
        if (isPartial) {
          final remainingItems = record!.items
              .where((item) => !cancelledSet.contains(item.id))
              .toList();
          final nextTotal = result.newTotalFee ?? record.totalFee;
          final candidateBase = nextTotal - record.serviceFee + record.discount;
          final keepBreakdown =
              (record.serviceFee != 0 || record.discount != 0) &&
              candidateBase >= 0;
          updatedRecord = record.copyWithTracking(
            status: result.rawStatus,
            items: remainingItems,
            totalFee: nextTotal,
            baseFee: keepBreakdown ? candidateBase : nextTotal,
            serviceFee: keepBreakdown ? record.serviceFee : 0,
            discount: keepBreakdown ? record.discount : 0,
            outstandingAmount: () => record.outstandingAmount == null
                ? null
                : math.max(0, nextTotal - (record.paidAmount ?? 0)),
            history: [
              ...record.timeline,
              ShipmentTimelineEntry(result.rawStatus, result.updatedAt),
            ],
          );
        } else {
          updatedRecord = record!.copyWithTracking(
            status: 'DA_HUY',
            history: [
              ...record.timeline,
              ShipmentTimelineEntry('DA_HUY', result.updatedAt),
            ],
          );
        }
      }
      final updatedLookup = lookup?.waybillCode == code
          ? lookup!.copyWithTracking(
              status: isPartial ? result.rawStatus : 'DA_HUY',
              amount: isPartial ? (result.newTotalFee ?? lookup.amount) : null,
              packageCount: isPartial
                  ? (updatedRecord?.identity.waybillCode == code
                        ? updatedRecord!.items.fold<int>(
                            0,
                            (sum, item) => sum + item.quantity,
                          )
                        : (result.remainingItemsCount ?? lookup.packageCount))
                  : null,
              history: [
                ...lookup.timeline,
                ShipmentTimelineEntry(
                  isPartial ? result.rawStatus : 'DA_HUY',
                  result.updatedAt,
                ),
              ],
            )
          : lookup;
      emit(
        state.copyWith(
          cancelling: false,
          cancellation: () => result,
          cancellationUncertain: false,
          record: () => updatedRecord,
          lookup: () => updatedLookup,
          myShipments: () => null,
        ),
      );
    } catch (e) {
      if (!_current || request != _cancel) return;
      final definite =
          e is ApiException &&
          e.statusCode >= 400 &&
          e.statusCode < 500 &&
          e.statusCode != 408;
      if (definite) {
        _unverifiedCancellations.remove(code);
        if (const {
          'SHIPMENT_CANNOT_BE_CANCELLED_ONLINE',
          'SHIPMENT_ALREADY_CANCELLED',
        }.contains(e.errorCode)) {
          _ineligibleCancellations.add(code);
        }
      }
      emit(
        state.copyWith(
          cancelling: false,
          cancellationUncertain: !definite,
          cancellationError: () => definite
              ? _message(e)
              : l10n.uiCancellationIsUnconfirmedCheckStatusDoNotResubmit,
        ),
      );
      if (definite) {
        try {
          final snapshot = await repository.lookup(
            waybillCode: code,
            phone: phone,
          );
          if (_current && request == _cancel) {
            _applyCancellationSnapshot(code, snapshot);
            if (snapshot.status == ShipmentStatus.cancelled) {
              emit(state.copyWith(cancellationError: () => null));
            }
          }
        } catch (_) {
          /* Keep the cancellation failure and the previous data. */
        }
      }
    } finally {
      _mutation = false;
      if (_current && request == _cancel) {
        emit(state.copyWith(cancelling: false));
      }
    }
  }

  Future<void> refreshCancellationStatus({bool fromLookup = false}) async {
    if (!_current || _mutation || state.cancelling) return;
    final code = cancellationCode(fromLookup: fromLookup),
        phone = _cancellationPhone(fromLookup);
    if (code == null || phone == null) return;
    _mutation = true;
    final request = ++_cancel;
    emit(state.copyWith(cancelling: true));
    try {
      final snapshot = await repository.lookup(waybillCode: code, phone: phone);
      if (!_current || request != _cancel) return;
      _applyCancellationSnapshot(code, snapshot);
      emit(
        state.copyWith(
          cancelling: false,
          cancellationUncertain:
              snapshot.status == ShipmentStatus.created &&
              state.cancellationUncertain,
          cancellationError: () => snapshot.status == ShipmentStatus.cancelled
              ? null
              : state.cancellationError,
        ),
      );
    } catch (e) {
      if (_current && request == _cancel) {
        emit(
          state.copyWith(
            cancelling: false,
            cancellationError: () => _message(e),
          ),
        );
      }
    } finally {
      _mutation = false;
    }
  }

  Future<void> lookup({
    required String waybillCode,
    required String phone,
  }) async {
    if (!_current || _mutation) return;
    _lookupPhone = null;
    _lookupCode = null;
    final request = ++_lookup;
    emit(
      state.copyWith(
        lookingUp: true,
        lookup: () => null,
        verifiedAt: () => null,
        lookupError: () => null,
      ),
    );
    try {
      final result = await repository.lookup(
        waybillCode: waybillCode,
        phone: phone,
      );
      if (!_current || request != _lookup) return;
      _lookupPhone = phone.trim();
      _lookupCode = result.waybillCode;
      emit(
        state.copyWith(
          lookingUp: false,
          lookup: () => result,
          cancellation: () => null,
          cancellationUncertain: _unverifiedCancellations.contains(
            result.waybillCode,
          ),
          cancellationWaybill: () => result.waybillCode,
          cancellationError: () => null,
          verifiedAt: () => now().toUtc(),
        ),
      );
    } catch (e) {
      if (_current && request == _lookup) {
        emit(state.copyWith(lookingUp: false, lookupError: () => _message(e)));
      }
    }
  }

  Future<void> loadMine({
    int page = 1,
    int pageSize = 10,
    String search = '',
    ShipmentStatus? status,
  }) async {
    if (!_current) return;
    final request = ++_list;
    emit(
      state.copyWith(
        loadingMine: true,
        myShipments: () => null,
        listError: () => null,
      ),
    );
    try {
      final result = await repository.listMine(
        page: page,
        pageSize: pageSize,
        search: search,
        status: status,
      );
      if (!_current || request != _list) return;
      emit(state.copyWith(loadingMine: false, myShipments: () => result));
    } catch (e) {
      if (_current && request == _list) {
        emit(state.copyWith(loadingMine: false, listError: () => _message(e)));
      }
    }
  }

  Future<void> openDetail(int shipmentId) async {
    if (!_current ||
        _mutation ||
        state.phase == ShipmentCreationPhase.uncertain) {
      return;
    }
    final request = ++_detail;
    ++_refresh;
    emit(
      state.copyWith(
        phase: ShipmentCreationPhase.created,
        refreshing: true,
        record: () => null,
        recovery: () => null,
        paymentSnapshot: () => null,
        verifiedAt: () => null,
        refreshError: () => null,
        nextPaymentReadAt: () => null,
      ),
    );
    try {
      final record = await repository.detail(shipmentId);
      if (!_current || request != _detail) return;
      emit(
        state.copyWith(
          refreshing: false,
          record: () => record,
          cancellation: () => null,
          cancellationUncertain: _unverifiedCancellations.contains(
            record.identity.waybillCode,
          ),
          cancellationWaybill: () => record.identity.waybillCode,
          cancellationError: () => null,
          recovery: () => record.identity,
        ),
      );
    } catch (e) {
      if (_current && request == _detail) {
        emit(
          state.copyWith(refreshing: false, refreshError: () => _message(e)),
        );
      }
    }
  }

  Future<void> recoverKnownCreation() async {
    if (!_current ||
        _mutation ||
        state.refreshing ||
        state.recovery == null ||
        state.draft == null) {
      return;
    }
    final identity = state.recovery!, draft = state.draft!;
    emit(state.copyWith(refreshing: true, refreshError: () => null));
    try {
      final record = await repository.detail(identity.shipmentId);
      if (!_current) return;
      if (record.identity.orderId != identity.orderId ||
          record.identity.orderCode != identity.orderCode ||
          record.identity.waybillCode != identity.waybillCode ||
          record.senderPointId != draft.senderPointId ||
          record.receiverPointId != draft.receiverPointId ||
          record.expectedSendDate != draft.sendDate ||
          normalizeShipmentPhone(record.senderPhone) !=
              normalizeShipmentPhone(draft.senderPhone)) {
        throw const FormatException('Recovery record does not match creation');
      }
      emit(
        state.copyWith(
          refreshing: false,
          phase: ShipmentCreationPhase.created,
          record: () => record,
        ),
      );
    } catch (e) {
      if (_current) {
        emit(
          state.copyWith(refreshing: false, refreshError: () => _message(e)),
        );
      }
    }
  }

  Future<void> refreshPayment() async {
    if (!_current ||
        _mutation ||
        state.refreshing ||
        state.lookingUp ||
        (state.record == null ||
            state.record!.status == ShipmentStatus.cancelled)) {
      return;
    }
    final localNow = now().toUtc();
    if (state.nextPaymentReadAt != null &&
        localNow.isBefore(state.nextPaymentReadAt!)) {
      return;
    }
    final record = state.record!, request = ++_refresh;
    // Hide previous QR immediately; failure must never keep a stale payment action.
    emit(
      state.copyWith(
        refreshing: true,
        paymentSnapshot: () => null,
        verifiedAt: () => null,
        nextPaymentReadAt: () => localNow.add(const Duration(seconds: 15)),
        refreshError: () => null,
      ),
    );
    try {
      final result = await repository.lookup(
        waybillCode: record.identity.waybillCode,
        phone: record.senderPhone,
      );
      if (!_current || request != _refresh) return;
      if (result.orderCode != record.identity.orderCode ||
          result.amount != record.totalFee ||
          result.paymentMethod != record.paymentMethod ||
          result.waybillCode != record.identity.waybillCode) {
        throw const FormatException(
          'Payment lookup belongs to another order or amount',
        );
      }
      emit(
        state.copyWith(
          refreshing: false,
          paymentSnapshot: () => result,
          verifiedAt: () => now().toUtc(),
        ),
      );
    } catch (e) {
      if (_current && request == _refresh) {
        emit(
          state.copyWith(
            refreshing: false,
            refreshError: () => _message(e),
            nextPaymentReadAt: () => now().toUtc().add(
              Duration(
                seconds: e is ApiException && e.statusCode == 429 ? 60 : 15,
              ),
            ),
          ),
        );
      }
    }
  }

  ShipmentLookup? get verifiedPayment {
    if (!_current ||
        state.refreshing ||
        state.record == null ||
        state.paymentSnapshot == null ||
        state.verifiedAt == null) {
      return null;
    }
    final record = state.record!, value = state.paymentSnapshot!;
    final elapsed = now().toUtc().difference(state.verifiedAt!);
    if (elapsed.isNegative ||
        elapsed > const Duration(seconds: 30) ||
        value.orderCode != record.identity.orderCode ||
        value.waybillCode != record.identity.waybillCode ||
        value.amount != record.totalFee ||
        value.paymentMethod != record.paymentMethod) {
      return null;
    }
    return value;
  }

  /// UI recomputes this on ticks/lifecycle resume. A timer never marks a payment paid.
  String? get paymentQrUrl => null;

  @override
  Future<void> close() async {
    _closing = true;
    _cancel++;
    await _changes.cancel();
    await _invalidations.cancel();
    await super.close();
  }
}
