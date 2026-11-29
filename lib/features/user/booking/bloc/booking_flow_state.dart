import 'booking_rate_limit.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/data/models/booking_cargo_model.dart';
import 'dart:math';
import 'package:vexgo_app/data/models/booking_quote_model.dart';
import 'package:equatable/equatable.dart';
import 'package:vexgo_app/data/models/seat_hold_model.dart';
import 'package:vexgo_app/data/models/seat_model.dart';
import 'package:vexgo_app/data/models/stop_point_model.dart';
import 'package:vexgo_app/data/models/ticket_model.dart';
import 'package:vexgo_app/data/models/trip_model.dart';
import 'package:vexgo_app/data/models/booking_model.dart';
import 'package:vexgo_app/data/models/voucher_model.dart';

enum BookingFlowStatus {
  initial,
  loading,
  loaded,
  submitting,
  success,
  paymentPending,
  failure,
  blockedByBackend,
}

enum BookingStep {
  seatSelection, // 0: Chọn chỗ ngồi
  pickupPoint, // 1: Chọn điểm đón
  dropoffPoint, // 2: Chọn điểm trả
  passengerInfo, // 3: Nhập thông tin hành khách
  tripSummary, // 4: Thông tin chuyến đi & Voucher
  payment, // 5: Thanh toán
}

extension BookingStepExtension on BookingStep {
  int get stepNumber => index + 1;

  String get title {
    switch (this) {
      case BookingStep.seatSelection:
        return LocaleController.strings.uiSelectSeats2828b0;
      case BookingStep.pickupPoint:
        return LocaleController.strings.uiSelectPickUpPoint;
      case BookingStep.dropoffPoint:
        return LocaleController.strings.uiSelectDropOff;
      case BookingStep.passengerInfo:
        return LocaleController.strings.uiPassengerInformation;
      case BookingStep.tripSummary:
        return LocaleController.strings.uiTripInformation;
      case BookingStep.payment:
        return LocaleController.strings.uiPayForTickets;
    }
  }

  String get shortTitle {
    switch (this) {
      case BookingStep.seatSelection:
        return 'Chỗ ngồi';
      case BookingStep.pickupPoint:
        return 'Điểm đón';
      case BookingStep.dropoffPoint:
        return 'Điểm trả';
      case BookingStep.passengerInfo:
        return 'Thông tin';
      case BookingStep.tripSummary:
        return 'Chi tiết';
      case BookingStep.payment:
        return 'Thanh toán';
    }
  }
}

const _unchangedError = Object();

class BookingFlowState extends Equatable {
  /// Matches the shared API/Web limit for holds, quotes and bookings.
  static const maxSeatsPerTrip = 5;

  final BookingRateLimit? rateLimit;
  final BookingCargoState cargo;
  final BookingFlowStatus status;
  final BookingStep step;
  final TripModel? trip;
  final DateTime? date;
  final int targetTicketCount;
  final SeatLayoutModel? seatLayout;
  final int selectedFloor; // 1 hoặc 2
  final List<SeatModel> selectedSeats;
  final List<StopPointModel> availablePickupPoints;
  final StopPointModel? selectedPickupPoint;
  final List<StopPointModel> availableDropoffPoints;
  final StopPointModel? selectedDropoffPoint;
  final String passengerName;
  final String passengerPhone;
  final String passengerEmail;
  final String passengerNote;
  final bool savePassengerInfo;
  final VoucherModel? appliedVoucher;
  final BookingQuoteModel? quote;
  final bool requiresAuthoritativeQuote;
  final bool quoteLoading;
  final String? quoteError;
  final String requestedPromotionCode;
  final List<VoucherModel> availableVouchers;
  final String selectedPaymentMethod;
  final int countdownSeconds;
  final SeatHoldModel? seatHold;
  final TicketModel? createdTicket;
  final List<TicketModel> createdTickets;
  final bool bookingOutcomeUnknown;
  final int? pendingPaymentAmount;
  final bool paymentConfirmed;
  final BookingModel? checkoutBooking;
  final String? errorMessage;
  final int? pendingBookingId;
  final int? pendingPaymentId;
  final String? pendingPaymentUrl;
  final String? pendingQrCodeUrl;
  final String? pendingDeeplink;

