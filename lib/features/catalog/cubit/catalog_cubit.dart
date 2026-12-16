import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:latlong2/latlong.dart';
import 'package:sheetal_icecream/core/delivery/delivery_pricing.dart';
import 'package:sheetal_icecream/core/network/supabase_retry.dart';
import 'package:sheetal_icecream/data/catalog/catalog_repository.dart';
import 'package:sheetal_icecream/data/models/user_address.dart';
import 'package:sheetal_icecream/data/models/warehouse.dart';
import 'package:sheetal_icecream/features/catalog/cubit/catalog_state.dart';
import 'package:sheetal_icecream/services/device_location.dart';
import 'package:sheetal_icecream/services/route_service.dart';
import 'package:sheetal_icecream/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CatalogCubit extends Cubit<CatalogState> {
  CatalogCubit(this._repository)
      : super(
          CatalogState(
            products: _repository.products,
            categories: _repository.categories,
            segments: _repository.segments,
            categoryImages: _repository.categoryImages,
            loading: _repository is SupabaseCatalogRepository,
            storesLoading: _repository is SupabaseCatalogRepository,
          ),
        ) {
    // Stagger cold-start so auth + cart + catalog don't all TLS-handshake at once.
    // On cold start (fresh app launch), detect nearest store and load its products.
    // While the app stays in foreground/background/overview, selectedStore is
    // retained in memory without resetting back to nearest store.
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      if (!isClosed) _bootstrapStoreAndCatalog();
    });
    Future<void>.delayed(const Duration(milliseconds: 1200), () {
      if (!isClosed) _subscribeWishlist();
    });
    _listenAuth();
  }

  final CatalogRepository _repository;
  StreamSubscription<Set<int>>? _wishlistSubscription;
  StreamSubscription<AuthState>? _authSubscription;
  Timer? _wishlistReconnect;
  Timer? _catalogRetry;

  void _listenAuth() {
    if (!SupabaseGate.ready) return;
    _authSubscription =
        Supabase.instance.client.auth.onAuthStateChange.listen((data) async {
      debugPrint('[Wishlist Auth] Auth event: ${data.event.name}');
      final liveWishlist = await SupabaseService.instance.fetchWishlist();
      if (!isClosed) {
        emit(state.copyWith(wishlist: liveWishlist));
      }
      _subscribeWishlist();

      if (data.event == AuthChangeEvent.signedIn ||
          data.event == AuthChangeEvent.initialSession) {
        if (!isClosed && state.selectedAddress == null) {
          await syncDefaultAddressFromAccount(updateNearestStore: false);
        }
      } else if (data.event == AuthChangeEvent.signedOut) {
        if (!isClosed) {
          emit(state.copyWith(selectedAddress: null));
          await _loadGpsDeliveryLabel();
        }
      }
    });
  }

  void _subscribeWishlist() {
    _wishlistSubscription?.cancel();
    _wishlistReconnect?.cancel();
    if (!SupabaseGate.ready || isClosed) return;
    _wishlistSubscription =
        SupabaseService.instance.streamWishlist().listen((liveWishlist) {
      emit(state.copyWith(wishlist: liveWishlist));
      debugPrint('[Wishlist Realtime] Synced ${liveWishlist.length} wishlist items');
    }, onError: (e) {
      debugPrint('[Wishlist Realtime Error] $e');
      _wishlistSubscription?.cancel();
      _wishlistSubscription = null;
      if (isTransientNetworkError(e) && !isClosed) {
        _wishlistReconnect =
            Timer(const Duration(seconds: 3), _subscribeWishlist);
      }
    });
  }

  /// Cold-start initialization: resolve default delivery address (if signed in)
  /// or GPS location, fetch active stores, pick nearest store, then load catalog.
  Future<void> _bootstrapStoreAndCatalog() async {
    if (_repository is! SupabaseCatalogRepository) {
      emit(state.copyWith(
        loading: false,
        storesLoading: false,
        error: null,
        clearLoadStartedAt: true,
      ));
      return;
    }

    ({double lat, double lng})? addressCoords;
    if (SupabaseService.instance.isSignedIn) {
      final defaultAddr = await _fetchDefaultAddress();
      if (isClosed) return;
      if (defaultAddr != null) {
        emit(
          state.copyWith(
            selectedAddress: defaultAddr,
            deliveryLocationLabel: 'Delivering to ${defaultAddr.shortDisplay}',
          ),
        );
        addressCoords = await _geocodeUserAddress(defaultAddr);
      }
    }

    await _resolveStores(
      selectNearest: true,
      overrideCoords: addressCoords,
    );

    if (!isClosed && state.selectedAddress == null) {
      unawaited(_loadGpsDeliveryLabel());
    }

    if (!isClosed && state.locationServiceable) {
      await loadFromSupabase();
    }
  }

  Future<UserAddress?> _fetchDefaultAddress() async {
    try {
      final list = await SupabaseService.instance.fetchAddresses();
      if (list.isEmpty) return null;
      return list.firstWhere((a) => a.isDefault, orElse: () => list.first);
    } catch (_) {
      return null;
    }
  }

  Future<({double lat, double lng})?> _geocodeUserAddress(
    UserAddress address,
  ) async {
    final full = await DeviceLocation.geocodeAddress(address.formattedAddress);
    if (full != null) return full;
    final areaQuery = [
      if (address.locality.trim().isNotEmpty) address.locality.trim(),
      if (address.city.trim().isNotEmpty) address.city.trim(),
      if (address.postalCode.trim().isNotEmpty) address.postalCode.trim(),
    ].join(', ');
    if (areaQuery.isEmpty) return null;
    return DeviceLocation.geocodeAddress(areaQuery);
  }

  Future<void> _loadGpsDeliveryLabel() async {
    try {
      final label = await DeviceLocation.currentLabel();
      if (!isClosed && state.selectedAddress == null) {
        emit(state.copyWith(deliveryLocationLabel: label));
      }
    } catch (_) {
      if (!isClosed && state.selectedAddress == null) {
        emit(state.copyWith(deliveryLocationLabel: 'Location unavailable'));
      }
    }
  }

  /// Syncs the user's default saved delivery address right after login.
  Future<void> syncDefaultAddressFromAccount({
    bool updateNearestStore = true,
  }) async {
    if (!SupabaseService.instance.isSignedIn) return;
    final defaultAddr = await _fetchDefaultAddress();
    if (isClosed) return;
    if (defaultAddr == null) {
      if (state.selectedAddress == null) {
        await _loadGpsDeliveryLabel();
      }
      return;
    }
    emit(
      state.copyWith(
        selectedAddress: defaultAddr,
        deliveryLocationLabel: 'Delivering to ${defaultAddr.shortDisplay}',
      ),
    );
    if (updateNearestStore) {
      final coords = await _geocodeUserAddress(defaultAddr);
      if (isClosed) return;
      if (coords != null) {
        await _resolveStores(selectNearest: true, overrideCoords: coords);
        if (!isClosed &&
            state.locationServiceable &&
            state.selectedStore != null) {
          await _applySelectedStoreInventory(state.selectedStore!);
        }
      }
    }
  }

  /// Selects a saved delivery address (from Home or Checkout), updates the
  /// "Delivering to ..." header immediately, and matches the nearest store for
  /// that delivery location (Blinkit/Instamart style).
  Future<void> selectDeliveryAddress(
    UserAddress address, {
    bool updateNearestStore = true,
  }) async {
    emit(
      state.copyWith(
        selectedAddress: address,
        deliveryLocationLabel: 'Delivering to ${address.shortDisplay}',
      ),
    );
    if (!updateNearestStore) return;

    final coords = await _geocodeUserAddress(address);
    if (isClosed) return;
    if (coords != null) {
      final prevStoreId = state.selectedStore?.id;
      final wasServiceable = state.locationServiceable;
      await _resolveStores(selectNearest: true, overrideCoords: coords);
      if (isClosed) return;
      final nextStore = state.selectedStore;
      if (state.locationServiceable &&
          nextStore != null &&
          (!wasServiceable ||
              nextStore.id != prevStoreId ||
              state.products.isEmpty)) {
        await _applySelectedStoreInventory(nextStore);
      }
    }
  }

  /// Selects a custom searched or chosen location (e.g. "Hyderabad") so a user
  /// outside serviceable areas can browse & order for a serviceable location
  /// (exact Blinkit / Instamart flow).
  Future<bool> selectCustomLocation({
    required String label,
    required double lat,
    required double lng,
  }) async {
    emit(
      state.copyWith(
        selectedAddress: null,
        deliveryLocationLabel: 'Delivering to $label',
      ),
    );
    final prevStoreId = state.selectedStore?.id;
    final wasServiceable = state.locationServiceable;
    await _resolveStores(
      selectNearest: true,
      overrideCoords: (lat: lat, lng: lng),
    );
    if (isClosed) return false;
    final nextStore = state.selectedStore;
    if (state.locationServiceable &&
        nextStore != null &&
        (!wasServiceable ||
            nextStore.id != prevStoreId ||
            state.products.isEmpty)) {
      await _applySelectedStoreInventory(nextStore);
    }
    return state.locationServiceable;
  }

  /// Checks whether a given delivery address is within any active store's
  /// delivery radius (capped at [DeliveryPricing.maxRadiusKm]).
  /// Prefers driving distance to the selected store when coords are available.
  Future<bool> isAddressServiceable(UserAddress address) async {
    final coords = await _geocodeUserAddress(address);
    if (coords == null) {
      // Fallback: check city match against active stores if geocoding failed.
      final addrCity = address.city.trim().toLowerCase();
      if (addrCity.isEmpty || state.stores.isEmpty) {
        return state.locationServiceable;
      }
      return state.stores.any(
        (s) => s.city.trim().toLowerCase() == addrCity,
      );
    }
    final storesWithCoords = state.stores
        .where((s) => s.latitude != null && s.longitude != null)
        .toList();
    if (storesWithCoords.isEmpty) return true;

    // Prefer selected store driving distance when present.
    final selected = state.selectedStore;
    if (selected != null &&
        selected.latitude != null &&
        selected.longitude != null) {
      final drivingKm = await _drivingKmBetween(
        fromLat: selected.latitude!,
        fromLng: selected.longitude!,
        toLat: coords.lat,
        toLng: coords.lng,
      );
      final straightKm = DeviceLocation.distanceKm(
        coords.lat,
        coords.lng,
        selected.latitude!,
        selected.longitude!,
      );
      final km = drivingKm ?? straightKm;
      if (!isClosed) {
        emit(state.copyWith(deliveryDrivingKm: drivingKm ?? straightKm));
      }
      return DeliveryPricing.isWithinRadius(
        km,
        storeRadiusKm: selected.serviceRadiusKm,
      );
    }

    for (final s in storesWithCoords) {
      final d = DeviceLocation.distanceKm(
        coords.lat,
        coords.lng,
        s.latitude!,
        s.longitude!,
      );
      if (DeliveryPricing.isWithinRadius(d, storeRadiusKm: s.serviceRadiusKm)) {
        return true;
      }
    }
    return false;
  }

  /// Switches delivery location back to current live GPS and selects the nearest store.
  Future<void> useCurrentGpsLocation() async {
    emit(
      state.copyWith(
        selectedAddress: null,
        deliveryLocationLabel: 'Finding your location…',
      ),
    );
    try {
      final details = await DeviceLocation.currentDetails();
      if (isClosed) return;
      emit(
        state.copyWith(
          selectedAddress: null,
          deliveryLocationLabel: 'Delivering to ${details.preview}',
        ),
      );
      final coords = (details.latitude != null && details.longitude != null)
          ? (lat: details.latitude!, lng: details.longitude!)
          : null;
      final prevStoreId = state.selectedStore?.id;
      final wasServiceable = state.locationServiceable;
      await _resolveStores(selectNearest: true, overrideCoords: coords);
      if (isClosed) return;
      final nextStore = state.selectedStore;
      if (state.locationServiceable &&
          nextStore != null &&
          (!wasServiceable ||
              nextStore.id != prevStoreId ||
              state.products.isEmpty)) {
        await _applySelectedStoreInventory(nextStore);
      }
    } on DeviceLocationException catch (e) {
      if (!isClosed) {
        emit(state.copyWith(deliveryLocationLabel: e.message));
      }
    } catch (_) {
      if (!isClosed) {
        emit(state.copyWith(deliveryLocationLabel: 'Location unavailable'));
      }
    }
  }

  /// Fetch active stores from Supabase and compute distances from user's location.
  /// If [selectNearest] is true (cold start or user tapped "Use Nearest Store"),
  /// sets the nearest active store (or central/first fallback) as selectedStore.
  Future<void> _resolveStores({
    required bool selectNearest,
    ({double lat, double lng})? overrideCoords,
  }) async {
    if (!SupabaseGate.ready) {
      if (!isClosed) emit(state.copyWith(storesLoading: false));
      return;
    }
    if (!isClosed) emit(state.copyWith(storesLoading: true));

    List<Warehouse> fetchedStores = const [];
    try {
      final rows = await withSupabaseRetry(
        () => Supabase.instance.client
            .from('warehouses')
            .select()
            .eq('is_active', true)
            .order('is_central', ascending: false)
            .order('name', ascending: true),
        label: 'ActiveStores',
        maxAttempts: 4,
      );
      fetchedStores = (rows as List)
          .whereType<Map>()
          .map((e) => Warehouse.fromMap(Map<String, dynamic>.from(e)))
          .where((w) => w.isActive)
          .toList();
    } catch (e) {
      debugPrint('[Stores] Could not load active stores: $e');
      if (!isClosed) {
        emit(state.copyWith(storesLoading: false));
      }
      return;
    }

    if (fetchedStores.isEmpty) {
      if (!isClosed) {
        // No active warehouses — clear catalog so browsing/checkout cannot continue.
        emit(state.copyWith(
          stores: const [],
          selectedStore: null,
          nearestStoreId: null,
          storeDistancesKm: const {},
          storesLoading: false,
          locationServiceable: false,
          products: const [],
          categories: const ['All'],
          segments: const [],
          loading: false,
          error: null,
          clearLoadStartedAt: true,
        ));
      }
      return;
    }

    final DeviceCoordinatesResult locResult;
    if (overrideCoords != null) {
      locResult = DeviceCoordinatesResult(
        latitude: overrideCoords.lat,
        longitude: overrideCoords.lng,
      );
    } else {
      locResult = await DeviceLocation.resolveCoordinates(
        requestPermission: selectNearest,
      );
    }
    if (isClosed) return;

    final distances = <String, double>{};
    if (locResult.hasCoordinates) {
      for (final store in fetchedStores) {
        if (store.latitude != null && store.longitude != null) {
          distances[store.id] = DeviceLocation.distanceKm(
            locResult.latitude!,
            locResult.longitude!,
            store.latitude!,
            store.longitude!,
          );
        }
      }
    }

    // Sort stores: nearest first when distances exist, otherwise central first then name.
    final sortedStores = List<Warehouse>.from(fetchedStores)
      ..sort((a, b) {
        final da = distances[a.id];
        final db = distances[b.id];
        if (da != null && db != null) {
          final cmp = da.compareTo(db);
          if (cmp != 0) return cmp;
        } else if (da != null) {
          return -1;
        } else if (db != null) {
          return 1;
        }
        if (a.isCentral != b.isCentral) return a.isCentral ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    // Check serviceability: coords + at least one store within capped 5 km radius.
    final hasAnyStoreWithCoords =
        sortedStores.any((s) => s.latitude != null && s.longitude != null);
    if (locResult.hasCoordinates && hasAnyStoreWithCoords) {
      final serviceableStores = sortedStores.where((s) {
        final d = distances[s.id];
        return d != null &&
            DeliveryPricing.isWithinRadius(
              d,
              storeRadiusKm: s.serviceRadiusKm,
            );
      }).toList();

      if (serviceableStores.isEmpty) {
        emit(
          state.copyWith(
            stores: sortedStores,
            selectedStore: null,
            nearestStoreId: null,
            storeDistancesKm: distances,
            clearDeliveryDrivingKm: true,
            storesLoading: false,
            locationServiceable: false,
            products: const [],
            categories: const ['All'],
            segments: const [],
            loading: false,
            error: null,
            clearLoadStartedAt: true,
            locationNote: null,
            locationDeniedForever: false,
            locationServiceDisabled: false,
          ),
        );
        return;
      }

      final nearest = serviceableStores.first;
      Warehouse nextSelected;
      if (selectNearest || state.selectedStore == null) {
        nextSelected = nearest;
      } else {
        final prevId = state.selectedStore!.id;
        Warehouse? previous;
        for (final s in serviceableStores) {
          if (s.id == prevId) {
            previous = s;
            break;
          }
        }
        nextSelected = previous ?? nearest;
      }

      emit(
        state.copyWith(
          stores: sortedStores,
          selectedStore: nextSelected,
          nearestStoreId: nearest.id,
          storeDistancesKm: distances,
          clearDeliveryDrivingKm: true,
          storesLoading: false,
          locationServiceable: true,
          locationNote: null,
          locationDeniedForever: false,
          locationServiceDisabled: false,
        ),
      );
      await _refreshDrivingDistanceToSelected(
        userLat: locResult.latitude,
        userLng: locResult.longitude,
      );
      return;
    }

    final nearest = sortedStores.first;
    final nearestId = distances.containsKey(nearest.id) ? nearest.id : null;

    Warehouse nextSelected;
    if (selectNearest || state.selectedStore == null) {
      nextSelected = nearest;
    } else {
      // Preserve user's previously selected store if it is still active.
      nextSelected = sortedStores.firstWhere(
        (s) => s.id == state.selectedStore!.id,
        orElse: () => nearest,
      );
    }

    final locationNote = locResult.hasCoordinates
        ? null
        : (locResult.errorMessage != null
            ? '${locResult.errorMessage} — showing ${nextSelected.name}'
            : null);

    emit(
      state.copyWith(
        stores: sortedStores,
        selectedStore: nextSelected,
        nearestStoreId: nearestId,
        storeDistancesKm: distances,
        clearDeliveryDrivingKm: true,
        storesLoading: false,
        locationServiceable: true,
        locationNote: locationNote,
        locationDeniedForever: locResult.permissionDeniedForever,
        locationServiceDisabled: locResult.serviceDisabled,
      ),
    );
    if (locResult.hasCoordinates) {
      await _refreshDrivingDistanceToSelected(
        userLat: locResult.latitude,
        userLng: locResult.longitude,
      );
    }
  }

  Future<double?> _drivingKmBetween({
    required double fromLat,
    required double fromLng,
    required double toLat,
    required double toLng,
  }) async {
    final route = await RouteService.fetchDrivingRoute(
      from: LatLng(fromLat, fromLng),
      to: LatLng(toLat, toLng),
    );
    if (route == null || route.distanceMeters <= 0) return null;
    return route.distanceMeters / 1000.0;
  }

  /// Resolves driving km for selected store → delivery pin; enforces 5 km cap.
  Future<void> _refreshDrivingDistanceToSelected({
    double? userLat,
    double? userLng,
  }) async {
    final store = state.selectedStore;
    if (store == null ||
        store.latitude == null ||
        store.longitude == null ||
        userLat == null ||
        userLng == null) {
      return;
    }
    final drivingKm = await _drivingKmBetween(
      fromLat: store.latitude!,
      fromLng: store.longitude!,
      toLat: userLat,
      toLng: userLng,
    );
    if (isClosed) return;
    final straightKm = state.storeDistancesKm[store.id];
    final km = drivingKm ?? straightKm;
    final within = DeliveryPricing.isWithinRadius(
      km,
      storeRadiusKm: store.serviceRadiusKm,
    );
    emit(
      state.copyWith(
        deliveryDrivingKm: km,
        locationServiceable: within ? state.locationServiceable : false,
      ),
    );
    if (!within && state.locationServiceable == false) {
      // Keep selected store for UI distance messaging; shopping stays blocked.
      debugPrint(
        '[Delivery] Out of ${DeliveryPricing.maxRadiusKm} km range '
        '(${km?.toStringAsFixed(2)} km)',
      );
    }
  }

  /// Refresh active store list without overriding the user's selected store.
  Future<void> refreshStores() async {
    await _resolveStores(selectNearest: false);
  }

  /// Pull-to-refresh on Home: reload stores + selected store inventory from DB.
  Future<void> refreshHome() async {
    await _resolveStores(selectNearest: state.selectedStore == null);
    if (isClosed) return;
    if (state.canShop && state.selectedStore != null) {
      await _applySelectedStoreInventory(state.selectedStore!);
    } else if (state.hasActiveStores &&
        state.locationServiceable &&
        state.selectedStore != null) {
      await loadFromSupabase();
    }
  }

  /// Re-detect the nearest store from current GPS location and switch to it.
  Future<void> detectNearestStore() async {
    await _resolveStores(selectNearest: true);
    if (isClosed) return;
    final store = state.selectedStore;
    if (store != null) {
      await _applySelectedStoreInventory(store);
    }
  }

  /// Manually select a store and immediately display only its available products.
  Future<void> selectStore(Warehouse store) async {
    if (state.selectedStore?.id == store.id && state.products.isNotEmpty) {
      return;
    }
    final straightKm = state.storeDistancesKm[store.id];
    final withinStraight = DeliveryPricing.isWithinRadius(
      straightKm,
      storeRadiusKm: store.serviceRadiusKm,
    );
    emit(
      state.copyWith(
        selectedStore: store,
        category: 'All',
        clearOpenedCategory: true,
        clearDeliveryDrivingKm: true,
        locationServiceable: withinStraight,
      ),
    );
    if (withinStraight) {
      await _applySelectedStoreInventory(store);
    } else if (!isClosed) {
      emit(
        state.copyWith(
          products: const [],
          categories: const ['All'],
          segments: const [],
          loading: false,
          clearLoadStartedAt: true,
        ),
      );
    }
    final coords = await _currentDeliveryCoords();
    if (coords != null) {
      await _refreshDrivingDistanceToSelected(
        userLat: coords.lat,
        userLng: coords.lng,
      );
      if (!isClosed && state.locationServiceable && state.products.isEmpty) {
        await _applySelectedStoreInventory(store);
      }
    }
  }

  Future<({double lat, double lng})?> _currentDeliveryCoords() async {
    final addr = state.selectedAddress;
    if (addr != null) {
      return _geocodeUserAddress(addr);
    }
    try {
      final details = await DeviceLocation.currentDetails();
      if (details.latitude != null && details.longitude != null) {
        return (lat: details.latitude!, lng: details.longitude!);
      }
    } catch (_) {}
    return null;
  }

  Future<void> _applySelectedStoreInventory(Warehouse store) async {
    if (_repository is! SupabaseCatalogRepository) return;

    final startedAt = DateTime.now();
    emit(
      state.copyWith(
        loading: true,
        error: null,
        loadStartedAt: startedAt,
      ),
    );
    try {
      await _repository.filterByWarehouse(store.id);
      if (isClosed) return;
      final elapsedMs = DateTime.now().difference(startedAt).inMilliseconds;
      final segments = _repository.segments;
      final selectedSeg = segments.any((s) => s.name == state.selectedSegment)
          ? state.selectedSegment
          : (segments.isNotEmpty ? segments.first.name : state.selectedSegment);
      emit(
        state.copyWith(
          products: _repository.products,
          categories: _repository.categories,
          segments: segments,
          categoryImages: _repository.categoryImages,
          selectedSegment: selectedSeg,
          category: 'All',
          clearOpenedCategory: true,
          loading: false,
          error: null,
          clearLoadStartedAt: true,
          lastLoadMs: elapsedMs,
        ),
      );
    } on CatalogUnavailable catch (error) {
      debugPrint('[Catalog] $error');
      if (!isClosed) {
        final elapsedMs = DateTime.now().difference(startedAt).inMilliseconds;
        emit(
          state.copyWith(
            loading: false,
            error: error.message,
            clearLoadStartedAt: true,
            lastLoadMs: elapsedMs,
          ),
        );
      }
    } catch (error, stack) {
      debugPrint('[Catalog] Store switch failed: $error\n$stack');
      if (!isClosed) {
        final elapsedMs = DateTime.now().difference(startedAt).inMilliseconds;
        emit(
          state.copyWith(
            loading: false,
            error: 'Could not load products for ${store.name}.',
            clearLoadStartedAt: true,
            lastLoadMs: elapsedMs,
          ),
        );
      }
    }
  }

  Future<void> loadFromSupabase() async {
    if (_repository is! SupabaseCatalogRepository) {
      emit(state.copyWith(loading: false, error: null, clearLoadStartedAt: true));
      return;
    }

    // If stores haven't been loaded yet (e.g. cold-start retry after offline),
    // fetch them first while preserving any already selected store.
    if (state.stores.isEmpty) {
      await _resolveStores(selectNearest: state.selectedStore == null);
      if (isClosed) return;
    }

    // Never load a global catalogue without an active store.
    if (state.stores.isEmpty || state.selectedStore == null) {
      emit(state.copyWith(
        products: const [],
        categories: const ['All'],
        segments: const [],
        loading: false,
        clearLoadStartedAt: true,
      ));
      return;
    }

    if (!state.locationServiceable) {
      emit(state.copyWith(loading: false, clearLoadStartedAt: true));
      return;
    }

    final startedAt = DateTime.now();
    emit(
      state.copyWith(
        loading: true,
        error: null,
        loadStartedAt: startedAt,
      ),
    );
    try {
      await _repository.refresh(warehouseId: state.selectedStore?.id);
      if (isClosed) return;
      final elapsedMs = DateTime.now().difference(startedAt).inMilliseconds;
      debugPrint('[Catalog] Loaded in ${elapsedMs}ms');
      final segments = _repository.segments;
      final selected =
          segments.any((segment) => segment.name == state.selectedSegment)
              ? state.selectedSegment
              : (segments.isNotEmpty ? segments.first.name : state.selectedSegment);
      emit(
        state.copyWith(
          products: _repository.products,
          categories: _repository.categories,
          segments: segments,
          categoryImages: _repository.categoryImages,
          selectedSegment: selected,
          loading: false,
          error: null,
          clearLoadStartedAt: true,
          lastLoadMs: elapsedMs,
        ),
      );
    } on CatalogUnavailable catch (error) {
      debugPrint('[Catalog] $error');
      if (!isClosed) {
        final elapsedMs = DateTime.now().difference(startedAt).inMilliseconds;
        emit(
          state.copyWith(
            loading: false,
            error: error.message,
            clearLoadStartedAt: true,
            lastLoadMs: elapsedMs,
          ),
        );
      }
    } catch (error, stack) {
      debugPrint('[Catalog] $error\n$stack');
      if (!isClosed) {
        final elapsedMs = DateTime.now().difference(startedAt).inMilliseconds;
        emit(
          state.copyWith(
            loading: false,
            error: 'Could not load ice creams from Supabase.',
            clearLoadStartedAt: true,
            lastLoadMs: elapsedMs,
          ),
        );
      }
      // Keep trying quietly after cold-start TLS failures.
      if (isTransientNetworkError(error) && !isClosed) {
        _catalogRetry?.cancel();
        _catalogRetry = Timer(const Duration(seconds: 4), () {
          if (!isClosed && state.products.isEmpty) loadFromSupabase();
        });
      }
    }

    final liveWishlist = await SupabaseService.instance.fetchWishlist();
    if (liveWishlist.isNotEmpty && !isClosed) {
      emit(state.copyWith(wishlist: liveWishlist));
    }
  }

  @override
  Future<void> close() {
    _wishlistReconnect?.cancel();
    _catalogRetry?.cancel();
    _wishlistSubscription?.cancel();
    _authSubscription?.cancel();
    return super.close();
  }

  void selectCategory(String category) {
    emit(state.copyWith(category: category));
  }

  void openCategory(String category) {
    emit(state.copyWith(openedCategory: category));
  }

  void closeCategory() {
    emit(state.copyWith(clearOpenedCategory: true));
  }

  void search(String query) {
    emit(state.copyWith(query: query.trim().toLowerCase()));
  }

  void toggleWishlist(int productId) {
    final isCurrently = state.isWishlisted(productId);
    final next = Set<int>.from(state.wishlist);
    if (isCurrently) {
      next.remove(productId);
    } else {
      next.add(productId);
    }
    emit(state.copyWith(wishlist: next));
    SupabaseService.instance.toggleWishlist(productId, isCurrently);
  }

  void setSort(String sortBy) {
    emit(state.copyWith(sortBy: sortBy));
  }

  void selectSegment(String segment) {
    emit(state.copyWith(selectedSegment: segment));
  }
}
