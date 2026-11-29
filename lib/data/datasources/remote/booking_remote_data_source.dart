import 'dart:async';
import 'package:vexgo_app/data/models/booking_cargo_model.dart';
import '../../models/booking_model.dart';
import '../../models/booking_quote_model.dart';
import '../../models/promotion_validation_model.dart';
import '../../models/ticket_model.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_config.dart';
import '../../../core/network/token_storage.dart';

abstract class BookingRemoteDataSource {
  Future<BookingQuoteModel> getBookingQuote({
    required int tripId,
    required List<int> seatIds,
    String? promotionCode,
    String? contactPhone,
    int? pickupTripPointId,
    int? dropoffTripPointId,
  });

  Future<PromotionValidationModel> validatePromotion({
    required String code,
    required int tripId,
    required int seatCount,
    required int totalAmount,
  });

  Future<BookingModel> createBooking({
    required int tripId,
    required List<int> seatIds,
    required String pickupPoint,
    required String dropoffPoint,
    int? pickupTripPointId,
    int? dropoffTripPointId,
    required PassengerInfo contact,
    String? promotionCode,
    String? holdToken,
    BookingQuoteModel? expectedPromotionQuote,
    BookingCargoDraft? cargo,
    String? comboCode,
  });

  Future<BookingModel> getBookingById(dynamic bookingId);
  Future<List<BookingModel>> getMyBookings({int page = 1, int pageSize = 10});
}

class BookingRemoteDataSourceImpl implements BookingRemoteDataSource {
  final ApiClient client;
  final Map<String, PassengerInfo> _checkoutContacts = {};
  final Map<String, String> _checkoutCodes = {};
  final Map<String, bool> _guestCheckouts = {};
  int _sessionVersion = TokenStorage.sessionVersion;
  StreamSubscription<void>? _sessionSubscription;

  void _clearCheckoutCache() {
    _checkoutContacts.clear();
    _checkoutCodes.clear();
    _guestCheckouts.clear();
  }

  void _syncSessionCache() {
    final currentVersion = TokenStorage.sessionVersion;
    if (_sessionVersion != currentVersion) {
      _sessionVersion = currentVersion;
      _clearCheckoutCache();
    }
  }

  bool isGuestCheckout(int bookingId) {
    _syncSessionCache();
    return _guestCheckouts[bookingId.toString()] == true;
  }

  BookingRemoteDataSourceImpl({required this.client}) {
    _sessionSubscription = TokenStorage.sessionChanges.listen((_) {
      _sessionVersion = TokenStorage.sessionVersion;
      _clearCheckoutCache();
    });
  }

  void dispose() {
    _sessionSubscription?.cancel();
    _sessionSubscription = null;
  }

  @override
  Future<BookingQuoteModel> getBookingQuote({
    required int tripId,
    required List<int> seatIds,
    String? promotionCode,
    String? contactPhone,
    int? pickupTripPointId,
    int? dropoffTripPointId,
  }) async {
    final body = {
      'tripId': tripId,
      'seatIds': seatIds,
      'diemDonChuyenXeId': ?pickupTripPointId,
      'diemTraChuyenXeId': ?dropoffTripPointId,
      if (contactPhone != null && contactPhone.trim().isNotEmpty)
        'contactPhone': contactPhone.trim(),
      if (promotionCode != null && promotionCode.isNotEmpty)
        'promotionCode': promotionCode,
    };

    final res = await client.post(
      ApiConfig.bookingQuote,
      body: body,
      optionalAuth: true,
    );
    if (res is Map<String, dynamic>) {
      final data = res['data'] ?? res;
      return BookingQuoteModel.fromJson(data as Map<String, dynamic>);
    }
    throw Exception('Invalid booking quote response');
  }

  @override
  Future<PromotionValidationModel> validatePromotion({
    required String code,
    required int tripId,
    required int seatCount,
    required int totalAmount,
  }) async {
    final body = {
      'code': code,
      'tripId': tripId,
      'seatCount': seatCount,
      'totalAmount': totalAmount,
    };

    final res = await client.post(ApiConfig.promotionsValidate, body: body);
    if (res is Map<String, dynamic>) {
      final data = res['data'] ?? res;
      return PromotionValidationModel.fromJson(data as Map<String, dynamic>);
    }
    throw Exception('Invalid promotion validation response');
  }