  const BookingFlowState({
    this.rateLimit,
    this.cargo = const BookingCargoState(),
    this.status = BookingFlowStatus.initial,
    this.step = BookingStep.seatSelection,
    this.trip,
    this.date,
    this.targetTicketCount = 1,
    this.seatLayout,
    this.selectedFloor = 1,
    this.selectedSeats = const [],
    this.availablePickupPoints = const [],
    this.selectedPickupPoint,
    this.availableDropoffPoints = const [],
    this.selectedDropoffPoint,
    this.passengerName = '',
    this.passengerPhone = '',
    this.passengerEmail = '',
    this.passengerNote = '',
    this.savePassengerInfo = true,
    this.appliedVoucher,
    this.quote,
    this.requiresAuthoritativeQuote = false,
    this.quoteLoading = false,
    this.quoteError,
    this.requestedPromotionCode = '',
    this.availableVouchers = const [],
    this.selectedPaymentMethod = 'momo',
    this.countdownSeconds = 600,
    this.seatHold,
    this.createdTicket,
    this.createdTickets = const [],
    this.bookingOutcomeUnknown = false,
    this.pendingPaymentAmount,
    this.paymentConfirmed = false,
    this.checkoutBooking,
    this.errorMessage,
    this.pendingBookingId,
    this.pendingPaymentId,
    this.pendingPaymentUrl,
    this.pendingQrCodeUrl,
    this.pendingDeeplink,
  });

  bool get isCheckoutLocked =>
      pendingBookingId != null ||
      bookingOutcomeUnknown ||
      status == BookingFlowStatus.submitting ||
      status == BookingFlowStatus.blockedByBackend ||
      status == BookingFlowStatus.success;

  bool get hasValidSeatPricing =>
      selectedSeats.isNotEmpty &&
      selectedSeats.every((s) => s.price != null && s.price! > 0);

  int? get seatsTotalAmount {
    if (selectedSeats.isEmpty) return 0;
    if (!hasValidSeatPricing) return null;
    return selectedSeats.fold<int>(0, (sum, seat) => sum + seat.price!);
  }

  int? get quotedSubtotal =>
      quote?.originalTotal ??
      (requiresAuthoritativeQuote ? null : seatsTotalAmount);
  int? get quotedServiceFee =>
      quote?.serviceFee ?? (requiresAuthoritativeQuote ? null : 0);
  bool get hasUsableQuote =>
      !requiresAuthoritativeQuote ||
      (quote != null && !quoteLoading && quoteError == null);

  int get discountAmount {
    if (requiresAuthoritativeQuote) return quote?.discountAmount ?? 0;
    if (appliedVoucher == null) return 0;
    final total = seatsTotalAmount;
    if (total == null || total < appliedVoucher!.minOrderAmount) return 0;

    if (appliedVoucher!.discountPercent > 0) {
      final calc = (total * appliedVoucher!.discountPercent / 100).round();
      if (appliedVoucher!.maxDiscount != null &&
          appliedVoucher!.maxDiscount! > 0) {
        return min(calc, appliedVoucher!.maxDiscount!);
      }
      return calc;
    }
    return appliedVoucher!.discountAmount;
  }

  int? get ticketFinalAmount => requiresAuthoritativeQuote
      ? quote?.finalTotal
      : seatsTotalAmount == null
      ? null
      : max(0, seatsTotalAmount! - discountAmount);
  bool get canSubmitDraft =>
      isSeatsValid &&
      isPickupValid &&
      isDropoffValid &&
      isPassengerValid &&
      hasUsableQuote &&
      cargo.isValid;

