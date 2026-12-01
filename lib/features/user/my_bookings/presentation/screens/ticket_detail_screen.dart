import 'dart:async';
import 'package:vexgo_app/core/localization/client_labels.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:flutter/material.dart';
import 'package:vexgo_app/app/routes.dart';
import 'package:vexgo_app/features/user/receipts/presentation/receipt_entry_button.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:vexgo_app/core/constants/app_dimensions.dart';
import 'package:vexgo_app/core/design/discovery_theme.dart' hide ButtonType;
import 'package:vexgo_app/core/network/token_storage.dart';
import 'package:vexgo_app/core/widgets/tab_page_header.dart';
import 'package:vexgo_app/core/widgets/custom_button.dart';
import 'package:vexgo_app/data/models/ticket_model.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/my_tickets_bloc.dart';
import 'package:vexgo_app/features/user/my_bookings/bloc/my_tickets_state.dart';
import 'package:vexgo_app/features/user/my_bookings/presentation/widgets/boarding_pass_card.dart';
import 'package:vexgo_app/features/user/my_bookings/presentation/widgets/cancel_ticket_sheet.dart';
import 'package:vexgo_app/features/user/my_bookings/presentation/widgets/review_bottom_sheet.dart';
import 'package:vexgo_app/features/user/my_bookings/presentation/widgets/ticket_cargo_section.dart';
import 'package:vexgo_app/features/user/my_bookings/presentation/widgets/unpaid_ticket_payment_sheet.dart';
import '../../bloc/ticket_read_cubit.dart';

class TicketDetailScreen extends StatefulWidget {
  final TicketModel initialTicket;
  const TicketDetailScreen({super.key, required this.initialTicket});
  @override
  State<TicketDetailScreen> createState() => _TicketDetailScreenState();
}

class _TicketDetailScreenState extends State<TicketDetailScreen> {
  late final TicketReadCubit _reader;

  @override
  void initState() {
    super.initState();
    _reader = TicketReadCubit(owner: context.read<MyTicketsBloc>())
      ..loadTicket(widget.initialTicket);
  }

