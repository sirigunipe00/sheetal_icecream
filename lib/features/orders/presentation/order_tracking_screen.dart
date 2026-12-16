import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geocoding/geocoding.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sheetal_icecream/core/theme/app_colors.dart';
import 'package:sheetal_icecream/core/widgets/delivery_pin_card.dart';
import 'package:sheetal_icecream/core/widgets/ice_cream_loader.dart';
import 'package:sheetal_icecream/data/models/order.dart';
import 'package:sheetal_icecream/features/orders/presentation/invoice_screen.dart';
import 'package:sheetal_icecream/services/route_service.dart';
import 'package:sheetal_icecream/services/supabase_service.dart';

/// Blinkit-style live tracking: moving partner marker, route line, distance + ETA.
class OrderTrackingScreen extends StatefulWidget {
  const OrderTrackingScreen({super.key, required this.order});

  final CustomerOrder order;

  @override
  State<OrderTrackingScreen> createState() => _OrderTrackingScreenState();
}

class _OrderTrackingScreenState extends State<OrderTrackingScreen>
    with SingleTickerProviderStateMixin {
  late CustomerOrder _order;
  final MapController _mapController = MapController();
  final Distance _geo = const Distance();

  LatLng? _driverPoint;
  LatLng? _animFrom;
  LatLng? _animTo;
  LatLng? _destinationOverride;
  String? _driverName;
  String? _driverPhone;
  double _bearing = 0;
  bool _loadingDriver = false;
  String? _deliveryPin;
  bool _pinBannerDismissed = false;
  bool _cancelling = false;
  bool _mapReady = false;
  bool _followDriver = true;
  bool _userMovedMap = false;
  String _partnerPhase = 'searching';
  int _secondsRemaining = CustomerOrder.partnerCancelAfterSeconds;
  DateTime? _countdownDeadline;
  bool _countdownStarted = false;

  bool get _isWaitingForStoreAcceptance =>
      _order.isWaitingForPartner &&
      _order.storeStatus.toLowerCase() != 'accepted';

  final List<LatLng> _trail = [];
  List<LatLng> _routePoints = const [];
  RouteResult? _roadRoute;
  DateTime? _lastRouteAt;
  LatLng? _lastRouteFrom;

  RealtimeChannel? _orderChannel;
  RealtimeChannel? _driverChannel;
  Timer? _pollTimer;
  Timer? _countdownTimer;
  late final AnimationController _moveAnim;

  /// City scooter average used only as fallback when road routing fails.
  static const _avgSpeedKmh = 22.0;

  /// Somajiguda / Hyderabad fallback when order has no delivery_lat.
  static const _defaultCenter = LatLng(17.4239, 78.4583);

  @override
  void initState() {
    super.initState();
    _order = widget.order;
    _moveAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..addListener(_onMoveTick);
    _bootstrap();
    unawaited(_loadDeliveryPin());
  }

  Future<void> _loadDeliveryPin() async {
    final pin = await SupabaseService.instance.ensureDeliveryPin();
    if (!mounted || pin == null || pin.isEmpty) return;
    setState(() => _deliveryPin = pin);
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _countdownTimer?.cancel();
    _moveAnim.dispose();
    final client = SupabaseGate.ready ? Supabase.instance.client : null;
    if (client != null) {
      if (_orderChannel != null) client.removeChannel(_orderChannel!);
      if (_driverChannel != null) client.removeChannel(_driverChannel!);
    }
    super.dispose();
  }

  Future<void> _bootstrap() async {
    await _refreshOrder();
    // Re-anchor countdown AFTER the fresh order row is loaded so reopen
    // continues from partner_deadline_at / created_at (not a fresh 5:00).
    _startCountdown();
    await _resolveDestination();
    _watchOrder();
    _startPolling();
    await _runPartnerSearch();
    await _refreshDriver();
    if (_order.hasDriver) {
      _watchDriver(_order.driverId!);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fitRoute();
    });
  }

  Future<void> _cancelOrder() async {
    if (_cancelling || !_order.canCancelBeforePickup) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel order?'),
        content: const Text(
          'You can cancel only before the partner picks up your order. '
          'If you paid online, a full refund is sent back to your original '
          'payment method automatically. Cancelled orders cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep order'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            child: const Text('Cancel order'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _cancelling = true);
    try {
      final updated = await SupabaseService.instance.cancelCustomerOrder(
        _order.id,
      );
      if (!mounted) return;
      setState(() {
        _order = updated;
        _partnerPhase = 'cancelled';
        _cancelling = false;
      });
      _pollTimer?.cancel();
      _countdownTimer?.cancel();
      final refundNote = updated.needsOrHasRefund
          ? (updated.isRefunded
              ? ' Refund completed to your original payment method.'
              : ' Refund started to your original payment method.')
          : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Order cancelled.$refundNote')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _cancelling = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toString().replaceFirst('Exception: ', ''),
          ),
        ),
      );
    }
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    if (!_isWaitingForStoreAcceptance) return;

    // Always anchor to the order's fixed deadline (partner_deadline_at, or
    // created_at + 5 min). Never invent DateTime.now()+5min — that resets to
    // 5:00 every time the screen is reopened.
    _countdownDeadline = _order.partnerDeadline;
    final remaining = _order.partnerSecondsRemaining
        .clamp(0, CustomerOrder.partnerCancelAfterSeconds);
    if (!_countdownStarted || remaining < _secondsRemaining) {
      _secondsRemaining = remaining;
    }
    _countdownStarted = true;

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (!_isWaitingForStoreAcceptance) {
        _countdownTimer?.cancel();
        return;
      }
      final fromDeadline = (_countdownDeadline ?? _order.partnerDeadline)
          .difference(DateTime.now())
          .inSeconds
          .clamp(0, CustomerOrder.partnerCancelAfterSeconds);
      // Strictly monotonic: never jump back up once countdown has started.
      final nextSeconds =
          fromDeadline < _secondsRemaining ? fromDeadline : _secondsRemaining;
      if (nextSeconds == _secondsRemaining &&
          _partnerPhase == _order.partnerSearchPhase) {
        if (_secondsRemaining <= 0) _runPartnerSearch();
        return;
      }
      setState(() {
        _secondsRemaining = nextSeconds;
        _partnerPhase = _order.partnerSearchPhase;
      });
      if (_secondsRemaining <= 0) {
        _runPartnerSearch();
      }
    });
  }

  Future<void> _resolveDestination() async {
    // Always geocode the order placement address so the map pin / route end
    // at the selected delivery address — not a stale device-GPS coordinate
    // that may have been saved at checkout by mistake.
    final address = _order.addressText.trim();
    if (address.isNotEmpty) {
      try {
        final places = await Geocoding().locationFromAddress(address);
        if (places.isNotEmpty && mounted) {
          final p = places.first;
          setState(() {
            _destinationOverride = LatLng(p.latitude, p.longitude);
            _order = _order.copyWith(
              deliveryLat: p.latitude,
              deliveryLng: p.longitude,
            );
          });
          _fitRoute();
          unawaited(_refreshRoadRoute(force: true));
          return;
        }
      } catch (e) {
        debugPrint('[Track] geocode failed: $e');
      }
    }
    if (_order.deliveryLat != null && _order.deliveryLng != null) {
      if (!mounted) return;
      setState(() {
        _destinationOverride = LatLng(
          _order.deliveryLat!,
          _order.deliveryLng!,
        );
      });
      _fitRoute();
      unawaited(_refreshRoadRoute(force: true));
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    // Fast poll while partner is assigned / out for delivery so the pin moves.
    final trackingLive = _order.hasDriver ||
        _order.status.toLowerCase() == 'out_for_delivery' ||
        _order.status.toLowerCase() == 'preparing';
    final interval = trackingLive
        ? const Duration(milliseconds: 1500)
        : const Duration(seconds: 3);
    _pollTimer = Timer.periodic(interval, (_) async {
      if (!mounted) return;
      await _refreshOrder(silent: true);
      if (_order.isWaitingForPartner) {
        await _runPartnerSearch();
      } else if (_order.hasDriver ||
          _order.status.toLowerCase() == 'out_for_delivery' ||
          _order.status.toLowerCase() == 'preparing') {
        await _refreshDriver();
      }
    });
  }

  Future<void> _runPartnerSearch() async {
    if (!_order.isWaitingForPartner && _order.status.toLowerCase() != 'placed') {
      return;
    }
    if (_order.hasDriver) return;

    final result =
        await SupabaseService.instance.processPartnerSearch(_order.id);
    if (!mounted) return;

    setState(() {
      _partnerPhase = result.phase;
      // Never allow server poll to jump the countdown back up (e.g. back to 5:00).
      if (result.secondsRemaining != null &&
          result.secondsRemaining! < _secondsRemaining) {
        _secondsRemaining = result.secondsRemaining!.clamp(
          0,
          CustomerOrder.partnerCancelAfterSeconds,
        );
        _countdownDeadline = DateTime.now().add(
          Duration(seconds: _secondsRemaining),
        );
      }
    });

    if (result.phase == 'cancelled' || result.status == 'cancelled') {
      await _refreshOrder(silent: true);
      // Auto-cancel paths also need refund if payment was captured.
      try {
        final refunded =
            await SupabaseService.instance.requestOrderRefund(_order.id);
        if (mounted) {
          setState(() => _order = refunded);
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _order = _order.copyWith(
              status: 'cancelled',
              cancelReason: result.cancelReason ?? 'no_driver_available',
            );
          });
        }
      }
      if (!mounted) return;
      setState(() => _partnerPhase = 'cancelled');
      _pollTimer?.cancel();
      _countdownTimer?.cancel();
      return;
    }

    if (result.phase == 'assigned') {
      await _refreshOrder(silent: true);
      if (_order.hasDriver) {
        await _refreshDriver();
        _watchDriver(_order.driverId!);
        _fitRoute();
      }
    }
  }

  void _watchOrder() {
    if (!SupabaseGate.ready || _order.id.isEmpty) return;
    _orderChannel = Supabase.instance.client
        .channel('track-order-${_order.id}')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'orders',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: _order.id,
          ),
          callback: (payload) async {
            final prevDriver = _order.driverId;
            final row = payload.newRecord;
            // Apply mirrored GPS from the realtime order payload immediately.
            final lat = row['driver_lat'];
            final lng = row['driver_lng'];
            if (lat is num && lng is num && mounted) {
              _applyDriverPoint(
                LatLng(lat.toDouble(), lng.toDouble()),
              );
            }
            await _refreshOrder(silent: true);
            if (!mounted) return;
            // Order row may carry mirrored driver_lat/lng — refresh pin.
            await _refreshDriver();
            final nextDriver = _order.driverId;
            if (nextDriver != null &&
                nextDriver.isNotEmpty &&
                nextDriver != prevDriver) {
              _watchDriver(nextDriver);
              _startPolling();
              _fitRoute();
            }
            if (!_order.isActive) {
              _pollTimer?.cancel();
            } else if (_order.hasDriver ||
                _order.status.toLowerCase() == 'out_for_delivery') {
              _startPolling();
            }
          },
        )
        .subscribe();
  }

  void _watchDriver(String driverId) {
    if (!SupabaseGate.ready || driverId.isEmpty) return;
    final client = Supabase.instance.client;
    if (_driverChannel != null) {
      client.removeChannel(_driverChannel!);
      _driverChannel = null;
    }
    _driverChannel = client
        .channel('track-driver-$driverId')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'drivers',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: driverId,
          ),
          callback: (payload) {
            final row = payload.newRecord;
            final lat = row['latitude'];
            final lng = row['longitude'];
            if (lat is! num || lng is! num) return;
            if (!mounted) return;
            _applyDriverPoint(
              LatLng(lat.toDouble(), lng.toDouble()),
              name: row['full_name']?.toString(),
              phone: row['phone']?.toString(),
            );
          },
        )
        .subscribe();
  }

  Future<void> _refreshOrder({bool silent = false}) async {
    final fresh = await SupabaseService.instance.fetchOrderById(_order.id);
    if (fresh == null || !mounted) return;
    final prevDriver = _order.driverId;
    final wasWaiting = _isWaitingForStoreAcceptance;
    setState(() {
      _order = fresh.copyWith(
        deliveryLat: fresh.deliveryLat ?? _order.deliveryLat,
        deliveryLng: fresh.deliveryLng ?? _order.deliveryLng,
      );
      // Keep countdown deadline in sync with the server timestamp.
      _countdownDeadline = _order.partnerDeadline;
      if (_isWaitingForStoreAcceptance) {
        final rem = _order.partnerSecondsRemaining
            .clamp(0, CustomerOrder.partnerCancelAfterSeconds);
        if (!_countdownStarted || rem < _secondsRemaining) {
          _secondsRemaining = rem;
        }
      }
    });
    if (_isWaitingForStoreAcceptance &&
        (wasWaiting != _isWaitingForStoreAcceptance || !_countdownStarted)) {
      _startCountdown();
    }
    // Apply mirrored GPS from the order row immediately (no drivers RLS needed).
    if (fresh.hasDriverLocation) {
      _applyDriverPoint(LatLng(fresh.driverLat!, fresh.driverLng!));
    }
    if (fresh.hasDriver && fresh.driverId != prevDriver) {
      await _refreshDriver();
      _watchDriver(fresh.driverId!);
      _startPolling();
      _fitRoute();
    }
  }

  Future<void> _refreshDriver() async {
    if (!_order.hasDriver) {
      if (mounted) {
        setState(() {
          _driverName = null;
          _driverPhone = null;
          _loadingDriver = false;
        });
      }
      return;
    }
    if (mounted && _driverPoint == null) {
      setState(() => _loadingDriver = true);
    }
    final loc = await SupabaseService.instance.fetchOrderLiveLocation(
      _order.id,
      driverId: _order.driverId,
    );
    if (!mounted) return;
    setState(() => _loadingDriver = false);
    if (loc == null) {
      // Fallback: mirrored fields already on the order model.
      if (_order.hasDriverLocation) {
        _applyDriverPoint(LatLng(_order.driverLat!, _order.driverLng!));
      }
      return;
    }
    if (loc.lat != null && loc.lng != null) {
      _applyDriverPoint(
        LatLng(loc.lat!, loc.lng!),
        name: loc.name,
        phone: loc.phone,
      );
    } else if ((loc.name != null && loc.name!.isNotEmpty) ||
        (loc.phone != null && loc.phone!.isNotEmpty)) {
      setState(() {
        _driverName = loc.name ?? _driverName;
        _driverPhone = loc.phone ?? _driverPhone;
      });
    }
  }

  void _applyDriverPoint(LatLng point, {String? name, String? phone}) {
    final previous = _driverPoint;
    // Ignore tiny GPS jitter (< 5 m) so the pin does not flicker.
    if (previous != null && _geo(previous, point) < 5) {
      if (name != null || phone != null) {
        setState(() {
          _driverName = name ?? _driverName;
          _driverPhone = phone ?? _driverPhone;
        });
      }
      return;
    }

    if (previous != null) {
      _bearing = _bearingDegrees(previous, point);
      _animFrom = previous;
      _animTo = point;
      _moveAnim
        ..duration = Duration(
          milliseconds: (_geo(previous, point).clamp(15, 350) * 3.5).round(),
        )
        ..forward(from: 0);
    } else {
      setState(() => _driverPoint = point);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fitRoute();
      });
      unawaited(_refreshRoadRoute(force: true));
    }

    setState(() {
      _driverName = name ?? _driverName;
      _driverPhone = phone ?? _driverPhone;
      if (_trail.isEmpty || _geo(_trail.last, point) > 12) {
        _trail.add(point);
        if (_trail.length > 60) _trail.removeAt(0);
      }
    });

    if (_followDriver && !_userMovedMap) {
      _moveMap(point);
    }
    unawaited(_refreshRoadRoute());
  }

  void _onMoveTick() {
    final from = _animFrom;
    final to = _animTo;
    if (from == null || to == null) return;
    final t = Curves.easeInOut.transform(_moveAnim.value);
    final lat = from.latitude + (to.latitude - from.latitude) * t;
    final lng = from.longitude + (to.longitude - from.longitude) * t;
    setState(() => _driverPoint = LatLng(lat, lng));
  }

  LatLng get _destination {
    if (_destinationOverride != null) return _destinationOverride!;
    final lat = _order.deliveryLat;
    final lng = _order.deliveryLng;
    if (lat != null && lng != null) return LatLng(lat, lng);
    return _driverPoint ?? _defaultCenter;
  }

  double? get _distanceMeters {
    if (_roadRoute != null) return _roadRoute!.distanceMeters;
    final driver = _driverPoint;
    if (driver == null) return null;
    return _geo(driver, _destination);
  }

  int? get _etaMinutes {
    if (_roadRoute != null) return _roadRoute!.durationMinutes;
    final meters = _distanceMeters;
    if (meters == null) return null;
    final hours = (meters / 1000) / _avgSpeedKmh;
    final mins = (hours * 60).ceil();
    if (mins < 1) return 1;
    return mins.clamp(1, 90);
  }

  String get _distanceLabel {
    if (_roadRoute != null) return _roadRoute!.distanceLabel;
    final m = _distanceMeters;
    if (m == null) return '—';
    if (m < 1000) return '${m.round()} m';
    return '${(m / 1000).toStringAsFixed(m < 10 ? 1 : 0)} km';
  }

  Future<void> _refreshRoadRoute({bool force = false}) async {
    final driver = _driverPoint;
    if (driver == null) return;
    final now = DateTime.now();
    if (!force && _lastRouteAt != null) {
      final age = now.difference(_lastRouteAt!);
      final moved = _lastRouteFrom == null
          ? double.infinity
          : _geo(_lastRouteFrom!, driver);
      // Refresh at most every 25s, or when rider moved ~120 m.
      if (age.inSeconds < 25 && moved < 120) return;
    }
    final result = await RouteService.fetchDrivingRoute(
      from: driver,
      to: _destination,
    );
    if (!mounted || result == null) return;
    setState(() {
      _roadRoute = result;
      _routePoints = result.points;
      _lastRouteAt = now;
      _lastRouteFrom = driver;
    });
    _fitRoute();
  }

  void _moveMap(LatLng point, {double? zoom}) {
    if (!_mapReady) return;
    try {
      _mapController.move(point, zoom ?? _mapController.camera.zoom);
    } catch (_) {}
  }

  void _fitRoute() {
    if (!_mapReady) return;
    final points = <LatLng>[
      if (_routePoints.isNotEmpty) ..._routePoints else _destination,
      ?_driverPoint,
    ];
    if (points.length == 1) {
      _moveMap(points.first, zoom: 15);
      return;
    }
    try {
      final bounds = LatLngBounds.fromPoints(points);
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.fromLTRB(48, 72, 48, 48),
          maxZoom: 16.5,
        ),
      );
    } catch (_) {
      _moveMap(_driverPoint ?? _destination, zoom: 15);
    }
  }

  static double _bearingDegrees(LatLng from, LatLng to) {
    final lat1 = from.latitude * math.pi / 180;
    final lat2 = to.latitude * math.pi / 180;
    final dLng = (to.longitude - from.longitude) * math.pi / 180;
    final y = math.sin(dLng) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLng);
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  @override
  Widget build(BuildContext context) {
    final status = _order.status.toLowerCase();
    final waitingPartner = _order.isWaitingForPartner;
    final showMap = _order.isActive;
    final eta = _etaMinutes;
    final onWay = status == 'out_for_delivery' || _driverPoint != null;

    return Scaffold(
      backgroundColor: const Color(0xFFFFF8FC),
      appBar: AppBar(
        title: Text('Order #${_order.orderNumber}'),
        backgroundColor: Colors.white,
        foregroundColor: AppColors.deepInk,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'View Invoice',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => OrderInvoiceScreen(
                    orderId: _order.id,
                    fallbackOrder: _order,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.receipt_long_outlined),
          ),
          if (showMap && !waitingPartner)
            IconButton(
              tooltip: 'Fit route',
              onPressed: () {
                setState(() {
                  _userMovedMap = false;
                  _followDriver = true;
                });
                _fitRoute();
              },
              icon: const Icon(Icons.zoom_out_map_rounded),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_deliveryPin != null &&
              !_pinBannerDismissed &&
              _order.isActive &&
              status != 'cancelled')
            DeliveryPinBanner(
              pin: _deliveryPin!,
              onDismiss: () => setState(() => _pinBannerDismissed = true),
            ),
          if (waitingPartner)
            Expanded(
              flex: 5,
              child: _PartnerSearchHero(
                phase: _partnerPhase == 'cancelled'
                    ? 'expanding'
                    : (_partnerPhase == 'assigned' ? 'searching' : _partnerPhase),
                secondsRemaining:
                    _isWaitingForStoreAcceptance ? _secondsRemaining : null,
              ),
            )
          else if (status == 'cancelled')
            Expanded(
              flex: 4,
              child: _NoPartnerCancelledHero(
                reason: _order.cancelReason,
                refundLabel: _order.needsOrHasRefund
                    ? _order.refundStatusLabel
                    : null,
                onTryAgain: () {
                  Navigator.of(context).popUntil((route) => route.isFirst);
                },
              ),
            )
          else if (showMap)
            Expanded(
              flex: 5,
              child: Stack(
                children: [
                  FlutterMap(
                    key: ValueKey(
                      'track-map-${_order.id}-${_order.driverId ?? 'none'}',
                    ),
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: _driverPoint ?? _destination,
                      initialZoom: 15,
                      interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                      ),
                      onMapReady: () {
                        _mapReady = true;
                        _fitRoute();
                      },
                      onPositionChanged: (camera, hasGesture) {
                        if (hasGesture) {
                          _userMovedMap = true;
                          _followDriver = false;
                        }
                      },
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'in.easycloud.sheetal_ice_creams',
                        tileProvider: NetworkTileProvider(
                          cachingProvider: const DisabledMapCachingProvider(),
                        ),
                      ),
                      if (_trail.length >= 2)
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: List<LatLng>.from(_trail),
                              color: AppColors.primary.withValues(alpha: 0.35),
                              strokeWidth: 3.5,
                            ),
                          ],
                        ),
                      if (_routePoints.length >= 2)
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: List<LatLng>.from(_routePoints),
                              color: AppColors.royalPurple.withValues(alpha: 0.9),
                              strokeWidth: 4.5,
                            ),
                          ],
                        )
                      else if (_driverPoint != null)
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: [_driverPoint!, _destination],
                              color: AppColors.royalPurple.withValues(alpha: 0.85),
                              strokeWidth: 3.5,
                              pattern: const StrokePattern.dotted(
                                spacingFactor: 1.6,
                              ),
                            ),
                          ],
                        ),
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: _destination,
                            width: 48,
                            height: 48,
                            alignment: Alignment.topCenter,
                            child: const Icon(
                              Icons.home_rounded,
                              color: AppColors.royalPurple,
                              size: 40,
                            ),
                          ),
                          if (_driverPoint != null)
                            Marker(
                              point: _driverPoint!,
                              width: 56,
                              height: 56,
                              child: Transform.rotate(
                                angle: _bearing * math.pi / 180,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: AppColors.primary,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 3,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: AppColors.primary
                                            .withValues(alpha: 0.35),
                                        blurRadius: 12,
                                        spreadRadius: 2,
                                      ),
                                    ],
                                  ),
                                  child: const Icon(
                                    Icons.two_wheeler_rounded,
                                    color: Colors.white,
                                    size: 26,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                  if (eta != null && _driverPoint != null)
                    Positioned(
                      top: 12,
                      left: 12,
                      right: 12,
                      child: _LiveEtaBanner(
                        etaMinutes: eta,
                        distanceLabel: _distanceLabel,
                        moving: onWay,
                      ),
                    ),
                  if (_order.hasDriver && _driverPoint == null)
                    Positioned(
                      top: 12,
                      left: 12,
                      right: 12,
                      child: Material(
                        color: Colors.white,
                        elevation: 3,
                        borderRadius: BorderRadius.circular(14),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              if (_loadingDriver)
                                const IceCreamLoader.small(size: 20)
                              else
                                const Icon(
                                  Icons.two_wheeler_rounded,
                                  color: AppColors.primary,
                                  size: 22,
                                ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _loadingDriver
                                      ? 'Locating your delivery partner…'
                                      : 'Partner assigned. Waiting for live GPS…',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.deepInk,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (_userMovedMap)
                    Positioned(
                      right: 12,
                      bottom: 12,
                      child: FloatingActionButton.small(
                        heroTag: 'recenter',
                        backgroundColor: Colors.white,
                        foregroundColor: AppColors.primary,
                        onPressed: () {
                          setState(() {
                            _userMovedMap = false;
                            _followDriver = true;
                          });
                          _fitRoute();
                        },
                        child: const Icon(Icons.my_location_rounded),
                      ),
                    ),
                ],
              ),
            )
          else
            Expanded(
              flex: 3,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      status == 'delivered'
                          ? Icons.check_circle_rounded
                          : Icons.cancel_rounded,
                      size: 72,
                      color: status == 'delivered'
                          ? AppColors.accent
                          : const Color(0xFFDC2626),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _order.statusLabel,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppColors.deepInk,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            flex: showMap || waitingPartner || status == 'cancelled' ? 4 : 5,
            child: _StatusPanel(
              order: _order,
              driverName: _driverName,
              driverPhone: _driverPhone,
              hasLiveLocation: _driverPoint != null,
              distanceLabel: _driverPoint != null ? _distanceLabel : null,
              etaMinutes: eta,
              deliveryPin: _deliveryPin,
              partnerPhase: waitingPartner ? _partnerPhase : null,
              secondsRemaining:
                  _isWaitingForStoreAcceptance ? _secondsRemaining : null,
              cancelling: _cancelling,
              onCancel: _order.canCancelBeforePickup ? _cancelOrder : null,
              onTryAgain: status == 'cancelled'
                  ? () => Navigator.of(context).popUntil((r) => r.isFirst)
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _PartnerSearchHero extends StatelessWidget {
  const _PartnerSearchHero({
    required this.phase,
    required this.secondsRemaining,
  });

  final String phase;
  final int? secondsRemaining;

  @override
  Widget build(BuildContext context) {
    final expanding = phase == 'expanding';
    final rem = secondsRemaining;
    final clock = rem != null
        ? '${(rem ~/ 60).toString().padLeft(1, '0')}:${(rem % 60).toString().padLeft(2, '0')}'
        : null;

    return Container(
      width: double.infinity,
      color: const Color(0xFFFFF0F7),
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 88,
            height: 88,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 88,
                  height: 88,
                  child: CircularProgressIndicator(
                    strokeWidth: 5,
                    color: AppColors.primary,
                    backgroundColor: AppColors.linePink,
                    value: (rem == null || rem <= 0)
                        ? null
                        : rem / CustomerOrder.partnerCancelAfterSeconds,
                  ),
                ),
                Icon(
                  expanding
                      ? Icons.radar_rounded
                      : Icons.delivery_dining_rounded,
                  size: 36,
                  color: AppColors.primary,
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          Text(
            rem == null
                ? 'Store accepted your order!'
                : (expanding
                    ? 'Expanding search area…'
                    : 'Finding a delivery partner…'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: AppColors.deepInk,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            rem == null
                ? 'Your ice cream is being prepared while we assign a delivery partner.'
                : (expanding
                    ? 'Still looking nearby. We will cancel automatically if nobody accepts.'
                    : 'Partners nearby are being notified. Please wait a moment.'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: AppColors.softMuted,
            ),
          ),
          if (clock != null) ...[
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.borderPink),
              ),
              child: Text(
                'Auto-cancel in $clock',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  color: AppColors.royalPurple,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _NoPartnerCancelledHero extends StatelessWidget {
  const _NoPartnerCancelledHero({
    this.reason,
    this.refundLabel,
    required this.onTryAgain,
  });

  final String? reason;
  final String? refundLabel;
  final VoidCallback onTryAgain;

  @override
  Widget build(BuildContext context) {
    final noDriver = reason == 'no_driver_available' ||
        (reason ?? '').contains('no_driver');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.person_off_rounded, size: 72, color: Color(0xFFDC2626)),
          const SizedBox(height: 14),
          Text(
            noDriver
                ? 'No delivery partner available'
                : 'Order cancelled',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: AppColors.deepInk,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            noDriver
                ? 'All partners were busy. Your order was cancelled automatically. You can place a new order now.'
                : 'This order was cancelled.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.35,
              color: AppColors.softMuted,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (refundLabel != null && refundLabel!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              refundLabel!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                height: 1.35,
                color: AppColors.royalPurple,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: onTryAgain,
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }
}

class _LiveEtaBanner extends StatelessWidget {
  const _LiveEtaBanner({
    required this.etaMinutes,
    required this.distanceLabel,
    required this.moving,
  });

  final int etaMinutes;
  final String distanceLabel;
  final bool moving;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 3,
      borderRadius: BorderRadius.circular(14),
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
                Icons.delivery_dining_rounded,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    moving
                        ? 'Arriving in $etaMinutes min'
                        : 'Partner nearby · $etaMinutes min',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      color: AppColors.deepInk,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$distanceLabel away · live location',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.softMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusPanel extends StatelessWidget {
  const _StatusPanel({
    required this.order,
    this.driverName,
    this.driverPhone,
    required this.hasLiveLocation,
    this.distanceLabel,
    this.etaMinutes,
    this.deliveryPin,
    this.partnerPhase,
    this.secondsRemaining,
    this.cancelling = false,
    this.onCancel,
    this.onTryAgain,
  });

  final CustomerOrder order;
  final String? driverName;
  final String? driverPhone;
  final bool hasLiveLocation;
  final String? distanceLabel;
  final int? etaMinutes;
  final String? deliveryPin;
  final String? partnerPhase;
  final int? secondsRemaining;
  final bool cancelling;
  final VoidCallback? onCancel;
  final VoidCallback? onTryAgain;

  @override
  Widget build(BuildContext context) {
    final status = order.status.toLowerCase();
    final steps = const [
      ('placed', 'Placed'),
      ('preparing', 'Preparing'),
      ('out_for_delivery', 'On the way'),
      ('delivered', 'Delivered'),
    ];
    final activeIndex = () {
      switch (status) {
        case 'placed':
          return 0;
        case 'preparing':
          return 1;
        case 'out_for_delivery':
          return 2;
        case 'delivered':
          return 3;
        default:
          return 0;
      }
    }();

    final headline = status == 'cancelled'
        ? (order.cancelledStoreNoResponse
            ? 'Cancelled — store did not accept in time'
            : order.cancelledNoDriver
                ? 'Cancelled — no partner available'
                : 'This order was cancelled')
        : order.isWaitingForPartner
            ? (partnerPhase == 'expanding'
                ? 'Still searching for a free partner…'
                : 'Looking for a delivery partner…')
            : !hasLiveLocation
                ? 'Partner assigned — waiting for live location'
                : (etaMinutes != null
                    ? 'Partner is $distanceLabel away · ~$etaMinutes min'
                    : 'Partner is moving toward you');

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        boxShadow: [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 16,
            offset: Offset(0, -4),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: ListView(
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.linePink,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: order.statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  order.statusLabel,
                  style: TextStyle(
                    color: order.statusColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
              if (hasLiveLocation && distanceLabel != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    distanceLabel!,
                    style: const TextStyle(
                      color: Color(0xFF3F7A1A),
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
              const Spacer(),
              Text(
                '₹${order.total}',
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            headline,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.deepInk,
            ),
          ),
          if (order.hasDriver &&
              ((driverName != null && driverName!.isNotEmpty) ||
                  (driverPhone != null && driverPhone!.isNotEmpty))) ...[
            const SizedBox(height: 12),
            _PartnerContactCard(
              name: (driverName == null || driverName!.isEmpty)
                  ? 'Delivery partner'
                  : driverName!,
              phone: driverPhone,
            ),
          ] else if (order.hasDriver) ...[
            const SizedBox(height: 10),
            const Text(
              'Delivery partner assigned — loading contact…',
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.softMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (deliveryPin != null &&
              status != 'cancelled' &&
              status != 'delivered') ...[
            const SizedBox(height: 12),
            DeliveryPinCard(pin: deliveryPin!, compact: true),
          ],
          const SizedBox(height: 18),
          for (var i = 0; i < steps.length; i++)
            _StepRow(
              label: steps[i].$2,
              done: status == 'cancelled' ? false : i <= activeIndex,
              isCurrent: status != 'cancelled' && i == activeIndex,
              isLast: i == steps.length - 1,
            ),
          if (order.isWaitingForPartner && secondsRemaining != null) ...[
            const SizedBox(height: 12),
            Text(
              'If no partner accepts within '
              '${(secondsRemaining! ~/ 60).toString().padLeft(1, '0')}:'
              '${(secondsRemaining! % 60).toString().padLeft(2, '0')}, '
              'we will cancel this order automatically.',
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: AppColors.softMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (status == 'cancelled') ...[
            const SizedBox(height: 12),
            Text(
              order.cancelledNoDriver
                  ? 'You can place a new order now.'
                  : 'This order was cancelled.',
              style: const TextStyle(
                color: Color(0xFFDC2626),
                fontWeight: FontWeight.w700,
              ),
            ),
            if (order.needsOrHasRefund &&
                order.refundStatusLabel.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                order.refundStatusLabel,
                style: const TextStyle(
                  color: AppColors.royalPurple,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ],
            if (onTryAgain != null) ...[
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: onTryAgain,
                  child: const Text('Place a new order'),
                ),
              ),
            ],
          ],
          if (onCancel != null) ...[
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: cancelling ? null : onCancel,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFDC2626),
                  side: const BorderSide(color: Color(0xFFDC2626)),
                  minimumSize: const Size.fromHeight(46),
                ),
                child: cancelling
                    ? const IceCreamLoader.small(size: 22)
                    : const Text('Cancel order'),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            order.addressText,
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.softMuted,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _PartnerContactCard extends StatelessWidget {
  const _PartnerContactCard({required this.name, this.phone});

  final String name;
  final String? phone;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF0F7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.linePink),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: const BoxDecoration(
              color: AppColors.primary,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.delivery_dining_rounded,
              color: Colors.white,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Your delivery partner',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.softMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  name,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.deepInk,
                  ),
                ),
                if (phone != null && phone!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    phone!,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (phone != null && phone!.isNotEmpty)
            IconButton(
              tooltip: 'Copy phone',
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: phone!));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Partner phone copied')),
                );
              },
              icon: const Icon(Icons.copy_rounded, color: AppColors.primary),
            ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.label,
    required this.done,
    required this.isCurrent,
    required this.isLast,
  });

  final String label;
  final bool done;
  final bool isCurrent;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final color = done ? AppColors.accent : AppColors.linePink;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? AppColors.accent : Colors.white,
                border: Border.all(color: color, width: 2.5),
              ),
              child: done
                  ? const Icon(Icons.check, size: 11, color: Colors.white)
                  : null,
            ),
            if (!isLast)
              Container(
                width: 2,
                height: 22,
                color: done && !isCurrent ? AppColors.accent : AppColors.linePink,
              ),
          ],
        ),
        const SizedBox(width: 12),
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Text(
            label,
            style: TextStyle(
              fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
              fontSize: 13.5,
              color: isCurrent ? AppColors.deepInk : AppColors.softMuted,
            ),
          ),
        ),
      ],
    );
  }
}