  int? get finalAmount {
    if (checkoutBooking != null) return checkoutBooking!.totalAmount;
    if (requiresAuthoritativeQuote) return quote?.finalTotal;
    final seatsTotal = seatsTotalAmount;
    if (seatsTotal == null) return null;
    return max(0, seatsTotal - discountAmount);
  }

  bool get isSeatsValid =>
      selectedSeats.isNotEmpty &&
      selectedSeats.length <= maxSeatsPerTrip &&
      hasValidSeatPricing;
  String? get holdToken => seatHold?.holdToken;
  bool get isPickupValid => selectedPickupPoint != null;
  bool get isDropoffValid => selectedDropoffPoint != null;
  bool get isPassengerValid =>
      passengerName.trim().length >= 2 &&
      RegExp(r'^(?:0|\+84)[35789][0-9]{8}$').hasMatch(passengerPhone.trim()) &&
      (passengerEmail.trim().isEmpty ||
          RegExp(
            r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
          ).hasMatch(passengerEmail.trim()));

  bool get canProceed {
    if (rateLimit != null) return false;
    switch (step) {
      case BookingStep.seatSelection:
        return isSeatsValid;
      case BookingStep.pickupPoint:
        return isPickupValid;
      case BookingStep.dropoffPoint:
        return isDropoffValid;
      case BookingStep.passengerInfo:
        return isPassengerValid;
      case BookingStep.tripSummary:
        return hasUsableQuote && cargo.isValid;
      case BookingStep.payment:
        return selectedPaymentMethod.isNotEmpty &&
            hasUsableQuote &&
            cargo.isValid;
    }
  }

