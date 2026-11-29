import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:vexgo_app/core/constants/app_dimensions.dart';
import 'package:vexgo_app/core/design/discovery_theme.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/core/utils/currency_formatter.dart';
import 'package:vexgo_app/data/models/booking_evidence_model.dart';
import 'package:vexgo_app/data/models/ticket_model.dart';

bool _isCancelledTicket(TicketModel t) {
  final raw = t.rawStatus?.trim().toUpperCase();
  return t.status == TicketStatus.cancelled ||
      raw == 'HUY' ||
      raw == 'DA_HUY' ||
      raw == 'CANCELLED' ||
      raw == 'HET_HAN';
}

/// Determines whether cancelling [ticket] cancels the last remaining active
/// ticket in its booking. When true and cargo is `MOI_TAO`, the backend
/// automatically cancels the entire attached shipment (`DA_HUY`) and rejects
/// partial `cargoItemIds`.
bool computeWillCancelAllTickets(
  TicketModel ticket, {
  Iterable<TicketModel> bookingPeers = const [],
}) {
  final Iterable<TicketModel> candidates;
  if (ticket.bookingTickets.isNotEmpty) {
    candidates = ticket.bookingTickets;
  } else if (ticket.bookingId != null) {
    final targetBookingId = ticket.bookingId.toString();
    candidates = bookingPeers.where(
      (t) => t.bookingId?.toString() == targetBookingId,
    );
  } else if (ticket.bookingCode != null &&
      ticket.bookingCode!.trim().isNotEmpty) {
    final targetCode = ticket.bookingCode!.trim();
    candidates = bookingPeers.where(
      (t) => t.bookingCode?.trim() == targetCode,
    );
  } else {
    candidates = const [];
  }

  final otherActiveCount = candidates.where((t) {
    final isSameTicket =
        (t.id.isNotEmpty && t.id == ticket.id) ||
        (t.ticketCode.isNotEmpty && t.ticketCode == ticket.ticketCode);
    return !isSameTicket && !_isCancelledTicket(t);
  }).length;

  return otherActiveCount == 0;
}

String cargoStatusLabel(BuildContext context, String? status) {
  switch (status?.trim().toUpperCase()) {
    case 'MOI_TAO':
      return context.l10n.uiCreated;
    case 'DA_TIEP_NHAN':
      return context.l10n.uiAccepted;
    case 'DANG_VAN_CHUYEN':
      return context.l10n.uiInTransit;
    case 'DA_GIAO':
      return context.l10n.uiDelivered;
    case 'DA_HUY':
      return context.l10n.uiCancelled;
    default:
      final raw = status?.trim() ?? '';
      return raw.isEmpty ? context.l10n.uiUnknown : raw;
  }
}

Color cargoStatusBackground(String? status) {
  switch (status?.trim().toUpperCase()) {
    case 'DA_HUY':
      return DiscoveryColors.neutral200;
    case 'DA_GIAO':
      return DiscoveryColors.successLight;
    case 'DA_TIEP_NHAN':
    case 'DANG_VAN_CHUYEN':
      return DiscoveryColors.warningLight;
    case 'MOI_TAO':
    default:
      return DiscoveryColors.primaryLight;
  }
}

Color cargoStatusForeground(String? status) {
  switch (status?.trim().toUpperCase()) {
    case 'DA_HUY':
      return DiscoveryColors.neutral700;
    case 'DA_GIAO':
      return DiscoveryColors.successDark;
    case 'DA_TIEP_NHAN':
    case 'DANG_VAN_CHUYEN':
      return DiscoveryColors.warningDark;
    case 'MOI_TAO':
    default:
      return DiscoveryColors.primary;
  }
}

class TicketCargoStatusBadge extends StatelessWidget {
  final String? status;

