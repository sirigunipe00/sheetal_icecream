import 'package:flutter/foundation.dart';

/// True for transient TLS / socket failures common on Android cold start.
bool isTransientNetworkError(Object error) {
  final errStr = error.toString();
  return errStr.contains('HandshakeException') ||
      errStr.contains('SocketException') ||
      errStr.contains('Connection terminated') ||
      errStr.contains('Connection closed') ||
      errStr.contains('Connection reset') ||
      errStr.contains('ClientException') ||
      errStr.contains('HttpException') ||
      errStr.contains('Failed host lookup') ||
      errStr.contains('Network is unreachable') ||
      errStr.contains('Timed out') ||
      errStr.contains('TimeoutException') ||
      errStr.contains('AuthRetryableFetchException') ||
      errStr.contains('Connection prematurely closed');
}

/// Retries [action] with exponential backoff on transient network errors.
Future<T> withSupabaseRetry<T>(
  Future<T> Function() action, {
  int maxAttempts = 5,
  String label = 'Supabase',
}) async {
  var attempts = 0;
  while (true) {
    try {
      attempts++;
      return await action();
    } catch (e) {
      final retryable = isTransientNetworkError(e);
      if (attempts >= maxAttempts || !retryable) {
        rethrow;
      }
      // 600ms, 1.2s, 2.4s, 4.8s — TLS handshake drops need breathing room.
      final delayMs = (600 * (1 << (attempts - 1))).clamp(600, 5000);
      debugPrint(
        '[$label Retry] Network drop ($e). '
        'Retrying attempt $attempts in ${delayMs}ms...',
      );
      await Future<void>.delayed(Duration(milliseconds: delayMs));
    }
  }
}
