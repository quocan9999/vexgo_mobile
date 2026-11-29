import 'package:vexgo_app/core/localization/client_labels.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:vexgo_app/core/design/discovery_theme.dart';
import 'package:vexgo_app/core/utils/currency_formatter.dart';
import '../../shipment_flow_cubit.dart';

class _CancelDialogSubmission {
  final String reason;
  final List<int>? itemIds;
  const _CancelDialogSubmission({required this.reason, this.itemIds});
}

class ShipmentCancellationSection extends StatelessWidget {
  final ShipmentFlowCubit cubit;
  final ShipmentFlowState state;
  final bool fromLookup;
  const ShipmentCancellationSection({
    super.key,
    required this.cubit,
    required this.state,
    this.fromLookup = false,
  });

  Future<void> _confirm(BuildContext context) async {
    final code = cubit.cancellationCode(fromLookup: fromLookup);
    if (code == null || !cubit.canCancelShipment(fromLookup: fromLookup)) {
      return;
    }
    final submission = await showDialog<_CancelDialogSubmission>(
      context: context,
      builder: (_) => _ShipmentCancelDialog(
        cubit: cubit,
        code: code,
        fromLookup: fromLookup,
      ),
    );
    if (submission != null &&
        context.mounted &&
        cubit.cancellationCode(fromLookup: fromLookup) == code) {
      await cubit.cancelShipment(
        fromLookup: fromLookup,
        reason: submission.reason,
        itemIds: submission.itemIds,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final code = cubit.cancellationCode(fromLookup: fromLookup);
    final result = state.cancellation?.waybillCode == code
        ? state.cancellation
        : null;
    final error = state.cancellationWaybill == code
        ? state.cancellationError
        : null;
    final uncertain =
        state.cancellationWaybill == code && state.cancellationUncertain;
    final status = fromLookup ? state.lookup?.status : state.record?.status;
    final done = status == ShipmentStatus.cancelled;
    final partialDone = !done && (result?.isPartial ?? false);
    if (!cubit.canCancelShipment(fromLookup: fromLookup) &&
        !state.cancelling &&
        !uncertain &&
        error == null &&
        !done &&
        !partialDone) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                localizedClientLabel(context, error),
                style: const TextStyle(color: DiscoveryColors.error),
              ),
            ),
          if (partialDone)
            Container(
              key: const ValueKey('shipment-partial-cancel-summary'),
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: DiscoveryColors.successLight,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: DiscoveryColors.success.withValues(alpha: 0.4),
                ),
              ),
              child: Text(
                context.l10n.uiPartialShipmentCancelledSummary(
                  result!.cancelledItemIds.length,
                  result.remainingItemsCount ??
                      (state.record?.items.length ?? 0),
                  CurrencyFormatter.format(
                    result.newTotalFee ?? state.record?.totalFee ?? 0,
                  ),
                ),
                style: const TextStyle(
                  color: DiscoveryColors.successDark,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          if (done)
            Text(
              result?.hasPaidBeforeCancel == true
                  ? context
                        .l10n
                        .uiShipmentCancelledContactTheOperatorForHelpRefunding
                  : context.l10n.uiShipmentCancelledIfYouAlreadyPaidContactThe,
            ),
          if (state.cancelling)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(12),
                child: CircularProgressIndicator(),
              ),
            ),
          if (uncertain && !state.cancelling)
            OutlinedButton(
              key: const ValueKey('shipment-cancel-recheck'),
              onPressed: () =>
                  cubit.refreshCancellationStatus(fromLookup: fromLookup),
              child: Text(context.l10n.uiCheckCancellationStatus),
            ),
          if (cubit.canCancelShipment(fromLookup: fromLookup))
            OutlinedButton.icon(
              key: ValueKey(
                fromLookup
                    ? 'shipment-lookup-cancel'
                    : 'shipment-detail-cancel',
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: DiscoveryColors.error,
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: () => _confirm(context),
              icon: const Icon(Icons.cancel_outlined),
              label: Text(context.l10n.uiCancelShipment),
            ),
        ],
      ),
    );
  }
}

class _ShipmentCancelDialog extends StatefulWidget {
  final ShipmentFlowCubit cubit;
  final String code;
  final bool fromLookup;
  const _ShipmentCancelDialog({
    required this.cubit,
    required this.code,
    required this.fromLookup,
  });
  @override
  State<_ShipmentCancelDialog> createState() => _ShipmentCancelDialogState();
}

enum _CancelReasonOption { noLongerNeeded, incorrectDetails, other }

class _ShipmentCancelDialogState extends State<_ShipmentCancelDialog> {
  _CancelReasonOption selected = _CancelReasonOption.noLongerNeeded;
  final other = TextEditingController();
  late final Set<int> _selectedItemIds;

