import 'dart:math';

import '../adapters/city_search_adapter.dart';

// Contract: Backend origin/develop. Session tokens & recovery keys must never be logged or shared.
Map<String, dynamic> aiMap(Object? value) {
  if (value is! Map) throw const FormatException('Invalid AI response');
  return Map<String, dynamic>.from(value);
}

String aiText(Object? value) {
  if (value is! String || value.trim().isEmpty) {
    throw const FormatException('Missing AI text');
  }
  return value;
}

int aiInteger(Object? value, {int minimum = 0}) {
  if (value is! num ||
      !value.isFinite ||
      value != value.roundToDouble() ||
      value < minimum) {
    throw const FormatException('Invalid AI integer');
  }
  return value.toInt();
}

bool aiBoolean(Object? value) {
  if (value is! bool) throw const FormatException('Invalid AI flag');
  return value;
}

List<T> aiList<T>(
  Object? value,
  T Function(Object?) parse, {
  bool optional = false,
}) {
  if (value == null && optional) return List<T>.unmodifiable([]);
  if (value is! List) throw const FormatException('Invalid AI list');
  return List<T>.unmodifiable(value.map(parse));
}

String aiSessionToken(Object? value) {
  final token = aiText(value);
  if (!RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  ).hasMatch(token)) {
    throw const FormatException('Invalid AI session');
  }
  return token;
}

String aiRequestId(Object? value) {
  final id = aiText(value);
  if (!RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  ).hasMatch(id)) {
    throw const FormatException('Invalid AI request id');
  }
  return id;
}

String generateAiUuidV4([Random? random]) {
  final r = random ?? Random.secure();
  final bytes = List<int>.generate(16, (_) => r.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int b) => b.toRadixString(16).padLeft(2, '0');
  final s = bytes.map(hex).join();
  return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20, 32)}';
}

String generateAiRecoveryKey([Random? random]) {
  final r = random ?? Random.secure();
  final bytes = List<int>.generate(16, (_) => r.nextInt(256));
  return 'rcv_${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
}

class AiCitation {
  final String documentCode, title, hierarchyPath;
  final double relevanceScore;
  const AiCitation(
    this.documentCode,
    this.title,
    this.hierarchyPath,
    this.relevanceScore,
  );
  factory AiCitation.fromJson(Object? value) {
    final m = aiMap(value);
    final score = m['relevanceScore'];
    if (score is! num || !score.isFinite) {
      throw const FormatException('Invalid AI score');
    }
    return AiCitation(
      aiText(m['documentCode']),
      aiText(m['title']),
      aiText(m['hierarchyPath']),
      score.toDouble(),
    );
  }
}

class AiSuggestedTrip {
  final int tripId, availableSeats;
  final String code,
      operator,
      origin,
      destination,
      departureDate,
      departureTime,
      vehicleType;
  final String? arrivalTime;
  final int? price;
  const AiSuggestedTrip({
    required this.tripId,
    required this.availableSeats,
    required this.code,
    required this.operator,
    required this.origin,
    required this.destination,
    required this.departureDate,
    required this.departureTime,
    required this.vehicleType,
    this.arrivalTime,
    this.price,
  });
  factory AiSuggestedTrip.fromJson(Object? value) {
    final m = aiMap(value);
    final date = aiText(m['departureDate']);
    final parsed = DateTime.tryParse(date);
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
        parsed == null ||
        parsed.toIso8601String().substring(0, 10) != date) {
      throw const FormatException('Invalid AI trip date');
    }
    String clock(Object? v) {
      final s = aiText(v);
      if (!RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(s)) {
        throw const FormatException('Invalid AI clock');
      }
      return s;
    }

    // Deliberately ignore bookingUrl: only an API-verified tripId can navigate.
    return AiSuggestedTrip(
      tripId: aiInteger(m['tripId'], minimum: 1),
      availableSeats: aiInteger(m['availableSeats']),
      code: aiText(m['code']),
      operator: aiText(m['operator']),
      origin: aiText(m['origin']),
      destination: aiText(m['destination']),
      departureDate: date,
      departureTime: clock(m['departureTime']),
      vehicleType: aiText(m['vehicleType']),
      arrivalTime: m['arrivalTime'] == null ? null : clock(m['arrivalTime']),
      price: m['price'] == null ? null : aiInteger(m['price']),
    );
  }
}

class AiSuggestion {
  final String id, category, question, description;
  const AiSuggestion(this.id, this.category, this.question, this.description);
  factory AiSuggestion.fromJson(Object? value) {
    final m = aiMap(value);
    return AiSuggestion(
      aiText(m['id']),
      aiText(m['category']),
      aiText(m['question']),
      aiText(m['description']),
    );
  }
}

class AiRoundTripSearchTarget {
  final String origin;
  final String destination;
  final String originQueryValue;
  final String destinationQueryValue;
  final String departureDate;
  final String returnDate;