  String get countdownFormatted {
    final minutes = (countdownSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (countdownSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  BookingFlowState copyWith({
    BookingRateLimit? rateLimit,
    bool clearRateLimit = false,
    BookingCargoState? cargo,
    BookingFlowStatus? status,
    BookingStep? step,
    TripModel? trip,
    DateTime? date,
    int? targetTicketCount,
    SeatLayoutModel? seatLayout,
    int? selectedFloor,
    List<SeatModel>? selectedSeats,
    List<StopPointModel>? availablePickupPoints,
    StopPointModel? selectedPickupPoint,
    List<StopPointModel>? availableDropoffPoints,
    StopPointModel? selectedDropoffPoint,
    String? passengerName,
    String? passengerPhone,
    String? passengerEmail,
    String? passengerNote,
    bool? savePassengerInfo,
    VoucherModel? appliedVoucher,
    BookingQuoteModel? quote,
    bool clearQuote = false,
    bool? requiresAuthoritativeQuote,
    bool? quoteLoading,
    Object? quoteError = _unchangedError,
    String? requestedPromotionCode,
    bool clearVoucher = false,
    List<VoucherModel>? availableVouchers,
    String? selectedPaymentMethod,
    int? countdownSeconds,
    SeatHoldModel? seatHold,
    bool clearSeatHold = false,
    TicketModel? createdTicket,
    List<TicketModel>? createdTickets,
    bool? bookingOutcomeUnknown,
    int? pendingPaymentAmount,
    bool? paymentConfirmed,
    BookingModel? checkoutBooking,
    Object? errorMessage = _unchangedError,
    int? pendingBookingId,
    int? pendingPaymentId,
    String? pendingPaymentUrl,
    String? pendingQrCodeUrl,
    String? pendingDeeplink,
    bool clearPendingPayment = false,
  }) {
    return BookingFlowState(
      rateLimit: clearRateLimit ? null : rateLimit ?? this.rateLimit,
      cargo: cargo ?? this.cargo,
      status: status ?? this.status,
      step: step ?? this.step,
      trip: trip ?? this.trip,
      date: date ?? this.date,
      targetTicketCount: targetTicketCount ?? this.targetTicketCount,
      seatLayout: seatLayout ?? this.seatLayout,
      selectedFloor: selectedFloor ?? this.selectedFloor,
      selectedSeats: selectedSeats ?? this.selectedSeats,
      availablePickupPoints:
          availablePickupPoints ?? this.availablePickupPoints,
      selectedPickupPoint: selectedPickupPoint ?? this.selectedPickupPoint,
      availableDropoffPoints:
          availableDropoffPoints ?? this.availableDropoffPoints,
      selectedDropoffPoint: selectedDropoffPoint ?? this.selectedDropoffPoint,
      passengerName: passengerName ?? this.passengerName,
      passengerPhone: passengerPhone ?? this.passengerPhone,
      passengerEmail: passengerEmail ?? this.passengerEmail,
      passengerNote: passengerNote ?? this.passengerNote,
      savePassengerInfo: savePassengerInfo ?? this.savePassengerInfo,
      quote: clearQuote ? null : (quote ?? this.quote),
      requiresAuthoritativeQuote:
          requiresAuthoritativeQuote ?? this.requiresAuthoritativeQuote,
      quoteLoading: quoteLoading ?? this.quoteLoading,
      quoteError: identical(quoteError, _unchangedError)
          ? this.quoteError
          : quoteError as String?,
      requestedPromotionCode:
          requestedPromotionCode ?? this.requestedPromotionCode,
      appliedVoucher: clearVoucher
          ? null
          : (appliedVoucher ?? this.appliedVoucher),
      availableVouchers: availableVouchers ?? this.availableVouchers,
      selectedPaymentMethod:
          selectedPaymentMethod ?? this.selectedPaymentMethod,
      countdownSeconds: countdownSeconds ?? this.countdownSeconds,
      seatHold: clearSeatHold ? null : (seatHold ?? this.seatHold),
      createdTicket: createdTicket ?? this.createdTicket,
      createdTickets: createdTickets ?? this.createdTickets,
      bookingOutcomeUnknown:
          bookingOutcomeUnknown ?? this.bookingOutcomeUnknown,
      pendingPaymentAmount: pendingPaymentAmount ?? this.pendingPaymentAmount,
      paymentConfirmed: paymentConfirmed ?? this.paymentConfirmed,
      checkoutBooking: checkoutBooking ?? this.checkoutBooking,
      errorMessage: identical(errorMessage, _unchangedError)
          ? this.errorMessage
          : errorMessage as String?,
      pendingBookingId: clearPendingPayment
          ? null
          : (pendingBookingId ?? this.pendingBookingId),
      pendingPaymentId: clearPendingPayment
          ? null
          : (pendingPaymentId ?? this.pendingPaymentId),
      pendingPaymentUrl: clearPendingPayment
          ? null
          : (pendingPaymentUrl ?? this.pendingPaymentUrl),
      pendingQrCodeUrl: clearPendingPayment
          ? null
          : (pendingQrCodeUrl ?? this.pendingQrCodeUrl),
      pendingDeeplink: clearPendingPayment
          ? null
          : (pendingDeeplink ?? this.pendingDeeplink),
    );
  }

  @override
  List<Object?> get props => [
    rateLimit,
    cargo,
    status,
    step,
    trip,
    date,
    seatLayout,
    selectedFloor,
    selectedSeats,
    selectedPickupPoint,
    selectedDropoffPoint,
    passengerName,
    passengerPhone,
    passengerEmail,
    passengerNote,
    savePassengerInfo,
    appliedVoucher,
    quote,
    requiresAuthoritativeQuote,
    quoteLoading,
    quoteError,
    requestedPromotionCode,
    selectedPaymentMethod,
    countdownSeconds,
    seatHold,
    createdTicket,
    createdTickets,
    bookingOutcomeUnknown,
    pendingPaymentAmount,
    paymentConfirmed,
    checkoutBooking,
    errorMessage,
    pendingBookingId,
    pendingPaymentId,
    pendingPaymentUrl,
    pendingQrCodeUrl,
    pendingDeeplink,
  ];
}
