import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vexgo_app/core/constants/app_dimensions.dart';
import 'package:vexgo_app/core/design/discovery_theme.dart';
import 'package:vexgo_app/core/localization/locale_controller.dart';
import 'package:vexgo_app/core/network/api_client.dart';
import 'package:vexgo_app/core/network/vietqr_config.dart';
import 'package:vexgo_app/core/utils/currency_formatter.dart';
import 'package:vexgo_app/data/datasources/remote/payment_remote_data_source.dart';
import 'package:vexgo_app/data/models/booking_model.dart';
import 'package:vexgo_app/data/models/payment_transaction_model.dart';
import 'package:vexgo_app/data/models/ticket_model.dart';
import 'package:vexgo_app/data/repositories/booking_repository.dart';

class UnpaidTicketPaymentSheet extends StatefulWidget {
  final TicketModel ticket;
  final BookingRepository bookingRepository;

  const UnpaidTicketPaymentSheet({
    super.key,
    required this.ticket,
    required this.bookingRepository,
  });

  static Future<bool?> show(
    BuildContext context,
    TicketModel ticket,
    BookingRepository bookingRepository,
  ) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => UnpaidTicketPaymentSheet(
        ticket: ticket,
        bookingRepository: bookingRepository,
      ),
    );
  }

  @override
  State<UnpaidTicketPaymentSheet> createState() =>
      _UnpaidTicketPaymentSheetState();
}

class _UnpaidTicketPaymentSheetState extends State<UnpaidTicketPaymentSheet> {
  final PaymentRemoteDataSource _payments =
      PaymentRemoteDataSourceImpl(client: ApiClient());

  bool _loading = true;
  bool _checking = false;
  String? _error;
  BookingModel? _booking;
  PaymentTransactionModel? _payment;
  Timer? _timer;
  Duration _remaining = Duration.zero;

