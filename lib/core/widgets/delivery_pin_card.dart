import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sheetal_icecream/core/theme/app_colors.dart';

/// Shows the customer's 4-digit delivery PIN (share with the delivery partner
/// at handover). Used on Profile and Order tracking.
class DeliveryPinCard extends StatelessWidget {
  const DeliveryPinCard({
    super.key,
    required this.pin,
    this.compact = false,
  });

  final String pin;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final digits = pin.split('');
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 12 : 16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4F9),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.borderPink),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.lock_outline_rounded,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Your delivery PIN',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.deepInk,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'Share only with the delivery partner at handover',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.softMuted,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: pin));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Delivery PIN copied')),
              );
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final d in digits)
                  Container(
                    width: 28,
                    height: 36,
                    margin: const EdgeInsets.only(left: 4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.primary),
                    ),
                    child: Text(
                      d,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Prominent banner shown right after an order is placed.
class DeliveryPinBanner extends StatelessWidget {
  const DeliveryPinBanner({super.key, required this.pin, this.onDismiss});

  final String pin;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primary,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          children: [
            const Icon(Icons.verified_user_rounded,
                color: Colors.white, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Order placed! Your delivery PIN is $pin — '
                'tell it to the delivery partner.',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                ),
              ),
            ),
            if (onDismiss != null)
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: onDismiss,
                icon: const Icon(Icons.close_rounded,
                    color: Colors.white, size: 18),
              ),
          ],
        ),
      ),
    );
  }
}