  @override
  void initState() {
    super.initState();
    final items = widget.fromLookup
        ? const <ShipmentPackage>[]
        : (widget.cubit.state.record?.items ?? const <ShipmentPackage>[]);
    _selectedItemIds = items.map((e) => e.id).toSet();
  }

  @override
  void dispose() {
    other.dispose();
    super.dispose();
  }

  String _reasonLabel(BuildContext context, _CancelReasonOption option) {
    switch (option) {
      case _CancelReasonOption.noLongerNeeded:
        return context.l10n.uiShippingNoLongerNeeded;
      case _CancelReasonOption.incorrectDetails:
        return context.l10n.uiIncorrectShipmentDetails;
      case _CancelReasonOption.other:
        return context.l10n.uiOther;
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<ShipmentFlowCubit, ShipmentFlowState>(
    bloc: widget.cubit,
    builder: (context, state) {
      if (state.phase == ShipmentCreationPhase.invalidated ||
          widget.cubit.cancellationCode(fromLookup: widget.fromLookup) !=
              widget.code) {
        return AlertDialog(
          title: Text(context.l10n.uiShipmentDetailsChanged),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.l10n.uiClose),
            ),
          ],
        );
      }
      final items = widget.fromLookup
          ? const <ShipmentPackage>[]
          : (state.record?.items ?? const <ShipmentPackage>[]);
      final isMultiItem = items.length > 1;
      final selectedIds = isMultiItem
          ? items
                .where((item) => _selectedItemIds.contains(item.id))
                .map((item) => item.id)
                .toList()
          : const <int>[];
      final canSubmit =
          widget.cubit.canCancelShipment(fromLookup: widget.fromLookup) &&
          (!isMultiItem || selectedIds.isNotEmpty);

      return Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.uiCancelThisShipment,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Text(context.l10n.uiShipmentCodeee9663(widget.code)),
              const SizedBox(height: 12),
              Text(
                context
                    .l10n
                    .uiCancellationIsAvailableOnlyBeforeItemsAreAccepted,
              ),
              if (isMultiItem) ...[
                const SizedBox(height: 16),
                Text(
                  context.l10n.uiSelectShipmentItemsToCancel,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  context.l10n.uiPartialOrFullShipmentCancelHint,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: DiscoveryColors.neutral600,
                  ),
                ),
                const SizedBox(height: 8),
                for (final item in items)
                  CheckboxListTile(
                    key: ValueKey('shipment-cancel-item-${item.id}'),
                    value: _selectedItemIds.contains(item.id),
                    onChanged: (checked) {
                      setState(() {
                        if (checked == true) {
                          _selectedItemIds.add(item.id);
                        } else {
                          _selectedItemIds.remove(item.id);
                        }
                      });
                    },
                    title: Text('${item.name} (x${item.quantity})'),
                    subtitle: Text('${item.category} · ${item.weight} kg'),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                const SizedBox(height: 4),
                Text(
                  selectedIds.isEmpty
                      ? context.l10n.uiSelectAtLeastOneItemToCancel
                      : selectedIds.length == items.length
                      ? context.l10n.uiWillCancelEntireShipment
                      : context.l10n.uiPartialCancelSelectedSummary(
                          selectedIds.length,
                          items.length - selectedIds.length,
                        ),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: selectedIds.isEmpty
                        ? DiscoveryColors.error
                        : DiscoveryColors.primaryDark,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              DropdownButtonFormField<_CancelReasonOption>(
                key: const ValueKey('shipment-cancel-reason-dropdown'),
                initialValue: selected,
                isExpanded: true,
                itemHeight: null,
                decoration: InputDecoration(
                  labelText: context.l10n.uiCancellationReason,
                ),
                items: _CancelReasonOption.values
                    .map(
                      (option) => DropdownMenuItem<_CancelReasonOption>(
                        value: option,
                        child: Text(_reasonLabel(context, option)),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => selected = v);
                },
              ),
              if (selected == _CancelReasonOption.other)
                TextField(
                  key: const ValueKey('shipment-cancel-reason'),
                  controller: other,
                  maxLength: 255,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: context.l10n.uiOtherReasonOptional,
                  ),
                ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(context.l10n.uiKeepShipment),
                  ),
                  FilledButton(
                    key: const ValueKey('shipment-cancel-confirm'),
                    style: FilledButton.styleFrom(
                      backgroundColor: DiscoveryColors.errorDark,
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: canSubmit
                        ? () => Navigator.pop(
                            context,
                            _CancelDialogSubmission(
                              reason: selected == _CancelReasonOption.other
                                  ? other.text.trim()
                                  : _reasonLabel(context, selected),
                              itemIds:
                                  isMultiItem &&
                                      selectedIds.length < items.length
                                  ? selectedIds
                                  : null,
                            ),
                          )
                        : null,
                    child: Text(context.l10n.uiConfirmCancellation1939df),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
