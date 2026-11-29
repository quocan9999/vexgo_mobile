import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:vexgo_app/core/design/discovery_theme.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/core/network/token_storage.dart';
import 'package:vexgo_app/data/models/ticket_model.dart';
import 'package:vexgo_app/features/user/booking/bloc/booking_flow_state.dart';
import 'package:vexgo_app/features/user/booking/presentation/widgets/booking_cargo_section_card.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/my_tickets_bloc.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/my_tickets_event.dart';
import 'package:vexgo_app/features/user/receipts/presentation/receipt_entry_button.dart';
import 'package:vexgo_app/features/user/round_trip/round_trip_request.dart';

/// Success screen displayed only when both legs are completely confirmed and tickets hydrated.
class RoundTripSuccessView extends StatefulWidget {
  final RoundTripRequest request;
  final BookingFlowState outbound;
  final BookingFlowState inbound;
  final VoidCallback onOpenMyTickets;
  final VoidCallback onOpenHome;

  const RoundTripSuccessView({
    super.key,
    required this.request,
    required this.outbound,
    required this.inbound,
    required this.onOpenMyTickets,
    required this.onOpenHome,
  });

  @override
  State<RoundTripSuccessView> createState() => _RoundTripSuccessViewState();
}

class _RoundTripSuccessViewState extends State<RoundTripSuccessView> {
  late final int _tokenSessionVersion;
  StreamSubscription<void>? _sessionSubscription;
  StreamSubscription<dynamic>? _ticketsSubscription;
  MyTicketsBloc? _owner;
  int? _ownerGeneration;
  final Set<String> _registeredTicketIds = {};

  bool get _sessionCurrent =>
      TokenStorage.sessionVersion == _tokenSessionVersion &&
      (_owner == null || _owner!.sessionGeneration == _ownerGeneration);

  List<TicketModel> _ticketsFor(BookingFlowState legState) =>
      legState.createdTickets.isNotEmpty
      ? legState.createdTickets
      : (legState.createdTicket != null
            ? [legState.createdTicket!]
            : <TicketModel>[]);

  void _onSessionChange() {
    if (mounted && !_sessionCurrent) {
      ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
      setState(() {});
    }
  }