  const AiRoundTripSearchTarget({
    required this.origin,
    required this.destination,
    required this.originQueryValue,
    required this.destinationQueryValue,
    required this.departureDate,
    required this.returnDate,
  });

  Uri toRouteUri(String routePath) => Uri(
    path: routePath,
    queryParameters: {
      'fromCityId': originQueryValue,
      'fromCityName': origin,
      'toCityId': destinationQueryValue,
      'toCityName': destination,
      'date': departureDate,
      'returnDate': returnDate,
      'ticketCount': '1',
    },
  );
}

class AiChatReply {
  final String sessionToken, reply, intent;
  final List<AiCitation> citations;
  final List<AiSuggestedTrip> suggestedTrips;
  final List<AiSuggestedTrip> suggestedReturnTrips;
  final bool isRoundTrip;
  final String? roundTripBookingUrl;
  final List<String> suggestedQuestions;
  final bool requiresHumanHandoff;
  final String? handoffReason;
  final int latencyMs;
  final String? requestId;
  const AiChatReply({
    required this.sessionToken,
    required this.reply,
    required this.intent,
    required this.citations,
    required this.suggestedTrips,
    this.suggestedReturnTrips = const [],
    this.isRoundTrip = false,
    this.roundTripBookingUrl,
    required this.suggestedQuestions,
    required this.requiresHumanHandoff,
    required this.latencyMs,
    this.handoffReason,
    this.requestId,
  });

  bool get hasRoundTripSection =>
      isRoundTrip ||
      suggestedReturnTrips.isNotEmpty ||
      roundTripBookingUrl != null;

  AiRoundTripSearchTarget? get roundTripSearchTarget {
    if (!hasRoundTripSection) return null;

    String? urlOrigin;
    String? urlDest;
    String? urlDate;
    String? urlReturnDate;

    final rawUrl = roundTripBookingUrl?.trim();
    if (rawUrl != null && rawUrl.isNotEmpty) {
      final uri = Uri.tryParse(rawUrl);
      if (uri != null &&
          !uri.hasScheme &&
          !uri.hasAuthority &&
          uri.path.startsWith('/trips')) {
        urlOrigin =
            uri.queryParameters['origin'] ?? uri.queryParameters['from'];
        urlDest =
            uri.queryParameters['destination'] ?? uri.queryParameters['to'];
        urlDate = uri.queryParameters['date'];
        urlReturnDate = uri.queryParameters['returnDate'];
      }
    }

    final origin = (urlOrigin ?? '').trim().isNotEmpty
        ? urlOrigin!.trim()
        : (suggestedTrips.isNotEmpty
              ? suggestedTrips.first.origin
              : (suggestedReturnTrips.isNotEmpty
                    ? suggestedReturnTrips.first.destination
                    : ''));
    final destination = (urlDest ?? '').trim().isNotEmpty
        ? urlDest!.trim()
        : (suggestedTrips.isNotEmpty
              ? suggestedTrips.first.destination
              : (suggestedReturnTrips.isNotEmpty
                    ? suggestedReturnTrips.first.origin
                    : ''));
    final depStr = (urlDate ?? '').trim().isNotEmpty
        ? urlDate!.trim()
        : (suggestedTrips.isNotEmpty ? suggestedTrips.first.departureDate : '');
    final retStr = (urlReturnDate ?? '').trim().isNotEmpty
        ? urlReturnDate!.trim()
        : (suggestedReturnTrips.isNotEmpty
              ? suggestedReturnTrips.first.departureDate
              : '');

    if (origin.isEmpty || destination.isEmpty) return null;
    final originQuery = CitySearchAdapter.resolveBackendSearchCity(origin);
    final destQuery = CitySearchAdapter.resolveBackendSearchCity(destination);
    if (originQuery.isEmpty ||
        destQuery.isEmpty ||
        originQuery.toLowerCase() == destQuery.toLowerCase()) {
      return null;
    }

    DateTime? parseIsoDate(String raw) {
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw)) return null;
      final parsed = DateTime.tryParse(raw);
      if (parsed == null || parsed.toIso8601String().substring(0, 10) != raw) {
        return null;
      }
      return DateTime(parsed.year, parsed.month, parsed.day);
    }

    final depDate = parseIsoDate(depStr);
    final retDate = parseIsoDate(retStr);
    if (depDate == null || retDate == null || retDate.isBefore(depDate)) {
      return null;
    }

    return AiRoundTripSearchTarget(
      origin: origin,
      destination: destination,
      originQueryValue: originQuery,
      destinationQueryValue: destQuery,
      departureDate: depStr,
      returnDate: retStr,
    );
  }

  factory AiChatReply.fromJson(Object? value) {
    final m = aiMap(value);
    final rawRoundTripUrl = m['roundTripBookingUrl'];
    if (rawRoundTripUrl != null && rawRoundTripUrl is! String) {
      throw const FormatException('Invalid AI round-trip URL');
    }
    final roundTripBookingUrl =
        rawRoundTripUrl is String && rawRoundTripUrl.trim().isNotEmpty
        ? rawRoundTripUrl.trim()
        : null;
    return AiChatReply(
      sessionToken: aiSessionToken(m['sessionToken']),
      reply: aiText(m['reply']),
      intent: aiText(m['intent']),
      citations: aiList(m['citations'], AiCitation.fromJson),
      suggestedTrips: aiList(
        m['suggestedTrips'],
        AiSuggestedTrip.fromJson,
        optional: true,
      ),
      suggestedReturnTrips: aiList(
        m['suggestedReturnTrips'],
        AiSuggestedTrip.fromJson,
        optional: true,
      ),
      isRoundTrip: m['isRoundTrip'] == null
          ? false
          : aiBoolean(m['isRoundTrip']),
      roundTripBookingUrl: roundTripBookingUrl,
      suggestedQuestions: aiList(
        m['suggestedQuestions'],
        aiText,
        optional: true,
      ),
      requiresHumanHandoff: aiBoolean(m['requiresHumanHandoff']),
      latencyMs: aiInteger(m['latencyMs']),
      handoffReason: m['handoffReason'] == null
          ? null
          : aiText(m['handoffReason']),
      requestId: m['requestId'] == null
          ? null
          : aiSessionToken(m['requestId']),
    );
  }
}

