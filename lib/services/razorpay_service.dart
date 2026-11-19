import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:sheetal_icecream/services/supabase_service.dart';

class RazorpayCheckoutResult {
  const RazorpayCheckoutResult._({
    required this.success,
    this.paymentId,
    this.orderId,
    this.signature,
    this.errorMessage,
  });

  factory RazorpayCheckoutResult.ok({
    required String paymentId,
    required String orderId,
    required String signature,
  }) =>
      RazorpayCheckoutResult._(
        success: true,
        paymentId: paymentId,
        orderId: orderId,
        signature: signature,
      );

  factory RazorpayCheckoutResult.fail(String message) =>
      RazorpayCheckoutResult._(success: false, errorMessage: message);

  final bool success;
  final String? paymentId;
  final String? orderId;
  final String? signature;
  final String? errorMessage;
}

/// Opens Razorpay checkout. Key ID comes from Edge Function — never from app code.
class RazorpayService {
  RazorpayService._();
  static final RazorpayService instance = RazorpayService._();

  /// Full Blinkit-style prepaid: create Razorpay order → pay → verify on server.
  Future<RazorpayCheckoutResult> payForOrder({
    required String sheetalOrderId,
    required String customerName,
    required String customerPhone,
  }) async {
    final session = await SupabaseService.instance.createRazorpaySession(
      orderId: sheetalOrderId,
    );

    final checkout = await _openCheckout(
      keyId: session.keyId,
      razorpayOrderId: session.razorpayOrderId,
      amountPaise: session.amountPaise,
      name: session.name,
      description: session.description,
      customerName: customerName,
      customerPhone: customerPhone,
    );

    if (!checkout.success) {
      // Android often shows "Something went wrong" even after UPI success.
      // Reconcile with Razorpay before cancelling the Sheetal order.
      final recovered = await SupabaseService.instance.verifyRazorpayPayment(
        orderId: sheetalOrderId,
        success: false,
        razorpayOrderId: session.razorpayOrderId,
        failReason: checkout.errorMessage ?? 'payment_cancelled',
        reconcile: true,
      );
      if (recovered) {
        return RazorpayCheckoutResult.ok(
          paymentId: 'reconciled',
          orderId: session.razorpayOrderId,
          signature: '',
        );
      }
      return checkout;
    }

    final verified = await SupabaseService.instance.verifyRazorpayPayment(
      orderId: sheetalOrderId,
      success: true,
      razorpayOrderId: checkout.orderId ?? session.razorpayOrderId,
      razorpayPaymentId: checkout.paymentId ?? '',
      razorpaySignature: checkout.signature ?? '',
    );

    if (!verified) {
      // Last chance: ask server to pull capture status from Razorpay.
      final recovered = await SupabaseService.instance.verifyRazorpayPayment(
        orderId: sheetalOrderId,
        success: false,
        razorpayOrderId: session.razorpayOrderId,
        razorpayPaymentId: checkout.paymentId,
        failReason: 'client_verify_failed',
        reconcile: true,
      );
      if (recovered) {
        return RazorpayCheckoutResult.ok(
          paymentId: checkout.paymentId ?? 'reconciled',
          orderId: session.razorpayOrderId,
          signature: checkout.signature ?? '',
        );
      }
      return RazorpayCheckoutResult.fail(
        'Payment received but confirmation failed. '
        'If money was deducted, it will reflect on the order shortly.',
      );
    }
    return checkout;
  }

  Future<RazorpayCheckoutResult> _openCheckout({
    required String keyId,
    required String razorpayOrderId,
    required int amountPaise,
    required String name,
    required String description,
    required String customerName,
    required String customerPhone,
  }) async {
    final razorpay = Razorpay();
    final completer = Completer<RazorpayCheckoutResult>();

    void finish(RazorpayCheckoutResult result) {
      if (!completer.isCompleted) completer.complete(result);
    }

    void onSuccess(PaymentSuccessResponse response) {
      debugPrint(
        '[Razorpay] success paymentId=${response.paymentId} '
        'orderId=${response.orderId}',
      );
      finish(
        RazorpayCheckoutResult.ok(
          paymentId: response.paymentId ?? '',
          orderId: response.orderId ?? razorpayOrderId,
          signature: response.signature ?? '',
        ),
      );
    }

    void onError(PaymentFailureResponse response) {
      debugPrint(
        '[Razorpay] error code=${response.code} message=${response.message}',
      );
      finish(
        RazorpayCheckoutResult.fail(
          response.message?.toString() ??
              'Payment failed (${response.code ?? 'error'})',
        ),
      );
    }

    void onExternalWallet(ExternalWalletResponse response) {
      debugPrint('[Razorpay] external wallet: ${response.walletName}');
    }

    razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, onSuccess);
    razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, onError);
    razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, onExternalWallet);

    // Razorpay Android expects 10-digit contact without +91.
    final digits = customerPhone.replaceAll(RegExp(r'\D'), '');
    final contact = digits.length > 10 ? digits.substring(digits.length - 10) : digits;

    try {
      razorpay.open({
        'key': keyId,
        'amount': amountPaise,
        'currency': 'INR',
        'name': name,
        'description': description,
        'order_id': razorpayOrderId,
        'prefill': {
          'name': customerName,
          'contact': contact,
        },
        'theme': {'color': '#DA3A7B'},
        // Disable SDK retry dialog noise; we reconcile server-side instead.
        'retry': {'enabled': false, 'max_count': 0},
      });
    } catch (e) {
      razorpay.clear();
      return RazorpayCheckoutResult.fail(e.toString());
    }

    try {
      final result = await completer.future.timeout(
        const Duration(minutes: 15),
        onTimeout: () => RazorpayCheckoutResult.fail('Payment timed out'),
      );
      return result;
    } finally {
      // Delay clear so late Android callbacks are not dropped mid-frame.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      razorpay.clear();
    }
  }
}