  const TicketCargoStatusBadge({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    if (status == null || status!.trim().isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: cargoStatusBackground(status),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        cargoStatusLabel(context, status),
        style: DiscoveryTextStyles.caption.copyWith(
          color: cargoStatusForeground(status),
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class TicketCargoSection extends StatelessWidget {
  final TicketModel ticket;
  final bool interactive;
  final bool willCancelAllTickets;
  final Set<int> selectedCargoItemIds;
  final ValueChanged<int>? onToggleCargoItem;
  final VoidCallback? onOpenSupport;
  final VoidCallback? onOpenShipmentLookup;

  const TicketCargoSection({
    super.key,
    required this.ticket,
    this.interactive = false,
    this.willCancelAllTickets = true,
    this.selectedCargoItemIds = const {},
    this.onToggleCargoItem,
    this.onOpenSupport,
    this.onOpenShipmentLookup,
  });

  bool get _canSelectItems =>
      interactive &&
      ticket.isCargoNew &&
      !willCancelAllTickets &&
      ticket.cargoItems.isNotEmpty &&
      ticket.cargoItems.every((item) => item.id != null) &&
      onToggleCargoItem != null;

  Future<void> _copyWaybill(BuildContext context, String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.l10n.uiShipmentCodeCopied),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  String _formatItemSubtitle(BuildContext context, EvidenceCargo item) {
    final languageCode =
        Localizations.maybeLocaleOf(context)?.languageCode ??
        LocaleController.instance.value.languageCode;
    final parts = <String>[];
    if (item.categoryName.isNotEmpty) {
      parts.add(item.categoryName);
    }
    if (item.weight != null) {
      final formatted = NumberFormat(
        '0.###',
        languageCode == 'en' ? 'en_US' : 'vi_VN',
      ).format(item.weight);
      parts.add('$formatted kg');
    }
    if (item.note.isNotEmpty) {
      parts.add(item.note);
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    if (!ticket.hasAttachedCargo) return const SizedBox.shrink();

    final waybill = ticket.cargoWaybillCode?.trim();
    final hasWaybill = waybill != null && waybill.isNotEmpty;
    final items = ticket.cargoItems;
    final isCancelled = ticket.isCargoCancelled;
    final willAutoCancelCargo =
        interactive && ticket.isCargoNew && willCancelAllTickets;

    return Container(
      padding: const EdgeInsets.all(AppDimensions.base),
      decoration: BoxDecoration(
        color: DiscoveryColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: willAutoCancelCargo
              ? DiscoveryColors.warningDark.withValues(alpha: 0.45)
              : DiscoveryColors.neutral200,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: DiscoveryColors.primaryLight,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.inventory_2_outlined,
                      size: 18,
                      color: DiscoveryColors.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      context.l10n.uiAccompanyingItemsWholeBooking,
                      style: DiscoveryTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w700,
                        color: DiscoveryColors.neutral900,
                      ),
                    ),
                  ),
                ],
              ),
              if (ticket.cargoStatus != null &&
                  ticket.cargoStatus!.trim().isNotEmpty)
                TicketCargoStatusBadge(status: ticket.cargoStatus),
            ],
          ),
          if (hasWaybill) ...[
            const SizedBox(height: AppDimensions.sm),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: DiscoveryColors.neutral50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: DiscoveryColors.neutral200),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${context.l10n.uiShipmentCode1eaa4b}: ',
                          style: DiscoveryTextStyles.caption.copyWith(
                            color: DiscoveryColors.neutral600,
                          ),
                        ),
                        TextSpan(
                          text: waybill,
                          style: DiscoveryTextStyles.bodySmall.copyWith(
                            fontWeight: FontWeight.w700,
                            color: DiscoveryColors.neutral900,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const Key('copy-cargo-waybill-button'),
                    onPressed: () => _copyWaybill(context, waybill),
                    icon: const Icon(Icons.copy_rounded, size: 14),
                    label: Text(context.l10n.uiCopy),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppDimensions.sm),
          if (isCancelled)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: DiscoveryColors.neutral100,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                context.l10n.uiAccompanyingLuggageCancelled,
                style: DiscoveryTextStyles.caption.copyWith(
                  color: DiscoveryColors.neutral700,
                  height: 1.35,
                ),
              ),
            )
          else ...[
            if (willAutoCancelCargo)
              Container(
                key: const Key('cargo-auto-cancel-warning'),
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: AppDimensions.sm),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: DiscoveryColors.warningLight,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: DiscoveryColors.warningDark.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: DiscoveryColors.warningDark,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        context.l10n.uiLastActiveTicketCargoAutoCancelWarning,
                        style: DiscoveryTextStyles.caption.copyWith(
                          color: DiscoveryColors.neutral900,
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else if (_canSelectItems)
              Padding(
                padding: const EdgeInsets.only(bottom: AppDimensions.sm),
                child: Text(
                  context.l10n.uiOtherActiveTicketsSelectCargoItemsHint,
                  style: DiscoveryTextStyles.caption.copyWith(
                    color: DiscoveryColors.neutral700,
                    height: 1.35,
                  ),
                ),
              )
            else if (interactive && ticket.isCargoNew && !willCancelAllTickets)
              Padding(
                padding: const EdgeInsets.only(bottom: AppDimensions.sm),
                child: Text(
                  context.l10n.uiCargoItemSelectionUnavailable,
                  style: DiscoveryTextStyles.caption.copyWith(
                    color: DiscoveryColors.neutral600,
                    height: 1.35,
                  ),
                ),
              )
            else if (interactive && ticket.isCargoActiveBeyondNew)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: AppDimensions.sm),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: DiscoveryColors.errorLight.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: DiscoveryColors.error.withValues(alpha: 0.3),
                  ),
                ),
                child: Text(
                  context.l10n.uiCargoBeyondNewCannotCancelOnline,
                  style: DiscoveryTextStyles.caption.copyWith(
                    color: DiscoveryColors.errorDark,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ),
            for (final item in items) _buildCargoItemTile(context, item),
            if ((ticket.cargoFee ?? 0) > 0) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    context.l10n.uiAttachedLuggageFeeLabel,
                    style: DiscoveryTextStyles.caption.copyWith(
                      color: DiscoveryColors.neutral600,
                    ),
                  ),
                  Text(
                    CurrencyFormatter.format(ticket.cargoFee),
                    style: DiscoveryTextStyles.bodySmall.copyWith(
                      fontWeight: FontWeight.w700,
                      color: DiscoveryColors.neutral900,
                    ),
                  ),
                ],
              ),
            ],
            if (_canSelectItems && selectedCargoItemIds.isNotEmpty) ...[
              const SizedBox(height: AppDimensions.sm),
              Container(
                key: const Key('cargo-selected-summary'),
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: DiscoveryColors.errorLight.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: DiscoveryColors.error.withValues(alpha: 0.3),
                  ),
                ),
                child: Text(
                  context.l10n.uiSelectedCargoItemsCountToCancel(
                    selectedCargoItemIds.length,
                  ),
                  style: DiscoveryTextStyles.caption.copyWith(
                    color: DiscoveryColors.errorDark,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
          if (onOpenShipmentLookup != null || onOpenSupport != null) ...[
            const SizedBox(height: AppDimensions.sm),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onOpenShipmentLookup != null)
                  OutlinedButton.icon(
                    key: const Key('cargo-lookup-shipment-button'),
                    onPressed: onOpenShipmentLookup,
                    icon: const Icon(Icons.local_shipping_outlined, size: 16),
                    label: Text(context.l10n.uiLookUpShipment),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                  ),
                if (onOpenSupport != null)
                  OutlinedButton.icon(
                    key: const Key('cargo-contact-support-button'),
                    onPressed: onOpenSupport,
                    icon: const Icon(Icons.support_agent_rounded, size: 16),
                    label: Text(context.l10n.uiContactSupport),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCargoItemTile(BuildContext context, EvidenceCargo item) {
    final itemId = item.id;
    final checked =
        _canSelectItems &&
        itemId != null &&
        selectedCargoItemIds.contains(itemId);
    final markedForCancel =
        checked || (interactive && ticket.isCargoNew && willCancelAllTickets);
    final title =
        '${item.quantity} × ${item.name.isEmpty ? context.l10n.uiItems73b007 : item.name}';
    final subtitle = _formatItemSubtitle(context, item);

    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_canSelectItems && itemId != null) ...[
          Checkbox(
            value: checked,
            onChanged: (_) => onToggleCargoItem!(itemId),
            activeColor: DiscoveryColors.error,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: DiscoveryTextStyles.bodySmall.copyWith(
                  fontWeight: FontWeight.w700,
                  color: DiscoveryColors.neutral900,
                ),
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: DiscoveryTextStyles.caption.copyWith(
                    color: DiscoveryColors.neutral600,
                  ),
                ),
              ],
              if (markedForCancel) ...[
                const SizedBox(height: 4),
                Text(
                  context.l10n.uiWillCancelWithTicket,
                  style: DiscoveryTextStyles.caption.copyWith(
                    color: DiscoveryColors.errorDark,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    final boxDecoration = BoxDecoration(
      color: checked
          ? DiscoveryColors.errorLight.withValues(alpha: 0.45)
          : DiscoveryColors.neutral50,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: checked
            ? DiscoveryColors.error.withValues(alpha: 0.45)
            : DiscoveryColors.neutral200,
      ),
    );

    if (_canSelectItems && itemId != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: Key('cargo-cancel-item-$itemId'),
            borderRadius: BorderRadius.circular(10),
            onTap: () => onToggleCargoItem!(itemId),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: boxDecoration,
              child: content,
            ),
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: boxDecoration,
      child: content,
    );
  }
}