class AiHandoffResult {
  final int conversationId;
  final String status;
  final bool created;

  const AiHandoffResult({
    required this.conversationId,
    required this.status,
    required this.created,
  });

  factory AiHandoffResult.fromJson(Object? value) {
    final m = aiMap(value);
    return AiHandoffResult(
      conversationId: aiInteger(m['conversationId'], minimum: 1),
      status: aiText(m['status']),
      created: aiBoolean(m['created']),
    );
  }
}

enum AiRequestRecoveryStatus { processing, completed, failed }

class AiRequestStatusResult {
  final String requestId;
  final AiRequestRecoveryStatus status;
  final String? sessionToken;
  final AiChatReply? result;
  final String? errorCode;
  final String? errorMessage;

  const AiRequestStatusResult({
    required this.requestId,
    required this.status,
    this.sessionToken,
    this.result,
    this.errorCode,
    this.errorMessage,
  });

  factory AiRequestStatusResult.fromJson(Object? value) {
    final m = aiMap(value);
    final requestId = aiSessionToken(m['requestId']);
    final rawStatus = aiText(m['status']);
    final status = switch (rawStatus) {
      'PROCESSING' => AiRequestRecoveryStatus.processing,
      'COMPLETED' => AiRequestRecoveryStatus.completed,
      'FAILED' => AiRequestRecoveryStatus.failed,
      _ => throw const FormatException('Invalid AI request status'),
    };
    final sessionToken = m['sessionToken'] == null
        ? null
        : aiSessionToken(m['sessionToken']);
    final result = status == AiRequestRecoveryStatus.completed
        ? AiChatReply.fromJson(m['result'])
        : null;
    final rawMessage = m['message'];
    return AiRequestStatusResult(
      requestId: requestId,
      status: status,
      sessionToken: sessionToken,
      result: result,
      errorCode: m['error'] == null ? null : aiText(m['error']),
      errorMessage: rawMessage is String && rawMessage.trim().isNotEmpty
          ? rawMessage.trim()
          : null,
    );
  }
}

class AiHistoryMessage {
  final int id;
  final String role, content;
  final DateTime createdAt;
  final bool requiresHumanHandoff;
  final List<AiCitation> citations;
  final List<AiSuggestedTrip> suggestedTrips;
  const AiHistoryMessage(
    this.id,
    this.role,
    this.content,
    this.createdAt,
    this.requiresHumanHandoff,
    this.citations,
    this.suggestedTrips,
  );
  factory AiHistoryMessage.fromJson(Object? value) {
    final m = aiMap(value);
    final role = aiText(m['role']);
    final time = DateTime.tryParse(aiText(m['createdAt']));
    if (!{'USER', 'ASSISTANT', 'SYSTEM'}.contains(role) || time == null) {
      throw const FormatException('Invalid AI history');
    }
    return AiHistoryMessage(
      aiInteger(m['id'], minimum: 1),
      role,
      aiText(m['content']),
      time,
      aiBoolean(m['requiresHumanHandoff']),
      aiList(m['citations'], AiCitation.fromJson, optional: true),
      aiList(m['toolCalls'], AiSuggestedTrip.fromJson, optional: true),
    );
  }
}

class AiChatHistory {
  final String sessionToken, status;
  final List<AiHistoryMessage> messages;
  const AiChatHistory(this.sessionToken, this.status, this.messages);
  factory AiChatHistory.fromJson(Object? value) {
    final m = aiMap(value);
    return AiChatHistory(
      aiSessionToken(m['sessionToken']),
      aiText(m['status']),
      aiList(m['messages'], AiHistoryMessage.fromJson),
    );
  }
}
