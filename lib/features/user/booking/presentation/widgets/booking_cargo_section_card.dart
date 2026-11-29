import 'package:vexgo_app/core/localization/client_labels.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/data/models/cargo_settlement.dart';
import 'package:flutter/material.dart';
import 'package:vexgo_app/core/design/discovery_theme.dart';
import 'package:vexgo_app/core/utils/currency_formatter.dart';
import 'package:vexgo_app/data/models/booking_cargo_model.dart';
import 'package:vexgo_app/data/models/booking_model.dart';
import 'package:vexgo_app/features/user/booking/bloc/booking_flow_state.dart';

class BookingCargoSectionCard extends StatefulWidget {
  final BookingCargoState cargo;
  final bool locked;
  final ValueChanged<bool> onToggleEnabled;
  final VoidCallback onRefresh;
  final ValueChanged<BookingCargoDraft> onUpdateDraft;
  final String scopeKey;
  final String title;
  final String? legBadge;

  const BookingCargoSectionCard({
    super.key,
    required this.cargo,
    required this.locked,
    required this.onToggleEnabled,
    required this.onRefresh,
    required this.onUpdateDraft,
    this.scopeKey = 'oneway',
    this.title = 'Gửi hàng kèm vé',
    this.legBadge,
  });

  @override
  State<BookingCargoSectionCard> createState() =>
      _BookingCargoSectionCardState();
}

class _BookingCargoSectionCardState extends State<BookingCargoSectionCard> {
  bool _isEditingItem = false;
  int? _editingIndex;

  CargoKind _kind = CargoKind.parcel;
  int? _selectedCategoryId;
  CargoService _service = CargoService.normal;

  final _nameCtrl = TextEditingController();
  final _quantityCtrl = TextEditingController(text: '1');
  final _weightCtrl = TextEditingController(text: '5');
  final _lengthCtrl = TextEditingController();
  final _widthCtrl = TextEditingController();
  final _heightCtrl = TextEditingController();
  final _vehicleModelCtrl = TextEditingController();
  final _licensePlateCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String? _editorError;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _quantityCtrl.dispose();
    _weightCtrl.dispose();
    _lengthCtrl.dispose();
    _widthCtrl.dispose();
    _heightCtrl.dispose();
    _vehicleModelCtrl.dispose();
    _licensePlateCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  BookingCargoDraft get _currentDraft =>
      widget.cargo.draft ?? BookingCargoDraft(items: const []);

