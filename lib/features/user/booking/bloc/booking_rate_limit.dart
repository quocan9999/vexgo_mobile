import 'package:equatable/equatable.dart';
import '../../../../core/localization/locale_controller.dart';
import '../../../../core/network/api_exceptions.dart';

/// A definite HTTP rejection, not an unknown create outcome. It never schedules
/// an automatic retry or invents a server-provided unlock timestamp.
class BookingRateLimit extends Equatable {
  final bool unpaidBookings;
  final bool existingOrder;
  const BookingRateLimit({
    required this.unpaidBookings,
    required this.existingOrder,
  });
  factory BookingRateLimit.fromError(
    ApiException error, {
    required bool existingOrder,
  }) => BookingRateLimit(
    unpaidBookings:
        error.statusCode == 429 &&
        error.errorCode == 'TOO_MANY_UNPAID_BOOKINGS',
    existingOrder: existingOrder,
  );
  String get title => unpaidBookings
      ? LocaleController.strings.uiCheckExistingBookings
      : LocaleController.strings.uiTooManyRequests;
  String get message => unpaidBookings
      ? LocaleController.strings.uiThisPhoneNumberOrAccountHasMultipleUnpaid
      : LocaleController.strings.uiRequestsAreTemporarilyLimitedWaitAWhileAnd;
  @override
  List<Object?> get props => [unpaidBookings, existingOrder];
}