  @override
  void didUpdateWidget(TicketDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTicket.id != widget.initialTicket.id ||
        oldWidget.initialTicket.ticketCode != widget.initialTicket.ticketCode) {
      _reader.loadTicket(widget.initialTicket);
    }
  }

  @override
  void dispose() {
    _reader.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocProvider.value(
    value: _reader,
    child: BlocListener<MyTicketsBloc, MyTicketsState>(
      listenWhen: (previous, current) =>
          previous.successMessage != current.successMessage &&
          current.successMessage != null,
      listener: (_, state) => _reader.refresh(),
      child: BlocBuilder<TicketReadCubit, TicketReadState>(
        builder: (context, state) {
          if (state.status == TicketReadStatus.loaded) {
            return _TicketDetailContent(ticket: state.ticket!);
          }
          return Scaffold(
            backgroundColor: DiscoveryColors.background,
            appBar: TabPageHeader(
              title: context.l10n.uiTicketDetails,
              showBackButton: true,
            ),
            body: Center(
              child: state.status == TicketReadStatus.loading
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(
                          color: DiscoveryColors.primary,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          context.l10n.uiLoadingTicketDetails,
                          style: DiscoveryTextStyles.bodyMedium.copyWith(
                            color: DiscoveryColors.neutral500,
                          ),
                        ),
                      ],
                    )
                  : Padding(
                      padding: const EdgeInsets.all(AppDimensions.lg),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: DiscoveryColors.errorLight,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.error_outline_rounded,
                              color: DiscoveryColors.error,
                              size: 32,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            localizedClientLabel(
                              context,
                              state.error ??
                                  context.l10n.uiUnableToLoadTicketDetails,
                            ),
                            style: DiscoveryTextStyles.bodyMedium.copyWith(
                              color: DiscoveryColors.neutral700,
                              fontWeight: FontWeight.w600,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          if (state.status != TicketReadStatus.invalidated) ...[
                            const SizedBox(height: 16),
                            CustomButton(
                              text: context.l10n.uiTryAgain,
                              width: 140,
                              onPressed: _reader.refresh,
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
          );
        },
      ),
    ),
  );
}

class _TicketDetailContent extends StatelessWidget {
  final TicketModel ticket;
  const _TicketDetailContent({required this.ticket});

  Future<void> Function() _contactCopyAction(
    BuildContext context,
    String phone,
  ) {
    final reader = context.read<TicketReadCubit>();
    final owner = reader.owner;
    final generation = owner.sessionGeneration;
    final tokenVersion = TokenStorage.sessionVersion;
    final readState = reader.state;

    bool current() =>
        context.mounted &&
        !owner.isClosed &&
        !reader.isClosed &&
        owner.sessionGeneration == generation &&
        TokenStorage.sessionVersion == tokenVersion &&
        identical(reader.state, readState) &&
        readState.status == TicketReadStatus.loaded &&
        identical(readState.ticket, ticket);

    return () async {
      if (!current()) return;
      await Clipboard.setData(ClipboardData(text: phone));
      if (!context.mounted || !current()) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.uiContactNumberCopied),
          duration: Duration(seconds: 2),
        ),
      );
    };
  }

  @override
  Widget build(BuildContext context) {
    final contactPhone = ticket.driverPhone?.trim();
    final copyContact = contactPhone == null || contactPhone.isEmpty
        ? null
        : _contactCopyAction(context, contactPhone);
    final canManage = !context.read<MyTicketsBloc>().state.requiresLogin;

    return Scaffold(
      backgroundColor: DiscoveryColors.background,
      appBar: TabPageHeader(
        title: context.l10n.uiTicketDetails,
        showBackButton: true,
        actions: [
          IconButton(
            tooltip: context.l10n.uiRefreshTicketStatus,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: context.read<TicketReadCubit>().refresh,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppDimensions.base),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Boarding Pass Card
            BoardingPassCard(
              ticket: ticket,
              ticketReader: context.read<TicketReadCubit>(),
            ),

            const SizedBox(height: AppDimensions.sm),
            ReceiptEntryButton(ticket: ticket),
            if (ticket.hasAttachedCargo) ...[
              const SizedBox(height: AppDimensions.base),
              TicketCargoSection(
                ticket: ticket,
                interactive: false,
                onOpenShipmentLookup: () async {
                  final router = GoRouter.maybeOf(context);
                  final messenger = ScaffoldMessenger.maybeOf(context);
                  final copiedText = context.l10n.uiShipmentCodeCopied;
                  final waybill = ticket.cargoWaybillCode?.trim();
                  if (waybill != null && waybill.isNotEmpty) {
                    await Clipboard.setData(ClipboardData(text: waybill));
                    messenger?.showSnackBar(
                      SnackBar(
                        content: Text(copiedText),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  }
                  router?.go(AppRoutes.shipments);
                },
                onOpenSupport: ticket.isBlockedByActiveShipment
                    ? () => GoRouter.maybeOf(context)?.push(
                        AppRoutes.supportChat,
                      )
                    : null,
              ),
            ],
            const SizedBox(height: AppDimensions.base),

            // Driver & Hotline Card
            Container(
              padding: const EdgeInsets.all(AppDimensions.base),
              decoration: BoxDecoration(
                color: DiscoveryColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: DiscoveryColors.divider, width: 1),
                boxShadow: [
                  BoxShadow(
                    color: DiscoveryColors.neutral900.withValues(alpha: 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.uiTripContactDetails,
                    style: DiscoveryTextStyles.titleSmall.copyWith(
                      fontWeight: FontWeight.w700,
                      color: DiscoveryColors.neutral900,
                    ),
                  ),
                  const SizedBox(height: AppDimensions.md),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isNarrow = constraints.maxWidth < 320;
                      if (isNarrow) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: DiscoveryColors.primaryLight,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(
                                    Icons.phone_rounded,
                                    color: DiscoveryColors.primary,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: AppDimensions.sm),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        context.l10n.uiContactForTrip(
                                          ticket.trip.operatorName,
                                        ),
                                        style: DiscoveryTextStyles.caption
                                            .copyWith(
                                              color: DiscoveryColors.neutral500,
                                            ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        contactPhone == null ||
                                                contactPhone.isEmpty
                                            ? context
                                                  .l10n
                                                  .uiTheOperatorHasNotProvidedAContactNumber
                                            : contactPhone,
                                        style: DiscoveryTextStyles.bodyMedium
                                            .copyWith(
                                              fontWeight: FontWeight.w700,
                                              color:
                                                  contactPhone == null ||
                                                      contactPhone.isEmpty
                                                  ? DiscoveryColors.neutral500
                                                  : DiscoveryColors.primary,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (contactPhone != null &&
                                contactPhone.isNotEmpty) ...[
                              const SizedBox(height: AppDimensions.sm),
                              OutlinedButton(
                                onPressed: copyContact,
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(
                                    color: DiscoveryColors.primary,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                ),
                                child: Text(context.l10n.uiCopyNumber),
                              ),
                            ],
                          ],
                        );
                      }

                      return Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: DiscoveryColors.primaryLight,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.phone_rounded,
                              color: DiscoveryColors.primary,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: AppDimensions.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  context.l10n.uiContactForTrip(
                                    ticket.trip.operatorName,
                                  ),
                                  style: DiscoveryTextStyles.caption.copyWith(
                                    color: DiscoveryColors.neutral500,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  contactPhone == null || contactPhone.isEmpty
                                      ? context
                                            .l10n
                                            .uiTheOperatorHasNotProvidedAContactNumber
                                      : contactPhone,
                                  style: DiscoveryTextStyles.bodyMedium
                                      .copyWith(
                                        fontWeight: FontWeight.w700,
                                        color:
                                            contactPhone == null ||
                                                contactPhone.isEmpty
                                            ? DiscoveryColors.neutral500
                                            : DiscoveryColors.primary,
                                      ),
                                ),
                              ],
                            ),
                          ),
                          if (contactPhone != null && contactPhone.isNotEmpty)
                            OutlinedButton(
                              onPressed: copyContact,
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(
                                  color: DiscoveryColors.primary,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                              ),
                              child: Text(context.l10n.uiCopyNumber),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),

            const SizedBox(height: AppDimensions.base),

            // Unpaid ticket countdown + Pay now action
            if (ticket.status == TicketStatus.upcoming &&
                !ticket.isPaid &&
                canManage &&
                ticket.bookingId != null &&
                ticket.effectivePaymentExpiresAt != null) ...[
              _UnpaidHoldCountdownCard(
                ticket: ticket,
                onExpired: () => context.read<TicketReadCubit>().refresh(),
                onPayNow: () async {
                  final paid = await UnpaidTicketPaymentSheet.show(
                    context,
                    ticket,
                    context.read<MyTicketsBloc>().bookingRepository,
                  );
                  if (!context.mounted) return;
                  if (paid == true) {
                    context.read<TicketReadCubit>().refresh();
                  }
                },
              ),
              const SizedBox(height: AppDimensions.base),
            ],

            // Bottom Action buttons depending on ticket status
            if (ticket.status == TicketStatus.upcoming && canManage) ...[
              LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth < 280) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        CustomButton(
                          text: context.l10n.uiFindAnotherTrip,
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                          onPressed: () => context.push('/search-trips'),
                        ),
                        const SizedBox(height: AppDimensions.sm),
                        CustomButton(
                          text: context.l10n.uiCancelTicket,
                          type: ButtonType.outline,
                          onPressed: () {
                            CancelTicketSheet.show(
                              context,
                              ticket,
                              context.read<MyTicketsBloc>(),
                            );
                          },
                        ),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      // Cancel Button
                      Expanded(
                        flex: 1,
                        child: CustomButton(
                          text: context.l10n.uiCancelTicket,
                          type: ButtonType.outline,
                          onPressed: () {
                            CancelTicketSheet.show(
                              context,
                              ticket,
                              context.read<MyTicketsBloc>(),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: AppDimensions.sm),

                      // Change Ticket Button
                      Expanded(
                        flex: 2,
                        child: CustomButton(
                          text: context.l10n.uiFindAnotherTrip,
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                          onPressed: () => context.push('/search-trips'),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],

            if (ticket.status == TicketStatus.completed && canManage) ...[
              if (ticket.review == null)
                CustomButton(
                  text: context.l10n.uiRateYourTrip,
                  prefixIcon: const Icon(
                    Icons.star_rate_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                  onPressed: () {
                    ReviewBottomSheet.show(
                      context,
                      ticket,
                      context.read<MyTicketsBloc>(),
                    );
                  },
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => ReviewBottomSheet.show(
                        context,
                        ticket,
                        context.read<MyTicketsBloc>(),
                      ),
                      icon: const Icon(Icons.star_rounded),
                      label: Text(
                        context.l10n.uiReviewed5View(ticket.review!.rating),
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                    ),
                    const SizedBox(height: AppDimensions.sm),
                    CustomButton(
                      text: context.l10n.uiBookThisTripAgain,
                      prefixIcon: const Icon(
                        Icons.refresh_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                      onPressed: () => context.push('/search-trips'),
                    ),
                  ],
                ),
            ],

            if (ticket.status == TicketStatus.cancelled) ...[
              Container(
                padding: const EdgeInsets.all(AppDimensions.base),
                decoration: BoxDecoration(
                  color: DiscoveryColors.errorLight.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
                  border: Border.all(
                    color: DiscoveryColors.error.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.cancel_outlined,
                      color: DiscoveryColors.error,
                      size: 20,
                    ),
                    const SizedBox(width: AppDimensions.sm),
                    Expanded(
                      child: Text(
                        context
                            .l10n
                            .uiThisTicketHasBeenCancelledOnlineRefundsAre,
                        style: DiscoveryTextStyles.caption.copyWith(
                          color: DiscoveryColors.errorDark,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppDimensions.sm),
              CustomButton(
                text: context.l10n.uiContactSupport,
                onPressed: () => context.push(AppRoutes.supportChat),
              ),
              const SizedBox(height: AppDimensions.sm),
              CustomButton(
                text: context.l10n.uiFindANewTicket,
                onPressed: () => context.push('/search-trips'),
              ),
            ],

            const SizedBox(height: AppDimensions.xl),
          ],
        ),
      ),
    );
  }
}

class _UnpaidHoldCountdownCard extends StatefulWidget {
  final TicketModel ticket;
  final VoidCallback onPayNow;
  final VoidCallback onExpired;

  const _UnpaidHoldCountdownCard({
    required this.ticket,
    required this.onPayNow,
    required this.onExpired,
  });

  @override
  State<_UnpaidHoldCountdownCard> createState() =>
      _UnpaidHoldCountdownCardState();
}

class _UnpaidHoldCountdownCardState extends State<_UnpaidHoldCountdownCard> {
  Timer? _timer;
  late Duration _remaining;
  bool _expiredTriggered = false;

  @override
  void initState() {
    super.initState();
    _remaining = widget.ticket.remainingPaymentTime;
    if (_remaining > Duration.zero) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        final next = widget.ticket.remainingPaymentTime;
        setState(() => _remaining = next);
        if (next == Duration.zero) {
          _timer?.cancel();
          if (!_expiredTriggered) {
            _expiredTriggered = true;
            widget.onExpired();
          }
        }
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_expiredTriggered) {
          _expiredTriggered = true;
          widget.onExpired();
        }
      });
    }
  }

  @override
  void didUpdateWidget(_UnpaidHoldCountdownCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ticket.id != widget.ticket.id ||
        oldWidget.ticket.effectivePaymentExpiresAt !=
            widget.ticket.effectivePaymentExpiresAt) {
      _expiredTriggered = false;
      _remaining = widget.ticket.remainingPaymentTime;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _format(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isExpired = _remaining == Duration.zero;
    return Container(
      padding: const EdgeInsets.all(AppDimensions.base),
      decoration: BoxDecoration(
        color: isExpired
            ? DiscoveryColors.errorLight
            : DiscoveryColors.warningLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isExpired
              ? DiscoveryColors.error.withValues(alpha: 0.35)
              : DiscoveryColors.warningDark.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.timer_outlined,
                size: 20,
                color: isExpired
                    ? DiscoveryColors.errorDark
                    : DiscoveryColors.warningDark,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isExpired
                      ? context.l10n.uiHoldTimeExpiredRefreshing
                      : context.l10n.uiRemainingHoldTime(_format(_remaining)),
                  style: DiscoveryTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w700,
                    color: isExpired
                        ? DiscoveryColors.errorDark
                        : DiscoveryColors.warningDark,
                  ),
                ),
              ),
            ],
          ),
          if (!isExpired) ...[
            const SizedBox(height: AppDimensions.sm),
            CustomButton(
              text: context.l10n.uiPayNow,
              prefixIcon: const Icon(
                Icons.qr_code_scanner_rounded,
                color: Colors.white,
                size: 18,
              ),
              onPressed: widget.onPayNow,
            ),
          ],
        ],
      ),
    );
  }
}
