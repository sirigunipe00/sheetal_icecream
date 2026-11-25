import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sheetal_icecream/core/network/supabase_retry.dart';
import 'package:sheetal_icecream/data/catalog/catalog_repository.dart';
import 'package:sheetal_icecream/features/catalog/cubit/catalog_state.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:sheetal_icecream/services/supabase_service.dart';

class CatalogCubit extends Cubit<CatalogState> {
  CatalogCubit(this._repository)
      : super(
          CatalogState(
            products: _repository.products,
            categories: _repository.categories,
            segments: _repository.segments,
            categoryImages: _repository.categoryImages,
            loading: _repository is SupabaseCatalogRepository,
          ),
        ) {
    // Stagger cold-start so auth + cart + catalog don't all TLS-handshake at once.
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      if (!isClosed) loadFromSupabase();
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
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen((data) async {
      debugPrint('[Wishlist Auth] Auth event: ${data.event.name}');
      final liveWishlist = await SupabaseService.instance.fetchWishlist();
      if (!isClosed) {
        emit(state.copyWith(wishlist: liveWishlist));
      }
      _subscribeWishlist();
    });
  }

  void _subscribeWishlist() {
    _wishlistSubscription?.cancel();
    _wishlistReconnect?.cancel();
    if (!SupabaseGate.ready || isClosed) return;
    _wishlistSubscription = SupabaseService.instance.streamWishlist().listen((liveWishlist) {
      emit(state.copyWith(wishlist: liveWishlist));
      debugPrint('[Wishlist Realtime] Synced ${liveWishlist.length} wishlist items');
    }, onError: (e) {
      debugPrint('[Wishlist Realtime Error] $e');
      _wishlistSubscription?.cancel();
      _wishlistSubscription = null;
      if (isTransientNetworkError(e) && !isClosed) {
        _wishlistReconnect = Timer(const Duration(seconds: 3), _subscribeWishlist);
      }
    });
  }

  Future<void> loadFromSupabase() async {
    if (_repository is! SupabaseCatalogRepository) {
      emit(state.copyWith(loading: false, error: null, clearLoadStartedAt: true));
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
      await _repository.refresh();
      if (isClosed) return;
      final elapsedMs = DateTime.now().difference(startedAt).inMilliseconds;
      debugPrint('[Catalog] Loaded in ${elapsedMs}ms');
      final segments = _repository.segments;
      final selected = segments.any((segment) => segment.name == state.selectedSegment)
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
