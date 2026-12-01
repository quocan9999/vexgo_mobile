import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/data/models/ticket_model.dart';

String cancellationReasonText(String? reason) {
  final strings = LocaleController.strings;
  final labels = {
    'ALREADY_CANCELLED': strings.uiThisTicketWasAlreadyCancelled,
    'DEPARTURE_TIME_UNAVAILABLE':
        strings.uiDepartureTimeIsUnavailableSoCancellationEligibilityCannot,
    'ALREADY_DEPARTED':
        strings.uiThisTripHasDepartedOnlineCancellationIsUnavailable,
    'LESS_THAN_2_HOURS_30_MINUTES':
        strings.uiTheOnlineCancellationDeadlineHasPassed,
    'LESS_THAN_4_HOURS': strings.uiTheOnlineCancellationDeadlineHasPassed,
    'LESS_THAN_12_HOURS': strings.uiTheOnlineCancellationDeadlineHasPassed,
    'ACTIVE_SHIPMENT':
        strings.uiThisBookingHasAnActiveAccompanyingShipmentContact,
  };
  final value = reason?.trim() ?? '';
  return labels[value] ??
      (value.isNotEmpty && !RegExp(r'^[A-Z0-9_]+$').hasMatch(value)
          ? value
          : strings.uiThisTicketIsNotEligibleForOnlineCancellation370dc5);
}

bool hasUsableCancellationQuote(TicketModel ticket) {
  final quote = ticket.cancellation;
  if (!ticket.canCancel ||
      quote == null ||
      !quote.cancelFeeRate.isFinite ||
      quote.cancelFeeRate < 0 ||
      quote.cancelFeeRate > 1 ||
      quote.cancelFee < 0 ||
      quote.refundAmount < 0) {
    return false;
  }
  if (!ticket.isPaid && quote.cancelFee == 0 && quote.refundAmount == 0) {
    return true;
  }
  return quote.cancelFee + quote.refundAmount == ticket.finalAmount;
}

bool sameCancellationQuote(TicketModel a, TicketModel b) =>
    a.id == b.id &&
    a.ticketCode == b.ticketCode &&
    a.finalAmount == b.finalAmount &&
    a.passenger.phone == b.passenger.phone &&
    a.cancellation != null &&
    b.cancellation != null &&
    a.cancellation!.eligible == b.cancellation!.eligible &&
    a.cancellation!.cancelFeeRate == b.cancellation!.cancelFeeRate &&
    a.cancellation!.cancelFee == b.cancellation!.cancelFee &&
    a.cancellation!.refundAmount == b.cancellation!.refundAmount;

bool confirmsCancellation(
  Map<String, dynamic> payload,
  TicketModel ticket, {
  List<String>? expectedTicketCodes,
}) {
  final quote = ticket.cancellation;
  if (payload['ticketId']?.toString() != ticket.id ||
      payload['ticketCode'] != ticket.ticketCode ||
      payload['status'] != 'HUY' ||
      quote == null) {
    return false;
  }
  final normalizedExpected = expectedTicketCodes
      ?.map((code) => code.trim())
      .where((code) => code.isNotEmpty)
      .toSet();
  final isBatch = normalizedExpected != null && normalizedExpected.length > 1;
  if (isBatch) {
    final rate = payload['cancelFeeRate'];
    if (rate != null &&
        (rate is! num || !rate.isFinite || rate != quote.cancelFeeRate)) {
      return false;
    }
    for (final key in ['cancelFee', 'refundAmount']) {
      final value = payload[key];
      if (value != null && (value is! num || !value.isFinite || value < 0)) {
        return false;
      }
    }
    final codes = payload['cancelledTicketCodes'];
    if (codes == null) return true;
    if (codes is! List) return false;
    final actual = codes.map((c) => c.toString().trim()).toSet();
    return actual.length == normalizedExpected.length &&
        actual.containsAll(normalizedExpected);
  }
  for (final pair in [
    ('cancelFee', quote.cancelFee),
    ('refundAmount', quote.refundAmount),
    ('cancelFeeRate', quote.cancelFeeRate),
  ]) {
    final value = payload[pair.$1];
    if (value != null &&
        (value is! num || !value.isFinite || value != pair.$2)) {
      return false;
    }
  }
  final codes = payload['cancelledTicketCodes'];
  return codes == null ||
      (codes is List && codes.length == 1 && codes.single == ticket.ticketCode);
}