  double? _parseOptionalDouble(String raw) {
    final trimmed = raw.trim().replaceAll(',', '.');
    if (trimmed.isEmpty) return null;
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite) return double.nan;
    return parsed;
  }

  double? _parsePositiveFiniteDouble(String raw) {
    final v = _parseOptionalDouble(raw);
    if (v == null || !v.isFinite || v <= 0) return null;
    return v;
  }

  String? _validateDimensionInputs() {
    if (_kind == CargoKind.motorcycle || _kind == CargoKind.bicycle) {
      return null;
    }
    final rawDims = [
      _lengthCtrl.text.trim(),
      _widthCtrl.text.trim(),
      _heightCtrl.text.trim(),
    ];
    if (rawDims.every((s) => s.isEmpty)) return null;
    if (rawDims.any((s) => s.isEmpty)) {
      return context.l10n.uiEnterLengthWidthAndHeightEachMustBe;
    }
    final parsedDims = rawDims
        .map((s) => double.tryParse(s.replaceAll(',', '.')))
        .toList();
    if (!parsedDims.every((v) => v != null && v.isFinite && v > 0)) {
      return context.l10n.uiLengthWidthAndHeightMustBeValidNumbers;
    }
    if (parsedDims[0]! > 150 || parsedDims[1]! > 80 || parsedDims[2]! > 80) {
      return context.l10n.uiMaximumDimensionsAre1508080Cm;
    }
    return null;
  }

  double _parseWeight() {
    if (_kind == CargoKind.motorcycle) return 100;
    if (_kind == CargoKind.bicycle) return 15;
    final trimmed = _weightCtrl.text.trim().replaceAll(',', '.');
    if (trimmed.isEmpty) return 0;
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite) return double.nan;
    return parsed;
  }

  int _parseQuantity() {
    return int.tryParse(_quantityCtrl.text.trim()) ?? 0;
  }

  CargoGroup _computeTargetGroup() {
    final parsedWeight = _parseWeight();
    final probe = CargoItemDraft(
      name: _nameCtrl.text.trim().isEmpty
          ? context.l10n.uiItems
          : _nameCtrl.text.trim(),
      kind: _kind,
      categoryId: 1,
      quantity: _parseQuantity() > 0 ? _parseQuantity() : 1,
      weight: parsedWeight.isFinite && parsedWeight > 0 ? parsedWeight : 0,
      length: _parsePositiveFiniteDouble(_lengthCtrl.text),
      width: _parsePositiveFiniteDouble(_widthCtrl.text),
      height: _parsePositiveFiniteDouble(_heightCtrl.text),
    );
    return probe.group;
  }

  List<CargoCategory> _matchingCategories(CargoOptions options) {
    final group = _computeTargetGroup();
    return options.categories.where((c) => c.group == group).toList();
  }

  int? _resolvedCategoryId(CargoOptions options) {
    final matching = _matchingCategories(options);
    if (matching.isEmpty) return null;
    if (_selectedCategoryId != null &&
        matching.any((c) => c.id == _selectedCategoryId)) {
      return _selectedCategoryId;
    }
    return matching.first.id;
  }

  CargoItemDraft _buildCandidateItem(CargoOptions options) {
    final categoryId = _resolvedCategoryId(options) ?? 0;
    return CargoItemDraft(
      name: _nameCtrl.text.trim(),
      kind: _kind,
      categoryId: categoryId,
      quantity: _parseQuantity(),
      weight: _parseWeight(),
      length: _parseOptionalDouble(_lengthCtrl.text),
      width: _parseOptionalDouble(_widthCtrl.text),
      height: _parseOptionalDouble(_heightCtrl.text),
      service: _service,
      note: _noteCtrl.text.trim(),
      vehicleModel: _vehicleModelCtrl.text.trim(),
      licensePlate: _licensePlateCtrl.text.trim(),
    );
  }

  void _openAddItem(CargoOptions options) {
    setState(() {
      _isEditingItem = true;
      _editingIndex = null;
      _kind = CargoKind.parcel;
      _service = CargoService.normal;
      _nameCtrl.text = '';
      _quantityCtrl.text = '1';
      _weightCtrl.text = '5';
      _lengthCtrl.text = '';
      _widthCtrl.text = '';
      _heightCtrl.text = '';
      _vehicleModelCtrl.text = '';
      _licensePlateCtrl.text = '';
      _noteCtrl.text = '';
      _selectedCategoryId = null;
      _selectedCategoryId = _resolvedCategoryId(options);
      _editorError = null;
    });
  }

  void _openEditItem(int index, CargoItemDraft item, CargoOptions options) {
    setState(() {
      _isEditingItem = true;
      _editingIndex = index;
      _kind = item.kind;
      _selectedCategoryId = item.categoryId;
      _service = item.service;
      _nameCtrl.text = item.name;
      _quantityCtrl.text = '${item.quantity}';
      _weightCtrl.text = item.isVehicle
          ? '${item.payloadWeight.toInt()}'
          : _formatEditableNumber(item.weight);
      _lengthCtrl.text = item.length != null
          ? _formatEditableNumber(item.length!)
          : '';
      _widthCtrl.text = item.width != null
          ? _formatEditableNumber(item.width!)
          : '';
      _heightCtrl.text = item.height != null
          ? _formatEditableNumber(item.height!)
          : '';
      _vehicleModelCtrl.text = item.vehicleModel;
      _licensePlateCtrl.text = item.licensePlate;
      _noteCtrl.text = item.note;
      _selectedCategoryId = _resolvedCategoryId(options);
      _editorError = null;
    });
  }

  void _cancelEditor() {
    setState(() {
      _isEditingItem = false;
      _editingIndex = null;
      _editorError = null;
    });
  }

  void _saveItem(CargoOptions options) {
    final dimError = _validateDimensionInputs();
    if (dimError != null) {
      setState(() {
        _editorError = dimError;
      });
      return;
    }
    final matching = _matchingCategories(options);
    if (matching.isEmpty) {
      setState(() {
        _editorError = context.l10n.uiNoSuitableCategoryForIsAvailableOnThis(
          _groupLabel(_computeTargetGroup()),
        );
      });
      return;
    }
    final candidate = _buildCandidateItem(options);
    final itemError = candidate.validationError;
    if (itemError != null) {
      setState(() {
        _editorError = itemError;
      });
      return;
    }

    final updatedItems = List<CargoItemDraft>.from(_currentDraft.items);
    if (_editingIndex != null &&
        _editingIndex! >= 0 &&
        _editingIndex! < updatedItems.length) {
      updatedItems[_editingIndex!] = candidate;
    } else {
      updatedItems.add(candidate);
    }

    final usedInGroup = updatedItems
        .where((i) => i.group == candidate.group)
        .fold<int>(0, (sum, i) => sum + i.quantity);
    final remaining = options.capacity.slots[candidate.group]?.remaining ?? 0;
    if (usedInGroup > remaining) {
      setState(() {
        _editorError = context.l10n.uiQuantityExceedsRemainingCapacitySpacesFor(
          remaining,
          _groupLabel(candidate.group),
        );
      });
      return;
    }

    final points = options.points;
    int? senderId = _currentDraft.senderPointId;
    int? receiverId = _currentDraft.receiverPointId;
    if (points != null) {
      if (senderId == null && points.senders.length == 1) {
        senderId = points.senders.first.id;
      }
      if (receiverId == null && points.receivers.length == 1) {
        final candidateReceiver = points.receivers.first.id;
        if (candidateReceiver != senderId) {
          receiverId = candidateReceiver;
        }
      }
    }

    widget.onUpdateDraft(
      BookingCargoDraft(
        items: updatedItems,
        senderPointId: senderId,
        receiverPointId: receiverId,
      ),
    );
    setState(() {
      _isEditingItem = false;
      _editingIndex = null;
      _editorError = null;
    });
  }

  void _removeItem(int index) {
    final updatedItems = List<CargoItemDraft>.from(_currentDraft.items);
    if (index < 0 || index >= updatedItems.length) return;
    updatedItems.removeAt(index);
    widget.onUpdateDraft(
      BookingCargoDraft(
        items: updatedItems,
        senderPointId: _currentDraft.senderPointId,
        receiverPointId: _currentDraft.receiverPointId,
      ),
    );
  }

  void _selectSenderPoint(int? pointId) {
    widget.onUpdateDraft(
      BookingCargoDraft(
        items: _currentDraft.items,
        senderPointId: pointId,
        receiverPointId: _currentDraft.receiverPointId,
      ),
    );
  }

  void _selectReceiverPoint(int? pointId) {
    widget.onUpdateDraft(
      BookingCargoDraft(
        items: _currentDraft.items,
        senderPointId: _currentDraft.senderPointId,
        receiverPointId: pointId,
      ),
    );
  }

  static String _formatEditableNumber(double value) {
    if (value == value.roundToDouble()) {
      return '${value.toInt()}';
    }
    return value.toString();
  }

  static String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return '${value.toInt()}';
    }
    final fixed2 = value.toStringAsFixed(2);
    if (double.tryParse(fixed2) == value) {
      return fixed2.replaceFirst(RegExp(r'\.?0+$'), '');
    }
    return value.toString();
  }

  static String _kindLabel(CargoKind kind) {
    switch (kind) {
      case CargoKind.parcel:
        return LocaleController.strings.uiLightItems;
      case CargoKind.bulky:
        return LocaleController.strings.uiBulkyItems;
      case CargoKind.motorcycle:
        return LocaleController.strings.uiMotorbike;
      case CargoKind.bicycle:
        return LocaleController.strings.uiBicycle;
    }
  }

  static String _groupLabel(CargoGroup group) {
    switch (group) {
      case CargoGroup.parcel:
        return LocaleController.strings.uiLightItems;
      case CargoGroup.bulky:
        return LocaleController.strings.uiBulkyItemsBicycle;
      case CargoGroup.motorcycle:
        return LocaleController.strings.uiMotorbike;
    }
  }

  static String _serviceLabel(CargoService service) {
    switch (service) {
      case CargoService.normal:
        return LocaleController.strings.uiStandard;
      case CargoService.fragile:
        return LocaleController.strings.uiFragile;
      case CargoService.valuable:
        return LocaleController.strings.uiHighValue;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cargo = widget.cargo;
    final locked = widget.locked;
    final scope = widget.scopeKey;

    return Container(
      key: Key('cargo-section-card-$scope'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: DiscoveryColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: cargo.enabled
              ? DiscoveryColors.primary.withValues(alpha: 0.4)
              : DiscoveryColors.neutral200,
          width: cargo.enabled ? 1.4 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: cargo.enabled
                      ? DiscoveryColors.primaryLight
                      : DiscoveryColors.neutral100,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.inventory_2_outlined,
                  color: cargo.enabled
                      ? DiscoveryColors.primary
                      : DiscoveryColors.neutral600,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          localizedClientLabel(context, widget.title),
                          style: const TextStyle(
                            color: DiscoveryColors.neutral900,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (widget.legBadge != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: DiscoveryColors.primaryLight,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              widget.legBadge!,
                              style: const TextStyle(
                                color: DiscoveryColors.primary,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      context.l10n.uiRegisterParcelsAMotorbikeOrABicycleFor,
                      style: TextStyle(
                        color: DiscoveryColors.neutral600,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                key: Key('cargo-toggle-$scope'),
                value: cargo.enabled,
                activeTrackColor: DiscoveryColors.primary,
                onChanged: locked
                    ? null
                    : (val) {
                        if (!val) {
                          _isEditingItem = false;
                          _editingIndex = null;
                          _editorError = null;
                        }
                        widget.onToggleEnabled(val);
                      },
              ),
            ],
          ),
          if (locked && cargo.enabled) ...[
            const SizedBox(height: 12),
            _buildBanner(
              key: Key('cargo-locked-banner-$scope'),
              icon: Icons.lock_outline_rounded,
              color: DiscoveryColors.info,
              text: context.l10n.uiThisBookingHasBeenCreatedOrIsProcessing,
            ),
          ],
          if (cargo.enabled) ...[
            const SizedBox(height: 12),
            _buildBanner(
              key: Key('cargo-pricing-notice-$scope'),
              icon: Icons.info_outline_rounded,
              color: DiscoveryColors.secondary,
              text: context.l10n.uiItemFeesArePaidSeparatelyAtTheStation6c5a15,
            ),
            const SizedBox(height: 12),
            if (cargo.loading)
              _buildLoadingState(scope, locked)
            else if (cargo.error != null || cargo.options == null)
              _buildErrorState(
                scope,
                cargo.error ?? context.l10n.uiUnableToLoadItemOptions,
                locked,
              )
            else
              _buildLoadedOptions(scope, cargo.options!, locked),
          ],
        ],
      ),
    );
  }

  Widget _buildLoadingState(String scope, bool locked) {
    return Container(
      key: Key('cargo-loading-$scope'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DiscoveryColors.neutral50,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DiscoveryColors.neutral200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: DiscoveryColors.primary,
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  context
                      .l10n
                      .uiCheckingShippingServiceCapacityAndDropOffCollection,
                  style: TextStyle(
                    color: DiscoveryColors.neutral900,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (!locked) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: Key('cargo-disable-btn-$scope'),
                onPressed: () => widget.onToggleEnabled(false),
                icon: const Icon(Icons.close_rounded, size: 16),
                label: Text(context.l10n.uiRemoveItems),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildErrorState(String scope, String message, bool locked) {
    return Container(
      key: Key('cargo-error-$scope'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DiscoveryColors.errorLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: DiscoveryColors.error.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                color: DiscoveryColors.error,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  localizedClientLabel(context, message),
                  style: const TextStyle(
                    color: DiscoveryColors.neutral900,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          if (!locked) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: Key('cargo-retry-btn-$scope'),
                  onPressed: widget.onRefresh,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: Text(context.l10n.uiTryAgain),
                ),
                TextButton.icon(
                  key: Key('cargo-disable-btn-$scope'),
                  onPressed: () => widget.onToggleEnabled(false),
                  icon: const Icon(Icons.close_rounded, size: 16),
                  label: Text(context.l10n.uiRemoveItems),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLoadedOptions(String scope, CargoOptions options, bool locked) {
    if (!options.capacity.acceptsShipments) {
      return Container(
        key: Key('cargo-not-accepted-$scope'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: DiscoveryColors.warningLight,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: DiscoveryColors.warning.withValues(alpha: 0.4),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.block_rounded,
                  color: DiscoveryColors.warningDark,
                  size: 20,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    context.l10n.uiThisTripDoesNotAcceptItemsForShipping,
                    style: TextStyle(
                      color: DiscoveryColors.neutral900,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              context.l10n.uiTurnOffItemsWithYourTicketToContinue,
              style: TextStyle(
                color: DiscoveryColors.neutral600,
                fontSize: 12,
                height: 1.35,
              ),
            ),
            if (!locked) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: Key('cargo-disable-btn-$scope'),
                onPressed: () => widget.onToggleEnabled(false),
                icon: const Icon(Icons.close_rounded, size: 16),
                label: Text(context.l10n.uiRemoveItems),
              ),
            ],
          ],
        ),
      );
    }

    final points = options.points;
    final hasValidRoutePoints =
        points != null &&
        points.senders.isNotEmpty &&
        points.receivers.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildCapacitySection(scope, options.capacity),
        const SizedBox(height: 14),
        if (!hasValidRoutePoints)
          _buildErrorState(
            scope,
            context.l10n.uiThisTripHasNoValidItemDropOff,
            locked,
          )
        else ...[
          _buildRoutePointsSection(scope, points, locked),
          const SizedBox(height: 14),
          _buildCargoItemsSection(scope, options, locked),
        ],
        if (widget.cargo.validationError != null) ...[
          const SizedBox(height: 12),
          _buildBanner(
            key: Key('cargo-validation-error-$scope'),
            icon: Icons.warning_amber_rounded,
            color: DiscoveryColors.warningDark,
            text: localizedClientLabel(context, widget.cargo.validationError!),
          ),
        ],
      ],
    );
  }

  Widget _buildCapacitySection(String scope, CargoCapacity capacity) {
    return Container(
      key: Key('cargo-capacity-$scope'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DiscoveryColors.neutral50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DiscoveryColors.neutral200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.uiRemainingItemCapacityOnThisTrip,
            style: TextStyle(
              color: DiscoveryColors.neutral600,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: CargoGroup.values.map((group) {
              final remaining = capacity.slots[group]?.remaining ?? 0;
              final available = remaining > 0;
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: available
                      ? DiscoveryColors.successLight
                      : DiscoveryColors.errorLight,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: available
                        ? DiscoveryColors.success.withValues(alpha: 0.3)
                        : DiscoveryColors.error.withValues(alpha: 0.3),
                  ),
                ),
                child: Text(
                  context.l10n.uiSpacesLeft(_groupLabel(group), remaining),
                  style: TextStyle(
                    color: available
                        ? DiscoveryColors.successDark
                        : DiscoveryColors.errorDark,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildRoutePointsSection(
    String scope,
    CargoRoutePoints points,
    bool locked,
  ) {
    final senderId =
        points.senders.any((p) => p.id == _currentDraft.senderPointId)
        ? _currentDraft.senderPointId
        : null;
    final receiverId =
        points.receivers.any((p) => p.id == _currentDraft.receiverPointId)
        ? _currentDraft.receiverPointId
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.uiItemDropOffCollectionPoints,
          style: TextStyle(
            color: DiscoveryColors.neutral900,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          key: Key('cargo-sender-point-$scope'),
          initialValue: senderId,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: context.l10n.uiItemDropOffPoint,
            filled: true,
            fillColor: DiscoveryColors.neutral50,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          dropdownColor: DiscoveryColors.surface,
          items: points.senders
              .map(
                (p) => DropdownMenuItem<int>(
                  value: p.id,
                  child: Text(
                    p.address.isNotEmpty ? '${p.name} (${p.address})' : p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: DiscoveryColors.neutral900,
                      fontSize: 13,
                    ),
                  ),
                ),
              )
              .toList(),
          onChanged: locked ? null : _selectSenderPoint,
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<int>(
          key: Key('cargo-receiver-point-$scope'),
          initialValue: receiverId,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: context.l10n.uiItemCollectionPoint,
            filled: true,
            fillColor: DiscoveryColors.neutral50,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          dropdownColor: DiscoveryColors.surface,
          items: points.receivers
              .map(
                (p) => DropdownMenuItem<int>(
                  value: p.id,
                  child: Text(
                    p.address.isNotEmpty ? '${p.name} (${p.address})' : p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: DiscoveryColors.neutral900,
                      fontSize: 13,
                    ),
                  ),
                ),
              )
              .toList(),
          onChanged: locked ? null : _selectReceiverPoint,
        ),
      ],
    );
  }

  Widget _buildCargoItemsSection(
    String scope,
    CargoOptions options,
    bool locked,
  ) {
    if (options.categories.isEmpty) {
      return _buildBanner(
        key: Key('cargo-empty-categories-$scope'),
        icon: Icons.warning_amber_rounded,
        color: DiscoveryColors.error,
        text: context.l10n.uiNoValidItemCategoriesAreAvailableForThis,
      );
    }

    final items = _currentDraft.items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              context.l10n.uiItems583419(items.length),
              style: const TextStyle(
                color: DiscoveryColors.neutral900,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (!locked && !_isEditingItem)
              OutlinedButton.icon(
                key: Key('cargo-add-item-btn-$scope'),
                onPressed: () => _openAddItem(options),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: Text(context.l10n.uiAddItem),
              ),
          ],
        ),
        if (items.isEmpty && !_isEditingItem) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: DiscoveryColors.neutral50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: DiscoveryColors.neutral200),
            ),
            child: Text(
              context.l10n.uiNoItemsAddedTapAddItemToEnter,
              style: TextStyle(
                color: DiscoveryColors.neutral600,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
        ],
        if (items.isNotEmpty) ...[
          const SizedBox(height: 8),
          ...List.generate(items.length, (index) {
            final item = items[index];
            final categoryName =
                options.categories
                    .where((c) => c.id == item.categoryId)
                    .map((c) => c.name)
                    .firstOrNull ??
                context.l10n.uiCategory(item.categoryId);
            return _buildCargoItemTile(
              scope: scope,
              index: index,
              item: item,
              categoryName: categoryName,
              options: options,
              locked: locked,
            );
          }),
        ],
        if (_isEditingItem && !locked) ...[
          const SizedBox(height: 12),
          _buildItemEditor(scope, options),
        ],
      ],
    );
  }

  Widget _buildCargoItemTile({
    required String scope,
    required int index,
    required CargoItemDraft item,
    required String categoryName,
    required CargoOptions options,
    required bool locked,
  }) {
    final hasDimensions =
        item.length != null && item.width != null && item.height != null;
    return Container(
      key: Key('cargo-item-$scope-$index'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DiscoveryColors.neutral50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DiscoveryColors.neutral200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item.name} × ${item.quantity}',
                      style: const TextStyle(
                        color: DiscoveryColors.neutral900,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _buildSmallTag(_kindLabel(item.kind)),
                        _buildSmallTag(categoryName),
                        _buildSmallTag(_serviceLabel(item.service)),
                      ],
                    ),
                  ],
                ),
              ),
              if (!locked)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: Key('cargo-edit-item-$scope-$index'),
                      onPressed: () => _openEditItem(index, item, options),
                      icon: const Icon(
                        Icons.edit_outlined,
                        size: 18,
                        color: DiscoveryColors.primary,
                      ),
                      tooltip: context.l10n.uiEditItem,
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(
                      key: Key('cargo-delete-item-$scope-$index'),
                      onPressed: () => _removeItem(index),
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 18,
                        color: DiscoveryColors.error,
                      ),
                      tooltip: context.l10n.uiRemoveItem,
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            item.isVehicle
                ? context.l10n.uiSpecifiedWeightKgVehicle(
                    _formatNumber(item.payloadWeight),
                  )
                : hasDimensions
                ? context.l10n.uiWeightKgDimensionsCmVolumetricKg(
                    _formatNumber(item.weight),
                    _formatNumber(item.length!),
                    _formatNumber(item.width!),
                    _formatNumber(item.height!),
                    _formatNumber(item.effectiveWeight),
                  )
                : context.l10n.uiWeightKg2d5bda(_formatNumber(item.weight)),
            style: const TextStyle(
              color: DiscoveryColors.neutral600,
              fontSize: 12,
            ),
          ),
          if (item.isVehicle &&
              (item.vehicleModel.isNotEmpty ||
                  item.licensePlate.isNotEmpty)) ...[
            const SizedBox(height: 3),
            Text(
              [
                if (item.vehicleModel.isNotEmpty)
                  context.l10n.uiVehicleModel(item.vehicleModel),
                if (item.licensePlate.isNotEmpty)
                  context.l10n.uiLicencePlate799484(item.licensePlate),
              ].join(' • '),
              style: const TextStyle(
                color: DiscoveryColors.neutral600,
                fontSize: 12,
              ),
            ),
          ],
          if (item.note.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              context.l10n.uiNotes(item.note),
              style: const TextStyle(
                color: DiscoveryColors.neutral600,
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSmallTag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: DiscoveryColors.surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: DiscoveryColors.neutral200),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: DiscoveryColors.neutral600,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildItemEditor(String scope, CargoOptions options) {
    final targetGroup = _computeTargetGroup();
    final matchingCategories = _matchingCategories(options);
    final selectedCatId = _resolvedCategoryId(options);
    final isVehicle =
        _kind == CargoKind.motorcycle || _kind == CargoKind.bicycle;

    return Container(
      key: Key('cargo-item-editor-$scope'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DiscoveryColors.neutral50,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: DiscoveryColors.primary.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _editingIndex != null
                ? context.l10n.uiEditItem7033d5(_editingIndex! + 1)
                : context.l10n.uiAddNewItem,
            style: const TextStyle(
              color: DiscoveryColors.neutral900,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            context.l10n.uiItemCategory,
            style: TextStyle(
              color: DiscoveryColors.neutral600,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: CargoKind.values.map((kind) {
              final selected = _kind == kind;
              return ChoiceChip(
                key: Key('cargo-kind-${kind.name}-$scope'),
                label: Text(_kindLabel(kind)),
                selected: selected,
                onSelected: (_) {
                  setState(() {
                    _kind = kind;
                    if (kind == CargoKind.motorcycle) {
                      _weightCtrl.text = '100';
                      _lengthCtrl.clear();
                      _widthCtrl.clear();
                      _heightCtrl.clear();
                    } else if (kind == CargoKind.bicycle) {
                      _weightCtrl.text = '15';
                      _lengthCtrl.clear();
                      _widthCtrl.clear();
                      _heightCtrl.clear();
                    } else if (_weightCtrl.text == '100' ||
                        _weightCtrl.text == '15') {
                      _weightCtrl.text = '5';
                    }
                    _selectedCategoryId = _resolvedCategoryId(options);
                    _editorError = null;
                  });
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          if (matchingCategories.isEmpty)
            _buildBanner(
              icon: Icons.warning_amber_rounded,
              color: DiscoveryColors.warningDark,
              text: context.l10n.uiNoItemCategoryForIsAvailableOnThis(
                _groupLabel(targetGroup),
              ),
            )
          else
            DropdownButtonFormField<int>(
              key: Key('cargo-category-dropdown-$scope'),
              initialValue: selectedCatId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: context.l10n.uiItemCategoryfbfebd(
                  _groupLabel(targetGroup),
                ),
                filled: true,
                fillColor: DiscoveryColors.surface,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              dropdownColor: DiscoveryColors.surface,
              items: matchingCategories
                  .map(
                    (c) => DropdownMenuItem<int>(
                      value: c.id,
                      child: Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (val) {
                setState(() {
                  _selectedCategoryId = val;
                  _editorError = null;
                });
              },
            ),
          const SizedBox(height: 10),
          TextField(
            key: Key('cargo-item-name-$scope'),
            controller: _nameCtrl,
            decoration: InputDecoration(
              labelText: context.l10n.uiItemName,
              hintText: isVehicle
                  ? context.l10n.uiEGHondaVisionMotorbikeSportsBicycle
                  : context.l10n.uiEGGiftBoxDocumentsSuitcase,
              filled: true,
              fillColor: DiscoveryColors.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onChanged: (_) {
              if (_editorError != null) {
                setState(() => _editorError = null);
              }
            },
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1);
              final stack = constraints.maxWidth < 300 || textScale > 1.3;
              final qtyField = TextField(
                key: Key('cargo-item-quantity-$scope'),
                controller: _quantityCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: context.l10n.uiQuantity,
                  filled: true,
                  fillColor: DiscoveryColors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onChanged: (_) => setState(() => _editorError = null),
              );
              final weightField = TextField(
                key: Key('cargo-item-weight-$scope'),
                controller: _weightCtrl,
                enabled: !isVehicle,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: isVehicle
                      ? context.l10n.uiFixedWeightKg
                      : context.l10n.uiWeightKg40,
                  filled: true,
                  fillColor: DiscoveryColors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onChanged: (_) {
                  setState(() {
                    _selectedCategoryId = _resolvedCategoryId(options);
                    _editorError = null;
                  });
                },
              );
              if (stack) {
                return Column(
                  children: [qtyField, const SizedBox(height: 8), weightField],
                );
              }
              return Row(
                children: [
                  Expanded(child: qtyField),
                  const SizedBox(width: 10),
                  Expanded(child: weightField),
                ],
              );
            },
          ),
          if (!isVehicle) ...[
            const SizedBox(height: 10),
            Text(
              context.l10n.uiOptionalDimensionsCmMaximum1508080Cm,
              style: TextStyle(
                color: DiscoveryColors.neutral600,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(1);
                final stack = constraints.maxWidth < 340 || textScale > 1.3;
                final lField = TextField(
                  key: Key('cargo-item-length-$scope'),
                  controller: _lengthCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.l10n.uiLength150,
                    filled: true,
                    fillColor: DiscoveryColors.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onChanged: (_) {
                    setState(() {
                      _selectedCategoryId = _resolvedCategoryId(options);
                      _editorError = null;
                    });
                  },
                );
                final wField = TextField(
                  key: Key('cargo-item-width-$scope'),
                  controller: _widthCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.l10n.uiWidth80,
                    filled: true,
                    fillColor: DiscoveryColors.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onChanged: (_) {
                    setState(() {
                      _selectedCategoryId = _resolvedCategoryId(options);
                      _editorError = null;
                    });
                  },
                );
                final hField = TextField(
                  key: Key('cargo-item-height-$scope'),
                  controller: _heightCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.l10n.uiHeight80,
                    filled: true,
                    fillColor: DiscoveryColors.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onChanged: (_) {
                    setState(() {
                      _selectedCategoryId = _resolvedCategoryId(options);
                      _editorError = null;
                    });
                  },
                );
                if (stack) {
                  return Column(
                    children: [
                      lField,
                      const SizedBox(height: 8),
                      wField,
                      const SizedBox(height: 8),
                      hField,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: lField),
                    const SizedBox(width: 8),
                    Expanded(child: wField),
                    const SizedBox(width: 8),
                    Expanded(child: hField),
                  ],
                );
              },
            ),
            if (_validateDimensionInputs() != null) ...[
              const SizedBox(height: 4),
              Text(
                _validateDimensionInputs()!,
                key: Key('cargo-dimension-error-$scope'),
                style: const TextStyle(
                  color: DiscoveryColors.error,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
          if (isVehicle) ...[
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(1);
                final stack = constraints.maxWidth < 300 || textScale > 1.3;
                final modelField = TextField(
                  key: Key('cargo-item-vehicle-model-$scope'),
                  controller: _vehicleModelCtrl,
                  decoration: InputDecoration(
                    labelText: context.l10n.uiVehicleModelType,
                    filled: true,
                    fillColor: DiscoveryColors.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                );
                final plateField = TextField(
                  key: Key('cargo-item-license-plate-$scope'),
                  controller: _licensePlateCtrl,
                  decoration: InputDecoration(
                    labelText: context.l10n.uiLicencePlate,
                    filled: true,
                    fillColor: DiscoveryColors.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                );
                if (stack) {
                  return Column(
                    children: [
                      modelField,
                      const SizedBox(height: 8),
                      plateField,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: modelField),
                    const SizedBox(width: 10),
                    Expanded(child: plateField),
                  ],
                );
              },
            ),
          ],
          const SizedBox(height: 10),
          Text(
            context.l10n.uiHandlingService,
            style: TextStyle(
              color: DiscoveryColors.neutral600,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: CargoService.values.map((srv) {
              return ChoiceChip(
                key: Key('cargo-service-${srv.name}-$scope'),
                label: Text(_serviceLabel(srv)),
                selected: _service == srv,
                onSelected: (_) => setState(() => _service = srv),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          TextField(
            key: Key('cargo-item-note-$scope'),
            controller: _noteCtrl,
            decoration: InputDecoration(
              labelText: context.l10n.uiItemNotesOptional,
              filled: true,
              fillColor: DiscoveryColors.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          if (_editorError != null) ...[
            const SizedBox(height: 10),
            _buildBanner(
              key: Key('cargo-editor-error-$scope'),
              icon: Icons.error_outline_rounded,
              color: DiscoveryColors.error,
              text: _editorError!,
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              TextButton(
                key: Key('cargo-cancel-item-btn-$scope'),
                onPressed: _cancelEditor,
                child: Text(context.l10n.uiCancel),
              ),
              ElevatedButton.icon(
                key: Key('cargo-save-item-btn-$scope'),
                onPressed: () => _saveItem(options),
                style: ElevatedButton.styleFrom(
                  backgroundColor: DiscoveryColors.primary,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.check_rounded, size: 16),
                label: Text(
                  _editingIndex != null
                      ? context.l10n.uiUpdateItem
                      : context.l10n.uiSaveItem,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBanner({
    Key? key,
    required IconData icon,
    required Color color,
    required String text,
  }) {
    return Container(
      key: key,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: DiscoveryColors.neutral900,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Reusable summary box for displaying either pre-order cargo draft info
/// or post-order verified server cargo info (`BookingModel.shippingFee`,
/// `BookingModel.shipment?.code`, `BookingModel.cargoItems`).
class BookingCargoSummaryBox extends StatelessWidget {
  final BookingFlowState? state;
  final BookingModel? booking;
  final String scopeKey;
  final String title;

  const BookingCargoSummaryBox({
    super.key,
    this.state,
    this.booking,
    this.scopeKey = 'oneway',
    this.title = 'Thông tin gửi hàng kèm vé',
  });

  static bool hasCargo({BookingFlowState? state, BookingModel? booking}) {
    final resolvedBooking = booking ?? state?.checkoutBooking;
    if (state?.cargo.enabled == true) return true;
    if (resolvedBooking == null) return false;
    return resolvedBooking.shipment != null ||
        resolvedBooking.cargoItems.isNotEmpty ||
        (resolvedBooking.shippingFee != null &&
            resolvedBooking.shippingFee! > 0);
  }

  @override
  Widget build(BuildContext context) {
    final resolvedBooking = booking ?? state?.checkoutBooking;
    final cargoState = state?.cargo;

    if (!hasCargo(state: state, booking: booking)) {
      return const SizedBox.shrink();
    }

    final shipmentCode = resolvedBooking?.shipment?.code.trim() ?? '';
    final shippingFee =
        resolvedBooking?.shippingFee ?? resolvedBooking?.shipment?.shippingFee;
    final confirmedItems = resolvedBooking?.cargoItems ?? const [];
    final draftItems = cargoState?.draft?.items ?? const [];

    String? senderName;
    String? receiverName;
    final points = cargoState?.options?.points;
    if (points != null && cargoState?.draft != null) {
      senderName = points.senders
          .where((p) => p.id == cargoState!.draft!.senderPointId)
          .map((p) => p.name)
          .firstOrNull;
      receiverName = points.receivers
          .where((p) => p.id == cargoState!.draft!.receiverPointId)
          .map((p) => p.name)
          .firstOrNull;
    }

    return Container(
      key: Key('cargo-summary-box-$scopeKey'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DiscoveryColors.neutral50,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: DiscoveryColors.primary.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.local_shipping_outlined,
                size: 18,
                color: DiscoveryColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  localizedClientLabel(context, title),
                  style: const TextStyle(
                    color: DiscoveryColors.neutral900,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (shipmentCode.isNotEmpty) ...[
            _buildRow(
              context.l10n.uiShipmentCode,
              shipmentCode,
              valueColor: DiscoveryColors.secondary,
              bold: true,
            ),
            const SizedBox(height: 4),
          ],
          _buildRow(
            cargoSettlementLabel(
              resolvedBooking?.cargoPayment ?? CargoSettlement.atStation,
            ),
            shippingFee != null
                ? CurrencyFormatter.format(shippingFee)
                : context.l10n.uiItemFeesArePaidSeparatelyAtTheStation,
            valueColor: shippingFee != null
                ? DiscoveryColors.neutral900
                : DiscoveryColors.warningDark,
            bold: shippingFee != null,
          ),
          Text(
            cargoSettlementDescription(
              resolvedBooking?.cargoPayment ?? CargoSettlement.atStation,
            ),
          ),
          if (senderName != null && receiverName != null) ...[
            const SizedBox(height: 4),
            _buildRow(
              context.l10n.uiShippingRoute,
              '$senderName → $receiverName',
            ),
          ],
          if (confirmedItems.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              context.l10n.uiConfirmedItems,
              style: TextStyle(
                color: DiscoveryColors.neutral600,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            ...confirmedItems.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '• ${item.name} × ${item.quantity}',
                  style: const TextStyle(
                    color: DiscoveryColors.neutral900,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ] else if (draftItems.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              context.l10n.uiRegisteredItems,
              style: TextStyle(
                color: DiscoveryColors.neutral600,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            ...draftItems.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '• ${item.name} × ${item.quantity}',
                  style: const TextStyle(
                    color: DiscoveryColors.neutral900,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRow(
    String label,
    String value, {
    Color valueColor = DiscoveryColors.neutral900,
    bool bold = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: const TextStyle(
              color: DiscoveryColors.neutral600,
              fontSize: 12,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 3,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: valueColor,
              fontSize: 12,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