  @override
  void initState() {
    super.initState();
    _initPayment();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  DateTime? get _deadline =>
      _booking?.expiresAt ??
      _booking?.createdAt?.add(const Duration(minutes: 10)) ??
      widget.ticket.effectivePaymentExpiresAt;

  void _startTimer() {
    _timer?.cancel();
    _updateRemaining();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _updateRemaining();
    });
  }

  void _updateRemaining() {
    final dl = _deadline;
    if (dl == null) return;
    final diff = dl.difference(DateTime.now());
    setState(() {
      _remaining = diff.isNegative ? Duration.zero : diff;
    });
    if (_remaining == Duration.zero) {
      _timer?.cancel();
    }
  }

  Future<void> _initPayment() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final booking = await widget.bookingRepository.getBookingById(
        widget.ticket.bookingId,
      );
      if (!mounted) return;
      if (booking == null) {
        setState(() {
          _loading = false;
          _error = context.l10n.uiUnableToLoadTicketDetails;
        });
        return;
      }
      if (booking.status == BookingStatus.paid) {
        Navigator.of(context).pop(true);
        return;
      }
      if (booking.status == BookingStatus.cancelled) {
        setState(() {
          _booking = booking;
          _loading = false;
          _error = context.l10n.uiHoldTimeExpiredRefreshing;
        });
        return;
      }
      final payment = await _payments.createPayment(
        bookingId: booking.bookingId,
        provider: 'SEPAY',
      );
      if (!mounted) return;
      setState(() {
        _booking = booking;
        _payment = payment;
        _loading = false;
      });
      _startTimer();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _checkPaymentStatus() async {
    if (_checking || _booking == null) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      if (_payment != null) {
        final tx = await _payments.getPaymentStatus(_payment!.paymentId);
        if (!mounted) return;
        if (tx.isSuccess) {
          Navigator.of(context).pop(true);
          return;
        }
      }
      final freshBooking = await widget.bookingRepository.getBookingById(
        _booking!.bookingId,
      );
      if (!mounted) return;
      if (freshBooking?.status == BookingStatus.paid) {
        Navigator.of(context).pop(true);
        return;
      }
      if (freshBooking?.status == BookingStatus.cancelled) {
        Navigator.of(context).pop(false);
        return;
      }
      setState(() {
        _checking = false;
        _error = context.l10n.uiPaymentNotConfirmedYet;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _error = context.l10n.uiPaymentNotConfirmedYet;
      });
    }
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _copy(String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${context.l10n.uiCopied}: $value'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = VietQrConfig.account;
    final amount = _booking?.totalAmount ?? widget.ticket.finalAmount;
    final transferCode =
        (_booking?.comboCode?.trim().isNotEmpty == true
                ? _booking!.comboCode
                : null) ??
            (_booking?.orderCode?.trim().isNotEmpty == true
                ? _booking!.orderCode
                : null) ??
            _booking?.bookingCode ??
            widget.ticket.bookingCode ??
            widget.ticket.ticketCode;
    final qrUrl = account.imageUrl(amount, transferCode);

    return Container(
      decoration: const BoxDecoration(
        color: DiscoveryColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(
        AppDimensions.base,
        AppDimensions.base,
        AppDimensions.base,
        MediaQuery.of(context).viewInsets.bottom + AppDimensions.base,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.uiVietqrTransferDetails,
                      style: DiscoveryTextStyles.titleMedium.copyWith(
                        fontWeight: FontWeight.w800,
                        color: DiscoveryColors.neutral900,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(
                    child: CircularProgressIndicator(
                      color: DiscoveryColors.primary,
                    ),
                  ),
                )
              else if (_booking == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    _error ?? context.l10n.uiUnableToLoadTicketDetails,
                    style: DiscoveryTextStyles.bodyMedium.copyWith(
                      color: DiscoveryColors.errorDark,
                    ),
                    textAlign: TextAlign.center,
                  ),
                )
              else ...[
                if (_deadline != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: _remaining == Duration.zero
                          ? DiscoveryColors.errorLight
                          : DiscoveryColors.warningLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.timer_outlined,
                          size: 18,
                          color: _remaining == Duration.zero
                              ? DiscoveryColors.errorDark
                              : DiscoveryColors.warningDark,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _remaining == Duration.zero
                                ? context.l10n.uiHoldTimeExpiredRefreshing
                                : context.l10n.uiRemainingHoldTime(
                                    _formatDuration(_remaining),
                                  ),
                            style: DiscoveryTextStyles.bodySmall.copyWith(
                              fontWeight: FontWeight.w700,
                              color: _remaining == Duration.zero
                                  ? DiscoveryColors.errorDark
                                  : DiscoveryColors.warningDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Text(
                  CurrencyFormatter.format(amount),
                  textAlign: TextAlign.center,
                  style: DiscoveryTextStyles.h3.copyWith(
                    color: DiscoveryColors.secondary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                if (qrUrl != null)
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.network(
                        qrUrl,
                        width: 210,
                        height: 210,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const SizedBox(
                          height: 120,
                          child: Center(
                            child: Icon(Icons.qr_code_2_rounded, size: 64),
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: DiscoveryColors.errorLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      context.l10n.uiTheVietqrReceivingAccountIsNotConfiguredContact,
                      style: DiscoveryTextStyles.bodySmall.copyWith(
                        color: DiscoveryColors.errorDark,
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                _CopyInfoRow(
                  label: context.l10n.uiBank,
                  value: account.bankId,
                  onCopy: () => _copy(account.bankId),
                ),
                _CopyInfoRow(
                  label: context.l10n.uiAccountNumber,
                  value: account.accountNumber,
                  onCopy: () => _copy(account.accountNumber),
                ),
                _CopyInfoRow(
                  label: context.l10n.uiAccountHolder,
                  value: account.accountName,
                  onCopy: () => _copy(account.accountName),
                ),
                _CopyInfoRow(
                  label: context.l10n.uiCopyTransferReference,
                  value: transferCode,
                  onCopy: () => _copy(transferCode),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: DiscoveryTextStyles.caption.copyWith(
                      color: DiscoveryColors.errorDark,
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: _checking ? null : _checkPaymentStatus,
                  style: FilledButton.styleFrom(
                    backgroundColor: DiscoveryColors.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _checking
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(context.l10n.uiCheckPayment),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CopyInfoRow extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onCopy;

  const _CopyInfoRow({
    required this.label,
    required this.value,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: DiscoveryTextStyles.caption.copyWith(
                    color: DiscoveryColors.neutral500,
                  ),
                ),
                Text(
                  value,
                  style: DiscoveryTextStyles.bodySmall.copyWith(
                    fontWeight: FontWeight.w700,
                    color: DiscoveryColors.neutral900,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.copy_rounded, size: 18),
            onPressed: onCopy,
          ),
        ],
      ),
    );
  }
}