  void _registerTickets() {
    if (!mounted || !_sessionCurrent) return;
    final owner = _owner;
    if (owner == null) return;
    final ticketsToRegister = [
      ..._ticketsFor(widget.outbound),
      ..._ticketsFor(widget.inbound),
    ];
    for (final ticket in ticketsToRegister) {
      if (_registeredTicketIds.add(ticket.id)) {
        owner.add(
          AddNewTicketEvent(
            ticket,
            sessionGeneration: _ownerGeneration,
            tokenSessionVersion: _tokenSessionVersion,
          ),
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _tokenSessionVersion = TokenStorage.sessionVersion;
    _sessionSubscription = TokenStorage.sessionChanges.listen(
      (_) => _onSessionChange(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _registerTickets());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_owner != null) return;
    try {
      _owner = context.read<MyTicketsBloc>();
      _ownerGeneration = _owner!.sessionGeneration;
      _ticketsSubscription = _owner!.stream.listen((_) => _onSessionChange());
    } on ProviderNotFoundException {
      // Guest or isolated routes can render without a tickets cache provider.
    }
  }

  @override
  void didUpdateWidget(covariant RoundTripSuccessView oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _registerTickets());
  }

  @override
  void dispose() {
    _sessionSubscription?.cancel();
    _ticketsSubscription?.cancel();
    super.dispose();
  }

  Future<void> _copyTicketCode(String code) async {
    if (!_sessionCurrent) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted || !_sessionCurrent) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.l10n.uiTicketCodeCopied),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_sessionCurrent) {
      return Scaffold(
        backgroundColor: DiscoveryColors.background,
        appBar: AppBar(title: Text(context.l10n.uiTicketInformation)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.l10n.uiYourSessionHasChangedOpenYourTicketAgain,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: widget.onOpenHome,
                  child: Text(context.l10n.uiGoToHome),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final outTickets = _ticketsFor(widget.outbound);
    final inTickets = _ticketsFor(widget.inbound);

    return Scaffold(
      backgroundColor: DiscoveryColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Success Icon & Title
              Center(
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: const BoxDecoration(
                    color: DiscoveryColors.successLight,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_circle_rounded,
                    color: DiscoveryColors.success,
                    size: 48,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                context.l10n.uiRoundTripBookingSuccessful,
                style: DiscoveryTextStyles.h1,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                context.l10n.uiPaymentIsConfirmedAndETicketsAreIssued,
                style: DiscoveryTextStyles.bodyMedium.copyWith(
                  color: DiscoveryColors.neutral600,
                ),
                textAlign: TextAlign.center,
              ),

              const SizedBox(height: 24),

              // Outbound tickets
              _buildLegTicketsCard(
                context: context,
                title: context.l10n.uiOutbound39fb6f(
                  widget.request.origin.name,
                  widget.request.destination.name,
                ),
                tickets: outTickets,
                operatorName:
                    widget.outbound.trip?.operatorName ??
                    context.l10n.uiBusOperator,
                state: widget.outbound,
                scopeKey: 'outbound-success',
              ),

              const SizedBox(height: 16),

              // Inbound tickets
              _buildLegTicketsCard(
                context: context,
                title: context.l10n.uiReturn0b24ba(
                  widget.request.destination.name,
                  widget.request.origin.name,
                ),
                tickets: inTickets,
                operatorName:
                    widget.inbound.trip?.operatorName ??
                    context.l10n.uiBusOperator,
                state: widget.inbound,
                scopeKey: 'inbound-success',
              ),

              const SizedBox(height: 28),

              // Action buttons
              ElevatedButton.icon(
                key: const ValueKey('view-my-tickets-btn'),
                onPressed: widget.onOpenMyTickets,
                style: ElevatedButton.styleFrom(
                  backgroundColor: DiscoveryColors.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  elevation: 0,
                ),
                icon: const Icon(Icons.confirmation_number_outlined),
                label: Text(
                  context.l10n.uiViewMyTickets,
                  style: DiscoveryTextStyles.bodyMedium.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('back-to-home-btn'),
                onPressed: widget.onOpenHome,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                  side: const BorderSide(color: DiscoveryColors.neutral300),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.home_outlined),
                label: Text(
                  context.l10n.uiGoToHome8a211a,
                  style: DiscoveryTextStyles.bodyMedium.copyWith(
                    color: DiscoveryColors.neutral700,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLegTicketsCard({
    required BuildContext context,
    required String title,
    required List<TicketModel> tickets,
    required String operatorName,
    required BookingFlowState state,
    required String scopeKey,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DiscoveryColors.neutral200),
        boxShadow: const [
          BoxShadow(
            color: Color(0x06000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.directions_bus_rounded,
                color: DiscoveryColors.primary,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: DiscoveryTextStyles.titleSmall.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            operatorName,
            style: DiscoveryTextStyles.bodyMedium.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          for (final t in tickets) _buildTicketPassCard(context, t),
          if (BookingCargoSummaryBox.hasCargo(
            state: state,
            booking: state.checkoutBooking,
          )) ...[
            const SizedBox(height: 10),
            BookingCargoSummaryBox(
              state: state,
              booking: state.checkoutBooking,
              scopeKey: scopeKey,
            ),
          ],
          if (tickets.isNotEmpty) ...[
            const SizedBox(height: 12),
            ReceiptEntryButton(
              key: ValueKey('receipt-entry-$scopeKey'),
              ticket: tickets.first,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTicketPassCard(BuildContext context, TicketModel ticket) {
    final seatLabel = ticket.seatNumber?.trim().isNotEmpty == true
        ? ticket.seatNumber!
        : (ticket.seats.isNotEmpty ? ticket.seats.join(', ') : '—');

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DiscoveryColors.neutral50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: DiscoveryColors.neutral200),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  context.l10n.uiTicketCode628257(ticket.ticketCode),
                  style: DiscoveryTextStyles.bodySmall.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  softWrap: true,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: DiscoveryColors.primaryLight,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    context.l10n.uiSeat25a5f5(seatLabel),
                    style: DiscoveryTextStyles.bodySmall.copyWith(
                      color: DiscoveryColors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.end,
                    softWrap: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (ticket.canShowQr) ...[
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: DiscoveryColors.neutral200),
              ),
              child: QrImageView(
                key: ValueKey('ticket-qr-${ticket.id}'),
                data: 'VEXGO:${ticket.ticketCode}:${ticket.id}',
                version: QrVersions.auto,
                size: 160,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              context.l10n.uiShowThisCodeToTheAttendantWhenBoarding,
              style: DiscoveryTextStyles.caption.copyWith(
                color: DiscoveryColors.neutral500,
                fontStyle: FontStyle.italic,
              ),
              textAlign: TextAlign.center,
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: DiscoveryColors.neutral200),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 18,
                    color: DiscoveryColors.warningDark,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      context.l10n.uiPaymentMustBeConfirmedBeforeABoardingCode,
                      style: DiscoveryTextStyles.caption.copyWith(
                        color: DiscoveryColors.neutral700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 6),
          TextButton.icon(
            key: ValueKey('copy-ticket-${ticket.id}'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => _copyTicketCode(ticket.ticketCode),
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: Text(context.l10n.uiCopyTicketCode),
          ),
        ],
      ),
    );
  }
}
