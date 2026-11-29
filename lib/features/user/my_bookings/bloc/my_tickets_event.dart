import 'package:equatable/equatable.dart';
import 'package:vexgo_app/data/models/review_model.dart';
import 'package:vexgo_app/data/models/ticket_model.dart';

abstract class MyTicketsEvent extends Equatable {
  const MyTicketsEvent();

  @override
  List<Object?> get props => [];
}

class LoadMyTicketsEvent extends MyTicketsEvent {
  const LoadMyTicketsEvent();
}

class AddNewTicketEvent extends MyTicketsEvent {
  final TicketModel ticket;
  final int? sessionGeneration;
  final int? tokenSessionVersion;

  const AddNewTicketEvent(
    this.ticket, {
    this.sessionGeneration,
    this.tokenSessionVersion,
  });

  @override
  List<Object?> get props => [ticket, sessionGeneration, tokenSessionVersion];
}

class ChangeTabEvent extends MyTicketsEvent {
  final TicketStatus status;

  const ChangeTabEvent(this.status);

  @override
  List<Object?> get props => [status];
}

class SearchTicketsEvent extends MyTicketsEvent {
  final String query;

  const SearchTicketsEvent(this.query);

  @override
  List<Object?> get props => [query];
}

class CancelTicketEvent extends MyTicketsEvent {
  final String ticketId;
  final String reason;
  final int refundAmount;
  final TicketModel? quotedTicket;
  final List<String>? ticketCodes;
  final List<int>? cargoItemIds;
  final int? sessionGeneration;
  final int? tokenSessionVersion;

  const CancelTicketEvent({
    required this.ticketId,
    required this.reason,
    required this.refundAmount,
    this.quotedTicket,
    this.ticketCodes,
    this.cargoItemIds,
    this.sessionGeneration,
    this.tokenSessionVersion,
  });

  @override
  List<Object?> get props => [
    ticketId,
    reason,
    refundAmount,
    quotedTicket,
    ticketCodes,
    cargoItemIds,
    sessionGeneration,
    tokenSessionVersion,
  ];
}

class CheckCancellationEvent extends MyTicketsEvent {
  final String ticketId;
  const CheckCancellationEvent(this.ticketId);
  @override
  List<Object?> get props => [ticketId];
}

class SubmitTicketReviewEvent extends MyTicketsEvent {
  final String ticketId;
  final ReviewModel review;

  const SubmitTicketReviewEvent({required this.ticketId, required this.review});

  @override
  List<Object?> get props => [ticketId, review];
}

class SyncTicketDetailsEvent extends MyTicketsEvent {
  final TicketModel ticket;
  final int sessionGeneration;
  const SyncTicketDetailsEvent(this.ticket, this.sessionGeneration);
  @override
  List<Object?> get props => [ticket, sessionGeneration];
}

class RefreshTicketReviewEvent extends MyTicketsEvent {
  final String ticketId;
  const RefreshTicketReviewEvent(this.ticketId);
  @override
  List<Object?> get props => [ticketId];
}

class UpdateTicketReviewEvent extends MyTicketsEvent {
  final String ticketId;
  final ReviewModel review;
  const UpdateTicketReviewEvent({required this.ticketId, required this.review});
  @override
  List<Object?> get props => [ticketId, review];
}

class DeleteTicketReviewEvent extends MyTicketsEvent {
  final String ticketId;
  const DeleteTicketReviewEvent(this.ticketId);
  @override
  List<Object?> get props => [ticketId];
}