  @override
  Future<BookingModel> createBooking({
    required int tripId,
    required List<int> seatIds,
    required String pickupPoint,
    required String dropoffPoint,
    int? pickupTripPointId,
    int? dropoffTripPointId,
    required PassengerInfo contact,
    String? promotionCode,
    String? holdToken,
    BookingQuoteModel? expectedPromotionQuote,
    BookingCargoDraft? cargo,
    String? comboCode,
  }) async {
    if (holdToken == null || holdToken.isEmpty) {
      throw ArgumentError('Cần mã giữ ghế còn hiệu lực để tạo đơn.');
    }
    _syncSessionCache();
    final startSessionVersion = TokenStorage.sessionVersion;
    final guest = !await TokenStorage.hasAccessToken();
    final contactPayload = contact.toJson();
    // The API accepts an omitted optional email, but rejects an empty string.
    if (contact.email.trim().isEmpty) contactPayload.remove('email');

    final body = {
      'tripId': tripId,
      'seatIds': seatIds,
      'diemDonChuyenXeId': ?pickupTripPointId,
      'diemTraChuyenXeId': ?dropoffTripPointId,
      'pickupPoint': pickupPoint,
      'dropoffPoint': dropoffPoint,
      'contact': contactPayload,
      if (promotionCode != null && promotionCode.isNotEmpty)
        'promotionCode': promotionCode,
      'holdToken': holdToken,
      'comboCode': ?comboCode,
      if (cargo != null) ...cargo.toJson(),
      if (promotionCode != null &&
          promotionCode.isNotEmpty &&
          expectedPromotionQuote != null)
        'expectedPromotionQuote': {
          'originalTotal': expectedPromotionQuote.originalTotal.toString(),
          'discountAmount': expectedPromotionQuote.discountAmount.toString(),
          'finalTotal': expectedPromotionQuote.finalTotal.toString(),
        },
    };

    final res = await client.post(
      ApiConfig.bookings,
      body: body,
      optionalAuth: true,
    );
    if (res is Map<String, dynamic>) {
      final data = res['data'] ?? res;
      final booking = BookingModel.fromJson(data as Map<String, dynamic>);
      _syncSessionCache();
      if (startSessionVersion == TokenStorage.sessionVersion) {
        _checkoutContacts[booking.bookingId.toString()] = contact;
        _checkoutCodes[booking.bookingId.toString()] = booking.bookingCode;
        _guestCheckouts[booking.bookingId.toString()] = guest;
      }
      return booking;
    }
    throw Exception('Invalid create booking response');
  }

  @override
  Future<BookingModel> getBookingById(dynamic bookingId) async {
    _syncSessionCache();
    final guest =
        _guestCheckouts[bookingId.toString()] ??
        !await TokenStorage.hasAccessToken();
    _syncSessionCache();
    final contact = _checkoutContacts[bookingId.toString()];
    final code = _checkoutCodes[bookingId.toString()];
    if (guest && (contact == null || code == null || code.isEmpty)) {
      throw StateError(
        'Thiếu mã đặt vé và số điện thoại để tra cứu đơn khách.',
      );
    }
    final res = await client.get(
      guest
          ? '${ApiConfig.bookingDetail(bookingId)}/detail'
          : ApiConfig.bookingDetail(bookingId),
      requiresAuth: !guest,
      headers: guest
          ? {'x-booking-code': code!, 'x-booking-phone': contact!.phone}
          : null,
    );
    if (res is Map<String, dynamic>) {
      final data = res['data'] ?? res;
      return BookingModel.fromJson(data as Map<String, dynamic>);
    }
    throw Exception('Invalid booking detail response');
  }

  @override
  Future<List<BookingModel>> getMyBookings({
    int page = 1,
    int pageSize = 10,
  }) async {
    final query = {'page': page, 'pageSize': pageSize};
    final res = await client.get(
      ApiConfig.bookings,
      queryParams: query,
      requiresAuth: true,
    );
    if (res is Map<String, dynamic> && res['data'] is List) {
      final list = res['data'] as List;
      return list
          .map((e) => BookingModel.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    return [];
  }
}
